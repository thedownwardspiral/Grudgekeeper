-- A small fake WoW client and LibForever, enough to load Core.lua, Notes.lua, Import.lua and Public.lua outside the
-- game (Lua 5.1) and drive them. One client at a time: boot() builds a fresh one over the same globals.
-- Time is ours: GetTime() and time() move only when a test calls advance(), which also runs the timers
-- that fall due, in order.
local M = {}

M.dir = ""                  -- where the addon's files are (the repo root, with a trailing slash)
-- A control: { file = "Core/Public.lua", rule = "...", with = "..." } loads that file with the rule, which must be in
-- it exactly once, put to `with`. The case run so must fail, or it is not looking at the rule.
M.mutate = nil

--- Load one of the addon's files into GK, with a control's rule cut out of it where M.mutate names that file (run.lua's
--- controlled): boot's own files, and any a test loads after (UI/PublicBoard.lua).
function M.loadFile(file, GK)
    local chunk
    if M.mutate and M.mutate.file == file then
        local f = assert(io.open(M.dir .. file, "rb"))
        -- one line ending, whatever git checked out, so a rule written with a line break matches
        local src = f:read("*a"):gsub(string.char(13), "")
        f:close()
        local a, b = src:find(M.mutate.rule, 1, true)
        assert(a, "control: the rule is not in " .. file .. ": " .. M.mutate.rule)
        assert(not src:find(M.mutate.rule, b + 1, true), "control: the rule is in " .. file .. " more than once")
        chunk = assert((loadstring or load)(src:sub(1, a - 1) .. (M.mutate.with or "") .. src:sub(b + 1), "@" .. file))
    else
        chunk = assert(loadfile(M.dir .. file))
    end
    chunk("Grudgekeeper", GK)
end
M.base = 1800000000         -- time() at clock 0

local function copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = copy(x) end
    return t
end

-- ---------------------------------------------------------------------------
-- Time
-- ---------------------------------------------------------------------------
--- Move the clock on by `seconds`, running every timer that falls due on the way, earliest first.
function M.advance(seconds)
    local target = M.clock + seconds
    while true do
        local next_, at = nil, nil
        for i, t in ipairs(M.timers) do
            if t.at <= target and (not at or t.at < at) then next_, at = i, t.at end
        end
        if not next_ then break end
        local t = table.remove(M.timers, next_)
        M.clock = math.max(M.clock, t.at)
        t.fn()
    end
    M.clock = target
end

-- ---------------------------------------------------------------------------
-- LibForever, the parts the addon touches
-- ---------------------------------------------------------------------------
local function NewLib()
    local LIB = { roster = {} }
    local handlers, listeners = {}, {}
    function LIB.On(event, fn)
        handlers[event] = handlers[event] or {}
        table.insert(handlers[event], fn)
    end
    function LIB.Listen(name, fn)
        listeners[name] = listeners[name] or {}
        table.insert(listeners[name], fn)
    end
    function LIB.Fire(name, ...)
        for _, fn in ipairs(listeners[name] or {}) do fn(...) end
    end
    function LIB.Debug() end
    function LIB.NormalizeRealm(realm) return (tostring(realm or ""):gsub("[%s%-']", "")) end
    function LIB.FullName(name)
        if not name or name == "" then return nil end
        if not name:find("-", 1, true) then name = name .. "-Realm" end
        return name
    end
    function LIB.Realm() return "Realm" end
    -- Same rule as the real one: on the roster, or heard on the guild's addon channel (M.receive).
    LIB.guildHeard = {}
    function LIB.KnownGuildie(full)
        return full ~= nil and (LIB.roster[full] ~= nil or LIB.guildHeard[full] == true)
    end
    function LIB.Me() return M.me end
    function LIB.UnitKey(unit) return M.units[unit] end
    function LIB.IsMyStoredName(key) return key == M.me end
    function LIB.ShortName(full) return (full or "?"):gsub("%-[^%-]*$", "") end
    -- M.guildKey: what the client says the guild is (nil: it has not said yet, though IsInGuild is true)
    function LIB.GuildKey()
        if not M.inGuild then return nil end
        if M.guildKey == false then return nil end
        return M.guildKey or "Guild-Realm"
    end
    function LIB.CommStats() return 0, 0, 0 end
    -- Same rule as the real one (LibForever-1.0.lua): no control characters, "|" becomes "/", capped.
    function LIB.Sanitize(s, maxLen)
        s = tostring(s or "")
        s = s:gsub("%c", " "):gsub("|", "/")
        s = strtrim(s)
        maxLen = tonumber(maxLen) or 128
        if #s > maxLen then
            s = s:sub(1, maxLen)
            -- never through a UTF-8 character, as the real one has since LibForever 1.0.3: step back over the trailing bytes,
            -- and drop the last character if it didn't fit whole
            local i = #s
            while i > 0 do
                local b = s:byte(i)
                if b < 0x80 or b >= 0xC0 then break end
                i = i - 1
            end
            local lead = i > 0 and s:byte(i) or 0
            if lead >= 0xC0 then
                local need = (lead >= 0xF0 and 4) or (lead >= 0xE0 and 3) or 2
                if #s - i + 1 < need then s = s:sub(1, i - 1) end
            end
        end
        return s
    end
    function LIB.RegisterComm(prefix, fn)
        M.comm[prefix] = fn
        return true
    end
    function LIB.Send(prefix, text, dist)
        if not M.inGuild then return false end
        table.insert(M.sent, { prefix = prefix, text = text, dist = dist, at = M.clock })
        return true
    end
    function LIB.PrepareDB(db, defaults)
        db = db or {}
        for k, v in pairs(defaults) do
            if db[k] == nil then db[k] = copy(v) end
        end
        return db
    end
    LIB.fire = function(event, ...)
        for _, fn in ipairs(handlers[event] or {}) do fn(...) end
    end
    -- the lib's list of the world's zones (Maps.lua), by map id: what an order's place may be (PublicOrders.lua)
    LIB.Maps = { [1423] = {}, [1424] = {}, [1434] = {} }
    return LIB
