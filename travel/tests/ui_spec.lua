-- Loads the real ui.lua and widgets.lua against stub widgets that only accept the calls real ones have.
local function name(s) return { ToString = function() return s end } end
local objects, hooks, created, notify, clock
local function widget(class, own, outer)
    local w = { children = {}, class = class, own = own, Font = {} }
    function w:IsValid() return not w.freed end
    function w:GetFName() return name(own) end
    function w:GetFullName() return class .. " " .. (outer or "/Engine/Transient.X") .. "." .. own end
    function w:GetClass() return { GetFName = function() return name(class) end } end
    function w:GetChildrenCount() return #w.children end
    function w:GetChildAt(i) return w.children[i + 1] end
    function w:GetParent() return w.parent end
    function w:SetVisibility(v) w.visibility = v end
    local function add(_, child)
        w.children[#w.children + 1], child.parent = child, w
        return setmetatable({}, { __index = function() return function() end end })
    end
    if class == "CanvasPanel" then w.AddChildToCanvas = add end
    if class == "Overlay" then w.AddChildToOverlay = add end
    if class == "ScrollBox" then w.AddChild = add end
    if class == "HorizontalBox" then w.AddChildToHorizontalBox = add end
    if class == "Border" or class == "SizeBox" then w.SetContent = add end
    if class == "VerticalBox" then w.AddChildToVerticalBox = add function w:ClearChildren() w.children = {} end end
    if class == "SizeBox" then function w:SetWidthOverride() end function w:SetMaxDesiredHeight() end end
    if class == "Border" then function w:SetBrushColor(c) w.brush = c end function w:SetPadding() end end
    if class == "TextBlock" then
        function w:SetText(t) w.text = t end
        function w:SetFont(f) w.Font = f end
        function w:SetColorAndOpacity() end
        function w:SetAutoWrapText() end
    end
    if class == "WBP_Menu_btn_C" then function w:SetRenderOpacity() end function w:IsHovered() return w.over end end
    objects[w:GetFullName():match(" (.+)$")] = w
    return w
end
local config = require("config")
local function boot()
    config.inventory.enabled = true
    objects, hooks, created, clock = {}, {}, 0, 100
    local windows, s = { WBP_InventoryEquipment_C = {}, WBP_Map_Base_C = {} }, { here = "A", picks = {}, lists = 0 }
    FName, FText = function(t) return t end, function(t) return t end
    LoadAsset = function() end
    FindAllOf = function(class) return windows[class] end
    notify = {}
    NotifyOnNewObject = function(path, f) notify[path:match("%.([%w_]+)$")] = f end
    RegisterHook = function(path, f) hooks[path:match("_(%a+)$")] = f end
    StaticFindObject = function(path)
        if path:find("^/Engine") then return objects[path] end
        return { IsValid = function() return true end, class = path:match("%.([%w_]+)$"), GetAddress = function() return 1 end }
    end
    StaticConstructObject = function(class, _, own) created = created + 1 return widget(class.class, own) end
    os.clock = function() return clock end
    package.loaded.game = { valid = function(o) return o and o:IsValid() or false end, log = function(t) s.log = t end }
    package.loaded.widgets, package.loaded.ui = nil, nil
    local ui = require("ui")
    s.ui = ui
    s.list = { bases = { { location_id = "1B", name = "Base 2", detail = "1 km N" } }, dropped = {}, players = {}, favourites = {}, recent = {} }
    ui.start({ current_base = function() return s.here end, list = function(anywhere) s.lists = s.lists + 1 return (s.here or anywhere) and s.list or nil end,
        pick = function(action, id, anywhere) s.picks[#s.picks + 1] = (action == "go" and "" or action .. " ") .. id .. (anywhere and " map" or "") end })
    function s.run(n) for _ = 1, n or 10 do ui.tick() end end
    function s.open(outer, class)
        class = class or "WBP_InventoryEquipment_C"
        local window, root = widget(class, "W" .. created, outer), widget("CanvasPanel", "Root" .. created)
        window["Can Fast Travel"] = s.can_travel
        function window:CloseMap() s.closed = true end
        window.WidgetTree = { IsValid = function() return true end, RootWidget = root }
        function window:IsVisible() return not window.hidden end
        table.insert(windows[class], window)
        if notify[class] then notify[class]() end s.run()
        return root, window
    end
    return s
end
local function walk(w, visit) visit(w) for _, child in ipairs(w.children) do walk(child, visit) end end
local function texts(root)
    local t = {}
    walk(root, function(w) if w.class == "TextBlock" then t[#t + 1] = w.text end end)
    return table.concat(t, "|")
end
local function button(root, id)
    local found
    walk(root, function(w) if w.own:find("_" .. id, 1, true) then found = w end end)
    return found
end
local T = {}

function T.shows_bases_and_recent_points()
    local s = boot()
    local root = s.open()
    assert(texts(root) == "Bases|Base 2|1 km N|Recent|Travel points you use on the map appear here.", texts(root))
    assert(root.children[1].visibility == 4)
    local dunes, hills = { location_id = "11", name = "Dunes", detail = "2 km S" }, { location_id = "12", name = "Hills", detail = "3 km S", favourite = true }
    s.list = { bases = {}, dropped = {}, players = { { location_id = "11", name = "Ann", detail = "5 m from Dunes" } }, favourites = {}, recent = { dunes }, note = "Careful" }
    s.ui.refresh() s.run()
    assert(texts(root) == "Careful|Bases|No other base.|Players|Ann|5 m from Dunes|Recent|Dunes|2 km S|☆", texts(root))
    s.list = { bases = {}, dropped = { { location_id = "11", name = "Your bag", detail = "9 m from Dunes" } }, players = {}, favourites = { hills }, recent = {}, back = dunes } s.ui.refresh() s.run()
    assert(texts(root) == "Dropped|Your bag|9 m from Dunes|Go back|Dunes|2 km S|Bases|No other base.|Favourites|Hills|3 km S|★|Recent|Travel points you use on the map appear here.", texts(root))
    hooks.Click({ get = function() return button(root, "star_12") end })
    assert(s.picks[1] == "star 12")
end
function T.only_draws_when_something_changed()
    local s = boot()
    local root, window = s.open()
    local before = s.lists
    s.run(50) assert(s.lists == before)
    s.here = nil s.run()
    assert(root.children[1].visibility == 1)
    s.here = "A" s.run()
    assert(root.children[1].visibility == 4 and #root.children == 1)
    window.hidden = true before = s.lists s.ui.refresh() s.run()
    assert(s.lists == before)
    window.hidden = false s.run()
    assert(s.lists == before + 1, "opening the window again reads the places again")
    window.freed = true s.run(50)
end
function T.click_reports_the_place_once()
    local s = boot()
    local b = button(s.open(), "go_1B")
    local function click(w) hooks.Click({ get = function() return w end }) end
    click(b) click(b) click(widget("WBP_Menu_btn_C", "Stash_btn_chest_keep_4"))
    assert(table.concat(s.picks, ",") == "1B", table.concat(s.picks, ","))
end
function T.buttons_light_up_under_the_mouse()
    local s = boot()
    local b = button(s.open(), "go_1B")
    local back = b.parent.children[1]
    b.over = true hooks.Hover({ get = function() return b end }) s.run(1)
    assert(back.brush.G > 0.2)
    b.over = false s.run(1)
    assert(back.brush.G < 0.1)
end
function T.skips_templates()
    local s = boot()
    local root = s.open("/Game/Pal/Template")
    s.run(40)
    assert(#root.children == 0)
end
function T.map_shows_the_list_at_a_travel_point_or_in_a_base()
    local s = boot()
    s.here = nil
    local root, map = s.open(nil, "WBP_Map_Base_C")
    local function shown() return root.children[1].visibility == 4 end
    assert(not shown(), "opened with the map key outside a base")
    map["Can Fast Travel"] = true s.run()
    assert(shown() and texts(root):find("Base 2"))
    local function click() clock = clock + 1 hooks.Click({ get = function() return button(root, "go_1B") end }) return s.picks[#s.picks] end
    assert(click() == "1B map", s.picks[1])
    map["Can Fast Travel"], s.here = false, "A" s.run()
    assert(shown() and click() == "1B", "opened with the map key inside a base")
    map["For Respawn"] = true s.run() assert(not shown(), "choosing where to respawn")
    map["For Respawn"] = false s.run() assert(shown())
    map.hidden = true s.ui.close_map() assert(not s.closed)
    map.hidden = false s.ui.close_map() assert(s.closed)
end
function T.a_window_can_be_turned_off()
    assert(loadfile(SCRIPTS .. "/config.lua")().inventory.enabled == false)
    boot()
    assert(notify.WBP_InventoryEquipment_C and notify.WBP_Map_Base_C)
    config.inventory.enabled = false
    notify = {} require("ui").start({})
    assert(not notify.WBP_InventoryEquipment_C and notify.WBP_Map_Base_C)
end
return T
