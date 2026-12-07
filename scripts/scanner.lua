--- Bounded incremental enemy scanning. Never scans the whole revealed world.
local util = require("scripts.util")
local settings_mod = require("scripts.settings")
local targeting = require("scripts.targeting")
local threat = require("scripts.threat")
local zones = require("scripts.zones")

local M = {}

--- When the spider is still near home, max_pursuit is enforced from home.
--- Once deployed farther out, allow any enemy within search_radius of the spider
--- (otherwise hunters go blind until the player re-enables and resets home).
local NEAR_HOME_THRESHOLD = 64

M.FALLBACK_MAX_JUDGED = 64

local TYPE_PRIORITY = {
  ["unit-spawner"] = 1,
  ["turret"] = 2,
  ["unit"] = 3,
  ["spider-unit"] = 3,
}

-- Entity types to look for first, per prioritisation mode ("nearest" has no priority types).
local PRIORITY_TYPES = {
  ["spawners-first"] = { "unit-spawner", "turret" },
  ["units-first"] = { "unit" },
}

--- @param home MapPosition
--- @param spider_pos MapPosition
--- @param enemy_pos MapPosition
--- @param max_pursuit number
--- @param search_radius number
--- @return boolean
local function allowed_target(home, spider_pos, enemy_pos, max_pursuit, search_radius)
  if util.distance(spider_pos, enemy_pos) > search_radius then
    return false
  end
  local spider_from_home = util.distance(home, spider_pos)
  if spider_from_home <= NEAR_HOME_THRESHOLD then
    return util.distance(home, enemy_pos) <= max_pursuit
  end
  return true
end

