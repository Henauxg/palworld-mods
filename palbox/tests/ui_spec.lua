-- Runs the real ui.lua and the shared panels against the stand-in windows.
local S = require("windows_stub")
local boot, open, buttons, answer, click, side_list, field_in = S.boot, S.open, S.buttons, S.answer, S.click, S.side_list, S.field_in
local PALS = { title = "Palbox search", buttons = { { command = "close" } }, lines = { { style = "text", text = "2 match" } }, layout = "pals",
    rows = { { name = "Anubis", level = 40, gender = "Male", works = "Mining 3", place = "Box 1, slot 2" } } }
local T = {}
function T.menu_keys_are_off_while_typing()
    local ui, _, run, s = boot()
    local root = open("WBP_PalStorageMenu_C", run)
    local field = field_in(root)
    assert(#s.keys == 0)
    field.focused = true run(40) assert(table.concat(s.keys, " ") == "false", "asked once")
    field.focused = false run(5) assert(#s.keys == 1, "the last key is still down") run(10) assert(table.concat(s.keys, " ") == "false true")
    field.focused = true run() s.objects = {} s.keys.broken = true run(20) assert(s.keys[#s.keys] == "false")
    s.keys.broken = false run(1) assert(s.keys[#s.keys] == "true", "tries again until the s.keys are back")
    run(20) assert(#s.keys == 4)
end
function T.palbox_field_reports_what_is_typed_and_when_it_closes()
    local ui, got, run, s = boot()
    local root, w = open("WBP_PalStorageMenu_C", run)
    local field = field_in(root)
    local style = field.WidgetStyle
    assert(style.TextStyle.Font.Size == 12 and style.ForegroundColor.SpecifiedColor.R == 1 and style.BackgroundImageNormal.TintColor.SpecifiedColor.R < 0.1)
    assert(field and got[1] == "text ")
    field.typed = "anu" run()
    w.hidden = true run()
    w.hidden = false run()
    assert(table.concat(got, "|") == "text |text anu|text nil|text anu", table.concat(got, "|"))
    click(buttons(root).search)
    assert(got[#got] == "palbox:search")
    s.objects = {} run()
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
    local ui, _, run, s = boot()
    local root = open("WBP_PalStorageMenu_C", run, "Overlay")
    s.notify.WBP_PalStorageMenu_C() run()
    assert(#root.children == 1 and root.children[1].class == "CanvasPanel" and root.children[1].visibility == 4)
    assert(field_in(root) and #root.children[1].children == 1)
    ui.open_panel("palbox", PALS) run()
    assert(ui.panel_open("palbox") and #root.children[1].children == 2)
end
return T
