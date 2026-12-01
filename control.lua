local prefix = "floor_item_picker_button_"

-- While a queued job is processed: the undo item its earlier ticks recorded
-- into, so the whole drag is a single undo step. nil means the game's
-- default, which starts a new undo item each tick.
local current_undo_index = nil

-- How many undo actions have been recorded for players, so a queued job can
-- tell whether a tick recorded any (see tag_job_undo_item).
local recorded_undo_actions = 0


-- Helper function to get the max tiles per tick setting for a player
-- This is a runtime-per-user setting, so each player can have their own value
function get_max_tiles_per_tick(player)
  if not (player and player.valid) then
    return prototypes.mod_setting["floor-placer-max-tiles-per-tick"].default_value
  end
  return settings.get_player_settings(player)["floor-placer-max-tiles-per-tick"].value
end

function log_error(msg)
  local log_prefix = "ERROR: "
  log(log_prefix .. msg)
  game.print(log_prefix .. msg)
end

-- Per-player state, keyed by player index:
--   active: whether the picker is open and the tool in use
--   selected: name of the selected tile item
--   selected_by_surface: surface index -> name of the tile item last selected
--     on that surface
--   gui_location: where the picker window was last dragged to
function get_player_state(player)
  storage.players = storage.players or {}
  local state = storage.players[player.index]
  if not state then
    state = {active = false}
    storage.players[player.index] = state
  end
  return state
end

-- Versions before 0.5.0 kept this state at the top level of storage, shared
-- by every player. Each player starts from the old shared selection and
-- window position; only players with the picker actually open are active.
function migrate_player_state()
  storage.players = storage.players or {}
  if storage.active == nil and storage.selected == nil and storage.gui_location == nil then
    return
  end
  for _, player in pairs(game.players) do
    local state = get_player_state(player)
    state.selected = state.selected or storage.selected
    state.gui_location = state.gui_location or storage.gui_location
    state.active = player.gui.screen.floor_item_picker_frame ~= nil
  end
  storage.active = nil
  storage.selected = nil
  storage.gui_location = nil
end

script.on_init(function()
  storage.placement_queue = storage.placement_queue or {}
  storage.tick_handler_registered = storage.tick_handler_registered or false
  storage.players = {}
end)

script.on_configuration_changed(function()
  storage.placement_queue = storage.placement_queue or {}
  storage.tick_handler_registered = storage.tick_handler_registered or false
  -- No longer used: a drag looks up its tile itself.
  storage.tile_items = nil
  migrate_player_state()
end)

script.on_event(defines.events.on_player_removed, function(event)
  if storage.players then
    storage.players[event.player_index] = nil
  end
end)

-- The tile item `player` last selected on the surface they're on, if any.
function get_surface_selection(player)
  local by_surface = get_player_state(player).selected_by_surface
  return by_surface and by_surface[player.surface.index]
end

-- With the picker open, moving to another surface switches to the tile last
-- used there. A surface with nothing remembered keeps the current selection.
script.on_event(defines.events.on_player_changed_surface, function(event)
  local player = game.get_player(event.player_index)
  if not player then return end
  if not get_player_state(player).active then return end
  local remembered = get_surface_selection(player)
  local _, item_to_tile = get_available_tile_items(player)
  if remembered and item_to_tile[remembered] then
    update_gui_selection(player, remembered)
  end
end)

script.on_event(defines.events.on_surface_deleted, function(event)
  for _, state in pairs(storage.players or {}) do
    if state.selected_by_surface then
      state.selected_by_surface[event.surface_index] = nil
    end
  end
end)

-- Event handlers aren't saved with the game, so a queue that was still being
-- processed when the game was saved needs its tick handler registered again.
-- (on_load can't modify storage, so storage.tick_handler_registered is left
-- as saved, which is true exactly when the handler must be registered.)
script.on_load(function()
  if storage.tick_handler_registered then
    script.on_event(defines.events.on_tick, process_placement_queue)
  end
end)

-- Each floor item has its own selection tool (see data-final-fixes.lua), so
-- the game highlights only the tiles that item can pave. "floor-selection-tool"
-- itself is the fallback, highlighting everything.
FLOOR_TOOL = "floor-selection-tool"
FLOOR_TOOL_PREFIX = "floor-selection-tool-"

