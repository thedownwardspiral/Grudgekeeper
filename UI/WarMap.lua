-- Grudgekeeper - the War Map: a tab of the ledger, beside News. Kalimdor and the Eastern Kingdoms are the game's own map
-- laid on small hexagons, and every zone is the cells it covers there, one piece (Core/WarHexData.lua and the warmap_*
-- atlases, made from the mockup's layout I, the owner's pick of 2026-12-17) showing its own map, its picture or our
-- painting of it (Core/WarZonePics.lua, the gear's Zone art). A zone is won, even or lost by
-- your own kills and assists against your deaths there (Core/WarRecord.lua). The log fills it from day one: a fight
-- from before the War Map kept its zone, and a whole zone needs nothing more.
-- On the left the honeycomb: the wheel zooms, a drag moves it, a click opens a zone, a right-click goes back. A zone
-- opens on its own map, the game's, whole and in colour (Core/WarZoneArt.lua), with a mark where each fight was; they
-- land one by one as it opens. On the right the page: what you did on the map, or in the zone you opened.
-- Guild, beside Mine: who in the guild holds each zone, by the most kills and assists there (Core/WarRecord.lua,
-- GK.WarGuild), each guildmate's ground lined and named in their colour. Designed in the mockup (art/lab/pvpmap, round
-- 10, 2026-12-16 and -17). Public, beside them while the public board is on: the same for everyone on your faction,
-- this month (Core/PublicWar.lua, rule 9 of docs/public-board-rules.md). A round is a calendar month from the 1st
-- (GK.RoundId): This month in Mine and Guild, and all of Public. Not in this build yet: the honeycomb's entry.
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")

local MEDIA = "Interface\\AddOns\\Grudgekeeper\\Media\\"
local TITLE_FONT, TEXT_FONT = GK.TITLE_FONT or "Fonts\\MORPHEUS.ttf", GK.TEXT_FONT or "Fonts\\FRIZQT__.TTF"
local S3 = math.sqrt(3)
-- the War Map's BETA under the mouse (the owner's pick A, 2026-12-17)
local BETA_SAYS = "The War Map is new and may still change. Tell us what goes wrong on CurseForge."

-- The body is Window.lua's GK.LedgerBodySize (968 x 496): the map, a gap, the page
local MAP_W, GAP = 700, 18
-- The map fills the window to its frame, with no frame of its own (the owner's pick, 2026-12-17: "fylt med skille"), and
-- on the right to a line between it and the page. It can't run under the frame's art, which lies under anything of ours:
-- Window.lua raises the art over a body, but the template makes it with useParentLevel (Blizzard_SettingsPanelTemplates.xml,
-- branch forever), so it most likely stays at the window's own level (not measured). So the map stops where the art and
-- its shadow end, where the parchment begins on the page beside it. The body sits 20 in, 34 down and 14 over the foot
-- (Window.lua's FX, FY and FB); the art and its shadow end 13 in, 27 down and 7 over the foot. Read off the page side of
-- the owner's second screenshot (2026-12-17, 1.2 px a unit): the top's shadow ends 32 px under the window's top, the
-- foot's 10 px over its bottom, the right's 10 px in, and the left mirrors the right. The first fix stopped 7 in and 24
-- down, and the map still lay over the left edge's inner half and the top's dark line ("kartet ligger jo fortsatt foran
-- alt?"); the foot was right.
local OUT_X, OUT_TOP, OUT_FOOT = 7, 7, 7
-- The line to the page: 12 wide, its middle 10 past MAP_W, the map running under it to there and the page 2 after it.
-- Its ends meet the title bar's foot and the frame's foot, 6 over the body and 8 under it.
local DIV_X, DIV_W, DIV_TOP, DIV_FOOT = MAP_W + 10, 12, 6, 8
local ZOOM_MAX = 3                               -- the closest zoom, against the whole honeycomb
local NAMES_BACK = 2                             -- Guild and Public: from this zoom the held zones' names are back (two clicks on +)
local ROW_H = 26
local ZONE_FIT = 0.97                            -- how much of the box a zone's map fills (the mockup's landInZone)
local SPREAD, LANDED = 1.4, 2.3                  -- a zone's fights land one by one over 1.4 s, the last done by 2.3
local MARK_R, MARK_HOV = 5, 6.2                  -- a mark's radius, and under the mouse (the mockup's dot)

-- The skins' colours (the mockup's): the outcomes, Won gold and Lost red on the map and the page alike (the owner,
-- 2026-12-17: "lost soner kan være rød tint"), the kill and death views, a zone's bare ground, the edge of a zone
-- nobody fought in, the coast and its shallows, a name on bare ground, the veil over a lost zone
local SKIN = {
    parchment = { rim = { mine = { 186, 136, 44 }, theirs = { 168, 32, 20 }, even = { 128, 88, 36 } },
        kill = { 168, 28, 16 }, death = { 36, 70, 120 }, ground = { 239, 225, 189 }, edge = { 64, 38, 14, 0.5 },
        coast = { 64, 38, 14, 0.85 }, shallows = { 60, 96, 118, 0.16 }, name = { 58, 36, 12, 0.92 }, veil = { 40, 24, 8 },
        bg = "warmap_bg_chart", side = { 94, 63, 28 } },
    classic = { rim = { mine = { 255, 196, 70 }, theirs = { 232, 86, 62 }, even = { 200, 160, 100 } },
        kill = { 255, 96, 64 }, death = { 143, 192, 236 }, ground = { 58, 44, 31 }, edge = { 214, 180, 120, 0.5 },
        coast = { 214, 170, 96, 0.75 }, shallows = { 90, 120, 140, 0.12 }, name = { 240, 224, 184, 0.85 },
        veil = { 0, 0, 0 }, bg = "warmap_bg_table", side = { 18, 11, 5 } },
}
local GOLD = { 214, 160, 64 }                    -- the rim of a zone you won, on both skins
local function Skin() return GK.Classic() and SKIN.classic or SKIN.parchment end
--- The background: the skin's own, or the one picked with the map's gear (GK.db.warMapBg, nil to match the skin). The
--- sea chart at night on Classic, as the mockup has it.
local function BgFile()
    local pick = GK.db and GK.db.warMapBg
    if pick == "table" then return "warmap_bg_table" end
    if pick == "chart" then return GK.Classic() and "warmap_bg_chart_dark" or "warmap_bg_chart" end
    return Skin().bg
end
local function RGB(c) return c[1] / 255, c[2] / 255, c[3] / 255 end
local function Clamp(v, a, b) return v < a and a or (v > b and b or v) end
--- A rim's tint: its colour a little lighter, as the band's top is in the mockup (the atlas darkens it to the foot).
local function Light(c) return (c[1] + (255 - c[1]) * 0.3) / 255, (c[2] + (250 - c[2]) * 0.3) / 255, (c[3] + (236 - c[3]) * 0.3) / 255 end

-- war: "me" (Mine), "guild" (Guild, who holds what) or "public" (Public, the same for your faction this month); focus:
-- the player whose ground alone is lit, or nil
local S = { war = "me", mode = "all", range = "all", zone = nil, hov = nil, focus = nil }
local body, map, page
local W, H, PAGE_W = MAP_W, 0, 0
local hcam = { x = 0, y = 0, k = 1, k0 = 1 }     -- the honeycomb's camera
local zcam = { x = 0, y = 0, k = 1, k0 = 1 }     -- the camera on a zone's own map
local cam = hcam                                 -- the one in use (Draw picks it)
local sheet                                      -- the zone's own map last put up: its id, size, squares and marks
local HEX, COAST = {}, {}                        -- the zones as drawn, and the coast's lines
local byId = {}                                  -- [map id] = its cell
local HOLD = {}                                  -- GK.WarZones under the page's filters: yours
local GHOLD = {}                                 -- GK.WarGuild under the range, or GK.WarPublic: who holds what

local function MapInfo(id)
    local ok, info = pcall(C_Map.GetMapInfo, id)
    return ok and info or nil
end

