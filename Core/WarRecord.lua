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
local diedAt                 -- the same, kept after the death row has taken it, and with m nil where the game gave none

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
    diedAt = { m = m, x = x, y = y, at = GetTime() }
end)

--- Whether we died in the last DEATH_SPOT_FOR, and where: true and the map and spot as GK.WarSpot gives them (nil where
--- the game gave none). A sighting then says where we fell, not where the ghost stands (Sightings.lua's Spotted): the
--- kill order our death posts comes 1.5 s after it, and a quick release puts us at the graveyard by then ("it placed
--- the last seen location at the GY as I turned into a ghost", BalticaTV on CurseForge, 2026-12-22).
function GK.JustDied()
    if not (diedAt and GetTime() - diedAt.at <= DEATH_SPOT_FOR) then return false end
    return true, diedAt.m, diedAt.x, diedAt.y
end

-- ---------------------------------------------------------------------------
-- The zone a fight counts for: one of the honeycomb's zones (Core/WarHexData.lua), by the map it was on or the name
-- of its zone. Here and not in the War Map, since the guild's messages carry it too (Guild.lua: K, H, D, G and W).
-- ---------------------------------------------------------------------------
local zoneSet                                    -- [zone id] = true for every zone of the honeycomb
local zoneOfMap = {}                             -- [map id] = its honeycomb zone, or false off the honeycomb
local byName                                     -- [zone name] = its honeycomb zone

local function Zones()
    if not zoneSet then
        zoneSet = {}
        for _, z in ipairs(GK.WarHex and GK.WarHex.zones or {}) do zoneSet[z[1]] = true end
    end
    return zoneSet
end

local function MapInfo(id)
    local ok, info = pcall(C_Map.GetMapInfo, id)
    return ok and type(info) == "table" and info or nil
end

--- Whether id is one of the honeycomb's zones.
function GK.WarIsZone(id) return type(id) == "number" and Zones()[id] == true end

--- The honeycomb's zone a map lies in: itself, or the zone above it (a city, a cave, a part of a zone).
function GK.WarZoneOfMap(m)
    if type(m) ~= "number" then return nil end
    if zoneOfMap[m] ~= nil then return zoneOfMap[m] or nil end
    local set, id = Zones(), m
    for _ = 1, 10 do
        if not id or id <= 0 then break end
        if set[id] then
            zoneOfMap[m] = id
            return id
        end
        local info = MapInfo(id)
        id = info and info.parentMapID
    end
    zoneOfMap[m] = false
    return nil
end

--- A zone's name as the log keeps it (GetRealZoneText) to its honeycomb zone: the game's own names for the zones and
--- every map under them, then the English names the data was made with.
local function BuildNames()
    byName = {}
    for _, z in ipairs(GK.WarHex and GK.WarHex.zones or {}) do
        local info = MapInfo(z[1])
        if info and info.name then byName[info.name] = z[1] end
    end
    for _, C in ipairs({ 1414, 1415 }) do
        local ok, list = pcall(C_Map.GetMapChildrenInfo, C, nil, true)
        if ok and type(list) == "table" then
            for _, info in ipairs(list) do
                local z = type(info) == "table" and info.name and byName[info.name] == nil and GK.WarZoneOfMap(info.mapID)
                if z then byName[info.name] = z end
            end
        end
    end
    for _, z in ipairs(GK.WarHex and GK.WarHex.zones or {}) do
        if byName[z[2]] == nil then byName[z[2]] = z[1] end
    end
end

--- The zone a fight counts for, { m = map, z = zone name }: by where it was, else by its zone's name. Nil off the map.
function GK.WarZoneOf(f)
    local z = GK.WarZoneOfMap(f.m)
    if z then return z end
    if type(f.z) ~= "string" then return nil end
    if not byName then BuildNames() end
    return byName[f.z]
end

--- Forget what was looked up: the zones' names are read once a session (the smoke test's made-up maps change them).
function GK.WarForgetZones()
    zoneOfMap, byName = {}, nil
end

-- ---------------------------------------------------------------------------
-- The zones
-- ---------------------------------------------------------------------------

--- Your own fights: the record's, and before it the log's (which kept only the zone).
local function OwnFights()
    local w, out = GK.WarStore(), {}
    for _, f in ipairs(w.f) do out[#out + 1] = f end
    for _, e in ipairs(GK.char.log or {}) do
        if (e.k == "K" or e.k == "A" or e.k == "D") and type(e.t) == "number" and e.t < w.since then
            out[#out + 1] = e
        end
    end
    return out
end

--- Your fights for the War Map. The made-up ones of /grudge debug warmap (Debug.lua) instead while they are on.
function GK.WarFights()
    if GK.warFake then return GK.warFake end
    return OwnFights()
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

--- The fights by zone: zoneOf(row) gives a fight's zone or nil, keep(row) says whether it counts. Returns
--- { [zone] = { k, d, a, n, own, list = { row, ... } newest first } }.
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

-- ---------------------------------------------------------------------------
-- The guild's ground, the War Map's Guild view: guildmates compete for the zones (the owner, 2026-12-16). The one with
-- the most kills and assists in a zone holds it, a tie staying with whoever fought there first, and deaths take no
-- ground ("No, deaths don't count"). Yours from your own fights; a guildmate's from what they say of their own and
-- what you hear of them since (Guild.lua's W, K, H and G; "Both", the owner, 2026-12-17).
-- ---------------------------------------------------------------------------
GK.WAR_YOU = "@you"                              -- you, among the guildmates' names: no name has an @

--- A count per zone of the honeycomb, from fights (yours, never the made-up ones, when nil): { [zone] = { k = kills
--- and assists, d = deaths, wk, wd = the same this round, since the 1st (GK.RoundStart; the week until 2026-12-17),
--- f = when the first kill or assist there was } },
--- and when the last fight was.
function GK.WarTotals(fights)
    local out, last, from = {}, 0, GK.RoundStart()
    for _, f in ipairs(fights or OwnFights()) do
        local t = type(f.t) == "number" and f.t or 0
        if t > last then last = t end
        local id = GK.WarZoneOf(f)
        if id then
            local z = out[id]
            if not z then
                z = { k = 0, d = 0, wk = 0, wd = 0 }
                out[id] = z
            end
            local now = t >= from
            if f.k == "D" then
                z.d = z.d + 1
                if now then z.wd = z.wd + 1 end
            else
                z.k = z.k + 1
                if now then z.wk = z.wk + 1 end
                if not z.f or t < z.f then z.f = t end
            end
        end
    end
    return out, last
end

--- Who holds each zone: { [zone] = { by = { [who] = kills and assists }, dby = { [who] = deaths }, own = who holds it,
--- grave = who died there most } }, who a guildmate's name or GK.WAR_YOU. A zone with deaths only is held by nobody.
--- round: this round's fights only (the month, GK.RoundId).
function GK.WarGuild(round)
    local out, rid = {}, GK.RoundId()
    local function Add(who, id, z, thisRound)
        local k, d
        if round then
            k, d = thisRound and z.wk or 0, thisRound and z.wd or 0
        else
            k, d = z.k, z.d
        end
        k, d = tonumber(k) or 0, tonumber(d) or 0
        if k <= 0 and d <= 0 then return end
        local t = out[id]
        if not t then
            t = { by = {}, dby = {}, first = {} }
            out[id] = t
        end
        if k > 0 then t.by[who], t.first[who] = k, tonumber(z.f) or math.huge end
        if d > 0 then t.dby[who] = d end
    end
    for id, z in pairs(GK.WarTotals(GK.WarFights())) do Add(GK.WAR_YOU, id, z, true) end
    for who, e in pairs(GK.WarMates and GK.WarMates() or {}) do
        if who ~= GK.WAR_YOU and type(e) == "table" and type(e.z) == "table" then
            for id, z in pairs(e.z) do
                if type(z) == "table" and GK.WarIsZone(id) then Add(who, id, z, e.wid == rid) end
            end
        end
    end
    return GK.WarCrown(out)
end

--- Who holds each zone of out ({ [zone] = { by, first, dby } }): the most kills and assists, a tie to whoever was there
--- first, then by name; and who died there most. Guild's and Public's (PublicWar.lua) alike. Returns out.
function GK.WarCrown(out)
    for _, t in pairs(out) do
        for who, n in pairs(t.by) do
            local o = t.own
            if not o or n > t.by[o] or (n == t.by[o] and (t.first[who] < t.first[o]
                or (t.first[who] == t.first[o] and who < o))) then
                t.own = who
            end
        end
        for who, n in pairs(t.dby) do
            local g = t.grave
            if not g or n > t.dby[g] or (n == t.dby[g] and who < g) then t.grave = who end
        end
    end
    return out
end
