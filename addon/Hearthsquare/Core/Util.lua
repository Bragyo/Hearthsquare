-- Small shared helpers.
local _, HSQ = ...
local Util = {}
HSQ.Util = Util

local issecret = _G.issecretvalue

-- True when the game has hidden a value from addons (e.g. names inside instances).
function Util.IsSecret(v)
  return issecret ~= nil and v ~= nil and issecret(v) and true or false
end

---------------------------------------------------------------------------
-- Character names
--
-- On WoW: Forever a character has two names, a first name and a surname
-- ("Neo Andersons"), and there are no realms. First names are not unique: two
-- guildmates may both be called Rowan. The game writes the pair with a space on
-- screen and in chat, with another separator inside links and where a name is
-- typed ("Neo-Andersons"), and UnitName gives the two parts as two values.
--
-- Hearthsquare keeps, compares and shows every name the way the game shows it:
-- "First Surname". Every name is brought to that form where it comes in
-- (Util.UnitName for a unit, Util.FullName for text), and turned into the form
-- the game wants where it goes out (Util.LinkName).
---------------------------------------------------------------------------
Util.NAME_MAX = 64 -- bytes: two parts of up to 12 letters, an accented letter is 2 bytes

-- The full name, written the way the game shows it, from any of its forms:
-- "Neo Andersons", "Neo-Andersons", or the two values of UnitName.
function Util.FullName(name, surname)
  if type(name) ~= "string" or Util.IsSecret(name) or name == "" then return nil end
  if name:find(" ", 1, true) then return name end -- already the screen form
  if name:find("-", 1, true) then return (name:gsub("%-", " ", 1)) end -- the link form
  if Util.IsSecret(surname) then return nil end -- half a name is not a name
  if type(surname) == "string" and surname ~= "" then
    return name .. " " .. surname
  end
  return name
end

-- The old name of FullName (from when a hyphen was thought to start a realm).
-- It no longer drops anything.
function Util.ShortName(name)
  return Util.FullName(name)
end

-- The full name of a unit ("player", "raid7", "NPC" for a trade partner), or
-- nil when the game does not say or hides it.
function Util.UnitName(unit)
  local fn = _G.UnitName
  if type(fn) ~= "function" then return nil end
  local ok, name, surname = pcall(fn, unit)
  if not ok then return nil end
  return Util.FullName(name, surname)
end

-- True only when the game says plainly that this unit is a player. A creature,
-- a pet, a hidden ("secret") answer and an error all count as "not a player":
-- whatever is made for players (the card, the 3D character, reading gear) must
-- never be given a creature.
function Util.IsPlayerUnit(unit)
  if type(unit) ~= "string" or Util.IsSecret(unit) then return false end
  local fn = _G.UnitIsPlayer
  if type(fn) ~= "function" then return false end
  local ok, is = pcall(fn, unit)
  if not ok or Util.IsSecret(is) then return false end
  return is == true
end

