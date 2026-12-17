-- Grudgekeeper - the War Map's Public tab (rule 9 in docs/public-board-rules.md): everyone on your faction with the
-- public board on says their own kills and assists per zone this round, and whoever has the most in a zone holds it.
-- A round is a calendar month from the 1st (GK.RoundId, Core.lua; "la det resette den 1. i hver måned", the owner,
-- 2026-12-17): long enough to take ground, short enough to catch up with someone.
-- The owner asked for it ("skal vi legge til en public også ... så kan alle på serveren krige om områder") and picked A
-- in all three choices, 2026-12-17 ("Yes, A for all"): players hold zones, not guilds; ours goes at most once an hour;
-- and only with the board on and What you share at Everything. The page is UI/WarMap.lua's, beside Mine and Guild.
-- One message, about the sender's own count, nothing relayed and no ask and answer (rules 5.1, 9.2):
--   M;1;level;class;roundId;side;zone,count;zone,count;...
--        up to MAX_ZONES zones, the ones with the most, each by its map id on the War Map; about 210 of the 255 bytes
-- Public.lua puts the sum on the end and checks it, checks the level (rule 5.3) and hands over every field cleaned.
-- Sending (9.2, 9.3): when the counts changed, at most once an hour. The hour is kept in the character's saved table, so
-- a relog says nothing sooner: the map never says where a player is now.
-- What a receiver believes (9.4): a zone's count never goes down in a round, nor the whole; the whole grows at most
-- GROW an hour from when the sender was first heard (a new one: from the round's start), with an hour's worth on top
-- for a fight. Not the leaderboard's row: it is the week's, and a round's count is more than a week's from its second
-- week on. A message that breaks one hides the sender for the round here, and for the week on the leaderboard
-- (PublicScores.lua); one the leaderboard hid is not read here either.
-- Kept (9.5): for each zone the PER_ZONE with the most, a new one taking the lowest's place only with more; a sender in
-- none of them is let go. Worst case per side and round: 43 zones of 10 entries, 430 senders' six fields, MAX_BAD
-- liars, and our own characters' on top.
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")

local PROTO = 1
local MAX_ZONES = 20                    -- rule 9.2
local EVERY = 3600                      -- rule 9.2: ours at most once an hour
local PER_ZONE = 10                     -- rule 9.5
local GROW = 150                        -- rule 9.4: the leaderboard's 50 kills and 100 assists an hour
local MAX_COUNT = 100000
local FIRST_ZONE = 7                    -- the field of the first zone
local LAST_FIELD = 32                   -- Public.lua's Split gives at most this many
local LOOK = 60                         -- how often we look whether ours changed
local AFTER_JOIN = 60
local MAX_BODY = 255 - 9                -- Public.lua's MAX_BYTES, less the ';' and the sum it puts on the end
local MAX_BAD = 100                     -- liars kept for the round: over it, the one kept longest goes

local function Side()
    local f = UnitFactionGroup("player")
    return f == "Alliance" and "A" or f == "Horde" and "H" or nil
end

local function Active() return GK.PublicActive ~= nil and GK.PublicActive() end

local function Int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= math.floor(v) or v < lo or v > hi then return nil end
    return v
end

--- This round's Public tab of our side: { round, z = { [zone] = { [who] = { n = kills and assists, f = first heard } } },
--- w = { [who] = { t0 = first heard, b = their whole then, sum = their whole now, t = last heard, c = class, mine } },
--- bad = { [who] = when they broke a bound } }. Made only when the board is on; a new round starts it over.
local function Store()
    local side = Side()
    if not (side and GK.db) then return nil end
    local all = type(GK.db.publicWar) == "table" and GK.db.publicWar or nil
    local s = all and all[side]
    if type(s) ~= "table" then
        if not Active() then return nil end
        GK.db.publicWar = all or {}
        s = {}
        GK.db.publicWar[side] = s
    end
    local round = GK.RoundId()
    if s.round ~= round or type(s.z) ~= "table" or type(s.w) ~= "table" or type(s.bad) ~= "table" then
        s.round, s.z, s.w, s.bad, s.week = round, {}, {}, {}, nil      -- week: the store's key until 2026-12-17
    end
    return s
end

--- Whether a player is still in some zone's list.
local function Listed(s, who)
    for _, zt in pairs(s.z) do
        if zt[who] then return true end
    end
    return false
end

--- A player off the tab: every zone and their row.
local function Forget(s, who)
    s.w[who] = nil
    for id, zt in pairs(s.z) do
        zt[who] = nil
        if next(zt) == nil then s.z[id] = nil end
    end
end

