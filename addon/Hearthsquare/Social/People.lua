-- People I've Met: a private book of the players you have played with: where
-- you met, how often you were grouped, the dungeons and raids you ran together,
-- trades, how many whispers, and your own note and star.
--
-- Everything here stays on this computer. This file never calls HSQ.Comm or
-- HSQ.Ledger, and never keeps the text of a whisper (only how many there were).
--
-- Saved account-wide, keyed by the character's full name ("Neo Andersons": a
-- first name and a surname, as WoW: Forever shows it; there are no realms),
-- so the people met on any of your characters are in one book:
--   HSQ.DB:Account().people[name] = {
--     class, level, guild,                 as last seen
--     was, wasT,                           the guild they were in before (and when the change was seen)
--     first = { t, zone, how, as },        how = "party" | "raid" | "trade"; as = my character
--     last = { t, zone },
--     mine = { "Brannoc", ... },           which of my characters played with them
--     groups, trades, whispers,            counts
--     runs = { { t, place, raid, bosses, as }, ... }   newest first, at most People.MAX_RUNS
--     note, star,
--     black = { t, why },                  on my blacklist since t, with my reason (optional)
--   }
-- first.how = "list": a player I put on the blacklist by hand before ever
-- playing with them.
-- Names can be hidden inside dungeons and raids on this client, so the roster
-- read clearly last (usually just before zoning in) is kept as "who I am with",
-- and runs are credited to those players.
local _, HSQ = ...
local People = HSQ:NewModule("People")
local Util, L, Settings = HSQ.Util, HSQ.L, HSQ.Settings

People.MAX = 3000        -- people kept at most
People.MAX_RUNS = 15     -- runs kept per person
People.NOTE_MAX = 200    -- characters in my own note
People.WHY_MAX = 80      -- characters in my reason for a blacklist entry
People.REENTER = 1800    -- walking back in within this many seconds continues the same run
People.RESUME = 900      -- logging back in within this many seconds continues the same group

local DAY, HOUR = 86400, 3600

Settings:Define({
  key = "rememberPeople", category = "privacy", default = true,
  label = "Remember people I play with",
  help = "Keeps a private book of the players you group or trade with: where you met, the dungeons and raids you ran together and your own notes. It is kept on this computer only and is never sent to anyone.",
  onChange = function(on)
    if on then People:ReadGroup() end
    HSQ:Fire("PEOPLE_CHANGED")
  end,
})
Settings:Define({
  key = "peopleTooltips", category = "privacy", default = true,
  label = "Show what I know about a player in their tooltip",
  help = "When you hover over a player you have met, their tooltip shows one line from your book and your own note. Only you see it.",
})

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
-- A game call that may fail or not exist on this client.
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if ok then return a, b, c end
end

-- The value, unless the game has hidden it.
local function clear(v)
  if Util.IsSecret(v) then return nil end
  return v
end

-- A readable, non-empty piece of text of a sensible length (or nil).
local function words(v, max)
  if Util.IsSecret(v) or type(v) ~= "string" or v == "" or #v > (max or 64) then return nil end
  return v
end

local function remembering()
  return Settings:Get("rememberPeople") ~= false
end

local myName
local function me()
  if not myName then myName = Util.UnitName("player") end
  return myName
end

local function zone()
  return words((call(_G.GetRealZoneText)))
end

-- A player's name as the book keeps it: the full name the way the game shows
-- it ("Neo Andersons"), whichever form it arrives in (see Core/Util.lua).
local fullName = Util.FullName
People.FullName = fullName

-- The full name of a unit (nil when the game does not say).
local unitName = Util.UnitName

local function lastSeen(rec)
  local t = type(rec.last) == "table" and rec.last.t or (type(rec.first) == "table" and rec.first.t)
  return type(t) == "number" and t or 0
end

