local P = require("pals")
local function pal(slot, species, level, ranks, nickname) return { slot = slot, species = species, nickname = nickname or "", level = level, ranks = ranks or {} } end
local function rank(p, work) return p.ranks[work] or 0 end
local BOX = { pal(0, "Lamball", 5, { [5] = 1, [13] = 1 }), pal(1, "Anubis", 40, { [5] = 4, [8] = 3 }, "Digger"), pal(2, "Digtoise", 50, { [8] = 3 }),
    pal(3, "Astegon", 30, { [8] = 4 }), pal(4, "Anubis", 45, { [5] = 4, [8] = 3 }), pal(5, "Miningo", 1) }
local function search(text, names)
    local out = {}
    for i, p in ipairs((P.find(BOX, P.parse(text, names or {}), rank))) do out[i] = p.slot end
    return table.concat(out, " ")
end
local T = {}
function T.finds_species_and_nicknames()
    assert(search("ANUB") == "4 1" and search("digger") == "1" and search("dig") == "2 1" and search("zzz") == "")
end
function T.job_with_a_level_is_a_minimum_and_sorts_best_first()
    assert(search("mining 3") == "3 2 4 1" and search("mining 4") == "3" and search("min3+") == "3 2 4 1", search("mining 3"))
end
function T.job_without_a_level_also_finds_names() assert(search("mining") == "3 2 4 1 5", search("mining")) end
function T.every_condition_counts()
    assert(search("mining 3 handiwork 4") == "4 1" and search("anubis lv 45") == "4" and search("anubis, mining 3, lv41") == "4")
end
function T.jobs_work_in_the_games_language() assert(search("extraction 3", { [8] = "Extraction de minerai" }) == "3 2 4 1") end
function T.short_words_are_names_only() assert(search("mi") == "5" and search("mi 3") == "") end
function T.nothing_typed_is_no_search() assert(P.parse("", {}) == nil and P.parse(" , ", {}) == nil) end
function T.works_text_starts_with_the_one_asked_for()
    assert(P.works_text(BOX[2], { [8] = "Minage" }, rank, 8) == "Minage 3, handiwork 4" and P.works_text(BOX[6], {}, rank) == "")
end
return T
