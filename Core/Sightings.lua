-- Grudgekeeper - the enemy players we can see.
-- That is all an addon has on Forever: Spy read the combat log, which is closed. An enemy counts as
-- seen when their nameplate comes up (enemy nameplates have to be on), or you target or mouse over
-- them. What we saw - level, class, race, GUID - is kept for a while, because a kill or a death only
-- names someone, and the level has to come from having seen them.
-- Anyone with an open kill order on them gets a skull over their nameplate, and lights up the notice
-- scroll (Notice.lua) with a sound - never a popup. Nobody takes an order: every guildie is the hunter.
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")      -- names by themselves (Core.lua, GK.Lib)
local Secret = GK.Secret

local SEEN_FOR = 15 * 60      -- what we saw of someone counts for this long
local MAX_SEEN = 300
local ALERT_GAP = 90          -- the same target warns you at most this often
local SHARE_GAP = 120         -- and is reported to the guild at most this often

local seen, byGuid, count = {}, {}, 0      -- [key] = { key, guid, c, r, rf, l, t, z, g, gt }

--- Their guild, while the game last named it within SEEN_FOR (s.gt): a look that names none leaves s.g as it was -
--- a nameplate may not have it yet - so one who left a guild kept its eye and stood on its card as seen lately, for as
--- long as they stayed in sight (the review of #116). s.g stays as the last guild we knew.
local function GuildOf(s)
    if s and s.g and s.gt and GetTime() - s.gt <= SEEN_FOR then return s.g end
    return nil
end
local alerted, shared = {}, {}             -- [order key] = GetTime() of the last warning / report (and
                                           -- of the last time we noted where we stood)
local plates = {}                          -- nameplate units on screen
local trackedAt = {}                       -- [key] = GetTime() of the last "Death Note: ... is near"

-- Someone we just put on a kill order or in the Death Note warns only after a moment: "når man legger noen på kill
-- order, la det gå typ.. 10 sekunder at least før det aktiverer varsler? irriterende om du ligger død og setter dem på
-- death note elns og insta pinger spilleren" (the owner, 2026-12-01). It warned at once before - tracking someone in
-- front of you gave the eye and nothing else at first ("og det lager ingen lyd", 2026-11-12) - and still warns, ten
-- seconds on (GK.JustAdded). The eye comes at once.
local JUST_ADDED = 10
local addedAt = {}                         -- [key] = GetTime() we put them on a list; gone once looked at after

local function Quiet(key)
    local t = key and addedAt[key]
    if not t then return false end
    if GetTime() - t < JUST_ADDED then return true end
    addedAt[key] = nil
    return false
end

local function LookAgain()
    for unit in pairs(plates) do GK.See(unit) end
    GK.See("target")
    GK.See("mouseover")
end

--- We just put them on a list (GK.Track, GK.PostOrder, GK.PublicPost): no warning about them for JUST_ADDED seconds,
--- then whoever is in sight is looked at again, so one standing in front of you is warned of then.
function GK.JustAdded(key)
    if not key then return end
    addedAt[key] = GetTime()
    C_Timer.After(JUST_ADDED + 0.1, LookAgain)
end

function GK.SeenCount() return count end

--- What we saw of someone lately, by GUID or key: { key, guid, c, r, rf, l, t, z } or nil.
function GK.Seen(key, guid)
    local s = (guid and byGuid[guid]) or (key and seen[key])
    if s and GetTime() - s.t <= SEEN_FOR then return s end
    return nil
end

--- Every enemy player we saw lately, the latest first: the records themselves ({ key, guid, c, r, rf, l,
--- t = GetTime(), z }), in a new list. For the who-picker, which asks once per keystroke at most.
function GK.SeenList()
    local out, now = {}, GetTime()
    for _, s in pairs(seen) do
        if now - s.t <= SEEN_FOR then out[#out + 1] = s end
    end
    table.sort(out, function(a, b)
        if a.t ~= b.t then return a.t > b.t end
        return a.key < b.key
    end)
    return out
end

--- The enemy player we saw lately under this name (the death recap's): the one whose name is exactly
--- it, else the one GK.SameName takes for it - a name with its surname left off on one side. nil, and
--- "several", when that is more than one player: "Unc" could be Unc Shark or Unc Allayra, and naming
--- the wrong one put a shaman's name on a hunter's Arcane Shot (2026-11-06). A death not counted is
--- better than a grudge against the wrong player.
function GK.SeenByName(name)
    local exact, loose, several
    local now = GetTime()
    for key, s in pairs(seen) do
        if now - s.t <= SEEN_FOR then
            local shown = s.shown or key
            if shown == name or key == name then
                if not exact or s.t > exact.t then exact = s end
            elseif GK.SameName(shown, name) then
                several = several or (loose ~= nil)
                if not loose or s.t > loose.t then loose = s end
            end
        end
    end
    if exact then return exact end
    if several then return nil, "several" end
    return loose
end

-- Over the cap: forget whoever we saw longest ago.
local function Forget()
    if count <= MAX_SEEN then return end
    local oldest, oldKey
    for k, v in pairs(seen) do
        if not oldest or v.t < oldest then oldest, oldKey = v.t, k end
    end
    if oldKey then
        local guid = seen[oldKey].guid
        if guid and byGuid[guid] == seen[oldKey] then byGuid[guid] = nil end
        seen[oldKey] = nil
        count = count - 1
    end
end

--- A player of the other faction. Anything the client keeps from us is "no".
local function Hostile(unit)
    if not UnitExists(unit) then return false end
    local ok, isPlayer = pcall(UnitIsPlayer, unit)
    if not ok or Secret(isPlayer) or not isPlayer then return false end
    local mine, theirs = UnitFactionGroup("player"), UnitFactionGroup(unit)
    if Secret(theirs) or not theirs or not mine or theirs == "Neutral" then return false end
    return theirs ~= mine
end
GK.Hostile = Hostile

local function GuidOf(unit)
    local guid = UnitGUID(unit)
    return (not Secret(guid) and type(guid) == "string") and guid or nil
end

--- Who an enemy player is, without the rest: key and GUID, or nil. For the paths that run often and
--- need nothing more (the nameplate skulls, the tooltip) - no table made per call.
function GK.UnitIdentity(unit)
    if not Hostile(unit) then return nil end
    local key = GK.UnitKey(unit)
    if not key then return nil end
    return key, GuidOf(unit)
end

--- What we know of a unit, if it is an enemy player we may know: { key, guid, c, r, rf, l }. A new
--- table each call: for the rare callers (writing a kill order), not for events.
function GK.ReadUnit(unit)
    local key, guid = GK.UnitIdentity(unit)
    if not key then return nil end
    local _, class = UnitClass(unit)
    local race, raceFile = UnitRace(unit)
    local level = UnitLevel(unit)
    return {
        key = key,
        guid = guid,
        c = not Secret(class) and GK.ValidClass(class) or nil,
        r = not Secret(race) and GK.Clean(race, 20) or nil,
        rf = not Secret(raceFile) and raceFile or nil,
        l = not Secret(level) and GK.ValidLevel(level) or nil,
    }
end

-- ---------------------------------------------------------------------------
-- What they look like
-- ---------------------------------------------------------------------------
-- Race and sex are all of a player's looks an addon can keep: their face is drawn from a unit and
-- nothing reads it back, so we show none (GK.MakePortrait's note). With those two a card shows their
-- race's face (raceicon128-*) instead of their class crest, after a reload too. Kept only for players the guild
-- has a record of, so not every nameplate in the world goes into the saved file, and written over at
-- the next look: the barber changes sex (the owner, 2026-11-07).
local MAX_LOOKS = 2000
local looksCount

--- A player the guild keeps a record of: a grudge, an order, a kill or death of the guild's, a note.
--- Exact keys only - this runs at every look.
local function Recorded(key, f, order)
    if f or order then return true end
    local s = GK.Store()
    return s.wanted[key] ~= nil or s.slain[key] ~= nil or (GK.Person and GK.Person(key, false)) ~= nil
end

--- Keep race and sex from what we saw of a player (s, a record of GK.See's). True once they are kept.
function GK.KeepLooks(key, s)
    local looks = GK.db and GK.db.looks
    if not (looks and type(key) == "string" and s and s.rf and s.sx) then return false end
    local v = s.rf .. s.sx
    if looks[key] == v then return true end
    if looks[key] == nil then
        if not looksCount then
            looksCount = 0
            for _ in pairs(looks) do looksCount = looksCount + 1 end
        end
        if looksCount >= MAX_LOOKS then
            looks[next(looks)] = nil        -- any one: the cap only stops a runaway, and a race's face is cheap to lose
        else
            looksCount = looksCount + 1
        end
    end
    looks[key] = v
    return true
end

--- What a portrait draws for a player: { key, rf, sx, c }. Race and sex from a look this session (an
--- old one still says what they look like), else a note's record, else the looks we kept. The saved
--- file is data: a value that isn't a race file and a sex is no face.
function GK.FaceOf(key, c)
    local rf, sx
    local s = type(key) == "string" and seen[key] or nil
    if s then rf, sx = s.rf, s.sx end
    if not (rf and sx) and type(key) == "string" then
        local p = GK.Person and GK.Person(key, false)
        if p and p.rf and p.sx then
            rf, sx = p.rf, p.sx
        else
            local v = GK.db and GK.db.looks and GK.db.looks[key]
            local a, b
            if type(v) == "string" then a, b = v:match("^(%a+)([23])$") end    -- not "x and match": that keeps one value
            if a and #a <= 20 then rf, sx = a, tonumber(b) end
        end
    end
    return { key = key, rf = rf, sx = sx, c = c or (s and s.c) or nil }
end

-- ---------------------------------------------------------------------------
-- Skulls on nameplates
-- ---------------------------------------------------------------------------
local marks = setmetatable({}, { __mode = "k" })   -- plate -> our skull on it (made once per plate)
local marked = {}                                  -- unit -> the plate its skull is on

local function PlateOf(unit)
    if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    return ok and plate or nil
end

local function Unmark(unit)
    local plate = marked[unit]
    if plate and marks[plate] then marks[plate]:Hide() end
    marked[unit] = nil
end

-- The kill order's own seal, not a bare skull: the raid marker "skull" sits over nameplates too. A
-- Tracked enemy gets its sister, black wax with an eye (the owner's generated art, 2026-11-12; Blizzard's
-- Evil Eye icon stood in for it on the first day).
local SEAL_MARK = "Interface\\AddOns\\Grudgekeeper\\Media\\mark"
local EYE_MARK = "Interface\\AddOns\\Grudgekeeper\\Media\\eye"

--- The kill order's seal over a plate, or for one of your Tracked the eye in its place (an order on them
--- wins: the seal says more).
local function Mark(unit, tracked)
    Unmark(unit)
    if not GK.db.plateMarks then return end
    local plate = PlateOf(unit)
    if not plate then return end
    local f = marks[plate]
    if not f then
        f = CreateFrame("Frame", nil, plate)
        f:SetSize(26, 26)
        f:EnableMouse(false)
        f:SetPoint("BOTTOM", plate, "TOP", 0, -6)
        f.tex = f:CreateTexture(nil, "OVERLAY")
        f.tex:SetAllPoints()
        marks[plate] = f
    end
    f.tex:SetTexture(tracked and EYE_MARK or SEAL_MARK)
    f:SetFrameLevel((plate:GetFrameLevel() or 1) + 20)
    f:Show()
    marked[unit] = plate
end

-- ---------------------------------------------------------------------------
-- The Death list, Track until 2026-11-22 and kept as it was saved (char.tracked): enemies you put there
-- yourself, "KUN de han selv har lagt på lista, ikke randoms" (a streamer, by the owner). It is a page of its
-- own, and nothing but your own click takes anyone off it.
-- The Death list (Track, until 2026-11-22): enemies you keep an eye on, yours alone - nothing about them is ever sent. Until then at the top of
-- your Grudges, an eye over their plate and a warning when they are near: "egen watch list ... øverst på
-- grudges ... Tracking eller Nemesises eller whatever", with the warning and the plate mark (the owner,
-- 2026-11-12). Not "Nemesis": the board already names the one who killed you most so.
-- ---------------------------------------------------------------------------
local MAX_TRACKED = 100
GK.MAX_TRACKED = MAX_TRACKED               -- Alts.lua merges every character's list up to the same cap
local trackVersion = 0                     -- moves at every change, for the plates and the name index
local trackIndex, trackIndexed = {}, -1    -- [name without realm] = the key it is tracked under

-- One Death Note for all my characters (Settings, Death Note, 2026-11-24): "er jo nice å se de du 'hater' på alten du
-- lvler" (the owner, after a player's "is it possible to make the grudges appear on all characters?"). Off, each
-- character keeps its own (char.tracked), as before. On, every character of the account on the same side uses one
-- (db.deathNotes[faction]): an enemy of an Alliance character is a Horde one's friend. Each character's own list joins
-- it once each time the box is ticked (GK.JoinDeathNote), and is there as it was when the box is off again. Never in
-- the test panel or the screenshots (GK.testMode): their made-up character's list is theirs.
local inUse                                -- the list last handed out: another one rebuilds the name index

--- The side the shared lists are kept under: "Alliance", "Horde", or "?" when the game won't say.
local function SideKey()
    local side = UnitFactionGroup("player")
    if GK.Secret(side) or type(side) ~= "string" or side == "" then side = "?" end
    return side
end

--- The Death Note in use: this character's own, or the one shared on this side.
function GK.TrackedList()
    if not GK.char then return nil end
    local list = GK.char.tracked
    if GK.db and GK.db.deathNoteShared and not GK.testMode then
        local side = SideKey()
        GK.db.deathNotes = GK.db.deathNotes or {}
        list = GK.db.deathNotes[side] or {}
        GK.db.deathNotes[side] = list
    end
    if list ~= inUse then
        inUse = list
        trackVersion = trackVersion + 1
    end
    return list
end

--- The key someone is tracked under, and its record: the same key, else the same name on another of the
--- server's realms (a name typed in is filed under ours; the plate names theirs). s: the sighting, which
--- keeps its realm-less name so a plate costs no string work after the first look.
local function TrackedOf(key, s)
    local list = GK.TrackedList()
    if not (list and type(key) == "string") then return nil end
    if list[key] then return key, list[key] end
    if not next(list) then return nil end
    if trackIndexed ~= trackVersion then
        wipe(trackIndex)
        for k in pairs(list) do trackIndex[(k:gsub("%-[^%-]*$", ""))] = k end
        trackIndexed = trackVersion
    end
    local plain = s and s.plain
    if not plain then
        plain = key:gsub("%-[^%-]*$", "")
        if s then s.plain = plain end
    end
    local k = trackIndex[plain]
    return k, k and list[k]
end

function GK.IsTracked(key) return TrackedOf(key) ~= nil end

-- A note on one on the Death list ("han ønsket også å kunne sette note på death list targets", the owner, of the
-- streamer, 2026-11-22): in the player's own file and never sent.
GK.DEATH_NOTE_MAX = 80

--- Your note on one on your Death list, or nil. The saved file is data: cleaned as it is read.
function GK.DeathNote(key)
    local _, e = TrackedOf(key)
    local note = e and type(e.note) == "string" and GK.Clean(e.note, GK.DEATH_NOTE_MAX) or nil
    if note == "" then return nil end
    return note
end

--- Write it, or with nothing written take it off. False when they are not on the list.
function GK.SetDeathNote(key, text)
    local _, e = TrackedOf(key)
    if not e then return false end
    local note = type(text) == "string" and GK.Clean(strtrim(text), GK.DEATH_NOTE_MAX) or nil
    e.note = note ~= "" and note or nil
    GK.Changed()
    return true
end

--- Track an enemy: t = { key, c, r, l }. False, and why, when it can't be: yourself, a guildie, or a full list.
function GK.Track(t)
    if not (GK.char and t and type(t.key) == "string") or LIB.IsMyStoredName(t.key) then return false end
    if LIB.roster and LIB.roster[t.key] then return false, "guildie" end
    local list = GK.TrackedList()
    local key = TrackedOf(t.key) or t.key
    if not list[key] then
        local n = 0
        for _ in pairs(list) do n = n + 1 end
        if n >= MAX_TRACKED then return false, "full" end
    end
    local e = list[key] or { t = time() }
    e.c, e.r, e.l = t.c or e.c, t.r or e.r, t.l or e.l
    list[key] = e
    trackVersion = trackVersion + 1
    GK.Changed()
    -- Whoever is in sight is looked at again ten seconds on, so tracking someone in front of you warns then, as their
    -- coming into sight would: the eye alone, with no warning and no sound, was "og det lager ingen lyd" (the owner,
    -- 2026-11-12), and at once was "irriterende om du ligger død og setter dem på death note" (2026-12-01).
    GK.JustAdded(key)
    return true
end

--- Track from a click (the picker, the poster, the right-click menu): as GK.Track, and when it can't, one
--- line saying why - the click must not just do nothing.
function GK.TrackSaying(t)
    local ok, why = GK.Track(t)
    if why == "full" then
        print(("%s: your Death Note is full at %d - remove one of them first."):format(GK.TAG, MAX_TRACKED))
    elseif why == "guildie" then
        print(GK.TAG .. ": that's a guildie. The Death Note is for enemies.")
    end
    return ok
end

function GK.Untrack(key)
    local k = TrackedOf(key)
    if not k then return end
    GK.TrackedList()[k] = nil
    trackedAt[k] = nil
    trackVersion = trackVersion + 1
    GK.Changed()
end

-- ---------------------------------------------------------------------------
-- Guilds on the Death Note
-- ---------------------------------------------------------------------------
-- Whole enemy guilds on your own Death Note, asked for by a player who keeps grudges against guilds, not just
-- players (2026-12-19). The officer's guild watch (Notes.lua) stays as it is: one guild, shared by the whole guild.
-- Yours alone, as the players on it: kept in char.trackedGuilds, or with One Death Note on in
-- db.deathNoteGuilds[side], never sent. Each entry { name = the game's spelling, t = time() } under the
-- name in lower case, so "crimson fang" and <Crimson Fang> are one. The saved file is data: an entry that is not
-- a table, or has no name a guild can have, is no guild (GuildIndex).
local MAX_TRACKED_GUILDS = 50
GK.MAX_TRACKED_GUILDS = MAX_TRACKED_GUILDS
local guildIndex, guildIndexOf, guildIndexAt = {}, nil, -1   -- [lower name] = { name, key, t }, and what it was built from
local guildIndexN = 0

--- The saved list of guilds in use: this character's own, or the shared one on this side. create: make it where
--- there is none (or where what is saved is not a table); without, nil then.
local function GuildList(create)
    if not GK.char then return nil end
    local holder, field = GK.char, "trackedGuilds"
    if GK.db and GK.db.deathNoteShared and not GK.testMode then
        if type(GK.db.deathNoteGuilds) ~= "table" then
            if not create then return nil end
            GK.db.deathNoteGuilds = {}
        end
        holder, field = GK.db.deathNoteGuilds, SideKey()
    end
    local list = holder[field]
    if type(list) ~= "table" then
        if not create then return nil end
        list = {}
        holder[field] = list
    end
    return list
end

--- A saved entry's guild name, or nil where it is no guild: a key that is not text, or an entry that is not a table
--- with a name a guild can have. GK.Clean would make "12" or "table: 0x..." of a name that is not text. The list in
--- use and the One Death Note merge (GK.JoinDeathNote) both read entries through this, so the merge brings in no
--- entry the list would not count (the review of #116).
local function GuildEntryName(key, e)
    return type(key) == "string" and type(e) == "table" and type(e.name) == "string" and GK.ValidGuildName(e.name)
        or nil
end

--- The guilds on the list by lower-case name, rebuilt only when the list in use or the Death Note changed: See
--- asks at every look.
local function GuildIndex()
    local list = GuildList(false)
    if list == guildIndexOf and guildIndexAt == trackVersion then return guildIndex end
    guildIndexOf, guildIndexAt = list, trackVersion
    wipe(guildIndex)
    guildIndexN = 0
    for key, e in pairs(list or {}) do
        local name = GuildEntryName(key, e)
        if name then
            local low = GK.Lower(name)
            if not guildIndex[low] then
                guildIndex[low] = { name = name, key = key, t = tonumber(e.t) }
                guildIndexN = guildIndexN + 1
            end
        end
    end
    return guildIndex
end

--- Is this guild on your Death Note, whatever the case?
function GK.IsGuildTracked(name)
    return type(name) == "string" and GuildIndex()[GK.Lower(name)] ~= nil
end

--- Is any guild? While none is (and none is on watch), nobody's guild is even read (GK.See).
function GK.AnyGuildTracked()
    GuildIndex()
    return guildIndexN > 0
end

--- The guilds on your Death Note, by name: { name, t = when added }.
function GK.TrackedGuilds()
    local out = {}
    for _, g in pairs(GuildIndex()) do out[#out + 1] = { name = g.name, t = g.t } end
    table.sort(out, function(a, b) return GK.Lower(a.name) < GK.Lower(b.name) end)
    return out
end

--- Put a guild on your Death Note. False, and why: "invalid" (not a name a guild can have), "own" (your own guild:
--- the Death Note is for enemies) or "full".
function GK.TrackGuild(name)
    name = GK.ValidGuildName and GK.ValidGuildName(name)
    if not (GK.char and name) then return false, "invalid" end
    local ok, mine = pcall(GetGuildInfo, "player")
    if ok and not GK.Secret(mine) and GK.SameGuild(mine, name) then return false, "own" end
    local index = GuildIndex()
    if index[GK.Lower(name)] then return true end
    if guildIndexN >= MAX_TRACKED_GUILDS then return false, "full" end
    GuildList(true)[GK.Lower(name)] = { name = name, t = time() }
    trackVersion = trackVersion + 1
    GK.Changed()
    return true
end

--- From a click: as GK.TrackGuild, and when it can't, one line saying why.
function GK.TrackGuildSaying(name)
    local ok, why = GK.TrackGuild(name)
    if why == "full" then
        print(("%s: your Death Note is full at %d guilds - remove one of them first."):format(GK.TAG, MAX_TRACKED_GUILDS))
    elseif why == "own" then
        print(GK.TAG .. ": that's your own guild. The Death Note is for enemies.")
    elseif why == "invalid" then
        print(GK.TAG .. ": that is not a guild name.")
    end
    return ok
end

--- Take a guild off your Death Note. True when it was on.
function GK.UntrackGuild(name)
    local g = type(name) == "string" and GuildIndex()[GK.Lower(name)]
    if not g then return false end
    GuildList(true)[g.key] = nil
    trackVersion = trackVersion + 1
    GK.Changed()
    return true
end

--- One of a tracked guild's players in sight: a name typed in another case is put right with the game's spelling, once.
local function SpellTrackedGuild(name)
    local g = GuildIndex()[GK.Lower(name)]
    if not (g and g.name ~= name) then return end
    local list = GuildList(true)
    local e = list[g.key]
    if type(e) ~= "table" then return end
    e.name = GK.ValidGuildName(name) or e.name
    trackVersion = trackVersion + 1
    GK.Changed()
end

--- A tracked enemy in sight: what they look like now goes on their record, and a warning - at most one in
--- ALERT_GAP, as a kill order's target. Not asked for in the settings: tracking them was the asking.
local function TrackedNear(key, e, s)
    e.c, e.r, e.l = s.c or e.c, s.r or e.r, s.l or e.l
    if Quiet(key) then return end                                -- just written in (GK.JustAdded)
    local now = GetTime()
    if trackedAt[key] and now - trackedAt[key] < ALERT_GAP then return end
    trackedAt[key] = now
    GK.Warn(("Death Note: %s is near!"):format(GK.Show(key)), true, nil, key, key)
end

-- The target of an open public kill order in sight (rule 7.5; the design's "A near warning for one comes only to a
-- player who turned it on, only while the target is in sight, and its sound at most once in ten minutes for each
-- target, as today"): its own row on Settings' Public page, off to begin with, with the guild's sound and its ten
-- minutes (Notice.lua, NEAR_SOUND_GAP). Never told to the guild; where we saw them goes to the public board instead,
-- since 2026-12-14 (rule 7.6, GK.PublicSighted), and from there to its row, card and pin. An order whose poster we
-- hid says nothing. publicAt
-- holds only players with an open public order on them: at most the board's 60.
local publicAt = {}           -- [key] = GetTime() of the last "Public kill order: ... is near"
local function PublicNear(key)
    if GK.WarnStyle("alertPublicNear") == "off" or not (GK.PublicActive and GK.PublicActive()) then return end
    if Quiet(key) then return end                                -- our own public order, just posted
    if GK.PublicHiddenOn and GK.PublicHiddenOn(key) then return end   -- their orders hidden (rule 5.7)
    local open = false
    for _, o in ipairs(GK.PublicOrdersOn and GK.PublicOrdersOn(key) or {}) do
        if not (GK.PublicHidden and GK.PublicHidden(o.poster)) then
            open = true
            break
        end
    end
    if not open then return end
    local now = GetTime()
    if publicAt[key] and now - publicAt[key] < ALERT_GAP then return end
    publicAt[key] = now
    GK.WarnAs("alertPublicNear", ("Public kill order: %s is near!"):format(GK.Show(key)), true, nil, key, key)
end

-- One who leads over you in sight warned you until you stood even, from 2026-11-20 until 2026-11-22: "leads over
-- me kanskje ikke ha alert? men heller en sånn notification om du dreper noen du har grudge mot" (the owner).
-- The kill is told instead (Kills.lua, GK_GRUDGE); a warning near is Track's.

-- Every plate on screen looked at again - but only when an order or the Tracked changed, or the skulls
-- were switched on or off. It used to run on every change of any kind, a guildie's score included.
local marksVersion, marksSetting, marksTracked = -1, nil, -1

--- One of a guild on your Death Note, as far as we saw: their guild is read at each look (GK.See).
local function InTrackedGuild(key)
    local s = seen[key]
    local g = GuildOf(s)
    return g ~= nil and GK.IsGuildTracked(g)
end

local function RefreshMarks()
    local version, on = GK.OrdersVersion(), GK.db.plateMarks
    -- The list in use is asked for first: One Death Note ticked or unticked changes it and nothing else, and an eye
    -- from the other list stayed on a plate until that player was looked at again (the review of #116). GK.TrackedList
    -- moves trackVersion when its list changed, and the guilds' list (GuildList) changes with it, on the same box.
    GK.TrackedList()
    if version == marksVersion and on == marksSetting and trackVersion == marksTracked then return end
    marksVersion, marksSetting, marksTracked = version, on, trackVersion
    local world = GK.InWorld()
    for unit in pairs(plates) do
        local key, guid
        if world then key, guid = GK.UnitIdentity(unit) end
        if key and GK.OrderOn(key, guid) then Mark(unit)
        elseif key and (TrackedOf(key, seen[key]) or InTrackedGuild(key)) then Mark(unit, true)
        else Unmark(unit) end
    end
end

-- ---------------------------------------------------------------------------
-- Seeing someone
-- ---------------------------------------------------------------------------
-- Someone of a watched guild in sight (Notes.lua, GK.WatchGuild): one warning a minute per guild, and it
-- names everyone of theirs who came up in the moment before it - a group's nameplates come at once, and
-- five warnings for one group would be four too many.
local GUILD_GAP = 60          -- the same guild warns you at most this often
local GUILD_GATHER = 2        -- seconds to wait for the rest of a group before warning
local guildNear = {}          -- [guild] = { at = GetTime() of the last warning, due, who = { [key] = GetTime() } }

--- "A", "A and B", "A, B and C", "A, B, C and 2 more".
local function NameList(names)
    local n = #names
    if n <= 1 then return names[1] or "" end
    if n <= 3 then return table.concat(names, ", ", 1, n - 1) .. " and " .. names[n] end
    return ("%s and %d more"):format(table.concat(names, ", ", 1, 3), n - 3)
end

-- The guilds whose gather is running: one timer for all of them, and one warning. GK.Warn has one line, and two guilds
-- that came into sight together each wrote theirs over the other's, both then quiet for a minute (the review of #116).
local guildsDue = {}          -- guild names, in the order they came

local function GuildsWarn()
    local now, lines, sound = GetTime(), {}, {}
    for _, guild in ipairs(guildsDue) do
        local g = guildNear[guild] or { who = {} }
        guildNear[guild] = g
        g.due = false
        -- One just put on a kill order or the Death Note is left out of your own line for a moment, as their own warning
        -- waits (GK.JustAdded; Kill on sight puts its order up again at every kill). The officer's line names everyone.
        local watched, names = GK.IsGuildWatched(guild), {}
        for k, t in pairs(g.who) do
            if now - t <= GUILD_GATHER + 1 and (watched or not Quiet(k)) then names[#names + 1] = GK.Show(k) end
        end
        if #names > 0 then g.at = now end        -- nobody named, no warning: the minute isn't started
        g.who = {}
        table.sort(names)
        if #names > 0 and watched then
            -- the officer's watch speaks for the guild when it is on your Death Note too: one warning, not two
            lines[#lines + 1] = ("<%s> near: %s"):format(guild, NameList(names))
            sound[#sound + 1] = "<" .. guild .. ">"
        elseif #names > 0 and GK.IsGuildTracked(guild) then
            lines[#lines + 1] = ("Death Note: <%s> near: %s"):format(guild, NameList(names))
            sound[#sound + 1] = "<" .. guild .. ">"
        end
    end
    wipe(guildsDue)
    -- one line for every guild that came in the same moment; its sound once in ten minutes for that set of guilds
    if #lines > 0 then GK.Warn(table.concat(lines, "; "), true, nil, nil, table.concat(sound)) end
end

local function GuildNear(guild, key)
    local now = GetTime()
    local g = guildNear[guild]
    if not g then
        g = { who = {} }
        guildNear[guild] = g
    end
    g.who[key] = now
    if g.due or (g.at and now - g.at < GUILD_GAP) then return end
    g.due = true
    guildsDue[#guildsDue + 1] = guild
    -- the first guild of a moment starts the gather; one that comes in during it is told with it
    if #guildsDue == 1 then C_Timer.After(GUILD_GATHER, GuildsWarn) end
end

--- Who of this guild we saw lately, the latest first: { key, z, t = GetTime() } records, at most `most`.
function GK.GuildSeen(guild, most)
    local out, now = {}, GetTime()
    for _, s in pairs(seen) do
        if GK.SameGuild(GuildOf(s), guild) and now - s.t <= SEEN_FOR then out[#out + 1] = s end
    end
    table.sort(out, function(a, b)
        if a.t ~= b.t then return a.t > b.t end
        return a.key < b.key
    end)
    for i = #out, (most or #out) + 1, -1 do out[i] = nil end
    return out
end

-- ---------------------------------------------------------------------------
-- The target of an open order is in sight: warn, and tell the guild where. Every order, whoever posted
-- it: there is no taking an order any more - "hey, we put out an order, kill this one" is the whole of
-- it (the owner, 2026-11-07). Before, only orders you took or posted warned you.
--- Returns whether the order's warning speaks for them: loud, and Kill order target near not off. Else the
--- Death Note's does (GK.See): with that warning off, one in your Death Note with an order on them was told
--- nothing (2026-11-24).
local function Spotted(order, s)
    local now = GetTime()
    -- another order on them may be the loud one (GK.OrderLoud); a quiet one still has its seal
    local loud = not GK.OrderLoud or GK.OrderLoud(order)
    if not loud then
        for _, o in ipairs(GK.OrdersOn(order.n, order.guid)) do
            if GK.OrderLoud(o) then loud = true break end
        end
    end
    if loud and GK.WarnStyle("alertNear") ~= "off" then
        -- not while the order is just posted by us (GK.JustAdded): its warning still speaks for them, so no Death Note's
        if not Quiet(order.n) and (not alerted[order.key] or now - alerted[order.key] > ALERT_GAP) then
            alerted[order.key] = now
            GK.WarnAs("alertNear", ("%s is near!"):format(GK.Show(order.n)), true, nil, order.n, order.key)
        end
    end
    -- the order's "last seen", filled in where it is: this runs at every look at the target
    local last = order.seen
    if not last then
        last = {}
        order.seen = last
    end
    last.by, last.z, last.t, last.l = LIB.Me(), s.z, time(), s.l
    -- the level we see them at, where it is higher than the order says: asked only then, as this runs
    -- at every look (GK.OrderLevel, Guild.lua)
    if s.l and s.l > 0 and (not order.l or order.l < s.l) and GK.OrderLevel(order.n, order.guid, s.l) then
        GK.Changed()
    end
    -- Where we stand goes with it - for the pin on the world map (MapPins.lua) - read only as often as
    -- the guild is told, not at every look: one map lookup per target every two minutes. A pin up to
    -- two minutes behind is still where to look; nameplates only show within a few dozen yards.
    if not shared[order.key] or now - shared[order.key] > SHARE_GAP then
        shared[order.key] = now
        local ok, m, x, y = pcall(LIB.MyPosition)
        local died, dm, dx, dy = false, nil, nil, nil
        if GK.JustDied then died, dm, dx, dy = GK.JustDied() end
        if died then
            -- we fell a moment ago (the order our death posts): where we fell, never the graveyard (WarRecord.lua)
            last.m, last.x, last.y = dm, dx, dy
        elseif ok and m and x and y then
            last.m, last.x, last.y = m, math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5)
        else
            last.m, last.x, last.y = nil, nil, nil       -- indoors: no spot, rather than an old one
        end
        GK.SendSighting(order)                   -- by the mode and Share my score (Guild.lua)
    end
    return loud and GK.WarnStyle("alertNear") ~= "off"
end

--- An order just posted on someone we saw a moment ago - our target, or whoever killed us for an order a
--- death posts: where they were goes with it, as any sighting of an order's target does, so the guild's
--- letter says the zone, the order's row and card say where they were seen, and the map has the pin for its
--- fifteen minutes. "når man poster en kill order bør det stå zone og spilleren bør vises på map med marker
--- en liten tid (samme som når noen ser en på kill list)" (the owner, 2026-11-16). Only a look in the last
--- SHARE_GAP: whoever hears a sighting takes it as now, and the spot is where we stand - near them only
--- while they are in sight. No "is near!" for an order we posted ourselves this moment. True when we had a
--- look to go by.
function GK.SightOnPost(order)
    if not (order and order.state == "o" and order.key) then return false end
    local s = GK.Seen(order.n, order.guid)
    local now = GetTime()
    if not s or now - s.t > SHARE_GAP then return false end
    alerted[order.key] = now
    Spotted(order, s)
    return true
end

--- Look at a unit: remember an enemy player, mark their plate, warn about an order on them.
--- Runs at every enemy nameplate, mouseover and target, so it reads straight into the record it
--- keeps for them: no table per look, and the race is cleaned only when it isn't the one we have.
function GK.See(unit)
    if not GK.char or not GK.InWorld() then return end
    local key, guid = GK.UnitIdentity(unit)
    if not key then
        if plates[unit] then Unmark(unit) end
        return
    end
    local s = seen[key]
    if not s then
        s = { key = key }
        seen[key] = s
        count = count + 1
    end
    -- Their name as the game writes it, both words: "Unc Shark". The key can't be trusted for that on
    -- the live servers - a player on another of the server's realms comes back from LibForever as
    -- "Unc-Shark", the surname read as a realm - and then every "Unc" looked like the same player to
    -- GK.SameName (2026-11-06). Once per player we keep, not per look.
    if not s.shown then
        local name, second = (UnitNameUnmodified or UnitName)(unit)
        if type(name) == "string" and not Secret(name) and not Secret(second) then
            s.shown = (type(second) == "string" and second ~= "") and (name .. " " .. second) or name
        end
    end
    s.guid = guid or s.guid
    local _, class = UnitClass(unit)
    if not Secret(class) then s.c = GK.ValidClass(class) or s.c end
    local race, raceFile = UnitRace(unit)
    if not Secret(race) and race ~= s.rawRace then
        s.rawRace, s.r = race, GK.Clean(race, 20)
    end
    if not Secret(raceFile) then s.rf = raceFile or s.rf end
    local sex = UnitSex(unit)
    if not Secret(sex) and (sex == 2 or sex == 3) then s.sx = sex end       -- for their portrait
    local level = UnitLevel(unit)
    if not Secret(level) then s.l = GK.ValidLevel(level) or s.l end
    s.t, s.z = GetTime(), GK.Zone()
    -- Their guild, only while a guild is watched: the game names an enemy's (the owner's test, 2026-11-07).
    -- Read at every look, not kept from the first: a player can leave a guild for another. No answer is
    -- not "no guild" - a nameplate may not have it yet - so it leaves what we had.
    -- Also while a guild is on your own Death Note (GK.TrackGuild). Then the guild is not kept for the guild's score
    -- (NoteEnemyGuild): yours alone, and nothing of it reaches the guild's store.
    local officer = GK.AnyGuildWatched and GK.AnyGuildWatched()
    local trackedGuild                       -- their guild, on your Death Note: its warning comes after an order's
    if officer or GK.AnyGuildTracked() then
        local ok, guild = pcall(GetGuildInfo, unit)
        if ok and not Secret(guild) and type(guild) == "string" and guild ~= "" then
            s.g, s.gt = guild, GetTime()
            if officer and GK.NoteEnemyGuild then GK.NoteEnemyGuild(key, guild) end    -- kept, for the score (Guild.lua)
            if officer and GK.IsGuildWatched(guild) then
                GuildNear(guild, key)
                GK.SpellWatchedGuild(guild)          -- a name typed in, spelled as the game does
            end
            if GK.IsGuildTracked(guild) then
                SpellTrackedGuild(guild)
                -- a player on the Death Note warns for themselves: the guild's line names the rest. So does one with an
                -- order on them, where the order's warning speaks (below). The watched guild's own line (above) names
                -- everyone, as it always did.
                if not (officer and GK.IsGuildWatched(guild)) and not TrackedOf(key, s) then trackedGuild = guild end
            end
        end
    end
    if s.guid then byGuid[s.guid] = s end
    Forget()
    -- keep our record of a known foe up to date with what we see now
    local f = GK.char.foes[key]
    if f then f.l, f.c, f.r = s.l or f.l, s.c or f.c, s.r or f.r end
    local order = GK.OrderOn(key, s.guid)
    local trackedKey, tracked = TrackedOf(key, s)
    if plates[unit] then
        if order then Mark(unit)
        elseif tracked or InTrackedGuild(key) then Mark(unit, true)
        else Unmark(unit) end
    end
    -- Someone the guild has a record of: keep what they look like. Kept again when it changed, so a
    -- barber's new sex is written at the next look; nothing written when it didn't.
    if s.known or Recorded(key, f, order) then
        s.known = true
        if s.rf and s.sx and (s.keptRf ~= s.rf or s.keptSx ~= s.sx) and GK.KeepLooks(key, s) then
            s.keptRf, s.keptSx = s.rf, s.sx
        end
    end
    -- an order's warning, or the Death Note's where the order's says nothing (its warning off, or just given)
    local spoken = false
    if order then
        spoken = Spotted(order, s)
        if not spoken and tracked then TrackedNear(trackedKey, tracked, s) end
    elseif tracked then
        TrackedNear(trackedKey, tracked, s)
    end
    -- the guild's line, unless the order's warning spoke for them: with Kill order target near off, an order kept
    -- one of a guild on your Death Note out of both warnings (the review of #116)
    if trackedGuild and not spoken then GuildNear(trackedGuild, key) end
    -- a public order's, where neither the guild's order nor the Death Note is about them: those speak for them
    if not (order or tracked) then PublicNear(key) end
    -- and the public board hears where they are, whatever warns us (rule 7.6, PublicOrders.lua)
    if GK.PublicSighted then GK.PublicSighted(key) end
end

-- One in your Death Note with you as their target (Settings, Warnings): "skal vi prøve å legge til warning om fiender
-- targeter oss?", then "kanskje bare death note enemies gir varsel?" and a sound of its own, not a target near's
-- (the owner, 2026-11-24). A nameplate's target is compared with you as it changes (UNIT_TARGET) and
-- as the plate comes up. The game answers that comparison outside instances only ("nameplate3target" against
-- "player": SecretWhenUnitComparisonRestricted, "only ... on an addon-restricted map" - the API docs), and a
-- stealthed rogue has no plate: this is who you can see. Out of a fight only - in one, everyone has you targeted -
-- and once a minute a player at most. Off to begin with; off, it costs one look at the setting.
local TARGETED_GAP, MAX_TARGETED = 60, 200
local targetedAt, targetedCount = {}, 0

local function TargetedBy(unit)
    if GK.WarnStyle("targetedBy") == "off" then return end
    if InCombatLockdown() or not GK.InWorld() then return end
    local key = GK.UnitIdentity(unit)
    if not (key and GK.IsTracked and GK.IsTracked(key)) then return end
    local ok, yes = pcall(UnitIsUnit, unit .. "target", "player")
    if not ok or Secret(yes) or not yes then return end
    local now = GetTime()
    if targetedAt[key] and now - targetedAt[key] < TARGETED_GAP then return end
    if not targetedAt[key] then
        if targetedCount >= MAX_TARGETED then
            wipe(targetedAt)
            targetedCount = 0
        end
        targetedCount = targetedCount + 1
    end
    targetedAt[key] = now
    if GK.WarnAs("targetedBy", ("Death Note: %s is targeting you!"):format(GK.Show(key)), true, true, key, key) then
        GK.TargetSound()
    end
end

--- Whether Tracked's eye is over this unit's plate, where no order's seal is: an enemy on your list, with the
--- marks on. The kudos medals give way to it (NotesUI.lua), as they do to the seal.
function GK.EyeOn(unit)
    if not (GK.db and GK.db.plateMarks and GK.char) then return false end
    local list = GK.TrackedList()
    if not ((list and next(list)) or GK.AnyGuildTracked()) then return false end
    local key = GK.UnitIdentity(unit)
    return key ~= nil and (TrackedOf(key, seen[key]) ~= nil or InTrackedGuild(key))
end

--- With One Death Note on: this character's own list joins the shared one, once each time the box was ticked. A name
--- already there keeps its own record and note; never past MAX_TRACKED.
function GK.JoinDeathNote()
    if not (GK.db and GK.db.deathNoteShared and GK.char) or GK.testMode then return end
    local tick = GK.db.deathNoteTick or 0
    if (GK.char.deathNoteTick or -1) >= tick then return end
    -- Already merged from the account copy: a name removed since must not come back at this login.
    -- A number (older saved data) skips the whole list; a table says which names that merge brought in, so only the
    -- names added since (or skipped at the cap) join now.
    local joined = GK.db.altJoined and GK.MyAltKey and GK.db.altJoined[GK.MyAltKey()]
    local done
    if type(joined) == "number" and joined >= tick then GK.char.deathNoteTick = tick return end
    if type(joined) == "table" and type(joined.tick) == "number" and joined.tick >= tick
        and type(joined.names) == "table" then
        done = joined.names
    end
    GK.char.deathNoteTick = tick
    local shared, n = GK.TrackedList(), 0
    for _ in pairs(shared) do n = n + 1 end
    for key, e in pairs(GK.char.tracked or {}) do
        if not shared[key] and not (done and done[key]) and n < MAX_TRACKED then
            local copy = {}
            for k, v in pairs(e) do copy[k] = v end
            shared[key] = copy
            n = n + 1
        end
    end
    -- and its guilds, the same way: a guild already there keeps its own record, and never past the cap
    local mine = type(GK.char.trackedGuilds) == "table" and GK.char.trackedGuilds or nil
    if mine then
        local theirs, have, g = GuildList(true), {}, 0
        for low in pairs(GuildIndex()) do
            have[low] = true
            g = g + 1
        end
        for key, e in pairs(mine) do
            local name = GuildEntryName(key, e)
            local low = name and GK.Lower(name)
            if low and not have[low] and g < MAX_TRACKED_GUILDS then
                theirs[low] = { name = name, t = tonumber(e.t) or time() }
                have[low] = true
                g = g + 1
            end
        end
    end
    trackVersion = trackVersion + 1
end

--- The shared list changed from outside this file (Alts.lua): the plate marks and the name index rebuild.
function GK.TrackedChanged() trackVersion = trackVersion + 1 end

function GK.StartSightings()
    GK.JoinDeathNote()                       -- a character first here since the box was ticked
    LIB.On("NAME_PLATE_UNIT_ADDED", function(unit)
        if type(unit) ~= "string" then return end
        plates[unit] = true
        GK.See(unit)
        TargetedBy(unit)                     -- one who had you targeted before their plate came up
    end)
    LIB.On("UNIT_TARGET", function(unit)
        if type(unit) == "string" and plates[unit] then TargetedBy(unit) end
    end)
    LIB.On("NAME_PLATE_UNIT_REMOVED", function(unit)
        if type(unit) ~= "string" then return end
        plates[unit] = nil
        Unmark(unit)
    end)
    LIB.On("PLAYER_TARGET_CHANGED", function() GK.See("target") end)
    LIB.On("UPDATE_MOUSEOVER_UNIT", function() GK.See("mouseover") end)
    -- Once per burst of changes (GK.Changed gathers them); RefreshMarks itself skips unless orders changed.
    LIB.Listen("GRUDGEKEEPER_CHANGED", RefreshMarks)
end

--- What was seen longer ago than anything reads it (SEEN_FOR) is dropped, and so are warnings and
--- reports past their gap: the housekeeping sweep calls this every ten minutes. Without it a long
--- session kept every enemy ever seen, up to the cap, for nothing.
function GK.PruneSeen()
    local now = GetTime()
    for key, s in pairs(seen) do
        if now - s.t > SEEN_FOR then
            if s.guid and byGuid[s.guid] == s then byGuid[s.guid] = nil end
            seen[key] = nil
            count = count - 1
        end
    end
    for key, t in pairs(alerted) do
        if now - t > ALERT_GAP then alerted[key] = nil end
    end
    for key, t in pairs(shared) do
        if now - t > SHARE_GAP then shared[key] = nil end
    end
    for guild, g in pairs(guildNear) do
        if not g.due and now - (g.at or 0) > GUILD_GAP then guildNear[guild] = nil end
    end
end