--- Guild or Public: ground held by the most kills and assists, which deaths take none of.
local function Ground() return S.war == "guild" or S.war == "public" end
local function Public() return S.war == "public" end
--- Guild and Public: a zone someone holds shows their banner in place of its name, until you zoom in twice. 30 banners
--- and 40 names on 43 zones was "ekstremt trangt" (the owner, 2026-12-18, on 1.18.0 live; the mockup's A + B, "Bygg
--- A + B"). The tooltip names every zone, and Mine has no banners, so its names stay.
local function BannerOnly(c)
    if not Ground() or hcam.k > hcam.k0 * NAMES_BACK then return false end
    local t = GHOLD[c.id]
    return t ~= nil and t.own ~= nil
end
--- Public is there while the public board is on (rule 7.3), or with the made-up players of /grudge debug warmap.
local function PublicShown() return GK.warFakePublic ~= nil or (GK.PublicActive ~= nil and GK.PublicActive() == true) end

--- What counts: Kills or Deaths, and This month (the round, since the 1st). In Guild and Public, your kills and
--- assists only: deaths take no ground, and a zone's own map shows yours. Public is this month's.
local function Keep(f)
    if (S.mode == "kills" or Ground()) and f.k == "D" then return false end
    if S.mode == "deaths" and not Ground() and f.k ~= "D" then return false end
    if (S.range == "month" or Public()) and (f.t or 0) < GK.RoundStart() then return false end
    return true
end

local bakes = 0                                  -- how many times HOLD was made: a zone's marks follow it

local function Bake()
    if Public() and not PublicShown() then S.war, S.focus = "me", nil end      -- the board went off under it
    HOLD = GK.WarZones(GK.WarFights(), GK.WarZoneOf, Keep)
    GHOLD = Public() and GK.WarPublic() or Ground() and GK.WarGuild(S.range == "month") or {}
    bakes = bakes + 1
end

-- ---------------------------------------------------------------------------
-- The words
-- ---------------------------------------------------------------------------
local OUTCOME = { mine = "Won", even = "Even", theirs = "Lost" }
local WHAT = { K = "You killed them", A = "Assist", D = "Killed you" }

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

-- Guild: who holds a zone, by name, and in their colour - yours gold, a guildmate's their class's
local YOU = GK.WAR_YOU

--- A guildmate's name as shown, or "You".
local function WhoName(who) return who == YOU and "You" or GK.Show(who) end
--- Their first name, for a banner: "Kari", or "You".
--- The first word up to a plain space: %S follows the locale, and under Latin-1 it ends a Cyrillic name at the 0xA0
--- inside "Р" (GK.SameName's note), so "Рома" came out one broken byte.
local function FirstName(who) return who == YOU and "You" or (WhoName(who):match("^([^ ]+)") or WhoName(who)) end

--- A guildmate's class: what they said with their ground, else their row on the leaderboard. On Public, what they said
--- with their count first.
local function ClassOf(who)
    if Public() and GK.PublicWarClass then
        local c = GK.PublicWarClass(who)
        if c then return c end
    end
    local e = GK.WarMates and GK.WarMates()[who]
    if type(e) == "table" and e.c then return e.c end
    local r = GK.Store().board[who]
    return type(r) == "table" and r.c or nil
end

local NOBODY = { 200, 160, 100 }                 -- a guildmate of no class we know
--- Who holds a zone, as a colour of 0 to 255: you gold, a guildmate their class's.
local function WhoColour(who)
    if who == YOU then return GOLD end
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[ClassOf(who) or ""]
    if type(c) == "table" and c.r then return { c.r * 255, c.g * 255, c.b * 255 } end
    return NOBODY
end

--- A guildmate's count in a zone: "with 3 kills and assists".
local function HeldWith(n) return n == 1 and "1 kill or assist" or n .. " kills and assists" end

--- Who holds a zone, for its tooltip and its page.
local function GuildHolder(t)
    if not (t and t.own) then return "Nobody holds it yet" end
    return t.own == YOU and "Held by you" or "Held by " .. WhoName(t.own)
end

--- What it takes you to take a zone, or nil when it is yours.
local function GuildNeed(t)
    if not (t and t.own) then return "Your first kill or assist here takes it." end
    if t.own == YOU then return nil end
    local need = t.by[t.own] - (t.by[YOU] or 0) + 1
    return "You need " .. need .. " more " .. (need == 1 and "kill or assist" or "kills or assists") .. " here to take it."
end

--- Who died there most, or nil.
local function GraveLine(t)
    if not (t and t.grave) then return nil end
    return "Most deaths: " .. (t.grave == YOU and "you" or WhoName(t.grave)) .. " (" .. t.dby[t.grave] .. ")"
end

local function Heat() return S.mode ~= "all" and not Ground() end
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
    hcam.b = { x0, y0, x1, y1 }
    hcam.k0 = math.min(W / (x1 - x0), H / (y1 - y0)) * 0.96
    hcam.k, hcam.x, hcam.y = hcam.k0, (x0 + x1) / 2, (y0 + y1) / 2
    -- the background's middle, where its compass is, in the sea between the continents (the owner, 2026-12-17:
    -- "bakgrunnen er ikke sentrert mellom kontinentene": Kalimdor is the wider, so the honeycomb's middle is in it),
    -- and its size: the art is 3 x 2f, and covers the whole box at the fit however far that moves it
    local kx, ex = -math.huge, math.huge
    for _, c in ipairs(HEX) do
        for i = 1, #c.cells, 2 do
            if c.cont == 1414 then kx = math.max(kx, c.cells[i] + r) else ex = math.min(ex, c.cells[i] - r) end
        end
    end
    hcam.bgx = (kx > -math.huge and ex < math.huge) and (kx + ex) / 2 or (x0 + x1) / 2
    local dx = math.abs(hcam.bgx - (x0 + x1) / 2)
    hcam.bgf = math.max((W / hcam.k0 + 2 * dx) / 3, H / hcam.k0 / 2)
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
    local t = map.hex:CreateTexture(nil, layer, nil, sub)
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
    c.label = map.hex:CreateFontString(nil, "OVERLAY")
    c.label:SetDrawLayer("OVERLAY", 7)               -- over every rim, so a neighbour never cuts a name
    c.label:SetJustifyH("CENTER")
    c.label:SetJustifyV("MIDDLE")
    c.label:SetWordWrap(true)
    c.num = map.hex:CreateFontString(nil, "OVERLAY")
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
        -- in full colour from its first fight: a won zone paler the fewer fights it had, Fill by fights, read as
        -- "svake farger hvis du leder bare litt" and went (the owner, 2026-12-17); Kills and Deaths still show how many
        L.grey, L.col, L.rim = 1, 1, GOLD
    elseif t.own == "even" then
        L.grey, L.rim, L.even = 0.75, P.rim.even, true
    else                                         -- lost: the painting in red
        L.grey, L.veil, L.rim, L.red = 0.9, 0.12, P.rim.theirs, true
    end
    return L
end

--- Guild: a zone somebody holds in full colour, washed in their colour, with no rim of its own (the line goes round
--- their whole ground instead, DrawRegions); a zone nobody holds stays bare. A name picked on the page lights only
--- their ground (the mockup's Guild, A + B, picked 2026-12-16).
local function GuildLook(t)
    local L = { col = 0, grey = 0, veil = 0 }
    if not (t and t.own) then return L end
    local lit = S.focus == nil or t.own == S.focus
    L.grey, L.col = lit and 1 or 0.5, lit and 1 or 0.05
    L.wash, L.washA = WhoColour(t.own), lit and 0.16 or 0.04
    L.lined = true                                   -- its ground's line instead of its own edge (DrawRegions)
    return L
end

--- A zone's name on two lines, broken at the space nearest its middle; nil for a name of one word.
local function TwoLines(s)
    local best, at = nil, nil
    for i in s:gmatch("() ") do
        local d = math.abs(i - (#s + 1) / 2)
        if not best or d < best then best, at = d, i end
    end
    return at and (s:sub(1, at - 1) .. "\n" .. s:sub(at + 1)) or nil
end

local function Place(tex, x, y, w, h)
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", map, "TOPLEFT", x, -y)
    tex:SetSize(w, h)
end

-- ---------------------------------------------------------------------------
-- Guild: a line round each guildmate's ground in their colour, and their name on a banner on it. "Hver guildmate får
-- én grense rundt det de holder ... Midt på hvert rike står et banner med navnet, og de andre sonene i riket har et
-- lite banner med forbokstaven" (the mockup's A + B, picked 2026-12-16; banners, not flags, 2026-12-17)
-- ---------------------------------------------------------------------------
local regionLines = {}                           -- the lines round the grounds, used again: { under, over }
local banners = {}                               -- the banners, used again: three pieces and the words
local BANNER, BANNER_CAP = MEDIA .. "warmap_banner", 0.25   -- its ends, the swallowtails: a quarter of the file each

-- Where a banner finds room (Room.Find), and which zone a point of the honeycomb lies in (its cells' index, Room.Index):
-- in one table and a block of its own, as this file is at Lua's 200 locals.
local Room = { placed = {} }                     -- placed: where the banners found room, for one zoom and one map: [zone id] = { x, y }
do
    local cellAt, cellO = {}, { 0, 0 }           -- [a cell's place, as a number] = { its zone's id, its middle }; the first cell's
                                                 -- middle

    --- A cell's place as one number: its column, and its half row down (Edges' Key, without making a string).
    local function CellNum(q, h) return (q + 4096) * 16384 + h + 8192 end

    --- Every cell's place, from the first cell's middle at x0, y0 (Edges).
    function Room.Index(x0, y0)
        local r = GK.WarHex.r
        cellO[1], cellO[2], cellAt = x0, y0, {}
        for _, c in ipairs(HEX) do
            for i = 1, #c.cells, 2 do
                local q = math.floor((c.cells[i] - x0) / (1.5 * r) + 0.5)
                cellAt[CellNum(q, math.floor((c.cells[i + 1] - y0) / (S3 * r / 2) + 0.5))] = { c.id, c.cells[i], c.cells[i + 1] }
            end
        end
    end

    --- The zone whose hexagon holds a point of the honeycomb, or nil over the sea. Of the cells round it, the one whose
    --- flat-topped hexagon it lies in: not by the pattern of the first cell's rows, as each continent lies a column apart
    --- and so on a pattern of its own (133 of 320 cells read as sea that way).
    local function ZoneIdAt(x, y)
        local r = GK.WarHex.r
        local q0 = math.floor((x - cellO[1]) / (1.5 * r))
        local h0 = math.floor((y - cellO[2]) / (S3 * r / 2))
        for q = q0, q0 + 1 do
            for h = h0 - 1, h0 + 2 do
                local cell = cellAt[CellNum(q, h)]
                if cell then
                    local dx, dy = math.abs(x - cell[2]), math.abs(y - cell[3])
                    if dy <= S3 * r / 2 and dx + dy / S3 <= r then return cell[1] end
                end
            end
        end
    end

    -- points across a banner, as shares of its width and height: how much of it lies on its own zone
    local PROBES = { -0.45, 0, -0.22, 0, 0, 0, 0.22, 0, 0.45, 0, 0, -0.4, 0, 0.4 }
    -- where a banner may stand from a spot, as shares of its width and height: on it, a third to either side, and half
    -- its height up or down (Deadwind Pass is one cell, so the banners round it need somewhere to go)
    local NUDGE = { 0, 0, -0.3, 0, 0.3, 0, 0, -0.5, 0, 0.5, -0.3, -0.5, 0.3, -0.5, -0.3, 0.5, 0.3, 0.5 }

    --- How much of a banner at l, t, w, h covers the box o, counting a gap of 2 between them.
    local function Overlap(l, t, w, h, o)
        local ix = math.min(l + w, o[1] + o[3]) - math.max(l, o[1]) + 2
        local iy = math.min(t + h, o[2] + o[4]) - math.max(t, o[2]) + 2
        return (ix > 0 and iy > 0) and ix * iy or 0
    end

    --- Where the banners that stand in place of their zone's name find room (the mockup's E: "Bygg E + B", the owner,
    --- 2026-12-22, after 36 players held all 43 zones and five banners lay in a heap over Westfall, Duskwood and Deadwind
    --- Pass: "er det enda mer vi kan gjøre for å rydde uten av vi sletter navn osv? navn må jo vises"). Each stays in its
    --- own zone: on the name's spot, a cell's middle or between two of its cells, or a third of its width to either side.
    --- Of those, the spot that covers no other banner or name, lies most on its own zone and is nearest the name's spot.
    --- The zones with the fewest cells pick first, as they have the fewest places; then each picks again twice, now that
    --- it knows where the others went. Worked out on the screen as it is, kept in the honeycomb's own units: a drag only
    --- moves them.
    function Room.Find(free, fixed, rc)
        local function Under(sx, sy) return ZoneIdAt(cam.x + (sx - W / 2) / cam.k, cam.y + (sy - H / 2) / cam.k) end
        local r2 = GK.WarHex.r ^ 2
        local items = {}
        for _, f in ipairs(free) do
            local cells, spots = f.c.cells, { f.x0, f.y0 }
            for i = 1, #cells, 2 do
                local x, y = ToScreen(cells[i], cells[i + 1])
                spots[#spots + 1], spots[#spots + 2] = x, y
                for j = i + 2, #cells, 2 do
                    local dx, dy = cells[j] - cells[i], cells[j + 1] - cells[i + 1]
                    if dx * dx + dy * dy < 3.1 * r2 then             -- side by side: the root of 3 radii apart
                        local mx, my = ToScreen((cells[i] + cells[j]) / 2, (cells[i + 1] + cells[j + 1]) / 2)
                        spots[#spots + 1], spots[#spots + 2] = mx, my
                    end
                end
            end
            items[#items + 1] = { f = f, spots = spots, n = #cells }
        end
        -- how much a banner at l, t, w, h covers the names and the other banners, stopping once it is past cap
        local function Cover(l, t, w, h, it, cap)
            local ov = 0
            for _, o in ipairs(fixed) do
                ov = ov + Overlap(l, t, w, h, o)
                if ov > cap then return ov end
            end
            for _, o in ipairs(items) do
                if o ~= it and o.at then
                    ov = ov + Overlap(l, t, w, h, o.at)
                    if ov > cap then return ov end
                end
            end
            return ov
        end
        -- Each spot's score, cheapest part first: its distance from the name's spot, then what it covers, then how much of
        -- it lies off its zone. A spot whose first parts already score worse than the best found is left there (41
        -- banners took 58 ms each time with every part worked out for every spot).
        local function Pick(it)
            local w, h, id = banners[it.f.n].rect[3], banners[it.f.n].rect[4], it.f.c.id
            local best, bs
            for s = 1, #it.spots, 2 do
                for u = 1, #NUDGE, 2 do
                    local x, y = it.spots[s] + NUDGE[u] * w, it.spots[s + 1] + NUDGE[u + 1] * h
                    local score = math.sqrt((x - it.f.x0) ^ 2 + (y - it.f.y0) ^ 2) / rc * 0.6
                    -- its middle on its own zone: on another, it would name that one
                    if (not bs or score < bs) and Under(x, y) == id then
                        local l, t = x - w / 2, y - h / 2
                        score = score + Cover(l, t, w, h, it, bs and (bs - score) * h * h / 40 or math.huge) / (h * h) * 40
                        if not bs or score < bs then
                            local off = 0
                            for p = 1, #PROBES, 2 do
                                local z = Under(x + PROBES[p] * w, y + PROBES[p + 1] * h)
                                off = off + (z == id and 0 or z and 1 or 0.3)   -- another zone's ground, or a little for the sea
                            end
                            score = score + off / (#PROBES / 2) * 4
                            if not bs or score < bs then best, bs = { l, t, w, h, x, y }, score end
                        end
                    end
                    if bs == 0 then break end
                end
                if bs == 0 then break end                             -- on the name's spot, all on its zone, clear
            end
            it.at = best or { it.f.x0 - w / 2, it.f.y0 - h / 2, w, h, it.f.x0, it.f.y0 }   -- no spot of its own: the name's
        end
        table.sort(items, function(p, q)
            if p.n ~= q.n then return p.n < q.n end
            return p.f.c.id < q.f.c.id
        end)
        -- then again only those that still cover something, now that they know where the others went
        for pass = 1, 3 do
            for _, it in ipairs(items) do
                if pass == 1 or Cover(it.at[1], it.at[2], it.at[3], it.at[4], it, 0) > 0 then Pick(it) end
            end
        end
        for _, it in ipairs(items) do
            Room.placed[it.f.c.id] = { cam.x + (it.at[5] - W / 2) / cam.k, cam.y + (it.at[6] - H / 2) / cam.k }
        end
    end
end

--- Every cell's edges that face another zone or the sea, which zone is across each, and every zone a zone touches.
local function Edges()
    local r = GK.WarHex.r
    local x0, y0 = HEX[1].cells[1], HEX[1].cells[2]
    -- a cell's place in the honeycomb: half a row down for every column across, as flat-topped hexagons lie
    local function Key(x, y)
        return math.floor((x - x0) / (1.5 * r) + 0.5) .. ":" .. math.floor((y - y0) / (S3 * r / 2) + 0.5)
    end
    local at = {}
    for _, c in ipairs(HEX) do
        for i = 1, #c.cells, 2 do at[Key(c.cells[i], c.cells[i + 1])] = c.id end
    end
    Room.Index(x0, y0)
    for _, c in ipairs(HEX) do
        c.edges, c.near = {}, {}
        for i = 1, #c.cells, 2 do
            local x, y = c.cells[i], c.cells[i + 1]
            for k = 0, 5 do
                local a = (k + 0.5) * math.pi / 3        -- edge k lies between corners k and k + 1
                local nb = at[Key(x + S3 * r * math.cos(a), y + S3 * r * math.sin(a))]
                if nb ~= c.id then
                    c.edges[#c.edges + 1] = { x = x, y = y, k = k, nb = nb }
                    if nb then c.near[nb] = true end
                end
            end
        end
    end
end

--- The lines round every guildmate's ground: on each edge of their zones that faces ground not theirs, a little inside
--- it so two grounds side by side keep both lines, dark under their colour (the mockup's drawRegions).
local function DrawRegions()
    local n = 0
    if Ground() then
        local rc = GK.WarHex.r * cam.k
        local lw = Clamp(rc * 0.1, 1.4, 2.6)
        local ri, ext = rc - lw / 2 - 0.4, lw * 0.3          -- a hexagon's side is its radius: ri long
        for _, c in ipairs(HEX) do
            local t = GHOLD[c.id]
            local o = t and t.own
            if o then
                local col, a = WhoColour(o), (S.focus == nil or o == S.focus) and 1 or 0.3
                for _, e in ipairs(c.edges) do
                    local nt = e.nb and GHOLD[e.nb]
                    if not (nt and nt.own == o) then
                        local x, y = ToScreen(e.x, e.y)
                        local a0, a1 = e.k * math.pi / 3, (e.k + 1) * math.pi / 3
                        local x1, y1 = x + ri * math.cos(a0), y + ri * math.sin(a0)
                        local x2, y2 = x + ri * math.cos(a1), y + ri * math.sin(a1)
                        local dx, dy = (x2 - x1) / ri * ext, (y2 - y1) / ri * ext   -- past each end: corners meet
                        n = n + 1
                        local l = regionLines[n]
                        if not l then
                            l = { under = map.hex:CreateLine(nil, "OVERLAY", nil, 3),
                                over = map.hex:CreateLine(nil, "OVERLAY", nil, 4) }
                            regionLines[n] = l
                        end
                        for _, ln in ipairs({ l.under, l.over }) do
                            ln:SetStartPoint("TOPLEFT", map, x1 - dx, -(y1 - dy))
                            ln:SetEndPoint("TOPLEFT", map, x2 + dx, -(y2 + dy))
                            ln:Show()
                        end
                        l.under:SetThickness(lw + 1.2)
                        l.under:SetColorTexture(16 / 255, 8 / 255, 2 / 255, 0.6 * a)
                        l.over:SetThickness(lw)
                        l.over:SetColorTexture(col[1] / 255, col[2] / 255, col[3] / 255, a)
                        l.who = o
                    end
                end
            end
        end
    end
    for i = n + 1, #regionLines do
        regionLines[i].under:Hide()
        regionLines[i].over:Hide()
        regionLines[i].who = nil
    end
end

--- A banner's words: dark on a light cloth, light on a dark one.
local function BannerInk(fs, col)
    if (0.299 * col[1] + 0.587 * col[2] + 0.114 * col[3]) / 255 > 0.5 then
        fs:SetTextColor(16 / 255, 8 / 255, 2 / 255, 1)
    else
        fs:SetTextColor(1, 0.97, 0.9, 1)
    end
end

--- Banner n: cloth in the holder's colour with both ends cut in a swallowtail, words in fs, its middle at x, y.
local function PlaceBanner(n, text, x, y, fs, col, dim)
    local b = banners[n]
    if not b then
        b = {}
        for i, part in ipairs({ "left", "mid", "right" }) do
            local t = map.hex:CreateTexture(nil, "OVERLAY", nil, 5)
            t:SetTexture(BANNER)
            local u = { 0, BANNER_CAP, 1 - BANNER_CAP, 1 }
            t:SetTexCoord(u[i], u[i + 1], 0, 1)
            b[part] = t
        end
        b.text = map.hex:CreateFontString(nil, "OVERLAY")
        b.text:SetDrawLayer("OVERLAY", 6)
        b.text:SetWordWrap(false)
        banners[n] = b
    end
    -- in a family, so a name in Cyrillic shows (GK.SetFont); a whole size, so a zoom makes no family of its own
    GK.SetFont(b.text, TEXT_FONT, math.floor(fs + 0.5))
    b.text:SetText(text)
    BannerInk(b.text, col)
    local fh = fs * 1.6
    local cap = fh / 2                                   -- the file's ends are 16 across of its 32 down
    local fw = math.max(b.text:GetStringWidth() + fs * 1.8, 2 * cap + 2)
    local left, top = x - fw / 2, y - fh / 2
    b.rect = { left, top, fw, fh }
    Place(b.left, left, top, cap, fh)
    Place(b.mid, left + cap, top, fw - 2 * cap, fh)
    Place(b.right, left + fw - cap, top, cap, fh)
    local a = dim and 0.35 or 1
    for _, part in ipairs({ "left", "mid", "right" }) do
        b[part]:SetVertexColor(col[1] / 255, col[2] / 255, col[3] / 255, a)
        b[part]:Show()
    end
    b.text:ClearAllPoints()
    b.text:SetPoint("CENTER", map, "TOPLEFT", x, -(y + 0.5))
    b.text:SetAlpha(a)
    b.text:Show()
    b.words = text
end

--- On each piece of a guildmate's ground, their first name on a banner over the zone nearest its middle. Where that
--- zone's name gives way to it (BannerOnly), on the name's spot, or where it finds room near it (Room); where the name
--- is shown, just above it, the name moving a little down for it. One banner to a piece, never a letter: "bannerne for
--- hvem som eier sonen [er] vanskelig å lese og inconsistent mtp om det står Y eller You" (the owner, 2026-12-17).
local function DrawBanners()
    local n = 0
    if Ground() then
        local rc = GK.WarHex.r * cam.k
        local fs = Clamp(rc * 0.66, 10, 13)
        local names = 0
        for _, c in ipairs(HEX) do if c.label:IsShown() then names = names + 1 end end
        local key = table.concat({ bakes, S.war, S.range, W, H, math.floor(cam.k * 1000 + 0.5), names }, ":")
        if Room.placed.key ~= key then Room.placed = { key = key } end
        local seen, free, lifted, fixed = {}, {}, {}, {}
        for _, c0 in ipairs(HEX) do
            local t0 = GHOLD[c0.id]
            local o = t0 and t0.own
            if o and not seen[c0.id] then
                local part, i = { c0 }, 1                 -- the piece: their zones touching this one, and on
                seen[c0.id] = true
                while i <= #part do
                    for nb in pairs(part[i].near) do
                        local nt = GHOLD[nb]
                        if not seen[nb] and nt and nt.own == o and byId[nb] then
                            seen[nb] = true
                            part[#part + 1] = byId[nb]
                        end
                    end
                    i = i + 1
                end
                local mx, my = 0, 0
                for _, c in ipairs(part) do mx, my = mx + c.x, my + c.y end
                mx, my = mx / #part, my / #part
                local mid, best = part[1], math.huge
                for _, c in ipairs(part) do
                    local d = (c.x - mx) ^ 2 + (c.y - my) ^ 2
                    if d < best or (d == best and c.id < mid.id) then mid, best = c, d end
                end
                local x, y = mid.lsx, mid.lsy                -- where Draw put its name
                local col, dim = WhoColour(o), S.focus ~= nil and o ~= S.focus
                n = n + 1
                if mid.label:IsShown() then                  -- the name and its banner, together on the name's place
                    local ly = y + fs * 0.8 + 1
                    local lh = mid.label:GetStringHeight() or 0
                    mid.label:ClearAllPoints()
                    mid.label:SetPoint("CENTER", map, "TOPLEFT", x, -ly)
                    lifted[mid] = ly
                    PlaceBanner(n, FirstName(o), x, ly - lh / 2 - 2 - fs * 0.8, fs, col, dim)
                    fixed[#fixed + 1] = banners[n].rect
                else
                    local at = Room.placed[mid.id]
                    if at then x, y = ToScreen(at[1], at[2]) else y = y - 1 end
                    PlaceBanner(n, FirstName(o), x, y, fs, col, dim)
                    if at then
                        fixed[#fixed + 1] = banners[n].rect
                    else
                        free[#free + 1] = { n = n, c = mid, x0 = x, y0 = y, o = o, col = col, dim = dim }
                    end
                end
                banners[n].zone = mid.id
            end
        end
        if free[1] then
            -- the names still shown, where they are now: a banner keeps clear of them
            for _, c in ipairs(HEX) do
                if c.label:IsShown() then
                    local w, h = c.label:GetStringWidth() or 0, c.label:GetStringHeight() or 0
                    local ly = lifted[c] or c.lsy
                    fixed[#fixed + 1] = { c.lsx - w / 2, ly - h / 2, w, h }
                end
            end
            Room.Find(free, fixed, rc)
            for _, f in ipairs(free) do
                local p = Room.placed[f.c.id]
                local x, y = ToScreen(p[1], p[2])
                PlaceBanner(f.n, FirstName(f.o), x, y, fs, f.col, f.dim)
            end
        end
    end
    for i = n + 1, #banners do
        local b = banners[i]
        b.left:Hide()
        b.mid:Hide()
        b.right:Hide()
        b.text:Hide()
        b.words, b.zone = nil, nil
    end
end

--- The background, its compass between the continents: on the honeycomb it zooms and moves with it, under a zone's
--- map it stays as it is at the fit. Its art is 3:2, kept in a 2:1 file.
local function PlaceBg(k, cx, cy)
    local f, b = hcam.bgf, hcam.b
    local w, h = 3 * f * k, 2 * f * k
    local x = (hcam.bgx - 1.5 * f - cx) * k + W / 2
    local y = ((b[2] + b[4]) / 2 - f - cy) * k + H / 2
    -- only the part inside the map's box: it is the map's own texture, not a child frame, and its 3:2 ran past the map's
    -- left over the frame's edge in the game (the owner's screenshot, 2026-12-17), so SetClipsChildren seems not to cut it
    local x0, y0, x1, y1 = math.max(x, 0), math.max(y, 0), math.min(x + w, W), math.min(y + h, H)
    map.bg:SetTexture(MEDIA .. BgFile())
    map.bg:ClearAllPoints()
    if x1 <= x0 or y1 <= y0 then
        map.bg:Hide()
        return
    end
    map.bg:SetPoint("TOPLEFT", map, "TOPLEFT", x0, -y0)
    map.bg:SetSize(x1 - x0, y1 - y0)
    map.bg:SetTexCoord((x0 - x) / w, (x1 - x) / w, (y0 - y) / h, (y1 - y) / h)
    map.bg:Show()
end

-- ---------------------------------------------------------------------------
-- The zones' art (the owner, 2026-12-18: "legg inn alle, mulighet for å bytte, være ærlige med at malerier er ai
-- generert. starte med sonekart kanskje?"): Zone maps, each zone's own map from the game, from the start; Zone pictures,
-- the game's picture of it from Chromie Time's zone picker; or our paintings, named as AI-generated in the gear's menu.
-- The game's art is drawn by the client from its own files (Core/WarZonePics.lua), cut to the zone's cells by a mask
-- of Media/warmap_fill, and laid as the mockup lays it (art/lab/pvpmap/tools/blz_hexart.py): the zone's own ground on
-- its map, or the picture, covers its cells' box, and the rest of the zone's box reaches out from there. A zone the
-- game has nothing for takes the next: no picture, its map; no map, the painting.
-- ---------------------------------------------------------------------------
local ZONE_ARTS = { { "map", "Zone maps" }, { "pictures", "Zone pictures" }, { "paint", "Paintings (AI-generated)" } }
local HIDE_ABOVE = 0.8                           -- a picture's top is mostly sky: of what the cells can't show, the share cut above
local PIC_W, PIC_H = 256, 128                    -- a zone's picture, answer-warboard-classic-<Zone>
local TILE = 256

local function ArtPick() return GK.db and GK.db.warMapArt or "map" end

local function Pow2(p)
    local f = 16
    while f < p do f = f * 2 end
    return f
end

--- A zone's own map as the game draws it: its first layer's size, and the base map's squares and over them every piece
--- of it (Core/WarZoneArt.lua), each { file, x, y, w, h, u, v, sub }: its place and size on the map, cut at the map's
--- edge, how much of its file that is, and 0 for the base, 1 for a piece. Nothing where the game has no map for it.
local function MapSquares(id)
    local ok, layers = pcall(C_Map.GetMapArtLayers, id)
    local L = ok and type(layers) == "table" and layers[1]
    local ok2, files = pcall(C_Map.GetMapArtLayerTextures, id, 1)
    if not (type(L) == "table" and (L.layerWidth or 0) > 0 and (L.layerHeight or 0) > 0 and (L.tileWidth or 0) > 0
        and (L.tileHeight or 0) > 0 and ok2 and type(files) == "table" and #files > 0) then
        return nil
    end
    local lw, lh, out = L.layerWidth, L.layerHeight, {}
    local function Add(file, x, y, w, h, u, v, sub)
        local cw, ch = math.min(w, lw - x), math.min(h, lh - y)
        if cw > 0 and ch > 0 then out[#out + 1] = { file, x, y, cw, ch, u * cw / w, v * ch / h, sub } end
    end
    local tw, th = L.tileWidth, L.tileHeight
    local cols = math.ceil(lw / tw)
    for i, file in ipairs(files) do Add(file, ((i - 1) % cols) * tw, math.floor((i - 1) / cols) * th, tw, th, 1, 1, 0) end
    -- every piece, as Blizzard's MapExplorationPinMixin lays one: squares of 256, the last of a row or column as wide
    -- as what is left, in a file of the next power of two
    for _, p in ipairs(GK.WarZoneArt and GK.WarZoneArt[id] or {}) do
        local x, y, w, h = p[1], p[2], p[3], p[4]
        local nw, nh = math.ceil(w / TILE), math.ceil(h / TILE)
        for j = 1, nh do
            local ph = j < nh and TILE or h - TILE * (nh - 1)
            local fh = j < nh and TILE or Pow2(ph)
            for k = 1, nw do
                local pw = k < nw and TILE or w - TILE * (nw - 1)
                local fw = k < nw and TILE or Pow2(pw)
                local file = p[4 + (j - 1) * nw + k]
                if file then Add(file, x + TILE * (k - 1), y + TILE * (j - 1), pw, ph, pw / fw, ph / fh, 1) end
            end
        end
    end
    return lw, lh, out
end

--- The zone's box (c.box) on an image whose part F (x, y, w, h in its pixels) is to cover the zone's cells (c.cb): its
--- edges in the image's pixels, x0, y0, x1, y1. F is centred on the cells; `above` of what they can't show of it goes
--- above them (the middle when nil).
local function BoxOn(c, F, above)
    local cb, b = c.cb, c.box
    local s = math.max(cb[3] / F[3], cb[4] / F[4])  -- the layout's units to a pixel of the image
    local x0 = F[1] + (F[3] - cb[3] / s) / 2
    local y0 = F[2] + (F[4] - cb[4] / s) * (above or 0.5)
    return x0 - (cb[1] - b[1]) / s, y0 - (cb[2] - b[2]) / s, x0 + (b[1] + b[3] - cb[1]) / s, y0 + (b[2] + b[4] - cb[2]) / s
end

--- Piece n of a zone's game art: the part of its file (u0 to u1, v0 to v1), where it lies on the zone's box (in parts
--- of the box), and its sublevel.
local function Piece(c, n, file, u0, u1, v0, v1, fx, fy, fw, fh, sub)
    local g = c.g
    local p = g.pieces[n]
    if not p then
        p = { t = map.hex:CreateTexture(nil, "ARTWORK") }
        p.t:AddMaskTexture(g.mask)
        g.pieces[n] = p
    end
    p.t:SetDrawLayer("ARTWORK", sub)
    p.t:SetTexture(file, nil, nil, "TRILINEAR")
    p.t:SetTexCoord(u0, u1, v0, v1)
    p.fx, p.fy, p.fw, p.fh, p.on, p.sub = fx, fy, fw, fh, true, sub
end

--- Lays the zone's game art for the pick, "map" or "pictures": true where the game had some for it.
local function BuildGameArt(c, pick)
    local g = c.g
    if not g then
        g = { pieces = {} }
        g.mask = map.hex:CreateMaskTexture()
        g.mask:SetTexture(MEDIA .. "warmap_fill", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        -- the ground over the art where it is faded, as the painting is: one see-through piece over another would show
        g.fade = Tex(c, "warmap_fill", "ARTWORK", 1)
        c.g = g
    end
    for _, p in ipairs(g.pieces) do p.on = false end
    local Z = GK.WarZonePics and GK.WarZonePics[c.id]
    if not Z then return false end
    if pick == "pictures" and Z[1] then
        local x0, y0, x1, y1 = BoxOn(c, { 0, 0, PIC_W, PIC_H }, HIDE_ABOVE)
        local cx0, cy0, cx1, cy1 = math.max(x0, 0), math.max(y0, 0), math.min(x1, PIC_W), math.min(y1, PIC_H)
        local w, h = x1 - x0, y1 - y0
        Piece(c, 1, Z[1], cx0 / PIC_W, cx1 / PIC_W, cy0 / PIC_H, cy1 / PIC_H,
            (cx0 - x0) / w, (cy0 - y0) / h, (cx1 - cx0) / w, (cy1 - cy0) / h, -1)
        return true
    end
    local lw, _, list = MapSquares(c.id)
    if not lw then return false end
    local x0, y0, x1, y1 = BoxOn(c, { Z[2], Z[3], Z[4], Z[5] })
    local w, h, n = x1 - x0, y1 - y0, 0
    for _, q in ipairs(list) do
        local qx, qy, qw, qh = q[2], q[3], q[4], q[5]
        local ix0, iy0, ix1, iy1 = math.max(qx, x0), math.max(qy, y0), math.min(qx + qw, x1), math.min(qy + qh, y1)
        if ix1 > ix0 and iy1 > iy0 then
            n = n + 1
            Piece(c, n, q[1], (ix0 - qx) / qw * q[6], (ix1 - qx) / qw * q[6], (iy0 - qy) / qh * q[7], (iy1 - qy) / qh * q[7],
                (ix0 - x0) / w, (iy0 - y0) / h, (ix1 - ix0) / w, (iy1 - iy0) / h, q[8] - 1)
        end
    end
    return n > 0
end

--- The zone's art now: "map" or "pictures" where the game had some for the pick, nil for the painting, false while it
--- waits its turn. Laid again only when the pick changes, and only for a zone that shows something (DrawHex), a few
--- zones a frame: every zone's map at once was 1393 of the game's files in the frame the War Map first opened, and it
--- hitched ("det er litt laggy når man åpner war map først gang", the owner, 2026-12-18).
local function GameArt(c)
    local pick = ArtPick()
    if pick == "paint" then pick = nil end
    if c.gpick ~= pick then
        if pick and map.artLeft <= 0 then
            map.artWait = true
            return false
        end
        c.gpick = pick
        c.gok = pick ~= nil and BuildGameArt(c, pick)
        if c.gok then map.artLeft, c.laidAt = map.artLeft - #c.g.pieces, GetTime() end
    end
    return c.gok and pick or nil
end

-- ---------------------------------------------------------------------------
-- The zones rising (the mockup's E, "søyler er kult men viktig at det ikke lagger", the owner, 2026-12-18). The first
-- time the War Map opens in a session the whole honeycomb stands empty, and then each zone that shows something rises
-- out of the table as a column, one after another in the order its fighting began, and settles. A zone whose art is
-- not in yet waits, bare, so none comes in a piece at a time: its art lies under its own ground meanwhile, drawn where
-- nobody sees it. The very first time the empty map stands behind the help's card, and the zones rise as it closes
-- ("vi ser bakgrunn og azeroth kartet helt tomt og så kommer war map inn og legger seg over og så ved close så fylles
-- kartet", the same day; a map hidden behind the help, the first wish, kept the help waiting for its art).
-- Every later open is the map whole at once, waiting for nothing ("det skal være enten søyler (første gang etter reload
-- osv) eller statisk", the owner, the same day, after a second open whose zones came in one by one). A later open
-- that waited for the zones' art to say it was in kept even a quick close and open back ("Litt forsinket"): in the
-- game IsObjectLoaded seems never to say yes for these, so every wait ran to its cap (inferred, not measured).
-- Not measured: whether the game loads a texture nobody can see. IsObjectLoaded is asked, and trusted no longer than CAP.
-- ---------------------------------------------------------------------------
local Rise = {
    MS = 0.82,                                   -- a zone's rise, up and down again (the mockup's E)
    LEAD = 0.25,                                 -- the empty map alone, before the first zone rises
    CAP = 1.5,                                   -- the longest a zone waits to rise for its art, from when the map shows
    SIDES = 4,                                   -- the column's side: its shape this many times, a step apart
    BARE = { col = 0, grey = 0, veil = 0 },      -- a zone waiting to rise looks as if nobody fought there
    queue = {}, plan = {}, moving = {}, next = 0, gap = 0.06,
}
function Rise.Out(p) return 1 - (1 - p) ^ 3 end
function Rise.Ease(p) return p < 0.5 and 2 * p * p or 1 - (2 - 2 * p) ^ 2 / 2 end

--- Whether zone c's art is in: the painting (our own file), or the game's art laid for the pick and loaded, or laid
--- and shown CAP ago, so no zone waits for good. Shown: since the map showed, as the game may let the art go while
--- the window is shut (not measured).
function Rise.Ready(c, now)
    local pick = ArtPick()
    if pick == "paint" then pick = nil end
    if c.gpick ~= pick then return false end      -- still to be laid, a few zones a frame (GameArt)
    if not c.gok then return true end
    if now - math.max(c.laidAt or now, Rise.since or 0) >= Rise.CAP then return true end
    -- the game's files only: the mask is warmap_fill, the file every zone's ground is drawn with, so it is in once the
    -- ground shows (and a mask, drawn into others and never itself, may never say it is loaded: not measured)
    for _, p in ipairs(c.g.pieces) do
        if p.on and p.t.IsObjectLoaded and not p.t:IsObjectLoaded() then return false end
    end
    return true
end

--- When the fighting in zone c began: your first fight there, or in Guild and Public its holder's.
function Rise.First(c)
    if Ground() then
        local t = GHOLD[c.id]
        return t and t.own and t.first and t.first[t.own] or math.huge
    end
    local t = HOLD[c.id]
    local f = t and t.list[#t.list]
    return f and f.t or math.huge
end

--- Zone c waits to rise if it shows something (onArt) and the map has just opened (fresh). A zone that shows nothing
--- waits for nothing.
function Rise.Mark(c, onArt)
    if not onArt then
        if c.up == "wait" then c.up = nil end    -- Rise.Tick takes it off the queue
        return
    end
    if Rise.fresh and c.up == nil then
        c.up = "wait"
        Rise.plan[#Rise.plan + 1] = c
    end
end

--- The zones the map opened with, in the order their fighting began, after the empty map has stood a moment.
function Rise.Start(now)
    local plan, first = Rise.plan, {}
    for _, c in ipairs(plan) do first[c] = Rise.First(c) end
    table.sort(plan, function(p, q)
        if first[p] ~= first[q] then return first[p] < first[q] end
        return p.x < q.x
    end)
    for _, c in ipairs(plan) do Rise.queue[#Rise.queue + 1] = c end
    Rise.gap = Clamp(1.2 / math.max(1, #plan), 0.04, 0.1)
    Rise.next = now + Rise.LEAD
    Rise.plan, Rise.fresh = {}, nil
end

--- A frame at a time while a zone waits or rises (Rise.Tick, below), and never otherwise.
function Rise.Run()
    if (Rise.queue[1] or Rise.moving[1]) and not map.hex:GetScript("OnUpdate") then
        map.hex:SetScript("OnUpdate", Rise.Tick)
    end
end

--- Nothing waits or rises any more: the honeycomb went (a zone's own map, the window shut).
function Rise.Stop()
    for _, list in ipairs({ Rise.queue, Rise.plan, Rise.moving }) do
        for _, c in ipairs(list) do c.up = nil end
    end
    Rise.queue, Rise.plan, Rise.moving = {}, {}, {}
    map.hex:SetScript("OnUpdate", nil)
end

--- A zone's column side and its landing's flash, made the first time it rises.
function Rise.Sides(c)
    c.sides = {}
    for k = 1, Rise.SIDES do c.sides[k] = Tex(c, "warmap_fill", "ARTWORK", -3) end
    c.flash = Tex(c, "warmap_fill", "ARTWORK", 5)
end

--- Lay the zones in list where the camera has them, each in the look it has now: waiting to rise (bare, its art under
--- its ground), rising, or standing. Not full (Rise.Tick, a frame at a time as they move): the game's art only where
--- it lies and how strongly it shows, not its layer or colour.
local function LayZones(list, full)
    local P, now = Skin(), GetTime()
    local maxV = 1
    for _, t in pairs(HOLD) do maxV = math.max(maxV, HeatOf(t)) end
    local gr, gg, gb = RGB(P.ground)
    local er, eg, eb = RGB(P.edge)
    local font = GK.LOOK and GK.LOOK.title or TITLE_FONT
    local vr, vg, vb = RGB(P.veil)
    for _, c in ipairs(list) do
        local x, y = ToScreen(c.x, c.y)
        local bx, by = ToScreen(c.box[1], c.box[2])
        local bw, bh = c.box[3] * cam.k, c.box[4] * cam.k
        local t = HOLD[c.id]
        local L = Ground() and GuildLook(GHOLD[c.id]) or Look(t, maxV)
        local onArt = L.col > 0 or L.grey > 0
        local here = c.id == S.hov or c.id == S.zone
        local art                                    -- a zone nobody fought in shows no art: none is laid for it
        if onArt then art = GameArt(c) end
        if full then Rise.Mark(c, onArt) end
        -- rising (Rise): how far up its column is (u), how high that lifts it (lift, in pixels), how strongly it shows
        -- yet (fa) and how far it has landed (ring). Waiting, it stands bare, its art laid under its ground
        local wait, u, lift, fa, ring = c.up == "wait", 0, 0, 1, nil
        if type(c.up) == "number" and now - c.up < Rise.MS then
            local q = (now - c.up) / Rise.MS
            u = q < 0.42 and Rise.Out(q / 0.42) or 1 - Rise.Ease((q - 0.42) / 0.58)
            lift, fa = GK.WarHex.r * cam.k * 0.55 * u, math.min(1, q * 5)
            if q > 0.78 then ring = (q - 0.78) / 0.22 end
        end
        if wait then L, onArt = Rise.BARE, false end
        local ty = by - lift                         -- its top, lifted as it rises
        Place(c.shadow, bx, by + (here and 4 or 1.5) + 3 * u, bw, bh)
        c.shadow:SetAlpha((here and 0.6 or 0.42) + 0.2 * u)
        -- the column's side: its shape again and again, a step apart, from where it stands up to its lifted top
        if lift > 0 and not c.sides then Rise.Sides(c) end
        if c.sides then
            for k, sd in ipairs(c.sides) do
                Place(sd, bx, by - lift * (k - 1) / Rise.SIDES, bw, bh)
                sd:SetVertexColor(P.side[1] / 255, P.side[2] / 255, P.side[3] / 255, fa)
                sd:SetShown(lift > 0)
            end
        end
        Place(c.ground, bx, ty, bw, bh)
        c.ground:SetVertexColor(gr, gg, gb, 1)
        -- the painting where the game has no art; a zone waiting for its art shows its ground, not the painting a frame
        Place(c.grey, bx, ty, bw, bh)
        if L.red then c.grey:SetVertexColor(1, 0.6, 0.55) else c.grey:SetVertexColor(1, 0.93, 0.8) end
        c.grey:SetAlpha(L.grey * fa)
        c.grey:SetShown(L.grey > 0 and art == nil)
        Place(c.col, bx, ty, bw, bh)
        c.col:SetAlpha(L.col * fa)
        c.col:SetShown(L.col > 0 and art == nil)
        -- the game's art: one look where the painting has two, its grey and its colour, so as grey as the painting
        -- would be and faded into the ground as far
        if c.g then
            local a = math.max(L.grey, L.col)
            local on = art and (a > 0 or wait)       -- waiting: laid under its ground, drawn where nobody sees it
            local d = on and a > 0 and 1 - L.col / a or 0
            local pg, pb = L.red and 0.6 or 0.93, L.red and 0.55 or 0.8
            if on then
                -- the whole sheet, laid so the zone's own part of it lands on its box: a mask takes no texcoords (cut
                -- that way, the art showed only as a sliver in each zone, the owner's screenshot, 2026-12-18)
                local at, sw, sh = c.atlas, GK.WarHex.w, GK.WarHex.h
                local kx, ky = bw / at[3], bh / at[4]
                Place(c.g.mask, bx - at[1] * kx, ty - at[2] * ky, sw * kx, sh * ky)
            end
            for _, p in ipairs(c.g.pieces) do
                if on and p.on then
                    Place(p.t, bx + p.fx * bw, ty + p.fy * bh, p.fw * bw, p.fh * bh)
                    p.t:SetAlpha(fa)
                    if full then                     -- as it moves, only its place and its strength change
                        p.t:SetDrawLayer(wait and "BORDER" or "ARTWORK", p.sub)
                        p.t:SetDesaturation(d)
                        p.t:SetVertexColor(1, 1 + (pg - 1) * d, 1 + (pb - 1) * d)
                        p.t:Show()
                    end
                elseif full then
                    p.t:Hide()
                end
            end
            Place(c.g.fade, bx, ty, bw, bh)
            c.g.fade:SetVertexColor(gr, gg, gb, 1 - a)
            c.g.fade:SetShown(on and not wait and a < 1)
        end
        Place(c.veil, bx, ty, bw, bh)
        c.veil:SetVertexColor(vr, vg, vb, L.veil * fa)
        c.veil:SetShown(L.veil > 0)
        -- the wash: the heat views' colour over the painting, or a lost zone's red, added to its grey
        Place(c.wash, bx, ty, bw, bh)
        c.wash:SetBlendMode(L.red and "ADD" or "BLEND")
        if L.red then
            c.wash:SetVertexColor(0.3, 0.05, 0.04, fa)
        elseif L.wash then
            c.wash:SetVertexColor(L.wash[1] / 255, L.wash[2] / 255, L.wash[3] / 255, L.washA * fa)
        end
        c.wash:SetShown(L.red or L.wash ~= nil)
        -- the rim of who holds it, dashed when even; a zone nobody fought in keeps a fine edge, so every zone stays a zone
        Place(c.rim, bx, ty, bw, bh)
        if full then
            c.rim:SetTexture(MEDIA .. (L.even and "warmap_rimdash" or "warmap_rim"))
            Coords(c.rim, c)
        end
        if L.rim then c.rim:SetVertexColor(Light(L.rim)) end
        c.rim:SetAlpha(fa)
        c.rim:SetShown(L.rim ~= nil)
        Place(c.edge, bx, ty, bw, bh)
        c.edge:SetVertexColor(er, eg, eb, P.edge[4])
        c.edge:SetShown(L.rim == nil and not L.lined)
        -- under the mouse a gold edge; as it lands, a ring in its holder's colour running out from it, and a flash
        if ring and not here then
            local sc, col = 1 + 0.3 * Rise.Out(ring), L.rim or L.wash or GOLD
            Place(c.glow, bx - bw * (sc - 1) / 2, ty - bh * (sc - 1) / 2, bw * sc, bh * sc)
            c.glow:SetVertexColor(col[1] / 255, col[2] / 255, col[3] / 255, 0.9 * (1 - ring))
        else
            Place(c.glow, bx, ty, bw, bh)
            c.glow:SetVertexColor(1, 0.88, 0.55, 0.95)
        end
        c.glow:SetShown(here or ring ~= nil)
        if c.flash then
            Place(c.flash, bx, ty, bw, bh)
            c.flash:SetVertexColor(1, 0.94, 0.78, ring and 0.5 * (1 - ring) ^ 2 or 0)
            c.flash:SetShown(ring ~= nil)
        end
        -- the name: light on a painting, the page's ink on bare ground. On one line where the widest level stretch of
        -- the zone holds it, else on two where two lines fit best (game_media.py's label_spot); shown, so every zone has
        -- its name ("mange mangler navn i det hele tatt", the owner, 2026-12-17), but in Guild and Public a held zone's
        -- banner stands there in its place until you zoom in (BannerOnly)
        local nr = c.nr * cam.k
        if full then                                 -- the name stays where it is as the zone rises
            local fs = Clamp(nr * 0.25, 9, 12)
            GK.SetFont(c.label, TEXT_FONT, math.floor(fs + 0.5), onArt and "OUTLINE" or "")   -- a family, as a banner
            if onArt then
                c.label:SetTextColor(1, 0.96, 0.84)
            else
                c.label:SetTextColor(P.name[1] / 255, P.name[2] / 255, P.name[3] / 255, P.name[4])
            end
            c.label:SetWidth(0)
            c.label:SetText(c.shown)
            local lx, ly = x, y
            if c.two and (c.label:GetStringWidth() or 0) > c.w1 * cam.k + fs * 0.5 then
                c.label:SetText(c.two)
                lx, ly = ToScreen(c.x2, c.y2)
            end
            c.lsx, c.lsy = lx, ly
            c.label:ClearAllPoints()
            c.label:SetPoint("CENTER", map, "TOPLEFT", lx, -ly)
            c.label:SetShown(not c.nameless)          -- the smallest zones go unnamed: their name is in the tooltip
            if BannerOnly(c) then c.label:Hide() end  -- its banner on the name's spot (DrawBanners, with no name to lift)
        end
        c.num:SetShown(L.num ~= nil)
        if L.num then
            if full then
                c.num:SetFont(font, Clamp(nr * 0.5, 11, 24), "THICKOUTLINE")
                c.num:SetTextColor(1, 0.96, 0.84)
                c.num:SetText(L.num)
            end
            c.num:ClearAllPoints()
            c.num:SetPoint("CENTER", map, "TOPLEFT", x, -(y - nr * 0.08 - lift))
        end
    end
end

--- Lay every cell and the coast where the camera has them, in the look they have now.
local function DrawHex()
    local P, r = Skin(), GK.WarHex.r * cam.k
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
    -- the game's files a frame for the zones' art (GameArt): a frame, not a Draw, as the War Map draws more than once
    -- as it opens (GetTime is the frame's own time). A zone waits, bare, until its art is in and then rises (Rise), so
    -- laying it more slowly is not seen, and no frame takes the game more than this many
    if map.artAt ~= GetTime() then map.artAt, map.artLeft = GetTime(), 100 end
    map.artWait = nil
    LayZones(HEX, true)
    if Rise.fresh and not Rise.hold then Rise.Start(GetTime()) end    -- held: behind the help, they rise as it closes
    Rise.Run()
    local none
    if Ground() then
        none = true
        for _, t in pairs(GHOLD) do if t.own then none = false end end
        map.empty:SetText(Public() and "Nobody holds a zone yet this month" or "Nobody in your guild holds a zone yet")
        map.emptySmall:SetText(Public() and "Kills and assists by you and players on your faction fill it in."
            or "Kills and assists by you and your guildmates fill it in.")
    else
        none = next(HOLD) == nil
        map.empty:SetText("Your War Map is empty")
        map.emptySmall:SetText("Every kill, assist and death fills in the zone it happened in.")
    end
    map.empty:SetShown(none)
    map.emptySmall:SetShown(none)
    DrawRegions()
    DrawBanners()
    -- the zones still waiting for their art: the next frame, if the honeycomb is still up (else the next Draw)
    if map.artWait and not map.artLater then
        map.artLater = true
        C_Timer.After(0, function()
            map.artLater, map.artAt = nil, nil
            if map.hex:IsVisible() then DrawHex() end
        end)
    end
end

--- A frame of the zones rising: the next in line rises once its art is in and the one before it has had its gap,
--- those rising move, and those that have landed stand. Then nothing runs until a zone waits again.
function Rise.Tick()
    local now, q = GetTime(), Rise.queue
    local started, still, landed = {}, {}, {}
    while q[1] and q[1].up ~= "wait" do table.remove(q, 1) end      -- a zone that shows nothing now
    while q[1] and now >= Rise.next and Rise.Ready(q[1], now) do
        local c = table.remove(q, 1)
        c.up, Rise.next = now, now + Rise.gap
        started[#started + 1] = c
        while q[1] and q[1].up ~= "wait" do table.remove(q, 1) end
    end
    for _, c in ipairs(Rise.moving) do
        if now - c.up >= Rise.MS then
            c.up = nil
            landed[#landed + 1] = c
        else
            still[#still + 1] = c
        end
    end
    LayZones(still, false)
    LayZones(started, true)                      -- its art over its ground now, its name lit
    LayZones(landed, true)                       -- standing: its sides gone
    for _, c in ipairs(started) do still[#still + 1] = c end
    Rise.moving = still
    if not (q[1] or still[1]) then map.hex:SetScript("OnUpdate", nil) end
end

-- ---------------------------------------------------------------------------
-- A zone's own map: "når de er klikket inn ... vises det bare som om du klikker inn på vanlig map sone" (the owner,
-- 2026-12-16), and "jeg kan ikke klikke meg inn på hver enkelt sone og få kart med kill/death locations" (2026-12-17).
-- The game's base map is bare parchment and mountains, and the game gives an addon only the pieces this character has
-- explored, so every piece comes from Core/WarZoneArt.lua: the whole zone in colour, as the mockup shows it. On it a
-- mark where each fight was (the mockup's dot), landing one by one as the zone opens (its landing: a flash, a ring
-- running out and a gold one behind it).
-- ---------------------------------------------------------------------------
local tiles = {}                                 -- the map's textures, used again from zone to zone
local marks = {}                                 -- [i] = mark i's textures: its stud, and the flash and rings it lands with
local spotOf = setmetatable({}, { __mode = "k" }) -- [fight] = its place on the open zone's map, or false for none
local rectOf = {}                                -- ["map:zone"] = where a map under a zone lies on it, or false
local entry                                      -- { t0 } while the open zone's fights are landing

--- Put zone id's own map up, or return false where the game has none for it (the zone then opens on the honeycomb).
local function Sheet(id)
    local lw, lh, list = MapSquares(id)
    if not lw then return false end
    sheet = { id = id, lw = lw, lh = lh, squares = {}, marks = {} }
    for n, q in ipairs(list) do
        local t = tiles[n]
        if not t then
            t = map.zone:CreateTexture(nil, "ARTWORK")
            tiles[n] = t
        end
        t:SetDrawLayer("ARTWORK", q[8])
        t:SetTexture(q[1], nil, nil, "TRILINEAR")
        t:SetTexCoord(0, q[6], 0, q[7])
        t:Show()
        sheet.squares[n] = { t = t, x = q[2], y = q[3], w = q[4], h = q[5] }
    end
    for i = #list + 1, #tiles do tiles[i]:Hide() end
    -- its camera: the whole map in the box
    zcam.b = { 0, 0, sheet.lw, sheet.lh }
    zcam.k0 = math.min(W / sheet.lw, H / sheet.lh) * ZONE_FIT
    zcam.k, zcam.x, zcam.y = zcam.k0, sheet.lw / 2, sheet.lh / 2
    spotOf = setmetatable({}, { __mode = "k" })
    return true
end

--- Where a fight was on the open zone's map, in its pixels, or nil: a fight from before the War Map, one the game gave
--- no spot (indoors, in an instance), or one on a map that does not lie on this one.
local function SpotOf(f)
    local s = spotOf[f]
    if s ~= nil then return s or nil end
    s = false
    if type(f.m) == "number" and type(f.x) == "number" and type(f.y) == "number" then
        local x, y = f.x / 1000, f.y / 1000
        if f.m ~= sheet.id then                  -- a map under the zone: a cave, a town
            local key = f.m .. ":" .. sheet.id
            local rc = rectOf[key]
            if rc == nil then
                local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, f.m, sheet.id)
                rc = ok and type(minX) == "number" and type(maxX) == "number" and type(minY) == "number"
                    and type(maxY) == "number" and maxX > minX and maxY > minY and { minX, maxX, minY, maxY } or false
                rectOf[key] = rc
            end
            if rc then x, y = rc[1] + x * (rc[2] - rc[1]), rc[3] + y * (rc[4] - rc[3]) else x = nil end
        end
        if x and x >= 0 and x <= 1 and y >= 0 and y <= 1 then s = { x * sheet.lw, y * sheet.lh } end
    end
    spotOf[f] = s
    return s or nil
end

--- The open zone's fights that kept a spot, under the page's filters, oldest first: the order they land in.
local function Marks()
    local t, out = HOLD[sheet.id], {}
    if not t then return out end
    for i = #t.list, 1, -1 do
        local f = t.list[i]
        local s = SpotOf(f)
        if s then out[#out + 1] = { f = f, x = s[1], y = s[2] } end
    end
    return out
end

--- Cell i of Media/warmap_marks.tga: 8 to a row of 64 pixels, 2 rows (tools: art/lab/pvpmap/tools/game_marks.py).
local function Cell(t, i)
    local col, row = i % 8, math.floor(i / 8)
    t:SetTexCoord(col / 8, (col + 1) / 8, row / 2, (row + 1) / 2)
end

local function Centre(t, x, y, size)
    t:ClearAllPoints()
    t:SetPoint("CENTER", map, "TOPLEFT", x, -y)
    t:SetSize(size, size)
end

local function MarkTex(i)
    local m = marks[i]
    if m then return m end
    m = { flash = map.zone:CreateTexture(nil, "OVERLAY", nil, 0), ring = map.zone:CreateTexture(nil, "OVERLAY", nil, 1),
        gold = map.zone:CreateTexture(nil, "OVERLAY", nil, 1), dot = map.zone:CreateTexture(nil, "OVERLAY", nil, 3) }
    for _, t in pairs(m) do t:SetTexture(MEDIA .. "warmap_marks") end
    Cell(m.ring, 8)
    Cell(m.gold, 9)
    Cell(m.flash, 10)
    marks[i] = m
    return m
end

local function Out(p) return 1 - (1 - p) ^ 3 end
local function BackOut(p) return 1 + 2.9 * (p - 1) ^ 3 + 1.9 * (p - 1) ^ 2 end
local function Toward(c, t) return (c[1] + (255 - c[1]) * t) / 255, (c[2] + (250 - c[2]) * t) / 255, (c[3] + (236 - c[3]) * t) / 255 end

--- A mark landing, `land` seconds in: a soft flash where it lands, a bright ring running out, a gold one just behind.
local function Landing(m, x, y, land, c)
    local on = land ~= nil and land > 0
    local p0, p1, p2 = on and land / 0.48 or 1, on and land / 0.78 or 1, on and (land - 0.15) / 0.62 or 1
    m.flash:SetShown(p0 < 1)
    m.ring:SetShown(p1 < 1)
    m.gold:SetShown(p2 > 0 and p2 < 1)
    if p0 < 1 then
        local r, g, b = Toward(c, 0.55)
        m.flash:SetVertexColor(r, g, b, 0.7 * (1 - p0))
        Centre(m.flash, x, y, 64 * 16 / 30)       -- 16 out, in a cell that fades out at 30
    end
    if p1 < 1 then
        local r, g, b = Toward(c, 0.18)
        m.ring:SetVertexColor(r, g, b, 0.95 * (1 - p1) ^ 1.3)
        Centre(m.ring, x, y, 64 * (MARK_R + 27 * Out(p1)) / 28)
    end
    if p2 > 0 and p2 < 1 then
        m.gold:SetVertexColor(240 / 255, 200 / 255, 110 / 255, 0.6 * (1 - p2))
        Centre(m.gold, x, y, 64 * (MARK_R + 15 * Out(p2)) / 28)
    end
end

--- Lay the open zone's marks where the camera has them; while they land, each as far as it has come.
local function PlaceMarks()
    local list, el = sheet.marks, entry and GetTime() - entry.t0
    local n, P = #list, Skin()
    local first = GK.Classic() and 3 or 0        -- the cells: kill, death, assist, on Parchment then on Classic
    local hov
    for i, mk in ipairs(list) do
        local m = MarkTex(i)
        local x, y = ToScreen(mk.x, mk.y)
        local r, land = S.mark == mk.f and MARK_HOV or MARK_R, nil
        if el then
            land = el - (n > 1 and (i - 1) / (n - 1) or 0) * SPREAD
            r = land > 0 and r * BackOut(Clamp(land / 0.36, 0, 1)) or 0
        end
        Cell(m.dot, first + (mk.f.k == "D" and 1 or (mk.f.k == "A" and 2 or 0)))
        Centre(m.dot, x, y, 4 * r)                 -- a stud's r is 16 of its cell's 64
        m.dot:SetShown(r >= 0.25)
        mk.sx, mk.sy, mk.shown = x, y, r >= 0.25
        Landing(m, x, y, land, mk.f.k == "D" and P.death or P.kill)
        if S.mark == mk.f and mk.shown then hov = mk end
    end
    for i = n + 1, #marks do
        local m = marks[i]
        m.dot:Hide()
        m.flash:Hide()
        m.ring:Hide()
        m.gold:Hide()
    end
    -- the one under the mouse: a glow and a ring round it
    map.hovMark:SetShown(hov ~= nil)
    if hov then Centre(map.hovMark, hov.sx, hov.sy, 32) end
end

--- Lay the zone's map and its marks where the camera has them.
local function DrawZone()
    for _, q in ipairs(sheet.squares) do
        local x, y = ToScreen(q.x, q.y)
        Place(q.t, x, y, q.w * cam.k, q.h * cam.k)
    end
    if sheet.baked ~= bakes then sheet.marks, sheet.baked = Marks(), bakes end
    PlaceMarks()
end

--- Whether a zone's own map is up.
local function InZone() return sheet ~= nil and S.zone == sheet.id end

--- Lay the map: the honeycomb, or the zone opened on its own map.
local function Draw()
    if not map then return end
    local zone = InZone()
    cam = zone and zcam or hcam
    map.hex:SetShown(not zone)
    map.zone:SetShown(zone)
    if map.buttons then map.buttons.gear:SetShown(not zone) end   -- the background is the honeycomb's
    if zone then
        PlaceBg(hcam.k0, (hcam.b[1] + hcam.b[3]) / 2, (hcam.b[2] + hcam.b[4]) / 2)
        DrawZone()
    else
        PlaceBg(hcam.k, hcam.x, hcam.y)
        DrawHex()
    end
end

--- The zone's fights land: from now, one by one.
local function Land()
    entry = { t0 = GetTime() }
    map.zone:SetScript("OnUpdate", function(self)
        if not (entry and sheet) or GetTime() - entry.t0 > LANDED then
            entry = nil
            self:SetScript("OnUpdate", nil)
        end
        if sheet then PlaceMarks() end
    end)
end

--- The mark under a point of the zone's map, or nil.
local function MarkAt(sx, sy)
    local best, bd = nil, (MARK_HOV + 3) ^ 2
    for _, mk in ipairs(sheet.marks) do
        if mk.shown then
            local d = (mk.sx - sx) ^ 2 + (mk.sy - sy) ^ 2
            if d <= bd then best, bd = mk, d end
        end
    end
    return best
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
    if Ground() then
        local g = GHOLD[c.id]
        GameTooltip:AddLine(GuildHolder(g), 1, 0.82, 0, true)
        local need, grave = GuildNeed(g), GraveLine(g)
        if need then GameTooltip:AddLine(need, 0.8, 0.8, 0.8, true) end
        if grave then GameTooltip:AddLine(grave, 0.8, 0.8, 0.8, true) end
    elseif Heat() then
        local v = HeatOf(t)
        GameTooltip:AddLine(S.mode == "kills" and KillsAssists(v) or Deaths(v), 1, 0.82, 0, true)
    else
        GameTooltip:AddLine(Holder(t), 1, 0.82, 0, true)
        local need = NeedLine(t)
        if need then GameTooltip:AddLine(need, 0.8, 0.8, 0.8, true) end
    end
    GameTooltip:Show()
end

--- A fight's tooltip, on its mark or its row: who, their level and what happened, and when.
local function MarkTip(f, owner)
    if not f then
        GameTooltip:Hide()
        return
    end
    GameTooltip:SetOwner(owner or map, "ANCHOR_CURSOR")
    GameTooltip:SetText(GK.Show(f.n), 1, 1, 1)
    GameTooltip:AddLine((f.l and ("Level " .. f.l .. ", ") or "") .. WHAT[f.k], 1, 0.82, 0)
    if f.t then GameTooltip:AddLine(date("%d %b, %H:%M", f.t), 0.8, 0.8, 0.8) end
    if GK.WarOld(f) then GameTooltip:AddLine("From before the War Map, so it has no mark.", 0.8, 0.8, 0.8, true) end
    GameTooltip:Show()
end

--- Open a zone on its own map, its fights landing (or on the honeycomb, where the game has no map for it), or with
--- nil go back to the honeycomb as it was.
local function Open(id)
    S.zone, S.mark = id, nil
    if page then page.offset = 0 end
    GameTooltip:Hide()
    if id and Sheet(id) then
        S.hov = nil
        Land()
    end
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
-- The owner's pick B ("Build B", 2026-12-17), after "den er dårlig designet, er vanskelig å lese, har mye tekst steder
-- tett.. på parchment blir alt sånn tynt flisete font": the ledger's own shapes. The game's dropdowns for the filters,
-- the score or the zone's state in a box, kills, deaths and assists as three tiles, and the zones or the fights as a
-- striped table with headings, all in dark ink at 12 and 13 (the mockup's Siden B, drawn in the game's own fonts).
local PAD = 9                                    -- inside a box
local SCORE_H, TILE_H, HEAD_H = 92, 50, 20       -- the score's box, a tile, the table's heading
local SEG_H = 26                                 -- Mine | Guild | Public
local SEG_GAP = 4                                -- between two of them
local FOLD_X, RANK_X, ZROW_H = 38, 18, 20        -- Guild's folders: the banner's left end, the rank's, a line of zones
local SW_X = 24                                  -- a ranked row in a zone's list: its number, then the banner
local VIEWS = { { "me", "Mine" }, { "guild", "Guild" }, { "public", "Public" } }   -- Public last: shown or not
local COUNT_W, RESULT_W = 34, 44                 -- the table's columns on the right: the count, and Won/Even/Lost
local DATE_W = 84                                -- a fight's "12 Dec, 19:01"
local STUD = 20                                  -- a fight's stud: its cell of the marks, 10 across (16 of 64)
local OLD_ALPHA = 0.4                            -- the stud of a fight from before the War Map, which has no mark
local MODES = { { "all", "All fights" }, { "kills", "Kills" }, { "deaths", "Deaths" } }
local RANGES = { { "all", "All time" }, { "month", "This month" } }

--- How long the round has left, in words: "14 days", "1 day", "5 hours".
local function RoundLeft()
    local left = GK.RoundEnd() - time()
    if left >= 2 * GK.DAY then return ("%d days"):format(math.floor(left / GK.DAY)) end
    if left >= GK.DAY then return "1 day" end
    if left >= 2 * 3600 then return ("%d hours"):format(math.floor(left / 3600)) end
    if left >= 3600 then return "1 hour" end
    return "less than an hour"
end
local COUNT_HEAD = { all = "Fights", kills = "Kills", deaths = "Deaths" }

--- The page's colours that differ by skin: the outcomes' words in the table, as the mockup's B has them (its --wonT and
--- the rest).
local TEXT = {
    parchment = { mine = { 110, 74, 12 }, even = { 90, 64, 38 }, theirs = { 142, 26, 16 }, count = { 85, 54, 4 } },
    classic = { mine = { 255, 209, 0 }, even = { 200, 160, 100 }, theirs = { 255, 106, 80 }, count = { 255, 209, 0 } },
}
local function Text() return GK.Classic() and TEXT.classic or TEXT.parchment end
--- In a bronze box, on either skin: light words, the outcomes and the counts bright (the mockup's Boksene C).
local BOX = { ink = { 242, 227, 192 }, faded = { 200, 180, 138 }, mine = { 255, 209, 0 }, even = { 200, 160, 100 },
    theirs = { 255, 106, 80 }, K = { 255, 90, 69 }, D = { 143, 192, 236 }, A = { 242, 162, 78 } }
local function RGB255(c) return { c[1] / 255, c[2] / 255, c[3] / 255 } end
local function Tint(fs, c, font, size) GK.Ink(fs, RGB255(c), font, size) end

local function Label(parent, colour, font, size, width)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    GK.Ink(fs, colour, font, size)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    if width then fs:SetWidth(width) end
    fs:SetWordWrap(width ~= nil)
    return fs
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
    t:SetSize(10, 10)
    return t
end

local function Colour(tex, own)
    local c = Skin().rim[own]
    tex:SetColorTexture(c[1] / 255, c[2] / 255, c[3] / 255, 1)
end

-- The page's boxes and the map's buttons: Media/warmap_ui.tga's bronze panel, cut in nine (16 of its 64 pixels at each
-- edge, drawn at 6), and its four glyphs. "jeg liker ikke at knappene er gjennomsiktige med tynne grå linjer" (the owner,
-- 2026-12-17); the bronze is the mockup's Boksene C, picked the same day.
local UI_TEX = MEDIA .. "warmap_ui"
local Help = { TEX = MEDIA .. "warmap_help" }      -- the War Map's help (below); its file: the ? and the number disc
local SLICE = 6
local GLYPH = { plus = 0, minus = 1, home = 2, gear = 3 }

--- f's bronze panel: nine pieces, its corners kept as drawn at any size. Returns the pieces.
local function Nine(f)
    local u, v = { 0, 0.125, 0.375, 0.5 }, { 0, 0.25, 0.75, 1 }
    local pieces = {}
    local function Piece(col, row)
        local p = f:CreateTexture(nil, "BACKGROUND")
        p:SetTexture(UI_TEX)
        p:SetTexCoord(u[col], u[col + 1], v[row], v[row + 1])
        pieces[#pieces + 1] = p
        return p
    end
    local tl, tr, bl, br = Piece(1, 1), Piece(3, 1), Piece(1, 3), Piece(3, 3)
    for _, c in ipairs({ { tl, "TOPLEFT" }, { tr, "TOPRIGHT" }, { bl, "BOTTOMLEFT" }, { br, "BOTTOMRIGHT" } }) do
        c[1]:SetSize(SLICE, SLICE)
        c[1]:SetPoint(c[2])
    end
    local top, bottom, left, right, mid = Piece(2, 1), Piece(2, 3), Piece(1, 2), Piece(3, 2), Piece(2, 2)
    top:SetPoint("TOPLEFT", tl, "TOPRIGHT")
    top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
    bottom:SetPoint("TOPLEFT", bl, "TOPRIGHT")
    bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
    left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT")
    left:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
    right:SetPoint("TOPLEFT", tr, "BOTTOMLEFT")
    right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
    mid:SetPoint("TOPLEFT", tl, "BOTTOMRIGHT")
    mid:SetPoint("BOTTOMRIGHT", br, "TOPLEFT")
    return pieces
end

--- A box on the page: the bronze panel, its words light on either skin.
local function Box(parent)
    local b = CreateFrame("Frame", nil, parent)
    b.pieces = Nine(b)
    return b
end

--- A word in a box: light, with a shadow on either skin (RenderPage puts the shadow back after a switch of skin).
local function BoxLabel(parent, colour, font, size, width)
    local fs = Label(parent, RGB255(colour), font, size, width)
    page.lit[#page.lit + 1] = fs
    return fs
end

--- One of the two filters: the game's own dropdown, as the ledger's other pages have, its words the one picked.
local function Drop(list, field)
    local d = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
    d.list, d.field = list, field
    d:SetupMenu(function(_, root)
        for _, m in ipairs(list) do
            root:CreateRadio(m[2], function() return S[field] == m[1] end, function()
                S[field] = m[1]
                page.offset = 0
                Again()
            end)
        end
    end)
    return d
end

--- A row's banner: the map's own cloth in three pieces and its words, on the row (the page's names since 2026-12-18:
--- "liker ikke fargerutene. de passer ikke", the owner of the swatches it replaced).
local BANNER_FS = 12
local function RowBanner(row)
    local b = {}
    for i, part in ipairs({ "left", "mid", "right" }) do
        local t = row:CreateTexture(nil, "ARTWORK")
        t:SetTexture(BANNER)
        local u = { 0, BANNER_CAP, 1 - BANNER_CAP, 1 }
        t:SetTexCoord(u[i], u[i + 1], 0, 1)
        t:Hide()
        b[part] = t
    end
    b.text = row:CreateFontString(nil, "OVERLAY")
    b.text:SetWordWrap(false)
    b.text:Hide()
    return b
end

--- Row's banner b with text on it in col (0 to 255), its left end at x, at most w across.
local function ShowBanner(b, row, x, text, col, w)
    GK.SetFont(b.text, TEXT_FONT, BANNER_FS)            -- a family: a name in Cyrillic shows
    b.text:SetText(text)
    BannerInk(b.text, col)
    local fh = math.floor(BANNER_FS * 1.6 + 0.5)
    local cap = fh / 2                                   -- the file's ends are 16 across of its 32 down
    local fw = math.min(w, math.max(b.text:GetStringWidth() + BANNER_FS * 1.8, 2 * cap + 2))
    b.left:ClearAllPoints()
    b.left:SetPoint("LEFT", row, "LEFT", x, 0)
    b.left:SetSize(cap, fh)
    b.mid:ClearAllPoints()
    b.mid:SetPoint("LEFT", b.left, "RIGHT")
    b.mid:SetSize(fw - 2 * cap, fh)
    b.right:ClearAllPoints()
    b.right:SetPoint("LEFT", b.mid, "RIGHT")
    b.right:SetSize(cap, fh)
    for _, part in ipairs({ "left", "mid", "right" }) do
        b[part]:SetVertexColor(col[1] / 255, col[2] / 255, col[3] / 255, 1)
        b[part]:Show()
    end
    b.text:ClearAllPoints()
    b.text:SetPoint("CENTER", row, "LEFT", x + fw / 2, 0)
    b.text:SetWidth(fw - BANNER_FS * 1.2)
    b.text:Show()
    b.words = text
end

local function HideBanner(b)
    for _, part in ipairs({ "left", "mid", "right", "text" }) do b[part]:Hide() end
    b.words = nil
end

--- Guild: light only this guildmate's ground, or everyone's again when it is theirs already.
local function Focus(who)
    S.focus = S.focus ~= who and who or nil
    Draw()
    RenderPage()
end

--- A row of a table: a zone, a fight, or a guildmate. A click opens its zone, or lights a guildmate's ground.
local function NewRow(parent, i)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(PAGE_W, ROW_H)
    row.i = i
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    GK.Paint(row.stripe, "stripe")
    row.stripe:SetShown(i % 2 == 0)
    row.hl = row:CreateTexture(nil, "BORDER")
    row.hl:SetAllPoints()
    row.hl:Hide()
    row.mark = row:CreateTexture(nil, "ARTWORK")       -- the guildmate whose ground alone is lit
    row.mark:SetPoint("TOPLEFT")
    row.mark:SetPoint("BOTTOMLEFT")
    row.mark:SetWidth(2)
    row.mark:Hide()
    row.stud = row:CreateTexture(nil, "ARTWORK")
    row.stud:SetTexture(MEDIA .. "warmap_marks")
    row.stud:SetSize(STUD, STUD)
    row.stud:SetPoint("CENTER", row, "LEFT", 9, 0)
    row.rank = Label(row, GK.FADED, TEXT_FONT, 12)
    row.rank:SetPoint("LEFT", 4, 0)
    row.cv = row:CreateTexture(nil, "ARTWORK")       -- a folder's arrow
    row.cv:SetPoint("LEFT", 4, 0)
    row.cv:Hide()
    row.bn = RowBanner(row)
    row.name = Label(row, GK.INK, TEXT_FONT, 13)
    row.name:SetWordWrap(false)
    row.result = Label(row, GK.INK, TEXT_FONT, 13)
    row.result:SetPoint("RIGHT", -(4 + COUNT_W + 8), 0)
    row.result:SetJustifyH("RIGHT")
    row.right = Label(row, GK.INK, TEXT_FONT, 13)
    row.right:SetPoint("RIGHT", -4, 0)
    row.right:SetJustifyH("RIGHT")
    row:SetScript("OnClick", function(self)
        if self.zone then
            GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            Open(self.zone)
        elseif self.who then
            GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            Focus(self.who)
        end
    end)
    row:SetScript("OnEnter", function(self)
        GK.Wash(self.hl, 0.1)
        self.hl:Show()
        if self.fight then MarkTip(self.fight, self) end
    end)
    row:SetScript("OnLeave", function(self)
        self.hl:Hide()
        GameTooltip:Hide()
    end)
    return row
end

local function BuildPage()
    page = CreateFrame("Frame", nil, body)
    page.lit = {}
    page:SetPoint("TOPLEFT", body, "TOPLEFT", MAP_W + GAP, 0)
    page:SetSize(PAGE_W, H)
    -- a zone's way back, its name or Azeroth, and what counts and since when
    page.back = CreateFrame("Button", nil, page)
    page.back:SetPoint("TOPLEFT", 0, 0)
    page.back.fs = Label(page.back, GK.FADED, TEXT_FONT, 12)
    page.back.fs:SetPoint("LEFT")
    page.back.fs:SetText("Back to Azeroth")
    page.back:SetSize(page.back.fs:GetStringWidth() + 2, 16)
    page.back:SetScript("OnClick", function()
        GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
        Open(nil)
    end)
    page.back:SetScript("OnEnter", function(self) GK.Ink(self.fs, GK.INK, TEXT_FONT, 12) end)
    page.back:SetScript("OnLeave", function(self) GK.Ink(self.fs, GK.FADED, TEXT_FONT, 12) end)
    page.title = Label(page, GK.INK, TITLE_FONT, 24)
    page.title:SetWidth(PAGE_W)
    page.title:SetWordWrap(false)
    -- BETA after Azeroth, the War Map being new (the owner's pick A, 2026-12-17: the War Map in beta, the public board
    -- a beta for one release more): a word in a thin box as Settings' BETA, but in the page's own ink, which reads on
    -- parchment where Settings' amber would not; what it means under the mouse. Only by Azeroth: a zone's name can
    -- fill the line.
    page.beta = CreateFrame("Frame", nil, page, "BackdropTemplate")
    page.beta:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    page.beta.fs = Label(page.beta, GK.FADED, TEXT_FONT, 10)
    page.beta.fs:SetPoint("CENTER", 0, 0)
    page.beta.fs:SetText("BETA")
    page.beta:EnableMouse(true)
    page.beta:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Beta", 1, 1, 1)
        GameTooltip:AddLine(BETA_SAYS, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    page.beta:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Mine | Guild: where you won, or who in the guild holds what (the mockup's B: "og hvor velger jeg guild?", the
    -- owner, 2026-12-17); Public a third while the public board is on, each as wide as the row allows (RenderPage).
    -- Each one a button in the boxes' bronze (the owner on the thin strip, 2026-12-17: "disse knappene vil jeg ha like
    -- som der det står zones won osv. bronse. bare med litt knappe design, highligt osv"): the one picked lit, its
    -- words gold with a gold line under them; the others darker bronze; a glow under the mouse; the words pressed in.
    page.seg = CreateFrame("Frame", nil, page)
    page.seg:SetSize(PAGE_W, SEG_H)
    page.seg.buttons = {}
    local function SegWords(b, c)
        Tint(b.fs, c, TEXT_FONT, 12)
        b.fs:SetShadowColor(0, 0, 0, 1)          -- bronze under them on either skin: the shadow stays
        b.fs:SetShadowOffset(1, -1)
    end
    for i, v in ipairs(VIEWS) do
        local b = CreateFrame("Button", nil, page.seg)
        b.pieces = Nine(b)
        b.lit = b:CreateTexture(nil, "BORDER")   -- the one picked: lit from within
        b.lit:SetPoint("TOPLEFT", 3, -3)
        b.lit:SetPoint("BOTTOMRIGHT", -3, 3)
        b.lit:SetColorTexture(1, 0.78, 0.32, 0.16)
        b.lit:SetBlendMode("ADD")
        b.line = b:CreateTexture(nil, "ARTWORK")
        b.line:SetPoint("BOTTOMLEFT", 8, 4)
        b.line:SetPoint("BOTTOMRIGHT", -8, 4)
        b.line:SetHeight(2)
        b.line:SetColorTexture(1, 0.82, 0, 1)
        b.hl = b:CreateTexture(nil, "HIGHLIGHT")
        b.hl:SetPoint("TOPLEFT", 2, -2)
        b.hl:SetPoint("BOTTOMRIGHT", -2, 2)
        b.hl:SetColorTexture(1, 0.86, 0.59, 0.12)
        b.fs = BoxLabel(b, BOX.faded, TEXT_FONT, 12)
        b.fs:SetPoint("CENTER", 0, 1)
        b.fs:SetJustifyH("CENTER")
        b.fs:SetText(v[2])
        b.war = v[1]
        b.words = SegWords
        b:SetScript("OnMouseDown", function(self) self.fs:SetPoint("CENTER", 1, 0) end)
        b:SetScript("OnMouseUp", function(self) self.fs:SetPoint("CENTER", 0, 1) end)
        b:SetScript("OnEnter", function(self)
            if S.war ~= self.war then SegWords(self, BOX.ink) end
        end)
        b:SetScript("OnLeave", function(self)
            if S.war ~= self.war then SegWords(self, BOX.faded) end
        end)
        b:SetScript("OnClick", function(self)
            if S.war == self.war then return end
            GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            S.war, S.focus = self.war, nil
            page.offset = 0
            Again()
        end)
        page.seg.buttons[i] = b
    end
    page.modeDrop = Drop(MODES, "mode")
    page.rangeDrop = Drop(RANGES, "range")
    for _, d in ipairs({ page.modeDrop, page.rangeDrop }) do d:SetWidth((PAGE_W - 8) / 2) end
    -- the whole map: zones won, a bar of won, even and lost, and each counted under it
    local score = Box(page)
    score:SetSize(PAGE_W, SCORE_H)
    score.big = BoxLabel(score, BOX.ink, TITLE_FONT, 34)
    score.big:SetPoint("TOPLEFT", PAD, -7)
    score.sub = BoxLabel(score, BOX.ink, TEXT_FONT, 13)
    score.sub:SetPoint("BOTTOMLEFT", score.big, "BOTTOMRIGHT", 6, 5)
    score.back = score:CreateTexture(nil, "BORDER", nil, 1)
    score.back:SetSize(PAGE_W - 2 * PAD, 12)
    score.back:SetPoint("TOPLEFT", PAD, -50)
    score.back:SetColorTexture(0, 0, 0, 0.45)
    score.meter = {}
    for i, own in ipairs({ "mine", "even", "theirs" }) do
        local t = score:CreateTexture(nil, "ARTWORK")
        t:SetHeight(12)
        t.own = own
        score.meter[i] = t
    end
    score.chips = {}
    for i, own in ipairs({ "mine", "even", "theirs" }) do
        local c = { own = own, sw = Swatch(score), fs = BoxLabel(score, BOX.ink, TEXT_FONT, 13) }
        if i == 1 then
            c.sw:SetPoint("TOPLEFT", PAD, -73)
            c.fs:SetPoint("LEFT", c.sw, "RIGHT", 5, 0)
        elseif i == 2 then
            c.fs:SetPoint("TOP", score, "TOPLEFT", PAGE_W / 2 + 8, -71)
            c.sw:SetPoint("RIGHT", c.fs, "LEFT", -5, 0)
        else
            c.fs:SetPoint("TOPRIGHT", -PAD, -71)
            c.sw:SetPoint("RIGHT", c.fs, "LEFT", -5, 0)
        end
        score.chips[i] = c
    end
    page.score = score
    -- a zone: won, even or lost, by how much, and what it takes
    local state = Box(page)
    state:SetWidth(PAGE_W)
    state.word = BoxLabel(state, BOX.ink, TITLE_FONT, 26)
    state.word:SetPoint("TOPLEFT", PAD, -7)
    state.score = BoxLabel(state, BOX.ink, TEXT_FONT, 13, PAGE_W - 2 * PAD)
    state.score:SetPoint("TOPLEFT", PAD, -38)
    state.need = BoxLabel(state, BOX.ink, TEXT_FONT, 13, PAGE_W - 2 * PAD)
    page.state = state
    -- kills, deaths and assists, a tile each in the colours of the map's marks
    page.tiles = {}
    local tw = (PAGE_W - 16) / 3
    for i, word in ipairs({ "Kills", "Deaths", "Assists" }) do
        local b = Box(page)
        b:SetSize(tw, TILE_H)
        b.n = BoxLabel(b, BOX.ink, TITLE_FONT, 26)
        b.n:SetPoint("TOP", 0, -5)
        b.n:SetJustifyH("CENTER")
        b.w = BoxLabel(b, BOX.faded, TEXT_FONT, 12)
        b.w:SetPoint("TOP", b.n, "BOTTOM", 0, -2)
        b.w:SetText(word)
        b.kind = ({ "K", "D", "A" })[i]
        page.tiles[i] = b
    end
    -- Guild and Public: your zones of all of them, the zone you are nearest to taking (a click opens it), and your place
    local g = Box(page)
    g:SetSize(PAGE_W, SCORE_H)
    g.big = BoxLabel(g, BOX.ink, TITLE_FONT, 34)
    g.big:SetPoint("TOPLEFT", PAD, -7)
    g.sub = BoxLabel(g, BOX.ink, TEXT_FONT, 13)
    g.sub:SetPoint("BOTTOMLEFT", g.big, "BOTTOMRIGHT", 6, 5)
    g.easy = BoxLabel(g, BOX.ink, TEXT_FONT, 13)
    g.top, g.line = 47, 17                         -- the first line under the count, and a line
    g.easy:SetPoint("TOPLEFT", PAD, -g.top)
    g.easy:SetText("Easiest to take:")
    g.easyZone = BoxLabel(g, BOX.mine, TEXT_FONT, 13)
    g.easyZone:SetPoint("LEFT", g.easy, "RIGHT", 4, 0)
    g.easyBtn = CreateFrame("Button", nil, g)
    g.easyBtn:SetPoint("TOPLEFT", g.easyZone, "TOPLEFT", -2, 2)
    g.easyBtn:SetPoint("BOTTOMRIGHT", g.easyZone, "BOTTOMRIGHT", 2, -2)
    g.easyBtn:SetScript("OnClick", function(self) if self.id then Open(self.id) end end)
    g.easyBtn:SetScript("OnEnter", function() g.easyZone:SetTextColor(1, 0.95, 0.72) end)
    g.easyBtn:SetScript("OnLeave", function() g.easyZone:SetTextColor(RGB(BOX.mine)) end)
    g.need = BoxLabel(g, BOX.faded, TEXT_FONT, 13)
    g.need:SetPoint("TOPLEFT", PAD, -(g.top + g.line))
    g.chip = BoxLabel(g, BOX.ink, TEXT_FONT, 13)
    page.gscore = g
    -- Guild's Most ground: a folder to each who holds ground, their name on the map's banner, yours open; a name picked
    -- opens theirs and lights only their ground (the mockup's C2: "Bygg C2", the owner, 2026-12-18). The folders are the
    -- table's own rows, its zones two to a line; the wheel moves them.
    page.ghead = CreateFrame("Frame", nil, page)
    page.ghead:SetSize(PAGE_W, HEAD_H)
    page.ghead.left = Label(page.ghead, GK.FADED, TEXT_FONT, 12)
    page.ghead.left:SetPoint("TOPLEFT", FOLD_X, -2)
    page.ghead.left:SetText("Most ground")
    page.ghead.right = Label(page.ghead, GK.FADED, TEXT_FONT, 12)
    page.ghead.right:SetPoint("TOPRIGHT", -4, -2)
    page.ghead.right:SetJustifyH("RIGHT")
    page.ghead.right:SetText("Zones")
    page.ghead.rule = Rule(page.ghead)
    page.ghead.rule:SetPoint("BOTTOMLEFT")
    page.fband = page:CreateTexture(nil, "BACKGROUND")    -- the open folder, washed in gold
    page.fband:SetWidth(PAGE_W)
    page.fband:Hide()
    page.zlines = {}
    -- the table: its heading, and the zones or a zone's fights under it; the wheel moves it
    page.head = CreateFrame("Frame", nil, page)
    page.head:SetSize(PAGE_W, HEAD_H)
    page.head.left = Label(page.head, GK.FADED, TEXT_FONT, 12)
    page.head.left:SetPoint("TOPLEFT", 4, -2)
    page.head.mid = Label(page.head, GK.FADED, TEXT_FONT, 12)
    page.head.mid:SetPoint("TOPRIGHT", -(4 + COUNT_W + 8), -2)
    page.head.mid:SetJustifyH("RIGHT")
    page.head.right = Label(page.head, GK.FADED, TEXT_FONT, 12)
    page.head.right:SetPoint("TOPRIGHT", -4, -2)
    page.head.right:SetJustifyH("RIGHT")
    page.head.rule = Rule(page.head)
    page.head.rule:SetPoint("BOTTOMLEFT")
    page.rows = {}
    for i = 1, 12 do page.rows[i] = NewRow(page, i) end
    page.offset = 0
    page:EnableMouseWheel(true)
    page:SetScript("OnMouseWheel", function(_, delta)
        page.offset = math.max(0, page.offset - delta)
        RenderPage()
    end)
    page.empty = Label(page, GK.FADED, TEXT_FONT, 13, PAGE_W - 8)
    page.note = Label(page, GK.FADED, TEXT_FONT, 12, PAGE_W)
    -- Public's in place of the range: it is this month's alone, and every count is the player's own (rules 6.2, 9.6)
    page.pubLine = Label(page, GK.FADED, TEXT_FONT, 12, PAGE_W)
    -- Guild's This month: when the round ends, beside it
    page.roundLine = Label(page, GK.FADED, TEXT_FONT, 12)
end

--- A row of the table: a zone with its outcome and count, or one fight with its stud and when it was.
local function FillRow(row, item, zones)
    row:Show()
    row:SetAlpha(1)
    row.zone, row.fight, row.who = nil, nil, nil
    row.rank:Hide()
    row.cv:Hide()
    HideBanner(row.bn)
    row.stripe:SetShown(row.i % 2 == 0)
    row.mark:Hide()
    row.name:ClearAllPoints()
    if zones then
        local c, t = item[1], item[2]
        row.zone = c.id
        row.stud:Hide()
        row.name:SetPoint("LEFT", 4, 0)
        row.name:SetWidth(PAGE_W - 8 - COUNT_W - 8 - RESULT_W - 6)
        GK.Ink(row.name, GK.INK, TEXT_FONT, 13)
        row.name:SetText(c.shown)
        row.result:SetText(OUTCOME[t.own])
        Tint(row.result, Text()[t.own], TEXT_FONT, 13)
        row.result:Show()
        GK.Ink(row.right, GK.INK, TEXT_FONT, 13)
        row.right:SetText(Heat() and HeatOf(t) or t.n)
        return
    end
    local f = item
    row.fight = f
    Cell(row.stud, (GK.Classic() and 3 or 0) + (f.k == "D" and 1 or (f.k == "A" and 2 or 0)))
    row.stud:SetAlpha(GK.WarOld(f) and OLD_ALPHA or 1)
    row.stud:Show()
    row.name:SetPoint("LEFT", 20, 0)
    row.name:SetWidth(PAGE_W - 20 - 4 - DATE_W - 6)
    GK.Ink(row.name, GK.ClassInk(f.c) or GK.INK, TEXT_FONT, 13)
    row.name:SetText(GK.Show(f.n))
    row.result:Hide()
    GK.Ink(row.right, GK.FADED, TEXT_FONT, 12)
    row.right:SetText(f.t and date("%d %b, %H:%M", f.t) or "")
end

--- A row of Guild's: a guildmate, ranked, their name on their banner and their count ({ who, n }, i its place). fold: a
--- folder of Most ground, open (true) or shut (false), its arrow first; nil in a zone's list. The guildmate whose ground
--- alone is lit has a gold line at the row's left, the rest fade.
local function FillGuildRow(row, item, i, fold)
    row:Show()
    row.zone, row.fight, row.who = nil, nil, item.who
    row.stud:Hide()
    row.result:Hide()
    row.name:SetText("")
    row.stripe:SetShown(fold == nil and row.i % 2 == 0)
    row.cv:SetShown(fold ~= nil)
    if fold ~= nil then      -- the profession and trainer lists' own arrow for a header
        row.cv:SetAtlas(fold and "Professions-recipe-header-collapse" or "Professions-recipe-header-expand", true)
    end
    row.rank:ClearAllPoints()
    row.rank:SetPoint("LEFT", fold ~= nil and RANK_X or 4, 0)
    row.rank:SetText(i .. ".")
    row.rank:Show()
    local x = fold ~= nil and FOLD_X or SW_X
    ShowBanner(row.bn, row, x, WhoName(item.who), WhoColour(item.who), PAGE_W - x - 4 - COUNT_W - 4)
    if fold ~= nil then
        GK.Ink(row.right, item.who == YOU and RGB255(Text().count) or GK.INK, TITLE_FONT, 16)
    else
        GK.Ink(row.right, GK.INK, TEXT_FONT, 13)
    end
    row.right:SetText(item.n)
    local on = S.focus == item.who
    row.mark:SetColorTexture(1, 0.82, 0, 1)
    row.mark:SetShown(on)
    row:SetAlpha((S.focus == nil or on) and 1 or 0.5)
end

--- Line i of an open folder: two of its zones side by side, each opening its zone on a click.
local function ZoneLine(i)
    local line = page.zlines[i]
    if line then return line end
    line = CreateFrame("Frame", nil, page)
    line:SetSize(PAGE_W, ZROW_H)
    line.cells = {}
    local w = (PAGE_W - FOLD_X - 4) / 2
    for k = 1, 2 do
        local c = CreateFrame("Button", nil, line)
        c:SetSize(w, ZROW_H)
        c:SetPoint("LEFT", FOLD_X + (k - 1) * w, 0)
        c.hl = c:CreateTexture(nil, "BORDER")
        c.hl:SetAllPoints()
        c.hl:Hide()
        c.fs = Label(c, GK.INK, TEXT_FONT, 12, w - 6)
        c.fs:SetWordWrap(false)
        c.fs:SetPoint("LEFT", 0, 0)
        c:SetScript("OnClick", function(self)
            if not self.zone then return end
            GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            Open(self.zone)
        end)
        c:SetScript("OnEnter", function(self)
            GK.Wash(self.hl, 0.1)
            self.hl:Show()
        end)
        c:SetScript("OnLeave", function(self) self.hl:Hide() end)
        line.cells[k] = c
    end
    page.zlines[i] = line
    return line
end

local function Ordinal(n)
    local tail = (n % 100 >= 11 and n % 100 <= 13) and "th" or ({ "st", "nd", "rd" })[n % 10] or "th"
    return n .. tail
end

--- The guildmates in a zone or on the whole map, most first: { { who, n }, ... }. A tie goes to whoever was first
--- (GK.WarGuild's own order), then by name.
local function Ranked(count, first)
    local list = {}
    for who, n in pairs(count) do list[#list + 1] = { who = who, n = n } end
    table.sort(list, function(p, q)
        if p.n ~= q.n then return p.n > q.n end
        local fp, fq = first and first[p.who] or 0, first and first[q.who] or 0
        if fp ~= fq then return fp < fq end
        if (p.who == YOU) ~= (q.who == YOU) then return p.who == YOU end
        return WhoName(p.who) < WhoName(q.who)
    end)
    return list
end

--- Guild's page under its range dropdown, from y: the whole map (your zones, Most ground, who holds each zone) or one
--- zone (who holds it, what it takes you, everyone's kills and assists there, who died there most).
local function RenderGuild(zone, y)
    page.score:Hide()
    for _, b in ipairs(page.tiles) do b:Hide() end
    page.gscore:SetShown(zone == nil)
    page.state:SetShown(zone ~= nil)
    page.ghead:SetShown(zone == nil)
    page.fband:Hide()
    for _, l in ipairs(page.zlines) do l:Hide() end
    local list
    if not zone then
        local held, n = {}, {}
        for id, t in pairs(GHOLD) do
            if t.own and byId[id] then
                n[t.own] = (n[t.own] or 0) + 1
                held[#held + 1] = { c = byId[id], who = t.own }
            end
        end
        local ground = Ranked(n)
        local g, rank = page.gscore, nil
        for i, e in ipairs(ground) do if e.who == YOU then rank = i end end
        g:ClearAllPoints()
        g:SetPoint("TOPLEFT", 0, y)
        g.big:SetText(n[YOU] or 0)
        g.sub:SetText("of " .. #HEX .. " zones are yours")
        -- under the count, the zone you are nearest to taking and what it takes, where a bar of everyone's share was
        -- ("den fargestripa ... er litt teit", the owner, 2026-12-22; the mockup's B). Of zones that take as many, the
        -- one nearest the zone you are in, then by name: early in the month most zones take one, and the first name in
        -- the book would be everyone's pick.
        local here = GK.WarSpot and GK.WarZoneOfMap and byId[GK.WarZoneOfMap((GK.WarSpot())) or 0]
        local easy
        for _, c in ipairs(HEX) do
            local t = GHOLD[c.id]
            if not (t and t.own == YOU) then
                local need = (t and t.own) and (t.by[t.own] or 0) - (t.by[YOU] or 0) + 1 or 1
                local d = here and (c.x - here.x) ^ 2 + (c.y - here.y) ^ 2 or 0
                if not easy or need < easy.need or need == easy.need
                    and (d < easy.d or d == easy.d and c.shown < easy.c.shown) then
                    easy = { c = c, need = need, d = d }
                end
            end
        end
        local rows = 0                               -- lines under the count
        for _, fs in ipairs({ g.easy, g.easyZone, g.need }) do fs:SetShown(easy ~= nil) end
        g.easyBtn:SetShown(easy ~= nil)
        if easy then
            g.easyZone:SetText(easy.c.shown)
            g.easyBtn.id = easy.c.id
            g.need:SetText(easy.need .. " more " .. (easy.need == 1 and "kill or assist" or "kills or assists"))
            rows = 2
        end
        -- your place, with ground; with none, the count says it
        g.chip:SetShown(rank ~= nil)
        if rank then
            g.chip:SetText("You are " .. Ordinal(rank) .. " of " .. #ground)
            g.chip:ClearAllPoints()
            g.chip:SetPoint("TOPLEFT", PAD, -(g.top + g.line * rows))
            rows = rows + 1
        end
        local h = math.max(SCORE_H, g.top + g.line * rows + 11)
        g:SetHeight(h)
        y = y - h - 9
        -- Most ground: a folder to each, yours open or the one picked, its zones two to a line under it, by name
        local open = S.focus or YOU
        local lines = {}
        for i, e in ipairs(ground) do
            lines[#lines + 1] = { who = e.who, n = e.n, rank = i }
            if e.who == open then
                local zs = {}
                for _, h in ipairs(held) do if h.who == e.who then zs[#zs + 1] = h.c end end
                table.sort(zs, function(p, q) return p.shown < q.shown end)
                for k = 1, #zs, 2 do lines[#lines + 1] = { a = zs[k], b = zs[k + 1], who = e.who } end
            end
        end
        page.ghead:ClearAllPoints()
        page.ghead:SetPoint("TOPLEFT", 0, y)
        page.ghead:SetShown(#ground > 0)
        page.head:Hide()
        local top = y - HEAD_H - 1
        local room = H + top - 34
        -- the wheel goes no further than where the last line still ends the page
        local most, used = 0, 0
        for k = #lines, 1, -1 do
            used = used + (lines[k].a and ZROW_H or ROW_H)
            if used > room then
                most = k
                break
            end
        end
        page.offset = Clamp(page.offset, 0, most)
        local at, nr, nz, bandTop, bandEnd = top, 0, 0, nil, nil
        for k = page.offset + 1, #lines do
            local l = lines[k]
            local h = l.a and ZROW_H or ROW_H
            if top - at + h > room then break end
            if l.a then
                nz = nz + 1
                local line = ZoneLine(nz)
                line:ClearAllPoints()
                line:SetPoint("TOPLEFT", 0, at)
                for j, c in ipairs(line.cells) do
                    local z = j == 1 and l.a or l.b
                    c.zone = z and z.id
                    c.fs:SetText(z and z.shown or "")
                    c:SetShown(z ~= nil)
                end
                line:Show()
            else
                nr = nr + 1
                local row = page.rows[nr] or NewRow(page, nr)
                page.rows[nr] = row
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", 0, at)
                FillGuildRow(row, l, l.rank, l.who == open)
            end
            if l.who == open then
                bandTop = bandTop or at
                bandEnd = at - h
            end
            at = at - h
        end
        for k = nr + 1, #page.rows do page.rows[k]:Hide() end
        for k = nz + 1, #page.zlines do page.zlines[k]:Hide() end
        page.fband:SetShown(bandTop ~= nil)
        if bandTop then
            page.fband:ClearAllPoints()
            page.fband:SetPoint("TOPLEFT", 0, bandTop)
            page.fband:SetHeight(bandTop - bandEnd)
            if GK.Classic() then
                page.fband:SetColorTexture(1, 0.82, 0, 0.08)
            else
                page.fband:SetColorTexture(186 / 255, 136 / 255, 44 / 255, 0.3)
            end
        end
        page.empty:ClearAllPoints()
        page.empty:SetPoint("TOPLEFT", 4, y - 4)
        page.empty:SetText(#held > 0 and "" or Public() and "Nobody holds a zone yet this month."
            or "Nobody in your guild holds a zone yet.")
        local fake
        if Public() then
            fake = GK.warFakePublic and "Made-up players, to show the map. Type /grudge debug warmap off to see the public "
                .. "board's."
        else
            fake = GK.warFakeGuild and "Made-up guildmates, to show the map. Type /grudge debug warmap off to see your guild's."
        end
        page.note:SetText(fake or (#ground > 0 and "Click a name to open their zones and light only their ground." or ""))
        page.note:ClearAllPoints()
        page.note:SetPoint("TOPLEFT", 0, at - 6)
        return
    else
        local state, t = page.state, GHOLD[zone.id]
        local own = t and t.own
        state:ClearAllPoints()
        state:SetPoint("TOPLEFT", 0, y)
        state.word:SetText(not own and "Not held" or (own == YOU and "Yours" or FirstName(own)))
        Tint(state.word, not own and BOX.faded or (own == YOU and BOX.mine or WhoColour(own)), TITLE_FONT, 26)
        state.score:SetText(own and ((own == YOU and "You hold it with " or "Holds it with ") .. HeldWith(t.by[own])) or "")
        state.score:SetShown(own ~= nil)
        local need = GuildNeed(t)
        state.need:SetText(need or "")
        state.need:SetShown(need ~= nil)
        state.need:ClearAllPoints()
        local h = 38
        if own then
            h = h + math.max(15, state.score:GetStringHeight())
            state.need:SetPoint("TOPLEFT", state.score, "BOTTOMLEFT", 0, -6)
        else
            state.need:SetPoint("TOPLEFT", PAD, -38)
        end
        if need then h = h + (own and 6 or 0) + math.max(15, state.need:GetStringHeight()) end
        h = h + PAD
        state:SetHeight(h)
        y = y - h - 9
        list = t and Ranked(t.by, t.first) or {}
        page.head.left:SetText("Kills and assists here")
        page.head.mid:SetText("")
        page.head.right:SetText("")
        page.empty:SetText(#list > 0 and "" or Public() and "Nobody has a kill or assist here this month."
            or "Nobody in your guild has a kill or assist here yet.")
        page.note:SetText(GraveLine(t) or "")
    end
    -- the table, its rows from the wheel's offset
    page.head:ClearAllPoints()
    page.head:SetPoint("TOPLEFT", 0, y)
    page.head:SetShown(#list > 0)
    local top = y - HEAD_H - 1
    page.empty:ClearAllPoints()
    page.empty:SetPoint("TOPLEFT", 4, y - 4)
    local rows = Clamp(math.floor((H + top - 34) / ROW_H), 0, #page.rows)
    page.offset = Clamp(page.offset, 0, math.max(0, #list - rows))
    local shown = 0
    for i, row in ipairs(page.rows) do
        local item = i <= rows and list[page.offset + i]
        if item then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, top - (i - 1) * ROW_H)
            FillGuildRow(row, item, page.offset + i)
            shown = i
        else
            row:Hide()
        end
    end
    page.note:ClearAllPoints()
    page.note:SetPoint("TOPLEFT", 0, top - shown * ROW_H - 6)
end

RenderPage = function()
    if not page then return end
    local zone = S.zone and byId[S.zone]
    local overview = zone == nil
    page.back:SetShown(not overview)
    page.title:ClearAllPoints()
    page.title:SetPoint("TOPLEFT", 0, overview and -2 or -18)
    page.title:SetText(zone and zone.shown or "Azeroth")
    page.beta:SetShown(overview)
    if overview then                    -- its border in the skin's ink, as the words are (GK.Ink); after the title's words
        local c = GK.FADED
        page.beta:SetBackdropBorderColor(c[1], c[2], c[3], 0.8)
        page.beta:SetSize(math.ceil(page.beta.fs:GetStringWidth() or 0) + 8, 16)
        local wide = (page.title.GetUnboundedStringWidth and page.title:GetUnboundedStringWidth())
            or page.title:GetStringWidth() or 0
        page.beta:ClearAllPoints()
        page.beta:SetPoint("LEFT", page.title, "LEFT", wide + 8, 0)
    end
    local y = overview and -34 or -50
    page.seg:ClearAllPoints()
    page.seg:SetPoint("TOPLEFT", 0, y)
    local views = PublicShown() and #VIEWS or #VIEWS - 1
    local bw = (PAGE_W - (views - 1) * SEG_GAP) / views
    for i, b in ipairs(page.seg.buttons) do
        b:SetShown(i <= views)
        b:SetSize(bw, SEG_H)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", (i - 1) * (bw + SEG_GAP), 0)
        local on = b.war == S.war
        local shade = on and 1 or 0.68                  -- the others: darker bronze, set back
        for _, piece in ipairs(b.pieces) do piece:SetVertexColor(shade, shade, shade, 1) end
        b.lit:SetShown(on)
        b.line:SetShown(on)
        b.words(b, on and BOX.mine or (b:IsMouseOver() and BOX.ink or BOX.faded))
    end
    y = y - SEG_H - 6
    page.modeDrop:SetShown(not Ground())
    page.rangeDrop:SetShown(not Public())
    page.pubLine:SetShown(Public())
    page.pubLine:ClearAllPoints()
    page.pubLine:SetPoint("TOPLEFT", 0, y - 2)
    for i, d in ipairs(Public() and {} or Ground() and { page.rangeDrop } or { page.modeDrop, page.rangeDrop }) do
        d:ClearAllPoints()
        d:SetPoint("TOPLEFT", (i - 1) * ((PAGE_W - 8) / 2 + 8), y)
        for _, m in ipairs(d.list) do if S[d.field] == m[1] then d:OverrideText(m[2]) end end
    end
    if Public() then
        page.pubLine:SetText(("This month, on your faction. Scores are self-reported. Round ends in %s."):format(RoundLeft()))
    end
    local month = Ground() and not Public() and S.range == "month"
    page.roundLine:SetShown(month)
    if month then
        page.roundLine:ClearAllPoints()
        page.roundLine:SetPoint("LEFT", page.rangeDrop, "RIGHT", 10, 0)
        page.roundLine:SetText("Ends in " .. RoundLeft())
    end
    y = y - 34
    if Ground() then
        RenderGuild(zone, y)
        for _, fs in ipairs(page.lit) do     -- a box's words keep their shadow on parchment too (GK.Ink drops it there)
            fs:SetShadowColor(0, 0, 0, 1)
            fs:SetShadowOffset(1, -1)
        end
        return
    end
    page.gscore:Hide()
    page.ghead:Hide()
    page.fband:Hide()
    for _, l in ipairs(page.zlines) do l:Hide() end
    for _, b in ipairs(page.tiles) do b:Show() end
    -- the counts, on the whole map or in the zone
    local k, d, a = 0, 0, 0
    for id, t in pairs(HOLD) do
        if not zone or id == zone.id then k, d, a = k + t.k, d + t.d, a + t.a end
    end
    page.score:SetShown(overview)
    page.state:SetShown(not overview)
    local box = overview and page.score or page.state
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", 0, y)
    local list, older = {}, 0
    if overview then
        local score, by = page.score, { mine = 0, even = 0, theirs = 0 }
        for _, t in pairs(HOLD) do by[t.own] = by[t.own] + 1 end
        score.big:SetText(by.mine)
        score.sub:SetText("of " .. #HEX .. " zones won")
        local x, full = 0, PAGE_W - 2 * PAD
        for _, m in ipairs(score.meter) do
            local w = full * by[m.own] / #HEX
            m:SetShown(w >= 1)
            if w >= 1 then
                m:ClearAllPoints()
                m:SetPoint("TOPLEFT", score.back, "TOPLEFT", x, 0)
                m:SetWidth(w)
                Colour(m, m.own)
            end
            x = x + w
        end
        for _, c in ipairs(score.chips) do
            Colour(c.sw, c.own)
            c.fs:SetText(OUTCOME[c.own] .. " " .. by[c.own])
        end
        y = y - SCORE_H - 9
        for id, t in pairs(HOLD) do list[#list + 1] = { byId[id], t } end
        table.sort(list, function(p, q)
            local np, nq = Heat() and HeatOf(p[2]) or p[2].n, Heat() and HeatOf(q[2]) or q[2].n
            return np > nq or (np == nq and p[1].shown < q[1].shown)
        end)
    else
        local state, t = page.state, HOLD[zone.id]
        state.word:SetText(t and OUTCOME[t.own] or "Not won yet")
        Tint(state.word, t and BOX[t.own] or BOX.faded, TITLE_FONT, 26)
        state.score:SetText(t and (KillsAssists(t.k + t.a) .. ", " .. Deaths(t.d)) or "")
        state.score:SetShown(t ~= nil)
        local need = NeedLine(t)
        state.need:SetText(need or "")
        state.need:SetShown(need ~= nil)
        state.need:ClearAllPoints()
        local h = 38
        if t then
            h = h + math.max(15, state.score:GetStringHeight())
            state.need:SetPoint("TOPLEFT", state.score, "BOTTOMLEFT", 0, -6)
        else
            state.need:SetPoint("TOPLEFT", PAD, -38)
        end
        if need then h = h + (t and 6 or 0) + math.max(15, state.need:GetStringHeight()) end
        h = h + PAD
        state:SetHeight(h)
        y = y - h - 9
        list = t and t.list or {}
        for _, f in ipairs(list) do if GK.WarOld(f) then older = older + 1 end end
    end
    for i, b in ipairs(page.tiles) do
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", (i - 1) * ((PAGE_W - 16) / 3 + 8), y)
        b.n:SetText(i == 1 and k or (i == 2 and d or a))
        Tint(b.n, BOX[b.kind], TITLE_FONT, 26)
    end
    y = y - TILE_H - 10
    -- the table's heading, and its rows from the wheel's offset, above the note
    page.head:ClearAllPoints()
    page.head:SetPoint("TOPLEFT", 0, y)
    page.head.left:SetText(overview and "Zone" or "Who")
    page.head.mid:SetText(overview and "Result" or "")
    page.head.right:SetText(overview and COUNT_HEAD[S.mode] or "When")
    page.head:SetShown(#list > 0)
    local top = y - HEAD_H - 1
    page.empty:ClearAllPoints()
    page.empty:SetPoint("TOPLEFT", 4, y - 4)
    page.empty:SetText(#list == 0 and (overview and "No fights yet." or "No fights here yet.") or "")
    local note = GK.warFake and 1 or (older > 0 and 2 or 0)
    local rows = Clamp(math.floor((H + top - (note > 0 and 34 or 4)) / ROW_H), 0, #page.rows)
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
    page.note:SetPoint("TOPLEFT", 0, top - shown * ROW_H - 6)
    for _, fs in ipairs(page.lit) do     -- a box's words keep their shadow on parchment too (GK.Ink drops it there)
        fs:SetShadowColor(0, 0, 0, 1)
        fs:SetShadowOffset(1, -1)
    end
    if note == 1 then
        page.note:SetText("Made-up fights, to show the map. Type /grudge debug warmap off to see your own.")
    elseif note == 2 then
        page.note:SetText((older == 1 and "1 fight from before the War Map has" or older .. " fights from before the War Map have")
            .. " no mark here. The game only kept the zone.")
    else
        page.note:SetText("")
    end
end

-- ---------------------------------------------------------------------------
-- The body, built the first time the tab is up
-- ---------------------------------------------------------------------------
-- The line between the map and the page: Forever's own divider, the one between the old talent trees' columns
-- (legacy-tree-frame-divider-vertical-c60 in build 71346: a bronze bar 12 x 453 with a flared cap at each end, 5 rows
-- each). The caps kept as drawn, the middle stretched; a ruled line where the game has no such atlas.
local DIV_ATLAS, DIV_CAP = "legacy-tree-frame-divider-vertical-c60", 5

local function Divider(f)
    local ok, info = pcall(C_Texture.GetAtlasInfo, DIV_ATLAS)
    local file = ok and type(info) == "table" and (info.file or info.filename)
    if not (file and (info.height or 0) > 2 * DIV_CAP) then
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetPoint("TOP")
        t:SetPoint("BOTTOM")
        t:SetWidth(1)
        GK.Paint(t, "rule")
        return { t }
    end
    local l, r, top, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local cap = (b - top) * DIV_CAP / info.height
    local pieces = {}
    for i, v in ipairs({ { top, top + cap }, { top + cap, b - cap }, { b - cap, b } }) do
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetTexture(file)
        t:SetTexCoord(l, r, v[1], v[2])
        pieces[i] = t
    end
    pieces[1]:SetPoint("TOPLEFT")
    pieces[1]:SetPoint("TOPRIGHT")
    pieces[1]:SetHeight(DIV_CAP)
    pieces[3]:SetPoint("BOTTOMLEFT")
    pieces[3]:SetPoint("BOTTOMRIGHT")
    pieces[3]:SetHeight(DIV_CAP)
    pieces[2]:SetPoint("TOPLEFT", pieces[1], "BOTTOMLEFT")
    pieces[2]:SetPoint("BOTTOMRIGHT", pieces[3], "TOPRIGHT")
    return pieces
end

-- The map's buttons, at its top right: zoom in and out, the whole map, and the background. The mockup's, which the owner
-- asked for without knowing yet what each does (2026-12-17), so each says it on the mouse.
local BUTTON, BUTTON_GAP, BUTTON_GLYPH = 24, 4, 18
local MAP_BGS = { { "auto", "Match theme" }, { "chart", "Sea chart" }, { "table", "War table" } }

local function MapButton(glyph, tip, onClick)
    local b = CreateFrame("Button", nil, body)
    b:SetSize(BUTTON, BUTTON)
    b.pieces = Nine(b)
    b.glyph = b:CreateTexture(nil, "ARTWORK")
    local i = GLYPH[glyph]
    if i then
        b.glyph:SetTexture(UI_TEX)
        b.glyph:SetTexCoord(0.5 + 0.25 * (i % 2), 0.75 + 0.25 * (i % 2), 0.5 * math.floor(i / 2),
            0.5 + 0.5 * math.floor(i / 2))
    else                                            -- the help's question mark, in a file of its own
        b.glyph:SetTexture(Help.TEX)
        b.glyph:SetTexCoord(0, 0.5, 0, 1)
    end
    b.glyph:SetSize(BUTTON_GLYPH, BUTTON_GLYPH)
    b.glyph:SetPoint("CENTER")
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetPoint("TOPLEFT", 2, -2)
    b.hl:SetPoint("BOTTOMRIGHT", -2, 2)
    b.hl:SetColorTexture(1, 0.86, 0.59, 0.12)
    b.tip = tip
    b:SetScript("OnMouseDown", function(self) self.glyph:SetPoint("CENTER", 1, -1) end)
    b:SetScript("OnMouseUp", function(self) self.glyph:SetPoint("CENTER", 0, 0) end)
    b:SetScript("OnClick", function(self)
        GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
        onClick(self)
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(self.tip[1], 1, 1, 1)
        if self.tip[2] then GameTooltip:AddLine(self.tip[2], nil, nil, nil, true) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

--- The map's menu: the zones' art and the background, the game's own menu, a radio row each, that shuts when one is
--- picked.
local function MapMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then return end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle("Zone art")
        for _, m in ipairs(ZONE_ARTS) do
            root:CreateRadio(m[2], function() return ArtPick() == m[1] end, function()
                GK.db.warMapArt = m[1] ~= "map" and m[1] or nil
                Draw()
            end)
        end
        root:CreateDivider()
        root:CreateTitle("Background")
        for _, m in ipairs(MAP_BGS) do
            root:CreateRadio(m[2], function() return (GK.db.warMapBg or "auto") == m[1] end, function()
                GK.db.warMapBg = m[1] ~= "auto" and m[1] or nil
                Draw()
            end)
        end
    end)
end

-- ---------------------------------------------------------------------------
-- Help: what the War Map is, the first time it opens and from the ? button. C of three: a card that says what it is,
-- three numbered lines, and the same numbers on the window ("first time opening war map burde ha en popup som
-- forklarer hva det er osv. og så er det en knapp ved zoom og settings osv som er en "help" som kan åpne informasjonen
-- igjen", then "bygg C, men pass på språket", the owner, 2026-12-18; art/lab/pvpmap/helppage.html).
-- ---------------------------------------------------------------------------
-- One table, not a local each: this file is at Lua 5.1's 200 locals. Help.TEX is set beside UI_TEX, for MapButton.
Help.W, Help.PAD, Help.DISC = 470, 18, 22       -- the card's width and margin, a number's disc
-- The first time a session the help comes in as one, faded in once its art is in, never a piece at a time: the dark,
-- then the card, then its words ("først hele framen med dark filter layer over, men ikke noten, så kommer noten men
-- uten text, så kommer teksten", the owner, 2026-12-18). Not measured: whether the game ever says our art is loaded,
-- so it waits no longer than WAIT.
Help.WAIT, Help.FADE = 0.6, 0.2

--- The card's words: its title and first line, a lead and its line for each number, and the line at its foot. Public
--- is named only where its tab is there.
function Help.Words()
    local pub = PublicShown()
    return "War Map",
        "Azeroth fills in as you fight. Every kill, assist and death counts in the zone where it happened. Click a zone to "
            .. "see its fights.",
        {
            { pub and "Mine, Guild and Public" or "Mine and Guild",
              pub and "Switch between your own zones, your guild's and your whole faction's."
                  or "Switch between your own zones and your guild's." },
            { "Holding a zone",
              "In Mine, you win a zone when your kills and assists there beat your deaths. "
                  .. (pub and "In Guild and Public, whoever has the most kills and assists there holds it."
                      or "In Guild, the guildmate with the most kills and assists there holds it.") },
            { "Buttons", "Zoom in and out, show all of Azeroth, open Map settings, or open this help again." },
        },
        "This month starts over on the 1st. All time keeps every fight."
end

--- A gold disc with a number on it, on the help's own frame.
function Help.Disc(parent, n)
    local d = parent:CreateTexture(nil, "OVERLAY", nil, 1)
    d:SetTexture(Help.TEX)
    d:SetTexCoord(0.5, 1, 0, 1)
    d:SetSize(Help.DISC, Help.DISC)
    d.num = parent:CreateFontString(nil, "OVERLAY")
    d.num:SetDrawLayer("OVERLAY", 2)                 -- over its disc (a font string takes no sublevel when made)
    d.num:SetFont(TEXT_FONT, 13, "")
    d.num:SetTextColor(0.16, 0.09, 0, 1)
    d.num:SetPoint("CENTER", d, "CENTER", 0, 0)
    d.num:SetText(n)
    return d
end

--- The card in the skin: the plain parchment, or the frame's own bronze panel in Classic.
function Help.Skin()
    local bg = Help.frame.card.bg
    if GK.Classic() then
        bg:SetAtlas("heavybronze-frame-background")
        bg:SetVertexColor(1, 1, 1)
    else
        bg:SetTexture(MEDIA .. "sheet_single")
        bg:SetTexCoord(0, 1, 0, 1)
        if GK.Tone then GK.Tone(bg) end
    end
end

function Help.Build()
    local win = body:GetParent()
    -- over the map and the page, darkening both; a click on the dark closes it, and the wheel zooms nothing under it
    local h = CreateFrame("Frame", "GrudgekeeperWarMapHelp", win)
    h:SetPoint("TOPLEFT", map, "TOPLEFT")
    h:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, -OUT_FOOT)   -- out to the frame's edge as it shows (Help.Fill)
    h:EnableMouse(true)
    h:EnableMouseWheel(true)
    h:SetScript("OnMouseWheel", function() end)
    h:SetScript("OnMouseDown", function(self) self:Hide() end)
    h.dim = h:CreateTexture(nil, "BACKGROUND")
    h.dim:SetAllPoints()
    h.dim:SetColorTexture(0.04, 0.02, 0.01, 0.55)
    local card = CreateFrame("Frame", nil, h, "BackdropTemplate")
    card:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    card:SetWidth(Help.W)
    card:SetPoint("CENTER", map, "CENTER", 0, 0)
    card:EnableMouse(true)                          -- a click on the card keeps it
    card.bg = card:CreateTexture(nil, "BACKGROUND", nil, -8)
    card.bg:SetPoint("TOPLEFT", 4, -4)
    card.bg:SetPoint("BOTTOMRIGHT", -4, 4)
    card.title = card:CreateFontString(nil, "OVERLAY")
    card.title:SetJustifyH("LEFT")
    card.intro = card:CreateFontString(nil, "OVERLAY")
    card.intro:SetJustifyH("LEFT")
    card.intro:SetWidth(Help.W - 2 * Help.PAD)
    card.rows = {}
    for i = 1, 3 do
        local r = {}
        r.rule = card:CreateTexture(nil, "ARTWORK")
        r.rule:SetHeight(1)
        r.disc = Help.Disc(card, i)
        r.lead = card:CreateFontString(nil, "OVERLAY")
        r.lead:SetJustifyH("LEFT")
        r.text = card:CreateFontString(nil, "OVERLAY")
        r.text:SetJustifyH("LEFT")
        r.text:SetWidth(Help.W - 2 * Help.PAD - Help.DISC - 10)
        card.rows[i] = r
    end
    card.foot = card:CreateFontString(nil, "OVERLAY")
    card.foot:SetJustifyH("LEFT")
    card.close = GK.FrameButton(card, "Close", 96, function() h:Hide() end)
    card.close:SetPoint("BOTTOMRIGHT", -14, 12)
    h.card = card
    -- the same numbers on the window: by Mine | Guild | Public, by the score's box, by the buttons
    h.nums = { Help.Disc(h, 1), Help.Disc(h, 2), Help.Disc(h, 3) }
    -- the ? button stays lit over the dark, ringed in gold, so the help's way back is seen
    h.ring = CreateFrame("Frame", nil, h, "BackdropTemplate")
    h.ring:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
    h.ring:SetBackdropBorderColor(1, 0.82, 0, 1)
    h:SetScript("OnHide", function(self)
        self:SetScript("OnUpdate", nil)              -- shut while it fades in: whole when it next shows
        self:SetAlpha(1)
        Help.from = nil
        local b = map.buttons.help
        if self.level then b:SetFrameLevel(self.level) end
        self.level = nil
        if Rise.held then                            -- the very first time: the help shut, and the zones rise (Rise)
            Rise.held, Rise.hold = nil, nil
            Rise.Stop()                              -- (their art had all the while the help was up to come in)
            if map:IsVisible() and map.hex:IsShown() then
                Draw()                               -- still fresh, no longer held: they rise
            else
                Rise.played = nil                    -- shut with the window: they rise when it next opens
            end
        end
    end)
    h:Hide()
    if LIB.RegisterPopup then LIB.RegisterPopup(h) else tinsert(UISpecialFrames, "GrudgekeeperWarMapHelp") end
    body:HookScript("OnHide", function() h:Hide() end)
    Help.frame = h
    Help.Skin()                                     -- its art asked for now, while the War Map is still being laid
    GK.OnLook(function() if Help.frame:IsShown() then Help.Skin() end end)
end

--- Write the card's words and lay it out, and set the window's numbers where their things are.
function Help.Fill()
    local card = Help.frame.card
    local title, intro, rows, foot = Help.Words()
    Help.Skin()
    GK.Ink(card.title, GK.INK, TITLE_FONT, 24)
    card.title:SetText(title)
    card.title:ClearAllPoints()
    card.title:SetPoint("TOPLEFT", Help.PAD, -16)
    local y = 16 + (card.title:GetStringHeight() or 24) + 4
    GK.Ink(card.intro, GK.FADED, TEXT_FONT, 13)
    card.intro:SetText(intro)
    card.intro:ClearAllPoints()
    card.intro:SetPoint("TOPLEFT", Help.PAD, -y)
    y = y + (card.intro:GetStringHeight() or 13) + 10
    for i, r in ipairs(card.rows) do
        GK.Paint(r.rule, "rule")
        r.rule:ClearAllPoints()
        r.rule:SetPoint("TOPLEFT", Help.PAD, -y)
        r.rule:SetWidth(Help.W - 2 * Help.PAD)
        y = y + 8
        r.disc:ClearAllPoints()
        r.disc:SetPoint("TOPLEFT", Help.PAD, -y)
        GK.Ink(r.lead, GK.BLOOD, TEXT_FONT, 13)
        r.lead:SetText(rows[i][1])
        r.lead:ClearAllPoints()
        r.lead:SetPoint("TOPLEFT", Help.PAD + Help.DISC + 10, -y)
        GK.Ink(r.text, GK.INK, TEXT_FONT, 12)
        r.text:SetText(rows[i][2])
        r.text:ClearAllPoints()
        r.text:SetPoint("TOPLEFT", r.lead, "BOTTOMLEFT", 0, -2)
        y = y + math.max(Help.DISC, (r.lead:GetStringHeight() or 13) + 2 + (r.text:GetStringHeight() or 12)) + 8
    end
    GK.Ink(card.foot, GK.FADED, TEXT_FONT, 11)
    card.foot:SetText(foot)
    card.foot:ClearAllPoints()
    card.foot:SetPoint("BOTTOMLEFT", Help.PAD, 18)
    card:SetHeight(y + 8 + 22 + 12)
    -- the dark out to the frame's edge on the right, as it starts at the frame's edge on the left (the map's box): the
    -- page stops short of it ("du kan se at dark overlay ikke fyller alt heller", the owner, 2026-12-18)
    local wr, br = body:GetParent():GetRight(), body:GetRight()
    local dx = (type(wr) == "number" and type(br) == "number") and math.max(0, wr - br - OUT_X) or 0
    Help.frame:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", dx, -OUT_FOOT)
    -- the window's numbers
    local B, n = map.buttons, Help.frame.nums
    n[1]:ClearAllPoints()
    n[1]:SetPoint("RIGHT", page.seg, "LEFT", 8, 0)
    local box = page.gscore:IsShown() and page.gscore or page.score
    n[2]:ClearAllPoints()
    n[2]:SetPoint("RIGHT", box, "LEFT", 8, 0)
    n[3]:ClearAllPoints()
    n[3]:SetPoint("RIGHT", B.zoomIn, "LEFT", -3, 0)
    Help.frame.ring:ClearAllPoints()
    Help.frame.ring:SetPoint("TOPLEFT", B.help, "TOPLEFT", -3, 3)
    Help.frame.ring:SetPoint("BOTTOMRIGHT", B.help, "BOTTOMRIGHT", 3, -3)
end

--- Show the help over the War Map (the first time it opens, and from the ? button). It is seen from then on.
function Help.Show()
    if not Help.frame then Help.Build() end
    Help.Fill()
    local h, first = Help.frame, not Help.shown
    Help.shown = true
    h:SetAlpha(first and 0 or 1)                    -- the first time a session: unseen till it is in (Help.Tick)
    h:Show()
    if first then
        Help.since, Help.frames, Help.from = GetTime(), 0, nil
        h:SetScript("OnUpdate", Help.Tick)
    end
    Help.frame:SetFrameLevel(map:GetFrameLevel() + 10)
    local b = map.buttons.help
    Help.frame.level = Help.frame.level or b:GetFrameLevel()
    b:SetFrameLevel(Help.frame:GetFrameLevel() + 3)
    GK.db.warHelpSeen = true
end

--- Whether the card's art is in: its parchment or bronze, and the numbers' disc.
function Help.Ready()
    for _, t in ipairs({ Help.frame.card.bg, Help.frame.nums[1] }) do
        if t and t.IsObjectLoaded and not t:IsObjectLoaded() then return false end
    end
    return true
end

--- A frame at a time while the help comes in: unseen till its art is in and two frames are drawn (or WAIT is up),
--- then faded in, all of it at once.
function Help.Tick(self)
    local now = GetTime()
    if not Help.from then
        Help.frames = Help.frames + 1
        local waited = now - Help.since
        if waited < Help.WAIT and not (Help.frames >= 2 and waited >= 0.1 and Help.Ready()) then return end
        Help.from = now
    end
    local p = math.min(1, (now - Help.from) / Help.FADE)
    self:SetAlpha(p)
    if p >= 1 then
        self:SetScript("OnUpdate", nil)
        Help.from = nil
    end
end

function Help.Toggle()
    if Help.frame and Help.frame:IsShown() then Help.frame:Hide() else Help.Show() end
end

local function BuildButtons()
    local B = {}
    B.zoomIn = MapButton("plus", { "Zoom in", "The mouse wheel zooms too." }, function() ZoomAt(W / 2, H / 2, 1.5) end)
    B.zoomOut = MapButton("minus", { "Zoom out" }, function() ZoomAt(W / 2, H / 2, 1 / 1.5) end)
    B.home = MapButton("home", { "Show all of Azeroth" }, function()
        if InZone() then
            Open(nil)
        else
            hcam.k = hcam.k0
            KeepIn()
            Draw()
        end
    end)
    B.gear = MapButton("gear", { "Map settings", "Pick the zones' art and the background." }, MapMenu)
    B.help = MapButton("help", { "Help", "Explains what the War Map shows and how it works." }, Help.Toggle)
    local prev
    for _, b in ipairs({ B.zoomIn, B.zoomOut, B.home, B.gear, B.help }) do
        if prev then b:SetPoint("TOP", prev, "BOTTOM", 0, -BUTTON_GAP)
        else b:SetPoint("TOPRIGHT", map, "TOPRIGHT", -9, -(OUT_TOP + 4)) end
        prev = b
    end
    map.buttons = B
end

local function Build(frame)
    body = frame
    local bw, bh = GK.LedgerBodySize()
    W, H, PAGE_W = OUT_X + DIV_X, OUT_TOP + bh + OUT_FOOT, bw - MAP_W - GAP
    for _, z in ipairs(GK.WarHex.zones) do
        local c = { id = z[1], name = z[2], cont = z[3], x = z[4], y = z[5], nr = z[6], box = { z[7], z[8], z[9], z[10] },
            atlas = { z[11], z[12], z[13], z[14] }, cells = z[15], w1 = z[16] or 0, x2 = z[17] or z[4],
            y2 = z[18] or z[5], w2 = z[19] or 0, nameless = z[20] }
        -- its cells' box, which the game's art covers (BoxOn)
        local r, x0, y0, x1, y1 = GK.WarHex.r, math.huge, math.huge, -math.huge, -math.huge
        for i = 1, #c.cells, 2 do
            x0, y0 = math.min(x0, c.cells[i] - r), math.min(y0, c.cells[i + 1] - r * S3 / 2)
            x1, y1 = math.max(x1, c.cells[i] + r), math.max(y1, c.cells[i + 1] + r * S3 / 2)
        end
        c.cb = { x0, y0, x1 - x0, y1 - y0 }
        local info = MapInfo(c.id)
        c.shown = info and info.name or c.name           -- in the game's own language
        c.two = TwoLines(c.shown)
        HEX[#HEX + 1] = c
        byId[c.id] = c
    end
    Edges()
    -- the map, clipped to its box: the background, and over it the honeycomb or a zone's own map. Its level is the
    -- window's own +1, its honeycomb and zone +2: over the window's sheet, under the frame's edge, raised to +3 over a
    -- body (Window.lua's Layout). It hangs from the window, not from the body (at +3), shown with it: a frame set
    -- under its parent's level is lifted over it again when the window is raised, which put the map over the frame's
    -- edge in the game (the owner's screenshot, 2026-12-17). A frame is made a level over its parent, so the window's +1.
    local win = body:GetParent()
    map = CreateFrame("Frame", nil, win)
    map:SetShown(body:IsShown())
    body:HookScript("OnShow", function() map:Show() end)
    body:HookScript("OnHide", function() map:Hide() end)
    map:SetPoint("TOPLEFT", body, "TOPLEFT", -OUT_X, OUT_TOP)
    map:SetSize(W, H)
    map:SetClipsChildren(true)
    map.bg = map:CreateTexture(nil, "BACKGROUND", nil, 0)
    map.hex = CreateFrame("Frame", nil, map)
    map.hex:SetAllPoints()
    map.hex:SetScript("OnHide", function() Rise.Stop() end)      -- a zone's own map up, or the window shut
    map.zone = CreateFrame("Frame", nil, map)
    map.zone:SetAllPoints()
    map.zone:Hide()
    map.zone:SetScript("OnHide", function(self)     -- a zone left mid-landing: nothing left running
        entry = nil
        self:SetScript("OnUpdate", nil)
    end)
    map.hovMark = map.zone:CreateTexture(nil, "OVERLAY", nil, 2)
    map.hovMark:SetTexture(MEDIA .. "warmap_marks")
    Cell(map.hovMark, 6)
    map.hovMark:Hide()
    for _, e in ipairs(GK.WarHex.coast) do
        COAST[#COAST + 1] = { e = e, wide = map.hex:CreateLine(nil, "BACKGROUND", nil, 2),
            ink = map.hex:CreateLine(nil, "BACKGROUND", nil, 3) }
    end
    for _, c in ipairs(HEX) do NewCell(c) end
    -- the line to the page, over the map's edge, its caps on the title bar's foot and the frame's
    local div = CreateFrame("Frame", nil, body)
    div:SetPoint("TOP", body, "TOPLEFT", DIV_X, DIV_TOP)
    div:SetPoint("BOTTOM", body, "BOTTOMLEFT", DIV_X, -DIV_FOOT)
    div:SetWidth(DIV_W)
    div.pieces = Divider(div)
    map.divider = div
    map.empty = Label(map.hex, GK.INK, TITLE_FONT, 18, W - 120)
    map.empty:SetPoint("TOP", map, "TOP", 0, -22)
    map.empty:SetJustifyH("CENTER")
    map.empty:SetText("Your War Map is empty")
    map.emptySmall = Label(map.hex, GK.FADED, TEXT_FONT, 12, W - 120)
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
        if was and not was.moved and not InZone() then   -- on a zone's own map a click opens nothing
            local c = ZoneAt(Cursor())
            GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            Open(c and c.id or nil)
        end
    end)
    map:SetScript("OnHide", function(self)
        drag = nil
        self:SetScript("OnUpdate", nil)
        Rise.Stop()
    end)
    -- the hover follows the mouse while it is over the map: a timer, not an OnUpdate left running
    local ticker
    local function Hover()
        if not (map:IsVisible() and map:IsMouseOver()) then
            if ticker then ticker:Cancel() end
            ticker = nil
            if S.hov or S.mark then
                S.hov, S.mark = nil, nil
                Draw()
            end
            GameTooltip:Hide()
            return
        end
        if drag and drag.moved then return end
        if Help.frame and Help.frame:IsShown() then      -- under the help's card: no zone's tooltip over it
            if S.hov or S.mark then
                S.hov, S.mark = nil, nil
                Draw()
                GameTooltip:Hide()
            end
            return
        end
        if InZone() then                         -- on a zone's own map: the fight under the mouse
            local mk = MarkAt(Cursor())
            local f = mk and mk.f
            if f ~= S.mark then
                S.mark = f
                PlaceMarks()
                MarkTip(f)
            end
            return
        end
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
    BuildButtons()
    BuildPage()
    -- what tools/smoke_grudgekeeper.py reads: the frames, the zones, the zone's own map that is up and its marks
    GK.warMapFrames = { map = map, page = page, cells = HEX, sheet = function() return sheet end, marks = marks,
        regions = regionLines, banners = banners, help = function() return Help.frame end, helps = Help,
        rise = Rise }
end

-- the tab, beside News (before You, which starts the friendly side)
GK.AddLedgerPage({
    name = "War Map",
    before = "You",
    icon = "Interface\\Icons\\INV_Misc_Map_01",
    body = function(frame)
        if not body then Build(frame) end
        -- once a session the zones rise (Rise). The very first time the empty map stands behind the help's card, and
        -- they rise as it closes (this runs more than once as the War Map opens). Every later open: the map whole at once
        local held
        Rise.since = GetTime()
        if not Rise.played then
            Rise.played, Rise.fresh = true, true
            if not GK.db.warHelpSeen then
                held, Rise.hold = true, true
            end
        end
        Again()
        if not GK.db.warHelpSeen then Help.Show() end      -- the first time: what the War Map is
        -- held only once its card is up: as the card is built it hides once, and that is not the player shutting it
        if held then Rise.held = true end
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

-- a guildmate's fight, or what they said of their ground (Guild.lua): only Guild shows it
LIB.Listen("GK_WAR_GUILD", function()
    if body and body:IsShown() and S.war == "guild" then Again() end
end)

-- a count said on the public board (PublicWar.lua): only Public shows it
LIB.Listen("GK_WAR_PUBLIC", function()
    if body and body:IsShown() and Public() then Again() end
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
