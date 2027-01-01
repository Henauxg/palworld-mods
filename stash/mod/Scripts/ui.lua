-- Buttons and side panels, added to the chest and inventory windows.
--
-- Nothing here keeps a reference to a widget: the game frees windows at any time, and touching a freed one crashes it.
-- Code that needs a widget later keeps its path and looks it up again.
-- A button's own name says what it does: Stash_btn_<window>_<command>_<argument>_<number>,
-- or Stash_row_<action>_<row>_<number> in a row of a panel.
local config = require("config")
local game = require("game")
local labels = require("labels")

local U = {}

local BUTTON_ASSET = "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/WBP_Menu_btn"
local BUTTON_CLASS = BUTTON_ASSET .. ".WBP_Menu_btn_C"
local CLICK, HOVER = BUTTON_CLASS .. ":AnmEvent_Click", BUTTON_CLASS .. ":AnmEvent_Hover"
local GAME_TEXT = "BP_PalTextBlock_C"
local TEXT_FIELD = "/Script/Pal.PalEditableTextBox"
local SEARCH_HINT = "Name, job or level: anubis, mining 3, lv 40"
local FILTER_HINT = "Search an item"
local PANEL, SIDE, DETAILS, ROWS = "Stash_panel", "Stash_side", "Stash_details", "Stash_rows"
local CANVAS = "Stash_canvas"
local SIDE_WIDTH, SIDE_MAX_HEIGHT = 600, 700
local SEARCH_BUTTON, SEARCH_HEIGHT = 80, 42
local ATTACH_AT_TICKS = { 1, 4, 10, 25, 50 }    -- a new window can need some time before it is complete
local BUILD_S = 0.008         -- time for new rows in one tick, so the game stays smooth
local KEY_RELEASE_TICKS = 10  -- the key that leaves a field is still down for a moment
local DOUBLE_EVENT_S = 0.3    -- the game can report one click twice
local ROW_DOUBLE_EVENT_S = 0.1
local CONFIRM_S = 5
local FILL, LEFT, CENTER, RIGHT = 0, 1, 2, 3
local VISIBLE, COLLAPSED, HIT_TEST_INVISIBLE, ONLY_CHILDREN_HIT = 0, 1, 3, 4
local DARK, LIT = { R = 0.02, G = 0.05, B = 0.07, A = 0.85 }, { R = 0.03, G = 0.3, B = 0.55, A = 0.95 }
local FIELD, FIELD_ACTIVE = { R = 0.03, G = 0.06, B = 0.08, A = 1 }, { R = 0.04, G = 0.12, B = 0.18, A = 1 }
local ROW_BACKS = { { R = 0.03, G = 0.05, B = 0.07, A = 1 }, { R = 0.015, G = 0.025, B = 0.035, A = 1 } }
local COLORS = {
    text = { R = 1, G = 1, B = 1, A = 1 },
    dim = { R = 0.4, G = 0.5, B = 0.55, A = 1 },
    title = { R = 0.2, G = 0.8, B = 1, A = 1 },
    good = { R = 0.3, G = 1, B = 0.4, A = 1 },
    ok = { R = 0.3, G = 1, B = 0.4, A = 1 },
    missing = { R = 1, G = 0.4, B = 0.1, A = 1 },
    extra = { R = 1, G = 0.8, B = 0.2, A = 1 },
    problem = { R = 1, G = 0.2, B = 0.2, A = 1 },
}

local REPLACES_A_LIST = { request = true }
local ONLY_SHOWS = { help = true }
local KEYS = { restock = "restock", deposit = "deposit", refill = "refill", keep = "save_keep", request = "request" }

local ITEMS = { title = "My items", commands = { "restock", "deposit", "refill", "edit", "stock" } }
local GOLD = { title = "My gold", commands = { "storegold", "takegold" } }
local CHEST = { title = "This chest", commands = { "setup" } }
local HELP = { commands = { "help" } }

