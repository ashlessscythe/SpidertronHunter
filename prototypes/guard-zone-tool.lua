--- Drag-to-draw guard zone tool, handed out by the fleet manager.
data:extend({
  {
    type = "selection-tool",
    name = "sh-guard-zone-tool",
    icon = "__SpidertronHunter__/graphics/shortcut/hunter-x56.png",
    icon_size = 56,
    flags = { "not-stackable", "only-in-cursor", "spawnable" },
    auto_recycle = false,
    subgroup = "spawnables",
    stack_size = 1,
    select = {
      border_color = { 255, 140, 25 },
      mode = { "nothing" },
      cursor_box_type = "entity",
    },
    alt_select = {
      border_color = { 255, 140, 25 },
      mode = { "nothing" },
      cursor_box_type = "entity",
    },
    reverse_select = {
      border_color = { 255, 40, 40 },
      mode = { "nothing" },
      cursor_box_type = "not-allowed",
    },
  },
})
