-- Grudgekeeper - the window (/grudge, the minimap button): the Grudgekeeper's ledger, a sheet of parchment
-- in the game's own frame (SettingsFrameTemplate, which Forever draws in bronze), as Guildhall's window is.
--   The game's tabs under the frame, one per page of GK.LedgerPages: Kill orders, Leaderboard (with the
--   News), Death Note, Grudges and You, then a step apart Karma (NotesUI.lua adds it, with Shame and Kudos
--   as its views).
--   On the left that page's table; on the right the row you clicked - an enemy's wanted poster, a
--   guildie's record (Profile.lua writes both, for here and the Inspect tab). Whatever opens a player's
--   card from outside the book opens it here (GK.ShowInLedger).
-- The red arrow beside the X (the spells panel's) folds it to one page: the table, and a click on a row
-- turns that page to the row, with Back to return. GK.db.ledgerFolded keeps the choice.
-- Nothing here ever opens by itself: this is where you come to look.
-- It was an open book until 2026-11-06 ("for mye problemer med custom design med boka", the owner): the
-- book's art had no place for the game's X, tabs or buttons, and everything laid on it looked stuck on.
-- The art: Media/sheet_wide and sheet_single (the parchment), rank_1..3 (the top three's seals),
-- portrait_ring.
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")      -- names by themselves (Core.lua, GK.Lib)

local MEDIA = "Interface\\AddOns\\Grudgekeeper\\Media\\"
local TITLE_FONT = "Fonts\\MORPHEUS.ttf"
local TEXT_FONT = "Fonts\\FRIZQT__.TTF"

-- The skin's colours and drawing (Core.lua): the same tables every skinned window holds, so a switch of
-- skin redraws all of them.
local INK, FADED, BLOOD = GK.INK, GK.FADED, GK.BLOOD
-- A grudge's score (FillRow): you leading in a dark olive, they in blood, a tie in ink, the other number
-- and the dash in the page's faded ink. As hex for the |c codes inside one string, made at each fill: a
-- skin switch changes the colours in place. A paler brown, "9a8462", left "1 - 0" "nesten usynlig" (the
-- owner, 2026-11-07).
local LEAD_YOU = { 0.31, 0.37, 0.07 }
local function Hex(c)
    local function B(v) return math.floor(v * 255 + 0.5) end
    return ("%02x%02x%02x"):format(B(c[1]), B(c[2]), B(c[3]))
end
local Ink, Paint, Wash = GK.Ink, GK.Paint, GK.Wash

-- The window, in UI units. A page is the list or the card; open, two pages side by side, folded one.
-- Laid out as Guildhall's window is: the sheet where the template's backdrop goes (7,-18 to -3,3), the
-- pages clear of the frame's edges and under its title bar. The pages kept the book's size, so what is
-- written on them sits as it did.
local PAGE_W, PAGE_H = 368, 496
local FX, FY, FGAP, FB = 20, 34, 16, 14
local OPEN = { W = 2 * FX + 2 * PAGE_W + FGAP, H = FY + PAGE_H + FB, x = FX, y = FY }    -- 792 x 544
OPEN.x2 = FX + PAGE_W + FGAP                         -- where the right-hand page starts
local FOLDED = { W = 2 * FX + PAGE_W, H = OPEN.H, x = FX, y = FY, x2 = FX }               -- 408 x 544
-- A page with a body of its own (def.body, the War Map): one body over both pages, wider than the book, never folded.
-- Its body is BODY_W x PAGE_H, at FX, FY (GK.LedgerBodySize).
local BODY_W = 968
local WIDE = { W = 2 * FX + BODY_W, H = OPEN.H, x = FX, y = FY, x2 = FX }                       -- 1008 x 544
function GK.LedgerBodySize() return BODY_W, PAGE_H end
-- Rows of 38 with a faint stripe on every other one, as previewed (2026-11-06): 32 with a ruled line under
-- each read as a column of text. Nine fit between the headings and the page arrows at the foot; a page with no
-- heading row has room for ten (ListFrame).
local ROW_H, ROWS = 38, 9
local FACE = 30                                      -- a row's portrait; 26 blended into the page
-- Where a row's name starts: after its face, and on the leaderboard after its rank as well. Every page
-- kept the rank's room until 2026-11-07, which pushed their rows far to the right ("radene er skjøvet
-- veldig til høyre", the owner); the name's heading, at 48, now stands over the name.
local NAME_X, NAME_X_RANKED = 44, 74
local EMPTY_X = NAME_X + 4                           -- an empty list's words, where a row's name would start (EmptyLedger)
-- How far left of a row its tooltip stands: past the window's own edge, which is the list's 20 (FX) and the
-- row's 4 in from it, and a little more.
local TIP_GAP = 28
local LIST_TOP = 96                                  -- the first row, down from the page's top
local TAB_INK_Y, TAB_INK_GAP = 40, 16                -- the ink tabs under the title: how far down, and apart
-- The search box at the tabs' right end (#75): the owner's pick A of three (2026-12-07), then "gjør søkefeltet mer tydelig
-- enn det du viste der" - a ruled box, not a word on the paper. SEARCH_W wide where the tabs leave the room, and not
-- shown under SEARCH_MIN.
local SEARCH_W, SEARCH_MIN, SEARCH_H = 132, 80, 20
local PICKER_W = 150                                -- Grudges' character box, bottom left: room for All my characters
-- The foot of a list: its rows stop over the page arrows (page.count, 16 up, the arrows round it), all that
-- stands there since Letters and Settings went to the title bar (2026-11-18). A page fits as many rows as reach
-- it. Until 2026-11-20 only the kill orders page had a tenth, by the foot the buttons had kept, and Grudges and
-- You ended with a row's room empty ("det er plass til en linje til at least? ... det er veldig tomt nederst",
-- the owner).
local LIST_FOOT = PAGE_H - 34
local MAX_ROWS = math.floor((LIST_FOOT - (LIST_TOP - 46)) / ROW_H)    -- the most any page fits: no line, no headings
-- the right-hand column stops short of the row's end: folded, room for the » that says a click turns
-- the page (they ran into each other in the preview)
local COL1, COL2, COL_WIDE, COL_RIGHT = 232, 266, 196, PAGE_W - 36
-- A word under the first count (Grudges' "2 days ago" under how often they killed us): the count
-- stands C1_LIFT higher, the word C1_UNDER under the row's middle, as a grudge's "owed 3" under its
-- score. The line under the name stops C1_UNDER_W short of the column's middle: half of "38 days ago" in
-- that type and a gap. Worked out from the type's size, not measured in the game.
local C1_LIFT, C1_UNDER, C1_UNDER_W = 5, 10, 36
local SCORE_X = COL_RIGHT - 34                       -- the middle of a grudge's score ("0 - 1")
-- The leaderboard's three counts, K, D and A, a little closer than COL1 and COL2: at 34 apart the third
-- left a four-figure score no room. The name keeps 116, and a longer one steps down a size first.
local BOARD_K, BOARD_D, BOARD_A = 210, 240, 270
-- Heading buttons a page has: the leaderboard's six (#, Name, K, D, A, Points). Five there were, and the A
-- column pushed Points off the end - its heading went missing (2026-11-12).
local HEADS = 6
-- How far a list runs: its first LIST_MAX rows, about three pages. A list ran to every row the store holds - 200 on Most wanted, 500 on the
-- leaderboard: "vi kan ikke ha evig pages heller. på most wanted og alt mulig" (the owner, 2026-11-10).
-- Only the pages stop: the store keeps what it kept, and posters, tooltips and warnings know everyone.
-- The kill orders page is the one list that runs to its end (OrderItems).
local LIST_MAX = 25
GK.LIST_MAX = LIST_MAX       -- for the pages other files add (NotesUI.lua)
-- The leaderboards run further: the top 100, the guild's and the public one (#66; "jobb med kill orders/leaderboard
-- listene slik at det vises mer enn 25", the owner, 2026-12-07). The guild board held 69 then and the public 102, so
-- three in four were never on a page. 100 is what a client keeps of the public board (PublicScores.lua TOP), and
-- under a guild's thousand members the pages still end.
local BOARD_MAX = 100
GK.BOARD_MAX = BOARD_MAX     -- for the public leaderboard (PublicBoard.lua)
local TAB_GAP, GROUP_GAP = 3, 16                     -- between two tabs; and before the friendly pages, or Friends
-- How far up the tabs go, behind the frame's bottom edge. The game's own windows put them 2 up and over
-- the edge, which here read as buttons set under the book: "føler ikke tabsene henger helt ordentlig på?"
-- (the owner, 2026-11-08). The edge is 11 deep (rows 30-40 of the owner's screenshot). 10 up hid their tops
-- behind it and they hung from the book, but short: "de er litt lave, trenger ikke være så langt inn under"
-- (the owner, the same day). 6 up, half way.
local TAB_TUCK = 6
-- They are drawn in Forever's heavy tab art, not the game's bottom tabs: those (uiframe-tab-*-c60) have one
-- thin line where the frame's edge has a double one about 6 deep - "de ikke er like tykke i border som selve
-- ramma" (the owner, 2026-11-08). ui-frame-metal-Tabs-c60 is 60 x 60 (and a 2x copy): the same double
-- line, about 6 deep, square on its left side, its right corners cut off (looked at in the art, 2026-11-08).
-- Turned a quarter clockwise it is a bottom tab - the square side meets the frame, the cut corners hang
-- below. HEAVY_CUT leaves off the band along its square side, as the frame's edge is where a tab starts;
-- HEAVY_CORNER keeps the cut corners whole at any width. Its dark ground (-BG-) comes with it, and its
-- yellow glow (-Glow-), full on the chosen tab and fainter on hover (HeavyTab). The glow fades in from the
-- square side as far as 17 (GLOW_CUT): cut at 8 like the line, the rest drew a yellow bar under the edge.
local HEAVY = { ground = "ui-frame-metal-Tabs-BG-c60", edge = "ui-frame-metal-Tabs-c60", glow = "ui-frame-metal-Tabs-Glow-c60" }
local HEAVY_SIZE, HEAVY_CUT, GLOW_CUT, HEAVY_CORNER, HOVER_ALPHA = 60, 8, 17, 16, 0.45
local GLOW_FADE = 6          -- how far down the glow comes in from nothing, below the frame's edge (HeavyTab)
local TAB_H, TAB_H_ON = 36, 42      -- the tab's art, and the chosen tab's, longer: the game's own two heights
-- The text in the middle of what shows between the frame's edge and the art's bottom line, and clear of
-- its side lines and glow: "text er litt overlap med gløden og kantene på knappene" (the owner,
-- 2026-11-08). Measured on that screenshot: the inside runs from 4 to 27 down a tab (to 33 down the
-- chosen one, 6 longer), and the words' capitals stood at 14 to 21 (17 to 24 chosen), their tails to 24
-- (27): 3 up puts as much room over the capitals as under the tails. The game's
-- own tab puts its words 10 from each side (TAB_SIDES_PADDING 20 for both, SharedUIPanelTemplates.lua),
-- which in this art is on its 2-to-8 line and in the 8-to-17 glow: TAB_PAD more gives 16 a side.
local TAB_TEXT_Y, TAB_TEXT_Y_ON = 1, -2
local TAB_PAD = 12
-- Folded the tabs hang down the frame's right side instead, the art as it lies: under the one page they
-- were cut to "Lead..." and "Most..." ("collapsed så legger vi tabs på høyre side nedover isteden", the
-- owner, 2026-11-10). A side tab is as deep as a bottom tab is tall - the button's own 32
-- (PanelTabButtonTemplate, SharedUIPanelTemplates.xml) - so what is on it sits as far out from the edge.
-- The first starts under the title bar, level with the page. On each an icon, its name on the mouse: its
-- words turned to run down it were still cut ("Leade...") and hard to read ("teksten er for lav. men
-- kanskje vi kunne funnet noe gode ikoner isteden?", the owner, the same day). Long enough for the art's two
-- corners (16 each) and the icon between them.
local TAB_BUTTON_H, SIDE_TOP, SIDE_LEN, TAB_ICON = 32, 34, 46, 22
-- The icons: the ledger's own marks where it has one - the skull seal an order puts over a nameplate, the
-- gold seal the leaderboard's first wears - and the game's elsewhere, cut round like them. Every one is in
-- Forever's live build 70790 (manifestinterfacedata). A page another file adds brings its own (def.icon).
local ICONS = "Interface\\Icons\\"
local SWAP_ICON = { Friends = ICONS .. "INV_Misc_GroupNeedMore", Enemies = MEDIA .. "mark" }

--- Where a page's list starts, down from the page's top, and how many rows of it fit over the foot. Under
--- the heading row; without one, where the headings would be (the Grudges page's list "trenger ikke bli
--- dytta så langt inn", the owner, 2026-11-07); and with no line under the title either - no sub, no
--- links - right under the title. Rows to the foot (LIST_FOOT): nine under a heading row, ten without one. The
--- kill orders page has neither line nor headings: its line said
--- how many orders are open and your points and place, its headings sorted a list that is in order, and
--- with Only mine they were "dead space med ting som ikke trengs og bare tar opp plass" (the owner,
--- 2026-11-14).
--- A page's column headings, and its own action: a list or a table, or a function for the view it shows
--- (Grudges' views have each their own).
local function Headings(def)
    if type(def.headings) == "function" then return def.headings() end
    return def.headings or {}
end
local function Action(def)
    if type(def.add) == "function" then return def.add() end
    return def.add
end

--- line: something stands on the line under the title this time - words, tabs or links.
local function ListFrame(def, line, foot, boxed)
    local top = LIST_TOP
    if #Headings(def) == 0 then
        top = top - 30
        if not line then top = top - 16 end
    end
    -- a line at the foot (def.foot) takes two lines of small type from 14 up, 40 with its spacing: the rows stop
    -- over it. Over a box in the bottom left (def.picker: Kill orders' sort box on Public) it stands 26 higher, the
    -- box's height, and the rows with it. Returns where the line goes too, up from the page's foot.
    local footY = (foot and boxed) and 40 or 14
    local bottom = foot and PAGE_H - 28 - footY or LIST_FOOT
    return top, math.floor((bottom - top) / ROW_H), footY
end

--- Where each page of a list starts (0-based offsets into it): perPage rows a page (ROWS, where a page does
--- not say), but a heading is never the last row of a page - it goes over to the next one with its rows. Turning a page goes from one
--- start to the next, so a page never shows what the page before showed: after 1-9 of 10 the last page
--- used to be 2-10, the list pushed back to fill it ("page turning burde jo ikke vise de samme", the
--- owner, 2026-11-07).
--- pin: where a row that stays in sight stands in the list (the leaderboard's own row, def.pinMine). On a page it is not
--- on it takes the page's last row, so that page holds one row fewer of the rest; on one page nothing changes.
function GK.PageStarts(items, perPage, pin)
    perPage = perPage or ROWS
    if pin and #items <= perPage then pin = nil end
    local starts, at = { 0 }, 0
    while true do
        local room = perPage
        if pin and (pin <= at or pin > at + perPage) then room = perPage - 1 end
        if at + room >= #items then break end
        local nextAt = at + room
        if items[nextAt] and items[nextAt].header and nextAt - 1 > at then nextAt = nextAt - 1 end
        starts[#starts + 1] = nextAt
        at = nextAt
    end
    return starts
end

--- The page after (dir 1) or before (dir -1) the one that starts at `offset`; the same one at either end.
function GK.TurnPage(starts, offset, dir)
    starts = starts or { 0 }
    local at = 1
    for i, s in ipairs(starts) do
        if s <= offset then at = i end
    end
    return starts[math.max(1, math.min(#starts, at + dir))]
end

local win
local tab = 1
-- The Leaderboard tab's view: "week" (until you ask for all time) or "all". The News was a third view of it from
-- 2026-11-29 (#16: "eight tabs were too many") to 2026-12-01, when it got its tab back (the owner).
local guildView = "week"
local offset = 0             -- the first row shown, per the list as it stands
local selected = {}          -- [tab] = the key of the row whose detail is shown
-- A card opened from outside the book (GK.ShowInLedger) for someone no page has a row for: a select spec,
-- shown on the right over whatever page is up, with no row marked, until a row or a tab is chosen.
local pinned
local turned = false         -- folded: the page shows the detail, not the list
-- The settings (Options.lua) are a page of the ledger since 2026-11-18, two pages wide over the list and the
-- card, with the tabs left under the frame to go back by. A window of their own took the ledger's place,
-- and its tabs with it: "går vi inn i settings så er det litt awkward at alt blir borte av tabs ... la
-- tabs være der så man kan trykke på de for å komme tilbake isteden" (the owner).
local settingsOn = false
local SetSettings            -- made with the tabs, below
-- What was typed in each page's search box, by tab (BuildList): for this showing of the window, which opens on whole
-- lists again
local searched = {}

--- The book's art toned down: the generated parchment was "veldig bright" in the game. A part
--- desaturation and a darker vertex colour, the same on the book, the sheets and the leather tabs, so
--- nothing stands out brighter than the rest (previewed 2026-11-05: 0.45/0.78 went grey).
local TONE_D, TONE_M = 0.30, 0.86
local function Tone(tex, r, g, b)
    tex:SetDesaturation(TONE_D)
    tex:SetVertexColor((r or 1) * TONE_M, (g or 1) * TONE_M, (b or 1) * TONE_M)
end

local function Plural(n, word) return ("%d %s%s"):format(n, word, n == 1 and "" or "s") end

--- A text's own width, not cut to its box: GetStringWidth on a one-line string with a width set can
--- answer the box, which would always "fit".
local function TextWidth(fs)
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()
    return w or fs:GetStringWidth() or 0
end

--- The page up, when it brings a body of its own (def.body) and the settings are not over it.
local function Body()
    local def = GK.LedgerPages[tab]
    return def and def.body and not settingsOn and def or nil
end

-- folded, but never under the settings: they need both pages; nor on a page with a body of its own
local function Folded() return GK.db and GK.db.ledgerFolded == true and not settingsOn and not Body() end

-- ---------------------------------------------------------------------------
-- What each page lists. An item: { key, name, short, shortest, painted, class, sub, rank, seal, face = { key, rf, sx, c }, c1, c2, wide,
-- right, rightColour, faded, mine, own, ts, votes, header, select = { kind = "poster", t, order } or
-- { kind = "record", key } or { kind = "card", make } }
-- mine tints the row; own only says the row is yours, for Only mine; votes, bounty, you and they are the
-- numbers a column heading sorts by (GK.SortItems), ts when it happened. past: a row about something
-- over that is not faded - never the row a page chooses by itself (Chosen). ink: the name in this colour.
-- class: the row's name is one player's, of this class - in its colour in the Classic skin (GK.ClassInk).
-- painted: { name, short, shortest } with each player's name in its class's colour, for a line with names
-- in it, made only in the Classic skin.
-- ---------------------------------------------------------------------------
local STATE_WORD = { d = "FULFILLED", p = "PAID", x = "WITHDRAWN", e = "EXPIRED" }

local function PosterSpec(key, x, order)
    return { kind = "poster", order = order,
        t = { key = key, guid = x and x.guid, c = x and x.c, r = x and x.r, l = x and x.l } }
end

--- What they are, short, for after a row's name: "35 Orc Rogue". nil when we know nothing.
local function Short(l, c, r)
    local s = GK.Describe(l, c, r):gsub("^Level ", "")
    return s ~= "" and s or nil
end

-- The views of the pages that have more than one (ink tabs, the owner's pick from the mockup, 2026-11-18). Grudges
-- took Most wanted's place and name on 2026-11-22, when the Death list became a page of its own: "most wanted
-- høres jo nesten likt ut. er det andre bedre navn for den?" (the owner). What the game found, three ways: who
-- killed you ("me"), who killed the guild ("killed"), and the guild on watch with the versus page ("guild").
-- As chosen, until the next login.
local grudgesView = "me"
-- What draws the versus page and picks each side's colour: filled in further down, once Ink and the portraits
-- are there.
local Versus = {}

--- The view Grudges shows, and the guild tracked, if one is. Versus is there with none as well, and says how
--- one gets tracked ("tabben om man ikke tracker noe kan være noe default", the owner, 2026-11-22).
local function GrudgesView()
    return grudgesView, GK.WatchedGuild and GK.WatchedGuild()
end

--- Is Grudges showing the guild on watch?
local function GuildView()
    local view, guild = GrudgesView()
    return view == "guild", guild
end

-- Whose grudges Killed me shows (docs/alt-sync.md, D3): "me", "all", or one character's key (Alts.lua). This
-- character and All my characters are remembered for the account (GK.db.altView); one other character is a quick
-- look, never saved, gone when the window closes.
local grudgesWho = nil

--- Does Killed me have the character switch: more than one character of the account on this side.
local function AltSwitchShown()
    return grudgesView == "me" and GK.AltsOnSide ~= nil and #GK.AltsOnSide() > 1
end

--- Whose grudges Killed me shows as it stands: "me" without the switch.
local function GrudgesWho()
    if not AltSwitchShown() then return "me" end
    if grudgesWho and GK.db.alts and GK.db.alts[grudgesWho] and grudgesWho ~= GK.MyAltKey() then return grudgesWho end
    grudgesWho = nil
    return GK.db.altView == "all" and "all" or "me"
end

--- Does Only mine show, and count, on this page as it stands? Not on Grudges' first two views: Killed me is
--- what it was for there, and a tick nobody can see must hide nothing.
local function MineShown(def)
    if not (def and def.sortable == true) then return false end
    if def.onlyMine then return def.onlyMine() and true or false end
    return true
end

--- One order's row on the page, open or closed.
local function OrderRow(o, me)
    local pot, backers = GK.Pot(o)
    local it = { key = "o:" .. o.key, name = GK.Show(o.n), class = o.c, face = { key = o.n, c = o.c },
        select = PosterSpec(o.n, o, o),
        desc = Short(o.l, o.c, o.r), ts = o.t }
    if o.state == "o" then
        it.right = pot > 0 and GK.Coins(pot) or ""
        -- your own order by you, as its card says: "by Critical Mango" over a card's "Posted by You"
        local byMe = o.by == me
        local bits = { o.auto and (byMe and "by your death" or ("by %s's death"):format(GK.Show(o.by)))
            or ("by " .. (byMe and "you" or GK.Show(o.by))) }
        if o.onSight then bits[#bits + 1] = "kill on sight" end         -- stays up after every kill (#122)
        if backers > 0 then bits[#bits + 1] = Plural(backers, "backer") end
        -- where a guildie saw them last: what a hunter needs, and every guildie is one
        if o.seen then
            bits[#bits + 1] = o.seen.z and ("seen in %s, %s"):format(o.seen.z, GK.Ago(o.seen.t))
                or ("seen " .. GK.Ago(o.seen.t))
        end
        it.sub = table.concat(bits, " - ")
    else
        it.faded, it.right, it.rightColour = true, STATE_WORD[o.state] or "", BLOOD
        it.sub = (o.doneBy and ("by " .. (o.doneBy == me and "you" or GK.Show(o.doneBy)) .. " - ") or "")
            .. GK.Ago(o.paidAt or GK.KilledAt(o))
    end
    return it
end

--- How long ago, as short as a column takes it: "now", "12m ago", "5h ago", "4d ago".
local function AgoShort(t)
    local s = math.max(0, time() - (t or time()))
    if s < 60 then return "now" end
    if s < 3600 then return ("%dm ago"):format(math.floor(s / 60)) end
    if s < 86400 then return ("%dh ago"):format(math.floor(s / 3600)) end
    return ("%dd ago"):format(math.floor(s / 86400))
end
GK.AgoShort = AgoShort        -- the Public view's rows say it as these do (PublicBoard.lua)

--- The kill orders page: the open orders, one list with no headings, as in the owner's mockup (2026-11-18).
--- Those with gold first, the biggest first; a faint line; then those with none, the newest first, with how
--- long ago they were posted where the gold would stand - "enklere å se". It had up to seven headings -
--- Fulfilled lately, Open orders, No bounty folded, Killed us most, Closed orders folded, Marked, Watched
--- guild - and a heading could stand at the foot of one turn of the page with its rows on the next ("de
--- sidene der funker ikke så bra, for det blir rotete"). What a guildie got lately is this page's Done
--- now (the News's "Kill orders" view from 2026-11-18 to 2026-11-29), Marked is Most wanted's second view,
--- the watched guild a line under the title, and a closed order is in the News and on its own card ("closed
--- ones, no need"). Every open order, not LIST_MAX: the minimap counted 46 and the page showed 25 ("minimap
--- sier 46 stk på kill order men ser bare første 25", the owner, 2026-11-21). An open order is live, someone paid for it, and one
--- with no gold runs out by itself (Guild.lua ORDER_DAYS; with gold it stays up until its target dies since 1.17.4); fifteen
--- each a poster at most (MAX_OPEN_PER_POSTER) and a thousand open in all (MAX_OPEN), and the pages turn.
-- The kill orders page's view ("kill orders kan bli 200 folk liksom", the owner, 2026-11-22). Its search went the
-- next day: "det ble lagt til et søkefelt øverst i kill order? det likte jeg ikke. fjern det". One table: the
-- file's locals.
--
-- Its views since 2026-11-29 (#16): Guild (every open order, All until then), Mine and Done. Bounties went: the
-- orders with gold lead the list above a rule anyway, so it only hid the ones under it. Done has the orders a
-- guildie got, which the News's "Kill orders" view showed among the ones posted and backed.
local ordersPage = { view = "guild" }

-- Done goes back a week, as long as an order with no gold runs (Guild.lua ORDER_DAYS). Guild.lua keeps a closed order longer
-- (KEEP_CLOSED, KEEP_OWED while a share is owed), so every one of that week is still there.
local DONE_DAYS = 7

--- Is the order on the page as it stands?
function ordersPage.Has(o, me)
    if ordersPage.view == "mine" and o.by ~= me and not (o.pot and o.pot[me]) then return false end
    return true
end

--- Every open order again: for an order opened by its key.
function ordersPage.All()
    ordersPage.view = "guild"
end

--- Was this order got lately enough to be under Done?
function ordersPage.Done(o)
    return o ~= nil and (o.state == "d" or o.state == "p") and o.doneBy ~= nil
        and time() - (GK.KilledAt(o) or 0) < DONE_DAYS * GK.DAY
end

--- A row's card for an order got: the order's card, said as what was got (DetailCard).
local function DoneSpec(o)
    local spec = PosterSpec(o.n, o, o)
    spec.done = true
    return spec
end

--- Done: the orders the guild got in the last week, the latest first. Who got them, where and when under the
--- name; the bounty at the right, or nothing for an order without gold (it said "honour" there in the mockup, a
--- word the owner did not want for it: 2026-11-14, at NewsItems).
local function DoneItems()
    local items = {}
    for _, o in ipairs(GK.FulfilledLately(nil, DONE_DAYS * GK.DAY)) do
        local mine = LIB.IsMyStoredName(o.doneBy)
        local bits = { (mine and "you" or GK.Show(o.doneBy)) .. " got them" }
        if o.doneZone and o.doneZone ~= "" then bits[#bits + 1] = o.doneZone end
        bits[#bits + 1] = GK.Ago(GK.KilledAt(o))
        local pot = GK.Pot(o)
        items[#items + 1] = { key = "d:" .. o.key, name = GK.Show(o.n), class = o.c, face = { key = o.n, c = o.c },
            desc = Short(o.l, o.c, o.r), sub = table.concat(bits, " - "), right = pot > 0 and GK.Coins(pot) or "",
            select = DoneSpec(o), ts = GK.KilledAt(o), own = mine or nil }
    end
    return items, "No kill order got in the last week. The open ones are under Guild."
end

local function OrderItems()
    if ordersPage.view == "done" then return DoneItems() end
    -- the public board's orders, a view of their own while the board is on (PublicBoard.lua, rule 7.1)
    if ordersPage.view == "public" and GK.PublicItems then return GK.PublicItems() end
    local items, me = {}, LIB.Me()
    local gold, free = {}, {}
    for _, o in ipairs(GK.OpenOrders()) do
        if ordersPage.Has(o, me) then
            local list = (GK.Pot(o)) > 0 and gold or free
            list[#list + 1] = o
        end
    end
    for _, o in ipairs(gold) do items[#items + 1] = OrderRow(o, me) end
    -- the newest first (GK.OpenOrders already has them so, among equal pots of none)
    for i, o in ipairs(free) do
        local it = OrderRow(o, me)
        it.right, it.rightColour = AgoShort(o.t), FADED
        it.rule = i == 1 and #gold > 0 or nil
        items[#items + 1] = it
    end
    -- yours on the public board too, under the guild's, each saying PUBLIC (PublicBoard.lua, rule 7.4)
    if ordersPage.view == "mine" and GK.PublicMineItems then
        for _, it in ipairs(GK.PublicMineItems()) do items[#items + 1] = it end
    end
    -- Newest in the sort box (GK.PageSort): every row by when it went up, the newest first, and no line over those
    -- with no gold. A public one of yours on Mine goes by when we heard of it, as good as when it went up.
    if GK.PageSort("Kill orders") == "newest" then
        local at = {}
        for i, it in ipairs(items) do
            at[it], it.rule = i, nil
        end
        table.sort(items, function(a, b)
            if (a.ts or 0) ~= (b.ts or 0) then return (a.ts or 0) > (b.ts or 0) end
            return at[a] < at[b]
        end)
    end
    if #items > 0 then return items, "" end
    -- Empty, it says when the last one was: what an empty page is missing is when something last happened on it
    -- ("noe tekst som sier at det ikke har skjedd noe her siste X timene", the owner, 2026-12-01). A closed order
    -- is kept two weeks (Guild.lua KEEP_CLOSED), so the last one heard of is in the store.
    local mine = ordersPage.view == "mine"
    local last
    for _, o in pairs(GK.Store().orders) do
        if (not mine or o.by == me or (o.pot and o.pot[me])) and (not last or (o.t or 0) > (last.t or 0)) then last = o end
    end
    local function Said(o)
        if (o.state == "d" or o.state == "p") and o.doneBy and o.doneAt then
            local who = LIB.IsMyStoredName(o.doneBy) and "you" or GK.Show(o.doneBy)
            return ("on %s, was got by %s %s."):format(GK.Show(o.n), who, GK.Ago(GK.KilledAt(o)))
        end
        return ("on %s, was posted %s."):format(GK.Show(o.n), GK.Ago(o.t))
    end
    if mine then
        return items, last and ("None of yours open. Your last, " .. Said(last))
            or "None of yours open. Post one with the button at the top, or put gold on one under Guild."
    end
    return items, last and ("No open kill orders. The last one, " .. Said(last))
        or "No open kill orders. Post one with the button at the top, or right-click an enemy player."
end

local function BoardItems()
    local items, listed = {}, {}
    local function Add(r, p, k, d, a, rank)
        rank = rank or #items + 1
        listed[r.who] = true
        items[#items + 1] = { key = "b:" .. r.who, rank = rank, seal = rank <= 3 and p > 0,
            name = GK.Show(r.who), class = r.c, sub = GK.Title(r.total), face = { key = r.who, rf = r.rf, sx = r.sx, c = r.c },
            -- a dash for a guildie whose client sends no assists: a 0 would say they had none
            c1 = tostring(k), c2 = tostring(d), c3 = a and tostring(a) or "-", right = tostring(p), mine = r.me,
            select = { kind = "record", key = r.who } }
    end
    local weekly = guildView ~= "all"
    -- the top BOARD_MAX, and you under them at your own place if you are further down
    for i, r in ipairs(GK.Board(weekly)) do
        if i <= BOARD_MAX or r.me then Add(r, r.p, r.k, r.d, r.a, i) end
    end
    -- This week a short board fills its first page with the rest of the guild, at nothing yet: three rows
    -- and six empty ones under them looked like a list that hadn't loaded ("vis this week leaderboard folk
    -- med 0 poeng også", the owner, 2026-11-07). Only the first page - pages of zeros say nothing - and the
    -- best of all time first. The board itself (GK.Board, your place and "of N") counts only who scored.
    if weekly and #items < ROWS then
        for _, r in ipairs(GK.Board(false)) do
            if #items >= ROWS then break end
            if not listed[r.who] then Add(r, 0, 0, 0, r.a and 0) end
        end
    end
    return items, ""
end

--- A name by its first word: the character's own name, without the surname.
local function FirstName(key)
    local s = GK.Show(key)
    return s:match("^[^ ]+") or s                   -- not %S: see GK.SameName
end

-- The seal a kill order puts over its target's nameplate, in a line of text: on Grudges' Killed us it says an
-- order is out on them.
local ORDER_MARK = ("|T%smark:20:20|t"):format(MEDIA)

--- Whom of the guild an enemy killed, for their row on Grudges' Killed us: you first, then who most often - two
--- of them by first name, with how often when more than once, and how many more there are:
--- "killed you, Kriger x2 +1" (the x a multiplication sign). nil for nobody.
local function Victims(w)
    local list = {}
    for who, n in pairs(w.victims or {}) do
        list[#list + 1] = { who = who, n = tonumber(n) or 1, me = LIB.IsMyStoredName(who) and true or false }
    end
    if #list == 0 then return nil end
    table.sort(list, function(a, b)
        if a.me ~= b.me then return a.me end
        if a.n ~= b.n then return a.n > b.n end
        return a.who < b.who
    end)
    local said = {}
    for i = 1, math.min(2, #list) do
        local v = list[i]
        said[i] = (v.me and "you" or FirstName(v.who)) .. (v.n > 1 and (" \195\151" .. v.n) or "")
    end
    local more = #list - #said
    return "killed " .. table.concat(said, ", ") .. (more > 0 and (" +" .. more) or "")
end

--- Who has killed the guild most, every one of them. A page of its own since 2026-11-07: under the
--- leaderboard they pushed it onto a second page ("en tab med most wanted og en tab med leaderboard",
--- the owner). Each row says whom of us they killed, how often in all with when last under it, and
--- whether a kill order is out on them: its seal, and the gold on it when there is any. The last column
--- was headed Bounty and said "order" in red for an order with no gold - the owner had to ask what that
--- meant ("betyr order at det er lagt ut order?", 2026-11-14) - and the row said only when they killed last.
local function WantedItems()
    local items, me = {}, LIB.Me()
    for _, e in ipairs(GK.MostWanted()) do
        local o = GK.OrderOn(e.key)
        local pot = o and (GK.Pot(o)) or 0
        -- their level: at their last kill on us, or what an order on them has them at since, if higher
        items[#items + 1] = { key = "w:" .. e.key, name = GK.Show(e.key),
            desc = Short(GK.HigherLevel(e.w.l, o and o.l), e.w.c, e.w.r),
            class = e.w.c, face = { key = e.key, c = e.w.c }, sub = Victims(e.w),
            c1 = tostring(e.total), c1under = e.w.last and GK.Ago(e.w.last) or nil, killed = e.total,
            -- what the heading sorts by: those with an order first, the most gold first among them
            bounty = o and (pot + 0.5) or 0,
            -- the gold in the game's coins, as on the kill orders page ("kjedelig at kill order bounty ikke
            -- vise gold icon", the owner, 2026-11-10)
            right = o and (ORDER_MARK .. (pot > 0 and (" " .. GK.Coins(pot)) or "")) or "",
            select = PosterSpec(e.key, e.w), ts = e.w.last,
            eye = GK.IsTracked and GK.IsTracked(e.key) or nil,       -- on your Death list
            own = me and e.w.victims[me] and true or nil }
    end
    return items, "Nobody has killed the guild yet. Not that the Grudgekeeper has heard of: a guildie's death counts "
        .. "when they run Grudgekeeper."
end

--- Grudges' third view: the guild on watch, with the versus page beside it - "vi må ha en VS på guilden i vi
--- tracker. hvor mange ganger har vi drept dem, hvor mange ganger har de drept oss", then "så killed us most og
--- lista over gamingboys er på venstre side og da spillerprofil og den VS er på høyre" (the owner, 2026-11-22). A
--- row for each of theirs who fought us, the most fought first, each count in its side's colour where it leads.
local function GuildItems(guild)
    local items = {}
    local _, _, rows = GK.GuildScore(guild)
    local ours, theirs = Versus.Inks()
    for _, e in ipairs(rows) do
        items[#items + 1] = { key = "g:" .. e.key, name = GK.Show(e.key), desc = Short(e.l, e.c, e.r),
            class = e.c, face = { key = e.key, c = e.c },
            c1 = tostring(e.k), right = tostring(e.d), them = e.k, killed = e.d,
            c1Colour = e.k >= e.d and ours or FADED, rightColour = e.d > e.k and theirs or FADED,
            select = PosterSpec(e.key, e), ts = e.last, own = e.own }
    end
    return items, ("Nobody of <%s> has fought us yet. A kill or a death counts once we know they are theirs: seen "
        .. "while the guild is tracked, or named so by a guildie."):format(guild)
end


-- The orders a page's sort box offers (SortBox), its own first, since 1.17.0: Kill orders' ("sortering på kill orders
-- ... på mengde gold og "nyeste"", the owner, 2026-12-10) and the Death Note's (a player on CurseForge,
-- 2026-12-09). A box in the bottom left, not headings over the rows: with those the Death Note was "veldig trangt".
local SORTS = {
    ["Kill orders"] = { { "gold", "Most gold" }, { "newest", "Newest" } },
    ["Death Note"] = { { "name", "Name" }, { "met", "Last met" }, { "owed", "Score" } },
}

--- The order picked in a page's sort box, kept per page in GK.db.sortBy; one it does not offer is its own, the first.
function GK.PageSort(name)
    local options = SORTS[name]
    local key = type(GK.db.sortBy) == "table" and GK.db.sortBy[name] or nil
    for _, o in ipairs(options) do
        if o[1] == key then return key end
    end
    return options[1][1]
end

--- A page's sort box (def.picker): the game's dropdown box in the bottom left, as Grudges' character switch. Its own
--- order keeps nothing in GK.db.sortBy, and a pick keeps the row chosen (keep).
local function SortBox(name)
    local options, on = SORTS[name], GK.PageSort(name)
    local text = options[1][2]
    for _, o in ipairs(options) do
        if o[1] == on then text = o[2] end
    end
    return { text = "Sort: " .. text, on = on, options = options, tip = "Sort the list", keep = true,
        pick = function(v)
            if type(GK.db.sortBy) ~= "table" then GK.db.sortBy = {} end
            GK.db.sortBy[name] = v ~= options[1][1] and v or nil
        end }
end

-- Two lists of players since 2026-11-22, where Grudges was one from 2026-11-20 with both in it: "han vil ha en
-- Deathnote tab. KUN de han selv har lagt på lista, ikke randoms han har møtt" (the owner, of a streamer's word).
-- The Death list is whom you put there, and Grudges' Killed me what came by itself. Drawn first
-- (art/mockups/deathlist).
--- Who leads, and by how much: above 0 they lead over you, by what it takes to stand even ("owed 3").
local function Owed(f) return (f.d or 0) - (f.k or 0) end

-- Removing a guild takes two clicks, as Forget grudge does: the first readies it for a few seconds and the button says so.
-- A guild is a lot of players at once, and the card's one button sits where the eye lands.
local GUILD_ARMED_FOR = 4
local guildArmed, guildArmedUntil = nil, 0

--- Who of a guild we saw lately, as a line: "Kari, Edvard and 2 more", and the place of the latest.
local function GuildSeenLine(seen)
    local names = {}
    for i = 1, #seen do names[i] = GK.Show(seen[i].key) end
    local n = #names
    if n == 0 then return nil end
    if n == 1 then return names[1] end
    if n <= 3 then return table.concat(names, ", ", 1, n - 1) .. " and " .. names[n] end
    return ("%s and %d more"):format(table.concat(names, ", ", 1, 3), n - 3)
end

--- The card of a guild on your Death Note (Sightings.lua, GK.TrackGuild): who of theirs was seen lately, and the way off.
local function GuildCard(name, added)
    local low = GK.Lower(name)
    local seen = GK.GuildSeen(name)
    local d = { title = "<" .. name .. ">", name = "Death Note guild", info = "Anyone of theirs near warns you.",
        lines = {}, buttons = {} }
    d.lines[1] = "Added: " .. (added and GK.Ago(added) or "some time ago")
    local who = GuildSeenLine(seen)
    d.lines[2] = who and ("Seen lately: " .. who) or "Seen lately: nobody"
    local armed = guildArmed == low and GetTime() < guildArmedUntil
    d.buttons[1] = { armed and "Really remove?" or "Remove from list", function()
        if guildArmed == low and GetTime() < guildArmedUntil then
            guildArmed = nil
            GK.UntrackGuild(name)
            return
        end
        guildArmed, guildArmedUntil = low, GetTime() + GUILD_ARMED_FOR
        C_Timer.After(GUILD_ARMED_FOR + 0.1, GK.Changed)        -- back to Remove from list
        GK.Changed()
    end }
    return d
end

--- The Death list (Sightings.lua, GK.Track): every one you put there and nobody else, whoever was seen latest
--- first - a warning names them, and here is where to find them after it.
local function DeathListItems()
    local items, c = {}, GK.char
    local tracked = {}
    for key, t in pairs(GK.TrackedList() or c.tracked or {}) do
        tracked[#tracked + 1] = { key = key, t = t, s = GK.Seen and GK.Seen(key), name = GK.Show(key) }
    end
    local foes, view = c.foes, nil
    if GK.DeathNoteFoes then foes, view = GK.DeathNoteFoes() end
    -- whoever was seen lately first, whatever the order: a warning names them, and here is where to find them. Then
    -- the order picked in the sort box (GK.PageSort): by name, by when you last fought them (never last), or by how
    -- far they lead you
    local by = GK.PageSort("Death Note")
    local function Met(e) return foes[e.key] and foes[e.key].last or 0 end
    local function Lead(e) return foes[e.key] and Owed(foes[e.key]) or 0 end
    table.sort(tracked, function(a, b)
        local x, y = a.s and a.s.t or -1, b.s and b.s.t or -1
        if x ~= y then return x > y end
        if by == "met" and Met(a) ~= Met(b) then return Met(a) > Met(b) end
        if by == "owed" and Lead(a) ~= Lead(b) then return Lead(a) > Lead(b) end
        if a.name:lower() ~= b.name:lower() then return a.name:lower() < b.name:lower() end
        return a.key < b.key
    end)
    local clock, wall = GetTime(), time()
    for _, e in ipairs(tracked) do
        local f = foes[e.key]
        local sub
        if e.s then
            sub = "seen " .. GK.Ago(wall - (clock - e.s.t)) .. (e.s.z and (" \194\183 " .. e.s.z) or "")
        elseif f and f.last then
            sub = "last met " .. GK.Ago(f.last)
        else
            sub = "added " .. GK.Ago(e.t.t)
        end
        local note = GK.DeathNote and GK.DeathNote(e.key)
        if note then sub = '"' .. note .. '"' end            -- when you saw them is on their card
        -- the score is the sum over the side; the look (guid, sex, race) is from this character's own record
        local look = c.foes[e.key] or f or e.t
        local you, they = f and (f.k or 0) or 0, f and (f.d or 0) or 0
        local spec = PosterSpec(e.key, look)
        if view then spec.t.alts = view end
        items[#items + 1] = { key = "t:" .. e.key, name = e.name, class = look.c, face = { key = e.key, c = look.c },
            desc = Short(look.l, look.c, look.r), sub = sub, noted = note ~= nil, score = { you, they },
            select = spec, you = you, they = they, ts = f and f.last or e.t.t, own = true }
    end
    -- the guilds on it (GK.TrackGuild) under the players, by name: a row each, with a card of its own
    local guilds = GK.TrackedGuilds and GK.TrackedGuilds() or {}
    if #guilds > 0 and #items > 0 then items[#items + 1] = { header = true, name = "Guilds" } end
    for _, g in ipairs(guilds) do
        local seen = GK.GuildSeen(g.name, 1)
        local sub
        if seen[1] then
            sub = GK.Show(seen[1].key) .. " seen " .. GK.Ago(wall - (clock - seen[1].t))
                .. (seen[1].z and (" \194\183 " .. seen[1].z) or "")
        else
            sub = "added " .. (g.t and GK.Ago(g.t) or "some time ago")
        end
        local name = g.name
        items[#items + 1] = { key = "gd:" .. GK.Lower(name), name = "<" .. name .. ">", sub = sub, face = {}, own = true,
            ts = g.t, select = { kind = "card", key = "guild:" .. GK.Lower(name),
                make = function() return GuildCard(name, g.t) end } }
    end
    return items, "No names written yet. Add someone or a guild, or right-click an enemy and pick Add to Death Note."
end

local NO_LOG = "No kills or deaths yet. Only the open world counts: dungeons and battlegrounds hide who is who."

--- One line of your log (GK.AddLog) as a row, the i-th from the newest: a kill, an assist or a death, a
--- click from the enemy's poster. The You page lists them.
local function LogRow(e, i)
    local it = { key = "l:" .. i, face = { key = e.n, c = e.c }, select = PosterSpec(e.n, e), ts = e.t, own = true,
        sub = table.concat({ e.z or "", GK.Ago(e.t) }, e.z and " - " or "") }
    local said = e.k == "K" and "Killed %s" or (e.k == "A" and "Helped kill %s") or "Slain by %s"
    if GK.Classic() then it.painted = { name = said:format(GK.InClass(GK.Show(e.n), e.c)) } end
    if e.k == "K" then
        it.name = "Killed " .. GK.Show(e.n)
        it.right = (e.p or 0) > 0 and ("+%d"):format(e.p) or "no points"
    elseif e.k == "A" then
        it.name = "Helped kill " .. GK.Show(e.n)
        if e.w then it.sub = it.sub .. " - with " .. e.w end
        it.right = (e.p or 0) > 0 and ("+%d"):format(e.p) or "no points"
    else
        -- the spell at the end of the line under the name, not in the right-hand column: there
        -- "Judgement of Righteousness" left the name "Slain by I..." and the place "Wetlands -..."
        -- (the owner, 2026-11-06). At the end it is what gets cut, if anything does.
        it.name = "Slain by " .. GK.Show(e.n)
        if e.s then it.sub = it.sub .. " - " .. e.s end
    end
    return it
end

--- Killed me: who has killed you, the most owed first, then under a faint line who you are even with or lead.
--- One on your Death list is here too, with the eye. "most wanted er jo typ 'de du har møtt som har drept oss'"
--- (the owner, 2026-11-22).
local function KilledMeItems(who)
    local items, c = {}, GK.char
    -- the last thing that happened with each of them: your log is newest first. Another character's, or all of
    -- them, is the account copy (Alts.lua), which keeps no log: "last met" there.
    local lastOf = {}
    local source = c.foes
    if who and who ~= "me" then
        source = GK.AltGrudges(who)
    else
        for _, e in ipairs(c.log) do
            if e.n and not lastOf[e.n] then lastOf[e.n] = e end
        end
    end
    local foes = {}
    for k, v in pairs(source) do
        if (v.d or 0) > 0 then foes[#foes + 1] = { key = k, f = v, name = GK.Show(k), owed = Owed(v) } end
    end
    -- who leads over you, the most owed first; then even; then who you lead, the smallest lead first. Within
    -- each, the latest met first.
    table.sort(foes, function(a, b)
        local x, y = a.owed, b.owed
        if (x > 0) ~= (y > 0) then return x > 0 end
        if x > 0 and x ~= y then return x > y end
        if x <= 0 and y <= 0 and x ~= y then return x > y end
        if (a.f.last or 0) ~= (b.f.last or 0) then return (a.f.last or 0) > (b.f.last or 0) end
        if a.name:lower() ~= b.name:lower() then return a.name:lower() < b.name:lower() end
        return a.key < b.key
    end)
    for i = #foes, LIST_MAX + 1, -1 do foes[i] = nil end
    local lined = false
    for i = 1, #foes do
        local e = foes[i]
        local you, they = e.f.k or 0, e.f.d or 0
        -- what happened last, and where: "killed you 11 min ago · Ashenvale" says more than "last met"
        local last = lastOf[e.key]
        local sub
        if last then
            local what = { K = "you killed them ", A = "you helped kill them " }
            sub = (what[last.k] or "killed you ") .. GK.Ago(last.t) .. (last.z and (" \194\183 " .. last.z) or "")
        else
            sub = "last met " .. GK.Ago(e.f.last)
        end
        -- the score is kills against deaths; assists go first under the name, where they aren't cut
        if (e.f.a or 0) > 0 then sub = Plural(e.f.a, "assist") .. " \194\183 " .. sub end
        -- the faint line over the first who does not lead over you, where anything stands above it
        local rule = nil
        if not lined and e.owed <= 0 then
            lined = true
            rule = #items > 0 or nil
        end
        local spec = PosterSpec(e.key, e.f)
        -- the card counts and forgets from the same view (GK.PosterCard, D4)
        if who and who ~= "me" then spec.t.alts = who end
        items[#items + 1] = { key = "f:" .. e.key, name = e.name, class = e.f.c, face = { key = e.key, c = e.f.c },
            desc = Short(e.f.l, e.f.c, e.f.r), sub = sub, score = { you, they }, rule = rule,
            eye = GK.IsTracked and GK.IsTracked(e.key) or nil,
            select = spec, you = you, they = they, ts = e.f.last, own = true }
    end
    -- Your log is the You page's: it stood here under Lately as well, the same 25 rows twice (2026-11-16).
    -- Grudges is who owes you; what you did is on the You page.
    return items, "Nobody has killed you yet. Only the open world counts: dungeons and battlegrounds hide who is who."
end

--- The You page: you at the top, a click from your own card wherever you were on the page, and under you
--- the latest of your log. "vi har ikke en egen grudgekeeper profil? vi må finne oss selv og trykke på for
--- å se?" (the owner, 2026-11-16): your card was the kill orders page's stand-in for a page with nothing on
--- it, your row on the leaderboard, or the Debug panel. LIST_MAX of the log, as every list here: "ikke
--- evig pages" (the owner, 2026-11-10).
local function YouItems()
    local c, me = GK.char, LIB.Me()
    local _, class = UnitClass("player")
    class = GK.ValidClass(class)
    local race, raceFile = UnitRace("player")
    local p = c.points or 0
    local items = { { key = "me", name = GK.Show(me), class = class, sub = GK.Title(p),
        face = { key = me, c = class, rf = raceFile, sx = UnitSex("player") },
        desc = Short(UnitLevel("player"), class, race), right = Plural(p, "point"),
        select = { kind = "record", key = me }, own = true } }
    -- a heading even with nothing under it: the page says what will be there, as the others' empty text
    -- does (that text shows only on a page with no row at all, and you are always on this one)
    items[2] = { header = true, name = #c.log > 0 and "Lately" or "No kills or deaths yet" }
    for i = 1, math.min(#c.log, LIST_MAX) do items[#items + 1] = LogRow(c.log[i], i) end
    return items, NO_LOG
end

-- What the news says, by kind: who, then whom. "AU" is a C whose poster's death posted it.
local SAID = { K = "%s killed %s", H = "%s helped kill %s", D = "%s fell to %s", F = "%s fulfilled the order on %s",
    C = "%s put a price on %s", AU = "%s death put a price on %s", T = "%s added to the pot on %s" }

-- The news that is more than who killed whom, written in the page's other colour: an order fulfilled, a
-- spree's milestone, a spree an enemy ended, a tormentor put down.
local ACCENT = { F = true, S = true, E = true, M = true }

-- A kill and the assists on it are one line: the killing blow first, then who helped. Each had a line of
-- its own, so one enemy killed by three of us was three lines, and two such kills filled the first turn of
-- the page ("når mange dreper 1.. blir det mye å legge ut så mange linjer eller?", the owner, 2026-11-14).
-- Put together here, where the news is shown: what is kept and sent is a line each as before, and a
-- guildie's card still says their own kills and assists. An assist is heard when its fight ends and the
-- meter can be read - a minute on in the owner's screenshot, two at the most (Kills.lua) - so it joins the
-- kill on the same enemy up to KILL_JOIN seconds before it.
local KILL_JOIN = 150

--- Which lines of the feed are one kill: [index in the feed] = its group, { k = the kill's own line (nil
--- when the killing blow was nobody's we hear), h = the assists' lines, oldest first, p = their points
--- together, own = one of them is ours, at = the index of the latest of its lines, where it is told }. A
--- second kill on the same enemy, or a second line from the same guildie, starts a new one: they were
--- killed again.
local function KillGroups(feed)
    local groupOf, latest = {}, {}
    for i = #feed, 1, -1 do                        -- oldest first: a kill's line is heard before its assists
        local e = feed[i]
        if (e.kind == "K" or e.kind == "H") and e.n and e.who then
            local name = GK.Show(e.n)
            local g = latest[name]
            if not g or math.abs((e.t or 0) - g.t) > KILL_JOIN or (e.kind == "K" and g.k) or g.who[e.who] then
                g = { t = e.t or 0, h = {}, who = {}, p = 0 }
                latest[name] = g
            end
            if e.kind == "K" then g.k = e else g.h[#g.h + 1] = e end
            g.who[e.who] = true
            g.p = g.p + (e.p or 0)
            if LIB.IsMyStoredName(e.who) then g.own = true end
            g.at = i                               -- oldest first, so the last one written is the latest line
            groupOf[i] = g
        end
    end
    return groupOf
end

-- A line that says nothing: what a kill's lines other than its latest are read as (NewsItems). It has
-- no kind, so no words are found for it and no row made.
local UNSAID = {}

-- A death that ended a spree is told once, as the spree's end: "Bad Guy ended Sigrid's 6-kill spree" says the
-- death as well, and the death's own line under it read as one more death - two deaths stood as three lines
-- (the owner's screenshot, 2026-11-23: "slå sammen"). The end's line is written straight after its death's
-- (OnDeath, GK.RecordDeath), so its death is the line just older than it. As with a kill's lines (KillGroups),
-- what is kept and sent is a line each as before: only the page puts them together.
local function EndedDeaths(feed)
    local said = {}
    for i, e in ipairs(feed) do
        local d = feed[i + 1]
        if e.kind == "E" and d and d.kind == "D" and d.who == e.who and d.n == e.n then said[i + 1] = true end
    end
    return said
end

local function NewsItems(limit)
    local items = {}
    local feed = GK.Store().feed
    local groupOf, ended = KillGroups(feed), EndedDeaths(feed)
    -- In the Classic skin each name in a line is in its class's colour: the enemy's as the line has it, a
    -- guildie's as the leaderboard does, yours as you are (GK.InClass)
    local paint, board = GK.Classic(), GK.Store().board
    local myClass = paint and GK.ValidClass(select(2, UnitClass("player"))) or nil
    -- the orders got, by their target and the hunter, the latest first: a fulfilled order's line opens that
    -- order's card - who posted it, the bounty, where - and says its whole bounty, not the poster's part
    -- (by when it was got, as the line was written then; else the hunter's latest on that target, for a
    -- line whose time the poster's own copy of the order moved since)
    local gotAt, got = {}, {}
    for _, o in pairs(GK.Store().orders) do
        if o.doneBy and o.doneAt and (o.state == "d" or o.state == "p") then
            gotAt[o.n .. "|" .. o.doneAt] = o
            local k = o.n .. "|" .. o.doneBy
            if not got[k] or got[k].doneAt < o.doneAt then got[k] = o end
        end
    end
    local function OrderGot(e)
        return gotAt[tostring(e.n) .. "|" .. tostring(e.t)] or got[tostring(e.n) .. "|" .. tostring(e.who)]
    end
    for i, newest in ipairs(feed) do
        if limit and #items >= limit then break end   -- the guild window's tab asks for a line or ten
        -- A kill is told once, where the latest of its lines stands, in the words of the killing blow's
        -- line - or the first assist's, where the blow was nobody's we hear - with the others named after.
        local g = groupOf[i]
        local e, with = newest, nil
        if ended[i] then
            e = UNSAID                             -- the spree's end over it says it (EndedDeaths)
        elseif g and g.at ~= i then
            e = UNSAID
        elseif g then
            e = g.k or g.h[1]
            with = {}
            for _, h in ipairs(g.h) do
                if h ~= e then with[#with + 1] = h.who end
            end
        end
        -- your own news says You: your full name and surname first left "Critical Mango killed Seedkek..."
        -- no room for whom (the owner, 2026-11-06)
        local mine = e.who ~= nil and LIB.IsMyStoredName(e.who)
        local kind = (e.kind == "C" and e.au) and "AU" or e.kind
        local said = SAID[kind]
        local line, short, shortest, right, painted
        local function ClassOf(k)
            if k == e.n then return e.c end
            if LIB.IsMyStoredName(k) then return myClass end
            local b = board[k]
            return b and b.c
        end
        -- a name as a line says it, in its class's colour when tint is asked for (the Classic skin only)
        local function Named(text, k, tint) return tint and GK.InClass(text, ClassOf(k)) or text end
        if said then
            local function Who(n)
                if kind == "AU" then return mine and "Your" or (n .. "'s") end
                return mine and "You" or n
            end
            -- an order got together, or a kill: everyone who was there, the killing blow first (GK.WhoGotThem)
            local others = (kind == "F" and type(e.h) == "table" and e.h) or with
            local function Who2(show, tint)
                local names = { Named(Who(show(e.who)), e.who, tint) }
                for _, k in ipairs(others or {}) do
                    names[#names + 1] = Named(LIB.IsMyStoredName(k) and "you" or show(k), k, tint)
                end
                if #names == 1 then return names[1] end
                return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
            end
            -- the short form, for a line too long for its row (FillRow): first names only
            line = said:format(Who2(GK.Show), GK.Show(e.n))
            short = said:format(Who2(FirstName), FirstName(e.n))
            if paint then
                painted = { name = said:format(Who2(GK.Show, true), Named(GK.Show(e.n), e.n, true)),
                    short = said:format(Who2(FirstName, true), Named(FirstName(e.n), e.n, true)) }
            end
            -- The shortest, where even first names run past the row: you if you were in it, else whoever
            -- leads the line, and how many more. Three of us by first name cut the one name that mattered,
            -- whom: "Mezmerizing, you and Umulius killed Ade..." (the owner's screenshot, 2026-11-14).
            if others and #others > 0 then
                local you = mine
                for _, k in ipairs(others) do you = you or LIB.IsMyStoredName(k) end
                shortest = said:format((you and "You" or FirstName(e.who)) .. " +" .. #others, FirstName(e.n))
                if painted then
                    local lead = you and Named("You", LIB.Me(), true) or Named(FirstName(e.who), e.who, true)
                    painted.shortest = said:format(lead .. " +" .. #others, Named(FirstName(e.n), e.n, true))
                end
            end
        end
        -- A spree's news (GK.SpreeNews), each in words of its own: a milestone is about the guildie - their
        -- face, their record at a click, the tier's name at the right - and has no enemy in it; a spree ended
        -- and a tormentor put down are about the enemy, as every other line is.
        local under, face, sel
        if kind == "S" then
            local function Line(show, tint)
                return ("%s: %d kills in a row"):format(Named(mine and "You" or show(e.who), e.who, tint), e.s or 0)
            end
            line, short, right = Line(GK.Show), Line(FirstName), e.tr
            if paint then painted = { name = Line(GK.Show, true), short = Line(FirstName, true) } end
            local b = GK.Store().board[e.who]
            face = { key = e.who, rf = b and b.rf, sx = b and b.sx, c = b and b.c }
            sel = { kind = "record", key = e.who }
        elseif kind == "E" then
            local function Line(show, tint)
                return ("%s ended %s %d-kill spree"):format(Named(show(e.n), e.n, tint),
                    Named(mine and "your" or (show(e.who) .. "'s"), e.who, tint), e.s or 0)
            end
            line, short = Line(GK.Show), Line(FirstName)
            if paint then painted = { name = Line(GK.Show, true), short = Line(FirstName, true) } end
        elseif kind == "M" then
            local function Line(show, tint)
                return ("%s put an end to %s"):format(Named(mine and "You" or show(e.who), e.who, tint),
                    Named(show(e.n), e.n, tint))
            end
            line, short = Line(GK.Show), Line(FirstName)
            if paint then painted = { name = Line(GK.Show, true), short = Line(FirstName, true) } end
            under = ("had killed %d of us"):format(e.s or 0)
        end
        if kind == "K" or kind == "H" then
            -- what the kill was worth to the guild: everyone's points for it together
            local points = g and g.p or (e.p or 0)
            right = points > 0 and ("+%d"):format(points) or nil
        elseif kind == "F" or kind == "C" then
            -- the gold on the order, or nothing: an order with none said "honour" here (and one a death
            -- posted, AU, said nothing else), a word the owner did not want for it (2026-11-14). A fulfilled
            -- one says all of it, backers' shares too, and opens the order's own card.
            local o = kind == "F" and OrderGot(e)
            local gold = o and (GK.Pot(o)) or e.p or 0
            right = gold > 0 and GK.MoneyText(gold) or nil
            if o then sel = PosterSpec(e.n, o, o) end
        elseif kind == "T" then
            right = GK.MoneyText(e.p or 0)
        end
        if line then
            -- an order fulfilled in the page's other colour, the line and its bounty: among the lines of who
            -- killed whom it was one more of them, and the one a guildie who was not there looks for
            -- ("det er mer listene og oversikten", the owner, 2026-11-14). A spree's news the same.
            local accent = ACCENT[kind] and BLOOD or nil
            local bits = { under }
            if e.z then bits[#bits + 1] = e.z end
            bits[#bits + 1] = GK.Ago(e.t)
            local own = (g and g.own) or (e.who and LIB.IsMyStoredName(e.who)) or nil
            items[#items + 1] = { key = "n:" .. i, kind = kind, name = line, short = short, shortest = shortest, painted = painted,
                face = face or { key = e.n, c = e.c },
                right = right, sub = table.concat(bits, " - "), select = sel or PosterSpec(e.n, e),
                ts = e.t, own = own, ink = accent, rightColour = accent }
        end
    end
    return items, "Nothing heard yet. Kills, deaths and kill orders from everyone in your guild who runs Grudgekeeper "
        .. "show up here."
end

--- How far back a time is, for "in the last ...", rounded down so it never says more than is known: "minute",
--- "12 minutes", "hour", "5 hours", "3 days".
local function Span(t)
    local s = math.max(0, time() - (t or time()))
    if s < 2 * 60 then return "minute" end
    if s < 3600 then return ("%d minutes"):format(math.floor(s / 60)) end
    if s < 2 * 3600 then return "hour" end
    if s < 2 * GK.DAY then return ("%d hours"):format(math.floor(s / 3600)) end
    return ("%d days"):format(math.floor(s / GK.DAY))
end

-- The News's view: "guild", every line, or "mine", the lines you are in. Two links at the top as on Kill orders,
-- in place of the Only mine box: "i news, endre så "only mine" isteden er en tab som vi har på kill orders, så blir
-- det ikke så tomt i toppen heller" (the owner, 2026-12-01).
local newsView = "guild"

--- The News as its view stands: Mine keeps the lines you are in (a line's own: yours, or a kill you helped with).
local function NewsPageItems()
    local items, empty = NewsItems()
    if newsView ~= "mine" then return items, empty end
    local mine = {}
    for _, it in ipairs(items) do
        if it.own then mine[#mine + 1] = it end
    end
    -- none: how far back that is, the oldest line the News keeps (the feed is the latest first)
    local feed = GK.Store().feed
    local oldest = #mine == 0 and feed[#feed] and feed[#feed].t
    if oldest then
        return mine, ("Nothing of yours in the last %s. That is as far back as the News goes."):format(Span(oldest))
    end
    return mine, "Nothing of yours yet. Your kills, deaths and kill orders show up here as they happen."
end

--- The latest n lines of the guild's news, worded as the News page words them, the newest first.
function GK.LatestNews(n)
    return (NewsItems(n))
end

--- The leaderboard's resets-in text, after its links.
local function ResetText()
    local get = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset
    local ok, secs = false, nil
    if get then ok, secs = pcall(get) end
    local days = ok and type(secs) == "number" and not GK.Secret(secs) and math.ceil(secs / 86400) or nil
    return days and ("-  resets in " .. Plural(days, "day")) or ""
end

--- The Leaderboard's view: Public only while the public board is on (rule 7.3); turned off on it, back to This week.
local function LeaderView()
    if guildView == "public" and not (GK.PublicActive and GK.PublicActive()) then guildView = "week" end
    return guildView
end

--- The public leaderboard's Points heading: that its numbers are each player's own word, and what is checked
--- (PublicScores.lua, rule 6.4), from the numbers themselves.
local function PublicPointsHelp()
    local top = 0
    for _, v in pairs(GK.POINTS) do top = math.max(top, v) end
    local most = top + GK.REVENGE_BONUS + GK.AVENGE_BONUS
    return {
        "Self-reported",
        "Each player on the public board reports their own score for the week. Nobody can check it.",
        ("Grudgekeeper hides scores that can't be true: more than %d points per kill or %d per assist, a number that "
            .. "goes down, or one that grows faster than anyone can play."):format(most + GK.ORDER_BONUS, most - GK.ASSIST_LESS),
    }
end

--- How points are counted, for the Points heading's tooltip: from the numbers themselves (Core.lua), so it
--- can't say what they no longer are. The news letter left the numbers out to read like him talking, and
--- sends the reader here.
local function PointsHelp()
    if LeaderView() == "public" then return PublicPointsHelp() end
    local P = GK.POINTS
    return {
        "How points are counted",
        ("A kill: green %d, yellow %d, orange %d, red %d, grey %d."):format(P.green, P.yellow, P.orange, P.red,
            P.grey),
        ("Revenge +%d. Avenging a guildie +%d, in a later fight than the one they fell in."):format(
            GK.REVENGE_BONUS, GK.AVENGE_BONUS),
        ("The target of a kill order +%d."):format(GK.ORDER_BONUS),
        ("The same player counts %d times a day, then nothing."):format(GK.REPEATS),
        ("An assist: the kill's points less %d, but at least 1 if the kill gives any."):format(GK.ASSIST_LESS),
        "A kill streak counts no grey kill and none farmed, whatever they give.",
    }
end

--- The ledger's pages, in tab order; other files add theirs with GK.AddLedgerPage. A page is
--- { name, items = fn -> items, empty text, headings, sub = fn(items, all) -> text, links = fn -> { { text,
--- on, click } }, linksTail = fn -> text, sortable, max, side, add, icon, default = fn(items) -> the row chosen
--- when none is }. max: a sortable page with no section headings lists at most this many rows (GK.SortItems), or
--- fn -> that many or nil, for a page whose views differ; all, to sub, is how many there were before it. foot:
--- fn -> a line at the foot of the list, left of the page count, or nil. icon: the texture on its tab folded,
--- down the frame's side.
--- onlyMine: fn -> whether Only mine shows and counts as the page stands (MineShown). versus: fn -> the guild
--- whose versus page stands where the card would, or nil. views, setView, getView: a page whose rows differ
--- by view, for what looks for someone's row (RowAtHome); keepView: it looks in the view that is up first.
--- headings: the column headings over the table, { text, x, justify, sort, tip, help }: a heading with a sort
--- (an item field: "name", or a number, the biggest first) sorts the page when clicked, and tip finishes
--- "Sort by ..." in its tooltip. help: fn -> lines its tooltip starts with, the first as a title, sorting
--- or not. At most HEADS headings a page. sortable: the headings sort and Only mine shows. links: ink links under
--- the title. add: the page's own action, top right - { text, kind } opens the who-picker (Pick.lua) for
--- that kind. side: "right" puts the tab over the right page in the open book (the friendly lists);
--- anything else is over the left page. Folded, the page's group hangs down the frame's side. A page with links and a sub
--- line has the sub text after the links, on their line.
GK.LedgerPages = {
    -- no heading row, no line under the title and nothing to sort by: the list starts right under the
    -- title and has a row more (ListFrame). In its own order: what was got lately, the gold, the rest.
    { name = "Kill orders", items = OrderItems, icon = MEDIA .. "mark", headings = {},
      add = { text = "Post a kill order", kind = "order" },
      setView = function(view) ordersPage.view = view end,
      -- who sees it (PageTag): Mine mixes the guild's and the public board's, so it has none
      tag = function()
          if ordersPage.view == "public" then return "PUBLIC" end
          if ordersPage.view == "mine" then return nil end
          return "GUILD ONLY"
      end,
      links = function()
          -- Public only while the public board is on (rule 7.3); turned off on it, the page goes back to Guild
          local public = GK.PublicActive ~= nil and GK.PublicActive()
          if ordersPage.view == "public" and not public then ordersPage.view = "guild" end
          local v = ordersPage.view
          local links = { { text = "Guild", on = v == "guild", click = function() ordersPage.view = "guild" end } }
          if public then
              links[#links + 1] = { text = "Public", on = v == "public", click = function() ordersPage.view = "public" end }
          end
          links[#links + 1] = { text = "Mine", on = v == "mine", click = function() ordersPage.view = "mine" end }
          links[#links + 1] = { text = "Done", on = v == "done", click = function() ordersPage.view = "done" end }
          return links
      end,
      -- Rules at the tabs' right end, on Public (2026-12-05)
      rules = function() return ordersPage.view == "public" end,
      -- the sort box in the bottom left (SortBox): Most gold, its own order, or Newest. Not on Done, whose line stands
      -- there, nor over no orders at all
      picker = function(listed)
          if ordersPage.view == "done" or listed == 0 then return nil end
          return SortBox("Kill orders")
      end,
      -- under the list, so nobody takes Done for all there is; and under Public, that a stranger's claim is their word
      -- (rule 4.1: "You decide whether to pay", the design's line on the Public view, asked for on #47 by Daniel,
      -- 2026-12-01)
      foot = function()
          if ordersPage.view == "public" then return "A claim is the claimer's word. You decide whether to pay." end
          if ordersPage.view ~= "done" then return nil end
          return "Kill orders the guild got in the last week. The open ones are under Guild."
      end,
      -- with no open order, your own record rather than a blank page; otherwise the first open order
      default = function(items)
          if #items > 0 then return nil end
          return { key = "me", select = { kind = "record", key = LIB.Me() } }
      end },
    -- The leaderboard, in its place so what opens it by number (GK.OpenWindow(2)) still finds it. The News was a view of
    -- it from 2026-11-29 (#16) until it got its tab back (the owner, 2026-12-01: "jeg tror jeg vil ha News tab
    -- tilbake"). No Only mine and no max: the board keeps you under its top BOARD_MAX at your own place (BoardItems), and
    -- its headings sort nothing. The first row is chosen by itself.
    -- Public (rule 7.2): this week's public leaderboard (PublicScores.lua, PublicBoard.lua), after All time while the
    -- public board is on (rule 7.3), with the line it stands under at its foot (rule 6.2).
    { name = "Leaderboard", icon = MEDIA .. "rank_1", sortable = true,
      views = { "week", "all" },                            -- where a guildie's card looks (GK.ShowInLedger)
      keepView = true,                                      -- ...the one that is up first (RowAtHome)
      setView = function(view) guildView = view end,
      getView = function() return LeaderView() end,
      tag = function() return LeaderView() == "public" and "PUBLIC" or "GUILD ONLY" end,       -- PageTag
      onlyMine = function() return false end,
      pinMine = true,                                       -- your row at the foot of every page it is not on (Refresh)
      -- the items come first in a refresh (Refresh), so their LeaderView puts Public back to This week for the rest
      items = function()
          if LeaderView() == "public" then return GK.PublicBoardItems() end
          return BoardItems()
      end,
      headings = function()
          return { { "#", 12 }, { "Name", NAME_X_RANKED + 4 }, { "K", BOARD_K, "CENTER" }, { "D", BOARD_D, "CENTER" },
              { "A", BOARD_A, "CENTER" }, { "Points", COL_RIGHT, "RIGHT", nil, nil, PointsHelp } }
      end,
      links = function()
          local view = LeaderView()
          local links = { { text = "This week", on = view == "week", click = function() guildView = "week" end },
                          { text = "All time", on = view == "all", click = function() guildView = "all" end } }
          if GK.PublicActive and GK.PublicActive() then
              links[#links + 1] = { text = "Public", on = view == "public", click = function() guildView = "public" end }
          end
          return links
      end,
      rules = function() return LeaderView() == "public" end,           -- Rules at the tabs' right end (2026-12-05)
      -- Public says when it resets at its foot, after the line it stands under (rule 6.2)
      foot = function()
          if LeaderView() ~= "public" then return nil end
          local reset = ResetText():gsub("^%-%s+r", "R")
          return "Just for fun. Scores are self-reported." .. (reset ~= "" and (" " .. reset .. ".") or "")
      end,
      -- the week alone resets ("fjern resets in 3 days fra all time", the owner, 2026-11-22)
      linksTail = function() return guildView == "week" and ResetText() or "" end },
    -- The list you made, and only that: no row gets here but by your click (DeathListItems). All of it, however
    -- many turns of the page, so no max.
    -- The Death Note since 2026-11-24, the Death list before: "kanskje kalle det Death Note isteden for Death List som
    -- en homage til animeen" (the owner), who picked the line under its title of four in our own words.
    -- nudge: on a second character of the account, one time for the account, the line and glowing button that
    -- offer one Death Note for them all (docs/alt-sync.md D1). Its panel takes the rows' place while open.
    -- The sort box in its bottom left since 1.17.0 (SortBox): "Any chance to give an option to make the Death Note
    -- names appear in chronological order, as in last time we fought or got killed?" (a player on CurseForge,
    -- 2026-12-09). None over an empty Death Note.
    { name = "Death Note", headings = {},
      picker = function(listed) return listed > 0 and SortBox("Death Note") or nil end,
      nudge = function() return GK.ShowAltNudge ~= nil and GK.ShowAltNudge() end,
      items = DeathListItems,
      icon = ICONS .. "Ability_Hunter_SniperShot",          -- the hunter's mark: marked to be hunted
      add = { text = "Add someone", kind = "track" },
      add2 = { text = "Add guild", kind = "trackguild" },     -- a second button, left of the first (page.add2)
      tag = function() return "ONLY YOU" end,        -- PageTag: never sent, kept for this account's characters alone
      sub = function() return "The one whose name is written here shall die." end,
      default = function(items)
          if #items > 0 then return nil end
          return { key = "me", select = { kind = "record", key = LIB.Me() } }
      end },
    -- What came by itself, Most wanted until 2026-11-22: who killed you, who killed the guild, and the guild on
    -- watch while one is, with the versus page where the profile would be. Each view its own headings.
    { name = "Grudges", sortable = true, max = LIST_MAX, icon = ICONS .. "Ability_DualWield",
      views = { "me", "killed" },                           -- where a card opened from outside looks (GK.ShowInLedger)
      setView = function(view) grudgesView = view end,
      getView = function() return grudgesView end,
      tag = function() return "GUILD ONLY" end,      -- PageTag: every view of it
      items = function()
          local view, guild = GrudgesView()
          if view == "guild" then
              if guild then return GuildItems(guild) end
              return {}, "No guild tracked yet. " .. (GK.CanWatchGuild and GK.CanWatchGuild()
                  and "Track one with the button at the top, or right-click one of their players."
                  or "An officer or the guild master can track an enemy guild.")
          end
          if view == "killed" then return WantedItems() end
          return KilledMeItems(GrudgesWho())
      end,
      -- whose grudges, on Killed me alone: Killed us and Versus are the guild's and cover everyone (D3)
      picker = function()
          if not AltSwitchShown() then return nil end
          local who = GrudgesWho()
          local options = { { "me", "This character" }, { "all", "All my characters" } }
          local label = who == "all" and "All my characters" or "This character"
          for _, e in ipairs(GK.AltsOnSide()) do
              if e.key ~= GK.MyAltKey() then
                  options[#options + 1] = { e.key, e.name }
                  if who == e.key then label = e.name end
              end
          end
          return { text = label, options = options, on = who, pick = function(v)
              if v == "me" or v == "all" then
                  GK.db.altView, grudgesWho = v, nil
              else
                  grudgesWho = v
              end
          end }
      end,
      headings = function()
          local view, guild = GrudgesView()
          if view == "guild" then
              if not guild then return {} end                  -- no rows, so nothing to head
              return { { "Name", 48, nil, "name", "name, A to Z" },
                  { "We killed", COL1, "CENTER", "them", "how often we killed them" },
                  { "Killed us", COL_RIGHT, "RIGHT", "killed", "how often they killed us" } }
          end
          -- each grudge says its own score, in an order of its own (KilledMeItems)
          if view == "me" then return {} end
          return { { "Name", 48, nil, "name", "name, A to Z" },
              { "Killed us", COL1, "CENTER", "killed", "how often they killed us" },
              { "Kill order", COL_RIGHT, "RIGHT", "bounty", "kill order, the most gold first" } }
      end,
      onlyMine = function()
          local on, guild = GuildView()
          return on and guild ~= nil
      end,
      versus = function()                                   -- the guild to draw the versus page of, "" with none
          local on, guild = GuildView()
          if on then return guild or "" end
          return nil
      end,
      -- on Versus an officer's button is the tracking: all of it is here ("ha hele guild tracking greia på
      -- grudges", the owner, 2026-11-22)
      add = function()
          local on, guild = GuildView()
          if on and GK.CanWatchGuild and GK.CanWatchGuild() then
              return { text = guild and "Track another" or "Track a guild", kind = "guild" }
          end
          return { text = "Post a kill order", kind = "order" }
      end,
      links = function()
          local view, guild = GrudgesView()
          local out = { { text = "Killed me", on = view == "me", click = function() grudgesView = "me" end },
              { text = "Killed us", on = view == "killed", click = function() grudgesView = "killed" end } }
          -- never the guild's name: of up to 24 letters it ran off the page on two views and was cut to
          -- "WARDENS OF ..." beside Only mine on the third ("lange guild navn kan gjøre det problematisk i
          -- headeren", the owner, 2026-11-22). The name is on the mouse here and on its banner.
          out[3] = { text = "Versus", tip = guild, on = view == "guild", click = function() grudgesView = "guild" end }
          return out
      end,
      default = function(items)
          if #items > 0 then return nil end
          return { key = "me", select = { kind = "record", key = LIB.Me() } }
      end },
    -- The News, a tab of its own again after three days as a view of the Leaderboard (#16): "jeg tror jeg vil ha News tab
    -- tilbake" (the owner, 2026-12-01). What happened in the guild, the latest first; the kill orders got stay under
    -- Kill orders' Done, where #16 put them. Guild and Mine at the top the same day, in place of Only mine (newsView).
    { name = "News", sortable = true, max = LIST_MAX, icon = ICONS .. "INV_Scroll_03",
      tag = function() return "GUILD ONLY" end,      -- PageTag: Mine's lines go to the guild too
      onlyMine = function() return false end,               -- Mine is a view of its own
      setView = function(view) newsView = view == "mine" and "mine" or "guild" end,
      getView = function() return newsView end,
      items = NewsPageItems,
      links = function()
          return { { text = "Guild", on = newsView ~= "mine", click = function() newsView = "guild" end },
                   { text = "Mine", on = newsView == "mine", click = function() newsView = "mine" end } }
      end,
      headings = { { "What happened", 48 } } },
    -- your own page: your card on the right, opened by itself (your row is the first). A step apart with Karma since
    -- 2026-12-01 ("flytt tab You bort ved Karma", the owner), where it was the last of the enemy's side. Past the first
    -- two, so nothing opened by number moves (GK.AddLedgerPage).
    -- No tag: your record goes to the guild, and with the public board on your week goes to it too, which its line says
    -- (the design's "You's sub line adds 'your week is on the public board too'").
    { name = "You", items = YouItems, headings = {}, icon = ICONS .. "Ability_Warrior_BattleShout", side = "right",
      sub = function()
          if GK.PublicActive and GK.PublicActive() then return "Your record; your week is on the public board too" end
          return "Your record, and what you did lately"
      end },
}

--- Adds a page, after the ledger's own unless def.before names the page (by its name) to sit in front of;
--- a name nobody has goes last. Only before the book is first built: the tabs are made then. Pages are
--- opened by number only for the first two (GK.OpenWindow(1), (2): Kill orders and Guild), so a
--- page put at 4 or later moves nothing that is opened by number - find a page by its def, not its index.
function GK.AddLedgerPage(def)
    assert(not win, "GK.AddLedgerPage: the ledger is already built")
    for i, page in ipairs(GK.LedgerPages) do
        if def.before and page.name == def.before then
            table.insert(GK.LedgerPages, i, def)
            return
        end
    end
    table.insert(GK.LedgerPages, def)
end

--- What a page is sorted by: the sort of the heading clicked last on it (GK.db.sortBy[page name]), or nil
--- for the page's own order - also when the saved one is no heading of the page (any more).
function GK.SortKey(page)
    local key = page and page.sortable and GK.db.sortBy and GK.db.sortBy[page.name]
    if key == nil then return nil end
    for _, h in ipairs(Headings(page)) do
        if h[4] == key then return key end
    end
    return nil
end

--- A click on a heading: sort the page by it, or, clicked again, back to the page's own order.
function GK.SortBy(page, key)
    if type(GK.db.sortBy) ~= "table" then GK.db.sortBy = {} end
    GK.db.sortBy[page.name] = (GK.SortKey(page) ~= key) and key or nil
end

--- A page's rows in the order its clicked heading asks for, and only yours with GK.db.mineOnly; the page's
--- own order, without Only mine, is left alone. Each section is sorted on its own, under its heading: the
--- open kill orders among themselves, the closed ones folded under theirs - sorted together, a FULFILLED
--- stood among the open orders ("sortering i kill orders burde ikke ta med fulfulled og withdrawn", the
--- owner, 2026-11-10; that page has had no headings to sort by since 2026-11-14, and the rule stands for
--- any page of sections). A heading Only mine left with no rows goes. Names go A to Z, numbers the biggest
--- first; ties go A to Z. A page with a max keeps that many, the first in its own order, after Only mine and
--- before the sort: Killed us by name is still the 25 who killed us most, A to Z, and Only mine finds yours
--- if they are 40th. Returns a new list, or the same one untouched, and how many rows
--- it had before the max.
--- The rows whose name holds what was typed in the search box (#75), in any case and as plain text, not a pattern. A
--- heading goes with its rows, and goes when none is left under it. It runs before GK.SortItems, so a page with a max
--- finds the 40th as well as the first 25.
function GK.SearchItems(items, text)
    if type(text) ~= "string" or text == "" then return items end
    local want, out, head = text:lower(), {}, nil
    for _, it in ipairs(items) do
        if it.header then
            head = it
        elseif (it.name or ""):lower():find(want, 1, true) then
            if head then
                out[#out + 1] = head
                head = nil
            end
            out[#out + 1] = it
        end
    end
    return out
end

function GK.SortItems(items, page)
    local key, mineOnly = GK.SortKey(page), GK.db.mineOnly == true and MineShown(page)
    local max = page and page.max
    if type(max) == "function" then max = max() end
    if not (page and page.sortable) or (not key and not mineOnly and not max) then return items, #items end
    -- the sections: the rows before the first heading, then each heading with the rows under it
    local section, at, all = { rows = {} }, {}, 0
    local sections = { section }
    for _, it in ipairs(items) do
        if it.header then
            section = { head = it, rows = {} }
            sections[#sections + 1] = section
        elseif not mineOnly or it.own or it.mine then
            all = all + 1
            if not max or all <= max then
                section.rows[#section.rows + 1] = it
                at[it] = all
            end
        end
    end
    local function SortName(it) return (it.name or ""):lower() end
    local function Before(a, b)
        if key ~= "name" then
            local x, y = tonumber(a[key]) or 0, tonumber(b[key]) or 0
            if x ~= y then return x > y end
        end
        local na, nb = SortName(a), SortName(b)
        if na ~= nb then return na < nb end
        return at[a] < at[b]                   -- table.sort needs a strict order, or it can error
    end
    local out = {}
    for _, s in ipairs(sections) do
        if key then table.sort(s.rows, Before) end
        if s.head and (#s.rows > 0 or not mineOnly) then out[#out + 1] = s.head end
        for _, it in ipairs(s.rows) do out[#out + 1] = it end
    end
    return out, all
end

-- ---------------------------------------------------------------------------
-- The detail: what the right page (or the turned page) shows
-- ---------------------------------------------------------------------------
--- The card for a selected row. A closed order says so, and what you still owe on it.
local function DetailCard(spec)
    if not spec then return nil end
    if spec.kind == "card" then return spec.make() end
    if spec.kind == "record" then
        local d = GK.RecordCard(spec.key, spec.unit, spec.public)    -- public: from the Public leaderboard
        if d then d.buttons = {} end            -- its one button opens the leaderboard: we are in it
        return d
    end
    local d = GK.PosterCard(spec.t, true)
    local o = spec.order
    if o and o.state ~= "o" then
        local word = STATE_WORD[o.state] or "CLOSED"
        local rows = { { "Closed", ("%s%s, %s"):format(word:sub(1, 1) .. word:sub(2):lower(),
            o.doneBy and (" by " .. GK.WhoGotThem(o.doneBy, o.helpers)) or "", GK.Ago(o.paidAt or GK.KilledAt(o))) } }
        -- where they were got, the bounty it carried, who posted it and why: what a guildie who was not
        -- there asks, from the news line of it ("når man trykker på den linjen i news så burde det være mer
        -- info om hvem som la ut kill order, for hvor mye og slikt", the owner, 2026-11-16)
        if o.doneZone and o.doneZone ~= "" and o.state ~= "x" and o.state ~= "e" then
            rows[#rows + 1] = { "Where", o.doneZone }
        end
        local pot, backers = GK.Pot(o)
        local givers = backers + ((o.reward or 0) > 0 and 1 or 0)
        rows[#rows + 1] = { "Bounty", pot > 0 and ("%s from %s"):format(GK.Coins(pot), Plural(givers, "guildie"))
            or "None" }
        local byMe = LIB.IsMyStoredName(o.by)
        local poster = byMe and "You" or GK.Show(o.by)
        if o.auto then poster = (byMe and "Your" or (poster .. "'s")) .. " death" end
        rows[#rows + 1] = { "Posted by", ("%s, %s"):format(poster, GK.Ago(o.t)) }
        if o.note and o.note ~= "" then rows[#rows + 1] = { "Why", o.note } end
        -- what we owe on it: a part to each hunter, the bounty shared (GK.Owed)
        local owe = {}
        for _, e in ipairs(GK.Owed()) do
            if e.o == o then owe[#owe + 1] = ("%s %s"):format(GK.Show(e.to), GK.MoneyText(e.share)) end
        end
        local oweRow
        if #owe > 0 then
            oweRow = { "You owe", ("%s - mail or trade it, and it is marked paid."):format(#owe == 1 and owe[1]
                or (table.concat(owe, ", ", 1, #owe - 1) .. " and " .. owe[#owe])) }
            rows[2] = oweRow
            d.buttons = { { "Mark as paid", function() GK.PayShare(o) end } }
        end
        -- yours to tell, by your kill or with you there: here too, since a read letter is gone (GK.TellOrder)
        if GK.CanTellOrder(o) then
            d.buttons = { { "Tell the guild", function() GK.TellOrder(o) end }, d.buttons and d.buttons[1] }
        end
        -- A row under Done (#16): the card is what was got, as the mockup has it - when over the name, who got
        -- them under it, then the bounty, when and how many helped, the order and its pot. The target's own
        -- score and History are a click away on any other page of theirs.
        if spec.done and (o.state == "d" or o.state == "p") and o.doneBy then
            local rich = d.rich
            local ago = AgoShort(GK.KilledAt(o))
            rich.kicker = "Done - " .. ago:gsub("^(%d+)(%a)", "%1 %2")              -- "DONE - 2 H AGO"
            rich.sub = "Got by " .. (LIB.IsMyStoredName(o.doneBy) and "you" or GK.Show(o.doneBy))
            if o.doneZone and o.doneZone ~= "" then
                rich.info = (rich.info and rich.info ~= "" and (rich.info .. " - ") or "") .. o.doneZone
            end
            local helped = #GK.Hunters(o) - 1
            rich.tiles = {
                { pot > 0 and GK.Coins(pot) or "None", "Bounty",
                    givers > 0 and ("from %s"):format(Plural(givers, "guildie")) or "no gold on it" },
                { ago == "now" and "now" or (ago:gsub(" ago$", "")), "Got", ago == "now" and "just now" or "ago" },
                { tostring(helped), "Helped", "in the group" },
            }
            local order = {}
            if oweRow then order[1] = oweRow end
            order[#order + 1] = { "Posted by", ("%s, %s"):format(poster, GK.Ago(o.t)) }
            if o.note and o.note ~= "" then order[#order + 1] = { "Why", o.note } end
            rich.sections = { { head = "The order", kind = "facts", rows = order } }
            local potRows = GK.PotRows(o)
            if potRows then rich.sections[2] = { head = "The pot", kind = "facts", rows = potRows } end
            return d
        end
        -- the order's own section first, and the kicker says it is over ("ORDER FULFILLED") - unless a
        -- newer order on them is open, which keeps its own WANTED and its own section
        local open = d.title == "WANTED"
        -- with a newer order open, this one after that one's order and pot, before the History
        local at = 1
        if open then
            at = #d.rich.sections + 1
            for i, sec in ipairs(d.rich.sections) do
                if sec.head == "History" then
                    at = i
                    break
                end
            end
        end
        table.insert(d.rich.sections, at,
            { head = open and "An earlier order" or "The order", kind = "facts", rows = rows })
        -- who put what in it, and who has paid: only when it is the order the card is about, so the
        -- newer order's pot and the History keep their room
        local pot = not open and GK.PotRows(o)
        if pot then table.insert(d.rich.sections, at + 1, { head = "The pot", kind = "facts", rows = pot }) end
        if not open then d.rich.kicker = "Order " .. word:lower() end
    end
    return d
end

--- "All time: 31 kills, 12 deaths." reads as a two-column row: a short label, then the rest.
local function Split(line)
    local head = line:match("^([^:,]+):$")              -- a heading over the lines under it: "Shame:"
    if head and #head <= 14 then return head, "" end
    local label, value = line:match("^([^:,]+): (.+)$")
    if label and #label <= 14 then return label, value end
    return nil, line
end

-- ---------------------------------------------------------------------------
-- Building the book
-- ---------------------------------------------------------------------------
--- A round portrait in the bronze ring (Letters.lua, shared with the sheets' heads).
local MakePortrait = GK.MakePortrait

local Refresh                -- below; the rows and buttons call it

-- ---------------------------------------------------------------------------
-- The versus page: the right page of Grudges' view of the guild on watch
-- ---------------------------------------------------------------------------
-- "så en stilig statisk oversikt ... som bruker hele sida til å vise versus guilden", the list on the left and
-- this on the right, then "jeg liker både score og latest fight" (the owner, 2026-11-22), drawn first
-- (art/mockups/versus). Two of the client's own war banners (Forever's character creation), each side's in its
-- faction's colour, with the score and the top killer on them, and the latest four fights under them.
-- A banner is cut out of its one texture: the cloth above its first hole, stretched to hold the words, and the
-- torn point under them. The holes stood behind the top killer's name on the Horde's ("litt vanskelig å se
-- teksten på horde siden, kanskje hullene i banneret", the owner), so no word stands lower than the cloth, and
-- every word on a banner is cream or gold whatever the class: Shaman blue is 2.8 to 1 on the red.
-- In a block: the file is near Lua 5.1's 200 locals.
do
    local W, H, POINT, FADE, EDGE = 160, 304, 92, 18, 0.035
    local CLOTH_END, POINT_FROM = 1000 / 1588, 1190 / 1588       -- in the atlas's own height
    local X_OURS, X_THEIRS = 86, 282
    local CREAM, BRASS = { 0.957, 0.894, 0.757 }, { 1, 0.82, 0 }
    local FIGHTS, FIGHT_TOP, FIGHT_H = 4, 331, 38
    local BACK_ROOM = 22                                         -- folded, the way back over the banners
    local ALLIANCE = { flag = "charactercreate-factionflag-alliance", logo = "charcreatetest-logo-alliance",
        ink = { 0.11, 0.27, 0.51 }, onDark = { 0.45, 0.66, 1 } }
    local HORDE = { flag = "charactercreate-factionflag-horde", logo = "charcreatetest-logo-horde",
        ink = { 0.52, 0.08, 0.055 }, onDark = { 1, 0.38, 0.32 } }

    --- Our side, then theirs.
    local function Sides()
        if UnitFactionGroup and UnitFactionGroup("player") == "Horde" then return HORDE, ALLIANCE end
        return ALLIANCE, HORDE
    end

    --- Each side's colour on the page as the skin has it, ours first.
    function Versus.Inks()
        local ours, theirs = Sides()
        if GK.Classic() then return ours.onDark, theirs.onDark end
        return ours.ink, theirs.ink
    end

    local function OurName()
        if GK.shotGuild then return GK.shotGuild end            -- the screenshot mode's made-up guild (Shots.lua)
        local name = GetGuildInfo and GetGuildInfo("player")
        if type(name) == "string" and name ~= "" and not GK.Secret(name) then return name end
        return "Us"
    end

    --- One banner, its top at the body's, its middle at x.
    local function Banner(body, x, side)
        local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(side.flag)
        local file = info and (info.file or info.filename)
        local left, top, over = x - W / 2, H - POINT, H - POINT + FADE
        local cloth = {}
        if file and info.leftTexCoord then
            local l, r, t, b = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
            -- x and v are shares of the banner's width and of the art's height; y is down the page
            local function Part(sub, x0, x1, y0, y1, v0, v1, atTop, atFoot)
                local tex = body:CreateTexture(nil, "ARTWORK", nil, sub)
                tex:SetTexture(file)
                tex:SetTexCoord(l + (r - l) * x0, l + (r - l) * x1, t + (b - t) * v0, t + (b - t) * v1)
                tex:SetSize(W * (x1 - x0), y1 - y0)
                tex:SetPoint("TOPLEFT", body, "TOPLEFT", left + W * x0, -y0)
                if atTop then
                    tex:SetGradient("VERTICAL", CreateColor(1, 1, 1, atFoot), CreateColor(1, 1, 1, atTop))
                end
                cloth[#cloth + 1] = tex
            end
            local upper = CLOTH_END * top / over
            local lower = POINT_FROM + (1 - POINT_FROM) * FADE / POINT
            Part(0, 0, 1, 0, top, 0, upper)
            -- where they meet the point fades in over the cloth, whose middle stays whole under it; only its
            -- edges, and the shadow outside them, fade out
            Part(0, EDGE, 1 - EDGE, top, over, upper, CLOTH_END)
            Part(0, 0, EDGE, top, over, upper, CLOTH_END, 1, 0)
            Part(0, 1 - EDGE, 1, top, over, upper, CLOTH_END, 1, 0)
            Part(1, 0, 1, top, over, POINT_FROM, lower, 0, 1)
            Part(1, 0, 1, over, H, lower, 1)
        else
            local tex = body:CreateTexture(nil, "ARTWORK")
            tex:SetAtlas(side.flag)
            tex:SetSize(W, H)
            tex:SetPoint("TOPLEFT", body, "TOPLEFT", left, 0)
            cloth[1] = tex
        end
        local logo = body:CreateTexture(nil, "OVERLAY", nil, 1)
        logo:SetAtlas(side.logo)
        logo:SetSize(54, 64)
        logo:SetPoint("CENTER", body, "TOPLEFT", x, -36)
        -- these keep their colours in either skin, so never GK.Ink
        local function Word(y, font, size, colour)
            local fs = body:CreateFontString(nil, "OVERLAY", nil)
            GK.SetFont(fs, font, size)
            fs:SetTextColor(colour[1], colour[2], colour[3])
            fs:SetShadowColor(0, 0, 0, 1)
            fs:SetShadowOffset(1, -1)
            fs:SetWordWrap(false)
            fs:SetPoint("CENTER", body, "TOPLEFT", x, -y)
            return fs
        end
        local banner = { cloth = cloth, side = side,
            name = Word(81, GK.TITLE_FONT, 21, BRASS),
            score = Word(119, GK.TITLE_FONT, 56, CREAM),
            kills = Word(155, GK.TEXT_FONT, 10, CREAM),
            label = Word(176, GK.TEXT_FONT, 10, BRASS),
            who = Word(194, GK.TEXT_FONT, 14, CREAM),
            count = Word(211, GK.TEXT_FONT, 11, CREAM) }
        banner.kills:SetText("KILLS")
        banner.label:SetText("TOP KILLER")
        local line = body:CreateTexture(nil, "OVERLAY", nil, 1)
        line:SetColorTexture(BRASS[1], BRASS[2], BRASS[3], 0.55)
        line:SetSize(84, 1)
        line:SetPoint("CENTER", body, "TOPLEFT", x, -165)
        return banner
    end

    --- The text in the font, stepping down until it fits the width.
    local function Fit(fs, words, font, size, width)
        GK.SetFont(fs, font, size)
        fs:SetText(words)
        while size > 9 and TextWidth(fs) > width do
            size = size - 1
            GK.SetFont(fs, font, size)
        end
    end

    local function FightRow(body, i)
        local f = CreateFrame("Frame", nil, body)
        f:SetSize(360, FIGHT_H)
        f:SetPoint("TOPLEFT", body, "TOPLEFT", 4, -(FIGHT_TOP + (i - 1) * FIGHT_H))
        f.stripe = f:CreateTexture(nil, "BACKGROUND")
        f.stripe:SetAllPoints()
        Paint(f.stripe, "stripe")
        f.stripe:SetShown(i % 2 == 1)
        f.bar = f:CreateTexture(nil, "ARTWORK")
        f.bar:SetSize(4, 30)
        f.bar:SetPoint("LEFT", 2, 0)
        f.face = MakePortrait(f, 32)
        f.face.tex:SetPoint("CENTER", f, "LEFT", 26, 0)
        f.line = f:CreateFontString(nil, "ARTWORK")
        Ink(f.line, INK, TEXT_FONT, 13)
        f.line:SetPoint("TOPLEFT", 48, -5)
        f.line:SetJustifyH("LEFT")
        f.line:SetWordWrap(false)
        f.zone = f:CreateFontString(nil, "ARTWORK")
        Ink(f.zone, FADED, TEXT_FONT, 10)
        f.zone:SetPoint("TOPLEFT", 48, -22)
        f.zone:SetWidth(220)
        f.zone:SetJustifyH("LEFT")
        f.zone:SetWordWrap(false)
        f.when = f:CreateFontString(nil, "ARTWORK")
        Ink(f.when, FADED, TEXT_FONT, 10)
        f.when:SetPoint("TOPRIGHT", -10, -22)
        return f
    end

    --- The page, made the first time a guild on watch is looked at, over the card's own place.
    function Versus.Build(book, detail, back)
        local page = CreateFrame("Frame", "GrudgekeeperVersus", book)
        page:SetFrameLevel(detail:GetFrameLevel())
        page:SetAllPoints(detail)                    -- the card's rect, also while the card is hidden
        page:Hide()
        page.back = CreateFrame("Button", nil, page)
        page.back:SetSize(220, 16)
        page.back:SetPoint("TOPLEFT", 10, -4)
        page.back.text = page.back:CreateFontString(nil, "ARTWORK")
        Ink(page.back.text, BLOOD, TEXT_FONT, 12)
        page.back.text:SetPoint("LEFT")
        page.back.text:SetText("\194\171 Back to grudges")
        page.back:SetScript("OnClick", back)
        local body = CreateFrame("Frame", nil, page)
        body:SetSize(PAGE_W, PAGE_H)
        body:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
        page.body = body
        local ours, theirs = Sides()
        page.ours, page.theirs = Banner(body, X_OURS, ours), Banner(body, X_THEIRS, theirs)
        local clash = body:CreateTexture(nil, "OVERLAY", nil, 2)
        clash:SetAtlas("Start-VersusSplash")
        clash:SetSize(96, 94)
        clash:SetPoint("CENTER", body, "TOPLEFT", 184, -122)
        page.vs = body:CreateFontString(nil, "OVERLAY")
        GK.SetFont(page.vs, GK.TITLE_FONT, 29)
        page.vs:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
        page.vs:SetShadowColor(0, 0, 0, 1)
        page.vs:SetShadowOffset(1, -1)
        page.vs:SetPoint("CENTER", body, "TOPLEFT", 184, -123)
        page.vs:SetText("VS")
        page.verdict = body:CreateFontString(nil, "ARTWORK")
        Ink(page.verdict, BLOOD, TITLE_FONT, 19)
        page.verdict:SetPoint("CENTER", body, "TOPLEFT", PAGE_W / 2, -298)
        page.verdict:SetWordWrap(false)
        page.latest = body:CreateFontString(nil, "ARTWORK")
        Ink(page.latest, FADED, TEXT_FONT, 10)
        page.latest:SetPoint("LEFT", body, "TOPLEFT", 12, -320)
        page.latest:SetText("LATEST FIGHTS")
        page.since = body:CreateFontString(nil, "ARTWORK")
        Ink(page.since, FADED, TEXT_FONT, 9)
        page.since:SetPoint("RIGHT", body, "TOPLEFT", 356, -320)
        page.rule = body:CreateTexture(nil, "BORDER")
        Paint(page.rule, "rule")
        page.rule:SetSize(352, 1)
        page.rule:SetPoint("TOPLEFT", body, "TOPLEFT", 8, -329)
        -- with no guild tracked: what this would be, and an officer's button
        page.call = body:CreateFontString(nil, "ARTWORK")
        Ink(page.call, INK, TEXT_FONT, 12)
        page.call:SetPoint("TOP", body, "TOPLEFT", PAGE_W / 2, -332)
        page.call:SetWidth(300)
        page.call:SetSpacing(3)
        page.track = GK.MakeButton(body, 150, 22)
        page.track:SetPoint("TOP", body, "TOPLEFT", PAGE_W / 2, -400)
        page.track:SetText("Track a guild")
        page.track:SetScript("OnClick", function() GK.OpenPicker("guild") end)
        -- their banner opens their card: who of theirs was seen, and an officer's Stop tracking. It was a click
        -- on the kill orders page's Watching line
        local seen = CreateFrame("Button", nil, body)
        seen:SetSize(W, H - POINT)
        seen:SetPoint("TOP", body, "TOPLEFT", X_THEIRS, 0)
        seen:SetScript("OnEnter", function(self)
            if not page.guild then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(page.guild)
            GameTooltip:AddLine("Click for who of theirs was seen lately.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        seen:SetScript("OnLeave", function() GameTooltip:Hide() end)
        seen:SetScript("OnClick", function()
            local guild = page.guild
            if not guild then return end
            GK.ShowInLedger({ kind = "card", make = function() return GK.GuildCard(guild) end })
        end)
        page.seen = seen
        page.none = body:CreateFontString(nil, "ARTWORK")
        Ink(page.none, FADED, TEXT_FONT, 11)
        page.none:SetPoint("CENTER", body, "TOPLEFT", PAGE_W / 2, -380)
        page.none:SetText("No fight with them heard of yet.")
        page.fights = {}
        for i = 1, FIGHTS do page.fights[i] = FightRow(body, i) end
        return page
    end

    local function FillBanner(banner, name, score, top)
        Fit(banner.name, name, GK.TITLE_FONT, 21, 126)
        Fit(banner.score, tostring(score), GK.TITLE_FONT, 56, 112)
        Fit(banner.who, top and GK.Show(top.key) or "-", GK.TEXT_FONT, 14, 112)
        banner.count:SetText(top and Plural(top.n, "kill") or "")
    end

    --- One fight's row: who killed whom, each name in its side's colour, the zone and how long ago under it.
    local function FillFight(f, e, ours, theirs)
        local won = e.kind == "K"
        local side = won and ours or theirs
        f.bar:SetColorTexture(side[1], side[2], side[3], 0.9)
        f.face:Set({ key = e.n, c = e.c })
        local function Line(Who)
            local us = ("|cff%s%s|r"):format(Hex(ours), Who(e.who))
            local them = ("|cff%s%s|r"):format(Hex(theirs), Who(e.n))
            return ("%s |cff%skilled|r %s"):format(won and us or them, Hex(FADED), won and them or us)
        end
        local room = 300
        Ink(f.line, INK, TEXT_FONT, 13)
        f.line:SetText(Line(GK.Show))
        if TextWidth(f.line) > room then
            Ink(f.line, INK, TEXT_FONT, 12)
            if TextWidth(f.line) > room then f.line:SetText(Line(FirstName)) end
        end
        f.zone:SetText(e.z or "")
        f.when:SetText(GK.Ago(e.t))
    end

    function Versus.Fill(page, guild, folded)
        local us, them, rows = GK.GuildScore(guild)
        local top, topTheirs = GK.GuildTopKillers(rows)
        local name = OurName()
        page.guild = guild
        FillBanner(page.ours, name, us, top)
        FillBanner(page.theirs, guild or "Who's next?", guild and them or "?", topTheirs)
        local said = guild and "No blood yet" or "Pick a fight"
        if us > them then said = ("%s leads by %d"):format(name, us - them)
        elseif them > us then said = ("%s leads by %d"):format(guild, them - us)
        elseif us > 0 then said = "Dead even" end
        local size = 19
        Ink(page.verdict, BLOOD, TITLE_FONT, size)
        page.verdict:SetText(said)
        while size > 11 and TextWidth(page.verdict) > 344 do
            size = size - 1
            Ink(page.verdict, BLOOD, TITLE_FONT, size)
        end
        local _, _, since = GK.WatchedGuild()
        since = guild and tonumber(since) or nil
        page.since:SetText(since
            and ("Tracked since %d %s"):format(tonumber(date("%d", since)) or 0, date("%B", since)) or "")
        page.back:SetShown(folded)
        page.body:ClearAllPoints()
        page.body:SetPoint("TOPLEFT", page, "TOPLEFT", 0, folded and -BACK_ROOM or 0)
        local shown = folded and FIGHTS - 1 or FIGHTS          -- the fourth would stand past the page's foot
        local list = GK.LatestFights(guild, shown)
        local ours, theirs = Versus.Inks()
        for i, f in ipairs(page.fights) do
            f:SetShown(i <= shown and list[i] ~= nil)
            if i <= shown and list[i] then FillFight(f, list[i], ours, theirs) end
        end
        page.none:SetShown(guild ~= nil and #list == 0)
        page.latest:SetShown(guild ~= nil)
        page.rule:SetShown(guild ~= nil)
        page.call:SetShown(not guild)
        local officer = not guild and GK.CanWatchGuild and GK.CanWatchGuild() or false
        page.track:SetShown(officer)
        if not guild then
            page.call:SetText((officer and "Track an enemy guild" or "An officer or the guild master can track an enemy guild")
                .. " and it's us against them: the score, the top killers and the latest fights.")
        end
    end
end

local function Select(item)
    -- beside the versus page a row opens no profile ("ikke noe spiller profil når man trykker på de", the owner,
    -- 2026-11-22): folded it turns to that page, and a card pinned over it gives way
    local def = GK.LedgerPages[tab]
    if not pinned and not Folded() and def and def.versus and def.versus() then return end
    selected[tab], pinned = item.key, nil
    if Folded() then turned = true end
    GK.Sound("IG_ABILITY_PAGE_TURN")
    Refresh()
end

local function BuildRow(parent, i)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 4, -(LIST_TOP + (i - 1) * ROW_H))
    row:SetPoint("RIGHT", parent, "RIGHT", -6, 0)
    -- every other row a shade darker, so the eye keeps its line across (Refresh fills from the top, so
    -- the stripes stay put while the rows turn)
    row.stripe = row:CreateTexture(nil, "BACKGROUND", nil, -1)
    row.stripe:SetAllPoints()
    Paint(row.stripe, "stripe")
    row.stripe:SetShown(i % 2 == 0)
    row.wash = row:CreateTexture(nil, "BACKGROUND")
    row.wash:SetAllPoints()
    row.rule = row:CreateTexture(nil, "BORDER")            -- under a header row ("Most wanted") only
    Paint(row.rule, "rule")
    row.rule:SetHeight(1)
    row.rule:SetPoint("BOTTOMLEFT", 4, 0)
    row.rule:SetPoint("BOTTOMRIGHT", -4, 0)
    row.over = row:CreateTexture(nil, "BORDER")            -- over a row that starts a group of its own (it.rule)
    Paint(row.over, "rule", 0.6)
    row.over:SetHeight(1)
    row.over:SetPoint("TOPLEFT", NAME_X, 0)
    row.over:SetPoint("TOPRIGHT", -8, 0)
    row.mark = row:CreateTexture(nil, "ARTWORK")           -- the chosen row's red bar, at its start
    Paint(row.mark, "blood", 0.9)
    row.mark:SetPoint("TOPLEFT")
    row.mark:SetPoint("BOTTOMLEFT")
    row.mark:SetWidth(3)
    row.seal = row:CreateTexture(nil, "ARTWORK")
    row.seal:SetSize(24, 24)
    row.seal:SetPoint("LEFT", 2, 0)
    -- every font string gets its font HERE, not when filled: the game refuses SetText - even SetText("")
    -- - on one that has none, and a header row is filled before any player row ever was (2026-11-05)
    row.rank = row:CreateFontString(nil, "OVERLAY")
    Ink(row.rank, FADED, TITLE_FONT, 13)
    row.rank:SetPoint("CENTER", row.seal, "CENTER", 0, 0)
    row.face = MakePortrait(row, FACE)
    row.face.tex:SetPoint("CENTER", row, "LEFT", NAME_X - 19, 0)        -- FillRow moves it for a rank
    -- the eye of one on your Death list, on the face's lower left: the class crest has the lower right. 22 across: at 16
    -- it "kunne vært litt større" (the owner, 2026-11-20)
    row.eye = row:CreateTexture(nil, "OVERLAY", nil, 3)
    row.eye:SetTexture(MEDIA .. "eye")
    row.eye:SetSize(22, 22)
    row.eye:SetPoint("CENTER", row.face.tex, "BOTTOMLEFT", 3, 3)
    row.eye:Hide()
    row.name = row:CreateFontString(nil, "ARTWORK")
    -- the name in the game's plain type: Morpheus' small capitals at this size were "litt vanskelig å
    -- lese" in a list (the owner, 2026-11-06); the titles over the lists and on the card keep it
    Ink(row.name, INK, TEXT_FONT, 13)
    row.name:SetPoint("TOPLEFT", NAME_X, -4)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    -- what they are, in small type after the name ("35 Orc Rogue"), when it fits beside it
    row.desc = row:CreateFontString(nil, "ARTWORK")
    Ink(row.desc, FADED, TEXT_FONT, 10)
    row.desc:SetJustifyH("LEFT")
    row.desc:SetWordWrap(false)
    row.sub = row:CreateFontString(nil, "ARTWORK")
    Ink(row.sub, FADED, TEXT_FONT, 11)
    row.sub:SetPoint("TOPLEFT", NAME_X, -22)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)
    local function Col(x, justify)
        local fs = row:CreateFontString(nil, "ARTWORK")
        Ink(fs, INK, TEXT_FONT, 12)
        if justify == "RIGHT" then fs:SetPoint("RIGHT", row, "LEFT", x - 4, 0)
        elseif justify == "CENTER" then fs:SetPoint("CENTER", row, "LEFT", x - 4, 0)
        else fs:SetPoint("LEFT", row, "LEFT", x - 4, 0) end
        return fs
    end
    row.c1, row.c2, row.c3 = Col(COL1, "CENTER"), Col(COL2, "CENTER"), Col(BOARD_A, "CENTER")
    row.wide, row.right = Col(COL_WIDE), Col(COL_RIGHT, "RIGHT")
    -- a word under the first count, which then stands a little higher (FillRow): on Grudges, when
    -- they killed last under how often
    row.c1under = row:CreateFontString(nil, "ARTWORK")
    Ink(row.c1under, FADED, TEXT_FONT, 10)
    row.c1under:SetPoint("CENTER", row, "LEFT", COL1 - 4, -C1_UNDER)
    -- A grudge's score, read like a match's: "0 - 1", the leader's number in colour, and under it who
    -- leads. Two bare columns of 0 and 1 under YOU and THEY were "litt dårlig vist" (the owner,
    -- 2026-11-07), and their heading row stood over the page's own big headings.
    -- In the game's plain type: Morpheus' thin strokes left the faded number and the dash all but gone.
    row.score = row:CreateFontString(nil, "ARTWORK")
    Ink(row.score, INK, TEXT_FONT, 15)
    row.score:SetPoint("CENTER", row, "LEFT", SCORE_X, 5)
    row.lead = row:CreateFontString(nil, "ARTWORK")
    Ink(row.lead, FADED, TEXT_FONT, 10)
    row.lead:SetPoint("CENTER", row, "LEFT", SCORE_X, -10)
    -- a heading's own order, a word to click at its right ("most fought first"), where a page has no
    -- heading row
    row.order = row:CreateFontString(nil, "ARTWORK")
    Ink(row.order, FADED, TEXT_FONT, 10)
    row.order:SetPoint("BOTTOMRIGHT", row, "BOTTOMLEFT", COL_RIGHT - 4, 6)
    row.open = row:CreateFontString(nil, "ARTWORK")        -- folded: "this turns the page"
    Ink(row.open, FADED, TEXT_FONT, 13)
    row.open:SetPoint("RIGHT", -4, 0)
    row.open:SetText("\194\187")                            -- », in the game's Latin-1 fonts
    row:SetScript("OnClick", function(self)
        local it = self.item
        if it and not it.header then
            Select(it)
        elseif it and it.click then            -- a heading's order word: the next order
            it.click()
            Refresh()
        end
    end)
    -- The mouse on a row: its hover, and a tooltip where the row has more to say. Kept as row.enter too,
    -- for FillRow to put back when the page is drawn again under a still mouse (Rehover).
    local function Enter(self)
        self.hovered = true
        local it = self.item
        if it and not it.header and not self.chosen then Wash(self.wash, 0.07) end
        if it and it.header and it.click then
            Wash(self.wash, 0.05)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(it.clickTip or "Click to sort", 1, 1, 1)
            GameTooltip:Show()
            self.tipped = true
        elseif it and not it.header then
            -- Every row says what it is, whole: its name or line, what they are, and the line under it. Only a
            -- row the page had to cut had one, and next to a row with a tooltip a row without read as broken
            -- ("jeg prøver å vise hover og tooltip funker på en men ikke andre", the owner, 2026-11-14). Beside
            -- the ledger's left edge: at the row's right it lay over the card, the page that row opens. A
            -- player's name is in their class's colour - the tooltip is dark in either skin.
            GameTooltip:SetOwner(self, "ANCHOR_NONE")
            GameTooltip:ClearAllPoints()
            GameTooltip:SetPoint("RIGHT", self, "LEFT", -TIP_GAP, 0)
            local c = it.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[it.class]
            if type(c) == "table" and c.r then
                GameTooltip:AddLine(it.name or "", c.r, c.g, c.b, true)
            else
                GameTooltip:AddLine(it.name or "", 1, 1, 1, true)
            end
            if it.desc and it.desc ~= "" then GameTooltip:AddLine(it.desc, 0.8, 0.8, 0.8) end
            if it.sub and it.sub ~= "" then GameTooltip:AddLine(it.sub, 0.8, 0.8, 0.8, true) end
            GameTooltip:Show()
            self.tipped = true
        end
    end
    row.enter = Enter
    row:SetScript("OnEnter", Enter)
    row:SetScript("OnLeave", function(self)
        self.hovered = false
        if self.fill then self.fill() end
        if self.tipped then
            self.tipped = false
            GameTooltip:Hide()
        end
    end)
    return row
end

--- A row drawn again while the mouse is on it gets its hover back, and a tooltip for what it says now.
--- Every guild message draws the page again (GRUDGEKEEPER_CHANGED), which puts each row's wash back to its
--- own, and the game sends no new OnEnter to a frame the mouse never left: the hover was gone until the
--- mouse left the row and came back, and a tooltip went on saying what the row said before ("ikke alltid
--- hover funker", the owner, 2026-11-14). Asked of the mouse itself, not only of what the row last heard:
--- a row hidden or turned away under the mouse may not have heard it leave.
local function Rehover(row)
    if not row.hovered then return end
    if row.tipped then
        row.tipped = false
        GameTooltip:Hide()
    end
    if row:IsMouseOver() then row.enter(row) else row.hovered = false end
end

local function FillRow(row, it, chosen)
    row.item, row.chosen = it, chosen
    local function Tint()
        if chosen then Wash(row.wash, 0.14)
        elseif it.mine then Wash(row.wash, 0.06)
        else row.wash:SetColorTexture(0, 0, 0, 0) end
    end
    row.fill = Tint
    Tint()
    if it.header then
        Ink(row.name, BLOOD, TITLE_FONT, 16)
        row.name:SetPoint("TOPLEFT", 12, -12)
        row.name:SetWidth(PAGE_W - 24)
        row.name:SetText(it.name)
        row.desc:SetText("")
        row.sub:SetText("")
        row.seal:Hide()
        row.rank:SetText("")
        row.face:SetShown(false)
        row.eye:Hide()
        row.mark:Hide()
        row.open:Hide()
        row.rule:Show()
        row.over:Hide()
        row.c1:SetText("") row.c2:SetText("") row.c3:SetText("") row.wide:SetText("") row.right:SetText("")
        row.c1under:SetText("")
        row.score:SetText("") row.lead:SetText("")
        row.order:SetText(it.order or "")
        row.cut = false
        Rehover(row)
        return
    end
    row.rule:Hide()
    row.over:SetShown(it.rule == true)
    row.order:SetText("")
    -- the score: the leader's number in their colour, the other faded, and who leads under it
    local sc = it.score
    if sc then
        local you, they = sc[1], sc[2]
        local tie, dim = Hex(INK), Hex(FADED)
        local mine = you > they and Hex(LEAD_YOU) or (you > 0 and you == they and tie or dim)
        local theirs = they > you and Hex(BLOOD) or (they > 0 and you == they and tie or dim)
        row.score:SetText(("|cff%s%d|r |cff%s-|r |cff%s%d|r"):format(mine, you, dim, theirs, they))
        -- by how much: "owed 3" is what it takes to stand even with them again (2026-11-20)
        if you > they then
            row.lead:SetText(("you lead %d"):format(you - they))
            row.lead:SetTextColor(LEAD_YOU[1], LEAD_YOU[2], LEAD_YOU[3])
        elseif they > you then
            row.lead:SetText(("owed %d"):format(they - you))
            row.lead:SetTextColor(BLOOD[1], BLOOD[2], BLOOD[3])
        else
            row.lead:SetText("even")
            row.lead:SetTextColor(FADED[1], FADED[2], FADED[3])
        end
    else
        row.score:SetText("")
        row.lead:SetText("")
    end
    local x0 = it.rank and NAME_X_RANKED or NAME_X
    row.face.tex:ClearAllPoints()
    row.face.tex:SetPoint("CENTER", row, "LEFT", x0 - 19, 0)
    row.name:SetPoint("TOPLEFT", x0, -4)
    row.sub:SetPoint("TOPLEFT", x0, -22)
    local rc = it.rightColour or (it.faded and FADED or INK)
    row.right:SetTextColor(rc[1], rc[2], rc[3])
    row.right:SetText(it.right or "")
    -- The name runs to whichever column is there. Before a right-hand number it stops at that number's
    -- own width, not a fixed 70 kept for "12g 34s": a "+2" in the news cut "Seedkek One" to "Seedke..."
    -- with half the row empty (2026-11-05), and a long sum ran past the fixed stop into the name. Before
    -- a score, short of the word under it ("owed 3", "you lead 12"), the widest thing there.
    local scoreStop = it.score and SCORE_X - math.max(32, math.ceil(TextWidth(row.lead) / 2) + 8)
    local stop = scoreStop or (it.c3 and BOARD_K - 20) or (it.c1 and COL1 - 20) or (it.wide and COL_WIDE - 8)
        or (it.right and COL_RIGHT - 4 - row.right:GetStringWidth() - 12) or (PAGE_W - 24)
    local room = stop - x0
    -- A line too long for its room steps down a size, then says its short form (first names only, where
    -- the item has one), and only then is cut - whole in the row's tooltip. "Hellig Bro added to the pot
    -- on Ikka Levici" lost its last name in the news (the owner, 2026-11-07).
    -- In the Classic skin a row that is one player's name is in their class's colour, and a line with
    -- names in it has each in its own (painted) - not a closed order's, which is faded as the past is.
    local colour = it.ink or (not it.faded and GK.ClassInk(it.class)) or (it.mine and BLOOD or (it.faded and FADED or INK))
    local painted = GK.Classic() and it.painted or nil
    local function Words(form) return painted and painted[form] or it[form] end
    Ink(row.name, colour, TEXT_FONT, 13)
    row.name:SetText(Words("name") or "")
    if TextWidth(row.name) > room then
        Ink(row.name, colour, TEXT_FONT, 12)
        if TextWidth(row.name) > room and it.short then row.name:SetText(Words("short")) end
        -- and for a line with several of us in it, the shortest: who and how many more (NewsItems)
        if TextWidth(row.name) > room and it.shortest then row.name:SetText(Words("shortest")) end
    end
    Ink(row.sub, it.noted and BLOOD or FADED, TEXT_FONT, 11)
    row.sub:SetText(it.sub or "")
    -- the line under the name stops short of a word under the first count, which is on its line
    local subRoom = it.c1under and math.min(room, COL1 - C1_UNDER_W - x0) or room
    row.cut = row.name:GetText() ~= (Words("name") or "") or TextWidth(row.name) > room or TextWidth(row.sub) > subRoom
    row.name:SetWidth(room)
    row.sub:SetWidth(subRoom)
    -- the description after the name's own width, only when all of it fits before the stop: a cut
    -- "35 Orc Ro..." says less than none, and the name keeps its room
    local nameW = math.ceil(TextWidth(row.name))
    row.desc:SetText(it.desc or "")
    local descW = math.ceil(TextWidth(row.desc))
    local fits = it.desc ~= nil and nameW + 6 + descW <= room
    row.desc:SetShown(fits)
    if fits then
        row.desc:ClearAllPoints()
        row.desc:SetPoint("BOTTOMLEFT", row, "TOPLEFT", x0 + nameW + 6, -18)
    end
    row.seal:SetShown(it.seal == true)
    if it.seal then row.seal:SetTexture(MEDIA .. "rank_" .. it.rank) end
    Ink(row.rank, it.seal and { 0.23, 0.14, 0.02 } or FADED, TITLE_FONT, it.seal and 12 or 13)
    row.rank:SetText(it.rank and tostring(it.rank) or "")
    row.face:SetShown(true)
    row.face:Set(it.face or {})
    row.eye:SetShown(it.eye == true)
    -- with a third count (the leaderboard) the first two move closer, to make it room
    row.c1:ClearAllPoints()
    row.c1:SetPoint("CENTER", row, "LEFT", (it.c3 and BOARD_K or COL1) - 4, it.c1under and C1_LIFT or 0)
    row.c1under:SetText(it.c1under or "")
    row.c2:ClearAllPoints()
    row.c2:SetPoint("CENTER", row, "LEFT", (it.c3 and BOARD_D or COL2) - 4, 0)
    local cc = it.c1Colour or INK
    row.c1:SetTextColor(cc[1], cc[2], cc[3])
    row.c1:SetText(it.c1 or "")
    row.c2:SetText(it.c2 or "")
    row.c3:SetText(it.c3 or "")
    row.wide:SetText(it.wide or "")
    row.mark:SetShown(chosen and not Folded())
    row.open:SetShown(Folded())
    Rehover(row)
end

-- The sheet the Death Note's "?" opens (D1): what sharing does, the grudges' own word apart in the faded hint ink,
-- where to change it later, and the two choices. A window of its own over the ledger, as the note sheets are:
-- "a separate little window that explains the situation in short" (the user, 2026-11-27).
local altShare
local SHARE_W = 340

--- Open the sheet that offers one Death Note for the account's characters on this side.
function GK.OpenAltShare()
    if not altShare then
        local f = GK.MakeFrameSheet("GrudgekeeperAltShare", SHARE_W, 236, "Combined Death Note?")
        local function Para(colour, text, after, gap)
            local fs = f:CreateFontString(nil, "ARTWORK")
            Ink(fs, colour, TEXT_FONT, 12)
            fs:SetWidth(SHARE_W - 48)
            fs:SetJustifyH("LEFT")
            fs:SetSpacing(3)
            if after then fs:SetPoint("TOPLEFT", after, "BOTTOMLEFT", 0, -gap) else fs:SetPoint("TOPLEFT", 24, -40) end
            fs:SetText(text)
            return fs
        end
        -- every character's own list joins (GK.JoinDeathNote and GK.JoinAltDeathNotes, D5), each one kept as it was
        local explain = Para(INK, "Share one Death Note between every character? Each character's list is "
            .. "combined into a shared list.")
        local hint = Para(FADED, "Note: Your grudges across all your characters can always be viewed on the Grudges "
            .. "page.", explain, 12)
        local later = Para(INK, "You can change this later in Settings.", hint, 12)
        local function Choose(fn)
            fn()
            f:Hide()
            GK.Changed()
            Refresh()
        end
        f.share = GK.FrameButton(f, "Share my Death Note", 160, function() Choose(GK.AltNudgeShare) end)
        f.share:SetPoint("TOPLEFT", later, "BOTTOMLEFT", 0, -16)
        f.keep = GK.FrameButton(f, "Keep separate", 120, function() Choose(GK.AltNudgeKeep) end)
        f.keep:SetPoint("LEFT", f.share, "RIGHT", 8, 0)
        f.ownDrag = true
        -- as tall as what is written on it, so no dead paper under the buttons (the user, 2026-11-27): the text's
        -- top at 40, its three paragraphs and gaps, the buttons, and 20 under them
        f.Fit = function()
            f:SetHeight(40 + explain:GetStringHeight() + 12 + hint:GetStringHeight() + 12
                + later:GetStringHeight() + 16 + 22 + 20)
        end
        altShare = f
    end
    altShare.Fit()
    GK.PlaceSheet(altShare)
    altShare:Show()
    -- GetStringHeight can read 0 before the first layout: fit again on the next frame
    if C_Timer and C_Timer.After then C_Timer.After(0, altShare.Fit) end
end

local function BuildList(page)
    page.title = page:CreateFontString(nil, "ARTWORK")
    Ink(page.title, BLOOD, TITLE_FONT, 22)
    page.title:SetPoint("TOPLEFT", 10, -10)
    -- Who sees the page (PageTag): a word in a thin ruled box after the title, as Settings' BETA, its meaning
    -- under the mouse.
    page.tag = CreateFrame("Frame", nil, page, "BackdropTemplate")
    page.tag:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    page.tag.text = page.tag:CreateFontString(nil, "ARTWORK")
    Ink(page.tag.text, FADED, TEXT_FONT, 10)
    page.tag.text:SetPoint("CENTER", 0, 0)
    page.tag:EnableMouse(true)
    page.tag:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(self.word or "", 1, 1, 1)
        GameTooltip:AddLine(self.says or "", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    page.tag:SetScript("OnLeave", function() GameTooltip:Hide() end)
    page.tag:Hide()
    page.sub = page:CreateFontString(nil, "ARTWORK")
    Ink(page.sub, FADED, TEXT_FONT, 11)
    page.sub:SetPoint("TOPLEFT", 12, -44)
    page.sub:SetJustifyH("LEFT")
    page.sub:SetWordWrap(false)
    -- A choice of what the page shows - the Leaderboard tab's This week and All time, Grudges' Killed me, Killed
    -- us most and the guild on watch, Kill orders' Guild, Mine and Done: an ink tab on the paper, in capitals, the
    -- chosen one in blood with a thick line under it, and a rule under the row of them (tabRule). The owner's pick from
    -- the mockup (2026-11-18), over a bronze switch and leather bookmarks; it took the place of the game's
    -- radio buttons ("liker ikke de stygge radiobuttonsa"). Ink links with a thin underline, before those,
    -- "det var vanskelig å se at det var tabs der" (2026-11-06): the rule under the row and the thick line
    -- are what make these read as tabs.
    local function Link(click)
        local b = CreateFrame("Button", nil, page)
        b:SetHeight(18)
        b.text = b:CreateFontString(nil, "ARTWORK")
        Ink(b.text, FADED, TEXT_FONT, 11)
        b.text:SetPoint("LEFT", 1, 1)
        b.mark = b:CreateTexture(nil, "ARTWORK")
        Paint(b.mark, "blood", 0.9)
        b.mark:SetHeight(2)
        b.mark:SetPoint("BOTTOMLEFT", 0, -3)
        b.mark:SetPoint("BOTTOMRIGHT", 0, -3)
        function b:Set(text, on)
            self.text:SetText(text:upper())
            self.on = on and true or false
            Ink(self.text, self.on and BLOOD or FADED, TEXT_FONT, 11)
            self.mark:SetShown(self.on)
            self:SetWidth(math.ceil(TextWidth(self.text)) + 2)
        end
        b:SetScript("OnClick", function(self)
            click(self)
            offset = 0
            Refresh()
        end)
        b:SetScript("OnEnter", function(self)
            if not self.on then self.text:SetTextColor(INK[1], INK[2], INK[3]) end
            if self.tip then                                 -- what the tab's word stands for: the guild on watch
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(self.tip)
                GameTooltip:Show()
            end
        end)
        b:SetScript("OnLeave", function(self)
            if not self.on then self.text:SetTextColor(FADED[1], FADED[2], FADED[3]) end
            if self.tip then GameTooltip:Hide() end
        end)
        return b
    end
    -- the page's own views, laid out from its links()
    page.links = {}
    for i = 1, 4 do
        page.links[i] = Link(function(self)
            self.click()
            -- another view of a page with views: its top name on the right, as when its tab is chosen
            if GK.LedgerPages[tab].views then selected[tab], pinned = nil, nil end
        end)
    end
    -- Rules, at the right end of the tabs on a page with def.rules (the public board's views): a word like the tabs that
    -- opens the board's rules and switches no view, so the page stays as it was (PublicBoard.lua, GK.OpenPublicRules)
    page.rules = Link(function() end)
    page.rules:Set("Rules", false)
    page.rules.tip = "Who you can post on, the limits, and how paying works."
    page.rules:SetScript("OnClick", function() if GK.OpenPublicRules then GK.OpenPublicRules() end end)
    page.rules:Hide()
    page.tabRule = page:CreateTexture(nil, "BORDER")
    Paint(page.tabRule, "rule")
    page.tabRule:SetHeight(1)
    page.tabRule:SetPoint("TOPLEFT", 8, -(TAB_INK_Y + 21))
    page.tabRule:SetPoint("TOPRIGHT", -8, -(TAB_INK_Y + 21))
    -- Only mine: the game's own checkbox, on the line under the title at the page's right, its words in
    -- ink after it. (Drawn in ink at the foot of the page it read as part of the page; the frame has real
    -- controls now, so this is one too - previewed 2026-11-06.)
    local mine = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    mine:SetSize(22, 22)
    mine.label = page:CreateFontString(nil, "ARTWORK")
    Ink(mine.label, FADED, TEXT_FONT, 11)
    mine.label:SetPoint("LEFT", mine, "RIGHT", 1, 0)
    function mine:Set(text, on)
        self.label:SetText(text)
        self.on = on and true or false
        self:SetChecked(self.on)
        Ink(self.label, self.on and INK or FADED, TEXT_FONT, 11)
        self.width = 23 + math.ceil(TextWidth(self.label))
        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", page, "TOPRIGHT", -(self.width + 6), -38)
    end
    mine:SetScript("OnClick", function()
        GK.db.mineOnly = not (GK.db.mineOnly == true)
        offset = 0
        Refresh()
    end)
    mine:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Only mine", 1, 1, 1)
        GameTooltip:AddLine("Only the rows that are yours: what you posted, backed, wrote or voted on.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    mine:SetScript("OnLeave", function() GameTooltip:Hide() end)
    mine:HookScript("OnShow", function(self) self.label:Show() end)
    mine:HookScript("OnHide", function(self) self.label:Hide() end)
    page.mine = mine
    -- Search (#75; the owner's pick A, 2026-12-07, and "gjør søkefeltet mer tydelig enn det du viste der"): a ruled box at
    -- the tabs' right end with the game's glass in it, placed and sized by Refresh where the tabs leave room. Typing shows
    -- the rows whose name holds the letters (GK.SearchItems); Esc or the clear button empties it, Enter keeps the list.
    local find = CreateFrame("EditBox", nil, page, "BackdropTemplate")
    find:SetSize(SEARCH_W, SEARCH_H)
    find:SetAutoFocus(false)
    find:SetMaxLetters(24)
    find:SetTextInsets(20, 18, 0, 0)
    find:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    Ink(find, INK, TEXT_FONT, 11)
    find.glass = find:CreateTexture(nil, "ARTWORK")
    find.glass:SetAtlas("common-search-magnifyingglass")       -- in Forever's own data (uitextureatlasmember, 71139)
    find.glass:SetDesaturated(true)
    find.glass:SetSize(13, 13)
    find.glass:SetPoint("LEFT", 5, 0)
    find.hint = find:CreateFontString(nil, "ARTWORK")
    Ink(find.hint, FADED, TEXT_FONT, 11)
    find.hint:SetPoint("LEFT", 21, 0)
    find.hint:SetText("Search")
    find.clear = CreateFrame("Button", nil, find)
    find.clear:SetSize(14, 14)
    find.clear:SetPoint("RIGHT", -3, 0)
    find.clear.tex = find.clear:CreateTexture(nil, "ARTWORK")
    find.clear.tex:SetAtlas("common-search-clearbutton")
    find.clear.tex:SetAllPoints()
    find.clear:Hide()
    --- Its colours in the skin of the moment: ruled in ink on the parchment, in the frame's bronze in classic, and in
    --- blood while typed in, so it is plain where the keys go.
    function find:Paint()
        local classic = GK.Classic and GK.Classic()
        local edge = self.typing and BLOOD or classic and GK.LOOK.rule or INK
        if classic then self:SetBackdropColor(0, 0, 0, 0.45) else self:SetBackdropColor(INK[1], INK[2], INK[3], 0.08) end
        self:SetBackdropBorderColor(edge[1], edge[2], edge[3], classic and 0.9 or 0.7)
        local g = classic and FADED or INK
        self.glass:SetVertexColor(g[1], g[2], g[3])
    end
    --- What was typed, shown: the word Search in an empty box, the clear button in one with letters.
    local function Shown(self)
        local text = self:GetText() or ""
        self.hint:SetShown(text == "")
        self.clear:SetShown(text ~= "")
    end
    local function Empty(self)
        self:SetText("")
        self:ClearFocus()
        Shown(self)
        if searched[tab] then
            searched[tab], offset = nil, 0
            Refresh()
        end
    end
    find:SetScript("OnTextChanged", function(self, userInput)
        Shown(self)
        if not userInput then return end
        local text = ((self:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", ""))
        searched[tab], offset = text ~= "" and text or nil, 0
        Refresh()
    end)
    find:SetScript("OnEscapePressed", Empty)
    find:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    find:SetScript("OnEditFocusGained", function(self)
        self.typing = true
        self:Paint()
    end)
    find:SetScript("OnEditFocusLost", function(self)
        self.typing = false
        self:Paint()
    end)
    find.clear:SetScript("OnClick", function() Empty(find) end)
    page.search = find
    -- The page's own action, where the eye starts: the game's red button on the title's line, at its
    -- right, naming what it does on this page ("Put someone on Shame"). Before, it was ink and a seal on the
    -- page, and "knapper osv ikke har noe tydelig 'jeg er en knapp'" (the owner, 2026-11-06); before that,
    -- three buttons at the foot of the page that said too little, where Post a kill order did nothing
    -- without a target. It opens the who-picker, so it works with no target.
    local add = GK.MakeButton(page, 110, 22)
    add:SetPoint("TOPRIGHT", page, "TOPRIGHT", -4, -14)
    function add:Set(def)
        self.def = def
        self:SetText(def.text)
        self:SetWidth(math.max(110, math.ceil(self:GetTextWidth() or 100) + 28))
    end
    add:SetScript("OnClick", function(self) GK.OpenPicker(self.def.kind) end)
    add:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(self.def.text, 1, 1, 1)
        GameTooltip:AddLine(self.def.kind == "guild" and "Type the guild's name, or pick one seen lately."
            or "Pick who: your target, someone you met lately, or type a name.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    add:SetScript("OnLeave", function() GameTooltip:Hide() end)
    page.add = add
    -- A page's second action (def.add2), left of the first: the Death Note's Add a guild. One more button rather than a
    -- menu on the first, since a guild is not a variant of someone and the picker for it is a different one.
    local add2 = GK.MakeButton(page, 110, 22)
    add2:SetPoint("RIGHT", add, "LEFT", -6, 0)
    function add2:Set(def)
        self.def = def
        self:SetText(def.text)
        -- as wide as its words, not the first button's 110: two of those left the title and its "?" no room
        self:SetWidth(math.max(72, math.ceil(self:GetTextWidth() or 60) + 24))
    end
    add2:SetScript("OnClick", function(self) GK.OpenPicker(self.def.kind) end)
    add2:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(self.def.text, 1, 1, 1)
        GameTooltip:AddLine("Type a guild's name, or pick one seen lately. Anyone of theirs near warns you.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    add2:SetScript("OnLeave", function() GameTooltip:Hide() end)
    add2:Hide()
    page.add2 = add2
    page.reset = page:CreateFontString(nil, "ARTWORK")    -- the links' tail, anchored after the last one shown
    Ink(page.reset, FADED, TEXT_FONT, 11)
    -- The character switch on Grudges' Killed me (def.picker, docs/alt-sync.md D3): the game's own dropdown box, as
    -- the settings and the Looking For Group window have, in the bottom left (Refresh). Ink with an arrow first; "a bit
    -- hard to see. Can we make it like use a box like a lot of other wow settings already have" (the user,
    -- 2026-11-27). A radio for This character, All my characters and each one. Kill orders' and the Death Note's sort
    -- box too, since 1.17.0 (SortBox).
    local picker = CreateFrame("DropdownButton", nil, page, "WowStyle1DropdownTemplate")
    picker:SetWidth(PICKER_W)
    picker:SetupMenu(function(self, root)
        local p = self.p
        if not p then return end
        for _, o in ipairs(p.options) do
            root:CreateRadio(o[2], function() return p.on == o[1] end, function()
                p.pick(o[1])
                if not p.keep then selected[tab], pinned = nil, nil end        -- a sort keeps the row chosen
                offset = 0
                Refresh()
            end)
        end
    end)
    function picker:Set(p)
        self.p = p
        self:OverrideText(p.text)
    end
    picker:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.p and self.p.tip or "Whose grudges to show")
        GameTooltip:Show()
    end)
    picker:HookScript("OnLeave", function() GameTooltip:Hide() end)
    picker:Hide()
    page.picker = picker
    -- The Death Note's nudge (def.nudge, D1): a "?" in the page's top right corner, beside Add someone, with a gold
    -- halo that breathes, slow and soft, never a flash (demo A, 2026-11-27); it holds still under the mouse. A line
    -- in the list "gets mixed in all the other information" (the user, testing in the game, 2026-11-27): the corner
    -- keeps the list as it was. Its tooltip asks, a click opens the sheet that explains (GK.OpenAltShare).
    local nudge = CreateFrame("Button", nil, page)
    nudge:SetSize(28, 28)
    -- placed at each fill (PlaceNudge): beside the buttons when the title leaves room, else after the line under it
    nudge.glow = nudge:CreateTexture(nil, "BACKGROUND")
    nudge.glow:SetTexture(MEDIA .. "glow")
    nudge.glow:SetBlendMode("ADD")
    nudge.glow:SetVertexColor(1, 0.8, 0.35)
    nudge.glow:SetSize(48, 48)
    nudge.glow:SetPoint("CENTER")
    nudge.glow:SetAlpha(0.15)
    local breathe = nudge.glow:CreateAnimationGroup()
    breathe:SetLooping("BOUNCE")
    local swell = breathe:CreateAnimation("Alpha")
    swell:SetFromAlpha(0.15)
    swell:SetToAlpha(0.6)
    swell:SetDuration(1.6)
    swell:SetSmoothing("IN_OUT")
    -- demo A's button, drawn as our own art (Media/help_disc.tga, from Dev/art/help_disc.py): a near-black rim, a
    -- thin soft gold ring, a dark face. "Is there any reason we couldn't use this exact component that was proposed
    -- to us" (the user, 2026-11-27), after the minimap ring.
    nudge.disc = nudge:CreateTexture(nil, "BORDER")
    nudge.disc:SetTexture(MEDIA .. "help_disc")
    nudge.disc:SetAllPoints()
    nudge.mark = nudge:CreateFontString(nil, "ARTWORK")
    Ink(nudge.mark, { 0.84, 0.70, 0.39 }, TITLE_FONT, 15)
    nudge.mark:SetPoint("CENTER", 0, 1)
    nudge.mark:SetText("?")
    -- held at the breath's low end, where Play starts again on leave: a higher hold dropped in one step
    nudge:SetScript("OnEnter", function(self)
        breathe:Stop()
        self.glow:SetAlpha(0.15)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Combined Death Note?")
        GameTooltip:AddLine("You play more than one character. Click to see how they can share one.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    nudge:SetScript("OnLeave", function()
        breathe:Play()
        GameTooltip:Hide()
    end)
    nudge:SetScript("OnClick", function() GK.OpenAltShare() end)
    nudge:SetScript("OnShow", function(self) if not self:IsMouseOver() then breathe:Play() end end)
    nudge:SetScript("OnHide", function() breathe:Stop() end)
    nudge:Hide()
    page.nudge = nudge
    -- The column headings. One with a sort is a button: a click sorts by it, a second click goes back
    -- to the page's own order; the one in use is in blood and underlined, like a chosen link.
    page.heads = {}
    for i = 1, HEADS do
        local b = CreateFrame("Button", nil, page)
        b:SetHeight(14)
        b.text = b:CreateFontString(nil, "ARTWORK")
        Ink(b.text, FADED, TEXT_FONT, 10)
        b.text:SetPoint("LEFT")
        b.line = b:CreateTexture(nil, "ARTWORK")
        Paint(b.line, "blood", 0.7)
        b.line:SetHeight(1)
        b.line:SetPoint("BOTTOMLEFT", 0, -1)
        b.line:SetPoint("BOTTOMRIGHT", 0, -1)
        b:SetScript("OnClick", function(self)
            if not self.key then return end            -- a heading with only a tooltip to give
            GK.SortBy(GK.LedgerPages[tab], self.key)
            offset = 0
            Refresh()
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            for n, line in ipairs(self.help and self.help() or {}) do
                if n == 1 then GameTooltip:AddLine(line, 1, 1, 1) else GameTooltip:AddLine(line, nil, nil, nil, true) end
            end
            if self.on then
                GameTooltip:AddLine("Click again for the page's own order", 1, 1, 1)
            elseif self.key then
                GameTooltip:AddLine("Sort by " .. (self.tip or self.text:GetText():lower()), 1, 1, 1)
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        page.heads[i] = b
    end
    local underline = page:CreateTexture(nil, "BORDER")
    Paint(underline, "rule")
    underline:SetHeight(1)
    underline:SetPoint("TOPLEFT", 8, -(LIST_TOP - 4))
    underline:SetPoint("TOPRIGHT", -8, -(LIST_TOP - 4))
    page.underline = underline                         -- a page with no heading row has no line under it
    page.rows = {}
    for i = 1, MAX_ROWS do page.rows[i] = BuildRow(page, i) end        -- as many as any page shows (ListFrame)
    -- an empty list (EmptyLedger): what is missing in the title's type, a line or two under it, and ruled lines on down
    page.empty = page:CreateFontString(nil, "ARTWORK")
    Ink(page.empty, INK, TITLE_FONT, 16)
    page.empty:SetJustifyH("LEFT")
    page.empty:SetWidth(PAGE_W - EMPTY_X - 20)
    page.emptyText = page:CreateFontString(nil, "ARTWORK")
    Ink(page.emptyText, FADED, TEXT_FONT, 11)
    page.emptyText:SetJustifyH("LEFT")
    page.emptyText:SetSpacing(2)
    page.emptyText:SetWidth(PAGE_W - EMPTY_X - 20)
    page.ruled = {}
    for i = 1, MAX_ROWS do
        local t = page:CreateTexture(nil, "BORDER")
        Paint(t, "rule", 0.3)
        t:SetHeight(1)
        t:Hide()
        page.ruled[i] = t
    end
    -- turning through a long list: the spellbook's page arrows at the foot, and the mouse wheel
    -- in the gap between the last row (58 up) and the buttons at the foot (32 up), its arrows 36 to 56 up:
    -- on the foot's line, Read all covered "1-9" and left "of 21" (the store pictures, 2026-11-10)
    page.count = page:CreateFontString(nil, "ARTWORK")
    Ink(page.count, FADED, TEXT_FONT, 10)
    page.count:SetPoint("BOTTOMRIGHT", -46, 16)
    -- a page's line at its foot (def.foot), from the left edge to short of the count and its arrows
    page.foot = page:CreateFontString(nil, "ARTWORK")
    Ink(page.foot, FADED, TEXT_FONT, 10)
    page.foot:SetPoint("BOTTOMLEFT", 12, 14)
    page.foot:SetJustifyH("LEFT")
    page.foot:SetSpacing(2)
    local function Arrow(kind, dir)
        local b = CreateFrame("Button", nil, page)
        b:SetSize(20, 20)
        b:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. kind .. "Page-Up")
        b:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. kind .. "Page-Down")
        b:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. kind .. "Page-Disabled")
        b:SetScript("OnClick", function()
            offset = GK.TurnPage(page.starts, offset, dir)
            Refresh()
        end)
        return b
    end
    page.prev = Arrow("Prev", -1)
    page.prev:SetPoint("LEFT", page.count, "RIGHT", 2, 0)
    page.next = Arrow("Next", 1)
    page.next:SetPoint("LEFT", page.prev, "RIGHT", -2, 0)
    page:EnableMouseWheel(true)
    -- the wheel turns a page too: a few rows at a time left pages that began anywhere
    page:SetScript("OnMouseWheel", function(_, delta)
        offset = GK.TurnPage(page.starts, offset, delta > 0 and -1 or 1)
        Refresh()
    end)
    -- Letters and Settings are buttons in the title bar since 2026-11-18, beside the fold and the X (Build):
    -- at the foot of the list they were "litt i veien" (the owner), and the foot is the pager's.
end

-- Where the card's parts sit, in units from the page's top left. The ledger's right page has these; the
-- Inspect tab (Inspect.lua) has a smaller page and lays the same card out tighter, at the same type
-- sizes rather than scaled down (scaled to fit, 12pt ink came out under 10). h: the page's height, for
-- the buttons that follow the lines (else they sit at the foot). rich: the page has room for a card's
-- rich form (Profile.lua's d.rich, FillRich below): its tiles start tilesY down, and a fact's value
-- factX in. A card without one - a note card - is drawn as lines here too.
local DETAIL = { w = PAGE_W, h = PAGE_H, face = 84, faceX = 66, faceY = 76, bigY = 128, bigSize = 26,
    titleX = 124, titleY = 48, titleSize = 24, seal = 46, sealX = 26, sealY = 36, ruleY = 194, linesY = 206,
    padX = 24, valueX = 120, signY = 24, buttonY = 18, rich = true, tilesY = 130, factX = 128, third = true }

-- ---------------------------------------------------------------------------
-- The rich card: tiles, the way to the next title, and sections of facts, pairs or news, as previewed
-- with the owner (2026-11-06). Its texts and textures come from pools on the page and go back at every
-- fill, so a card with more rows than the last makes what it needs once and keeps it.
-- ---------------------------------------------------------------------------
local CLASS_ICONS = "Interface\\TargetingFrame\\UI-Classes-Circles"
local SEAL_INK = { 0.23, 0.14, 0.02 }         -- a number on a wax seal, as on the leaderboard's rows

local function Take(pool)
    pool.n = pool.n + 1
    local x = pool[pool.n]
    if not x then
        x = pool.make()
        pool[pool.n] = x
    end
    x:ClearAllPoints()
    x:Show()
    return x
end

local function Reset(pool)
    for i = 1, #pool do pool[i]:Hide() end
    pool.n = 0
end

--- A text's height, never less than its type size: offline (and for an empty string) it can say 0.
local function Height(fs, least) return math.max(least, fs:GetStringHeight() or 0) end

local function Text(page, colour, size, width, lines)
    local fs = Take(page.richParts.texts)
    Ink(fs, colour, TEXT_FONT, size)
    fs:SetWidth(width or 0)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(lines ~= 1)
    if fs.SetMaxLines then fs:SetMaxLines(lines or 0) end
    fs:SetSpacing(0)
    return fs
end

local function Flat(page, role, a, sub)
    local t = Take(page.richParts.paint)
    Paint(t, role, a)
    t:SetDrawLayer("BORDER", sub or 0)
    return t
end

--- A profile's Highlights ("denne delen på profiler kunne trengt litt mer fixing/styling", the owner, 2026-11-22):
--- the counts side by side, each over its name as the card's tiles are, and under them the nemesis with their
--- face and how often, in a row of their own. rows: { name, value, under, who (the nemesis's key), times }.
--- Down to where, and how many were drawn.
local function Highlights(page, rows, pad, inner, y, limit)
    local counts, nemesis, drawn = {}, nil, 0
    for _, row in ipairs(rows) do
        if row.who then nemesis = row else counts[#counts + 1] = row end
    end
    if #counts > 0 and y + 44 <= limit then
        local cell = inner / #counts
        for i, row in ipairs(counts) do
            local x = pad + (i - 0.5) * cell
            local n = Text(page, INK, 16)
            n:SetText(row[2])
            n:SetPoint("TOP", page, "TOPLEFT", x, -y)
            local name = Text(page, FADED, 9, cell - 4, 1)
            name:SetJustifyH("CENTER")
            name:SetText(row[1]:upper())
            name:SetPoint("TOP", page, "TOPLEFT", x, -(y + 19))
            local under = Text(page, FADED, 9, cell - 4, 1)
            under:SetJustifyH("CENTER")
            under:SetText(row[3] or "")
            under:SetPoint("TOP", page, "TOPLEFT", x, -(y + 31))
            if i > 1 then
                local div = Flat(page, "rule")
                div:SetPoint("TOPLEFT", page, "TOPLEFT", pad + (i - 1) * cell, -(y + 1))
                div:SetSize(1, 39)
            end
            drawn = drawn + 1
        end
        y = y + 48
    end
    if nemesis and y + 36 <= limit then
        local band = Flat(page, "stripe")
        band:SetPoint("TOPLEFT", page, "TOPLEFT", pad - 4, -y)
        band:SetSize(inner + 8, 36)
        local bar = Flat(page, "blood", 0.9, 1)
        bar:SetPoint("TOPLEFT", page, "TOPLEFT", pad - 4, -y)
        bar:SetSize(3, 36)
        local f = Take(page.richParts.faces)
        f:SetPoint("CENTER", page, "TOPLEFT", pad + 18, -(y + 18))
        f.face:Set({ key = nemesis.who })
        local room, stop = inner - 44, pad + inner - 4
        if nemesis.times then
            local n = Text(page, BLOOD, 17)
            n:SetText(nemesis.times)
            n:SetPoint("TOPRIGHT", page, "TOPLEFT", stop, -(y + 2))
            local under = Text(page, FADED, 9)
            under:SetText(nemesis[3] or "")
            under:SetPoint("TOPRIGHT", page, "TOPLEFT", stop, -(y + 22))
            room = room - math.ceil(math.max(TextWidth(n), TextWidth(under))) - 10
        end
        local head = Text(page, BLOOD, 9)
        head:SetText(nemesis[1]:upper())
        head:SetPoint("TOPLEFT", page, "TOPLEFT", pad + 40, -(y + 4))
        local name = Text(page, INK, 13, room, 1)
        name:SetText(nemesis[2])
        if TextWidth(name) > room then Ink(name, INK, TEXT_FONT, 11) end
        name:SetPoint("TOPLEFT", page, "TOPLEFT", pad + 40, -(y + 17))
        y = y + 36
        drawn = drawn + 1
    end
    return y, drawn
end

--- Draw d.rich on a page built with a rich layout. Returns how far down it went, for the buttons.
local function FillRich(page, d, L)
    local rich = d.rich
    local w, pad = L.w, L.padX
    local inner = w - 2 * pad
    local y = L.tilesY
    -- the tiles: a number, what it counts, and a line that says something about it
    local n = #rich.tiles
    if n > 0 then
        local tw = inner / n
        local tallest, divs = 0, {}
        for i, tile in ipairs(rich.tiles) do
            local v = Text(page, INK, 20)
            v:SetText(tile[1])
            v:SetPoint("TOP", page, "TOPLEFT", pad + (i - 0.5) * tw, -y)
            local k = Text(page, FADED, 9)
            k:SetText(tile[2]:upper())
            k:SetPoint("TOP", v, "BOTTOM", 0, -2)
            -- a zone's name may take two lines; a line under it (when the last was) has its own, so a
            -- long guild name is cut rather than pushing the time off the tile
            local s = Text(page, FADED, 10, tw - 6, tile[4] and 1 or 2)
            s:SetJustifyH("CENTER")
            s:SetText(tile[3] or "")
            s:SetPoint("TOP", k, "BOTTOM", 0, -2)
            local h = Height(v, 20) + Height(k, 10) + Height(s, 11) + 4
            if tile[4] then
                local s2 = Text(page, FADED, 10, tw - 6, 1)
                s2:SetJustifyH("CENTER")
                s2:SetText(tile[4])
                s2:SetPoint("TOP", s, "BOTTOM", 0, -1)
                h = h + Height(s2, 11) + 1
            end
            tallest = math.max(tallest, h)
            if i > 1 then
                local div = Flat(page, "rule")
                div:SetPoint("TOPLEFT", page, "TOPLEFT", pad + (i - 1) * tw, -(y + 2))
                divs[#divs + 1] = div
            end
        end
        for _, div in ipairs(divs) do div:SetSize(1, tallest - 2) end
        y = y + tallest + 12
    end
    -- the way to the next title
    local bar = rich.bar
    if bar then
        local track = Flat(page, "rule", 0.3)
        track:SetPoint("TOPLEFT", page, "TOPLEFT", pad, -y)
        track:SetSize(inner, 7)
        if bar.frac > 0 then
            local fill = Flat(page, "blood", 0.85, 1)
            fill:SetPoint("TOPLEFT", track, "TOPLEFT")
            fill:SetSize(math.max(1, math.min(1, bar.frac) * inner), 7)
        end
        local left = Text(page, FADED, 10)
        left:SetText(bar.left)
        left:SetPoint("TOPLEFT", page, "TOPLEFT", pad, -(y + 10))
        local right = Text(page, FADED, 10)
        right:SetText(bar.right)
        right:SetPoint("TOPRIGHT", page, "TOPLEFT", w - pad, -(y + 10))
        y = y + 35
    end
    -- the sections, as many as fit above the buttons and the signature: the last ones give way first
    local limit = L.h - L.signY - 22 - (#d.buttons > 0 and 34 or 0)
    for _, sec in ipairs(rich.sections) do
        if y + 32 > limit then break end
        local top, drawn = y, 0
        -- the section's name in red capitals, its rows' labels in plain grey words: in the same small grey
        -- capitals, every label read as one more heading (the owner, 2026-11-06)
        local head = Text(page, sec.ink or BLOOD, 10)        -- sec.ink: Kudos's green on the note card
        head:SetText(sec.head:upper())
        head:SetPoint("TOPLEFT", page, "TOPLEFT", pad, -y)
        local after = pad + math.ceil(TextWidth(head)) + 6
        local line = Flat(page, "rule")
        line:SetPoint("TOPLEFT", page, "TOPLEFT", after, -(y + 5))
        local ruleTo, link = w - pad, nil
        if sec.edit then
            link = Take(page.richParts.links)
            link.run = sec.edit[2]
            link.text:SetText(sec.edit[1])
            local wide = math.ceil(TextWidth(link.text)) + 4
            link:SetSize(wide, 16)
            link:SetPoint("TOPRIGHT", page, "TOPLEFT", w - pad, -(y - 3))
            ruleTo = ruleTo - wide - 6
        end
        line:SetSize(math.max(1, ruleTo - after), 1)
        y = y + 17
        if sec.kind == "highlights" then
            y, drawn = Highlights(page, sec.rows, pad, inner, y, limit)
        elseif sec.kind == "events" then
            for i, e in ipairs(sec.rows) do
                if y + 28 > limit then break end
                if i % 2 == 0 then
                    local stripe = Flat(page, "stripe")
                    stripe:SetPoint("TOPLEFT", page, "TOPLEFT", pad - 4, -(y - 1))
                    stripe:SetSize(inner + 8, 30)
                end
                local icon = Take(page.richParts.icons)
                icon:SetSize(22, 22)
                icon:SetPoint("TOPLEFT", page, "TOPLEFT", pad, -(y + 3))
                local coords = e.c and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[e.c]
                if coords then
                    icon:SetTexture(CLASS_ICONS)
                    icon:SetTexCoord(unpack(coords))
                else
                    icon:SetTexture(MEDIA .. "portrait")
                    icon:SetTexCoord(0, 1, 0, 1)
                end
                local room = inner - 30
                if e.right then
                    local r = Text(page, INK, 12)
                    r:SetText(e.right)
                    r:SetPoint("TOPRIGHT", page, "TOPLEFT", w - pad, -(y + 8))
                    room = room - math.ceil(TextWidth(r)) - 10
                end
                local t = Text(page, INK, 12, room, 1)
                t:SetText(e.text)
                -- a line a size smaller before it is cut, as a row's name (FillRow)
                if TextWidth(t) > room then Ink(t, INK, TEXT_FONT, 11) end
                t:SetPoint("TOPLEFT", page, "TOPLEFT", pad + 30, -(y + 2))
                local s = Text(page, FADED, 10, room, 1)
                s:SetText(e.under or "")
                s:SetPoint("TOPLEFT", page, "TOPLEFT", pad + 30, -(y + 17))
                y = y + 30
                drawn = drawn + 1
            end
        elseif sec.kind == "notes" then
            -- a note a row on a player's Shame or Kudos card (NotesUI.lua): its tag's icon, what it says on up to two
            -- lines, who wrote it and when under that, its votes at the right. The owner's pick of three mockups: "B"
            -- (2026-12-07). A row with plain set is a line of small type alone: "and 3 more."
            local function Plain(text)
                local t = Text(page, FADED, 11, inner, 1)
                t:SetText(text)
                t:SetPoint("TOPLEFT", page, "TOPLEFT", pad, -(y + 2))
                y = y + 18
                drawn = drawn + 1
            end
            local n, rows = 0, sec.rows
            for i, e in ipairs(rows) do
                if y + 14 > limit then break end
                if e.plain then
                    Plain(e.text)
                else
                    local room = inner - 30
                    local r
                    if e.right then
                        r = Text(page, INK, 12)
                        r:SetText(e.right)
                        r:SetPoint("TOPRIGHT", page, "TOPLEFT", w - pad, -(y + 5))
                        room = room - math.ceil(TextWidth(r)) - 10
                    end
                    local t = Text(page, INK, 12, room, 2)
                    t:SetText(e.text)
                    t:SetPoint("TOPLEFT", page, "TOPLEFT", pad + 30, -(y + 3))
                    local th = Height(t, 13)
                    local s = Text(page, FADED, 10, room, 1)
                    s:SetText(e.under or "")
                    s:SetPoint("TOPLEFT", page, "TOPLEFT", pad + 30, -(y + 3 + th + 3))
                    local h = math.max(30, 3 + th + 3 + Height(s, 11) + 4)
                    -- the whole row or none of it, as a fact's, and room under it for "and 3 more." while rows follow:
                    -- on a card of long notes that line was the one cut, and nothing said there were more (2026-12-07)
                    local after = i < #rows and 18 or 0
                    if h + after > limit - y then
                        t:Hide()
                        s:Hide()
                        if r then r:Hide() end
                        local left = 0
                        for j = i, #rows do left = left + (rows[j].plain and (rows[j].more or 0) or 1) end
                        if left > 0 and y + 14 <= limit then Plain(("and %d more."):format(left)) end
                        break
                    end
                    n = n + 1
                    if n % 2 == 0 then
                        local stripe = Flat(page, "stripe")
                        stripe:SetPoint("TOPLEFT", page, "TOPLEFT", pad - 4, -(y - 1))
                        stripe:SetSize(inner + 8, h)
                    end
                    local icon = Take(page.richParts.icons)
                    icon:SetSize(22, 22)
                    icon:SetPoint("TOPLEFT", page, "TOPLEFT", pad, -(y + 4))
                    icon:SetTexture(e.icon or (MEDIA .. "portrait"))
                    -- a tag's icon has its own dark border, trimmed as the note sheet trims it; a seal has none
                    if e.trim then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) else icon:SetTexCoord(0, 1, 0, 1) end
                    y = y + h + 1
                    drawn = drawn + 1
                end
            end
        else
            -- facts: a label in plain words, its value beside it, and after the value - on its line when it
            -- fits, else under it - a grey word on it ("best ever 11"); a row with no label is a paragraph
            local room = w - L.factX - pad
            for _, row in ipairs(sec.rows) do
                if y + 14 > limit then break end
                local k, v, more
                if row[1] then
                    k = Text(page, FADED, 11)
                    k:SetText(row[1])
                    k:SetPoint("TOPLEFT", page, "TOPLEFT", pad, -(y + 1))
                    v = Text(page, INK, 12, room)
                    v:SetPoint("TOPLEFT", page, "TOPLEFT", L.factX, -y)
                else
                    v = Text(page, INK, 12, inner)
                    v:SetPoint("TOPLEFT", page, "TOPLEFT", pad, -y)
                end
                v:SetSpacing(2)
                v:SetText(row[2] or "")
                local h = Height(v, 13)
                if row[1] and row[3] then
                    more = Text(page, FADED, 11, nil, 1)
                    more:SetText(row[3])
                    local used = math.ceil(TextWidth(v))
                    if h <= 16 and used + 8 + TextWidth(more) <= room then
                        more:SetPoint("TOPLEFT", page, "TOPLEFT", L.factX + used + 8, -(y + 1))
                    else
                        more:SetWidth(room)
                        more:SetPoint("TOPLEFT", page, "TOPLEFT", L.factX, -(y + h + 2))
                        h = h + 2 + Height(more, 11)
                    end
                end
                -- the whole row or none of it: its first line fitting said nothing of the second, and "died
                -- to them 5 / times" ran into the poster's buttons (the store pictures, 2026-11-10)
                if y + h > limit then
                    if k then k:Hide() end
                    v:Hide()
                    if more then more:Hide() end
                    break
                end
                y = y + math.max(18, h + 5)
                drawn = drawn + 1
            end
        end
        -- a heading whose first row did not fit goes too, and nothing after it fits either
        if drawn == 0 and #sec.rows > 0 then
            head:Hide()
            line:Hide()
            if link then link:Hide() end
            y = top
            break
        end
        y = y + 6
    end
    return y
end

local function BuildDetail(page, L)
    L = L or DETAIL
    page.layout = L
    page.back = CreateFrame("Button", nil, page)
    page.back:SetSize(220, 16)
    page.back:SetPoint("TOPLEFT", 24, -16)
    page.back.text = page.back:CreateFontString(nil, "ARTWORK")
    Ink(page.back.text, BLOOD, TEXT_FONT, 12)
    page.back.text:SetPoint("LEFT")
    page.back:SetScript("OnClick", function()
        turned = false
        Refresh()
    end)
    page.face = MakePortrait(page, L.face)
    page.face.tex:SetPoint("CENTER", page, "TOPLEFT", L.faceX, -L.faceY)
    page.big = page:CreateFontString(nil, "ARTWORK")
    Ink(page.big, BLOOD, TITLE_FONT, L.bigSize)
    page.big:SetPoint("TOP", page, "TOPLEFT", L.faceX, -L.bigY)
    page.caption = page:CreateFontString(nil, "ARTWORK")
    Ink(page.caption, INK, TEXT_FONT, 11)
    page.caption:SetPoint("TOP", page.big, "BOTTOM", 0, -1)
    page.seal = page:CreateTexture(nil, "ARTWORK")
    page.seal:SetSize(L.seal, L.seal)
    page.seal:SetPoint("TOPRIGHT", -L.sealX, -L.sealY)
    page.blood = page:CreateTexture(nil, "BORDER")
    page.blood:SetTexture(MEDIA .. "blood")
    page.blood:SetSize(170, 170)
    page.blood:SetPoint("CENTER", page, "RIGHT", -80, -10)
    page.blood:SetRotation(-0.5)
    page.blood:SetAlpha(0.4)
    page.title = page:CreateFontString(nil, "ARTWORK")
    Ink(page.title, BLOOD, TITLE_FONT, L.titleSize)
    page.title:SetPoint("TOPLEFT", L.titleX, -L.titleY)
    page.title:SetJustifyH("LEFT")
    page.title:SetWordWrap(false)                  -- one line: FillDetail steps the size down to fit
    page.name = page:CreateFontString(nil, "ARTWORK")
    Ink(page.name, INK, TITLE_FONT, 15)
    page.name:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -4)
    page.name:SetJustifyH("LEFT")
    page.name:SetWordWrap(false)
    page.info = page:CreateFontString(nil, "ARTWORK")
    Ink(page.info, FADED, TEXT_FONT, 11)
    page.info:SetPoint("TOPLEFT", page.name, "BOTTOMLEFT", 0, -3)
    page.info:SetJustifyH("LEFT")
    page.info:SetWordWrap(true)
    page.info:SetMaxLines(2)                       -- two at most: there is room for them over the tiles
    -- A page with room for the rich card: the small red line over the name, the number on a rank's wax
    -- seal, and the pools FillRich draws the rest from.
    if L.rich then
        page.kicker = page:CreateFontString(nil, "ARTWORK")
        Ink(page.kicker, BLOOD, TEXT_FONT, 10)
        page.kicker:SetPoint("BOTTOMLEFT", page.title, "TOPLEFT", 1, 2)
        page.sealNum = page:CreateFontString(nil, "OVERLAY")
        Ink(page.sealNum, SEAL_INK, TITLE_FONT, 16)
        page.sealNum:SetPoint("CENTER", page.seal, "CENTER", 0, 1)
        page.richParts = {
            texts = { n = 0, make = function() return page:CreateFontString(nil, "ARTWORK") end },
            paint = { n = 0, make = function() return page:CreateTexture(nil, "BORDER") end },
            icons = { n = 0, make = function() return page:CreateTexture(nil, "ARTWORK") end },
            faces = { n = 0, make = function()                   -- a portrait in a section's row (the nemesis)
                local f = CreateFrame("Frame", nil, page)
                f:SetSize(30, 30)
                f.face = MakePortrait(f, 30)
                f.face.tex:SetPoint("CENTER")
                return f
            end },
            links = { n = 0, make = function()                   -- a word to click on a section's heading (sec.edit)
                local b = CreateFrame("Button", nil, page)
                b.text = b:CreateFontString(nil, "ARTWORK")
                Ink(b.text, BLOOD, TEXT_FONT, 11)
                b.text:SetPoint("RIGHT")
                b:SetScript("OnClick", function(self) if self.run then self.run() end end)
                b:SetScript("OnEnter", function(self) self.text:SetTextColor(INK[1], INK[2], INK[3]) end)
                b:SetScript("OnLeave", function(self) self.text:SetTextColor(BLOOD[1], BLOOD[2], BLOOD[3]) end)
                return b
            end },
        }
    end
    -- below the portrait's number and its caption (on the ledger they end about 172 down)
    page.rule = page:CreateTexture(nil, "BORDER")
    Paint(page.rule, "rule")
    page.rule:SetHeight(1)
    page.rule:SetPoint("TOPLEFT", L.padX, -L.ruleY)
    page.rule:SetPoint("TOPRIGHT", -L.padX, -L.ruleY)
    -- between two parts of a card: a line that is "-" (a note card's Shame and its "Also has Kudos")
    page.divider = page:CreateTexture(nil, "BORDER")
    Paint(page.divider, "rule", 0.6)
    page.divider:SetHeight(1)
    page.labels, page.values = {}, {}
    for i = 1, 9 do
        local l = page:CreateFontString(nil, "ARTWORK")
        Ink(l, FADED, TEXT_FONT, 10)
        l:SetJustifyH("LEFT")
        local v = page:CreateFontString(nil, "ARTWORK")
        Ink(v, INK, TEXT_FONT, 12)
        v:SetJustifyH("LEFT")
        v:SetSpacing(2)
        page.labels[i], page.values[i] = l, v
    end
    page.sign = page:CreateFontString(nil, "ARTWORK")
    Ink(page.sign, INK, TITLE_FONT, 14)
    page.sign:SetPoint("BOTTOMRIGHT", -(L.padX + 2), L.signY)
    page.sign:SetText("- the Grudgekeeper")
    page.buttons = {}
    -- a third, under the first, where the layout has the room (third): a poster's Forget grudge. At its lowest
    -- it stands left of the signature, on its line, so it takes no room from the card's rows.
    for i = 1, L.third and 3 or 2 do
        local b = GK.MakeButton(page, 140, 22)
        if i == 1 then b:SetPoint("BOTTOMLEFT", L.padX, L.buttonY)
        elseif i == 2 then b:SetPoint("LEFT", page.buttons[1], "RIGHT", 6, 0)
        else b:SetPoint("TOPLEFT", page.buttons[1], "BOTTOMLEFT", 0, -4) end
        page.buttons[i] = b
    end
end

-- ---------------------------------------------------------------------------
-- An empty page, both sides: "høyre og venstre side på egentlig nesten hver eneste tab burde ha bedre empty state,
-- noe tekst som sier at det ikke har skjedd noe her siste X timene ... noe som kan fylle litt mer av vinduet?"; of
-- three mockups the owner picked C, the empty ledger (2026-12-01).
-- ---------------------------------------------------------------------------

--- An empty list's page, as an empty ledger: the empty text's first sentence in the title's type, the rest in small
--- type under it, both on the first two rows, and a faint ruled line under each row after them down to the foot.
--- empty nil or "": the list has rows, and all of it goes.
local function EmptyLedger(list, empty, top, perPage)
    local on = empty ~= nil and empty ~= ""
    local head, text = "", ""
    if on then
        head, text = empty:match("^(.-[%.!%?])%s+(.+)$")
        if not head then head, text = "", empty end
    end
    list.empty:ClearAllPoints()
    list.empty:SetPoint("TOPLEFT", list, "TOPLEFT", EMPTY_X, -(top + 12))
    list.empty:SetText(head)
    list.emptyText:ClearAllPoints()
    if head ~= "" then
        list.emptyText:SetPoint("TOPLEFT", list.empty, "BOTTOMLEFT", 0, -7)
    else
        list.emptyText:SetPoint("TOPLEFT", list, "TOPLEFT", EMPTY_X, -(top + 12))
    end
    list.emptyText:SetText(text)
    -- the first rule under the words, however many lines they took: a long guild's name wraps the first sentence
    local used = 12 + (head ~= "" and (tonumber(list.empty:GetStringHeight()) or 18) + 7 or 0)
        + (tonumber(list.emptyText:GetStringHeight()) or 26)
    local first = math.max(2, math.ceil((used + 6) / ROW_H))
    for i, t in ipairs(list.ruled) do
        local y = -(top + i * ROW_H)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", list, "TOPLEFT", 8, y)
        t:SetPoint("TOPRIGHT", list, "TOPRIGHT", -8, y)
        t:SetShown(on and i >= first and i <= perPage)
    end
end

--- The guild's week for an empty page's right side: the kills and deaths every guildie told for this week, yours as
--- well (GK.Board), and the kill orders the guild got since the reset.
local function GuildWeek()
    local k, d = 0, 0
    for _, r in ipairs(GK.Board(true)) do k, d = k + (r.k or 0), d + (r.d or 0) end
    local since = math.max(0, time() - GK.WeekStart())
    return k, d, #GK.FulfilledLately(nil, since)
end

-- the Grudgekeeper's line over the guild's week, by the page; any other page gets the first
local QUIET_SAID = "A quiet page is only a grudge still waiting for its name."
local QUIET_SAYS = { Karma = "Kind words and bad blood alike: the Grudgekeeper writes both down." }
local QUIET_WORDS = { "Kills", "Deaths", "Orders got" }

--- The right page's words for an empty list on a page with no card of its own (the News, Karma): a line from the
--- Grudgekeeper under a small ornament, a rule, and the guild's week in three numbers. Built on the ledger's own
--- right page only (Build); a card page elsewhere has none.
local function BuildQuiet(page)
    local q = CreateFrame("Frame", nil, page)
    q:SetAllPoints()
    q:Hide()
    page.quiet = q
    local W = PAGE_W
    local diamond = q:CreateTexture(nil, "ARTWORK")
    Paint(diamond, "blood")
    diamond:SetSize(7, 7)
    diamond:SetRotation(math.pi / 4)
    diamond:SetPoint("TOP", q, "TOP", 0, -64)
    for _, side in ipairs({ -1, 1 }) do
        local line = q:CreateTexture(nil, "BORDER")
        Paint(line, "rule", 0.6)
        line:SetSize(64, 1)
        line:SetPoint("CENTER", diamond, "CENTER", side * 44, 0)
    end
    q.said = q:CreateFontString(nil, "ARTWORK")
    Ink(q.said, INK, TITLE_FONT, 17)
    q.said:SetWidth(W - 90)
    q.said:SetJustifyH("CENTER")
    q.said:SetSpacing(4)
    q.said:SetPoint("TOP", diamond, "BOTTOM", 0, -22)
    local rule = q:CreateTexture(nil, "BORDER")
    Paint(rule, "rule", 0.6)
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", q, "TOPLEFT", 30, -220)
    rule:SetPoint("TOPRIGHT", q, "TOPRIGHT", -30, -220)
    q.label = q:CreateFontString(nil, "ARTWORK")
    Ink(q.label, FADED, TEXT_FONT, 10)
    q.label:SetPoint("TOP", rule, "BOTTOM", 0, -16)
    q.nums, q.words = {}, {}
    for i, word in ipairs(QUIET_WORDS) do
        local n = q:CreateFontString(nil, "ARTWORK")
        Ink(n, i == 3 and BLOOD or INK, TITLE_FONT, 28)
        n:SetPoint("TOP", q, "TOP", (i - 2) * 104, -268)
        local w = q:CreateFontString(nil, "ARTWORK")
        Ink(w, FADED, TEXT_FONT, 10)
        w:SetPoint("TOP", n, "BOTTOM", 0, -4)
        w:SetText(word:upper())
        q.nums[i], q.words[i] = n, w
    end
    q.foot = q:CreateFontString(nil, "ARTWORK")
    Ink(q.foot, FADED, TEXT_FONT, 10)
    q.foot:SetWidth(W - 70)
    q.foot:SetJustifyH("CENTER")
    q.foot:SetPoint("TOP", q, "TOP", 0, -330)
end

--- The quiet words filled for the page they stand on (its name), or put away (nil).
local function FillQuiet(page, name)
    local q = page.quiet
    if not q then return end
    q:SetShown(name ~= nil)
    if not name then return end
    q.said:SetText(QUIET_SAYS[name] or QUIET_SAID)
    local inGuild = IsInGuild and IsInGuild() or false
    q.label:SetText(inGuild and "THE GUILD THIS WEEK" or "YOUR WEEK")
    local k, d, got = GuildWeek()
    q.nums[1]:SetText(tostring(k))
    q.nums[2]:SetText(tostring(d))
    q.nums[3]:SetText(tostring(got))
    q.foot:SetText(inGuild and "Since the weekly reset, from every guildie who runs Grudgekeeper." or "Since the weekly reset.")
end

--- With no card, the page is blank but for the signature: no rule under nothing, and "choose a row" only
--- when the list has rows to choose (in the game it sat beside "0 open orders"). quiet: the ledger's page name, when
--- its list is empty and it has no card of its own - its right page says the quiet words (FillQuiet).
local function FillDetail(page, d, anyRows, quiet)
    FillQuiet(page, not d and not anyRows and quiet or nil)
    local L = page.layout
    local rich = L.rich and d and d.rich or nil
    if page.richParts then
        for _, pool in pairs(page.richParts) do Reset(pool) end
        page.kicker:SetText("")
        page.sealNum:SetText("")
    end
    page.rule:SetShown(d ~= nil and not rich)
    if not d then
        page.face:SetShown(false)
        page.title:SetText("")
        page.name:SetText("")
        page.info:SetText(anyRows and "Choose a row on the left." or "")
        page.big:SetText("")
        page.caption:SetText("")
        page.seal:Hide()
        page.blood:Hide()
        for i = 1, #page.labels do page.labels[i]:SetText("") page.values[i]:SetText("") end
        for _, b in ipairs(page.buttons) do b:Hide() end
        page.divider:Hide()
        return
    end
    page.face:SetShown(true)
    page.face:Set(d)
    -- the rich card's head: its kicker over the name, the name, and under it the title or the nemesis
    local title, sub, seal
    if rich then title, sub, seal = rich.head, rich.sub or "", rich.seal
    else title, sub, seal = d.title or "", d.name or "", d.seal end
    -- The title on one line, beside the seal (or to the edge without one): a long name steps down in size
    -- until it fits rather than breaking in two ("Kriger-" over "Skaalvik" in the Inspect tab, 2026-11-05).
    local room = L.w - L.titleX - (seal and (L.sealX + L.seal + 4) or L.padX)
    page.title:SetWidth(room)
    page.title:SetText(title)
    local size = L.titleSize
    Ink(page.title, BLOOD, TITLE_FONT, size)
    while size > 14 and TextWidth(page.title) > room do
        size = size - 1
        Ink(page.title, BLOOD, TITLE_FONT, size)
    end
    -- The name and what they are stop short of the seal as the title does: "Level 59 Windshaper Skyborne Warrior"
    -- ran under a kill order's seal ("overlapp på texten her", the owner's screenshot, 2026-11-20). The line
    -- under the name goes on to a second line where it is long.
    page.name:SetWidth(room)
    page.name:SetText(sub)
    page.info:SetWidth(room)
    -- what they are right under the name when nothing stands between (a poster's enemy who is no nemesis)
    page.info:ClearAllPoints()
    page.info:SetPoint("TOPLEFT", sub ~= "" and page.name or page.title, "BOTTOMLEFT", 0, -3)
    page.info:SetText((rich and rich.info) or d.info or "")
    page.big:SetText(rich and "" or (d.big or ""))
    page.caption:SetText(rich and "" or (d.caption or ""))
    page.seal:SetShown(seal ~= nil)
    if seal then page.seal:SetTexture(MEDIA .. seal) end
    page.blood:SetShown(d.blood == true)
    local y
    if rich then
        Ink(page.kicker, rich.kickerInk or BLOOD, TEXT_FONT, 10)      -- Kudos's green on the note card
        page.kicker:SetText((rich.kicker or ""):upper())
        page.sealNum:SetText(rich.sealNum or "")
        for i = 1, #page.labels do page.labels[i]:SetText("") page.values[i]:SetText("") end
        y = FillRich(page, d, L)
    else
        y = L.linesY
    end
    -- a card without a rich form, as lines: a short "Label: value" as two columns, anything else as a
    -- paragraph
    local lines = rich and {} or d.lines
    -- d.buttonsTop: the buttons go over the lines (a note card, whose lines run to two parts)
    local first = page.buttons[1]
    if d.buttonsTop then
        first:ClearAllPoints()
        first:SetPoint("TOPLEFT", L.padX, -y)
        y = y + 32
    end
    page.divider:Hide()
    for i = 1, rich and 0 or #page.labels do
        local l, v = page.labels[i], page.values[i]
        local line = lines[i]
        l:ClearAllPoints()
        v:ClearAllPoints()
        if line == "-" then
            l:SetText("")
            v:SetText("")
            page.divider:ClearAllPoints()
            page.divider:SetPoint("TOPLEFT", L.padX, -(y + 8))
            page.divider:SetPoint("TOPRIGHT", -L.padX, -(y + 8))
            page.divider:Show()
            y = y + 20
        elseif line then
            local label, value = Split(line)
            if label then
                l:SetPoint("TOPLEFT", L.padX, -(y + 2))
                -- a heading with nothing beside it has the line to itself
                l:SetWidth(value == "" and (L.w - 2 * L.padX) or (L.valueX - L.padX - 4))
                l:SetText(label:upper())
                v:SetPoint("TOPLEFT", L.valueX, -y)
                v:SetWidth(L.w - L.valueX - L.padX)
            else
                l:SetText("")
                v:SetPoint("TOPLEFT", L.padX, -y)
                v:SetWidth(L.w - 2 * L.padX)
            end
            v:SetText(value)
            y = y + math.max(18, (v:GetStringHeight() or 14) + 6, label and (l:GetStringHeight() or 0) + 6 or 0)
        else
            l:SetText("")
            v:SetText("")
        end
    end
    -- the buttons right under the lines, where the eye already is (at the foot of the page they sat
    -- under a hand's width of nothing) - but never down into the signature
    if L.h and not d.buttonsTop then
        first:ClearAllPoints()
        first:SetPoint("TOPLEFT", L.padX, -math.min(y + 10, L.h - L.signY - 48))
    end
    for i, b in ipairs(page.buttons) do
        local spec = d.buttons[i]
        b:SetShown(spec ~= nil)
        if spec then
            b:SetText(spec[1])
            b:SetScript("OnClick", function()
                spec[2]()
                if page.refill then page.refill() else Refresh() end
            end)
        end
    end
end

--- The ledger's card on a page of someone else's (the Inspect tab): built with its own layout (see
--- DETAIL), filled from GK.RecordCard or GK.PosterCard; refill is called after one of its buttons.
function GK.BuildCardPage(page, layout, refill)
    BuildDetail(page, layout)
    page.back:Hide()
    page.refill = refill
end

function GK.FillCardPage(page, d) FillDetail(page, d, false) end

--- The ledger's own card at the ledger's size, on a page of someone else's: the profile window (Profile.lua),
--- which shows a player as the ledger's right page does. Filled with GK.FillCardPage.
function GK.BuildLedgerCard(page, refill)
    BuildDetail(page, DETAIL)
    page.back:Hide()
    page.refill = refill
end

--- The card a spec opens, as GK.ShowInLedger makes it: nil when there is nothing to show of it.
function GK.CardForSpec(spec) return DetailCard(spec) end

--- The parchment's tone (see Tone), for a page of ours drawn elsewhere.
GK.Tone = function(tex, r, g, b) Tone(tex, r, g, b) end

-- ---------------------------------------------------------------------------
-- The whole window
-- ---------------------------------------------------------------------------
--- The game's tabs under the frame, as the character window has them. Open, all of them: the enemy's
--- pages, then a step apart the friendly ones (side = "right"). Folded the window is one page wide, too
--- narrow for all of them: only the active page's group, then a step apart a last tab that switches to
--- the other group. Each tab at its words' width; if a row is still wider than the window, the chosen
--- tab keeps its width and the others share what is left (the game's own PanelTemplates_ResizeTabsToFit
--- does the same, but wants the tabs in one numbered row).
local TabSide                    -- made with the tabs' art, below: under the frame, or down its right side

--- The icon on a tab folded: ours as drawn, the game's cut round like ours - the square's border trimmed and
--- the round mask on (as Blizzard rounds an icon, AlertFrameSystems.lua) - so they sit together as medallions.
local function SetTabIcon(t, path)
    t.icon:SetTexture(path)
    local game = path:sub(1, #ICONS) == ICONS
    local a, b = game and 0.08 or 0, game and 0.92 or 1
    t.icon:SetTexCoord(a, b, a, b)
    if game and not t.iconMasked then
        t.icon:AddMaskTexture(t.iconMask)
    elseif not game and t.iconMasked then
        t.icon:RemoveMaskTexture(t.iconMask)
    end
    t.iconMasked = game
end

local function PlaceTabs(folded)
    local current = GK.LedgerPages[tab]
    local friends = current ~= nil and current.side == "right"
    local row = {}
    for _, t in ipairs(win.tabs) do
        local show = not folded or (t.side == "right") == friends
        t:SetShown(show)
        if show then row[#row + 1] = t end
    end
    win.swap:SetShown(folded)
    if folded then
        win.swap:SetText(friends and "Enemies" or "Friends")
        row[#row + 1] = win.swap
    end
    -- down the side only in the heavy art, which is drawn as a side tab; the game's thin art is not. Every
    -- tab, the hidden ones too, so none waits the other way round for the next fold
    local side = folded and win.swap.heavy ~= nil
    for _, t in ipairs(win.tabs) do TabSide(t, side) end
    TabSide(win.swap, side)
    for i, t in ipairs(row) do
        t.gap = (i > 1 and (t == win.swap or t.side ~= row[i - 1].side)) and GROUP_GAP or TAB_GAP
    end
    if side then
        -- down the right side, an icon each (TabSide); the switch shows the group it switches to
        SetTabIcon(win.swap, SWAP_ICON[friends and "Enemies" or "Friends"])
        for i, t in ipairs(row) do
            t:SetSize(TAB_BUTTON_H, SIDE_LEN)
            t:ClearAllPoints()
            if i == 1 then t:SetPoint("TOPLEFT", win, "TOPRIGHT", -TAB_TUCK, -SIDE_TOP)
            else t:SetPoint("TOPLEFT", row[i - 1], "BOTTOMLEFT", 0, -t.gap) end
        end
        return
    end
    local width, chosen = 0, nil
    for i, t in ipairs(row) do
        PanelTemplates_TabResize(t, TAB_PAD)
        width = width + t:GetWidth() + (i > 1 and t.gap or 0)
        if t.selected then chosen = t end
    end
    local room = (folded and FOLDED.W or OPEN.W) - 24
    if width > room and #row > 1 then
        local gaps = 0
        for i, t in ipairs(row) do if i > 1 then gaps = gaps + t.gap end end
        local share = math.floor((room - gaps - (chosen and chosen:GetWidth() or 0)) / (#row - (chosen and 1 or 0)))
        for _, t in ipairs(row) do
            if t ~= chosen then PanelTemplates_TabResize(t, TAB_PAD, share) end
        end
    end
    -- Open, the friendly pages sit at the frame's right edge, apart from the enemy's ("skyv shame og kudos
    -- lenger ut til høyre", the owner, 2026-11-07); folded under the frame (no heavy art), the row runs on
    -- from the left.
    local firstRight
    if not folded then
        for i, t in ipairs(row) do
            if t.side == "right" then firstRight = i break end
        end
    end
    for i, t in ipairs(row) do
        t:ClearAllPoints()
        if i == 1 then t:SetPoint("TOPLEFT", win, "BOTTOMLEFT", 12, TAB_TUCK)
        elseif not firstRight or i < firstRight then t:SetPoint("TOPLEFT", row[i - 1], "TOPRIGHT", t.gap, 0) end
    end
    if firstRight then
        for i = #row, firstRight, -1 do
            local t = row[i]
            if i == #row then t:SetPoint("TOPRIGHT", win, "BOTTOMRIGHT", -12, TAB_TUCK)
            else t:SetPoint("TOPRIGHT", row[i + 1], "TOPLEFT", -row[i + 1].gap, 0) end
        end
    end
end

local function Layout()
    local folded, body = Folded(), Body()
    local b = body and WIDE or (folded and FOLDED or OPEN)
    win:SetSize(b.W, b.H)
    -- the skin's background: the parchment, or in classic the frame's own panel, as Guildhall has it. The
    -- settings are on that dark panel in either skin, with no inner frame (the owner's pick A, 2026-11-22)
    if settingsOn or GK.Classic() then
        win.sheet:SetAtlas("heavybronze-frame-background")
        win.sheet:SetDesaturation(0)
        win.sheet:SetVertexColor(1, 1, 1)
    else
        win.sheet:SetTexture(MEDIA .. (folded and "sheet_single" or "sheet_wide"))
        win.sheet:SetTexCoord(0, 1, 0, 1)            -- an atlas before it leaves its corner of the art behind
        Tone(win.sheet)
    end
    win.divider:SetShown(not folded and not body)    -- folded there is one page: nothing to divide; a body divides itself
    if settingsOn then win.divider:Hide() end        -- the settings draw their own, at the menu's edge
    -- a body frames itself (the War Map's bronze frame round its map): the inner frame round it too was a frame in a
    -- frame, "dobbel ramme" (the owner, 2026-12-17), and the mockup has none there
    win.inner:SetShown(not settingsOn and not body)
    -- The frame's edge over the tabs' tops (they are at the frame's own level, Tab), and under the inner frame and the
    -- pages as before; the template makes it at the frame's own level too. A body may lay its art under the edge (the
    -- War Map's map, filled to the frame, 2026-12-17): there it goes over the body's own two lowest levels, the
    -- window's +1 and +2, and stays under the X.
    if type(win.NineSlice) == "table" then win.NineSlice:SetFrameLevel(win:GetFrameLevel() + (body and 3 or 1)) end
    -- folded, the tabs down the right side stay on the screen with the frame (PlaceTabs)
    win:SetClampRectInsets(0, folded and -(TAB_H_ON - TAB_TUCK) or 0, 0, 0)
    win.list:ClearAllPoints()
    win.list:SetPoint("TOPLEFT", b.x, -b.y)
    win.detail:ClearAllPoints()
    win.detail:SetPoint("TOPLEFT", folded and b.x or b.x2, -b.y)
    PlaceTabs(folded)
    win.fold:Set(folded)
    win.fold:SetShown(not body)                      -- a body is one wide page: nothing to fold
    for _, def in ipairs(GK.LedgerPages) do
        if def.bodyFrame then
            def.bodyFrame:ClearAllPoints()
            def.bodyFrame:SetPoint("TOPLEFT", WIDE.x, -WIDE.y)
            def.bodyFrame:SetShown(def == body)
        end
    end
end

-- a switch of skin (Core.lua's GK.SetLook) redraws the texts and lines; the background and panels are ours
GK.OnLook(function()
    if not win then return end
    Layout()
    Refresh()
end)

--- Keep the left edge where it is when the window changes width: anchor it by its top left first.
local function KeepLeft()
    local l, t = win:GetLeft(), win:GetTop()
    if l and t then
        win:ClearAllPoints()
        win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
    end
end

local function Fold(on)
    GK.db.ledgerFolded = on or nil
    turned = false
    if settingsOn then SetSettings(false) end        -- the fold is the ledger's: back to its pages
    KeepLeft()
    Layout()
    Refresh()
end

--- One of the heavy art's atlases over a tab (HEAVY, at the top), cut in six: two rows - what stretches with
--- the tab's height, then the cut corners - by three columns - a corner, what stretches with its width, a
--- corner. Under the frame turned a quarter clockwise: the art's x runs down the tab, its y from the tab's
--- right to its left. Down the frame's side as it lies (HeavyCoords): its x across the tab, its y down it.
local function HeavyPieces(t, info, layer, sub, cut, fade)
    local l, r, top, bottom = info.leftTexCoord, info.rightTexCoord, info.topTexCoord, info.bottomTexCoord
    local function U(x) return l + (r - l) * x / HEAVY_SIZE end
    local function V(y) return top + (bottom - top) * y / HEAVY_SIZE end
    local S, C = HEAVY_SIZE, HEAVY_CORNER
    local rows, cols = { { cut, S - C }, { S - C, S } }, { { S - C, S }, { C, S - C }, { 0, C } }
    -- with a fade, a short row of its own on top, as long on screen as in the art (TabLook)
    if fade then rows = { { cut, cut + fade }, { cut + fade, S - C }, { S - C, S } } end
    local set = { fade = fade }
    for i, x in ipairs(rows) do
        set[i] = {}
        for j, y in ipairs(cols) do
            local p = t:CreateTexture(nil, layer, nil, sub)
            p:SetTexture(info.file or info.filename)
            p.u, p.v = { U(x[1]), U(x[2]) }, { V(y[1]), V(y[2]) }      -- its piece of the art (HeavyCoords)
            set[i][j] = p
        end
    end
    return set
end

--- The pieces' corners of the art for the way the tab hangs (t.sideways): under the frame the art a quarter
--- turned clockwise; down its right side the art as it lies, as drawn - square side against the frame, cut
--- corners out. The glow's short fade from the frame's edge goes with it: down from the top, or across from
--- the left (HeavyTab says why it fades).
local function HeavyCoords(t)
    local side = t.sideways
    for key, set in pairs(t.heavy) do
        local full = key == "hover" and HOVER_ALPHA or 1
        for i, row in ipairs(set) do
            for _, p in ipairs(row) do
                local u, v = p.u, p.v
                if side then
                    p:SetTexCoord(u[1], u[2], v[1], v[2])
                else
                    -- top left, bottom left, top right, bottom right: the art's bottom left, bottom right,
                    -- top left, top right - the quarter turn
                    p:SetTexCoord(u[1], v[2], u[2], v[2], u[1], v[1], u[2], v[1])
                end
                if set.fade and i == 1 then
                    if side then
                        p:SetGradient("HORIZONTAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, full))
                    else
                        p:SetGradient("VERTICAL", CreateColor(1, 1, 1, full), CreateColor(1, 1, 1, 0))
                    end
                end
            end
        end
    end
end

--- Forever's heavy art in place of the tab's thin art: false, and the tab left as the game draws it, when
--- the client has any of the three missing (the client's data has all three, build 70425).
local function HeavyTab(t)
    local info = {}
    for key, atlas in pairs(HEAVY) do
        info[key] = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
        if not (info[key] and (info[key].file or info[key].filename)) then return false end
    end
    t.heavy = {
        ground = HeavyPieces(t, info.ground, "BACKGROUND", 1, HEAVY_CUT),
        glow = HeavyPieces(t, info.glow, "BORDER", 0, GLOW_CUT, GLOW_FADE),
        edge = HeavyPieces(t, info.edge, "BORDER", 1, HEAVY_CUT),
        hover = HeavyPieces(t, info.glow, "HIGHLIGHT", 0, GLOW_CUT, GLOW_FADE),
    }
    for i, row in ipairs(t.heavy.hover) do
        for _, p in ipairs(row) do
            p:SetBlendMode("ADD")
            if i > 1 then p:SetAlpha(HOVER_ALPHA) end        -- the fade's row has it in its gradient, below
        end
    end
    -- The glow begins where the frame's edge ends (TabLook) and fades in from nothing there, over its top
    -- GLOW_FADE. Begun there at full it stopped hard against the edge: "hover gløden har litt hard kant
    -- opp mot ramma ... ser cutoff" (the owner, 2026-11-08). Begun behind the edge instead it showed
    -- through the edge's lower band, which is not solid ("nope", the owner's screenshot the same day: the
    -- band yellow over the tab's sides only). Faded down the whole of the sides, they were brightest just
    -- over the cut corners, which begin at full - "fortsatt en strek midt over gløden?" (the next
    -- screenshot: 115 then 60 across that seam). A gradient's first colour is its bottom, as the game's
    -- nameplates fade theirs (Blizzard_NamePlates.lua) - and as those screenshots showed, brighter down.
    -- The hover's faintness goes into the gradient itself: with SetAlpha as well, the fade's row ended at
    -- full, about twice the rest of the hover glow ("fortsatt glød cut midt på?", the owner, 2026-11-09:
    -- 97 then 49 across that seam, as 1 to 0.45) - the gradient's colours carry an alpha, and it won.
    HeavyCoords(t)
    -- the game's thin art and its glow stay, unseen: the tab's least width is theirs (PanelTemplates_TabResize)
    for _, k in ipairs({ "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive",
        "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do
        if type(t[k]) == "table" then t[k]:SetAlpha(0) end
    end
    return true
end

--- The heavy art laid out for the tab's state: the chosen tab longer and lit, as the game's own chosen
--- tab is longer. The glow, lit or hover, starts below the frame's edge (HeavyTab says why).
local function TabLook(t)
    local on = t.selected and true or false
    -- the icon (folded, down the side) in the middle of what shows of the tab, as far out from the edge as
    -- the words under the frame sit down from it: 1 toward the edge, and 2 out on the chosen, longer tab
    t.icon:SetPoint("CENTER", t, "CENTER", on and -TAB_TEXT_Y_ON or -TAB_TEXT_Y, 0)
    if not t.heavy then return end
    local h, C = on and TAB_H_ON or TAB_H, HEAVY_CORNER
    for key, set in pairs(t.heavy) do
        local from = (key == "glow" or key == "hover") and TAB_TUCK or 0
        -- the rows' depths out from the frame's edge: the fade's own (the glow), what stretches, the cut
        -- corners - down the tab under the frame, across it down the frame's side
        local tall = set.fade and { set.fade, h - C - from - set.fade, C } or { h - C - from, C }
        local at = from
        for i, row in ipairs(set) do
            for j, p in ipairs(row) do
                p:ClearAllPoints()
                if t.sideways then
                    -- a row of the art is a column here, its three pieces down the tab: the art's bottom
                    -- (piece 1) at the tab's bottom, what stretches with the tab's length between the corners
                    p:SetWidth(tall[i])
                    if j == 2 then
                        p:SetPoint("TOPLEFT", t, "TOPLEFT", at, -C)
                        p:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", at, C)
                    else
                        local corner = j == 1 and "BOTTOMLEFT" or "TOPLEFT"
                        p:SetHeight(C)
                        p:SetPoint(corner, t, corner, at, 0)
                    end
                else
                    p:SetHeight(tall[i])
                    if j == 2 then
                        p:SetPoint("TOPLEFT", t, "TOPLEFT", C, -at)
                        p:SetPoint("TOPRIGHT", t, "TOPRIGHT", -C, -at)
                    else
                        p:SetWidth(C)
                        p:SetPoint(j == 1 and "TOPLEFT" or "TOPRIGHT", t, j == 1 and "TOPLEFT" or "TOPRIGHT", 0, -at)
                    end
                end
            end
            at = at + tall[i]
        end
    end
    for _, row in ipairs(t.heavy.glow) do
        for _, p in ipairs(row) do p:SetShown(on) end
    end
end

--- Hang a tab under the frame (side false) or down its right side (side true, folded): the art turned or as
--- it lies (HeavyCoords), and its words, or down the side its icon in their place (Tab, SetTabIcon).
TabSide = function(t, side)
    side = side and true or false
    if t.sideways == side then return end
    t.sideways = side
    t.Text:SetShown(not side)
    t.icon:SetShown(side)
    if not side then t:SetHeight(TAB_BUTTON_H) end
    if t.heavy then HeavyCoords(t) end
    TabLook(t)
end

--- The settings up in the ledger (on), or its pages again. While they are up no tab is chosen, so every
--- one of them is a way back; the Settings button stays pressed in, and a click on it goes back as well.
SetSettings = function(on)
    settingsOn = on and true or false
    win.settingsPage:SetShown(settingsOn)
    win.settings:SetButtonState(settingsOn and "PUSHED" or "NORMAL", settingsOn)
    for j, t in ipairs(win.tabs) do
        t.selected = not settingsOn and j == tab
        if t.selected then PanelTemplates_SelectTab(t) else PanelTemplates_DeselectTab(t) end
        TabLook(t)
    end
end

--- Out of the settings to the page they lay over, folded again if it was (the settings are two pages wide).
local function LeaveSettings()
    if not settingsOn then return end
    SetSettings(false)
    KeepLeft()
    Layout()
end

local function SelectTab(i)
    -- the tab of the page under the settings: back to that page as it was
    if settingsOn and i == tab then
        LeaveSettings()
        return Refresh()
    end
    LeaveSettings()
    local wasBody = GK.LedgerPages[tab] and GK.LedgerPages[tab].body
    tab, offset, turned = i, 0, false
    -- ...and on the right page the top name of its list, not the row chosen there the last time it was up:
    -- "når vi bytter tabs, burde høyre page swappe til top navn i hvilken enn liste den tabben har" (the
    -- owner, 2026-11-14). Whatever opens a page on a row of its own (GK.OpenOrder, GK.ShowLedgerPage) sets
    -- it after this; the window opened again with no page asked for (GK.OpenWindow()) keeps what it had.
    selected[i], pinned = nil, nil
    -- the game's chosen look on its tab: raised and joined to the frame, and not clickable again
    SetSettings(false)
    if wasBody or GK.LedgerPages[i].body then        -- to or from a page with a body: the window changes shape
        KeepLeft()
        Layout()
    end
    PlaceTabs(Folded())                              -- folded, the row shows the group of the page
    Refresh()
end

--- A frame drawn from an atlas cut in nine, so its corners stay as drawn at any size - the ledger open is
--- far wider than the art, folded much narrower. corner: the corner pieces, in the art's pixels and on
--- screen. Without the atlas' numbers it is the art stretched whole, as Skillwright draws it.
--- The art is common-insideframe (107 x 107 in Forever): the profession window's inner panel, thin lines
--- with a small curl at each corner, see-through inside - the frame the owner pointed at in Skillwright
--- (2026-11-06). Options_InnerFrame was tried first and is a filled panel: it laid a second sheet, out of
--- place, over the page ("nå er det blitt skikkelig ødelagt").
local function InnerFrame(parent, atlas, corner)
    local f = CreateFrame("Frame", nil, parent)
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
    local file = info and (info.file or info.filename)
    if not (file and (info.width or 0) > 2 * corner and (info.height or 0) > 2 * corner) then
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints()
        t:SetAtlas(atlas)
        return f
    end
    local du = (info.rightTexCoord - info.leftTexCoord) * corner / info.width
    local dv = (info.bottomTexCoord - info.topTexCoord) * corner / info.height
    local u = { info.leftTexCoord, info.leftTexCoord + du, info.rightTexCoord - du, info.rightTexCoord }
    local v = { info.topTexCoord, info.topTexCoord + dv, info.bottomTexCoord - dv, info.bottomTexCoord }
    f.file, f.u, f.v, f.corner = file, u, v, corner           -- for a line in the same art (the divider)
    local function Piece(col, row)
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetTexture(file)
        t:SetTexCoord(u[col], u[col + 1], v[row], v[row + 1])
        return t
    end
    local tl, tr, bl, br = Piece(1, 1), Piece(3, 1), Piece(1, 3), Piece(3, 3)
    for _, c in ipairs({ { tl, "TOPLEFT" }, { tr, "TOPRIGHT" }, { bl, "BOTTOMLEFT" }, { br, "BOTTOMRIGHT" } }) do
        c[1]:SetSize(corner, corner)
        c[1]:SetPoint(c[2])
    end
    local top, bottom, left, right = Piece(2, 1), Piece(2, 3), Piece(1, 2), Piece(3, 2)
    top:SetPoint("TOPLEFT", tl, "TOPRIGHT")
    top:SetPoint("BOTTOMRIGHT", tr, "BOTTOMLEFT")
    bottom:SetPoint("TOPLEFT", bl, "TOPRIGHT")
    bottom:SetPoint("BOTTOMRIGHT", br, "BOTTOMLEFT")
    left:SetPoint("TOPLEFT", tl, "BOTTOMLEFT")
    left:SetPoint("BOTTOMRIGHT", bl, "TOPRIGHT")
    right:SetPoint("TOPLEFT", tr, "BOTTOMLEFT")
    right:SetPoint("BOTTOMRIGHT", br, "TOPRIGHT")
    return f
end

--- One of the game's tabs under the frame. Its size and place are PlaceTabs' alone: the template's own
--- OnShow and OnEvent size it to its words again, which undid a row squeezed to fit the folded window.
--- It sits at the frame's own level, under its edge (Build raises the edge), in Forever's heavy art
--- (HeavyTab), its text in the middle of what shows; the game's select and deselect read the two offsets.
local function Tab(text, onClick, icon)
    local t = CreateFrame("Button", nil, win, "PanelTabButtonTemplate")
    t:SetFrameLevel(win:GetFrameLevel())
    t.deselectedTextY, t.selectedTextY = TAB_TEXT_Y, TAB_TEXT_Y_ON
    t:SetText(text)
    t:SetScript("OnShow", nil)
    t:SetScript("OnEvent", nil)
    t:SetScript("OnClick", function(self)
        GK.Sound("IG_CHARACTER_INFO_TAB")
        onClick(self)
    end)
    -- folded, down the frame's side: an icon in its words' place (TabSide), and its name on the mouse
    t.icon = t:CreateTexture(nil, "ARTWORK")
    t.icon:SetSize(TAB_ICON, TAB_ICON)
    t.icon:Hide()
    t.iconMask = t:CreateMaskTexture()
    t.iconMask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE",
        "CLAMPTOBLACKADDITIVE")
    t.iconMask:SetAllPoints(t.icon)
    SetTabIcon(t, icon or (ICONS .. "INV_Misc_QuestionMark"))       -- a page that brought none
    t:HookScript("OnEnter", function(self)
        if not self.sideways then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self:GetText() or "")
        GameTooltip:Show()
    end)
    t:HookScript("OnLeave", function(self)
        if self.sideways then GameTooltip:Hide() end
    end)
    HeavyTab(t)
    TabLook(t)
    return t
end

local function Build()
    -- The game's own frame: its bronze edges, title bar and X. Its flat grey backdrop gives way to the
    -- parchment, where Guildhall puts its wood panel.
    win = CreateFrame("Frame", "GrudgekeeperFrame", UIParent, "SettingsFrameTemplate")
    win:SetSize(OPEN.W, OPEN.H)
    win:SetClampedToScreen(true)
    win:EnableMouse(true)
    win:SetPoint("CENTER", 0, 30)
    if type(win.Bg) == "table" then win.Bg:Hide() end
    if type(win.NineSlice) == "table" and win.NineSlice.Text then win.NineSlice.Text:SetText("Grudgekeeper") end
    win.sheet = win:CreateTexture(nil, "BACKGROUND")       -- the look's background (Layout)
    win.sheet:SetPoint("TOPLEFT", 7, -18)
    win.sheet:SetPoint("BOTTOMRIGHT", -3, 3)
    -- what is written on the pages (+3), the fold beside the X (the X's own level)
    local level = win:GetFrameLevel()
    win.list = CreateFrame("Frame", nil, win)
    win.list:SetFrameLevel(level + 3)
    win.list:SetSize(PAGE_W, PAGE_H)
    BuildList(win.list)
    win.detail = CreateFrame("Frame", nil, win)
    win.detail:SetFrameLevel(level + 3)
    win.detail:SetSize(PAGE_W, PAGE_H)
    BuildDetail(win.detail)
    BuildQuiet(win.detail)                             -- what it says beside an empty list (FillQuiet)
    -- the settings' page (Options.lua draws on it): the whole frame, as their own window was, so what is
    -- on it sits where it sat there
    win.settingsPage = CreateFrame("Frame", "GrudgekeeperSettings", win)
    win.settingsPage:SetFrameLevel(level + 3)
    win.settingsPage:SetAllPoints()
    win.settingsPage:Hide()
    -- One thin inner frame round both pages, the profession window's own as Skillwright has it
    -- (common-insideframe, its corners kept as drawn at any size), and one line between the pages. Two
    -- bronze inset boxes, one per page, "ser litt rart ut" - "hva med den tynne rammen som hadde litt
    -- border pynt? ... bare en strek som deler hver side" (the owner, 2026-11-06). Over the sheet, under
    -- the pages.
    win.inner = InnerFrame(win, "common-insideframe", 32)
    win.inner:SetFrameLevel(level + 2)
    win.inner:SetPoint("TOPLEFT", FX - 8, -(FY - 6))
    win.inner:SetPoint("BOTTOMRIGHT", -(FX - 8), FB - 8)
    -- The line between the pages, in the same art: a strip of the frame's own left edge, run from its top
    -- line to its bottom one down the middle. The edge's line sits LINE_X in from the piece's outer side
    -- (measured on the owner's screenshot, 2026-11-06: about 3.5 of its 32), so the strip starts that much
    -- left of the middle, and is only as wide as the line and its shading. (The Settings window's
    -- divider stood on end was tried first and drew nothing.)
    local LINE_X, STRIP = 4, 8
    local mid = FX + PAGE_W + FGAP / 2 - (FX - 8)            -- the middle, from the inner frame's left
    win.divider = win.inner:CreateTexture(nil, "ARTWORK")
    if win.inner.file then
        local u, v = win.inner.u, win.inner.v
        win.divider:SetTexture(win.inner.file)
        win.divider:SetTexCoord(u[1], u[1] + (u[2] - u[1]) * STRIP / win.inner.corner, v[2], v[3])
    else
        Paint(win.divider, "rule")
    end
    win.divider:SetWidth(STRIP)
    win.divider:SetPoint("TOPLEFT", win.inner, "TOPLEFT", mid - LINE_X, -LINE_X)
    win.divider:SetPoint("BOTTOMLEFT", win.inner, "BOTTOMLEFT", mid - LINE_X, LINE_X)
    -- a page's own body (def.body): its frame, filled by the page the first time it is up (Refresh)
    for _, def in ipairs(GK.LedgerPages) do
        if def.body then
            def.bodyFrame = CreateFrame("Frame", nil, win)
            def.bodyFrame:SetFrameLevel(level + 3)
            def.bodyFrame:SetSize(BODY_W, PAGE_H)
            def.bodyFrame:Hide()
        end
    end
    -- the tabs (PlaceTabs puts them under the frame)
    win.tabs = {}
    for i, def in ipairs(GK.LedgerPages) do
        local t = Tab(def.name, function() SelectTab(i) end, def.icon)
        t.side = def.side
        win.tabs[i] = t
    end
    -- folded: the last tab of the row, which switches to the other group of pages
    win.swap = Tab("Friends", function()
        local toRight = not (GK.LedgerPages[tab] and GK.LedgerPages[tab].side == "right")
        for i, def in ipairs(GK.LedgerPages) do
            if (def.side == "right") == toRight then return SelectTab(i) end
        end
    end)
    PanelTemplates_DeselectTab(win.swap)
    win.swap:Hide()
    -- the template's X: its click is our own, as the template's HideUIPanel does nothing in combat. Over
    -- the edge, now the edge is raised: the X sits on its corner.
    local close = type(win.ClosePanelButton) == "table" and win.ClosePanelButton
        or CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetScript("OnClick", function() win:Hide() end)
    close:SetFrameLevel(level + 4)
    win.close = close
    -- The fold: the spells panel's own button beside the X (the owner's screenshot, 2026-11-06), the
    -- game's red square with the arrow - out to open the window, in to fold it to one page. Its own
    -- button with the template's atlases, not MaximizeMinimizeButtonFrameTemplate: that one keeps a state
    -- of its own and resets it from a CVar on show, and ours is GK.db.ledgerFolded. Against the X, 1 apart,
    -- as the world map and the spells panel have theirs.
    local fold = CreateFrame("Button", nil, win)
    fold:SetFrameLevel(close:GetFrameLevel())
    fold:SetPoint("RIGHT", close, "LEFT", -1, 0)
    fold:SetSize(24, 24)
    fold:SetHighlightAtlas("RedButton-Highlight", "ADD")
    function fold:Set(folded)
        local art = folded and "RedButton-Expand" or "RedButton-Condense"
        self:SetNormalAtlas(art)
        self:SetPushedAtlas(art .. "-Pressed")
        self.tip = folded and "Show both pages" or "Fold to one page"
    end
    fold:SetScript("OnClick", function()
        GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
        Fold(not Folded())
    end)
    fold:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.tip or "Fold to one page", 1, 1, 1)
        GameTooltip:Show()
    end)
    fold:SetScript("OnLeave", function() GameTooltip:Hide() end)
    win.fold = fold
    -- Letters and Settings, the same red squares beside the fold (art/make_grudgekeeper_buttons.py: the game
    -- has no gear or letter in that series), with the game's own glow on them. At the foot of the list they
    -- were "litt i veien" (the owner, 2026-11-18): "bedre å ha noe top right?" A count on the letters while
    -- some are unread; a right-click reads them all, as Read all at the foot did.
    local function TitleButton(art, anchor, tip, onClick)
        local b = CreateFrame("Button", nil, win)
        b:SetFrameLevel(close:GetFrameLevel())
        b:SetSize(24, 24)
        b:SetPoint("RIGHT", anchor, "LEFT", -1, 0)
        b:SetNormalTexture(MEDIA .. art)
        b:SetPushedTexture(MEDIA .. art .. "_down")
        b:SetHighlightAtlas("RedButton-Highlight", "ADD")
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", function(self, button)
            GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            onClick(self, button)
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            for n, line in ipairs(tip()) do
                if n == 1 then GameTooltip:AddLine(line, 1, 1, 1) else GameTooltip:AddLine(line, nil, nil, nil, true) end
            end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return b
    end
    win.settings = TitleButton("button_settings", fold, function()
        if settingsOn then return { SETTINGS or "Settings", "Click again, or any tab, to go back." } end
        return { SETTINGS or "Settings", "Grudgekeeper's settings: letters, warnings, sharing, the theme." }
    end, function()
        -- the settings (Options.lua), a page of the ledger over both of its own; pressed in while they are up
        if settingsOn then
            LeaveSettings()
            Refresh()
        else
            GK.OpenOptions()
        end
    end)
    win.letters = TitleButton("button_letters", win.settings, function()
        local n = GK.Unread()
        local out = { n > 0 and ("Letters - %d unread"):format(n) or "Letters",
            "New kill orders, your new titles and what you are owed. A letter disappears once you've read and "
                .. "closed it, but Grudgekeeper keeps what it said." }
        if n > 1 then out[#out + 1] = "Right-click: read them all" end
        return out
    end, function(_, button)
        if button == "RightButton" then
            if GK.Unread() > 0 then GK.ReadAllLetters() end
        else
            GK.OpenLetters()
        end
    end)
    -- the count: a small blood-red disc on its corner, while letters wait unread
    local count = CreateFrame("Frame", nil, win.letters)
    count:SetSize(14, 14)
    count:SetPoint("TOPRIGHT", 5, 5)
    count:SetFrameLevel(win.letters:GetFrameLevel() + 2)
    count.disc = count:CreateTexture(nil, "ARTWORK")
    count.disc:SetAllPoints()
    count.disc:SetColorTexture(BLOOD[1], BLOOD[2], BLOOD[3], 1)
    count.mask = count:CreateMaskTexture()
    count.mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE",
        "CLAMPTOBLACKADDITIVE")
    count.mask:SetAllPoints(count.disc)
    count.disc:AddMaskTexture(count.mask)
    count.text = count:CreateFontString(nil, "OVERLAY")
    count.text:SetFont(TEXT_FONT, 9, "OUTLINE")
    count.text:SetTextColor(1, 0.89, 0.6)
    count.text:SetPoint("CENTER", 0, 0)
    win.letters.count = count
    function win.letters:Update()
        local n = GK.Unread()
        self.count:SetShown(n > 0)
        self.count.text:SetText(n > 9 and "9+" or tostring(n))
        -- with no letter waiting it has nothing to open: a read letter is gone once closed (Letters.lua)
        local any = #GK.char.letters > 0
        self:SetEnabled(any)
        local art = self:GetNormalTexture()
        if art then art:SetDesaturated(not any) end
    end
    win:Hide()
    if LIB.RegisterWindow then LIB.RegisterWindow(win, GK.db, "window") end
    GK.ScaleWindow(win, "window")                    -- at the Window size picked, its place measured at it (Core.lua)
    win:HookScript("OnShow", function() Refresh() end)
    -- a sheet opened on the ledger (a note, a kill order, the who-picker) closes with it (Letters.lua); a
    -- card pinned from outside goes too, a look at one player: opened again, the page is as it was
    win:HookScript("OnHide", function()
        pinned = nil
        grudgesWho = nil                             -- another character's grudges were a quick look (D3)
        GK.CloseLedgerSheets()
        LeaveSettings()                              -- opened again, it opens on its pages
        for k in pairs(searched) do searched[k] = nil end     -- and on whole lists (the search box, #75)
        if win.list.search then
            win.list.search:ClearFocus()
            win.list.search.tab = nil
        end
    end)
    Layout()
    SelectTab(tab)
end

--- The row whose detail shows: the chosen one if it is still there, else the page's own default.
local function Chosen(items)
    local key = selected[tab]
    if key then
        for _, it in ipairs(items) do
            if it.key == key then return it end
        end
    end
    local def = GK.LedgerPages[tab]
    local first = def.default and def.default(items)
    if first then return first end
    for _, it in ipairs(items) do
        if not it.header and not it.faded and not it.past then return it end
    end
    return nil
end

-- Who sees each page (the design's "Who sees each page"): "vi må tydeliggjøre ting som hører kun til guild osv i
-- header/subheader" (the owner, 2026-11-30). A page's def.tag() names its view's: GUILD ONLY, PUBLIC or ONLY YOU, nil
-- where a page mixes them (Kill orders' Mine, You). Only while the public board is on (picked the same day): without
-- it nothing is public, and a player who never turns it on sees no new mark.
local TAG_SAYS = {
    ["GUILD ONLY"] = "Only your guild sees what is on this page.",
    PUBLIC = "Players on your faction can see this, not just your guild.",
    ["ONLY YOU"] = "Nothing on this page is ever sent. Only you see it.",
}

--- The page's tag: after the title, short of the page's button; where a long button leaves no room there, at the right
--- end of the views' row when nothing stands there (rowFree); else none, rather than one over something else.
--- The Death Note's "?" (def.nudge): left of the page's buttons when the title leaves it room, else at the end of the
--- line under the title. With Add guild beside Add someone it sat on "Death Note" itself (a player's screenshot,
--- 2026-12-19). Nothing is read back from the frames: the widths are the buttons' own and the texts'.
local function PlaceNudge(list, action, subText, tagAtRow)
    local n = list.nudge
    if not n:IsShown() then return end
    n:ClearAllPoints()
    local buttons = action and (list.add:GetWidth() + (list.add2:IsShown() and list.add2:GetWidth() + 6 or 0)) or 0
    local left = PAGE_W - 4 - buttons - 8 - 28
    -- the page's tag (PageTag) stands after the title when it is not at the tabs' end
    local titleEnd = 10 + TextWidth(list.title) + ((list.tag:IsShown() and not tagAtRow) and list.tag:GetWidth() + 8 or 0)
    if left >= titleEnd + 8 then
        n:SetSize(28, 28)
        n:SetPoint("RIGHT", list, "TOPLEFT", left + 28, -25)            -- level with the buttons (14 down, 22 high)
    else
        n:SetSize(22, 22)
        local x = subText ~= "" and 12 + TextWidth(list.sub) + 6 or 12
        n:SetPoint("LEFT", list, "TOPLEFT", math.min(x, PAGE_W - 4 - 22), -50)   -- the sub line, 44 down
    end
end

local function PageTag(list, tag, action, linksEnd, rowFree)
    local t = list.tag
    t:Hide()
    if not tag then return end
    t.word, t.says = tag, TAG_SAYS[tag]
    t.text:SetText(tag)
    local c = tag == "PUBLIC" and BLOOD or FADED
    t.text:SetTextColor(c[1], c[2], c[3])
    t:SetBackdropBorderColor(c[1], c[2], c[3], 0.8)
    local w = math.ceil(TextWidth(t.text)) + 8
    t:SetSize(w, 16)
    t:ClearAllPoints()
    local x = 10 + TextWidth(list.title) + 8
    local second = list.add2:IsShown() and list.add2:GetWidth() + 6 or 0
    if x + w <= PAGE_W - 12 - (action and list.add:GetWidth() + second or 0) then
        t:SetPoint("LEFT", list.title, "LEFT", x - 10, 0)
        t:Show()
    elseif rowFree and linksEnd + 12 + w <= PAGE_W - 12 then
        t:SetPoint("RIGHT", list, "TOPRIGHT", -12, -(TAB_INK_Y + 9))
        t:Show()
        return true                                    -- at the tabs' right end, where the search box stands short of it
    end
end

Refresh = function()
    if not (win and win:IsShown()) then return end
    win.letters:Update()                               -- the title bar's letters button and its count
    -- the settings over both pages: the list and the card wait under them, as they were
    local body = Body()
    win.list:SetShown(not settingsOn and not body)
    win.detail:SetShown(not settingsOn and not body)
    if settingsOn or body then
        if win.versus then win.versus:Hide() end
        if body then body.body(body.bodyFrame) end
        return
    end
    local folded = Folded()
    local def = GK.LedgerPages[tab]
    local items, empty = def.items()
    local listed = #items                              -- before a search: the sort box stays while it finds nobody
    local list, detail = win.list, win.detail
    -- a card pinned from outside marks no row; one that has nothing to show any more lets the page choose
    local card = pinned and DetailCard(pinned)
    if not card then pinned = nil end
    -- the guild on watch's view has the versus page where a card would be, unless a card was asked for
    local versus = not pinned and def.versus and def.versus() or nil
    -- the list page
    list.title:SetText(def.name)
    -- the page's views as ink tabs on the paper, under the title, with a rule under the row of them
    local links = def.links and def.links() or {}
    local last
    local linksEnd = 10                                -- where the row of them ends, from the page's left
    for i, b in ipairs(list.links) do
        local l = links[i]
        b:SetShown(l ~= nil)
        if l then
            b:Set(l.text, l.on)
            b.click, b.tip = l.click, l.tip
            b:ClearAllPoints()
            if last then b:SetPoint("LEFT", last, "RIGHT", TAB_INK_GAP, 0) else b:SetPoint("TOPLEFT", 10, -TAB_INK_Y) end
            linksEnd = linksEnd + (last and TAB_INK_GAP or 0) + (b:GetWidth() or 0)
            last = b
        end
    end
    list.tabRule:SetShown(last ~= nil)
    local rules = last ~= nil and def.rules ~= nil and def.rules() and true or false
    list.rules:SetShown(rules)
    if rules then
        list.rules:Set("Rules", false)                 -- in the skin of the moment, as the tabs are
        list.rules:ClearAllPoints()
        list.rules:SetPoint("TOPRIGHT", list, "TOPRIGHT", -12, -TAB_INK_Y)
    end
    local sortable, mineShown = def.sortable == true, MineShown(def)
    list.mine:SetShown(mineShown)
    if mineShown then
        list.mine:Set("Only mine", GK.db.mineOnly == true)
    end
    -- the search box (#75) at the tabs' right end, short of Only mine or Rules, as wide as the tabs leave room for; and
    -- the rows it finds, before the page's max and its sort
    -- the page's button, and who sees the page after the title or, where the button leaves no room there, at the tabs'
    -- right end: a tag says who reads the page, so it comes before the search box there
    local heads, action = Headings(def), Action(def)
    list.add:SetShown(action ~= nil)
    if action then list.add:Set(action) end
    local action2 = action and def.add2 or nil
    list.add2:SetShown(action2 ~= nil)
    if action2 then list.add2:Set(action2) end
    local tagAtRow = PageTag(list, def.tag and GK.PublicActive and GK.PublicActive() and def.tag() or nil, action,
        linksEnd, last ~= nil and not mineShown and not rules)
    local find = list.search
    local findRight = mineShown and list.mine.width + 14 or rules and list.rules:GetWidth() + 22
        or tagAtRow and list.tag:GetWidth() + 20 or 12
    local room = PAGE_W - findRight - (linksEnd + 14)
    local findShown = last ~= nil and room >= SEARCH_MIN
    find:SetShown(findShown)
    if findShown then
        if find.tab ~= tab then
            find.tab = tab
            find:SetText(searched[tab] or "")
        end
        find:SetWidth(math.min(SEARCH_W, room))
        find:ClearAllPoints()
        find:SetPoint("TOPRIGHT", list, "TOPRIGHT", -findRight, -(TAB_INK_Y - 2))
        find:Paint()
    end
    local query = findShown and searched[tab] or nil
    if query then
        items = GK.SearchItems(items, query)
        if #items == 0 then empty = ('No one here matches "%s".'):format(query) end
    end
    local all = #items                                 -- before the page's max (GK.SortItems)
    if def.sortable then items, all = GK.SortItems(items, def) end
    local chosen = not pinned and not versus and Chosen(items) or nil
    -- the tail (the leaderboard's "resets in 1 day") at the tabs' right end, short of Only mine. Where the search box or
    -- the page's tag stands there (#75), or the tabs leave it no room (the game's font is wider than ours, and
    -- Leaderboard had four tabs while the News was one), in the bottom left, level with the page count, where a picker
    -- would be; on a page with a picker or a foot line there, not at all. Not while a search is typed: Karma's "the
    -- latest 25 of 31" is not true of rows found among all 31, and the page count says how many it found.
    local pick = def.picker and def.picker(listed) or nil
    local tailRight = mineShown and list.mine.width + 14 or 12
    local tail = not query and last and def.linksTail and def.linksTail() or ""
    list.reset:ClearAllPoints()
    list.reset:SetText(tail)
    if tail ~= "" and (findShown or tagAtRow or TextWidth(list.reset) > PAGE_W - tailRight - linksEnd - 8) then
        local footed = #items > 0 and def.foot and def.foot() ~= nil
        -- a line of its own, so a capital: "Resets in 1 day", "The latest 25 of 55"
        list.reset:SetText((pick or footed) and "" or (tail:gsub("^%-%s+", ""):gsub("^%l", string.upper)))
        list.reset:SetPoint("LEFT", list, "BOTTOMLEFT", 12, 22)
    else
        list.reset:SetPoint("TOPRIGHT", list, "TOPRIGHT", -tailRight, -(TAB_INK_Y + 3))
    end
    list.picker:SetShown(pick ~= nil)
    if pick then
        list.picker:Set(pick)
        list.picker:ClearAllPoints()
        -- the bottom left, level with the page count (page.count, 16 up, and 22 is the count's 16 plus half its line): at the tabs' right end it was "cramped and
        -- messy", and "There's like space in the lower left" (the user, 2026-11-27)
        list.picker:SetPoint("LEFT", list, "BOTTOMLEFT", 6, 22)
    end
    -- the line under the title on a page without tabs, decided here and not read back: the game's GetText gives
    -- no "" for an empty line
    list.sub:ClearAllPoints()
    list.sub:SetPoint("TOPLEFT", 12, -44)
    list.sub:SetWidth(last and 0 or (PAGE_W - 24 - (mineShown and list.mine.width + 10 or 0)))
    local subText = not last and def.sub and def.sub(items, all) or ""
    list.sub:SetText(subText)
    list.underline:SetShown(#heads > 0)
    -- the foot's line: a page with no rows says it in its empty text
    local footText = #items > 0 and def.foot and def.foot() or nil
    local top, perPage, footY = ListFrame(def, last ~= nil or subText ~= "", footText ~= nil, pick ~= nil)
    if list.top ~= top then
        list.top = top
        for i, row in ipairs(list.rows) do row:SetPoint("TOPLEFT", 4, -(top + (i - 1) * ROW_H)) end
    end
    list.nudge:SetShown(def.nudge ~= nil and def.nudge() and true or false)
    PlaceNudge(list, action, subText, tagAtRow)
    local sortKey = GK.SortKey(def)
    for i, b in ipairs(list.heads) do
        local h = heads[i]
        b:ClearAllPoints()
        b:SetShown(h ~= nil)
        if not h then b.key, b.on = nil, false end
        if h then
            b.key, b.tip, b.help = sortable and h[4] or nil, h[5], h[6]
            b.on = b.key ~= nil and b.key == sortKey
            b:EnableMouse(b.key ~= nil or b.help ~= nil)
            b.text:SetText(h[1]:upper())
            Ink(b.text, b.on and BLOOD or FADED, TEXT_FONT, 10)
            b.line:SetShown(b.on)
            b:SetWidth(math.ceil(TextWidth(b.text)) + 2)
            if h[3] == "RIGHT" then b:SetPoint("BOTTOMRIGHT", list, "TOPLEFT", h[2] - 4, -(LIST_TOP - 6))
            elseif h[3] == "CENTER" then b:SetPoint("BOTTOM", list, "TOPLEFT", h[2] - 4, -(LIST_TOP - 6))
            else b:SetPoint("BOTTOMLEFT", list, "TOPLEFT", h[2], -(LIST_TOP - 6)) end
        end
    end
    -- whole pages: the page the offset falls in, and where it stops. Your own row on the leaderboard stays in sight: on
    -- a page it is not on, at its foot under a line ("vår egen rad kan vises og være sticky på bunn om det er mange
    -- rader/sider", the owner, 2026-12-02)
    local pin
    if def.pinMine then
        for i, it in ipairs(items) do
            if it.mine then
                pin = i
                break
            end
        end
    end
    local starts = GK.PageStarts(items, perPage, pin)
    list.starts = starts
    local at = 1
    for i, s in ipairs(starts) do
        if s <= offset then at = i end
    end
    offset = starts[at]
    local stop = starts[at + 1] or #items              -- the last item on this page
    local pinned = pin and #starts > 1 and (pin <= offset or pin > stop) and items[pin] or nil
    for i, row in ipairs(list.rows) do
        local it = offset + i <= stop and items[i + offset] or nil
        if not it and pinned and i == stop - offset + 1 then it = pinned end
        if it then
            row:Show()
            FillRow(row, it, chosen ~= nil and it.key == chosen.key)
            if it == pinned then row.over:Show() end           -- not in its place: the line says so
        else
            -- a row the list no longer reaches, under the mouse: its tooltip goes with it, as a heading's does
            if row.tipped then
                row.tipped = false
                GameTooltip:Hide()
            end
            row.hovered = false
            row:Hide()
        end
    end
    EmptyLedger(list, #items == 0 and empty or nil, top, perPage)
    local more = #starts > 1
    list.count:SetShown(more)
    list.prev:SetShown(more)
    list.next:SetShown(more)
    if more then
        list.count:SetText(offset + 1 == stop and ("%d of %d"):format(stop, #items)
            or ("%d-%d of %d"):format(offset + 1, stop, #items))
        list.prev:SetEnabled(at > 1)
        list.next:SetEnabled(at < #starts)
    end
    -- the foot's line, beside the pager when there is one
    list.foot:SetWidth(more and PAGE_W - 150 or PAGE_W - 24)
    list.foot:SetText(footText or "")
    list.foot:ClearAllPoints()
    list.foot:SetPoint("BOTTOMLEFT", 12, footY)
    -- the detail: the right-hand page, or the page turned
    local showDetail = not folded or turned
    list:SetShown(not folded or not turned)
    detail:SetShown(showDetail and not versus)
    if versus and not win.versus then
        win.versus = Versus.Build(win, detail, function()
            turned = false
            Refresh()
        end)
    end
    if win.versus then win.versus:SetShown(showDetail and versus ~= nil) end
    if showDetail and versus then Versus.Fill(win.versus, versus ~= "" and versus or nil, folded) end
    detail.back:SetShown(folded)
    detail.back.text:SetText("\194\171 Back to " .. def.name:lower())
    if showDetail and not versus then FillDetail(detail, card or DetailCard(chosen and chosen.select), #items > 0, def.name) end
end

function GK.OpenWindow(page)
    if not win then Build() end
    if page and win.tabs[page] then SelectTab(page) end
    win:Show()
    win:Raise()
    Refresh()
end

-- The Leaderboard's old name, "Guild" until 2026-11-30, when the public board's leaderboard came beside the guild's and
-- it took back its own (#28, the owner): what opens it by that name lands on it (GK.OpenLedgerView). The News, a view of
-- it from 2026-11-29 (#16), is a page of its own again since 2026-12-01.
local MERGED = { Guild = "board" }

--- A page by its name ("Grudges"): past the first two, a page's number can move (GK.AddLedgerPage).
function GK.OpenLedgerPage(name)
    if MERGED[name] then return GK.OpenLedgerView("Leaderboard", MERGED[name]) end
    for i, def in ipairs(GK.LedgerPages) do
        if def.name == name then return GK.OpenWindow(i) end
    end
    GK.OpenWindow(1)
end

--- The kill orders page, on this order (by its key) when it has a row there: under Guild while it is open, under
--- Done for a week once got. Else the page as it was.
function GK.OpenOrder(orderKey)
    local o = type(orderKey) == "string" and GK.Store().orders[orderKey]
    local done = o and ordersPage.Done(o)
    -- whatever was shown: that order's row
    if done then ordersPage.view = "done" else ordersPage.All() end
    GK.OpenWindow(1)                                 -- first: choosing the tab starts the page afresh
    if o and o.state ~= "o" and not done then
        -- an order that is over has no row on the page, which lists the open ones: its card, pinned over it
        pinned = PosterSpec(o.n, o, o)
        turned = turned or Folded()
        Refresh()
    elseif o then
        selected[1] = (done and "d:" or "o:") .. orderKey
        -- the turn of the list its row is on, so the row marked is in sight (Refresh finds the turn's start)
        for n, it in ipairs(GK.LedgerPages[1].items()) do
            if it.key == selected[1] then
                offset = n - 1
                break
            end
        end
        turned = turned or Folded()                  -- folded: the page turned to it
        Refresh()
    end
end

function GK.ToggleWindow()
    if win and win:IsShown() then win:Hide() else GK.OpenWindow() end
end

function GK.CloseWindow()
    if win then win:Hide() end
end

--- The page the settings are drawn on (Options.lua): the frame's whole inside, over the list and the card.
function GK.LedgerSettingsPage()
    if not win then Build() end
    return win.settingsPage
end

--- The ledger open on its settings, its tabs under them to go back by. Folded it opens to both pages, its
--- left edge where it was; it folds again when they are left.
function GK.ShowLedgerSettings()
    if not win then Build() end
    if not settingsOn then
        SetSettings(true)
        KeepLeft()
        Layout()
    end
    win:Show()
    win:Raise()
    Refresh()
end

--- The ledger at a page found by its name, in one of its views: Grudges' "me", "killed" or "guild"; Leaderboard's
--- "week", "all", "public" (while the public board is on), or "board" (the leaderboard, on the week or all time as it
--- was); Kill orders' "guild", "mine" or "done". The News's old "orders" view is Kill orders' Done, and the
--- Leaderboard's "news" view (#16) the News page.
function GK.OpenLedgerView(name, view)
    if name == "News" and view == "orders" then name, view = "Kill orders", "done" end
    if name == "Leaderboard" and view == "news" then name, view = "News", nil end
    if MERGED[name] then name, view = "Leaderboard", MERGED[name] end
    if name == "Grudges" then grudgesView = (view == "guild" or view == "killed") and view or "me" end
    if name == "Leaderboard" then
        if view == "board" then guildView = guildView == "all" and "all" or "week"
        else guildView = (view == "all" or view == "public") and view or "week" end
    end
    if name == "Kill orders" then ordersPage.view = (view == "mine" or view == "done") and view or "guild" end
    if name == "News" then newsView = view == "mine" and "mine" or "guild" end
    GK.OpenLedgerPage(name)
end

-- Where a card opened from outside the book looks for a row about them, after the page that is up: an
-- enemy on your Death list, then your Grudges, who killed you and who killed the guild (an open order on them
-- goes first of all, GK.ShowInLedger); a guildie or you on the You page (yours) and the leaderboard;
-- a note's card on the lists it is from.
local HOMES = { poster = { "Death Note", "Grudges" }, record = { "You", "Leaderboard" },
    card = { "Karma" } }                 -- both its views (RowAtHome)

--- Is this row about whom the spec is: the same kind of card, on the same player (GK.SameName: another
--- realm spelling, a surname one side left off). A card made by a function says whose it is with key.
local function About(it, spec)
    local s = it.select
    if it.header or it.faded or not s or s.kind ~= spec.kind then return false end
    local a, b
    if s.kind == "poster" then a, b = s.t and s.t.key, spec.t and spec.t.key
    else a, b = s.key, spec.key end
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    if s.kind == "record" and LIB.IsMyStoredName(a) and LIB.IsMyStoredName(b) then return true end
    return a == b or GK.SameName(a, b)
end

--- A page's row about them: its place in the page's items and its key, or nil.
local function RowAbout(i, spec)
    local def = GK.LedgerPages[i]
    if not def.items then return nil end           -- a page with a body of its own (the War Map) has no rows
    local items = def.items()
    if def.sortable then items = GK.SortItems(items, def) end
    for n, it in ipairs(items) do
        if About(it, spec) then return n, it.key end
    end
end

--- As RowAbout, on a page with views in each of those where a row is a player's card: it is left in the one that
--- has them, and as it was where none has.
local function RowAtHome(i, spec)
    local def = GK.LedgerPages[i]
    if not def.views then return RowAbout(i, spec) end
    local was = def.getView()
    -- a page that keeps its view (def.keepView, the Guild tab) looks in the one that is up first: a guildie's card
    -- opened from outside left All time for This week, where nearly everyone also is
    -- (only one of its views: the News is no home for a card)
    local views = def.views
    if def.keepView then
        views = {}
        for _, view in ipairs(def.views) do
            if view == was then table.insert(views, 1, view) else views[#views + 1] = view end
        end
    end
    for _, view in ipairs(views) do
        def.setView(view)
        local n, key = RowAbout(i, spec)
        if n then return n, key end
    end
    def.setView(was)
end

--- Open the ledger on someone's card: whatever opened a card of its own before - the right-click menu on a
--- player, a kill order's pin on the map, a note's menu - opens it here, the card the ledger and the
--- Inspect tab draw. The small card of its own said less in a note's frame ("den 'profil' ved høyreklikk er
--- jo bare message boksen", the owner, 2026-11-16). spec: a row's select, { kind = "poster", t }, { kind =
--- "record", key, unit } or { kind = "card", make, key }. On the row about them: on the page that is up
--- if it has one, else an open kill order on them, else the first of their HOMES; on none, the card
--- pinned over the page as it is. Folded, the page is turned to it.
function GK.ShowInLedger(spec)
    if type(spec) ~= "table" or not DetailCard(spec) then return end
    if not win then Build() end
    local at, n, key
    if win:IsShown() then
        n, key = RowAbout(tab, spec)
        if n then at = tab end
    end
    local o = not at and spec.kind == "poster" and GK.OrderOn(spec.t.key, spec.t.guid)
    if o and o.state == "o" and o.key then
        GK.OpenOrder(o.key)            -- as a letter opens it: folded under No bounty, it is shown
        return
    end
    for _, name in ipairs(not at and HOMES[spec.kind] or {}) do
        for i, def in ipairs(GK.LedgerPages) do
            if def.name == name then
                n, key = RowAtHome(i, spec)
                if n then at = i end
                break
            end
        end
        if at then break end
    end
    if at and at ~= tab then SelectTab(at) end
    if at then
        selected[at], pinned = key, nil
        -- a card asked for shows over the versus page, whose rows open none
        local def = GK.LedgerPages[at]
        if def.versus and def.versus() then pinned = spec end
        offset = n - 1                 -- the turn of the list the row is on (Refresh finds its start)
    else
        pinned = spec
    end
    LeaveSettings()                    -- a card asked for: off the settings, to the page it is on
    turned = Folded() or turned
    win:Show()
    win:Raise()
    GK.Sound("IG_ABILITY_PAGE_TURN")
    Refresh()
end

--- The ledger open at a page found by its name, on the row with this key when the page has one; the book
--- open or folded (folded, nil: as it is) and the Guild tab on this week's or all time's leaderboard
--- (weeklyBoard, nil: as it is). For the screenshot mode (Shots.lua), which names the page it wants a picture
--- of. False when there is no such page.
function GK.ShowLedgerPage(name, rowKey, folded, weeklyBoard)
    if not win then Build() end
    for i, def in ipairs(GK.LedgerPages) do
        if def.name == name then
            if folded ~= nil and folded ~= Folded() then Fold(folded) end
            if weeklyBoard ~= nil then guildView = weeklyBoard and "week" or "all" end
            SelectTab(i)
            selected[i] = rowKey
            win:Show()
            win:Raise()
            Refresh()
            return true
        end
    end
    return false
end

--- Fold the ledger to one page (on) or open it to two, kept as the choice, as its own button does.
function GK.FoldLedger(on)
    if win then Fold(on) else GK.db.ledgerFolded = on or nil end
end

--- The ledger's frame and its tabs, which hang below it - folded, down its right side: what a picture of the
--- ledger has to take in.
function GK.LedgerFrames()
    if not win then return {} end
    local list = { win, win.swap }                  -- the swap tab: folded, the last of them
    for _, t in ipairs(win.tabs) do list[#list + 1] = t end
    return list
end

-- Once per burst of changes (GK.Changed gathers them); Refresh returns at once while the book is shut.
LIB.Listen("GRUDGEKEEPER_CHANGED", function() Refresh() end)
