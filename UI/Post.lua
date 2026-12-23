-- Grudgekeeper - writing a kill order: the who-picker's right half (Pick.lua), a short WANTED poster with whom it
-- is about in its window, the bounty and a line about why. "Post it" sends a new order to the guild or the public
-- board and closes the window; adding to a pot or changing yours keeps it, for the next one ("lukke add kill order
-- vinduet når man trykker post it ... la knappen være post it for både guild og public", the owner, 2026-12-02).
-- No gold changes hands now: whoever fulfils the order is paid by you, by mail (Mail.lua fills
-- the letter in). With the Death list's picker the same half holds your note.
-- It was a poster of its own that took the search's place: "litt kleint at den switcher til wanted posteren helt
-- ... vi utvider søkevinduet til dobbelt så bredt og har deler av designet for wanted posteren på høyre side. da
-- kan man trykke seg igjennom flere ... kan ha litt av assetsa men ikke alt, for det må passe inn med ramma og
-- burde bruke wow knapper isteden" (the owner, 2026-11-22), drawn first (art/mockups/round8). The paper is the
-- poster a fulfilled order is crossed out on (fx_poster, FxOrders.lua), with the game's own model of them in its
-- window (ShowModel, 2026-12-10). Until then a face we had painted for every race, which #68 called "obvious
-- AI-generated imagery": those files are in docs/wanted-paintings, not in the download.
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")      -- names by themselves (Core.lua, GK.Lib)

local MEDIA = "Interface\\AddOns\\Grudgekeeper\\Media\\"
local TEXT_FONT = "Fonts\\FRIZQT__.TTF"
local CLASS_ICONS = "Interface\\TargetingFrame\\UI-Classes-Circles"
local PORTRAIT_MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local INK, FADED, BLOOD = GK.INK, GK.FADED, GK.BLOOD     -- the skin's, as the picker's left half
local BACKING = { 0.59, 0.44, 0.27 }             -- behind the face, as on the fulfilled poster

-- The half, and the poster in it: fx_poster's paper, u 62-449 of its 512, its top with WANTED and the window, and
-- its torn foot right under that. The plain band between is left out: the window's own paper does that job.
local W, H = 312, 426
local POSTER_W, POSTER_Y = 170, 14
local PAPER_U0, PAPER_U1 = 62 / 512, 449 / 512
local NAT = POSTER_W / (PAPER_U1 - PAPER_U0)     -- the poster's own height at this width
local CUT_TOP, CUT_FOOT = 0.70, 0.875            -- of the texture's height
-- The window, as parts of the texture's side (printed by the import; FxOrders.lua has the same four), in the
-- half's units. The face a little over the window's frame, under the paper, as on the fulfilled poster.
local POSTER_X = (W - POSTER_W) / 2
local WIN_L = POSTER_X + (0.305 - PAPER_U0) / (PAPER_U1 - PAPER_U0) * POSTER_W
local WIN_R = POSTER_X + (0.688 - PAPER_U0) / (PAPER_U1 - PAPER_U0) * POSTER_W
local WIN_T, WIN_B = POSTER_Y + 0.273 * NAT, POSTER_Y + 0.660 * NAT
local FACE_K = 1.04

-- Where the writing stands, down from the half's top: the name under the poster, LEVEL under it, the heading, the
-- game's boxes, Kill on sight and how many of yours are open (a guild order of your own), the small print (lower
-- under Kill on sight, higher where there is no why box: a share of someone's pot), the button. The heading, the
-- boxes and the why went up eight to make room for Kill on sight (#122). A new public order's note sits under its
-- why, the dropdown a little taller than a box, and its small print under that (rule 2.11).
local L = { nameY = 208, name = 18, levelGap = 4, level = 10, head = 254, money = 274, why = 306,
    sight = 330, smallSight = 356, small = 336, smallPot = 306, pnote = 336, smallNote = 362,
    gold = 84, silver = 56, gap = 18, whyIn = 30,
    bar = 2, barIn = 24, barGap = 8, heading = 12,
    fullHead = 26, fullSay = 44, fullTop = 84, fullRow = 31, fullIn = 22, withdraw = 84, fullShown = 10, fullBar = 12 }

local frame
local target            -- { key, guid, c, r, rf, l }
local plan              -- GK.PostPlan of the target: pot is set when the sheet adds to someone else's open order

local mode = "order"    -- what the half is for: "order" or "track"
-- Which board an order goes on while the public board is on (rule 2.1, choice 3): Guild, chosen each time the sheet
-- opens, so going public is a choice made each time; or Public, which tightens the sheet - at most 50 gold, a week,
-- and one of three whys and a short note in place of the guild's words (rules 2.4, 2.5, 2.11).
local postTo = "guild"
local whyPick = "k"
local pnoteFor          -- whose public note the box holds: a new target starts it empty
local WHYS = { { "c", "Camping" }, { "g", "Ganking" }, { "k", "Killed me" } }
local openPublic = false        -- GK.OpenPublicPost: the sheet opens on Public
local function PublicOn() return GK.PublicActive ~= nil and GK.PublicActive() end
local function WhyWord(w)
    for _, x in ipairs(WHYS) do
        if x[1] == w then return x[2] end
    end
    return ""
end
local function Ink(fs, colour, font, size) GK.Ink(fs, colour, font, size) end

-- ---------------------------------------------------------------------------
-- The faces on a WANTED poster
-- ---------------------------------------------------------------------------
-- Each playable race by its file token. The two Skyborne share "Skyborne" and differ by the race's name (chrraces
-- 95 "High Order Skyborne", Alliance; 96 "Windshaper Skyborne", Horde).
local WANTED_FACES = { Human = "human", Orc = "orc", Dwarf = "dwarf", NightElf = "nightelf", Scourge = "undead",
    Tauren = "tauren", Gnome = "gnome", Troll = "troll" }
local RACE_NAMES = { Human = "Human", Orc = "Orc", Dwarf = "Dwarf", ["Night Elf"] = "NightElf", Undead = "Scourge",
    Tauren = "Tauren", Gnome = "Gnome", Troll = "Troll" }
-- The game's own models of each, for the window ("kult med animert bilde", the owner, 2026-12-10, of an NPC shown
-- with SetDisplayInfo; an orc warrior's helm hid the whole face): twelve NPC displays per race and body type,
-- spread over all that show it. From build 71346's data: creaturedisplayinfoextra by DisplayRaceID and DisplaySexID,
-- nothing in the head (0), shoulder (1) or tabard (9) slot of npcmodelitemslotdisplayinfo, a shirt (2) or chest (3)
-- on, and a plain model (CreatureModelAlpha 255, scale 1, no effect package or state kit).
local WANTED_MODELS = {
    human = { m = { 1288, 1517, 2368, 3262, 3449, 3691, 4327, 4827, 6957, 12610, 127994, 141307 }, f = { 176, 1497, 2367, 3269, 3485, 3989, 4968, 8191, 11929, 18052, 137116, 142130 } },
    orc = { m = { 1139, 1372, 1880, 3737, 3858, 4202, 4492, 4898, 6575, 10186, 13434, 139729 }, f = { 1312, 1878, 4031, 4351, 4536, 5367, 8671, 12392, 14499, 15892, 139978, 142398 } },
    dwarf = { m = { 115, 1663, 3038, 3098, 3407, 3451, 3909, 4597, 5105, 7931, 11831, 137306 }, f = { 1286, 1841, 2585, 3059, 3070, 3838, 4967, 7989, 9264, 12933, 27963, 145046 } },
    nightelf = { m = { 1285, 1899, 2245, 2265, 2596, 4201, 4483, 7019, 9549, 12044, 15884, 140713 }, f = { 1700, 1914, 2209, 2224, 3296, 4313, 5441, 9270, 10615, 14784, 15886, 143406 } },
    undead = { m = { 1027, 1600, 2611, 2640, 2853, 3548, 3948, 4132, 5832, 10590, 15178, 141677 }, f = { 1029, 1639, 2668, 3517, 3654, 4012, 4122, 4179, 10725, 13816, 15952, 145035 } },
    tauren = { m = { 1624, 2100, 3002, 3796, 3821, 4301, 5507, 7624, 10182, 10736, 11884, 139658 }, f = { 1905, 2119, 2178, 3807, 4529, 6831, 9254, 10233, 11771, 12976, 15957, 143715 } },
    gnome = { m = { 1832, 3040, 3112, 3316, 4286, 4896, 6923, 6974, 10215, 12921, 15711, 131979 }, f = { 3106, 3120, 3125, 5042, 6976, 9331, 10571, 10722, 11800, 15458, 130182, 140695 } },
    troll = { m = { 1976, 4068, 4095, 4363, 4575, 4771, 6417, 7902, 11054, 12709, 16446, 142270 }, f = { 1882, 4002, 4357, 4780, 6536, 9767, 11665, 12049, 14767, 16445, 142275, 144639 } },
    skyborne_highorder = { m = { 136836, 137343, 137818, 138001, 138017, 138145, 139401, 140063, 143545, 143665, 144938, 147923 }, f = { 131648, 136970, 137690, 137824, 138007, 138011, 138115, 139682, 140071, 143531, 145770, 147962 } },
    skyborne_windshaper = { m = { 136966, 136972, 136975, 137998, 138038, 138039, 138040, 138131, 139627, 139671, 140049, 149012 }, f = { 138035, 138036, 138037, 138130, 140050, 140054, 140066, 140070, 140080, 147351, 147943, 148494 } },
}

--- The race's face, by its token or its name: "skyborne_windshaper", "troll", or nil.
local function RaceFace(rf, r)
    if type(r) == "string" then
        if r:find("Windshaper", 1, true) then return "skyborne_windshaper" end
        if r:find("High Order", 1, true) then return "skyborne_highorder" end
        rf = rf or RACE_NAMES[r]
    end
    if rf == "Skyborne" then
        return UnitFactionGroup("player") == "Horde" and "skyborne_highorder" or "skyborne_windshaper"
    end
    return type(rf) == "string" and WANTED_FACES[rf] or nil
end

--- Whose face a WANTED poster shows for a player, info = { rf (race file token), r (race name), sx (the game's
--- sex: 2 a man, 3 a woman) }: their race (WANTED_MODELS' key), and true for a woman where we know they are one,
--- else a man: an order names no sex, and their race's face says more than none. A Skyborne known by the token
--- alone is the other side's: everyone a kill order is out on is an enemy. Nobody knows their race: the other
--- side's first race, an orc for the Alliance and a human for the Horde, in your own body type - "så om jeg er orc
--- female og vil poste på noen jeg ikke veit hva er, så vises female human" (the owner, 2026-11-21; it showed their
--- class's crest, or the skull). nil only where the client names no side for you: the class's crest shows. The kill
--- order's poster and the fulfilled one both ask here, through GK.WantedModel.
local function WantedRace(info)
    if type(info) ~= "table" then return nil end
    local f, sx = RaceFace(info.rf, info.r), info.sx
    if not f then
        local side = UnitFactionGroup and UnitFactionGroup("player")
        f = (side == "Alliance" and "orc") or (side == "Horde" and "human") or nil
        if not f then return nil end
        sx = UnitSex and UnitSex("player")
    end
    return f, sx == 3
end

--- The game's model of that face (WANTED_MODELS): one of their race's NPCs, the same one for the same name every
--- time, by a sum over its letters - "vi kan randomize disse" (the owner, 2026-12-10). nil where WantedRace is.
--- Then the race and whether a woman's, as WantedRace says.
function GK.WantedModel(info, key)
    local f, woman = WantedRace(info)
    local list = f and WANTED_MODELS[f] and WANTED_MODELS[f][woman and "f" or "m"]
    if not list or #list == 0 then return nil end
    local h = 0
    key = type(key) == "string" and key or ""
    for i = 1, #key do h = (h * 31 + key:byte(i)) % 1000003 end
    return list[h % #list + 1], f, woman
end

-- ---------------------------------------------------------------------------
-- The printed parts
-- ---------------------------------------------------------------------------
--- A box of the game's to write in (Letters.lua, GK.FrameBox). coin: a coin's icon inside on the right (a
--- bounty's). A box for a number is selected whole as it is clicked into, so what is typed replaces what stood
--- there: the sheet opens with your bounty in it, and a 1 typed at a 1 sealed 11g (a guildie's report, 2026-11-22).
local function WriteBox(parent, w, letters, hint, numeric, coin)
    local e = GK.FrameBox(parent, w, letters, hint)
    if coin then
        e:SetTextInsets(0, 20, 0, 0)
        local c = e:CreateTexture(nil, "OVERLAY")
        c:SetTexture(coin)
        c:SetSize(14, 14)
        c:SetPoint("RIGHT", -4, 0)
    end
    if numeric then
        e:SetNumeric(true)
        e:SetJustifyH("RIGHT")
        -- selected as focus comes, and again as that click lets go: the click sets the cursor, which can come
        -- after the focus and takes the selection with it. A later click in the box sets the cursor as usual.
        e:HookScript("OnEditFocusGained", function(self)
            self.fresh = true
            self:HighlightText()
        end)
        e:HookScript("OnMouseUp", function(self)
            if not self.fresh then return end
            self.fresh = nil
            self:HighlightText()
        end)
    end
    return e
end

--- A heading between two thick bars, centred y down from the top. fs:Label(words) renames it, and the bars
--- move with the words.
local function Heading(f, y)
    local fs = f:CreateFontString(nil, "ARTWORK")
    Ink(fs, INK, TEXT_FONT, L.heading)
    fs:SetPoint("TOP", f, "TOP", 0, -y)
    local function Bar()
        local t = f:CreateTexture(nil, "ARTWORK")
        t:SetColorTexture(INK[1], INK[2], INK[3], 1)
        t:SetHeight(L.bar)
        return t
    end
    fs.left, fs.right = Bar(), Bar()
    function fs:Label(words)
        self:SetText(words:upper())
        for _, bar in ipairs({ self.left, self.right }) do bar:SetColorTexture(INK[1], INK[2], INK[3], 1) end
        local half = math.ceil((self:GetStringWidth() or 60) / 2) + L.barGap
        local mid = -(y + L.heading / 2)
        self.left:ClearAllPoints()
        self.left:SetPoint("LEFT", f, "TOPLEFT", L.barIn, mid)
        self.left:SetPoint("RIGHT", f, "TOP", -half, mid)
        self.right:ClearAllPoints()
        self.right:SetPoint("LEFT", f, "TOP", half, mid)
        self.right:SetPoint("RIGHT", f, "TOPRIGHT", -L.barIn, mid)
    end
    return fs
end

-- ---------------------------------------------------------------------------
-- Sealing it
-- ---------------------------------------------------------------------------
--- Sealing the sheet (for any look): adds to the plan's pot, or posts the order. plan: the one the sheet
--- was opened with (default: worked out now). onSight: the order is Kill on sight (#122). False, and a line in chat,
--- when the order couldn't be posted.
function GK.PostSubmit(t, copper, note, plan, onSight)
    plan = plan or GK.PostPlan(t)
    if plan.pot then
        GK.Contribute(plan.pot, copper)
    else
        local o, why = GK.PostOrder(t, copper, note, nil, onSight and true or nil)
        if not o then
            print(GK.TAG .. ": " .. (why or "the order couldn't be posted."))
            return false
        end
    end
    GK.Sound("IG_QUEST_LIST_OPEN")
    return true
end

local Dress     -- the half filled for a target (below)

--- What was done, where the small print stood.
local function Said(words)
    frame.small:SetText(words)
    Ink(frame.small, BLOOD, TEXT_FONT, 11)
end

-- ---------------------------------------------------------------------------
-- Full: your fifteen, each to withdraw (ten until 1.17.4); ten in sight, the rest scroll
-- ---------------------------------------------------------------------------
--- The half's poster and its boxes, shown or not: your full list takes their place.
local function ShowSheet(on)
    for _, part in ipairs(frame.sheetParts) do part:SetShown(on) end
    frame.model:SetShown(on and frame.model.on == true)
end

local function FullRow(i)
    local f = frame.full
    local r = CreateFrame("Frame", nil, f.list.body)
    r:SetSize(W - 2 * L.fullIn - L.fullBar, L.fullRow)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * L.fullRow)
    r.name = r:CreateFontString(nil, "ARTWORK")
    Ink(r.name, INK, TEXT_FONT, 12)
    r.name:SetPoint("TOPLEFT", 0, -3)
    r.name:SetWidth(W - 2 * L.fullIn - L.fullBar - L.withdraw - 8)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.what = r:CreateFontString(nil, "ARTWORK")
    Ink(r.what, FADED, TEXT_FONT, 10)
    r.what:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2)
    r.what:SetWidth(W - 2 * L.fullIn - L.fullBar - L.withdraw - 8)
    r.what:SetJustifyH("LEFT")
    r.what:SetWordWrap(false)
    r.withdraw = GK.FrameButton(r, "Withdraw", L.withdraw, function()
        local o = r.order
        if not o then return end
        GK.Withdraw(o)
        if GK.PickRefill then GK.PickRefill() end
        Dress(target)
        if not plan.full then Said(("%s withdrawn. Now seal the new one."):format(GK.Show(o.n))) end
    end)
    r.withdraw:SetPoint("RIGHT", 0, 0)
    f.rows[i] = r
    return r
end

--- Your open orders in the poster's place, with why there is no poster.
local function ShowFull(t, mine)
    local f = frame.full
    f.head:Label(("Your %d kill orders"):format(#mine))
    f.say:SetText(("That is as many as you can have. Withdraw one to post on %s."):format(GK.Show(t.key)))
    for i, o in ipairs(mine) do
        local r = f.rows[i] or FullRow(i)
        r.order = o
        r.name:SetText(GK.Show(o.n))
        local pot = (GK.Pot(o))
        local what = o.auto and "your death posted it" or (pot > 0 and GK.MoneyText(pot) or "no gold")
        if o.onSight then what = "kill on sight, " .. what end
        r.what:SetText(what .. " - " .. GK.Ago(o.t))
        r:Show()
    end
    for i = #mine + 1, #f.rows do f.rows[i]:Hide() end
    f.list.body:SetHeight(math.max(1, #mine) * L.fullRow)
    f.list:SetVerticalScroll(0)
    f:Show()
end

local function Seal()
    if not target then return end
    if mode == "track" then
        if not GK.IsTracked(target.key) and not GK.TrackSaying(target) then return end
        GK.SetDeathNote(target.key, frame.tnote:GetText())
        frame.tnote:ClearFocus()
        Dress(target)
        Said("In your Death Note. Pick the next one, or Close.")
    elseif postTo == "public" then
        local copper = (tonumber(frame.gold:GetText()) or 0) * 10000 + (tonumber(frame.silver:GetText()) or 0) * 100
        local ok, whyNot, said
        if plan.case == "pot" then
            ok, whyNot = GK.PublicPledge(plan.pot.poster, plan.pot.id, copper)
            said = copper > 0 and "Your share is on it. You pay it by mail if you believe a claim."
                or "Your share is taken out."
        elseif plan.case == "mine" then
            ok = GK.PublicWithdraw(plan.mine.id)
            said = "Withdrawn from the public board."
        elseif plan.blocked then
            ok, whyNot = false, plan.blocked
        else
            local o
            frame.pnote:ClearFocus()
            o, whyNot = GK.PublicPost(target, copper, whyPick, frame.pnote:GetText())
            ok = o ~= nil
            if ok then frame.pnote:SetText("") end
        end
        if not ok then
            Said(whyNot or "That didn't go.")
            return
        end
        GK.Sound("IG_QUEST_LIST_OPEN")
        if plan.case == "new" then return GK.ClosePicker() end       -- on the board: the window goes (the header)
        Dress(target)
        Said(said)
    else
        local gold = tonumber(frame.gold:GetText()) or 0
        local silver = tonumber(frame.silver:GetText()) or 0
        local copper = gold * 10000 + silver * 100
        if not GK.PostSubmit(target, copper, frame.note:GetText(), plan, frame.sight:GetChecked()) then return end
        frame.note:ClearFocus()
        if plan.case == "new" then return GK.ClosePicker() end       -- to the guild: the window goes (the header)
        Dress(target)
        Said("Sealed. Pick the next one, or Close.")
    end
    if GK.PickRefill then GK.PickRefill() end         -- the seal or the eye on their row
end

-- ---------------------------------------------------------------------------
-- The poster
-- ---------------------------------------------------------------------------
local function Build(parent)
    frame = CreateFrame("Frame", "GrudgekeeperPost", parent)
    frame:SetSize(W, H)
    frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 304, -22)
    -- the paper over the face: the window is a hole in it. A frame draws over its parent's art, so the paper's top
    -- goes on a frame of its own over the model's (DressFace): the window's inked edge frames a model as it does a
    -- painting
    frame.model = CreateFrame("PlayerModel", nil, frame)
    frame.over = CreateFrame("Frame", nil, frame)
    frame.over:SetAllPoints(frame)
    local top, foot = frame.over:CreateTexture(nil, "BORDER"), frame:CreateTexture(nil, "BORDER")
    for _, t in ipairs({ top, foot }) do t:SetTexture(MEDIA .. "fx_poster") end
    top:SetTexCoord(PAPER_U0, PAPER_U1, 0, CUT_TOP)
    top:SetSize(POSTER_W, NAT * CUT_TOP)
    top:SetPoint("TOPLEFT", POSTER_X, -POSTER_Y)
    foot:SetTexCoord(PAPER_U0, PAPER_U1, CUT_FOOT, 1)
    foot:SetSize(POSTER_W, NAT * (1 - CUT_FOOT))
    foot:SetPoint("TOPLEFT", top, "BOTTOMLEFT")
    frame.paper = top

    -- the face in the window, on the paper's colour (a crest has corners of its own)
    local side = (WIN_R - WIN_L) * FACE_K
    local cx, cy = (WIN_L + WIN_R) / 2, (WIN_T + WIN_B) / 2
    local back = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    back:SetColorTexture(BACKING[1], BACKING[2], BACKING[3], 1)
    back:SetSize(side, side)
    back:SetPoint("CENTER", frame, "TOPLEFT", cx, -cy)
    frame.face = frame:CreateTexture(nil, "BACKGROUND", nil, 2)
    frame.face:SetSize(side, side)
    frame.face:SetPoint("CENTER", frame, "TOPLEFT", cx, -cy)
    frame.model:SetSize(side, side)
    frame.model:SetPoint("CENTER", frame, "TOPLEFT", cx, -cy)
    if frame.model.SetKeepModelOnHide then frame.model:SetKeepModelOnHide(true) end
    frame.model:Hide()
    -- their class, a crest in the bronze ring on the window's corner, as on the ledger's faces: on the paper, over
    -- the model
    frame.crest = frame.over:CreateTexture(nil, "ARTWORK", nil, 2)
    frame.crest:SetSize(20, 20)
    frame.crest:SetPoint("CENTER", frame, "TOPLEFT", WIN_R - 3, -(WIN_B - 3))
    frame.crest:SetTexture(CLASS_ICONS)
    local mask = frame.over:CreateMaskTexture()
    mask:SetTexture(PORTRAIT_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    mask:SetAllPoints(frame.crest)
    frame.crest:AddMaskTexture(mask)
    frame.crestRing = frame.over:CreateTexture(nil, "ARTWORK", nil, 3)
    frame.crestRing:SetTexture(MEDIA .. "portrait_ring")
    frame.crestRing:SetDesaturation(0.35)
    frame.crestRing:SetSize(25, 25)
    frame.crestRing:SetPoint("CENTER", frame.crest, "CENTER")

    frame.name = frame:CreateFontString(nil, "ARTWORK")
    Ink(frame.name, INK, TEXT_FONT, L.name)
    frame.name:SetPoint("TOP", frame, "TOP", 0, -L.nameY)
    frame.name:SetWidth(W - 32)
    frame.name:SetWordWrap(false)
    frame.level = frame:CreateFontString(nil, "ARTWORK")
    Ink(frame.level, FADED, TEXT_FONT, L.level)
    frame.level:SetPoint("TOP", frame.name, "BOTTOM", 0, -L.levelGap)

    frame.bounty = Heading(frame, L.head)
    local x = (W - L.gold - L.gap - L.silver) / 2
    frame.gold = WriteBox(frame, L.gold, 4, nil, true, "Interface\\MoneyFrame\\UI-GoldIcon")
    frame.gold:SetPoint("TOPLEFT", x, -L.money)
    frame.silver = WriteBox(frame, L.silver, 2, nil, true, "Interface\\MoneyFrame\\UI-SilverIcon")
    frame.silver:SetPoint("TOPLEFT", x + L.gold + L.gap, -L.money)
    frame.note = WriteBox(frame, W - 2 * L.whyIn, 80, "what did they do?")
    frame.note:SetPoint("TOPLEFT", L.whyIn, -L.why)
    frame.noteBox = frame.note
    -- the Death list's: your note, where the bounty is
    frame.tnote = WriteBox(frame, W - 2 * L.whyIn, GK.DEATH_NOTE_MAX or 80, "Optional. Only you see it.")
    frame.tnote:SetPoint("TOPLEFT", L.whyIn, -L.money)

    -- Kill on sight (#122): the game's own checkbox under the why, its words in ink after it, as the ledger's Only mine
    -- (Window.lua); and at the line's other end how many of your fifteen are open, so the limit is no surprise ("det
    -- må da være tydelig i guess at du har x/15 åpne", the owner, 2026-12-22)
    frame.sight = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    frame.sight:SetSize(22, 22)
    frame.sight:SetPoint("TOPLEFT", L.whyIn - 4, -L.sight)
    frame.sight.label = frame:CreateFontString(nil, "ARTWORK")
    Ink(frame.sight.label, INK, TEXT_FONT, 12)
    frame.sight.label:SetPoint("LEFT", frame.sight, "RIGHT", 1, 0)
    frame.sight.label:SetText("Kill on sight")
    frame.sight:SetScript("OnClick", function() GK.PostSmall() end)
    frame.sight:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Kill on sight", 1, 1, 1)
        GameTooltip:AddLine("The order never runs out and stays up after every kill. The bounty is paid for the next "
            .. "kill only, then guildmates can add more.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    frame.sight:SetScript("OnLeave", function() GameTooltip:Hide() end)
    frame.open = frame:CreateFontString(nil, "ARTWORK")
    Ink(frame.open, FADED, TEXT_FONT, 11)
    frame.open:SetPoint("RIGHT", frame, "TOPRIGHT", -L.whyIn, -(L.sight + 11))
    frame.open:SetJustifyH("RIGHT")

    frame.small = frame:CreateFontString(nil, "ARTWORK")
    Ink(frame.small, FADED, TEXT_FONT, 11)
    frame.small:SetWidth(W - 44)
    frame.small:SetSpacing(2)
    if frame.small.SetMaxLines then frame.small:SetMaxLines(4) end

    frame.seal = GK.FrameButton(frame, "Post it", 140, Seal)
    frame.seal:SetPoint("BOTTOMRIGHT", -16, 14)
    -- Guild or Public, beside the seal, only while the public board is on (rule 2.1). Public stays a choice where a
    -- target can't go on it: the sheet then says why, and the seal waits (rule 2.2). Two ink tabs, as the ledger's views
    -- (Window.lua, BuildList: the chosen one in blood with a line under it): the game's bronze dropdown stood here first,
    -- over the picker's Close, and "post a kill order dropdownen er ikke så bra" (the owner, 2026-12-01).
    frame.side = CreateFrame("Frame", nil, frame)
    frame.side:SetSize(140, 22)
    frame.side:SetPoint("BOTTOMLEFT", 18, 14)
    local SIDE_SAYS = { guild = "Only your guild sees it.",
        public = "Players on your faction can see it, with your name." }
    local function SideTab(word, value)
        local b = CreateFrame("Button", nil, frame.side)
        b:SetHeight(18)
        b.text = b:CreateFontString(nil, "ARTWORK")
        b.text:SetPoint("LEFT", 1, 1)
        b.mark = b:CreateTexture(nil, "ARTWORK")
        GK.Paint(b.mark, "blood", 0.9)
        b.mark:SetHeight(2)
        b.mark:SetPoint("BOTTOMLEFT", 0, -3)
        b.mark:SetPoint("BOTTOMRIGHT", 0, -3)
        function b:Set(on)
            self.on = on and true or false
            Ink(self.text, self.on and BLOOD or FADED, TEXT_FONT, 12)
            self.text:SetText(word)
            self.mark:SetShown(self.on)
            self:SetWidth(math.ceil(self.text:GetStringWidth() or 40) + 2)
        end
        b:SetScript("OnClick", function()
            if postTo == value then return end
            postTo = value
            Dress(target)
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(word:sub(1, 1) .. word:sub(2):lower(), 1, 1, 1)
            GameTooltip:AddLine(SIDE_SAYS[value], nil, nil, nil, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return b
    end
    frame.side.guild = SideTab("GUILD", "guild")
    frame.side.guild:SetPoint("LEFT", 0, 0)
    frame.side.public = SideTab("PUBLIC", "public")
    frame.side.public:SetPoint("LEFT", frame.side.guild, "RIGHT", 16, 0)
    function frame.side:Set(value)
        self.guild:Set(value ~= "public")
        self.public:Set(value == "public")
    end
    -- the why on the public board: one of three, where the guild's words stand (rule 2.5)
    frame.why = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
    frame.why:SetWidth(W - 2 * L.whyIn)
    frame.why:SetPoint("TOPLEFT", L.whyIn, -L.why)
    frame.why:SetupMenu(function(_, root)
        for _, w in ipairs(WHYS) do
            root:CreateRadio(w[2], function() return whyPick == w[1] end, function()
                whyPick = w[1]
                frame.why:OverrideText("Why: " .. w[2])
            end)
        end
    end)
    frame.why:Hide()
    -- and a few words under it, on a new order: slurs hidden as it goes up (rule 2.11, Censor.lua)
    frame.pnote = WriteBox(frame, W - 2 * L.whyIn, 60, "Optional: what did they do?")
    frame.pnote:SetPoint("TOPLEFT", L.whyIn, -L.pnote)
    frame.pnote:Hide()
    -- what gives way to your list of ten (ShowFull)
    frame.sheetParts = { top, foot, back, frame.face, frame.crest, frame.crestRing, frame.name, frame.level,
        frame.bounty, frame.bounty.left, frame.bounty.right, frame.gold, frame.silver, frame.note, frame.small,
        frame.seal, frame.sight, frame.sight.label, frame.open }
    frame.full = CreateFrame("Frame", nil, frame)
    frame.full:SetAllPoints(frame)
    frame.full.rows = {}
    frame.full.head = Heading(frame.full, L.fullHead)
    frame.full.say = frame.full:CreateFontString(nil, "ARTWORK")
    Ink(frame.full.say, FADED, TEXT_FONT, 11)
    frame.full.say:SetPoint("TOP", 0, -L.fullSay)
    frame.full.say:SetWidth(W - 2 * L.fullIn)
    frame.full.say:SetSpacing(2)
    -- the rows: ten in sight, the rest scroll - the game's bar where the client has it, else the wheel alone
    -- (as Letters.lua's patch notes)
    local list = CreateFrame("ScrollFrame", nil, frame.full)
    list:SetPoint("TOPLEFT", L.fullIn, -L.fullTop)
    list:SetSize(W - 2 * L.fullIn - L.fullBar, L.fullShown * L.fullRow)
    list.body = CreateFrame("Frame", nil, list)
    list.body:SetSize(W - 2 * L.fullIn - L.fullBar, L.fullRow)
    list:SetScrollChild(list.body)
    frame.full.list = list
    local barMade = false
    if ScrollUtil and ScrollUtil.InitScrollFrameWithScrollBar then
        local ok, bar = pcall(CreateFrame, "EventFrame", nil, frame.full, "MinimalScrollBar")
        if ok and type(bar) == "table" then
            bar:SetPoint("TOPLEFT", list, "TOPRIGHT", 4, 0)
            bar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 4, 0)
            if bar.SetHideIfUnscrollable then pcall(bar.SetHideIfUnscrollable, bar, true) end
            barMade = pcall(ScrollUtil.InitScrollFrameWithScrollBar, list, bar)
            if not barMade then bar:Hide() end
        end
    end
    if not barMade then
        list:EnableMouseWheel(true)
        list:SetScript("OnMouseWheel", function(self, delta)
            local range = self:GetVerticalScrollRange() or 0
            self:SetVerticalScroll(math.max(0, math.min(range, (self:GetVerticalScroll() or 0) - delta * L.fullRow)))
        end)
    end
    frame.full:Hide()
end

--- Whether t is your target right now. A GUID kept from us (an instance) is not.
local function IsTarget(t)
    if not (t and t.guid) then return false end
    local g = UnitGUID("target")
    if issecretvalue and issecretvalue(g) then return false end
    return g == t.guid
end

--- Their model in the window: the player themselves, gear and all, while they are your target - "vi kan randomize
--- disse men bare om du ikke har target på den samme personen" (the owner, 2026-12-10) - else one of their race's
--- NPCs (GK.WantedModel), as for anyone the game won't show. False where it shows neither: their class's crest.
local function ShowModel(t, info)
    local m = frame.model
    m:Show()
    local ok
    if IsTarget(t) then ok = pcall(m.SetUnit, m, "target") end
    if not ok then
        local id = GK.WantedModel(info, t.key)
        ok = id ~= nil and pcall(m.SetDisplayInfo, m, id)
    end
    if ok then pcall(m.SetPortraitZoom, m, 1) end
    m.on = ok and true or false
    m:SetShown(m.on)
    frame.over:SetFrameLevel(m:GetFrameLevel() + 1)      -- the paper over it, whatever level the window is raised to
    return m.on
end

--- The face for a target, in the window: the game's model of them (ShowModel), else their class's crest, else our
--- seal (GK.SetPortrait). The crest on the window's corner only beside a model. Race from the target, else from what
--- we kept of their looks (GK.FaceOf), and their sex from the looks: a target is seen as it is targeted.
local function DressFace(t)
    local look = GK.FaceOf and GK.FaceOf(t.key, t.c) or {}
    local info = { rf = t.rf or look.rf, r = t.r, sx = t.sx or look.sx }
    local shown = ShowModel(t, info)
    if shown then
        frame.face:SetTexture(nil)              -- the paper's colour behind them, nothing showing through
    else
        GK.SetPortrait(frame.face, { c = t.c })
    end
    local coords = shown and t.c and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[t.c]
    if coords then frame.crest:SetTexCoord(unpack(coords)) end
    frame.crest:SetShown(coords and true or false)
    frame.crestRing:SetShown(coords and true or false)
end

--- The orders on a target that decide what the sheet does: yours, and the first guildie's.
local function Orders(t)
    local me = LIB.Me()
    local mine, theirs
    for _, o in ipairs(GK.OrdersOn(t.key, t.guid)) do
        if o.by == me then mine = o elseif not theirs then theirs = o end
    end
    return mine, theirs, me
end

--- What GK.OpenPost(t) will do, said as the line in the right-click menu: decided by the same Orders, so the
--- line can't promise a new order and open someone else's pot.
function GK.PostLabel(t)
    local mine, theirs = Orders(t)
    if mine then return "Change your kill order" end
    if theirs then return "Add to the pot" end
    return "Post a kill order"
end

--- Which of the sheet's three ways it goes for a target { key, guid, c, r, l }, and what it says:
---   you have an open order on them   "change": it is filled in, and sealing changes it
---   a guildie has one                "pot": the sheet adds your share to THEIR pot - one order, one pot,
---                                    rather than two orders racing for the same kill
---   nobody has                       "new": a new order
--- Returns { case, pot (the order whose pot it is, for "pot"), mine, title, bounty (the label), small (the
--- explanation), button, amount (copper, to start with), note (to start with), asksWhy (it takes a note) }.
function GK.PostPlan(t)
    local mine, theirs, me = Orders(t)
    local pot = (not mine) and theirs or nil
    local p = { pot = pot, mine = mine }
    if pot then
        local total, backers = GK.Pot(pot)
        p.case = "pot"
        p.title, p.bounty = "ADD TO THE POT", "Your share"
        p.small = ("%s already has an order on them: %s%s. Your share goes on top, and you pay it "
            .. "to whoever fulfils it."):format(GK.Show(pot.by), GK.MoneyText(total),
            backers > 0 and (" from %d backer%s and them"):format(backers, backers == 1 and "" or "s") or "")
        p.button = "Add it"
        p.amount = pot.pot and pot.pot[me] or 0
        if p.amount > 0 then
            -- a share is set, never added to (GK.Contribute): with one in already the sheet says so
            p.small = ("%s already has an order on them: %s in all. Your share is %s now. A new amount replaces it.")
                :format(GK.Show(pot.by), GK.MoneyText(total), GK.MoneyText(p.amount))
            p.button = "Change it"
        end
    else
        p.case = mine and "change" or "new"
        p.title, p.bounty = "KILL ORDER", "Bounty"
        -- one line on the poster where three sentences stood: nothing is taken now, and with gold it runs until they
        -- die (Guild.lua ORDER_DAYS, 2026-12-15); without, a week, which its card says
        p.small = "You pay by mail when it's fulfilled. With gold, it stays up until they die."
        -- Kill on sight ticked: what it does instead (#122)
        p.smallSight = "You pay by mail when it's fulfilled. It stays up after every kill, without the gold."
        p.button = mine and "Change it" or "Post it"
        -- your order on them from the guild you left (Guild.lua GK.SaveEarlier): its gold and note, to post again
        p.earlier = not mine and GK.EarlierFor and GK.EarlierFor(t.key) or nil
        p.amount = mine and mine.reward or (p.earlier and p.earlier.reward) or 0
        p.onSight = (mine and mine.onSight or (not mine and p.earlier and p.earlier.onSight)) and true or false
        p.open = GK.MyOpenOrders and GK.MyOpenOrders() or {}           -- Guild.lua's, where it is loaded
        -- a new one where you have as many open as there can be: your list, to withdraw one (ShowFull)
        if not mine then
            p.full = #p.open >= (GK.MAX_OPEN_PER_POSTER or 10)
        end
    end
    p.asksWhy = not pot
    p.note = (mine and mine.note) or (p.earlier and p.earlier.note) or ""
    return p
end

--- The public sheet's three ways for a target (rules 2.1-2.5):
---   someone else has a public order on them   "pot": your pledge on it, at most 10 gold (GK.PublicPledge)
---   you have one                              "mine": it can be withdrawn here, before anyone claims it
---   nobody has                                "new": if they can be on the board (GK.PublicCanPost); else blocked,
---                                             with the reason where the small print stands
--- Returns { public, case, pot, mine, bounty, small, button, amount, asksWhy, blocked }.
local function PublicPlan(t)
    local p = { public = true, asksWhy = false, amount = 0 }
    local theirs = GK.PublicPotOn and GK.PublicPotOn(t.key)
    local mine = GK.PublicMineOn and GK.PublicMineOn(t.key)
    if theirs then
        local me = LIB.Me()
        p.case, p.pot = "pot", theirs
        p.bounty = "Your share"
        p.amount = theirs.pot and theirs.pot[me] and theirs.pot[me].c or 0
        p.button = p.amount > 0 and "Change it" or "Add it"
        p.small = ("%s's public order: %s in all. At most 10 gold from you, paid by mail if you believe a claim.")
            :format(GK.Show(theirs.poster), GK.MoneyText(GK.PublicPot(theirs)))
    elseif mine then
        p.case, p.mine = "mine", mine
        p.bounty, p.button = "Your bounty", "Withdraw it"
        p.amount = mine.reward or 0
        p.small = ("Your public order on them runs for %s. Withdraw it before anyone claims it to post another.")
            :format(GK.PublicLength(GK.PUBLIC_RULES.lasts))
    else
        local ok, whyNot = GK.PublicCanPost(t)
        p.case, p.bounty, p.button = "new", "Bounty", "Post it"
        p.asksWhy = ok == true
        p.blocked = not ok and whyNot or nil
        p.small = ok and ("Lasts %s. Players on your faction can see it, with your name. Up to 50 gold.")
            :format(GK.PublicLength(GK.PUBLIC_RULES.lasts)) or whyNot
    end
    return p
end

local function Amount(copper)
    frame.gold:SetText(copper >= 10000 and tostring(math.floor(copper / 10000)) or "")
    frame.silver:SetText(copper % 10000 >= 100 and tostring(math.floor(copper / 100) % 100) or "")
end

--- The half filled for a target { key, guid, c, r, rf, l }: an order (GK.PostPlan's three ways, or PublicPlan's),
--- or your Death list's note. Nothing is focused: the keys stay the player's until a box is clicked.
Dress = function(t)
    target = t
    if t.key ~= pnoteFor then
        frame.pnote:SetText("")
        pnoteFor = t.key
    end
    frame.full:Hide()
    ShowSheet(true)
    DressFace(t)
    -- a long name steps down a size or two before the game cuts it short
    for _, size in ipairs({ L.name, L.name - 3, L.name - 6 }) do
        Ink(frame.name, INK, TEXT_FONT, size)
        frame.name:SetText(GK.Show(t.key))
        if (frame.name:GetStringWidth() or 0) <= W - 32 then break end
    end
    frame.level:SetText(t.l and ("LEVEL " .. (t.l == -1 and "??" or t.l)) or "")
    Ink(frame.small, FADED, TEXT_FONT, 11)
    frame.small:ClearAllPoints()
    -- out of the boxes first: one still being written in gets no new focus when clicked, so no selection
    frame.gold:ClearFocus()
    frame.silver:ClearFocus()
    local order = mode ~= "track"
    frame.gold:SetShown(order)
    frame.silver:SetShown(order)
    frame.tnote:SetShown(not order)
    if postTo == "public" and not PublicOn() then postTo = "guild" end
    frame.side:SetShown(order and PublicOn())
    frame.side:Set(postTo)
    frame.why:Hide()
    frame.pnote:Hide()
    frame.seal:SetEnabled(true)
    -- Kill on sight and the count: a guild order of your own only (below)
    frame.sight:Hide()
    frame.sight.label:Hide()
    frame.open:Hide()
    if not order then
        frame.noteBox:Hide()
        local on = GK.IsTracked(t.key)
        frame.bounty:Label("Your note")
        frame.tnote:SetText(on and GK.DeathNote(t.key) or "")
        frame.small:SetText(on and "In your Death Note." or "A warning and an eye over them when they are near.")
        frame.small:SetPoint("TOP", 0, -L.smallPot)
        frame.seal:SetText(on and "Save the note" or "Add to Death Note")
        return
    end
    if postTo == "public" then
        plan = PublicPlan(t)
        frame.bounty:Label(plan.bounty)
        frame.small:SetText(plan.small)
        frame.small:SetPoint("TOP", 0, -(plan.asksWhy and L.smallNote or L.smallPot))
        frame.seal:SetText(plan.button)
        frame.seal:SetEnabled(plan.blocked == nil)
        frame.noteBox:Hide()
        frame.why:SetShown(plan.asksWhy)
        frame.why:OverrideText("Why: " .. WhyWord(whyPick))
        frame.pnote:SetShown(plan.asksWhy)
        -- your own is withdrawn, not changed: its bounty is shown, not written
        frame.gold:SetShown(plan.case ~= "mine")
        frame.silver:SetShown(plan.case ~= "mine")
        Amount(plan.amount)
        return
    end
    plan = GK.PostPlan(t)
    if plan.full then
        ShowSheet(false)
        ShowFull(t, plan.open)
        return
    end
    frame.bounty:Label(plan.bounty)
    frame.seal:SetText(plan.button)
    frame.noteBox:SetShown(plan.asksWhy)
    Amount(plan.amount)
    frame.note:SetText(plan.note)
    -- yours, new or to change: Kill on sight, and how many of your fifteen are open (#122)
    local own = plan.case == "new" or plan.case == "change"
    frame.sight:SetShown(own)
    frame.sight.label:SetShown(own)
    frame.open:SetShown(own)
    if own then
        frame.sight:SetChecked(plan.onSight)
        frame.open:SetText(("Open orders: %d of %d"):format(#plan.open, GK.MAX_OPEN_PER_POSTER or 15))
    end
    GK.PostSmall()
end

--- The small print under the why: what the order does, as Kill on sight is ticked or not (#122); into the why's room
--- when it has none (a share of someone's pot).
function GK.PostSmall()
    if not (frame and plan) or plan.public then return end
    local sight = frame.sight:IsShown()
    frame.small:SetText(sight and frame.sight:GetChecked() and plan.smallSight or plan.small)
    frame.small:ClearAllPoints()
    frame.small:SetPoint("TOP", 0, -(sight and L.smallSight or plan.asksWhy and L.small or L.smallPot))
end

--- The picker's right half (Pick.lua): for "order" or "track", on t; none chosen, none shown. The half's frame.
function GK.ShowPostHalf(parent, kind, t)
    local on = (kind == "order" or kind == "track") and t ~= nil and t.key ~= nil
    if not frame then
        if not on then return nil end
        Build(parent)
    end
    -- the window shut counts as opening: Close and Post it hide the window, never this half, so the half alone would
    -- still read shown and the next order would open on Public (rule 2.1; found with Post it closing, 2026-12-02)
    local opening = not (frame:IsShown() and parent:IsShown()) or mode ~= kind
    frame:SetShown(on)
    if on then
        -- Guild each time the sheet opens, so going public is a choice made each time (rule 2.1); Public only when a
        -- public order's card opened it, to put gold on that order
        if opening or openPublic then
            postTo = (openPublic and PublicOn()) and "public" or "guild"
        end
        openPublic = false
        mode = kind
        Dress(t)
    end
    return frame
end

--- Open the kill order window on a target, on the public board: a public order card's gold button (PublicBoard.lua).
function GK.OpenPublicPost(t)
    if not (t and t.key) then return end
    openPublic = true
    GK.OpenPicker("order", t)
end

--- Open the kill order window on a target: { key, guid, c, r, rf, l } - the search, with them chosen.
function GK.OpenPost(t)
    if not (t and t.key) then return end
    GK.OpenPicker("order", t)
end

--- /grudge post: an order on your target, if that is an enemy player - else the who-picker (Pick.lua),
--- rather than a chat line nobody reads.
function GK.PostOnTarget()
    local u = GK.ReadUnit("target")
    if u then
        GK.OpenPost(u)
        return
    end
    GK.OpenPicker("order")
end
