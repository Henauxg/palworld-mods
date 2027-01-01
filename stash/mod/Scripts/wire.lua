-- Turns tables of strings, whole numbers, booleans and other tables into plain ASCII text and back.
local W = {}

local DEEPEST = 12

function W.encode(value)
    local kind = math.type(value) or type(value)
    if kind == "string" then
        local text = value:gsub("[^ -$&-~]", function(c) return string.format("%%%02X", c:byte()) end)
        return "s" .. #text .. ":" .. text
    end
    if kind == "integer" then return "i" .. value .. ";" end
    if kind == "boolean" then return value and "T" or "F" end
    assert(kind == "table", "can't send a " .. kind)
    local parts = { "{" }
    for key, inner in pairs(value) do parts[#parts + 1] = W.encode(key) .. W.encode(inner) end
    return table.concat(parts) .. "}"
end

-- Returns the value that starts at `at`, and where the next one starts.
local function read(text, at, depth)
    assert(depth <= DEEPEST, "too deep")
    local mark = text:sub(at, at)
    if mark == "T" or mark == "F" then return mark == "T", at + 1 end
    if mark == "i" then
        local digits, after = text:match("^(%-?%d+);()", at + 1)
        return assert(math.tointeger(tonumber(digits)), "bad number"), after
    end
    if mark == "s" then
        local size, start = text:match("^(%d+):()", at + 1)
        local stop = start + assert(math.tointeger(tonumber(size)), "bad size")
        assert(stop - 1 <= #text, "cut off")
        return (text:sub(start, stop - 1):gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)), stop
    end
    assert(mark == "{", "bad text")
    local found, key, value = {}, nil, nil
    at = at + 1
    while text:sub(at, at) ~= "}" do
        key, at = read(text, at, depth + 1)
        value, at = read(text, at, depth + 1)
        found[key] = value
    end
    return found, at + 1
end

-- Returns nil and the reason when the text is damaged.
function W.decode(text)
    local ok, value, after = pcall(read, text, 1, 1)
    if not ok then return nil, value end
    if after ~= #text + 1 then return nil, "text left over" end
    return value
end

return W
