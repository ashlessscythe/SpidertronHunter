--- Expanded pure-Lua tests. Run with: lua tests/run.lua
--- Requires no Factorio runtime; scripts that touch game APIs are mocked lightly.

local harness = require("tests.harness")

local USAGE = [[
Usage: lua tests/run.lua [--list] [--run <text>]... [text...]
  --list, -l        print test names without running them
  --run, -r <text>  run only tests whose name contains <text> (case-insensitive; repeatable;
                    bare arguments work too)
  --help, -h        show this help
]]
do
  local patterns, list_only, i = {}, false, 1
  while arg and i <= #arg do
    local a = arg[i]
    if a == "--list" or a == "-l" then
      list_only = true
    elseif a == "--run" or a == "-r" then
      i = i + 1
      if not arg[i] then
        io.stderr:write("missing value for " .. a .. "\n" .. USAGE)
        os.exit(2)
      end
      patterns[#patterns + 1] = arg[i]
    elseif a == "--help" or a == "-h" then
      io.write(USAGE)
      os.exit(0)
    elseif a:sub(1, 1) == "-" then
      io.stderr:write("unknown option " .. a .. "\n" .. USAGE)
      os.exit(2)
    else
      patterns[#patterns + 1] = a
    end
    i = i + 1
  end
  harness.configure({ patterns = patterns, list_only = list_only })
end

package.path = "./?.lua;./?/init.lua;" .. package.path

-- Minimal Factorio-ish globals used by required modules.
storage = storage or {}
game = game or { tick = 0 }
log = log or function() end
script = script or {
  register_on_object_destroyed = function()
    return 1
  end,
}

local util = require("scripts.util")
local schema = require("scripts.schema")
local settings_mod = require("scripts.settings")
local States = require("scripts.states")

---------------------------------------------------------------------------
-- util
---------------------------------------------------------------------------

harness.run("util.distance 3-4-5", function()
  harness.assert_eq(util.distance({ x = 0, y = 0 }, { x = 3, y = 4 }), 5)
end)

harness.run("util.distance_squared", function()
  harness.assert_eq(util.distance_squared({ x = 1, y = 2 }, { x = 4, y = 6 }), 25)
end)

harness.run("util.chunk_key origin / +x / negative", function()
  harness.assert_eq(util.chunk_key({ x = 0, y = 0 }), 0)
  harness.assert_eq(util.chunk_key({ x = 32, y = 0 }), 65536)
  harness.assert_eq(util.chunk_key({ x = -1, y = -1 }), (-1) * 65536 + (-1))
  harness.assert_eq(util.chunk_key({ x = 31.9, y = 0 }), 0)
end)

harness.run("util.is_allowed_spidertron_name denylist", function()
  harness.assert_true(util.is_allowed_spidertron_name("spidertron"))
  harness.assert_true(util.is_allowed_spidertron_name("spidertron-mk2"))
  harness.assert_false(util.is_allowed_spidertron_name("constructron"))
  harness.assert_false(util.is_allowed_spidertron_name("constructron-rocket-powered"))
  harness.assert_false(util.is_allowed_spidertron_name("deconstructron"))
  harness.assert_false(util.is_allowed_spidertron_name("ss-docked-spidertron"))
  harness.assert_false(util.is_allowed_spidertron_name(nil))
end)

harness.run("util.is_valid_spidertron", function()
  harness.assert_false(util.is_valid_spidertron(nil))
  harness.assert_false(util.is_valid_spidertron({ valid = false }))
  harness.assert_false(util.is_valid_spidertron({
    valid = true,
    type = "car",
    name = "spidertron",
  }))
  harness.assert_false(util.is_valid_spidertron({
    valid = true,
    type = "spider-vehicle",
    name = "constructron",
  }))
  harness.assert_true(util.is_valid_spidertron({
    valid = true,
    type = "spider-vehicle",
    name = "spidertron",
  }))
end)

harness.run("util.defense_ratio hull only", function()
  local spider = { valid = true, health = 500, max_health = 1000 }
  harness.assert_near(util.defense_ratio(spider, false), 0.5)
end)

harness.run("util.defense_ratio with shields", function()
  local spider = {
    valid = true,
    health = 500,
    max_health = 1000,
    grid = {
      equipment = {
        { max_shield = 100, shield = 50 },
        { max_shield = 0, shield = 0 },
        { max_shield = 50, shield = 25 },
      },
    },
  }
  -- (500+50+25) / (1000+100+50) = 575/1150
  harness.assert_near(util.defense_ratio(spider, true), 575 / 1150)
end)

harness.run("util.for_n_of iterates and resumes", function()
  local tbl = { a = 1, b = 2, c = 3, d = 4 }
  local seen = {}
  local cursor, _, done = util.for_n_of(tbl, nil, 2, function(v, k)
    seen[k] = v
  end)
  harness.assert_false(done)
  local count = 0
  for _ in pairs(seen) do
    count = count + 1
  end
  harness.assert_eq(count, 2)

  local seen2 = {}
  cursor, _, done = util.for_n_of(tbl, cursor, 10, function(v, k)
    seen2[k] = v
  end)
  harness.assert_true(done)
  local count2 = 0
  for _ in pairs(seen2) do
    count2 = count2 + 1
  end
  harness.assert_eq(count2, 2)
end)

---------------------------------------------------------------------------
-- settings defaults
---------------------------------------------------------------------------

harness.run("settings DEFAULTS cover combat + retreat + scout", function()
  local d = settings_mod.DEFAULTS
  harness.assert_eq(d.combat_style, "strafe")
  harness.assert_eq(d.combat_range, 22)
  harness.assert_eq(d.post_combat_linger_ticks, 900)
  harness.assert_eq(d.retreat_health_percent, 25)
  harness.assert_true(d.retreat_include_shields)
  harness.assert_false(d.reengage_after_retreat)
  harness.assert_true(d.restock_enabled)
  harness.assert_eq(d.restock_ammo_percent, 20)
  harness.assert_false(d.sticky_home_on_first_enable)
  harness.assert_eq(d.scan_interval, 60)
  harness.assert_eq(d.spiders_per_think, 8)
  harness.assert_eq(d.scout_algorithm, "frontier")
  harness.assert_eq(d.scout_max_distance, 1024)
  harness.assert_eq(d.scout_standoff_distance, 48)
  harness.assert_true(d.scout_auto_resume)
end)

---------------------------------------------------------------------------
-- FSM states
---------------------------------------------------------------------------

harness.run("ten FSM state constants", function()
  local names = {
    States.IDLE,
    States.PATROL,
    States.SEARCH,
    States.MOVING,
    States.ATTACKING,
    States.RETURNING,
    States.RESTOCKING,
    States.REENGAGING,
    States.WAITING,
    States.SCOUT_EXPLORE,
  }
  harness.assert_eq(#names, 10)
  for i = 1, #names do
    harness.assert_true(schema.VALID_STATES[names[i]], names[i])
  end
end)

harness.run("States.transition invokes exit/enter", function()
  local log = {}
  States.register("test_a", {
    enter = function()
      log[#log + 1] = "a_enter"
    end,
    exit = function()
      log[#log + 1] = "a_exit"
    end,
    update = function() end,
  })
  States.register("test_b", {
    enter = function()
      log[#log + 1] = "b_enter"
    end,
    exit = function()
      log[#log + 1] = "b_exit"
    end,
    update = function() end,
  })
  local ai = { state = "test_a" }
  game.tick = 42
  States.transition(ai, "test_b")
  harness.assert_eq(ai.state, "test_b")
  harness.assert_eq(ai.state_entered_tick, 42)
  harness.assert_eq(log[1], "a_exit")
  harness.assert_eq(log[2], "b_enter")
end)

---------------------------------------------------------------------------
-- scanner pursuit gating (mirrored pure logic)
---------------------------------------------------------------------------

harness.run("allowed_target near-home vs deployed", function()
  local NEAR_HOME = 64
  local function allowed(home, spider_pos, enemy_pos, max_pursuit, search_radius)
    if util.distance(spider_pos, enemy_pos) > search_radius then
      return false
    end
    if util.distance(home, spider_pos) <= NEAR_HOME then
      return util.distance(home, enemy_pos) <= max_pursuit
    end
    return true
  end

  local home = { x = 0, y = 0 }
  -- Near home: reject enemy beyond max_pursuit even if within search_radius of spider.
  harness.assert_false(allowed(home, { x = 10, y = 0 }, { x = 600, y = 0 }, 512, 256))
  -- Near home: accept enemy within max_pursuit and search_radius.
  harness.assert_true(allowed(home, { x = 10, y = 0 }, { x = 200, y = 0 }, 512, 256))
  -- Deployed: accept enemy within search_radius regardless of home distance.
  harness.assert_true(allowed(home, { x = 100, y = 0 }, { x = 300, y = 0 }, 512, 256))
  -- Still reject beyond search_radius when deployed.
  harness.assert_false(allowed(home, { x = 100, y = 0 }, { x = 400, y = 0 }, 512, 256))
end)

---------------------------------------------------------------------------
-- soft claim scoring
---------------------------------------------------------------------------

harness.run("soft claim prefers unclaimed then nearest", function()
  local function score_entry(dsq, claimer, spider_unit, prioritization, entry_type)
    local score = dsq
    if claimer and claimer ~= spider_unit then
      score = score + 1e6
    end
    if prioritization == "spawners-first" then
      if entry_type == "unit-spawner" then
        score = score - 1e10
      elseif entry_type == "turret" then
        score = score - 1e9
      end
    elseif prioritization == "units-first" and entry_type == "unit" then
      score = score - 1e10
    end
    return score
  end

  local unclaimed = score_entry(100, nil, 1, "nearest", "unit")
  local claimed = score_entry(100, 2, 1, "nearest", "unit")
  harness.assert_true(unclaimed < claimed)

  local spawner = score_entry(500, nil, 1, "spawners-first", "unit-spawner")
  local unit = score_entry(10, nil, 1, "spawners-first", "unit")
  harness.assert_true(spawner < unit)
end)

---------------------------------------------------------------------------
-- combat reposition timing (pure)
---------------------------------------------------------------------------

harness.run("combat should_reposition spacing + pause", function()
  local function should_reposition(ai, dist, range, style, tick, move_interval, pause, urgent)
    if urgent then
      return true
    end
    if dist < range * 0.65 or dist > range * 1.35 then
      if not ai.combat_next_move_tick or tick >= ai.combat_next_move_tick then
        return true
      end
    end
    if style == "hold" then
      return false
    end
    local last = ai.combat_last_move_tick or 0
    if tick < last + pause then
      return false
    end
    if tick < last + move_interval then
      return false
    end
    return true
  end

  local ai = { combat_last_move_tick = 100, combat_next_move_tick = 145 }
  harness.assert_true(should_reposition(ai, 5, 22, "strafe", 200, 90, 45, false)) -- too close
  harness.assert_false(should_reposition(ai, 22, 22, "hold", 200, 90, 45, false))
  harness.assert_false(should_reposition(ai, 22, 22, "strafe", 120, 90, 45, false)) -- in pause
  harness.assert_true(should_reposition(ai, 22, 22, "strafe", 200, 90, 45, false))
  harness.assert_true(should_reposition(ai, 22, 22, "strafe", 100, 90, 45, true)) -- acid
end)

harness.run("combat flank_sign deterministic by unit_number", function()
  local function flank_sign(unit_number)
    return (unit_number % 2 == 0) and 1 or -1
  end
  harness.assert_eq(flank_sign(2), 1)
  harness.assert_eq(flank_sign(3), -1)
end)

---------------------------------------------------------------------------
-- multi-select toggle policy
---------------------------------------------------------------------------

harness.run("multi-select: any off → enable all; all on → disable all", function()
  local function decide(enabled_flags)
    local all_enabled = true
    for i = 1, #enabled_flags do
      if not enabled_flags[i] then
        all_enabled = false
        break
      end
    end
    return all_enabled and "disable" or "enable"
  end
  harness.assert_eq(decide({ true, true, true }), "disable")
  harness.assert_eq(decide({ true, false, true }), "enable")
  harness.assert_eq(decide({ false, false }), "enable")
end)

---------------------------------------------------------------------------
-- toggle debounce
---------------------------------------------------------------------------

harness.run("toggle debounce one per player per tick", function()
  local last = {}
  local function should_handle(player_index, tick)
    if last[player_index] == tick then
      return false
    end
    last[player_index] = tick
    return true
  end
  harness.assert_true(should_handle(1, 10))
  harness.assert_false(should_handle(1, 10))
  harness.assert_true(should_handle(2, 10))
  harness.assert_true(should_handle(1, 11))
end)

---------------------------------------------------------------------------
-- path queue: one pending job per spider
---------------------------------------------------------------------------

harness.run("path queue replaces older job for same spider", function()
  local function enqueue(queue, item)
    local dst = {}
    for i = 1, #queue do
      if queue[i].unit_number ~= item.unit_number then
        dst[#dst + 1] = queue[i]
      end
    end
    dst[#dst + 1] = item
    return dst
  end

  local q = {
    { unit_number = 1, goal = { x = 0, y = 0 } },
    { unit_number = 2, goal = { x = 1, y = 1 } },
  }
  q = enqueue(q, { unit_number = 1, goal = { x = 9, y = 9 } })
  harness.assert_eq(#q, 2)
  harness.assert_eq(q[1].unit_number, 2)
  harness.assert_eq(q[2].unit_number, 1)
  harness.assert_eq(q[2].goal.x, 9)
end)

harness.run("path queue clear_queue_for filters one spider", function()
  local function clear_for(queue, unit_number)
    local dst = {}
    for i = 1, #queue do
      if queue[i].unit_number ~= unit_number then
        dst[#dst + 1] = queue[i]
      end
    end
    return dst
  end
  local q = {
    { unit_number = 1 },
    { unit_number = 2 },
    { unit_number = 1 },
  }
  q = clear_for(q, 1)
  harness.assert_eq(#q, 1)
  harness.assert_eq(q[1].unit_number, 2)
end)

---------------------------------------------------------------------------
-- after-combat linger
---------------------------------------------------------------------------

harness.run("after_combat_clear linger then return", function()
  local function after_combat_clear(ai, tick, return_home, linger)
    if not return_home then
      ai.post_combat_since = nil
      return "patrol"
    end
    ai.post_combat_since = ai.post_combat_since or tick
    if tick - ai.post_combat_since >= linger then
      ai.post_combat_since = nil
      return "returning"
    end
    return "patrol"
  end

  local ai = {}
  harness.assert_eq(after_combat_clear(ai, 100, true, 900), "patrol")
  harness.assert_eq(ai.post_combat_since, 100)
  harness.assert_eq(after_combat_clear(ai, 999, true, 900), "patrol")
  harness.assert_eq(after_combat_clear(ai, 1000, true, 900), "returning")
  harness.assert_eq(ai.post_combat_since, nil)
  harness.assert_eq(after_combat_clear({}, 0, false, 900), "patrol")
end)

---------------------------------------------------------------------------
-- tactical retreat threshold
---------------------------------------------------------------------------

harness.run("tactical retreat when below threshold", function()
  local function should_retreat(ratio, threshold_percent)
    if threshold_percent <= 0 then
      return false
    end
    return ratio * 100 < threshold_percent
  end
  harness.assert_true(should_retreat(0.2, 25))
  harness.assert_false(should_retreat(0.5, 25))
  harness.assert_false(should_retreat(0.1, 0))
end)

harness.run("low ammo return when below threshold", function()
  local logistics = require("scripts.logistics")
  local function should_return_for_ammo(opts)
    if opts.scout or not opts.restock_enabled then
      return false
    end
    if opts.near_home then
      return false
    end
    local ratio = logistics.ratio_from_counts(opts.current, opts.desired)
    return logistics.ratio_at_or_below_percent(ratio, opts.percent)
  end
  -- Request 10 rockets, 20% → return at 2 (empty stacks irrelevant).
  harness.assert_eq(logistics.ratio_from_counts(2, 10), 0.2)
  harness.assert_true(logistics.ratio_at_or_below_percent(0.2, 20))
  harness.assert_false(logistics.ratio_at_or_below_percent(0.3, 20))
  harness.assert_false(logistics.ratio_at_or_below_percent(0.0, 0))
  harness.assert_true(should_return_for_ammo({
    restock_enabled = true,
    percent = 20,
    current = 2,
    desired = 10,
    near_home = false,
    scout = false,
  }))
  harness.assert_false(should_return_for_ammo({
    restock_enabled = true,
    percent = 20,
    current = 3,
    desired = 10,
    near_home = false,
    scout = false,
  }))
  harness.assert_false(should_return_for_ammo({
    restock_enabled = true,
    percent = 20,
    current = 2,
    desired = 10,
    near_home = true,
    scout = false,
  }))
  harness.assert_false(should_return_for_ammo({
    restock_enabled = false,
    percent = 20,
    current = 0,
    desired = 10,
    near_home = false,
    scout = false,
  }))
  harness.assert_false(should_return_for_ammo({
    restock_enabled = true,
    percent = 0,
    current = 0,
    desired = 10,
    near_home = false,
    scout = false,
  }))
  harness.assert_false(should_return_for_ammo({
    restock_enabled = true,
    percent = 20,
    current = 0,
    desired = 10,
    near_home = false,
    scout = true,
  }))
  -- Enable baseline fallback: 50 on activate, 10 left → 20%.
  harness.assert_eq(logistics.ratio_from_counts(10, 50), 0.2)
  -- Quality keys must distinguish legendary vs normal.
  harness.assert_eq(logistics.ammo_request_key("rocket", "legendary"), "rocket\0legendary")
  harness.assert_true(
    logistics.ammo_request_key("rocket", "legendary")
      ~= logistics.ammo_request_key("rocket", "normal")
  )
end)

harness.run("re-engage after restock only when toggled and origin set", function()
  local function next_after_restock(reengage, has_origin)
    if reengage and has_origin then
      return "reengaging"
    end
    return "patrol"
  end
  harness.assert_eq(next_after_restock(false, true), "patrol")
  harness.assert_eq(next_after_restock(true, false), "patrol")
  harness.assert_eq(next_after_restock(true, true), "reengaging")
  harness.assert_eq(next_after_restock(false, false), "patrol")
end)

---------------------------------------------------------------------------
-- schema / migrations
---------------------------------------------------------------------------

harness.run("schema.ensure_storage creates expected keys", function()
  storage = {}
  schema.ensure_storage()
  harness.assert_true(type(storage.spiders) == "table")
  harness.assert_true(type(storage.enemy_cache) == "table")
  harness.assert_true(type(storage.target_claims) == "table")
  harness.assert_true(type(storage.path_queue) == "table")
  harness.assert_true(type(storage.path_requests) == "table")
  harness.assert_true(type(storage.path_statuses) == "table")
  harness.assert_true(type(storage.destroy_regs) == "table")
  harness.assert_eq(storage.next_cache_id, 1)
end)

harness.run("schema.migrate_ai_records sanitizes bad state and claims", function()
  storage = {
    spiders = {
      [10] = {
        state = "bogus",
        home = { x = 5 },
        combat_style = "spin",
        keep_player_destination = true,
        pending_goal = { x = 1, y = 2 },
      },
      [11] = {
        state = "attacking",
        home = { surface_index = 2, x = 1, y = 2 },
        combat_style = "flank",
      },
    },
    target_claims = {
      [100] = 10,
      [101] = 999, -- orphan
    },
    path_requests = { [1] = {} },
    path_statuses = { [10] = {} },
    path_queue = { { unit_number = 10 } },
  }
  schema.migrate_ai_records()

  harness.assert_eq(storage.spiders[10].state, "idle")
  harness.assert_eq(storage.spiders[10].home.y, 0)
  harness.assert_eq(storage.spiders[10].home.surface_index, 1)
  harness.assert_false(storage.spiders[10].home_sticky)
  harness.assert_eq(storage.spiders[10].role, "hunter")
  harness.assert_eq(storage.spiders[10].combat_style, nil)
  harness.assert_eq(storage.spiders[10].keep_player_destination, nil)
  harness.assert_eq(storage.spiders[10].pending_goal, nil)
  harness.assert_eq(type(storage.spiders[10].waypoints), "table")
  harness.assert_eq(storage.spiders[11].state, "attacking")
  harness.assert_eq(storage.spiders[11].combat_style, "flank")
  harness.assert_false(storage.spiders[11].home_sticky)
  harness.assert_eq(storage.target_claims[100], 10)
  harness.assert_eq(storage.target_claims[101], nil)
  harness.assert_eq(#storage.path_queue, 0)
  harness.assert_eq(next(storage.path_requests), nil)
end)

---------------------------------------------------------------------------
-- Scout algo helpers (pure)
---------------------------------------------------------------------------

local scout = require("scripts.scout")

harness.run("scout.nearest_within picks closest under max", function()
  local center = { x = 0, y = 0 }
  local picked = scout.nearest_within(center, 100, {
    { x = 80, y = 0 },
    { x = 10, y = 0 },
    { x = 200, y = 0 },
  })
  harness.assert_eq(picked.x, 10)
  harness.assert_eq(picked.y, 0)
  harness.assert_eq(scout.nearest_within(center, 5, { { x = 80, y = 0 } }), nil)
end)

harness.run("scout.lawnmower_next advances strips and flips dir", function()
  local center = { x = 0, y = 0 }
  local g1, c1 = scout.lawnmower_next(center, 96, 48, nil)
  harness.assert_true(g1.x > 0)
  harness.assert_eq(c1.strip, 1)
  harness.assert_eq(c1.dir, -1)
  local g2, c2 = scout.lawnmower_next(center, 96, 48, c1)
  harness.assert_true(g2.x < 0)
  harness.assert_eq(c2.strip, 2)
  harness.assert_eq(c2.dir, 1)
end)

harness.run("scout.spiral_next expands then wraps at max", function()
  local center = { x = 0, y = 0 }
  local g0, c0 = scout.spiral_next(center, 200, 32, nil)
  harness.assert_eq(g0.x, 0)
  harness.assert_eq(g0.y, 0)
  harness.assert_eq(c0.index, 1)
  local g1 = scout.spiral_next(center, 200, 32, c0)
  harness.assert_true(util.distance(center, g1) > 0)
  local _, wrap = scout.spiral_next(center, 32, 32, { index = 9999 })
  harness.assert_eq(wrap.index, 0)
end)

harness.run("scout waypoint queue FIFO", function()
  local ai = { waypoints = {} }
  scout.add_waypoint(ai, { x = 1, y = 2 })
  scout.add_waypoint(ai, { x = 3, y = 4 })
  harness.assert_true(scout.has_waypoints(ai))
  local a = scout.peek_waypoint(ai)
  harness.assert_eq(a.x, 1)
  harness.assert_eq(scout.pop_waypoint(ai).x, 1)
  harness.assert_eq(scout.pop_waypoint(ai).y, 4)
  harness.assert_false(scout.has_waypoints(ai))
  scout.clear_waypoints(ai)
  harness.assert_eq(scout.pop_waypoint(ai), nil)
end)

harness.run("scout.has_weapons ammo and laser defense", function()
  harness.assert_false(scout.has_weapons(nil))
  harness.assert_false(scout.has_weapons({
    valid = true,
    get_inventory = function()
      return { is_empty = function() return true end }
    end,
  }))
  harness.assert_true(scout.has_weapons({
    valid = true,
    get_inventory = function()
      return { is_empty = function() return false end }
    end,
  }))
  harness.assert_true(scout.has_weapons({
    valid = true,
    get_inventory = function()
      return { is_empty = function() return true end }
    end,
    grid = { equipment = { { type = "energy-shield-equipment" }, { type = "active-defense-equipment" } } },
  }))
  harness.assert_false(scout.has_weapons({
    valid = true,
    get_inventory = function()
      return { is_empty = function() return true end }
    end,
    grid = { equipment = { { type = "energy-shield-equipment" } } },
  }))
end)

harness.run("scout avoid list blocks retry of same corridor", function()
  game.tick = 100
  local ai = { scout_avoid = {} }
  scout.remember_avoid(ai, { x = 50, y = 0 }, 500)
  harness.assert_true(scout.is_avoided(ai, { x = 55, y = 0 }, 20))
  harness.assert_false(scout.is_avoided(ai, { x = 200, y = 0 }, 20))
  local filtered = scout.filter_avoided_candidates(
    { { x = 50, y = 0 }, { x = 200, y = 0 } },
    ai.scout_avoid,
    20,
    100
  )
  harness.assert_eq(#filtered, 1)
  harness.assert_eq(filtered[1].x, 200)
  game.tick = 700
  scout.prune_avoid(ai)
  harness.assert_eq(#ai.scout_avoid, 0)
end)

harness.run("scout.goal_timed_out after TTL", function()
  game.tick = 1000
  local ai = { scout_goal = { x = 1, y = 2 }, scout_goal_set_tick = 100 }
  harness.assert_false(scout.goal_timed_out(ai))
  harness.assert_false(scout.goal_timed_out({}))
  game.tick = 100 + scout.GOAL_TIMEOUT_TICKS
  harness.assert_true(scout.goal_timed_out(ai))
  scout.abandon_timed_out_goal(ai)
  harness.assert_eq(ai.scout_goal, nil)
  harness.assert_eq(ai.scout_goal_set_tick, nil)
end)

local pathfinder = require("scripts.pathfinder")

harness.run("pathfinder.path_targets_for_role scout vs hunter", function()
  local land = { x = 5, y = 5 }
  local goal = { x = 0, y = 0 }

  local p, f = pathfinder.path_targets_for_role("scout", land, goal)
  harness.assert_eq(p.x, 5)
  harness.assert_eq(f.x, 5)

  p, f = pathfinder.path_targets_for_role("hunter", land, goal)
  harness.assert_eq(p.x, 5)
  harness.assert_eq(f.x, 0)

  p, f = pathfinder.path_targets_for_role("scout", nil, goal)
  harness.assert_eq(p, nil)
  harness.assert_eq(f, nil)

  p, f = pathfinder.path_targets_for_role("hunter", nil, goal)
  harness.assert_eq(p.x, 0)
  harness.assert_eq(f.x, 0)

  p, f = pathfinder.path_targets_for_role(nil, nil, goal)
  harness.assert_eq(p.x, 0)
  harness.assert_eq(f.x, 0)
end)

harness.run("pathfinder.find_walkable_near nil without legs or entity", function()
  harness.assert_eq(pathfinder.find_walkable_near(nil, { x = 0, y = 0 }), nil)
  harness.assert_eq(
    pathfinder.find_walkable_near({
      valid = true,
      type = "spider-vehicle",
      name = "spidertron",
      get_spider_legs = function()
        return {}
      end,
    }, { x = 0, y = 0 }),
    nil
  )
end)

harness.run("pathfinder.find_walkable_near snaps via find_non_colliding_position", function()
  local called_with = nil
  local spider = {
    valid = true,
    type = "spider-vehicle",
    name = "spidertron",
    get_spider_legs = function()
      return { { valid = true, name = "spidertron-leg-1" } }
    end,
    surface = {
      find_non_colliding_position = function(name, goal, radius, _step)
        called_with = { name = name, goal = goal, radius = radius }
        return { x = 12, y = 8 }
      end,
    },
  }
  local pos = pathfinder.find_walkable_near(spider, { x = 10, y = 0 }, 32)
  harness.assert_eq(called_with.name, "spidertron-leg-1")
  harness.assert_eq(called_with.goal.x, 10)
  harness.assert_eq(called_with.radius, 32)
  harness.assert_eq(pos.x, 12)
  harness.assert_eq(pos.y, 8)

  spider.surface.find_non_colliding_position = function()
    return nil
  end
  harness.assert_eq(pathfinder.find_walkable_near(spider, { x = 99, y = 99 }, 16), nil)
end)

harness.run("scout.ensure_walkable_goal rejects ocean and accepts land snap", function()
  game.tick = 10
  local orig = pathfinder.find_walkable_near
  local spider = { valid = true, type = "spider-vehicle", name = "spidertron" }

  pathfinder.find_walkable_near = function()
    return nil
  end
  local ai = { scout_avoid = {} }
  harness.assert_eq(scout.ensure_walkable_goal(ai, spider, { x = 99, y = 99 }), nil)
  harness.assert_true(scout.is_avoided(ai, { x = 99, y = 99 }, 5))

  pathfinder.find_walkable_near = function()
    return { x = 100, y = 101 }
  end
  local snapped = scout.ensure_walkable_goal(ai, spider, { x = 50, y = 50 })
  harness.assert_eq(snapped.x, 100)
  harness.assert_eq(snapped.y, 101)

  pathfinder.find_walkable_near = orig
end)

harness.run("scout.consume_path_failure blacklists goals and clears state", function()
  game.tick = 50
  local ai = {
    path_failed_goal = { x = 10, y = 10 },
    scout_goal = { x = 20, y = 20 },
    scout_goal_kind = "explore",
    scout_goal_set_tick = 1,
    scout_avoid = {},
  }
  harness.assert_true(scout.consume_path_failure(ai))
  harness.assert_eq(ai.path_failed_goal, nil)
  harness.assert_eq(ai.scout_goal, nil)
  harness.assert_eq(ai.scout_goal_kind, nil)
  harness.assert_eq(ai.scout_goal_set_tick, nil)
  harness.assert_true(scout.is_avoided(ai, { x = 10, y = 10 }, 5))
  harness.assert_true(scout.is_avoided(ai, { x = 20, y = 20 }, 5))
  harness.assert_false(scout.consume_path_failure(ai))
end)

harness.run("scout.consume_path_failure pops blocked waypoint", function()
  game.tick = 50
  local ai = {
    path_failed_goal = { x = 1, y = 1 },
    scout_goal = { x = 1, y = 1 },
    scout_goal_kind = "waypoint",
    waypoints = { { x = 1, y = 1 }, { x = 5, y = 5 } },
    scout_avoid = {},
  }
  scout.consume_path_failure(ai)
  harness.assert_eq(#ai.waypoints, 1)
  harness.assert_eq(ai.waypoints[1].x, 5)
end)

harness.run("scout.abandon_timed_out_goal blacklists and pops waypoint", function()
  game.tick = 50
  local ai = {
    scout_goal = { x = 3, y = 3 },
    scout_goal_kind = "waypoint",
    scout_goal_set_tick = 1,
    waypoints = { { x = 3, y = 3 }, { x = 7, y = 7 } },
    path_failed_goal = { x = 9, y = 9 },
    scout_avoid = {},
  }
  scout.abandon_timed_out_goal(ai)
  harness.assert_eq(ai.scout_goal, nil)
  harness.assert_eq(ai.path_failed_goal, nil)
  harness.assert_eq(ai.scout_goal_kind, nil)
  harness.assert_eq(#ai.waypoints, 1)
  harness.assert_eq(ai.waypoints[1].x, 7)
  harness.assert_true(scout.is_avoided(ai, { x = 3, y = 3 }, 5))
end)

harness.run("scout.safe_detour steps away from threat", function()
  local from = { x = 10, y = 0 }
  local threat = { x = 0, y = 0 }
  local detour = scout.safe_detour(from, threat, 20)
  harness.assert_true(detour.x > from.x)
  harness.assert_near(detour.y, 0)
end)

---------------------------------------------------------------------------
-- Sticky home
---------------------------------------------------------------------------

harness.run("sticky home enable policy", function()
  --- Mirrors ai.enable home assignment.
  local function apply_home_on_enable(ai, spider_pos, sticky_setting)
    if not sticky_setting or not ai.home_sticky then
      ai.home = {
        surface_index = spider_pos.surface_index,
        x = spider_pos.x,
        y = spider_pos.y,
      }
      if sticky_setting then
        ai.home_sticky = true
      end
    end
  end

  local function set_home(ai, pos)
    ai.home = { surface_index = pos.surface_index, x = pos.x, y = pos.y }
    ai.home_sticky = true
  end

  local function clear_home(ai)
    ai.home_sticky = false
  end

  -- Sticky off: always overwrite, never pin via enable.
  local ai_off = {
    home = { surface_index = 1, x = 0, y = 0 },
    home_sticky = false,
  }
  apply_home_on_enable(ai_off, { surface_index = 1, x = 10, y = 20 }, false)
  harness.assert_eq(ai_off.home.x, 10)
  harness.assert_eq(ai_off.home.y, 20)
  harness.assert_false(ai_off.home_sticky)
  apply_home_on_enable(ai_off, { surface_index = 1, x = 99, y = 88 }, false)
  harness.assert_eq(ai_off.home.x, 99)
  harness.assert_eq(ai_off.home.y, 88)

  -- Sticky on + unpinned: capture and pin.
  local ai_on = {
    home = { surface_index = 1, x = 0, y = 0 },
    home_sticky = false,
  }
  apply_home_on_enable(ai_on, { surface_index = 1, x = 5, y = 6 }, true)
  harness.assert_eq(ai_on.home.x, 5)
  harness.assert_eq(ai_on.home.y, 6)
  harness.assert_true(ai_on.home_sticky)

  -- Sticky on + pinned: keep home across re-enable.
  apply_home_on_enable(ai_on, { surface_index = 1, x = 100, y = 200 }, true)
  harness.assert_eq(ai_on.home.x, 5)
  harness.assert_eq(ai_on.home.y, 6)
  harness.assert_true(ai_on.home_sticky)

  -- Clear then enable refreshes.
  clear_home(ai_on)
  harness.assert_false(ai_on.home_sticky)
  apply_home_on_enable(ai_on, { surface_index = 1, x = 7, y = 8 }, true)
  harness.assert_eq(ai_on.home.x, 7)
  harness.assert_eq(ai_on.home.y, 8)
  harness.assert_true(ai_on.home_sticky)

  -- Set home pins even when sticky setting is off.
  local ai_set = {
    home = { surface_index = 1, x = 1, y = 1 },
    home_sticky = false,
  }
  set_home(ai_set, { surface_index = 2, x = 3, y = 4 })
  harness.assert_eq(ai_set.home.x, 3)
  harness.assert_eq(ai_set.home.y, 4)
  harness.assert_eq(ai_set.home.surface_index, 2)
  harness.assert_true(ai_set.home_sticky)
end)

---------------------------------------------------------------------------
-- GUI style index
---------------------------------------------------------------------------

harness.run("combat style dropdown index", function()
  local STYLE_ORDER = { "hold", "strafe", "circle", "flank" }
  local function style_index(style)
    for i = 1, #STYLE_ORDER do
      if STYLE_ORDER[i] == style then
        return i
      end
    end
    return 2
  end
  harness.assert_eq(style_index("hold"), 1)
  harness.assert_eq(style_index("strafe"), 2)
  harness.assert_eq(style_index("circle"), 3)
  harness.assert_eq(style_index("flank"), 4)
  harness.assert_eq(style_index("unknown"), 2)
end)

---------------------------------------------------------------------------
-- patrols soft-dep handoff
---------------------------------------------------------------------------

local patrols = require("scripts.patrols")

local function stub_patrols_remote(state)
  remote = {
    interfaces = {
      SpidertronPatrols = {
        get_patrol_data = true,
        set_on_patrol = true,
      },
    },
    call = function(iface, fn, spidertron, arg)
      harness.assert_eq(iface, "SpidertronPatrols")
      if fn == "get_patrol_data" then
        return { on_patrol = state.on_patrol, waypoints = state.waypoints or {} }
      end
      if fn == "set_on_patrol" then
        state.last_set = arg
        if arg then
          state.on_patrol = state.on_patrol or {}
        else
          state.on_patrol = nil
        end
        return
      end
      error("unknown remote " .. tostring(fn))
    end,
  }
  return state
end

harness.run("patrols no-op when interface absent", function()
  remote = { interfaces = {} }
  local spider = { valid = true }
  harness.assert_false(patrols.is_available())
  harness.assert_eq(patrols.get_was_auto(spider), nil)
  harness.assert_eq(patrols.capture_was_auto(spider), nil)
  harness.assert_false(patrols.set_manual(spider))
  harness.assert_false(patrols.restore(spider, true))
  harness.assert_false(patrols.restore(spider, false))
  harness.assert_false(patrols.restore(spider, nil))
end)

harness.run("patrols get_was_auto true/false", function()
  local state = stub_patrols_remote({ on_patrol = {} })
  harness.assert_true(patrols.get_was_auto({}))
  state.on_patrol = nil
  harness.assert_false(patrols.get_was_auto({}))
end)

harness.run("patrols capture assumes manual when read fails (no GUI)", function()
  -- Mirrors SpidertronPatrols remote that calls get_patrol_data but omits return.
  remote = {
    interfaces = {
      SpidertronPatrols = {
        get_patrol_data = true,
        set_on_patrol = true,
      },
    },
    call = function(iface, fn, spidertron, arg)
      if fn == "get_patrol_data" then
        return nil
      end
      if fn == "set_on_patrol" then
        remote._last_set = arg
        return
      end
    end,
  }
  game = { players = {} }
  harness.assert_true(patrols.is_available())
  harness.assert_eq(patrols.get_was_auto({}), nil)
  harness.assert_false(patrols.capture_was_auto({}))
  harness.assert_true(patrols.set_manual({}))
  harness.assert_eq(remote._last_set, false)
  -- Must not flip manual schedules to auto on disable.
  harness.assert_false(patrols.restore({}, false))
  harness.assert_eq(remote._last_set, false)
end)

harness.run("patrols capture reads open schedule switch", function()
  remote = {
    interfaces = {
      SpidertronPatrols = {
        get_patrol_data = true,
        set_on_patrol = true,
      },
    },
    call = function()
      return nil
    end,
  }
  local spider = { name = "spider" }
  local switch = {
    valid = true,
    name = "on_patrol_switch",
    type = "switch",
    switch_state = "left",
    children = {},
  }
  game = {
    players = {
      {
        valid = true,
        opened = spider,
        gui = {
          relative = {
            ["sp-relative-frame"] = {
              valid = true,
              name = "sp-relative-frame",
              children = { switch },
            },
          },
        },
      },
    },
  }
  harness.assert_true(patrols.capture_was_auto(spider))
  switch.switch_state = "right"
  harness.assert_false(patrols.capture_was_auto(spider))
end)

harness.run("patrols set_manual and restore previous auto", function()
  local state = stub_patrols_remote({ on_patrol = {} })
  harness.assert_true(patrols.capture_was_auto({}))
  harness.assert_true(patrols.set_manual({}))
  harness.assert_eq(state.last_set, false)
  harness.assert_eq(state.on_patrol, nil)
  harness.assert_true(patrols.restore({}, true))
  harness.assert_eq(state.last_set, true)
  harness.assert_true(state.on_patrol ~= nil)
end)

harness.run("patrols restore only when was auto", function()
  local state = stub_patrols_remote({ on_patrol = nil })
  harness.assert_false(patrols.capture_was_auto({}))
  harness.assert_false(patrols.restore({}, false))
  harness.assert_eq(state.last_set, nil)
  harness.assert_false(patrols.restore({}, nil))
  harness.assert_eq(state.last_set, nil)
end)

harness.run("patrols pcall survives remote errors", function()
  remote = {
    interfaces = {
      SpidertronPatrols = {
        get_patrol_data = true,
        set_on_patrol = true,
      },
    },
    call = function()
      error("boom")
    end,
  }
  game = { players = {} }
  harness.assert_eq(patrols.get_was_auto({}), nil)
  -- Unreadable → assume manual (do not restore auto)
  harness.assert_false(patrols.capture_was_auto({}))
  harness.assert_false(patrols.set_manual({}))
  harness.assert_false(patrols.restore({}, true))
end)

---------------------------------------------------------------------------
-- info.json / packaging name
---------------------------------------------------------------------------

harness.run("info.json name and version for portal zip", function()
  local f = assert(io.open("info.json", "r"))
  local raw = f:read("*a")
  f:close()
  local name = raw:match('"name"%s*:%s*"([^"]+)"')
  local version = raw:match('"version"%s*:%s*"([^"]+)"')
  harness.assert_eq(name, "SpidertronHunter")
  harness.assert_true(version:match("^%d+%.%d+%.%d+$") ~= nil, "semver")
  local zip = name .. "_" .. version .. ".zip"
  harness.assert_eq(zip, "SpidertronHunter_" .. version .. ".zip")
end)

harness.run("data-final-fixes.lua exists for collision layer", function()
  local f = io.open("data-final-fixes.lua", "r")
  harness.assert_true(f ~= nil, "missing data-final-fixes.lua")
  if f then
    f:close()
  end
end)

harness.run("migration files exist for schema versions", function()
  for _, ver in ipairs({ "0.1.0", "0.1.5", "0.1.7", "0.1.9", "0.1.15", "0.1.20" }) do
    local path = "migrations/" .. ver .. ".lua"
    local f = io.open(path, "r")
    harness.assert_true(f ~= nil, "missing " .. path)
    if f then
      f:close()
    end
  end
end)

---------------------------------------------------------------------------
-- ai Ctrl+RMB lake-aware (on_alt_remote)
---------------------------------------------------------------------------

local movement = require("scripts.movement")
local persistence = require("scripts.persistence")
local ai_mod = require("scripts.ai")

harness.run("ai.on_alt_remote hunter ground sets player_goal MOVING", function()
  schema.ensure_storage()
  storage.settings_cache = settings_mod.DEFAULTS
  storage.spiders = {}
  storage.destroy_regs = {}
  storage.path_statuses = {}
  storage.path_queue = {}
  storage.target_claims = {}
  game.tick = 100

  local go_calls = {}
  local orig_go_to = movement.go_to
  movement.go_to = function(_spider, goal, lake_aware)
    go_calls[#go_calls + 1] = { x = goal.x, y = goal.y, lake = lake_aware }
  end

  local spider = {
    valid = true,
    type = "spider-vehicle",
    name = "spidertron",
    unit_number = 42,
    position = { x = 0, y = 0 },
    surface_index = 1,
    surface = {
      find_nearest_enemy = function()
        return nil
      end,
      find_entities_filtered = function()
        return {}
      end,
    },
    force = {},
    follow_target = nil,
    get_spider_legs = function() return {} end,
  }
  local ai = persistence.create_ai(spider)
  ai.state = States.PATROL
  ai.role = "hunter"

  ai_mod.on_alt_remote(spider, { x = 100, y = 50 }, nil)

  harness.assert_eq(ai.state, States.MOVING)
  harness.assert_eq(ai.player_goal.x, 100)
  harness.assert_eq(ai.player_goal.y, 50)
  harness.assert_eq(ai.wait_reason, nil)
  harness.assert_eq(ai.keep_player_destination, nil)
  harness.assert_eq(#go_calls, 1)
  harness.assert_eq(go_calls[1].x, 100)
  harness.assert_eq(go_calls[1].lake, true)

  movement.go_to = orig_go_to
end)

local function lake_hunter(unit_number, snap)
  schema.ensure_storage()
  storage.settings_cache = settings_mod.DEFAULTS
  storage.spiders = {}
  storage.destroy_regs = {}
  storage.path_statuses = {}
  storage.path_queue = {}
  storage.target_claims = {}
  game.tick = 100
  local leg = { valid = true, name = "spidertron-leg-1", position = { x = 0, y = 0 } }
  local spider = {
    valid = true,
    type = "spider-vehicle",
    name = "spidertron",
    unit_number = unit_number,
    position = { x = 0, y = 0 },
    surface_index = 1,
    surface = {
      find_nearest_enemy = function() return nil end,
      find_entities_filtered = function() return {} end,
      find_non_colliding_position = function() return snap end,
    },
    force = {},
    follow_target = nil,
    get_spider_legs = function() return { leg } end,
  }
  local ai = persistence.create_ai(spider)
  ai.state = States.PATROL
  ai.role = "hunter"
  return spider, ai
end

harness.run("ai.on_alt_remote hunter ground order into a lake snaps player_goal to the shore", function()
  local spider, ai = lake_hunter(43, { x = -26, y = 0 })
  local orig_go_to = movement.go_to
  local go_calls = {}
  movement.go_to = function(_s, goal) go_calls[#go_calls + 1] = goal end
  ai_mod.on_alt_remote(spider, { x = 0, y = 0 }, nil)
  harness.assert_eq(ai.state, States.MOVING)
  harness.assert_eq(ai.player_goal.x, -26)
  movement.go_to = orig_go_to
end)

harness.run("ai.on_alt_remote hunter ground order with only water in range is refused", function()
  local spider, ai = lake_hunter(44, nil)
  local before = ai.state
  ai_mod.on_alt_remote(spider, { x = 0, y = 0 }, nil)
  harness.assert_eq(ai.state, before)
  harness.assert_eq(ai.player_goal, nil)
end)

harness.run("pathfinder.snap_to_land passes the goal through when legs are unavailable", function()
  local spider = { get_spider_legs = function() return {} end }
  local goal = { x = 3, y = 4 }
  harness.assert_true(require("scripts.pathfinder").snap_to_land(spider, goal) == goal)
end)

harness.run("ai.on_alt_remote idle no-op", function()
  schema.ensure_storage()
  storage.settings_cache = settings_mod.DEFAULTS
  storage.spiders = {}
  storage.destroy_regs = {}
  game.tick = 200

  local spider = {
    valid = true,
    type = "spider-vehicle",
    name = "spidertron",
    unit_number = 43,
    position = { x = 0, y = 0 },
    surface_index = 1,
    surface = {},
    force = {},
  }
  local ai = persistence.create_ai(spider)
  ai.state = States.IDLE
  ai.role = "hunter"

  ai_mod.on_alt_remote(spider, { x = 10, y = 20 }, nil)

  harness.assert_eq(ai.state, States.IDLE)
  harness.assert_eq(ai.player_goal, nil)
end)

harness.run("ai MOVING update completes hunter player_goal to SEARCH", function()
  schema.ensure_storage()
  storage.settings_cache = settings_mod.DEFAULTS
  storage.spiders = {}
  storage.destroy_regs = {}
  storage.enemy_cache = {}
  game.tick = 300

  local spider = {
    valid = true,
    type = "spider-vehicle",
    name = "spidertron",
    unit_number = 44,
    position = { x = 100, y = 50 },
    surface_index = 1,
    surface = {
      find_nearest_enemy = function()
        return nil
      end,
      find_entities_filtered = function()
        return {}
      end,
    },
    force = {},
    health = 1000,
    max_health = 1000,
    autopilot_destination = nil,
    follow_target = nil,
  }
  local ai = persistence.create_ai(spider)
  ai.state = States.MOVING
  ai.state_entered_tick = 300
  ai.role = "hunter"
  ai.player_goal = { x = 100, y = 50 }
  ai.home = { surface_index = 1, x = 0, y = 0 }

  States.update(ai)

  -- Arrival clears player_goal and enters SEARCH; think chains SEARCH→PATROL when idle.
  harness.assert_eq(ai.player_goal, nil)
  harness.assert_true(ai.state == States.SEARCH or ai.state == States.PATROL)
end)

---------------------------------------------------------------------------
-- path_remote standalone lake pathing
---------------------------------------------------------------------------

local path_remote = require("scripts.path_remote")
local pathfinder_mod = require("scripts.pathfinder")

harness.run("path_remote.go_lake_aware creates path_only when AI off", function()
  schema.ensure_storage()
  storage.spiders = {}
  storage.path_only = {}
  storage.path_queue = {}
  storage.path_statuses = {}
  storage.path_requests = {}

  local req_calls = {}
  local orig_request = pathfinder_mod.request_path_to
  pathfinder_mod.request_path_to = function(_spider, goal)
    req_calls[#req_calls + 1] = { x = goal.x, y = goal.y }
    return true
  end

  local spider = {
    valid = true,
    type = "spider-vehicle",
    name = "spidertron",
    unit_number = 99,
    position = { x = 0, y = 0 },
    surface_index = 1,
    follow_target = nil,
    autopilot_destination = nil,
  }

  path_remote.go_lake_aware(spider, { x = 50, y = 60 }, nil)

  harness.assert_true(storage.path_only[99] ~= nil)
  harness.assert_eq(storage.path_only[99].pending_goal.x, 50)
  harness.assert_eq(storage.path_only[99].pending_goal.y, 60)
  harness.assert_eq(#req_calls, 1)
  harness.assert_eq(req_calls[1].x, 50)
  harness.assert_eq(spider.autopilot_destination.x, 50)

  pathfinder_mod.request_path_to = orig_request
end)

harness.run("path_remote.go_lake_aware skips path_only when AI enabled", function()
  schema.ensure_storage()
  storage.spiders = {}
  storage.path_only = {}
  storage.path_queue = {}
  storage.path_statuses = {}
  storage.path_requests = {}

  local orig_request = pathfinder_mod.request_path_to
  pathfinder_mod.request_path_to = function()
    return true
  end

  local spider = {
    valid = true,
    type = "spider-vehicle",
    name = "spidertron",
    unit_number = 100,
    position = { x = 0, y = 0 },
    surface_index = 1,
    follow_target = nil,
    autopilot_destination = nil,
  }
  local ai = persistence.create_ai(spider)
  ai.state = States.PATROL
  ai.role = "hunter"

  path_remote.go_lake_aware(spider, { x = 10, y = 20 }, nil)

  harness.assert_eq(storage.path_only[100], nil)

  pathfinder_mod.request_path_to = orig_request
end)

harness.run("pathfinder.path_targets_for_role hunter without walkable uses raw goal", function()
  local path_to, final_goal = pathfinder_mod.path_targets_for_role("hunter", nil, { x = 1, y = 2 })
  harness.assert_eq(path_to.x, 1)
  harness.assert_eq(final_goal.y, 2)
end)

harness.run("pathfinder.path_targets_for_role scout without walkable is unreachable", function()
  local path_to, final_goal = pathfinder_mod.path_targets_for_role("scout", nil, { x = 1, y = 2 })
  harness.assert_eq(path_to, nil)
  harness.assert_eq(final_goal, nil)
end)

---------------------------------------------------------------------------
-- targeting cache hygiene / persistence cleanup
---------------------------------------------------------------------------

local targeting = require("scripts.targeting")
local persistence_mod = require("scripts.persistence")

local function cache_entity(name, x, y)
  return { valid = true, name = name, type = "turret", surface_index = 1, position = { x = x, y = y } }
end

local function reset_cache_storage(ttl)
  storage = {
    enemy_cache = {},
    target_claims = {},
    path_queue = {},
    path_statuses = {},
    path_requests = {},
    spiders = {},
    settings_cache = { enemy_cache_ttl = ttl or 1000 },
    next_cache_id = 1,
  }
  game.tick = 0
end

harness.run("targeting.remove_entity only drops the dead entity, not same-named neighbours", function()
  reset_cache_storage()
  local a = cache_entity("medium-worm-turret", 1, 1)
  local b = cache_entity("medium-worm-turret", 20, 20) -- same chunk, far away
  targeting.remember(a)
  targeting.remember(b)
  targeting.remove_entity(a)
  local key = util.chunk_key(b.position)
  local list = storage.enemy_cache[1][key]
  harness.assert_eq(#list, 1)
  harness.assert_true(list[1].entity == b)
end)

harness.run("targeting.prune cursor eventually covers every chunk list", function()
  reset_cache_storage(1000)
  -- 6 chunks, one entry each; all will expire.
  for i = 0, 5 do
    targeting.remember(cache_entity("small-worm-turret", i * 64 + 1, 1))
  end
  game.tick = 5000 -- everything expired
  for _ = 1, 12 do
    targeting.prune(1)
  end
  harness.assert_eq(next(storage.enemy_cache[1]), nil)
end)

harness.run("persistence.release_ai_resources frees claim, path status and queue", function()
  reset_cache_storage()
  storage.target_claims[7] = 42
  storage.path_statuses[42] = { [1] = {} }
  storage.path_queue = { { unit_number = 42 }, { unit_number = 43 } }
  persistence_mod.release_ai_resources(42, { claim_id = 7 })
  harness.assert_eq(storage.target_claims[7], nil)
  harness.assert_eq(storage.path_statuses[42], nil)
  harness.assert_eq(#storage.path_queue, 1)
  harness.assert_eq(storage.path_queue[1].unit_number, 43)
end)

harness.run("persistence.on_object_destroyed clears standalone path_only state", function()
  reset_cache_storage()
  storage.destroy_regs = { [5] = 77 }
  storage.path_only = { [77] = { pending_goal = { x = 1, y = 1 } } }
  storage.path_statuses[77] = { [1] = {} }
  persistence_mod.on_object_destroyed({ registration_number = 5 })
  harness.assert_eq(storage.path_only[77], nil)
  harness.assert_eq(storage.path_statuses[77], nil)
  harness.assert_eq(storage.destroy_regs[5], nil)
end)

local function png_size(path)
  local f = assert(io.open(path, "rb"), "missing " .. path)
  local head = f:read(24)
  f:close()
  local w1, w2, w3, w4, h1, h2, h3, h4 = head:byte(17, 24)
  return w1 * 16777216 + w2 * 65536 + w3 * 256 + w4, h1 * 16777216 + h2 * 65536 + h3 * 256 + h4
end

harness.run("shortcut icons are square and match declared icon_size", function()
  local expected = {
    ["graphics/shortcut/hunter-x56.png"] = 56,
    ["graphics/shortcut/hunter-x24.png"] = 24,
    ["graphics/shortcut/manager-x56.png"] = 56,
    ["graphics/shortcut/manager-x24.png"] = 24,
  }
  for path, size in pairs(expected) do
    local w, h = png_size(path)
    harness.assert_eq(w, size, path .. " width")
    harness.assert_eq(h, size, path .. " height")
  end
end)

harness.run("thumbnail.png is 144x144", function()
  local w, h = png_size("thumbnail.png")
  harness.assert_eq(w, 144)
  harness.assert_eq(h, 144)
end)

harness.run("combat.needs_travel hands far targets to the lake-aware pathfinder", function()
  local combat_mod = require("scripts.combat")
  harness.assert_false(combat_mod.needs_travel(20, 22))
  harness.assert_false(combat_mod.needs_travel(22 * 1.35, 22))
  harness.assert_true(combat_mod.needs_travel(60, 22))
end)

harness.run("pathfinder.on_path_finished applies path for active hunter despite stale path_only", function()
  local pf = require("scripts.pathfinder")
  local added = {}
  local spider = {
    valid = true,
    unit_number = 321,
    position = { x = 0, y = 0 },
    prototype = { height = 1.5 },
    add_autopilot_destination = function(p) added[#added + 1] = p end,
  }
  local goal = { x = 100, y = 0 }
  storage = {
    spiders = { [321] = { unit_number = 321, state = "moving", role = "hunter", pending_goal = { x = 100, y = 0 } } },
    -- stale entry left by an earlier Ctrl+RMB while Hunter was off
    path_only = { [321] = { entity = spider, pending_goal = { x = 5, y = 5 } } },
    path_requests = { [1] = { spidertron = spider, unit_number = 321, start_tick = 10, goal_position = goal } },
    path_statuses = { [321] = { [10] = { finished = 0, success = false, total = 1, goal = goal } } },
    path_queue = {},
  }
  pf.on_path_finished({ id = 1, path = { { position = { x = 30, y = 0 } }, { position = { x = 70, y = 0 } } } })
  harness.assert_true(#added >= 1, "path waypoints must be applied")
  harness.assert_eq(storage.path_only[321], nil)
end)

require("tests.pathfinder_spec")
require("tests.alerts_spec")
require("tests.threat_spec")
require("tests.scanner_spec")
require("tests.resupply_spec")
require("tests.combat_spec")
require("tests.effects_spec")
require("tests.zones_spec")

---------------------------------------------------------------------------

if harness.is_list_only() then
  os.exit(0)
end

if not harness.summary() then
  os.exit(1)
end

print("SpidertronHunter pure tests OK")
