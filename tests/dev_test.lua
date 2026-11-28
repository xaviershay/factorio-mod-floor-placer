-- Checks the manual-testing kit from tests/dev.lua.
local h = require("tests.helpers")

describe("dev kit", function()
  local function clear(player)
    player.get_main_inventory().clear()
    player.character.get_inventory(defines.inventory.character_armor).clear()
  end

  before_each(function() clear(h.player()) end)
  after_each(function() clear(h.player()) end)

  test("gives paving items, powered armor with roboports and exoskeletons, and robots", function()
    local player = h.player()
    assert.is_not_nil(player.character, "test save has no character")

    local problems = give_dev_kit(player)

    assert.are_same({}, problems)
    local inventory = player.get_main_inventory()
    for _, name in ipairs({ "concrete", "landfill", "ice-platform", "foundation", "stone-brick" }) do
      assert.are_equal(prototypes.item[name].stack_size, inventory.get_item_count(name), name)
    end
    assert.are_equal(100, inventory.get_item_count("construction-robot"))

    local armor = player.character.get_inventory(defines.inventory.character_armor)[1]
    assert.is_true(armor.valid_for_read)
    local grid = armor.grid
    assert.is_true(grid.count("personal-roboport-mk2-equipment") > 0)
    assert.is_true(grid.count("fusion-reactor-equipment") > 0)
    assert.are_equal(5, grid.count("exoskeleton-equipment"))
  end)
end)
