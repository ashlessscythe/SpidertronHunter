-- Guard zones: hunters patrol their sectors and only engage enemies inside the zones.
local H = require("tests/factorio/helpers")
local ai_mod = require("scripts.ai")
local zones = require("scripts.zones")
local manager_gui = require("scripts.manager_gui")
local States = require("scripts.states")

local function ai_of(spider) return storage.spiders[spider.unit_number] end
local function in_box(p, x1, x2) return p.x >= x1 and p.x <= x2 end

local function area(x1, y1, x2, y2)
  return { left_top = { x = x1, y = y1 }, right_bottom = { x = x2, y = y2 } }
end

local function clear_zones()
  storage.zones = {}
  zones.mark_dirty()
  rendering.clear("SpidertronHunter")
end

local function set_setting(name, value)
  local old = settings.global[name].value
  settings.global[name] = { value = value }
  storage.settings_cache = nil
  after_test(function()
    settings.global[name] = { value = old }
    storage.settings_cache = nil
  end)
end

local function guard(x, y, label)
  local spider = H.spawn_hunter(x, y)
  spider.entity_label = label
  ai_mod.enable(spider)
  return spider
end

tags("visual")
describe("guard zones", function()
  before_each(function()
    H.clear_lake(); H.clear_arena(); clear_zones()
  end)
  after_each(function()
    H.clear_arena(); clear_zones()
  end)

  test("two hunters split two zones and stay on them", function()
    async(3600)
    H.zoom_to(0, 0, 0.2)
    local a, b = guard(-5, 0, "wall"), guard(5, 0, "wall")
    local force, surface = a.force.index, a.surface_index
    zones.add(force, surface, "wall", area(-90, -30, -30, 30))
    zones.add(force, surface, "wall", area(30, -30, 90, 30))
    after_ticks(2400, function()
      local xs = { a.position.x, b.position.x }
      table.sort(xs)
      assert(xs[1] < -30, "west zone unguarded, x=" .. xs[1])
      assert(xs[2] > 30, "east zone unguarded, x=" .. xs[2])
      done()
    end)
  end)

  test("a lone hunter patrols between points", function()
    async(3600)
    H.zoom_to(0, 0, 0.2)
    local spider = guard(0, 0, "solo")
    zones.add(spider.force.index, spider.surface_index, "solo", area(-96, -32, 96, 32))
    local min_x, max_x = 0, 0
    on_tick(function()
      min_x, max_x = math.min(min_x, spider.position.x), math.max(max_x, spider.position.x)
      if min_x < -50 and max_x > 50 then done() end
    end)
  end)

  test("only enemies inside the zone are attacked", function()
    async(3600)
    H.zoom_to(0, 0, 0.2)
    local inside = H.spawn_enemy("biter-spawner", 70, 0)
    local outside = H.spawn_enemy("biter-spawner", -45, 0)
    local spider = guard(0, 0, "gate")
    zones.add(spider.force.index, spider.surface_index, "gate", area(20, -30, 90, 30))
    on_tick(function()
      if not inside.valid then
        assert(outside.valid, "nest outside the zone was attacked")
        assert(outside.health == outside.max_health, "nest outside the zone was damaged")
        done()
      end
    end)
  end)

  test("removing the zones returns the hunter to normal hunting", function()
    async(1800)
    local spider = guard(0, 0, "tmp")
    local force, surface = spider.force.index, spider.surface_index
    zones.add(force, surface, "tmp", area(-30, -30, 30, 30))
    after_ticks(300, function()
      local state = storage.spiders[spider.unit_number].state
      assert(state == "zone-patrol", "state " .. state)
      zones.remove(force, surface, "tmp")
      after_ticks(300, function()
        local ai = storage.spiders[spider.unit_number]
        assert(ai.route == nil, "route not cleared")
        assert(ai.state ~= "zone-patrol", "still guarding")
        done()
      end)
    end)
  end)

  test("a hunter that runs out of ammo restocks and goes back to its zone", function()
    async(7200)
    H.zoom_to(0, 0, 0.2)
    local spider = guard(-100, 0, "supply") -- home is well away from the zone
    zones.add(spider.force.index, spider.surface_index, "supply", area(20, -30, 90, 30))
    local ammo = spider.get_inventory(defines.inventory.spider_ammo)
    local phase = "out"
    on_tick(function()
      local state = ai_of(spider).state
      if phase == "out" and spider.position.x > 20 then
        ammo.clear()
        phase = "empty"
      elseif phase == "empty" and (state == "returning" or state == "restocking") then
        phase = "home"
      elseif phase == "home" and spider.position.x < -80 then
        ammo.insert({ name = "rocket", count = 200 })
        phase = "refilled"
      elseif phase == "refilled" and state == "zone-patrol" and spider.position.x > 20 then
        done()
      end
    end)
  end)

  test("a hunter away restocking: the other covers the whole zone, then they share again", function()
    async(10800)
    set_setting("sh-zone-pause-ticks", 60)
    H.zoom_to(0, 0, 0.25)
    local a, b = guard(-5, 0, "pair"), guard(5, 0, "pair")
    -- 256 wide = 4 patrol points, so two hunters get 2 each (and one alone gets all 4).
    zones.add(a.force.index, a.surface_index, "pair", area(-128, -32, 128, 32))
    local ammo = a.get_inventory(defines.inventory.spider_ammo)
    local phase = "guarding"
    local min_x, max_x
    on_tick(function()
      local state = ai_of(a).state
      if phase == "guarding" and game.tick > 600 and state == "zone-patrol" then
        ammo.clear()
        phase = "away"
      elseif phase == "away" and States.is_away(state) then
        -- Zones are reassigned on the tick after the state change, so wait for the takeover
        -- (the scenario's time limit fails the test if it never happens).
        if #ai_of(b).route == 4 then
          min_x, max_x = b.position.x, b.position.x
          phase = "covering"
        end
      elseif phase == "covering" then
        min_x, max_x = math.min(min_x, b.position.x), math.max(max_x, b.position.x)
        if min_x < -50 and max_x > 50 then
          ammo.insert({ name = "rocket", count = 200 })
          phase = "refilled"
        end
      elseif phase == "refilled" and state == "zone-patrol" then
        assert(#ai_of(a).route == 2 and #ai_of(b).route == 2, "sectors were not shared again")
        done()
      end
    end)
  end)

  test("one hunter with two zones visits both", function()
    async(5400)
    H.zoom_to(0, 0, 0.2)
    local spider = guard(0, 0, "thin")
    local force, surface = spider.force.index, spider.surface_index
    zones.add(force, surface, "thin", area(-90, -30, -40, 30))
    zones.add(force, surface, "thin", area(40, -30, 90, 30))
    local west, east
    on_tick(function()
      west = west or spider.position.x < -40
      east = east or spider.position.x > 40
      if west and east then done() end
    end)
  end)

  test("water in a zone gets no patrol points and the hunter stays out of it", function()
    async(3600)
    H.zoom_to(0, 0, 0.2)
    H.make_lake(-40, -40, 40, 40)
    local spider = guard(-100, 0, "shore")
    local zone = zones.add(spider.force.index, spider.surface_index, "shore", area(-96, -32, 96, 32))
    after_ticks(2, function()
      assert(#zone.points > 0, "no points at all")
      for _, p in ipairs(zone.points) do
        local tile = H.surface().get_tile(math.floor(p.x), math.floor(p.y))
        assert(tile.name ~= "water", "patrol point in water at " .. p.x .. "," .. p.y)
      end
      local ticks = 0
      on_tick(function()
        ticks = ticks + 1
        assert(not H.deep_in_lake(spider, 4), "hunter walked into the lake")
        if ticks >= 2400 then done() end
      end)
    end)
  end)

  test("renaming the whole group keeps its zones", function()
    async(600)
    local spider = guard(0, 0, "before")
    local force, surface = spider.force.index, spider.surface_index
    zones.add(force, surface, "before", area(-30, -30, 30, 30))
    after_ticks(10, function()
      spider.entity_label = "after"
      after_ticks(10, function()
        assert(#zones.for_group(force, surface, "after") == 1, "zone did not follow the rename")
        assert(#zones.for_group(force, surface, "before") == 0, "zone left under the old name")
        assert(ai_of(spider).route, "route lost after rename")
        done()
      end)
    end)
  end)

  for _, loss in ipairs({ "destroyed", "disabled" }) do
    test("survivor takes over the whole zone when its partner is " .. loss, function()
      async(600)
      local a, b = guard(-5, 0, "pair"), guard(5, 0, "pair")
      local zone = zones.add(a.force.index, a.surface_index, "pair", area(-96, -32, 96, 32))
      after_ticks(10, function()
        assert(#ai_of(a).route < #zone.points, "hunters did not split the zone")
        if loss == "destroyed" then b.destroy() else ai_mod.disable(b) end
        after_ticks(120, function()
          assert(#ai_of(a).route == #zone.points, "survivor covers " .. #ai_of(a).route .. " of " .. #zone.points)
          done()
        end)
      end)
    end)
  end

  test("a remote-picked target outside the zone is destroyed, then guarding resumes", function()
    async(5400)
    H.zoom_to(0, 0, 0.2)
    local spider = guard(40, 0, "order")
    zones.add(spider.force.index, spider.surface_index, "order", area(20, -30, 90, 30))
    local nest = H.spawn_enemy("biter-spawner", -50, 0)
    after_ticks(10, function()
      ai_mod.on_alt_remote(spider, nest.position)
      on_tick(function()
        if not nest.valid and ai_of(spider).state == "zone-patrol" and in_box(spider.position, 20, 90) then
          done()
        end
      end)
    end)
  end)

  test("drag tool adds zones and right-drag removes them", function()
    local player = game.players[1]
    assert(player, "no player available to drive the tool")
    local spider = guard(0, 0, "drag")
    storage.zone_tool_group = { [player.index] = "drag" }
    local event = {
      item = "sh-guard-zone-tool",
      player_index = player.index,
      surface = spider.surface,
      area = area(-30, -30, 30, 30),
    }
    manager_gui.on_zone_selected(event, false)
    assert(#zones.for_group(player.force.index, spider.surface_index, "drag") == 1, "drag did not add a zone")
    manager_gui.on_zone_selected(event, true)
    assert(#zones.for_group(player.force.index, spider.surface_index, "drag") == 0, "right-drag did not remove it")
  end)

  test("fleet manager button hands out the tool and Ctrl-click clears zones", function()
    local player = H.player_character_to(0, 10)
    assert(player, "no player available to open the manager")
    local spider = guard(0, 0, "button")
    assert(player.surface.index == spider.surface_index, "player is on another surface")
    after_test(function()
      manager_gui.close(player)
      player.clear_cursor()
      H.park_character()
    end)

    local function find_button(element)
      if element.tags.sh_mgr == "sh-mgr-zone" and element.tags.sh_group == "button" then
        return element
      end
      for _, child in pairs(element.children) do
        local found = find_button(child)
        if found then return found end
      end
    end
    local function click(control)
      manager_gui.open(player)
      local button = find_button(player.gui.screen[manager_gui.FRAME_NAME])
      assert(button, "no guard zone button on the group card")
      manager_gui.on_gui_click({ element = button, player_index = player.index, control = control })
    end

    click(false)
    assert(player.cursor_stack.valid_for_read and player.cursor_stack.name == "sh-guard-zone-tool", "tool not in cursor")
    assert(storage.zone_tool_group[player.index] == "button", "group not remembered")

    zones.add(player.force.index, spider.surface_index, "button", area(-30, -30, 30, 30))
    click(true)
    assert(#zones.for_group(player.force.index, spider.surface_index, "button") == 0, "Ctrl-click did not clear zones")
  end)

  -- Dwell = ticks between reaching a patrol point and being sent to the next one.
  for _, case in ipairs({
    { name = "the default 3 seconds", pause = 180, min = 180, max = 320 },
    { name = "a configured 8 seconds", pause = 480, min = 480, max = 620 },
    { name = "no time when the pause is 0", pause = 0, min = 0, max = 120 },
  }) do
    test("patrolling hunter stands at each point for " .. case.name, function()
      async(5400)
      set_setting("sh-zone-pause-ticks", case.pause)
      H.zoom_to(0, 0, 0.3)
      local spider = guard(0, -60, "pause") -- starts away from every point
      zones.add(spider.force.index, spider.surface_index, "pause", area(-96, -32, 96, 32))
      local index, arrived, measured = nil, nil, 0
      on_tick(function()
        local ai = ai_of(spider)
        if not ai.route then return end
        if index and ai.route_index ~= index then
          assert(arrived, "left point " .. index .. " without reaching it")
          local dwell = game.tick - arrived
          assert(dwell >= case.min and dwell <= case.max, "stood for " .. dwell .. " ticks")
          measured = measured + 1
          arrived = nil
          if measured == 2 then done() end
        end
        index = ai.route_index
        if not arrived and H.distance(spider.position, ai.route[index]) <= zones.ARRIVAL_RADIUS then
          arrived = game.tick
        end
      end)
    end)
  end

  test("a pausing hunter still attacks an enemy that appears in its zone", function()
    async(5400)
    set_setting("sh-zone-pause-ticks", 3600)
    H.zoom_to(0, 0, 0.3)
    local spider = guard(0, -60, "alert")
    zones.add(spider.force.index, spider.surface_index, "alert", area(-96, -32, 96, 32))
    local nest, pause_ends
    on_tick(function()
      local ai = ai_of(spider)
      if not nest then
        if ai.route_wait_until then
          pause_ends = ai.route_wait_until
          local x = spider.position.x > 0 and -60 or 60
          nest = H.spawn_enemy("biter-spawner", x, 0)
        end
      elseif not nest.valid then
        assert(game.tick < pause_ends, "waited out the pause before attacking")
        done()
      end
    end)
  end)
end)
