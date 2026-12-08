-- Roster history (kept on this PC): who joined, left, was promoted or levelled
-- up, when each member was last seen and how often they're around (Presence).
local _, HSQ = ...
local History = HSQ:NewModule("History")
local Util, L = HSQ.Util, HSQ.L

local DAY = 86400
local KEEP_EVENTS, KEEP_DAYS = 600, 60

-- Presence tiers (instead of a 0-100 score): days seen in the last 30.
History.TIERS = {
  { key = "stalwart", label = "Stalwart", min = 18 },
  { key = "regular", label = "Regular", min = 6 },
  { key = "wanderer", label = "Wanderer", min = 1 },
  { key = "away", label = "Away", min = 0 },
}

-- A save from an older build may lack a table that was added later, or hold
-- an event with its name or kind gone: looked at once per login, so no page
-- stops on it.
local checked
local function store()
  local g = HSQ.DB:Guild()
  if not g then return nil end
  local h = g.history
  if type(h) ~= "table" then h = {}; g.history = h end
  if checked ~= h then
    checked = h
    if type(h.events) ~= "table" then h.events = {} end
    if type(h.days) ~= "table" then h.days = {} end
    if type(h.first) ~= "table" then h.first = {} end
    -- when Hearthsquare first saw this guild (a save from before this was kept: the oldest first sight)
    if type(h.began) ~= "number" then
      h.began = nil
      for _, t in pairs(h.first) do
        if type(t) == "number" and (h.began == nil or t < h.began) then h.began = t end
      end
    end
    local kept, n = {}, 0
    for _, e in pairs(h.events) do n = n + 1; if type(e) == "table" and e.n and e.k and e.t then kept[#kept + 1] = e end end
    if #kept ~= n or #h.events ~= n then
      table.sort(kept, function(a, b) return a.t > b.t end) -- newest first, as they are kept
      h.events = kept
    end
  end
  return h
end

local function today() return math.floor(Util.Now() / DAY) end

-- The one name a stored name stands for: records saved before surnames were
-- kept hold the first name only ("Aragornn"), now the member's full name.
local function resolve(name)
  if type(name) ~= "string" then return name end
  local M = HSQ.Members
  local full = M and M.Resolve and M:Resolve(name)
  return full or name
end

-- Who is in the guild by the records: last[name] = "join" or "leave", the
-- latest of the two for that member. Built from the saved events when needed.
local function joinState(self, h)
  local ver = HSQ.Members and HSQ.Members.version
  if self.joinOf == h and self.joinEvents == h.events and self.joinVer == ver and self.joinState then
    return self.joinState
  end
  local state = {}
  for i = #h.events, 1, -1 do
    local e = h.events[i]
    if e.k == "join" or e.k == "leave" then state[resolve(e.n)] = e.k end
  end
  self.joinState, self.joinOf, self.joinEvents, self.joinVer = state, h, h.events, ver
  return state
end

function History:Add(kind, name, from, to)
  local h = store()
  if not h then return end
  if kind == "join" or kind == "leave" then
    local state, key = joinState(self, h), resolve(name)
    -- a join is told once: a member who shows up again without a recorded
    -- leave (missing from a session's first roster, another character in the
    -- sandbox, a roster still loading) has not joined again
    if kind == "join" and state[key] == "join" then return end
    state[key] = kind
  end
  table.insert(h.events, 1, { t = Util.Now(), k = kind, n = name, f = from, to = to })
  while #h.events > KEEP_EVENTS do table.remove(h.events) end
  self.eventsVer = (self.eventsVer or 0) + 1
end

local function markDay(h, name, d)
  local days = h.days[name]
  if not days then days = {}; h.days[name] = days end
  days[d] = true
end

-- A member's rank or level differs from what we last saved.
local function noteChange(self, name, oldRank, oldLevel, m)
  if oldRank and m.rank and oldRank ~= m.rank then
    self:Add(m.rank < oldRank and "promote" or "demote", name, oldRank, m.rank)
  end
  if oldLevel and m.level and m.level > oldLevel and (m.level == 60 or m.level % 10 == 0) then
    self:Add("level", name, oldLevel, m.level)
  end
end

-- Forget presence days older than the window (once a day and at login, not on
-- every roster event: with a thousand members that was 60,000 checks each time).
local function trimDays(h, d)
  local dropped = 0
  for name, days in pairs(h.days) do
    for day in pairs(days) do
      if d - day > KEEP_DAYS then days[day] = nil; dropped = dropped + 1 end
    end
    if next(days) == nil then h.days[name] = nil end
  end
  return dropped
end

-- A member new to the saved roster has joined only when never seen before, or
-- when their leave was recorded since. The first roster of a session forgets
-- members missing from it without telling a leave (it may be another
-- character's sandbox guild, or a roster still loading); when they show up
-- again they have not joined again.
local function isJoin(self, h, name, seenBefore)
  if not seenBefore then return true end
  return joinState(self, h)[resolve(name)] == "leave"
end

-- The whole roster against the one saved last time (h.last, kept up to date in place).
local function fullCompare(self, h, first, now, d)
  local had = h.last ~= nil
  local last = h.last or {}
  if h.began == nil then h.began = now end
  local byName = HSQ.Members.byName
  for name, m in pairs(byName) do
    local seenBefore = h.first[name]
    if not seenBefore then h.first[name] = now end
    local p = last[name]
    if not p then
      if had and isJoin(self, h, name, seenBefore) then self:Add("join", name) end
      last[name] = { rank = m.rank, level = m.level }
    else
      noteChange(self, name, p.rank, p.level, m)
      p.rank, p.level = m.rank, m.level
    end
    if m.online then markDay(h, name, d) end
  end
  for name in pairs(last) do
    if not byName[name] then
      if had and not first then self:Add("leave", name) end
      last[name] = nil
    end
  end
  h.last = last
  trimDays(h, d)
end

-- Compare the new roster with the previous one. The first roster of a session
-- is compared in full; after that Members:Scan says who changed (diff), and
-- only those members are looked at.
function History:OnRoster(first, diff)
  local h = store()
  if not h then return end
  local now, d = Util.Now(), today()
  if first or type(diff) ~= "table" or not h.last or self.compared ~= h then
    fullCompare(self, h, first, now, d)
    self.compared, self.markedDay = h, d
    return
  end
  local byName, last = HSQ.Members.byName, h.last
  for _, name in ipairs(diff.joined) do
    local m = byName[name]
    if m then
      local seenBefore = h.first[name]
      if not seenBefore then h.first[name] = now end
      if not last[name] and isJoin(self, h, name, seenBefore) then self:Add("join", name) end
      last[name] = { rank = m.rank, level = m.level }
    end
  end
  for _, name in ipairs(diff.left) do
    if last[name] then
      self:Add("leave", name)
      last[name] = nil
    end
  end
  local function changed(name)
    local m, p = byName[name], last[name]
    if m and p then
      noteChange(self, name, p.rank, p.level, m)
      p.rank, p.level = m.rank, m.level
    end
  end
  for name in pairs(diff.rank) do changed(name) end
  for name in pairs(diff.level) do if diff.rank[name] == nil then changed(name) end end
  if d ~= self.markedDay then
    -- a new day began: everyone online now was seen today
    self.markedDay = d
    for name, m in pairs(byName) do if m.online then markDay(h, name, d) end end
    trimDays(h, d)
  else
    for _, name in ipairs(diff.cameOnline) do markDay(h, name, d) end
  end
end

-- Login clean-up (called by Core/DB.lua): presence days beyond the window, and
-- the presence and first-seen date of members who left longer ago than the
-- grace period (gone(name) decides). Returns members forgotten, days dropped.
function History:Prune(gone, now)
  local h = store()
  if not h then return 0, 0 end
  local dropped = trimDays(h, math.floor((now or Util.Now()) / DAY))
  local members = 0
  for name in pairs(h.days) do
    if gone(name) then h.days[name] = nil end
  end
  for name in pairs(h.first) do
    if gone(name) then h.first[name] = nil; members = members + 1 end
  end
  return members, dropped
end

function History:DaysSeen(name, window)
  local h = store()
  local days = h and h.days[name]
  if not days then return 0 end
  local d, n = today(), 0
  for day in pairs(days) do if d - day < (window or 30) then n = n + 1 end end
  return n
end

function History:Presence(name)
  local n = self:DaysSeen(name, 30)
  for _, t in ipairs(History.TIERS) do if n >= t.min then return t, n end end
  return History.TIERS[#History.TIERS], n
end

-- Activity per day for the last `window` days (oldest first), for a small graph.
function History:Activity(name, window)
  local h = store()
  local days = h and h.days[name] or {}
  local out, d = {}, today()
  for i = (window or 30) - 1, 0, -1 do out[#out + 1] = days[d - i] and 1 or 0 end
  return out
end

-- When a member was first seen in the guild. Nil for everybody who was already
-- there when Hearthsquare first looked (within its first hour): how long they
-- have been in the guild is not known, and the day of the install is not it.
function History:MemberSince(name)
  local h = store()
  local t = h and h.first[name]
  if type(t) ~= "number" then return nil end
  local began = h.began
  if type(began) == "number" and t >= began and t - began < 3600 then return nil end
  return t
end

-- The saved events as they are told (newest first): each name as the member's
-- full name, and a join repeated without a leave in between folded into the
-- first one. The saved records themselves are left as they are.
local function told(self, h)
  local ver = HSQ.Members and HSQ.Members.version
  if self.toldOf == h and self.toldEvents == h.events and self.toldVer == ver
    and self.toldAdded == self.eventsVer and self.told then
    return self.told
  end
  local keep, state = {}, {}
  for i = #h.events, 1, -1 do
    local e = h.events[i]
    local name = resolve(e.n)
    if not (e.k == "join" and state[name] == "join") then
      if e.k == "join" or e.k == "leave" then state[name] = e.k end
      keep[#keep + 1] = (name == e.n) and e or { t = e.t, k = e.k, n = name, f = e.f, to = e.to }
    end
  end
  local out = {}
  for i = #keep, 1, -1 do out[#out + 1] = keep[i] end
  self.told, self.toldOf, self.toldEvents, self.toldVer, self.toldAdded = out, h, h.events, ver, self.eventsVer
  return out
end

function History:Events(filterName)
  local h = store()
  if not h then return {} end
  local events = told(self, h)
  if not filterName then return events end
  local want = resolve(filterName)
  local out = {}
  for _, e in ipairs(events) do if e.n == want then out[#out + 1] = e end end
  return out
end

History.EVENT_TEXT = {
  join = "joined the guild", leave = "left the guild", promote = "was promoted", demote = "was demoted", level = "reached level %d",
}

function History.Describe(e)
  local fmt = L[History.EVENT_TEXT[e.k] or e.k]
  local name = tostring(e.n or "?")
  if e.k == "level" then return name .. " " .. string.format(fmt, e.to or 0) end
  return name .. " " .. tostring(fmt)
end

function History:OnEnable()
  HSQ:On("ROSTER_UPDATED", function(first, diff) History:OnRoster(first, diff) end)
end