-- Answers longer than `lines_under_buttons` open beside the buttons.
local WINDOWS = {
    chest = {
        class = "WBP_ItemChest_C",
        path = "/Game/Pal/Blueprint/UI/MapObject/ItemChest/WBP_ItemChest.WBP_ItemChest_C",
        part = function(window) return window.WBP_IngameMenu_Chest end,
        groups = { ITEMS, GOLD, CHEST, HELP },
        lines_under_buttons = 4,
    },
    inventory = {
        class = "WBP_InventoryEquipment_C",
        path = "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/InventoryEquipment/WBP_InventoryEquipment.WBP_InventoryEquipment_C",
        part = function(window) return window end,
        groups = { ITEMS, GOLD, HELP },
        lines_under_buttons = 8,
    },
    palbox = {
        class = "WBP_PalStorageMenu_C",
        path = "/Game/Pal/Blueprint/UI/PalStorage/WBP_PalStorageMenu.WBP_PalStorageMenu_C",
        part = function(window) return window end,
        groups = {},
        search = true,        -- has a search field, with the side panel under it
        spot = config.palbox,
        lines_under_buttons = 4,
    },
}
if not config.palbox.enabled then WINDOWS.palbox = nil end

local on_command, on_row, on_text
local tick = 0
local counter = 0
local tries = {}              -- { since, done }: attempts to add the panel, by window name
local messages = {}           -- { text, style } entries to show, by window name
local unshown = {}            -- windows whose entries changed
local hooked_address
local last_click, armed = {}, {}
local last_command = {}       -- by window name
local details_open = {}       -- by window name
local panel_window            -- name of the window the side panel was opened in
local panel_paths = {}        -- paths of the windows that have it
local panel_layout
local attached = {}           -- window names by path, for the windows that have the buttons
local panel_rows = {}         -- the rows of the open panel
local filter, filter_path = "", nil    -- the text in the panel's own search field, and the field
local text_fields = {}        -- paths of all text fields, as keys
local keys_off = false        -- whether the keys of the game's menus are off
local typing_until = 0
local panel_closing = false
local pending                 -- { rows, next }: rows still to build
local hovered                 -- path of the lit button
local fields = {}             -- paths of the search fields, by window path
local typed                   -- the text in the search field on the screen; nil when there is none
local font_path               -- a game text to copy the font from; false when there is none
local logged = {}

local function log_once(text)
    if not logged[text] then game.log(text) end
    logged[text] = true
end

local function name_of(object) return object:GetFName():ToString() end
local function path_of(object) return object:GetFullName():match("^%S+%s+(.+)$") end

local function child_of(root, prefix)
    for i = 0, root:GetChildrenCount() - 1 do
        local child = root:GetChildAt(i)
        if game.valid(child) and name_of(child):find(prefix, 1, true) == 1 then return child end
    end
end

local function place_of(window, object)
    local part = window.part(object)
    local tree = game.valid(part) and part.WidgetTree
    local root = tree and game.valid(tree) and tree.RootWidget
    if not (root and game.valid(root)) then return nil end
    return { root = window.search and child_of(root, CANVAS) or root, tree = tree, object = object }
end

