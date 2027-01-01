-- Compares the version of the mods with the player you are with, and offers to install the newer one.
local is_newer = require("newer")
local link = require("link")("mods1:")
local ui = require("ui")
local unreal = require("unreal")
local update = require("update")
local wire = require("wire")
local VERSION = require("version")

local TICK_MS = 50
local HELLO_TICKS, HELLO_TRIES = 100, 10
local OFFER_TICKS = 10
local SCRIPT = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("[^/\\]*$", "") .. "../update.ps1"

local tick = 0
local inbox = {}              -- { controller, text, from_host }, handled on the next tick
local hello = { tries = 0 }   -- { controller, tries, answered }: whether the host's mod told its version
local offer                   -- { version, shown }: a newer version the other PC has

local function send(controller, send_text) send_text(controller, wire.encode({ type = "hello", version = VERSION })) end

local function read(message)
    local content = wire.decode(message.text)
    if type(content) ~= "table" or content.type ~= "hello" or not unreal.valid(message.controller) then return end
    if message.from_host then hello.answered = true else send(message.controller, link.send_to_player) end
    if is_newer(content.version, offer and offer.version or VERSION) then offer = { version = content.version } end
end

-- Asks the host's mod for its version until it answers. The host gets the version of this PC the same way.
local function say_hello()
    local controller = unreal.local_controller()
    if not controller or unreal.is_host(controller) or not link.can_send(controller) then return end
    if not unreal.valid(hello.controller) then hello = { controller = controller, tries = 0 } end
    if hello.answered or hello.tries >= HELLO_TRIES then return end
    hello.tries = hello.tries + 1
    if hello.tries == HELLO_TRIES then unreal.log("the host's mod doesn't answer") end
    send(controller, link.send_to_host)
end

-- Asks once for each version, the next time the player opens their inventory or a chest.
local function show_offer()
    local window = ui.visible_window()
    if not window then return end
    offer.shown = true
    ui.open_panel(window, { title = "Update to " .. offer.version .. "?", buttons = { { command = "install" }, { command = "close" } }, lines = {
        { style = "text", text = "The player you are with has version " .. offer.version .. " of the mods, and you have " .. VERSION .. "." },
        { style = "text", text = "Update downloads it from github.com/Henauxg/palworld-mods in a separate window. "
            .. "Your lists and settings stay. Restart Palworld afterwards." } } })
end

local function install(window)
    ui.close_panel()
    if not offer then return end
    local ok, problem = update.start(SCRIPT, offer.version)
    unreal.log("update to " .. offer.version .. ": " .. (ok and "started" or tostring(problem)))
    ui.add(window, ok and "The update runs in its own window. Restart Palworld when it is done."
        or "Could not start the update: " .. tostring(problem), ok and "good" or "problem")
end

local function on_tick()
    tick = tick + 1
    while inbox[1] do read(table.remove(inbox, 1)) end
    if tick % HELLO_TICKS == 0 then say_hello() end
    if offer and not offer.shown and tick % OFFER_TICKS == 0 then show_offer() end
    ui.tick()
end

local function receive(from_host)
    return function(controller, text) inbox[#inbox + 1] = { controller = controller, text = text, from_host = from_host } end
end

local linked, trouble = pcall(link.watch, receive(false), receive(true))
if not linked then unreal.log("can't compare versions: " .. tostring(trouble)) end

ui.start({ command = function(command, window) if command == "install" then install(window) end end })

LoopInGameThreadWithDelay(TICK_MS, function()
    local ok, problem = pcall(on_tick)
    if not ok then unreal.log("tick failed: " .. tostring(problem)) end
end)

unreal.log("loaded " .. VERSION)
