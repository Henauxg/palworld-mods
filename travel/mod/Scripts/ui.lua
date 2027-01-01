-- The travel list. It shows on the map while the player is in one of their bases, or when they opened the map from a
-- travel point. It can also show in the inventory while they are in a base.
local config = require("config")
local unreal = require("unreal")
local W = require("widgets")
local windows_of_the_game = require("windows")

local U = {}

local WINDOWS = {
    inventory = windows_of_the_game.inventory,
    map = {
        class = "WBP_Map_Base_C",
        path = "/Game/Pal/Blueprint/UI/UserInterface/Map/WBP_Map_Base.WBP_Map_Base_C",
        can_travel = function(window) return window["Can Fast Travel"] == true end,
        is_respawn = function(window) return window["For Respawn"] == true end,
    },
}
local STAR_WIDTH = 24
local FILL_SIZE = 1           -- ESlateSizeRule::Fill
local ATTACH_AT_TICKS = { 1, 3, 6, 15, 30 }    -- a new window can need some time before it is complete
local CHECK_EVERY_TICKS = 10

local current_base, get_list, on_pick
local tick, version = 0, 0
local changed = false         -- the list has to be drawn again
local tries = {}              -- { since, done }: attempts to add the panel, by window name
local windows = {}            -- by path: { name = window name, shown = what the list was built for }

local function padding(left, top, right, bottom) return { Left = left, Top = top, Right = right, Bottom = bottom } end

local function add(column, widget, left, top, right, bottom)
    column:AddChildToVerticalBox(widget):SetPadding(padding(left, top, right, bottom))
end

local function wrapped(tree, text, size, color)
    local block = W.text(tree, text, size, color)
    block:SetAutoWrapText(true)
    return block
end

-- A button with a name and, with `detail`, a dim line under it.
local function place_button(tree, id, text, detail)
    local cell, lines = W.button(tree, id), W.create(tree, "VerticalBox", "lines")
    add(lines, wrapped(tree, text, 10, W.COLORS.text), 0, 0, 0, 0)
    if detail then add(lines, wrapped(tree, detail, 8, W.COLORS.dim), 0, 0, 0, 0) end
    W.add_layer(cell, lines, W.FILL, W.FILL, 7, 4)
    lines:SetVisibility(W.NO_MOUSE)
    return cell
end

-- Two widgets side by side. The second gets a fixed width.
local function side_by_side(tree, wide, narrow, width)
    local line = W.create(tree, "HorizontalBox", "row")
    line:AddChildToHorizontalBox(wide):SetSize({ Value = 1, SizeRule = FILL_SIZE })
    local box = W.create(tree, "SizeBox", "narrow")
    box:SetWidthOverride(width)
    box:SetContent(narrow)
    line:AddChildToHorizontalBox(box):SetPadding(padding(3, 0, 0, 0))
    return line
end

local function heading(tree, text)
    local back = W.create(tree, "Border", "heading")
    back:SetBrushColor({ R = 0, G = 0, B = 0, A = 0.85 })
    back:SetContent(wrapped(tree, text, 12, W.COLORS.title))
    return back
end

local function root_of(window)
    local tree = window.WidgetTree
    local root = unreal.valid(tree) and tree.RootWidget
    if unreal.valid(root) then return root, tree end
end

local function on_click(id)
    local name, action, location_id = id:match("^(%a+)_(%a+)_(%x+)$")
    if not name then return end
    local anywhere = false
    for _, state in pairs(windows) do
        if state.name == name and state.shown and state.anywhere then anywhere = true end
    end
    on_pick(action, location_id, anywhere)
end

local function build(name, root, tree)
    local kind = W.name_of(root:GetClass())
    assert(kind == "CanvasPanel", "the " .. name .. " window has an unexpected layout: " .. kind)
    W.hook_buttons(on_click)
    local panel = W.create(tree, "SizeBox", "panel")
    W.place(root, panel, config[name].x, config[name].y, 100)
    panel:SetWidthOverride(config[name].width)
    panel:SetVisibility(W.COLLAPSED)
    local back = W.create(tree, "Border", "backdrop")
    panel:SetContent(back)
    back:SetBrushColor({ R = 0.01, G = 0.015, B = 0.02, A = config.background })
    back:SetPadding({ Left = 3, Top = 3, Right = 3, Bottom = 3 })
    back:SetContent(W.create(tree, "VerticalBox", "column"))
end

local function add_buttons(name, tree, column, places)
    for _, place in ipairs(places) do
        add(column, place_button(tree, name .. "_go_" .. place.location_id, place.name, place.detail), 0, 0, 0, 4)
    end
end

-- Like add_buttons, with a star beside each place that makes it a favourite.
local function add_starred(name, tree, column, places)
    for _, place in ipairs(places) do
        local go = place_button(tree, name .. "_go_" .. place.location_id, place.name, place.detail)
        local star = place_button(tree, name .. "_star_" .. place.location_id, place.favourite and "★" or "☆")
        add(column, side_by_side(tree, go, star, STAR_WIDTH), 0, 0, 0, 4)
    end
