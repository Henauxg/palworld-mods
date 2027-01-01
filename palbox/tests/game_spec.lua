-- Runs the real game.lua against stub objects shaped like the Palworld headers.
local function name(s) return { ToString = function() return s end } end
local function obj(t) t.IsValid = function() return true end return t end
local controller = obj({ IsLocalPlayerController = function() return true end, PlayerState = obj({}), Pawn = obj({}) })
local utility = obj({})
FindAllOf = function(class) return class == "PalPlayerController" and { controller } or {} end
StaticFindObject = function(path) return path:find("PalUtility") and utility or nil end
FName = function(s) return s end
local G = require("game")
local T = {}
function T.palbox_is_read_in_parts()
    local function pal(index, species, nick, level) return obj({ IsEmpty = function() return not species end,
        GetHandle = function() return obj({ TryGetIndividualParameter = function() return obj({
            GetWorkSuitabilityRankWithCharacterRank = function(_, work) return work == 8 and 3 or 0 end,
            SaveParameter = { CharacterID = name(species), NickName = name(nick), Level = level, Gender = 2 } }) end }) end }) end
    local slots = { pal(0, "Anubis", "Bob", 40), pal(1), pal(2, "Lamball", "", 3), pal(3, "Odd", "", 1) }
    utility.GetDatabaseCharacterParameter = function() return { GetLocalizedCharacterName = function(_, c, out) out.OutText = name(c == "Lamball" and "Lamball!" or c == "Anubis" and "Anubis" or "") end } end
    local asked
    controller.PlayerState.GetPalStorage = function() return obj({ SlotNumInPage = 2, TargetContainer = obj({ Num = function() return 4 end, Get = function(_, i) return slots[i + 1] end }) }) end
    controller.PlayerState.RequestForceSyncPalBoxSlot_ToServer = function(_, on) asked = on end
    local p = G.player()
    local reader = G.palbox_reader(p)
    assert(not G.read_palbox(reader, 3) and G.read_palbox(reader, 3) and #reader.pals == 3)
    local first, second, third = table.unpack(reader.pals)
    assert(first.species == "Anubis" and first.nickname == "Bob" and first.level == 40 and first.gender == 2 and G.work_rank(first, 8) == 3)
    assert(second.species == "Lamball!" and second.page == 1 and second.position == 0 and third.species == "Odd" and third.position == 1)
    G.sync_palbox(p, true) assert(asked == true)
    for i, slot in pairs(slots) do slot.GetAddress = function() return 100 + i end end
    local real, find, calls, seen, known, asks_slot = FindAllOf, StaticFindObject, {}, {}, nil, true
    local PATH = "/Engine/Transient.X"
    local parameters = {}
    for i, slot in pairs(slots) do
        parameters[i] = obj({ GetAddress = function() return 200 + i end })
        slot.GetHandle = function() return obj({ TryGetIndividualParameter = function() return parameters[i] end }) end
    end
    local buttons, lists = {}, {}
    local function button(name, shows)
        buttons[#buttons + 1] = obj({ GetFullName = function() return "WBP " .. name end, SetRenderOpacity = function(_, o) seen[name] = o end,
            GetTargetSlot = function(_, out) if asks_slot then out.TargetSlot = slots[shows] end end,
            GetIndividualParameter = function(_, out) assert(name ~= "/Game/Template") out.IndividualParameter = parameters[shows] end })
        known = known or {} known[name] = buttons[#buttons]
    end
    button("/Game/Template", 4) button("/Engine/Transient.A", 3) button("/Engine/Transient.B", 4) button("/Engine/Transient.Party", 1)
    local function list(shown, path)
        return obj({ GetFullName = function() return "WBP " .. (path or PATH) end, IsVisible = function() return shown end,
            SetPagePalBoxList = function(_, to) calls[#calls + 1] = "page " .. to end,
            WBP_BoxPalListBase = { LastSelectedPageNum = 1, SetCurrentPageNum_WithoutEvent = function(_, to) calls[#calls + 1] = "title " .. to end } })
    end
    FindAllOf = function(class) return class == "WBP_BoxPalList_C" and lists or buttons end
    StaticFindObject = function(path) if known[path] then return known[path] end return path ~= PATH and find(path) or nil end
    lists = { list(true, "/Game/Template"), list(false) }
    assert(not G.open_palbox_page(second) and G.palbox_page() == nil and #calls == 0)
    lists = { list(false), list(true) }
    assert(G.open_palbox_page(second) and G.palbox_page() == 1 and table.concat(calls, ",") == "page 1,title 1")
    for _, works in ipairs({ true, false }) do
        asks_slot, seen = works, {}
        assert(G.mark_pal(second) and seen["/Engine/Transient.B"] < 0.5)
        assert(not seen["/Engine/Transient.A"] and not seen["/Engine/Transient.Party"], "only other Pals of the page fade")
        G.unmark_pals() assert(seen["/Engine/Transient.B"] == 1)
    end
    seen = {} table.remove(buttons, 2)
    assert(not G.mark_pal(second) and not next(seen), "the page with the Pal is not there yet")
    known[PATH], lists = list(true), nil
    assert(G.palbox_page() == 1, "found without searching again")
    FindAllOf, StaticFindObject = real, find
end
return T
