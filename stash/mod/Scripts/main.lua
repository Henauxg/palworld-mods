local config = require("config")
local planner = require("planner")
local keep_lists = require("keep")
local game = require("game")
local ui = require("ui")
local labels = require("labels")

local TICK_MS = 100
local MOVES_PER_TICK = 8
local SETTLE_TICKS = 10       -- wait before counting what really moved
local RESIZE_TICKS = 3
local PAUSE_TICKS = 600       -- rest for a chest when the game refused all its moves
local SWEEP_TICKS = math.max(1, config.automation_seconds) * 1000 // TICK_MS
local GOLD = "Money"
local CHAT_DELAY_TICKS = 3    -- the game drops an answer sent while it still handles the typed message
local DASHES, LAST_LINE = string.rep("-", 6), string.rep("-", 48)
local AUTOMATION = "automation"
local SAY_EVERY_TICKS = 5
local LONGEST_CHAT_LINE = 100
local SAVE_EDITS_TICKS = 10   -- wait for more clicks in the keep list before saving
local COUNT_TICKS = 10        -- how often the open keep list counts what you carry
local KEYS = {                -- { name in config.keys, command }
    { "deposit", "deposit" }, { "refill", "refill" }, { "save_keep", "keep" },
    { "list", "list" }, { "request", "request" }, { "check", "check" },
}

local DATA = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("[^/\\]*$", "") .. "../data/"

local tick = 0
local requests = {}           -- { command, controller, name, panel, due }; keys, buttons and chat add to it, the game thread empties it
local jobs = {}               -- running jobs by owner key
local waiting = {}            -- input and requester chests left to serve in this sweep
local paused_until = {}       -- by chest key
local outbox, next_say = {}, 0   -- { controller, text }: chat commands this PC still has to send to the host
local edit                    -- the keep list shown in a window: { window, rows, changed, due, path, controller, remote, live }
local last_extra = {}         -- what each requester chest had too much of in the last sweep, as text

