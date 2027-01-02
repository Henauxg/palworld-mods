-- Reads and changes the Ring of Mercy's effect. Only the host's game decides about damage, so only the host calls this.
local unreal = require("unreal")
local valid, unwrap, each = unreal.valid, unreal.unwrap, unreal.each

local G = {}

local EFFECT, NO_EFFECT = 70, 0    -- EPalPassiveSkillEffectType::NonKilling and ::no
local EFFECT_ROW = "NonKilling"    -- the passive skill "Mercy Hit"
local MUTED = 70000                -- added to the value of an effect that is off, to find it again
local POISON, BURN = 5, 6          -- EPalDeadType
local PARTY_SLOTS = 5
local HIT_LASTS_S = 20             -- damage over time counts as part of a hit for this long after the last one
local DAMAGE = "/Script/Pal.PalDamageReactionComponent:"

local MOST_FAILURES = 20

local grant_way, failures = nil, 0 -- the one in GRANTS that works
local owners = {}                  -- player keys by the address of the character or Pal that fights for them
local hits = {}                    -- { player, at } by the address of the victim
local logged = {}

local function log_once(text)
    if not logged[text] then unreal.log(text) end
    logged[text] = true
end

local function has_effect(skills) return skills:HasSkill(EFFECT, true) end

-- The first works without a skill from the game's data. Whether the released game keeps it is only known by trying.
local GRANTS = {
    {
        name = "debug skill",
        add = function(skills) skills:ServerAddDebugPassiveSkillType(EFFECT, 1.0) end,
        remove = function(skills) skills:ServerRemoveDebugPassiveSkillType(EFFECT) end,
    },
    {
        name = "skill " .. EFFECT_ROW,
        add = function(skills) skills:AddSkillFromSelf(skills, { FName(EFFECT_ROW) }) end,
        remove = function(skills) skills:ClearSkill(skills) end,
    },
}

-- Returns whether the Pal has the effect now.
local function grant(skills)
    if not grant_way and failures >= MOST_FAILURES then return false end
    for _, way in ipairs(grant_way and { grant_way } or GRANTS) do
        local ok, problem = pcall(way.add, skills)
        if ok and has_effect(skills) then
            if not grant_way then unreal.log("Pals get the ring's effect with: " .. way.name) end
            grant_way = way
            return true
        end
        log_once("no effect on a Pal with " .. way.name .. ": " .. tostring(problem or "the game ignored it"))
        pcall(way.remove, skills)
    end
    failures = failures + 1
    return false
end

-- Turns the effects of the ring on or off. Returns whether the player wears one.
local function switch_ring(skills, on)
    local worn = false
    each(skills.SkillInfos, function(info)
        each(info.SkillEffectArray, function(effect)
            local kind, value = effect.Type, effect.Value
            local muted = kind == NO_EFFECT and value >= MUTED
            if kind ~= EFFECT and not muted then return end
            worn = true
            if on and muted then
                effect.Type, effect.Value = EFFECT, value - MUTED
            elseif not on and not muted then
                effect.Type, effect.Value = NO_EFFECT, value + MUTED
            end
        end)
    end)
    return worn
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

-- Shows in the log how the game stores the ring, for when it can't be turned off.
local function describe(skills)
    local parts = {}
    each(skills.SkillInfos, function(info)
        each(info.SkillEffectArray, function(effect)
            parts[#parts + 1] = string.format("%s %s=%s", effect.SourcePassiveSkillRowName:ToString(), effect.Type, effect.Value)
        end)
    end)
    return table.concat(parts, ", ")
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
            if valid(pal) and valid(pal.PassiveSkillComponent) then grant_way.remove(pal.PassiveSkillComponent) end
            player.granted[path] = nil
        end
    end
end

-- Makes the game follow `player` = { controller, on, granted }, and sets player.active. Call it often, because the game sets the effects again
-- when the player changes equipment or summons a Pal. Returns what the ring does now:
--   "none"     no ring
--   "on"       the player and their Pals can't kill
--   "alone"    on, but the game did not accept the effect for the Pals
--   "off"      everyone can kill
--   "stuck"    it should be off, but the game still applies it
function G.apply(player)
    local character = player.controller:GetDefaultPlayerCharacter()
    forget_owner(player)
    player.active = false
    if not valid(character) or not valid(character.PassiveSkillComponent) then return "none" end
    local skills = character.PassiveSkillComponent
    local worn = switch_ring(skills, player.on)
    local active = has_effect(skills)
    player.active = active and player.on
    if not active then
        revoke(player, {})
        return worn and "off" or "none"
    end
    if not player.on then
        revoke(player, {})
        log_once("the ring stays on. Effects of the player: " .. describe(skills))
        return "stuck"
    end
    owners[character:GetAddress()] = player
    local all, present = true, {}
    local pals, summoned = party(player.controller)
    for _, pal in ipairs(pals) do
        local path, pal_skills = path_of(pal), pal.PassiveSkillComponent
        present[path] = true
        local covered = has_effect(pal_skills)
        if not covered and grant(pal_skills) then
            player.granted[path], covered = true, true
        end
        if covered then owners[pal:GetAddress()] = player elseif pal:GetAddress() == summoned then all = false end
    end
    revoke(player, present)
    return all and "on" or "alone"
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
