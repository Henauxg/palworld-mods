-- The button in the inventory.
local config = require("config")
local panels = require("panels")
local inventory = require("windows").inventory

inventory.groups, inventory.lines_under_buttons = { { commands = { "toggle" } } }, 8
inventory.spot = config.button

panels.define({
    windows = { inventory = inventory },
    labels = { toggle = "Mercy" },
    key_of = function(command) return command == "toggle" and config.key or nil end,
})

return panels
