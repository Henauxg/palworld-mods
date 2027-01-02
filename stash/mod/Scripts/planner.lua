-- Sorting rules. No game access here, so tests can run it outside Palworld.
--
-- slot:  { index, item (nil when empty), count, max }
-- chest: { key, individual (bool), allowed (set), off (set), slots }
-- move:  { from, chest, to, item, count }
local P = {}

local function size(set)
    local n = 0
    for _ in pairs(set) do n = n + 1 end
    return n
end

function P.accepts(chest, item, categories)
    if chest.individual then return chest.allowed[item] == true end
    if next(chest.off) == nil then return true end
    if not categories or #categories == 0 then return false end
    for _, category in ipairs(categories) do
        if chest.off[category] then return false end
    end
    return true
end

local function holds(chest, item)
    for _, slot in ipairs(chest.slots) do
        if slot.item == item and slot.count > 0 then return true end
    end
    return false
end

-- Order: chests set to this exact item, chests already holding it, then the narrowest category filter.
function P.targets(chests, item, categories)
    local found = {}
    for _, chest in ipairs(chests) do
        if P.accepts(chest, item, categories) then
            local tier = chest.individual and 2 or (holds(chest, item) and 1 or 0)
            found[#found + 1] = { chest = chest, tier = tier, off = size(chest.off) }
        end
    end
    table.sort(found, function(a, b)
        if a.tier ~= b.tier then return a.tier > b.tier end
        if a.off ~= b.off then return a.off > b.off end
        return a.chest.key < b.chest.key
    end)
    local chests_only = {}
    for i, entry in ipairs(found) do chests_only[i] = entry.chest end
    return chests_only
end

-- Puts up to `count` items in `slots`: existing stacks first, then empty slots. Updates `slots`.
local function fill(slots, item, count, max, on_move)
    for pass = 1, 2 do
        for _, slot in ipairs(slots) do
            if count <= 0 then return 0 end
            local empty = slot.item == nil or slot.count == 0
            local fits = (pass == 1 and not empty and slot.item == item) or (pass == 2 and empty)
            if fits then
                local room = max - (empty and 0 or slot.count)
                local moved = math.min(room, count)
                if moved > 0 then
                    slot.item, slot.count = item, (empty and 0 or slot.count) + moved
                    count = count - moved
                    on_move(slot, moved)
                end
            end
        end
    end
    return count
end

-- Returns the moves, and the items that no chest could take as { item = count }.
function P.deposit(source_slots, chests, keep, categories_of)
    local moves, left, kept = {}, {}, {}
    for _, source in ipairs(source_slots) do
        local item = source.item
        if item and source.count > 0 then
            local still_to_keep = math.max(0, (keep[item] or 0) - (kept[item] or 0))
            local stay = math.min(still_to_keep, source.count)
            kept[item] = (kept[item] or 0) + stay
            local count = source.count - stay
            if count > 0 then
                for _, chest in ipairs(P.targets(chests, item, categories_of(item))) do
                    count = fill(chest.slots, item, count, source.max, function(slot, moved)
                        moves[#moves + 1] = { from = source, chest = chest, to = slot, item = item, count = moved }
                    end)
                    if count == 0 then break end
                end
                if count > 0 then left[item] = (left[item] or 0) + count end
            end
        end
    end
    return moves, left
end

-- Returns the moves, and what is still missing as { item = count }.
function P.refill(bag_slots, chests, keep)
    local have = P.totals(bag_slots)
    local moves, missing, items = {}, {}, {}
    for item in pairs(keep) do items[#items + 1] = item end
    table.sort(items)
    for _, item in ipairs(items) do
        local want = keep[item] - (have[item] or 0)
        for _, chest in ipairs(chests) do
            for _, source in ipairs(chest.slots) do
                if want > 0 and source.item == item and source.count > 0 then
                    local ask = math.min(want, source.count)
                    local unplaced = fill(bag_slots, item, ask, source.max, function(slot, moved)
                        moves[#moves + 1] = { from = source, chest = chest, to = slot, item = item, count = moved }
                    end)
                    source.count = source.count - (ask - unplaced)
                    want = want - (ask - unplaced)
                end
            end
        end
        if want > 0 then missing[item] = want end
    end
    return moves, missing
end

-- Moves items that are already in storage to the chest that suits them best: set to exactly this item, then the
-- narrowest filter, then the one that holds the most. Returns the moves, and the items in a chest that doesn't accept
-- them while no other chest has room, as { item = count }.
-- A slot that becomes free is not used again in the same plan, because the game may not have emptied it yet.
function P.tidy(chests, categories_of)
    local moves, stuck, freed, held = {}, {}, {}, {}
    for _, chest in ipairs(chests) do
        for item, count in pairs(P.totals(chest.slots)) do
            held[item] = held[item] or {}
            held[item][chest] = count
        end
    end
    local items = {}
    for item in pairs(held) do items[#items + 1] = item end
    table.sort(items)
    for _, item in ipairs(items) do
        local order, rest = {}, {}
        for _, chest in ipairs(chests) do
            local fits = P.accepts(chest, item, categories_of(item))
            table.insert(fits and order or rest, { chest = chest, exact = chest.individual and 1 or 0,
                off = size(chest.off), held = held[item][chest] or 0 })
        end
        table.sort(order, function(a, b)
            if a.exact ~= b.exact then return a.exact > b.exact end
            if a.off ~= b.off then return a.off > b.off end
            if a.held ~= b.held then return a.held > b.held end
            return a.chest.key < b.chest.key
        end)
        local wrong = #order
        for _, entry in ipairs(rest) do order[#order + 1] = entry end
        for t = 1, wrong do
            local room = {}
            for _, slot in ipairs(order[t].chest.slots) do if not freed[slot] then room[#room + 1] = slot end end
            for s = #order, t + 1, -1 do
                for _, source in ipairs(order[s].held > 0 and order[s].chest.slots or {}) do
                    if source.item == item and source.count > 0 then
                        source.count = fill(room, item, source.count, source.max, function(slot, moved)
                            moves[#moves + 1] = { from = source, chest = order[t].chest, to = slot, item = item, count = moved }
                        end)
                        freed[source] = source.count == 0 or nil
                    end
                end
            end
        end
        for s = wrong + 1, #order do
            local count = P.totals(order[s].chest.slots)[item]
            if count then stuck[item] = (stuck[item] or 0) + count end
        end
    end
    return moves, stuck
end

-- Returns what `have` lacks to reach `min`, and what it has above `max`. `max` defaults to `min`.
function P.compare(have, min, max)
    max = max or min
    local missing, extra = {}, {}
    for item, count in pairs(min) do
        if (have[item] or 0) < count then missing[item] = count - (have[item] or 0) end
    end
    for item, count in pairs(have) do
        if count > (max[item] or 0) then extra[item] = count - (max[item] or 0) end
    end
    return missing, extra
end

function P.exactly(counts)
    local ranges = {}
    for item, count in pairs(counts) do ranges[item] = { min = count, max = count } end
    return ranges
end

-- Splits { item = { min, max } } into two { item = count } tables.
function P.limits(ranges)
    local min, max = {}, {}
    for item, range in pairs(ranges) do min[item], max[item] = range.min, range.max or math.huge end
    return min, max
end

-- The next round number: steps of 1 up to 10, of 10 up to 100, then of 50.
function P.step(value, up)
    if up then
        local size = value < 10 and 1 or value < 100 and 10 or 50
        return (value // size + 1) * size
    end
    local size = value <= 10 and 1 or value <= 100 and 10 or 50
    return math.max(0, (value - 1) // size * size)
end

local AMOUNTS = { 1, 5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 20000, 50000 }
local FIRST_AMOUNT = 10

-- The next amount to warn about. nil means no warning.
function P.next_amount(value, up)
    if not value then return up and FIRST_AMOUNT or nil end
    local below
    for _, amount in ipairs(AMOUNTS) do
        if up and amount > value then return amount end
        if amount < value then below = amount end
    end
    if up then return value end
    return below
end

-- Applies one click in a panel to a row { min, max, dropped } or { warn }.
-- "pick" adds a row with what the player has now, and a second click takes it back.
function P.edit(row, action)
    if action == "warnup" or action == "warndown" then
        row.warn = P.next_amount(row.warn, action == "warnup")
        return
    end
    if action == "drop" then
        row.dropped = not row.dropped
        return
    end
    if action == "pick" then
        row.dropped = row.min ~= nil and not row.dropped
        if not row.dropped then row.min, row.max = row.have, row.have end
        return
    end
    row.dropped = false
    if action == "nomax" then
        row.max = not row.max and row.min or nil
    elseif action == "mindown" or action == "minup" then
        row.min = P.step(row.min, action == "minup")
        if row.max then row.max = math.max(row.max, row.min) end
    else
        row.max = P.step(row.max or row.min, action == "maxup")
        row.min = math.min(row.min, row.max)
    end
end

function P.totals(slots)
    local totals = {}
    for _, slot in ipairs(slots) do
        if slot.item and slot.count > 0 then totals[slot.item] = (totals[slot.item] or 0) + slot.count end
    end
    return totals
end

return P
