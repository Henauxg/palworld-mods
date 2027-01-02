-- Loads the real game.lua against stub objects shaped like the Palworld headers.
package.loaded.game = nil
local function name(s) return { ToString = function() return s end } end
local function obj(t) t.IsValid = function() return true end return t end
local function id(n) return { A = n, B = 0, C = 0, D = -1 } end
local function item_slot(item, count, max)
    return obj({ ItemId = { StaticId = name(item or "None") }, GetStackCount = function() return count end,
        IsEmpty = function() return count == 0 end, GetMaxStack = function() return max or 100 end })
end
local function container(n, slots, mode, allowed, off)
    return obj({ GetId = function() return { ID = id(n) } end, Num = function() return #slots end,
        Get = function(_, i) return slots[i + 1] end,
        GetFilterSettings = function() return { ActiveMode = mode, IndividualAllowedItemStaticIds = allowed,
            CategoryFilterPreference = { FilterOffList = off } } end })
end
local sent, component = {}, obj({ SlotNum = 10 })
local bag = container(7, { item_slot("Wood", 5), item_slot(nil, 0) }, 0, {}, {})
local chest_box = container(8, { item_slot("Stone", 3) }, 0, {}, { name("Food") })
local model = obj({ GetBaseCampIdBelongTo = function() return id(1) end, GetModelInstanceId = function() return id(2) end,
    GetInstanceId = function() return id(3) end, IsLockedPrivateByNot = function() return false end,
    GetItemContainerModule = function() return { GetContainer = function() return chest_box end } end })
