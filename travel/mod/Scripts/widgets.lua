-- Text and buttons in the game's own style.
--
-- Nothing here keeps a reference to a widget: the game frees windows at any time, and touching a freed one crashes it.
-- Code that needs a widget later keeps its path and looks it up again.
local game = require("game")

local W = {}

local PREFIX = "Travel_"
local BUTTON_ASSET = "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/WBP_Menu_btn"
local BUTTON_CLASS = BUTTON_ASSET .. ".WBP_Menu_btn_C"
local CLICK, HOVER = BUTTON_CLASS .. ":AnmEvent_Click", BUTTON_CLASS .. ":AnmEvent_Hover"
local GAME_TEXT = "BP_PalTextBlock_C"
local DOUBLE_EVENT_S = 0.3    -- the game can report one click twice
local FILL = 0
local FILL_SIZE = 1           -- ESlateSizeRule::Fill
local DARK, LIT = { R = 0.02, G = 0.05, B = 0.07, A = 0.85 }, { R = 0.03, G = 0.3, B = 0.55, A = 0.95 }

W.HIDDEN, W.NO_MOUSE, W.SHOWN = 1, 3, 4
W.COLORS = {
    text = { R = 1, G = 1, B = 1, A = 1 },
    dim = { R = 0.4, G = 0.5, B = 0.55, A = 1 },
    title = { R = 0.2, G = 0.8, B = 1, A = 1 },
    problem = { R = 1, G = 0.4, B = 0.1, A = 1 },
}

local counter = 0
local font_path               -- a game text to copy the font from; false when there is none
local hovered                 -- path of the lit button
local hooked_address
local last_click = {}
local logged = {}

local function log_once(text)
    if not logged[text] then game.log(text) end
    logged[text] = true
end

function W.name_of(object) return object:GetFName():ToString() end
function W.path_of(object) return object:GetFullName():match("^%S+%s+(.+)$") end

function W.child_of(root, name)
    for i = 0, root:GetChildrenCount() - 1 do
        local child = root:GetChildAt(i)
        if game.valid(child) and W.name_of(child):find(PREFIX .. name, 1, true) == 1 then return child end
    end
end

-- `kind` is a class in UMG, or the full path of another widget class.
function W.create(tree, kind, name)
    counter = counter + 1
    local path = kind:find("/", 1, true) and kind or "/Script/UMG." .. kind
    local class = StaticFindObject(path)
    assert(game.valid(class), "missing widget class " .. path)
    local widget = StaticConstructObject(class, tree, FName(PREFIX .. name .. "_" .. counter), 0, 0, false, false, nil)
    assert(game.valid(widget), "could not create " .. name)
    return widget
end

local function find_font()
    local texts = FindAllOf(GAME_TEXT) or {}
    local function uses_game_font(text)
        local object = text.Font.FontObject
        return game.valid(object) and not object:GetFullName():find("Roboto", 1, true)
    end
    if texts[1] and game.valid(texts[1]) then
        local default = W.path_of(texts[1]:GetClass()):gsub("%.([^.]+)$", ".Default__%1")
        local object = StaticFindObject(default)
        if game.valid(object) and uses_game_font(object) then return default end
    end
    for _, text in ipairs(texts) do
        if game.valid(text) and uses_game_font(text) then return W.path_of(text) end
    end
    return false
end

local function copy_game_font(block)
    if font_path == false then return end
    local source = font_path and StaticFindObject(font_path)
    if not game.valid(source) then
        font_path = find_font()
        source = font_path and StaticFindObject(font_path)
    end
    if game.valid(source) then block:SetFont(source.Font) else font_path = false end
end

function W.text(tree, text, size, color)
    local block = W.create(tree, "TextBlock", "text")
    block:SetText(FText(text))
    local ok, problem = pcall(copy_game_font, block)
    if not ok then
        font_path = false
        log_once("could not use the game's font: " .. tostring(problem))
    end
    local font = block.Font    -- the block's own copy, so the game's text keeps its size
    font.Size = size
    block:SetFont(font)
    block:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
    block:SetAutoWrapText(true)
    return block
end

local function padding(left, top, right, bottom) return { Left = left, Top = top, Right = right, Bottom = bottom } end

