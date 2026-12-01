-- Each floor item has its own selection tool whose tile filters make the game
-- highlight only the tiles a drag will pave (see data-final-fixes.lua).
local h = require("tests.helpers")

local function toggle()
  handle_on_lua_shortcut({ prototype_name = "floor-shortcut", player_index = h.player().index })
end

local function held()
  local stack = h.player().cursor_stack
  return stack.valid_for_read and stack.name or nil
end

local function state()
  return get_player_state(h.player())
end

describe("floor tools", function()
  before_each(function()
    h.reset_mod_state()
    h.player().clear_cursor()
    -- So the picker has every tile, whatever the test game has researched.
    h.set_player_setting("floor-placer-show-unresearched", true)
  end)
  after_each(h.reset_mod_state)

  test("every tile item in the picker has its own tool", function()
    for _, item_name in ipairs(get_available_tile_items()) do
      assert.are_equal("floor-selection-tool-" .. item_name, tool_for_item(item_name))
    end
  end)

  test("an item with no tool of its own uses the plain tool", function()
    assert.are_equal("floor-selection-tool", tool_for_item("no-such-item"))
    assert.are_equal("floor-selection-tool", tool_for_item(nil))
  end)

  test("opening the picker gives the selected floor's tool", function()
    state().selected = "concrete"
    state().selected_by_surface = nil

    toggle()

    assert.are_equal("floor-selection-tool-concrete", held())
  end)

  test("selecting a floor swaps the tool", function()
    toggle()

    update_gui_selection(h.player(), "landfill")

    assert.are_equal("floor-selection-tool-landfill", held())
    assert.is_true(state().active)
  end)

  test("cycling swaps the tool", function()
    toggle()
    local tile_list = get_available_tile_items()
    update_gui_selection(h.player(), tile_list[1])

    cycle_tile(h.player(), 1)

    assert.are_equal("floor-selection-tool-" .. tile_list[2], held())
  end)

  test("swapping the tool keeps the picker open", function()
    toggle()

    update_gui_selection(h.player(), "landfill")

    after_ticks(1, function()
      assert.is_true(state().active)
      assert.is_not_nil(h.player().gui.screen.floor_item_picker_frame)
    end)
  end)

  test("selecting a floor doesn't replace something else in the cursor", function()
    toggle()
    toggle()
    h.player().cursor_stack.set_stack({ name = "iron-plate", count = 1 })

    update_gui_selection(h.player(), "landfill")

    assert.are_equal("iron-plate", held())
    h.player().clear_cursor()
  end)

  test("toggling off removes a floor's tool", function()
    toggle()
    update_gui_selection(h.player(), "landfill")

    toggle()

    assert.is_nil(held())
  end)

  test.each({
    { tool = "floor-selection-tool-concrete" },
    -- Still held by players who had the picker open before updating.
    { tool = "floor-selection-tool" },
  })("dragging with $tool paves the selected floor", function(c)
    local surface = h.create_surface("grass-1")
    toggle()
    update_gui_selection(h.player(), "concrete")

    handle_selected_area({
      item = c.tool,
      player_index = h.player().index,
      surface = surface,
      area = h.area(0, 0, 2, 1),
    }, false)

    assert.are_equal(2, h.ghost_count(surface, h.area(0, 0, 2, 1)))
  end)
end)