--- Next-nearest acceptable enemy after the nearest one was rejected. Looks at `max_judged`
--- candidates (nearest first); judgements are remembered per zone, so the many enemies of one
--- rejected nest cost a table lookup each and only a new nest costs an area query.
--- @param spidertron LuaEntity
--- @param spider_pos MapPosition
--- @param radius number
--- @param acceptable fun(pos: MapPosition): boolean
--- @param max_judged integer
--- @return LuaEntity?
function M.find_fallback_target(spidertron, spider_pos, radius, acceptable, max_judged)
  local found = spidertron.surface.find_entities_filtered({
    position = spider_pos,
    radius = radius,
    type = { "unit-spawner", "turret", "unit", "spider-unit" },
    force = "enemy",
    limit = 200,
  })
  local candidates = {}
  for i = 1, #found do
    local e = found[i]
    if e.valid then
      candidates[#candidates + 1] = { entity = e, dsq = util.distance_squared(spider_pos, e.position) }
    end
  end
  table.sort(candidates, function(a, b)
    return a.dsq < b.dsq
  end)
  for i = 1, math.min(#candidates, max_judged) do
    local e = candidates[i].entity
    if acceptable(e.position) then
      return e
    end
  end
  return nil
end

local ALL_TYPES = { "unit-spawner", "turret", "unit", "spider-unit" }

--- Nearest acceptable enemy inside the hunter's guard zones, preferred types first.
local function scan_zones(ai, spidertron, mode)
  local passes = { ALL_TYPES }
  if PRIORITY_TYPES[mode] then
    passes = { PRIORITY_TYPES[mode], ALL_TYPES }
  end
  local spider_pos = spidertron.position
  for _, types in ipairs(passes) do
    local candidates = {}
    for _, box in ipairs(zones.boxes(ai)) do
      local found = spidertron.surface.find_entities_filtered({
        area = { { box.x1, box.y1 }, { box.x2, box.y2 } },
        type = types,
        force = "enemy",
        limit = 200,
      })
      for _, e in ipairs(found) do
        -- The area query also returns entities that merely overlap the edge.
        if e.valid and zones.contains(ai, e.position) then
          candidates[#candidates + 1] = { entity = e, dsq = util.distance_squared(spider_pos, e.position) }
        end
      end
    end
    table.sort(candidates, function(a, b)
      return a.dsq < b.dsq
    end)
    for i = 1, math.min(#candidates, M.FALLBACK_MAX_JUDGED) do
      local e = candidates[i].entity
      if threat.judge(ai, spidertron, e.position) then
        targeting.remember(e)
        return e
      end
    end
  end
  return nil
end

--- @param ai table
--- @return LuaEntity?
function M.scan_for_enemy(ai)
  local spidertron = ai.entity
  if not util.is_valid_spidertron(spidertron) then
    return nil
  end

  local cfg = settings_mod.get()
  if zones.is_guarding(ai) then
    return scan_zones(ai, spidertron, cfg.enemy_prioritization)
  end
  local radius = cfg.search_radius
  local home = { x = ai.home.x, y = ai.home.y }
  local max_pursuit = cfg.max_pursuit_distance
  local spider_pos = spidertron.position

  --- In range and policy-allowed, and not a nest this hunter is unlikely to beat.
  local function acceptable(enemy_pos)
    return allowed_target(home, spider_pos, enemy_pos, max_pursuit, radius)
      and threat.judge(ai, spidertron, enemy_pos)
  end

  local cached = targeting.find_near(
    spidertron.surface_index,
    spider_pos,
    radius,
    ai.unit_number,
    cfg.enemy_prioritization
  )
  if cached and cached.entity and cached.entity.valid then
    if acceptable(cached.position) then
      return cached.entity
    end
  end

  -- Non-"nearest" prioritisation must run before find_nearest_enemy, otherwise a cold cache
  -- always returns the nearest enemy and the setting is ignored.
  local priority_types = PRIORITY_TYPES[cfg.enemy_prioritization]
  if priority_types and game.forces.enemy then
    local best, best_rank, best_dsq = nil, 99, 1e18
    local found = spidertron.surface.find_entities_filtered({
      position = spider_pos,
      radius = radius,
      type = priority_types,
      force = "enemy",
    })
    for i = 1, #found do
      local e = found[i]
      if e.valid and acceptable(e.position) then
        local rank = TYPE_PRIORITY[e.type] or 50
        if cfg.enemy_prioritization == "units-first" and e.type == "unit" then
          rank = 0
        end
        local dsq = util.distance_squared(spider_pos, e.position)
        if rank < best_rank or (rank == best_rank and dsq < best_dsq) then
          best, best_rank, best_dsq = e, rank, dsq
        end
        targeting.remember(e)
      end
    end
    if best then
      return best
    end
  end

  local budget = cfg.scan_budget
  local used = 0

  local nearest = spidertron.surface.find_nearest_enemy({
    position = spider_pos,
    max_distance = radius,
    force = spidertron.force,
  })
  used = used + 1

  if nearest and nearest.valid then
    if acceptable(nearest.position) then
      targeting.remember(nearest)
      return nearest
    end
    -- The nearest enemy sits in a nest judged too dangerous: fall back to the next-nearest
    -- target that is acceptable instead of idling. Verdicts cover a whole nest, so enemies
    -- in the same zone are rejected without another area query.
    if cfg.enemy_prioritization == "nearest" then
      local fallback = M.find_fallback_target(spidertron, spider_pos, radius, acceptable, M.FALLBACK_MAX_JUDGED)
      if fallback then
        targeting.remember(fallback)
        return fallback
      end
    end
  end

  if used >= budget then
    return nil
  end

  if cfg.enemy_prioritization ~= "nearest" then
    local found = spidertron.surface.find_entities_filtered({
      position = spider_pos,
      radius = radius,
      is_military_target = true,
      limit = math.min(8, budget - used + 1),
    })
    used = used + 1

    local best = nil
    local best_rank = 99
    local best_dsq = 1e18
    for i = 1, #found do
      local e = found[i]
      if e.valid and e.force and spidertron.force.is_enemy(e.force) then
        if acceptable(e.position) then
          local rank = TYPE_PRIORITY[e.type] or 50
          if cfg.enemy_prioritization == "units-first" and e.type == "unit" then
            rank = 0
          end
          local dsq = util.distance_squared(spider_pos, e.position)
          if rank < best_rank or (rank == best_rank and dsq < best_dsq) then
            best_rank = rank
            best_dsq = dsq
            best = e
          end
          targeting.remember(e)
        end
      end
    end
    if best then
      return best
    end
  end

  return nil
end

--- Find another enemy near current combat position (pursuit).
--- Deployed spiders are not gated by home distance here.
--- @param ai table
--- @param center MapPosition
--- @param radius number
--- @return LuaEntity?
function M.find_nearby_combat(ai, center, radius)
  local spidertron = ai.entity
  if not util.is_valid_spidertron(spidertron) then
    return nil
  end

  local nearest = spidertron.surface.find_nearest_enemy({
    position = center,
    max_distance = radius,
    force = spidertron.force,
  })
  if nearest and nearest.valid and (not zones.is_guarding(ai) or zones.contains(ai, nearest.position)) then
    targeting.remember(nearest)
    return nearest
  end
  return nil
end

M.NEAR_HOME_THRESHOLD = NEAR_HOME_THRESHOLD

return M
