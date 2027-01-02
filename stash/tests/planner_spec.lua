local P, K = require("planner"), require("keep")
local CAT = { Wood = { "Material" }, Stone = { "Material" }, Berry = { "Food" }, Sword = { "Weapon" } }
local function cats(item) return CAT[item] end
local function slot(i, item, count, max) return { index = i, item = item, count = count or 0, max = max or 100 } end
local function chest(key, slots, o)
    o = o or {}
    return { key = key, slots = slots, off = o.off or {}, allowed = o.allowed or {}, individual = o.individual or false }
end
local function moved(moves, key)
    local n = 0
    for _, m in ipairs(moves) do if not key or m.chest.key == key then n = n + m.count end end
    return n
end
local T = {}

function T.keeps_quantity_across_stacks()
    local moves, left = P.deposit({ slot(0, "Wood", 60), slot(1, "Wood", 60) }, { chest("a", { slot(0), slot(1) }) }, { Wood = 80 }, cats)
    assert(moved(moves) == 40 and next(left) == nil)
    assert(moves[1].from.index == 1)
end
function T.respects_category_filter()
    local moves, left = P.deposit({ slot(0, "Berry", 5) }, { chest("a", { slot(0) }, { off = { Food = true } }) }, {}, cats)
    assert(#moves == 0 and left.Berry == 5)
end
function T.individual_filter_only_takes_listed()
    local c = { chest("a", { slot(0) }, { individual = true, allowed = { Wood = true } }) }
    local moves, left = P.deposit({ slot(0, "Wood", 5), slot(1, "Stone", 5) }, c, {}, cats)
    assert(moved(moves) == 5 and left.Stone == 5)
end
function T.unknown_category_skips_filtered_chest()
    assert(not P.accepts(chest("a", {}, { off = { Food = true } }), "Odd", nil))
    assert(P.accepts(chest("a", {}), "Odd", nil))
end
function T.target_order()
    local order = P.targets({ chest("open", { slot(0) }), chest("narrow", { slot(0) }, { off = { Food = true, Weapon = true } }),
        chest("has", { slot(0, "Wood", 1) }), chest("only", { slot(0) }, { individual = true, allowed = { Wood = true } }) }, "Wood", CAT.Wood)
    local keys = {}
    for i, c in ipairs(order) do keys[i] = c.key end
    assert(table.concat(keys, ",") == "only,has,narrow,open", table.concat(keys, ","))
end
function T.overflow_goes_to_next_chest_then_left()
    local moves, left = P.deposit({ slot(0, "Wood", 100), slot(1, "Wood", 100) },
        { chest("a", { slot(0, "Wood", 50) }), chest("b", { slot(0) }) }, {}, cats)
    assert(moved(moves, "a") == 50 and moved(moves, "b") == 100 and left.Wood == 50)
end
function T.never_mixes_items_in_a_slot()
    local moves, left = P.deposit({ slot(0, "Wood", 10) }, { chest("a", { slot(0, "Stone", 1) }) }, {}, cats)
    assert(#moves == 0 and left.Wood == 10)
end
function T.unstackable_uses_one_slot_each()
    local moves = P.deposit({ slot(0, "Sword", 1, 1), slot(1, "Sword", 1, 1) }, { chest("a", { slot(0), slot(1) }) }, {}, cats)
    assert(#moves == 2 and moves[1].to ~= moves[2].to)
end
function T.refill_tops_up_only()
    local bag = { slot(0, "Wood", 30), slot(1) }
    local moves, missing = P.refill(bag, { chest("a", { slot(0, "Wood", 20) }), chest("b", { slot(0, "Wood", 90) }) }, { Wood = 80, Stone = 3 })
    assert(moved(moves) == 50 and missing.Stone == 3 and missing.Wood == nil)
end
function T.refill_when_full_enough_moves_nothing()
    local moves, missing = P.refill({ slot(0, "Wood", 90) }, { chest("a", { slot(0, "Wood", 9) }) }, { Wood = 80 })
    assert(#moves == 0 and next(missing) == nil)
end
function T.refill_reports_no_room()
    local moves, missing = P.refill({ slot(0, "Stone", 1) }, { chest("a", { slot(0, "Wood", 9) }) }, { Wood = 5 })
    assert(#moves == 0 and missing.Wood == 5)
end
function T.keep_file_round_trip()
    local keep, bad = K.parse(K.format({ Wood = { min = 50, max = 50 }, Ammo_Rifle = { min = 20, max = 200 }, Stone = { min = 5 } }))
    assert(#bad == 0 and keep.Wood.min == 50 and keep.Wood.max == 50)
    assert(keep.Ammo_Rifle.min == 20 and keep.Ammo_Rifle.max == 200 and keep.Stone.min == 5 and keep.Stone.max == nil)
end
function T.keep_file_reports_bad_lines()
    local keep, bad = K.parse("Wood = 5 # note\r\n\r\nStone five\nOre = 9-3\nCoal = 99999999999\n")
    assert(keep.Wood.min == 5 and table.concat(bad, "|") == "Stone five|Ore = 9-3|Coal = 99999999999")
end
function T.range_moves_nothing_between_min_and_max()
    local least, most = P.limits({ Wood = { min = 10, max = 30 }, Stone = { min = 5 } })
    local moves = P.deposit({ slot(0, "Wood", 50), slot(1, "Stone", 99) }, { chest("a", { slot(0), slot(1) }) }, most, cats)
    assert(moved(moves) == 20 and moves[1].item == "Wood")
    for _, case in ipairs({ { 20, 0 }, { 4, 6 } }) do
        moves = P.refill({ slot(0, "Wood", case[1]), slot(1, "Stone", 5) }, { chest("a", { slot(0, "Wood", 90) }) }, least)
        assert(moved(moves) == case[2])
    end
end
function T.steps_go_to_round_numbers()
    local function walk(value, up, n) local t = {} for i = 1, n do value = P.step(value, up) t[i] = value end return table.concat(t, " ") end
    assert(walk(8, true, 4) == "9 10 20 30" and walk(85, true, 4) == "90 100 150 200", walk(85, true, 4))
    assert(walk(122, false, 3) == "100 90 80" and walk(12, false, 3) == "10 9 8" and walk(1, false, 2) == "0 0")
end
function T.editor_clicks_keep_min_below_max()
    local row = { min = 100, max = 100 }
    P.edit(row, "minup") assert(row.min == 150 and row.max == 150)
    P.edit(row, "maxup") assert(row.min == 150 and row.max == 200)
    P.edit(row, "maxdown") P.edit(row, "maxdown") assert(row.min == 100 and row.max == 100)
    P.edit(row, "nomax") assert(row.max == nil)
    P.edit(row, "minup") assert(row.min == 150 and row.max == nil)
    P.edit(row, "nomax") assert(row.max == 150)
    P.edit(row, "drop") assert(row.dropped) P.edit(row, "drop") assert(not row.dropped)
    row = { have = 7 }
    P.edit(row, "pick") assert(row.min == 7 and row.max == 7 and not row.dropped)
    P.edit(row, "pick") assert(row.dropped) row.have = 9
    P.edit(row, "pick") assert(row.min == 9 and not row.dropped)
end
function T.tidy_prefers_exact_then_narrow_then_fullest()
    local function s(item, count) return { item = item, count = count or 0, max = 100 } end
    local function chest(key, extra, ...) return { key = key, individual = extra.individual or false, allowed = extra.allowed or {}, off = extra.off or {}, slots = { ... } } end
    local function cats() return { "Ore" } end
    local function plan(...) local moves, stuck = P.tidy({ ... }, cats) local t = {} for i, m in ipairs(moves) do t[i] = m.item .. m.count .. m.chest.key end return table.concat(t, " "), stuck end
    assert(plan(chest("a", {}, s("Iron", 9)), chest("b", { off = { Food = true } }, s()), chest("c", { individual = true, allowed = { Iron = true } }, s())) == "Iron9c")
    assert(plan(chest("a", {}, s("Iron", 9)), chest("b", { off = { Food = true } }, s())) == "Iron9b")
    assert(plan(chest("a", {}, s("Iron", 9), s()), chest("b", {}, s("Iron", 20))) == "Iron9b", "the fuller chest keeps it")
    assert(plan(chest("b", {}, s("Iron", 20))) == "")
    local moves, stuck = plan(chest("a", { off = { Ore = true } }, s("Iron", 90)), chest("b", {}, s("Iron", 60)))
    assert(moves == "Iron40b" and stuck.Iron == 50, moves)
    assert(plan(chest("a", {}, s("Coal", 50), s("Iron", 60)), chest("b", { off = { Food = true } }, s("Iron", 100), s())) == "Coal50b", "a slot made free waits for the next plan")
end
function T.warning_amounts_go_in_round_steps()
    local row, seen = {}, {}
    for i = 1, 4 do P.edit(row, "warnup") seen[i] = row.warn end
    assert(table.concat(seen, " ") == "10 20 50 100")
    row.warn = 130 P.edit(row, "warndown") assert(row.warn == 100)
    row.warn = 130 P.edit(row, "warnup") assert(row.warn == 200)
    row.warn = 99999 P.edit(row, "warnup") assert(row.warn == 99999)
    row.warn = 1 P.edit(row, "warndown") assert(row.warn == nil)
    P.edit(row, "warndown") assert(row.warn == nil)
end
return T
