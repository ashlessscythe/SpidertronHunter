--- Pure-Lua tests: restock "hunker down" effect (render objects are faked).

local harness = require("tests.harness")
local States = require("scripts.states")
local settings_mod = require("scripts.settings")
local logistics = require("scripts.logistics")
local effects = require("scripts.effects")
require("scripts.ai_states")

local created

local function fake_object(kind, args)
  local obj = { valid = true, kind = kind, args = args, radius = args.radius }
  function obj.destroy()
    obj.valid = false
  end
  created[#created + 1] = obj
  return obj
end

local function setup(overrides)
  storage = {
    spiders = {},
    path_statuses = {},
    path_queue = {},
    target_claims = {},
    settings_cache = setmetatable(overrides or {}, { __index = settings_mod.DEFAULTS }),
  }
  game.tick = 1000
  created = {}
  rendering = {
    draw_circle = function(args) return fake_object("circle", args) end,
    draw_light = function(args) return fake_object("light", args) end,
  }
end

local function make_ai(unit_number)
  local spider = {
    valid = true,
    type = "spider-vehicle",
    name = "spidertron",
    unit_number = unit_number or 7,
    health = 3000,
    max_health = 3000,
    position = { x = 0, y = 0 },
    surface = {},
    surface_index = 1,
    force = { connected_players = {} },
  }
  return {
    entity = spider,
    unit_number = spider.unit_number,
    role = "hunter",
    state = "returning",
    state_entered_tick = game.tick,
    home = { surface_index = 1, x = 0, y = 0 },
  }
end

local function count_valid()
  local n = 0
  for _, o in ipairs(created) do
    if o.valid then n = n + 1 end
  end
  return n
end

local function with_restock_result(done, fn)
  local orig = logistics.update_restock
  logistics.update_restock = function() return done end
  local ok, err = pcall(fn)
  logistics.update_restock = orig
  if not ok then error(err, 0) end
end

harness.run("effects: start draws dome, ring and light on the ground around the spidertron", function()
  setup()
  local ai = make_ai()
  effects.start_restock(ai)
  harness.assert_eq(#created, 3)
  local fx = storage.restock_fx[7]
  harness.assert_true(fx.dome.args.filled)
  harness.assert_true(fx.dome.args.draw_on_ground)
  harness.assert_false(fx.ring.args.filled)
  harness.assert_eq(fx.dome.args.target, ai.entity)
  harness.assert_true(fx.dome.args.time_to_live > 0, "objects need a time_to_live safety net")
end)

harness.run("effects: dome contracts during the crouch, then breathes around the resting radius", function()
  setup()
  effects.start_restock(make_ai())
  local fx = storage.restock_fx[7]
  local start_radius = fx.dome.radius
  game.tick = game.tick + 15
  effects.on_tick()
  local mid = fx.dome.radius
  game.tick = game.tick + 15
  effects.on_tick()
  local settled = fx.dome.radius
  harness.assert_true(mid < start_radius and settled < mid, "radius should shrink while crouching")
  harness.assert_near(settled, 3.5, 1e-6, "crouch ends at the resting radius")
  harness.assert_eq(fx.ring.radius, fx.dome.radius, "ring follows the dome")
  for _ = 1, 200 do
    game.tick = game.tick + 1
    effects.on_tick()
    harness.assert_true(math.abs(fx.dome.radius - 3.5) <= 0.25 + 1e-9, "breathing stays in range")
  end
end)

harness.run("effects: stop removes every object and the record; stopping twice is harmless", function()
  setup()
  local ai = make_ai()
  effects.start_restock(ai)
  effects.stop_restock(ai)
  harness.assert_eq(count_valid(), 0)
  harness.assert_eq(storage.restock_fx[7], nil)
  effects.stop_restock(ai)
end)

harness.run("effects: restarting does not leak the previous objects", function()
  setup()
  local ai = make_ai()
  effects.start_restock(ai)
  effects.start_restock(ai)
  harness.assert_eq(#created, 6)
  harness.assert_eq(count_valid(), 3)
end)

harness.run("effects: on_tick is a no-op with nothing active, and cleans up after a destroyed spidertron", function()
  setup()
  effects.on_tick() -- storage.restock_fx is nil
  local ai = make_ai()
  effects.start_restock(ai)
  ai.entity.valid = false
  for _, o in ipairs(created) do
    if o.kind == "circle" then o.valid = false end -- the engine drops objects tied to a dead entity
  end
  effects.on_tick()
  harness.assert_eq(storage.restock_fx[7], nil)
  harness.assert_eq(count_valid(), 0, "the leftover light is destroyed too")
end)

harness.run("effects: stop on an invalid spidertron does not error", function()
  setup()
  local ai = make_ai()
  ai.entity.valid = false
  effects.start_restock(ai) -- silently ignored
  harness.assert_eq(#created, 0)
  effects.stop_restock(ai)
end)

harness.run("restocking state: effect runs while restocking and is removed on every exit", function()
  setup()
  with_restock_result(false, function()
    local ai = make_ai()
    storage.spiders[7] = ai
    States.transition(ai, "restocking")
    harness.assert_eq(count_valid(), 3)
    -- still waiting: effect stays
    States.update(ai)
    harness.assert_eq(ai.state, "restocking")
    harness.assert_eq(count_valid(), 3)
    -- leaving through any other state removes it
    States.transition(ai, "patrol")
    harness.assert_eq(count_valid(), 0)
    harness.assert_eq(storage.restock_fx[7], nil)
  end)
end)

harness.run("restocking state: finished restock clears the effect when the hunter heads out", function()
  setup()
  local ai = make_ai()
  storage.spiders[7] = ai
  local orig_blocker = require("scripts.ai_common").resupply_blocker
  require("scripts.ai_common").resupply_blocker = function() return nil end
  with_restock_result(true, function()
    States.transition(ai, "restocking")
    harness.assert_eq(count_valid(), 3)
    States.update(ai)
    harness.assert_true(ai.state ~= "restocking")
    harness.assert_eq(count_valid(), 0)
  end)
  require("scripts.ai_common").resupply_blocker = orig_blocker
end)

harness.run("restocking state: setting off draws nothing", function()
  setup({ restock_effects = false })
  with_restock_result(false, function()
    local ai = make_ai()
    storage.spiders[7] = ai
    States.transition(ai, "restocking")
    harness.assert_eq(#created, 0)
    States.transition(ai, "patrol") -- exit with no effect must not error
  end)
end)

harness.run("effects: two hunters keep independent effects", function()
  setup()
  local a, b = make_ai(7), make_ai(8)
  effects.start_restock(a)
  effects.start_restock(b)
  harness.assert_eq(count_valid(), 6)
  effects.stop_restock(a)
  harness.assert_eq(count_valid(), 3)
  harness.assert_true(storage.restock_fx[8] ~= nil)
end)
