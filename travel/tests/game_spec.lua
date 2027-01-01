-- Loads the real game.lua against stub objects shaped like the Palworld headers.
local function name(s) return { ToString = function() return s end } end
local function obj(t) t.IsValid = function() return true end return t end
local function id(n) return { A = n, B = 0, C = 0, D = -1 } end
local function at(x, y) return { X = x, Y = y, Z = 0 } end
local travelled, hooks = {}, {}
local function location(kind, n, x, y, extra)
    local l = obj(extra or {})
    l.GetType = function() return kind end
    l.GetLocationId = function() return id(n) end
    l.GetLocation = function() return at(x, y) end
    l.IsEnableFastTravel = function() return not l.closed end
    l.InvokeFastTravel = function() travelled[#travelled + 1] = n end
    return l
end
local map = {
    location(4, 11, 100000, 0, { IsSameGuildWithPlayer = function(_, uid) return uid.A == 5 end, GetBaseCampId = function() return id(1) end }),
    location(4, 12, 0, 0, { IsSameGuildWithPlayer = function() return false end, GetBaseCampId = function() return id(2) end }),
    location(3, 21, 0, -42000, { FastTravelPointID = name("FTPoint11") }),
    location(3, 22, 0, 0, { FastTravelPointID = name("FTPoint99"), closed = true }),
    location(9, 31, 0, 0),
    location(13, 41, 700, 800, { GetOwnerPlayerUId = function() return id(5) end }),
    location(13, 42, 1, 1, { GetOwnerPlayerUId = function() return id(6) end }),
}
local character = obj({ K2_GetActorLocation = function() return at(0, 0) end, bIsBattleMode = false })
local state = obj({ PlayerUId = id(5), IsPlayerDying = function() return false end, IsInStage = function() return false end })
local controller = obj({ IsLocalPlayerController = function() return true end, PlayerState = state,
    GetDefaultPlayerCharacter = function() return character end, IsRiding = function() return false end })
local base = obj({ GetId = function() return id(1) end, GetBaseCampName = function() return name(BASE_NAME or "") end })
local libraries = {
    PalUtility = obj({ GetLocationManager = function() return obj({ GetLocationMap = function() return MAP or map end }) end,
        GetBaseCampManager = function() return obj({ GetInRangedBaseCamp = function() return INSIDE and base or nil end }) end }),
    PalMasterDataTablesUtility = obj({ GetLocalizedText = function(_, _, category, text)
        assert(category == 25) return name(text == "FTPoint11" and "Sand Dunes Entrance" or "") end }),
}
StaticFindObject = function(path) return libraries[path:match("Default__(.+)$")] end
FindAllOf = function(class) return class == "PalPlayerController" and { controller } or { base } end
FName = function(s) return s end
RegisterHook = function(path, f) hooks[path:match("[^:]+$")] = f end
package.loaded.game = nil
local G = require("game")
local T = {}

function T.lists_own_bases_and_points()
    local bases, points = G.places(G.player())
    assert(#bases == 1 and bases[1].id == G.guid_key(id(1)) and bases[1].location_id == G.guid_key(id(11)))
    assert(bases[1].detail == "1.0 km N" and bases[1].name == "" and bases[1].metres == 1000)
    BASE_NAME = "新規生成拠点テンプレート名1(仮)"
    assert(G.places(G.player())[1].name == "", "the placeholder is not a name")
    BASE_NAME = "Ranch"
    assert(G.places(G.player())[1].name == "Ranch")
    assert(#points == 2 and points[1].name == "Sand Dunes Entrance" and points[1].detail == "420 m W" and points[1].open)
    assert(points[2].name == "FTPoint99" and not points[2].open)
end
function T.reads_maps_that_need_foreach()
    MAP = { ForEach = function(_, f) for i, l in ipairs(map) do f(i, l) end end }
    MAP = setmetatable({}, { __index = MAP })
    local real = type
    type = function(v) return v == MAP and "userdata" or real(v) end
    local ok, bases, points = pcall(G.places, G.player())
    type, MAP = real, nil
    assert(ok and #bases == 1 and #points == 2, bases)
end
function T.current_base_follows_the_player()
    INSIDE = true assert(G.current_base(G.player()) == G.guid_key(id(1)))
    INSIDE = false assert(G.current_base(G.player()) == nil)
end
function T.other_players_come_with_their_last_position()
    local function other(n, text, x, in_stage)
        return obj({ PlayerUId = id(n), GetPlayerName = function() return name(text) end, CachedPlayerLocation = at(x, 7), IsInStage = function() return in_stage == true end })
    end
    local all = { other(5, "Me", 1), other(8, "Zoe", 300), other(7, "Ann", 200), other(6, "Deep", 9, true), other(0, "Joining", 0), { IsValid = function() return false end } }
    all[5].PlayerUId = { A = 0, B = 0, C = 0, D = 0 }
    character.GetWorld = function() return { GameState = { PlayerArray = { ForEach = function(_, f) for i, s in ipairs(all) do f(i, s) end end } } } end
    local others = G.other_players(G.player())
    assert(#others == 2 and others[1].name == "Ann" and others[1].x == 200 and others[1].y == 7 and others[2].name == "Zoe")
end
function T.only_the_players_own_bag_counts()
    local found = G.dropped(G.player())
    assert(#found == 1 and found[1].name == "Your bag" and found[1].x == 700 and found[1].y == 800)
end
function T.travel_only_to_open_places()
    assert(G.travel(G.player(), G.guid_key(id(11))) and travelled[1] == 11)
    assert(not G.travel(G.player(), G.guid_key(id(22))) and not G.travel(G.player(), G.guid_key(id(31))) and not G.travel(G.player(), "X"))
    assert(#travelled == 1)
end
function T.blocked_states()
    local p = G.player()
    assert(G.blocked(p) == nil)
    character.bIsBattleMode = true assert(G.blocked(p):find("fight")) character.bIsBattleMode = false
    controller.IsRiding = function() return true end
    assert(G.blocked(p):find("Pal")) controller.IsRiding = function() return false end
end
function T.chat_from_this_pc_is_heard_and_answered_by_the_host()
    local heard, said = {}, {}
    G.watch_chat(function(text) heard[#heard + 1] = text end)
    hooks.EnterChat_Receive(controller, name("!base Ore"))
    hooks.EnterChat_Receive({ IsLocalPlayerController = function() return false end }, name("!base No"))
    assert(#heard == 1 and heard[1] == "!base Ore")
    controller.HasAuthority = function() return true end
    hooks.BroadcastChatMessage({}, { SenderPlayerUId = id(5), Message = name("!base Ore") })
    assert(#heard == 1, "the host heard it already")
    controller.HasAuthority = function() return false end
    hooks.BroadcastChatMessage({}, { SenderPlayerUId = id(6), Message = name("!base Theirs") })
    hooks.BroadcastChatMessage({}, { SenderPlayerUId = id(5), Message = name("!base Mine") })
    hooks.BroadcastChatMessage({}, {})
    assert(#heard == 2 and heard[2] == "!base Mine")
    libraries.PalUtility.SendSystemToPlayerChat = function(_, _, text, to) said[#said + 1] = text .. to[1].A end
    controller.HasAuthority = function() return true end assert(G.tell(G.player(), "Hi"))
    controller.HasAuthority = function() return false end assert(not G.tell(G.player(), "Hi"))
    assert(#said == 1 and said[1] == "[Travel] Hi5")
end
function T.hooks_report_the_destination()
    local seen = {}
    G.watch_travel(function(location_id, source) seen[#seen + 1] = source .. location_id end)
    hooks.InvokeFastTravel(map[3]) hooks.RequestFastTravel_ToServer(controller, id(21))
    hooks.RequestFastTravel_ToServer({ IsLocalPlayerController = function() return false end }, id(21))
    hooks.InvokeFastTravel({})
    assert(#seen == 2 and seen[1] == "InvokeFastTravel" .. G.guid_key(id(21)) and seen[2] == "RequestFastTravel_ToServer" .. G.guid_key(id(21)))
end
return T