-- Every window of this kind in memory. Blueprint templates live under /Game and are skipped.
local function places(window)
    local found = {}
    for _, object in ipairs(FindAllOf(window.class) or {}) do
        if game.valid(object) and object:GetFullName():find("/Engine/Transient", 1, true) then
            found[#found + 1] = place_of(window, object)
        end
    end
    return found
end

-- The game keeps closed windows in memory for a while, so prefer the ones on the screen.
local function open_places(window_name)
    local known, shown = {}, {}
    for path, name in pairs(attached) do
        local object = name == window_name and StaticFindObject(path)
        known[#known + 1] = game.valid(object) and object:IsVisible() and place_of(WINDOWS[name], object) or nil
    end
    if #known > 0 then return known end
    local all = places(WINDOWS[window_name])
    for _, place in ipairs(all) do
        if place.object:IsVisible() then shown[#shown + 1] = place end
    end
    return #shown > 0 and shown or all
end

local function column_of(panel) return panel:GetChildAt(0):GetChildAt(0) end

local function create(tree, class_path, name)
    counter = counter + 1
    local class = StaticFindObject(class_path)
    assert(game.valid(class), "missing widget class " .. class_path)
    local widget = StaticConstructObject(class, tree, FName(name .. "_" .. counter), 0, 0, false, false, nil)
    assert(game.valid(widget), "could not create " .. name)
    return widget
end

-- The path of a game text that uses the game's own font, or false.
local function find_font()
    local texts = FindAllOf(GAME_TEXT) or {}
    local function uses_game_font(text)
        local object = text.Font.FontObject
        if not game.valid(object) then return false end
        local font = object:GetFullName()
        if font:find("Roboto", 1, true) then return false end
        log_once("using the font " .. font)
        return true
    end
    if texts[1] and game.valid(texts[1]) then
        local default = path_of(texts[1]:GetClass()):gsub("%.([^.]+)$", ".Default__%1")
        local object = StaticFindObject(default)
        if game.valid(object) and uses_game_font(object) then return default end
    end
    for _, text in ipairs(texts) do
        if game.valid(text) and uses_game_font(text) then return path_of(text) end
    end
    log_once("the game's font was not found")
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

local function create_text(tree, name, text, size, color)
    local block = create(tree, "/Script/UMG.TextBlock", name)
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
    return block
end

local function add_layer(overlay, widget, across, down, sides, ends)
    local slot = overlay:AddChildToOverlay(widget)
    slot:SetHorizontalAlignment(across)
    slot:SetVerticalAlignment(down)
    slot:SetPadding({ Left = sides, Top = ends, Right = sides, Bottom = ends })
end

-- The game's button is almost transparent and only catches the mouse. The look comes from the layers around it.
-- With `key`, the text moves to the left and the key shows on the right. `key` may be "".
local function create_button(tree, name, text, sides, ends, key, color)
    local cell = create(tree, "/Script/UMG.Overlay", "Stash_cell")
    local back = create(tree, "/Script/UMG.Border", "Stash_back")
    add_layer(cell, back, FILL, FILL, 0, 0)
    back:SetBrushColor(DARK)
    back:SetVisibility(HIT_TEST_INVISIBLE)
    local button = create(tree, BUTTON_CLASS, name)
    add_layer(cell, button, FILL, FILL, 0, 0)
    button:SetRenderOpacity(0.02)
    local label = create_text(tree, "Stash_label", text, 10, color or COLORS.text)
    add_layer(cell, label, key and LEFT or CENTER, CENTER, sides, ends)
    label:SetVisibility(HIT_TEST_INVISIBLE)
    if key and key ~= "" then
        local hint = create_text(tree, "Stash_key", key, 9, COLORS.dim)
        add_layer(cell, hint, RIGHT, CENTER, 6, ends)
        hint:SetVisibility(HIT_TEST_INVISIBLE)
    end
    return cell
end

-- button: { command, text, arg, active }. `arg` is a number that comes back with the click.
local function command_button(tree, window_name, button)
    local command = button.command
    return create_button(tree, string.format("Stash_btn_%s_%s_%d", window_name, command, button.arg or 0),
        button.text or labels[command], 8, 7, KEYS[command] and config.keys[KEYS[command]] or "",
        button.active and COLORS.good)
end

local function spot_of(window) return window.spot or config.buttons end

local function side_width(window_name)
    local window = WINDOWS[window_name]
    return window.search and window.spot.width or SIDE_WIDTH
end

local function place_on(root, widget, x, y, order)
    local slot = root:AddChildToCanvas(widget)
    slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
    slot:SetPosition({ X = x, Y = y })
    slot:SetAutoSize(true)
    slot:SetZOrder(order)
end

local function add_sized(tree, line, widget, width, gap)
    local box = create(tree, "/Script/UMG.SizeBox", "Stash_box")
    box:SetWidthOverride(width)
    local slot = line:AddChildToHorizontalBox(box)
    slot:SetPadding({ Left = gap or 0, Top = 0, Right = 2, Bottom = 0 })
    slot:SetVerticalAlignment(CENTER)
    return box, widget and box:SetContent(widget)
end

local function add_group(tree, column, window_name, group, first)
    local box = create(tree, "/Script/UMG.VerticalBox", "Stash_group")
    column:AddChildToVerticalBox(box):SetPadding({ Left = 0, Top = first and 0 or 10, Right = 0, Bottom = 0 })
    if group.title then
        local heading = create(tree, "/Script/UMG.Border", "Stash_heading")
        heading:SetBrushColor({ R = 0, G = 0, B = 0, A = 0.85 })
        heading:SetVisibility(HIT_TEST_INVISIBLE)
        heading:SetContent(create_text(tree, "Stash_title", group.title, 12, COLORS.title))
        box:AddChildToVerticalBox(heading):SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 4 })
    end
    for _, command in ipairs(group.commands) do
        local button = command_button(tree, window_name, { command = command })
        box:AddChildToVerticalBox(button):SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 4 })
    end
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
    for _, part in ipairs({ "ForegroundColor", "FocusedForegroundColor" }) do paint(style[part], COLORS.text) end
    local text = style.TextStyle
    paint(text.ColorAndOpacity, COLORS.text)
    text.Font.Size = 12
    if game.valid(sample.Font.FontObject) then
        text.Font.FontObject, text.Font.TypefaceFontName = sample.Font.FontObject, sample.Font.TypefaceFontName
    end
