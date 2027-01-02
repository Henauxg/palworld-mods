local function obj(t) t.IsValid = function() return not t.gone end return t end
local players, searches, asked = {}, 0, nil
FName = function(s) return s end
FindAllOf = function() searches = searches + 1 return players end
StaticFindObject = function(path)
    return path:find("PalUIUtility") and obj({ SetEnableCommonUIInput = function(_, _, switch, on) asked = switch .. tostring(on) end }) or nil
end
local U = require("unreal")
local T = {}
function T.the_own_controller_is_kept_until_the_game_destroys_it()
    assert(U.local_controller() == nil and not U.set_menu_keys(false) and not asked)
    local other, own = obj({ IsLocalPlayerController = function() return false end }), obj({ IsLocalPlayerController = function() return true end })
    players, searches = { other, own }, 0
    assert(U.local_controller() == own and U.local_controller() == own and searches == 1)
    assert(U.set_menu_keys(false) and asked == "TestTypingfalse" and U.set_menu_keys(true) and asked == "TestTypingtrue")
    own.gone, players = true, {}
    assert(U.local_controller() == nil)
end
function T.a_base_without_a_name_has_an_empty_one()
    local function base(text) return { GetBaseCampName = function() return { ToString = function() return text end } end } end
    assert(U.base_name(base("Ore")) == "Ore" and U.base_name(base("新規生成拠点テンプレート名0")) == "")
end
function T.slow_work_is_logged_with_a_reason()
    local real, lines, now = os.clock, {}, 0
    print = function(text) lines[#lines + 1] = text end
    os.clock = function() return now end
    local function run(took, fails) return U.timed("deposit", function() return "3 windows" end, function() now = now + took if fails then error("no") end end) end
    assert(run(0.1) and #lines == 0 and run(2) and lines[1]:find("slow: deposit took 2.00 s (3 windows", 1, true), lines[1])
    local ok, problem = run(0.1, true) assert(not ok and problem:find("no"))
    for _ = 1, 100 do run(1) end assert(#lines == 50, "the log stays short")
    os.clock, print = real, function() end
end
return T
