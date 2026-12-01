--- Pure-Lua tests: after a failed restock the hunter waits at home instead of ping-ponging.

local harness = require("tests.harness")
local States = require("scripts.states")
local settings_mod = require("scripts.settings")
local logistics = require("scripts.logistics")
local common = require("scripts.ai_common")
require("scripts.ai_states")

local function setup(overrides)
  storage = {
    spiders = {},
    path_statuses = {},
    path_queue = {},
    target_claims = {},
    settings_cache = setmetatable(overrides or {}, { __index = settings_mod.DEFAULTS }),
  }
  game.tick = 5000
end

local function make_spider(health)
  return {
    valid = true,
    type = "spider-vehicle",
    name = "spidertron",
    unit_number = 7,
    health = health or 3000,
    max_health = 3000,
    position = { x = 0, y = 0 },
    surface_index = 1,
    follow_target = nil,
    autopilot_destination = nil,
    force = { connected_players = {} },
  }
end

local function make_ai(spider, state)
  return {
    entity = spider,
    unit_number = spider.unit_number,
    role = "hunter",
    state = state,
    state_entered_tick = game.tick,
    home = { surface_index = 1, x = 0, y = 0 },
  }
end

--- Patch logistics for one test; returns a restore function.
local function patch_logistics(low_ammo, restock_done)
  local orig_below, orig_update = logistics.ammo_below_threshold, logistics.update_restock
  logistics.ammo_below_threshold = function() return low_ammo.value end
  logistics.update_restock = function() return restock_done == nil and true or restock_done end
  return function()
    logistics.ammo_below_threshold = orig_below
    logistics.update_restock = orig_update
  end
end

harness.run("resupply_blocker: low ammo, low health, both fine, scouts, restock disabled", function()
  setup()
  local low = { value = true }
  local restore = patch_logistics(low)
  local spider = make_spider(3000)
  local ai = make_ai(spider, "restocking")
  harness.assert_eq(common.resupply_blocker(ai), "no-ammo")
  low.value = false
  harness.assert_eq(common.resupply_blocker(ai), nil)
  spider.health = 300 -- 10% < 25% retreat threshold
  harness.assert_eq(common.resupply_blocker(ai), "damaged")
  spider.health = 3000
  ai.role = "scout"
  low.value = true
  harness.assert_eq(common.resupply_blocker(ai), nil)
  ai.role = "hunter"
  setup({ restock_enabled = false })
  harness.assert_eq(common.resupply_blocker(ai), nil)
  restore()
end)

harness.run("resupply_blocker: thresholds of 0 disable the checks", function()
  setup({ restock_ammo_percent = 0, retreat_health_percent = 0 })
  local restore = patch_logistics({ value = true })
  local spider = make_spider(10)
  harness.assert_eq(common.resupply_blocker(make_ai(spider, "restocking")), nil)
  restore()
end)

harness.run("restocking gives up with no ammo: hunter waits at home and does not resume", function()
  setup()
  local low = { value = true }
  local restore = patch_logistics(low)
  local spider = make_spider(3000)
  local ai = make_ai(spider, "restocking")
  storage.spiders[7] = ai
  States.update(ai)
  harness.assert_eq(ai.state, "waiting")
  harness.assert_eq(ai.wait_reason, "no-ammo")
  -- still no ammo many think cycles later: stays parked (this used to ping-pong every 60 s)
  for i = 1, 5 do
    game.tick = game.tick + 600
    States.update(ai)
  end
  harness.assert_eq(ai.state, "waiting")
  harness.assert_eq(ai.wait_reason, "no-ammo")
  restore()
end)

harness.run("waiting for ammo resumes patrol as soon as ammo is back", function()
  setup()
  local low = { value = true }
  local restore = patch_logistics(low)
  local spider = make_spider(3000)
  local ai = make_ai(spider, "restocking")
  storage.spiders[7] = ai
  States.update(ai)
  harness.assert_eq(ai.state, "waiting")
  low.value = false -- player (or bots) topped up the ammo
  game.tick = game.tick + 60
  States.update(ai)
  harness.assert_eq(ai.state, "patrol")
  harness.assert_eq(ai.wait_reason, nil)
  restore()
end)

