-- The search field in the Palbox: reads the box, shows the matches, and opens the page a Pal is on.
local game = require("game")
local pals = require("pals")
local ui = require("ui")

local P = {}

local WINDOW = "palbox"
local TYPING_TICKS = 8        -- wait for more letters before searching
local SLOTS_PER_TICK = 60
local FRESH_TICKS = 300       -- how long a read of the box can be used again
local FRESH_TICKS_JOINED = 60 -- the same while the host is still sending the other pages
local MOST_SHOWN = 30
local COLUMNS = 6             -- Pals in a row of the box
local MARK_TICKS = 3          -- the game needs a moment to fill the page
local MARK_TRIES = 20
local GENDERS = { "Male", "Female" }

local tick = 0
local typed                   -- the text in the field, or nil when the Palbox is closed
local due                     -- when to search, or nil when the results are up to date
local reader, box             -- the read in progress, and the last finished one: { pals, at }
local rows = {}
local read_due = false
local syncing = false
local marked                  -- { pal, due, tries, page }: the Pal to mark, and the page it was marked on once that is done

local function player()
    local controller = game.local_controller()
    return controller and game.player(controller)
end

-- A PC that joined only knows the page it shows, until it asks the host for all of them.
local function sync(on)
    local me = player()
    if not me then syncing = false end    -- the world closed
    if syncing == on or not me or game.is_host(me.controller) then return end
    syncing = on
    game.sync_palbox(me, on)
end

local function title_of(pal)
    local own = pal.nickname ~= "" and pal.nickname ~= pal.species
    return pal.species .. (own and " (" .. pal.nickname .. ")" or "")
end

local function place_of(pal)
    return "Box " .. pal.page + 1 .. ", row " .. pal.position // COLUMNS + 1 .. ", column " .. pal.position % COLUMNS + 1
end

local function show(conditions, names)
    local found, work = pals.find(box.pals, conditions, game.work_rank)
    rows = {}
    for i = 1, math.min(#found, MOST_SHOWN) do
        local pal = found[i]
        rows[i] = { pal = pal, name = title_of(pal), level = pal.level, gender = GENDERS[pal.gender] or "-",
            works = pals.works_text(pal, names, game.work_rank, work), place = "Box " .. pal.page + 1 }
    end
    local text = #found == 0 and "No Pal in your Palbox matches." or #found .. " of your " .. #box.pals .. " Pals match."
    if #found > #rows then text = text .. " These are the first " .. #rows .. "." end
    P.before_open()
    ui.clear(WINDOW)
    ui.open_panel(WINDOW, { title = "Palbox search", buttons = { { command = "close" } },
        lines = { { style = "text", text = text } }, layout = "pals", rows = rows, headings = { name = "Pal" } })
end

local function search()
    local me = player()
    if not me then return end
    local names = game.work_names(me.pawn)
    local conditions = pals.parse(typed, names)
    if not conditions then
        due = nil
        return ui.close_panel()
    end
    due = nil
    show(conditions, names)
end

local function unmark()
    if marked then game.unmark_pals() end
    marked = nil
end

local function step()
    if read_due then
        local me = player()
        if not me then return end
        read_due, reader = false, game.palbox_reader(me)
    end
    if reader and game.read_palbox(reader, SLOTS_PER_TICK) then box, reader = { pals = reader.pals, at = tick }, nil end
    if marked and tick >= marked.due then
        marked.due = tick + MARK_TICKS
        if not marked.page then
            local done = game.mark_pal(marked.pal)
            marked.tries = marked.tries + 1
            if done then
                marked.page = game.palbox_page()
            elseif marked.tries == MARK_TRIES then
                game.log("could not mark the Pal in the Palbox")
                marked = nil
            end
        elseif game.palbox_page() ~= marked.page then
            unmark()
        end
    end
    if due and tick >= due and not reader then search() end
end

local function is_old() return not box or tick - box.at > (syncing and FRESH_TICKS_JOINED or FRESH_TICKS) end

-- Runs before a panel opens, so another panel can save its changes first.
function P.before_open() end

-- `text` is "" when the Palbox opens and nil when it closes. The box is read right away, so the first search is quick.
function P.on_text(text)
    if text then unmark() end
    typed, due = text, text and tick + TYPING_TICKS
    if not text then reader, box, rows = nil, nil, {} end
    sync(text ~= nil)
    read_due = text ~= nil and not reader and is_old()
end

function P.on_command(command)
    if command == "search" and typed then read_due, due = true, tick end
end

-- The panel covers the box, so it closes and the place stays under the search field.
function P.on_row(index)
    local pal = rows[index] and rows[index].pal
    if not pal then return end
    local opened = game.open_palbox_page(pal)
    if opened then marked = { pal = pal, due = tick + MARK_TICKS, tries = 0 } end
    ui.close_panel()
    ui.clear(WINDOW)
    ui.add(WINDOW, title_of(pal) .. ": " .. place_of(pal), "good")
    if not opened then ui.add(WINDOW, "The game did not open that page.", "problem") end
end

function P.tick()
    tick = tick + 1
    if not typed then return end
    local ok, problem = pcall(step)
    if ok then return end
    read_due, due, reader, box, marked = false, nil, nil, nil, nil
    game.log("Palbox search failed: " .. tostring(problem))
    if typed ~= "" then ui.add(WINDOW, "The search failed. The log has the reason.", "problem") end
end

return P
