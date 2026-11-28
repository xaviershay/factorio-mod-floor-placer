-- One selection tool per floor item, each listing the tiles that item can go
-- on, so that while dragging the game highlights only the tiles that will
-- actually be paved. The tool in the player's cursor is swapped to match the
-- selected floor (see tool_for_item in control.lua).
--
-- The game has no event while a drag is in progress, and a selection tool's
-- tile filters are fixed at load, so this is the only way to get an accurate
-- highlight. The approach comes from Select and Pave
-- (https://mods.factorio.com/mod/select-and-pave, MIT).
--
-- Runs in data-final-fixes so every mod's items and tiles exist.
--
-- The filters only affect what is highlighted. What actually gets paved is
-- still decided by the engine's own placement check (can_place_tile_ghost in
-- control.lua), so these rules only need to be a close approximation. They
-- can't know about entities, existing ghosts, or position-specific rules such
-- as space platform thruster zones.

local TOOL_PREFIX = "floor-selection-tool-"

local function set_of(list)
  local set = {}
  for _, value in pairs(list or {}) do
    set[value] = true
  end
  return set
end

local function tile_layers(tile)
  return (tile.collision_mask and tile.collision_mask.layers) or {}
end

-- Whether the rule `place_as_tile` allows its tile on `tile` (a data.raw
-- tile), mirroring the engine for a single tile. (The engine checks a square
-- of condition_size tiles, which is 1 for every vanilla item.)
local function allows(place_as_tile, tile)
  -- e.g. space platform foundation: nothing goes on top of it.
  if tile.allows_being_covered == false then
    return false
  end
  if place_as_tile.tile_condition and #place_as_tile.tile_condition > 0 then
    if not set_of(place_as_tile.tile_condition)[tile.name] then
      return false
    end
  end
  local condition = place_as_tile.condition and place_as_tile.condition.layers
  if not condition then
    return true
  end
  local layers = tile_layers(tile)
  local intersects = false
  for layer in pairs(condition) do
    if layers[layer] then
      intersects = true
      break
    end
  end
  -- `condition` lists layers the tile is blocked by (concrete: water);
  -- `invert` makes it the layers the tile requires (landfill: water).
  if place_as_tile.invert then
    return intersects
  end
  return not intersects
end

