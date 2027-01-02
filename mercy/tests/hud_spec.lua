local S = require("windows_stub")
local T = {}
function T.shows_once_and_comes_back_after_a_new_world()
    local _, _, _, s = S.boot()
    package.loaded.hud = nil
    local added, here = {}, nil
    local create, find = StaticConstructObject, StaticFindObject
    StaticConstructObject = function(class, outer, name)
        local w = create(class, outer, name)
        function w:AddToViewport() added[#added + 1], here = w, w end
        function w:IsInViewport() return here == w end
        function w:RemoveFromParent() if here == w then here = nil end end
        return w
    end
    StaticFindObject = function(path)
        if path:find("GameplayStatics") then return { GetGameInstance = function() return {} end } end
        return find(path)
    end
    local hud = require("hud")
    local function show(text) hud.show({}, text, "good", -940, 0) end
    show(nil) assert(#added == 0)
    show("ON") show("ON") assert(#added == 1)
    local back = added[1].WidgetTree.RootWidget.children[1]
    assert(back.children[1].text == "ON" and back.slotSetPosition.X == -940 and added[1].visibility == 3)
    show("OFF") assert(#added == 2 and here == added[2])
    here = nil show("OFF") assert(#added == 3, "the world changed")
    show(nil) assert(here == nil)
end
return T