harness.run("restocking gives up while damaged: waits for repair, then resumes", function()
  setup()
  local restore = patch_logistics({ value = false })
  local spider = make_spider(300)
  local ai = make_ai(spider, "restocking")
  storage.spiders[7] = ai
  States.update(ai)
  harness.assert_eq(ai.state, "waiting")
  harness.assert_eq(ai.wait_reason, "damaged")
  spider.health = 3000
  game.tick = game.tick + 60
  States.update(ai)
  harness.assert_eq(ai.state, "patrol")
  restore()
end)

harness.run("restocking finishing with ammo and health restored goes straight to patrol", function()
  setup()
  local restore = patch_logistics({ value = false })
  local ai = make_ai(make_spider(3000), "restocking")
  storage.spiders[7] = ai
  States.update(ai)
  harness.assert_eq(ai.state, "patrol")
  restore()
end)

harness.run("waiting for resupply re-engages the retreat origin when that setting is on", function()
  setup({ reengage_after_retreat = true })
  local low = { value = true }
  local restore = patch_logistics(low)
  local ai = make_ai(make_spider(3000), "restocking")
  ai.retreat_origin = { surface_index = 1, x = 50, y = 50 }
  storage.spiders[7] = ai
  States.update(ai)
  harness.assert_eq(ai.state, "waiting")
  low.value = false
  game.tick = game.tick + 60
  local orig_go_to = require("scripts.movement").go_to
  require("scripts.movement").go_to = function() end
  States.update(ai)
  require("scripts.movement").go_to = orig_go_to
  harness.assert_eq(ai.state, "reengaging")
  restore()
end)

---------------------------------------------------------------------------
-- Per-weapon ammo, minimum loadout, fuel
---------------------------------------------------------------------------

local function inv(stacks)
  local t = {}
  for i, s in ipairs(stacks) do
    t[i] = { valid_for_read = true, name = s[1], count = s[2], quality = "normal" }
  end
  return t
end