-- True when the game has this unit in view and can draw its 3D figure. A player
-- in my group who is far away still has a unit name ("party2") but nothing to
-- draw (the game's own inspect window checks the same). Only a plain "no" counts:
-- no answer, or a hidden one, leaves it to the model to try.
function Util.UnitInView(unit)
  if type(unit) ~= "string" or Util.IsSecret(unit) then return false end
  local fn = _G.UnitIsVisible
  if type(fn) ~= "function" then return true end
  local ok, seen = pcall(fn, unit)
  if not ok or Util.IsSecret(seen) then return true end
  return seen ~= false
end

-- A full name the way the game wants it where a name is typed or sent to: a
-- whisper's target, an invite, "/w Neo-Andersons". The game's own function
-- does it when the client has one.
function Util.LinkName(name)
  if type(name) ~= "string" or Util.IsSecret(name) then return name end
  local N = _G.C_NameUtil
  if type(N) == "table" and type(N.ReplaceSurnameSeparatorWithLinkSeparator) == "function" then
    local ok, out = pcall(N.ReplaceSurnameSeparatorWithLinkSeparator, name)
    if ok and type(out) == "string" and out ~= "" and not Util.IsSecret(out) then return out end
  end
  return (name:gsub(" ", "-", 1))
end

-- The two parts of a full name: "Neo Andersons" -> "Neo", "Andersons".
function Util.FirstName(name)
  if type(name) ~= "string" or Util.IsSecret(name) then return nil end
  return name:match("^([^ %-]+)") or name
end

function Util.Surname(name)
  if type(name) ~= "string" or Util.IsSecret(name) then return nil end
  return name:match("^[^ %-]+[ %-](.+)$")
end

-- Are these the same character, in whatever form each is written?
function Util.SameName(a, b)
  local x = Util.FullName(a)
  return x ~= nil and x == Util.FullName(b)
end

-- Does a line of chat ("Neo Andersons receives loot: ...") name my character?
-- By the full name only: somebody else may have my first name.
function Util.NamesMe(text)
  local me = (HSQ.Members and HSQ.Members.me) or Util.UnitName("player")
  if not me or type(text) ~= "string" or Util.IsSecret(text) then return false end
  return text:find(me, 1, true) ~= nil or text:find(Util.LinkName(me), 1, true) ~= nil
end

-- A name somebody typed ("  neo-andersons ", "Neo  Andersons"): spaces tidied
-- and in the full form. The letters are kept as typed. nil for nothing.
function Util.TypedName(text)
  if type(text) ~= "string" or Util.IsSecret(text) then return nil end
  text = text:gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
  return Util.FullName(text)
end

-- A list of names somebody typed, one per comma, semicolon or line (a space
-- cannot separate them: it stands inside a name).
function Util.NameList(text)
  local out = {}
  for part in tostring(text or ""):gmatch("[^,;\r\n]+") do
    local name = Util.TypedName(part)
    if name then out[#out + 1] = name end
  end
  return out
end

-- Does a name contain this lower-case search text? Finds by first name, by
-- surname, and by the name in either written form.
function Util.NameHas(name, query)
  if type(name) ~= "string" or Util.IsSecret(name) then return false end
  local low = name:lower()
  if low:find(query, 1, true) then return true end
  if query:find("-", 1, true) then return low:find((query:gsub("%-", " ", 1)), 1, true) ~= nil end
  return false
end

function Util.Now()
  local fn = _G.GetServerTime or time
  return fn()
end

function Util.Clamp(x, lo, hi)
  if x < lo then return lo elseif x > hi then return hi end
  return x
end

function Util.Round(x, places)
  local m = 10 ^ (places or 0)
  return math.floor(x * m + 0.5) / m
end

function Util.DeepCopy(t, seen)
  if type(t) ~= "table" then return t end
  seen = seen or {}
  if seen[t] then return seen[t] end
  local copy = {}
  seen[t] = copy
  for k, v in pairs(t) do copy[Util.DeepCopy(k, seen)] = Util.DeepCopy(v, seen) end
  return copy
end

-- Fill missing keys in `t` from `defaults` (recursively). Existing values win.
function Util.ApplyDefaults(t, defaults)
  for k, v in pairs(defaults) do
    if t[k] == nil then
      t[k] = Util.DeepCopy(v)
    elseif type(v) == "table" and type(t[k]) == "table" then
      Util.ApplyDefaults(t[k], v)
    end
  end
  return t
end

function Util.Count(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

-- Keys in a stable order: numbers first (ascending), then strings, then others.
local typeRank = { number = 1, string = 2, boolean = 3 }
function Util.SortedKeys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    local ta, tb = type(a), type(b)
    if ta ~= tb then return (typeRank[ta] or 9) < (typeRank[tb] or 9) end
    if ta == "boolean" then return (a and 1 or 0) < (b and 1 or 0) end
    return a < b
  end)
  return keys
end

-- Run fn at most once per `interval` seconds; extra calls in between are merged
-- into one trailing call. Used to keep redraws and roster scans cheap.
function Util.Throttle(fn, interval)
  local last, pending = -math.huge, false
  local function run()
    pending = false
    last = GetTime()
    fn()
  end
  return function()
    if pending then return end
    local wait = interval - (GetTime() - last)
    if wait <= 0 then
      run()
    else
      pending = true
      C_Timer.After(wait, run)
    end
  end
end

-- Random delay in [lo, hi] seconds, so many clients don't answer at once.
function Util.Jitter(lo, hi)
  return lo + math.random() * (hi - lo)
end

-- How long to wait before answering something the whole guild heard. The more
-- guildmates are online, the wider the window, so the first answer (or its
-- one-packet claim) reaches the others before they send theirs.
function Util.ReplyWait(lo, online)
  return lo + math.random() * Util.Clamp((online or 0) / 20, 3, 20)
end

-- A per-key rate limit: limiter(key) is true at most `max` times (default 1)
-- in any `window` seconds for that key. Used so one player cannot make this
-- client answer the same request over and over.
function Util.Limiter(window, max)
  max = max or 1
  local hits, count, swept = {}, 0, 0
  return function(key)
    local now = GetTime()
    local h = hits[key]
    if h and now - h.t < window then
      if h.n >= max then return false end
      h.n = h.n + 1
      return true
    end
    if not h then
      -- forget keys whose window is over, so the table cannot grow without limit
      if count >= 200 and now - swept >= window / 4 then
        swept = now
        for k, v in pairs(hits) do
          if now - v.t >= window then hits[k] = nil; count = count - 1 end
        end
      end
      if count >= 2000 then return false end
      h = {}
      hits[key] = h
      count = count + 1
    end
    h.t, h.n = now, 1
    return true
  end
end

function Util.Trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Send a chat message (modern API when the game has it). Returns true if sent.
-- A whisper's target may be a full name: it goes out in the form the game wants.
function Util.SendChat(text, chatType, target)
  if chatType == "WHISPER" then target = Util.LinkName(target) end
  local C = _G.C_ChatInfo
  if C and C.SendChatMessage then return (pcall(C.SendChatMessage, text, chatType, nil, target)) end
  if _G.SendChatMessage then return (pcall(_G.SendChatMessage, text, chatType, nil, target)) end
  return false
end

-- A thin line (1 or 2 pixels) that the game can't round away at any UI scale.
function Util.Crisp(tex)
  if tex and tex.SetSnapToPixelGrid then tex:SetSnapToPixelGrid(false); tex:SetTexelSnappingBias(0) end
  return tex
end

-- The first letter as a capital, in our languages' alphabets (ASCII, Latin and Cyrillic).
function Util.Capital(s)
  local a, b = s:byte(1, 2)
  if not a then return s end
  if a < 128 then return s:sub(1, 1):upper() .. s:sub(2) end
  if a == 0xC3 and b >= 0xA0 and b ~= 0xB7 and b ~= 0xBF then return "\195" .. string.char(b - 32) .. s:sub(3) end
  if a == 0xD0 and b >= 0xB0 then return "\208" .. string.char(b - 32) .. s:sub(3) end
  if a == 0xD1 and b <= 0x8F then return "\208" .. string.char(b + 32) .. s:sub(3) end
  return s
end

-- A count in words that are right for exactly one: Util.Plural(n, L["1 item"], L["%d items"]).
-- one = the whole text for 1; many = the text with %d in it, for every other number.
function Util.Plural(n, one, many)
  if n == 1 then return one end
  return string.format(many, n)
end

-- Where a scroll area lands after one wheel notch when it moves by whole rows or
-- cards: stops = the top of each one (ascending pixels), at = where it is now,
-- down = true for scrolling down, range = the furthest it can go.
function Util.NextStop(stops, at, down, range)
  if type(stops) ~= "table" or type(at) ~= "number" or type(range) ~= "number" then return at end
  local target
  if down then
    for _, s in ipairs(stops) do
      if s > at + 0.5 then target = s break end
    end
    target = target or range
  else
    target = 0
    for _, s in ipairs(stops) do
      if s < at - 0.5 then target = s else break end
    end
  end
  return math.max(0, math.min(range, target))
end

-- Lower case that also works for accented Latin and Cyrillic letters (the game's
-- own string.lower only knows A to Z in UTF-8 text). For comparing, not for showing.
function Util.Lower(s)
  s = tostring(s or "")
  s = s:gsub("[A-Z]", string.lower)
  -- Latin-1 capitals (C3 80 to C3 9E, without the multiplication sign C3 97)
  s = s:gsub("\195([\128-\158])", function(c)
    local b = c:byte()
    if b == 151 then return nil end
    return "\195" .. string.char(b + 32)
  end)
  -- Cyrillic capitals (D0 90 to D0 AF) and the letter Yo (D0 81)
  s = s:gsub("\208([\144-\175])", function(c)
    local b = c:byte()
    if b < 160 then return "\208" .. string.char(b + 32) end
    return "\209" .. string.char(b - 32)
  end)
  s = s:gsub("\208\129", "\209\145")
  return s
end

-- Number of characters in a UTF-8 string (not bytes: Cyrillic is 2 bytes a letter).
function Util.Chars(s)
  local _, n = tostring(s or ""):gsub("[^\128-\191]", "")
  return n
end

-- Format a byte count for people ("1.2 KB").
function Util.FormatBytes(n)
  if n < 1024 then return string.format("%d B", n) end
  if n < 1024 * 1024 then return string.format("%.1f KB", n / 1024) end
  return string.format("%.2f MB", n / (1024 * 1024))
end

-- Chat helpers. The current client calls ChatFrameUtil.InsertLink / OpenChat;
-- the old global names are only deprecated aliases there, so prefer the new ones.
function Util.InsertLink(text)
  local CFU = _G.ChatFrameUtil
  if CFU and CFU.InsertLink then return CFU.InsertLink(text) end
  if _G.ChatEdit_InsertLink then return _G.ChatEdit_InsertLink(text) end
  return false
end

function Util.OpenChat(text)
  local CFU = _G.ChatFrameUtil
  if CFU and CFU.OpenChat then return CFU.OpenChat(text) end
  if _G.ChatFrame_OpenChat then return _G.ChatFrame_OpenChat(text) end
end

-- Open the chat box to whisper somebody, with `text` already typed when given.
-- The one place that writes a name after "/w": typed there, a name needs the
-- link form ("/w Neo-Andersons "), or the game reads the surname as the message.
function Util.Whisper(name, text)
  local to = Util.LinkName(Util.FullName(name))
  if type(to) ~= "string" or to == "" then return end
  return Util.OpenChat("/w " .. to .. " " .. (text or ""))
end

-- Link a thing in chat: into the open chat box, or open one with it.
function Util.LinkInChat(link)
  if type(link) ~= "string" then return end
  if not Util.InsertLink(link) then Util.OpenChat(link) end
end
