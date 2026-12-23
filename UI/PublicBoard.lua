-- Grudgekeeper - the public board's pages (#21, part of #13): its rows on the Kill orders page (the Public view, while
-- the board is on) and a public order's card on the right page; and the Leaderboard tab's Public view, with a card for a
-- stranger's row. What is on the board is PublicOrders.lua's and PublicScores.lua's; this file only shows it, and hands
-- the cards' buttons to them. The rules are numbered in docs/public-board-rules.md.
-- Nothing here pops up (rule 1.6): a stranger's order is a row, never a letter, toast, sound or chat line. Where a
-- target is shows only for an order's target: the zone it struck in (rule 2.10), and where a player on our side saw it,
-- from where they stood (rule 7.6).
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")

local WHY = { c = "Camping", g = "Ganking", k = "Killed me" }
-- the race as a player reads it, from the client's file token the order carries
local RACE = { NightElf = "Night Elf", Scourge = "Undead", BloodElf = "Blood Elf" }
local SHOW_CLAIMED = 24 * 3600          -- a claimed order stays in the list this long, for who put gold on it

local function Me() return LIB.Me() end

local function Backers(o)
    local n = 0
    for _ in pairs(o.pot or {}) do n = n + 1 end
    return n
end

local function Left(o)
    local s = (o.expires or 0) - time()
    if s < 3600 then return ("%dm left"):format(math.max(1, math.floor(s / 60))) end
    if s < 2 * GK.DAY then return ("%dh left"):format(math.floor(s / 3600)) end
    return ("%dd left"):format(math.floor(s / GK.DAY))      -- an order runs a week since #71: "6d left", not "143h left"
end

--- When an order went up, by its expiry: an order runs PUBLIC_LASTS from its post (PublicOrders.lua).
local function Posted(o)
    return (o.expires or time()) - (GK.PUBLIC_LASTS or 0)
end

local function FirstName(key)
    local s = GK.Show(key)
    return s:match("^[^ ]+") or s                   -- not %S: see GK.SameName
end

--- Words in the page's red (GK.BLOOD), for a claimer far under the target (rule 3.6).
local function Red(s)
    local c = GK.BLOOD or { 0.47, 0.06, 0.04 }
    local function B(v) return math.floor(v * 255 + 0.5) end
    return ("|cff%02x%02x%02x%s|r"):format(B(c[1]), B(c[2]), B(c[3]), s)
end

--- Shown on the board: not hidden (rule 5.5) nor on a player whose orders you hid (rule 5.7, but your own), open, or
--- claimed within the day.
local function Listed(o, now)
    if GK.PublicHidden and GK.PublicHidden(o.poster) then return false end
    if o.poster ~= Me() and GK.PublicHiddenOn and GK.PublicHiddenOn(o.n) then return false end
    if o.state == "o" then return (o.expires or 0) > now end
    return (o.state == "c" or o.state == "p") and now - (o.closedAt or now) < SHOW_CLAIMED
end

local function Find(poster, id)
    for _, o in ipairs(GK.PublicOrders and GK.PublicOrders() or {}) do
        if o.poster == poster and o.id == id then return o end
    end
    return nil
end

--- The target as the poster's sheet takes it (Post.lua): { key, c, rf, sx, l }.
local function Target(o)
    return { key = o.n, c = o.c, rf = o.rf, sx = o.sx, l = o.l }
end

