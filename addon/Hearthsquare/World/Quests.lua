-- Dungeon and raid quests: who in the guild is on which, and how far along.
--   * My own: read from the game's quest log (the game marks dungeon and raid
--     quests itself, and files them under the place's name).
--   * Guildmates': asked for when someone opens a Quests tab, answered by
--     whisper, kept for a few minutes. Never written to the guild's records.
--   * Shared only when "Share my dungeon quests" is on; who I am grouped with
--     travels with it only when "Share my location" is on too.
-- The list of quests a place has is not in the game: it fills in from the
-- quests the guild carries, and stays known after they hand them in.
local _, HSQ = ...
local Quests = HSQ:NewModule("Quests")
local Util, L = HSQ.Util, HSQ.L

Quests.TAG_DUNGEON, Quests.TAG_RAID = 81, 62   -- the game's own quest tags
Quests.ASK_EVERY = 300        -- seconds between two requests to the guild
Quests.FRESH = 20 * 60        -- an answer older than this is no longer shown as "on it"
Quests.MAX_SENT = 15          -- quests in one answer
Quests.MAX_KNOWN = 80         -- quests remembered per place
Quests.MAX_PEOPLE = 400       -- answers kept

-- (both always hand back a value, nil included, so they can sit inside tonumber())
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
  return nil
end

local function plain(v)
  if v ~= nil and not Util.IsSecret(v) then return v end
  return nil
end

local function cache()
  local g = HSQ.DB:Guild()
  if not g then return nil end
  if type(g.quests) ~= "table" then g.quests = {} end
  local c = g.quests
  if type(c.people) ~= "table" then c.people = {} end
  if type(c.known) ~= "table" then c.known = {} end
  return c
end

-- The Atlas's own name for a place written the way the quest log or another
-- player's game writes it, or the text itself when the Atlas does not know it.
local function placeName(text)
  if type(text) ~= "string" or text == "" then return nil end
  local inst = HSQ.Atlas and HSQ.Atlas:Instance(text)
  return inst and inst.name or text
end

