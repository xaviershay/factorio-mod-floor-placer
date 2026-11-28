-- Developer helpers for manual testing. Only loaded alongside the tests (when
-- the factorio-test mod is active), and excluded from releases.

local ARMORS = { "mech-armor", "power-armor-mk2", "power-armor", "modular-armor" }
local EQUIPMENT = {
  -- Power first, so it gets grid space before anything else.
  { name = "fusion-reactor-equipment", count = 2 },
  { name = "personal-roboport-mk2-equipment", count = 4 },
  { name = "exoskeleton-equipment", count = 5 },
  { name = "battery-mk3-equipment", count = 4 },
  { name = "battery-mk2-equipment", count = 4 },
}
local ROBOTS = { name = "construction-robot", count = 100 }

local function first_existing(names)
  for _, name in ipairs(names) do
    if prototypes.item[name] then
      return name
    end
  end
end

-- Gives `player` a stack of every paving item, armor with power, personal
-- roboports and exoskeletons, and construction robots. Returns a list of
-- what couldn't be given (e.g. a full inventory), empty on success.
function give_dev_kit(player)
  local problems = {}
  local character = player.character
  if not character then
    return { "no character (in the map editor, use /editor to switch to your character)" }
  end

  local paving = {}
  for name, item in pairs(prototypes.item) do
    if item.place_as_tile_result and not item.hidden then
      table.insert(paving, name)
    end
  end
  table.sort(paving)
  for _, name in ipairs(paving) do
    local count = prototypes.item[name].stack_size
    if player.insert({ name = name, count = count }) < count then
      table.insert(problems, "not enough inventory space for " .. name)
    end
  end

  local armor_inventory = character.get_inventory(defines.inventory.character_armor)
  local armor_name = first_existing(ARMORS)
  if armor_inventory[1].valid_for_read then
    table.insert(problems, "armor slot not empty, so no armor or equipment given")
  elseif armor_name then
    armor_inventory[1].set_stack({ name = armor_name })
    local grid = armor_inventory[1].grid
    for _, equipment in ipairs(EQUIPMENT) do
      if prototypes.equipment[equipment.name] then
        for _ = 1, equipment.count do
          if not grid.put({ name = equipment.name }) then
            table.insert(problems, "no room in armor for all " .. equipment.name)
            break
          end
        end
      end
    end
  end

  if player.insert(ROBOTS) < ROBOTS.count then
    table.insert(problems, "not enough inventory space for all construction robots")
  end

  return problems
end

commands.add_command("floor-placer-kit",
  "Floor Placer dev: gives every paving item, armor with power, personal roboports and exoskeletons, and construction robots.",
  function(command)
    local player = game.get_player(command.player_index)
    if not player then return end
    local problems = give_dev_kit(player)
    if #problems == 0 then
      player.print("Floor Placer kit given.")
    else
      for _, problem in ipairs(problems) do
        player.print("Floor Placer kit: " .. problem)
      end
    end
  end)
