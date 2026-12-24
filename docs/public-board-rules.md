# Public board: the rules

First draft, 2026-11-30. **Picked** means the owner chose it. **Draft** means the owner's first draft, to be talked
through with Daniel. Parts are built on the feat/public-board branch (#47); #13 says which. The numbers in brackets
are the choices in #15.

The design document has the reasoning, the mockups and the history:
https://claude.ai/artifact/5N16NQfJMzpfFwP98Gy4n6. The work is tracked in #13. To change a rule, open a pull request
to this file.

## 1. What goes public

1.1 One switch, off by default, turns on the whole public board: kill orders and the leaderboard. **Picked**
1.2 Every public setting sits on a Public page in Settings, beside Sharing. Quick setup has one line, "Public board:
    Off", that opens it. **Picked**
1.3 With the switch on, you are on the public leaderboard. Mode Private and "What you share: Nothing" keep you off
    everything public. **Picked**
1.4 Only eight things go on the public channel:
    - an order;
    - a pledge of gold;
    - a claim or a witness;
    - a claim you won't pay, or its taking back (rule 4.6, since 2026-12-01);
    - that you were not paid on an order you claimed, or its taking back (rule 4.7, since 2026-12-02);
    - your own score this week;
    - where you saw an order's target, as the spot you stood on (rule 7.6, since 2026-12-14);
    - your own kills and assists per zone this week, for the War Map (rule 9.2, since 2026-12-17).
1.5 Never public:
    - kills, deaths and assists one by one;
    - rank-ups, streaks, sprees and revenge;
    - letters and News;
    - the guild's leaderboard and all-time scores;
    - Versus and the Death Note;
    - Karma (Shame and Kudos);
    - sightings and zones, but the zone where an order's target struck (rule 2.10), where an order's target was seen
      (rule 7.6), and your own kills and assists per zone this week (rule 9.2);
    - helpers and payments;
    - automatic orders from a death, and guild orders.
1.6 Nothing public pops up. A stranger's order or row never brings a letter, toast, sound or chat line. Only those
    who put gold on an order get a card, and only about the claim on it. A sighting of a target warns only its poster
    and backers, and only those who turned it on (7.6).
1.7 Grudgekeeper never moves gold by itself.

## 2. Posting a kill order

2.1 The poster offers Guild or Public, but only while the switch is on. Guild is chosen every time. An order is one
    or the other, never both. (3) **Picked**
2.2 Public is only for someone who killed you, or someone in your guild, in the last 7 days, as your own client saw
    it. For anyone else Public is greyed, with the reason shown. (2) **Picked**
2.3 Never on a guildie, a friend, yourself, or anyone seen on your own side.
2.4 Gold: none, or at most 50g from the poster ("public kill orders krever penger, gjør det ikke", the owner, 2026-12-02), and 10g from each backer, with at most 10 backers. A pot is at most 150g.
    (4) **Picked**
2.5 A public order lasts 7 days (48 hours until 1.16.1: "la oss gå "overkill" og si 1 uke", the owner, 2026-12-07;
    #71). It has one of three whys: Camping, Ganking or Killed me; and a note if the poster writes one (2.11).
2.6 At most 3 open public orders per poster and 5 new ones a day per poster. One open order on a target: anyone else
    who wants them adds gold to it (2.8). Where two go up at once, every client keeps the one posted first, and a
    poster whose order lost sees it withdrawn, saying who was first. **Picked** (the owner, 2026-12-01: until then 3
    posters could each have one on a target)
    "At once" is within 5 minutes of each other, by when each order says it went up. An order that says it went up
    earlier than that never takes the place of the one a client holds, since a sender sets its own expiry and could say
    "a second before the one up". A backer's client weighs an order it put gold on like any other, and a backer whose
    order lost sees it withdrawn too, saying who was first. **Picked** (the owner, 2026-12-02: "bygg a og 2", on
    Daniel's review of #47, points 1 and 2)
2.7 After a claimed kill, nobody can post the same target for 24 hours.
2.8 To add gold to an order that is already up, the order's side decides. Post a kill order lists the open orders
    first (#31).
2.9 Never on a target more than 10 levels below the poster, by the levels the order carries; every receiver drops one
    that breaks it. An unknown level, or "??", doesn't stop an order. **Picked** (the owner, 2026-12-01)
2.10 An order says where and when its target last killed the poster or a guildmate (rule 2.2): the zone, as its map id,
    and the minutes before the order went up. Only a zone in LibForever's map list is sent or kept, so no player writes
    text of their own there, and each client names the zone in its own language. The row shows the zone and how long ago
    it happened; the card shows Where, When and Posted. A death in a dungeon or battleground has a time and no zone, and
    an order from an older client shows only when it went up. **Picked** (the owner, 2026-12-14: "public kill orders
    bør kunne vise hvor encounteren var og litt tydeligere hvor lenge siden")
2.11 An order can carry a note of up to 60 letters, written when it is posted and never changed. Racial and ethnic
    slurs in it show as one * per letter: the poster's client hides them as it posts, and every client again as the
    order arrives, so an older or changed client can't get one onto anyone's board. The list is in Censor.lua: English,
    German and Russian, with the usual dodges (digits for letters, dots or spaces between them, look-alike letters).
    The note goes out only while the order is open, and only as much of it as fits in one message. **Picked** (the
    owner, 2026-12-23: "legg til slik at public også kan skrive noe i orders. lag noe filter kanskje, for rasistiske
    ord", then "at det blir sensurert elns"; until then 2.5 said no note)

## 3. Claims, and what closes an order

3.1 A client claims only from its own killing blow (PARTY_KILL naming it or its pet) with an honour award beside it.
    There is no button to claim by hand.
3.2 There is no Confirm button. The poster's client checks a claim's proof against the target's GUID, and the order
    closes on the earliest right claim. Until then, claims keep coming. (13) **Agreed** (the owner's draft, Daniel
    agrees, 2026-12-01). Daniel's question, what happens while the poster is offline, is answered by 3.7.
3.3 Witnesses are other Grudgekeepers near the death, outside the claimer's group and guild, who say they saw it.
    They count only when heard within 15 s of the claim, and at most 3 per order.
    Every order carries a seal, and every claim and witness carries a proof. Both are hashes that only someone who has
    had the target on screen can make. (12) **Agreed** (the owner's draft, Daniel agrees, 2026-12-01): a matching
    proof shows only that the claimer had the target on screen, so no text calls it confirmed. In 1.17, not 1.16.0
    (the owner, 2026-12-02: "Ja, vent til 1.17"), after the try with two players. Check (h)
    holds for a player's own GUID: four of the owner's characters kept one GUID each over up to three days and 14
    zones (the probe's log, 2026-12-02). Whether two clients see the same GUID for one player waits on a try with two.
3.4 One hunter makes at most 3 claims an hour and 10 a day.
3.5 One kill takes an order off the board. The board never pays twice for killing the same player at their corpse.
3.6 A claimer more than 10 levels under the target is shown in red. Witnesses that far under don't count. The level
    counts as your own client sees it, and against the level history (5.3). (14) **Agreed** (the owner's draft, Daniel
    agrees, 2026-12-01). Built in #47: the claim's row and card in red, the card saying both levels and the gap, as
    the claim and the order say them, and never as proof. The level history is built (5.3, 2026-12-02), so a level
    that can't be true hides its sender before the red is drawn. Not built: witnesses.
3.7 A hunter says their claim again with their own orders, every quarter of an hour, until its poster says it is
    paid or the order would have run out. So a poster who was away when it was claimed hears it when back, gets its
    letter and owes as anyone with gold on it. A client that has the order closed reads a repeat as nothing, so it
    costs the hunter no claim. **Picked** (the owner, 2026-12-01: "Ja, gjenta", on Daniel's question in 13; Daniel the
    same evening: "the order waits ... the poster's client goes through them when they log back in")

## 4. Paying

4.1 Each payer decides alone, on the evidence their own client has. (8) **Agreed** (the owner's draft, Daniel agrees,
    2026-12-01)
4.2 After a claim, the mailbox card fills in the letter, and you press Send. (5) **Picked**
4.3 Money that reaches the hunter by mail or in a trade marks the share as paid by itself.
4.4 A bounty owed for 3 days with no word of paying stops your new orders until it is paid. This is built for the
    guild (#18), and applies on public too. (11) **Picked**. Built on public in #47 (2026-12-01): an answer, paid or
    I won't pay, lifts it, and only your own client keeps it. Daniel: good, keep it (#15, 2026-12-02).
    Since 1.17.2 (the owner, 2026-12-13, on a CurseForge comment that nobody pays their bounties: "vi burde jo nekte
    litt brukere å sende ut. for "reputation" har ikke så veldig mye å si", then "Av seg selv"):
    - it stops new gold as well as new orders;
    - paid means gold your own client saw go to the hunter by mail or in a trade (4.3). Marked paid by hand no longer
      lifts it, and such a debt stays on the mailbox card, so gold sent after still counts;
    - since 1.17.3 a debt only marked paid by hand can still be refused (4.5), and the mailbox card's button on a
      public bounty is Won't pay, not Paid: with neither, a poster who clicked Paid on a claim they never believed
      was asked for the gold at every mailbox and held by every client (a player on CurseForge, 2026-12-14: "it's
      stuck on my mail every time I open it, asking me to pay it"). Gold your client saw go stays final;
    - a poster is held by every client: an order of theirs with their own gold on it, claimed by someone else 3 days
      ago or more and in the past week, that they neither paid with gold nor refused. Every client drops a new order or
      new gold from them, as for 4.8, and their own client says why. It starts by itself, never waiting on the hunter.
      The poster's W says how it was paid in a last field (s gold sent, m marked by hand), and the poster says their
      claimed orders with gold again for the week, so a client that missed the paid learns it. A paid W from a client
      from before the field counts as paid. A backer's gold is never said paid on the board, so a backer is held only
      by their own client.
4.5 On public, a payer may answer "not convinced". That is kept as a dispute, and never locks anyone. (11) **Picked**
4.6 A dispute is said on the channel (D) and shows on both, as counts of all: the hunter's claims this past week with
    how many were disputed, and the payer's debts with how many they refused. It is read only from someone who had
    gold on that order before its claim, and only for its hunter, once per sender and order; paying after takes it
    back. **Picked** (the owner, 2026-12-01, on Daniel's proposal: "burde både hunter og den som disputer få mark?" -
    yes, as counts of totals); Daniel: good (#15, 2026-12-02). Until then disputes were kept in your own saved file
    and never sent.
4.8 The refusal lock: a player who refused to pay at least 3 of what they owed this past week, and more than half of
    it, posts and backs no public order, and every client drops a new order or new gold from them; a pledge can
    always be taken back, and paying after takes a refusal back. A share and a floor, not a number: 3 refused of 30,
    against hunters who lied, is no lock; 3 of 4 is. Hunters are never locked by disputes: refusing together must not
    shut an honest one out. **Picked** (the owner, 2026-12-01: "hva med bounty lock hvis du har X disputes?", then
    "bygge"); Daniel: sounds good (to the owner, the same evening), and in writing: good, 3 and more than half (#15,
    2026-12-02). 4.4's own-client lock stays beside it: one for the
    debt left unanswered, this one for refusing too much.
4.7 A public order's card says how its poster has paid out this past week, as your own client heard it: of their
    orders claimed more than a day ago or marked paid, how many they marked paid. Never sent. **Picked** (the owner,
    2026-12-01)
    The hunter's word goes in it too: from a day after the claim, the time a poster has to pay, until the order leaves
    the past week, an order's hunter can say they were not paid (N) and take it back. Every client reads it only from
    that order's hunter and counts that claim unpaid, whatever the poster marked. One word against the other, so it
    colours the record and never locks anyone. **Picked** (Daniel's review on #47, point 3: only the poster could say
    a claim was paid; the owner, 2026-12-02: "Ja, i 1.16")

## 5. Trust: what a receiver believes

5.1 Every message is about the sender's own things, and nothing is relayed. The server's sender name is the only
    identity.
5.2 Every message carries a checksum: a speed bump against copying a message and editing it, not a secret.
    (6) **Picked**
5.3 Every message carries the sender's own level. Any of these is a lie:
    - the level goes down;
    - it rises faster than anyone levels in the time since the sender was last heard;
    - it is more than one level away from what your own client sees on that player.
    The rate: a level takes at least 3 minutes below level 20 and 10 minutes from 20, and two levels can come at once
    (one about to be made when the sender was last heard, and a pile of quests handed in). Roomy on purpose: nobody has
    measured how fast a 60 can carry someone on Forever, and it can be tightened after the beta. A message with no
    level is not read. A claim said again carries the level at the kill (3.7), so it is held only to the upper bounds.
    **Picked** (the owner's idea, 2026-11-30; the rate 2026-12-02: "Build it now", on "omtrent ett level per 3
    minutter under level 20 og ett per 10 minutter over"). Built in #47: your own client keeps the levels of 300
    senders and hides a liar for you (5.4, 5.5).
5.4 A lie no honest client can make hides the sender: a wrong seal or proof, or a broken level or score bound. A
    guildie's client that catches one hides the sender for the whole guild, at most 5 a day from one guildie. The
    hiding rests on a GUID that stays the same, check (h), which holds for a player's own GUID (3.3). Built for the
    level (2026-12-02): your own client hides the sender; the guild-wide part comes in 1.17, with the seal (3.3).
5.5 Hide this player drops everything from that player before it is read. It holds up to 200 names. Settings,
    Public: Manage hidden players opens a window that lists them, the one hidden last first, each with Unhide,
    and hides a player by the name typed into it (2026-12-03).
5.6 Trust you earn is never sent. Your client remembers players whose claims matched what you or your guild saw:
    200 names, for 30 days.
5.7 Hide this target hides every order on that player, whoever posted it, and its near warning, for you alone; your
    own order on them stays. Up to 200, listed with the hidden players as "Orders on" them, each with Unhide.
    **Picked** (the owner, 2026-12-01)

## 6. The public leaderboard

6.1 It is weekly only, on the game's weekly reset. There is no all-time public board. (15) **Picked**
6.2 It shows each opted-in player's own points, kills, assists and deaths this week, ranked by points, under the line
    "For fun: every number here is the player's own word".
6.3 No victims, zones, guilds or gold go on it.
6.4 It is held to the guild's bounds: at most 9 points a kill and 5 an assist. Week numbers only grow, and at most
    200 points, 50 kills, 100 assists and 50 deaths an hour, counted from when the row was first heard (a new row: from
    the week's start), with one hour's worth on top for a fight. A row that breaks a bound is hidden for the rest of
    the week. The amounts: **Picked** (2026-12-01). The rest: **Draft**
6.5 A row is sent when it changes: at most every 15 minutes while it could make the top 100, otherwise hourly. A
    client keeps the top 100, its own row, and the rows it hides.
6.6 Seen kills, confirmed by witnesses (3.3), can come later as a column.

## 7. Where it shows

7.1 Kill orders: Guild · Public · Mine · Done. Mine holds your orders from both sides. (1) **Picked**
7.2 Leaderboard, the guild tab from #16: This week · All time · Public (the News a tab of its own again since
    2026-12-01). Public shows this week only.
    (9, 15) **Picked**
7.3 Public shows only while the switch is on.
7.4 While the switch is on, every page's title says who sees it: GUILD ONLY, PUBLIC, or ONLY YOU (the Death Note). Mine
    tags its public rows. **Picked**
7.5 The near warning: the guild's row stays on Warnings, and the public row goes on the Public page, off by default.
    It has the guild row's sound, at most once in ten minutes for each target, and says nothing for an order whose
    poster you hid, or for a target the guild's order or your Death Note already warns about.
    (10) **Picked** (the owner, 2026-12-01); built in #47. Daniel agrees, and asks that the guild's and the public warning
    look different at a glance: design open.
7.6 Sightings. Anyone with the board on who sees the target of an open order, on a nameplate, as their target or under
    the mouse, says where they stand, whatever their level: an addon can't read where an enemy stands, and a nameplate
    shows only within a few dozen yards. The spot is a map id from LibForever's list and x, y on it, never text; no spot,
    or a map the list doesn't hold (a dungeon), and nothing goes. One sighting of a target in 5 minutes, sent or
    heard, and at most 20 of a client's own an hour, so its own orders still go out (8.3). A client reads one only about
    a target with an open order, never from the target, and takes it as now. It shows on the order's row in place of
    where the target struck, on its card as Last seen with who saw it, and as a pin on the map for 15 minutes beside the
    guild's. Settings, Public: Report targets I see, on with the board, turns off what you send; What you share at
    anything but Everything sends none, as it sends no zone to the guild. Settings, Warnings:
    My public target is seen, off by default, puts a line on screen with no sound, for your own orders and those you
    put gold on, at most once in 10 minutes for each target. A false sighting can send hunters the wrong way: the card
    says who saw them, and Hide this player drops them. **Picked** (the owner, 2026-12-14: "hvis vi har public disabled
    ahdde det fortsatt vært nice å kunne broadcaste om du ser noen som er på lista. og om du har public på kan du få
    varsel om hvor de er", then "Ja, bygg det" on: only with the board on, a warning for your own and backed orders, and
    reporting on with the board). Not checked in the game: whether a nameplate shows from a flight path.

## 8. The channel, and sending

8.1 A custom channel per side, GKBounty (spares: GKBounty2, GKBounty3), with the prefix GKBoardB, the beta's own
    (GKBoard until 2026-12-01, never released): the finished board can start clean on a prefix of its own. The game's own
    channels carry no addon messages (check (f), 2026-11-30).
8.2 If the channel gets locked, the client moves to the next name and says so once on the Public tab. We never set a
    password.
8.3 One message at a time, at least 2 seconds apart. On a throttle answer (3 or 8), wait and try again. Never more
    than 8 a minute or 50 an hour, under what a receiver reads from one sender (8.5); what is said again takes at most
    6 and 40 of it, and a new message goes ahead of what is said again. A level up lets go of what waits to be said
    again, which the next round says at the new level (5.3). Built 2026-12-02: every round said all of a client's own
    at once, and a player with gold on 12 orders went past 10 in a minute and was muted by every client for the
    session. The numbers are ours, picked for the owner's "vi vil vel ha det responsivt også" (2026-12-02).
8.4 A message is never split. The longest, an order, is 128 of the 255 bytes allowed.
8.5 What a client reads: at most 10 messages a minute and 60 an hour from one sender, 120 a minute in all, and 20
    new posters an hour. Its own orders are said again every 15 minutes (plus or minus 3), and 60 s after joining;
    with more of its own than fits in 8.3's share, some wait for a later round. There is no ask-and-answer.
8.6 A message from the other side turns the board off, and says so once.

## 9. The War Map's Public tab

Planned and built 2026-12-17 (Core/PublicWar.lua; "Build it now"), and not yet seen in the game. The owner asked for it ("skal vi legge til en public også for de som liker å ha på "public". så kan alle
på serveren krige om områder") and picked A in all three choices ("Yes, A for all"). The design document, with a Public
tab of made-up players: https://claude.ai/artifact/LyM6QuBXcCgmS5NCbLDaVV
The round went from a week to a calendar month the same day ("kanskje en månedlig reset er bedre ... la det resette
den 1. i hver måned", and "Yes, A, A, A"): a week was too short to take ground, and all time too long to ever catch up.

9.1 The War Map gets a third tab, Public, beside Mine and Guild. It works like Guild, with everyone on your faction who
    has the board on: a zone is held by whoever has the most kills and assists there this round, and a tie stays with
    whoever held it first. Deaths take no ground. A round is a calendar month, from 00:00 UTC on the 1st, and the tab
    starts again then; the leaderboard stays weekly (6.1). It shows only while the switch is on (7.3). The channel is your faction's (8.1), so the
    other faction is never on it. Players hold zones one by one, not guilds: a guild's name would be the sender's own
    word, and anyone could write any guild. **Picked**
9.2 One message, about the sender's own kills and assists per zone this round:
    `M;1;level;class;roundId;side;zone,count;zone,count;...`, the round as yyyymm (202612), with up to 20 zones, the ones with the most, each by the
    War Map's map id, and the checksum on the end (5.2). That is about 210 of the 255 bytes, so it is never split (8.4). It
    goes when its numbers changed, and at most once an hour, so the map never says where a player is now; the hour
    holds across a relog. **Picked**
9.3 It goes while the board is on and What you share is Everything, as a sighting does (7.6). At anything else, none
    goes, and the tab still shows everyone else's. **Picked**
9.4 What a receiver believes: a zone's number never goes down within a round, nor all the zones together; and they
    grow at most 150 an hour (50 kills and 100 assists), counted from when the sender was first heard, or from the 1st
    for a new one. The leaderboard's row is no bound: it is the week's, and a round's count is more from its second
    week on. A message that breaks one hides the sender for the rest of the round here, and for the week on the
    leaderboard (6.4); one the leaderboard hid is not read here either. Hide this player (5.5) drops it, and the level
    is held as in 5.3.
9.5 A client keeps, for each zone, the 10 players with the most there this round, and its own characters on top: at
    most 430 rows, and 100 who broke a bound. A new one takes the place of the lowest in that zone, never of a higher one.
9.6 The tab shows what Guild shows: how many zones are yours, who holds the most, and who holds each zone; on a zone,
    its 10 with the most and what you need to take it. Its page says "This month, on your faction. Scores are
    self-reported. Round ends in 14 days." Names go on banners in class colours, and you in gold.

## Still to learn in the game, before any code (#14)

- (a) Can a channel's owner lock others out?
- (c) Does a channel reach guildies on other internal realms?
- (e) Does a hidden channel show in chat?
- (g) Can a client read another player's honour? This only matters for witnesses.
- (h) Does a GUID stay the same? The seal and the hiding rest on it.
- (j) The throttle's numbers.

Answered so far: (b) no, one channel per side under one name (2026-11-30); (d) at least 18 channels; (f) as in
8.1; (i) the /who is dropped.
