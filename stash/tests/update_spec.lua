local U = require("update")
local T = {}

function T.only_higher_release_numbers_are_newer()
    assert(U.is_newer("1.2.1", "1.2.0") and U.is_newer("1.10.0", "1.9.9") and U.is_newer("2.0.0", "1.9.9"))
    for _, other in ipairs({ "1.2.0", "1.1.9", "", "1.3", "1.3.0-beta", '1.3.0" & calc', "9999.0.0", " 1.3.0" }) do
        assert(not U.is_newer(other, "1.2.0"), other)
    end
    assert(not U.is_newer(nil, "1.2.0"))
end
function T.only_release_numbers_reach_the_command()
    local real, ran = os.execute, nil
    os.execute = function(command) ran = command return true end
    assert(not U.start("x.ps1", "1.0.0 & calc") and not U.start("x.ps1", "1.0.0\n") and not ran)
    assert(U.start("C:/Program Files (x86)/Mods/update.ps1", "1.3.0"))
    os.execute = nil
    local ok, problem = U.start("x.ps1", "1.3.0")
    os.execute = real
    assert(ran:find('-File "C:\\Program Files (x86)\\Mods\\update.ps1" -Version 1.3.0', 1, true), ran)
    assert(not ok and problem)
end
return T
