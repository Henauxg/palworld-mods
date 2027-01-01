local is_newer = require("newer")
local T = {}
function T.only_higher_release_numbers_are_newer()
    assert(is_newer("1.2.1", "1.2.0") and is_newer("1.10.0", "1.9.9") and is_newer("2.0.0", "1.9.9"))
    for _, other in ipairs({ "1.2.0", "1.1.9", "", "1.3", "1.3.0-beta", '1.3.0" & calc', "9999.0.0", " 1.3.0" }) do
        assert(not is_newer(other, "1.2.0"), other)
    end
    assert(not is_newer(nil, "1.2.0"))
end
return T
