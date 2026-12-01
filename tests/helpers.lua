-- Shared fixtures for in-game tests (run via factorio-test, see tests/README.md).
local helpers = {}

local surface_counter = 0

-- Creates a fresh, empty surface with every tile in `area` set to `fill`
-- (default "grass-1"), and deletes it after the current test. Map generation
-- is disabled for entities/decoratives so nothing random gets in the way.
-- Pass opts.keep = true to skip the automatic cleanup (needed before a
-- reload, where after_test can't be used); delete it yourself instead.
function helpers.create_surface(fill, area, opts)
  surface_counter = surface_counter + 1
  area = area or { left_top = { x = -32, y = -32 }, right_bottom = { x = 32, y = 32 } }

  local surface = game.create_surface("floor-placer-test-" .. surface_counter, {
    width = 128,
    height = 128,
    default_enable_all_autoplace_controls = false,
    autoplace_settings = {
      entity = { treat_missing_as_default = false, settings = {} },
      decorative = { treat_missing_as_default = false, settings = {} },
    },
  })
  surface.request_to_generate_chunks({ 0, 0 }, 2)
  surface.force_generate_chunk_requests()

  helpers.set_tiles(surface, fill or "grass-1", area)

  if not (opts and opts.keep) then
    after_test(function()
      if surface.valid then
        game.delete_surface(surface)
      end
    end)
  end

  return surface
end

-- Creates a real space platform and returns its surface, with every tile in
-- `area` set to `fill` (default "empty-space"). Destroyed after the test.
function helpers.create_platform_surface(fill, area)
  surface_counter = surface_counter + 1
  area = area or { left_top = { x = 32, y = 32 }, right_bottom = { x = 40, y = 40 } }
  local platform = helpers.player().force.create_space_platform({
    name = "floor-placer-test-" .. surface_counter,
    planet = "nauvis",
    starter_pack = "space-platform-starter-pack",
  })
  platform.apply_starter_pack()
  local surface = platform.surface
  surface.request_to_generate_chunks({ 36, 36 }, 1)
  surface.force_generate_chunk_requests()
  helpers.set_tiles(surface, fill or "empty-space", area)
  after_test(function()
    if platform.valid then
      platform.destroy()
    end
  end)
  return surface
end

-- Sets every tile in `area` to `tile_name`, without the engine's transition
-- correction (so a water strip next to grass stays exactly where we put it).
function helpers.set_tiles(surface, tile_name, area)
  local tiles = {}
  for x = area.left_top.x, area.right_bottom.x - 1 do
    for y = area.left_top.y, area.right_bottom.y - 1 do
      tiles[#tiles + 1] = { name = tile_name, position = { x, y } }
    end
  end
  surface.set_tiles(tiles, false)
end

-- Area covering tiles [x1, x2) x [y1, y2).
function helpers.area(x1, y1, x2, y2)
  return { left_top = { x = x1, y = y1 }, right_bottom = { x = x2, y = y2 } }
end

function helpers.player()
  return game.get_player(1)
end

-- Runs pave_area as the test player would from the selection tool.
-- opts.underlay = true is the alt-select (shift-drag) behaviour.
function helpers.pave(surface, area, tile_name, opts)
  local player = helpers.player()
  pave_area({
    surface = surface,
    force = player.force,
    player = player,
    area = area,
    tile_name = tile_name,
    underlay = opts and opts.underlay or false,
  })
end

-- Recipe name -> enabled state from before the current test changed it.
local recipe_originals = nil

-- Sets whether each named recipe is enabled for the test player's force,
-- restoring every recipe to its state from before the test once the test
-- ends. Safe to call several times per test (e.g. in before_each and again
-- in the test): only the first change to each recipe records its original.
function helpers.set_recipes(recipes)
  local force = helpers.player().force
  if not recipe_originals then
    recipe_originals = {}
    after_test(function()
      for name, enabled in pairs(recipe_originals) do
        force.recipes[name].enabled = enabled
      end
      recipe_originals = nil
    end)
  end
  for name, enabled in pairs(recipes) do
    local recipe = force.recipes[name]
    if recipe_originals[name] == nil then
      recipe_originals[name] = recipe.enabled
    end
    recipe.enabled = enabled
  end
end

-- Researches every underlay for the rest of the test, since only researched
-- underlays are used.
function helpers.research_underlays()
  helpers.set_recipes({
    ["landfill"] = true,
    ["ice-platform"] = true,
    ["foundation"] = true,
    ["space-platform-foundation"] = true,
  })
end

-- Sets the test player's per-player mod setting `name` to `value`, restoring
-- it after the test.
function helpers.set_player_setting(name, value)
  local player = helpers.player()
  local original = player.mod_settings[name].value
  player.mod_settings[name] = { value = value }
  after_test(function()
    player.mod_settings[name] = { value = original }
  end)
end

-- Tile ghosts in `area`, as a list of { x, y, name } sorted by position then
-- name, for easy comparison.
function helpers.ghosts(surface, area)
  local result = {}
  for _, ghost in pairs(surface.find_entities_filtered({ area = area, type = "tile-ghost" })) do
    result[#result + 1] = {
      x = math.floor(ghost.position.x),
      y = math.floor(ghost.position.y),
      name = ghost.ghost_name,
    }
  end
  table.sort(result, function(a, b)
    if a.x ~= b.x then return a.x < b.x end
    if a.y ~= b.y then return a.y < b.y end
    return a.name < b.name
  end)
  return result
end

function helpers.ghost_count(surface, area)
  return #helpers.ghosts(surface, area)
end

-- Places a tile ghost directly, bypassing the mod (to set up preconditions).
function helpers.place_ghost(surface, position, tile_name)
  return surface.create_entity({
    name = "tile-ghost",
    inner_name = tile_name,
    position = position,
    force = helpers.player().force,
  })
end

-- Resets mod state touched by tests so each starts clean.
function helpers.reset_mod_state()
  local player = helpers.player()
  if get_player_state(player).active then
    toggle_off(player)
  end
  clear_placement_queue()
end

return helpers
