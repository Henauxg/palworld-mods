-- What Stash adds to the chest and inventory windows.
local config = require("config")
local game = require("game")
local labels = require("labels")
local panels = require("panels")
local windows = require("windows")
local COLORS = require("widgets").COLORS

local KEYS = { restock = "restock", deposit = "deposit", refill = "refill", keep = "save_keep", request = "request" }
local WITHOUT_VALUE = { max = "no max", warn = "off" }

local ITEMS = { title = "My items", commands = { "restock", "deposit", "refill", "edit", "stock" } }
local GOLD = { title = "My gold", commands = { "storegold", "takegold" } }
local CHEST = { title = "This chest", commands = { "setup" } }
local HELP = { commands = { "help" } }

local function with_buttons(window, groups, lines_under_buttons)
    window.groups, window.spot, window.lines_under_buttons = groups, config.buttons, lines_under_buttons
    return window
end

panels.define({
    windows = {
        chest = with_buttons(windows.chest, { ITEMS, GOLD, CHEST, HELP }, 4),
        inventory = with_buttons(windows.inventory, { ITEMS, GOLD, HELP }, 8),
    },
    labels = labels,
    confirm = { request = "Click again to replace the saved list." },
    toggles = { help = true },
    key_of = function(command) return KEYS[command] and config.keys[KEYS[command]] end,
    layouts = {
        range = {
            { width = 30, icon = true },
            { width = 152, value = "name", gap = 4, wrap = true },
            { width = 64, value = "have" },
            { width = 26, button = "mindown", label = "-", gap = 6 },
            { width = 46, value = "min" },
            { width = 26, button = "minup", label = "+" },
            { width = 26, button = "maxdown", label = "-", gap = 10 },
            { width = 50, value = "max" },
            { width = 26, button = "maxup", label = "+" },
            { width = 54, button = "nomax", label = "no max", gap = 2 },
            { width = 26, button = "drop", label = "x", gap = 6 },
        },
        pick = {
            { width = 30, icon = true },
            { width = 270, value = "name", gap = 4, wrap = true },
            { width = 80, value = "have" },
            { width = 80, button = "pick", label = "Add", gap = 6 },
            { width = 90, value = "min", gap = 6 },
        },
        stock = {
            { width = 30, icon = true },
            { width = 152, value = "name", gap = 4, wrap = true },
            { width = 60, value = "have" },
            { width = 170, value = "where", gap = 4, wrap = true },
            { width = 26, button = "warndown", label = "-", gap = 6 },
            { width = 70, value = "warn" },
            { width = 26, button = "warnup", label = "+" },
        },
    },
    headings = { name = "Item", have = "You have", min = "Min", max = "Max", where = "Stored in", warn = "Warn below" },
    text_of = function(row, value)
        if row.dropped and (value == "min" or value == "max") then return "-" end
        return tostring(row[value] or WITHOUT_VALUE[value] or "")
    end,
    color_of = function(row, value)
        if row.dropped then return COLORS.problem end
        if value == "where" or value == "warn" and not row.warn then return COLORS.dim end
        if value ~= "have" then return COLORS.text end
        if row.have < (row.min or row.warn or 0) then return COLORS.missing end
        if row.max and row.have > row.max then return COLORS.extra end
        return (row.min or row.warn) and COLORS.good or COLORS.text
    end,
    set_icon = function(image, row) game.set_icon(image, row.item) end,
})

-- The container of the chest window that has the open panel, or nil.
function panels.panel_container()
    local window = panels.panel_window()
    return window and game.window_container(window)
end

return panels
