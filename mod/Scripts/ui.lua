-- Buttons and the keep list panel, added to the chest and inventory windows.
--
-- Nothing here keeps a reference to a widget: the game frees windows at any time, and touching a freed one crashes it.
-- Code that needs a widget later keeps its path and looks it up again.
-- A button's own name says what it does: Stash_btn_<window>_<command>_<number>, or
-- Stash_row_<action>_<row>_<number> in the keep list.
local config = require("config")
local game = require("game")
local labels = require("labels")

local U = {}

local BUTTON_ASSET = "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/WBP_Menu_btn"
local BUTTON_CLASS = BUTTON_ASSET .. ".WBP_Menu_btn_C"
local CLICK, HOVER = BUTTON_CLASS .. ":AnmEvent_Click", BUTTON_CLASS .. ":AnmEvent_Hover"
local GAME_TEXT = "BP_PalTextBlock_C"
local PANEL, EDITOR, DETAILS, CHEST_GROUP = "Stash_panel", "Stash_editor", "Stash_details", "Stash_chest_group"
local SIDE_WIDTH, SIDE_MAX_HEIGHT = 600, 700
local ROWS_PER_TICK = 2       -- a row has 6 buttons, and building all rows at once freezes the game for a moment
local ATTACH_TRIES = 5
local ATTACH_EVERY_TICKS = 3
local CHEST_EVERY_TICKS = 5
local DOUBLE_EVENT_S = 0.3    -- the game can report one click twice
local ROW_DOUBLE_EVENT_S = 0.1
local CONFIRM_S = 5
local FILL, LEFT, CENTER, RIGHT = 0, 1, 2, 3
local COLLAPSED, HIT_TEST_INVISIBLE, SELF_HIT_TEST_INVISIBLE = 1, 3, 4
local DARK, LIT = { R = 0.02, G = 0.05, B = 0.07, A = 0.85 }, { R = 0.03, G = 0.3, B = 0.55, A = 0.95 }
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
local ONLY_SHOWS = { chest = true, help = true }
local KEYS = { deposit = "deposit", refill = "refill", keep = "save_keep", request = "request" }
local BUTTON_TEXT = { keep = "Add what I carry" }    -- other buttons use the command's label

local ITEMS = { title = "My items", commands = { "deposit", "refill", "edit" } }
local GOLD = { title = "My gold", commands = { "storegold", "takegold" } }
local CHEST = { title = "This chest", commands = { "chest", "request" }, name = CHEST_GROUP }
local FILTER = { title = "Chest filter", commands = { "onlyitems", "onlytypes", "acceptall" } }
local HELP = { commands = { "help" } }

-- Answers longer than `lines_under_buttons` open beside the buttons.
local WINDOWS = {
    chest = {
        class = "WBP_ItemChest_C",
        path = "/Game/Pal/Blueprint/UI/MapObject/ItemChest/WBP_ItemChest.WBP_ItemChest_C",
        part = function(window) return window.WBP_IngameMenu_Chest end,
        groups = { ITEMS, GOLD, FILTER, CHEST, HELP },
        lines_under_buttons = 4,
    },
    inventory = {
        class = "WBP_InventoryEquipment_C",
        path = "/Game/Pal/Blueprint/UI/UserInterface/MainMenu/InventoryEquipment/WBP_InventoryEquipment.WBP_InventoryEquipment_C",
        part = function(window) return window end,
        groups = { ITEMS, GOLD, HELP },
        lines_under_buttons = 8,
    },
}

local on_command, on_row, is_requester
local tick = 0
local counter = 0
local tries = {}              -- attempts left to add the panel, by window name
local messages = {}           -- { text, style } entries to show, by window name
local unshown = {}            -- windows whose entries changed
local hooked_address
local last_click, armed = {}, {}
local last_command = {}       -- by window name
local details_open = {}       -- by window name
local editor_window           -- name of the window the keep list was opened in
local editor_closing = false
local pending                 -- { rows, next }: keep list rows still to build
local hovered                 -- path of the lit button
local chest_windows = {}      -- set of paths
local font_path               -- a game text to copy the font from; false when there is none
local logged = {}

local function log_once(text)
    if not logged[text] then game.log(text) end
    logged[text] = true
end

local function name_of(object) return object:GetFName():ToString() end
local function path_of(object) return object:GetFullName():match("^%S+%s+(.+)$") end

