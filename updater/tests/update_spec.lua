local U = require("update")
local T = {}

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