local chat = {}
local utility = obj({
    SendSystemToPlayerChat = function(_, _, text, to) chat[#chat + 1] = { text = text, to = to } end,
    GetItemContainerManager = function() return { GetContainer = function(_, c) return c.ID.A == 7 and bag end } end,
    GetMapObjectManager = function() return { FindModel = function() return obj({ GetCustomName = function() return name("ore [D]") end }) end } end,
    GetBaseCampManager = function() return { GetInRangedBaseCamp = function() return obj({ GetId = function() return id(1) end,
        GetGroupIdBelongTo = function() return id(9) end }) end } end,
    GetGuildByPlayerUId = function() return { ID = id(GUILD or 9) } end,
})
local items = obj({ GetItemFilterPreferenceIdsForStaticItems = function(_, _, ids) return { name("Cat" .. ids[1]) } end })
FName = function(s) return s end
local unloaded, loads = false, 0
LoadAsset = function() loads = loads + 1 unloaded = false end
local ui = obj({ GetItemName = function(_, _, item, out) out.outName = name(item == "Wood" and "Bois" or "") end })
local windows = {}
local players, searches = {}, 0
FindAllOf = function(class)
    if class == "PalPlayerController" then searches = searches + 1 return players end
    return class == "WBP_ItemChest_C" and windows or { model }
end
StaticFindObject = function(path)
    if path:find("PalUIUtility") then return ui end
    if path:find("PalUtility") then return utility elseif path:find("PalItemUtility") then return items end
    if path:find("BP_BuildObject_ItemChest_C:", 1, true) and not unloaded then return component end
end
local G = require("game")
local controller = obj({ IsLocalPlayerController = function() return not REMOTE end, PlayerState = obj({ PlayerUId = id(5), GetPlayerName = function() return name("Alex") end, GetInventoryData = function()
    return { MyInventoryInfo = { CommonContainerId = { ID = id(7) } } } end }),
    Pawn = obj({ GetWorld = function() return { GameState = { PlayerArray = PLAYERS } } end, K2_GetActorLocation = function() return { X = 0, Y = 0, Z = 0 } end }),
    Transmitter = { GetItem = function() return { RequestMove_ToServer = function(_, ...) sent[#sent + 1] = { ... } end } end } })
local T = {}
function T.reads_bag_and_chest()
    local p = G.player(controller)
    local slots = G.bag(p)
    assert(#slots == 2 and slots[1].item == "Wood" and slots[1].count == 5 and slots[2].item == nil)
    local chest = G.chests(p.pawn)[1]
    assert(chest.name == "ore [D]" and chest.base == G.base_of(p) and G.open(chest))
    assert(chest.off.Food and not chest.individual and chest.slots[1].item == "Stone")
end
function T.machines_only_show_what_they_made()
    local find = FindAllOf
    local function machine(fields)
        for _, get in ipairs({ "GetBaseCampIdBelongTo", "GetModelInstanceId", "GetInstanceId" }) do fields[get] = model[get] end
        return obj(fields)
    end
    local shared = container(20, { item_slot("Ore", 9), item_slot("Ingot", 4) })
    local bench = machine({ GetItemContainerModule = function() return { GetContainer = function() return shared end } end,
        GetSlotIndexProductOut = function() return OUT or 1 end })
    local crusher = machine({ GetOutputContainer = function() return container(21, { item_slot("Sand", 2), item_slot(nil, 0) }) end })
    FindAllOf = function(class)
        return class == "PalMapObjectConvertItemModel" and { bench } or class == "PalMapObjectRecyclerModel" and { crusher } or nil
    end
    local found = {}
    for _, m in ipairs(G.machines({})) do found[m.class] = m end
    FindAllOf = find
    local one, two = found.PalMapObjectConvertItemModel, found.PalMapObjectRecyclerModel
    assert(G.open_machine(one) and #one.slots == 1 and one.slots[1].item == "Ingot" and one.slots[1].index == 1 and one.slots[1].container.A == 20)
    assert(G.open_machine(two) and #two.slots == 2 and two.slots[1].item == "Sand")
    OUT = -1 assert(not G.open_machine(one)) OUT = nil
    bench.IsValid = function() return false end assert(not G.open_machine(one) and #one.slots == 0)
end
function T.other_guild_base_is_refused()
    GUILD = 4
    local base = G.base_of(G.player(controller))
    GUILD = nil
    assert(base == nil)
end
function T.move_rechecks_slots()
    local p = G.player(controller)
    local slots, chest = G.bag(p), G.chests(p.pawn)[1]
    G.open(chest)
    assert(not G.move(controller, { from = slots[1], to = chest.slots[1], item = "Wood", count = 5 }))
    assert(not G.move(controller, { from = slots[1], to = slots[2], item = "Wood", count = 6 }))
    assert(#sent == 0 and G.move(controller, { from = slots[1], to = slots[2], item = "Wood", count = 4 }))
    local to, froms = sent[1][2], sent[1][3]
    assert(to.ContainerId.ID.A == 7 and to.SlotIndex == 1 and froms[1].Num == 4 and froms[1].SlotId.SlotIndex == 0)
end
function T.finds_own_player_once_per_world()
    local alive = true
    local first = { IsValid = function() return alive end, IsLocalPlayerController = function() return true end }
    local friend = obj({ IsLocalPlayerController = function() return false end })
    players = { friend, first }
    assert(G.local_controller() == first and G.local_controller() == first and searches == 1)
    alive, players = false, { friend, controller }
    assert(G.local_controller() == controller and searches == 2)
end
function T.categories()
    assert(G.categories_of({}, "Wood")[1] == "CatWood")
end
function T.resizes_loaded_blueprints_without_loading_any()
    component.SlotNum, unloaded, loads = 10, true, 0
    G.resize_chests({ ItemChest = 30, Gone = 5 })
    assert(component.SlotNum == 10 and loads == 0)
    unloaded = false
    G.resize_chests({ ItemChest = 30, Gone = 5 })
    assert(component.SlotNum == 30)
end
function T.item_names()
    assert(G.item_name({}, "Wood") == "Bois" and G.item_name({}, "Odd") == "Odd")
end
function T.open_window_gives_the_container()
    local function window(n, shown, active, by_id_only)
        return obj({ IsVisible = function() return shown end, IsActivated = function() return active end,
            TargetContainerId = { ID = id(by_id_only and n or 0) },
            WBP_IngameMenu_Chest = not by_id_only and { TargetContainer = container(n, {}, 0, {}, {}) } or nil })
    end
    local p = G.player(controller)
    local chest = G.chests(p.pawn)[1]
    G.open(chest)
    local function opened(...) windows = { ... } return G.open_container(p) == chest.container end
    assert(not opened())
    assert(opened(window(6, false, false), window(8, true, false)))
    assert(opened(window(8, true, true, true)))
    assert(opened(window(6, true, false), window(8, true, true)))
    assert(not opened(window(8, false, false)))
    windows = { window(6, true, true), window(8, true, true) }
    assert(G.open_container(p) == nil)
    windows = { window(8, true, true) }
    REMOTE = true
    local other = G.open_container(p)
    REMOTE = nil
    assert(other == nil)
end
function T.news_goes_to_the_other_players_only()
    local p = G.player(controller)
    assert(p.name == "Alex")
    PLAYERS = { obj({ PlayerUId = id(5) }) }
    G.tell_others(p, "x")
    assert(#chat == 0)
    PLAYERS = { obj({ PlayerUId = id(5) }), obj({ PlayerUId = id(6) }) }
    G.tell_others(p, "x")
    assert(#chat == 1 and #chat[1].to == 1 and chat[1].to[1].A == 6)
    G.tell(p, "a\nb")
    assert(chat[2].text == "[Stash] a\nb" and chat[2].to[1].A == 5)
end
function T.icon_comes_from_the_item_data()
    players, REMOTE = { controller }, false
    utility.GetItemIDManager = function(_, world)
        assert(world == controller)
        return { GetStaticItemData = function(_, item) return item == "Wood" and obj({ IconTexture = "wood.png" }) or nil end }
    end
    local shown
    local image = { SetBrushFromSoftTexture = function(_, icon) shown = icon end }
    G.set_icon(image, "Wood")
    assert(shown == "wood.png" and not pcall(G.set_icon, image, "Nothing"))
end
function T.container_of_matches_the_open_chest()
    local chest = G.chests(G.player(controller).pawn)[1]
    G.open(chest)
    assert(G.container_of(chest) == chest.container)
end
function T.renames_the_chest_by_its_own_id()
    local real, asked = controller.Transmitter, nil
    controller.Transmitter = { GetMapObject = function() return { RequestChangeCustomName_ToServer = function(_, chest_id, text) asked = chest_id.A .. text end } end }
    local p = G.player(controller)
    local chest = G.chests(p.pawn)[1]
    G.rename(controller, chest, "[S] Wood")
    controller.Transmitter = real
    assert(asked == "2[S] Wood" and G.name_of(p.pawn, chest) == "ore [D]")
    assert(G.longest_name(p.pawn) == 24)
    utility.GetGameSetting = function() return { MapObjectCustomNameMaxLength = 32 } end
    assert(G.longest_name(p.pawn) == 32)
end
function T.link_only_hears_its_own_messages()
    local hooks, heard = {}, {}
    RegisterHook = function(path, f) hooks[path:match("[^:]+$")] = f end
    G.watch_link(function(c, text) heard[#heard + 1] = "host " .. text end, function(c, text) heard[#heard + 1] = "player " .. text end)
    local real = controller.Transmitter
    local transmitter = { GetOwner = function() return controller end }
    local component = { GetOwner = function() return transmitter end }
    function component:RequestChangeCustomName_ToServer(chest_id, text) hooks.RequestChangeCustomName_ToServer(self, chest_id, name(text)) end
    function transmitter:GetMapObject() return component end
    function transmitter:Debug_ReceiveLogTreasureBoxLocalPlayerAround_ToRequestPlayer(text) hooks.Debug_ReceiveLogTreasureBoxLocalPlayerAround_ToRequestPlayer(self, name(text)) end
    controller.Transmitter, controller.HasAuthority, REMOTE = transmitter, function() return true end, false
    function transmitter:IsValid() return true end
    assert(not G.can_send({}) and not G.can_send(controller)) function component:IsValid() return true end assert(G.can_send(controller))
    G.send_to_host(controller, "a") G.send_to_player(controller, "b")
    G.rename(controller, G.chests(controller.Pawn)[1], "[S] Wood")
    REMOTE = true G.send_to_player(controller, "c") REMOTE = nil
    controller.Transmitter = real
    assert(table.concat(heard, "|") == "host a|player b", table.concat(heard, "|"))
end
function T.filter_requests_go_to_the_open_container()
    local calls = {}
    local real = controller.Transmitter
    controller.Transmitter = { GetItem = function() return setmetatable({}, { __index = function(_, request)
        return function(_, id, ...) assert(id.ID.A == 8) calls[#calls + 1] = request:match("^Request(.-)_ToServer$") .. " " .. table.concat({ tostring((...)), tostring((select(2, ...))) }, " ") end
    end }) end }
    local chest = G.chests(G.player(controller).pawn)[1]
    G.open(chest)
    G.accept_items(controller, chest, { "Wood" }) G.accept_categories(controller, chest, { "Food" }) G.accept_everything(controller, chest)
    controller.Transmitter = real
    local said = table.concat(calls, "|")
    assert(said == "ClearIndividualItemFilters nil nil|ChangeIndividualItemFilter Wood true|ChangeFilterActivation 1 nil"
        .. "|ChangeAllFilterUncheck nil nil|ChangeFilter Food true|ChangeFilterActivation 0 nil"
        .. "|ChangeAllFilterCheck nil nil|ChangeFilterActivation 0 nil", said)
end
function T.feed_boxes_bases_and_players_are_read()
    local boxes = G.feed_boxes(controller.Pawn)
    assert(#boxes == 1 and boxes[1].feed and not G.chests(controller.Pawn)[1].feed)
    boxes[1].model = nil
    assert(G.locked_for(boxes[1], {}) == false)
    local real = FindAllOf
    local function camp(n, guild, text) return obj({ GetId = function() return id(n) end, GetGroupIdBelongTo = function() return id(guild) end, GetBaseCampName = function() return name(text) end }) end
    FindAllOf = function() return { camp(3, 9, "Ore"), camp(2, 9, "新規生成拠点テンプレート名1(仮)"), camp(1, 4, "Theirs") } end
    local p = G.player(controller)
    local bases = G.own_bases(p)
    FindAllOf = real
    assert(#bases == 2 and bases[1].name == "" and bases[2].name == "Ore" and bases[2].id == G.guid_key(id(3)))
    PLAYERS = { obj({ PlayerUId = id(5) }), obj({ PlayerUId = id(6) }) }
    utility.GetPlayerControllerByPlayerUId = function(_, _, uid) return uid.A == 5 and controller or nil end
    local found = G.controllers(p)
    PLAYERS = nil
    assert(#found == 1 and found[1] == controller)
end
return T
