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

describe("save and load", function()
  before_each(h.reset_mod_state)

  -- Local variables (and after_test callbacks) don't survive the reload, so
  -- state the second half needs is kept in storage.
  test("queued jobs still finish after the game is reloaded", function()
    local player_settings = settings.get_player_settings(h.player())
    storage.test_reload = {
      original_max = player_settings["floor-placer-max-tiles-per-tick"].value,
    }
    player_settings["floor-placer-max-tiles-per-tick"] = { value = 10 }
    local surface = h.create_surface("grass-1", nil, { keep = true })
    storage.test_reload.surface = surface.name

    h.pave(surface, h.area(0, 0, 5, 5), "concrete")
  end).after_reload_script(function()
    local state = storage.test_reload
    local surface = game.surfaces[state.surface]

    -- A job queued after loading, while the earlier one is still pending.
    h.pave(surface, h.area(10, 0, 15, 5), "concrete")

    after_ticks(10, function()
      settings.get_player_settings(h.player())["floor-placer-max-tiles-per-tick"] = { value = state.original_max }
      storage.test_reload = nil
      local before_reload = h.ghost_count(surface, h.area(0, 0, 5, 5))
      local after_reload = h.ghost_count(surface, h.area(10, 0, 15, 5))
      local queued = #storage.placement_queue
      clear_placement_queue()
      game.delete_surface(surface)
      assert.are_equal(25, before_reload)
      assert.are_equal(25, after_reload)
      assert.are_equal(0, queued)
    end)
  end)
end)

describe("invalid jobs", function()
  before_each(h.reset_mod_state)

  local function limit_tiles_per_tick(value)
    local player_settings = settings.get_player_settings(h.player())
    local original = player_settings["floor-placer-max-tiles-per-tick"].value
    player_settings["floor-placer-max-tiles-per-tick"] = { value = value }
    after_test(function()
      player_settings["floor-placer-max-tiles-per-tick"] = { value = original }
    end)
  end

  test("a job on a deleted surface is dropped, and later jobs still run", function()
    limit_tiles_per_tick(10)
    local doomed = h.create_surface("grass-1", nil, { keep = true })
    local surface = h.create_surface("grass-1")

    h.pave(doomed, h.area(0, 0, 5, 5), "concrete")
    h.pave(surface, h.area(0, 0, 5, 5), "concrete")
    game.delete_surface(doomed)

    after_ticks(10, function()
      assert.are_equal(25, h.ghost_count(surface, h.area(0, 0, 5, 5)))
      assert.are_equal(0, #storage.placement_queue)
    end)
  end)

  test("a job for a merged force is dropped, and later jobs still run", function()
    limit_tiles_per_tick(10)
    local doomed = game.create_force("floor-placer-test-force")
    local surface = h.create_surface("grass-1")
    local player = h.player()

    pave_area({
      surface = surface,
      force = doomed,
      player = player,
      area = h.area(0, 0, 5, 5),
      tile_name = "concrete",
    })
    h.pave(surface, h.area(10, 0, 15, 5), "concrete")
    game.merge_forces(doomed, player.force)

    after_ticks(10, function()
      assert.are_equal(25, h.ghost_count(surface, h.area(10, 0, 15, 5)))
      assert.are_equal(0, #storage.placement_queue)
    end)
  end)

  test("a job whose player has left still runs", function()
    limit_tiles_per_tick(10)
    local surface = h.create_surface("grass-1")

    h.pave(surface, h.area(0, 0, 5, 5), "concrete")

    -- The test player can't be removed from the game, so stand in for a
    -- player who has left with another invalid Lua object.
    local stand_in = surface.create_entity({ name = "wooden-chest", position = { 20, 20 } })
    stand_in.destroy()
    storage.placement_queue[1].player = stand_in

    after_ticks(10, function()
      -- Uses the setting's default (100 per tick), so this finishes quickly.
      assert.are_equal(25, h.ghost_count(surface, h.area(0, 0, 5, 5)))
      assert.are_equal(0, #storage.placement_queue)
    end)
  end)
end)