--- Over PER_ZONE in a zone, the lowest goes: of two as low, the one heard there last, so a newcomer only as good as
--- the tenth never takes its place. Our own characters' never go. Returns who went, or nil.
local function Trim(zt)
    local n, low, lowWho = 0, nil, nil
    for who, e in pairs(zt) do
        if not e.mine then
            n = n + 1
            if not low or e.n < low.n or (e.n == low.n and (e.f > low.f or (e.f == low.f and who > lowWho))) then
                low, lowWho = e, who
            end
        end
    end
    if n <= PER_ZONE then return nil end
    zt[lowWho] = nil
    return lowWho
end

-- ---------------------------------------------------------------------------
-- Saying ours
-- ---------------------------------------------------------------------------
--- Our own count per zone this round, the MAX_ZONES with the most: { { id, n, f }, ... }, most first.
local function Ours()
    local list = {}
    for id, z in pairs(GK.WarTotals()) do
        if (z.wk or 0) > 0 and GK.WarIsZone(id) then list[#list + 1] = { id = id, n = z.wk, f = z.f } end
    end
    table.sort(list, function(p, q)
        if p.n ~= q.n then return p.n > q.n end
        return p.id < q.id
    end)
    for i = #list, MAX_ZONES + 1, -1 do list[i] = nil end
    return list
end

--- What we said, kept as a row too, so the account's other characters on this side see it: our own message never
--- comes back to us (the leaderboard's KeepMine, for the same reason).
local function KeepMine(s, list, class, now)
    local me = LIB.Me()
    if not me then return end
    local sum = 0
    for _, e in ipairs(list) do
        sum = sum + e.n
        local zt = s.z[e.id] or {}
        s.z[e.id] = zt
        local old = zt[me]
        zt[me] = { n = e.n, f = old and old.f or e.f or now, mine = true }
    end
    local r = s.w[me]
    s.w[me] = { t0 = r and r.t0 or now, b = r and r.b or sum, sum = sum, t = now, c = class, mine = true }
end

--- Ours, when it changed and an hour has gone since we last said it (rules 9.2, 9.3).
function GK.PublicWarSay()
    if not (Active() and GK.SharesPlace()) then return end
    local s = Store()
    if not s then return end
    local list = Ours()
    if #list == 0 then return end
    local _, class = UnitClass("player")
    class = GK.ValidClass(class)
    local head = table.concat({ "M", PROTO, GK.ValidLevel(UnitLevel("player")) or "", class or "", s.round, Side() }, ";")
    local parts = {}
    for i, e in ipairs(list) do parts[i] = e.id .. "," .. e.n end
    -- one send: the smallest go until it fits with the sum on the end (Public.lua's 255 bytes, less ';' and 8 for it).
    -- A month's real counts fit twenty with room to spare; only counts in the tens of thousands would not.
    while #parts > 1 and #head + 1 + #table.concat(parts, ";") > MAX_BODY do
        parts[#parts], list[#list] = nil, nil
    end
    local zones = table.concat(parts, ";")
    local said = type(GK.char.publicWar) == "table" and GK.char.publicWar or {}
    GK.char.publicWar = said
    if said.round == s.round and said.zones == zones then return end
    local now = time()
    local since = now - (tonumber(said.at) or 0)
    if since >= 0 and since < EVERY then return end
    if GK.PublicSend(head .. ";" .. zones, "M") then
        said.at, said.round, said.zones, said.week = now, s.round, zones, nil
        KeepMine(s, list, class, now)
    end
end

-- ---------------------------------------------------------------------------
-- What a receiver believes
-- ---------------------------------------------------------------------------
--- A count no honest client says: off the tab and hidden for the round, and for the week on the leaderboard. Over
--- MAX_BAD liars the one hidden longest goes.
local function Lie(s, who)
    if GK.PublicBreaksBound then GK.PublicBreaksBound(who) end
    Forget(s, who)
    s.bad[who] = time()
    local n, oldest, oldKey = 0, nil, nil
    for k, t in pairs(s.bad) do
        n = n + 1
        if not oldest or t < oldest then oldest, oldKey = t, k end
    end
    if n > MAX_BAD then s.bad[oldKey] = nil end
    LIB.Fire("GK_WAR_PUBLIC")
end

--- M: a player's own kills and assists per zone this round.
local function OnZones(who, f)
    if Int(f[2], PROTO, PROTO) == nil then return end
    local s = Store()
    if not s then return end
    local side = f[6]
    if side ~= "A" and side ~= "H" then return end
    if side ~= Side() then
        GK.PublicOtherSide(who)                 -- rule 8.6
        return
    end
    if Int(f[5], 0, 2 ^ 31) ~= s.round then return end   -- another round's: from before the 1st, or a clock off
    if s.bad[who] or (GK.PublicBoundBroken and GK.PublicBoundBroken(who)) then return end
    -- the zones: each once and well made, at most MAX_ZONES and nothing after the last. One the map doesn't have (a
    -- newer version's) counts in the whole but is not kept.
    local x, seen, sum, n = {}, {}, 0, 0
    local i = FIRST_ZONE
    while f[i] ~= nil do
        n = n + 1
        if n > MAX_ZONES then return end
        local id, c = f[i]:match("^(%d+),(%d+)$")
        id, c = Int(id, 1, 1e6), Int(c, 1, MAX_COUNT)
        if not (id and c) or seen[id] then return end
        seen[id] = true
        sum = sum + c
        if GK.WarIsZone(id) then x[id] = c end
        i = i + 1
    end
    for j = i + 1, LAST_FIELD do
        if f[j] ~= nil then return end
    end
    if n == 0 then return end
    local now, r = time(), s.w[who]
    if r then
        if sum < (r.sum or 0) then return Lie(s, who) end              -- the whole never goes down in a round
        for id, c in pairs(x) do
            local e = s.z[id] and s.z[id][who]
            if e and c < e.n then return Lie(s, who) end              -- nor a zone's
        end
    end
    local hours = math.max(0, now - (r and r.t0 or GK.RoundStart())) / 3600
    if sum - (r and r.b or 0) > GROW * (hours + 1) then return Lie(s, who) end
    s.w[who] = { t0 = r and r.t0 or now, b = r and r.b or sum, sum = sum, t = now,
        c = GK.ValidClass(f[4]) or (r and r.c) }
    local gone = {}
    for id, c in pairs(x) do
        local zt = s.z[id] or {}
        s.z[id] = zt
        local e = zt[who]
        zt[who] = { n = c, f = e and e.f or now }
        local out = Trim(zt)
        if out then gone[out] = true end
    end
    gone[who] = true
    for w in pairs(gone) do
        if not Listed(s, w) and not (s.w[w] and s.w[w].mine) then s.w[w] = nil end
    end
    LIB.Fire("GK_WAR_PUBLIC")
end

GK.OnPublic("M", OnZones)

-- ---------------------------------------------------------------------------
-- For the War Map (UI/WarMap.lua)
-- ---------------------------------------------------------------------------
--- Who holds each zone this round (rule 9.1), in GK.WarGuild's shape: { [zone] = { by = { [who] = kills and assists },
--- first = { [who] = when they were first there }, dby = {}, own = who holds it } }, you as GK.WAR_YOU from your own
--- fights. Not the players you hid (rule 5.5), nor any who broke a bound, nor this character's own row: yours is live.
--- The made-up players of /grudge debug warmap instead while they are on.
function GK.WarPublic()
    local out = {}
    local function Add(who, id, n, f)
        local t = out[id]
        if not t then
            t = { by = {}, dby = {}, first = {} }
            out[id] = t
        end
        t.by[who], t.first[who] = n, tonumber(f) or math.huge
    end
    if GK.warFakePublic then
        for who, e in pairs(GK.warFakePublic) do
            for id, n in pairs(e.z) do Add(who, id, n, e.f) end
        end
    else
        local s = Active() and Store()
        local me = LIB.Me()
        for id, zt in pairs(s and s.z or {}) do
            if GK.WarIsZone(id) then
                for who, e in pairs(zt) do
                    if who ~= me and not GK.PublicHidden(who) and not GK.PublicBoundBroken(who) then Add(who, id, e.n, e.f) end
                end
            end
        end
    end
    for id, z in pairs(GK.WarTotals(GK.WarFights())) do
        if (z.wk or 0) > 0 and GK.WarIsZone(id) then Add(GK.WAR_YOU, id, z.wk, z.f) end
    end
    return GK.WarCrown(out)
end

--- A player's class as they said it with their count, or nil.
function GK.PublicWarClass(who)
    if GK.warFakePublic then return GK.warFakePublic[who] and GK.warFakePublic[who].c end
    local s = Store()
    local r = s and s.w[who]
    return r and r.c or nil
end

-- ---------------------------------------------------------------------------
-- When
-- ---------------------------------------------------------------------------
-- 60 s after the channel lets us in, ours goes if its hour has gone; and every minute after, the same.
LIB.Listen("GK_PUBLIC_JOINED", function()
    C_Timer.After(AFTER_JOIN, function() GK.PublicWarSay() end)
end)

LIB.On("PLAYER_LOGIN", function()
    C_Timer.NewTicker(LOOK, function() GK.PublicWarSay() end)
end)
