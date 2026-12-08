-- Guild families: several in-game guilds as one community. Each Guild Master
-- enters the same family code. Members' addons then join a hidden, password-
-- protected channel used only by Hearthsquare, carrying combined family chat
-- and shared events, plus (as the Guild Masters choose) shared points and one
-- shared town.
local _, HSQ = ...
local Families = HSQ:NewModule("Families")
local Ledger, Util, Hash = HSQ.Ledger, HSQ.Util, HSQ.Hash

Ledger:RegisterKind("family", {
  right = "rights.edit",
  validate = function(d) return type(d) == "table" and (d.code == nil or (type(d.code) == "string" and #d.code >= 6 and #d.code <= 40)) end,
})

Families.messages = {}

function Families:Config()
  local list = Ledger:Entries("family")
  local e = list[#list]
  return e and e.d.code and e.d or nil
end

function Families:SetCode(code, name)
  return Ledger:Add("family", { code = code, name = name, chat = true, events = true, points = "off", town = "off" })
end

-- What this guild shares with the family (Guild Master): chat, events (true/false),
-- points ("off" | "wm" | "crowns" | "both"), town ("off" | "host" | "follow").
Families.POINTS = { { value = "off", label = "Not shared" }, { value = "wm", label = "Warmarks" }, { value = "crowns", label = "Crowns" }, { value = "both", label = "Warmarks and Crowns" } }
Families.TOWN = { { value = "off", label = "Each guild has its own" }, { value = "host", label = "Our town is the family town" }, { value = "follow", label = "Use the family town" } }
function Families:SetOptions(opts)
  local cfg = self:Config()
  if not cfg then return nil, "not in a family" end
  local new = Util.DeepCopy(cfg)
  for k, v in pairs(opts) do new[k] = v end
  return Ledger:Add("family", new)
end

function Families:Leave() return Ledger:Add("family", { code = nil }) end

-- Channel name and password come from the code (members never see either).
function Families.ChannelFor(code)
  local h = Hash.Short("HSQ-family|" .. code)
  return "HSQF" .. h:sub(1, 10), h:sub(11, 26)
end

function Families:Join()
  local cfg = self:Config()
  if not cfg or not _G.JoinTemporaryChannel then return false end
  local name, password = Families.ChannelFor(cfg.code)
  if self.channel == name then return true end
  pcall(_G.JoinTemporaryChannel, name, password)
  self.channel = name
  -- keep it out of every chat window. The current client has this as a method
  -- of the chat frame; the old global function is gone there.
  for i = 1, (_G.NUM_CHAT_WINDOWS or 10) do
    local frame = _G["ChatFrame" .. i]
    if type(frame) == "table" and type(frame.RemoveChannel) == "function" then
      pcall(frame.RemoveChannel, frame, name)
    elseif frame and _G.ChatFrame_RemoveChannel then
      pcall(_G.ChatFrame_RemoveChannel, frame, name)
    end
  end
  return true
end

function Families:ChannelNumber()
  if not self.channel or not GetChannelName then return nil end
  local id = GetChannelName(self.channel)
  return (type(id) == "number" and id > 0) and id or nil
end

function Families:Send(msgType, data)
  local id = self:ChannelNumber()
  if not id then return false end
  return HSQ.Comm:Send(msgType, data, "CHANNEL", tostring(id), "NORMAL")
end

function Families:Say(text)
  text = Util.Trim(text or ""):sub(1, 200)
  if text == "" then return end
  local msg = { g = HSQ.DB:GuildKey(), m = text }
  self:Add(HSQ.Members.me, msg)
  self:Send("FC", msg)
end

function Families:Add(sender, d)
  table.insert(self.messages, { t = Util.Now(), n = sender, g = d.g, m = d.m })
  while #self.messages > 300 do table.remove(self.messages, 1) end
  HSQ:Fire("FAMILY_CHAT")
end

-- Share our upcoming events with the family.
function Families:ShareEvents()
  local cfg = self:Config()
  if not cfg or not cfg.events then return end
  local evs = {}
  for _, ev in ipairs(HSQ.Events:Upcoming()) do
    if #evs < 10 then evs[#evs + 1] = { title = ev.title, when = ev.when } end
  end
  self:Send("FE", { g = HSQ.DB:GuildKey(), e = evs })
end

Families.events = {} -- guild -> list
Families.points = {} -- guild -> { wm = { name = { b, ep, gp, pr } }, cr = { name = balance }, t }
Families.towns = {}  -- guild -> town key (guilds hosting the family town)

local function sharesWm(cfg) return cfg and (cfg.points == "wm" or cfg.points == "both") end
local function sharesCrowns(cfg) return cfg and (cfg.points == "crowns" or cfg.points == "both") end
Families.MAX_SHARED = 150

-- Share a snapshot of our members' points: each member's best Warmarks team and Crowns.
function Families:SharePoints()
  local cfg = self:Config()
  if not (sharesWm(cfg) or sharesCrowns(cfg)) then return false end
  local msg = { g = HSQ.DB:GuildKey(), wm = {}, cr = {} }
  local n = 0
  if sharesWm(cfg) then
    local best = {}
    for _, t in ipairs(HSQ.Teams:All()) do
      for name, r in pairs(HSQ.Warmarks:Standings(t.id)) do
        if not best[name] or (r.bal or 0) > (best[name].bal or 0) then best[name] = r end
      end
    end
    for name, r in pairs(best) do
      if n >= self.MAX_SHARED then break end
      n = n + 1
      msg.wm[name] = { b = r.bal or 0, ep = r.ep, gp = r.gp, pr = r.pr }
    end
  end
  if sharesCrowns(cfg) then
    local c = 0
    for name, r in pairs(HSQ.Crowns:Standings()) do
      if c >= self.MAX_SHARED then break end
      c = c + 1
      msg.cr[name] = r.balance
    end
  end
  return self:Send("FP", msg)
end

-- A family member's standing from another guild (for loot decisions), or nil.
function Families:PointsFor(name)
  if not sharesWm(self:Config()) then return nil end
  for _, p in pairs(self.points) do
    local r = p.wm and p.wm[name]
    if r then return { bal = r.b, ep = r.ep, gp = r.gp, pr = r.pr, family = true } end
  end
end

function Families:CrownsFor(name)
  if not sharesCrowns(self:Config()) then return nil end
  for _, p in pairs(self.points) do if p.cr and p.cr[name] then return p.cr[name] end end
end

-- Combined standings of every guild in the family (ours included): list of rows.
function Families:Standings()
  local rows, seen = {}, {}
  local mine = self:Config() and HSQ.DB:GuildKey()
  if mine then
    local best = {}
    for _, t in ipairs(HSQ.Teams:All()) do
      for name, r in pairs(HSQ.Warmarks:Standings(t.id)) do
        if not best[name] or (r.bal or 0) > best[name] then best[name] = r.bal or 0 end
      end
    end
    local cr = HSQ.Crowns:Standings()
    for name in pairs(HSQ.Members.byName or {}) do
      rows[#rows + 1] = { name = name, guild = mine, wm = best[name] or 0, crowns = cr[name] and cr[name].balance or 0 }
      seen[name] = true
    end
  end
  for g, p in pairs(self.points) do
    local names = {}
    for n in pairs(p.wm or {}) do names[n] = true end
    for n in pairs(p.cr or {}) do names[n] = true end
    for n in pairs(names) do
      if not seen[n] then rows[#rows + 1] = { name = n, guild = g, wm = p.wm and p.wm[n] and p.wm[n].b or 0, crowns = p.cr and p.cr[n] or 0 } end
    end
  end
  table.sort(rows, function(a, b) if a.wm ~= b.wm then return a.wm > b.wm end return a.name < b.name end)
  return rows
end

-- One shared town: a guild set to "host" shares its town; guilds set to "follow" use it.
function Families:ShareTown()
  local cfg = self:Config()
  if not cfg or cfg.town ~= "host" then return false end
  local town = HSQ.Town and HSQ.Town:Current()
  if not town then return false end
  return self:Send("FT", { g = HSQ.DB:GuildKey(), town = town.key })
end

function Families:SharedTown()
  local cfg = self:Config()
  if not cfg or cfg.town ~= "follow" then return nil end
  local keys = {}
  for _, key in pairs(self.towns) do keys[#keys + 1] = key end
  table.sort(keys) -- every client picks the same town if several guilds host
  return keys[1]
end

---------------------------------------------------------------------------
-- Messages from the family channel
--
-- The channel proves little: anyone who learns its name can talk in it, and
-- a message says itself which guild it speaks for. So:
--   * only messages from the family channel itself are read, and only while
--     this guild is in a family
--   * nobody from my own guild speaks for another guild, and one sender speaks
--     for one guild only
--   * a guild's standings are taken from its officers and Guild Master
--     wherever this computer knows that guild's ranks (a character of mine is
--     or was in it, or the sender is in my group and the game shows their
--     guild). Where it cannot know, anyone may still report them, but never
--     over an officer's report made within the last hour
--   * everything is checked and capped, and a report adds to what is known:
--     it never replaces a guild's whole table
---------------------------------------------------------------------------
Families.MAX_GUILDS = 20      -- guilds a family may bring (standings, events, towns kept)
Families.MAX_ROWS = 1200      -- members remembered per guild
Families.OFFICER_HOLD = 3600  -- seconds an officer's row is safe from an unconfirmed sender
local MAX_POINTS = 1e7

local speaksFor, speakers = {}, 0   -- [sender] = the guild they spoke for first
local familyLimit = Util.Limiter(60, 12) -- family messages read per sender per minute

local function guildName(g)
  return type(g) == "string" and #g >= 1 and #g <= 64
end

local function memberName(n)
  return type(n) == "string" and #n >= 2 and #n <= Util.NAME_MAX
end

local function points(v)
  if type(v) ~= "number" or v ~= v or v < -MAX_POINTS or v > MAX_POINTS then return nil end
  return v
end

-- What this computer knows of `name`'s rank in guild `g`: a rank number, false
-- when it knows they are not in it, nil when it cannot tell.
function Families:RankIn(g, name)
  local saved = HSQ.DB.root and HSQ.DB.root.guilds and HSQ.DB.root.guilds[g]
  local roster = type(saved) == "table" and type(saved.roster) == "table" and saved.roster or nil
  if roster and next(roster) ~= nil then
    local row = roster[name]
    if type(row) ~= "table" then return false end
    if type(row.rank) == "number" then return row.rank end
  end
  -- in my group: the game shows their guild and rank
  if IsInGroup() and _G.GetGuildInfo then
    local units = {}
    if IsInRaid() then for i = 1, 40 do units[i] = "raid" .. i end else for i = 1, 4 do units[i] = "party" .. i end end
    for _, unit in ipairs(units) do
      local who = Util.UnitName(unit)
      if who ~= nil and who == name then
        local ok, theirs, _, rank = pcall(_G.GetGuildInfo, unit)
        if ok and type(theirs) == "string" and not Util.IsSecret(theirs) then
          if theirs ~= g then return false end
          if type(rank) == "number" and not Util.IsSecret(rank) then return rank end
        end
        break
      end
    end
  end
  return nil
end

-- May `sender` speak for guild `g` here? Returns false, or who they are:
-- "own" (a member of my own guild, speaking for it), "officer" (known to lead
-- that guild), "member" (known to be in it, no officer) or "unknown" (nothing
-- known for or against).
function Families:Speaker(sender, g, channel, where)
  if channel ~= "CHANNEL" or not guildName(g) or not self:Config() then return false end
  -- one of ours speaks for our guild and no other; nobody else speaks for ours
  local ours = HSQ.Members:Has(sender)
  if ours ~= (g == HSQ.DB:GuildKey()) then return false end
  -- the family channel, not some other channel we happen to share with the sender
  if type(where) == "table" and (where.id or where.name) then
    if not self.channel then return false end
    local id = self:ChannelNumber()
    if where.id and id then
      if where.id ~= id then return false end
    elseif where.name and not where.name:lower():find(self.channel:lower(), 1, true) then
      return false
    end
  end
  if not familyLimit(sender) then return false end
  if ours then return "own" end
  local rank = self:RankIn(g, sender)
  if rank == false then return false end
  local first = speaksFor[sender]
  if first and first ~= g then return false end
  if not first then
    if speakers > 2000 then speaksFor, speakers = {}, 0 end
    speaksFor[sender], speakers = g, speakers + 1
  end
  if rank == nil then return "unknown" end
  return rank <= 1 and "officer" or "member"
end

-- Room for one more guild in a table keyed by guild?
local function roomFor(t, g)
  return t[g] ~= nil or Util.Count(t) < Families.MAX_GUILDS
end

function Families:OnEnable()
  HSQ.Comm:Register("FC", function(d, sender, channel, where)
    if type(d) ~= "table" or type(d.m) ~= "string" then return end
    if not Families:Speaker(sender, d.g, channel, where) then return end
    Families:Add(sender, { g = d.g, m = d.m:sub(1, 200) })
  end)
  HSQ.Comm:Register("FP", function(d, sender, channel, where)
    if type(d) ~= "table" then return end
    local who = Families:Speaker(sender, d.g, channel, where)
    -- standings feed loot decisions: a guild's plain members do not report them
    -- (and our own we know first-hand)
    if (who ~= "officer" and who ~= "unknown") or not roomFor(Families.points, d.g) then return end
    local officer = who == "officer"
    local now = Util.Now()
    local p = Families.points[d.g] or { wm = {}, cr = {} }
    p.wm, p.cr, p.by, p.n, p.t = p.wm or {}, p.cr or {}, p.by or {}, p.n or 0, now
    -- one row: taken unless an officer's fresher word stands against an unconfirmed sender
    -- (p.by[name] = when an officer of that guild last reported the member)
    local function put(tbl, name, row)
      if p.wm[name] == nil and p.cr[name] == nil then
        if p.n >= Families.MAX_ROWS then return end
        p.n = p.n + 1
      elseif not officer and p.by[name] and now - p.by[name] < Families.OFFICER_HOLD then
        return
      end
      if officer then p.by[name] = now end
      tbl[name] = row
    end
    local n = 0
    for name, r in pairs(type(d.wm) == "table" and d.wm or {}) do
      n = n + 1
      if n > Families.MAX_SHARED then break end
      if memberName(name) and type(r) == "table" and points(r.b) then
        put(p.wm, name, { b = r.b, ep = points(r.ep), gp = points(r.gp), pr = points(r.pr) })
      end
    end
    n = 0
    for name, v in pairs(type(d.cr) == "table" and d.cr or {}) do
      n = n + 1
      if n > Families.MAX_SHARED then break end
      if memberName(name) and points(v) then put(p.cr, name, v) end
    end
    Families.points[d.g] = p
    HSQ:Fire("FAMILY_POINTS")
  end)
  HSQ.Comm:Register("FT", function(d, sender, channel, where)
    if type(d) ~= "table" or type(d.town) ~= "string" or not HSQ.Towns.BY_KEY[d.town] then return end
    local who = Families:Speaker(sender, d.g, channel, where)
    if (who ~= "officer" and who ~= "unknown") or not roomFor(Families.towns, d.g) then return end
    Families.towns[d.g] = d.town
    HSQ:Fire("FAMILY_TOWN")
  end)
  HSQ.Comm:Register("FE", function(d, sender, channel, where)
    if type(d) ~= "table" or type(d.e) ~= "table" then return end
    if not Families:Speaker(sender, d.g, channel, where) or not roomFor(Families.events, d.g) then return end
    local list = {}
    for i, ev in ipairs(d.e) do
      if i > 10 then break end
      if type(ev) == "table" and type(ev.title) == "string" and type(ev.when) == "number" and ev.when >= 0 and ev.when < 1e11 then
        list[#list + 1] = { title = ev.title:sub(1, 80), when = ev.when }
      end
    end
    Families.events[d.g] = list
    HSQ:Fire("FAMILY_EVENTS")
  end)
  local function sync()
    if Families:Config() then
      Families:Join()
      -- (spread out: a whole guild logs in for raid within the same minute)
      C_Timer.After(Util.Jitter(5, 45), function() Families:ShareEvents(); Families:SharePoints(); Families:ShareTown() end)
    end
  end
  HSQ:On("ROSTER_UPDATED", function(first) if first then C_Timer.After(Util.Jitter(10, 30), sync) end end)
  HSQ:On("LEDGER_CHANGED", function() if Families:Config() and not Families.channel then sync() end end)
end