function is_floor_tool(name)
  return name == FLOOR_TOOL or string.sub(name, 1, #FLOOR_TOOL_PREFIX) == FLOOR_TOOL_PREFIX
end

function tool_for_item(item_name)
  local name = item_name and (FLOOR_TOOL_PREFIX .. item_name)
  if name and prototypes.item[name] then
    return name
  end
  return FLOOR_TOOL
end

-- Whether `player` is holding one of this mod's selection tools.
function holding_floor_tool(player)
  local stack = player.cursor_stack
  return stack ~= nil and stack.valid_for_read and is_floor_tool(stack.name)
end

-- Puts the tool for `player`'s selected floor in their cursor, if they are
-- holding a different one of this mod's tools.
function swap_floor_tool(player)
  if not holding_floor_tool(player) then return end
  local tool = tool_for_item(get_player_state(player).selected)
  if player.cursor_stack.name ~= tool then
    player.cursor_stack.set_stack({name = tool, count = 1})
  end
end

script.on_event({defines.events.on_player_cursor_stack_changed}, function(event)
  local player = game.get_player(event.player_index)
  if not player then log_error("player nil"); return end

  if player.cursor_stack and player.cursor_stack.valid_for_read then
    -- Check if the cursor stack item is not the specific item you want
    if not is_floor_tool(player.cursor_stack.name) then
      toggle_off(player)
    end
  else
    if get_player_state(player).active then
      toggle_off(player)
    end
  end
end)

function handle_selected_area(event, underlay)
    if event.item and is_floor_tool(event.item) then
      local player = game.get_player(event.player_index)
      if not player then return end
      local state = get_player_state(player)
      if not state.active then
        -- The picker was closed without the tool being put away, so put it
        -- away now rather than leave a tool in hand that does nothing.
        if holding_floor_tool(player) then
          player.cursor_stack.clear()
        end
        return
      end

      local selected = state.selected
      if not selected then
        log_error("No item selected")
        return
      end
      process_selected_area_with_this_mod(event, selected, underlay)
    end
end

script.on_event(defines.events.on_player_selected_area, function(event)
  handle_selected_area(event, false)
end)

-- Alt-select (shift-drag) also places an underlay (landfill, ice platform,
-- ...) wherever the selected floor can't be placed directly.
script.on_event(defines.events.on_player_alt_selected_area, function(event)
  handle_selected_area(event, true)
end)

script.on_event({defines.events.on_lua_shortcut}, function(event)
  handle_on_lua_shortcut(event)
end)

script.on_event("floor-selection-tool-toggle", function(event)
  local player = game.get_player(event.player_index)
  if not player then log_error("player nil"); return end
  
  handle_on_lua_shortcut({
    prototype_name = "floor-shortcut",
    player_index = event.player_index
  })
end)

script.on_event("floor-selection-tool-next-tile", function(event)
  local player = game.get_player(event.player_index)
  if not player then log_error("player nil"); return end
  
  if get_player_state(player).active then
    cycle_tile(player, 1)
  end
end)

script.on_event("floor-selection-tool-previous-tile", function(event)
  local player = game.get_player(event.player_index)
  if not player then log_error("player nil"); return end
  
  if get_player_state(player).active then
    cycle_tile(player, -1)
  end
end)

function handle_on_lua_shortcut(event)
  if event.prototype_name == "floor-shortcut" then
    local player = game.get_player(event.player_index)
    if not player then log_error("player nil"); return end
    local data = get_player_state(player)

    if not data.active then
      data.active = true
      data.controller = player.controller_type

      if show_gui(player) == false then
        -- No tiles to place, so there's nothing to select or drag with.
        data.active = false
        return
      end

      -- Enable the selection cursor
      -- Check if the cursor stack is valid and clear it if so
      if player.cursor_stack and player.cursor_stack.valid_for_read then
        player.cursor_stack.clear()
      end

      player.cursor_stack.set_stack({name = tool_for_item(data.selected), count = 1})
    else
      toggle_off(player)
    end
  end
end

function toggle_off(player)
  get_player_state(player).active = false
  hide_gui(player)
  -- Clear the selection cursor
  -- This check _should_ be redundant, stack should always be present when GUI is
  if player.cursor_stack and player.cursor_stack.valid_for_read then
    if is_floor_tool(player.cursor_stack.name) then
      player.cursor_stack.clear()
    end
  end
end

-- The picker is the player's opened GUI, so Escape (or E) closes it. Switching
-- to or from map (remote) view closes it too, but then the player still
-- means to use it, so it's kept open. The game raises on_gui_closed for that
-- before on_player_controller_changed, with the new controller already in
-- place, so a controller other than the one last seen means the view is
-- switching.
function handle_gui_closed(event)
  local player = game.get_player(event.player_index)
  if not (player and event.element and event.element.valid
      and event.element.name == "floor_item_picker_frame") then
    return
  end
  local state = get_player_state(player)
  if state.active and state.controller and state.controller ~= player.controller_type then
    return
  end
  toggle_off(player)
end

script.on_event(defines.events.on_gui_closed, handle_gui_closed)

function handle_player_controller_changed(event)
  local player = game.get_player(event.player_index)
  if not player then return end
  local state = get_player_state(player)
  state.controller = player.controller_type
  if state.active then
    local frame = player.gui.screen.floor_item_picker_frame
    if frame and frame.valid then
      -- Map view has its own cursor, which starts empty (the character keeps
      -- what it was holding), so give the tool to whichever cursor is now in
      -- use.
      if not holding_floor_tool(player) and player.cursor_stack and not player.cursor_stack.valid_for_read then
        player.cursor_stack.set_stack({name = tool_for_item(state.selected), count = 1})
      end
      -- Opened again, so Escape still closes it.
      player.opened = frame
    else
      toggle_off(player)
    end
  elseif holding_floor_tool(player) then
    -- The tool does nothing without the picker, so don't leave it in hand.
    player.cursor_stack.clear()
  end
end

script.on_event(defines.events.on_player_controller_changed, handle_player_controller_changed)

script.on_event(defines.events.on_gui_click, function(event)
    local name = event.element.name
    local player = game.get_player(event.player_index)
    if not player then return end

    local player = game.players[event.player_index]
    if name == "floor_item_picker_close_button" then
      toggle_off(player)
    elseif name == "floor_picker_clear_queue_button" then
      clear_placement_queue()
    else
      local button_prefix = "floor_item_picker_button_"
      if string.find(name, button_prefix) == 1 then
        handle_gui_element_click(name, player)
      end
    end
end)

script.on_event(defines.events.on_gui_location_changed, function(event)
    local element = event.element
    if not (element and element.valid) then
      return
    end

    if element.name == "floor_item_picker_frame" then
      get_player_state(game.get_player(event.player_index)).gui_location = element.location
    end
end)

function hide_gui(player)
  local frame = player.gui.screen.floor_item_picker_frame

  if frame then 
    frame.destroy()
  end
end

-- Item name -> list of names of the recipes producing it. Hidden recipes
-- (e.g. recycling, where refined concrete recycles into concrete) don't
-- count. Prototypes can't change while the game is running, so this is
-- built once per load.
local item_recipes

function get_item_recipes()
  if not item_recipes then
    item_recipes = {}
    for recipe_name, recipe in pairs(prototypes.recipe) do
      if not recipe.hidden then
        for _, product in pairs(recipe.products) do
          if product.type == "item" then
            item_recipes[product.name] = item_recipes[product.name] or {}
            table.insert(item_recipes[product.name], recipe_name)
          end
        end
      end
    end
  end
  return item_recipes
end

-- Whether `force` has researched `item_name`: some recipe producing it is
-- enabled. Items no recipe produces are assumed obtainable some other way.
function is_item_researched(item_name, force)
  local recipes = get_item_recipes()[item_name]
  if not recipes then
    return true
  end
  for _, recipe_name in pairs(recipes) do
    local recipe = force.recipes[recipe_name]
    if recipe and recipe.enabled then
      return true
    end
  end
  return false
end

-- Whether `player` has the "Show unresearched tiles" setting on, so the
-- picker and underlays aren't limited to what their force has researched.
function show_unresearched(player)
  return player ~= nil and player.valid
    and settings.get_player_settings(player)["floor-placer-show-unresearched"].value
end

-- Tile items that can be placed, as a list of item names and a map of item
-- name -> tile name. With `player`, only those their force has researched,
-- unless they've chosen to see everything (see show_unresearched).
function get_available_tile_items(player)
  local available_tiles = prototypes.get_tile_filtered{{filter="blueprintable"}}
  local force = player and not show_unresearched(player) and player.force or nil

  local tile_list = {}
  local item_to_tile = {}
  for _, tile in pairs(available_tiles) do
    -- Hidden tiles and items (e.g. T.H.U.D.'s "Landing Preview") are internal
    -- to other mods, not something players can obtain and place.
    if tile.items_to_place_this and not tile.hidden then
      for _, placing_item in pairs(tile.items_to_place_this) do
        local name = placing_item.name
        if not item_to_tile[name] and not prototypes.item[name].hidden
            and (not force or is_item_researched(name, force)) then
          table.insert(tile_list, name)
          item_to_tile[name] = tile.name
        end
      end
    end
  end
  
  return tile_list, item_to_tile
end

-- The table of tile buttons in `player`'s picker, or nil if it isn't open.
function get_tile_selector(player)
  local frame = player.gui.screen.floor_item_picker_frame
  if not (frame and frame.valid) then return nil end
  local inner = frame.inner_frame
  local scroll = inner and inner.valid and inner.tile_scroll_pane
  local selector = scroll and scroll.valid and scroll.tile_selector
  if selector and selector.valid then
    return selector
  end
  return nil
end

function update_gui_selection(player, selected_item)
  local state = get_player_state(player)
  state.selected = selected_item
  state.selected_by_surface = state.selected_by_surface or {}
  state.selected_by_surface[player.surface.index] = selected_item

  local selector = get_tile_selector(player)
  if selector then
    for _, option_name in pairs(selector.children_names) do
      local item_name = string.sub(option_name, string.len(prefix) + 1)
      if item_name == selected_item then
        selector[option_name].style = "slot_sized_button_pressed"
      else
        selector[option_name].style = "slot_sized_button"
      end
    end
  end

  swap_floor_tool(player)
end

function handle_gui_element_click(element_name, player)
  local selected_item = string.sub(element_name, string.len(prefix) + 1)
  update_gui_selection(player, selected_item)
end

function cycle_tile(player, direction)
  local tile_list = get_available_tile_items(player)

  if #tile_list == 0 then
    return
  end

  -- Find the current selected tile index
  local current_index = nil
  for i, item_name in ipairs(tile_list) do
    if item_name == get_player_state(player).selected then
      current_index = i
      break
    end
  end

  if not current_index then
    -- If no tile is selected or it's not in the list, select the first one
    current_index = 1
  else
    -- Move to next or previous tile with wrapping
    current_index = current_index + direction
    if current_index > #tile_list then
      current_index = 1
    elseif current_index < 1 then
      current_index = #tile_list
    end
  end

  local new_selected = tile_list[current_index]
  update_gui_selection(player, new_selected)
end

-- Space Age has 13 placeable tile items, so they fit in a single row.
TILE_SELECTOR_COLUMNS = 13

-- The tile to select from `tile_list` (with `items` its item -> tile map):
-- the tile last used on this surface, else the current selection, else the
-- first tile, skipping any that are no longer available.
function choose_selection(player, tile_list, items)
  local state = get_player_state(player)
  local new_selected = tile_list[1]
  if items[state.selected] then
    new_selected = state.selected
  end
  local remembered = get_surface_selection(player)
  if items[remembered] then
    new_selected = remembered
  end
  return new_selected
end

-- Adds a button for each item in `tile_list` to the picker's `tile_selector`.
function add_tile_buttons(tile_selector, tile_list, selected)
  for _, item_name in ipairs(tile_list) do
    local style = "slot_sized_button"
    if item_name == selected then
        style = "slot_sized_button_pressed"
    end

    local button = tile_selector.add {
      type = "choose-elem-button",
      name = prefix .. item_name,
      elem_type = "item",
      item = item_name,
      style = style
    }
    button.locked = true
  end
end

function show_gui(player)
  local tile_list, items = get_available_tile_items(player)

  local state = get_player_state(player)

  if #tile_list == 0 then
    log_error("No available items to place paths")
    state.selected = nil
    return false
  end

  local new_selected = choose_selection(player, tile_list, items)
  state.selected = new_selected

  local frame = player.gui.screen.add {
      type = "frame",
      name = "floor_item_picker_frame",
      direction = "vertical",
  }
  local location = state.gui_location
  if location then
    frame.location = location
  end

  local titlebar_flow = frame.add {
      type="flow",
      direction="horizontal",
  }
  titlebar_flow.style.horizontal_spacing=6

  titlebar_flow.drag_target = frame
    titlebar_flow.add{
      type="label",
      caption={"floor-placer-gui.title"},
      ignored_by_interaction=true,
      style="frame_title"
    }
    
    local widget = titlebar_flow.add{
      type="empty-widget",
      ignored_by_interaction=true,
    }
    --widget.style.parent = "draggable_space_header"
    widget.style.height = 24
    widget.style.horizontally_stretchable = true
    widget.style.left_margin = 4
    widget.style.right_margin = 4

    -- Add clear queue button
    local clear_button = titlebar_flow.add{
        type="sprite-button",
        name="floor_picker_clear_queue_button",
        sprite="utility/trash_white",
        hovered_sprite="utility/trash",
        clicked_sprite="utility/trash",
        tooltip={"floor-placer-gui.clear-queue-tooltip"},
    }
    clear_button.style.height = 24
    clear_button.style.width = 24

    local close_button = titlebar_flow.add{
        type="sprite-button",
        name="floor_item_picker_close_button",
        sprite="utility/close",
        hovered_sprite="utility/close_black",
        clicked_sprite="utility/close_black",
        tooltip={"floor-placer-gui.close-button-tooltip"},
        --style="close_button"
    }
    close_button.style.height = 24
    close_button.style.width = 24

  local innerFrame = frame.add {
      type = "frame",
      name = "inner_frame",
      direction = "vertical",
      style="inside_shallow_frame",
  }

  -- A grid of tile buttons that scrolls vertically, so mods adding many tiles
  -- (e.g. Dectorio) don't make the window too wide to use.
  local scroll_pane = innerFrame.add {
      type = "scroll-pane",
      name = "tile_scroll_pane",
      horizontal_scroll_policy = "never",
      vertical_scroll_policy = "auto",
  }
  scroll_pane.style.maximal_height = 300
  scroll_pane.style.minimal_width = 400
  scroll_pane.style.padding = 4

  local tile_selector = scroll_pane.add {
      type = "table",
      name = "tile_selector",
      column_count = TILE_SELECTOR_COLUMNS,
  }

  add_tile_buttons(tile_selector, tile_list, new_selected)

  player.opened = frame
end

-- Updates `player`'s open picker to the tiles now available to them, e.g.
-- after research, switching the selection (and tool) if theirs is gone.
function refresh_gui(player)
  if not get_player_state(player).active then return end
  local selector = get_tile_selector(player)
  if not selector then return end
  local tile_list, items = get_available_tile_items(player)
  if #tile_list == 0 then
    toggle_off(player)
    return
  end
  selector.clear()
  local selected = choose_selection(player, tile_list, items)
  add_tile_buttons(selector, tile_list, selected)
  update_gui_selection(player, selected)
end

local function refresh_force_guis(force)
  for _, player in pairs(force.players) do
    refresh_gui(player)
  end
end

script.on_event(defines.events.on_research_finished, function(event)
  refresh_force_guis(event.research.force)
end)

script.on_event(defines.events.on_research_reversed, function(event)
  refresh_force_guis(event.research.force)
end)

script.on_event(defines.events.on_player_changed_force, function(event)
  local player = game.get_player(event.player_index)
  if player then refresh_gui(player) end
end)

script.on_event(defines.events.on_runtime_mod_setting_changed, function(event)
  if event.setting ~= "floor-placer-show-unresearched" or not event.player_index then return end
  local player = game.get_player(event.player_index)
  if player then refresh_gui(player) end
end)

-- Calculate the total number of tiles in an area
function calculate_total_tiles(area)
  local width = math.ceil(area.right_bottom.x) - math.floor(area.left_top.x)
  local height = math.ceil(area.right_bottom.y) - math.floor(area.left_top.y)
  return width * height
end

-- Convert a linear offset to (x, y) coordinates within an area
-- Processes tiles row-by-row (left-to-right, top-to-bottom)
function get_tile_coords_for_offset(area, offset)
  local left = math.floor(area.left_top.x)
  local top = math.floor(area.left_top.y)
  local width = math.ceil(area.right_bottom.x) - left
  
  local x = left + (offset % width)
  local y = top + math.floor(offset / width)
  
  return {x = x, y = y}
end

-- Returns an array of coordinate tables: { {x=x1, y=y1}, {x=x2, y=y2}, ... }
function get_tiles_to_process_this_tick(job, max_tiles)
  local total_tiles = calculate_total_tiles(job.area)
  local tiles_remaining = total_tiles - job.offset
  local tiles_to_process = math.min(max_tiles, tiles_remaining)
  
  local coords = {}
  for i = 0, tiles_to_process - 1 do
    local coord = get_tile_coords_for_offset(job.area, job.offset + i)
    table.insert(coords, coord)
  end
  
  return coords
end

function register_tick_handler()
  if not storage.tick_handler_registered then
    script.on_event(defines.events.on_tick, process_placement_queue)
    storage.tick_handler_registered = true
  end
end

function deregister_tick_handler()
  if storage.tick_handler_registered then
    script.on_event(defines.events.on_tick, nil)
    storage.tick_handler_registered = false
  end
end

function clear_placement_queue()
  storage.placement_queue = {}
  deregister_tick_handler()
end

-- A queued job runs over several ticks, and the game starts a new undo item
-- each tick, so the job's first undo item is tagged with the job's id, and
-- later ticks add to it (see current_undo_index).
local UNDO_TAG = "floor-placer-job"

-- The index of `job`'s undo item on its player's undo stack, or nil if it
-- hasn't recorded anything yet or the item is gone (e.g. undone already).
function find_job_undo_item(job)
  if not (job.player and job.id) then return nil end
  local stack = job.player.undo_redo_stack
  for index = 1, stack.get_undo_item_count() do
    if stack.get_undo_tag(index, 1, UNDO_TAG) == job.id then
      return index
    end
  end
  return nil
end

-- Tags the undo item `job` recorded into this tick, unless it's tagged
-- already. The newest undo item is the job's, as it just recorded into it.
function tag_job_undo_item(job)
  if not (job.player and job.player.valid) or job.id then return end
  storage.next_job_id = (storage.next_job_id or 0) + 1
  job.id = storage.next_job_id
  job.player.undo_redo_stack.set_undo_tag(1, 1, UNDO_TAG, job.id)
end

-- Undoing a queued job's undo item part way undoes the ghosts placed so far,
-- so the rest of the job is cancelled too.
function handle_undo_applied(event)
  local undone = {}
  for _, action in pairs(event.actions or {}) do
    local id = action.tags and action.tags[UNDO_TAG]
    if id then
      undone[id] = true
    end
  end
  if not next(undone) then return end

  local queue = storage.placement_queue or {}
  for i = #queue, 1, -1 do
    local job = queue[i]
    if job.id and undone[job.id] and job.player and job.player.valid
        and job.player.index == event.player_index then
      table.remove(queue, i)
    end
  end
  if #queue == 0 then
    deregister_tick_handler()
  end
end

script.on_event(defines.events.on_undo_applied, handle_undo_applied)

function process_placement_queue(event)
  -- Check if queue is empty
  if not storage.placement_queue or #storage.placement_queue == 0 then
    deregister_tick_handler()
    return
  end
  
  -- Get the first (oldest) job from the queue
  local job = storage.placement_queue[1]

  -- The surface or force may have gone away since the job was queued (surface
  -- deleted, forces merged). There's nowhere left to place it, so drop it.
  if not (job.surface.valid and job.force.valid) then
    table.remove(storage.placement_queue, 1)
    if #storage.placement_queue == 0 then
      deregister_tick_handler()
    end
    return
  end

  -- The player may have left the game; ghosts are still placed, just not
  -- attributed to them.
  if job.player and not job.player.valid then
    job.player = nil
  end
  
  -- Get the player's setting value
  local max_tiles_per_tick = get_max_tiles_per_tick(job.player)
  
  -- Calculate which tiles to process this tick
  local coords = get_tiles_to_process_this_tick(job, max_tiles_per_tick)
  
  -- Process each tile, recording them in the job's undo item if it has one.
  local recorded_before = recorded_undo_actions
  current_undo_index = find_job_undo_item(job)
  for _, coord in ipairs(coords) do
    process_tile_placement(coord.x, coord.y, job.tile_name, job.surface, job.force, job.player, job.underlay_options)
  end
  current_undo_index = nil
  if recorded_undo_actions > recorded_before then
    tag_job_undo_item(job)
  end
  
  -- Update the job's offset
  job.offset = job.offset + #coords
  
  -- Check if job is complete
  local total_tiles = calculate_total_tiles(job.area)
  if job.offset >= total_tiles then
    -- Job complete, remove from queue
    table.remove(storage.placement_queue, 1)
  end
  
  -- If queue is now empty, deregister handler
  if #storage.placement_queue == 0 then
    deregister_tick_handler()
  end
end

-- Names of tiles some plant needs to grow on (e.g. Gleba's soils). These are
-- for farming, so they aren't used as underlays even though they are
-- foundation tiles.
function get_plant_tiles()
  local tiles = {}
  for _, plant in pairs(prototypes.get_entity_filtered{{filter = "type", type = "plant"}}) do
    local autoplace = plant.autoplace_specification
    if autoplace and autoplace.tile_restriction then
      for _, restriction in pairs(autoplace.tile_restriction) do
        if restriction.first then
          tiles[restriction.first] = true
        end
      end
    end
  end
  return tiles
end

-- Items that place a foundation tile (landfill, ice platform, foundation,
-- ...), most specific first: an item restricted to fewer tiles is assumed to
-- be the cheap, purpose-built option (landfill before foundation). Ties
-- break by name so the choice is deterministic. Soils plants grow on are
-- left out (see get_plant_tiles).
local underlay_candidates

function get_underlay_candidates()
  if not underlay_candidates then
    underlay_candidates = {}
    local plant_tiles = get_plant_tiles()
    for item_name, item in pairs(prototypes.item) do
      local result = item.place_as_tile_result
      if result and result.result.is_foundation and not plant_tiles[result.result.name] then
        local condition = result.tile_condition
        table.insert(underlay_candidates, {
          item = item_name,
          tile = result.result.name,
          specificity = (condition and #condition > 0) and #condition or math.huge,
        })
      end
    end
    table.sort(underlay_candidates, function(a, b)
      if a.specificity ~= b.specificity then
        return a.specificity < b.specificity
      end
      return a.item < b.item
    end)
  end
  return underlay_candidates
end

function can_place_tile_ghost(surface, position, tile_name, force)
  return surface.can_place_entity {
    name = "tile-ghost",
    inner_name = tile_name,
    position = position,
    force = force,
    build_check_type = defines.build_check_type.manual_ghost,
  }
end

-- Tries each underlay `force` has researched (or every underlay, with
-- `unresearched`) at `position` until one makes `tile_name` placeable on top
-- of it, leaving that underlay's ghost in place. Returns
-- the underlay tile name, or nil (leaving nothing behind) if none works.
--
-- The engine's check counts ghosts already at the position, so placing the
-- underlay ghost first and then asking whether the floor fits on it gives
-- the authoritative answer, rather than reimplementing the rules.
function place_underlay(surface, position, tile_name, force, player, only, unresearched)
  for _, candidate in ipairs(get_underlay_candidates()) do
    if (not only or candidate.tile == only)
        and (unresearched or is_item_researched(candidate.item, force))
        and can_place_tile_ghost(surface, position, candidate.tile, force) then
      -- A trial ghost, with no player so it isn't recorded for undo; it's
      -- only recorded once kept, below.
      local trial = surface.create_entity {
        name = "tile-ghost",
        inner_name = candidate.tile,
        position = position,
        force = force,
      }
      if trial then
        local fits = can_place_tile_ghost(surface, position, tile_name, force)
        trial.destroy()
        if fits then
          surface.create_entity {
            name = "tile-ghost",
            inner_name = candidate.tile,
            position = position,
            force = force,
            player = player,
            undo_index = current_undo_index,
          }
          if player then recorded_undo_actions = recorded_undo_actions + 1 end
          return candidate.tile
        end
      end
    end
  end
  return nil
end

-- Removes the tile ghost `ghost` for `player`, recording the removal in the
-- same undo item as the drag's new ghosts, as the game does when a player
-- places a floor ghost over another. Undoing the drag then brings the old
-- ghost back, and undoing the drag that placed the old ghost still finds it
-- to remove. (Without the record, that undo found no ghost and reverted the
-- real tile underneath instead, e.g. marking Aquilo's ice platform for
-- deconstruction.)
function remove_tile_ghost(ghost, player)
  if player and player.valid then
    ghost.destroy({player = player, undo_index = current_undo_index})
    recorded_undo_actions = recorded_undo_actions + 1
  else
    ghost.destroy()
  end
end

-- Whether `existing` (a tile prototype) already counts as `placing` (the tile
-- prototype being placed): the same tile, a tile the same item places (e.g.
-- hazard concrete's "right" variant, since the item always places "left"), or
-- a frozen variant of either. Re-placing any of these would only spend an
-- item to thaw the tile (which refreezes without heating) or flip stripes.
function is_already_paved(existing, placing)
  local placing_items = {}
  for _, item in pairs(placing.items_to_place_this or {}) do
    placing_items[item.name] = true
  end
  local function matches(tile)
    if tile.name == placing.name then
      return true
    end
    for _, item in pairs(tile.items_to_place_this or {}) do
      if placing_items[item.name] then
        return true
      end
    end
    return false
  end
  return matches(existing) or (existing.thawed_variant ~= nil and matches(existing.thawed_variant))
end

-- Process placement of a single tile at coordinates (x, y)
-- Extracted from the double-loop in process_selected_area_with_this_mod
--
-- underlay_options, if given, is {cache = {}, unresearched}: also place an
-- underlay where the tile can't go directly (one the force has researched,
-- unless `unresearched`). The cache maps existing tile name -> chosen
-- underlay tile name (or false for none), since the answer depends only on
-- the tile name and the search is relatively expensive.
function process_tile_placement(x, y, tile_name, surface, force, player, underlay_options)
  local tile = surface.get_tile(x, y)

  -- From satellite view it is possible to select a tile from a chunk that
  -- hasn't been generated yet. These need to be skipped.
  if not tile.valid then
    return
  end

  local placing_tile_prototype = prototypes.tile[tile_name]
  if not placing_tile_prototype then
    log_error("No prototype for tile: " .. tile_name)
    return
  end

  -- Existing tile ghosts here that placing this tile would replace. A floor
  -- keeps any foundation ghost (e.g. landfill) beneath it, since the floor
  -- may only be placeable because of it. Collected now, before any underlay
  -- ghost is added below.
  local replaced = {}
  for _, entity in pairs(tile.get_tile_ghosts(force)) do
    if entity.ghost_type == "tile" then
      if entity.ghost_name == tile_name then
        -- Already planned, nothing to do.
        return
      end
      if placing_tile_prototype.is_foundation or not prototypes.tile[entity.ghost_name].is_foundation then
        table.insert(replaced, entity)
      end
    end
  end

  -- If the tile is already what we're trying to place, nothing to place, but
  -- other plans for it are cancelled.
  if is_already_paved(tile.prototype, placing_tile_prototype) then
    for _, entity in pairs(replaced) do
      remove_tile_ghost(entity, player)
    end
    return
  end

  -- Ask the engine whether a player could place this ghost here. This honours
  -- every placement rule (item tile conditions, collision layers, Aquilo's
  -- meltable ice, space platforms, ...) including any foundation ghost
  -- already at this position.
  local can_place = can_place_tile_ghost(surface, {x, y}, tile_name, force)

  if not can_place and underlay_options then
    local cache = underlay_options.cache
    local cached = cache[tile.name]
    if cached ~= false then
      local underlay = place_underlay(surface, {x, y}, tile_name, force, player, cached,
        underlay_options.unresearched)
      if cached == nil then
        cache[tile.name] = underlay or false
      end
      can_place = underlay ~= nil
    end
  end

  if can_place then
    -- Only now that the new ghost is going in: existing ghosts are kept if
    -- the new tile can't be placed.
    for _, entity in pairs(replaced) do
      remove_tile_ghost(entity, player)
    end
    surface.create_entity {
      name = "tile-ghost",
      inner_name = tile_name,
      position = {x, y},
      force = force,
      player = player,
      undo_index = current_undo_index,
    }
    if player then recorded_undo_actions = recorded_undo_actions + 1 end
  end
end

function process_selected_area_with_this_mod(event, selected, underlay)
  local player = game.get_player(event.player_index)
  if not player then return end

  local area = event.area

  local _, item_to_tile = get_available_tile_items()
  local tile_name = item_to_tile[selected]
  if not tile_name then
    log_error("No tile available for item " .. tostring(selected))
    return
  end

  pave_area{
    surface = event.surface,
    force = player.force,
    player = player,
    area = area,
    tile_name = tile_name,
    underlay = underlay,
  }
end

-- Entry point for placing tile ghosts over an area, independent of the
-- selection tool so it can be driven directly (e.g. by tests).
--
-- args: {surface, force, player, area, tile_name, underlay}
-- underlay: also place an underlay (landfill, ...) where needed.
-- Small areas are processed immediately; larger ones are queued and processed
-- over subsequent ticks, limited by the player's max tiles per tick setting.
function pave_area(args)
  local area = args.area
  local total_tiles = calculate_total_tiles(area)
  local max_tiles_per_tick = get_max_tiles_per_tick(args.player)
  -- unresearched: also use underlays the force hasn't researched.
  local underlay_options = args.underlay
    and {cache = {}, unresearched = show_unresearched(args.player)} or nil

  if total_tiles <= max_tiles_per_tick then
    -- Fast path: Process immediately for small areas
    for x=math.floor(area.left_top.x),math.ceil(area.right_bottom.x)-1 do
      for y=math.floor(area.left_top.y),math.ceil(area.right_bottom.y)-1 do
        process_tile_placement(x, y, args.tile_name, args.surface, args.force, args.player, underlay_options)
      end
    end
  else
    -- Queue path: Create job and enqueue for rate-limited processing
    local job = {
      area = area,
      tile_name = args.tile_name,
      surface = args.surface,
      force = args.force,
      player = args.player,
      underlay_options = underlay_options,
      offset = 0
    }

    table.insert(storage.placement_queue, job)
    register_tick_handler()
  end
end

-- Optional (the floor-placer-auto-build per-player setting, off by default):
-- tile ghosts within a player's build distance are built from their
-- inventory as they walk past, as if they placed each one by hand. Useful
-- before construction robots.

-- Puts the items in `overflow` into `inventory`, dropping whatever doesn't
-- fit on the ground at `character`, as the game does when mining by hand.
local function give_or_drop(overflow, inventory, character)
  for _, item in pairs(overflow.get_contents()) do
    local inserted = inventory.insert(item)
    if inserted < item.count then
      character.surface.spill_item_stack{
        position = character.position,
        stack = {name = item.name, count = item.count - inserted, quality = item.quality},
        enable_looted = true,
        force = character.force,
        allow_belts = false,
      }
    end
  end
  overflow.clear()
end

-- Builds `ghost` from `inventory` if it has an item that places it, returning
-- whether it did. Whatever the new tile replaces (e.g. stone path under
-- concrete) goes back into `inventory`, or on the ground if it's full.
local function build_tile_ghost(ghost, inventory, character)
  for _, item in pairs(ghost.ghost_prototype.items_to_place_this or {}) do
    -- Tiles have no quality, so only normal quality items place them.
    local stack = {name = item.name, count = item.count, quality = "normal"}
    if inventory.get_item_count(stack) >= item.count then
      local removed = inventory.remove(stack)
      if removed == item.count then
        local overflow = game.create_inventory(8)
        local built = ghost.revive({overflow = overflow, raise_revive = true})
        give_or_drop(overflow, inventory, character)
        overflow.destroy()
        if built then
          return true
        end
      end
      if removed > 0 then
        inventory.insert({name = item.name, count = removed, quality = "normal"})
      end
      return false
    end
  end
  return false
end

-- Whether a foundation ghost (e.g. landfill) is waiting to be built under
-- the floor ghost `ghost`, which can't go in until it is.
local function waiting_on_foundation(ghost)
  local tile = ghost.surface.get_tile(ghost.position.x, ghost.position.y)
  for _, other in pairs(tile.get_tile_ghosts(ghost.force)) do
    if other ~= ghost and other.ghost_prototype.is_foundation then
      return true
    end
  end
  return false
end

function auto_build_floors(player)
  if not (player and player.valid and player.character) then return end
  if not settings.get_player_settings(player)["floor-placer-auto-build"].value then return end
  -- The character, not the player: in remote view the player's surface and
  -- position are the camera's.
  local character = player.character
  local inventory = character.get_inventory(defines.inventory.character_main)
  if not inventory then return end

  local ghosts = character.surface.find_entities_filtered{
    type = "tile-ghost",
    force = character.force,
    position = character.position,
    radius = character.build_distance,
  }
  if #ghosts == 0 then return end

  -- Foundations first, so floors planned on top of them can go in too.
  local foundations, floors = {}, {}
  for _, ghost in pairs(ghosts) do
    if ghost.ghost_prototype.is_foundation then
      table.insert(foundations, ghost)
    else
      table.insert(floors, ghost)
    end
  end
  for _, ghost in ipairs(foundations) do
    build_tile_ghost(ghost, inventory, character)
  end
  for _, ghost in ipairs(floors) do
    if ghost.valid and not waiting_on_foundation(ghost) then
      build_tile_ghost(ghost, inventory, character)
    end
  end
end

script.on_event(defines.events.on_player_changed_position, function(event)
  auto_build_floors(game.get_player(event.player_index))
end)

if script.active_mods["factorio-test"] then
  require("tests/dev")
  require("__factorio-test__/init")({
    "tests/placement",
    "tests/queue",
    "tests/gui",
    "tests/tools",
    "tests/auto_build",
    "tests/space_age",
    "tests/dev_test",
    "tests/undo",
  }, { load_luassert = true })
end
