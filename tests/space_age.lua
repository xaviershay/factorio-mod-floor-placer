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
