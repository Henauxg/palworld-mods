local config = require("config")
local store = require("store")
local game = require("game")
local ui = require("ui")

local TICK_MS = 100
local REST_TICKS = 50         -- ignore clicks for a while after a travel request
local NOTE_TICKS = 40
local HERE_METRES = 30        -- a place this close is where the player already is

local DATA = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("[^/\\]*$", "") .. "../data/"
local NAMES = DATA .. "bases.txt"

local tick = 0
local picked                  -- { location_id, anywhere } of the clicked button
local visited = {}            -- location ids from the travel hooks, handled on the next tick
local resting_until = 0
local note, note_until
local reported = false

local function recent_path(player) return DATA .. "recent_" .. player.key .. ".txt" end

local function report(bases, points)
    if reported or not config.debug then return end
    reported = true
    local open = 0
    for _, base in ipairs(bases) do
        game.log(string.format("base %s: game name '%s', %s, open=%s", base.id, base.name, base.detail, base.open))
    end
    for _, point in ipairs(points) do
        if point.open then
            open = open + 1
            if open <= 5 then game.log("travel point " .. point.id .. ": '" .. point.name .. "', " .. point.detail) end
        end
    end
    game.log(#points .. " travel points, " .. open .. " open")
end

local function say(text)
    note, note_until = text, tick + NOTE_TICKS
    game.log(text)
    ui.refresh()
end

-- Names every base, and returns the bases and travel points.
local function read_places(player)
    local bases, points = game.places(player)
    report(bases, points)
    local names = store.load_names(NAMES)
    if store.name_bases(names, bases) then
        local ok, problem = store.save_names(NAMES, names)
        if not ok then game.log("could not save the base names: " .. tostring(problem)) end
    end
    for _, base in ipairs(bases) do base.name = names[base.id] or base.name end
    return bases, points
end

local function is_own(bases, id)
    for _, base in ipairs(bases) do if base.id == id then return true end end
    return false
end

local function current_base()
    local player = game.player()
    return player and game.current_base(player)
end

-- The player and the places, or nil when they are outside their own bases and `anywhere` is false.
local function read(anywhere)
    local player = game.player()
    local here = player and game.current_base(player)
    if not player or not (here or anywhere) then return nil end
    local bases, points = read_places(player)
    if anywhere or is_own(bases, here) then return player, bases, points, here end
end

-- What the panel shows, or nil to hide it.
local function list(anywhere)
    local player, bases, points, here = read(anywhere)
    if not player then return nil end
    local shown = { bases = {}, points = {}, note = note }
    for _, base in ipairs(bases) do
        if base.open and base.id ~= here then shown.bases[#shown.bases + 1] = base end
    end
    table.sort(shown.bases, function(a, b) return a.name < b.name end)
    local by_id = {}
    for _, point in ipairs(points) do by_id[point.id] = point end
    for _, id in ipairs(store.load_recent(recent_path(player))) do
        local point = by_id[id]
        if point and point.open and point.metres > HERE_METRES and #shown.points < config.recent_points then shown.points[#shown.points + 1] = point end
    end
    return shown
end

local function travel(location_id, anywhere)
    if tick < resting_until then return end
    local player, bases, points = read(anywhere)
    if not player then return end
    local reason = game.blocked(player)
    if reason then return say(reason) end
    local target
    for _, places in ipairs({ bases, points }) do
        for _, place in ipairs(places) do if place.location_id == location_id then target = place end end
    end
    if not target or not game.travel(player, location_id) then return say("You can't travel there now.") end
    resting_until = tick + REST_TICKS
    ui.close_map()
    game.log("travelling to " .. target.name .. " (" .. target.id .. ")")
end

local function remember(location_id)
    local player = game.player()
    if not player then return end
    local _, points = game.places(player)
    for _, point in ipairs(points) do
        if point.location_id == location_id then
            local recent = store.load_recent(recent_path(player))
            if not store.remember(recent, point.id) then return end
            local ok, problem = store.save_recent(recent_path(player), recent)
            if not ok then game.log("could not save the recent points: " .. tostring(problem)) end
            return ui.refresh()
        end
    end
end

local function guarded(what, run, ...)
    local ok, problem = pcall(run, ...)
    if not ok then game.log(what .. " failed: " .. tostring(problem)) end
end

local function on_tick()
    tick = tick + 1
    if note and tick >= note_until then
        note = nil
        ui.refresh()
    end
    if picked then
        local pick = picked
        picked = nil
        guarded("travel", travel, pick.location_id, pick.anywhere)
    end
    while visited[1] do guarded("history", remember, table.remove(visited, 1)) end
    guarded("list", ui.tick)
end

game.watch_travel(function(location_id, source)
    if config.debug then game.log("travel request seen in " .. source .. ": " .. location_id) end
    visited[#visited + 1] = location_id
end)

ui.start({ current_base = current_base, list = list, pick = function(location_id, anywhere)
    picked = { location_id = location_id, anywhere = anywhere }
end })
LoopInGameThreadWithDelay(TICK_MS, on_tick)
game.log("loaded")
