-- Grudgekeeper - the War Map: a tab of the ledger, beside News. Kalimdor and the Eastern Kingdoms are the game's own map
-- laid on small hexagons, and every zone is the cells it covers there, one painted piece (Core/WarHexData.lua and the
-- warmap_* atlases, made from the mockup's layout I, the owner's pick of 2026-12-17). A zone is won, even or lost by
-- your own kills and assists against your deaths there (Core/WarRecord.lua). The log fills it from day one: a fight
-- from before the War Map kept its zone, and a whole zone needs nothing more.
-- On the left the honeycomb: the wheel zooms, a drag moves it, a click opens a zone, a right-click goes back. On the
-- right the page: what you did on the map, or in the zone you opened.
-- Designed in the mockup (art/lab/pvpmap, round 10, 2026-12-16 and -17). Not in this build yet: the Guild tab with
-- its banners, a zone's own map with a mark per fight, and the honeycomb's entry.
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")

local MEDIA = "Interface\\AddOns\\Grudgekeeper\\Media\\"
local TITLE_FONT, TEXT_FONT = GK.TITLE_FONT or "Fonts\\MORPHEUS.ttf", GK.TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local S3 = math.sqrt(3)
local WEEK = 7 * 86400

-- The body is Window.lua's GK.LedgerBodySize (968 x 496): the map, a gap, the page
local MAP_W, GAP = 700, 18
local ZOOM_MAX = 3                               -- the closest zoom, against the whole honeycomb
local FILL = { 0.42, 0.56, 0.7, 0.85, 1 }        -- how much of a won zone's painting shows in colour, by GK.WarLevel
local ROW_H = 26

-- The skins' colours (the mockup's): the outcomes, Won gold and Lost red on the map and the page alike (the owner,
-- 2026-12-17: "lost soner kan være rød tint"), the kill and death views, a zone's bare ground, the edge of a zone
-- nobody fought in, the coast and its shallows, a name on bare ground, the veil over a lost zone
local SKIN = {
    parchment = { rim = { mine = { 186, 136, 44 }, theirs = { 168, 32, 20 }, even = { 128, 88, 36 } },
        kill = { 168, 28, 16 }, death = { 36, 70, 120 }, ground = { 239, 225, 189 }, edge = { 64, 38, 14, 0.5 },
        coast = { 64, 38, 14, 0.85 }, shallows = { 60, 96, 118, 0.16 }, name = { 92, 60, 28, 0.72 }, veil = { 40, 24, 8 },
        bg = "warmap_bg_chart" },
    classic = { rim = { mine = { 255, 196, 70 }, theirs = { 232, 86, 62 }, even = { 200, 160, 100 } },
        kill = { 255, 96, 64 }, death = { 143, 192, 236 }, ground = { 58, 44, 31 }, edge = { 214, 180, 120, 0.5 },
        coast = { 214, 170, 96, 0.75 }, shallows = { 90, 120, 140, 0.12 }, name = { 232, 210, 160, 0.55 },
        veil = { 0, 0, 0 }, bg = "warmap_bg_table" },
}
local GOLD = { 214, 160, 64 }                    -- the rim of a zone you won, on both skins
local function Skin() return GK.Classic() and SKIN.classic or SKIN.parchment end
local function RGB(c) return c[1] / 255, c[2] / 255, c[3] / 255 end
local function Clamp(v, a, b) return v < a and a or (v > b and b or v) end
--- A rim's tint: its colour a little lighter, as the band's top is in the mockup (the atlas darkens it to the foot).
local function Light(c) return (c[1] + (255 - c[1]) * 0.3) / 255, (c[2] + (250 - c[2]) * 0.3) / 255, (c[3] + (236 - c[3]) * 0.3) / 255 end

local S = { mode = "all", range = "all", zone = nil, hov = nil }
local body, map, page
local W, H, PAGE_W = MAP_W, 0, 0
local cam = { x = 0, y = 0, k = 1, k0 = 1 }
local HEX, COAST = {}, {}                        -- the zones as drawn, and the coast's lines
local byId = {}                                  -- [map id] = its cell
local HOLD = {}                                  -- GK.WarZones under the page's filters

-- ---------------------------------------------------------------------------
-- The zone a fight counts for
-- ---------------------------------------------------------------------------
local zoneOfMap = {}                             -- [map id] = its honeycomb zone, or false off the honeycomb
local byName                                     -- [zone name] = its honeycomb zone

local function MapInfo(id)
    local ok, info = pcall(C_Map.GetMapInfo, id)
    return ok and info or nil
end

