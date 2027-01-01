-- Starts update.ps1, which installs a release.
local is_newer = require("newer")

local U = {}

-- The script opens in its own window. The version comes from another PC and goes into a command, so only numbers pass.
function U.start(script, version)
    if not is_newer(version, "0.0.0") then return false, "bad version" end
    if not (os and os.execute) then return false, "the game does not allow it" end
    return os.execute('start "Palworld mods update" powershell -NoProfile -ExecutionPolicy Bypass -File "'
        .. script:gsub("/", "\\") .. '" -Version ' .. version)
end

return U
