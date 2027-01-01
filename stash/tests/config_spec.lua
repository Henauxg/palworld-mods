-- Loads the real config.lua with a stand-in for data\config.lua.
local T = {}
local function load_with(text)
    local path, open, real_dofile = os.tmpname(), io.open, dofile
    local file = open(path, "w") file:write(text) file:close()
    io.open = function(name, mode) return open(name:find("data/config.lua", 1, true) and path or name, mode) end
    dofile = function() return real_dofile(path) end
    package.loaded.defaults = nil
    local ok, config = pcall(loadfile(SCRIPTS .. "/config.lua"))
    io.open, dofile = open, real_dofile
    os.remove(path)
    assert(ok, config)
    return config
end

function T.own_settings_change_only_what_they_name()
    local config = load_with('return { keys = { restock = "F3" }, keep_lists = { "Raid" }, ignore_gold = false }')
    assert(config.keys.restock == "F3" and config.keys.deposit == "F6" and config.ignore_gold == false)
    assert(#config.keep_lists == 1 and config.keep_lists[1] == "Raid" and config.storage_tag == "[S]")
    assert(#load_with("return { keep_lists = {} }").keep_lists == 0)
end
function T.a_mistake_gives_the_normal_settings()
    for _, text in ipairs({ "return {", "return 5", "" }) do assert(load_with(text).keys.restock == "F4", text) end
end
return T
