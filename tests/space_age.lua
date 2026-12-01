-- Placement rules that only exist with Space Age (Aquilo, space platforms, ...).
local h = require("tests.helpers")

describe("space platform foundation", function()
  before_each(h.reset_mod_state)

  -- Issue: platform foundation ghosts could be placed on planets, where bots
  -- can never build them.
  test.each({
    { on = "ammoniacal-ocean" },
    { on = "brash-ice" },
    { on = "ice-smooth" },
    { on = "water" },
    { on = "grass-1" },
  })("is not placed on planet tile $on", function(c)
    local surface = h.create_surface(c.on)

    h.pave(surface, h.area(0, 0, 2, 2), "space-platform-foundation")

    assert.are_same({}, h.ghosts(surface, h.area(0, 0, 2, 2)))
  end)
end)

describe("foundation", function()
  before_each(h.reset_mod_state)

  -- Issue: foundation ghosts were placed on Aquilo's ocean, and bots hovered
  -- over them forever.
  test("is not placed on ammoniacal ocean", function()
    local surface = h.create_surface("ammoniacal-ocean")

    h.pave(surface, h.area(0, 0, 2, 2), "foundation")

    assert.are_same({}, h.ghosts(surface, h.area(0, 0, 2, 2)))
  end)

  test.each({
    { on = "water" },
    { on = "lava" },
    { on = "oil-ocean-shallow" },
  })("is placed on $on", function(c)
    local surface = h.create_surface(c.on)

    h.pave(surface, h.area(0, 0, 2, 2), "foundation")

    assert.are_equal(4, h.ghost_count(surface, h.area(0, 0, 2, 2)))
  end)
end)

