-- The "build floor ghosts from inventory" option: walking near tile ghosts
-- builds them from the player's inventory, as if placed by hand.
local h = require("tests.helpers")

local SETTING = "floor-placer-auto-build"

local function inventory()
  return h.player().character.get_inventory(defines.inventory.character_main)
end

-- Gives the test player a known, empty inventory, restoring the original
-- after the test.
local function empty_inventory()
  local saved = inventory().get_contents()
  inventory().clear()
  after_test(function()
    inventory().clear()
    for _, item in pairs(saved) do
      inventory().insert(item)
    end
  end)
end

local function give(name, count)
  inventory().insert({ name = name, count = count })
end

local function count(name)
  return inventory().get_item_count(name)
end

local function set_enabled(enabled)
  local player = h.player()
  local original = player.mod_settings[SETTING].value
  player.mod_settings[SETTING] = { value = enabled }
  after_test(function()
    player.mod_settings[SETTING] = { value = original }
  end)
end

local function tiles(surface, area)
  local result = {}
  for x = area.left_top.x, area.right_bottom.x - 1 do
    for y = area.left_top.y, area.right_bottom.y - 1 do
      result[#result + 1] = surface.get_tile(x, y).name
    end
  end
  return result
end

describe("building floor ghosts from inventory", function()
  local surface

  before_each(function()
    h.reset_mod_state()
    local player = h.player()
    local home, position = player.surface, player.position
    surface = h.create_surface("grass-1", nil, { keep = true })
    player.teleport({ 0.5, 0.5 }, surface)
    after_test(function()
      player.teleport(position, home)
      game.delete_surface(surface)
    end)
    empty_inventory()
    set_enabled(true)
  end)

  test("is off by default", function()
    assert.is_false(prototypes.mod_setting[SETTING].default_value)
  end)

  test("does nothing when off", function()
    set_enabled(false)
    give("concrete", 10)
    h.place_ghost(surface, { 2, 0 }, "concrete")

    auto_build_floors(h.player())

    assert.are_same({ "grass-1" }, tiles(surface, h.area(2, 0, 3, 1)))
    assert.are_equal(10, count("concrete"))
  end)

  test("builds nearby floor ghosts from the player's inventory", function()
    give("concrete", 10)
    h.pave(surface, h.area(2, 0, 4, 1), "concrete")

    auto_build_floors(h.player())

    assert.are_same({ "concrete", "concrete" }, tiles(surface, h.area(2, 0, 4, 1)))
    assert.are_same({}, h.ghosts(surface, h.area(2, 0, 4, 1)))
    assert.are_equal(8, count("concrete"))
  end)

  test("leaves ghosts beyond the player's build distance", function()
    give("concrete", 10)
    local far = math.ceil(h.player().build_distance) + 2
    h.place_ghost(surface, { far, 0 }, "concrete")

    auto_build_floors(h.player())

    assert.are_same({ "grass-1" }, tiles(surface, h.area(far, 0, far + 1, 1)))
    assert.are_equal(10, count("concrete"))
  end)

  test("stops when the player runs out", function()
    give("concrete", 2)
    h.pave(surface, h.area(2, 0, 5, 1), "concrete")

    auto_build_floors(h.player())

    assert.are_equal(0, count("concrete"))
    assert.are_equal(1, h.ghost_count(surface, h.area(2, 0, 5, 1)))
  end)

  -- Tiles have no quality, so only normal quality items are used.
  test("doesn't build from items of another quality", function()
    inventory().insert({ name = "concrete", count = 1, quality = "uncommon" })
    h.place_ghost(surface, { 2, 0 }, "concrete")

    auto_build_floors(h.player())

    assert.are_same({ "grass-1" }, tiles(surface, h.area(2, 0, 3, 1)))
    assert.are_equal(1, inventory().get_item_count({ name = "concrete", quality = "uncommon" }))
  end)

  test("returns the floor it replaces to the inventory", function()
    give("concrete", 1)
    h.set_tiles(surface, "stone-path", h.area(2, 0, 3, 1))
    h.pave(surface, h.area(2, 0, 3, 1), "concrete")

    auto_build_floors(h.player())

    assert.are_same({ "concrete" }, tiles(surface, h.area(2, 0, 3, 1)))
    assert.are_equal(1, count("stone-brick"))
  end)

  test("drops the floor it replaces on the ground when the inventory is full", function()
    give("concrete", 10)
    inventory().insert({ name = "iron-plate", count = 100000 })
    assert.is_false(inventory().can_insert({ name = "stone-brick", count = 1 }), "inventory not full")
    h.set_tiles(surface, "stone-path", h.area(2, 0, 3, 1))
    h.pave(surface, h.area(2, 0, 3, 1), "concrete")

    auto_build_floors(h.player())

    assert.are_same({ "concrete" }, tiles(surface, h.area(2, 0, 3, 1)))
    local dropped = 0
    for _, entity in pairs(surface.find_entities_filtered({ name = "item-on-ground" })) do
      if entity.stack.name == "stone-brick" then
        dropped = dropped + entity.stack.count
      end
    end
    assert.are_equal(1, dropped)
  end)

  test("builds landfill first, then the floor on top of it", function()
    give("concrete", 1)
    give("landfill", 1)
    h.set_tiles(surface, "water", h.area(2, 0, 3, 1))
    h.pave(surface, h.area(2, 0, 3, 1), "concrete", { underlay = true })

    auto_build_floors(h.player())

    assert.are_same({ "concrete" }, tiles(surface, h.area(2, 0, 3, 1)))
    assert.are_same({}, h.ghosts(surface, h.area(2, 0, 3, 1)))
    assert.are_equal(0, count("concrete"))
    assert.are_equal(0, count("landfill"))
  end)

  test("doesn't build a floor whose landfill can't be built yet", function()
    give("concrete", 1)
    h.set_tiles(surface, "water", h.area(2, 0, 3, 1))
    h.pave(surface, h.area(2, 0, 3, 1), "concrete", { underlay = true })

    auto_build_floors(h.player())

    assert.are_same({ "water" }, tiles(surface, h.area(2, 0, 3, 1)))
    assert.are_same({
      { x = 2, y = 0, name = "concrete" },
      { x = 2, y = 0, name = "landfill" },
    }, h.ghosts(surface, h.area(2, 0, 3, 1)))
    assert.are_equal(1, count("concrete"))
  end)

  test("doesn't build a floor that can't go where its ghost is", function()
    give("concrete", 1)
    h.set_tiles(surface, "water", h.area(2, 0, 3, 1))
    local landfill = h.place_ghost(surface, { 2, 0 }, "landfill")
    h.place_ghost(surface, { 2, 0 }, "concrete")
    -- e.g. the player removed the landfill ghost.
    landfill.destroy()

    auto_build_floors(h.player())

    assert.are_same({ "water" }, tiles(surface, h.area(2, 0, 3, 1)))
    assert.are_equal(1, count("concrete"))
  end)

  test("ignores other forces' ghosts", function()
    give("concrete", 1)
    surface.create_entity({
      name = "tile-ghost",
      inner_name = "concrete",
      position = { 2, 0 },
      force = "enemy",
    })

    auto_build_floors(h.player())

    assert.are_same({ "grass-1" }, tiles(surface, h.area(2, 0, 3, 1)))
    assert.are_equal(1, count("concrete"))
  end)

  test("builds around the character, not the remote view camera", function()
    give("concrete", 10)
    h.place_ghost(surface, { 30, 0 }, "concrete")
    h.place_ghost(surface, { 2, 0 }, "concrete")
    local player = h.player()
    player.set_controller({ type = defines.controllers.remote, surface = surface, position = { 30.5, 0.5 } })
    after_test(function()
      if player.controller_type == defines.controllers.remote then
        player.exit_remote_view()
      end
    end)

    auto_build_floors(player)

    assert.are_same({ "grass-1" }, tiles(surface, h.area(30, 0, 31, 1)))
    assert.are_same({ "concrete" }, tiles(surface, h.area(2, 0, 3, 1)))
  end)

  test("happens when the player moves", function()
    give("concrete", 1)
    h.place_ghost(surface, { 6, 0 }, "concrete")

    h.player().teleport({ 5.5, 0.5 }, surface)

    after_ticks(1, function()
      assert.are_same({ "concrete" }, tiles(surface, h.area(6, 0, 7, 1)))
    end)
  end)
end)