function W.add(column, widget, left, top, right, bottom)
    column:AddChildToVerticalBox(widget):SetPadding(padding(left, top, right, bottom))
    return widget
end

local function add_layer(overlay, widget, sides, ends)
    local slot = overlay:AddChildToOverlay(widget)
    slot:SetHorizontalAlignment(FILL)
    slot:SetVerticalAlignment(FILL)
    slot:SetPadding(padding(sides, ends, sides, ends))
end

-- A button with a name and, with `detail`, a dim line under it. `id` comes back in the click handler.
-- The game's button is almost transparent and only catches the mouse. The look comes from the layers around it.
function W.button(tree, id, text, detail)
    local cell = W.create(tree, "Overlay", "cell")
    local back = W.create(tree, "Border", "back")
    add_layer(cell, back, 0, 0)
    back:SetBrushColor(DARK)
    back:SetVisibility(W.NO_MOUSE)
    local button = W.create(tree, BUTTON_CLASS, "btn_" .. id)
    add_layer(cell, button, 0, 0)
    button:SetRenderOpacity(0.02)
    local lines = W.create(tree, "VerticalBox", "lines")
    W.add(lines, W.text(tree, text, 10, W.COLORS.text), 0, 0, 0, 0)
    if detail then W.add(lines, W.text(tree, detail, 8, W.COLORS.dim), 0, 0, 0, 0) end
    add_layer(cell, lines, 7, 4)
    lines:SetVisibility(W.NO_MOUSE)
    return cell
end

-- Two widgets side by side. The second gets a fixed width.
function W.row(tree, wide, narrow, width)
    local line = W.create(tree, "HorizontalBox", "row")
    line:AddChildToHorizontalBox(wide):SetSize({ Value = 1, SizeRule = FILL_SIZE })
    local box = W.create(tree, "SizeBox", "narrow")
    box:SetWidthOverride(width)
    box:SetContent(narrow)
    line:AddChildToHorizontalBox(box):SetPadding(padding(3, 0, 0, 0))
    return line
end

function W.heading(tree, text)
    local back = W.create(tree, "Border", "heading")
    back:SetBrushColor({ R = 0, G = 0, B = 0, A = 0.85 })
    back:SetContent(W.text(tree, text, 12, W.COLORS.title))
    return back
end

local function light(button, on) button:GetParent():GetChildAt(0):SetBrushColor(on and LIT or DARK) end

local function on_hover(self)
    local button = self:get()
    if W.name_of(button):find(PREFIX, 1, true) ~= 1 then return end
    local path = W.path_of(button)
    if path == hovered or not game.valid(StaticFindObject(path)) then return end
    local before = hovered and StaticFindObject(hovered)
    if game.valid(before) then light(before, false) end
    light(button, true)
    hovered = path
end

-- Turns the lit button off when the mouse left it. Call it often.
function W.check_hover()
    if not hovered then return end
    local button = StaticFindObject(hovered)
    if game.valid(button) then
        if button:IsHovered() then return end
        light(button, false)
    end
    hovered = nil
end

-- `handler(id)` runs on every click. The game can unload the button class and load it again as a new object,
-- which needs new hooks, so call this before creating buttons.
function W.hook_buttons(handler)
    LoadAsset(BUTTON_ASSET)
    local event = StaticFindObject(CLICK)
    assert(game.valid(event), "the game's button has no click event")
    if event:GetAddress() == hooked_address then return end
    local function guarded(what, run)
        return function(self)
            local ok, problem = pcall(run, self)
            if not ok then log_once(what .. " failed: " .. tostring(problem)) end
        end
    end
    RegisterHook(CLICK, guarded("button", function(self)
        local id = W.name_of(self:get()):match("^" .. PREFIX .. "btn_(.+)_%d+$")
        local now = os.clock()
        if not id or now - (last_click[id] or -DOUBLE_EVENT_S) < DOUBLE_EVENT_S then return end
        last_click[id] = now
        handler(id)
    end))
    hooked_address = event:GetAddress()
    local ok, problem = pcall(RegisterHook, HOVER, guarded("hover", on_hover))
    if not ok then log_once("buttons don't light up: " .. tostring(problem)) end
end

return W
