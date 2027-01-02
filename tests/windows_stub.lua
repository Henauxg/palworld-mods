-- A stand-in for the game's windows. The widgets only accept the calls real ones have.
local S = {}
local function name(s) return { ToString = function() return s end } end
local address = 0
function S.widget(class, own_name, extra)
    address = address + 1
    local w = { children = {}, class = class, own = own_name, at = address, texts = nil, Font = {} }
    function w:IsValid() return true end
    function w:GetFName() return name(own_name) end
    function w:GetFullName() return class .. " " .. (extra or "/Engine/Transient.X") .. "." .. own_name end
    function w:GetClass() return { GetFName = function() return name(class) end } end
    function w:GetAddress() return w.at end
    function w:GetChildrenCount() return #w.children end
    function w:GetChildAt(i) return w.children[i + 1] end
    local function add(_, child)
        w.children[#w.children + 1] = child
        child.parent = w
        return setmetatable({}, { __index = function(_, k) return function(_, v) child["slot" .. k] = v end end })
    end
    if class == "CanvasPanel" then w.AddChildToCanvas = add end
    if class == "Overlay" then w.AddChildToOverlay = add end
    if class == "HorizontalBox" then w.AddChildToHorizontalBox = add end
    if class == "ScrollBox" then w.AddChild = add end
    function w:RemoveFromParent()
        for i, child in ipairs(w.parent.children) do if child == w then table.remove(w.parent.children, i) return end end
    end
    if class == "VerticalBox" then
        w.AddChildToVerticalBox = add
        function w:ClearChildren() w.children = {} end
    end
    if class == "Border" or class == "SizeBox" then w.SetContent = add end
    if class == "SizeBox" then
        function w:SetWidthOverride(v) w.width = v end
        function w:SetMaxDesiredHeight() end
    end
    if class == "Border" then function w:SetBrushColor(c) w.brush = c end function w:SetPadding() end end
    if class == "TextBlock" then
        function w:SetText(t) w.text = t end
        function w:SetFont(f) local copy = {} for k, v in pairs(f) do copy[k] = v end w.Font = copy end
        function w:SetColorAndOpacity(c) w.color = c.SpecifiedColor end
        function w:SetAutoWrapText() end
    end
    if class == "Image" then w.shown = true end
    if class == "PalEditableTextBox" then
        local function slate() return { SpecifiedColor = {} } end
        w.typed, w.WidgetStyle = "", { ForegroundColor = slate(), FocusedForegroundColor = slate(), TextStyle = { ColorAndOpacity = slate(), Font = {} } }
        for _, state in ipairs({ "Normal", "Hovered", "Focused", "ReadOnly" }) do w.WidgetStyle["BackgroundImage" .. state] = { TintColor = slate() } end
        function w:SetHintText(t) w.hint = t end
        function w:SetText(t) w.typed = t end
        function w:HasFocusedDescendants() return w.focused == true end
        function w:GetText() return name(w.typed) end
    end
    if class == "SizeBox" then function w:SetHeightOverride(v) w.height = v end end
    if class == "WBP_Menu_btn_C" then function w:IsHovered() return w.hovered == true end end
    function w:GetParent() return w.parent end
    function w:IsVisible() return not w.hidden end
    function w:SetVisibility(v) w.visibility = v end
    function w:SetRenderOpacity() end
    return w
end

local BUTTON = "WBP_Menu_btn_C"
local world, hooks, hovers, notify, logs, state
function S.window(root_class, outer)
    local root = S.widget(root_class or "CanvasPanel", "Root")
    local w = S.widget("Window", "W" .. address, outer)
    state.objects[w:GetFullName():match(" (.+)$")] = w
    w.container = "chest" .. address
    w.WidgetTree = { IsValid = function() return true end, RootWidget = root }
    w.WBP_IngameMenu_Chest = w
    return w, root
end

-- Loads the mod's real ui.lua. Everything a test can look at or change is in the table it returns:
-- world (windows by class), hooks, hovers, notify, logs, objects (by path), keys, and clock, slow and event_at.
function S.boot()
    for _, name in ipairs({ "ui", "panels", "widgets", "windows", "unreal" }) do package.loaded[name] = nil end
    local s = { slow = 0, event_at = 1, keys = {} }
    world, hooks, hovers, notify, logs = { WBP_ItemChest_C = {}, WBP_InventoryEquipment_C = {}, WBP_PalStorageMenu_C = {} }, {}, {}, {}, {}
    state, s.objects, s.clock = s, {}, 100
    s.world, s.hooks, s.hovers, s.notify, s.logs = world, hooks, hovers, notify, logs
    FName = function(s) return s end
    FText = function(s) return s end
    LoadAsset = function() end
    FindAllOf = function(class) return s.world[class] end
    NotifyOnNewObject = function(path, f) notify[path:match("%.([%w_]+)$")] = f end
    RegisterHook = function(path, f) local to = path:find("Hover") and hovers or hooks to[#to + 1] = f end
    StaticFindObject = function(path)
        if path:find("^/Engine/Transient") or path:find("Default__") then return s.objects[path] end
        if path:find("AnmEvent_Click") then return { IsValid = function() return true end, GetAddress = function() return s.event_at end } end
        return { IsValid = function() return true end, class = path:match("%.([%w_]+)$") }
    end
    StaticConstructObject = function(class, _, own_name)
        local w = S.widget(class.class, own_name)
        s.objects[w:GetFullName():match(" (.+)$")] = w
        return w
    end
    os.clock = function() s.clock = s.clock + s.slow return s.clock end
    local unreal = require("unreal")
    unreal.log = function(t) logs[#logs + 1] = t end
    unreal.set_menu_keys = function(on) if s.keys.broken then return false end s.keys[#s.keys + 1] = tostring(on) return true end
    local ui, got = require("ui"), {}
    ui.start({ command = function(command, panel, arg) got[#got + 1] = panel .. ":" .. command .. (arg > 0 and arg or "") end,
        row = function(action, row) got[#got + 1] = action .. row end,
        text = function(text) got[#got + 1] = "text " .. tostring(text) end })
    local function run(n) for _ = 1, n or 6 do ui.tick() end end
    s.ui, s.got, s.run = ui, got, run
    return ui, got, run, s
end
function S.open(class, run, ...)
    local w, root = S.window(...)
    table.insert(state.world[class], w)
    notify[class]()
    run()
    return root, w
end
function S.walk(w, visit) visit(w) for _, child in ipairs(w.children) do S.walk(child, visit) end end
-- The buttons in the strip, by command.
function S.buttons(root)
    local found, count = {}, 0
    S.walk(root.children[1], function(w)
        if w.class == BUTTON then found[w.own:match("^%a+_btn_%a+_(%a+)")] = w count = count + 1 end
    end)
    return found, count
end
function S.back_of(root)
    local column = root.children[1].children[1].children[1]
    return column.children[#column.children]
end
function S.answer(root)
    local texts = {}
    for i, line in ipairs(S.back_of(root).children[1].children) do texts[i] = line.text end
    return table.concat(texts, "|")
end
function S.click(button) for _, hook in ipairs(hooks) do hook({ get = function() return button end }) end end

function S.side_list(root) return root.children[2].children[1].children[1].children[1] end
function S.side_button(root, command)
    local found
    S.walk(root.children[2], function(w) if w.class == BUTTON and w.own:find("_" .. command .. "_") then found = w end end)
    return found
end
function S.field_in(root)
    local found
    S.walk(root, function(w) if w.class == "PalEditableTextBox" then found = w end end)
    return found
end
return S