-- Floor items: every non-hidden prototype that places a tile. place_as_tile
-- is allowed on any item type, so all of data.raw is searched.
local floor_items = {}
for _, group in pairs(data.raw) do
  for name, prototype in pairs(group) do
    local place_as_tile = prototype.place_as_tile
    if place_as_tile and not prototype.hidden and data.raw.tile[place_as_tile.result] then
      floor_items[#floor_items + 1] = { name = name, item = prototype, place_as_tile = place_as_tile }
    end
  end
end

-- Tile name -> set of names of items that place it (by place_as_tile, or the
-- tile's placeable_by, e.g. hazard concrete's "right" variant).
local tile_items = {}
local function add_tile_item(tile_name, item_name)
  tile_items[tile_name] = tile_items[tile_name] or {}
  tile_items[tile_name][item_name] = true
end
for _, floor in pairs(floor_items) do
  add_tile_item(floor.place_as_tile.result, floor.name)
end
for tile_name, tile in pairs(data.raw.tile) do
  local placeable_by = tile.placeable_by
  if placeable_by then
    if placeable_by.item then
      placeable_by = { placeable_by }
    end
    for _, entry in pairs(placeable_by) do
      add_tile_item(tile_name, entry.item)
    end
  end
end

-- Mirrors is_already_paved in control.lua: `tile` is already the floor
-- `item_name` places, a tile the same item places, or a frozen variant of
-- either.
local function already_paved(tile, item_name)
  local function placed_by_item(name)
    return tile_items[name] ~= nil and tile_items[name][item_name] == true
  end
  return placed_by_item(tile.name) or (tile.thawed_variant ~= nil and placed_by_item(tile.thawed_variant))
end

-- Natural tiles: those no item places, and that aren't a frozen version of
-- one an item places.
local function is_natural(tile)
  return tile_items[tile.name] == nil and tile.thawed_variant == nil
end

local place_rules = {}
for _, floor in pairs(floor_items) do
  place_rules[floor.name] = floor.place_as_tile
end

-- Tile name -> natural tiles it could have been placed on, for tiles placed
-- by an item (or frozen versions of them).
local bases = {}
for tile_name, tile in pairs(data.raw.tile) do
  local placed_name = tile.thawed_variant or tile_name
  if tile_items[placed_name] then
    bases[tile_name] = {}
    for _, base in pairs(data.raw.tile) do
      if is_natural(base) then
        for item_name in pairs(tile_items[placed_name]) do
          if place_rules[item_name] and allows(place_rules[item_name], base) then
            bases[tile_name][#bases[tile_name] + 1] = base
            break
          end
        end
      end
    end
  end
end

-- Whether `place_as_tile` can go on top of `tile`. Placing one foundation on
-- another (landfill on foundation, ...) replaces it, so the engine checks the
-- tile hidden underneath instead; that isn't known here, so any tile it could
-- have been placed on counts.
local function can_pave(place_as_tile, tile)
  local result = data.raw.tile[place_as_tile.result]
  if result.is_foundation and tile.is_foundation and bases[tile.name] then
    if tile.allows_being_covered == false then
      return false
    end
    for _, base in pairs(bases[tile.name]) do
      if allows(place_as_tile, base) then
        return true
      end
    end
    return false
  end
  return allows(place_as_tile, tile)
end

-- Tiles some plant grows on (Gleba's soils), which control.lua never uses as
-- underlays (see get_plant_tiles there).
local plant_tiles = {}
for _, plant in pairs(data.raw.plant or {}) do
  local restriction = plant.autoplace and plant.autoplace.tile_restriction
  for _, entry in pairs(restriction or {}) do
    if type(entry) == "string" then
      plant_tiles[entry] = true
    elseif type(entry) == "table" and entry[1] then
      plant_tiles[entry[1]] = true
    end
  end
end

-- Items control.lua may use as an underlay (see get_underlay_candidates).
local underlays = {}
for _, floor in pairs(floor_items) do
  local result = data.raw.tile[floor.place_as_tile.result]
  if result.is_foundation and not plant_tiles[result.name] then
    underlays[#underlays + 1] = { place_as_tile = floor.place_as_tile, tile = result }
  end
end

local base_tool = data.raw["selection-tool"]["floor-selection-tool"]
local tools = {}

for _, floor in pairs(floor_items) do
  local place_as_tile = floor.place_as_tile

  -- Underlays this floor can go on top of.
  local usable_underlays = {}
  for _, underlay in pairs(underlays) do
    if not already_paved(underlay.tile, floor.name) and allows(place_as_tile, underlay.tile) then
      usable_underlays[#usable_underlays + 1] = underlay
    end
  end

  -- Tiles paved by a drag (direct), and by a shift-drag (direct, or on top
  -- of some underlay).
  local direct, with_underlay = {}, {}
  for tile_name, tile in pairs(data.raw.tile) do
    if not already_paved(tile, floor.name) then
      if can_pave(place_as_tile, tile) then
        direct[#direct + 1] = tile_name
        with_underlay[#with_underlay + 1] = tile_name
      else
        for _, underlay in pairs(usable_underlays) do
          if can_pave(underlay.place_as_tile, tile) then
            with_underlay[#with_underlay + 1] = tile_name
            break
          end
        end
      end
    end
  end
  table.sort(direct)
  table.sort(with_underlay)

  local tool = table.deepcopy(base_tool)
  tool.name = TOOL_PREFIX .. floor.name
  tool.localised_name = floor.item.localised_name or { "item-name." .. floor.name }
  tool.icons = floor.item.icons
  tool.icon = floor.item.icon
  tool.icon_size = floor.item.icon_size
  tool.hidden = true
  tool.flags = { "only-in-cursor", "not-stackable" }
  -- An empty whitelist means "no filter" to the engine, which would highlight
  -- everything, so a floor that can't go anywhere blacklists every tile.
  local function set_filters(mode, tiles)
    if #tiles > 0 then
      mode.tile_filters = tiles
      mode.tile_filter_mode = "whitelist"
    else
      local all = {}
      for tile_name in pairs(data.raw.tile) do
        all[#all + 1] = tile_name
      end
      mode.tile_filters = all
      mode.tile_filter_mode = "blacklist"
    end
  end
  set_filters(tool.select, direct)
  set_filters(tool.alt_select, with_underlay)
  tools[#tools + 1] = tool
end

data:extend(tools)
