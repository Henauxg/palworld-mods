-- Text, buttons and search fields in the game's own style.
--
-- Nothing here keeps a reference to a widget: the game frees windows at any time, and touching a freed one crashes it.
-- Code that needs a widget later keeps its path and looks it up again.
local unreal = require("unreal")

local W = {}

local PREFIX = require("mod") .. "_"
local BUTTON_ASSET = "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/WBP_Menu_btn"
local BUTTON_CLASS = BUTTON_ASSET .. ".WBP_Menu_btn_C"
local CLICK, HOVER = BUTTON_CLASS .. ":AnmEvent_Click", BUTTON_CLASS .. ":AnmEvent_Hover"
local GAME_TEXT = "BP_PalTextBlock_C"
local TEXT_FIELD = "/Script/Pal.PalEditableTextBox"
local DOUBLE_EVENT_S = 0.3    -- the game can report one click twice
local KEY_RELEASE_TICKS = 10  -- the key that leaves a field is still down for a moment
local DARK, LIT = { R = 0.02, G = 0.05, B = 0.07, A = 0.85 }, { R = 0.03, G = 0.3, B = 0.55, A = 0.95 }
local FIELD, FIELD_ACTIVE = { R = 0.03, G = 0.06, B = 0.08, A = 1 }, { R = 0.04, G = 0.12, B = 0.18, A = 1 }

W.VISIBLE, W.COLLAPSED, W.NO_MOUSE, W.ONLY_CHILDREN = 0, 1, 3, 4    -- what a widget shows, and what the mouse can hit
W.FILL, W.LEFT, W.CENTER, W.RIGHT = 0, 1, 2, 3
W.COLORS = {
    text = { R = 1, G = 1, B = 1, A = 1 },
    dim = { R = 0.4, G = 0.5, B = 0.55, A = 1 },
    title = { R = 0.2, G = 0.8, B = 1, A = 1 },
    good = { R = 0.3, G = 1, B = 0.4, A = 1 },
    ok = { R = 0.3, G = 1, B = 0.4, A = 1 },
    missing = { R = 1, G = 0.4, B = 0.1, A = 1 },
    extra = { R = 1, G = 0.8, B = 0.2, A = 1 },
    problem = { R = 1, G = 0.2, B = 0.2, A = 1 },
}

local tick = 0
local counter = 0
local font_path               -- a game text to copy the font from; false when there is none
local hovered                 -- path of the lit button
local hooked_address
W.times_hooked = 0
local last_click = {}
local text_fields = {}        -- paths of all text fields, as keys
local keys_off = false        -- whether the keys of the game's menus are off
local typing_until = 0
local logged = {}

function W.log_once(text)
    if not logged[text] then unreal.log(text) end
    logged[text] = true
end

function W.name_of(object) return object:GetFName():ToString() end
function W.path_of(object) return object:GetFullName():match("^%S+%s+(.+)$") end

-- The first child that this mod created with a name that starts with `name`.
function W.child_of(root, name)
    for i = 0, root:GetChildrenCount() - 1 do
        local child = root:GetChildAt(i)
        if unreal.valid(child) and W.name_of(child):find(PREFIX .. name, 1, true) == 1 then return child end
    end
end

-- `kind` is a class in UMG, or the full path of another widget class.
function W.create(tree, kind, name)
    counter = counter + 1
    local path = kind:find("/", 1, true) and kind or "/Script/UMG." .. kind
    local class = StaticFindObject(path)
    assert(unreal.valid(class), "missing widget class " .. path)
    local widget = StaticConstructObject(class, tree, FName(PREFIX .. name .. "_" .. counter), 0, 0, false, false, nil)
    assert(unreal.valid(widget), "could not create " .. name)
    return widget
end

-- The path of a game text that uses the game's own font, or false.
local function find_font()
    local texts = FindAllOf(GAME_TEXT) or {}
    local function uses_game_font(text)
        local object = text.Font.FontObject
        if not unreal.valid(object) then return false end
        local font = object:GetFullName()
        if font:find("Roboto", 1, true) then return false end
        W.log_once("using the font " .. font)
        return true
    end
    if texts[1] and unreal.valid(texts[1]) then
        local default = W.path_of(texts[1]:GetClass()):gsub("%.([^.]+)$", ".Default__%1")
        local object = StaticFindObject(default)
        if unreal.valid(object) and uses_game_font(object) then return default end
    end
    for _, text in ipairs(texts) do
        if unreal.valid(text) and uses_game_font(text) then return W.path_of(text) end
    end
    W.log_once("the game's font was not found")
    return false
end

local function copy_game_font(block)
    if font_path == false then return end
    local source = font_path and StaticFindObject(font_path)
    if not unreal.valid(source) then
        font_path = find_font()
        source = font_path and StaticFindObject(font_path)
    end
    if unreal.valid(source) then block:SetFont(source.Font) else font_path = false end
end

function W.text(tree, text, size, color, name)
    local block = W.create(tree, "TextBlock", name or "text")
    block:SetText(FText(text))
    local ok, problem = pcall(copy_game_font, block)
    if not ok then
        font_path = false
        W.log_once("could not use the game's font: " .. tostring(problem))
    end
    local font = block.Font    -- the block's own copy, so the game's text keeps its size
    font.Size = size
    block:SetFont(font)
    block:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
    return block
end