local function place_of(window, object)
    local part = window.part(object)
    local tree = game.valid(part) and part.WidgetTree
    local root = tree and game.valid(tree) and tree.RootWidget
    if root and game.valid(root) then return { root = root, tree = tree, object = object } end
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
    local all, shown = places(WINDOWS[window_name]), {}
    for _, place in ipairs(all) do
        if place.object:IsVisible() then shown[#shown + 1] = place end
    end
    return #shown > 0 and shown or all
end

local function child_of(root, prefix)
    for i = 0, root:GetChildrenCount() - 1 do
        local child = root:GetChildAt(i)
        if game.valid(child) and name_of(child):find(prefix, 1, true) == 1 then return child end
    end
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
local function create_button(tree, name, text, sides, ends, key)
    local cell = create(tree, "/Script/UMG.Overlay", "Stash_cell")
    local back = create(tree, "/Script/UMG.Border", "Stash_back")
    add_layer(cell, back, FILL, FILL, 0, 0)
    back:SetBrushColor(DARK)
    back:SetVisibility(HIT_TEST_INVISIBLE)
    local button = create(tree, BUTTON_CLASS, name)
    add_layer(cell, button, FILL, FILL, 0, 0)
    button:SetRenderOpacity(0.02)
    local label = create_text(tree, "Stash_label", text, 10, COLORS.text)
    add_layer(cell, label, key and LEFT or CENTER, CENTER, sides, ends)
    label:SetVisibility(HIT_TEST_INVISIBLE)
    if key and key ~= "" then
        local hint = create_text(tree, "Stash_key", key, 9, COLORS.dim)
        add_layer(cell, hint, RIGHT, CENTER, 6, ends)
        hint:SetVisibility(HIT_TEST_INVISIBLE)
    end
    return cell
end

local function command_button(tree, window_name, command)
    return create_button(tree, "Stash_btn_" .. window_name .. "_" .. command, BUTTON_TEXT[command] or labels[command],
        8, 7, KEYS[command] and config.keys[KEYS[command]] or "")
end

local function place_on(root, widget, x, order)
    local slot = root:AddChildToCanvas(widget)
    slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
    slot:SetPosition({ X = x, Y = config.buttons.y })
    slot:SetAutoSize(true)
    slot:SetZOrder(order)
end

local function add_group(tree, column, window_name, group, first)
    local box = create(tree, "/Script/UMG.VerticalBox", group.name or "Stash_group")
    column:AddChildToVerticalBox(box):SetPadding({ Left = 0, Top = first and 0 or 10, Right = 0, Bottom = 0 })
    if group.title then
        local heading = create(tree, "/Script/UMG.Border", "Stash_heading")
        heading:SetBrushColor({ R = 0, G = 0, B = 0, A = 0.85 })
        heading:SetVisibility(HIT_TEST_INVISIBLE)
        heading:SetContent(create_text(tree, "Stash_title", group.title, 12, COLORS.title))
        box:AddChildToVerticalBox(heading):SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 4 })
    end
    for _, command in ipairs(group.commands) do
        local button = command_button(tree, window_name, command)
        box:AddChildToVerticalBox(button):SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 4 })
    end
end

local function build(window_name, window, root, tree)
    local panel = create(tree, "/Script/UMG.SizeBox", PANEL)
    place_on(root, panel, config.buttons.x, 100)
    panel:SetWidthOverride(config.buttons.width)
    local backdrop = create(tree, "/Script/UMG.Border", "Stash_backdrop")
    panel:SetContent(backdrop)
    backdrop:SetBrushColor({ R = 0.01, G = 0.015, B = 0.02, A = config.buttons.background })
    backdrop:SetPadding({ Left = 3, Top = 3, Right = 3, Bottom = 3 })
    local column = create(tree, "/Script/UMG.VerticalBox", "Stash_column")
    backdrop:SetContent(column)
    for i, group in ipairs(window.groups) do add_group(tree, column, window_name, group, i == 1) end
    local back = create(tree, "/Script/UMG.Border", "Stash_answer")
    column:AddChildToVerticalBox(back)
    back:SetBrushColor({ R = 0, G = 0, B = 0, A = 0.6 })
    back:SetVisibility(COLLAPSED)
    back:SetContent(create(tree, "/Script/UMG.VerticalBox", "Stash_lines"))
end

