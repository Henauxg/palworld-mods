-- The question about a new version, in the chest and inventory windows.
local panels = require("panels")
local windows = require("windows")

for _, window in pairs(windows) do
    window.groups, window.lines_under_buttons = {}, 8
    window.spot = { x = -300, y = -200, width = 600, background = 0.95 }
    window.order = 200    -- above the panels of the other mods
end

panels.define({ windows = windows, labels = { install = "Update", close = "Not now" } })

return panels
