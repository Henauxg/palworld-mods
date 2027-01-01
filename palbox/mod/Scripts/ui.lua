-- The search field and the results, in the Palbox window.
local config = require("config")
local panels = require("panels")

panels.define({
    windows = {
        palbox = {
            class = "WBP_PalStorageMenu_C",
            path = "/Game/Pal/Blueprint/UI/PalStorage/WBP_PalStorageMenu.WBP_PalStorageMenu_C",
            part = function(window) return window end,
            groups = {},
            spot = config.field,
            search = "Name, job or level: anubis, mining 3, lv 40",
            lines_under_buttons = 4,
        },
    },
    labels = { search = "Results", close = "Close" },
    layouts = {
        pals = {
            { width = 136, value = "name", gap = 6, wrap = true },
            { width = 40, value = "level" },
            { width = 52, value = "gender" },
            { width = 140, value = "works", gap = 4, wrap = true },
            { width = 48, value = "place", gap = 2 },
            { width = 50, button = "goto", label = "Show", gap = 2 },
        },
    },
    headings = { name = "Pal", level = "Level", gender = "Gender", works = "Work", place = "Place" },
})

return panels
