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
        log = function(t) w.log = t if t:find("^%w+ > ") then w.latest = t end end, timed = function(_, _, run, ...) return pcall(run, ...) end, valid = function(o) return o ~= nil end, unwrap = function(v) return v end,
        local_controller = function() return host end, is_host = function() return w.host end,
        say = function(_, t) w.sent[#w.sent + 1] = t end,
        player = function(c) return { controller = c, key = c.id, name = c.id, pawn = {} } end,
        tell = function(p, t) w.said[#w.said + 1] = p.key .. ": " .. t w.latest = w.said[#w.said] end,
        tell_others = function(_, t) w.news[#w.news + 1] = t end,
        bag = function() return copy(w.bag) end, watch_chests = function() end, resize_chests = function() return {} end,
        chests = function()
            local out = {}
            for i, c in ipairs(w.chests) do out[i] = { key = c.key, name = c.name, base = c.base or "base", real = c } end
            return out
        end,
        open = function(c) c.container = c.key c.slots, c.off, c.allowed, c.individual = copy(c.real.slots), c.real.off or {}, c.real.allowed or {}, c.real.individual == true return true end,
        machines = function()
            local out = {}
            for i, m in ipairs(w.machines or {}) do out[i] = { key = m.key, base = m.base or "base", class = "Furnace", real = m } end
            return out
        end,
        open_machine = function(m) m.slots = copy(m.real.slots) return #m.slots > 0 end,
        feed_boxes = function()
            local out = {}
            for i, c in ipairs(w.boxes or {}) do out[i] = { key = c.key, name = "", feed = true, base = c.base or "base", real = c } end
            return out
        end,
        own_bases = function()
            local out = {}
            for i, b in ipairs(w.bases or { { id = "base", name = "" } }) do out[i] = { id = b.id, name = b.name } end
            return out
        end,
        controllers = function() return w.online or { host } end,
        container_of = function(c) return c.key end,
        accept_items = function(_, c, items) w.asked = "items " .. table.concat(items, ",")
            if w.broken then return end
            c.real.individual, c.real.allowed = true, {} for _, i in ipairs(items) do c.real.allowed[i] = true end end,
        accept_categories = function(_, c, names) w.asked = "types " .. table.concat(names, ",")
            c.real.individual, c.real.off = false, { Any = true, Other = true } for _, n in ipairs(names) do c.real.off[n] = nil end end,
        accept_everything = function(_, c) w.asked = "all" c.real.individual, c.real.off = false, {} end,
        rename = function(_, c, name) if not w.broken then c.real.name = name end end, name_of = function(_, c) return c.real.name end,
        longest_name = function() return 24 end,
        watch_link = function(on_host, on_player) w.on_host, w.on_player = on_host, on_player end,
        can_send = function() return not w.joining end,
        send_to_host = function(c, t) w.asks = (w.asks or 0) + 1 if w.to_host then w.to_host(c, t) end end,
        send_to_player = function(c, t) if w.to_player then w.to_player(c, t) end end,
        locked_for = function(c) return c.real.locked == true end,
        item_name = function(_, item) return item end,
        open_container = function(p) return p.controller == host and w.window or nil end,
        base_of = function() return w.in_base and (w.base or "base") or nil end, categories_of = function(_, item) return { w.types and w.types[item] or "Any" } end,
        move = function(_, m)
            if w.broken then return true end
            local from, to = m.from.object, m.to.object
            if from.fixed then return true end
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
        read = function(p) return lists[p] end, write = function(p, t) lists[p] = t return true end,
        load = function(p) if lists[p] then return real.parse(lists[p]) end return nil, {} end,
        save = function(p, k) lists[p] = real.format(k) return true end }
    function w.list(key)
        for path, text in pairs(lists) do if path:find("keep_" .. key .. ".txt", 1, true) then return (text:gsub("^#.-\n", ""):gsub("\n", ";")) end end
    end
    w.me = host
    function w.list_file(name)
        for path, text in pairs(lists) do if path:find(name .. ".txt", 1, true) then return (text:gsub("^#.-\n", ""):gsub("\n", ";")) end end
    end
    w.panel = {}
    package.loaded.ui = { start = function(h)
            w.click = function(c, window, arg) h.command(c, window or "chest", arg or 0) w.run() end
            w.row = h.row
        end, tick = function() end, clear = function() w.panel = {} end,
        visible_window = function() return w.visible end,
        show_rows = function(rows) w.updates = (w.updates or 0) + 1 return w.rows ~= nil end,
        panel_open = function(window) return w.rows ~= nil and w.editor_window == window end,
        panel_container = function() return w.window end,
        close_panel = function() w.rows, w.content = nil, nil end,
        open_panel = function(window, content) w.editor_window, w.content, w.rows = window, content, content.rows or {} end,
        add = function(_, text, style) w.panel[#w.panel + 1] = style .. "=" .. text end }
    Key = setmetatable({}, { __index = function(_, k) return k end })
    RegisterKeyBind = function(k, f) w.binds[k] = f end
    RegisterHook = function(_, f) w.chat = f end
    local loops = {}
    LoopInGameThreadWithDelay = function(_, f) loops[#loops + 1] = f end
    function w.tick() for _, f in ipairs(loops) do f() end end
    dofile(SCRIPTS .. "/main.lua")
    function w.run(n) for _ = 1, n or 30 do w.tick() end end
    function w.press(k) w.binds[k]() w.run() end
    function w.type(c, text) w.chat(c, { ToString = function() return text end }) w.run() end
    -- The last answer, in chat or in a window.
    function w.last() return w.latest or "" end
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
function T.machines_are_emptied_into_their_own_base()
    local w = boot({ bag = {}, chests = { { key = "a", name = "[S]", slots = { slot(0) } }, { key = "b", name = "[S]", base = "far", slots = { slot(0) } },
        { key = "c", name = "", slots = { slot(0) } } } })
    w.machines = { { key = "m1", slots = { slot(2, "Ingot", 30) } }, { key = "m2", slots = { slot(0, "Ingot", 5) } },
        { key = "m3", base = "far", slots = { slot(0, "Stone", 7) } }, { key = "m4", base = "empty", slots = { slot(0, "Stone", 9) } } }
    w.run(130)
    assert(w.chests[1].slots[1].count == 35 and w.chests[2].slots[1].item == "Stone" and w.chests[2].slots[1].count == 7)
    assert(w.machines[1].slots[1].count == 0 and w.machines[4].slots[1].count == 9 and w.chests[3].slots[1].count == 0 and #w.said == 0)
    w.chests[1].slots[1].count, w.chests[1].slots[1].item = 0, nil
    w.machines = { { key = "m5", slots = { { index = 0, item = "Ingot", count = 4, max = 100, fixed = true } } } }
    w.run(200) assert(not w.log:find("keeps"), "one refusal is not enough")
    w.run(130) assert(w.log:find("keeps its Ingot (4 before, 4 after)", 1, true), w.log)
    w.broken = true w.machines[1].slots[1].fixed = nil
    w.log = "" w.run(300) assert(not w.log:find("keeps"), "rests after a refusal: " .. w.log)
end
function T.a_key_answers_in_the_open_window()
    local w = boot({ bag = { slot(0, "Wood", 50) }, chests = {} })
    w.visible = "inventory" w.press("F8") assert(#w.said == 0 and w.panel[1]:find("added 1 kind"))
    w.visible = nil w.press("F8") assert(#w.said == 1)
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
function T.buttons_answer_in_the_window_only()
    local w = boot({ bag = { slot(0, "Wood", 50) }, chests = {} })
    w.press("F8")
    assert(w.last() == "host: host > Update my keep list: added 1 kind of item", w.last())
    local said = #w.said
    w.bag[1].count = 20 w.click("mine")
    assert(#w.said == said, "the window is enough")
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
    assert(w.list("host") == "Wood = 50-60;" and w.panel[1] == "good=Saved", w.list("host"))
    w.row("mindown", 2) w.press("F10")
    assert(w.list("host") == "Wood = 40-60;", "a command saves the edits first")
    w.click("edit", "inventory")
    assert(w.rows and w.editor_window == "inventory", "another window opens its own")
    w.click("edit", "inventory")
    assert(not w.rows)
end
local function two_pcs(pc_version)
    local function world()
        return { bag = { slot(0, "Wood", 50), slot(1) }, chests = {
            { key = "R1", name = "ammo [R]", slots = { slot(0, "Wood", 60) } }, { key = "S1", name = "[S]", slots = { slot(0, "Wood", 90), slot(1) } } } }
    end
    local host = boot(world())
    package.loaded.version = pc_version
    local pc = boot(world())
    package.loaded.version = nil
    pc.host = false
    pc.to_host = function(_, text) host.on_host(host.friend, text) end
    host.to_player = function(c, text) assert(c == host.friend) pc.on_player(pc.me, text) end
    for _, c in ipairs(pc.chests) do c.name = "" end
    pc.run(60) host.run(2) pc.run(2)
    function pc.ask(...) pc.click(...) host.run() pc.run(2) end
    return host, pc
end
function T.items_are_added_one_by_one()
    local w = boot({ bag = { slot(0, "Wood", 50), slot(1, "Stone", 5), slot(2, "Arrow", 9), slot(3, "Money", 3) }, chests = {} })
    w.type(w.me, "!keep wood 20 80") w.click("edit") w.click("pick")
    assert(w.content.title == "Add items: Default" and #w.rows == 2 and w.rows[1].name == "Arrow" and w.rows[2].name == "Stone")
    w.row("pick", 2) w.row("pick", 1) w.row("pick", 1) w.run()
    assert(w.list("host") == "Stone = 5;Wood = 20-80;", w.list("host"))
    w.click("pick", "inventory") assert(#w.rows == 1)
    w.bag[3].count, w.bag[3].item = 0, nil w.run() w.row("pick", 1) w.run()
    assert(w.list("host") == "Stone = 5;Wood = 20-80;", "nothing left to add")
    w.bag[3].count, w.bag[3].item = 4, "Arrow" w.run() w.row("pick", 1) w.click("edit", "inventory")
    assert(w.content.title == "Keep list: Default" and #w.rows == 3 and w.rows[1].min == 4, "saved before the list opens")
    w.row("drop", 1) w.click("pick", "inventory") w.click("keep", "inventory")
    assert(w.content.title == "Add items: Default" and #w.rows == 0 and w.list("host") == "Arrow = 4;Stone = 5;Wood = 20-80;", w.list("host"))
end
function T.items_are_added_one_by_one_from_another_pc()
    local host, pc = two_pcs()
    pc.ask("edit") pc.ask("pick") assert(#pc.rows == 1 and pc.content.title == "Add items: Default")
    pc.row("pick", 1) pc.ask("edit") assert(host.list("friend") == "Wood = 50;" and #pc.rows == 1 and #pc.sent == 0, host.list("friend"))
    local w = boot({ bag = { slot(0, "Wood", 50) }, chests = {} })
    w.host = false w.click("edit") w.click("pick") w.row("pick", 1) w.run()
    assert(w.list("host") == "Wood = 50;" and w.sent[#w.sent] == "!keep #Wood 50", w.sent[#w.sent])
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
-- Two PCs: the first world is the host, the second the friend's PC that joined it.
function T.linked_pc_shows_the_hosts_panels()
    local host, pc = two_pcs()
    pc.ask("stock", "inventory")
    assert(pc.content.title == "Base stock: Base 1" and #pc.rows == 1 and pc.rows[1].have == 90 and not host.rows and #pc.sent == 0)
    pc.row("warnup", 1) pc.run() host.run(2) pc.run(2)
    assert(pc.panel[#pc.panel] == "good=Saved" and host.list_file("stock_base") == "Wood = 10;", pc.panel[#pc.panel])
    pc.ask("stock", "inventory") assert(pc.rows == nil, "the same button closes it")
    pc.window = "R1" pc.ask("setup")
    assert(pc.content.lines[2].buttons[1].text == "[S] Wood" and #pc.rows == 0)
    pc.ask("add") assert(pc.rows[1].have == 60 and pc.rows[1].min == 60, "the open panel follows")
    pc.row("maxup", 1) pc.run() host.run(2)
    assert(host.list_file("request_R1") == "Wood = 60-70;")
    pc.ask("storage") assert(host.chests[1].name == "[S] Wood" and pc.panel[#pc.panel]:find("now '[S] Wood'", 1, true))
    assert(#host.said == 0 and host.last():find("^friend > Name it"), "not in chat")
    pc.window = nil pc.run() assert(pc.rows == nil, "closing the chest closes the panel")
    host.type(host.friend, "!stock") pc.run(2) assert(pc.rows == nil)
end
function T.linked_pc_uses_the_hosts_keep_lists()
    local host, pc = two_pcs()
    pc.ask("edit") pc.ask("keep")
    assert(#pc.rows == 1 and host.list("friend") == "Wood = 50;" and next(pc.lists) == nil and #pc.sent == 0)
    pc.row("minup", 1) pc.ask("use", "chest", 3)
    assert(host.list("friend") == "Wood = 60;" and pc.content.title == "Keep list: Boss fight" and #pc.rows == 0, "edits are saved before the switch")
    pc.ask("deposit") assert(pc.panel[#pc.panel]:find("Boss fight list is empty"), pc.panel[#pc.panel])
    pc.press("F8") host.run() assert(host.last():find("added 1 kind of item"), host.last())
    pc.click("help") assert(#pc.panel > 2)
end
function T.without_an_answer_chat_is_used()
    local w = boot({ bag = {}, chests = {} })
    w.host, w.joining = false, true w.run(2000) assert(not w.asks, "waits until the connection is ready")
    w.joining = false w.run(2000) assert(w.asks == 10)
    w.click("stock") assert(w.sent[1] == "!stock" and w.asks == 10)
    assert(w.panel[1]:find("The host's Stash doesn't answer"), w.panel[1])
end
function T.different_versions_are_reported_to_both_players()
    local version = require("version")
    local host, pc = two_pcs("0.9.0")
    pc.run(2000) host.run() pc.run(2)
    assert(#host.said == 2, "once each")
    assert(host.said[1]:find("^friend: You have Stash 0.9.0 and the host has " .. version), host.said[1])
    assert(host.said[2]:find("^host: friend has Stash 0.9.0 and you have " .. version), host.said[2])
    pc.click("stock") assert(pc.sent[1] == "!stock" and pc.panel[1]:find("The host has Stash " .. version .. " and you have 0.9.0", 1, true), pc.panel[1])
    host.on_host(host.friend, require("wire").encode({ type = "hello" })) host.run()
    assert(host.said[3]:find("You have Stash an older version"), host.said[3])
end
function T.players_from_before_the_new_mods_are_told_to_run_the_installer()
    local host = boot({ bag = {}, chests = {} })
    for version, told in pairs({ ["1.3.0"] = true, ["1.4.0"] = false, ["2.0.0"] = false }) do
        package.loaded.version = "9.0.0" host = boot({ bag = {}, chests = {} }) package.loaded.version = nil
        host.on_host(host.friend, require("wire").encode({ type = "hello", version = version })) host.run()
        assert((host.said[1]:find("install.cmd", 1, true) ~= nil) == told, host.said[1])
    end
end
function T.host_checks_the_link_with_itself()
    local w = boot({ bag = {}, chests = {} })
    w.to_host, w.to_player = function(c, t) w.on_host(c, t) end, function(c, t) w.on_player(c, t) end
    w.run(200) assert(w.asks == 1 and w.log == "the host's mod answers without chat", w.log)
    w.click("stock") assert(w.asks == 1 and w.content)
end
function T.host_ignores_bad_messages()
    local wire = require("wire")
    local host = two_pcs()
    local function get(message) host.on_host(host.friend, wire.encode(message)) host.run() end
    host.on_host(host.friend, "garbage") host.run()
    get({}) get({ type = "run" }) get({ type = "run", command = "nope" }) get({ type = "save", kind = "stock", rows = {} })
    assert(#host.said == 0)
    get({ type = "run", command = "stock", window = "chest" })
    get({ type = "save", kind = "stock", rows = { { item = "../x", warn = 5 }, { item = "Wood", warn = -5 }, { item = "Ore", warn = 7 }, 3 } })
    assert(host.list_file("stock_base") == "Ore = 7;", host.list_file("stock_base"))
end
-- Every button in the open panel, as "command" or "command:text".
local function panel_buttons(w)
    local found = {}
    for _, line in ipairs(w.content.lines) do
        for _, b in ipairs(line.buttons or {}) do found[#found + 1] = b.command .. (b.text and ":" .. b.text or "") end
    end
    return table.concat(found, "|")
end
function T.chest_setup_follows_the_open_chest()
    local w = requester_world()
    w.window = "s" w.click("setup")
    local filters = "|onlyitems|onlytypes|acceptall"
    assert(panel_buttons(w) == "storage:[S] Wood|input:[IN] Wood|requester:[R] Wood" .. filters, panel_buttons(w))
    assert(#w.rows == 0 and w.content.rows == nil)
    w.window = "near" w.run()
    assert(w.rows == nil, "the panel closes when another chest is open")
    w.click("setup")
    assert(panel_buttons(w):find("|add:Add what it holds|request:Replace with what it holds", 1, true))
    w.click("setup") assert(w.rows == nil)
    w.window = nil w.click("setup") assert(w.rows == nil and w.panel[1]:find("which chest is open"), w.panel[1])
    w.host, w.window = false, "near" w.click("setup")
    assert(panel_buttons(w) == "storage|input|requester" .. filters .. "|add:Add what it holds|request:Replace with what it holds|chest", panel_buttons(w))
    w.click("setup") w.window = "s" w.click("setup")
    assert(panel_buttons(w) == "storage|input|requester" .. filters)
    w.click("setup") w.window = "other" w.click("setup")
    assert(panel_buttons(w):find("|chest$"), "a chest without a known name may be an [R] chest")
    w.window = "AB" w.click("storage")
    assert(w.sent[1] == "!storage #AB", w.sent[1])
end
function T.chest_gets_a_name_from_its_content()
    local w = requester_world()
    w.window = "near" w.click("setup") w.click("storage")
    assert(w.chests[2].name == "[S] Wood" and w.last():find("the chest is now '[S] Wood'", 1, true), w.last())
    assert(not panel_buttons(w):find("add:"), "the open panel follows the new name")
    w.chests[2].slots = {}
    w.click("input") assert(w.chests[2].name == "[IN] Wood", "an empty chest keeps its own text")
    w.type(w.friend, "!requester wood") assert(w.chests[2].name == "[R] Wood", w.last())
    w.chests[4].slots = {} w.window = "other" w.click("requester") assert(w.chests[4].name == "[R]")
    w.broken = true w.click("storage")
    assert(w.last():find("did not change the name") and w.chests[4].name == "[R]", w.last())
end
function T.request_list_has_a_min_and_max()
    local w = requester_world()
    w.window = "near" w.click("setup")
    assert(#w.rows == 0) w.click("add")
    assert(#w.rows == 1 and w.rows[1].have == 60 and w.rows[1].min == 60, w.last())
    w.row("maxup", 1) for _ = 1, 4 do w.row("mindown", 1) end w.run()
    w.press("F10") assert(w.last():find("Complete: Wood x60 %(20%-70%)"), w.last())
    w.click("add") assert(w.last():find("holds nothing new") and w.rows[1].min == 20, w.last())
    local slot1 = w.chests[2].slots[1]
    slot1.count = 30 w.run() assert(w.rows[1].have == 30)
    w.window = nil w.run(300) assert(slot1.count == 30, "nothing moves between Min and Max")
    slot1.count = 5 w.run(300) assert(slot1.count == 20, "filled up to Min")
    w.chests[2].slots[2] = slot(1, "Wood", 90) w.chests[3].slots[2] = slot(1) w.run(300)
    assert(slot1.count + w.chests[2].slots[2].count == 70, "emptied down to Max")
end
function T.restock_deposits_then_refills()
    local w = boot({ bag = { slot(0, "Wood", 50), slot(1, "Arrow", 20), slot(2) }, chests = { { key = "a", name = "[S]", slots = { slot(0, "Arrow", 90), slot(1) } } } })
    w.press("F4") assert(w.last():find("No keep list"), w.last())
    w.press("F8") w.bag[1].count, w.bag[2].count, w.bag[3].item, w.bag[3].count = 70, 5, "Ore", 3
    w.press("F4")
    assert(w.bag[1].count == 50 and w.bag[2].count == 20 and w.bag[3].count == 3)
    assert(w.last():find("20 items stored, 15 taken. No chest for: Ore x3", 1, true), w.last())
end
function T.each_keep_list_is_separate()
    local w = boot({ bag = { slot(0, "Wood", 50) }, chests = { { key = "a", name = "[S]", slots = { slot(0) } } } })
    w.press("F8") w.click("edit")
    assert(w.content.title == "Keep list: Default" and #w.rows == 1)
    assert(panel_buttons(w) == "use:Default|use:Exploring|use:Boss fight|use:Building|auto:Restock when I get home: off" and w.content.lines[1].buttons[1].active)
    w.row("minup", 1) w.click("use", "chest", 3)
    assert(w.content.title == "Keep list: Boss fight" and #w.rows == 0 and w.list("host") == "Wood = 60;", "edits go to the list they were made in")
    assert(w.last():find("Boss fight, which is still empty"), w.last())
    w.press("F6") assert(w.bag[1].count == 50 and w.last():find("Your Boss fight list is empty"), w.last())
    w.bag[1].count = 10 w.click("keep")
    assert(w.list("host_bossfight") == "Wood = 10;" and w.list("host") == "Wood = 60;")
    w.type({ id = "host" }, "!use def") assert(w.content.title == "Keep list: Default" and w.last():find("Default, 1 kind of item"), w.last())
    w.type(w.friend, "!use") assert(w.last():find("You use Default. Type !use and one of: Default, Exploring"), w.last())
    w.type(w.friend, "!use nope") assert(w.last():find("one of"))
    w.type(w.friend, "!use Boss Fight") w.type(w.friend, "!keep") assert(w.list("friend_bossfight") == "Wood = 10;")
end
function T.other_pc_switches_lists_on_both_sides()
    local w = boot({ bag = { slot(0, "Arrow", 5) }, chests = {} })
    w.host = false
    w.click("edit") w.click("use", "chest", 2) w.click("keep") w.row("maxup", 1) w.run(60)
    assert(table.concat(w.sent, "|") == "!use exploring|!keep @exploring #Arrow 5|!keep @exploring #Arrow 5-6", table.concat(w.sent, "|"))
    w.host = true
    w.type(w.friend, "!use building") w.type(w.friend, "!keep @exploring Arrow 5-6")
    assert(w.list("friend_exploring") == "Arrow = 5-6;" and not w.list("friend_building"), w.last())
end
local function stock_world()
    return boot({ bag = { slot(0, "Ore", 9) }, chests = {
        { key = "a", name = "[S] mats", slots = { slot(0, "Wood", 50), slot(1, "Stone", 7) } },
        { key = "b", name = "[S]", slots = { slot(0, "Wood", 30) } },
        { key = "c", name = "", slots = { slot(0, "Wood", 5), slot(1, "Hardwood", 2) } } } })
end
function T.stock_panel_shows_totals_and_places()
    local w = stock_world()
    w.click("stock", "inventory")
    local function read() local t = {} for i, r in ipairs(w.rows) do t[i] = r.name .. " " .. r.have .. " " .. r.where .. " " .. tostring(r.warn) end return table.concat(t, "|") end
    assert(read() == "Stone 7 mats nil|Wood 80 mats, [S] nil", read())
    w.row("warnup", 1) w.run()
    assert(w.panel[1] == "good=Saved")
    w.click("stock", "inventory") assert(w.rows == nil) w.click("stock", "inventory")
    assert(read() == "Stone 7 mats 10|Wood 80 mats, [S] nil", read())
    w.type(w.friend, "!warn hard 5") assert(w.last():find("No %[S%] chest here holds 'hard'"), w.last())
    w.type(w.friend, "!warn wood 200") assert(w.last():find("Wood warns below 200"), w.last())
    w.type(w.friend, "!warn stone off") assert(w.last():find("doesn't warn any more"), w.last())
    w.type(w.friend, "!warn stone") assert(w.last():find("Type !warn wood 200"), w.last())
    w.type(w.friend, "!stock")
    assert(w.last():find("Low: Wood 80/200\nIn storage: Stone x7, Wood x80\n", 1, true), w.last())
    w.host = false w.click("stock") assert(w.sent[1] == "!stock")
    w.host, w.in_base = true, false w.type(w.friend, "!stock") assert(w.last():find("not in your base"))
    w.bases = {} w.click("stock") assert(w.panel[#w.panel]:find("You have no base"))
end
local function two_bases()
    local w = stock_world()
    w.bases = { { id = "base", name = "" }, { id = "FAR", name = "Mine" } }
    w.chests[4] = { key = "f", base = "FAR", name = "[S] ore", slots = { slot(0, "Ore", 70), slot(1, "Wood", 9), slot(2) } }
    w.chests[5] = { key = "g", base = "FAR", name = "[R] far", slots = { slot(0), slot(1) } }
    return w
end
function T.stock_panel_shows_every_base()
    local w = two_bases()
    w.click("stock") assert(w.content.title == "Base stock: Base 1" and #w.rows == 2)
    assert(panel_buttons(w) == "stockof:Base 1|stockof:Mine|tidy|feed", panel_buttons(w))
    w.click("stockof", "chest", 2)
    assert(w.content.title == "Base stock: Mine" and #w.rows == 2 and panel_buttons(w) == "stockof:Base 1|stockof:Mine", "only the base you are in can be tidied")
    w.row("warnup", 1) w.run() assert(w.list_file("stock_FAR") == "Ore = 10;" and not w.list_file("stock_base"), w.list_file("stock_FAR"))
    w.in_base = false w.click("stock") w.click("stock") assert(w.content.title == "Base stock: Base 1", "works outside the bases too")
    w.type(w.friend, "!stockof 2") assert(w.last():find("Mine") and w.last():find("Ore x70"), w.last())
    w.type(w.friend, "!stockof") assert(w.last():find("1 Base 1, 2 Mine"), w.last())
    w.in_base = true w.type(w.friend, "!find wood")
    assert(w.last():find("50 in mats, 30 in [S], 9 in Mine: ore", 1, true), w.last())
end
function T.every_move_stays_in_one_base()
    local w = two_bases()
    w.bag = { slot(0, "Ore", 50), slot(1, "Stone", 1), slot(2) }
    w.press("F8") w.bag[1].count = 20 w.press("F7") assert(w.bag[1].count == 20 and w.last():find("Not in storage: Ore x30"), w.last())
    w.bag[1].count = 60 w.chests[2].slots[2] = slot(1) w.press("F6") assert(w.chests[4].slots[1].count == 70 and w.chests[2].slots[2].count == 10)
    w.chests[1].slots[3] = slot(2) w.chests[6] = { key = "r", name = "[R]", slots = { slot(0, "Ore", 90), slot(1) } }
    w.window = "r" w.press("F5") w.window = nil
    w.chests[6].slots[1].item, w.chests[6].slots[1].count = nil, 0
    w.chests[7] = { key = "in", base = "FAR", name = "[IN]", slots = { slot(0, "Fiber", 5) } }
    w.boxes = { { key = "box", slots = { slot(0) } } } w.types = { Ore = "Food" } w.type(w.friend, "!feed ore 90")
    w.run(600)
    assert(w.chests[4].slots[1].count == 70 and w.chests[4].slots[2].count == 9, "the other base's storage keeps its items")
    assert(w.chests[6].slots[1].count + w.boxes[1].slots[1].count == 10, "only this base's ore was used")
    assert(w.chests[4].slots[3].item == "Fiber" and w.chests[4].slots[3].count == 5, "the far input chest fills its own base's storage")
    w.type(w.friend, "!tidy") assert(w.chests[4].slots[1].count == 70)
end
function T.tidy_moves_items_to_the_chest_that_suits_them()
    local w = boot({ bag = {}, chests = {
        { key = "a", name = "[S] all", slots = { slot(0, "Wood", 50), slot(1, "Ore", 20) } },
        { key = "b", name = "[S] ore", off = { Any = true }, slots = { slot(0, "Wood", 30), slot(1, "Ore", 10) } },
        { key = "c", name = "mine", slots = { slot(0, "Ore", 5) } } } })
    w.types = { Ore = "Ore" }
    w.type(w.friend, "!tidy")
    assert(w.chests[1].slots[1].count == 80 and w.chests[1].slots[2].count == 0 and w.chests[2].slots[2].count == 30 and w.chests[2].slots[1].count == 0)
    assert(w.chests[3].slots[1].count == 5 and w.last():find("50 items moved to a better chest"), w.last())
    w.type(w.friend, "!tidy") assert(w.last():find("everything is in the best chest"), w.last())
    w.chests[2].slots[1] = slot(0, "Wood", 90) w.broken = true
    w.type(w.friend, "!tidy") w.run(100) assert(w.last():find("did not move anything"), w.last())
    w.broken = false w.type(w.friend, "!tidy") w.run(100)
    local wood = w.chests[1].slots[1].count + (w.chests[1].slots[2].item == "Wood" and w.chests[1].slots[2].count or 0)
    assert(wood == 170 and w.chests[2].slots[1].count == 0 and w.last():find("90 items moved"), wood .. w.last())
end
function T.restocks_when_coming_home_if_wanted()
    local w = stock_world()
    w.bag = { slot(0, "Wood", 50) } w.press("F8") w.run(50)
    local function trip(ticks) w.in_base = false w.run(ticks) w.bag[1].count = 20 w.said = {} w.in_base = true w.run(100) return w.bag[1].count end
    assert(trip(700) == 20, "off until the player turns it on")
    w.click("edit") w.click("auto")
    assert(panel_buttons(w):find("home: on", 1, true) and w.content.lines[#w.content.lines].buttons[1].active, panel_buttons(w))
    assert(trip(100) == 20, "a short walk outside does not count")
    assert(trip(700) == 50 and #w.said == 0, "silent when everything was there")
    w.chests[1].slots[1].count, w.chests[2].slots[1].count, w.chests[2].slots[1].item = 10, 0, nil assert(trip(700) == 30 and #w.said == 1 and w.last():find("Not in storage: Wood x20"), w.last())
    w.chests[1].slots[1].item, w.chests[1].slots[1].count = "Wood", 500 w.bag[1].count = 50
    w.in_base = false w.run(700) w.said = {} w.in_base = true w.run(100)
    assert(#w.said == 0, "silent when there is nothing to do")
    w.chests = {} assert(trip(700) == 20 and #w.said == 0)
    w.base = "FAR" w.run(20) w.chests = { { key = "x", base = "FAR", name = "[S]", slots = { slot(0, "Wood", 90) } } } w.run(100)
    assert(w.bag[1].count == 50, "travelling from one base to another counts")
    w.online = { w.friend } w.run(50)
    w.type(w.friend, "!auto on") w.type(w.friend, "!keep") assert(trip(700) == 50 and w.last():find("^friend"), w.last())
    w.type(w.friend, "!auto") assert(w.last():find("home: off$"), w.last())
end
function T.feed_boxes_are_filled_from_storage()
    local w = boot({ bag = {}, chests = { { key = "s", name = "[S]", slots = { slot(0, "Berries", 90), slot(1, "Wood", 90), slot(2, "Cake", 5) } } } })
    w.types = { Berries = "Food", Cake = "Meal" }
    w.boxes = { { key = "b1", slots = { slot(0, "Berries", 5), slot(1, "Cake", 3) } }, { key = "b2", slots = { slot(0), slot(1) } } }
    w.run(300) assert(w.boxes[1].slots[1].count == 5, "nothing happens without amounts")
    w.click("feed")
    assert(#w.rows == 2 and w.rows[1].name == "Berries" and w.rows[1].have == 5 and w.rows[1].where == "90 in [S] chests" and w.content.lines[1].text:find("^2 feed boxes"))
    w.row("warnup", 1) w.row("warnup", 1) w.run(300)
    assert(w.list_file("feed_base") == "Berries = 20;" and w.boxes[1].slots[1].count == 20 and w.boxes[2].slots[1].count == 20)
    assert(w.boxes[1].slots[2].count == 3 and w.chests[1].slots[1].count == 55, "other food in a box stays")
    w.boxes[2].off = { Food = true } w.boxes[2].slots[1].count = 2 w.run(300)
    assert(w.boxes[2].slots[1].count == 2, "the box's own filter applies")
    w.type(w.friend, "!feed wood 5") assert(w.last():find("holds food called 'wood'"), w.last())
    w.type(w.friend, "!feed berries off") assert(w.last():find("doesn't go to feed boxes"), w.last())
    w.type(w.friend, "!feed cake 2") w.type(w.friend, "!feed")
    assert(w.last():find("In each box: Cake x2\nIn all boxes: Berries x22, Cake x5", 1, true), w.last())
end
function T.find_tells_which_chests_hold_an_item()
    local w = stock_world()
    w.type(w.friend, "!find wood")
    assert(w.last():find("Find: wood %-+\nHardwood x2: 2 in unnamed chest\nWood x85: 50 in mats, 30 in %[S%], 5 in unnamed chest\n"), w.last())
    w.type(w.friend, "!find gold") assert(w.last():find("No chest in your bases holds 'gold'"), w.last())
    w.type(w.friend, "!find") assert(w.last():find("Type !find"), w.last())
end
function T.low_stock_is_reported_once_until_it_recovers()
    local w = stock_world()
    w.run(700) assert(#w.said == 0)
    w.type({ id = "host" }, "!warn wood 60") w.said = {}
    w.run(700) assert(#w.said == 0, w.last())
    w.chests[1].slots[1].count = 10 w.run(1300)
    assert(#w.said == 1 and w.last() == "host: host > Low stock: Wood 40/60", w.last())
    w.chests[1].slots[1].count = 90 w.run(600) w.chests[1].slots[1].item, w.chests[1].slots[1].count = nil, 0
    w.base = "far" w.run(600)
    assert(#w.said == 2 and w.last():find("Wood 30/60 in another base"), w.last())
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
    assert(#w.said == 0 and table.concat(w.panel, "|"):find("F4 Restock\nF6 Auto-deposit\nF7 Auto-refill", 1, true))
    w.type(w.friend, "!help")
    assert(w.last():find("Keys: F4 Restock, F6 Auto-deposit", 1, true) and w.last():find("!takegold", 1, true), w.last())
    w.host = false w.panel = {} w.click("help")
    assert(#w.panel > 0 and #w.sent == 0)
end
function T.every_command_has_a_label()
    local w, labels = requester_world(), require("labels")
    for _, command in ipairs({ "deposit", "refill", "keep", "list", "mine", "chest", "request", "check", "storegold", "takegold", "help", "restock", "use", "stock", "stockof", "tidy", "feed", "auto", "find", "warn", "add", "storage", "input", "requester", "onlyitems", "onlytypes", "acceptall" }) do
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
