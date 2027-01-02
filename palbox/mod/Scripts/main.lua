local palbox = require("palbox")
local ui = require("ui")
local unreal = require("unreal")

local TICK_MS = 30

ui.start({
    command = palbox.on_command,
    row = function(_, index) palbox.on_row(index) end,
    text = palbox.on_text,
})

LoopInGameThreadWithDelay(TICK_MS, function()
    palbox.tick()
    local ok, problem = unreal.timed("drawing", ui.load, ui.tick)
    if not ok then unreal.log("the search field failed: " .. tostring(problem)) end
end)

unreal.log("loaded " .. require("version"))