-- Two entries turn out to be one player (the same name written two ways):
-- the counts add up, the runs are put together, a note and a star survive.
local function mergeInto(rec, other)
  for _, k in ipairs({ "groups", "trades", "whispers" }) do
    local n = (tonumber(rec[k]) or 0) + (tonumber(other[k]) or 0)
    if n > 0 then rec[k] = n end
  end
  rec.note = rec.note or other.note
  rec.black = rec.black or other.black
  rec.star = not rec.black and (rec.star or other.star) or nil
  rec.class, rec.level, rec.guild = rec.class or other.class, rec.level or other.level, rec.guild or other.guild
  local a, b = type(rec.first) == "table" and tonumber(rec.first.t), type(other.first) == "table" and tonumber(other.first.t)
  if b and (not a or b < a) then rec.first = other.first end
  if lastSeen(other) > lastSeen(rec) then rec.last = other.last end
  if type(other.runs) == "table" then
    if type(rec.runs) ~= "table" then rec.runs = {} end
    for _, r in ipairs(other.runs) do rec.runs[#rec.runs + 1] = r end
    table.sort(rec.runs, function(x, y) return (tonumber(x.t) or 0) > (tonumber(y.t) or 0) end)
    for i = #rec.runs, People.MAX_RUNS + 1, -1 do rec.runs[i] = nil end
  end
  if type(other.mine) == "table" then
    if type(rec.mine) ~= "table" then rec.mine = {} end
    for _, n in ipairs(other.mine) do
      local have = false
      for _, m in ipairs(rec.mine) do if m == n then have = true end end
      if not have and #rec.mine < 20 then rec.mine[#rec.mine + 1] = n end
    end
  end
end

-- namesFrom: when this computer began to keep full names. An entry older than
-- that under a first name alone ("Neo") was written when surnames were dropped.
local namesFrom
local function book()
  local acc = HSQ.DB and HSQ.DB.Account and HSQ.DB:Account()
  if type(acc) ~= "table" then return nil end
  if type(acc.people) ~= "table" then acc.people = {} end
  if type(acc.peopleNamesFrom) ~= "number" then
    acc.peopleNamesFrom = Util.Now()
    acc.peopleRealmsFrom = nil -- (an earlier version took the surname for a realm)
    -- once: entries that version wrote as "Neo-Andersons" are "Neo Andersons"
    local moves = {}
    for name in pairs(acc.people) do
      if type(name) == "string" and name:find("-", 1, true) then moves[#moves + 1] = name end
    end
    for _, old in ipairs(moves) do
      local new, rec = fullName(old), acc.people[old]
      if new and new ~= old and type(rec) == "table" then
        acc.people[old] = nil
        if type(acc.people[new]) == "table" then mergeInto(acc.people[new], rec) else acc.people[new] = rec end
      end
    end
  end
  namesFrom = acc.peopleNamesFrom
  return acc.people
end

local function runsOf(rec)
  return type(rec.runs) == "table" and rec.runs or {}
end

-- Did I ever play or trade with them? Not somebody who is in the book only
-- because I put them on the blacklist by hand.
local function met(rec)
  if type(rec.first) ~= "table" or rec.first.how ~= "list" then return true end
  return (tonumber(rec.groups) or 0) > 0 or (tonumber(rec.trades) or 0) > 0 or #runsOf(rec) > 0
end

-- The book changed: tell open screens, at most once a second.
local fire = Util.Throttle(function() HSQ:Fire("PEOPLE_CHANGED") end, 1)

-- Cut text to `max` characters (letters, not bytes: Cyrillic is 2 bytes a letter).
local function clampChars(s, max)
  if Util.Chars(s) <= max then return s end
  local i, n, len = 1, 0, #s
  while i <= len and n < max do
    local c = s:byte(i)
    i = i + (c < 0x80 and 1 or c < 0xE0 and 2 or c < 0xF0 and 3 or 4)
    n = n + 1
  end
  return s:sub(1, i - 1)
end

-- My own note: one line of plain text, at most People.NOTE_MAX characters.
local function cleanNote(text)
  if type(text) ~= "string" then return "" end
  text = text:gsub("%c", " "):gsub("|", "")
  return Util.Trim(clampChars(Util.Trim(text), People.NOTE_MAX))
end

-- My reason for a blacklist entry: one short line of plain text, or nil.
local function cleanWhy(text)
  if type(text) ~= "string" then return nil end
  text = text:gsub("%c", " "):gsub("|", "")
  text = Util.Trim(clampChars(Util.Trim(text), People.WHY_MAX))
  return text ~= "" and text or nil
end

-- "today", "yesterday", "3 days ago", or the date once it is long ago.
function People.Ago(t)
  if type(t) ~= "number" then return "" end
  local days = math.floor((Util.Now() - t) / DAY)
  if days <= 0 then return L["today"] end
  if days > 60 then return string.format(L["on %s"], date("%d %b %Y", t)) end
  return Util.Plural(days, L["yesterday"], L["%d days ago"])
end

---------------------------------------------------------------------------
-- Who I am with right now, and the run in progress
---------------------------------------------------------------------------
-- with[name] = true: in my group and remembered.
-- with[name] = false: in my group, but forgotten by hand: left alone until they leave.
local with = {}
-- blackWith[name] = true: a blacklisted player in my group I have been warned about
-- (once for each time they are in it). Never saved.
local blackWith = {}
-- The dungeon or raid in progress: { place, raid, t, left }. left = when I walked out.
local run
-- The player in the open trade window: { name, class, level, guild }.
local trade
local lastPrune = 0
-- Names the game had not loaded yet: the group is read again a little later (a few times at most).
local retries, retrying = 0, false

-- Kept across a reload or a short disconnect, so the same group is not counted twice.
local function save()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) ~= "table" then return end
  if next(with) == nil and not run then char.peopleNow = nil return end
  local names = {}
  for name, keep in pairs(with) do names[name] = keep and 1 or 0 end
  char.peopleNow = { t = Util.Now(), with = names, run = run }
end

local function restore()
  with, run = {}, nil
  local char = HSQ.DB and HSQ.DB.char
  local saved = type(char) == "table" and char.peopleNow
  if type(saved) ~= "table" or type(saved.t) ~= "number" or Util.Now() - saved.t > People.RESUME then return end
  if type(saved.with) == "table" then
    for name, v in pairs(saved.with) do
      name = fullName(name) -- (saved a moment ago by a version that wrote "Neo-Andersons")
      if name then with[name] = (v == 1) end
    end
  end
  local r = saved.run
  if type(r) == "table" and type(r.place) == "string" and type(r.t) == "number" then
    run = { place = r.place, raid = r.raid and true or false, t = r.t, left = type(r.left) == "number" and r.left or nil }
  end
end

-- Class, level and guild of a unit, each only when the game shows it.
local function readUnit(unit)
  local info = {}
  local _, class = call(_G.UnitClass, unit)
  info.class = words(class, 20)
  local level = clear((call(_G.UnitLevel, unit)))
  if type(level) == "number" and level > 0 then info.level = level end
  info.guild = words((call(_G.GetGuildInfo, unit)))
  return info
end

-- Write what was read into the record. True when anything changed.
local function describe(rec, info)
  local dirty = false
  if info.class and rec.class ~= info.class then rec.class = info.class; dirty = true end
  if info.level and rec.level ~= info.level then rec.level = info.level; dirty = true end
  -- no guild read is not "left the guild": the game says nothing about players out of sight
  if info.guild and rec.guild ~= info.guild then
    if rec.guild then rec.was, rec.wasT = rec.guild, Util.Now() end
    rec.guild = info.guild
    dirty = true
  end
  return dirty
end

-- Seen just now, where I am, on this character.
local function touch(rec)
  local mine, where = me(), zone()
  if type(rec.last) ~= "table" then rec.last = {} end
  rec.last.t = Util.Now()
  if where then rec.last.zone = where end
  if mine then
    if type(rec.mine) ~= "table" then rec.mine = {} end
    for _, n in ipairs(rec.mine) do if n == mine then return end end
    -- my own character, written by its first name alone before surnames were kept
    local first = Util.FirstName(mine)
    for i, n in ipairs(rec.mine) do
      if n == first then
        rec.mine[i] = mine
        if type(rec.first) == "table" and rec.first.as == first then rec.first.as = mine end
        return
      end
    end
    if #rec.mine < 20 then rec.mine[#rec.mine + 1] = mine end
  end
end

-- First names of the players in my group as read just now: { [first] = how many }.
local inSight = {}

-- Is `name` the only player an old entry under the first name `first` can
-- belong to? Not when a guildmate has that first name (the entry may be
-- theirs), two players in my group have it, or the book already holds
-- somebody else with it.
local function onlyOne(first, name)
  local M = HSQ.Members
  if M and M.FullNameOf then
    local hit, why = M:FullNameOf(first)
    if hit or why then return false end
  end
  if (inSight[first] or 0) > 1 then return false end
  for other in pairs(book() or {}) do
    if type(other) == "string" and other ~= name and other ~= first and Util.FirstName(other) == first then return false end
  end
  return true
end
People._OnlyOne = onlyOne

-- The record for a name; how = "party" | "raid" | "trade" makes one for somebody new.
-- Returns the record and whether it is new.
local function ensure(name, how)
  local b = book()
  if not b then return nil end
  local rec = b[name]
  if type(rec) == "table" then
    -- on the blacklist by hand until now: this is where we first met
    if how and type(rec.first) == "table" and rec.first.how == "list" then
      rec.first = { t = Util.Now(), zone = zone(), how = how, as = me() }
    end
    return rec, false
  end
  if not how then return nil end
  -- An entry written before the book kept surnames is under the first name
  -- alone. When that player is met again the entry moves to their full name
  -- instead of a second one being started. Never when it could be somebody
  -- else's: a guildmate has that first name, another player in the book or in
  -- my group has it, or the entry is not that old.
  local bare = Util.Surname(name) and Util.FirstName(name)
  local old = bare and b[bare]
  if type(old) == "table" and namesFrom and (type(old.first) == "table" and tonumber(old.first.t) or 0) < namesFrom
    and People._OnlyOne(bare, name) then
    b[name], b[bare] = old, nil
    return old, false
  end
  -- make room first (at most once an hour), so the newcomer is never the one dropped
  if GetTime() - lastPrune >= HOUR then People:Prune() end
  local now = Util.Now()
  rec = { first = { t = now, zone = zone(), how = how, as = me() }, last = { t = now }, groups = 0 }
  b[name] = rec
  return rec, true
end

-- This person's entry for the run in progress (made when missing). Second
-- value: true when it was made just now.
local function credit(name)
  local b = book()
  local rec = b and b[name]
  if type(rec) ~= "table" or not run then return nil end
  if type(rec.runs) ~= "table" then rec.runs = {} end
  local r = rec.runs[1]
  if type(r) == "table" and r.place == run.place and r.t == run.t then return r, false end
  r = { t = run.t, place = run.place, raid = run.raid and true or false, bosses = 0, as = me() }
  table.insert(rec.runs, 1, r)
  for i = #rec.runs, People.MAX_RUNS + 1, -1 do rec.runs[i] = nil end
  return r, true
end

-- The dungeon or raid I am in: its Atlas name and whether it is a raid.
local function currentPlace()
  local A = HSQ.Atlas
  if not (A and A.Current) then return nil end
  local ok, name, raid = pcall(A.Current, A)
  if not ok then return nil end
  name = words(name, 60)
  if name then return name, clear(raid) and true or false end
end

-- true inside a dungeon or raid, false outside, nil when the game will not say.
local function inside()
  local ok, inInstance, kind = pcall(_G.IsInInstance)
  if not ok or Util.IsSecret(inInstance) or Util.IsSecret(kind) then return nil end
  return (inInstance and (kind == "party" or kind == "raid")) and true or false
end

-- A nudge when somebody I have a note or a star for joins my group.
local nudged = Util.Limiter(HOUR)
function People:Nudge(name, rec)
  if rec.black then return false end -- (the blacklist warning says it, with my reason)
  if not (rec.star or rec.note) or not (HSQ.Notify and HSQ.Notify.Show) then return false end
  if not nudged(name) then return false end
  HSQ.Notify:Show({
    title = string.format(L["%s is in your group"], name),
    text = rec.note and string.format(L["Your note: %s"], rec.note) or L["You marked them as someone to remember."],
    icon = "Interface\\Icons\\INV_Misc_GroupNeedMore",
  })
  return true
end

---------------------------------------------------------------------------
-- What feeds the book
---------------------------------------------------------------------------
-- Open, continue or close the run, and credit it to everybody I am with.
function People:CheckPlace()
  if not remembering() then return end
  local place, raid = currentPlace()
  local now = Util.Now()
  local dirty = false
  if place then
    local continues = run ~= nil and run.place == place and (not run.left or now - run.left < People.REENTER)
    if not continues then
      if next(with) == nil then
        -- alone in there: nothing to open, and whatever ran before is over
        if run and not run.left then run.left = now; save() end
        return
      end
      run = { place = place, raid = raid, t = now }
    end
    run.left = nil
    for name, keep in pairs(with) do
      if keep then
        local _, made = credit(name)
        if made then dirty = true end
      end
    end
  elseif run and not run.left and inside() == false then
    run.left = now -- walked out: the run is closed (a run without a boss stays as a visit)
  end
  save()
  if dirty then fire() end
end

-- Read my party or raid: who is there, and what the game shows about them.
function People:ReadGroup()
  -- (with remembering switched off the group is still read, only to warn about the blacklist)
  local keep = remembering()
  local mine = me()
  if not mine or not book() then return end
  local inRaid = clear((call(_G.IsInRaid))) and true or false
  local inGroup = inRaid or (clear((call(_G.IsInGroup))) and true or false)
  if not inGroup then
    if next(blackWith) ~= nil then blackWith = {} end
    if next(with) ~= nil then with = {} end
    if keep then self:CheckPlace() end
    return
  end

  -- seen[name] = unit, for every member whose name the game shows
  local seen, n, unclear, unloaded = {}, 0, false, false
  local prefix, max = inRaid and "raid" or "party", inRaid and 40 or 4
  for i = 1, max do
    local unit = prefix .. i
    local ok, name, surname = pcall(_G.UnitName, unit) -- two values: first name, surname
    if ok then
      if Util.IsSecret(name) or Util.IsSecret(surname) then
        unclear = true -- hidden (inside a dungeon or raid)
      elseif type(name) == "string" then
        local short = fullName(name, surname)
        local player = clear((call(_G.UnitIsPlayer, unit)))
        if not short or short == "" or name == _G.UNKNOWNOBJECT or name == "Unknown" then
          unclear, unloaded = true, true -- not loaded yet
        elseif short ~= mine and player ~= false and not seen[short] then
          seen[short] = unit
          n = n + 1
        end
      end
    end
  end
  -- fewer names than members: some could not be read, so nobody is taken off the list
  local total = clear((call(_G.GetNumGroupMembers)))
  if type(total) == "number" then
    if n < total - 1 then unclear = true end
  elseif n == 0 then
    unclear = true
  end

  self:WarnGroup(seen, unclear)
  if keep then
    local how = inRaid and "raid" or "party"
    local dirty = false
    inSight = {}
    for name in pairs(seen) do
      local first = Util.FirstName(name)
      inSight[first] = (inSight[first] or 0) + 1
    end
    for name, unit in pairs(seen) do
      local known = with[name]
      if known ~= false then
        local rec, new = ensure(name, how)
        if rec then
          if known == nil then
            -- newly in my group: one more time we were grouped
            rec.groups = (tonumber(rec.groups) or 0) + 1
            with[name] = true
            dirty = true
            if not new then self:Nudge(name, rec) end
          end
          touch(rec)
          if describe(rec, readUnit(unit)) then dirty = true end
        end
      end
    end
    if not unclear then
      for name in pairs(with) do
        if not seen[name] then with[name] = nil end
      end
    end
    self:CheckPlace() -- saves, and credits a run in progress to anyone who joined
    if dirty then fire() end
  end
  if not unloaded then
    retries = 0
  elseif not retrying and retries < 3 then
    retries, retrying = retries + 1, true
    C_Timer.After(5, function() retrying = false; People:ReadGroup() end)
  end
end

-- A boss went down: one more for everybody I am with.
function People:OnEncounterEnd(_, _, _, _, success)
  if not remembering() or Util.IsSecret(success) or success ~= 1 then return end
  self:CheckPlace()
  if not run or run.left then return end
  local b = book()
  local dirty = false
  for name, keep in pairs(with) do
    if keep then
      local r = credit(name)
      if r then
        r.bosses = (tonumber(r.bosses) or 0) + 1
        touch(b[name])
        dirty = true
      end
    end
  end
  if dirty then fire() end
end

-- The trade window opened: remember who it is with (the game calls them "NPC").
function People:OnTradeShow()
  trade = nil
  if not remembering() then return end
  local name = unitName("NPC")
  if not name or name == "" or name == me() or name == _G.UNKNOWNOBJECT then return end
  trade = readUnit("NPC")
  trade.name = name
end

-- The game's own "Trade complete." notice is the only sign a trade went through.
function People:OnInfoMessage(kind, text)
  if not trade then return end
  local done, cancelled = false, false
  if not Util.IsSecret(text) and type(text) == "string" then
    done = _G.ERR_TRADE_COMPLETE ~= nil and text == _G.ERR_TRADE_COMPLETE
    cancelled = _G.ERR_TRADE_CANCELLED ~= nil and text == _G.ERR_TRADE_CANCELLED
  end
  if not done and not cancelled and not Util.IsSecret(kind) and type(kind) == "number" then
    local id = clear((call(_G.GetGameMessageInfo, kind)))
    done, cancelled = id == "ERR_TRADE_COMPLETE", id == "ERR_TRADE_CANCELLED"
  end
  if cancelled then trade = nil return end
  if not done then return end
  local info = trade
  trade = nil
  self:CountTrade(info.name, info)
end

function People:CountTrade(name, info)
  if not remembering() or type(name) ~= "string" or name == me() then return false end
  local rec = ensure(name, "trade")
  if not rec then return false end
  rec.trades = (tonumber(rec.trades) or 0) + 1
  touch(rec)
  if type(info) == "table" then describe(rec, info) end
  fire()
  return true
end

-- A whisper from somebody in the book: counted, never read or kept.
function People:OnWhisper(sender)
  if not remembering() or Util.IsSecret(sender) then return end
  local b = book()
  local name = fullName(sender)
  local rec = b and name and b[name]
  if type(rec) ~= "table" then return end
  rec.whispers = (tonumber(rec.whispers) or 0) + 1
  fire()
end

---------------------------------------------------------------------------
-- Keeping the book small
---------------------------------------------------------------------------
-- Over the limit: first the people seen longest ago who have no note, no star
-- and no runs; then the oldest of the rest; the blacklist goes last of all.
-- Returns how many were dropped.
function People:Prune()
  lastPrune = GetTime()
  local b = book()
  if not b then return 0 end
  local list = {}
  for name, rec in pairs(b) do
    if type(name) ~= "string" or type(rec) ~= "table" then
      b[name] = nil
    else
      local black = type(rec.black) == "table"
      local keep = black or rec.note ~= nil or rec.star == true or #runsOf(rec) > 0
      list[#list + 1] = { name = name, t = lastSeen(rec), keep = keep, black = black }
    end
  end
  local over = #list - People.MAX
  if over <= 0 then return 0 end
  table.sort(list, function(a, c)
    if a.black ~= c.black then return not a.black end
    if a.keep ~= c.keep then return not a.keep end
    if a.t ~= c.t then return a.t < c.t end
    return a.name < c.name
  end)
  for i = 1, over do b[list[i].name] = nil end
  fire()
  return over
end

---------------------------------------------------------------------------
-- Reading the book
---------------------------------------------------------------------------
-- The record for a player, or nil when I never met them.
function People:Get(name)
  local b = book()
  local short = fullName(name)
  local rec = b and short and b[short]
  return type(rec) == "table" and rec or nil
end

function People:Count()
  local n = 0
  for _, rec in pairs(book() or {}) do
    if type(rec) == "table" then n = n + 1 end
  end
  return n
end

-- The names I am grouped with right now (the roster read clearly last).
function People:With()
  local out = {}
  for name, keep in pairs(with) do if keep then out[#out + 1] = name end end
  table.sort(out)
  return out
end

-- The run in progress (or the one just left), for tests and the curious.
function People:Run() return run end

-- The numbers for the page: { people, week, notes, starred, runs }.
function People:Stats()
  local out = { people = 0, week = 0, notes = 0, starred = 0, runs = 0 }
  local now, seenRun = Util.Now(), {}
  for _, rec in pairs(book() or {}) do
    if type(rec) == "table" then
      out.people = out.people + 1
      local first = type(rec.first) == "table" and tonumber(rec.first.t) or 0
      if now - first <= 7 * DAY then out.week = out.week + 1 end
      if rec.note then out.notes = out.notes + 1 end
      if rec.star then out.starred = out.starred + 1 end
      -- one run with four others is still one run
      for _, r in ipairs(runsOf(rec)) do
        if type(r) == "table" then
          local key = tostring(r.place) .. "\1" .. tostring(r.t) .. "\1" .. tostring(r.as)
          if not seenRun[key] then seenRun[key] = true; out.runs = out.runs + 1 end
        end
      end
    end
  end
  return out
end

-- The people for the page.
--   opts = { text = search, sort = "recent" | "runs" | "name", starred = bool, online = bool, black = bool }
--   The search finds by first name, by surname, and by the name written either way.
--   online = true: only the guildmates and friends who are online now.
--   black = true: only the players on my blacklist.
-- Each entry: { name, rec, class, level, guild, note, star, last, zone, place, runs, groups, trades,
--               presence, black, met }   presence: see People:Presence (nil for somebody the game says
--               nothing about); black: the blacklist entry { t, why } or nil; met: false for somebody
--               who is in the book only because I put them on the blacklist by hand
function People:List(opts)
  opts = type(opts) == "table" and opts or {}
  local query = type(opts.text) == "string" and Util.Trim(opts.text):lower() or ""
  local out = {}
  for name, rec in pairs(book() or {}) do
    local black = type(rec) == "table" and type(rec.black) == "table" and rec.black or nil
    if type(name) == "string" and type(rec) == "table" and (not opts.starred or rec.star) and (not opts.black or black) then
      local runs = runsOf(rec)
      local keep = query == ""
      if not keep then
        local hay = { name, rec.guild or "", rec.note or "", type(rec.last) == "table" and rec.last.zone or "",
          type(rec.first) == "table" and rec.first.zone or "", black and black.why or "" }
        for _, r in ipairs(runs) do
          if type(r) == "table" and type(r.place) == "string" then hay[#hay + 1] = r.place end
        end
        keep = table.concat(hay, "\n"):lower():find(query, 1, true) ~= nil or Util.NameHas(name, query)
      end
      local presence = keep and self:Presence(name) or nil
      if keep and opts.online and not (presence and presence.online) then keep = false end
      if keep then
        out[#out + 1] = {
          name = name, rec = rec, class = rec.class, level = rec.level, guild = rec.guild, note = rec.note,
          star = rec.star and true or false, last = lastSeen(rec),
          zone = (type(rec.last) == "table" and rec.last.zone) or (type(rec.first) == "table" and rec.first.zone) or nil,
          place = type(runs[1]) == "table" and runs[1].place or nil,
          runs = #runs, groups = tonumber(rec.groups) or 0, trades = tonumber(rec.trades) or 0,
          presence = presence, black = black, met = met(rec),
        }
      end
    end
  end
  local sort = opts.sort
  table.sort(out, function(a, c)
    if sort == "name" then return a.name < c.name end
    if sort == "runs" and a.runs ~= c.runs then return a.runs > c.runs end
    if a.last ~= c.last then return a.last > c.last end
    return a.name < c.name
  end)
  return out
end

-- ONE short line: the most telling thing I know about a player. nil when I never met them.
function People:Summary(name)
  local rec = self:Get(name)
  if not rec then return nil end
  -- never played with them: on the blacklist by hand
  if not met(rec) then return (self:BlackSince(name)) end
  local r = runsOf(rec)[1]
  if type(r) == "table" and type(r.place) == "string" then
    return string.format(L["Ran %s together %s"], r.place, People.Ago(r.t))
  end
  local when = People.Ago(lastSeen(rec))
  if (tonumber(rec.groups) or 0) > 0 then
    local where = type(rec.last) == "table" and rec.last.zone
    if where then return string.format(L["In your group in %s, %s"], where, when) end
    return string.format(L["In your group %s"], when)
  end
  if (tonumber(rec.trades) or 0) > 0 then return string.format(L["Traded with you %s"], when) end
  return string.format(L["Met %s"], when)
end

-- Short sentences built from the record, newest facts first.
function People:AutoNotes(name)
  local rec = self:Get(name)
  if not rec then return {} end
  local dated = {}

  -- the dungeons and raids, by place (the three run most recently)
  local places, byPlace = {}, {}
  for _, r in ipairs(runsOf(rec)) do
    if type(r) == "table" and type(r.place) == "string" then
      local p = byPlace[r.place]
      if not p then
        p = { place = r.place, n = 0, bosses = 0, t = 0 }
        byPlace[r.place] = p
        places[#places + 1] = p
      end
      p.n = p.n + 1
      p.bosses = p.bosses + (tonumber(r.bosses) or 0)
      if (tonumber(r.t) or 0) > p.t then p.t = tonumber(r.t) or 0 end
    end
  end
  table.sort(places, function(a, c) return a.t > c.t end)
  for i = 1, math.min(3, #places) do
    local p = places[i]
    local text
    if p.n == 1 then
      text = string.format(L["Ran %s together %s"], p.place, People.Ago(p.t))
    else
      text = string.format(L["Ran %s together %d times, last %s"], p.place, p.n, People.Ago(p.t))
    end
    if p.bosses > 0 then text = text .. " (" .. Util.Plural(p.bosses, L["1 boss"], L["%d bosses"]) .. ")" end
    dated[#dated + 1] = { t = p.t, text = text, order = #dated }
  end
  if rec.was and rec.guild then
    dated[#dated + 1] = { t = tonumber(rec.wasT) or 0, text = string.format(L["Was in <%s>, now in <%s>"], rec.was, rec.guild), order = #dated }
  end
  table.sort(dated, function(a, c)
    if a.t ~= c.t then return a.t > c.t end
    return a.order < c.order
  end)

  local out = {}
  for _, fact in ipairs(dated) do out[#out + 1] = fact.text end
  -- the counts
  local groups, trades, whispers = tonumber(rec.groups) or 0, tonumber(rec.trades) or 0, tonumber(rec.whispers) or 0
  if groups > 0 then out[#out + 1] = Util.Plural(groups, L["In your group 1 time"], L["In your group %d times"]) end
  if trades > 0 then out[#out + 1] = Util.Plural(trades, L["Traded 1 time"], L["Traded %d times"]) end
  if whispers > 0 then out[#out + 1] = Util.Plural(whispers, L["Whispered you 1 time"], L["Whispered you %d times"]) end
  -- my other characters who played with them
  local first = type(rec.first) == "table" and rec.first or nil
  local others = {}
  for _, n in ipairs(type(rec.mine) == "table" and rec.mine or {}) do
    if type(n) == "string" and not (first and n == first.as) then others[#others + 1] = n end
  end
  if #others > 0 then out[#out + 1] = string.format(L["Also played with them on %s"], table.concat(others, ", ")) end
  -- where it began: the oldest fact, so the last line (nothing for somebody I never played with)
  if first and type(first.t) == "number" and first.how ~= "list" then
    local where = type(first.zone) == "string" and first.zone or L["an unknown place"]
    local day, as = date("%d %b", first.t), type(first.as) == "string" and first.as or "?"
    if first.how == "raid" then
      out[#out + 1] = string.format(L["Met in a raid in %s on %s, on %s"], where, day, as)
    elseif first.how == "trade" then
      out[#out + 1] = string.format(L["Met through a trade in %s on %s, on %s"], where, day, as)
    else
      out[#out + 1] = string.format(L["Met in a party in %s on %s, on %s"], where, day, as)
    end
  end
  return out
end

-- The one or two lines added to a player's tooltip.
function People:TooltipLines(name)
  local rec = self:Get(name)
  if not rec then return {} end
  local out = { self:Summary(name) }
  if rec.note then out[#out + 1] = string.format(L["Your note: %s"], rec.note) end
  return out
end

---------------------------------------------------------------------------
-- My own note and star, and forgetting
---------------------------------------------------------------------------
-- My note about a player, or nil.
function People:Note(name)
  local rec = self:Get(name)
  return rec and rec.note or nil
end

-- Set (or with "" or nil: remove) my note. Only for people in the book.
function People:SetNote(name, text)
  local rec = self:Get(name)
  if not rec then return false end
  text = cleanNote(text)
  rec.note = text ~= "" and text or nil
  fire()
  return true
end

-- (No star for somebody on the blacklist: one mark at a time.)
function People:SetStar(name, on)
  local rec = self:Get(name)
  if not rec or (on and rec.black) then return false end
  rec.star = on and true or nil
  fire()
  return true
end

---------------------------------------------------------------------------
-- My blacklist: players I would rather not play with again
--
-- A mark on the entry in this book, with my reason. It stays on this computer
-- like everything else here: nothing is sent, and nobody is declined, removed
-- or ignored by it. All it does is tell me (People:Warn).
---------------------------------------------------------------------------
People.BLACK_ICON = "Interface\\RaidFrame\\ReadyCheck-NotReady"

-- Is anybody in my party or raid called this, as far as the game shows?
local function inMyGroup(name)
  local inRaid = clear((call(_G.IsInRaid))) and true or false
  for i = 1, inRaid and 40 or 4 do
    if unitName((inRaid and "raid" or "party") .. i) == name then return true end
  end
  return false
end

-- The blacklist entry of a player: { t = since when, why = my reason or nil }. nil when they are not on it.
function People:Blacklisted(name)
  local rec = self:Get(name)
  local b = rec and rec.black
  return type(b) == "table" and b or nil
end

-- May this player go on my blacklist? Anybody but me.
function People:CanBlacklist(name)
  name = fullName(name)
  return name ~= nil and name ~= me() and #name <= (Util.NAME_MAX or 64) and book() ~= nil
end

-- Put a player on my blacklist, with my reason (optional, one short line).
-- Somebody who is not in the book yet gets an entry. A star does not stay.
function People:Blacklist(name, why)
  name = fullName(name)
  if not name or not self:CanBlacklist(name) then return false end
  local b = book()
  local rec = b[name]
  local now = Util.Now()
  if type(rec) ~= "table" then
    rec = { first = { t = now, how = "list", as = me() }, last = { t = now }, groups = 0 }
    b[name] = rec
  end
  rec.black = { t = now, why = cleanWhy(why) }
  rec.star = nil
  -- in my group right now: I know, no warning about somebody I just listed
  if with[name] ~= nil or inMyGroup(name) then blackWith[name] = true end
  fire()
  return true
end

-- Take a player off my blacklist. Somebody I never played with, and have no
-- note about, leaves the book with it: nothing is left to remember.
function People:Unblacklist(name)
  name = fullName(name)
  local rec = name and self:Get(name)
  if not rec or not rec.black then return false end
  rec.black = nil
  blackWith[name] = nil
  if not met(rec) and not rec.note then book()[name] = nil end
  fire()
  return true
end

-- "On your blacklist: left after the first wipe" (or without a reason). nil when they are not on it.
function People:BlackLine(name)
  local b = self:Blacklisted(name)
  if not b then return nil end
  if type(b.why) == "string" and b.why ~= "" then return string.format(L["On your blacklist: %s"], b.why) end
  return L["On your blacklist"]
end

-- "On your blacklist since 10 Dec 2026: left after the first wipe". nil when they are not on it.
function People:BlackSince(name)
  local b = self:Blacklisted(name)
  if not b then return nil end
  local day = type(b.t) == "number" and date("%d %b %Y", b.t) or "?"
  if type(b.why) == "string" and b.why ~= "" then
    return string.format(L["On your blacklist since %s: %s"], day, b.why)
  end
  return string.format(L["On your blacklist since %s"], day)
end

-- Tell me that a blacklisted player is in my group (how = "group") or invites
-- me (how = "invite"): a notice and one line of chat, with my reason. Returns
-- true when it was said.
function People:Warn(name, how)
  local line = self:BlackLine(name)
  if not line then return false end
  local title = string.format(how == "invite" and L["%s invites you to a group"] or L["%s is in your group"], name)
  if HSQ.Notify and HSQ.Notify.Show then
    HSQ.Notify:Show({ title = title, text = line, icon = People.BLACK_ICON, long = true })
  end
  HSQ:Print("|cffff6060" .. title .. ". " .. line .. "|r")
  return true
end

-- The group as read just now (seen[name] = unit): warn once about each
-- blacklisted player in it, and again only after they have left and come back.
function People:WarnGroup(seen, unclear)
  for name in pairs(seen) do
    if not blackWith[name] and self:Blacklisted(name) then
      blackWith[name] = true
      self:Warn(name, "group")
    end
  end
  if not unclear then
    for name in pairs(blackWith) do
      if not seen[name] then blackWith[name] = nil end
    end
  end
end

-- A group invite arrived (the game's PARTY_INVITE_REQUEST: the inviter's name
-- and GUID). The game's own question stays as it is: this only says so when
-- the inviter is on my blacklist, at most once a minute for one player.
local invitedBy = Util.Limiter(60)
function People:OnInvite(name, guid)
  local who
  local typed = fullName(name)
  if typed and self:Blacklisted(typed) then who = typed end
  if not who and guid ~= nil and not Util.IsSecret(guid) and type(_G.GetPlayerInfoByGUID) == "function" then
    -- (the sixth and seventh values: the name, and what stands behind it)
    local ok, _, _, _, _, _, first, last = pcall(_G.GetPlayerInfoByGUID, guid)
    if ok and not Util.IsSecret(first) and not Util.IsSecret(last) then
      local byGuid = fullName(first, last)
      if byGuid and self:Blacklisted(byGuid) then who = byGuid end
    end
  end
  if not who or not invitedBy(who) then return false end
  return self:Warn(who, "invite")
end

-- Forget one player. While they stay in my group they are not written down again.
function People:Forget(name)
  local b = book()
  local short = fullName(name)
  if not b or not short or b[short] == nil then return false end
  b[short] = nil
  blackWith[short] = nil
  if with[short] ~= nil then with[short] = false end
  if trade and trade.name == short then trade = nil end
  save()
  fire()
  return true
end

-- Forget everybody.
function People:ForgetAll()
  local acc = HSQ.DB and HSQ.DB.Account and HSQ.DB:Account()
  if type(acc) ~= "table" then return false end
  acc.people = {}
  blackWith = {}
  for name in pairs(with) do with[name] = false end
  run, trade = nil, nil
  save()
  fire()
  return true
end

---------------------------------------------------------------------------
-- Who is online now
--
-- The game says who is online for two kinds of people without being asked:
-- guildmates (the roster) and the players on my own friends list. For anybody
-- else it has to be asked with a who-search, which the game only allows from
-- a real click: People:Check is called by the Check button, never by a timer.
-- Nothing here is saved or sent to anyone.
---------------------------------------------------------------------------
-- The game's friends lists by full name (read again when they change).
local friendsMap, friendsAt
local function gameFriends()
  local now = GetTime()
  if friendsMap and now - friendsAt < 5 then return friendsMap end
  friendsMap, friendsAt = {}, now
  local F = HSQ.Friends
  if F and F.GameFriends then
    local ok, rows = pcall(F.GameFriends, F)
    if ok and type(rows) == "table" then
      for _, r in ipairs(rows) do
        if type(r) == "table" and type(r.name) == "string" then friendsMap[r.name] = r end
      end
    end
  end
  return friendsMap
end

-- Is this player on my friends list in the game?
function People:IsFriend(name)
  name = fullName(name)
  return name ~= nil and gameFriends()[name] ~= nil
end

-- What the game shows right now about a guildmate or a friend:
--   { online = bool, level, zone, via = "guild" | "friend" }
-- nil for everybody else (the game says nothing about them until asked).
function People:Presence(name)
  name = fullName(name)
  if not name then return nil end
  local M = HSQ.Members
  local m = M and M.byName and M.byName[name]
  if m then
    local on = m.online == true
    local level = clear(m.level)
    return { online = on, level = type(level) == "number" and level > 0 and level or nil,
      zone = on and words(m.zone) or nil, via = "guild" }
  end
  local f = gameFriends()[name]
  if f then
    local on = f.online == true
    return { online = on, level = f.level, zone = on and words(f.area) or nil, via = "friend" }
  end
  return nil
end

-- May this player be added to my friends list from the book? Not me, and not
-- somebody who is on it already.
function People:CanAddFriend(name)
  name = fullName(name)
  if not name or name == me() or self:IsFriend(name) then return false end
  local F, B = _G.C_FriendList, _G.C_BattleNet
  return (type(F) == "table" and type(F.AddFriend) == "function")
    or (type(B) == "table" and type(B.SendTitleFriendInviteByName) == "function")
end

-- Add a player to my friends list in the game (from a click). The same calls
-- the game's own "Add friend" box makes; the name goes out in the form a
-- typed name has ("Neo-Andersons"). Returns true when the game was asked.
function People:AddFriend(name)
  name = fullName(name)
  if not name or not self:CanAddFriend(name) then return false end
  local F, B = _G.C_FriendList, _G.C_BattleNet
  local to, asked = Util.LinkName(name), false
  if type(B) == "table" and type(B.SendTitleFriendInviteByName) == "function" and call(B.AreTitleFriendsEnabled) == true then
    asked = pcall(B.SendTitleFriendInviteByName, to)
  elseif type(F) == "table" and type(F.AddFriend) == "function"
    and (type(F.IsLegacyFriendSystemEnabled) ~= "function" or call(F.IsLegacyFriendSystemEnabled) ~= false) then
    asked = pcall(F.AddFriend, to)
  end
  if not asked then
    HSQ:Print(L["The game did not let Hearthsquare add a friend just now."])
    return false
  end
  friendsMap = nil
  HSQ:Print(string.format(L["Asked the game to add %s to your friends list."], name))
  if HSQ.Friends and HSQ.Friends.Request then HSQ.Friends:Request() end
  return true
end

---------------------------------------------------------------------------
-- The game's own Ignore list (from a click). The blacklist never touches it.
---------------------------------------------------------------------------
-- Can the menu offer Ignore for this player? Not for me.
function People:CanIgnore(name)
  name = fullName(name)
  if not name or name == me() then return false end
  local F = _G.C_FriendList
  return type(F) == "table" and type(F.AddIgnore) == "function" and type(F.DelIgnore) == "function"
end

-- Is this player on my Ignore list in the game? (Asked with the name in both
-- of its forms: the game's own menu passes the name as it has it.)
function People:IsIgnored(name)
  name = fullName(name)
  local F = _G.C_FriendList
  if not name or type(F) ~= "table" then return false end
  local fn = F.IsOnIgnoredList or F.IsIgnored
  return clear((call(fn, Util.LinkName(name)))) == true or clear((call(fn, name))) == true
end

-- Ignore a player in the game, or stop ignoring them. The same calls the
-- game's own Ignore makes; the name goes out in the form a typed name has
-- ("Neo-Andersons"). Returns true when the game was asked.
function People:SetIgnored(name, on)
  name = fullName(name)
  if not name or not self:CanIgnore(name) then return false end
  local F = _G.C_FriendList
  local to = Util.LinkName(name)
  local ok, done
  if on then
    ok, done = pcall(F.AddIgnore, to)
  else
    ok, done = pcall(F.DelIgnore, to)
    if ok and clear(done) == false and to ~= name then ok, done = pcall(F.DelIgnore, name) end
  end
  if not ok or clear(done) == false then
    HSQ:Print(L["The game did not change your Ignore list just now."])
    return false
  end
  HSQ:Print(string.format(on and L["Asked the game to ignore %s."] or L["Asked the game to stop ignoring %s."], name))
  return true
end

People.CHECK_EVERY = 5    -- seconds between two who-searches
People.CHECK_TIMEOUT = 8  -- seconds to wait for the game's answer

-- checks[name] = { t = when (GetTime), at = when (clock), online, level, zone, guild, failed }
-- This session only: never saved.
local checks = {}
local lastCheck = -math.huge
local pending -- { name, id, quiet = { frames whose who-event was switched off } }
local checkId = 0

-- The game's own Who window opens itself whenever a who-list arrives (its
-- frame listens for the same event). For the moment of a check that frame
-- stops listening, unless the player has the window open.
local WHO_FRAMES = { "LFGWhoListFrame", "WhoFrame", "FriendsFrame" }
-- Returns the frames switched off, and whether the player has the window open.
local function quietWhoWindow()
  local quiet, open = {}, false
  for _, key in ipairs(WHO_FRAMES) do
    local frame = _G[key]
    if type(frame) == "table" and type(frame.IsEventRegistered) == "function" and type(frame.UnregisterEvent) == "function" then
      local ok, listening = pcall(frame.IsEventRegistered, frame, "WHO_LIST_UPDATE")
      local okS, shown = pcall(frame.IsShown, frame)
      if ok and listening then
        if okS and shown then
          open = true
        elseif pcall(frame.UnregisterEvent, frame, "WHO_LIST_UPDATE") then
          quiet[#quiet + 1] = frame
        end
      end
    end
  end
  return quiet, open
end

local function finishCheck(result)
  local p = pending
  if not p then return end
  pending = nil
  for _, frame in ipairs(p.quiet) do pcall(frame.RegisterEvent, frame, "WHO_LIST_UPDATE") end
  -- back to how the game keeps it while its own Who window is closed
  local F = _G.C_FriendList
  if not p.open and type(F) == "table" then call(F.SetWhoToUi, false) end
  result = result or { failed = true }
  result.t, result.at = GetTime(), Util.Now()
  checks[p.name] = result
  fire()
  -- asked from a menu, away from the card: the answer goes to the chat window
  if p.tell then
    local text = People:OnlineLine(p.name)
    if text then HSQ:Print(p.name .. ": " .. text) end
  end
end

-- Seconds until the next check is allowed (0 when one may be made now).
function People:CheckWait()
  if pending then return People.CHECK_TIMEOUT end
  return math.max(0, People.CHECK_EVERY - (GetTime() - lastCheck))
end

-- Can the Check button do anything for this player? Not for me, and not for
-- a guildmate or a friend (the game already says whether they are online).
function People:CanCheck(name)
  name = fullName(name)
  if not name or name == me() or self:Presence(name) then return false end
  local F = _G.C_FriendList
  return type(F) == "table" and type(F.SendWho) == "function"
end

-- Ask the game whether this exact player is online. MUST be called straight
-- from a click (the game refuses a who-search from anywhere else). Returns
-- true when asked; false and "wait" when the last check was under five
-- seconds ago. The answer arrives with the game's who-list event; with
-- tell = true it is also written to the chat window (for a menu, where no
-- card shows it).
function People:Check(name, tell)
  name = fullName(name)
  if not name or not self:CanCheck(name) then return false, "no" end
  if pending or GetTime() - lastCheck < People.CHECK_EVERY then return false, "wait" end
  local F = _G.C_FriendList
  lastCheck = GetTime()
  checkId = checkId + 1
  local id = checkId
  local quiet, open = quietWhoWindow()
  pending = { name = name, id = id, quiet = quiet, open = open, tell = tell and true or nil }
  call(F.SetWhoToUi, true) -- the answer as a list (the event), not as lines of chat
  -- the game's own search for one exact player (what a shift-click on a name in chat sends)
  local tag = type(_G.WHO_TAG_EXACT) == "string" and _G.WHO_TAG_EXACT or "x-"
  local origin = _G.Enum and _G.Enum.SocialWhoOrigin and _G.Enum.SocialWhoOrigin.Item or nil
  local ok = pcall(F.SendWho, tag .. Util.LinkName(name), origin)
  if not ok then finishCheck(nil) return false, "no" end
  -- (this timer only gives up on an answer that never came; it sends nothing)
  C_Timer.After(People.CHECK_TIMEOUT, function()
    if pending and pending.id == id then finishCheck(nil) end
  end)
  fire()
  return true
end

-- The who-list arrived: is the player I asked about in it?
function People:OnWhoList()
  local p = pending
  if not p then return end
  local F = _G.C_FriendList
  local n = type(F) == "table" and clear((call(F.GetNumWhoResults))) or 0
  if type(n) ~= "number" then n = 0 end
  local result = { online = false }
  local first = Util.FirstName(p.name)
  for i = 1, math.min(n, 50) do
    local info = call(F.GetWhoInfo, i)
    if type(info) == "table" and not Util.IsSecret(info.fullName) then
      local who = fullName(info.fullName)
      -- (a list of one that gives the first name alone is still the player asked for)
      if who == p.name or (n == 1 and who == first) then
        local level = clear(info.level)
        result = { online = true, level = type(level) == "number" and level > 0 and level or nil,
          zone = words(info.area), guild = words(info.fullGuildName), class = words(info.filename, 20) }
        break
      end
    end
  end
  finishCheck(result)
  -- seen online: the book learns their level and guild as well
  local rec = result.online and self:Get(p.name)
  if rec and describe(rec, { level = result.level, guild = result.guild, class = result.class }) then fire() end
end

-- The answer of the last check of this player in this session, or nil:
--   { t, at, online, level, zone, guild }, or { t, at, failed = true } when the game gave none.
-- Second value: true while a check of them is waiting for its answer.
function People:Checked(name)
  name = fullName(name)
  if not name then return nil, false end
  return checks[name], (pending ~= nil and pending.name == name)
end

-- "checked just now", "checked 2 minutes ago"
function People.CheckedAgo(check)
  if type(check) ~= "table" or type(check.t) ~= "number" then return "" end
  local minutes = math.floor((GetTime() - check.t) / 60)
  if minutes < 1 then return L["checked just now"] end
  return Util.Plural(minutes, L["checked 1 minute ago"], L["checked %d minutes ago"])
end

-- One line about where somebody is: "level 60, Winterspring, <Guild>".
function People.Whereabouts(level, where, guild)
  local parts = {}
  if type(level) == "number" then parts[#parts + 1] = string.format(L["level %d"], level) end
  if type(where) == "string" and where ~= "" then parts[#parts + 1] = where end
  if type(guild) == "string" and guild ~= "" then parts[#parts + 1] = "<" .. guild .. ">" end
  return table.concat(parts, ", ")
end

-- The line for a person's card: what is known about whether they are online.
-- Returns the text and a state: "online", "offline", "asking" or nil (nothing known).
function People:OnlineLine(name)
  local p = self:Presence(name)
  if p then
    if not p.online then return L["Offline"], "offline" end
    local rec = self:Get(name)
    local detail = People.Whereabouts(p.level, p.zone, p.via == "friend" and rec and rec.guild or nil)
    return detail ~= "" and string.format(L["Online: %s"], detail) or L["Online"], "online"
  end
  local check, asking = self:Checked(name)
  if asking then return L["Asking the game..."], "asking" end
  if not check then return nil, nil end
  local when = People.CheckedAgo(check)
  if check.failed then return string.format(L["The game gave no answer (%s)"], when), "offline" end
  if not check.online then return string.format(L["Not online (%s)"], when), "offline" end
  local detail = People.Whereabouts(check.level, check.zone, check.guild)
  local text = detail ~= "" and string.format(L["Online: %s"], detail) or L["Online"]
  return text .. " (" .. when .. ")", "online"
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------
function People:OnEnable()
  lastPrune = GetTime()
  restore()
  -- who is online: the roster and the friends list say so themselves
  HSQ:On("ROSTER_UPDATED", function(_, diff)
    if type(diff) ~= "table" or not diff.any then return end
    local b = book()
    if not b then return end
    for _, list in ipairs({ diff.cameOnline, diff.wentOffline, diff.joined, diff.left }) do
      for _, name in ipairs(list or {}) do
        if b[name] then fire() return end
      end
    end
  end)
  HSQ:On("FRIENDS_CHANGED", function() friendsMap = nil; fire() end)
  HSQ:OnWoW("FRIENDLIST_UPDATE", function() friendsMap = nil end)
  HSQ:OnWoW("WHO_LIST_UPDATE", function() People:OnWhoList() end)
  -- a raid roster changes in bursts: read it once the burst is over
  local readSoon = Util.Throttle(function() People:ReadGroup() end, 2)
  local placeSoon = Util.Throttle(function() People:CheckPlace() end, 2)
  HSQ:OnWoW("GROUP_ROSTER_UPDATE", readSoon)
  -- (the first value is the inviter's name, the eighth their GUID)
  HSQ:OnWoW("PARTY_INVITE_REQUEST", function(name, _, _, _, _, _, _, guid) People:OnInvite(name, guid) end)
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", function()
    People:CheckPlace()
    C_Timer.After(3, function() People:ReadGroup() end)
  end)
  HSQ:OnWoW("ZONE_CHANGED_NEW_AREA", placeSoon)
  HSQ:OnWoW("ENCOUNTER_END", function(...) People:OnEncounterEnd(...) end)
  HSQ:OnWoW("TRADE_SHOW", function() People:OnTradeShow() end)
  HSQ:OnWoW("UI_INFO_MESSAGE", function(kind, text) People:OnInfoMessage(kind, text) end)
  -- only the sender is taken from a whisper: its text never reaches this file's functions
  HSQ:OnWoW("CHAT_MSG_WHISPER", function(_, sender) People:OnWhisper(sender) end)
  HSQ:OnWoW("PLAYER_LOGOUT", function() if next(with) ~= nil or run then save() end end)
  C_Timer.After(3, function() People:ReadGroup() end)
  C_Timer.After(30, function() People:Prune() end)

  -- a player I have met, under the mouse: one line from the book, and my note
  local P = _G.TooltipDataProcessor
  local E = _G.Enum and _G.Enum.TooltipDataType
  if P and P.AddTooltipPostCall and E and E.Unit then
    P.AddTooltipPostCall(E.Unit, function(tooltip)
      if tooltip ~= GameTooltip or not Settings:Get("peopleTooltips") then return end
      local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
      if not ok or Util.IsSecret(unit) or type(unit) ~= "string" then return end
      local player = clear((call(_G.UnitIsPlayer, unit)))
      if not player then return end
      local name = unitName(unit)
      if not name or name == me() then return end
      local lines = People:TooltipLines(name)
      local black = People:BlackLine(name)
      if black then tooltip:AddLine(black, 1, 0.38, 0.38, true) end
      -- (somebody I never played with: the first line would only say the same again)
      local rec = black and People:Get(name)
      if lines[1] and not (rec and not met(rec)) then
        tooltip:AddLine(lines[1], 0.82, 0.74, 0.55, true)
      end
      if lines[2] then tooltip:AddLine(lines[2], 1, 0.82, 0, true) end
    end)
  end
end