--- The honeycomb's zone a map lies in: itself, or the zone above it (a city, a cave, a part of a zone).
local function ZoneOfMap(m)
    if type(m) ~= "number" then return nil end
    if zoneOfMap[m] ~= nil then return zoneOfMap[m] or nil end
    local id = m
    for _ = 1, 10 do
        if not id or id <= 0 then break end
        if byId[id] then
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
    for _, c in ipairs(HEX) do byName[c.shown] = c.id end
    for _, C in ipairs({ 1414, 1415 }) do
        local ok, list = pcall(C_Map.GetMapChildrenInfo, C, nil, true)
        if ok and type(list) == "table" then
            for _, info in ipairs(list) do
                local z = info.name and byName[info.name] == nil and ZoneOfMap(info.mapID)
                if z then byName[info.name] = z end
            end
        end
    end
    for _, c in ipairs(HEX) do
        if byName[c.name] == nil then byName[c.name] = c.id end
    end
end

--- The zone a fight counts for: by where it was, else by its zone's name.
local function ZoneOf(f)
    local z = ZoneOfMap(f.m)
    if z then return z end
    if not byName then BuildNames() end
    return f.z and byName[f.z] or nil
end

local function Keep(f)
    if S.mode == "kills" and f.k == "D" then return false end
    if S.mode == "deaths" and f.k ~= "D" then return false end
    if S.range == "week" and (f.t or 0) < time() - WEEK then return false end
    return true
end

local function Bake() HOLD = GK.WarZones(GK.WarFights(), ZoneOf, Keep) end

-- ---------------------------------------------------------------------------
-- The words
-- ---------------------------------------------------------------------------
local OUTCOME = { mine = "Won", even = "Even", theirs = "Lost" }

local function KillsAssists(n) return n == 1 and "1 kill or assist" or n .. " kills and assists" end
local function Deaths(n) return n == 1 and "1 death" or n .. " deaths" end

--- A zone's outcome, and why: "Won: 10 kills and assists, 8 deaths".
local function Holder(t)
    if not t then return "Not won yet" end
    return OUTCOME[t.own] .. ": " .. KillsAssists(t.k + t.a) .. ", " .. Deaths(t.d)
end

--- What it takes to win a zone, or nil when it is won.
local function NeedLine(t)
    local need = GK.WarNeed(t)
    if need == 0 then return nil end
    if not t or t.n == 0 then return "Your first kill or assist here wins it." end
    return "You need " .. need .. " more " .. (need == 1 and "kill or assist" or "kills or assists") .. " here to win it."
end

local function Heat() return S.mode ~= "all" end
local function HeatOf(t) return not t and 0 or (S.mode == "kills" and t.k + t.a or t.d) end

-- ---------------------------------------------------------------------------
-- The honeycomb
-- ---------------------------------------------------------------------------
local function ToScreen(x, y) return (x - cam.x) * cam.k + W / 2, (y - cam.y) * cam.k + H / 2 end

local function Fit()
    local r = GK.WarHex.r
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, c in ipairs(HEX) do
        for i = 1, #c.cells, 2 do
            local x, y = c.cells[i], c.cells[i + 1]
            x0, y0 = math.min(x0, x - r), math.min(y0, y - r * S3 / 2)
            x1, y1 = math.max(x1, x + r), math.max(y1, y + r * S3 / 2)
        end
    end
    cam.b = { x0, y0, x1, y1 }
    cam.k0 = math.min(W / (x1 - x0), H / (y1 - y0)) * 0.96
    cam.k, cam.x, cam.y = cam.k0, (x0 + x1) / 2, (y0 + y1) / 2
end

--- The view never leaves the honeycomb; a side narrower than the view stays in the middle.
local function KeepIn()
    local b, hw, hh = cam.b, W / 2 / cam.k, H / 2 / cam.k
    cam.x = (b[3] - b[1] <= 2 * hw) and (b[1] + b[3]) / 2 or Clamp(cam.x, b[1] + hw, b[3] - hw)
    cam.y = (b[4] - b[2] <= 2 * hh) and (b[2] + b[4]) / 2 or Clamp(cam.y, b[2] + hh, b[4] - hh)
end

--- A zone's box of an atlas: every warmap_* atlas has its zones in the same places (the shadow's at half the size).
local function Coords(t, c)
    local d, a = GK.WarHex, c.atlas
    t:SetTexCoord(a[1] / d.w, (a[1] + a[3]) / d.w, a[2] / d.h, (a[2] + a[4]) / d.h)
end

local function Tex(c, file, layer, sub)
    local t = map:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(MEDIA .. file)
    Coords(t, c)
    return t
end

