-- Everything that touches the game's Palbox.
local unreal = require("unreal")
local valid, unwrap, library = unreal.valid, unreal.unwrap, unreal.library

local G = { log = unreal.log, is_host = unreal.is_host }

local WORKS = 13             -- kinds of work in the game
local FADED = 0.25           -- how visible the other Pals are

-- The player on this PC, or nil while there is none.
function G.player()
    local controller = unreal.local_controller()
    if not controller then return nil end
    local state, pawn = controller.PlayerState, controller.Pawn
    return valid(state) and valid(pawn) and { controller = controller, state = state, pawn = pawn } or nil
end

local species = {}
local function species_name(world, id)
    if not species[id] then
        local ok, text = pcall(function()
            local out = {}
            library("PalUtility"):GetDatabaseCharacterParameter(world):GetLocalizedCharacterName(FName(id), out)
            return unwrap(out.OutText):ToString()
        end)
        species[id] = ok and text ~= "" and text or id
    end
    return species[id]
end

local work_names
-- The kinds of work in the game's language, by the game's number.
function G.work_names(world)
    if work_names then return work_names end
    work_names = {}
    for work = 1, WORKS do
        local ok, text = pcall(function()
            local out = {}
            library("PalUIUtility"):GetWorkSuitabilityName(world, work, out)
            return unwrap(out.outName):ToString()
        end)
        work_names[work] = ok and text ~= "" and text or nil
    end
    return work_names
end

-- On a PC that joined: asks the host to send every page of the Palbox, or only the open one again.
function G.sync_palbox(player, on) player.state:RequestForceSyncPalBoxSlot_ToServer(on) end

-- Starts reading the player's Palbox. Call read_palbox until it returns true, then use `pals`.
function G.palbox_reader(player)
    local storage = player.state:GetPalStorage()
    assert(valid(storage), "no Palbox data")
    local container, per_page = storage.TargetContainer, storage.SlotNumInPage
    assert(valid(container) and per_page > 0, "the Palbox is not loaded")
    return { world = player.pawn, container = container, per_page = per_page, next = 0, count = container:Num(), pals = {} }
end

local function read_pal(reader, index)
    local slot = reader.container:Get(index)
    if not valid(slot) or slot:IsEmpty() then return end
    local handle = slot:GetHandle()
    local parameter = valid(handle) and handle:TryGetIndividualParameter() or nil
    if not valid(parameter) then parameter = slot.ReplicateIndividualParameter end
    if not valid(parameter) then return end
    local saved = parameter.SaveParameter
    return { slot = index, page = index // reader.per_page, position = index % reader.per_page,
        container = reader.container, per_page = reader.per_page, species = species_name(reader.world, saved.CharacterID:ToString()),
        nickname = saved.NickName:ToString(), level = saved.Level, gender = saved.Gender, parameter = parameter }
end

function G.read_palbox(reader, slots)
    assert(valid(reader.container) and valid(reader.world), "the Palbox was unloaded")
    local last = math.min(reader.next + slots, reader.count) - 1
    for index = reader.next, last do reader.pals[#reader.pals + 1] = read_pal(reader, index) end
    reader.next = last + 1
    return reader.next >= reader.count
end

-- A Pal's level in a kind of work, with what condensing added.
function G.work_rank(pal, work)
    return valid(pal.parameter) and pal.parameter:GetWorkSuitabilityRankWithCharacterRank(work) or 0
end

local box_list_path
-- The box list of the Palbox window on the screen, or nil.
local function box_list()
    local known = box_list_path and StaticFindObject(box_list_path)
    if valid(known) and known:IsVisible() then return known end
    for _, list in ipairs(FindAllOf("WBP_BoxPalList_C") or {}) do
        if valid(list) and list:GetFullName():find("/Engine/Transient", 1, true) and list:IsVisible() then
            box_list_path = list:GetFullName():match("^%S+%s+(.+)$")
            return list
        end
    end
end

-- Shows the page a Pal is on in the open Palbox. Returns false when it isn't open.
function G.open_palbox_page(pal)
    local list = box_list()
    if not list then return false end
    list:SetPagePalBoxList(pal.page)
    list.WBP_BoxPalListBase:SetCurrentPageNum_WithoutEvent(pal.page)    -- the title and the slider
    return true
end

-- The page the open Palbox is on, or nil.
function G.palbox_page()
    local list = box_list()
    return list and list.WBP_BoxPalListBase.LastSelectedPageNum
end

-- The Pal pictures on a page of the box: { button, slot }. Each picture is asked for its slot, or else for its Pal.
local function pictures(pal)
    local by_slot, by_pal, found = {}, {}, {}
    if not valid(pal.container) then return found end
    for index = pal.page * pal.per_page, math.min((pal.page + 1) * pal.per_page, pal.container:Num()) - 1 do
        local slot = pal.container:Get(index)
        if valid(slot) then
            by_slot[slot:GetAddress()] = index
            local handle = not slot:IsEmpty() and slot:GetHandle()
            local parameter = valid(handle) and handle:TryGetIndividualParameter() or nil
            if valid(parameter) then by_pal[parameter:GetAddress()] = index end
        end
    end
    for _, button in ipairs(FindAllOf("WBP_PalCharacterSlotButtonBase_C") or {}) do
        if valid(button) and button:GetFullName():find("/Engine/Transient", 1, true) then
            local out, index = {}, nil
            button:GetTargetSlot(out)
            local shown = unwrap(out.TargetSlot)
            if valid(shown) then
                index = by_slot[shown:GetAddress()]
            else
                button:GetIndividualParameter(out)
                shown = unwrap(out.IndividualParameter)
                index = valid(shown) and by_pal[shown:GetAddress()] or nil
            end
            if index then found[#found + 1] = { button = button, slot = index } end
        end
    end
    return found
end

local faded = {}    -- paths of the faded pictures

-- Makes a Pal stand out on its page by fading the others. Returns false when its picture is not on the screen.
function G.mark_pal(pal)
    local all, target = pictures(pal), false
    for _, picture in ipairs(all) do target = target or picture.slot == pal.slot end
    if not target then return false end
    for _, picture in ipairs(all) do
        if picture.slot ~= pal.slot then
            picture.button:SetRenderOpacity(FADED)
            faded[#faded + 1] = picture.button:GetFullName():match("^%S+%s+(.+)$")
        end
    end
    return true
end

-- Undoes mark_pal. The game uses the same pictures for every page.
function G.unmark_pals()
    for _, path in ipairs(faded) do
        local button = StaticFindObject(path)
        if valid(button) then button:SetRenderOpacity(1) end
    end
    faded = {}
end

return G
