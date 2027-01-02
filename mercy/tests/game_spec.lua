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
    local function skills(name)
        local s = object(name .. "Skills", { SkillInfos = {}, debug = 0, added = 0 })
        function s:HasSkill(kind)
            assert(kind == 70)
            if options.ring_elsewhere and s.ring then return true end
            for _, info in ipairs(s.SkillInfos) do
                for _, e in ipairs(info.SkillEffectArray) do if e.Type == 70 then return true end end
            end
            return s.debug > 0 or s.added > 0
        end
        function s:ServerAddDebugPassiveSkillType(kind) assert(kind == 70) if not options.no_debug then s.debug = s.debug + 1 end end
        function s:ServerRemoveDebugPassiveSkillType() s.debug = 0 end
        function s:AddSkillFromSelf(owner, list) assert(owner == s and list[1] == "NonKilling") if not options.no_skill then s.added = s.added + 1 end end
        function s:ClearSkill(owner) assert(owner == s) s.added = 0 end
        return s
    end
    function w.character(name, hp)
        local c = object(name, { PassiveSkillComponent = skills(name) })
        c.CharacterParameterComponent = { GetHP = function() return { Value = (c.hp or hp or 100) * 1000 } end }
        return c
    end
    w.me, w.party = w.character("Me"), {}
    function w.wear() w.me.PassiveSkillComponent.ring = true
        if not options.ring_elsewhere then
            table.insert(w.me.PassiveSkillComponent.SkillInfos, { SkillEffectArray = { { Type = 5, Value = 10, SourcePassiveSkillRowName = { ToString = function() return "x" end } }, { Type = 70, Value = 1 } } })
        end
    end
    local holder = object("Holder", { TryGetOtomoActorBySlotIndex = function(_, i) return w.party[i + 1] end,
        TryGetSpawnedOtomo = function() return w.party[1] end })
    w.controller = object("Controller", { GetDefaultPlayerCharacter = function() return w.me end, GetComponentByClass = function() return holder end })
    FName = function(s) return s end
    StaticFindObject = function(path)
        if path:find("FixedPoint") then return { IsValid = function() return true end, Convert_FixedPoint64ToInt = function(_, v) return v.Value // 1000 end } end
        return w.objects[path]
    end
    RegisterHook = function(path, f) w.hooks[path:sub(#DAMAGE + 1)] = f end
    os.clock = function() return w.clock end
    require("unreal").log = function(t) w.logs[#w.logs + 1] = t end
    w.game = require("game")
    w.game.watch_damage()
    w.player = { controller = w.controller, on = true, granted = {} }
    function w.apply() return w.game.apply(w.player) end
    function w.hit(attacker, victim) w.hooks.CallOnDamageDelegateAlways(nil, { Attacker = attacker, Defender = victim }) end
    function w.slip(victim, amount, kind)
        local damage = { get = function() return amount end, set = function(_, v) amount = v end }
        w.hooks.SlipDamage({ GetOwner = function() return victim end }, damage, false, kind or 6, false)
        return amount
    end
    return w
end
local T = {}
function T.the_ring_covers_summoned_pals()
    for _, options in ipairs({ {}, { no_debug = true } }) do
        local w = boot(options)
        local pal, next_pal = w.character("Pal"), w.character("Other")
        w.party = { pal }
        assert(w.apply() == "none" and not pal.PassiveSkillComponent:HasSkill(70))
        w.wear()
        assert(w.apply() == "on" and pal.PassiveSkillComponent:HasSkill(70))
        w.apply() assert(pal.PassiveSkillComponent.debug + pal.PassiveSkillComponent.added == 1, "given once")
        w.party = { next_pal }
        assert(w.apply() == "on" and next_pal.PassiveSkillComponent:HasSkill(70) and not pal.PassiveSkillComponent:HasSkill(70), "taken back")
        pal.alive = false w.party = {} assert(w.apply() == "on" and not next_pal.PassiveSkillComponent:HasSkill(70))
    end
end
function T.off_works_while_wearing_the_ring()
    local w = boot()
    local pal = w.character("Pal")
    w.party = { pal } w.wear() w.apply()
    local effects = w.me.PassiveSkillComponent.SkillInfos[1].SkillEffectArray
    w.player.on = false
    assert(w.apply() == "off" and not w.me.PassiveSkillComponent:HasSkill(70) and not pal.PassiveSkillComponent:HasSkill(70))
    assert(w.apply() == "off" and effects[2].Value == 70001 and effects[1].Type == 5, "muted once, others stay")
    w.player.on = true
    assert(w.apply() == "on" and effects[2].Type == 70 and effects[2].Value == 1 and pal.PassiveSkillComponent:HasSkill(70))
    w.player.on = false w.apply() w.me.PassiveSkillComponent.SkillInfos = {}
    assert(w.apply() == "none", "ring taken off")
end
function T.a_pals_own_mercy_stays()
    local w = boot()
    local pal = w.character("Pal")
    pal.PassiveSkillComponent.SkillInfos = { { SkillEffectArray = { { Type = 70, Value = 1 } } } }
    w.party = { pal } w.wear() w.apply() w.player.on = false w.apply()
    assert(pal.PassiveSkillComponent:HasSkill(70) and pal.PassiveSkillComponent.debug == 0)
end
function T.says_what_does_not_work()
    local w = boot({ no_debug = true, no_skill = true })
    w.party = { w.character("Pal") } w.wear()
    for _ = 1, 30 do assert(w.apply() == "alone") end
    assert(#w.logs == 2, #w.logs)
    w = boot({ ring_elsewhere = true }) w.wear() w.player.on = false
    assert(w.apply() == "stuck")
end
function T.burn_leaves_the_last_health_point()
    local w = boot()
    local pal, target, other = w.character("Pal"), w.character("Target", 30), w.character("Enemy", 30)
    w.party = { pal } w.wear() w.apply()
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
