-- Grudgekeeper - paying a bounty. The game doesn't let an addon send mail or money by itself (SendMail
-- and a trade's money are restricted), so it does the two things it can:
--   at a mailbox, a card beside it lists what you owe, each with a button that fills the letter in - to
--   whom, what for, how much - and you press Send;
--   money you give someone you owe, by mail or in a trade, pays it, however the letter or the trade was
--   made: oldest first, and what falls short of a whole share counts toward it.
-- ("hvis du har en 'outstanding payment' burde det poppe opp noe når du åpner mailbox ... og så kan vi
-- registrere om det blir sendt penger til personen via mail eller trade", the owner, 2026-11-09.)
-- Whatever window the mailbox is in: TSM hides the game's own and sends with its own code, so the card stood for
-- MailFrame shown and a payment for Blizzard's Send, and with TSM neither came ("ta også hensyn til om noen bruker
-- TSM eller ellesmere UI osv", the owner, 2026-11-24). The mailbox is open from MAIL_SHOW to MAIL_CLOSED, and the
-- money is read where every window sends it: SetSendMailMoney, then SendMail. A skin (ElvUI, EllesmereUI) keeps the
-- game's window, and the card stands beside it.
local ADDON, GK = ...
local LIB = GK.Lib or LibStub("LibForever-1.0")      -- names by themselves (Core.lua, GK.Lib)

-- 24 wider since the button says what it fills in (Fill in mail, 2026-11-24): the words beside it keep their room
local W, ROW_H, ROWS_TOP, MAX_ROWS = 344, 44, 34, 5
local PAID_W, REFUSE_W = 54, 74   -- the row's right button: Paid for the guild's, Won't pay for a public bounty
local TEXT_W = W - 32 - 40 - 98 - PAID_W  -- the name and what for: the face (40) and Fill in mail (94 and a gap) left
local SEND_WINDOW = 60      -- seconds from Send to the game's word that the letter went
local TRADE_WINDOW = 10     -- seconds after a trade closes that our money may still change for it

local card
local preview       -- the test panel's debt (Debug.lua): the card shown at once, a mailbox or not, until it closes
local sending       -- { to, copper, at }: a letter with money in it, sent, until the game says it went
local mailMoney = 0 -- the money the next letter carries, as the game was last told it (SetSendMailMoney)
local mailOpen      -- the mailbox is open, in the game's window or another addon's (MAIL_SHOW to MAIL_CLOSED)
local frameHooked   -- the game's window: Update when it shows or hides (no field of ours on Blizzard's frame)
local trade         -- { who, before, give, get, closedAt }: the trade open now, or the one just closed
local hooked
-- Money coming to us (#18): what each letter with money held when the inbox was last read, by its place, for a take
-- that a post-hook reads after the game emptied it; and the last take, so one letter taken twice counts once.
local inbox = {}    -- [index] = { from, money }
local lastTake      -- { index, from, money, at }
local TAKE_AGAIN = 5        -- seconds in which a second take of the same letter is the same money

local function Ink(fs, colour, size) GK.Ink(fs, colour, GK.TEXT_FONT, size) end

-- The same player, written as a mail's To field or a trade has them and as we keep them: any case, with
-- or without a realm, a first name for a first name and surname (GK.SameName).
local function Same(a, b)
    return type(a) == "string" and type(b) == "string" and GK.SameName(GK.Lower(a), GK.Lower(b))
end

-- TSM doesn't hide the game's mail window: it keeps it shown and moves it far off the screen (LibTSMWoW Move.lua:
-- TOPLEFT at 100000, 100000). Shown, the card stood beside it - pushed into the screen's corner, as far as it could go
-- - and Fill in mail filled a letter nobody could see ("den burde feste seg til tsm vinduet og ikke bare langt oppe i
-- hjørnet", the owner, 2026-12-15).
--- The game's own window, shown and on the screen. Off it only where the game can say so: one not laid out yet is on it.
local function GameMailHere()
    if not (MailFrame and MailFrame:IsShown()) then return false end
    local left, bottom = MailFrame:GetLeft(), MailFrame:GetBottom()
    local right, top = UIParent:GetRight(), UIParent:GetTop()
    if not (left and bottom and right and top) then return true end
    local s, u = MailFrame:GetEffectiveScale() or 1, UIParent:GetEffectiveScale() or 1
    return left * s < right * u and bottom * s < top * u
end

--- TSM's mail window, while TSM says it shows one (TSM_API): the biggest of TSM's frames on UIParent that is shown. TSM
--- names none of them, and gives each its own __debug table (LibTSMUI Widgets.lua). nil without TSM, or a TSM that
--- does it otherwise: then the card stands where it stands with no window to go beside.
local function TsmMailWindow()
    if not (TSM_API and TSM_API.IsUIVisible) then return nil end
    local ok, shown = pcall(TSM_API.IsUIVisible, "MAILING")
    if not (ok and shown) then return nil end
    local best, most
    for _, f in ipairs({ UIParent:GetChildren() }) do
        if type(f) == "table" and type(rawget(f, "__debug")) == "table" and f:IsShown() then
            local area = (f:GetWidth() or 0) * (f:GetHeight() or 0)
            if not most or area > most then best, most = f, area end
        end
    end
    return best
end

--- When a debt began: a guild order's kill, or a public claim we heard.
local function OwedSince(e)
    if e.public then return e.o.owed and e.o.owed.t or 0 end
    return e.o.doneAt or 0
end

--- What we owe: the guild's bounties (GK.Owed) and the public board's claims (GK.PublicOwed), each { o, share, to },
--- the oldest first across both. Put one after the other, money given paid every guild debt before an older public one
--- (review of #47, 2026-12-05). Each list keeps its own order where two began in the same second.
local function AllOwed()
    local out = GK.Owed()
    if GK.PublicOwed then
        for _, e in ipairs(GK.PublicOwed()) do out[#out + 1] = e end
    end
    local place = {}
    for i, e in ipairs(out) do place[e] = i end
    table.sort(out, function(a, b)
        local ta, tb = OwedSince(a), OwedSince(b)
        if ta ~= tb then return ta < tb end
        return place[a] < place[b]
    end)
    return out
end

--- One debt paid: the guild's by its share (GK.PayShare), a public one on its order (GK.PublicPaid). how "s" only from
--- GK.GaveMoney, our gold seen going: the card's Paid button marks it by hand, which lifts no unpaid lock (rule 4.4).
local function Pay(e, how)
    if e.public then GK.PublicPaid(e.o, how) else GK.PayShare(e.o, e.to) end
end

--- Money we gave a player, by mail or in a trade: it pays what we owe them, oldest first. What falls
--- short of the next whole share is kept toward it (GK.char.credit), so two trades of half pay it. Any
--- money to someone we owe counts: a gift and a bounty look the same, and owing them, it is the bounty.
function GK.GaveMoney(to, copper)
    copper = math.floor(tonumber(copper) or 0)
    if type(to) ~= "string" or to == "" or copper <= 0 then return end
    local debts = {}
    for _, e in ipairs(AllOwed()) do
        if Same(e.to, to) then debts[#debts + 1] = e end
    end
    if #debts == 0 then return end
    local key = debts[1].to
    GK.char.credit = GK.char.credit or {}
    local have = (GK.char.credit[key] or 0) + copper
    local i = 1
    while debts[i] and have >= debts[i].share do
        local e = debts[i]
        have = have - e.share
        Pay(e, "s")
        -- Money handled for you: the one kind of news that goes in chat.
        print(("%s: bounty paid - %s to %s for %s."):format(GK.TAG, GK.MoneyText(e.share), GK.Show(key),
            GK.Show(e.o.n)))
        i = i + 1
    end
    if debts[i] and have > 0 then
        GK.char.credit[key] = have
        print(("%s: %s to %s counted - %s still owed for %s."):format(GK.TAG, GK.MoneyText(have), GK.Show(key),
            GK.MoneyText(debts[i].share - have), GK.Show(debts[i].o.n)))
    else
        GK.char.credit[key] = nil
    end
    GK.Changed()
end

-- ---------------------------------------------------------------------------
-- The card at the mailbox
-- ---------------------------------------------------------------------------
-- entry = { o = order, share = copper, to = hunter }: what I owe one hunter on it (GK.Owed).
--- The letter Fill in mail writes: to whom, its subject, its line and the gold - what is still owed on the share.
--- One function for the letter and its tooltip, so what is shown is what is written. The test panel's debt is to
--- nobody real: no name and no gold, so a Send can't pay a stranger - but the one to a player you named yourself
--- (/grudge owe, Debug.lua), which is written in full, so a real payment can be tried alone. And a line in the
--- letter ("kan ikke gjøre så de kan trykke 'pay bounty' når de er ved mail og legge til gold og han som skal motta og
--- melding?", the owner, 2026-11-22).
local function Letter(entry)
    local o = entry.o
    local test = GK.testMode and not o.testNamed
    local credit = GK.char.credit and GK.char.credit[entry.to] or 0
    return { to = test and "" or LIB.WhisperName(entry.to), subject = ("Bounty: %s"):format(GK.Show(o.n)),
        body = ("Your part of the %sbounty on %s. Thanks for the kill!"):format(entry.public and "public " or "",
            GK.Show(o.n)),
        copper = test and 0 or math.max(0, entry.share - credit) }
end

local function Fill(entry)
    if not GameMailHere() then return end   -- the game's own window, on the screen: the boxes it fills are its
    local l = Letter(entry)
    if MailFrameTab2 then MailFrameTab2:Click() end
    if SendMailNameEditBox then SendMailNameEditBox:SetText(l.to) end
    if SendMailSubjectEditBox then SendMailSubjectEditBox:SetText(l.subject) end
    if SendMailBodyEditBox then SendMailBodyEditBox:SetText(l.body) end       -- Blizzard's own box, as Reply fills it
    -- money, not C.O.D.: Blizzard's own radio, as a click on it would set it
    if SendMailRadioButton_OnClick then SendMailRadioButton_OnClick(1) end
    if MoneyInputFrame_SetCopper and SendMailMoney then MoneyInputFrame_SetCopper(SendMailMoney, l.copper) end
end

local function Row(i)
    local f = card
    local b = CreateFrame("Frame", nil, f)
    b:SetSize(W - 32, ROW_H)
    b:SetPoint("TOPLEFT", 16, -(ROWS_TOP + (i - 1) * ROW_H))
    b.face = GK.MakePortrait(b, 30)
    b.face.tex:SetPoint("CENTER", b, "LEFT", 18, 0)
    local text = TEXT_W
    b.name = b:CreateFontString(nil, "ARTWORK")
    Ink(b.name, GK.INK, 12)
    b.name:SetPoint("TOPLEFT", 40, -8)
    b.name:SetWidth(text)
    b.name:SetJustifyH("LEFT")
    b.name:SetWordWrap(false)
    b.what = b:CreateFontString(nil, "ARTWORK")
    Ink(b.what, GK.FADED, 10)
    b.what:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -3)
    b.what:SetWidth(text)
    b.what:SetJustifyH("LEFT")
    b.what:SetWordWrap(false)
    -- Paid for the guild's; Won't pay for a public one (Update), where a mark by hand pays nothing since 1.17.2 (rule
    -- 4.4) and only took the refusal away: "it's stuck on my mail every time I open it, asking me to pay it" (a player
    -- on CurseForge, 2026-12-14, who had clicked Paid on a claim they didn't believe; GK.PublicRefuse)
    b.paid = GK.FrameButton(b, "Paid", PAID_W, function()
        if not b.entry then return end
        if b.entry.public then GK.PublicRefuse(b.entry.o) else Pay(b.entry) end
    end)
    b.paid:SetPoint("RIGHT", 0, 0)
    b.paid:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if b.entry and b.entry.public then
            GameTooltip:AddLine("Won't pay")
            GameTooltip:AddLine(("Don't believe the claim? It leaves this card, and the dispute shows on you and on %s. "
                .. "Paying later takes it back."):format(GK.Show(b.entry.to)), 1, 1, 1, true)
        else
            GameTooltip:AddLine("Paid another way")
            GameTooltip:AddLine("Mark it paid. Money you mail or trade them is marked by itself.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    b.paid:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- what it fills in, in its name: "men det burde stå hva den skal 'fylle inn'?" (the owner, 2026-11-24)
    b.fill = GK.FrameButton(b, "Fill in mail", 94, function() if b.entry then Fill(b.entry) end end)
    b.fill:SetPoint("RIGHT", b.paid, "LEFT", -4, 0)
    b.fill:SetMotionScriptsWhileDisabled(true)
    -- the letter it will write, before it writes it ("jeg vil se hva den planlegger å skrive inn", the owner,
    -- 2026-11-24); where it waits for the game's own window, the same lines say what to send
    b.fill:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local live = self:IsEnabled()
        GameTooltip:AddLine(live and "Fill in mail" or "Fill in mail works in the game's own mail window")
        local l = b.entry and Letter(b.entry)
        if l then
            GameTooltip:AddDoubleLine("To", l.to ~= "" and l.to or "nobody: a test", 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddDoubleLine("Subject", l.subject, 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddDoubleLine("Gold", GK.Coins(l.copper), 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddLine(l.body, 0.8, 0.8, 0.8, true)
        end
        GameTooltip:AddLine(live and "You press Send." or "Mail it from the window you have open: it is marked paid when "
            .. "it goes.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b.fill:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.rows[i] = b
    return b
end

local function Build()
    card = GK.MakeFrameSheet("GrudgekeeperOwed", W, 120, "Bounties you owe")
    card.rows = {}
    card.more = card:CreateFontString(nil, "ARTWORK")
    Ink(card.more, GK.FADED, 10)
    card.more:SetJustifyH("LEFT")
    card.note = card:CreateFontString(nil, "ARTWORK")
    Ink(card.note, GK.FADED, 10)
    card.note:SetWidth(W - 40)
    card.note:SetJustifyH("LEFT")
    card.note:SetSpacing(2)
    card.note:SetText("Mail or trade them the money and it is marked paid by itself.")
    -- closed by hand: not again until the next visit to a mailbox
    card:HookScript("OnHide", function()
        if mailOpen and not card.updating then card.dismissed = true end
        if not card.updating then preview = nil end
    end)
end

local function Update()
    local atMail = GameMailHere()      -- the game's own window on the screen: the card beside it, Fill in at work
    local open = mailOpen or atMail or preview
    local owed = open and AllOwed() or {}
    if #owed == 0 then
        if card then
            card.updating = true
            card:Hide()
            card.updating = nil
        end
        return
    end
    if not card then Build() end
    if card.dismissed then return end
    local n = math.min(#owed, MAX_ROWS)
    local first = {}            -- money already given toward a hunter counts on their oldest share only
    local named                 -- a test's debt to a name you gave (/grudge owe): written in full
    for i = 1, n do
        local b = card.rows[i] or Row(i)
        local e = owed[i]
        b.entry = e
        if e.o.testNamed then named = true end
        local r = GK.Store().board[e.to] or {}
        b.face:Set({ key = e.to, c = r.c, rf = r.rf, sx = r.sx })
        b.name:SetText(GK.Show(e.to))
        local credit = not first[e.to] and GK.char.credit and GK.char.credit[e.to] or 0
        first[e.to] = true
        -- in coins ("gold bør vises med icons også", the owner, 2026-11-24), as big as the words
        local left = credit > 0 and (" (%s still)"):format(GK.Coins(e.share - credit, 11)) or ""
        b.what:SetText(("%s%s for %s"):format(GK.Coins(e.share, 11), left, GK.Show(e.o.n)))
        b.fill:SetEnabled(atMail and true or false)
        local wide = e.public and REFUSE_W or PAID_W
        b.paid:SetText(e.public and "Won't pay" or "Paid")
        b.paid:SetWidth(wide)
        b.name:SetWidth(TEXT_W + PAID_W - wide)
        b.what:SetWidth(TEXT_W + PAID_W - wide)
        b:Show()
    end
    for i = n + 1, #card.rows do card.rows[i]:Hide() end
    local y = ROWS_TOP + n * ROW_H + 4
    card.more:SetShown(#owed > n)
    card.more:SetText(("and %d more"):format(#owed - n))
    card.more:SetPoint("TOPLEFT", 56, -y)
    if #owed > n then y = y + 16 end
    card.note:SetPoint("TOPLEFT", 20, -(y + 4))
    local tsm = not atMail and mailOpen and TsmMailWindow() or nil      -- TSM's window instead: the card beside it
    -- the test's: "hva betyr 'fill in leaves the name and the gold empty'?" (the owner, 2026-11-24)
    card.note:SetText(not GK.testMode and (tsm and ("Mail or trade them the money and it is marked paid by itself. To "
        .. "use Fill in mail, press WoW UI in TSM.") or "Mail or trade them the money and it is marked paid by itself.")
        or named and "A test, but a real letter: Fill in mail writes the name you gave and the gold, and Send sends it."
        or "Only a test: Fill in mail adds no name and no gold, so nothing real is sent.")
    -- as tall as the note: two lines, or three with TSM's
    card:SetHeight(y + 4 + math.max(26, math.ceil(card.note:GetStringHeight() or 0)) + 10)
    card:ClearAllPoints()
    if atMail then card:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 6, 0)
    elseif tsm then card:SetPoint("TOPLEFT", tsm, "TOPRIGHT", 6, 0)
    else card:SetPoint("CENTER", UIParent, "CENTER", 260, 60) end
    card:Show()
end

--- The test panel's debt: the card shown now, beside the mail when it is open (Debug.lua). Off: gone.
function GK.PreviewOwed(on)
    preview = (on and GK.testMode) and true or nil
    if card then card.dismissed = nil end
    Update()
end

-- ---------------------------------------------------------------------------
-- Money given: by mail, and in a trade
-- ---------------------------------------------------------------------------
-- A letter sent, from any window: to whom, and the money the game was told to put in it (SetSendMailMoney, which
-- Blizzard's Send sets to 0 first and a C.O.D. leaves at 0). Read after the game's own functions, as hooks.
local function OnMoneySet(copper) mailMoney = tonumber(copper) or 0 end

local function OnSend(to)
    local copper = mailMoney
    mailMoney = 0
    sending = (type(to) == "string" and to ~= "" and copper > 0) and { to = to, copper = copper, at = GetTime() }
        or nil
end

-- What each side has put in the trade, while it is open: read at every change, kept after it closes.
local function TradeSeen()
    if not trade or trade.closedAt then return end
    local give = GetPlayerTradeMoney and GetPlayerTradeMoney()
    local get = GetTargetTradeMoney and GetTargetTradeMoney()
    if type(give) == "number" then trade.give = give end
    if type(get) == "number" then trade.get = get end
end

-- A trade that closed counts only when our money moved by exactly what it said - the money we put in,
-- less what they did. Cancelled, it never moves; so nothing is read from the game's chat text.
local function TradeDone()
    local t = trade
    if not (t and t.closedAt) then return end
    if GetTime() - t.closedAt > TRADE_WINDOW then
        trade = nil
        return
    end
    if (t.give > 0 or t.get > 0) and GetMoney() == t.before - t.give + t.get then
        trade = nil
        if t.give > 0 then GK.GaveMoney(t.who, t.give) end
        if t.get > 0 then GK.GotMoney(t.who, t.get) end      -- theirs to us: what they owe us, as hunters (#18)
    end
end

-- ---------------------------------------------------------------------------
-- Money come to us by mail (#18): a hunter's addon says when what a guildie owes them arrived, and that it did not
-- a day after they said they paid. Read from the inbox, not from what anyone says.
-- ---------------------------------------------------------------------------
--- One letter with money and no C.O.D. (a C.O.D. asks money of us): from whom, and how much. nil for any other.
local function Letter(index)
    if not GetInboxHeaderInfo then return nil end
    local _, _, sender, _, money, cod = GetInboxHeaderInfo(index)
    local from = type(sender) == "string" and sender ~= "" and GK.PlayerKey(sender) or nil
    if from and type(money) == "number" and money > 0 and (tonumber(cod) or 0) == 0 then return from, money end
    return nil
end

--- The inbox as the game has it now. Then whoever owes us and said they paid a day ago, with nothing from them
--- waiting here: not received (GK.InboxRead). Not while the game shows only part of a full inbox.
local function InboxSeen()
    if not (mailOpen and GetInboxNumItems) then return end
    wipe(inbox)
    local shown, total = GetInboxNumItems()
    shown = tonumber(shown) or 0
    local waiting = {}
    for i = 1, shown do
        local from, money = Letter(i)
        if from then
            inbox[i] = { from = from, money = money }
            waiting[#waiting + 1] = from
        end
    end
    if (tonumber(total) or shown) > shown then return end
    GK.InboxRead(function(name)
        for _, w in ipairs(waiting) do
            if Same(w, name) then return true end
        end
        return false
    end)
end

--- Money taken out of a letter, from any window (the game's, TSM's, a mail addon's), read after the game's own
--- function: the letter may say 0 by then, and the inbox as last read says what it held.
local function OnTake(index)
    local i = tonumber(index)
    if not i then return end
    local from, money = Letter(i)
    if not from and inbox[i] then from, money = inbox[i].from, inbox[i].money end
    inbox[i] = nil
    if not from then return end
    local last = lastTake
    if last and last.index == i and last.from == from and last.money == money and GetTime() - last.at < TAKE_AGAIN then
        return
    end
    lastTake = { index = i, from = from, money = money, at = GetTime() }
    GK.GotMoney(from, money)
end

function GK.StartMail()
    LIB.On("MAIL_SHOW", function()
        mailOpen = true
        -- Post-hooks only: the game's functions run as they always do, whichever window called them.
        if not hooked and SendMail and SetSendMailMoney then
            hooksecurefunc("SetSendMailMoney", OnMoneySet)
            hooksecurefunc("SendMail", OnSend)
            -- money taken out of a letter: Take Money, and Open All's loot of a whole letter (#18)
            if TakeInboxMoney then hooksecurefunc("TakeInboxMoney", OnTake) end
            if AutoLootMailItem then hooksecurefunc("AutoLootMailItem", OnTake) end
            hooked = true
        end
        -- the game's window shown or hidden while the mailbox is open (TSM's switch): the card goes with it
        if MailFrame and not frameHooked then
            frameHooked = true
            MailFrame:HookScript("OnShow", function() Update() end)
            MailFrame:HookScript("OnHide", function() if card and card:IsShown() then Update() end end)
            -- and moved: TSM's switch moves the game's window onto the screen or off it, and never hides it (above)
            hooksecurefunc(MailFrame, "SetPoint", function()
                if mailOpen then C_Timer.After(0, function() if mailOpen then Update() end end) end
            end)
        end
        if card then card.dismissed = nil end
        Update()
        -- once more when the other addons have had MAIL_SHOW too: TSM shows its window then
        C_Timer.After(0, function() if mailOpen then Update() end end)
    end)
    LIB.On("MAIL_CLOSED", function()
        mailOpen = nil
        if not card then return end
        card.updating = true
        card:Hide()
        card.updating = nil
    end)
    LIB.On("MAIL_SEND_SUCCESS", function()
        local s = sending
        sending = nil
        if s and GetTime() - s.at <= SEND_WINDOW then GK.GaveMoney(s.to, s.copper) end
    end)
    LIB.On("MAIL_FAILED", function() sending = nil end)
    LIB.On("MAIL_INBOX_UPDATE", InboxSeen)
    LIB.On("SECURE_TRANSFER_CANCEL", function() sending = nil end)

    LIB.On("TRADE_SHOW", function()
        local who = GK.UnitKey("NPC")
        trade = (who and not GK.Secret(who) and GetMoney) and { who = who, before = GetMoney(), give = 0, get = 0 }
            or nil
        TradeSeen()
    end)
    for _, event in ipairs({ "TRADE_MONEY_CHANGED", "PLAYER_TRADE_MONEY", "TRADE_ACCEPT_UPDATE", "TRADE_UPDATE" }) do
        LIB.On(event, TradeSeen)
    end
    LIB.On("TRADE_CLOSED", function()
        local t = trade
        if not t or t.closedAt then return end          -- the game can say it twice
        t.closedAt = GetTime()
        TradeDone()
        C_Timer.After(TRADE_WINDOW + 0.1, function() if trade == t then trade = nil end end)
    end)
    LIB.On("PLAYER_MONEY", TradeDone)
    -- Once per burst of changes (GK.Changed gathers them); Update does nothing while the mail is shut.
    LIB.Listen("GRUDGEKEEPER_CHANGED", Update)
end
