-- Reputations shared with the guild, for the Hall of Legends (only with the member's consent).
--
-- What is shared is small: for each faction the game lists for me, its number
-- and how I stand with it (1 = hated ... 8 = exalted), at most 80 factions, as
-- one short text. Nothing else about a faction leaves my computer.
--
-- It travels like professions and gear: nobody sends anything on their own.
-- A member who opens the Reputation page asks the guild once ("UQ"); everybody
-- who shares answers by whisper ("UA") after a short random wait, and not again
-- in this session while their standings stay the same.
--
-- Privacy category "reputation": switched off, nothing is read for sending and
-- nothing is answered; a member who asked for privacy is never stored or listed,
-- and the copy held of them is deleted.
local _, HSQ = ...
local Reputation = HSQ:NewModule("Reputation")
local Util = HSQ.Util

Reputation.MAX_FACTIONS = 80     -- factions sent and kept per member
Reputation.MAX_ID = 100000       -- faction numbers above this are refused
Reputation.MAX_LISTED = 400      -- lines of the game's own list looked at in one read
Reputation.READ_GAP = 30         -- seconds between two reads of my own standings
Reputation.ASK_GAP = 600         -- seconds between two requests to the guild (opening the page)
Reputation.ASK_FORCED = 30       -- ... and when asked for by hand
Reputation.ANSWER_WINDOW = 180   -- answers are taken this long after I asked
Reputation.ANSWER_GAP = 600      -- one answer per asker in this many seconds
Reputation.KEEP = 400            -- members whose standings are kept
Reputation.KEEP_DAYS = 60        -- a copy older than this is dropped
Reputation.version = 0           -- goes up whenever anything the page is built from changes

local MAX_PACKED = Reputation.MAX_FACTIONS * 8
local EXALTED, REVERED, HONORED, FRIENDLY = 8, 7, 6, 5

local function whole(n)
  return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
  local s = ""
  repeat
    local d = n % 36
    s = B36:sub(d + 1, d + 1) .. s
    n = (n - d) / 36
  until n == 0
  return s
end

-- This guild's saved reputations: people[name] = { t = when the owner read them, s = packed text, got }.
local function cache()
  local g = HSQ.DB:Guild()
  if not g then return nil end
  local c = g.reputation
  if type(c) ~= "table" then c = {}; g.reputation = c end
  if type(c.people) ~= "table" then c.people = {} end
  return c
end
Reputation._cache = cache

local function isPrivate(name)
  return HSQ.Privacy:Asked(name, "reputation")
end

local function changed()
  Reputation.version = Reputation.version + 1
  Reputation.summary = nil
  if Reputation.announce then Reputation.announce() end
end

---------------------------------------------------------------------------
-- Standings as one short text: "faction.standing,faction.standing", the
-- faction's number in base 36, the standing a digit from 1 to 8, factions in
-- number order (so the same standings always give the same text).
---------------------------------------------------------------------------
local function validId(id)
  return whole(id) and id >= 1 and id <= Reputation.MAX_ID and id == math.floor(id)
end

local function validStanding(s)
  return whole(s) and s >= 1 and s <= 8 and s == math.floor(s)
end

function Reputation.Pack(standings)
  local ids = {}
  for id in pairs(standings) do ids[#ids + 1] = id end
  table.sort(ids)
  local out = {}
  for i, id in ipairs(ids) do out[i] = b36(id) .. "." .. standings[id] end
  return table.concat(out, ",")
end

-- The table for a packed text, and how many factions it holds. nil when the
-- text is not exactly what Pack writes (it comes from another player).
function Reputation.Unpack(s)
  if type(s) ~= "string" or #s > MAX_PACKED or s:find("[^0-9a-z%.,]") then return nil end
  local out, n = {}, 0
  if s == "" then return out, 0 end
  if s:sub(-1) == "," then return nil end
  local pos = 1
  while pos <= #s do
    local stop = s:find(",", pos, true) or (#s + 1)
    local a, b = s:sub(pos, stop - 1):match("^([0-9a-z]+)%.([1-8])$")
    local id = (a and #a <= 4) and tonumber(a, 36) or nil
    if not validId(id) or out[id] then return nil end
    n = n + 1
    if n > Reputation.MAX_FACTIONS then return nil end
    out[id] = tonumber(b)
    pos = stop + 1
  end
  return out, n
end

-- Standings as given to Store: a packed text, or my own table { [faction] = standing }.
local function clean(v)
  if type(v) == "string" then return (Reputation.Unpack(v)) end
  if type(v) ~= "table" then return nil end
  local out, n = {}, 0
  for id, standing in pairs(v) do
    if not validId(id) or not validStanding(standing) then return nil end
    n = n + 1
    if n > Reputation.MAX_FACTIONS then return nil end
    out[id] = standing
  end
  return out
end

-- (the unpacked tables are kept in memory only, while the text they came from is the stored one)
local decoded = {}
local function standingsOf(name, p)
  local c = decoded[name]
  if c and c.src == p.s then return c.t end
  local t = Reputation.Unpack(p.s) or {}
  decoded[name] = { src = p.s, t = t }
  return t
end

---------------------------------------------------------------------------
-- Reading my own standings from the game
---------------------------------------------------------------------------
local function plainValue(v)
  if v == nil or Util.IsSecret(v) then return nil end
  return v
end

-- { [faction number] = standing 1..8 } for the factions the game lists for me
-- (headings that are not factions themselves are skipped), and how many. nil
-- when the game has no list to give. Factions folded away under a closed
-- heading are not listed by the game, so they are not read either.
function Reputation:ReadMine()
  local out, n = {}, 0
  local function take(id, standing, header, headerWithRep)
    id, standing = plainValue(id), plainValue(standing)
    if Util.IsSecret(header) or Util.IsSecret(headerWithRep) then return end
    if header and not headerWithRep then return end
    if n < self.MAX_FACTIONS and validId(id) and validStanding(standing) and not out[id] then
      out[id] = standing
      n = n + 1
    end
  end
  local C = _G.C_Reputation
  if type(C) == "table" and type(C.GetNumFactions) == "function" and type(C.GetFactionDataByIndex) == "function" then
    local ok, count = pcall(C.GetNumFactions)
    if ok and type(count) == "number" and not Util.IsSecret(count) then
      for i = 1, math.min(count, self.MAX_LISTED) do
        local got, d = pcall(C.GetFactionDataByIndex, i)
        if got and type(d) == "table" and not Util.IsSecret(d) then
          take(d.factionID, d.reaction, d.isHeader, d.isHeaderWithRep)
        end
      end
      return out, n
    end
  end
  if type(_G.GetNumFactions) == "function" and type(_G.GetFactionInfo) == "function" then
    local ok, count = pcall(_G.GetNumFactions)
    if ok and type(count) == "number" and not Util.IsSecret(count) then
      for i = 1, math.min(count, self.MAX_LISTED) do
        -- name, description, standing, barMin, barMax, barValue, atWar, canToggleAtWar, isHeader, isCollapsed, hasRep, isWatched, isChild, factionID
        local got, _, _, standing, _, _, _, _, _, header, _, hasRep, _, _, id = pcall(_G.GetFactionInfo, i)
        if got then take(id, standing, header, hasRep) end
      end
      return out, n
    end
  end
  return nil
end

-- Read my standings now (at most once in READ_GAP seconds unless forced) and
-- keep them. Returns true when they were read.
function Reputation:Refresh(force)
  if not HSQ.DB:GuildKey() or not HSQ.Members.me then return false end
  -- (kept private: my standings are not even read)
  if not HSQ.Privacy:Allows("reputation") then return false end
  local now = GetTime()
  if not force and now - (self.lastRead or -math.huge) < self.READ_GAP then return false end
  self.lastRead = now
  local ok, mine = pcall(self.ReadMine, self)
  if not ok or type(mine) ~= "table" then return false end
  if next(mine) ~= nil then self:Store(HSQ.Members.me, { t = Util.Now(), s = mine }) end
  return true
end

---------------------------------------------------------------------------
-- Storing
---------------------------------------------------------------------------
-- Store a member's standings: d = { t = when the owner read them, s = packed
-- text (or my own table) }. Returns true when something new was stored.
function Reputation:Store(name, d)
  if type(name) ~= "string" or name == "" or #name > Util.NAME_MAX or type(d) ~= "table" then return false end
  local c = cache()
  if not c then return false end
  local me = HSQ.Members.me
  if name ~= me then
    -- a member who asked to keep their reputations private: no copy is kept
    if isPrivate(name) then self:Forget(name); return false end
    -- only members are kept
    if not HSQ.Members:Get(name) then return false end
  end
  if not whole(d.t) or d.t < 0 then return false end
  local standings = clean(d.s)
  if not standings then return false end
  local now = Util.Now()
  local t = math.min(math.floor(d.t), now) -- (never dated in the future: the owner's clock may run ahead)
  local packed = Reputation.Pack(standings)
  local old = c.people[name]
  if type(old) == "table" and old.s == packed then
    -- the same standings: only when they were read moves on
    if t > (old.t or 0) then old.t = t end
    old.got = now
    return false
  end
  local isNew = type(old) ~= "table"
  c.people[name] = { t = t, s = packed, got = now }
  decoded[name] = nil
  if isNew then self:Trim() end
  changed()
  return true
end

-- Keep at most KEEP members: the copies heard longest ago go first (never my own).
function Reputation:Trim()
  local c = cache()
  if not c then return 0 end
  local names = {}
  for name in pairs(c.people) do names[#names + 1] = name end
  if #names <= self.KEEP then return 0 end
  local me = HSQ.Members.me
  local function got(name)
    local p = c.people[name]
    return name == me and math.huge or (type(p) == "table" and tonumber(p.got) or 0)
  end
  table.sort(names, function(a, b)
    local ga, gb = got(a), got(b)
    if ga ~= gb then return ga < gb end
    return a < b
  end)
  local gone = #names - self.KEEP
  for i = 1, gone do
    c.people[names[i]] = nil
    decoded[names[i]] = nil
  end
  return gone
end

function Reputation:Forget(name)
  local c = cache()
  decoded[name] = nil
  if c and c.people[name] ~= nil then
    c.people[name] = nil
    changed()
    return true
  end
  return false
end
HSQ.Privacy:OnForget("reputation", function(name)
  if name ~= HSQ.Members.me then Reputation:Forget(name) end
end)

-- Forget everybody who is no longer in the guild, who asked for privacy, or
-- whose copy is very old. Needs a real roster (with me in it). Returns how many went.
function Reputation:Prune(now)
  local c, M = cache(), HSQ.Members
  if not c or HSQ.DB.newerSave or not (M.loaded and (M.count or 0) > 0 and M.me and M.byName[M.me]) then return nil end
  now = now or Util.Now()
  local gone = 0
  for name, p in pairs(c.people) do
    if type(name) ~= "string" or type(p) ~= "table" or type(p.s) ~= "string" or not M.byName[name]
      or (name ~= M.me and (isPrivate(name) or now - (tonumber(p.got) or 0) > self.KEEP_DAYS * 86400)) then
      c.people[name] = nil
      if type(name) == "string" then decoded[name] = nil end
      gone = gone + 1
    end
  end
  if gone > 0 then changed() end
  return gone
end

-- A member's standings: { [faction number] = standing } and when they were
-- read, or nil (also for a member who keeps them private).
function Reputation:Get(name)
  local c = cache()
  local p = c and c.people[name]
  if type(p) ~= "table" or type(p.s) ~= "string" or isPrivate(name) then return nil end
  if name ~= HSQ.Members.me and not HSQ.Members:Get(name) then return nil end
  return standingsOf(name, p), p.t
end

---------------------------------------------------------------------------
-- For the page
---------------------------------------------------------------------------
-- Every member whose standings are known and may be shown, most exalted first:
--   { { name, exalted, revered, honored, friendly (how many factions at exactly
--       that standing), met (factions in their list), t (when read) } }
-- with the guild's numbers: rows.n, rows.factions (different factions anybody
-- has met), rows.exalted, rows.revered (revered or higher), rows.honored
-- (honored or higher: standings of all members added together) and
-- rows.private (members who keep their reputations private).
-- Worked out once and kept until something changes.
function Reputation:Summary()
  local M, Privacy = HSQ.Members, HSQ.Privacy
  local stamp = self.version .. ":" .. tostring(M.version) .. ":" .. tostring(HSQ.Ledger and HSQ.Ledger.version)
  local s = self.summary
  if s and s.stamp == stamp then return s.rows end
  local rows = { n = 0, factions = 0, exalted = 0, revered = 0, honored = 0, private = 0 }
  self.summary = { stamp = stamp, rows = rows }
  local c = cache()
  if not c then return rows end
  local me = M.me
  local requests = Privacy:Requests()
  local mineOff = not Privacy:Allows("reputation")
  local met = {}
  for name, p in pairs(c.people) do
    if M.byName[name] and type(p) == "table" and type(p.s) == "string" then
      local private
      if name == me then private = mineOff
      else
        local set = requests[name]
        private = set ~= nil and set.reputation == true
      end
      if not private then
        local r = { name = name, exalted = 0, revered = 0, honored = 0, friendly = 0, met = 0, t = tonumber(p.t) or 0 }
        for id, standing in pairs(standingsOf(name, p)) do
          r.met = r.met + 1
          if not met[id] then met[id] = true; rows.factions = rows.factions + 1 end
          if standing == EXALTED then r.exalted = r.exalted + 1
          elseif standing == REVERED then r.revered = r.revered + 1
          elseif standing == HONORED then r.honored = r.honored + 1
          elseif standing == FRIENDLY then r.friendly = r.friendly + 1 end
        end
        if r.met > 0 then
          rows[#rows + 1] = r
          rows.exalted = rows.exalted + r.exalted
          rows.revered = rows.revered + r.exalted + r.revered
          rows.honored = rows.honored + r.exalted + r.revered + r.honored
        end
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.exalted ~= b.exalted then return a.exalted > b.exalted end
    if a.revered ~= b.revered then return a.revered > b.revered end
    if a.honored ~= b.honored then return a.honored > b.honored end
    if a.friendly ~= b.friendly then return a.friendly > b.friendly end
    return a.name < b.name
  end)
  rows.n = #rows
  for name, set in pairs(requests) do
    if name ~= me and set.reputation and M.byName[name] then rows.private = rows.private + 1 end
  end
  if me and M.byName[me] and mineOff then rows.private = rows.private + 1 end
  return rows
end

---------------------------------------------------------------------------
-- Sharing
---------------------------------------------------------------------------
-- Ask the guild for reputations (the page does this when it opens). Returns
-- true when a request went out; otherwise false and why: "soon" or "off".
function Reputation:Ask(force)
  -- Guild data on Light or Manual: an automatic ask waits until data may come (Core/DataFlow.lua)
  local DF = HSQ.DataFlow
  if not force and DF and not DF:Allowed("heavy") then DF:Defer("UQ", function() Reputation:Ask(false) end); return false, "later" end
  if not HSQ.DB:GuildKey() then return false, "off" end
  local now = GetTime()
  if now - (self.lastAsk or -math.huge) < (force and self.ASK_FORCED or self.ASK_GAP) then return false, "soon" end
  self.lastAsk = now
  self:Refresh(false)
  if HSQ.Comm:Send("UQ", {}, "GUILD", nil, "BULK") then
    self.askedAt = now
    return true
  end
  return false, "off"
end

-- What I answer with: my own standings, when I share them (nil otherwise).
function Reputation:Mine()
  if not HSQ.Privacy:Allows("reputation") then return nil end
  local c = cache()
  local p = c and c.people[HSQ.Members.me]
  if type(p) ~= "table" or type(p.s) ~= "string" or p.s == "" then return nil end
  return { t = p.t, s = p.s }
end

function Reputation:OnEnable()
  local Comm = HSQ.Comm
  local me = HSQ.Members.me

  -- the page hears about changes at most once a second, however many answers arrive
  self.announce = Util.Throttle(function() HSQ:Fire("REPUTATION_UPDATED") end, 1)
  HSQ:On("PRIVACY_CHANGED", function() Reputation.version = Reputation.version + 1; Reputation.summary = nil end)
  HSQ:On("SETTING_CHANGED", function(key)
    if key ~= "share.reputation" and key ~= "*" then return end
    Reputation.version = Reputation.version + 1
    Reputation.summary = nil
    if Reputation.announce then Reputation.announce() end
  end)

  -- members who left are forgotten: once after login, and whenever somebody leaves
  local tries = 0
  local function tidy()
    tries = tries + 1
    if Reputation:Prune() == nil and tries < 10 then C_Timer.After(30, tidy) end
  end
  C_Timer.After(50, tidy)
  HSQ:On("ROSTER_UPDATED", function(_, diff)
    if type(diff) == "table" and type(diff.left) == "table" then
      for _, name in ipairs(diff.left) do Reputation:Forget(name) end
    end
  end)

  -- Somebody asks the guild. Members only, on the guild channel only (anyone
  -- can whisper an addon message), one answer per asker in ten minutes, and not
  -- the same standings twice to the same member in one session.
  local askLimit = Util.Limiter(self.ANSWER_GAP)
  local told, toldCount = {}, 0
  Comm:Register("UQ", function(_, sender, channel)
    if channel ~= "GUILD" or sender == me or not HSQ.Members:Has(sender) then return end
    if not HSQ.Privacy:Allows("reputation") or not askLimit(sender) then return end
    C_Timer.After(Util.ReplyWait(1, HSQ.Members.online), function()
      -- (my sharing may have been switched off while this waited)
      if not HSQ.Privacy:Allows("reputation") or not HSQ.Members:Has(sender) then return end
      Reputation:Refresh(false)
      local mine = Reputation:Mine()
      if not mine or told[sender] == mine.s then return end
      if Comm:Send("UA", mine, "WHISPER", sender, "BULK") then
        if told[sender] == nil then
          if toldCount >= 500 then told, toldCount = {}, 0 end
          toldCount = toldCount + 1
        end
        told[sender] = mine.s
      end
    end)
  end)

  -- An answer: only by whisper from a member, only while I am waiting for
  -- answers to my own question, and only so many from one member.
  local answerLimit = Util.Limiter(60, 2)
  Comm:Register("UA", function(d, sender, channel)
    if type(d) ~= "table" or channel ~= "WHISPER" or sender == me or not HSQ.Members:Has(sender) then return end
    local at = Reputation.askedAt
    if not at or GetTime() - at > Reputation.ANSWER_WINDOW then return end
    if not answerLimit(sender) then return end
    Reputation:Store(sender, d)
  end)
end