local function on_click(self)
    local name, now = name_of(self:get()), os.clock()
    local action, index = name:match("^Stash_row_(%a+)_(%d+)_%d+$")
    if action then
        if now - (last_click[action .. index] or -ROW_DOUBLE_EVENT_S) < ROW_DOUBLE_EVENT_S then return end
        last_click[action .. index] = now
        return on_row(action, math.tointeger(tonumber(index)))
    end
    local window_name, command = name:match("^Stash_btn_(%a+)_(%a+)_%d+$")
    if not window_name then return end
    local key = window_name .. command
    if now - (last_click[key] or -DOUBLE_EVENT_S) < DOUBLE_EVENT_S then return end
    last_click[key] = now
    local close = command == "close" or details_open[window_name] and ONLY_SHOWS[command] and last_command[window_name] == command
    last_command[window_name] = command
    U.clear(window_name)
    if command == "close" then editor_closing = true end
    if close then return end
    if REPLACES_A_LIST[command] and now - (armed[key] or -CONFIRM_S) > CONFIRM_S then
        armed[key] = now
        return U.add(window_name, "Click again to replace the saved list.", "extra")
    end
    armed[key] = nil
    on_command(command, window_name)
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

-- Shows the [R] buttons unless the open chest is known to be another kind.
local function check_chest(path)
    local object = StaticFindObject(path)
    if not game.valid(object) then
        chest_windows[path] = nil
        return
    end
    if not object:IsVisible() then return end
    local place = place_of(WINDOWS.chest, object)
    local panel = place and child_of(place.root, PANEL)
    local group = panel and child_of(column_of(panel), CHEST_GROUP)
    local container = game.window_container(object)
    if not (group and container) then return end
    local ok, requester = pcall(is_requester, container)
    if not ok then log_once("could not tell what chest is open: " .. tostring(requester)) end
    group:SetVisibility(ok and requester == false and COLLAPSED or SELF_HIT_TEST_INVISIBLE)
end

-- Returns true when every window of this kind has its panel.
local function attach(window_name, window)
    local found = places(window)
    for _, place in ipairs(found) do
        if not child_of(place.root, PANEL) then
            local kind = name_of(place.root:GetClass())
            assert(kind == "CanvasPanel", window_name .. " window has an unexpected layout: " .. kind)
            hook_buttons()
            build(window_name, window, place.root, place.tree)
        end
        if window_name == "chest" then
            local path = path_of(place.object)
            chest_windows[path] = true
            check_chest(path)
        end
    end
    return #found > 0
end

-- Opens a wide scrolling panel beside the buttons and returns the box for its content.
local function open_side(place, name)
    local tree = place.tree
    local side = create(tree, "/Script/UMG.SizeBox", name)
    place_on(place.root, side, config.buttons.x + config.buttons.width + 8, 101)
    side:SetWidthOverride(SIDE_WIDTH)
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

local function add_sized(tree, line, widget, width, gap)
    local box = create(tree, "/Script/UMG.SizeBox", "Stash_box")
    box:SetWidthOverride(width)
    local slot = line:AddChildToHorizontalBox(box)
    slot:SetPadding({ Left = gap or 0, Top = 0, Right = 2, Bottom = 0 })
    slot:SetVerticalAlignment(CENTER)
    return box, widget and box:SetContent(widget)
end