--- Spider with ammo stacks, optional ammo logistic requests and an optional burner.
local function loadout_spider(ammo, requests, fuel)
  local spider = make_spider(3000)
  local ammo_inv = inv(ammo)
  spider.get_inventory = function() return ammo_inv end
  local filters = {}
  for _, r in ipairs(requests or {}) do
    filters[#filters + 1] = { value = { name = r[1], quality = "normal" }, min = r[2] }
  end
  spider.get_requester_point = function()
    return { sections = { { active = true, multiplier = 1, filters = filters } } }
  end
  if fuel then
    spider.burner = { inventory = inv(fuel.stacks or {}), remaining_burning_fuel = fuel.burning or 0 }
  end
  return spider
end

local function with_prototypes(fn)
  local orig = prototypes
  prototypes = {
    item = {
      ["rocket"] = { ammo_category = "rocket" },
      ["bullet"] = { ammo_category = "bullet" },
      ["coal"] = { fuel_value = 4000000 },
    },
  }
  local ok, err = pcall(fn)
  prototypes = orig
  if not ok then error(err, 0) end
end

harness.run("ammo: one dry weapon type triggers low ammo even when the average is fine", function()
  with_prototypes(function()
    setup()
    -- rockets full (100/100), bullets 5/100: average 52% but bullets are at 5%
    local spider = loadout_spider({ { "rocket", 100 }, { "bullet", 5 } }, { { "rocket", 100 }, { "bullet", 100 } })
    local ai = make_ai(spider, "patrol")
    harness.assert_true(logistics.ammo_below_threshold(spider, 20, ai))
    harness.assert_eq(logistics.ammo_fill_ratio(spider, ai), 0.05)
    harness.assert_eq(common.resupply_blocker(ai), "no-ammo")
  end)
end)

harness.run("ammo: all weapon types above the threshold is not low", function()
  with_prototypes(function()
    setup()
    local spider = loadout_spider({ { "rocket", 60 }, { "bullet", 50 } }, { { "rocket", 100 }, { "bullet", 100 } })
    harness.assert_false(logistics.ammo_below_threshold(spider, 20, make_ai(spider, "patrol")))
  end)
end)

harness.run("ammo: baseline is tracked per category when there is no request", function()
  with_prototypes(function()
    setup()
    local spider = loadout_spider({ { "rocket", 100 }, { "bullet", 100 } })
    local ai = make_ai(spider, "patrol")
    ai.ammo_baseline_cats = logistics.snapshot_ammo_baseline_cats(spider)
    harness.assert_eq(ai.ammo_baseline_cats.rocket, 100)
    spider.get_inventory = function() return inv({ { "rocket", 100 }, { "bullet", 10 } }) end
    harness.assert_true(logistics.ammo_below_threshold(spider, 20, ai))
  end)
end)

harness.run("min loadout: returns home below N rounds per weapon type, 0 disables", function()
  with_prototypes(function()
    setup()
    local spider = loadout_spider({ { "rocket", 40 } }, { { "rocket", 100 } })
    local ai = make_ai(spider, "patrol")
    harness.assert_false(logistics.ammo_below_threshold(spider, 20, ai, 0))
    harness.assert_false(logistics.ammo_below_threshold(spider, 20, ai, 40))
    harness.assert_true(logistics.ammo_below_threshold(spider, 20, ai, 50))
    -- percent check disabled, minimum loadout alone still works
    harness.assert_true(logistics.ammo_below_threshold(spider, 0, ai, 50))
    -- minimum is capped at the request, so a request of 30 is satisfied by 30
    local small = loadout_spider({ { "rocket", 30 } }, { { "rocket", 30 } })
    harness.assert_false(logistics.ammo_below_threshold(small, 0, make_ai(small, "patrol"), 500))
  end)
end)

harness.run("min loadout: setting makes the hunter turn back and blocks leaving home", function()
  with_prototypes(function()
    setup({ min_loadout = 50, restock_ammo_percent = 0 })
    local spider = loadout_spider({ { "rocket", 40 } }, { { "rocket", 100 } })
    spider.position = { x = 500, y = 0 }
    local ai = make_ai(spider, "patrol")
    harness.assert_eq(common.resupply_blocker(ai), "no-ammo")
  end)
end)

harness.run("fuel: burner spidertrons return home when low; vanilla (no burner) never do", function()
  with_prototypes(function()
    setup()
    local low = loadout_spider({ { "rocket", 100 } }, { { "coal", 10 }, { "rocket", 100 } }, { stacks = { { "coal", 1 } } })
    local ai = make_ai(low, "patrol")
    harness.assert_true(logistics.fuel_below_threshold(low, 15, ai))
    harness.assert_eq(common.resupply_blocker(ai), "no-fuel")
    local full = loadout_spider({}, { { "coal", 10 } }, { stacks = { { "coal", 10 } } })
    harness.assert_false(logistics.fuel_below_threshold(full, 15, make_ai(full, "patrol")))
    local burning = loadout_spider({}, { { "coal", 10 } }, { stacks = {}, burning = 20000000 })
    harness.assert_false(logistics.fuel_below_threshold(burning, 15, make_ai(burning, "patrol")))
    local vanilla = loadout_spider({}, {})
    harness.assert_false(logistics.fuel_below_threshold(vanilla, 15, make_ai(vanilla, "patrol")))
    harness.assert_eq(logistics.fuel_fill_ratio(vanilla, make_ai(vanilla, "patrol")), 1)
  end)
end)

harness.run("fuel: baseline at enable is used when there is no fuel request; 0% disables", function()
  with_prototypes(function()
    setup()
    local spider = loadout_spider({}, {}, { stacks = { { "coal", 10 } } })
    local ai = make_ai(spider, "patrol")
    ai.fuel_baseline = logistics.snapshot_fuel_baseline(spider)
    harness.assert_eq(ai.fuel_baseline, 40000000)
    spider.burner.inventory = inv({ { "coal", 1 } })
    harness.assert_true(logistics.fuel_below_threshold(spider, 15, ai))
    harness.assert_false(logistics.fuel_below_threshold(spider, 0, ai))
  end)
end)

harness.run("restocking gives up with no fuel: waits at home, resumes once refuelled", function()
  with_prototypes(function()
    setup()
    local spider = loadout_spider({ { "rocket", 100 } }, { { "coal", 10 }, { "rocket", 100 } }, { stacks = { { "coal", 0 } } })
    spider.burner.inventory = inv({})
    local ai = make_ai(spider, "restocking")
    storage.spiders[7] = ai
    local orig = logistics.update_restock
    logistics.update_restock = function() return true end
    States.update(ai)
    harness.assert_eq(ai.state, "waiting")
    harness.assert_eq(ai.wait_reason, "no-fuel")
    spider.burner.inventory = inv({ { "coal", 10 } })
    game.tick = game.tick + 60
    States.update(ai)
    logistics.update_restock = orig
    harness.assert_eq(ai.state, "patrol")
  end)
end)
