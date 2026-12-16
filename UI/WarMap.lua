-- Grudgekeeper - the War Map: your fights on the continent, each place you fought a hex tile of the real map.
-- A window of its own (/grudge map, or the map button beside the ledger's letters): on the left the continent's art,
-- seen at a slant and turned with the buttons, where each tile lands as a slab when its first fight comes in and grows
-- with every fight after (up to 15; Growing tiles off keeps them one height). The tile is red where your kills and
-- assists outnumber your deaths, grey-blue where your deaths do (GK.WarOwner). On the right the page: what you did on
-- this continent, a zone or a tile, and where you fight most.
-- Designed in the mockup (art/lab/pvpmap, rounds 1-7, 2026-12-15/16); this is its first build in the game. Not in yet:
-- a zone's own art, Guild war, the guild's gravestones, figures.
-- How it is drawn: the camera is a plain slant and turn (no perspective), so every flat piece of the map stays a
-- parallelogram on the screen. Each piece is a texture whose four corners are moved with SetVertexOffset, the way
-- the game draws a tilted texture. A tile's top is its piece of the map art, cut to the art's 256-pixel squares; its
-- sides are coloured quads. Each tile is a frame of its own, raised by how near it stands, so nearer tiles cover
-- further ones.
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")

local MEDIA = "Interface\\AddOns\\Grudgekeeper\\Media\\"
local WHITE = "Interface\\Buttons\\WHITE8X8"
local TITLE_FONT, TEXT_FONT = GK.TITLE_FONT or "Fonts\\MORPHEUS.ttf", GK.TEXT_FONT or "Fonts\\FRIZQT__.TTF"

local WIN_W, WIN_H = 1000, 560
local MAP_X, MAP_Y, MAP_W, MAP_H = 18, 34, 700, 508
local PAGE_X, PAGE_W = 738, 244

-- The camera: tilted as in the mockup (round 5), zoomed between a whole continent and a few zones
local TILT, ZMIN, ZMAX = 0.64, 1.1, 4.5
local SZ = 0.14 + 0.9 * math.sqrt(1 - TILT * TILT)       -- how far up a unit of height lifts on the screen
local R = 9                                              -- a tile's radius, in the continent art's pixels
local RAD, INNER = R * 0.97, R * 0.86                    -- the tile's rim, and its piece of the map inside it
local STEP, SAME = { 0.35, 0.65, 0.95, 1.25, 1.55 }, 0.55 -- heights by GK.WarLevel, in R; one height when not growing
local MAX_TILES = 1500
local WEEK = 7 * 86400
local CONTINENTS = { 1415, 1414 }                        -- Eastern Kingdoms, Kalimdor (uimap Type 2, build 71427)
local CONTINENT_TYPE = (Enum and Enum.UIMapType and Enum.UIMapType.Continent) or 2
local ZONE_TYPE = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3

-- The skins' colours for the tiles (the mockup's): sides and rim by owner, the shadow, how strongly the map shows
local SKIN = {
    parchment = { side = { mine = { 118, 38, 24 }, theirs = { 70, 78, 90 }, even = { 112, 84, 52 } },
        rim = { mine = { 150, 24, 14 }, theirs = { 52, 74, 104 }, even = { 96, 66, 34 } },
        shadow = { 58, 32, 8, 0.3 }, ghost = 0.34, ghostDesat = 0.45, depth = { 60, 35, 10, 0.26 } },
    classic = { side = { mine = { 104, 30, 20 }, theirs = { 40, 56, 76 }, even = { 80, 60, 38 } },
        rim = { mine = { 236, 170, 70 }, theirs = { 140, 176, 210 }, even = { 190, 150, 96 } },
        shadow = { 0, 0, 0, 0.5 }, ghost = 0.6, ghostDesat = 0, depth = { 0, 0, 0, 0.45 } },
}
local GOLD = { 255, 209, 0 }

local function Skin() return GK.Classic and GK.Classic() and SKIN.classic or SKIN.parchment end

