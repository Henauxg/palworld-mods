-- Everything that touches Palworld objects, except widgets.
local G = {}

local FAST_TRAVEL, BASE = 3, 4       -- EPalLocationType
local DROPPED = { [12] = "Your Pals", [13] = "Your bag" }    -- what a player leaves where they die
local TRAVEL_POINT_NAMES = 25        -- EPalLocalizeTextCategory::MapRespawnPoint
local DIRECTIONS = { [0] = "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
local UNNAMED_BASE = "テンプレート名"    -- part of the placeholder the game gives to bases without a name
local NO_GUID = string.rep("0", 32)

function G.log(message) print("[Travel] " .. tostring(message) .. "\n") end

local function valid(object)
    if not object then return false end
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

local function guid(value) return { A = value.A, B = value.B, C = value.C, D = value.D } end

local function guid_key(value)
    return string.format("%08X%08X%08X%08X", value.A & 0xFFFFFFFF, value.B & 0xFFFFFFFF,
        value.C & 0xFFFFFFFF, value.D & 0xFFFFFFFF)
end
G.guid_key = guid_key

-- FindAllOf takes about 15 ms, so the result is kept until the game destroys it.
local own_controller
local function local_controller()
    if valid(own_controller) then return own_controller end
    own_controller = nil
    for _, controller in ipairs(FindAllOf("PalPlayerController") or {}) do
        if valid(controller) and controller:IsLocalPlayerController() then
            own_controller = controller
            return controller
        end
    end
end

-- The player on this PC, or nil while there is none.
function G.player()
    local controller = local_controller()
    if not controller then return nil end
    local state, character = controller.PlayerState, controller:GetDefaultPlayerCharacter()
    if not (valid(state) and valid(character)) then return nil end
    local uid = guid(state.PlayerUId)
    return { controller = controller, state = state, character = character, uid = uid, key = guid_key(uid) }
end

-- The id of the base the player stands in, or nil. It can be another guild's base.
function G.current_base(player)
    local manager = library("PalUtility"):GetBaseCampManager(player.controller)
    local base = valid(manager) and manager:GetInRangedBaseCamp(player.character:K2_GetActorLocation(), 0)
    if not valid(base) then return nil end
    local key = guid_key(base:GetId())
    return key ~= NO_GUID and key or nil
end

local function each_location(controller, visit)
    local manager = library("PalUtility"):GetLocationManager(controller)
    assert(valid(manager), "no location manager")
    local map = manager:GetLocationMap()
    local function check(value)
        local location = unwrap(value)
        if valid(location) then visit(location, location:GetType()) end
    end
    if type(map) == "table" then
        for _, value in pairs(map) do check(value) end
    else
        map:ForEach(function(_, value) check(value) end)
    end
end

local function distance(from, to)
    local north, east = to.X - from.X, to.Y - from.Y
    local metres = math.sqrt(north * north + east * east) / 100
    local direction = DIRECTIONS[math.floor(math.deg(math.atan(east, north)) / 45 + 0.5) % 8]
    return metres, string.format(metres < 1000 and "%.0f m %s" or "%.1f km %s",
        metres < 1000 and metres or metres / 1000, direction)
end

local function base_names()
    local names = {}
    for _, model in ipairs(FindAllOf("PalBaseCampModel") or {}) do
        if valid(model) then
            local name = model:GetBaseCampName():ToString()
            names[guid_key(model:GetId())] = name:find(UNNAMED_BASE, 1, true) and "" or name
        end
    end
    return names
end

local point_names = {}
local function point_name(controller, id)
    if not point_names[id] then
        local ok, text = pcall(function()
            return library("PalMasterDataTablesUtility"):GetLocalizedText(controller, TRAVEL_POINT_NAMES, FName(id)):ToString()
        end)
        point_names[id] = ok and text ~= "" and text or id
    end
    return point_names[id]
end

-- The player's own bases and the travel points, as { id, location_id, name, x, y, metres, detail, open }.
-- `open` tells if the game lets the player travel there. A base's name is "" when the game has none.
function G.places(player)
    local here, names = player.character:K2_GetActorLocation(), base_names()
    local bases, points = {}, {}
    each_location(player.controller, function(location, kind)
        if kind == BASE and location:IsSameGuildWithPlayer(player.uid) then
            local id = guid_key(location:GetBaseCampId())
            local at = location:GetLocation()
            local metres, detail = distance(here, at)
            bases[#bases + 1] = { id = id, location_id = guid_key(location:GetLocationId()), name = names[id] or "",
                x = at.X, y = at.Y, metres = metres, detail = detail, open = location:IsEnableFastTravel() }
        elseif kind == FAST_TRAVEL then
            local id = location.FastTravelPointID:ToString()
            local at = location:GetLocation()
            local metres, detail = distance(here, at)
            points[#points + 1] = { id = id, location_id = guid_key(location:GetLocationId()),
                name = point_name(player.controller, id), x = at.X, y = at.Y, metres = metres, detail = detail,
                open = location:IsEnableFastTravel() }
        end
    end)
    table.sort(bases, function(a, b) return a.id < b.id end)
    return bases, points
end

-- The other players in the world, as { name, x, y }. Players in a dungeon are left out, because its map is elsewhere.
-- The game sends every player's last position to all PCs, also when they are too far away to be seen.
function G.other_players(player)
    local others = {}
    player.character:GetWorld().GameState.PlayerArray:ForEach(function(_, element)
        local state = unwrap(element)
        if not valid(state) then return end
        local key, at = guid_key(state.PlayerUId), state.CachedPlayerLocation
        if key == player.key or key == NO_GUID or at.X == 0 and at.Y == 0 or state:IsInStage() then return end
        others[#others + 1] = { name = state:GetPlayerName():ToString(), x = at.X, y = at.Y }
    end)
    table.sort(others, function(a, b) return a.name < b.name end)
    return others
end

-- What this player dropped when they died, as { name, x, y }.
function G.dropped(player)
    local found = {}
    each_location(player.controller, function(location, kind)
        if DROPPED[kind] and guid_key(location:GetOwnerPlayerUId()) == player.key then
            local at = location:GetLocation()
            found[#found + 1] = { name = DROPPED[kind], x = at.X, y = at.Y }
        end
    end)
    table.sort(found, function(a, b) return a.name < b.name end)
    return found
end

-- Why the player can't travel now, or nil. Travelling in these states can leave the game in a broken state.
function G.blocked(player)
    if player.controller:IsRiding() then return "Get off your Pal first." end
    if player.state:IsPlayerDying() then return "You are down." end
    if player.state:IsInStage() then return "Leave the dungeon first." end
    if player.character.bIsBattleMode then return "You are in a fight." end
end

-- Asks the game to travel, the same way the map does. Returns false when the place is gone or closed.
function G.travel(player, location_id)
    local target
    each_location(player.controller, function(location, kind)
        if (kind == BASE or kind == FAST_TRAVEL) and guid_key(location:GetLocationId()) == location_id then target = location end
    end)
    if not target or not target:IsEnableFastTravel() then return false end
    target:InvokeFastTravel()
    return true
end

-- Calls `heard(text)` for every chat message the player on this PC sends. The first hook only runs on the host.
-- A PC that joined hears its own message when the host passes it on to everyone.
function G.watch_chat(heard)
    local checked = false
    local function hook(path, read)
        local ok, problem = pcall(RegisterHook, path, function(...)
            local fine, text = pcall(read, ...)
            if not fine then return G.log("could not read a chat message: " .. tostring(text)) end
            if text then heard(text) end
        end)
        if not ok then G.log("can't watch " .. path .. ": " .. tostring(problem)) end
    end
    hook("/Script/Pal.PalPlayerController:EnterChat_Receive", function(self, message)
        if unwrap(self):IsLocalPlayerController() then return unwrap(message):ToString() end
    end)
    hook("/Script/Pal.PalGameStateInGame:BroadcastChatMessage", function(_, message)
        local player, chat = G.player(), unwrap(message)
        local own = player and guid_key(chat.SenderPlayerUId) == player.key
        local text = own and chat.Message:ToString()
        if own and not checked then G.log("own chat messages can be read") end
        checked = checked or own
        return own and not player.controller:HasAuthority() and text or nil
    end)
end

-- Answers the player in chat. Returns false on a PC that joined, because only the host can.
function G.tell(player, text)
    if not player.controller:HasAuthority() then return false end
    G.log(text)
    library("PalUtility"):SendSystemToPlayerChat(player.character, "[Travel] " .. text, { player.uid })
    return true
end

-- Calls `visit(location_id)` whenever the player on this PC travels to a travel point, from the map or from this mod.
function G.watch_travel(visit)
    local function hook(path, read)
        local ok, problem = pcall(RegisterHook, path, function(...)
            local fine, result = pcall(read, ...)
            if not fine then return G.log("could not read a travel request: " .. tostring(result)) end
            if result then visit(result, path:match("[^:]+$")) end
        end)
        if not ok then G.log("can't watch " .. path .. ": " .. tostring(problem)) end
    end
    hook("/Script/Pal.PalLocationPoint:InvokeFastTravel", function(self)
        return guid_key(unwrap(self):GetLocationId())
    end)
    hook("/Script/Pal.PalPlayerController:RequestFastTravel_ToServer", function(self, id)
        if unwrap(self):IsLocalPlayerController() then return guid_key(unwrap(id)) end
    end)
end

return G
