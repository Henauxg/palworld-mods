-- Loads the real ui.lua against stub widgets that only accept the calls real ones have.
local function name(s) return { ToString = function() return s end } end
local address = 0
local function widget(class, own_name, extra)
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
local world, hooks, hovers, notify, event_at, clock, logs, objects
local function window(root_class, outer)
    local root = widget(root_class or "CanvasPanel", "Root")
    local w = widget("Window", "W" .. address, outer)
    objects[w:GetFullName():match(" (.+)$")] = w
    w.container = "chest" .. address
    w.WidgetTree = { IsValid = function() return true end, RootWidget = root }
    w.WBP_IngameMenu_Chest = w
    return w, root
end
local function boot()
    world, hooks, hovers, notify, event_at, clock, logs = { WBP_ItemChest_C = {}, WBP_InventoryEquipment_C = {}, WBP_PalStorageMenu_C = {} }, {}, {}, {}, 1, 100, {}
    objects = {}
    FName = function(s) return s end
    FText = function(s) return s end
    LoadAsset = function() end
    FindAllOf = function(class) return world[class] end
    NotifyOnNewObject = function(path, f) notify[path:match("%.([%w_]+)$")] = f end
    RegisterHook = function(path, f) local to = path:find("Hover") and hovers or hooks to[#to + 1] = f end
    StaticFindObject = function(path)
        if path:find("^/Engine/Transient") or path:find("Default__") then return objects[path] end
        if path:find("AnmEvent_Click") then return { IsValid = function() return true end, GetAddress = function() return event_at end } end
        return { IsValid = function() return true end, class = path:match("%.([%w_]+)$") }
    end
    StaticConstructObject = function(class, _, own_name)
        local w = widget(class.class, own_name)
        objects[w:GetFullName():match(" (.+)$")] = w
        return w
    end
    slow = 0
    os.clock = function() clock = clock + slow return clock end
    keys = {}
    package.loaded.game = { menu_keys_work = function() return false end,
        set_menu_keys = function(on) if keys.broken then return false end keys[#keys + 1] = tostring(on) return true end,
        valid = function(o) return o and o:IsValid() or false end, log = function(t) logs[#logs + 1] = t end,
        window_container = function(w) return w.container end,
        set_icon = function(image, item) assert(item, "no item") image.icon = item end }
    package.loaded.ui = nil
    local ui, got = dofile(SCRIPTS .. "/ui.lua"), {}
    ui.start({ command = function(command, panel, arg) got[#got + 1] = panel .. ":" .. command .. (arg > 0 and arg or "") end,
        row = function(action, row) got[#got + 1] = action .. row end,
        text = function(text) got[#got + 1] = "text " .. tostring(text) end })
    local function run(n) for _ = 1, n or 6 do ui.tick() end end
    return ui, got, run
end
local function open(class, run, ...)
    local w, root = window(...)
    table.insert(world[class], w)
    notify[class]()
    run()
    return root, w
end
local function walk(w, visit) visit(w) for _, child in ipairs(w.children) do walk(child, visit) end end
-- The buttons in the strip, by command.
local function buttons(root)
    local found, count = {}, 0
    walk(root.children[1], function(w)
        if w.class == BUTTON then found[w.own:match("^Stash_btn_%a+_(%a+)")] = w count = count + 1 end
    end)
    return found, count
end
local function back_of(root)
    local column = root.children[1].children[1].children[1]
    return column.children[#column.children]
end
local function answer(root)
    local texts = {}
    for i, line in ipairs(back_of(root).children[1].children) do texts[i] = line.text end
    return table.concat(texts, "|")
end
local function click(button) for _, hook in ipairs(hooks) do hook({ get = function() return button end }) end end

local function keep_list(rows)
    return { title = "Keep list", buttons = { { command = "keep", text = "Add" }, { command = "close" } }, lines = { { style = "text", text = "Hint" } },
        layout = "range", rows = rows }
end
local function side_list(root) return root.children[2].children[1].children[1].children[1] end
local function side_button(root, command)
    local found
    walk(root.children[2], function(w) if w.class == BUTTON and w.own:find("_" .. command .. "_") then found = w end end)
    return found
end
local function field_in(root)
    local found
    walk(root, function(w) if w.class == "PalEditableTextBox" then found = w end end)
    return found
end
local T = {}
function T.adds_one_panel_per_window()
    local _, _, run = boot()
    local chest, bag = open("WBP_ItemChest_C", run), open("WBP_InventoryEquipment_C", run)
    assert(chest.children[1].children[1].brush.A == require("config").buttons.background)
    notify.WBP_ItemChest_C() run()
    assert(#chest.children == 1 and select(2, buttons(chest)) == 9 and select(2, buttons(bag)) == 8 and #hooks == 1)
    local second = open("WBP_ItemChest_C", run)
    assert(#second.children == 1 and #chest.children == 1)
end
function T.chest_buttons_are_apart_from_personal_ones()
    local _, got, run = boot()
    local function layout(root)
        local seen = {}
        walk(root.children[1], function(w)
            if w.class == "TextBlock" then seen[#seen + 1] = w.own:find("Stash_title") and "[" .. w.text .. "]" or w.text end
        end)
        return table.concat(seen, ", ")
    end
    local chest, bag = open("WBP_ItemChest_C", run), open("WBP_InventoryEquipment_C", run)
    local common = "[My items], Restock, F4, Auto-deposit, F6, Auto-refill, F7, Keep list, Base stock, [My gold], Deposit gold, Take gold, "
    assert(layout(chest) == common .. "[This chest], Chest setup, Help", layout(chest))
    assert(layout(bag) == common .. "Help", layout(bag))
    click(buttons(chest).setup)
    assert(got[1] == "chest:setup")
end
function T.click_runs_the_command_once()
    local _, got, run = boot()
    local root = open("WBP_ItemChest_C", run)
    click(buttons(root).deposit) click(buttons(root).deposit)
    assert(#got == 1 and got[1] == "chest:deposit", got[1])
    clock = clock + 1
    click(buttons(root).deposit)
    assert(#got == 2)
end
function T.replacing_a_list_needs_two_clicks()
    local ui, got, run = boot()
    local root = open("WBP_ItemChest_C", run)
    ui.open_panel("chest", { title = "Chest setup", buttons = {}, lines = { { buttons = { { command = "request" } } } } }) run()
    local keep = side_button(root, "request")
    click(keep) run()
    assert(#got == 0 and answer(root):find("Click again"))
    clock = clock + 1 click(keep)
    assert(got[1] == "chest:request")
    clock = clock + 1 click(keep) clock = clock + 9 click(keep)
    assert(#got == 1)
end
function T.ignores_the_games_own_buttons()
    local _, got, run = boot()
    open("WBP_ItemChest_C", run)
    local before = #logs
    click(widget(BUTTON, "WBP_Menu_btn_12"))
    assert(#got == 0 and #logs == before)
end
function T.shows_coloured_lines_and_hides_when_empty()
    local ui, _, run = boot()
    local root = open("WBP_ItemChest_C", run)
    assert(back_of(root).visibility == 1)
    ui.add("chest", "Missing (1)", "missing") ui.add("chest", "Wood: 1 of 5", "text") run()
    local lines = back_of(root).children[1].children
    assert(answer(root) == "Missing (1)|Wood: 1 of 5" and back_of(root).visibility == 3)
    assert(lines[1].color.G < 0.5 and lines[2].color.G == 1)
    ui.clear("chest") ui.add("chest", "Done", "good") run()
    assert(answer(root) == "Done")
    ui.clear("chest") run()
    assert(answer(root) == "" and back_of(root).visibility == 1)
end
function T.a_window_that_is_not_complete_yet_gets_its_panel_later()
    local _, _, run = boot()
    open("WBP_ItemChest_C", run)
    local w, root = window()
    local tree = w.WidgetTree
    w.WidgetTree = nil
    table.insert(world.WBP_ItemChest_C, w) notify.WBP_ItemChest_C() run(3)
    assert(#root.children == 0)
    w.WidgetTree = tree run(10)
    assert(#root.children == 1)
end
function T.an_open_window_is_found_without_a_search()
    local ui, _, run = boot()
    local root = open("WBP_ItemChest_C", run)
    FindAllOf = function() error("searched") end
    ui.add("chest", "Done", "good") run()
    assert(answer(root) == "Done")
end
function T.skips_templates_and_gives_up()
    local _, _, run = boot()
    local root = open("WBP_ItemChest_C", run, nil, "/Game/Pal/Template")
    run(60)
    local searches = 0 FindAllOf = function() searches = searches + 1 end run(60)
    assert(#root.children == 0 and searches == 0)
end
function T.unexpected_layout_is_left_alone()
    local ui, _, run = boot()
    local _, root = window("Overlay")
    world.WBP_ItemChest_C = { { } }
    world.WBP_ItemChest_C[1] = (function() local w = window() w.WidgetTree.RootWidget = root return w end)()
    notify.WBP_ItemChest_C()
    local failed = false
    for _ = 1, 30 do failed = not pcall(ui.tick) or failed end
    assert(failed and #root.children == 0)
end
function T.hooks_again_when_the_button_class_is_reloaded()
    local _, got, run = boot()
    open("WBP_ItemChest_C", run)
    event_at = 2
    local root = open("WBP_InventoryEquipment_C", run)
    assert(#hooks == 2)
    click(buttons(root).deposit)
    assert(#got == 1 and got[1] == "inventory:deposit")
end
function T.keep_list_builds_rows_and_reports_clicks()
    local ui, got, run = boot()
    local root = open("WBP_InventoryEquipment_C", run)
    assert(not ui.panel_open("inventory"))
    local rows = {}
    for i = 1, 5 do rows[i] = { item = "id" .. i, name = "Item" .. i, have = i + 1, min = i, max = i } end
    rows[1].have, rows[5].max = 0, nil
    slow = 0.005 ui.open_panel("inventory", keep_list(rows)) ui.tick()
    local list = side_list(root).children[4]
    assert(ui.panel_open("inventory") and not ui.panel_open("chest") and #list.children == 2, "only some rows when they are slow")
    run() slow = 0
    assert(#list.children == 5)
    local function cells(i) return list.children[i].children[1].children end
    local function text(i, column) return cells(i)[column].children[1] end
    local function read(i) return table.concat({ text(i, 2).text, text(i, 3).text, text(i, 5).text, text(i, 8).text }, " ") end
    assert(read(1) == "Item1 0 1 1" and read(5) == "Item5 6 5 no max", read(5))
    assert(cells(2)[1].children[1].icon == "id2")
    assert(text(1, 3).color.G == 0.4 and text(2, 3).color.G == 0.8 and text(5, 3).color.R == 0.3, "too few, too many, fine")
    local plus = cells(3)[6].children[1].children[2]
    click(plus) click(plus) clock = clock + 0.2 click(plus)
    assert(table.concat(got, " ") == "minup3 minup3", table.concat(got, " "))
    rows[3].min = 4 assert(ui.show_rows({ [3] = rows[3] }))
    assert(read(3) == "Item3 4 4 3", read(3))
    rows[3].dropped = true ui.show_rows({ [3] = rows[3] })
    assert(read(3) == "Item3 4 - -")
    ui.open_panel("inventory", keep_list(rows))
    assert(#root.children == 2 and ui.show_rows({ [5] = rows[5] }), "a row that is not built yet is skipped") run()
    click(side_button(root, "keep"))
    assert(got[#got] == "inventory:keep")
    click(side_button(root, "close")) run()
    assert(#root.children == 1 and not ui.panel_open("inventory") and not ui.show_rows({}))
end
function T.setup_panel_has_lines_of_buttons()
    local ui, got, run = boot()
    local root, w = open("WBP_ItemChest_C", run)
    assert(ui.panel_container() == nil)
    ui.open_panel("chest", { title = "Keep list", buttons = { { command = "close" } }, lines = { { style = "title", text = "Name" },
        { buttons = { { command = "use", arg = 1, text = "One", active = true }, { command = "use", arg = 2, text = "Two" }, { command = "add" } } } } })
    run()
    assert(ui.panel_container() == w.container and ui.show_rows({}))
    local line = side_list(root).children[3].children
    assert(#line == 3 and line[1].width == 190)
    local one, two = line[1].children[1].children, line[2].children[1].children
    assert(one[3].text == "One" and one[3].color.R == 0.3 and two[3].text == "Two" and two[3].color.R == 1)
    click(one[2]) click(two[2]) click(line[3].children[1].children[2])
    assert(table.concat(got, " ") == "chest:use1 chest:use2 chest:add", table.concat(got, " "))
    w.hidden = true
    assert(ui.panel_container() == nil and not ui.panel_open("chest"))
    ui.close_panel()
    assert(#root.children == 1)
end
function T.stock_rows_show_places_and_warnings()
    local ui, _, run = boot()
    local root = open("WBP_InventoryEquipment_C", run)
    local rows = { { item = "a", name = "Wood", have = 5, where = "mats", warn = 10 }, { item = "b", name = "Ore", have = 5, where = "x" } }
    ui.open_panel("inventory", { title = "Base stock", buttons = {}, lines = {}, layout = "stock", rows = rows, headings = { have = "Total" } }) run()
    local function read(line)
        local t = {}
        walk(line, function(c) if c.class == "TextBlock" then t[#t + 1] = c.text end end)
        return table.concat(t, " ")
    end
    local list = side_list(root)
    assert(read(list.children[2]) == "Item Total Stored in Warn below", read(list.children[2]))
    local lines = list.children[3].children
    assert(read(lines[1]) == "Wood 5 mats - 10 +" and read(lines[2]) == "Ore 5 x - off +", read(lines[1]))
    assert(lines[1].children[1].children[3].children[1].color.G == 0.4 and lines[2].children[1].children[3].children[1].color.R == 1)
    rows[2].warn = 1 ui.show_rows({ [2] = rows[2] }) assert(read(lines[2]) == "Ore 5 x - 1 +")
end
function T.menu_keys_are_off_while_typing()
    local ui, _, run = boot()
    local root = open("WBP_PalStorageMenu_C", run)
    local field = field_in(root)
    assert(#keys == 0)
    field.focused = true run(40) assert(table.concat(keys, " ") == "false", "asked once")
    field.focused = false run(5) assert(#keys == 1, "the last key is still down") run(10) assert(table.concat(keys, " ") == "false true")
    field.focused = true run() objects = {} keys.broken = true run(20) assert(keys[#keys] == "false")
    keys.broken = false run(1) assert(keys[#keys] == "true", "tries again until the keys are back")
    run(20) assert(#keys == 4)
end
function T.stock_search_hides_rows_and_survives_a_redraw()
    local ui, got, run = boot()
    local root = open("WBP_InventoryEquipment_C", run)
    local function panel() return { title = "Base stock", buttons = { { command = "close" } }, lines = {}, layout = "stock", search = true,
        rows = { { item = "a", name = "Wood", have = 5 }, { item = "b", name = "Iron Ore", have = 5 }, { item = "c", name = "Coal", have = 5 } } } end
    local function shown()
        local names = {}
        for _, row in ipairs(side_list(root).children[4].children) do
            if row.visibility ~= 1 then names[#names + 1] = row.children[1].children[2].children[1].text end
        end
        return table.concat(names, ",")
    end
    ui.open_panel("inventory", panel()) run() assert(shown() == "Wood,Iron Ore,Coal", shown())
    field_in(root).typed = "ORE" run() assert(shown() == "Iron Ore", shown())
    click(side_list(root).children[4].children[2].children[1].children[7].children[1].children[2]) assert(got[#got] == "warnup2", "rows keep their number")
    ui.open_panel("inventory", panel()) run() assert(field_in(root).typed == "ORE" and shown() == "Iron Ore")
    field_in(root).typed = "" run() assert(shown() == "Wood,Iron Ore,Coal")
    field_in(root).typed = "coal" run() click(side_button(root, "close")) run()
    ui.open_panel("inventory", panel()) run() assert(field_in(root).typed == "" and shown() == "Wood,Iron Ore,Coal", "closing forgets the text")
end
function T.tells_which_window_is_on_the_screen()
    local ui, _, run = boot()
    assert(ui.visible_window() == nil)
    local _, w = open("WBP_ItemChest_C", run)
    assert(ui.visible_window() == "chest")
    w.hidden = true assert(ui.visible_window() == nil)
    objects = {} assert(ui.visible_window() == nil)
end
function T.keep_list_ignores_closed_windows()
    local ui, _, run = boot()
    local old, old_window = open("WBP_InventoryEquipment_C", run)
    ui.open_panel("inventory", keep_list({})) run()
    old_window.hidden = true
    local new = open("WBP_InventoryEquipment_C", run)
    assert(not ui.panel_open("inventory"), "the closed window's list does not count")
    ui.open_panel("inventory", keep_list({})) run()
    assert(#new.children == 2 and #old.children == 1, "the closed window lost its list")
end
local PALS = { title = "Palbox search", buttons = { { command = "close" } }, lines = { { style = "text", text = "2 match" } }, layout = "pals",
    rows = { { name = "Anubis", level = 40, gender = "Male", works = "Mining 3", place = "Box 1, slot 2" } } }
function T.palbox_field_reports_what_is_typed_and_when_it_closes()
    local ui, got, run = boot()
    local root, w = open("WBP_PalStorageMenu_C", run)
    local field = field_in(root)
    local style = field.WidgetStyle
    assert(style.TextStyle.Font.Size == 12 and style.ForegroundColor.SpecifiedColor.R == 1 and style.BackgroundImageNormal.TintColor.SpecifiedColor.R < 0.1)
    assert(field and got[1] == "text " and ui.visible_window() == nil)
    field.typed = "anu" run()
    w.hidden = true run()
    w.hidden = false run()
    assert(table.concat(got, "|") == "text |text anu|text nil|text anu", table.concat(got, "|"))
    click(buttons(root).search)
    assert(got[#got] == "palbox:search")
    objects = {} run()
    assert(got[#got] == "text nil")
end
function T.palbox_results_open_under_the_field()
    local ui, got, run = boot()
    local root = open("WBP_PalStorageMenu_C", run)
    ui.open_panel("palbox", PALS) run()
    local place, field_place = root.children[2].slotSetPosition, root.children[1].slotSetPosition
    assert(place.X == field_place.X and place.Y > field_place.Y and root.children[2].width == root.children[1].width)
    local row = side_list(root).children[4].children[1].children[1].children
    assert(row[1].children[1].text == "Anubis" and row[2].children[1].text == "40" and row[5].children[1].text == "Box 1, slot 2")
    click(row[6].children[1].children[2])
    assert(got[#got] == "goto1", got[#got])
    ui.add("palbox", "Anubis: Box 1, slot 2", "good") run()
    assert(answer(root) == "Anubis: Box 1, slot 2")
end
function T.palbox_search_gets_a_canvas_in_an_overlay_window()
    local ui, _, run = boot()
    local root = open("WBP_PalStorageMenu_C", run, "Overlay")
    notify.WBP_PalStorageMenu_C() run()
    assert(#root.children == 1 and root.children[1].class == "CanvasPanel" and root.children[1].visibility == 4)
    assert(field_in(root) and #root.children[1].children == 1)
    ui.open_panel("palbox", PALS) run()
    assert(ui.panel_open("palbox") and #root.children[1].children == 2)
end
function T.a_broken_icon_leaves_the_row_usable()
    local ui, _, run = boot()
    local root = open("WBP_InventoryEquipment_C", run)
    ui.open_panel("inventory", keep_list({ { name = "Odd", have = 1, min = 1, max = 1 } })) run()
    assert(#side_list(root).children[4].children[1].children[1].children == 11 and logs[#logs]:find("item icon"))
end
function T.buttons_light_up_under_the_mouse()
    local _, _, run = boot()
    local root = open("WBP_InventoryEquipment_C", run)
    local first, second = buttons(root).deposit, buttons(root).refill
    local function lit(button) return button.parent.children[1].brush.G > 0.2 end
    local function hover(button) for _, f in ipairs(hovers) do f({ get = function() return button end }) end end
    first.hovered = true hover(first) run()
    assert(lit(first) and not lit(second))
    first.hovered, second.hovered = false, true hover(second)
    assert(not lit(first) and lit(second))
    second.hovered = false run(1)
    assert(not lit(second))
    hover(widget(BUTTON, "WBP_Menu_btn_12"))
    first.hovered = true hover(first)
    objects = {} run()
    assert(#logs == 1 and logs[1]:find("font"), logs[2])
end
function T.text_copies_the_games_font_without_changing_it()
    local _, _, run = boot()
    local function font(face, size) return { Size = size, FontObject = { IsValid = function() return true end, GetFullName = function() return "Font " .. face end } } end
    local sample = widget("BP_PalTextBlock_C", "T1")
    function sample:GetClass() return { GetFullName = function() return "Class /Game/X/BP_PalTextBlock.BP_PalTextBlock_C" end } end
    sample.Font = font("/Game/NotoSans", 33)
    objects["/Game/X/BP_PalTextBlock.Default__BP_PalTextBlock_C"] = { IsValid = function() return true end, Font = font("/Engine/Roboto", 9) }
    objects[sample:GetFullName():match(" (.+)$")] = sample
    world.BP_PalTextBlock_C = { sample }
    local root = open("WBP_InventoryEquipment_C", run)
    local label = buttons(root).deposit.parent.children[3]
    assert(label.Font.Size == 10 and label.Font.FontObject:GetFullName() == "Font /Game/NotoSans" and sample.Font.Size == 33)
end
function T.long_answers_open_beside_the_buttons()
    local ui, got, run = boot()
    local root = open("WBP_InventoryEquipment_C", run)
    local help = buttons(root).help
    local function long_answer()
        ui.add("inventory", "9 complete", "title") ui.add("inventory", "Complete (9)", "ok")
        ui.add("inventory", "a\nb\nc\nd\ne\nf\ng\nh\ni", "text") run()
    end
    ui.open_panel("inventory", keep_list({ { item = "Wood", name = "Wood", have = 1, min = 1, max = 1 } })) run()
    click(help) long_answer()
    assert(#root.children == 2 and not ui.panel_open("inventory") and answer(root) == "9 complete", answer(root))
    local list = root.children[2].children[1].children[1].children[1]
    assert(#list.children == 3 and list.children[2].text == "Complete (9)")
    clock = clock + 1 click(help) run()
    assert(#got == 1 and #root.children == 1 and answer(root) == "", "the same button closes it")
    clock = clock + 1 click(help) long_answer()
    assert(#got == 2 and #root.children == 2)
    click(side_button(root, "close")) run()
    assert(#got == 2 and #root.children == 1, "Close closes it")
    clock = clock + 1 click(help) ui.add("inventory", "1 complete", "title") run()
    clock = clock + 1 click(help)
    assert(#got == 4, "a short answer does not turn the button into a close button")
    clock = clock + 1 click(buttons(root).deposit) long_answer() clock = clock + 1 click(buttons(root).deposit)
    assert(#got == 6, "deposit always deposits")
end
return T
