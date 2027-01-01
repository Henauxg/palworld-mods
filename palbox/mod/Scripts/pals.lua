-- Understands a Palbox search like "anubis" or "mining 3 lv 40", and picks the Pals that match. Touches no game objects.
local M = {}

local SHORTEST_WORK = 3    -- letters needed before a word can mean a kind of work
local LEVEL = { lv = true, lvl = true, level = true }
-- By the game's number for the work. They work next to the names in the game's language.
local ENGLISH = { "kindling", "watering", "planting", "generating electricity", "handiwork", "gathering", "lumbering",
    "mining", "oil extraction", "medicine production", "cooling", "transporting", "farming" }

local function starts_a_word(name, text)
    return (" " .. name:lower()):find(" " .. text, 1, true) ~= nil
end

local function work_of(text, names)
    if #text < SHORTEST_WORK then return nil end
    for work, english in ipairs(ENGLISH) do
        if starts_a_word(english, text) or starts_a_word(names[work] or "", text) then return work end
    end
end

-- `names` has the works in the game's language. Returns the conditions, or nil for an empty text.
-- A condition is { level }, { work, least } or { text, work }, where the last one accepts either.
function M.parse(text, names)
    local words, found, i = {}, {}, 1
    for word in text:lower():gsub("(%a)(%d)", "%1 %2"):gmatch("[^%s,+]+") do words[#words + 1] = word end
    while words[i] do
        local word, number = words[i], math.tointeger(tonumber(words[i + 1]))
        local work = work_of(word, names)
        if number and LEVEL[word] then
            found[#found + 1], i = { level = number }, i + 1
        elseif number and work then
            found[#found + 1], i = { work = work, least = number }, i + 1
        else
            found[#found + 1] = { text = word, work = work }
        end
        i = i + 1
    end
    return #found > 0 and found or nil
end

local function accepts(pal, condition, rank)
    if condition.level then return pal.level >= condition.level end
    if condition.least then return rank(pal, condition.work) >= condition.least end
    if (pal.species .. "\n" .. pal.nickname):lower():find(condition.text, 1, true) then return true end
    return condition.work ~= nil and rank(pal, condition.work) > 0
end

-- The Pals that meet every condition, best first. `rank(pal, work)` gives a Pal's level in a kind of work.
-- Also returns the work they are sorted by, if any.
function M.find(pals, conditions, rank)
    local found, work, score = {}, nil, {}
    for _, condition in ipairs(conditions) do work = work or condition.work end
    for _, pal in ipairs(pals) do
        local good = true
        for _, condition in ipairs(conditions) do good = good and accepts(pal, condition, rank) end
        if good then
            found[#found + 1] = pal
            score[pal] = work and rank(pal, work) or 0
        end
    end
    table.sort(found, function(a, b)
        if score[a] ~= score[b] then return score[a] > score[b] end
        if a.level ~= b.level then return a.level > b.level end
        return a.slot < b.slot
    end)
    return found, work
end

-- "Mining 4, Handiwork 2": the work in `first` comes first, then the highest.
function M.works_text(pal, names, rank, first)
    local works = {}
    for work = 1, #ENGLISH do
        local level = rank(pal, work)
        if level > 0 then works[#works + 1] = { work = work, level = level } end
    end
    table.sort(works, function(a, b)
        if (a.work == first) ~= (b.work == first) then return a.work == first end
        if a.level ~= b.level then return a.level > b.level end
        return a.work < b.work
    end)
    for i, entry in ipairs(works) do works[i] = (names[entry.work] or ENGLISH[entry.work]) .. " " .. entry.level end
    return table.concat(works, ", ")
end

return M
