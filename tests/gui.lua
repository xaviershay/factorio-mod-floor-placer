-- Regression suite for the shortcut, GUI and tile cycling.
local h = require("tests.helpers")

local function toggle()
  handle_on_lua_shortcut({ prototype_name = "floor-shortcut", player_index = h.player().index })
end

local function state()
  return get_player_state(h.player())
end

local function frame()
  return h.player().gui.screen.floor_item_picker_frame
end

local function held_tool_name()
  local stack = h.player().cursor_stack
  return stack.valid_for_read and stack.name or nil
end

-- The picker is limited to researched tiles (see "research" below). Tests of
-- how it works show every tile, so they don't depend on what the test game
-- has researched.
local function show_all_tiles()
  h.set_player_setting("floor-placer-show-unresearched", true)
end

local function holding_tool()
  local stack = h.player().cursor_stack
  return stack ~= nil and stack.valid_for_read and is_floor_tool(stack.name)
end

describe("shortcut", function()
  before_each(function()
    h.reset_mod_state()
    show_all_tiles()
    h.player().clear_cursor()
  end)
  after_each(h.reset_mod_state)

  test("toggling on opens the picker and gives the selection tool", function()
    toggle()

    assert.is_true(state().active)
    assert.is_not_nil(frame())
    assert.is_true(holding_tool())
  end)

  test("toggling off closes the picker and removes the tool", function()
    toggle()
    toggle()

    assert.is_false(state().active)
    assert.is_nil(frame())
    assert.is_false(holding_tool())
  end)

  test("putting the tool away closes the picker", function()
    toggle()

    h.player().clear_cursor()

    -- on_player_cursor_stack_changed is raised by the engine.
    after_ticks(1, function()
      assert.is_false(state().active)
      assert.is_nil(frame())
    end)
  end)

  test("picker shows a button for every tile item", function()
    toggle()

    local tile_list = get_available_tile_items(h.player())
    assert.are_equal(#tile_list, #get_tile_selector(h.player()).children)
  end)

  -- Issue #1: with many tiles (e.g. Dectorio) a single row was too wide.
  test("lays tile buttons out in a scrolling grid", function()
    toggle()

    local selector = get_tile_selector(h.player())
    assert.are_equal("table", selector.type)
    assert.are_equal(TILE_SELECTOR_COLUMNS, selector.column_count)
    local scroll = selector.parent
    assert.are_equal("scroll-pane", scroll.type)
    assert.are_equal("never", scroll.horizontal_scroll_policy)
  end)

  test("fits Space Age's tile items in a single row", function()
    toggle()

    assert.is_true(#get_tile_selector(h.player()).children <= TILE_SELECTOR_COLUMNS)
  end)

  test("is the player's opened GUI once built", function()
    toggle()

    assert.are_equal(frame(), h.player().opened)
  end)

  test("remembers the selected item between toggles", function()
    toggle()
    update_gui_selection(h.player(), "landfill")
    toggle()

    toggle()

    assert.are_equal("landfill", state().selected)
    local button = get_tile_selector(h.player())["floor_item_picker_button_landfill"]
    assert.are_equal("slot_sized_button_pressed", button.style.name)
  end)
end)

describe("cycling tiles", function()
  before_each(function()
    h.reset_mod_state()
    show_all_tiles()
    h.player().clear_cursor()
  end)
  after_each(h.reset_mod_state)

  test("next and previous move through the list and wrap", function()
    toggle()
    local tile_list = get_available_tile_items(h.player())
    update_gui_selection(h.player(), tile_list[1])

    cycle_tile(h.player(), 1)
    assert.are_equal(tile_list[2], state().selected)

    cycle_tile(h.player(), -1)
    cycle_tile(h.player(), -1)
    assert.are_equal(tile_list[#tile_list], state().selected)

    cycle_tile(h.player(), 1)
    assert.are_equal(tile_list[1], state().selected)
  end)

  test("cycling updates which button is highlighted", function()
    toggle()
    local tile_list = get_available_tile_items(h.player())
    update_gui_selection(h.player(), tile_list[1])

    cycle_tile(h.player(), 1)

    local selector = get_tile_selector(h.player())
    assert.are_equal("slot_sized_button",
      selector["floor_item_picker_button_" .. tile_list[1]].style.name)
    assert.are_equal("slot_sized_button_pressed",
      selector["floor_item_picker_button_" .. tile_list[2]].style.name)
  end)
end)

-- A script can't add a second player to the game, so these check that state
-- is stored per player, standing in for another player with an unused index.
describe("per-player state", function()
  local OTHER = 999

  before_each(function()
    h.reset_mod_state()
    show_all_tiles()
    h.player().clear_cursor()
  end)
  after_each(function()
    h.reset_mod_state()
    storage.players[OTHER] = nil
  end)

  test("toggling only affects the player who toggled", function()
    storage.players[OTHER] = { active = true, selected = "landfill" }

    toggle()

    assert.is_true(state().active)
    assert.is_not_nil(frame())
    assert.are_same({ active = true, selected = "landfill" }, storage.players[OTHER])
  end)

  test("another player having the tool open doesn't stop this player opening it", function()
    storage.players[OTHER] = { active = true }

    toggle()

    assert.is_not_nil(frame())
    assert.is_true(holding_tool())
  end)

  test("selecting a tile only affects the player who selected it", function()
    storage.players[OTHER] = { active = true, selected = "landfill" }
    toggle()

    update_gui_selection(h.player(), "concrete")
    cycle_tile(h.player(), 1)

    assert.are_equal("landfill", storage.players[OTHER].selected)
  end)

  test("no shared state is kept at the top level of storage", function()
    toggle()
    update_gui_selection(h.player(), "concrete")

    assert.is_nil(storage.active)
    assert.is_nil(storage.selected)
    assert.is_nil(storage.gui_location)
  end)
end)

describe("migrating shared state from older versions", function()
  local saved

  before_each(function()
    h.reset_mod_state()
    show_all_tiles()
    h.player().clear_cursor()
    saved = storage.players
  end)
  after_each(function()
    storage.players = saved
    storage.active, storage.selected, storage.gui_location = nil, nil, nil
  end)

  test("gives every player the old selection and window position", function()
    storage.players = nil
    storage.active = true
    storage.selected = "landfill"
    storage.gui_location = { x = 10, y = 20 }

    migrate_player_state()

    local migrated = storage.players[h.player().index]
    assert.are_equal("landfill", migrated.selected)
    assert.are_same({ x = 10, y = 20 }, migrated.gui_location)
    -- The picker isn't open for this player, so it isn't active.
    assert.is_false(migrated.active)
    assert.is_nil(storage.active)
    assert.is_nil(storage.selected)
    assert.is_nil(storage.gui_location)
  end)

  test("keeps the picker active for a player who has it open", function()
    toggle()
    storage.players = nil
    storage.active = true

    migrate_player_state()

    assert.is_true(storage.players[h.player().index].active)
  end)
end)

-- Issue #4: the selected tile is remembered per surface.
describe("selection per surface", function()
  local surfaces

  before_each(function()
    h.reset_mod_state()
    show_all_tiles()
    h.player().clear_cursor()
    local player = h.player()
    local home, position = player.surface, player.position
    surfaces = {
      a = h.create_surface("grass-1", nil, { keep = true }),
      b = h.create_surface("grass-1", nil, { keep = true }),
    }
    -- The character must leave a surface before it's deleted, or it's
    -- destroyed along with it, so this does both in one go.
    after_test(function()
      player.teleport(position, home)
      for _, surface in pairs(surfaces) do
        game.delete_surface(surface)
      end
    end)
  end)
  after_each(h.reset_mod_state)

  local function go_to(surface)
    h.player().teleport({ 0, 0 }, surface)
  end

  test("reopening the picker selects the tile last used on this surface", function()
    go_to(surfaces.a)
    toggle()
    update_gui_selection(h.player(), "landfill")
    toggle()
    go_to(surfaces.b)
    toggle()
    update_gui_selection(h.player(), "concrete")
    toggle()

    go_to(surfaces.a)
    toggle()

    assert.are_equal("landfill", state().selected)
    assert.are_equal("slot_sized_button_pressed",
      get_tile_selector(h.player())["floor_item_picker_button_landfill"].style.name)
  end)

  test("changing surface with the picker open selects that surface's tile", function()
    go_to(surfaces.a)
    toggle()
    update_gui_selection(h.player(), "landfill")
    go_to(surfaces.b)
    update_gui_selection(h.player(), "concrete")

    go_to(surfaces.a)

    after_ticks(1, function()
      assert.are_equal("landfill", state().selected)
      assert.are_equal("slot_sized_button_pressed",
        get_tile_selector(h.player())["floor_item_picker_button_landfill"].style.name)
    end)
  end)

  test("a surface with nothing remembered keeps the current selection", function()
    go_to(surfaces.a)
    toggle()
    update_gui_selection(h.player(), "landfill")

    go_to(surfaces.b)

    after_ticks(1, function()
      assert.are_equal("landfill", state().selected)
    end)
  end)
end)

describe("selection per surface, in remote view", function()
  local surface

  before_each(function()
    h.reset_mod_state()
    show_all_tiles()
    h.player().clear_cursor()
    surface = h.create_surface("grass-1", nil, { keep = true })
    after_test(function()
      local player = h.player()
      if player.controller_type == defines.controllers.remote then
        player.exit_remote_view()
      end
      game.delete_surface(surface)
    end)
  end)
  after_each(h.reset_mod_state)

  -- Entering remote view from a script clears the cursor, which closes the
  -- picker, so this reopens it rather than keeping it open across the switch.
  test("opening the picker in remote view selects the viewed surface's tile", function()
    local player = h.player()
    player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 0, 0 } })
    toggle()
    update_gui_selection(player, "landfill")
    toggle()
    player.exit_remote_view()
    toggle()
    update_gui_selection(player, "concrete")
    toggle()

    player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 0, 0 } })
    toggle()

    assert.are_equal("landfill", state().selected)
  end)
