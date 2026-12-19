-- Grudgekeeper - its settings: a page of the ledger, two pages wide (Window.lua), with the ledger's tabs
-- under it to go back by. Dark, as the game's own options are, whatever the skin, and every control one of
-- the game's: dropdowns, checkboxes and red buttons. "det er cramped, vanskelig å forstå, spesielt lyder og
-- notifications. la oss bruke mer wow knapper og dropdowns og slikt, kanskje det ikke skal være
-- parchment/classic bakgrunn" (the owner, 2026-11-22), who picked A, the dark one, of three drawn with the
-- client's own art (art/mockups/settings2). The pages it replaced (2026-11-12 to 2026-11-22) were written in
-- ink on the parchment, and their dropdowns were words over a thin line.
-- A thing and its sound stand on one row: Sounds was a page of its own, with the same events over again.
-- Yours, a guildie's and the warnings are a page each. Nothing gives a surprise away: no Test, no page of a
-- spree's steps, no voice line to hear ahead - "test for alle sammen er ikke gøy. ødelegger surprisen. og for
-- de vanlige sprees la oss bare ha sound on/off" (the owner, at the first look in game, 2026-11-22).
-- Only a warning has a sound to pick: "synes ikke folk skal kunne velge lyder på notifications hvor vi har splash
-- og sånn. bare på typ.. når du ser noen du har på kill list osv? vi har jo allerede lagd lyder for det andre"
-- (the owner, 2026-11-22). What is a splash or a toast has a box, on or off.
-- A guildie's is a toast or nothing, so there it is a box as well, and no page has a preset: "splash bør være bare
-- for deg, og toast bør være for guildies. burde ikke kunne velge det egentlig? pointless? ... og presets.. fjerne
-- eller?" (the owner, 2026-11-22). Each of the three pages has its own Play sounds, and off it locks and greys
-- what is under it.
-- Nothing here says where a splash or a toast stands: each is moved on its own (Arrange on screen) -
-- "'by the letter icon' blir jo ikke riktig siden de kan flyttes på" (the owner, 2026-11-22).
-- Ours opens in a fight, closes itself while things are moved on screen, and needs no scrolling: a
-- chapter is a page. The game's Options -> AddOns -> Grudgekeeper keeps one button, which opens this.
-- Grudgekeeper is not one of the YippYapp addons (the user, 2026-11-03): no YippYapp page or footer.
-- Quick setup is the first page (2026-11-24): What you see sets the rows of Mine, Guildies and Warnings at once and is
-- Custom when they match none (GK.SEE, Core.lua), and What you share is what Mode was. The presets of 2026-11-20 were
-- the ledger's ink tabs over a page, and players took them for tabs to other things ("folk skjønte ikke at det var
-- presets og trudde det bare var tabs for forskjellige ting", the owner): these are the game's dropdowns, and each says
-- what its choice does, beside it and under the mouse. In the game was eight boxes; it is three pages, and the
-- right-click menu a box a line. Drawn first (art/mockups/modes, A).
-- Two layers: GK.SettingsChapters() is what there is to set, as data (what the tests read); the rest
-- draws it.
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")      -- names by themselves (Core.lua, GK.Lib)

-- ---------------------------------------------------------------------------
-- What a dropdown offers: { value, the menu's words, the dropdown's own words where those are shorter }
-- ---------------------------------------------------------------------------
local STYLES = { { "splash", "Splash: big", "Splash" }, { "toast", "Toast: small", "Toast" }, { "off", "Off" } }
local WARN_WAYS = { { "screen", "On screen" }, { "chat", "Chat line" }, { "off", "Off" } }
-- What you share (Quick setup and Sharing), Mode's three until 2026-11-24, by what each does. The values stay.
local MODES = { { "normal", "Everything" }, { "streamer", "Everything but my location" }, { "private", "Nothing" } }
local SHARE_SAYS = { normal = "Your score, your location, and where you spot targets.",
    streamer = "Your score, but never your location or where you spot targets.",
    private = "Only what kill orders need. No score, location or profile." }
-- A guildie's rows by what Quick setup calls them, when one alone is on (Counted)
local GUILD_WORDS = { spreeGuild = "kill sprees", rankGuild = "new titles", orderDone = "completed kill orders",
    revengeGuild = "revenges", spreeEndedGuild = "sprees ended", spreeTormentorGuild = "tormentors put down" }
local WHEN = { { "always", "Always" }, { "noCombat", "Not in combat" },
    { "noCombatInInstance", "Not in combat in a dungeon or raid", "Not in combat in dungeons" },
    { "noInstance", "Never in a dungeon or raid", "Not in dungeons" } }
-- How long an announcement shows: the seconds a toast does, and a splash half of them (Announce.lua).
-- Beyond these it is a setting nobody needs ("legg settings så folk kan sette lengde selv", the owner,
-- 2026-11-14).
local TIMES = { { 3, "3 seconds (splash 1.5)", "3 seconds" }, { 5, "5 seconds (splash 2.5)", "5 seconds" },
    { 7, "7 seconds (splash 3.5)", "7 seconds" }, { 10, "10 seconds (splash 5)", "10 seconds" },
    { 15, "15 seconds (splash 7.5)", "15 seconds" } }
-- A guildie's sprees, from how many kills in a row (the tiers' own counts and never their names; "round": only
-- 25, 50 and 100), and a guildie's titles, from which title (the points it stands at). How it shows is a dropdown of
-- its own: one menu set both until 2026-11-22.
local SPREES_FROM = { { 3, "3 kills and up" }, { 5, "5 kills and up" }, { 7, "7 kills and up" },
    { 10, "10 kills and up" }, { 15, "15 kills and up" }, { "round", "Only 25, 50 and 100" } }
local TITLES_FROM = { { 0, "Every title" }, { 100, "Slayer and up" }, { 450, "Avenger and up" },
    { 900, "Nemesis and up" } }
local SKINS = { { "parchment", "Parchment" }, { "classic", "Classic" } }
local WINDOW_SIZES = {}                              -- 80% to 150%, as Core.lua's GK.WINDOW_SIZES
for i, pct in ipairs(GK.WINDOW_SIZES) do WINDOW_SIZES[i] = { pct, pct .. "%" } end
local PLAY_ICON = "common-dropdown-icon-play"

-- ---------------------------------------------------------------------------
-- What there is to set
-- ---------------------------------------------------------------------------
--- A setting that is on or off, kept in GK.db[key]. child: it belongs under the row above. after(on):
--- what else has to happen when it changes.
local function Check(key, label, help, child, after)
    return { kind = "check", key = key, label = label, help = help, child = child,
        get = function() return GK.db[key] and true or false end,
        set = function(on)
            GK.db[key] = on and true or false
            if after then after(on) end
            GK.Changed()
        end }
end

--- A play button at the right of a menu's row. It plays, picks nothing and leaves the menu open: the game's
--- radio row closes its menu at every pick (Blizzard_Menu, MenuTemplates.CreateRadio has no response of its own),
--- so "man ikke må åpne og lukke dropdown hver gang" (the owner, 2026-11-22) needs a button of its own.
local function AddPlay(radio, play)
    if not (radio and radio.AddInitializer and MenuTemplates and MenuTemplates.AttachBasicButton) then return end
    radio:AddInitializer(function(row)
        -- the picture is the row's and the click a clear button's over it: the row's own click never hears it
        local icon = row:AttachTexture()
        icon:SetAtlas(PLAY_ICON)
        icon:SetSize(16, 16)
        icon:SetPoint("RIGHT", -3, 0)
        icon:SetAlpha(0.75)
        local button = MenuTemplates.AttachBasicButton(row, 24, 20)
        button:SetPoint("RIGHT")
        button:SetScript("OnEnter", function() icon:SetAlpha(1) end)
        button:SetScript("OnLeave", function() icon:SetAlpha(0.75) end)
        button:SetScript("OnClick", play)
        -- the row's size is said here: measured from its parts, the button would stand on the last letters
        return math.ceil(row.leftTexture1:GetWidth() + row.fontString:GetWidth()) + 38, 20
    end)
end

