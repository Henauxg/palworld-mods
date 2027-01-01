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
return T
