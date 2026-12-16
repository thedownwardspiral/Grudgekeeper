-- Grudgekeeper - the War Map's record: where each of your fights was, and who won each zone. The War Map
-- (UI/WarMap.lua) draws it.
-- Each kill, assist and death since this version keeps the spot you stood on: the map you were on and where on it,
-- in thousandths (LIB.MyPosition, the same read the kill orders' sightings use). The log (Core.lua, GK.AddLog) keeps
-- only the zone and at most 200 rows, so a fight from before keeps no spot - but a whole zone needs none: the War Map
-- fills from the log on day one ("Yes, fill it", the owner, 2026-12-16). Indoors, in an instance or wherever the game
-- gives no position, a fight is kept with no spot, the same way.
-- A zone is won when your kills and assists there outnumber your deaths (GK.WarOwner).
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")

-- Fights kept with their spot, the oldest dropped first. The worst case is 5000 rows of nine short fields.
local MAX_WAR = 5000
-- A death's spot is read at PLAYER_DEAD and used for the death row the recap writes 1.5 s later (Kills.lua's
-- ResolveDeath): by then you may have released, and a ghost stands at the graveyard.
local DEATH_SPOT_FOR = 15

local deathSpot              -- { m, x, y, at = GetTime() }

--- This character's War Map record: { since = time the record started, f = { row, ... } oldest first }, each row
--- { t, k = "K", "A" or "D", n, c, l, z, m, x, y } with m/x/y nil when the game gave no spot. A log row older than
--- since was never recorded here: the page counts it as an older fight.
function GK.WarStore()
    local w = GK.char.war
    if type(w) ~= "table" then
        w = {}
        GK.char.war = w
    end
    if type(w.f) ~= "table" then w.f = {} end
    if type(w.since) ~= "number" then w.since = time() end
    return w
end

--- Where you stand: the map and the spot on it in thousandths, or nil indoors, in an instance, or where the game
--- gives no position.
function GK.WarSpot()
    if IsInInstance and IsInInstance() then return nil end
    if not LIB.MyPosition then return nil end
    local ok, m, x, y = pcall(LIB.MyPosition)
    if not (ok and type(m) == "number" and type(x) == "number" and type(y) == "number") then return nil end
    return m, math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5)
end

--- One fight for the War Map, from the log row GK.AddLog has just written.
function GK.WarAdd(e)
    if type(e) ~= "table" or (e.k ~= "K" and e.k ~= "A" and e.k ~= "D") then return end
    local w = GK.WarStore()
    local m, x, y
    if e.k == "D" and deathSpot and GetTime() - deathSpot.at <= DEATH_SPOT_FOR then
        m, x, y = deathSpot.m, deathSpot.x, deathSpot.y
    elseif e.k ~= "D" then
        m, x, y = GK.WarSpot()
    end
    if e.k == "D" then deathSpot = nil end
    local row = { t = e.t or time(), k = e.k, n = e.n, c = e.c, l = e.l, z = e.z, m = m, x = x, y = y }
    local f = w.f
    f[#f + 1] = row
    while #f > MAX_WAR do table.remove(f, 1) end
    LIB.Fire("GK_WAR_FIGHT", row)
end

LIB.On("PLAYER_DEAD", function()
    local m, x, y = GK.WarSpot()
    deathSpot = m and { m = m, x = x, y = y, at = GetTime() } or nil
end)

-- ---------------------------------------------------------------------------
-- The zones
-- ---------------------------------------------------------------------------

--- Your fights for the War Map: the record's, and before it the log's (which kept only the zone). The made-up ones of
--- /grudge debug warmap (Debug.lua) instead while they are on.
function GK.WarFights()
    if GK.warFake then return GK.warFake end
    local w, out = GK.WarStore(), {}
    for _, f in ipairs(w.f) do out[#out + 1] = f end
    for _, e in ipairs(GK.char.log or {}) do
        if (e.k == "K" or e.k == "A" or e.k == "D") and type(e.t) == "number" and e.t < w.since then
            out[#out + 1] = e
        end
    end
    return out
end

--- Whether a fight is from before the record: the log's, with no spot.
function GK.WarOld(f)
    return not GK.warFake and type(f.t) == "number" and f.t < GK.WarStore().since
end

--- Who a zone belongs to: "mine" when your kills and assists there outnumber your deaths, "theirs" when the deaths
--- do, "even" for a tie.
function GK.WarOwner(k, a, d)
    if k + a > d then return "mine" end
    if d > k + a then return "theirs" end
    return "even"
end

--- How deep a zone's colour goes, in five steps: it stops at 15 fights, so a zone with 40 is no deeper than one with
--- 15 ("hvis noen har 20 kills et sted og et er 10m høy søyle", the owner, 2026-12-15).
function GK.WarLevel(n)
    if n >= 15 then return 5 end
    if n >= 10 then return 4 end
    if n >= 6 then return 3 end
    if n >= 3 then return 2 end
    return 1
end

--- The fights by zone: zoneOf(row) gives a fight's zone or nil, keep(row) says whether it counts. Returns
--- { [zone] = { k, d, a, n, lvl, own, list = { row, ... } newest first } }.
function GK.WarZones(rows, zoneOf, keep)
    local out = {}
    for _, f in ipairs(rows) do
        local z = (not keep or keep(f)) and zoneOf(f)
        if z then
            local t = out[z]
            if not t then
                t = { k = 0, d = 0, a = 0, list = {} }
                out[z] = t
            end
            if f.k == "K" then t.k = t.k + 1 elseif f.k == "D" then t.d = t.d + 1 else t.a = t.a + 1 end
            t.list[#t.list + 1] = f
        end
    end
    for _, t in pairs(out) do
        t.n = #t.list
        t.lvl = GK.WarLevel(t.n)
        t.own = GK.WarOwner(t.k, t.a, t.d)
        table.sort(t.list, function(p, q) return (p.t or 0) > (q.t or 0) end)
    end
    return out
end

--- How many more kills or assists win a zone: 0 when it is yours, 1 in a zone you never fought in.
function GK.WarNeed(t)
    if not t then return 1 end
    return math.max(0, t.d - (t.k + t.a) + 1)
end