-- Puts a widget on top of the others in an Overlay.
function W.add_layer(overlay, widget, across, down, sides, ends)
    local slot = overlay:AddChildToOverlay(widget)
    slot:SetHorizontalAlignment(across)
    slot:SetVerticalAlignment(down)
    slot:SetPadding({ Left = sides, Top = ends, Right = sides, Bottom = ends })
end

-- Puts a widget on a canvas. x and y are measured from the centre of the screen.
function W.place(canvas, widget, x, y, order)
    local slot = canvas:AddChildToCanvas(widget)
    slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
    slot:SetPosition({ X = x, Y = y })
    slot:SetAutoSize(true)
    slot:SetZOrder(order)
end

-- An empty button, as an Overlay to add what it shows to. `id` comes back in the click handler.
-- The game's button is almost transparent and only catches the mouse. The look comes from the layers around it.
function W.button(tree, id)
    local cell = W.create(tree, "Overlay", "cell")
    local back = W.create(tree, "Border", "back")
    W.add_layer(cell, back, W.FILL, W.FILL, 0, 0)
    back:SetBrushColor(DARK)
    back:SetVisibility(W.NO_MOUSE)
    local button = W.create(tree, BUTTON_CLASS, "btn_" .. id)
    W.add_layer(cell, button, W.FILL, W.FILL, 0, 0)
    button:SetRenderOpacity(0.02)
    return cell
end

local function light(button, on) button:GetParent():GetChildAt(0):SetBrushColor(on and LIT or DARK) end

-- Turns the lit button off when the mouse left it.
local function check_hover()
    local button = StaticFindObject(hovered)
    if unreal.valid(button) then
        if button:IsHovered() then return end
        light(button, false)
    end
    hovered = nil
end

local function on_hover(self)
    local button = self:get()
    if W.name_of(button):find(PREFIX, 1, true) ~= 1 then return end
    local path = W.path_of(button)
    if path == hovered then return end
    if not unreal.valid(StaticFindObject(path)) then return W.log_once("can't look up a button, so buttons don't light up") end
    local before = hovered and StaticFindObject(hovered)
    if unreal.valid(before) then light(before, false) end
    light(button, true)
    hovered = path
end

local function guarded(what, run)
    return function(self)
        local ok, problem = pcall(run, self)
        if not ok then W.log_once(what .. " failed: " .. tostring(problem)) end
    end
end

-- `handler(id, path)` runs on every click, with the path of the button. `pause_of(id)` can return how long, in seconds, a second click is ignored.
-- The game can unload the button class and load it again as a new object, which needs new hooks, so call this before
-- creating buttons.
function W.hook_buttons(handler, pause_of)
    LoadAsset(BUTTON_ASSET)
    local event = StaticFindObject(CLICK)
    assert(unreal.valid(event), "the game's button has no click event")
    if event:GetAddress() == hooked_address then return end
    RegisterHook(CLICK, guarded("button", function(self)
        local id, now = W.name_of(self:get()):match("^" .. PREFIX .. "btn_(.+)_%d+$"), os.clock()
        if not id then return end
        local pause = pause_of and pause_of(id) or DOUBLE_EVENT_S
        if now - (last_click[id] or -pause) < pause then return end
        last_click[id] = now
        handler(id, W.path_of(self:get()))
    end))
    hooked_address, W.times_hooked = event:GetAddress(), W.times_hooked + 1
    local ok, problem = pcall(RegisterHook, HOVER, guarded("hover", on_hover))
    if not ok then W.log_once("buttons don't light up: " .. tostring(problem)) end
end

local function paint(slate_color, color)
    local target = slate_color.SpecifiedColor
    target.R, target.G, target.B, target.A = color.R, color.G, color.B, color.A
    slate_color.ColorUseRule = 0
end

-- The field takes its look from its style once, when it is added to the window.
local function style_field(field, sample)
    local style = field.WidgetStyle
    for _, state in ipairs({ "Normal", "Hovered", "Focused", "ReadOnly" }) do
        paint(style["BackgroundImage" .. state].TintColor, state == "Focused" and FIELD_ACTIVE or FIELD)
    end
    for _, part in ipairs({ "ForegroundColor", "FocusedForegroundColor" }) do paint(style[part], W.COLORS.text) end
    local text = style.TextStyle
    paint(text.ColorAndOpacity, W.COLORS.text)
    text.Font.Size = 12
    if unreal.valid(sample.Font.FontObject) then
        text.Font.FontObject, text.Font.TypefaceFontName = sample.Font.FontObject, sample.Font.TypefaceFontName
    end
end

-- A text field. `hint` shows while it is empty.
function W.field(tree, name, hint)
    local field = W.create(tree, TEXT_FIELD, name)
    field:SetHintText(FText(hint))
    local ok, problem = pcall(style_field, field, W.text(tree, "", 12, W.COLORS.text))
    if not ok then W.log_once("could not style a search field: " .. tostring(problem)) end
    text_fields[W.path_of(field)] = true
    return field
end

-- The game's menus also get every key typed in a field, so Backspace would close the window. Their keys are off while the
-- player types.
local function watch_typing()
    for path in pairs(text_fields) do
        local field = StaticFindObject(path)
        if not unreal.valid(field) then
            text_fields[path] = nil
        elseif field:HasFocusedDescendants() then
            typing_until = tick + KEY_RELEASE_TICKS
        end
    end
    local typing = tick < typing_until
    if typing ~= keys_off and unreal.set_menu_keys(not typing) then keys_off = typing end
end

-- Call this often.
function W.tick()
    tick = tick + 1
    if keys_off or next(text_fields) then watch_typing() end
    if hovered then check_hover() end
end

return W