---------------------------------------------------------------------------
-- My own dungeon and raid quests
---------------------------------------------------------------------------
-- { { id, title, level, place (Atlas name or the log's heading), raid, done, total, complete } }
function Quests:Mine()
  -- read at most every two seconds: the Atlas redraws often while item names load
  local at = GetTime()
  if self.mine and type(at) == "number" and at - (self.mineAt or -math.huge) < 2 then return self.mine end
  local out = {}
  self.mine, self.mineAt = out, type(at) == "number" and at or nil
  local Q = _G.C_QuestLog
  if type(Q) ~= "table" then return out end
  local n = tonumber(plain(call(Q.GetNumQuestLogEntries))) or 0
  local heading, headingPlace
  for i = 1, math.min(n, 200) do
    local info = call(Q.GetInfo, i)
    if type(info) == "table" then
      local title = plain(info.title)
      if info.isHeader then
        heading = type(title) == "string" and title or nil
        headingPlace = heading and HSQ.Atlas and HSQ.Atlas:Instance(heading) or nil
      elseif type(title) == "string" and not info.isHidden then
        local id = plain(info.questID)
        local tag = type(id) == "number" and call(Q.GetQuestTagInfo, id) or nil
        local tagID = type(tag) == "table" and plain(tag.tagID) or nil
        -- a dungeon or raid quest: the game says so, or it is filed under a place the Atlas knows
        if type(id) == "number" and (tagID == self.TAG_DUNGEON or tagID == self.TAG_RAID or headingPlace) then
          local done, total = 0, 0
          local objectives = call(Q.GetQuestObjectives, id)
          for _, o in ipairs(type(objectives) == "table" and objectives or {}) do
            if type(o) == "table" then
              total = total + 1
              if o.finished == true then done = done + 1 end
            end
          end
          out[#out + 1] = {
            id = id, title = title, level = tonumber(plain(info.level)) or nil,
            place = headingPlace and headingPlace.name or heading,
            raid = (headingPlace and headingPlace.raid) or tagID == self.TAG_RAID or nil,
            done = done, total = total, complete = call(Q.IsComplete, id) == true or nil,
          }
        end
      end
    end
  end
  return out
end

-- Who I am grouped with right now: { size, names = { up to 4 } }, or nil when alone.
function Quests:MyGroup()
  local size = tonumber(plain(call(_G.GetNumGroupMembers))) or 0
  if size < 2 then return nil end
  local raid = call(_G.IsInRaid) == true
  local names = {}
  for i = 1, raid and 40 or 4 do
    if #names >= 4 then break end
    local name = Util.UnitName((raid and "raid" or "party") .. i)
    if type(name) == "string" and name ~= "" then
      -- (Util.UnitName gives the full name, or nil for a hidden one)
      if name ~= HSQ.Members.me then names[#names + 1] = name end
    end
  end
  return { size = size, names = names }
end

-- What I send when a guildmate asks.
function Quests:Summary()
  local out = { q = {} }
  for i, q in ipairs(self:Mine()) do
    if i > self.MAX_SENT then break end
    out.q[i] = { i = q.id, t = q.title:sub(1, 60), p = type(q.place) == "string" and q.place:sub(1, 60) or nil, l = q.level,
      d = q.done, n = q.total, c = q.complete and 1 or nil, r = q.raid and 1 or nil }
  end
  if HSQ.Privacy:Allows("location") then
    local group = self:MyGroup()
    if group then out.g = { s = group.size, w = group.names } end
    local here = HSQ.Atlas and HSQ.Atlas:Current()
    if type(here) == "string" then out.h = here:sub(1, 60) end
  end
  return out
end

---------------------------------------------------------------------------
-- Guildmates' quests
---------------------------------------------------------------------------
local function num(v, hi)
  v = tonumber(v)
  if not v or v ~= v or v < 0 or v > hi then return nil end
  return math.floor(v)
end

local function text(v, n)
  if type(v) ~= "string" or v == "" or #v > n then return nil end
  return v
end

-- Remember that a place has this quest (so it stays listed after it is handed in).
function Quests:Learn(place, id, title, level, raid)
  local c = cache()
  if not c or type(place) ~= "string" or type(id) ~= "number" then return end
  local list = c.known[place]
  if type(list) ~= "table" then list = {}; c.known[place] = list end
  if not list[id] then
    if Util.Count(list) >= self.MAX_KNOWN then return end
    list[id] = { t = title, l = level, r = raid or nil }
    self.version = (self.version or 0) + 1
  end
end

-- Keep an answer from a guildmate's addon (only clean, sane fields).
function Quests:Store(name, d)
  local c = cache()
  if not c or type(d) ~= "table" or type(d.q) ~= "table" then return end
  if not HSQ.Members:Get(name) then return end
  if name ~= HSQ.Members.me and HSQ.Privacy:Asked(name, "quests") then c.people[name] = nil; return end
  local list = {}
  for i, q in ipairs(d.q) do
    if i > self.MAX_SENT then break end
    local id = type(q) == "table" and num(q.i, 1e7) or nil
    local title = id and text(q.t, 60) or nil
    if title then
      local place = placeName(text(q.p, 60))
      local total = num(q.n, 50) or 0
      local entry = { id = id, title = title, level = num(q.l, 100), place = place, raid = q.r == 1 or nil,
        done = math.min(num(q.d, 1e6) or 0, total), total = total, complete = q.c == 1 or nil }
      list[#list + 1] = entry
      if place then self:Learn(place, id, title, entry.level, entry.raid) end
    end
  end
  local person = { q = list, t = Util.Now() }
  if type(d.g) == "table" and not HSQ.Privacy:Asked(name, "location") then
    local with = {}
    for i, n in ipairs(type(d.g.w) == "table" and d.g.w or {}) do
      if i <= 4 and text(n, 40) then with[#with + 1] = n end
    end
    person.group = { size = num(d.g.s, 40) or (#with + 1), names = with }
    person.here = placeName(text(d.h, 60))
  end
  c.people[name] = person
  -- keep the cache small
  if Util.Count(c.people) > self.MAX_PEOPLE then
    local oldest, when
    for n, p in pairs(c.people) do if not when or (p.t or 0) < when then oldest, when = n, p.t or 0 end end
    if oldest then c.people[oldest] = nil end
  end
  self.version = (self.version or 0) + 1
  HSQ:Fire("QUESTS_UPDATED")
end

function Quests:Forget(name)
  local c = cache()
  if c and c.people[name] then
    c.people[name] = nil
    self.version = (self.version or 0) + 1
    HSQ:Fire("QUESTS_UPDATED")
  end
end

-- My own quests always count, fresh from the log (and teach the place its quests).
local function mineAsPerson(self)
  local list = self:Mine()
  for _, q in ipairs(list) do
    if type(q.place) == "string" then self:Learn(q.place, q.id, q.title, q.level, q.raid) end
  end
  return { q = list, t = Util.Now(), group = self:MyGroup() }
end

-- Everyone whose quests are known right now: name -> { q, t, group, here }.
function Quests:People()
  local out = {}
  local c = cache()
  local now = Util.Now()
  for name, p in pairs(c and c.people or {}) do
    if name ~= HSQ.Members.me and type(p) == "table" and type(p.q) == "table" and now - (p.t or 0) <= self.FRESH
      and HSQ.Members:Get(name) and not HSQ.Privacy:Asked(name, "quests") then
      out[name] = p
    end
  end
  if HSQ.Members.me then out[HSQ.Members.me] = mineAsPerson(self) end
  return out
end

-- The quests known for a place, most carried first:
-- { { id, title, level, mine = my own progress or nil, who = { { name, done, total, complete, online, me } } } }
function Quests:ForPlace(place)
  local out = {}
  local inst = HSQ.Atlas and HSQ.Atlas:Instance(place)
  place = inst and inst.name or place
  if type(place) ~= "string" then return out end
  local people = self:People()
  local c = cache()
  local byId = {}
  for id, k in pairs(c and type(c.known[place]) == "table" and c.known[place] or {}) do
    if type(id) == "number" and type(k) == "table" then
      byId[id] = { id = id, title = k.t or ("#" .. id), level = k.l, who = {} }
      out[#out + 1] = byId[id]
    end
  end
  -- every quest the Loot Data add-on knows for the place (row.ref: its facts, row.side: "A", "H" or nil)
  local book = HSQ.QuestBook
  for _, e in ipairs(book and book:For(inst or place) or {}) do
    local row = byId[e.id]
    if not row then
      row = { id = e.id, who = {} }
      byId[e.id] = row
      out[#out + 1] = row
    end
    row.ref, row.side = e, e.s
    row.title = book.Title(e.id, e.t)
    row.level = e.l or row.level
  end
  local me = HSQ.Members.me
  for name, p in pairs(people) do
    local m = HSQ.Members:Get(name)
    for _, q in ipairs(p.q) do
      if q.place == place then
        local row = byId[q.id]
        if not row then
          row = { id = q.id, title = q.title, level = q.level, who = {} }
          byId[q.id] = row
          out[#out + 1] = row
        end
        local entry = { name = name, done = q.done, total = q.total, complete = q.complete, online = m and m.online or name == me, me = name == me or nil }
        row.who[#row.who + 1] = entry
        if name == me then row.mine = entry end
      end
    end
  end
  for _, row in ipairs(out) do
    table.sort(row.who, function(a, b)
      if (a.me == true) ~= (b.me == true) then return a.me == true end
      if (a.online and true or false) ~= (b.online and true or false) then return a.online and true or false end
      return a.name < b.name
    end)
  end
  table.sort(out, function(a, b)
    if #a.who ~= #b.who then return #a.who > #b.who end
    if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) < (b.level or 0) end
    return a.title < b.title
  end)
  return out
end

-- How many quests are known for a place, and how many guildmates (me included) carry one there.
function Quests:Counts(place)
  local quests, carriers, online = 0, {}, 0
  for _, row in ipairs(self:ForPlace(place)) do
    quests = quests + 1
    for _, w in ipairs(row.who) do
      if not carriers[w.name] then
        carriers[w.name] = true
        if w.online then online = online + 1 end
      end
    end
  end
  return quests, Util.Count(carriers), online
end

-- Who a guildmate is grouped with and the dungeon they are in, when they share it: { size, names, here } or nil.
function Quests:GroupOf(name)
  local p = self:People()[name]
  if not p or not p.group then return nil end
  return { size = p.group.size, names = p.group.names, here = p.here }
end

-- "Neo 3/8, Mira ready to hand in, +2 more"
function Quests.WhoText(row, limit)
  local parts, more = {}, 0
  for _, w in ipairs(row.who) do
    if #parts < (limit or 3) then
      local name = w.me and L["You"] or w.name
      if w.complete then parts[#parts + 1] = string.format(L["%s ready to hand in"], name)
      elseif (w.total or 0) > 0 then parts[#parts + 1] = string.format("%s %d/%d", name, w.done or 0, w.total)
      else parts[#parts + 1] = name end
    else
      more = more + 1
    end
  end
  if more > 0 then parts[#parts + 1] = string.format(L["+%d more"], more) end
  return table.concat(parts, ", ")
end

-- Ask online guildmates' addons for their dungeon quests (at most every five minutes).
function Quests:AskGuild(force)
  -- Guild data on Light or Manual: an automatic ask waits until data may come (Core/DataFlow.lua)
  local DF = HSQ.DataFlow
  if not force and DF and not DF:Allowed("heavy") then DF:Defer("QQ", function() Quests:AskGuild(false) end); return false end
  local last = self.lastAsk or -math.huge
  if not force and GetTime() - last < self.ASK_EVERY then return false end
  if not IsInGuild() then return false end
  self.lastAsk = GetTime()
  HSQ.Comm:Send("QQ", {}, "GUILD", nil, "BULK")
  return true
end

function Quests:OnEnable()
  -- one answer a minute per asker, and only to guild members
  local askLimit = Util.Limiter(60)
  HSQ.Comm:Register("QQ", function(_, sender)
    if sender == HSQ.Members.me or not HSQ.Members:Has(sender) then return end
    if not HSQ.Privacy:Allows("quests") then return end
    if not askLimit(sender) then return end
    C_Timer.After(Util.Jitter(1, 6), function()
      local summary = Quests:Summary()
      if #summary.q > 0 or summary.g then HSQ.Comm:Send("QD", summary, "WHISPER", sender, "BULK") end
    end)
  end)
  HSQ.Comm:Register("QD", function(d, sender) Quests:Store(sender, d) end)
  HSQ.Privacy:OnForget("quests", function(name) Quests:Forget(name) end)
  -- my own log changing redraws an open Quests tab (the game fires this in bursts)
  HSQ:OnWoW("QUEST_LOG_UPDATE", Util.Throttle(function() Quests.mine = nil; HSQ:Fire("QUESTS_UPDATED") end, 3))
end
