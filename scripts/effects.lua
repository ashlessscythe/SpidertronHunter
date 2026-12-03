--- Cosmetic restock effect: the hunter "hunkers down" while waiting at home.
-- A dome contracts around the spidertron (the crouch), then breathes slowly until restocking
-- ends. Render objects are cosmetic only: they are stored per unit_number, driven from the
-- every-tick handler, and always carry a time_to_live so nothing can leak.
local M = {}

local CROUCH_TICKS = 30
local RADIUS_OUT = 7.0
local RADIUS_IN = 3.5
local BREATH_AMPLITUDE = 0.25
local BREATH_PERIOD = 90
local MAX_LIFETIME = 60 * 60 * 30 -- safety net: 30 minutes

--- @param t number 0..1
local function ease_out(t)
  return 1 - (1 - t) * (1 - t)
end

--- @param ai table
function M.start_restock(ai)
  local spidertron = ai.entity
  if not (spidertron and spidertron.valid) then
    return
  end
  M.stop_restock(ai)
  storage.restock_fx = storage.restock_fx or {}
  local surface = spidertron.surface
  local ttl = MAX_LIFETIME
  storage.restock_fx[ai.unit_number] = {
    entity = spidertron,
    started = game.tick,
    dome = rendering.draw_circle({
      color = { r = 0.05, g = 0.2, b = 0.2, a = 0.2 },
      radius = RADIUS_OUT,
      filled = true,
      draw_on_ground = true,
      target = spidertron,
      surface = surface,
      time_to_live = ttl,
    }),
    ring = rendering.draw_circle({
      color = { r = 0.3, g = 0.9, b = 0.8, a = 0.6 },
      radius = RADIUS_OUT,
      width = 2,
      filled = false,
      draw_on_ground = true,
      target = spidertron,
      surface = surface,
      time_to_live = ttl,
    }),
    light = rendering.draw_light({
      sprite = "utility/light_medium",
      scale = 2,
      intensity = 0.35,
      color = { r = 0.3, g = 0.9, b = 0.8 },
      target = spidertron,
      surface = surface,
      time_to_live = ttl,
    }),
  }
end

--- @param ai table
function M.stop_restock(ai)
  local fx = storage.restock_fx and storage.restock_fx[ai.unit_number]
  if not fx then
    return
  end
  storage.restock_fx[ai.unit_number] = nil
  for _, key in ipairs({ "dome", "ring", "light" }) do
    local obj = fx[key]
    if obj and obj.valid then
      obj.destroy()
    end
  end
end

--- Called every tick; no-op unless something is hunkered down.
function M.on_tick()
  local all = storage.restock_fx
  if not all or next(all) == nil then
    return
  end
  local tick = game.tick
  for unit_number, fx in pairs(all) do
    if not (fx.entity.valid and fx.dome.valid and fx.ring.valid) then
      all[unit_number] = nil
      for _, key in ipairs({ "dome", "ring", "light" }) do
        if fx[key] and fx[key].valid then
          fx[key].destroy()
        end
      end
    else
      local age = tick - fx.started
      local radius
      if age < CROUCH_TICKS then
        radius = RADIUS_OUT + (RADIUS_IN - RADIUS_OUT) * ease_out(age / CROUCH_TICKS)
      else
        radius = RADIUS_IN + BREATH_AMPLITUDE * math.sin((age - CROUCH_TICKS) * 2 * math.pi / BREATH_PERIOD)
      end
      fx.dome.radius = radius
      fx.ring.radius = radius
    end
  end
end

return M