end

local function create_field(tree, name, hint)
    local field = create(tree, TEXT_FIELD, name)
    field:SetHintText(FText(hint))
    local ok, problem = pcall(style_field, field, create_text(tree, "Stash_sample", "", 12, COLORS.text))
    if not ok then log_once("could not style a search field: " .. tostring(problem)) end
    text_fields[path_of(field)] = true
    return field
end

local function add_search(tree, column, window_name, width)
    local line = create(tree, "/Script/UMG.HorizontalBox", "Stash_search_line")
    column:AddChildToVerticalBox(line)
    local field = create_field(tree, "Stash_search", SEARCH_HINT)
    add_sized(tree, line, field, width - SEARCH_BUTTON - 12)
    add_sized(tree, line, command_button(tree, window_name, { command = "search" }), SEARCH_BUTTON, 4)
    return path_of(field)
end

-- Returns the path of the search field, if the window has one.
local function build(window_name, window, root, tree)
    local panel, spot = create(tree, "/Script/UMG.SizeBox", PANEL), spot_of(window)
    place_on(root, panel, spot.x, spot.y, 100)
    panel:SetWidthOverride(spot.width)
    local backdrop = create(tree, "/Script/UMG.Border", "Stash_backdrop")
    panel:SetContent(backdrop)
    backdrop:SetBrushColor({ R = 0.01, G = 0.015, B = 0.02, A = spot.background })
    backdrop:SetPadding({ Left = 3, Top = 3, Right = 3, Bottom = 3 })
    local column = create(tree, "/Script/UMG.VerticalBox", "Stash_column")
    backdrop:SetContent(column)
    local field = window.search and add_search(tree, column, window_name, spot.width)
    for i, group in ipairs(window.groups) do add_group(tree, column, window_name, group, i == 1) end
    local back = create(tree, "/Script/UMG.Border", "Stash_answer")
    column:AddChildToVerticalBox(back)
    back:SetBrushColor({ R = 0, G = 0, B = 0, A = 0.6 })
    back:SetVisibility(COLLAPSED)
    back:SetContent(create(tree, "/Script/UMG.VerticalBox", "Stash_lines"))
    return field
end

local function on_click(self)
    local name, now = name_of(self:get()), os.clock()
    local action, index = name:match("^Stash_row_(%a+)_(%d+)_%d+$")
    if action then
        if now - (last_click[action .. index] or -ROW_DOUBLE_EVENT_S) < ROW_DOUBLE_EVENT_S then return end
        last_click[action .. index] = now
        return on_row(action, math.tointeger(tonumber(index)))
    end
    local window_name, command, arg = name:match("^Stash_btn_(%a+)_(%a+)_(%d+)_%d+$")
    if not window_name then return end
    local key = window_name .. command .. arg
    if now - (last_click[key] or -DOUBLE_EVENT_S) < DOUBLE_EVENT_S then return end
    last_click[key] = now
    local close = command == "close" or details_open[window_name] and ONLY_SHOWS[command] and last_command[window_name] == command
    last_command[window_name] = command
    U.clear(window_name)
    if command == "close" then panel_closing = true end
    if close then return end
    if REPLACES_A_LIST[command] and now - (armed[key] or -CONFIRM_S) > CONFIRM_S then
        armed[key] = now
        return U.add(window_name, "Click again to replace the saved list.", "extra")
    end
    armed[key] = nil
    on_command(command, window_name, math.tointeger(tonumber(arg)))
end

local function light(button, on)
    button:GetParent():GetChildAt(0):SetBrushColor(on and LIT or DARK)
end

-- Turns the lit button off when the mouse left it.
local function check_hover()
    local button = StaticFindObject(hovered)
    if game.valid(button) then
        if button:IsHovered() then return end
        light(button, false)
    end
    hovered = nil
end

