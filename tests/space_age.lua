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
    h.set_recipes({ ["landfill"] = true, ["ice-platform"] = true, ["foundation"] = true })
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

  test("does not use an underlay that hasn't been researched", function()
    h.set_recipes({ ["ice-platform"] = false })
    local surface = h.create_surface("ammoniacal-ocean")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete", { underlay = true })

    assert.are_same({}, h.ghosts(surface, h.area(0, 0, 1, 1)))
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
