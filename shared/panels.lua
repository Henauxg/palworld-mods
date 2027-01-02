-- Strips of buttons and side panels, added to the game's windows. Each mod describes its own in U.define.
--
-- Nothing here keeps a reference to a widget: the game frees windows at any time, and touching a freed one crashes it.
-- Code that needs a widget later keeps its path and looks it up again.
-- A button's id says what it does: <window>_<command>_<argument>, or row_<action>_<row> in a row of a panel.
local unreal = require("unreal")
local W = require("widgets")

local U = {}

local COLORS = W.COLORS
local PANEL, SIDE, DETAILS, ROWS, CANVAS = "panel", "side", "details", "rows", "canvas"
local SIDE_WIDTH, SIDE_MAX_HEIGHT, SIDE_GAP = 600, 700, 8
local SEARCH_BUTTON, SEARCH_HEIGHT = 80, 42
local FILTER_HINT = "Search an item"
local ATTACH_AT_TICKS = { 1, 4, 10, 25, 50 }    -- a new window can need some time before it is complete
local BUILD_S = 0.008         -- time for new rows in one tick, so the game stays smooth
local ROW_DOUBLE_EVENT_S = 0.1
local CONFIRM_S = 5
local ROW_BACKS = { { R = 0.03, G = 0.05, B = 0.07, A = 1 }, { R = 0.015, G = 0.025, B = 0.035, A = 1 } }

local WINDOWS, LAYOUTS, HEADINGS, LABELS    -- from U.define, like the next ones
local confirm, toggles, key_of, text_of, color_of, set_icon
local label_colors = {}       -- by command, from U.set_label
local on_command, on_row, on_text
local tick = 0
local tries = {}              -- { since, done }: attempts to add the panel, by window name
local messages = {}           -- { text, style } entries to show, by window name
local unshown = {}            -- windows whose entries changed
local armed = {}
local last_command = {}       -- by window name
local details_open = {}       -- by window name
local panel_window            -- name of the window the side panel was opened in
local panel_paths = {}        -- paths of the windows that have it
local panel_layout
local attached = {}           -- window names by path, for the windows that have the buttons
local clicked = {}            -- path of the window the player last clicked in, by window name
local panel_rows = {}         -- the rows of the open panel
local filter, filter_path = "", nil    -- the text in the panel's own search field, and the field
local panel_closing = false
local pending                 -- { rows, next }: rows still to build
local fields = {}             -- paths of the search fields, by window path
local typed                   -- the text in the search field on the screen; nil when there is none

local function place_of(window, object)
    local part = window.part(object)
    local tree = unreal.valid(part) and part.WidgetTree
    local root = tree and unreal.valid(tree) and tree.RootWidget
    if not (root and unreal.valid(root)) then return nil end
    return { root = window.search and W.child_of(root, CANVAS) or root, tree = tree, object = object }
end