--- A zone's pieces, each one box over all its cells: shadow, ground, painting in grey and in colour, veil, wash, the
--- rim of who holds it or the edge of a zone nobody fought in, the gold edge under the mouse, its name and its number.
local function NewCell(c)
    c.shadow = Tex(c, "warmap_shadow", "BORDER", 0)
    c.ground = Tex(c, "warmap_fill", "ARTWORK", -2)
    c.grey = Tex(c, "warmap_art", "ARTWORK", 1)
    c.grey:SetDesaturated(true)
    c.col = Tex(c, "warmap_art", "ARTWORK", 2)
    c.veil = Tex(c, "warmap_fill", "ARTWORK", 3)
    c.wash = Tex(c, "warmap_fill", "ARTWORK", 4)
    c.edge = Tex(c, "warmap_rim", "OVERLAY", 0)
    c.rim = Tex(c, "warmap_rim", "OVERLAY", 1)
    c.glow = Tex(c, "warmap_rim", "OVERLAY", 2)
    c.label = map:CreateFontString(nil, "OVERLAY")
    c.label:SetDrawLayer("OVERLAY", 7)               -- over every rim, so a neighbour never cuts a name
    c.label:SetJustifyH("CENTER")
    c.label:SetJustifyV("MIDDLE")
    c.label:SetWordWrap(true)
    c.num = map:CreateFontString(nil, "OVERLAY")
    c.num:SetDrawLayer("OVERLAY", 7)
end

--- What a zone shows: its painting in colour and in grey, a veil, a wash, the rim's colour, a number.
local function Look(t, maxV)
    local P, L = Skin(), { col = 0, grey = 0, veil = 0 }
    if Heat() then
        local v = HeatOf(t)
        if v <= 0 then return L end
        local q, c = math.sqrt(v / maxV), S.mode == "kills" and P.kill or P.death
        L.col, L.grey, L.wash, L.washA, L.rim, L.num = 0.35 + 0.65 * q, 1, c, 0.08 + 0.3 * q, c, v
        return L
    end
    if not t then return L end
    if t.own == "mine" then
        L.grey, L.col, L.rim = 1, GK.db.warGrow == false and 1 or FILL[t.lvl], GOLD
    elseif t.own == "even" then
        L.grey, L.rim, L.even = 0.75, P.rim.even, true
    else                                         -- lost: the painting in red
        L.grey, L.veil, L.rim, L.red = 0.9, 0.12, P.rim.theirs, true
    end
    return L
end

local function Place(tex, x, y, w, h)
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", map, "TOPLEFT", x, -y)
    tex:SetSize(w, h)
end

