local S = require("store")
local T = {}
local function list(t) return table.concat(t, ",") end

function T.remember_moves_to_the_front()
    local recent = { "a", "b", "c" }
    assert(S.remember(recent, "c") and list(recent) == "c,a,b")
    assert(not S.remember(recent, "c"))
    assert(S.remember(recent, "d") and list(recent) == "d,c,a,b")
    for i = 1, 80 do S.remember(recent, "p" .. i) end
    assert(#recent == 50 and recent[1] == "p80")
end
function T.toggle_adds_and_removes()
    local ids = { "a", "b" }
    S.toggle(ids, "c") S.toggle(ids, "a")
    assert(list(ids) == "b,c")
end
function T.names_skip_used_numbers_and_game_names()
    local names = { AA = "Base 1", BB = "Mine" }
    local bases = { { id = "AA", name = "" }, { id = "BB", name = "" }, { id = "CC", name = "" }, { id = "DD", name = "Ranch" }, { id = "EE", name = "" } }
    assert(S.name_bases(names, bases) and names.CC == "Base 2" and names.EE == "Base 3" and names.DD == nil and names.BB == "Mine")
    assert(not S.name_bases(names, bases))
end
function T.files_round_trip()
    local path = os.tmpname()
    S.save_names(path, { AB12 = "North = ore", CD = "Base 2" })
    local names = S.load_names(path)
    assert(names.AB12 == "North = ore" and names.CD == "Base 2")
    S.save_ids(path, { "FTPoint1", "FTPoint2" })
    assert(list(S.load_ids(path)) == "FTPoint1,FTPoint2")
    os.remove(path)
    assert(#S.load_ids(path) == 0 and next(S.load_names(path)) == nil)
end
return T
