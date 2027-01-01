-- Runs the real main.lua and store.lua with a stub game and UI.
local function boot()
    local w = { files = {}, travelled = {}, log = {}, said = {}, here = "A", refreshes = 0 }
    w.bases = { { id = "A", location_id = "LA", name = "", open = true }, { id = "B", location_id = "LB", name = "", open = true },
        { id = "C", location_id = "LC", name = "", open = false } }
    w.points = { { id = "P1", location_id = "L1", name = "Dunes", open = true }, { id = "P2", location_id = "L2", name = "Hills", open = true },
        { id = "P3", location_id = "L3", name = "Locked", open = false } }
    local function copy(places)
        local out = {}
        for i, place in ipairs(places) do out[i] = {} for k, v in pairs(place) do out[i][k] = v end out[i].detail, out[i].metres = "", place.metres or 500 out[i].x, out[i].y = place.x or 0, place.y or 0 end
        return out
    end
    package.loaded.game = {
        log = function(t) w.log[#w.log + 1] = t end, player = function() return not w.gone and { key = "me" } or nil end,
        current_base = function() return w.here end, blocked = function() return w.reason end,
        places = function() return copy(w.bases), copy(w.points) end,
        other_players = function() if w.broken then error("no") end return w.others or {} end,
        dropped = function() return w.dropped or {} end,
        travel = function(_, id) w.travelled[#w.travelled + 1] = id return not w.refuse end,
        watch_travel = function(f) w.visit = f end, watch_chat = function(f) w.chat = f end,
        tell = function(_, t) if w.joined then return false end w.said[#w.said + 1] = t return true end,
    }
    package.loaded.ui = { start = function(h) w.ui = h end, refresh = function() w.refreshes = w.refreshes + 1 end, tick = function() end, close_map = function() w.closed = (w.closed or 0) + 1 end }
    package.loaded.store = nil
    local store = require("store")
    local function load(default) return function(path) return w.files[path:match("[^/]+$")] or default() end end
    local function save(path, data) local c = {} for k, v in pairs(data) do c[k] = v end w.files[path:match("[^/]+$")] = c return true end
    store.load_ids, store.save_ids = function(p) local c = {} for i, v in ipairs(w.files[p:match("[^/]+$")] or {}) do c[i] = v end return c end, save
    store.load_names, store.save_names = load(function() return {} end), save
    LoopInGameThreadWithDelay = function(_, f) w.tick = f end
    dofile(SCRIPTS .. "/main.lua")
    function w.run(n) for _ = 1, 2 * (n or 1) do w.tick() end end    -- in tenths of a second
    function w.pick(id, anywhere) w.ui.pick("go", id, anywhere) w.run() end
    function w.star(id) w.ui.pick("star", id) w.run() end
    function w.say(text) w.chat(text) w.run(5) return w.said[#w.said] end
    return w
end
local function ids(places) local t = {} for i, p in ipairs(places) do t[i] = p.id end return table.concat(t, ",") end
local T = {}

function T.lists_other_open_bases_with_names()
    local w = boot()
    local list = w.ui.list()
    assert(ids(list.bases) == "B" and list.bases[1].name == "Base 2" and #list.recent == 0)
    w.files["bases.txt"].B = "Ore"
    assert(w.ui.list().bases[1].name == "Ore")
end
function T.hidden_outside_and_in_other_guilds_bases()
    local w = boot()
    w.here = nil assert(w.ui.list() == nil)
    w.here = "ENEMY" assert(w.ui.list() == nil)
    w.gone = true assert(w.ui.list() == nil and w.ui.current_base() == nil)
end
function T.recent_points_come_from_travel()
    local w = boot()
    w.visit("L1", "x") w.visit("L1", "y") w.visit("L2", "x") w.visit("LB", "x") w.visit("L3", "x") w.run()
    assert(ids(w.ui.list().recent) == "P2,P1", "bases and closed points are left out")
    assert(w.refreshes > 0)
    require("config").recent_points = 1
    assert(ids(w.ui.list().recent) == "P2")
    require("config").recent_points = 10
end
function T.favourites_stay_on_top()
    local w = boot()
    w.visit("L1", "x") w.visit("L2", "x") w.run()
    w.star("L1")
    local list = w.ui.list()
    assert(ids(list.favourites) == "P1" and list.favourites[1].favourite and ids(list.recent) == "P2")
    w.star("L1") w.star("LB") w.star("NOWHERE")
    list = w.ui.list()
    assert(#list.favourites == 0 and ids(list.recent) == "P2,P1" and #w.travelled == 0)
end
function T.way_back_is_the_closest_open_point()
    local w = boot()
    w.points[1].metres, w.points[2].metres, w.points[3].metres = 900, 200, 50
    w.visit("LB", "x") w.run()
    assert(w.ui.list().back == nil, "going from one own base to another")
    w.here = nil w.visit("LB", "x") w.run() w.here = "B"
    assert(w.ui.list().back.id == "P2")
    w.visit("LA", "x") w.run()
    assert(w.ui.list().back.id == "P2")
    w.points[2].metres = 5
    assert(w.ui.list(true).back == nil, "the player is there already")
    w.points[2].metres = 200 w.visit("L1", "x") w.run()
    assert(w.ui.list().back == nil)
    w.here = "ENEMY" w.visit("LA", "x") w.run() w.here = "A"
    assert(w.ui.list().back.id == "P2")
end
function T.players_show_the_closest_open_place()
    local w = boot()
    w.bases[2].x, w.points[1].x, w.points[2].x, w.points[3].x = 900000, 100000, 200000, 150000
    local function read()
        local t = {}
        for i, p in ipairs(w.ui.list(true).players) do t[i] = p.name .. " " .. p.location_id .. " " .. p.detail end
        return table.concat(t, "|")
    end
    assert(read() == "")
    w.others = { { name = "Ann", x = 112000, y = 0 }, { name = "Bob", x = 900000, y = 500 }, { name = "Cy", x = 152000, y = 0 }, { name = "Di", x = 500000, y = 0 }, { name = "Ed", x = 100, y = 0 } }
    assert(read() == "Ann L1 120 m from Dunes|Bob LB 5 m from Base 2|Cy L2 480 m from Hills|Di L2 3.0 km from Hills", read())
    w.points[1].metres = 10
    assert(not read():find("Ann"), "already at that point")
    w.dropped = { { name = "Your bag", x = 201000, y = 0 } }
    local bag = w.ui.list(true).dropped
    assert(#bag == 1 and bag[1].location_id == "L2" and bag[1].detail == "10 m from Hills")
    local logged = #w.log w.broken = true
    assert(read() == "" and read() == "" and #w.log == logged + 1 and #w.ui.list().bases == 1, "the rest of the list stays")
end
function T.chat_renames_the_base_the_player_is_in()
    local w = boot()
    w.ui.list()
    w.chat("!base Ore") w.run(2)
    assert(#w.said == 0, "the answer waits for the typed message")
    w.run(5)
    assert(w.said[1]:find("now called Ore") and w.files["bases.txt"].A == "Ore" and w.files["bases.txt"].B == "Base 2")
    assert(w.say("!BASE  Été = bon ") == "This base is now called Été = bon." and w.files["bases.txt"].A == "Été = bon")
    assert(w.say("!base Base 2"):find("Another base"))
    assert(w.say("!base"):find("Type !base") and w.say("!base " .. ("x"):rep(41)):find("up to 40"))
    local count = #w.said
    w.say("base Nope") w.say("!find base") w.say("hello")
    assert(#w.said == count)
    w.here = nil
    assert(w.say("!base Nope"):find("not in your base") and w.files["bases.txt"].A == "Été = bon")
end
function T.a_pc_that_joined_answers_above_the_list()
    local w = boot()
    w.joined = true w.say("!base Ore")
    assert(#w.said == 0 and w.ui.list().note == "This base is now called Ore." and w.files["bases.txt"].A == "Ore")
end
function T.click_travels_once()
    local w = boot()
    w.pick("LB") w.pick("LB") w.pick("L1")
    assert(table.concat(w.travelled, ",") == "LB")
    w.run(60) w.pick("L1")
    assert(table.concat(w.travelled, ",") == "LB,L1")
end
function T.refuses_when_unsafe_or_outside()
    local w = boot()
    w.reason = "Get off your Pal first."
    w.pick("LB")
    assert(#w.travelled == 0 and w.ui.list().note == w.reason)
    w.run(50)
    assert(w.ui.list().note == nil)
    w.reason, w.here = nil, nil w.pick("LB")
    w.here = "ENEMY" w.pick("LB")
    assert(#w.travelled == 0)
    w.here, w.refuse = "A", true w.pick("LB")
    assert(w.ui.list().note:find("can't travel"))
    w.pick("NOWHERE")
    assert(#w.travelled == 1)
end
function T.map_works_outside_bases_and_closes_after_travel()
    local w = boot()
    w.here = nil
    w.visit("L1", "x") w.visit("L2", "x") w.run()
    w.points[1].metres = 12
    local list = w.ui.list(true)
    assert(ids(list.bases) == "A,B" and ids(list.recent) == "P2", "the point the player stands at is left out")
    w.reason = "no" w.pick("LB", true)
    assert(#w.travelled == 0 and not w.closed)
    w.reason = nil w.pick("LB", true)
    assert(w.travelled[1] == "LB" and w.closed == 1)
    w.gone = true
    assert(w.ui.list(true) == nil)
end
return T
