--- Fleet manager: portrait group cards on the current surface.
local ai = require("scripts.ai")
local util = require("scripts.util")
local zones = require("scripts.zones")

local M = {}

local FRAME_NAME = "sh-manager-gui"
local CLOSE_BUTTON = "sh-manager-close"
local PIN_BUTTON = "sh-manager-pin"
local BTN_FOLLOW = "sh-mgr-follow"
local BTN_REMOTE = "sh-mgr-remote"
local BTN_HOME = "sh-mgr-home"
local BTN_VIEW = "sh-mgr-view"
local BTN_SETTINGS = "sh-mgr-settings"
local BTN_AI = "sh-mgr-ai"
local BTN_ZONE = "sh-mgr-zone"
local ZONE_TOOL = "sh-guard-zone-tool"

local SMALL_BTN = 28

local group_display_name = zones.group_name

--- @param player LuaPlayer
--- @return table<string, LuaEntity[]>
local function find_groups(player)
  local groups = {}
  local found = player.surface.find_entities_filtered({
    type = "spider-vehicle",
    force = player.force,
    to_be_deconstructed = false,
  })
  table.sort(found, function(a, b)
    return group_display_name(a) < group_display_name(b)
  end)
  for i = 1, #found do
    local spidertron = found[i]
    if spidertron.valid then
      local name = group_display_name(spidertron)
      local list = groups[name]
      if not list then
        list = {}
        groups[name] = list
      end
      list[#list + 1] = spidertron
    end
  end
  return groups
end

--- @param groups table<string, LuaEntity[]>
--- @return string[]
local function sorted_group_names(groups)
  local names = {}
  for name in pairs(groups) do
    names[#names + 1] = name
  end
  table.sort(names)
  return names
end

--- @param player_index integer
--- @return boolean
local function is_pinned(player_index)
  storage.manager_pinned = storage.manager_pinned or {}
  return storage.manager_pinned[player_index] == true
end

--- @param player_index integer
--- @param pinned boolean
local function set_pinned(player_index, pinned)
  storage.manager_pinned = storage.manager_pinned or {}
  storage.manager_pinned[player_index] = pinned or nil
end

--- @param members LuaEntity[]
--- @return boolean any_eligible, boolean all_enabled
local function group_ai_status(members)
  local any = false
  for i = 1, #members do
    local spidertron = members[i]
    if util.is_valid_spidertron(spidertron) then
      any = true
      if not ai.is_enabled(spidertron) then
        return true, false
      end
    end
  end
  return any, any
end

--- @param members LuaEntity[]
--- @return integer hunters, integer scouts
local function group_role_counts(members)
  local hunters = 0
  local scouts = 0
  for i = 1, #members do
    local spidertron = members[i]
    if util.is_valid_spidertron(spidertron) then
      local role = ai.get_role(spidertron)
      if role == "hunter" then
        hunters = hunters + 1
      elseif role == "scout" then
        scouts = scouts + 1
      end
    end
  end
  return hunters, scouts
end

--- Compact helper caption like "2H, 1S"; nil when none enabled.
--- @param hunters integer
--- @param scouts integer
--- @return string?
local function role_counts_caption(hunters, scouts)
  local parts = {}
  if hunters > 0 then
    parts[#parts + 1] = tostring(hunters) .. "H"
  end
  if scouts > 0 then
    parts[#parts + 1] = tostring(scouts) .. "S"
  end
  if #parts == 0 then
    return nil
  end
  return table.concat(parts, ", ")
end

--- @param parent LuaGuiElement
--- @param action string
--- @param tooltip LocalisedString
--- @param sprite string
--- @param group_name string
--- @param opts {size: integer?, toggled: boolean?}?
local function add_action_button(parent, action, tooltip, sprite, group_name, opts)
  opts = opts or {}
  local btn = parent.add({
    type = "sprite-button",
    name = action .. "/" .. group_name,
    style = "slot_button",
    tooltip = tooltip,
    sprite = sprite,
    toggled = opts.toggled or false,
    tags = { sh_mgr = action, sh_group = group_name },
  })
  local size = opts.size or SMALL_BTN
  btn.style.size = size
  btn.style.padding = 0
  return btn
end

--- Window positions are per player so multiplayer clients don't overwrite each other.
--- @param player_index integer
--- @return GuiLocation?
local function get_window_position(player_index)
  return storage.manager_window_positions and storage.manager_window_positions[player_index]
end

--- @param player_index integer
--- @param location GuiLocation
local function set_window_position(player_index, location)
  storage.manager_window_positions = storage.manager_window_positions or {}
  storage.manager_window_positions[player_index] = location
end

--- @param player LuaPlayer
local function remember_location(player)
  local frame = player.gui.screen[FRAME_NAME]
  if frame and frame.valid and frame.location then
    set_window_position(player.index, frame.location)
  end
end

--- @return integer
local function open_count()
  return storage.manager_open_count or 0
end

--- @param delta integer
local function adjust_open_count(delta)
  storage.manager_open_count = math.max(0, open_count() + delta)
end

--- @param player LuaPlayer
--- @param counting boolean? when true, decrement open count if a window was destroyed
local function destroy_gui(player, counting)
  remember_location(player)
  local frame = player.gui.screen[FRAME_NAME]
  if frame and frame.valid then
    frame.destroy()
    if counting then
      adjust_open_count(-1)
    end
  end
end

--- Mark the fleet manager for a deferred rebuild (no-op if no window is open).
function M.mark_dirty()
  if open_count() > 0 then
    storage.manager_dirty = true
  end
end

--- Rebuild any open manager windows if marked dirty. Call from tick-1.
--- Also reconciles open_count (custom GUIs are not saved; count can be stale after load).
function M.flush_dirty()
  if not storage.manager_dirty then
    return
  end
  storage.manager_dirty = false
  local n = 0
  for _, player in pairs(game.players) do
    if player.valid and player.gui.screen[FRAME_NAME] then
      n = n + 1
      M.open(player, true)
    end
  end
  storage.manager_open_count = n
end

--- Reset counters (on_init / on_configuration_changed only — never on_load).
function M.reset_tracking()
  storage.manager_open_count = 0
  storage.manager_dirty = false
end

--- @param gui LuaGuiElement
--- @param player LuaPlayer
local function add_titlebar(gui, player)
  local titlebar = gui.add({ type = "flow", name = "sh-manager-titlebar" })
  titlebar.drag_target = gui
  titlebar.add({
    type = "label",
    style = "frame_title",
    caption = { "sh.manager-title" },
    ignored_by_interaction = true,
  })
  local filler = titlebar.add({
    type = "empty-widget",
    style = "draggable_space",
    ignored_by_interaction = true,
  })
  filler.style.height = 24
  filler.style.horizontally_stretchable = true

  local pinned = is_pinned(player.index)
  titlebar.add({
    type = "sprite-button",
    name = PIN_BUTTON,
    style = "frame_action_button",
    sprite = "utility/pin_center",
    tooltip = { "sh.manager-pin-tooltip" },
    toggled = pinned,
  })
  titlebar.add({
    type = "sprite-button",
    name = CLOSE_BUTTON,
    style = "frame_action_button",
    sprite = "utility/close",
    tooltip = { "gui.close-instruction" },
  })
end

--- @param list LuaGuiElement
--- @param player LuaPlayer
--- @param group_name string
--- @param members LuaEntity[]
local function add_group_card(list, player, group_name, members)
  local card = list.add({
    type = "frame",
    name = "sh-mgr-card/" .. group_name,
    style = "inside_shallow_frame",
    direction = "vertical",
  })
  card.style.horizontally_stretchable = true
  card.style.padding = 6
  card.style.top_margin = 2
  card.style.bottom_margin = 2

  local header = card.add({ type = "flow", direction = "horizontal", name = "header" })
  header.style.vertical_align = "center"
  header.style.horizontally_stretchable = true

  local leader = members[1]
  local swatch = header.add({ type = "label", caption = "●" })
  if leader and leader.color then
    swatch.style.font_color = leader.color
  end

  local title = header.add({
    type = "label",
    caption = group_name .. "  ×" .. tostring(#members),
    style = "caption_label",
  })
  title.style.horizontally_stretchable = true

  local can_follow = player.character
    and player.character.valid
    and player.character.surface_index == player.surface_index
  if can_follow then
    add_action_button(
      header,
      BTN_FOLLOW,
      { "sh.manager-follow-tooltip" },
      "utility/player_force_icon",
      group_name,
      { size = 36 }
    )
  end

  local hunters, scouts = group_role_counts(members)
  local role_caption = role_counts_caption(hunters, scouts)
  if role_caption then
    local roles = card.add({
      type = "label",
      name = "roles",
      caption = role_caption,
      tooltip = { "sh.manager-role-counts-tooltip" },
    })
    roles.style.font = "default-small"
    roles.style.top_margin = 2
  end

  local actions = card.add({ type = "flow", direction = "horizontal", name = "actions" })
  actions.style.horizontal_spacing = 2
  actions.style.top_margin = 4

  add_action_button(actions, BTN_REMOTE, { "sh.manager-remote-tooltip" }, "item/spidertron-remote", group_name)
  add_action_button(actions, BTN_HOME, { "sh.manager-home-tooltip" }, "utility/shoot_cursor_green", group_name)
  add_action_button(actions, BTN_VIEW, { "sh.manager-view-tooltip" }, "utility/search_icon", group_name)
  add_action_button(actions, BTN_SETTINGS, { "sh.manager-settings-tooltip" }, "utility/equipment_grid", group_name)

  local zone_count = #zones.for_group(player.force.index, player.surface.index, group_name)
  add_action_button(
    actions,
    BTN_ZONE,
    { "sh.manager-zone-tooltip", zone_count },
    "item/" .. ZONE_TOOL,
    group_name,
    { toggled = zone_count > 0 }
  )

  local any_eligible, all_on = group_ai_status(members)
  if any_eligible then
    add_action_button(
      actions,
      BTN_AI,
      { "sh.manager-ai-tooltip" },
      all_on and "utility/check_mark_green" or "utility/stop",
      group_name,
      { toggled = all_on }
    )
  end
end

--- @param player LuaPlayer
--- @param rebuild boolean?
function M.open(player, rebuild)
  if not player or not player.valid then
    return
  end
  local existing = player.gui.screen[FRAME_NAME]
  local had_window = existing and existing.valid
  -- Rebuild/replace without adjusting open count; count is bumped only on first open.
  destroy_gui(player, false)

  local frame = player.gui.screen.add({
    type = "frame",
    name = FRAME_NAME,
    direction = "vertical",
  })
  frame.style.minimal_width = 220
  frame.style.maximal_width = 280
  local saved_position = get_window_position(player.index)
  if saved_position then
    frame.location = saved_position
  else
    frame.auto_center = true
  end
  add_titlebar(frame, player)

  local groups = find_groups(player)
  local names = sorted_group_names(groups)
  if #names == 0 then
    frame.add({
      type = "label",
      caption = { "sh.manager-empty" },
    })
  else
    local scroll = frame.add({
      type = "scroll-pane",
      name = "sh-manager-scroll",
      direction = "vertical",
      horizontal_scroll_policy = "never",
      vertical_scroll_policy = "auto",
    })
    scroll.style.maximal_height = 420
    scroll.style.horizontally_stretchable = true

    local list = scroll.add({
      type = "flow",
      name = "sh-manager-list",
      direction = "vertical",
    })
    list.style.horizontally_stretchable = true
    list.style.vertical_spacing = 0

    for i = 1, #names do
      add_group_card(list, player, names[i], groups[names[i]])
    end
  end

  if not had_window then
    adjust_open_count(1)
  end

  -- Pinned windows stay up when opening entity GUIs / Esc elsewhere.
  if not is_pinned(player.index) then
    player.opened = frame
  elseif player.opened and player.opened.object_name == "LuaGuiElement" and player.opened.name == FRAME_NAME then
    player.opened = nil
  end
end

--- @param player LuaPlayer
function M.close(player)
  if not player or not player.valid then
    return
  end
  destroy_gui(player, true)
end

--- @param player LuaPlayer
function M.toggle(player)
  if not player or not player.valid then
    return
  end
  if player.gui.screen[FRAME_NAME] then
    M.close(player)
  else
    M.open(player)
  end
end

--- @param player LuaPlayer
--- @param group_name string
--- @return LuaEntity[]?
local function group_members(player, group_name)
  return find_groups(player)[group_name]
end

--- @param spidertron LuaEntity
--- @param player LuaPlayer
local function vanilla_follow(spidertron, player)
  if not spidertron or not spidertron.valid then
    return
  end
  if not player.character or not player.character.valid then
    return
  end
  if spidertron.surface_index ~= player.character.surface_index then
    return
  end
  spidertron.autopilot_destination = nil
  spidertron.follow_target = player.character
end

--- Enable Off spiders as Hunter; if all already on, disable all.
--- @param members LuaEntity[]
--- @param player LuaPlayer
local function toggle_group_ai(members, player)
  local eligible = {}
  local any_off = false
  for i = 1, #members do
    local spidertron = members[i]
    if util.is_valid_spidertron(spidertron) then
      eligible[#eligible + 1] = spidertron
      if not ai.is_enabled(spidertron) then
        any_off = true
      end
    end
  end
  if #eligible == 0 then
    return
  end
  if any_off then
    for i = 1, #eligible do
      if not ai.is_enabled(eligible[i]) then
        ai.enable(eligible[i], player)
      end
    end
  else
    for i = 1, #eligible do
      ai.disable(eligible[i], player)
    end
  end
end

--- Enable Off spiders as Scout (leaves Hunters/Scouts alone; refuses armed).
--- @param members LuaEntity[]
--- @param player LuaPlayer
local function enable_group_scouts(members, player)
  for i = 1, #members do
    local spidertron = members[i]
    if util.is_valid_spidertron(spidertron) and not ai.is_enabled(spidertron) then
      ai.enable_scout(spidertron, player)
    end
  end
end

--- @param event EventData.on_gui_click
function M.on_gui_click(event)
  local element = event.element
  if not element or not element.valid then
    return
  end
  local player = game.get_player(event.player_index)
  if not player then
    return
  end

  if element.name == CLOSE_BUTTON then
    M.close(player)
    return
  end

  if element.name == PIN_BUTTON then
    local pinned = not is_pinned(player.index)
    set_pinned(player.index, pinned)
    M.open(player, true)
    return
  end

  local action = element.tags and element.tags.sh_mgr
  if type(action) ~= "string" then
    return
  end
  if action ~= BTN_FOLLOW
    and action ~= BTN_REMOTE
    and action ~= BTN_HOME
    and action ~= BTN_VIEW
    and action ~= BTN_SETTINGS
    and action ~= BTN_AI
    and action ~= BTN_ZONE
  then
    return
  end

  local group_name = element.tags.sh_group
  if type(group_name) ~= "string" then
    return
  end
  local members = group_members(player, group_name)
  if not members or #members == 0 then
    return
  end

  if action == BTN_ZONE then
    -- Click = draw zones; Ctrl-click = remove all of this group's zones on this surface.
    if event.control then
      zones.remove(player.force.index, player.surface.index, group_name)
      M.open(player, true)
      return
    end
    if not player.clear_cursor() or not player.cursor_stack then
      return
    end
    player.cursor_stack.set_stack({ name = ZONE_TOOL })
    storage.zone_tool_group = storage.zone_tool_group or {}
    storage.zone_tool_group[player.index] = group_name
    return
  end

  if action == BTN_FOLLOW then
    for i = 1, #members do
      local spidertron = members[i]
      if not ai.follow_player(spidertron, player) then
        vanilla_follow(spidertron, player)
      end
    end
    return
  end

  if action == BTN_REMOTE then
    if not player.is_cursor_empty() then
      return
    end
    local cursor = player.cursor_stack
    if not cursor then
      return
    end
    cursor.set_stack({ name = "spidertron-remote" })
    player.spidertron_remote_selection = members
    return
  end

  if action == BTN_HOME then
    -- Click = go home; Ctrl-click = set each spider's home to its current position.
    if event.control then
      for i = 1, #members do
        ai.set_home(members[i])
      end
      util.flying_text(player, { "sh.home-set" }, player.position)
    else
      for i = 1, #members do
        ai.return_home(members[i])
      end
    end
    return
  end

  if action == BTN_VIEW then
    local spidertron = members[1]
    if spidertron and spidertron.valid then
      player.set_controller({
        type = defines.controllers.remote,
        position = spidertron.position,
      })
    end
    return
  end

  if action == BTN_SETTINGS then
    local spidertron = members[1]
    if spidertron and spidertron.valid then
      player.set_controller({
        type = defines.controllers.remote,
        position = spidertron.position,
      })
      player.opened = spidertron
      -- Unpinned manager closes when opened changes; pinned stays up.
    end
    return
  end

  if action == BTN_AI then
    -- Click = Off→Hunter / all-on→disable; Ctrl-click = Off→Scout only.
    if event.control then
      enable_group_scouts(members, player)
    else
      toggle_group_ai(members, player)
    end
    M.open(player, true)
  end
end

--- Guard zone tool: drag adds a zone, right-drag removes the zones it touches.
--- @param event EventData.on_player_selected_area|EventData.on_player_reverse_selected_area
--- @param removing boolean
function M.on_zone_selected(event, removing)
  if event.item ~= ZONE_TOOL then
    return
  end
  local player = game.get_player(event.player_index)
  local group = player and storage.zone_tool_group and storage.zone_tool_group[player.index]
  if not group then
    return
  end
  local force_index, surface_index = player.force.index, event.surface.index
  if removing then
    if zones.remove(force_index, surface_index, group, event.area) > 0 then
      util.flying_text(player, { "sh.zone-removed", group })
    end
  elseif zones.add(force_index, surface_index, group, event.area) then
    util.flying_text(player, { "sh.zone-added", group })
  end
  M.mark_dirty()
end

--- Keep zones with a group whose last member was renamed.
--- @param entity LuaEntity
--- @param old_name string?
function M.on_spidertron_renamed(entity, old_name)
  local old_group = (old_name and old_name ~= "") and old_name or entity.name
  local new_group = zones.group_name(entity)
  local force_index, surface_index = entity.force.index, entity.surface_index
  local others = entity.surface.find_entities_filtered({ type = "spider-vehicle", force = entity.force })
  for i = 1, #others do
    if zones.group_name(others[i]) == old_group then
      zones.mark_dirty()
      return
    end
  end
  if #zones.for_group(force_index, surface_index, new_group) == 0 then
    zones.rename_group(force_index, surface_index, old_group, new_group)
  end
  zones.mark_dirty()
end

--- @param event EventData.on_gui_closed
function M.on_gui_closed(event)
  if not event.element or not event.element.valid then
    return
  end
  if event.element.name ~= FRAME_NAME then
    return
  end
  local player = game.get_player(event.player_index)
  if not player then
    return
  end
  -- Pinned: ignore Esc / opened replacement; only Close / shortcut dismiss it.
  if is_pinned(player.index) then
    return
  end
  if event.element.location then
    set_window_position(event.player_index, event.element.location)
  end
  event.element.destroy()
  adjust_open_count(-1)
end

M.FRAME_NAME = FRAME_NAME

return M