end

-- What C_Map.GetMapInfo names: the zones in LIB.Maps, and a dungeon the lib's list doesn't hold.
M.mapNames = { [1423] = "Eastern Plaguelands", [1424] = "Hillsbrad Foothills", [1434] = "Stranglethorn Vale",
    [9999] = "The Deadmines" }

-- ---------------------------------------------------------------------------
-- A client
-- ---------------------------------------------------------------------------
-- opts: me (default "Meyer-Realm"), inGuild (default true), guildGrudge (a GuildGrudgeDB to have), loaded
-- (is the GuildGrudge addon on; default: whether a GuildGrudgeDB was given), ui (also load NotesUI.lua, with
-- the stand-ins in tests/ui_mock.lua), db / char (a GrudgekeeperDB / GrudgekeeperCharDB to start with: two
-- characters on one account), faction (default "Alliance").
-- Returns GK and the LibForever stand-in. M.sent collects what the addon sent, M.printed what it printed.
function M.boot(opts)
    opts = opts or {}
    M.clock, M.timers, M.sent, M.printed, M.comm = 0, {}, {}, {}, {}
    -- The same chances at every boot: the public board's rounds start a random 0-6 minutes late, and with the dice
    -- carried over from the tests before, adding a test anywhere above moved a budget control's rounds until it no
    -- longer saw its rule cut (2026-12-05).
    math.randomseed(M.seed or 1)
    M.me = opts.me or "Meyer-Realm"
    M.inGuild = opts.inGuild ~= false
    M.guildKey = nil                -- tests set a name here, or false for "not known yet"
    M.units = { player = M.me }
    M.LIB = NewLib()

    local env = _G
    env.LibStub = setmetatable({}, { __call = function(_, name)
        if name == "LibForever-1.0" then return M.LIB end
    end })
    env.time = function() return M.base + math.floor(M.clock) end
    env.date = function(f, t) return os.date(f, t or env.time()) end    -- the game's, on the test's clock
    env.GetTime = function() return M.clock end
    env.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    env.IsInGuild = function() return M.inGuild end
    env.UnitFactionGroup = function() return opts.faction or "Alliance" end
    -- each character its own GUID, or opts.guid: a rename keeps it (Alts.lua, #25). Set at every boot, so one
    -- test's stand-in (bootKills) doesn't reach the next.
    env.UnitGUID = function(unit)
        if unit == "player" then return opts.guid or ("Player-1-" .. M.me:gsub("[^%w]", "")) end
        return nil
    end
    env.InCombatLockdown = function() return false end      -- always there in the game
    env.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
        table.insert(M.printed, table.concat(parts, " "))
    end
    env.C_Timer = {
        After = function(d, fn) table.insert(M.timers, { at = M.clock + d, fn = fn }) end,
        NewTicker = function(d, fn)
            local h = { cancelled = false }
            function h.Cancel(self) self.cancelled = true end
            local function Tick()
                if h.cancelled then return end
                fn()
                table.insert(M.timers, { at = M.clock + d, fn = Tick })
            end
            table.insert(M.timers, { at = M.clock + d, fn = Tick })
            return h
        end,
    }
    env.UnitLevel = function(unit) return unit == "player" and (opts.level or 60) or nil end
    env.C_Map = { GetMapInfo = function(id)
        local name = M.mapNames[id]
        return name and { mapID = id, name = name } or nil
    end }
    -- The board's channel (Public.lua). M.channels: the channels we are in, by name, and their numbers. M.joinAnswer
    -- (name): false and a join does nothing, as a locked channel or no room; any other answer joins. M.sendAnswer(text):
    -- what SendAddonMessage answers (nil: Success, 0). M.boardSent collects what went out, M.joins what was asked.
    -- A message over 255 bytes is refused as the client does (InvalidMessage, 2).
    M.channels, M.joins, M.boardSent, M.joinAnswer, M.sendAnswer = {}, {}, {}, nil, nil
    local channelNumber = 4
    env.GetChannelName = function(name) return M.channels[name] or 0 end
    env.JoinTemporaryChannel = function(name)
        table.insert(M.joins, name)
        if M.joinAnswer and M.joinAnswer(name) == false then return end
        channelNumber = channelNumber + 1
        local n = channelNumber
        M.channels[name] = n
        -- the client says so a moment later
        table.insert(M.timers, { at = M.clock + 0.2, fn = function()
            M.LIB.fire("CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", n .. ". " .. name, "", "", 0, n, name)
        end })
    end
    env.LeaveChannelByName = function(name) M.channels[name] = nil end
    -- the chat's filters, by event (Public.lua keeps its channel's lines out of chat)
    M.chatFilters = {}
    env.ChatFrame_AddMessageEventFilter = function(event, fn)
        M.chatFilters[event] = M.chatFilters[event] or {}
        table.insert(M.chatFilters[event], fn)
    end
    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return true end,
        SendAddonMessage = function(prefix, text, chatType, target)
            if #text > 255 then return 2 end
            local answer = M.sendAnswer and M.sendAnswer(text) or 0
            if answer == 0 then
                table.insert(M.boardSent, { prefix = prefix, text = text, dist = chatType, target = target, at = M.clock })
            end
            return answer
        end,
    }
    env.C_AddOns = {
        GetAddOnMetadata = function() return "0.0.0-test" end,
        IsAddOnLoaded = function(name)
            if name == "GuildGrudge" then
                if opts.loaded ~= nil then return opts.loaded end
                return opts.guildGrudge ~= nil
            end
            return false
        end,
    }
    env.C_GuildInfo = { GuildControlGetRankFlags = function(rank)
        -- ranks are 1-based here; M.rankFlags[rankIndex + 1] is the flags of that rank
        local flags = M.rankFlags and M.rankFlags[rank]
        if not flags then return nil end
        return unpack(flags)
    end }
    env.RAID_CLASS_COLORS = { WARRIOR = {}, ROGUE = {}, MAGE = {}, PRIEST = {}, DRUID = {} }
    env.SlashCmdList = {}
    env.issecretvalue = nil
    env.GuildGrudgeDB = opts.guildGrudge
    env.GrudgekeeperDB, env.GrudgekeeperCharDB = opts.db, opts.char     -- opts.db: an account that played before
    M.rankFlags = nil

    local GK = {}
    for _, file in ipairs({ "Core/Core.lua", "Core/Alts.lua", "Core/Notes.lua", "Core/Import.lua", "Core/Public.lua",
            "Core/Censor.lua", "Core/PublicOrders.lua", "Core/PublicScores.lua", "Core/WarRecord.lua" }) do
        M.loadFile(file, GK)
    end
    -- opts.ui: the ledger's side of the notes (NotesUI.lua), with stand-ins for the files it builds on
    if opts.ui then require("ui_mock").load(M, GK) end
    -- The login handler in Core.lua starts every other part of the addon; none of them is loaded here.
    -- M.started[name] holds what each was started with.
    M.started = {}
    for _, name in ipairs({ "StartGuild", "StartSightings", "StartKills", "StartLetters", "StartMail",
            "StartSocial", "StartGuildTab", "StartProfiles", "StartInspect", "StartMapPins", "RegisterOptions" }) do
        GK[name] = function(...) M.started[name] = { ... } end
    end
    M.changes = 0
    local changed = GK.Changed
    GK.Changed = function() M.changes = M.changes + 1 return changed() end
    M.LIB.fire("PLAYER_LOGIN")
    return GK, M.LIB
end

--- Feed a message to the addon as if `sender` had sent it to the guild.
function M.receive(GK, sender, text, dist)
    if (dist or "GUILD") == "GUILD" then M.LIB.guildHeard[sender] = true end
    GK.NotesReceive("GrudgeNotes", text, dist or "GUILD", sender)
end

--- A message on the board's channel, as the client hands it over (CHAT_MSG_ADDON).
function M.hearBoard(sender, text)
    M.LIB.fire("CHAT_MSG_ADDON", "GKBoardB", text, "CHANNEL", sender, "", 0, 5, "GKBounty", 0)
end

--- What was sent so far, and forget it.
function M.takeSent()
    local out = M.sent
    M.sent = {}
    return out
end

return M
