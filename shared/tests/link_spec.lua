local function obj(t) t.IsValid = function() return true end return t end
local hooks, sent = {}, {}
RegisterHook = function(path, f) hooks[path:match("([^:]+)$")] = f end
local link = require("link")
local T = {}
function T.each_mod_only_hears_its_own_mark()
    local host_side, own = obj({ HasAuthority = function() return true end }), obj({ IsLocalPlayerController = function() return true end })
    local heard = {}
    link("a1:").watch(function(c, t) assert(c == host_side) heard[#heard + 1] = "host " .. t end,
        function(c, t) assert(c == own) heard[#heard + 1] = "player " .. t end)
    local function text(t) return { ToString = function() return t end } end
    local function from_player(t)
        hooks.RequestChangeCustomName_ToServer({ GetOwner = function() return { GetOwner = function() return host_side end } end }, {}, text(t))
    end
    from_player("a1:hello") from_player("b1:hello") from_player("My chest")
    hooks.Debug_ReceiveLogTreasureBoxLocalPlayerAround_ToRequestPlayer({ GetOwner = function() return own end }, text("a1:hi"))
    assert(table.concat(heard, "|") == "host hello|player hi", table.concat(heard, "|"))
end
function T.texts_get_the_mark()
    local c = obj({ Transmitter = obj({ GetMapObject = function() return obj({ RequestChangeCustomName_ToServer = function(_, id, t) sent[#sent + 1] = id.A .. t end }) end,
        Debug_ReceiveLogTreasureBoxLocalPlayerAround_ToRequestPlayer = function(_, t) sent[#sent + 1] = t end }) })
    local L = link("a1:")
    assert(L.can_send(c) and not L.can_send({}))
    L.send_to_host(c, "x") L.send_to_player(c, "y")
    assert(sent[1] == "0a1:x" and sent[2] == "a1:y")
end
return T
