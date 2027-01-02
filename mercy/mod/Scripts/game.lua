-- Reads and changes the Ring of Mercy's effect. Only the host's game decides about damage, so only the host calls this.
local unreal = require("unreal")
local valid, unwrap, each = unreal.valid, unreal.unwrap, unreal.each

local G = {}

local EFFECT = 70                  -- EPalPassiveSkillEffectType::NonKilling
local EFFECT_SKILL = "NonKilling"  -- a passive skill with only this effect
local NO_SKILL = "None"
local SKILL_FIELDS = { "PassiveSkill", "PassiveSkill2", "PassiveSkill3", "PassiveSkill4" }    -- of an item's data
local POISON, BURN = 5, 6          -- EPalDeadType
local PARTY_SLOTS = 5
local HIT_LASTS_S = 20             -- damage over time counts as part of a hit for this long after the last one
local DAMAGE = "/Script/Pal.PalDamageReactionComponent:"

local rings = {}                   -- by item id: the fields of a ring that give the effect, as { field = skill }
local owners = {}                  -- players by the address of the character or Pal that fights for them
local hits = {}                    -- { player, at } by the address of the victim
local logged = {}

local function log_once(text)
    if not logged[text] then unreal.log(text) end
    logged[text] = true
end

local function has_effect(skills) return skills:HasSkill(EFFECT, true) end

-- The character itself is the owner of the skill, so taking it back leaves the skills from elsewhere.
-- `again` is whether it was given before, and the game dropped it.
local function give(skills, again)
    if again then skills:ClearSkill(skills) end
    skills:AddSkillFromSelf(skills, { FName(EFFECT_SKILL) })
    return has_effect(skills)
end

local function take_back(skills) skills:ClearSkill(skills) end

local function item_data(world, item)
    local data = unreal.library("PalUtility"):GetItemIDManager(world):GetStaticItemData(FName(item))
    return valid(data) and data or nil
end

-- The fields of an item that give the effect. They are remembered, because they are empty while the ring is off.
local function ring_fields(world, item)
    if rings[item] == nil then
        rings[item] = false
        local data = item_data(world, item)
        for _, field in ipairs(data and SKILL_FIELDS or {}) do
            local skill = data[field]:ToString()
            if skill:find(EFFECT_SKILL, 1, true) then
                rings[item] = rings[item] or {}
                rings[item][field] = skill
            end
        end
        if rings[item] then unreal.log("the ring is " .. item) end
    end
    return rings[item]
end