end)

describe("opening with no current selection", function()
  before_each(function()
    h.reset_mod_state()
    show_all_tiles()
    h.player().clear_cursor()
  end)
  after_each(h.reset_mod_state)

  test("selects the tile remembered for this surface", function()
    state().selected = nil
    state().selected_by_surface = { [h.player().surface.index] = "landfill" }

    toggle()

    assert.are_equal("landfill", state().selected)
  end)
end)

describe("opening with a remembered tile that no longer exists", function()
  before_each(function()
    h.reset_mod_state()
    show_all_tiles()
    h.player().clear_cursor()
  end)
  after_each(h.reset_mod_state)

  test("selects the first tile instead", function()
    state().selected = "no-such-item"
    state().selected_by_surface = nil

    toggle()

    assert.is_not_nil(frame())
    assert.are_equal(get_available_tile_items(h.player())[1], state().selected)
  end)
end)

describe("dragging with no tile selected", function()
  before_each(function()
    h.reset_mod_state()
    show_all_tiles()
    h.player().clear_cursor()
  end)
  after_each(h.reset_mod_state)

  test("does nothing, without an error", function()
    local surface = h.create_surface("grass-1")
    state().active = true
    state().selected = nil

    handle_selected_area({
      item = "floor-selection-tool",
      player_index = h.player().index,
      surface = surface,
      area = h.area(0, 0, 2, 2),
    }, false)

    assert.are_same({}, h.ghosts(surface, h.area(0, 0, 2, 2)))
  end)
end)

