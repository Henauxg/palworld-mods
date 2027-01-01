-- Runs main.lua against a fake game.lua that really moves items.
local function slot(i, item, count) return { index = i, item = item, count = count or 0, max = 100 } end
local function boot(opts)
    opts = opts or {}
    local w = { said = {}, news = {}, sent = {}, binds = {}, bag = opts.bag, chests = opts.chests, in_base = true, host = true }
    local function copy(slots)
        local out = {}
        for i, s in ipairs(slots) do out[i] = { index = s.index, item = s.item, count = s.count, max = s.max, object = s } end
        return out
    end
    local host, friend = { id = "host" }, { id = "friend" }
    w.friend = friend
    local game = {
        log = function() end, valid = function(o) return o ~= nil end, unwrap = function(v) return v end,
        local_controller = function() return host end, is_host = function() return w.host end,
        say = function(_, t) w.sent[#w.sent + 1] = t end,
        player = function(c) return { controller = c, key = c.id, name = c.id, pawn = {} } end,
        tell = function(p, t) w.said[#w.said + 1] = p.key .. ": " .. t end,
        tell_others = function(_, t) w.news[#w.news + 1] = t end,
        bag = function() return copy(w.bag) end, watch_chests = function() end, resize_chests = function() return {} end,
        chests = function()
            local out = {}
            for i, c in ipairs(w.chests) do out[i] = { key = c.key, name = c.name, base = "base", real = c } end
            return out
        end,
        open = function(c) c.container = c.key c.slots, c.off, c.allowed, c.individual = copy(c.real.slots), c.real.off or {}, c.real.allowed or {}, c.real.individual == true return true end,
        container_of = function(c) return c.key end,
        accept_items = function(_, c, items) w.asked = "items " .. table.concat(items, ",")
            if w.broken then return end
            c.real.individual, c.real.allowed = true, {} for _, i in ipairs(items) do c.real.allowed[i] = true end end,
        accept_categories = function(_, c, names) w.asked = "types " .. table.concat(names, ",")
            c.real.individual, c.real.off = false, { Any = true, Other = true } for _, n in ipairs(names) do c.real.off[n] = nil end end,
        accept_everything = function(_, c) w.asked = "all" c.real.individual, c.real.off = false, {} end,
        locked_for = function(c) return c.real.locked == true end,
        item_name = function(_, item) return item end,
        open_container = function(p) return p.controller == host and w.window or nil end,
        base_of = function() return w.in_base and "base" or nil end, categories_of = function() return { "Any" } end,
        move = function(_, m)
            if w.broken then return true end
            local from, to = m.from.object, m.to.object
            from.count, to.item, to.count = from.count - m.count, m.item, to.count + m.count
            if from.count == 0 then from.item = nil end
            return true
        end,
    }
    local lists = {}
    w.lists = lists
    package.loaded.game = game
    local real = dofile(SCRIPTS .. "/keep.lua")
    package.loaded.keep = { parse_range = real.parse_range, format_range = real.format_range,
        load = function(p) if lists[p] then return real.parse(lists[p]) end return nil, {} end,
        save = function(p, k) lists[p] = real.format(k) return true end }
    function w.list(key)
        for path, text in pairs(lists) do if path:find("keep_" .. key, 1, true) then return (text:gsub("^#.-\n", ""):gsub("\n", ";")) end end
    end
    w.panel = {}
    package.loaded.ui = { start = function(h)
            w.click = function(c, window) h.command(c, window or "chest") w.run() end
            w.row, w.is_requester = h.row, h.is_requester
        end, tick = function() end, clear = function() w.panel = {} end,
        show_rows = function(rows) w.updates = (w.updates or 0) + 1 return w.rows ~= nil end,
        editor_open = function(window) return w.rows ~= nil and w.editor_window == window end,
        close_editor = function() w.rows = nil end,
        open_editor = function(window, rows) w.editor_window, w.rows = window, rows end,
        add = function(_, text, style) w.panel[#w.panel + 1] = style .. "=" .. text end }
    Key = setmetatable({}, { __index = function(_, k) return k end })
    RegisterKeyBind = function(k, f) w.binds[k] = f end
    RegisterHook = function(_, f) w.chat = f end
    LoopInGameThreadWithDelay = function(_, f) w.tick = f end
    dofile(SCRIPTS .. "/main.lua")
    function w.run(n) for _ = 1, n or 30 do w.tick() end end
    function w.press(k) w.binds[k]() w.run() end
    function w.type(c, text) w.chat(c, { ToString = function() return text end }) w.run() end
    function w.last() return w.said[#w.said] or "" end
    return w
end
local T = {}

function T.deposit_needs_a_keep_list_first()
    local w = boot({ bag = { slot(0, "Wood", 50) }, chests = { { key = "a", name = "[S]", slots = { slot(0) } } } })
    w.press("F6")
    assert(w.bag[1].count == 50 and w.last():find("No keep list"))
end
function T.save_then_deposit_then_refill()
    local w = boot({ bag = { slot(0, "Wood", 50), slot(1) }, chests = { { key = "a", name = "mats [s]", slots = { slot(0) } } } })
    w.press("F8")
    w.bag[1].count, w.bag[2].item, w.bag[2].count = 90, "Stone", 0
    w.press("F6")
    assert(w.bag[1].count == 50 and w.chests[1].slots[1].count == 40, w.last())
    assert(w.last():find("40 items stored"), w.last())
    w.bag[1].count = 20
    w.press("F7")
    assert(w.bag[1].count == 50 and w.last():find("30 items taken"), w.last())
end
function T.ignores_untagged_and_locked_chests()
    local w = boot({ bag = { slot(0) }, chests = { { key = "a", name = "loot", slots = { slot(0) } },
        { key = "b", name = "[S]", locked = true, slots = { slot(0) } } } })
    w.press("F8") w.bag[1].item, w.bag[1].count = "Wood", 10
    w.press("F6")
    assert(w.bag[1].count == 10 and w.last():find("No storage chest"), w.last())
end
function T.reports_real_count_when_the_game_refuses()
    local w = boot({ bag = { slot(0) }, chests = { { key = "a", name = "[S]", slots = { slot(0) } } } })
    w.press("F8") w.bag[1].item, w.bag[1].count, w.broken = "Wood", 10, true
    w.press("F6")
    assert(w.last():find("0 items stored"), w.last())
end
function T.friend_uses_chat_with_own_list()
    local w = boot({ bag = { slot(0, "Wood", 10) }, chests = { { key = "a", name = "[S]", slots = { slot(0) } } } })
    w.press("F8")
    w.type(w.friend, "!deposit")
    assert(w.last():find("^friend: friend > Auto%-deposit: No keep list"), w.last())
    w.type(w.friend, "hello !deposit") w.type(w.friend, "!nonsense")
    assert(#w.said == 2)
end
function T.non_host_key_goes_through_chat()
    local w = boot({ bag = {}, chests = {} })
    w.host = false
    w.press("F6")
    assert(w.sent[1] == "!deposit" and #w.said == 0)
end
function T.outside_base()
    local w = boot({ bag = { slot(0) }, chests = {} })
    w.press("F8") w.in_base = false w.press("F6")
    assert(w.last():find("not in your base"))
end
function T.input_chest_sorts_itself()
    local w = boot({ bag = {}, chests = { { key = "in", name = "[IN]", slots = { slot(0, "Wood", 30) } },
        { key = "a", name = "[S]", slots = { slot(0) } } } })
    w.run(130)
    assert(w.chests[1].slots[1].count == 0 and w.chests[2].slots[1].count == 30)
end
function T.check_moves_nothing()
    local w = boot({ bag = { slot(0, "Wood", 30) }, chests = { { key = "a", name = "[S]", slots = { slot(0) } } } })
    w.press("F9")
    assert(w.bag[1].count == 30 and w.last():find("would make 1 moves"), w.last())
end
function T.refill_only_takes_from_storage()
    local w = boot({ bag = { slot(0, "Wood", 50) }, chests = { { key = "a", name = "", slots = { slot(0, "Wood", 99) } },
        { key = "b", name = "[IN]", slots = { slot(0) } }, { key = "c", name = "[S]", slots = { slot(0, "Wood", 10) } } } })
    w.press("F8") w.bag[1].count = 20 w.press("F7")
    assert(w.bag[1].count == 30 and w.chests[1].slots[1].count == 99, w.last())
    assert(w.last():find("Not in storage: Wood x20"), w.last())
end
function T.list_shows_missing_and_extra()
    local w = boot({ bag = { slot(0, "Wood", 50), slot(1) }, chests = {} })
    w.press("F8") w.bag[1].count, w.bag[2].item, w.bag[2].count = 20, "Stone", 7
    w.in_base = false
    w.press("F10")
    local said = table.concat(w.said, "|")
    assert(said:find("%-+ host > Show list %-+\nMissing: Wood 20/50\nExtra: Stone %+7\n%-+$"), said)
end
function T.long_lists_keep_every_item_in_one_message()
    local bag = {}
    for i = 1, 40 do bag[i] = slot(i - 1, "LongItemName" .. i, 1) end
    local w = boot({ bag = bag, chests = {} })
    w.press("F8") w.said = {} w.press("F10")
    assert(#w.said == 1 and w.said[1]:find("Complete: ", 1, true))
    for i = 1, 40 do assert(w.said[1]:find("LongItemName" .. i .. " x1", 1, true), i) end
end
function T.others_hear_who_did_what()
    assert(require("config").announce == false)
    require("config").announce = true
    local w = boot({ bag = { slot(0, "Wood", 5) }, chests = { { key = "s", name = "[S]", slots = { slot(0) } } } })
    w.type(w.friend, "!keep") w.bag[1].count = 9 w.type(w.friend, "!deposit") w.type(w.friend, "!list") w.type(w.friend, "!check")
    assert(table.concat(w.news, "|") == "friend > Update my keep list: added 1 kind of item|friend > Auto-deposit: 4 items stored", table.concat(w.news, "|"))
    require("config").announce = false
    w.type(w.friend, "!deposit")
    assert(#w.news == 2)
end
function T.chat_answer_waits_for_the_typed_message()
    local w = boot({ bag = {}, chests = {} })
    w.chat(w.friend, { ToString = function() return "!list" end })
    w.tick() w.tick()
    assert(#w.said == 0)
    w.tick() w.tick()
    assert(#w.said == 1)
end
local function requester_world()
    return boot({ bag = {}, chests = {
        { key = "far", name = "[R]", slots = { slot(0, "Stone", 5) } },
        { key = "near", name = "ammo [R]", slots = { slot(0, "Wood", 60) } },
        { key = "s", name = "[S]", slots = { slot(0, "Wood", 90) } },
        { key = "other", name = "", slots = { slot(0, "Wood", 90) } } } })
end
function T.requester_is_restocked_from_storage()
    local w = requester_world()
    w.window = "near"
    w.press("F5")
    assert(w.last():find("ammo [R] saved with 1 kind of item", 1, true), w.last())
    w.chests[2].slots[1].count, w.window = 15, nil
    w.run(200)
    assert(w.chests[2].slots[1].count == 60 and w.chests[3].slots[1].count == 45)
    assert(w.chests[4].slots[1].count == 90 and w.chests[1].slots[1].count == 5)
end
function T.request_needs_an_open_requester()
    local w = requester_world()
    w.press("F5")
    assert(w.last():find("Open a chest"), w.last())
    w.window = "s"
    w.press("F5")
    assert(w.last():find("Open a chest") and next(w.lists) == nil, w.last())
end
function T.list_shows_the_open_requester()
    local w = requester_world()
    w.window = "near"
    w.press("F10")
    assert(w.last():find("no request list yet"), w.last())
    w.press("F5") w.chests[2].slots[1].count, w.said = 15, {}
    w.binds.F10() w.tick()
    local said = table.concat(w.said, "|")
    assert(said:find("ammo [R]", 1, true) and said:find("Wood 15/60"), said)
end
function T.list_falls_back_to_keep_list()
    local w = requester_world()
    w.bag = { slot(0, "Wood", 5) }
    w.press("F8") w.window = "s" w.said = {} w.press("F10")
    assert(w.said[1]:find("Show list %-+\nComplete: Wood x5"), w.said[1])
end
function T.friend_names_the_requester()
    local w = requester_world()
    w.window = "far"
    w.type(w.friend, "!request")
    assert(w.last():find("Open a chest"), w.last())
    w.type(w.friend, "!request AMMO")
    assert(w.last():find("^friend: .*ammo %[R%] saved with 1 kind of item"), w.last())
    w.type(w.friend, "!list nothing")
    assert(w.last():find("0 %[R%] chests"), w.last())
    w.type(w.friend, "!list [r]")
    assert(w.last():find("2 %[R%] chests"), w.last())
    local count = #w.said
    w.type(w.friend, "!deposit it up")
    assert(#w.said == count)
end
function T.ignored_gold_stays_and_is_not_listed()
    local config = require("config")
    config.ignore_gold = false
    local w = boot({ bag = { slot(0, "Money", 50), slot(1, "Wood", 5) }, chests = { { key = "s", name = "[S]", slots = { slot(0), slot(1, "Money", 90) } } } })
    w.press("F8")
    config.ignore_gold = true
    w.bag[1].count = 20 w.press("F7")
    assert(w.bag[1].count == 20, "refill took gold")
    w.bag[1].count, w.bag[2].count = 80, 9 w.press("F6")
    assert(w.bag[1].count == 80 and w.bag[2].count == 5 and w.last():find(": 4 items stored"), w.last())
    w.said = {} w.press("F10")
    assert(not table.concat(w.said):find("Money"))
    config.ignore_gold = false
    w.press("F6")
    config.ignore_gold = true
    assert(w.bag[1].count == 70, "the chest had room for 10 gold")
end
function T.input_feeds_storage_then_requester()
    local w = boot({ bag = {}, chests = { { key = "in", name = "[IN]", slots = { slot(0, "Wood", 30) } },
        { key = "r", name = "[R]", slots = { slot(0, "Wood", 10) } },
        { key = "s", name = "[S]", slots = { slot(0) } } } })
    w.window = "r" w.press("F5") w.window = nil w.chests[2].slots[1].count = 0 w.chests[2].slots[1].item = nil
    w.run(300)
    assert(w.chests[1].slots[1].count == 0 and w.chests[2].slots[1].count == 10 and w.chests[3].slots[1].count == 20)
end
function T.automation_rests_when_the_game_refuses()
    local w = boot({ bag = {}, chests = { { key = "in", name = "[IN]", slots = { slot(0, "Wood", 30) } },
        { key = "s", name = "[S]", slots = { slot(0) } } } })
    w.broken = true w.run(130) w.broken = false w.run(300)
    assert(w.chests[1].slots[1].count == 30)
    w.run(500)
    assert(w.chests[1].slots[1].count == 0)
end
function T.automation_skips_locked_storage()
    local w = boot({ bag = {}, chests = { { key = "in", name = "[IN]", slots = { slot(0, "Wood", 30) } },
        { key = "s", name = "[S]", locked = true, slots = { slot(0) } } } })
    w.run(300)
    assert(w.chests[1].slots[1].count == 30)
end
local function extra_world()
    local w = requester_world()
    w.window = "near" w.press("F5") w.window = nil
    local near = w.chests[2]
    near.slots[1].count = 20
    near.slots[2], near.slots[3] = slot(1, "Stone", 7), slot(2, "Wood", 60)
    w.chests[3].slots[2], w.chests[3].slots[3] = slot(1), slot(2)
    return w, near
end
function T.requester_extra_goes_to_storage()
    local w, near = extra_world()
    w.run(80)
    assert(near.slots[2].count == 7, "extra must wait for a second sweep")
    w.run(300)
    assert(near.slots[2].count == 0 and near.slots[1].count + near.slots[3].count == 60)
    assert(w.chests[3].slots[2].item == "Stone" and w.chests[3].slots[2].count == 7)
    assert(w.chests[1].slots[1].count == 5, "a requester without a list is left alone")
end
function T.requester_is_left_alone_while_open()
    local w, near = extra_world()
    w.window = "near"
    w.run(500)
    assert(near.slots[2].count == 7)
    w.window = nil
    w.run(300)
    assert(near.slots[2].count == 0)
end
function T.requester_refills_when_storage_has_no_room_for_extra()
    local w, near = extra_world()
    w.chests[3].slots[2], w.chests[3].slots[3] = nil, nil
    near.slots[3] = nil
    w.run(500)
    assert(near.slots[2].count == 7 and near.slots[1].count == 60)
end
function T.gold_goes_to_the_players_own_chest()
    local w = boot({ bag = { slot(0, "Money", 80), slot(1, "Wood", 5), slot(2) }, chests = {
        { key = "a", name = "[P] hosts", slots = { slot(0) } }, { key = "b", name = "[P] friend", slots = { slot(0) } },
        { key = "c", name = "[p]Host gold", slots = { slot(0, "Money", 40), slot(1) } }, { key = "d", name = "[S]", slots = { slot(0) } } } })
    w.click("storegold")
    assert(w.last():find("80 gold stored"), w.last())
    assert(w.chests[3].slots[1].count + w.chests[3].slots[2].count == 120 and w.bag[2].count == 5)
    for _, i in ipairs({ 1, 2, 4 }) do assert(w.chests[i].slots[1].count == 0) end
    w.click("storegold")
    assert(w.last():find("You carry no gold"), w.last())
    w.click("takegold")
    assert(w.last():find("120 gold taken") and w.bag[1].count + w.bag[3].count == 120, w.last())
    w.type(w.friend, "!takegold")
    assert(w.last():find("holds no gold"), w.last())
    w.press("F9")
    assert(w.last():find("3 personal"), w.last())
end
function T.gold_needs_a_personal_chest_and_reports_what_does_not_fit()
    local w = boot({ bag = { slot(0, "Money", 80) }, chests = { { key = "a", name = "[S]", slots = { slot(0) } } } })
    w.click("storegold")
    assert(w.last():find("Name a chest '[P] host'", 1, true) and w.bag[1].count == 80, w.last())
    w.chests[1].name, w.chests[1].slots[1] = "[P] host", slot(0, "Money", 70)
    w.click("storegold")
    assert(w.last():find("30 gold stored, no room for 50"), w.last())
end
function T.button_lists_stay_short_in_chat()
    local w = boot({ bag = { slot(0, "Wood", 50) }, chests = {} })
    w.press("F8")
    assert(w.last() == "host: host > Update my keep list: added 1 kind of item", w.last())
    w.bag[1].count = 20 w.click("mine")
    assert(w.last() == "host: host > Show my keep list: 1 missing", w.last())
    assert(table.concat(w.panel, "|") == "title=1 missing|missing=Missing (1)|text=Wood 20/50", table.concat(w.panel, "|"))
end
function T.update_adds_new_items_and_leaves_ranges_alone()
    local w = boot({ bag = { slot(0, "Wood", 50), slot(1) }, chests = {} })
    w.press("F8") w.type({ id = "host" }, "!KEEP wood 20 80")
    assert(w.list("host") == "Wood = 20-80;" and w.last():find("Wood 20%-80$"), w.last())
    w.bag[1].count, w.bag[2].item, w.bag[2].count = 30, "Stone", 7
    w.press("F8")
    assert(w.list("host") == "Stone = 7;Wood = 20-80;", w.list("host"))
    w.press("F10")
    assert(w.last():find("Complete: Stone x7, Wood x30 %(20%-80%)"), w.last())
end
function T.keep_command_edits_items_by_name()
    local w = boot({ bag = { slot(0, "Arrow", 5), slot(1, "Fire Arrow", 5), slot(2, "PalSphere", 5) }, chests = {} })
    w.type(w.friend, "!keep arrow 100 300, sphere 50+")
    assert(w.list("friend") == "Arrow = 100-300;PalSphere = 50+;", w.list("friend"))
    w.type(w.friend, "!keep arr 5")
    assert(w.last():find("'arr' can be Arrow, Fire Arrow"), w.last())
    w.type(w.friend, "!keep wood 5")
    assert(w.last():find("don't carry or keep 'wood'"), w.last())
    for _, bad in ipairs({ "arrow", "arrow 9 3", "arrow 1 2 3" }) do
        w.type(w.friend, "!keep " .. bad)
        assert(w.last():find("Type !keep arrow 100 300"), w.last())
    end
end
function T.keep_list_saves_after_the_last_click()
    local w = boot({ bag = { slot(0, "Wood", 50), slot(1, "Stone", 5), slot(2, "Money", 9) }, chests = {} })
    w.click("edit")
    assert(#w.rows == 0, "an empty list still opens, with its button to fill it")
    w.click("keep")
    assert(#w.rows == 2 and w.rows[1].name == "Stone" and w.rows[2].min == 50 and w.rows[2].have == 50, "gold is not listed")
    w.row("maxup", 2) w.row("drop", 1)
    assert(w.list("host") == "Stone = 5;Wood = 50;")
    w.run()
    assert(w.list("host") == "Wood = 50-60;" and w.panel[1] == "good=Keep list saved", w.list("host"))
    w.row("mindown", 2) w.press("F10")
    assert(w.list("host") == "Wood = 40-60;", "a command saves the edits first")
    w.click("edit", "inventory")
    assert(w.rows and w.editor_window == "inventory", "another window opens its own")
    w.click("edit", "inventory")
    assert(not w.rows)
end
function T.keep_list_puts_problems_first_and_counts_live()
    local w = boot({ bag = { slot(0, "A", 5), slot(1, "B", 5), slot(2, "C", 5) }, chests = {} })
    w.press("F8") w.bag[2].count, w.bag[3].count = 9, 1
    w.click("edit")
    assert(w.rows[1].name == "C" and w.rows[2].name == "B" and w.rows[3].name == "A")
    w.run(50)
    assert(w.updates == nil, "nothing to draw while the counts stay the same")
    w.bag[3].count = 5 w.run()
    assert(w.updates == 1 and w.rows[1].name == "C" and w.rows[1].have == 5)
    w.rows = nil w.bag[3].count = 6 w.run() w.bag[3].count = 7 w.run()
    assert(w.updates == 2, "counting stops after the window closed")
end
function T.requester_buttons_follow_the_open_chest()
    local w = requester_world()
    assert(w.is_requester("near") == true and w.is_requester("s") == false)
    assert(w.is_requester("other") == false and w.is_requester("nowhere") == false)
    w.host = false
    assert(w.is_requester("near") == true and w.is_requester("other") == nil and w.is_requester("nowhere") == nil)
end
function T.an_unreadable_list_fails_once()
    local w = boot({ bag = { slot(0, "Wood", 50) }, chests = {} })
    w.press("F8") w.click("edit") w.row("minup", 1)
    for path in pairs(w.lists) do w.lists[path] = "Wood fifty" end
    w.run()
    w.press("F10")
    assert(w.last():find("can't read: Wood fifty"), w.last())
end
function T.other_pc_edits_its_list_and_tells_the_host()
    local bag = {}
    for i = 1, 12 do bag[i] = slot(i - 1, "LongItemName" .. i, i) end
    local w = boot({ bag = bag, chests = {} })
    w.host = false
    w.click("keep") w.run(60)
    assert(#w.sent > 1 and #w.said == 0)
    for _, text in ipairs(w.sent) do assert(#text <= 100, text) end
    local whole = w.list("host")
    w.click("edit") w.row("nomax", 1) w.row("drop", 2) w.run()
    local last = w.sent[#w.sent]
    assert(last == "!keep #LongItemName1 1+, #LongItemName10 off", last)
    w.host, w.bag = true, {}
    for _, text in ipairs(w.sent) do w.type(w.friend, text) end
    assert(w.list("friend") == nil, "ids the game does not know are refused")
    w.bag = bag
    for _, text in ipairs(w.sent) do w.type(w.friend, text) end
    assert(w.list("friend") == w.list("host") and w.list("host") ~= whole, w.list("friend"))
end
function T.help_lists_keys_without_chat_noise()
    local w = boot({ bag = {}, chests = {} })
    w.click("help")
    assert(#w.said == 0 and table.concat(w.panel, "|"):find("F6 Auto-deposit\nF7 Auto-refill", 1, true))
    w.type(w.friend, "!help")
    assert(w.last():find("Keys: F6 Auto-deposit", 1, true) and w.last():find("!takegold", 1, true), w.last())
    w.host = false w.panel = {} w.click("help")
    assert(#w.panel > 0 and #w.sent == 0)
end
function T.every_command_has_a_label()
    local w, labels = requester_world(), require("labels")
    for _, command in ipairs({ "deposit", "refill", "keep", "list", "mine", "chest", "request", "check", "storegold", "takegold", "help", "onlyitems", "onlytypes", "acceptall" }) do
        w.said = {} w.type(w.friend, "!" .. command)
        assert(w.last():find("friend > " .. labels[command], 1, true), command)
    end
end
function T.button_answers_in_its_window()
    local w = requester_world()
    w.window = "near"
    w.click("request")
    assert(table.concat(w.panel, "|") == "good=ammo [R] saved with 1 kind of item|ok=Requesting (1)|text=Wood x60", w.panel[1])
    w.press("F10")
    assert(#w.panel == 3, "keys must not write to the panel")
end
function T.personal_and_chest_lists_stay_apart()
    local w = requester_world()
    w.bag = { slot(0, "Stone", 5) }
    w.press("F8") w.window = "near" w.press("F5")
    w.click("mine")
    assert(w.last():find("Show my keep list: 1 complete$"), w.last())
    w.click("chest")
    assert(w.last():find("ammo [R]", 1, true), w.last())
    w.window = "s" w.click("chest")
    assert(w.last():find("type !chest and part"), w.last())
    w.host, w.window = false, "near"
    w.click("mine") w.window = "AB12" w.click("chest")
    assert(w.sent[1] == "!mine" and w.sent[2] == "!chest #AB12", w.sent[2])
end
function T.other_pc_sends_its_open_chest()
    local w = requester_world()
    w.chests[2].key = "AB12"
    w.host, w.window = false, "AB12"
    w.click("request") w.click("deposit")
    assert(w.sent[1] == "!request #AB12" and w.sent[2] == "!deposit", w.sent[1])
    assert(w.panel[1]:find("Sent to the host"))
    w.host, w.window = true, nil
    w.type(w.friend, w.sent[1])
    assert(w.last():find("^friend: .*ammo %[R%] saved with 1 kind of item"), w.last())
end
function T.other_pc_list_falls_back_to_its_keep_list()
    local w = requester_world()
    w.bag = { slot(0, "Wood", 5) }
    w.type(w.friend, "!keep")
    w.said = {}
    w.type(w.friend, "!list #FFFF")
    assert(w.said[1]:find("^friend: .*Show list %-+\nComplete: Wood x5"), w.said[1])
end
function T.filter_follows_what_is_inside()
    local w = boot({ bag = { slot(0, "Ore", 5) }, chests = { { key = "AB", name = "mats [S]", slots = { slot(0, "Wood", 5), slot(1, "Stone", 5), slot(2) } } } })
    w.press("F8") w.bag[1].count = 9
    w.window = "AB" w.click("onlyitems")
    assert(w.asked == "items Stone,Wood" and w.last():find("accepts only 2 kinds of items$"), w.last())
    w.press("F6")
    assert(w.last():find("No chest for: Ore x4"), w.last())
    w.click("onlytypes")
    assert(w.asked == "types Any" and w.last():find("accepts only Any$"), w.last())
    w.press("F6")
    assert(w.last():find("4 items stored$"), w.last())
    w.click("acceptall")
    assert(w.asked == "all" and w.last():find("accepts everything$"), w.last())
end
function T.filter_reports_problems()
    local w = boot({ bag = {}, chests = { { key = "AB", name = "", slots = { slot(0) } }, { key = "CD", name = "ore", slots = { slot(0, "Ore", 5) } } } })
    w.click("onlyitems") assert(w.last():find("Open a chest first, or type !onlyitems"), w.last())
    w.window = "AB" w.click("onlyitems") assert(w.last():find("empty"), w.last())
    w.click("onlytypes") assert(w.last():find("empty") and not w.asked, w.last())
    w.window, w.broken = "CD", true w.click("onlyitems")
    assert(w.last():find("did not change the filter"), w.last())
    w.broken, w.host, w.sent = false, false, {}
    w.click("onlyitems") assert(w.sent[1] == "!onlyitems #CD", w.sent[1])
    w.host = true w.type(w.friend, w.sent[1])
    assert(w.last():find("^friend: .*accepts only 1 kind of item$"), w.last())
    w.type(w.friend, "!acceptall ore")
    assert(w.last():find("accepts everything$"), w.last())
end
return T
