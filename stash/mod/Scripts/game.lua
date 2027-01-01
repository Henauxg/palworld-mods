-- Everything that touches Palworld objects.
local G = {}

local CHEST_MODEL, FEED_BOX_MODEL = "PalMapObjectItemChestModel", "PalMapObjectPalFoodBoxModel"
local UNNAMED_BASE = "テンプレート名"    -- part of the placeholder the game gives to bases without a name
local CHEST_BLUEPRINT = "/Game/Pal/Blueprint/MapObject/BuildObject/BP_BuildObject_%s.BP_BuildObject_%s"
local CHEST_COMPONENT = "_C:PalMapObjectItemChestParameter_GEN_VARIABLE"
local FILTER_CATEGORY, FILTER_INDIVIDUAL = 0, 1
local DEFAULT_LONGEST_NAME = 24
local LINK_MARK = "stash1:"     -- keep this the same, so that different versions can still tell each other apart

function G.log(message)
    print("[Stash] " .. tostring(message) .. "\n")
end

local function valid(object)
    if object == nil then return false end
    local ok, result = pcall(function() return object:IsValid() end)
    return ok and result == true
end
G.valid = valid

-- UE4SS wraps hook parameters and array elements. Calling get() on a plain object is not safe, so check the type.
local function unwrap(value)
    if type(value) ~= "userdata" then return value end
    local ok, kind = pcall(function() return value:type() end)
    if ok and (kind == "RemoteUnrealParam" or kind == "LocalUnrealParam") then return value:get() end
    return value
end
G.unwrap = unwrap

local function library(name)
    local object = StaticFindObject("/Script/Pal.Default__" .. name)
    assert(valid(object), "missing game library " .. name)
    return object
end

local function guid(value)
    return { A = value.A, B = value.B, C = value.C, D = value.D }
end

local function guid_key(value)
    return string.format("%08X%08X%08X%08X", value.A & 0xFFFFFFFF, value.B & 0xFFFFFFFF,
        value.C & 0xFFFFFFFF, value.D & 0xFFFFFFFF)
end
G.guid_key = guid_key

local NO_GUID = string.rep("0", 32)

local function each(array, visit)
    if type(array) == "table" then
        for _, element in ipairs(array) do visit(unwrap(element)) end
    elseif array ~= nil then
        array:ForEach(function(_, element) visit(unwrap(element)) end)
    end
end

local function name_set(array)
    local set = {}
    each(array, function(name) set[name:ToString()] = true end)
    return set
end

-- FindAllOf takes about 15 ms, so the result is kept until the game destroys it.
local own_controller
function G.local_controller()
    if valid(own_controller) then return own_controller end
    own_controller = nil
    for _, controller in ipairs(FindAllOf("PalPlayerController") or {}) do
        if valid(controller) and controller:IsLocalPlayerController() then
            own_controller = controller
            return controller
        end
    end
end

function G.is_host(controller)
    return controller:HasAuthority()
end

function G.say(controller, text)
    controller:EnterChat_Receive(text, 1)
end

function G.player(controller)
    local state, pawn = controller.PlayerState, controller.Pawn
    if not (valid(state) and valid(pawn)) then return nil end
    local uid = guid(state.PlayerUId)
    local ok, name = pcall(function() return state:GetPlayerName():ToString() end)
    return { controller = controller, state = state, pawn = pawn, uid = uid, key = guid_key(uid),
        name = ok and name ~= "" and name or "Player" }
end

-- The game draws a chat message in a single colour. Line breaks work.
function G.tell(player, text)
    G.log(text:gsub("\n", " | "))
    library("PalUtility"):SendSystemToPlayerChat(player.pawn, "[Stash] " .. text, { player.uid })
end

