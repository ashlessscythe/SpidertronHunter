require("prototypes.custom-input")
require("prototypes.scout-remote")
require("prototypes.guard-zone-tool")

data:extend({
  {
    type = "custom-event",
    name = "on_spidertron_hunter_enabled",
  },
  {
    type = "custom-event",
    name = "on_spidertron_hunter_disabled",
  },
  {
    type = "custom-event",
    name = "on_spidertron_scout_enabled",
  },
  {
    type = "custom-event",
    name = "on_spidertron_scout_disabled",
  },
})
