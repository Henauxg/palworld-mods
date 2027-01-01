-- Runs palbox.lua against a fake game and interface.
local function boot(host)
    local w = { syncs = {}, reads = 0, answers = {}, host = host ~= false, pals = {} }
    for i = 1, 40 do w.pals[i] = { slot = i - 1, page = (i - 1) // 30, position = (i - 1) % 30, species = "Lamball", nickname = i == 32 and "Bob" or "", level = i, gender = 1 } end
    package.loaded.game = { log = function(t) w.log = t end, local_controller = function() return not w.gone and {} or nil end,
        player = function(c) return { controller = c, pawn = {} } end, is_host = function() return w.host end,
        sync_palbox = function(_, on) w.syncs[#w.syncs + 1] = tostring(on) end, work_names = function() return {} end, work_rank = function() return 0 end,
        palbox_reader = function() if w.broken then error("no box") end w.reads = w.reads + 1 return { left = 3, pals = w.pals } end,
        read_palbox = function(r) r.left = r.left - 1 return r.left == 0 end,
        mark_pal = function(pal) w.tries = (w.tries or 0) + 1 if w.tries <= (w.empty or 0) then return false end w.marked = pal.slot return true end, palbox_page = function() return w.page end, unmark_pals = function() w.marked = nil end,
        open_palbox_page = function(pal) w.page = pal.page return not w.stuck end }
    package.loaded.ui = { clear = function() w.answers = {} end, add = function(_, t, s) w.answers[#w.answers + 1] = s .. "=" .. t end,
        open_panel = function(_, c) w.content = c end, close_panel = function() w.content = nil end }
    local P = dofile(SCRIPTS .. "/palbox.lua")
    function w.run(n) for _ = 1, n or 20 do P.tick() end end
    function w.type(text) P.on_text(text) w.run() end
    return w, P
end
local T = {}
function T.waits_for_typing_to_stop_then_shows_the_matches()
    local w, P = boot()
    P.on_text("") w.run() assert(w.reads == 1 and not w.content, "read when it opens")
    for _, t in ipairs({ "l", "la", "lam" }) do P.on_text(t) w.run(2) end
    assert(not w.content) w.run()
    assert(w.reads == 1 and #w.content.rows == 30 and w.content.lines[1].text == "40 of your 40 Pals match. These are the first 30.", w.content.lines[1].text)
    w.type("bob") assert(w.reads == 1 and #w.content.rows == 1 and w.content.rows[1].place == "Box 2" and w.content.rows[1].name == "Lamball (Bob)")
    w.run(400) w.type("zzz") assert(w.content.lines[1].text:find("No Pal") and w.reads == 2, "an old read is not used again")
    w.type("") assert(w.content == nil)
end
function T.show_opens_the_page_and_keeps_the_place_on_the_screen()
    local w, P = boot()
    w.type("bob") P.on_row(1)
    assert(w.page == 1 and not w.content and w.answers[1] == "good=Lamball (Bob): Box 2, row 1, column 2")
    w.run() assert(w.marked == 31, "the Pal is marked once the page is there")
    P.on_command("search") w.run() assert(#w.content.rows == 1 and #w.answers == 0)
    w.stuck = true P.on_row(1) assert(w.answers[2]:find("did not open"))
    w.stuck = false w.type("bob") P.on_row(1) w.run() assert(w.marked == 31) w.page = 0 w.run() assert(w.marked == nil, "another page")
    w.type("bob") P.on_row(1) w.run() w.type(nil) assert(w.marked == 31) w.type("") assert(w.marked == nil, "opened again") w.stuck = true
    w.type("bo") assert(w.marked == nil) P.on_row(1) P.on_row(9) w.run() assert(w.marked == nil)
end
function T.marking_waits_for_the_page_and_gives_up_in_the_end()
    local w, P = boot() w.empty = 5
    w.type("bob") P.on_row(1) w.run(10) assert(not w.marked) w.run(20) assert(w.marked == 31 and w.tries == 6)
    w, P = boot() w.empty = 1000
    w.type("bob") P.on_row(1) w.run(200) assert(not w.marked and w.tries == 20 and w.log:find("could not mark"), w.log)
end
function T.only_a_joined_pc_asks_for_all_pages()
    local w = boot() w.type("") w.type(nil) assert(#w.syncs == 0)
    w = boot(false) w.type("") w.type("a") w.type(nil) assert(table.concat(w.syncs, " ") == "true false")
    w.type("") w.gone = true w.type(nil) w.gone = false w.type("") assert(table.concat(w.syncs, " ") == "true false true true")
end
function T.a_problem_is_told_once_and_the_next_search_works()
    local w = boot() w.broken = true w.type("") assert(#w.answers == 0) w.type("lam")
    assert(w.log:find("no box") and #w.answers == 1)
    w.broken = false w.type("lamb") assert(#w.content.rows == 30)
end
return T
