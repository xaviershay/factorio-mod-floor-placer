-- Regression suite for rate-limited processing of large areas.
local h = require("tests.helpers")

local SETTING = "floor-placer-max-tiles-per-tick"

local function set_max_tiles_per_tick(value)
  local player_settings = settings.get_player_settings(h.player())
  local original = player_settings[SETTING].value
  player_settings[SETTING] = { value = value }
  after_test(function()
    player_settings[SETTING] = { value = original }
  end)
end

describe("large areas", function()
  before_each(h.reset_mod_state)

  test("small areas are placed immediately", function()
    set_max_tiles_per_tick(10)
    local surface = h.create_surface("grass-1")
    local area = h.area(0, 0, 5, 2)

    h.pave(surface, area, "concrete")

    assert.are_equal(10, h.ghost_count(surface, area))
    assert.are_equal(0, #storage.placement_queue)
  end)

  test("areas over the limit are spread across ticks", function()
    set_max_tiles_per_tick(10)
    local surface = h.create_surface("grass-1")
    local area = h.area(0, 0, 5, 5) -- 25 tiles: 3 ticks at 10 per tick

    h.pave(surface, area, "concrete")

    assert.are_equal(0, h.ghost_count(surface, area))
    assert.are_equal(1, #storage.placement_queue)

    -- Exact per-tick counts depend on whether the mod's on_tick runs before or
    -- after the test's, so only check that work is partial mid-way.
    after_ticks(2, function()
      local count = h.ghost_count(surface, area)
      assert.is_true(count > 0 and count < 25, "expected partial progress, got " .. count)
    end)
    after_ticks(5, function()
      assert.are_equal(25, h.ghost_count(surface, area))
      assert.are_equal(0, #storage.placement_queue)
    end)
  end)

  test("queued jobs are processed in order", function()
    set_max_tiles_per_tick(10)
    local surface = h.create_surface("grass-1")
    local first = h.area(0, 0, 4, 4) -- 16 tiles: 2 ticks
    local second = h.area(10, 0, 14, 4)

    h.pave(surface, first, "concrete")
    h.pave(surface, second, "stone-path")

    -- The second job must not start until the first is complete.
    on_tick(function()
      if h.ghost_count(surface, second) > 0 then
        assert.are_equal(16, h.ghost_count(surface, first))
        return false
      end
    end)
    after_ticks(8, function()
      assert.are_equal(16, h.ghost_count(surface, second))
      assert.are_equal("stone-path", h.ghosts(surface, second)[1].name)
    end)
  end)

  test("clearing the queue stops placement", function()
    set_max_tiles_per_tick(10)
    local surface = h.create_surface("grass-1")
    local area = h.area(0, 0, 5, 5)

    h.pave(surface, area, "concrete")

    local placed_when_cleared
    after_ticks(1, function()
      clear_placement_queue()
      placed_when_cleared = h.ghost_count(surface, area)
    end)
    after_ticks(5, function()
      assert.is_true(placed_when_cleared < 25)
      assert.are_equal(placed_when_cleared, h.ghost_count(surface, area))
      assert.are_equal(0, #storage.placement_queue)
    end)
  end)
end)
