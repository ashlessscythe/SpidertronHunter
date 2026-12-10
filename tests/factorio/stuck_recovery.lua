-- Stuck recovery: a hunter that stops making progress is re-pathed, alerts after repeated tries,
-- and carries on once it can move again. "Stuck" is simulated by freezing the spider
-- (teleporting it back to the same spot every tick; LuaEntity.active is read-only for spidertrons):
-- its autopilot destination stays set but it does not get anywhere.
-- Tagged "visual": slow real-time scenarios, skipped by the default headless run.
local H = require("tests/factorio/helpers")
local alerts = require("scripts.alerts")
local ai_mod = require("scripts.ai")
local zoom_to, spawn_hunter, count_enemies = H.zoom_to, H.spawn_hunter, H.count_enemies

--- Count stuck re-paths and "stuck" alerts for the rest of the test.
local function watch_stuck()
  local seen = { repaths = 0, alerts = 0 }
  local on_stuck_repath, notify = alerts.on_stuck_repath, alerts.notify
  alerts.on_stuck_repath = function(...)
    seen.repaths = seen.repaths + 1
    return on_stuck_repath(...)
  end
  alerts.notify = function(spider, kind, ...)
    if kind == "stuck" then seen.alerts = seen.alerts + 1 end
    return notify(spider, kind, ...)
  end
  after_test(function()
    alerts.on_stuck_repath, alerts.notify = on_stuck_repath, notify
  end)
  return seen
end

--- A hunter heading for a far nest. Once it has walked a way it is pinned in place; each tick
--- after that, on_tick_frozen(spider, release) runs (call release() to let it go).
local function frozen_hunter(on_tick_frozen)
  zoom_to(0, 0, 0.25)
  local spider = spawn_hunter(-60, 0)
  H.spawn_enemy("biter-spawner", 100, 0)
  ai_mod.enable(spider)
  local pin
  local released = false
  local function release() released = true end
  on_tick(function()
    assert(spider.valid, "spider died")
    if released then
      on_tick_frozen(spider, release)
      return
    end
    if not pin and spider.position.x > -40 then
      pin = { x = spider.position.x, y = spider.position.y }
    end
    if pin then
      spider.teleport(pin)
      on_tick_frozen(spider, release)
    end
  end)
  return spider
end

tags("visual")
describe("stuck recovery", function()
  before_each(function() H.clear_lake(); H.clear_arena() end)
  after_each(function() H.clear_arena(); H.clear_lake() end)

  test("a frozen hunter is re-pathed, and finishes the job once it can move again", function()
    async(60 * 120)
    local seen = watch_stuck()
    local released = false
    frozen_hunter(function(_, release)
      if not released and seen.repaths >= 1 then
        released = true
        assert(seen.alerts == 0, "alerted after a single re-path")
        release()
      end
      if released and count_enemies() == 0 then done() end
    end)
  end)

  test("repeated re-paths in the same spot raise a stuck alert", function()
    async(60 * 120)
    local seen = watch_stuck()
    local released = false
    frozen_hunter(function(_, release)
      if not released and seen.alerts >= 1 then
        released = true
        assert(seen.repaths == alerts.STUCK_REPATHS_BEFORE_ALERT,
          "alert after " .. seen.repaths .. " re-paths, expected " .. alerts.STUCK_REPATHS_BEFORE_ALERT)
        release()
      end
      if released and count_enemies() == 0 then done() end
    end)
  end)

  test("a hunter that keeps moving is never re-pathed", function()
    async(60 * 90)
    local seen = watch_stuck()
    zoom_to(0, 0, 0.25)
    local spider = spawn_hunter(-60, 0)
    H.spawn_enemy("biter-spawner", 100, 0)
    ai_mod.enable(spider)
    on_tick(function()
      assert(seen.repaths == 0, "re-pathed a hunter that was walking normally")
      if count_enemies() == 0 then done() end
    end)
  end)
end)
