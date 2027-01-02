-- Makes the Ring of Mercy cover burn, poison and summoned Pals, and turns it on and off without taking it off.
local config = require("config")
local game = require("game")
local hud = require("hud")
local link = require("link")("mercy1:")
local ui = require("ui")
local unreal = require("unreal")
local wire = require("wire")

local TICK_MS = 50
local APPLY_TICKS = 10
local ASK_TICKS, ASK_TRIES = 100, 10
local STATES = {    -- what the player sees: { on the screen, on the button, color }
    none = { nil, "Mercy: no ring", "dim" },
    on = { "Mercy: ON", "Mercy: ON", "good" },
    alone = { "Mercy: ON (not your Pals)", "Mercy: ON", "extra" },
    off = { "Mercy: OFF", "Mercy: OFF", "missing" },
    stuck = { "Mercy: can't turn off", "Mercy: stuck", "problem" },
    unlinked = { nil, "Mercy: host only", "dim" },    -- the host doesn't have this mod
}

local tick = 0
local inbox = {}                 -- { controller, text, from_host }, handled on the next tick
local players = {}               -- on the host: { controller, on, granted, state } of everyone with the mod
local on = true                  -- what the player of this PC wants
local state = "none"
local asked = { tries = 0 }      -- on a PC that joined: { controller, tries, answered }
local button_state

local function player_of(controller)
    local address = controller:GetAddress()
    for _, player in ipairs(players) do
        if unreal.valid(player.controller) and player.controller:GetAddress() == address then return player end
    end
    players[#players + 1] = { controller = controller, on = true, granted = {} }
    return players[#players]
end

local function apply(player, tell)
    local ok, found = pcall(game.apply, player)
    if not ok then
        if player.problem ~= found then unreal.log("could not check the ring: " .. tostring(found)) end
        player.problem = found
        return
    end
    if found ~= player.state then unreal.log("the ring of a player is now: " .. found) end
    if player.controller:IsLocalPlayerController() then
        state = found
    elseif found ~= player.state or tell then
        link.send_to_player(player.controller, wire.encode({ type = "state", state = found }))
    end
    player.state = found
end

local function apply_all()
    for i = #players, 1, -1 do
        if unreal.valid(players[i].controller) then
            apply(players[i])
        else
            game.forget(players[i])
            table.remove(players, i)
        end
    end
    game.forget_old_hits()
end

local function send_wish(controller) link.send_to_host(controller, wire.encode({ type = "set", on = on })) end

-- Tells the host what this player wants until it answers.
local function ask_host(controller)
    if not unreal.valid(asked.controller) then asked, state = { controller = controller, tries = 0 }, "none" end
    if asked.answered or asked.tries >= ASK_TRIES or not link.can_send(controller) then return end
    asked.tries = asked.tries + 1
    send_wish(controller)
    if asked.tries == ASK_TRIES then
        state = "unlinked"
        unreal.log("the host's mod doesn't answer")
    end
end

local function read(message)
    local content = wire.decode(message.text)
    if type(content) ~= "table" or not unreal.valid(message.controller) then return end
    if message.from_host then
        if content.type == "state" and STATES[content.state] then asked.answered, state = true, content.state end
    elseif content.type == "set" and type(content.on) == "boolean" then
        local player = player_of(message.controller)
        player.on = content.on
        apply(player, true)
    end
end

local function toggle()
    local controller = unreal.local_controller()
    if not controller then return end
    on = not on
    if unreal.is_host(controller) then
        local player = player_of(controller)
        player.on = on
        apply(player)
    elseif link.can_send(controller) then
        send_wish(controller)
    end
end

local function show(controller)
    local texts = STATES[state]
    if button_state ~= state then
        button_state = state
        ui.set_label("toggle", texts[2], texts[3])
    end
    local spot = config.indicator
    local text = spot.enabled and not controller.bShowMouseCursor and texts[1] or nil
    hud.show(controller, text and text .. "  [" .. config.key .. "]", texts[3], spot.x, spot.y)
end

local function on_tick()
    tick = tick + 1
    while inbox[1] do read(table.remove(inbox, 1)) end
    ui.tick()
    if tick % APPLY_TICKS ~= 0 then return end
    local controller = unreal.local_controller()
    if not controller then return end
    if unreal.is_host(controller) then
        player_of(controller).on = on
        apply_all()
    elseif tick % ASK_TICKS == 0 then
        ask_host(controller)
    end
    show(controller)
end

local function receive(from_host)
    return function(controller, text) inbox[#inbox + 1] = { controller = controller, text = text, from_host = from_host } end
end

local last_problem
local function guarded(run)
    return function()
        local ok, problem = pcall(run)
        if not ok and problem ~= last_problem then unreal.log("failed: " .. tostring(problem)) end
        last_problem = problem
    end
end

for what, start in pairs({ ["talk to other PCs"] = function() link.watch(receive(false), receive(true)) end,
    ["limit burn damage"] = game.watch_damage }) do
    local ok, problem = pcall(start)
    if not ok then unreal.log("can't " .. what .. ": " .. tostring(problem)) end
end

local toggle_wanted = false
ui.start({ command = function(command) if command == "toggle" then toggle_wanted = true end end })
RegisterKeyBind(assert(Key[config.key], "unknown key " .. config.key), function() toggle_wanted = true end)

local guarded_toggle, guarded_tick = guarded(toggle), guarded(on_tick)
LoopInGameThreadWithDelay(TICK_MS, function()
    if toggle_wanted then
        toggle_wanted = false
        guarded_toggle()
    end
    guarded_tick()
end)

unreal.log("loaded " .. require("version"))
