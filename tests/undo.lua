-- Undo. Ghosts placed for a player are recorded on their undo stack, as are
-- the ghosts a drag replaces, so undo works as it does for floor ghosts
-- placed without the mod. Scripts can't press undo, so these check the
-- recorded actions instead.
--
-- Mod portal report: pave concrete over Aquilo ice platform, pave refined
-- concrete overlapping it, undo twice, and the ice platform under the
-- overlap gets marked for deconstruction. The replaced concrete ghosts were
-- destroyed without a record, so undoing the first drag replayed "built
-- concrete" where no concrete ghost was left, and the game reverted the real
-- tile instead. Undoing the second drag didn't bring them back either.
local h = require("tests.helpers")

local function stack()
  return h.player().undo_redo_stack
end

local function clear_undo()
  while stack().get_undo_item_count() > 0 do
    stack().remove_undo_item(1)
  end
end

-- Undo item `index` (1 is the newest) as a sorted list of
-- "type tile x,y" strings, for easy comparison.
local function undo_item(index)
  local result = {}
  for _, action in pairs(stack().get_undo_item(index)) do
    local tile = action.type == "built-tile" and action.new_tile or action.previous_tile
    result[#result + 1] = action.type .. " " .. tostring(tile) .. " " .. action.position.x .. "," .. action.position.y
  end
  table.sort(result)
  return result
end

describe("undo", function()
  before_each(function()
    h.reset_mod_state()
    h.research_underlays()
    clear_undo()
    after_test(clear_undo)
  end)

  test("records each ghost placed by a drag", function()
    local surface = h.create_surface("grass-1")

    h.pave(surface, h.area(0, 0, 2, 1), "concrete")

    assert.are_equal(1, stack().get_undo_item_count())
    assert.are_same({
      "built-tile concrete 0,0",
      "built-tile concrete 1,0",
    }, undo_item(1))
  end)

  test.each({
    { under = "ice-platform", first = "concrete", second = "refined-concrete" },
    { under = "grass-1", first = "concrete", second = "hazard-concrete-left" },
  })("records the $first ghosts a $second drag replaces on $under", function(c)
    local surface = h.create_surface("ammoniacal-ocean")
    h.set_tiles(surface, c.under, h.area(0, 0, 4, 1))
    h.pave(surface, h.area(0, 0, 3, 1), c.first)

    -- A separate drag: actions in the same tick share an undo item.
    after_ticks(1, function()
      h.pave(surface, h.area(1, 0, 4, 1), c.second)

      assert.are_equal(2, stack().get_undo_item_count())
      -- Undoing this brings back the first drag's ghosts at 1,0 and 2,0...
      assert.are_same({
        "built-tile " .. c.second .. " 1,0",
        "built-tile " .. c.second .. " 2,0",
        "built-tile " .. c.second .. " 3,0",
        "removed-tile " .. c.first .. " 1,0",
        "removed-tile " .. c.first .. " 2,0",
      }, undo_item(1))
      -- ...so undoing this then finds them to remove.
      assert.are_same({
        "built-tile " .. c.first .. " 0,0",
        "built-tile " .. c.first .. " 1,0",
        "built-tile " .. c.first .. " 2,0",
      }, undo_item(2))
    end)
  end)

  test("records ghosts cancelled on tiles that are already paved", function()
    local surface = h.create_surface("grass-1")
    h.set_tiles(surface, "concrete", h.area(0, 0, 1, 1))
    h.pave(surface, h.area(0, 0, 1, 1), "stone-path")

    after_ticks(1, function()
      h.pave(surface, h.area(0, 0, 1, 1), "concrete")

      assert.are_same({ "removed-tile stone-path 0,0" }, undo_item(1))
      assert.are_same({ "built-tile stone-path 0,0" }, undo_item(2))
    end)
  end)

  -- Queued drags are placed over several ticks, and the game starts a new
  -- undo item each tick.
  describe("big enough to be queued", function()
    local surface, width

    before_each(function()
      surface = h.create_surface("ammoniacal-ocean")
      -- Three ticks' worth.
      width = 2 * get_max_tiles_per_tick(h.player()) + 1
      h.set_tiles(surface, "ice-platform", h.area(0, 0, width, 1))
      h.pave(surface, h.area(0, 0, 1, 1), "concrete")
    end)

    local function built_count(index)
      local n = 0
      for _, action in ipairs(undo_item(index)) do
        if action:find("^built%-tile refined%-concrete") then n = n + 1 end
      end
      return n
    end

    test("is a single undo step, including the ghosts it replaces", function()
      after_ticks(1, function()
        h.pave(surface, h.area(0, 0, width, 1), "refined-concrete")
      end)
      after_ticks(6, function()
        assert.are_equal(width, h.ghost_count(surface, h.area(0, 0, width, 1)))
        assert.are_equal(2, stack().get_undo_item_count())
        assert.are_equal(width, built_count(1))
        assert.is_truthy(table.concat(undo_item(1), "|"):find("removed-tile concrete 0,0", 1, true))
        assert.are_same({ "built-tile concrete 0,0" }, undo_item(2))
      end)
    end)

    test("stays a single undo step when the player does something else part way", function()
      after_ticks(1, function()
        h.pave(surface, h.area(0, 0, width, 1), "refined-concrete")
      end)
      after_ticks(2, function()
        -- Another action, between the job's first and second ticks.
        surface.create_entity({ name = "tile-ghost", inner_name = "concrete", position = { 0, 5 },
          force = h.player().force, player = h.player(), undo_index = 0 })
      end)
      after_ticks(6, function()
        assert.are_equal(3, stack().get_undo_item_count())
        assert.are_same({ "built-tile concrete 0,5" }, undo_item(1))
        assert.are_equal(width, built_count(2))
      end)
    end)

    -- Scripts can't press undo, so this passes the job's undo actions to the
    -- handler for on_undo_applied as the game would.
    test("stops placing when undone part way", function()
      local placed
      after_ticks(1, function()
        h.pave(surface, h.area(0, 0, width, 1), "refined-concrete")
      end)
      after_ticks(3, function()
        assert.are_equal(1, #storage.placement_queue, "job already finished")
        placed = h.ghost_count(surface, h.area(0, 0, width, 1))
        handle_undo_applied({ player_index = h.player().index, actions = stack().get_undo_item(1) })
      end)
      after_ticks(8, function()
        assert.are_equal(0, #storage.placement_queue)
        assert.are_equal(placed, h.ghost_count(surface, h.area(0, 0, width, 1)))
      end)
    end)

    test("keeps placing when something else is undone", function()
      after_ticks(1, function()
        h.pave(surface, h.area(0, 0, width, 1), "refined-concrete")
      end)
      after_ticks(3, function()
        -- The first drag's undo item.
        local index = stack().get_undo_item_count()
        handle_undo_applied({ player_index = h.player().index, actions = stack().get_undo_item(index) })
      end)
      after_ticks(8, function()
        assert.are_equal(width, h.ghost_count(surface, h.area(0, 0, width, 1)))
      end)
    end)
  end)

  test("doesn't record underlays it tried but didn't use", function()
    -- Stone brick melts ice platform, so the ice platform underlay is tried
    -- and dropped.
    local surface = h.create_surface("ammoniacal-ocean")

    h.pave(surface, h.area(0, 0, 2, 1), "stone-path", { underlay = true })

    assert.are_equal(0, stack().get_undo_item_count())
  end)

  test("records underlays it uses", function()
    local surface = h.create_surface("ammoniacal-ocean")

    h.pave(surface, h.area(0, 0, 1, 1), "concrete", { underlay = true })

    assert.are_same({
      "built-tile concrete 0,0",
      "built-tile ice-platform 0,0",
    }, undo_item(1))
  end)
end)
