-- In-game resupply triggers: low ammo, minimum loadout, and fuel on a spidertron with no burner.
-- Headless and quick (no enemies): the hunter is enabled at home, ammo is removed, and it is
-- moved away from home so the low-ammo check fires.
local H = require("tests/factorio/helpers")
local spawn_hunter = H.spawn_hunter

local function call(method, ...) return remote.call("SpidertronHunter", method, ...) end
local function state_of(spider) local d = call("get_ai_data", spider); return d and d.state end

local function set_setting(name, value)
  local old = settings.global[name].value
  settings.global[name] = { value = value }
  storage.settings_cache = nil -- script-set values don't raise the mod's change event; force a re-read
  after_test(function()
    settings.global[name] = { value = old }
    storage.settings_cache = nil
  end)
end

--- Enable a stocked hunter at (0,0), drop `remove` rockets, then move it 80 tiles from home.
local function hunter_away(remove)
  local spider = spawn_hunter(0, 0) -- 200 rockets: also the baseline (no logistic request)
  call("enable", spider)
  if remove > 0 then
    spider.get_inventory(defines.inventory.spider_ammo).remove({ name = "rocket", count = remove })
  end
  spider.teleport({ 80, 0 })
  after_test(function() if spider.valid then call("disable", spider); spider.destroy() end end)
  return spider
end

describe("resupply triggers", function()
  before_each(function() H.clear_arena() end)
  after_each(function() H.clear_arena() end)

  test("ammo far below the restock percent sends the hunter home", function()
    local spider = hunter_away(190) -- 10 / 200 = 5%
    async(60 * 20)
    on_tick(function()
      if state_of(spider) == "returning" then done() end
    end)
  end)

  test("minimum loadout sends the hunter home even above the restock percent", function()
    set_setting("sh-min-loadout", 100)
    local spider = hunter_away(150) -- 50 / 200 = 25%: fine by percent, below the 100-round minimum
    async(60 * 20)
    on_tick(function()
      if state_of(spider) == "returning" then done() end
    end)
  end)

  test("same ammo without a minimum loadout stays out", function()
    local spider = hunter_away(150) -- 25% > 20%
    async(60 * 8)
    on_tick(function()
      assert(state_of(spider) ~= "returning", "hunter turned back at 25% ammo with no minimum loadout")
    end)
    after_ticks(60 * 7, function() done() end)
  end)

  test("a minimum loadout above the stocked amount does not trap a full hunter", function()
    set_setting("sh-min-loadout", 1000) -- capped at the 200 on board, which is full
    local spider = hunter_away(0)
    async(60 * 8)
    on_tick(function()
      assert(state_of(spider) ~= "returning", "full hunter turned back because of an unreachable minimum")
    end)
    after_ticks(60 * 7, function() done() end)
  end)

  test("fuel threshold is ignored by a vanilla spidertron (no burner)", function()
    set_setting("sh-restock-fuel-percent", 100)
    local spider = hunter_away(0)
    assert(spider.burner == nil, "vanilla spidertron unexpectedly has a burner")
    async(60 * 8)
    on_tick(function()
      assert(state_of(spider) ~= "returning", "vanilla hunter turned back for fuel")
    end)
    after_ticks(60 * 7, function() done() end)
  end)
end)

describe("resupply with quality ammo", function()
  before_each(function() H.clear_arena() end)
  after_each(function() H.clear_arena() end)

  test("a hunter holding the full quality-ammo request is not 'low'", function()
    if not prototypes.quality["uncommon"] then return end -- quality not enabled in this setup
    local spider = game.surfaces[1].create_entity({ name = "spidertron", position = { 0, 0 }, force = "player" })
    after_test(function() if spider.valid then spider.destroy() end end)
    local point = spider.get_requester_point()
    local section = point.add_section()
    section.set_slot(1, { value = { type = "item", name = "rocket", quality = "uncommon", comparator = "=" }, min = 100 })
    spider.get_inventory(defines.inventory.spider_ammo).insert({ name = "rocket", quality = "uncommon", count = 100 })
    local logistics = require("scripts.logistics")
    local current, desired = logistics.ammo_counts(spider, nil)
    assert(desired == 100 and current == 100, "counts " .. current .. "/" .. desired)
    local cats = logistics.ammo_category_counts(spider, nil)
    assert(#cats == 1 and cats[1].current == 100 and cats[1].desired == 100,
      "category counts wrong: " .. serpent.line(cats))
    assert(not logistics.ammo_below_threshold(spider, 20, nil, 50), "full quality ammo judged low")
  end)
end)