-- Returns the ids of what the player wears, and whether one of them is a ring.
local function worn_items(player, character)
    local id = player.controller.PlayerState:GetInventoryData().MyInventoryInfo.PlayerEquipArmorContainerId.ID
    local container = unreal.library("PalUtility"):GetItemContainerManager(character):GetContainer({ ID = unreal.guid(id) })
    local items, ring = {}, false
    for index = 0, valid(container) and container:Num() - 1 or -1 do
        local slot = container:Get(index)
        if valid(slot) and not slot:IsEmpty() then
            local item = slot.ItemId.StaticId:ToString()
            items[#items + 1] = item
            if ring_fields(character, item) then ring = true end
        end
    end
    return items, ring
end

local function character_of(player)
    local character = player.controller:GetDefaultPlayerCharacter()
    return valid(character) and valid(character.PassiveSkillComponent) and character or nil
end

-- The effect is in the data of the item, which all players share. So when one player turns their ring off, the item
-- loses the effect for everyone, and G.apply gives it to the others directly.
function G.set_rings(players)
    local world, off = nil, false
    for _, player in ipairs(players) do
        local character = character_of(player)
        player.items, player.ring = {}, false
        if character then
            world = character
            local ok, items, ring = pcall(worn_items, player, character)
            if ok then player.items, player.ring = items, ring else log_once("could not read what a player wears: " .. tostring(items)) end
            off = off or player.ring and not player.on
        end
    end
    for item, fields in pairs(world and rings or {}) do
        local data = fields and item_data(world, item)
        for field, skill in pairs(data and fields or {}) do
            local wanted = off and NO_SKILL or skill
            if data[field]:ToString() ~= wanted then data[field] = FName(wanted) end
        end
    end
end

-- The Pals of the player that are in the world, and the address of the summoned one.
local function party(controller)
    local holder = controller:GetComponentByClass(StaticFindObject("/Script/Pal.PalOtomoHolderComponentBase"))
    local pals = {}
    for slot = 0, valid(holder) and PARTY_SLOTS - 1 or -1 do
        local pal = holder:TryGetOtomoActorBySlotIndex(slot)
        if valid(pal) and valid(pal.PassiveSkillComponent) then pals[#pals + 1] = pal end
    end
    local summoned = valid(holder) and holder:TryGetSpawnedOtomo()
    return pals, valid(summoned) and summoned:GetAddress() or nil
end

local function path_of(object) return object:GetFullName():match("^%S+%s+(.+)$") end

local function forget_owner(player)
    for address, owner in pairs(owners) do if owner == player then owners[address] = nil end end
end

-- Takes the effect back from the Pals in `player.granted` that are not in `keep`.
local function revoke(player, keep)
    for path in pairs(player.granted) do
        if not keep[path] then
            local pal = StaticFindObject(path)
            if valid(pal) and valid(pal.PassiveSkillComponent) then take_back(pal.PassiveSkillComponent) end
            player.granted[path] = nil
        end
    end
end

-- Makes the game follow `player` = { controller, on, granted }, and sets player.active. Call it often and after
-- G.set_rings, because players change equipment and summon Pals. Returns what the ring does now:
--   "none"     no ring
--   "on"       the player and their Pals can't kill
--   "alone"    on, but the game did not accept the effect for the Pals
--   "off"      everyone can kill
--   "stuck"    it should be off, but the game still applies it
--   "failed"   it should be on, but the game doesn't apply it
function G.apply(player)
    forget_owner(player)
    player.active = false
    local character = character_of(player)
    if not character then return "none" end
    local skills = character.PassiveSkillComponent
    if player.given and not (player.ring and player.on) then
        take_back(skills)
        player.given = false
    end
    local active = has_effect(skills)
    local worn = player.ring or active
    if worn and player.on and not active then
        active = give(skills, player.given)
        player.given = true
    end
    player.active = active and player.on
    if not player.active then
        revoke(player, {})
        if active then log_once("the ring stays on. The player wears: " .. table.concat(player.items, ", ")) end
        return not worn and "none" or active and "stuck" or player.on and "failed" or "off"
    end
    owners[character:GetAddress()] = player
    local all, present = true, {}
    local pals, summoned = party(player.controller)
    for _, pal in ipairs(pals) do
        local path, pal_skills = path_of(pal), pal.PassiveSkillComponent
        present[path] = true
        local covered = has_effect(pal_skills)
        if not covered then
            covered = give(pal_skills, player.granted[path])
            player.granted[path] = true
        end
        if covered then owners[pal:GetAddress()] = player elseif pal:GetAddress() == summoned then all = false end
    end
    revoke(player, present)
    return all and "on" or "alone"
end

-- The controllers of everyone in the world. Only the host has them all.
function G.controllers(own)
    local found, utility = {}, unreal.library("PalUtility")
    local world = own:GetDefaultPlayerCharacter()
    if not valid(world) then return found end
    each(world:GetWorld().GameState.PlayerArray, function(state)
        local controller = valid(state) and utility:GetPlayerControllerByPlayerUId(world, unreal.guid(state.PlayerUId))
        if valid(controller) then found[#found + 1] = controller end
    end)
    return found
end

-- For a player who left.
function G.forget(player)
    forget_owner(player)
    player.active = false
end

local function remember_hit(result)
    local attacker, victim = result.Attacker, result.Defender
    if not valid(attacker) or not valid(victim) then return end
    local player = owners[attacker:GetAddress()]
    if player then hits[victim:GetAddress()] = { player = player, at = os.clock() } end
end

-- The ring does not cover burn and poison in the game itself, so their damage stops at the last health point here.
local function limit_damage(component, damage, kind)
    if kind ~= BURN and kind ~= POISON then return end
    local victim = component:GetOwner()
    if not valid(victim) then return end
    local address = victim:GetAddress()
    local hit = hits[address]
    if not hit then return end
    local now = os.clock()
    if now - hit.at > HIT_LASTS_S then
        hits[address] = nil
        return
    end
    hit.at = now
    if not hit.player.active then return end
    local health = unreal.library("FixedPoint64MathLibrary"):Convert_FixedPoint64ToInt(victim.CharacterParameterComponent:GetHP())
    local most = math.max(health - 1, 0)
    if damage:get() > most then damage:set(most) end
end

function G.forget_old_hits()
    local now = os.clock()
    for address, hit in pairs(hits) do if now - hit.at > HIT_LASTS_S then hits[address] = nil end end
end

function G.watch_damage()
    RegisterHook(DAMAGE .. "CallOnDamageDelegateAlways", function(_, result)
        if not next(owners) and not next(hits) then return end
        local ok, problem = pcall(function() remember_hit(unwrap(result)) end)
        if not ok then log_once("could not read a hit: " .. tostring(problem)) end
    end)
    RegisterHook(DAMAGE .. "SlipDamage", function(self, damage, _, kind)
        if not next(hits) then return end
        local ok, problem = pcall(function() limit_damage(unwrap(self), damage, unwrap(kind)) end)
        if not ok then log_once("could not limit burn damage: " .. tostring(problem)) end
    end)
end

return G