local function on_hover(self)
    local button = self:get()
    if name_of(button):find("^Stash_") == nil then return end
    local path = path_of(button)
    if path == hovered then return end
    if not game.valid(StaticFindObject(path)) then return log_once("can't look up a button, so buttons don't light up") end
    local before = hovered and StaticFindObject(hovered)
    if game.valid(before) then light(before, false) end
    light(button, true)
    hovered = path
end

local function guarded(what, run)
    return function(self)
        local ok, problem = pcall(run, self)
        if not ok then log_once(what .. " failed: " .. tostring(problem)) end
    end
end

-- The game can unload the button class and load it again as a new object, which needs new hooks.
local function hook_buttons()
    LoadAsset(BUTTON_ASSET)
    local event = StaticFindObject(CLICK)
    assert(game.valid(event), "the game's button has no click event")
    if event:GetAddress() == hooked_address then return end
    RegisterHook(CLICK, guarded("button", on_click))
    hooked_address = event:GetAddress()
    local ok, problem = pcall(RegisterHook, HOVER, guarded("hover", on_hover))
    if not ok then log_once("buttons don't light up: " .. tostring(problem)) end
end

-- A canvas over the whole window, for a window that isn't one itself.
local function add_canvas(place)
    local canvas = create(place.tree, "/Script/UMG.CanvasPanel", CANVAS)
    add_layer(place.root, canvas, FILL, FILL, 0, 0)
    canvas:SetVisibility(ONLY_CHILDREN_HIT)
    return canvas
end

-- Returns true when it added a panel. An older window of the same kind doesn't count, because the new one may not be
-- complete yet.
local function attach(window_name, window)
    local added = false
    for _, place in ipairs(places(window)) do
        if not child_of(place.root, PANEL) then
            local kind = name_of(place.root:GetClass())
            if window.search and kind == "Overlay" then place.root, kind = add_canvas(place), "CanvasPanel" end
            assert(kind == "CanvasPanel", window_name .. " window has an unexpected layout: " .. kind)
            hook_buttons()
            fields[path_of(place.object)] = build(window_name, window, place.root, place.tree)
            added = true
        end
        attached[path_of(place.object)] = window_name
    end
    return added
end

-- Opens a wide scrolling panel beside the buttons, or under the search field. Returns the box for its content.
local function open_side(window_name, place, name)
    local tree, window = place.tree, WINDOWS[window_name]
    local spot = spot_of(window)
    local side = create(tree, "/Script/UMG.SizeBox", name)
    place_on(place.root, side, window.search and spot.x or spot.x + spot.width + 8,
        window.search and spot.y + SEARCH_HEIGHT or spot.y, 101)
    side:SetWidthOverride(side_width(window_name))
    side:SetMaxDesiredHeight(SIDE_MAX_HEIGHT)
    local back = create(tree, "/Script/UMG.Border", "Stash_side_back")
    side:SetContent(back)
    back:SetBrushColor({ R = 0.01, G = 0.02, B = 0.03, A = 0.97 })
    local scroll = create(tree, "/Script/UMG.ScrollBox", "Stash_scroll")
    back:SetContent(scroll)
    local list = create(tree, "/Script/UMG.VerticalBox", "Stash_list")
    scroll:AddChild(list)
    return list
end

local function close_side(root, name)
    local side = child_of(root, name)
    if side then side:RemoveFromParent() end
end

