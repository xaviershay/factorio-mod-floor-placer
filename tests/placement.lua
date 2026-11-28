-- Regression suite for current placement behaviour (base game only).
local h = require("tests.helpers")

describe("tile item list", function()
  test("maps vanilla paving items to their tiles", function()
    local _, item_to_tile = get_available_tile_items()
    assert.are_equal("stone-path", item_to_tile["stone-brick"])
    assert.are_equal("concrete", item_to_tile["concrete"])
    assert.are_equal("refined-concrete", item_to_tile["refined-concrete"])
    assert.are_equal("landfill", item_to_tile["landfill"])
  end)

  -- e.g. T.H.U.D.'s "Landing Preview". tests/data.lua adds a similar one.
  test("leaves out hidden items and tiles", function()
    assert.is_not_nil(prototypes.item["floor-placer-test-hidden-tile"], "test fixture not loaded")
    local tile_list, item_to_tile = get_available_tile_items()
    assert.is_nil(item_to_tile["floor-placer-test-hidden-tile"])
    for _, item_name in ipairs(tile_list) do
      assert.is_false(prototypes.item[item_name].hidden, "hidden item " .. item_name)
      assert.is_false(prototypes.tile[item_to_tile[item_name]].hidden, "hidden tile for " .. item_name)
    end
  end)

  test("lists each item once", function()
    local tile_list = get_available_tile_items()
    local seen = {}
    for _, name in ipairs(tile_list) do
      assert.is_nil(seen[name], "duplicate item " .. name)
      seen[name] = true
    end
  end)
end)

