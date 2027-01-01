-- Lists of travel points and the base names, kept in small text files.
local S = {}

local LONGEST_HISTORY = 50

local function read_lines(path)
    local lines, file = {}, io.open(path, "r")
    if not file then return lines end
    for line in file:lines() do
        line = line:gsub("\r$", ""):match("^%s*(.-)%s*$")
        if line ~= "" and line:sub(1, 1) ~= "#" then lines[#lines + 1] = line end
    end
    file:close()
    return lines
end

local function write_lines(path, lines)
    local file, problem = io.open(path, "w")
    if not file then return false, problem end
    file:write(table.concat(lines, "\n"), "\n")
    file:close()
    return true
end

-- Puts `id` first and removes its older entry. Returns false when it already was first.
function S.remember(recent, id)
    if recent[1] == id then return false end
    for i = #recent, 1, -1 do
        if recent[i] == id then table.remove(recent, i) end
    end
    table.insert(recent, 1, id)
    recent[LONGEST_HISTORY + 1] = nil
    return true
end

-- Adds `id` at the end, or removes it when it is there.
function S.toggle(ids, id)
    for i, other in ipairs(ids) do
        if other == id then return table.remove(ids, i) end
    end
    ids[#ids + 1] = id
end

S.load_ids = read_lines
S.save_ids = write_lines

-- Base names by base id.
function S.load_names(path)
    local names = {}
    for _, line in ipairs(read_lines(path)) do
        local id, name = line:match("^(%x+)%s*=%s*(.+)$")
        if id then names[id:upper()] = name end
    end
    return names
end

function S.save_names(path, names)
    local lines = {}
    for id, name in pairs(names) do lines[#lines + 1] = id .. " = " .. name end
    table.sort(lines)
    table.insert(lines, 1, "# Change the text after = to rename a base in the list.")
    return write_lines(path, lines)
end

-- Gives "Base 1", "Base 2" and so on to bases without a name. Returns true when it added one.
function S.name_bases(names, bases)
    local used, added, number = {}, false, 1
    for _, name in pairs(names) do used[name] = true end
    for _, base in ipairs(bases) do
        if not names[base.id] and base.name == "" then
            while used["Base " .. number] do number = number + 1 end
            names[base.id], used["Base " .. number], added = "Base " .. number, true, true
        end
    end
    return added
end

return S