end

local function add_note(tree, column, text, color) add(column, wrapped(tree, text, 9, color), 5, 0, 2, 6) end

-- list: { dropped, bases, players, favourites, recent, back, note }, or nil to hide the panel. `back` is a single place.
local function render(name, panel, tree, list)
    panel:SetVisibility(list and W.ONLY_CHILDREN or W.COLLAPSED)
    if not list then return end
    local column = panel:GetChildAt(0):GetChildAt(0)
    column:ClearChildren()
    if list.note then add_note(tree, column, list.note, W.COLORS.missing) end
    if #list.dropped > 0 then
        add(column, heading(tree, "Dropped"), 0, 0, 0, 4)
        add_buttons(name, tree, column, list.dropped)
    end
    if list.back then
        add(column, heading(tree, "Go back"), 0, 0, 0, 4)
        add_buttons(name, tree, column, { list.back })
    end
    add(column, heading(tree, "Bases"), 0, list.back and 6 or 0, 0, 4)
    add_buttons(name, tree, column, list.bases)
    if #list.bases == 0 then add_note(tree, column, "No other base.", W.COLORS.dim) end
    if #list.players > 0 then
        add(column, heading(tree, "Players"), 0, 6, 0, 4)
        add_buttons(name, tree, column, list.players)
    end
    local box = W.create(tree, "SizeBox", "points")
    add(column, box, 0, 0, 0, 0)
    box:SetMaxDesiredHeight(config.points_height)
    local scroll = W.create(tree, "ScrollBox", "scroll")
    box:SetContent(scroll)
    local rows = W.create(tree, "VerticalBox", "rows")
    scroll:AddChild(rows)
    if #list.favourites > 0 then
        add(rows, heading(tree, "Favourites"), 0, 6, 0, 4)
        add_starred(name, tree, rows, list.favourites)
    end
    add(rows, heading(tree, "Recent"), 0, 6, 0, 4)
    add_starred(name, tree, rows, list.recent)
    if #list.recent == 0 then
        add_note(tree, rows, "Travel points you use on the map appear here.", W.COLORS.dim)
    end
end

local function check(path, state)
    local window = StaticFindObject(path)
    if not unreal.valid(window) then
        windows[path] = nil
        return
    end
    if not window:IsVisible() then
        state.shown = nil
        return
    end
    local kind = WINDOWS[state.name]
    local respawn = kind.is_respawn ~= nil and kind.is_respawn(window)
    local anywhere = kind.can_travel ~= nil and kind.can_travel(window)
    local wanted = table.concat({ version, tostring(respawn), tostring(anywhere), current_base() or "" }, " ")
    if wanted == state.shown then return end
    local root, tree = root_of(window)
    local panel = root and W.child_of(root, "panel")
    if not panel then return end
    state.shown = wanted
    state.anywhere = anywhere
    render(state.name, panel, tree, not respawn and get_list(anywhere) or nil)
end

-- Returns true when it added a panel. Blueprint templates live under /Game and are skipped.
local function attach(name)
    local added = false
    for _, window in ipairs(FindAllOf(WINDOWS[name].class) or {}) do
        if unreal.valid(window) and window:GetFullName():find("/Engine/Transient", 1, true) then
            local root, tree = root_of(window)
            if root then
                if not W.child_of(root, "panel") then
                    build(name, root, tree)
                    added = true
                end
                local path = W.path_of(window)
                windows[path] = windows[path] or { name = name }
                check(path, windows[path])
            end
        end
    end
    return added
end

-- Draws the list again at the next tick.
function U.refresh() version, changed = version + 1, true end

-- Closes the map the way the game does after a travel request.
function U.close_map()
    for path, state in pairs(windows) do
        local window = state.name == "map" and StaticFindObject(path)
        if unreal.valid(window) and window:IsVisible() then window:CloseMap() end
    end
end

-- handlers.current_base() returns an id or nil, and runs often. handlers.list(anywhere) returns what to draw.
-- handlers.pick(action, location_id, anywhere) runs on a click. The action is "go" or "star".
-- `anywhere` means the player doesn't have to be in a base.
function U.start(handlers)
    current_base, get_list, on_pick = handlers.current_base, handlers.list, handlers.pick
    for name, window in pairs(WINDOWS) do
        if config[name].enabled then
            NotifyOnNewObject(window.path, function() tries[name] = { since = tick, done = 0 } end)
        end
    end
end

function U.tick()
    tick = tick + 1
    W.tick()
    for name, try in pairs(tries) do
        if tick - try.since >= ATTACH_AT_TICKS[try.done + 1] then
            try.done = try.done + 1
            if try.done == #ATTACH_AT_TICKS then tries[name] = nil end
            if attach(name) then tries[name] = nil end
        end
    end
    if changed or tick % CHECK_EVERY_TICKS == 0 then
        changed = false
        for path, state in pairs(windows) do check(path, state) end
    end
end

return U
