-- Grudgekeeper - the public leaderboard (part of #13): each player on the public board says their own score this week
-- over the board's channel (Core/Public.lua), and a receiver keeps the best of them, held to the guild's bounds. The
-- rules are 6.1-6.6 in docs/public-board-rules.md. Weekly only, on the game's weekly reset (choice 15): there is no
-- all-time public board.
-- One message, about the sender's own score, nothing relayed and no ask and answer (rules 5.1, 8.5):
--   L;1;level;class;weekId;points;kills;assists;deaths;side
--        my score this week (GK.Week), the week as GK.WeekId names it; side: A or H
-- Public.lua puts the sum on the end and checks it, and hands over every field cleaned. New fields go on the end. No
-- victims, zones, guilds or gold (rule 6.3); the name is the server's.
-- What a receiver believes (rule 6.4): no row says more points than its kills and assists could make (the guild's
-- bound, Guild.lua's Possible: 9 a kill, 5 an assist); a week's numbers never go down; and they grow at most GROW an
-- hour, counted from when the row was first heard, or for a new row from the week's start, with one hour's worth on top
-- for a fight's burst. A row that breaks one is hidden for the rest of the week, and kept so: it is not taken in again.
-- Sending (rule 6.5): our row when it changed, at most every 15 minutes while it could make the top 100 (it beats the
-- 100th row held, or fewer are held), otherwise hourly; and 60 s after the channel lets us in. Nothing while our week
-- is empty. What we said is kept as a row too, so the account's other characters see it (KeepMine).
-- Worst case it makes us keep, per side: 100 rows and 100 hidden ones, all from this week, and our own characters'.
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")

local PROTO = 1
local TOP = 100                         -- rule 6.5: rows kept, and the place ours must be able to make to go often
local MAX_HIDDEN = 100
local SOON, LATER = 15 * 60, 3600       -- rule 6.5
local AFTER_JOIN = 60
local LOOK = 60                         -- how often we look whether ours changed
local WEEK = 7 * 24 * 3600
-- At most this much more an hour (rule 6.4), kept by the owner 2026-12-01 ("Keep 200/50"). Proposed because:
-- 50 kills an hour is more than world PvP gives, and 200 points is 50 kills at 4.
local GROW = { p = 200, k = 50, a = 100, d = 50 }
local NUMS = { "p", "k", "a", "d" }
local MAX = { p = 1e6, k = 1e5, a = 1e5, d = 1e5 }

-- ---------------------------------------------------------------------------
-- Where it is kept
-- ---------------------------------------------------------------------------
local function Side()
    local f = UnitFactionGroup("player")
    return f == "Alliance" and "A" or f == "Horde" and "H" or nil
end

local function Active() return GK.PublicActive ~= nil and GK.PublicActive() end

--- This week's rows of our side's board (check (b): a board is one side's). Made only when the board is on; a new
--- week starts it over.
local function Store()
    local side = Side()
    if not (side and GK.db) then return nil end
    local all = type(GK.db.publicScores) == "table" and GK.db.publicScores or nil
    local s = all and all[side]
    if type(s) ~= "table" then
        if not Active() then return nil end
        GK.db.publicScores = all or {}
        s = {}
        GK.db.publicScores[side] = s
    end
    local week = GK.WeekId()
    if s.week ~= week or type(s.rows) ~= "table" then s.week, s.rows = week, {} end
    return s
end

local function Int(v, lo, hi)
    v = tonumber(v)
    if not v or v ~= math.floor(v) or v < lo or v > hi then return nil end
    return v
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

--- The most a kill and an assist can be worth: the best level, revenge, avenging and a kill order (Core.lua, the
--- guild's Possible in Guild.lua).
local function PerKill()
    local top = 0
    for _, v in pairs(GK.POINTS) do top = math.max(top, v) end
    local most = top + GK.REVENGE_BONUS + GK.AVENGE_BONUS
    return most + GK.ORDER_BONUS, most - GK.ASSIST_LESS
end

--- Hours since this week began, at the game's weekly reset; a whole week when the client can't say.
local function HoursIntoWeek()
    local get = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset
    local ok, secs = false, nil
    if get then ok, secs = pcall(get) end
    if ok and type(secs) == "number" and not (GK.Secret and GK.Secret(secs)) and secs > 0 and secs <= WEEK then
        return (WEEK - secs) / 3600
    end
    return WEEK / 3600
end

--- Our score this week, as GK.Week keeps it on this PC.
local function Mine()
    local w = GK.Week()
    return { p = w.p or 0, k = w.k or 0, a = w.a or 0, d = w.d or 0 }
end

local function Count(s, hidden)
    local n = 0
    for _, r in pairs(s.rows) do
        if (r.hidden ~= nil) == hidden then n = n + 1 end
    end
    return n
end

--- Rows of our own characters, kept by KeepMine.
local function Ours(s)
    local n = 0
    for _, r in pairs(s.rows) do
        if r.mine and not r.hidden then n = n + 1 end
    end
    return n
end

-- ---------------------------------------------------------------------------
-- Saying ours
-- ---------------------------------------------------------------------------
local said = { text = nil, at = -math.huge }

--- The 100th best row held, by points: what ours must beat to go every 15 minutes. nil while fewer are held.
local function Hundredth(s)
    local list, me = {}, LIB.Me()
    for who, r in pairs(s.rows) do
        if not r.hidden and not r.mine and who ~= me then list[#list + 1] = r.p end   -- not our characters', kept by KeepMine
    end
    if #list < TOP then return nil end
    table.sort(list, function(a, b) return a > b end)
    return list[TOP]
end

--- Our own row, once it has gone, kept as a receiver keeps one (OnScore). The store is the account's, one for all our
--- characters on a side, and our own message never comes back to us (Public.lua drops the echo), so an alt stood on
--- every board but ours ("jeg logget av alten min og inn på mainen og ser ikke alten min på leaderboardet", the owner,
--- 2026-12-02). The guild's board does the same (Guild.lua's GK.StoreOwnRow). GK.PublicScores leaves our own key out
--- and makes that row from the week, so it is never there twice.
local function KeepMine(s, w, l, c, now)
    local me = LIB.Me()
    if not me then return end
    local r = s.rows[me]
    s.rows[me] = { l = l, c = c, p = w.p, k = w.k, a = w.a, d = w.d, t = now, t0 = r and r.t0 or now,
        b = r and r.b or { p = w.p, k = w.k, a = w.a, d = w.d }, mine = true }
end

--- Our row, when it changed and its time has come (rule 6.5); now: whatever the time, as after joining.
local function SayMine(now)
    if not Active() then return end
    local s = Store()
    local w = Mine()
    if not s or w.p + w.k + w.a + w.d == 0 then return end
    local _, class = UnitClass("player")
    local level, cls = MyLevel(), GK.ValidClass(class)
    local text = Msg("L", PROTO, level, cls, s.week, w.p, w.k, w.a, w.d, Side())
    local t = time()
    if not now then
        if text == said.text then return end
        local bar = Hundredth(s)
        if t - said.at < ((not bar or w.p > bar) and SOON or LATER) then return end
    end
    if GK.PublicSend(text, "L") then
        said.text, said.at = text, t
        KeepMine(s, w, level, cls, t)
    end
end

-- ---------------------------------------------------------------------------
-- What a receiver believes
-- ---------------------------------------------------------------------------
--- A row that broke a bound: hidden for the week, and kept so. Over MAX_HIDDEN the one hidden longest goes.
local function Hide(s, who, now)
    s.rows[who] = { hidden = now }
    if Count(s, true) <= MAX_HIDDEN then return end
    local oldest, oldKey
    for k, r in pairs(s.rows) do
        if r.hidden and (not oldest or r.hidden < oldest) then oldest, oldKey = r.hidden, k end
    end
    if oldKey then s.rows[oldKey] = nil end
end

--- One list of who broke a bound this week, for the leaderboard and the War Map's Public tab alike (rule 9.4,
--- PublicWar.lua): a liar on one is hidden on both.
function GK.PublicBoundBroken(who)
    local s = Store()
    local r = s and s.rows[who]
    return r ~= nil and r.hidden ~= nil
end

function GK.PublicBreaksBound(who)
    local s = Store()
    if s then Hide(s, who, time()) end
end

GK.PublicHoursIntoWeek = HoursIntoWeek

--- Could these numbers be true (rule 6.4)? r: the row we hold, or nil for a new one.
local function Possible(x, r, now)
    local kill, assist = PerKill()
    if x.p > kill * x.k + assist * x.a then return false end
    local hours = (r and math.max(0, now - (r.t0 or now)) / 3600 or HoursIntoWeek()) + 1
    for _, k in ipairs(NUMS) do
        if r and x[k] < (r[k] or 0) then return false end             -- a week's numbers never go down
        local from = r and r.b and r.b[k] or 0
        if x[k] - from > GROW[k] * hours then return false end
    end
    return true
end

--- L: a player's own score this week.
local function OnScore(who, f)
    if Int(f[2], PROTO, PROTO) == nil then return end
    local s = Store()
    if not s then return end
    local side = f[10]
    if side ~= "A" and side ~= "H" then return end
    if side ~= Side() then
        GK.PublicOtherSide(who)                 -- rule 8.6
        return
    end
    if Int(f[5], 0, 2 ^ 31) ~= s.week then return end   -- another week's: from before the reset, or a clock off by hours
    local x = {}
    for i, k in ipairs(NUMS) do
        x[k] = Int(f[5 + i], 0, MAX[k])
        if not x[k] then return end
    end
    local now, r = time(), s.rows[who]
    if r and r.hidden then return end
    if not Possible(x, r, now) then
        Hide(s, who, now)
        return
    end
    local l, c = GK.ValidLevel(f[3]), GK.ValidClass(f[4])
    if r then
        r.l, r.c, r.t = l or r.l, c or r.c, now
        for _, k in ipairs(NUMS) do r[k] = x[k] end
        return
    end
    -- a new row: in place of a lower one once 100 are held, and never pushing out a higher (rule 6.5). Our own
    -- characters' rows (KeepMine) are on top of the hundred and never pushed out: a stranger with more points took the
    -- place of an alt's row, and the alt was gone from its own board (review of #47, 2026-12-05).
    if Count(s, false) - Ours(s) >= TOP then
        local low, lowKey
        for k, y in pairs(s.rows) do
            if not y.hidden and not y.mine and (not low or y.p < low or (y.p == low and (y.t or 0) < (s.rows[lowKey].t or 0))) then
                low, lowKey = y.p, k
            end
        end
        if not lowKey or x.p <= low then return end
        s.rows[lowKey] = nil
    end
    s.rows[who] = { l = l, c = c, p = x.p, k = x.k, a = x.a, d = x.d, t = now, t0 = now,
        b = { p = x.p, k = x.k, a = x.a, d = x.d } }
end

GK.OnPublic("L", OnScore)

-- ---------------------------------------------------------------------------
-- For the page (UI/PublicBoard.lua)
-- ---------------------------------------------------------------------------
--- This week's public board with you on it, best first: { { who, p, k, a, d, l, c, t, me } }. Not the players you hid
--- (rule 5.5), nor rows that broke a bound. Empty while the board is off.
function GK.PublicScores()
    local out = {}
    if not Active() then return out end
    local s = Store()
    if not s then return out end
    local me = LIB.Me()
    for who, r in pairs(s.rows) do
        if not r.hidden and who ~= me and not (GK.PublicHidden and GK.PublicHidden(who)) then
            out[#out + 1] = { who = who, p = r.p, k = r.k, a = r.a, d = r.d, l = r.l, c = r.c, t = r.t }
        end
    end
    local w = Mine()
    local _, class = UnitClass("player")
    out[#out + 1] = { who = me or "?", p = w.p, k = w.k, a = w.a, d = w.d, l = GK.ValidLevel(UnitLevel("player")),
        c = GK.ValidClass(class), me = true }
    table.sort(out, function(a, b)
        if a.p ~= b.p then return a.p > b.p end
        if a.k ~= b.k then return a.k > b.k end
        return a.who < b.who
    end)
    return out
end

--- One player's row this week, or nil: not held, hidden by us, or one that broke a bound.
function GK.PublicScore(who)
    for _, r in ipairs(GK.PublicScores()) do
        if r.who == who then return r end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- When
-- ---------------------------------------------------------------------------
-- 60 s after the channel lets us in, ours goes (rule 6.5): a newcomer's board fills as players log in and score.
LIB.Listen("GK_PUBLIC_JOINED", function()
    C_Timer.After(AFTER_JOIN, function() SayMine(true) end)
end)

LIB.On("PLAYER_LOGIN", function()
    C_Timer.NewTicker(LOOK, function() SayMine(false) end)
end)
