local W = require("wire")
local T = {}
local function same(a, b)
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end

function T.tables_survive_the_trip()
    local value = { type = "open", rows = { { item = "Wood", min = 0, max = -5, on = true }, { off = false } }, text = "Épée 100%\n{s3:}", empty = {} }
    local text = W.encode(value)
    assert(not text:find("[^ -~]"), "plain ASCII only")
    assert(same(W.decode(text), value))
end
function T.damaged_text_is_refused()
    local text = W.encode({ a = { "b", 12 } })
    for i = 1, #text - 1 do assert(W.decode(text:sub(1, i)) == nil, i) end
    for _, bad in ipairs({ "", "x", text .. "T", "{T}", "{s1:a", "s99:a", "ix;", ("{i1;"):rep(40) .. ("}"):rep(40) }) do
        local value, problem = W.decode(bad)
        assert(value == nil and problem, bad)
    end
    assert(not pcall(W.encode, { 1.5 }) and not pcall(W.encode, print))
end
return T
