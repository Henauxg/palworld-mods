local config = require("config")
local planner = require("planner")
local keep_lists = require("keep")
local game = require("game")
local ui = require("ui")
local labels = require("labels")
local stock = require("stock")
local wire = require("wire")
local VERSION = require("version")
local is_newer = require("newer")

local TICK_MS = 100
local UI_TICK_MS = 30          -- clicks and panels
local MOVES_PER_TICK = 8
local SETTLE_TICKS = 5        -- wait before counting what really moved
local RESIZE_TICKS = 3
local PAUSE_TICKS = 600       -- rest for a chest when the game refused all its moves
local MACHINE_TRIES = 3       -- a machine can make new items before the count, which looks like a refusal
local SWEEP_TICKS = math.max(1, config.automation_seconds) * 1000 // TICK_MS
local GOLD = "Money"
local CHAT_DELAY_TICKS = 3    -- the game drops an answer sent while it still handles the typed message
local DASHES, LAST_LINE = string.rep("-", 6), string.rep("-", 48)
local AUTOMATION = "automation"
local SAY_EVERY_TICKS = 5
local LONGEST_CHAT_LINE = 100
local SAVE_EDITS_TICKS = 10   -- wait for more clicks in the keep list before saving
local COUNT_TICKS = 5         -- how often an open panel counts again
local STOCK_TICKS = math.max(1, config.low_stock_seconds) * 1000 // TICK_MS
local MOST_FOUND = 10
local TIDY_ROUNDS = 4
local BASES_IN_A_LINE, LONGEST_BASE_BUTTON = 4, 18
local VISIT_TICKS, AWAY_TICKS, ARRIVE_TICKS = 20, 600, 30
local FOOD = { Food = true, Meal = true, Dish = true, DishFood = true, CookedFood = true }    -- filter categories
local HELLO_TICKS, HELLO_TRIES = 50, 10
local ALL_MODS_SINCE = "1.4.0"    -- an older updater only knows Stash and Travel
local UNTIL_THEN = "Until then, buttons use chat."
local SAME_VERSION = "Install the same version on both PCs. " .. UNTIL_THEN
local LONGEST_BUTTON = 28
local LISTS = { "Default", table.unpack(config.keep_lists) }
local TAGS = { config.storage_tag, config.input_tag, config.requester_tag, config.personal_tag }
local NAMES_A_CHEST = { "storage", "input", "requester" }
local KEYS = {                -- { name in config.keys, command }
    { "restock", "restock" }, { "deposit", "deposit" }, { "refill", "refill" }, { "save_keep", "keep" },
    { "list", "list" }, { "request", "request" }, { "check", "check" },
}

local DATA = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("[^/\\]*$", "") .. "../data/"

local TRAVEL_NAMES = DATA .. "../../Travel/data/bases.txt"

local tick = 0
local requests = {}           -- { command, controller, name, panel, due }; keys, buttons and chat add to it, the game thread empties it
local jobs = {}               -- running jobs by owner key
local waiting = {}            -- input and requester chests, and machines, left to serve in this sweep
local paused_until = {}       -- by chest key
local refusals = {}           -- by machine key: how many times in a row it kept its items
local outbox, next_say = {}, 0   -- { controller, text }: chat commands this PC still has to send to the host
local side                    -- the open side panel, see show_panel
local views = {}              -- the panel each player on another PC has from this host, by player key: { kind, window, path }
local inbox = {}              -- { controller, message, from_host } from the other PC, handled on the next tick
local hello = { tries = 0 }   -- { controller, tries, answered, problem }: whether the host's mod answers without chat
local told_version = {}       -- by player key: the other version they were told about
local visits = {}             -- by player key: { base, left, due }, for restocking when they come home
local warned = {}             -- what was low in each base at the last check, as { item = count }
local last_extra = {}         -- what each requester chest had too much of in the last sweep, as text

-- `player.client` means the request came from the mod on another PC, so what it shows goes back there.
local function send_to_player(player, message) game.send_to_player(player.controller, wire.encode(message)) end

local function add_text(player, window, text, style)
    if player.client then return send_to_player(player, { type = "add", window = window, text = text, style = style }) end
    ui.add(window, text, style)
end

-- True when this PC joined a host whose mod answers without chat.
local function is_linked(player)
    return player.remote and hello.answered and game.valid(hello.controller)
end

