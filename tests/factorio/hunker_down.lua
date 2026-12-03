-- In-game hunker-down effect: a hunter that returns home damaged and low on ammo waits in
-- RESTOCKING (until repaired; no logistic network here, so the test repairs it), showing the dome, then the effect is removed.
-- Tagged "visual" so the headless run skips it. Watch with:
--   scripts/watch_factorio_tests.sh --run "hunker"
local H = require("tests/factorio/helpers")
local spawn_hunter, zoom_to, clear_arena = H.spawn_hunter, H.zoom_to, H.clear_arena

local function call(method, ...) return remote.call("SpidertronHunter", method, ...) end
local function state_of(spider) local d = call("get_ai_data", spider); return d and d.state end
local function fx_of(spider) return storage.restock_fx and storage.restock_fx[spider.unit_number] end

local function set_setting(name, value)
  local old = settings.global[name].value
  settings.global[name] = { value = value }
  storage.settings_cache = nil -- script-set values don't raise the mod's change event
  after_test(function()
    settings.global[name] = { value = old }
    storage.settings_cache = nil
  end)
end

--- Hunter at home, 5% ammo and 60% health, moved 80 tiles out so it walks back and restocks.
local function damaged_hunter_away()
  local spider = spawn_hunter(0, 0)
  call("enable", spider)
  spider.get_inventory(defines.inventory.spider_ammo).remove({ name = "rocket", count = 190 })
  spider.health = spider.max_health * 0.6
  spider.teleport({ 80, 0 })
  after_test(function() if spider.valid then call("disable", spider); spider.destroy() end end)
  return spider
end

tags("visual")
describe("hunker down", function()
  before_each(function() clear_arena() end)
  after_each(function() clear_arena() end)

  test("dome appears while restocking at home and is gone afterwards", function()
    zoom_to(0, 0, 0.8)
    local spider = damaged_hunter_away()
    local seen = false
    async(60 * 30)
    on_tick(function()
      if state_of(spider) == "restocking" then
        local fx = fx_of(spider)
        assert(fx, "no hunker-down effect while restocking")
        assert(fx.dome.valid and fx.ring.valid and fx.light.valid, "effect objects invalid")
        if not seen then
          seen = true
          -- Repairs never arrive without a logistic network (it would wait out the full timeout):
          -- hold the dome for ~3 s so it can be watched, then "repair" the hunter to end the wait.
          after_ticks(180, function() if spider.valid then spider.health = spider.max_health end end)
        end
      elseif seen then
        assert(not fx_of(spider), "effect left behind after restocking ended")
        done()
      end
    end)
  end)

  test("setting off: restocking shows no effect", function()
    set_setting("sh-restock-effects", false)
    zoom_to(0, 0, 0.8)
    local spider = damaged_hunter_away()
    local seen = false
    async(60 * 30)
    on_tick(function()
      if state_of(spider) == "restocking" then
        if not seen then
          seen = true
          after_ticks(180, function() if spider.valid then spider.health = spider.max_health end end)
        end
        assert(not fx_of(spider), "effect drawn although the setting is off")
      elseif seen then
        done()
      end
    end)
  end)
end)
