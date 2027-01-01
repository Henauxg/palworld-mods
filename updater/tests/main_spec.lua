-- Runs the real mod on a host and on a PC that joined, with the stand-in windows.
local S = require("windows_stub")
local wire = require("wire")
local function boot(version, host)
    local w = { sent = {}, ran = {} }
    local controller = { IsValid = function() return true end, HasAuthority = function() return host end }
    for _, name in ipairs({ "link", "update", "version" }) do package.loaded[name] = nil end
    package.loaded.version = version
    package.loaded.link = function(mark)
        assert(mark == "mods1:")
        local function send(_, text) w.sent[#w.sent + 1] = text end
        return { can_send = function() return not w.joining end, send_to_host = send, send_to_player = send,
            watch = function(on_host, on_player) w.on_host, w.on_player = on_host, on_player end }
    end
    local tick
    LoopInGameThreadWithDelay = function(_, f) tick = f end
    local _, _, _, s = S.boot()
    require("unreal").local_controller = function() return controller end
    os.execute = function(command) w.ran[#w.ran + 1] = command return true end
    dofile(SCRIPTS .. "/main.lua")
    w.s, w.controller = s, controller
    function w.run(n) for _ = 1, n or 120 do tick() end end
    function w.hear(other) (host and w.on_host or w.on_player)(controller, wire.encode({ type = "hello", version = other })) w.run() end
    function w.open(class) return S.open(class or "WBP_InventoryEquipment_C", w.run) end
    return w
end
local function texts(root)
    local t = {}
    S.walk(root, function(c) if c.class == "TextBlock" and c.text ~= "" then t[#t + 1] = c.text end end)
    return table.concat(t, "|")
end
local T = {}
function T.a_pc_that_joined_asks_until_the_host_answers()
    local w = boot("1.4.0", false)
    w.joining = true w.run(300) assert(#w.sent == 0)
    w.joining = false w.run(300) assert(#w.sent == 3 and wire.decode(w.sent[1]).version == "1.4.0")
    w.hear("1.4.0") local asked = #w.sent w.run(2000) assert(#w.sent == asked)
    w = boot("1.4.0", false) w.run(5000) assert(#w.sent == 10, "gives up")
    w = boot("1.4.0", true) w.run(500) assert(#w.sent == 0)
    w.hear("1.4.0") assert(#w.sent == 1, "the host answers")
end
function T.the_older_side_is_asked_once_and_can_update()
    for _, host in ipairs({ true, false }) do
        local w = boot("1.3.0", host)
        local root = w.open()
        assert(root.children[1].visibility == 1, "nothing shows without an offer")
        w.hear("1.4.0")
        assert(#root.children == 2 and texts(root.children[2]):find("Update to 1.4.0?", 1, true), texts(root))
        S.click(S.side_button(root, "install")) w.run()
        assert(#root.children == 1 and #w.ran == 1 and w.ran[1]:find("-Version 1.4.0", 1, true))
        assert(S.answer(root):find("The update runs") and root.children[1].visibility == 3)
        w.hear("1.4.0") assert(#root.children == 1, "asked once")
    end
end
function T.not_now_closes_it_and_the_newer_side_is_not_asked()
    local w = boot("1.3.0", true)
    w.hear("1.4.0")
    local root = w.open("WBP_ItemChest_C") w.run()
    S.click(S.side_button(root, "close")) w.run()
    assert(#root.children == 1 and #w.ran == 0)
    w = boot("1.5.0", true) root = w.open() w.hear("1.4.0") assert(#root.children == 1)
    w.on_host(w.controller, "nonsense") w.hear("1.6.0 & calc") assert(#root.children == 1)
end
return T
