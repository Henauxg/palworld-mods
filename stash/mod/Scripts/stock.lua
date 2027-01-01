-- Chest names and stock totals. No game access here, so tests can run it outside Palworld.
local S = {}

local MOST_ITEMS_IN_A_NAME = 3
local AND = " & "            -- lists of chests use commas, so a chest's own name does not

local function length(text) return utf8.len(text) or #text end

-- Shortens a text to `longest` letters.
function S.cut(text, longest)
    if length(text) <= longest or not utf8.len(text) then return text end
    return (text:sub(1, utf8.offset(text, longest + 1) - 1):gsub("%s+$", ""))
end

function S.without_tags(name, tags)
    for _, tag in ipairs(tags) do
        local first, last = name:lower():find(tag:lower(), 1, true)
        if first then name = name:sub(1, first - 1) .. " " .. name:sub(last + 1) end
    end
    return name:gsub("%s+", " "):match("^%s*(.-)%s*$")
end

-- A filter category's id as readable text. The game misspells one of them.
function S.type_text(category)
    return (category:gsub("Proccessing", "Processing"):gsub("(%l)(%u)", "%1 %2"))
end

-- The keys with the highest score first.
local function ranked(scores)
    local keys = {}
    for key in pairs(scores) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b)
        if scores[a] ~= scores[b] then return scores[a] > scores[b] end
        return a < b
    end)
    return keys
end

-- A short text for { item = count }: the items when there are few, otherwise the one or two most common types.
-- Returns nil when there are no items.
function S.describe(counts, name_of, type_of, longest)
    local names, types = {}, {}
    for item, count in pairs(counts) do
        local name, kind = name_of(item), type_of(item)
        names[name] = (names[name] or 0) + count
        if kind then types[kind] = (types[kind] or 0) + 1 end
    end
    names, types = ranked(names), ranked(types)
    if #names == 0 then return nil end
    local all = table.concat(names, AND)
    if #names == 1 or #types == 0 or #names <= MOST_ITEMS_IN_A_NAME and length(all) <= longest then
        return S.cut(all, longest)
    end
    local two = table.concat(types, AND, 1, math.min(2, #types))
    return S.cut(length(two) <= longest and two or types[1], longest)
end

-- { item = { total, places } }, where places is { { name, count } } with the largest count first.
-- Chests with the same name count as one place.
function S.where(chests, name_of)
    local found = {}
    for _, chest in ipairs(chests) do
        local name = name_of(chest)
        for _, slot in ipairs(chest.slots) do
            if slot.item and slot.count > 0 then
                local entry = found[slot.item] or { total = 0, by_name = {} }
                found[slot.item] = entry
                entry.total = entry.total + slot.count
                entry.by_name[name] = (entry.by_name[name] or 0) + slot.count
            end
        end
    end
    for _, entry in pairs(found) do
        entry.places = {}
        for i, name in ipairs(ranked(entry.by_name)) do entry.places[i] = { name = name, count = entry.by_name[name] } end
        entry.by_name = nil
    end
    return found
end

return S
