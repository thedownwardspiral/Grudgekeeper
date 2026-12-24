-- Grudgekeeper - the public board's orders (#20, part of #13): what goes over the board's channel (Core/Public.lua) and
-- what a receiver believes of it. The rules are numbered in docs/public-board-rules.md.
-- Six messages, each about the sender's own things or what they see, nothing relayed and no ask and answer (rules 5.1,
-- 8.5):
--   W;1;id;rev;name;class;raceFile;sex;level;reward;expires;state;hunter;why;side;mylevel;paid;map;ago;note
--        my public order as it stands. state: o open, c claimed (hunter: by whom), p paid, x withdrawn, e expired;
--        why: c camping, g ganking, k killed me; side: A or H; rev: my counter, the higher wins; paid (since 1.17.2):
--        s when my client saw my gold go to the hunter by mail or trade, m when I marked it paid by hand, empty
--        otherwise and from an older client (rule 4.4); map and ago (since 2026-12-14, rule 2.10): where and when the
--        target last killed me or a guildmate, as the zone's map id and the minutes before the order went up, both
--        empty when my client doesn't know and from an older client; note (since 2026-12-23, rule 2.11): a few words
--        of mine, said only while it is open, with slurs hidden as I post it and again by every client that hears it
--        (Censor.lua)
--   G;1;poster;id;copper;mylevel   my pledge on that order (0: I take it back)
--   K;1;poster;id;mylevel          I killed its target, by my own killing blow
--   D;1;poster;id;hunter;on;mylevel   I won't pay the hunter on that order (on 1), or take it back (on 0): said only by
--        someone with gold on it, and read only from one, so a dispute shows on both (rule 4.6, since 2026-12-01)
--   N;1;poster;id;on;mylevel       I was not paid on that order (on 1), or take it back (on 0): said only by its hunter,
--        a day after the claim at the soonest, and counted on the poster's record (rule 4.7, since 2026-12-02)
--   S;1;name;map;x;y;mylevel       I see this player, the target of an open order, and I stand here: a map id from
--        LibForever's list and x, y in thousandths of it (rule 7.6, since 2026-12-14; Sightings, below)
-- Public.lua puts the sum on the end and checks it, and hands over every field cleaned. New fields go on the end.
-- Not here yet: the seal, proofs and witnesses (choices 12 and 13, agreed, for 1.17; check (h) holds for a
-- player's own GUID across days, 2026-12-02); the honor award beside a claim (rule 3.1, which waits on check (k):
-- no one has seen what Forever's honor events do). Every message's own level
-- is checked in Public.lua before it reaches a reader here (rule 5.3, 2026-12-02). Paying, debts and disputes (rules
-- 4.x) are below, and the pages in PublicBoard.lua and Mail.lua.
-- Worst case, per side: 60 open orders and 100 closed, 10 pledges and one claim each, 200 targets paused and the
-- counts of 300 posters and 300 hunters. Our own orders, and those we backed or claimed, are never dropped for room.
-- Since 2026-12-01 one open order on a player (rule 2.6) and none on a player more than 10 levels below its poster
-- (rule 2.9), both checked by every receiver.
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")

local PROTO = 1
local MAX_REWARD = 50 * 10000           -- gold from the poster (rule 2.4, choice 4)
local MAX_PLEDGE = 10 * 10000           -- from each backer
local MAX_BACKERS = 10
local MAX_OPEN_PER_POSTER = 3           -- rule 2.6
local MAX_NEW_PER_DAY = 5
-- One open order on a player (rule 2.6): a second who wants them adds gold to it. Where two are posted at once, every
-- client keeps the one posted first (Earlier), so all boards end with the same one. Three posters each with an order of
-- their own were allowed until the owner picked the four guards of 2026-12-01 ("Alle fire").
-- "At once" is within TOGETHER of each other, by the post time each order says (its expiry less LASTS). An order that
-- says it went up earlier than that never takes the place of the one we hold: a sender sets its own expiry, and "a
-- second before the one up" knocked out any order (Daniel's review on #47, point 1; the owner, 2026-12-02: "bygg a og
-- 2"). A forger can now do it only in an order's first TOGETHER, and an honest order from days ago, said again when its
-- poster logs in, no longer takes the place of a fresh one.
local TOGETHER = 5 * 60
local LEVEL_GAP = 10                    -- rule 2.9: never on someone more than this many levels below the poster
-- rule 4.4 on the public board as on the guild's (Guild.lua OWED_LOCK): a share owed this long with no answer - paid,
-- or I won't pay - stops our own new public orders, and since 1.17.2 our new gold too. A backer's debt only our own client
-- can know, so only ours keeps it; a poster's every client keeps (Unpaid, below). Paid means gold our client saw go to
-- the hunter: marked paid by hand no longer lifts it (the owner, 2026-12-13, on a CurseForge comment that nobody pays
-- their bounties: "vi burde jo nekte litt brukere å sende ut. for "reputation" har ikke så veldig mye å si").
local OWED_LOCK = 3 * GK.DAY
-- rule 4.8, the refusal lock (the owner, 2026-12-01: "hva med bounty lock hvis du har X disputes?", then "bygge"): a
-- player who refused to pay at least REFUSE_MIN of what they owed this past week, and more than half of it, posts and
-- backs no public order, on any client - refusals are said on the channel (rule 4.6), so every client can count them.
-- A share and a floor, not a number: three refused of thirty, against hunters who lied, is no dodger; three of four is.
local REFUSE_MIN = 3
-- rule 3.6, choice 14 (the owner's draft A, Daniel agrees, 2026-12-01): a claimer more than this many levels under the
-- target is shown in red, with why, and never proven either way
local CLAIM_GAP = 10
local PAID_AFTER = GK.DAY               -- rule 4.7: a claim this old and still not paid counts as unpaid
-- rule 2.5: a week, 48 hours until 1.16.1 ("la oss øke tiden en bounty kan ligge ute. la oss gå "overkill" og si 1 uke",
-- the owner, 2026-12-07; #71). A 1.16.0 client caps one of ours at 48 hours from when it hears it, and one of theirs reads
-- here as posted five days before it was: it runs out on time, and never takes the place of another (OnOrder).
local LASTS = 7 * GK.DAY
GK.PUBLIC_LASTS = LASTS                 -- when an order went up, for its row (PublicBoard.lua)
local PAUSE = 24 * 3600                 -- rule 2.7: after a claimed kill, nobody posts the target
local GRUDGE_FOR = 7 * GK.DAY           -- rule 2.2: killed you or your guild this lately
-- rule 2.10: an order says where and how long before it went up its target killed us or a guildmate ("public kill orders
-- bør kunne vise hvor encounteren var og litt tydeligere hvor lenge siden", the owner, 2026-12-14). In minutes before the
-- post, never a time of day, so two clients' clocks don't matter; at most GRUDGE_FOR, as rule 2.2 asks no older death.
local MAX_AGO = GRUDGE_FOR / 60
-- rule 2.11: a few words of the poster's own on an order (#124), at most what Public.lua lets one field be, and only as
-- much of them as fits beside the rest in one send: 255 bytes, less the ';' and the sum's 8
local NOTE_BYTES, MAX_BODY = 96, 255 - 9
local CLAIMS_PER_HOUR, CLAIMS_PER_DAY = 3, 10   -- rule 3.4
-- 500 open orders, 60 until orders ran a week (#71; the owner, 2026-12-08: "no limit kanskje"). The owner's board held
-- 19 open after two days, so about 66 in a week: 60 would have been full, and a new order from anyone else dropped with
-- no word. Still a number, not none: what a peer can make us keep has a cap. Without it the bound is 20 new posters an
-- hour (NEW_POSTERS_PER_HOUR) with three each for a week, about 10,000; and 500 said every 15 minutes is about 33 of the
-- 120 messages a minute a client reads (rule 8.5), where some 1,800 would be all of them.
local MAX_OPEN, MAX_CLOSED = 500, 100
local KEEP_CLOSED, KEEP_OURS = 7 * GK.DAY, 30 * GK.DAY
local NEW_POSTERS_PER_HOUR = 20         -- rule 8.5: posters we hold nothing from
local MAX_COUNTED, MAX_PAUSED = 300, 200
local SAY_AGAIN, SAY_JITTER = 15 * 60, 3 * 60   -- rule 8.5: our own, said again
local AFTER_JOIN = 60
local PLEDGE_GAP = 5 * 60               -- a backer changes a pledge at most this often
-- The numbers the Rules sheet tells players (UI/PublicBoard.lua, GK.OpenPublicRules), read from these rules so the
-- sheet never says one the code does not keep: "en knapp som kan si mer om "rules" i public board? limitations osv?
-- ikke ting som gjør at folk kan ville prøve å jukse men info så de kan vite hvorfor de ikke kan legge ut en order osv"
-- (the owner, 2026-12-05). So no rate limit, claim cap or check a cheat could aim at is in it.
GK.PUBLIC_RULES = { reward = MAX_REWARD, pledge = MAX_PLEDGE, backers = MAX_BACKERS, open = MAX_OPEN_PER_POSTER,
    perDay = MAX_NEW_PER_DAY, levels = LEVEL_GAP, lasts = LASTS, pause = PAUSE, grudgeFor = GRUDGE_FOR,
    owedLock = OWED_LOCK, refuseMin = REFUSE_MIN, refuseFor = KEEP_CLOSED }
local WHYS = { c = true, g = true, k = true }
-- An order only moves forward: open, then claimed, then paid; or open, then withdrawn or expired.
local RANK = { o = 0, c = 1, p = 2, x = 2, e = 2 }
-- A name as a character's: no digit and no ASCII punctuation, at most one space between two words. Bytes over 127 are
-- letters (Cyrillic, Korean, "ø"), so no %d, %p or %c here: under a Latin-1 locale those take UTF-8 bytes too.
local NAME_BAD = "[!-@[-`{-~]"         -- 0x21-0x40, 0x5B-0x60, 0x7B-0x7E: no escape before a range, or it is none

-- ---------------------------------------------------------------------------
-- Where it is kept
-- ---------------------------------------------------------------------------
local function Side()
    local f = UnitFactionGroup("player")
    return f == "Alliance" and "A" or f == "Horde" and "H" or nil
end

--- The board of our side: an account plays both sides, and a board is one side's (check (b), 2026-11-30). Made only
--- when the board is on: a player who never turns it on keeps nothing of it.
local function Store()
    local side = Side()
    if not (side and GK.db) then return nil end
    local s = type(GK.db.publicOrders) == "table" and GK.db.publicOrders[side]
    if type(s) ~= "table" then
        if not (GK.PublicActive and GK.PublicActive()) then return nil end
        GK.db.publicOrders = type(GK.db.publicOrders) == "table" and GK.db.publicOrders or {}
        s = {}
        GK.db.publicOrders[side] = s
    end
    s.orders, s.pause, s.posted, s.claims = s.orders or {}, s.pause or {}, s.posted or {}, s.claims or {}
    return s
end

local function Me() return LIB.Me() end
local function Key(poster, id) return poster .. "#" .. id end

local function Int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= math.floor(v) or v < lo or v > hi then return nil end
    return v
end

local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

local function LooksLikeName(s)
    if type(s) ~= "string" or #s < 2 or #s > 48 or s:find(NAME_BAD) then return false end
    if s:find("^ ") or s:find(" $") or s:find("  ", 1, true) then return false end
    local _, spaces = s:gsub(" ", "")
    return spaces <= 1
end

local function Msg(...)
    local parts = {}
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        parts[i] = v == nil and "" or tostring(v)
    end
    return table.concat(parts, ";")
end

local function MyLevel()
    local l = UnitLevel and UnitLevel("player")
    return GK.ValidLevel(l) or ""
end

--- Ours, or one we backed or claimed: never dropped to make room.
local function Kept(o)
    local me = Me()
    return o.poster == me or o.hunter == me or (o.pot and o.pot[me] ~= nil)
end

--- What a claim on this order would cost us: our reward as its poster, or our pledge as a backer.
local function MyShare(o)
    local me = Me()
    if o.poster == me then return o.reward or 0 end
    return o.pot and o.pot[me] and o.pot[me].c or 0
end

--- A claim on an order we put gold on, by someone else: what we owe them, kept with the order, and a letter for it
--- (rule 1.6: only those with gold on it hear of a claim). Each payer decides alone whether to pay (rule 4.1).
local function Owe(o, now)
    local share = MyShare(o)
    if share <= 0 or o.owed or not o.hunter or o.hunter == Me() then return end
    o.owed = { to = o.hunter, share = share, t = now }
    if GK.PublicClaimLetter then GK.PublicClaimLetter(o, share) end
end

--- A count for one name, by the hour and by the day (posters' new orders, hunters' claims). Kept for MAX_COUNTED names.
local function Tally(t, who, now)
    local c = t[who]
    if type(c) ~= "table" then
        if Count(t) >= MAX_COUNTED then
            for k, x in pairs(t) do
                if type(x) ~= "table" or now - (x.d or 0) >= GK.DAY then t[k] = nil end
            end
        end
        c = { h = now, hn = 0, d = now, dn = 0 }
        t[who] = c
    end
    if now - c.h >= 3600 then c.h, c.hn = now, 0 end
    if now - c.d >= GK.DAY then c.d, c.dn = now, 0 end
    return c
end

-- ---------------------------------------------------------------------------
-- Who can be on the board
-- ---------------------------------------------------------------------------
--- Why this player can't be on our side's board, or nil (rules 2.2 and 2.3): never you, the poster, a guildie, a friend,
--- or anyone of our own side.
local function NotForTheBoard(key, poster, rf)
    if key == Me() then return "you" end
    if key == poster then return "the poster" end
    if LIB.KnownGuildie(key) then return "a guildie" end
    if GK.IsFriend and GK.IsFriend(key) then return "a friend" end
    if GK.EnemyRace(rf) == false or GK.EnemyRace(GK.FaceOf and GK.FaceOf(key).rf) == false then return "our side" end
    return nil
end

--- Over the refusal lock (rule 4.8): refused at least REFUSE_MIN of what they owed this past week, and more than half.
--- Returns that, and the counts.
local function Refuser(who)
    local owed, refused = 0, 0
    if GK.PublicPayerRecord then owed, refused = GK.PublicPayerRecord(who) end
    return refused >= REFUSE_MIN and refused * 2 > owed, refused, owed
end

--- A bounty this poster never sent (rule 4.4, held by every client since 1.17.2): an order of theirs with their own gold
--- on it, claimed by someone else OWED_LOCK ago or more and this past week, that they neither paid with gold their client
--- saw go to the hunter (paid "s") nor refused (a refusal counts in Refuser instead). Marked paid by hand ("m") is not
--- enough, and it starts by itself: "Av seg selv" (the owner, 2026-12-13), since a hunter never takes back an "I was
--- not paid". A paid order from a client from before the field says nothing either way, so it counts as paid. A
--- backer's gold is never said paid on the board, so only a poster is held here. The order, or nil.
local function Unpaid(who, now)
    local s = Store()
    if not s then return nil end
    now = now or time()
    for _, o in pairs(s.orders) do
        local age = now - (o.closedAt or now)
        if o.poster == who and (o.reward or 0) > 0 and o.hunter and o.hunter ~= who
            and age >= OWED_LOCK and age < KEEP_CLOSED and not (o.disputes and o.disputes[who])
            and (o.state == "c" or (o.state == "p" and o.paidBy == "m")) then
            return o
        end
    end
    return nil
end

--- A share of ours left OWED_LOCK or more with no answer (rule 4.4, our own client): neither refused nor paid with gold
--- our client saw go to the hunter. A debt paid before 1.17.2 kept no way it was paid, and counts as paid. The debt, or nil.
local function OwnDebt(s, now)
    for _, o in pairs(s.orders) do
        local d = o.owed
        if d and not d.refused and not (d.paid and d.by ~= "m") and now - (d.t or now) >= OWED_LOCK then return d end
    end
    return nil
end

--- Why a debt of ours stops us, in a player's words: one we never answered, one we only marked paid, or a poster's
--- order every client holds against us.
local function DebtWhy(d, o)
    if d and d.paid then
        return ("You marked your bounty to %s as paid, but this character never sent them gold: mail or trade it.")
            :format(GK.Show(d.to))
    elseif d then
        return ("You owe %s a public bounty from 3 days ago: pay it, or answer it on its card."):format(GK.Show(d.to))
    end
    return ("You never sent %s the bounty for %s: mail or trade it."):format(GK.Show(o.hunter), GK.Show(o.n))
end

--- Killed you, or one of your guild, in the last 7 days, as your own client saw it (rule 2.2, choice 2).
local function KilledUsLately(key, now)
    local f = GK.char and GK.char.foes and GK.char.foes[key]
    if f and (f.lastDeath or 0) >= now - GRUDGE_FOR then return true end
    local g = GK.Store()
    for _, list in ipairs({ g.feed or {}, g.fights or {} }) do
        for _, e in ipairs(list) do
            if type(e) == "table" and e.kind == "D" and e.n == key and (e.t or 0) >= now - GRUDGE_FOR then return true end
        end
    end
    return false
end

--- When and where this player last killed you, or one of your guild, in the last 7 days (rule 2.10): the time and the
--- zone's name as your own client wrote it, the newest of your kill list and the guild's feed. Only the time, when the
--- death has gone from both lists and the grudge still holds it; nil when none.
local function LastDeed(key, now)
    local at, zone
    for _, e in ipairs(GK.char and GK.char.log or {}) do
        if type(e) == "table" and e.k == "D" and e.n == key and type(e.t) == "number" and e.t >= now - GRUDGE_FOR then
            at, zone = e.t, e.z
            break                                       -- the newest first (GK.AddLog)
        end
    end
    local g = GK.Store()
    for _, list in ipairs({ g.feed or {}, g.fights or {} }) do
        for _, e in ipairs(list) do
            if type(e) == "table" and e.kind == "D" and e.n == key and type(e.t) == "number" and e.t >= now - GRUDGE_FOR
                and e.t > (at or 0) then
                at, zone = e.t, e.z
            end
        end
    end
    local f = GK.char and GK.char.foes and GK.char.foes[key]
    if not at and f and type(f.lastDeath) == "number" and f.lastDeath >= now - GRUDGE_FOR then at = f.lastDeath end
    return at, zone
end

-- A zone goes on the channel as its map id, never as its name: the channel is the whole side, and a name field would give
-- any stranger 40 characters of their own to show on every board. Only an id LibForever's map list holds (LIB.Maps, the
-- world's zones) is sent or kept, and each client names it in its own language.
local mapOf                                             -- zone name -> map id, as this client names them
local function MapOf(zone)
    if type(zone) ~= "string" or zone == "" then return nil end
    if not mapOf then
        local maps, info = LIB.Maps, C_Map and C_Map.GetMapInfo
        if type(maps) ~= "table" or not info then return nil end
        mapOf = {}
        for id in pairs(maps) do
            local ok, m = pcall(info, id)
            local name = ok and type(m) == "table" and m.name
            -- two maps of one name: the lowest id, so every client sends the same one
            if type(name) == "string" and name ~= "" and (not mapOf[name] or id < mapOf[name]) then mapOf[name] = id end
        end
    end
    return mapOf[zone]
end

local function KnownMap(v)
    local id = Int(v, 1, 1e6)
    return id and type(LIB.Maps) == "table" and LIB.Maps[id] ~= nil and id or nil
end

--- A map id by this client's name for it, or nil.
local function MapName(id)
    if not (id and C_Map and C_Map.GetMapInfo) then return nil end
    local ok, m = pcall(C_Map.GetMapInfo, id)
    local name = ok and type(m) == "table" and m.name
    return type(name) == "string" and name ~= "" and GK.Clean(name, 40) or nil
end
GK.PublicMapName = MapName

--- The zone an order's target killed its poster or a guildmate in, by this client's name for it; nil when the order
--- doesn't say (rule 2.10).
function GK.PublicPlace(o)
    return type(o) == "table" and MapName(o.map) or nil
end

local function OpenOf(s, poster)
    local n = 0
    for _, o in pairs(s.orders) do
        if o.poster == poster and o.state == "o" then n = n + 1 end
    end
    return n
end

--- The open order on this target by another poster than this one, or nil (rule 2.6: there is one at most).
local function OpenOn(s, target, but)
    for _, o in pairs(s.orders) do
        if o.n == target and o.state == "o" and o.poster ~= but then return o end
    end
    return nil
end

--- Was an order (its expiry, its poster) posted before another? Every order runs LASTS, so the sooner it runs out the
--- earlier it went up; the same second goes to the poster first by name. Every client answers the same.
local function Earlier(exp, poster, exp2, poster2)
    if exp ~= exp2 then return exp < exp2 end
    return poster < poster2
end

--- More than LEVEL_GAP levels between a poster and the target, by the levels the order carries (rule 2.9). An
--- unknown level, or one the game shows as "??" (-1), never stops an order.
local function TooFarBelow(posterLevel, targetLevel)
    local p, t = GK.ValidLevel(posterLevel), GK.ValidLevel(targetLevel)
    return p ~= nil and t ~= nil and p > 0 and t > 0 and p - t > LEVEL_GAP
end

local function OpenCount(s)
    local n = 0
    for _, o in pairs(s.orders) do
        if o.state == "o" then n = n + 1 end
    end
    return n
end

local function Paused(s, target, now)
    return (tonumber(s.pause[target]) or 0) > now
end

local function Pause(s, target, now)
    s.pause[target] = now + PAUSE
    if Count(s.pause) > MAX_PAUSED then
        local oldest, oldKey
        for k, t in pairs(s.pause) do
            if not oldest or (tonumber(t) or 0) < oldest then oldest, oldKey = tonumber(t) or 0, k end
        end
        if oldKey then s.pause[oldKey] = nil end
    end
end

local function Close(o, state, now)
    o.state = state
    o.closedAt = o.closedAt or now
end

-- ---------------------------------------------------------------------------
-- Saying our own
-- ---------------------------------------------------------------------------
-- true while SayAll says ours again: those wait behind every new message and take less of what we may send (Public.lua)
local again = false

local function SayOrder(o)
    local text = Msg("W", PROTO, o.id, o.rev, o.n, o.c, o.rf, o.sx, o.l, o.reward, o.expires, o.state, o.hunter,
        o.why, o.side, MyLevel())
    -- how it was paid, on the end and only when it was (rule 4.4, 1.17.2): any other order reads as it always did; then
    -- where and how long before it went up (rule 2.10), with paid's place left empty for them, which reads as none
    local ago = type(o.at) == "number" and math.floor(((o.expires or 0) - LASTS - o.at) / 60) or nil
    if ago and (ago < 0 or ago > MAX_AGO) then ago = nil end
    -- and the poster's note (rule 2.11), only while it is open: every board that holds an order heard it open, and a
    -- claim's hunter needs the room. Cut to what one send holds, never through a character.
    local note = o.state == "o" and o.note or nil
    if note or o.map or ago then
        text = text .. ";" .. (o.paidBy or "") .. ";" .. (o.map or "") .. ";" .. (ago or "")
        local room = MAX_BODY - #text - 1
        if note and room > 0 then
            if #note > room then note = LIB.Sanitize(note, room) end
            if note ~= "" then text = text .. ";" .. note end
        end
    elseif o.paidBy then
        text = text .. ";" .. o.paidBy
    end
    return GK.PublicSend(text, "W#" .. o.id, again)
end

local function SayPledge(o, copper)
    return GK.PublicSend(Msg("G", PROTO, o.poster, o.id, copper, MyLevel()), "G#" .. Key(o.poster, o.id), again)
end

--- Our dispute of the claim on an order we had gold on (rule 4.6), or with on false its taking back.
local function SayDispute(o, on)
    return GK.PublicSend(Msg("D", PROTO, o.poster, o.id, o.hunter, on and 1 or 0, MyLevel()), "D#" .. Key(o.poster, o.id), again)
end

--- Our "I was not paid" on an order we claimed (rule 4.7), or with on false its taking back.
local function SayNotPaid(o, on)
    return GK.PublicSend(Msg("N", PROTO, o.poster, o.id, on and 1 or 0, MyLevel()), "N#" .. Key(o.poster, o.id), again)
end

--- Our open orders, and our pledges on open orders, said again: no one asks (rule 8.5), so a client that joins later
--- hears them this way. A backer says theirs as the poster says the order, or a late client never sees the pot.
--- And our claims (rule 3.7): a poster who was away when we got their target never heard our K, kept the order open
--- and owed nothing ("What happens while the poster is offline?", Daniel, 2026-12-01). So a claim is said again with
--- the rest, until its poster says it is paid or the order would have run out: our own claim, nothing relayed. A
--- client that has the order closed already reads it as nothing (OnClaim), so a repeat costs the hunter no claim.
local function SayAll()
    local s = Store()
    if not (s and GK.PublicActive and GK.PublicActive()) then return end
    local me, now = Me(), time()
    again = true
    for _, o in pairs(s.orders) do
        if o.state == "o" then
            if o.poster == me then SayOrder(o)
            elseif o.pot and o.pot[me] then SayPledge(o, o.pot[me].c) end
        elseif o.state == "c" and o.hunter == me and o.poster ~= me and (o.expires or 0) > now then
            GK.PublicSend(Msg("K", PROTO, o.poster, o.id, o.claim and o.claim.l or MyLevel()), "K#" .. Key(o.poster, o.id), true)
        elseif o.poster == me and (o.state == "c" or o.state == "p") and o.hunter and (o.reward or 0) > 0
            and now - (o.closedAt or now) < KEEP_CLOSED then
            -- our claimed order with gold on it, said again for the week every client holds it against us (rule 4.4,
            -- Unpaid): our paid was said once, and a client that heard the claim but not that kept it unpaid
            SayOrder(o)
        end
        -- our dispute, said again as the rest, for as long as an order we don't keep is kept (KEEP_CLOSED): a client
        -- that joins later shows it on both
        if o.owed and o.owed.refused and not o.owed.paid and now - (o.closedAt or now) < KEEP_CLOSED then
            SayDispute(o, true)
        end
        -- our "I was not paid", said again as a dispute is, so a client that joins later counts it on the poster too
        if o.notPaid and o.hunter == me and o.poster ~= me and now - (o.closedAt or now) < KEEP_CLOSED then
            SayNotPaid(o, true)
        end
    end
    again = false
end

-- NotForTheBoard's answer as the Post window says it, in the game's words (player-text: a guildmate, your faction)
local NOT_FOR = { you = "That's you.", ["the poster"] = "That's you.", ["a guildie"] = "They are a guildmate.",
    ["a friend"] = "They are on your friends list.", ["our side"] = "They are on your faction." }

--- Can we post a public order on this player (t: { key, c, rf, sx, l })? true, or false and why in a player's words.
function GK.PublicCanPost(t)
    local s = Store()
    if not (s and GK.PublicActive and GK.PublicActive()) then return false, "The public board is off." end
    local key = type(t) == "table" and t.key
    if not LooksLikeName(key) then return false, "Not a player's name." end
    local now, me = time(), Me()
    -- a public share owed 3 days with no answer (rule 4.4): pay it, or say on its card that you won't; and a bounty of
    -- ours every client holds unsent, so our own client never posts what every other drops
    local debt = OwnDebt(s, now)
    local unsent = not debt and Unpaid(me, now)
    if debt or unsent then return false, DebtWhy(debt, unsent) end
    -- refused too much of what we owed this past week (rule 4.8): no new orders from us, on any client
    local locked, refused, owed = Refuser(me)
    if locked then
        return false, ("You refused to pay %d of %d public bounties this past week: no new ones for now."):format(refused, owed)
    end
    local no = NotForTheBoard(key, me, t.rf)
    if no then return false, NOT_FOR[no] or "They can't be on the public board." end
    if not KilledUsLately(key, now) then
        return false, "They haven't killed you or a guildmate in the last 7 days."
    end
    if Paused(s, key, now) then return false, "A public order on them was claimed in the last 24 hours." end
    if TooFarBelow(UnitLevel and UnitLevel("player"), t.l) then
        return false, "They are more than 10 levels below you."
    end
    for _, o in pairs(s.orders) do
        if o.poster == me and o.n == key and o.state == "o" then return false, "You have one on them already." end
    end
    if OpenOn(s, key, me) then return false, "Someone has one on them: add your gold to it." end
    if OpenOf(s, me) >= MAX_OPEN_PER_POSTER then return false, "You have 3 public orders up." end
    if Tally(s.posted, me, now).dn >= MAX_NEW_PER_DAY then return false, "You posted 5 public orders today." end
    return true
end

--- Post a public order: reward in copper (up to 50g), why one of c, g, k, and note the poster's few words or nil (rule
--- 2.11). The order, or nil and why.
function GK.PublicPost(t, reward, why, note)
    local ok, whyNot = GK.PublicCanPost(t)
    if not ok then return nil, whyNot end
    reward = Int(reward, 0, MAX_REWARD)
    if not reward then return nil, "Up to 50 gold." end
    if not WHYS[why] then return nil, "Pick why: camping, ganking or killed me." end
    -- the note with slurs hidden, as every board hides them again (Censor.lua); none at all without that file, so
    -- nothing goes out unread
    note = GK.CensorNote and GK.CensorNote(GK.Clean(note, NOTE_BYTES)) or nil
    local s, now, me = Store(), time(), Me()
    -- The next id is kept per character, our orders on the account. With this character's file lost, or a different one
    -- read (not seen: whether Forever's shifting realms move it), counting from 1 again overwrote our own order here, its
    -- debts and claim with it, and every other board dropped the new one as old news (review of #47, 2026-12-05).
    local id = Int(GK.char.boardNextId, 1, 1e6) or 1
    for _, held in pairs(s.orders) do
        if held.poster == me and type(held.id) == "number" and held.id >= id then id = held.id + 1 end
    end
    GK.char.boardNextId = id + 1
    local at, zone = LastDeed(t.key, now)
    local o = { poster = me, id = id, rev = 1, n = t.key, c = GK.ValidClass(t.c), rf = t.rf, sx = Int(t.sx, 2, 3),
        l = GK.ValidLevel(t.l), reward = reward, expires = now + LASTS, state = "o", why = why, side = Side(),
        heard = now, pot = {}, at = at, map = MapOf(zone), note = note }
    s.orders[Key(me, id)] = o
    local c = Tally(s.posted, me, now)
    c.dn = c.dn + 1
    SayOrder(o)
    if GK.JustAdded then GK.JustAdded(o.n) end           -- no near warning about them for a moment (Sightings.lua)
    return o
end

--- Take our order down, before anyone claims it. true when it was ours and open.
function GK.PublicWithdraw(id)
    local s = Store()
    local o = s and s.orders[Key(Me(), id)]
    if not o or o.state ~= "o" then return false end
    Close(o, "x", time())
    o.rev = o.rev + 1
    SayOrder(o)
    return true
end

--- Put gold on someone else's open order, or take it back with 0. true, or false and why.
function GK.PublicPledge(poster, id, copper)
    local s = Store()
    if not (s and GK.PublicActive and GK.PublicActive()) then return false, "The public board is off." end
    local o = s.orders[Key(poster, id)]
    local me, now = Me(), time()
    if not o or o.state ~= "o" then return false, "That order is not open." end
    if o.poster == me then return false, "It is your own order." end
    copper = Int(copper, 0, MAX_PLEDGE)
    if not copper then return false, "Up to 10 gold from each player." end
    if not o.pot[me] and copper > 0 and Count(o.pot) >= MAX_BACKERS then return false, "It already has 10 backers." end
    -- a debt left unanswered or a bounty never sent (rule 4.4, since 1.17.2): no new gold, as no new orders
    if copper > 0 then
        local debt = OwnDebt(s, now)
        local unsent = not debt and Unpaid(me, now)
        if debt or unsent then return false, DebtWhy(debt, unsent) end
    end
    -- refused too much this past week (rule 4.8): no new gold, but a pledge can always be taken back
    local locked, refused, owed = Refuser(me)
    if locked and copper > 0 then
        return false, ("You refused to pay %d of %d public bounties this past week: no new gold for now."):format(refused, owed)
    end
    if o.pledgedAt and now - o.pledgedAt < PLEDGE_GAP then return false, "Wait a few minutes to change it." end
    o.pot[me] = copper > 0 and { c = copper, t = now } or nil
    o.pledgedAt = now
    SayPledge(o, copper)
    return true
end

--- Our own killing blow on a player (Kills.lua, GK.RecordKill): a claim on every open public order on them that is not
--- ours (rule 3.1). Within our own 3 an hour and 10 a day (rule 3.4). v: { key, ... }.
function GK.PublicKilled(v)
    local s = Store()
    if not (s and type(v) == "table" and v.key and GK.PublicActive and GK.PublicActive()) then return end
    local me, now = Me(), time()
    for _, o in pairs(s.orders) do
        if o.n == v.key and o.state == "o" and o.poster ~= me then
            local c = Tally(s.claims, me, now)
            if c.hn >= CLAIMS_PER_HOUR or c.dn >= CLAIMS_PER_DAY then return end   -- our own
            c.hn, c.dn = c.hn + 1, c.dn + 1
            Close(o, "c", now)
            -- l: our level as the claim says it (rule 3.6), as every K carries the hunter's
            o.hunter, o.claim = me, { h = me, t = now, heard = true, l = GK.ValidLevel(MyLevel()) }
            Pause(s, o.n, now)
            GK.PublicSend(Msg("K", PROTO, o.poster, o.id, MyLevel()), "K#" .. Key(o.poster, o.id))
        end
    end
end

-- ---------------------------------------------------------------------------
-- What a receiver believes
-- ---------------------------------------------------------------------------
-- In memory: a reload starts the hour again, which costs a cheat nothing.
local newPosters = { h = -math.huge, n = 0 }

--- W: a poster's own order (the design's "What a receiver does", 2).
local function OnOrder(who, f)
    if Int(f[2], PROTO, PROTO) == nil then return end
    local s = Store()
    if not s then return end
    local id, rev = Int(f[3], 1, 1e6), Int(f[4], 1, 1e9)
    local name, rf = f[5], f[7]
    local reward, expires = Int(f[10], 0, MAX_REWARD), Int(f[11], 0, 2 ^ 31)
    local state, hunter, why, side = f[12], f[13], f[14], f[15]
    -- how it was paid (rule 4.4, 1.17.2): only s or m, and only on a paid order; anything else is none
    local paidBy = state == "p" and (f[17] == "s" or f[17] == "m") and f[17] or nil
    -- where and how long before the post (rule 2.10): a zone LibForever knows, and at most GRUDGE_FOR; else not said
    local map, ago = KnownMap(f[18]), Int(f[19], 0, MAX_AGO)
    -- the poster's note (rule 2.11), with slurs hidden whatever client wrote it; none without Censor.lua
    local note = GK.CensorNote and GK.CensorNote(f[20]) or nil
    if not (id and rev and LooksLikeName(name) and reward and expires and RANK[state]) then return end
    if side ~= "A" and side ~= "H" then return end
    -- one from the other side: the channel is not split by side after all (rule 8.6)
    if side ~= Side() then
        GK.PublicOtherSide(who)
        return
    end
    if why ~= nil and not WHYS[why] then return end
    if rf ~= nil and not (#rf <= 20 and rf:match("^%a+$")) then rf = nil end
    hunter = hunter and GK.KeyOf(hunter) or nil
    if state == "c" and not LooksLikeName(hunter) then return end
    local now, target = time(), GK.KeyOf(name)
    expires = math.min(expires, now + LASTS)
    local key = Key(who, id)
    local o = s.orders[key]
    if o then
        -- the poster's word, but never backwards, never an older one, and never about someone else
        if rev <= o.rev or RANK[state] < RANK[o.state] or (RANK[state] == RANK[o.state] and state ~= o.state) then return end
        if target ~= o.n then return end
        -- An order never lasts longer than when we first heard it. Each W is capped at LASTS from when it arrives,
        -- so taking the newest expiry let a poster keep one up for good by saying it again with a later time (review
        -- of #47, 2026-12-05). Our own client never moves it (GK.PublicPost sets it once).
        o.rev, o.reward, o.expires, o.why, o.heard = rev, reward, math.min(o.expires or expires, expires), why, now
        -- where and when, said once: an order heard before its poster's client said them takes them now, and never
        -- another place or time after
        if not o.map then o.map = map end
        if not o.note then o.note = note end                -- the note too (rule 2.11)
        if not o.at and ago then o.at = o.expires - LASTS - ago * 60 end
        if state ~= o.state then
            if state == "o" then o.state = state else Close(o, state, now) end
        end
        if state == "p" then o.paidBy = paidBy end
        if state == "c" and not o.claim then
            -- claimed, by a K we never heard: the row says so
            o.hunter, o.claim = hunter, { h = hunter, t = now, heard = false }
            Pause(s, o.n, now)
            Owe(o, now)
        end
        return
    end
    -- a new one: only open, and only within every cap
    if state ~= "o" or expires <= now then return end
    local no = NotForTheBoard(target, who, rf)
    if no then
        -- one of our own side on the board is no honest client's (rule 2.3): not heard again this session
        if no == "our side" and GK.PublicMute then GK.PublicMute(who) end
        return
    end
    if Paused(s, target, now) then return end
    if TooFarBelow(f[16], f[9]) then return end          -- rule 2.9, by the levels the order says
    if Refuser(who) then return end                      -- rule 4.8, by the refusals we heard this past week
    if Unpaid(who, now) then return end                  -- rule 4.4, a bounty of theirs never sent (1.17.2)
    if OpenOf(s, who) >= MAX_OPEN_PER_POSTER then return end
    -- one order on a player (rule 2.6): the one posted first stays, on every client, and only two posted at once are
    -- weighed by when each says it went up (TOGETHER, above). One we put gold on is weighed as any other: kept for its
    -- backers alone, their board and everyone else's showed two orders on one player (Daniel's review, point 2)
    local other = OpenOn(s, target, who)
    if other then
        if Earlier(other.expires or 0, other.poster, expires, who) then return end
        if expires - LASTS < now - TOGETHER then return end
    end
    if not other and OpenCount(s) >= MAX_OPEN then return end
    local c = Tally(s.posted, who, now)
    if c.dn >= MAX_NEW_PER_DAY then return end
    local known = false
    for _, x in pairs(s.orders) do
        if x.poster == who then
            known = true
            break
        end
    end
    if not known then
        if now - newPosters.h >= 3600 then newPosters.h, newPosters.n = now, 0 end
        if newPosters.n >= NEW_POSTERS_PER_HOUR then return end
        newPosters.n = newPosters.n + 1
    end
    -- the earlier one goes only now, when this one is surely kept: ours is withdrawn, and its card says why
    if other then
        if other.poster == Me() then
            Close(other, "x", now)
            other.rev, other.lostTo = other.rev + 1, who
            SayOrder(other)
        elseif other.pot and other.pot[Me()] then
            -- one we put gold on comes down for us too, and its card says who was first, as ours would: no gold has
            -- moved, a pledge is a promise, and the gold can go on the one that stays (Daniel's review, point 2)
            Close(other, "x", now)
            other.lostTo = who
        else
            s.orders[Key(other.poster, other.id)] = nil
        end
    end
    c.dn = c.dn + 1
    s.orders[key] = { poster = who, id = id, rev = rev, n = target, c = GK.ValidClass(f[6]), rf = rf,
        sx = Int(f[8], 2, 3), l = GK.ValidLevel(f[9]), reward = reward, expires = expires, state = "o", why = why,
        side = side, pl = GK.ValidLevel(f[16]), heard = now, pot = {}, map = map,
        at = ago and (expires - LASTS - ago * 60) or nil, note = note }
end

--- G: a backer's own pledge, on an open order we hold.
local function OnPledge(who, f)
    if Int(f[2], PROTO, PROTO) == nil then return end
    local s = Store()
    local poster, id, copper = f[3] and GK.KeyOf(f[3]), Int(f[4], 1, 1e6), Int(f[5], 0, MAX_PLEDGE)
    if not (s and poster and id and copper) then return end
    local o = s.orders[Key(poster, id)]
    if not o or o.state ~= "o" then return end
    if who == o.poster then return end           -- the poster's own gold is the reward
    if copper == 0 then
        o.pot[who] = nil
        return
    end
    if not o.pot[who] and Count(o.pot) >= MAX_BACKERS then return end
    -- over the refusal lock (rule 4.8), or a bounty of theirs never sent (rule 4.4, 1.17.2): no new gold and no more of it;
    -- taking it back is above, always
    if (Refuser(who) or Unpaid(who)) and (not o.pot[who] or copper > (o.pot[who].c or 0)) then return end
    o.pot[who] = { c = copper, t = time() }
end

--- K: a hunter's own claim. The first closes the order for good; a later one finds it closed (rules 3.2, 3.5).
local function OnClaim(who, f)
    if Int(f[2], PROTO, PROTO) == nil then return end
    local s = Store()
    local poster, id = f[3] and GK.KeyOf(f[3]), Int(f[4], 1, 1e6)
    if not (s and poster and id) then return end
    local o = s.orders[Key(poster, id)]
    if not o or o.state ~= "o" then return end
    if who == o.poster then return end           -- a poster does not claim their own order
    local now = time()
    local c = Tally(s.claims, who, now)
    if c.hn >= CLAIMS_PER_HOUR or c.dn >= CLAIMS_PER_DAY then return end   -- a hunter's, as heard
    c.hn, c.dn = c.hn + 1, c.dn + 1
    Close(o, "c", now)
    -- l: the hunter's level as their K says it, their own word (rule 3.6, GK.PublicClaimGap)
    o.hunter, o.claim = who, { h = who, t = now, heard = true, l = GK.ValidLevel(f[5]) }
    Pause(s, o.n, now)                           -- nobody posts them for a day (rule 2.7)
    Owe(o, now)
    -- ours: the order says so, for everyone who missed the K
    if o.poster == Me() then
        o.rev = o.rev + 1
        SayOrder(o)
    end
end

--- D: a dispute of a claim, or its taking back (rule 4.6). Shown on both, the hunter and the one who won't pay
--- ("burde både hunter og den som disputer få mark?" - yes, as counts of totals; the owner, 2026-12-01, on Daniel's
--- proposal). Read only from someone who had gold on that order before its claim - a pledge, which is taken only
--- while an order is open, or the poster's own reward - and only for the hunter we have: nobody can mark a hunter
--- whose order they put nothing on. Once per sender and order, so it can't be counted up.
local function OnDispute(who, f)
    if Int(f[2], PROTO, PROTO) == nil then return end
    local s = Store()
    local poster, id, hunter = f[3] and GK.KeyOf(f[3]), Int(f[4], 1, 1e6), f[5] and GK.KeyOf(f[5])
    local on = Int(f[6], 0, 1)
    if not (s and poster and id and hunter and on) then return end
    local o = s.orders[Key(poster, id)]
    if not o or not (o.state == "c" or o.state == "p") or o.hunter ~= hunter or who == hunter then return end
    local hadGold = (who == o.poster and (o.reward or 0) > 0) or (o.pot ~= nil and o.pot[who] ~= nil)
    if not hadGold then return end
    o.disputes = o.disputes or {}
    o.disputes[who] = on == 1 and time() or nil
end

--- N: a hunter's own "I was not paid" on an order they claimed (rule 4.7), or its taking back. Only the poster could
--- say a claim was paid, so a poster who marked every claim paid showed 3 of 3 (Daniel's review on #47, point 3; the
--- owner, 2026-12-02: "Ja, i 1.16"). Read only from that order's hunter, and only a day after the claim, the time a
--- poster has to pay before their record counts it unpaid anyway: their client says it again until we take it.
local function OnNotPaid(who, f)
    if Int(f[2], PROTO, PROTO) == nil then return end
    local s = Store()
    local poster, id, on = f[3] and GK.KeyOf(f[3]), Int(f[4], 1, 1e6), Int(f[5], 0, 1)
    if not (s and poster and id and on) then return end
    local o = s.orders[Key(poster, id)]
    if not o or not (o.state == "c" or o.state == "p") then return end
    if who ~= o.hunter or who == o.poster then return end
    if on == 1 and time() - (o.closedAt or time()) < PAID_AFTER then return end
    o.notPaid = on == 1 and time() or nil
end

-- ---------------------------------------------------------------------------
-- Sightings (rule 7.6)
-- ---------------------------------------------------------------------------
-- Where an open order's target was seen: "om du har public på kan du få varsel om hvor de er. enig? så kan kill list
-- targets trackes litt ekstra ? ikke alle som kan drepe dem ikke sant, så kanskje bare løpt forbi, flydd forbi osv"
-- (the owner, 2026-12-14). Anyone with the board on who sees one says so, whatever their level, unless they untick
-- Report targets I see. Our own spot, as the guild's sighting has it (Sightings.lua, Spotted): an addon can't read where
-- an enemy stands, and a nameplate shows only within a few dozen yards. Only a map in LibForever's list goes out or is
-- kept, as for rule 2.10. One sighting of a target in REPORT_GAP, ours or heard, and at most REPORTS_AN_HOUR of ours, well
-- under the 50 an hour a client says (rule 8.3), so its own orders still go out. Never said again. Kept on the open order
-- as a guild order keeps its own (o.seen: by, m, x, y, t), so the row, the card and the map show it, and only about a
-- target with an open order: at most the board's open orders. lastSeenAt and warnedAt hold only such targets.
local REPORT_GAP = 5 * 60
local REPORTS_AN_HOUR = 20
local SEEN_WARN_GAP = 10 * 60            -- rule 7.5's ten minutes, for the "seen in" line
local TARGETS_FOR = 30                   -- the open orders' targets are looked up again at most this often (GetTime)
local reports = {}                       -- time() of our own sightings in the last hour, the oldest first
local lastSeenAt, warnedAt = {}, {}      -- [target] = time() of the last sighting of them, ours or heard; of our line
local targets, targetsAt = {}, nil

--- The targets of the open orders on our board, as a set. Looked up at most every TARGETS_FOR seconds: GK.See asks at
--- every look at every enemy, and an order heard a moment ago can wait that long for its first sighting.
local function OpenTargets()
    local now = GetTime()
    if targetsAt and now - targetsAt < TARGETS_FOR then return targets end
    targets, targetsAt = {}, now
    local s = Store()
    if s then
        for _, o in pairs(s.orders) do
            if o.state == "o" then targets[o.n] = true end
        end
    end
    -- what we hold of targets whose orders have gone
    for _, t in ipairs({ lastSeenAt, warnedAt }) do
        for key in pairs(t) do
            if not targets[key] then t[key] = nil end
        end
    end
    return targets
end

--- A sighting goes on every open order on the target. True when one took it.
local function Seen(target, by, m, x, y, now)
    local s = Store()
    if not s then return false end
    local took = false
    for _, o in pairs(s.orders) do
        if o.n == target and o.state == "o" then
            o.seen = { by = by, m = m, x = x, y = y, t = now }
            took = true
        end
    end
    return took
end

--- A target on our own order, or on one we put gold on, seen by someone else: a line on screen, at most once in ten
--- minutes for each target, from its row on Settings, Public (off to begin with). Not for a target whose orders we hid
--- (rule 5.7).
local function SeenWarning(target, m, now)
    if GK.WarnStyle("alertPublicSeen") == "off" then return end
    if GK.PublicHiddenOn and GK.PublicHiddenOn(target) then return end
    if warnedAt[target] and now - warnedAt[target] < SEEN_WARN_GAP then return end
    local me, ours = Me(), false
    for _, o in ipairs(GK.PublicOrdersOn(target)) do
        if o.poster == me or (o.pot and o.pot[me] ~= nil) then
            ours = true
            break
        end
    end
    if not ours then return end
    warnedAt[target] = now
    GK.WarnAs("alertPublicSeen", ("Public kill order: %s seen in %s"):format(GK.Show(target), MapName(m) or "the world"),
        false)
end

--- We see a player (Sightings.lua, GK.See, at every look): one with an open order on them goes out, with where we stand.
--- Not while the board is off or Report targets I see is unticked, not a target whose orders we hid (rule 5.7) or whose
--- every poster we hid (rule 5.5), and not without a spot on a map we know.
function GK.PublicSighted(key)
    if not key or not GK.db or GK.db.publicReport == false or not (GK.PublicActive and GK.PublicActive()) then return end
    -- where we stand is our location: only with What you share at Everything ("Everything but my location" promises
    -- "never your location or where you spot targets", Options.lua; found in the read before 1.17.3's tag)
    if not GK.SharesPlace() then return end
    if not OpenTargets()[key] then return end
    local now = time()
    if lastSeenAt[key] and now - lastSeenAt[key] < REPORT_GAP then return end
    if GK.PublicHiddenOn and GK.PublicHiddenOn(key) then return end
    local open = false
    for _, o in ipairs(GK.PublicOrdersOn(key)) do
        if not (GK.PublicHidden and GK.PublicHidden(o.poster)) then
            open = true
            break
        end
    end
    if not open then return end
    while reports[1] and now - reports[1] >= 3600 do table.remove(reports, 1) end
    if #reports >= REPORTS_AN_HOUR then return end
    local ok, m, x, y = pcall(LIB.MyPosition)
    m = ok and KnownMap(m)
    if not (m and type(x) == "number" and type(y) == "number") then return end
    x, y = math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5)
    if x < 0 or x > 1000 or y < 0 or y > 1000 then return end
    if not GK.PublicSend(Msg("S", PROTO, key, m, x, y, MyLevel()), "S#" .. key) then return end
    reports[#reports + 1] = now
    lastSeenAt[key] = now
    Seen(key, Me(), m, x, y, now)
    GK.Changed()
end

--- S: where someone sees an order's target. Read only about a target with an open order on our board, never from the
--- target themselves, and taken as now: a sighting is no older than the message (rule 8.3 sends it at once).
local function OnSighting(who, f)
    if Int(f[2], PROTO, PROTO) == nil then return end
    local name, m, x, y = f[3], KnownMap(f[4]), Int(f[5], 0, 1000), Int(f[6], 0, 1000)
    if not (LooksLikeName(name) and m and x and y) then return end
    local target = GK.KeyOf(name)
    if not target or target == who then return end
    local now = time()
    if not Seen(target, who, m, x, y, now) then return end
    lastSeenAt[target] = now
    GK.Changed()
    SeenWarning(target, m, now)
end

GK.OnPublic("W", OnOrder)
GK.OnPublic("S", OnSighting)
GK.OnPublic("G", OnPledge)
GK.OnPublic("K", OnClaim)
GK.OnPublic("D", OnDispute)
GK.OnPublic("N", OnNotPaid)

-- ---------------------------------------------------------------------------
-- Keeping it tidy
-- ---------------------------------------------------------------------------
--- Expired orders close (ours said so), old closed ones go, and over 100 closed the oldest that is not kept goes.
function GK.PublicSweep()
    local s = Store()
    if not s then return end
    local now, me = time(), Me()
    local closed = {}
    for key, o in pairs(s.orders) do
        if o.state == "o" and (o.expires or 0) <= now then
            Close(o, "e", now)
            if o.poster == me then
                o.rev = o.rev + 1
                SayOrder(o)
            end
        end
        if o.state ~= "o" then
            local age = now - (o.closedAt or now)
            if age >= (Kept(o) and KEEP_OURS or KEEP_CLOSED) then
                s.orders[key] = nil
            elseif not Kept(o) then
                closed[#closed + 1] = key
            end
        end
    end
    if #closed > MAX_CLOSED then
        table.sort(closed, function(a, b) return (s.orders[a].closedAt or 0) < (s.orders[b].closedAt or 0) end)
        for i = 1, #closed - MAX_CLOSED do s.orders[closed[i]] = nil end
    end
    for target, t in pairs(s.pause) do
        if (tonumber(t) or 0) <= now then s.pause[target] = nil end
    end
end

-- ---------------------------------------------------------------------------
-- For the pages (#21)
-- ---------------------------------------------------------------------------
--- Every order on our side's board, open first, then the newest.
function GK.PublicOrders()
    local s = Store()
    local out = {}
    if not s then return out end
    for _, o in pairs(s.orders) do out[#out + 1] = o end
    table.sort(out, function(a, b)
        if (a.state == "o") ~= (b.state == "o") then return a.state == "o" end
        return (a.heard or 0) > (b.heard or 0)
    end)
    return out
end

--- The open orders on one player.
function GK.PublicOrdersOn(key)
    local s, out = Store(), {}
    if not s then return out end
    for _, o in pairs(s.orders) do
        if o.n == key and o.state == "o" then out[#out + 1] = o end
    end
    return out
end

--- What we owe on public claims, the oldest first: { o, share, to, public = true }, for the mailbox's card (Mail.lua).
--- Not what we paid or said we won't, and not past the time our closed orders are kept. One we only marked paid stays
--- (rule 4.4, 1.17.2): it still stops us, and gold sent after counts (GK.GaveMoney).
function GK.PublicOwed()
    local s, out = Store(), {}
    if not s then return out end
    for _, o in pairs(s.orders) do
        local d = o.owed
        if d and not d.refused and not (d.paid and d.by ~= "m") then
            out[#out + 1] = { o = o, share = d.share, to = d.to, public = true }
        end
    end
    table.sort(out, function(a, b) return (a.o.owed.t or 0) < (b.o.owed.t or 0) end)
    return out
end

--- We paid what we owe on it. how "s": our gold went to the hunter by mail or in a trade, as our client saw it (Mail.lua,
--- GK.GaveMoney); anything else is marked by hand, another way. As its poster the order says so, paid (state p) and how,
--- for everyone who heard the claim. Only gold sent lifts the unpaid lock (rule 4.4, 1.17.2), so gold sent after a mark
--- by hand still counts and says so.
function GK.PublicPaid(o, how)
    if not (o and o.owed) then return false end
    local d = o.owed
    how = how == "s" and "s" or "m"
    if d.paid and not (how == "s" and d.by == "m") then return false end
    -- paid after all: the dispute we said is taken back, on both (rule 4.6)
    if d.refused then
        if o.disputes then o.disputes[Me()] = nil end
        SayDispute(o, false)
    end
    d.paid, d.refused, d.by = time(), nil, how
    if o.poster == Me() and (o.state == "c" or (o.state == "p" and o.paidBy == "m" and how == "s")) then
        Close(o, "p", time())
        o.paidBy = how
        o.rev = o.rev + 1
        SayOrder(o)
    end
    if GK.Changed then GK.Changed() end
    return true
end

--- We won't pay: not convinced by the claim. A dispute, never a lock on anyone (rule 4.5): said on the channel since
--- 2026-12-01 (rule 4.6), so it shows on the hunter and on us alike; the debt leaves the mailbox's card.
--- One we only marked paid can still be refused: since 1.17.2 a mark by hand pays nothing (rule 4.4), and with no
--- refusal after it a poster who clicked Paid on a claim they never believed was asked for the gold at every mailbox
--- and held by every client, with no way out but the gold (a player on CurseForge, 2026-12-14). Gold our client saw go is final.
function GK.PublicRefuse(o)
    if not (o and o.owed) then return false end
    if o.owed.paid and o.owed.by ~= "m" then return false end
    o.owed.paid, o.owed.by = nil, nil
    o.owed.refused = time()
    o.disputes = o.disputes or {}
    o.disputes[Me()] = o.owed.refused
    SayDispute(o, true)
    if GK.Changed then GK.Changed() end
    return true
end

--- May we say we were not paid on this order (rule 4.7)? Only on one we claimed, someone else's, from a day after the
--- claim, the time its poster has to pay, until it leaves the past week.
function GK.PublicCanSayNotPaid(o)
    if not (o and o.hunter == Me() and o.poster ~= Me() and (o.state == "c" or o.state == "p")) then return false end
    local age = time() - (o.closedAt or time())
    return age >= PAID_AFTER and age < KEEP_CLOSED
end

--- We were not paid on an order we claimed, or with on false we were after all: said on the board, and counted on its
--- poster's record by every client that hears it (rule 4.7).
function GK.PublicNotPaid(o, on)
    if not GK.PublicCanSayNotPaid(o) then return false end
    o.notPaid = on and time() or nil
    SayNotPaid(o, on)
    if GK.Changed then GK.Changed() end
    return true
end

--- A hunter's claims this past week as we heard them (what we keep of closed orders, KEEP_CLOSED), and how many of
--- them someone with gold on it disputed (rule 4.6). Returns claims, disputed.
function GK.PublicHunterRecord(who)
    local s = Store()
    local claims, disputed, now = 0, 0, time()
    if not s then return 0, 0 end
    for _, o in pairs(s.orders) do
        -- this past week only: an order we keep longer (ours, or one we backed) would count longer here than on a
        -- client that keeps it a week, and the refusal lock (rule 4.8) must read alike on every client
        if o.hunter == who and (o.state == "c" or o.state == "p") and now - (o.closedAt or now) < KEEP_CLOSED then
            claims = claims + 1
            if o.disputes and next(o.disputes) then disputed = disputed + 1 end
        end
    end
    return claims, disputed
end

--- A player's debts this past week as we heard them - claimed orders they had gold on, their own claims left out -
--- and how many of them they refused (rule 4.6). Returns owed, refused.
function GK.PublicPayerRecord(who)
    local s = Store()
    local owed, refused, now = 0, 0, time()
    if not s then return 0, 0 end
    for _, o in pairs(s.orders) do
        if (o.state == "c" or o.state == "p") and o.hunter and o.hunter ~= who and now - (o.closedAt or now) < KEEP_CLOSED
            and ((o.poster == who and (o.reward or 0) > 0) or (o.pot and o.pot[who])) then
            owed = owed + 1
            if o.disputes and o.disputes[who] then refused = refused + 1 end
        end
    end
    return owed, refused
end

--- How a poster has paid out lately, as this client heard it (rule 4.7): of their orders claimed more than a day ago or
--- marked paid, how many they marked paid. Their own word (state p), from the past week's closed orders, unless the
--- hunter says they were not paid (N): then it counts unpaid, one word against the other. Never sent, so nobody can make
--- it look better than what we heard. Returns paid, claimed.
function GK.PublicPosterRecord(poster)
    local s = Store()
    local paid, claimed, now = 0, 0, time()
    if not s then return 0, 0 end
    for _, o in pairs(s.orders) do
        -- this past week, as the card says: an order we posted, backed or claimed is kept 30 days (KEEP_OURS), and
        -- counting all we keep said a month under "this past week" (Daniel's review on #47, 2026-12-01)
        local age = now - (o.closedAt or now)
        if o.poster == poster and age < KEEP_CLOSED then
            if o.state == "p" and not o.notPaid then
                paid, claimed = paid + 1, claimed + 1
            elseif o.state == "p" or (o.state == "c" and age >= PAID_AFTER) then
                claimed = claimed + 1
            end
        end
    end
    return paid, claimed
end

--- A claimer more than CLAIM_GAP levels under the target (rule 3.6, choice 14): the gap, the claimer's level as their
--- claim said it and the target's as the order has it. nil when the gap is no more than that, or a level is unknown or
--- "??". Shown in red with this reason beside it, and never taken as proof either way (Daniel, 2026-12-01).
function GK.PublicClaimGap(o)
    local h = o and o.claim and GK.ValidLevel(o.claim.l)
    local t = o and GK.ValidLevel(o.l)
    if not (h and t and h > 0 and t > 0) or t - h <= CLAIM_GAP then return nil end
    return t - h, h, t
end

--- What a pot holds: the poster's reward and every pledge, in copper.
function GK.PublicPot(o)
    local n = o.reward or 0
    for _, p in pairs(o.pot or {}) do n = n + (p.c or 0) end
    return n
end

-- ---------------------------------------------------------------------------
-- When
-- ---------------------------------------------------------------------------
--- Every quarter of an hour, plus or minus three minutes (rule 8.5): a ticker, and each round a little late by chance,
--- so a whole side that logged in together does not say its orders in the same second.
local function Again()
    C_Timer.After(math.random(0, 2 * SAY_JITTER), function()
        GK.PublicSweep()
        SayAll()
    end)
end

-- 60 s after the channel lets us in, ours are said (rule 8.5): a newcomer's board fills in a quarter of an hour.
LIB.Listen("GK_PUBLIC_JOINED", function()
    C_Timer.After(AFTER_JOIN, function()
        GK.PublicSweep()
        SayAll()
    end)
end)

LIB.On("PLAYER_LOGIN", function()
    GK.PublicSweep()
    C_Timer.NewTicker(SAY_AGAIN - SAY_JITTER, Again)
end)
