-- The settings from defaults.lua, changed by the player's own data\config.lua when it exists.
-- Updates replace everything in this folder, and leave the data folder alone.
local OWN = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("[^/\\]*$", "") .. "../data/config.lua"

-- Lists are replaced. Groups of named settings are merged.
local function merge(settings, own)
    for name, value in pairs(own) do
        local old = settings[name]
        if type(value) == "table" and type(old) == "table" and #old == 0 and #value == 0 then
            merge(old, value)
        else
            settings[name] = value
        end
    end
    return settings
end

local defaults = require("defaults")
local file = io.open(OWN, "r")
if not file then return defaults end
file:close()
local ok, own = pcall(dofile, OWN)
if ok and type(own) == "table" then return merge(defaults, own) end
print("[" .. require("mod") .. "] data\\config.lua has a mistake, so the normal settings are used: " .. tostring(own) .. "\n")
return defaults
