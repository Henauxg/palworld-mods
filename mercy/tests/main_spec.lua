-- Runs the real mod on a host and on a PC that joined, with a stand-in for the game's rules.
local S = require("windows_stub")
local wire = require("wire")
local function boot(host)
    local w = { to_host = {}, to_player = {}, shown = {}, ring = true }
    local function controller(at, authority)
        return { at = at, alive = true, IsValid = function(c) return c.alive end, HasAuthority = function() return authority end,
            GetAddress = function() return at end, IsLocalPlayerController = function() return at == 1 end }
    end
    for _, name in ipairs({ "link", "config", "defaults", "game", "hud" }) do package.loaded[name] = nil end
    package.loaded.link = function(mark)
        assert(mark == "mercy1:")
        return { can_send = function() return true end,
            send_to_host = function(_, text) w.to_host[#w.to_host + 1] = wire.decode(text) end,
            send_to_player = function(c, text) w.to_player[#w.to_player + 1] = { c = c, content = wire.decode(text) } end,
            watch = function(on_host, on_player) w.on_host, w.on_player = on_host, on_player end }
    end
    package.loaded.game = { watch_damage = function() end, forget = function(p) w.forgotten = p end, forget_old_hits = function() end,
        controllers = function() return w.friend.alive and { w.me, w.friend } or { w.me } end, set_rings = function() w.set = true end,
        apply = function(p) assert(w.set) return not w.ring and "none" or p.on and "on" or "off" end }
    package.loaded.hud = { show = function(_, text, style) w.text, w.style = text, style end }
    Key = setmetatable({}, { __index = function(_, k) return k end })
    RegisterKeyBind = function(key, f) assert(key == "F3") w.press = f end
    local tick
    LoopInGameThreadWithDelay = function(_, f) tick = f end
    local _, _, _, s = S.boot()
    w.me, w.friend, w.s = controller(1, host), controller(2, true), s
    require("unreal").local_controller = function() return w.me end
    dofile(SCRIPTS .. "/main.lua")
    function w.run(n) for _ = 1, n or 30 do tick() end end
    function w.hear(c, content) (host and w.on_host or w.on_player)(c, wire.encode(content)) w.run() end
    return w
end
local function label(root)
    local found
    S.walk(root, function(c) if c.own:find("_label_") then found = c end end)
    return found
end
local T = {}
function T.the_key_and_the_button_switch_it()
    local w = boot(true)
    w.run() assert(w.text == "Mercy: ON  [F3]" and w.style == "good")
    local root = S.open("WBP_InventoryEquipment_C", w.run)
    assert(label(root).text == "Mercy: ON")
    w.press() w.run() assert(w.text == "Mercy: OFF  [F3]" and label(root).text == "Mercy: OFF" and label(root).color.G == 0.4)
    S.click(S.buttons(root).toggle) w.run() assert(w.text == "Mercy: ON  [F3]" and label(root).text == "Mercy: ON")
    w.me.bShowMouseCursor = true w.run() assert(w.text == nil, "hidden in menus")
    w.me.bShowMouseCursor = false w.ring = false w.run() assert(w.text == nil and label(root).text == "Mercy: no ring")
    local later = S.open("WBP_InventoryEquipment_C", w.run) assert(label(later).text == "Mercy: no ring" and label(later).color.R == 0.4)
end
function T.each_player_has_their_own_switch()
    local w = boot(true)
    w.run() assert(#w.to_player == 0, "a player without the mod gets no messages")
    w.hear(w.friend, { type = "set", on = false })
    assert(#w.to_player == 1 and w.to_player[1].c == w.friend and w.to_player[1].content.state == "off" and w.text:find("ON"))
    w.ring = false w.run() assert(w.to_player[#w.to_player].content.state == "none")
    local sent = #w.to_player w.run(100) assert(#w.to_player == sent, "only changes")
    w.hear(w.friend, { type = "set", on = false }) assert(#w.to_player == sent + 1, "a question always gets an answer")
    w.friend.alive = false w.run() assert(w.forgotten.controller == w.friend)
    w.on_host(w.me, "nonsense") w.on_host(w.me, wire.encode({ type = "set", on = "x" })) w.run()
end
function T.a_pc_that_joined_asks_the_host()
    local w = boot(false)
    w.run(300) assert(#w.to_host > 1 and w.to_host[1].on == true and w.text == nil)
    w.hear(w.me, { type = "state", state = "on" }) assert(w.text == "Mercy: ON  [F3]")
    local sent = #w.to_host w.run(500) assert(#w.to_host == sent)
    w.press() w.run() assert(w.to_host[#w.to_host].on == false and w.text:find("ON"), "shows what the host says")
    w.hear(w.me, { type = "state", state = "off" }) assert(w.text:find("OFF"))
    w.hear(w.me, { type = "state", state = "broken" }) assert(w.text:find("OFF"))
    w = boot(false) w.run(2000) assert(#w.to_host == 10)
    local root = S.open("WBP_InventoryEquipment_C", w.run) assert(label(root).text == "Mercy: host only")
end
return T
