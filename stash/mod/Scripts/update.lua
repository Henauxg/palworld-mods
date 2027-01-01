-- Compares versions and starts the updater.
local U = {}

local function numbers(version)
    local a, b, c = tostring(version):match("^(%d%d?%d?)%.(%d%d?%d?)%.(%d%d?%d?)$")
    if a then return { tonumber(a), tonumber(b), tonumber(c) } end
end

-- Tells if `version` is a release number above `current`.
function U.is_newer(version, current)
    local new, old = numbers(version), numbers(current)
    if not new or not old then return false end
    for i = 1, 3 do
        if new[i] ~= old[i] then return new[i] > old[i] end
    end
    return false
end

-- Opens update.ps1 in its own window. The version comes from another PC and goes into a command, so only numbers pass.
function U.start(script, version)
    if not numbers(version) then return false, "bad version" end
    if not (os and os.execute) then return false, "the game does not allow it" end
    return os.execute('start "Stash and Travel update" powershell -NoProfile -ExecutionPolicy Bypass -File "'
        .. script:gsub("/", "\\") .. '" -Version ' .. version)
end

return U