-- Answers the player. Chat gets one line, or a block between dashes when `answer.block` is set.
-- After a button the details go to the window, and chat only gets the summary.
-- answer: { style, summary, sections, block, subject, news, quiet }. A section is { style, text, items, window_only }.
-- `quiet` leaves chat out after a button. Only the host can write in chat, so `player.remote` always leaves it out.
local function report(player, answer)
    local title = player.name .. " > " .. labels[player.command]
    local line = title .. ": " .. answer.summary
    local details = {}
    if player.panel then ui.add(player.panel, answer.summary, answer.style) end
    for _, section in ipairs(answer.sections or {}) do
        if player.panel then
            ui.add(player.panel, section.text .. " (" .. #section.items .. ")", section.style)
            ui.add(player.panel, table.concat(section.items, "\n"), "text")
        elseif not section.window_only then
            details[#details + 1] = section.text .. ": " .. table.concat(section.items, ", ")
        end
    end
    if player.remote or answer.quiet and player.panel then return end
    if answer.block and #details > 0 then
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

local function refuse(player, text) report(player, { style = "problem", summary = text }) end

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

local function keep_path(player) return DATA .. "keep_" .. player.key .. ".txt" end
local function request_path(chest) return DATA .. "request_" .. chest.key .. ".txt" end

local function load_ranges(path)
    local ranges, bad = keep_lists.load(path)
    if #bad > 0 then error("A list has a line I can't read: " .. bad[1], 0) end
    return ranges
end

-- A requester chest's list as { item = count }.
local function load_requests(chest)
    local ranges = load_ranges(request_path(chest))
    return ranges and (planner.limits(ranges))
end

local function load_keep(player)
    local keep = load_ranges(keep_path(player))
    if keep and config.ignore_gold then keep[GOLD] = nil end
    return keep
end

local function read_bag(player)
    local slots = {}
    for _, slot in ipairs(game.bag(player)) do
        if not (config.ignore_gold and slot.item == GOLD) then slots[#slots + 1] = slot end
    end
    return slots
end

local function base_chests(player, wanted)
    local base = game.base_of(player)
    if not base then return nil end
    local found = {}
    for _, chest in ipairs(game.chests(player.pawn)) do
        if chest.base == base and wanted(chest) and not game.locked_for(chest, player) and game.open(chest) then
            found[#found + 1] = chest
        end
    end
    return found
end

local function start(owner, controller, moves, finish)
    jobs[owner] = { controller = controller, moves = moves, next = 1, finish = finish }
end

local commands = {}
local sends_open_chest = { list = true, chest = true, request = true, onlyitems = true, onlytypes = true, acceptall = true }
local takes_text = { keep = true }
for command in pairs(sends_open_chest) do takes_text[command] = true end

function commands.deposit(player)
    local keep = load_keep(player)
    if not keep then return refuse(player, "No keep list yet. Save one first, so your gear stays with you.") end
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
    start(player.key, player.controller, moves, function()
        local text = (before - sum(read_bag(player))) .. " items stored"
        local sections = {}
        add_items(sections, "missing", "No chest for", parts_of(player, left))
        report(player, { style = "good", summary = text, sections = sections, news = true })
    end)
end

function commands.refill(player)
    local keep = load_keep(player)
    if not keep then return refuse(player, "No keep list yet.") end
    local chests = base_chests(player, is_storage)
    if not chests then return refuse(player, "You are not in your base.") end
    local bag = read_bag(player)
    local before = sum(bag)
    local moves, missing = planner.refill(bag, chests, (planner.limits(keep)))
    start(player.key, player.controller, moves, function()
        local text = (sum(read_bag(player)) - before) .. " items taken"
        local sections = {}
        add_items(sections, "missing", "Not in storage", parts_of(player, missing))
        report(player, { style = "good", summary = text, sections = sections, news = true })
    end)
end

-- Adds carried items that are not in the list yet, and returns them as { item = count }.
local function add_carried(player, ranges)
    local added = {}
    for item, count in pairs(planner.totals(read_bag(player))) do
        if not ranges[item] then
            ranges[item], added[item] = { min = count, max = count }, count
        end
    end
    return added
end

local function report_added(player, added)
    local sections = {}
    if not (player.panel and ui.editor_open(player.panel)) then    -- the open keep list already shows them
        add_items(sections, "ok", "Added", parts_of(player, added), true)
    end
    local summary = next(added) and "added " .. kinds(added) or "you carry nothing new"
    report(player, { style = "good", summary = summary, sections = sections, news = true })
end

-- Finds the item a player means among those they carry or keep. The mod itself sends "#" and the item's id.
local function find_item(player, text, ranges)
    local id = text:match("^#([%w_]+)$")
    if id and game.item_name(player.pawn, id) ~= id then return id end
    local known, exact, partial = planner.totals(read_bag(player)), {}, {}
    for item in pairs(ranges) do known[item] = true end
    for item in pairs(known) do
        local name = game.item_name(player.pawn, item)
        if item == id or name:lower() == text:lower() or item:lower() == text:lower() then exact[#exact + 1] = item end
        if name:lower():find(text:lower(), 1, true) then partial[#partial + 1] = item end
    end
    local found = #exact > 0 and exact or partial
    if #found == 1 then return found[1] end
    if #found == 0 then return nil, "You don't carry or keep '" .. text .. "'." end
    local names = {}
    for i, item in ipairs(found) do names[i] = game.item_name(player.pawn, item) end
    table.sort(names)
    return nil, "'" .. text .. "' can be " .. table.concat(names, ", ") .. "."
end

-- Without text, adds what the player carries. Otherwise `text` is "arrow 100 300, wood 50, stone 20+, berry off".
function commands.keep(player, text)
    local ranges, done = load_ranges(keep_path(player)) or {}, {}
    local added = text == "" and add_carried(player, ranges)
    for part in text:gmatch("[^,]+") do
        part = part:match("^%s*(.-)%s*$")
        local name, amount = part:match("^(.-)%s+(%d[%d%s%-+]*)$")
        if not name then name = part:match("^(.-)%s+[oO][fF][fF]$") end
        local range = amount and keep_lists.parse_range(amount)
        if not name or amount and not range then
            local example = config.chat_prefix .. "keep arrow "
            return refuse(player, "Type " .. example .. "100 300, " .. example .. "100+ or " .. example .. "off.")
        end
        local item, problem = find_item(player, name, ranges)
        if not item then return refuse(player, problem) end
        ranges[item] = range
        done[#done + 1] = game.item_name(player.pawn, item) .. " " .. (range and keep_lists.format_range(range) or "off")
    end
    local ok, problem = keep_lists.save(keep_path(player), ranges)
    if not ok then return refuse(player, "Could not save the keep list: " .. tostring(problem)) end
    if added then return report_added(player, added) end
    report(player, { style = "good", summary = table.concat(done, ", "), news = true })
end

function commands.help(player)
    local keys, typed = {}, {}
    for i, entry in ipairs(KEYS) do keys[i] = config.keys[entry[1]] .. " " .. labels[entry[2]] end
    for command in pairs(commands) do typed[#typed + 1] = config.chat_prefix .. command end
    table.sort(typed)
    report(player, { style = "title", summary = "change them in config.lua", block = true, quiet = true, sections = {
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
    local wanted = load_requests(chest)
    if not wanted then return refuse(player, "'" .. chest.name .. "' has no request list yet.") end
    show(player, chest.name, planner.exactly(wanted), chest.slots)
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
end

-- Changes the open chest's filter with `change(chest, items)`, where items is what it holds as { item = count }.
-- Reads the filter again later, because the game can refuse. `worked(chest, items)` tells if the change is there.
local function set_filter(player, name, change, worked, summary)
    local chest, problem = find_chest(player, name, open_container(player, name), function() return true end)
    if not chest then return refuse(player, problem) end
    local items = planner.totals(chest.slots)
    local sections = change(chest, items)
    if not sections then return refuse(player, "This chest is empty, so there is nothing to go by.") end
    start(player.key, player.controller, {}, function()
        if not game.open(chest) or not worked(chest, items) then
            return refuse(player, "The game did not change the filter.")
        end
        report(player, { style = "good", summary = summary(items), sections = sections })
    end)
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
        add_items(sections, "ok", "Accepts", found, true)
        return sections
    end, function(chest, items)
        for category in pairs(categories(items)) do if chest.off[category] then return false end end
        return not chest.individual and next(chest.off) ~= nil
    end, function(items) return "accepts only " .. table.concat(sorted_keys(categories(items)), ", ") end)
end

function commands.acceptall(player, name)
    set_filter(player, name, function(chest)
        game.accept_everything(player.controller, chest)
        return {}
    end, function(chest) return not chest.individual and next(chest.off) == nil end,
        function() return "the chest accepts everything" end)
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
            local wanted = load_requests(chest)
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
local function has_settled_extra(chest, wanted)
    local _, extra = planner.compare(planner.totals(chest.slots), wanted)
    local parts = {}
    for item, count in pairs(extra) do parts[#parts + 1] = item .. "=" .. count end
    table.sort(parts)
    local now = table.concat(parts, ",")
    local settled = now ~= "" and now == last_extra[chest.key]
    last_extra[chest.key] = now
    return settled
end

-- Plans one chest at a time, so each plan sees the result of the previous one.
local function serve(player, chest)
    if game.locked_for(chest, player) or not game.open(chest) then return end
    local requester = kind(chest) == "requester"
    local wanted = {}
    if requester then wanted = load_requests(chest) end
    if not wanted then return end
    local before, moves = sum(chest.slots), {}
    if not requester and before == 0 then return end
    local storage = storage_near(player, chest)
    local emptying = not requester or has_settled_extra(chest, wanted)
    if emptying then
        moves = planner.deposit(chest.slots, storage, wanted, function(item)
            return game.categories_of(player.pawn, item)
        end)
    end
    if requester and #moves == 0 then
        emptying = false
        moves = planner.refill(chest.slots, storage, wanted)
    end
    if #moves == 0 then return end
    if requester and game.open_container(player) == chest.container then return end
    start(AUTOMATION, player.controller, moves, function()
        if not game.open(chest) or sum(chest.slots) == before then
            paused_until[chest.key] = tick + PAUSE_TICKS
            game.log("'" .. chest.name .. "' did not change; trying again later")
        elseif requester and emptying then
            waiting[#waiting + 1] = chest    -- its missing items may fit now
        end
    end)
end

local function send(controller, text) outbox[#outbox + 1] = { controller = controller, text = text } end

-- Sends { item = range, or false to remove it } to the host, in as few chat lines as fit.
local function send_ranges(controller, changes)
    local items, line = {}, nil
    for item in pairs(changes) do items[#items + 1] = item end
    table.sort(items)
    for _, item in ipairs(items) do
        local part = "#" .. item .. " " .. (changes[item] and keep_lists.format_range(changes[item]) or "off")
        if line and #line + #part + 2 > LONGEST_CHAT_LINE then
            send(controller, line)
            line = nil
        end
        line = line and line .. ", " .. part or config.chat_prefix .. "keep " .. part
    end
    if line then send(controller, line) end
end

local function save_edits()
    if not edit or not next(edit.changed) then return end
    local changed = edit.changed
    edit.changed = {}
    local ranges, changes = load_ranges(edit.path) or {}, {}
    for index in pairs(changed) do
        local row = edit.rows[index]
        local range = not row.dropped and { min = row.min, max = row.max } or nil
        ranges[row.item], changes[row.item] = range, range or false
    end
    ui.clear(edit.window)
    local ok, problem = keep_lists.save(edit.path, ranges)
    if not ok then return ui.add(edit.window, "Could not save the keep list: " .. tostring(problem), "problem") end
    if edit.remote then send_ranges(edit.controller, changes) end
    ui.add(edit.window, "Keep list saved", "good")
end

-- 1 when there is too little, 2 when there is too much, 3 when the amount is fine.
local function rank(row)
    return row.have < row.min and 1 or row.max and row.have > row.max and 2 or 3
end

local function open_editor(player, window)
    local rows, have = {}, planner.totals(read_bag(player))
    for item, range in pairs(load_keep(player) or {}) do
        rows[#rows + 1] = { item = item, name = game.item_name(player.pawn, item), have = have[item] or 0,
            min = range.min, max = range.max }
    end
    table.sort(rows, function(a, b)
        if rank(a) ~= rank(b) then return rank(a) < rank(b) end
        return a.name < b.name
    end)
    edit = { window = window, rows = rows, changed = {}, path = keep_path(player), controller = player.controller,
        remote = player.remote, live = true }
    ui.open_editor(window, rows)
end

-- Rows keep their place, so a button never moves away from the mouse.
local function update_counts()
    local player = game.valid(edit.controller) and game.player(edit.controller)
    if not player then
        edit.live = false
        return
    end
    local have, changed = planner.totals(read_bag(player)), {}
    for index, row in ipairs(edit.rows) do
        local count = have[row.item] or 0
        if count ~= row.have then row.have, changed[index] = count, row end
    end
    if next(changed) then edit.live = ui.show_rows(changed) end
end

local function on_row(action, index)
    local row = edit and edit.rows[index]
    if not row then return end
    planner.edit(row, action)
    edit.changed[index], edit.due = true, tick + SAVE_EDITS_TICKS
    ui.show_rows({ [index] = row })
end

-- Tells the chest window if it shows an [R] chest. Another PC may not know a chest's name, which gives nil.
local function is_open_requester(container)
    local controller = game.local_controller()
    if not controller then return nil end
    local host = game.is_host(controller)
    for _, chest in ipairs(game.chests(controller)) do
        if game.container_of(chest) == container then
            if chest.name == "" and not host then return nil end
            return is_requester(chest)
        end
    end
    if host then return false end
end

-- A player on another PC keeps a copy of their list there, because the editor can't read the host's file.
-- The whole list is sent each time, so the two copies match again if they differed.
local function update_remote_keep(player)
    local ranges = load_ranges(keep_path(player)) or {}
    local added = add_carried(player, ranges)
    local ok, problem = keep_lists.save(keep_path(player), ranges)
    if not ok then return refuse(player, "Could not save the keep list: " .. tostring(problem)) end
    send_ranges(player.controller, ranges)
    report_added(player, added)
end

local function handle(request)
    local controller, command = request.controller or game.local_controller(), request.command
    if not game.valid(controller) then return end
    local player = game.player(controller)
    if not player then return end
    player.panel, player.command, player.remote = request.panel, command, not game.is_host(controller)
    save_edits()
    if command == "edit" then
        if ui.editor_open(request.panel) then return ui.close_editor() end
        local ok, problem = pcall(open_editor, player, request.panel)
        if not ok then ui.add(request.panel, tostring(problem), "problem") end
        return
    end
    if player.remote and not (command == "keep" or command == "help") then
        local open = sends_open_chest[command] and game.open_container(player)
        if request.panel then ui.add(request.panel, "Sent to the host. The answer is in the chat.", "text") end
        return send(controller, config.chat_prefix .. command .. (open and " #" .. open or ""))
    end
    if jobs[player.key] then return refuse(player, "Still working on the last request.") end
    local run = player.remote and command == "keep" and update_remote_keep or commands[command]
    local ok, problem = pcall(run, player, request.name or "")
    if not ok then refuse(player, "Error: " .. tostring(problem)) end
    if command == "keep" and edit and edit.live and controller == game.local_controller() and ui.editor_open(edit.window) then
        open_editor(player, edit.window)
    end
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

local function on_tick()
    tick = tick + 1
    while requests[1] and tick >= (requests[1].due or 0) do handle(table.remove(requests, 1)) end
    if edit and next(edit.changed) and tick >= edit.due then save_edits() end
    if edit and edit.live and tick % COUNT_TICKS == 0 then
        local ok, problem = pcall(update_counts)
        if not ok then
            edit.live = false
            game.log("could not count the inventory: " .. tostring(problem))
        end
    end
    if outbox[1] and tick >= next_say then
        local line = table.remove(outbox, 1)
        next_say = tick + SAY_EVERY_TICKS
        if game.valid(line.controller) then game.say(line.controller, line.text) end
    end
    for owner, job in pairs(jobs) do
        local ok, problem = pcall(advance, owner, job)
        if not ok then
            jobs[owner] = nil
            game.log("job stopped: " .. tostring(problem))
        end
    end
    local sweep_due = config.automation and tick % SWEEP_TICKS == 0
    local serve_due = #waiting > 0 and not jobs[AUTOMATION]
    if config.bigger_chests and tick % RESIZE_TICKS == 0 then game.resize_chests(config.chest_slots) end
    if not (sweep_due or serve_due) then return end
    local player = host_player()
    if not player then return end
    if sweep_due and #waiting == 0 then queue_sweep(player) end
    if serve_due then serve(player, table.remove(waiting, 1)) end
end

local function bind(key, command)
    RegisterKeyBind(assert(Key[key], "unknown key " .. key), function()
        requests[#requests + 1] = { command = command }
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

game.watch_chests()

if config.buttons.enabled then
    ui.start({
        command = function(command, panel) requests[#requests + 1] = { command = command, panel = panel } end,
        row = on_row,
        is_requester = is_open_requester,
    })
end

LoopInGameThreadWithDelay(TICK_MS, function()
    local ok, problem = pcall(on_tick)
    if not ok then game.log("tick failed: " .. tostring(problem)) end
    if not config.buttons.enabled then return end
    ok, problem = pcall(ui.tick)
    if not ok then game.log("buttons failed: " .. tostring(problem)) end
end)

game.log("loaded")