--- The parchment as the ledger tones it (Window.lua's Tone): a little grey, a little darker.
local TONE_D, TONE_M = 0.30, 0.86
local function Tone(tex, r, g, b)
    tex:SetDesaturation(TONE_D)
    tex:SetVertexColor((r or 1) * TONE_M, (g or 1) * TONE_M, (b or 1) * TONE_M)
end
local function Clamp(v, a, b) return v < a and a or (v > b and b or v) end
local function Out(p) return 1 - (1 - p) ^ 3 end
local function Bounce(p)
    local n, d = 7.5625, 2.75
    if p < 1 / d then return n * p * p end
    if p < 2 / d then p = p - 1.5 / d return n * p * p + 0.75 end
    if p < 2.5 / d then p = p - 2.25 / d return n * p * p + 0.9375 end
    p = p - 2.625 / d
    return n * p * p + 0.984375
end

local win, view, ground, over, page
local S = { cont = nil, mode = "all", range = "all", zoom = ZMIN, cx = 0, cy = 0, yaw = 0, sel = nil, zone = nil,
    hov = nil, T = math.huge, replayed = false }
local TS = {}            -- [key] = a tile as drawn: its bin's counts and its frame, birth and height
local order = {}         -- the tiles from the furthest to the nearest
local orderYaw = nil     -- the turn the order was made for
local orderBase = nil    -- and the map's frame level then: raising the window moves it
local B = {}             -- this frame's camera (Cam)
local anim = {}          -- what moves: { replay = {...}, turn = {...}, drag = {...} }

-- ---------------------------------------------------------------------------
-- The fights
-- ---------------------------------------------------------------------------
--- The rows the map shows: the made-up ones of /grudge debug warmap (Debug.lua) while they are on, else yours.
local function Fights()
    if GK.warFake then return GK.warFake, true end
    return GK.WarStore().f, false
end

--- Your fights from before the War Map: log rows older than the record, with a zone and no spot.
local function Older()
    if GK.warFake then return {} end
    local since, out = GK.WarStore().since, {}
    for _, e in ipairs(GK.char.log or {}) do
        if (e.k == "K" or e.k == "A" or e.k == "D") and type(e.t) == "number" and e.t < since then out[#out + 1] = e end
    end
    return out
end

local contOf, rects, zonesOf, art = {}, {}, {}, {}

local function MapInfo(id)
    local ok, info = pcall(C_Map.GetMapInfo, id)
    return ok and info or nil
end

--- The continent a map lies on, or nil.
local function ContinentOf(m)
    if type(m) ~= "number" then return nil end
    if contOf[m] ~= nil then return contOf[m] or nil end
    local id, guard = m, 0
    while id and id > 0 and guard < 10 do
        local info = MapInfo(id)
        if not info then break end
        if info.mapType == CONTINENT_TYPE then
            contOf[m] = id
            return id
        end
        id, guard = info.parentMapID, guard + 1
    end
    contOf[m] = false
    return nil
end

--- The names of every zone on a continent, for fights that kept only their zone.
local function ZonesOf(C)
    if zonesOf[C] then return zonesOf[C] end
    local set = {}
    local ok, list = pcall(C_Map.GetMapChildrenInfo, C, nil, true)
    if ok and type(list) == "table" then
        for _, info in ipairs(list) do if info.name then set[info.name] = info.mapID end end
    end
    zonesOf[C] = set
    return set
end

--- The continent's art: its size in pixels, its squares and their files.
local function Art(C)
    if art[C] ~= nil then return art[C] or nil end
    local ok, layers = pcall(C_Map.GetMapArtLayers, C)
    local L = ok and type(layers) == "table" and layers[1]
    local ok2, files = pcall(C_Map.GetMapArtLayerTextures, C, 1)
    if not (L and L.layerWidth and L.tileWidth and ok2 and type(files) == "table" and #files > 0) then
        art[C] = false
        return nil
    end
    local a = { mw = L.layerWidth, mh = L.layerHeight, tw = L.tileWidth, th = L.tileHeight, files = files }
    a.cols, a.rows = math.ceil(a.mw / a.tw), math.ceil(a.mh / a.th)
    art[C] = a
    return a
end

--- Where a fight stands on continent C's art, in its pixels; nil for one with no spot or on another continent.
local function SpotOn(f, C, a)
    if not (f.m and f.x and f.y) or ContinentOf(f.m) ~= C then return nil end
    local key = f.m .. ":" .. C
    local rc = rects[key]
    if rc == nil then
        local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, f.m, C)
        rc = (ok and minX and maxX and maxX > minX and maxY > minY) and { minX, maxX, minY, maxY } or false
        rects[key] = rc
    end
    if not rc then return nil end
    return (rc[1] + f.x / 1000 * (rc[2] - rc[1])) * a.mw, (rc[3] + f.y / 1000 * (rc[4] - rc[3])) * a.mh
end

--- Whether a fight belongs to continent C: by its spot's map, else by its zone's name.
local function OnContinent(f, C)
    if f.m and ContinentOf(f.m) then return ContinentOf(f.m) == C end
    return f.z ~= nil and ZonesOf(C)[f.z] ~= nil
end

--- Whether a fight counts under the page's filters.
local function Counts(f)
    if S.mode == "kills" and f.k == "D" then return false end
    if S.mode == "deaths" and f.k ~= "D" then return false end
    if S.range == "week" and (f.t or 0) < time() - WEEK then return false end
    return true
end

-- ---------------------------------------------------------------------------
-- The camera
-- ---------------------------------------------------------------------------
local W, H = MAP_W, MAP_H

local function Cam(a)
    B.k = W / a.mw * S.zoom
    B.c, B.s = math.cos(S.yaw), math.sin(S.yaw)
end

--- A point of the map (x, y in the art's pixels, z its height) on the screen: x right, y down from the map's corner.
local function P(x, y, z)
    local dx, dy = x - S.cx, y - S.cy
    return W / 2 + (dx * B.c - dy * B.s) * B.k, H / 2 + ((dx * B.s + dy * B.c) * TILT - z * SZ) * B.k
end

--- The point of the map at height z under a point of the screen.
local function UnP(sx, sy, z)
    local rx = (sx - W / 2) / B.k
    local ry = ((sy - H / 2) / B.k + z * SZ) / TILT
    return S.cx + rx * B.c + ry * B.s, S.cy - rx * B.s + ry * B.c
end

--- Keep the zoom in range and the map's middle where the map is.
local function KeepIn(a)
    S.zoom = Clamp(S.zoom, ZMIN, ZMAX)
    Cam(a)
    local ac, as = math.abs(B.c), math.abs(B.s)
    local ex = (W / 2 * ac + H / 2 / TILT * as) / B.k
    local ey = (W / 2 * as + H / 2 / TILT * ac) / B.k
    S.cx = ex >= a.mw / 2 and a.mw / 2 or Clamp(S.cx, ex, a.mw - ex)
    S.cy = ey >= a.mh / 2 and a.mh / 2 or Clamp(S.cy, ey, a.mh - ey)
end

--- Frame the box x0..x1, y0..y1 of the art, turned back to north.
local function FitBox(a, x0, y0, x1, y1)
    S.yaw = 0
    local bw, bh = math.max(x1 - x0, R * 8), math.max(y1 - y0, R * 8)
    local k = math.min(W * 0.8 / bw, H * 0.75 / (bh * TILT))
    S.zoom = k * a.mw / W
    S.cx, S.cy = (x0 + x1) / 2, (y0 + y1) / 2
    KeepIn(a)
end

-- ---------------------------------------------------------------------------
-- Quads: a texture with its four corners moved
-- ---------------------------------------------------------------------------
--- A texture from owner's pool for this layer, anchored as a 1x1 at the map's top left; Draw moves its corners.
local function Take(owner, layer, sub)
    local pools = owner.pools
    if not pools then
        pools = {}
        owner.pools = pools
    end
    local key = layer .. (sub or 0)
    local pool = pools[key]
    if not pool then
        pool = { n = 0, layer = layer, sub = sub or 0 }
        pools[key] = pool
    end
    pool.n = pool.n + 1
    local t = pool[pool.n]
    if not t then
        t = owner:CreateTexture(nil, layer, nil, sub or 0)
        t:SetPoint("TOPLEFT", view, "TOPLEFT", 0, 0)
        t:SetSize(1, 1)
        if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
        if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
        pool[pool.n] = t
    end
    t:Show()
    return t
end

--- Start drawing an owner's textures again: each is taken anew, and End hides those not taken.
local function Begin(owner)
    for _, pool in pairs(owner.pools or {}) do pool.n = 0 end
end
local function End(owner)
    for _, pool in pairs(owner.pools or {}) do
        for i = pool.n + 1, #pool do pool[i]:Hide() end
    end
end

--- Move a texture's corners onto the screen points a, b, c, d, in order round the quad. The texture's own corners are
--- (0,0) top left, (1,0) top right, (1,1) bottom right and (0,1) bottom left; offsets count up, the screen down.
local function Corners(t, ax, ay, bx, by, cx, cy, dx, dy)
    t:SetVertexOffset(1, ax, -ay)
    t:SetVertexOffset(3, bx - 1, -by)
    t:SetVertexOffset(4, cx - 1, 1 - cy)
    t:SetVertexOffset(2, dx, 1 - dy)
end

-- two colours reused for each gradient: SetGradient reads them when it is called
local colTop, colBottom = CreateColor and CreateColor(1, 1, 1, 1), CreateColor and CreateColor(1, 1, 1, 1)

local function Colour(t, rgb, a)
    a = a or 1
    if t.rgb == rgb and t.ca == a then return end
    t.rgb, t.ca = rgb, a
    t:SetTexture(WHITE)
    t:SetVertexColor(rgb[1] / 255, rgb[2] / 255, rgb[3] / 255, a)
end

-- ---------------------------------------------------------------------------
-- The art's pieces, cut to its squares
-- ---------------------------------------------------------------------------
--- A polygon (flat list x1, y1, x2, y2, ...) cut to one side of a line x = v (axis 1) or y = v (axis 2).
local function Cut(src, axis, v, keepAbove)
    local out, n = {}, #src / 2
    if n == 0 then return out end
    local px, py = src[2 * n - 1], src[2 * n]
    local pa = axis == 1 and px or py
    local pin = (keepAbove and pa >= v) or (not keepAbove and pa <= v)
    for i = 1, n do
        local x, y = src[2 * i - 1], src[2 * i]
        local ca = axis == 1 and x or y
        local cin = (keepAbove and ca >= v) or (not keepAbove and ca <= v)
        if cin ~= pin then
            local f = (v - pa) / (ca - pa)
            out[#out + 1] = px + (x - px) * f
            out[#out + 1] = py + (y - py) * f
        end
        if cin then
            out[#out + 1] = x
            out[#out + 1] = y
        end
        px, py, pa, pin = x, y, ca, cin
    end
    return out
end

local function Hexagon(x, y, rad)
    local out = {}
    for i = 0, 5 do
        local ang = math.pi / 3 * i
        out[#out + 1] = x + rad * math.cos(ang)
        out[#out + 1] = y + rad * math.sin(ang)
    end
    return out
end

--- A tile's top as pieces of the art: { file, quads = { { x, y, u, v } * 4 } }, each a quad of one square, made once
--- per tile. A convex piece of n corners is a fan of quads from its first corner, the last one a triangle when n is odd.
local function TopPieces(a, x, y)
    local hex = Hexagon(x, y, INNER)
    local out = {}
    local c0, c1 = math.max(0, math.floor((x - INNER) / a.tw)), math.min(a.cols - 1, math.floor((x + INNER) / a.tw))
    local r0, r1 = math.max(0, math.floor((y - INNER) / a.th)), math.min(a.rows - 1, math.floor((y + INNER) / a.th))
    for row = r0, r1 do
        for col = c0, c1 do
            local x0, y0 = col * a.tw, row * a.th
            local p = Cut(Cut(Cut(Cut(hex, 1, x0, true), 1, x0 + a.tw, false), 2, y0, true), 2, y0 + a.th, false)
            local n = #p / 2
            local file = a.files[row * a.cols + col + 1]
            if n >= 3 and file then
                local function V(i) return { p[2 * i - 1], p[2 * i], (p[2 * i - 1] - x0) / a.tw, (p[2 * i] - y0) / a.th } end
                local i = 2
                while i + 1 <= n do
                    local d = (i + 2 <= n) and V(i + 2) or V(i + 1)
                    out[#out + 1] = { file = file, V(1), V(i), V(i + 1), d }
                    i = i + 2
                end
            end
        end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- The tiles
-- ---------------------------------------------------------------------------
local function HeightOf(L) return (GK.db.warGrow == false and SAME or STEP[L]) * R end

local function HeightNow(t, now)
    local p = Clamp((now - (t.hStart or 0)) / 0.42, 0, 1)
    return t.hFrom + (t.hTo - t.hFrom) * Out(p)
end

local framePool = {}
local function TileFrame()
    local f = table.remove(framePool)
    if not f then
        f = CreateFrame("Frame", nil, view)
        f:SetAllPoints(view)
    end
    f:Show()
    return f
end

--- The tiles of the page's continent under its filters, up to the replay's moment, with what changed since the last
--- look: a new tile lands, a taller one rises.
local function Sync(animate)
    local C = S.cont
    local a = C and Art(C)
    if not a then return end
    local rows = Fights()
    local bins = GK.WarTiles(rows, R, function(f) return SpotOn(f, C, a) end,
        function(f) return (f.t or 0) <= S.T and Counts(f) end)
    local now, n = GetTime(), 0
    for key, b in pairs(bins) do
        n = n + 1
        if n > MAX_TILES then break end
        local total = b.k + b.a + b.d
        local L = GK.WarLevel(total)
        local hh = HeightOf(L)
        local t = TS[key]
        if not t then
            t = { key = key, x = b.x, y = b.y, born = animate and now or -1e9, hFrom = hh, hTo = hh, hStart = -1e9,
                frame = TileFrame(), pieces = TopPieces(a, b.x, b.y), zone = nil }
            TS[key] = t
            orderYaw = nil
        elseif hh ~= t.hTo then
            t.hFrom, t.hTo, t.hStart = HeightNow(t, now), hh, animate and now or -1e9
        end
        t.L, t.n, t.k, t.d, t.a, t.list = L, total, b.k, b.d, b.a, b.list
        t.own = GK.WarOwner(b.k, b.a, b.d)
        t.zone = b.list[#b.list].z
    end
    for key, t in pairs(TS) do
        if not bins[key] then
            t.frame:Hide()
            framePool[#framePool + 1] = t.frame
            TS[key] = nil
            orderYaw = nil
            if S.sel == key then S.sel = nil end
        end
    end
end

local function ClearTiles()
    for key, t in pairs(TS) do
        t.frame:Hide()
        framePool[#framePool + 1] = t.frame
        TS[key] = nil
    end
    orderYaw = nil
end

--- The tiles from the furthest to the nearest, each frame a level above the one behind it.
local function Order()
    local base = view:GetFrameLevel() + 2
    if orderYaw == S.yaw and orderBase == base then return end
    wipe(order)
    for _, t in pairs(TS) do
        t.depth = t.x * B.s + t.y * B.c
        order[#order + 1] = t
    end
    table.sort(order, function(p, q)
        if p.depth ~= q.depth then return p.depth < q.depth end
        return p.x < q.x
    end)
    for i, t in ipairs(order) do t.frame:SetFrameLevel(base + i) end
    over:SetFrameLevel(base + MAX_TILES + 2)
    orderYaw, orderBase = S.yaw, base
end

--- Draw one tile: its sides that face us, its rim and its piece of the map on top. Returns whether it still moves.
local function DrawTile(t, now, K)
    local f = t.frame
    Begin(f)
    local h, base = HeightNow(t, now), 0
    local moving = now - (t.hStart or 0) < 0.42
    local pb = (now - t.born) / 0.56
    local alpha = 1
    if pb < 1 then
        moving = true
        base = (1 - Bounce(Clamp(pb, 0, 1))) * R * 4
        h = h + base
        alpha = Clamp(pb * 5, 0, 1)
    end
    if S.hov == t.key then h = h + R * 0.2 end
    f:SetAlpha(alpha)
    local sc = K.side[t.own]
    -- the sides
    local sp = t.sp or {}
    t.sp = sp
    sp.n = 0
    for i = 0, 5 do
        local ang = math.pi / 3 * i + math.pi / 6
        local nx, ny = math.cos(ang), math.sin(ang)
        local down = nx * B.s + ny * B.c
        if down > 0.02 then
            local across = nx * B.c - ny * B.s
            local a1, a2 = math.pi / 3 * i, math.pi / 3 * (i + 1)
            local x1, y1 = t.x + RAD * math.cos(a1), t.y + RAD * math.sin(a1)
            local x2, y2 = t.x + RAD * math.cos(a2), t.y + RAD * math.sin(a2)
            local p1x, p1y = P(x1, y1, h)
            local p2x, p2y = P(x2, y2, h)
            local p3x, p3y = P(x2, y2, base)
            local p4x, p4y = P(x1, y1, base)
            local tex = Take(f, "BORDER")
            if not tex.white then
                tex.white = true
                tex:SetTexture(WHITE)
                tex:SetVertexColor(1, 1, 1, 1)
            end
            local lit = 0.55 + 0.45 * down - 0.25 * across
            local m = 0.16 * lit
            colTop:SetRGBA((sc[1] + (255 - sc[1]) * m) / 255, (sc[2] + (255 - sc[2]) * m) / 255,
                (sc[3] + (255 - sc[3]) * m) / 255, 1)
            colBottom:SetRGBA(sc[1] * 0.5 / 255, sc[2] * 0.5 / 255, sc[3] * 0.5 / 255, 1)
            tex:SetGradient("VERTICAL", colBottom, colTop)
            Corners(tex, p1x, p1y, p2x, p2y, p3x, p3y, p4x, p4y)
            local o = sp.n
            sp[o + 1], sp[o + 2], sp[o + 3], sp[o + 4], sp[o + 5], sp[o + 6], sp[o + 7], sp[o + 8] =
                p1x, p1y, p2x, p2y, p3x, p3y, p4x, p4y
            sp.n = o + 8
        end
    end
    -- the rim: the whole hexagon in the owner's colour (gold when chosen), the map laid inside it
    local hx = t.hx or {}
    t.hx = hx
    for i = 0, 5 do
        local ang = math.pi / 3 * i
        hx[2 * i + 1], hx[2 * i + 2] = P(t.x + RAD * math.cos(ang), t.y + RAD * math.sin(ang), h)
    end
    local rim = S.sel == t.key and GOLD or K.rim[t.own]
    local top = Take(f, "ARTWORK", 0)
    Colour(top, rim)
    Corners(top, hx[7], hx[8], hx[9], hx[10], hx[11], hx[12], hx[1], hx[2])        -- corners 3, 4, 5, 0
    local bottom = Take(f, "ARTWORK", 0)
    Colour(bottom, rim)
    Corners(bottom, hx[1], hx[2], hx[3], hx[4], hx[5], hx[6], hx[7], hx[8])        -- corners 0, 1, 2, 3
    for _, q in ipairs(t.pieces) do
        local tex = Take(f, "ARTWORK", 1)
        local A, Bq, Cq, D = q[1], q[2], q[3], q[4]
        if tex.q ~= q then
            tex.q = q
            tex:SetTexture(q.file)
            tex:SetVertexColor(1, 1, 1, 1)
            tex:SetTexCoord(A[3], A[4], D[3], D[4], Bq[3], Bq[4], Cq[3], Cq[4])
        end
        local ax, ay = P(A[1], A[2], h)
        local bx, by = P(Bq[1], Bq[2], h)
        local cx, cy = P(Cq[1], Cq[2], h)
        local dx, dy = P(D[1], D[2], h)
        Corners(tex, ax, ay, bx, by, cx, cy, dx, dy)
    end
    End(f)
    t.drawnH = h
    return moving
end

local shadowPts = {}

--- The ground: the paper (or the bronze), the continent's art printed faintly on it, and each tile's shadow.
local function DrawGround(a, K)
    Begin(ground)
    for row = 0, a.rows - 1 do
        for col = 0, a.cols - 1 do
            local file = a.files[row * a.cols + col + 1]
            if file then
                local x0, y0, x1, y1 = col * a.tw, row * a.th, (col + 1) * a.tw, (row + 1) * a.th
                local tex = Take(ground, "BACKGROUND", 2)
                if tex.file ~= file then
                    tex.file = file
                    tex:SetTexture(file)
                    tex:SetTexCoord(0, 1, 0, 1)
                end
                tex:SetDesaturation(K.ghostDesat)
                tex:SetVertexColor(1, 1, 1, K.ghost)
                local ax, ay = P(x0, y0, 0)
                local bx, by = P(x1, y0, 0)
                local cx, cy = P(x1, y1, 0)
                local dx, dy = P(x0, y1, 0)
                Corners(tex, ax, ay, bx, by, cx, cy, dx, dy)
            end
        end
    end
    local sh, p = K.shadow, shadowPts
    for _, t in pairs(TS) do
        local h = t.drawnH or t.hTo
        local ox, oy = h * 0.22, h * 0.3
        for i = 0, 5 do
            local ang = math.pi / 3 * i
            p[2 * i + 1], p[2 * i + 2] = P(t.x + ox + RAD * math.cos(ang), t.y + oy + RAD * math.sin(ang), 0)
        end
        for half = 1, 2 do
            local tex = Take(ground, "BORDER", 0)
            Colour(tex, sh, sh[4] * (t.frame:GetAlpha() or 1))
            if half == 1 then
                Corners(tex, p[7], p[8], p[9], p[10], p[11], p[12], p[1], p[2])
            else
                Corners(tex, p[1], p[2], p[3], p[4], p[5], p[6], p[7], p[8])
            end
        end
    end
    End(ground)
end

local RenderPage, EmptyNote

--- Draw everything for this moment. Returns whether anything still moves.
local function Draw()
    local C = S.cont
    local a = C and Art(C)
    if not (win and win:IsShown() and a) then return false end
    KeepIn(a)
    Order()
    local now, K, moving = GetTime(), Skin(), false
    for _, t in ipairs(order) do
        if DrawTile(t, now, K) then moving = true end
    end
    DrawGround(a, K)
    return moving
end

-- ---------------------------------------------------------------------------
-- What moves: a replay, a turn, a drag; the frame's OnUpdate runs only while one does
-- ---------------------------------------------------------------------------
local Step

local function Animate()
    if view and not view:GetScript("OnUpdate") then view:SetScript("OnUpdate", Step) end
end

local function StopReplay()
    anim.replay = nil
    S.T = math.huge
end

Step = function(self)
    if not win:IsShown() then
        self:SetScript("OnUpdate", nil)
        return
    end
    local now = GetTime()
    local busy = false
    local r = anim.replay
    if r then
        local i = math.min(#r.list, math.floor((now - r.start) / r.per) + 1)
        if i ~= r.i then
            r.i = i
            S.T = r.list[i].t
            Sync(true)
            orderYaw = nil
        end
        if i >= #r.list then
            StopReplay()
            Sync(false)
            RenderPage()
        else
            busy = true
        end
    end
    local tn = anim.turn
    if tn then
        local p = Clamp((now - tn.start) / 0.35, 0, 1)
        S.yaw = tn.from + (tn.to - tn.from) * Out(p)
        orderYaw = nil
        if p >= 1 then anim.turn = nil else busy = true end
    end
    local d = anim.drag
    if d then
        busy = true
        local x, y = GetCursorPosition()
        local s = view:GetEffectiveScale()
        local dsx, dsy = (x / s - d.x) , (d.y - y / s)
        if math.abs(dsx) + math.abs(dsy) > 3 then d.moved = true end
        if d.moved then
            local rx, ry = dsx / B.k, dsy / (B.k * TILT)
            S.cx = d.cx - (rx * B.c + ry * B.s)
            S.cy = d.cy - (-rx * B.s + ry * B.c)
        end
    end
    if Draw() then busy = true end
    if not busy then self:SetScript("OnUpdate", nil) end
end

--- Play every placed fight of this view again, in the order they came, each landing as a slab.
local function Replay()
    local C = S.cont
    local a = C and Art(C)
    if not a then return end
    local list = {}
    for _, f in ipairs(Fights()) do
        if Counts(f) and SpotOn(f, C, a) then list[#list + 1] = f end
    end
    if #list == 0 then return end
    table.sort(list, function(p, q) return (p.t or 0) < (q.t or 0) end)
    -- frame every fight first, turned back to north
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, f in ipairs(list) do
        local x, y = SpotOn(f, C, a)
        x0, y0, x1, y1 = math.min(x0, x), math.min(y0, y), math.max(x1, x), math.max(y1, y)
    end
    FitBox(a, x0, y0, x1, y1)
    ClearTiles()
    S.sel = nil
    anim.replay = { list = list, i = 0, start = GetTime() + 0.25, per = Clamp(5 / #list, 0.02, 0.35) }
    S.T = (list[1].t or 0) - 1
    Sync(false)
    RenderPage()
    Animate()
end

local function Turn(by)
    anim.turn = { from = S.yaw, to = S.yaw + by, start = GetTime() }
    Animate()
end

local function ZoomAt(sx, sy, factor)
    local a = S.cont and Art(S.cont)
    if not a then return end
    Cam(a)
    local bx, by = UnP(sx, sy, 0)
    S.zoom = Clamp(S.zoom * factor, ZMIN, ZMAX)
    Cam(a)
    local ax, ay = UnP(sx, sy, 0)
    S.cx, S.cy = S.cx + bx - ax, S.cy + by - ay
    KeepIn(a)
    Draw()
end

-- ---------------------------------------------------------------------------
-- Pointing: which tile, or which zone, is under the mouse
-- ---------------------------------------------------------------------------
local function Inside(px, py, pts, from, count)
    -- a convex polygon's points pts[from..], count corners, in order either way round
    local sign = 0
    for i = 0, count - 1 do
        local j = (i + 1) % count
        local ax, ay = pts[from + 2 * i], pts[from + 2 * i + 1]
        local bx, by = pts[from + 2 * j], pts[from + 2 * j + 1]
        local cross = (bx - ax) * (py - ay) - (by - ay) * (px - ax)
        if cross ~= 0 then
            local sg = cross > 0 and 1 or -1
            if sign == 0 then sign = sg elseif sg ~= sign then return false end
        end
    end
    return true
end

local function Cursor()
    local x, y = GetCursorPosition()
    local s = view:GetEffectiveScale()
    return x / s - view:GetLeft(), view:GetTop() - y / s
end

local function TileAt(sx, sy)
    for i = #order, 1, -1 do
        local t = order[i]
        if t.hx and Inside(sx, sy, t.hx, 1, 6) then return t end
        local sp = t.sp
        if sp then
            for o = 0, sp.n - 8, 8 do
                if Inside(sx, sy, sp, o + 1, 4) then return t end
            end
        end
    end
end

--- The zone under a point of the map, as { mapID, name }, or nil.
local function ZoneAt(sx, sy)
    local a = S.cont and Art(S.cont)
    if not a then return nil end
    local x, y = UnP(sx, sy, 0)
    if x < 0 or y < 0 or x > a.mw or y > a.mh then return nil end
    local ok, info = pcall(C_Map.GetMapInfoAtPosition, S.cont, x / a.mw, y / a.mh)
    if ok and info and info.mapType == ZONE_TYPE then return info end
    return nil
end

local function Plural(n, word) return ("%d %s%s"):format(n, word, n == 1 and "" or "s") end

local tipFor = nil       -- what the tooltip shows now: a tile's key, "z" .. a zone, or nil
local function Hover()
    if not (view and view:IsMouseOver()) then return end
    local sx, sy = Cursor()
    local t = not anim.drag and TileAt(sx, sy)
    local key = t and t.key or nil
    if key ~= S.hov then
        S.hov = key
        Draw()
    end
    local z = not anim.drag and not t and ZoneAt(sx, sy) or nil
    local want = t and t.key or (z and ("z" .. tostring(z.mapID))) or nil
    if want == tipFor then return end
    tipFor = want
    GameTooltip:Hide()
    if t then
        GameTooltip:SetOwner(view, "ANCHOR_CURSOR")
        GameTooltip:AddLine(t.zone or "?", 1, 1, 1)
        GameTooltip:AddLine(("%s · %s · %s"):format(Plural(t.k, "kill"), Plural(t.d, "death"), Plural(t.a, "assist")))
        GameTooltip:AddLine("Click to see each fight.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    elseif z then
        GameTooltip:SetOwner(view, "ANCHOR_CURSOR")
        GameTooltip:AddLine(z.name or "?", 1, 1, 1)
        GameTooltip:AddLine("Click to see this zone.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end
end

local function Click(sx, sy)
    tipFor = nil
    local t = TileAt(sx, sy)
    if t then
        S.sel = (S.sel ~= t.key) and t.key or nil
        S.zone = S.sel and t.zone or S.zone
    else
        local z = ZoneAt(sx, sy)
        S.sel = nil
        S.zone = z and z.name or nil
        if z then
            local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, z.mapID, S.cont)
            local a = Art(S.cont)
            if ok and minX and a then FitBox(a, minX * a.mw, minY * a.mh, maxX * a.mw, maxY * a.mh) end
        end
    end
    GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
    Draw()
    RenderPage()
end

-- ---------------------------------------------------------------------------
-- The page
-- ---------------------------------------------------------------------------
local function Ink(fs, colour, font, size)
    if GK.Ink then GK.Ink(fs, colour, font, size) else fs:SetFont(font, size) end
end

local function Label(parent, colour, font, size, width)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    Ink(fs, colour, font, size)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    if width then fs:SetWidth(width) end
    fs:SetWordWrap(width ~= nil)
    return fs
end

--- A word to click, in the page's ink, in blood while it is the one chosen.
local function Link(parent, text, onClick)
    local b = CreateFrame("Button", nil, parent)
    b.fs = Label(b, GK.FADED, TEXT_FONT, 12)
    b.fs:SetPoint("LEFT")
    b:SetScript("OnClick", function(self)
        GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
        onClick(self)
    end)
    function b.Set(self, label, on)
        self.fs:SetText(label)
        Ink(self.fs, on and GK.BLOOD or GK.FADED, TEXT_FONT, 12)
        self:SetSize(self.fs:GetStringWidth() + 2, 16)
    end
    b:SetScript("OnEnter", function(self) self.fs:SetAlpha(0.75) end)
    b:SetScript("OnLeave", function(self) self.fs:SetAlpha(1) end)
    b:Set(text, false)
    return b
end

local function Tally(list)
    local k, d, a = 0, 0, 0
    for _, f in ipairs(list) do
        if f.k == "K" then k = k + 1 elseif f.k == "D" then d = d + 1 else a = a + 1 end
    end
    return k, d, a
end

local function RowText(f)
    local who = GK.Show and GK.Show(f.n) or tostring(f.n)
    if f.k == "K" then return "You killed " .. who end
    if f.k == "A" then return "Assist on " .. who end
    return who .. " killed you"
end

local function Age(t)
    local s = GK.Ago and GK.Ago(t) or ""
    return (s:gsub(" ago$", ""))
end

local rows = {}
local function Row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, page)
    r:SetSize(PAGE_W, 18)
    r.text = Label(r, GK.INK, TEXT_FONT, 12)
    r.text:SetPoint("LEFT", 0, 0)
    r.text:SetWidth(PAGE_W - 56)
    r.text:SetWordWrap(false)
    r.right = Label(r, GK.FADED, TEXT_FONT, 11)
    r.right:SetPoint("RIGHT", 0, 0)
    r.right:SetJustifyH("RIGHT")
    r.bars = {}
    for j, colour in ipairs({ GK.INK, GK.BLOOD, GK.FADED }) do
        local b = r:CreateTexture(nil, "ARTWORK")
        b:SetHeight(3)
        b.colour = colour
        r.bars[j] = b
    end
    r:SetScript("OnClick", function(self)
        if self.zone then
            GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            S.zone, S.sel = self.zone, nil
            local set, a = ZonesOf(S.cont), Art(S.cont)
            local id = set[self.zone]
            local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, id or 0, S.cont)
            if ok and minX and a then FitBox(a, minX * a.mw, minY * a.mh, maxX * a.mw, maxY * a.mh) end
            Draw()
            RenderPage()
        end
    end)
    rows[i] = r
    return r
end

local function Bars(r, k, d, a, most)
    local width = PAGE_W - 56
    local x = 0
    for j, n in ipairs({ k, a, d }) do
        local b = r.bars[j]
        local c = j == 1 and GK.INK or (j == 2 and GK.FADED or GK.BLOOD)
        b:SetColorTexture(c[1], c[2], c[3], 0.8)
        local w = most > 0 and width * n / most or 0
        if w >= 1 then
            b:ClearAllPoints()
            b:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", x, -1)
            b:SetWidth(w)
            b:Show()
            x = x + w
        else
            b:Hide()
        end
    end
end

local function ContinentName(C)
    local info = MapInfo(C)
    return info and info.name or "?"
end

RenderPage = function()
    if not (page and win:IsShown()) then return end
    local C = S.cont
    local a = C and Art(C)
    local fake = GK.warFake ~= nil
    local all = {}
    for _, f in ipairs(Fights()) do if OnContinent(f, C) and Counts(f) then all[#all + 1] = f end end
    local older = 0
    for _, f in ipairs(Older()) do
        if OnContinent(f, C) and Counts(f) then
            all[#all + 1] = f
            older = older + 1
        end
    end
    local t = S.sel and TS[S.sel]
    local here = all
    if t then
        here = t.list
    elseif S.zone then
        here = {}
        for _, f in ipairs(all) do if f.z == S.zone then here[#here + 1] = f end end
    end
    page.title:SetText(t and (t.zone or "?") or S.zone or ContinentName(C))
    -- the continents to switch between, and the way back from a zone or a tile
    page.back:SetShown(t ~= nil or S.zone ~= nil)
    page.back:Set(t and S.zone and ("Back to " .. S.zone) or ("Back to " .. ContinentName(C)), false)
    for i, link in ipairs(page.conts) do
        local id = CONTINENTS[i]
        link:SetShown(not page.back:IsShown() and Art(id) ~= nil)
        link:Set(ContinentName(id), id == C)
    end
    page.modes[1]:Set("All fights", S.mode == "all")
    page.modes[2]:Set("Kills", S.mode == "kills")
    page.modes[3]:Set("Deaths", S.mode == "deaths")
    page.ranges[1]:Set("All time", S.range == "all")
    page.ranges[2]:Set("This week", S.range == "week")
    local k, d, as = Tally(here)
    page.k:SetText(k)
    page.d:SetText(d)
    page.a:SetText(as)
    -- what the page says about itself
    local note
    if fake then
        note = "Made-up fights, to show the map. Type /grudge debug warmap off to see your own."
    elseif t then
        note = Plural(t.n, "fight") .. " on this tile."
    elseif older > 0 and not S.zone then
        note = "Fights from before the War Map are counted here. Only new fights get a tile."
    end
    page.note:SetText(note or "")
    page.note:SetShown(note ~= nil)
    -- the list: where you fight on a continent, the fights in a zone or on a tile
    local y = -(page.note:IsShown() and (page.note:GetStringHeight() + 12) or 0)
    page.list:ClearAllPoints()
    page.list:SetPoint("TOPLEFT", page.tallyBox, "BOTTOMLEFT", 0, y - 14)
    local used = 0
    if not t and not S.zone then
        page.list:SetText("Where you fight")
        local by, names = {}, {}
        for _, f in ipairs(all) do
            local z = f.z or "?"
            local e = by[z]
            if not e then
                e = { z = z, k = 0, d = 0, a = 0 }
                by[z] = e
                names[#names + 1] = e
            end
            if f.k == "K" then e.k = e.k + 1 elseif f.k == "D" then e.d = e.d + 1 else e.a = e.a + 1 end
        end
        table.sort(names, function(p, q) return p.k + p.d + p.a > q.k + q.d + q.a end)
        local most = names[1] and (names[1].k + names[1].d + names[1].a) or 0
        for i = 1, math.min(8, #names) do
            local e = names[i]
            local r = Row(i)
            used = i
            r.zone = e.z
            r.text:SetText(e.z)
            Ink(r.text, GK.INK, TEXT_FONT, 12)
            r.right:SetText(e.k + e.d + e.a)
            Bars(r, e.k, e.d, e.a, most)
            r:EnableMouse(true)
        end
        if #names == 0 then
            page.list:SetText("No fights here yet")
        end
    else
        page.list:SetText(t and "Fights on this tile" or "Fights here")
        local list = {}
        for _, f in ipairs(here) do list[#list + 1] = f end
        table.sort(list, function(p, q) return (p.t or 0) > (q.t or 0) end)
        for i = 1, math.min(9, #list) do
            local f = list[i]
            local r = Row(i)
            used = i
            r.zone = nil
            r.text:SetText(RowText(f))
            local ink = GK.ClassInk and GK.ClassInk(f.c)
            Ink(r.text, ink or (f.k == "D" and GK.BLOOD or GK.INK), TEXT_FONT, 12)
            r.right:SetText(f.t and Age(f.t) or "")
            for _, b in ipairs(r.bars) do b:Hide() end
            r:EnableMouse(false)
        end
        if #list == 0 then page.list:SetText("No fights here yet") end
    end
    for i, r in ipairs(rows) do
        if i <= used then
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", page.list, "BOTTOMLEFT", 0, -6 - (i - 1) * 21)
            r:Show()
        else
            r:Hide()
        end
    end
    page.grow:SetChecked(GK.db.warGrow ~= false)
    EmptyNote(a)
end

EmptyNote = function(a)
    local any = next(TS) ~= nil
    local placed = false
    if not any and a and not anim.replay then
        for _, f in ipairs(Fights()) do
            if SpotOn(f, S.cont, a) then
                placed = true
                break
            end
        end
    end
    local show = not any and not anim.replay
    over.empty:SetShown(show)
    over.emptySmall:SetShown(show)
    if show then
        over.empty:SetText(placed and "No tiles for these filters" or "No tiles yet")
        over.emptySmall:SetText(placed and "Pick All fights and All time to see them all."
            or "Your next fight places the first one.")
    end
end

-- ---------------------------------------------------------------------------
-- A new fight while the map is open
-- ---------------------------------------------------------------------------
local toastId = 0
local function Toast(title, line)
    toastId = toastId + 1
    local id = toastId
    over.toast:SetText(title)
    over.toastLine:SetText(line or "")
    over.toastBox:Show()
    C_Timer.After(3.5, function() if toastId == id then over.toastBox:Hide() end end)
end

LIB.Listen("GK_WAR_FIGHT", function(row)
    if not (win and win:IsShown()) or anim.replay then return end
    local C = S.cont
    local a = C and Art(C)
    if not (a and SpotOn(row, C, a)) then
        RenderPage()
        return
    end
    -- the first tile in its zone: no other placed fight there before it
    local first = true
    for _, f in ipairs(Fights()) do
        if f ~= row and f.z == row.z and SpotOn(f, C, a) then
            first = false
            break
        end
    end
    Sync(true)
    Animate()
    RenderPage()
    if first and row.z then Toast("First tile in " .. row.z, RowText(row)) end
end)

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------
local function Look()
    if not win then return end
    if GK.Classic and GK.Classic() then
        win.sheet:SetAtlas("heavybronze-frame-background")
        win.sheet:SetDesaturation(0)
        win.sheet:SetVertexColor(1, 1, 1)
        view.paper:SetAtlas("heavybronze-frame-background")
        view.paper:SetDesaturation(0)
        view.paper:SetVertexColor(0.8, 0.8, 0.8)
    else
        win.sheet:SetTexture(MEDIA .. "sheet_wide")
        win.sheet:SetTexCoord(0, 1, 0, 1)
        view.paper:SetTexture(MEDIA .. "sheet_wide")
        view.paper:SetTexCoord(0.05, 0.75, 0.05, 0.95)
        Tone(win.sheet)
        Tone(view.paper, 0.92, 0.88, 0.8)
    end
    local d = Skin().depth
    over.shade:SetGradient("VERTICAL", CreateColor(d[1] / 255, d[2] / 255, d[3] / 255, 0),
        CreateColor(d[1] / 255, d[2] / 255, d[3] / 255, d[4]))
end

local function MapButton(parent, atlas, tip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(26, 26)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(0, 0, 0, 0.45)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("CENTER")
    b.icon:SetSize(18, 18)
    b.icon:SetAtlas(atlas)
    local lit = b:CreateTexture(nil, "HIGHLIGHT")     -- a button's HIGHLIGHT layer shows while the mouse is on it
    lit:SetAllPoints()
    lit:SetColorTexture(1, 0.8, 0.4, 0.2)
    lit:SetBlendMode("ADD")
    b:SetScript("OnClick", function()
        GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
        onClick()
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(tip, 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function BuildPage()
    page = CreateFrame("Frame", nil, win)
    page:SetPoint("TOPLEFT", win, "TOPLEFT", PAGE_X, -MAP_Y)
    page:SetSize(PAGE_W, MAP_H)
    page:SetFrameLevel(win:GetFrameLevel() + 3)
    page.title = Label(page, GK.INK, TITLE_FONT, 24, PAGE_W)
    page.title:SetPoint("TOPLEFT", 0, 0)
    page.title:SetWordWrap(false)
    page.back = Link(page, "Back", function()
        if S.sel and S.zone then
            S.sel = nil
        else
            S.sel, S.zone = nil, nil
            local a = Art(S.cont)
            if a then FitBox(a, 0, 0, a.mw, a.mh) end
        end
        Draw()
        RenderPage()
    end)
    page.back:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -6)
    page.conts = {}
    for i, id in ipairs(CONTINENTS) do
        local link = Link(page, "", function()
            if S.cont == id then return end
            S.cont, S.sel, S.zone = id, nil, nil
            StopReplay()
            ClearTiles()
            Sync(false)
            local a = Art(id)
            if a then FitBox(a, 0, 0, a.mw, a.mh) end
            Draw()
            RenderPage()
        end)
        if i == 1 then
            link:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -6)
        else
            link:SetPoint("LEFT", page.conts[i - 1], "RIGHT", 12, 0)
        end
        page.conts[i] = link
    end
    local function Filter(key, value)
        return function()
            S[key] = value
            S.sel = nil
            StopReplay()
            Sync(false)
            Draw()
            RenderPage()
        end
    end
    page.modes = {}
    for i, v in ipairs({ "all", "kills", "deaths" }) do
        local link = Link(page, "", Filter("mode", v))
        if i == 1 then link:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -30)
        else link:SetPoint("LEFT", page.modes[i - 1], "RIGHT", 10, 0) end
        page.modes[i] = link
    end
    page.ranges = {}
    for i, v in ipairs({ "all", "week" }) do
        local link = Link(page, "", Filter("range", v))
        if i == 1 then link:SetPoint("TOPLEFT", page.modes[1], "BOTTOMLEFT", 0, -4)
        else link:SetPoint("LEFT", page.ranges[i - 1], "RIGHT", 10, 0) end
        page.ranges[i] = link
    end
    -- the three numbers
    page.tallyBox = CreateFrame("Frame", nil, page)
    page.tallyBox:SetSize(PAGE_W, 46)
    page.tallyBox:SetPoint("TOPLEFT", page.ranges[1], "BOTTOMLEFT", 0, -12)
    local third = PAGE_W / 3
    for i, spec in ipairs({ { "k", "kills", GK.INK }, { "d", "deaths", GK.BLOOD }, { "a", "assists", GK.FADED } }) do
        local n = Label(page.tallyBox, spec[3], TITLE_FONT, 26)
        n:SetPoint("TOP", page.tallyBox, "TOPLEFT", third * (i - 0.5), 0)
        n:SetJustifyH("CENTER")
        local l = Label(page.tallyBox, GK.FADED, TEXT_FONT, 11)
        l:SetPoint("TOP", n, "BOTTOM", 0, -2)
        l:SetJustifyH("CENTER")
        l:SetText(spec[2])
        page[spec[1]] = n
    end
    page.note = Label(page, GK.FADED, TEXT_FONT, 11, PAGE_W)
    page.note:SetPoint("TOPLEFT", page.tallyBox, "BOTTOMLEFT", 0, -10)
    page.list = Label(page, GK.INK, TITLE_FONT, 15)
    -- the foot: Growing tiles and Replay
    page.grow = CreateFrame("CheckButton", nil, page, "MinimalCheckboxTemplate")
    page.grow:SetSize(22, 22)
    page.grow:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", -4, 2)
    page.grow.label = Label(page, GK.INK, TEXT_FONT, 12)
    page.grow.label:SetPoint("LEFT", page.grow, "RIGHT", 2, 0)
    page.grow.label:SetText("Growing tiles")
    page.grow:SetScript("OnClick", function(self)
        GK.db.warGrow = self:GetChecked() and true or false
        GK.Sound(self:GetChecked() and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
        Sync(true)
        Animate()
    end)
    page.grow:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Growing tiles", 1, 1, 1)
        GameTooltip:AddLine("Tiles get taller where you fight more, up to 15 fights. Turn it off to keep every tile "
            .. "the same height.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    page.grow:SetScript("OnLeave", function() GameTooltip:Hide() end)
    page.replay = GK.MakeButton and GK.MakeButton(page, 90, 22) or CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    page.replay:SetSize(90, 22)
    page.replay:SetText("Replay")
    page.replay:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 2)
    page.replay:SetScript("OnClick", function()
        GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
        Replay()
    end)
end

local function Build()
    win = CreateFrame("Frame", "GrudgekeeperWarMap", UIParent, "SettingsFrameTemplate")
    win:SetSize(WIN_W, WIN_H)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:SetPoint("CENTER", 0, 20)
    win:Hide()
    if type(win.Bg) == "table" then win.Bg:Hide() end
    if type(win.NineSlice) == "table" and win.NineSlice.Text then win.NineSlice.Text:SetText("War Map") end
    win.sheet = win:CreateTexture(nil, "BACKGROUND")
    win.sheet:SetPoint("TOPLEFT", 7, -18)
    win.sheet:SetPoint("BOTTOMRIGHT", -3, 3)
    -- the map: its own frame, which clips everything drawn in it to its edges
    view = CreateFrame("Frame", nil, win)
    view:SetPoint("TOPLEFT", win, "TOPLEFT", MAP_X, -MAP_Y)
    view:SetSize(MAP_W, MAP_H)
    view:SetFrameLevel(win:GetFrameLevel() + 3)
    view:SetClipsChildren(true)
    view:EnableMouse(true)
    view:EnableMouseWheel(true)
    view.paper = view:CreateTexture(nil, "BACKGROUND", nil, -8)
    view.paper:SetAllPoints()
    ground = CreateFrame("Frame", nil, view)
    ground:SetAllPoints()
    ground:SetFrameLevel(view:GetFrameLevel() + 1)
    over = CreateFrame("Frame", nil, view)
    over:SetAllPoints()
    over:SetFrameLevel(view:GetFrameLevel() + 2 + MAX_TILES + 2)
    over.shade = over:CreateTexture(nil, "BACKGROUND")
    over.shade:SetTexture(WHITE)
    over.shade:SetPoint("TOPLEFT")
    over.shade:SetPoint("TOPRIGHT")
    over.shade:SetHeight(MAP_H * 0.4)
    -- the frame round the map: the bronze tooltip border, as the house's insets are drawn
    local rim = CreateFrame("Frame", nil, win, "BackdropTemplate")
    rim:SetPoint("TOPLEFT", view, "TOPLEFT", -5, 5)
    rim:SetPoint("BOTTOMRIGHT", view, "BOTTOMRIGHT", 5, -5)
    rim:SetFrameLevel(over:GetFrameLevel() + 1)
    if rim.SetBackdrop then
        rim:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14 })
    end
    -- what is said on an empty map
    over.empty = Label(over, { 1, 0.9, 0.7 }, TITLE_FONT, 24)
    over.empty:SetPoint("CENTER", 0, 12)
    over.empty:SetJustifyH("CENTER")
    over.empty:SetShadowOffset(1, -1)
    over.emptySmall = Label(over, { 1, 0.95, 0.85 }, TEXT_FONT, 12)
    over.emptySmall:SetPoint("TOP", over.empty, "BOTTOM", 0, -6)
    over.emptySmall:SetJustifyH("CENTER")
    over.emptySmall:SetShadowOffset(1, -1)
    -- a toast inside the map, for a new fight while it is open
    over.toastBox = CreateFrame("Frame", nil, over)
    over.toastBox:SetSize(320, 50)
    over.toastBox:SetPoint("TOP", 0, -14)
    over.toastBox:Hide()
    local tb = over.toastBox:CreateTexture(nil, "BACKGROUND")
    tb:SetAllPoints()
    tb:SetColorTexture(0.08, 0.05, 0.02, 0.75)
    over.toast = Label(over.toastBox, { 1, 0.82, 0 }, TITLE_FONT, 18)
    over.toast:SetPoint("TOP", 0, -6)
    over.toast:SetJustifyH("CENTER")
    over.toastLine = Label(over.toastBox, { 1, 1, 1 }, TEXT_FONT, 12)
    over.toastLine:SetPoint("TOP", over.toast, "BOTTOM", 0, -3)
    over.toastLine:SetJustifyH("CENTER")
    -- zoom and turn
    local zin = MapButton(over, "common-icon-zoomin", "Zoom in", function() ZoomAt(W / 2, H / 2, 1.35) end)
    zin:SetPoint("TOPRIGHT", -8, -8)
    local zout = MapButton(over, "common-icon-zoomout", "Zoom out", function() ZoomAt(W / 2, H / 2, 1 / 1.35) end)
    zout:SetPoint("TOP", zin, "BOTTOM", 0, -4)
    local left = MapButton(over, "common-icon-rotateleft", "Turn left", function() Turn(-math.pi / 4) end)
    left:SetPoint("TOP", zout, "BOTTOM", 0, -10)
    local right = MapButton(over, "common-icon-rotateright", "Turn right", function() Turn(math.pi / 4) end)
    right:SetPoint("TOP", left, "BOTTOM", 0, -4)
    -- the mouse: drag to move, the wheel to zoom where it points, a click to choose
    view:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        local x, y = GetCursorPosition()
        local s = self:GetEffectiveScale()
        anim.drag = { x = x / s, y = y / s, cx = S.cx, cy = S.cy, moved = false }
        Animate()
    end)
    view:SetScript("OnMouseUp", function(self, button)
        local d = anim.drag
        anim.drag = nil
        if button == "LeftButton" and d and not d.moved then
            local sx, sy = Cursor()
            Click(sx, sy)
        end
        Hover()
    end)
    view:SetScript("OnMouseWheel", function(_, delta)
        local sx, sy = Cursor()
        ZoomAt(sx, sy, delta > 0 and 1.2 or 1 / 1.2)
    end)
    -- the hover follows the mouse while it is over the map: a timer, not an OnUpdate left running
    local ticker
    view:SetScript("OnEnter", function()
        if ticker then ticker:Cancel() end
        ticker = C_Timer.NewTicker(0.05, function()
            if not (win:IsShown() and view:IsMouseOver()) then
                if ticker then ticker:Cancel() end
                ticker = nil
                if S.hov then
                    S.hov = nil
                    Draw()
                end
                if tipFor then GameTooltip:Hide() end
                tipFor = nil
                return
            end
            Hover()
        end)
    end)
    BuildPage()
    Look()
    win.view, win.over, win.page, win.tiles = view, over, page, TS     -- what tools/smoke_grudgekeeper.py reads
    if LIB.RegisterWindow then LIB.RegisterWindow(win, GK.db, "warMapWindow") end
    win:HookScript("OnShow", function()
        orderYaw = nil
        Sync(false)
        Draw()
        RenderPage()
    end)
    win:HookScript("OnHide", function()
        anim.drag = nil
        view:SetScript("OnUpdate", nil)
    end)
end

GK.OnLook(function()
    if not win then return end
    Look()
    if win:IsShown() then
        Draw()
        RenderPage()
    end
end)

--- The continent to open on: where you stand, else where most of your fights were, else Eastern Kingdoms.
local function StartContinent()
    local m = LIB.MapId and LIB.MapId()
    local here = m and ContinentOf(m)
    if here and Art(here) then return here end
    local count = {}
    for _, f in ipairs(Fights()) do
        local c = f.m and ContinentOf(f.m)
        if c then count[c] = (count[c] or 0) + 1 end
    end
    local best, most = CONTINENTS[1], -1
    for c, n in pairs(count) do if n > most and Art(c) then best, most = c, n end end
    return best
end

--- Open the War Map. The first time in a session, and when replay is asked for, every placed fight lands again in
--- the order they came.
function GK.OpenWarMap(replay)
    if not win then Build() end
    if not S.cont or replay then
        S.cont, S.sel, S.zone = StartContinent(), nil, nil
        ClearTiles()
    end
    local a = Art(S.cont)
    win:Show()
    if win.Raise then win:Raise() end
    if not a then
        over.empty:SetText("The map can't be drawn")
        over.emptySmall:SetText("The game gave no art for this continent.")
        over.empty:Show()
        over.emptySmall:Show()
        return
    end
    if replay or not S.replayed then
        S.replayed = true
        FitBox(a, 0, 0, a.mw, a.mh)
        Replay()
        if not anim.replay then
            Sync(false)
            Draw()
            RenderPage()
        end
    end
end

function GK.ToggleWarMap()
    if win and win:IsShown() then win:Hide() else GK.OpenWarMap() end
end

--- Draw the map again after its fights changed under it (the made-up fights of Debug.lua switched on or off).
function GK.WarMapChanged()
    if not win then return end
    StopReplay()                      -- a replay's moment belongs to the fights it was playing
    ClearTiles()
    S.sel, S.zone = nil, nil
    if win:IsShown() then
        Sync(false)
        Draw()
        RenderPage()
    end
end
