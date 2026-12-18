-- Grudgekeeper - the public board's channel (#19, part of #13): the way out to players on our side outside the guild,
-- and the gate every public message passes before anything reads it. Nothing here posts, pledges or claims: the
-- messages are built on it (#20) and the pages on those (#21). The rules are numbered in docs/public-board-rules.md.
-- Off until the player turns the public board on (GK.db.publicBoard, rule 1.1), and never while what you share is
-- Nothing (rule 1.3). While it is off we are not in the channel at all.
-- The channel (rules 8.1, 8.2): a custom one, GKBounty, then GKBounty2 and GKBounty3 if it gets locked. The game's own
-- channels carry no addon messages (check (f), 2026-11-30). Joined 10 s after login, so General and Trade keep their
-- numbers; taken off every chat window and its join and leave lines filtered. On a wrong password, a ban, a kick or
-- losing the right to speak we move to the next name, and whoever the server names as having done it is hidden. We
-- never set a password.
-- Sending (rules 8.3, 8.4): one message at a time, at least 2 s apart, never split; on a throttle answer (3 or 8) the
-- message waits and goes again. Never more than a receiver hears from one sender: 8 a minute and 50 an hour, of which
-- what we say again takes at most 6 and 40, and a new message goes ahead of those said again (rule 8.3, 2026-12-02). Every message ends in a checksum of the rest (choice 6, rule 5.2): a speed bump against
-- a copied and edited message, not a secret.
-- Receiving (rule 8.5; the design's "What a receiver does", 1): our own echo, hidden players and anyone over budget are
-- dropped before anything is read: 10 messages a minute and 60 an hour from one sender (over either, not heard again
-- this session) and 120 a minute in all. Then the sum, then the message's letter decides who reads it; an unknown
-- letter is ignored. The sender is the server's name, the only identity there is (rule 5.1). Last the sender's level,
-- against what they said before and what our client sees on them (rule 5.3): a lie hides them.
-- Worst case it makes us keep: 300 senders' counters, 200 hidden names (saved), 300 senders' levels (saved), 30
-- messages waiting and our last 20.
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")

-- GKPublic is the fork Grudgekeeper Public's (#19, 2026-11-30). The beta's own, B on the end, so the finished board can
-- start clean on a prefix of its own and drop the beta's format, which the wire rules would otherwise hold for good
-- (Daniel's beta proposal on #13, point 4; the owner: "Ja, begge", 2026-12-01). It was GKBoard until then, never released.
local PREFIX = "GKBoardB"
GK.PUBLIC_PREFIX = PREFIX               -- for the dev tools (Debug.lua) and tests/smoke_grudgekeeper.py
local CHANNELS = { "GKBounty", "GKBounty2", "GKBounty3" }
local JOIN_AFTER = 10           -- after login, as Campfire does
local JOIN_CHECK = 3            -- after asking to join, are we in?
local JOIN_TRIES = 2            -- asked this often with no answer: the next name
local GAP = 2                   -- between two messages (rule 8.3)
local THROTTLE_WAIT = 5         -- after a throttle answer
local LOCKDOWN_WAIT = 10        -- after AddOnMessageLockdown, unless the restrictions lift sooner
local MAX_TRIES = 5             -- refused this often, a message is let go: an order says itself again (rule 8.5)
local MAX_QUEUE = 30
local MAX_BYTES = 255           -- what SendAddonMessage takes; a message is never split (rule 8.4)
local PER_MINUTE, PER_HOUR = 10, 60
local ALL_PER_MINUTE = 120
-- What we send stays under PER_MINUTE and PER_HOUR, with room for messages that arrive bunched. Every 15 minutes we
-- said all of ours again at once, 2 s apart, and a player with gold on 12 orders went past 10 in that minute: muted by
-- every client for the session, so nothing they said was heard after (measured with Within on what we send,
-- 2026-12-02). What we say again takes only part of it, so a new order, pledge or claim never waits behind repeats
-- (the owner: "vi vil vel ha det responsivt også").
local SEND_MINUTE, SEND_HOUR = 8, 50
local AGAIN_MINUTE, AGAIN_HOUR = 6, 40
local MAX_SENDERS = 300
local MAX_HIDDEN = 200          -- rule 5.5
local MAX_ECHO = 20
-- In the code for anyone to read: the sum stops a copied message edited by hand, not someone who reads this file
-- (the design's "The checksum"). Changing it splits the board between versions.
local SALT = "Grudgekeeper public board 1"

local RESULT = Enum and Enum.SendAddonMessageResult or {}
local SUCCESS = RESULT.Success or 0
local ADDON_THROTTLE = RESULT.AddonMessageThrottle or 3
local INVALID_CHANNEL = RESULT.InvalidChannel or 7
local CHANNEL_THROTTLE = RESULT.ChannelThrottle or 8
local LOCKDOWN = RESULT.AddOnMessageLockdown or 11

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end

local state = { index = 1, joined = false, tries = 0, moves = {} }
local stats = { sent = 0, throttled = 0, dropped = 0, tooLong = 0, failed = 0, heard = 0, echo = 0, hidden = 0,
    muted = 0, overAll = 0, overSenders = 0, badSum = 0, unknown = 0, noLevel = 0, levelLie = 0 }
local queue, lastSent = {}, {}
local sentAt = {}               -- GetTime() of what we sent this past hour, oldest first: at most SEND_HOUR
local nextAt, pumping = 0, false
local lockedOut = false        -- waiting on AddOnMessageLockdown, which the restrictions lifting ends early
local senders, senderCount = {}, 0
local minuteStart, minuteCount = -math.huge, 0
local handlers = {}

--- On the board: the switch is on, we share, and nothing has turned it off this session (the other side, or every
--- name locked). Not while the test panel stands in for the guild.
local function Active()
    return GK.db ~= nil and GK.db.publicBoard == true and GK.Mode() ~= "private" and not GK.testMode
        and not state.off and not state.gaveUp
end
GK.PublicActive = Active

local function Name() return CHANNELS[state.index] end

local function IdOf(name)
    local id = name and GetChannelName and GetChannelName(name)
    return (type(id) == "number" and id > 0) and id or nil
end

local function ChannelId() return IdOf(Name()) end

-- ---------------------------------------------------------------------------
-- The sum
-- ---------------------------------------------------------------------------
--- Two bytes' exclusive or, without the client's bit library: the tests run on a plain Lua 5.1 that has none.
local function Xor8(a, b)
    local r, place = 0, 1
    for _ = 1, 8 do
        local x, y = a % 2, b % 2
        if x ~= y then r = r + place end
        a, b, place = (a - x) / 2, (b - y) / 2, place * 2
    end
    return r
end

--- FNV-1a of the salt and the text, as eight hex digits. The multiply by 16777619 (2^24 + 403) is split in two, so
--- no step leaves a double's 53 exact bits.
function GK.PublicSum(text)
    local h = 2166136261
    local s = SALT .. text
    for i = 1, #s do
        local low = h % 256
        h = h - low + Xor8(low, s:byte(i))
        h = ((h % 256) * 16777216 + h * 403) % 4294967296
    end
    return ("%08x"):format(h)
end

-- ---------------------------------------------------------------------------
-- Hidden players (rule 5.5)
-- ---------------------------------------------------------------------------
local function HiddenList()
    GK.db.publicHidden = GK.db.publicHidden or {}
    return GK.db.publicHidden
end

-- What hid each one (#77; "vi vet ikke hvordan han dukket opp der", the owner, 2026-12-07): "you" for Hide, the level
-- check's "lower", "fast" or "seen" (LevelHolds), or the channel notice that moved us on (PublicMoveOn). Kept beside the
-- list, not in it, so a value there is still the time it always was; a player hidden before it has none.
local WHY = { you = true, lower = true, fast = true, seen = true, PASSWORD_CHANGED = true, PLAYER_KICKED = true,
    PLAYER_BANNED = true, UNSET_VOICE = true }

--- Is this player hidden: nothing from them is read.
function GK.PublicHidden(name)
    local key = GK.KeyOf(name)
    return key ~= nil and GK.db ~= nil and GK.db.publicHidden ~= nil and GK.db.publicHidden[key] ~= nil
end

--- A name onto a hidden list, or off it with on false. A full list lets the one hidden longest go.
local function SetHidden(list, key, on)
    if on == false then
        list[key] = nil
        return
    end
    if list[key] then return end
    local n, oldest, oldestKey = 0, nil, nil
    for k, t in pairs(list) do
        n = n + 1
        if not oldest or t < oldest then oldest, oldestKey = t, k end
    end
    if n >= MAX_HIDDEN and oldestKey then list[oldestKey] = nil end
    list[key] = time()
end

--- Hide a player, or with on false show them again. why: what hid them (WHY), kept from the first time; nil for none.
function GK.PublicHide(name, on, why)
    local key = GK.KeyOf(name)
    if not key or not GK.db then return end
    local list = HiddenList()
    local fresh = on ~= false and list[key] == nil
    SetHidden(list, key, on)
    local whys = type(GK.db.publicHiddenWhy) == "table" and GK.db.publicHiddenWhy or {}
    if fresh and WHY[why] then whys[key] = why end
    -- and none for one no longer hidden: shown again, or let go for room
    for k in pairs(whys) do
        if list[k] == nil then whys[k] = nil end
    end
    GK.db.publicHiddenWhy = next(whys) ~= nil and whys or nil
end

--- Orders on a player hidden, for you alone: someone you don't want to hunt, whoever posts them (rule 5.7, the owner's
--- pick of four guards, 2026-12-01). Kept beside the hidden players, MAX_HIDDEN of them, and listed with them.
function GK.PublicHiddenOn(name)
    local key = GK.KeyOf(name)
    return key ~= nil and GK.db ~= nil and GK.db.publicHiddenOn ~= nil and GK.db.publicHiddenOn[key] ~= nil
end

--- Hide the orders on a player, or with on false show them again.
function GK.PublicHideOrdersOn(name, on)
    local key = GK.KeyOf(name)
    if not key or not GK.db then return end
    GK.db.publicHiddenOn = type(GK.db.publicHiddenOn) == "table" and GK.db.publicHiddenOn or {}
    SetHidden(GK.db.publicHiddenOn, key, on)
end

--- The hidden players, and the players whose orders are hidden (on = true), the one hidden last first (Settings,
--- Public: Hidden players): { who, t, on, why }. Only Hide this target hides orders, so theirs is always "you".
function GK.PublicHiddenList()
    local out = {}
    local whys = GK.db and type(GK.db.publicHiddenWhy) == "table" and GK.db.publicHiddenWhy or {}
    for who, t in pairs(GK.db and GK.db.publicHidden or {}) do
        out[#out + 1] = { who = who, t = type(t) == "number" and t or 0, why = WHY[whys[who]] and whys[who] or nil }
    end
    for who, t in pairs(GK.db and type(GK.db.publicHiddenOn) == "table" and GK.db.publicHiddenOn or {}) do
        out[#out + 1] = { who = who, t = type(t) == "number" and t or 0, on = true, why = "you" }
    end
    table.sort(out, function(a, b)
        if a.t ~= b.t then return a.t > b.t end
        if a.who ~= b.who then return a.who < b.who end
        return not a.on and b.on == true                 -- the player before the orders on them
    end)
    return out
end

-- ---------------------------------------------------------------------------
-- The channel
-- ---------------------------------------------------------------------------
local function HideFromChatFrames()
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local frame = _G["ChatFrame" .. i]
        if frame then
            for _, name in ipairs(CHANNELS) do
                if frame.RemoveChannel then
                    pcall(frame.RemoveChannel, frame, name)
                elseif ChatFrame_RemoveChannel then
                    pcall(ChatFrame_RemoveChannel, frame, name)
                end
            end
        end
    end
end

local function Ours(base)
    for _, name in ipairs(CHANNELS) do
        if base == name then return true end
    end
    return false
end

-- Every line about our names kept out of chat: our joining and leaving, a player joining or leaving it, and anything
-- typed on it with /N - "liker ikke at det blir annonsert slik? det burde være 'gjemt'" (the owner, 2026-12-01, of a
-- test channel joined by hand). channelBaseName, the 9th value, is never secret on a notice (the API docs); on the
-- others a secret one is let through as it is, for comparing it would raise an error.
local function NoticeFilter(_, _, _, _, _, _, _, _, _, _, base)
    if GK.Secret(base) then return false end
    return Ours(base)
end
local addFilter = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
if addFilter then
    for _, event in ipairs({ "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER", "CHAT_MSG_CHANNEL_JOIN",
            "CHAT_MSG_CHANNEL_LEAVE", "CHAT_MSG_CHANNEL" }) do
        addFilter(event, NoticeFilter)
    end
end

local Pump

local function Joined()
    state.joined, state.tries = true, 0
    HideFromChatFrames()
    Pump()
    LIB.Fire("GK_PUBLIC_JOINED")          -- PublicOrders.lua says ours a minute later
end

local function Join()
    if not Active() then return end
    local name = Name()
    if IdOf(name) then
        Joined()
        return
    end
    if not JoinTemporaryChannel then return end
    state.tries = state.tries + 1
    state.asked = GetTime()
    JoinTemporaryChannel(name)
    C_Timer.After(1, HideFromChatFrames)
    C_Timer.After(JOIN_CHECK, function()
        if not Active() or Name() ~= name or state.joined then return end
        if IdOf(name) then
            Joined()
        elseif state.tries >= JOIN_TRIES then
            -- no room for another channel, or a refusal we did not hear named: the next name, and in the end the board
            -- says it could not join (rule 8.2; "with no room, the PUBLIC tab says so and nothing else happens")
            GK.PublicMoveOn("NO_ANSWER")
        else
            Join()
        end
    end)
end

local function Leave()
    for _, name in ipairs(CHANNELS) do
        if IdOf(name) and LeaveChannelByName then LeaveChannelByName(name) end
    end
    state.joined = false
    wipe(queue)
end

--- This name is locked to us: leave it, hide who the server named (the design's "The answer when it is closed"), and
--- try the next. After the last, the board is off for this session.
function GK.PublicMoveOn(why, who)
    if who and who ~= "" then GK.PublicHide(who, true, why) end
    local name = Name()
    if IdOf(name) and LeaveChannelByName then LeaveChannelByName(name) end
    state.moves[#state.moves + 1] = { name = name, why = why, who = who ~= "" and who or nil, t = time() }
    state.index, state.joined, state.tries = state.index + 1, false, 0
    if not Name() then
        state.gaveUp = why
        wipe(queue)
        return
    end
    C_Timer.After(GAP, Join)
end

--- Our own name, exactly: what we send comes back to us on a custom channel (check (f)).
local function IsMe(name)
    local key = GK.KeyOf(name)
    return key ~= nil and key == LIB.Me()
end

--- Our own name in a notice, where the client may leave the surname off: taking a stranger's notice for ours only moves
--- us to the next name.
local function MeInNotice(name)
    local key = GK.KeyOf(name)
    return key ~= nil and GK.SameName(key, LIB.Me())
end

--- Does a notice name the channel we are on or asking for: its base name, or the "5. GKBounty" the chat shows.
local function NamesOurs(channelName, base)
    if base == Name() then return true end
    return type(channelName) == "string" and (channelName == Name() or channelName:match("^%d+%. (.+)$") == Name())
end

local REFUSED = { WRONG_PASSWORD = true, BANNED = true, WRONG_FACTION = true, MUTED = true }

LIB.On("CHAT_MSG_CHANNEL_NOTICE", function(kind, _, _, channelName, _, _, _, _, base)
    if not Active() then return end
    -- a refusal to join may come without the channel's name: one that names none, in the 15 s after we asked, is ours
    local asking = not state.joined and state.asked ~= nil and GetTime() - state.asked < 15
    if not (NamesOurs(channelName, base) or asking and (base == nil or base == "")) then return end
    if kind == "YOU_JOINED" or kind == "YOU_CHANGED" then
        if not state.joined then Joined() end
    elseif REFUSED[kind] then
        GK.PublicMoveOn(kind)
    end
end)

-- Two players in one notice: the first is who it happened to, the second who did it (ChatFrameOverrides.lua, "Player
-- %s kicked by %s"); a password names who set it.
LIB.On("CHAT_MSG_CHANNEL_NOTICE_USER", function(kind, player, _, channelName, player2, _, _, _, base)
    if not Active() or not NamesOurs(channelName, base) then return end
    if kind == "PASSWORD_CHANGED" then
        GK.PublicMoveOn(kind, player)
    elseif (kind == "PLAYER_KICKED" or kind == "PLAYER_BANNED" or kind == "UNSET_VOICE") and MeInNotice(player) then
        GK.PublicMoveOn(kind, player2)
    end
end)

-- ---------------------------------------------------------------------------
-- Sending
-- ---------------------------------------------------------------------------
local function Later(wait)
    if pumping then return end
    pumping = true
    C_Timer.After(math.max(wait, 0.1), function()
        pumping = false
        Pump()
    end)
end

local function Sent(text)
    table.insert(lastSent, 1, text)
    for i = #lastSent, MAX_ECHO + 1, -1 do lastSent[i] = nil end
end

--- The message at i was refused once more; refused MAX_TRIES times, it is let go.
local function Head(i)
    local m = queue[i]
    m.tries = m.tries + 1
    if m.tries >= MAX_TRIES then
        table.remove(queue, i)
        stats.dropped = stats.dropped + 1
    end
end

--- How long until we may send one more (again: one said again) and stay under what a receiver hears from us; 0 now.
local function Room(now, again)
    while sentAt[1] and now - sentAt[1] >= 3600 do table.remove(sentAt, 1) end
    local perMinute, perHour = SEND_MINUTE, SEND_HOUR
    if again then perMinute, perHour = AGAIN_MINUTE, AGAIN_HOUR end
    local inMinute = 0
    for i = #sentAt, 1, -1 do
        if now - sentAt[i] >= 60 then break end
        inMinute = inMinute + 1
    end
    local wait = 0
    -- the send that has to leave the window first: the perMinute-th last, or the perHour-th last
    if inMinute >= perMinute then wait = sentAt[#sentAt - perMinute + 1] + 60 - now end
    if #sentAt >= perHour then wait = math.max(wait, sentAt[#sentAt - perHour + 1] + 3600 - now) end
    return wait
end

--- What goes next: the first new message, or with none waiting the first said again. Its place, and how long until
--- there is room for it.
local function Next(now)
    for i, m in ipairs(queue) do
        if not m.again then return i, Room(now, false) end
    end
    return 1, Room(now, true)
end

function Pump()
    if #queue == 0 then return end
    if not Active() then
        wipe(queue)
        return
    end
    local now = GetTime()
    if now < nextAt then return Later(nextAt - now) end
    local id = ChannelId()
    if not id then
        -- not in yet: the join's own answer sends us on (Joined)
        if state.joined then
            state.joined = false
            Join()
        end
        return
    end
    -- under what a receiver hears from us (SEND_MINUTE, SEND_HOUR): over it, the message waits for room
    local i, wait = Next(now)
    if wait > 0 then return Later(wait) end
    local m = queue[i]
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, m.text, "CHANNEL", tostring(id))
    if not ok then result = nil end
    lockedOut = result == LOCKDOWN
    if ok and (result == nil or result == true or result == SUCCESS) then
        table.remove(queue, i)
        stats.sent = stats.sent + 1
        sentAt[#sentAt + 1] = now
        Sent(m.text)
        nextAt = now + GAP          -- the next one waits (rule 8.3)
    elseif result == ADDON_THROTTLE or result == CHANNEL_THROTTLE then
        stats.throttled = stats.throttled + 1
        Head(i)
        nextAt = now + THROTTLE_WAIT
    elseif result == LOCKDOWN then
        nextAt = now + LOCKDOWN_WAIT
    elseif result == INVALID_CHANNEL then
        -- the channel went from under us (the client rejoined its channels after a loading screen): in again
        Head(i)
        state.joined = false
        Join()
        return
    else
        table.remove(queue, i)
        stats.failed = stats.failed + 1
        nextAt = now + GAP
    end
    if #queue > 0 then Later(nextAt - now) end
end

-- Only a lockdown wait ends early: a throttle answer's 5 s and the 2 s between messages hold whatever the restrictions
-- do, or every change sent the next message at once (review of #47, 2026-12-05).
LIB.On("ADDON_RESTRICTION_STATE_CHANGED", function()
    if #queue > 0 and lockedOut then
        lockedOut = false
        nextAt = math.min(nextAt, GetTime())
        Pump()
    end
end)

-- What waits to be said again carries our level from before, and new messages go ahead of it: after a level up it would
-- follow one made after and read as our level going down (rule 5.3). The next round says it again at the new level.
LIB.On("PLAYER_LEVEL_UP", function()
    for i = #queue, 1, -1 do
        if queue[i].again then table.remove(queue, i) end
    end
end)

--- Puts a message in line for the board: its fields joined by ';', the sum goes on the end. key: one that stands for
--- the same thing as a message still waiting (an order's newer state) takes it out of the line. false when it can't
--- go: the board is off, the message is longer than one send, or the line is full. again: ours said again (rule 8.5),
--- which waits behind every new one and takes less of what we may send.
function GK.PublicSend(body, key, again)
    if not Active() or type(body) ~= "string" or body == "" then return false end
    local text = body .. ";" .. GK.PublicSum(body)
    if #text > MAX_BYTES then
        stats.tooLong = stats.tooLong + 1
        return false
    end
    again = again and true or nil
    -- The newer one goes at the end, not in the old one's place: every message carries our level as it was when made,
    -- and one made after a level up, sent ahead of one made before it, would read as our level going down (rule 5.3).
    if key ~= nil then
        for i, m in ipairs(queue) do
            if m.key == key then
                -- a new one waiting says the same, and sooner
                if again and not m.again then return true end
                -- said again over one still waiting from the last round: in its place, or the ones at the end of a
                -- round would go behind the next round's and never be said. Both are at our level now: a level up
                -- lets go of every one waiting (PLAYER_LEVEL_UP below)
                if again then
                    m.text, m.tries = text, 0
                    return true
                end
                table.remove(queue, i)
                break
            end
        end
    end
    if #queue >= MAX_QUEUE then
        -- a new one goes in at the cost of the last said again, which the next round says anyway
        local last
        if not again then
            for i = #queue, 1, -1 do
                if queue[i].again then
                    last = i
                    break
                end
            end
        end
        stats.dropped = stats.dropped + 1
        if not last then return false end
        table.remove(queue, last)
    end
    queue[#queue + 1] = { text = text, key = key, tries = 0, again = again }
    if state.joined then Pump() end
    return true
end

-- ---------------------------------------------------------------------------
-- Receiving
-- ---------------------------------------------------------------------------
--- Who reads a letter: fn(sender, fields) with the sum taken off, fields split by ';' and cleaned (fields[1] is the
--- letter, an empty field nil). Numbers are the reader's to check.
function GK.OnPublic(letter, fn)
    handlers[letter] = fn
end

--- A full table of senders lets go of those not heard for an hour; the muted stay muted for the session.
local function LetQuietGo(now)
    for k, x in pairs(senders) do
        if not x.muted and now - x.last >= 3600 then
            senders[k] = nil
            senderCount = senderCount - 1
        end
    end
end

--- Is this sender within the budgets (rule 8.5)? Every message counts, the ones that turn out wrong too.
local function Within(who, now)
    local s = senders[who]
    if not s then
        if senderCount >= MAX_SENDERS then LetQuietGo(now) end
        if senderCount >= MAX_SENDERS then
            stats.overSenders = stats.overSenders + 1
            return false
        end
        s = { m = now, mn = 0, h = now, hn = 0 }
        senders[who] = s
        senderCount = senderCount + 1
    end
    if s.muted then return false end
    s.last = now
    if now - s.m >= 60 then s.m, s.mn = now, 0 end
    if now - s.h >= 3600 then s.h, s.hn = now, 0 end
    s.mn, s.hn = s.mn + 1, s.hn + 1
    if s.mn > PER_MINUTE or s.hn > PER_HOUR then
        s.muted = true
        stats.muted = stats.muted + 1
        return false
    end
    if now - minuteStart >= 60 then minuteStart, minuteCount = now, 0 end
    if minuteCount >= ALL_PER_MINUTE then
        stats.overAll = stats.overAll + 1
        return false
    end
    minuteCount = minuteCount + 1
    return true
end

--- The fields of a message, each through GK.Clean at the door: no escape code or control character gets past the
--- channel, and an empty field is nil. 32 fields at most; 96 bytes each, room for a Cyrillic first name and surname.
--- Not heard again this session: a sender whose message no honest client makes (PublicOrders.lua: a target of our own
--- side).
function GK.PublicMute(who)
    local key = GK.KeyOf(who)
    if not key then return end
    local s = senders[key]
    if not s then
        s = { m = GetTime(), mn = 0, h = GetTime(), hn = 0, last = GetTime() }
        senders[key] = s
        senderCount = senderCount + 1
    end
    if not s.muted then
        s.muted = true
        stats.muted = stats.muted + 1
    end
end

local function Split(text)
    local out, n, start = {}, 0, 1
    while n < 32 do
        local i = text:find(";", start, true)
        n = n + 1
        out[n] = GK.Clean(text:sub(start, i and i - 1 or nil), 96)
        if not i then break end
        start = i + 1
    end
    return out
end

-- ---------------------------------------------------------------------------
-- The level history (rule 5.3)
-- ---------------------------------------------------------------------------
-- Every message carries its sender's own level, and a level no honest client says hides the sender (rule 5.4): lower
-- than they said before, higher than anyone levels in the time since we heard them, or more than one level from what
-- our own client shows on them. A message with no level is not read: an honest client always has its own. The rate is
-- roomy on purpose (the owner, 2026-12-02: "Build it now", on "omtrent ett level per 3 minutter under level 20 og ett
-- per 10 minutter over"): nobody has measured how fast a 60 can drag someone through a dungeon on Forever, and too
-- tight a rate hides honest players. It can be tightened after the beta.
-- Where each letter carries it (PublicOrders.lua, PublicScores.lua, PublicWar.lua). A claim said again (K) carries the level at the
-- kill, which may be below the hunter's now (SayAll), so a K is held to the upper bounds only and never kept.
local LEVEL_AT = { M = 3, W = 16, G = 6, K = 5, D = 7, N = 6, L = 3, S = 7 }
local LOW_LEVELS = 20                   -- a level below this takes at least LOW_RATE seconds, from it HIGH_RATE
local LOW_RATE, HIGH_RATE = 3 * 60, 10 * 60
-- Levels that can come at once: the next one, which they may have been about to make when we heard them, and one more
-- for a pile of quests handed in together.
local BURST = 2
local MAX_LEVELS = 300                  -- senders whose level is kept; a full list lets the one heard longest ago go
local LOOK_AT = { "target", "mouseover", "focus" }

--- The highest level a player said to be at level l can have after secs seconds.
local function Reachable(l, secs)
    l = l + BURST
    while l < 100 do
        local cost = l < LOW_LEVELS and LOW_RATE or HIGH_RATE
        if secs < cost then break end
        secs, l = secs - cost, l + 1
    end
    return math.min(l, 100)
end

--- What we keep of a sender: the level we measure from and since when, the highest they said, when we last heard
--- them. nil for none, or for anything in the saved file that is not that.
local function LevelRecord(list, who)
    local r = list[who]
    if type(r) ~= "table" then return nil end
    local l, t, top = GK.ValidLevel(r.l), tonumber(r.t), GK.ValidLevel(r.top)
    if not (l and l > 0 and t and top and top >= l) then return nil end
    return l, t, top
end

--- The level our own client shows on this player now, or nil: not in sight, a level the game hides ("??"), or kept
--- secret. The target, mouseover and focus, then the group.
local function LevelOn(unit, who)
    if GK.UnitKey(unit) ~= who then return nil end
    local l = UnitLevel(unit)
    if GK.Secret(l) then return nil end
    l = GK.ValidLevel(l)
    return (l and l > 0) and l or nil
end

local function SeenLevel(who)
    for _, unit in ipairs(LOOK_AT) do
        local l = LevelOn(unit, who)
        if l then return l end
    end
    if IsInGroup and IsInGroup() then
        local raid = IsInRaid and IsInRaid()
        for i = 1, raid and 40 or 4 do
            local l = LevelOn((raid and "raid" or "party") .. i, who)
            if l then return l end
        end
    end
    return nil
end

--- Is the level this message carries one an honest client says? false: a lie, and which (WHY). nil: no level at all.
--- true: and kept, unless it is a claim's.
local function LevelHolds(who, letter, fields, now)
    local at = LEVEL_AT[letter]
    if not at then return true end
    local said = GK.ValidLevel(fields[at])
    if not said or said < 1 then return nil end
    local claim = letter == "K"
    GK.db.publicLevels = type(GK.db.publicLevels) == "table" and GK.db.publicLevels or {}
    local list = GK.db.publicLevels
    local l, t, top = LevelRecord(list, who)
    if l then
        if not claim and said < top then return false, "lower" end
        if now >= t and said > Reachable(l, now - t) then return false, "fast" end
    end
    local seen = SeenLevel(who)
    if seen and (said > seen + 1 or (not claim and said < seen - 1)) then return false, "seen" end
    if claim then return true end
    -- The new level is what we measure from only when it bounds them at least as tightly as the old one, from now on:
    -- one said at the top of what the old one allows would hand a liar BURST more levels with every message.
    if not l or now < t or said + BURST <= Reachable(l, now - t) then l, t = said, now end
    if list[who] == nil then
        local n, oldest, oldKey = 0, nil, nil
        for k, r in pairs(list) do
            n = n + 1
            local at2 = type(r) == "table" and tonumber(r.at) or 0
            if not oldest or at2 < oldest then oldest, oldKey = at2, k end
        end
        if n >= MAX_LEVELS and oldKey then list[oldKey] = nil end
    end
    list[who] = { l = l, t = t, top = math.max(top or said, said), at = now }
    return true
end

--- One message off the channel. The sender is the server's; every other word in it is the sender's own.
function GK.PublicReceive(prefix, text, chatType, sender)
    if prefix ~= PREFIX or chatType ~= "CHANNEL" or not Active() then return end
    if type(text) ~= "string" or type(sender) ~= "string" or #text > MAX_BYTES then return end
    local who = GK.KeyOf(sender)
    if not who then return end
    -- our own echo, by name or by what we just sent: the client may keep our surname from us while the server
    -- uses it (Campfire's lesson)
    if IsMe(who) then
        stats.echo = stats.echo + 1
        return
    end
    -- What we sent is ours only from a name that could be ours. Two backers at one level who put the same gold on
    -- one order send the same bytes, and so do two who won't pay one hunter: matched by text alone, the second
    -- one's message was taken for our echo and every board but theirs missed it (review of #47, 2026-12-05).
    if GK.SameName(who, LIB.Me()) then
        for _, t in ipairs(lastSent) do
            if t == text then
                stats.echo = stats.echo + 1
                return
            end
        end
    end
    if GK.PublicHidden(who) then
        stats.hidden = stats.hidden + 1
        return
    end
    if not Within(who, GetTime()) then return end
    local body, sum = text:match("^(.*);(%x%x%x%x%x%x%x%x)$")
    if not body or GK.PublicSum(body) ~= sum then
        stats.badSum = stats.badSum + 1
        return
    end
    stats.heard = stats.heard + 1
    local fields = Split(body)
    local fn = handlers[fields[1]]
    if not fn then
        stats.unknown = stats.unknown + 1
        return
    end
    local holds, why = LevelHolds(who, fields[1], fields, time())
    if holds == nil then
        stats.noLevel = stats.noLevel + 1
        return
    elseif not holds then
        stats.levelLie = stats.levelLie + 1
        GK.PublicHide(who, true, why)
        return
    end
    fn(who, fields)
end

LIB.On("CHAT_MSG_ADDON", function(...) GK.PublicReceive(...) end)

-- ---------------------------------------------------------------------------
-- On and off
-- ---------------------------------------------------------------------------
--- A message from the other side means the channel is not split by side after all: the board goes off for this session
--- and says so (rule 8.6). The messages that carry a side (#20) call this.
function GK.PublicOtherSide(who)
    if state.off then return end
    state.off = "OTHER_SIDE"
    state.offBy = who
    Leave()
end

--- The switch, or what you share, changed: in or out of the channel to match. A new start tries the first name again.
function GK.PublicChanged()
    if Active() then
        if not state.joined then
            state.tries = 0
            Join()
        end
    elseif not state.off and not state.gaveUp then
        Leave()
    end
end

--- The switch (rule 1.1): nil is off, the default.
function GK.SetPublicBoard(on)
    if not GK.db then return end
    GK.db.publicBoard = on and true or nil
    if on then
        -- turned on again: every name and the other side get another try
        state.index, state.off, state.offBy, state.gaveUp, state.tries = 1, nil, nil, nil, 0
    end
    GK.PublicChanged()
end

--- What the board's channel is doing, for the Public tab (#21) and the test panel.
function GK.PublicStatus()
    return { on = Active(), switch = GK.db ~= nil and GK.db.publicBoard == true, channel = Name(), id = ChannelId(),
        joined = state.joined, off = state.off, offBy = state.offBy, gaveUp = state.gaveUp, moves = state.moves,
        waiting = #queue, senders = senderCount, stats = stats }
end

LIB.On("PLAYER_LOGIN", function()
    C_Timer.After(JOIN_AFTER, function()
        if Active() then Join() end
    end)
end)