--- Lay every cell, the coast and the background where the camera has them, in the look they have now.
local function Draw()
    if not map then return end
    local P, r = Skin(), GK.WarHex.r * cam.k
    -- the background, under the whole honeycomb at the fit and zoomed with it (its art is 3:2, kept in a 2:1 file)
    local b = cam.b
    local f = math.max(W / cam.k0 / 3, H / cam.k0 / 2)
    local bx, by = ToScreen((b[1] + b[3]) / 2 - 1.5 * f, (b[2] + b[4]) / 2 - f)
    map.bg:SetTexture(MEDIA .. P.bg)
    map.bg:ClearAllPoints()
    map.bg:SetPoint("TOPLEFT", map, "TOPLEFT", bx, -by)
    map.bg:SetSize(3 * f * cam.k, 2 * f * cam.k)
    -- the coast: a broad faint line for the shallows, a fine one for the shore
    local w = math.max(1.6, r * 0.07)
    for _, c in ipairs(COAST) do
        local x1, y1 = ToScreen(c.e[1], c.e[2])
        local x2, y2 = ToScreen(c.e[3], c.e[4])
        for _, ln in ipairs({ c.wide, c.ink }) do
            ln:SetStartPoint("TOPLEFT", map, x1, -y1)
            ln:SetEndPoint("TOPLEFT", map, x2, -y2)
        end
        c.wide:SetThickness(w * 4)
        c.wide:SetColorTexture(P.shallows[1] / 255, P.shallows[2] / 255, P.shallows[3] / 255, P.shallows[4])
        c.ink:SetThickness(w)
        c.ink:SetColorTexture(P.coast[1] / 255, P.coast[2] / 255, P.coast[3] / 255, P.coast[4])
    end
    local maxV = 1
    for _, t in pairs(HOLD) do maxV = math.max(maxV, HeatOf(t)) end
    local gr, gg, gb = RGB(P.ground)
    local er, eg, eb = RGB(P.edge)
    local font = GK.LOOK and GK.LOOK.title or TITLE_FONT
    local vr, vg, vb = RGB(P.veil)
    for _, c in ipairs(HEX) do
        local x, y = ToScreen(c.x, c.y)
        local bx, by = ToScreen(c.box[1], c.box[2])
        local bw, bh = c.box[3] * cam.k, c.box[4] * cam.k
        local t = HOLD[c.id]
        local L = Look(t, maxV)
        local onArt = L.col > 0 or L.grey > 0
        local here = c.id == S.hov or c.id == S.zone
        Place(c.shadow, bx, by + (here and 4 or 1.5), bw, bh)
        c.shadow:SetAlpha(here and 0.6 or 0.42)
        Place(c.ground, bx, by, bw, bh)
        c.ground:SetVertexColor(gr, gg, gb, 1)
        Place(c.grey, bx, by, bw, bh)
        if L.red then c.grey:SetVertexColor(1, 0.6, 0.55) else c.grey:SetVertexColor(1, 0.93, 0.8) end
        c.grey:SetAlpha(L.grey)
        c.grey:SetShown(L.grey > 0)
        Place(c.col, bx, by, bw, bh)
        c.col:SetAlpha(L.col)
        c.col:SetShown(L.col > 0)
        Place(c.veil, bx, by, bw, bh)
        c.veil:SetVertexColor(vr, vg, vb, L.veil)
        c.veil:SetShown(L.veil > 0)
        -- the wash: the heat views' colour over the painting, or a lost zone's red, added to its grey
        Place(c.wash, bx, by, bw, bh)
        c.wash:SetBlendMode(L.red and "ADD" or "BLEND")
        if L.red then
            c.wash:SetVertexColor(0.3, 0.05, 0.04, 1)
        elseif L.wash then
            c.wash:SetVertexColor(L.wash[1] / 255, L.wash[2] / 255, L.wash[3] / 255, L.washA)
        end
        c.wash:SetShown(L.red or L.wash ~= nil)
        -- the rim of who holds it, dashed when even; a zone nobody fought in keeps a fine edge, so every zone stays a zone
        Place(c.rim, bx, by, bw, bh)
        c.rim:SetTexture(MEDIA .. (L.even and "warmap_rimdash" or "warmap_rim"))
        Coords(c.rim, c)
        if L.rim then c.rim:SetVertexColor(Light(L.rim)) end
        c.rim:SetShown(L.rim ~= nil)
        Place(c.edge, bx, by, bw, bh)
        c.edge:SetVertexColor(er, eg, eb, P.edge[4])
        c.edge:SetShown(L.rim == nil)
        Place(c.glow, bx, by, bw, bh)
        c.glow:SetVertexColor(1, 0.88, 0.55, 0.95)
        c.glow:SetShown(here)
        -- the name under the middle of the zone: light on a painting, the page's ink on bare ground, and only where it
        -- fits in two lines (the mockup's hexName)
        local nr, rc = c.nr * cam.k, GK.WarHex.r * cam.k
        c.label:SetFont(font, Clamp(nr * 0.24, 8, 11.5), onArt and "OUTLINE" or "")
        if onArt then
            c.label:SetTextColor(1, 0.96, 0.84)
        else
            c.label:SetTextColor(P.name[1] / 255, P.name[2] / 255, P.name[3] / 255, P.name[4])
        end
        c.label:SetWidth(nr * 1.7)
        c.label:SetText(c.shown)
        c.label:ClearAllPoints()
        c.label:SetPoint("CENTER", map, "TOPLEFT", x, -(y + rc * 0.5))
        c.label:SetShown((c.label:GetNumLines() or 1) <= 2 and not c.label:IsTruncated())
        c.num:SetShown(L.num ~= nil)
        if L.num then
            c.num:SetFont(font, Clamp(nr * 0.5, 11, 24), "THICKOUTLINE")
            c.num:SetTextColor(1, 0.96, 0.84)
            c.num:SetText(L.num)
            c.num:ClearAllPoints()
            c.num:SetPoint("CENTER", map, "TOPLEFT", x, -(y - nr * 0.08))
        end
    end
    local none = next(HOLD) == nil
    map.empty:SetShown(none)
    map.emptySmall:SetShown(none)
end

--- The zone under a point of the map, or nil.
local function ZoneAt(sx, sy)
    local r = GK.WarHex.r * cam.k
    for _, c in ipairs(HEX) do
        for i = 1, #c.cells, 2 do
            local x, y = ToScreen(c.cells[i], c.cells[i + 1])
            local qx, qy = math.abs(sx - x), math.abs(sy - y)
            if qy <= r * S3 / 2 and qx + qy / S3 <= r then return c end
        end
    end
    return nil
end

local function Cursor()
    local x, y = GetCursorPosition()
    local s = map:GetEffectiveScale()
    return x / s - map:GetLeft(), map:GetTop() - y / s
end

local function ZoomAt(sx, sy, f)
    local wx, wy = cam.x + (sx - W / 2) / cam.k, cam.y + (sy - H / 2) / cam.k
    cam.k = Clamp(cam.k * f, cam.k0, cam.k0 * ZOOM_MAX)
    cam.x, cam.y = wx - (sx - W / 2) / cam.k, wy - (sy - H / 2) / cam.k
    KeepIn()
    Draw()
end

local RenderPage

local function Tip(c)
    if not c then
        GameTooltip:Hide()
        return
    end
    local t = HOLD[c.id]
    GameTooltip:SetOwner(map, "ANCHOR_CURSOR")
    GameTooltip:SetText(c.shown, 1, 1, 1)
    if Heat() then
        local v = HeatOf(t)
        GameTooltip:AddLine(S.mode == "kills" and KillsAssists(v) or Deaths(v), 1, 0.82, 0, true)
    else
        GameTooltip:AddLine(Holder(t), 1, 0.82, 0, true)
        local need = NeedLine(t)
        if need then GameTooltip:AddLine(need, 0.8, 0.8, 0.8, true) end
    end
    GameTooltip:Show()
end

local function Open(id)
    S.zone = id
    if page then page.offset = 0 end
    Draw()
    RenderPage()
end

local function Again()
    Bake()
    Draw()
    RenderPage()
end

-- ---------------------------------------------------------------------------
-- The page beside the map
-- ---------------------------------------------------------------------------
local function Label(parent, colour, font, size, width)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    GK.Ink(fs, colour, font, size)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    if width then fs:SetWidth(width) end
    fs:SetWordWrap(width ~= nil)
    return fs
end

--- A word to click, in the page's faded ink, and in blood while it is the one chosen.
local function Link(parent, onClick)
    local b = CreateFrame("Button", nil, parent)
    b.fs = Label(b, GK.FADED, TEXT_FONT, 12)
    b.fs:SetPoint("LEFT")
    b:SetScript("OnClick", function(self)
        GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
        onClick(self)
    end)
    function b.Set(self, label, on)
        self.fs:SetText(label)
        GK.Ink(self.fs, on and GK.BLOOD or GK.FADED, TEXT_FONT, 12)
        self:SetSize(self.fs:GetStringWidth() + 2, 16)
    end
    b:SetScript("OnEnter", function(self) self.fs:SetAlpha(0.7) end)
    b:SetScript("OnLeave", function(self) self.fs:SetAlpha(1) end)
    return b
end

local function Rule(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetHeight(1)
    t:SetWidth(PAGE_W)
    GK.Paint(t, "rule")
    return t
end

local function Swatch(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetSize(9, 9)
    return t
end

local function Colour(tex, own)
    local c = Skin().rim[own]
    tex:SetColorTexture(c[1] / 255, c[2] / 255, c[3] / 255, 1)
end

local function Filters(list, key, y, field)
    local links = {}
    for i, m in ipairs(list) do
        local l = Link(page, function()
            S[field] = m[1]
            Again()
        end)
        l.key, l.text = m[1], m[2]
        if i == 1 then l:SetPoint("TOPLEFT", page, "TOPLEFT", 0, y) else l:SetPoint("LEFT", links[i - 1], "RIGHT", 12, 0) end
        links[i] = l
    end
    page[key] = links
end

local function BuildPage()
    page = CreateFrame("Frame", nil, body)
    page:SetPoint("TOPLEFT", body, "TOPLEFT", MAP_W + GAP, 0)
    page:SetSize(PAGE_W, H)
    page.title = Label(page, GK.INK, TITLE_FONT, 20)
    page.title:SetPoint("TOPLEFT", 0, -2)
    page.title:SetWidth(PAGE_W)
    page.title:SetWordWrap(false)
    page.back = Link(page, function() Open(nil) end)
    page.back:SetPoint("TOPLEFT", 0, -28)
    -- what counts, and since when
    Filters({ { "all", "All fights" }, { "kills", "Kills" }, { "deaths", "Deaths" } }, "modes", -48, "mode")
    Filters({ { "all", "All time" }, { "week", "This week" } }, "ranges", -66, "range")
    page.rule1 = Rule(page)
    page.rule1:SetPoint("TOPLEFT", 0, -88)
    -- the map: zones won, a bar of won, even and lost, and the counts under it
    page.big = Label(page, GK.INK, TITLE_FONT, 30)
    page.big:SetPoint("TOPLEFT", 0, -96)
    page.bigSub = Label(page, GK.FADED, TEXT_FONT, 12)
    page.bigSub:SetPoint("BOTTOMLEFT", page.big, "BOTTOMRIGHT", 6, 5)
    page.meterBack = page:CreateTexture(nil, "BORDER")
    page.meterBack:SetSize(PAGE_W, 6)
    page.meterBack:SetPoint("TOPLEFT", 0, -136)
    page.meterBack:SetColorTexture(0, 0, 0, 0.12)
    page.meter = {}
    for i, own in ipairs({ "mine", "even", "theirs" }) do
        local t = page:CreateTexture(nil, "ARTWORK")
        t:SetHeight(6)
        t.own = own
        page.meter[i] = t
    end
    page.legend = Label(page, GK.FADED, TEXT_FONT, 11, PAGE_W)
    page.legend:SetPoint("TOPLEFT", 0, -148)
    -- a zone: who won it, and what it takes
    page.heldSwatch = Swatch(page)
    page.heldSwatch:SetPoint("TOPLEFT", 0, -102)
    page.held = Label(page, GK.INK, TEXT_FONT, 13, PAGE_W - 14)
    page.held:SetPoint("TOPLEFT", 14, -98)
    page.need = Label(page, GK.FADED, TEXT_FONT, 11, PAGE_W)
    page.need:SetPoint("TOPLEFT", page.held, "BOTTOMLEFT", -14, -4)
    -- kills, deaths and assists, big
    page.kda = CreateFrame("Frame", nil, page)
    page.kda:SetSize(PAGE_W, 40)
    page.kda.cols = {}
    for i, word in ipairs({ "kills", "deaths", "assists" }) do
        local col = {}
        col.n = Label(page.kda, i == 2 and GK.BLOOD or GK.INK, TITLE_FONT, 22)
        col.n:SetPoint("TOP", page.kda, "TOPLEFT", PAGE_W * (2 * i - 1) / 6, 0)
        col.n:SetJustifyH("CENTER")
        col.w = Label(page.kda, GK.FADED, TEXT_FONT, 10)
        col.w:SetPoint("TOP", col.n, "BOTTOM", 0, -1)
        col.w:SetText(word)
        page.kda.cols[i] = col
    end
    page.rule2 = Rule(page)
    page.listHead = Label(page, GK.FADED, TEXT_FONT, 11)
    -- the list: where you fight, or a zone's fights; the wheel moves it
    page.rows = {}
    for i = 1, 10 do
        local row = CreateFrame("Button", nil, page)
        row:SetSize(PAGE_W, ROW_H)
        row.name = Label(row, GK.INK, TEXT_FONT, 12)
        row.name:SetPoint("TOPLEFT", 0, -1)
        row.name:SetWidth(PAGE_W - 96)
        row.name:SetWordWrap(false)
        row.sub = Label(row, GK.FADED, TEXT_FONT, 10)
        row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -1)
        row.sub:SetWidth(PAGE_W - 96)
        row.sub:SetWordWrap(false)
        row.right = Label(row, GK.FADED, TEXT_FONT, 11)
        row.right:SetPoint("TOPRIGHT", 0, -1)
        row.right:SetJustifyH("RIGHT")
        row.right2 = Label(row, GK.FADED, TEXT_FONT, 10)
        row.right2:SetPoint("TOPRIGHT", row.right, "BOTTOMRIGHT", 0, -1)
        row.right2:SetJustifyH("RIGHT")
        row.swatch = Swatch(row)
        row.swatch:SetPoint("RIGHT", row.right, "LEFT", -4, 0)
        row:SetScript("OnClick", function(self)
            if not self.zone then return end
            GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            Open(self.zone)
        end)
        page.rows[i] = row
    end
    page.offset = 0
    page:EnableMouseWheel(true)
    page:SetScript("OnMouseWheel", function(_, delta)
        page.offset = math.max(0, page.offset - delta)
        RenderPage()
    end)
    page.note = Label(page, GK.FADED, TEXT_FONT, 11, PAGE_W)
    -- the foot: Fill by fights
    page.grow = CreateFrame("CheckButton", nil, page, "MinimalCheckboxTemplate")
    page.grow:SetSize(22, 22)
    page.grow:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", -4, 0)
    page.grow.label = Label(page, GK.INK, TEXT_FONT, 12)
    page.grow.label:SetPoint("LEFT", page.grow, "RIGHT", 2, 0)
    page.grow.label:SetText("Fill by fights")
    page.grow:SetScript("OnClick", function(self)
        GK.db.warGrow = self:GetChecked() and true or false
        GK.Sound(self:GetChecked() and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
        Draw()
    end)
    page.grow:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Fill by fights", 1, 1, 1)
        GameTooltip:AddLine("A zone you won fills with colour the more you fight there. Turn it off to show every zone "
            .. "you won in full colour.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    page.grow:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local WHAT = { K = "You killed them", A = "Assist", D = "Killed you" }

--- A row of the list: a zone with its count and outcome, or one fight.
local function FillRow(row, item, zones)
    row:Show()
    row.zone = nil
    row.swatch:Hide()
    if zones then
        local c, t = item[1], item[2]
        row.zone = c.id
        row.name:SetText(c.shown)
        row.sub:SetText("")
        row.right:SetText(Heat() and HeatOf(t) or t.n)
        row.right2:SetText(OUTCOME[t.own])
        row.swatch:Show()
        Colour(row.swatch, t.own)
        return
    end
    local f = item
    row.name:SetText(GK.Show(f.n))
    row.sub:SetText((f.l and ("Level " .. f.l .. ", ") or "") .. WHAT[f.k])
    row.right:SetText(f.t and date("%d %b, %H:%M", f.t) or "")
    row.right2:SetText(GK.WarOld(f) and "Before the War Map" or "")
end

RenderPage = function()
    if not page then return end
    local zone = S.zone and byId[S.zone]
    page.title:SetText(zone and zone.shown or "Azeroth")
    page.back:SetShown(zone ~= nil)
    page.back:Set("Back to Azeroth", false)
    for _, l in ipairs(page.modes) do l:Set(l.text, S.mode == l.key) end
    for _, l in ipairs(page.ranges) do l:Set(l.text, S.range == l.key) end
    -- the counts, on the whole map or in the zone
    local k, d, a = 0, 0, 0
    for id, t in pairs(HOLD) do
        if not zone or id == zone.id then k, d, a = k + t.k, d + t.d, a + t.a end
    end
    local overview = zone == nil
    for _, m in ipairs(page.meter) do m:SetShown(false) end
    page.meterBack:SetShown(overview)
    page.big:SetShown(overview)
    page.bigSub:SetShown(overview)
    page.legend:SetShown(overview)
    page.held:SetShown(not overview)
    page.heldSwatch:SetShown(false)
    page.need:SetShown(false)
    local y, list, older = nil, {}, 0
    if overview then
        local by = { mine = 0, even = 0, theirs = 0 }
        for _, t in pairs(HOLD) do by[t.own] = by[t.own] + 1 end
        page.big:SetText(by.mine)
        page.bigSub:SetText("of " .. #HEX .. " zones won")
        local x = 0
        for _, m in ipairs(page.meter) do
            local w = PAGE_W * by[m.own] / #HEX
            if w >= 1 then
                m:ClearAllPoints()
                m:SetPoint("TOPLEFT", page.meterBack, "TOPLEFT", x, 0)
                m:SetWidth(w)
                Colour(m, m.own)
                m:Show()
            end
            x = x + w
        end
        page.legend:SetText("Won " .. by.mine .. "     Even " .. by.even .. "     Lost " .. by.theirs)
        y = -168
        for id, t in pairs(HOLD) do list[#list + 1] = { byId[id], t } end
        table.sort(list, function(p, q)
            local np, nq = Heat() and HeatOf(p[2]) or p[2].n, Heat() and HeatOf(q[2]) or q[2].n
            return np > nq or (np == nq and p[1].shown < q[1].shown)
        end)
        page.listHead:SetText(#list > 0 and "Where you fight" or "")
    else
        local t = HOLD[zone.id]
        page.held:SetText(Holder(t))
        page.heldSwatch:SetShown(t ~= nil)
        if t then Colour(page.heldSwatch, t.own) end
        local need = NeedLine(t)
        page.need:SetText(need or "")
        page.need:SetShown(need ~= nil)
        y = need and -146 or -128
        list = t and t.list or {}
        for _, f in ipairs(list) do if GK.WarOld(f) then older = older + 1 end end
        page.listHead:SetText(#list > 0 and "Fights here" or "No fights here yet.")
    end
    page.kda:ClearAllPoints()
    page.kda:SetPoint("TOPLEFT", 0, y)
    page.kda.cols[1].n:SetText(k)
    page.kda.cols[2].n:SetText(d)
    page.kda.cols[3].n:SetText(a)
    page.rule2:ClearAllPoints()
    page.rule2:SetPoint("TOPLEFT", 0, y - 46)
    page.listHead:ClearAllPoints()
    page.listHead:SetPoint("TOPLEFT", 0, y - 54)
    -- the list from the wheel's offset, above the note and the foot
    local top = y - 72
    local rows = Clamp(math.floor((H + top - 30 - (older > 0 and 30 or 0)) / ROW_H), 0, #page.rows)
    page.offset = Clamp(page.offset, 0, math.max(0, #list - rows))
    local shown = 0
    for i, row in ipairs(page.rows) do
        local item = i <= rows and list[page.offset + i]
        if item then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, top - (i - 1) * ROW_H)
            FillRow(row, item, overview)
            shown = i
        else
            row:Hide()
        end
    end
    page.note:ClearAllPoints()
    page.note:SetPoint("TOPLEFT", 0, top - shown * ROW_H - 4)
    if GK.warFake then
        page.note:SetText("Made-up fights, to show the map. Type /grudge debug warmap off to see your own.")
    elseif older > 0 then
        page.note:SetText((older == 1 and "1 fight from before the War Map has" or older .. " fights from before the War Map have")
            .. " no mark here. The game only kept the zone.")
    else
        page.note:SetText("")
    end
    page.grow:SetChecked(GK.db.warGrow ~= false)
end

-- ---------------------------------------------------------------------------
-- The body, built the first time the tab is up
-- ---------------------------------------------------------------------------
local function Build(frame)
    body = frame
    local bw, bh = GK.LedgerBodySize()
    W, H, PAGE_W = MAP_W, bh, bw - MAP_W - GAP
    for _, z in ipairs(GK.WarHex.zones) do
        local c = { id = z[1], name = z[2], cont = z[3], x = z[4], y = z[5], nr = z[6], box = { z[7], z[8], z[9], z[10] },
            atlas = { z[11], z[12], z[13], z[14] }, cells = z[15] }
        local info = MapInfo(c.id)
        c.shown = info and info.name or c.name           -- in the game's own language
        HEX[#HEX + 1] = c
        byId[c.id] = c
    end
    -- the map, clipped to its box, in a thin bronze frame
    map = CreateFrame("Frame", nil, body)
    map:SetPoint("TOPLEFT")
    map:SetSize(W, H)
    map:SetClipsChildren(true)
    map.bg = map:CreateTexture(nil, "BACKGROUND", nil, 0)
    for _, e in ipairs(GK.WarHex.coast) do
        COAST[#COAST + 1] = { e = e, wide = map:CreateLine(nil, "BACKGROUND", nil, 2),
            ink = map:CreateLine(nil, "BACKGROUND", nil, 3) }
    end
    for _, c in ipairs(HEX) do NewCell(c) end
    local border = CreateFrame("Frame", nil, body, "BackdropTemplate")
    border:SetPoint("TOPLEFT", map, "TOPLEFT", -4, 4)
    border:SetPoint("BOTTOMRIGHT", map, "BOTTOMRIGHT", 4, -4)
    border:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14 })
    border:SetFrameLevel(map:GetFrameLevel() + 5)
    map.empty = Label(map, GK.INK, TITLE_FONT, 18, W - 120)
    map.empty:SetPoint("TOP", map, "TOP", 0, -22)
    map.empty:SetJustifyH("CENTER")
    map.empty:SetText("Your War Map is empty")
    map.emptySmall = Label(map, GK.FADED, TEXT_FONT, 12, W - 120)
    map.emptySmall:SetPoint("TOP", map.empty, "BOTTOM", 0, -4)
    map.emptySmall:SetJustifyH("CENTER")
    map.emptySmall:SetText("Every kill, assist and death fills in the zone it happened in.")
    Fit()
    -- the mouse: the wheel zooms where it points, a drag moves the map, a click opens a zone, a right-click goes back
    map:EnableMouse(true)
    map:EnableMouseWheel(true)
    map:SetScript("OnMouseWheel", function(_, delta)
        local x, y = Cursor()
        ZoomAt(x, y, delta > 0 and 1.2 or 1 / 1.2)
    end)
    local drag
    local function Drag()
        if not drag then return end
        local x, y = Cursor()
        if not drag.moved and math.abs(x - drag.x) + math.abs(y - drag.y) <= 3 then return end
        drag.moved = true
        cam.x, cam.y = drag.cx - (x - drag.x) / cam.k, drag.cy - (y - drag.y) / cam.k
        KeepIn()
        Draw()
    end
    map:SetScript("OnMouseDown", function(self, button)
        if button ~= "LeftButton" then return end
        local x, y = Cursor()
        drag = { x = x, y = y, cx = cam.x, cy = cam.y }
        self:SetScript("OnUpdate", Drag)                 -- only while the button is held
    end)
    map:SetScript("OnMouseUp", function(self, button)
        self:SetScript("OnUpdate", nil)
        if button == "RightButton" then
            if S.zone then
                GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_OFF")
                Open(nil)
            end
            return
        end
        local was = drag
        drag = nil
        if was and not was.moved then
            local c = ZoneAt(Cursor())
            GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            Open(c and c.id or nil)
        end
    end)
    map:SetScript("OnHide", function(self)
        drag = nil
        self:SetScript("OnUpdate", nil)
    end)
    -- the hover follows the mouse while it is over the map: a timer, not an OnUpdate left running
    local ticker
    local function Hover()
        if not (map:IsVisible() and map:IsMouseOver()) then
            if ticker then ticker:Cancel() end
            ticker = nil
            if S.hov then
                S.hov = nil
                Draw()
            end
            GameTooltip:Hide()
            return
        end
        if drag and drag.moved then return end
        local c = ZoneAt(Cursor())
        local id = c and c.id
        if id ~= S.hov then
            S.hov = id
            Draw()
            Tip(c)
        end
    end
    map:SetScript("OnEnter", function()
        if ticker then ticker:Cancel() end
        ticker = C_Timer.NewTicker(0.05, Hover)
    end)
    BuildPage()
    GK.warMapFrames = { map = map, page = page, cells = HEX }     -- what tools/smoke_grudgekeeper.py reads
end

-- the tab, beside News (before You, which starts the friendly side)
GK.AddLedgerPage({
    name = "War Map",
    before = "You",
    icon = "Interface\\Icons\\INV_Misc_Map_01",
    body = function(frame)
        if not body then Build(frame) end
        Again()
    end,
})

GK.OnLook(function()
    if body and body:IsShown() then
        Draw()
        RenderPage()
    end
end)

LIB.Listen("GK_WAR_FIGHT", function()
    if body and body:IsShown() then Again() end
end)

--- Open the ledger on the War Map (/grudge map).
function GK.OpenWarMap()
    GK.ShowLedgerPage("War Map")
end

function GK.ToggleWarMap()
    if body and body:IsVisible() then
        GK.LedgerFrames()[1]:Hide()
    else
        GK.OpenWarMap()
    end
end

--- Draw the map again after its fights changed under it (the made-up fights of Debug.lua switched on or off).
function GK.WarMapChanged()
    if body and body:IsVisible() then
        S.zone = nil
        Again()
    end
end
