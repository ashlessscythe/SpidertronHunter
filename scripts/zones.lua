--- Guard zones: rectangles a fleet group patrols and defends. Patrol points are generated from the
--- zone size and the number of hunters, then split between them.
local util = require("scripts.util")
local settings_mod = require("scripts.settings")
local movement = require("scripts.movement")
local pathfinder = require("scripts.pathfinder")
local States = require("scripts.states")

local M = {}

--- Smaller drags are treated as accidental clicks.
M.MIN_SIZE = 4
--- Never place points closer than this just to give every hunter its own.
M.MIN_SPACING = 16
M.MAX_POINTS = 200
M.ARRIVAL_RADIUS = pathfinder.SHORT_HOP_DISTANCE

local COLOR = { r = 1, g = 0.55, b = 0.1, a = 0.8 }

--- Fleet group of a spidertron: its label, else its prototype name (as in the fleet manager).
--- @param spidertron LuaEntity
--- @return string
function M.group_name(spidertron)
  if spidertron.entity_label and spidertron.entity_label ~= "" then
    return spidertron.entity_label
  end
  return spidertron.name
end

--- Reassign routes on the next tick.
function M.mark_dirty()
  storage.zones_dirty = true
end

--- Zones of one group, oldest first.
--- @param force_index integer
--- @param surface_index integer
--- @param group string
--- @return table[]
function M.for_group(force_index, surface_index, group)
  local out = {}
  for _, zone in pairs(storage.zones or {}) do
    if zone.force_index == force_index and zone.surface_index == surface_index and zone.group == group then
      out[#out + 1] = zone
    end
  end
  table.sort(out, function(a, b)
    return a.id < b.id
  end)
  return out
end

--- @param area BoundingBox
--- @return table? box {x1, y1, x2, y2}, nil when too small
local function to_box(area)
  local lt, rb = area.left_top, area.right_bottom
  if rb.x - lt.x < M.MIN_SIZE or rb.y - lt.y < M.MIN_SIZE then
    return nil
  end
  return { x1 = lt.x, y1 = lt.y, x2 = rb.x, y2 = rb.y }
end

--- @param force_index integer
--- @param surface_index integer
--- @param group string
--- @param area BoundingBox
--- @return table? zone
function M.add(force_index, surface_index, group, area)
  local box = to_box(area)
  if not box then
    return nil
  end
  storage.zones = storage.zones or {}
  local id = storage.next_zone_id or 1
  storage.next_zone_id = id + 1
  local zone = {
    id = id,
    force_index = force_index,
    surface_index = surface_index,
    group = group,
    area = box,
    points = {},
    render_ids = {},
  }
  storage.zones[id] = zone
  M.mark_dirty()
  return zone
end

local function erase_drawing(zone)
  for _, id in ipairs(zone.render_ids or {}) do
    local object = rendering.get_object_by_id(id)
    if object then
      object.destroy()
    end
  end
  zone.render_ids = {}
end

local function delete(zone)
  erase_drawing(zone)
  storage.zones[zone.id] = nil
  M.mark_dirty()
end

--- Remove a group's zones that overlap `area` (all of them when area is nil).
--- @return integer removed
function M.remove(force_index, surface_index, group, area)
  local removed = 0
  for _, zone in ipairs(M.for_group(force_index, surface_index, group)) do
    local box = zone.area
    if not area
      or (area.left_top.x <= box.x2 and area.right_bottom.x >= box.x1
        and area.left_top.y <= box.y2 and area.right_bottom.y >= box.y1)
    then
      delete(zone)
      removed = removed + 1
    end
  end
  return removed
end

--- Carry zones over when a group's last member is renamed.
function M.rename_group(force_index, surface_index, old_group, new_group)
  for _, zone in ipairs(M.for_group(force_index, surface_index, old_group)) do
    zone.group = new_group
  end
  M.mark_dirty()
end

--- Patrol points at cell centres, ordered back and forth along the long side so that any
--- consecutive run of points is a compact sector.
--- @param box table
--- @param hunters integer finer grid until each hunter can have its own point
--- @param spacing number
--- @return MapPosition[]
function M.grid_points(box, hunters, spacing)
  local w, h = box.x2 - box.x1, box.y2 - box.y1
  local cols = math.max(1, math.ceil(w / spacing))
  local rows = math.max(1, math.ceil(h / spacing))
  while cols * rows > M.MAX_POINTS do
    if cols >= rows then
      cols = cols - 1
    else
      rows = rows - 1
    end
  end
  while cols * rows < math.min(hunters, M.MAX_POINTS) do
    local col_size = w / (cols + 1)
    local row_size = h / (rows + 1)
    if col_size >= M.MIN_SPACING and (col_size >= row_size or row_size < M.MIN_SPACING) then
      cols = cols + 1
    elseif row_size >= M.MIN_SPACING then
      rows = rows + 1
    else
      break
    end
  end

  local wide = w >= h
  local long_n, short_n = cols, rows
  if not wide then
    long_n, short_n = rows, cols
  end
  local points = {}
  for s = 1, short_n do
    for step = 1, long_n do
      local l = (s % 2 == 1) and step or (long_n - step + 1)
      local col, row = l, s
      if not wide then
        col, row = s, l
      end
      points[#points + 1] = {
        x = box.x1 + (col - 0.5) * w / cols,
        y = box.y1 + (row - 0.5) * h / rows,
      }
    end
  end
  return points
end

--- Hunters per zone, proportional to weight, at least one each. Needs total >= #weights.
--- @param total integer
--- @param weights number[]
--- @return integer[]
function M.allocate(total, weights)
  local counts = {}
  for i = 1, #weights do
    counts[i] = 1
  end
  for _ = #weights + 1, total do
    local best = 1
    for i = 2, #weights do
      if weights[i] / counts[i] > weights[best] / counts[best] then
        best = i
      end
    end
    counts[best] = counts[best] + 1
  end
  return counts
end

--- Share of `points` for hunter i of k: a consecutive sector, or one shared point when there are
--- more hunters than points.
function M.slice(points, i, k)
  local n = #points
  if n == 0 then
    return {}
  end
  if k > n then
    return { points[(i - 1) % n + 1] }
  end
  local out = {}
  for p = math.floor((i - 1) * n / k) + 1, math.floor(i * n / k) do
    out[#out + 1] = points[p]
  end
  return out
end

local function weight(zone, spacing)
  local box = zone.area
  return math.max(1, math.ceil((box.x2 - box.x1) / spacing) * math.ceil((box.y2 - box.y1) / spacing))
end

local function land_points(zone, spidertron, hunters, spacing)
  local points = M.grid_points(zone.area, hunters, spacing)
  if not spidertron then
    return points
  end
  local out = {}
  for _, p in ipairs(points) do
    local land = pathfinder.snap_to_land(spidertron, p)
    if land then
      out[#out + 1] = { x = land.x, y = land.y }
    end
  end
  return out
end

--- Route and zones for every member of one group.
--- @param zones table[]
--- @param members table[] AI records, may be empty
--- @return table<integer, {route: MapPosition[], zone_ids: integer[]}> by member index
local function plan(zones, members, spacing)
  local plans = {}
  for i = 1, #members do
    plans[i] = { route = {}, zone_ids = {} }
  end
  local function give(i, zone, points)
    if #points == 0 then
      return
    end
    local p = plans[i]
    p.zone_ids[#p.zone_ids + 1] = zone.id
    for _, point in ipairs(points) do
      p.route[#p.route + 1] = point
    end
  end

  local first = members[1] and members[1].entity
  if #members >= #zones then
    local weights = {}
    for z, zone in ipairs(zones) do
      weights[z] = weight(zone, spacing)
    end
    local counts = M.allocate(#members, weights)
    local next_member = 1
    for z, zone in ipairs(zones) do
      zone.points = land_points(zone, first, counts[z], spacing)
      for i = 1, counts[z] do
        if plans[next_member] then
          give(next_member, zone, M.slice(zone.points, i, counts[z]))
        end
        next_member = next_member + 1
      end
    end
    return plans
  end

  -- Fewer hunters than zones: each covers several whole zones, so none is left unguarded.
  local order = {}
  for z, zone in ipairs(zones) do
    zone.points = land_points(zone, first, 1, spacing)
    order[z] = zone
  end
  table.sort(order, function(a, b)
    if #a.points ~= #b.points then
      return #a.points > #b.points
    end
    return a.id < b.id
  end)
  for _, zone in ipairs(order) do
    local lightest
    for i = 1, #members do
      if not lightest or #plans[i].route < #plans[lightest].route then
        lightest = i
      end
    end
    if lightest then
      give(lightest, zone, zone.points)
    end
  end
  return plans
end

local function draw(zone)
  erase_drawing(zone)
  local surface = game.get_surface(zone.surface_index)
  if not surface then
    return
  end
  local box = zone.area
  local ids = zone.render_ids
  local forces = { zone.force_index }
  for _, mode in ipairs({ "game", "chart" }) do
    local chart = mode == "chart"
    ids[#ids + 1] = rendering.draw_rectangle({
      color = COLOR,
      width = chart and 2 or 4,
      filled = false,
      left_top = { box.x1, box.y1 },
      right_bottom = { box.x2, box.y2 },
      surface = surface,
      forces = forces,
      render_mode = mode,
      only_in_alt_mode = not chart,
    }).id
    for _, p in ipairs(zone.points) do
      ids[#ids + 1] = rendering.draw_circle({
        color = COLOR,
        radius = chart and 3 or 1,
        filled = true,
        target = p,
        surface = surface,
        forces = forces,
        render_mode = mode,
        only_in_alt_mode = not chart,
        draw_on_ground = not chart,
      }).id
    end
  end
end

local function same_route(a, b)
  if not a or #a ~= #b then
    return false
  end
  for i = 1, #a do
    if a[i].x ~= b[i].x or a[i].y ~= b[i].y then
      return false
    end
  end
  return true
end

local function nearest_index(route, position)
  local best, best_dsq = 1, nil
  for i, p in ipairs(route) do
    local dsq = util.distance_squared(position, p)
    if not best_dsq or dsq < best_dsq then
      best, best_dsq = i, dsq
    end
  end
  return best
end

local function set_route(ai, plan_entry)
  if not plan_entry or #plan_entry.route == 0 then
    ai.route, ai.route_index, ai.route_dir, ai.zone_ids, ai.route_wait_until = nil, nil, nil, nil, nil
    return
  end
  ai.zone_ids = plan_entry.zone_ids
  if same_route(ai.route, plan_entry.route) then
    return
  end
  ai.route = plan_entry.route
  ai.route_index = nearest_index(ai.route, ai.entity.position)
  ai.route_dir = 1
  ai.route_wait_until = nil
  if ai.state == "zone-patrol" then
    movement.go_to(ai.entity, ai.route[ai.route_index], true)
  end
end

--- Split every group's zones between its hunters that are on post and redraw them. A hunter away
--- restocking keeps its route (so it resumes on return) but is left out of the split, so the
--- others cover its sector meanwhile.
function M.reassign()
  storage.zones_dirty = false
  local spacing = settings_mod.get().zone_point_spacing or settings_mod.DEFAULTS.zone_point_spacing

  local members = {} -- key -> AI records on post
  local away = {} -- key -> AI records off post
  local hunters = {}
  for _, ai in pairs(storage.spiders or {}) do
    local e = ai.entity
    if e and e.valid and ai.state ~= "idle" and ai.role ~= "scout" then
      hunters[#hunters + 1] = ai
    elseif ai.route then
      set_route(ai, nil)
    end
  end
  table.sort(hunters, function(a, b)
    return a.unit_number < b.unit_number
  end)
  for _, ai in ipairs(hunters) do
    local e = ai.entity
    local key = e.force.index .. "/" .. e.surface_index .. "/" .. M.group_name(e)
    if States.is_away(ai.state) then
      away[key] = away[key] or {}
      table.insert(away[key], ai)
    else
      members[key] = members[key] or {}
      table.insert(members[key], ai)
    end
  end

  local groups = {} -- key -> zones
  for _, zone in pairs(storage.zones or {}) do
    if game.get_surface(zone.surface_index) then
      local key = zone.force_index .. "/" .. zone.surface_index .. "/" .. zone.group
      groups[key] = groups[key] or {}
      table.insert(groups[key], zone)
    else
      delete(zone)
      storage.zones_dirty = false
    end
  end

  for key, zones in pairs(groups) do
    table.sort(zones, function(a, b)
      return a.id < b.id
    end)
    local list = members[key] or {}
    local plans = plan(zones, list, spacing)
    for i, ai in ipairs(list) do
      set_route(ai, plans[i])
    end
    for _, zone in ipairs(zones) do
      draw(zone)
    end
  end

  for _, by_key in ipairs({ members, away }) do
    for key, list in pairs(by_key) do
      if not groups[key] then
        for _, ai in ipairs(list) do
          set_route(ai, nil)
        end
      end
    end
  end
end

function M.on_tick()
  if storage.zones_dirty then
    M.reassign()
  end
end

--- @param ai table
--- @return boolean
function M.is_guarding(ai)
  return ai.route ~= nil
end

--- Boxes of the zones this hunter guards.
--- @param ai table
--- @return table[]
function M.boxes(ai)
  local out = {}
  for _, id in ipairs(ai.zone_ids or {}) do
    local zone = storage.zones and storage.zones[id]
    if zone then
      out[#out + 1] = zone.area
    end
  end
  return out
end

--- @param ai table
--- @param position MapPosition
--- @return boolean
function M.contains(ai, position)
  for _, box in ipairs(M.boxes(ai)) do
    if position.x >= box.x1 and position.x <= box.x2 and position.y >= box.y1 and position.y <= box.y2 then
      return true
    end
  end
  return false
end

--- Head for the current route point.
--- @param ai table
--- @param spidertron LuaEntity
function M.start(ai, spidertron)
  ai.route_wait_until = nil
  local goal = ai.route and ai.route[ai.route_index]
  if goal then
    movement.go_to(spidertron, goal, true)
  end
end

--- Advance along the route (back and forth), pausing at each point; a single point is simply held.
--- @param ai table
--- @param spidertron LuaEntity
function M.step(ai, spidertron)
  local route = ai.route
  local goal = route and route[ai.route_index]
  if not goal then
    return
  end
  if not movement.is_near(spidertron, goal, M.ARRIVAL_RADIUS) then
    pathfinder.repath_if_stuck(spidertron, goal)
    return
  end
  if #route == 1 then
    return
  end
  local pause = settings_mod.get().zone_pause_ticks or settings_mod.DEFAULTS.zone_pause_ticks
  if pause > 0 then
    ai.route_wait_until = ai.route_wait_until or game.tick + pause
    if game.tick < ai.route_wait_until then
      return
    end
    ai.route_wait_until = nil
  end
  local next_index = ai.route_index + ai.route_dir
  if next_index < 1 or next_index > #route then
    ai.route_dir = -ai.route_dir
    next_index = ai.route_index + ai.route_dir
  end
  ai.route_index = next_index
  movement.go_to(spidertron, route[next_index], true)
end

return M
