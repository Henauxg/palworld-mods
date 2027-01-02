-- A small stand-in for the game's passive skills and damage.
local DAMAGE = "/Script/Pal.PalDamageReactionComponent:"
local function boot(options)
    options = options or {}
    package.loaded.game, package.loaded.unreal = nil, nil
    local w = { objects = {}, hooks = {}, clock = 100, logs = {} }
    local address = 0
    local function object(name, fields)
        address = address + 1
        local o = fields or {}
        o.at, o.alive = address, true
        function o:IsValid() return o.alive end
        function o:GetAddress() return o.at end
        function o:GetFullName() return "Class /Game/Map." .. name end
        w.objects["/Game/Map." .. name] = o
        return o
    end
    local function text(s) return { ToString = function() return s end } end
    -- Worn items count through their data, like in the game.
    local function skills(name)
        local s = object(name .. "Skills", { own = false, added = 0 })
        function s:HasSkill(kind, with_items)
            assert(kind == 70 and with_items)
            for _, item in ipairs(s.worn or {}) do
                local skill = w.data[item].PassiveSkill2
                if (type(skill) == "string" and skill or skill:ToString()) == "NonKilling" or options.cached and item == "Ring" then return true end
            end
            return s.own or s.added > 0
        end
        function s:AddSkillFromSelf(owner, list)
            assert(owner == s and list[1] == "NonKilling")
            if not options.no_skill then s.added = s.added + 1 end
        end
        function s:ClearSkill(owner) assert(owner == s) s.added = 0 end
        return s
    end
    local function data(skill)
        local fields = { PassiveSkill = text("Weight_1"), PassiveSkill2 = text(skill), PassiveSkill3 = text("None"), PassiveSkill4 = text("None"), IsValid = function() return true end }
        return setmetatable({}, { __index = fields, __newindex = function(_, k, v) fields[k] = text(v) end })
    end
    w.data = { Ring = data("NonKilling"), Hat = data("None") }
    function w.character(name, hp)
        local c = object(name, { PassiveSkillComponent = skills(name) })
        c.CharacterParameterComponent = { GetHP = function() return { Value = (c.hp or hp or 100) * 1000 } end }
        return c
    end
    function w.join(name)
        local player = { character = w.character(name), party = {} }
        player.character.PassiveSkillComponent.worn = { "Hat" }
        player.character.GetWorld = function() return { GameState = { PlayerArray = w.states } } end
        local holder = object(name .. "Holder", { TryGetOtomoActorBySlotIndex = function(_, i) return player.party[i + 1] end,
            TryGetSpawnedOtomo = function() return player.party[1] end })
        player.controller = object(name .. "Controller", { GetDefaultPlayerCharacter = function() return player.character end,
            GetComponentByClass = function() return holder end,
            PlayerState = { GetInventoryData = function() return { MyInventoryInfo = { PlayerEquipArmorContainerId = { ID = { A = 1, B = 0, C = 0, D = player.character.at } } } } end } })
        player.on, player.granted = true, {}
        w.by_at = w.by_at or {} w.by_at[player.character.at] = player
        function player.wear() player.character.PassiveSkillComponent.worn = { "Hat", "Ring" } end
        function player.remove() player.character.PassiveSkillComponent.worn = { "Hat" } end
        return player
    end
    w.states = {}
    local utility = { IsValid = function() return true end,
        GetItemIDManager = function() return { GetStaticItemData = function(_, item) return w.data[item] end } end,
        GetItemContainerManager = function() return { GetContainer = function(_, id)
            local worn = w.by_at[id.ID.D].character.PassiveSkillComponent.worn
            return { IsValid = function() return true end, Num = function() return 3 end, Get = function(_, i)
                return { IsValid = function() return true end, IsEmpty = function() return not worn[i + 1] end, ItemId = { StaticId = text(worn[i + 1]) } }
            end }
        end } end }
    FName = function(s) return s end
    StaticFindObject = function(path)
        if path:find("FixedPoint") then return { IsValid = function() return true end, Convert_FixedPoint64ToInt = function(_, v) return v.Value // 1000 end } end
        return path:find("PalUtility") and utility or w.objects[path]
    end
    RegisterHook = function(path, f) w.hooks[path:sub(#DAMAGE + 1)] = f end
    os.clock = function() return w.clock end
    require("unreal").log = function(t) w.logs[#w.logs + 1] = t end
    w.game = require("game")
    w.game.watch_damage()
    w.player = w.join("Me")
    w.me = w.player.character
    w.players = { w.player }
    function w.apply(player)
        w.game.set_rings(w.players)
        local found
        for _, each in ipairs(w.players) do
            local state = w.game.apply(each)
            if each == (player or w.player) then found = state end
        end
        return found
    end
    function w.hit(attacker, victim) w.hooks.CallOnDamageDelegateAlways(nil, { Attacker = attacker, Defender = victim }) end
    function w.slip(victim, amount, kind)
        local damage = { get = function() return amount end, set = function(_, v) amount = v end }
        w.hooks.SlipDamage({ GetOwner = function() return victim end }, damage, false, kind or 6, false)
        return amount
    end
    return w
end
local function covered(character) return character.PassiveSkillComponent:HasSkill(70, true) end
local T = {}
function T.the_ring_covers_summoned_pals()
    local w = boot()
    local pal, next_pal = w.character("Pal"), w.character("Other")
    w.player.party = { pal }
    assert(w.apply() == "none" and not covered(pal))
    w.player.wear()
    assert(w.apply() == "on" and covered(pal) and w.me.PassiveSkillComponent.added == 0)
    w.apply() assert(pal.PassiveSkillComponent.added == 1, "given once")
    w.player.party = { next_pal }
    assert(w.apply() == "on" and covered(next_pal) and not covered(pal), "taken back")
    pal.alive = false w.player.party = {} assert(w.apply() == "on" and not covered(next_pal))
    w.player.party = { next_pal } w.apply() w.player.remove() assert(w.apply() == "none" and not covered(next_pal))
end
function T.off_works_while_wearing_the_ring()
    local w = boot()
    local pal = w.character("Pal")
    w.player.party = { pal } w.player.wear() w.apply()
    w.player.on = false
    assert(w.apply() == "off" and not covered(w.me) and not covered(pal) and w.apply() == "off")
    assert(w.data.Ring.PassiveSkill:ToString() == "Weight_1", "other effects stay")
    w.player.on = true
    assert(w.apply() == "on" and covered(pal) and w.data.Ring.PassiveSkill2:ToString() == "NonKilling" and w.me.PassiveSkillComponent.added == 0)
    w.player.on = false w.apply() w.player.remove()
    assert(w.apply() == "none" and w.data.Ring.PassiveSkill2:ToString() == "NonKilling", "the ring is whole again when nobody wears it")
end
function T.one_players_switch_leaves_the_others_alone()
    local w = boot()
    local friend = w.join("Friend")
    w.players[2] = friend
    w.player.wear() friend.wear() w.apply()
    w.player.on = false
    assert(w.apply() == "off" and w.apply(friend) == "on" and covered(friend.character) and not covered(w.me))
    friend.remove() assert(w.apply(friend) == "none" and not covered(friend.character))
    friend.wear() w.apply() w.player.on = true
    assert(w.apply() == "on" and w.apply(friend) == "on")
    friend.on = false assert(w.apply(friend) == "off" and w.apply() == "on" and not covered(friend.character))
end
function T.a_pals_own_mercy_stays()
    local w = boot()
    local pal = w.character("Pal")
    pal.PassiveSkillComponent.own = true
    w.player.party = { pal } w.player.wear() w.apply() w.player.on = false w.apply()
    assert(covered(pal) and pal.PassiveSkillComponent.added == 0)
end
function T.says_what_does_not_work()
    local w = boot({ no_skill = true })
    w.player.party = { w.character("Pal") } w.player.wear()
    assert(w.apply() == "alone" and w.apply() == "alone")
    local friend = w.join("Friend") friend.controller.PlayerState = nil friend.wear() w.players = { friend, w.player }
    assert(w.apply() == "alone" and w.logs[#w.logs]:find("could not read what a player wears"), "one broken player does not stop the others")
    w = boot({ cached = true }) w.player.wear() w.player.on = false
    assert(w.apply() == "stuck" and w.apply() == "stuck" and w.logs[#w.logs]:find("Hat, Ring"), w.logs[#w.logs])
end
function T.burn_leaves_the_last_health_point()
    local w = boot()
    local pal, target, other = w.character("Pal"), w.character("Target", 30), w.character("Enemy", 30)
    w.player.party = { pal } w.player.wear() w.apply()
    assert(w.slip(target, 50) == 50, "not hit by the player")
    w.hit(pal, target)
    assert(w.slip(target, 10) == 10 and w.slip(target, 50) == 29 and w.slip(target, 50, 5) == 29)
    assert(w.slip(target, 50, 4) == 50, "falling still kills")
    target.hp = 1 assert(w.slip(target, 5) == 0)
    w.hit(other, other) assert(w.slip(other, 50) == 50)
    w.hit(other, target) assert(w.slip(target, 50) == 0, "another hit doesn't end it")
    w.clock = w.clock + 15 assert(w.slip(target, 5) == 0) w.clock = w.clock + 15 assert(w.slip(target, 5) == 0, "a long burn stays covered")
    w.clock = w.clock + 21 assert(w.slip(target, 5) == 5)
    w.hit(w.me, target) assert(w.slip(target, 5) == 0)
    w.player.on = false w.apply() assert(w.slip(target, 5) == 5, "off")
end
return T