-- The highlight should match what a drag actually paves. Every tile is tried
-- under every floor, comparing the tool's filter with the engine's answer.
describe("floor tool highlights", function()
  local surface

  before_each(function()
    h.reset_mod_state()
    -- The filters are fixed when the game loads, so they can't know what a
    -- force has researched: shift-drag highlights tiles needing any underlay.
    h.research_underlays()
    surface = h.create_surface("grass-1")
  end)

  local function highlighted(tool, mode, tile_name)
    local listed = false
    for _, tile in pairs(prototypes.item[tool].get_tile_filters(mode) or {}) do
      if tile.name == tile_name then
        listed = true
      end
    end
    if prototypes.item[tool].get_tile_filter_mode(mode) == "blacklist" then
      return not listed
    end
    return listed
  end

  -- Tiles a drag could meet: everything but tiles internal to the game.
  local function terrain_tiles()
    local names = {}
    for name, tile in pairs(prototypes.tile) do
      if not tile.hidden and name ~= "out-of-map" then
        names[#names + 1] = name
      end
    end
    table.sort(names)
    return names
  end

  local function clear_hidden(position)
    surface.set_hidden_tile(position, nil)
    surface.set_double_hidden_tile(position, nil)
  end

  -- A natural tile `tile_name` could have been placed on, if it's a placed
  -- tile (or a frozen one). The engine checks the tile hidden underneath, so
  -- tests need a realistic one: concrete on ground, landfill on water, ...
  local bases = {}
  local function base_for(tile_name)
    if bases[tile_name] ~= nil then return bases[tile_name] end
    local tile = prototypes.tile[tile_name]
    local base = false
    if tile.thawed_variant then
      base = base_for(tile.thawed_variant.name)
    elseif tile.items_to_place_this and #tile.items_to_place_this > 0 then
      for _, name in ipairs(terrain_tiles()) do
        local candidate = prototypes.tile[name]
        local natural = not candidate.thawed_variant
          and not (candidate.items_to_place_this and #candidate.items_to_place_this > 0)
        if natural then
          h.set_tiles(surface, name, h.area(5, 5, 6, 6))
          clear_hidden({ 5, 5 })
          if can_place_tile_ghost(surface, { 5, 5 }, tile_name, h.player().force) then
            base = name
            break
          end
        end
      end
    end
    bases[tile_name] = base
    return base
  end

  -- Sets the tile at the origin to `tile_name`, on top of a realistic base.
  local function lay(tile_name)
    local base = base_for(tile_name)
    if base then
      h.set_tiles(surface, base, h.area(0, 0, 1, 1))
    end
    clear_hidden({ 0, 0 })
    h.set_tiles(surface, tile_name, h.area(0, 0, 1, 1))
    if not base then
      clear_hidden({ 0, 0 })
    end
  end

  local function mismatches(item_name, underlay)
    local _, item_to_tile = get_available_tile_items()
    local floor = item_to_tile[item_name]
    local tool = tool_for_item(item_name)
    local mode = underlay and defines.selection_mode.alt_select or defines.selection_mode.select
    local wrong = {}
    for _, tile_name in ipairs(terrain_tiles()) do
      lay(tile_name)
      h.pave(surface, h.area(0, 0, 1, 1), floor, { underlay = underlay })
      local paved = false
      for _, ghost in ipairs(h.ghosts(surface, h.area(0, 0, 1, 1))) do
        if ghost.name == floor then
          paved = true
        end
      end
      for _, ghost in pairs(surface.find_entities_filtered({ type = "tile-ghost" })) do
        ghost.destroy()
      end
      -- Whether one foundation can replace another depends on the tile
      -- hidden underneath (landfill can replace foundation over water, but
      -- not over lava), which a filter can't tell apart, so those are
      -- highlighted whenever they might be paved.
      local maybe = prototypes.tile[floor].is_foundation and prototypes.tile[tile_name].is_foundation
      local shown = highlighted(tool, mode, tile_name)
      if paved ~= shown and not (maybe and shown) then
        wrong[#wrong + 1] = tile_name .. (paved and " (paved, not highlighted)" or " (highlighted, not paved)")
      end
    end
    return wrong
  end

  local items = {}
  for _, item_name in ipairs(get_available_tile_items()) do
    items[#items + 1] = { item = item_name }
  end

  test.each(items)("dragging $item highlights exactly the tiles it paves", function(c)
    assert.are_same({}, mismatches(c.item, false))
  end)

  test.each(items)("shift-dragging $item highlights exactly the tiles it paves", function(c)
    assert.are_same({}, mismatches(c.item, true))
  end)
end)
