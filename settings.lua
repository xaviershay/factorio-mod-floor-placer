data:extend({
  {
    type = "int-setting",
    name = "floor-placer-max-tiles-per-tick",
    setting_type = "runtime-per-user",
    default_value = 100,
    minimum_value = 1,
    maximum_value = nil,
    order = "a"
  },
  {
    type = "bool-setting",
    name = "floor-placer-auto-build",
    setting_type = "runtime-per-user",
    default_value = false,
    order = "b"
  },
  {
    type = "bool-setting",
    name = "floor-placer-show-unresearched",
    setting_type = "runtime-per-user",
    default_value = false,
    order = "c"
  }
})