function G.tell_others(player, text)
    local others = {}
    each(player.pawn:GetWorld().GameState.PlayerArray, function(state)
        if valid(state) then
            local uid = guid(state.PlayerUId)
            local key = guid_key(uid)
            if key ~= player.key and key ~= NO_GUID then others[#others + 1] = uid end
        end
    end)
    if #others > 0 then
        library("PalUtility"):SendSystemToPlayerChat(player.pawn, "[Stash] " .. text, others)
    end
end

local names = {}
-- The item's name in the game's language, or its id when the game has none.
function G.item_name(world, item)
    if not names[item] then
        local ok, text = pcall(function()
            local out = {}
            library("PalUIUtility"):GetItemName(world, FName(item), out)
            return unwrap(out.outName):ToString()
        end)
        names[item] = ok and text ~= "" and text or item
    end
    return names[item]
end

-- Puts the item's picture in an Image widget.
function G.set_icon(image, item)
    local data = library("PalUtility"):GetItemIDManager(G.local_controller()):GetStaticItemData(FName(item))
    assert(valid(data), "no data for " .. item)
    image:SetBrushFromSoftTexture(data.IconTexture, false)
end

local function read_slots(container)
    local slots, id = {}, guid(container:GetId().ID)
    for index = 0, container:Num() - 1 do
        local object = container:Get(index)
        if valid(object) then
            local count = object:GetStackCount()
            local filled = count > 0 and not object:IsEmpty()
            slots[#slots + 1] = {
                index = index,
                item = filled and object.ItemId.StaticId:ToString() or nil,
                count = filled and count or 0,
                max = filled and object:GetMaxStack() or 0,
                object = object,
                container = id,
            }
        end
    end
    return slots
end

function G.bag(player)
    local id = guid(player.state:GetInventoryData().MyInventoryInfo.CommonContainerId.ID)
    local container = library("PalUtility"):GetItemContainerManager(player.pawn):GetContainer({ ID = id })
    assert(valid(container), "could not read the inventory")
    return read_slots(container)
end

-- FindAllOf walks every object in the game, so it only runs again after a chest was created.
local models, fresh = {}, {}    -- by class
function G.watch_chests()
    for _, class in ipairs({ CHEST_MODEL, FEED_BOX_MODEL }) do
        NotifyOnNewObject("/Script/Pal." .. class, function() fresh[class] = false end)
    end
end

local function models_of(class)
    if not fresh[class] then
        fresh[class] = true
        models[class] = FindAllOf(class) or {}
    end
    return models[class]
end

local function custom_name(model, manager)
    local owner = manager:FindModel(model:GetModelInstanceId())
    return valid(owner) and owner:GetCustomName():ToString() or ""
end

local function describe(model, manager)
    local base = guid_key(model:GetBaseCampIdBelongTo())
    if base == NO_GUID then return nil end
    return {
        key = guid_key(model:GetInstanceId()),
        base = base,
        model = model,
        name = custom_name(model, manager),
    }
end

local function in_bases(world, class)
    local manager, found = library("PalUtility"):GetMapObjectManager(world), {}
    for _, model in ipairs(models_of(class)) do
        if valid(model) then
            local ok, chest = pcall(describe, model, manager)
            if not ok then G.log("skipped a chest: " .. tostring(chest)) end
            if ok and chest then found[#found + 1] = chest end
        end
    end
    return found
end

-- Chests that belong to any base. `world` is any actor in the loaded world.
function G.chests(world) return in_bases(world, CHEST_MODEL) end

-- The same for feed boxes, which have `feed` set.
function G.feed_boxes(world)
    local boxes = in_bases(world, FEED_BOX_MODEL)
    for _, box in ipairs(boxes) do box.feed = true end
    return boxes
end

-- Adds the slots and filter to a chest. Returns false if the chest can't be read.
function G.open(chest)
    local ok, problem = pcall(function()
        local container = chest.model:GetItemContainerModule():GetContainer()
        assert(valid(container), "no container")
        local settings = container:GetFilterSettings()
        chest.individual = settings.ActiveMode == FILTER_INDIVIDUAL
        chest.allowed = name_set(settings.IndividualAllowedItemStaticIds)
        chest.off = name_set(settings.CategoryFilterPreference.FilterOffList)
        chest.container_id = guid(container:GetId().ID)
        chest.container = guid_key(chest.container_id)
        chest.slots = read_slots(container)
    end)
    if not ok then G.log("could not read chest '" .. chest.name .. "': " .. tostring(problem)) end
    return ok
end

function G.container_of(chest)
    local ok, key = pcall(function() return guid_key(chest.model:GetItemContainerModule():GetContainer():GetId().ID) end)
    return ok and key or nil
end

function G.locked_for(chest, player)
    if chest.feed then return false end    -- feed boxes have no lock
    return chest.model:IsLockedPrivateByNot(player.uid)
end

-- The container a chest window shows, or nil.
local function window_container(window)
    local ok, key = pcall(function()
        return guid_key(window.WBP_IngameMenu_Chest.TargetContainer:GetId().ID)
    end)
    if ok and key ~= NO_GUID then return key end
    ok, key = pcall(function() return guid_key(window.TargetContainerId.ID) end)
    if ok and key ~= NO_GUID then return key end
end

G.window_container = window_container

-- The container shown in the chest window on this PC, or nil. Other players' windows can't be seen from here.
-- The game keeps closed windows in memory, so several can exist at once.
function G.open_container(player)
    if not player.controller:IsLocalPlayerController() then return nil end
    local seen, visible, active = {}, {}, {}
    for _, window in ipairs(FindAllOf("WBP_ItemChest_C") or {}) do
        if valid(window) then
            local shown, activated = window:IsVisible(), window:IsActivated()
            local key = window_container(window)
            seen[#seen + 1] = string.format("visible=%s active=%s container=%s", shown, activated, key)
            if shown and key then
                visible[#visible + 1] = key
                if activated then active[#active + 1] = key end
            end
        end
    end
    if #visible == 1 then return visible[1] end
    if #active == 1 then return active[1] end
    if #visible == 0 then return nil end
    G.log("no single open chest window among " .. #seen .. ": " .. table.concat(seen, "; "))
end

-- The base the player is standing in, or nil.
function G.base_of(player)
    local utility = library("PalUtility")
    local base = utility:GetBaseCampManager(player.pawn):GetInRangedBaseCamp(player.pawn:K2_GetActorLocation(), 0)
    if not valid(base) then return nil end
    local guild = utility:GetGuildByPlayerUId(player.pawn, player.uid)
    local ok, guild_key = pcall(function() return guid_key(guild.ID) end)
    if ok and guild_key ~= guid_key(base:GetGroupIdBelongTo()) then return nil end
    if not ok then G.log("could not read the player's guild; relying on the game's own access check") end
    return guid_key(base:GetId())
end

-- The bases of the player's guild as { id, name }, sorted by id. The name is "" when the game has none.
function G.own_bases(player)
    local guild, bases = guid_key(library("PalUtility"):GetGuildByPlayerUId(player.pawn, player.uid).ID), {}
    for _, base in ipairs(FindAllOf("PalBaseCampModel") or {}) do
        if valid(base) and guid_key(base:GetGroupIdBelongTo()) == guild then
            local id, name = guid_key(base:GetId()), base:GetBaseCampName():ToString()
            if id ~= NO_GUID then
                bases[#bases + 1] = { id = id, name = name:find(UNNAMED_BASE, 1, true) and "" or name }
            end
        end
    end
    table.sort(bases, function(a, b) return a.id < b.id end)
    return bases
end

-- The controllers of everyone in the world. Only the host has them all.
function G.controllers(player)
    local found, utility = {}, library("PalUtility")
    each(player.pawn:GetWorld().GameState.PlayerArray, function(state)
        local controller = valid(state) and utility:GetPlayerControllerByPlayerUId(player.pawn, guid(state.PlayerUId))
        if valid(controller) then found[#found + 1] = controller end
    end)
    return found
end

local categories = {}
function G.categories_of(world, item)
    if not categories[item] then
        local list = {}
        local ids = library("PalItemUtility"):GetItemFilterPreferenceIdsForStaticItems(world, { FName(item) })
        for category in pairs(name_set(ids)) do list[#list + 1] = category end
        table.sort(list)
        categories[item] = list
    end
    return categories[item]
end

local function part() return math.random(-2147483648, 2147483647) end

local function slot_id(slot)
    return { ContainerId = { ID = slot.container }, SlotIndex = slot.index }
end

-- Asks the game to do one planned move. Returns false when either slot changed since the plan was made.
function G.move(controller, move)
    local from, to = move.from.object, move.to.object
    if not (valid(from) and valid(to)) then return false end
    if from.ItemId.StaticId:ToString() ~= move.item or from:GetStackCount() < move.count then return false end
    if not to:IsEmpty() then
        if to.ItemId.StaticId:ToString() ~= move.item then return false end
        if to:GetStackCount() + move.count > to:GetMaxStack() then return false end
    end
    controller.Transmitter:GetItem():RequestMove_ToServer({ A = part(), B = part(), C = part(), D = part() },
        slot_id(move.to), { { SlotId = slot_id(move.from), Num = move.count } })
    return true
end

-- Ask the game to change an opened chest's filter, with the same requests as its own filter window.
function G.accept_items(controller, chest, items)
    local requests, id = controller.Transmitter:GetItem(), { ID = chest.container_id }
    requests:RequestClearIndividualItemFilters_ToServer(id)
    for _, item in ipairs(items) do requests:RequestChangeIndividualItemFilter_ToServer(id, FName(item), true) end
    requests:RequestChangeFilterActivation_ToServer(id, FILTER_INDIVIDUAL)
end

function G.accept_categories(controller, chest, names)
    local requests, id = controller.Transmitter:GetItem(), { ID = chest.container_id }
    requests:RequestChangeAllFilterUncheck_ToServer(id)
    for _, name in ipairs(names) do requests:RequestChangeFilter_ToServer(id, FName(name), true) end
    requests:RequestChangeFilterActivation_ToServer(id, FILTER_CATEGORY)
end

function G.accept_everything(controller, chest)
    local requests, id = controller.Transmitter:GetItem(), { ID = chest.container_id }
    requests:RequestChangeAllFilterCheck_ToServer(id)
    requests:RequestChangeFilterActivation_ToServer(id, FILTER_CATEGORY)
end

-- Asks the game to change a chest's custom name.
function G.rename(controller, chest, name)
    controller.Transmitter:GetMapObject():RequestChangeCustomName_ToServer(guid(chest.model:GetModelInstanceId()), name)
end

function G.name_of(world, chest)
    return custom_name(chest.model, library("PalUtility"):GetMapObjectManager(world))
end

-- How many letters a chest's name can have.
function G.longest_name(world)
    local ok, longest = pcall(function() return library("PalUtility"):GetGameSetting(world).MapObjectCustomNameMaxLength end)
    return ok and math.type(longest) == "integer" and longest > 0 and longest or DEFAULT_LONGEST_NAME
end

-- The mods on two PCs talk through two game functions that carry a text and do nothing with it here: renaming a chest
-- that doesn't exist, and showing a debug message.
function G.can_send(controller)
    local transmitter = controller.Transmitter
    return valid(transmitter) and valid(transmitter:GetMapObject())
end

function G.send_to_host(controller, text)
    controller.Transmitter:GetMapObject():RequestChangeCustomName_ToServer({ A = 0, B = 0, C = 0, D = 0 }, LINK_MARK .. text)
end

function G.send_to_player(controller, text)
    controller.Transmitter:Debug_ReceiveLogTreasureBoxLocalPlayerAround_ToRequestPlayer(LINK_MARK .. text)
end

-- Calls on_host(controller, text) for a text from a player, and on_player(controller, text) for one from the host.
function G.watch_link(on_host, on_player)
    local function listen(path, transmitter_of, handler, wanted)
        RegisterHook(path, function(self, first, second)
            local ok, problem = pcall(function()
                local text = unwrap(second or first):ToString()
                if text:sub(1, #LINK_MARK) ~= LINK_MARK then return end
                local controller = transmitter_of(unwrap(self)):GetOwner()
                if valid(controller) and wanted(controller) then handler(controller, text:sub(#LINK_MARK + 1)) end
            end)
            if not ok then G.log("could not read a message from the other PC: " .. tostring(problem)) end
        end)
    end
    listen("/Script/Pal.PalNetworkMapObjectComponent:RequestChangeCustomName_ToServer",
        function(component) return component:GetOwner() end, on_host, G.is_host)
    listen("/Script/Pal.PalNetworkTransmitter:Debug_ReceiveLogTreasureBoxLocalPlayerAround_ToRequestPlayer",
        function(transmitter) return transmitter end, on_player,
        function(controller) return controller:IsLocalPlayerController() end)
end

-- The game unloads chest blueprints nobody uses and loads them again at their normal size, so call this often.
-- It only changes loaded ones: loading them from here freezes the game for about 20 ms each time.
function G.resize_chests(sizes)
    for name, slots in pairs(sizes) do
        local component = StaticFindObject(CHEST_BLUEPRINT:format(name, name) .. CHEST_COMPONENT)
        if valid(component) and component.SlotNum ~= slots then
            G.log(string.format("%s: %d -> %d slots for new chests", name, component.SlotNum, slots))
            component.SlotNum = slots
        end
    end
end

return G
