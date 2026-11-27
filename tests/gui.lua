-- Regression suite for the shortcut, GUI and tile cycling.
local h = require("tests.helpers")

local function toggle()
  handle_on_lua_shortcut({ prototype_name = "floor-shortcut", player_index = h.player().index })
end

local function frame()
  return h.player().gui.screen.floor_item_picker_frame
end

local function holding_tool()
  local stack = h.player().cursor_stack
  return stack ~= nil and stack.valid_for_read and stack.name == "floor-selection-tool"
end

describe("shortcut", function()
  before_each(function()
    h.reset_mod_state()
    h.player().clear_cursor()
  end)
  after_each(h.reset_mod_state)

  test("toggling on opens the picker and gives the selection tool", function()
    toggle()

    assert.is_true(storage.active)
    assert.is_not_nil(frame())
    assert.is_true(holding_tool())
  end)

  test("toggling off closes the picker and removes the tool", function()
    toggle()
    toggle()

    assert.is_false(storage.active)
    assert.is_nil(frame())
    assert.is_false(holding_tool())
  end)

  test("putting the tool away closes the picker", function()
    toggle()

    h.player().clear_cursor()

    -- on_player_cursor_stack_changed is raised by the engine.
    after_ticks(1, function()
      assert.is_false(storage.active)
      assert.is_nil(frame())
    end)
  end)

  test("picker shows a button for every tile item", function()
    toggle()

    local tile_list = get_available_tile_items()
    assert.are_equal(#tile_list, #frame().inner_frame.tile_selector.children)
  end)

  test("remembers the selected item between toggles", function()
    toggle()
    update_gui_selection(h.player(), "landfill")
    toggle()

    toggle()

    assert.are_equal("landfill", storage.selected)
    local button = frame().inner_frame.tile_selector["floor_item_picker_button_landfill"]
    assert.are_equal("slot_sized_button_pressed", button.style.name)
  end)
end)

describe("cycling tiles", function()
  before_each(function()
    h.reset_mod_state()
    h.player().clear_cursor()
  end)
  after_each(h.reset_mod_state)

  test("next and previous move through the list and wrap", function()
    toggle()
    local tile_list = get_available_tile_items()
    update_gui_selection(h.player(), tile_list[1])

    cycle_tile(h.player(), 1)
    assert.are_equal(tile_list[2], storage.selected)

    cycle_tile(h.player(), -1)
    cycle_tile(h.player(), -1)
    assert.are_equal(tile_list[#tile_list], storage.selected)

    cycle_tile(h.player(), 1)
    assert.are_equal(tile_list[1], storage.selected)
  end)

  test("cycling updates which button is highlighted", function()
    toggle()
    local tile_list = get_available_tile_items()
    update_gui_selection(h.player(), tile_list[1])

    cycle_tile(h.player(), 1)

    local selector = frame().inner_frame.tile_selector
    assert.are_equal("slot_sized_button",
      selector["floor_item_picker_button_" .. tile_list[1]].style.name)
    assert.are_equal("slot_sized_button_pressed",
      selector["floor_item_picker_button_" .. tile_list[2]].style.name)
  end)
end)
