local config = require("config")
local store = require("store")
local game = require("game")
local ui = require("ui")

local TICK_MS = 100
local REST_TICKS = 50         -- ignore clicks for a while after a travel request
local NOTE_TICKS = 40
local HERE_METRES = 30        -- a place this close is where the player already is
local CHAT_DELAY_TICKS = 3    -- the game drops an answer sent while it still handles the typed message
local LONGEST_BASE_NAME = 40

local DATA = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("[^/\\]*$", "") .. "../data/"
local NAMES = DATA .. "bases.txt"

local tick = 0
local picked                  -- { action, location_id, anywhere } of the clicked button
local new_name                -- { text, due }: the base name typed in chat
local visited = {}            -- location ids from the travel hooks, handled on the next tick
local resting_until = 0
local note, note_until
local reported, failed = false, {}

-- Each player has three lists of travel point ids: "recent", "favourites", and "back" with one id at most.
local function load_points(player, list) return store.load_ids(DATA .. list .. "_" .. player.key .. ".txt") end

local function save_points(player, list, ids)
    local ok, problem = store.save_ids(DATA .. list .. "_" .. player.key .. ".txt", ids)
    if not ok then game.log("could not save the " .. list .. " points: " .. tostring(problem)) end
end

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

-- For each target { name, x, y } from `read`, the open base or travel point closest to it. Skips places where the
-- player already is.
local function closest_places(what, read, player, bases, points, here)
    local ok, targets = pcall(read, player)
    if not ok then
        if not failed[what] then game.log("could not read " .. what .. ": " .. tostring(targets)) end
        failed[what] = true
        return {}
    end
    local found = {}
    for _, target in ipairs(targets) do
        local closest, least
        for _, places in ipairs({ bases, points }) do
            for _, place in ipairs(places) do
                local metres = math.sqrt((place.x - target.x) ^ 2 + (place.y - target.y) ^ 2) / 100
                if place.open and (not least or metres < least) then closest, least = place, metres end
            end
        end
        if closest and closest.id ~= here and closest.metres > HERE_METRES then
            found[#found + 1] = { location_id = closest.location_id, name = target.name,
                detail = string.format(least < 1000 and "%.0f m from %s" or "%.1f km from %s",
                    least < 1000 and least or least / 1000, closest.name) }
        end
    end
    return found
end

-- What the panel shows, or nil to hide it.
local function list(anywhere)
    local player, bases, points, here = read(anywhere)
    if not player then return nil end
    local shown = { bases = {}, favourites = {}, recent = {}, note = note }
    for _, base in ipairs(bases) do
        if base.open and base.id ~= here then shown.bases[#shown.bases + 1] = base end
    end
    table.sort(shown.bases, function(a, b) return a.name < b.name end)
    local reachable = {}
    for _, point in ipairs(points) do
        if point.open and point.metres > HERE_METRES then reachable[point.id] = point end
    end
    for _, id in ipairs(load_points(player, "favourites")) do
        local point = reachable[id]
        if point then
            point.favourite = true
            shown.favourites[#shown.favourites + 1] = point
        end
    end
    for _, id in ipairs(load_points(player, "recent")) do
        local point = reachable[id]
        if point and not point.favourite and #shown.recent < config.recent_points then
            shown.recent[#shown.recent + 1] = point
        end
    end
    shown.players = closest_places("the other players", game.other_players, player, bases, points, here)
    shown.dropped = closest_places("your dropped bag", game.dropped, player, bases, points, here)
    shown.back = reachable[load_points(player, "back")[1]]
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

local function point_at(points, location_id)
    for _, point in ipairs(points) do if point.location_id == location_id then return point end end
end

local function toggle_favourite(location_id)
    local player = game.player()
    if not player then return end
    local _, points = game.places(player)
    local point = point_at(points, location_id)
    if not point then return end
    local favourites = load_points(player, "favourites")
    store.toggle(favourites, point.id)
    save_points(player, "favourites", favourites)
    ui.refresh()
end

-- The way back is the open travel point closest to where the player leaves for one of their bases.
local function remember_way_back(player, bases, points)
    if is_own(bases, game.current_base(player)) then return end
    local closest
    for _, point in ipairs(points) do
        if point.open and (not closest or point.metres < closest.metres) then closest = point end
    end
    if closest then save_points(player, "back", { closest.id }) end
end

local function remember(location_id)
    local player = game.player()
    if not player then return end
    local bases, points = game.places(player)
    local point = point_at(points, location_id)
    if not point then return remember_way_back(player, bases, points) end
    save_points(player, "back", {})
    local recent = load_points(player, "recent")
    if store.remember(recent, point.id) then save_points(player, "recent", recent) end
    ui.refresh()
end

-- In chat when this PC can, and otherwise above the list.
local function answer(player, text)
    if not game.tell(player, text) then say(text) end
end

local function rename_base(name)
    local player, bases, _, here = read(false)
    if not player then
        player = game.player()
        return player and answer(player, "You are not in your base.")
    end
    name = name:gsub("%c", " "):match("^%s*(.-)%s*$")
    if name == "" or not utf8.len(name) or utf8.len(name) > LONGEST_BASE_NAME then
        return answer(player, "Type " .. config.chat_prefix .. "base and a name of up to " .. LONGEST_BASE_NAME .. " letters.")
    end
    for _, base in ipairs(bases) do
        if base.id ~= here and base.name == name then return answer(player, "Another base has that name.") end
    end
    local names = store.load_names(NAMES)
    names[here] = name
    local ok, problem = store.save_names(NAMES, names)
    answer(player, ok and "This base is now called " .. name .. "." or "Could not save the name: " .. tostring(problem))
    ui.refresh()
end

local function on_chat(text)
    if text:sub(1, #config.chat_prefix) ~= config.chat_prefix then return end
    local command, name = text:sub(#config.chat_prefix + 1):match("^%s*(%a+)%s*(.-)%s*$")
    if command and command:lower() == "base" then new_name = { text = name, due = tick + CHAT_DELAY_TICKS } end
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
        if pick.action == "star" then
            guarded("favourites", toggle_favourite, pick.location_id)
        else
            guarded("travel", travel, pick.location_id, pick.anywhere)
        end
    end
    if new_name and tick >= new_name.due then
        local name = new_name.text
        new_name = nil
        guarded("renaming the base", rename_base, name)
    end
    while visited[1] do guarded("history", remember, table.remove(visited, 1)) end
    guarded("list", ui.tick)
end

game.watch_travel(function(location_id, source)
    if config.debug then game.log("travel request seen in " .. source .. ": " .. location_id) end
    visited[#visited + 1] = location_id
end)

game.watch_chat(on_chat)
ui.start({ current_base = current_base, list = list, pick = function(action, location_id, anywhere)
    picked = { action = action, location_id = location_id, anywhere = anywhere }
end })
LoopInGameThreadWithDelay(TICK_MS, on_tick)
game.log("loaded")