-- Every window of this kind in memory. Blueprint templates live under /Game and are skipped.
local function places(window)
    local found = {}
    for _, object in ipairs(FindAllOf(window.class) or {}) do
        if unreal.valid(object) and object:GetFullName():find("/Engine/Transient", 1, true) then
            found[#found + 1] = place_of(window, object)
        end
    end
    return found
end

-- Forgets the windows the game destroyed, so the list does not grow for as long as the game runs.
local function forget_destroyed()
    for path in pairs(attached) do
        if not unreal.valid(StaticFindObject(path)) then attached[path], fields[path] = nil, nil end
    end
end

local function visible_place(path, window_name)
    local object = path and StaticFindObject(path)
    return unreal.valid(object) and object:IsVisible() and place_of(WINDOWS[window_name], object) or nil
end

-- The game keeps closed windows in memory for a while. Drawing takes time for each window, so only the one the player
-- clicked in counts. Without a click, all the visible ones do.
local function open_places(window_name)
    local place = visible_place(clicked[window_name], window_name)
    if place then return { place } end
    clicked[window_name] = nil
    forget_destroyed()
    local known, shown = {}, {}
    for path, name in pairs(attached) do
        known[#known + 1] = name == window_name and visible_place(path, name) or nil
    end
    if #known > 0 then return known end
    local all = places(WINDOWS[window_name])
    for _, place in ipairs(all) do
        if place.object:IsVisible() then shown[#shown + 1] = place end
    end
    return #shown > 0 and shown or all
end

local function is_empty(window) return #window.groups == 0 and not window.search end

local function column_of(panel) return panel:GetChildAt(0):GetChildAt(0) end

-- With `key`, the text moves to the left and the key shows on the right. `key` may be "".
local function create_button(tree, id, text, sides, ends, key, color)
    local cell = W.button(tree, id)
    local label = W.text(tree, text, 10, color or COLORS.text, "label")
    W.add_layer(cell, label, key and W.LEFT or W.CENTER, W.CENTER, sides, ends)
    label:SetVisibility(W.NO_MOUSE)
    if key and key ~= "" then
        local hint = W.text(tree, key, 9, COLORS.dim, "key")
        W.add_layer(cell, hint, W.RIGHT, W.CENTER, 6, ends)
        hint:SetVisibility(W.NO_MOUSE)
    end
    return cell
end

-- button: { command, text, arg, active }. `arg` is a number that comes back with the click.
local function command_button(tree, window_name, button)
    local command = button.command
    return create_button(tree, string.format("%s_%s_%d", window_name, command, button.arg or 0),
        button.text or LABELS[command], 8, 7, key_of(command) or "",
        button.active and COLORS.good or label_colors[command])
end

-- Where the side panel goes: beside the buttons, or under a search field.
local function side_spot(window)
    local spot = window.spot
    if window.search then return spot.x, spot.y + SEARCH_HEIGHT, spot.width end
    if is_empty(window) then return spot.x, spot.y, spot.width end
    return spot.x + spot.width + SIDE_GAP, spot.y, SIDE_WIDTH
end

local function side_width(window_name) return (select(3, side_spot(WINDOWS[window_name]))) end

local function add_sized(tree, line, widget, width, gap)
    local box = W.create(tree, "SizeBox", "box")
    box:SetWidthOverride(width)
    local slot = line:AddChildToHorizontalBox(box)
    slot:SetPadding({ Left = gap or 0, Top = 0, Right = 2, Bottom = 0 })
    slot:SetVerticalAlignment(W.CENTER)
    return box, widget and box:SetContent(widget)
end

local function add_group(tree, column, window_name, group, first)
    local box = W.create(tree, "VerticalBox", "group")
    column:AddChildToVerticalBox(box):SetPadding({ Left = 0, Top = first and 0 or 10, Right = 0, Bottom = 0 })
    if group.title then
        local heading = W.create(tree, "Border", "heading")
        heading:SetBrushColor({ R = 0, G = 0, B = 0, A = 0.85 })
        heading:SetVisibility(W.NO_MOUSE)
        heading:SetContent(W.text(tree, group.title, 12, COLORS.title, "title"))
        box:AddChildToVerticalBox(heading):SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 4 })
    end
    for _, command in ipairs(group.commands) do
        local button = command_button(tree, window_name, { command = command })
        box:AddChildToVerticalBox(button):SetPadding({ Left = 0, Top = 0, Right = 0, Bottom = 4 })
    end
end

local function add_search(tree, column, window_name, width)
    local line = W.create(tree, "HorizontalBox", "search_line")
    column:AddChildToVerticalBox(line)
    local field = W.field(tree, "search", WINDOWS[window_name].search)
    add_sized(tree, line, field, width - SEARCH_BUTTON - 12)
    add_sized(tree, line, command_button(tree, window_name, { command = "search" }), SEARCH_BUTTON, 4)
    return W.path_of(field)
end

-- Returns the path of the search field, if the window has one.
local function build(window_name, window, root, tree)
    local panel, spot = W.create(tree, "SizeBox", PANEL), window.spot
    W.place(root, panel, spot.x, spot.y, window.order or 100)
    if is_empty(window) then panel:SetVisibility(W.COLLAPSED) end
    panel:SetWidthOverride(spot.width)
    local backdrop = W.create(tree, "Border", "backdrop")
    panel:SetContent(backdrop)
    backdrop:SetBrushColor({ R = 0.01, G = 0.015, B = 0.02, A = spot.background })
    backdrop:SetPadding({ Left = 3, Top = 3, Right = 3, Bottom = 3 })
    local column = W.create(tree, "VerticalBox", "column")
    backdrop:SetContent(column)
    local field = window.search and add_search(tree, column, window_name, spot.width)
    for i, group in ipairs(window.groups) do add_group(tree, column, window_name, group, i == 1) end
    local back = W.create(tree, "Border", "answer")
    column:AddChildToVerticalBox(back)
    back:SetBrushColor({ R = 0, G = 0, B = 0, A = 0.6 })
    back:SetVisibility(W.COLLAPSED)
    back:SetContent(W.create(tree, "VerticalBox", "lines"))
    return field
end

local function pause_of(id) return id:find("^row_") and ROW_DOUBLE_EVENT_S or nil end

local function remember_window(button_path, window_name)
    for path, name in pairs(attached) do
        if name == window_name and button_path:sub(1, #path) == path and not button_path:find("^%w", #path + 1) then
            clicked[window_name] = path
        end
    end
end

local function on_click(id, button_path)
    local action, index = id:match("^row_(%a+)_(%d+)$")
    if action then return on_row(action, math.tointeger(tonumber(index))) end
    local window_name, command, arg = id:match("^(%a+)_(%a+)_(%d+)$")
    if not window_name then return end
    remember_window(button_path, window_name)
    local now = os.clock()
    local close = command == "close" or details_open[window_name] and toggles[command] and last_command[window_name] == command
    last_command[window_name] = command
    U.clear(window_name)
    if command == "close" then panel_closing = true end
    if close then return end
    if confirm[command] and now - (armed[id] or -CONFIRM_S) > CONFIRM_S then
        armed[id] = now
        return U.add(window_name, confirm[command], "extra")
    end
    armed[id] = nil
    on_command(command, window_name, math.tointeger(tonumber(arg)))
end

-- A canvas over the whole window, for a window that isn't one itself.
local function add_canvas(place)
    local canvas = W.create(place.tree, "CanvasPanel", CANVAS)
    W.add_layer(place.root, canvas, W.FILL, W.FILL, 0, 0)
    canvas:SetVisibility(W.ONLY_CHILDREN)
    return canvas
end

-- Returns true when it added a panel. An older window of the same kind doesn't count, because the new one may not be
-- complete yet.
local function attach(window_name, window)
    local added = false
    forget_destroyed()
    for _, place in ipairs(places(window)) do
        if not W.child_of(place.root, PANEL) then
            local kind = W.name_of(place.root:GetClass())
            if window.search and kind == "Overlay" then place.root, kind = add_canvas(place), "CanvasPanel" end
            assert(kind == "CanvasPanel", window_name .. " window has an unexpected layout: " .. kind)
            W.hook_buttons(on_click, pause_of)
            fields[W.path_of(place.object)] = build(window_name, window, place.root, place.tree)
            added, clicked[window_name] = true, nil
        end
        attached[W.path_of(place.object)] = window_name
    end
    return added
end

-- Opens a wide scrolling panel. Returns the box for its content.
local function open_side(window_name, place, name)
    local tree, window = place.tree, WINDOWS[window_name]
    local x, y, width = side_spot(window)
    local side = W.create(tree, "SizeBox", name)
    W.place(place.root, side, x, y, (window.order or 100) + 1)
    side:SetWidthOverride(width)
    side:SetMaxDesiredHeight(SIDE_MAX_HEIGHT)
    local back = W.create(tree, "Border", "side_back")
    side:SetContent(back)
    back:SetBrushColor({ R = 0.01, G = 0.02, B = 0.03, A = 0.97 })
    local scroll = W.create(tree, "ScrollBox", "scroll")
    back:SetContent(scroll)
    local list = W.create(tree, "VerticalBox", "list")
    scroll:AddChild(list)
    return list
end

local function close_side(root, name)
    local side = W.child_of(root, name)
    if side then side:RemoveFromParent() end
end

-- A title with buttons on its right.
local function add_title(tree, list, window_name, title, buttons)
    local line = W.create(tree, "HorizontalBox", "title_row")
    list:AddChildToVerticalBox(line):SetPadding({ Left = 8, Top = 8, Right = 8, Bottom = 4 })
    add_sized(tree, line, W.text(tree, title, 14, COLORS.title, "title"), side_width(window_name) - 24 - 150 * #buttons)
    for _, button in ipairs(buttons) do add_sized(tree, line, command_button(tree, window_name, button), 144, 4) end
end

local function add_button_line(tree, list, window_name, buttons)
    local line = W.create(tree, "HorizontalBox", "button_line")
    list:AddChildToVerticalBox(line):SetPadding({ Left = 4, Top = 4, Right = 8, Bottom = 4 })
    local width = (side_width(window_name) - 12) // #buttons - 6
    for _, button in ipairs(buttons) do add_sized(tree, line, command_button(tree, window_name, button), width, 4) end
end

local function add_line(tree, box, entry)
    local plain = entry.style == "text"
    local line = W.text(tree, entry.text, plain and 10 or 11, COLORS[entry.style], "line")
    box:AddChildToVerticalBox(line):SetPadding({ Left = 8, Top = plain and 0 or 6, Right = 4, Bottom = 2 })
    line:SetAutoWrapText(true)
end

local function show(window_name)
    local entries, height = messages[window_name] or {}, 0
    for _, entry in ipairs(entries) do height = height + 1 + select(2, entry.text:gsub("\n", "")) end
    local wide = height > WINDOWS[window_name].lines_under_buttons
    details_open[window_name] = wide
    for _, place in ipairs(open_places(window_name)) do
        local panel = W.child_of(place.root, PANEL)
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
                add_title(place.tree, beside, window_name, LABELS[last_command[window_name]] or require("mod"), { { command = "close" } })
            end
            for i, entry in ipairs(entries) do add_line(place.tree, i > 1 and beside or under, entry) end
            back:SetVisibility(#entries > 0 and W.NO_MOUSE or W.COLLAPSED)
            if is_empty(WINDOWS[window_name]) then panel:SetVisibility(#entries > 0 and W.NO_MOUSE or W.COLLAPSED) end
        end
    end
end

function U.clear(window_name)
    messages[window_name], unshown[window_name] = {}, true
end

-- `style` is a name from the colors in widgets.lua.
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
        local place = unreal.valid(window) and (hidden or window:IsVisible()) and place_of(WINDOWS[panel_window], window)
        local side = place and W.child_of(place.root, SIDE)
        if side then
            local list = side:GetChildAt(0):GetChildAt(0):GetChildAt(0)
            found[#found + 1] = { side = side, rows = W.child_of(list, ROWS), tree = place.tree, window = window }
        end
    end
    return found
end

-- Without `row`, adds the headings. Returns the widget around the row.
local function add_row(tree, list, layout, index, row, headings)
    local back = W.create(tree, "Border", "row_back")
    list:AddChildToVerticalBox(back):SetPadding({ Left = 6, Top = 0, Right = 6, Bottom = 1 })
    back:SetBrushColor(ROW_BACKS[index % 2 + 1])
    local line = W.create(tree, "HorizontalBox", "row")
    back:SetContent(line)
    for _, column in ipairs(LAYOUTS[layout]) do
        if column.value then
            local text = row and text_of(row, column.value) or headings and headings[column.value] or HEADINGS[column.value]
            local block = W.text(tree, text, 10, row and color_of(row, column.value) or COLORS.title, "value")
            local _, slot = add_sized(tree, line, block, column.width, column.gap)
            if column.wrap then block:SetAutoWrapText(true) else slot:SetHorizontalAlignment(W.CENTER) end
        elseif row and column.icon then
            local image = W.create(tree, "Image", "icon")
            local box = add_sized(tree, line, image, column.width, column.gap)
            box:SetHeightOverride(column.width)
            local ok, problem = pcall(set_icon, image, row)
            if not ok then
                image:SetVisibility(W.COLLAPSED)
                W.log_once("could not show an item icon: " .. tostring(problem))
            end
        else
            local button = row and create_button(tree, "row_" .. column.button .. "_" .. index, column.label, 2, 5)
            add_sized(tree, line, button, column.width, column.gap)
        end
    end
    return back
end

-- The name of the window with our buttons that is on the screen now, or nil.
function U.visible_window()
    for path, window_name in pairs(attached) do
        local window = StaticFindObject(path)
        if not unreal.valid(window) then
            attached[path] = nil
        elseif window:IsVisible() then
            return window_name
        end
    end
end

function U.panel_open(window_name) return panel_window == window_name and #open_panels() > 0 end

-- The window that has the open panel, or nil. Don't keep it.
function U.panel_window()
    local panel = open_panels()[1]
    return panel and panel.window
end

function U.close_panel()
    for _, panel in ipairs(open_panels(true)) do panel.side:RemoveFromParent() end
    pending, panel_window, panel_paths = nil, nil, {}
    panel_rows, filter, filter_path = {}, "", nil
end

-- Opens a panel beside the buttons. content:
--   title, buttons    the top line. A button is { command, text, arg, active }; only the command is required.
--   lines             each is a text { style, text } or a line of buttons { buttons }
--   layout, rows      a name from the layouts, and rows with its values. `on_row(action, index)` reports the clicks.
--   headings          column titles that differ from the usual ones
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
            local field = W.field(tree, "filter", FILTER_HINT)
            if filter ~= "" then field:SetText(FText(filter)) end
            list:AddChildToVerticalBox(field):SetPadding({ Left = 6, Top = 4, Right = 6, Bottom = 6 })
            filter_path = W.path_of(field)
        end
        if content.rows then
            add_row(tree, list, content.layout, 1, nil, content.headings)
            list:AddChildToVerticalBox(W.create(tree, "VerticalBox", ROWS))
        end
        panel_paths[#panel_paths + 1] = W.path_of(place.object)
    end
    panel_layout, panel_rows = content.layout, content.rows or {}
    pending = content.rows and { rows = content.rows, next = 1 }
end

local function is_hidden(row) return not (row.name or ""):lower():find(filter:lower(), 1, true) end

local function read_filter()
    local field = StaticFindObject(filter_path)
    if not unreal.valid(field) then
        filter_path = nil
        return
    end
    local text = field:GetText():ToString()
    if text == filter then return end
    filter = text
    for _, panel in ipairs(open_panels()) do
        for index = 1, panel.rows:GetChildrenCount() do
            panel.rows:GetChildAt(index - 1):SetVisibility(is_hidden(panel_rows[index]) and W.COLLAPSED or W.VISIBLE)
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
            if filter ~= "" and is_hidden(row) then back:SetVisibility(W.COLLAPSED) end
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

-- Changes the text of a button beside the windows, also in the windows that already have it.
function U.set_label(command, text, style)
    LABELS[command], label_colors[command] = text, COLORS[style]
    forget_destroyed()
    for path, window_name in pairs(attached) do
        local place = place_of(WINDOWS[window_name], StaticFindObject(path))
        local panel = place and W.child_of(place.root, PANEL)
        local column = panel and column_of(panel)
        for i = 1, #WINDOWS[window_name].groups do
            local group = column and column:GetChildAt(i - 1)
            for j = 0, group and group:GetChildrenCount() - 1 or -1 do
                local cell = group:GetChildAt(j)
                if W.child_of(cell, "btn_" .. window_name .. "_" .. command .. "_") then
                    local label = W.child_of(cell, "label")
                    label:SetText(FText(text))
                    label:SetColorAndOpacity({ SpecifiedColor = COLORS[style], ColorUseRule = 0 })
                end
            end
        end
    end
end

-- What the mod adds to the game's windows. Call it once, before U.start:
--   windows      by name: { class, path, part, groups, spot, lines_under_buttons }, with the first three as in windows.lua.
--                spot is { x, y, width, background }, measured from the centre of the screen.
--                Answers longer than `lines_under_buttons` open as a side panel.
--                `search` is the hint of a search field, with the side panel under it.
--                Without groups and search, only panels and answers show. `order` puts it above other mods.
--   labels       the text of each button, by command
--   layouts      by name: the columns of a row, in order. `value` is a text that changes, `button` is an action.
--   headings     the title of each column, by value
--   confirm      by command: what to say when it needs a second click
--   toggles      commands that close their own long answer when clicked again, as keys
--   key_of(command), text_of(row, value), color_of(row, value), set_icon(image, row)
function U.define(mod)
    WINDOWS, LABELS, LAYOUTS, HEADINGS = mod.windows, mod.labels, mod.layouts or {}, mod.headings or {}
    confirm, toggles, set_icon = mod.confirm or {}, mod.toggles or {}, mod.set_icon
    key_of = mod.key_of or function() end
    text_of = mod.text_of or function(row, value) return tostring(row[value] or "") end
    color_of = mod.color_of or function() return COLORS.text end
end

-- handlers.command(command, window_name, arg) runs on every button click, and handlers.row(action, row) on every click
-- in a row of a panel. handlers.text(text) runs when the text in a search field changes, with nil when its window closes.
function U.start(handlers)
    on_command, on_row, on_text = handlers.command, handlers.row, handlers.text
    for window_name, window in pairs(WINDOWS) do
        NotifyOnNewObject(window.path, function() tries[window_name] = { since = tick, done = 0 } end)
    end
end

-- Reading the field each time needs no hook on the game's text events.
local function read_field()
    local text
    for path, field_path in pairs(fields) do
        local window, field = StaticFindObject(path), StaticFindObject(field_path)
        if not (unreal.valid(window) and unreal.valid(field)) then
            fields[path] = nil
        elseif window:IsVisible() then
            text = field:GetText():ToString()
        end
    end
    if text == typed then return end
    typed = text
    on_text(text)
end

-- How much there is to go through, for the log.
function U.load()
    local known, alive, visible = 0, 0, 0
    for path in pairs(attached) do
        local window = StaticFindObject(path)
        known = known + 1
        if unreal.valid(window) then
            alive = alive + 1
            if window:IsVisible() then visible = visible + 1 end
        end
    end
    return string.format("%d windows known, %d alive, %d visible, buttons hooked %d times", known, alive, visible, W.times_hooked)
end

function U.tick()
    tick = tick + 1
    W.tick()
    if next(fields) or typed then read_field() end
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
