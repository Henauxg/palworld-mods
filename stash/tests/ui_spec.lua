-- Runs the real ui.lua and the shared panels against the stand-in windows.
local S = require("windows_stub")
local widget, window, open, walk, buttons, back_of = S.widget, S.window, S.open, S.walk, S.buttons, S.back_of
local answer, click, side_list, side_button, field_in = S.answer, S.click, S.side_list, S.side_button, S.field_in
local BUTTON = "WBP_Menu_btn_C"
local function boot()
    package.loaded.game = { window_container = function(w) return w.container end,
        set_icon = function(image, item) assert(item, "no item") image.icon = item end }
    return S.boot()
end
local function keep_list(rows)
    return { title = "Keep list", buttons = { { command = "keep", text = "Add" }, { command = "close" } }, lines = { { style = "text", text = "Hint" } },
        layout = "range", rows = rows }
end
local T = {}
function T.items_to_add_have_one_button_each()
    local ui, got, run = boot()
    local root = open("WBP_InventoryEquipment_C", run)
    local rows = { { item = "Wood", name = "Wood", have = 50 }, { item = "Ore", name = "Ore", have = 5 } }
    ui.open_panel("inventory", { title = "Add items: Default", buttons = { { command = "keep", text = "All" }, { command = "edit", text = "Back" } },
        lines = {}, layout = "pick", rows = rows, search = true, headings = { min = "In the list" } }) run()
    local function texts() local t = {} walk(root.children[2], function(w) if w.class == "TextBlock" then t[#t + 1] = w.text end end) return table.concat(t, "|") end
    assert(texts():find("Item|You have|In the list|Wood|50|Add||Ore|5|Add|", 1, true), texts())
    local second
    walk(root.children[2], function(w) if w.class == BUTTON and w.own:find("row_pick_2") then second = w end end)
    click(second) assert(got[#got] == "pick2")
    rows[2].min, rows[2].max = 5, 5 ui.show_rows({ [2] = rows[2] }) assert(texts():find("Ore|5|Add|5", 1, true), texts())
    rows[2].dropped = true ui.show_rows({ [2] = rows[2] }) assert(texts():find("Ore|5|Add|-", 1, true), texts())
end
function T.adds_one_panel_per_window()
    local _, _, run, s = boot()
    local chest, bag = open("WBP_ItemChest_C", run), open("WBP_InventoryEquipment_C", run)
    assert(chest.children[1].children[1].brush.A == require("config").buttons.background)
    s.notify.WBP_ItemChest_C() run()
    assert(#chest.children == 1 and select(2, buttons(chest)) == 9 and select(2, buttons(bag)) == 8 and #s.hooks == 1)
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
    local _, got, run, s = boot()
    local root = open("WBP_ItemChest_C", run)
    click(buttons(root).deposit) click(buttons(root).deposit)
    assert(#got == 1 and got[1] == "chest:deposit", got[1])
    s.clock = s.clock + 1
    click(buttons(root).deposit)
    assert(#got == 2)
end
function T.replacing_a_list_needs_two_clicks()
    local ui, got, run, s = boot()
    local root = open("WBP_ItemChest_C", run)
    ui.open_panel("chest", { title = "Chest setup", buttons = {}, lines = { { buttons = { { command = "request" } } } } }) run()
    local keep = side_button(root, "request")
    click(keep) run()
    assert(#got == 0 and answer(root):find("Click again"))
    s.clock = s.clock + 1 click(keep)
    assert(got[1] == "chest:request")
    s.clock = s.clock + 1 click(keep) s.clock = s.clock + 9 click(keep)
    assert(#got == 1)
end
function T.ignores_the_games_own_buttons()
    local _, got, run, s = boot()
    open("WBP_ItemChest_C", run)
    local before = #s.logs
    click(widget(BUTTON, "WBP_Menu_btn_12"))
    assert(#got == 0 and #s.logs == before)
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
    local _, _, run, s = boot()
    open("WBP_ItemChest_C", run)
    local w, root = window()
    local tree = w.WidgetTree
    w.WidgetTree = nil
    table.insert(s.world.WBP_ItemChest_C, w) s.notify.WBP_ItemChest_C() run(3)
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
    local ui, _, run, s = boot()
    local _, root = window("Overlay")
    s.world.WBP_ItemChest_C = { { } }
    s.world.WBP_ItemChest_C[1] = (function() local w = window() w.WidgetTree.RootWidget = root return w end)()
    s.notify.WBP_ItemChest_C()
    local failed = false
    for _ = 1, 30 do failed = not pcall(ui.tick) or failed end
    assert(failed and #root.children == 0)
end
function T.hooks_again_when_the_button_class_is_reloaded()
    local _, got, run, s = boot()
    open("WBP_ItemChest_C", run)
    s.event_at = 2
    local root = open("WBP_InventoryEquipment_C", run)
    assert(#s.hooks == 2)
    click(buttons(root).deposit)
    assert(#got == 1 and got[1] == "inventory:deposit")
end
function T.keep_list_builds_rows_and_reports_clicks()
    local ui, got, run, s = boot()
    local root = open("WBP_InventoryEquipment_C", run)
    assert(not ui.panel_open("inventory"))
    local rows = {}
    for i = 1, 5 do rows[i] = { item = "id" .. i, name = "Item" .. i, have = i + 1, min = i, max = i } end
    rows[1].have, rows[5].max = 0, nil
    s.slow = 0.005 ui.open_panel("inventory", keep_list(rows)) ui.tick()
    local list = side_list(root).children[4]
    assert(ui.panel_open("inventory") and not ui.panel_open("chest") and #list.children == 2, "only some rows when they are s.slow")
    run() s.slow = 0
    assert(#list.children == 5)
    local function cells(i) return list.children[i].children[1].children end
    local function text(i, column) return cells(i)[column].children[1] end
    local function read(i) return table.concat({ text(i, 2).text, text(i, 3).text, text(i, 5).text, text(i, 8).text }, " ") end
    assert(read(1) == "Item1 0 1 1" and read(5) == "Item5 6 5 no max", read(5))
    assert(cells(2)[1].children[1].icon == "id2")
    assert(text(1, 3).color.G == 0.4 and text(2, 3).color.G == 0.8 and text(5, 3).color.R == 0.3, "too few, too many, fine")
    local plus = cells(3)[6].children[1].children[2]
    click(plus) click(plus) s.clock = s.clock + 0.2 click(plus)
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
    local ui, _, run, s = boot()
    assert(ui.visible_window() == nil)
    local _, w = open("WBP_ItemChest_C", run)
    assert(ui.visible_window() == "chest")
    w.hidden = true assert(ui.visible_window() == nil)
    s.objects = {} assert(ui.visible_window() == nil)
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
-- Puts a button in its window by path, like in the game.
local function click_in(w, button)
    local path = w:GetFullName() .. ".WidgetTree." .. button.own
    button.GetFullName = function() return path end
    click(button)
end
function T.a_click_only_draws_in_its_own_window()
    local ui, got, run, s = boot()
    local first, w1 = open("WBP_InventoryEquipment_C", run)
    local second, w2 = open("WBP_InventoryEquipment_C", run)
    ui.add("inventory", "Both", "good") run() assert(answer(first) == "Both" and answer(second) == "Both")
    click_in(w1, buttons(first).deposit) ui.add("inventory", "One", "good") run()
    assert(got[1] == "inventory:deposit" and answer(first) == "One" and answer(second) == "Both", answer(second))
    ui.open_panel("inventory", keep_list({})) run() assert(#first.children == 2 and #second.children == 1)
    s.clock = s.clock + 1 click_in(w2, buttons(second).deposit) ui.open_panel("inventory", keep_list({})) run()
    assert(#first.children == 1 and #second.children == 2, "the panel moves to the other window")
    w2.hidden = true ui.clear("inventory") ui.add("inventory", "Back", "good") run() assert(answer(first) == "Back")
end
function T.many_opened_windows_do_not_make_clicks_slower()
    local ui, _, run, s = boot()
    local lookups, find = 0, StaticFindObject
    StaticFindObject = function(path) lookups = lookups + 1 return find(path) end
    local function click_cost()
        local root, w = open("WBP_InventoryEquipment_C", run)
        s.clock, lookups = s.clock + 1, 0
        click_in(w, buttons(root).deposit) ui.add("inventory", "Done", "good") run(1)
        assert(answer(root) == "Done")
        s.world.WBP_InventoryEquipment_C, s.objects = {}, {}    -- the game destroys it
        return lookups
    end
    local first, last = click_cost(), nil
    for _ = 1, 300 do last = click_cost() end
    assert(last <= first + 2, first .. " lookups, then " .. last)
    assert(ui.load():find("^[01] windows known, 0 alive"), ui.load())
    for _ = 1, 300 do open("WBP_InventoryEquipment_C", run) end    -- closed, but never destroyed
    last = click_cost() assert(last <= first + 2, "with old windows in memory: " .. last)
end
function T.a_broken_icon_leaves_the_row_usable()
    local ui, _, run, s = boot()
    local root = open("WBP_InventoryEquipment_C", run)
    ui.open_panel("inventory", keep_list({ { name = "Odd", have = 1, min = 1, max = 1 } })) run()
    assert(#side_list(root).children[4].children[1].children[1].children == 11 and s.logs[#s.logs]:find("item icon"))
end
function T.buttons_light_up_under_the_mouse()
    local _, _, run, s = boot()
    local root = open("WBP_InventoryEquipment_C", run)
    local first, second = buttons(root).deposit, buttons(root).refill
    local function lit(button) return button.parent.children[1].brush.G > 0.2 end
    local function hover(button) for _, f in ipairs(s.hovers) do f({ get = function() return button end }) end end
    first.hovered = true hover(first) run()
    assert(lit(first) and not lit(second))
    first.hovered, second.hovered = false, true hover(second)
    assert(not lit(first) and lit(second))
    second.hovered = false run(1)
    assert(not lit(second))
    hover(widget(BUTTON, "WBP_Menu_btn_12"))
    first.hovered = true hover(first)
    s.objects = {} run()
    assert(#s.logs == 1 and s.logs[1]:find("font"), s.logs[2])
end
function T.text_copies_the_games_font_without_changing_it()
    local _, _, run, s = boot()
    local function font(face, size) return { Size = size, FontObject = { IsValid = function() return true end, GetFullName = function() return "Font " .. face end } } end
    local sample = widget("BP_PalTextBlock_C", "T1")
    function sample:GetClass() return { GetFullName = function() return "Class /Game/X/BP_PalTextBlock.BP_PalTextBlock_C" end } end
    sample.Font = font("/Game/NotoSans", 33)
    s.objects["/Game/X/BP_PalTextBlock.Default__BP_PalTextBlock_C"] = { IsValid = function() return true end, Font = font("/Engine/Roboto", 9) }
    s.objects[sample:GetFullName():match(" (.+)$")] = sample
    s.world.BP_PalTextBlock_C = { sample }
    local root = open("WBP_InventoryEquipment_C", run)
    local label = buttons(root).deposit.parent.children[3]
    assert(label.Font.Size == 10 and label.Font.FontObject:GetFullName() == "Font /Game/NotoSans" and sample.Font.Size == 33)
end
function T.long_answers_open_beside_the_buttons()
    local ui, got, run, s = boot()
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
    s.clock = s.clock + 1 click(help) run()
    assert(#got == 1 and #root.children == 1 and answer(root) == "", "the same button closes it")
    s.clock = s.clock + 1 click(help) long_answer()
    assert(#got == 2 and #root.children == 2)
    click(side_button(root, "close")) run()
    assert(#got == 2 and #root.children == 1, "Close closes it")
    s.clock = s.clock + 1 click(help) ui.add("inventory", "1 complete", "title") run()
    s.clock = s.clock + 1 click(help)
    assert(#got == 4, "a short answer does not turn the button into a close button")
    s.clock = s.clock + 1 click(buttons(root).deposit) long_answer() s.clock = s.clock + 1 click(buttons(root).deposit)
    assert(#got == 6, "deposit always deposits")
end
return T
