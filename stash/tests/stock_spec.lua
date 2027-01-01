local S = require("stock")
local T = {}
local function same(text) return text end
local function describe(counts, types, longest) return S.describe(counts, same, function(item) return types and types[item] end, longest or 24) end

function T.few_items_give_their_names()
    assert(describe({ Wood = 5 }) == "Wood" and describe({}) == nil)
    assert(describe({ Wood = 5, Stone = 9 }, { Wood = "Material", Stone = "Material" }) == "Stone & Wood", "the largest amount first")
end
function T.many_items_give_their_types()
    local types = { A = "Food", B = "Food", C = "Ammo", D = "Weapon", E = "Ammo", F = "Ammo" }
    assert(describe({ A = 1, B = 1, C = 1, D = 1, E = 1, F = 1 }, types) == "Ammo & Food")
    assert(describe({ A = 1, B = 1, C = 1, D = 1, E = 1, F = 1 }, types, 8) == "Ammo")
    assert(describe({ C = 1, D = 1, E = 1, F = 1, G = 1 }, { C = "Ammo" }) == "Ammo")
    assert(describe({ ["Long name one"] = 1, ["Long name two"] = 1 }, { ["Long name one"] = "Ore", ["Long name two"] = "Ore" }, 20) == "Ore")
    assert(describe({ A = 1, B = 1, C = 1, D = 1 }, {}, 5) == "A & B")
end
function T.type_ids_become_readable()
    assert(S.type_text("Proccessing") == "Processing" and S.type_text("PalSphere") == "Pal Sphere" and S.type_text("Ore") == "Ore")
end
function T.names_are_cut_by_letter()
    assert(S.cut("Épée", 4) == "Épée" and S.cut("Épée", 3) == "Épé" and S.cut("Ab cd", 3) == "Ab")
end
function T.tags_are_removed()
    local tags = { "[S]", "[IN]", "[R]" }
    assert(S.without_tags("my [s] ore", tags) == "my ore" and S.without_tags("[IN]", tags) == "" and S.without_tags("x", tags) == "x")
end
function T.where_adds_up_chests_with_the_same_name()
    local function chest(name, ...) return { name = name, slots = { ... } } end
    local found = S.where({ chest("a", { item = "Wood", count = 5 }, { count = 0 }), chest("b", { item = "Wood", count = 9 }), chest("a", { item = "Wood", count = 2 }) },
        function(c) return c.name end)
    assert(found.Wood.total == 16 and #found.Wood.places == 2)
    assert(found.Wood.places[1].name == "b" and found.Wood.places[2].count == 7)
end
return T