describe("opening with no placeable tiles", function()
  before_each(function()
    h.reset_mod_state()
    show_all_tiles()
    h.player().clear_cursor()
    -- e.g. every tile item hidden by other mods.
    local original = get_available_tile_items
    get_available_tile_items = function() return {}, {} end
    after_test(function() get_available_tile_items = original end)
  end)
  after_each(h.reset_mod_state)

  test("leaves the picker closed and gives no tool", function()
    toggle()

    assert.is_false(state().active)
    assert.is_nil(frame())
    assert.is_false(holding_tool())
  end)
end)

-- Switching to map (remote) view closes the player's opened GUI, which is
-- also what Escape does. The game raises on_gui_closed before
-- on_player_controller_changed, with the new controller already in place.
-- Map view also has its own cursor, which starts empty; the character keeps
-- what it was holding.
describe("switching to map view", function()
  before_each(function()
    h.reset_mod_state()
    show_all_tiles()
    h.player().clear_cursor()
    after_test(function()
      if h.player().controller_type == defines.controllers.remote then
        h.player().exit_remote_view()
      end
    end)
  end)
  after_each(h.reset_mod_state)

  local function close_picker()
    handle_gui_closed({ player_index = h.player().index, element = frame() })
  end

  local function enter_map_view()
    local player = h.player()
    player.set_controller({ type = defines.controllers.remote, surface = player.surface, position = player.position })
  end

  test("keeps the picker open, with the tool in map view's cursor", function()
    toggle()

    enter_map_view()

    after_ticks(1, function()
      assert.are_equal(defines.controllers.remote, h.player().controller_type)
      assert.is_true(state().active)
      assert.is_not_nil(frame())
      assert.is_true(holding_tool())
      assert.are_equal(frame(), h.player().opened)
    end)
  end)

  test("keeps the picker open, with the tool in hand, back from map view", function()
    toggle()
    enter_map_view()

    after_ticks(1, function()
      h.player().exit_remote_view()
    end)
    after_ticks(2, function()
      assert.are_equal(defines.controllers.character, h.player().controller_type)
      assert.is_true(state().active)
      assert.is_not_nil(frame())
      assert.is_true(holding_tool())
      assert.are_equal(frame(), h.player().opened)
    end)
  end)

  test("still closes the picker on Escape in map view", function()
    toggle()
    enter_map_view()

    after_ticks(1, function()
      close_picker()

      assert.is_false(state().active)
      assert.is_nil(frame())
      assert.is_false(holding_tool())
    end)
  end)

  test("still closes the picker on Escape", function()
    toggle()

    close_picker()

    assert.is_false(state().active)
    assert.is_nil(frame())
    assert.is_false(holding_tool())
  end)

  -- In case the picker closes anyway and the tool stays in the cursor.
  test("removes the tool if it's still held with the picker closed", function()
    toggle()
    get_player_state(h.player()).active = false
    hide_gui(h.player())

    handle_player_controller_changed({ player_index = h.player().index })

    assert.is_false(holding_tool())
  end)

  test("dragging with the tool while the picker is closed removes the tool", function()
    local surface = h.create_surface("grass-1")
    toggle()
    get_player_state(h.player()).active = false
    hide_gui(h.player())

    handle_selected_area({
      item = held_tool_name(),
      player_index = h.player().index,
      surface = surface,
      area = h.area(0, 0, 1, 1),
    }, false)

    assert.is_false(holding_tool())
    assert.are_same({}, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)
end)

describe("research", function()
  local SETTING = "floor-placer-show-unresearched"

  local function has_button(item)
    return get_tile_selector(h.player())["floor_item_picker_button_" .. item] ~= nil
  end

  -- Sets whether the test player's force has researched `name`, restoring it
  -- after the test. Raises on_research_finished or on_research_reversed.
  local function set_researched(name, researched)
    local technology = h.player().force.technologies[name]
    local original = technology.researched
    technology.researched = researched
    after_test(function() technology.researched = original end)
  end

  before_each(function()
    h.reset_mod_state()
    h.player().clear_cursor()
    h.set_player_setting(SETTING, false)
  end)
  after_each(h.reset_mod_state)

  test("is off by default", function()
    assert.is_false(prototypes.mod_setting[SETTING].default_value)
  end)

  test("the picker only shows researched tiles", function()
    h.set_recipes({ ["stone-brick"] = true, ["concrete"] = false })

    toggle()

    assert.is_true(has_button("stone-brick"))
    assert.is_false(has_button("concrete"))
  end)

  test("a recycling recipe doesn't count as research", function()
    -- Refined concrete recycles into concrete.
    h.set_recipes({ ["concrete"] = false, ["refined-concrete-recycling"] = true })

    assert.is_false(is_item_researched("concrete", h.player().force))
  end)

  test("the picker shows every tile with \"Show unresearched tiles\" on", function()
    h.set_recipes({ ["concrete"] = false })
    h.set_player_setting(SETTING, true)

    toggle()

    assert.is_true(has_button("concrete"))
  end)

  test("turning \"Show unresearched tiles\" on updates the open picker", function()
    h.set_recipes({ ["concrete"] = false })
    toggle()

    h.set_player_setting(SETTING, true)

    assert.is_true(has_button("concrete"))
  end)

  test("finishing research adds its tiles to the open picker", function()
    set_researched("concrete", false)
    toggle()
    assert.is_false(has_button("concrete"))

    h.player().force.technologies["concrete"].researched = true

    assert.is_true(has_button("concrete"))
  end)

  test("losing research switches away from a tile that's no longer available", function()
    set_researched("concrete", true)
    toggle()
    update_gui_selection(h.player(), "concrete")

    h.player().force.technologies["concrete"].researched = false

    assert.is_false(has_button("concrete"))
    assert.are_not_equal("concrete", state().selected)
    assert.are_equal(tool_for_item(state().selected), held_tool_name())
  end)
end)
