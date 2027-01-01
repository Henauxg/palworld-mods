-- Runs the real main.lua and store.lua with a stub game and UI.
local function boot()
    local w = { files = {}, travelled = {}, log = {}, here = "A", refreshes = 0 }
    w.bases = { { id = "A", location_id = "LA", name = "", open = true }, { id = "B", location_id = "LB", name = "", open = true },
        { id = "C", location_id = "LC", name = "", open = false } }
    w.points = { { id = "P1", location_id = "L1", name = "Dunes", open = true }, { id = "P2", location_id = "L2", name = "Hills", open = true },
        { id = "P3", location_id = "L3", name = "Locked", open = false } }
    local function copy(places)
        local out = {}
        for i, place in ipairs(places) do out[i] = {} for k, v in pairs(place) do out[i][k] = v end out[i].detail, out[i].metres = "", place.metres or 500 end
        return out
    end
    package.loaded.game = {
        log = function(t) w.log[#w.log + 1] = t end, player = function() return not w.gone and { key = "me" } or nil end,
        current_base = function() return w.here end, blocked = function() return w.reason end,
        places = function() return copy(w.bases), copy(w.points) end,
        travel = function(_, id) w.travelled[#w.travelled + 1] = id return not w.refuse end,
        watch_travel = function(f) w.visit = f end,
    }
    package.loaded.ui = { start = function(h) w.ui = h end, refresh = function() w.refreshes = w.refreshes + 1 end, tick = function() end, close_map = function() w.closed = (w.closed or 0) + 1 end }
    package.loaded.store = nil
    local store = require("store")
    local function load(default) return function(path) return w.files[path:match("[^/]+$")] or default() end end
    local function save(path, data) local c = {} for k, v in pairs(data) do c[k] = v end w.files[path:match("[^/]+$")] = c return true end
    store.load_recent, store.save_recent = function(p) local c = {} for i, v in ipairs(w.files[p:match("[^/]+$")] or {}) do c[i] = v end return c end, save
    store.load_names, store.save_names = load(function() return {} end), save
    LoopInGameThreadWithDelay = function(_, f) w.tick = f end
    dofile(SCRIPTS .. "/main.lua")
    function w.run(n) for _ = 1, n or 1 do w.tick() end end
    function w.pick(id, anywhere) w.ui.pick(id, anywhere) w.run() end
    return w
end
local function ids(places) local t = {} for i, p in ipairs(places) do t[i] = p.id end return table.concat(t, ",") end
local T = {}

function T.lists_other_open_bases_with_names()
    local w = boot()
    local list = w.ui.list()
    assert(ids(list.bases) == "B" and list.bases[1].name == "Base 2" and #list.points == 0)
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
    assert(ids(w.ui.list().points) == "P2,P1", "bases and closed points are left out")
    assert(w.refreshes == 3)
    require("config").recent_points = 1
    assert(ids(w.ui.list().points) == "P2")
    require("config").recent_points = 10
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
    assert(ids(list.bases) == "A,B" and ids(list.points) == "P2", "the point the player stands at is left out")
    w.reason = "no" w.pick("LB", true)
    assert(#w.travelled == 0 and not w.closed)
    w.reason = nil w.pick("LB", true)
    assert(w.travelled[1] == "LB" and w.closed == 1)
    w.gone = true
    assert(w.ui.list(true) == nil)
end
return T
