-- Grudgekeeper - the War Map's record: where each of your fights was. The War Map (UI/WarMap.lua) draws it.
-- Each kill, assist and death since this version keeps the spot you stood on: the map you were on and where on it,
-- in thousandths (LIB.MyPosition, the same read the kill orders' sightings use). The log (Core.lua, GK.AddLog) keeps
-- only the zone and at most 200 rows, so a fight from before keeps no spot: it counts on the War Map's page and never
-- makes a tile ("Only on the page", the owner, 2026-12-16). Indoors, in an instance or wherever the game gives no
-- position, a fight is kept with no spot, the same way.
-- The map draws tiles on the hex grid of each continent's own art (GK.WarHex); a tile belongs to you when your kills
-- and assists there outnumber your deaths (GK.WarOwner).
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
-- The hex grid (flat-topped hexes of radius R, in the map art's own pixels)
-- ---------------------------------------------------------------------------
local SQ3 = math.sqrt(3)

local function Round(v) return math.floor(v + 0.5) end

--- The hex a point falls in: axial q, r.
function GK.WarHex(x, y, R)
    local q = (2 / 3 * x) / R
    local r = (-x / 3 + SQ3 / 3 * y) / R
    local s = -q - r
    local rq, rr, rs = Round(q), Round(r), Round(s)
    local dq, dr, ds = math.abs(rq - q), math.abs(rr - r), math.abs(rs - s)
    if dq > dr and dq > ds then
        rq = -rr - rs
    elseif dr > ds then
        rr = -rq - rs
    end
    -- -0 and 0 are one hex, but not one key ("-0,0"): a tile would split in two
    if rq == 0 then rq = 0 end
    if rr == 0 then rr = 0 end
    return rq, rr
end

--- A hex's middle.
function GK.WarHexCentre(q, r, R)
    return R * 1.5 * q, R * SQ3 * (r + q / 2)
end

--- Who a tile belongs to in Your war: "mine" when your kills and assists there outnumber your deaths, "theirs" when
--- the deaths do, "even" for a tie.
function GK.WarOwner(k, a, d)
    if k + a > d then return "mine" end
    if d > k + a then return "theirs" end
    return "even"
end

--- How tall a tile stands, in five steps: it stops growing at 15 fights, so a place with 40 fights is no taller
--- than one with 15 ("hvis noen har 20 kills et sted og et er 10m høy søyle", the owner, 2026-12-15).
function GK.WarLevel(n)
    if n >= 15 then return 5 end
    if n >= 10 then return 4 end
    if n >= 6 then return 3 end
    if n >= 3 then return 2 end
    return 1
end

--- The fights in tiles: rows is a list of fights, spot(row) gives a fight's place on the map art (x, y) or nil,
--- keep(row) says whether it counts. Returns { [key] = { key, q, r, x, y, k, d, a, list = { row, ... } } }.
function GK.WarTiles(rows, R, spot, keep)
    local out = {}
    for _, f in ipairs(rows) do
        if not keep or keep(f) then
            local x, y = spot(f)
            if x then
                local q, r = GK.WarHex(x, y, R)
                local key = q .. "," .. r
                local t = out[key]
                if not t then
                    local cx, cy = GK.WarHexCentre(q, r, R)
                    t = { key = key, q = q, r = r, x = cx, y = cy, k = 0, d = 0, a = 0, list = {} }
                    out[key] = t
                end
                if f.k == "K" then t.k = t.k + 1 elseif f.k == "D" then t.d = t.d + 1 else t.a = t.a + 1 end
                t.list[#t.list + 1] = f
            end
        end
    end
    return out
end