describe("placing floor ghosts", function()
  before_each(h.reset_mod_state)

  test("places a ghost on every ground tile in the area", function()
    local surface = h.create_surface("grass-1")
    local area = h.area(0, 0, 3, 2)

    h.pave(surface, area, "stone-path")

    local ghosts = h.ghosts(surface, area)
    assert.are_equal(6, #ghosts)
    for _, ghost in ipairs(ghosts) do
      assert.are_equal("stone-path", ghost.name)
    end
  end)

  test("handles areas with fractional coordinates", function()
    local surface = h.create_surface("grass-1")

    -- Selection boxes are rarely tile-aligned; partially covered tiles count.
    h.pave(surface, h.area(0.5, 0.5, 2.5, 1.5), "concrete")

    assert.are_equal(6, h.ghost_count(surface, h.area(0, 0, 3, 2)))
  end)

  test("does not place ground tiles on water", function()
    local surface = h.create_surface("water")

    h.pave(surface, h.area(0, 0, 3, 3), "concrete")

    assert.are_equal(0, h.ghost_count(surface, h.area(0, 0, 3, 3)))
  end)

  test("only paves the ground part of a mixed area", function()
    local surface = h.create_surface("grass-1")
    h.set_tiles(surface, "water", h.area(1, 0, 2, 3))

    h.pave(surface, h.area(0, 0, 3, 3), "stone-path")

    local columns = {}
    for _, ghost in ipairs(h.ghosts(surface, h.area(0, 0, 3, 3))) do
      columns[ghost.x] = (columns[ghost.x] or 0) + 1
    end
    assert.are_same({ [0] = 3, [2] = 3 }, columns)
  end)

  test("skips tiles that are already the target tile", function()
    local surface = h.create_surface("grass-1")
    h.set_tiles(surface, "concrete", h.area(0, 0, 2, 2))

    h.pave(surface, h.area(0, 0, 3, 2), "concrete")

    local ghosts = h.ghosts(surface, h.area(0, 0, 3, 2))
    assert.are_same({
      { x = 2, y = 0, name = "concrete" },
      { x = 2, y = 1, name = "concrete" },
    }, ghosts)
  end)

  test("replaces a different floor on existing ground", function()
    local surface = h.create_surface("stone-path")

    h.pave(surface, h.area(0, 0, 2, 1), "concrete")

    assert.are_equal(2, h.ghost_count(surface, h.area(0, 0, 2, 1)))
  end)

  test("replaces an existing ghost of a different floor", function()
    local surface = h.create_surface("grass-1")
    h.place_ghost(surface, { 0, 0 }, "stone-path")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete")

    assert.are_same({ { x = 0, y = 0, name = "concrete" } }, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("paving the same area twice leaves one ghost per tile", function()
    local surface = h.create_surface("grass-1")
    local area = h.area(0, 0, 2, 2)

    h.pave(surface, area, "concrete")
    h.pave(surface, area, "concrete")

    assert.are_equal(4, h.ghost_count(surface, area))
  end)

  test("ghosts belong to the player's force", function()
    local surface = h.create_surface("grass-1")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete")

    local ghost = surface.find_entities_filtered({ type = "tile-ghost" })[1]
    assert.are_equal(h.player().force.name, ghost.force.name)
  end)

  test("ignores tiles in ungenerated chunks", function()
    local surface = h.create_surface("grass-1")
    -- Only chunks within radius 2 of the origin are generated.
    local far = h.area(1000, 1000, 1003, 1003)

    h.pave(surface, far, "concrete")

    assert.are_equal(0, h.ghost_count(surface, far))
  end)
end)

describe("placing landfill", function()
  before_each(h.reset_mod_state)

  test("places landfill ghosts on water", function()
    local surface = h.create_surface("water")

    h.pave(surface, h.area(0, 0, 2, 2), "landfill")

    local ghosts = h.ghosts(surface, h.area(0, 0, 2, 2))
    assert.are_equal(4, #ghosts)
    assert.are_equal("landfill", ghosts[1].name)
  end)

  test("places landfill ghosts on deep water", function()
    local surface = h.create_surface("deepwater")

    h.pave(surface, h.area(0, 0, 2, 2), "landfill")

    assert.are_equal(4, h.ghost_count(surface, h.area(0, 0, 2, 2)))
  end)

  test("does not place landfill on ground", function()
    local surface = h.create_surface("grass-1")

    h.pave(surface, h.area(0, 0, 2, 2), "landfill")

    assert.are_equal(0, h.ghost_count(surface, h.area(0, 0, 2, 2)))
  end)

  test("layers a floor on top of a landfill ghost", function()
    local surface = h.create_surface("water")
    h.pave(surface, h.area(0, 0, 1, 1), "landfill")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete")

    assert.are_same({
      { x = 0, y = 0, name = "concrete" },
      { x = 0, y = 0, name = "landfill" },
    }, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("does not layer floors on water without a landfill ghost", function()
    local surface = h.create_surface("water")
    h.pave(surface, h.area(0, 0, 1, 1), "landfill")

    h.pave(surface, h.area(0, 0, 2, 1), "concrete")

    assert.are_same({
      { x = 0, y = 0, name = "concrete" },
      { x = 0, y = 0, name = "landfill" },
    }, h.ghosts(surface, h.area(0, 0, 2, 1)))
  end)
end)

-- Mod portal report "Shallow water fill also?": marshland (shallow and muddy
-- water) couldn't be filled. These count as water: landfill goes on them, and
-- floors need landfill underneath.
describe("shallow water and marsh", function()
  before_each(function()
    h.reset_mod_state()
    h.set_recipes({ ["landfill"] = true })
  end)

  test.each({
    { on = "water-shallow" },
    { on = "water-mud" },
  })("places landfill on $on", function(c)
    local surface = h.create_surface(c.on)

    h.pave(surface, h.area(0, 0, 2, 2), "landfill")

    local ghosts = h.ghosts(surface, h.area(0, 0, 2, 2))
    assert.are_equal(4, #ghosts)
    for _, ghost in ipairs(ghosts) do
      assert.are_equal("landfill", ghost.name)
    end
  end)

  test.each({
    { on = "water-shallow" },
    { on = "water-mud" },
  })("does not place a floor directly on $on", function(c)
    local surface = h.create_surface(c.on)

    h.pave(surface, h.area(0, 0, 2, 2), "concrete")

    assert.are_same({}, h.ghosts(surface, h.area(0, 0, 2, 2)))
  end)

  test("shift-drag paves a whole marsh, with landfill under the water", function()
    local surface = h.create_surface("grass-1")
    h.set_tiles(surface, "water-mud", h.area(1, 0, 2, 1))
    h.set_tiles(surface, "water-shallow", h.area(2, 0, 3, 1))
    h.set_tiles(surface, "water", h.area(3, 0, 4, 1))

    h.pave(surface, h.area(0, 0, 4, 1), "concrete", { underlay = true })

    assert.are_same({
      { x = 0, y = 0, name = "concrete" },
      { x = 1, y = 0, name = "concrete" },
      { x = 1, y = 0, name = "landfill" },
      { x = 2, y = 0, name = "concrete" },
      { x = 2, y = 0, name = "landfill" },
      { x = 3, y = 0, name = "concrete" },
      { x = 3, y = 0, name = "landfill" },
    }, h.ghosts(surface, h.area(0, 0, 4, 1)))
  end)
end)

describe("existing ghosts", function()
  before_each(h.reset_mod_state)

  test("are kept when the new tile can't be placed", function()
    local surface = h.create_surface("grass-1")
    h.place_ghost(surface, { 0, 0 }, "concrete")

    -- Landfill can't go on grass.
    h.pave(surface, h.area(0, 0, 1, 1), "landfill")

    assert.are_same({ { x = 0, y = 0, name = "concrete" } }, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("floor and landfill ghosts are kept when the new tile can't be placed", function()
    local surface = h.create_surface("water")
    h.place_ghost(surface, { 0, 0 }, "landfill")
    h.place_ghost(surface, { 0, 0 }, "concrete")

    -- Artificial yumako soil can only go on wetland.
    h.pave(surface, h.area(0, 0, 1, 1), "artificial-yumako-soil")

    assert.are_same({
      { x = 0, y = 0, name = "concrete" },
      { x = 0, y = 0, name = "landfill" },
    }, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("are replaced when the new tile can be placed", function()
    local surface = h.create_surface("water")
    h.place_ghost(surface, { 0, 0 }, "landfill")
    h.place_ghost(surface, { 0, 0 }, "concrete")

    h.pave(surface, h.area(0, 0, 1, 1), "refined-concrete")

    assert.are_same({
      { x = 0, y = 0, name = "landfill" },
      { x = 0, y = 0, name = "refined-concrete" },
    }, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)
end)