-- A title with buttons on its right.
local function add_title(tree, list, window_name, title, buttons)
    local line = create(tree, "/Script/UMG.HorizontalBox", "Stash_title_row")
    list:AddChildToVerticalBox(line):SetPadding({ Left = 8, Top = 8, Right = 8, Bottom = 4 })
    add_sized(tree, line, create_text(tree, "Stash_title", title, 14, COLORS.title), side_width(window_name) - 24 - 150 * #buttons)
    for _, button in ipairs(buttons) do add_sized(tree, line, command_button(tree, window_name, button), 144, 4) end
end

local function add_button_line(tree, list, window_name, buttons)
    local line = create(tree, "/Script/UMG.HorizontalBox", "Stash_button_line")
    list:AddChildToVerticalBox(line):SetPadding({ Left = 4, Top = 4, Right = 8, Bottom = 4 })
    local width = (side_width(window_name) - 12) // #buttons - 6
    for _, button in ipairs(buttons) do add_sized(tree, line, command_button(tree, window_name, button), width, 4) end
end

local function add_line(tree, box, entry)
    local plain = entry.style == "text"
    local line = create_text(tree, "Stash_line", entry.text, plain and 10 or 11, COLORS[entry.style])
    box:AddChildToVerticalBox(line):SetPadding({ Left = 8, Top = plain and 0 or 6, Right = 4, Bottom = 2 })
    line:SetAutoWrapText(true)
end

local function show(window_name)
    local entries, height = messages[window_name] or {}, 0
    for _, entry in ipairs(entries) do height = height + 1 + select(2, entry.text:gsub("\n", "")) end
    local wide = height > WINDOWS[window_name].lines_under_buttons
    details_open[window_name] = wide
    for _, place in ipairs(open_places(window_name)) do
        local panel = child_of(place.root, PANEL)
        if panel then
            local column = column_of(panel)
            local back = column:GetChildAt(column:GetChildrenCount() - 1)
            local under = back:GetChildAt(0)
            under:ClearChildren()
            close_side(place.root, DETAILS)
            local beside
            if wide then
                close_side(place.root, SIDE)
                beside = open_side(window_name, place, DETAILS)
                add_title(place.tree, beside, window_name, labels[last_command[window_name]] or "Stash", { { command = "close" } })
            end
            for i, entry in ipairs(entries) do add_line(place.tree, i > 1 and beside or under, entry) end
            back:SetVisibility(#entries > 0 and HIT_TEST_INVISIBLE or COLLAPSED)
        end
    end
end

function U.clear(window_name)
    messages[window_name], unshown[window_name] = {}, true
end

-- `style` is a name from COLORS.
function U.add(window_name, text, style)
    assert(COLORS[style], "unknown style")
    local entries = messages[window_name] or {}
    entries[#entries + 1] = { text = text, style = style }
    messages[window_name], unshown[window_name] = entries, true
end

-- The open panels, with the box that holds their rows. With `hidden`, also those in windows the player closed.
local function open_panels(hidden)
    local found = {}
    for _, path in ipairs(panel_paths) do
        local window = StaticFindObject(path)
        local place = game.valid(window) and (hidden or window:IsVisible()) and place_of(WINDOWS[panel_window], window)
        local side = place and child_of(place.root, SIDE)
        if side then
            local list = side:GetChildAt(0):GetChildAt(0):GetChildAt(0)
            found[#found + 1] = { side = side, rows = child_of(list, ROWS), tree = place.tree, window = window }
        end
    end
    return found
end

-- Columns of a row, in order. `value` is a text that changes, `button` is an action.
local LAYOUTS = {
    range = {
        { width = 30, icon = true },
        { width = 152, value = "name", gap = 4, wrap = true },
        { width = 64, value = "have" },
        { width = 26, button = "mindown", label = "-", gap = 6 },
        { width = 46, value = "min" },
        { width = 26, button = "minup", label = "+" },
        { width = 26, button = "maxdown", label = "-", gap = 10 },
        { width = 50, value = "max" },
        { width = 26, button = "maxup", label = "+" },
        { width = 54, button = "nomax", label = "no max", gap = 2 },
        { width = 26, button = "drop", label = "x", gap = 6 },
    },
    stock = {
        { width = 30, icon = true },
        { width = 152, value = "name", gap = 4, wrap = true },
        { width = 60, value = "have" },
        { width = 170, value = "where", gap = 4, wrap = true },
        { width = 26, button = "warndown", label = "-", gap = 6 },
        { width = 70, value = "warn" },
        { width = 26, button = "warnup", label = "+" },
    },
    pals = {
        { width = 136, value = "name", gap = 6, wrap = true },
        { width = 40, value = "level" },
        { width = 52, value = "gender" },
        { width = 140, value = "works", gap = 4, wrap = true },
        { width = 48, value = "place", gap = 2 },
        { width = 50, button = "goto", label = "Show", gap = 2 },
    },
}
local HEADINGS = { name = "Item", have = "You have", min = "Min", max = "Max", where = "Stored in", warn = "Warn below",
    level = "Level", gender = "Gender", works = "Work", place = "Place" }
local WITHOUT_VALUE = { max = "no max", warn = "off" }

local function text_of(row, value)
    if row.dropped and (value == "min" or value == "max") then return "-" end
    return tostring(row[value] or WITHOUT_VALUE[value] or "")
end

local function color_of(row, value)
    if row.dropped then return COLORS.problem end
    if value == "where" or value == "warn" and not row.warn then return COLORS.dim end
    if value ~= "have" then return COLORS.text end
    if row.have < (row.min or row.warn or 0) then return COLORS.missing end
    if row.max and row.have > row.max then return COLORS.extra end
    return (row.min or row.warn) and COLORS.good or COLORS.text
end

-- Without `row`, adds the headings. Returns the widget around the row.
local function add_row(tree, list, layout, index, row, headings)
    local back = create(tree, "/Script/UMG.Border", "Stash_row_back")
    list:AddChildToVerticalBox(back):SetPadding({ Left = 6, Top = 0, Right = 6, Bottom = 1 })
    back:SetBrushColor(ROW_BACKS[index % 2 + 1])
    local line = create(tree, "/Script/UMG.HorizontalBox", "Stash_row")
    back:SetContent(line)
    for _, column in ipairs(LAYOUTS[layout]) do
        if column.value then
            local text = row and text_of(row, column.value) or headings and headings[column.value] or HEADINGS[column.value]
            local block = create_text(tree, "Stash_value", text, 10, row and color_of(row, column.value) or COLORS.title)
            local _, slot = add_sized(tree, line, block, column.width, column.gap)
            if column.wrap then block:SetAutoWrapText(true) else slot:SetHorizontalAlignment(CENTER) end
        elseif row and column.icon then
            local image = create(tree, "/Script/UMG.Image", "Stash_icon")
            local box = add_sized(tree, line, image, column.width, column.gap)
            box:SetHeightOverride(column.width)
            local ok, problem = pcall(game.set_icon, image, row.item)
            if not ok then
                image:SetVisibility(COLLAPSED)
                log_once("could not show an item icon: " .. tostring(problem))
            end
        else
            local button = row and create_button(tree, "Stash_row_" .. column.button .. "_" .. index, column.label, 2, 5)
            add_sized(tree, line, button, column.width, column.gap)
        end
    end
    return back
end

-- The name of the window with our strip of buttons that is on the screen now, or nil.
function U.visible_window()
    for path, window_name in pairs(attached) do
        local window = StaticFindObject(path)
        if not game.valid(window) then
            attached[path] = nil
        elseif window:IsVisible() and not WINDOWS[window_name].search then
            return window_name
        end
    end
end

function U.panel_open(window_name) return panel_window == window_name and #open_panels() > 0 end

-- The container of the chest window that has the open panel, or nil.
function U.panel_container()
    local panel = open_panels()[1]
    return panel and game.window_container(panel.window)
end

function U.close_panel()
    for _, panel in ipairs(open_panels(true)) do panel.side:RemoveFromParent() end
    pending, panel_window, panel_paths = nil, nil, {}
    panel_rows, filter, filter_path = {}, "", nil
end

-- Opens a panel beside the buttons. content:
--   title, buttons    the top line. A button is { command, text, arg, active }; only the command is required.
--   lines             each is a text { style, text } or a line of buttons { buttons }
--   layout, rows      a name from LAYOUTS, and rows with its values. `on_row(action, index)` reports the clicks.
--   headings          column titles that differ from HEADINGS
--   search            true for a field that hides the rows without its text. It keeps its text when the panel is redrawn.
function U.open_panel(window_name, content)
    local typed_before = filter
    U.close_panel()
    if content.search then filter = typed_before end
    panel_window = window_name
    for _, place in ipairs(open_places(window_name)) do
        close_side(place.root, DETAILS)
        close_side(place.root, SIDE)
        local tree, list = place.tree, open_side(window_name, place, SIDE)
        add_title(tree, list, window_name, content.title, content.buttons)
        for _, line in ipairs(content.lines) do
            if line.buttons then
                add_button_line(tree, list, window_name, line.buttons)
            else
                add_line(tree, list, line)
            end
        end
        if content.search then
            local field = create_field(tree, "Stash_filter", FILTER_HINT)
            if filter ~= "" then field:SetText(FText(filter)) end
            list:AddChildToVerticalBox(field):SetPadding({ Left = 6, Top = 4, Right = 6, Bottom = 6 })
            filter_path = path_of(field)
        end
        if content.rows then
            add_row(tree, list, content.layout, 1, nil, content.headings)
            list:AddChildToVerticalBox(create(tree, "/Script/UMG.VerticalBox", ROWS))
        end
        panel_paths[#panel_paths + 1] = path_of(place.object)
    end
    panel_layout, panel_rows = content.layout, content.rows or {}
    pending = content.rows and { rows = content.rows, next = 1 }
end

local function is_hidden(row) return not (row.name or ""):lower():find(filter:lower(), 1, true) end

local function read_filter()
    local field = StaticFindObject(filter_path)
    if not game.valid(field) then
        filter_path = nil
        return
    end
    local text = field:GetText():ToString()
    if text == filter then return end
    filter = text
    for _, panel in ipairs(open_panels()) do
        for index = 1, panel.rows:GetChildrenCount() do
            panel.rows:GetChildAt(index - 1):SetVisibility(is_hidden(panel_rows[index]) and COLLAPSED or VISIBLE)
        end
    end
end

local function build_rows()
    local found = open_panels()
    local started = os.clock()
    while #found > 0 and pending.rows[pending.next] do
        for _, panel in ipairs(found) do
            local row = pending.rows[pending.next]
            local back = add_row(panel.tree, panel.rows, panel_layout, pending.next, row)
            if filter ~= "" and is_hidden(row) then back:SetVisibility(COLLAPSED) end
        end
        pending.next = pending.next + 1
        if os.clock() - started >= BUILD_S then return end
    end
    pending = nil
end

-- Updates the rows in { index = row }. Returns false when the panel is closed.
function U.show_rows(rows)
    local found = open_panels()
    for _, panel in ipairs(found) do
        local built = panel.rows and panel.rows:GetChildrenCount() or 0
        for index, row in pairs(rows) do
            local line = index <= built and panel.rows:GetChildAt(index - 1):GetChildAt(0)
            for i, column in ipairs(line and LAYOUTS[panel_layout] or {}) do
                if column.value then
                    local text = line:GetChildAt(i - 1):GetChildAt(0)
                    text:SetText(FText(text_of(row, column.value)))
                    text:SetColorAndOpacity({ SpecifiedColor = color_of(row, column.value), ColorUseRule = 0 })
                end
            end
        end
    end
    return #found > 0
end

-- handlers.command(command, window_name, arg) runs on every button click, and handlers.row(action, row) on every click
-- in a row of a panel. handlers.text(text) runs when the text in a search field changes, with nil when its window closes.
function U.start(handlers)
    on_command, on_row, on_text = handlers.command, handlers.row, handlers.text
    for window_name, window in pairs(WINDOWS) do
        NotifyOnNewObject(window.path, function() tries[window_name] = { since = tick, done = 0 } end)
    end
end

-- The game's menus also get every key typed in a field, so Backspace would close the window. Their keys are off while the
-- player types.
local function watch_typing()
    for path in pairs(text_fields) do
        local field = StaticFindObject(path)
        if not game.valid(field) then
            text_fields[path] = nil
        elseif field:HasFocusedDescendants() then
            typing_until = tick + KEY_RELEASE_TICKS
        end
    end
    local typing = tick < typing_until
    if typing == keys_off or not game.set_menu_keys(not typing) then return end
    keys_off = typing
    if typing then log_once("menu keys work while typing: " .. tostring(game.menu_keys_work())) end
end

-- Reading the field each time needs no hook on the game's text events.
local function read_field()
    local text
    for path, field_path in pairs(fields) do
        local window, field = StaticFindObject(path), StaticFindObject(field_path)
        if not (game.valid(window) and game.valid(field)) then
            fields[path] = nil
        elseif window:IsVisible() then
            text = field:GetText():ToString()
        end
    end
    if text == typed then return end
    typed = text
    on_text(text)
end

function U.tick()
    tick = tick + 1
    if keys_off or next(text_fields) then watch_typing() end
    if next(fields) or typed then read_field() end
    if hovered then check_hover() end
    if panel_closing then
        panel_closing = false
        U.close_panel()
    end
    for window_name in pairs(unshown) do
        unshown[window_name] = nil
        show(window_name)
    end
    if filter_path then read_filter() end
    if pending then build_rows() end
    for window_name, try in pairs(tries) do
        if tick - try.since >= ATTACH_AT_TICKS[try.done + 1] then
            try.done = try.done + 1
            if try.done == #ATTACH_AT_TICKS then tries[window_name] = nil end
            if attach(window_name, WINDOWS[window_name]) then tries[window_name] = nil end
        end
    end
end

return U
