-- Lists in text files, one item per line:
--   ItemId = 100       exactly this many
--   ItemId = 100-300   refill up to 100, deposit above 300
--   ItemId = 100+      refill up to 100, never deposit
-- In memory each item has a { min, max } range. `max` is nil when there is none.
local K = {}

-- Reads "100", "100-300", "100 300" or "100+". Returns nil when it is none of them.
function K.parse_range(text)
    if text:find("%d%d%d%d%d%d%d%d%d%d") then return nil end
    local min, max = text:match("^(%d+)[%s%-]+(%d+)$")
    if not min then
        min = text:match("^(%d+)%+?$")
        max = text:sub(-1) ~= "+" and min or nil
    end
    if not min then return nil end
    min, max = math.tointeger(tonumber(min)), max and math.tointeger(tonumber(max))
    if max and max < min then return nil end
    return { min = min, max = max }
end

function K.format_range(range)
    if not range.max then return range.min .. "+" end
    return range.min == range.max and tostring(range.min) or range.min .. "-" .. range.max
end

function K.parse(text)
    local keep, bad = {}, {}
    for line in (text .. "\n"):gmatch("(.-)\r?\n") do
        local content = line:gsub("#.*", ""):match("^%s*(.-)%s*$")
        if content ~= "" then
            local item, amount = content:match("^([%w_]+)%s*=%s*(.+)$")
            local range = item and K.parse_range(amount)
            if range then keep[item] = range else bad[#bad + 1] = content end
        end
    end
    return keep, bad
end

function K.format(keep)
    local items = {}
    for item in pairs(keep) do items[#items + 1] = item end
    table.sort(items)
    local lines = { "# ItemId = count, or min-max, or min+ for no maximum" }
    for _, item in ipairs(items) do lines[#lines + 1] = item .. " = " .. K.format_range(keep[item]) end
    return table.concat(lines, "\n") .. "\n"
end

-- Returns nil when there is no such file.
function K.read(path)
    local file = io.open(path, "r")
    if not file then return nil end
    local text = file:read("a")
    file:close()
    return text
end

function K.write(path, text)
    local file, problem = io.open(path, "w")
    if not file then return false, problem end
    file:write(text)
    file:close()
    return true
end

-- Returns nil when there is no list yet.
function K.load(path)
    local text = K.read(path)
    if not text then return nil, {} end
    return K.parse(text)
end

function K.save(path, keep) return K.write(path, K.format(keep)) end

return K
