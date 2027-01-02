-- What every mod needs to work with the game's objects.
local MOD = require("mod")

local U = {}

local UNNAMED_BASE = "テンプレート名"    -- part of the placeholder the game gives to bases without a name
local TYPING = MOD .. "Typing"    -- our own switch for the menu keys; they work when no switch is off

U.NO_GUID = string.rep("0", 32)

function U.log(message) print("[" .. MOD .. "] " .. tostring(message) .. "\n") end

local function valid(object)
    if not object then return false end
    local ok, result = pcall(function() return object:IsValid() end)
    return ok and result == true
end
U.valid = valid

-- UE4SS wraps hook parameters and array elements. Calling get() on a plain object is not safe, so check the type.
local function unwrap(value)
    if type(value) ~= "userdata" then return value end
    local ok, kind = pcall(function() return value:type() end)
    if ok and (kind == "RemoteUnrealParam" or kind == "LocalUnrealParam") then return value:get() end
    return value
end
U.unwrap = unwrap

function U.library(name)
    local object = StaticFindObject("/Script/Pal.Default__" .. name)
    assert(valid(object), "missing game library " .. name)
    return object
end

function U.guid(value) return { A = value.A, B = value.B, C = value.C, D = value.D } end

function U.guid_key(value)
    return string.format("%08X%08X%08X%08X", value.A & 0xFFFFFFFF, value.B & 0xFFFFFFFF,
        value.C & 0xFFFFFFFF, value.D & 0xFFFFFFFF)
end

function U.each(array, visit)
    if type(array) == "table" then
        for _, element in ipairs(array) do visit(unwrap(element)) end
    elseif array ~= nil then
        array:ForEach(function(_, element) visit(unwrap(element)) end)
    end
end

-- FindAllOf takes about 15 ms, so the result is kept until the game destroys it.
local own_controller
function U.local_controller()
    if valid(own_controller) then return own_controller end
    own_controller = nil
    for _, controller in ipairs(FindAllOf("PalPlayerController") or {}) do
        if valid(controller) and controller:IsLocalPlayerController() then
            own_controller = controller
            return controller
        end
    end
end

function U.is_host(controller) return controller:HasAuthority() end

-- "" when the game has no name for the base.
function U.base_name(model)
    local name = model:GetBaseCampName():ToString()
    return name:find(UNNAMED_BASE, 1, true) and "" or name
end

-- Runs a part of the mod and logs when it holds up the game. `about()` adds what can explain it.
local SLOW_S, MOST_SLOW_LINES = 0.2, 50
local slow_lines = 0
function U.timed(what, about, run, ...)
    local started = os.clock()
    local ok, problem = pcall(run, ...)
    local took = os.clock() - started
    if took >= SLOW_S and slow_lines < MOST_SLOW_LINES then
        slow_lines = slow_lines + 1
        U.log(string.format("slow: %s took %.2f s (%s, Lua uses %.0f MB)", what, took, about(), collectgarbage("count") / 1024))
    end
    return ok, problem
end

-- Turns the keys of the game's menus on or off. The mouse keeps working. Returns false outside a world.
function U.set_menu_keys(on)
    local controller = U.local_controller()
    if not controller then return false end
    U.library("PalUIUtility"):SetEnableCommonUIInput(controller, FName(TYPING), on)
    return true
end

return U
