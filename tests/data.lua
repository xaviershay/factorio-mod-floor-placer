-- Test-only prototypes, loaded from data.lua when the factorio-test mod is
-- active (see tests/README.md).

-- A hidden, blueprintable tile with a hidden item that places it, like
-- T.H.U.D.'s "Landing Preview". Players can't obtain it, so the picker
-- should never offer it.
local hidden_tile = table.deepcopy(data.raw.tile["stone-path"])
hidden_tile.name = "floor-placer-test-hidden-tile"
hidden_tile.hidden = true
hidden_tile.minable = { mining_time = 0.1, result = "floor-placer-test-hidden-tile" }
hidden_tile.frozen_variant = nil
hidden_tile.thawed_variant = nil
hidden_tile.next_direction = nil

local hidden_item = {
  type = "item",
  name = "floor-placer-test-hidden-tile",
  icon = data.raw.item["stone-brick"].icon,
  icon_size = data.raw.item["stone-brick"].icon_size,
  stack_size = 100,
  hidden = true,
  place_as_tile = {
    result = "floor-placer-test-hidden-tile",
    condition_size = 1,
    condition = { layers = { water_tile = true } },
  },
}

data:extend({ hidden_tile, hidden_item })