-- ---------------------------------------------------------------------------
-- The rows
-- ---------------------------------------------------------------------------
--- The Public view of Kill orders: the open orders on our side's board, the biggest pot first, then those claimed in
--- the last day. Each says who posted it, and where and how long ago its target struck; the pot on the right.
function GK.PublicItems()
    if not (GK.PublicActive and GK.PublicActive()) then
        return {}, "The public board is off. Turn it on in Settings, Public board."
    end
    local now, me = time(), Me()
    local open, claimed = {}, {}
    for _, o in ipairs(GK.PublicOrders()) do
        if Listed(o, now) then
            local list = o.state == "o" and open or claimed
            list[#list + 1] = o
        end
    end
    -- as the guild's page has them (Window.lua, OrderItems): those with gold first, the biggest first; then those with
    -- none, the newest first ("public viser ikke gold icons osv slik som guild", the owner, 2026-12-02)
    -- Newest in Kill orders' sort box (Window.lua, GK.PageSort): by when it went up alone, the latest to expire, and
    -- no line over those with no gold
    local newest = GK.PageSort ~= nil and GK.PageSort("Kill orders") == "newest"
    table.sort(open, function(a, b)
        local pa, pb = GK.PublicPot(a), GK.PublicPot(b)
        if pa ~= pb and not newest then return pa > pb end
        return (a.expires or 0) > (b.expires or 0)
    end)
    table.sort(claimed, function(a, b) return (a.closedAt or 0) > (b.closedAt or 0) end)
    local items = {}
    -- a row as the guild's (Window.lua, OrderRow): what they are after the name, the pot in the game's coins on the
    -- right, and an open order's line says where and how long ago its target struck
    local function Row(o)
        local pot = GK.PublicPot(o)
        local by = "by " .. (o.poster == me and "you" or GK.Show(o.poster))
        local sub
        if o.state ~= "o" then
            -- a claimer far under the target in red (rule 3.6); why, on the card
            local hunter = o.hunter == me and "you" or GK.Show(o.hunter or "?")
            if GK.PublicClaimGap and GK.PublicClaimGap(o) then hunter = Red(hunter) end
            sub = ("%s - claimed by %s"):format(by, hunter)
        else
            -- where and how long ago the target struck, or when it went up for an order that doesn't say (rule 2.10;
            -- "litt tydeligere hvor lenge siden", the owner, 2026-12-14): the backers and how long it runs are on its card.
            -- Where someone saw them since takes its place, as the guild's row says it (rule 7.6): what a hunter needs,
            -- and newer than any deed an order was posted for. The deed stays on the card.
            local bits = { by }
            local seen = o.seen
            if type(seen) == "table" and seen.t then
                local when = (GK.AgoShort or GK.Ago)(seen.t)
                bits[#bits + 1] = ("seen in %s, %s"):format(GK.PublicMapName(seen.m) or "the world",
                    when == "now" and "just now" or when)
            else
                local place = GK.PublicPlace and GK.PublicPlace(o)
                if place then bits[#bits + 1] = place end
                bits[#bits + 1] = (GK.AgoShort or GK.Ago)(o.at or Posted(o))
            end
            sub = table.concat(bits, " - ")
        end
        local what = GK.Describe(o.l, o.c, o.rf and (RACE[o.rf] or o.rf) or nil):gsub("^Level ", "")
        local poster, id = o.poster, o.id
        local it = { key = "pb:" .. poster .. "#" .. id, name = GK.Show(o.n), class = o.c,
            face = { key = o.n, c = o.c, rf = o.rf, sx = o.sx }, sub = sub, desc = what ~= "" and what or nil,
            right = pot > 0 and GK.Coins(pot) or "", ts = o.heard,
            own = (o.poster == me or (o.pot and o.pot[me] ~= nil) or o.hunter == me) or nil,
            select = { kind = "card", key = o.n, make = function() return GK.PublicCard(poster, id) end } }
        items[#items + 1] = it
    end
    local gold = 0
    for _, o in ipairs(open) do
        Row(o)
        if GK.PublicPot(o) > 0 then gold = gold + 1
        elseif not newest and gold > 0 and gold == #items - 1 then items[#items].rule = true end    -- the first with none, under a line
    end
    for i, o in ipairs(claimed) do
        Row(o)
        if i == 1 and #open > 0 then items[#items].rule = true end
    end
    return items, "No public kill orders yet. Post one with Post a kill order, and pick Public."
end

--- Yours on the public board, for Kill orders' Mine (rule 7.4: "Mine tags its public rows"): the Public view's rows you
--- posted, put gold on or claimed, each line led by PUBLIC. Mine is the one view with the guild's and the public
--- board's together, so it has no tag of its own (Window.lua, PageTag). Nothing while the board is off.
function GK.PublicMineItems()
    local out = {}
    for _, it in ipairs((GK.PublicItems())) do
        if it.own then
            it.sub, it.rule = "PUBLIC - " .. it.sub, nil
            out[#out + 1] = it
        end
    end
    return out
end

-- ---------------------------------------------------------------------------
-- The card
-- ---------------------------------------------------------------------------
--- A short "39h", "25m" for a tile: how long until, or since, a time.
local function Span(s)
    s = math.max(0, s)
    if s < 3600 then return ("%dm"):format(math.max(1, math.floor(s / 60))) end
    if s < 2 * GK.DAY then return ("%dh"):format(math.floor(s / 3600)) end
    return ("%dd"):format(math.floor(s / GK.DAY))
end

--- A public order as the guild's kill order is drawn on the ledger's page (Profile.lua, GK.PosterCard's rich): the
--- kicker, three numbers in tiles, then the order and the pot in sections of their own. The plain card (lines) said it
--- in rows of label and value, and read flat beside the guild's poster: "litt kjedelig design foreløpig" (the owner,
--- 2026-12-01). The tiles: the bounty; how long it runs, or since its claim; and on someone else's order how its
--- poster has paid out this past week (rule 4.7), on ours how many backed it.
local function RichOrder(o, mine, d, facts)
    local now, me = time(), Me()
    local pot, n = GK.PublicPot(o), Backers(o)
    local givers = n + ((o.reward or 0) > 0 and 1 or 0)
    local claimed = o.state == "c" or o.state == "p"
    local rich = { head = d.name, info = d.info, seal = "mark", tiles = {}, sections = {} }
    rich.kicker = mine and "Your public order" or "Public order"
    if claimed then
        rich.kicker = o.state == "p" and "Paid" or "Claimed"
        rich.sub = "Claimed by " .. (o.hunter == me and "you" or GK.Show(o.hunter or "?"))
    elseif o.state == "x" then
        rich.kicker = "Withdrawn"
    elseif o.state == "e" then
        rich.kicker = "Ran out"
    end
    rich.tiles[1] = { pot > 0 and GK.Coins(pot) or "None", "Bounty",
        givers > 0 and ("from %d player%s"):format(givers, givers == 1 and "" or "s") or "no gold on it" }
    if claimed then
        rich.tiles[2] = { Span(now - (o.claim and o.claim.t or o.closedAt or now)), "Claimed", "ago" }
    elseif o.state == "o" then
        rich.tiles[2] = { Span((o.expires or now) - now), "Runs out", "left" }
    else
        rich.tiles[2] = { "-", "Runs out", "closed" }
    end
    if mine then
        rich.tiles[3] = { tostring(n), n == 1 and "Backer" or "Backers", "put gold on it" }
    else
        local paid, all = 0, 0
        if GK.PublicPosterRecord then paid, all = GK.PublicPosterRecord(o.poster) end
        rich.tiles[3] = all > 0 and { ("%d/%d"):format(paid, all), "Paid out", "this past week" }
            or { "-", "Paid out", "no claims yet" }
    end
    -- the order: the plain card's own facts (GK.PublicCard), without what the tiles and the pot say
    rich.sections[1] = { head = "The order", kind = "facts", rows = facts }
    -- the pot: the poster's reward, then each pledge, the most first; who disputed the claim says "refused" (rule 4.6)
    local rows = {}
    local disputes = o.disputes or {}
    if (o.reward or 0) > 0 then
        rows[1] = { GK.Coins(o.reward), mine and "You" or GK.Show(o.poster),
            disputes[o.poster] and "posted it, refused" or "posted it" }
    end
    local pledges = {}
    for who, p in pairs(o.pot or {}) do pledges[#pledges + 1] = { who = who, c = p.c or 0 } end
    table.sort(pledges, function(a, b)
        if a.c ~= b.c then return a.c > b.c end
        return a.who < b.who
    end)
    for _, p in ipairs(pledges) do
        rows[#rows + 1] = { GK.Coins(p.c), p.who == me and "You" or GK.Show(p.who), disputes[p.who] and "refused" or nil }
    end
    if #rows > 1 then rich.sections[2] = { head = "The pot", kind = "facts", rows = rows } end
    return rich
end

--- A public order's card: whose it is, why, the pot and who is in it, how long it runs, and a claim. Buttons: on yours,
--- Withdraw before a claim; on someone else's, your pledge and Hide. nil when the order is gone.
function GK.PublicCard(poster, id)
    local o = Find(poster, id)
    if not o then return nil end
    local me = Me()
    local mine = o.poster == me
    local d = { key = o.n, c = o.c, rf = o.rf, sx = o.sx, seal = "mark", lines = {}, buttons = {},
        title = mine and "YOUR ORDER - PUBLIC" or "WANTED - PUBLIC",
        name = GK.Show(o.n), info = GK.Describe(o.l, o.c, o.rf and (RACE[o.rf] or o.rf) or nil) }
    local lines = d.lines
    -- each fact a plain line ("Label: value", or a sentence), and those of the order itself a row of the rich card's
    -- "The order" too (RichOrder): the bounty, the pot, how long and the poster's record are its tiles and pot there
    local facts = {}
    local function Say(label, value, ownRow)
        lines[#lines + 1] = label and (label .. ": " .. value) or value
        if ownRow ~= false then facts[#facts + 1] = { label, value } end
    end
    if mine then
        Say("Posted by", "you")
    else
        Say("Posted by", GK.Show(o.poster) .. (LIB.KnownGuildie(o.poster) and "" or ", not in your guild"))
        -- how they have paid out lately, as this client heard it (rule 4.7)
        local paid, claimed = 0, 0
        if GK.PublicPosterRecord then paid, claimed = GK.PublicPosterRecord(o.poster) end
        Say("Paid out", claimed > 0 and ("%d of %d claims this past week"):format(paid, claimed)
            or "no claims this past week", false)
        -- and how often they refused to pay, as anyone with gold on an order (rule 4.6): a count of all they owed
        local owed, refused = 0, 0
        if GK.PublicPayerRecord then owed, refused = GK.PublicPayerRecord(o.poster) end
        if refused > 0 then Say("Refused", ("to pay %d of %d this past week"):format(refused, owed)) end
    end
    if o.why and WHY[o.why] then Say("Why", WHY[o.why]) end
    if o.note then Say("Note", o.note) end              -- the poster's words, slurs hidden (rule 2.11)
    -- where and when the target struck, as its poster's client saw it, and when the order went up (rule 2.10)
    local place = GK.PublicPlace and GK.PublicPlace(o)
    if place then Say("Where", place) end
    if o.at then Say("When", GK.Ago(o.at)) end
    Say("Posted", GK.Ago(Posted(o)))
    -- where someone on our side saw them last, from where they stood (rule 7.6)
    local seen = o.seen
    if type(seen) == "table" and seen.t then
        Say("Last seen", ("%s, %s, by %s"):format(GK.PublicMapName(seen.m) or "the world", GK.Ago(seen.t),
            seen.by == me and "you" or GK.Show(seen.by or "?")))
    end
    local pot, n = GK.PublicPot(o), Backers(o)
    local givers = n + ((o.reward or 0) > 0 and 1 or 0)
    Say("Bounty", (pot > 0 and GK.MoneyText(pot) or "none")
        .. (n > 0 and (" from %d %s"):format(givers, givers == 1 and "player" or "players") or ""), false)
    for who, p in pairs(o.pot or {}) do
        if who ~= me then Say("Pledge", ("%s, %s"):format(GK.Show(who), GK.MoneyText(p.c or 0)), false) end
    end
    local yours = o.pot and o.pot[me]
    if yours then Say("Your pledge", GK.MoneyText(yours.c or 0), false) end
    if o.state == "o" then
        Say("Runs out", Left(o), false)
    elseif o.state == "c" or o.state == "p" then
        -- a claim is someone's word (rule 3.2); whether it is worth gold each payer decides (rule 4.1)
        local who = o.hunter == me and "You" or GK.Show(o.hunter or "?")
        Say("Claim", ("%s %s, %s"):format(who, o.hunter == me and "killed them" or "says they killed them",
            GK.Ago(o.claim and o.claim.t or o.closedAt)))
        -- far under the target (rule 3.6, choice 14): in red, with the reason right there, and never taken as proof
        -- ("the claimer's level, the target's level, the gap, and where each level came from", Daniel, 2026-12-01)
        local gap, hl, tl
        if GK.PublicClaimGap then gap, hl, tl = GK.PublicClaimGap(o) end
        -- as a sentence: "the red line should read like a normal sentence, for example 'Kari is 40 levels below the
        -- target (20 against 60).'" (Daniel, 2026-12-01)
        if gap then
            Say("Level", Red(("%s %d levels below the target (%d against %d).")
                :format(o.hunter == me and "You are" or (GK.Show(o.hunter) .. " is"), gap, hl, tl)))
        end
        if o.claim and o.claim.heard == false then
            Say(nil, "Their claim was not heard here: the poster's order names them.")
        end
        -- the claimer's claims this past week, and how many were disputed (rule 4.6): one dispute in twenty is not
        -- one in two ("Claims: 20, disputed 1", the owner's yes to both sides as counts, 2026-12-01)
        local claims, disputed = 0, 0
        if GK.PublicHunterRecord and o.hunter then claims, disputed = GK.PublicHunterRecord(o.hunter) end
        if claims > 0 and o.hunter ~= me then
            Say("Claimer", ("%s, %d claim%s this past week, %s"):format(FirstName(o.hunter), claims, claims == 1 and "" or "s",
                disputed > 0 and (disputed .. " disputed") or "none disputed"))
        end
        -- the hunter's word that the poster never paid (rule 4.7, Daniel's review on #47, point 3): it counts on the
        -- poster's record whatever the poster marked
        if o.notPaid and o.hunter == me then
            Say(nil, ("You said you were not paid: it counts on %s's record until you take it back.")
                :format(FirstName(o.poster)))
        elseif o.notPaid then
            Say(nil, ("%s says they were not paid."):format(GK.Show(o.hunter)))
        end
    end
    -- what we owe on the claim, and our answer to it (rules 4.1-4.5)
    local d0 = o.owed
    if d0 then
        if d0.paid and d0.by == "m" then
            -- marked by hand, no gold seen going (rule 4.4, 1.17.2): it still stops posting and adding gold
            Say("You owe", ("%s to %s. You marked it paid, but this character never sent them gold. Mail or trade it, or "
                .. "say you won't pay.")
                :format(GK.MoneyText(d0.share), GK.Show(d0.to)))
        elseif d0.paid then
            Say("You paid", ("%s to %s"):format(GK.MoneyText(d0.share), GK.Show(d0.to)))
        elseif d0.refused then
            -- said on the board since 2026-12-01, and counted on both (rule 4.6); paying after takes it back
            Say(nil, ("You said you won't pay: it shows on you and on %s. Paying after takes it back.")
                :format(FirstName(d0.to)))
        else
            Say("You owe", ("%s to %s, if you believe them. Mail or trade it and it is marked paid.")
                :format(GK.MoneyText(d0.share), GK.Show(d0.to)))
        end
    end
    if o.state == "x" and o.lostTo then
        -- ours went up just after theirs, and one player has one order (rule 2.6)
        Say("Withdrawn", ("%s posted one on them first"):format(GK.Show(o.lostTo)))
    elseif o.state == "x" then
        Say(nil, "Withdrawn", false)
    elseif o.state == "e" then
        Say(nil, "Ran out", false)
    end
    d.rich = RichOrder(o, mine, d, facts)
    if d0 and not d0.paid and not d0.refused then
        d.buttons[1] = { "Mark as paid", function() GK.PublicPaid(o) end }
        d.buttons[2] = { "I won't pay", function() GK.PublicRefuse(o) end }
    elseif d0 and d0.paid and d0.by == "m" then
        -- marked by hand and no gold seen: still yours to refuse (GK.PublicRefuse; a player on CurseForge, 2026-12-14)
        d.buttons[1] = { "I won't pay", function() GK.PublicRefuse(o) end }
    elseif GK.PublicCanSayNotPaid and GK.PublicCanSayNotPaid(o) then
        -- our own claim, a day on (rule 4.7): say the poster never paid, or take it back once they do
        d.buttons[1] = { o.notPaid and "I was paid" or "I was not paid", function() GK.PublicNotPaid(o, not o.notPaid) end }
    elseif o.state == "o" then
        if mine then
            d.buttons[1] = { "Withdraw", function() GK.PublicWithdraw(o.id) end }
        else
            d.buttons[1] = { yours and "Change your pledge" or "Put gold on it", function()
                if GK.OpenPublicPost then GK.OpenPublicPost(Target(o)) end
            end }
            d.buttons[2] = { "Hide " .. FirstName(o.poster), function() GK.PublicHide(o.poster, true, "you") end }
            -- every order on the target, whoever posts it, for you alone (rule 5.7); "Hide orders on <name>" ran past a
            -- button's 140 for most names
            d.buttons[3] = { "Hide this target", function() GK.PublicHideOrdersOn(o.n) end }
        end
    end
    return d
end

--- Open the ledger on a public order's card (a claim's letter): on its row where the page has it, else pinned over it.
function GK.OpenPublicOrder(poster, id)
    if not Find(poster, id) then return end
    GK.ShowInLedger({ kind = "card", key = Find(poster, id).n, make = function() return GK.PublicCard(poster, id) end })
end

--- The open public order on a target that is someone else's: what the poster's sheet adds to (Post.lua).
function GK.PublicPotOn(key)
    local me = Me()
    for _, o in ipairs(GK.PublicOrdersOn and GK.PublicOrdersOn(key) or {}) do
        if o.poster ~= me then return o end
    end
    return nil
end

--- Our own open public order on a target, or nil.
function GK.PublicMineOn(key)
    local me = Me()
    for _, o in ipairs(GK.PublicOrdersOn and GK.PublicOrdersOn(key) or {}) do
        if o.poster == me then return o end
    end
    return nil
end

-- ---------------------------------------------------------------------------
-- The public leaderboard (Core/PublicScores.lua): the Leaderboard tab's Public view
-- ---------------------------------------------------------------------------
--- The Public view of Leaderboard: this week's rows on our side's board, the top 100 and you at your own place under them
--- if you are further down (the guild board's way, Window.lua's BoardItems). Your row and a guildie's open their record;
--- a stranger's opens a card of what they said, with Hide.
function GK.PublicBoardItems()
    if not (GK.PublicActive and GK.PublicActive()) then
        return {}, "The public board is off. Turn it on in Settings, Public board."
    end
    local items, max = {}, GK.BOARD_MAX or 100      -- the guild board's (Window.lua, #66)
    for i, r in ipairs(GK.PublicScores and GK.PublicScores() or {}) do
        if i <= max or r.me then
            local who = r.who
            local known = r.me or LIB.KnownGuildie(who)
            -- the level, and when they last said it, short: the class is on the icon, and "Level 56 Mage - 1 h ago" ran
            -- under the K column ("ikonet viser iaf class så trenger ikke skrive det to ganger", the owner, 2026-12-02)
            local sub = GK.Describe(r.l)
            if not r.me and r.t then sub = (sub ~= "" and (sub .. " - ") or "") .. (GK.AgoShort or GK.Ago)(r.t) end
            items[#items + 1] = { key = "pl:" .. who, rank = i, seal = i <= 3 and r.p > 0, name = GK.Show(who),
                class = r.c, sub = sub, face = { key = who, c = r.c }, c1 = tostring(r.k), c2 = tostring(r.d),
                c3 = tostring(r.a), right = tostring(r.p), mine = r.me,
                select = known and { kind = "record", key = who, public = true }      -- its place here (Profile.lua)
                    or { kind = "card", key = who, make = function() return GK.PublicScoreCard(who) end } }
        end
    end
    return items, "No one on the public board has said a score this week yet."
end

--- A stranger's row on the public leaderboard, as a card: what they said this week and when, that it is their own
--- word, and Hide. nil when the row is gone.
function GK.PublicScoreCard(who)
    local r = GK.PublicScore and GK.PublicScore(who)
    if not r or r.me then return nil end
    local d = { key = who, c = r.c, title = "THIS WEEK - PUBLIC", name = GK.Show(who), info = GK.Describe(r.l, r.c),
        lines = {}, buttons = {} }
    local lines = d.lines
    lines[#lines + 1] = ("Points: %d"):format(r.p)
    lines[#lines + 1] = ("Kills: %d"):format(r.k)
    lines[#lines + 1] = ("Assists: %d"):format(r.a)
    lines[#lines + 1] = ("Deaths: %d"):format(r.d)
    if r.t then lines[#lines + 1] = "Said: " .. GK.Ago(r.t) end
    -- rule 6.2: for fun; what is checked is only whether it could be true (rule 6.4, PublicScores.lua)
    lines[#lines + 1] = "Just for fun. Scores are self-reported."
    -- drawn as a guildie's record is on the ledger (Profile.lua): their place over the name, three numbers in tiles,
    -- the rest under them ("litt kjedelig design", the owner, 2026-12-01)
    local rank
    for i, row in ipairs(GK.PublicScores and GK.PublicScores() or {}) do
        if row.who == who then
            rank = i
            break
        end
    end
    local said = { { "Assists", tostring(r.a) } }
    if r.t then said[#said + 1] = { "Said", GK.Ago(r.t) } end
    -- on the public board this past week, as we heard it (rule 4.6): their claims and how many were disputed, and what
    -- they owed and how much of it they refused, each only where there is any
    local claims, disputed = 0, 0
    if GK.PublicHunterRecord then claims, disputed = GK.PublicHunterRecord(who) end
    if claims > 0 then said[#said + 1] = { "Claims", ("%d, %d disputed"):format(claims, disputed) } end
    local owed, refused = 0, 0
    if GK.PublicPayerRecord then owed, refused = GK.PublicPayerRecord(who) end
    if owed > 0 then said[#said + 1] = { "Refused to pay", ("%d of %d owed"):format(refused, owed) } end
    said[#said + 1] = { nil, "Just for fun. Scores are self-reported." }
    d.rich = { head = d.name, info = d.info, kicker = rank and ("#%d this week - public"):format(rank) or "Public",
        tiles = { { tostring(r.p), "Points", "this week" }, { tostring(r.k), "Kills", "this week" },
            { tostring(r.d), "Deaths", "this week" } },
        sections = { { head = "This week", kind = "facts", rows = said } } }
    d.buttons[1] = { "Hide " .. FirstName(who), function() GK.PublicHide(who, true, "you") end }
    return d
end

-- ---------------------------------------------------------------------------
-- Hidden players: the small window Settings' Public page opens
-- ---------------------------------------------------------------------------
-- "gjør listen til et nytt vindu. en knapp som er "manage hidden players" elns som åpner et lite vindu med liste som man
-- kan legge til og fjerne folk fra listen" (the owner, 2026-12-03). The players you hid (rule 5.5) and the players whose
-- orders you hid (rule 5.7), the one hidden last first, a page of them at a time, each with Unhide; and a name typed over
-- them is hidden from here too, as Hide on their card would. The picker's frame, box and buttons (Pick.lua). In a block:
-- its own names.
do
    local W, H = 360, 406
    local ROWS, ROW_H, ROWS_TOP = 8, 32, 88
    local INK, FADED = GK.INK, GK.FADED
    local frame
    local offset = 0                    -- the list's rows above the first shown

    local function Ink(fs, colour, size) GK.Ink(fs, colour, GK.TEXT_FONT, size) end

    -- Why each one is hidden (Public.lua's WHY), in a line under the name (#77): "vi vet ikke hvordan han dukket opp
    -- der" (the owner, 2026-12-07), of a player hidden by the level check that nobody had hidden by hand. One hidden
    -- before the reasons were kept has no line.
    local WHY_SAYS = {
        you = "You hid them",
        lower = "Said a lower level than before",
        fast = "Gained levels faster than anyone can",
        seen = "Level didn't match their character",
        PASSWORD_CHANGED = "Locked the board's channel",
        PLAYER_KICKED = "Kicked you from the board's channel",
        PLAYER_BANNED = "Banned you from the board's channel",
        UNSET_VOICE = "Muted you in the board's channel",
    }

    --- A typed name as Hide would take it: nil for what is no name (GK.TypedName), for you, and for one hidden already.
    local function Addable(text)
        local key = GK.TypedName and GK.TypedName(text)
        if not key or key == Me() or GK.PublicHidden(key) then return nil end
        return key
    end

    local function Fill()
        local f = frame
        local list = GK.PublicHiddenList()
        -- one unhidden off the last page: the page before it
        offset = math.max(0, math.min(offset, (math.ceil(#list / ROWS) - 1) * ROWS))
        for i, row in ipairs(f.rows) do
            local h = list[offset + i]
            row:SetShown(h ~= nil)
            row.who, row.on = h and h.who or nil, h and h.on or nil
            if h then
                row.name:SetText(h.on and ("Orders on " .. GK.Show(h.who)) or GK.Show(h.who))
                row.when:SetText(h.t > 0 and GK.Ago and ("Hidden " .. GK.Ago(h.t)) or "")
                row.why:SetText(WHY_SAYS[h.why] or "")
            end
        end
        f.none:SetShown(#list == 0)
        local paged = #list > ROWS
        f.where:SetShown(paged)
        f.prev:SetShown(paged)
        f.next:SetShown(paged)
        if paged then
            f.where:SetText(("%d-%d of %d"):format(offset + 1, math.min(offset + ROWS, #list), #list))
            f.prev:SetEnabled(offset > 0)
            f.next:SetEnabled(offset + ROWS < #list)
        end
        f.hide:SetEnabled(Addable(f.box:GetText()) ~= nil)
    end

    local function Add()
        local key = Addable(frame.box:GetText())
        if not key then return end
        GK.PublicHide(key, true, "you")
        frame.box:SetText("")
        offset = 0                      -- where the one just hidden stands: first
        GK.Changed()
        Fill()
    end

    local function Build()
        local f = GK.MakeFrameSheet("GrudgekeeperHiddenPlayers", W, H, "Hidden players")
        f.help = f:CreateFontString(nil, "ARTWORK")
        Ink(f.help, FADED, 11)
        f.help:SetPoint("TOPLEFT", 20, -34)
        f.help:SetWidth(W - 40)
        f.help:SetJustifyH("LEFT")
        f.help:SetText("You don't see their public orders or their score.")
        f.box = GK.FrameBox(f, W - 48 - 92, 40, "First name and surname")
        f.box:SetPoint("TOPLEFT", 26, -56)
        f.box:HookScript("OnTextChanged", function() f.hide:SetEnabled(Addable(f.box:GetText()) ~= nil) end)
        f.box:SetScript("OnEnterPressed", Add)
        f.box:SetScript("OnEscapePressed", function() f:Hide() end)
        f.hide = GK.FrameButton(f, "Hide", 84, Add)
        f.hide:SetPoint("TOPRIGHT", -20, -55)
        f.rows = {}
        for i = 1, ROWS do
            local row = CreateFrame("Frame", nil, f)
            row:SetSize(W - 48, ROW_H)
            row:SetPoint("TOPLEFT", 24, -(ROWS_TOP + (i - 1) * ROW_H))
            if i % 2 == 1 then
                local stripe = row:CreateTexture(nil, "BACKGROUND")
                stripe:SetAllPoints()
                GK.Paint(stripe, "blood", 0.07)
            end
            row.name = row:CreateFontString(nil, "ARTWORK")
            Ink(row.name, INK, 12)
            row.name:SetPoint("TOPLEFT", 4, -3)
            row.name:SetWidth(150)
            row.name:SetJustifyH("LEFT")
            row.name:SetWordWrap(false)
            row.when = row:CreateFontString(nil, "ARTWORK")
            Ink(row.when, FADED, 10)
            row.when:SetPoint("TOPLEFT", 158, -5)
            row.when:SetWidth(96)
            row.when:SetJustifyH("LEFT")
            row.when:SetWordWrap(false)
            -- why, under the name, as far as Unhide
            row.why = row:CreateFontString(nil, "ARTWORK")
            Ink(row.why, FADED, 10)
            row.why:SetPoint("TOPLEFT", 4, -18)
            row.why:SetWidth(W - 48 - 72 - 8)
            row.why:SetJustifyH("LEFT")
            row.why:SetWordWrap(false)
            -- a hidden target (on: "Hide this target" on a public order's card) comes back by its own Unhide
            row.unhide = GK.FrameButton(row, "Unhide", 72, function()
                if row.on then GK.PublicHideOrdersOn(row.who, false) else GK.PublicHide(row.who, false) end
                GK.Changed()
                Fill()
            end)
            row.unhide:SetPoint("RIGHT", 0, 0)
            f.rows[i] = row
        end
        f.none = f:CreateFontString(nil, "ARTWORK")
        Ink(f.none, FADED, 11)
        f.none:SetPoint("TOPLEFT", 26, -(ROWS_TOP + 8))
        f.none:SetWidth(W - 52)
        f.none:SetJustifyH("LEFT")
        f.none:SetSpacing(3)
        f.none:SetText("Nobody hidden. Write a name above, or click Hide on a public order or leaderboard card.")
        f.where = f:CreateFontString(nil, "ARTWORK")
        Ink(f.where, FADED, 10)
        f.where:SetPoint("TOPRIGHT", -24, -(ROWS_TOP + ROWS * ROW_H + 4))
        f.prev = GK.FrameButton(f, "Previous", 80, function()
            offset = offset - ROWS
            Fill()
        end)
        f.prev:SetPoint("BOTTOMLEFT", 16, 14)
        f.next = GK.FrameButton(f, "Next", 80, function()
            offset = offset + ROWS
            Fill()
        end)
        f.next:SetPoint("LEFT", f.prev, "RIGHT", 6, 0)
        f.close = GK.FrameButton(f, CLOSE or "Close", 96, function() f:Hide() end)
        f.close:SetPoint("BOTTOMRIGHT", -16, 14)
        f:EnableMouseWheel(true)
        f:SetScript("OnMouseWheel", function(_, delta)
            offset = math.max(0, offset - delta * ROWS)
            Fill()
        end)
        frame = f
        -- hidden or shown again from a card while it is open
        LIB.Listen("GRUDGEKEEPER_CHANGED", function() if f:IsShown() then Fill() end end)
    end

    --- Open the hidden players' window (Settings, Public: Manage hidden players), on its first page.
    function GK.OpenHiddenPlayers()
        if not frame then Build() end
        offset = 0
        frame.box:SetText("")
        Fill()
        GK.PlaceSheet(frame)
        frame:Show()
        frame:Raise()
    end
end

-- ---------------------------------------------------------------------------
-- The rules
-- ---------------------------------------------------------------------------
-- What a player can and can't do on the board, and so why a post or a pledge is refused, in one sheet: Rules on Kill
-- orders > Public, Leaderboard > Public and Settings > Public board. "ikke ting som gjør at folk kan ville prøve å
-- jukse men info så de kan vite hvorfor de ikke kan legge ut en order osv" (the owner, 2026-12-05): no rate limit,
-- claim cap or check a cheat could aim at. The numbers are PublicOrders.lua's own (GK.PUBLIC_RULES).
local function Gold(copper) return ("%d gold"):format(math.floor(copper / 10000)) end
local function Hours(s) return ("%d hours"):format(math.floor(s / 3600)) end
local function Days(s) return ("%d days"):format(math.floor(s / GK.DAY)) end
--- How long, as the Rules sheet and the Post window say it: "24 hours", "7 days".
function GK.PublicLength(s) return s >= 2 * GK.DAY and Days(s) or Hours(s) end

--- The rules as the notes' window draws a version's parts: { { head, { { lead, text }, ... } }, ... }.
function GK.PublicRulesParts()
    local R = GK.PUBLIC_RULES
    return {
        { "Posting", {
            { "Who can be a target", ("Players who killed you or a guildmate in the last %s."):format(Days(R.grudgeFor)) },
            { "Who can't", ("Guildmates, friends, players on your faction, and anyone more than %d levels below you.")
                :format(R.levels) },
            { "One order per target", "If someone already has an order on them, add your gold to theirs instead." },
            { "How many", ("Up to %d orders at a time, and %d new ones a day."):format(R.open, R.perDay) },
            { "Reward", ("Up to %s. An order lasts %s."):format(Gold(R.reward), GK.PublicLength(R.lasts)) },
            { "After a claim", ("Nobody can post an order on that player for %s."):format(GK.PublicLength(R.pause)) },
        } },
        { "Adding gold", {
            { "Backing an order", ("Up to %s from each player, and up to %d players on one order.")
                :format(Gold(R.pledge), R.backers) },
        } },
        { "Claims and paying", {
            { "Claiming", "Land the killing blow on the target to claim the order." },
            { "Paying", "The poster and everyone who added gold pay the hunter by mail or trade. "
                .. "Grudgekeeper never sends gold for you." },
            { "Unpaid bounties", ("If you owe a bounty for %s and haven't paid or answered it, you can't post orders "
                .. "or add gold until you do. Paying means sending the gold by mail or trade from the character "
                .. "that owes it. Marking it as paid isn't enough."):format(Days(R.owedLock)) },
            { "Refusing to pay", ("If you refuse to pay more than half of your bounties in the last %s (at least %d), "
                .. "you can't post orders or add gold for a while."):format(Days(R.refuseFor), R.refuseMin) },
        } },
        { "Scores", {
            { "Self-reported", "Each player reports their own score. Grudgekeeper hides scores that can't be true." },
        } },
    }
end

--- Open the public board's rules in the notes' window (Letters.lua, GK.ShowNotes).
function GK.OpenPublicRules()
    if not (GK.ShowNotes and GK.PUBLIC_RULES) then return end
    return GK.ShowNotes("Public board rules", "How kill orders and scores work on the public board.",
        { "", GK.PublicRulesParts() })
end