-- A title with buttons on its right.
local function add_title(place, list, window_name, title, commands)
    local tree = place.tree
    local line = create(tree, "/Script/UMG.HorizontalBox", "Stash_title_row")
    list:AddChildToVerticalBox(line):SetPadding({ Left = 8, Top = 8, Right = 8, Bottom = 4 })
    add_sized(tree, line, create_text(tree, "Stash_title", title, 14, COLORS.title), SIDE_WIDTH - 24 - 150 * #commands)
    for _, command in ipairs(commands) do add_sized(tree, line, command_button(tree, window_name, command), 144, 4) end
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
                close_side(place.root, EDITOR)
                beside = open_side(place, DETAILS)
                add_title(place, beside, window_name, labels[last_command[window_name]] or "Stash", { "close" })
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

-- The open keep lists, with the box that holds their rows.
local function editors()
    local found = {}
    for _, place in ipairs(editor_window and open_places(editor_window) or {}) do
        local editor = child_of(place.root, EDITOR)
        if editor then
            found[#found + 1] = { editor = editor, list = editor:GetChildAt(0):GetChildAt(0):GetChildAt(0), tree = place.tree }
        end
    end
    return found
end

-- Columns of a row, in order. `value` is a text that changes, `button` is an action.
local COLUMNS = {
    { width = 30, icon = true },
    { width = 152, value = "name", gap = 4 },
    { width = 64, value = "have" },
    { width = 26, button = "mindown", label = "-", gap = 6 },
    { width = 46, value = "min" },
    { width = 26, button = "minup", label = "+" },
    { width = 26, button = "maxdown", label = "-", gap = 10 },
    { width = 50, value = "max" },
    { width = 26, button = "maxup", label = "+" },
    { width = 54, button = "nomax", label = "no max", gap = 2 },
    { width = 26, button = "drop", label = "x", gap = 6 },
}
local HEADINGS = { name = "Item", have = "You have", min = "Min", max = "Max" }
local LINES_ABOVE_ROWS = 3

local function text_of(row, value)
    if row.dropped and (value == "min" or value == "max") then return "-" end
    return tostring(row[value] or value == "max" and "no max" or "")
end

local function color_of(row, value)
    if row.dropped then return COLORS.problem end
    if value ~= "have" then return COLORS.text end
    return row.have < row.min and COLORS.missing or row.max and row.have > row.max and COLORS.extra or COLORS.good
end

-- Without `row`, adds the headings.
local function add_row(tree, list, index, row)
    local back = create(tree, "/Script/UMG.Border", "Stash_row_back")
    list:AddChildToVerticalBox(back):SetPadding({ Left = 6, Top = 0, Right = 6, Bottom = 1 })
    back:SetBrushColor(ROW_BACKS[index % 2 + 1])
    local line = create(tree, "/Script/UMG.HorizontalBox", "Stash_row")
    back:SetContent(line)
    for _, column in ipairs(COLUMNS) do
        if column.value then
            local text = row and text_of(row, column.value) or HEADINGS[column.value]
            local block = create_text(tree, "Stash_value", text, 10, row and color_of(row, column.value) or COLORS.title)
            local _, slot = add_sized(tree, line, block, column.width, column.gap)
            if column.value == "name" then block:SetAutoWrapText(true) else slot:SetHorizontalAlignment(CENTER) end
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
end

function U.editor_open(window_name) return editor_window == window_name and #editors() > 0 end

function U.close_editor()
    for _, place in ipairs(editors()) do place.editor:RemoveFromParent() end
    pending, editor_window = nil, nil
end

-- rows: { { item, name, have, min, max } }, with max = nil for no maximum. `on_row(action, index)` reports the clicks.
function U.open_editor(window_name, rows)
    U.close_editor()
    editor_window = window_name
    for _, place in ipairs(open_places(window_name)) do
        close_side(place.root, DETAILS)
        close_side(place.root, EDITOR)
        local list = open_side(place, EDITOR)
        add_title(place, list, window_name, labels.edit, { "keep", "close" })
        add_line(place.tree, list, { style = "text", text = #rows > 0
            and "Auto-refill goes up to Min. Auto-deposit stores what is above Max."
            or "Your keep list is empty. Click " .. BUTTON_TEXT.keep .. " to fill it." })
        add_row(place.tree, list, 1)
    end
    pending = { rows = rows, next = 1 }
end

local function build_rows()
    local found, last = editors(), math.min(pending.next + ROWS_PER_TICK - 1, #pending.rows)
    for _, place in ipairs(found) do
        for index = pending.next, last do add_row(place.tree, place.list, index, pending.rows[index]) end
    end
    pending.next = last + 1
    if #found == 0 or last == #pending.rows then pending = nil end
end

-- Updates the rows in { index = row }. Returns false when the keep list is closed.
function U.show_rows(rows)
    local found = editors()
    for _, place in ipairs(found) do
        local built = place.list:GetChildrenCount() - LINES_ABOVE_ROWS
        for index, row in pairs(rows) do
            local line = index <= built and place.list:GetChildAt(index + LINES_ABOVE_ROWS - 1):GetChildAt(0)
            for i, column in ipairs(line and COLUMNS or {}) do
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

-- handlers.command(command, window_name) runs on every button click, and handlers.row(action, row) on every click in
-- the keep list. handlers.is_requester(container) tells if a container is an [R] chest, or returns nil if unknown.
function U.start(handlers)
    on_command, on_row, is_requester = handlers.command, handlers.row, handlers.is_requester
    for window_name, window in pairs(WINDOWS) do
        NotifyOnNewObject(window.path, function() tries[window_name] = ATTACH_TRIES end)
    end
end

function U.tick()
    tick = tick + 1
    if hovered then check_hover() end
    if editor_closing then
        editor_closing = false
        U.close_editor()
    end
    for window_name in pairs(unshown) do
        unshown[window_name] = nil
        show(window_name)
    end
    if pending then build_rows() end
    if tick % CHEST_EVERY_TICKS == 0 then
        for path in pairs(chest_windows) do check_chest(path) end
    end
    if tick % ATTACH_EVERY_TICKS ~= 0 then return end
    for window_name, left in pairs(tries) do
        tries[window_name] = left > 1 and left - 1 or nil
        if attach(window_name, WINDOWS[window_name]) then
            tries[window_name] = nil
        end
    end
end

return U
