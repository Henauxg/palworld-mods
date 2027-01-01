-- Compares release numbers like "1.3.0".
local function numbers(version)
    local a, b, c = tostring(version):match("^(%d%d?%d?)%.(%d%d?%d?)%.(%d%d?%d?)$")
    if a then return { tonumber(a), tonumber(b), tonumber(c) } end
end

-- Tells if `version` is a release number above `current`.
return function(version, current)
    local new, old = numbers(version), numbers(current)
    if not new or not old then return false end
    for i = 1, 3 do
        if new[i] ~= old[i] then return new[i] > old[i] end
    end
    return false
end
