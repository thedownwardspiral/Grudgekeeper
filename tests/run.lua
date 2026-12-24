-- Offline tests for the notes data layer (Notes.lua) and the Guild Grudge import (Import.lua).
-- Run from the repo root with Lua 5.1:
--   lua5.1 tests/run.lua
package.path = "tests/?.lua;" .. package.path
local say = print            -- the mock takes over print, to see what the addon says
local W = require("wow_mock")
W.dir = ""

local passed, failed = 0, 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok then
        passed = passed + 1
        say("PASS  " .. name)
    else
        failed = failed + 1
        say("FAIL  " .. name .. "\n      " .. tostring(err))
    end
end
local function eq(a, b, msg)
    if a ~= b then error((msg or "values differ") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end
local function count(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end
local function has(list, v)
    for _, x in ipairs(list) do
        if x == v then return true end
    end
    return false
end

-- every player by name alone since 2026-11-20 (GK.Lib): the mock lib still gives "Name-Realm", made plain
local ME, KARI, EDVARD = "Meyer", "Kari", "Edvard"
local GANK, NICE = "Gank Master", "Nina Nice"
local B = W.base

--- A message as the wire has it: fields joined with ';'.
local function msg(...)
    local parts = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        parts[i] = v == nil and "" or tostring(v)
    end
    return table.concat(parts, ";")
end

local function boot(opts)
    local GK, LIB = W.boot(opts)
    LIB.roster[ME] = { rankIndex = 5 }
    return GK, LIB
end

-- ---------------------------------------------------------------------------
-- Merging
-- ---------------------------------------------------------------------------
test("a note arrives, and a later version of it replaces it", function()
    local GK = boot()
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 10, "", "Toxic", "WARRIOR", "Orc", 60, "first"))
    local notes = GK.NotesOf(GANK)
    eq(#notes, 1)
    eq(notes[1].text, "first")
    eq(notes[1].tag, "Toxic")
    eq(notes[1].author, KARI)
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 20, "", "Toxic", "WARRIOR", "Orc", 60, "second"))
    eq(GK.NotesOf(GANK)[1].text, "second")
    eq(#GK.NotesOf(GANK), 1)
end)

test("an older or equal version is ignored", function()
    local GK = boot()
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 20, "", "", "", "", "", "newer"))
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 5, "", "", "", "", "", "older"))
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 20, "", "", "", "", "", "same time"))
    eq(GK.NotesOf(GANK)[1].text, "newer")
end)

test("a delete is a tombstone that a late older version can't undo", function()
    local GK = boot()
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 10, "", "", "", "", "", "rude"))
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 20, 1))
    eq(#GK.NotesOf(GANK), 0)
    eq(GK.IsNoted(GANK), false)
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 15, "", "", "", "", "", "rude"))
    eq(#GK.NotesOf(GANK), 0, "the late version stays dead")
    local rec = GK.Person(GANK).notes[KARI][7]
    assert(rec.del and rec.text == nil, "the tombstone holds no text")
end)

test("tombstones are pruned after 30 days, and then a player with nothing left goes", function()
    local GK = boot()
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B, "", "", "", "", "", "rude"))
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 1, 1))
    eq(GK.PruneNotes(), 0, "too young")
    assert(GK.Person(GANK), "still there")
    W.advance(31 * 24 * 3600)
    assert(GK.PruneNotes() >= 1, "pruned")
    eq(GK.Person(GANK), nil)
end)

test("the author is the sender: nobody writes or deletes another player's note", function()
    local GK = boot()
    W.receive(GK, EDVARD, msg("N", 1, GANK, 7, B + 10, "", "", "", "", "", "Edvard's note"))
    -- Kari sends a delete for the same id: it is Kari's own record 7, not Edvard's
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 20, 1))
    local notes = GK.NotesOf(GANK)
    eq(#notes, 1)
    eq(notes[1].author, EDVARD)
    eq(notes[1].text, "Edvard's note")
    -- an extra field that names an author means nothing
    W.receive(GK, KARI, msg("N", 1, GANK, 8, B + 30, "", "", "", "", "", "mine", EDVARD))
    eq(GK.NotesOf(GANK)[1].author, KARI)
end)

test("a message from someone outside the guild channel, or from me, or of another version, is dropped", function()
    local GK = boot()
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B, "", "", "", "", "", "x"), "WHISPER")
    W.receive(GK, ME, msg("N", 1, GANK, 7, B, "", "", "", "", "", "x"))
    W.receive(GK, KARI, msg("N", 2, GANK, 7, B, "", "", "", "", "", "x"))
    W.receive(GK, KARI, "garbage")
    W.receive(GK, KARI, msg("N", 1, "", 7, B, "", "", "", "", "", "x"))         -- a key with no name
    eq(count(GK.Store().people), 0)
end)

-- ---------------------------------------------------------------------------
-- Limits and cleaning
-- ---------------------------------------------------------------------------
test("text and tags are cleaned and capped on the way in", function()
    local GK = boot()
    local long = string.rep("a", 300)
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", string.rep("t", 40), "WARRIOR", "Orc", 60, long))
    local n = GK.NotesOf(GANK)[1]
    eq(#n.text, 200)
    eq(#n.tag, 24)
    W.receive(GK, KARI, msg("N", 1, GANK, 2, B, "", "", "", "", "", "|cffff0000red|r and |Hlink|h\1control"))
    for _, note in ipairs(GK.NotesOf(GANK)) do
        assert(not note.text:find("|", 1, true), "no escape codes: " .. note.text)
        assert(not note.text:find("%c"), "no control characters")
    end
end)

test("a note with no text and no tag is dropped; a bad class or level is not believed", function()
    local GK = boot()
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "", "WARRIOR", "", "", ""))
    eq(count(GK.Store().people), 0)
    W.receive(GK, KARI, msg("N", 1, GANK, 2, B, "", "", "NOTACLASS", "Orc", 9000, "hello"))
    local p = GK.Person(GANK)
    eq(p.c, nil)
    eq(p.l, nil)
    eq(p.r, "Orc")
end)

test("a player learned from a message never overwrites what we saw", function()
    local GK = boot()
    GK.AddNote(GANK, "mine", nil, nil, { c = "MAGE", l = 50 })
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "", "WARRIOR", "Orc", 60, "hello"))
    eq(GK.Person(GANK).c, "MAGE")
    eq(GK.Person(GANK).l, 50)
    eq(GK.Person(GANK).r, "Orc", "filled in, because we had none")
end)

test("20 live notes per author per player", function()
    local GK = boot()
    for i = 1, 25 do W.receive(GK, KARI, msg("N", 1, GANK, i, B + i, "", "", "", "", "", "note " .. i)) end
    eq(#GK.NotesOf(GANK), 20)
    -- one of the 20 can still be edited
    W.receive(GK, KARI, msg("N", 1, GANK, 3, B + 100, "", "", "", "", "", "edited"))
    eq(#GK.NotesOf(GANK), 20)
    -- and a deleted one makes room
    W.receive(GK, KARI, msg("N", 1, GANK, 4, B + 101, 1))
    W.receive(GK, KARI, msg("N", 1, GANK, 30, B + 102, "", "", "", "", "", "new"))
    eq(#GK.NotesOf(GANK), 20)
    -- another author has 20 of their own
    W.receive(GK, EDVARD, msg("N", 1, GANK, 1, B, "", "", "", "", "", "his"))
    eq(#GK.NotesOf(GANK), 21)
end)

test("500 people", function()
    local GK = boot()
    for i = 1, 520 do W.receive(GK, KARI, msg("N", 1, "Player" .. i .. "-Realm", 1, B + i, "", "", "", "", "", "x")) end
    eq(count(GK.Store().people), 500)
end)

test("I can't write a 201st character, a 25th tag character, or a 21st note", function()
    local GK = boot()
    local n = GK.AddNote(GANK, string.rep("x", 250), string.rep("y", 40))
    eq(#n.text, 200)
    eq(#n.tag, 24)
    for _ = 1, 19 do assert(GK.AddNote(GANK, "note")) end
    local none, why = GK.AddNote(GANK, "one too many")
    eq(none, nil)
    assert(why and why:find("20"), "says why")
    eq(select(1, GK.AddNote(GANK, "   ", "  ")), nil, "nothing to say")
end)

-- ---------------------------------------------------------------------------
-- Lists
-- ---------------------------------------------------------------------------
test("two authors put a player on different lists, and each moves only their own mark", function()
    local GK = boot()
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B + 1, "", "WARRIOR", "Orc", 60))
    W.receive(GK, EDVARD, msg("N", 1, GANK, 1, B + 2, "", "Kind", "", "", "", "a note, no mark"))
    local lists = GK.ListsOf(GANK)
    eq(#lists.watch, 1)
    eq(lists.watch[1], KARI)
    eq(lists.kos, nil, "no Marked since 2026-11-22: Edvard's note without a mark puts Gank on no list")
    eq(#lists.kudos, 0)
    W.receive(GK, EDVARD, msg("L", 1, GANK, "kudos", B + 3))
    lists = GK.ListsOf(GANK)
    eq(lists.kudos[1], EDVARD)
    eq(lists.watch[1], KARI, "Kari's mark didn't move")
    -- my own
    eq(GK.SetMark(GANK, "watch"), true)
    eq(GK.MyMark(GANK), "watch")
    lists = GK.ListsOf(GANK)
    eq(#lists.watch, 2)
    eq(GK.SetMark(GANK, nil), true)
    eq(GK.MyMark(GANK), nil)
    eq(#GK.ListsOf(GANK).watch, 1)
    eq(GK.SetMark(GANK, "enemies"), false, "no such list")
    eq(GK.SetMark(GANK, "kos"), false, "nor Marked, since 2026-11-22")
end)

test("a removed mark stays removed against a late older one", function()
    local GK = boot()
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B + 10))
    W.receive(GK, KARI, msg("L", 1, GANK, "", B + 20, 1))
    W.receive(GK, KARI, msg("L", 1, GANK, "kudos", B + 15))
    local lists = GK.ListsOf(GANK)
    eq(#lists.watch + #lists.kudos, 0)
end)

test("PeopleOn gathers a list with the latest time, the score, the tags and whether it is mine", function()
    local GK = boot()
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + 10, "", "Scammer", "", "", "", "took my gold"))
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B + 12))
    W.receive(GK, EDVARD, msg("N", 1, GANK, 5, B + 50, "", "Helpful", "", "", "", "kind"))
    W.receive(GK, EDVARD, msg("L", 1, GANK, "kudos", B + 51))
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 1, 1, B + 60))
    local watch = GK.PeopleOn("watch")
    eq(#watch, 1)
    eq(watch[1].key, GANK)
    eq(watch[1].ts, B + 12, "Edvard's later kudos note isn't the Shame list's news")
    eq(watch[1].score, 1)
    eq(#watch[1].tags, 1)
    eq(watch[1].tags[1], "Scammer")
    eq(watch[1].mine, false)
    eq(watch[1].person, GK.Person(GANK))
    eq(GK.PeopleOn("kudos")[1].tags[1], "Helpful")
    eq(#GK.PeopleOn("kos"), 0)
    GK.AddNote(GANK, "I think so too", nil, "watch")
    watch = GK.PeopleOn("watch")
    eq(watch[1].mine, true)
    eq(#watch[1].authors, 2)
end)

test("a tag's icon and text: the preset's own, the note for a custom tag, nothing for no tag", function()
    local GK = boot()
    eq(GK.TagIcon("Ninja looter"), "Interface\\Icons\\Ability_Stealth")
    eq(GK.TagIcon("Fun to group with"), "Interface\\Icons\\INV_Drink_04")
    eq(GK.TagIcon("Bad at tanks"), "Interface\\Icons\\INV_Misc_Note_01")
    eq(GK.TagIcon(nil), nil)
    eq(GK.TagIcon(""), nil)
    for _, list in pairs(GK.TAGS) do
        for _, tag in ipairs(list) do assert(GK.TagIcon(tag) ~= "Interface\\Icons\\INV_Misc_Note_01", tag) end
    end
    eq(GK.TagText("Toxic"), "|TInterface\\Icons\\Spell_Nature_NullifyPoison:14:14|t Toxic")
    eq(GK.TagText("Toxic", 12), "|TInterface\\Icons\\Spell_Nature_NullifyPoison:12:12|t Toxic")
    eq(GK.TagText("Zen"), "|TInterface\\Icons\\INV_Misc_Note_01:14:14|t Zen")
    eq(GK.TagText(nil), "")
end)

test("a medal: the tag's own for every preset on its list, the list's plain one for a custom tag or none", function()
    local GK = boot()
    local M = "Interface\\AddOns\\Grudgekeeper\\Media\\"
    eq(GK.Medal("kudos", "Kind"), M .. "kudos_kind")
    eq(GK.Medal("kudos", "Fun to group with"), M .. "kudos_fun_to_group_with")
    eq(GK.Medal("kudos", "Bad at tanks"), M .. "kudos_plain")
    eq(GK.Medal("kudos", nil), M .. "kudos_plain")
    eq(GK.Medal("watch", "Ninja looter"), M .. "shame_ninja_looter")
    eq(GK.Medal("watch", "Stole my mount"), M .. "shame_plain")
    eq(GK.Medal("watch", nil), M .. "shame_plain")
    eq(GK.Medal("watch", "Kind"), M .. "shame_plain")
    for list, tags in pairs(GK.TAGS) do
        for _, tag in ipairs(tags) do assert(not GK.Medal(list, tag):find("_plain$"), tag) end
    end
end)

test("every medal the plates can ask for has its file in Media", function()
    local GK = boot()
    local function has(path)
        local file = "Media/" .. path:match("Media\\(.+)$") .. ".tga"
        local f = io.open(file, "rb")
        assert(f, "missing " .. file)
        f:close()
    end
    for list, tags in pairs(GK.TAGS) do
        for _, tag in ipairs(tags) do has(GK.Medal(list, tag)) end
        has(GK.Medal(list, nil))
    end
end)

test("the medal row: most given first, newest first on a tie, three at most and a count of the rest", function()
    local GK = boot()
    local row, more = GK.MedalRow({ "Kind", "Helpful", "Skilled" }, { Kind = 1, Helpful = 2, Skilled = 1 })
    eq(table.concat(row, ","), "Helpful,Kind,Skilled")
    eq(more, 0)
    row, more = GK.MedalRow({ "A", "B", "C", "D", "E" }, {})
    eq(table.concat(row, ","), "A,B,C")
    eq(more, 2)
    row, more = GK.MedalRow({}, {})
    eq(#row, 0)
    eq(more, 0)
end)

test("a preset tag's list; a kudos preset from an older client is not offered as a typed Shame tag", function()
    local GK = boot()
    eq(GK.TagList("Toxic"), "watch")
    eq(GK.TagList("Helpful"), "kudos")
    eq(GK.TagList("Bad at tanks"), nil)
    -- a kudos note left behind when its author moves the player to Shame is not offered as a typed Shame tag
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "Helpful", "", "", "", "x"))
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B))
    assert(not has(GK.KnownTags("watch"), "Helpful"))
    eq(#GK.KnownTags("watch"), #GK.TAGS.watch)
end)

test("one author can put a player on both lists: the newest leads, the other goes as L field 10", function()
    local GK = boot()
    GK.AddNote(GANK, nil, "Kind", "kudos")
    GK.AddNote(GANK, nil, "Toxic", "watch")
    eq(GK.ListsOf(GANK).watch[1], ME)
    eq(GK.ListsOf(GANK).kudos[1], ME)
    eq(GK.MyMark(GANK), "watch", "the list put on last leads: the one an older client reads")
    local p = GK.Person(GANK)
    eq(GK.NotesEncode.L(GANK, p.marks[ME], p), msg("L", 1, GANK, "watch", p.marks[ME].ts, "", "", "", "", "kudos"))
    -- taking one off leaves the other, which then leads
    GK.PutOn(GANK, "watch", false)
    eq(GK.MyMark(GANK), "kudos")
    eq(#GK.ListsOf(GANK).watch, 0)
    GK.PutOn(GANK, "watch", true)
    GK.PutOn(GANK, "kudos", false)
    eq(GK.MyMark(GANK), "watch")
    eq(#GK.ListsOf(GANK).kudos, 0)
    -- /grudge move: this list and no other
    GK.PutOn(GANK, "kudos", true)
    GK.SetMark(GANK, "kudos")
    eq(#GK.ListsOf(GANK).watch, 0)
    eq(GK.ListsOf(GANK).kudos[1], ME)
end)

test("a mark with field 10 puts its author on both lists; an older client's mark, with none, on one", function()
    local GK = boot()
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B, "", "", "", "", "kudos"))
    eq(GK.ListsOf(GANK).watch[1], KARI)
    eq(GK.ListsOf(GANK).kudos[1], KARI)
    W.receive(GK, KARI, msg("L", 1, GANK, "kudos", B + 1, "", "", "", ""))
    eq(#GK.ListsOf(GANK).watch, 0, "an older client moves the mark, as it always did")
    eq(GK.ListsOf(GANK).kudos[1], KARI)
    W.receive(GK, KARI, msg("L", 1, NICE, "kudos", B, "", "", "", "", "kos"))
    eq(#GK.ListsOf(NICE).watch, 0, "an unknown second list is none")
    eq(GK.ListsOf(NICE).kudos[1], KARI)
end)

test("a note keeps its list (N field 12); an older client's goes by its preset tag, else its author's last list", function()
    local GK = boot()
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B, "", "", "", "", "kudos"))
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + 1, "", "Bad at tanks", "", "", "", "x", "kudos"))
    W.receive(GK, KARI, msg("N", 1, GANK, 2, B + 2, "", "Helpful", "", "", "", "y"))
    W.receive(GK, KARI, msg("N", 1, GANK, 3, B + 3, "", "Moody", "", "", "", "z"))
    local by = {}
    for _, n in ipairs(GK.NotesOf(GANK)) do by[n.id] = n.list end
    eq(by[1], "kudos", "its own list, though the tag is typed")
    eq(by[2], "kudos", "an older client's preset: its tag says")
    eq(by[3], "watch", "an older client's typed tag: the list Kari put them on last")
    eq(table.concat(GK.PeopleOn("kudos")[1].tags, ","), "Helpful,Bad at tanks")
    eq(table.concat(GK.PeopleOn("watch")[1].tags, ","), "Moody")
    -- and mine goes out with it
    local n = GK.AddNote(GANK, "fine", "Bad at tanks", "kudos")
    eq(GK.Person(GANK).notes[ME][n.id].list, "kudos")
end)

test("a note I write can put the player on a list, and I can delete only my own", function()
    local GK = boot()
    local n = GK.AddNote(GANK, "took my gold", "Scammer", "watch", { c = "ROGUE", l = 60 })
    assert(n and n.mine and n.id)
    eq(GK.MyMark(GANK), "watch")
    eq(GK.Person(GANK).c, "ROGUE")
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "", "", "", "", "hers"))
    eq(GK.DeleteNote(GANK, 1), false, "Kari's note id 1 is not mine")
    eq(#GK.NotesOf(GANK), 2)
    eq(GK.DeleteNote(GANK, n.id), true)
    eq(#GK.NotesOf(GANK), 1)
    eq(GK.NotesOf(GANK)[1].author, KARI)
    eq(GK.DeleteNote(GANK, n.id), false, "already gone")
end)

test("notes come newest first", function()
    local GK = boot()
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + 30, "", "", "", "", "", "middle"))
    W.receive(GK, EDVARD, msg("N", 1, GANK, 1, B + 10, "", "", "", "", "", "oldest"))
    W.receive(GK, KARI, msg("N", 1, GANK, 2, B + 50, "", "", "", "", "", "newest"))
    local notes = GK.NotesOf(GANK)
    eq(notes[1].text, "newest")
    eq(notes[2].text, "middle")
    eq(notes[3].text, "oldest")
end)

-- ---------------------------------------------------------------------------
-- Votes
-- ---------------------------------------------------------------------------
test("votes: one per player, changeable, takeable back", function()
    local GK = boot()
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 1, "", "", "", "", "", "hers"))
    eq(GK.VoteNote(GANK, KARI, 7, 1), true)
    eq(GK.NoteScore(GANK, KARI, 7), 1)
    eq(GK.MyNoteVote(GANK, KARI, 7), 1)
    eq(GK.VoteNote(GANK, KARI, 7, -1), true)
    eq(GK.NoteScore(GANK, KARI, 7), -1, "changed, not added")
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 7, 1, B + 5))
    eq(GK.NoteScore(GANK, KARI, 7), 0)
    eq(GK.VoteNote(GANK, KARI, 7, 0), true)
    eq(GK.NoteScore(GANK, KARI, 7), 1, "mine taken back, Edvard's stays")
    eq(GK.MyNoteVote(GANK, KARI, 7), 0)
    eq(GK.NotesOf(GANK)[1].score, 1)
end)

test("votes: not on my own note, not on a note nobody has, not with a strange value", function()
    local GK = boot()
    local n = GK.AddNote(GANK, "mine")
    eq(GK.VoteNote(GANK, ME, n.id, 1), false)
    eq(GK.VoteNote(GANK, KARI, 99, 1), false)
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B, "", "", "", "", "", "hers"))
    eq(GK.VoteNote(GANK, KARI, 7, 5), false)
    eq(GK.NoteScore(GANK, KARI, 7), 0)
end)

test("votes: the author can't vote on their own note by message either; a late older vote is ignored", function()
    local GK = boot()
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B, "", "", "", "", "", "hers"))
    W.receive(GK, KARI, msg("V", 1, GANK, KARI, 7, 1, B + 1))
    eq(GK.NoteScore(GANK, KARI, 7), 0)
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 7, -1, B + 10))
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 7, 1, B + 5))
    eq(GK.NoteScore(GANK, KARI, 7), -1)
    -- the voter is the sender: nobody votes in another name
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 7, 1, B + 20, EDVARD))
    eq(GK.NoteScore(GANK, KARI, 7), 1)
    eq(count(GK.Person(GANK).votes[KARI .. "#7"]), 1)
end)

-- Votes kept from before 2026-11-20 had their realm: the note's "Name-Realm#id" and each voter's "Name-Realm".
-- Keys v4 never looked inside them (dakristia's issue #12); v5 does, once.
test("votes kept with a realm move to the name alone at login, once, the newer per voter", function()
    local R = "-CAMWOWEU4Realm4PvP"
    local old = { n = GANK, marks = {}, notes = { [KARI] = { [7] = { text = "hers", ts = B } } }, votes = {
        [KARI .. R .. "#7"] = {
            [EDVARD .. R] = { v = 1, ts = B + 5 },
            [ME .. R] = { v = -1, ts = B + 3 },
            [KARI .. R] = { v = 1, ts = B + 4 },          -- on her own note: no vote
        },
        [KARI .. "#7"] = { [EDVARD] = { v = -1, ts = B + 9 } },
    } }
    local GK = boot({ me = ME, db = { keys = 4, guilds = { Guild = { board = {}, orders = {}, wanted = {}, slain = {},
        tormentors = {}, enemyGuilds = {}, feed = {}, people = { [GANK] = old }, nextId = 1 } } } })
    local votes = GK.Person(GANK).votes
    eq(count(votes), 1, "one group for the note, by name alone")
    eq(count(votes[KARI .. "#7"]), 2, "Edvard once, me once, and Kari on her own note not at all")
    eq(GK.NoteScore(GANK, KARI, 7), -2, "Edvard's newer vote and mine")
    eq(GK.MyNoteVote(GANK, KARI, 7), -1, "my old vote is mine")
    eq(GK.db.keys, 5)
    votes[KARI .. "#7"]["Gank" .. R] = { v = 1, ts = B + 1 }
    GK.RekeyStores()
    eq(votes[KARI .. "#7"]["Gank" .. R] ~= nil, true, "done once: a second login leaves the votes alone")
end)

test("a vote on a player we know nothing of is dropped", function()
    local GK = boot()
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 7, 1, B))
    eq(count(GK.Store().people), 0)
end)

-- ---------------------------------------------------------------------------
-- Sending
-- ---------------------------------------------------------------------------
test("a Q goes out about ten seconds after login, and only once", function()
    local GK = boot()
    W.advance(9)
    eq(#W.sent, 0)
    W.advance(2)
    eq(#W.sent, 1)
    eq(W.sent[1].text, "Q;1")
    eq(W.sent[1].prefix, "GrudgeNotes")
    eq(W.sent[1].dist, "GUILD")
    W.advance(60)
    eq(#W.sent, 1)
    assert(W.comm.GrudgeNotes, "listening on the prefix")
end)

test("nothing is sent out of a guild or in test mode", function()
    local GK = boot({ inGuild = false })
    W.advance(15)
    GK.AddNote(GANK, "hello")
    eq(#W.sent, 0)
    local GK2 = boot()
    GK2.testMode = true
    GK2.AddNote(GANK, "hello")
    W.advance(15)
    eq(#W.sent, 0)
    eq(#GK2.NotesOf(GANK), 1, "still kept")
end)

test("live changes go out through the queue, and tell the windows", function()
    local GK = boot()
    local before = W.changes
    local n = GK.AddNote(GANK, "took my gold", "Scammer", "watch", { c = "ROGUE", l = 60 })
    eq(#W.sent, 1, "the first goes at once")
    W.advance(1)
    local sent = W.takeSent()
    eq(#sent, 2)
    eq(sent[1].text, msg("N", 1, GANK, n.id, B, "", "Scammer", "ROGUE", "", 60, "took my gold", "watch"))
    eq(sent[2].text, msg("L", 1, GANK, "watch", B, "", "ROGUE", "", 60, ""))
    assert(W.changes > before, "Changed was called")
    GK.DeleteNote(GANK, n.id)
    W.advance(2)
    eq(W.takeSent()[1].text, msg("N", 1, GANK, n.id, B + 1, 1, "", "ROGUE", "", 60, "", ""))
    GK.SetMark(GANK, nil)
    W.advance(2)
    eq(W.takeSent()[1].text, msg("L", 1, GANK, "", B + 3, 1, "ROGUE", "", 60, ""))
end)

test("a Q is answered with my own records only, after 2 to 6 seconds, once per 30 seconds", function()
    local GK = boot()
    W.advance(11)
    W.takeSent()
    GK.AddNote(GANK, "mine", "Toxic", "watch")
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "", "", "", "", "Kari's note"))
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B))
    eq(GK.VoteNote(GANK, KARI, 1, 1), true)
    W.advance(10)
    W.takeSent()
    W.receive(GK, KARI, "Q;1")
    W.advance(1.5)
    eq(#W.sent, 0, "not before 2 seconds")
    W.advance(10)
    local sent = W.takeSent()
    -- my N, L and V, and not Kari's N or L
    eq(#sent, 3)
    local kinds = {}
    for _, m in ipairs(sent) do
        kinds[#kinds + 1] = m.text:sub(1, 1)
        assert(not m.text:find("Kari's note", 1, true), "never someone else's record")
    end
    eq(table.concat(kinds), "NLV", "players before the votes on them")
    W.receive(GK, EDVARD, "Q;1")
    W.advance(10)
    eq(#W.sent, 0, "asked again within 30 seconds: no second answer yet")
    W.advance(30)
    -- an ask in the half minute used to get nothing at all: Edvard, logging in just after Kari, heard
    -- none of our notes (2026-11-07)
    eq(#W.sent, 3, "...but one once the half minute is over")
    W.receive(GK, KARI, "Q;1")
    W.receive(GK, EDVARD, "Q;1")
    W.advance(60)
    eq(#W.sent, 6, "two asks in one half minute: one answer for both")
end)

test("a Q reply is capped at 150, newest first, two a second", function()
    local GK = boot()
    W.advance(11)
    -- 160 notes of mine on 8 players, one second apart
    for p = 1, 8 do
        for i = 1, 20 do
            W.advance(1)
            assert(GK.AddNote("Player" .. p .. "-Realm", "p" .. p .. " n" .. i))
        end
    end
    W.takeSent()
    local start = W.clock
    W.receive(GK, KARI, "Q;1")
    W.advance(120)
    local sent = W.takeSent()
    eq(#sent, 150)
    local perMoment, last = {}, 0
    for _, m in ipairs(sent) do
        perMoment[m.at] = (perMoment[m.at] or 0) + 1
        last = math.max(last, m.at)
    end
    for at, n in pairs(perMoment) do assert(n <= 2, "at most 2 at one moment, got " .. n .. " at " .. at) end
    assert(last - start >= 74, "150 messages at 2 a second take 75 seconds, took " .. (last - start))
    -- the ten oldest notes are the ones left out
    local text = {}
    for _, m in ipairs(sent) do text[#text + 1] = m.text end
    local all = table.concat(text, "\n")
    assert(not all:find("p1 n1;", 1, true) and not all:find("p1 n10;", 1, true), "oldest left out")
    assert(all:find("p8 n20", 1, true), "newest kept")
end)

test("a reply is not made in test mode", function()
    local GK = boot()
    GK.AddNote(GANK, "mine")
    W.takeSent()
    GK.testMode = true
    W.receive(GK, KARI, "Q;1")
    W.advance(10)
    eq(#W.sent, 0)
end)

-- ---------------------------------------------------------------------------
-- Every message type, from one client to another
-- ---------------------------------------------------------------------------
test("every message type survives the trip from my client to another", function()
    -- the first client
    local GK = boot()
    local sent = {}
    local function flush()
        W.advance(30)                       -- the queue lets two a second out
        for _, m in ipairs(W.takeSent()) do sent[#sent + 1] = m.text end
    end
    local n1 = GK.AddNote(GANK, "took my gold", "Scammer", "watch", { c = "ROGUE", r = "Orc", l = 60 })
    local n2 = GK.AddNote(NICE, "great healer", "Great healer", "kudos")
    local n3 = GK.AddNote("Old Foe-Realm", "gone again")
    GK.DeleteNote("Old Foe-Realm", n3.id)
    GK.SetMark(NICE, nil)
    flush()
    -- a vote needs someone else's note; give both clients Kari's
    local kariNote = msg("N", 1, GANK, 5, B, "", "", "", "", "", "Kari's note")
    W.receive(GK, KARI, kariNote)
    GK.VoteNote(GANK, KARI, 5, 1)
    GK.VoteNote(GANK, KARI, 5, -1)
    flush()
    sent[#sent + 1] = GK.NotesEncode.Q()
    local want = {}
    for _, key in ipairs({ GANK, NICE, "Old Foe-Realm" }) do
        want[key] = { notes = GK.NotesOf(key), mark = GK.MyMark(key) }
    end

    -- the other client, which hears them all from me
    local GK2 = boot({ me = "Other-Realm" })
    W.receive(GK2, KARI, kariNote)
    local kinds = {}
    for _, text in ipairs(sent) do
        kinds[text:sub(1, 1)] = true
        W.receive(GK2, ME, text)
    end
    for _, k in ipairs({ "N", "L", "V", "Q" }) do assert(kinds[k], "a " .. k .. " was sent") end
    for key, w in pairs(want) do
        local got = GK2.NotesOf(key)
        eq(#got, #w.notes, key .. " notes")
        for i, n in ipairs(got) do
            eq(n.text, w.notes[i].text)
            eq(n.tag, w.notes[i].tag)
            eq(n.author, w.notes[i].author)
            eq(n.ts, w.notes[i].ts)
            eq(n.id, w.notes[i].id)
        end
    end
    eq(GK2.ListsOf(GANK).watch[1], ME)
    eq(#GK2.ListsOf(NICE).kudos, 0, "the removed mark travelled")
    eq(GK2.Person(GANK).c, "ROGUE")
    eq(GK2.Person(GANK).r, "Orc")
    eq(GK2.Person(GANK).l, 60)
    eq(GK2.Person("Old Foe-Realm").notes[ME][n3.id].del, true, "the tombstone travelled")
    eq(GK2.NoteScore(GANK, KARI, 5), -1, "the last vote won")
end)

test("the encoders clean what they are given", function()
    local GK = boot()
    local text = GK.NotesEncode.N(GANK, 3, { ts = B, text = "a;b|c", tag = "x;y" }, { c = "MAGE", r = "Orc", l = 5 })
    eq(text, msg("N", 1, GANK, 3, B, "", "x,y", "MAGE", "Orc", 5, "a,b/c", ""))
end)

test("the nice names' old messages (M, G, H) are ignored, and keep nothing", function()
    local GK = boot()
    W.receive(GK, KARI, msg("M", 1, "Funny Name-Realm", B))
    W.receive(GK, KARI, msg("G", 1, "Funny Name-Realm", 1, B))
    W.receive(GK, KARI, msg("H", 1, "Funny Name-Realm", 1, B))
    eq(GK.Store().names, nil)
    eq(count(GK.Store().people), 0)
end)

-- ---------------------------------------------------------------------------
-- The import from Guild Grudge
-- ---------------------------------------------------------------------------
-- The shape of GuildGrudgeDB as GuildGrudge/Core.lua keeps it (see its "Data model" comment): entries by
-- lowercase key, notes with string ids and per-voter votes, and the nice names list (which Grudgekeeper
-- leaves behind: BACKLOG.md). Names are
-- "First Surname"; the player here is "Meyer Self".
local function sampleDB()
    local t = B - 5000
    return {
        settings = { alerts = true },
        entries = {
            ["ganker forever"] = {
                name = "Ganker Forever", class = "ROGUE", race = "Orc", raceFile = "Orc", sex = 2, level = 60,
                profileTs = t, lastSeen = t, lastSeenZone = "Barrens", lastSeenBy = "Kari Hansen",
                notes = {
                    ["Meyer Self-1-1"] = { id = "Meyer Self-1-1", author = "Meyer Self", ts = t + 10, zone = "Barrens",
                        text = "camped me at the FP", tag = "Griefer",
                        votes = { ["Kari Hansen"] = { v = 1, ts = t + 20 }, ["Edvard Eide"] = { v = 0, ts = t + 21 } } },
                    ["Kari Hansen-2-2"] = { id = "Kari Hansen-2-2", author = "Kari Hansen", ts = t + 30, zone = "",
                        text = "ganked my alt", votes = { ["Meyer Self"] = { v = -1, ts = t + 40 } } },
                    ["Kari Hansen-3-3"] = { id = "Kari Hansen-3-3", author = "Kari Hansen", ts = t + 31, zone = "",
                        text = "deleted one", deleted = true },
                },
                bounty = { poster = "Kari Hansen", reward = "50g", ts = t, claimedBy = "", claimedTs = 0 },
            },
            ["nina nice"] = {
                name = "Nina Nice", class = "PRIEST", race = "Human", raceFile = "Human", sex = 3, level = 70,
                list = "kudos", listTs = t + 60,
                notes = {
                    ["Kari Hansen-4-4"] = { id = "Kari Hansen-4-4", author = "Kari Hansen", ts = t + 50, zone = "",
                        text = "heals through anything", tag = "Great healer",
                        votes = { ["Meyer Self"] = { v = 1, ts = t + 55 } } },
                },
            },
            ["wanda watch"] = { name = "Wanda Watch", class = "MAGE", list = "watch", listTs = t + 70, notes = {} },
            ["bounty only"] = { name = "Bounty Only", notes = {},
                bounty = { poster = "Kari Hansen", reward = "1g", ts = t, claimedBy = "Edvard Eide", claimedTs = t } },
        },
        names = {
            ["funny name"] = { name = "Funny Name", by = "Meyer Self", ts = t + 5, class = "MAGE", race = "Gnome",
                raceFile = "Gnome", sex = 3, level = 20,
                votes = { ["Kari Hansen"] = { v = 1, ts = t + 6 }, ["Meyer Self"] = { v = 1, ts = t + 7 } } },
            ["third silly"] = { name = "Third Silly", by = "Kari Hansen", ts = t + 8,
                votes = { ["Meyer Self"] = { v = 1, ts = t + 9 } } },
            ["old name"] = { name = "Old Name", by = "Kari Hansen", ts = t + 8, deleted = true },
        },
    }
end

local IME, IKARI = "Meyer Self", "Kari Hansen"

test("import: notes, tags, lists and votes land under their authors; the nice names stay behind", function()
    local GK = boot({ me = IME, guildGrudge = sampleDB() })
    local counts = GK.ImportGuildGrudge()
    eq(counts.notes, 3)
    eq(counts.marks, 2)
    eq(counts.names, nil)
    eq(counts.votes, 3, "the three on notes, less the removed one")
    -- Ganker: my note and Kari's live one; no deleted one; no bounty
    local key = "Ganker Forever-Realm"
    local notes = GK.NotesOf(key)
    eq(#notes, 2)
    eq(notes[1].author, IKARI)
    eq(notes[1].text, "ganked my alt")
    eq(notes[1].score, -1)
    eq(notes[1].myVote, -1)
    eq(notes[2].author, IME)
    eq(notes[2].tag, "Griefer")
    eq(notes[2].score, 1, "Kari's vote counts, the removed one doesn't")
    eq(notes[2].mine, true)
    local p = GK.Person(key)
    eq(p.c, "ROGUE")
    eq(p.rf, "Orc")
    eq(p.sx, 2)
    eq(p.l, 60)
    local lists = GK.ListsOf(key)
    eq(lists.kos, nil, "Guild Grudge's kill-on-sight list: notes on no list since Marked went (2026-11-22)")
    eq(#lists.watch + #lists.kudos, 0)
    -- Nina: kudos, under the author of the note
    lists = GK.ListsOf("Nina Nice-Realm")
    eq(lists.kudos[1], IKARI)
    eq(#lists.kudos, 1)
    eq(GK.NotesOf("Nina Nice-Realm")[1].tag, "Great healer")
    -- Wanda: a list and no note: mine
    eq(GK.MyMark("Wanda Watch-Realm"), "watch")
    eq(GK.Person("Wanda Watch-Realm").c, "MAGE")
    -- the bounty-only entry is not brought over
    eq(GK.Person("Bounty Only-Realm"), nil)
    -- the nice names are not taken over
    eq(GK.Store().names, nil)
    eq(GK.Person("Funny Name-Realm"), nil)
    assert(GK.db.importedGG["Guild"], "marked done")
    eq(#W.printed, 1)
    assert(W.printed[1]:find(GK.TAG, 1, true), "says who")
    assert(W.printed[1]:find("3 notes"), W.printed[1])
end)

test("import: only my own records are ever sent", function()
    local GK = boot({ me = IME, guildGrudge = sampleDB() })
    GK.ImportGuildGrudge()
    W.receive(GK, KARI, "Q;1")
    W.advance(30)
    local sent = W.takeSent()
    local text = {}
    for _, m in ipairs(sent) do text[#text + 1] = m.text end
    local all = table.concat(text, "\n")
    assert(all:find("camped me at the FP", 1, true), "my note is sent")
    assert(not all:find("ganked my alt", 1, true), "Kari's isn't")
    assert(not all:find("heals through anything", 1, true), "Kari's isn't")
    assert(all:find("L;1;Wanda Watch;watch", 1, true), "my mark is")
    assert(not all:find("L;1;Nina Nice", 1, true), "Kari's mark isn't")
    assert(not all:find("Funny Name", 1, true) and not all:find("Third Silly", 1, true), "no nice name goes out")
    -- my votes on Kari's imported notes carry ids that are only ours: not sent
    for _, line in ipairs(text) do
        assert(line:sub(1, 1) ~= "V", "no vote on an imported note: " .. line)
    end
end)

test("import runs once per guild, unless forced, and forcing it again makes nothing twice", function()
    local GK = boot({ me = IME, guildGrudge = sampleDB() })
    assert(GK.ImportGuildGrudge())
    local again, why = GK.ImportGuildGrudge()
    eq(again, nil)
    eq(why, "done")
    eq(#W.printed, 1, "quiet the second time")
    local forced = GK.ImportGuildGrudge(true)
    eq(forced.notes, 0)
    eq(forced.marks, 0)
    eq(#GK.NotesOf("Ganker Forever-Realm"), 2)
end)

test("import: nothing to do without a GuildGrudgeDB", function()
    local GK = boot({ me = IME })
    local r, why = GK.ImportGuildGrudge()
    eq(r, nil)
    eq(why, "nothing to import")
    eq(count(GK.Store().people), 0)
end)

test("import runs by itself after login when Guild Grudge is on", function()
    local GK = boot({ me = IME, guildGrudge = sampleDB() })
    eq(GK.db.importedGG, nil)
    W.advance(16)
    assert(GK.db.importedGG["Guild"], "imported")
    assert(GK.IsNoted("Ganker Forever-Realm"))
    local GK2 = boot({ me = IME, guildGrudge = sampleDB(), loaded = false })
    W.advance(60)
    eq(GK2.db.importedGG, nil, "Guild Grudge is not loaded: nothing")
    eq(GK2.IsNoted("Ganker Forever-Realm"), false)
end)

test("import: odd data in Guild Grudge's tables does not stop it", function()
    local db = sampleDB()
    db.entries["broken"] = "not a table"
    db.entries["no name"] = { notes = {} }
    db.entries["ganker forever"].notes["bad"] = "nope"
    db.entries["ganker forever"].notes["no author"] = { ts = B - 100, text = "x" }
    db.entries["ganker forever"].notes["bad ts"] = { author = "Kari Hansen", ts = "soon", text = "x" }
    db.names["junk"] = 5
    local GK = boot({ me = IME, guildGrudge = db })
    local counts = GK.ImportGuildGrudge()
    eq(counts.notes, 3)
end)

test("import: a vote that is not a table is skipped and counted, and the import goes on", function()
    local db = sampleDB()
    db.entries["ganker forever"].notes["Meyer Self-1-1"].votes["Edvard Eide"] = 1
    local GK = boot({ me = IME, guildGrudge = db })
    local counts = GK.ImportGuildGrudge()
    eq(counts.skipped, 1)
    eq(counts.votes, 3)
    assert(GK.db.importedGG["Guild"], "finished")
end)

test("import: note ids come from the note, not from the order it was walked in", function()
    local function ids(reverse)
        local db = sampleDB()
        local notes = db.entries["ganker forever"].notes
        local a = { author = "Kari Hansen", ts = B + 100, text = "first", id = "Kari Hansen-9-1" }
        local b = { author = "Kari Hansen", ts = B + 100, text = "second", id = "Kari Hansen-9-2" }
        local c = { author = "Kari Hansen", ts = B + 100, text = "no id of its own" }
        local order = reverse and { c, b, a } or { a, b, c }
        for i, n in ipairs(order) do notes["k" .. i] = n end
        local GK = boot({ me = IME, guildGrudge = db })
        GK.ImportGuildGrudge()
        local out = {}
        for _, n in ipairs(GK.NotesOf("Ganker Forever-Realm")) do out[n.text] = n.id end
        return out, GK
    end
    local one, GK = ids(false)
    local two = ids(true)
    for _, text in ipairs({ "first", "second", "no id of its own", "camped me at the FP" }) do
        assert(one[text], text .. " was imported")
        eq(one[text], two[text], text)
    end
end)

test("import: an imported note of mine reaches another client under the same id", function()
    local GK = boot({ me = IME, guildGrudge = sampleDB() })
    GK.ImportGuildGrudge()
    local mine
    for _, n in ipairs(GK.NotesOf("Ganker Forever-Realm")) do
        if n.author == IME then mine = n end
    end
    assert(mine.id > 2 ^ 31, "bigger than a time, so it can't meet one")
    W.advance(200)
    W.takeSent()
    GK.NotesBroadcast()
    W.advance(200)
    local sent = W.takeSent()
    local GK2 = boot({ me = "Other-Realm" })
    for _, m in ipairs(sent) do W.receive(GK2, IME, m.text) end
    local got = GK2.NotesOf("Ganker Forever-Realm")
    eq(#got, 1, "only mine travelled")
    eq(got[1].id, mine.id)
end)

test("import: not while the test panel is open; it tries again later", function()
    local GK = boot({ me = IME, guildGrudge = sampleDB() })
    GK.testMode = true
    local r, why = GK.ImportGuildGrudge()
    eq(r, nil)
    eq(why, "test mode")
    W.advance(16)
    eq(GK.db.importedGG, nil, "no marker was set")
    eq(GK.IsNoted("Ganker Forever-Realm"), false)
    GK.testMode = false
    W.advance(40)
    assert(GK.db.importedGG["Guild"], "imported once the panel closed")
end)

test("import: in a guild it waits for the guild's name, and gives up quietly", function()
    local GK = boot({ me = IME, guildGrudge = sampleDB() })
    W.guildKey = false
    local r, why = GK.ImportGuildGrudge()
    eq(r, nil)
    eq(why, "not yet")
    W.advance(200)
    eq(GK.db.importedGG, nil, "no marker, no store of the wrong guild")
    eq(GK.IsNoted("Ganker Forever-Realm"), false)
    eq(#W.printed, 0, "quiet")
    -- the name turns up in time
    local GK2 = boot({ me = IME, guildGrudge = sampleDB() })
    W.guildKey = false
    W.advance(16)
    W.guildKey = nil
    W.advance(16)
    assert(GK2.db.importedGG["Guild"], "imported under the guild")
    -- without a guild at all the guildless store is the one
    local GK3 = boot({ me = IME, guildGrudge = sampleDB(), inGuild = false })
    W.advance(16)
    assert(GK3.db.importedGG["-"], "imported into the store of your own")
end)

-- ---------------------------------------------------------------------------
-- What a letter says and which way the kill order sheet goes (Letters.lua, Post.lua)
-- ---------------------------------------------------------------------------
local function bootSheets(opts)
    local GK = boot(opts)
    for _, file in ipairs({ "UI/Letters.lua", "UI/Post.lua" }) do
        assert(loadfile(W.dir .. file))("Grudgekeeper", GK)
    end
    GK.orders = {}                                     -- stand-ins for Guild.lua: the orders on a player
    function GK.OrdersOn(key) return GK.orders[key] or {} end
    function GK.OrderOn(key) return (GK.orders[key] or {})[1] end
    function GK.Pot(o) return o.reward or 0, 0 end
    function GK.Accept() end
    -- and what a fulfilled order's letter asks of it: who was there, and whether it is yours to tell
    function GK.Helped() return false end
    function GK.NameList(keys) return table.concat(keys, " and ") end
    function GK.CanTellOrder(o, L)
        local t = o or L
        return not t.told and t.doneBy == ME
    end
    function GK.TellOrder() return false end
    return GK
end

-- A kill gets a letter only for a new title, in three short lines (the owner, 2026-11-07: "kanskje ikke så
-- mye text?" - seven lines ran into the seal).
test("letter content: a kill letter is a note: greeted by the title, its own line, the kill, where you stand", function()
    local GK = bootSheets({ me = ME })
    local L = { id = 2, kind = "kill", n = GANK, c = "ROGUE", r = "Orc", l = 35, z = "Hillsbrad", title = "Bloodhound",
        rank = 4, of = 12, total = 31, sample = true }
    local d = GK.LetterContent(L)
    eq(d.note, true)
    eq(d.title, "Rise, Bloodhound")
    eq(d.seal, "seal_red")
    eq(d.blood, false)
    eq(d.key, GANK)
    eq(d.c, "ROGUE")
    eq(d.sample, true)
    eq(#d.buttons, 1)
    eq(d.buttons[1][1], "Leaderboard")
    eq(table.concat(d.lines, "\n"), "So, Gank Master is dead - in Hillsbrad, I hear. From today I'm writing "
        .. "you down as Bloodhound.\nThat makes you 4th of 12 in the guild, with 31 points. Keep hunting.")
end)

test("letter content: a kill letter from before titles says the kill and where you stand", function()
    local GK = bootSheets({ me = ME })
    local L = { id = 1, kind = "kill", n = GANK, p = 2, revenge = 2, avenged = KARI, streak = 5, of = 3, rank = 1,
        total = 40 }
    local d = GK.LetterContent(L)
    eq(d.title, "Blood drawn")
    eq(table.concat(d.lines, "\n"), "So, Gank Master is dead.\nThat makes you 1st of 3 in the guild, with 40 points.\n\n"
        .. "They'll remember your name.")
end)

test("letter content: a slain letter has blood, a black seal and no buttons when it cannot act", function()
    local GK = bootSheets({ me = ME })
    GK.orders[GANK] = { { by = KARI, reward = 100 } }
    local d = GK.LetterContent({ id = 1, kind = "slain", n = GANK, times = 1 })
    eq(d.title, "Slain")
    eq(d.seal, "seal_black")
    eq(d.blood, true)
    eq(d.buttons[1][1], "Kill orders")          -- named as the ledger tab it opens
    local e = GK.LetterContent({ id = 1, kind = "expired", n = GANK })
    eq(e.buttons[1][1], "Post it again")
    eq(e.blood, false)
end)

-- An order's own buttons are only what it asks of you; the way to it in the ledger, Read all and Close are
-- the letter window's (Letters.lua, FillLetter, 2026-11-18).
test("letter content: an order is a scroll with a name and a foot, and no buttons of its own to read it", function()
    local GK = bootSheets({ me = ME })
    local d = GK.LetterContent({ id = 1, kind = "order", n = GANK, c = "MAGE", l = 60, by = KARI, reward = 20000,
        note = "Camps the flight master.", times = 3 })
    eq(d.note, nil)
    eq(d.title, "KILL ORDER")
    eq(d.name, "Gank Master")
    eq(d.foot, "Posted by Kari")
    eq(d.seal, "seal_red")
    eq(d.stamp, nil)
    eq(d.lines[1], '"Camps the flight master."')
    eq(d.lines[2], "Has killed Kari 3 times.")
    eq(#d.buttons, 0)
    local done = GK.LetterContent({ id = 2, kind = "complete", n = GANK, by = KARI, doneBy = ME, z = "Hillsbrad" })
    eq(done.title, "ORDER COMPLETE")
    eq(done.name, "Gank Master is dead")
    eq(done.stamp, "stamp_fulfilled")
    eq(done.seal, "seal_broken")
    eq(done.lines[1], "You collected the bounty in Hillsbrad.")
    eq(done.buttons[1][1], "Tell the guild")
    eq(done.buttons[2], nil)
end)

test("kill order sheet: a new order, one of yours, and someone else's pot", function()
    local GK = bootSheets({ me = ME })
    local t = { key = GANK }
    local p = GK.PostPlan(t)
    eq(p.case, "new")
    eq(p.title, "KILL ORDER")
    eq(p.bounty, "Bounty")
    eq(p.button, "Post it")
    eq(p.amount, 0)
    eq(p.note, "")
    eq(p.asksWhy, true)
    eq(p.pot, nil)
    GK.orders[GANK] = { { by = ME, reward = 25000, note = "camper" } }
    p = GK.PostPlan(t)
    eq(p.case, "change")
    eq(p.button, "Change it")
    eq(p.amount, 25000)
    eq(p.note, "camper")
    eq(GK.PostLabel(t), "Change your kill order")
    local theirs = { by = KARI, reward = 5000, pot = { [ME] = 300 } }
    GK.orders[GANK] = { theirs }
    p = GK.PostPlan(t)
    eq(p.case, "pot")
    eq(p.pot, theirs)
    eq(p.title, "ADD TO THE POT")
    eq(p.bounty, "Your share")
    eq(p.button, "Change it", "a share of yours is in: it is changed, never added to")
    eq(p.amount, 300)
    eq(p.asksWhy, false)
    eq(p.small, "Kari already has an order on them: 50s in all. Your share is 3s now. A new amount replaces it.")
    theirs.pot = nil
    p = GK.PostPlan(t)
    eq(p.button, "Add it", "none of yours in it yet")
    eq(p.amount, 0)
    eq(p.small, "Kari already has an order on them: 50s. Your share goes on top, and you pay it to whoever fulfils it.")
    eq(GK.PostLabel(t), "Add to the pot")
end)

test("kill order sheet: sealing posts a new order, or adds to the pot it was opened on", function()
    local GK = bootSheets({ me = ME })
    local posted, added = {}, {}
    function GK.PostOrder(t, copper, note) posted[#posted + 1] = { t, copper, note } return { key = "o1" } end
    function GK.Contribute(o, copper) added[#added + 1] = { o, copper } end
    local t = { key = GANK }
    eq(GK.PostSubmit(t, 12000, "why"), true)
    eq(#posted, 1)
    eq(posted[1][2], 12000)
    eq(posted[1][3], "why")
    local theirs = { by = KARI, reward = 5000 }
    GK.orders[GANK] = { theirs }
    eq(GK.PostSubmit(t, 700, "ignored"), true)
    eq(added[1][1], theirs)
    eq(added[1][2], 700)
    eq(#posted, 1, "no second order")
    -- the plan the sheet was opened with decides, even if an order has appeared since
    GK.orders[GANK] = nil
    eq(GK.PostSubmit(t, 900, "n", { case = "pot", pot = theirs }), true)
    eq(added[2][1], theirs)
    -- a refused order says why and answers false
    function GK.PostOrder() return nil, "Too many orders." end
    W.printed = {}
    eq(GK.PostSubmit(t, 1, ""), false)
    assert(W.printed[1] and W.printed[1]:find("Too many orders.", 1, true), "said why")
end)

-- ---------------------------------------------------------------------------
-- Telling the guild what the import made
-- ---------------------------------------------------------------------------
test("NotesBroadcast sends my own records two a second, never someone else's, never in test mode", function()
    local GK = boot()
    W.advance(11)
    for i = 1, 5 do GK.AddNote("Player" .. i .. "-Realm", "my note " .. i) end
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "", "", "", "", "Kari's note"))
    W.advance(10)
    W.takeSent()
    eq(GK.NotesBroadcast(), true)
    W.advance(10)
    local sent = W.takeSent()
    eq(#sent, 5)
    local per = {}
    for _, m in ipairs(sent) do
        per[m.at] = (per[m.at] or 0) + 1
        assert(not m.text:find("Kari's note", 1, true), "never someone else's")
    end
    for at, n in pairs(per) do assert(n <= 2, "at most 2 at one moment, got " .. n .. " at " .. at) end
    GK.testMode = true
    eq(GK.NotesBroadcast(), false)
    W.advance(10)
    eq(#W.sent, 0)
    local GK2 = boot({ inGuild = false })
    eq(GK2.NotesBroadcast(), false, "outside a guild")
end)

-- ---------------------------------------------------------------------------
-- The outbound queue, the limits, ownership and ties
-- ---------------------------------------------------------------------------
test("sync: live changes, a Q reply and a broadcast share one queue of two a second", function()
    local GK = boot()
    W.advance(11)
    for i = 1, 30 do GK.AddNote("Player" .. i .. "-Realm", "note " .. i) end
    W.takeSent()
    for i = 31, 70 do GK.AddNote("Player" .. i .. "-Realm", "note " .. i) end
    W.receive(GK, KARI, "Q;1")
    W.advance(3)
    GK.AddNote("Late Player-Realm", "typed meanwhile")
    GK.NotesBroadcast()
    W.advance(200)
    local sent = W.takeSent()
    local per = {}
    for _, m in ipairs(sent) do per[m.at] = (per[m.at] or 0) + 1 end
    for at, n in pairs(per) do assert(n <= 2, "at most 2 in one second, got " .. n .. " at " .. at) end
    local all = {}
    for _, m in ipairs(sent) do all[#all + 1] = m.text end
    assert(table.concat(all, "\n"):find("typed meanwhile", 1, true), "the live change got out as well")
end)

test("sync: a broadcast while one is waiting is the same stream", function()
    local GK = boot()
    W.advance(11)
    for i = 1, 6 do GK.AddNote("Player" .. i .. "-Realm", "note " .. i) end
    W.advance(10)
    W.takeSent()
    -- a live change keeps the line busy, so the broadcast waits unsent: a second ask is the same one
    GK.AddNote("Player 7-Realm", "note 7")
    W.takeSent()
    eq(GK.NotesBroadcast(), true)
    eq(GK.NotesBroadcast(), true, "merged")
    W.advance(30)
    eq(#W.takeSent(), 7, "each record once")
    -- asked again once it is partly gone: the newcomer missed the start, so one more follows, shared
    eq(GK.NotesBroadcast(), true)
    W.advance(2)
    eq(GK.NotesBroadcast(), true)
    eq(GK.NotesBroadcast(), true)
    W.advance(60)
    eq(#W.takeSent(), 14, "the first again, and one follow-up for both asks")
    W.advance(60)
    eq(#W.takeSent(), 0)
end)

test("sync: what waits for the old guild is not sent to the new one", function()
    local GK = boot()
    W.advance(11)
    for i = 1, 10 do GK.AddNote("Player" .. i .. "-Realm", "note " .. i) end
    W.advance(1)
    eq(#W.takeSent(), 4)
    -- the guild changes without a roster event: the send itself checks
    W.guildKey = "Other-Realm"
    W.advance(10)
    eq(#W.takeSent(), 0, "the rest was meant for the first guild")
    GK.AddNote("New Player-Realm", "in the new guild")
    eq(#W.takeSent(), 1, "a change made here goes out")
end)

test("sync: a guild update that changes the guild clears the queue", function()
    local GK, LIB = boot()
    W.advance(11)
    for i = 1, 10 do GK.AddNote("Player" .. i .. "-Realm", "note " .. i) end
    W.takeSent()
    W.guildKey = "Other-Realm"
    LIB.fire("GUILD_ROSTER_UPDATE")
    -- back in the first guild before the timers run: the cleared entries stay gone
    W.guildKey = nil
    LIB.fire("GUILD_ROSTER_UPDATE")
    W.advance(20)
    eq(#W.takeSent(), 0)
    -- the same guild again clears nothing
    GK.AddNote("Player 11-Realm", "x")
    LIB.fire("PLAYER_GUILD_UPDATE")
    W.advance(5)
    eq(#W.takeSent(), 1)
end)

test("sync: nothing is sent at send time in test mode, whatever was queued", function()
    local GK = boot()
    W.advance(11)
    for i = 1, 6 do GK.AddNote("Player" .. i .. "-Realm", "note " .. i) end
    W.takeSent()
    GK.testMode = true
    W.advance(20)
    eq(#W.takeSent(), 0)
end)

test("limits: deletion records count against 40 ids per author per player, and expired ones make room", function()
    local GK = boot()
    for i = 1, 50 do W.receive(GK, KARI, msg("N", 1, GANK, i, B + i, 1)) end
    eq(count(GK.Person(GANK).notes[KARI]), 40, "the rest was turned away")
    eq(GK.Person(GANK).notes[KARI][41], nil)
    W.advance(31 * 24 * 3600)
    W.receive(GK, KARI, msg("N", 1, GANK, 99, B + 31 * 24 * 3600, "", "", "", "", "", "fresh"))
    eq(count(GK.Person(GANK).notes[KARI]), 40, "still 40")
    eq(GK.Person(GANK).notes[KARI][1], nil, "the oldest expired one went")
    eq(#GK.NotesOf(GANK), 1)
end)

test("limits: 5000 note ids in all, and a new one needs an expired deletion record to go", function()
    local GK = boot()
    for p = 1, 126 do
        for i = 1, 40 do
            GK.NotesPut.Note("Player" .. p .. "-Realm", KARI, i, { ts = B + i, del = true })
        end
    end
    local n = 0
    for _, person in pairs(GK.Store().people) do n = n + count(person.notes[KARI]) end
    eq(n, 5000)
    eq(GK.Person("Player126-Realm"), nil, "the 126th player got nothing")
    eq(GK.NotesPut.Note("Other-Realm", EDVARD, 1, { text = "x", ts = B + 1 }), false, "full of young deletions")
    W.advance(31 * 24 * 3600)
    eq(GK.NotesPut.Note("Other-Realm", EDVARD, 1, { text = "x", ts = B + 31 * 24 * 3600 }), true)
    n = 0
    for _, person in pairs(GK.Store().people) do
        for _, byId in pairs(person.notes) do n = n + count(byId) end
    end
    eq(n, 5000, "one in, one out")
end)

test("limits: at 500 people only one whose every record has expired is forgotten", function()
    local GK = boot()
    for i = 1, 500 do
        assert(GK.NotesPut.Note("Player" .. i .. "-Realm", KARI, 1, { text = "n", ts = B + 1 }))
    end
    GK.NotesPut.Note("Player1-Realm", KARI, 1, { ts = B + 2, del = true })
    eq(GK.NotesPut.Note("Newcomer-Realm", KARI, 1, { text = "n", ts = B + 3 }), false, "Player1's deletion is young")
    assert(GK.Person("Player1-Realm"), "and kept")
    W.advance(31 * 24 * 3600)
    eq(GK.NotesPut.Note("Newcomer-Realm", KARI, 1, { text = "n", ts = B + 31 * 24 * 3600 }), true)
    eq(GK.Person("Player1-Realm"), nil)
    assert(GK.Person("Player2-Realm"), "a live one is never forgotten")
end)

test("a removed mark outlives its 30 days while its author still has a live note", function()
    local GK = boot()
    local month = 31 * 24 * 3600
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "", "", "", "", "ninja"))
    W.receive(GK, KARI, msg("L", 1, GANK, "kudos", B + 1))
    W.receive(GK, KARI, msg("L", 1, GANK, "", B + 2, 1))
    eq(#GK.ListsOf(GANK).kudos, 0, "the removed mark: off Kudos")
    W.advance(month)
    GK.PruneNotes()
    eq(#GK.ListsOf(GANK).kudos, 0, "still off Kudos a month on")
    assert(GK.Person(GANK).marks[KARI], "the tombstone was kept")
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + month, 1))
    W.advance(month)
    GK.PruneNotes()
    eq(GK.Person(GANK), nil, "with no note left it goes, mark and all")
end)

test("a Marked mark kept from before 2026-11-22 means nothing and goes at the next prune", function()
    local GK = boot()
    GK.NotesPut.Mark(GANK, KARI, { list = "kos", ts = B })
    eq(GK.IsNoted(GANK), false, "on no list: nothing written down")
    eq(GK.ListsOf(GANK).kos, nil)
    GK.PruneNotes()
    local p = GK.Person(GANK)
    eq(p and p.marks[KARI] or nil, nil, "gone, and the player with it: nothing else was written")
end)

test("an older client moving a player from Shame to Marked takes that mark off Shame", function()
    local GK = boot()
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B + 1))
    W.receive(GK, KARI, msg("L", 1, GANK, "kos", B + 2))
    eq(#GK.ListsOf(GANK).watch, 0, "off Shame, and on nothing")
    W.receive(GK, KARI, msg("L", 1, NICE, "kos", B + 2))
    eq(GK.Person(NICE), nil, "a Marked mark alone makes no player")
end)

test("Add a note on someone on no list picks no list for them", function()
    local GK = boot({ ui = true })
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "", "", "", "", "a note alone"))
    local picked = "not opened"
    GK.OpenNoteSheet = function(_, list) picked = list end
    GK.NoteCard(GANK).buttons[1][2]()
    eq(picked, nil, "never Shame by itself: the guild would read it as one")
end)

test("votes that beat their note wait for it, a few and for ten minutes", function()
    local GK = boot()
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 7, 1, B + 3))
    eq(GK.Person(GANK), nil, "a vote makes no player")
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 1, "", "", "", "", "", "ninja"))
    eq(GK.NoteScore(GANK, KARI, 7), 1, "applied when the note came")
    -- too late
    W.receive(GK, EDVARD, msg("V", 1, "Slow-Realm", KARI, 7, 1, B + 3))
    W.advance(11 * 60)
    W.receive(GK, KARI, msg("N", 1, "Slow-Realm", 7, B + 1, "", "", "", "", "", "ninja"))
    eq(GK.NoteScore("Slow-Realm", KARI, 7), 0, "it had expired")
    -- a bounded set: the newest 200 are kept
    for i = 1, 250 do W.receive(GK, EDVARD, msg("V", 1, "Held" .. i .. "-Realm", KARI, 7, 1, B + 3)) end
    local applied = 0
    for i = 1, 250 do
        W.receive(GK, KARI, msg("N", 1, "Held" .. i .. "-Realm", 7, B + 1, "", "", "", "", "", "x"))
        applied = applied + GK.NoteScore("Held" .. i .. "-Realm", KARI, 7)
    end
    eq(applied, 200)
end)

test("held votes keep the newest per voter, and an old copy does not keep them alive", function()
    local GK = boot()
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 7, 1, B + 200))
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 7, -1, B + 100))
    W.receive(GK, KARI, msg("N", 1, GANK, 7, B + 1, "", "", "", "", "", "ninja"))
    eq(GK.NoteScore(GANK, KARI, 7), 1, "the later vote, not the older copy")
    -- an older copy later on doesn't renew the wait
    W.receive(GK, EDVARD, msg("V", 1, "Slow-Realm", KARI, 7, 1, B + 200))
    W.advance(9 * 60)
    W.receive(GK, EDVARD, msg("V", 1, "Slow-Realm", KARI, 7, 1, B + 100))
    W.advance(2 * 60)
    W.receive(GK, KARI, msg("N", 1, "Slow-Realm", 7, B + 1, "", "", "", "", "", "ninja"))
    eq(GK.NoteScore("Slow-Realm", KARI, 7), 0, "it expired ten minutes after the first")
end)

test("held votes are applied when the player is made here or by the import", function()
    local GK = boot()
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 7, 1, B + 3))
    GK.AddNote(GANK, "my own note")
    eq(GK.NoteScore(GANK, KARI, 7), 1, "a note of mine made the player")
    -- the import
    local IM = "Meyer Self-Realm"
    local GK2 = boot({ me = IM, guildGrudge = sampleDB() })
    W.receive(GK2, EDVARD, msg("V", 1, "Wanda Watch-Realm", KARI, 7, 1, B + 3))
    GK2.ImportGuildGrudge()
    eq(GK2.NoteScore("Wanda Watch-Realm", KARI, 7), 1, "the import made the player")
end)

test("sync: a change still waiting is replaced by a newer one to the same record", function()
    local GK = boot()
    W.advance(11)
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "", "", "", "", "hers"))
    GK.AddNote("Busy-Realm", "keeps the line busy")
    W.takeSent()
    for i = 1, 31 do GK.VoteNote(GANK, KARI, 1, i % 2 == 1 and 1 or -1) end
    W.advance(10)
    local votes = {}
    for _, m in ipairs(W.takeSent()) do
        if m.text:sub(1, 1) == "V" then votes[#votes + 1] = m.text end
    end
    eq(#votes, 1, "one message, the latest")
    assert(votes[1]:find(";1;", 1, true), "the last of 31 toggles was a vote up: " .. votes[1])
    eq(GK.MyNoteVote(GANK, KARI, 1), 1)
end)

test("sync: past 400 waiting, the live changes give way to a fresh broadcast", function()
    local GK = boot()
    W.advance(11)
    for i = 1, 450 do GK.AddNote("Many" .. i .. "-Realm", "note " .. i) end
    W.advance(1000)
    local sent = W.takeSent()
    assert(#sent < 450, "not every intermediate message was kept, sent " .. #sent)
    assert(#sent >= 150, "the broadcast stood in, sent " .. #sent)
    local per = {}
    for _, m in ipairs(sent) do per[m.at] = (per[m.at] or 0) + 1 end
    for at, n in pairs(per) do assert(n <= 2, "at most 2 in a second, got " .. n) end
end)

test("sync: nothing is queued or sent while the guild's name is unknown", function()
    local GK, LIB = boot()
    W.advance(11)
    W.takeSent()
    W.guildKey = false
    eq(GK.NotesBroadcast(), false)
    GK.AddNote(GANK, "written in between")
    W.advance(5)
    eq(#W.takeSent(), 0)
    W.guildKey = nil
    W.advance(20)
    eq(#W.takeSent(), 0, "and it was not held for later either")
    -- the question at login waits for the name
    local GK2 = boot()
    W.guildKey = false
    W.advance(12)
    eq(#W.sent, 0)
    W.guildKey = nil
    W.advance(10)
    eq(W.sent[1] and W.sent[1].text, "Q;1")
end)

test("import: notes of one second get ids from their order by text, whatever the walk order", function()
    local function ids(reverse)
        local db = sampleDB()
        local notes = {}
        db.entries["id test"] = { name = "Id Test", notes = notes }
        local t = B - 50
        local list = {
            { author = "Kari Hansen", ts = t, text = "gamma", id = "Aa" },
            { author = "Kari Hansen", ts = t, text = "alpha", id = "BB" },
            { author = "Kari Hansen", ts = t, text = "beta", id = "Cc" },
            { author = "Kari Hansen", ts = t, text = "beta", tag = "Toxic", id = "Dd" },
        }
        if reverse then
            for i = #list, 1, -1 do notes["n" .. i] = list[i] end
        else
            for i = 1, #list do notes["n" .. i] = list[i] end
        end
        local GK = boot({ me = IME, guildGrudge = db })
        GK.ImportGuildGrudge()
        local out = {}
        for _, n in ipairs(GK.NotesOf("Id Test-Realm")) do
            out[(n.text or "") .. "/" .. (n.tag or "")] = n.id
        end
        return out
    end
    local one, two = ids(false), ids(true)
    eq(one["alpha/"], (B - 50) * 100)
    eq(one["beta/"], (B - 50) * 100 + 1)
    eq(one["beta/Toxic"], (B - 50) * 100 + 2)
    eq(one["gamma/"], (B - 50) * 100 + 3)
    for k, id in pairs(one) do eq(two[k], id, k) end
end)

test("a vote on an imported note is kept here and never sent", function()
    local GK = boot()
    W.advance(11)
    GK.NotesPut.Note(GANK, KARI, 5, { text = "imported", ts = B, imp = true })
    GK.NotesPut.Note(GANK, KARI, 6, { text = "heard", ts = B })
    W.takeSent()
    eq(GK.VoteNote(GANK, KARI, 5, 1), true)
    eq(GK.NoteScore(GANK, KARI, 5), 1)
    W.advance(5)
    eq(#W.takeSent(), 0)
    eq(GK.VoteNote(GANK, KARI, 6, 1), true)
    W.advance(5)
    eq(#W.takeSent(), 1, "an ordinary one is")
end)

-- ---------------------------------------------------------------------------
-- The ledger side: NotesUI.lua, against stand-ins for the files it builds on (tests/ui_mock.lua)
-- ---------------------------------------------------------------------------
local function bootUI(opts)
    opts = opts or {}
    opts.ui = true
    return boot(opts)
end

--- A stand-in for the game's menu description: remembers the buttons made on it, and their children.
local function fakeNode(label)
    local n = { label = label, kids = {} }
    function n:CreateButton(text, fn)
        local k = fakeNode(text)
        k.fn = fn
        table.insert(self.kids, k)
        return k
    end
    function n:CreateDivider() end
    return n
end
local function kid(node, label)
    for _, k in ipairs(node.kids) do
        if k.label == label then return k end
    end
end
local function labels(node)
    local out = {}
    for _, k in ipairs(node.kids) do out[#out + 1] = k.label end
    return table.concat(out, "|")
end

test("the plate's medals: a player on both lists gets only the Shame notes' tags in the Shame row", function()
    local GK = bootUI()
    GK.AddNote(GANK, nil, "Helpful", "kudos")
    GK.AddNote(GANK, nil, "Skilled", "kudos")
    GK.AddNote(GANK, nil, "Ninja looter", "watch")
    local s = GK.NoteSummary(GANK)
    eq(s.primary, "watch")
    local row = GK.MedalRow(s.taglist.watch, s.tagcount.watch)
    local art = {}
    for i, tag in ipairs(row) do art[i] = GK.Medal("watch", tag):match("Media\\(.+)$") end
    eq(table.concat(art, ","), "shame_ninja_looter")
    -- the row on the Shame page leaves them out too
    local e = GK.PeopleOn("watch")[1]
    eq(table.concat(e.tags, ","), "Ninja looter")
end)

-- Marked had no page from 2026-11-07, and went altogether on 2026-11-22. Shame and Kudos are one tab since 2026-11-30,
-- Karma, with the two lists as its views (#17, the owner: "Kudos is good karma, Shame is bad karma").
test("the Karma page: Shame and Kudos as two views of one tab, on the right; Marked has none", function()
    local GK = bootUI()
    eq(#GK.LedgerPages, 6)
    local order = {}
    for i, page in ipairs(GK.LedgerPages) do order[i] = page.name end
    eq(table.concat(order, "|"), "Kill orders|Guild|Death Note|Grudges|You|Karma")
    local page = GK.LedgerPages[6]
    eq(page.side, "right")
    eq(page.sortable, true)
    eq(#page.headings, 2)
    eq(page.headings[1][1], "Player")
    for i = 1, 5 do eq(GK.LedgerPages[i].side, nil) end
    -- the views: Shame first, each its own list, button and line
    local links = page.links()
    eq(links[1].text .. "|" .. links[2].text, "Shame|Kudos")
    eq(links[1].on, true, "Shame first")
    eq(page.add().text, "Put someone on Shame")
    eq(page.add().kind, "watch")
    GK.AddNote(GANK, nil, "Ninja looter", "watch")
    GK.AddNote(NICE, nil, "Helpful", "kudos")
    eq(#page.items(), 1)
    eq(page.items()[1].name, GK.Show(GANK))
    eq(page.linksTail(), "1 player", "how many on Shame")
    links[2].click()
    eq(page.getView(), "kudos")
    eq(page.links()[2].on, true)
    eq(page.add().text, "Give someone kudos")
    eq(page.add().kind, "kudos")
    eq(page.items()[1].name, GK.Show(NICE))
    eq(page.linksTail(), "1 player", "how many on Kudos")
    eq(table.concat(page.views, ","), "watch,kudos", "a card from outside looks in both")
    page.setView("nonsense")
    eq(page.getView(), "kudos", "no view of its own")
    eq(GK.db.notesList, nil, "the list is not a setting any more")
end)

test("GK.OpenNotes opens the page of the list", function()
    local GK = bootUI()
    local W2 = require("wow_mock")
    GK.OpenNotes("kos")
    eq(W2.opened, 1, "Marked went on 2026-11-22: the kill orders page, as for any unknown list")
    GK.OpenNotes("kudos")
    eq(W2.opened, 6, "Karma")
    eq(GK.LedgerPages[6].getView(), "kudos", "...on the Kudos view")
    GK.OpenNotes("watch")
    eq(W2.opened, 6)
    eq(GK.LedgerPages[6].getView(), "watch", "...and on Shame")
    GK.OpenNotes("names")
    eq(W2.opened, 1, "the nice names' page is gone: the kill orders page, as for any unknown list")
    GK.OpenNotes("somewhere")
    eq(W2.opened, 1, "an unknown list: the kill orders page")
end)

test("/grudge move accepts shame next to watch; marked and kos are gone", function()
    local GK = bootUI()
    local known = function() return true end
    eq(GK.ParseNotesCommand("move", "Gank Master marked", nil, known), nil, "Marked went on 2026-11-22")
    eq(GK.ParseNotesCommand("move", "Gank Master kos", nil, known), nil)
    eq(GK.ParseNotesCommand("move", "Gank Master shame", nil, known).list, "watch")
end)

test("/grudge shame and /grudge watch open the same page", function()
    local GK = bootUI()
    local W2 = require("wow_mock")
    GK.RunNotesCommand("shame", "")
    eq(W2.opened, 6)
    GK.RunNotesCommand("kudos", "")
    GK.RunNotesCommand("watch", "")
    eq(W2.opened, 6)
    eq(GK.ParseNotesCommand("shame", "Gank Ster", nil, function() return false end).list, "watch")
end)

test("the page's rows: newest first, with tags, the newest note, the score and my own", function()
    local GK = bootUI()
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + 10, "", "Scammer", "ROGUE", "Orc", 60, "took my gold"))
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B + 11))
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 1, 1, B + 12))
    W.receive(GK, KARI, msg("N", 1, "Older Foe-Realm", 1, B + 5, "", "", "", "", "", "ganked me"))
    -- Older Foe's note alone puts him on no list since Marked went (2026-11-22)
    eq(#GK.NotesItems("kos"), 0, "no Marked to list him on")
    local items = GK.NotesItems("watch")
    eq(#items, 1)
    local it = items[1]
    eq(it.key, "p:" .. GANK)
    eq(it.name, "Gank Master")
    eq(it.sub, GK.TagText("Scammer", 12) .. ' - "took my gold"')
    eq(it.right, "+1")
    eq(it.votes, 1)
    eq(it.ts, B + 11)
    eq(it.face.c, "ROGUE")
    eq(it.select.kind, "card")
    eq(it.select.make().key, GANK)
    GK.AddNote(GANK, "mine too", nil, "watch")
    eq(GK.NotesItems("watch")[1].own, true)
    -- two rows come in the order of their news
    GK.AddNote("Older Foe-Realm", "again", nil, "watch")
    W.advance(20)
    GK.AddNote("Older Foe-Realm", "and again")
    local rows = GK.NotesItems("watch")
    eq(#rows, 2)
    eq(rows[1].name, "Older Foe", "the newest news first")
    eq(GK.LedgerPages[6].linksTail(), "2 players", "Karma on Shame: how many")
    eq(#GK.LedgerPages[6].items(), 2)
end)

test("a noted player's card: title, who put them where, the notes with their votes, the score", function()
    local GK = bootUI()
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + 10, "", "Ninja looter", "ROGUE", "Orc", 60, "took the chest: twice"))
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B + 11))
    W.receive(GK, EDVARD, msg("N", 1, GANK, 1, B + 20, "", "", "", "", "", "agreed"))
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 1, 1, B + 21))
    local d = GK.NoteCard(GANK)
    eq(d.title, "SHAME", "Kari's Shame: Edvard's note without a mark puts Gank on no list since Marked went")
    eq(d.name, "Gank Master")
    eq(d.info, "Level 60 Orc")
    eq(d.big, "+1")
    eq(d.caption, "votes")
    eq(d.c, "ROGUE")
    eq(d.lines[1], "Shame:", "the list's name over its notes, nobody's name beside it")
    eq(#d.lines, 3)
    eq(d.lines[3], '"agreed" - Edvard', "a note on no list comes after the blocks, uncoloured")
    eq(d.lines[2], '|cffb98ce6"took the chest:\194\160twice" - Kari (+1)|r', "no date")
    eq(d.buttonsTop, true, "the buttons go over the lines")
    assert(not d.lines[2]:find("^[^:,]+: "), "the ledger would read that as a label")
    -- the page's list wins when they are on it; with no page, or not on its list, my own mark
    eq(GK.NoteCard(GANK, "watch").title, "SHAME")
    eq(GK.NoteCard(GANK, "kudos").title, "SHAME", "not on that list: the one they are on")
    GK.SetMark(GANK, "kudos")
    eq(GK.NoteCard(GANK, "watch").title, "SHAME", "the tab they were opened from")
    eq(GK.NoteCard(GANK).title, "KUDOS")
    eq(GK.NoteCard(GANK).lines[1], "Kudos:", "my mark's list is shown first")
    -- buttons
    local t
    GK.OpenNoteSheet = function(arg, list) t = { arg = arg, list = list } end
    d.buttons[1][2]()
    eq(t.arg.key, GANK)
    eq(t.arg.c, "ROGUE")
    eq(t.list, "watch", "the card's own list: it was a Shame card")
    eq(GK.NoteCard(GANK).buttons[1][1], "Add a note")
    eq(GK.NoteCard(GANK).buttons[2][1], "More...")
    eq(GK.NoteCard("Nobody-Realm"), nil)
end)

test("a card gives five notes and then says how many more", function()
    local GK = bootUI()
    for i = 1, 8 do W.receive(GK, KARI, msg("N", 1, GANK, i, B + i, "", "", "", "", "", "note " .. i)) end
    local d = GK.NoteCard(GANK)
    eq(#d.lines, 6, "on no list since Marked went: five notes, the rest counted")
    eq(d.lines[1], '"note 8" - Kari')
    eq(d.lines[6], "and 3 more.")
    eq(d.title, "NOTES", "on no list: plain notes")
    GK.Person("Empty-Realm", true)
    local e = GK.NoteCard("Empty-Realm")
    eq(e.title, "NOTES")
    eq(e.lines[1], "Nothing is written down about them.")
end)

test("a player on both lists: a block per list on the card, the shown list's first, each note under its own list", function()
    local GK = bootUI()
    GK.AddNote(GANK, "kind soul", "Kind", "kudos")
    GK.AddNote(GANK, "rude", "Toxic", "watch")
    local P, G = "|cffb98ce6", "|cff4dff66"
    eq(GK.MyMark(GANK), "watch", "I put them on Shame last, but the Kudos tab still leads with Kudos")
    local k = GK.NoteCard(GANK, "kudos")
    eq(k.title, "KUDOS")
    eq(#k.lines, 5)
    eq(k.lines[1], "Kudos:")
    eq(k.lines[2], G .. '"kind soul" - you|r')
    eq(k.lines[3], "-", "a rule between the two")
    eq(k.lines[4], "Also has Shame:")
    eq(k.lines[5], P .. '"rude" - you|r')
    local w = GK.NoteCard(GANK, "watch")
    eq(w.title, "SHAME")
    eq(table.concat(w.lines, "\n"), table.concat({ "Shame:", k.lines[5], "-", "Also has Kudos:", k.lines[2] }, "\n"))
    -- more than three lines on one list: two shown, the rest counted in that block's colour
    for i = 1, 4 do GK.AddNote(GANK, "extra " .. i, nil, "watch") end
    local d = GK.NoteCard(GANK, "watch")
    eq(#d.lines, 7, "Shame: heading, two lines, the count; the rule; Kudos: heading, one line")
    eq(d.lines[4], P .. "and 3 more.|r")
    eq(d.lines[6], "Also has Kudos:")
    assert(#d.lines <= 9)
end)

test("a card gives one line per tag with everyone who gave it, me first", function()
    local GK = bootUI()
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + 10, "", "Toxic", "ROGUE", "Orc", 60, ""))
    W.receive(GK, EDVARD, msg("N", 1, GANK, 1, B + 12, "", "Toxic", "", "", "", ""))
    W.receive(GK, EDVARD, msg("N", 1, GANK, 2, B + 13, "", "Toxic", "", "", "", ""))
    GK.AddNote(GANK, nil, "Toxic", "watch")
    GK.AddNote(GANK, nil, "Leaver", "watch")
    local d = GK.NoteCard(GANK, "watch")
    local P, toxic = "|cffb98ce6", GK.TagText("Toxic", 12)
    eq(d.lines[1], "Shame:")
    eq(#d.lines, 3)
    local got = { [d.lines[2]] = true, [d.lines[3]] = true }      -- my two notes have the same second
    assert(got[P .. "[" .. GK.TagText("Leaver", 12) .. "] - you|r"], d.lines[2])
    assert(got[P .. "[" .. toxic .. "] - you, Edvard, Kari|r"], "Edvard once, though he wrote it twice: " .. d.lines[3])
end)

test("the tooltip: a player on both lists gets a line per list, Shame first, each with its own tags and notes", function()
    local GK = bootUI()
    eq(GK.NoteTipLines("Stranger-Realm"), nil)
    GK.AddNote(GANK, "kind soul", "Kind", "kudos")
    GK.AddNote(GANK, "rude", "Toxic", "watch")
    GK.AddNote(GANK, "ruder", "Toxic", "watch")
    local lines = GK.NoteTipLines(GANK)
    eq(#lines, 2)
    eq(lines[1], "|cffffcc00Shame|r  " .. GK.TagText("Toxic", 12) .. " - 2 notes")
    eq(lines[2], "|cff4dff66Kudos|r  " .. GK.TagText("Kind", 12) .. " - 1 note")
end)

test("the More menu: put on or take off each list, vote on others' notes, delete mine, the poster for an enemy", function()
    local GK = bootUI()
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + 10, "", "", "ROGUE", "Orc", 60, "hers"))
    local mine = GK.AddNote(GANK, "my own note", nil, "watch")
    require("wow_mock").seen[GANK] = true
    local root = fakeNode("root")
    GK.NoteMenu(root, GANK)
    eq(labels(root), "Take off Shame|Give kudos|Vote on a note|Delete my note|Open their poster",
        "we have seen them as an enemy")
    kid(root, "Give kudos").fn()
    eq(GK.MyMark(GANK), "kudos")
    eq(GK.MyMarkHas(GANK, "watch"), true, "giving kudos keeps them on Shame")
    local vote = kid(root, "Vote on a note")
    eq(#vote.kids, 1, "only Kari's note, not mine")
    local row = vote.kids[1]
    eq(row.label, "Kari: hers")
    eq(labels(row), "Up|Down")
    kid(row, "Up").fn()
    eq(GK.NoteScore(GANK, KARI, 1), 1)
    root = fakeNode("root")
    GK.NoteMenu(root, GANK)
    eq(labels(kid(root, "Vote on a note").kids[1]), "Down|Take back")
    kid(kid(root, "Delete my note"), "my own note").fn()
    eq(#GK.NotesOf(GANK), 1)
    kid(root, "Take off Shame").fn()
    eq(GK.MyMark(GANK), "kudos")
    root = fakeNode("root")
    GK.NoteMenu(root, GANK)
    kid(root, "Take off Kudos").fn()
    eq(GK.MyMark(GANK), nil)
    kid(root, "Open their poster").fn()
    eq(require("wow_mock").poster.key, GANK)
    -- a human has no poster, and nothing to vote on or delete
    W.receive(GK, KARI, msg("N", 1, "Pal Human-Realm", 1, B, "", "", "MAGE", "Human", 20, "nice"))
    root = fakeNode("root")
    GK.NoteMenu(root, "Pal Human-Realm")
    eq(labels(root), "Put on Shame|Give kudos|Vote on a note")
end)

local function LiveMine(GK)
    local n = 0
    for _, note in ipairs(GK.NotesOf(GANK)) do
        if note.mine then n = n + 1 end
    end
    return n
end

test("the More menu reaches every note, in submenus of ten past ten", function()
    local GK = bootUI()
    for i = 1, 15 do W.receive(GK, KARI, msg("N", 1, GANK, i, B + i, "", "", "", "", "", "kari " .. i)) end
    for i = 1, 10 do W.receive(GK, EDVARD, msg("N", 1, GANK, i, B + 20 + i, "", "", "", "", "", "edvard " .. i)) end
    for i = 1, 20 do GK.AddNote(GANK, "mine " .. i) end
    local root = fakeNode("root")
    GK.NoteMenu(root, GANK)
    local vote, del = kid(root, "Vote on a note"), kid(root, "Delete my note")
    eq(labels(vote), "Notes 1-10|Notes 11-20|Notes 21-25")
    eq(labels(del), "Notes 1-10|Notes 11-20")
    eq(#kid(vote, "Notes 21-25").kids, 5)
    eq(#kid(del, "Notes 11-20").kids, 10)
    -- the oldest note is in the last page, and works
    local last = kid(vote, "Notes 21-25").kids[5]
    eq(last.label, "Kari: kari 1")
    kid(last, "Up").fn()
    eq(GK.NoteScore(GANK, KARI, 1), 1)
    kid(del, "Notes 11-20").kids[10].fn()
    eq(LiveMine(GK), 19)
    -- ten or fewer need no pages
    local GK2 = bootUI()
    for i = 1, 10 do W.receive(GK2, KARI, msg("N", 1, GANK, i, B + i, "", "", "", "", "", "kari " .. i)) end
    root = fakeNode("root")
    GK2.NoteMenu(root, GANK)
    eq(#kid(root, "Vote on a note").kids, 10)
    eq(kid(kid(root, "Vote on a note"), "Notes 1-10"), nil)
end)

test("Mine only keeps a row I voted on, and a vote taken back lets it go", function()
    local GK = bootUI()
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + 10, "", "", "ROGUE", "Orc", 60, "hers"))
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B + 11))
    eq(GK.NotesItems("watch")[1].own, nil)
    GK.VoteNote(GANK, KARI, 1, 1)
    eq(GK.NotesItems("watch")[1].own, true, "voted on the note")
    eq(GK.NotesItems("watch")[1].mine, nil, "the tint is for what I wrote")
    GK.VoteNote(GANK, KARI, 1, 0)
    eq(GK.NotesItems("watch")[1].own, nil)
end)

test("the note sheet and the small letter have frames of their own names", function()
    local file = assert(io.open(W.dir .. "UI/NotesUI.lua"))
    local source = file:read("*a")
    file:close()
    assert(not source:find('"GrudgekeeperNote"', 1, true), "that name is the small letter's (Letters.lua)")
    local _, n = source:gsub('"GrudgekeeperNoteSheet"', "")
    eq(n, 1, "the frame's name, given to GK.MakeSheet (Letters.lua), which also puts it on Escape")
end)

test("the poster and the record get at most two lines about notes, and never more than nine in all", function()
    local GK = bootUI()
    local W2 = require("wow_mock")
    W2.posterLines = {}
    eq(#GK.PosterCard({ key = GANK }).lines, 0, "nobody noted: nothing added")
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + 10, "", "Ninja looter", "", "", "", "took the chest"))
    W.receive(GK, KARI, msg("N", 1, GANK, 2, B + 11, "", "", "", "", "", "again"))
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B + 12))
    local d = GK.PosterCard({ key = GANK })
    eq(#d.lines, 2)
    eq(d.lines[1], "Notes: 2, on Shame (" .. GK.TagText("Ninja looter", 12) .. ")")
    eq(d.lines[2], 'Newest: "again" - Kari, 3 days ago')
    W2.posterLines = { 1, 2, 3, 4, 5, 6, 7, 8 }
    d = GK.PosterCard({ key = GANK })
    eq(#d.lines, 9, "one fits")
    eq(d.lines[9], "Notes: 2, on Shame (" .. GK.TagText("Ninja looter", 12) .. ")")
    W2.posterLines = { 1, 2, 3, 4, 5, 6, 7, 8, 9 }
    eq(#GK.PosterCard({ key = GANK }).lines, 9)
    W2.recordLines = {}
    eq(#GK.RecordCard(GANK).lines, 2)
    eq(#GK.RecordCard("Stranger-Realm").lines, 0)
    -- a mark with no note
    GK.SetMark("Marked-Realm", "kudos")
    eq(GK.RecordCard("Marked-Realm").lines[1], "Notes: none, on Kudos")
    eq(#GK.RecordCard("Marked-Realm").lines, 1)
    W2.posterLines, W2.recordLines = nil, nil
end)

test("writing a note: a few words, a tag or a list is enough; nothing at all is not", function()
    local GK = bootUI()
    local t = { key = GANK, c = "ROGUE", r = "Orc", l = 60 }
    eq(select(1, GK.WriteNote(t, "kos", "  ", " ")), nil, "Marked went on 2026-11-22: no such list")
    eq(select(1, GK.WriteNote(t, "kudos", "  ", " ")), true, "a list alone sets my mark")
    eq(GK.MyMark(GANK), "kudos")
    eq(GK.Person(GANK).c, "ROGUE", "and what we know of them goes with it")
    eq(#GK.NotesOf(GANK), 0)
    local ok, why = GK.WriteNote(t, nil, "", "")
    eq(ok, nil)
    assert(why:find("Write something"), why)
    eq(GK.WriteNote(t, "watch", "took my gold", "Scammer"), true)
    eq(GK.MyMark(GANK), "watch")
    eq(GK.NotesOf(GANK)[1].text, "took my gold")
    eq(GK.NotesOf(GANK)[1].tag, "Scammer")
    eq(GK.WriteNote(t, "watch", "", "Toxic"), true, "a tag alone is a note")
    eq(#GK.NotesOf(GANK), 2)
    eq(GK.WriteNote(t, nil, "no list, only words", ""), true)
    eq(GK.MyMark(GANK), "watch", "no list chosen: my mark stays")
    ok, why = GK.WriteNote({ key = " " }, "kos", "x")          -- a name by itself is a key since 2026-11-20; none is not
    eq(ok, nil)
    assert(why:find("no name"), why)
    eq(select(1, GK.WriteNote(nil, "kos", "x")), nil)
    eq(count(GK.Store().people), 1, "no record made for a name that can't be kept")
end)

test("slash parsing: names are two words, and a note's own words are not taken for one", function()
    local GK = bootUI()
    local known = function(key) return key == GANK end
    local P = GK.ParseNotesCommand
    local r = P("note", "Gank Master he took my loot", nil, known)
    eq(r.key, GANK)
    eq(r.text, "he took my loot")
    r = P("note", "he took my loot", KARI, known)
    eq(r.key, KARI, "no known name: the target")
    eq(r.text, "he took my loot")
    r = P("note", "Gank Master he took my loot", KARI, known)
    eq(r.key, GANK, "a known name wins over the target")
    r = P("note", "Brand New took my loot", nil, known)
    eq(r.key, "Brand New", "no target: the first two words")
    eq(r.text, "took my loot")
    local none, usage = P("note", "too short", nil, known)
    eq(none, nil)
    assert(usage:find("Usage: /grudge note"), usage)
    eq(select(1, P("note", "", KARI, known)), nil)
    eq(select(1, P("note", "Gank Master", KARI, known)), nil, "a name and nothing to say")
    r = P("watch", "Gank Master ninja looter", KARI, known)
    eq(r.key, GANK)
    eq(r.text, "ninja looter")
    eq(r.list, "watch")
    r = P("kudos", "Nina Nice", nil, known)
    eq(r.key, NICE)
    eq(r.text, "")
    eq(r.list, "kudos")
    r = P("kudos", "", KARI, known)
    eq(r.key, KARI)
    eq(select(1, P("watch", "", nil, known)), nil)
    eq(select(1, P("nice", "Funny Name", KARI, known)), nil, "the nice names' command is gone")
    r = P("move", "Gank Master Watch", nil, known)
    eq(r.key, GANK)
    eq(r.list, "watch")
    eq(r.clear, false)
    r = P("move", "Gank Master none", nil, known)
    eq(r.list, nil)
    eq(r.clear, true)
    r = P("move", "kudos", KARI, known)
    eq(r.key, KARI)
    eq(r.list, "kudos")
    eq(select(1, P("move", "Gank Master", nil, known)), nil, "no list")
    eq(select(1, P("move", "Gank Master elsewhere", nil, known)), nil)
    eq(select(1, P("move", "", KARI, known)), nil)
    eq(select(1, P("move", "kudos", nil, known)), nil, "no name and no target")
end)

test("/grudge: our subcommands act, everything else is Core's, and the help grows", function()
    local GK = bootUI()
    local W2 = require("wow_mock")
    W.units.target = GANK
    local slash = SlashCmdList.GRUDGEKEEPER
    slash("note he took my loot")
    eq(GK.NotesOf(GANK)[1].text, "he took my loot")
    assert(W.printed[#W.printed]:find("Written down on Gank Master"), W.printed[#W.printed])
    slash("watch Nina Nice great healer")
    eq(GK.MyMark(NICE), "watch")
    eq(GK.NotesOf(NICE)[1].text, "great healer")
    slash("move Nina Nice kudos")
    eq(GK.MyMark(NICE), "kudos")
    slash("move Nina Nice none")
    eq(GK.MyMark(NICE), nil)
    W.units.target = nil
    slash("notes")
    eq(W2.opened, 6, "Karma on Shame: Marked, which it opened, went on 2026-11-22")
    eq(GK.LedgerPages[6].getView(), "watch")
    slash("kudos")
    eq(W2.opened, 6)
    eq(GK.LedgerPages[6].getView(), "kudos")
    slash("watch Nina Nice")
    eq(GK.LedgerPages[6].getView(), "kudos", "with a name, watch adds: the page stays as it was")
    eq(GK.MyMark(NICE), "watch")
    slash("note")
    assert(W.printed[#W.printed]:find("Usage: /grudge note"), W.printed[#W.printed])
    -- Core's own, untouched
    slash("options")
    eq(W2.optionsOpened, true)
    -- what nobody knows: Core's help, one line, that names ours too (2026-12-10)
    W.printed = {}
    slash("bogus")
    eq(#W.printed, 1, "one line of help")
    assert(W.printed[1]:find("/grudge opens the window", 1, true), "Core's help")
    assert(W.printed[1]:find("/grudge notes", 1, true), "ours in it")
    -- a command Core knows says nothing more, nor one it knows that an old list of ours left out: renamed says
    -- only its own line
    W.printed = {}
    slash("notice")
    eq(#W.printed, 0, "/grudge notice: no help after it")
    W.printed = {}
    slash("renamed")
    eq(#W.printed, 1, "/grudge renamed: its own line, no help after it")
    assert(W.printed[1]:find("old name", 1, true), W.printed[1])
end)

test("/gg is ours only when Guild Grudge isn't loaded", function()
    SLASH_GRUDGEKEEPERGG1 = nil
    local GK = bootUI({ me = IME, guildGrudge = {} })
    eq(SLASH_GRUDGEKEEPERGG1, nil, "Guild Grudge has it")
    local GK2 = bootUI()
    eq(SLASH_GRUDGEKEEPERGG1, "/gg")
    SlashCmdList.GRUDGEKEEPERGG("watch Nina Nice")
    eq(GK2.MyMark(NICE), "watch", "it forwards")
end)

test("the tooltip: an enemy's Grudge line gets the notes, anyone else gets a line of their own", function()
    local GK = bootUI()
    local W2 = require("wow_mock")
    eq(GK.TooltipLine(GANK, nil), nil, "nobody noted: the original's answer")
    W2.tipLine = "|cffc8281eGrudge|r  killed you 3"
    eq(GK.TooltipLine(GANK, nil), W2.tipLine)
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + 10, "", "Ninja looter", "", "", "", "x"))
    W.receive(GK, KARI, msg("N", 1, GANK, 2, B + 11, "", "", "", "", "", "y"))
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B + 12))
    eq(GK.TooltipLine(GANK, nil), W2.tipLine .. "  -  Shame, 2 notes")
    W2.tipLine = nil
    eq(GK.TooltipLine(GANK, nil), "|cffc8281eGrudge|r  Shame, 2 notes")
    eq(GK.NoteTipLine(GANK), "|cffffcc00Shame|r  " .. GK.TagText("Ninja looter", 12) .. " - 2 notes")
    -- every tag on the list, newest first, and a kudos preset left behind is not one of them
    W.receive(GK, KARI, msg("N", 1, GANK, 3, B + 13, "", "Toxic", "", "", "", "z"))
    W.receive(GK, KARI, msg("N", 1, GANK, 4, B + 14, "", "Helpful", "", "", "", "w"))
    eq(GK.NoteTipLine(GANK), "|cffffcc00Shame|r  " .. GK.TagText("Toxic", 12) .. ", "
        .. GK.TagText("Ninja looter", 12) .. " - 3 notes")
    W.receive(GK, EDVARD, msg("L", 1, NICE, "kudos", B))
    eq(GK.NoteTipLine(NICE), "|cff4dff66Kudos|r")
    eq(GK.NoteTipLine("Stranger-Realm"), nil)
    -- the answer follows the data
    GK.SetMark(NICE, "watch")
    W.receive(GK, EDVARD, msg("L", 1, NICE, "", B + 1, 1))
    eq(GK.NoteTipLine(NICE), "|cffffcc00Shame|r")
end)

test("a noted player in sight: Shame says a line, at most every 90 seconds; a note alone warns of nothing", function()
    local GK, LIB = bootUI()
    local W2 = require("wow_mock")
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "", "ROGUE", "Orc", 60, "x"))
    W.receive(GK, KARI, msg("N", 1, NICE, 1, B, "", "Ninja looter", "", "", "", "y"))
    W.receive(GK, KARI, msg("L", 1, NICE, "watch", B))
    -- a note alone puts nobody on a list since Marked went (2026-11-22): no warning, whatever an older file says
    W.units.mouseover = GANK
    GK.db.noteAlerts = true
    LIB.fire("UPDATE_MOUSEOVER_UNIT")
    eq(#W2.warned, 0, "a note alone: no warning")
    -- Shame: a line in chat, when asked for
    W.units.mouseover = NICE
    local lines = #W.printed
    LIB.fire("UPDATE_MOUSEOVER_UNIT")
    eq(#W.printed, lines, "the Shame line is off unless asked for")
    GK.db.watchNearby = true
    LIB.fire("UPDATE_MOUSEOVER_UNIT")
    assert(W.printed[#W.printed]:find("Nina Nice from your Shame list is near [" .. GK.TagText("Ninja looter") .. "]", 1, true), W.printed[#W.printed])
    eq(#W2.warned, 0, "a line, not a warning")
    lines = #W.printed
    LIB.fire("UPDATE_MOUSEOVER_UNIT")
    eq(#W.printed, lines, "within 90 seconds")
    W.advance(91)
    LIB.fire("UPDATE_MOUSEOVER_UNIT")
    eq(#W.printed, lines + 1, "90 seconds on: again")
    -- an open kill order says it already
    W.advance(91)
    W2.order = { key = "o1" }
    lines = #W.printed
    LIB.fire("UPDATE_MOUSEOVER_UNIT")
    eq(#W.printed, lines, "Sightings.lua warns about that one")
    W2.order = nil
    -- kudos is never announced; a mob is not a player of the book
    W.receive(GK, EDVARD, msg("L", 1, "Pal Human-Realm", "kudos", B))
    W.units.mouseover = "Pal Human-Realm"
    LIB.fire("UPDATE_MOUSEOVER_UNIT")
    eq(#W.printed, lines)
    W.mobs.mouseover = true
    W.units.mouseover = NICE
    W.advance(91)
    LIB.fire("UPDATE_MOUSEOVER_UNIT")
    eq(#W.printed, lines, "a mob")
    -- what we saw of a noted player is kept
    W.mobs.mouseover = nil
    GK.db.noteAlerts = nil
    eq(GK.Person(GANK).l, 60)
end)

test("a note alone beside a Shame mark: the Shame line, whatever an older file's Marked warning said", function()
    local GK, LIB = bootUI()
    local W2 = require("wow_mock")
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "", "ROGUE", "Orc", 60, "x"))
    W.receive(GK, EDVARD, msg("L", 1, GANK, "watch", B))
    W.units.mouseover = GANK
    GK.db.noteAlerts = true
    GK.db.watchNearby = true
    local lines = #W.printed
    LIB.fire("UPDATE_MOUSEOVER_UNIT")
    eq(#W2.warned, 0, "no Marked warning: Marked went on 2026-11-22")
    eq(#W.printed, lines + 1, "the Shame line")
    assert(W.printed[#W.printed]:find("from your Shame list is near", 1, true))
end)

test("joining the group: Shame warns with the tag, Kudos says one green line, each once", function()
    local GK, LIB = bootUI()
    local W2 = require("wow_mock")
    eq(GK.WarnStyle("kudosGroup"), "off", "the Kudos line is off unless asked for")
    GK.db.kudosGroup = "chat"
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "Ninja looter", "", "", "", "x"))
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B))
    W.receive(GK, KARI, msg("L", 1, NICE, "kudos", B))
    W.units.party1 = GANK
    LIB.fire("GROUP_ROSTER_UPDATE")
    eq(#W2.warned, 1)
    eq(W2.warned[1].text, "Shame list: Gank Master joined your group [" .. GK.TagText("Ninja looter") .. "]")
    eq(W2.warned[1].urgent, true)
    LIB.fire("GROUP_ROSTER_UPDATE")
    eq(#W2.warned, 1, "once")
    W.units.party2 = NICE
    LIB.fire("GROUP_ROSTER_UPDATE")
    eq(#W2.warned, 1)
    assert(W.printed[#W.printed]:find("|cff4dff66Kudos:|r Nina Nice joined your group", 1, true), W.printed[#W.printed])
    -- leaving and joining again repeats it
    W.units.party1 = nil
    LIB.fire("GROUP_ROSTER_UPDATE")
    W.units.party1 = GANK
    LIB.fire("GROUP_ROSTER_UPDATE")
    eq(#W2.warned, 2)
    -- the settings
    W.units.party1 = nil
    LIB.fire("GROUP_ROSTER_UPDATE")
    GK.db.watchGroup, GK.db.kudosGroup = false, false
    W.units.party1 = GANK
    W.units.party2 = nil
    LIB.fire("GROUP_ROSTER_UPDATE")
    eq(#W2.warned, 2)
    -- a raid is read by raidN
    W.units.party1 = nil
    LIB.fire("GROUP_ROSTER_UPDATE")
    GK.db.watchGroup = true
    W2.group = { raid = true, size = 3 }
    W.units.raid3 = GANK
    LIB.fire("GROUP_ROSTER_UPDATE")
    eq(#W2.warned, 3)
    W.units.raid3 = nil
end)

-- Shame and Kudos are a friendly player's, right on the menu; an enemy gets none of the notes' lines - Track
-- and a kill order are Profile.lua's ("og friendly har shame og kudos i guess?", the owner, 2026-11-20).
test("the right-click menu: Put on Shame and Give kudos on a friendly player, with their tags; nothing on an enemy", function()
    local GK = bootUI()
    local W2 = require("wow_mock")
    local enemyMenu = W2.menus["MENU_UNIT_ENEMY_PLAYER"]
    assert(enemyMenu, "hooked")
    for _, which in ipairs({ "PLAYER", "PARTY", "RAID_PLAYER", "RAID", "FRIEND", "COMMUNITIES_GUILD_MEMBER", "GUILD" }) do
        assert(W2.menus["MENU_UNIT_" .. which], which)
    end
    -- nothing of ours on your own portrait ("vi trenger ikke på vårt eget portrett at least", the owner, 2026-12-12)
    eq(W2.menus["MENU_UNIT_SELF"], nil, "your own portrait's menu: not hooked")
    W.units.mouseover = GANK
    -- an enemy: no line of the notes'
    local root = fakeNode("root")
    enemyMenu(nil, root, { unit = "mouseover" })
    eq(#root.kids, 0, "an enemy: none of the notes' lines")
    local menu = W2.menus["MENU_UNIT_PARTY"]
    root = fakeNode("root")
    menu(nil, root, { unit = "mouseover" })
    eq(labels(root), "Put on Shame|Give kudos", "no Their notes: nobody wrote about them")
    eq(#kid(root, "Put on Shame").kids, #GK.TAGS.watch + 1)
    eq(kid(root, "Put on Shame").kids[1].label, GK.TagText("Ninja looter"))
    eq(kid(root, "Put on Shame").kids[#GK.TAGS.watch + 1].label, "No tag")
    eq(kid(root, "Give kudos").kids[1].label, GK.TagText("Helpful"))
    -- a tag puts them on the list with that tag
    kid(root, "Put on Shame").kids[1].fn()
    eq(GK.MyMark(GANK), "watch")
    eq(GK.NotesOf(GANK)[1].tag, "Ninja looter")
    eq(GK.Person(GANK).c, "ROGUE", "learned from the unit")
    kid(root, "Give kudos").kids[#GK.TAGS.kudos + 1].fn()
    eq(GK.MyMark(GANK), "kudos", "No tag: just the mark")
    -- now they are noted
    root = fakeNode("root")
    menu(nil, root, { unit = "mouseover" })
    assert(kid(root, "Their notes"))
    kid(root, "Their notes").fn()
    eq(W2.card().key, GANK)
    eq(W2.cardKey, GANK, "whose card it is, so the ledger opens on their row")
    -- not a mob, not me, not when the setting is off
    W2.mobs.mouseover = true
    root = fakeNode("root")
    menu(nil, root, { unit = "mouseover" })
    eq(#root.kids, 0)
    W2.mobs.mouseover = nil
    menu(nil, root, { unit = "player" })
    eq(#root.kids, 0, "myself")
    -- each line its own (Settings, Right-click menu, 2026-11-24): every one off, nothing; Shame off, Kudos alone
    for _, key in ipairs(GK.MENU_LINES) do GK.db[key] = false end
    menu(nil, root, { unit = "mouseover" })
    eq(#root.kids, 0, "every line off")
    for _, key in ipairs(GK.MENU_LINES) do GK.db[key] = true end
    GK.db.menuShame = false
    root = fakeNode("root")
    menu(nil, root, { unit = "mouseover" })
    eq(labels(root):find("Put on Shame", 1, true), nil, "Shame off: not in the menu")
    eq(labels(root):find("Give kudos", 1, true) ~= nil, true, "...and Kudos still is")
    GK.db.menuShame = true
    root = fakeNode("root")
    -- a name in chat has no unit: the key comes from the menu's own fields
    W2.menuKey = "Chatter One-Realm"
    menu(nil, root, { name = "Chatter One" })
    eq(labels(root), "Put on Shame|Give kudos", "a name in chat: the same two")
    W2.menuKey = nil
    -- an enemy in a friendly menu: an addon's unit frame on an enemy target, or an enemy's name in chat that we fought
    -- ("ifølge en kompis så fikk han opp shame og kudos", the owner, 2026-11-30)
    W2.hostile.mouseover = true
    root = fakeNode("root")
    W2.menus["MENU_UNIT_PLAYER"](nil, root, { unit = "mouseover" })
    eq(#root.kids, 0, "an enemy target in a friendly menu")
    W2.hostile.mouseover = nil
    GK.char.foes["Yeller Orc"] = { k = 0, d = 1, last = B }
    W2.menuKey = "Yeller Orc"
    root = fakeNode("root")
    W2.menus["MENU_UNIT_FRIEND"](nil, root, { name = "Yeller Orc" })
    eq(#root.kids, 0, "an enemy who killed us, by their name in chat")
    W2.menuKey = nil
end)

test("the import tells the guild afterwards, once", function()
    local GK = bootUI({ me = IME, guildGrudge = sampleDB() })
    W.takeSent()
    assert(GK.ImportGuildGrudge())
    W.advance(30)
    local text = {}
    for _, m in ipairs(W.takeSent()) do text[#text + 1] = m.text end
    local all = table.concat(text, "\n")
    assert(all:find("camped me at the FP", 1, true), "my note went out")
    assert(not all:find("ganked my alt", 1, true), "Kari's did not")
    assert(GK.ImportGuildGrudge() == nil)
    W.advance(30)
    eq(#W.sent, 0, "nothing more: it was done already")
end)

test("the settings: defaults for every new setting", function()
    local GK = bootUI()
    eq(GK.db.noteAlerts, nil, "Marked's warning went with it (2026-11-22)")
    eq(GK.db.leadNear, nil, "...and the one when one who leads over you is near")
    eq(GK.db.grudgeMine, "toast", "a grudge evened up: a toast of yours")
    eq(GK.db.watchNearby, "off")
    eq(GK.db.watchGroup, "screen")
    eq(GK.db.kudosGroup, "off")
    eq(GK.db.plateNotes, true)
    eq(GK.db.alertStyle, nil, "no raid-warning style")
end)

-- ---------------------------------------------------------------------------
-- Assists (Kills.lua): a groupmate's blow on an enemy you were fighting
-- ---------------------------------------------------------------------------
local FOE_GUID, KARI_GUID = "Player-1-0000FOE", "Player-1-000KARI"

--- Kills.lua over a fake group: Kari in party1, an Orc rogue to fight. W.fight.combat is whether you are
--- in combat, W.fight.dmg[guid] the meter's list of { attacker name, amount } on that enemy, and
--- W.fight.secret whether the meter is unreadable.
local function bootKills()
    local GK, LIB = boot({ me = ME })
    W.fight = { combat = true, dmg = {} }
    _G.InCombatLockdown = function() return W.fight.combat end
    _G.UnitGUID = function(unit)
        if unit == "player" then return "Player-1-0000ME" end
        if unit == "party1" then return KARI_GUID end
        return nil
    end
    _G.UnitExists = function(unit) return _G.UnitGUID(unit) ~= nil end
    _G.UnitName = function(unit)
        if unit == "player" then return "Me" end
        return unit == "party1" and "Kari" or nil
    end
    _G.Enum = _G.Enum or {}
    _G.Enum.DamageMeterType = { EnemyDamageTaken = 2 }
    _G.Enum.DamageMeterSessionType = { Current = 1 }
    _G.C_DamageMeter = {
        GetCombatSessionSourceFromType = function(session, kind, guid)
            if W.fight.secret then return nil end
            local list = {}
            for _, e in ipairs(W.fight.dmg[guid] or {}) do
                list[#list + 1] = { totalAmount = e[2], combatSpellDetails = { unitName = e[1] } }
            end
            return { combatSpells = list }
        end,
    }
    _G.UnitLevel = function() return 60 end
    _G.IsInRaid = function() return false end
    _G.GetNumSubgroupMembers = function() return 1 end
    _G.GetNumGroupMembers = function() return 2 end
    _G.GetPlayerInfoByGUID = function(guid)
        if guid == FOE_GUID then return "Rogue", "ROGUE", "Orc", "Orc", 2, "Gank Master", "Realm" end
    end
    _G.IsInInstance = function() return false end
    _G.GetRealZoneText = function() return "Hillsbrad" end
    GK.sentKills, GK.sentAssists = {}, {}
    function GK.Seen() return nil end
    function GK.KeepLooks() end
    function GK.OrdersOn() return {} end
    function GK.Avenged() return nil end
    function GK.SendKill(v, zone, points) table.insert(GK.sentKills, { v = v, p = points }) end
    function GK.SendAssist(v, zone, points) table.insert(GK.sentAssists, { v = v, p = points }) end
    function GK.SendBoard() end
    function GK.KillLetter() end
    assert(loadfile(W.dir .. "Core/Kills.lua"))("Grudgekeeper", GK)
    GK.StartKills()
    return GK, LIB
end

test("assist points: a little less than the kill, never below 1, nothing for a kill worth nothing", function()
    local GK = boot()
    eq(GK.AssistPoints(60, 65), 3, "red: 4 for the kill")
    eq(GK.AssistPoints(60, 60), 1, "yellow: 2 for the kill")
    eq(GK.AssistPoints(60, 55), 1, "green: 1 for the kill, still 1")
    eq(GK.AssistPoints(60, nil), 1, "a level we never saw")
    eq(GK.AssistPoints(60, 20), 0, "grey")
    eq(GK.AssistPoints(60, 65, 2), 0, "farmed today")
    eq(GK.AssistPoints(60, 60, 0, true), 2, "revenge counts")
end)

-- "an Ice Lance from an mage being logged as killing me twice in a row" (a player on CurseForge, 2026-12-06): PLAYER_DEAD
-- again with no new recap read the last one again (#62).
test("one death recap is one death: PLAYER_DEAD again with no new recap counts nothing", function()
    local GK, LIB = bootKills()
    local newest = 1
    _G.C_DeathRecap = {
        GetRecapEvents = function()
            return { { sourceName = "Gank Master", sourceGUID = FOE_GUID, spellName = "Ambush", amount = 900, overkill = 120 } }
        end,
        GetRecapLink = function() return "|Hdeath:" .. newest .. "|h[Death Recap]|h" end,
    }
    function GK.Seen(_, guid)
        if guid == FOE_GUID then return { key = "Gank Master", guid = FOE_GUID, c = "ROGUE", r = "Orc", l = 60 } end
    end
    function GK.InWorld() return true end
    local deaths = 0
    function GK.RecordDeath() deaths = deaths + 1 end
    LIB.fire("PLAYER_DEAD")
    W.advance(2)
    eq(deaths, 1, "the death counts")
    LIB.fire("PLAYER_DEAD")
    W.advance(2)
    eq(deaths, 1, "PLAYER_DEAD again, the same recap: no second death")
    newest = 2
    LIB.fire("PLAYER_DEAD")
    W.advance(2)
    eq(deaths, 2, "a new recap with the same hits: a new death")
end)

--- The fight ends with the meter showing this, and the game says so.
local function endFight(LIB, dmg)
    W.fight.combat = false
    W.fight.dmg[FOE_GUID] = dmg
    LIB.fire("PLAYER_REGEN_ENABLED")
    W.advance(1)
end

test("assist: a groupmate's kill is your assist when the meter shows your damage, after the fight", function()
    local GK, LIB = bootKills()
    GK.OnPartyKill(KARI_GUID, FOE_GUID)
    eq(GK.char.assists, 0, "not while the fight goes on")
    endFight(LIB, { { "Kari", 900 }, { "Me", 65 } })
    eq(GK.char.assists, 1)
    eq(GK.char.kills, 0, "no kill")
    local f = GK.char.foes[GANK]
    assert(f, "a grudge with them")
    eq(f.a, 1)
    eq(f.k, 0)
    eq(GK.char.log[1].k, "A")
    eq(GK.char.log[1].w, "Kari")
    eq(GK.Week().a, 1)
    eq(#GK.sentAssists, 1)
    eq(#GK.sentKills, 0)
    eq(GK.char.points, GK.sentAssists[1].p)
    assert(GK.char.points >= 1, "points for it")
end)

test("assist: none when the meter shows only the groupmate's damage", function()
    local GK, LIB = bootKills()
    GK.OnPartyKill(KARI_GUID, FOE_GUID)
    endFight(LIB, { { "Kari", 900 } })
    eq(GK.char.assists, 0)
    LIB.fire("PLAYER_REGEN_ENABLED")
    W.advance(1)
    eq(GK.char.assists, 0, "settled once, not again")
end)

test("assist: a kill out of combat settles a moment later, no event needed", function()
    local GK = bootKills()
    W.fight.combat = false
    W.fight.dmg[FOE_GUID] = { { "Kari", 900 }, { "Me", 65 } }
    GK.OnPartyKill(KARI_GUID, FOE_GUID)
    eq(GK.char.assists, 0, "the meter gets a moment first")
    W.advance(1)
    eq(GK.char.assists, 1)
end)

test("assist: a meter that won't say at the end of the fight is asked again a few seconds on", function()
    local GK, LIB = bootKills()
    GK.OnPartyKill(KARI_GUID, FOE_GUID)
    W.fight.secret = true
    endFight(LIB, { { "Me", 65 } })
    eq(GK.char.assists, 0, "secret at 1 s")
    W.fight.secret = false
    W.advance(2)
    eq(GK.char.assists, 1, "read at 3 s")
end)

test("assist: none for a stranger's kill, even with your damage in the meter", function()
    local GK, LIB = bootKills()
    GK.OnPartyKill("Player-1-STRANGER", FOE_GUID)
    endFight(LIB, { { "Me", 65 } })
    eq(GK.char.assists, 0)
end)

test("assist: a secret meter waits for the next end of combat, and is dropped after two minutes", function()
    local GK, LIB = bootKills()
    GK.OnPartyKill(KARI_GUID, FOE_GUID)
    W.fight.secret = true
    endFight(LIB, { { "Me", 65 } })
    eq(GK.char.assists, 0, "meter unreadable")
    W.fight.secret = false
    W.fight.combat = true
    LIB.fire("PLAYER_REGEN_ENABLED")
    W.advance(1)
    eq(GK.char.assists, 0, "a new fight began")
    W.fight.combat = false
    LIB.fire("PLAYER_REGEN_ENABLED")
    W.advance(1)
    eq(GK.char.assists, 1, "readable at last")

    local GK2, LIB2 = bootKills()
    GK2.OnPartyKill(KARI_GUID, FOE_GUID)
    W.fight.secret = true
    endFight(LIB2, { { "Me", 65 } })
    W.advance(125)
    LIB2.fire("PLAYER_REGEN_ENABLED")
    W.advance(1)
    W.fight.secret = false
    LIB2.fire("PLAYER_REGEN_ENABLED")
    W.advance(1)
    eq(GK2.char.assists, 0, "dropped, never counted")
end)

--- Guild.lua over the plain client: a guildie's message goes through its reader (GK.ReceiveForTest).
local function bootGuild()
    local GK = boot({ me = ME })
    assert(loadfile(W.dir .. "Core/Guild.lua"))("Grudgekeeper", GK)
    return GK
end

test("assists on the wire: B carries them at 20-21, R after heard, H is news, and older clients' rows have none", function()
    local GK = bootGuild()
    local week = GK.WeekId()
    GK.ReceiveForTest("Grudgekeeper", msg("B", 1, 10, 2, 1, 60, "ROGUE", 5, 1, 0, week, 1, 2, 0, 0, "", "", "Orc", 2, 4, 3),
        "GUILD", KARI)
    local r = GK.Store().board[KARI]
    eq(r.a, 4)
    eq(r.wa, 3)
    eq(r.sx, 2, "the fields before are where they were")
    -- an older client's B: no assists
    GK.ReceiveForTest("Grudgekeeper", msg("B", 1, 10, 2, 1, 60, "ROGUE", 5, 1, 0, week, 1, 2, 0, 0, "", "", "Orc", 2),
        "GUILD", KARI)
    eq(GK.Store().board[KARI].a, nil)
    -- R: B's fields to sex, heard, then the assists - so an older client still finds heard at 21
    local heard = time() - 100
    GK.ReceiveForTest("Grudgekeeper", msg("R", 1, EDVARD, 10, 2, 1, 60, "ROGUE", 5, 1, 0, week, 1, 2, 0, 0, "", "",
        "Orc", 2, heard, 6, 1), "GUILD", KARI)
    local e = GK.Store().board[EDVARD]
    eq(e.t, heard)
    eq(e.a, 6)
    eq(e.wa, 1)
    -- H: the news, and nothing in the guild's tally of kills
    GK.ReceiveForTest("Grudgekeeper", msg("H", 1, GANK, "ROGUE", "Orc", 60, "Hillsbrad", 2), "GUILD", KARI)
    local n = GK.Store().feed[1]
    eq(n.kind, "H")
    eq(n.who, KARI)
    eq(n.p, 2)
    eq(GK.Store().slain[GANK], nil)
end)

test("assists on the board: yours from 0, a guildie's as sent, none for a client that sends none", function()
    local GK = bootGuild()
    _G.UnitClass = _G.UnitClass or function() return "Rogue", "ROGUE" end
    _G.UnitRace = _G.UnitRace or function() return "Human", "Human" end
    _G.UnitLevel = _G.UnitLevel or function() return 60 end
    _G.UnitSex = _G.UnitSex or function() return 2 end
    local week = GK.WeekId()
    GK.ReceiveForTest("Grudgekeeper", msg("B", 1, 10, 2, 1, 60, "ROGUE", 5, 1, 0, week, 1, 2, 0, 0, "", "", "Orc", 2, 4, 3),
        "GUILD", KARI)
    GK.ReceiveForTest("Grudgekeeper", msg("B", 1, 8, 2, 1, 60, "ROGUE", 5, 1, 0, week, 1, 2, 0, 0, "", "", "Orc", 2),
        "GUILD", EDVARD)
    local function AssistsOnBoard(weekly)
        local out = {}
        for _, e in ipairs(GK.Board(weekly)) do out[e.me and "me" or e.who] = e.a == nil and "none" or e.a end
        return out
    end
    local all, now = AssistsOnBoard(false), AssistsOnBoard(true)
    eq(all.me, 0)
    eq(all[KARI], 4)
    eq(all[EDVARD], "none")
    eq(now[KARI], 3)
    eq(now[EDVARD], "none")
end)

test("assist: your own blow is still a kill, not an assist", function()
    local GK = bootKills()
    GK.OnPartyKill("Player-1-0000ME", FOE_GUID)
    eq(GK.char.kills, 1)
    eq(GK.char.assists, 0)
    eq(#GK.sentKills, 1)
end)

-- The meter writes you "First Surname" ("Critical Mango", /grudge debug meter, 2026-11-11) while UnitName
-- gives the two apart (DECISIONS.md, 2026-09-26). The PR's test said "Me" on both sides and could not see
-- that its match on the first name alone never found you.
test("assist: the meter names you first name and surname, as the game does", function()
    local GK, LIB = bootKills()
    _G.UnitName = function(unit)
        if unit == "player" then return "Me", "Surname" end
        return unit == "party1" and "Kari" or nil
    end
    GK.OnPartyKill(KARI_GUID, FOE_GUID)
    endFight(LIB, { { "Kari Dottir", 900 }, { "Me Surname", 65 } })
    eq(GK.char.assists, 1, "your 65, under the name the meter gives you")
end)

test("assist: your pet's damage is yours, as its blow is", function()
    local GK, LIB = bootKills()
    local guid, name = _G.UnitGUID, _G.UnitName
    _G.UnitGUID = function(unit) if unit == "pet" then return "Pet-0-WOLF" end return guid(unit) end
    _G.UnitExists = function(unit) return _G.UnitGUID(unit) ~= nil end
    _G.UnitName = function(unit) if unit == "pet" then return "Wolfie" end return name(unit) end
    _G.C_DamageMeter.GetCombatSessionSourceFromType = function()
        return { combatSpells = {
            { totalAmount = 900, combatSpellDetails = { unitName = "Kari" } },
            { totalAmount = 300, combatSpellDetails = { unitName = "Wolfie", isPet = true } } } }
    end
    GK.OnPartyKill(KARI_GUID, FOE_GUID)
    endFight(LIB, {})
    eq(GK.char.assists, 1, "the wolf's 300")
end)

test("assist: a fight begun before the meter was read hides ours in Current, so the fights before are asked", function()
    local GK, LIB = bootKills()
    local m = _G.C_DamageMeter
    m.GetCombatSessionSourceFromType = function() return { combatSpells = {} } end   -- the new fight: not them
    m.GetAvailableCombatSessions = function() return { { sessionID = 7 }, { sessionID = 9 }, { sessionID = 8 } } end
    local asked = {}
    m.GetCombatSessionSourceFromID = function(id, kind, guid)
        asked[#asked + 1] = id
        if id == 8 and guid == FOE_GUID then
            return { combatSpells = { { totalAmount = 65, combatSpellDetails = { unitName = "Me" } } } }
        end
        return { combatSpells = {} }
    end
    GK.OnPartyKill(KARI_GUID, FOE_GUID)
    endFight(LIB, {})
    eq(GK.char.assists, 1, "found in the fight before")
    eq(table.concat(asked, ","), "9,8", "newest first, and no further than it had to")
end)

test("assist: the points of an assist that cross a title bring no letter, as a kill's bring none", function()
    local GK, LIB = bootKills()
    local letters = {}
    function GK.KillLetter(v, zone, title) letters[#letters + 1] = title end    -- gone since 2026-11-22: never called
    GK.db.myLetters = true
    GK.char.points = 9
    GK.OnPartyKill(KARI_GUID, FOE_GUID)
    endFight(LIB, { { "Me", 65 } })
    eq(GK.char.points, 10)
    eq(#letters, 0, "no letter: the title's splash says it")
end)

-- "Pet kills only giving assists makes no sense for a BM hunter" (a player on CurseForge, 2026-11-27), three times
-- more since (#60): PARTY_KILL never names a pet's blow, so its death came as a stranger's. The game's own count of
-- your killing blows (statistic 1487) rising as they die says it was yours - when nothing else explains the rise.
test("a pet's kill: killing blows up as they die, and nothing else to explain it, is a kill, not an assist", function()
    local stat, FOE2 = 100, "Player-1-000FOE2"
    local function Hunter(opts)
        local GK, LIB = bootKills()
        local guid = _G.UnitGUID
        _G.UnitGUID = function(unit)
            if unit == "pet" then return "Pet-0-WOLF" end
            if unit == "pettarget" then return opts.petOn end
            if unit == "target" and opts.target then return opts.target end
            return guid(unit)
        end
        _G.UnitExists = function(unit) return _G.UnitGUID(unit) ~= nil end
        _G.UnitIsPlayer = function(unit)
            local g = _G.UnitGUID(unit)
            return g ~= nil and g:find("^Player%-") ~= nil
        end
        local info = _G.GetPlayerInfoByGUID
        _G.GetPlayerInfoByGUID = function(g)
            if g == FOE2 then return "Rogue", "ROGUE", "Orc", "Orc", 2, "Edvard Kniv", "Realm" end
            return info(g)
        end
        _G.C_DamageMeter.GetCombatSessionFromType = function()
            local list = { { sourceGUID = FOE_GUID } }
            if opts.mob then list[2] = { sourceGUID = "Creature-0-1-1-1-3000-0000BEAR" } end
            return { combatSources = list }
        end
        stat = 100
        _G.GetStatistic = function(id) return id == 1487 and tostring(stat) or "--" end
        LIB.fire("PLAYER_ENTERING_WORLD")                           -- where the count stands
        return GK, LIB
    end
    local function Blow(LIB)
        stat = stat + 1
        LIB.fire("CRITERIA_UPDATE")
    end
    local function Says(GK, words, what)
        assert(GK.LastAssistDebug():find(words, 1, true), what .. ": /grudge debug says " .. GK.LastAssistDebug())
    end
    -- the pet on them, the count up as they die: a kill
    local GK, LIB = Hunter({ petOn = FOE_GUID })
    GK.OnUnitDied(FOE_GUID)
    Blow(LIB)
    W.advance(3)
    endFight(LIB, { { "Me", 300 } })
    eq(GK.char.kills .. "/" .. GK.char.assists, "1/0", "the pet's kill: a kill")
    eq(#GK.sentKills, 1, "told the guild as a kill")
    Says(GK, "your pet on them", "the pet's kill")
    -- the game's own order (a hunter on live, #60, 2026-12-08): the count up first, then UNIT_DIED, in one frame
    GK, LIB = Hunter({ petOn = FOE_GUID })
    Blow(LIB)
    GK.OnUnitDied(FOE_GUID)
    W.advance(3)
    endFight(LIB, { { "Me", 300 } })
    eq(GK.char.kills .. "/" .. GK.char.assists, "1/0", "the count up a line before UNIT_DIED: a kill")
    Says(GK, "your pet on them", "the game's order")
    -- the pet's kill on your target ("same issue in latest patch", a hunter on CurseForge after 1.17.0, 2026-12-11):
    -- the game tells of the death twice in that frame, by UNIT_DIED and PLAYER_TARGET_DIED, and the second look at
    -- the count found the rise taken by the first and wrote "did not go up" over its kill
    GK, LIB = Hunter({ petOn = FOE_GUID, target = FOE_GUID })
    Blow(LIB)
    LIB.fire("UNIT_DIED", FOE_GUID)
    LIB.fire("PLAYER_TARGET_DIED")
    W.advance(3)
    endFight(LIB, { { "Me", 300 } })
    eq(GK.char.kills .. "/" .. GK.char.assists, "1/0", "the pet's kill on your target: a kill")
    Says(GK, "your pet on them", "the pet's kill on your target")
    -- no pet target seen, and only enemy players in the fight: a kill
    GK, LIB = Hunter({})
    GK.OnUnitDied(FOE_GUID)
    Blow(LIB)
    W.advance(3)
    endFight(LIB, { { "Me", 300 } })
    eq(GK.char.kills .. "/" .. GK.char.assists, "1/0", "no mob in the fight: a kill")
    Says(GK, "no mob in the fight", "no mob")
    -- no pet target seen, and a mob in the fight: the rise may be the mob's, an assist
    GK, LIB = Hunter({ mob = true })
    GK.OnUnitDied(FOE_GUID)
    Blow(LIB)
    W.advance(3)
    endFight(LIB, { { "Me", 300 } })
    eq(GK.char.kills .. "/" .. GK.char.assists, "0/1", "a mob in the fight, the pet not seen on them: an assist")
    Says(GK, "had a mob in it", "a mob")
    -- the count the same: an assist, as before
    GK, LIB = Hunter({ petOn = FOE_GUID })
    GK.OnUnitDied(FOE_GUID)
    W.advance(3)
    endFight(LIB, { { "Me", 300 } })
    eq(GK.char.kills .. "/" .. GK.char.assists, "0/1", "no rise: an assist")
    Says(GK, "did not go up", "no rise")
    -- the count up, but a mob of ours died in that second too: an assist
    GK, LIB = Hunter({ petOn = FOE_GUID })
    GK.OnUnitDied(FOE_GUID)
    GK.OnPartyKill("Player-1-0000ME", "Creature-0-1-1-1-3000-0000BEAR")
    Blow(LIB)
    W.advance(3)
    endFight(LIB, { { "Me", 300 } })
    eq(GK.char.kills .. "/" .. GK.char.assists, "0/1", "our own blow on a mob explains the rise: an assist")
    Says(GK, "a kill of your own", "our own blow")
    -- the count up with an XP line: a mob's, an assist
    GK, LIB = Hunter({ petOn = FOE_GUID })
    GK.OnUnitDied(FOE_GUID)
    LIB.fire("CHAT_MSG_COMBAT_XP_GAIN", "Bear dies, you gain 40 experience.")
    Blow(LIB)
    W.advance(3)
    endFight(LIB, { { "Me", 300 } })
    eq(GK.char.kills .. "/" .. GK.char.assists, "0/1", "an XP line with the rise: an assist")
    Says(GK, "XP line", "an XP line")
    -- the pet on a mob as they died: an assist, even with no mob in the meter
    GK, LIB = Hunter({ petOn = "Creature-0-1-1-1-3000-0000BEAR" })
    GK.OnUnitDied(FOE_GUID)
    Blow(LIB)
    W.advance(3)
    endFight(LIB, { { "Me", 300 } })
    eq(GK.char.kills .. "/" .. GK.char.assists, "0/1", "the pet on a mob: an assist")
    Says(GK, "your pet was on a mob", "the pet on a mob")
    -- two enemies dead in that second and one rise: whose it was can't be told, two assists
    GK, LIB = Hunter({})
    W.fight.dmg[FOE2] = { { "Me", 200 } }
    GK.OnUnitDied(FOE_GUID)
    GK.OnUnitDied(FOE2)
    Blow(LIB)
    W.advance(3)
    endFight(LIB, { { "Me", 300 } })
    eq(GK.char.kills .. "/" .. GK.char.assists, "0/2", "two dead, one rise: two assists")
    -- the count up since the last read, but not as they died (a loading screen read it): an assist
    GK, LIB = Hunter({ petOn = FOE_GUID })
    stat = stat + 3
    LIB.fire("PLAYER_ENTERING_WORLD")
    GK.OnUnitDied(FOE_GUID)
    W.advance(3)
    endFight(LIB, { { "Me", 300 } })
    eq(GK.char.kills .. "/" .. GK.char.assists, "0/1", "a rise read at a loading screen is no blow of the moment")
    _G.GetStatistic, _G.UnitIsPlayer = nil, nil
end)

test("old race portraits: the face from the old sheet, today's icon for a race it lacks, no face guessed", function()
    local GK = bootSheets({ me = ME })
    local tex = {}
    function tex:SetAtlas(atlas) self.atlas, self.file = atlas, nil end
    function tex:SetTexture(file) self.file, self.atlas = file, nil end
    function tex:SetTexCoord(...) self.coords = { ... } end
    eq(GK.db.oldPortraits, true, "on by default, whichever skin")
    eq(GK.SetPortrait(tex, { rf = "Orc", sx = 3 }), "race")
    eq(tex.file, "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Races", "the old sheet, out of the box")
    GK.db.look = "classic"
    eq(GK.SetPortrait(tex, { rf = "Orc", sx = 3 }), "race")
    eq(tex.file, "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Races", "the Classic skin as well")
    GK.db.look = nil
    GK.db.oldPortraits = true
    eq(GK.SetPortrait(tex, { rf = "Orc", sx = 3 }), "race")
    eq(tex.file, "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Races", "the old sheet")
    eq(math.floor(tex.coords[1] * 1000 + 0.5), 385, "Orc: the fourth column")
    eq(math.floor(tex.coords[3] * 1000 + 0.5), 770, "female: the fourth row")
    eq(GK.SetPortrait(tex, { rf = "Vulpera", sx = 2 }), "race")
    eq(tex.atlas, "raceicon128-vulpera-male", "not on the sheet: today's icon")
    -- Skyborne's face is named with Forever's suffix (build 71139): without it the atlas is not found
    eq(GK.SetPortrait(tex, { rf = "Skyborne", sx = 3 }), "race")
    eq(tex.atlas, "raceicon128-skyborne-female-c60", "Skyborne: its own name")
    local old = CLASS_ICON_TCOORDS
    CLASS_ICON_TCOORDS = { MAGE = { 0, 1, 0, 1 } }
    eq(GK.SetPortrait(tex, { rf = "Orc", c = "MAGE" }), "class", "no sex known: the crest, never a guessed face")
    CLASS_ICON_TCOORDS = old
    GK.db.oldPortraits = false
    eq(GK.SetPortrait(tex, { rf = "Orc", sx = 3 }), "race")
    eq(tex.atlas, "raceicon128-orc-female", "the setting off: today's icon")
end)

-- ---------------------------------------------------------------------------
-- An order somebody got, for the guildie who was not there (Guild.lua): fulfilled, it left the open orders
-- for the closed ones folded under them, and one line of news was all anyone else saw ("noen drepte en på
-- kill order nå. men det er ikke egentlig mulig for meg, som ikke var med, å egentlig se det", the owner,
-- 2026-11-14)
-- ---------------------------------------------------------------------------
--- Guild.lua with the letters an order would bring counted, not written (Letters.lua is not loaded).
local function bootOrders()
    local GK, LIB = boot({ me = ME })
    W.loadFile("Core/Guild.lua", GK)                -- through the mock, so a control can cut a rule out of it
    local letters = {}
    for _, kind in ipairs({ "OrderLetter", "CompleteLetter", "PaidLetter", "ExpiredLetter" }) do
        GK[kind] = function() letters[#letters + 1] = kind end
    end
    return GK, LIB, letters
end

--- Kari posts an order on each of these, open, with a bounty of 20s; returns each by its target's name.
local function kariOrders(GK, ...)
    local now, by = time(), {}
    for i, name in ipairs({ ... }) do
        GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 100 + i, name .. "-Realm", "ROGUE", "Orc", 35, "", 2000, now,
            now + 86400, "o", "", ""), "GUILD", KARI)
        by[name] = GK.Store().orders[KARI .. "#" .. (100 + i)]
        assert(by[name] and by[name].state == "o", "the order on " .. name .. " should be open")
    end
    return by
end

-- A poster written "-" has no key at all (GK.LocalKey gives nil), and each message naming such an order raised a Lua
-- error (the validation audit's H16, 2026-11-28).
test("an order's poster written as '-' names no order and raises no Lua error", function()
    local GK = bootOrders()
    local o = kariOrders(GK, "Aaa")
    for _, text in ipairs({ msg("F", 1, "-", 101, "Hillsbrad", ""), msg("T", 1, "-", 101, 5000),
            msg("P", 1, "-", 101, EDVARD, 5000), msg("Y", 1, "-", 101), msg("S", 1, "--", 101, "Hillsbrad", 35) }) do
        local ok, err = pcall(GK.ReceiveForTest, "Grudgekeeper", text, "GUILD", EDVARD)
        assert(ok, text .. " raised: " .. tostring(err))
    end
    eq(o.Aaa.state, "o", "Kari's order untouched")
end)

-- ---------------------------------------------------------------------------
-- The debts (#18, choice 11, 2026-11-29): every client that heard an order got keeps what is owed, and decides from
-- both sides' words - the payer's Y and the hunter's I (received or not). No Y after three days and no "received"
-- stops the payer's new orders; Y with "not received" is a dispute, kept and never a lock.
-- ---------------------------------------------------------------------------
local DAYS3 = 3 * 86400 + 60

--- Kari posts a new open order with this id; the order as we keep it, or nil when it was dropped.
local function kariPosts(GK, id, name)
    local now = time()
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, id, name .. "-Realm", "ROGUE", "Orc", 35, "", 0, now, now + 86400,
        "o", "", ""), "GUILD", KARI)
    return GK.Store().orders[KARI .. "#" .. id]
end

local function edvardGets(GK, id)
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, id, "Hillsbrad Foothills", ""), "GUILD", EDVARD)
end

test("debts: a guildie who has owed a bounty three days with no word of paying posts no new order", function()
    local GK = bootOrders()
    kariOrders(GK, "Aaa")
    edvardGets(GK, 101)
    assert(kariPosts(GK, 104, "Ddd"), "inside three days: a new order of hers is kept")
    W.advance(DAYS3)
    eq(#GK.Unpaid(KARI), 1, "her 20s to Edvard stands owed")
    eq(kariPosts(GK, 105, "Eee"), nil, "past three days with no word of paying: her new order is dropped")
    GK.ReceiveForTest("Grudgekeeper", msg("Y", 1, KARI, 101, EDVARD), "GUILD", KARI)
    eq(#GK.Unpaid(KARI), 0, "she says she paid Edvard")
    assert(kariPosts(GK, 106, "Fff"), "paid for now: her new order is kept, though Edvard has said nothing yet")
end)

test("debts: the hunter's word that it came frees the payer, and nobody else's word does", function()
    local GK = bootOrders()
    local o = kariOrders(GK, "Aaa")
    edvardGets(GK, 101)
    W.advance(DAYS3)
    GK.ReceiveForTest("Grudgekeeper", msg("I", 1, KARI, 101, KARI, "r"), "GUILD", GANK)
    eq(GK.GotWord(o.Aaa, KARI, GANK), nil, "one who didn't get the target says nothing about it")
    eq(kariPosts(GK, 105, "Eee"), nil, "still locked")
    GK.ReceiveForTest("Grudgekeeper", msg("I", 1, KARI, 101, KARI, "r"), "GUILD", EDVARD)
    eq(GK.GotWord(o.Aaa, KARI, EDVARD), "r")
    assert(kariPosts(GK, 106, "Fff"), "Edvard says it came, with no Y from her (paid from another character): free")
    GK.ReceiveForTest("Grudgekeeper", msg("I", 1, KARI, 101, KARI, "n"), "GUILD", EDVARD)
    eq(GK.GotWord(o.Aaa, KARI, EDVARD), "r", "received is never undone by a later not received")
end)

test("debts: paid and not received is a dispute, kept, never a lock, and ends when it comes", function()
    local GK = bootOrders()
    local o = kariOrders(GK, "Aaa")
    edvardGets(GK, 101)
    GK.ReceiveForTest("Grudgekeeper", msg("Y", 1, KARI, 101, EDVARD), "GUILD", KARI)
    W.advance(DAYS3)
    GK.ReceiveForTest("Grudgekeeper", msg("I", 1, KARI, 101, KARI, "n"), "GUILD", EDVARD)
    local d = GK.db.disputes and GK.db.disputes[o.Aaa.key .. "|" .. KARI .. "|" .. EDVARD]
    assert(d, "the dispute is kept")
    eq(d.payer .. "/" .. d.hunter .. "/" .. d.share, KARI .. "/" .. EDVARD .. "/2000")
    assert(d.paidSaid and d.notSaid, "with when each side said it")
    assert(kariPosts(GK, 105, "Eee"), "a dispute is no lock")
    GK.ReceiveForTest("Grudgekeeper", msg("I", 1, KARI, 101, KARI, "r"), "GUILD", EDVARD)
    eq(d.ended, "received", "it came after all: the dispute says how it ended")
end)

test("debts: not received first and the payer's Y after it is the same dispute", function()
    local GK = bootOrders()
    local o = kariOrders(GK, "Aaa")
    edvardGets(GK, 101)
    W.advance(DAYS3)
    GK.ReceiveForTest("Grudgekeeper", msg("I", 1, KARI, 101, KARI, "n"), "GUILD", EDVARD)
    eq(kariPosts(GK, 105, "Eee"), nil, "nothing from her and not received: locked")
    eq(GK.db.disputes and GK.db.disputes[o.Aaa.key .. "|" .. KARI .. "|" .. EDVARD], nil, "no Y yet: no dispute")
    GK.ReceiveForTest("Grudgekeeper", msg("Y", 1, KARI, 101, EDVARD), "GUILD", KARI)
    assert(GK.db.disputes[o.Aaa.key .. "|" .. KARI .. "|" .. EDVARD], "her Y against his not received: a dispute")
    assert(kariPosts(GK, 106, "Fff"), "and no lock")
end)

test("debts: our own new order is refused while we owe past three days, and says whom to pay", function()
    local GK = bootOrders()
    GK.FaceOf = function() return {} end              -- Sightings.lua's, not loaded here
    local mine = GK.PostOrder({ key = "Aaa", c = "ROGUE", r = "Orc", l = 35 }, 2000)
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, ME, mine.id, "Hillsbrad Foothills", ""), "GUILD", EDVARD)
    eq(mine.state, "d")
    W.advance(DAYS3)
    local o, why = GK.PostOrder({ key = "Bbb", c = "MAGE", r = "Troll", l = 40 }, 0)
    eq(o, nil, "not sent")
    assert(why and why:find("You owe Edvard", 1, true), "says whom: " .. tostring(why))
    GK.PayShare(mine)
    assert(GK.PostOrder({ key = "Bbb", c = "MAGE", r = "Troll", l = 40 }, 0), "paid: posted")
end)

test("debts: money from one who owes us is said received, the oldest part first, a part short waiting", function()
    local GK = bootOrders()
    W.LIB.Debounce = function() end                   -- our row after the kill: not this test's
    local o = kariOrders(GK, "Aaa", "Bbb")
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 101, "Hillsbrad Foothills", ""), "GUILD", ME)
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 102, "Arathi Highlands", ""), "GUILD", ME)
    o.Aaa.doneAt, o.Bbb.doneAt = time() - 7200, time() - 60
    eq(#GK.OwedToMe(), 2, "Kari owes us twice")
    W.takeSent()
    GK.GotMoney(EDVARD, 5000)
    eq(#W.takeSent(), 0, "money from one who owes us nothing settles nothing")
    GK.GotMoney(KARI, 3000)
    eq(GK.GotWord(o.Aaa, KARI, ME), "r", "the older part came")
    eq(GK.GotWord(o.Bbb, KARI, ME), nil, "the newer one not yet")
    eq(GK.char.gotCredit[KARI], 1000, "the 10s left over waits toward it")
    local sent = W.takeSent()
    eq(#sent, 1)
    eq(sent[1].text, msg("I", 1, KARI, 101, KARI, "r"), "said to the guild")
    GK.GotMoney(KARI, 1000)
    eq(GK.GotWord(o.Bbb, KARI, ME), "r", "the rest came: the newer part too")
    eq(GK.char.gotCredit[KARI], nil)
    -- said again in our answer to a guildie who logs in, like a Y
    W.takeSent()
    GK.ReceiveForTest("Grudgekeeper", msg("Q", 1), "GUILD", EDVARD)
    W.advance(10)
    local again = false
    for _, m in ipairs(W.takeSent()) do
        if m.text == msg("I", 1, KARI, 101, KARI, "r") then again = true end
    end
    assert(again, "our word as a hunter goes in the answer")
end)

test("debts: the mailbox read a day after the payer said paid, nothing from them waiting: not received", function()
    local GK = bootOrders()
    local o = kariOrders(GK, "Aaa")
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 101, "Hillsbrad Foothills", ""), "GUILD", ME)
    local none = function() return false end
    GK.InboxRead(none)
    eq(GK.GotWord(o.Aaa, KARI, ME), nil, "she hasn't said she paid: nothing to say")
    GK.ReceiveForTest("Grudgekeeper", msg("Y", 1, KARI, 101, ME), "GUILD", KARI)
    GK.InboxRead(none)
    eq(GK.GotWord(o.Aaa, KARI, ME), nil, "inside a day: the letter may be on its way")
    W.advance(86400 + 1)
    GK.InboxRead(function(name) return name == KARI end)
    eq(GK.GotWord(o.Aaa, KARI, ME), nil, "a letter with money from her is waiting: not yet")
    W.takeSent()
    GK.InboxRead(none)
    eq(GK.GotWord(o.Aaa, KARI, ME), "n", "a day on, nothing from her: not received")
    eq(W.takeSent()[1].text, msg("I", 1, KARI, 101, KARI, "n"))
    assert(GK.db.disputes and GK.db.disputes[o.Aaa.key .. "|" .. KARI .. "|" .. ME], "her Y and our n: a dispute")
end)

test("fulfilled lately: the orders somebody got in the last day, the latest first - no other closed one", function()
    local GK = bootOrders()
    local o = kariOrders(GK, "Aaa", "Bbb", "Ccc", "Ddd", "Eee")
    eq(#GK.FulfilledLately(), 0, "open orders only: none")
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 101, "Hillsbrad Foothills", ""), "GUILD", EDVARD)
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 102, "Arathi Highlands", ""), "GUILD", EDVARD)
    eq(o.Aaa.state, "d")
    eq(o.Aaa.late, nil, "its F heard: the time is the kill's")
    o.Aaa.doneAt, o.Bbb.doneAt = time() - 3600, time() - 60
    local list = GK.FulfilledLately()
    eq(#list, 2)
    eq(list[1], o.Bbb, "the latest first")
    eq(list[2], o.Aaa)
    eq(#GK.FulfilledLately(1), 1, "no more than asked for")
    eq(GK.FulfilledLately(1)[1], o.Bbb, "...and the latest of them")
    -- paid is still got; withdrawn and expired were never got
    o.Aaa.state = "p"
    o.Ccc.state, o.Ccc.doneAt = "x", time()
    o.Ddd.state, o.Ddd.doneAt = "e", time()
    eq(#GK.FulfilledLately(), 2, "a paid one stays, a withdrawn and an expired one are none of them")
    -- a day on, it is one of the closed orders and no more
    o.Aaa.doneAt = time() - 86400 - 1
    eq(#GK.FulfilledLately(), 1, "not after a day")
    eq(GK.FulfilledLately()[1], o.Bbb)
end)

test("fulfilled lately: an order we only came to hear was closed is one, with no time of its own", function()
    local GK = bootOrders()
    local o = kariOrders(GK, "Aaa")
    -- Kari's own word that Edvard got them: we never heard his F (we were away, or it was lost)
    local now = time()
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 101, "Aaa-Realm", "ROGUE", "Orc", 35, "", 2000, now, now + 86400,
        "d", EDVARD, ""), "GUILD", KARI)
    eq(o.Aaa.state, "d")
    eq(o.Aaa.doneBy, EDVARD)
    eq(o.Aaa.late, true, "when it was got is not ours to say")
    eq(GK.FulfilledLately()[1], o.Aaa, "news to us all the same")
    -- one that arrives closed, never seen open, the same
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 109, "Zzz-Realm", "ROGUE", "Orc", 35, "", 0, now, now + 86400,
        "d", EDVARD, ""), "GUILD", KARI)
    local z = GK.Store().orders[KARI .. "#109"]
    eq(z.late, true)
    eq(#GK.FulfilledLately(), 2)
end)

-- ---------------------------------------------------------------------------
-- When a kill order was got (Daniel, 2026-11-29: someone logging on should see "fulfilled 3 days ago", not "just
-- now"). The kill's time goes on the end of F, C and O as killedAt. It only changes what the Done views say:
-- doneAt, which starts the debt lock and decides what is kept and passed on, stays the time we heard.
-- ---------------------------------------------------------------------------
--- Kari's order on Aaa, posted four days ago and got by Edvard three days ago, as her C says it now.
local function kariSaysGot(GK, killed, extra)
    local now = time()
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 101, "Aaa-Realm", "ROGUE", "Orc", 35, "", 2000, now - 4 * 86400,
        now + 86400, "d", EDVARD, "", "", "", "", killed, extra), "GUILD", KARI)
    return GK.Store().orders[KARI .. "#101"]
end

--- A message's fields, empty ones kept, by position.
local function fieldsOf(text)
    local fields = {}
    for v in (text .. ";"):gmatch("([^;]*);") do fields[#fields + 1] = v end
    return fields
end

test("kill time: the poster's C says when it was got; doneAt stays the time we heard", function()
    local GK = bootOrders()
    local now = time()
    local o = kariSaysGot(GK, now - 3 * 86400)
    eq(o.killedAt, now - 3 * 86400, "the kill's time, from field 18")
    eq(o.doneAt, now, "doneAt: when we heard, as before (the debt lock counts from it)")
    eq(o.late, true)
    eq(GK.KilledAt(o), now - 3 * 86400, "the Done views show the kill's time")
end)

test("kill time: a C from an older client without field 18 reads as before", function()
    local GK = bootOrders()
    local o = kariSaysGot(GK, nil)
    eq(o.killedAt, nil)
    eq(GK.KilledAt(o), o.doneAt, "no kill time: the time we heard")
end)

test("kill time: out of range, in the future, or before the order was posted is clamped or dropped", function()
    local GK = bootOrders()
    local now = time()
    eq(kariSaysGot(GK, "soon").killedAt, nil, "not a number")
    GK = bootOrders()
    eq(kariSaysGot(GK, now + 3600).killedAt, now, "never after we heard of it")
    GK = bootOrders()
    eq(kariSaysGot(GK, now - 10 * 86400).killedAt, now - 4 * 86400, "never before the order was posted")
end)

test("kill time: a poster whose clock runs ahead never makes it later than when we heard", function()
    local GK = bootOrders()
    local now = time()
    local o = kariSaysGot(GK, nil)                       -- heard closed, no kill time
    o.doneAt = now - 3600                                -- an hour ago
    -- Kari's C again, her clock two hours ahead: posted "in the future", so o.t is read as our now
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 101, "Aaa-Realm", "ROGUE", "Orc", 35, "", 2000, now + 7200,
        now + 86400, "d", EDVARD, "", "", "", "", now - 7200), "GUILD", KARI)
    eq(o.t, now, "the posted time is held to our now")
    eq(o.killedAt, now - 3600, "the kill time stops at when we heard, not at the posted time")
end)

test("kill time: none on an open or withdrawn order", function()
    local GK = bootOrders()
    local now = time()
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 101, "Aaa-Realm", "ROGUE", "Orc", 35, "", 2000, now - 86400,
        now + 86400, "x", "", "", "", "", "", now - 60), "GUILD", KARI)
    eq(GK.Store().orders[KARI .. "#101"].killedAt, nil, "withdrawn: nobody got them")
end)

test("kill time: a relay (O) gives it when we have none, and never overwrites the poster's", function()
    local GK = bootOrders()
    local now = time()
    local function relay(killed)
        GK.ReceiveForTest("Grudgekeeper", msg("O", 1, KARI, 101, "Aaa-Realm", "ROGUE", "Orc", 35, "", 2000,
            now - 4 * 86400, now + 86400, "d", EDVARD, "", "", "", "", killed), "GUILD", EDVARD)
        return GK.Store().orders[KARI .. "#101"]
    end
    eq(relay(now - 2 * 86400).killedAt, now - 2 * 86400, "field 19 of O")
    eq(relay(now - 3600).killedAt, now - 2 * 86400, "a second relay: the first we had stands")
    GK = bootOrders()
    kariSaysGot(GK, now - 3 * 86400)
    eq(relay(now - 3600).killedAt, now - 3 * 86400, "the poster's word stands over a relay")
end)

test("kill time: the hunter's F carries it, said again later too, and fills in an order closed late", function()
    local GK = bootOrders()
    local now = time()
    local o = kariSaysGot(GK, nil)                       -- closed by Kari's C, no kill time: late
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 101, "Hillsbrad Foothills", "", now - 60), "GUILD", KARI)
    eq(o.killedAt, nil, "not the hunter: an F from anyone else says nothing about when")
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 101, "Hillsbrad Foothills", "", now - 3 * 86400), "GUILD", EDVARD)
    eq(o.killedAt, now - 3 * 86400, "Edvard got them: his F says when")
    o.killedAt = now - 3600                              -- as if a relay had come first, with another time
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 101, "Hillsbrad Foothills", "", now - 3 * 86400), "GUILD", EDVARD)
    eq(o.killedAt, now - 3 * 86400, "the hunter's word goes over a relay's")
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 101, "Hillsbrad Foothills", ""), "GUILD", EDVARD)
    eq(o.killedAt, now - 3 * 86400, "an F without the time keeps what we had")
    -- an F heard as it happens, from an older client without field 7: no kill time, and doneAt is right anyway
    local o2 = kariPosts(GK, 102, "Bbb")
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 102, "Hillsbrad Foothills", ""), "GUILD", EDVARD)
    eq(o2.killedAt, nil)
    eq(GK.KilledAt(o2), o2.doneAt)
end)

test("kill time: as the poster, our C says when the hunter's F said they were got", function()
    local GK = bootOrders()
    W.LIB.Debounce = function() end
    GK.FaceOf = function() return {} end
    assert(GK.PostOrder({ key = "Bbb", c = "MAGE", r = "Troll", l = 40 }, 0), "posted")
    local o
    for _, x in pairs(GK.Store().orders) do if x.by == ME then o = x end end
    local now = time()
    W.advance(600)
    W.takeSent()
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, ME, o.id, "Hillsbrad Foothills", "", now + 60), "GUILD", EDVARD)
    eq(o.killedAt, now + 60)
    local c
    for _, m in ipairs(W.takeSent()) do if m.text:sub(1, 2) == "C;" then c = m.text end end
    assert(c, "our word as the poster went out")
    eq(tonumber(fieldsOf(c)[18]), now + 60, "C field 18: the kill's time")
end)

test("kill time: our own kill sends it on F and on the O we pass on; a late one goes as none", function()
    local GK = bootOrders()
    local now = time()
    -- our kill on Kari's order
    local o = kariOrders(GK, "Aaa").Aaa
    W.LIB.Debounce = function() end                   -- our row after the kill: not this test's
    GK.FaceOf = function() return {} end              -- Core.lua's, not loaded here
    W.takeSent()
    GK.Fulfil(o, "Hillsbrad Foothills")
    eq(o.killedAt, now)
    local f
    for _, m in ipairs(W.takeSent()) do if m.text:sub(1, 2) == "F;" then f = m.text end end
    eq(f, msg("F", 1, KARI, 101, "Hillsbrad Foothills", "", now), "field 7: the kill's time")
    -- passed on to a guildie who logs in: field 19 of O carries it
    W.advance(3600)
    GK.ReceiveForTest("Grudgekeeper", msg("Q", 1), "GUILD", EDVARD)
    W.advance(30)
    local sent = {}
    for _, m in ipairs(W.takeSent()) do sent[m.text:sub(1, 2)] = m.text end
    assert(sent["O;"], "Kari's order passed on")
    eq(tonumber(fieldsOf(sent["O;"])[19]), now, "O field 19: the kill's time")
    -- an order we only heard was got, with no kill time from anyone: nothing goes in field 19
    GK = bootOrders()
    W.LIB.Debounce = function() end
    GK.FaceOf = function() return {} end
    kariSaysGot(GK, nil)
    W.advance(3600)
    W.takeSent()
    GK.ReceiveForTest("Grudgekeeper", msg("Q", 1), "GUILD", EDVARD)
    W.advance(30)
    local relayed = false
    for _, m in ipairs(W.takeSent()) do
        if m.text:sub(1, 2) == "O;" then
            relayed = true
            eq(fieldsOf(m.text)[19] or "", "", "never the time we heard it")
        end
    end
    assert(relayed, "the late order was passed on")
end)

-- ---------------------------------------------------------------------------
-- The ledger's pages (UI/Window.lua), loaded for real over Guild.lua and Profile.lua: their rows, views and links,
-- with no frame built. Leaderboard and News became one Guild tab on 2026-11-29, and the Kill orders row went from
-- All / Bounties / Mine to Guild / Mine / Done (#16).
-- ---------------------------------------------------------------------------
--- bootOrders with Profile.lua and Window.lua loaded; GK.OpenWindow records the tab it is asked for, as the
--- window itself needs frames.
local function bootLedger()
    local GK, LIB, letters = bootOrders()
    _G.UnitClass = function() return "Warrior", "WARRIOR" end
    _G.UnitRace = function() return "Human", "Human" end
    _G.UnitLevel = function() return 60 end
    _G.UnitSex = function() return 2 end
    GK.Ago = function() return "3 days ago" end                  -- Letters.lua's, not loaded here
    GK.OnLook = GK.OnLook or function() end
    GK.Seen = function() return nil end                          -- Sightings.lua's: nobody in sight
    GK.FaceOf = function() return {} end
    for _, file in ipairs({ "UI/Profile.lua", "UI/Window.lua" }) do
        W.loadFile(file, GK)                     -- through W, so a control can cut a rule out of it
    end
    GK.opened = {}
    GK.OpenWindow = function(page) GK.opened[#GK.opened + 1] = page end
    return GK, LIB, letters
end

local function page(GK, name)
    for i, def in ipairs(GK.LedgerPages) do
        if def.name == name then return def, i end
    end
end

-- fails without the kill's time in the Done views: they said the time we heard ("just now"), not when it was got
test("kill time: Done and the empty page say the kill's age, not when we heard", function()
    local GK = bootLedger()
    GK.Ago = function(t) return ("%d d ago"):format(math.floor((time() - t) / 86400 + 0.5)) end
    local now = time()
    local o = kariSaysGot(GK, now - 3 * 86400)
    eq(o.doneAt, now, "heard just now")
    local orders = page(GK, "Kill orders")
    orders.setView("done")
    eq(orders.items()[1].sub, "Edvard got them - 3 d ago", "Done row: the kill's age")
    orders.setView("guild")
    eq(select(2, orders.items()), "No open kill orders. The last one, on Aaa, was got by Edvard 3 d ago.")
end)

-- fails while Done lists and orders by doneAt: a kill from days ago heard today came first, and one from before the
-- week stayed for another week (Daniel, 2026-12-01: "we changed the done list as well")
test("kill time: Done lists and orders by when it was got, and a kill from before the week is not in it", function()
    local GK = bootLedger()
    local now = time()
    local a = kariSaysGot(GK, now - 3 * 86400)            -- heard now, got 3 days ago
    local b = kariPosts(GK, 102, "Bbb")                   -- heard as it happened, an hour ago
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 102, "Hillsbrad Foothills", "", now), "GUILD", EDVARD)
    b.doneAt, b.killedAt = now - 3600, now - 3600
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 103, "Ccc-Realm", "ROGUE", "Orc", 35, "", 0, now - 9 * 86400,
        now - 7 * 86400, "d", EDVARD, "", "", "", "", now - 8 * 86400), "GUILD", KARI)
    local c = GK.Store().orders[KARI .. "#103"]
    eq(c.doneAt, now, "heard now")
    local list = GK.FulfilledLately(nil, 7 * 86400)
    eq(#list, 2, "got 8 days ago: not in the week, though heard today")
    eq(list[1], b, "the later kill first")
    eq(list[2], a)
    eq(#GK.FulfilledLately(), 1, "the last day: only the kill from an hour ago")
    local orders = page(GK, "Kill orders")
    orders.setView("done")
    local items = orders.items()
    eq(#items, 2)
    eq(items[1].key, "d:" .. b.key)
    eq(items[2].ts, now - 3 * 86400, "a row's time is the kill's")
end)

local function linkTexts(def)
    local out = {}
    for i, l in ipairs(def.links()) do out[i] = l.text .. (l.on and "*" or "") end
    return table.concat(out, "|")
end

-- Who sees each page (the design's "Who sees each page"; the owner, 2026-11-30): a tag for each view, none where a
-- view mixes the guild's and the public board's, and You's line says it instead.
test("ledger: each page says who sees it - GUILD ONLY, PUBLIC, ONLY YOU - and Mine and You none", function()
    local GK = bootLedger()
    GK.SetPublicBoard(true)
    W.advance(1)
    local function tagOf(name, view)
        local def = page(GK, name)
        if view then def.setView(view) end
        return def.tag and def.tag() or "none"
    end
    eq(tagOf("Kill orders", "guild"), "GUILD ONLY")
    eq(tagOf("Kill orders", "done"), "GUILD ONLY")
    eq(tagOf("Kill orders", "public"), "PUBLIC")
    eq(tagOf("Kill orders", "mine"), "none", "Mine mixes the two")
    eq(tagOf("Leaderboard", "week"), "GUILD ONLY")
    eq(tagOf("Leaderboard", "public"), "PUBLIC")
    eq(tagOf("News"), "GUILD ONLY", "the News, a tab of its own again")
    eq(tagOf("Death Note"), "ONLY YOU")
    eq(tagOf("Grudges", "guild"), "GUILD ONLY")
    eq(tagOf("You"), "none")
    eq(page(GK, "You").sub(), "Your record; your week is on the public board too", "...its line says it instead")
    GK.SetPublicBoard(false)
    eq(page(GK, "You").sub(), "Your record, and what you did lately")
end)

-- The News a tab of its own again, and You a step apart with Karma (the owner, 2026-12-01: "flytt tab You bort ved
-- Karma. og jeg tror jeg vil ha News tab tilbake"). From #16 to then the News was a view of Leaderboard.
test("ledger: Leaderboard is the second tab with This week and All time; the News a tab again; You with Karma", function()
    local GK = bootLedger()
    local names = {}
    for i, def in ipairs(GK.LedgerPages) do names[i] = def.name end
    eq(table.concat(names, "|"), "Kill orders|Leaderboard|Death Note|Grudges|News|You")
    eq(page(GK, "You").side, "right", "You a step apart, on Karma's side")
    eq(page(GK, "News").side, nil, "the News with the rest")
    local guild = GK.LedgerPages[2]
    eq(linkTexts(guild), "This week*|All time", "the week first, and no News view")
    eq(guild.headings()[6][1], "Points", "the board's headings")
    eq(guild.onlyMine(), false, "the board has no Only mine")
    guild.links()[2].click()
    eq(guild.linksTail(), "", "resets in: the week's alone")
    local news = page(GK, "News")
    eq(news.headings[1][1], "What happened")
    eq(linkTexts(news), "Guild*|Mine", "Guild and Mine: the kill orders got are Kill orders' Done")
end)

-- The leaderboard runs to 100 since #66 (the owner, 2026-12-07: "slik at det vises mer enn 25"); the News stays at 25.
-- Fails without it: the board stopped at 26, the top 25 and you.
test("ledger: the Leaderboard shows the top 100 and keeps you past them, and the News stops at 25", function()
    local GK = bootLedger()
    local guild = GK.LedgerPages[2]
    local board = GK.Store().board
    for i = 1, 110 do board["Guildie" .. i] = { p = 200 - i, k = 1, d = 0, total = 200 - i, w = GK.Week(), t = time() } end
    for i = 1, 30 do GK.Store().feed[i] = { t = time() - i, who = KARI, kind = "K", n = "Foe" .. i .. "-Realm", p = 1 } end
    guild.setView("all")
    local items = guild.items()
    local sorted = GK.SortItems(items, guild)
    eq(#items, 101, "the top 100 and you")
    eq(items[100].rank, 100)
    eq(sorted[101].mine, true, "you, last, at your own place")
    eq(sorted[101].rank, 111, "under the 110 ahead of you")
    eq(#sorted, #items, "the board is not cut by the News's max")
    local newsPage = page(GK, "News")
    local news, all = GK.SortItems((newsPage.items()), newsPage)
    eq(#news, 25)
    eq(all, 30)
end)

-- Guild and Mine at the top of the News in place of Only mine (the owner, 2026-12-01: "i news, endre så "only mine"
-- isteden er en tab som vi har på kill orders"). Fails without it: the News had no links, and Only mine showed on it.
test("ledger: the News is Guild and Mine, Mine your lines alone, and Only mine is gone from it", function()
    local GK = bootLedger()
    local news = page(GK, "News")
    local feed = GK.Store().feed
    feed[1] = { t = time() - 10, who = KARI, kind = "D", n = "Foe One", c = "ROGUE" }
    feed[2] = { t = time() - 20, who = ME, kind = "K", n = "Foe Two", c = "MAGE", p = 2 }
    feed[3] = { t = time() - 30, who = EDVARD, kind = "K", n = "Foe Three", c = "MAGE", p = 1 }
    eq(linkTexts(news), "Guild*|Mine")
    eq(news.onlyMine(), false, "no Only mine on the News")
    eq(#news.items(), 3, "Guild: every line")
    news.links()[2].click()
    eq(linkTexts(news), "Guild|Mine*")
    local mine = news.items()
    eq(#mine, 1, "Mine: yours alone")
    eq(mine[1].own, true)
    news.links()[1].click()
    GK.db.mineOnly = true                                   -- ticked on another page: nothing here
    eq(#GK.SortItems((news.items()), news), 3, "Only mine ticked elsewhere hides nothing on Guild")
    GK.db.mineOnly = false
    -- what opens the News from outside lands on Guild; asked for Mine, on Mine
    news.links()[2].click()
    GK.OpenLedgerView("News")
    eq(linkTexts(news), "Guild*|Mine", "opened from outside: Guild")
    GK.OpenLedgerView("News", "mine")
    eq(linkTexts(news), "Guild|Mine*")
    table.remove(feed, 2)
    local none, why = news.items()
    eq(#none, 0, "Mine with none of yours")
    eq(why, "Nothing of yours in the last minute. That is as far back as the News goes.", "how far back it looked")
    for i = #feed, 1, -1 do feed[i] = nil end
    eq(select(2, news.items()), "Nothing of yours yet. Your kills, deaths and kill orders show up here as they happen.",
        "nothing in the News at all")
end)

-- An empty page says how long it has been quiet (the owner, 2026-12-01: "noe tekst som sier at det ikke har skjedd
-- noe her siste X timene"). Fails without it: the News's Mine said "Nothing of yours yet" whatever the News held, and
-- an empty Kill orders named no last order.
test("ledger: an empty page says how long: the News's Mine how far back, Kill orders the last one", function()
    local GK = bootLedger()
    local news = page(GK, "News")
    local feed = GK.Store().feed
    feed[1] = { t = time() - 60, who = KARI, kind = "D", n = "Foe One", c = "ROGUE" }
    feed[2] = { t = time() - 3 * 86400 - 60, who = EDVARD, kind = "D", n = "Foe Two", c = "MAGE" }
    news.setView("mine")
    local tail = ". That is as far back as the News goes."
    eq(select(2, news.items()), "Nothing of yours in the last 3 days" .. tail)
    feed[2].t = time() - 5 * 3600 - 60
    eq(select(2, news.items()), "Nothing of yours in the last 5 hours" .. tail, "hours, rounded down")
    feed[2].t = time() - 90 * 60
    eq(select(2, news.items()), "Nothing of yours in the last hour" .. tail)
    feed[2].t = time() - 12 * 60 - 5
    eq(select(2, news.items()), "Nothing of yours in the last 12 minutes" .. tail)
    news.setView("guild")
    -- Kill orders, Guild and Mine: none heard of, then the last one posted, then the last one got
    local orders = page(GK, "Kill orders")
    orders.setView("guild")
    eq(select(2, orders.items()), "No open kill orders. Post one with the button at the top, or right-click an enemy player.")
    orders.setView("mine")
    eq(select(2, orders.items()), "None of yours open. Post one with the button at the top, or put gold on one under Guild.")
    local store = GK.Store().orders
    store.old = { key = "old", n = "Zen Loren", state = "e", t = time() - 4 * 86400, by = ME }
    eq(select(2, orders.items()), "None of yours open. Your last, on Zen Loren, was posted 3 days ago.")
    store.got = { key = "got", n = "Pølse Hans", state = "d", t = time() - 2 * 86400, by = KARI, doneBy = EDVARD,
        doneAt = time() - 86400 }
    eq(select(2, orders.items()), "None of yours open. Your last, on Zen Loren, was posted 3 days ago.",
        "Mine: Kari's order is not yours")
    orders.setView("guild")
    eq(select(2, orders.items()), "No open kill orders. The last one, on Pølse Hans, was got by Edvard 3 days ago.",
        "the latest posted, and who got it")
    store.got.doneBy = ME
    eq(select(2, orders.items()), "No open kill orders. The last one, on Pølse Hans, was got by you 3 days ago.")
end)

-- The week the quiet page counts from (Window.lua, GuildWeek): a week before the next reset, or where the weeks
-- counted from 1970 start where the client can't say
test("the week starts a week before the next reset", function()
    local GK = bootLedger()
    local saved = _G.C_DateAndTime
    _G.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return 3600 end }
    local now = time()
    local start = GK.WeekStart()
    assert(math.abs(start - (now + 3600 - 7 * 86400)) <= 1, "a week before the reset: " .. tostring(start))
    _G.C_DateAndTime = nil
    eq(GK.WeekStart() % (7 * 86400), 0, "no reset known: the start of the week counted from 1970")
    _G.C_DateAndTime = saved
end)

-- fails without #16: the links were All*|Bounties|Mine
test("ledger: the Kill orders row is Guild, Mine, Done; an order without gold is under Guild", function()
    local GK = bootLedger()
    local o = kariOrders(GK, "Aaa", "Bbb")
    o.Bbb.reward, o.Bbb.pot = 0, nil
    local orders = page(GK, "Kill orders")
    eq(linkTexts(orders), "Guild*|Mine|Done")
    eq(#orders.items(), 2, "with gold and without, one list")
    eq(orders.foot(), nil, "Guild has no footnote")
    orders.links()[3].click()
    eq(linkTexts(orders), "Guild|Mine|Done*")
end)

-- fails without #16: there was no Done, and the News's Kill orders view went back a day
test("ledger: Done is what the guild got in the last week, the latest first, with who, where and when", function()
    local GK = bootLedger()
    local o = kariOrders(GK, "Aaa", "Bbb", "Ccc", "Ddd")
    for id = 101, 103 do
        GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, id, "Hillsbrad Foothills", ""), "GUILD", EDVARD)
    end
    o.Aaa.doneAt = time() - 3 * 86400                -- in the week
    o.Bbb.doneAt = time() - 8 * 86400                -- a closed order kept, past the week
    o.Ccc.doneAt, o.Ccc.doneBy = time() - 3600, ME   -- yours, and the latest
    local orders = page(GK, "Kill orders")
    orders.setView("done")
    local items = orders.items()
    eq(#items, 2, "Ddd is open, Bbb older than a week")
    eq(items[1].key, "d:" .. o.Ccc.key, "the latest first")
    eq(items[1].sub, "you got them - Hillsbrad Foothills - 3 days ago")
    eq(items[1].own, true)
    eq(items[2].name, "Aaa")
    eq(items[2].sub, "Edvard got them - Hillsbrad Foothills - 3 days ago")
    eq(items[2].right, GK.Coins(2000), "the bounty at the right")
    eq(orders.foot(), "Kill orders the guild got in the last week. The open ones are under Guild.")
    o.Aaa.reward = 0
    eq(orders.items()[2].right, "", "no gold: nothing there, not \"honour\"")
end)

test("ledger: a Done row's card says when, who got them, the bounty, the order and its pot", function()
    local GK = bootLedger()
    local o = kariOrders(GK, "Aaa").Aaa
    o.note = "Camped the flight master"
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 101, "Hillsbrad Foothills", ""), "GUILD", EDVARD)
    o.doneAt, o.helpers = time() - 2 * 3600, { "Pølse Hans" }
    o.pot = { [NICE] = 3000 }
    local orders = page(GK, "Kill orders")
    orders.setView("done")
    local d = GK.CardForSpec(orders.items()[1].select)
    local rich = d.rich
    eq(rich.kicker, "Done - 2 h ago")
    eq(rich.sub, "Got by Edvard")
    assert(rich.info:find("Hillsbrad Foothills", 1, true), "the zone after level, race and class: " .. rich.info)
    eq(#rich.tiles, 3)
    eq(rich.tiles[1][2] .. "|" .. rich.tiles[2][2] .. "|" .. rich.tiles[3][2], "Bounty|Got|Helped")
    eq(rich.tiles[1][1], GK.Coins(5000))
    eq(rich.tiles[1][3], "from 2 guildies")
    eq(rich.tiles[2][1], "2h")
    eq(rich.tiles[3][1], "1", "one with the killing blow")
    eq(rich.sections[1].head, "The order")
    eq(rich.sections[1].rows[1][1], "Posted by")
    eq(rich.sections[1].rows[2][2], "Camped the flight master")
    eq(rich.sections[2].head, "The pot")
    eq(#rich.sections, 2, "no History on it")
    -- the same order from anywhere else keeps the closed order's card
    local other = GK.CardForSpec({ kind = "poster", order = o, t = { key = o.n } })
    eq(other.rich.kicker, "Order fulfilled")
end)

-- RowAtHome and ListFrame run only once the window is built, which takes frames: their source is read, as for the
-- share sheet. Fails without the review fixes of 2026-11-29: a guildie's card opened from outside turned All time
-- into This week, the footnote had no room under the rows, and the guild window's button opened tab 2 on News.
test("ledger: a guildie's card keeps All time, Done's footnote has room, the guild window opens the board", function()
    local GK = bootLedger()
    eq(page(GK, "Leaderboard").keepView, true)
    local function read(p) local fh = assert(io.open(W.dir .. p)); local s = fh:read("*a"); fh:close(); return s end
    local win, tab = read("UI/Window.lua"), read("UI/GuildTab.lua")
    local home = win:match("local function RowAtHome%(i, spec%)(.-)\nend\n")
    assert(home and home:find("if def.keepView then", 1, true), "RowAtHome puts the view that is up first")
    assert(home:find("for _, view in ipairs(views) do", 1, true), "...and looks in that order")
    -- the line 14 up and the rows over it at PAGE_H - 42, or 26 higher over a sort box (1.17.0)
    local frame = win:match("local function ListFrame%(def, line, foot, boxed%)(.-)\nend\n")
    assert(frame and frame:find("local footY = (foot and boxed) and 40 or 14", 1, true), "the foot's line, 14 up")
    assert(frame:find("foot and PAGE_H - 28 - footY", 1, true), "the rows stop over the foot's line")
    assert(win:find("ListFrame(def, last ~= nil or subText ~= \"\", footText ~= nil, pick ~= nil)", 1, true))
    assert(tab:find('view.open:SetScript("OnClick", function() GK.OpenLedgerView("Leaderboard", "board") end)', 1, true))
    assert(not tab:find("OpenWindow(2)", 1, true), "nothing opens the board by number alone")
end)

-- A got order pinned its card over Guild before #16; the News is a page of its own again since 2026-12-01, and what
-- opened it as the Leaderboard's view lands on it
test("ledger: Leaderboard, News and a got order land where they are", function()
    local GK = bootLedger()
    local guild, gi = page(GK, "Leaderboard")
    local _, ni = page(GK, "News")
    local orders = page(GK, "Kill orders")
    GK.OpenLedgerPage("News")
    eq(GK.opened[#GK.opened], ni, "the News by its name: its own page")
    GK.OpenLedgerView("Leaderboard", "news")
    eq(GK.opened[#GK.opened], ni, "the Leaderboard's old News view: the News page")
    GK.OpenLedgerView("Leaderboard", "board")
    eq(GK.opened[#GK.opened], gi)
    eq(guild.getView(), "week", "the board opens on the week")
    guild.setView("all")
    GK.OpenLedgerPage("Leaderboard")
    eq(guild.getView(), "all", "on the board already: as it was")
    -- "Guild", the tab's name for a day (#16 to #28): what opens it by that name lands on the board
    GK.OpenLedgerPage("Guild")
    eq(GK.opened[#GK.opened], gi)
    eq(guild.getView(), "all", "the old name: the board, as it was")
    GK.OpenLedgerView("News", "orders")
    eq(GK.opened[#GK.opened], 1)
    eq(linkTexts(orders), "Guild|Mine|Done*")
    local o = kariOrders(GK, "Aaa", "Bbb")
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 101, "Hillsbrad Foothills", ""), "GUILD", EDVARD)
    GK.OpenOrder(o.Bbb.key)
    eq(linkTexts(orders), "Guild*|Mine|Done", "an open order: under Guild")
    GK.OpenOrder(o.Aaa.key)
    eq(linkTexts(orders), "Guild|Mine|Done*", "got this week: under Done")
    eq(GK.opened[#GK.opened], 1)
end)

-- An order kept the level its target had when it was posted, for its seven days, while they levelled:
-- "når guildies finner bounty folk, er vi nødt til å oppdatere levelen deres i tillegg så guildies veit at de
-- er annen level enn når bounty ble lagt ut" (the owner, 2026-11-14). A sighting carried the level seen all
-- along (S, field 6), and nothing read it.
test("an order's level: a guildie's sighting raises it, on every order on them, and nothing lowers it", function()
    local GK = bootOrders()
    function GK.Warn() end
    function GK.KeepLooks() end
    local o = kariOrders(GK, "Aaa")
    local now = time()
    local function Order(by, id, name, level)
        GK.ReceiveForTest("Grudgekeeper", msg("C", 1, id, name .. "-Realm", "ROGUE", "Orc", level, "", 0, now, now + 86400,
            "o", "", ""), "GUILD", by)
        return GK.Store().orders[by .. "#" .. id]
    end
    local function Seen(level)
        GK.ReceiveForTest("Grudgekeeper", msg("S", 1, KARI, 101, "Hillsbrad", level, 1424, 500, 500), "GUILD", EDVARD)
    end
    eq(o.Aaa.l, 35, "posted at 35")
    local other = Order(EDVARD, 7, "Aaa", 34)
    eq(other.l, 34, "and Edvard's own order on them, posted at 34")
    Seen(38)
    eq(o.Aaa.l, 38, "seen at 38: the order says so")
    eq(o.Aaa.was, 35, "...and keeps what it said when posted")
    eq(o.Aaa.seen.l, 38, "...the sighting its own, as before")
    eq(other.l, 38, "...and so does the other order on them")
    eq(other.was, 34)
    Seen(36)
    eq(o.Aaa.l, 38, "a lower level - an older look, passed on late - is not taken")
    Seen(-1)
    eq(o.Aaa.l, 38, "too high for whoever looked to read: says nothing")
    Seen("many")
    eq(o.Aaa.l, 38, "no number: nothing")
    Seen(40)
    eq(o.Aaa.l, 40, "higher again")
    eq(o.Aaa.was, 35, "...what it said when posted stays the first")
    -- the poster's own copy, from before anyone saw them: it cannot set the level back
    eq(Order(KARI, 101, "Aaa", 35), o.Aaa, "Kari's order again, as she has it")
    eq(o.Aaa.l, 40, "the poster's 35 does not lower it")
    Order(KARI, 101, "Aaa", 42)
    eq(o.Aaa.l, 42, "a poster who knows a higher one says it")
    -- a guildie who dies to them saw their level, and so did we at our own death
    GK.ReceiveForTest("Grudgekeeper", msg("D", 1, "Aaa-Realm", "ROGUE", "Orc", 44, "Hillsbrad", 1), "GUILD", EDVARD)
    eq(o.Aaa.l, 44, "a guildie's death to them: the level in it")
    GK.db.share = false                      -- the order's level is ours to know whether we tell the guild or not
    GK.SendDeath({ key = "Aaa-Realm", c = "ROGUE", r = "Orc", l = 45 }, "Hillsbrad", 1)
    eq(o.Aaa.l, 45, "our own death to them: theirs then")
    -- an order posted on one too high to read gets its number from who can read it, and has no "was"
    local skull = Order(KARI, 109, "Skull", -1)
    eq(skull.l, -1)
    GK.ReceiveForTest("Grudgekeeper", msg("S", 1, KARI, 109, "Hillsbrad", 52, 1424, 500, 500), "GUILD", EDVARD)
    eq(skull.l, 52, "a number where there was none")
    eq(skull.was, nil, "...and nothing it was before")
    -- a closed order is left as it stood
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 109, "Hillsbrad", ""), "GUILD", EDVARD)
    eq(GK.OrderLevel("Skull-Realm", nil, 60), false, "no open order on them: nothing to raise")
    eq(skull.l, 52)
    -- the higher of two, either of which may be missing or unreadable
    eq(GK.HigherLevel(33, 36), 36)
    eq(GK.HigherLevel(36, 33), 36)
    eq(GK.HigherLevel(nil, 33), 33)
    eq(GK.HigherLevel(33, nil), 33)
    eq(GK.HigherLevel(-1, 33), 33, "a number over unreadable")
    eq(GK.HigherLevel(33, -1), 33)
    eq(GK.HigherLevel(-1, -1), -1)
    eq(GK.HigherLevel(nil, nil), nil)
end)

test("fulfilled: who got them as a row says it - you as you, first names for a short row", function()
    local GK = bootOrders()
    eq(GK.GotBy({ doneBy = "Kriger Skaalvik-Realm" }), "Kriger Skaalvik")
    eq(GK.GotBy({ doneBy = ME }), "you")
    eq(GK.GotBy({ doneBy = "Kriger Skaalvik-Realm", helpers = { ME, "Umulius Kjakabråten-Realm" } }),
        "Kriger Skaalvik, you and Umulius Kjakabråten")
    eq(GK.GotBy({ doneBy = "Kriger Skaalvik-Realm", helpers = { "Umulius Kjakabråten-Realm" } }, true),
        "Kriger and Umulius", "first names")
end)

-- Ours is told too since 2026-11-16, as ours (mine): the hunter had the letter alone ("dukker det opp en
-- splash eller noe?", the owner).
test("fulfilled: an order got says so once, to whatever tells it - ours as ours, not one said again", function()
    local GK, LIB = bootOrders()
    local told = {}
    LIB.Listen("GK_ORDER_DONE", function(who, helpers, target, pot, mine)
        told[#told + 1] = { who, helpers, target, pot, mine }
    end)
    local o = kariOrders(GK, "Aaa", "Bbb")
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 101, "Hillsbrad Foothills", ""), "GUILD", EDVARD)
    eq(#told, 1)
    eq(told[1][1], EDVARD, "who got them")
    eq(told[1][3], "Aaa", "whom")
    eq(told[1][4], 2000, "the bounty")
    eq(told[1][5], nil, "a guildie's, without us: not ours")
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 101, "Hillsbrad Foothills", ""), "GUILD", EDVARD)
    eq(#told, 1, "said again: nothing")
    -- our own kill: GK.Fulfil closes it and tells it, as ours; the F that comes back to us finds it closed
    GK.Fulfil(o.Bbb, "Arathi Highlands")
    eq(#told, 2, "ours: told")
    eq(told[2][1], ME, "...by us")
    eq(told[2][5], true, "...as ours")
    GK.ReceiveForTest("Grudgekeeper", msg("F", 1, KARI, 102, "Arathi Highlands", ""), "GUILD", ME)
    eq(#told, 2, "ours said again: nothing")
end)

-- ---------------------------------------------------------------------------
-- One character, more than one PC (Guild.lua): Happy Idiot logged in on a second PC, started from 0
-- there, and its first B wrote 0 over his row on every board (2026-11-11)
-- ---------------------------------------------------------------------------
--- A part as a B or an R says it: mark:u:points:kills:deaths:assists:week:wPoints:wKills:wDeaths:wAssists
local function part(id, u, p, k, d, w, wp, wk)
    return table.concat({ id, u and "1" or "", p, k, d, 0, w or "", w and wp or "", w and wk or "",
        w and 0 or "", w and 0 or "" }, ":")
end

local function bootPCs()
    local GK = bootGuild()
    W.LIB.Debounce = function(_, _, fn) fn() end
    _G.UnitClass = _G.UnitClass or function() return "Rogue", "ROGUE" end
    _G.UnitRace = _G.UnitRace or function() return "Human", "Human" end
    _G.UnitLevel = _G.UnitLevel or function() return 60 end
    _G.UnitSex = _G.UnitSex or function() return 2 end
    local function hear(sender, text) GK.ReceiveForTest("Grudgekeeper", text, "GUILD", sender) end
    -- a guildie's own B, with parts (or none, as an older client sends it)
    local function HearB(sender, p, k, d, parts)
        local w = GK.WeekId()
        if parts == nil then
            hear(sender, msg("B", 1, p, k, d, 60, "ROGUE", 0, 0, 0, w, 0, 0, 0, 0, "", "", "Orc", 2, 0, 0))
        else
            hear(sender, msg("B", 1, p, k, d, 60, "ROGUE", 0, 0, 0, w, 0, 0, 0, 0, "", "", "Orc", 2, 0, 0, parts))
        end
    end
    -- a row passed on by `sender`: field 24 is the parts; parts == nil leaves it off, as an older client does
    local function HearR(sender, who, p, k, d, parts)
        local w = GK.WeekId()
        if parts == nil then
            hear(sender, msg("R", 1, who, p, k, d, 60, "ROGUE", 0, 0, 0, w, 0, 0, 0, 0, "", "", "Orc", 2, time(), 0, 0))
        else
            hear(sender, msg("R", 1, who, p, k, d, 60, "ROGUE", 0, 0, 0, w, 0, 0, 0, 0, "", "", "Orc", 2, time(), 0, 0,
                parts))
        end
    end
    return GK, HearB, HearR
end

local function ScoreOf(r) return ("%d/%d/%d"):format(r.p or r.points, r.k or r.kills, r.d or r.deaths) end

test("two PCs of one guildie: the board adds up their parts, whichever spoke last", function()
    local GK, B = bootPCs()
    B(KARI, 26, 21, 4, part("aaaaaa", true, 26, 21, 4))
    B(KARI, 0, 5, 0, part("bbbbbb", true, 0, 5, 0))
    local r = GK.Store().board[KARI]
    eq(ScoreOf(r), "26/26/4", "the second PC's B is added, not written over the first")
    B(KARI, 27, 22, 4, part("aaaaaa", true, 27, 22, 4))
    eq(ScoreOf(r), "27/27/4", "the first PC again, one kill on")
    B(KARI, 20, 15, 4, part("aaaaaa", true, 20, 15, 4))
    eq(ScoreOf(r), "27/27/4", "an older copy of a part takes nothing away")
end)

test("a row from before parts gives way to the parts, and is never added to them", function()
    local GK, B, R = bootPCs()
    local board = GK.Store().board
    -- the row an older client told, then that guildie's first B with parts: the parts take its place
    B(KARI, 0, 5, 0)
    B(KARI, 26, 21, 4, part("aaaaaa", true, 26, 21, 4))
    eq(ScoreOf(board[KARI]), "26/21/4")
    -- a row that says more than the parts do is no other PC's score to add: it may be every part in one
    B(EDVARD, 10, 30, 2)
    B(EDVARD, 26, 21, 4, part("aaaaaa", true, 26, 21, 4))
    eq(ScoreOf(board[EDVARD]), "26/21/4", "the parts, and nothing of the row they came over")
    eq(board[EDVARD].parts["?"], nil)
    -- that PC updated too: both parts, each once
    B(EDVARD, 36, 51, 6, part("aaaaaa", true, 26, 21, 4) .. "," .. part("bbbbbb", true, 10, 30, 2))
    eq(ScoreOf(board[EDVARD]), "36/51/6", "two marks add up")
    -- an older client's B again: the row is what it says, as before parts
    B(GANK, 26, 21, 4, part("aaaaaa", true, 26, 21, 4))
    B(GANK, 10, 31, 2)
    eq(ScoreOf(board[GANK]), "10/31/2")
    eq(board[GANK].parts, nil)
    -- a row passed on without parts, then its owner's B with them: the same
    R(KARI, NICE, 26, 21, 4)
    B(NICE, 0, 0, 0, part("nnnnnn", false, 0, 0, 0))
    eq(ScoreOf(board[NICE]), "0/0/0", "a relayed row is not counted as another PC either")
end)

-- Umulius Kjakabråten, one PC, with his numbers from the owner's saved board on 2026-11-13: his own part
-- 28 points, 16 kills, 6 deaths, his row 62/38/25 at 13:04 and 90/54/31 at 16:51 ("følte kanskje 46 kills
-- var litt mye": 46 was the week's). A B's plain numbers are the sum of everything its sender's record
-- holds, and a Grudgekeeper from before marks keeps them as a row without parts. Updated, it took that sum
-- for "another PC's whole score", kept it as the part "?" beside his own part, and handed it back to him.
test("Umulius: a sum kept by a Grudgekeeper from before marks is not counted on top of its own parts", function()
    local GK, B = bootPCs()
    local board, week = GK.Store().board, GK.WeekId()
    -- what we kept of him while we ran a Grudgekeeper before 1.4.0: no parts, no assists
    board[KARI] = { p = 62, k = 38, d = 25, l = 48, c = "PALADIN", t = time(), wid = week, wp = 49, wk = 30, wd = 5 }
    -- his B as it was then: the sum, the "?" he had been handed (34/22/19), and his own part
    B(KARI, 62, 38, 25, part("?", false, 34, 22, 19, week, 21, 14) .. "," .. part("fwwvn0", true, 28, 16, 6, week, 28, 16))
    eq(ScoreOf(board[KARI]), "28/16/6", "his own part, once (the old rule made this row 90/54/31)")
    eq(board[KARI].wk, 16, "and in the week: 16 kills, where the page said 46")
    eq(board[KARI].parts["?"], nil, "the '?' a client before 1.7.2 names is not read")
end)

test("the part '?' is taken out of what was saved: our own record and every row", function()
    local GK = bootPCs()
    local c, w, week = GK.char, GK.Week(), GK.WeekId()
    -- his record as his own PC held it at 16:51: 90/54/31 with 6 assists, 77/46/8 this week, of which
    -- "?" is 62/38/25 and 49/30/5 - and a marked part of another PC beside it, to stay
    c.pc, c.u = "fwwvn0", true
    c.points, c.kills, c.deaths, c.assists = 90 + 3, 54 + 2, 31 + 1, 6
    w.p, w.k, w.d, w.a = 77, 46, 8, 6
    c.parts = {
        ["?"] = { p = 62, k = 38, d = 25, a = 0, w = week, wp = 49, wk = 30, wd = 5, wa = 0 },
        aaaaaa = { p = 3, k = 2, d = 1, a = 0, w = week - 1, wp = 3, wk = 2, wd = 1, wa = 0 },
    }
    local board = GK.Store().board
    board[KARI] = { p = 90, k = 54, d = 31, a = 6, t = time(), wid = week, wp = 77, wk = 46, wd = 8, wa = 6, parts = {
        ["?"] = { p = 62, k = 38, d = 25, a = 0, w = week, wp = 49, wk = 30, wd = 5, wa = 0 },
        fwwvn0 = { u = true, p = 28, k = 16, d = 6, a = 6, w = week, wp = 28, wk = 16, wd = 3, wa = 6 } } }
    board[EDVARD] = { p = 5, k = 4, d = 3, t = time(), parts = { ["?"] = { p = 5, k = 4, d = 3, a = 0 } } }
    eq(GK.RetireOldRows(), true, "our own record changed")
    eq(ScoreOf(c), "31/18/7", "what this PC made (28/16/6) and the other PC's marked part (3/2/1)")
    eq(c.assists, 6)
    eq(("%d/%d/%d/%d"):format(w.p, w.k, w.d, w.a), "28/16/3/6", "this week: this PC's own, the other part being last week's")
    eq(c.parts["?"], nil)
    assert(c.parts.aaaaaa, "a marked part stays")
    eq(ScoreOf(board[KARI]), "28/16/6", "a guildie's row is the sum of its marked parts again")
    eq(board[KARI].wk, 16)
    eq(board[KARI].parts["?"], nil)
    eq(ScoreOf(board[EDVARD]), "5/4/3", "a row that had nothing else keeps its numbers until its owner's next B")
    eq(board[EDVARD].parts, nil)
    eq(GK.RetireOldRows(), false, "and once is enough")
    eq(ScoreOf(c), "31/18/7")
end)

test("Happy Idiot updates and logs in on the old PC first: nothing is lost", function()
    local GK, _, R = bootPCs()
    local c = GK.char
    c.points, c.kills, c.deaths = 26, 21, 4
    c.pc = nil
    GK.ClaimPC(c)                   -- the old PC's first load with marks: its score is from before them
    eq(c.u, true)
    R(KARI, ME, 0, 5, 0)            -- an older client passes our row back, no parts: nothing taken from it
    eq(ScoreOf(c), "26/21/4")
    -- the guild's old row of us (the new PC's 0/5/0), and a part under our own mark that says far more
    R(KARI, ME, 999, 999, 999, part("?", false, 0, 5, 0) .. "," .. part(c.pc, true, 999, 999, 999))
    eq(ScoreOf(c), "26/21/4", "our own part is ours to say, and the old row is held in our score from before marks")
    eq(c.parts["?"], nil)
    -- the new PC is updated too: its part reaches us, and is added
    R(KARI, ME, 26, 26, 4, part("bbbbbb", true, 0, 5, 0))
    eq(ScoreOf(c), "26/21/4", "one guildie's word alone: not yet (the validation audit's H1)")
    R(EDVARD, ME, 26, 26, 4, part("bbbbbb", true, 0, 5, 0))
    eq(ScoreOf(c), "26/26/4", "a second guildie says it too: added")
    R(GANK, ME, 26, 26, 4, part("bbbbbb", true, 0, 5, 0))
    eq(ScoreOf(c), "26/26/4", "the same part again adds nothing")
    -- and our B says both parts, ours first by its mark's share
    W.takeSent()
    GK.SendBoard(true)
    local sent = W.takeSent()
    local text = sent[1] and sent[1].text or ""
    local f = {}
    for x in (text .. ";"):gmatch("([^;]*);") do f[#f + 1] = x end
    eq(f[1], "B")
    eq(f[3], "26", "the score is the sum")
    local parts = f[22] or ""
    assert(parts:find(c.pc .. ":1:26:21:4:", 1, true), "our own part is what we made: " .. parts)
    assert(parts:find("bbbbbb:1:0:5:0:", 1, true), "the other PC's part goes with it: " .. parts)
end)

test("a brand-new PC takes the guild's parts of it, and its own kills go on top", function()
    local GK, _, R = bootPCs()
    local c = GK.char
    eq(c.u, nil, "a record that starts here held nothing from before marks")
    -- the guild's row of us as a client before 1.7.2 hands it back, a "?" in it: nothing is taken from that
    R(KARI, ME, 26, 21, 4, part("?", false, 26, 21, 4))
    eq(ScoreOf(c), "0/0/0", "a '?' is no part of ours")
    eq(c.parts["?"], nil)
    c.points, c.kills = c.points + 2, c.kills + 1               -- a kill on this PC
    -- the old PC updated and killed once more: its marked part is what comes to us
    R(KARI, ME, 30, 23, 4, part("?", false, 26, 21, 4) .. "," .. part("aaaaaa", true, 28, 22, 4))
    R(EDVARD, ME, 30, 23, 4, part("aaaaaa", true, 28, 22, 4))
    eq(ScoreOf(c), "30/23/4", "this PC's kill, plus the old PC's whole part")
    eq(c.parts["?"], nil)
end)

test("synced, one more kill on one PC, then the other logs in: the kill counts once", function()
    local GK, B, R = bootPCs()
    local c, week = GK.char, GK.WeekId()
    c.pc, c.u, c.parts = "bbbbbb", true, {}
    c.points, c.kills, c.deaths = 0, 5, 0
    -- synced: the old PC's part has reached this one
    R(KARI, ME, 26, 26, 4, part("aaaaaa", true, 26, 21, 4, week, 0, 0) .. "," .. part("bbbbbb", true, 0, 5, 0))
    R(EDVARD, ME, 26, 26, 4, part("aaaaaa", true, 26, 21, 4, week, 0, 0) .. "," .. part("bbbbbb", true, 0, 5, 0))
    eq(ScoreOf(c), "26/26/4")
    local wk = GK.Week().k
    -- one more kill on the old PC; this one logs in and a guildie hands the row back
    R(KARI, ME, 28, 27, 4, part("aaaaaa", true, 28, 22, 4, week, 2, 1) .. "," .. part("bbbbbb", true, 0, 5, 0))
    eq(ScoreOf(c), "26/26/4", "one guildie has the kill, the other the row from before it: not yet")
    R(EDVARD, ME, 28, 27, 4, part("aaaaaa", true, 28, 22, 4, week, 2, 1))
    eq(ScoreOf(c), "28/27/4", "the one kill, not the old PC's whole score again")
    eq(GK.Week().k, wk + 1, "and once in this week")
    -- every guildie online answers, and a late one still has the row from before the kill
    R(GANK, ME, 26, 26, 4, part("aaaaaa", true, 26, 21, 4, week, 0, 0))
    eq(ScoreOf(c), "28/27/4", "the same part again, or an older copy of it, changes nothing")
    eq(GK.Week().k, wk + 1)
    -- a kill on this PC: our part grows by that kill alone
    c.points, c.kills = c.points + 2, c.kills + 1
    W.takeSent()
    GK.SendBoard(true)
    local sent = W.takeSent()
    local text = sent[1] and sent[1].text or ""
    local f = {}
    for x in (text .. ";"):gmatch("([^;]*);") do f[#f + 1] = x end
    local parts = f[22] or ""
    assert(parts:find("bbbbbb:1:2:6:0:", 1, true), "our part is our 5 kills and this one: " .. text)
    assert(parts:find("aaaaaa:1:28:22:4:", 1, true), "the old PC's part as it was handed to us: " .. text)
    -- a guildie's board hears that B, then the old PC's from before it heard of this kill
    B(GANK, 30, 28, 4, parts)
    B(GANK, 28, 27, 4, part("aaaaaa", true, 28, 22, 4) .. "," .. part("bbbbbb", true, 0, 5, 0))
    eq(ScoreOf(GK.Store().board[GANK]), "30/28/4", "each kill once on the board too, whichever PC spoke last")
end)

test("another PC's week counts in this week only", function()
    local GK, _, R = bootPCs()
    local week = GK.WeekId()
    local both = part("aaaaaa", true, 10, 5, 1, week, 4, 2) .. "," .. part("bbbbbb", true, 6, 3, 0, week - 1, 6, 3)
    R(KARI, ME, 16, 8, 1, both)
    R(EDVARD, ME, 16, 8, 1, both)
    eq(GK.char.points, 16)
    eq(GK.Week().p, 4, "last week's part is in the score, not in this week's")
    eq(GK.Week().k, 2)
end)

test("a broken part is not read, a mark must be one, and six parts at most", function()
    local GK, _, R = bootPCs()
    local list = { "zz:1:5:5:5:0:::::", "aaaaaa:1:-5:1:1:0:::::", "AAAAAA:1:5:5:5:0:::::", "aaaaaa:1:5:5:5" }
    for i = 1, 8 do list[#list + 1] = part("c0000" .. i, true, 1, 1, 0) end
    R(KARI, ME, 0, 0, 0, table.concat(list, ","))
    R(EDVARD, ME, 0, 0, 0, table.concat(list, ","))
    eq(GK.char.kills, 6, "six good parts, the rest left out")
end)

-- One guildie's R of our own row could add 10 000 000 points to our record under a mark made up, and our next B told
-- the guild (the validation audit's H1, 2026-11-28). A part joins as far as two guildies say it, and a part with
-- more points than its kills and assists could make is not read at all.
test("one guildie cannot add to our own record, and a part claiming more than its kills could make is not read", function()
    local GK, B, R = bootPCs()
    local c = GK.char
    c.points, c.kills, c.deaths = 26, 21, 4
    R(KARI, ME, 0, 0, 0, part("zzzzzz", true, 9000000, 1000000, 1000000))
    eq(ScoreOf(c), "26/21/4", "a made-up part from one guildie: nothing")
    R(KARI, ME, 0, 0, 0, part("yyyyyy", true, 10000000, 1, 0))
    R(EDVARD, ME, 0, 0, 0, part("yyyyyy", true, 10000000, 1, 0))
    eq(ScoreOf(c), "26/21/4", "points no kill could make, from two: not read")
    R(KARI, ME, 0, 0, 0, part("xxxxxx", true, 900, 100, 50))
    R(EDVARD, ME, 0, 0, 0, part("xxxxxx", true, 18, 9, 2))
    eq(ScoreOf(c), "44/30/6", "a liar and an honest guildie: what both say, the honest one's")
    B(GANK, 50, 1, 0, part("wwwwww", true, 50, 1, 0))
    eq(GK.Store().board[GANK].parts, nil, "a guildie's own B with a part no kill could make: the part is not read")
end)

test("the answer gives whoever asked their own row back, once", function()
    local GK, B, R = bootPCs()
    B(KARI, 26, 21, 4, part("aaaaaa", true, 26, 21, 4))
    W.takeSent()
    GK.ReceiveForTest("Grudgekeeper", msg("Q", 1), "GUILD", KARI)
    W.advance(10)
    local mine, all = nil, {}
    for _, m in ipairs(W.takeSent()) do
        all[#all + 1] = m.text
        if m.text:sub(1, #("R;1;" .. KARI)) == "R;1;" .. KARI then mine = mine or m.text end
    end
    assert(mine, "Kari's own row went back to her; sent: " .. table.concat(all, " | "))
    assert(mine:sub(-#";aaaaaa:1:26:21:4:0:::::") == ";aaaaaa:1:26:21:4:0:::::", "with its parts last: " .. mine)
    -- she asks again, and another guildie passes her row on before we would: we don't say it twice
    GK.ReceiveForTest("Grudgekeeper", msg("Q", 1), "GUILD", KARI)
    R(EDVARD, KARI, 26, 21, 4, part("aaaaaa", true, 26, 21, 4))
    W.advance(40)
    for _, m in ipairs(W.takeSent()) do
        assert(m.text:sub(1, #("R;1;" .. KARI)) ~= "R;1;" .. KARI, "said again: " .. m.text)
    end
end)

-- ---------------------------------------------------------------------------
-- Avenging only in a later fight (Guild.lua GK.Avenged, Kills.lua): "trenger en combat reset i mellom"
-- (the owner, 2026-11-12) - one of the group dying first was a point more for everyone on their killer
-- ---------------------------------------------------------------------------
test("avenge: a guildie who fell before this fight began, not one who fell in it", function()
    local GK = bootGuild()
    function GK.KeepLooks() end                    -- Sightings.lua's: the face a death brings
    GK.ReceiveForTest("Grudgekeeper", msg("D", 1, GANK, "ROGUE", "Orc", 60, "Hillsbrad", 1, "Orc", 2), "GUILD", KARI)
    local fell = time()
    W.advance(30)
    eq(GK.Avenged(GANK, time(), fell - 20), nil, "the fight was on when she fell: the same fight")
    eq(GK.Avenged(GANK, time(), fell), nil, "a fight begun the second she fell: the same fight")
    eq(GK.Avenged(GANK, time(), fell + 10), KARI, "a fight begun after she fell")
    eq(GK.Avenged(GANK, time()), KARI, "asked without a fight, as before")
    W.advance(GK.AVENGE_FOR)
    eq(GK.Avenged(GANK, time(), time() - 1), nil, "fifteen minutes on, not at all")
end)

test("avenge: a kill asks about the fight it is in, an assist about the fight it came from", function()
    local GK, LIB = bootKills()
    local asked = {}
    function GK.Avenged(_, _, before) asked[#asked + 1] = before end
    W.advance(100)
    LIB.fire("PLAYER_REGEN_DISABLED")
    local first = time()
    W.advance(5)
    GK.OnPartyKill(KARI_GUID, FOE_GUID)            -- Kari's blow: our assist, once the meter says
    W.fight.secret = true
    endFight(LIB, { { "Me", 65 } })                -- and it can't be read yet
    W.advance(20)
    eq(#asked, 0, "nothing settled")
    W.fight.combat = true
    LIB.fire("PLAYER_REGEN_DISABLED")              -- the next fight
    local second = time()
    W.advance(5)
    GK.OnPartyKill("Player-1-0000ME", FOE_GUID)    -- our own blow in it
    eq(asked[1], second, "our kill: the fight it is in")
    W.fight.secret = false
    endFight(LIB, { { "Me", 65 } })
    eq(GK.char.assists, 1)
    eq(asked[2], first, "the assist: the fight Kari's blow was in, not the one it was read after")
end)

-- ---------------------------------------------------------------------------
-- What's new (Letters.lua GK.DeliverNews): a small letter once per account after an update, never on a
-- first install (the owner, 2026-11-12)
-- ---------------------------------------------------------------------------
test("what's new: login says whether the account is new", function()
    boot({ me = ME })
    eq(W.started.StartLetters[1], true, "no saved table: a first install")
    boot({ me = ME, db = { share = true } })
    eq(W.started.StartLetters[1], false, "a saved table from before")
end)

test("what's new: every letter missed, oldest first, once; none on a first install or with letters off", function()
    local GK = bootSheets({ me = ME })
    function GK.NoticeUpdate() end
    GK.db.newsSeen = nil                           -- on 1.3.0, which had no letters: both
    GK.DeliverNews(false)
    eq(#GK.char.letters, 0, "a moment after login, not under the loading screen")
    W.advance(6)
    eq(#GK.char.letters, 13)
    eq(GK.char.letters[1].news, "1.4.0", "the oldest first")
    eq(GK.char.letters[2].news, "1.5.0")
    eq(GK.char.letters[3].news, "1.6.0")
    eq(GK.char.letters[4].news, "1.7.0")
    eq(GK.char.letters[5].news, "1.9.0", "1.8.0 had none")
    eq(GK.char.letters[6].news, "1.12.0", "1.10.0 and 1.11.0 had none")
    eq(GK.char.letters[7].news, "1.13.0")
    eq(GK.char.letters[8].news, "1.14.0")
    eq(GK.char.letters[9].news, "1.15.0")
    eq(GK.char.letters[10].news, "1.16.0")
    eq(GK.char.letters[11].news, "1.17.0")
    eq(GK.char.letters[12].news, "1.18.0")
    eq(GK.char.letters[13].news, "1.18.1")
    eq(GK.db.newsSeen, "1.18.1")
    GK.DeliverNews(false)                          -- the next login
    W.advance(6)
    eq(#GK.char.letters, 13, "once")

    local GK1 = bootSheets({ me = ME })
    function GK1.NoticeUpdate() end
    GK1.db.newsSeen = "1.4.0"                      -- on 1.4.0: its letter came then
    GK1.DeliverNews(false)
    W.advance(6)
    eq(#GK1.char.letters, 12)
    eq(GK1.char.letters[1].news, "1.5.0", "only the ones after it")
    eq(GK1.char.letters[2].news, "1.6.0")
    eq(GK1.char.letters[3].news, "1.7.0")
    eq(GK1.char.letters[4].news, "1.9.0")
    eq(GK1.char.letters[5].news, "1.12.0")
    eq(GK1.char.letters[6].news, "1.13.0")
    eq(GK1.char.letters[7].news, "1.14.0")
    eq(GK1.char.letters[8].news, "1.15.0")
    eq(GK1.char.letters[9].news, "1.16.0")
    eq(GK1.char.letters[10].news, "1.17.0")
    eq(GK1.char.letters[11].news, "1.18.0")
    eq(GK1.char.letters[12].news, "1.18.1")

    local GK2 = bootSheets({ me = ME })
    function GK2.NoticeUpdate() end
    GK2.DeliverNews(true)
    W.advance(6)
    eq(#GK2.char.letters, 0, "a first install: nothing is new")
    eq(GK2.db.newsSeen, "1.18.1", "and not later either")

    local GK3 = bootSheets({ me = ME })
    function GK3.NoticeUpdate() end
    GK3.db.anyLetters = false
    GK3.DeliverNews(false)
    W.advance(6)
    eq(#GK3.char.letters, 0, "letters off: none")
    eq(GK3.db.newsSeen, "1.18.1")

    local GK4 = bootSheets({ me = ME })
    function GK4.NoticeUpdate() end
    GK4.db.newsSeen = "9.0.0"                      -- a newer Grudgekeeper's, back on this one
    GK4.DeliverNews(false)
    W.advance(6)
    eq(#GK4.char.letters, 0, "a letter from a newer version: none of these")
    eq(GK4.db.newsSeen, "9.0.0", "and its id kept")
end)

-- "nei, dette synes jeg ikke er et bra brev" (the owner, 2026-11-12, of three paragraphs of rules with
-- their numbers, in a block): him talking, two short paragraphs with air between, no numbers.
test("what's new: short notes from him about no one, each with a button to where it is", function()
    local GK = bootSheets({ me = ME })
    local want = { ["1.4.0"] = { "A word from the keeper", "assists", "Leaderboard" },
        ["1.5.0"] = { "Eyes on them", "Put an enemy in your Death Note", "Death Note" },
        ["1.6.0"] = { "Blood in a row", "String your kills together", "Settings" },
        ["1.7.0"] = { "Who's slacking?", "puts my ledger beside guild chat", "Settings" },
        ["1.9.0"] = { "Louder now", "a fanfare of its own", "Leaderboard" } }
    for id, w in pairs(want) do
        local d = GK.LetterContent({ id = 1, kind = "news", news = id })
        eq(d.note, true, id)
        eq(d.title, w[1], id)
        eq(d.c, nil, id .. ": no class badge, it is about no one")
        eq(#d.lines, 3, id .. ": two paragraphs and the line between, no closing line")
        eq(d.lines[2], "", id .. ": air between them")
        assert(d.lines[1]:find(w[2], 1, true), d.lines[1])
        assert(not table.concat(d.lines, " "):find("%d"), id .. ": no numbers, those are on the Points heading")
        eq(d.buttons[1][1], w[3], id)
    end
    -- From 1.12.0 the letter opens the patch notes and has no words of its own: one thing says what is new ("men
    -- hvorfor har vi patch notes og news ? skal det ikke være samme?", then "Fjern brevteksten", the owner,
    -- 2026-12-18). Drawn all the same, it says only that, and opens them.
    for _, id in ipairs({ "1.12.0", "1.13.0", "1.14.0", "1.15.0", "1.16.0", "1.17.0", "1.18.0", "1.18.1" }) do
        local d = GK.LetterContent({ id = 1, kind = "news", news = id })
        eq(d.title .. ": " .. table.concat(d.lines, " / "), "Patch notes: Grudgekeeper has been updated.",
            id .. ": no words of its own")
        eq(d.buttons[1][1], "Patch notes", id .. ": the way to them")
    end
    eq(GK.LetterContent({ id = 1, kind = "news", sample = true }).lines[1], "Grudgekeeper has been updated.",
        "a sample: the same")
end)

test("the settings page and the help say the release, not how many changes there have been", function()
    local GK = boot({ me = ME })
    GK.Changed()
    GK.Changed()
    W.printed = {}
    SlashCmdList.GRUDGEKEEPER("help")
    assert((W.printed[1] or ""):find("v0.0.0-test:", 1, true), tostring(W.printed[1]))
end)

-- "lydene er kun for spree og slikt, ikke for normalt" (the owner, 2026-11-12)
test("the voice lines are for spree announcements only, not for a target near or a Shame player", function()
    local GK = boot({ me = ME })
    local function Voices(list)
        local n = 0
        for _, c in ipairs(list) do
            if c[1]:find("^file:voice_") then n = n + 1 end
        end
        return n
    end
    eq(Voices(GK.SoundChoices()), 0, "a target near and a Shame player: no voice lines to pick")
    eq(Voices(GK.SoundChoices(true)), 0, "nor a splash's: hearing them ahead spoils them (2026-11-22)")
    GK.db.nearSound, GK.db.shameSound = "file:voice_reaper", "file:voice_bloodied"
    GK.ForgetGoneSounds(GK.db)
    eq(GK.db.nearSound, "call:horn_rush", "a voice picked for a target near goes back to War horn rush")
    eq(GK.db.shameSound, "game:566564", "and for a Shame player, to the Alliance bell")
end)

test("sounds: what was picked for a splash or toast goes, and None is that moment's box off", function()
    local GK = boot({ me = ME })
    GK.db.spreeSounds = { order = "game:930379", revenge = "kit:RAID_WARNING", rank = "off", ended = "off",
        reaper = "file:voice_reaper" }
    GK.ForgetGoneSounds(GK.db)
    eq(GK.db.spreeSounds, nil, "no picks are kept")
    eq(GK.db.rankSound, false, "None for a new title: its box off")
    eq(GK.db.orderSound, true, "a roar picked: the order's own again")
    eq(GK.db.revengeSound, true, "and Revenge's")
    eq(GK.db.endedSound, true, "None was where a spree ended started: its pulse and shatter go on")
    eq(GK.db.spreeSound, true, "one step's pick does not switch the sprees off")
    GK.db.spreeSounds = { bloodied = "off", merciless = "off", butcher = "off", reaper = "off", grudgebound = "off" }
    GK.ForgetGoneSounds(GK.db)
    eq(GK.db.spreeSound, false, "every step on None: the sprees' one switch, off")
    GK.db.rankSound = true
    GK.ForgetGoneSounds(GK.db)
    eq(GK.db.rankSound, true, "switched on again, it stays on at the next login")
end)

-- ---------------------------------------------------------------------------
-- Sprees: kills worth points in a row (Core.lua, Kills.lua, Guild.lua)
-- ---------------------------------------------------------------------------
test("spree tiers: Bloodied 3, Merciless 5, Butcher 7, Reaper 10, Grudgebound 15 and every 5 after", function()
    local GK = boot()
    local want = { [3] = "Bloodied", [5] = "Merciless", [7] = "Butcher", [10] = "Reaper", [15] = "Grudgebound",
        [20] = "Grudgebound" }
    for n = 25, 100, 5 do want[n] = "Grudgebound" end
    for n = 0, 101 do eq(GK.SpreeTier(n), want[n], "milestone " .. n) end
    eq(select(2, GK.SpreeTier(10)), "reaper", "the key for the art file names")
    eq(GK.SPREE_TIERS[1].key, "bloodied")
    eq(GK.SPREE_TIERS[5].key, "grudgebound")
    eq(GK.SpreeTier(nil), nil)
end)

test("spree tier of a spree: the tier it is in now, nothing below 3", function()
    local GK = boot()
    eq(GK.SpreeTierOf(2), nil)
    eq(GK.SpreeTierOf(3), "Bloodied")
    eq(GK.SpreeTierOf(4), "Bloodied")
    eq(GK.SpreeTierOf(6), "Merciless")
    eq(GK.SpreeTierOf(9), "Butcher")
    eq(GK.SpreeTierOf(14), "Reaper")
    eq(GK.SpreeTierOf(16), "Grudgebound")
    eq(GK.SpreeTierOf(99), "Grudgebound")
    eq(select(2, GK.SpreeTierOf(6)), "merciless")
end)

--- Kills.lua with the guild's side stubbed, and what the addon fires collected in `heard`.
local function bootSpree()
    local GK, LIB = bootKills()
    local heard = {}
    for _, name in ipairs({ "GK_SPREE", "GK_SPREE_ENDED", "GK_TORMENTOR" }) do
        LIB.Listen(name, function(...) heard[#heard + 1] = { name, ... } end)
    end
    GK.sentSprees = {}
    function GK.SendKill(v, zone, points, avenged, times, spree) table.insert(GK.sentSprees, spree) end
    function GK.SendDeath() end
    function GK.AutoOrder() return nil end
    function GK.SlainLetter() end
    -- what goes in the guild's news of it (Guild.lua's GK.SpreeNews): "S 3 Bloodied" for a milestone, "E 4"
    -- for a spree an enemy ended, "M 3" for a tormentor put down
    GK.news = {}
    function GK.SpreeNews(kind, who, v, zone, n, tier)
        assert(who == ME and v and v.key, "a spree's news is ours here, and about an enemy")
        table.insert(GK.news, kind .. " " .. n .. (tier and (" " .. tier) or ""))
    end
    return GK, LIB, heard
end

--- A kill of ours on enemy number i: red (level 65 to our 60) by default, grey at level 20.
local function killOf(GK, i, level)
    GK.RecordKill({ key = "Foe" .. i .. "-Realm", guid = "Player-1-" .. i, c = "ROGUE", r = "Orc", l = level or 65,
        rf = "Orc", sx = 2 })
end

-- "men kill streaks teller grå kills også? burde den det?" (the owner, 2026-11-22): the streak and the spree
-- are one count, of kills that are neither grey nor farmed, whatever those give in points.
test("spree: +1 for a kill in the streak; a grey kill adds to neither, and breaks neither", function()
    local GK = bootSpree()
    eq(GK.char.spree, 0)
    killOf(GK, 1)
    killOf(GK, 2, 20)
    killOf(GK, 3)
    eq(GK.char.streak, 2, "the streak: the two that count, the grey one between breaking nothing")
    eq(GK.char.spree, 2, "the spree, the same")
end)

test("spree: a kill farmed today is worth nothing and doesn't count", function()
    local GK = bootSpree()
    for _ = 1, GK.REPEATS do GK.RecordKill({ key = GANK, guid = FOE_GUID, c = "ROGUE", r = "Orc", l = 65, rf = "Orc", sx = 2 }) end
    local before = GK.char.spree
    GK.RecordKill({ key = GANK, guid = FOE_GUID, c = "ROGUE", r = "Orc", l = 65, rf = "Orc", sx = 2 })
    eq(GK.char.spree, before, "the farmed kill")
    eq(GK.char.streak, GK.REPEATS, "nor the streak")
end)

-- Bonus points took a grey or farmed kill into the spree until 2026-11-22: what counted was "worth points".
test("spree: a grey kill with a bonus gives its points and stays out of the streak", function()
    local bonus = {
        revenge = function(GK) GK.Foe("Foe1-Realm", { n = "Foe1" }).lastDeath = time() end,
        avenged = function(GK) GK.Avenged = function() return "Kari" end end,
        order = function(GK)
            GK.OrdersOn = function() return { { key = "Kari#1" } } end
            GK.Fulfil = function() end
        end,
    }
    for what, set in pairs(bonus) do
        local GK = bootSpree()
        set(GK)
        killOf(GK, 1, 20)
        eq(GK.char.spree, 0, what .. ": the spree")
        eq(GK.char.streak, 0, what .. ": the streak")
        eq((GK.char.bestStreak or 0), 0, what .. ": the best streak")
        eq(GK.char.points > 0, true, what .. ": bonus points are still points")
    end
end)

test("spree: a farmed kill with an order gives its points and stays out of the streak", function()
    local GK = bootSpree()
    for _ = 1, GK.REPEATS do killOf(GK, 1) end
    GK.OrdersOn = function() return { { key = "Kari#1" } } end
    GK.Fulfil = function() end
    local points = GK.char.points
    killOf(GK, 1)
    eq(GK.char.spree, GK.REPEATS, "the spree")
    eq(GK.char.streak, GK.REPEATS, "the streak")
    eq(GK.char.points > points, true, "and its points")
end)

test("spree: a grey bonus kill tells no milestone again", function()
    local GK, _, heard = bootSpree()
    for i = 1, 3 do killOf(GK, i) end
    eq(#heard, 1, "the milestone at three")
    GK.Avenged = function() return "Kari" end
    killOf(GK, 9, 20)
    eq(#heard, 1, "the grey one at three still")
    eq(table.concat(GK.news, "|"), "S 3 Bloodied", "and one piece of news")
end)

test("spree: a grey bonus kill never makes a milestone", function()
    local GK, _, heard = bootSpree()
    for i = 1, 2 do killOf(GK, i) end
    GK.Avenged = function() return "Kari" end
    killOf(GK, 9, 20)
    eq(#heard, 0, "two and a grey one is two")
    eq(#GK.news, 0, "and no news")
end)

test("spree: which kills count", function()
    local GK = bootSpree()
    eq(GK.CountsInStreak(60, 65, 0), true, "red")
    eq(GK.CountsInStreak(60, 20, 0), false, "grey")
    eq(GK.CountsInStreak(60, 65, GK.REPEATS - 1), true, "the last before farming")
    eq(GK.CountsInStreak(60, 65, GK.REPEATS), false, "farmed")
end)

test("spree: an assist never changes it", function()
    local GK = bootSpree()
    killOf(GK, 1)
    GK.RecordAssist({ key = GANK, guid = FOE_GUID, c = "ROGUE", r = "Orc", l = 65, with = "Kari" })
    eq(GK.char.spree, 1)
    eq(GK.char.assists, 1)
end)

test("spree: the kill sends the spree it made, and the next one counts on", function()
    local GK = bootSpree()
    killOf(GK, 1)
    killOf(GK, 2, 20)
    killOf(GK, 3)
    eq(GK.sentSprees[1], 1)
    eq(GK.sentSprees[2], 1, "a kill worth nothing sends the spree as it stands")
    eq(GK.sentSprees[3], 2)
end)

test("spree: a milestone of ours fires GK_SPREE once, at 3, 5, 7, 10, 15, then 20 and 25 as Grudgebound", function()
    local GK, _, heard = bootSpree()
    for i = 1, 25 do killOf(GK, i) end
    local got = {}
    for _, e in ipairs(heard) do
        eq(e[1], "GK_SPREE")
        eq(e[2], ME, "who")
        eq(e[5], true, "mine")
        got[#got + 1] = e[3] .. ":" .. e[4]
    end
    eq(table.concat(got, " "), "3:Bloodied 5:Merciless 7:Butcher 10:Reaper 15:Grudgebound 20:Grudgebound 25:Grudgebound")
    -- and each is a line in the guild's news ("kill streaks bør ligge i news kanskje eller?", the owner, 2026-11-14)
    eq(table.concat(GK.news, ", "),
        "S 3 Bloodied, S 5 Merciless, S 7 Butcher, S 10 Reaper, S 15 Grudgebound, S 20 Grudgebound, S 25 Grudgebound")
end)

test("spree: a grey kill on a milestone number fires nothing", function()
    local GK, _, heard = bootSpree()
    killOf(GK, 1)
    killOf(GK, 2)
    killOf(GK, 3, 20)
    eq(#heard, 0)
    killOf(GK, 4)
    eq(heard[1][3], 3)
end)

test("spree: our death to an enemy ends it, and says what it was", function()
    local GK, _, heard = bootSpree()
    for i = 1, 4 do killOf(GK, i) end
    heard[1], heard[2] = nil, nil
    eq(#heard, 0)
    local had = GK.RecordDeath({ key = GANK, guid = FOE_GUID, c = "ROGUE", r = "Orc", l = 65 })
    eq(had, 4, "the spree it had, for the caller")
    eq(GK.char.spree, 0)
    eq(GK.char.streak, 0)
    eq(#heard, 1)
    eq(heard[1][1], "GK_SPREE_ENDED")
    eq(heard[1][2], ME)
    eq(heard[1][3], 4)
    eq(heard[1][4], GK.Show(GANK), "who ended it")
    eq(heard[1][5], true)
    eq(GK.news[#GK.news], "E 4", "and it is in the guild's news: a spree of four, ended")
end)

test("spree: dying with less than 3 ends nothing to announce, but still resets it", function()
    local GK, _, heard = bootSpree()
    killOf(GK, 1)
    killOf(GK, 2)
    eq(GK.RecordDeath({ key = GANK, guid = FOE_GUID, c = "ROGUE", r = "Orc", l = 65 }), 2)
    eq(GK.char.spree, 0)
    eq(#heard, 0)
    eq(#GK.news, 0, "and nothing for the news")
end)

test("tormentor: three of the guild dead, then our kill ends them and the count goes to 0", function()
    local GK, _, heard = bootSpree()
    local G = GK.Store()
    for _ = 1, 3 do GK.RecordDeath({ key = GANK, guid = FOE_GUID, c = "ROGUE", r = "Orc", l = 65 }) end
    eq(G.tormentors[GANK], 3)
    eq(#heard, 0)
    GK.RecordKill({ key = GANK, guid = FOE_GUID, c = "ROGUE", r = "Orc", l = 65, rf = "Orc", sx = 2 })
    eq(G.tormentors[GANK] or 0, 0)
    eq(#heard, 1)
    eq(heard[1][1], "GK_TORMENTOR")
    eq(heard[1][2], ME)
    eq(heard[1][3], GK.Show(GANK))
    eq(heard[1][4], 3)
    eq(heard[1][5], true)
    eq(GK.news[#GK.news], "M 3", "and it is in the guild's news: a tormentor of three put down")
end)

test("tormentor: fewer than 3 is no tormentor, and a kill still clears the count", function()
    local GK, _, heard = bootSpree()
    GK.RecordDeath({ key = GANK, guid = FOE_GUID, c = "ROGUE", r = "Orc", l = 65 })
    GK.RecordKill({ key = GANK, guid = FOE_GUID, c = "ROGUE", r = "Orc", l = 65, rf = "Orc", sx = 2 })
    eq(GK.Store().tormentors[GANK] or 0, 0)
    eq(#heard, 0)
    eq(#GK.news, 0, "and nothing for the news")
end)

test("tormentor: a grey kill on one still ends them", function()
    local GK, _, heard = bootSpree()
    for _ = 1, 3 do GK.RecordDeath({ key = GANK, guid = FOE_GUID, c = "ROGUE", r = "Orc", l = 65 }) end
    GK.RecordKill({ key = GANK, guid = FOE_GUID, c = "ROGUE", r = "Orc", l = 20, rf = "Orc", sx = 2 })
    eq(#heard, 1)
    eq(heard[1][4], 3)
end)

test("tormentor: kept per guild, at most 200, the smallest count dropped first", function()
    local GK = boot()
    for i = 1, 200 do
        GK.TormentorGrew("Foe" .. i .. "-Realm")
        GK.TormentorGrew("Foe" .. i .. "-Realm")
    end
    GK.TormentorGrew("Low-Realm")      -- 1: the smallest, but the table is full, so it is let in and one goes
    eq(count(GK.Store().tormentors), 200)
    GK.TormentorGrew("Next-Realm")
    eq(count(GK.Store().tormentors), 200)
    eq(GK.Store().tormentors["Low-Realm"], nil, "the smallest went")
    eq(GK.Store().tormentors["Next-Realm"], 1)
end)

test("the score against the guild on watch outlasts a crowd of others: its players are the last to go", function()
    local GK = bootGuild()
    GK.Store().watch = { name = "Bloodfang", by = KARI, ts = B }
    GK.NoteEnemyGuild(GANK, "Bloodfang")
    GK.NoteSlain(KARI, GANK, "ROGUE", "Orc", 60, 3)
    GK.NoteWanted(KARI, GANK, "ROGUE", "Orc", 60, 2)
    W.advance(10)
    for i = 1, 450 do
        local key = "Stranger" .. i
        GK.NoteEnemyGuild(key, "Others")
        GK.NoteSlain(KARI, key, "MAGE", "Troll", 30, 1)
        GK.NoteWanted(KARI, key, "MAGE", "Troll", 30, 1)
    end
    local us, them = GK.GuildScore("Bloodfang")
    eq(us .. " - " .. them, "3 - 2", "still the score")
    local s = GK.Store()
    eq(count(s.enemyGuilds) .. "/" .. count(s.slain) .. "/" .. count(s.wanted), "400/200/200", "and the caps hold")
end)

test("a death said again at login counts at its own time, and a versus count is no death", function()
    local GK = bootGuild()
    W.advance(6 * 3600)
    local now = B + math.floor(W.clock)
    local function G(who, foe, at, times)
        GK.ReceiveForTest("Grudgekeeper", msg("G", 1, "D", foe, "ROGUE", "Orc", 60, "Hillsbrad", at, "", times, ""),
            "GUILD", who)
    end
    G(KARI, GANK, now - 5 * 3600, 1)
    G(EDVARD, GANK, now - 5 * 3600 + 60, 1)
    GK.NoteWanted(ME, GANK, "ROGUE", "Orc", 60, 1)            -- ours, as it happens
    eq(GK.AutoReason(GANK, ME, now), nil, "two from five hours ago and ours: not three in two hours")
    eq(GK.Store().wanted[GANK].last, now, "Killed us: ours is the last")
    GK.ReceiveForTest("Grudgekeeper", msg("V", 1, "Other Foe", "MAGE", "Orc", 38, "Bloodfang", 0, 3), "GUILD", KARI)
    local w = GK.Store().wanted["Other Foe"]
    eq(w and w.victims[KARI], 3, "the versus count is kept")
    eq(w.recent, nil, "but it is no death in the last two hours")
    G(EDVARD, "Third Foe", now - 600, 1)
    G(KARI, "Third Foe", now - 1200, 1)
    GK.NoteWanted(ME, "Third Foe", "ROGUE", "Orc", 60, 1)
    local why, kind = GK.AutoReason("Third Foe", ME, now)
    eq(kind, "r", "caught up from the last half hour, they are as real as heard live")
    eq(why, "Killed Kari, Edvard and Meyer in two hours.", "in the order they died")
end)

test("K on the wire: field 13 is the spree after the kill, the fields before it are where they were", function()
    local GK = bootGuild()
    W.takeSent()
    GK.SendKill({ key = GANK, c = "ROGUE", r = "Orc", l = 65, rf = "Orc", sx = 2 }, "Hillsbrad", 4, nil, 7, 5)
    local text = W.takeSent()[1].text
    local f = {}
    for part in (text .. ";"):gmatch("([^;]*);") do f[#f + 1] = part end
    eq(f[1], "K")
    eq(f[10], "7", "times, where upstream reads it")
    eq(f[12], "2", "sex")
    eq(f[13], "5", "the spree")
    eq(f[14], "0", "not a revenge")
    eq(f[15], "", "and no deaths said")
    eq(f[16], "", "and no guild known (2026-11-22)")
    eq(#f, 16)
    assert(#text < 600)
    -- a revenge (2026-11-20): field 14 says so, 15 how often they had killed us
    GK.SendKill({ key = GANK, c = "ROGUE", r = "Orc", l = 65, rf = "Orc", sx = 2 }, "Hillsbrad", 4, nil, 3, 5, true, 5)
    f = {}
    for part in (W.takeSent()[1].text .. ";"):gmatch("([^;]*);") do f[#f + 1] = part end
    eq(f[10], "3", "times")
    eq(f[14], "1", "a revenge")
    eq(f[15], "5", "they had killed us 5 times")
end)

test("a guildie's K that is a revenge fires GK_REVENGE with where they stand; an older client's, nothing", function()
    local GK = bootGuild()
    function GK.KeepLooks() end
    local heard = {}
    W.LIB.Listen("GK_REVENGE", function(...) heard[#heard + 1] = { ... } end)
    local function K(rv, deaths)
        GK.ReceiveForTest("Grudgekeeper", msg("K", 1, GANK, "ROGUE", "Orc", 60, "Hillsbrad", 2, "", 3, "Orc", 2, 1,
            rv, deaths), "GUILD", KARI)
    end
    GK.ReceiveForTest("Grudgekeeper", msg("K", 1, GANK, "ROGUE", "Orc", 60, "Hillsbrad", 2, "", 3, "Orc", 2, 1),
        "GUILD", KARI)
    eq(#heard, 0, "an older client sends no field 14")
    K(0, 5)
    eq(#heard, 0, "not a revenge")
    K(1, "x")
    eq(#heard, 0, "deaths that do not read: nothing")
    K(1, 5)
    eq(#heard, 1)
    eq(heard[1][1], KARI)
    eq(heard[1][3], 3, "their kills on them, this one too")
    eq(heard[1][4], 5, "their kills on Kari")
    eq(heard[1][5], false, "not mine")
    eq(heard[1][6], GANK, "whom: their key, for their face")
    eq(heard[1][7], "ROGUE", "...and their class")
    eq(heard[1][8], "Hillsbrad", "where")
end)

--- Guild.lua with the guild's messages, and what it fires collected in `heard`.
local function bootHeard()
    local GK = bootGuild()
    function GK.KeepLooks() end
    local heard = {}
    for _, name in ipairs({ "GK_SPREE", "GK_SPREE_ENDED", "GK_TORMENTOR" }) do
        W.LIB.Listen(name, function(...) heard[#heard + 1] = { name, ... } end)
    end
    local function HearK(sender, spree)
        GK.ReceiveForTest("Grudgekeeper", msg("K", 1, GANK, "ROGUE", "Orc", 60, "Hillsbrad", 2, "", 5, "Orc", 2, spree),
            "GUILD", sender)
    end
    local function HearD(sender, killer)
        GK.ReceiveForTest("Grudgekeeper", msg("D", 1, killer or GANK, "ROGUE", "Orc", 60, "Hillsbrad", 1, "Orc", 2),
            "GUILD", sender)
    end
    return GK, HearK, HearD, heard
end

test("a guildie's K with a spree at a tier fires GK_SPREE; between tiers, nothing", function()
    local _, HearK, _, heard = bootHeard()
    for _, n in ipairs({ 1, 2, 4, 6, 14 }) do HearK(EDVARD, n) end
    eq(#heard, 0)
    HearK(KARI, 3)
    eq(#heard, 1)
    eq(heard[1][1], "GK_SPREE")
    eq(heard[1][2], KARI)
    eq(heard[1][3], 3)
    eq(heard[1][4], "Bloodied")
    eq(heard[1][5], false, "not mine")
    HearK(KARI, 15)
    HearK(KARI, 20)
    HearK(KARI, 25)
    eq(heard[2][4], "Grudgebound")
    eq(heard[3][4], "Grudgebound")
    eq(heard[4][4], "Grudgebound")
    eq(#heard, 4)
end)

test("a guildie's milestone is told once: a kill worth nothing at 5 does not tell it again", function()
    local _, HearK, HearD, heard = bootHeard()
    HearK(KARI, 5)
    HearK(KARI, 5)
    HearK(KARI, 5)
    eq(#heard, 1)
    HearK(KARI, 7)
    eq(#heard, 2)
    HearD(KARI)
    HearK(KARI, 3)
    eq(#heard, 4, "the end (heard[3]) and then a new spree's first milestone")
    eq(heard[4][1], "GK_SPREE")
end)

test("a guildie's spree that started over on a D we missed tells its milestones again", function()
    local _, HearK, _, heard = bootHeard()
    HearK(KARI, 7)
    eq(#heard, 1)
    HearK(KARI, 3)
    eq(#heard, 2, "3 after 7 with no D: they died and we missed it")
    eq(heard[2][1], "GK_SPREE")
    eq(heard[2][3], 3)
end)

test("a K from an older version has no field 13 and fires nothing; a bad one reads as none", function()
    local GK, HearK, _, heard = bootHeard()
    GK.ReceiveForTest("Grudgekeeper", msg("K", 1, GANK, "ROGUE", "Orc", 60, "Hillsbrad", 2, "", 5, "Orc", 2), "GUILD", KARI)
    HearK(KARI, "")
    HearK(KARI, "three")
    HearK(KARI, 3.5)
    HearK(KARI, -3)
    eq(#heard, 0)
    eq(GK.Store().slain[GANK].by[KARI], 5, "the kill itself is still taken in")
end)

test("a guildie's D after a spree of 3 or more ends it, once", function()
    local _, HearK, HearD, heard = bootHeard()
    HearK(KARI, 6)
    eq(#heard, 0)
    HearD(KARI)
    eq(#heard, 1)
    eq(heard[1][1], "GK_SPREE_ENDED")
    eq(heard[1][2], KARI)
    eq(heard[1][3], 6)
    assert(heard[1][4], "who killed them")
    eq(heard[1][5], false)
    HearD(KARI)
    eq(#heard, 1, "no spree left to end")
end)

test("a guildie's D after a spree under 3, or one we never heard of, ends nothing", function()
    local _, HearK, HearD, heard = bootHeard()
    HearK(KARI, 2)
    HearD(KARI)
    HearD(EDVARD)
    eq(#heard, 0)
end)

test("a guildie's spree is kept per guildie, and the next K takes it on from where it was", function()
    local _, HearK, HearD, heard = bootHeard()
    HearK(KARI, 4)
    HearK(EDVARD, 8)
    HearD(EDVARD)
    eq(#heard, 1)
    eq(heard[1][2], EDVARD)
    HearK(KARI, 9)
    HearD(KARI)
    eq(heard[#heard][3], 9, "the last one heard")
end)

-- A spree was told as it happened and stood nowhere afterwards ("kill streaks bør ligge i news kanskje
-- eller?", the owner, 2026-11-14): each is a line in the guild's news, made of the K or the D that was heard.
test("a guildie's spree in the news: a milestone over its kill, its end over the death, a tormentor put down", function()
    local GK, HearK, HearD = bootHeard()
    local feed = GK.Store().feed
    local function Kinds()
        local k = {}
        for i, e in ipairs(feed) do k[i] = e.kind end
        return table.concat(k)
    end
    HearK(KARI, 2)
    eq(Kinds(), "K", "a kill between milestones: its own line and no more")
    HearK(KARI, 3)
    eq(Kinds(), "SKK", "a milestone: its line over the kill's")
    eq(feed[1].who, KARI, "whose")
    eq(feed[1].s, 3, "how many in a row")
    eq(feed[1].tr, "Bloodied", "the tier's name")
    eq(feed[1].n, GANK, "the enemy of the kill that made it")
    eq(feed[1].z, "Hillsbrad", "and where")
    HearK(KARI, 3)
    eq(Kinds(), "KSKK", "the same number again, a kill worth nothing: no second milestone")
    HearD(KARI)
    eq(Kinds(), "EDKSKK", "a spree an enemy ended: over the death's own line")
    eq(feed[1].s, 3, "how long it had been")
    eq(feed[1].n, GANK, "and who ended it")
    HearD(KARI)
    eq(Kinds(), "DEDKSKK", "a death with no spree left: its own line and no more")
    -- three of us dead to them by now, Edvard's the third: his next kill on them puts a tormentor down
    HearD(EDVARD)
    eq(GK.Store().tormentors[GANK], 3)
    HearK(EDVARD, 1)
    eq(Kinds(), "MKDDEDKSKK", "a tormentor put down: over the kill's line")
    eq(feed[1].who, EDVARD, "who did it")
    eq(feed[1].s, 3, "and how many of us they had killed")
    -- a grudge forgotten takes its news with it, these lines too
    GK.ReceiveForTest("Grudgekeeper", msg("U", 1, GANK), "GUILD", KARI)
    eq(Kinds(), "MKD", "Kari's grudge forgotten: her kills, deaths, milestone and ended spree go; Edvard's stay")
end)

test("tormentor: three guildie deaths to one enemy, then a guildie's K on them ends it", function()
    local GK, HearK, HearD, heard = bootHeard()
    HearD(KARI)
    HearD(EDVARD)
    HearD(KARI)
    eq(GK.Store().tormentors[GANK], 3)
    eq(#heard, 0)
    HearK(EDVARD, 1)
    eq(GK.Store().tormentors[GANK] or 0, 0)
    eq(#heard, 1)
    eq(heard[1][1], "GK_TORMENTOR")
    eq(heard[1][2], EDVARD)
    eq(heard[1][3], GK.Show(GANK))
    eq(heard[1][4], 3)
    eq(heard[1][5], false)
end)

test("tormentor: our own death counts with the guild's, and a K from an older client still clears it", function()
    local GK, _, HearD, heard = bootHeard()
    HearD(KARI)
    HearD(EDVARD)
    GK.TormentorGrew(GANK)
    eq(GK.Store().tormentors[GANK], 3)
    GK.ReceiveForTest("Grudgekeeper", msg("K", 1, GANK, "ROGUE", "Orc", 60, "Hillsbrad", 2, "", 5, "Orc", 2), "GUILD", KARI)
    eq(#heard, 1)
    eq(heard[1][1], "GK_TORMENTOR")
end)

-- ---------------------------------------------------------------------------
-- Announcements (Announce.lua): a splash or a toast, held while the when-setting says no
-- ---------------------------------------------------------------------------
--- Announce.lua over frames that do nothing but remember: A.tex has every texture it was given (a seal and a
--- ribbon for each announcement, "nil" for no ribbon; not the glow), A.txt every line, A.played every sound.
-- the effects, in the toc's order: the kit first, then one file a tier (or a kind)
local EFFECT_FILES = { "Effects.lua", "FxBloodied.lua", "FxMerciless.lua", "FxButcher.lua", "FxReaper.lua", "FxGrudgebound.lua", "FxEnded.lua", "FxToast.lua", "FxRevenge.lua" }
local function bootAnnounce()
    local GK, LIB = boot({ me = ME })
    -- these tests are about the queue and the lines: a guildie's every spree, and their spree ended, told as all
    -- were before the Notifications page (2026-11-20); its thresholds have tests of their own
    GK.db.spreeGuildFrom, GK.db.spreeEndedGuild = 3, "toast"
    -- A.txt the lines as read (their colours taken out: what they say), A.raw as set, colours and all
    local A = { tex = {}, txt = {}, raw = {}, played = {}, frames = {}, combat = false, instance = false, lockdown = false }
    local object = {}
    object.__index = function(self, method)
        if method:find("^%l") then return nil end    -- a field of our own, never set: nil, as on a real frame
        -- where each frame was put and how big it is, for the placement and size tests
        if method == "ClearAllPoints" then return function(f) rawset(f, "pts", {}) end end
        if method == "SetPoint" then
            return function(f, ...)
                if not rawget(f, "pts") then rawset(f, "pts", {}) end
                table.insert(f.pts, { ... })
            end
        end
        if method == "SetSize" then return function(f, w, h) rawset(f, "size", { w, h }) end end
        if method == "SetScript" then return function(f, name, fn) rawset(f, name, fn) end end
        if method == "SetShown" then return function(f, on) rawset(f, "shown", on and true or false) end end
        -- the glow, flames, shine and sparks are set once, when the splash is built, and the shine's mask is
        -- the ribbon again: none of them is an announcement's own
        if method == "SetTexture" then
            return function(f, path)
                if rawget(f, "mask") then return end
                for _, built in ipairs({ "glow$", "flames$", "shine$", "spark$", "stamp_paid$", "\\fx_" }) do
                    if tostring(path):find(built) then return end
                end
                table.insert(A.tex, tostring(path))
            end
        end
        if method == "SetText" then
            return function(_, text)
                table.insert(A.raw, text)
                table.insert(A.txt, type(text) == "string" and (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) or text)
            end
        end
        if method == "CreateMaskTexture" then return function() return setmetatable({ mask = true }, object) end end
        if method:find("^Create") then return function() return setmetatable({}, object) end end
        return function() end
    end
    _G.CreateFrame = function()
        local f = setmetatable({}, object)
        table.insert(A.frames, f)
        return f
    end
    _G.UIParent = setmetatable({}, object)
    _G.InCombatLockdown = function() return A.lockdown end
    _G.UnitAffectingCombat = function() return A.combat end
    _G.IsInInstance = function() return A.instance end
    _G.SOUNDKIT = { IG_PVP_UPDATE = 1, RAID_WARNING = 2, PVP_THROUGH_QUEUE = 3, HARDCORE_DUEL = 4,
        UI_PVP_HONOR_PRESTIGE_RANK_UP = 5, UI_RAID_BOSS_DEFEATED = 6, UI_GARRISON_TOAST_INVASION_ALERT = 7,
        RAID_WARNING_2 = 8, RAID_BOSS_EMOTE_WARNING = 9, UI_BATTLEGROUND_COUNTDOWN_FINISHED = 10 }
    _G.PlaySound = function(id) table.insert(A.played, id) end
    -- a file is remembered by its name, voice_butcher for ...\\Media\\voice_butcher.mp3
    -- (a game file is its FileDataID, a number, and is remembered as that number)
    _G.PlaySoundFile = function(path)
        table.insert(A.played, type(path) == "string" and path:match("([%w_]+)%.mp3$") or path)
        return true
    end
    LIB.fire("PLAYER_ENTERING_WORLD")
    assert(loadfile("UI/Notice.lua"))("Grudgekeeper", GK)     -- the toasts ask it where the letter icon is
    for _, file in ipairs(EFFECT_FILES) do assert(loadfile("Effects/" .. file))("Grudgekeeper", GK) end
    assert(loadfile("Effects/Announce.lua"))("Grudgekeeper", GK)
    return GK, LIB, A
end
local MEDIA = "Interface\\AddOns\\Grudgekeeper\\Media\\"

--- The nth announcement shown: its seal, its ribbon ("nil" for none) and its line.
local function shownAt(A, n) return A.tex[2 * n - 1], A.tex[2 * n], A.txt[n] end

test("announce when: always, noCombat, noCombatInInstance and noInstance", function()
    local GK = bootAnnounce()
    for _, c in ipairs({ true, false }) do
        for _, i in ipairs({ true, false }) do
            eq(GK.AnnounceAllowed("always", c, i), true)
            eq(GK.AnnounceAllowed("noCombat", c, i), not c)
            eq(GK.AnnounceAllowed("noCombatInInstance", c, i), not (c and i))
            eq(GK.AnnounceAllowed("noInstance", c, i), not i)
        end
    end
end)

test("announce: the settings start as asked", function()
    local GK = bootAnnounce()
    eq(GK.db.spreeMine, "splash")
    eq(GK.db.spreeGuild, "toast")
    eq(GK.db.spreeEnded, "toast")
    eq(GK.db.spreeTormentor, "toast")
    eq(GK.db.orderDone, "toast")
    eq(GK.db.announceWhenMine, "always")
    eq(GK.db.announceWhenGuild, "noCombat")
    eq(GK.db.spreeSounds, nil, "no sound is picked for a splash or toast")
end)

test("announce: a guildie's spree in a fight is held, and shown with the next one when it ends", function()
    local GK, LIB, A = bootAnnounce()
    A.combat = true
    LIB.Fire("GK_SPREE", KARI, 5, "Merciless", false, "merciless")
    LIB.Fire("GK_SPREE", EDVARD, 3, "Bloodied", false, "bloodied")
    eq(#A.txt, 0)
    eq(#A.played, 0, "no sound while it is held")
    A.combat = false
    LIB.fire("PLAYER_REGEN_ENABLED")
    eq(#A.txt, 2)
    eq(A.txt[1], "Kari: 5 kills in a row")
    eq(A.txt[2], "Edvard: 3 kills in a row")
    eq(A.played[1], "voice_merciless", "Merciless: the Grudgekeeper calls it")
    eq(A.played[2], "voice_bloodied")
    LIB.fire("PLAYER_REGEN_ENABLED")
    eq(#A.txt, 2, "nothing twice")
end)

test("announce: a held splash waits for the one before it, one after another", function()
    local GK, LIB, A = bootAnnounce()
    GK.db.announceWhenMine = "noCombat"         -- yours are the splashes
    A.combat = true
    LIB.Fire("GK_SPREE", ME, 5, "Merciless", true, "merciless")
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher")
    A.combat = false
    LIB.fire("PLAYER_REGEN_ENABLED")
    eq(#A.txt, 1)
    eq(A.txt[1], "5 kills in a row")
    W.advance(4)
    eq(#A.txt, 1, "still the first one's time: three and a half seconds, and one more")
    W.advance(1)
    eq(#A.txt, 2)
    eq(A.txt[2], "7 kills in a row")
end)

test("announce: held ones are released when the area changes, if it allows them", function()
    local GK, LIB, A = bootAnnounce()
    GK.db.announceWhenGuild = "noInstance"
    A.instance = true
    LIB.fire("PLAYER_ENTERING_WORLD")
    LIB.Fire("GK_SPREE", KARI, 3, "Bloodied", false, "bloodied")
    eq(#A.txt, 0)
    LIB.fire("ZONE_CHANGED_NEW_AREA")
    eq(#A.txt, 0, "still inside")
    A.instance = false
    LIB.fire("ZONE_CHANGED_NEW_AREA")
    eq(#A.txt, 1)
end)

test("announce: your own spree comes in a fight with the setting at always, and the game's own combat state counts", function()
    local GK, LIB, A = bootAnnounce()
    A.lockdown = true
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher")
    eq(#A.txt, 1)
    GK.db.announceWhenMine = "noCombat"
    LIB.Fire("GK_SPREE", ME, 10, "Reaper", true, "reaper")
    eq(#A.txt, 1, "held in the lockdown")
    A.lockdown = false
    A.combat = true
    LIB.Fire("GK_SPREE", ME, 15, "Grudgebound", true, "grudgebound")
    eq(#A.txt, 1, "held in combat without the lockdown")
end)

test("announce: no more than 30 are held, the oldest goes", function()
    local GK, LIB, A = bootAnnounce()
    A.combat = true
    for i = 1, 31 do LIB.Fire("GK_SPREE", "P" .. i .. "-Realm", 3, "Bloodied", false, "bloodied") end
    A.combat = false
    LIB.fire("PLAYER_REGEN_ENABLED")
    eq(#A.txt, 30)
    eq(A.txt[1], "P2: 3 kills in a row")
    eq(A.txt[30], "P31: 3 kills in a row")
end)

test("announce: a kind set to off shows nothing at all, not even later", function()
    local GK, LIB, A = bootAnnounce()
    GK.db.spreeMine, GK.db.spreeGuild, GK.db.spreeEnded, GK.db.spreeTormentor = "off", "off", "off", "off"
    GK.db.spreeEndedGuild, GK.db.spreeTormentorGuild = "off", "off"
    A.combat = true
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher")
    LIB.Fire("GK_SPREE", KARI, 7, "Butcher", false, "butcher")
    LIB.Fire("GK_SPREE_ENDED", KARI, 8, "Gankalot", false)
    LIB.Fire("GK_TORMENTOR", ME, "Gankalot", 6, true)
    A.combat = false
    LIB.fire("PLAYER_REGEN_ENABLED")
    eq(#A.txt, 0)
    eq(#A.tex, 0)
    eq(#A.played, 0)
end)

-- A guildie's by the Notifications page (2026-11-20): "tenk en 1000 people guild" (the owner). A threshold for
-- their sprees and titles, only my zone when asked, their sound when asked, and yours on rows of their own.
test("announce: a guildie's spree from the threshold up, or only 25, 50 and 100", function()
    local GK, LIB, A = bootAnnounce()
    GK.db.spreeGuildFrom = 10
    LIB.Fire("GK_SPREE", KARI, 7, "Butcher", false, "butcher")
    eq(#A.txt, 0, "7 under 10+: nothing")
    LIB.Fire("GK_SPREE", KARI, 10, "Reaper", false, "reaper")
    eq(A.txt[1], "Kari: 10 kills in a row", "10 at 10+: told")
    LIB.Fire("GK_SPREE", ME, 3, "Bloodied", true, "bloodied")
    eq(#A.txt, 2, "yours has no threshold")
    GK.db.spreeGuildFrom = "round"
    LIB.Fire("GK_SPREE", KARI, 15, "Grudgebound", false, "grudgebound")
    LIB.Fire("GK_SPREE", KARI, 20, "Grudgebound", false, "grudgebound")
    eq(#A.txt, 2, "only 25, 50 and 100: not 15 or 20")
    LIB.Fire("GK_SPREE", KARI, 25, "Grudgebound", false, "grudgebound")
    eq(A.txt[3], "Kari: 25 kills in a row", "25: told")
end)

-- Revenge (2026-11-20): yours a splash by its own row, a guildie's off out of the box - in a big guild somebody
-- always has one. The line says where the two stand, yours first, as on Grudges.
test("announce: revenge, yours told and a guildie's off until asked for", function()
    local GK, LIB, A = bootAnnounce()
    -- the lines as read, without their colours; not the effect's own word (FxRevenge.lua), set once as it is built
    local function Lines()
        local out = {}
        for _, t in ipairs(A.txt) do
            if t ~= "REVENGE" then out[#out + 1] = (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
        end
        return out
    end
    LIB.Fire("GK_REVENGE", ME, "Gankalot", 3, 5, true, "Gankalot-Realm", "ROGUE")
    eq(Lines()[1], "Gankalot \194\183 now 3 - 5", "yours, a splash: REVENGE is the effect's, the line where you stand")
    if not A.raw[1]:find("|cffffd1003|r", 1, true) then error("your number in gold: " .. A.raw[1], 0) end
    LIB.Fire("GK_REVENGE", KARI, "Gankalot", 1, 2, false, "Gankalot-Realm", "ROGUE")
    eq(#Lines(), 1, "a guildie's: off out of the box")
    GK.db.revengeGuild = "toast"
    LIB.Fire("GK_REVENGE", KARI, "Gankalot", 1, 2, false, "Gankalot-Realm", "ROGUE")
    eq(Lines()[2], "Kari: revenge on Gankalot \194\183 now 1 - 2", "a toast: it says revenge itself")
    GK.db.revengeMine = "toast"
    LIB.Fire("GK_REVENGE", ME, "Gankalot", 4, 5, true, "Gankalot-Realm", "ROGUE")
    eq(Lines()[3], "Revenge on Gankalot \194\183 now 4 - 5", "yours as a toast says it too")
    GK.db.revengeMine = "off"
    LIB.Fire("GK_REVENGE", ME, "Gankalot", 5, 5, true, "Gankalot-Realm", "ROGUE")
    eq(#Lines(), 3, "My revenge off: nothing")
end)

test("announce: a guildie's new title from the title chosen up; yours and theirs on rows of their own", function()
    local GK, LIB, A = bootAnnounce()
    GK.db.rankGuildFrom = 450
    LIB.Fire("GK_RANKUP", KARI, "Oathsworn", 300, false)
    eq(#A.txt, 0, "Oathsworn under Avenger and up: nothing")
    LIB.Fire("GK_RANKUP", KARI, "Avenger", 450, false)
    eq(A.txt[1], "Kari is now Avenger")
    -- the titles' rows, not the sprees': sprees off leaves titles told
    GK.db.spreeMine, GK.db.spreeGuild = "off", "off"
    LIB.Fire("GK_RANKUP", ME, "Slayer", 100, true)
    eq(A.txt[2], "You are now Slayer - 100 points", "yours, by My new title's row")
    GK.db.rankMine = "off"
    LIB.Fire("GK_RANKUP", ME, "Executioner", 200, true)
    eq(#A.txt, 2, "My new title off: nothing")
end)

test("announce: a guildie's only from my zone when asked, never when their zone is unknown; yours always", function()
    local GK, LIB, A = bootAnnounce()
    GK.Zone = function() return "Duskwood" end
    GK.db.guildZoneOnly = true
    LIB.Fire("GK_SPREE", KARI, 10, "Reaper", false, "reaper", "Elwynn Forest")
    LIB.Fire("GK_SPREE", KARI, 10, "Reaper", false, "reaper")
    eq(#A.txt, 0, "another zone, and an unknown one: nothing")
    LIB.Fire("GK_SPREE", KARI, 15, "Grudgebound", false, "grudgebound", "Duskwood")
    eq(A.txt[1], "Kari: 15 kills in a row", "my zone: told")
    LIB.Fire("GK_SPREE_ENDED", KARI, 15, "Gankalot", false, "Elwynn Forest")
    LIB.Fire("GK_TORMENTOR", KARI, "Gankalot", 4, false, "Elwynn Forest")
    LIB.Fire("GK_ORDER_DONE", KARI, {}, "Gankalot-Realm", 500, false, "ROGUE", "Elwynn Forest")
    LIB.Fire("GK_RANKUP", KARI, "Nemesis", 900, false, "Elwynn Forest")
    eq(#A.txt, 1, "an end, a tormentor, an order and a title from another zone: nothing")
    LIB.Fire("GK_SPREE", ME, 3, "Bloodied", true, "bloodied")
    eq(#A.txt, 2, "yours, wherever")
    GK.db.guildZoneOnly = false
    LIB.Fire("GK_SPREE", KARI, 20, "Grudgebound", false, "grudgebound", "Elwynn Forest")
    eq(#A.txt, 3, "not asked: from anywhere")
end)

test("announce: Sounds from guildies off shows theirs without a sound; yours still sounds", function()
    local GK, LIB, A = bootAnnounce()
    GK.db.guildSounds = false
    LIB.Fire("GK_SPREE", KARI, 10, "Reaper", false, "reaper")
    eq(#A.txt, 1, "shown")
    eq(#A.played, 0, "without its sound")
    GK.db.spreeMine = "toast"                  -- a toast sounds as it shows; a splash as its seal lands, frames later
    LIB.Fire("GK_SPREE", ME, 3, "Bloodied", true, "bloodied")
    eq(#A.txt, 2)
    if #A.played == 0 then error("yours: no sound", 0) end
end)

test("announce: your kill order by its own row, a guildie's by theirs", function()
    local GK, LIB, A = bootAnnounce()
    GK.db.orderMine, GK.db.orderDone = "off", "toast"
    LIB.Fire("GK_ORDER_DONE", ME, {}, "Gankalot-Realm", 500, true, "ROGUE")
    eq(#A.txt, 0, "yours off: nothing, a guildie's toast or not")
    LIB.Fire("GK_ORDER_DONE", KARI, {}, "Gankalot-Realm", 500, false, "ROGUE")
    eq(#A.txt, 1, "a guildie's: told")
    GK.db.orderMine, GK.db.orderDone = "toast", "off"
    LIB.Fire("GK_ORDER_DONE", ME, {}, "Gankalot-Realm", 500, true, "ROGUE")
    eq(#A.txt, 2, "yours told with a guildie's off - before 2026-11-20 Off turned both off")
end)

test("announce: the sound is the moment's own, and none when sounds are off", function()
    local GK, LIB, A = bootAnnounce()
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher") W.advance(4)
    eq(A.played[1], "voice_butcher", "Butcher's own: the Grudgekeeper's call")
    GK.db.spreeSounds = { butcher = "kit:RAID_WARNING_2" }
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher") W.advance(4)
    eq(A.played[2], "voice_butcher", "an older file's pick is not played: ours")
    GK.db.spreeSound = false
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher") W.advance(4)
    eq(#A.played, 2, "the sprees' sound off: not a sound of theirs")
    GK.db.spreeSound = true
    LIB.Fire("GK_SPREE_ENDED", ME, 5, "Gankalot", true)
    eq(#A.played, 2, "a spree ended calls with nothing out of the box: its pulse, shatter and bell are its sound")
    LIB.Fire("GK_TORMENTOR", ME, "Gankalot", 4, true)
    -- a tormentor's own comes with the book's slam (2026-11-21), not as it shows: a second of every frame's clock
    for _ = 1, 20 do
        for _, f in ipairs(A.frames) do if f.OnUpdate then f.OnUpdate(f, 0.05) end end
    end
    local tormentor = false
    for i = 4, #A.played do if A.played[i] == 7 then tormentor = true end end
    eq(tormentor, true, "a tormentor's own, with its slam")
    local heard = #A.played
    GK.db.mineSounds = false
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher") W.advance(4)
    LIB.Fire("GK_SPREE_ENDED", ME, 5, "Gankalot", true)
    W.advance(4)
    eq(#A.played, heard, "Play sounds off on Mine mutes them")
    eq(#A.txt, 7, "the announcement still comes, as the spree with its sound off did")
end)

test("announce: the art of a tier, of a spree ended and of a tormentor", function()
    local GK, LIB, A = bootAnnounce()
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher")
    local seal, ribbon = shownAt(A, 1)
    eq(seal, MEDIA .. "spree_butcher")
    eq(ribbon, MEDIA .. "spree_butcher_name")
    LIB.Fire("GK_SPREE", KARI, 20, "Grudgebound", false, "grudgebound")
    seal, ribbon = shownAt(A, 2)
    eq(seal, MEDIA .. "spree_grudgebound", "Grudgebound again at 20")
    eq(ribbon, MEDIA .. "spree_grudgebound_name")
    LIB.Fire("GK_SPREE_ENDED", ME, 12, "Gankalot", true)
    seal, ribbon = shownAt(A, 3)
    eq(seal, MEDIA .. "seal_broken")
    eq(ribbon, "nil", "no ribbon")
    LIB.Fire("GK_TORMENTOR", KARI, "Gankalot", 6, false)
    seal, ribbon = shownAt(A, 4)
    eq(seal, MEDIA .. "seal_black")
    eq(ribbon, "nil", "no ribbon")
end)

test("announce: the lines", function()
    local GK, LIB, A = bootAnnounce()
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher") W.advance(4)
    LIB.Fire("GK_SPREE", KARI, 7, "Butcher", false, "butcher")
    LIB.Fire("GK_SPREE", ME, 25, "Grudgebound", true, "grudgebound") W.advance(4)
    LIB.Fire("GK_SPREE_ENDED", ME, 12, "Gankalot", true)
    LIB.Fire("GK_SPREE_ENDED", KARI, 12, "Gankalot", false)
    LIB.Fire("GK_TORMENTOR", ME, "Gankalot", 6, true)
    LIB.Fire("GK_TORMENTOR", KARI, "Gankalot", 6, false)
    local want = { "7 kills in a row", "Kari: 7 kills in a row", "25 kills in a row",
        "Your 12-kill spree ended (Gankalot)", "Kari's 12-kill spree ended (Gankalot)",
        "You put an end to Gankalot, who had killed 6 of us", "Kari put an end to Gankalot, who had killed 6 of us" }
    for i, line in ipairs(want) do eq(A.txt[i], line, "line " .. i) end
    eq(#A.txt, #want)
    local seal3 = shownAt(A, 3)
    eq(seal3, MEDIA .. "spree_grudgebound")
end)

test("announce: toasts stack up to four, and /grudge spree shows a sample of both", function()
    local GK, LIB, A = bootAnnounce()
    for i = 1, 6 do LIB.Fire("GK_SPREE", KARI, 3, "Bloodied", false, "bloodied") end
    eq(#A.txt, 6)
    GK.AnnounceSample()
    eq(#A.txt, 8)
    eq(A.txt[7], "7 kills in a row")
    local seal7 = shownAt(A, 7)
    eq(seal7, MEDIA .. "spree_butcher")
    eq(A.txt[8], "7 kills in a row")
    A.combat = true
    local before = #A.played
    GK.AnnounceSample()
    eq(#A.txt, 10, "the sample ignores the when-rules")
    eq(#A.played, before + 1, "one sound for the pair")
end)

test("a pick of a sound taken off the list goes back to the default", function()
    local GK = boot({ me = ME })
    GK.db.nearSound = "kit:HARDCORE_DUEL"
    GK.ForgetGoneSounds(GK.db)
    eq(GK.db.nearSound, "call:horn_rush")
    GK.db.nearSound = "game:569112"
    GK.ForgetGoneSounds(GK.db)
    eq(GK.db.nearSound, "game:569112", "a pick still on the list stays")
end)

-- "flere av lydene er dårlige, noen funker ikke ... forskjellige horns og sånn. det er kanskje artigere enn
-- kjedelige lyder som ikke gir like mye mening" (the owner, 2026-11-22). The client's own SoundKit has the chime at
-- a hundredth of full volume (VolumeFloat 0.01, build 71037), and it was what played for a pick that was missing.
test("sounds: horns, bells and blows to pick, named to fit; the chime and the dull ones are gone", function()
    local GK = bootAnnounce()
    local names, first = {}, nil
    for _, c in ipairs(GK.SoundChoices()) do
        if not c[1]:find("^lsm:") and not c[1]:find("^file:") then
            names[c[2]] = true
            assert(#c[2] <= 17, c[2] .. ": cut in the narrowest sound dropdown")
            if c.group and not first then first = c.group end
        end
    end
    eq(first, "Urgent", "the urgent ones first")
    for _, want in ipairs({ "Red alert", "Horde war horn", "Horn of Echeyakee", "Great bell", "Troll gong",
            "Cleave", "War call" }) do
        assert(names[want], want .. ": not on the list")
    end
    for _, gone in ipairs({ "The chime", "Map ping", "Alarm 1", "GM warning", "Hostile target", "Ready check",
            "Group invite", "PvP update" }) do
        assert(not names[gone], gone .. ": still on the list")
    end
end)

-- "synes ikke folk skal kunne velge lyder på notifications hvor vi har splash og sånn ... vi har jo allerede lagd lyder
-- for det andre" (the owner, 2026-11-22): a box each, and off is all of it, the call and the effect's.
test("sounds: yours and a guildie's apart - a box and a Play sounds each, off is all of it", function()
    local CASES = {
        { "spreeSound", "spreeMine", "spreeGuild", "GK_SPREE", { 7, "Butcher" }, { "butcher" } },
        { "rankSound", "rankMine", "rankGuild", "GK_RANKUP", { "Avenger", 450 } },
        { "orderSound", "orderMine", "orderDone", "GK_ORDER_DONE", { {}, "Gankalot-Realm", 500 }, { "ROGUE" } },
        { "revengeSound", "revengeMine", "revengeGuild", "GK_REVENGE", { "Gankalot", 2, 1 } },
        { "endedSound", "spreeEnded", "spreeEndedGuild", "GK_SPREE_ENDED", { 5, "Gankalot" } },
        { "tormentorSound", "spreeTormentor", "spreeTormentorGuild", "GK_TORMENTOR", { "Gankalot", 4 } },
        { "grudgeSound", "grudgeMine", nil, "GK_GRUDGE", { "Gankalot", 2, 3 } },
    }
    for _, c in ipairs(CASES) do
        for _, mine in ipairs(c[3] and { true, false } or { true }) do
            local box = mine and c[1] or (c[1] .. "Guild")
            local master = mine and "mineSounds" or "guildSounds"
            local others = { mine and "guildSounds" or "mineSounds", "warnSounds", "sound" }
            if c[3] then others[#others + 1] = mine and (c[1] .. "Guild") or c[1] end
            for _, style in ipairs(mine and { "toast", "splash" } or { "toast" }) do
                for _, off in ipairs({ "", box, master, "others" }) do
                    local GK, LIB, A = bootAnnounce()
                    GK.db.spreeGuildFrom, GK.db.rankGuildFrom = 3, 0
                    if off == "others" then
                        for _, key in ipairs(others) do GK.db[key] = false end
                    elseif off ~= "" then
                        GK.db[off] = false
                    end
                    GK.db[mine and c[2] or c[3]] = style
                    local args = {}
                    if c[3] then args[1] = mine and ME or KARI end
                    for _, v in ipairs(c[5]) do args[#args + 1] = v end
                    if c[3] then args[#args + 1] = mine end
                    for _, v in ipairs(c[6] or {}) do args[#args + 1] = v end
                    LIB.Fire(c[4], (table.unpack or unpack)(args))
                    for _ = 1, 60 do
                        for _, f in ipairs(A.frames) do if f.OnUpdate then f.OnUpdate(f, 0.05) end end
                    end
                    W.advance(4)
                    local where = ("%s %s, %s, off: %s"):format(c[1], mine and "yours" or "a guildie's", style, off)
                    if off == "" or off == "others" then
                        assert(#A.played > 0, where .. ": and nothing heard")
                    else
                        eq(#A.played, 0, where .. ": and still heard")
                    end
                end
            end
        end
    end
end)

-- "splash bør være bare for deg, og toast bør være for guildies. burde ikke kunne velge det" (the owner, 2026-11-22)
test("announce: a guildie's is a toast, never a splash, whatever is saved", function()
    local GK, LIB, A = bootAnnounce()
    GK.db.spreeGuild, GK.db.spreeGuildFrom = "splash", 3
    LIB.Fire("GK_SPREE", KARI, 5, "Merciless", false, "merciless")
    LIB.Fire("GK_SPREE", EDVARD, 7, "Butcher", false, "butcher")
    eq(#A.txt, 2, "both at once: toasts never wait their turn")
end)

test("sounds: trying one after another stops the one before", function()
    local GK = bootAnnounce()
    local stopped, handle = {}, 0
    _G.StopSound = function(h) stopped[#stopped + 1] = h end
    _G.PlaySoundFile = function()
        handle = handle + 1
        return true, handle
    end
    GK.PreviewSound("game:569112")
    GK.PreviewSound("game:566064")
    _G.StopSound = nil
    eq(#stopped .. "/" .. tostring(stopped[1]), "1/1", "the first stopped as the second plays")
end)

test("announce: a burning splash and a cold one both play through to the end", function()
    local GK, LIB, A = bootAnnounce()
    GK.db.spreeMine, GK.db.spreeEnded = "splash", "splash"
    LIB.Fire("GK_SPREE", ME, 15, "Grudgebound", true, "grudgebound")
    local splash = A.frames[1]
    for _ = 1, 200 do splash.OnUpdate(splash, 1 / 60) end
    eq(splash.flames.shown, true, "a spree burns")
    eq(splash.embers[22].shown, true, "Grudgebound has every ember")
    GK.db.announceWhenMine = "always"
    _G.GetTime = function() return 1e6 end
    LIB.Fire("GK_SPREE_ENDED", ME, 15, "Gankalot", true)
    for _ = 1, 200 do splash.OnUpdate(splash, 1 / 60) end
    eq(splash.flames.shown, false, "an ended spree doesn't burn")
    eq(splash.embers[1].shown, false)
end)

test("announce: a new splash waits for the one on screen, even when nothing is queued", function()
    local GK, LIB, A = bootAnnounce()
    LIB.Fire("GK_SPREE", ME, 5, "Merciless", true, "merciless")
    eq(#A.txt, 1)
    W.advance(1)
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher")
    eq(#A.txt, 1, "the first is still showing")
    W.advance(3)
    eq(#A.txt, 1, "4 s in: not yet")
    W.advance(1)
    eq(#A.txt, 2, "after the first one's time")
    eq(A.txt[2], "7 kills in a row")
end)

test("announce: a toast does not wait for a splash that is waiting", function()
    local GK, LIB, A = bootAnnounce()
    LIB.Fire("GK_SPREE", ME, 5, "Merciless", true, "merciless")
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher")      -- waits
    LIB.Fire("GK_SPREE_ENDED", KARI, 8, "Gankalot", false) -- a toast: at once
    eq(#A.txt, 2)
    eq(A.txt[2], "Kari's 8-kill spree ended (Gankalot)")
    W.advance(5)
    eq(#A.txt, 3)
    eq(A.txt[3], "7 kills in a row", "the splash in its own turn")
end)

-- "gjør popup visende bittelitt lenger og legg settings så folk kan sette lengde selv" (the owner,
-- 2026-11-14): a toast showed for five seconds and a splash for two and a half, fixed.
test("announce: how long one shows is the setting's - a toast that many seconds, a splash half of it", function()
    local GK, LIB, A = bootAnnounce()
    eq(GK.db.announceTime, 7, "seven seconds out of the box, where it was five")
    LIB.Fire("GK_SPREE", KARI, 3, "Bloodied", false, "bloodied")
    local toast = A.frames[1]
    toast.OnUpdate(toast, 7.5)
    LIB.Fire("GK_SPREE", EDVARD, 3, "Bloodied", false, "bloodied")
    eq(#A.frames, 2, "7.5 s on the first toast is still up, fading: the second is a frame of its own")
    toast.OnUpdate(toast, 0.2)
    LIB.Fire("GK_SPREE", KARI, 5, "Merciless", false, "merciless")
    eq(#A.frames, 2, "past its seven seconds and its fade it is gone: its frame is used again")
    -- set to three: gone after three and the fade
    local GK2, LIB2, A2 = bootAnnounce()
    GK2.db.announceTime = 3
    LIB2.Fire("GK_SPREE", KARI, 3, "Bloodied", false, "bloodied")
    local quick = A2.frames[1]
    quick.OnUpdate(quick, 3.7)
    LIB2.Fire("GK_SPREE", EDVARD, 3, "Bloodied", false, "bloodied")
    eq(#A2.frames, 1, "set to three seconds: gone after three and the fade")
    -- one that is up keeps the time it came with: the setting changed under it does not cut it short
    local GK3, LIB3, A3 = bootAnnounce()
    LIB3.Fire("GK_SPREE", KARI, 3, "Bloodied", false, "bloodied")
    GK3.db.announceTime = 3
    local kept = A3.frames[1]
    kept.OnUpdate(kept, 5)
    LIB3.Fire("GK_SPREE", EDVARD, 3, "Bloodied", false, "bloodied")
    eq(#A3.frames, 2, "shown at seven, then set to three: still up at five")
    -- a splash: half of it, and the next waits for that and a second more
    local GK4, LIB4, A4 = bootAnnounce()
    GK4.db.announceTime = 10
    LIB4.Fire("GK_SPREE", ME, 5, "Merciless", true, "merciless")
    LIB4.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher")
    W.advance(5)
    eq(#A4.txt, 1, "set to ten: the splash has five seconds, and the next waits a sixth")
    W.advance(2)
    eq(#A4.txt, 2, "then it comes")
    -- a setting that is no number, or a silly one, is seven, or the most there is
    local GK5, LIB5, A5 = bootAnnounce()
    GK5.db.announceTime = "soon"
    LIB5.Fire("GK_SPREE", KARI, 3, "Bloodied", false, "bloodied")
    local odd = A5.frames[1]
    odd.OnUpdate(odd, 7.5)
    LIB5.Fire("GK_SPREE", EDVARD, 3, "Bloodied", false, "bloodied")
    eq(#A5.frames, 2, "no number: seven seconds, as out of the box")
end)

test("announce: a toast before the letter icon exists sits where the icon would be", function()
    local GK, LIB, A = bootAnnounce()
    LIB.Fire("GK_SPREE", KARI, 3, "Bloodied", false, "bloodied")
    local toast = A.frames[1]
    local p = toast.pts[1]
    eq(p[1], "TOPRIGHT")
    eq(p[2], UIParent)
    eq(p[3], "TOPRIGHT")
    eq(p[4], -300, "the default place of the icon, its right edge")
    eq(p[5], -250 - 46 - 26, "under it")
end)

test("announce: a toast before the letter icon exists follows the place that was saved", function()
    local GK, LIB, A = bootAnnounce()
    GK.db.notice = { point = "CENTER", relPoint = "BOTTOMLEFT", x = 100, y = 200 }
    LIB.Fire("GK_SPREE", KARI, 3, "Bloodied", false, "bloodied")
    local p = A.frames[1].pts[1]
    eq(p[3], "BOTTOMLEFT")
    eq(p[4], 100 + 23, "the icon's right edge: half its width from its centre")
    eq(p[5], 200 - 23 - 26)
end)

test("announce: a toast's seal is 64 by 64 and its ribbon 256 by 64", function()
    local GK, LIB, A = bootAnnounce()
    LIB.Fire("GK_SPREE", KARI, 3, "Bloodied", false, "bloodied")
    local toast = A.frames[1]
    eq(toast.seal.size[1], 64)
    eq(toast.seal.size[2], 64)
    eq(toast.ribbon.size[1], 256)
    eq(toast.ribbon.size[2], 64)
end)

test("announce: a name the game hides is a question mark in every line", function()
    local GK, LIB, A = bootAnnounce()
    GK.Secret = function(v) return v == "Hidden" end
    LIB.Fire("GK_SPREE_ENDED", ME, 5, "Hidden", true)
    LIB.Fire("GK_SPREE_ENDED", KARI, 5, "Hidden", false)
    LIB.Fire("GK_TORMENTOR", ME, "Hidden", 4, true)
    eq(A.txt[1], "Your 5-kill spree ended (?)")
    eq(A.txt[2], "Kari's 5-kill spree ended (?)")
    assert(not A.txt[2]:find("Hidden"), A.txt[2])
    eq(A.txt[3], "You put an end to ?, who had killed 4 of us")
end)

test("announce: every line in colours - what was won in gold, an enemy in red, the words between white", function()
    local GK, LIB, A = bootAnnounce()
    -- toasts, which show at once: the line as it is set
    GK.db.spreeMine, GK.db.rankMine, GK.db.spreeEnded, GK.db.spreeTormentor, GK.db.orderMine =
        "toast", "toast", "toast", "toast", "toast"
    local function Last() return A.raw[#A.raw] end
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher")
    eq(Last(), "|cffffd1007|r kills in a row", "a spree's kills")
    LIB.Fire("GK_RANKUP", ME, "Avenger", 450, true)
    eq(Last(), "You are now |cffffd100Avenger|r - |cffffd100450|r points", "a title and its points")
    LIB.Fire("GK_SPREE_ENDED", ME, 5, "Gankalot", true)
    eq(Last(), "Your 5-kill spree ended (|cffe84028Gankalot|r)", "who ended it in red; the number greys with the words")
    LIB.Fire("GK_TORMENTOR", ME, "Gankalot", 4, true)
    eq(Last(), "You put an end to |cffe84028Gankalot|r, who had killed |cffffd1004|r of us", "the tormentor, and their count")
    LIB.Fire("GK_ORDER_DONE", ME, {}, GANK, 2000, true)
    eq(Last(), "Kill order fulfilled: |cffe84028Gank Master|r, by |cffffd100you|r - |cffffd10020s|r",
        "the target, you, and the gold")
end)

test("announce: a guildie's kill order fulfilled - the order's seal, who and how many with them, the bounty", function()
    local GK, LIB, A = bootAnnounce()
    LIB.Fire("GK_ORDER_DONE", KARI, nil, GANK, 2000)
    local seal, ribbon, line = shownAt(A, 1)
    eq(seal, MEDIA .. "seal_red", "the wax a kill order's letter is sealed with")
    eq(ribbon, "nil", "no ribbon")
    eq(line, "Kill order fulfilled: Gank Master, by Kari - 20s")
    eq(A.played[1], 566027, "its own sound: the tribal bell, a game file by its number (2026-11-21)")
    LIB.Fire("GK_ORDER_DONE", KARI, { EDVARD, ME }, GANK, 0)
    eq(A.txt[2], "Kill order fulfilled: Gank Master, by Kari and 2 more", "for honour: no sum")
    -- a guildie's, so held by the guildies' rule, and it comes when the fight ends
    A.combat = true
    LIB.Fire("GK_ORDER_DONE", KARI, nil, GANK, 2000)
    eq(#A.txt, 2, "held in a fight")
    A.combat = false
    LIB.fire("PLAYER_REGEN_ENABLED")
    eq(#A.txt, 3)
    -- its own setting: a splash, or nothing
    GK.db.orderDone = "off"
    LIB.Fire("GK_ORDER_DONE", KARI, nil, GANK, 2000)
    eq(#A.txt, 3, "off: nothing")
    eq(#A.played, 3, "...and no sound")
end)

-- ---------------------------------------------------------------------------
-- The settings' own pages (Options.lua): what there is to set, read as data (GK.SettingsChapters). The
-- window that draws it is the smoke test's (tools/smoke_grudgekeeper.py).
-- ---------------------------------------------------------------------------
--- Core with Options.lua's chapters: Find(key) is the row with that key, and its chapter.
local function bootSettings()
    local GK = boot({ me = ME })
    _G.SOUNDKIT = { RAID_WARNING = 1, PVP_THROUGH_QUEUE = 2 }
    W.loadFile("UI/Options.lua", GK)          -- through W, so a control can cut a rule out of it
    local chapters = GK.SettingsChapters()
    -- a check row with that key, or a dropdown's cell or a tick on a line with it
    local function Find(key)
        for _, ch in ipairs(chapters) do
            for _, r in ipairs(ch.rows) do
                if r.key == key then return r, ch end
                if r.cell and r.cell.key == key then return r.cell, ch end           -- Quick setup's choices
                if r.left and r.left.key == key then return r.left, ch end           -- the right-click menu's pairs
                if r.right and r.right.key == key then return r.right, ch end
                for _, part in ipairs(r.parts or {}) do
                    if part.cell and part.cell.key == key then return part.cell, ch end
                    if part.check and part.check.key == key then return part.check, ch end
                end
            end
        end
        error("no setting " .. key)
    end
    return GK, chapters, Find
end

-- #22 (2026-11-29): the targeting warning rests on an enemy's nameplate, not yet seen working in game
test("settings: the Death Note targeting warning is marked BETA, and its help says so first", function()
    local _, chapters = bootSettings()
    local row
    for _, ch in ipairs(chapters) do
        for _, r in ipairs(ch.rows) do
            if r.label == "A Death Note enemy targets me" then row = r end
        end
    end
    assert(row, "the targeting warning's row")
    eq(row.tag, "BETA")
    eq(row.help:sub(1, 9), "In beta. ", "the help begins with it")
    for _, ch in ipairs(chapters) do
        for _, r in ipairs(ch.rows) do
            -- but the Public page's beta warning, which carries its own (2026-12-03)
            if r ~= row and r.kind ~= "beta" then eq(r.tag, nil, "no other row is tagged: " .. tostring(r.label)) end
        end
    end
end)

--- What a row's menu offers: { { text, selected(), pick() }, ... }.
local function menuOf(row)
    local entries, root = {}, {}
    function root.CreateRadio(_, text, selected, pick) table.insert(entries, { text, selected, pick }) end
    row.fill(root)
    return entries
end

-- The dark pages (the owner's pick A, 2026-11-22): a thing and its sound on one row. "det er cramped, vanskelig å
-- forstå, spesielt lyder og notifications." Sounds was a page of its own from 2026-11-20 until then.
test("settings: Quick setup first, nine chapters in two groups, and every saved setting has its place", function()
    local _, chapters, Find = bootSettings()
    local names = {}
    for i, ch in ipairs(chapters) do names[i] = ch.name end
    eq(table.concat(names, ", "), "Quick setup, Mine, Guildies, Warnings, Letters, Death Note, Sharing, Public, "
        .. "Nameplates & map, Right-click menu, Buttons & tabs, Appearance")
    eq(tostring(chapters[1].group) .. "/" .. chapters[4].group .. "/" .. chapters[5].group, "nil/NOTIFICATIONS/GENERAL",
        "Quick setup over the two groups")
    local where = { spreeMine = "Mine", rankMine = "Mine", orderMine = "Mine", revengeMine = "Mine",
        grudgeMine = "Mine", spreeEnded = "Mine", spreeTormentor = "Mine", announceWhenMine = "Mine",
        announceTime = "Mine", mineSounds = "Mine", rankSound = "Mine", orderSound = "Mine", revengeSound = "Mine",
        grudgeSound = "Mine", endedSound = "Mine", tormentorSound = "Mine",
        spreeGuild = "Guildies", spreeGuildFrom = "Guildies", rankGuild = "Guildies", rankGuildFrom = "Guildies",
        orderDone = "Guildies", revengeGuild = "Guildies", spreeEndedGuild = "Guildies",
        spreeTormentorGuild = "Guildies", guildZoneOnly = "Guildies", announceWhenGuild = "Guildies",
        mode = "Quick setup", see = "Quick setup",
        guildSounds = "Guildies", spreeSoundGuild = "Guildies", rankSoundGuild = "Guildies",
        orderSoundGuild = "Guildies", revengeSoundGuild = "Guildies", endedSoundGuild = "Guildies",
        tormentorSoundGuild = "Guildies",
        spreeSound = "Mine", warnSounds = "Warnings", sound = "Appearance",
        alertNear = "Warnings", watchNearby = "Warnings", watchGroup = "Warnings", kudosGroup = "Warnings",
        targetedBy = "Warnings",
        near = "Warnings", shame = "Warnings",
        anyLetters = "Letters", letters = "Letters", myLetters = "Letters", keepLetters = "Letters",
        deathNoteShared = "Death Note",
        share = "Sharing", shareOutside = "Sharing", autoOrders = "Sharing", publicBoard = "Public",
        tooltip = "Nameplates & map", plateMarks = "Nameplates & map", plateNotes = "Nameplates & map",
        mapPins = "Nameplates & map", inspectTab = "Buttons & tabs", guildButton = "Buttons & tabs",
        minimap = "Buttons & tabs", menuFile = "Right-click menu", menuOrder = "Right-click menu",
        menuDeathNote = "Right-click menu", menuGuild = "Right-click menu", menuProfile = "Right-click menu",
        menuShame = "Right-click menu", menuKudos = "Right-click menu", menuNotes = "Right-click menu",
        look = "Appearance", oldPortraits = "Appearance", shotFulfil = "Appearance", shotEveryKill = "Appearance",
        windowScale = "Appearance" }
    for key, chapter in pairs(where) do
        local _, ch = Find(key)
        eq(ch.name, chapter, key)
    end
    for _, ch in ipairs(chapters) do assert(ch.intro, ch.name .. ": what it is about") end
end)

-- The public board's page (rule 1.2, the owner 2026-11-30): its one switch, off; locked by Nothing as Sharing's are;
-- what it is doing; and Quick setup's line, which turns to the page.
test("settings: the Public page's switch joins and leaves the board, Nothing locks it, and Quick setup says so", function()
    local GK, chapters, Find = bootSettings()
    local row = Find("publicBoard")
    local status, quick
    for _, ch in ipairs(chapters) do
        for _, r in ipairs(ch.rows) do
            if r.kind == "fact" and r.label == "Status" and ch.name == "Public" then status = r end
            if r.kind == "fact" and r.label == "Public board" and ch.name == "Quick setup" then quick = r end
        end
    end
    assert(status and quick, "a status on the page, and a line on Quick setup")
    eq(quick.open, "Public", "the line turns to the page")
    eq(row.get(), false, "off as installed")
    eq(quick.value(), "Off")
    row.set(true)
    eq(GK.db.publicBoard, true)
    eq(W.joins[1], "GKBounty", "in the board's channel")
    eq(status.value(), "Connecting")
    W.advance(1)
    eq(status.value(), "On")
    GK.db.mode = "private"
    eq(row.enabled(), false, "Nothing locks it")
    eq(row.why(), "Locked while What you share is set to Nothing.")
    eq(quick.value(), "Off while What you share is set to Nothing")
    GK.db.mode = "normal"
    row.set(false)
    eq(GK.db.publicBoard, nil, "off is nil, the default")
    eq(W.channels.GKBounty, nil, "out of the channel")
    eq(quick.value(), "Off")
end)

-- The page says what goes out under your name, and it has to be all of it (Options.lua): every public message carries
-- the sender's level (W, G, K, D and L, rule 5.3) and the leaderboard's row their class (PublicScores.lua).
test("settings: the Public page's note on what is shared names your level and class", function()
    local _, chapters = bootSettings()
    local said
    for _, ch in ipairs(chapters) do
        for _, r in ipairs(ch.rows) do
            if ch.name == "Public" and r.kind == "note" and r.text:find("Others see your name", 1, true) then said = r.text end
        end
    end
    assert(said, "the page says what is shared")
    assert(said:find("level", 1, true), "the level every message carries: " .. said)
    assert(said:find("class", 1, true), "the class on the leaderboard's row: " .. said)
end)

-- "dette er en settings for deg selv personlig er det ikke. skrevet som om du bestemmer settingen for hele
-- guilden" (the owner, 2026-11-22): only the victim's own client posts, so the words are about you, both rules.
test("settings: the automatic order reads as your own switch, with both its rules", function()
    local _, _, Find = bootSettings()
    local row = Find("autoOrders")
    eq(row.label, "My deaths can post kill orders")
    assert(row.help:find("you 3 times in 30 minutes", 1, true), row.help)
    assert(row.help:find("3 guildmates in 2 hours", 1, true), row.help)
end)

test("settings: a check row keeps its setting, and does what else the change needs", function()
    local GK, _, Find = bootSettings()
    local row = Find("mapPins")
    eq(row.kind, "check")
    eq(row.get(), true)
    row.set(false)
    eq(GK.db.mapPins, false)
    eq(row.get(), false)
    -- sharing switched on tells the guild at once; letters off or on redraws the icon; unread letters fade
    local told, drawn, faded = 0, 0, 0
    function GK.SendBoard() told = told + 1 end
    function GK.NoticeUpdate() drawn = drawn + 1 end
    function GK.FadeLetters() faded = faded + 1 end
    Find("share").set(false)
    eq(told, 0)
    Find("share").set(true)
    eq(told, 1, "sharing on: the board goes out")
    Find("anyLetters").set(false)
    eq(drawn, 1, "the letter icon at once")
    Find("keepLetters").set(true)
    eq(faded, 0)
    Find("keepLetters").set(false)
    eq(faded, 1, "what waited fades")
    -- the two that are not a plain field
    local shown
    function GK.SetMinimapShown(on) shown = on end
    Find("minimap").set(false)
    eq(shown, false)
    local tab = 0
    function GK.RefreshGuildTab() tab = tab + 1 end
    eq(Find("guildButton").get(), true, "on until switched off")
    Find("guildButton").set(false)
    eq(GK.db.guildButton, false)
    eq(tab, 1, "the tab on the guild window is told at once")
end)

test("settings: the skin is chosen on the row, and switches at once", function()
    local GK, _, Find = bootSettings()
    local row = Find("look")
    eq(row.text(), "Parchment", "what the dropdown says")
    eq(row.get(), "parchment")
    row.set("classic")
    eq(GK.db.look, "classic")
    eq(GK.Classic(), true)
    row.set("parchment")
    eq(GK.db.look, nil)
    eq(row.get(), "parchment")
end)

--- A dropdown's menu entry by its words: { words, chosen(), pick() }.
local function entryOf(cell, words)
    for _, e in ipairs(menuOf(cell)) do
        if e[1] == words then return e end
    end
    error(("no %q in the menu"):format(words))
end

test("settings: yours splash, toast or off; a guildie's a toast or not, sprees and titles from how many", function()
    local GK, _, Find = bootSettings()
    for _, key in ipairs({ "spreeMine", "rankMine", "orderMine", "spreeEnded", "spreeTormentor", "revengeMine",
            "grudgeMine" }) do
        local cell = Find(key)
        local menu = menuOf(cell)
        eq(#menu, 3, key)
        -- what they are, never where they stand: each is moved on its own ("'by the letter icon' blir jo ikke
        -- riktig siden de kan flyttes på", the owner, 2026-11-22)
        eq(menu[1][1] .. "/" .. menu[2][1] .. "/" .. menu[3][1], "Splash: big/Toast: small/Off", key)
        for i, want in ipairs({ "splash", "toast", "off" }) do
            menu[i][3]()
            eq(GK.db[key], want, key)
            eq(menu[i][2](), true, key .. " shows it chosen")
            eq(cell.text(), ({ "Splash", "Toast", "Off" })[i], key .. " on the page")
        end
    end
    for _, key in ipairs({ "spreeGuild", "rankGuild", "orderDone", "revengeGuild", "spreeEndedGuild",
            "spreeTormentorGuild" }) do
        local box = Find(key)
        eq(box.kind, "check", key .. ": a box, no splash to pick")
        box.set(true)
        eq(GK.db[key], "toast", key)
        eq(box.get(), true, key)
        box.set(false)
        eq(GK.db[key], "off", key)
        eq(box.get(), false, key)
    end
    local from = Find("spreeGuildFrom")
    eq(from.text(), "10 kills and up", "the Big moments out of the box")
    eq(from.enabled(), false, "Off: no threshold to set")
    GK.db.spreeGuild = "toast"
    eq(from.enabled(), true, "shown: from how many")
    entryOf(from, "Only 25, 50 and 100")[3]()
    eq(GK.db.spreeGuild .. "/" .. tostring(GK.db.spreeGuildFrom), "toast/round", "the threshold alone")
    Find("spreeGuild").set(false)
    eq(tostring(GK.db.spreeGuildFrom), "round", "Off leaves the threshold as it was")
    local titles = Find("rankGuildFrom")
    eq(titles.text(), "Avenger and up", "the Big moments out of the box")
    entryOf(titles, "Every title")[3]()
    eq(GK.db.rankGuildFrom, 0)
    -- when, and for how long
    for _, key in ipairs({ "announceWhenMine", "announceWhenGuild" }) do
        local cell = Find(key)
        local menu = menuOf(cell)
        eq(#menu, 4, key)
        eq(menu[3][1], "Not in combat in a dungeon or raid")
        for i, want in ipairs({ "always", "noCombat", "noCombatInInstance", "noInstance" }) do
            menu[i][3]()
            eq(GK.db[key], want, key)
            eq(menu[i][2](), true, key .. " shows it chosen")
        end
        eq(cell.text(), "Not in dungeons", "short on the page")
    end
    local seconds = Find("announceTime")
    eq(seconds.text(), "7 seconds", "seven seconds until another is picked")
    local times = menuOf(seconds)
    eq(#times, 5)
    eq(times[3][1], "7 seconds (splash 3.5)")
    times[5][3]()
    eq(GK.db.announceTime, 15, "picked: the seconds, as a number")
    eq(seconds.text(), "15 seconds")
end)

test("settings: each warning on screen, a chat line or off; an older file's true is the row's own way", function()
    local GK, _, Find = bootSettings()
    for key, own in pairs({ alertNear = "screen", watchNearby = "chat", watchGroup = "screen", kudosGroup = "chat" }) do
        local cell, ch = Find(key)
        eq(ch.name, "Warnings", key)
        local entries = menuOf(cell)
        eq(entries[1][1] .. "/" .. entries[2][1] .. "/" .. entries[3][1], "On screen/Chat line/Off", key)
        GK.db[key] = true
        eq(cell.get(), own, key .. ": true from an older file is its own way")
        GK.db[key] = false
        eq(cell.get(), "off", key .. ": false is off")
        entries[2][3]()
        eq(GK.db[key], "chat", key)
        eq(cell.get(), "chat")
    end
end)

-- The owner's first look in game (2026-11-22): "test for alle sammen er ikke gøy. ødelegger surprisen. og for de
-- vanlige sprees la oss bare ha sound on/off i guess? for nå kan de jo endre alt og teste alt og se alt."
test("settings: no surprise given away - no Test, no page of the spree's steps, none of their names", function()
    local GK, chapters = bootSettings()
    for _, ch in ipairs(chapters) do
        for _, r in ipairs(ch.rows) do
            local help = r.help
            if type(help) == "function" then help = help() end
            local words = { r.label or "", help or "", r.text or "" }
            if r.cell then
                for _, o in ipairs(r.cell.choices()) do words[#words + 1] = o[2] .. " " .. (o.tip or "") end
            end
            for _, side in ipairs({ r.left or false, r.right or false }) do
                if side then words[#words + 1] = side.label .. " " .. (side.help or "") end
            end
            for _, p in ipairs(r.parts or {}) do
                assert(p.kind ~= "button", ch.name .. ": a button on a row")
                if p.text then words[#words + 1] = p.text end
                if p.cell then
                    for _, o in ipairs(p.cell.choices()) do words[#words + 1] = o[2] end
                end
            end
            local all = table.concat(words, " | ")
            for _, t in ipairs(GK.SPREE_TIERS) do
                assert(not all:find(t.name, 1, true), ("%s: gives away %s"):format(ch.name, t.name))
            end
        end
    end
end)

test("settings: a sound's menu has a title over each kind, and other addons' sounds in a menu of their own", function()
    local GK, _, Find = bootSettings()
    function GK.SoundChoices()
        return { { "off", "None" }, { "game:1", "A horn", group = "Horns" }, { "game:2", "Another", group = "Horns" },
            { "lsm:x", "Pack: X", group = "Other addons", sub = true } }
    end
    local seen = {}
    local function Menu(name)
        local m = {}
        function m:CreateRadio(words) seen[#seen + 1] = name .. ":" .. words end
        function m:CreateTitle(words) seen[#seen + 1] = name .. ":# " .. words end
        function m:CreateButton(words)
            seen[#seen + 1] = name .. ":> " .. words
            return Menu("sub")
        end
        return m
    end
    Find("near").fill(Menu("top"))
    eq(table.concat(seen, ", "), "top:None, top:# Horns, top:A horn, top:Another, top:> Other addons, sub:Pack: X")
end)

-- "i dropdown burde det være preview knapp for lydene så man ikke må åpne og lukke dropdown hver gang" (the owner,
-- 2026-11-22): a radio row closes its menu when picked, so hearing one is a button of its own on the row.
test("settings: a play button on each sound's row hears it, picks nothing and shuts nothing", function()
    local GK, _, Find = bootSettings()
    local heard, done, rows, shown = {}, 0, {}, nil
    function GK.PreviewSound(key) heard[#heard + 1] = key end
    local function Region()
        local o = {}
        function o:SetPoint(point) self.point = point end
        function o:SetScript(name, fn) self[name] = fn end
        function o:SetAtlas(name) self.atlas = name end
        function o:SetAlpha() end
        function o:SetSize() end
        return o
    end
    local savedTemplates = _G.MenuTemplates
    _G.MenuTemplates = { AttachBasicButton = function()
        shown.button = Region()
        return shown.button
    end }
    local function Menu()
        local m = {}
        function m:CreateTitle() end
        function m:CreateButton() return Menu() end
        function m:CreateRadio(words)
            local d = { words = words }
            function d:AddInitializer(fn) self.init = fn end
            rows[#rows + 1] = d
            return d
        end
        return m
    end
    local cell = Find("near")
    local before = cell.get()
    cell.fill(Menu(), function() done = done + 1 end)
    local buttons, horn = 0, nil
    for _, d in ipairs(rows) do
        if d.words == "None" then eq(d.init, nil, "None has nothing to hear") else
            assert(d.init, d.words .. ": no play button")
            shown = { leftTexture1 = { GetWidth = function() return 16 end },
                fontString = { GetWidth = function() return #d.words * 7 end } }
            function shown.AttachTexture()
                shown.icon = Region()
                return shown.icon
            end
            local w, h = d.init(shown)
            eq(shown.icon.atlas, "common-dropdown-icon-play", d.words)
            eq(shown.button.point, "RIGHT", d.words)
            assert(w - 24 >= 16 + #d.words * 7, d.words .. ": the button stands on the words")
            eq(h, 20)
            buttons = buttons + 1
            if d.words == "Horde war horn" then horn = shown.button end
        end
    end
    _G.MenuTemplates = savedTemplates
    assert(buttons >= 31, "a button on each: " .. buttons)
    horn.OnClick()
    eq(heard[1], "game:569112", "heard")
    eq(cell.get(), before, "nothing picked")
    eq(done, 0, "the page left as it was")
    -- every other menu is plain
    rows = {}
    Find("spreeMine").fill(Menu())
    for _, d in ipairs(rows) do eq(d.init, nil, d.words .. ": no sound, no button") end
end)

-- "hvis du unchecker 'Play sounds' bør alle checkboxes til alle forskjellige notifications bli skrudd av men også
-- låse/grey out" (the owner, 2026-11-22), and "presets.. fjerne eller?"
test("settings: a page's Play sounds locks its own boxes and keeps their picks; no presets", function()
    local GK, chapters, Find = bootSettings()
    for _, p in ipairs({ { "mineSounds", "revengeSound", "orderSoundGuild" },
            { "guildSounds", "orderSoundGuild", "revengeSound" }, { "warnSounds", "near", "revengeSound" } }) do
        local master, own, other = Find(p[1]), Find(p[2]), Find(p[3])
        eq(own.enabled(), true, p[2] .. ": live")
        master.set(false)
        eq(own.enabled(), false, p[2] .. ": locked with its page's Play sounds")
        eq(other.enabled(), true, p[3] .. ": another page's is live")
        master.set(true)
        eq(own.enabled(), true, p[2] .. ": live again")
    end
    Find("revengeSound").set(false)
    Find("mineSounds").set(false)
    Find("mineSounds").set(true)
    eq(GK.db.revengeSound, false, "a box off stays off through the master")
    eq(GK.db.orderSound, true, "and one on comes back on")
    GK.db.orderMine = "off"
    eq(Find("orderSound").enabled(), false, "what doesn't show has no sound to set")
    for _, ch in ipairs(chapters) do
        for _, r in ipairs(ch.rows) do assert(r.label ~= "Preset", ch.name .. ": a preset") end
    end
    eq(GK.NotifyPreset, nil, "no preset to ask for")
end)

test("settings: yours and a guildie's go apart once, with what was off before still off", function()
    local GK = boot({ me = ME, db = { share = true, notifyV2 = true, shotsOff = true, sound = false,
        spreeSound = false, revengeGuild = "splash", revengeMine = "splash" } })
    eq(GK.db.revengeGuild, "toast", "a guildie's splash: a toast")
    eq(GK.db.revengeMine, "splash", "yours stays")
    eq(tostring(GK.db.mineSounds) .. "/" .. tostring(GK.db.guildSounds) .. "/" .. tostring(GK.db.warnSounds),
        "false/false/false", "Sounds was off: each page's starts off")
    eq(GK.db.spreeSoundGuild, false, "one box was both sides': off on a guildie's as well")
    eq(GK.db.rankSoundGuild, true, "one that was on stays on")
    GK = boot({ me = ME, db = { share = true, notifyV2 = true, shotsOff = true, soundSplit = true, sound = false,
        spreeSound = false, revengeMine = "toast" } })
    eq(GK.db.mineSounds, true, "once: the ledger's sounds off after it leave the pages' alone")
    eq(GK.db.spreeSoundGuild, true, "once: your box is not a guildie's after it")
    GK = boot({ me = ME })
    eq(tostring(GK.db.mineSounds) .. "/" .. tostring(GK.db.warnSounds), "true/true", "a new install: on")
end)

-- Revenge came on 2026-11-20. A file from before it: a streamer's toasts stay toasts, where the default would have
-- put a splash on their screen, and who had everything from guildies gets their revenges too.
test("settings: an older file gets Revenge as its sprees are, a guildie's only where it had everything", function()
    local GK = bootSettings()
    local all = { spreeMine = "splash", rankMine = "splash", orderMine = "splash", spreeEnded = "toast",
        spreeTormentor = "toast", spreeGuild = "toast", spreeGuildFrom = 3, rankGuild = "toast", rankGuildFrom = 0,
        orderDone = "toast", spreeEndedGuild = "toast", spreeTormentorGuild = "toast", guildSounds = true }
    GK.MoveRevenge(all)
    eq(all.revengeMine .. "/" .. all.revengeGuild, "splash/toast", "had everything")
    local quiet = { spreeMine = "toast", spreeGuild = "off", guildSounds = false }
    GK.MoveRevenge(quiet)
    eq(quiet.revengeMine .. "/" .. quiet.revengeGuild, "toast/off", "a streamer's")
    local big = { spreeMine = "splash", spreeGuild = "toast", spreeGuildFrom = 10 }
    GK.MoveRevenge(big)
    eq(big.revengeMine .. "/" .. big.revengeGuild, "splash/off", "the big moments")
    local mix = { spreeMine = "off", spreeGuild = "toast", spreeGuildFrom = 7 }
    GK.MoveRevenge(mix)
    eq(mix.revengeMine .. "/" .. mix.revengeGuild, "off/off", "a mix of its own: yours as your sprees, theirs off")
    local kept = { revengeMine = "toast", revengeGuild = "toast" }
    GK.MoveRevenge(kept)
    eq(kept.revengeGuild, "toast", "a file that has them keeps them")
    GK.MoveRevenge(nil)
end)

test("settings: an older file moves once - titles by what the sprees said, an Off kept, a guildie's at the Big moments", function()
    local GK = boot({ me = ME, db = { share = true, spreeMine = "toast", spreeGuild = "off", orderDone = "off",
        spreeEnded = "off", spreeTormentor = "toast" } })
    eq(GK.db.rankMine, "toast", "your titles as your sprees were")
    eq(GK.db.rankGuild, "off", "a guildie's titles as their sprees were")
    eq(GK.db.orderMine, "off", "Off turned yours off too: kept")
    eq(GK.db.spreeEndedGuild, "off", "one setting for both: a guildie's keeps the Off")
    eq(GK.db.spreeTormentorGuild, "toast", "not off: the Big moments")
    eq(GK.db.spreeGuildFrom, 10)
    eq(GK.db.notifyV2, true, "moved")
    GK = boot({ me = ME, db = { share = true, notifyV2 = true, spreeGuild = "off", rankGuild = "toast" } })
    eq(GK.db.rankGuild, "toast", "moved once: a pick made after it is kept")
end)

-- The page holds GK.SETTINGS_ROOM under its heading (Options.lua: host), 570 across: a chapter taller runs
-- past the frame, and two controls on a line must not meet (a dropdown's art reaches 8 past it each side).
test("settings: no chapter is taller than its page, no line's controls meet, and no words are cut", function()
    local GK, chapters = bootSettings()
    for _, ch in ipairs(chapters) do
        local tall = 0
        for _, r in ipairs(ch.rows) do
            tall = tall + GK.SettingsRowHeight(r)
            -- as wide as the game draws them, not our offline font: "Show them" is nine letters and was "Show the..."
            -- in its 76 (the owner's screenshot, 2026-11-22). 8.8 a letter at 13, 6.9 at a dropdown's 12.
            local first = r.parts and r.parts[1]
            if first and r.label then
                assert(#r.label * 8.8 <= first.x - 16, ("%s: %q would be cut"):format(ch.name, r.label))
            end
            local edge
            for _, p in ipairs(r.parts or {}) do
                if p.cell and p.w then
                    local words = p.cell.text()
                    assert(#words * 6.9 <= p.w - 33, ("%s: %q would be cut in its dropdown"):format(ch.name, words))
                end
                assert(not edge or p.x >= edge + 8, ("%s, %s: two controls meet"):format(ch.name, r.label))
                if p.w then edge = p.x + p.w else edge = nil end
            end
            assert(not edge or edge <= 570, ("%s, %s: past the page"):format(ch.name, tostring(r.label)))
        end
        assert(tall <= GK.SETTINGS_ROOM, ("%s: its rows are %d tall, the page %d"):format(ch.name, tall, GK.SETTINGS_ROOM))
    end
end)

-- FRIZQT__.TTF's advance per character in pixels at 11, 12 and 13, from the space (32) to "~" (126), read from the font
-- with PIL (2026-12-02): per character they sum to a whole line's width exactly. The game draws FRIZQT about 11% wider
-- than that (the shared brief: an offline render against the owner's screenshots), so a text is held to its room at that.
local FRIZ = {
    [11] = { 3,5,7,7,7,9,9,5,4,4,7,7,3,4,3,5,7,7,7,7,7,7,7,7,7,7,3,3,7,7,7,6,10,8,7,8,8,6,5,9,8,3,3,7,6,11,9,10,7,10,6,7,6,8,7,11,8,7,7,4,4,4,6,6,6,6,7,6,7,7,4,8,7,3,3,6,3,11,7,8,7,7,4,6,4,7,6,9,6,6,6,4,6,4,8 },
    [12] = { 3,5,8,8,7,10,10,5,4,4,9,8,3,5,3,5,8,8,8,8,8,8,8,8,8,8,3,3,7,8,7,6,10,9,8,9,9,6,5,10,9,3,3,8,6,12,9,11,7,11,7,7,7,8,8,12,9,7,8,4,4,4,6,6,6,7,7,7,8,7,4,9,7,3,3,6,3,11,7,8,8,8,4,6,4,7,7,10,7,7,6,4,7,4,8 },
    [13] = { 3,5,9,8,8,10,11,5,4,5,9,8,3,5,3,6,8,8,8,8,8,8,8,8,8,8,3,3,8,8,8,7,12,10,9,9,10,8,7,10,10,4,3,9,8,13,11,12,8,12,9,8,7,10,9,13,9,9,9,5,5,4,7,7,7,7,8,7,8,8,4,9,7,3,3,7,3,11,7,9,8,8,4,7,5,7,7,11,7,7,7,4,7,4,9 },
}
local GAME_WIDER = 1.11

--- How wide the game draws s in FRIZQT at that size; a byte past ASCII as wide as the widest letter.
local function Wide(s, size)
    local t, w = FRIZ[size], 0
    for i = 1, #s do w = w + (t[s:byte(i) - 31] or t[46]) end
    return w * GAME_WIDER
end

--- How many lines s wraps to in a room that wide, a word at a time as the game wraps it.
local function Lines(s, size, room)
    local n, line = 1, nil
    for word in s:gmatch("%S+") do
        local try = line and (line .. " " .. word) or word
        if line and Wide(try, size) > room then n, line = n + 1, word else line = try end
    end
    return n
end

-- Words are cut where the game draws them (Options.lua): a help line is one line, cut with "..." past its room, a note
-- has 40 for two lines, a Quick setup choice's words two lines of 280 beside the dropdown, and a page's intro one line.
-- The Public board's help ran to 636 of its 526, cut even before the game widens it; One Death Note's help and Their
-- notes' were cut as the game draws them (found 2026-12-02). Every text is read as the page starts.
test("settings: every help fits its line, every note and choice its two lines, every intro its one", function()
    local _, chapters = bootSettings()
    local cut, looked = {}, 0
    local function Fits(ch, what, s, size, room, lines)
        if type(s) == "function" then s = s() end
        if type(s) ~= "string" or s == "" then return end
        looked = looked + 1
        local n = lines == 1 and (Wide(s, size) <= room and 1 or 2) or Lines(s, size, room)
        if n > lines then
            cut[#cut + 1] = ("%s, %s: %q is %d wide, past %d line(s) of %d"):format(ch.name, tostring(what), s,
                math.floor(Wide(s, size)), lines, room)
        end
    end
    for _, ch in ipairs(chapters) do
        Fits(ch, "intro", ch.intro, 12, 570 - 12, 1)
        for _, r in ipairs(ch.rows) do
            if r.kind == "note" then
                Fits(ch, "a note", r.text, 12, 570 - 20, 2)
            elseif r.kind == "check" then
                local room = 570 - (r.child and 30 or 0) - 44           -- TickBox: its words from 40, to 4 short of its end
                Fits(ch, r.label, r.label, 13, room, 1)
                Fits(ch, r.label, r.help, 11, room, 1)
            elseif r.kind == "line" then
                Fits(ch, r.label, r.help, 11, 570 - 20, 1)
            elseif r.kind == "hidden" or r.kind == "button" then          -- its help, or with nobody hidden how to hide
                Fits(ch, r.label, r.help, 11, 570 - 20, 1)
                Fits(ch, r.label, r.empty, 11, 570 - 20, 1)
                Fits(ch, r.button, r.button, 13, 190 - 24, 1)             -- its button: 190 wide, its words inside
            elseif r.kind == "beta" then                                  -- BetaRow: two lines in the frame, 4 narrower
                Fits(ch, r.label, r.text, 11, 570 - 4 - 20, 2)
            elseif r.kind == "choice" then
                Fits(ch, "a choice", r.says, 12, 570 - 280 - 10, 2)
            elseif r.kind == "pair" then                                  -- PairRow: the left box 276 wide, the right 290
                Fits(ch, r.left.label, r.left.help, 11, 280 - 4 - 44, 1)
                if r.right then Fits(ch, r.right.label, r.right.help, 11, 570 - 280 - 44, 1) end
            end
        end
    end
    assert(#cut == 0, table.concat(cut, "\n"))
    assert(looked > 60, "only " .. looked .. " texts looked at")
end)

-- Search (Options.lua, GK.SearchSettings): a row found by its words lands on its own chapter and row.
test("settings search: every named row is found by its label, on its own page", function()
    local GK, chapters = bootSettings()
    local seen = 0
    for ci, ch in ipairs(chapters) do
        for ri, r in ipairs(ch.rows) do
            local labels = r.kind == "pair" and { r.left.label, r.right and r.right.label or nil }
                or ((r.kind == "check" or r.kind == "line" or r.kind == "fact") and r.label ~= "" and { r.label }) or {}
            for _, label in ipairs(labels) do
                local found
                for _, h in ipairs(GK.SearchSettings(label, chapters)) do
                    if h.chapter == ci and h.row == ri and h.label == label then found = true end
                end
                assert(found, ("%s: %q is not found by its own words"):format(ch.name, label))
                seen = seen + 1
            end
        end
    end
    assert(seen > 40, "only " .. seen .. " rows looked at")
end)

test("settings search: help and a dropdown's words find a row, every word must match, a name comes first", function()
    local GK, chapters = bootSettings()
    local function first(text) local h = GK.SearchSettings(text, chapters)[1] return h and h.label end
    -- in the help alone ("A medal for each tag")
    eq(first("medal"), "Mark over Shame and Kudos players")
    -- in a dropdown's choices alone: "Not in combat in a dungeon or raid"
    local dungeon = {}
    for _, h in ipairs(GK.SearchSettings("dungeon", chapters)) do dungeon[h.label] = true end
    assert(dungeon["Show my notifications"] and dungeon["Show guildie notifications"], "the When dropdowns")
    -- each word, anywhere in it
    eq(first("shame group"), "A Shame player joins my group")
    -- a page's own name before rows that only say it
    local warnings = GK.SearchSettings("warnings", chapters)[1]
    eq(warnings.page, true)
    eq(warnings.label, "Warnings")
    eq(warnings.path, "Notifications")
    -- each row says where it lives, as the menu shows it
    eq(GK.SearchSettings("medal", chapters)[1].path, "General > Nameplates & map")
    eq(GK.SearchSettings("what you see", chapters)[1].path, "Quick setup")
    -- Quick setup's dropdowns, by the heading over them
    eq(first("what you share"), "What you share")
    -- nothing typed, nothing found; and what a pattern means is only words here
    eq(#GK.SearchSettings("   ", chapters), 0)
    eq(#GK.SearchSettings("%(", chapters), 0)
    eq(#GK.SearchSettings("zzqx", chapters), 0)
end)

test("settings search: a sound's menu is not searched, and the results fit the page", function()
    local GK, chapters = bootSettings()
    function GK.SoundChoices() return { { "pack:x", "Zorblax Horn" } } end
    eq(#GK.SearchSettings("zorblax", chapters), 0)
    assert(GK.SEARCH_SHOWN * GK.SEARCH_ROW + 24 <= GK.SETTINGS_ROOM, "the results run past the page")
end)

test("settings: a sound to pick for the warnings alone; what is a splash or toast has a box", function()
    local GK, chapters, Find = bootSettings()
    local played = {}
    function GK.PlayChoice(key) played[#played + 1] = key return true end
    local menus = {}
    for _, ch in ipairs(chapters) do
        for _, r in ipairs(ch.rows) do
            for _, p in ipairs(r.parts or {}) do
                if p.cell and p.cell.preview then menus[#menus + 1] = ch.name .. ":" .. p.cell.key end
            end
        end
    end
    eq(table.concat(menus, ", "), "Warnings:near, Warnings:shame, Warnings:target", "the sounds to pick")
    for _, key in ipairs({ "spreeSound", "rankSound", "orderSound", "revengeSound", "grudgeSound", "endedSound",
            "tormentorSound" }) do
        local box = Find(key)
        eq(box.kind, "check", key .. ": a box")
        eq(box.get(), true, key .. ": on to begin with")
        box.set(false)
        eq(GK.db[key], false, key)
    end
    local function Voices(row)
        local n = 0
        for _, e in ipairs(menuOf(row)) do
            if e[1]:find("^Voice: ") then n = n + 1 end
        end
        return n
    end
    eq(Voices(Find("near")), 0, "a target near: none")
    eq(Voices(Find("shame")), 0, "a Shame player: none")
    -- picking one keeps it and plays it
    local near = Find("near")
    local horn
    for _, e in ipairs(menuOf(near)) do
        if e[1] == "Horde war horn" then horn = e end
    end
    assert(horn, "the Horde war horn is on the list")
    horn[3]()
    eq(GK.db.nearSound, "game:569112")
    eq(played[#played], "game:569112", "you hear what you chose")
    eq(horn[2](), true, "and it shows as chosen")
end)

-- ---------------------------------------------------------------------------
-- Spree effects (Effects.lua): which one a splash plays, and the helpers they are drawn with
-- ---------------------------------------------------------------------------
test("effects: each tier its own, Butcher's blood bloom, Reaper the scythe whatever a file says", function()
    local GK = bootAnnounce()
    eq(GK.SpreeEffect("spree", "bloodied", 3, GK.db), "bloodied_drops")
    eq(GK.SpreeEffect("spree", "merciless", 5, GK.db), "merciless_cross")
    eq(GK.SpreeEffect("spree", "butcher", 7, GK.db), "butcher_bloom")
    eq(GK.SpreeEffect("spree", "reaper", 10, GK.db), "reaper_scythe")
    eq(GK.SpreeEffect("spree", "reaper", 10, { reaperEffect = "smoke" }), "reaper_scythe",
        "no setting: 'kan vi ikke bare ha scythe for reaper og ikke smoke' (the owner, 2026-11-22)")
end)

test("Reaper's splash: the choice is gone from the saved file", function()
    local GK = boot({ me = ME, db = { share = true, reaperEffect = "smoke", reaperScythe = true } })
    eq(GK.db.reaperEffect, nil, "no pick left")
    eq(GK.db.reaperScythe, nil, "...nor its move's mark")
end)

-- "screenshots av by default btw" (the owner, 2026-11-22). The default was off since 1.1.0, but the betas' "on"
-- was written into every saved file and nothing tells it from a pick: each account is moved once.
test("screenshots: off by default, an older account's moved off once, then it keeps its pick", function()
    local GK = boot({ me = ME })
    eq(tostring(GK.db.shotFulfil) .. "/" .. tostring(GK.db.shotEveryKill), "false/false", "a new install")
    GK = boot({ me = ME, db = { share = true, shotFulfil = true } })
    eq(GK.db.shotFulfil, false, "the betas' default, written in: off")
    GK = boot({ me = ME, db = { share = true, shotFulfil = true, shotsOff = true } })
    eq(GK.db.shotFulfil, true, "ticked after that: kept")
    GK = boot({ me = ME, db = { share = true, shotsOff = true } })
    eq(GK.db.shotFulfil, false, "the default itself, where the move is done: off")
end)

-- "war horn for kill order near og alliance bell for shame player joins? og reset det for alle nå med nye patchen"
-- (the owner, 2026-11-23): the defaults, and every account moved to them once, which keeps its pick after that.
test("warning sounds: War horn rush and the Alliance bell, every account moved to them once", function()
    local GK = boot({ me = ME })
    eq(GK.db.nearSound .. "/" .. GK.db.shameSound, "call:horn_rush/game:566564", "a new install")
    eq(GK.ShameSoundKey(), "game:566564", "the bell for a Shame player")
    GK = boot({ me = ME, db = { share = true, nearSound = "game:569112", shameSound = "auto" } })
    eq(GK.db.nearSound .. "/" .. GK.db.shameSound, "call:horn_rush/game:566564", "an older account: moved")
    eq(GK.db.sounds112, true, "...once")
    GK = boot({ me = ME, db = { share = true, sounds112 = true, nearSound = "game:569112", shameSound = "off" } })
    eq(GK.db.nearSound .. "/" .. GK.db.shameSound, "game:569112/off", "picked after that: kept")
end)

-- Mode's halves apart (2026-11-24): what you share is still db.mode, what you see is the rows (Quick setup). Streamer
-- and Private told nothing of a guildie's until then: such an account has the guildies' toasts and the kill order
-- letters turned off once. The right-click menu's one box off is every line off.
test("What you see and share: Standard to begin with; Streamer, Private and a menu that was off moved once", function()
    local GK = boot({ me = ME })
    eq(GK.SeeChoice(), "standard", "a new install: Standard")
    eq(GK.MenuAny() and GK.MenuLine("menuShame") and GK.MenuLine("menuGuild"), true, "...every menu line on")
    eq(GK.db.unitMenu, nil, "...and no one box for the menu")
    for _, mode in ipairs({ "streamer", "private" }) do
        GK = boot({ me = ME, db = { share = true, mode = mode, spreeGuild = "toast", orderDone = "toast", letters = true } })
        eq(GK.db.mode, mode, mode .. ": what you share kept")
        eq(GK.db.spreeGuild .. "/" .. GK.db.orderDone .. "/" .. tostring(GK.db.letters), "off/off/false",
            mode .. ": the guildies' toasts and the kill order letters off")
        eq(GK.SeeChoice(), "mine", mode .. ": Only mine")
        eq(GK.db.modesSplit, true, mode .. ": once")
    end
    GK = boot({ me = ME, db = { share = true, mode = "streamer", modesSplit = true, spreeGuild = "toast", letters = true } })
    eq(GK.db.spreeGuild .. "/" .. tostring(GK.db.letters), "toast/true", "picked after the move: kept")
    GK = boot({ me = ME, db = { share = true, mode = "normal", spreeGuild = "toast", letters = true } })
    eq(GK.db.spreeGuild .. "/" .. tostring(GK.db.letters), "toast/true", "Normal: nothing moved")
    GK = boot({ me = ME, db = { share = true, unitMenu = false } })
    for _, key in ipairs(GK.MENU_LINES) do eq(GK.db[key], false, "the menu was off: " .. key) end
    eq(GK.MenuAny(), false, "...so nothing is added to it")
    eq(GK.db.unitMenu, nil, "...and the one box gone")
    GK = boot({ me = ME, db = { share = true, unitMenu = true } })
    eq(GK.MenuAny() and GK.MenuLine("menuNotes"), true, "the menu was on: every line on")
    -- a choice and its rows
    eq(GK.SetSee("orders"), true, "Kill orders set")
    eq(GK.SeeChoice(), "orders", "...and matched")
    eq(GK.db.orderDone .. "/" .. GK.db.spreeGuild .. "/" .. GK.db.spreeMine, "toast/off/splash", "Kill orders' rows")
    GK.db.alertNear = true                   -- an older file's true is the row's own way, on screen
    eq(GK.SeeChoice(), "orders", "a warning's old true counts as on screen")
    GK.db.spreeMine = "toast"
    eq(GK.SeeChoice(), "custom", "a row changed: Custom")
    eq(GK.SetSee("nope"), false, "no such choice")
end)

test("effects: Grudgebound's crown at 15, the number on every 5 after it, the hundred at 100", function()
    local GK = bootAnnounce()
    eq(GK.SpreeEffect("spree", "grudgebound", 15, GK.db), "grudgebound_crown")
    eq(GK.SpreeEffect("spree", "grudgebound", 20, GK.db), "grudgebound_repeat")
    eq(GK.SpreeEffect("spree", "grudgebound", 95, GK.db), "grudgebound_repeat")
    eq(GK.SpreeEffect("spree", "grudgebound", 100, GK.db), "hundred")
    eq(GK.SpreeEffect("spree", "grudgebound", 105, GK.db), "grudgebound_repeat", "the hundred once")
end)

test("effects: a spree ended shatters, a tormentor put down is stamped paid, a kill order has none", function()
    local GK = bootAnnounce()
    eq(GK.SpreeEffect("ended", nil, 5, GK.db), "ended_shatter")
    eq(GK.SpreeEffect("tormentor", nil, 4, GK.db), "debt_paid")
    eq(GK.SpreeEffect("order", nil, nil, GK.db), nil)
end)

test("effects: a splash with an effect holds from when its seal lands, not from when it shows", function()
    local GK, LIB, A = bootAnnounce()
    GK.FX.test_late = { land = 1 }
    GK.SpreeEffect = function() return "test_late" end
    LIB.Fire("GK_SPREE", ME, 3, "Bloodied", true, "bloodied")
    local splash = _G.GrudgekeeperSplash or A.frames[1]
    eq(splash.hold, 1 + GK.db.announceTime / 2)
end)

test("effects: every one plays from start to fade without an error, twice in a row", function()
    local GK, LIB, A = bootAnnounce()
    local names = {}
    for name in pairs(GK.FX) do names[#names + 1] = name end
    table.sort(names)
    assert(#names >= 9, "every effect is registered: " .. #names)
    for _, name in ipairs(names) do
        for _ = 1, 2 do
            GK.SpreeEffect = function() return name end
            GK.AnnounceSample("20")
            local splash = A.frames[1]
            eq(splash.fx, GK.FX[name], name)
            for step = 0, 50 do splash.OnUpdate(splash, step == 0 and 0 or 0.1) end
        end
    end
end)

test("effects: cues play once each, in order, as the splash's age passes them, and not with sound off", function()
    local GK, LIB, A = bootAnnounce()
    GK.FX.test_cues = { land = 0, voice = 0.5, cues = { { 0, "a" }, { 0.3, "b" }, { 0.3, "c" }, { 1, "d" } } }
    GK.SpreeEffect = function() return "test_cues" end
    local function played() return table.concat(A.played, " ") end
    LIB.Fire("GK_SPREE", ME, 3, "Bloodied", true, "bloodied")
    local splash = A.frames[1]
    eq(played(), "", "nothing before the first frame, the voice included")
    splash.OnUpdate(splash, 0.2)
    eq(played(), "a")
    splash.OnUpdate(splash, 0.2)
    eq(played(), "a b c", "two at the same time, in the order written")
    splash.OnUpdate(splash, 0.2)
    eq(played(), "a b c voice_bloodied", "the voice at its own time, not when the splash showed")
    splash.OnUpdate(splash, 0.2)
    eq(played(), "a b c voice_bloodied", "not yet d")
    splash.OnUpdate(splash, 0.5)
    splash.OnUpdate(splash, 0.5)
    eq(played(), "a b c voice_bloodied d", "each once")
    -- the next announcement on the same frame starts them over
    W.advance(10)
    LIB.Fire("GK_SPREE", ME, 3, "Bloodied", true, "bloodied")
    eq(A.frames[1], splash)
    splash.OnUpdate(splash, 0.2)
    eq(played(), "a b c voice_bloodied d a", "again from the start")
    -- sound off: the cues pass by, and are not played late when it comes back on
    W.advance(10)
    GK.db.mineSounds = false
    local before = #A.played
    LIB.Fire("GK_SPREE", ME, 3, "Bloodied", true, "bloodied")
    for _ = 1, 8 do splash.OnUpdate(splash, 0.2) end
    eq(#A.played, before, "sound off mutes the cues and the voice")
    GK.db.mineSounds = true
    splash.OnUpdate(splash, 0.2)
    eq(#A.played, before, "and they are not played late")
end)

test("effects: a toast's cues play by its age; the count's come only with the count", function()
    local GK, LIB, A = bootAnnounce()
    GK.db.spreeMine = "toast"
    local function toastOf() for _, f in ipairs(A.frames) do if f.age == 0 then return f end end end
    LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher")
    local toast = toastOf()
    eq(A.played[1], "voice_butcher", "a toast says its line at once")
    toast.OnUpdate(toast, 0.1)
    toast.OnUpdate(toast, 0.4)
    eq(table.concat(A.played, " "), "voice_butcher whoosh_50 stamp")
    toast.OnUpdate(toast, 1)
    eq(#A.played, 3, "no count, no more")
    for _ = 1, 50 do toast.OnUpdate(toast, 0.1) end     -- back to the pool
    A.played = {}
    LIB.Fire("GK_SPREE", ME, 20, "Grudgebound", true, "grudgebound")
    toast = toastOf()
    eq(toast.cueN, 1, "a pooled toast starts its cues over")
    toast.OnUpdate(toast, 1)
    eq(table.concat(A.played, " "), "voice_grudgebound whoosh_50 stamp whoosh_50 clang_60")
end)

test("effects: every cue and the voice time of every effect is in order and names a file in Media/sfx or the game's", function()
    local GK = bootAnnounce()
    -- the game's own files a cue may name, by FileDataID: each read from Forever 71037's soundkitentry and played in
    -- the effect lab (round 8, 2026-11-21). A number not here is a typo the client would play as silence.
    local GAME = { [838830] = true, [930444] = true, [566027] = true, [568874] = true, [567084] = true,
        [1036058] = true, [1305195] = true, [1267929] = true, [1345549] = true, [567556] = true,
        [1305196] = true, [1362383] = true,
        -- the lab's round 10 and the owner's new picks (2026-11-23): Backstab, a big whoosh, a body falling, the bronze strike
        [1305792] = true, [1305191] = true, [567195] = true, [4565238] = true }
    local function check(name, fx)
        local last = 0
        for _, c in ipairs(fx.cues or {}) do
            assert(c[1] >= last, name .. ": cues are sorted by time")
            last = c[1]
            if type(c[2]) == "number" then
                assert(GAME[c[2]], name .. ": " .. c[2] .. " is not one of the game's files the lab checked")
            else
                local f = io.open("Media/sfx/" .. c[2] .. ".mp3", "rb")
                assert(f, name .. ": no Media/sfx/" .. c[2] .. ".mp3")
                f:close()
            end
        end
    end
    for name, fx in pairs(GK.FX) do check(name, fx) end
    for name, fx in pairs(GK.TOASTFX) do check(name, fx) end
end)

test("effects: a toast's own effects play from start to fade without an error, and a pooled toast starts clean", function()
    local GK, LIB, A = bootAnnounce()
    GK.db.spreeMine = "toast"
    GK.db.announceTime = 3                  -- so five seconds take a toast through its fade and back to the pool
    GK.db.grudgeMine = "toast"
    eq(GK.ToastEffect("spree", true), "spree_burn")
    -- a guildie's burns as yours does, with the count past 15 (the owner, 2026-11-26: "jeg forventet grudgeboundx20")
    eq(GK.ToastEffect("spree", false), "spree_burn", "a guildie's spree burns too")
    eq(GK.ToastEffect("tormentor", false), "debt_paid")
    -- the fourth: whether the count (x20) slams on after the seal
    local cases = {
        { "burn", "spree_burn", function() LIB.Fire("GK_SPREE", ME, 7, "Butcher", true, "butcher") end, false },
        { "burn with the count", "spree_burn", function() LIB.Fire("GK_SPREE", ME, 20, "Grudgebound", true, "grudgebound") end, true },
        { "a guildie's burn with the count", "spree_burn",
            function() LIB.Fire("GK_SPREE", KARI, 20, "Grudgebound", false, "grudgebound") end, true },
        -- a tormentor's toast is the grudge book now (FxEnded.lua's T4, 2026-11-21), found by its name first
        { "the book", "tormentor", function() LIB.Fire("GK_TORMENTOR", ME, "Gankalot", 6, true) end },
        -- a grudge evened up, not on the Death list, has no effect of its own: a pooled toast starts clean
        { "plain", nil, function() LIB.Fire("GK_GRUDGE", "Gankalot", 2, 3) end },
    }
    for round = 1, 2 do
        for _, c in ipairs(cases) do
            local before = #A.frames
            c[3]()
            local toast
            for _, f in ipairs(A.frames) do
                if f.age == 0 then toast = f end        -- the one just shown, new or from the pool
            end
            assert(toast, c[1] .. ": a toast was shown")
            eq(toast.fx, c[2] and GK.TOASTFX[c[2]], c[1])
            if c[4] ~= nil then eq(toast.burn.hasNum, c[4], c[1] .. ": the count") end
            for _ = 1, 50 do toast.OnUpdate(toast, 0.1) end
            assert(#A.frames <= 1 or round == 1 or #A.frames == before, c[1] .. ": the pool is reused")
        end
    end
end)

test("effects: the lab's coordinates - y down from the seal's centre, clockwise radians", function()
    local GK = bootAnnounce()
    local P = GK.FxKit
    local t = setmetatable({}, { __index = function(self, m)
        return function(f, ...) rawset(f, m, { ... }) end
    end })
    local splash = {}
    P.Set(splash, t, { x = 10, y = 20, w = 100, h = 50, s = 2, r = 0.5, a = 0.4 })
    eq(t.SetPoint[1], "CENTER")
    eq(t.SetPoint[4], 10)
    eq(t.SetPoint[5], -85 - 20, "the seal's centre is 85 below the splash's top; y runs down")
    eq(t.SetSize[1], 200)
    eq(t.SetSize[2], 100)
    eq(t.SetRotation[1], -0.5, "CSS turns clockwise, WoW counter-clockwise")
    eq(t.SetAlpha[1], 0.4)
    eq(P.prog(0.5, 0, 1), 0.5)
    eq(P.prog(-1, 0, 1), 0)
    eq(P.prog(3, 0, 1), 1)
    eq(P.E.outC(0.5), 1 - 0.125)
    local r1, r2 = P.rng(7), P.rng(7)
    eq(r1(), r2(), "seeded: the same cloud every time")
end)

test("Grudgekeeper loads only the parts of LibForever it uses: no YippYapp page, /yippyapp or launcher", function()
    -- Grudgekeeper is not YippYapp (DECISIONS.md). The lib's Settings.lua made a "YippYapp" page in Options and
    -- Welcome.lua a /yippyapp command for every player who installed it: "det forvirrer folk" (the owner, 2026-11-27)
    local file = assert(io.open(W.dir .. "Grudgekeeper.toc", "rb"))
    local toc = file:read("*a")
    file:close()
    local function loads(part)
        for line in toc:gmatch("[^\r\n]+") do
            if line:match("^Libs.LibForever%-1%.0." .. part .. "%.lua$") then return true end
        end
        return false
    end
    eq(loads("LibForever%-1%.0"), true, "the lib itself")
    eq(loads("Windows"), true, "GK.RegisterWindow and RegisterPopup live there")
    for _, part in ipairs({ "Launcher", "Minimap", "Welcome", "Settings", "SelfTest" }) do
        eq(loads(part), false, part .. ".lua is YippYapp's")
    end
end)

test("the AddOn list files Grudgekeeper under PvP, and never under YippYapp", function()
    -- the game groups the list by ## Category; ## X-Category is only read by CurseForge (the owner, 2026-11-27:
    -- "legg til Category: PvP også", after a player saw Grudgekeeper with no group at all)
    local file = assert(io.open(W.dir .. "Grudgekeeper.toc", "rb"))
    local toc = file:read("*a")
    file:close()
    eq(toc:match("## Category: ([^\r\n]+)"), "PvP")
    local _, n = toc:gsub("## Category:", "")
    eq(n, 1, "one group only, and never YippYapp: Grudgekeeper is not a YippYapp addon (DECISIONS.md)")
end)

-- ---------------------------------------------------------------------------
-- Alt sync: the roster, each character's copy of its grudges, removal notes, the nudge (Core/Alts.lua)
-- ---------------------------------------------------------------------------
-- One account, many characters: a boot hands its saved tables on to the next.
local function altBoot(name, prev, faction, guid) -- prev: { db = the account's, char = this character's, if it played }
    local GK = boot({ me = name .. "-Realm", faction = faction, db = prev and prev.db, char = prev and prev.char,
        guid = guid })
    -- Sightings.lua holds the Death Note (TrackedList, JoinDeathNote); the mock does not load it. Its login step
    -- (StartSightings) is stubbed, so the one line of it that matters here is called by hand: GK.JoinDeathNote().
    assert(loadfile(W.dir .. "Core/Sightings.lua"))("Grudgekeeper", GK)
    GK.char.tracked = GK.char.tracked or {}
    GK.JoinDeathNote()
    return GK, { db = GK.db, char = GK.char }
end
local function altBootAgain(name, saved, faction) return altBoot(name, saved, faction) end

test("alts: the roster and the first character across two boots", function()
    local A, sa = altBoot("Kari")
    eq(A.MyAltKey(), "Kari")
    eq(A.db.altFirst, "Kari")
    local B, sb = altBoot("Edvard", { db = sa.db })
    eq(B.db.altFirst, "Kari", "the first stays the first")
    eq(count(B.db.alts), 2)
    eq(B.db.alts["Edvard"].side, "Alliance")
    eq(B.db.alts["Edvard"].name, "Edvard")
    eq(B.db.alts["Kari"].realm, nil, "no realm from LIB.Realm")
    eq(#B.AltsOnSide(), 2)
    eq(B.AltsOnSide()[1].name, "Edvard", "by name")
end)

-- A rename (#25): the record is per character and keyed by name, so a renamed character started at zero and its old
-- name stayed in the account data as somebody else ("it has my old profile listed", a player, 2026-11-29).
local RENAMED_GUID = "Player-1-0A0A0A0A"

--- Kari as she was before the rename: a record, a grudge, a Death Note, and her own row on the guild's board.
local function beforeRename(withScore)
    local A, sa = altBoot("Kari", nil, nil, RENAMED_GUID)
    A.char.points, A.char.kills, A.char.deaths, A.char.assists = 50, 10, 3, 2
    A.char.foes["Gank Master"] = { n = "Gank Master", c = "ROGUE", r = "Human", l = 60, k = 4, d = 6, last = B + 10 }
    A.char.tracked["Pølse Hans"] = { t = B, c = "WARRIOR" }
    A.WriteAltCopy()
    A.Store().board["Kari"] = { p = 40, k = 8, d = 2, a = 1, st = 1, bs = 5, od = 1, ow = 500, t = B }
    if not withScore then A.db.alts["Kari"].score, A.db.alts["Kari"].guid = nil, nil end
    return A, sa
end

test("rename: the renamed character takes its record, grudges and Death Note at login, and the old name goes", function()
    local _, sa = beforeRename(true)
    local N = altBoot("Edvard", { db = sa.db }, nil, RENAMED_GUID)   -- a new name, the same GUID, a new empty file
    eq(N.char.points .. "/" .. N.char.kills .. "/" .. N.char.deaths .. "/" .. N.char.assists, "50/10/3/2",
        "the score the old name had, from the account's copy")
    eq(N.char.foes["Gank Master"] and N.char.foes["Gank Master"].d, 6, "the grudge")
    eq(N.char.tracked["Pølse Hans"] ~= nil, true, "the Death Note")
    eq(N.db.alts["Kari"], nil, "the old name is no other character of the account")
    eq(N.db.alts["Edvard"].guid, RENAMED_GUID, "the new name keeps the GUID")
    eq(N.Store().board["Kari"], nil, "nor a row on the guild's board")
end)

test("rename: a record the new name played adds the old one, grudge by grudge, even with an entry of its own (#35)", function()
    local _, sa = beforeRename(true)
    -- Edvard played after the rename on an older version: an entry of his own, a kill, Gank Master once more,
    -- and somebody new
    sa.db.alts["Edvard"] = { name = "Edvard", side = "Alliance" }
    local N = altBoot("Edvard", { db = sa.db, char = { points = 5, kills = 1, deaths = 1, assists = 0,
        foes = { ["Gank Master"] = { n = "Gank Master", k = 1, d = 0, last = B + 50, lastKill = B + 50 },
            ["Nina Nice"] = { n = "Nina Nice", k = 0, d = 1, last = B + 40, lastDeath = B + 40 } } } },
        nil, RENAMED_GUID)
    eq(N.char.points .. "/" .. N.char.kills .. "/" .. N.char.deaths .. "/" .. N.char.assists, "55/11/4/2",
        "before the rename and after it, added up")
    local gm = N.char.foes["Gank Master"]
    eq(gm.k .. "/" .. gm.d .. "/" .. gm.last, "5/6/" .. (B + 50), "a grudge under both names: counts added, the later time")
    eq(N.char.foes["Nina Nice"].d, 1, "one met only since stays")
    eq(N.char.tracked["Pølse Hans"] ~= nil, true, "the Death Note joins")
    eq(N.db.alts["Kari"], nil, "and the old name goes")
    eq(N.IsRenamedFrom("Kari"), true, "remembered as ours")
    -- another character's GUID: no rename
    local _, sb = beforeRename(true)
    local O = altBoot("Edvard", { db = sb.db })
    eq(O.char.points, 0)
    eq(O.db.alts["Kari"] ~= nil, true, "another character is left alone")
end)

test("rename: the old file copied over by hand is kept as it is, never added twice (#35)", function()
    local _, sa = beforeRename(true)
    -- Kari's own saved file, copied into Edvard's folder with the game closed (the way round before the fix)
    local N = altBoot("Edvard", { db = sa.db, char = { points = 50, kills = 10, deaths = 3, assists = 2,
        foes = { ["Gank Master"] = { n = "Gank Master", c = "ROGUE", r = "Human", l = 60, k = 4, d = 6, last = B + 10 } },
        tracked = { ["Pølse Hans"] = { t = B, c = "WARRIOR" } } } }, nil, RENAMED_GUID)
    eq(N.char.points .. "/" .. N.char.kills .. "/" .. N.char.deaths, "50/10/3", "once, not twice")
    eq(N.char.foes["Gank Master"].d, 6)
    eq(N.db.alts["Kari"], nil, "the old name still goes")
end)

test("rename by hand: with nothing kept of the old name, it says so rather than claim it came (#35)", function()
    local _, sa = altBoot("Kari", nil, nil, RENAMED_GUID)        -- an entry with no score, grudge or row anywhere
    sa.db.alts["Kari"].score, sa.db.alts["Kari"].guid, sa.db.alts["Kari"].copy = nil, nil, nil
    local N = altBoot("Edvard", { db = sa.db }, nil, "Player-1-0B0B0B0B")
    SlashCmdList.GRUDGEKEEPER("renamed Kari")
    SlashCmdList.GRUDGEKEEPER("renamed Kari")                       -- no GUID to go by: asked twice
    assert(W.printed[#W.printed]:find("nothing of Kari's was kept", 1, true), W.printed[#W.printed])
    eq(N.db.alts["Kari"], nil, "the old name still goes")
end)

test("rename: a guildie's relay doesn't put the old name back on our board (#35)", function()
    local _, sa = beforeRename(true)
    local N = altBoot("Edvard", { db = sa.db }, nil, RENAMED_GUID)
    eq(N.Store().board["Kari"], nil, "gone at the takeover")
    assert(loadfile(W.dir .. "Core/Guild.lua"))("Grudgekeeper", N)
    local week = N.WeekId()
    N.ReceiveForTest("Grudgekeeper", msg("R", 1, "Kari", 40, 8, 2, 60, "ROGUE", 5, 1, 0, week, 1, 5, 0, 0, "", "",
        "Orc", 2, time() - 100, 1, 0), "GUILD", "Hans")
    eq(N.Store().board["Kari"], nil, "a relay of the old name is not taken back")
    N.ReceiveForTest("Grudgekeeper", msg("R", 1, "Nina", 40, 8, 2, 60, "ROGUE", 5, 1, 0, week, 1, 5, 0, 0, "", "",
        "Orc", 2, time() - 100, 1, 0), "GUILD", "Hans")
    eq(N.Store().board["Nina"] ~= nil, true, "anyone else's is")
    W.advance(61 * 24 * 3600)
    eq(N.IsRenamedFrom("Kari"), false, "after 60 days the name is free again")
end)

test("rename by hand: /grudge renamed brings an old name over from its board row, and refuses another's", function()
    local _, sa = beforeRename(false)                                  -- renamed before entries kept a GUID
    local N = altBoot("Edvard", { db = sa.db }, nil, "Player-1-0B0B0B0B")
    eq(N.char.points, 0, "no GUID to go by: nothing at login")
    -- nor at the first ask: it says what would come over, and the same again within a minute is the yes (2026-12-01)
    SlashCmdList.GRUDGEKEEPER("renamed Kari")
    eq(N.char.points, 0, "asked first: nothing moved")
    assert(W.printed[#W.printed]:find("40 points, 8 kills", 1, true), W.printed[#W.printed])
    W.advance(61)
    SlashCmdList.GRUDGEKEEPER("renamed Kari")
    eq(N.char.points, 0, "a minute on: asked again, not done")
    SlashCmdList.GRUDGEKEEPER("renamed Kari")
    eq(N.char.points .. "/" .. N.char.kills .. "/" .. N.char.deaths, "40/8/2", "the old name's own row on the board")
    eq(N.char.bestStreak, 5)
    eq(N.char.foes["Gank Master"] ~= nil, true)
    eq(N.db.alts["Kari"], nil)
    assert(W.printed[#W.printed]:find("are this character's now", 1, true), W.printed[#W.printed])
    local _, sb = beforeRename(true)                                   -- the entry has Kari's GUID
    local O = altBoot("Edvard", { db = sb.db }, nil, "Player-1-0C0C0C0C")
    local ok, why = O.TakeOverRenamed("Kari")
    eq(ok, false)
    eq(why, "that was another character, not this one.")
    eq(O.char.points, 0)
end)

-- A rename keeps the side: another side's name is another character, asked twice or not (2026-12-01)
test("rename by hand: never a character of the other side", function()
    local _, sa = beforeRename(false)
    sa.db.alts["Kari"].side = "Horde"
    local N = altBoot("Edvard", { db = sa.db }, nil, "Player-1-0B0B0B0B")
    local ok, why = N.TakeOverRenamed("Kari", true)
    eq(ok, false)
    eq(why, "that was a character of the other side.")
    eq(N.char.points, 0)
    eq(N.db.alts["Kari"] ~= nil, true, "left as it was")
end)

test("alts: the copy has counts and times, and leaves out hits", function()
    local A, sa = altBoot("Kari")
    A.char.foes["Gank Master"] = { n = "Gank Master", c = "ROGUE", r = "Human", l = 70, k = 3, d = 5, a = 1,
        last = B + 10, lastDeath = B + 9, hits = { B, B + 1, B + 2 } }
    A.WriteAltCopy()
    local row = A.db.alts["Kari"].copy["Gank Master"]
    eq(row.k, 3); eq(row.d, 5); eq(row.a, 1); eq(row.c, "ROGUE"); eq(row.lastDeath, B + 9)
    eq(row.hits, nil, "no hits in the copy")
    eq(row.lastKill, nil, "only the fields the grudge has")
end)

test("alts: a change to the grudges reaches the copy at logout, not at every change", function()
    local A = altBoot("Kari")
    A.char.foes["Nina Nice"] = { k = 1, d = 0, last = B }
    W.advance(1)
    A.Changed()
    W.advance(1)
    eq(A.db.alts["Kari"].copy["Nina Nice"], nil, "a guild message's change: the copy is not built again")
    eq(A.AltGrudges("me")["Nina Nice"].k, 1, "this character reads its own live")
    W.LIB.fire("PLAYER_LOGOUT")
    eq(A.db.alts["Kari"].copy["Nina Nice"].k, 1, "written as the game saves")
end)

test("alts: the key is the name alone and never asks LIB.Realm", function()
    local A = altBoot("Kari")
    local lib = W.LIB
    local realm = lib.Realm
    lib.Realm = function() return "Elsewhere" end
    local me = W.me
    W.me = "Kari"
    eq(A.MyAltKey(), "Kari")
    W.me = me
    lib.Realm = realm
end)

test("alts: an old Name-Realm entry is folded into the name key when the copy is written", function()
    local A, sa = altBoot("Kari")
    sa.db.alts["Kari-Realm"] = { name = "Kari", realm = "Realm", side = "Alliance", copy = {} }
    sa.db.alts["Kari Surname-Realm"] = { name = "Kari Surname", side = "Alliance", copy = {} }
    sa.db.altRemoved["Kari-Realm"] = { ["Nina Nice"] = B }
    sa.db.altJoined["Kari-Realm"] = { tick = 3, names = {} }
    sa.db.altFirst = "Kari-Realm"
    A.char.foes["Nina Nice"] = { k = 1, last = B - 5 }
    A.StartAlts()
    eq(sa.db.alts["Kari-Realm"], nil, "the old entry is gone")
    eq(type(sa.db.alts["Kari"]), "table", "one entry, by name")
    eq(type(sa.db.alts["Kari Surname-Realm"]), "table", "another character's entry stays")
    eq(sa.db.altRemoved["Kari-Realm"], nil)
    eq(A.char.foes["Nina Nice"], nil, "the old key's removal note was applied")
    eq(sa.db.altJoined["Kari"].tick, 3)
    eq(sa.db.altFirst, "Kari")
end)

test("alts: the nudge is off while the account has one character", function()
    local A = altBoot("Kari")
    eq(A.ShowAltNudge(), false)
end)

-- fails with the old rule (GK.db.altFirst == me), which hid it on the first character for good
test("alts: the nudge shows on the first character too, once there is a second", function()
    local _, sa = altBoot("Kari")
    local _, sb = altBoot("Edvard", { db = sa.db })
    local A2 = altBoot("Kari", { db = sb.db })
    eq(A2.db.altFirst, "Kari")
    eq(A2.ShowAltNudge(), true)
end)

-- fails when the Death Note reads only this character's grudges: Gank Master killed Kari, and Edvard's row read 0-0
test("alts: a shared Death Note scores across characters", function()
    local A, sa = altBoot("Kari")
    A.char.foes["Gank Master"] = { n = "Gank Master", k = 1, d = 3, last = B }
    A.WriteAltCopy()
    local E = altBoot("Edvard", { db = sa.db })
    E.char.foes["Gank Master"] = { n = "Gank Master", k = 0, d = 1, last = B }
    local foes, view = E.DeathNoteFoes()
    eq(foes["Gank Master"], E.char.foes["Gank Master"], "separate: this character's own")
    eq(view, nil)
    E.db.deathNoteShared = true
    foes, view = E.DeathNoteFoes()
    eq(foes["Gank Master"].k, 1); eq(foes["Gank Master"].d, 4)
    eq(view, "all", "the card counts and forgets from All")
end)

-- the share sheet (UI/Window.lua, UI/Letters.lua) is not loaded by the mock, so its source is read: it drags on its
-- own (ownDrag, which Dragged checks) and sets its height from its text each time it opens (Fit)
test("alts: the share sheet drags alone and fits its text", function()
    local function read(p) local fh = assert(io.open(W.dir .. p)); local s = fh:read("*a"); fh:close(); return s end
    local win, letters = read("UI/Window.lua"), read("UI/Letters.lua")
    assert(letters:find("f.onLedger and not f.ownDrag", 1, true), "Dragged skips the ledger for ownDrag")
    local body = win:match("function GK%.OpenAltShare%(%)(.-)\nend\n")
    assert(body, "GK.OpenAltShare")
    assert(body:find("f.ownDrag = true", 1, true), "the sheet sets ownDrag")
    assert(body:find("explain:GetStringHeight()", 1, true) and body:find("later:GetStringHeight()", 1, true),
        "the height comes from the text")
    assert(body:find("altShare.Fit()\n    GK.PlaceSheet", 1, true), "fitted on every open")
end)

-- fails on the ink link with an arrow it replaced ("a bit hard to see", the user, 2026-11-27)
test("alts: the character switch is the game's dropdown box", function()
    local fh = assert(io.open(W.dir .. "UI/Window.lua")); local src = fh:read("*a"); fh:close()
    assert(src:find('local picker = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")', 1, true))
    assert(src:find("local PICKER_W = ", 1, true), "its width is set before BuildList uses it")
end)

test("alts: the nudge shows on a second character on the same side", function()
    local _, sa = altBoot("Kari")
    local B2 = altBoot("Edvard", { db = sa.db })
    eq(B2.ShowAltNudge(), true)
end)

test("alts: the nudge is off for a second character on the other side", function()
    local _, sa = altBoot("Kari")
    local B2 = altBoot("Edvard", { db = sa.db }, "Horde")
    eq(B2.ShowAltNudge(), false)
    local C = altBoot("Pølse Hans", { db = B2.db }, "Horde")
    eq(C.ShowAltNudge(), true, "a third, with another Horde character")
end)

test("alts: Share or Keep ends the nudge on every character", function()
    local _, sa = altBoot("Kari")
    local B2, sb = altBoot("Edvard", { db = sa.db })
    eq(B2.ShowAltNudge(), true)
    B2.AltNudgeKeep()
    eq(B2.ShowAltNudge(), false)
    eq(B2.db.deathNoteShared, false, "keep leaves the setting")
    local C = altBoot("Gærd Balle", { db = sb.db })
    eq(C.ShowAltNudge(), false, "never again on any character")
    -- and Share, on a fresh account
    local _, sx = altBoot("Kari")
    local Y, sy = altBoot("Edvard", { db = sx.db })
    Y.AltNudgeShare()
    eq(Y.ShowAltNudge(), false)
    local Z = altBoot("Gærd Balle", { db = sy.db })
    eq(Z.ShowAltNudge(), false)
end)

test("alts: no nudge when the Death Note is already shared", function()
    local _, sa = altBoot("Kari")
    sa.db.deathNoteShared = true
    local B2 = altBoot("Edvard", { db = sa.db })
    eq(B2.ShowAltNudge(), false)
end)

test("alts: Share turns the setting on and joins the list, as the box does", function()
    local _, sa = altBoot("Kari")
    local B2 = altBoot("Edvard", { db = sa.db })
    local joined = 0
    B2.JoinDeathNote = function() joined = joined + 1 end
    B2.AltNudgeShare()
    eq(B2.db.deathNoteShared, true)
    eq(B2.db.altNudged, true)
    eq(B2.db.deathNoteTick, 1)
    eq(joined, 1)
end)

-- Without the checks in VisibleCopy/SafeRow and AltsOnSide, the string count raises "attempt to perform arithmetic"
-- and the non-table entries raise "attempt to index" while the page draws.
test("alts: a damaged copy in the saved file is data, never an error", function()
    local A, sa = altBoot("Kari")
    sa.db.alts["Broken"] = "not a table"
    sa.db.alts["Odd"] = { name = "Odd|cffff0000", side = "Alliance", copy = {
        ["Gank Master"] = { k = "lots", d = -4, a = 1 / 0, last = "x" }, [5] = "row", ["Nina Nice"] = "row" } }
    A.char.foes["Gank Master"] = { n = "Gank Master", k = 1, d = 2, a = 0, last = B + 5 }
    local all = A.AltGrudges("all")
    eq(all["Gank Master"].k, 1); eq(all["Gank Master"].d, 2); eq(all["Gank Master"].a, 0)
    eq(all["Nina Nice"], nil)
    for _, e in ipairs(A.AltsOnSide()) do
        if e.key == "Odd" then eq(e.name:find("|c", 1, true), nil, "no colour code survives") end
    end
    A.RemoveAltGrudge("all", "Gank Master")
end)

-- Without JoinAltDeathNotes (and the tracked list in the copy), Share on an alt shows nothing from the main.
test("alts: Share brings in another character's Death Note at once", function()
    local A, sa = altBoot("Kari")
    A.char.tracked["Gank Master"] = { t = B, c = "ROGUE", l = 70, note = "ganker" }
    A.WriteAltCopy()
    local B2 = altBoot("Edvard", { db = sa.db })
    B2.AltNudgeShare()
    local list = B2.TrackedList()
    eq(list["Gank Master"].c, "ROGUE")
    eq(list["Gank Master"].note, "ganker")
    eq(sa.db.altJoined["Kari"].tick, B2.db.deathNoteTick)
    eq(sa.db.altJoined["Kari"].names["Gank Master"], true)
end)

test("alts: a Death Note from the other side is not merged", function()
    local A, sa = altBoot("Kari", nil, "Horde")
    A.char.tracked["Gank Master"] = { t = B }
    A.WriteAltCopy()
    local B2 = altBoot("Edvard", { db = sa.db })
    B2.AltNudgeShare()
    eq(B2.TrackedList()["Gank Master"], nil)
end)

test("alts: a name removed after the merge is not added again at the other character's login", function()
    local A, sa = altBoot("Kari")
    A.char.tracked["Gank Master"] = { t = B }
    A.WriteAltCopy()
    local B2, sb = altBoot("Edvard", { db = sa.db })
    B2.AltNudgeShare()
    B2.TrackedList()["Gank Master"] = nil
    local A2 = altBoot("Kari", { db = sb.db, char = sa.char })
    eq(A2.TrackedList()["Gank Master"], nil, "not re-added")
end)

-- Without the altJoined table (the old number made JoinDeathNote skip the whole list), Polse Hans never joins; without
-- its names, Gaerd Balle, removed after the merge, comes back at Edvard's login.
test("alts: a name added after the share joins at the other character's login, a removed one does not", function()
    local E, se = altBoot("Edvard")
    E.char.tracked["Gærd Balle"] = { t = B }
    E.WriteAltCopy()
    local K, sk = altBoot("Kari", { db = se.db })
    K.AltNudgeShare()
    eq(type(K.TrackedList()["Gærd Balle"]), "table", "merged from Edvard's copy")
    K.TrackedList()["Gærd Balle"] = nil
    se.char.tracked["Pølse Hans"] = { t = B, c = "MAGE" }
    local E2 = altBoot("Edvard", { db = sk.db, char = se.char })
    eq(type(E2.TrackedList()["Pølse Hans"]), "table", "added after the copy")
    eq(E2.TrackedList()["Gærd Balle"], nil, "removed, not back")
end)

-- Without the cap check keeping a skipped name out of names, the name skipped at the cap would never join later.
test("alts: names skipped at the cap are not in altJoined.names", function()
    local E, se = altBoot("Edvard")
    E.char.tracked["Gank Master"] = { t = B }
    E.char.tracked["Gærd Balle"] = { t = B }
    E.WriteAltCopy()
    local K = altBoot("Kari", { db = se.db })
    K.db.deathNoteShared = true
    local list = K.TrackedList()
    for i = 1, K.MAX_TRACKED - 1 do list["Foe" .. i] = { t = B } end
    K.JoinAltDeathNotes()
    local names, inList = K.db.altJoined["Edvard"].names, 0
    for _, nm in ipairs({ "Gank Master", "Gærd Balle" }) do
        if list[nm] then inList = inList + 1; eq(names[nm], true) else eq(names[nm], nil) end
    end
    eq(inList, 1, "one fits under the cap")
end)

-- Without SafeKey, a key with a colour code or a trailing - from the saved file reaches the shared list.
test("alts: a key with a code or ending in - in a copied list is not merged", function()
    local _, sa = altBoot("Kari")
    sa.db.alts["Odd"] = { name = "Odd", side = "Alliance", tracked = {
        ["Kari|cffff0000"] = { t = 1 }, ["Edvard-"] = { t = 1 }, ["Gank Master"] = { t = 1 } } }
    local B2 = altBoot("Edvard", { db = sa.db })
    B2.AltNudgeShare()
    local list = B2.TrackedList()
    eq(list["Kari|cffff0000"], nil)
    eq(list["Edvard-"], nil)
    eq(type(list["Gank Master"]), "table")
end)

-- Without the type checks and GK.Clean in JoinAltDeathNotes, the string list raises "bad argument to pairs" and
-- a colour code reaches the shared list.
test("alts: a damaged Death Note in the saved copy is data, never an error", function()
    local _, sa = altBoot("Kari")
    sa.db.alts["Odd"] = { name = "Odd", side = "Alliance", tracked = "not a table" }
    sa.db.alts["Odd2"] = { name = "Odd2", side = "Alliance", tracked = {
        ["Gank Master"] = { c = "RO|cffff0000GUE", note = "|Hx|hlink|h", l = "high", t = 5 },
        ["Nina Nice"] = "row", [7] = { t = 1 } } }
    local B2 = altBoot("Edvard", { db = sa.db })
    B2.AltNudgeShare()
    local e = B2.TrackedList()["Gank Master"]
    eq(type(e), "table")
    eq(tostring(e.c):find("|c", 1, true), nil, "no colour code survives")
    eq(tostring(e.note):find("|H", 1, true), nil, "no link survives")
    eq(e.l, nil, "a string is not a level")
    eq(e.t, 5)
    eq(B2.TrackedList()["Nina Nice"], nil)
    eq(B2.TrackedList()[7], nil)
end)

test("alts: the test panel's mode merges nothing", function()
    local A, sa = altBoot("Kari")
    A.char.tracked["Gank Master"] = { t = B }
    A.WriteAltCopy()
    local B2 = altBoot("Edvard", { db = sa.db })
    B2.db.deathNoteShared = true
    B2.testMode = true
    B2.JoinAltDeathNotes()
    B2.testMode = false
    eq(B2.TrackedList()["Gank Master"], nil)
    eq(next(B2.db.altJoined), nil)
end)

-- Without the type checks in ApplyAltRemovals and noteFor, both raise "bad argument to pairs" / "attempt to index".
test("alts: damaged removal notes in the saved file are dropped, never an error", function()
    local A, sa = altBoot("Kari")
    local mine = A.MyAltKey()
    sa.db.altRemoved[mine] = "not a table"
    A.ApplyAltRemovals()
    eq(sa.db.altRemoved[mine], nil)
    local B2 = altBoot("Edvard", { db = sa.db })
    sa.db.altRemoved[mine] = 7
    B2.RemoveAltGrudge(mine, "Gank Master")
    eq(type(sa.db.altRemoved[mine]), "table")
end)

test("alts: all my characters adds the scores up", function()
    local A, sa = altBoot("Kari")
    A.char.foes["Gank Master"] = { n = "Gank Master", k = 2, d = 3, a = 1, last = B + 5, lastDeath = B + 5, l = 60 }
    A.WriteAltCopy()
    local B2 = altBoot("Edvard", { db = sa.db })
    B2.char.foes["Gank Master"] = { n = "Gank Master", k = 1, d = 4, a = 0, last = B + 50, lastKill = B + 50, l = 70 }
    B2.char.foes["Nina Nice"] = { k = 0, d = 1, a = 0, last = B + 1 }
    B2.WriteAltCopy()
    local all = B2.AltGrudges("all")
    eq(all["Gank Master"].k, 3); eq(all["Gank Master"].d, 7); eq(all["Gank Master"].a, 1)
    eq(all["Gank Master"].last, B + 50, "the newest time")
    eq(all["Gank Master"].lastDeath, B + 5)
    eq(all["Gank Master"].lastKill, B + 50)
    eq(all["Gank Master"].l, 70, "level from the one met last")
    eq(all["Nina Nice"].d, 1)
    eq(B2.AltGrudges("me")["Gank Master"].d, 4)
    eq(B2.AltGrudges("Kari")["Gank Master"].d, 3)
end)

test("alts: removing from another character hides it at once; its next boot deletes it and clears the note", function()
    local A, sa = altBoot("Kari")
    A.char.foes["Gank Master"] = { k = 2, d = 3, a = 0, last = B, lastDeath = B }
    A.char.foes["Nina Nice"] = { k = 1, d = 0, a = 0, last = B, lastKill = B }
    A.char.log = { { k = "D", n = "Gank Master" }, { k = "K", n = "Nina Nice" } }
    A.WriteAltCopy()
    local B2, sb = altBoot("Edvard", { db = sa.db })
    W.advance(100)
    B2.RemoveAltGrudge("Kari", "Gank Master")
    eq(B2.AltGrudges("Kari")["Gank Master"], nil, "hidden at once")
    eq(B2.AltGrudges("Kari")["Nina Nice"].k, 1)
    eq(B2.AltGrudges("all")["Gank Master"], nil)
    local A2 = altBootAgain("Kari", { db = sb.db, char = sa.char })
    eq(A2.char.foes["Gank Master"], nil, "deleted at login")
    eq(A2.char.foes["Nina Nice"].k, 1)
    eq(#A2.char.log, 1, "and its log line")
    eq(A2.db.altRemoved["Kari"], nil, "the note is cleared")
    eq(A2.db.alts["Kari"].copy["Gank Master"], nil)
end)

test("alts: a kill newer than the note survives", function()
    local A, sa = altBoot("Kari")
    A.char.foes["Gank Master"] = { k = 2, d = 3, a = 0, last = B, lastDeath = B }
    A.WriteAltCopy()
    local B2, sb = altBoot("Edvard", { db = sa.db })
    W.advance(100)
    B2.RemoveAltGrudge("Kari", "Gank Master")
    sa.char.foes["Gank Master"].lastKill = B + 500
    local A2 = altBootAgain("Kari", { db = sb.db, char = sa.char })
    eq(A2.char.foes["Gank Master"].k, 2, "kept")
    eq(A2.db.altRemoved["Kari"], nil, "the note is still cleared")
    eq(A2.AltGrudges("me")["Gank Master"].k, 2)
end)

test("alts: removing from all removes mine and notes the others", function()
    local A, sa = altBoot("Kari")
    A.char.foes["Gank Master"] = { k = 1, d = 1, a = 0, last = B }
    A.WriteAltCopy()
    local B2 = altBoot("Edvard", { db = sa.db })
    B2.char.foes["Gank Master"] = { k = 1, d = 1, a = 0, last = B }
    B2.WriteAltCopy()
    B2.RemoveAltGrudge("all", "Gank Master")
    eq(B2.char.foes["Gank Master"], nil)
    eq(B2.AltGrudges("me")["Gank Master"], nil)
    eq(B2.db.alts["Edvard"].copy["Gank Master"], nil, "my copy follows")
    eq(type(B2.db.altRemoved["Kari"]["Gank Master"]), "number")
    eq(B2.db.altRemoved["Edvard"], nil, "no note for myself")
end)

test("alts: the test panel's mode writes nothing", function()
    local GK = boot({ me = "Kari" })
    GK.testMode = true
    GK.db.alts, GK.db.altFirst = {}, nil
    GK.char.foes["Gank Master"] = { k = 1, d = 0, last = B }
    GK.WriteAltCopy()
    eq(count(GK.db.alts), 0)
    eq(GK.db.altFirst, nil)
    GK.db.altRemoved["Kari"] = { ["Gank Master"] = B + 1 }
    GK.ApplyAltRemovals()
    eq(GK.char.foes["Gank Master"].k, 1, "no removal in test mode")
    eq(GK.ShowAltNudge(), false)
end)

-- ---------------------------------------------------------------------------
-- The public board's channel (Core/Public.lua, #19)
-- ---------------------------------------------------------------------------
-- Each case comes with controls: the same case with one rule of Public.lua cut out must fail, or it is not looking at
-- that rule. { what the control cuts, the rule as it stands in the file, what it becomes, the file if not Public.lua }.
local function controlled(name, fn, controls)
    test(name, fn)
    for _, c in ipairs(controls or {}) do
        test(name .. " [control: " .. c[1] .. "]", function()
            W.mutate = { file = c[4] or "Core/Public.lua", rule = c[2], with = c[3] }
            local ok, err = pcall(fn)
            W.mutate = nil
            if ok then error("with the rule cut out the case still passes: " .. c[2], 0) end
            if tostring(err):find("control: the rule is", 1, true) then error(err, 0) end
        end)
    end
end

--- A client with the board on and in its channel; what it sent so far forgotten.
local function boardOn(opts)
    local GK, LIB = boot(opts)
    GK.SetPublicBoard(true)
    W.advance(1)
    W.boardSent = {}
    return GK, LIB
end

--- A message as a peer's client makes it: the fields, then the sum.
local function signed(GK, ...)
    local body = msg(...)
    return body .. ";" .. GK.PublicSum(body)
end

local NL = string.char(10)
local POLSE, GAERD = "P" .. string.char(195, 184) .. "lse Hans", "G" .. string.char(195, 166) .. "rd Balle"

test("public: the sum is FNV-1a of the salt and the text, bytes as they are", function()
    local GK = boot()
    -- worked out by hand in Python (2026-11-30): fnv1a32(b"Grudgekeeper public board 1" + text)
    eq(GK.PublicSum("Z;1"), "aec66baf")
    eq(GK.PublicSum(msg("W", 1, 7, 2, POLSE, "ROGUE", "Human", 2, 40, 500000, 0, "o", "", "g", "A", 40)), "a937fcbb")
end)

-- The owner, 2026-12-14: "tror ikke egne tags skal være tilgjengelig for guilden kanskje?", then "Yes, only mine".
controlled("known tags: the presets, then my own custom tags on that list; a guildmate's are not offered", function()
    local GK = boot()
    local tags = GK.KnownTags("watch")
    eq(tags[1], "Ninja looter")
    eq(#tags, #GK.TAGS.watch)
    -- a guildmate's own tag, on a player they put on Shame: on their note, not on my sheet
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B, "", "Bad at tanks", "", "", "", "x"))
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B))
    eq(#GK.KnownTags("watch"), #GK.TAGS.watch)
    W.receive(GK, EDVARD, msg("N", 1, NICE, 1, B, "", "Zen", "", "", "", "x"))
    W.receive(GK, EDVARD, msg("L", 1, NICE, "kudos", B))
    eq(#GK.KnownTags("kudos"), #GK.TAGS.kudos)
    -- mine, on the list I wrote it for and no other
    local n = GK.AddNote(GANK, "slow", "Slowpoke", "watch")
    tags = GK.KnownTags("watch")
    eq(tags[#tags], "Slowpoke")
    eq(#tags, #GK.TAGS.watch + 1)
    assert(not has(GK.KnownTags("kudos"), "Slowpoke"))
    GK.AddNote(NICE, "calm", "Calm", "kudos")
    assert(has(GK.KnownTags("kudos"), "Calm"))
    assert(not has(GK.KnownTags("kudos"), "Zen"))
    eq(#GK.KnownTags("kos"), 0)
    -- and gone with my note
    GK.DeleteNote(GANK, n.id)
    eq(#GK.KnownTags("watch"), #GK.TAGS.watch)
end, {
    { "only mine", "if author == me and AuthorOn", "if AuthorOn", "Core/Notes.lua" },
})

controlled("public: off until it is turned on; then in the channel, and out again when turned off", function()
    local GK = boot()
    W.advance(15)
    eq(#W.joins, 0, "no channel while the switch is off")
    eq(GK.PublicSend("Z;1"), false)
    GK.SetPublicBoard(true)
    eq(W.joins[1], "GKBounty")
    assert(W.channels.GKBounty, "in the channel")
    W.advance(1)                -- the client says we joined
    assert(GK.PublicSend("Z;1"), "sends once on")
    eq(#W.boardSent, 1)
    eq(W.boardSent[1].prefix, "GKBoardB")
    eq(W.boardSent[1].dist, "CHANNEL")
    eq(W.boardSent[1].target, tostring(W.channels.GKBounty))
    GK.SetPublicBoard(false)
    eq(W.channels.GKBounty, nil, "left")
    eq(GK.db.publicBoard, nil, "off is nil, the default")
end, {
    { "the switch", "GK.db ~= nil and GK.db.publicBoard == true and", "GK.db ~= nil and" },
})

controlled("public: turned on, the board joins 10 s after the next login", function()
    boot({ db = { publicBoard = true } })
    W.advance(9)
    eq(#W.joins, 0, "not before ten seconds: General and Trade keep their numbers")
    W.advance(2)
    eq(W.joins[1], "GKBounty")
end, {
    { "the wait", "    C_Timer.After(JOIN_AFTER, function()", "    C_Timer.After(0, function()" },
})

controlled("public: What you share Nothing keeps it off, and takes us out of the channel", function()
    local GK = boardOn()
    assert(W.channels.GKBounty)
    GK.db.mode = "private"
    GK.PublicChanged()
    eq(W.channels.GKBounty, nil, "left")
    eq(GK.PublicSend("Z;1"), false)
    W.hearBoard(KARI, signed(GK, "Z", 1))
    eq(GK.PublicStatus().stats.heard, 0, "nothing heard either")
end, {
    { "Nothing", 'GK.Mode() ~= "private" and not GK.testMode', "not GK.testMode" },
})

controlled("public: one message at a time, two seconds apart, each with its sum", function()
    local GK = boardOn()
    for i = 1, 3 do assert(GK.PublicSend(msg("Z", 1, i))) end
    eq(#W.boardSent, 1, "the first at once")
    W.advance(1.9)
    eq(#W.boardSent, 1, "the second waits")
    W.advance(0.2)
    eq(#W.boardSent, 2)
    W.advance(2)
    eq(#W.boardSent, 3)
    for i, m in ipairs(W.boardSent) do
        eq(m.text, msg("Z", 1, i) .. ";" .. GK.PublicSum(msg("Z", 1, i)))
    end
end, {
    { "the gap", "nextAt = now + GAP          -- the next one waits (rule 8.3)", "nextAt = now" },
})

controlled("public: a throttle answer holds the message and tries again; refused five times, it is let go", function()
    local GK = boardOn()
    local refusals = 1
    W.sendAnswer = function()
        if refusals > 0 then
            refusals = refusals - 1
            return 8
        end
        return 0
    end
    assert(GK.PublicSend("Z;1"))
    eq(#W.boardSent, 0, "throttled")
    W.advance(5)
    eq(#W.boardSent, 1, "went on the next try")
    refusals = 99
    assert(GK.PublicSend("Z;2"))
    W.advance(60)
    eq(#W.boardSent, 1)
    eq(GK.PublicStatus().waiting, 0, "let go")
    eq(GK.PublicStatus().stats.dropped, 1)
    W.sendAnswer = nil
end, {
    { "holding", "elseif result == ADDON_THROTTLE or result == CHANNEL_THROTTLE then", "elseif false then" },
})

-- The restrictions lifting ends a lockdown wait early, and only that. Fails without it: a change of restrictions right
-- after a throttle answer sent the message again at once, inside the 5 s it was told to wait (review of #47, 2026-12-05).
controlled("public: the restrictions lifting ends a lockdown wait early, never a throttle wait", function()
    local GK = boardOn()
    local answer = 8
    W.sendAnswer = function() return answer end
    assert(GK.PublicSend("Z;1"))
    answer = 0
    W.LIB.fire("ADDON_RESTRICTION_STATE_CHANGED")
    eq(#W.boardSent, 0, "a throttle answer's wait holds")
    W.advance(5)
    eq(#W.boardSent, 1, "and then it goes")
    answer = 11
    W.advance(2)
    assert(GK.PublicSend("Z;2"))
    eq(#W.boardSent, 1, "refused in the lockdown")
    answer = 0
    W.LIB.fire("ADDON_RESTRICTION_STATE_CHANGED")
    eq(#W.boardSent, 2, "the lockdown over: at once, not 10 s later")
    W.sendAnswer = nil
end, {
    { "only a lockdown", "    if #queue > 0 and lockedOut then", "    if #queue > 0 then" },
    { "a lockdown ends early", "    if #queue > 0 and lockedOut then", "    if false then" },
})

controlled("public: a message longer than one send is refused, never split", function()
    local GK = boardOn()
    eq(GK.PublicSend("Z;" .. string.rep("x", 250)), false)
    eq(GK.PublicStatus().waiting, 0)
    eq(#W.boardSent, 0)
end, {
    { "the length", "    if #text > MAX_BYTES then", "    if false then" },
})

controlled("public: a newer message for the same thing takes the waiting one's place", function()
    local GK = boardOn()
    assert(GK.PublicSend("Z;0"))
    assert(GK.PublicSend("Z;old", "order 7"))
    assert(GK.PublicSend("Z;new", "order 7"))
    eq(GK.PublicStatus().waiting, 1, "one waits, not two")
    W.advance(10)
    eq(#W.boardSent, 2)
    eq(W.boardSent[2].text, "Z;new;" .. GK.PublicSum("Z;new"))
end, {
    { "the key", "                table.remove(queue, i)\n", "" },
})

-- Every message carries our level as it was when made (rule 5.3, 2026-12-02): a newer one put in an older one's place
-- would go ahead of messages made before a level up, and read as our level going down. Fails without it: "Z;a;31"
-- went second, ahead of "Z;b;30".
controlled("public: a newer message for one waiting goes to the end of the line, so our level never reads as down", function()
    local GK = boardOn()
    assert(GK.PublicSend("Z;0"))
    assert(GK.PublicSend("Z;a;30", "order 7"))
    assert(GK.PublicSend("Z;b;30", "pledge 3"))
    assert(GK.PublicSend("Z;a;31", "order 7"))      -- made after a level up
    eq(GK.PublicStatus().waiting, 2)
    W.advance(10)
    eq(#W.boardSent, 3)
    eq(W.boardSent[2].text, "Z;b;30;" .. GK.PublicSum("Z;b;30"))
    eq(W.boardSent[3].text, "Z;a;31;" .. GK.PublicSum("Z;a;31"))
end, {
    { "to the end", "                table.remove(queue, i)\n                break\n",
      "                m.text, m.tries = text, 0\n                return true\n" },
})

controlled("public: a message reaches its reader only with the right sum", function()
    local GK = boardOn()
    local heard = {}
    GK.OnPublic("Z", function(who, fields) heard[#heard + 1] = { who = who, n = fields[3] } end)
    W.hearBoard(KARI, signed(GK, "Z", 1, "good"))
    eq(#heard, 1)
    eq(heard[1].who, KARI)
    eq(heard[1].n, "good")
    -- copied and edited by hand: the sum no longer fits
    W.hearBoard(KARI, (signed(GK, "Z", 1, "good"):gsub("good", "evil")))
    W.hearBoard(KARI, msg("Z", 1, "no sum"))
    eq(#heard, 1)
    eq(GK.PublicStatus().stats.badSum, 2)
    -- a letter nobody reads is ignored, and someone else's prefix or another chat type never reaches us
    W.hearBoard(KARI, signed(GK, "Q", 1))
    W.LIB.fire("CHAT_MSG_ADDON", "GKPublic", signed(GK, "Z", 1, "fork"), "CHANNEL", KARI)
    W.LIB.fire("CHAT_MSG_ADDON", "GKBoardB", signed(GK, "Z", 1, "guild"), "GUILD", KARI)
    eq(#heard, 1)
    eq(GK.PublicStatus().stats.unknown, 1)
    -- every field comes cleaned: no link, colour or control character gets past the channel
    W.hearBoard(KARI, signed(GK, "Z", 1, "|cffff0000red|r |Hplayer:x|h[x]|h" .. string.char(7)))
    eq(#heard, 2)
    assert(not heard[2].n:find("|", 1, true), "no escape codes: " .. heard[2].n)
    assert(not heard[2].n:find(string.char(7), 1, true), "no control characters")
end, {
    { "the sum", "if not body or GK.PublicSum(body) ~= sum then", "if not body then" },
    { "cleaning", "out[n] = GK.Clean(text:sub(start, i and i - 1 or nil), 96)", "out[n] = text:sub(start, i and i - 1 or nil)" },
})

controlled("public: our own echo is dropped before anything is read, by name and by what we sent", function()
    local GK = boardOn()
    local heard = 0
    GK.OnPublic("Z", function() heard = heard + 1 end)
    assert(GK.PublicSend("Z;1;mine"))
    W.hearBoard(ME, W.boardSent[1].text)
    -- the server may name us with a surname the client keeps from us: what we just sent is ours all the same
    W.hearBoard("Meyer Surname", W.boardSent[1].text)
    -- and our name, whatever it says: our other PC, or a message we sent before the last twenty
    W.hearBoard(ME, signed(GK, "Z", 1, "from another PC"))
    eq(heard, 0)
    eq(GK.PublicStatus().stats.echo, 3)
end, {
    { "our name", "    if IsMe(who) then", "    if false then" },
    { "what we sent", "            if t == text then", "            if false then" },
})

-- A G or D message names no sender in its fields, so two players at one level who back one order with the same gold
-- send the same bytes as each other, and as us. Fails without the name check: Kari's pledge was counted as our echo
-- and never reached its reader (review of #47, 2026-12-05).
controlled("public: someone else who sends the very bytes we sent is heard, not taken for our echo", function()
    local GK = boardOn()
    local heard = {}
    GK.OnPublic("Z", function(who) heard[#heard + 1] = who end)
    assert(GK.PublicSend("Z;1;10g on order 7;60"))
    W.hearBoard(KARI, W.boardSent[1].text)
    W.hearBoard("Meyer Surname", W.boardSent[1].text)
    eq(#heard, 1, "Kari's is heard; ours under our surname is not")
    eq(heard[1], KARI)
    eq(GK.PublicStatus().stats.echo, 1)
end, {
    { "only a name that could be ours", "    if GK.SameName(who, LIB.Me()) then", "    if true then" },
})

controlled("public: a hidden player is dropped before anything is read, and 200 names at most are kept", function()
    local GK = boardOn()
    local heard = 0
    GK.OnPublic("Z", function() heard = heard + 1 end)
    GK.PublicHide(GAERD)
    W.hearBoard(GAERD, signed(GK, "Z", 1))
    eq(heard, 0)
    eq(GK.PublicStatus().stats.hidden, 1)
    eq(GK.PublicStatus().senders, 0, "never got as far as the budget")
    GK.PublicHide(GAERD, false)
    W.hearBoard(GAERD, signed(GK, "Z", 1))
    eq(heard, 1)
    for i = 1, 205 do
        GK.PublicHide("Name" .. i)
        W.advance(1)
    end
    eq(count(GK.db.publicHidden), 200)
    eq(GK.PublicHidden("Name1"), false, "the one hidden longest went")
    eq(GK.PublicHidden("Name205"), true)
end, {
    { "hiding", "    if GK.PublicHidden(who) then", "    if false then" },
    { "the cap", "if n >= MAX_HIDDEN and oldestKey then list[oldestKey] = nil end", "" },
})

controlled("public: the hidden players listed for Settings, the one hidden last first, and gone when shown again", function()
    local GK = boardOn()
    GK.PublicHide(EDVARD)                -- first, and first by name too: the order is the time's, not the names'
    W.advance(60)
    GK.PublicHide(KARI)
    GK.PublicHide(GAERD)                 -- the same second as Kari: by name
    local list = GK.PublicHiddenList()
    eq(#list, 3)
    eq(list[1].who, GAERD, "hidden last, and before Kari by name")
    eq(list[2].who, KARI, "...the same second")
    eq(list[3].who, EDVARD, "hidden first, last")
    eq(list[3].t, W.base + 1, "when")
    GK.PublicHide(KARI, false)
    eq(#GK.PublicHiddenList(), 2, "shown again: off the list")
end, {
    { "newest first", "        if a.t ~= b.t then return a.t > b.t end", "" },
})

-- "liker ikke at det blir annonsert slik? det burde være 'gjemt'" (the owner, 2026-12-01)
controlled("public: every line about the board's channel stays out of chat - notices, joins, leaves, what is typed - no other", function()
    boardOn()
    local function Hidden(event, base)
        for _, fn in ipairs(W.chatFilters[event] or {}) do
            if fn(nil, event, "text", "Someone", "", "5. " .. base, "", "", 0, 5, base) then return true end
        end
        return false
    end
    for _, event in ipairs({ "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER", "CHAT_MSG_CHANNEL_JOIN",
            "CHAT_MSG_CHANNEL_LEAVE", "CHAT_MSG_CHANNEL" }) do
        eq(Hidden(event, "GKBounty"), true, event)
        eq(Hidden(event, "GKBounty3"), true, event .. ": the last name too")
        eq(Hidden(event, "GKTest2"), false, event .. ": a channel not ours")
    end
end, {
    { "joins, leaves and what is typed", '"CHAT_MSG_CHANNEL_LEAVE", "CHAT_MSG_CHANNEL" }) do', "}) do" },
    { "only ours", "    return Ours(base)", "    return true" },
})

-- The Public page's row for them (rule 5.5): what it counts, its button to their window (PublicBoard.lua, the
-- smoke test plays it), and a search for it. The list stood on the page until 2026-12-03.
test("settings: the Public page counts the hidden players and opens their window, and a search for hidden finds it", function()
    local GK, chapters = bootSettings()
    local row, at
    for ci, ch in ipairs(chapters) do
        for ri, r in ipairs(ch.rows) do
            if r.kind == "hidden" then row, at = r, { ci, ri, ch.name } end
        end
    end
    assert(row, "no hidden players on the settings")
    eq(at[3], "Public", "on the Public page")
    eq(#row.list(), 0)
    GK.PublicHide(KARI)
    eq(row.list()[1].who, KARI)
    local opened = 0
    GK.OpenHiddenPlayers = function() opened = opened + 1 end
    row.open()
    eq(opened, 1, "its button opens the window")
    eq(row.button, "Manage hidden players", "the owner's words for it (2026-12-03)")
    local hit = GK.SearchSettings("hidden players", chapters)[1]
    assert(hit and hit.chapter == at[1] and hit.row == at[2], "a search finds the row")
end)

-- The rules on the Public page (2026-12-05): a row drawn as the hidden players' is, its button to the rules
-- (PublicBoard.lua, GK.OpenPublicRules). Fails without it: the page had no way to them.
controlled("settings: the Public page has Rules, its button opens them, and a search for rules finds it", function()
    local GK, chapters = bootSettings()
    local row, at
    for ci, ch in ipairs(chapters) do
        for ri, r in ipairs(ch.rows) do
            if r.kind == "button" and r.label == "Rules" then row, at = r, { ci, ri, ch.name } end
        end
    end
    assert(row, "no Rules on the settings")
    eq(at[3], "Public", "on the Public page")
    eq(row.button, "Read the rules")
    local opened = 0
    GK.OpenPublicRules = function() opened = opened + 1 end
    row.open()
    eq(opened, 1, "its button opens the rules")
    local hit = GK.SearchSettings("rules", chapters)[1]
    assert(hit and hit.chapter == at[1] and hit.row == at[2], "a search finds the row")
end, {
    { "the row", "            RulesRow(),", "", "UI/Options.lua" },
    { "searched", ' or r.kind == "button") then', ") then", "UI/Options.lua" },
})

-- The beta said on the Public page (2026-12-03, mockup A): BETA by its name and the warning first, over the switch,
-- and on no other page. Fails without it: no tag, no box.
controlled("settings: the Public page says BETA by its name and warns first, over its switch, and no other page does", function()
    local _, chapters = bootSettings()
    local public
    for _, ch in ipairs(chapters) do
        if ch.name == "Public" then public = ch else
            eq(ch.tag, nil, ch.name .. ": no tag")
            for _, r in ipairs(ch.rows) do eq(r.kind == "beta", false, ch.name .. ": no beta box") end
        end
    end
    eq(public.tag, "BETA")
    local box = public.rows[1]
    eq(box.kind, "beta", "the warning first")
    eq(box.tag, "BETA")
    eq(box.label, "Expect problems")
    assert(box.text:find("can go missing", 1, true) and box.text:find("CurseForge", 1, true), box.text)
    eq(public.rows[2].key, "publicBoard", "...and the switch under it")
    eq(public.rows[2].help:find("beta", 1, true), nil, "the switch's help no longer says it: the box does")
end, {
    { "the chapter's tag", '        { group = "GENERAL", name = "Public", title = "Public board", tag = "BETA",',
      '        { group = "GENERAL", name = "Public", title = "Public board",', "UI/Options.lua" },
    { "the box", "            BetaBox(),", "", "UI/Options.lua" },
})

-- Its target near (rule 7.5): on the Public page, off to begin with, locked while the board is off.
test("settings: the Public page's target near is off to begin with and locked while the board is off", function()
    local GK, chapters = bootSettings()
    local row
    for _, ch in ipairs(chapters) do
        for _, r in ipairs(ch.rows) do
            if ch.name == "Public" and r.label == "A public kill order target is near" then row = r end
        end
    end
    assert(row, "no target near on the Public page")
    local cell = row.parts[1].cell
    eq(cell.get(), "off", "off to begin with")
    eq(cell.enabled(), false, "the board off: locked")
    GK.db.publicBoard = true
    eq(cell.enabled(), true, "the board on: it can be set")
    cell.set("chat")
    eq(GK.WarnStyle("alertPublicNear"), "chat")
end)

controlled("public: a sender over 10 a minute is not heard again this session", function()
    local GK = boardOn()
    local heard = 0
    GK.OnPublic("Z", function() heard = heard + 1 end)
    for i = 1, 11 do W.hearBoard(KARI, signed(GK, "Z", 1, i)) end
    eq(heard, 10)
    W.advance(3 * 3600)
    W.hearBoard(KARI, signed(GK, "Z", 1, "later"))
    eq(heard, 10, "still muted")
    W.hearBoard(EDVARD, signed(GK, "Z", 1))
    eq(heard, 11, "others are heard")
end, {
    { "a minute's ten", "if s.mn > PER_MINUTE or s.hn > PER_HOUR then", "if s.hn > PER_HOUR then" },
    { "muted for good", "    if s.muted then return false end", "    if false then return false end" },
})

controlled("public: a sender over 60 an hour is not heard again either", function()
    local GK = boardOn()
    local heard = 0
    GK.OnPublic("Z", function() heard = heard + 1 end)
    for i = 1, 61 do
        W.hearBoard(KARI, signed(GK, "Z", 1, i))
        W.advance(7)            -- under ten a minute
    end
    eq(heard, 60)
end, {
    { "an hour's sixty", "if s.mn > PER_MINUTE or s.hn > PER_HOUR then", "if s.mn > PER_MINUTE then" },
})

controlled("public: 120 a minute from everyone together, and nobody muted for it", function()
    local GK = boardOn()
    local heard = 0
    GK.OnPublic("Z", function() heard = heard + 1 end)
    for p = 1, 13 do
        for i = 1, 10 do W.hearBoard("Peer" .. p, signed(GK, "Z", 1, i)) end
    end
    eq(heard, 120)
    eq(GK.PublicStatus().stats.muted, 0)
    W.advance(61)
    W.hearBoard("Peer13", signed(GK, "Z", 1, "next minute"))
    eq(heard, 121, "the last one is heard the next minute")
end, {
    { "the channel's budget", "    if minuteCount >= ALL_PER_MINUTE then", "    if false then" },
})

controlled("public: budgets for 300 senders; a full table lets go of those quiet for an hour", function()
    local GK = boardOn()
    local heard = 0
    GK.OnPublic("Z", function() heard = heard + 1 end)
    for p = 1, 300 do
        W.hearBoard("Peer" .. p, signed(GK, "Z", 1))
        if p % 100 == 0 then W.advance(61) end   -- within the channel's 120 a minute
    end
    eq(heard, 300)
    W.hearBoard("Peer301", signed(GK, "Z", 1))
    eq(heard, 300, "no room")
    W.advance(3600)
    W.hearBoard("Peer301", signed(GK, "Z", 1))
    eq(heard, 301)
end, {
    { "the cap", "        if senderCount >= MAX_SENDERS then" .. NL .. "            stats.overSenders",
        "        if false then" .. NL .. "            stats.overSenders" },
    { "letting go", "if not x.muted and now - x.last >= 3600 then", "if false then" },
})

controlled("public: a password set on the channel moves us to the next name, and hides who set it", function()
    local GK = boardOn()
    W.LIB.fire("CHAT_MSG_CHANNEL_NOTICE_USER", "PASSWORD_CHANGED", GAERD, "", "5. GKBounty", "", "", 0, 5, "GKBounty")
    eq(W.channels.GKBounty, nil, "left the locked one")
    W.advance(3)
    assert(W.channels.GKBounty2, "in the next")
    eq(GK.PublicStatus().channel, "GKBounty2")
    eq(GK.PublicHidden(GAERD), true)
    eq(GK.db.publicHiddenWhy[GAERD], "PASSWORD_CHANGED", "...and why, for Hidden players (#77)")
    eq(GK.PublicStatus().moves[1].why, "PASSWORD_CHANGED")
    assert(GK.PublicSend("Z;1"))
    eq(W.boardSent[#W.boardSent].target, tostring(W.channels.GKBounty2))
end, {
    { "hiding who did it", 'if who and who ~= "" then GK.PublicHide(who, true, why) end', "" },
    { "why", 'if who and who ~= "" then GK.PublicHide(who, true, why) end', 'if who and who ~= "" then GK.PublicHide(who, true) end' },
    { "the next name", "state.index, state.joined, state.tries = state.index + 1, false, 0", "state.joined, state.tries = false, 0" },
})

controlled("public: kicked or banned, we move on and hide who did it; someone else's kick is none of ours", function()
    local GK = boardOn()
    W.LIB.fire("CHAT_MSG_CHANNEL_NOTICE_USER", "PLAYER_KICKED", KARI, "", "5. GKBounty", GAERD, "", 0, 5, "GKBounty")
    eq(GK.PublicStatus().channel, "GKBounty", "Kari's kick")
    W.LIB.fire("CHAT_MSG_CHANNEL_NOTICE_USER", "PLAYER_KICKED", ME, "", "5. GKBounty", POLSE, "", 0, 5, "GKBounty")
    W.advance(3)
    eq(GK.PublicStatus().channel, "GKBounty2")
    eq(GK.PublicHidden(POLSE), true)
    eq(GK.db.publicHiddenWhy[POLSE], "PLAYER_KICKED", "...kicked us, for Hidden players (#77)")
    eq(GK.PublicHidden(GAERD), false)
end, {
    { "ours", "and MeInNotice(player) then", "then" },
})

controlled("public: a join refused, or never answered, tries the next name; after the last the board gives up", function()
    local GK = boot()
    W.joinAnswer = function(name) return name == "never" end
    GK.SetPublicBoard(true)
    -- the refusal may not name the channel: in the seconds after we asked, it is ours
    W.LIB.fire("CHAT_MSG_CHANNEL_NOTICE", "WRONG_PASSWORD", "", "", "", "", "", 0, 0, "")
    eq(GK.PublicStatus().channel, "GKBounty2")
    -- GKBounty2 and GKBounty3 say nothing: asked twice, then the next
    W.advance(60)
    local st = GK.PublicStatus()
    eq(st.gaveUp, "NO_ANSWER")
    eq(st.on, false)
    eq(#st.moves, 3)
    eq(GK.PublicSend("Z;1"), false)
    W.joinAnswer = nil
end, {
    { "giving up", "state.gaveUp = why", "" },
    { "an unnamed refusal", 'or asking and (base == nil or base == "")', "" },
})

controlled("public: a message from the other side turns the board off for the session; turning it on tries again", function()
    local GK = boardOn()
    GK.PublicOtherSide(KARI)
    eq(W.channels.GKBounty, nil, "left")
    eq(GK.PublicStatus().off, "OTHER_SIDE")
    eq(GK.PublicSend("Z;1"), false)
    GK.SetPublicBoard(true)
    assert(W.channels.GKBounty, "in again")
end, {
    { "turning off", 'state.off = "OTHER_SIDE"', "" },
})

test("public: the test panel's mode keeps the board out", function()
    local GK = boot()
    GK.testMode = true
    GK.SetPublicBoard(true)
    eq(#W.joins, 0)
    GK.testMode = nil
end)

-- ---------------------------------------------------------------------------
-- The public board's orders (Core/PublicOrders.lua, #20)
-- ---------------------------------------------------------------------------
local PO = "Core/PublicOrders.lua"

--- A W as a peer's client makes it, an open order on Gank Master unless t says otherwise.
local function order(GK, t)
    local o = { id = 1, rev = 1, name = GANK, c = "ROGUE", rf = "Orc", sx = 2, l = 40, reward = 200000,
        expires = time() + 47 * 3600, state = "o", hunter = "", why = "g", side = "A", ml = 50 }
    for k, v in pairs(t or {}) do o[k] = v end
    -- a note (rule 2.11) last, every place before it said
    if o.note then
        return signed(GK, "W", 1, o.id, o.rev, o.name, o.c, o.rf, o.sx, o.l, o.reward, o.expires, o.state, o.hunter,
            o.why, o.side, o.ml, o.paid or "", o.map or "", o.ago or "", o.note)
    end
    -- where and when (rule 2.10) on the end only when a case gives them, paid's place left empty for them
    if o.map or o.ago then
        return signed(GK, "W", 1, o.id, o.rev, o.name, o.c, o.rf, o.sx, o.l, o.reward, o.expires, o.state, o.hunter,
            o.why, o.side, o.ml, o.paid or "", o.map or "", o.ago or "")
    end
    -- paid (1.17.2) on the end only when a case gives one, as a client from before it never sends it
    if o.paid then
        return signed(GK, "W", 1, o.id, o.rev, o.name, o.c, o.rf, o.sx, o.l, o.reward, o.expires, o.state, o.hunter,
            o.why, o.side, o.ml, o.paid)
    end
    return signed(GK, "W", 1, o.id, o.rev, o.name, o.c, o.rf, o.sx, o.l, o.reward, o.expires, o.state, o.hunter, o.why,
        o.side, o.ml)
end

local function held(GK, poster, id)
    for _, o in ipairs(GK.PublicOrders()) do
        if o.poster == poster and o.id == id then return o end
    end
    return nil
end

--- Names a character could have, with no digit: Orc Ab, Orc Ac, ...
local function nameOf(prefix, i)
    return prefix .. " " .. string.char(65 + math.floor(i / 26), 97 + i % 26)
end

controlled("public orders: a peer's order is kept, and pledges make its pot; 0 takes one back", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK))
    local o = held(GK, KARI, 1)
    assert(o, "kept")
    eq(o.n, GANK)
    eq(o.reward, 200000)
    eq(o.why, "g")
    W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 1, 50000, 40))
    eq(GK.PublicPot(o), 250000)
    W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 1, 0, 40))
    eq(o.pot[EDVARD], nil, "taken back")
    eq(GK.PublicPot(o), 200000)
end, {
    { "taking back", "    if copper == 0 then", "    if false then", PO },
})

controlled("public orders: the poster's word goes, but never backwards, never older, never about someone else", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK))
    W.hearBoard(KARI, order(GK, { rev = 2, reward = 300000 }))
    local o = held(GK, KARI, 1)
    eq(o.reward, 300000, "a newer rev")
    W.hearBoard(KARI, order(GK, { rev = 2, reward = 100000 }))
    eq(o.reward, 300000, "the same rev is old news")
    W.hearBoard(KARI, order(GK, { rev = 3, name = "Other Orc" }))
    eq(o.n, GANK, "an order is about one player for good")
    eq(o.rev, 2)
    W.hearBoard(KARI, order(GK, { rev = 4, state = "x" }))
    eq(o.state, "x", "withdrawn")
    W.hearBoard(KARI, order(GK, { rev = 5, state = "o" }))
    eq(o.state, "x", "never open again")
end, {
    { "newer only", "if rev <= o.rev or RANK", "if RANK", PO },
    { "forward only", "RANK[state] < RANK[o.state] or ", "", PO },
    { "the same target", "        if target ~= o.n then return end", "", PO },
})

-- Each W is capped at LASTS from when it arrives, so a poster who said the order again with a later time kept it
-- up for good. Fails without the min: an order with an hour left took the second W's 48 hours (review of #47,
-- 2026-12-05).
controlled("public orders: a newer W never makes an order last longer, only shorter", function()
    local GK = boardOn()
    local first = time() + 3600
    W.hearBoard(KARI, order(GK, { expires = first }))
    local o = held(GK, KARI, 1)
    eq(o.expires, first)
    W.hearBoard(KARI, order(GK, { rev = 2, expires = time() + 48 * 3600 }))
    eq(o.rev, 2, "the rest of it is read")
    eq(o.expires, first, "not one second longer")
    W.hearBoard(KARI, order(GK, { rev = 3, expires = first - 600 }))
    eq(o.expires, first - 600, "sooner is the poster's to say")
end, {
    { "never longer", "math.min(o.expires or expires, expires), why, now", "expires, why, now", PO },
})

controlled("public orders: never on you, the poster, a guildie, a friend or our side - and that poster muted", function()
    local GK = boardOn()
    W.LIB.roster["Edvard Guild-Realm"] = { rankIndex = 5 }
    GK.IsFriend = function(key) return key == NICE end
    -- the Post window's words for each, in the game's (2026-12-05: "Not on the public board: a guildie." until then)
    eq(select(2, GK.PublicCanPost({ key = "Edvard Guild", rf = "Orc", l = 52 })), "They are a guildmate.")
    eq(select(2, GK.PublicCanPost({ key = NICE, rf = "Orc", l = 52 })), "They are on your friends list.")
    eq(select(2, GK.PublicCanPost({ key = "Hugh Human", rf = "Human", l = 52 })), "They are on your faction.")
    W.hearBoard(KARI, order(GK, { id = 1, name = ME }))
    W.hearBoard(KARI, order(GK, { id = 2, name = KARI }))
    W.hearBoard(KARI, order(GK, { id = 3, name = "Edvard Guild" }))
    W.hearBoard(KARI, order(GK, { id = 4, name = NICE }))
    eq(#GK.PublicOrders(), 0, "none kept")
    eq(GK.PublicStatus().stats.muted, 0, "nobody muted for these")
    W.hearBoard(EDVARD, order(GK, { id = 5, name = "Hugh Human", rf = "Human" }))
    eq(#GK.PublicOrders(), 0, "one of our side")
    W.hearBoard(EDVARD, order(GK, { id = 6 }))
    eq(#GK.PublicOrders(), 0, "and Edvard is not heard again")
    eq(GK.PublicStatus().stats.muted, 1)
end, {
    { "you", '    if key == Me() then return "you" end', "", PO },
    { "the poster", '    if key == poster then return "the poster" end', "", PO },
    { "a guildie", '    if LIB.KnownGuildie(key) then return "a guildie" end', "", PO },
    { "a friend", '    if GK.IsFriend and GK.IsFriend(key) then return "a friend" end', "", PO },
    { "our side", "if GK.EnemyRace(rf) == false or", "if false and", PO },
    { "the mute", 'if no == "our side" and GK.PublicMute then GK.PublicMute(who) end', "", PO },
})

-- One order on a player since 2026-12-01 (rule 2.6; the owner picked it of four guards, "Alle fire"): three posters
-- could each have one until then. Fails without it: a second poster's order was kept beside the first.
controlled("public orders: 3 open per poster, and one order on a player - the one posted first, on every client", function()
    local GK = boardOn()
    for i = 1, 4 do W.hearBoard(KARI, order(GK, { id = i, name = nameOf("Orc", i) })) end
    eq(#GK.PublicOrders(), 3, "Kari's fourth is not taken")
    local first = time() + GK.PUBLIC_LASTS - 8 * 3600
    W.hearBoard(EDVARD, order(GK, { id = 11, name = "Hunted Orc", expires = first }))
    W.hearBoard("Peer One", order(GK, { id = 12, name = "Hunted Orc", expires = first + 60 }))
    eq(#GK.PublicOrdersOn("Hunted Orc"), 1, "a second poster adds gold to the one up")
    eq(GK.PublicOrdersOn("Hunted Orc")[1].poster, EDVARD)
    -- one that says it went up before Edvard's, eight hours ago, heard only now: the one up stays (Daniel's review on
    -- #47, point 1: a sender sets its own expiry), and so does it against his "runs out in a second"
    W.hearBoard("Peer Two", order(GK, { id = 13, name = "Hunted Orc", expires = first - 60 }))
    W.hearBoard("Peer Three", order(GK, { id = 15, name = "Hunted Orc", expires = time() + 1 }))
    eq(#GK.PublicOrdersOn("Hunted Orc"), 1)
    eq(GK.PublicOrdersOn("Hunted Orc")[1].poster, EDVARD, "older than two posted at once: the one up stays")
    -- two posted at once: the one that went up first takes the place of the other, so every board ends with the same
    W.hearBoard("Peer Three", order(GK, { id = 16, name = "Fresh Orc", expires = time() + GK.PUBLIC_LASTS }))
    W.hearBoard("Peer Four", order(GK, { id = 17, name = "Fresh Orc", expires = time() + GK.PUBLIC_LASTS - 120 }))
    eq(#GK.PublicOrdersOn("Fresh Orc"), 1)
    eq(GK.PublicOrdersOn("Fresh Orc")[1].poster, "Peer Four", "the one posted first")
    W.hearBoard("Peer Five", order(GK, { id = 18, name = "Fresh Orc", expires = time() + GK.PUBLIC_LASTS }))
    eq(GK.PublicOrdersOn("Fresh Orc")[1].poster, "Peer Four", "one posted after it, at once: the first still stays")
    -- posting where one is up: the gold goes on it
    GK.char.foes["Hunted Orc"] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() - 60 }
    eq(select(2, GK.PublicCanPost({ key = "Hunted Orc", rf = "Orc", l = 52 })), "Someone has one on them: add your gold to it.")
    -- ours, posted after one we hear later: ours is withdrawn and says who was first
    GK.char.foes["Late Orc"] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() - 60 }
    local mine = assert(GK.PublicPost({ key = "Late Orc", rf = "Orc", l = 52 }, 10000, "c"))
    W.hearBoard(EDVARD, order(GK, { id = 14, name = "Late Orc", expires = mine.expires - 120 }))
    eq(mine.state, "x", "ours comes down")
    eq(mine.lostTo, EDVARD)
    eq(GK.PublicOrdersOn("Late Orc")[1].poster, EDVARD)
end, {
    { "per poster", "    if OpenOf(s, who) >= MAX_OPEN_PER_POSTER then return end", "", PO },
    { "one per target", "        if Earlier(other.expires or 0, other.poster, expires, who) then return end", "", PO },
    { "the first stays", "    if exp ~= exp2 then return exp < exp2 end", "    if exp ~= exp2 then return exp > exp2 end", PO },
    { "ours withdrawn", "            other.rev, other.lostTo = other.rev + 1, who", "            other.rev = other.rev + 1", PO },
    { "posting", '    if OpenOn(s, key, me) then return false, "Someone has one on them: add your gold to it." end', "", PO },
    { "two at once", "        if expires - LASTS < now - TOGETHER then return end\n", "", PO },
})

-- One we put gold on is weighed as any other (Daniel's review on #47, point 2; the owner, 2026-12-02: "bygg a og 2"):
-- kept for its backers alone, their board and everyone else's showed two orders on one player. It comes down for them
-- too, and says who was first (SayAll says pledges on open orders only). Fails without it: Edvard's order stayed on our
-- board alone.
controlled("public orders: one we backed comes down when one posted at once went up first, and says who was first", function()
    local GK = boardOn()
    local now = time()
    W.hearBoard(EDVARD, order(GK, { id = 21, name = "Fresh Orc", expires = now + GK.PUBLIC_LASTS }))
    assert(GK.PublicPledge(EDVARD, 21, 50000))
    W.hearBoard(KARI, order(GK, { id = 22, name = "Fresh Orc", expires = now + GK.PUBLIC_LASTS - 60 }))
    eq(#GK.PublicOrdersOn("Fresh Orc"), 1, "one order on them, as on every client")
    eq(GK.PublicOrdersOn("Fresh Orc")[1].poster, KARI, "the one posted first")
    local backed = held(GK, EDVARD, 21)
    assert(backed, "the one we backed is kept, to say why it came down")
    eq(backed.state, "x", "withdrawn for us too")
    eq(backed.lostTo, KARI, "and who was first")
end, {
    { "every client", "        if expires - LASTS < now - TOGETHER then return end\n",
      "        if expires - LASTS < now - TOGETHER then return end\n        if other.poster ~= Me() and Kept(other) then return end\n", PO },
    { "who was first", "            Close(other, \"x\", now)\n            other.lostTo = who\n", "            s.orders[Key(other.poster, other.id)] = nil\n", PO },
})

-- Never on someone more than 10 levels below the poster (rule 2.9, 2026-12-01): by the levels the order carries, and
-- for our own by ours and theirs as we see them. Fails without it: a 60's order on a 30 was kept and could be posted.
controlled("public orders: none on a player more than 10 levels below the poster; ?? and unknown are let through", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK, { id = 1, name = nameOf("Orc", 1), l = 39, ml = 50 }))
    eq(#GK.PublicOrdersOn(nameOf("Orc", 1)), 0, "11 below")
    W.hearBoard(KARI, order(GK, { id = 2, name = nameOf("Orc", 2), l = 40, ml = 50 }))
    eq(#GK.PublicOrdersOn(nameOf("Orc", 2)), 1, "10 below is fine")
    W.hearBoard(KARI, order(GK, { id = 3, name = nameOf("Orc", 3), l = -1, ml = 50 }))
    eq(#GK.PublicOrdersOn(nameOf("Orc", 3)), 1, "a skull is not below anyone")
    W.hearBoard(EDVARD, order(GK, { id = 4, name = nameOf("Orc", 4), l = "", ml = 60 }))
    eq(#GK.PublicOrdersOn(nameOf("Orc", 4)), 1, "an unknown level")
    GK.char.foes["Low Orc"] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() - 60 }
    eq(select(2, GK.PublicCanPost({ key = "Low Orc", rf = "Orc", l = 45 })), "They are more than 10 levels below you.")
    assert(GK.PublicCanPost({ key = "Low Orc", rf = "Orc", l = 50 }), "10 below us")
end, {
    { "heard", "    if TooFarBelow(f[16], f[9]) then return end", "", PO },
    { "posted", "    if TooFarBelow(UnitLevel and UnitLevel(\"player\"), t.l) then", "    if false then", PO },
    { "the gap", "and p - t > LEVEL_GAP", "and p - t > 100", PO },
    { "a skull", "and p > 0 and t > 0 and", "and", PO },
})

-- The level history (rule 5.3; the owner, 2026-12-02: "Build it now"). Every message carries its sender's level, and a
-- level no honest client says hides the sender (rule 5.4). These read the real messages, W, G, K and D as peers make
-- them, not the positions Public.lua reads them from. Fails without it: every level was believed.
controlled("public: a level said lower than before hides the sender; a claim said again at the kill's level does not", function()
    local GK = boardOn()
    for id = 1, 3 do W.hearBoard(KARI, order(GK, { id = id, name = nameOf("Orc", id), ml = 50 })) end
    W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 2, 10000, 44))
    W.advance(3600)
    W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 3, 10000, 47))
    -- his claim on order 1, made at 44 and said again since (PublicOrders.lua SayAll)
    W.hearBoard(EDVARD, signed(GK, "K", 1, KARI, 1, 44))
    eq(held(GK, KARI, 1).hunter, EDVARD, "a claim at the kill's level is read")
    eq(GK.PublicHidden(EDVARD), false)
    W.hearBoard(EDVARD, signed(GK, "D", 1, KARI, 2, EDVARD, 1, 46))
    eq(GK.PublicHidden(EDVARD), true, "46 after 47")
    eq(GK.db.publicHiddenWhy[EDVARD], "lower", "...and why, for Hidden players (#77)")
    eq(GK.PublicStatus().stats.levelLie, 1)
    W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 3, 0, 47))
    eq(held(GK, KARI, 3).pot[EDVARD].c, 10000, "nothing of his is read after")
end, {
    { "down", '        if not claim and said < top then return false, "lower" end\n', "" },
    { "why", 'said < top then return false, "lower" end', 'said < top then return false, "fast" end' },
    { "why, kept", "        GK.PublicHide(who, true, why)\n", "        GK.PublicHide(who, true)\n" },
    { "a claim's own level", 'local claim = letter == "K"', "local claim = false" },
    { "hidden", "        GK.PublicHide(who, true, why)\n", "" },
})

controlled("public: a level that rises faster than anyone levels hides the sender: 3 minutes a level below 20, 10 from it", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK, { id = 1, name = nameOf("Orc", 1), l = 15, ml = 10 }))
    W.advance(60)
    W.hearBoard(KARI, order(GK, { id = 2, name = nameOf("Orc", 2), l = 15, ml = 12 }))
    eq(GK.PublicHidden(KARI), false, "two at once: about to make the next, and a pile of quests handed in")
    W.advance(60)
    -- from 12 a minute ago a 13 would be fine; from 10 two minutes ago it is not, and 10 is what she is measured from
    W.hearBoard(KARI, order(GK, { id = 3, name = nameOf("Orc", 3), l = 15, ml = 13 }))
    eq(GK.PublicHidden(KARI), true, "a third two minutes after the first")
    eq(GK.db.publicHiddenWhy[KARI], "fast", "...and why, for Hidden players (#77)")
    W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 1, 10000, 30))
    W.advance(25 * 60)
    W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 2, 10000, 34))
    eq(GK.PublicHidden(EDVARD), false, "two at once, and two more in 25 minutes")
    W.advance(4 * 60)
    W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 1, 20000, 35))
    eq(GK.PublicHidden(EDVARD), true, "a fifth before half an hour is up")
    -- a message with no level is not read, and hides nobody: an honest client always has its own
    W.hearBoard("Peer One", order(GK, { id = 1, name = nameOf("Orc", 5), ml = "" }))
    eq(held(GK, "Peer One", 1), nil, "no level: not read")
    eq(GK.PublicStatus().stats.noLevel, 1)
    eq(GK.PublicHidden("Peer One"), false)
end, {
    { "the rate", '        if now >= t and said > Reachable(l, now - t) then return false, "fast" end\n', "" },
    { "why", 'Reachable(l, now - t) then return false, "fast" end', 'Reachable(l, now - t) then return false, "lower" end' },
    { "measured from", "said + BURST <= Reachable(l, now - t) then", "true then" },
    { "10 minutes from 20", "local LOW_LEVELS = 20", "local LOW_LEVELS = 100" },
    { "no level", "    if not said or said < 1 then return nil end\n", "    if not said then return true end\n" },
})

controlled("public: a level more than one away from what our own client shows hides the sender", function()
    local GK = boardOn()
    local levels = {}
    _G.UnitLevel = function(unit) return unit == "player" and 60 or levels[unit] end
    local ok, err = pcall(function()
        W.units.target, levels.target = KARI, 40
        W.hearBoard(KARI, order(GK, { id = 1, name = nameOf("Orc", 1), l = 40, ml = 41 }))
        eq(GK.PublicHidden(KARI), false, "one up: she may have made it since")
        W.units.mouseover, levels.mouseover = EDVARD, 30
        W.hearBoard(EDVARD, signed(GK, "K", 1, KARI, 1, 25))
        eq(GK.PublicHidden(EDVARD), false, "a claim said again at the kill's level")
        W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 1, 10000, 28))
        eq(GK.PublicHidden(EDVARD), true, "two below what we see")
        eq(GK.db.publicHiddenWhy[EDVARD], "seen", "...and why, for Hidden players (#77)")
        _G.IsInGroup = function() return true end
        W.units.party2, levels.party2 = "Peer One", 20
        W.hearBoard("Peer One", signed(GK, "G", 1, KARI, 1, 10000, 22))
        eq(GK.PublicHidden("Peer One"), true, "two above, in our group")
        W.units.target, levels.target = "Peer Two", -1     -- far above us: the game shows "??"
        W.hearBoard("Peer Two", signed(GK, "G", 1, KARI, 1, 10000, 60))
        eq(GK.PublicHidden("Peer Two"), false, "a skull says nothing")
    end)
    _G.IsInGroup = nil
    if not ok then error(err, 0) end
end, {
    { "what we see", '    if seen and (said > seen + 1 or (not claim and said < seen - 1)) then return false, "seen" end\n', "" },
    { "why", '(not claim and said < seen - 1)) then return false, "seen" end', '(not claim and said < seen - 1)) then return false end' },
    { "below what we see", " or (not claim and said < seen - 1)", "" },
    { "the group", "    if IsInGroup and IsInGroup() then\n", "    if false then\n" },
    { "a skull", "    return (l and l > 0) and l or nil\n", "    return l\n" },
})

controlled("public: the level history is kept in the saved file, 300 senders, the one heard longest ago going first", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK, { id = 1, name = nameOf("Orc", 1), ml = 50 }))
    W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 1, 10000, 20))
    local GK2 = boardOn({ db = GK.db })
    W.advance(GK.DAY)
    W.hearBoard(EDVARD, signed(GK2, "G", 1, KARI, 1, 20000, 45))
    eq(GK2.PublicHidden(EDVARD), false, "a day later: anything up")
    W.hearBoard(KARI, signed(GK2, "G", 1, EDVARD, 1, 10000, 49))
    eq(GK2.PublicHidden(KARI), true, "lower than she said in the session before")
    -- 300 senders kept: the 301st takes the place of the one heard longest ago
    for i = 1, 298 do
        W.hearBoard(nameOf("Peer", i), signed(GK2, "G", 1, KARI, 1, 10000, 30))
        W.advance(0.6)              -- 120 a minute from everyone together
    end
    eq(count(GK2.db.publicLevels), 300)
    W.advance(3601)                 -- the budgets' own 300 let go of those quiet for an hour
    W.hearBoard("Peer Last", signed(GK2, "G", 1, KARI, 1, 10000, 30))
    eq(count(GK2.db.publicLevels), 300)
    -- Kari was last heard in the session before: her lie keeps nothing of what it said
    eq(GK2.db.publicLevels[KARI], nil, "Kari, heard longest ago, went")
    assert(GK2.db.publicLevels["Peer Last"], "the new one is kept")
    assert(GK2.db.publicLevels[EDVARD], "Edvard, heard a day later, stays")
end, {
    { "kept", "    GK.db.publicLevels = type(GK.db.publicLevels) == \"table\" and GK.db.publicLevels or {}\n    local list = GK.db.publicLevels\n",
      "    local list = {}\n" },
    { "the cap", "        if n >= MAX_LEVELS and oldKey then list[oldKey] = nil end\n", "" },
    { "heard longest ago", "if not oldest or at2 < oldest then", "if not oldest or at2 > oldest then" },
})

-- Money given to someone we owe pays the oldest debt first (Mail.lua, GK.GaveMoney), whichever board it is on. Fails
-- without it: the guild's debt from an hour ago was paid ahead of the public one from three days ago, because the public
-- ones were put after the guild's (review of #47, 2026-12-05). Guild.lua is not in this boot: its list is a stand-in.
controlled("mail: money given pays the oldest debt first, the guild's or the public board's", function()
    local GK = boot({ me = ME })
    local paid = {}
    local guild = { n = "Guild Orc", doneAt = time() - 3600 }
    local public = { n = "Public Orc", owed = { t = time() - 3 * GK.DAY } }
    GK.Owed = function() return guild.paid and {} or { { o = guild, share = 50000, to = EDVARD } } end
    GK.PublicOwed = function() return public.paid and {} or { { o = public, share = 50000, to = EDVARD, public = true } } end
    local function Paid(o, how) o.paid, o.how, paid[#paid + 1] = true, how, o.n end
    GK.PayShare, GK.PublicPaid = Paid, Paid
    W.loadFile("UI/Mail.lua", GK)
    GK.GaveMoney(EDVARD, 50000)
    eq(#paid, 1, "one share's worth")
    eq(paid[1], "Public Orc", "the older debt, though it is the public board's")
    -- gold seen going says so: only that lifts the unpaid lock (rule 4.4, 1.17.2), and the card's Paid button never does
    eq(public.how, "s", "paid with gold")
    GK.GaveMoney(EDVARD, 50000)
    eq(paid[2], "Guild Orc", "then the next")
end, {
    { "oldest first", "        if ta ~= tb then return ta < tb end\n", "", "UI/Mail.lua" },
    { "gold seen", '        Pay(e, "s")', "        Pay(e)", "UI/Mail.lua" },
})

--- The public board's pages (UI/PublicBoard.lua) over a booted board, with stand-ins for what other UI files give it.
local function boardPages(GK)
    GK.Ago = GK.Ago or function() return "3 days ago" end
    GK.Describe = GK.Describe or function() return "" end
    GK.MoneyText = GK.MoneyText or function(c) return tostring(c) end
    W.loadFile("UI/PublicBoard.lua", GK)
    return GK
end

-- A public order's note (rule 2.11, #124): racist slurs show as one * per character and the rest as written, the usual
-- dodges caught, and a harmless word that holds one kept whole. Each control cuts one way of reading out of Censor.lua.
controlled("public orders: a note's slurs show as *, the rest as written", function()
    local GK = boot()
    local function Hidden(s, want)
        local out, n = GK.CensorNote(s)
        eq(out, want, s)
        eq(n > 0, want ~= s, s .. ": counted")
    end
    Hidden("Camps the flight master", "Camps the flight master")
    Hidden("dirty nigger camper", "dirty ****** camper")
    Hidden("N1GG3R!!", "******!!")
    Hidden("n.i.g.g.e.r", "***********")
    Hidden("n i g g e r lol", "* * * * * * lol")
    Hidden("n" .. string.char(209, 150) .. "gger", "******")         -- a Cyrillic i
    Hidden("stupid spic", "stupid ****")
    Hidden("rag head", "*** ****")
    Hidden("чурка", "*****")
    Hidden("жид", "***")
    -- kept: a harmless word with one inside, the same letters across two words, one that is a slur only alone
    Hidden("he sniggered", "he sniggered")
    Hidden("this pic", "this pic")
    Hidden("raccoon", "raccoon")
    Hidden("Kevin Iggy", "Kevin Iggy")
    Hidden("ожидать", "ожидать")
    Hidden("хачапури", "хачапури")
    eq(GK.CensorNote(nil), nil)
    eq(GK.CensorNote(""), nil)
end, {
    { "a slur inside a word", '"n+i+g+g+[aeiouhyrz]", ', "", "Core/Censor.lua" },
    { "digits for letters", '["0"] = "o", ["1"] = "i", ["3"] = "e",', '["0"] = "o",', "Core/Censor.lua" },
    { "look-alike letters", "local l, y = LOOKS[c], CYR[c]", "local l, y = nil, CYR[c]", "Core/Censor.lua" },
    { "signs stepped over", "        return nil" .. NL .. "    end" .. NL .. "    -- the signs of two",
        '        return "#", "#"' .. NL .. "    end" .. NL .. "    -- the signs of two", "Core/Censor.lua" },
    { "letters one by one", "        if j - i >= 3 then", "        if false then", "Core/Censor.lua" },
    { "two words", "if words[i].lat:find(pair[1]) and words[i + 1].lat:find(pair[2]) then", "if false then",
        "Core/Censor.lua" },
    { "a harmless word", 'local FINE = { "^s+n+i+g+g+e+r+" }', "local FINE = {}", "Core/Censor.lua" },
    { "a whole word only", 'for i, p in ipairs(WHOLE) do WHOLE[i] = "^" .. p .. "$" end', "", "Core/Censor.lua" },
    { "a Russian whole word", "if WHOLE_CYR[cyr] then return true end", "", "Core/Censor.lua" },
})

-- Its note on the wire (rule 2.11): a peer's kept with its slurs hidden whatever client wrote it, and said once.
controlled("public orders: a peer's note is kept with its slurs hidden, and said once", function()
    local GK = boardPages((boardOn()))
    W.hearBoard(KARI, order(GK, { note = "dirty nigger camps Tarren Mill" }))
    local o = assert(held(GK, KARI, 1), "kept")
    eq(o.note, "dirty ****** camps Tarren Mill")
    local said
    for _, l in ipairs(GK.PublicCard(KARI, 1).lines) do
        if l:find("^Note: ") then said = l end
    end
    eq(said, "Note: dirty ****** camps Tarren Mill", "on its card")
    W.hearBoard(KARI, order(GK, { rev = 2, note = "something else" }))
    eq(o.rev, 2)
    eq(o.note, "dirty ****** camps Tarren Mill", "said once")
    W.hearBoard(EDVARD, order(GK, { name = "Other Orc" }))
    local other = assert(held(GK, EDVARD, 1), "an order from a client before notes")
    eq(other.note, nil)
end, {
    { "hidden as it arrives", "local note = GK.CensorNote and GK.CensorNote(f[20]) or nil", "local note = f[20]", PO },
    { "said once", "        if not o.note then o.note = note end", "        o.note = note", PO },
    { "on the card", '    if o.note then Say("Note", o.note) end', "", "UI/PublicBoard.lua" },
})

-- And ours: hidden as it goes up, said only while it is open (a claim's hunter needs the room), and cut to what one
-- send holds, between two characters.
controlled("public orders: ours - its note goes out with slurs hidden, only while open, and cut to one send", function()
    local GK = boardPages((boardOn()))
    GK.char.foes[GANK] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() - 60 }
    local o = assert(GK.PublicPost({ key = GANK, rf = "Orc", l = 52 }, 0, "c", "Camps; the nigger at the FP"))
    eq(o.note, "Camps, the ****** at the FP")
    local function LastW()
        local last
        for _, m in ipairs(W.boardSent) do
            local body = m.text:match("^(.*);%x%x%x%x%x%x%x%x$") or m.text
            if body:sub(1, 4) == "W;1;" then last = body end
        end
        return last
    end
    W.advance(5)
    local w = assert(LastW(), "said")
    eq(select(2, w:gsub(";", ";")), 19, "twenty fields")
    eq(w:sub(-#o.note - 1), ";" .. o.note, "the note last")
    -- beside a name too long for the rest (no real one is): as much of it as fits, cut between characters
    W.boardSent = {}
    o.n = string.rep(string.char(208, 175), 60)
    o.note = string.rep(string.char(208, 182), 48)
    W.advance(20 * 60)
    w = assert(LastW(), "said again, its note cut to fit")
    assert(#w + 9 <= 255, #w)
    local tail = w:match(";([^;]*)$")
    assert(#tail > 0 and #tail % 2 == 0 and o.note:sub(1, #tail) == tail, tail)
    -- claimed: said without it
    o.n, o.note = GANK, "Camps at the FP"
    W.boardSent = {}
    W.hearBoard(EDVARD, signed(GK, "K", 1, ME, o.id, 45))
    W.advance(5)
    w = assert(LastW(), "claimed, said")
    assert(not w:find("Camps", 1, true), w)
end, {
    { "hidden as it goes up", "note = GK.CensorNote and GK.CensorNote(GK.Clean(note, NOTE_BYTES)) or nil",
        "note = GK.Clean(note, NOTE_BYTES)", PO },
    { "cut to one send", "            if #note > room then note = LIB.Sanitize(note, room) end", "", PO },
    { "only while open", 'local note = o.state == "o" and o.note or nil', "local note = o.note", PO },
})

-- The public board's rules (2026-12-05: "info så de kan vite hvorfor de ikke kan legge ut en order", the owner): each
-- number on the sheet is the rule's own, so a rule changed is a sheet changed. Fails without GK.PUBLIC_RULES: no
-- sheet; with a number written into the words, the controls that change a rule pass.
controlled("public board rules: the sheet tells the rules' own numbers, in the notes' window", function()
    local GK = boardPages((boardOn()))
    local shown
    GK.ShowNotes = function(head, sub, p) shown = { head = head, sub = sub, p = p } end      -- Letters.lua's
    GK.OpenPublicRules()
    assert(shown, "the rules open")
    eq(shown.head, "Public board rules")
    local said, heads = {}, {}
    for _, part in ipairs(shown.p[2]) do
        heads[#heads + 1] = part[1]
        for _, point in ipairs(part[2]) do said[point[1]] = point[2] end
    end
    eq(table.concat(heads, "|"), "Posting|Adding gold|Claims and paying|Scores")
    eq(said["Who can be a target"], "Players who killed you or a guildmate in the last 7 days.")
    eq(said["Who can't"], "Guildmates, friends, players on your faction, and anyone more than 10 levels below you.")
    eq(said["How many"], "Up to 3 orders at a time, and 5 new ones a day.")
    eq(said["Reward"], "Up to 50 gold. An order lasts 7 days.")
    eq(said["After a claim"], "Nobody can post an order on that player for 24 hours.")
    eq(said["Backing an order"], "Up to 10 gold from each player, and up to 10 players on one order.")
    eq(said["Unpaid bounties"], "If you owe a bounty for 3 days and haven't paid or answered it, you can't post orders "
        .. "or add gold until you do. Paying means sending the gold by mail or trade from the character that owes it. "
        .. "Marking it as paid isn't enough.")
    eq(said["Refusing to pay"], "If you refuse to pay more than half of your bounties in the last 7 days (at least 3), "
        .. "you can't post orders or add gold for a while.")
end, {
    { "the numbers", "GK.PUBLIC_RULES = {", "GK.PUBLIC_RULES_ = {", PO },
    { "how many", "local MAX_OPEN_PER_POSTER = 3", "local MAX_OPEN_PER_POSTER = 4", PO },
    { "the pause", "local PAUSE = 24 * 3600", "local PAUSE = 12 * 3600", PO },
    { "a pledge", "local MAX_PLEDGE = 10 * 10000", "local MAX_PLEDGE = 5 * 10000", PO },
    { "the refusals", "local REFUSE_MIN = 3", "local REFUSE_MIN = 4", PO },
})

-- Rules at the tabs' right end on the public board's two views, and on no other (2026-12-05). Fails without
-- def.rules: the board's pages had no way to their rules.
controlled("ledger: Rules on Kill orders > Public and Leaderboard > Public, and on no other view", function()
    local GK = bootLedger()
    GK.SetPublicBoard(true)
    W.advance(1)
    local function rules(name, view)
        local def = page(GK, name)
        def.setView(view)
        return def.rules ~= nil and def.rules() or false
    end
    eq(rules("Kill orders", "public"), true)
    eq(rules("Leaderboard", "public"), true)
    for _, v in ipairs({ "guild", "mine", "done" }) do eq(rules("Kill orders", v), false, v) end
    eq(rules("Leaderboard", "week"), false)
    eq(rules("Leaderboard", "all"), false)
end, {
    { "Kill orders", '      rules = function() return ordersPage.view == "public" end,', "", "UI/Window.lua" },
    { "Leaderboard", '      rules = function() return LeaderView() == "public" end,', "", "UI/Window.lua" },
})

-- A public order's card says how its poster has paid out this past week (rule 4.7, 2026-12-01), as this client heard
-- it: a claim under a day old is not yet unpaid. Fails without it: the card had no such line.
controlled("public orders: a poster's record - paid of claimed this past week, a fresh claim not counted", function()
    local GK = boardPages((boardOn()))
    eq(select(2, GK.PublicPosterRecord(KARI)), 0, "nothing heard")
    for i = 1, 3 do W.hearBoard(KARI, order(GK, { id = i, name = nameOf("Orc", i) })) end
    W.hearBoard(KARI, order(GK, { id = 1, rev = 2, name = nameOf("Orc", 1), state = "c", hunter = EDVARD }))
    W.hearBoard(KARI, order(GK, { id = 2, rev = 2, name = nameOf("Orc", 2), state = "c", hunter = EDVARD }))
    eq(select(2, GK.PublicPosterRecord(KARI)), 0, "claimed just now: not unpaid yet")
    W.advance(GK.DAY + 60)
    W.hearBoard(KARI, order(GK, { id = 2, rev = 3, name = nameOf("Orc", 2), state = "p", hunter = EDVARD,
        expires = time() + 3600 }))
    local paid, claimed = GK.PublicPosterRecord(KARI)
    eq(paid, 1)
    eq(claimed, 2, "one paid, one claimed a day ago and not")
    local card = GK.PublicCard(KARI, 3)
    local said
    for _, l in ipairs(card.lines) do if l:find("^Paid out:") then said = l end end
    eq(said, "Paid out: 1 of 2 claims this past week")
    -- drawn as the guild's poster (2026-12-01, "litt kjedelig design"): three tiles, the order's facts, and the pot
    local rich = card.rich
    eq(rich and rich.kicker, "Public order")
    eq(rich.tiles[1][2], "Bounty")
    eq(rich.tiles[2][2], "Runs out")
    eq(rich.tiles[3][1], "1/2", "the poster's record in a tile")
    eq(rich.sections[1].head, "The order")
    eq(rich.sections[1].rows[1][1], "Posted by")
    eq(rich.sections[2], nil, "no pot section with the poster's gold alone")
    W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 3, 50000, 40))
    rich = GK.PublicCard(KARI, 3).rich
    eq(rich.sections[2] and rich.sections[2].head, "The pot", "a pledge: the pot gets its section")
    eq(#rich.sections[2].rows, 2, "the poster's reward and Edvard's pledge")
end, {
    { "the poster", "    d.rich = RichOrder(o, mine, d, facts)", "", "UI/PublicBoard.lua" },
    { "paid", '            if o.state == "p" and not o.notPaid then', '            if false then', PO },
    { "a day", "            elseif o.state == \"p\" or (o.state == \"c\" and age >= PAID_AFTER) then",
      "            elseif o.state == \"p\" or o.state == \"c\" then", PO },
})

-- "This past week" is a week (Daniel's review on #47, 2026-12-01, point 4): an order we backed is kept 30 days, and the
-- poster's record counted all of it. Fails without it: a claim paid eight days ago still read as 1 of 1.
controlled("public orders: a poster's record counts this past week only, though we keep what we backed a month", function()
    local GK = boardPages((boardOn()))
    W.hearBoard(KARI, order(GK, { id = 1, name = nameOf("Orc", 1) }))
    assert(GK.PublicPledge(KARI, 1, 50000))
    W.hearBoard(EDVARD, signed(GK, "K", 1, KARI, 1, 45))
    W.hearBoard(KARI, order(GK, { id = 1, rev = 2, name = nameOf("Orc", 1), state = "p", hunter = EDVARD,
        expires = time() + 3600 }))
    local paid, claimed = GK.PublicPosterRecord(KARI)
    eq(paid, 1, "paid just now")
    eq(claimed, 1)
    W.advance(8 * GK.DAY)
    assert(held(GK, KARI, 1), "we backed it, so it is kept")
    paid, claimed = GK.PublicPosterRecord(KARI)
    eq(claimed, 0, "eight days ago is not this past week")
    eq(paid, 0)
end, {
    { "a week", "        if o.poster == poster and age < KEEP_CLOSED then\n", "        if o.poster == poster then\n", PO },
})

-- Rule 4.4 on the public board (picked 2026-11-30, built 2026-12-01): a share owed 3 days with no answer stops our own
-- new public orders; paid, or "I won't pay", lifts it. Fails without it: posting went on with the debt unanswered.
controlled("public orders: a share owed 3 days with no answer stops new orders; paying or refusing lifts it", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK, { id = 1, name = nameOf("Orc", 1) }))
    assert(GK.PublicPledge(KARI, 1, 50000))
    W.hearBoard(EDVARD, signed(GK, "K", 1, KARI, 1, 45))
    local o = held(GK, KARI, 1)
    assert(o.owed, "we owe Edvard our pledge")
    local t = { key = GANK, rf = "Orc", l = 52 }
    GK.char.foes[GANK] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() - 60 }
    assert(GK.PublicCanPost(t), "a fresh debt stops nothing")
    W.advance(3 * GK.DAY + 60)
    GK.char.foes[GANK].lastDeath = time() - 60
    eq(select(2, GK.PublicCanPost(t)), "You owe Edvard a public bounty from 3 days ago: pay it, or answer it on its card.")
    GK.PublicRefuse(o)
    assert(GK.PublicCanPost(t), "I won't pay: a dispute, never a lock (rule 4.5)")
    o.owed.refused = nil
    -- marked paid by hand: still stopped, and it says how out, since 1.17.2 ("vi burde jo nekte litt brukere å sende ut",
    -- the owner, 2026-12-13)
    GK.PublicPaid(o)
    local byHand = "You marked your bounty to Edvard as paid, but this character never sent them gold: mail or trade it."
    eq(select(2, GK.PublicCanPost(t)), byHand)
    W.hearBoard("Peer Two", order(GK, { id = 1, name = nameOf("Orc", 3) }))
    eq(select(2, GK.PublicPledge("Peer Two", 1, 10000)), byHand, "no new gold either")
    -- the gold seen going (Mail.lua, GK.GaveMoney): lifted
    assert(GK.PublicPaid(o, "s"), "gold sent after a mark by hand still counts")
    assert(GK.PublicCanPost(t), "paid with gold")
    assert(GK.PublicPledge("Peer Two", 1, 10000), "and gold again")
end, {
    { "the lock", "        if d and not d.refused and not (d.paid and d.by ~= \"m\") and now - (d.t or now) >= OWED_LOCK then return d end",
      "        if false then return d end", PO },
    { "gold only", "        if d and not d.refused and not (d.paid and d.by ~= \"m\") and now - (d.t or now) >= OWED_LOCK then return d end",
      "        if d and not d.refused and not d.paid and now - (d.t or now) >= OWED_LOCK then return d end", PO },
    { "no gold", "    if copper > 0 then\n        local debt = OwnDebt(s, now)", "    if false then\n        local debt = OwnDebt(s, now)", PO },
    { "sent counts", '    how = how == "s" and "s" or "m"', '    how = "m"', PO },
    { "three days", "local OWED_LOCK = 3 * GK.DAY", "local OWED_LOCK = 30 * GK.DAY", PO },
})

-- Rule 4.4 on every client (1.17.2; the owner, 2026-12-13, on a CurseForge comment that nobody pays: "vi burde jo nekte
-- litt brukere å sende ut. for "reputation" har ikke så veldig mye å si", then "Av seg selv"): a poster whose order with
-- their own gold on it was claimed 3 days ago, and who never sent the gold by mail or trade as their own client saw it,
-- posts and backs nothing on our board. Marked paid by hand is not enough; a refusal counts in rule 4.8 instead; a paid
-- order from a client from before the field counts as paid. Fails without it: a poster who ignored a claim went on
-- posting on every board.
controlled("public orders: a poster who never sent a bounty is held by every client from 3 days on, till the gold goes", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK, { id = 1, name = nameOf("Orc", 1) }))
    W.hearBoard(EDVARD, signed(GK, "K", 1, KARI, 1, 45))
    W.advance(GK.DAY)
    W.hearBoard(KARI, order(GK, { id = 2, name = nameOf("Orc", 2) }))
    assert(held(GK, KARI, 2), "a day after the claim: nothing yet")
    W.advance(2 * GK.DAY + 60)
    W.hearBoard(KARI, order(GK, { id = 3, name = nameOf("Orc", 3) }))
    eq(held(GK, KARI, 3), nil, "3 days on and never paid: her new order is not taken")
    W.hearBoard("Peer Five", order(GK, { id = 1, name = nameOf("Orc", 15) }))
    W.hearBoard(KARI, signed(GK, "G", 1, "Peer Five", 1, 10000, 50))
    eq(held(GK, "Peer Five", 1).pot[KARI], nil, "...nor her new gold")
    -- marked paid by hand: still held
    W.hearBoard(KARI, order(GK, { id = 1, rev = 2, name = nameOf("Orc", 1), state = "p", hunter = EDVARD, paid = "m" }))
    W.hearBoard(KARI, order(GK, { id = 4, name = nameOf("Orc", 4) }))
    eq(held(GK, KARI, 4), nil, "marked paid by hand: still not taken")
    -- her gold seen going to the hunter: taken again
    W.hearBoard(KARI, order(GK, { id = 1, rev = 3, name = nameOf("Orc", 1), state = "p", hunter = EDVARD, paid = "s" }))
    W.hearBoard(KARI, order(GK, { id = 5, name = nameOf("Orc", 5) }))
    assert(held(GK, KARI, 5), "paid with gold: taken")
    W.hearBoard(KARI, signed(GK, "G", 1, "Peer Five", 1, 10000, 50))
    eq(held(GK, "Peer Five", 1).pot[KARI] ~= nil, true, "...and her gold")
    -- a client from before the field: its paid says nothing either way, so it counts as paid
    W.hearBoard("Peer Four", order(GK, { id = 1, name = nameOf("Orc", 6) }))
    W.hearBoard(EDVARD, signed(GK, "K", 1, "Peer Four", 1, 45))
    W.hearBoard("Peer Four", order(GK, { id = 1, rev = 2, name = nameOf("Orc", 6), state = "p", hunter = EDVARD }))
    -- none of the poster's own gold on it: nothing owed
    W.hearBoard("Peer Six", order(GK, { id = 1, name = nameOf("Orc", 7), reward = 0 }))
    W.hearBoard(EDVARD, signed(GK, "K", 1, "Peer Six", 1, 45))
    -- refused by its poster: rule 4.8's to count, and one of one is under its floor
    W.hearBoard("Peer Seven", order(GK, { id = 1, name = nameOf("Orc", 8) }))
    W.hearBoard(EDVARD, signed(GK, "K", 1, "Peer Seven", 1, 45))
    W.hearBoard("Peer Seven", signed(GK, "D", 1, "Peer Seven", 1, EDVARD, 1, 50))
    W.advance(3 * GK.DAY + 60)
    W.hearBoard("Peer Four", order(GK, { id = 2, name = nameOf("Orc", 9) }))
    assert(held(GK, "Peer Four", 2), "paid by a client from before the field: taken")
    W.hearBoard("Peer Six", order(GK, { id = 2, name = nameOf("Orc", 10) }))
    assert(held(GK, "Peer Six", 2), "none of her own gold on it: taken")
    W.hearBoard("Peer Seven", order(GK, { id = 2, name = nameOf("Orc", 11) }))
    assert(held(GK, "Peer Seven", 2), "refused, not ignored: taken")
end, {
    { "orders", "    if Unpaid(who, now) then return end                  -- rule 4.4, a bounty of theirs never sent (1.17.2)\n",
      "", PO },
    { "gold", "(Refuser(who) or Unpaid(who))", "(Refuser(who))", PO },
    { "three days", "and age >= OWED_LOCK and age < KEEP_CLOSED", "and age < KEEP_CLOSED", PO },
    { "by hand", '(o.state == "c" or (o.state == "p" and o.paidBy == "m"))', '(o.state == "c")', PO },
    { "how heard", '        if state == "p" then o.paidBy = paidBy end\n', "", PO },
    { "older client", '(o.state == "c" or (o.state == "p" and o.paidBy == "m"))',
      '(o.state == "c" or (o.state == "p" and o.paidBy ~= "s"))', PO },
    { "her own gold", "if o.poster == who and (o.reward or 0) > 0 and o.hunter", "if o.poster == who and o.hunter", PO },
    { "refused", " and not (o.disputes and o.disputes[who])", "", PO },
})

-- Ours under rule 4.4 on every client (1.17.2): our claimed order with gold on it is said again for the week, with how it
-- was paid, so a client that heard the claim but missed our paid learns it; marked by hand, our card says we still owe;
-- and a bounty every client holds against us stops our own posting, even where our own debt is gone. Fails without it:
-- our paid went out once, and a client that missed it held us for a week.
controlled("public orders: ours - a claimed order said again for a week with how it was paid, and held as others hold it", function()
    local GK = boardPages((boardOn()))
    local function Foe(key) GK.char.foes[key] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() - 60 } end
    Foe(GANK)
    local o = assert(GK.PublicPost({ key = GANK, rf = "Orc", l = 52 }, 200000, "c"))
    o.at = nil              -- one of ours from before orders said when (rule 2.10): paid alone on the end, as 1.17.2 said it
    W.hearBoard(EDVARD, signed(GK, "K", 1, ME, o.id, 45))
    eq(o.state, "c")
    assert(o.owed, "we owe Edvard our reward")
    local function Ws(id, tail)
        local head, n = "W;1;" .. id .. ";", 0
        for _, m in ipairs(W.boardSent) do
            local body = m.text:match("^(.*);%x%x%x%x%x%x%x%x$") or m.text
            if body:sub(1, #head) == head and body:sub(-#tail) == tail then n = n + 1 end
        end
        return n
    end
    -- by hand: said paid with m, and the card says we still owe
    W.boardSent = {}
    GK.PublicPaid(o)
    W.advance(5)
    eq(Ws(o.id, ";m"), 1, "said: paid, by hand")
    eq(o.state, "p")
    local owe
    for _, l in ipairs(GK.PublicCard(ME, o.id).lines) do
        if l:find("You marked it paid, but this character never sent them gold. Mail or trade it, or say you won't pay.", 1, true) then owe = l end
    end
    assert(owe and owe:find("^You owe:"), tostring(owe))
    -- the gold seen going: said again, now with s, and again with our orders for the week
    W.boardSent = {}
    assert(GK.PublicPaid(o, "s"))
    W.advance(5)
    eq(Ws(o.id, ";m"), 0)
    eq(Ws(o.id, ";s"), 1, "said: paid with gold")
    W.boardSent = {}
    W.advance(20 * 60)
    assert(Ws(o.id, ";s") >= 1, "said again with ours, for a client that missed it")
    -- another of ours, claimed and left: every client holds it, so we do too, though our own debt is gone
    Foe("Other Orc")
    local o2 = assert(GK.PublicPost({ key = "Other Orc", rf = "Orc", l = 52 }, 200000, "c"))
    W.hearBoard(EDVARD, signed(GK, "K", 1, ME, o2.id, 45))
    W.advance(3 * GK.DAY + 60)
    o2.owed = nil
    Foe("Third Orc")
    local _, why = GK.PublicCanPost({ key = "Third Orc", rf = "Orc", l = 52 })
    assert(why and why:find("^You never sent Edvard the bounty for "), tostring(why))
    -- past the week: no longer said
    W.advance(5 * GK.DAY)
    W.boardSent = {}
    W.advance(20 * 60)
    eq(Ws(o.id, ";s"), 0, "a week after the claim: not said again")
end, {
    { "said again", '        elseif o.poster == me and (o.state == "c" or o.state == "p") and o.hunter and (o.reward or 0) > 0',
      "        elseif false", PO },
    { "the week", "            and now - (o.closedAt or now) < KEEP_CLOSED then\n            -- our claimed order with gold",
      "            then\n            -- our claimed order with gold", PO },
    { "how said", '    elseif o.paidBy then\n        text = text .. ";" .. o.paidBy\n', "", PO },
    { "gold after a mark", '    if d.paid and not (how == "s" and d.by == "m") then return false end', "    if d.paid then return false end", PO },
    { "ours held", "    local unsent = not debt and Unpaid(me, now)\n    if debt or unsent then return false, DebtWhy(debt, unsent) end\n"
      .. "    -- refused too much of what we owed this past week (rule 4.8): no new orders",
      "    local unsent = nil\n    if debt or unsent then return false, DebtWhy(debt, unsent) end\n"
      .. "    -- refused too much of what we owed this past week (rule 4.8): no new orders", PO },
    { "the card", '        if d0.paid and d0.by == "m" then', "        if false then", "UI/PublicBoard.lua" },
})

-- A claim we never believed, marked paid by hand first: still ours to refuse (GK.PublicRefuse, the mailbox's Won't pay).
-- Fails without it: "it's stuck on my mail every time I open it, asking me to pay it" (a player on CurseForge,
-- 2026-12-14), and from three days on every client held us, with no way out but the gold.
controlled("public orders: a bounty only marked paid can still be refused - it leaves the mailbox, and nothing holds us", function()
    local GK = boardPages((boardOn()))
    local function Foe(key) GK.char.foes[key] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() - 60 } end
    Foe(GANK)
    local o = assert(GK.PublicPost({ key = GANK, rf = "Orc", l = 52 }, 200000, "c"))
    W.hearBoard(EDVARD, signed(GK, "K", 1, ME, o.id, 45))
    eq(o.state, "c")
    -- Paid by hand: still owed, and its card offers the refusal
    assert(GK.PublicPaid(o))
    eq(#GK.PublicOwed(), 1, "a mark by hand pays nothing")
    local d = GK.PublicCard(ME, o.id)
    eq(d.buttons[1] and d.buttons[1][1], "I won't pay")
    -- refused: off the mailbox's card, said on the board, and our card says so
    W.boardSent = {}
    assert(GK.PublicRefuse(o), "refused after a mark by hand")
    W.advance(5)
    eq(#GK.PublicOwed(), 0, "off the mailbox's card")
    local want, said = ("D;1;%s;%d;%s;1;"):format(o.poster, o.id, o.hunter), false
    for _, m in ipairs(W.boardSent) do
        if m.text:sub(1, #want) == want then said = true end
    end
    assert(said, "the dispute said on the board")
    local card = table.concat(GK.PublicCard(ME, o.id).lines, "|")
    assert(card:find("You said you won't pay", 1, true), card)
    -- three days on, nothing holds us
    W.advance(3 * GK.DAY + 60)
    Foe("Other Orc")
    local ok, why = GK.PublicCanPost({ key = "Other Orc", rf = "Orc", l = 52 })
    assert(ok, tostring(why))
    -- gold our client saw go is paid for good
    local o2 = assert(GK.PublicPost({ key = "Other Orc", rf = "Orc", l = 52 }, 200000, "c"))
    W.hearBoard(EDVARD, signed(GK, "K", 1, ME, o2.id, 45))
    assert(GK.PublicPaid(o2, "s"))
    assert(not GK.PublicRefuse(o2), "gold sent: no refusal after it")
    eq(o2.owed.by, "s")
end, {
    { "after a mark", '    if o.owed.paid and o.owed.by ~= "m" then return false end', "    if o.owed.paid then return false end", PO },
    { "gold is final", ' and o.owed.by ~= "m" then return false end', " and false then return false end", PO },
    { "the mark cleared", "    o.owed.paid, o.owed.by = nil, nil", "    local _ = nil", PO },
    { "the card's answer", '    elseif d0 and d0.paid and d0.by == "m" then', "    elseif false then", "UI/PublicBoard.lua" },
})

-- Rule 3.6, choice 14 (the owner's draft A, Daniel agrees, 2026-12-01): a claimer more than 10 levels under the target
-- in red, with both levels and the gap, as the claim and the order say them. Fails without it: no level was kept.
controlled("public orders: a claimer more than 10 levels under the target shows in red, with the levels, never as proof", function()
    local GK = boardPages((boardOn()))
    W.hearBoard(KARI, order(GK, { id = 1, name = nameOf("Orc", 1), l = 55, ml = 55 }))
    W.hearBoard(KARI, order(GK, { id = 2, name = nameOf("Orc", 2), l = 55, ml = 55 }))
    W.hearBoard(EDVARD, signed(GK, "K", 1, KARI, 1, 40))
    W.hearBoard("Peer One", signed(GK, "K", 1, KARI, 2, 50))
    local gap, h, lvl = GK.PublicClaimGap(held(GK, KARI, 1))
    eq(gap, 15, "40 claiming a 55")
    eq(h, 40)
    eq(lvl, 55)
    eq(GK.PublicClaimGap(held(GK, KARI, 2)), nil, "5 under is nothing to show")
    local said
    for _, l in ipairs(GK.PublicCard(KARI, 1).lines) do if l:find("^Level:") then said = l end end
    assert(said and said:find("Edvard is 15 levels below the target %(40 against 55%)%."), tostring(said))
    assert(said:find("|cff", 1, true), "in red")
    for _, l in ipairs(GK.PublicCard(KARI, 2).lines) do assert(not l:find("^Level:"), "no level line at 5 under") end
end, {
    { "the gap", "or t - h <= CLAIM_GAP then return nil end", "then return nil end", PO },
    { "the level kept", "o.hunter, o.claim = who, { h = who, t = now, heard = true, l = GK.ValidLevel(f[5]) }",
      "o.hunter, o.claim = who, { h = who, t = now, heard = true }", PO },
})

-- A dispute on both sides (rule 4.6, 2026-12-01: Daniel's proposal, and the owner's "burde både hunter og den som
-- disputer få mark?" - yes, as counts of totals): said on the channel, read only from someone with gold on that order
-- and only for its hunter, taken back by paying. Fails without it: disputes were never sent, and nothing showed on either.
controlled("public orders: a dispute shows on both, as counts, only from someone with gold on it, and paying takes it back", function()
    local GK = boardPages((boardOn()))
    W.hearBoard(KARI, order(GK, { id = 1, name = GANK }))
    W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 1, 50000, 40))
    W.hearBoard("Peer One", signed(GK, "K", 1, KARI, 1, 45))
    W.hearBoard("Peer Two", signed(GK, "D", 1, KARI, 1, "Peer One", 1, 40))
    eq(select(2, GK.PublicHunterRecord("Peer One")), 0, "no gold on it: no dispute")
    W.hearBoard(EDVARD, signed(GK, "D", 1, KARI, 1, "Peer Three", 1, 40))
    eq(select(2, GK.PublicHunterRecord("Peer One")), 0, "another hunter named: nothing")
    W.hearBoard(EDVARD, signed(GK, "D", 1, KARI, 1, "Peer One", 1, 40))
    local claims, disputed = GK.PublicHunterRecord("Peer One")
    eq(claims, 1)
    eq(disputed, 1, "Edvard had gold on it: the hunter shows it")
    local owed, refused = GK.PublicPayerRecord(EDVARD)
    eq(owed, 1)
    eq(refused, 1, "...and so does Edvard")
    eq(select(2, GK.PublicPayerRecord(KARI)), 0, "Kari paid nothing back, but refused nothing either")
    local claimer
    for _, l in ipairs(GK.PublicCard(KARI, 1).lines) do if l:find("^Claimer:") then claimer = l end end
    eq(claimer, "Claimer: Peer, 1 claim this past week, 1 disputed")
    W.hearBoard(EDVARD, signed(GK, "D", 1, KARI, 1, "Peer One", 0, 40))
    eq(select(2, GK.PublicHunterRecord("Peer One")), 0, "taken back")
    -- ours: refusing says it, paying after takes it back
    W.hearBoard(KARI, order(GK, { id = 2, name = nameOf("Orc", 2) }))
    assert(GK.PublicPledge(KARI, 2, 50000))
    W.hearBoard("Peer One", signed(GK, "K", 1, KARI, 2, 45))
    local o = held(GK, KARI, 2)
    W.advance(10)
    W.boardSent = {}
    assert(GK.PublicRefuse(o))
    W.advance(5)
    local function Ds(on)
        local head, n = "D;1;" .. KARI .. ";2;Peer One;" .. on .. ";", 0
        for _, m in ipairs(W.boardSent) do if m.text:sub(1, #head) == head then n = n + 1 end end
        return n
    end
    eq(Ds(1), 1, "our dispute said")
    eq(select(2, GK.PublicPayerRecord(ME)), 1, "and shown on us too")
    local told
    for _, l in ipairs(GK.PublicCard(KARI, 2).lines) do if l:find("^You said you won't pay") then told = l end end
    eq(told, "You said you won't pay: it shows on you and on Peer. Paying after takes it back.",
        "the card says it shows, not that it is never sent")
    assert(GK.PublicPaid(o))
    W.advance(5)
    eq(Ds(0), 1, "paid after all: taken back")
    eq(select(2, GK.PublicPayerRecord(ME)), 0)
end, {
    { "gold on it", "    if not hadGold then return end", "", PO },
    { "its hunter", "or o.hunter ~= hunter or who == hunter then return end", "or who == hunter then return end", PO },
    { "taken back", "    o.disputes[who] = on == 1 and time() or nil", "    o.disputes[who] = time()", PO },
    { "ours said", "    SayDispute(o, true)\n    if GK.Changed then GK.Changed() end", "    if GK.Changed then GK.Changed() end", PO },
})

-- The hunter's "I was not paid" (rule 4.7; Daniel's review on #47, 2026-12-01, point 3; the owner, 2026-12-02: "Ja, i
-- 1.16"): only the poster could say a claim was paid, so one who marked every claim paid read as 3 of 3. Fails
-- without it: the order stayed paid on the poster's record whatever its hunter said.
controlled("public orders: a hunter's \"I was not paid\" counts on the poster though marked paid, only from its hunter, a day on", function()
    local GK = boardPages((boardOn()))
    W.hearBoard(KARI, order(GK, { id = 1, name = GANK }))
    W.hearBoard("Peer One", signed(GK, "K", 1, KARI, 1, 45))
    W.hearBoard(KARI, order(GK, { id = 1, rev = 2, name = GANK, state = "p", hunter = "Peer One",
        expires = time() + 3600 }))
    local paid, claimed = GK.PublicPosterRecord(KARI)
    eq(paid, 1, "marked paid")
    eq(claimed, 1)
    W.hearBoard("Peer One", signed(GK, "N", 1, KARI, 1, 1, 45))
    eq(GK.PublicPosterRecord(KARI), 1, "too soon: a poster has a day to pay")
    W.advance(GK.DAY + 60)
    W.hearBoard("Peer Two", signed(GK, "N", 1, KARI, 1, 1, 45))
    eq(GK.PublicPosterRecord(KARI), 1, "not its hunter: nothing")
    W.hearBoard("Peer One", signed(GK, "N", 1, KARI, 1, 1))
    eq(GK.PublicPosterRecord(KARI), 1, "no level: not read")
    W.hearBoard("Peer One", signed(GK, "N", 1, KARI, 1, 1, 45))
    paid, claimed = GK.PublicPosterRecord(KARI)
    eq(paid, 0, "its hunter says not paid: one word against the other, and it counts unpaid")
    eq(claimed, 1)
    local said
    for _, l in ipairs(GK.PublicCard(KARI, 1).lines) do if l:find("not paid") then said = l end end
    eq(said, "Peer One says they were not paid.")
    eq(GK.PublicCard(KARI, 1).rich.tiles[3][1], "0/1", "the record's tile too")
    W.hearBoard("Peer One", signed(GK, "N", 1, KARI, 1, 0, 45))
    eq(GK.PublicPosterRecord(KARI), 1, "taken back")
end, {
    { "a day", "    if on == 1 and time() - (o.closedAt or time()) < PAID_AFTER then return end\n", "", PO },
    { "its hunter", "    if who ~= o.hunter or who == o.poster then return end", "    if who == o.poster then return end", PO },
    { "a level", "D = 7, N = 6, L = 3,", "D = 7, L = 3,", "Core/Public.lua" },
    { "counted", '            if o.state == "p" and not o.notPaid then', '            if o.state == "p" then', PO },
    { "taken back", "    o.notPaid = on == 1 and time() or nil", "    o.notPaid = time()", PO },
    { "the line", '            Say(nil, ("%s says they were not paid."):format(GK.Show(o.hunter)))', "", "UI/PublicBoard.lua" },
})

-- Ours: a day after our claim the card offers "I was not paid", said on the board and again with our orders, until we
-- take it back or the order leaves the past week. Fails without it: a hunter had no way to say it at all.
controlled("public orders: our \"I was not paid\" - a day after our claim, said and said again, taken back", function()
    local GK = boardPages((boardOn()))
    W.hearBoard(KARI, order(GK, { id = 1, name = GANK, expires = time() + 3 * 3600 }))
    W.advance(10)
    GK.PublicKilled({ key = GANK })
    W.advance(30)
    local o = held(GK, KARI, 1)
    eq(o.hunter, ME)
    W.hearBoard(KARI, order(GK, { id = 1, rev = 2, name = GANK, state = "p", hunter = ME, expires = time() + 3 * 3600 }))
    eq(GK.PublicCanSayNotPaid(o), false, "not before a day: the poster has that long to pay")
    eq(GK.PublicCard(KARI, 1).buttons[1], nil)
    W.advance(GK.DAY)
    eq(GK.PublicCard(KARI, 1).buttons[1][1], "I was not paid")
    local function Ns(on)
        local head, n = "N;1;" .. KARI .. ";1;" .. on .. ";", 0
        for _, m in ipairs(W.boardSent) do if m.text:sub(1, #head) == head then n = n + 1 end end
        return n
    end
    W.boardSent = {}
    GK.PublicCard(KARI, 1).buttons[1][2]()
    W.advance(5)
    eq(Ns(1), 1, "said on the board")
    eq(GK.PublicPosterRecord(KARI), 0, "and counted on our own client too")
    local told
    for _, l in ipairs(GK.PublicCard(KARI, 1).lines) do if l:find("not paid") then told = l end end
    eq(told, "You said you were not paid: it counts on Kari's record until you take it back.")
    W.boardSent = {}
    W.advance(20 * 60)
    assert(Ns(1) >= 1, "said again with ours, for a client that joins later")
    eq(GK.PublicCard(KARI, 1).buttons[1][1], "I was paid")
    W.boardSent = {}
    GK.PublicCard(KARI, 1).buttons[1][2]()
    W.advance(5)
    eq(Ns(0), 1, "taken back")
    eq(GK.PublicPosterRecord(KARI), 1)
    W.advance(7 * GK.DAY)
    eq(GK.PublicCanSayNotPaid(o), false, "past the week: the record no longer counts it")
end, {
    { "a day on", "    return age >= PAID_AFTER and age < KEEP_CLOSED", "    return age < KEEP_CLOSED", PO },
    { "the week", "    return age >= PAID_AFTER and age < KEEP_CLOSED", "    return age >= PAID_AFTER", PO },
    { "said", "    SayNotPaid(o, on)\n    if GK.Changed", "    if GK.Changed", PO },
    { "said again", "if o.notPaid and o.hunter == me and o.poster ~= me and now - (o.closedAt or now) < KEEP_CLOSED then",
      "if false then", PO },
    { "the button", "    elseif GK.PublicCanSayNotPaid and GK.PublicCanSayNotPaid(o) then", "    elseif false then",
      "UI/PublicBoard.lua" },
})

-- The refusal lock (rule 4.8, the owner, 2026-12-01: "hva med bounty lock hvis du har X disputes?", then "bygge"): at
-- least 3 refused this past week and more than half of what was owed, and every client takes no new order and no new
-- gold from that player. Fails without it: a dodger kept posting and backing.
controlled("public orders: the refusal lock - 3 refused and over half of it, on every client; 3 of 6 is no lock", function()
    local GK = boardOn()
    -- six orders: Edvard backs four of them, Gærd all six; all six claimed
    local PEER6 = GAERD
    for id = 1, 3 do
        W.hearBoard(KARI, order(GK, { id = id, name = nameOf("Orc", id) }))
        W.hearBoard("Peer Four", order(GK, { id = id, name = nameOf("Orc", 3 + id) }))
    end
    for id = 1, 3 do
        W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, id, 10000, 40))
        W.hearBoard(PEER6, signed(GK, "G", 1, KARI, id, 10000, 40))
        W.hearBoard(PEER6, signed(GK, "G", 1, "Peer Four", id, 10000, 40))
    end
    W.hearBoard(EDVARD, signed(GK, "G", 1, "Peer Four", 1, 10000, 40))
    W.hearBoard("Peer Eight", signed(GK, "G", 1, "Peer Four", 2, 10000, 40))
    for id = 1, 3 do
        W.hearBoard("Peer One", signed(GK, "K", 1, KARI, id, 45))
        W.hearBoard("Peer Two", signed(GK, "K", 1, "Peer Four", id, 45))
    end
    -- one refused of one: all of it, but under the floor
    W.hearBoard("Peer Eight", signed(GK, "D", 1, "Peer Four", 2, "Peer Two", 1, 40))
    W.hearBoard("Peer Eight", order(GK, { id = 1, name = nameOf("Orc", 20), ml = 40 }))
    assert(held(GK, "Peer Eight", 1), "1 refused of 1: under the floor, no lock")
    -- Edvard refuses three of the four he owed; Gærd three of her six
    for id = 1, 2 do W.hearBoard(EDVARD, signed(GK, "D", 1, KARI, id, "Peer One", 1, 40)) end
    W.hearBoard(EDVARD, order(GK, { id = 8, name = nameOf("Orc", 8), ml = 40 }))
    assert(held(GK, EDVARD, 8), "2 refused of 4: no lock")
    W.hearBoard(EDVARD, signed(GK, "D", 1, KARI, 3, "Peer One", 1, 40))
    W.hearBoard(EDVARD, order(GK, { id = 9, name = nameOf("Orc", 9), ml = 40 }))
    eq(held(GK, EDVARD, 9), nil, "3 refused of 4: his new order is not taken")
    W.hearBoard("Peer Five", order(GK, { id = 1, name = nameOf("Orc", 15) }))
    W.hearBoard(EDVARD, signed(GK, "G", 1, "Peer Five", 1, 10000, 40))
    eq(held(GK, "Peer Five", 1).pot[EDVARD], nil, "...nor new gold")
    for id = 1, 3 do W.hearBoard(PEER6, signed(GK, "D", 1, KARI, id, "Peer One", 1, 40)) end
    W.hearBoard(PEER6, order(GK, { id = 10, name = nameOf("Orc", 10), ml = 40 }))
    assert(held(GK, PEER6, 10), "3 refused of 6: not more than half, no lock")
end, {
    { "the share", "return refused >= REFUSE_MIN and refused * 2 > owed, refused, owed",
      "return refused >= REFUSE_MIN, refused, owed", PO },
    { "the floor", "return refused >= REFUSE_MIN and refused * 2 > owed, refused, owed",
      "return refused * 2 > owed, refused, owed", PO },
    { "orders", "    if Refuser(who) then return end                      -- rule 4.8, by the refusals we heard this past week\n",
      "", PO },
    { "gold", "(Refuser(who) or Unpaid(who))", "(Unpaid(who))", PO },
})

-- Ours under the refusal lock (rule 4.8): posting and new gold say why; taking a pledge back still works.
controlled("public orders: under the refusal lock we post and back nothing new, and say why", function()
    local GK = boardOn()
    local owed = {}
    for id = 1, 3 do
        W.hearBoard(KARI, order(GK, { id = id, name = nameOf("Orc", id) }))
        assert(GK.PublicPledge(KARI, id, 10000))
        W.hearBoard("Peer One", signed(GK, "K", 1, KARI, id, 45))
        owed[id] = held(GK, KARI, id)
    end
    for id = 1, 2 do assert(GK.PublicRefuse(owed[id])) end
    GK.char.foes[GANK] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() - 60 }
    local t = { key = GANK, rf = "Orc", l = 52 }
    assert(GK.PublicCanPost(t), "2 refused of 3: no lock")
    assert(GK.PublicRefuse(owed[3]))
    eq(select(2, GK.PublicCanPost(t)), "You refused to pay 3 of 3 public bounties this past week: no new ones for now.")
    W.hearBoard("Peer Two", order(GK, { id = 1, name = nameOf("Orc", 4) }))
    eq(select(2, GK.PublicPledge("Peer Two", 1, 10000)),
        "You refused to pay 3 of 3 public bounties this past week: no new gold for now.")
end, {
    { "posting", '    if locked then\n        return false, ("You refused to pay %d of %d public bounties this past week: no new ones for now."):format(refused, owed)\n    end\n', "", PO },
    { "backing", "    if locked and copper > 0 then", "    if false then", PO },
})

-- Hide this target (rule 5.7, 2026-12-01): every order on a player, whoever posted it, off your board and its near
-- warning, but your own; listed with the hidden players, and Unhide brings it back. Fails without it: no such hide.
controlled("public orders: hide a target - their orders off the board but yours, listed, and back by Unhide", function()
    local GK = boardPages((boardOn()))
    W.hearBoard(KARI, order(GK, { id = 1, name = GANK }))
    W.hearBoard(EDVARD, order(GK, { id = 2, name = nameOf("Orc", 2) }))
    eq(#GK.PublicItems(), 2)
    GK.PublicHideOrdersOn(GANK)
    eq(#GK.PublicItems(), 1, "Kari's order on them is gone from the board")
    eq(GK.PublicItems()[1].name, nameOf("Orc", 2))
    local list = GK.PublicHiddenList()
    eq(#list, 1)
    eq(list[1].who, GANK)
    eq(list[1].on, true, "listed as a target")
    eq(GK.PublicHidden(KARI), false, "Kari herself is not hidden")
    GK.PublicHideOrdersOn(GANK, false)
    eq(#GK.PublicItems(), 2, "Unhide")
    eq(#GK.PublicHiddenList(), 0)
end, {
    { "the board", "    if o.poster ~= Me() and GK.PublicHiddenOn and GK.PublicHiddenOn(o.n) then return false end", "",
      "UI/PublicBoard.lua" },
    { "the list", "        out[#out + 1] = { who = who, t = type(t) == \"number\" and t or 0, on = true, why = \"you\" }", "",
      "Core/Public.lua" },
})

controlled("public orders: 5 new a day per poster, withdrawn or not", function()
    local GK = boardOn()
    for i = 1, 3 do W.hearBoard(KARI, order(GK, { id = i, name = nameOf("Orc", i) })) end
    for i = 1, 3 do W.hearBoard(KARI, order(GK, { id = i, rev = 2, name = nameOf("Orc", i), state = "x" })) end
    for i = 4, 6 do W.hearBoard(KARI, order(GK, { id = i, name = nameOf("Orc", i) })) end
    eq(#GK.PublicOrdersOn(nameOf("Orc", 4)), 1)
    eq(#GK.PublicOrdersOn(nameOf("Orc", 5)), 1)
    eq(#GK.PublicOrdersOn(nameOf("Orc", 6)), 0, "the sixth today")
    W.advance(GK.DAY + 60)
    W.hearBoard(KARI, order(GK, { id = 7, name = nameOf("Orc", 7), expires = time() + 3600 }))
    eq(#GK.PublicOrdersOn(nameOf("Orc", 7)), 1, "a new day")
end, {
    { "a day's five", "    if c.dn >= MAX_NEW_PER_DAY then return end", "", PO },
})

controlled("public orders: 20 new posters an hour, and 500 open orders on the board", function()
    local GK = boardOn()
    for i = 1, 21 do W.hearBoard(nameOf("Peer", i), order(GK, { id = 1, name = nameOf("Orc", i) })) end
    eq(#GK.PublicOrders(), 20, "the 21st new poster this hour waits")
    -- the twenty with two more each: the 60 that filled the board before orders ran a week (#71)
    for i = 1, 20 do
        for j = 2, 3 do W.hearBoard(nameOf("Peer", i), order(GK, { id = j, name = nameOf("Orc", 100 + i * 3 + j) })) end
    end
    eq(#GK.PublicOrders(), 60)
    -- a week's orders: the owner's board held 19 open after two days (2026-12-08), about 66 in a week. Twenty new
    -- posters an hour, three each, to 500
    local n = 0
    for i = 21, 167 do
        if i % 20 == 1 then W.advance(3601) end
        for id = 1, i < 167 and 3 or 2 do
            n = n + 1
            W.hearBoard(nameOf("Peer", i), order(GK, { id = id, name = nameOf("Troll", n) }))
        end
    end
    eq(#GK.PublicOrders(), 500, "a week's orders fit, many times over")
    W.hearBoard(nameOf("Peer", 167), order(GK, { id = 3, name = nameOf("Troll", n + 1) }))
    eq(#GK.PublicOrders(), 500, "a full board takes no new one")
end, {
    { "new posters", "        if newPosters.n >= NEW_POSTERS_PER_HOUR then return end", "", PO },
    { "a full board", "    if not other and OpenCount(s) >= MAX_OPEN then return end", "", PO },
    { "500", "local MAX_OPEN, MAX_CLOSED = 500, 100", "local MAX_OPEN, MAX_CLOSED = 60, 100", PO },
})

controlled("public orders: the first claim closes the order and pauses the target a day; the poster's own claims nothing", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK))
    W.hearBoard(KARI, signed(GK, "K", 1, KARI, 1, 50))
    eq(held(GK, KARI, 1).state, "o", "the poster's own claim")
    W.hearBoard(EDVARD, signed(GK, "K", 1, KARI, 1, 45))
    local o = held(GK, KARI, 1)
    eq(o.state, "c")
    eq(o.hunter, EDVARD)
    eq(o.claim.heard, true)
    W.hearBoard("Peer One", signed(GK, "K", 1, KARI, 1, 45))
    eq(o.hunter, EDVARD, "a later claim finds it closed")
    W.hearBoard("Peer Two", order(GK, { id = 9 }))
    eq(#GK.PublicOrdersOn(GANK), 0, "nobody posts them for a day")
    GK.char.foes[GANK] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() - 60 }
    eq(select(2, GK.PublicCanPost({ key = GANK, rf = "Orc", l = 52 })),
        "A public order on them was claimed in the last 24 hours.", "nor do we, and the Post window says why")
    W.advance(GK.DAY + 60)
    W.hearBoard("Peer Two", order(GK, { id = 9, expires = time() + 3600 }))
    eq(#GK.PublicOrdersOn(GANK), 1, "after it, they can")
end, {
    { "the poster", "    if who == o.poster then return end           -- a poster does not claim their own order", "", PO },
    { "the pause", "    Pause(s, o.n, now)                           -- nobody posts them for a day (rule 2.7)", "", PO },
    { "paused targets", "    if Paused(s, target, now) then return end", "", PO },
    { "ours paused", '    if Paused(s, key, now) then return false, "A public order on them was claimed in the last 24 hours." end',
      "", PO },
})

controlled("public orders: a hunter's claims count 3 an hour", function()
    local GK = boardOn()
    for i = 1, 4 do W.hearBoard(nameOf("Peer", i), order(GK, { id = 1, name = nameOf("Orc", i) })) end
    for i = 1, 4 do W.hearBoard(EDVARD, signed(GK, "K", 1, nameOf("Peer", i), 1, 45)) end
    local claimed = 0
    for _, o in ipairs(GK.PublicOrders()) do
        if o.state == "c" then claimed = claimed + 1 end
    end
    eq(claimed, 3)
end, {
    { "a hunter's", "if c.hn >= CLAIMS_PER_HOUR or c.dn >= CLAIMS_PER_DAY then return end   -- a hunter's, as heard",
        "if false then return end", PO },
})

controlled("public orders: a K we never heard, named by the poster's W, shows as such", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK))
    W.hearBoard(KARI, order(GK, { rev = 2, state = "c", hunter = EDVARD }))
    local o = held(GK, KARI, 1)
    eq(o.state, "c")
    eq(o.hunter, EDVARD)
    eq(o.claim.heard, false)
end, {
    { "who claimed", "            o.hunter, o.claim = hunter, { h = hunter, t = now, heard = false }", "", PO },
})

controlled("public orders: a pledge is at most 10g, from at most 10 backers, never the poster's, only while open", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK))
    local o = held(GK, KARI, 1)
    W.hearBoard(EDVARD, signed(GK, "G", 1, KARI, 1, 100001, 40))
    eq(o.pot[EDVARD], nil, "over 10g")
    W.hearBoard(KARI, signed(GK, "G", 1, KARI, 1, 5000, 50))
    eq(o.pot[KARI], nil, "the poster's own")
    for i = 1, 11 do W.hearBoard(nameOf("Peer", i), signed(GK, "G", 1, KARI, 1, 1000, 40)) end
    local n = 0
    for _ in pairs(o.pot) do n = n + 1 end
    eq(n, 10, "ten backers")
    W.hearBoard(EDVARD, signed(GK, "K", 1, KARI, 1, 40))
    W.hearBoard(nameOf("Peer", 1), signed(GK, "G", 1, KARI, 1, 9000, 40))
    eq(o.pot[nameOf("Peer", 1)].c, 1000, "after the claim, nothing changes")
end, {
    { "ten backers", "    if not o.pot[who] and Count(o.pot) >= MAX_BACKERS then return end", "", PO },
    { "the poster's own", "    if who == o.poster then return end           -- the poster's own gold is the reward", "", PO },
})

controlled("public orders: a W from the other side turns the board off", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK, { side = "H" }))
    eq(GK.PublicStatus().off, "OTHER_SIDE")
    eq(#GK.PublicOrders(), 0)
end, {
    { "the other side", "        GK.PublicOtherSide(who)", "", PO },
})

-- The next id lives in the character's file and the orders in the account's. Fails without the count over what we
-- hold: with the character's file gone, the second order took id 1 and put itself in the first one's place (review of
-- #47, 2026-12-05).
controlled("public orders: ours never take an id we hold already, even with the character's file gone", function()
    local GK = boardOn()
    GK.char.foes[GANK] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() - 3600 }
    GK.char.foes["Other Orc"] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() - 3600 }
    local first = assert(GK.PublicPost({ key = GANK, rf = "Orc", l = 52 }, 10000, "c"))
    eq(first.id, 1)
    GK.char.boardNextId = nil           -- this character's file lost, or another one read
    local second = assert(GK.PublicPost({ key = "Other Orc", rf = "Orc", l = 52 }, 10000, "c"))
    eq(second.id, 2, "the next after what we hold")
    eq(held(GK, first.poster, 1), first, "the first is still ours, under its own id")
    eq(first.n, GANK)
    eq(GK.char.boardNextId, 3)
end, {
    { "what we hold", "held.id >= id then id = held.id + 1 end", "false then end", PO },
})

controlled("public orders: a target's name must look like a character's; letters past ASCII are letters", function()
    local GK = boardOn()
    for i, bad in ipairs({ "Gank-Master", "Pwn 1337", "a", "Three Word Name", "Orc_Name" }) do
        W.hearBoard(KARI, order(GK, { id = i, name = bad }))
    end
    eq(#GK.PublicOrders(), 0, "none of those")
    local IVAN = string.char(208, 152, 208, 178, 208, 176, 208, 189) .. " " .. string.char(208, 159, 208, 181)
    W.hearBoard(KARI, order(GK, { id = 7, name = POLSE }))
    W.hearBoard(KARI, order(GK, { id = 8, name = IVAN }))
    eq(#GK.PublicOrders(), 2)
end, {
    { "the name", "or #s > 48 or s:find(NAME_BAD) then return false end", "then return false end", PO },
})

controlled("public orders: ours - only on one who killed us or the guild lately, said on the channel, withdrawn", function()
    local GK = boardOn()
    local t = { key = GANK, c = "ROGUE", rf = "Orc", sx = 2, l = 52 }      -- within 10 of our 60 (rule 2.9)
    local ok, why = GK.PublicCanPost(t)
    eq(ok, false)
    eq(why, "They haven't killed you or a guildmate in the last 7 days.")
    GK.char.foes[GANK] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() - 3600 }
    assert(GK.PublicCanPost(t), "killed us an hour ago")
    local o = assert(GK.PublicPost(t, 200000, "c"))
    W.advance(3)
    local sent = W.boardSent[#W.boardSent].text
    -- with no paid, no zone (the grudge holds only the time), and the hour before the post they killed us (rule 2.10)
    eq(sent, msg("W", 1, o.id, 1, GANK, "ROGUE", "Orc", 2, 52, 200000, o.expires, "o", "", "c", "A", 60, "", "", 60) .. ";"
        .. GK.PublicSum(msg("W", 1, o.id, 1, GANK, "ROGUE", "Orc", 2, 52, 200000, o.expires, "o", "", "c", "A", 60, "", "", 60)))
    eq(o.expires, time() - 3 + 7 * 86400, "a week (#71)")
    eq(select(2, GK.PublicCanPost(t)), "You have one on them already.")
    eq(GK.PublicPost({ key = "Other Orc" }, 600000, "c"), nil, "over 50g, or not a grudge")
    assert(GK.PublicWithdraw(o.id))
    W.advance(3)
    assert(W.boardSent[#W.boardSent].text:find(";2;" .. GANK, 1, true), "rev 2")
    eq(o.state, "x")
    -- a guildie's death to them counts too
    GK.char.foes[GANK] = nil
    table.insert(GK.Store().feed, 1, { t = time() - 60, who = EDVARD, kind = "D", n = "Guild Killer", c = "MAGE", l = 50 })
    assert(GK.PublicCanPost({ key = "Guild Killer", rf = "Troll" }), "killed a guildie a minute ago")
end, {
    { "a grudge", "    if f and (f.lastDeath or 0) >= now - GRUDGE_FOR then return true end", "", PO },
    { "the guild's", 'if type(e) == "table" and e.kind == "D" and e.n == key and (e.t or 0) >= now - GRUDGE_FOR then return true end',
      "if false then return true end", PO },
    { "48 hours", "local LASTS = 7 * GK.DAY", "local LASTS = 48 * 3600", PO },
})

-- A week to run since 1.17 (#71; the owner, 2026-12-07: "la oss gå "overkill" og si 1 uke"), 48 hours until then. Fails
-- with LASTS at 48 hours: a peer's order with nearly a week left was cut to two days. A 1.16.0 client's order still
-- says 48 hours, so it reads as posted five days before it was: it runs out when it says, and takes no one's place.
controlled("public orders: a week to run - a peer's kept for it, its card in days, and a 1.16.0 order takes no one's place",
    function()
    local GK = boardPages((boardOn()))
    -- how long it runs is on the card since its row says where and when (rule 2.10, 2026-12-14)
    local function RunsOut(poster, id)
        for _, l in ipairs(GK.PublicCard(poster, id).lines) do
            if l:find("^Runs out: ") then return l end
        end
    end
    local hourAgo = time() + 7 * 86400 - 3600
    W.hearBoard(KARI, order(GK, { id = 1, name = "Week Orc", expires = hourAgo }))
    eq(held(GK, KARI, 1).expires, hourAgo, "posted an hour ago: six days and 23 hours to run")
    eq(RunsOut(KARI, 1), "Runs out: 6d left", "days, not 166 hours")
    -- a 1.16.0 order on the same player, posted now: it says 48 hours, and Kari's stays
    W.hearBoard(EDVARD, order(GK, { id = 2, name = "Week Orc", expires = time() + 48 * 3600 }))
    eq(#GK.PublicOrdersOn("Week Orc"), 1)
    eq(GK.PublicOrdersOn("Week Orc")[1].poster, KARI, "the one up stays")
    -- one on someone else is kept, and runs out when it says: two days from now
    W.hearBoard(EDVARD, order(GK, { id = 3, name = "Old Orc", expires = time() + 48 * 3600 }))
    eq(held(GK, EDVARD, 3).expires, time() + 48 * 3600, "runs out on time")
    eq(RunsOut(EDVARD, 3), "Runs out: 2d left")
    W.advance(47 * 3600)
    eq(RunsOut(EDVARD, 3), "Runs out: 1h left", "the last two days in hours")
end, {
    { "48 hours", "local LASTS = 7 * GK.DAY", "local LASTS = 48 * 3600", PO },
    { "hours to the end", '    if s < 2 * GK.DAY then return ("%dh left")', '    if false then return ("%dh left")', "UI/PublicBoard.lua" },
    { "a 1.16.0 order first", "        if expires - LASTS < now - TOGETHER then return end\n", "", PO },
})

-- Rule 2.10 (the owner, 2026-12-14: "public kill orders bør kunne vise hvor encounteren var og litt tydeligere hvor lenge
-- siden"): an order says where and how long before it went up its target killed us or a guildmate, as a zone's map id and
-- minutes on the end of its W, and its row and card show them. Fails without it: no place or time went out, the oldest
-- death was named, a stranger's made-up id or a time past the week was kept, or a later word moved the place.
controlled("public orders: where and when the target struck - a zone's map id and minutes, on the row and the card",
    function()
    local GK = boardPages((boardOn()))
    GK.AgoShort = function(t) return ("%dm"):format(math.floor((time() - t) / 60)) end   -- Window.lua's, not loaded here
    GK.Ago = GK.AgoShort
    local LASTS, now = GK.PUBLIC_LASTS, time()
    local function LastW(id)
        for i = #W.boardSent, 1, -1 do
            local body = W.boardSent[i].text:match("^(.*);%x%x%x%x%x%x%x%x$")
            if body and body:sub(1, #("W;1;" .. id .. ";")) == "W;1;" .. id .. ";" then return body end
        end
    end
    local function Card(poster, id) return table.concat(GK.PublicCard(poster, id).lines, "|") end
    local function RowOf(name)
        for _, it in ipairs(GK.PublicItems()) do
            if it.name == name then return it end
        end
    end
    -- ours: the newest death to them, of our kill list and the guild's feed, its zone as the map list names it
    GK.char.foes[GANK] = { k = 0, d = 1, hits = {}, last = now, lastDeath = now - 7200 }
    table.insert(GK.char.log, 1, { k = "D", t = now - 7200, n = GANK, z = "Stranglethorn Vale" })
    local feed = GK.Store().feed
    table.insert(feed, 1, { t = now - 5 * 3600, who = EDVARD, kind = "D", n = GANK, z = "Hillsbrad Foothills" })
    table.insert(feed, 1, { t = now - 3600, who = EDVARD, kind = "D", n = GANK, z = "Eastern Plaguelands" })
    local o = assert(GK.PublicPost({ key = GANK, c = "ROGUE", rf = "Orc", sx = 2, l = 52 }, 200000, "g"))
    W.advance(3)
    eq(LastW(o.id), msg("W", 1, o.id, 1, GANK, "ROGUE", "Orc", 2, 52, 200000, o.expires, "o", "", "g", "A", 60, "", 1423,
        60), "Edvard's death an hour ago, the newest, in Eastern Plaguelands")
    -- claimed and paid with gold: paid, then where and when, each in its own place
    W.hearBoard(EDVARD, signed(GK, "K", 1, ME, o.id, 45))
    assert(GK.PublicPaid(o, "s"))
    W.advance(5)
    local tail = ";p;" .. EDVARD .. ";g;A;60;s;1423;60"
    eq(LastW(o.id):sub(-#tail), tail)
    -- a death in a dungeon, which the map list doesn't hold: when, and no place
    GK.char.foes["Dungeon Orc"] = { k = 0, d = 1, hits = {}, last = now, lastDeath = now - 600 }
    table.insert(GK.char.log, 1, { k = "D", t = now - 600, n = "Dungeon Orc", z = "The Deadmines" })
    local o2 = assert(GK.PublicPost({ key = "Dungeon Orc", rf = "Orc", l = 52 }, 0, "k"))
    eq(o2.map, nil, "The Deadmines is no zone of the list")
    eq(o2.at, now - 600)
    -- gone from both lists, and the grudge still holds it: the grudge's time, and no place
    GK.char.foes["Grudge Orc"] = { k = 0, d = 1, hits = {}, last = now, lastDeath = now - 1200 }
    local o3 = assert(GK.PublicPost({ key = "Grudge Orc", rf = "Orc", l = 52 }, 0, "c"))
    eq(o3.at, now - 1200)
    eq(o3.map, nil)
    -- a peer's: a zone of the list and minutes within the week are kept; the row says where and how long ago it
    -- happened, the card where, when and when it went up
    local posted = time() - 1800
    W.hearBoard(KARI, order(GK, { id = 1, name = "Zone Orc", expires = posted + LASTS, map = 1434, ago = 90 }))
    local z = held(GK, KARI, 1)
    eq(z.map, 1434)
    eq(z.at, posted - 90 * 60)
    eq(GK.PublicPlace(z), "Stranglethorn Vale")
    eq(RowOf("Zone Orc").sub, "by " .. GK.Show(KARI) .. " - Stranglethorn Vale - 120m")
    local said = Card(KARI, 1)
    assert(said:find("Why: Ganking|Where: Stranglethorn Vale|When: 120m|Posted: 30m", 1, true), said)
    -- not kept: an id the list doesn't hold (a dungeon, or a name), a time past the week or after the post
    W.hearBoard(KARI, order(GK, { id = 2, name = "Far Orc", map = 9999, ago = 7 * 1440 + 1 }))
    eq(held(GK, KARI, 2).map, nil, "a dungeon: not a zone of the list")
    eq(held(GK, KARI, 2).at, nil, "past the week")
    W.hearBoard(KARI, order(GK, { id = 3, name = "Text Orc", map = "Goldshire", ago = -5 }))
    eq(held(GK, KARI, 3).map, nil, "a name, not an id")
    eq(held(GK, KARI, 3).at, nil, "after the post")
    -- an older client's says neither: the row says when it went up, the card has no Where or When
    W.hearBoard(EDVARD, order(GK, { id = 1, name = "Old Orc", expires = time() + LASTS - 600 }))
    eq(RowOf("Old Orc").sub, "by " .. GK.Show(EDVARD) .. " - 10m")
    said = Card(EDVARD, 1)
    eq(said:find("Where:", 1, true), nil)
    eq(said:find("When:", 1, true), nil)
    assert(said:find("Posted: 10m", 1, true), said)
    -- said once: the poster's next word moves neither, and an order heard without them takes them
    W.hearBoard(KARI, order(GK, { id = 1, rev = 2, name = "Zone Orc", expires = posted + LASTS, map = 1423, ago = 5 }))
    eq(held(GK, KARI, 1).map, 1434, "the place stays")
    eq(held(GK, KARI, 1).at, posted - 90 * 60, "and the time")
    W.hearBoard(EDVARD, order(GK, { id = 1, rev = 2, name = "Old Orc", expires = time() + LASTS - 600, map = 1424, ago = 30 }))
    eq(held(GK, EDVARD, 1).map, 1424, "heard without them, then with them")
end, {
    { "said", '        text = text .. ";" .. (o.paidBy or "") .. ";" .. (o.map or "") .. ";" .. (ago or "")',
      '        text = text .. ";" .. (o.paidBy or "")', PO },
    { "the newest", "                and e.t > (at or 0) then", "                then", PO },
    { "the list's names", 'if type(name) == "string" and name ~= "" and (not mapOf[name] or id < mapOf[name]) then mapOf[name] = id end',
      "if false then mapOf[name] = id end", PO },
    { "the grudge's time",
      '    if not at and f and type(f.lastDeath) == "number" and f.lastDeath >= now - GRUDGE_FOR then at = f.lastDeath end', "", PO },
    { "a zone of the list", '    return id and type(LIB.Maps) == "table" and LIB.Maps[id] ~= nil and id or nil', "    return id", PO },
    { "within the week", "    local map, ago = KnownMap(f[18]), Int(f[19], 0, MAX_AGO)",
      "    local map, ago = KnownMap(f[18]), Int(f[19], -1e6, 1e6)", PO },
    { "said once", "        if not o.map then o.map = map end", "        o.map = map or o.map", PO },
    { "the row", "            if place then bits[#bits + 1] = place end", "", "UI/PublicBoard.lua" },
    { "the row's time", "            bits[#bits + 1] = (GK.AgoShort or GK.Ago)(o.at or Posted(o))",
      "            bits[#bits + 1] = (GK.AgoShort or GK.Ago)(Posted(o))", "UI/PublicBoard.lua" },
    { "where on the card", '    if place then Say("Where", place) end', "", "UI/PublicBoard.lua" },
    { "when on the card", '    if o.at then Say("When", GK.Ago(o.at)) end', "", "UI/PublicBoard.lua" },
    { "posted on the card", '    Say("Posted", GK.Ago(Posted(o)))', "", "UI/PublicBoard.lua" },
})

-- Rule 7.6 (the owner, 2026-12-14: "om du har public på kan du få varsel om hvor de er ... så kan kill list targets
-- trackes litt ekstra ? ikke alle som kan drepe dem ikke sant, så kanskje bare løpt forbi"): whoever has the board on and
-- sees an open order's target says where they stand, once in five minutes a target; a sighting heard goes on the order,
-- its row, its card and the map, and warns the poster and backers who turned it on. Fails without it: nobody on the
-- board ever heard where a target was.
local function boardSights()
    local GK, LIB = boardOn()
    boardPages(GK)
    W.loadFile("UI/MapPins.lua", GK)
    GK.AgoShort = function(t)                                        -- Window.lua's, not loaded here
        local s = time() - t
        return s < 60 and "now" or ("%dm ago"):format(math.floor(s / 60))
    end
    GK.Ago = function(t) return ("%dm"):format(math.floor((time() - t) / 60)) end
    local spot = { 1434, 0.4123, 0.5 }
    LIB.MyPosition = function() return spot[1], spot[2], spot[3] end
    local function Sent(letter)
        local out = {}
        for _, m in ipairs(W.boardSent) do
            local body = m.text:match("^(.*);%x%x%x%x%x%x%x%x$")
            if body and body:sub(1, #letter + 1) == letter .. ";" then out[#out + 1] = body end
        end
        return out
    end
    return GK, spot, Sent
end

controlled("public orders: a sighting of an order's target - ours goes out from where we stand, one heard shows on the "
    .. "row, the card and the map, and warns its poster and backers", function()
    local GK, spot, Sent = boardSights()
    local warned = {}
    GK.Warn = function(text) warned[#warned + 1] = text end          -- Notice.lua's
    W.hearBoard(KARI, order(GK, { id = 1, name = GANK }))
    W.advance(3)
    W.boardSent = {}
    -- we see them: where we stand, in thousandths of the zone, and our level
    GK.PublicSighted(GANK)
    GK.PublicSighted("Nobody Wanted")                               -- no order on them: nothing
    W.advance(5)
    eq(#Sent("S"), 1)
    eq(Sent("S")[1], msg("S", 1, GANK, 1434, 412, 500, 60))
    local o = held(GK, KARI, 1)
    eq(o.seen.by, ME)
    eq(o.seen.m, 1434)
    eq(o.seen.x, 412)
    local function RowOf(name)
        for _, it in ipairs(GK.PublicItems()) do
            if it.name == name then return it end
        end
    end
    eq(RowOf(GANK).sub, "by " .. GK.Show(KARI) .. " - seen in Stranglethorn Vale, just now")
    local card = table.concat(GK.PublicCard(KARI, 1).lines, "|")
    assert(card:find("Last seen: Stranglethorn Vale, 0m, by you", 1, true), card)
    -- once in five minutes
    W.advance(60)
    GK.PublicSighted(GANK)
    W.advance(5)
    eq(#Sent("S"), 1, "a minute on: not again")
    -- not on a map the lib's list doesn't hold (a dungeon's), and not while Report targets I see is unticked
    W.advance(300)
    spot[1] = 9999
    GK.PublicSighted(GANK)
    W.advance(5)
    eq(#Sent("S"), 1, "The Deadmines: no zone of the list")
    spot[1] = 1424
    GK.db.publicReport = false
    GK.PublicSighted(GANK)
    W.advance(5)
    eq(#Sent("S"), 1, "unticked")
    GK.db.publicReport = nil
    -- where we stand is our location: not with What you share at Everything but my location, nor at Nothing
    for _, mode in ipairs({ "streamer", "private" }) do
        GK.db.mode = mode
        GK.PublicSighted(GANK)
        W.advance(5)
        eq(#Sent("S"), 1, mode)
    end
    GK.db.mode = "normal"
    GK.PublicSighted(GANK)
    W.advance(5)
    eq(#Sent("S"), 2, "five minutes on, ticked: again")
    -- Edvard's, heard: on the order, its row, its card and the map, taken as now
    W.advance(300)
    W.hearBoard(EDVARD, signed(GK, "S", 1, GANK, 1423, 100, 200, 50))
    eq(o.seen.by, EDVARD)
    eq(o.seen.m, 1423)
    eq(o.seen.t, time())
    W.advance(120)
    eq(RowOf(GANK).sub, "by " .. GK.Show(KARI) .. " - seen in Eastern Plaguelands, 2m ago")
    card = table.concat(GK.PublicCard(KARI, 1).lines, "|")
    assert(card:find("Last seen: Eastern Plaguelands, 2m, by " .. GK.Show(EDVARD), 1, true), card)
    local pins = GK.MapPinData()
    eq(#pins, 1)
    eq(pins[1].o, o)
    eq(pins[1].m, 1423)
    eq(pins[1].public, true)
    eq(#GK.MapPinData(time() + 16 * 60), 0, "sixteen minutes on: no pin")
    -- not kept: a zone the list doesn't hold, a spot off the map, word from the target, a message with no level
    W.hearBoard(EDVARD, signed(GK, "S", 1, GANK, 9999, 100, 200, 50))
    W.hearBoard(EDVARD, signed(GK, "S", 1, GANK, 1424, 1001, 200, 50))
    W.hearBoard(GANK, signed(GK, "S", 1, GANK, 1424, 100, 200, 50))
    W.hearBoard(KARI, signed(GK, "S", 1, GANK, 1424, 100, 200, ""))
    eq(o.seen.m, 1423, "none of them")
    -- no warning: not ours, and for ours only once it is turned on
    eq(#warned, 0)
    o.pot[ME] = { c = 10000, t = time() }
    W.hearBoard(EDVARD, signed(GK, "S", 1, GANK, 1424, 100, 200, 50))
    eq(#warned, 0, "ours, the warning off")
    GK.db.alertPublicSeen = "screen"
    W.advance(301)
    W.hearBoard(EDVARD, signed(GK, "S", 1, GANK, 1424, 100, 200, 50))
    eq(warned[1], "Public kill order: " .. GK.Show(GANK) .. " seen in Hillsbrad Foothills")
    W.advance(120)
    W.hearBoard(EDVARD, signed(GK, "S", 1, GANK, 1424, 110, 200, 50))
    eq(#warned, 1, "once in ten minutes")
    eq(o.seen.x, 110, "the newest kept all the same")
    o.pot[ME] = nil
    W.advance(601)
    W.hearBoard(EDVARD, signed(GK, "S", 1, GANK, 1424, 100, 200, 50))
    eq(#warned, 1, "not ours any more")
end, {
    { "said", '    if not GK.PublicSend(Msg("S", PROTO, key, m, x, y, MyLevel()), "S#" .. key) then return end',
      "    do return end", PO },
    { "five minutes", "    if lastSeenAt[key] and now - lastSeenAt[key] < REPORT_GAP then return end", "", PO },
    { "a map we know", "    m = ok and KnownMap(m)", "    m = ok and m", PO },
    { "unticked", 'GK.db.publicReport == false or ', "", PO },
    { "where I am", '    if not GK.SharesPlace() then return end\n', "", PO },
    { "kept", "            o.seen = { by = by, m = m, x = x, y = y, t = now }", "", PO },
    { "a map we know, heard", "f[3], KnownMap(f[4]), Int(f[5], 0, 1000)", "f[3], Int(f[4], 1, 1e6), Int(f[5], 0, 1000)", PO },
    { "not from the target", "    if not target or target == who then return end", "    if not target then return end", PO },
    { "a level", "L = 3, S = 7 }", "L = 3 }", "Core/Public.lua" },
    { "only ours", "    if not ours then return end", "", PO },
    { "ten minutes", "    if warnedAt[target] and now - warnedAt[target] < SEEN_WARN_GAP then return end", "", PO },
    { "the row", '            if type(seen) == "table" and seen.t then' .. NL .. "                local when",
      "            if false then" .. NL .. "                local when", "UI/PublicBoard.lua" },
    { "the card", '    if type(seen) == "table" and seen.t then' .. NL .. '        Say("Last seen"',
      "    if false then" .. NL .. '        Say("Last seen"', "UI/PublicBoard.lua" },
    { "the pin", "                list[#list + 1] = { o = o, m = s.m, x = s.x / 1000, y = s.y / 1000, public = true }",
      "", "UI/MapPins.lua" },
})

-- At most 20 of ours an hour, under the 50 a client says (rule 8.3), so a camp full of targets never crowds out our own
-- orders. Fails without the cap: every target seen went out.
controlled("public orders: at most 20 sightings of ours an hour", function()
    local GK, _, Sent = boardSights()
    for p = 1, 7 do
        for i = 1, 3 do
            W.hearBoard(nameOf("Peer", p), order(GK, { id = i, name = nameOf("Orc", (p - 1) * 3 + i) }))
        end
    end
    W.advance(31)
    W.boardSent = {}
    for i = 1, 21 do GK.PublicSighted(nameOf("Orc", i)) end
    W.advance(300)
    eq(#Sent("S"), 20)
    W.advance(3600)
    GK.PublicSighted(nameOf("Orc", 21))
    W.advance(5)
    eq(#Sent("S"), 21, "an hour on")
end, {
    { "an hour's", "    if #reports >= REPORTS_AN_HOUR then return end", "", PO },
})

controlled("public orders: our killing blow claims every open order on them but our own, 3 an hour", function()
    local GK = boardOn()
    for i = 1, 4 do W.hearBoard(nameOf("Peer", i), order(GK, { id = 1, name = nameOf("Orc", i) })) end
    W.advance(10)
    W.boardSent = {}
    for i = 1, 4 do GK.PublicKilled({ key = nameOf("Orc", i) }) end
    W.advance(30)
    local ks = 0
    for _, m in ipairs(W.boardSent) do
        if m.text:sub(1, 2) == "K;" then ks = ks + 1 end
    end
    eq(ks, 3, "three claims this hour")
    eq(held(GK, nameOf("Peer", 1), 1).hunter, ME)
    eq(W.boardSent[1].text, msg("K", 1, nameOf("Peer", 1), 1, 60) .. ";" .. GK.PublicSum(msg("K", 1, nameOf("Peer", 1), 1, 60)))
end, {
    { "a claim", 'if o.n == v.key and o.state == "o" and o.poster ~= me then', "if false then", PO },
    { "our own three", "if c.hn >= CLAIMS_PER_HOUR or c.dn >= CLAIMS_PER_DAY then return end   -- our own",
        "if false then return end", PO },
})

-- Rule 3.7 (the owner, 2026-12-01: "Ja, gjenta", on Daniel's question what happens while the poster is offline): our
-- claim is said again with our orders, until its poster says it is paid or the order would have run out. Fails without
-- it: a claim went out once, and a poster away at the time never heard it.
controlled("public orders: our claim said again until it is paid or the order would have run out", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK, { id = 1, name = GANK, expires = time() + 3 * 3600 }))
    -- runs out before the minute after joining says ours again (AFTER_JOIN), let alone the quarter's
    W.hearBoard(KARI, order(GK, { id = 2, name = nameOf("Orc", 2), expires = time() + 40 }))
    W.advance(10)
    GK.PublicKilled({ key = GANK })
    GK.PublicKilled({ key = nameOf("Orc", 2) })
    local function Ks(id)
        local head, n = "K;1;" .. KARI .. ";" .. id .. ";", 0
        for _, m in ipairs(W.boardSent) do if m.text:sub(1, #head) == head then n = n + 1 end end
        return n
    end
    W.advance(30)
    W.boardSent = {}
    W.advance(20 * 60)
    assert(Ks(1) >= 1, "said again within the quarter")
    eq(Ks(2), 0, "not past when the order would have run out")
    -- the poster says it is paid: no more
    W.hearBoard(KARI, order(GK, { id = 1, rev = 2, name = GANK, state = "p", hunter = ME, expires = time() + 3 * 3600 }))
    W.boardSent = {}
    W.advance(20 * 60)
    eq(Ks(1), 0, "paid: not said again")
end, {
    { "said again", 'elseif o.state == "c" and o.hunter == me and o.poster ~= me and (o.expires or 0) > now then',
      "elseif false then", PO },
    { "while it would run", 'and o.poster ~= me and (o.expires or 0) > now then', "and o.poster ~= me then", PO },
})

controlled("public orders: ours said again every quarter of an hour, and a minute after joining", function()
    local GK = boardOn()
    GK.char.foes[GANK] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() }
    local o = assert(GK.PublicPost({ key = GANK, rf = "Orc" }, 10000, "k"))
    W.hearBoard(KARI, order(GK, { name = "Other Orc" }))
    assert(GK.PublicPledge(KARI, 1, 20000))
    W.advance(70)                -- past the first join's minute
    -- out and in again: a minute later, ours again
    GK.SetPublicBoard(false)
    GK.SetPublicBoard(true)
    W.boardSent = {}
    W.advance(59)
    eq(#W.boardSent, 0, "not before the minute")
    W.advance(5)
    local kinds = {}
    for _, m in ipairs(W.boardSent) do kinds[m.text:sub(1, 1)] = (kinds[m.text:sub(1, 1)] or 0) + 1 end
    eq(kinds.W, 1, "our order")
    eq(kinds.G, 1, "and our pledge")
    -- and on the quarter hour, without asking
    W.boardSent = {}
    W.advance(30 * 60)
    assert(#W.boardSent >= 2, "said again")
    eq(o.state, "o")
end, {
    { "after joining", 'LIB.Listen("GK_PUBLIC_JOINED", function()', 'LIB.Listen("GK_NOTHING", function()', PO },
    { "the quarter hour", "    C_Timer.NewTicker(SAY_AGAIN - SAY_JITTER, Again)", "", PO },
})

--- Steps the clock a second at a time, and for every message we send has a stand-in say one at that moment, so the
--- receiver's own budget (Within, Core/Public.lua) counts our timing. How often that stand-in was muted.
local function OurPace(GK, seconds)
    local seen, before = #W.boardSent, GK.PublicStatus().stats.muted
    for _ = 1, seconds do
        W.advance(1)
        for i = seen + 1, #W.boardSent do W.hearBoard("Pace Keeper", signed(GK, "Z", 1, i)) end
        seen = #W.boardSent
    end
    return GK.PublicStatus().stats.muted - before
end

--- A client that has put gold on n orders, with those first pledges sent and a round said again about to start.
local function backerOf(n, opts)
    local GK = boardOn(opts)
    for i = 1, n do W.hearBoard(nameOf("Peer", i), order(GK, { id = 1, name = nameOf("Orc", i) })) end
    for i = 1, n do assert(GK.PublicPledge(nameOf("Peer", i), 1, 10000)) end
    W.advance(10 * 60)
    GK.SetPublicBoard(false)
    GK.SetPublicBoard(true)          -- said again a minute after joining
    W.boardSent = {}
    return GK
end

-- What we send stays under what a receiver hears from one sender (rule 8.3, 2026-12-02): every round said all of ours
-- again at once, 2 s apart, and a backer of 12 orders went past 10 in a minute, muted by every client for the session.
-- Fails without it: muted at the 11th message of the first round. 20 orders here, and each still said again within
-- the hour.
controlled("public: what we say again stays under what a receiver hears from us: a backer of 20 orders is never muted", function()
    local GK = backerOf(20)
    eq(OurPace(GK, 2 * 3600), 0, "never muted, in two hours of rounds")
    local said, n = {}, 0
    for _, m in ipairs(W.boardSent) do
        local poster = m.at > W.clock - 3600 and m.text:match("^G;1;([^;]+)")
        if poster and not said[poster] then said[poster], n = true, n + 1 end
    end
    eq(n, 20, "and each pledge said again in the last hour")
end, {
    { "a minute", "local AGAIN_MINUTE, AGAIN_HOUR = 6, 40", "local AGAIN_MINUTE, AGAIN_HOUR = 30, 40" },
    { "an hour", "local AGAIN_MINUTE, AGAIN_HOUR = 6, 40", "local AGAIN_MINUTE, AGAIN_HOUR = 6, 400" },
    { "waits for room", "    if wait > 0 then return Later(wait) end\n", "" },
})

-- One said again over one still waiting from the round before keeps its place: with new messages taking much of the
-- hour, the end of every round would otherwise go behind the next round's and never be said. Fails without it: the
-- first in line went to the back.
controlled("public: said again over one still waiting, it keeps its place in the line", function()
    local GK = boardOn()
    for i = 1, 20 do assert(GK.PublicSend("Z;1;new;" .. i)) end
    W.advance(5 * 60)
    for i = 21, 40 do assert(GK.PublicSend("Z;1;new;" .. i)) end
    W.advance(5 * 60)                 -- 40 new ones sent: nothing said again this hour
    for i = 1, 5 do assert(GK.PublicSend("Z;1;again;" .. i, "r" .. i, true)) end
    assert(GK.PublicSend("Z;1;again;1b", "r1", true))
    W.boardSent = {}
    W.advance(3600)
    local first = W.boardSent[1] and W.boardSent[1].text or ""
    eq(first:match("^Z;1;again;([^;]+)"), "1b", "the first in line, said in its place with the newer words")
    eq(#W.boardSent, 5)
end, {
    { "in its place", "                if again then\n                    m.text, m.tries = text, 0\n                    return true\n                end\n", "" },
})

-- Responsive all the same (the owner, 2026-12-02: "vi vil vel ha det responsivt også"): a claim made while a round is
-- being said goes out next, not behind the repeats. Fails without it: it waited behind ten pledges, 6 a minute.
controlled("public: a new message goes ahead of what we say again", function()
    local GK = backerOf(12)
    W.advance(64)                    -- the round has begun: a few said, the rest waiting
    W.hearBoard("Peer Zero", order(GK, { id = 1, name = GANK }))
    local mark = #W.boardSent
    GK.PublicKilled({ key = GANK })
    W.advance(3)
    local k = W.boardSent[mark + 1]
    assert(k and k.text:sub(1, 2) == "K;", "our claim the next to go, within 3 s")
end, {
    { "new first", "        if not m.again then return i, Room(now, false) end", "        if false then return i, Room(now, false) end" },
    { "marked", '"G#" .. Key(o.poster, o.id), again)', '"G#" .. Key(o.poster, o.id))', PO },
})

-- New ones go first, so one said again that was made before a level up would follow one made after it and read as our
-- level going down: every client would hide us (rule 5.3). A level up lets go of every one waiting. Fails without it:
-- pledges at level 30 went out after our claim at 31.
controlled("public: a level up lets go of what waits to be said again, so our level never reads as down", function()
    local GK = backerOf(12, { level = 30 })
    W.advance(64)
    UnitLevel = function(unit) return unit == "player" and 31 or nil end
    W.LIB.fire("PLAYER_LEVEL_UP", 31)
    W.hearBoard("Peer Zero", order(GK, { id = 1, name = GANK }))
    GK.PublicKilled({ key = GANK })
    local mark = #W.boardSent
    W.advance(10 * 60)
    local k, low = nil, 0
    for i = mark + 1, #W.boardSent do
        local f = W.boardSent[i].text
        if f:sub(1, 2) == "K;" then k = i end
        if k and f:sub(1, 2) == "G;" and f:match("^G;1;[^;]+;1;%d+;(%d+);") == "30" then low = low + 1 end
    end
    assert(k, "our claim went out")
    eq(low, 0, "no pledge at 30 after our claim at 31")
end, {
    { "lets go", "        if queue[i].again then table.remove(queue, i) end\n", "" },
})

controlled("public orders: an open order past its time closes, ours said so, and closed ones go after a week", function()
    local GK = boardOn()
    W.hearBoard(KARI, order(GK, { expires = time() + 100 }))
    W.advance(200)
    GK.PublicSweep()
    eq(held(GK, KARI, 1).state, "e")
    W.advance(8 * GK.DAY)
    GK.PublicSweep()
    eq(held(GK, KARI, 1), nil, "gone after a week")
end, {
    { "expiry", '        if o.state == "o" and (o.expires or 0) <= now then', "        if false then", PO },
    { "a week", "                s.orders[key] = nil", "", PO },
})

controlled("public orders: a player who never turns the board on keeps nothing of it", function()
    local GK = boot()
    W.advance(3600)
    GK.PublicSweep()
    eq(GK.db.publicOrders, nil, "no saved table")
    eq(#GK.PublicOrders(), 0)
    eq(GK.PublicCanPost({ key = GANK }), false)
end, {
    { "made only when on", "        if not (GK.PublicActive and GK.PublicActive()) then return nil end", "", PO },
})

-- What we owe on a public claim (rules 4.1-4.6): kept with the order, a letter for it, and paid or refused by us alone.
local function letters(GK)
    local got = {}
    GK.PublicClaimLetter = function(o, share) got[#got + 1] = { o = o, share = share } end
    return got
end

controlled("public orders: a claim on an order we backed is what we owe its hunter, with a letter; paying takes it off", function()
    local GK = boardOn()
    local got = letters(GK)
    W.hearBoard(KARI, order(GK))
    assert(GK.PublicPledge(KARI, 1, 30000))
    W.hearBoard(EDVARD, signed(GK, "K", 1, KARI, 1, 45))
    local owed = GK.PublicOwed()
    eq(#owed, 1)
    eq(owed[1].to, EDVARD)
    eq(owed[1].share, 30000)
    eq(owed[1].public, true)
    eq(#got, 1, "a letter")
    eq(got[1].share, 30000)
    W.hearBoard("Peer One", signed(GK, "K", 1, KARI, 1, 45))
    eq(#got, 1, "a later claim makes no second debt")
    assert(GK.PublicPaid(owed[1].o))
    eq(#GK.PublicOwed(), 1, "marked paid by hand: still on the list, so gold sent after counts (1.17.2)")
    assert(GK.PublicPaid(owed[1].o, "s"))
    eq(#GK.PublicOwed(), 0, "paid with gold: off the list")
    eq(GK.PublicPaid(owed[1].o, "s"), false, "paid once")
    eq(GK.PublicPaid(owed[1].o), false, "and a mark after the gold changes nothing")
end, {
    { "the debt", "    Owe(o, now)" .. NL .. "    -- ours: the order says so", "    -- ours: the order says so", PO },
    { "the letter", "    if GK.PublicClaimLetter then GK.PublicClaimLetter(o, share) end", "", PO },
    { "paid leaves", "if d and not d.refused and not (d.paid and d.by ~= \"m\") then", "if d then", PO },
    { "by hand stays", "if d and not d.refused and not (d.paid and d.by ~= \"m\") then", "if d and not d.refused and not d.paid then", PO },
})

controlled("public orders: a W naming a hunter whose K we missed is a debt too", function()
    local GK = boardOn()
    letters(GK)
    W.hearBoard(KARI, order(GK))
    assert(GK.PublicPledge(KARI, 1, 20000))
    W.hearBoard(KARI, order(GK, { rev = 2, state = "c", hunter = EDVARD }))
    eq(#GK.PublicOwed(), 1)
    eq(GK.PublicOwed()[1].to, EDVARD)
end, {
    { "the debt from a W", "            Pause(s, o.n, now)" .. NL .. "            Owe(o, now)", "            Pause(s, o.n, now)", PO },
})

controlled("public orders: as its poster we owe our reward, and paying says paid on the order", function()
    local GK = boardOn()
    letters(GK)
    GK.char.foes[GANK] = { k = 0, d = 1, hits = {}, last = time(), lastDeath = time() }
    local o = assert(GK.PublicPost({ key = GANK, rf = "Orc" }, 200000, "g"))
    W.hearBoard(KARI, signed(GK, "K", 1, ME, o.id, 50))
    eq(o.state, "c")
    local owed = GK.PublicOwed()
    eq(#owed, 1)
    eq(owed[1].to, KARI)
    eq(owed[1].share, 200000)
    W.advance(10)
    W.boardSent = {}
    assert(GK.PublicPaid(o))
    eq(o.state, "p", "paid by the poster")
    W.advance(5)
    local last = W.boardSent[#W.boardSent]
    assert(last and last.text:find(";p;" .. KARI .. ";", 1, true), "the order says paid: " .. tostring(last and last.text))
end, {
    { "paid on the order", '        Close(o, "p", time())', "", PO },
})

controlled("public orders: no debt for our own kill or where we put nothing in; refusing keeps a dispute here", function()
    local GK = boardOn()
    letters(GK)
    W.hearBoard(KARI, order(GK, { id = 1, name = nameOf("Orc", 1) }))
    W.hearBoard(EDVARD, signed(GK, "K", 1, KARI, 1, 45))
    eq(#GK.PublicOwed(), 0, "no gold of ours in it")
    -- our own kill, made on another PC: the poster's order names us as its hunter
    W.hearBoard(KARI, order(GK, { id = 2, name = nameOf("Orc", 2) }))
    assert(GK.PublicPledge(KARI, 2, 10000))
    W.hearBoard(KARI, order(GK, { id = 2, rev = 2, name = nameOf("Orc", 2), state = "c", hunter = ME }))
    eq(#GK.PublicOwed(), 0, "our own kill: nobody to pay")
    W.hearBoard(KARI, order(GK, { id = 3, name = nameOf("Orc", 3) }))
    assert(GK.PublicPledge(KARI, 3, 10000))
    W.hearBoard(EDVARD, signed(GK, "K", 1, KARI, 3, 45))
    local owed = GK.PublicOwed()
    eq(#owed, 1)
    assert(GK.PublicRefuse(owed[1].o))
    eq(#GK.PublicOwed(), 0, "not convinced: off the mailbox's card")
    assert(owed[1].o.owed.refused, "kept as a dispute")
end, {
    { "our own kill", "or not o.hunter or o.hunter == Me() then return end", "or not o.hunter then return end", PO },
    { "nothing in", "if share <= 0 or o.owed", "if o.owed", PO },
})

-- ---------------------------------------------------------------------------
-- The public leaderboard (Core/PublicScores.lua, rules 6.1-6.6)
-- ---------------------------------------------------------------------------
local PS = "Core/PublicScores.lua"

--- A client with the board on, its class a rogue's, and this week's score as given.
local function scoresOn(week, opts)
    _G.UnitClass = function() return "Rogue", "ROGUE" end
    local GK, LIB = boardOn(opts)
    local w = GK.Week()
    for k, v in pairs(week or {}) do w[k] = v end
    return GK, LIB
end

--- An L as a peer's client makes it: points, kills, assists, deaths this week, and t for the rest.
local function score(GK, p, k, a, d, t)
    t = t or {}
    return signed(GK, "L", 1, t.level or 50, t.class or "WARRIOR", t.week or GK.WeekId(), p, k, a, d, t.side or "A")
end

--- The L messages we sent since the last look, and forget them.
local function sentScores()
    local out = {}
    for _, m in ipairs(W.boardSent) do
        if m.text:sub(1, 2) == "L;" then out[#out + 1] = m.text end
    end
    W.boardSent = {}
    return out
end

controlled("public leaderboard: a peer's row is ranked with ours by points, a newer one replaces it, a hidden player's goes", function()
    local GK = scoresOn({ p = 30, k = 5, a = 2, d = 1 })
    W.hearBoard(KARI, score(GK, 40, 6, 1, 2))
    local rows = GK.PublicScores()
    eq(#rows, 2)
    eq(rows[1].who, KARI)
    eq(rows[1].p, 40)
    eq(rows[1].c, "WARRIOR")
    eq(rows[1].l, 50)
    eq(rows[2].me, true, "ours, under theirs")
    eq(rows[2].p, 30)
    W.advance(60)
    W.hearBoard(KARI, score(GK, 50, 8, 1, 3))
    eq(GK.PublicScore(KARI).p, 50, "their newer word")
    eq(GK.PublicScore(KARI).d, 3)
    GK.PublicHide(KARI)
    eq(GK.PublicScore(KARI), nil, "hidden by us: off the board")
    eq(#GK.PublicScores(), 1)
end, {
    { "reading L", 'GK.OnPublic("L", OnScore)', "", PS },
    { "a newer row", "        for _, k in ipairs(NUMS) do r[k] = x[k] end", "", PS },
    { "hidden players", "and not (GK.PublicHidden and GK.PublicHidden(who))", "", PS },
})

controlled("public leaderboard: held to the guild's bounds - 9 a kill, 5 an assist, never down, no faster than GROW an hour", function()
    local GK = scoresOn()
    -- more points than one kill can make
    W.hearBoard(KARI, score(GK, 10, 1, 0, 0))
    eq(GK.PublicScore(KARI), nil, "10 points from one kill")
    W.hearBoard(KARI, score(GK, 9, 1, 0, 0))
    eq(GK.PublicScore(KARI), nil, "hidden for the week: not taken in again")
    W.hearBoard(NICE, score(GK, 14, 1, 1, 0))
    eq(GK.PublicScore(NICE).p, 14, "9 for the kill and 5 for the assist")
    -- a number that goes down
    W.hearBoard(EDVARD, score(GK, 18, 2, 0, 1))
    eq(GK.PublicScore(EDVARD).p, 18)
    W.advance(60)
    W.hearBoard(EDVARD, score(GK, 18, 2, 0, 0))
    eq(GK.PublicScore(EDVARD), nil, "a death taken back")
    -- growth: an hour's worth at once, then GROW an hour
    W.hearBoard("Peer One", score(GK, 20, 3, 0, 0))
    W.hearBoard("Peer Two", score(GK, 20, 3, 0, 0))
    W.advance(60)
    W.hearBoard("Peer One", score(GK, 620, 73, 0, 0))
    eq(GK.PublicScore("Peer One"), nil, "600 points in a minute")
    W.advance(2 * 3600)
    W.hearBoard("Peer Two", score(GK, 520, 63, 0, 0))
    eq(GK.PublicScore("Peer Two").p, 520, "500 in two hours: within three hours' worth")
end, {
    { "points a kill", "    if x.p > kill * x.k + assist * x.a then return false end", "", PS },
    { "never down", "        if r and x[k] < (r[k] or 0) then return false end", "", PS },
    { "growth", "        if x[k] - from > GROW[k] * hours then return false end", "", PS },
})

controlled("public leaderboard: a new row is no bigger than the week so far allows", function()
    _G.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return 7 * 24 * 3600 - 2 * 3600 end }
    local ok, err = pcall(function()
        local GK = scoresOn()
        W.hearBoard(KARI, score(GK, 700, 80, 0, 0))
        eq(GK.PublicScore(KARI), nil, "700 points two hours into the week")
        W.hearBoard(EDVARD, score(GK, 500, 60, 0, 0))
        eq(GK.PublicScore(EDVARD).p, 500, "500 is within three hours' worth")
    end)
    _G.C_DateAndTime = nil
    if not ok then error(err, 0) end
end, {
    { "the week so far", 'if ok and type(secs) == "number" and not', 'if false and not', PS },
})

controlled("public leaderboard: not another week's row, a bad number, or one from the other side - that turns it off", function()
    local GK = scoresOn()
    W.hearBoard(KARI, score(GK, 10, 2, 0, 0, { week = GK.WeekId() + 1 }))
    eq(GK.PublicScore(KARI), nil, "another week's")
    W.hearBoard(EDVARD, score(GK, "x", 2, 0, 0))
    eq(GK.PublicScore(EDVARD), nil, "not a number")
    W.hearBoard(NICE, score(GK, 10, 2, 0, 0, { side = "H" }))
    eq(GK.PublicScore(NICE), nil, "the other side's")
    eq(GK.PublicStatus().off, "OTHER_SIDE", "the board goes off (rule 8.6)")
end, {
    { "this week only", "    if Int(f[5], 0, 2 ^ 31) ~= s.week then return end", "", PS },
    { "the other side", "    if side ~= Side() then", "    if false then", PS },
})

controlled("public leaderboard: 100 rows kept, and a new one only in place of a lower one", function()
    local GK = scoresOn()
    for i = 1, 100 do W.hearBoard(nameOf("Peer", i), score(GK, i, i, 0, 0)) end
    eq(#GK.PublicScores(), 101, "100 and ours")
    W.hearBoard("Peer Low", score(GK, 1, 1, 0, 0))
    eq(GK.PublicScore("Peer Low"), nil, "no higher than the lowest")
    W.hearBoard("Peer High", score(GK, 500, 60, 0, 0))
    eq(GK.PublicScore("Peer High").p, 500, "taken in")
    eq(GK.PublicScore(nameOf("Peer", 1)), nil, "in the lowest one's place")
    eq(#GK.PublicScores(), 101)
end, {
    { "a hundred", "    if Count(s, false) - Ours(s) >= TOP then", "    if false then", PS },
    { "only a higher", "        if not lowKey or x.p <= low then return end", "        if not lowKey then return end", PS },
})

-- The page shows every row the client keeps, 100 and ours (#66; the owner, 2026-12-07: "slik at det vises mer enn
-- 25"). Fails without it: the page stopped at the top 25 and you.
controlled("public leaderboard: the page lists the top 100, and you under them", function()
    local GK = boardPages((scoresOn()))
    for i = 1, 100 do W.hearBoard(nameOf("Peer", i), score(GK, i, i, 0, 0)) end
    local items = GK.PublicBoardItems()
    eq(#items, 101, "the top 100 and you")
    eq(items[100].rank, 100)
    eq(items[101].mine, true, "you, at your own place")
    eq(items[101].rank, 101)
end, {
    { "the top 100", "GK.BOARD_MAX or 100", "25", "UI/PublicBoard.lua" },
})

controlled("public leaderboard: ours goes when it changed - every 15 minutes near the top, else hourly - and after joining", function()
    local GK = scoresOn()
    W.advance(120)
    eq(#sentScores(), 0, "an empty week says nothing, after joining or later")
    local w = GK.Week()
    w.p, w.k = 5, 1
    W.advance(63)
    local said = sentScores()
    eq(#said, 1, "a change goes")
    assert(said[1]:find("^L;1;60;ROGUE;" .. GK.WeekId() .. ";5;1;0;0;A;%x+$"), said[1])
    w.p, w.k = 10, 2
    W.advance(5 * 60)
    eq(#sentScores(), 0, "not within 15 minutes")
    W.advance(11 * 60)
    eq(#sentScores(), 1, "after 15")
    W.advance(30 * 60)
    eq(#sentScores(), 0, "unchanged: nothing")
    -- out of reach of the top 100: hourly
    for i = 1, 100 do W.hearBoard(nameOf("Peer", i), score(GK, 1000 + i, 130, 0, 0)) end
    w.p, w.k = 15, 3
    W.advance(16 * 60)
    eq(#sentScores(), 0, "far down: not after 15 minutes")
    W.advance(30 * 60)
    eq(#sentScores(), 1, "after an hour")
    -- joining again: ours, changed or not, 60 s after
    GK.SetPublicBoard(false)
    GK.SetPublicBoard(true)
    W.advance(30)
    eq(#sentScores(), 0, "not at once")
    W.advance(35)
    eq(#sentScores(), 1, "60 s after joining")
end, {
    { "an empty week", "    if not s or w.p + w.k + w.a + w.d == 0 then return end", "    if not s then return end", PS },
    { "only a change", "        if text == said.text then return end", "", PS },
    { "15 minutes", "        if t - said.at < ((not bar or w.p > bar) and SOON or LATER) then return end", "", PS },
    { "hourly", "and SOON or LATER) then return end", "and SOON or SOON) then return end", PS },
    { "after joining", "C_Timer.After(AFTER_JOIN, function() SayMine(true) end)",
      "C_Timer.After(AFTER_JOIN, function() SayMine(false) end)", PS },
})

-- Our own message never comes back to us, so nothing kept the row of a character we had logged off: the alt stood on
-- every board but ours ("jeg logget av alten min og inn på mainen og ser ikke alten min på leaderboardet", the owner,
-- 2026-12-02).
controlled("public leaderboard: ours is kept once it has gone, so the account's other characters see it", function()
    local A = scoresOn({ p = 7, k = 1, d = 2 }, { me = "Kari-Realm" })
    local alt = A.Lib.Me()                 -- the name alone, as the board keys it (Core.lua's GK.Lib)
    W.advance(63)
    assert(#sentScores() >= 1, "the alt says its week")      -- the minute's look and the join's, both
    eq(#A.PublicScores(), 1, "on the alt: its own row once, from the week")
    local saved = { db = A.db, char = A.char }
    local M = scoresOn(nil, { me = "Edvard-Realm", db = saved.db })
    local r = M.PublicScore(alt)
    if not r then error("the alt is not on the main's board", 0) end
    eq(r.me, nil, "the alt's row, not the main's")
    eq(r.p .. "/" .. r.k .. "/" .. r.d, "7/1/2", "what the alt said")
    eq(r.c, "ROGUE")
    eq(r.l, 60)
    eq(#M.PublicScores(), 2, "the alt and the main")
    local A2 = scoresOn(nil, { me = "Kari-Realm", db = saved.db, char = saved.char })
    eq(#A2.PublicScores(), 1, "back on the alt: its row once, not twice")
    eq(A2.PublicScores()[1].me, true)
end, {
    { "kept once it has gone", "        KeepMine(s, w, level, cls, t)", "", PS },
})

-- Our characters' rows are kept on top of the hundred (KeepMine). Fails without it: the hundredth stranger took the
-- place of the alt's row, the lowest on the board, and the alt was gone from the account's board (review of #47,
-- 2026-12-05).
controlled("public leaderboard: a full board never pushes out our own characters' rows", function()
    local A = scoresOn({ p = 7, k = 1 }, { me = "Kari-Realm" })
    local alt = A.Lib.Me()
    W.advance(63)
    local saved = A.db
    local M = scoresOn(nil, { me = "Edvard-Realm", db = saved })
    for i = 1, 100 do W.hearBoard(nameOf("Peer", i), score(M, 100 + i, 30, 0, 0)) end
    W.hearBoard("Peer High", score(M, 500, 60, 0, 0))
    eq(M.PublicScore("Peer High").p, 500, "a higher one still taken in")
    eq(M.PublicScore(nameOf("Peer", 1)), nil, "in the lowest stranger's place")
    local r = M.PublicScore(alt)
    if not r then error("the alt's row was pushed out", 0) end
    eq(r.p, 7)
    eq(#M.PublicScores(), 102, "a hundred strangers, the alt and us")
end, {
    { "on top of the hundred", "    if Count(s, false) - Ours(s) >= TOP then", "    if Count(s, false) >= TOP then", PS },
    { "never pushed out", "            if not y.hidden and not y.mine and (not low", "            if not y.hidden and (not low", PS },
})

controlled("public leaderboard: our own kept row is not one of the hundred ours must beat", function()
    local GK = scoresOn({ p = 500, k = 60 })
    for i = 1, 99 do W.hearBoard(nameOf("Peer", i), score(GK, 1000 + i, 130, 0, 0)) end
    W.hearBoard("Peer Low", score(GK, 3, 1, 0, 0))
    W.advance(63)
    assert(#sentScores() >= 1, "ours goes, and is kept")     -- the minute's look and the join's, both
    W.advance(120)
    sentScores()                                 -- the second of them goes out a moment later
    -- a death: the text changes and the points do not. The hundredth peer has 3, so ours still could make the top 100
    GK.Week().d = 1
    W.advance(16 * 60)
    eq(#sentScores(), 1, "after 15 minutes, not an hour: our own 500 is not the bar")
end, {
    { "not our own row", "        if not r.hidden and not r.mine and who ~= me then", "        if not r.hidden then", PS },
})

-- ---------------------------------------------------------------------------
-- Shame and Kudos's card in its rich form (UI/NotesUI.lua's RichCard, the owner's pick "B" of three, 2026-12-07)
-- ---------------------------------------------------------------------------
local NU = "UI/NotesUI.lua"

controlled("a Shame card's rich form: the list over the name, three tiles, a row per note with its tag's icon or the seal",
    function()
    local GK = bootUI()
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + 10, "", "Ninja looter", "ROGUE", "Orc", 60, "took the chest: twice"))
    W.receive(GK, KARI, msg("L", 1, GANK, "watch", B + 11))
    W.receive(GK, EDVARD, msg("L", 1, GANK, "watch", B + 15))
    W.receive(GK, EDVARD, msg("N", 1, GANK, 1, B + 20, "", "", "", "", "", "agreed"))
    W.receive(GK, EDVARD, msg("V", 1, GANK, KARI, 1, 1, B + 21))
    W.receive(GK, KARI, msg("N", 1, GANK, 2, B + 30, "", "", "", "", "", "again"))
    local r = GK.NoteCard(GANK, "watch").rich
    eq(r.head, "Gank Master")
    eq(r.kicker, "Shame", "the list over the name")
    eq(r.kickerInk, nil, "Shame in the card's own red")
    eq(r.seal, "seal_red", "the note sheet's seal for Shame")
    eq(r.info, "Put on Shame 3 days ago")
    eq(table.concat(r.tiles[1], "|"), "2|Players|Edvard, Kari", "who put them on it")
    eq(table.concat(r.tiles[2], "|"), "+1|Votes|on 3 notes", "the votes on every note")
    eq(table.concat(r.tiles[3], "|"), "3 days|Latest|from Kari", "Kari's note after Edvard's mark")
    eq(#r.sections, 1, "one tag given once: no Tags section")
    local sec = r.sections[1]
    eq(sec.head, "What they say")
    eq(sec.kind, "notes")
    eq(sec.ink, nil)
    eq(#sec.rows, 3)
    eq(sec.rows[1].text, '"again"', "the newest first")
    eq(sec.rows[1].under, "Kari - 3 days ago")
    eq(sec.rows[1].right, nil, "no votes, no number")
    eq(sec.rows[1].icon, MEDIA .. "seal_red", "no tag: the list's seal")
    eq(sec.rows[1].trim, nil, "a seal is drawn whole")
    eq(sec.rows[2].text, '"agreed"')
    eq(sec.rows[2].under, "Edvard - 3 days ago")
    eq(sec.rows[3].text, '"took the chest: twice"')
    eq(sec.rows[3].right, "+1")
    eq(sec.rows[3].icon, GK.TagIcon("Ninja looter"), "its tag's icon")
    eq(sec.rows[3].trim, true, "trimmed of the icon's border")
end, {
    { "no rich form", "    d.rich = RichCard(key, p, s, shown, notes)", "", NU },
    { "no tag icon", "local icon = n.tag and GK.TagIcon(n.tag)", "local icon = nil", NU },
    { "no votes on a row", "right = g.score ~= 0 and ScoreText(g.score) or nil,", "right = nil,", NU },
    { "notes counted as players", "tostring(#authors)", "tostring(#notes)", NU },
    { "the latest a mark only", "if n.list == shown and n.ts > latest then latest, latestBy = n.ts, n.author end",
        "if false then end", NU },
})

controlled("a player on both lists: the shown list's notes first, Kudos in green, the rest counted, tags given twice",
    function()
    local GK = bootUI()
    W.receive(GK, KARI, msg("N", 1, GANK, 1, B + 10, "", "Kind", "", "", "", "healed me"))
    W.receive(GK, KARI, msg("L", 1, GANK, "kudos", B + 11))
    W.advance(20)
    GK.AddNote(GANK, "kind soul", "Kind", "kudos")
    W.advance(1)
    GK.AddNote(GANK, "rude", "Toxic", "watch")
    for i = 1, 3 do
        W.advance(1)
        GK.AddNote(GANK, "extra " .. i, nil, "watch")
    end
    local k = GK.NoteCard(GANK, "kudos").rich
    eq(k.kicker, "Kudos")
    eq(k.seal, "rank_1", "the note sheet's laurel")
    eq(k.kickerInk, GK.GREEN, "Kudos over the name in the skin's green")
    eq(table.concat(k.tiles[1], "|"), "2|Players|you, Kari", "me first")
    eq(k.tiles[3][3], "from you")
    eq(#k.sections, 3, "Kudos, Also has Shame, Tags")
    eq(k.sections[1].head, "What they say")
    eq(k.sections[1].ink, GK.GREEN, "Kudos's heading in green")
    eq(#k.sections[1].rows, 2)
    eq(k.sections[1].rows[1].text, '"kind soul"')
    eq(k.sections[1].rows[2].text, '"healed me"')
    eq(k.sections[1].rows[2].icon, GK.TagIcon("Kind"))
    local sh = k.sections[2]
    eq(sh.head, "Also has Shame")
    eq(sh.ink, nil, "Shame's heading in red, on a Kudos card too")
    eq(#sh.rows, 3, "two blocks: two rows each, and a line for the rest")
    eq(sh.rows[1].text, '"extra 3"')
    eq(sh.rows[2].text, '"extra 2"')
    eq(sh.rows[3].plain, true)
    eq(sh.rows[3].text, "and 2 more.")
    eq(sh.rows[3].more, 2, "for the page to count on when it has room for fewer")
    eq(k.sections[3].head, "Tags")
    eq(k.sections[3].rows[1][2], GK.TagText("Kind", 12) .. " \195\151" .. 2, "Kind, from Kari and me")
    eq(k.sections[3].ink, GK.GREEN)
    local w = GK.NoteCard(GANK, "watch").rich
    eq(w.kicker, "Shame")
    eq(w.kickerInk, nil)
    eq(w.sections[1].rows[1].text, '"extra 3"', "the shown list's notes first")
    eq(w.sections[2].head, "Also has Kudos")
    eq(w.sections[2].ink, GK.GREEN)
end, {
    { "Kudos in red over the name", 'rich.kickerInk = shown == "kudos" and green or nil', "rich.kickerInk = nil", NU },
    { "Kudos's heading in red", 'kind = "notes", rows = rows, ink = list == "kudos" and green or nil }',
        'kind = "notes", rows = rows }', NU },
    { "every row and no count", "local shown = #groups > room and room - 1 or #groups",
        "local shown = math.min(#groups, room)", NU },
    { "a tag given twice not worth a line", "worth = worth or (counts[tag] or 0) > 1", "worth = worth", NU },
    { "the count not kept", ', more = #groups - shown }', ' }', NU },
})

controlled("a card for nobody's list: plain notes, the rest counted; nothing written: one line", function()
    local GK = bootUI()
    for i = 1, 8 do W.receive(GK, KARI, msg("N", 1, GANK, i, B + i, "", "", "", "", "", "note " .. i)) end
    local r = GK.NoteCard(GANK).rich
    eq(r.kicker, "Notes", "on no list since Marked went")
    eq(r.seal, nil)
    eq(#r.tiles, 0)
    local rows = r.sections[1].rows
    eq(r.sections[1].head, "What they say")
    eq(#rows, 5, "four notes and the rest counted")
    eq(rows[1].text, '"note 8"')
    eq(rows[1].icon, nil, "no list's seal: the page's portrait")
    eq(rows[5].text, "and 4 more.")
    GK.Person("Empty-Realm", true)
    local e = GK.NoteCard("Empty-Realm").rich
    eq(e.kicker, "Notes")
    eq(e.sections[1].kind, "facts")
    eq(e.sections[1].rows[1][2], "Nothing is written down about them.")
end, {
    { "no word over the name", 'rich.kicker = "Notes"', "rich.kicker = nil", NU },
})

-- What hid each hidden player (#77): "vi vet ikke hvordan han dukket opp der" (the owner, 2026-12-07), of a player
-- the level check had hidden on two clients. The first reason is kept; Unhide, or being let go for room, forgets it; a
-- reason we don't know, or one from a saved file that isn't ours, is none. Fails without it: GK.PublicHide took no reason
-- and the list had none to give.
controlled("public: what hid each hidden player is kept with them - the first reason, forgotten when shown again or let go", function()
    local GK = boardOn()
    local function Why(who)
        for _, h in ipairs(GK.PublicHiddenList()) do
            if h.who == who and not h.on then return h.why or "none" end
        end
    end
    GK.PublicHide(KARI, true, "you")
    W.advance(1)
    GK.PublicHide(KARI, true, "lower")              -- hidden already
    GK.PublicHide(EDVARD, true, "made up")
    GK.db.publicHidden[POLSE] = time()              -- hidden before the reasons were kept
    GK.PublicHideOrdersOn(GAERD)
    eq(Why(KARI), "you", "the first reason")
    eq((GK.db.publicHiddenWhy or {})[EDVARD], nil, "a reason we don't know is not kept")
    eq(Why(EDVARD), "none")
    eq(Why(POLSE), "none", "...nor is there one from before")
    local target
    for _, h in ipairs(GK.PublicHiddenList()) do
        if h.on then target = h end
    end
    eq(target and target.why, "you", "orders on a target: only you hide those")
    GK.db.publicHiddenWhy[POLSE] = "|cffff0000Hacked|r"
    eq(Why(POLSE), "none", "a saved reason that isn't ours")
    GK.PublicHide(POLSE, false)
    GK.PublicHide(KARI, false)
    eq((GK.db.publicHiddenWhy or {})[KARI], nil, "shown again: no reason left")
    GK.PublicHide(KARI, true)
    eq(Why(KARI), "none", "...so hidden again with none, it has none")
    GK.PublicHide(KARI, false)
    GK.PublicHide(KARI, true, "fast")
    eq(Why(KARI), "fast", "...and with one, the new one")
    W.advance(1)
    for i = 1, 200 do
        GK.PublicHide("Name" .. i, true, "seen")
        W.advance(1)
    end
    eq(GK.PublicHidden(KARI), false, "200 since: let go for room")
    eq((GK.db.publicHiddenWhy or {})[KARI], nil, "...and its reason with it")
    eq(count(GK.db.publicHiddenWhy), 200, "a reason for each one hidden, no more")
    eq(Why("Name200"), "seen")
end, {
    { "the first kept", "    local fresh = on ~= false and list[key] == nil\n", "    local fresh = on ~= false\n" },
    { "only ours", "    if fresh and WHY[why] then whys[key] = why end", "    if fresh and why then whys[key] = why end" },
    { "only ours, read", "why = WHY[whys[who]] and whys[who] or nil }", "why = whys[who] }" },
    { "forgotten", "        if list[k] == nil then whys[k] = nil end\n", "" },
})

-- The search box on the tabs (#75; the owner's pick A, 2026-12-07): the rows whose name holds the letters, in any case and
-- as plain text, a heading kept with its rows and dropped with none left under it. Fails without GK.SearchItems: there
-- is no such function.
controlled("ledger: a search keeps the rows whose name holds the letters, any case, and a heading with its rows", function()
    local GK = bootLedger()
    local items = {
        { header = true, name = "FULFILLED" },
        { name = "Kari Nordmann" }, { name = "Edvard Grim" },
        { header = true, name = "OPEN" },
        { name = "Pølse Hans" }, { name = "Gærd Balle" }, { key = "x:no name" },
    }
    local function Names(list)
        local out = {}
        for _, it in ipairs(list) do out[#out + 1] = (it.header and "#" or "") .. (it.name or it.key) end
        return table.concat(out, "|")
    end
    eq(GK.SearchItems(items, nil), items, "nothing typed: the list as it was")
    eq(GK.SearchItems(items, ""), items, "...and an empty box the same")
    eq(Names(GK.SearchItems(items, "KARI")), "#FULFILLED|Kari Nordmann", "any case, and its heading with it")
    eq(Names(GK.SearchItems(items, "ar")), "#FULFILLED|Kari Nordmann|Edvard Grim", "inside a name, the heading once")
    eq(Names(GK.SearchItems(items, "an")), "#FULFILLED|Kari Nordmann|#OPEN|Pølse Hans", "under both headings")
    eq(Names(GK.SearchItems(items, "balle")), "#OPEN|Gærd Balle", "a heading with nothing found under it goes")
    eq(Names(GK.SearchItems(items, "%a")), "", "plain text: %a is no letter")
    eq(Names(GK.SearchItems(items, "x:")), "", "a row with no name is never found")
end, {
    { "an empty box", '    if type(text) ~= "string" or text == "" then return items end',
      '    if type(text) ~= "string" then return items end', "UI/Window.lua" },
    { "any case", '        elseif (it.name or ""):lower():find(want, 1, true) then',
      '        elseif (it.name or ""):find(want, 1, true) then', "UI/Window.lua" },
    { "plain text", '        elseif (it.name or ""):lower():find(want, 1, true) then',
      '        elseif (it.name or ""):lower():find(want) then', "UI/Window.lua" },
    { "the heading kept", "                out[#out + 1] = head\n", "", "UI/Window.lua" },
    { "the heading once", "                head = nil\n", "", "UI/Window.lua" },
})

-- "ingen av de andre er med i guilden. så det skal jo ikke gis penger til de da" (the owner, 2026-12-15): our kill on a
-- guild order, in a group of a guildmate the lib knows, one only the game says is ours, and a stranger. The stranger
-- gets no part of the bounty and is not named.
controlled("guild orders: only guildmates in our group share the bounty, never a stranger with us", function()
    local GK, LIB = bootOrders()
    W.LIB.Debounce = function() end
    GK.FaceOf = function() return {} end
    local saved = {}
    local stubs = {
        IsInGroup = function() return true end,
        IsInRaid = function() return false end,
        GetNumGroupMembers = function() return 4 end,
        UnitExists = function(unit) return W.units[unit] ~= nil end,
        UnitIsUnit = function(a, b) return a == b end,
        UnitIsVisible = function(unit) return W.units[unit] ~= nil end,
        UnitIsInMyGuild = function(unit) return unit == "party2" end,
    }
    for k, fn in pairs(stubs) do saved[k], _G[k] = _G[k], fn end
    local ok, err = pcall(function()
        W.LIB.guildHeard[W.LIB.FullName(KARI)] = true           -- heard on the guild's addon channel
        W.units.party1, W.units.party2, W.units.party3 = KARI, GAERD, POLSE
        assert(GK.PostOrder({ key = GANK, c = "ROGUE", r = "Orc", l = 60 }, 9000), "posted")
        local o
        for _, x in pairs(GK.Store().orders) do if x.by == ME then o = x end end
        GK.Fulfil(o, "Searing Gorge")
        eq(table.concat(o.helpers or {}, ","), KARI .. "," .. GAERD, "the two guildmates, not the stranger")
        local to = {}
        for _, e in ipairs(GK.Owed()) do to[#to + 1] = e.to .. " " .. e.share end
        table.sort(to)
        eq(table.concat(to, ", "), GAERD .. " 3000, " .. KARI .. " 3000", "a third each, nothing to the stranger")
        local f
        for _, m in ipairs(W.takeSent()) do if m.text:sub(1, 2) == "F;" then f = m.text end end
        eq(fieldsOf(f)[6], KARI .. "," .. GAERD, "the F names only them")
    end)
    for k in pairs(stubs) do _G[k] = saved[k] end
    W.units.party1, W.units.party2, W.units.party3 = nil, nil, nil
    if not ok then error(err, 0) end
end, {
    { "only guildmates", "and InMyGuild(unit, key) then", " then", "Core/Guild.lua" },
    { "the lib's guildmates", "        if LIB.KnownGuildie(key) then return true end\n", "", "Core/Guild.lua" },
    { "the game's guildmates", "        return yes == true\n", "        return false\n", "Core/Guild.lua" },
})

-- "uten penger, la de fade bort. med penger, stå til de er drept. øk antall orders hver kan legge ut til 15" (the owner,
-- 2026-12-15). An order with gold goes out with an end two weeks on, for a client from before that keeps no more.
controlled("guild orders: with gold one stays up until they die, with none it runs out, fifteen open each", function()
    local GK = bootOrders()
    W.LIB.Debounce = function() end
    GK.FaceOf = function() return {} end
    GK.PruneRecent = GK.PruneRecent or function() end
    GK.PruneSeen = GK.PruneSeen or function() end
    W.takeSent()
    local now = time()
    local gold = assert(GK.PostOrder({ key = "Gold One", c = "ROGUE", r = "Orc", l = 60 }, 5000), "with gold")
    local none = assert(GK.PostOrder({ key = "None One", c = "ROGUE", r = "Orc", l = 60 }, 0), "with none")
    local said
    for _, m in ipairs(W.takeSent()) do
        if m.text:sub(1, 2) == "C;" and fieldsOf(m.text)[4] == "Gold One" then said = m.text end
    end
    assert(said, "the one with gold went out")
    eq(tonumber(fieldsOf(said)[11]) >= now + 14 * GK.DAY, true, "its end said two weeks on")
    -- Kari's, with gold, heard with three days to run
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 201, "Peer Gold-Realm", "ROGUE", "Orc", 35, "", 2000, now,
        now + 3 * GK.DAY, "o", "", ""), "GUILD", KARI)
    local hers = GK.Store().orders[KARI .. "#201"]
    assert(hers and hers.state == "o", "Kari's order kept")
    W.advance(8 * GK.DAY)
    GK.Sweep()
    eq(gold.state, "o", "ours with gold: still up after a week")
    eq(hers.state, "o", "Kari's with gold: the same")
    eq(none.state, "e", "with none: run out")
    W.advance(60 * GK.DAY)
    GK.Sweep()
    eq(gold.state, "o", "two months on: still up")
    -- fifteen open each, ours and a guildmate's; the one with none is no longer one of ours
    for i = 1, 14 do
        assert(GK.PostOrder({ key = "Target " .. i, c = "ROGUE", r = "Orc", l = 60 }, 0), "order " .. i)
    end
    eq(#GK.MyOpenOrders(), 15, "fifteen open")
    eq(GK.PostOrder({ key = "Too Many", c = "ROGUE", r = "Orc", l = 60 }, 0), nil, "the sixteenth waits")
    local t = time()
    for i = 2, 16 do
        GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 200 + i, "Peer " .. i .. "-Realm", "ROGUE", "Orc", 35, "", 0, t,
            t + GK.DAY, "o", "", ""), "GUILD", KARI)
    end
    local open = 0
    for _, o in pairs(GK.Store().orders) do if o.by == KARI and o.state == "o" then open = open + 1 end end
    eq(open, 15, "Kari's fifteen kept, the sixteenth not")
end, {
    { "with gold it stays up", " and GK.Pot(o) == 0 and not o.onSight then", " and not o.onSight then", "Core/Guild.lua" },
    { "two weeks on the wire", "    if o.state == \"o\" and (o.onSight or GK.Pot(o) > 0) then return math.max(o.exp or 0, time() + 14 * GK.DAY) end\n",
      "", "Core/Guild.lua" },
    { "fifteen", "local MAX_OPEN_PER_POSTER = 15", "local MAX_OPEN_PER_POSTER = 10", "Core/Guild.lua" },
})

-- "logget på alten min og fikk opp denne. det er en gammel bounty jeg la ut på en av de andre altene mine. over en uke
-- siden ... hvorfor fikk jeg random brev om det?" (the owner, 2026-12-23, #126). An order closed and let go stays let
-- go: a guildmate's copy that never heard it close doesn't bring it back, nor one of this account's other characters'
-- that we don't have, and a copy passed on says the end its poster last said, so it stops going round.
controlled("guild orders: one closed and let go never comes back as new from a guildmate's old copy", function()
    local GK, _, letters = bootOrders()
    W.LIB.Debounce = function() end
    GK.FaceOf = function() return {} end
    GK.PruneRecent = GK.PruneRecent or function() end
    GK.PruneSeen = GK.PruneSeen or function() end
    local s, now = GK.Store(), time()
    -- Kari's, with gold, withdrawn, and two weeks on let go
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 201, "Old One-Realm", "ROGUE", "Orc", 35, "", 2000, now,
        now + 14 * GK.DAY, "o", "", ""), "GUILD", KARI)
    assert(s.orders[KARI .. "#201"], "heard")
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 201, "Old One-Realm", "ROGUE", "Orc", 35, "", 2000, now,
        now + 14 * GK.DAY, "x", "", ""), "GUILD", KARI)
    eq(s.orders[KARI .. "#201"].state, "x", "withdrawn")
    W.advance(15 * GK.DAY)
    GK.Sweep()
    eq(s.orders[KARI .. "#201"], nil, "let go two weeks on")
    -- Edvard never heard it close, and passes it on as open
    local before, t = #letters, time()
    GK.ReceiveForTest("Grudgekeeper", msg("O", 1, KARI, 201, "Old One-Realm", "ROGUE", "Orc", 35, "", 2000, now,
        t + 14 * GK.DAY, "o", "", ""), "GUILD", EDVARD)
    eq(s.orders[KARI .. "#201"], nil, "an old open copy doesn't bring it back")
    eq(#letters, before, "...nor a letter")
    -- one of this account's other characters' that we don't have: let go by this account, whoever still has it
    GK.db.alts = GK.db.alts or {}
    GK.db.alts["Dorn Alt"] = { copy = {} }
    GK.ReceiveForTest("Grudgekeeper", msg("O", 1, "Dorn Alt", 301, "Alt Target-Realm", "ROGUE", "Orc", 35, "", 2000, t,
        t + 14 * GK.DAY, "o", "", ""), "GUILD", EDVARD)
    eq(s.orders["Dorn Alt#301"], nil, "another character of ours: not taken in")
    eq(#letters, before, "...no letter")
    -- a guildmate's we never had still comes in, with its letter
    GK.ReceiveForTest("Grudgekeeper", msg("O", 1, KARI, 202, "New One-Realm", "ROGUE", "Orc", 35, "", 2000, t,
        t + 3 * GK.DAY, "o", "", ""), "GUILD", EDVARD)
    local hers = assert(s.orders[KARI .. "#202"], "a guildmate's new one passed on: taken in")
    eq(#letters, before + 1, "...with its letter")
    -- passed on by us: the end Kari said, not two weeks from now - only she puts it off
    W.advance(3600)
    W.takeSent()
    GK.ReceiveForTest("Grudgekeeper", msg("Q", 1), "GUILD", EDVARD)
    W.advance(30)
    local said
    for _, m in ipairs(W.takeSent()) do
        if m.text:sub(1, 2) == "O;" and fieldsOf(m.text)[4] == "202" then said = m.text end
    end
    assert(said, "passed on")
    eq(tonumber(fieldsOf(said)[12]), hers.exp, "its end as Kari said it")
    eq(hers.exp, t + 3 * GK.DAY)
end, {
    { "remembered as closed", "                Shut(s, key, now)" .. NL, "", "Core/Guild.lua" },
    { "our other characters'", " and GK.db.alts[by] and by ~= GK.MyAltKey() then return end", " and false then return end",
      "Core/Guild.lua" },
    { "the poster's end", "o.reward, o.t, o.exp, o.state,", "o.reward, o.t, GK.WireExp(o), o.state,", "Core/Guild.lua" },
})

-- "leaver du guilden, fjernes guild orders, men vi kan lagre en sånn "backup" spilleren kan ha til han blir med i ny
-- guild. når han skal legge ut kan vi vise "dine tidligere orders"" (the owner, 2026-12-15).
local function leaveOrders()
    local GK = bootOrders()
    W.LIB.Debounce = function(_, _, fn) fn() end
    GK.FaceOf = function() return {} end
    local now = time()
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 201, "Peer Gold-Realm", "ROGUE", "Orc", 35, "", 2000, now,
        now + 3 * GK.DAY, "o", "", ""), "GUILD", KARI)
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 301, "Peer Two-Realm", "ROGUE", "Orc", 35, "", 1000, now,
        now + 3 * GK.DAY, "o", "", ""), "GUILD", EDVARD)
    GK.ReceiveForTest("Grudgekeeper", msg("T", 1, EDVARD, 301, 700), "GUILD", KARI)      -- Kari backs Edvard's
    local s = GK.Store()
    assert(s.orders[KARI .. "#201"] and s.orders[EDVARD .. "#301"], "both orders heard")
    eq(s.orders[EDVARD .. "#301"].pot[KARI], 700, "Kari's share heard")
    return GK, s
end

controlled("guild orders: one who leaves the guild takes their orders and shares down, their own word puts them back",
function()
    local GK, s = leaveOrders()
    ERR_GUILD_LEAVE_S, ERR_GUILD_REMOVE_SS = "%s has left the guild.", "%s has been kicked out of the guild by %s."
    GK.WatchLeaving()
    W.LIB.fire("CHAT_MSG_SYSTEM", "Kari has left the guild.")
    local hers, his = s.orders[KARI .. "#201"], s.orders[EDVARD .. "#301"]
    eq(hers.state, "x", "Kari's order taken down")
    eq(hers.left, true, "...as one whose poster left")
    eq(his.state, "o", "Edvard's still up")
    eq(his.pot and his.pot[KARI], nil, "Kari's share out of Edvard's pot")
    for _, o in ipairs(GK.OpenOrders()) do
        if o.by == KARI then error("Kari's order still among the open ones", 0) end
    end
    -- a guildmate who didn't see it passes hers on as open: still down
    local t = time()
    GK.ReceiveForTest("Grudgekeeper", msg("O", 1, KARI, 201, "Peer Gold-Realm", "ROGUE", "Orc", 35, "", 2000, t,
        t + 3 * GK.DAY, "o", "", ""), "GUILD", EDVARD)
    eq(hers.state, "x", "a relay doesn't put it back")
    -- Kari's own word: she's in the guild after all
    GK.ReceiveForTest("Grudgekeeper", msg("C", 1, 201, "Peer Gold-Realm", "ROGUE", "Orc", 35, "", 2000, t,
        t + 3 * GK.DAY, "o", "", ""), "GUILD", KARI)
    eq(hers.state, "o", "her own word puts it back")
    eq(hers.left, nil, "...no longer one whose poster left")
    -- kicked, said the other way
    W.LIB.fire("CHAT_MSG_SYSTEM", "Kari has been kicked out of the guild by Edvard.")
    eq(hers.state, "x", "kicked: down again")
    -- an order of ours is never taken down so (the game says so of us in its own line)
    local mine = assert(GK.PostOrder({ key = "Target One", c = "ROGUE", r = "Orc", l = 60 }, 0), "ours")
    W.LIB.fire("CHAT_MSG_SYSTEM", ME .. " has left the guild.")
    eq(mine.state, "o", "ours stays up on another's line")
end, {
    { "taken down", "                o.state, o.left, o.doneAt = \"x\", true, now\n", "", "Core/Guild.lua" },
    { "shares out", "                o.pot[who] = nil\n", "", "Core/Guild.lua" },
    { "only the poster's word", "    if o.left and o.state == \"x\" and state == \"o\" and not relayed then\n",
      "    if o.left and o.state == \"x\" and state == \"o\" then\n", "Core/Guild.lua" },
    { "the poster's word", "        o.state, o.left, o.doneAt, o.late = \"o\", nil, nil, nil\n", "", "Core/Guild.lua" },
    { "kicked", "(removed and text:match(removed))", "nil", "Core/Guild.lua" },
})

controlled("guild orders: a whole roster without a guildmate takes theirs down, a partial one or one without us doesn't",
function()
    local GK, s = leaveOrders()
    local rows
    GetNumGuildMembers = function() return #rows end
    GetGuildRosterInfo = function(i) return rows[i] end
    local hers, his = s.orders[KARI .. "#201"], s.orders[EDVARD .. "#301"]
    rows = { ME, EDVARD, nil }
    GetNumGuildMembers = function() return 3 end
    GK.CheckRoster()
    eq(hers.state, "o", "a row not read yet: nothing")
    rows = { EDVARD, "Someone Else" }
    GetNumGuildMembers = function() return #rows end
    GK.CheckRoster()
    eq(hers.state, "o", "a roster without us: it doesn't spell names as we do, nothing")
    rows = { ME, EDVARD }
    W.LIB.guildHeard[KARI .. "-Realm"] = true
    GK.CheckRoster()
    eq(hers.state, "o", "heard on the guild's channel this session: still a guildmate")
    W.LIB.guildHeard[KARI .. "-Realm"] = nil
    GK.CheckRoster()
    eq(hers.state, "x", "a whole roster without Kari: hers down")
    eq(his.state, "o", "Edvard's up")
    eq(his.pot and his.pot[KARI], nil, "and her share out of his")
end, {
    { "a whole roster", "        if not key then return end\n", "        if not key then key = \"?\" end\n",
      "Core/Guild.lua" },
    { "ours in it", "    if not (me and members[me]) then return end\n", "", "Core/Guild.lua" },
    { "not one heard", "        if not LIB.KnownGuildie(who) then GK.LeftGuild(who) end\n",
      "        GK.LeftGuild(who)\n", "Core/Guild.lua" },
})

controlled("guild orders: leaving keeps ours, to post again in the next guild with its gold and note", function()
    local GK = bootOrders()
    W.loadFile("UI/Letters.lua", GK)
    W.loadFile("UI/Post.lua", GK)
    GK.FaceOf = function() return {} end
    GK.CheckOwnGuild()                                       -- where our orders are: this guild
    local gold = assert(GK.PostOrder({ key = "Gold One", c = "ROGUE", r = "Orc", l = 60 }, 5000, "camps the bank"))
    W.advance(60)
    local none = assert(GK.PostOrder({ key = "None One", c = "ROGUE", r = "Orc", l = 60 }, 0))
    local auto = assert(GK.PostOrder({ key = "Auto One", c = "ROGUE", r = "Orc", l = 60 }, 0, "", "r"))
    local old = GK.Store()
    -- "no guild" alone, as the client says for a while after login: nothing
    W.inGuild = false
    GK.CheckOwnGuild()
    eq(gold.state, "o", "no guild named, no line: ours stay up")
    ERR_GUILD_LEAVE_RESULT = "You have left the guild."
    GK.WatchLeaving()
    W.LIB.fire("CHAT_MSG_SYSTEM", "You have left the guild.")
    eq(gold.state, "x", "we left: ours down on our side too")
    eq(none.state, "x", "...each of them")
    -- in another guild
    W.inGuild, W.guildKey = true, "Other-Realm"
    if GK.Store() == old then error("still the old guild's store", 0) end
    local earlier = GK.EarlierOrders()
    eq(#earlier, 2, "two to post again, not the one a death posted with no gold")
    eq(earlier[1].n, "None One", "the latest kept first")
    local plan = GK.PostPlan({ key = "Gold One" })
    eq(plan.case, "new", "a new order here")
    eq(plan.amount, 5000, "its gold filled in")
    eq(plan.note, "camps the bank", "and its note")
    local again = assert(GK.PostOrder({ key = "Gold One", c = "ROGUE", r = "Orc", l = 60 }, 5000, "camps the bank"))
    eq(#GK.EarlierOrders(), 1, "posted again: no longer an earlier one")
    GK.Withdraw(again)
    eq(#GK.EarlierOrders(), 1, "...nor once the new one is withdrawn")
    -- kicked while we were away: the client names another guild than our orders'
    GK.CheckOwnGuild()
    local here = assert(GK.PostOrder({ key = "Here One", c = "ROGUE", r = "Orc", l = 60 }, 100))
    W.guildKey = "Third-Realm"
    GK.CheckOwnGuild()
    eq(here.state, "x", "in a third guild: ours in the second down")
    eq(GK.EarlierFor("Here One") ~= nil, true, "...and kept")
end, {
    { "kept", "                    GK.SaveEarlier(me, o)\n", "", "Core/Guild.lua" },
    { "down on our side", "                    if o.state == \"o\" then o.state, o.left, o.doneAt = \"x\", true, time() end\n",
      "", "Core/Guild.lua" },
    { "another guild named", "    if (gone or (now and was ~= now)) and type(was) == \"string\" then\n",
      "    if gone and type(was) == \"string\" then\n", "Core/Guild.lua" },
    { "not on no guild", "    if now and now:sub(-1) == \"-\" then now = nil end\n",
      "    if now and now:sub(-1) == \"-\" then now = nil end\n    now = now or \"-\"\n", "Core/Guild.lua" },
    { "no death's without gold", "    if o.auto and (o.reward or 0) == 0 then return end\n", "", "Core/Guild.lua" },
    { "posted again", "    if GK.db and GK.db.earlier and GK.db.earlier[me] then GK.db.earlier[me][t.key] = nil end\n", "",
      "Core/Guild.lua" },
    { "gold filled in", "        p.amount = mine and mine.reward or (p.earlier and p.earlier.reward) or 0\n",
      "        p.amount = mine and mine.reward or 0\n", "UI/Post.lua" },
})

-- ---------------------------------------------------------------------------
-- Window size (Core.lua, GK.ScaleWindow; #106): "I can barely read the small text" (a player on CurseForge,
-- 2026-12-05). Every window of ours drawn bigger or smaller as a whole, kept where it is, never past the screen.
-- ---------------------------------------------------------------------------
--- A window as far as the Window size reads and sets it. Placed by its top left corner on the screen's bottom left,
--- as LibForever puts a moved window back (Windows.lua, Restore): the offsets are in the window's own units, so the
--- corner on the screen is the offset times the scale, as in the game. Shown, or hung from another window.
local function ScaledWindow(w, h, at)
    local f = { w = w, h = h, scale = 1, shown = true, hooks = {} }
    function f:GetWidth() return self.w end
    function f:GetHeight() return self.h end
    function f:GetScale() return self.scale end
    function f:SetScale(s) self.scale = s end
    function f:IsShown() return self.shown end
    function f:HookScript(name, fn) self.hooks[name] = fn end
    function f:SetSize(nw, nh)
        self.w, self.h = nw, nh
        if self.hooks.OnSizeChanged then self.hooks.OnSizeChanged(self, nw, nh) end
    end
    function f:ClearAllPoints() self.at = nil end
    function f:SetPoint(point, onto, _, x, y) self.at = { point, onto, x, y } end
    function f:GetPoint() if self.at then return self.at[1], self.at[2] end end
    function f:GetLeft() return self.at and self.at[3] end
    function f:GetTop() return self.at and self.at[4] end
    --- where its top left corner is on the screen, in the screen's own units
    function f:Corner() return self.at[3] * self.scale, self.at[4] * self.scale end
    f:SetPoint("TOPLEFT", at or UIParent, "BOTTOMLEFT", 100, 700)
    return f
end

--- The screen, w x h in UIParent's units, for fn; put back after, whatever fn does.
local function onScreen(w, h, fn)
    local was = _G.UIParent
    _G.UIParent = { GetWidth = function() return w end, GetHeight = function() return h end }
    local ok, err = pcall(fn)
    _G.UIParent = was
    if not ok then error(err, 0) end
end

local function near(a, b, msg)
    if math.abs(a - b) > 0.001 then error(("%s: expected %.3f, got %.3f"):format(msg, b, a), 2) end
end

controlled("window size: kept, every window drawn at it where it stood, its saved place measured again, never "
    .. "past the screen", function()
    onScreen(1365, 768, function()                   -- a 16:9 screen at UI scale 1
        local GK = boot()
        GK.db.window = { x = 100, y = 700 }          -- the ledger moved there last session, at 100%
        local ledger = ScaledWindow(792, 544)
        GK.ScaleWindow(ledger, "window")
        local sheet = ScaledWindow(400, 300)         -- one of the sheets, shut
        sheet.shown = false
        sheet:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
        GK.ScaleWindow(sheet)
        local hung = ScaledWindow(300, 200, ledger)  -- a sheet lying on the ledger, hung from it
        GK.ScaleWindow(hung)
        local letter = ScaledWindow(400, 300)
        GK.ScaleWindow(letter, "letter")
        eq(GK.WindowScale(), 1, "100% as installed")
        eq(ledger.scale, 1, "...and the windows at it")

        GK.SetWindowScale(120)
        eq(GK.db.windowScale, 120, "kept for the account")
        near(ledger.scale, 1.2, "the ledger")
        near(sheet.scale, 1.2, "a sheet, shut")
        near(hung.scale, 1.2, "a sheet on the ledger")
        local l, t = ledger:Corner()
        near(l, 100, "the ledger's left edge where it was")
        near(t, 700, "...and its top")
        near(GK.db.window.x * 1.2, 100, "its saved place, opened again at 120%, is where it stands")
        near(GK.db.window.y * 1.2, 700, "...its top too")
        eq(sheet.at[1], "CENTER", "a shut sheet keeps its own place")
        eq(hung.at[2], ledger, "a sheet on the ledger stays hung from it")

        GK.SetWindowScale(150)
        near(sheet.scale, 1.5, "a sheet that fits: 150%")
        near(ledger.scale, 768 / (544 + 40), "the ledger: as big as the screen holds it, its tabs too")
        assert(ledger.h * ledger.scale + 40 <= 768 + 0.001, "the ledger fits on the screen")
        l, t = ledger:Corner()
        near(l, 100, "the corner kept again")
        near(t, 700, "...its top too")
        letter:SetSize(400, 600)                     -- a letter grown to its words
        near(letter.scale, 768 / (600 + 40), "a window grown past the screen is drawn smaller again")

        GK.SetWindowScale(80)
        near(ledger.scale, 0.8, "smaller, whatever the screen")
        GK.SetWindowScale(100)
        eq(GK.db.windowScale, nil, "100% is the default, nothing kept")
        GK.SetWindowScale(1000)
        eq(GK.db.windowScale, nil, "a size the setting does not offer is not kept")
        GK.db.windowScale = 1000                     -- a saved file is data
        eq(GK.WindowScale(), 1, "...nor drawn")
    end)
    onScreen(1000, 500, function()                   -- a screen too small for the ledger at 100%
        local GK = boot()
        local ledger = ScaledWindow(792, 544)
        GK.ScaleWindow(ledger, "window")
        GK.SetWindowScale(120)
        eq(ledger.scale, 1, "bigger is taken back to 100% at most, never below it")
    end)
end, {
    { "the corner kept", '            f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l * k, t * k)', "", "Core/Core.lua" },
    { "the saved place", "            pos.x, pos.y = pos.x * k, pos.y * k", "", "Core/Core.lua" },
    { "the screen", "        return math.max(1, math.min(want, fit))", "        return want", "Core/Core.lua" },
    { "never below 100%", "        return math.max(1, math.min(want, fit))", "        return math.min(want, fit)",
      "Core/Core.lua" },
    { "a window that grows", '        f:HookScript("OnSizeChanged", Rescale)', "", "Core/Core.lua" },
    { "hung from another", "(onto == nil or onto == UIParent)", "true", "Core/Core.lua" },
    { "only what is offered", "            if p == pct then offered = true end", "            offered = true",
      "Core/Core.lua" },
})

test("settings: Window size under Theme, 80% to 150%, and a pick redraws the windows", function()
    onScreen(1365, 768, function()
        local GK, chapters, Find = bootSettings()
        local cell, ch = Find("windowScale")
        eq(ch.name, "Appearance")
        local labels = {}
        for _, r in ipairs(ch.rows) do labels[#labels + 1] = r.label or "-" end
        eq(labels[1] .. ", " .. labels[2], "Theme, Window size", "under Theme")
        local words = {}
        for _, o in ipairs(cell.choices()) do words[#words + 1] = o[2] end
        eq(table.concat(words, " "), "80% 90% 100% 110% 120% 130% 140% 150%")
        eq(cell.text(), "100%", "as installed")
        local ledger = ScaledWindow(792, 544)
        GK.ScaleWindow(ledger, "window")
        cell.set(130)
        eq(GK.db.windowScale, 130)
        near(ledger.scale, 1.3, "the ledger redrawn at it")
        eq(cell.text(), "130%")
        GK.db.windowScale = 1000
        eq(cell.text(), "100%", "a size not offered reads as what is drawn")
    end)
end)

-- ---------------------------------------------------------------------------
-- The War Map's record (Core/WarRecord.lua): where each new fight was
-- ---------------------------------------------------------------------------
--- A client standing at map m, x, y (0..1); m nil is indoors, where the game gives no position.
local function standAt(LIB, m, x, y)
    LIB.MyPosition = function()
        if not m then return nil end
        return m, x, y
    end
end

controlled("war map: a kill and an assist keep the spot you stood on; indoors a fight keeps none", function()
    local GK, LIB = boot()
    standAt(LIB, 1434, 0.4123, 0.6)
    GK.AddLog({ k = "K", t = time(), n = GANK, c = "ROGUE", l = 60, z = "Stranglethorn Vale" })
    local f = GK.WarStore().f
    eq(#f, 1, "one fight kept")
    eq(f[1].m, 1434, "its map")
    eq(f[1].x, 412, "x in thousandths")
    eq(f[1].y, 600, "y in thousandths")
    eq(f[1].z, "Stranglethorn Vale", "its zone")
    standAt(LIB, nil)
    GK.AddLog({ k = "A", t = time(), n = GANK, c = "ROGUE", l = 60, z = "Stranglethorn Vale" })
    eq(#f, 2, "the assist kept too")
    eq(f[2].m, nil, "indoors: no spot")
    eq(f[2].k, "A", "an assist")
end, {
    { "the log's hook", "    if GK.WarAdd then GK.WarAdd(e) end", "", "Core/Core.lua" },
    { "rounded to thousandths", "    return m, math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5)",
      "    return m, x, y", "Core/WarRecord.lua" },
})

controlled("war map: a death keeps where you died, not where you stand when the recap comes", function()
    local GK, LIB = boot()
    standAt(LIB, 1434, 0.5, 0.5)
    LIB.fire("PLAYER_DEAD")
    standAt(LIB, 1434, 0.9, 0.9)          -- released: the ghost at the graveyard
    GK.AddLog({ k = "D", t = time(), n = GANK, c = "ROGUE", l = 60, z = "Stranglethorn Vale" })
    local row = GK.WarStore().f[1]
    eq(row.x, 500, "where you died")
    -- long after, a death reads no old spot: it keeps none
    LIB.fire("PLAYER_DEAD")
    W.advance(60)
    GK.AddLog({ k = "D", t = time(), n = GANK, c = "ROGUE", l = 60, z = "Stranglethorn Vale" })
    eq(GK.WarStore().f[2].m, nil, "a minute later: no spot")
end, {
    { "the spot at PLAYER_DEAD", '    if e.k == "D" and deathSpot and GetTime() - deathSpot.at <= DEATH_SPOT_FOR then',
      '    if e.k == "D" and false then', "Core/WarRecord.lua" },
    { "only for a while", '    if e.k == "D" and deathSpot and GetTime() - deathSpot.at <= DEATH_SPOT_FOR then',
      '    if e.k == "D" and deathSpot then', "Core/WarRecord.lua" },
})

controlled("war map: the record starts when it is first read, so older log rows stay older", function()
    local GK, LIB = boot()
    standAt(LIB, 1434, 0.5, 0.5)
    W.advance(100)
    local since = GK.WarStore().since
    eq(since, time(), "started now")
    W.advance(100)
    GK.AddLog({ k = "K", t = time(), n = GANK, c = "ROGUE", l = 60, z = "Stranglethorn Vale" })
    eq(GK.WarStore().since, since, "a fight doesn't move it")
end, {
    { "kept once set", '    if type(w.since) ~= "number" then w.since = time() end', "    w.since = time()",
      "Core/WarRecord.lua" },
})

controlled("war map: zones - won when kills and assists lead, what it takes, the log fills it", function()
    local GK, LIB = boot()
    eq(GK.WarOwner(2, 1, 3), "even")
    eq(GK.WarOwner(2, 2, 3), "mine")
    eq(GK.WarOwner(0, 1, 2), "theirs")
    local rows = { { k = "K", z = "Duskwood", t = 1 }, { k = "D", z = "Duskwood", t = 3 }, { k = "A", z = "Duskwood", t = 2 },
        { k = "D", z = "Westfall", t = 4 }, { k = "K", z = "Nowhere", t = 5 } }
    local function zoneOf(f) return f.z ~= "Nowhere" and f.z or nil end
    local zones = GK.WarZones(rows, zoneOf)
    eq(zones.Duskwood.n, 3, "three fights in Duskwood")
    eq(zones.Duskwood.own, "mine", "a kill and an assist against a death: won")
    eq(zones.Duskwood.list[1].t, 3, "the newest first")
    eq(zones.Westfall.own, "theirs", "only a death: lost")
    eq(zones.Nowhere, nil, "a fight off the map counts nowhere")
    eq(GK.WarNeed(zones.Duskwood), 0, "won: nothing to do")
    eq(GK.WarNeed(zones.Westfall), 2, "one death: two kills or assists to win it")
    eq(GK.WarNeed(nil), 1, "a zone never fought in: the first wins it")
    zones = GK.WarZones(rows, zoneOf, function(f) return f.k ~= "A" end)
    eq(zones.Duskwood.own, "even", "the assist left out: a tie")
    -- the record starts at the first fight it is given: the log's rows of the same fights don't count twice
    standAt(LIB, 1434, 0.5, 0.5)
    GK.AddLog({ k = "K", t = time(), n = GANK, c = "ROGUE", l = 60, z = "Stranglethorn Vale" })
    W.advance(100)
    local since = GK.WarStore().since
    W.advance(100)
    GK.AddLog({ k = "D", t = time(), n = GANK, c = "ROGUE", l = 60, z = "Duskwood" })
    local fights = GK.WarFights()
    local n, old = 0, 0
    for _, f in ipairs(fights) do
        n = n + 1
        if GK.WarOld(f) then old = old + 1 end
    end
    assert(since > 0)
    eq(n, 2, "both from the record, each once: the log's copies are not counted again")
    eq(old, 0, "the record started at the first fight: nothing older")
end, {
    { "a tie is even", "    if k + a > d then return \"mine\" end", "    if k + a >= d then return \"mine\" end",
      "Core/WarRecord.lua" },
    { "newest first", "return (p.t or 0) > (q.t or 0)", "return (p.t or 0) < (q.t or 0)", "Core/WarRecord.lua" },
    { "what it takes", "return math.max(0, t.d - (t.k + t.a) + 1)", "return math.max(0, t.d - (t.k + t.a))",
      "Core/WarRecord.lua" },
})

controlled("war map: a log row from before the record counts, once", function()
    local GK = boot({ char = { log = {
        { k = "K", t = 100, n = "Grimbold Ashfist-Realm", c = "WARRIOR", l = 60, z = "Duskwood" },
        { k = "D", t = 200, n = "Grimbold Ashfist-Realm", c = "WARRIOR", l = 60, z = "Duskwood" },
        { k = "S", t = 300, z = "Duskwood" } } } })
    local fights = GK.WarFights()
    eq(#fights, 2, "the kill and the death; not a row of another kind")
    eq(GK.WarOld(fights[1]), true, "from before the War Map")
end, {
    { "older rows read", "and e.t < w.since then", "and e.t < 0 then", "Core/WarRecord.lua" },
    { "only fights", '(e.k == "K" or e.k == "A" or e.k == "D")', "true", "Core/WarRecord.lua" },
})

-- ---------------------------------------------------------------------------
-- Guilds on the Death Note (Core/Sightings.lua: GK.TrackGuild and the sightings that read them)
-- ---------------------------------------------------------------------------
-- Sightings.lua loaded into a booted mock (through W, so a control can cut a rule out of it), with stand-ins for
-- what the game and the files not loaded here give it: S.units[unit] = who a unit is, S.guilds[who] = their guild,
-- S.warns = what GK.Warn was asked to say, S.reads = how often an enemy's guild was asked of the game.
local OUR_GUILD = "Our Guild"
local function sightBoot(opts)
    local GK = boot(opts)
    W.loadFile("Core/Sightings.lua", GK)
    GK.char.tracked = GK.char.tracked or {}
    GK.db.plateMarks = true
    local S = { warns = {}, orders = {}, guilds = {}, units = {}, reads = 0 }
    GK.Warn = function(text) S.warns[#S.warns + 1] = text return true end
    GK.OrderOn = function(key) return S.orders[key] end
    GK.OrdersVersion = function() return 0 end
    GK.InWorld = function() return true end
    GK.UnitIdentity = function(unit) return S.units[unit] end
    GK.PublicSighted = nil
    _G.GetGuildInfo = function(unit)
        if unit == "player" then return OUR_GUILD end
        S.reads = S.reads + 1
        return S.guilds[S.units[unit]]
    end
    _G.UnitName = function(unit) return S.units[unit] end
    _G.UnitClass = function() return "Warrior", "WARRIOR" end
    _G.UnitRace = function() return "Human", "Human" end
    _G.UnitSex = function() return 2 end
    _G.GetZoneText = function() return "Duskwood" end
    return GK, S
end

--- A guild's member in sight on a unit: seen by GK.See as the game would hand them over.
local function sight(GK, S, unit, who, guild)
    S.units[unit], S.guilds[who] = who, guild
    GK.See(unit)
end

test("death note guilds: add and remove in any case; your own guild, a bad name and a 51st are refused", function()
    local GK = sightBoot()
    eq(GK.TrackGuild("crimson fang"), true)
    eq(GK.IsGuildTracked("Crimson Fang"), true, "any case")
    eq(GK.IsGuildTracked("CRIMSON FANG"), true)
    eq(GK.IsGuildTracked("Blue Fang"), false)
    eq(#GK.TrackedGuilds(), 1)
    eq(GK.TrackedGuilds()[1].name, "crimson fang", "as typed, until the game's spelling is seen")
    eq(GK.TrackGuild("Crimson Fang"), true, "the same guild again: nothing new")
    eq(#GK.TrackedGuilds(), 1)
    local ok, why = GK.TrackGuild("our GUILD")
    eq(ok, false)
    eq(why, "own")
    ok, why = GK.TrackGuild("")
    eq(why, "invalid")
    ok, why = GK.TrackGuild(nil)
    eq(why, "invalid")
    for i = 2, GK.MAX_TRACKED_GUILDS do eq(GK.TrackGuild("Guild " .. i), true) end
    eq(GK.MAX_TRACKED_GUILDS, 50)
    eq(#GK.TrackedGuilds(), 50)
    ok, why = GK.TrackGuild("One Too Many")
    eq(ok, false)
    eq(why, "full")
    eq(GK.TrackGuildSaying("One Too Many"), false)
    assert(W.printed[#W.printed]:find("full at 50 guilds", 1, true), W.printed[#W.printed])
    eq(GK.TrackGuildSaying("our guild"), false)
    assert(W.printed[#W.printed]:find("your own guild", 1, true), W.printed[#W.printed])
    eq(GK.UntrackGuild("CRIMSON FANG"), true)
    eq(GK.IsGuildTracked("crimson fang"), false)
    eq(GK.UntrackGuild("crimson fang"), false, "already off")
    eq(GK.TrackGuild("One Too Many"), true, "room again")
    eq(GK.char.trackedGuilds["one too many"].name, "One Too Many", "kept under the lower-case name")
end)

controlled("death note guilds: members in sight warn once for the guild, naming them, and again only after a minute", function()
    local GK, S = sightBoot()
    GK.TrackGuild("crimson fang")
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    sight(GK, S, "target", EDVARD, "Crimson Fang")
    eq(#S.warns, 0, "it waits a moment for the rest of a group")
    W.advance(2)
    eq(#S.warns, 1, "one warning for both")
    eq(S.warns[1], "Death Note: <Crimson Fang> near: Edvard and Kari")
    W.advance(10)
    GK.See("mouseover")
    W.advance(3)
    eq(#S.warns, 1, "the same guild within the minute: nothing")
    W.advance(60)
    GK.See("mouseover")
    W.advance(2)
    eq(#S.warns, 2, "a minute on, again")
    eq(S.warns[2], "Death Note: <Crimson Fang> near: Kari")
    eq(GK.TrackedGuilds()[1].name, "Crimson Fang", "the game's spelling takes the typed one's place")
end, {
    { "the minute", "if g.due or (g.at and now - g.at < GUILD_GAP) then return end", "if g.due then return end", "Core/Sightings.lua" },
    { "the warning", 'elseif #names > 0 and GK.IsGuildTracked(guild) then', 'elseif false then', "Core/Sightings.lua" },
    { "the spelling", "    if not (g and g.name ~= name) then return end\n", "    if true then return end\n", "Core/Sightings.lua" },
})

controlled("death note guilds: a member of one has the eye, a player of another guild has not", function()
    local GK, S = sightBoot()
    GK.TrackGuild("crimson fang")
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    eq(GK.EyeOn("mouseover"), true)
    sight(GK, S, "party1", GAERD, "Blue Fang")
    eq(GK.EyeOn("party1"), false, "another guild")
    sight(GK, S, "party2", GANK, nil)
    eq(GK.EyeOn("party2"), false, "no guild at all")
    GK.UntrackGuild("crimson fang")
    eq(GK.EyeOn("mouseover"), false, "off the list: no eye")
end, {
    { "the eye", "(TrackedOf(key, seen[key]) ~= nil or InTrackedGuild(key))", "(TrackedOf(key, seen[key]) ~= nil)", "Core/Sightings.lua" },
    { "the list gate", "if not ((list and next(list)) or GK.AnyGuildTracked()) then return false end", "if not (list and next(list)) then return false end", "Core/Sightings.lua" },
})

controlled("death note guilds: an enemy's guild is read only while a guild is tracked or on watch", function()
    local GK, S = sightBoot()
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    eq(S.reads, 0, "nothing tracked, nothing on watch: the game is not asked")
    eq(GK.Seen(KARI).g, nil)
    GK.TrackGuild("crimson fang")
    eq(GK.AnyGuildWatched(), false, "no officer's watch")
    GK.See("mouseover")
    eq(S.reads, 1, "asked once a guild is tracked")
    eq(GK.Seen(KARI).g, "Crimson Fang")
    GK.UntrackGuild("crimson fang")
    GK.See("mouseover")
    eq(S.reads, 1, "and no more when it is off again")
end, {
    { "the gate", "if officer or GK.AnyGuildTracked() then", "if officer then", "Core/Sightings.lua" },
})

test("death note guilds: a guild that is also the officer's watch warns once, in the officer's words, naming everyone", function()
    local GK, S = sightBoot()
    GK.Store().watch = { name = "Crimson Fang", by = KARI, ts = B }
    GK.TrackGuild("Crimson Fang")
    GK.Track({ key = GANK })
    W.advance(11)                        -- a name just written in is quiet for ten seconds
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    sight(GK, S, "target", GANK, "Crimson Fang")
    W.advance(2)
    local near = {}
    for _, text in ipairs(S.warns) do
        if text:find("near:", 1, true) then near[#near + 1] = text end
    end
    eq(#near, 1, "one guild warning, not two")
    eq(near[1], "<Crimson Fang> near: Gank Master and Kari", "the watch's line, with everyone in it")
end)

controlled("death note guilds: a player on the Death Note warns for themselves and is left out of the guild's line", function()
    local GK, S = sightBoot()
    GK.TrackGuild("Crimson Fang")
    GK.Track({ key = GANK })
    W.advance(11)
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    sight(GK, S, "target", GANK, "Crimson Fang")
    W.advance(2)
    eq(#S.warns, 2)
    local said = table.concat(S.warns, "|")
    assert(said:find("Death Note: Gank Master is near!", 1, true), said)
    assert(said:find("Death Note: <Crimson Fang> near: Kari", 1, true), said)
    assert(not said:find("Kari and Gank", 1, true) and not said:find("Gank Master and", 1, true), said)
end, {
    { "left out", "and not TrackedOf(key, s) then trackedGuild = guild end", "then trackedGuild = guild end", "Core/Sightings.lua" },
})

-- Review of #116: the cases below fail on bce23dd, each as its controls put the old rule back.

--- Nameplates for the marks (Mark in Sightings.lua): S.eye[unit] is true while the eye is over that unit's plate.
--- Returns a function that puts the game's own globals back.
local function withPlates(S)
    local cf, np = _G.CreateFrame, _G.C_NamePlate
    S.eye, S.platesOf = {}, {}
    _G.C_NamePlate = { GetNamePlateForUnit = function(unit)
        S.platesOf[unit] = S.platesOf[unit] or { unit = unit, GetFrameLevel = function() return 1 end }
        return S.platesOf[unit]
    end }
    _G.CreateFrame = function(_, _, plate)
        local f = { plate = plate }
        function f.SetSize() end
        function f.EnableMouse() end
        function f.SetPoint() end
        function f.SetFrameLevel() end
        function f.CreateTexture()
            return { SetAllPoints = function() end, SetTexture = function(_, path) f.path = path end }
        end
        function f.Show() S.eye[plate.unit] = (f.path or ""):find("eye", 1, true) ~= nil end
        function f.Hide() S.eye[plate.unit] = false end
        return f
    end
    return function() _G.CreateFrame, _G.C_NamePlate = cf, np end
end

controlled("death note guilds: One Death Note unticked takes the shared list's eyes off the plates at once", function()
    local GK, S = sightBoot()
    local restore = withPlates(S)
    local ok, err = pcall(function()
        GK.StartSightings()
        GK.db.deathNoteShared = true
        GK.TrackGuild("Crimson Fang")                       -- on the shared list only
        GK.Track({ key = GANK })
        S.units.nameplate1, S.guilds[KARI] = KARI, "Crimson Fang"
        S.units.nameplate2 = GANK
        W.LIB.fire("NAME_PLATE_UNIT_ADDED", "nameplate1")
        W.LIB.fire("NAME_PLATE_UNIT_ADDED", "nameplate2")
        eq(S.eye.nameplate1, true, "a member of a guild on the shared list")
        eq(S.eye.nameplate2, true, "a player on the shared list")
        GK.Changed()                                        -- the marks looked over once, as after any change
        W.advance(1)
        eq(S.eye.nameplate1, true)
        GK.db.deathNoteShared = false                       -- as the box does: GK.Changed, and the marks hear of it
        GK.Changed()
        W.advance(1)
        eq(S.eye.nameplate1, false, "this character's own list has no guild: no eye")
        eq(S.eye.nameplate2, false, "nor this player")
    end)
    restore()
    assert(ok, err)
end, {
    { "the list in use", "    GK.TrackedList()\n    if version == marksVersion", "    if version == marksVersion",
      "Core/Sightings.lua" },
})

controlled("death note guilds: two guilds in sight in the same moment are one warning, not one over the other", function()
    local GK, S = sightBoot()
    GK.TrackGuild("Crimson Fang")
    GK.TrackGuild("Blue Fang")
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    W.advance(1)
    sight(GK, S, "target", EDVARD, "Blue Fang")         -- within the first one's gather
    W.advance(1)
    eq(#S.warns, 1, "one line for both")
    local said = S.warns[1]
    assert(said:find("Death Note: <Crimson Fang> near: Kari", 1, true), said)
    assert(said:find("Death Note: <Blue Fang> near: Edvard", 1, true), said)
    W.advance(5)
    eq(#S.warns, 1, "and nothing after it")
    W.advance(60)
    sight(GK, S, "target", EDVARD, "Blue Fang")
    W.advance(2)
    eq(S.warns[2], "Death Note: <Blue Fang> near: Edvard", "a guild alone, a minute on: its line alone")
end, {
    { "one line", 'if #lines > 0 then GK.Warn(table.concat(lines, "; "), true, nil, nil, table.concat(sound)) end',
      "for _, line in ipairs(lines) do GK.Warn(line, true) end", "Core/Sightings.lua" },
})

controlled("death note guilds: an order whose warning is off leaves its target in the guild's line", function()
    local GK, S = sightBoot()
    GK.SendSighting = function() end                    -- Guild.lua's, not loaded here
    GK.TrackGuild("Crimson Fang")
    S.orders[KARI] = { n = KARI, key = "o1", state = "o" }
    GK.db.alertNear = "off"                             -- Kill order target near: Off
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    W.advance(2)
    eq(table.concat(S.warns, "|"), "Death Note: <Crimson Fang> near: Kari", "the order says nothing: the guild does")
    -- with the order's warning on, the order speaks for them and the guild's line is the rest's
    GK, S = sightBoot()
    GK.SendSighting = function() end
    GK.TrackGuild("Crimson Fang")
    S.orders[KARI] = { n = KARI, key = "o1", state = "o" }
    GK.db.alertNear = "screen"
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    sight(GK, S, "target", EDVARD, "Crimson Fang")
    W.advance(2)
    eq(table.concat(S.warns, "|"), "Kari is near!|Death Note: <Crimson Fang> near: Edvard")
end, {
    { "any order", "if trackedGuild and not spoken then", "if trackedGuild and not order then", "Core/Sightings.lua" },
    { "a loud order", "if trackedGuild and not spoken then", "if trackedGuild then", "Core/Sightings.lua" },
})

controlled("death note guilds: one we just posted an order on is not in the guild's line for ten seconds", function()
    local GK, S = sightBoot()
    GK.SendSighting = function() end                    -- Guild.lua's, not loaded here
    GK.TrackGuild("Crimson Fang")
    GK.db.alertNear = "off"                             -- the order says nothing, so the guild's line would
    S.orders[KARI] = { n = KARI, key = "o1", state = "o" }
    GK.JustAdded(KARI)                                  -- as GK.PostOrder does, Kill on sight's at every kill too
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    W.advance(9)
    eq(table.concat(S.warns, "|"), "", "nothing while the order is new")
    W.advance(4)
    eq(table.concat(S.warns, "|"), "Death Note: <Crimson Fang> near: Kari", "then named: the quiet cost no minute")
    -- posted while the line was waiting for the rest of a group: the others are named, not them
    GK, S = sightBoot()
    GK.TrackGuild("Crimson Fang")
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    sight(GK, S, "target", EDVARD, "Crimson Fang")
    W.advance(1)
    GK.JustAdded(KARI)
    W.advance(1)
    eq(table.concat(S.warns, "|"), "Death Note: <Crimson Fang> near: Edvard")
    -- the officer's line names everyone, as it always did
    GK, S = sightBoot()
    GK.TrackGuild("Crimson Fang")
    GK.AnyGuildWatched = function() return true end
    GK.IsGuildWatched = function(g) return g == "Crimson Fang" end
    GK.NoteEnemyGuild = function() end
    GK.SpellWatchedGuild = function() end
    GK.JustAdded(KARI)
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    W.advance(2)
    eq(table.concat(S.warns, "|"), "<Crimson Fang> near: Kari")
end, {
    { "the quiet", " and (watched or not Quiet(k)) then names", " then names", "Core/Sightings.lua" },
    { "the officer's", "(watched or not Quiet(k))", "not Quiet(k)", "Core/Sightings.lua" },
    { "the minute", "        if #names > 0 then g.at = now end ", "        g.at = now ", "Core/Sightings.lua" },
})

controlled("death note guilds: one the game stops naming a guild for loses its eye and its card after fifteen minutes", function()
    local GK, S = sightBoot()
    GK.TrackGuild("Crimson Fang")
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    eq(GK.EyeOn("mouseover"), true)
    eq(#GK.GuildSeen("Crimson Fang"), 1)
    S.guilds[KARI] = nil                                -- left the guild: the game names none
    for _ = 1, 2 do
        W.advance(5 * 60)
        GK.See("mouseover")
    end
    eq(GK.EyeOn("mouseover"), true, "ten minutes on: no answer is not no guild")
    for _ = 1, 2 do
        W.advance(5 * 60)
        GK.See("mouseover")                             -- in sight all along: their sighting is fresh
    end
    eq(GK.EyeOn("mouseover"), false, "twenty minutes on, never named: no eye")
    eq(#GK.GuildSeen("Crimson Fang"), 0, "and not seen lately on the guild's card")
    eq(GK.Seen(KARI).g, "Crimson Fang", "the last guild we knew is kept")
    S.guilds[KARI] = "Crimson Fang"
    GK.See("mouseover")
    eq(GK.EyeOn("mouseover"), true, "named again: the eye again")
end, {
    { "the time", "if s and s.g and s.gt and GetTime() - s.gt <= SEEN_FOR then return s.g end",
      "if s and s.g then return s.g end", "Core/Sightings.lua" },
})

controlled("death note guilds: One Death Note's merge takes no entry the list itself would not count", function()
    local GK = sightBoot()
    GK.char.trackedGuilds = { [5] = { name = "Number Key" }, ["red fang"] = { name = "Red Fang" } }
    eq(GK.IsGuildTracked("Number Key"), false, "not a guild on this character's own list")
    GK.db.deathNoteShared, GK.db.deathNoteTick = true, 1
    GK.JoinDeathNote()
    eq(GK.IsGuildTracked("Red Fang"), true, "joined")
    eq(GK.IsGuildTracked("Number Key"), false, "and the number key did not come in with it")
    eq(GK.db.deathNoteGuilds.Alliance["number key"], nil)
end, {
    { "the key", 'return type(key) == "string" and type(e) == "table"', 'return type(e) == "table"', "Core/Sightings.lua" },
})

test("death note guilds: with One Death Note on, the shared list is the one used, and each side keeps its own", function()
    local GK = sightBoot()
    GK.TrackGuild("Blue Fang")                              -- this character's own
    GK.db.deathNoteShared = true
    eq(GK.IsGuildTracked("Blue Fang"), false, "the shared list is another list")
    eq(GK.TrackGuild("Crimson Fang"), true)
    eq(GK.db.deathNoteGuilds.Alliance["crimson fang"].name, "Crimson Fang", "kept under this side")
    eq(GK.char.trackedGuilds["crimson fang"], nil, "not in this character's own")
    eq(GK.IsGuildTracked("crimson fang"), true)
    GK.db.deathNoteShared = false
    eq(GK.IsGuildTracked("crimson fang"), false, "off again: each character's own")
    eq(GK.IsGuildTracked("blue fang"), true)
    -- the own list joins the shared one when the box is ticked (GK.JoinDeathNote)
    GK.db.deathNoteShared, GK.db.deathNoteTick = true, 1
    GK.JoinDeathNote()
    eq(GK.IsGuildTracked("blue fang"), true, "joined")
    eq(GK.IsGuildTracked("crimson fang"), true, "and the shared one's kept")
    eq(#GK.TrackedGuilds(), 2)
    eq(GK.char.trackedGuilds["blue fang"] ~= nil, true, "the own list is as it was")
    -- the other side has none of it
    local H = sightBoot({ faction = "Horde", db = GK.db })
    eq(H.IsGuildTracked("crimson fang"), false)
end)

test("death note guilds: a damaged saved list is data - wrong types are no guilds and raise nothing", function()
    local GK = sightBoot()
    GK.char.trackedGuilds = "oops"
    eq(#GK.TrackedGuilds(), 0)
    eq(GK.IsGuildTracked("Blue Fang"), false)
    eq(GK.AnyGuildTracked(), false)
    eq(GK.TrackGuild("Blue Fang"), true, "a list that is not a table is replaced when one is written")
    eq(GK.IsGuildTracked("Blue Fang"), true)
    GK.char.trackedGuilds = { [5] = { name = "Number Key" }, str = 7, bad = { name = 12 }, worse = { name = {} },
        [""] = false, red = { name = "|cffff0000Red Fang|r", t = "soon" }, ["blue fang"] = { name = "Blue Fang" } }
    GK.TrackedChanged()
    local names = {}
    for _, g in ipairs(GK.TrackedGuilds()) do names[#names + 1] = g.name end
    eq(table.concat(names, ","), "/cffff0000Red Fang/r,Blue Fang", "only the two with a text for a name, the escape neutralised")
    eq(GK.IsGuildTracked("Number Key"), false)
    eq(GK.UntrackGuild("Blue Fang"), true)
    -- the shared side too
    GK.db.deathNoteShared, GK.db.deathNoteGuilds = true, "oops"
    eq(#GK.TrackedGuilds(), 0)
    GK.db.deathNoteGuilds = { Alliance = 5 }
    GK.TrackedChanged()
    eq(GK.IsGuildTracked("x"), false)
    eq(GK.TrackGuild("Blue Fang"), true)
    eq(GK.db.deathNoteGuilds.Alliance["blue fang"].name, "Blue Fang")
end)

test("death note guilds: the picker offers the guilds seen lately, not the ones already on the Death Note", function()
    local GK, S = sightBoot()
    W.loadFile("UI/Pick.lua", GK)
    GK.Ago = function() return "just now" end                     -- Letters.lua's, not loaded here
    GK.TrackGuild("Blue Fang")
    sight(GK, S, "mouseover", KARI, "Crimson Fang")
    sight(GK, S, "target", GAERD, "Blue Fang")
    local guilds = {}
    for _, r in ipairs(GK.PickRows("trackguild", "")) do
        if r.t then guilds[#guilds + 1] = r.t.guild end
    end
    eq(table.concat(guilds, ","), "Crimson Fang", "Blue Fang is on it already")
    guilds = {}
    for _, r in ipairs(GK.PickRows("trackguild", "red moon")) do
        if r.t then guilds[#guilds + 1] = r.t.guild end
    end
    eq(table.concat(guilds, ","), "red moon", "a name typed in")
    guilds = {}
    for _, r in ipairs(GK.PickRows("trackguild", "blue fang")) do
        if r.t then guilds[#guilds + 1] = r.t.guild end
    end
    eq(#guilds, 0, "typing one already on it offers nothing")
end)

test("death note page: a guild is a row of its own under the players, with a card whose Remove asks twice", function()
    local GK = bootLedger()
    W.loadFile("Core/Sightings.lua", GK)
    GK.char.tracked = GK.char.tracked or {}
    _G.GetGuildInfo = function() return OUR_GUILD end
    local def = page(GK, "Death Note")
    eq(def.add.kind, "track")
    eq(def.add2.kind, "trackguild", "a button of its own beside Add someone")
    eq(def.add2.text, "Add guild")
    local items, empty = def.items()
    eq(#items, 0)
    assert(empty:find("guild", 1, true), "the empty page speaks of guilds: " .. empty)
    GK.TrackGuild("crimson fang")
    items = def.items()
    eq(#items, 1)
    eq(items[1].name, "<crimson fang>")
    eq(items[1].key, "gd:crimson fang")
    assert(items[1].sub:find("added", 1, true), items[1].sub)
    GK.Track({ key = GANK })
    items = def.items()
    eq(#items, 3, "the player, a heading, the guild")
    eq(items[1].key, "t:" .. GANK)
    eq(items[2].header, true)
    eq(items[3].key, "gd:crimson fang")
    local card = items[3].select.make()
    eq(card.title, "<crimson fang>")
    eq(card.buttons[1][1], "Remove from list")
    card.buttons[1][2]()
    eq(GK.IsGuildTracked("crimson fang"), true, "the first click only readies it")
    card = items[3].select.make()
    eq(card.buttons[1][1], "Really remove?")
    card.buttons[1][2]()
    eq(GK.IsGuildTracked("crimson fang"), false, "the second takes it off")
    eq(#def.items(), 1)
end)

test("the right-click menu: Add their guild to Death Note, and Remove it; not your own guild, not with the line off", function()
    local GK = bootLedger()
    W.loadFile("Core/Sightings.lua", GK)
    GK.char.tracked = GK.char.tracked or {}
    local menus = {}
    _G.Menu = { ModifyMenu = function(tag, fn) menus[tag] = fn end }
    GK.StartProfiles()
    local theirs = "Crimson Fang"
    _G.GetGuildInfo = function(unit) return unit == "player" and OUR_GUILD or theirs end
    GK.ReadUnit = function() return { key = GANK } end
    GK.InWorld = function() return true end
    GK.PostLabel = function() return "Post a kill order" end
    local function menu()
        local root = fakeNode("root")
        menus["MENU_UNIT_ENEMY_PLAYER"](nil, root, { unit = "mouseover" })
        return root
    end
    assert(kid(menu(), "Add their guild to Death Note"), labels(menu()))
    kid(menu(), "Add their guild to Death Note").fn()
    eq(GK.IsGuildTracked("Crimson Fang"), true)
    assert(kid(menu(), "Remove their guild from Death Note"), labels(menu()))
    eq(kid(menu(), "Add their guild to Death Note"), nil)
    kid(menu(), "Remove their guild from Death Note").fn()
    eq(GK.IsGuildTracked("Crimson Fang"), false)
    GK.db.menuDeathNoteGuild = false
    eq(kid(menu(), "Add their guild to Death Note"), nil, "its own box in Settings turns it off")
    GK.db.menuDeathNoteGuild = true
    theirs = OUR_GUILD
    eq(kid(menu(), "Add their guild to Death Note"), nil, "a guildie's guild is no enemy's")
    theirs = nil
    eq(kid(menu(), "Add their guild to Death Note"), nil, "no guild, no line")
end)

say(("\n%d passed, %d failed"):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