--- One value from a few: what a dropdown is. options is the list, or a function that makes it.
local function Cell(key, options, get, set)
    local cell = { key = key, get = get or function() return GK.db[key] end }
    cell.set = set or function(value)
        GK.db[key] = value
        GK.Changed()
    end
    function cell.choices()
        if type(options) == "function" then return options() end
        return options
    end
    function cell.text()
        local value = cell.get()
        for _, o in ipairs(cell.choices()) do
            if o[1] == value then return o[3] or o[2] end
        end
        return cell.missing or (value == nil and "" or tostring(value))
    end
    function cell.fill(root, done)
        local list = cell.choices()
        if cell.scroll and root.SetScrollMode then root:SetScrollMode(420) end
        local into, group = root, nil
        for _, o in ipairs(list) do
            local value = o[1]
            -- a sound's menu: a title over each kind, and the other addons' in a menu of their own at the end
            if o.group and o.group ~= group then
                group, into = o.group, root
                if o.sub and root.CreateButton then
                    into = root:CreateButton(group)
                    if into.SetScrollMode then into:SetScrollMode(420) end
                elseif root.CreateTitle then
                    root:CreateTitle(group)
                end
            end
            local radio = into:CreateRadio(o[2], function() return cell.get() == value end, function()
                cell.set(value)
                if cell.picked then cell.picked(value) end
                if done then done() end
            end)
            if cell.preview and value ~= "off" then AddPlay(radio, function() cell.preview(value) end) end
            -- what a choice does, under the mouse (What you see's): the game's menu has one line a row
            if o.tip and radio and radio.SetTooltip then
                radio:SetTooltip(function(tooltip)
                    tooltip:SetText(o[2])
                    tooltip:AddLine(o.tip, 1, 1, 1, true)
                end)
            end
        end
    end
    return cell
end

--- A warning's sound to pick. Each has a play button in the menu; picking one keeps it and plays it as well.
local function SoundCell(key, get, set)
    local cell = Cell(key, function() return GK.SoundChoices() end, get, set)
    cell.scroll = true
    cell.missing = "Missing sound"       -- one picked that is gone (a pack taken away): the default plays
    function cell.picked(value) GK.PreviewSound(value) end
    function cell.preview(value) GK.PreviewSound(value) end
    function cell.enabled() return GK.db.warnSounds ~= false end
    cell.lockedWords = "None"            -- Play sounds off: grey and None, the pick kept for when it is on again
    return cell
end

-- What stands on a row after its label, x from the row's left.
local function Drop(x, w, cell) return { kind = "drop", x = x, w = w, cell = cell } end
local function Tick(x, w, check) return { kind = "tick", x = x, w = w, check = check } end

local function Columns(...)
    local row = { kind = "columns", at = {} }
    for i = 1, select("#", ...), 2 do
        local x, words = select(i, ...)
        row.at[#row.at + 1] = { x = x, text = words }
    end
    return row
end

local function Ruled() return { kind = "rule" } end
local function Section(label) return { kind = "head", label = label } end
--- A choice of Quick setup: its dropdown, and beside it what the choice does (says()).
local function Choice(cell, says) return { kind = "choice", cell = cell, says = says } end
--- A line of what a choice comes to: value() gives the words, and true after them for a no (grey). open: the chapter
--- a click on it turns to.
local function Fact(label, value, open) return { kind = "fact", label = label, value = value, open = open } end
--- Words of the page's own, in the quiet grey.
local function Note(text) return { kind = "note", text = text } end
--- Two settings on or off side by side, each with its words: the right-click menu's, an enemy's and a friend's.
--- right: nil where a column has one line more than the other (the enemy's five against a friendly player's four).
local function Pair(left, right) return { kind = "pair", left = left, right = right } end

--- A moment's sound box: locked, unticked and grey while its page's Play sounds is off, or while it doesn't show.
local function SoundBox(label, key, master, shownBy)
    local check = Check(key, "")         -- the column says Sound: the box needs no words beside it
    check.name = label .. ": sound"
    function check.enabled() return GK.db[master] ~= false and GK.db[shownBy] ~= "off" end
    function check.why()
        if GK.db[master] == false then return "Locked while Play sounds is off." end
        return "No sound while this is set to Off."
    end
    return check
end

--- A row of Mine: splash, toast or off, and its sound.
local function MineMoment(label, setting, sound)
    return { kind = "line", label = label, stripe = true, parts = { Drop(268, 118, Cell(setting, STYLES)),
        Tick(420, 52, SoundBox(label, sound, "mineSounds", setting)) } }
end

--- What you share (Core.lua, GK.Mode), Mode until 2026-11-24: on Quick setup and on Sharing, one setting. It decides
--- what goes out and nothing else: what you see is the rows' (SeeCell).
local function ShareCell()
    return Cell("mode", MODES, function() return GK.Mode() end, function(value)
        local was = GK.Mode()
        GK.db.mode = value
        if was == "private" and value ~= "private" then GK.SendBoard() end     -- sharing again: the guild hears it
        if GK.PublicChanged then GK.PublicChanged() end   -- Nothing keeps us off the public board too (rule 1.3)
        GK.Changed()
    end)
end

local function ShareSays() return SHARE_SAYS[GK.Mode()] end

local function ShareRow()
    return { kind = "line", label = "What you share", height = 54, help = ShareSays,
        parts = { Drop(268, 200, ShareCell()) } }
end

--- What you see (Core.lua, GK.SEE): the rows of Mine, Guildies and Warnings at once, Custom when they match none.
--- Each choice says what it does under the mouse.
local function SeeCell()
    local list = {}
    for i, c in ipairs(GK.SEE) do list[i] = { c.id, c.name, tip = c.says } end
    local cell = Cell("see", list, function() return GK.SeeChoice() end, function(id)
        GK.SetSee(id)
        GK.Changed()
    end)
    cell.missing = "Custom"
    return cell
end

local function SeeSays()
    local id = GK.SeeChoice()
    for _, c in ipairs(GK.SEE) do
        if c.id == id then return c.says end
    end
    return "You've changed some rows yourself. Pick an option to reset them."
end

--- How many of a page's rows show: all, none, "Only" the one, or "n of N". True after the words for none.
local function Counted(keys, on, all, none, words)
    local shown, last = 0, nil
    for _, key in ipairs(keys) do
        if on(key) then shown, last = shown + 1, key end
    end
    if shown == 0 then return none, true end
    if shown == #keys then return all end
    if shown == 1 and words and words[last] then return "Only " .. words[last] end
    return ("%d of %d"):format(shown, #keys)
end

local function Shown(key) return GK.db[key] ~= "off" end
local function Warned(key) return GK.WarnStyle(key) ~= "off" end
local function Yes(on) return on and "Yes" or "No", not on end

--- The public board as it stands (Public.lua, GK.PublicStatus), grey while it is not on.
local function BoardSays()
    if GK.db.publicBoard ~= true or not GK.PublicStatus then return "Off", true end
    if GK.Mode() == "private" then return "Off while What you share is set to Nothing", true end
    local st = GK.PublicStatus()
    if st.off then return "Paused: the other faction is on the channel", true end
    if st.gaveUp then return "Paused: the chat channel is locked", true end
    return st.joined and "On" or "Connecting", false
end

--- The players Hide put off the public board (rule 5.5; the design's "Hidden players: the list Hide this player
--- fills, with Unhide"): how many, and a button to the window that lists them, where one is added or shown again
--- (PublicBoard.lua). Shown with the board off too: they stay hidden, and Unhide is how they come back.
-- The list stood on this page, five a page, until the beta's warning needed the room: "gjør listen til et nytt vindu.
-- en knapp som er "manage hidden players" elns som åpner et lite vindu med liste som man kan legge til og fjerne folk
-- fra listen" (the owner, 2026-12-03).
local function HiddenRow()
    return { kind = "hidden", label = "Hidden players", height = 56, button = "Manage hidden players",
        -- in plain words, and no "None": "hva betyr hidden players none?" (the owner, 2026-12-01)
        help = "You don't see their public orders or their score.",
        empty = "Nobody hidden. Hide a player here, or on their public order or leaderboard card.",
        list = function() return GK.PublicHiddenList and GK.PublicHiddenList() or {} end,
        open = function() if GK.OpenHiddenPlayers then GK.OpenHiddenPlayers() end end }
end

--- The public board's rules (PublicBoard.lua, GK.OpenPublicRules): what you can post, add gold to and claim, so a
--- refused post has its why ("info så de kan vite hvorfor de ikke kan legge ut en order", the owner, 2026-12-05). Drawn as
--- the hidden players' row is, with no count.
local function RulesRow()
    return { kind = "button", label = "Rules", height = 56, button = "Read the rules",
        help = "Who you can post on, the limits, and how paying works.",
        open = function() if GK.OpenPublicRules then GK.OpenPublicRules() end end }
end

--- The Public page's warning, at its top: it is a beta, and what that can cost ("vi må være tydelige på at det er
--- beta og at det kommer til å være problemer osv.", the owner, 2026-12-03; mockup A, the box, picked the same day).
local function BetaBox()
    return { kind = "beta", height = 60, tag = "BETA", label = "Expect problems",
        text = "Only a few players have tried it so far. Orders, claims and scores can go missing, the rules will "
            .. "change, and the board may be reset. Tell us what goes wrong on CurseForge." }
end

--- A setting of Sharing that sharing Nothing turns off: unticked, grey and kept for when it is on again.
local function Shared(check)
    function check.enabled() return GK.Mode() ~= "private" end
    function check.why() return "Locked while What you share is set to Nothing." end
    return check
end

--- A row of Guildies: a toast or nothing, its sound, and for sprees and titles from how many.
local function GuildMoment(label, setting, sound, from)
    local toast = { kind = "check", key = setting, label = "",
        get = function() return GK.db[setting] ~= "off" end,
        set = function(on)
            GK.db[setting] = on and "toast" or "off"
            GK.Changed()
        end }
    local parts = { Tick(230, 52, toast), Tick(298, 52, SoundBox(label, sound, "guildSounds", setting)) }
    if from then parts[#parts + 1] = Drop(378, 182, from) end
    return { kind = "line", label = label, stripe = true, parts = parts }
end

--- A page's own Play sounds, over the column of what it locks.
local function PlaySounds(key, x, tip)
    local check = Check(key, "")
    check.name, check.tip = "Play sounds", tip
    return { kind = "line", label = "Play sounds", height = 40, parts = { Tick(x, 52, check) } }
end

local function WarnRow(setting, label, sound, help, tag)
    local parts = { Drop(282, 106, Cell(setting, WARN_WAYS, function() return GK.WarnStyle(setting) end)) }
    if sound then parts[#parts + 1] = Drop(404, 158, sound) end
    return { kind = "line", label = label, help = help, tag = tag, stripe = true, height = help and 56 or 44,
        parts = parts }
end

--- The public board's own target near (rule 7.5: "the public row goes on the Public page, off by default"), with the
--- guild row's sound (the design's "using the same sound"). Locked, grey and Off while the board is off.
-- Its help, "Uses your kill order warning sound, at most once every 10 minutes per player.", went for Report targets
-- I see (2026-12-14): the page holds 430 and was at 396.
local function PublicNearRow()
    local row = WarnRow("alertPublicNear", "A public kill order target is near")
    row.parts[1].x = 330                 -- no sound column here, and the label is longer than Warnings' longest
    local cell = row.parts[1].cell
    function cell.enabled() return GK.db.publicBoard == true end
    cell.lockedWords = "Off"
    return row
end

--- A target on your own public order, or on one you added gold to, seen by a player on your side (rule 7.6): beside the
--- guild's target near on Warnings, as the Public page had no room. A line on screen, no sound: they are not near you.
--- Locked, grey and Off while the board is off.
local function PublicSeenRow()
    local row = WarnRow("alertPublicSeen", "My public target is seen", nil,
        "For your public kill orders and those you added gold to. Shows the zone, with no sound.")
    local cell = row.parts[1].cell
    cell.enabled = function() return GK.db.publicBoard == true end      -- as the near row's (PublicNearRow)
    cell.lockedWords = "Off"
    return row
end

--- Report targets I see (rule 7.6): on with the board, with a box to turn it off ("På sammen med boardet, med egen
--- avkrysning", the owner's pick, 2026-12-14). Nil is on, as it starts. Locked while the board is off, and while What
--- you share is Nothing, which turns the board off too.
local function PublicReportRow()
    local check = Shared({ kind = "check", key = "publicReport", label = "Report targets I see",
        help = "Shows your faction where you saw a public kill order target.",
        get = function() return GK.db.publicReport ~= false end,
        set = function(on)
            if on then GK.db.publicReport = nil else GK.db.publicReport = false end
            GK.Changed()
        end })
    function check.enabled() return GK.db.publicBoard == true and GK.SharesPlace() end
    function check.why()
        if GK.Mode() == "private" then return "Locked while What you share is set to Nothing." end
        if not GK.SharesPlace() then return "Locked while What you share is set to Everything but my location." end
        return "Turn on Public board first."
    end
    return check
end

-- How tall each kind of row is on the page, which holds PAGE_ROOM under its heading (the window, below):
-- drawn at these, and summed by tests/run.lua so that no chapter runs past the frame.
local PAGE_ROOM = 430
local ROW_HEIGHT = { columns = 24, rule = 14, head = 28, choice = 48, fact = 24, note = 40, pair = 58 }
GK.SETTINGS_ROOM = PAGE_ROOM
function GK.SettingsRowHeight(r)
    if r.height then return r.height end
    if r.kind == "check" then return r.help and 50 or 38 end
    return ROW_HEIGHT[r.kind] or 37
end

--- The chapters, in the order of the menu: { group, name, title, intro, rows }. Made anew at each call, so a
--- test reads it without a window.
function GK.SettingsChapters()
    local mine = {
        PlaySounds("mineSounds", 420, "Turn the sounds of your splashes and toasts on or off."),
        Columns(10, "WHEN", 268, "SHOW AS", 426, "SOUND"),
        MineMoment("Kill spree", "spreeMine", "spreeSound"),
        MineMoment("New title", "rankMine", "rankSound"),
        MineMoment("Kill order fulfilled", "orderMine", "orderSound"),
        MineMoment("Revenge", "revengeMine", "revengeSound"),
        -- yours alone: a guildie's score with an enemy is theirs (Announce.lua, GK_GRUDGE)
        MineMoment("Grudge or Death Note kill", "grudgeMine", "grudgeSound"),
        MineMoment("Spree ended", "spreeEnded", "endedSound"),
        MineMoment("Tormentor put down", "spreeTormentor", "tormentorSound"),
        Ruled(),
        -- each says what it sets: "Show them" read "Show the...", and said nothing whole either ("samme på flere
        -- sider, gir ikke så mye mening", the owner, 2026-11-22)
        { kind = "line", label = "Show my notifications", parts = {
            Drop(268, 240, Cell("announceWhenMine", WHEN, function() return GK.db.announceWhenMine or "always" end)) } },
        { kind = "line", label = "How long notifications stay", parts = {
            Drop(268, 130, Cell("announceTime", TIMES, function() return GK.db.announceTime or 7 end)) } },
    }

    local spreesFrom = Cell("spreeGuildFrom", SPREES_FROM)
    spreesFrom.enabled = function() return GK.db.spreeGuild ~= "off" end
    local titlesFrom = Cell("rankGuildFrom", TITLES_FROM)
    titlesFrom.enabled = function() return GK.db.rankGuild ~= "off" end
    local guild = {
        PlaySounds("guildSounds", 298, "Turn the sounds of guildmates' toasts on or off."),
        Columns(10, "WHEN A GUILDIE HAS", 236, "TOAST", 304, "SOUND", 378, "ONLY FROM"),
        GuildMoment("A kill spree", "spreeGuild", "spreeSoundGuild", spreesFrom),
        GuildMoment("A new title", "rankGuild", "rankSoundGuild", titlesFrom),
        GuildMoment("A kill order fulfilled", "orderDone", "orderSoundGuild"),
        GuildMoment("A revenge", "revengeGuild", "revengeSoundGuild"),
        GuildMoment("A spree ended", "spreeEndedGuild", "endedSoundGuild"),
        GuildMoment("Put a tormentor down", "spreeTormentorGuild", "tormentorSoundGuild"),
        Ruled(),
        { kind = "line", label = "Show guildie notifications", parts = {
            Drop(268, 240, Cell("announceWhenGuild", WHEN,
                function() return GK.db.announceWhenGuild or "noCombat" end)) } },
        Check("guildZoneOnly", "Only when they are in my zone"),
    }

    local warnings = {
        PlaySounds("warnSounds", 398, "Turn the sounds of the warnings on this page on or off."),
        Columns(10, "WARN ME WHEN", 282, "SHOW AS", 404, "SOUND"),
        WarnRow("alertNear", "A kill order target is near",
            SoundCell("near", function() return GK.db.nearSound end, function(value)
                GK.db.nearSound = value
                GK.Changed()
            end),
            "This sound also plays for your Death Note and tracked guilds."),
        PublicSeenRow(),
        WarnRow("watchNearby", "A Shame player is near"),
        WarnRow("watchGroup", "A Shame player joins my group",
            SoundCell("shame", function() return GK.ShameSoundKey() end, function(value)
                GK.db.shameSound = value
                GK.Changed()
            end)),
        WarnRow("kudosGroup", "A Kudos player joins my group"),
        -- 2026-11-24: "skal vi prøve å legge til warning om fiender targeter oss?" (the owner); off to begin with.
        -- In beta (2026-11-29, #22): "A Death Note enemy targets me burde merkes at er 'i beta'" (the owner), as it
        -- rests on an enemy's nameplate, which nobody has seen work in game yet.
        WarnRow("targetedBy", "A Death Note enemy targets me",
            SoundCell("target", function() return GK.db.targetSound end, function(value)
                GK.db.targetSound = value
                GK.Changed()
            end),
            "In beta. Out of combat only, for enemies you can see. Needs enemy nameplates.", "BETA"),
    }

    -- Quick setup (2026-11-24): what you see, what you share, and what each comes to
    local quick = {
        Section("WHAT YOU SEE"),
        Choice(SeeCell(), SeeSays),
        Fact("Your splashes and toasts", function() return Counted(GK.SEE_MINE, Shown, "On", "Off") end),
        Fact("Guildies' toasts", function() return Counted(GK.SEE_GUILD, Shown, "All of them", "None", GUILD_WORDS) end),
        Fact("Warnings", function() return Counted(GK.SEE_WARN, Warned, "All of them", "Off") end),
        Ruled(),
        Section("WHAT YOU SHARE"),
        Choice(ShareCell(), ShareSays),
        Fact("Score on the leaderboard", function() return Yes(GK.SharesScore()) end),
        Fact("Where you are", function() return Yes(GK.SharesPlace()) end),
        Fact("Profile outside the guild", function() return Yes(GK.SharesOutside()) end),
        -- one line here, and the rest on its page (rule 1.2)
        Fact("Public board", BoardSays, "Public"),
        Ruled(),
        Note("Seals and marks over players are under Nameplates & map. Letters have their own page."),
    }

    return {
        { name = "Quick setup", title = "Quick setup",
          intro = "Start here. You can fine-tune each setting on the pages below.", rows = quick },
        { group = "NOTIFICATIONS", name = "Mine", title = "My notifications",
          intro = "Splashes and sounds for your own kill sprees, titles and more.", rows = mine },
        { group = "NOTIFICATIONS", name = "Guildies", title = "Guildie notifications",
          intro = "Toasts and sounds when a guildmate gets a kill spree, a title and more.", rows = guild },
        { group = "NOTIFICATIONS", name = "Warnings", title = "Warnings",
          intro = "Get warned about enemies nearby and players who join your group.", rows = warnings },
        { group = "GENERAL", name = "Letters", title = "Letters", intro = "News from Grudgekeeper arrives as sealed letters.",
          rows = {
            Check("anyLetters", "Letters", "Get news as small sealed letters.", false,
                function() if GK.NoticeUpdate then GK.NoticeUpdate(false) end end),     -- the icon at once
            Check("letters", "Kill orders", "A letter when a kill order has gold, comes from a friend or is about you.", true),
            Check("myLetters", "My own deaths", "A letter when one of your deaths posts a kill order.", true),
            Check("keepLetters", "Wait until read", "Keep letters until you read them. When off, they disappear after two minutes.", true,
                function(on) if not on and GK.FadeLetters then GK.FadeLetters() end end),   -- what waited fades
          } },
        -- a page of its own, for its one setting (the owner, 2026-11-24: "kanskje egen page for death note")
        { group = "GENERAL", name = "Death Note", title = "Death Note", intro = "Your own list of the enemies you want dead.",
          rows = {
            Check("deathNoteShared", "One Death Note for all my characters",
                "Your characters on the same faction share one list, your notes and its warning.", false,
                function(on)
                    if on then GK.DeathNoteTurnedOn() end
                end),
            Ruled(),
            Note("Set its warning sound under Warnings, and the eye over their nameplate under Nameplates & map."),
          } },
        { group = "GENERAL", name = "Sharing", title = "Sharing", intro = "What other players can see about you.",
          rows = {
            ShareRow(),
            Shared(Check("share", "Share my score with the guild", "Show your kills, deaths and points on the guild leaderboard.",
                false, function(on) if on then GK.SendBoard() end end)),
            -- a player on your side outside the guild who opens your profile or inspects you (2026-11-20)
            Shared(Check("shareOutside", "Share my profile outside the guild",
                "Players on your faction can look up your title, points, kills and deaths.")),
            -- each player's own: it is the victim's client that posts (Guild.lua, GK.AutoOrder). "dette er en
            -- settings for deg selv personlig er det ikke. skrevet som om du bestemmer settingen for hele guilden"
            -- (the owner, 2026-11-22)
            Shared(Check("autoOrders", "My deaths can post kill orders",
                "Posts one when someone kills you 3 times in 30 minutes, or 3 guildmates in 2 hours.")),
          } },
        -- Everything public on a page of its own, beside Sharing: "er vel greit med en 'public' tab elns i options" (the
        -- owner, 2026-11-30). One switch, off, for the whole board (rule 1.1, docs/public-board-rules.md), its target near
        -- (rule 7.5) and who you hid (rule 5.5). The seal's row comes with the seal; a row that does nothing yet is not
        -- shown.
        -- BETA by its name in the menu and by the page's title, and the warning over the switch (2026-12-03)
        { group = "GENERAL", name = "Public", title = "Public board", tag = "BETA",
          intro = "Share kill orders and a weekly leaderboard with your whole faction, not just your guild.",
          rows = {
            BetaBox(),
            Shared({ kind = "check", key = "publicBoard", label = "Public board",
              -- the beta said where it is switched on, in a line and no popup (Daniel's beta proposal on #13, point 1;
              -- the owner: "Ja, begge", 2026-12-01). The box over it says so since 2026-12-03, so "In beta: rules start
              -- strict" went from this line. One line, cut past 526: the first one ran to 636 (2026-12-02).
              help = "Share your kill orders and this week's score with your faction.",
              get = function() return GK.db.publicBoard == true end,
              set = function(on)
                  if GK.SetPublicBoard then GK.SetPublicBoard(on) else GK.db.publicBoard = on or nil end
                  GK.Changed()
              end }),
            Fact("Status", BoardSays),
            PublicReportRow(),
            PublicNearRow(),
            HiddenRow(),
            RulesRow(),
            -- the rule over the notes went for Report targets I see, as the near row's help did (2026-12-14)
            -- "mye tekst som ikke gir mening? ... dårlig skrevet" (the owner, 2026-12-01): what goes out, then how
            -- the claims you won't pay too, since 2026-12-01 (rule 4.6): what goes out has to be all of it. So the level
            -- every message carries (rule 5.3) and the class on the leaderboard's row are named too (2026-12-02). A note
            -- row is 40 tall, two lines, and the page was full then (430 of 430), so "Never where you are" leads the next:
            -- in FRIZQT at 12 each note is two lines of 550 even drawn 15% wider (measured offline, 2026-12-02). The
            -- claims you weren't paid for went in with N (rule 4.7, 2026-12-02), and "you put" and "the" came out to fit
            -- the two lines (the width test said 1159 of 1100)
            Note("Others see your name, level and class with your public orders, the gold you add, "
                .. "your claims, payments you refuse or never got, and this week's score."),
            -- your location since 2026-12-14, with Report targets I see (rule 7.6)
            Note("Never your notes, and your location only with Report targets I see. It uses a hidden chat "
                .. "channel, joined only while this is on. What you share: Nothing turns it off too."),
          } },
        -- In the game's eight boxes are three pages (2026-11-24): "sidebar items under general burde ha bedre navn. i
        -- hvert fall 'in the game'" (the owner). The right-click menu has a box a line.
        { group = "GENERAL", name = "Nameplates & map", title = "Nameplates & map",
          intro = "Marks on players, tooltips and the map.",
          rows = {
            Check("tooltip", "Line on enemy tooltips", "Only for enemies you have a history with."),
            Check("plateMarks", "Seal over kill order targets", "Also an eye over players in your Death Note. Needs enemy nameplates."),
            Check("plateNotes", "Mark over Shame and Kudos players", "Shows a medal for each tag. Kudos medals show only out of combat."),
            Check("mapPins", "Last seen on the map", "Shows where a guildmate or the public board spotted a target, for 15 minutes."),
          } },
        { group = "GENERAL", name = "Right-click menu", title = "Right-click menu",
          intro = "Grudgekeeper's options in the menu when you right-click a player.",
          rows = {
            Columns(10, "ON AN ENEMY", 286, "ON A FRIENDLY PLAYER"),
            Pair(Check("menuFile", "Grudge file", "What your guild knows about them."),
                Check("menuProfile", "Grudgekeeper profile", "Their title and score.")),
            Pair(Check("menuOrder", "Kill order", "Post a kill order or add gold to one."),
                Check("menuShame", "Shame", "Add them to Shame with a tag.")),
            Pair(Check("menuDeathNote", "Death Note", "Add or remove them."),
                Check("menuKudos", "Kudos", "Give them Kudos with a tag.")),
            Pair(Check("menuDeathNoteGuild", "Death Note guild", "Add or remove their whole guild."),
                Check("menuNotes", "Their notes", "When someone wrote about them.")),
            Pair(Check("menuGuild", "Track their guild", "For officers: track their whole guild.")),
            Ruled(),
            Note("Unticked options are left out of the menu. Nothing is added in dungeons, raids and battlegrounds, "
                .. "so the game's raid markers keep working."),
          } },
        { group = "GENERAL", name = "Buttons & tabs", title = "Buttons & tabs",
          intro = "Grudgekeeper's tabs and buttons in the game's own windows.",
          rows = {
            Check("inspectTab", "Tab on the Inspect window", "Shows a guildmate's record when you inspect them."),
            { kind = "check", key = "guildButton", label = "Tab on the guild window",
              help = "Shows your week, kill orders, the leaderboard and guild chat.",
              get = function() return GK.db.guildButton ~= false end,
              set = function(on)
                  GK.db.guildButton = on and true or false
                  GK.RefreshGuildTab()
              end },
            { kind = "check", key = "minimap", label = "Minimap button",
              help = "Left-click opens Grudgekeeper, right-click opens the settings.",
              get = function() return not (GK.db.minimap and GK.db.minimap.hide) end,
              set = function(on) GK.SetMinimapShown(on) end },
          } },
        { group = "GENERAL", name = "Appearance", title = "Appearance",
          intro = "Theme, window size, portraits, sounds and screenshots.",
          rows = {
            -- the skin dresses the ledger and the notes (GK.SetLook), never these pages; the letters and the
            -- kill order's poster are the Grudgekeeper's paper in both
            -- Theme, not Ledger skin ("ledger skin er teit, finn bedre ord for hele appen", the owner, 2026-12-08; #80)
            { kind = "line", label = "Theme", height = 48, parts = {
                Drop(212, 180, Cell("look", SKINS, function() return GK.db.look or "parchment" end,
                    function(value) GK.SetLook(value) end)) } },
            -- every window of ours as a whole, its words with it (GK.SetWindowScale; #106): a dropdown, not a
            -- slider, as this page is in the ledger and would grow under the mouse while it was dragged
            { kind = "line", label = "Window size", height = 54,
              help = "Makes Grudgekeeper's windows, letters and their text bigger or smaller.", parts = {
                Drop(212, 180, Cell("windowScale", WINDOW_SIZES,
                    function() return math.floor(GK.WindowScale() * 100 + 0.5) end,
                    function(value) GK.SetWindowScale(value) end)) } },
            -- the faces go with neither skin ("classic portraits no matter what ... en egen settings
            -- uavhengig av classic/parchment settings", the owner, 2026-11-11)
            Check("oldPortraits", "Old race portraits", "Use portraits from the old character screen instead of today's icons."),
            Check("fullNames", "Always show surnames", "Shows first name and surname, even with the game's own surname option off."),
            Check("sound", "Window and letter sounds", "Sounds for pages, tabs and letters. Notifications have their own."),
            Ruled(),
            Section("SCREENSHOTS"),
            Check("shotFulfil", "When I fulfil a kill order"),
            Check("shotEveryKill", "At every kill"),
          } },
    }
end

-- ---------------------------------------------------------------------------
-- Search: every row a player can find by its words
-- ---------------------------------------------------------------------------
-- What a search's list shows at most: it drops from the box over the page, and no taller than the page (tests/run.lua).
GK.SEARCH_SHOWN, GK.SEARCH_ROW = 12, 32

--- A row's words: what it is called, and what else it says (its help, its tip, a dropdown's choices). A sound's
--- menu is left out: it holds every sound pack's names, and a search for "horn" is not a search for a setting.
local function RowWords(r, into)
    local function add(s) if type(s) == "string" and s ~= "" then into[#into + 1] = s:lower() end end
    add(r.help)
    add(r.tip)
    add(r.name)
    for _, part in ipairs(r.parts or {}) do
        if part.check then add(part.check.name) add(part.check.tip) end
        local cell = part.cell
        if cell and not cell.scroll then
            for _, o in ipairs(cell.choices()) do add(o[2]) add(o.tip) end
        end
    end
    if r.cell then
        for _, o in ipairs(r.cell.choices()) do add(o[2]) add(o.tip) end
    end
    return into
end

--- The rows that hold every word of text, best first: { chapter, row, label, where }. chapter and row are
--- indexes into chapters (GK.SettingsChapters() when not given); a chapter's own name finds it with no row.
function GK.SearchSettings(text, chapters)
    local terms = {}
    for word in tostring(text or ""):lower():gmatch("%S+") do terms[#terms + 1] = word end
    if #terms == 0 then return {} end
    chapters = chapters or GK.SettingsChapters()
    local function has(words)
        for _, term in ipairs(terms) do
            local found = false
            for _, w in ipairs(words) do
                if w:find(term, 1, true) then found = true break end
            end
            if not found then return false end
        end
        return true
    end
    -- where a hit lives, as the menu shows it: "Notifications > Mine", and Quick setup with no group over it
    local function Group(ch) return ch.group and (ch.group:sub(1, 1) .. ch.group:sub(2):lower()) end
    local function Path(ch) return Group(ch) and (Group(ch) .. " > " .. ch.name) or ch.name end
    local hits = {}
    local function hit(ci, ri, label, rest)
        local named = has({ label:lower() })
        if named or has(RowWords(rest, { label:lower() })) then
            hits[#hits + 1] = { chapter = ci, row = ri, label = label, path = Path(chapters[ci]),
                best = named and 1 or 2, n = #hits }
        end
    end
    for ci, ch in ipairs(chapters) do
        if has({ ch.name:lower(), ch.title:lower(), (ch.intro or ""):lower() }) then
            hits[#hits + 1] = { chapter = ci, label = ch.name, page = true, path = Group(ch) or "",
                best = has({ ch.name:lower() }) and 0 or 3, n = #hits }
        end
        local head
        for ri, r in ipairs(ch.rows) do
            if r.kind == "head" then
                head = r.label:sub(1, 1) .. r.label:sub(2):lower()           -- WHAT YOU SEE: What you see
            elseif r.kind == "choice" and head then
                hit(ci, ri, head, r)
            elseif r.kind == "pair" then
                hit(ci, ri, r.left.label, r.left)
                if r.right then hit(ci, ri, r.right.label, r.right) end
            elseif r.label and r.label ~= "" and (r.kind == "check" or r.kind == "line" or r.kind == "fact"
                    or r.kind == "hidden" or r.kind == "button") then
                hit(ci, ri, r.label, r)
            end
        end
    end
    table.sort(hits, function(a, b)
        if a.best ~= b.best then return a.best < b.best end
        return a.n < b.n
    end)
    return hits
end

-- ---------------------------------------------------------------------------
-- The window
-- ---------------------------------------------------------------------------
-- The ledger open is 792 by 544; these are the mockup's own numbers (art/mockups/settings2), in points.
local MENU_X, MENU_W, MENU_TOP, MENU_STEP = 16, 176, 44, 29
local SPLIT_X = 198
local PAGE_X, PAGE_W, PAGE_Y = 208, 570, 94
local TEXT_X = 10                         -- where a row's words begin
-- these pages' own colours, whatever the skin: the game's options' gold and white, and a quiet grey
local GOLD, WHITE, QUIET = { 1, 0.82, 0 }, { 1, 1, 1 }, { 0.73, 0.68, 0.6 }
local TAG_INK = { 0.88, 0.64, 0.29 }      -- a row's tag (BETA): the amber of the design's mockup E
local OFF_WORDS = "|cff8d8d8d%s|r"
local CHECKBOX, DROPDOWN = "MinimalCheckboxTemplate", "WowStyle1DropdownTemplate"

local win, chapters
local current = 1
local buttons, pages = {}, {}
local pageTitle, pageTag, pageIntro, host
local search, results                    -- the search box over the page, and the page of what it found
local reopen = false                     -- closed to move things on screen: open again when that is done
local RefreshPage

--- Words on these pages. Not GK.Ink: they keep their colours when the skin is switched.
local function Words(parent, size, colour)
    local fs = parent:CreateFontString(nil, "ARTWORK")
    GK.SetFont(fs, GK.TEXT_FONT, size)        -- the font first: the game refuses text before it
    fs:SetTextColor(colour[1], colour[2], colour[3])
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

--- A word in a thin box right after a line of words, as the design's mockup E draws it (BETA, #22): on a row, by a
--- chapter's name in the menu and by its page's title (2026-12-03). tag:Follow(fs) stands it after fs's words as they
--- are now; fs given here, it follows at once.
local function Tag(parent, word, fs)
    local tag = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    tag:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    tag:SetBackdropBorderColor(TAG_INK[1], TAG_INK[2], TAG_INK[3], 0.7)
    tag.text = Words(tag, 10, TAG_INK)
    tag.text:SetPoint("CENTER", 0, 0)
    tag.text:SetText(word)
    tag:SetSize((tag.text:GetStringWidth() or 0) + 8, 14)
    function tag:Follow(words)
        local wide = (words.GetUnboundedStringWidth and words:GetUnboundedStringWidth()) or words:GetStringWidth() or 0
        self:SetSize((self.text:GetStringWidth() or 0) + 8, 14)
        self:ClearAllPoints()
        self:SetPoint("LEFT", words, "LEFT", wide + 8, 0)
    end
    if fs then tag:Follow(fs) end
    return tag
end

local function Tip(owner, first, second)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(first, 1, 1, 1, true)
    if second then GameTooltip:AddLine(second, nil, nil, nil, true) end
    GameTooltip:Show()
end

--- One of the game's checkboxes with its words. The whole of it is the click, and the box only shows it.
local function TickBox(parent, r, width, height)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, height)
    b.wash = b:CreateTexture(nil, "BACKGROUND")
    b.wash:SetAllPoints()
    b.wash:SetColorTexture(1, 1, 1, 0.05)
    b.wash:Hide()
    b.box = CreateFrame("CheckButton", nil, b, CHECKBOX)
    b.box:SetPoint("TOPLEFT", 6, -2)
    b.box:EnableMouse(false)
    b.label = Words(b, 13, GOLD)
    b.label:SetPoint("TOPLEFT", 40, -9)
    b.label:SetWidth(width - 44)
    b.label:SetText(r.label)
    if r.help then
        b.help = Words(b, 11, QUIET)
        b.help:SetPoint("TOPLEFT", 40, -28)
        b.help:SetWidth(width - 44)
        b.help:SetText(r.help)
    end
    b:SetScript("OnEnter", function(self)
        local live = self.live ~= false
        self.wash:SetShown(live)
        if not live and r.why then Tip(self, r.name or r.label, r.why())
        elseif r.tip then Tip(self, r.name or r.label, r.tip) end
    end)
    b:SetScript("OnLeave", function(self)
        self.wash:Hide()
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick", function(self)
        if self.live == false then return end            -- locked: it keeps what it was
        local on = not r.get()
        r.set(on)
        GK.Sound(on and "IG_MAINMENU_OPTION_CHECKBOX_ON" or "IG_MAINMENU_OPTION_CHECKBOX_OFF")
        RefreshPage()
    end)
    -- locked, it is unticked, grey and deaf to a click, and still says why under the mouse
    function b:Refresh()
        local live = not r.enabled or r.enabled()
        self.live = live and true or false
        self.box:SetChecked(self.live and r.get() and true or false)
        self.box:SetEnabled(self.live)
        self:SetAlpha(self.live and 1 or 0.45)
    end
    return b
end

--- One of the game's dropdowns. Its words are set here rather than read from its menu: the menu is longer
--- ("Splash: big" for Splash), and a sound's holds every sound pack's.
local function DropBox(parent, part)
    local cell = part.cell
    local d = CreateFrame("DropdownButton", nil, parent, DROPDOWN)
    d:SetWidth(part.w)
    d.cell = cell
    d:SetupMenu(function(_, root) cell.fill(root, RefreshPage) end)
    function d:Refresh()
        local live = not cell.enabled or cell.enabled()
        local words = not live and cell.lockedWords or cell.text()
        if not live or words == "Off" or words == "None" then words = OFF_WORDS:format(words) end
        self:OverrideText(words)
        if cell.enabled then self:SetEnabled(live and true or false) end
    end
    return d
end

--- A setting on or off, a row of its own.
local function CheckRow(parent, y, r)
    local indent = r.child and 30 or 0
    local height = GK.SettingsRowHeight(r)
    local b = TickBox(parent, r, PAGE_W - indent, height)
    b:SetPoint("TOPLEFT", indent, -y)
    return b, height
end

--- A label and what stands after it.
local function LineRow(parent, y, r, striped)
    local height = GK.SettingsRowHeight(r)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(PAGE_W, height)
    f:SetPoint("TOPLEFT", 0, -y)
    if striped then
        f.stripe = f:CreateTexture(nil, "BACKGROUND")
        f.stripe:SetAllPoints()
        f.stripe:SetColorTexture(1, 1, 1, 0.035)
    end
    local middle = r.help and 20 or height / 2        -- from the row's top, where its controls stand
    f.label = Words(f, 13, GOLD)
    f.label:SetPoint("LEFT", f, "TOPLEFT", TEXT_X, -middle)
    local first = r.parts[1]
    if first then f.label:SetWidth(first.x - TEXT_X - 6) end
    f.label:SetText(r.label)
    if r.tag then f.tag = Tag(f, r.tag, f.label) end
    if r.help then
        f.help = Words(f, 11, QUIET)
        f.help:SetPoint("TOPLEFT", TEXT_X, -36)
        f.help:SetWidth(PAGE_W - 2 * TEXT_X)
        f.help:SetText(type(r.help) == "function" and (r.help() or "") or r.help)
    end
    f.parts = {}
    for i, part in ipairs(r.parts) do
        local c
        if part.kind == "drop" then c = DropBox(f, part) else c = TickBox(f, part.check, part.w, 33) end
        c:SetPoint("LEFT", f, "TOPLEFT", part.x, -middle)
        f.parts[i] = c
    end
    function f:Refresh()
        for _, c in ipairs(self.parts) do c:Refresh() end
        if self.help and type(r.help) == "function" then self.help:SetText(r.help() or "") end   -- What you share's
    end
    return f, height
end

--- A choice of Quick setup: the dropdown, and what the choice does beside it in grey, two lines at most.
local function ChoiceRow(parent, y, r)
    local height = GK.SettingsRowHeight(r)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(PAGE_W, height)
    f:SetPoint("TOPLEFT", 0, -y)
    f.drop = DropBox(f, { w = 250, cell = r.cell })
    f.drop:SetPoint("TOPLEFT", TEXT_X, -8)
    f.says = Words(f, 12, QUIET)
    f.says:SetPoint("TOPLEFT", 280, -6)
    f.says:SetWidth(PAGE_W - 280 - TEXT_X)
    f.says:SetWordWrap(true)
    function f:Refresh()
        self.drop:Refresh()
        self.says:SetText(r.says() or "")
    end
    return f, height
end

--- What a choice comes to: its label in gold, the value in white, or grey for a no.
local function FactRow(parent, y, r)
    local height = GK.SettingsRowHeight(r)
    -- one that opens its chapter is a button, lit under the mouse
    local f = CreateFrame(r.open and "Button" or "Frame", nil, parent)
    if r.open then
        local lit = f:CreateTexture(nil, "HIGHLIGHT")
        lit:SetAllPoints()
        lit:SetColorTexture(1, 0.82, 0, 0.08)
        f:SetScript("OnClick", function() GK.OpenOptions(r.open) end)
    end
    f:SetSize(PAGE_W, height)
    f:SetPoint("TOPLEFT", 0, -y)
    f.label = Words(f, 13, GOLD)
    f.label:SetPoint("LEFT", TEXT_X, 0)
    f.label:SetText(r.label)
    f.value = Words(f, 13, WHITE)
    f.value:SetPoint("LEFT", 222, 0)
    function f:Refresh()
        local text, off = r.value()
        self.value:SetText(text or "")
        local c = off and QUIET or WHITE
        self.value:SetTextColor(c[1], c[2], c[3])
    end
    return f, height
end

--- The page's own words, in grey.
local function NoteRow(parent, y, r)
    local height = GK.SettingsRowHeight(r)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(PAGE_W, height)
    f:SetPoint("TOPLEFT", 0, -y)
    f.text = Words(f, 12, QUIET)
    f.text:SetPoint("TOPLEFT", TEXT_X, -12)
    f.text:SetWidth(PAGE_W - 2 * TEXT_X)
    f.text:SetWordWrap(true)
    f.text:SetText(r.text)
    function f:Refresh() end
    return f, height
end

--- Two boxes side by side, each with its words: an enemy's line of the menu on the left, a friend's on the right.
local PAIR_X = 280
local function PairRow(parent, y, r)
    local height = GK.SettingsRowHeight(r)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(PAGE_W, height)
    f:SetPoint("TOPLEFT", 0, -y)
    f.left = TickBox(f, r.left, PAIR_X - 4, height)
    f.left:SetPoint("TOPLEFT", 0, 0)
    if r.right then
        f.right = TickBox(f, r.right, PAGE_W - PAIR_X, height)
        f.right:SetPoint("TOPLEFT", PAIR_X, 0)
    end
    function f:Refresh()
        self.left:Refresh()
        if self.right then self.right:Refresh() end
    end
    return f, height
end

--- The small words over a page's columns.
local function ColumnsRow(parent, y, r)
    local height = GK.SettingsRowHeight(r)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(PAGE_W, height)
    f:SetPoint("TOPLEFT", 0, -y)
    for _, at in ipairs(r.at) do
        local fs = Words(f, 11, QUIET)
        fs:SetPoint("BOTTOMLEFT", at.x, 4)
        fs:SetText(at.text)
    end
    function f:Refresh() end
    return f, height
end

local function Divider(parent, width)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetAtlas("Options_HorizontalDivider")
    t:SetSize(width, 1)
    return t
end

local function RuleRow(parent, y, r)
    local height = GK.SettingsRowHeight(r)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(PAGE_W, height)
    f:SetPoint("TOPLEFT", 0, -y)
    Divider(f, PAGE_W - 4):SetPoint("LEFT", 2, 0)
    function f:Refresh() end
    return f, height
end

local function SectionRow(parent, y, r)
    local height = GK.SettingsRowHeight(r)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(PAGE_W, height)
    f:SetPoint("TOPLEFT", 0, -y)
    f.label = Words(f, 11, QUIET)
    f.label:SetPoint("BOTTOMLEFT", TEXT_X, 4)
    f.label:SetText(r.label)
    function f:Refresh() end
    return f, height
end

--- The hidden players: its label and how many, under it what hiding does (or with nobody hidden how one hides
--- someone), and on the right the button to the window that lists them (PublicBoard.lua). A row with no list (the
--- rules, kind "button") is the same with no count, and its help always.
local function HiddenPlayersRow(parent, y, r)
    local height = GK.SettingsRowHeight(r)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(PAGE_W, height)
    f:SetPoint("TOPLEFT", 0, -y)
    f.label = Words(f, 13, GOLD)
    f.label:SetPoint("LEFT", f, "TOPLEFT", TEXT_X, -20)
    f.label:SetText(r.label)
    f.count = Words(f, 13, WHITE)
    f.count:SetPoint("LEFT", f, "TOPLEFT", 222, -20)          -- where a fact's value stands
    f.help = Words(f, 11, QUIET)
    f.help:SetPoint("TOPLEFT", TEXT_X, -36)
    f.help:SetWidth(PAGE_W - 2 * TEXT_X)
    f.manage = CreateFrame("Button", nil, f, GK.BUTTON)
    f.manage:SetSize(190, 26)
    f.manage:SetPoint("RIGHT", f, "TOPRIGHT", -6, -20)
    f.manage:SetText(r.button)
    f.manage:SetScript("OnClick", function() r.open() end)
    function f:Refresh()
        local n = r.list and #r.list() or 0
        self.count:SetText(n > 0 and tostring(n) or "")
        self.help:SetText((n > 0 or not r.list) and r.help or r.empty)
    end
    return f, height
end

--- The beta's warning: a thin amber frame, its BETA and its heading in the tag's amber, and what can go wrong in two
--- lines under them.
local function BetaRow(parent, y, r)
    local height = GK.SettingsRowHeight(r)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetSize(PAGE_W - 4, height - 6)
    f:SetPoint("TOPLEFT", 2, -(y + 2))
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    f:SetBackdropColor(TAG_INK[1], TAG_INK[2], TAG_INK[3], 0.08)
    f:SetBackdropBorderColor(TAG_INK[1], TAG_INK[2], TAG_INK[3], 0.75)
    f.tag = Tag(f, r.tag)
    f.tag:SetPoint("TOPLEFT", TEXT_X, -7)
    f.label = Words(f, 13, TAG_INK)
    f.label:SetPoint("LEFT", f.tag, "RIGHT", 6, 0)
    f.label:SetText(r.label)
    f.text = Words(f, 11, { 0.85, 0.80, 0.71 })
    f.text:SetPoint("TOPLEFT", TEXT_X, -25)
    f.text:SetWidth(PAGE_W - 4 - 2 * TEXT_X)
    f.text:SetWordWrap(true)
    f.text:SetText(r.text)
    function f:Refresh() end
    return f, height
end

local ROW = { check = CheckRow, line = LineRow, columns = ColumnsRow, rule = RuleRow, head = SectionRow,
    choice = ChoiceRow, fact = FactRow, note = NoteRow, pair = PairRow, hidden = HiddenPlayersRow,
    button = HiddenPlayersRow, beta = BetaRow }

--- A chapter's page, made the first time it is turned to: its rows under one another, every other one of
--- a table's shaded.
local function BuildPage(i)
    local page = CreateFrame("Frame", nil, host)
    page:SetAllPoints(host)
    page.rows = {}
    local y, n = 0, 0
    for _, r in ipairs(chapters[i].rows) do
        if r.stripe then n = n + 1 else n = 0 end
        local row, height = ROW[r.kind](page, y, r, n % 2 == 1)
        row.setting = r
        page.rows[#page.rows + 1] = row
        y = y + height
    end
    pages[i] = page
    return page
end

RefreshPage = function()
    local page = pages[current]
    if not page then return end
    for _, row in ipairs(page.rows) do row:Refresh() end
end

--- The search done with: its list gone, and the box empty for the next one.
local function EndSearch()
    if not results then return end
    results:Hide()
    if search:GetText() ~= "" then search:SetText("") end
    search:ClearFocus()
end

--- Turn to a chapter: its name in the menu lit, its settings beside it.
local function Select(i)
    EndSearch()
    current = chapters[i] and i or 1
    for n, b in ipairs(buttons) do
        local chosen = n == current
        b.lit:SetShown(chosen)
        b.glow:Hide()
        local c = chosen and WHITE or GOLD
        b.name:SetTextColor(c[1], c[2], c[3])
    end
    local ch = chapters[current]
    pageTitle:SetText(ch.title)
    pageTag.text:SetText(ch.tag or "")
    pageTag:SetShown(ch.tag ~= nil)
    if ch.tag then pageTag:Follow(pageTitle) end
    pageIntro:SetText(ch.intro)
    for n, page in pairs(pages) do page:SetShown(n == current) end
    if not pages[current] then BuildPage(current) end
    pages[current]:Show()
    RefreshPage()
end

--- A search's hit: turn to its chapter, and light its row a moment so the eye finds it.
local function GoTo(hit)
    Select(hit.chapter)
    local row = hit.row and pages[current].rows[hit.row]
    if not row then return end
    if not row.found then
        row.found = row:CreateTexture(nil, "BACKGROUND", nil, 1)
        row.found:SetAllPoints()
        row.found:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.18)
    end
    row.found:Show()
    row.foundAt = GetTime()
    local at = row.foundAt
    C_Timer.After(1.6, function() if row.foundAt == at then row.found:Hide() end end)
end

--- One line of the list lit, for the arrow keys and Enter.
local function Mark(i)
    results.sel = i
    for n, line in ipairs(results.lines) do line.wash:SetShown(n == i) end
end

--- What the search box holds, found: a list that drops down from the box over the page, as the game's own
--- menus do, each line the setting and under it where it lives. The page under it stays as it was.
local function ShowResults(text)
    if text:match("^%s*$") then
        results:Hide()
        return
    end
    local hits = GK.SearchSettings(text, chapters)
    results.hits = hits
    local shown = math.min(#hits, GK.SEARCH_SHOWN)
    for i = 1, GK.SEARCH_SHOWN do
        local line, h = results.lines[i], hits[i]
        line:SetShown(i <= shown)
        if i <= shown then
            line.label:SetText(h.page and ("|cffe6b35aPage:|r " .. h.label) or h.label)
            line.where:SetText(h.path)
            line.hit = h
        end
    end
    local more = #hits - shown
    local foot = #hits == 0 and "No matches." or more > 0 and ("And %d more. Keep typing to narrow it down."):format(more)
    results.more:SetText(foot or "")
    results.more:SetShown(foot ~= nil)
    results:SetHeight(shown * GK.SEARCH_ROW + (foot and 24 or 0) + 12)
    Mark(shown > 0 and 1 or nil)
    results:Show()
end

local function BuildSearch()
    search = CreateFrame("EditBox", nil, win, "SearchBoxTemplate")
    search:SetSize(200, 20)
    search:SetPoint("TOPRIGHT", win, "TOPLEFT", PAGE_X + PAGE_W - 6, -42)      -- beside the page's title
    search:SetAutoFocus(false)
    search:SetMaxLetters(40)

    results = CreateFrame("Frame", nil, win, "BackdropTemplate")
    results:SetWidth(310)
    results:SetPoint("TOPRIGHT", search, "BOTTOMRIGHT", 4, -2)
    results:SetFrameLevel(search:GetFrameLevel() + 10)          -- over the page's dropdowns and boxes
    results:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    results:SetBackdropColor(0.04, 0.035, 0.03, 0.97)
    results:SetBackdropBorderColor(0.55, 0.5, 0.42)
    results:EnableMouse(true)                                   -- a click on the list never reaches the page under it
    results:Hide()
    results.lines = {}
    for i = 1, GK.SEARCH_SHOWN do
        local b = CreateFrame("Button", nil, results)
        b:SetHeight(GK.SEARCH_ROW)
        b:SetPoint("TOPLEFT", 6, -6 - (i - 1) * GK.SEARCH_ROW)
        b:SetPoint("RIGHT", -6, 0)
        b.wash = b:CreateTexture(nil, "BACKGROUND")
        b.wash:SetAllPoints()
        b.wash:SetColorTexture(1, 1, 1, 0.08)
        b.wash:Hide()
        b.label = Words(b, 13, WHITE)
        b.label:SetPoint("TOPLEFT", 6, -3)
        b.label:SetPoint("RIGHT", -6, 0)
        b.where = Words(b, 11, QUIET)
        b.where:SetPoint("TOPLEFT", 6, -18)
        b.where:SetPoint("RIGHT", -6, 0)
        b:SetScript("OnEnter", function() Mark(i) end)
        b:SetScript("OnClick", function(self)
            GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            GoTo(self.hit)
        end)
        results.lines[i] = b
    end
    results.more = Words(results, 11, QUIET)
    results.more:SetPoint("BOTTOMLEFT", 12, 10)

    -- the template's own scripts keep its "Search" words and its clear button: ours go on after them
    search:HookScript("OnTextChanged", function(self) ShowResults(self:GetText() or "") end)
    search:HookScript("OnEnterPressed", function()
        local h = results:IsShown() and results.sel and results.hits[results.sel]
        if h then GoTo(h) end
    end)
    search:HookScript("OnArrowPressed", function(_, key)
        if not results:IsShown() or not results.sel then return end
        local last = math.min(#results.hits, GK.SEARCH_SHOWN)
        if key == "DOWN" then Mark(results.sel % last + 1)
        elseif key == "UP" then Mark((results.sel - 2) % last + 1) end
    end)
    -- the list goes when the box loses the cursor (Escape, a click elsewhere), but not to a click on the list itself
    search:HookScript("OnEditFocusLost", function() if not results:IsMouseOver() then results:Hide() end end)
    search:HookScript("OnEditFocusGained", function(self) ShowResults(self:GetText() or "") end)
end

--- Arrange on screen (Move.lua): these pages close, and open again at Done. The button was "Move things
--- on screen"; "Edit mode" was the owner's first word for it, and is the game's own for its HUD ("kall
--- knappen 'edit mode' eller noe annet (ikke forvirr med vanlig edit mode)", 2026-11-13) - so the word
--- Headstart's button and our own /grudge arrange already use.
local function MoveThings()
    if InCombatLockdown() then
        GK.OpenMover()                               -- it says why not
        return
    end
    reopen = true
    GK.CloseWindow()                                 -- the ledger these pages are a page of
    GK.OpenMoverAfterSettings()                      -- at once, or when the game's own settings close under us
end

--- The mover closed (Move.lua): back to the pages it was opened from, but not into a fight that ended it.
function GK.MoverClosed()
    if not reopen then return end
    reopen = false
    if not InCombatLockdown() then GK.OpenOptions() end
end

--- The menu down the left: the two groups over their chapters' names, in the game's options' own lit and
--- hover strips. Names and nothing else: with seals and lines it read as a list of things ("fjern ikoner og
--- gjør det mer som ordentlig settings", the owner, 2026-11-13).
local function BuildMenu()
    local y, group = MENU_TOP, nil
    for i, ch in ipairs(chapters) do
        if ch.group ~= group then
            if i > 1 then y = y + 20 end           -- under Quick setup, which has no group over it, too
            group = ch.group
            local head = Words(win, 11, QUIET)
            head:SetPoint("TOPLEFT", MENU_X + 6, -y)
            head:SetText(group)
            y = y + 20
        end
        local b = CreateFrame("Button", nil, win)
        b:SetSize(MENU_W, 25)
        b:SetPoint("TOPLEFT", MENU_X, -y)
        b.lit = b:CreateTexture(nil, "BACKGROUND")
        b.lit:SetAtlas("Options_List_Active")
        b.lit:SetAllPoints()
        b.lit:Hide()
        b.glow = b:CreateTexture(nil, "BORDER")
        b.glow:SetAtlas("Options_List_Hover")
        b.glow:SetAllPoints()
        b.glow:Hide()
        b.name = Words(b, 14, GOLD)
        b.name:SetPoint("LEFT", 18, 0)
        b.name:SetText(ch.name)
        if ch.tag then b.tag = Tag(b, ch.tag, b.name) end          -- Public's BETA (2026-12-03)
        b:SetScript("OnClick", function()
            GK.Sound("IG_MAINMENU_OPTION_CHECKBOX_ON")
            Select(i)
        end)
        b:SetScript("OnEnter", function(self) self.glow:SetShown(i ~= current) end)
        b:SetScript("OnLeave", function(self) self.glow:Hide() end)
        buttons[i] = b
        y = y + MENU_STEP
    end
end

local function Build()
    chapters = GK.SettingsChapters()
    win = GK.LedgerSettingsPage()            -- the ledger's frame, X and tabs round these pages
    BuildMenu()

    local split = win:CreateTexture(nil, "ARTWORK")
    split:SetColorTexture(0.67, 0.53, 0.31, 0.45)
    split:SetSize(1, 492)
    split:SetPoint("TOPLEFT", SPLIT_X, -34)

    -- The foot of the menu: the version, and Arrange on screen. Back to the ledger stood under it ("men det
    -- er ikke noe 'back'?", the owner, 2026-11-13) until the ledger's tabs stayed under these pages: any of
    -- them is the way back, and the Settings button pressed in on the title bar.
    local version = Words(win, 11, QUIET)
    version:SetPoint("BOTTOMLEFT", 28, 62)
    version:SetText("v" .. GK.addonVersion)
    local move = CreateFrame("Button", nil, win, GK.BUTTON)
    move:SetSize(158, 26)
    move:SetPoint("BOTTOMLEFT", 26, 28)
    move:SetText("Arrange on screen")
    move:SetScript("OnClick", MoveThings)
    move:HookScript("OnEnter", function(self)
        Tip(self, "Closes settings and shows the splash, toasts and letter icon so you can move them.",
            "Drag each one where you want it, then press Done to return to settings.")
    end)
    move:HookScript("OnLeave", function() GameTooltip:Hide() end)
    win.move = move

    -- the chapter chosen, right of the line: its name, what it is about, and its settings
    pageTitle = Words(win, 20, GOLD)
    pageTitle:SetPoint("TOPLEFT", PAGE_X + 6, -40)
    pageTag = Tag(win, "BETA")                -- by the title of a chapter with a tag (Select)
    pageTag:Hide()
    pageIntro = Words(win, 12, QUIET)
    pageIntro:SetPoint("TOPLEFT", PAGE_X + 6, -66)
    pageIntro:SetWidth(PAGE_W - 12)
    Divider(win, PAGE_W - 4):SetPoint("TOPLEFT", PAGE_X + 2, -88)
    host = CreateFrame("Frame", nil, win)
    host:SetSize(PAGE_W, PAGE_ROOM)
    host:SetPoint("TOPLEFT", PAGE_X, -PAGE_Y)
    BuildSearch()

    win.chapters, win.pages, win.title, win.titleTag = buttons, pages, pageTitle, pageTag
    -- a setting changed from somewhere else (the minimap button's own menu): drawn again
    LIB.Listen("GRUDGEKEEPER_CHANGED", function() if win:IsShown() then RefreshPage() end end)
end

--- Open the settings, in a fight too: plain frames, nothing of the game's own. chapter: its name, to turn
--- to it. key: a setting on that page, its row lit a moment as a search's hit is (a map pin's right-click,
--- MapPins.lua). The ledger opens on them, or turns to them where it is open.
function GK.OpenOptions(chapter, key)
    if not win then Build() end
    local turnTo = current
    for i, ch in ipairs(chapters) do
        if ch.name == chapter then turnTo = i end
    end
    Select(turnTo)
    if key then
        for ri, row in ipairs(pages[current].rows) do
            if row.setting and row.setting.key == key then GoTo({ chapter = turnTo, row = ri }) break end
        end
    end
    GK.ShowLedgerSettings()
    return true
end

-- ---------------------------------------------------------------------------
-- The game's own Options -> AddOns -> Grudgekeeper: one button, which opens ours
-- ---------------------------------------------------------------------------
local category

function GK.RegisterOptions()
    if category then return end
    local panel = CreateFrame("Frame")
    panel:SetSize(572, 200)
    local built = false
    panel:SetScript("OnShow", function(self)
        if built then return end
        built = true
        local name = self:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
        name:SetPoint("TOPLEFT", 18, -16)
        name:SetText("Grudgekeeper")
        local version = self:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        version:SetPoint("BOTTOMLEFT", name, "BOTTOMRIGHT", 8, 1)
        version:SetText("v" .. GK.addonVersion)
        local note = self:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        note:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -8)
        note:SetWidth(520)
        note:SetJustifyH("LEFT")
        note:SetText("Grudgekeeper's settings are in its own window. You can also open them with the Settings button in Grudgekeeper's window, "
            .. "by right-clicking the minimap button, or with /grudge options.")
        local open = CreateFrame("Button", nil, self, "UIPanelButtonTemplate")
        open:SetSize(220, 24)
        open:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -14)
        open:SetText("Open Grudgekeeper's settings")
        open:SetScript("OnClick", function() GK.OpenOptions() end)
        self.open = open
    end)
    if Settings and Settings.RegisterCanvasLayoutCategory then
        category = Settings.RegisterCanvasLayoutCategory(panel, "Grudgekeeper")
        Settings.RegisterAddOnCategory(category)
    end
end