describe("underlay", function()
  before_each(function()
    h.reset_mod_state()
    h.research_underlays()
  end)

  -- Issue: concrete could not be placed on Aquilo's ocean, because it needs
  -- an ice platform underneath.
  test("places ice platform under concrete on ammoniacal ocean", function()
    local surface = h.create_surface("ammoniacal-ocean")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete", { underlay = true })

    assert.are_same({
      { x = 0, y = 0, name = "concrete" },
      { x = 0, y = 0, name = "ice-platform" },
    }, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("prefers landfill over foundation under concrete on water", function()
    local surface = h.create_surface("water")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete", { underlay = true })

    assert.are_same({
      { x = 0, y = 0, name = "concrete" },
      { x = 0, y = 0, name = "landfill" },
    }, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("uses foundation where landfill can't go", function()
    local surface = h.create_surface("lava")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete", { underlay = true })

    assert.are_same({
      { x = 0, y = 0, name = "concrete" },
      { x = 0, y = 0, name = "foundation" },
    }, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("only adds an underlay where it is needed", function()
    local surface = h.create_surface("ice-smooth")
    h.set_tiles(surface, "ammoniacal-ocean", h.area(1, 0, 2, 1))

    h.pave(surface, h.area(0, 0, 2, 1), "concrete", { underlay = true })

    assert.are_same({
      { x = 0, y = 0, name = "concrete" },
      { x = 1, y = 0, name = "concrete" },
      { x = 1, y = 0, name = "ice-platform" },
    }, h.ghosts(surface, h.area(0, 0, 2, 1)))
  end)

  test("places nothing when no underlay would make the floor placeable", function()
    -- Stone brick can't go on ice platform (it melts the ice).
    local surface = h.create_surface("ammoniacal-ocean")

    h.pave(surface, h.area(0, 0, 1, 1), "stone-path", { underlay = true })

    assert.are_same({}, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("doesn't use an underlay that hasn't been researched", function()
    h.set_recipes({ ["ice-platform"] = false })
    local surface = h.create_surface("ammoniacal-ocean")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete", { underlay = true })

    assert.are_same({}, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  -- Whether or not they're carried: items in the inventory don't count.
  test("doesn't use an unresearched underlay the player is carrying", function()
    h.set_recipes({ ["ice-platform"] = false })
    local player = h.player()
    player.insert({ name = "ice-platform", count = 1 })
    after_test(function() player.remove_item({ name = "ice-platform", count = 1 }) end)
    local surface = h.create_surface("ammoniacal-ocean")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete", { underlay = true })

    assert.are_same({}, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("uses the next most specific underlay when one isn't researched", function()
    -- Landfill comes before foundation on water.
    h.set_recipes({ ["landfill"] = false })
    local surface = h.create_surface("water")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete", { underlay = true })

    assert.are_same({
      { x = 0, y = 0, name = "concrete" },
      { x = 0, y = 0, name = "foundation" },
    }, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("uses an unresearched underlay with \"Show unresearched tiles\" on", function()
    h.set_recipes({ ["ice-platform"] = false })
    h.set_player_setting("floor-placer-show-unresearched", true)
    local surface = h.create_surface("ammoniacal-ocean")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete", { underlay = true })

    assert.are_same({
      { x = 0, y = 0, name = "concrete" },
      { x = 0, y = 0, name = "ice-platform" },
    }, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  -- Soils are for farming; landfill is the underlay for building on wetland.
  test.each({
    { on = "wetland-yumako" },
    { on = "wetland-jellynut" },
    { on = "wetland-light-green-slime" },
    { on = "wetland-pink-tentacle" },
  })("uses landfill, not artificial or overgrowth soil, on $on", function(c)
    local surface = h.create_surface(c.on)

    h.pave(surface, h.area(0, 0, 1, 1), "concrete", { underlay = true })

    assert.are_same({
      { x = 0, y = 0, name = "concrete" },
      { x = 0, y = 0, name = "landfill" },
    }, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("does not add an underlay without the underlay option", function()
    local surface = h.create_surface("ammoniacal-ocean")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete")

    assert.are_same({}, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("reuses an existing underlay ghost", function()
    local surface = h.create_surface("water")
    h.place_ghost(surface, { 0, 0 }, "foundation")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete", { underlay = true })

    assert.are_same({
      { x = 0, y = 0, name = "concrete" },
      { x = 0, y = 0, name = "foundation" },
    }, h.ghosts(surface, h.area(0, 0, 1, 1)))
  end)

  test("works for areas processed over several ticks", function()
    local player_settings = settings.get_player_settings(h.player())
    local original = player_settings["floor-placer-max-tiles-per-tick"].value
    player_settings["floor-placer-max-tiles-per-tick"] = { value = 2 }
    after_test(function()
      player_settings["floor-placer-max-tiles-per-tick"] = { value = original }
    end)
    local surface = h.create_surface("ammoniacal-ocean")

    h.pave(surface, h.area(0, 0, 3, 1), "concrete", { underlay = true })

    after_ticks(5, function()
      assert.are_equal(6, h.ghost_count(surface, h.area(0, 0, 3, 1)))
    end)
  end)
end)

describe("on a space platform", function()
  before_each(function()
    h.reset_mod_state()
    h.research_underlays()
  end)

  test("places platform foundation on empty space", function()
    local surface = h.create_platform_surface("empty-space")

    h.pave(surface, h.area(32, 32, 34, 33), "space-platform-foundation")

    assert.are_same({
      { x = 32, y = 32, name = "space-platform-foundation" },
      { x = 33, y = 32, name = "space-platform-foundation" },
    }, h.ghosts(surface, h.area(32, 32, 34, 33)))
  end)

  test.each({
    { tile = "concrete" },
    { tile = "refined-concrete" },
    { tile = "stone-path" },
  })("does not place $tile on platform foundation", function(c)
    local surface = h.create_platform_surface("space-platform-foundation")

    h.pave(surface, h.area(32, 32, 34, 33), c.tile)

    assert.are_same({}, h.ghosts(surface, h.area(32, 32, 34, 33)))
  end)

  test("does not place concrete on empty space, even with an underlay", function()
    local surface = h.create_platform_surface("empty-space")

    h.pave(surface, h.area(32, 32, 34, 33), "concrete", { underlay = true })

    assert.are_same({}, h.ghosts(surface, h.area(32, 32, 34, 33)))
  end)

  test("does not place concrete on a platform foundation ghost", function()
    local surface = h.create_platform_surface("empty-space")
    h.place_ghost(surface, { 32, 32 }, "space-platform-foundation")

    h.pave(surface, h.area(32, 32, 33, 33), "concrete")

    assert.are_same({
      { x = 32, y = 32, name = "space-platform-foundation" },
    }, h.ghosts(surface, h.area(32, 32, 33, 33)))
  end)
end)

-- Issue #7: thrusters and asteroid collectors need some tiles next to them to
-- stay empty space (the thruster's exhaust, the collector's arm), but paving
-- platform foundation across them used to fill those in.
describe("around thrusters and asteroid collectors", function()
  before_each(function()
    h.reset_mod_state()
    h.research_underlays()
  end)

  -- Each entity sits on the bottom edge of a block of foundation (y < 40),
  -- hanging over empty space. `keep_empty` is the area its tile rules need to
  -- stay empty space; `paved` is empty space beside it that should be paved.
  local cases = {}
  for _, built in ipairs({ true, false }) do
    table.insert(cases, {
      entity = "thruster", built = built, position = { 34, 41 }, direction = defines.direction.north,
      keep_empty = h.area(32, 44, 36, 49), paved = h.area(30, 40, 32, 49),
    })
    table.insert(cases, {
      entity = "asteroid-collector", built = built, position = { 44, 41 }, direction = defines.direction.south,
      keep_empty = h.area(43, 42, 46, 46), paved = h.area(40, 40, 43, 49),
    })
  end

  test.each(cases)("leaves the empty-space zone of a $entity clear (built: $built)", function(c)
    local surface = h.create_platform_surface("empty-space", h.area(20, 20, 60, 60))
    h.set_tiles(surface, "space-platform-foundation", h.area(30, 30, 50, 40))
    local force = h.player().force
    local entity = surface.create_entity({
      name = c.built and c.entity or "entity-ghost",
      inner_name = not c.built and c.entity or nil,
      position = c.position,
      direction = c.direction,
      force = force,
    })
    assert.is_true(entity and entity.valid, "couldn't create " .. c.entity)

    -- 9x9 tiles around the entity, small enough to be placed immediately.
    local x, y = c.position[1], c.position[2]
    h.pave(surface, h.area(x - 4, y - 1, x + 5, y + 8), "space-platform-foundation")

    assert.are_same({}, h.ghosts(surface, c.keep_empty))
    local paved = c.paved
    local expected = (paved.right_bottom.x - paved.left_top.x) * (paved.right_bottom.y - paved.left_top.y)
    assert.are_equal(expected, h.ghost_count(surface, paved))
  end)
end)

describe("frozen tiles", function()
  before_each(h.reset_mod_state)

  -- Mod portal report "Frozen Tiles": dragging a floor over its own frozen
  -- variant created ghosts that robots then built, wasting items. Re-placing
  -- just thaws the tile, and it freezes again without a heat source.
  local frozen_cases = {}
  for name, tile in pairs(prototypes.tile) do
    if tile.thawed_variant and tile.thawed_variant.items_to_place_this then
      table.insert(frozen_cases, { frozen = name, tile = tile.thawed_variant.name })
    end
  end
  table.sort(frozen_cases, function(a, b) return a.frozen < b.frozen end)

  test("covers Space Age's frozen floors", function()
    -- Guards against the list above silently coming out empty.
    assert.is_true(#frozen_cases >= 7, "only " .. #frozen_cases .. " frozen floors found")
  end)

  test.each(frozen_cases)("does not re-pave $frozen with $tile", function(c)
    local surface = h.create_surface(c.frozen)

    h.pave(surface, h.area(0, 0, 2, 1), c.tile)

    assert.are_same({}, h.ghosts(surface, h.area(0, 0, 2, 1)))
  end)

  -- The hazard concrete items always place the "left" tile, so dragging them
  -- over the "right" tile (frozen or not) is the same item to the player.
  test.each({
    { existing = "frozen-hazard-concrete-right", tile = "hazard-concrete-left" },
    { existing = "frozen-refined-hazard-concrete-right", tile = "refined-hazard-concrete-left" },
    { existing = "hazard-concrete-right", tile = "hazard-concrete-left" },
    { existing = "refined-hazard-concrete-right", tile = "refined-hazard-concrete-left" },
  })("does not re-pave $existing with $tile, which the same item places", function(c)
    local surface = h.create_surface(c.existing)

    h.pave(surface, h.area(0, 0, 2, 1), c.tile)

    assert.are_same({}, h.ghosts(surface, h.area(0, 0, 2, 1)))
  end)

  test("upgrades frozen concrete to refined concrete", function()
    local surface = h.create_surface("frozen-concrete")

    h.pave(surface, h.area(0, 0, 2, 1), "refined-concrete")

    assert.are_equal(2, h.ghost_count(surface, h.area(0, 0, 2, 1)))
  end)
end)