-- Answers the player. Chat gets one line, or a block between dashes when `answer.block` is set.
-- After a button, and after a key while a window with the buttons is open, the answer only shows in that window.
-- answer: { style, summary, sections, block, subject, news }. A section is { style, text, items, window_only }.
-- Only the host can write in chat, so `player.remote` always leaves it out.
local function report(player, answer)
    local title = player.name .. " > " .. labels[player.command]
    local line = title .. ": " .. answer.summary
    local details = {}
    if player.panel then add_text(player, player.panel, answer.summary, answer.style) end
    for _, section in ipairs(answer.sections or {}) do
        if player.panel then
            add_text(player, player.panel, section.text .. " (" .. #section.items .. ")", section.style)
            add_text(player, player.panel, table.concat(section.items, "\n"), "text")
        elseif not section.window_only then
            details[#details + 1] = section.text .. ": " .. table.concat(section.items, ", ")
        end
    end
    if player.remote then return end
    if player.panel then
        game.log(line)
    elseif answer.block and #details > 0 then
        local heading = title .. (answer.subject and ": " .. answer.subject or "")
        game.tell(player, DASHES .. " " .. heading .. " " .. DASHES .. "\n" .. table.concat(details, "\n") .. "\n" .. LAST_LINE)
    else
        table.insert(details, 1, line)
        game.tell(player, table.concat(details, ". "))
    end
    if answer.news and config.announce then
        local ok, problem = pcall(game.tell_others, player, line)
        if not ok then game.log("could not tell the other players: " .. tostring(problem)) end
    end
end

-- An automatic restock stays silent when it can't run, and when nothing is missing.
local function refuse(player, text)
    if not player.automatic then report(player, { style = "problem", summary = text }) end
end

local function has_tag(name, tag)
    return name:lower():find(tag:lower(), 1, true) ~= nil
end

local function kind(chest)
    if has_tag(chest.name, config.personal_tag) then return "personal" end
    if has_tag(chest.name, config.input_tag) then return "input" end
    if has_tag(chest.name, config.requester_tag) then return "requester" end
    if has_tag(chest.name, config.storage_tag) then return "storage" end
end

local function is_storage(chest) return kind(chest) == "storage" end

-- One text per item, sorted by name. `describe(name, count, item)` is optional.
local function parts_of(player, counts, describe)
    local parts = {}
    for item, count in pairs(counts) do
        local name = game.item_name(player.pawn, item)
        parts[#parts + 1] = describe and describe(name, count, item) or name .. " x" .. count
    end
    table.sort(parts)
    return parts
end

local function add_items(sections, style, text, parts, window_only)
    if #parts > 0 then
        sections[#sections + 1] = { style = style, text = text, items = parts, window_only = window_only }
    end
end

local function kinds(counts)
    local n = 0
    for _ in pairs(counts) do n = n + 1 end
    return n == 1 and "1 kind of item" or n .. " kinds of items"
end

local function sum(slots)
    local total = 0
    for _, count in pairs(planner.totals(slots)) do total = total + count end
    return total
end

local function request_path(chest) return DATA .. "request_" .. chest.key .. ".txt" end
local function amounts_path(base) return DATA .. "stock_" .. base .. ".txt" end

-- A keep list's id is its name in lower case without spaces.
local function list_id(name) return (name:lower():gsub("[^%w]", "")) end

local function active_path(player) return DATA .. "active_" .. player.key .. ".txt" end

-- The id and name of the keep list the player uses now.
local function active_list(player)
    local id = (keep_lists.read(active_path(player)) or ""):match("%w+")
    for _, name in ipairs(LISTS) do
        if list_id(name) == id then return id, name end
    end
    return list_id(LISTS[1]), LISTS[1]
end

local function keep_path(player, id)
    id = id or active_list(player)
    return DATA .. "keep_" .. player.key .. (id == list_id(LISTS[1]) and "" or "_" .. id) .. ".txt"
end

local function load_ranges(path)
    local ranges, bad = keep_lists.load(path)
    if #bad > 0 then error("A list has a line I can't read: " .. bad[1], 0) end
    return ranges
end

local function feed_path(base) return DATA .. "feed_" .. base .. ".txt" end
local function auto_path(player) return DATA .. "auto_" .. player.key .. ".txt" end

-- { item = count } from a file with the amounts to warn below, or to keep in each feed box.
local function load_amounts(path) return (planner.limits(load_ranges(path) or {})) end

local function restocks_at_home(player) return (keep_lists.read(auto_path(player)) or ""):match("%a+") == "on" end

local function load_keep(player)
    local keep = load_ranges(keep_path(player))
    if keep and config.ignore_gold then keep[GOLD] = nil end
    return keep
end

local function refuse_without_list(player)
    local id, name = active_list(player)
    local which = id == list_id(LISTS[1]) and "No keep list yet" or "Your " .. name .. " list is empty"
    refuse(player, which .. ". Save what you carry first, so your gear stays with you.")
end

local function read_bag(player)
    local slots = {}
    for _, slot in ipairs(game.bag(player)) do
        if not (config.ignore_gold and slot.item == GOLD) then slots[#slots + 1] = slot end
    end
    return slots
end

local function chests_in(player, base, wanted)
    local found = {}
    for _, chest in ipairs(game.chests(player.pawn)) do
        if chest.base == base and wanted(chest) and not game.locked_for(chest, player) and game.open(chest) then
            found[#found + 1] = chest
        end
    end
    return found
end

-- The chests of the base the player is in, or nil. Every move uses this or storage_near, so it stays in one base.
local function base_chests(player, wanted)
    local base = game.base_of(player)
    return base and chests_in(player, base, wanted)
end

local function start(owner, controller, moves, finish)
    jobs[owner] = { controller = controller, moves = moves, next = 1, finish = finish }
end

local commands = {}
local PANELS = {}             -- side panels by command: { open, count, save, host_only }
local sends_open_chest = { list = true, chest = true, request = true, add = true, onlyitems = true, onlytypes = true,
    acceptall = true, storage = true, input = true, requester = true }
local takes_text = { keep = true, use = true, find = true, warn = true, stockof = true, feed = true, auto = true }
for command in pairs(sends_open_chest) do takes_text[command] = true end

local function showing(player, kind)
    if player.client then return views[player.key] ~= nil and views[player.key].kind == kind end
    return side and side.live and side.kind == kind and side.key == player.key and ui.panel_open(side.window)
end

-- Draws the player's panel again after a command changed what it shows.
local function reopen(player, kind)
    if not showing(player, kind) then return end
    player.again = true
    local shown = player.client and views[player.key] or side
    PANELS[kind].open(player, shown.window, shown.base)
end

-- Stores what is above the list's maximums, then calls finish(stored, left), where left had no chest.
local function store_extra(player, keep, finish)
    local chests = base_chests(player, is_storage)
    if not chests then return refuse(player, "You are not in your base.") end
    if #chests == 0 then
        return refuse(player, "No storage chest here. Put " .. config.storage_tag .. " in a chest's name.")
    end
    local bag = read_bag(player)
    local before = sum(bag)
    local _, most = planner.limits(keep)
    local moves, left = planner.deposit(bag, chests, most, function(item)
        return game.categories_of(player.pawn, item)
    end)
    start(player.key, player.controller, moves, function() finish(before - sum(read_bag(player)), left) end)
end

-- Takes what is below the list's minimums, then calls finish(taken, missing), where missing was not in storage.
local function take_missing(player, keep, finish)
    local chests = base_chests(player, is_storage)
    if not chests then return refuse(player, "You are not in your base.") end
    local bag = read_bag(player)
    local before = sum(bag)
    local moves, missing = planner.refill(bag, chests, (planner.limits(keep)))
    start(player.key, player.controller, moves, function() finish(sum(read_bag(player)) - before, missing) end)
end

local function report_moves(player, summary, left, missing)
    local sections = {}
    add_items(sections, "missing", "No chest for", parts_of(player, left))
    add_items(sections, "missing", "Not in storage", parts_of(player, missing))
    report(player, { style = "good", summary = summary, sections = sections, news = true })
    reopen(player, "stock")
end

function commands.deposit(player)
    local keep = load_keep(player)
    if not keep then return refuse_without_list(player) end
    store_extra(player, keep, function(stored, left) report_moves(player, stored .. " items stored", left, {}) end)
end

function commands.refill(player)
    local keep = load_keep(player)
    if not keep then return refuse_without_list(player) end
    take_missing(player, keep, function(taken, missing) report_moves(player, taken .. " items taken", {}, missing) end)
end

function commands.restock(player)
    local keep = load_keep(player)
    if not keep then return refuse_without_list(player) end
    store_extra(player, keep, function(stored, left)
        take_missing(player, keep, function(taken, missing)
            if player.automatic and not next(missing) then return end
            report_moves(player, stored .. " items stored, " .. taken .. " taken", left, missing)
        end)
    end)
end

-- Adds items that are not in the list yet, and returns them as { item = count }.
local function add_new(ranges, counts)
    local added = {}
    for item, count in pairs(counts) do
        if not ranges[item] then
            ranges[item], added[item] = { min = count, max = count }, count
        end
    end
    return added
end

local function report_added(player, added, shown, nothing)
    local sections = {}
    if not shown then add_items(sections, "ok", "Added", parts_of(player, added), true) end
    report(player, { style = "good", summary = next(added) and "added " .. kinds(added) or nothing, sections = sections,
        news = true })
end

local function report_carried(player, added)
    report_added(player, added, showing(player, "edit") or showing(player, "pick"), "you carry nothing new")
end

-- Finds the item a player means among the ids in `known`. The mod itself sends "#" and the item's id.
-- Returns nil and the reason when there isn't exactly one.
local function find_item(player, text, known, missing)
    local id = text:match("^#([%w_]+)$")
    if id and game.item_name(player.pawn, id) ~= id then return id end
    local exact, partial = {}, {}
    for item in pairs(known) do
        local name = game.item_name(player.pawn, item)
        if item == id or name:lower() == text:lower() or item:lower() == text:lower() then exact[#exact + 1] = item end
        if name:lower():find(text:lower(), 1, true) then partial[#partial + 1] = item end
    end
    local found = #exact > 0 and exact or partial
    if #found == 1 then return found[1] end
    if #found == 0 then return nil, missing .. " '" .. text .. "'." end
    local names = {}
    for i, item in ipairs(found) do names[i] = game.item_name(player.pawn, item) end
    table.sort(names)
    return nil, "'" .. text .. "' can be " .. table.concat(names, ", ") .. "."
end

-- Without text, adds what the player carries. Otherwise `text` is "arrow 100 300, wood 50, stone 20+, berry off".
-- The mod itself can start the text with "@" and a list's id. Otherwise the change goes to the list in use.
function commands.keep(player, text)
    local id, rest = text:match("^@(%w+)%s*(.*)$")
    local path = keep_path(player, id)
    text = rest or text
    local ranges, done = load_ranges(path) or {}, {}
    local added = text == "" and add_new(ranges, planner.totals(read_bag(player)))
    local known = planner.totals(read_bag(player))
    for item in pairs(ranges) do known[item] = true end
    for part in text:gmatch("[^,]+") do
        part = part:match("^%s*(.-)%s*$")
        local name, amount = part:match("^(.-)%s+(%d[%d%s%-+]*)$")
        if not name then name = part:match("^(.-)%s+[oO][fF][fF]$") end
        local range = amount and keep_lists.parse_range(amount)
        if not name or amount and not range then
            local example = config.chat_prefix .. "keep arrow "
            return refuse(player, "Type " .. example .. "100 300, " .. example .. "100+ or " .. example .. "off.")
        end
        local item, problem = find_item(player, name, known, "You don't carry or keep")
        if not item then return refuse(player, problem) end
        ranges[item] = range
        done[#done + 1] = game.item_name(player.pawn, item) .. " " .. (range and keep_lists.format_range(range) or "off")
    end
    local ok, problem = keep_lists.save(path, ranges)
    if not ok then return refuse(player, "Could not save the keep list: " .. tostring(problem)) end
    if added then
        report_carried(player, added)
    else
        report(player, { style = "good", summary = table.concat(done, ", "), news = true })
    end
    reopen(player, "edit")
    reopen(player, "pick")
end

-- `text` is a list's number, or the start of its name.
function commands.use(player, text)
    local found
    for i, name in ipairs(LISTS) do
        local wanted = list_id(text)
        if text == tostring(i) or wanted ~= "" and list_id(name):sub(1, #wanted) == wanted then found = found or name end
    end
    if not found then
        local _, current = active_list(player)
        return refuse(player, "You use " .. current .. ". Type " .. config.chat_prefix .. "use and one of: "
            .. table.concat(LISTS, ", ") .. ".")
    end
    local ok, problem = keep_lists.write(active_path(player), list_id(found) .. "\n")
    if not ok then return refuse(player, "Could not switch the keep list: " .. tostring(problem)) end
    local keep = load_keep(player) or {}
    report(player, { style = "good", summary = found .. (next(keep) and ", " .. kinds(keep) or ", which is still empty") })
    reopen(player, "edit")
end

function commands.help(player)
    local keys, typed = {}, {}
    for i, entry in ipairs(KEYS) do keys[i] = config.keys[entry[1]] .. " " .. labels[entry[2]] end
    for command in pairs(commands) do typed[#typed + 1] = config.chat_prefix .. command end
    table.sort(typed)
    report(player, { style = "title", summary = "change them in data\\config.lua", block = true, sections = {
        { style = "ok", text = "Keys", items = keys }, { style = "ok", text = "Chat", items = typed } } })
end

local function gold_in(slots) return planner.totals(slots)[GOLD] or 0 end

-- The player's own chests: the personal tag and their name as a whole word. Returns nil after telling them why.
local function personal_chests(player)
    local tag, owner = config.personal_tag:lower(), " " .. player.name:lower() .. " "
    local chests = base_chests(player, function(chest)
        if kind(chest) ~= "personal" then return false end
        local name = chest.name:lower()
        local first, last = name:find(tag, 1, true)
        return (" " .. name:sub(1, first - 1) .. " " .. name:sub(last + 1) .. " "):find(owner, 1, true) ~= nil
    end)
    if not chests then return refuse(player, "You are not in your base.") end
    if #chests > 0 then return chests end
    refuse(player, "You have no personal chest here. Name a chest '" .. config.personal_tag .. " " .. player.name .. "'.")
end

local function move_gold(player, moves, unplaced, verb)
    local before = gold_in(game.bag(player))
    start(player.key, player.controller, moves, function()
        local moved = math.abs(gold_in(game.bag(player)) - before)
        local text = moved .. " gold " .. verb
        if unplaced then text = text .. ", no room for " .. unplaced end
        report(player, { style = unplaced and "missing" or "good", summary = text })
    end)
end

function commands.storegold(player)
    local chests = personal_chests(player)
    if not chests then return end
    local gold = {}
    for _, slot in ipairs(game.bag(player)) do
        if slot.item == GOLD then gold[#gold + 1] = slot end
    end
    if #gold == 0 then return refuse(player, "You carry no gold.") end
    local moves, left = planner.deposit(gold, chests, {}, function(item)
        return game.categories_of(player.pawn, item)
    end)
    move_gold(player, moves, left[GOLD], "stored")
end

function commands.takegold(player)
    local chests = personal_chests(player)
    if not chests then return end
    local stored = 0
    for _, chest in ipairs(chests) do stored = stored + gold_in(chest.slots) end
    if stored == 0 then return refuse(player, "Your personal chest holds no gold.") end
    local bag = game.bag(player)
    local moves, missing = planner.refill(bag, chests, { [GOLD] = gold_in(bag) + stored })
    move_gold(player, moves, missing[GOLD], "taken")
end

local function is_requester(chest) return kind(chest) == "requester" end

-- The container the player has open, or nil. Another PC sends its own as "#" and the container's id.
local function open_container(player, name)
    local sent = name:match("^#(%x+)$")
    if sent then return sent:upper() end
    if player.client and name == "" then return player.container end
    if name == "" then return game.open_container(player) end
end

-- The chest that is open, or the one called `name`, among those that `wanted` accepts. `tag` is what they need in
-- their name, if anything. Returns nil and the reason when there isn't exactly one.
local function find_chest(player, name, open, wanted, tag)
    local chests = base_chests(player, wanted)
    if not chests then return nil, "You are not in your base." end
    local found = {}
    for _, chest in ipairs(chests) do
        if open and chest.container == open or not open and name ~= "" and has_tag(chest.name, name) then
            found[#found + 1] = chest
        end
    end
    if #found == 1 then return found[1] end
    if open or name == "" then
        return nil, "Open a chest " .. (tag and "with " .. tag .. " in its name " or "") .. "first, or type "
            .. config.chat_prefix .. player.command .. " and part of its name."
    end
    return nil, #found .. (tag and " " .. tag or "") .. " chests here have '" .. name .. "' in their name."
end

local function find_requester(player, name, open)
    return find_chest(player, name, open, is_requester, config.requester_tag)
end

-- `subject` names the chest; it is nil for the player's own list.
local function show(player, subject, ranges, slots)
    local have = planner.totals(slots)
    local least, most = planner.limits(ranges)
    local missing, extra = planner.compare(have, least, most)
    local complete = {}
    for item in pairs(ranges) do
        if not missing[item] then complete[item] = math.min(have[item] or 0, most[item]) end
    end
    local sections = {}
    add_items(sections, "missing", "Missing", parts_of(player, missing, function(name, _, item)
        return name .. " " .. (have[item] or 0) .. "/" .. least[item]
    end))
    add_items(sections, "extra", "Extra", parts_of(player, extra, function(name, count) return name .. " +" .. count end))
    add_items(sections, "ok", "Complete", parts_of(player, complete, function(name, count, item)
        local range = ranges[item]
        return name .. " x" .. count .. (range.min ~= range.max and " (" .. keep_lists.format_range(range) .. ")" or "")
    end))
    local counts = {}
    for i, section in ipairs(sections) do counts[i] = #section.items .. " " .. section.text:lower() end
    local summary = #counts > 0 and table.concat(counts, ", ") or "the list is empty"
    if subject then summary = subject .. ", " .. summary end
    report(player, { style = "title", summary = summary, sections = sections, block = true, subject = subject })
end

function commands.mine(player)
    local keep = load_keep(player)
    if not keep then return refuse(player, "No keep list yet.") end
    show(player, nil, keep, read_bag(player))
end

local function show_requests(player, chest)
    local wanted = load_ranges(request_path(chest))
    if not wanted then return refuse(player, "'" .. chest.name .. "' has no request list yet.") end
    show(player, chest.name, wanted, chest.slots)
end

function commands.chest(player, name)
    local chest, problem = find_requester(player, name, open_container(player, name))
    if not chest then return refuse(player, problem) end
    show_requests(player, chest)
end

-- Shows a requester chest's list when one is named or open, and the player's keep list otherwise.
function commands.list(player, name)
    local open = open_container(player, name)
    if not open and name == "" then return commands.mine(player) end
    local chest, problem = find_requester(player, name, open)
    if chest then return show_requests(player, chest) end
    if not open then return refuse(player, problem) end
    commands.mine(player)
end

-- From now on the chest is kept stocked with what it holds now.
function commands.request(player, name)
    local chest, missing = find_requester(player, name, open_container(player, name))
    if not chest then return refuse(player, missing) end
    local wanted = planner.totals(chest.slots)
    local ok, problem = keep_lists.save(request_path(chest), planner.exactly(wanted))
    if not ok then return refuse(player, "Could not save the request list: " .. tostring(problem)) end
    local sections = {}
    add_items(sections, "ok", "Requesting", parts_of(player, wanted), true)
    report(player, { style = "good", summary = chest.name .. " saved with " .. kinds(wanted), sections = sections,
        news = true })
    reopen(player, "setup")
end

-- Adds the items the chest holds and its list doesn't have.
function commands.add(player, name)
    local chest, missing = find_requester(player, name, open_container(player, name))
    if not chest then return refuse(player, missing) end
    local ranges = load_ranges(request_path(chest)) or {}
    local added = add_new(ranges, planner.totals(chest.slots))
    local ok, problem = keep_lists.save(request_path(chest), ranges)
    if not ok then return refuse(player, "Could not save the request list: " .. tostring(problem)) end
    report_added(player, added, showing(player, "setup"), "the chest holds nothing new")
    reopen(player, "setup")
end

local function any() return true end

-- Changes the open chest's filter with `change(chest, items)`, where items is what it holds as { item = count }.
-- Reads the filter again later, because the game can refuse. `worked(chest, items)` tells if the change is there.
local function set_filter(player, name, change, worked, summary)
    local chest, problem = find_chest(player, name, open_container(player, name), any)
    if not chest then return refuse(player, problem) end
    local items = planner.totals(chest.slots)
    local sections = change(chest, items)
    if not sections then return refuse(player, "This chest is empty, so there is nothing to go by.") end
    start(player.key, player.controller, {}, function()
        if not game.open(chest) or not worked(chest, items) then
            return refuse(player, "The game did not change the filter.")
        end
        report(player, { style = "good", summary = summary(items),
            sections = not showing(player, "setup") and sections or nil })
        reopen(player, "setup")
    end)
end

local function type_texts(categories)
    local texts = {}
    for i, category in ipairs(categories) do texts[i] = stock.type_text(category) end
    return texts
end

local function sorted_keys(set)
    local keys = {}
    for key in pairs(set) do keys[#keys + 1] = key end
    table.sort(keys)
    return keys
end

function commands.onlyitems(player, name)
    set_filter(player, name, function(chest, items)
        if not next(items) then return nil end
        game.accept_items(player.controller, chest, sorted_keys(items))
        local sections = {}
        add_items(sections, "ok", "Accepts", parts_of(player, items, function(text) return text end), true)
        return sections
    end, function(chest, items)
        for item in pairs(items) do if not chest.allowed[item] then return false end end
        return chest.individual and kinds(chest.allowed) == kinds(items)
    end, function(items) return "accepts only " .. kinds(items) end)
end

function commands.onlytypes(player, name)
    local function categories(items)
        local found = {}
        for item in pairs(items) do
            for _, category in ipairs(game.categories_of(player.pawn, item)) do found[category] = true end
        end
        return found
    end
    set_filter(player, name, function(chest, items)
        local found = sorted_keys(categories(items))
        if #found == 0 then return nil end
        game.accept_categories(player.controller, chest, found)
        local sections = {}
        add_items(sections, "ok", "Accepts", type_texts(found), true)
        return sections
    end, function(chest, items)
        for category in pairs(categories(items)) do if chest.off[category] then return false end end
        return not chest.individual and next(chest.off) ~= nil
    end, function(items) return "accepts only " .. table.concat(type_texts(sorted_keys(categories(items))), ", ") end)
end

function commands.acceptall(player, name)
    set_filter(player, name, function(chest)
        game.accept_everything(player.controller, chest)
        return {}
    end, function(chest) return not chest.individual and next(chest.off) == nil end,
        function() return "the chest accepts everything" end)
end

-- The chest's new name: the tag and what it holds. An empty chest keeps its own text.
local function suggest_name(player, chest, tag)
    local longest = game.longest_name(player.pawn) - #tag - 1
    local text = stock.describe(planner.totals(chest.slots), function(item) return game.item_name(player.pawn, item) end,
        function(item)
            local category = game.categories_of(player.pawn, item)[1]
            return category and stock.type_text(category)
        end, longest) or stock.cut(stock.without_tags(chest.name, TAGS), longest)
    return text == "" and tag or tag .. " " .. text
end

local function name_chest(player, name, tag)
    local chest, problem = find_chest(player, name, open_container(player, name), any)
    if not chest then return refuse(player, problem) end
    local wanted = suggest_name(player, chest, tag)
    game.rename(player.controller, chest, wanted)
    start(player.key, player.controller, {}, function()
        if game.name_of(player.pawn, chest) ~= wanted then return refuse(player, "The game did not change the name.") end
        report(player, { style = "good", summary = "the chest is now '" .. wanted .. "'" })
        reopen(player, "setup")
    end)
end

function commands.storage(player, name) name_chest(player, name, config.storage_tag) end
function commands.input(player, name) name_chest(player, name, config.input_tag) end
function commands.requester(player, name) name_chest(player, name, config.requester_tag) end

-- The player's bases as { id, name, here }. The names come from the Travel mod when it is installed.
local function named_bases(player)
    local bases, here, named = game.own_bases(player), game.base_of(player), {}
    for id, name in (keep_lists.read(TRAVEL_NAMES) or ""):gmatch("(%x+)%s*=%s*([^\r\n]+)") do named[id] = name end
    for i, base in ipairs(bases) do
        base.here = base.id == here
        base.name = named[base.id] or base.name ~= "" and base.name or "Base " .. i
    end
    return bases
end

local function label_of(chest)
    local name = stock.without_tags(chest.name, TAGS)
    return name ~= "" and name or chest.name ~= "" and chest.name or "unnamed chest"
end

local function stock_totals(found)
    local totals = {}
    for item, entry in pairs(found) do totals[item] = entry.total end
    return totals
end

local function below(totals, amounts)
    return function(name, _, item) return name .. " " .. (totals[item] or 0) .. "/" .. amounts[item] end
end

local function tell_stock(player, base, name)
    local chests = chests_in(player, base, is_storage)
    local totals, amounts = stock_totals(stock.where(chests, label_of)), load_amounts(amounts_path(base))
    local sections = {}
    add_items(sections, "missing", "Low", parts_of(player, (planner.compare(totals, amounts)), below(totals, amounts)))
    add_items(sections, "ok", "In storage", parts_of(player, totals))
    report(player, { style = "title", summary = kinds(totals) .. " in " .. #chests .. " " .. config.storage_tag .. " chests",
        sections = sections, block = true, subject = name })
end

function commands.stock(player)
    local base = game.base_of(player)
    if not base then return refuse(player, "You are not in your base. Type " .. config.chat_prefix .. "stockof to see your bases.") end
    tell_stock(player, base)
end

-- `text` is a base's number in the list of bases.
function commands.stockof(player, text)
    local bases, names = named_bases(player), {}
    for i, base in ipairs(bases) do names[i] = i .. " " .. base.name end
    local base = bases[tonumber(text) or 0]
    if not base then
        return refuse(player, "Type " .. config.chat_prefix .. "stockof and a number: " .. table.concat(names, ", ") .. ".")
    end
    if player.panel and showing(player, "stock") then return PANELS.stock.open(player, player.panel, base.id) end
    tell_stock(player, base.id, base.name)
end

-- Looks in every base. Places in another base start with its name.
function commands.find(player, text)
    if text == "" then return refuse(player, "Type " .. config.chat_prefix .. "find and part of an item's name.") end
    local chests = {}
    for _, base in ipairs(named_bases(player)) do
        for _, chest in ipairs(chests_in(player, base.id, any)) do
            chest.label = (base.here and "" or base.name .. ": ") .. label_of(chest)
            chests[#chests + 1] = chest
        end
    end
    local sections = {}
    for item, entry in pairs(stock.where(chests, function(chest) return chest.label end)) do
        local name = game.item_name(player.pawn, item)
        if name:lower():find(text:lower(), 1, true) then
            local places = {}
            for i, place in ipairs(entry.places) do places[i] = place.count .. " in " .. place.name end
            sections[#sections + 1] = { style = "ok", text = name .. " x" .. entry.total, items = places }
        end
    end
    if #sections == 0 then return refuse(player, "No chest in your bases holds '" .. text .. "'.") end
    table.sort(sections, function(a, b) return a.text < b.text end)
    local more = #sections - MOST_FOUND
    for _ = 1, more do table.remove(sections) end
    report(player, { style = "title", summary = #sections .. " found", sections = sections, block = true,
        subject = text .. (more > 0 and " (" .. more .. " more)" or "") })
end

-- Changes one item's amount in a file. `text` is "wood 200" or "wood off", and `known` has the items it can name.
-- Returns the item and its amount, or nil after telling the player why not.
local function change_amount(player, text, path, known, missing)
    local name, amount = text:match("^(.-)%s+(%d+)$")
    if not name then name = text:match("^(.-)%s+[oO][fF][fF]$") end
    if not name or amount and #amount > 9 then
        local example = config.chat_prefix .. player.command .. " " .. (player.command == "feed" and "berries " or "wood ")
        return refuse(player, "Type " .. example .. "200 or " .. example .. "off.")
    end
    local amounts = load_amounts(path)
    for item in pairs(amounts) do known[item] = known[item] or true end
    local item, problem = find_item(player, name, known, missing)
    if not item then return refuse(player, problem) end
    amount = math.tointeger(tonumber(amount or 0))
    amounts[item] = amount > 0 and amount or nil
    local ok, trouble = keep_lists.save(path, planner.exactly(amounts))
    if not ok then return refuse(player, "Could not save the amount: " .. tostring(trouble)) end
    return item, amount
end

function commands.warn(player, text)
    local base = game.base_of(player)
    if not base then return refuse(player, "You are not in your base.") end
    local item, amount = change_amount(player, text, amounts_path(base),
        stock.where(chests_in(player, base, is_storage), label_of), "No " .. config.storage_tag .. " chest here holds")
    if not item then return end
    report(player, { style = "good", summary = game.item_name(player.pawn, item)
        .. (amount > 0 and " warns below " .. amount or " doesn't warn any more") })
    reopen(player, "stock")
end

local function is_food(player, item)
    for _, category in ipairs(game.categories_of(player.pawn, item)) do
        if FOOD[category] then return true end
    end
    return false
end

-- The opened feed boxes of a base.
local function feed_boxes_in(player, base)
    local found = {}
    for _, box in ipairs(game.feed_boxes(player.pawn)) do
        if box.base == base and game.open(box) then found[#found + 1] = box end
    end
    return found
end

-- The food in a base's storage and feed boxes as two { item = count }.
local function food_in(player, base)
    local stored = stock_totals(stock.where(chests_in(player, base, is_storage), label_of))
    local boxes = feed_boxes_in(player, base)
    for item in pairs(stored) do if not is_food(player, item) then stored[item] = nil end end
    return stored, stock_totals(stock.where(boxes, label_of)), #boxes
end

-- Without text, tells what the feed boxes are kept at.
function commands.feed(player, text)
    local base = game.base_of(player)
    if not base then return refuse(player, "You are not in your base.") end
    if text == "" then
        local sections, amounts = {}, load_amounts(feed_path(base))
        local _, boxed, count = food_in(player, base)
        add_items(sections, "ok", "In each box", parts_of(player, amounts))
        add_items(sections, "ok", "In all boxes", parts_of(player, boxed))
        return report(player, { style = "title", summary = count .. " feed boxes", sections = sections, block = true })
    end
    local item, amount = change_amount(player, text, feed_path(base), (food_in(player, base)),
        "No " .. config.storage_tag .. " chest here holds food called")
    if not item then return end
    report(player, { style = "good", summary = amount > 0 and amount .. " " .. game.item_name(player.pawn, item) .. " in each feed box"
        or game.item_name(player.pawn, item) .. " doesn't go to feed boxes any more" })
    reopen(player, "feed")
end

function commands.auto(player, text)
    local on = not restocks_at_home(player)
    if text:lower() == "on" or text:lower() == "off" then on = text:lower() == "on" end
    local ok, problem = keep_lists.write(auto_path(player), on and "on\n" or "off\n")
    if not ok then return refuse(player, "Could not save it: " .. tostring(problem)) end
    report(player, { style = "good", summary = on and "on" or "off" })
    reopen(player, "edit")
end

-- Each round plans again with what the game really did, and uses the slots the round before made free.
function commands.tidy(player)
    local first
    local function round(number)
        local chests = base_chests(player, is_storage)
        if not chests then return refuse(player, "You are not in your base.") end
        local held = {}
        for _, chest in ipairs(chests) do held[chest.key] = planner.totals(chest.slots) end
        first = first or held
        local moves, stuck = planner.tidy(chests, function(item) return game.categories_of(player.pawn, item) end)
        if #moves > 0 and number <= TIDY_ROUNDS then
            return start(player.key, player.controller, moves, function() round(number + 1) end)
        end
        local moved, sections = 0, {}
        for key, counts in pairs(first) do
            for item, count in pairs(counts) do moved = moved + math.max(0, count - (held[key] and held[key][item] or 0)) end
        end
        add_items(sections, "missing", "No chest for", parts_of(player, stuck))
        report(player, { style = "good", summary = moved > 0 and moved .. " items moved to a better chest"
            or #moves > 0 and "the game did not move anything" or "everything is in the best chest already", sections = sections })
        reopen(player, "stock")
    end
    round(1)
end

-- Reports what the mod sees. Moves nothing.
function commands.check(player)
    local chests = base_chests(player, function() return true end)
    if not chests then return refuse(player, "You are not in your base.") end
    local targets, seen = {}, { storage = 0, input = 0, requester = 0, personal = 0 }
    for _, chest in ipairs(chests) do
        local role = kind(chest)
        if role then seen[role] = seen[role] + 1 end
        if role == "storage" then targets[#targets + 1] = chest end
        if role == "requester" then
            local wanted = load_ranges(request_path(chest))
            wanted = wanted and planner.limits(wanted)
            game.log("'" .. chest.name .. "' requests: " .. (wanted and table.concat(parts_of(player, wanted), ", ") or "no list yet"))
        end
        local filter = {}
        for name in pairs(chest.individual and chest.allowed or chest.off) do filter[#filter + 1] = name end
        table.sort(filter)
        game.log(string.format("chest '%s' slots=%d %s=[%s] holds: %s", chest.name, #chest.slots,
            chest.individual and "only" or "blocked", table.concat(filter, ","), table.concat(parts_of(player, planner.totals(chest.slots)), ", ")))
    end
    local _, most = planner.limits(load_keep(player) or {})
    local moves, left = planner.deposit(read_bag(player), targets, most, function(item)
        local categories = game.categories_of(player.pawn, item)
        game.log(item .. " is in filter category [" .. table.concat(categories, ",") .. "]")
        return categories
    end)
    for _, move in ipairs(moves) do
        game.log(string.format("would move %s x%d to '%s'", move.item, move.count, move.chest.name))
    end
    local sections = {}
    add_items(sections, "missing", "No chest for", parts_of(player, left))
    report(player, { style = "title", sections = sections, summary = string.format(
        "%d chests (%d storage, %d input, %d requester, %d personal), deposit would make %d moves",
        #chests, seen.storage, seen.input, seen.requester, seen.personal, #moves) })
end

local function queue_sweep(player)
    waiting = {}
    for _, chest in ipairs(game.chests(player.pawn)) do
        local role = kind(chest)
        if (role == "input" or role == "requester") and tick >= (paused_until[chest.key] or 0) then
            waiting[#waiting + 1] = chest
        end
    end
    local amounts = {}
    for _, box in ipairs(game.feed_boxes(player.pawn)) do
        amounts[box.base] = amounts[box.base] or load_amounts(feed_path(box.base))
        if next(amounts[box.base]) and tick >= (paused_until[box.key] or 0) then waiting[#waiting + 1] = box end
    end
    local bases = {}
    for _, machine in ipairs(config.empty_machines and game.machines(player.pawn) or {}) do
        if tick >= (paused_until[machine.key] or 0) then
            if not bases[machine.base] then
                bases[machine.base] = { base = machine.base, machines = {} }
                waiting[#waiting + 1] = bases[machine.base]
            end
            table.insert(bases[machine.base].machines, machine)
        end
    end
end

-- What to keep in a feed box: the base's amounts of the food its filter accepts.
local function wanted_in_box(player, box)
    local wanted = load_amounts(feed_path(box.base))
    for item in pairs(wanted) do
        if not planner.accepts(box, item, game.categories_of(player.pawn, item)) then wanted[item] = nil end
    end
    return planner.exactly(wanted)
end

local function storage_near(player, chest)
    local storage = {}
    for _, other in ipairs(game.chests(player.pawn)) do
        if other.base == chest.base and is_storage(other) and not game.locked_for(other, player)
            and game.open(other) then
            storage[#storage + 1] = other
        end
    end
    return storage
end

-- True when the chest has too much of something and that did not change since the last sweep.
-- The wait gives a player time to add items and then save the new list.
local function has_settled_extra(chest, least, most)
    local _, extra = planner.compare(planner.totals(chest.slots), least, most)
    local parts = {}
    for item, count in pairs(extra) do parts[#parts + 1] = item .. "=" .. count end
    table.sort(parts)
    local now = table.concat(parts, ",")
    local settled = now ~= "" and now == last_extra[chest.key]
    last_extra[chest.key] = now
    return settled
end

-- Moves what the machines of a base made to its storage.
local function empty_machines(player, group)
    local products, before = {}, {}
    for _, machine in ipairs(group.machines) do
        if game.open_machine(machine) then
            before[machine] = sum(machine.slots)
            for _, slot in ipairs(machine.slots) do
                slot.machine = machine
                products[#products + 1] = slot
            end
        end
    end
    if not next(planner.totals(products)) then return end
    local moves = planner.deposit(products, storage_near(player, group), {}, function(item)
        return game.categories_of(player.pawn, item)
    end)
    if #moves == 0 then return end
    start(AUTOMATION, player.controller, moves, function()
        local checked = {}
        for _, move in ipairs(moves) do
            local machine = move.from.machine
            if not checked[machine] then
                checked[machine] = true
                local left = game.open_machine(machine) and sum(machine.slots) or 0
                refusals[machine.key] = left >= before[machine] and (refusals[machine.key] or 0) + 1 or nil
                if refusals[machine.key] == MACHINE_TRIES then
                    refusals[machine.key], paused_until[machine.key] = nil, tick + PAUSE_TICKS
                    game.log(string.format("a machine (%s) keeps its %s (%d before, %d after); trying again later",
                        machine.class, move.item, before[machine], left))
                end
            end
        end
    end)
end

-- Plans one chest at a time, so each plan sees the result of the previous one.
local function serve(player, chest)
    if chest.machines then return empty_machines(player, chest) end
    if game.locked_for(chest, player) or not game.open(chest) then return end
    local requester = not chest.feed and kind(chest) == "requester"
    local wanted = {}
    if requester then wanted = load_ranges(request_path(chest)) end
    if chest.feed then wanted = wanted_in_box(player, chest) end
    if not wanted then return end
    local least, most = planner.limits(wanted)
    local before, moves = sum(chest.slots), {}
    if not requester and not chest.feed and before == 0 then return end
    local storage = storage_near(player, chest)
    local emptying = not chest.feed and (not requester or has_settled_extra(chest, least, most))
    if emptying then
        moves = planner.deposit(chest.slots, storage, most, function(item)
            return game.categories_of(player.pawn, item)
        end)
    end
    if (requester or chest.feed) and #moves == 0 then
        emptying = false
        moves = planner.refill(chest.slots, storage, least)
    end
    if #moves == 0 then return end
    if requester and game.open_container(player) == chest.container then return end
    start(AUTOMATION, player.controller, moves, function()
        if not game.open(chest) or sum(chest.slots) == before then
            paused_until[chest.key] = tick + PAUSE_TICKS
            game.log("'" .. (chest.feed and "feed box" or chest.name) .. "' did not change; trying again later")
        elseif requester and emptying then
            waiting[#waiting + 1] = chest    -- its missing items may fit now
        end
    end)
end

local function send(controller, text) outbox[#outbox + 1] = { controller = controller, text = text } end

-- Tells the host about changes to a keep list, { item = range, or false to remove it }, in as few chat lines as fit.
local function send_ranges(controller, changes, id)
    local items, line = {}, nil
    local start_of_line = config.chat_prefix .. "keep " .. (id ~= list_id(LISTS[1]) and "@" .. id .. " " or "")
    for item in pairs(changes) do items[#items + 1] = item end
    table.sort(items)
    for _, item in ipairs(items) do
        local part = "#" .. item .. " " .. (changes[item] and keep_lists.format_range(changes[item]) or "off")
        if line and #line + #part + 2 > LONGEST_CHAT_LINE then
            send(controller, line)
            line = nil
        end
        line = line and line .. ", " .. part or start_of_line .. part
    end
    if line then send(controller, line) end
end

-- Saves changed rows of a keep list or a request list. Also returns the changes as { item = range or false }.
local function save_ranges(path, rows)
    local ranges, changes = load_ranges(path) or {}, {}
    for _, row in ipairs(rows) do
        local range = not row.dropped and { min = row.min, max = row.max } or nil
        ranges[row.item], changes[row.item] = range, range or false
    end
    local ok, problem = keep_lists.save(path, ranges)
    return ok, problem, changes
end

local function save_amounts(path, rows)
    local amounts = planner.limits(load_ranges(path) or {})
    for _, row in ipairs(rows) do amounts[row.item] = row.warn end
    return keep_lists.save(path, planner.exactly(amounts))
end

local function save_edits()
    if not side or not next(side.changed) then return end
    local rows = {}
    for index in pairs(side.changed) do rows[#rows + 1] = side.rows[index] end
    side.changed = {}
    ui.clear(side.window)
    if side.linked then
        return game.send_to_host(side.controller, wire.encode({ type = "save", kind = side.kind, rows = rows }))
    end
    local ok, problem, changes = PANELS[side.kind].save(side.path, rows)
    if ok and side.remote then send_ranges(side.controller, changes, side.list) end
    if not ok then return ui.add(side.window, "Could not save: " .. tostring(problem), "problem") end
    ui.add(side.window, "Saved", "good")
end

-- 1 when there is too little, 2 when there is too much, 3 when the amount is fine.
local function rank(row)
    return row.have < (row.min or row.warn or 0) and 1 or row.max and row.have > row.max and 2 or 3
end

local function sorted_rows(rows)
    table.sort(rows, function(a, b)
        if rank(a) ~= rank(b) then return rank(a) < rank(b) end
        return a.name < b.name
    end)
    return rows
end

local function range_rows(player, ranges, have)
    local rows = {}
    for item, range in pairs(ranges) do
        rows[#rows + 1] = { item = item, name = game.item_name(player.pawn, item), have = have[item] or 0,
            min = range.min, max = range.max }
    end
    return sorted_rows(rows)
end

-- details: { path, list, container, base }, for the panels that need them.
local function show_panel(player, kind, window, content, details)
    if player.client then
        views[player.key] = { kind = kind, window = window, path = details.path, base = details.base }
        return send_to_player(player, { type = "open", kind = kind, window = window, content = content,
            container = details.container, again = player.again == true })
    end
    side = { kind = kind, window = window, key = player.key, controller = player.controller, remote = player.remote,
        rows = content.rows or {}, changed = {}, live = true, path = details.path, list = details.list,
        container = details.container, base = details.base }
    ui.open_panel(window, content)
end

local function open_keep_list(player, window)
    local id, name = active_list(player)
    local rows = range_rows(player, load_keep(player) or {}, planner.totals(read_bag(player)))
    local lines = {}
    if #LISTS > 1 then
        lines[1] = { buttons = {} }
        for i, other in ipairs(LISTS) do
            lines[1].buttons[i] = { command = "use", arg = i, text = other, active = other == name }
        end
    end
    lines[#lines + 1] = { style = "text", text = #rows > 0
        and "Auto-refill goes up to Min. Auto-deposit stores what is above Max."
        or "This list is empty. Click Add items to fill it." }
    local auto = restocks_at_home(player)
    lines[#lines + 1] = { buttons = { { command = "auto", active = auto and not player.remote,
        text = labels.auto .. ": " .. (player.remote and "switch" or auto and "on" or "off") } } }
    show_panel(player, "edit", window, {
        title = labels.edit .. ": " .. name,
        buttons = { { command = "pick" }, { command = "close" } },
        lines = lines, layout = "range", rows = rows,
    }, { path = keep_path(player), list = id })
end

-- What the player carries that is not in their keep list yet, to add one by one.
local function open_picker(player, window)
    local id, name = active_list(player)
    local keep, rows = load_ranges(keep_path(player)) or {}, {}
    for item, count in pairs(planner.totals(read_bag(player))) do
        if not keep[item] then rows[#rows + 1] = { item = item, name = game.item_name(player.pawn, item), have = count } end
    end
    show_panel(player, "pick", window, { title = labels.pick .. ": " .. name,
        buttons = { { command = "keep", text = "Add all of these" }, { command = "edit", text = "Back to the list" } },
        lines = { { style = "text", text = #rows == 0 and "Everything you carry is in the list already."
            or "Add puts an item in the list with the amount you carry. Click it again to take it back." } },
        layout = "pick", rows = sorted_rows(rows), search = #rows > 0, headings = { min = "In the list" } }, { path = keep_path(player), list = id })
end

-- The [R] chest's own list. Returns the lines above its rows.
local function request_lines(rows)
    local r, s = config.requester_tag, config.storage_tag
    return { style = "title", text = "What this " .. r .. " chest keeps in stock" },
        { buttons = { { command = "add", text = "Add what it holds" }, { command = "request", text = "Replace with what it holds" } } },
        { style = "text", text = rows and #rows == 0 and "Its list is empty. Put items in it and click Add what it holds."
            or "It is filled from " .. s .. " up to Min. What is above Max goes back to " .. s .. "." }
end

local function filter_text(chest)
    if chest.individual then return "only " .. kinds(chest.allowed) end
    local off = sorted_keys(chest.off)
    if #off == 0 then return "everything" end
    return #off > 4 and "everything except " .. #off .. " types" or "everything except " .. table.concat(type_texts(off), ", ")
end

-- Tells if the open chest is an [R] chest. Another PC may not know a chest's name, which gives nil.
local function is_open_requester(player, container)
    for _, chest in ipairs(game.chests(player.pawn)) do
        if game.container_of(chest) == container and chest.name ~= "" then return is_requester(chest) end
    end
end

-- A PC that gets no answers from the host's mod can't show lists or suggest names, so there the panel only has buttons.
local function open_setup(player, window)
    local container = open_container(player, "")
    local chest, problem
    if not player.remote then
        chest, problem = find_chest(player, "", container, any)
        if not chest then return add_text(player, window, container and problem or "Could not tell which chest is open.", "problem") end
    end
    local names, rows = {}, nil
    for i, tag in ipairs({ config.storage_tag, config.input_tag, config.requester_tag }) do
        names[i] = { command = NAMES_A_CHEST[i], text = chest and stock.cut(suggest_name(player, chest, tag), LONGEST_BUTTON) }
    end
    local lines = {
        { style = "title", text = "Name" .. (chest and ": " .. (chest.name ~= "" and chest.name or "none") or "") },
        { buttons = names },
        { style = "text", text = config.storage_tag .. " stores items. " .. config.input_tag .. " is emptied into "
            .. config.storage_tag .. ". " .. config.requester_tag .. " is kept in stock from " .. config.storage_tag .. "." },
        { style = "title", text = "Filter" .. (chest and ": accepts " .. filter_text(chest) or "") },
        { buttons = { { command = "onlyitems" }, { command = "onlytypes" }, { command = "acceptall" } } },
    }
    local requester
    if chest then requester = is_requester(chest) else requester = is_open_requester(player, container) ~= false end
    if requester then
        rows = chest and range_rows(player, load_ranges(request_path(chest)) or {}, planner.totals(chest.slots))
        for _, line in ipairs({ request_lines(rows) }) do lines[#lines + 1] = line end
        if player.remote then table.insert(lines[#lines - 1].buttons, { command = "chest" }) end
    end
    show_panel(player, "setup", window, { title = labels.setup, buttons = { { command = "close" } }, lines = lines,
        layout = "range", rows = rows, headings = { have = "It holds" } },
        { path = chest and request_path(chest), container = container })
end

-- Without `base`, shows the base the player is in, or their first one.
local function open_stock(player, window, base)
    local bases, current = named_bases(player), nil
    for _, entry in ipairs(bases) do
        if entry.id == base or not base and entry.here then current = entry end
    end
    current = current or bases[1]
    if not current then return add_text(player, window, "You have no base.", "problem") end
    local chests, rows, lines = chests_in(player, current.id, is_storage), {}, {}
    local found, amounts = stock.where(chests, label_of), load_amounts(amounts_path(current.id))
    for item in pairs(amounts) do found[item] = found[item] or { total = 0, places = {} } end
    for item, entry in pairs(found) do
        local places = {}
        for i, place in ipairs(entry.places) do places[i] = place.name end
        rows[#rows + 1] = { item = item, name = game.item_name(player.pawn, item), have = entry.total,
            where = table.concat(places, ", "), warn = amounts[item] }
    end
    for i, entry in ipairs(#bases > 1 and bases or {}) do
        if i % BASES_IN_A_LINE == 1 then lines[#lines + 1] = { buttons = {} } end
        table.insert(lines[#lines].buttons, { command = "stockof", arg = i, active = entry == current,
            text = stock.cut(entry.name, LONGEST_BASE_BUTTON) })
    end
    if current.here then lines[#lines + 1] = { buttons = { { command = "tidy" }, { command = "feed" } } } end
    lines[#lines + 1] = { style = "text", text = #rows .. " kinds of items in " .. #chests .. " " .. config.storage_tag
        .. " chests. A message tells you when one drops below its Warn below amount." }
    show_panel(player, "stock", window, { title = labels.stock .. ": " .. current.name, buttons = { { command = "close" } },
        lines = lines, layout = "stock", rows = sorted_rows(rows), search = true, headings = { have = "Total" } },
        { path = amounts_path(current.id), base = current.id })
end

local function open_feed(player, window)
    local base = game.base_of(player)
    if not base then return add_text(player, window, "You are not in your base.", "problem") end
    local stored, boxed, count = food_in(player, base)
    local amounts, rows, seen = load_amounts(feed_path(base)), {}, {}
    for _, counts in ipairs({ stored, boxed, amounts }) do
        for item in pairs(counts) do
            if not seen[item] then
                seen[item] = true
                rows[#rows + 1] = { item = item, name = game.item_name(player.pawn, item), have = boxed[item] or 0,
                    where = (stored[item] or 0) .. " in " .. config.storage_tag .. " chests", warn = amounts[item] }
            end
        end
    end
    show_panel(player, "feed", window, { title = labels.feed, buttons = { { command = "close" } }, lines = {
        { style = "text", text = count .. " feed boxes in this base. Each one is filled from the " .. config.storage_tag
            .. " chests up to In each box. Nothing is taken out of them." },
    }, layout = "stock", rows = sorted_rows(rows), search = true, headings = { have = "In boxes", where = "In storage", warn = "In each box" } },
        { path = feed_path(base), base = base })
end

local function count_chest(player)
    for _, chest in ipairs(game.chests(player.pawn)) do
        if game.container_of(chest) == side.container then
            return game.open(chest) and planner.totals(chest.slots) or nil
        end
    end
end

local function count_bag(player) return planner.totals(read_bag(player)) end

PANELS.edit = { open = open_keep_list, save = save_ranges, count = count_bag }
PANELS.pick = { open = open_picker, save = save_ranges, count = count_bag }
PANELS.setup = { open = open_setup, save = save_ranges, count = count_chest }
PANELS.stock = { open = open_stock, save = save_amounts, host_only = true }
PANELS.feed = { open = open_feed, save = save_amounts, host_only = true }

-- Updates the counts. Rows keep their place, so a button never moves away from the mouse.
local function update_panel()
    if side.kind == "setup" and ui.panel_container() ~= side.container then    -- closed, or another chest is open now
        side.live = false
        return ui.close_panel()
    end
    local count = PANELS[side.kind].count
    if not count or #side.rows == 0 then return end
    local player = game.valid(side.controller) and game.player(side.controller)
    if not player then
        side.live = false
        return
    end
    local have, changed = count(player), {}
    for index, row in ipairs(have and side.rows or {}) do
        local now = have[row.item] or 0
        if now ~= row.have then row.have, changed[index] = now, row end
    end
    if next(changed) then side.live = ui.show_rows(changed) end
end

local function on_row(action, index)
    local row = side and side.rows[index]
    if not row or action == "pick" and row.have == 0 then return end
    planner.edit(row, action)
    side.changed[index], side.due = true, tick + SAVE_EDITS_TICKS
    ui.show_rows({ [index] = row })
end

-- Restocks the players who want it when they come home: from another base, or after a while outside.
local function check_arrivals(host)
    for _, controller in ipairs(game.controllers(host)) do
        local player = game.player(controller)
        if player then
            local base = game.base_of(player)
            local visit = visits[player.key]
            if not visit then
                visit = { base = base, left = not base and tick or nil }
                visits[player.key] = visit
            end
            if not base then
                visit.left, visit.due = visit.left or tick, nil
            else
                if base ~= visit.base or visit.left and tick - visit.left >= AWAY_TICKS then visit.due = tick + ARRIVE_TICKS end
                visit.base, visit.left = base, nil
                if visit.due and tick >= visit.due and not jobs[player.key] then
                    visit.due = nil
                    if restocks_at_home(player) and load_keep(player) then
                        player.command, player.automatic = "restock", true
                        commands.restock(player)
                    end
                end
            end
        end
    end
end

-- Tells the host when the stock of a base drops below an amount, once until it recovers.
local function check_stock(player)
    local by_base = {}
    for _, chest in ipairs(game.chests(player.pawn)) do
        if is_storage(chest) and not game.locked_for(chest, player) then
            by_base[chest.base] = by_base[chest.base] or {}
            table.insert(by_base[chest.base], chest)
        end
    end
    for base, chests in pairs(by_base) do
        local amounts, readable = load_amounts(amounts_path(base)), true
        for _, chest in ipairs(next(amounts) and chests or {}) do readable = readable and game.open(chest) end
        if next(amounts) and readable then
            local totals = stock_totals(stock.where(chests, function() return "" end))
            local missing, news = planner.compare(totals, amounts), {}
            for item, count in pairs(missing) do
                if not (warned[base] and warned[base][item]) then news[item] = count end
            end
            warned[base] = missing
            if next(news) then
                player.command = "warn"
                report(player, { style = "missing", summary = table.concat(parts_of(player, news, below(totals, amounts)), ", ")
                    .. (base ~= game.base_of(player) and " in another base" or "") })
            end
        end
    end
end

-- A player on another PC keeps a copy of their lists there, because the panel can't read the host's files.
-- The whole list is sent each time, so the two copies match again if they differed.
local function update_remote_keep(player)
    local id = active_list(player)
    local ranges = load_ranges(keep_path(player)) or {}
    local added = add_new(ranges, planner.totals(read_bag(player)))
    local ok, problem = keep_lists.save(keep_path(player), ranges)
    if not ok then return refuse(player, "Could not save the keep list: " .. tostring(problem)) end
    send_ranges(player.controller, ranges, id)
    report_carried(player, added)
    reopen(player, "edit")
    reopen(player, "pick")
end

local function use_remote_list(player, text)
    commands.use(player, text)
    send(player.controller, config.chat_prefix .. "use " .. active_list(player))
end

-- What another PC does itself. It sends every other command to the host.
local ON_OTHER_PC = { keep = update_remote_keep, use = use_remote_list, help = commands.help }

-- Asks the host's mod to run a command and to show the answer on this PC.
local function ask_host(player, request)
    local command = request.command
    local container = (PANELS[command] or sends_open_chest[command]) and game.open_container(player) or nil
    game.send_to_host(player.controller, wire.encode({ type = "run", command = command, window = request.panel,
        name = request.name, container = container }))
end

local function handle(request)
    local controller, command = request.controller or game.local_controller(), request.command
    if request.key and config.buttons.enabled then request.panel = ui.visible_window() end
    if not game.valid(controller) then return end
    local player = game.player(controller)
    if not player then return end
    player.panel, player.command, player.remote = request.panel, command, not game.is_host(controller)
    player.client, player.container = request.client, request.container
    if not player.client then save_edits() end
    local view = request.panel and PANELS[command]
    if view and not player.client and showing(player, command) and side.window == request.panel then return ui.close_panel() end
    if is_linked(player) and command ~= "help" then return ask_host(player, request) end
    if player.remote and request.panel and hello.problem then ui.add(request.panel, hello.problem, "extra") end
    if view and not (player.remote and view.host_only) then
        local ok, problem = pcall(view.open, player, request.panel)
        if not ok then add_text(player, request.panel, tostring(problem), "problem") end
        return
    end
    if player.remote and not ON_OTHER_PC[command] then
        local open = sends_open_chest[command] and game.open_container(player)
        if request.panel then ui.add(request.panel, "Sent to the host. The answer is in the chat.", "text") end
        return send(controller, config.chat_prefix .. command .. (open and " #" .. open or ""))
    end
    if jobs[player.key] then return refuse(player, "Still working on the last request.") end
    local run = player.remote and ON_OTHER_PC[command] or commands[command]
    local ok, problem = pcall(run, player, request.name or "")
    if not ok then refuse(player, "Error: " .. tostring(problem)) end
end

-- The rows another PC sent, without anything a list file can't hold.
local function checked_rows(rows)
    local function amount(value, least) return math.type(value) == "integer" and value >= least and value or nil end
    local good = {}
    for _, row in ipairs(type(rows) == "table" and rows or {}) do
        local item = type(row) == "table" and type(row.item) == "string" and row.item:match("^[%w_]+$")
        local min = item and amount(row.min, 0)
        local max = min and amount(row.max, min)
        if item then
            good[#good + 1] = { item = item, min = min or 0, max = max, dropped = row.dropped == true, warn = amount(row.warn, 1) }
        end
    end
    return good
end

local function text_or_nil(value) return type(value) == "string" and value or nil end

-- Answers a player's mod, and tells both players when the versions differ.
local function greet(controller, version)
    local player = game.player(controller)
    if not player then return end    -- still joining, and their mod asks again
    game.send_to_player(controller, wire.encode({ type = "hello", version = VERSION }))
    if version == VERSION or told_version[player.key] == (version or "") then return end
    told_version[player.key] = version or ""
    local theirs = version or "an older version"
    local advice = SAME_VERSION
    if not version or is_newer(ALL_MODS_SINCE, version) then
        advice = "Update can't add the new mods. Download " .. VERSION .. " from github.com/Henauxg/palworld-mods and run its install.cmd."
    end
    game.tell(player, "You have Stash " .. theirs .. " and the host has " .. VERSION .. ". " .. advice)
    local host = game.player(game.local_controller())
    if host then game.tell(host, player.name .. " has Stash " .. theirs .. " and you have " .. VERSION .. ". " .. SAME_VERSION) end
end

-- On the host: what the mod on another PC asks.
local function answer_client(controller, message)
    if message.type == "hello" then
        return greet(controller, text_or_nil(message.version))
    elseif message.type == "run" then
        local command = text_or_nil(message.command)
        if not (command and (commands[command] or PANELS[command])) then return end
        handle({ command = command, controller = controller, panel = text_or_nil(message.window),
            name = text_or_nil(message.name), container = text_or_nil(message.container), client = true })
    elseif message.type == "save" then
        local player = game.player(controller)
        local view = player and views[player.key]
        if not view or view.kind ~= message.kind then return end
        player.client = true
        local ok, problem = PANELS[view.kind].save(view.path, checked_rows(message.rows))
        add_text(player, view.window, ok and "Saved" or "Could not save: " .. tostring(problem), ok and "good" or "problem")
    end
end

-- On a PC that joined: what the host's mod wants shown.
local function show_from_host(controller, message)
    if message.type == "hello" then
        if message.version ~= VERSION then
            hello.problem = "The host has Stash " .. (text_or_nil(message.version) or "an older version") .. " and you have "
                .. VERSION .. ". " .. SAME_VERSION
            return game.log(hello.problem)
        end
        if not hello.answered then game.log("the host's mod answers without chat") end
        hello.answered, hello.problem = true, nil
    elseif message.type == "add" then
        ui.add(message.window, message.text, message.style)
    elseif message.type == "open" then
        local player = game.player(controller)
        if not player then return end
        player.remote = not game.is_host(controller)
        if message.again and not showing(player, message.kind) then return end    -- closed in the meantime
        for _, row in ipairs(message.content.rows or {}) do row.name = game.item_name(player.pawn, row.item) end
        show_panel(player, message.kind, message.window, message.content, { container = message.container })
        side.linked = true
    end
end

local function read_inbox()
    while inbox[1] do
        local entry = table.remove(inbox, 1)
        if game.valid(entry.controller) then
            local ok, problem = pcall(entry.from_host and show_from_host or answer_client, entry.controller, entry.message)
            if not ok then game.log("a message from the other PC failed: " .. tostring(problem)) end
        end
    end
end

-- Asks the host's mod for an answer until it gives one. The host asks itself, which shows in the log that both
-- directions work.
local function say_hello()
    local controller = game.local_controller()
    if not controller or not game.can_send(controller) then return end
    if not game.valid(hello.controller) then hello = { controller = controller, tries = 0 } end
    if hello.answered or hello.problem then return end
    if hello.tries >= HELLO_TRIES then
        hello.problem = "The host's Stash doesn't answer. The host needs version " .. VERSION .. " too. " .. UNTIL_THEN
        return game.log(hello.problem)
    end
    hello.tries = hello.tries + 1
    game.send_to_host(controller, wire.encode({ type = "hello", version = VERSION }))
end

local function advance(owner, job)
    if not game.valid(job.controller) then
        jobs[owner] = nil
        return
    end
    for _ = 1, MOVES_PER_TICK do
        local move = job.moves[job.next]
        if not move then break end
        job.next = job.next + 1
        if not game.move(job.controller, move) then
            game.log("skipped " .. move.item .. ": a slot changed since planning")
        end
    end
    if job.next <= #job.moves then return end
    job.done_at = job.done_at or tick + SETTLE_TICKS
    if tick >= job.done_at then
        jobs[owner] = nil
        job.finish()
    end
end

local function host_player()
    local controller = game.local_controller()
    if controller and game.is_host(controller) then return game.player(controller) end
end

local function answer_player()
    read_inbox()
    while requests[1] and tick >= (requests[1].due or 0) do
        local request = table.remove(requests, 1)
        local ok, problem = game.timed(request.command, ui.load, handle, request)
        if not ok then game.log("request failed: " .. tostring(problem)) end
    end
end

local function on_tick()
    tick = tick + 1
    if tick % HELLO_TICKS == 0 then
        local ok, problem = pcall(say_hello)
        if not ok then
            hello.problem = "Could not reach the host's Stash. " .. UNTIL_THEN
            game.log("could not reach the host's mod: " .. tostring(problem))
        end
    end
    if side and next(side.changed) and tick >= side.due then save_edits() end
    if side and side.live and tick % COUNT_TICKS == 0 then
        local ok, problem = pcall(update_panel)
        if not ok then
            side.live = false
            game.log("could not update the panel: " .. tostring(problem))
        end
    end
    if outbox[1] and tick >= next_say then
        local line = table.remove(outbox, 1)
        next_say = tick + SAY_EVERY_TICKS
        if game.valid(line.controller) then game.say(line.controller, line.text) end
    end
    local running = {}    -- a copy, because a finished job can start the next one
    for owner, job in pairs(jobs) do running[owner] = job end
    for owner, job in pairs(running) do
        local ok, problem = pcall(advance, owner, job)
        if not ok then
            jobs[owner] = nil
            game.log("job stopped: " .. tostring(problem))
        end
    end
    local sweep_due = config.automation and tick % SWEEP_TICKS == 0
    local serve_due = #waiting > 0 and not jobs[AUTOMATION]
    if config.bigger_chests and tick % RESIZE_TICKS == 0 then game.resize_chests(config.chest_slots) end
    local visit_due = tick % VISIT_TICKS == 0
    local stock_due = tick % STOCK_TICKS == STOCK_TICKS // 2
    if not (sweep_due or serve_due or stock_due or visit_due) then return end
    local player = host_player()
    if not player then return end
    if sweep_due and #waiting == 0 then queue_sweep(player) end
    if serve_due then serve(player, table.remove(waiting, 1)) end
    if stock_due then check_stock(player) end
    if visit_due and not visits.broken then
        local ok, problem = pcall(check_arrivals, player)
        if not ok then
            visits.broken = true
            game.log("can't restock players when they come home: " .. tostring(problem))
        end
    end
end

local function bind(key, command)
    RegisterKeyBind(assert(Key[key], "unknown key " .. key), function()
        requests[#requests + 1] = { command = command, key = true }
    end)
end

for _, entry in ipairs(KEYS) do bind(config.keys[entry[1]], entry[2]) end

RegisterHook("/Script/Pal.PalPlayerController:EnterChat_Receive", function(self, message)
    local ok, problem = pcall(function()
        local text = game.unwrap(message):ToString()
        if text:sub(1, #config.chat_prefix) ~= config.chat_prefix then return end
        local command, name = text:sub(#config.chat_prefix + 1):match("^%s*(%a+)%s*(.-)%s*$")
        command = command and command:lower()
        if commands[command or ""] and (name == "" or takes_text[command]) and game.is_host(game.unwrap(self)) then
            game.log("chat command: " .. text)
            requests[#requests + 1] = { command = command, name = name, controller = game.unwrap(self),
                due = tick + CHAT_DELAY_TICKS }
        end
    end)
    if not ok then game.log("chat command failed: " .. tostring(problem)) end
end)

local function receive(from_host)
    return function(controller, text)
        local message, problem = wire.decode(text)
        if type(message) ~= "table" then return game.log("unreadable message from the other PC: " .. tostring(problem)) end
        inbox[#inbox + 1] = { controller = controller, message = message, from_host = from_host }
    end
end

local linked, trouble = pcall(game.watch_link, receive(false), receive(true))
if not linked then game.log("other PCs have to use chat: " .. tostring(trouble)) end

game.watch_chests()

if config.buttons.enabled then
    ui.start({
        command = function(command, panel, arg)
            requests[#requests + 1] = { command = command, panel = panel, name = arg > 0 and tostring(arg) or nil }
        end,
        row = on_row,
    })
end

LoopInGameThreadWithDelay(TICK_MS, function()
    local ok, problem = game.timed("background work", ui.load, on_tick)
    if not ok then game.log("tick failed: " .. tostring(problem)) end
end)

LoopInGameThreadWithDelay(UI_TICK_MS, function()
    local ok, problem = pcall(answer_player)
    if not ok then game.log("request failed: " .. tostring(problem)) end
    if not config.buttons.enabled then return end
    ok, problem = game.timed("drawing", ui.load, ui.tick)
    if not ok then game.log("buttons failed: " .. tostring(problem)) end
end)

game.log("loaded " .. VERSION)
