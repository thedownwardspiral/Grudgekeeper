-- Grudgekeeper - slurs hidden in what a stranger writes: a public kill order's note (#124). The poster's client hides
-- them as it posts, and every other client again as the order arrives, so no board shows one, whichever client wrote
-- it. A hidden word becomes one * per character and the rest of the note stays as written ("lag noe filter kanskje, for
-- rasistiske ord", then "at det blir sensurert elns", the owner, 2026-12-23).
-- What counts: racial and ethnic slurs, in English, German and Russian. Spelled as someone dodging a filter spells them
-- too: a digit or sign for a letter (n1gg3r), a letter written over and over, signs between the letters (n.i.g.g.e.r),
-- the letters one by one with spaces (n i g g e r), and Cyrillic, Greek or accented letters drawn like Latin ones. A
-- harmless word that holds one inside it is listed as fine (snigger).
-- Not checked: the list is ours, not a published one, and no list catches every spelling; it stops the plain ones.
-- Nothing here calls the client.
local ADDON, GK = ...

local char, byte, concat = string.char, string.byte, table.concat

-- One UTF-8 character: a byte under 128, or a lead byte and the bytes after it. Built from numbers, as a backslash typed
-- into a patch has more than once become the character it stands for (the shared brief).
local CHAR = "[%z" .. char(1) .. "-" .. char(127) .. char(194) .. "-" .. char(244) .. "][" .. char(128) .. "-"
    .. char(191) .. "]*"

-- ---------------------------------------------------------------------------
-- Characters as the filter reads them
-- ---------------------------------------------------------------------------
-- A digit or sign written for a Latin letter.
local LEET = { ["0"] = "o", ["1"] = "i", ["3"] = "e", ["4"] = "a", ["5"] = "s", ["6"] = "g", ["7"] = "t", ["8"] = "b",
    ["9"] = "g", ["@"] = "a", ["$"] = "s", ["!"] = "i" }

-- Cyrillic letters by their UTF-8 bytes, so the source never mixes up a Cyrillic letter with the Latin one it looks like.
local CYR = {}
for b = 176, 191 do CYR[char(208, b)] = char(208, b) end         -- a to p (lower case)
for b = 128, 143 do CYR[char(209, b)] = char(209, b) end         -- r to ya
for b = 144, 159 do CYR[char(208, b)] = char(208, b + 32) end    -- A to P, as lower case
for b = 160, 175 do CYR[char(208, b)] = char(209, b - 32) end    -- R to YA
local YE = char(208, 181)
CYR[char(209, 145)], CYR[char(208, 129)] = YE, YE                -- yo reads as ye, as Russians often write it

-- A Latin letter or a digit in a Russian word: the Cyrillic letter it looks like, or that Russian players write it for.
local TO_CYR = { a = char(208, 176), e = YE, o = char(208, 190), p = char(209, 128), c = char(209, 129),
    x = char(209, 133), y = char(209, 131), k = char(208, 186), m = char(208, 188), t = char(209, 130) }
local LEET_CYR = { ["0"] = char(208, 190), ["3"] = char(208, 183), ["4"] = char(209, 135), ["6"] = char(208, 177) }

-- Letters drawn like a Latin one: Cyrillic, Greek, Latin with an accent, and the euro sign for e.
local LOOKS = {}
local function Looks(latin, lead, ...)
    for i = 1, select("#", ...) do LOOKS[char(lead, (select(i, ...)))] = latin end
end
local function LooksFrom(latin, lead, from, to)
    for b = from, to do LOOKS[char(lead, b)] = latin end
end
Looks("a", 208, 176, 144)
Looks("e", 208, 181, 149, 129)
Looks("o", 208, 190, 158)
Looks("p", 208, 160)
Looks("c", 208, 161)
Looks("y", 208, 163)
Looks("x", 208, 165)
Looks("i", 208, 134, 135)
Looks("s", 208, 133)
Looks("j", 208, 136)
Looks("k", 208, 186, 154)
Looks("m", 208, 188, 156)
Looks("t", 208, 162)
Looks("b", 208, 146)
Looks("h", 208, 157)
Looks("n", 208, 191)
Looks("p", 209, 128)
Looks("c", 209, 129)
Looks("y", 209, 131)
Looks("x", 209, 133)
Looks("i", 209, 150, 151)
Looks("s", 209, 149)
Looks("j", 209, 152)
Looks("e", 209, 145)
Looks("t", 209, 130)
Looks("a", 206, 177, 145)                                        -- Greek
Looks("e", 206, 181, 149)
Looks("i", 206, 185, 153)
Looks("k", 206, 186, 154)
Looks("v", 206, 189)
Looks("n", 206, 157)
Looks("o", 206, 191, 159)
Looks("p", 206, 161)
Looks("t", 206, 164)
Looks("x", 206, 167)
Looks("b", 206, 146)
Looks("h", 206, 151)
Looks("m", 206, 156)
Looks("z", 206, 150)
Looks("y", 206, 165)
Looks("p", 207, 129)
Looks("t", 207, 132)
Looks("u", 207, 133)
Looks("x", 207, 135)
LooksFrom("a", 195, 128, 133)                                    -- Latin with an accent, upper case then lower
LooksFrom("a", 195, 160, 165)
Looks("c", 195, 135, 167)
LooksFrom("e", 195, 136, 139)
LooksFrom("e", 195, 168, 171)
LooksFrom("i", 195, 140, 143)
LooksFrom("i", 195, 172, 175)
Looks("d", 195, 144, 176)
Looks("n", 195, 145, 177)
LooksFrom("o", 195, 146, 150)
LooksFrom("o", 195, 178, 182)
Looks("o", 195, 152, 184)
LooksFrom("u", 195, 153, 156)
LooksFrom("u", 195, 185, 188)
Looks("y", 195, 157, 189, 191)
Looks("s", 195, 159)
LOOKS[char(226, 130, 172)] = "e"

--- What a character reads as: its Latin letter and its Cyrillic one, "#" for a letter that looks like neither, and nil
--- for a sign, which the filter steps over (n.i.g.g.e.r).
local function Read(c)
    local b = byte(c)
    if #c == 1 then
        if b >= 65 and b <= 90 then
            b = b + 32
            c = char(b)
        end
        if b >= 97 and b <= 122 then return c, TO_CYR[c] or "#" end
        local l, y = LEET[c], LEET_CYR[c]
        if l or y then return l or "#", y or TO_CYR[l] or "#" end
        return nil
    end
    -- the signs of two and three bytes (quotes, dots, dashes, arrows) and the four-byte ones (emoji)
    if b == 194 or b == 226 or b >= 240 then
        local l = LOOKS[c]
        if l then return l, TO_CYR[l] or "#" end
        return nil
    end
    local l, y = LOOKS[c], CYR[c]
    if not (l or y) then return "#", "#" end
    return l or "#", y or TO_CYR[l] or "#"
end

--- A sign that only stands around a word, left out before the word is read: "spic!" is spic, while the ! inside n!gger
--- is an i. A digit, @ and $ stay: they can be letters at a word's ends too.
local function Edge(c)
    local b = byte(c)
    if #c > 1 then return b == 194 or b == 226 end
    return not ((b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or c == "@" or c == "$")
end

-- ---------------------------------------------------------------------------
-- The words
-- ---------------------------------------------------------------------------
-- Latin: a pattern on one word's letters, each letter as often as it is written (+). ANYWHERE finds one inside a longer
-- word too, unless the word is FINE; WHOLE only as the whole word; PAIRS two words side by side, each whole.
local ANYWHERE = { "n+i+g+g+[aeiouhyrz]", "n+i+g+g+$", "n+i+q+q+[aeiouhyrz]", "w+e+t+b+a+c+k+", "r+a+g+h+e+a+d+",
    "t+o+w+e+l+h+e+a+d+", "j+i+g+g*a+b+o+o+", "z+i+p+p+e+r+h+e+a+d+", "s+l+a+n+t+e+y+e+", "r+e+d+s+k+i+n+",
    "p+o+r+c+h+m+o+n+k+e+y+", "j+u+n+g+l+e+b+u+n+n+", "c+h+i+n+g+c+h+o+n+g+", "k+a+f+f+i+r+" }
local FINE = { "^s+n+i+g+g+e+r+" }
local WHOLE = { "c+o+o+n+s*", "k+i+k+e+s*", "s+p+i+c+s*", "c+h+i+n+k+s*", "c+h+i+n+k+[iy]+e*s*", "g+o+o+k+s*",
    "p+a+k+i+s*", "w+o+g+s*", "b+e+a+n+e+r+s*", "s+q+u+a+w+s*", "g+y+p+p+o+s*", "p+i+k+e+y+s*", "d+a+g+o+e*s*",
    "w+o+p+s*", "j+a+p+s*", "s+a+m+b+o+s*", "n+i+g+a+h*s*", "n+e+g+e+r+[sn]*", "n+e+g+e+r+i+n+", "k+a+n+a+c*k+e+n*" }
local PAIRS = { { "r+a+g+", "h+e+a+d+s*" }, { "t+o+w+e+l+", "h+e+a+d+s*" }, { "z+i+p+p+e+r+", "h+e+a+d+s*" },
    { "p+o+r+c+h+", "m+o+n+k+e+y+s*" }, { "j+u+n+g+l+e+", "b+u+n+n+[iy]+e*s*" }, { "c+h+i+n+g+", "c+h+o+n+g+" },
    { "s+l+a+n+t+", "e+y+e+[sd]*" } }
for i, p in ipairs(WHOLE) do WHOLE[i] = "^" .. p .. "$" end
for _, pair in ipairs(PAIRS) do pair[1], pair[2] = "^" .. pair[1] .. "$", "^" .. pair[2] .. "$" end

-- Russian: one word's letters as plain text, a letter written twice read once (so the double g of the n-word is one).
-- ANY_CYR inside a longer word too, WHOLE_CYR only as the whole word: zhid alone, as the word for waiting holds it.
local ANY_CYR = { "нигер", "чурк", "черномаз", "чучмек", "узкоглаз", "кацап" }
local WHOLE_CYR = {}
for _, w in ipairs({ "хач", "хачи", "хачей", "хачам", "хачами", "хачах", "хачье", "жид", "жида", "жиду", "жидом", "жиды",
    "жидов", "жидам", "жидами", "жидах", "жидовка", "жидовки", "жидовку", "жидяра", "нига", "ниги", "чурок" }) do
    WHOLE_CYR[w] = true
end

local function Collapse(t)
    local out, last = {}, nil
    for _, c in ipairs(t) do
        if c ~= last then
            out[#out + 1] = c
            last = c
        end
    end
    return concat(out)
end

--- Is a word, read as Latin letters (lat) and as Russian ones (cyr, collapsed), one to hide?
local function Bad(lat, cyr)
    if lat ~= "" then
        local fine = false
        for _, p in ipairs(FINE) do
            if lat:find(p) then
                fine = true
                break
            end
        end
        if not fine then
            for _, p in ipairs(ANYWHERE) do
                if lat:find(p) then return true end
            end
        end
        for _, p in ipairs(WHOLE) do
            if lat:find(p) then return true end
        end
    end
    if cyr ~= "" then
        if WHOLE_CYR[cyr] then return true end
        for _, w in ipairs(ANY_CYR) do
            if cyr:find(w, 1, true) then return true end
        end
    end
    return false
end

--- The note with each slur's characters as *, and how many were hidden. nil, 0 for anything that is not a string or
--- holds nothing.
function GK.CensorNote(s)
    if type(s) ~= "string" or s == "" then return nil, 0 end
    -- the characters, and the words: each a run between spaces, a to z its core without the signs around it
    local cs, words, start = {}, {}, nil
    for c in s:gmatch(CHAR) do
        cs[#cs + 1] = c
        if c == " " then
            if start then words[#words + 1] = { from = start, to = #cs - 1 } end
            start = nil
        elseif not start then
            start = #cs
        end
    end
    if start then words[#words + 1] = { from = start, to = #cs } end
    for _, w in ipairs(words) do
        local a, z = w.from, w.to
        while a <= z and Edge(cs[a]) do a = a + 1 end
        while z >= a and Edge(cs[z]) do z = z - 1 end
        local lat, cyr = {}, {}
        for i = a, z do
            local l, y = Read(cs[i])
            if l then
                lat[#lat + 1] = l
                cyr[#cyr + 1] = y
            end
        end
        w.a, w.z, w.lat, w.cyr, w.cyrs = a, z, concat(lat), Collapse(cyr), cyr
        w.single = a == z and #lat == 1                  -- a letter on its own: one of n i g g e r
    end
    local hide, hidden = {}, 0
    for i, w in ipairs(words) do
        if Bad(w.lat, w.cyr) then
            hide[i] = true
            hidden = hidden + 1
        end
    end
    for i = 1, #words - 1 do
        for _, pair in ipairs(PAIRS) do
            if words[i].lat:find(pair[1]) and words[i + 1].lat:find(pair[2]) then
                if not (hide[i] and hide[i + 1]) then hidden = hidden + 1 end
                hide[i], hide[i + 1] = true, true
            end
        end
    end
    -- three letters or more one by one, read as one word
    local i = 1
    while i <= #words do
        local j = i
        while j <= #words and words[j].single do j = j + 1 end
        if j - i >= 3 then
            local lat, cyr = {}, {}
            for k = i, j - 1 do
                lat[#lat + 1] = words[k].lat
                cyr[#cyr + 1] = words[k].cyrs[1]
            end
            if Bad(concat(lat), Collapse(cyr)) then
                for k = i, j - 1 do hide[k] = true end
                hidden = hidden + 1
            end
        end
        i = j > i and j or i + 1
    end
    if hidden == 0 then return s, 0 end
    for k, w in ipairs(words) do
        if hide[k] then
            for c = w.a, w.z do cs[c] = "*" end
        end
    end
    return concat(cs), hidden
end
