-- Grudgekeeper - the guild: leaderboard, kill orders, who is wanted, the feed.
-- Everyone sends only their OWN things: their score, their kills and deaths, the orders they posted,
-- the orders they fulfilled. Nobody can change another player's score or order. An order's
-- poster has the last word on it, and a guildie who was offline hears the poster's version next time.
-- Messages, fields separated by ';' (every text field goes through GK.Clean on the way in). A field
-- added later goes on the END, so an older client reads what it knows and ignores the rest:
--   B;1;points;kills;deaths;level;class;weekPoints;weekKills;weekDeaths;weekId;streak;bestStreak;
--       ordersDone;bountyWon;nemesis;nemesisTimes;race;sex;assists;weekAssists;parts;version
--                                                              my score, my profile's numbers, and
--                                                              my race (file token) and sex (2 or 3),
--                                                              for my portrait in the ledger; parts:
--                                                              what each of my PCs made of the score
--                                                              ("One character, more than one PC");
--                                                              version: my Grudgekeeper's, as in Q
--   Q;1;since;version                                          tell me everything (at login); since: when I was
--                                                              last online, for what I missed (G, V); version:
--                                                              my Grudgekeeper's, a release's (1.13.1) or none,
--                                                              so a guildie on an older one hears of it
--   K;1;name;class;race;level;zone;points;avenged;times;raceFile;sex;spree
--                                                              I killed someone (avenging a guildie;
--                                                              times: how often I have, in all; raceFile
--                                                              and sex: the target's, for their race's face;
--                                                              spree: my kills in a row (GK.CountsInStreak), with
--                                                              this one, so a guildie sees a milestone)
--   D;1;name;class;race;level;zone;times;raceFile;sex          someone killed me (times in all; raceFile
--                                                              and sex: the killer's, for their race's face)
--   H;1;name;class;race;level;zone;points                      I helped a groupmate kill someone
--                                                              (the news only: the kill is theirs)
--   C;1;id;name;class;race;level;guid;reward;created;expires;state;doneBy;note;auto;raceFile;sex;killedAt;onSight
--                                                              an order of mine, as it stands (auto:
--                                                              r or c when my death posted it, below;
--                                                              raceFile and sex: the target's, for their
--                                                              race's face; killedAt: when doneBy got
--                                                              them, if anyone told me, for the Done views;
--                                                              onSight: 1 for Kill on sight, 2 for one up
--                                                              again after a kill, GK.StandAgain)
--   (A;1;poster;id;on, I took or dropped an order: retired 2026-11-07. Nobody takes an order any more -
--   "hey, we put out an order, kill this one" is the whole of it, the owner. What older clients send is
--   ignored.)
--   F;1;poster;id;zone;helpers;killedAt                        I fulfilled an order (killedAt: when, so a
--                                                              guildie who hears it later sees when)
--   O;1;poster;<C's fields from id on>                         a guildie's order, passed on while
--                                                              they are away (answering a Q)
--   P;1;poster;id;backer;copper                                a guildie's share of an open order's
--                                                              pot, passed on likewise
--   R;1;guildie;<B's fields from points on to sex>;heard;assists;weekAssists;parts
--                                                              a guildie's board row, passed on
--                                                              likewise, and when I last heard them
--                                                              (B's later fields go after heard); the
--                                                              row of whoever asked goes back to them
--   S;1;poster;id;zone;level;map;x;y                           I saw an order's target, standing here
--                                                              (x and y in thousandths of the map)
--   T;1;poster;id;copper                                       my share of an order's pot is this (0: I
--                                                              took it out). With my open and withdrawn
--                                                              orders' C also a little after my own login
--                                                              (SayOwnAtLogin)
--   U;1;name                                                   forget my kills, deaths and news about
--                                                              this player (a grudge that was wrong)
--   Y;1;poster;id                                              I paid my share of a fulfilled order
--   I;1;poster;id;payer;state                                  what came to me, a hunter of that order, from
--                                                              one who owes me: r received, n not received
--                                                              (the debts, #18)
--   G;1;kind;name;class;race;level;zone;t;guild;times;points  a kill (K) or death (D) of mine said again to a
--                                                              guildie who was away (answering a Q, and at my
--                                                              own login): when it was, the enemy's guild, my
--                                                              count with them
--   V;1;name;class;race;level;guild;kills;deaths               my count against one of the guild on watch
--                                                              (with the G), for the versus page
-- Order states: o open, d fulfilled (a bounty may be owed), p paid, x withdrawn, e expired.
-- The pot: the poster's own reward, plus what anyone else puts in (T). Each backer owns their share,
-- owes it to whoever fulfils the order, and says when they paid it (Y); the poster's own part is
-- paid with the order's state (p), as before the pot existed.
-- Worst case a guild can make us keep: 1000 open orders (10 per poster), 400 closed ones of others and 500 we
-- got, the keys of 2000 let go (Trim), 1200 board rows (6 parts each), 2000 names heard talking (GK.GuildOnline),
-- 200 wanted (50 guildies each), 200 slain (enemies the guild has killed, 20 killers each), 200 tormentors
-- (enemies and their count of us killed, Core.lua), 500 guildies' last sprees (in memory only), 80 feed
-- lines and 20 backers per order (a share passed on, P, counts against the same 20) with the names of 20 more
-- who took theirs out (TookOut), and 20 fights against the guild on watch, kept as they leave the feed's 80
-- (KeepFight). Every sender is also held to LibForever's 30 messages / 10 s, and to 20 lines said again (G) and 30
-- counts (V) a quarter of an hour (Allowed), from at most 500 senders at once.
-- GK alone: this file is at Lua's limit of 200 locals, and the addon's name is never used here
local GK = select(2, ...)
local LIB = GK.Lib or LibStub("LibForever-1.0")      -- names by themselves (Core.lua, GK.Lib)

local PREFIX = "Grudgekeeper"
GK.PREFIX = PREFIX
local PROTO = 1
-- 15 since 1.17.4, ten before (the owner, 2026-12-15: "øk antall orders hver kan legge ut til 15"), as an order with
-- gold on it no longer runs out. A client from before keeps a poster's first ten it hears (ApplyOrder there).
local MAX_OPEN_PER_POSTER = 15
-- Open orders are counted by themselves: at 149 open a guild's closed ones were all dropped, the player's own
-- unpaid ones with them (a guild of 700 simulated, 2026-11-22). Ours are never let go to make room.
local MAX_OPEN, MAX_CLOSED, MAX_HUNTED, MAX_SHUT = 1000, 400, 500, 2000
local MAX_BOARD = 1200                   -- a guild's thousand members, and some who have left
local MAX_SPREES = 500
local MAX_WANTED = 200
local MAX_SLAIN = 200
local MAX_SLAYERS = 20
-- Twice the forty it was: a kill is a line for its blow and one for each who helped, shown as one
-- (Window.lua, KillGroups), so forty lines kept could be ten on the page.
local MAX_FEED = 80
local MAX_FIGHTS = 20          -- against the guild on watch, kept as they leave the feed (KeepFight)
local MAX_VICTIMS = 50
local MAX_BACKERS = 20
local MAX_REWARD = 1000 * 10000          -- 1000 gold, in copper
-- How long an order with no gold on it runs. One with gold stays up until its target dies (GK.Sweep; the owner,
-- 2026-12-15: "uten penger, la de fade bort. med penger, stå til de er drept"). One posted Kill on sight never runs out,
-- and goes up again after a kill (GK.StandAgain, #122).
local ORDER_DAYS = 7
-- Orders that post themselves (the user, 2026-11-04: on by default). When an enemy has killed three
-- of us in two hours - a rampage - or one of us three times in half an hour - camping a corpse - the
-- death that makes it three posts a kill order from the victim's own client, in their name: no gold,
-- for three days, and only when nobody has an order on them and they had no automatic one today.
-- The victim's client, because every client hears the deaths and only one must act on them.
local AUTO_DAYS = 3
local RAMPAGE_FOR, RAMPAGE_VICTIMS = 2 * 3600, 3
local CAMP_FOR, CAMP_DEATHS = 30 * 60, 3
local RECENT_PAIRS = 10                  -- deaths kept per enemy for the rules above, at most
local KEEP_CLOSED = 14 * GK.DAY          -- withdrawn, expired and paid orders, then gone
local KEEP_OWED = 30 * GK.DAY            -- a fulfilled order still owed stays this long
-- A part owed this long with no word of paying stops its payer's new orders, on every client that heard the
-- order got (choice 11, the owner and Daniel, 2026-11-29; #18). Disputes are kept to be read by hand.
local OWED_LOCK = 3 * GK.DAY
local MAX_DISPUTES, KEEP_DISPUTES = 200, 30 * GK.DAY
local LATELY = GK.DAY                    -- an order somebody got stays in sight this long (GK.FulfilledLately)
local BOARD_STALE = 60 * GK.DAY          -- a guildie not heard from in this long leaves the board
local STATES = { o = 0, d = 1, p = 2, x = 2, e = 2 }   -- an order only ever moves forward

-- ---------------------------------------------------------------------------
-- The wire
-- ---------------------------------------------------------------------------
-- One table for the fields of every message, refilled each time: a login brings hundreds of messages
-- and no handler keeps the table, only the values it copies out. Fields a longer message left behind
-- are cleared, so a short message can never read another's tail.
local fields, fieldCount = {}, 0
local function Split(text)
    local n, start = 0, 1
    while n < 24 do
        local i = text:find(";", start, true)
        n = n + 1
        if not i then
            fields[n] = text:sub(start)
            break
        end
        fields[n] = text:sub(start, i - 1)
        start = i + 1
    end
    for j = n + 1, fieldCount do fields[j] = nil end
    fieldCount = n
    return fields
end

--- Fields joined with ';'. nil travels as an empty field.
local function Msg(...)
    local parts = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        parts[i] = v == nil and "" or tostring(v)
    end
    return table.concat(parts, ";")
end

-- The race file token and sex to send for a player, so a client that never saw them can still draw
-- their face. LookOf takes the ones the caller already has when both are set, because they are fresher.
local function LookOf(key, rf, sx)
    if rf and sx then return rf, sx end
    local face = GK.FaceOf(key)
    return face.rf, face.sx
end

local function Send(text)
    -- The test panel (Debug.lua) is open: what its buttons do stays on this client.
    if GK.testMode or not IsInGuild() then return false end
    return LIB.Send(PREFIX, text, "GUILD")
end

--- A zone as it may be sent: none outside Normal (GK.SharesPlace).
local function Place(zone)
    if GK.SharesPlace() then return zone end
    return nil
end

-- The War Map's Guild view, its parts in one table: this file is at Lua's limit of 200 locals.
local War = {}

--- The War Map's zone of a fight here (Core/WarRecord.lua), as it may be sent: none outside Normal, as its zone. By the
--- map we stand on for a kill or an assist (spot), by the zone's name for a death: by then we may have released.
function War.ZoneHere(zone, spot)
    if not (Place(zone) and GK.WarZoneOf) then return nil end
    local m = spot and GK.WarSpot and GK.WarSpot() or nil
    return GK.WarZoneOf({ m = m, z = zone })
end

--- text with the War Map's zone after its last field, when there is one: older clients read no further than they know.
function War.With(text, id)
    if not id then return text end
    return text .. ";" .. id
end

--- Where we fulfilled an order, as it may be sent: never one fulfilled outside Normal, said again later on.
local function DonePlace(o)
    if o.doneHid then return nil end
    return Place(o.doneZone)
end

local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

local function Int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= math.floor(v) or v < lo or v > hi then return nil end
    return v
end

--- Is this line of the feed a fight against that guild: a kill of one of theirs, or a death to one?
local function IsFight(e, guild)
    return type(e) == "table" and (e.kind == "K" or e.kind == "D") and e.who ~= nil and e.n ~= nil
        and GK.SameGuild(GK.EnemyGuild(e.n), guild)
end

--- A line leaving the feed is kept if it is a fight against the guild on watch, the newest first: the feed
--- holds the last 80 of everything, and the versus page shows their latest fights (GK.LatestFights).
local function KeepFight(s, e)
    local guild = GK.WatchedGuild and GK.WatchedGuild()
    if not (guild and IsFight(e, guild)) then return end
    s.fights = s.fights or {}
    -- by its time: a line leaving the feed is as new as any kept, but one said again at a login (G) need not be
    local at = #s.fights + 1
    for i, x in ipairs(s.fights) do
        if (x.t or 0) <= (e.t or 0) then
            at = i
            break
        end
    end
    table.insert(s.fights, at, e)
    for i = #s.fights, MAX_FIGHTS + 1, -1 do s.fights[i] = nil end
end

local function AddFeed(e)
    local s = GK.Store()
    local feed = s.feed
    table.insert(feed, 1, e)
    for i = #feed, MAX_FEED + 1, -1 do
        KeepFight(s, feed[i])
        feed[i] = nil
    end
end

--- The latest fights against that guild, the newest first, at most `most`: what is still in the feed, then
--- what was kept as it left (KeepFight). { kind = "K" we killed them | "D" they killed us, who, n, c, l, z, t }.
function GK.LatestFights(guild, most)
    local s, out = GK.Store(), {}
    if not guild then return out end
    for _, list in ipairs({ s.feed, s.fights or {} }) do
        for _, e in ipairs(list) do
            if #out >= most then return out end
            if IsFight(e, guild) then out[#out + 1] = e end
        end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- One character, more than one PC
-- ---------------------------------------------------------------------------
-- A character's record lives in the saved file of the PC it was played on, and nothing moves it to
-- another. A guildie who logged in on a second PC started there from 0, and that PC's first B wrote 0
-- over their row on every board; back on the first PC, its B wrote the old score back, and what the
-- second PC made was gone (Happy Idiot, 2026-11-11). So each PC keeps its own part of the score under a
-- mark of its own (GK.ClaimPC), and a B names every part its sender knows of:
--   mark:u:points:kills:deaths:assists:weekId:weekPoints:weekKills:weekDeaths:weekAssists, joined by ','
-- u is 1 for a part that holds the score from before marks existed. A part only grows, so two copies of
-- one join by taking the larger of each number, and a row is the sum of its parts - on a guildie's board,
-- and in the player's own record when the guild passes their row back after they log in. Whichever PC
-- spoke last, the sum is the same.
-- A row from before marks has no parts, and stays what it is until its owner's next B with parts, which
-- takes its place. It is never added to them.
--   Until 1.7.1 it was: kept as a part "?" - "it may be another PC's whole score" - until the parts
--   holding a score from before marks (u) added up to as much. But a row without parts is also what a
--   Grudgekeeper from before marks keeps of a guildie who HAS them: their B's plain numbers, every part
--   in one. When that guildie's own "?" could not be covered, each of us who updated turned such a sum
--   into a bigger "?", handed it back to them (R), their record grew by it (GK.MergeMine), and their next
--   B told everyone - who keep the larger of two copies. Umulius Kjakabråten, one PC, 24 kills: on the
--   owner's board 22 + 16 = 38 at 13:04 on 2026-11-13 and 38 + 16 = 54 at 16:51, 46 of them "this week",
--   his own part 16 throughout ("følte kanskje 46 kills var litt mye"). The second "?" was the whole of
--   the first row to the number, with no assists - as only a Grudgekeeper before 1.4.0 stores a row.
--   Nothing on a client can tell the two kinds of old row apart, and a part only grows, so "?" is gone:
--   not made, not read from a B or an R, and taken out of what was saved (GK.RetireOldRows). What it
--   was for - one PC still on a Grudgekeeper before 1.4.0 - mends itself when that PC is updated: its
--   record gets a mark, and the two add up. u still goes out with our part, for the clients that read it.
local MAX_PARTS = 6                     -- a seventh PC is not heard of
local PART_NUMS = { "p", "k", "d", "a" }
local WEEK_NUMS = { "wp", "wk", "wd", "wa" }

--- Whether a part's points could be real: no kill is worth more than the best level, revenge, avenging and a kill
--- order together (Core.lua, GK.Points: 4 + 1 + 1 + 3), no assist more than that less the order and ASSIST_LESS
--- (4 + 1 + 1 - 1), the rules since 1.0; a part has always carried its assists (1.4.0 brought both). A part saying
--- more was made up, and one R of our own row could add 10 000 000 points to our record (the validation audit's
--- H1, 2026-11-28). The same for this week's numbers.
local function Possible(x)
    local top = 0
    for _, v in pairs(GK.POINTS) do top = math.max(top, v) end
    local most = top + GK.REVENGE_BONUS + GK.AVENGE_BONUS
    local kill, assist = most + GK.ORDER_BONUS, most - GK.ASSIST_LESS
    if x.p > kill * x.k + assist * (x.a or 0) then return false end
    return not x.w or (x.wp or 0) <= kill * (x.wk or 0) + assist * (x.wa or 0)
end

--- The parts a B or an R names, by mark; nil when it names none (an older client, or a row without). A part
--- with more points than its kills and assists could make is not read (Possible).
local function ReadParts(text)
    if type(text) ~= "string" or text == "" or #text > 500 then return nil end
    local out, n = {}, 0
    for token in text:gmatch("[^,]+") do
        local id, u, p, k, d, a, w, wp, wk, wd, wa = token:match(
            "^([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):([^:]*):([^:]*)$")
        -- a PC's mark, and nothing else: the part "?" a client before 1.7.2 may still name is not read
        local mark = id and id:match("^[0-9a-z][0-9a-z][0-9a-z][0-9a-z][0-9a-z][0-9a-z]$")
        if mark and not out[id] then
            local part = { u = (u == "1") or nil, p = Int(p, 0, 1e7), k = Int(k, 0, 1e6),
                d = Int(d, 0, 1e6), a = Int(a, 0, 1e6) or 0, w = Int(w, 0, 2 ^ 31) }
            if part.p and part.k and part.d then
                if part.w then
                    part.wp, part.wk = Int(wp, 0, 1e7) or 0, Int(wk, 0, 1e6) or 0
                    part.wd, part.wa = Int(wd, 0, 1e6) or 0, Int(wa, 0, 1e6) or 0
                end
                if Possible(part) then
                    out[id] = part
                    n = n + 1
                    if n >= MAX_PARTS then break end
                end
            end
        end
    end
    return n > 0 and out or nil
end

local function PartsText(parts)
    if not parts then return nil end
    local ids = {}
    for id in pairs(parts) do ids[#ids + 1] = id end
    table.sort(ids)
    local out = {}
    for i = 1, math.min(#ids, MAX_PARTS) do
        local x = parts[ids[i]]
        out[i] = table.concat({ ids[i], x.u and "1" or "", x.p or 0, x.k or 0, x.d or 0, x.a or 0, x.w or "",
            x.w and (x.wp or 0) or "", x.w and (x.wk or 0) or "", x.w and (x.wd or 0) or "",
            x.w and (x.wa or 0) or "" }, ":")
    end
    return #out > 0 and table.concat(out, ",") or nil
end

--- One part into a set of them: the larger of each number, this week's numbers from the latest week.
local function MergePart(set, id, x)
    local have = set[id]
    if not have then
        if Count(set) >= MAX_PARTS then return end
        have = {}
        set[id] = have
    end
    for _, f in ipairs(PART_NUMS) do have[f] = math.max(have[f] or 0, x[f] or 0) end
    have.u = have.u or x.u
    if x.w and (not have.w or x.w > have.w) then
        have.w = x.w
        for _, f in ipairs(WEEK_NUMS) do have[f] = x[f] or 0 end
    elseif x.w and x.w == have.w then
        for _, f in ipairs(WEEK_NUMS) do have[f] = math.max(have[f] or 0, x[f] or 0) end
    end
end

--- The sum of a set of parts; this week's numbers only from the parts made in week `wid`.
local function SumParts(set, wid)
    local s = { p = 0, k = 0, d = 0, a = 0, wp = 0, wk = 0, wd = 0, wa = 0 }
    for _, x in pairs(set) do
        for _, f in ipairs(PART_NUMS) do s[f] = s[f] + (x[f] or 0) end
        if wid and x.w == wid then
            for _, f in ipairs(WEEK_NUMS) do s[f] = s[f] + (x[f] or 0) end
        end
    end
    return s
end

--- A row's score is the sum of its parts.
local function Total(r)
    local s = SumParts(r.parts, r.wid)
    r.p, r.k, r.d, r.a = s.p, s.k, s.d, s.a
    if r.wid then r.wp, r.wk, r.wd, r.wa = s.wp, s.wk, s.wd, s.wa end
end

--- Our own part: the record less what the other PCs made. Every number in the record only grows, and the
--- record grew by exactly what each other part brought (GK.MergeMine), so none of these goes below 0.
local function OwnPart(c, w, others)
    local s = SumParts(others, w.id)
    local function Left(have, less) return math.max(0, (have or 0) - less) end
    return { u = c.u, p = Left(c.points, s.p), k = Left(c.kills, s.k), d = Left(c.deaths, s.d),
        a = Left(c.assists, s.a), w = w.id, wp = Left(w.p, s.wp), wk = Left(w.k, s.wk), wd = Left(w.d, s.wd),
        wa = Left(w.a, s.wa) }
end

--- Every part this PC knows of, its own among them, as a B says them.
function GK.MyPartsText()
    local c, w = GK.char, GK.Week()
    GK.ClaimPC(c)
    local all = { [c.pc] = OwnPart(c, w, c.parts) }
    for id, x in pairs(c.parts) do all[id] = x end
    return PartsText(all)
end

--- Our own row, passed back by a guildie (R, after we asked at login): the parts other PCs made join the
--- record, and the record grows by what they bring. Our own part we know better than anyone, so a part
--- under our own mark is never taken. Returns whether anything changed.
function GK.MergeMine(parts)
    local c, w = GK.char, GK.Week()
    GK.ClaimPC(c)
    local set = c.parts
    local before = SumParts(set, w.id)
    for id, x in pairs(parts) do
        if id ~= c.pc then MergePart(set, id, x) end
    end
    local after = SumParts(set, w.id)
    local changed = false
    for f, v in pairs(after) do
        if v ~= before[f] then changed = true end
    end
    if not changed then return false end
    c.points = c.points + after.p - before.p
    c.kills = c.kills + after.k - before.k
    c.deaths = c.deaths + after.d - before.d
    c.assists = (c.assists or 0) + after.a - before.a
    w.p, w.k = w.p + after.wp - before.wp, w.k + after.wk - before.wk
    w.d, w.a = w.d + after.wd - before.wd, (w.a or 0) + after.wa - before.wa
    return true
end

--- The part "?" taken out of what was saved, at login ("One character, more than one PC"): out of our own
--- record, which goes back to what this PC made and what the marked parts hold - the record less its
--- parts is exactly this PC's own, whatever "?" had grown to - and out of every row of every guild's
--- board, each the sum of its marked parts again. Returns whether our own record changed.
function GK.RetireOldRows()
    for _, g in pairs(GK.db.guilds) do
        for _, r in pairs(type(g.board) == "table" and g.board or {}) do
            if type(r.parts) == "table" and r.parts["?"] then
                r.parts["?"] = nil
                -- a row that had nothing else keeps its numbers until its owner's next B
                if next(r.parts) then Total(r) else r.parts = nil end
            end
        end
    end
    local c, w = GK.char, GK.Week()
    GK.ClaimPC(c)
    if not c.parts["?"] then return false end
    local own = OwnPart(c, w, c.parts)
    c.parts["?"] = nil
    local rest = SumParts(c.parts, w.id)
    c.points, c.kills, c.deaths, c.assists = own.p + rest.p, own.k + rest.k, own.d + rest.d, own.a + rest.a
    w.p, w.k, w.d, w.a = own.wp + rest.wp, own.wk + rest.wk, own.wd + rest.wd, own.wa + rest.wa
    return true
end

-- ---------------------------------------------------------------------------
-- Orders
-- ---------------------------------------------------------------------------
-- Finding the open orders on a player is asked at every enemy nameplate, mouseover, target and
-- tooltip. It used to walk every order and compare names one by one - two gsubs per open order per
-- nameplate, measured at ~340 bytes of garbage per enemy nameplate with 20 orders out, growing with
-- every order. Now an index of the OPEN orders, by GUID, by name and by first name, is rebuilt only
-- when an order changes (Touched), and a lookup is a few table reads. It matches exactly what
-- GK.SameName matches - the same name, or the same first name where one of the two has no surname -
-- and smoke_grudgekeeper.py checks the two agree on a few hundred random names.
local ordersVersion, indexVersion, indexStore = 0, -1, nil
local byGuid, byName, byFirst = {}, {}, {}
local NONE = {}                     -- the usual answer, shared: callers only ever read it

--- Any order was added, closed, changed hands or went: the index is rebuilt at the next lookup.
local function Touched() ordersVersion = ordersVersion + 1 end
function GK.OrdersVersion() return ordersVersion end

-- "Pølse Hans-Realm" -> "Pølse Hans", "Pølse". Cached, because the same few names are asked about
-- over and over; dropped wholesale when it grows, which a session of world PvP rarely makes it do.
local plainName, plainFirst, plainCount = {}, {}, 0
local function Plain(key)
    local name = plainName[key]
    if not name then
        if plainCount >= 500 then
            wipe(plainName)
            wipe(plainFirst)
            plainCount = 0
        end
        name = key:gsub("%-[^%-]*$", "")
        plainName[key], plainFirst[key] = name, name:match("^[^ ]+") or name    -- not %S: see GK.SameName
        plainCount = plainCount + 1
    end
    return name, plainFirst[key]
end

local function Put(t, k, o)
    local list = t[k]
    if not list then
        list = {}
        t[k] = list
    end
    list[#list + 1] = o
end

local function Reindex(store)
    wipe(byGuid)
    wipe(byName)
    wipe(byFirst)
    for _, o in pairs(store.orders) do
        if o.state == "o" then
            if o.guid then Put(byGuid, o.guid, o) end
            if type(o.n) == "string" then
                local name, first = Plain(o.n)
                Put(byName, name, o)
                if first ~= name then Put(byFirst, first, o) end
            end
        end
    end
    indexVersion, indexStore = ordersVersion, store
end

-- Open candidates into list, each once; list is made only when there is something to put in it.
local function Collect(list, candidates)
    if not candidates then return list end
    for i = 1, #candidates do
        local o = candidates[i]
        if o.state == "o" then
            if not list then
                list = { o }
            else
                local dup = false
                for j = 1, #list do
                    if list[j] == o then dup = true break end
                end
                if not dup then list[#list + 1] = o end
            end
        end
    end
    return list
end

local function BiggerPot(a, b) return GK.Pot(a) > GK.Pot(b) end

--- Every open order on this player (by GUID, else by name), the biggest bounty first. The list is
--- for reading only: with no order on them it is one shared empty table.
function GK.OrdersOn(key, guid)
    local store = GK.Store()
    if indexVersion ~= ordersVersion or indexStore ~= store then Reindex(store) end
    local list
    if guid then list = Collect(list, byGuid[guid]) end
    if type(key) == "string" then
        local name, first = Plain(key)
        list = Collect(list, byName[name])
        if first ~= name then
            list = Collect(list, byName[first])      -- an order written with the first name alone
        else
            list = Collect(list, byFirst[first])     -- a first name alone: an order with any surname
        end
    end
    if not list then return NONE end
    if #list > 1 then table.sort(list, BiggerPot) end
    return list
end

-- The biggest open order among candidates, better than best so far.
local function Best(best, candidates)
    if not candidates then return best end
    for i = 1, #candidates do
        local o = candidates[i]
        if o.state == "o" and o ~= best and (not best or GK.Pot(o) > GK.Pot(best)) then best = o end
    end
    return best
end

--- The one open order on this player with the biggest bounty, or nil - what OrdersOn()[1] would be,
--- without making a list: this is the one every nameplate, mouseover and tooltip asks.
function GK.OrderOn(key, guid)
    local store = GK.Store()
    if indexVersion ~= ordersVersion or indexStore ~= store then Reindex(store) end
    local best
    if guid then best = Best(best, byGuid[guid]) end
    if type(key) == "string" then
        local name, first = Plain(key)
        best = Best(best, byName[name])
        if first ~= name then best = Best(best, byName[first]) else best = Best(best, byFirst[first]) end
    end
    return best
end

--- The whole bounty on an order: the poster's reward and every backer's share. Also how many backers.
function GK.Pot(o)
    local total, backers = o.reward or 0, 0
    if o.pot then
        for _, copper in pairs(o.pot) do
            total, backers = total + copper, backers + 1
        end
    end
    return total, backers
end

--- When an order runs out, as a message says it. One with gold on it never does on this version, nor one posted Kill
--- on sight, so it goes out two weeks on, the most a client from before 1.17.4 keeps off the wire (ApplyOrder), and
--- its poster says it again at every login and every ask (SayOwn): such a client keeps it while its poster is around.
function GK.WireExp(o)
    if o.state == "o" and (o.onSight or GK.Pot(o) > 0) then return math.max(o.exp or 0, time() + 14 * GK.DAY) end
    return o.exp
end

--- Kill on sight (#122) as the order's message says it: 1, or 2 for one up again after a kill (GK.StandAgain), which
--- a guildmate takes in without a line in the news or a letter; nothing for any other order.
function GK.OnSightField(o)
    if not o.onSight then return nil end
    return o.upAgain and "2" or "1"
end

--- Open orders, biggest bounty first. Each pot is added up once, not at every comparison of the sort.
function GK.OpenOrders()
    local list, pots = {}, {}
    for _, o in pairs(GK.Store().orders) do
        if o.state == "o" then
            list[#list + 1] = o
            pots[o] = GK.Pot(o)
        end
    end
    table.sort(list, function(a, b)
        if pots[a] ~= pots[b] then return pots[a] > pots[b] end
        return (a.t or 0) > (b.t or 0)
    end)
    return list
end

--- For the hitlist: the open ones as above, then the closed ones, latest first.
function GK.AllOrders()
    local list = GK.OpenOrders()
    local closed = {}
    for _, o in pairs(GK.Store().orders) do
        if o.state ~= "o" then closed[#closed + 1] = o end
    end
    table.sort(closed, function(a, b) return (a.doneAt or a.exp or a.t or 0) > (b.doneAt or b.exp or b.t or 0) end)
    for _, o in ipairs(closed) do list[#list + 1] = o end
    return list
end

--- The orders somebody got in the last day, the latest first, at most max of them. For the guildie who
--- was not there: a fulfilled order left the list of open ones for the closed ones folded under it, and
--- unless its hunter told guild chat, a line in the news was all anyone else saw of it ("noen drepte en på
--- kill order nå. men det er ikke egentlig mulig for meg, som ikke var med, å egentlig se det", the owner,
--- 2026-11-14). The day counts from when the kill was made (GK.KilledAt): killedAt if anyone told us, else doneAt,
--- which is the kill's time if we heard its F, or when we heard the order was closed if we did not (o.late,
--- ApplyOrder). So a kill from last week heard today is not news of today, and Done lists and orders it by when it
--- happened (Daniel, 2026-12-01). within: seconds back in place of the day, for the ledger's Done (Window.lua),
--- which goes back a week.
function GK.FulfilledLately(max, within)
    local list, now = {}, time()
    for _, o in pairs(GK.Store().orders) do
        if (o.state == "d" or o.state == "p") and o.doneBy and now - (GK.KilledAt(o) or 0) < (within or LATELY) then
            list[#list + 1] = o
        end
    end
    table.sort(list, function(a, b)
        local at, bt = GK.KilledAt(a) or 0, GK.KilledAt(b) or 0
        if at ~= bt then return at > bt end
        return a.key < b.key
    end)
    for i = #list, (max or #list) + 1, -1 do list[i] = nil end
    return list
end

-- ---------------------------------------------------------------------------
-- The bounty, shared: everyone who got the target - the killing blow and the guildies with them
-- (GroupHelpers, below) - gets an equal part of every gold piece in the pot ("samarbeider folk i samme
-- guild så fortjener de begge delt reward", the owner, 2026-11-09). Each who put gold in pays each hunter
-- their part straight, so nobody lays out for anyone; what doesn't divide goes to the killing blow. A
-- payment is kept per payer and hunter (o.paidTo), and said per hunter with Y. An older client knows only
-- the whole: a backer's o.paid, the poster's state "p" - both still mean everything is paid.
-- ---------------------------------------------------------------------------
--- Who got an order's target: the killing blow first, then who was with them. {} while it is open.
function GK.Hunters(o)
    if not o.doneBy then return {} end
    local out, have = { o.doneBy }, { [o.doneBy] = true }
    for _, k in ipairs(o.helpers or {}) do
        if not have[k] then
            have[k] = true
            out[#out + 1] = k
        end
    end
    return out
end

--- A hunter's part of an amount: an equal share, the killing blow taking what doesn't divide. 0 for anyone
--- who didn't get them.
function GK.Part(o, amount, hunter)
    local hunters = GK.Hunters(o)
    local n = #hunters
    if n == 0 or (amount or 0) <= 0 then return 0 end
    local each = math.floor(amount / n)
    for i, h in ipairs(hunters) do
        if h == hunter then return i == 1 and (amount - each * (n - 1)) or each end
    end
    return 0
end

--- What a payer put into an order: the poster their reward, a backer their share.
local function Given(o, payer)
    if payer == o.by then return o.reward or 0 end
    return o.pot and o.pot[payer] or 0
end

--- Whether a payer has paid a hunter their part: per hunter, or the whole as an older client marks it.
function GK.IsPaid(o, payer, hunter)
    if payer == o.by and o.state == "p" then return true end
    if o.paid and o.paid[payer] then return true end
    return o.paidTo ~= nil and o.paidTo[payer] ~= nil and o.paidTo[payer][hunter] == true
end

--- Whether a payer has paid every hunter but themselves.
local function AllPaid(o, payer)
    for _, h in ipairs(GK.Hunters(o)) do
        if h ~= payer and not GK.IsPaid(o, payer, h) then return false end
    end
    return true
end

--- When we first heard a payer say they paid (o.paidAt is the poster's whole, a number since before this).
local function SaidPaid(o, payer)
    o.saidPaid = o.saidPaid or {}
    o.saidPaid[payer] = o.saidPaid[payer] or time()
end

local function MarkPaidTo(o, payer, hunter)
    o.paidTo = o.paidTo or {}
    o.paidTo[payer] = o.paidTo[payer] or {}
    o.paidTo[payer][hunter] = true
    SaidPaid(o, payer)
end

-- ---------------------------------------------------------------------------
-- The hunter's word (#18): what came to a hunter from each who owes them, r received or n not received (I). Y is
-- the payer's word about themselves, and only the two of them saw the money, so every client decides from both:
-- no Y after three days and no "received" stops the payer's new orders; Y with "not received" is a dispute, kept
-- and never acted on (Daniel's table on #15, and the owner's notes, 2026-11-29).
-- ---------------------------------------------------------------------------
--- What a hunter said came from a payer of o: "r", "n", or nil for nothing yet.
function GK.GotWord(o, payer, hunter)
    local w = o.got and o.got[payer] and o.got[payer][hunter]
    return w and w.s or nil
end

--- Keep a hunter's word. "Received" is never undone by a later "not received". True when it changed.
local function SetGot(o, payer, hunter, s)
    o.got = o.got or {}
    o.got[payer] = o.got[payer] or {}
    local w = o.got[payer][hunter]
    if w and (w.s == s or w.s == "r") then return false end
    o.got[payer][hunter] = { s = s, t = time() }
    return true
end

--- A dispute: the payer said paid and the hunter not received. In the account's own saved table, never sent and
--- never shown (Daniel: for reading by hand later), the oldest let go at MAX_DISPUTES.
local function NoteDispute(o, payer, hunter)
    if not (GK.db and GK.IsPaid(o, payer, hunter) and GK.GotWord(o, payer, hunter) == "n") then return end
    GK.db.disputes = GK.db.disputes or {}
    local d, key = GK.db.disputes, o.key .. "|" .. payer .. "|" .. hunter
    if d[key] then return end
    local n, oldest, oldestAt = 0, nil, math.huge
    for k, v in pairs(d) do
        n = n + 1
        if (v.at or 0) < oldestAt then oldest, oldestAt = k, v.at or 0 end
    end
    if n >= MAX_DISPUTES and oldest then d[oldest] = nil end
    local w = o.got[payer][hunter]
    d[key] = { at = time(), order = o.key, target = o.n, payer = payer, hunter = hunter,
        share = GK.Part(o, Given(o, payer), hunter), paidSaid = o.saidPaid and o.saidPaid[payer] or o.paidAt,
        notSaid = w and w.t, guild = GK.char and GK.char.guild }
end

--- The hunter said received after all: the dispute ends, and says how.
local function EndDispute(o, payer, hunter)
    local d = GK.db and GK.db.disputes and GK.db.disputes[o.key .. "|" .. payer .. "|" .. hunter]
    if d and not d.ended then d.ended, d.endedAt = "received", time() end
end

--- What a hunter has coming from an order: their part of everyone else's gold (their own stays theirs).
function GK.DueTo(o, hunter)
    local due = 0
    if o.by ~= hunter then due = due + GK.Part(o, o.reward or 0, hunter) end
    for who, copper in pairs(o.pot or {}) do
        if who ~= hunter then due = due + GK.Part(o, copper, hunter) end
    end
    return due
end

--- What I owe for orders others got: my reward on orders I posted and my share on orders I backed, a
--- part to each hunter but me. { { o = order, share = copper, to = hunter } }, the oldest first.
function GK.Owed()
    local me, list = LIB.Me(), {}
    for _, o in pairs(GK.Store().orders) do
        if o.doneBy and (o.state == "d" or o.state == "p") then
            local function Owe(amount)
                if amount <= 0 then return end
                for _, h in ipairs(GK.Hunters(o)) do
                    if h ~= me and not GK.IsPaid(o, me, h) then
                        local part = GK.Part(o, amount, h)
                        if part > 0 then list[#list + 1] = { o = o, share = part, to = h } end
                    end
                end
            end
            if o.by == me then Owe(o.reward or 0) end
            local mine = o.pot and o.pot[me]
            if mine and o.by ~= me then Owe(mine) end
        end
    end
    table.sort(list, function(a, b)
        if (a.o.doneAt or 0) ~= (b.o.doneAt or 0) then return (a.o.doneAt or 0) < (b.o.doneAt or 0) end
        return a.to < b.to
    end)
    return list
end

--- What others owe me for orders I got: { { o = order, share = copper, from = payer } }, the oldest first. A
--- part I have said came (I r) is owed no more; one its payer says is paid still is, until it came.
function GK.OwedToMe()
    local me, list = LIB.Me(), {}
    for _, o in pairs(GK.Store().orders) do
        if o.doneBy and (o.state == "d" or o.state == "p") then
            local function Due(payer, amount)
                if payer == me or (amount or 0) <= 0 then return end
                local part = GK.Part(o, amount, me)
                if part > 0 and GK.GotWord(o, payer, me) ~= "r" then
                    list[#list + 1] = { o = o, share = part, from = payer }
                end
            end
            Due(o.by, o.reward)
            for who, copper in pairs(o.pot or {}) do
                if who ~= o.by then Due(who, copper) end
            end
        end
    end
    table.sort(list, function(a, b)
        if (a.o.doneAt or 0) ~= (b.o.doneAt or 0) then return (a.o.doneAt or 0) < (b.o.doneAt or 0) end
        return a.from < b.from
    end)
    return list
end

--- A payer's parts that lock them: owed past OWED_LOCK with no Y from them and no "received" from the hunter.
--- Only what this client heard: an order it never heard got locks nobody. { { o, share, to } }, empty when free.
function GK.Unpaid(payer, now)
    now = now or time()
    local list = {}
    for _, o in pairs(GK.Store().orders) do
        if o.state == "d" and o.doneBy and now - (o.doneAt or now) > OWED_LOCK then
            local given = Given(o, payer)
            if given > 0 then
                for _, h in ipairs(GK.Hunters(o)) do
                    local part = h ~= payer and GK.Part(o, given, h) or 0
                    if part > 0 and not GK.IsPaid(o, payer, h) and GK.GotWord(o, payer, h) ~= "r" then
                        list[#list + 1] = { o = o, share = part, to = h }
                    end
                end
            end
        end
    end
    return list
end

--- Say, as a hunter of o, what came from one who owes me: "r" received or "n" not received.
function GK.SayGot(o, payer, s)
    local me = LIB.Me()
    if not me or (s ~= "r" and s ~= "n") or GK.Part(o, Given(o, payer), me) <= 0 then return end
    if not SetGot(o, payer, me, s) then return end
    Send(Msg("I", PROTO, o.by, o.id, payer, s))
    if s == "n" then NoteDispute(o, payer, me) else EndDispute(o, payer, me) end
    GK.Changed()
end

local function SameName(a, b)
    return type(a) == "string" and type(b) == "string" and GK.SameName(GK.Lower(a), GK.Lower(b))
end

--- Money a player gave me, by mail or in a trade (Mail.lua): it settles what they owe me, oldest first, and each
--- part it covers is said received. What falls short of a whole part counts toward it (GK.char.gotCredit), as on
--- the payer's side (GK.GaveMoney).
function GK.GotMoney(from, copper)
    copper = math.floor(tonumber(copper) or 0)
    if type(from) ~= "string" or from == "" or copper <= 0 or not GK.char then return end
    local parts = {}
    for _, e in ipairs(GK.OwedToMe()) do
        if SameName(e.from, from) then parts[#parts + 1] = e end
    end
    if #parts == 0 then return end
    local key = parts[1].from
    GK.char.gotCredit = GK.char.gotCredit or {}
    local have = (GK.char.gotCredit[key] or 0) + copper
    local i = 1
    while parts[i] and have >= parts[i].share do
        have = have - parts[i].share
        GK.SayGot(parts[i].o, parts[i].from, "r")
        i = i + 1
    end
    GK.char.gotCredit[key] = (parts[i] and have > 0) and have or nil
end

--- The mailbox read, a day or more after a payer said they paid, with nothing from them waiting in it and nothing
--- come from them before (Mail.lua): not received. waiting(name) is true while a letter with money from that
--- name is in the inbox. A day, since mail between accounts may take a while (the owner's notes on #15).
function GK.InboxRead(waiting, now)
    now = now or time()
    local me = LIB.Me()
    for _, e in ipairs(GK.OwedToMe()) do
        local said = (e.o.saidPaid and e.o.saidPaid[e.from]) or (e.from == e.o.by and e.o.paidAt)
        if GK.IsPaid(e.o, e.from, me) and said and now - said >= GK.DAY and not GK.GotWord(e.o, e.from, me)
            and not waiting(e.from) then
            GK.SayGot(e.o, e.from, "n")
        end
    end
end

--- My part of a fulfilled order is paid: to one hunter (to), or to every hunter. Each said with Y; all paid,
--- the whole is marked as every client knows it - the poster's order "p", a backer's o.paid.
function GK.PayShare(o, to)
    local me = LIB.Me()
    if Given(o, me) <= 0 or not o.doneBy then return end
    for _, h in ipairs(to and { to } or GK.Hunters(o)) do
        if h ~= me and not GK.IsPaid(o, me, h) then
            MarkPaidTo(o, me, h)
            Send(Msg("Y", PROTO, o.by, o.id, h))
        end
    end
    if AllPaid(o, me) then
        if o.by == me then
            GK.MarkPaid(o)
        else
            o.paid = o.paid or {}
            o.paid[me] = true
        end
    end
    GK.Changed()
end

--- Who took their share out of o's pot, kept with it: an empty place in the pot looks like never having backed
--- it, so a backer could not say it again, and a guildie's old copy (P) put the share back (2026-11-22). At most
--- as many as a pot has backers.
local function TookOut(o, who)
    o.tookOut = o.tookOut or {}
    if Count(o.tookOut) < MAX_BACKERS then o.tookOut[who] = true end
end

--- Put my share into an order's pot (0 takes it out again). Only while the order is open.
function GK.Contribute(o, copper)
    local me = LIB.Me()
    if not me or o.state ~= "o" or o.by == me then return end
    copper = math.max(0, math.min(math.floor(tonumber(copper) or 0), MAX_REWARD))
    o.pot = o.pot or {}
    if copper == 0 and o.pot[me] then TookOut(o, me) end
    o.pot[me] = copper > 0 and copper or nil
    Send(Msg("T", PROTO, o.by, o.id, copper))
    AddFeed({ t = time(), who = me, kind = "T", n = o.n, c = o.c, l = o.l, p = copper })
    GK.Changed()
end

--- When a fulfilled order's target was got, as F, C or O says it (killedAt): never before the order was posted, nor
--- after we heard it was got. Only for what the Done views say ("someone logging on should see 'fulfilled 3 days
--- ago'", Daniel, 2026-11-29): doneAt stays when we heard, since the debt lock counts from it and a guildie's
--- word on the time must not start a lock early.
local function ReadKilled(v, o)
    local t = Int(v, 1, 2 ^ 31)
    if not t or not (o.state == "d" or o.state == "p") or not o.doneBy then return nil end
    -- When we heard is the last word: a poster whose clock runs ahead can lift o.t past it.
    return math.min(math.max(t, o.t or 0), o.doneAt or time())
end

--- When an order's target was got, for the Done views: the kill's own time where anyone told us, else when we heard.
function GK.KilledAt(o) return o.killedAt or o.doneAt end

local function OrderText(o)
    local rf, sx = LookOf(o.n)
    return Msg("C", PROTO, o.id, o.n, o.c, o.r, o.l, o.guid, o.reward, o.t, GK.WireExp(o), o.state, o.doneBy, o.note, o.auto,
        rf, sx, o.killedAt, GK.OnSightField(o))
end

local function SendOrder(o) Send(OrderText(o)) end

--- An order we posted or put gold in: what we owe is on it, so room is never made of it. Only we write either
--- (no relay is ours), so a peer can't grow these.
local function IsOurs(o, me)
    return o.by == me or (o.pot ~= nil and o.pot[me] ~= nil)
end

--- The keys of closed orders let go: an old copy of one doesn't bring it back as open (ApplyOrder).
local function Shut(store, key, at)
    local shut = store.shut or {}
    store.shut = shut
    shut[key] = at
    if Count(shut) <= MAX_SHUT then return end
    local oldest, oldKey
    for k, t in pairs(shut) do
        if not oldest or t < oldest then oldest, oldKey = t, k end
    end
    if oldKey then shut[oldKey] = nil end
end

--- The oldest past a tenth under the limit go, so the sort is not at every message.
local function Shed(store, list, most)
    if #list <= most then return end
    table.sort(list, function(a, b) return a.at < b.at end)
    for i = 1, #list - math.floor(most * 0.9) do
        store.orders[list[i].key] = nil
        Shut(store, list[i].key, list[i].at)
    end
    Touched()
end

-- Too many closed orders: those closed longest ago go. Others' and the ones we got each have their room - a
-- poster's word alone makes one ours to have got, so those are not kept without a limit.
local function Trim(store)
    if Count(store.orders) <= math.min(MAX_CLOSED, MAX_HUNTED) then return end
    local me = LIB.Me()
    local closed, hunted = {}, {}
    for key, o in pairs(store.orders) do
        if o.state ~= "o" and not IsOurs(o, me) then
            local list = o.doneBy == me and hunted or closed
            list[#list + 1] = { key = key, at = o.doneAt or o.exp or o.t or 0 }
        end
    end
    Shed(store, closed, MAX_CLOSED)
    Shed(store, hunted, MAX_HUNTED)
end

--- Room for one more open order of a guildie's: at MAX_OPEN the oldest with no gold in it goes, never ours.
--- False when every one has gold.
local function OpenRoom(store)
    local n, me, out, outAt = 0, LIB.Me(), nil, nil
    for key, o in pairs(store.orders) do
        if o.state == "o" then
            n = n + 1
            local free = (o.reward or 0) == 0 and not (o.pot and next(o.pot)) and not IsOurs(o, me)
            if free and (not outAt or (o.t or 0) < outAt) then out, outAt = key, o.t or 0 end
        end
    end
    if n < MAX_OPEN then return true end
    if not out then return false end
    store.orders[out] = nil
    Touched()
    return true
end

--- Write a kill order. t = { key, guid, c, r, l }, reward in copper. Posting again on the same target
--- changes the order you already have on them. auto: "r" or "c" for an order your death posted
--- (GK.AutoOrder) - it runs three days, not seven. Returns the order, or nil and why not.
GK.MAX_OPEN_PER_POSTER = MAX_OPEN_PER_POSTER

--- Your open orders, the oldest first: those a new one waits on when there are MAX_OPEN_PER_POSTER (Post.lua).
function GK.MyOpenOrders()
    local me, list = LIB.Me(), {}
    for _, o in pairs(GK.Store().orders) do
        if o.by == me and o.state == "o" then list[#list + 1] = o end
    end
    table.sort(list, function(a, b)
        if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) < (b.t or 0) end
        return a.key < b.key
    end)
    return list
end

-- ---------------------------------------------------------------------------
-- Leaving the guild: "leaver du guilden, fjernes guild orders, men vi kan lagre en sånn "backup" spilleren kan ha
-- til han blir med i ny guild. når han skal legge ut kan vi vise "dine tidligere orders"" (the owner, 2026-12-15).
-- A guildmate's client takes down the open orders of one who left, and their shares in the others' pots: nobody
-- would pay those now. The one who left keeps theirs, by target, to post again in their next guild (Pick.lua).
-- ---------------------------------------------------------------------------
--- Keep one of our open orders to post again, by its target: what it was on and our own gold on it, none of the
--- backers'. who: the poster, ours or one of this account's other characters (GK.db.alts) - a character of ours
--- still in that guild takes the order down when the one who left goes, and sweeps it two weeks on. At most fifteen
--- (MAX_OPEN_PER_POSTER), the one posted first going first. Not one a death posted with no gold: it ran out in three
--- days.
function GK.SaveEarlier(who, o)
    if not (GK.db and type(who) == "string" and type(o) == "table" and type(o.n) == "string") then return end
    if who ~= LIB.Me() and not (type(GK.db.alts) == "table" and GK.db.alts[who]) then return end
    if o.auto and (o.reward or 0) == 0 then return end
    GK.db.earlier = GK.db.earlier or {}
    local kept = GK.db.earlier[who] or {}
    GK.db.earlier[who] = kept
    kept[o.n] = { n = o.n, guid = o.guid, c = o.c, r = o.r, l = o.l, reward = o.reward or 0, note = o.note,
        onSight = o.onSight, at = o.t or time() }
    local n, oldest, oldestKey = 0, nil, nil
    for key, e in pairs(kept) do
        n = n + 1
        if not oldest or (e.at or 0) < oldest then oldest, oldestKey = e.at or 0, key end
    end
    if n > MAX_OPEN_PER_POSTER then kept[oldestKey] = nil end
end

--- Our earlier orders, the one posted last first: each on a target we have no open order on here.
function GK.EarlierOrders()
    local kept = GK.db and GK.db.earlier and GK.db.earlier[LIB.Me()]
    local list = {}
    if not kept then return list end
    local open = {}
    for _, o in ipairs(GK.MyOpenOrders()) do open[o.n] = true end
    for key, e in pairs(kept) do
        if not open[key] then list[#list + 1] = e end
    end
    table.sort(list, function(a, b)
        if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) > (b.at or 0) end
        return a.n < b.n
    end)
    return list
end

--- Our earlier order on this target, if we kept one (the poster fills in its gold and note).
function GK.EarlierFor(target)
    local kept = GK.db and GK.db.earlier and GK.db.earlier[LIB.Me()]
    return kept and type(target) == "string" and kept[target] or nil
end

--- A guildmate left the guild, or was removed from it: their open orders come down and their shares come out of the
--- open orders' pots. On this client only - each guildmate's decides from what it saw itself, and an order taken
--- down so is never passed on (Answer). The poster's own word that it is open puts it back up (ApplyOrder): they
--- are in the guild after all, or back in it. How many orders it changed.
function GK.LeftGuild(who)
    if type(who) ~= "string" or who == "" or GK.Secret(who) or LIB.IsMyStoredName(who) then return 0 end
    local now, n = time(), 0
    for _, o in pairs(GK.Store().orders) do
        if o.state == "o" then
            if o.by == who then
                GK.SaveEarlier(who, o)
                o.state, o.left, o.doneAt = "x", true, now
                n = n + 1
            elseif o.pot and o.pot[who] then
                o.pot[who] = nil
                n = n + 1
            end
        end
    end
    if n > 0 then
        Touched()
        GK.Changed()
    end
    return n
end

--- We left our guild (gone: the game said so), or the client names another guild than the one our orders are in:
--- our open orders there come down on our side too, kept to post again (GK.SaveEarlier). Never from "no guild" on
--- its own, which the client says for a while after login - only the game's own line, or a guild named.
function GK.CheckOwnGuild(gone)
    if GK.testMode or not (GK.char and GK.db and GK.db.guilds) then return end
    local now = LIB.GuildKey()
    if now and now:sub(-1) == "-" then now = nil end
    local was = GK.char.ordersIn
    if (gone or (now and was ~= now)) and type(was) == "string" then
        local s = GK.db.guilds[was]
        local me = LIB.Me()
        if s and type(s.orders) == "table" and me then
            for _, o in pairs(s.orders) do
                if o.by == me and (o.state == "o" or (o.state == "x" and o.left)) then
                    GK.SaveEarlier(me, o)
                    if o.state == "o" then o.state, o.left, o.doneAt = "x", true, time() end
                end
            end
            Touched()
            GK.Changed()
        end
        GK.char.ordersIn = nil
    end
    if now and not gone then GK.char.ordersIn = now end
end

--- A whole roster without a guildmate whose open order or share we hold: they left while we were away. Only a whole
--- one - a name read for every member the client counts, ours among them, so the roster spells names as our orders
--- do - and never one heard on the guild's channel this session (LIB.KnownGuildie).
function GK.CheckRoster()
    if GK.testMode or not IsInGuild() or not (GetNumGuildMembers and GetGuildRosterInfo) then return end
    local total = GetNumGuildMembers()
    if type(total) ~= "number" or total <= 0 or total > 5000 then return end
    local members = {}
    for i = 1, total do
        local name = GetGuildRosterInfo(i)
        local key = type(name) == "string" and not GK.Secret(name) and GK.PlayerKey(name)
        if not key then return end
        members[key] = true
    end
    local me = LIB.Me()
    if not (me and members[me]) then return end
    local gone = {}
    for _, o in pairs(GK.Store().orders) do
        if o.state == "o" then
            if not members[o.by] then gone[o.by] = true end
            for backer in pairs(o.pot or {}) do
                if not members[backer] then gone[backer] = true end
            end
        end
    end
    for who in pairs(gone) do
        if not LIB.KnownGuildie(who) then GK.LeftGuild(who) end
    end
end

--- The game's own lines for someone leaving the guild, and for us leaving it, in the client's language; and the
--- roster, when the client sends one (GUILD_ROSTER_UPDATE: the server sends it by itself, LibForever).
function GK.WatchLeaving()
    local function Pattern(text)
        if type(text) ~= "string" or text == "" then return nil end
        local p = text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%s", "(.+)")
        return "^" .. p .. "$"
    end
    local left, removed = Pattern(ERR_GUILD_LEAVE_S), Pattern(ERR_GUILD_REMOVE_SS)
    LIB.On("CHAT_MSG_SYSTEM", function(text)
        if type(text) ~= "string" or GK.Secret(text) then return end
        if text == ERR_GUILD_LEAVE_RESULT or text == ERR_GUILD_REMOVE_SELF then
            return GK.CheckOwnGuild(true)
        end
        local name = (left and text:match(left)) or (removed and text:match(removed))
        if not name then return end
        name = name:match("|h%[?([^|%]]+)%]?|h") or name       -- a name as a link: the name in it
        GK.LeftGuild(GK.PlayerKey(GK.Clean(name, 64)))
    end)
    LIB.On("PLAYER_GUILD_UPDATE", function() C_Timer.After(2, function() GK.CheckOwnGuild() end) end)
    LIB.On("GUILD_ROSTER_UPDATE", function()
        if LIB.Debounce then LIB.Debounce("gk-roster", 3, GK.CheckRoster) else GK.CheckRoster() end
    end)
end

--- Post an order on t { key, guid, c, r, l }, or change ours on them. auto: r or c when our death posts it. onSight:
--- true for Kill on sight (#122), "again" for one GK.StandAgain puts up after a kill.
function GK.PostOrder(t, reward, note, auto, onSight)
    local s, me, now = GK.Store(), LIB.Me(), time()
    if not me then return nil, "The game hasn't said who you are yet - try again in a moment." end
    reward = math.max(0, math.min(math.floor(tonumber(reward) or 0), MAX_REWARD))
    note = GK.Clean(note, 80)
    local open = 0
    for _, o in pairs(s.orders) do
        if o.by == me and o.state == "o" then
            if (t.guid and o.guid == t.guid) or o.n == t.key then
                o.reward, o.note, o.exp = reward, note, now + ORDER_DAYS * GK.DAY
                o.auto = nil            -- written by your hand now: no longer one a death posted
                o.onSight, o.upAgain = onSight and true or nil, nil
                o.guid, o.c, o.r, o.l = t.guid or o.guid, t.c or o.c, t.r or o.r, t.l or o.l
                Touched()
                SendOrder(o)
                if GK.JustAdded then GK.JustAdded(o.n) end      -- no warning about them for a moment (Sightings.lua)
                GK.Changed()
                return o
            end
            open = open + 1
        end
    end
    if open >= MAX_OPEN_PER_POSTER then
        return nil, ("You have %d open kill orders already - withdraw one first."):format(open)
    end
    -- owed past three days with no word of paying: the guild drops a new order of ours, so we don't send one (#18)
    local owed = GK.Unpaid(me, now)
    if #owed > 0 then
        local e = owed[1]
        return nil, ("You owe %s %s for the kill order on %s - pay it by mail or in a trade first."):format(
            GK.Show(e.to), GK.MoneyText(e.share), GK.Show(e.o.n))
    end
    -- Seconds since 1970 make an id no reinstall can hand out twice.
    local id = math.max(now, s.nextId or 1)
    s.nextId = id + 1
    local o = { key = me .. "#" .. id, id = id, by = me, n = t.key, guid = t.guid, c = t.c, r = t.r, l = t.l,
        reward = reward, note = note, t = now, exp = now + (auto and AUTO_DAYS or ORDER_DAYS) * GK.DAY,
        state = "o", auto = auto, onSight = onSight and true or nil, upAgain = onSight == "again" or nil }
    s.orders[o.key] = o
    -- posted again: no longer one of our earlier orders (GK.EarlierOrders)
    if GK.db and GK.db.earlier and GK.db.earlier[me] then GK.db.earlier[me][t.key] = nil end
    Touched()
    Trim(s)
    SendOrder(o)
    -- no warning about them for a moment: posted standing over our corpse, they are right there (Sightings.lua)
    if GK.JustAdded then GK.JustAdded(o.n) end
    -- the zone and the pin on the map, when we saw them a moment ago: after the order, so the guild has it to
    -- put the sighting on (Sightings.lua)
    if GK.SightOnPost then GK.SightOnPost(o) end
    -- up again after a kill: the kill is the news (GK.StandAgain)
    if not o.upAgain then
        AddFeed({ t = now, who = me, kind = "C", n = t.key, c = t.c, l = t.l, p = reward, au = auto and true or nil })
    end
    GK.Changed()
    return o
end

--- Kill on sight (#122): "jeg er OK med kill orders forblir åpne, i guilden ... men det at de må velge at den skal være
--- "evig" er bra" (the owner, 2026-12-22, from Winterstar1 on CurseForge). Our order posted so, once fulfilled, goes up
--- again as a new order on them: no gold, the note kept. The bounty is paid on the old one as on any other, and the new
--- one starts a pot of its own, so nothing about paying changes. Only the poster's client puts it up, as an order is
--- only ever its poster's: one away when it was got does it at their next login (GK.Sweep). Where we have an open order
--- on them already, that one stands for it. The new order, or nil.
function GK.StandAgain(o)
    if not (o.onSight and o.by == LIB.Me() and (o.state == "d" or o.state == "p")) or o.upNext then return nil end
    if not IsInGuild() then return nil end
    for _, x in ipairs(GK.OrdersOn(o.n, o.guid)) do
        if x.by == o.by and x.state == "o" and (x.n == o.n or (o.guid ~= nil and x.guid == o.guid)) then
            o.upNext = x.key
            return nil
        end
    end
    local n = GK.PostOrder({ key = o.n, guid = o.guid, c = o.c, r = o.r, l = o.l }, 0, o.note, nil, "again")
    if n then
        o.upNext = n.key
        Touched()
    end
    return n
end

-- ---------------------------------------------------------------------------
-- Whom you hear from
-- ---------------------------------------------------------------------------
-- A guild of 700: "må være mulig å #1 mute guild eller sette en personal only eller only personal and from bnet
-- friends" and "kill orders kan bli 200 folk liksom" (the owner, 2026-11-22). The mode (GK.Mode) is whose news is
-- told: everyone's in Normal, your friends' and group's in Streamer, nobody's but yours in Private. And an order is loud - a letter, a warning, a
-- pin - only with gold on it, from a friend, or about you. All of it is still kept and listed: it is the telling
-- that is turned down. In a block: the file's locals.
do
    local READ_AGAIN, REMEMBER, MAX_REMEMBERED = 30, 30 * GK.DAY, 500
    local near, readAt = {}, nil

    local function NameKey(v)
        if type(v) ~= "string" or GK.Secret(v) or v == "" then return nil end
        local name = GK.Clean(v, 64)
        return name and GK.PlayerKey(name) or nil
    end

    --- A Battle.net account's character, where it could be a guildie: in this game, as FriendsFrame.lua tells it
    --- (wowProjectID), this region and our faction. Without that a friend on retail named "Kari" made a friend of
    --- every "Kari Something" in the guild.
    local function GuildiesOwn(info)
        local program, project, region, faction = info.clientProgram, info.wowProjectID, info.isInCurrentRegion,
            info.factionName
        if GK.Secret(program) or GK.Secret(project) or GK.Secret(region) or GK.Secret(faction) then return false end
        if program ~= "WoW" or project ~= WOW_PROJECT_ID or region == false then return false end
        return type(faction) ~= "string" or faction == UnitFactionGroup("player")
    end

    --- Your friends and your group, by name. A Battle.net friend's character is named only while they are online,
    --- so one seen so is remembered a month: their order is a friend's the next day too.
    local function Read()
        local now, set = time(), {}
        local kept = type(GK.db.gameFriends) == "table" and GK.db.gameFriends or {}
        GK.db.gameFriends = kept
        local count, oldest, oldKey = 0, nil, nil
        for key, at in pairs(kept) do
            if type(at) ~= "number" or now - at > REMEMBER then
                kept[key] = nil
            else
                set[key] = true
                count = count + 1
                if not oldest or at < oldest then oldest, oldKey = at, key end
            end
        end
        if count >= MAX_REMEMBERED and oldKey then kept[oldKey], count = nil, count - 1 end
        -- each list by itself: one the client won't read leaves the others
        pcall(function()
            if not (C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex) then return end
            for i = 1, math.min(tonumber(C_FriendList.GetNumFriends()) or 0, 200) do
                local info = C_FriendList.GetFriendInfoByIndex(i)
                local key = info and NameKey(info.name)
                if key then set[key] = true end
            end
        end)
        pcall(function()
            if not (BNGetNumFriends and C_BattleNet and C_BattleNet.GetFriendNumGameAccounts
                and C_BattleNet.GetFriendGameAccountInfo) then return end
            for i = 1, math.min(tonumber((BNGetNumFriends())) or 0, 400) do
                for j = 1, math.min(tonumber(C_BattleNet.GetFriendNumGameAccounts(i)) or 0, 8) do
                    local info = C_BattleNet.GetFriendGameAccountInfo(i, j)
                    local key = info and GuildiesOwn(info) and NameKey(info.characterName) or nil
                    if key then
                        set[key] = true
                        if kept[key] or count < MAX_REMEMBERED then
                            if not kept[key] then count = count + 1 end
                            kept[key] = now
                        end
                    end
                end
            end
        end)
        pcall(function()
            if not GK.UnitPlayerKey then return end
            local raid = IsInRaid and IsInRaid()
            if not (raid or (IsInGroup and IsInGroup())) then return end
            for i = 1, raid and 40 or 4 do
                local key = NameKey(GK.UnitPlayerKey((raid and "raid" or "party") .. i))
                if key then set[key] = true end
            end
        end)
        return set
    end

    --- A friend - Battle.net or the friends list - or in your group. By the whole name alone: every character has
    --- a surname and Battle.net gives it (the owner's 18 friends in Forever, 2026-11-22: all first name and surname,
    --- as a guild's messages name them), so a first name by itself is nobody's. GK.SameName took it for every
    --- namesake's.
    function GK.IsFriend(key)
        if type(key) ~= "string" or not GK.db then return false end
        local now = GetTime()
        if not readAt or now < readAt or now - readAt > READ_AGAIN then
            near, readAt = Read(), now
        end
        return near[key] == true
    end

    --- The friends read again at the next question.
    function GK.ForgetFriends() readAt = nil end

    -- Whose news was told here was Mode's until 2026-11-24: Streamer and Private told nothing of a guildie's. What you
    -- see is the rows' now (Settings, Quick setup), and what you share turns nothing down.

    --- Yours, backed by you, on someone in your Death Note or on one who killed you: about you.
    function GK.OrderConcerns(o)
        local me = LIB.Me()
        if o.by == me or (o.pot and o.pot[me]) then return true end
        if type(o.n) ~= "string" then return false end
        if GK.IsTracked and GK.IsTracked(o.n) then return true end
        local f = GK.char and GK.char.foes and GK.char.foes[o.n]
        return f ~= nil and (f.d or 0) > 0
    end

    --- Does the order come as a letter, a warning and a pin?
    function GK.OrderLoud(o)
        if GK.OrderConcerns(o) then return true end
        return (GK.Pot(o)) > 0 or GK.IsFriend(o.by) == true
    end
end

--- My death to v: does it make an order that posts itself (see AUTO_DAYS)? Posts it and returns the
--- order, or nil. Only with sharing on - a client that keeps your deaths to itself doesn't announce
--- them this way either.
function GK.AutoOrder(v)
    if not (GK.db.autoOrders and GK.SharesScore()) or not (v and v.key) then return nil end
    local me, now = LIB.Me(), time()
    if not me or GK.OrderOn(v.key, v.guid) then return nil end
    -- one automatic order per enemy a day, whoever's death posted it
    for _, o in pairs(GK.Store().orders) do
        if o.auto and now - (o.t or 0) < GK.DAY and GK.SameName(o.n, v.key) then return nil end
    end
    local note, kind = GK.AutoReason(v.key, me, now)
    if not note then return nil end
    return GK.PostOrder({ key = v.key, guid = v.guid, c = v.c, r = v.r, l = v.l }, 0, note, kind)
end

function GK.Withdraw(o)
    if o.by ~= LIB.Me() or o.state ~= "o" then return end
    o.state, o.doneAt = "x", time()
    Touched()
    SendOrder(o)
    GK.Changed()
end

function GK.MarkPaid(o)
    if o.by ~= LIB.Me() or o.state ~= "d" then return end
    o.state, o.paidAt = "p", time()
    Touched()
    SendOrder(o)
    GK.Changed()
end

-- ---------------------------------------------------------------------------
-- Who helped: the group members near when our kill fulfilled an order. The killing blow is one player's,
-- the kill is often two or three ("jeg og kompis ... gikk sammen og drepte han. jeg fikk killing blow og det
-- stod ikke noe om at han hadde vært med", the owner, 2026-11-09). A member of our party or raid in sight
-- (UnitIsVisible: within about a hundred yards) counts if they are in our guild (InMyGuild) - the combat log that
-- would say who hit them is closed to addons. They go with the F, so each of them hears it was theirs too.
-- ---------------------------------------------------------------------------
local MAX_HELPERS = 4

local function GroupHelpers()
    -- Whether a group member is in our guild: on the roster or heard on the guild's addon channel, or the game says
    -- so. Only a guildmate shares a guild order's bounty: "samarbeider folk i samme guild så fortjener de begge delt
    -- reward" (the owner, 2026-11-09), and strangers in the group got a part until 1.17.4 (the owner, 2026-12-15:
    -- "ingen av de andre er med i guilden. så det skal jo ikke gis penger til de da"). A secret answer is no. Inside
    -- this function, as the file's main chunk is at Lua 5.1's 200 locals.
    local function InMyGuild(unit, key)
        if LIB.KnownGuildie(key) then return true end
        if not UnitIsInMyGuild then return false end
        local ok, yes = pcall(UnitIsInMyGuild, unit)
        if not ok or GK.Secret(yes) then return false end
        return yes == true
    end
    if not (IsInGroup and IsInGroup()) then return nil end
    local raid = IsInRaid and IsInRaid()
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    local out = {}
    for i = 1, raid and n or (n - 1) do
        local unit = (raid and "raid" or "party") .. i
        if UnitExists(unit) and not UnitIsUnit(unit, "player") and UnitIsVisible(unit) then
            local key = GK.UnitKey(unit)
            if key and not GK.Secret(key) and InMyGuild(unit, key) then out[#out + 1] = key end
            if #out >= MAX_HELPERS then break end
        end
    end
    return #out > 0 and out or nil
end

--- An order's helpers as the F carries them: keys, comma between ("" for none).
local function HelpersText(o)
    return o.helpers and table.concat(o.helpers, ",") or ""
end

--- Whether we are one of an order's helpers.
local function Helped(o)
    for _, k in ipairs(o.helpers or {}) do
        if LIB.IsMyStoredName(k) then return true end
    end
    return false
end
GK.Helped = Helped

--- Players by name, as a sentence says them: "Kari", "Kari and Lars", "Kari, Lars and Edvard".
function GK.NameList(keys)
    local names = {}
    for _, k in ipairs(keys) do names[#names + 1] = GK.Show(k) end
    if #names <= 1 then return names[1] or "" end
    return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end

--- Who got an order's target, the killing blow first: "Vebjorn", "Vebjorn and Kari".
function GK.WhoGotThem(doneBy, helpers)
    local keys = { doneBy }
    for _, k in ipairs(helpers or {}) do keys[#keys + 1] = k end
    return GK.NameList(keys)
end

--- The same for a row to say to the player: you as "you", and with first, first names only - for a row
--- too short for the whole of them.
function GK.GotBy(o, first)
    local function Who(k)
        if LIB.IsMyStoredName(k) then return "you" end
        local s = GK.Show(k)
        return first and (s:match("^[^ ]+") or s) or s            -- not %S: see GK.SameName
    end
    local names = { Who(o.doneBy) }
    for _, k in ipairs(o.helpers or {}) do names[#names + 1] = Who(k) end
    if #names == 1 then return names[1] end
    return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end

--- Our kill fulfilled this order.
function GK.Fulfil(o, zone)
    if o.state ~= "o" then return end
    local me = LIB.Me()
    o.state, o.doneBy, o.doneAt, o.doneZone = "d", me, time(), zone
    o.killedAt = o.doneAt
    o.doneHid = not GK.SharesPlace() or nil
    Touched()
    -- For the profile: orders fulfilled, and the bounties they carried when the kill was made. Not your
    -- own order: getting its target yourself closes it, but you fulfilled nobody's order ("hvis jeg
    -- fulfiller min egen order burde den ikke ligge som 'fulfilled' på profilen", the owner, 2026-11-09).
    local own = o.by == me
    o.helpers = GroupHelpers()
    if not own then
        GK.char.done = (GK.char.done or 0) + 1
        GK.char.won = (GK.char.won or 0) + GK.DueTo(o, me)        -- our part, the bounty shared (GK.Part)
    end
    -- Sent whatever "share" and the mode say: fulfilling an order is the one thing the order exists for. Where, only
    -- in Normal.
    Send(Msg("F", PROTO, o.by, o.id, DonePlace(o), HelpersText(o), o.killedAt))
    if own then SendOrder(o) end
    AddFeed({ t = o.doneAt, who = me, kind = "F", n = o.n, c = o.c, l = o.l, p = o.reward, z = zone,
        own = own or nil, h = o.helpers })
    GK.CompleteLetter(o)
    -- and told as it happens, as a guildie's is (Announce.lua): the hunter had the letter alone, which waits
    -- for the fight to end, and nothing on the screen ("dukker det opp en splash eller noe?", the owner,
    -- 2026-11-16). Yours (mine = true): a splash.
    LIB.Fire("GK_ORDER_DONE", me, o.helpers, o.n, (GK.Pot(o)), true, o.c)
    if own then GK.StandAgain(o) end                -- Kill on sight: up again (#122)
end

--- One line in guild chat, for the guildies who don't run Grudgekeeper. Chat sent as the player, so:
--- only ever from the player's own click on a letter (ORDER COMPLETE's "Tell the guild"), once per
--- letter, and not while the game holds chat back. Returns true when it went.
function GK.TellGuild(text)
    if GK.testMode then
        print(GK.TAG .. " (test): this would go to guild chat: " .. tostring(text))
        return false
    end
    if not IsInGuild() or LIB.InChatLockdown() or type(text) ~= "string" then return false end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return false end
    return (pcall(send, LIB.Sanitize(text, 240), "GUILD"))
end

--- Whether we may tell the guild an order was fulfilled: it was, by us or with us there, and it is not told
--- yet. o: the order, L: its letter - either can be missing (a letter outlives a trimmed order, and an order
--- its read letter).
function GK.CanTellOrder(o, L)
    if (o and o.told) or (L and L.told) then return false end
    local t = o or L
    if not (t and t.doneBy) or (o and o.state == "o") then return false end
    return LIB.IsMyStoredName(t.doneBy) or Helped(t)
end

--- An order fulfilled, in one line of guild chat, for the guildies without Grudgekeeper - from the player's
--- click on its letter or on its card in the ledger, and once: told from either, neither offers it again.
--- A read letter is gone, and the card is where it can still be told ("jeg hadde lukket letter så fikk det
--- ikke opp igjen", the owner, 2026-11-09). Returns true when it went.
function GK.TellOrder(o, L)
    local t = o or L
    if not t then return false end
    local pot = o and (GK.Pot(o)) or L.pot or L.reward or 0
    local text = ("Grudgekeeper: %s is dead - %s's kill order, fulfilled by %s%s."):format(GK.Show(t.n),
        GK.Show(t.by), GK.WhoGotThem(t.doneBy, t.helpers), pot > 0 and (", bounty " .. GK.MoneyText(pot)) or "")
    if not GK.TellGuild(text) then return false end
    if o then o.told = true end
    if L then L.told = true end
    GK.Changed()
    return true
end

-- ---------------------------------------------------------------------------
-- An order's level. It was the level its target had when the order was posted, and stayed that for the
-- order's seven days, while they levelled: "når guildies finner bounty folk, er vi nødt til å oppdatere
-- levelen deres i tillegg så guildies veit at de er annen level enn når bounty ble lagt ut" (the owner,
-- 2026-11-14). A sighting has carried the level seen since sightings were sent (S, field 6) and nothing read
-- it. A level only goes up, so the highest anyone has seen is the nearest to what they are now: an order
-- takes a higher one from wherever it comes - a guildie's sighting or death, our own look or death, its
-- poster's own copy - and never a lower one, so a poster who was away when they were seen cannot set it back.
-- -1 is "too high for whoever looked to read" (GK.ValidLevel): any number read says more, and it replaces
-- no number. o.was keeps what the order said first, where we knew it, for its card.
-- ---------------------------------------------------------------------------
--- The higher of two levels, either of which may be nil or -1.
function GK.HigherLevel(a, b)
    if not a then return b end
    if not b then return a end
    if a < 1 then return b end
    if b < 1 then return a end
    return math.max(a, b)
end

local function RaiseLevel(o, level)
    local old = o.l
    if not level or (old and (level < 1 or level <= old)) then return false end
    o.l = level
    if old and old > 0 then o.was = o.was or old end
    return true
end

--- This player was seen at this level: every open order on them says at least that from now on. True
--- when one of them changed.
function GK.OrderLevel(key, guid, level)
    level = GK.ValidLevel(level)
    if not level or level < 1 then return false end
    local changed = false
    for _, o in ipairs(GK.OrdersOn(key, guid)) do
        if o.state == "o" and RaiseLevel(o, level) then changed = true end
    end
    return changed
end

--- Where we saw an order's target: o.seen as Sightings.lua filled it in, our own spot included.
function GK.SendSighting(o)
    local s = o.seen
    if not s or not (GK.SharesScore() and GK.SharesPlace()) then return end      -- our spot, and when we were there
    Send(Msg("S", PROTO, o.by, o.id, s.z, s.l, s.m, s.x, s.y))
end

-- ---------------------------------------------------------------------------
-- A newer Grudgekeeper in the guild
-- ---------------------------------------------------------------------------
-- "kan vi legge til en sånn "you have version X and there's a new version Y" som kommer i chatten hvis noen
-- andre har en nyere versjon?" (the owner, 2026-11-25). Our Q and our B carry our version as their last field - a
-- release's only (1.13.1), never a beta's or a test build's - and a guildie's newer one is said in chat once, and
-- again only for one newer still: a line a session. Never from a copy passed on (R): that is the relayer's
-- word about somebody else. It reaches only a client with this code, so from 1.13.1 on.

--- A release's version as one number to compare, and as it is written; nil for anything else.
local function Release(v)
    if type(v) ~= "string" then return nil end
    local a, b, c = v:match("^(%d+)%.(%d+)%.(%d+)$")
    a, b, c = tonumber(a), tonumber(b), tonumber(c)
    if not (a and a < 1000 and b < 1000 and c < 1000) then return nil end
    return a * 1000000 + b * 1000 + c, ("%d.%d.%d"):format(a, b, c)
end

--- Ours as it goes out: nil when this copy is no release.
local function MyRelease()
    local _, text = Release(GK.addonVersion)
    return text
end

local toldVersion                 -- the newest a guildie had that we said in chat, this session

--- A guildie's version, from their own Q or B: newer than ours, and than any we told of, it is said in chat.
function GK.HeardVersion(v)
    local theirs, text = Release(v)
    local ours = Release(GK.addonVersion)
    if not (theirs and ours) or theirs <= ours or (toldVersion and theirs <= toldVersion) then return end
    toldVersion = theirs
    print(("%s: you have version %s, and there is a new version %s."):format(GK.TAG, GK.addonVersion, text))
end

local function SendBoardNow()
    if not GK.SharesScore() then return end
    local _, class = UnitClass("player")
    local w, c = GK.Week(), GK.char
    local nemesis, f = GK.Nemesis()
    local _, raceFile = UnitRace("player")
    local text = Msg("B", PROTO, c.points, c.kills, c.deaths, UnitLevel("player"), class,
        w.p, w.k, w.d, w.id, c.streak or 0, c.bestStreak or 0, c.done or 0, c.won or 0,
        nemesis, f and f.d or nil, raceFile, UnitSex("player"), c.assists or 0, w.a or 0, GK.MyPartsText(), MyRelease())
    Send(text)
    GK.StoreOwnRow(text)
end

--- Our row, a moment after the last change - or at once (now), as the login's does, ahead of its Q.
function GK.SendBoard(now)
    if not GK.SharesScore() then return end
    if now then SendBoardNow() else LIB.Debounce("GrudgekeeperBoard", 2, SendBoardNow) end
end

--- The guild's tally of one enemy: who of us has killed them, and how often. Each killer reports
--- their own running total (K's last field), so a missed message is made good by their next kill.
function GK.NoteSlain(killer, key, c, r, l, times)
    if not (killer and key and times) then return end
    local slain = GK.Store().slain
    local e = slain[key]
    if not e then
        if Count(slain) >= MAX_SLAIN then GK.MakeRoom(slain, "last") end
        e = { by = {} }
        slain[key] = e
    end
    e.c, e.r, e.l = c or e.c, r or e.r, l or e.l
    e.last = time()
    if e.by[killer] or Count(e.by) < MAX_SLAYERS then e.by[killer] = times end
end

-- ---------------------------------------------------------------------------
-- An enemy's guild, and the score against the guild on watch
-- ---------------------------------------------------------------------------
-- "vi må ha en VS på guilden i vi tracker. hvor mange ganger har vi drept dem, hvor mange ganger har de drept
-- oss" (the owner, 2026-11-22). Nothing kept an enemy's guild before: the game names it from a nameplate or a
-- target, and Sightings.lua read it only for the moment, only while a guild is on watch. Now what it reads is
-- kept, per enemy, the latest word winning (a player can change guilds), and a K or a D carries the enemy's
-- guild when its sender knows it. The score is the guild's own tally of each of them - every guildie's kills
-- of them (slain) and deaths to them (wanted), each as its own client last counted it - so it reaches back as
-- far as those do, from whenever we first learn which guild they are in. As Killed us, it is what this client
-- heard: a guildie offline when a kill was made has it from their next one.
local MAX_ENEMY_GUILDS = 400

--- Room in a full table of enemies (enemyGuilds, slain, wanted): the one heard of longest ago goes (stamp, its
--- time's field) - first one we have no kill or death with, and one of the guild on watch only when there is no
--- other. Every stranger's nameplate lands in enemyGuilds, and 400 of those took the watched guild's players out,
--- and the score with them.
function GK.MakeRoom(map, stamp)
    local s = GK.Store()
    local guilds = s.enemyGuilds or {}
    local watched = GK.WatchedGuild and GK.WatchedGuild()
    local out, outRank, outAt
    for k, v in pairs(map) do
        local e, rank, at = guilds[k], 0, v[stamp] or 0
        if watched and e and GK.SameGuild(e.g, watched) then
            rank = 2
        elseif s.slain[k] or s.wanted[k] then
            rank = 1
        end
        if not out or rank < outRank or (rank == outRank and at < outAt) then out, outRank, outAt = k, rank, at end
    end
    if out then map[out] = nil end
end

--- Keep the guild an enemy player is in: from what we see (Sightings.lua) or a guildie's K or D. When the table
--- is full, GK.MakeRoom says who goes.
function GK.NoteEnemyGuild(key, guild)
    guild = GK.ValidGuildName and GK.ValidGuildName(guild)
    if type(key) ~= "string" or not guild then return end
    local map, now = GK.Store().enemyGuilds, time()
    local e = map[key]
    if e then
        e.g, e.t = guild, now
        return
    end
    if Count(map) >= MAX_ENEMY_GUILDS then GK.MakeRoom(map, "t") end
    map[key] = { g = guild, t = now }
end

--- The guild we last knew this enemy in, or nil.
function GK.EnemyGuild(key)
    local e = type(key) == "string" and GK.Store().enemyGuilds[key]
    return e and e.g or nil
end

--- The score against a guild: how often we killed its players, how often they killed us, and a row for each
--- of them with a kill either way: { key, c, r, l, last, k, d, own }, the most fought first (own: you killed
--- them or died to them, for the ledger's Only mine).
function GK.GuildScore(guild)
    local s, us, them, rows, me = GK.Store(), 0, 0, {}, LIB.Me()
    if not guild then return 0, 0, rows end
    for key, e in pairs(s.enemyGuilds) do
        if GK.SameGuild(e.g, guild) then
            local slain, wanted, k, d = s.slain[key], s.wanted[key], 0, 0
            for _, n in pairs(slain and slain.by or {}) do k = k + (tonumber(n) or 0) end
            for _, n in pairs(wanted and wanted.victims or {}) do d = d + (tonumber(n) or 0) end
            if k > 0 or d > 0 then
                local w = wanted or {}
                local sl = slain or {}
                rows[#rows + 1] = { key = key, c = w.c or sl.c, r = w.r or sl.r, l = w.l or sl.l, k = k, d = d,
                    last = math.max(w.last or 0, sl.last or 0),
                    own = me and ((sl.by and sl.by[me]) or (w.victims and w.victims[me])) and true or nil }
                us, them = us + k, them + d
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.k + a.d ~= b.k + b.d then return a.k + a.d > b.k + b.d end
        return a.key < b.key
    end)
    return us, them, rows
end

--- The top killer of each side, out of the score's rows (GK.GuildScore): ours by all their kills of that guild's,
--- theirs by their kills of us. { key, n, c } each, nil for a side with no kill; a tie goes A to Z.
function GK.GuildTopKillers(rows)
    local slain, totals = GK.Store().slain, {}
    local ours, theirs
    for _, r in ipairs(rows) do
        local e = slain[r.key]
        for who, n in pairs(e and e.by or {}) do totals[who] = (totals[who] or 0) + (tonumber(n) or 0) end
        if r.d > 0 and (not theirs or r.d > theirs.n or (r.d == theirs.n and r.key < theirs.key)) then
            theirs = { key = r.key, n = r.d, c = r.c }
        end
    end
    for who, n in pairs(totals) do
        if n > 0 and (not ours or n > ours.n or (n == ours.n and who < ours.key)) then ours = { key = who, n = n } end
    end
    return ours, theirs
end

--- Our kill, to the guild. revenge: they had killed us since we last got them (Kills.lua), and deaths how
--- often they have killed us: fields 14 and 15 since 2026-11-20, for a guildie's Revenge (GK_REVENGE). An
--- older client sends neither, and then there is no Revenge to tell. Field 16 since 2026-11-22: their guild,
--- when we know it (GK.EnemyGuild), for the score against the guild on watch.
function GK.SendKill(v, zone, points, avenged, times, spree, revenge, deaths)
    local me = LIB.Me()
    AddFeed({ t = time(), who = me, kind = "K", n = v.key, c = v.c, l = v.l, p = points, z = zone, av = avenged })
    GK.NoteSlain(me, v.key, v.c, v.r, v.l, times)
    if not GK.SharesScore() then return end
    local rf, sx = LookOf(v.key, v.rf, v.sx)
    -- field 17 since 2026-12-17: the War Map's zone, for the guild's (War.Count)
    Send(War.With(Msg("K", PROTO, v.key, v.c, v.r, v.l, Place(zone), points, avenged, times, rf, sx, spree,
        revenge and 1 or 0, deaths, GK.EnemyGuild(v.key)), War.ZoneHere(zone, true)))
end

--- Our assist: the news only. The guild's tally of who killed whom stays with the killer's K.
function GK.SendAssist(v, zone, points)
    AddFeed({ t = time(), who = LIB.Me(), kind = "H", n = v.key, c = v.c, l = v.l, p = points, z = zone })
    if not GK.SharesScore() then return end
    Send(War.With(Msg("H", PROTO, v.key, v.c, v.r, v.l, Place(zone), points), War.ZoneHere(zone, true)))   -- field 9
end

--- A guildie this player killed within the last few minutes (by the guild's feed): we'd be avenging
--- them. Their key, or nil. before: when the fight we got them in began (Kills.lua). A guildie heard
--- falling at or after it fell in that same fight, and is avenged in a later one only - one of the group
--- dying first is no point more for everyone who then kills or helps kill their killer.
function GK.Avenged(key, now, before)
    local me = LIB.Me()
    for _, e in ipairs(GK.Store().feed) do
        if now - (e.t or 0) > GK.AVENGE_FOR then break end           -- the feed is newest first
        if e.kind == "D" and e.who ~= me and (not before or (e.t or 0) < before) and GK.SameName(e.n, key) then
            return e.who
        end
    end
    return nil
end

--- A spree in the guild's news (the ledger's News, the guild window's Lately): a milestone ("S" - n how many
--- in a row, tier its name), a spree an enemy ended ("E" - n how long it had been), a tormentor put down ("M"
--- - n how many of us they had killed). who: the guildie, or us; v: the enemy of that kill or death,
--- { key, c, l }. Each was told as it happened and stood nowhere afterwards ("kill streaks bør ligge i news
--- kanskje eller?", the owner, 2026-11-14). Nothing is sent: every client makes these of the kills and
--- deaths it hears, as it makes the announcements.
function GK.SpreeNews(kind, who, v, zone, n, tier)
    AddFeed({ t = time(), who = who, kind = kind, n = v.key, c = v.c, l = v.l, z = zone, s = n, tr = tier })
end

function GK.SendDeath(v, zone, times)
    AddFeed({ t = time(), who = LIB.Me(), kind = "D", n = v.key, c = v.c, l = v.l, z = zone })
    -- Our own deaths count in the guild's wanted list too.
    GK.NoteWanted(LIB.Me(), v.key, v.c, v.r, v.l, times)
    GK.OrderLevel(v.key, v.guid, v.l)              -- and we saw their level
    if not GK.SharesScore() then return end
    local rf, sx = LookOf(v.key, v.rf, v.sx)
    -- field 11 since 2026-11-22: their guild, when we know it (GK.EnemyGuild)
    -- field 12 since 2026-12-17: the War Map's zone
    Send(War.With(Msg("D", PROTO, v.key, v.c, v.r, v.l, Place(zone), times, rf, sx, GK.EnemyGuild(v.key)),
        War.ZoneHere(zone)))
end

-- ---------------------------------------------------------------------------
-- Forgetting a grudge
-- ---------------------------------------------------------------------------
-- A grudge that should never have been: before 2026-11-06 a death recap that said "Unc" went to whichever
-- Unc we had seen, and a hunter's Arcane Shot was written down as a shaman's (Kills.lua) - and nothing could
-- take it back ("hvordan fjerner jeg", the owner, 2026-11-07). Forgetting removes MY record of a player: my
-- grudge with them and its lines in my log, and my part of what the guild keeps on them - their kills of me
-- (Killed us), my kills of them, my news about them - and asks the guild to do the same (U). Only ever the
-- sender's own part: a peer may only change their own records. The score stays: those kills and deaths
-- happened, whoever they were to.

-- The kinds of news a forgotten grudge takes with it (ForgetIn).
local FORGOTTEN = { K = true, D = true, H = true, S = true, E = true, M = true }

--- Take `who`'s part out of what the guild keeps on `key`.
local function ForgetIn(who, key)
    local s = GK.Store()
    local w = s.wanted[key]
    if w then
        w.victims[who] = nil
        if w.recent then
            local kept = {}
            for i = 1, #w.recent, 2 do
                if w.recent[i] ~= who then
                    kept[#kept + 1] = w.recent[i]
                    kept[#kept + 1] = w.recent[i + 1]
                end
            end
            w.recent = #kept > 0 and kept or nil
        end
        if next(w.victims) == nil then s.wanted[key] = nil end
    end
    local e = s.slain[key]
    if e then
        e.by[who] = nil
        if next(e.by) == nil then s.slain[key] = nil end
    end
    local feed = s.feed
    for i = #feed, 1, -1 do
        local n = feed[i]
        -- the kills, deaths and assists, and what was made of them: a milestone, a spree ended, a tormentor
        if n.who == who and n.n == key and FORGOTTEN[n.kind] then table.remove(feed, i) end
    end
    local fights = s.fights or {}
    for i = #fights, 1, -1 do
        if fights[i].who == who and fights[i].n == key then table.remove(fights, i) end
    end
end

--- Forget my grudge with this player (their key, as my grudges have it), and tell the guild.
function GK.ForgetGrudge(key)
    local me = LIB.Me()
    if not (me and type(key) == "string") then return false end
    GK.char.foes[key] = nil
    local log = GK.char.log
    for i = #log, 1, -1 do
        if log[i].n == key then table.remove(log, i) end
    end
    ForgetIn(me, key)
    if GK.SharesScore() then Send(Msg("U", PROTO, key)) end
    GK.Changed()
    return true
end

local function OnForget(sender, f)
    local key = GK.PlayerKey(GK.Clean(f[3], 64))
    if key then ForgetIn(sender, key) end
end

--- Grudges' Killed us: who killed us, how often, and whom. at: when the death was, for one said again at login
--- (G), never later than now; false for a count with no death behind it (V); nil for a death as it happened.
--- Stamped "now", two guildies' deaths from the morning and ours tonight were three in two hours, and a kill
--- order posted itself for a rampage that never was (SnoopDoggyBag on CurseForge, 2026-11-29).
function GK.NoteWanted(victim, key, c, r, l, times, at)
    if not (victim and key) then return end
    local wanted = GK.Store().wanted
    local w = wanted[key]
    if not w then
        if Count(wanted) >= MAX_WANTED then GK.MakeRoom(wanted, "last") end
        w = { victims = {} }
        wanted[key] = w
    end
    w.c, w.r, w.l = c or w.c, r or w.r, l or w.l
    local now = time()
    local when = now
    if at == false then
        when = nil
    elseif at ~= nil then
        when = math.min(tonumber(at) or now, now)
    end
    if when then
        w.last = math.max(w.last or 0, when)
    elseif not w.last then
        w.last = now                                -- a count alone, of someone new: kept as before
    end
    if w.victims[victim] or Count(w.victims) < MAX_VICTIMS then w.victims[victim] = times end
    if not when then return end
    -- Each death heard is one more: when, and whom. Flat pairs, victim then time, oldest first - one said again
    -- goes in by its time, as the cap drops from the front; only the last two hours are ever asked about, so
    -- nothing older is kept.
    local recent = w.recent or {}
    local i = #recent + 1
    while i > 1 and (tonumber(recent[i - 1]) or 0) > when do i = i - 2 end
    table.insert(recent, i, when)
    table.insert(recent, i, victim)
    w.recent = recent
    GK.PruneRecent(w, now)
end

--- Drop the deaths older than the longest rule, and the oldest beyond the cap. In place: no table made.
function GK.PruneRecent(w, now)
    local recent = w.recent
    if not recent then return end
    local n, j = #recent, 1
    local skip = math.max(0, n / 2 - RECENT_PAIRS)      -- pairs over the cap, dropped from the front
    for i = 1, n, 2 do
        local t = recent[i + 1]
        if (i + 1) / 2 > skip and type(t) == "number" and now - t <= RAMPAGE_FOR then
            recent[j], recent[j + 1] = recent[i], recent[i + 1]
            j = j + 2
        end
    end
    for i = j, n do recent[i] = nil end
    if #recent == 0 then w.recent = nil end
end

--- Has this enemy just earned an order that posts itself, by the deaths the guild has heard of, as
--- seen from `victim`'s latest death? The sentence that says why, and "r" (rampage) or "c" (camping);
--- nil when neither rule holds.
function GK.AutoReason(key, victim, now)
    local w = GK.Store().wanted[key]
    local recent = w and w.recent
    if not recent then return nil end
    local theirs, seen, names = 0, {}, {}
    for i = 1, #recent, 2 do
        local who, t = recent[i], tonumber(recent[i + 1]) or 0
        if now - t <= RAMPAGE_FOR and not seen[who] then
            seen[who] = true
            names[#names + 1] = GK.Show(who)
        end
        if who == victim and now - t <= CAMP_FOR then theirs = theirs + 1 end
    end
    if #names >= RAMPAGE_VICTIMS then
        local list
        if #names == 3 then
            list = ("%s, %s and %s"):format(names[1], names[2], names[3])
        else
            list = ("%s, %s, %s and %d more"):format(names[1], names[2], names[3], #names - 3)
        end
        return ("Killed %s in two hours."):format(list), "r"
    end
    if theirs >= CAMP_DEATHS then
        return ("Killed %s %d times in half an hour."):format(GK.Show(victim), theirs), "c"
    end
    return nil
end

--- Killed us, the most kills on the guild first: { { key, total, w } }.
function GK.MostWanted()
    local list = {}
    for key, w in pairs(GK.Store().wanted) do
        local total = 0
        for _, n in pairs(w.victims) do total = total + n end
        list[#list + 1] = { key = key, total = total, w = w }
    end
    table.sort(list, function(a, b) return a.total > b.total end)
    return list
end

-- ---------------------------------------------------------------------------
-- What others send
-- ---------------------------------------------------------------------------
-- What we heard lately, from anyone: [order key] or ["b:" .. guildie] = GetTime(). An answer to a login
-- passes on only what nobody has said since the ask (Answer, below).
local heard = {}

-- [order key] = GetTime() we last said again that our kill fulfilled it (ApplyOrder)
local resaid = {}
local RESAY_GAP = 60

--- Money owed is the one kind of news that also goes in chat: what we owe on the order, to each hunter.
local function Owing(o)
    local parts = {}
    for _, e in ipairs(GK.Owed()) do
        if e.o == o then parts[#parts + 1] = ("%s %s"):format(GK.Show(e.to), GK.MoneyText(e.share)) end
    end
    if #parts == 0 then return end
    local list = #parts == 1 and parts[1] or (table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts])
    local line = ("%s: %s fulfilled the kill order on %s - mail or trade %s."):format(GK.TAG,
        GK.WhoGotThem(o.doneBy, o.helpers), GK.Show(o.n), list)
    if GK.probe then return GK.probe("chat", line) end
    print(line)
end

--- A guildie a relay names, in our spelling. Every guildie reaches us without a realm and is filed under
--- ours (GK.LocalKey's note), so one we have not heard of yet is filed under ours too: else the order a
--- relay brought and the one its poster sends later would be two.
--- Since 2026-11-20 by name alone, whatever realm the writer gave it (GK.Lib): GK.PlayerKey.
local function GuildieKey(full)
    if type(full) ~= "string" then return nil end
    return GK.PlayerKey(full)
end

--- A race's file token (letters only, as the client's are) and a sex the game knows (2 male, 3 female),
--- each nil when it is anything else.
local function ReadLook(rf, sx)
    return (type(rf) == "string" and #rf <= 20 and rf:match("^%a+$")) and rf or nil, Int(sx, 2, 3)
end

--- Keeps what a message says a player looks like, so their face shows even if we never saw them. Only
--- when it names both, because a half is no face.
local function KeepLook(name, rf, sx)
    rf, sx = ReadLook(rf, sx)
    if rf and sx then GK.KeepLooks(name, { rf = rf, sx = sx }) end
end

--- The helpers an F names, in our spelling: at most MAX_HELPERS, each once, never the killer.
local function ReadHelpers(field, sender)
    if type(field) ~= "string" or field == "" then return nil end
    local out, have = {}, {}
    for part in field:gmatch("[^,]+") do
        local key = GuildieKey(GK.Clean(part, 64))
        if key and key ~= sender and not have[key] then
            have[key] = true
            out[#out + 1] = key
        end
        if #out >= MAX_HELPERS then break end
    end
    return #out > 0 and out or nil
end

--- A full board makes room for a guildie's own word: whoever was heard of longest ago goes, never us.
local function BoardRoom(board)
    local me, out, outAt = LIB.Me(), nil, nil
    for who, r in pairs(board) do
        if who ~= me and (not outAt or (r.t or 0) < outAt) then out, outAt = who, r.t or 0 end
    end
    if not out then return false end
    board[out] = nil
    return true
end

--- A guildie's row on the board from a B (their own word, base 0) or an R (another guildie's copy of it,
--- base 1: the guildie's name comes first). Returns the row, or nil for a message that isn't one.
local function ApplyBoard(who, f, base)
    local function Field(i) return f[base + i] end
    local board = GK.Store().board
    local p, k, d = Int(Field(3), 0, 1e7), Int(Field(4), 0, 1e6), Int(Field(5), 0, 1e6)
    if not (p and k and d) then return nil end
    -- their own word makes room; a copy passed on never puts anyone out
    if not board[who] and Count(board) >= MAX_BOARD and not (base == 0 and BoardRoom(board)) then return nil end
    -- This week's score came later: an older client sends none, and then has none this week.
    local wp, wk, wd, wid = Int(Field(8), 0, 1e7), Int(Field(9), 0, 1e6), Int(Field(10), 0, 1e6), Int(Field(11), 0, 2 ^ 31)
    -- The same guildie sends this after every kill and death: fill their row in, don't make a new one.
    local r = board[who]
    if not r then
        r = {}
        board[who] = r
    end
    r.p, r.k, r.d, r.l, r.c, r.t = p, k, d, GK.ValidLevel(Field(6)), GK.ValidClass(Field(7)), time()
    r.wp, r.wk, r.wd, r.wid = wp, wk, wd, wid
    -- The profile's numbers. A streak longer than all their kills, or a best below the streak now,
    -- is not a record anyone could have: such a field is dropped, not believed.
    local streak, best = Int(Field(12), 0, k), Int(Field(13), 0, k)
    if streak and best and best < streak then streak, best = nil, nil end
    r.st, r.bs = streak, best
    r.od, r.ow = Int(Field(14), 0, 1e6), Int(Field(15), 0, 1e12)
    r.nm = GK.Clean(Field(16), 64)
    r.nt = r.nm and Int(Field(17), 1, 1e6) or nil
    -- For their portrait. Anything ReadLook drops leaves the ledger showing their class instead.
    r.rf, r.sx = ReadLook(Field(18), Field(19))
    return r
end

--- Assists came after B's last field and R's heard: in B at 20-21, in R at 22-23. An older client
--- sends none.
local function ApplyAssists(r, a, wa)
    if not r then return end
    r.a, r.wa = Int(a, 0, 1e6), Int(wa, 0, 1e6)
end

-- When a guildie last told us a kill or an assist of theirs (K, A), in memory only, for a rank up told as it
-- happens: their B after it is the score that kill made. A B with no kill just before it - a login, a
-- reload, a score we missed while away - is no rank up to tell: it may have been days ago.
local scored = {}
local scoredZone = {}             -- and the zone that K or A was in: the title's, for a guildie's only in my zone
local RANKUP_WINDOW = 15          -- seconds from their K or A to the B it sends
local MAX_SCORED = 200            -- one per guildie who scored since login, at most

--- Their B made a new title: told as theirs (GK_RANKUP, Announce.lua). before: their total before this B,
--- nil for a row we had none of.
local function RankedUp(sender, before, r)
    if not (before and r and r.p and r.p > before) then return end
    local at = scored[sender]
    if not at or GetTime() - at > RANKUP_WINDOW then return end
    scored[sender] = nil                          -- told once, whatever B comes after
    local title = GK.Title(r.p)
    if title ~= GK.Title(before) then LIB.Fire("GK_RANKUP", sender, title, r.p, false, scoredZone[sender]) end
end

local function Scored(sender, zone)
    if scored[sender] or Count(scored) < MAX_SCORED then
        scored[sender], scoredZone[sender] = GetTime(), zone
    end
end

--- A guildie's own B. With parts, they join the parts we have of their row and the row is the sum; a row we
--- had without parts gives way to them, and is never added ("One character, more than one PC"). Without
--- parts - an older client - the row is what it says, as before parts.
local function OnBoard(sender, f)
    heard["b:" .. sender] = GetTime()
    GK.HeardVersion(f[23])                          -- theirs (A newer Grudgekeeper in the guild)
    local was = GK.Store().board[sender]
    local had = was and was.parts
    local before = was and was.p
    local r = ApplyBoard(sender, f, 0)
    ApplyAssists(r, f[20], f[21])
    if not r then return end
    r.via = nil
    local parts = ReadParts(f[22])
    if not parts then
        r.parts = nil
        return RankedUp(sender, before, r)
    end
    local set = had or {}
    for id, x in pairs(parts) do MergePart(set, id, x) end
    r.parts = set
    Total(r)
    RankedUp(sender, before, r)
end

--- Our own B, kept on the board as a guildie keeps it (OnBoard). The store is the account's, one for all our
--- characters in the guild, and LibForever drops our own messages, so nothing ever wrote our own row: on an
--- alt, the main stood as a copy a guildie had once passed on (R never writes over a row we have) - 24
--- points from 7 November where the main's own record had 217 ("mainen min på all time leaderboard fælt
--- langt nede uten poeng nesten?", the owner, on an alt, 2026-11-19). Now it is the main as last played.
--- GK.Board leaves our own key out and makes that row from the record, so it is never there twice.
function GK.StoreOwnRow(text)
    local me = LIB.Me()
    if me and type(text) == "string" then OnBoard(me, Split(text)) end
end

-- The parts of our own row that guildies passed back (R), by mark and by who passed it, in memory only. A part
-- another PC of ours made joins our record only as far as two guildies say it: one guildie's R could add 10 000 000
-- points to our own record, and our next B told the whole guild (the validation audit's H1, 2026-11-28). True
-- copies of one part differ only in age, so what two say is the older of two true ones, and a newer one joins
-- once a second guildie has it too. A part only one guildie online has waits for another login.
local vouch = {}                -- [mark] = { [sender] = part }
local MAX_VOUCHERS = 20         -- guildies heard on one part

--- The most at least two of `copies` say of a field: the second largest. nil with fewer than two.
local function SecondMost(copies, field)
    local a, b
    for _, x in ipairs(copies) do
        local v = x[field] or 0
        if not a or v > a then
            a, b = v, a
        elseif not b or v > b then
            b = v
        end
    end
    return b
end

--- A part as far as two guildies say it, or nil: each number the most two say, this week's numbers from the
--- latest week two copies are of.
local function Vouched(by)
    local copies = {}
    for _, x in pairs(by) do copies[#copies + 1] = x end
    if #copies < 2 then return nil end
    local out, u, weeks = {}, 0, {}
    for _, f in ipairs(PART_NUMS) do out[f] = SecondMost(copies, f) end
    for _, x in ipairs(copies) do
        if x.u then u = u + 1 end
        if x.w then weeks[x.w] = (weeks[x.w] or 0) + 1 end
    end
    out.u = u >= 2 or nil
    for w, n in pairs(weeks) do
        if n >= 2 and (not out.w or w > out.w) then out.w = w end
    end
    if out.w then
        local same = {}
        for _, x in ipairs(copies) do
            if x.w == out.w then same[#same + 1] = x end
        end
        for _, f in ipairs(WEEK_NUMS) do out[f] = SecondMost(same, f) end
    end
    return out
end

--- Our own row's parts as `sender` passed them back: each as far as two guildies now say it (Vouched), or nil.
local function VouchFor(sender, parts)
    local out
    for id, x in pairs(parts) do
        local by = vouch[id]
        if not by and Count(vouch) < MAX_PARTS * 2 then
            by = {}
            vouch[id] = by
        end
        if by and (by[sender] or Count(by) < MAX_VOUCHERS) then
            by[sender] = x
            local v = Vouched(by)
            if v then
                out = out or {}
                out[id] = v
            end
        end
    end
    return out
end

--- A guildie's row, passed on by another while they are away (R). Only a row we have none of: never over
--- what we have, which is the guildie's own word or a copy as good. When it was last heard of its owner
--- comes with it, so a row passed round and round still leaves the board after BOARD_STALE.
--- Our own row, passed back to us after we asked: what our other PCs made joins our record (GK.MergeMine), as
--- far as two guildies say it (VouchFor).
local function OnRelayedBoard(sender, f)
    local who = GuildieKey(GK.Clean(f[3], 64))
    if not who or who == sender then return end
    heard["r:" .. who] = GetTime()
    if LIB.IsMyStoredName(who) then
        local parts = ReadParts(f[24])
        parts = parts and VouchFor(sender, parts)
        if parts and GK.MergeMine(parts) then GK.SendBoard() end
        return
    end
    -- the name this character had before a rename: its score is ours now, and a guildie who still keeps its row
    -- would put it back on our board (#35)
    if GK.IsRenamedFrom and GK.IsRenamedFrom(who) then return end
    heard["b:" .. who] = GetTime()
    if GK.Store().board[who] then return end
    local r = ApplyBoard(who, f, 1)
    if not r then return end
    r.t = math.min(time(), Int(f[21], 0, 2 ^ 31) or time())
    ApplyAssists(r, f[22], f[23])
    -- field 24: the row's parts; empty for a row without, as its owner told it; "~" for one that came to
    -- the relayer by way of an older client; missing when the relayer is an older client
    r.parts = ReadParts(f[24])
    if r.parts then Total(r) else r.via = (f[24] == nil or f[24] == "~") or nil end
end

-- The spree each guildie last told us in a K, in memory only: their D ends it. Not kept in saved data, so
-- a guildie's spree from before our login is unknown to us, and its end is not announced.
local lastSpree = {}

--- A kill of the guild's, and so an end to that enemy's count of us. K carries the spree as its field 13; an
--- older client sends none, and then there is no milestone to tell. K is never passed on (no R or O for
--- it, and the answer to a Q holds none), so every K is a live one: a login's replay can't announce twice.
-- ---------------------------------------------------------------------------
-- The War Map's Guild view: who holds which zone (Core/WarRecord.lua, GK.WarGuild)
-- ---------------------------------------------------------------------------
-- Each guildmate's kills and assists, and deaths, per zone of the War Map: all time and this month, and when their first
-- kill or assist there was. Each of us says our own (W: at our login, and to whoever asks after our last fight), and
-- the K, H and D heard since count on from it; a G said again counts for a guildmate on an older version, which says
-- no W. A W's counts are the whole, so it only ever raises ours: a K heard before it is in it. "Both" (the owner,
-- 2026-12-17): full from the first day for whoever runs this version, and from now on for the rest. The worst case
-- is MAX_BOARD guildmates of 43 zones, six numbers each.
War.PER_MSG = 15      -- zones in one W: 15 of "1413,12,3,4,1,1765432100" is about 430 of OnMessage's 600
War.MSGS = 3          -- W's in a whole count: 43 zones

function War.Ground()
    local s = GK.Store()
    if type(s.war) ~= "table" then s.war = {} end
    return s.war
end

--- The guildmates' ground: { [name] = { z = { [zone] = { k, d, wk, wd, f } }, wid = the round of wk and wd, c = class,
--- at = when last heard, said = they said their own W } }. The made-up guildmates of /grudge debug warmap instead
--- while they are on (Debug.lua).
function GK.WarMates() return GK.warFakeGuild or War.Ground() end

function War.Of(who, make)
    local g = War.Ground()
    local e = g[who]
    if type(e) == "table" and type(e.z) == "table" then return e end
    if not make or Count(g) >= MAX_BOARD then return nil end
    e = { z = {}, wid = GK.RoundId(), at = time() }
    g[who] = e
    return e
end

--- A guildmate's round, started over on the 1st (GK.RoundId).
function War.Round(e)
    local round = GK.RoundId()
    if e.wid ~= round then
        for _, z in pairs(e.z) do
            if type(z) == "table" then z.wk, z.wd = 0, 0 end
        end
        e.wid = round
    end
end

function War.Zone(e, id)
    local z = e.z[id]
    if type(z) ~= "table" then
        z = { k = 0, d = 0, wk = 0, wd = 0 }
        e.z[id] = z
    end
    return z
end

War.due = false
--- The War Map is drawn again once for a burst of W's (a login brings one from everyone online).
function War.Changed()
    if War.due then return end
    War.due = true
    C_Timer.After(0.5, function()
        War.due = false
        LIB.Fire("GK_WAR_GUILD")
    end)
end

--- A guildmate's kill or assist ("k"), or death ("d"), in zone id, at its time (now, as it happened, or a G's own).
function War.Count(who, id, kind, at)
    if not (GK.WarIsZone and GK.WarIsZone(id)) then return end
    local e = War.Of(who, true)
    if not e then return end
    War.Round(e)
    local z = War.Zone(e, id)
    at = at or time()
    local this = at >= GK.RoundStart() and 1 or 0     -- a G said again may be from before the 1st
    if kind == "k" then
        z.k, z.wk = z.k + 1, z.wk + this
        if not z.f or at < z.f then z.f = at end
    else
        z.d, z.wd = z.d + 1, z.wd + this
    end
    e.at = time()
    War.Changed()
end

--- The zone a K, H, D or G was in: the War Map's own its sender put after it, else its zone's name read here (a
--- name in the sender's language is one we may not know).
function War.ZoneField(id, zone)
    id = Int(id, 1, 1e6)
    if id then return id end
    return zone and GK.WarZoneOf and GK.WarZoneOf({ z = zone }) or nil
end

local function OnKill(sender, f)
    local name = GK.PlayerKey(GK.Clean(f[3], 64))
    if not name then return end
    local c, r, l = GK.ValidClass(f[4]), GK.Clean(f[5], 20), GK.ValidLevel(f[6])
    local zone = GK.Clean(f[7], 40)
    Scored(sender, zone)                          -- their B after this may be a new title (RankedUp)
    War.Count(sender, War.ZoneField(f[17], zone), "k")
    AddFeed({ t = time(), who = sender, kind = "K", n = name, c = c, l = l,
        z = zone, p = Int(f[8], 0, 100), av = GK.LocalKey(GK.Clean(f[9], 64)) })
    GK.NoteSlain(sender, name, c, r, l, Int(f[10], 1, 1e6))
    KeepLook(name, f[11], f[12])
    GK.NoteEnemyGuild(name, f[16])                -- their guild, from a client that knew it (2026-11-22)
    local spree = Int(f[13], 0, 1e5)
    if spree and (lastSpree[sender] or Count(lastSpree) < MAX_SPREES) then
        local before = lastSpree[sender] or 0
        lastSpree[sender] = spree
        -- only a spree that moved: a kill worth nothing sends the same number again. A lower one started
        -- over on a death whose D we missed, and its milestones count again.
        local tier, key = GK.SpreeTier(spree)
        if tier and spree ~= before then
            LIB.Fire("GK_SPREE", sender, spree, tier, false, key, zone)     -- where: a guildie's only in my zone
            GK.SpreeNews("S", sender, { key = name, c = c, l = l }, zone, spree, tier)
        end
    end
    local tormented = GK.TormentorEnded(name)
    if tormented then
        LIB.Fire("GK_TORMENTOR", sender, GK.Show(name), tormented, false, zone)
        GK.SpreeNews("M", sender, { key = name, c = c, l = l }, zone, tormented)
    end
    -- their Revenge: field 14 says it was one, 15 how often that enemy has killed them, 10 how often they
    -- got that enemy (this kill too). Nothing from an older client, nor when a field does not read.
    local times, deaths = Int(f[10], 1, 1e6), Int(f[15], 0, 1e6)
    if f[14] == "1" and times and deaths then
        LIB.Fire("GK_REVENGE", sender, GK.Show(name), times, deaths, false, name, c, zone)
    end
end

local function OnAssist(sender, f)
    local name = GK.PlayerKey(GK.Clean(f[3], 64))
    if not name then return end
    Scored(sender, GK.Clean(f[7], 40))
    War.Count(sender, War.ZoneField(f[9], GK.Clean(f[7], 40)), "k")
    AddFeed({ t = time(), who = sender, kind = "H", n = name, c = GK.ValidClass(f[4]), l = GK.ValidLevel(f[6]),
        z = GK.Clean(f[7], 40), p = Int(f[8], 0, 100) })
end

local function OnDeath(sender, f)
    local name = GK.PlayerKey(GK.Clean(f[3], 64))
    local times = Int(f[8], 1, 100000)
    if not (name and times) then return end
    local c, l = GK.ValidClass(f[4]), GK.ValidLevel(f[6])
    local zone = GK.Clean(f[7], 40)
    War.Count(sender, War.ZoneField(f[12], zone), "d")
    GK.NoteWanted(sender, name, c, GK.Clean(f[5], 20), l, times)
    GK.OrderLevel(name, nil, l)                    -- a guildie who died to them saw their level
    AddFeed({ t = time(), who = sender, kind = "D", n = name, c = c, l = l, z = zone })
    KeepLook(name, f[9], f[10])
    GK.NoteEnemyGuild(name, f[11])                -- their guild, from a client that knew it (2026-11-22)
    GK.TormentorGrew(name)
    local spree = lastSpree[sender]
    if spree then
        if spree >= GK.SPREE_MIN then
            LIB.Fire("GK_SPREE_ENDED", sender, spree, GK.Show(name), false, zone)
            GK.SpreeNews("E", sender, { key = name, c = c, l = l }, zone, spree)
        end
        lastSpree[sender] = 0
    end
end

--- An order as its poster sends it (C, base 0), or as another guildie passes it on while the poster is
--- away (O, relayed, base 1: the poster's name comes first). A relay only brings an order we don't have,
--- or moves one we have forward - closed, and by whom if we didn't know. Nothing else about an order we
--- have is a relay's to say: that is the poster's.
local function ApplyOrder(by, f, base, relayed)
    local function Field(i) return f[base + i] end
    local id = Int(Field(3), 1, 2 ^ 31)
    local name = GK.PlayerKey(GK.Clean(Field(4), 64))
    local state = STATES[Field(12)] and Field(12) or nil
    if not (id and name and state) then return end
    KeepLook(name, Field(16), Field(17))
    local s, now = GK.Store(), time()
    local key = by .. "#" .. id
    heard[key] = GetTime()
    local o = s.orders[key]
    local fresh = not o
    if fresh then
        -- One of this account's other characters' (GK.db.alts) that we don't have is one this account let go: the
        -- store is theirs too (GK.Store), so a guildmate's old copy must not bring it back as new, with a letter (#126).
        -- The character playing is OnRelayedOrder's to turn away (LIB.IsMyStoredName), whatever the spelling.
        if relayed and type(GK.db.alts) == "table" and GK.db.alts[by] and by ~= GK.MyAltKey() then return end
        -- an open order that has run out while its poster was away brings nothing. One with gold, or Kill on sight,
        -- goes out two weeks on each time its poster says it (GK.WireExp): passed on, it lasts two weeks after that.
        if relayed and state == "o" and (Int(Field(11), 0, 2 ^ 31) or 0) < now then return end
        if state == "o" then
            local open = 0
            for _, x in pairs(s.orders) do
                if x.by == by and x.state == "o" then open = open + 1 end
            end
            if open >= MAX_OPEN_PER_POSTER then return end
            -- a poster who has owed a bounty past three days with no word of paying posts nothing new (#18)
            if #GK.Unpaid(by, now) > 0 then return end
            if s.shut and s.shut[key] then return end     -- closed, and let go since: never open again
            if not OpenRoom(s) then return end
        end
        o = { key = key, id = id, by = by, state = state }
        s.orders[key] = o
    end
    if fresh or not relayed then
        o.n = name
        o.c, o.r = GK.ValidClass(Field(5)), GK.Clean(Field(6), 20)
        -- the poster's level for them, unless we know a higher: they may not have heard who saw them since
        RaiseLevel(o, GK.ValidLevel(Field(7)))
        local guid = Field(8)
        o.guid = (type(guid) == "string" and guid:match("^Player%-%d+%-%x+$")) and guid or o.guid
        o.reward = Int(Field(9), 0, MAX_REWARD) or 0
        o.t = math.min(Int(Field(10), 0, 2 ^ 31) or now, now)
        o.exp = math.max(math.min(Int(Field(11), 0, 2 ^ 31) or (now + ORDER_DAYS * GK.DAY), now + 14 * GK.DAY), o.t)
        o.note = GK.Clean(Field(14), 80)
        -- r or c: the poster's death posted it. Read every time, not only the first: an order its poster
        -- has since edited by hand arrives without it, and is an ordinary order from then on.
        o.auto = (Field(15) == "r" or Field(15) == "c") and Field(15) or nil
        -- Kill on sight (#122), 2 when it is up again after a kill (GK.StandAgain); nothing from an older client
        o.onSight = (Field(19) == "1" or Field(19) == "2") or nil
        o.upAgain = Field(19) == "2" or nil
    end
    -- taken down when its poster left the guild (GK.LeftGuild), and now their own word that it is open: they are in
    -- the guild after all, or back in it. A relay's word is not theirs.
    if o.left and o.state == "x" and state == "o" and not relayed then
        o.state, o.left, o.doneAt, o.late = "o", nil, nil, nil
    end
    local was = o.state
    -- Never backwards: an "open" from a poster who hasn't heard of the kill yet doesn't reopen it.
    if STATES[state] >= STATES[was] then o.state = state end
    if was ~= "p" and o.state == "p" then SaidPaid(o, by) end        -- the poster's word that the whole is paid
    -- the poster says who was first, in their spelling of them (GK.LocalKey makes it ours); a relay
    -- only when we had nobody
    local doneBy = GK.LocalKey(GK.Clean(Field(13), 64))
    if doneBy and o.state ~= "o" and (not relayed or not o.doneBy) then o.doneBy = doneBy end
    -- closed, and we never heard it close (its F: OnFulfil): when is not ours to say, so the time is when
    -- we came to hear of it - late, which keeps a row from saying "2 min ago" of a kill from yesterday
    if o.state ~= "o" and not o.doneAt then o.doneAt, o.late = now, true end
    -- when it was got, if the poster heard (the poster's word stands; a relay only where we have none)
    local killed = ReadKilled(Field(18), o)
    if killed and (not relayed or not o.killedAt) then o.killedAt = killed end
    Touched()
    Trim(s)
    -- The poster still calls it open, and our kill fulfilled it: they were away when it happened, and
    -- nobody else may tell them (OnRelayedOrder takes no order of theirs from a third). So we say it
    -- again, at most once a minute - every answer to a login carries their orders.
    if not relayed and state == "o" and o.state == "d" and o.doneBy == LIB.Me() and o.by ~= o.doneBy then
        local last = resaid[o.key]
        if not last or GetTime() - last > RESAY_GAP then
            resaid[o.key] = GetTime()
            Send(Msg("F", PROTO, o.by, o.id, DonePlace(o), HelpersText(o), o.killedAt))
        end
    end
    -- Kill on sight up again after a kill (GK.StandAgain): the kill was the news, and the letter
    if fresh and o.state == "o" and not o.upAgain then
        -- the news is what happened while you were here: an order passed on to you is a letter, not news
        if not relayed then
            AddFeed({ t = now, who = by, kind = "C", n = o.n, c = o.c, l = o.l, p = o.reward, au = o.auto and true or nil })
        end
        if GK.db.letters and GK.OrderLoud(o) then GK.OrderLetter(o) end
    elseif was == "o" and (o.state == "d" or o.state == "p") and o.doneBy and o.doneBy ~= LIB.Me()
        and o.pot and (o.pot[LIB.Me()] or 0) > 0 then
        -- a share of ours in an order fulfilled while we were away: the letter its F would have brought
        GK.CompleteLetter(o)
        Owing(o)
    end
end

local function OnOrder(sender, f) ApplyOrder(sender, f, 0, false) end

--- An order passed on by a guildie while its poster is away (O). Never one of ours - we know our own,
--- and a relay must not make us adopt one - and never the sender's own, which they send as a C.
local function OnRelayedOrder(sender, f)
    local poster = GuildieKey(GK.Clean(f[3], 64))
    if not poster or poster == sender or LIB.IsMyStoredName(poster) then return end
    ApplyOrder(poster, f, 1, true)
end

--- The order a message names by its poster and id. The sender writes the poster as THEY know them, with
--- their own realm on the live servers (GK.LocalKey); an order is only ever filed under its poster as we
--- know them, so the one already filed under that name is the one meant.
local function OrderNamed(poster, id)
    if not (poster and id) then return nil end
    local orders = GK.Store().orders
    local o = orders[poster .. "#" .. id]
    if o then return o end
    local ours = GK.LocalKey(poster, function(k) return orders[k .. "#" .. id] ~= nil end)
    -- no key for that name at all (a poster written "-"): no order, not a Lua error on every such message
    -- (the validation audit's H16, 2026-11-28)
    if not ours then return nil end
    return orders[ours .. "#" .. id]
end

local function OnFulfil(sender, f)
    local o = OrderNamed(GK.Clean(f[3], 64), Int(f[4], 1, 2 ^ 31))
    if not o then return end
    if o.state ~= "o" then                           -- the first one we hear of wins
        -- but the hunter's F said again (at our login) tells when, for an order we only heard was closed: the
        -- hunter is where the time comes from, so their word goes over a relay's
        if o.doneBy == sender then o.killedAt = ReadKilled(f[7], o) or o.killedAt end
        return
    end
    o.state, o.doneBy, o.doneAt, o.doneZone = "d", sender, time(), GK.Clean(f[5], 40)
    o.killedAt = ReadKilled(f[7], o)
    o.helpers = ReadHelpers(f[6], sender)
    Touched()
    AddFeed({ t = o.doneAt, who = sender, kind = "F", n = o.n, c = o.c, l = o.l, p = o.reward, z = o.doneZone,
        own = o.by == sender or nil, h = o.helpers })
    -- for whatever tells it as it happens (Announce.lua). A guildie's, always: the F of our own kill finds
    -- the order closed already (GK.Fulfil), and so does one said a second time. Got with you there: yours
    -- too (mine), as it is on your profile below.
    LIB.Fire("GK_ORDER_DONE", sender, o.helpers, o.n, (GK.Pot(o)), Helped(o) or nil, o.c, o.doneZone, GK.OrderConcerns(o) or nil)
    local me = LIB.Me()
    local share = (o.by == me and (o.reward or 0)) or (o.pot and o.pot[me]) or 0
    if o.by == me then SendOrder(o) end               -- the poster's word settles who was first
    -- got with you there: yours too, on your profile as on the killer's (not your own order: GK.Fulfil)
    if Helped(o) and o.by ~= me then
        GK.char.done = (GK.char.done or 0) + 1
        GK.char.won = (GK.char.won or 0) + GK.DueTo(o, me)
        GK.SendBoard()
    end
    -- yours, backed by you, or got with you there
    if o.by == me or share > 0 or Helped(o) then GK.CompleteLetter(o) end
    if share > 0 then Owing(o) end
    if o.by == me then GK.StandAgain(o) end          -- Kill on sight: up again (#122)
end

local function OnPot(sender, f)
    local copper = Int(f[5], 0, MAX_REWARD)
    local o = OrderNamed(GK.Clean(f[3], 64), Int(f[4], 1, 2 ^ 31))
    if not (o and copper) or sender == o.by then return end
    -- A share stays as it was promised once the order has closed: the kill was made for that pot.
    if o.state ~= "o" and o.pot and o.pot[sender] then return end
    o.pot = o.pot or {}
    if copper == 0 then TookOut(o, sender) end          -- also of a share we never heard of: a P may bring it yet
    if not o.pot[sender] and Count(o.pot) >= MAX_BACKERS then return end
    heard["t:" .. o.key .. ":" .. sender] = GetTime()
    local was = o.pot[sender]
    o.pot[sender] = copper > 0 and copper or nil
    if copper > 0 and not was then
        AddFeed({ t = time(), who = sender, kind = "T", n = o.n, c = o.c, l = o.l, p = copper })
    end
end

--- A guildie's share of an open order's pot, passed on by another while that backer is away (P). The
--- poster's own answer brings the order but not what others put in it, so a bounty read 50s that was 70s
--- once the backer of the other 20s had logged out. Only a share we have none of, on an open order we
--- have: never over what we have - the backer's own word or a copy as good, their taking it out included
--- (TookOut) - and never ours, the poster's or the sender's own, which come as the order and as a T. Not news:
--- it was before our time.
local function OnRelayedPot(sender, f)
    local o = OrderNamed(GK.Clean(f[3], 64), Int(f[4], 1, 2 ^ 31))
    local backer = GuildieKey(GK.Clean(f[5], 64))
    local copper = Int(f[6], 1, MAX_REWARD)
    if not (o and backer and copper) or o.state ~= "o" then return end
    if backer == sender or backer == o.by or LIB.IsMyStoredName(backer) then return end
    heard["t:" .. o.key .. ":" .. backer] = GetTime()
    o.pot = o.pot or {}
    if o.tookOut and o.tookOut[backer] then return end
    if o.pot[backer] or Count(o.pot) >= MAX_BACKERS then return end
    o.pot[backer] = copper
end

--- Y: the sender paid a hunter their part (the hunter named), or - from an older client - a backer paid it
--- all. Only the payer's own payments, and only to someone who got the target.
local function OnSharePaid(sender, f)
    local o = OrderNamed(GK.Clean(f[3], 64), Int(f[4], 1, 2 ^ 31))
    if not (o and o.doneBy) then return end
    local given = Given(o, sender)
    if given <= 0 then return end
    local named = f[5] ~= nil and f[5] ~= ""
    if named then
        local hunter = GuildieKey(GK.Clean(f[5], 64))
        local part = hunter and GK.Part(o, given, hunter) or 0
        if part <= 0 or GK.IsPaid(o, sender, hunter) then return end
        MarkPaidTo(o, sender, hunter)
        if sender ~= o.by and AllPaid(o, sender) then
            o.paid = o.paid or {}
            o.paid[sender] = true
        end
        NoteDispute(o, sender, hunter)                -- the hunter had said not received
    else
        if sender == o.by or (o.paid and o.paid[sender]) then return end
        o.paid = o.paid or {}
        o.paid[sender] = true
        SaidPaid(o, sender)
        for _, h in ipairs(GK.Hunters(o)) do NoteDispute(o, sender, h) end
    end
    GK.Changed()
end

--- I: a hunter's word on what came to them from one who owes them (#18). Only a hunter's own word, about a payer
--- whose part is theirs.
local function OnGot(sender, f)
    local o = OrderNamed(GK.Clean(f[3], 64), Int(f[4], 1, 2 ^ 31))
    local payer = GuildieKey(GK.Clean(f[5], 64))
    local s = f[6]
    if not (o and o.doneBy and payer) or (s ~= "r" and s ~= "n") or payer == sender then return end
    if GK.Part(o, Given(o, payer), sender) <= 0 then return end
    if not SetGot(o, payer, sender, s) then return end
    if s == "n" then NoteDispute(o, payer, sender) else EndDispute(o, payer, sender) end
end

local function OnSighting(sender, f)
    local o = OrderNamed(GK.Clean(f[3], 64), Int(f[4], 1, 2 ^ 31))
    if not o or o.state ~= "o" then return end
    local zone = GK.Clean(f[5], 40)
    -- Where they stood: a map and a spot on it, all three or none. A map id is any positive number the
    -- client knows; nothing outside the map's own square is a place.
    local m, x, y = Int(f[7], 1, 1e6), Int(f[8], 0, 1000), Int(f[9], 0, 1000)
    if not (m and x and y) then m, x, y = nil, nil, nil end
    o.seen = { by = sender, z = zone, t = time(), l = GK.ValidLevel(f[6]), m = m, x = x, y = y }
    GK.OrderLevel(o.n, o.guid, o.seen.l)           -- and the level they were seen at, on every order on them
    -- Everyone hears where: nobody takes an order, every guildie is the hunter (the owner, 2026-11-07).
    if not GK.OrderLoud(o) then return end
    GK.WarnAs("alertNear", ("%s saw %s%s"):format(GK.Show(sender), GK.Show(o.n), zone and (" in " .. zone) or ""), false)
end

-- ---------------------------------------------------------------------------
-- The answer to a login
-- ---------------------------------------------------------------------------
-- A guildie who logs in asks (Q), and everyone answers with what is theirs: their score, their orders,
-- what they put in others' pots (SayOwn; a little after, whoever asked says theirs too, SayOwnAtLogin).
-- That alone lost what belonged to someone who was away: an order whose
-- poster had logged out never reached a guildie who logged in after it was posted, and neither did the
-- poster's score ("påse at ... informasjon ikke blir borte om en person logger ut", the owner,
-- 2026-11-07). So an answer also passes on the open orders, the shares in their pots and the board's
-- rows it knows of others, as O, P and R: only what nobody has said since the ask, checked again as each
-- one goes, so the guild's answers don't all say the same thing.
--
-- And it is paced. LibForever drops a sender's messages past 30 in 10 seconds (WithinBudget), and one
-- answer could run past that before - its tail was lost. Two a second is twenty in ten, with room left
-- for a kill or a death, which still go out at once.
local PACE = 0.5               -- seconds between two messages of an answer
local MAX_PACED = 120
local RELAY_ORDERS, RELAY_SHARES, RELAY_ROWS = 30, 30, 25
local RELAY_ORDERS_FEW = 60      -- where only a few of us pass them on (GK.GuildOnline), each more
local RELAY_CLOSED = 2 * GK.DAY  -- a closed order is passed on this long, so an open copy elsewhere closes
local REPLY_GAP = 30           -- one answer per this long, however many log in
local OWN_AFTER = REPLY_GAP + 15        -- after our ask, when we say ours: the answers are in by then

local paced, pacing = {}, false
local function Drain()
    while #paced > 0 do
        local text = table.remove(paced, 1)()
        if text then
            Send(text)
            C_Timer.After(PACE, Drain)
            return
        end
    end
    pacing = false
end

--- Send what make() returns, in turn, PACE apart; make() returns nil for what is no longer worth it.
local function Paced(make)
    if #paced >= MAX_PACED then return end
    paced[#paced + 1] = make
    if not pacing then
        pacing = true
        C_Timer.After(0, Drain)
    end
end

local function Shuffle(list)
    for i = #list, 2, -1 do
        local j = math.random(i)
        list[i], list[j] = list[j], list[i]
    end
    return list
end

local askedAt, replyAfter, replyDue = 0, 0, false
local ownAfter, ownDue = 0, false
-- Everyone online answered every login: 561 messages for one with 80 online, 158 of them in one second (simulated,
-- 2026-11-22). Over SMALL_GUILD online about RELAYERS of us pass the guild's on, and each says their own - which
-- only they can say - at most once in two seconds for every one online.
local SMALL_GUILD, RELAYERS = 25, 8
local TALKED_FOR, MAX_TALKERS = 600, 2000
local talked, talkers = {}, 0

local function Talked(sender)
    if not talked[sender] then
        if talkers >= MAX_TALKERS then return end
        talkers = talkers + 1
    end
    talked[sender] = GetTime()
end

--- About how many of the guild are online: the client's count (as the guild tab reads it, GuildTab.lua), or
--- whoever has talked here in ten minutes where that is more (the count can be 0 until the client has a roster,
--- and nobody asks the game for one). GK.Lib's roster can't be counted: it answers by name.
function GK.GuildOnline()
    local now, heardOf, online = GetTime(), 0, 0
    for who, at in pairs(talked) do
        if now - at > TALKED_FOR then
            talked[who] = nil
            talkers = talkers - 1
        else
            heardOf = heardOf + 1
        end
    end
    if GetNumGuildMembers then
        local ok, _, n = pcall(GetNumGuildMembers)
        if ok and type(n) == "number" and not GK.Secret(n) then online = n end
    end
    return math.max(heardOf, online)
end

--- How long after an answer of our own the next may come, and over how long the answers to one ask spread.
--- A spread of its own for each, or the guild would answer in waves.
function GK.AnswerGap()
    local online = GK.GuildOnline()
    if online <= SMALL_GUILD then return 30 end
    return math.max(30, online * 2) * (0.75 + math.random() * 0.5)
end
function GK.AnswerSpread()
    local online = GK.GuildOnline()
    if online <= SMALL_GUILD then return 4 end
    return math.max(8, math.min(60, online / 4))
end
local askers = {}               -- who asked since the last answer: each gets their own row back, first

local function RowText(who, r)
    return Msg("R", PROTO, who, r.p, r.k, r.d, r.l, r.c, r.wp, r.wk, r.wd, r.wid, r.st, r.bs, r.od, r.ow,
        r.nm, r.nt, r.rf, r.sx, r.t, r.a, r.wa, PartsText(r.parts) or (r.via and "~" or ""))
end

--- Whether this is the one PC this character is played on, as far as the guild knows: their other PCs come back
--- with our row in the answers ("One character, more than one PC"). A PC that has another beside it may hold
--- bounties from before they were changed there, and said unasked they undid the change for the whole guild. With
--- sharing off no mark of ours goes out, so nobody could tell us.
local function OnlyPC()
    return GK.SharesScore() and type(GK.char.parts) == "table" and not next(GK.char.parts)
end

-- ---------------------------------------------------------------------------
-- What a login missed
-- ---------------------------------------------------------------------------
-- A kill or a death was heard only by who was online then (K and D are never passed on, OnKill), so a guildie away
-- at the time had none of it, in the News or on the versus page: "alles addon bør jo bli oppdatert på en måte når
-- man logger inn, så man får nyeste informasjonen ... ellers funker i hvert fall ikke versus" (the owner,
-- 2026-11-24, after a friend's versus page showed three fights the owner's never did). So each of us online answers
-- a login with our OWN kills and deaths since the asker was last here (G), at most the last CATCH_UP and
-- MAX_CAUGHT of them, and our own count against each of the guild on watch we fought since (V). Nobody passes on
-- another's. So a guildie away at our login could not answer it, and at their own login said nothing of theirs
-- unasked: we never heard their kills from before. Now each of us says the last CATCH_UP of ours at our login too,
-- for whoever logged in while we were away ("Bygg det først", the owner, 2026-11-25) - but a /reload says nothing
-- again: on within LOGIN_GAP of when we were last online, all who are on now heard us then. Nothing of it is
-- announced - it is old news - and a line already heard, live or in another answer, is not taken again
-- (FeedCaughtUp).
-- The versus page wants every fight between the two guilds ("vi vil prøve å få alle kamper mellom vår guild og
-- versus guilden", the owner, 2026-11-25), and "since you were last here" lost the ones from while the asker was
-- away and we were not. So, for the guild on watch, every answer and every login says our count against each of
-- them (the newest MAX_TOTALS) and our newest OLD_FIGHTS fights against them, however old: a count only ever goes up
-- where it lands and a fight is taken once, so saying them again costs nothing.
local CATCH_UP, MAX_CAUGHT, MAX_TOTALS = 12 * 3600, 10, 40
local OLD_FIGHTS = 20                -- as many as the versus page keeps (MAX_FIGHTS)
local LOGIN_GAP = 15 * 60            -- the sweep keeps when we were last online to ten minutes: a /reload is inside
local SAME_LINE = 120                -- a line heard live and the same said again: one, the clocks a little apart
local CAUGHT_FOR, MAX_SENDERS = 900, 500
local caughtFrom, caughtCount = {}, 0 -- [sender] = { g, v, at }: what we took from them this quarter of an hour
local wantSince                      -- the earliest a guildie who asked since our last answer was here (OnAsk)
local missedSince                    -- when we were last online, for our own ask (Ask)

--- Whether a sender may say one more of this kind (g: a line, v: a count) this quarter of an hour.
local function Allowed(sender, kind, most)
    local now = GetTime()
    local c = caughtFrom[sender]
    if not c or now - c.at > CAUGHT_FOR then
        if not c then
            if caughtCount >= MAX_SENDERS then
                wipe(caughtFrom)
                caughtCount = 0
            end
            caughtCount = caughtCount + 1
        end
        c = { g = 0, v = 0, w = 0, at = now }
        caughtFrom[sender] = c
    end
    if c[kind] >= most then return false end
    c[kind] = c[kind] + 1
    return true
end

--- A guildie's count with an enemy, from what they said again: only ever up, as the count only grows. A K or D
--- heard live while this waited said a newer one.
local function RaiseSlain(who, key, c, r, l, times)
    local e = GK.Store().slain[key]
    if e and (tonumber(e.by[who]) or 0) >= times then return end
    GK.NoteSlain(who, key, c, r, l, times)
end

local function RaiseWanted(who, key, c, r, l, times, at)
    local w = GK.Store().wanted[key]
    if w and (tonumber(w.victims[who]) or 0) >= times then return end
    GK.NoteWanted(who, key, c, r, l, times, at)
end

--- A line said again into the feed, by its time, unless we have it: one heard live within SAME_LINE of it, or the
--- same said again before (to the second). Older than a full feed's last, it goes where fights are kept.
local function FeedCaughtUp(e)
    local s = GK.Store()
    for _, kept in ipairs({ s.feed, s.fights or {} }) do
        for _, x in ipairs(kept) do
            if x.who == e.who and x.kind == e.kind and GK.SameName(x.n, e.n) then
                local apart = math.abs((x.t or 0) - e.t)
                if apart == 0 or (not x.late and apart <= SAME_LINE) then return false end
            end
        end
    end
    local feed = s.feed
    local at = #feed + 1
    for i, x in ipairs(feed) do
        if (x.t or 0) < e.t then
            at = i
            break
        end
    end
    if at > MAX_FEED then
        KeepFight(s, e)
        return true
    end
    table.insert(feed, at, e)
    for i = #feed, MAX_FEED + 1, -1 do
        local gone = feed[i]
        feed[i] = nil
        KeepFight(s, gone)
    end
    return true
end

--- G: a kill or a death of the sender's, said again. Theirs alone (who is the sender), within CATCH_UP - or older, a
--- fight against the guild on watch, for the versus page - and nothing announced: no toast, no spree, no letter.
local function OnCaughtUp(sender, f)
    local kind = f[3]
    if kind ~= "K" and kind ~= "D" then return end
    local name = GK.PlayerKey(GK.Clean(f[4], 64))
    local now = time()
    local t = Int(f[9], 0, now + 60)
    if not (name and t) then return end
    local watched = GK.WatchedGuild and GK.WatchedGuild()
    if t < now - CATCH_UP - 600 and not (watched and GK.SameGuild(f[10], watched)) then return end
    if not Allowed(sender, "g", 2 * (MAX_CAUGHT + OLD_FIGHTS)) then return end
    t = math.min(t, now)
    local c, r, l = GK.ValidClass(f[5]), GK.Clean(f[6], 20), GK.ValidLevel(f[7])
    GK.NoteEnemyGuild(name, f[10])
    local times = Int(f[11], 1, 1e6)
    if times and kind == "K" then RaiseSlain(sender, name, c, r, l, times) end
    if times and kind == "D" then RaiseWanted(sender, name, c, r, l, times, t) end   -- at its own time
    local zone = GK.Clean(f[8], 40)
    local new = FeedCaughtUp({ t = t, who = sender, kind = kind, n = name, c = c, l = l, z = zone,
        p = kind == "K" and Int(f[12], 0, 100) or nil, late = true })
    -- the War Map's count, for a guildmate on an older version: one on this one said it all in their W
    local e = War.Of(sender)
    if new and not (e and e.said) then War.Count(sender, War.ZoneField(f[13], zone), kind == "K" and "k" or "d", t) end
end

--- W: a guildmate's whole count per zone, of their own fights. Only ever raises ours.
function War.On(sender, f)
    local wid = Int(f[3], 0, 2 ^ 31)
    if not (wid and GK.WarIsZone) or not Allowed(sender, "w", 2 * War.MSGS) then return end
    local e = War.Of(sender, true)
    if not e then return end
    War.Round(e)
    local fresh, now = wid == e.wid, time()
    e.c = GK.ValidClass(f[4]) or e.c
    for i = 5, 4 + War.PER_MSG do
        local s = f[i]
        if not s or #s > 60 then break end
        local id, k, d, wk, wd, first = s:match("^(%d+),(%d+),(%d+),(%d+),(%d+),(%d*)$")
        id, k, d, wk, wd = Int(id, 1, 1e6), Int(k, 0, 1e6), Int(d, 0, 1e6), Int(wk, 0, 1e6), Int(wd, 0, 1e6)
        first = Int(first, 0, now + 60)
        if id and k and d and wk and wd and GK.WarIsZone(id) then
            local z = War.Zone(e, id)
            z.k, z.d = math.max(z.k, k), math.max(z.d, d)
            if fresh then z.wk, z.wd = math.max(z.wk, wk), math.max(z.wd, wd) end
            if first and k > 0 and (not z.f or first < z.f) then z.f = first end
        end
    end
    e.at, e.said = now, true
    War.Changed()
end

--- V: the sender's count against one of a guild, for the versus page: their kills of them and deaths to them.
local function OnTotals(sender, f)
    local name = GK.PlayerKey(GK.Clean(f[3], 64))
    local guild = GK.ValidGuildName and GK.ValidGuildName(f[7])
    if not (name and guild) or not Allowed(sender, "v", 2 * MAX_TOTALS) then return end
    local c, r, l = GK.ValidClass(f[4]), GK.Clean(f[5], 20), GK.ValidLevel(f[6])
    GK.NoteEnemyGuild(name, guild)
    local k, d = Int(f[8], 0, 1e6), Int(f[9], 0, 1e6)
    if k and k > 0 then RaiseSlain(sender, name, c, r, l, k) end
    if d and d > 0 then RaiseWanted(sender, name, c, r, l, d, false) end   -- a count: no death, no time
end

--- Ours, for the guildies who asked since our last answer: our kills and deaths since the earliest of them was
--- here (from our own log, at most the last CATCH_UP and MAX_CAUGHT of them); and for the guild on watch, our older
--- fights against them and our count against each of them, whoever asked. Only with our score shared, as the K and
--- D themselves; where only in Normal. since: from when, at our own login (SayOwn), where nobody asked; the asks'
--- are left for the next answer.
local function SayMissed(since)
    if since == nil then
        since = wantSince
        wantSince = nil
    end
    if not since or not GK.SharesScore() then return end
    local guild = GK.WatchedGuild and GK.WatchedGuild()
    local from, sent, old = math.max(since, time() - CATCH_UP), 0, 0
    for _, e in ipairs(GK.char.log) do                  -- the newest first
        if sent >= MAX_CAUGHT and old >= OLD_FIGHTS then break end
        if (e.k == "K" or e.k == "D") and type(e.n) == "string" then
            local new = (e.t or 0) > from
            -- older than that: only a fight against the guild on watch, for the versus page
            local fight = not new and guild and GK.SameGuild(GK.EnemyGuild(e.n), guild)
            if (new and sent < MAX_CAUGHT) or (fight and old < OLD_FIGHTS) then
                if new then sent = sent + 1 else old = old + 1 end
                local f = GK.char.foes[e.n]
                local times = f and (e.k == "K" and f.k or f.d) or nil
                Paced(function()
                    -- field 13 since 2026-12-17: the War Map's zone, by its name as the log kept it
                    return War.With(Msg("G", PROTO, e.k, e.n, e.c, e.r, e.l, Place(e.z), e.t, GK.EnemyGuild(e.n), times,
                        e.k == "K" and e.p or nil), War.ZoneHere(e.z))
                end)
            end
        end
    end
    if not guild then return end
    local list = {}
    for key, f in pairs(GK.char.foes) do
        if ((f.k or 0) > 0 or (f.d or 0) > 0) and GK.SameGuild(GK.EnemyGuild(key), guild) then
            list[#list + 1] = { key = key, f = f }
        end
    end
    table.sort(list, function(a, b) return (a.f.last or 0) > (b.f.last or 0) end)
    for i = 1, math.min(#list, MAX_TOTALS) do
        local key, f = list[i].key, list[i].f
        Paced(function() return Msg("V", PROTO, key, f.c, f.r, f.l, guild, f.k or 0, f.d or 0) end)
    end
end

--- Ours on the War Map: our count per zone, War.PER_MSG zones to a W. Only in Normal, as where a kill was.
function War.Say()
    if not (GK.SharesScore() and GK.SharesPlace() and GK.WarTotals) then return end
    local parts = {}
    for id, z in pairs(GK.WarTotals()) do
        parts[#parts + 1] = ("%d,%d,%d,%d,%d,%s"):format(id, z.k, z.d, z.wk, z.wd, z.f and ("%d"):format(z.f) or "")
    end
    if #parts == 0 then return end
    table.sort(parts)
    local head = Msg("W", PROTO, GK.RoundId(), select(2, UnitClass("player")))
    for i = 1, #parts, War.PER_MSG do
        local text = head .. ";" .. table.concat(parts, ";", i, math.min(#parts, i + War.PER_MSG - 1))
        Paced(function() return text end)
    end
end

--- Whether a guildmate who asked may not have our W: one who had never been here, or our last fight was after they
--- were last online.
function War.Wanted()
    if not wantSince then return false end
    if wantSince <= 0 then return true end
    local w, last = GK.WarStore and GK.WarStore(), 0
    local f = w and w.f[#w.f]
    if f and (f.t or 0) > last then last = f.t end
    local e = GK.char.log and GK.char.log[1]
    if e and (e.t or 0) > last then last = e.t end
    return last > wantSince
end

--- What only we may say: the orders we posted, our shares in others' pots or that we took one out, what we
--- fulfilled and what we have paid. In every answer, and at our own login: a relay never changes what a guildie
--- has, so one who was away when we changed a bounty, and back while we were away, learns it from us or not at
--- all. Until 2026-11-22 we said it only when somebody else logged in ("ok, fiks den andre feilen også").
--- atLogin: only where a bounty changes, an open order or a withdrawn one. A kill said again is told as it
--- happens (toast, News), so it stays the answer's.
local function SayOwn(atLogin)
    local me, now, s = LIB.Me(), time(), GK.Store()
    for _, o in pairs(s.orders) do
        local recent = o.state == "o" or now - (o.doneAt or o.t or 0) < ORDER_DAYS * GK.DAY
        if atLogin and o.state ~= "o" and o.state ~= "x" then recent = false end
        if recent then
            if o.by == me then Paced(function() return OrderText(o) end) end
            -- an order of someone else's that our kill fulfilled, said again while it is unpaid: its poster
            -- or a backer may have been away when it happened, and only we may say it (ApplyOrder)
            if o.doneBy == me and o.by ~= me and o.state == "d" then
                Paced(function() return o.state == "d" and Msg("F", PROTO, o.by, o.id, DonePlace(o), HelpersText(o), o.killedAt) or nil end)
            end
            local mine = o.pot and o.pot[me]
            if mine or (o.state == "o" and o.tookOut and o.tookOut[me] and OnlyPC()) then
                Paced(function()
                    -- as it stands when it leaves: changed while this waited, the old amount went out last
                    local copper = o.pot and o.pot[me]
                    return Msg("T", PROTO, o.by, o.id, copper or 0)
                end)
            end
            if mine and o.paid and o.paid[me] then Paced(function() return Msg("Y", PROTO, o.by, o.id) end) end
            -- what we have paid each hunter, while not all of it is: the whole goes as T's Y above, or
            -- as the poster's state
            if (mine or o.by == me) and not (o.paid and o.paid[me]) and not (o.by == me and o.state == "p") then
                for h in pairs(o.paidTo and o.paidTo[me] or {}) do
                    Paced(function() return Msg("Y", PROTO, o.by, o.id, h) end)
                end
            end
            -- what came to us from each who owes us, as a hunter: said again like a Y, so a guildie who was away
            -- when we said it doesn't stop an honest payer's orders (#18)
            for payer, byHunter in pairs(o.got or {}) do
                local w = byHunter[me]
                if w then Paced(function() return Msg("I", PROTO, o.by, o.id, payer, w.s) end) end
            end
        end
    end
    -- our ground on the War Map: at our login, and to whoever asked that may not have it (read before SayMissed
    -- forgets the asks)
    if atLogin or War.Wanted() then War.Say() end
    -- what we say for others last, so a full queue (MAX_PACED) never drops one of our orders for it
    if not atLogin then
        SayMissed()                                     -- what the guildies who asked missed of ours
    elseif type(missedSince) ~= "number" or now - missedSince > LOGIN_GAP then   -- the saved file is data
        SayMissed(now - CATCH_UP)                       -- half a day of ours, for who came while we were away
    end
end

--- Ours at our login, unasked: once the answers have told us of any other PC.
local function SayOwnAtLogin()
    if OnlyPC() then SayOwn(true) end
end

--- passOnly: in a big guild what is others' alone; ours goes by itself (SayOwnSoon).
local function Answer(passOnly)
    local me, now, s, since = LIB.Me(), time(), GK.Store(), askedAt
    if not passOnly then GK.SendBoard() end
    -- whoever asked, their own row with its parts: what their other PCs made, which this PC of theirs may
    -- never have heard ("One character, more than one PC"). Once, by whoever answers first.
    local asking = askers
    askers = {}
    for who in pairs(asking) do
        local r = s.board[who]
        if r and r.parts and who ~= me then
            Paced(function()
                local passed = heard["r:" .. who]
                if (passed and passed >= since) or GK.Store().board[who] ~= r then return nil end
                return RowText(who, r)
            end)
        end
    end
    if not passOnly then SayOwn() end
    -- others' orders, open or lately closed, for whoever asked: in a shuffled order, so two of us
    -- answering at once rarely say the same one at the same moment
    local orders = {}
    for _, o in pairs(s.orders) do
        -- never one taken down when its poster left (GK.LeftGuild): each guildmate decides that from what they saw
        if o.by ~= me and not o.left and (o.state == "o" or now - (o.doneAt or o.t or 0) < RELAY_CLOSED) then
            orders[#orders + 1] = o
        end
    end
    Shuffle(orders)
    for i = 1, math.min(#orders, passOnly and RELAY_ORDERS_FEW or RELAY_ORDERS) do
        local o = orders[i]
        Paced(function()
            if (heard[o.key] or 0) >= since or GK.Store().orders[o.key] ~= o then return nil end
            local rf, sx = LookOf(o.n)
            -- its end as its poster last said it, not put off (GK.WireExp is the poster's): a copy kept open where
            -- nobody heard it close stops going round two weeks after its poster last spoke (#126)
            return Msg("O", PROTO, o.by, o.id, o.n, o.c, o.r, o.l, o.guid, o.reward, o.t, o.exp, o.state,
                o.doneBy, o.note, o.auto, rf, sx, o.killedAt, GK.OnSightField(o))
        end)
    end
    -- what others put in the open orders' pots, ours too: after the orders, so whoever asked has the order
    -- a share is on by the time it comes (they drop a share on an order they don't know). Only what its
    -- backer hasn't said since the ask, and never our own, which went as a T above.
    local shares = {}
    for _, o in pairs(s.orders) do
        if o.state == "o" and o.pot then
            for who in pairs(o.pot) do
                if who ~= me then shares[#shares + 1] = { o = o, who = who } end
            end
        end
    end
    Shuffle(shares)
    for i = 1, math.min(#shares, RELAY_SHARES) do
        local o, who = shares[i].o, shares[i].who
        Paced(function()
            local copper = o.pot and o.pot[who]
            if not copper or o.state ~= "o" or GK.Store().orders[o.key] ~= o
                or (heard["t:" .. o.key .. ":" .. who] or 0) >= since then
                return nil
            end
            return Msg("P", PROTO, o.by, o.id, who, copper)
        end)
    end
    -- others' rows on the board: this week's scorers first, then the best of all time - what a page shows
    local week, rows = GK.WeekId(), {}
    for who, r in pairs(s.board) do
        if who ~= me and not asking[who] and now - (r.t or 0) < BOARD_STALE then rows[#rows + 1] = { who = who, r = r } end
    end
    local function ThisWeek(r) return r.wid == week and (r.wp or 0) or -1 end
    table.sort(rows, function(a, b)
        if ThisWeek(a.r) ~= ThisWeek(b.r) then return ThisWeek(a.r) > ThisWeek(b.r) end
        if (a.r.p or 0) ~= (b.r.p or 0) then return (a.r.p or 0) > (b.r.p or 0) end
        return a.who < b.who
    end)
    for i = 1, math.min(#rows, RELAY_ROWS) do
        local who, r = rows[i].who, rows[i].r
        Paced(function()
            if (heard["b:" .. who] or 0) >= since or GK.Store().board[who] ~= r then return nil end
            return RowText(who, r)
        end)
    end
end

--- Ours, in a big guild: after the ask, and no oftener than GK.AnswerGap.
local function SayOwnSoon()
    if ownDue then return end
    ownDue = true
    C_Timer.After(math.max(0, ownAfter - GetTime()) + 2 + math.random() * GK.AnswerSpread(), function()
        ownDue = false
        ownAfter = GetTime() + GK.AnswerGap()
        GK.SendBoard()
        SayOwn()
    end)
end

local function OnAsk(sender, f)
    GK.HeardVersion(f and f[4])                     -- theirs (A newer Grudgekeeper in the guild)
    -- Everyone logging in at once asks at once: one answer, a few seconds later. An ask inside the gap
    -- after an answer waits for the gap to end; it used to get no answer at all, so a guildie who logged
    -- in half a minute after another heard nothing.
    askedAt = GetTime()
    -- what they missed goes back from when the earliest of them was last here; an older client, or a first
    -- login, says nothing: as far back as anything is said again (SayMissed)
    local since = Int(f and f[3], 0, 2 ^ 31) or 0
    wantSince = math.min(wantSince or since, since)
    if Count(askers) < 50 then askers[sender] = true end
    local online = GK.GuildOnline()
    if online > SMALL_GUILD then
        SayOwnSoon()
        if not replyDue and math.random() * online >= RELAYERS then
            askers[sender] = nil                    -- others pass it on this time
            return
        end
    end
    if replyDue then return end
    replyDue = true
    C_Timer.After(math.max(0, replyAfter - GetTime()) + 2 + math.random() * 4, function()
        replyDue = false
        replyAfter = GetTime() + REPLY_GAP
        Answer(GK.GuildOnline() > SMALL_GUILD)
    end)
end

local HANDLERS = { B = OnBoard, Q = OnAsk, K = OnKill, H = OnAssist, D = OnDeath, C = OnOrder, F = OnFulfil,
    S = OnSighting, T = OnPot, Y = OnSharePaid, O = OnRelayedOrder, P = OnRelayedPot, R = OnRelayedBoard,
    U = OnForget, G = OnCaughtUp, V = OnTotals, I = OnGot, W = War.On }

local function OnMessage(_, text, dist, sender)
    if dist ~= "GUILD" or type(text) ~= "string" or #text > 600 or not GK.char then return end
    sender = GK.PlayerKey(sender)                  -- by name alone, whatever realm the lib gave it (GK.Lib)
    if not sender then return end
    Talked(sender)
    local f = Split(text)
    if Int(f[2], 1, 1000) ~= PROTO then return end
    local fn = HANDLERS[f[1]]
    if not fn then return end
    fn(sender, f)
    GK.Changed()
end
-- The test panel's pretend guildies (Debug.lua): their messages go through the same reader as real ones.
GK.ReceiveForTest = OnMessage
--- The test panel put the orders back as they were: the index must not keep the ones it removed.
function GK.InvalidateOrders() Touched() end

-- ---------------------------------------------------------------------------
-- Housekeeping: orders run out, closed ones go, silent guildies leave the board
-- ---------------------------------------------------------------------------
function GK.Sweep()
    GK.CheckOwnGuild()                                 -- in another guild now: ours there come down first
    local s, now, me = GK.Store(), time(), LIB.Me()
    if GK.char then GK.char.lastOnline = now end       -- for our next login's ask: what we missed (Ask)
    local again = {}
    for key, o in pairs(s.orders) do
        -- only one with no gold on it: with gold it stays up until its target dies (ORDER_DAYS), and Kill on sight
        -- never runs out (#122)
        if o.onSight and o.by == me and not o.upNext and (o.state == "d" or o.state == "p") then again[#again + 1] = o end
        if o.state == "o" and (o.exp or 0) < now and GK.Pot(o) == 0 and not o.onSight then
            o.state, o.doneAt = "e", now
            if o.by == me then
                SendOrder(o)
                GK.ExpiredLetter(o)
            end
        elseif o.state ~= "o" then
            local age = now - (o.paidAt or o.doneAt or o.exp or o.t or now)
            if age > (o.state == "d" and KEEP_OWED or KEEP_CLOSED) then
                s.orders[key] = nil
                -- remembered as closed: a guildmate's copy that never heard it close doesn't bring it back (#126)
                Shut(s, key, now)
            end
        end
    end
    Touched()
    -- Kill on sight got while we were away: up again now (GK.StandAgain), after the loop, as it adds to s.orders
    for _, o in ipairs(again) do GK.StandAgain(o) end
    for who, r in pairs(s.board) do
        if now - (r.t or 0) > BOARD_STALE then s.board[who] = nil end
    end
    for who, e in pairs(type(s.war) == "table" and s.war or {}) do
        if type(e) ~= "table" or now - (tonumber(e.at) or 0) > BOARD_STALE then s.war[who] = nil end
    end
    -- the deaths kept for the automatic orders: two hours at most, then nothing
    for _, w in pairs(s.wanted) do GK.PruneRecent(w, now) end
    -- disputes are kept a month (#18)
    for k, d in pairs(GK.db and GK.db.disputes or {}) do
        if type(d) ~= "table" or now - (d.at or 0) > KEEP_DISPUTES then GK.db.disputes[k] = nil end
    end
    GK.PruneSeen()
    GK.Changed()
end

-- Ask the guild for what we missed, once a session, as soon as we are in one. The client can say we are
-- in no guild for a while after login; the ask used to go only at eight seconds, and then never.
local asked = false
local function Ask()
    if asked or not IsInGuild() then return end
    asked = true
    -- our row first, then the ask: a guildie who answers has our parts by then, joined to the ones they
    -- had, and passes the whole back to us
    GK.SendBoard(true)
    -- and since when, for what we missed (SayMissed); and our version, for a guildie on an older one
    Send(Msg("Q", PROTO, missedSince, MyRelease()))
    C_Timer.After(OWN_AFTER, SayOwnAtLogin)
end

function GK.StartGuild()
    -- when we were last online, before the sweep says now (GK.Sweep: at eight seconds, then every ten minutes - a
    -- line we said again a second time is taken once, FeedCaughtUp)
    missedSince = GK.char and GK.char.lastOnline
    -- before anything is shown or sent: the login's B then says our record as it is without "?"
    GK.RetireOldRows()
    -- While the test panel or the screenshots stand in for the guild (GK.testMode), the real guild's
    -- messages wait outside: they landed in the made-up store, and the store page's pictures showed four
    -- real guildies on the made-up leaderboard and "#4 of 19, 22, 24" a few seconds apart (2026-11-10).
    -- Taken in, it went out with the made-up store when the panel closed anyway; a guildie's score and
    -- orders come again with their next send, or the answer to our next login.
    LIB.RegisterComm(PREFIX, function(...)
        if not GK.testMode then OnMessage(...) end
    end)
    C_Timer.After(8, function()
        GK.Sweep()
        Ask()
    end)
    LIB.On("PLAYER_GUILD_UPDATE", function()
        if not asked then C_Timer.After(5, Ask) end
    end)
    C_Timer.NewTicker(600, GK.Sweep)
    GK.WatchLeaving()
end
