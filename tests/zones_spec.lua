--- Pure-Lua tests for guard zone point placement and splitting.

local harness = require("tests.harness")
local zones = require("scripts.zones")

local function box(x1, y1, x2, y2)
  return { x1 = x1, y1 = y1, x2 = x2, y2 = y2 }
end

harness.run("zones: point count follows area and stays inside the box", function()
  local points = zones.grid_points(box(0, 0, 256, 128), 1, 64)
  harness.assert_eq(#points, 8)
  for _, p in ipairs(points) do
    harness.assert_true(p.x > 0 and p.x < 256 and p.y > 0 and p.y < 128, "point outside box")
  end
end)

harness.run("zones: consecutive points are neighbours (back-and-forth order)", function()
  for _, b in ipairs({ box(0, 0, 256, 192), box(0, 0, 192, 256) }) do
    local points = zones.grid_points(b, 1, 64)
    for i = 2, #points do
      local d = math.abs(points[i].x - points[i - 1].x) + math.abs(points[i].y - points[i - 1].y)
      harness.assert_near(d, 64, 1e-6, "jump in route")
    end
  end
end)

harness.run("zones: more hunters than cells makes the grid finer, down to the minimum", function()
  harness.assert_true(#zones.grid_points(box(0, 0, 64, 64), 4, 64) >= 4)
  harness.assert_eq(#zones.grid_points(box(0, 0, 32, 32), 50, 64), 4)
end)

harness.run("zones: a huge zone is capped", function()
  harness.assert_true(#zones.grid_points(box(0, 0, 100000, 100000), 1, 16) <= zones.MAX_POINTS)
end)

harness.run("zones: hunters are allocated by size with at least one per zone", function()
  local counts = zones.allocate(6, { 8, 2, 2 })
  harness.assert_eq(counts[1], 4)
  harness.assert_eq(counts[2], 1)
  harness.assert_eq(counts[3], 1)
end)

harness.run("zones: slices cover every point exactly once", function()
  local points = { 1, 2, 3, 4, 5, 6, 7 }
  local seen = {}
  for i = 1, 3 do
    for _, p in ipairs(zones.slice(points, i, 3)) do
      harness.assert_eq(seen[p], nil)
      seen[p] = true
    end
  end
  for _, p in ipairs(points) do
    harness.assert_true(seen[p])
  end
end)

harness.run("zones: surplus hunters share points", function()
  harness.assert_eq(zones.slice({ "a", "b" }, 3, 3)[1], "a")
  harness.assert_eq(#zones.slice({}, 1, 1), 0)
end)

harness.run("zones: add rejects tiny drags; remove only touches overlapping zones", function()
  storage = {}
  rendering = { get_object_by_id = function() end }
  local function area(x1, y1, x2, y2)
    return { left_top = { x = x1, y = y1 }, right_bottom = { x = x2, y = y2 } }
  end
  harness.assert_eq(zones.add(1, 1, "g", area(0, 0, 1, 1)), nil)
  zones.add(1, 1, "g", area(0, 0, 50, 50))
  zones.add(1, 1, "g", area(100, 0, 150, 50))
  zones.add(1, 1, "other", area(0, 0, 50, 50))
  harness.assert_eq(zones.remove(1, 1, "g", area(10, 10, 11, 11)), 1)
  harness.assert_eq(#zones.for_group(1, 1, "g"), 1)
  harness.assert_eq(#zones.for_group(1, 1, "other"), 1)
  rendering = nil
end)

--- Drive zones.step with a hunter standing on its current point; returns the ticks it left at.
local function departure_tick(pause)
  local movement = require("scripts.movement")
  local settings_mod = require("scripts.settings")
  local go_to = movement.go_to
  movement.go_to = function() end
  storage = { settings_cache = setmetatable({ zone_pause_ticks = pause }, { __index = settings_mod.DEFAULTS }) }
  local ai = { route = { { x = 0, y = 0 }, { x = 64, y = 0 } }, route_index = 1, route_dir = 1 }
  local left
  for tick = 0, 600, 60 do
    game = { tick = tick }
    zones.step(ai, { position = { x = 0, y = 0 } })
    if ai.route_index ~= 1 then
      left = tick
      break
    end
  end
  movement.go_to = go_to
  return left
end

harness.run("zones: hunter pauses at a patrol point before moving on", function()
  harness.assert_eq(departure_tick(180), 180)
end)

harness.run("zones: a pause of 0 moves on at once", function()
  harness.assert_eq(departure_tick(0), 0)
end)

--- Run zones.reassign with a stubbed world: hunters is a list of {unit, state}, all in group "g".
local function reassign_world(hunters)
  local movement = require("scripts.movement")
  local pathfinder = require("scripts.pathfinder")
  local go_to, snap = movement.go_to, pathfinder.snap_to_land
  movement.go_to = function() end
  pathfinder.snap_to_land = function(_, p) return p end
  local drawn = function() return { id = 0 } end
  rendering = { get_object_by_id = function() end, draw_rectangle = drawn, draw_circle = drawn }
  game = { tick = 0, get_surface = function() return {} end }
  storage = { spiders = {}, zones = {}, settings_cache = setmetatable({ zone_point_spacing = 64 }, {
    __index = require("scripts.settings").DEFAULTS,
  }) }
  local ais = {}
  for _, h in ipairs(hunters) do
    local e = {
      valid = true, unit_number = h.unit, entity_label = "g", surface_index = 1,
      force = { index = 1 }, position = { x = 0, y = 0 }, name = "spidertron",
    }
    local ai = { entity = e, unit_number = h.unit, state = h.state, role = "hunter" }
    storage.spiders[h.unit] = ai
    ais[h.unit] = ai
  end
  zones.add(1, 1, "g", { left_top = { x = 0, y = 0 }, right_bottom = { x = 256, y = 64 } })
  zones.reassign()
  local function restore()
    movement.go_to, pathfinder.snap_to_land = go_to, snap
    storage, game, rendering = nil, nil, nil
  end
  return ais, restore
end

harness.run("zones: a hunter away restocking hands its sector to the others", function()
  local ais, restore = reassign_world({ { unit = 1, state = "zone-patrol" }, { unit = 2, state = "zone-patrol" } })
  harness.assert_eq(#ais[1].route, 2)
  harness.assert_eq(#ais[2].route, 2)
  ais[2].state = "restocking"
  zones.mark_dirty()
  zones.reassign()
  harness.assert_eq(#ais[1].route, 4)
  harness.assert_true(ais[2].route ~= nil, "away hunter lost its route")
  ais[2].state = "zone-patrol"
  zones.reassign()
  harness.assert_eq(#ais[1].route, 2)
  harness.assert_eq(#ais[2].route, 2)
  restore()
end)

harness.run("zones: returning and waiting count as away, reengaging does not", function()
  local States = require("scripts.states")
  harness.assert_true(States.is_away("returning"))
  harness.assert_true(States.is_away("restocking"))
  harness.assert_true(States.is_away("waiting"))
  harness.assert_true(not States.is_away("reengaging"))
  harness.assert_true(not States.is_away("zone-patrol"))
end)

harness.run("zones: removing the zones clears the route of an away hunter too", function()
  local ais, restore = reassign_world({ { unit = 1, state = "restocking" } })
  zones.remove(1, 1, "g")
  zones.reassign()
  harness.assert_eq(ais[1].route, nil)
  restore()
end)

harness.run("zones: a group with every hunter away keeps their routes", function()
  local ais, restore = reassign_world({ { unit = 1, state = "zone-patrol" } })
  ais[1].state = "returning"
  zones.reassign()
  harness.assert_true(ais[1].route ~= nil)
  restore()
end)
