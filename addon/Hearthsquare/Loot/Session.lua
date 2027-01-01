-- Loot sessions: the loot master puts items up, the Loot Charter picks the style,
-- raiders respond (popup, whisper keyword or /roll), Hearthsquare works out the
-- winner with a reason, and the award becomes a permanent record.
--
-- Messages (group channel): LS item up, LR response, LV council vote, LW winner,
-- LT tie (roll again), LU award undone, LZ session ended, LC answers closed
-- for an item (Skip) or a new time to answer for it (Give more time).
-- LS may carry "secs": the time to answer, a whole number of seconds.
-- LB is a sealed bid: whispered to the loot master only, and shown to everyone
-- once the item is awarded.
-- Every roll is a real /roll, visible to the whole group.
local _, HSQ = ...
local Session = HSQ:NewModule("Session")
local Ledger, L, Util, Items, Charter, Decide = HSQ.Ledger, HSQ.L, HSQ.Util, HSQ.Items, HSQ.Charter, HSQ.Decide
local Settings = HSQ.Settings

Settings:Define({
  key = "lootAutoAdd", category = "loot", default = true,
  label = "Add items from the loot window",
  help = "When you run a loot session and open a boss's loot, its items are added to the session automatically.",
})
Settings:Define({
  key = "lootMinQuality", category = "loot", type = "choice", default = 4,
  choices = { { value = 2, label = "Uncommon" }, { value = 3, label = "Rare" }, { value = 4, label = "Epic" } },
  label = "Lowest quality added",
  help = "Items below this quality are not added to loot sessions automatically.",
})
Settings:Define({
  key = "lootPopup", category = "loot", default = true,
  label = "Loot pop-up",
  help = "Shows a pop-up when the loot master puts an item up, so you can roll, bid or respond with one click.",
})

-- Every client checks the whole shape of these records, so whatever reads a
-- record that counts (Warmarks, the price level, the history page) can trust
-- every field: a text is a text of sane length, a number is a real number.
local function isText(v, max) return v == nil or (type(v) == "string" and #v <= max) end
local function isName(v) return type(v) == "string" and v ~= "" and #v <= Util.NAME_MAX end
local function isWhole(v, max) return type(v) == "number" and v == math.floor(v) and v >= 1 and v <= max end
local function isNameList(v, max)
  if type(v) ~= "table" then return false end
  local n = 0
  for k, x in pairs(v) do
    n = n + 1
    if n > max or type(k) ~= "number" or not isName(x) then return false end
  end
  return n == #v
end

Session.ValidAward = function(d)
  if type(d) ~= "table" or type(d.team) ~= "string" or #d.team > 40 or not isName(d.to) or not isWhole(d.item, 1e9) then return false end
  if d.price ~= nil and not (type(d.price) == "number" and d.price >= 0 and d.price < 1e6) then return false end
  if not (isText(d.raid, 40) and isText(d.link, 400) and isText(d.why, 400) and isText(d.style, 16)) then return false end
  if not (isText(d.boss, 120) and isText(d.zone, 120)) then return false end -- (from 2.0 on, for the loot log)
  if d.plus ~= nil and type(d.plus) ~= "boolean" then return false end
  -- the price weight: a real, positive number of sane size (it steers the price level)
  if d.w ~= nil and not (type(d.w) == "number" and d.w > 0 and d.w <= 1000) then return false end
  if d.share ~= nil and not isNameList(d.share, 100) then return false end
  return true
end

Ledger:RegisterKind("award", {
  right = "loot.run",
  allow = function(author, d) return type(d) == "table" and HSQ.Teams:IsLeader(d.team, author) end,
  validate = Session.ValidAward,
})
-- An award taken back (wrong click, wrong player). The award record stays in
-- the history of the ledger, but no longer counts anywhere.
Ledger:RegisterKind("unaward", {
  right = "loot.run",
  allow = function(author, d) return type(d) == "table" and HSQ.Teams:IsLeader(d.team, author) end,
  validate = function(d)
    return type(d) == "table" and type(d.team) == "string" and #d.team <= 40 and type(d.c) == "string" and #d.c <= Ledger.CHAIN_MAX
      and isWhole(d.s, 1e7)
  end,
})
-- Officers' priority lists: item -> names in order.
Ledger:RegisterKind("prio", {
  right = "loot.run",
  validate = function(d)
    return type(d) == "table" and type(d.team) == "string" and #d.team <= 40 and isWhole(d.item, 1e9) and isNameList(d.names, 60)
  end,
})

Session.COUNCIL_RESPONSES = {
  { key = "bis", label = "Best in slot", tier = "ms" }, { key = "major", label = "Big upgrade", tier = "ms" },
  { key = "minor", label = "Small upgrade", tier = "ms" }, { key = "os", label = "Off spec", tier = "os" },
  { key = "cosmetic", label = "Cosmetic", tier = "cosmetic" }, { key = "pass", label = "Pass", tier = "pass" },
}
local ROLL_STYLES = { roll = true, plusone = true, boosted = true, sr = true, wm = true, prio = true }

Session.current = nil  -- the session I'm running or taking part in
local nextIndex = 0
Session.KEEP_HOURS = 8 -- a session I was running is picked up again after a reload or crash

---------------------------------------------------------------------------
-- The time to answer. The loot master chooses it. Each item carries it as a
-- number of seconds, never a clock time (players' clocks differ), and every
-- client counts down from the moment the item reached it. Nothing is awarded
-- when the time is up: the item only stops taking answers.
---------------------------------------------------------------------------
Session.ANSWER_TIMES = { 30, 60, 90, 120 }   -- what the loot master can choose
Session.SECS_MIN, Session.SECS_MAX = 10, 600 -- what a client takes from a message
Session.GRACE = 3      -- seconds an answer may still be on its way after the end
Session.MORE_TIME = 30 -- "Give more time" when no time to answer is chosen
local NO_ANSWERS = { hard = true, give = true, group = true } -- styles nobody answers

-- A time to answer from a message or from saved data: a whole number of
-- seconds inside the range, or nil (no timer).
function Session.ValidSecs(v)
  if Util.IsSecret(v) or type(v) ~= "number" then return nil end
  if v ~= v or v < Session.SECS_MIN or v > Session.SECS_MAX or v ~= math.floor(v) then return nil end
  return v
end

-- The loot master's own choice (kept per character), or nil for no timer.
function Session:AnswerTime()
  local v = HSQ.DB.char.lootAnswerTime
  for _, t in ipairs(Session.ANSWER_TIMES) do if v == t then return t end end
  return nil
end

function Session:SetAnswerTime(v)
  if v == nil or v == 0 then HSQ.DB.char.lootAnswerTime = nil; return true end
  for _, t in ipairs(Session.ANSWER_TIMES) do
    if v == t then HSQ.DB.char.lootAnswerTime = t; return true end
  end
  return false
end

-- Start (or start again) an item's time. "due" is on the game's own clock;
-- "dueAt" is the same moment on this PC's wall clock, only to carry the time
-- across a reload. Neither is ever sent.
local function arm(item, secs)
  item.secs, item.due, item.dueAt = secs, GetTime() + secs, Util.Now() + secs
  item.closed, item.closedBy, item.closedAt = nil, nil, nil
end

-- The item takes no more answers. by: "time" or "skip".
local function close(item, by, at)
  item.closed, item.closedBy, item.closedAt = true, by, at or GetTime()
  item.due, item.dueAt = nil, nil
end

-- Does this item still take an answer that arrives now? A closed item does
-- for a few seconds more: the answer may have left before the end.
local function takesAnswers(item)
  if item.awarded then return false end
  local now = GetTime()
  if item.closed then return type(item.closedAt) == "number" and now <= item.closedAt + Session.GRACE end
  if type(item.due) == "number" and now > item.due + Session.GRACE then return false end
  return true
end

---------------------------------------------------------------------------
-- Rolls: one roll, one item (the user's rule, 2026-12-05)
--
-- An answer button makes one /roll per item, so every /roll read from chat is
-- used for exactly one item: the oldest answer of that player that still
-- waits for a roll. Two items answered in a row therefore get the first and
-- the second roll, in that order.
--
-- A roll only ever counts for an answer the reader already has. A roll made
-- before the answer is never kept for it: otherwise a player could roll first
-- and answer only when the roll is good. So that an honest roll does not
-- overtake its answer (addon messages can queue for seconds, a /roll does
-- not), the roller's own addon waits with the roll until the answer has left
-- (Session:RollFor). A roll that still came too early is not lost for good:
-- the player's next /roll goes to the answer that waits.
---------------------------------------------------------------------------
Session.ROLL_WAIT = 10  -- seconds my roll waits at most for my answer to leave
Session.ROLL_STEP = 0.2 -- how often it looks

-- Does an answer to this item come with a roll? (Sealed bids do not: the
-- answer buttons make none for them.)
local function rolls(item)
  if item.live and item.style == "council" then return true end -- (a roll shows who wants it; the council decides)
  if not ROLL_STYLES[item.style] then return false end
  local preset = item.preset or (item.opts and item.opts.preset)
  return not (item.style == "wm" and preset == "bid")
end

-- Item keys in a steady order (they are numbers; anything else sorts as text).
local function keyBefore(a, b)
  if type(a) == "number" and type(b) == "number" then return a < b end
  return tostring(a) < tostring(b)
end

local function timed(s)
  for _, item in pairs(s.items) do
    if not item.awarded and not item.closed and type(item.due) == "number" then return true end
  end
  return false
end

-- Seconds left to answer, or nil when the item has no running time.
function Session:TimeLeft(item)
  if type(item) ~= "table" or item.awarded or item.closed or type(item.due) ~= "number" then return nil end
  return math.max(0, item.due - GetTime())
end

-- Close every item whose time is up. True when something closed.
function Session:CheckTimers()
  local s = self.current
  if not s then return false end
  local now, changed = GetTime(), false
  for _, item in pairs(s.items) do
    if not item.awarded and not item.closed and type(item.due) == "number" and now >= item.due then
      close(item, "time", item.due)
      changed = true
    end
  end
  if changed then HSQ:Fire("LOOT_SESSION_CHANGED") end
  return changed
end

-- One ticker for the running times; it stops by itself when none is left.
local ticker
function Session:Watch(again)
  if again and ticker then ticker:Cancel(); ticker = nil end
  if ticker or not (self.current and timed(self.current)) then return end
  if not (C_Timer and C_Timer.NewTicker) then return end
  ticker = HSQ:Ticker(0.5, function(t)
    Session:CheckTimers()
    if not (Session.current and timed(Session.current)) then
      t:Cancel()
      if ticker == t then ticker = nil end
    end
  end, "Session")
end

-- Awards that still count (not undone), oldest first. Cached until the ledger changes.
function Session.Awards()
  if Session.awardCache and Session.awardVersion == Ledger.version then return Session.awardCache end
  -- an undo counts for the team it names, and only for that team's award: a
  -- record naming another team neither undoes the award nor brings it back
  local undone = {}
  for _, e in ipairs(Ledger:Entries("unaward")) do undone[e.d.c .. ":" .. e.d.s .. ":" .. e.d.team] = true end
  local out = {}
  for _, e in ipairs(Ledger:Entries("award")) do
    if not undone[e.c .. ":" .. e.s .. ":" .. e.d.team] then out[#out + 1] = e end
  end
  Session.awardCache, Session.awardVersion = out, Ledger.version
  return out
end

---------------------------------------------------------------------------
-- Messaging (with local delivery, so the loot master sees their own popup,
-- and the sandbox works without sending anything)
---------------------------------------------------------------------------
local handlers = {}
function Session:Channel()
  if self.current and self.current.practice then return nil end -- a practice raid says nothing to anybody
  if IsInRaid() then return "RAID" elseif IsInGroup() then return "PARTY" end
end

function Session:Broadcast(msgType, data, key)
  local channel = self:Channel()
  if channel and HSQ.Comm.enabled then HSQ.Comm:Send(msgType, data, channel, nil, "ALERT", key) end
  if handlers[msgType] then HSQ.SafeCall(handlers[msgType], data, HSQ.Members.me) end
end

local function register(msgType, fn)
  handlers[msgType] = fn
  HSQ.Comm:Register(msgType, fn)
end

---------------------------------------------------------------------------
-- Running a session (loot master)
---------------------------------------------------------------------------
function Session:CanRun(teamId)
  return HSQ.Permissions:Can("loot.run") or HSQ.Teams:IsLeader(teamId, HSQ.Members.me)
end

function Session:IsOwner()
  return self.current and self.current.owner == HSQ.Members.me
end

-- how (raid loot, Loot/RaidLoot.lua): live = the black windows run it, one roll
-- at a time; free = a raid without the guild: no guild rule is read and no
-- guild record is written.
function Session:Start(teamId, how)
  local free = how and how.free or nil
  if free then teamId = nil else teamId = teamId or HSQ.Teams:Default() end
  if not free and HSQ.DB:GuildKey() and not self:CanRun(teamId) then return nil, L["You can't run loot for this team."] end
  -- fairness: the loot rules read Warmarks and history, so waiting loot records
  -- are taken in now, whatever the Guild data setting (Core/DataFlow.lua)
  if HSQ.DataFlow then HSQ.DataFlow:CollectLoot() end
  local raid = HSQ.Raids:Current()
  self.current = {
    id = Util.NewId("s"), team = teamId, owner = HSQ.Members.me, raid = raid and raid.id,
    items = {}, roles = (HSQ.DB.char.lootRoles or {}), plusOnes = {},
    live = how and how.live or nil, free = free, practice = how and how.practice or nil,
  }
  HSQ:Fire("LOOT_SESSION_CHANGED")
  return self.current
end

function Session:End()
  local s = self.current
  if s and s.owner == HSQ.Members.me then
    -- tell the raid, so their pop-ups close
    local channel = self:Channel()
    if channel and HSQ.Comm.enabled then HSQ.Comm:Send("LZ", { sid = s.id }, channel, nil, "ALERT") end
    HSQ.DB.char.session = nil
  end
  self.current = nil
  HSQ:Fire("LOOT_SESSION_CHANGED")
end

-- Keep the session I'm running in my saved data, so a reload or a crash in the
-- middle of a raid doesn't lose the items, answers and +1 counts.
function Session:Remember()
  local s = self.current
  if s and s.owner == HSQ.Members.me and not s.practice then
    -- while the game hides the guild's name, the copy keeps the guild it was saved under
    local before = HSQ.DB.char.session
    local guild = HSQ.DB:GuildKey()
    if not guild and HSQ.DB:GuildPending() and type(before) == "table" then guild = before.guild end
    HSQ.DB.char.session = { t = Util.Now(), guild = guild or false, s = s }
  end
end

function Session:Restore()
  local saved = HSQ.DB.char.session
  if type(saved) ~= "table" or type(saved.s) ~= "table" then return false end
  -- right after a login the game may not have named the guild yet: the copy
  -- waits (OnEnable asks again), it is never thrown away on a guess
  if HSQ.DB:GuildPending() then return false end
  local s = saved.s
  local fresh = Util.Now() - (saved.t or 0) < Session.KEEP_HOURS * 3600
  if not fresh or s.owner ~= HSQ.Members.me or saved.guild ~= (HSQ.DB:GuildKey() or false) or type(s.items) ~= "table" then
    HSQ.DB.char.session = nil
    return false
  end
  s.plusOnes, s.roles = s.plusOnes or {}, HSQ.DB.char.lootRoles or {}
  local now = Util.Now()
  for i, item in pairs(s.items) do
    if type(i) == "number" and i > nextIndex then nextIndex = i end
    item.responses, item.votes, item.opts = item.responses or {}, item.votes or {}, item.opts or {}
    -- a session kept by an older build settled no prices: the price (and the
    -- lowest bid) the raiders were shown when the item went up stand from here on
    if item.style == "wm" and type(item.fix) ~= "table" and type(item.price) == "number" then
      item.fix = { price = item.price, minBid = tonumber(item.minBid) }
    end
    -- the time to answer: a closed item stays closed (and its grace is over),
    -- a running one goes on with what is left by the wall clock
    local secs = Session.ValidSecs(item.secs)
    if item.closed then
      item.closed, item.due, item.dueAt, item.closedAt = true, nil, nil, nil
    elseif secs and type(item.dueAt) == "number" then
      local left = item.dueAt - now
      if left <= 0 then
        close(item, "time")
        item.closedAt = nil
      else
        item.due = GetTime() + math.min(left, Session.SECS_MAX)
      end
    else
      item.secs, item.due, item.dueAt = nil, nil, nil
    end
  end
  self.current = s
  self:Watch(true)
  HSQ:Fire("LOOT_SESSION_CHANGED")
  return true
end

function Session:SetRole(role, name)
  HSQ.DB.char.lootRoles = HSQ.DB.char.lootRoles or {}
  HSQ.DB.char.lootRoles[role] = name
  if self.current then
    self.current.roles = HSQ.DB.char.lootRoles
    self:RecomputeOpen() -- items that wait for this role get their winner now
  end
  HSQ:Fire("LOOT_SESSION_CHANGED")
end

-- The Warmarks standings the rules go by for a team: a raider's main, and for
-- family raiders from other guilds their own guild's Warmarks when the family
-- shares points.
local function ruleStandings(team)
  local mainStand = HSQ.Warmarks:Standings(team)
  return setmetatable({}, { __index = function(_, n)
    local r = mainStand[HSQ.Alts and HSQ.Alts:MainOf(n) or n]
    if r == nil and HSQ.Families then r = HSQ.Families:PointsFor(n) end
    return r
  end })
end

-- Does this session follow the guild's rules and write its records?
local function guildRun(s) return s ~= nil and not s.free and HSQ.DB:GuildKey() or nil end

-- The same standings for the session I am in (the session window's Bid
-- column), or nil when there are none, as in Context.
function Session:RuleStandings()
  local s = self.current
  if not guildRun(s) then return nil end
  return ruleStandings(s.team)
end

-- Context the Charter and Decide need for an item.
function Session:Context(item)
  local s = self.current
  local sheet = HSQ.Reserves:Sheet()
  local ctx = { roles = s.roles, plusOnes = s.plusOnes, boss = item.boss }
  -- who is here: a reserver who left the group can't win
  -- (only when the game named the whole group: inside an instance it can hide
  -- names, and nobody loses an item for being hidden)
  if IsInGroup and IsInGroup() and not s.practice then
    local here, sure = HSQ.Raids.GroupKnown()
    if sure and #here > 1 then
      ctx.present = {}
      for _, n in ipairs(here) do ctx.present[n] = true end
    end
  end
  local streaks = HSQ.Reserves:Streaks(s.team, item.id)
  if s.live and next(streaks) then
    -- raid loot: only reserves that are not used up, of players who are here
    local due = HSQ.Reserves:Due(item.id, HSQ.RaidLoot:DropOf(item))
    for n in pairs(streaks) do if not due[n] then streaks[n] = nil end end
  end
  ctx.reserved = next(streaks) ~= nil
  ctx.reservers = streaks
  ctx.hardFor = item.hardFor or sheet and sheet.hard and sheet.hard[item.id]
  ctx.hard = ctx.hardFor ~= nil
  -- raid loot: a player counts once their roll is in (see Session.Counted)
  ctx.rolledOnly = item.live or nil
  if guildRun(s) then
    local cfg = HSQ.Warmarks:Config(s.team)
    ctx.preset = cfg.preset
    ctx.standings = ruleStandings(s.team)
    -- What a Warmarks item costs is settled when it goes up (item.fix, see
    -- AddItem): a price level or a share confirmed in the middle of a session
    -- changes the items put up after it, never one that is already open (the
    -- user, 2026-12-10). An item that is only now going up has no such numbers
    -- yet and gets today's.
    local fix = item.style == "wm" and type(item.fix) == "table" and item.fix or nil
    ctx.price = (fix and tonumber(fix.price)) or Items.Price(item.desc, cfg)
    ctx.weight = (fix and tonumber(fix.weight)) or Items.Weight(item.desc, cfg)
    if fix and fix.all then
      ctx.minBid, ctx.osShare, ctx.osPrice = tonumber(fix.minBid), tonumber(fix.osShare) or 0, tonumber(fix.osPrice)
    else
      -- sealed bidding: the lowest bid that counts
      if cfg.preset == "bid" and (cfg.minBidShare or 0) > 0 then ctx.minBid = math.max(1, math.ceil(ctx.price * cfg.minBidShare)) end
      -- (a session kept from an older build: the minimum the raiders were shown stands)
      if fix and tonumber(fix.minBid) then ctx.minBid = tonumber(fix.minBid) end
      -- off spec costs a share of the price, if the team says so
      ctx.osShare = math.max(0, math.min(1, cfg.osShare or 0))
      if ctx.osShare > 0 then ctx.osPrice = math.max(1, math.floor(ctx.price * ctx.osShare + 0.5)) end
    end
    -- one main-spec Warmarks item a night
    if cfg.onePerNight then ctx.wonTonight = self:WonTonight() end
    ctx.plusOnes = self:PlusCounts(cfg)
    ctx.eligible = {}
    for name in pairs(item.responses) do ctx.eligible[name] = HSQ.Warmarks:Eligible(s.team, name) end
    local prio = Ledger:Latest("prio", function(e) return e.d.team .. ":" .. e.d.item end)[s.team .. ":" .. item.id]
    ctx.prio = prio and prio.d.names or nil
    local att = HSQ.Raids:Attendance(s.team, 10)
    ctx.boosts = {}
    for name, a in pairs(att) do ctx.boosts[name] = math.floor((a.pct or 0) * 20) end
    -- attendance is kept per main: an alt gets its main's boost
    setmetatable(ctx.boosts, { __index = function(t, n)
      local m = HSQ.Alts and HSQ.Alts:MainOf(n) or n
      return m ~= n and rawget(t, m) or nil
    end })
  end
  return ctx
end

-- Who already bought a main-spec item with Warmarks tonight (this raid, or this session).
function Session:WonTonight()
  local s, out = self.current, {}
  local main = function(n) return HSQ.Alts and HSQ.Alts:MainOf(n) or n end
  for _, item in pairs(s.items) do
    local a = item.awarded
    if a and item.style == "wm" and a.plus and (a.price or 0) > 0 then out[main(a.to)] = true end
  end
  if s.raid ~= nil then
    for _, e in ipairs(Session.Awards()) do
      if e.d.raid == s.raid and e.d.style == "wm" and e.d.plus ~= false and (e.d.price or 0) > 0 then out[main(e.d.to)] = true end
    end
  end
  return setmetatable(out, { __index = function(t, n) local m = main(n); return m ~= n and rawget(t, m) or nil end })
end

-- +1 counts: main-spec wins per raid, per week or per season (the team's
-- choice), counted from the guild's records so they survive a reload or a
-- change of loot master. Outside a recorded raid, this session's own count.
function Session:PlusCounts(cfg)
  local s = self.current
  local period = cfg.plusPeriod or "raid"
  if period == "raid" and s.raid == nil then return s.plusOnes end
  local main = function(n) return HSQ.Alts and HSQ.Alts:MainOf(n) or n end
  local out, now = {}, Util.Now()
  for _, e in ipairs(Session.Awards()) do
    if e.d.team == s.team and e.d.plus ~= false and e.d.style ~= "give" then
      local counts
      if period == "raid" then counts = e.d.raid == s.raid
      elseif period == "week" then counts = HSQ.Warmarks.WeekOf(e.t) == HSQ.Warmarks.WeekOf(now)
      else counts = e.t >= (cfg.seasonStart or 0) end
      if counts then out[main(e.d.to)] = (out[main(e.d.to)] or 0) + 1 end
    end
  end
  return setmetatable(out, { __index = function(t, n) local m = main(n); return m ~= n and rawget(t, m) or nil end })
end

-- The answers that decide an item. In raid loot a player who only pressed a
-- button and whose roll never came does not count (and does not tie at 0).
function Session.Counted(item)
  if not item.live then return item.responses end
  -- (the council: an answer without a roll shows interest just as well)
  local all, hard = item.style == "council" or not rolls(item), item.hard
  if all and not hard then return item.responses end
  local out = {}
  for name, r in pairs(item.responses) do
    if (all or r.tier == "pass" or r.roll ~= nil) and (not hard or HSQ.RaidLoot:MayRoll(hard, name)) then out[name] = r end
  end
  return out
end

-- Put an item up. Returns the item index.
-- how (raid loot): rule = the rule to use in place of the charter's, secs = the
-- time to roll, reservers = who reserved it (shown on the raiders' cards).
function Session:AddItem(link, boss, how)
  local s = self.current
  if not s or s.owner ~= HSQ.Members.me then return nil end
  local desc = Items.Describe(link)
  if not desc.id then return nil end
  nextIndex = nextIndex + 1
  if not s.practice then HSQ.LootLog.ZoneFor(s) end
  if not boss and not s.practice then boss = HSQ.LootLog:BossFor(desc.id, s.live) end
  local item = { i = nextIndex, link = desc.link or link, id = desc.id, desc = desc, boss = boss, responses = {}, votes = {} }
  item.live = s.live
  if how and how.hard then item.hard, item.hardFor = how.hard, how.hardFor end
  if how and type(how.desc) == "table" then item.desc = how.desc; desc = how.desc end
  local ctx = self:Context(item)
  local charter = how and how.charter or guildRun(s) and Charter:ForTeam(s.team) or Charter.BUNDLES.sr_roll
  local rule = how and how.rule or Charter.Evaluate(charter, desc, ctx)
  -- a copy: the rule's own options belong to the charter and must not change
  item.style, item.opts = rule.style, Util.DeepCopy(rule.opts or {})
  if item.style == "wm" then item.opts.preset = how and how.preset or item.opts.preset or ctx.preset end
  item.ruleText = Charter.Describe(rule)
  -- what it costs, so raiders see it before they answer
  if item.style == "wm" then item.price, item.minBid = ctx.price, (item.opts.preset == "bid") and ctx.minBid or nil end
  -- and it costs that until it is awarded: the price, the lowest bid, the
  -- off-spec price and the price weight are settled now (read in Context)
  if item.style == "wm" and ctx.price ~= nil then
    item.fix = { all = true, price = ctx.price, weight = ctx.weight, minBid = ctx.minBid, osShare = ctx.osShare, osPrice = ctx.osPrice }
  end
  -- the time to answer, when I chose one and the item is one raiders answer
  local secs
  if s.live then secs = how and Session.ValidSecs(how.secs) or nil else secs = self:AnswerTime() end
  if NO_ANSWERS[item.style] then secs = nil end
  if secs then arm(item, secs) end
  s.items[item.i] = item
  local council = item.live and item.style == "council" and HSQ.RaidLoot.run ~= nil
  local only, sure
  if item.hard then
    only, sure = HSQ.RaidLoot:HardNames(item.hard)
    item.only, item.loose = HSQ.RaidLoot.NameSet(only), not sure or nil
  end
  item.up = { sid = s.id, owner = s.owner, i = item.i, link = item.link, style = item.style,
    preset = item.opts.preset, rule = item.ruleText, team = s.team, price = item.price, min = item.minBid,
    secs = item.secs, lv = item.live and 1 or nil, rs = item.live and how and how.reservers or nil,
    open = item.opts.open and 1 or nil, b = HSQ.LootLog.Name(boss),
    hr = only, hx = only and not sure and 1 or nil }
  if council then
    HSQ.RaidLoot:SyncCouncil()
    for k, v in pairs(HSQ.RaidLoot.CouncilFields(s)) do item.up[k] = v end
  end
  self:Broadcast("LS", item.up)
  self:Watch()
  self:Recompute(item.i)
  HSQ:Fire("LOOT_SESSION_CHANGED")
  return item.i
end

function Session:Recompute(i)
  local s = self.current
  local item = s and s.items[i]
  if not item or item.awarded then return end
  item.result = Decide.Winner(item.style, Session.Counted(item), self:Context(item), item.opts)
end

-- Every open item of the session I run is worked out again. An award moves
-- Warmarks, +1 counts and who already won tonight, so the winner of the next
-- item can change with it: several items from one boss are often up together.
function Session:RecomputeOpen()
  local s = self.current
  if not s or s.owner ~= HSQ.Members.me then return end
  for i, item in pairs(s.items) do
    if not item.awarded then self:Recompute(i) end
  end
end

function Session:SetResponse(i, name, fields)
  local s = self.current
  local item = s and s.items[i]
  if not item or item.awarded then return end
  local r = item.responses[name] or {}
  for k, v in pairs(fields) do r[k] = v end
  item.responses[name] = r
  -- The order of the answers that come with a roll: a roll goes to the oldest
  -- one still waiting. Counted from the first answer that is not a pass, which
  -- is when the answer button rolls (a pass changed to "need" rolls then).
  if fields.tier and fields.tier ~= "pass" and not r.n then
    s.answers = (s.answers or 0) + 1
    r.n = s.answers
  end
  if s.owner == HSQ.Members.me then self:Recompute(i) end
  HSQ:Fire("LOOT_SESSION_CHANGED")
end

-- Who can be handed an item besides the players who answered: everybody else
-- in my group (the user, 2026-12-10: "anybody in the group"). Only when the
-- game names the whole group: inside an instance it can hide names, and
-- nothing is decided from a list that is not complete. Returns the names in
-- order, and false as the second value when I am in a group the game does not
-- name in full (then the list is empty).
function Session:Others(item)
  local s = self.current
  if not s or s.owner ~= HSQ.Members.me or type(item) ~= "table" or item.awarded then return {}, true end
  if not (IsInGroup and IsInGroup()) then return {}, true end
  local here, sure = HSQ.Raids.GroupKnown()
  if not sure or #here < 2 then return {}, false end
  local out = {}
  for _, n in ipairs(here) do
    if not (item.responses and item.responses[n]) then out[#out + 1] = n end
  end
  table.sort(out)
  return out, true
end

-- May the loot master hand this item to this player? Whoever answered it, the
-- session's banker and disenchanter, and anybody else in my group (Others).
local function mayGive(self, item, name)
  if item.responses[name] then return true end
  local roles = self.current.roles or {}
  if name == roles.banker or name == roles.disenchanter then return true end
  for _, n in ipairs((self:Others(item))) do
    if n == name then return true end
  end
  return false
end

-- A Warmarks item handed to a player who did not answer: the loot master
-- chooses each time, free or the item's price (the user, 2026-12-10). This is
-- that price: what a main-spec pick by hand would pay. With fixed prices it is
-- the item's price; under sealed bidding it is the lowest bid that counts
-- (they made no bid, and no pick by hand costs a bidder more than they bid or
-- that minimum). nil when there is nothing to choose: the item is not paid in
-- Warmarks, the player answered, the player is the session's banker or
-- disenchanter (always free), or that price is nothing.
local function handPrice(self, item, name)
  if item.style ~= "wm" or type(name) ~= "string" or item.responses[name] then return nil end
  local roles = self.current.roles or {}
  if name == roles.banker or name == roles.disenchanter then return nil end
  local ctx = self:Context(item)
  local price
  if item.opts.preset == "bid" then price = ctx.minBid else price = ctx.price end
  price = tonumber(price)
  if not price or price <= 0 then return nil end
  return price
end

function Session:HandPrice(i, name)
  local s = self.current
  local item = s and s.items[i]
  if not item or item.awarded or s.owner ~= HSQ.Members.me then return nil end
  return handPrice(self, item, name)
end

-- What the loot master's own pick pays. A Warmarks item is never free for a
-- main-spec answer just because it was picked by hand. A player who did not
-- answer gets it free, unless the loot master chose the item's price for this
-- hand-over (charge = true, see HandPrice).
function Session:ManualPrice(item, name, charge)
  if item.style ~= "wm" then return 0 end
  local r = item.responses[name]
  if not r then return charge == true and handPrice(self, item, name) or 0 end
  local ctx = self:Context(item)
  if r.tier == "os" then return ctx.osPrice or 0 end
  if r.tier ~= "ms" then return 0 end
  if item.opts.preset == "bid" then
    return math.max(Decide.CountedBid(r.bid, ctx.standings, name), ctx.minBid or 0)
  end
  return ctx.price or 0
end

-- What awarding this item to this player costs them, and what they have:
-- price, balance. nil when the item is not paid in Warmarks or the standings
-- are not known. For the question before a pick by hand: the price stands
-- (ManualPrice), also when it takes the player below zero, and the loot
-- master is told so first (the user, 2026-12-05). charge: as for Award.
function Session:PickCost(i, name, charge)
  local s = self.current
  local item = s and s.items[i]
  if not item or item.awarded or item.style ~= "wm" or type(name) ~= "string" then return nil end
  local price
  if item.result and item.result.winner == name then price = item.result.price or 0 else price = self:ManualPrice(item, name, charge) end
  local ctx = self:Context(item)
  if not ctx.standings then return nil end
  local st = ctx.standings[name]
  return price, (st and tonumber(st.bal)) or 0
end

-- Award an item (the suggested winner, or the loot master's pick).
-- charge = true: the pick is a player who did not answer a Warmarks item, and
-- the loot master chose the item's price over free for them.
-- how (raid loot): why = the reason in the record, plus = false for a win that
-- is no +1 (the bank, the disenchanter, a gift).
function Session:Award(i, name, charge, how)
  local s = self.current
  local item = s and s.items[i]
  if not item or s.owner ~= HSQ.Members.me then return false end
  if item.awarded then return false, L["This item is already awarded. Undo the award first to change it."] end
  if type(name) ~= "string" then name = nil end
  name = name or (item.result and item.result.winner)
  if not name then return false, L["No winner yet."] end
  local suggested = item.result and item.result.winner == name
  if not suggested and not mayGive(self, item, name) then
    return false, string.format(L["Nothing was given: %s did not answer and the game does not name them in your group."], name)
  end
  local why = how and how.why or suggested and item.result.reason or L["Loot master's choice"]
  local price
  if suggested then price = item.result.price or 0 else price = self:ManualPrice(item, name, charge) end
  -- a +1 is a main-spec win by a player: not off spec, cosmetic, the bank or the disenchanter
  local tier = item.responses[name] and item.responses[name].tier
  local plus = item.style ~= "give" and (tier == nil or tier == "ms")
  if how and how.plus == false then plus = false end
  local awarded = { to = name, why = why, price = price, t = Util.Now(), plus = plus or nil }
  local record = { team = s.team, raid = s.raid, item = item.id, link = (type(item.link) == "string" and #item.link <= 400) and item.link or nil,
    to = name, style = item.style, price = price, why = type(why) == "string" and why:sub(1, 400) or nil, plus = plus and true or false,
    boss = HSQ.LootLog.Name(item.boss), zone = not s.practice and HSQ.LootLog.ZoneFor(s) or nil }
  if item.style == "wm" and price > 0 and guildRun(s) then
    -- the item's price weight, for working out the team's balanced price level
    local ctx = self:Context(item)
    local w = Util.Round((ctx.weight or 1) * ((tier == "os" and ctx.osShare) or 1), 3)
    if w > 0 and w <= 1000 then record.w = w end
  end
  if item.style == "wm" and item.opts.preset == "bid" then
    -- who shares the payment: the whole group. When the game hides names (it
    -- can inside an instance), the last attendance check of the raid I record;
    -- failing that nobody, rather than a few names taking it all.
    local present, sure = HSQ.Raids.GroupKnown()
    if not sure then
      local cur = HSQ.Raids:Current()
      present = cur and type(cur.last) == "table" and cur.last or {}
    end
    if #present > 1 and #present <= 100 then record.share = present end
  end
  -- Sealed bids are opened for everyone once the item is awarded: each bid as
  -- it counted, never more than the bidder had. Worked out before the award
  -- is recorded, because the award itself moves the balances.
  local bids
  if item.style == "wm" and item.opts.preset == "bid" then
    bids = {}
    local standings = guildRun(s) and ruleStandings(s.team) or nil
    for who, r in pairs(item.responses) do
      if r.bid then bids[who] = Decide.CountedBid(r.bid, standings, who) end
    end
  end
  -- The guild record comes first. When it cannot be written nothing is
  -- awarded: an item handed out without its record would cost no Warmarks.
  if guildRun(s) then
    local e, err = Ledger:Add("award", record)
    if not e and err == "too large" and record.share then
      -- a rare, very large group: the award counts, the payment is not shared
      record.share = nil
      e, err = Ledger:Add("award", record)
    end
    if not e then
      HSQ:Debug("award not recorded:", err)
      if err == "no right" then return false, L["You can't run loot for this team."] end
      return false, L["The award could not be saved for the guild, so nothing was changed. Try again."]
    end
    awarded.ref = { c = e.c, s = e.s }
  end
  item.awarded = awarded
  if plus then s.plusOnes[name] = (s.plusOnes[name] or 0) + 1 end
  if not s.practice then
    HSQ.LootLog:Add({ t = awarded.t, item = item.id, link = item.link, to = name, why = how and how.own or why, price = price, boss = record.boss, zone = record.zone,
      class = HSQ.RaidLoot:ClassOf(name), sid = s.id, i = item.i, free = not guildRun(s) or nil, guild = guildRun(s) and HSQ.DB:GuildKey() or nil,
      ref = awarded.ref and (awarded.ref.c .. ":" .. awarded.ref.s) or nil })
  end
  -- (raid loot hands over in a step of its own: "Give item")
  if not item.live then self:TryMasterLoot(item, name) end
  -- (my own window keeps showing the bids as they counted at this award)
  if bids then
    for who, bid in pairs(bids) do item.responses[who].counted = bid end
  end
  self:Broadcast("LW", { sid = s.id, i = i, to = name, why = why, link = item.link, price = price, bids = bids })
  self:RecomputeOpen() -- the winner paid: the other open items are decided on the new numbers
  HSQ:Fire("LOOT_SESSION_CHANGED")
  return true
end

-- Take an award back: the record stops counting (points are returned), and the
-- item is open again for a new decision.
function Session:Undo(i)
  local s = self.current
  local item = s and s.items[i]
  if not item or not item.awarded or s.owner ~= HSQ.Members.me then return false end
  local a = item.awarded
  if a.ref and guildRun(s) then
    local ok, err = Ledger:Add("unaward", { team = s.team, c = a.ref.c, s = a.ref.s })
    if not ok then return false, err end
  end
  if a.plus then s.plusOnes[a.to] = math.max(0, (s.plusOnes[a.to] or 1) - 1) end
  HSQ.LootLog:Remove(a.t, a.to, item.link)
  local handed = item.handed
  item.awarded, item.announced, item.handed, item.bagged = nil, nil, nil, nil
  -- the item is open again: its bids count by what the bidders have now
  for _, r in pairs(item.responses) do r.counted = nil end
  self:Broadcast("LU", { sid = s.id, i = i })
  self:Watch()
  self:RecomputeOpen() -- this item, and the others: the points are back
  HSQ:Fire("LOOT_SESSION_CHANGED")
  return true, handed and L["The item was already handed over in game. Trade it to the new winner."] or nil
end

-- Tie: the tied players roll once more. Only those rolls count, and only between them.
function Session:RerollTie(i)
  local s = self.current
  local item = s and s.items[i]
  local tie = item and not item.awarded and item.result and item.result.tie
  if not tie or s.owner ~= HSQ.Members.me then return false end
  item.tiebreak = {}
  for _, n in ipairs(tie) do
    item.tiebreak[n] = true
    item.responses[n] = item.responses[n] or {}
    item.responses[n].tb = nil
  end
  local channel = self:Channel()
  if channel then
    local plain = (item.link or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H[^|]+|h", ""):gsub("|h", "")
    Util.SendChat(string.format(L["Tie on %s: %s, /roll again."], plain, table.concat(tie, ", ")), channel)
  end
  self:Broadcast("LT", { sid = s.id, i = i, names = tie })
  HSQ:Fire("LOOT_SESSION_CHANGED")
  return true
end

-- Skip: the item stops taking answers now, for everyone. Nothing is awarded.
function Session:Skip(i)
  local s = self.current
  local item = s and s.items[i]
  if not item or s.owner ~= HSQ.Members.me or item.awarded or item.closed then return false end
  self:Broadcast("LC", { sid = s.id, i = i })
  return true
end

-- Raid loot: the roll ends in secs seconds, for everyone. Rolls still count
-- until then. Nothing is awarded at the end.
function Session:CountDown(i, secs)
  local s = self.current
  local item = s and s.items[i]
  if not item or s.owner ~= HSQ.Members.me or item.awarded then return false end
  self:Broadcast("LN", { sid = s.id, i = i, secs = secs })
  return true
end

-- Raid loot: the roll is called off. The item goes back to the loot master's
-- list as if it had never been up, and every roll made for it is void.
function Session:TakeDown(i)
  local s = self.current
  local item = s and s.items[i]
  if not item or s.owner ~= HSQ.Members.me or item.awarded then return false end
  self:Broadcast("LC", { sid = s.id, i = i }) -- (an older Hearthsquare only knows "closed")
  self:Broadcast("LY", { sid = s.id, i = i })
  return true
end

-- Give more time: the item takes answers again, for secs seconds (my chosen
-- time to answer when not given), counted by each client from receipt.
function Session:GiveTime(i, secs)
  local s = self.current
  local item = s and s.items[i]
  if not item or s.owner ~= HSQ.Members.me or item.awarded then return false end
  if secs == nil then secs = self:AnswerTime() or Session.MORE_TIME end
  secs = Session.ValidSecs(secs)
  if not secs then return false end
  self:Broadcast("LC", { sid = s.id, i = i, secs = secs })
  return true
end

-- Who in my group has not answered an item (for the loot master, once it is
-- closed). On a reserved item only its reservers are expected to answer.
-- nil when the game names nobody but me.
function Session:Unanswered(item)
  local s = self.current
  if not s or type(item) ~= "table" then return nil end
  local here = HSQ.Raids.GroupNames()
  if #here < 2 then return nil end
  local only
  if item.style == "sr" and s.team and s.owner == HSQ.Members.me then only = HSQ.Reserves:Streaks(s.team, item.id) end
  local out = {}
  for _, n in ipairs(here) do
    if not (item.responses and item.responses[n]) and (not only or only[n]) then out[#out + 1] = n end
  end
  table.sort(out)
  return out
end

-- Hand the item over by master loot when the loot window is open and the game
-- allows it. The award and the hand-over are two things: an awarded item is
-- either handed over (item.handed) or still to be traded (item.bagged, the
-- "To hand out" list), never neither.
Session.HAND_CHECK = 2 -- seconds after a hand-over before looking whether the game took it
function Session:TryMasterLoot(item, name)
  local n = GetNumLootItems and GetNumLootItems() or 0
  for slot = 1, n do
    local ok, link = pcall(GetLootSlotLink, slot)
    if ok and link and Items.IdFromLink(link) == item.id then
      for c = 1, 40 do
        local okC, cand = pcall(GetMasterLootCandidate, slot, c)
        if okC and cand and Util.FullName(cand) == name then
          if pcall(GiveMasterLoot, slot, c) then
            item.handed, item.bagged = true, nil
            self:CheckHanded(item, slot)
            return true
          end
          -- the game refused: the item stays with me, to be traded
          item.handed, item.bagged = nil, true
          return false
        end
      end
    end
  end
  item.handed, item.bagged = nil, true -- hand it out by trade later
  return false
end

-- The game can also refuse a hand-over without an error (the winner's bags are
-- full, they are too far away): a moment later the item is still in the loot
-- window. Then it needs a trade after all.
function Session:CheckHanded(item, slot)
  C_Timer.After(Session.HAND_CHECK, function()
    if not item.awarded or not item.handed then return end
    local n = GetNumLootItems and GetNumLootItems() or 0
    if slot > n then return end -- the window is closed or the slot is gone: it was taken
    local ok, link = pcall(GetLootSlotLink, slot)
    if ok and type(link) == "string" and not Util.IsSecret(link) and Items.IdFromLink(link) == item.id then
      item.handed, item.bagged = nil, true
      HSQ:Fire("LOOT_SESSION_CHANGED")
    end
  end)
end

function Session:AnnounceText(item)
  local a = item.awarded
  local plain = (item.link or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H[^|]+|h", ""):gsub("|h", "")
  return string.format("%s -> %s (%s)", plain, a.to, a.why)
end

-- Post the awards to group chat (from a button click, as the game requires).
function Session:Announce()
  local s, channel = self.current, self:Channel()
  if not s or not channel then return end
  for _, item in pairs(s.items) do
    if item.awarded and not item.announced then
      HSQ.Util.SendChat(self:AnnounceText(item), channel)
      item.announced = true
    end
  end
end

---------------------------------------------------------------------------
-- Responses from raiders
---------------------------------------------------------------------------
-- My response (from the popup). Rolls are real /rolls.
function Session:Respond(i, tier, extra)
  local s = self.current
  local item = s and s.items[i]
  if not item then return end
  -- closed for answers (time up or skipped): nothing is sent
  if item.closed or (type(item.due) == "number" and GetTime() >= item.due) then return end
  local data = { sid = s.id, i = i, tier = tier, note = extra and extra.note,
    resp = extra and extra.resp, eq = self:EquippedLevel(item), w = item.live and item.style == "council" and self:Worn(item) or nil }
  local sent = "LR:" .. tostring(s.id) .. ":" .. tostring(i)
  self:Broadcast("LR", data, sent)
  -- a bid is sealed: it goes to the loot master alone
  local bid = extra and tonumber(extra.bid)
  if bid then
    item.myBid = bid
    if s.owner == HSQ.Members.me then self:SetResponse(i, s.owner, { bid = bid })
    elseif HSQ.Comm.enabled then HSQ.Comm:Send("LB", { sid = s.id, i = i, bid = bid }, "WHISPER", s.owner, "ALERT") end
  end
  item.myResponse = tier
  -- one roll per item: changing your answer keeps the roll you already made
  if tier ~= "pass" and not item.myRolled and not item.myRolling and rolls(item) then self:RollFor(s, item, sent) end
  item.myAnswer = (extra and type(extra.resp) == "string") and extra.resp or tier -- which button, for the pop-up
  HSQ:Fire("LOOT_SESSION_CHANGED")
end

-- My roll for an item I answered. It is made once the answer has left: the
-- loot master counts a roll only for an answer they already have (see "Rolls"
-- near the top of this file). The answer nearly always leaves at once; when
-- messages are queued the roll waits for it, ROLL_WAIT seconds at most.
function Session:RollFor(s, item, sent, waited)
  waited = waited or 0
  if sent and waited < Session.ROLL_WAIT and HSQ.Comm:Waiting(sent) and C_Timer and C_Timer.After then
    item.myRolling = true
    C_Timer.After(Session.ROLL_STEP, function()
      -- the session ended, the item went, or I passed after all: no roll
      if self.current ~= s or item.awarded or item.myResponse == "pass" then item.myRolling = nil; return end
      self:RollFor(s, item, sent, waited + Session.ROLL_STEP)
    end)
    return
  end
  item.myRolling = nil
  -- (raid loot: off spec rolls 1 to 99, so everybody reads it in chat)
  local top = (item.live and item.myResponse == "os") and 99 or 100
  if s.practice then item.myRolled = true; HSQ.RaidLoot:PracticeRoll(item, top); return end
  local fn = RandomRoll
  if not fn then return end
  local ok, err = pcall(fn, 1, top)
  if ok then
    item.myRolled = true
  elseif not s.rollErrorShown then
    s.rollErrorShown = true -- one plain line per session
    HSQ:Print(string.format(L["The game would not roll for you: %s"], tostring(err)))
  end
end

local SLOT_FOR = {
  INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CHEST = 5, INVTYPE_ROBE = 5, INVTYPE_WAIST = 6,
  INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_FINGER = 11, INVTYPE_TRINKET = 13,
  INVTYPE_CLOAK = 15, INVTYPE_WEAPON = 16, INVTYPE_2HWEAPON = 16, INVTYPE_WEAPONMAINHAND = 16,
  INVTYPE_WEAPONOFFHAND = 17, INVTYPE_SHIELD = 17, INVTYPE_HOLDABLE = 17, INVTYPE_RANGED = 18, INVTYPE_RANGEDRIGHT = 18,
}
-- Item level of what I wear in that slot (helps the council).
function Session:EquippedLevel(item)
  local slot = item.desc and SLOT_FOR[item.desc.loc or ""]
  if not slot or not GetInventoryItemLink then return nil end
  local ok, link = pcall(GetInventoryItemLink, "player", slot)
  if not ok or not link then return nil end
  local d = Items.Describe(link)
  return d.ilvl
end

-- The items I wear in that slot, for the council's table: rings, trinkets and
-- one-hand weapons have two.
local SECOND = { [11] = 12, [13] = 14, [16] = 17 }
function Session:Worn(item)
  local loc = item.desc and item.desc.loc or ""
  local slot = SLOT_FOR[loc]
  if not slot or not GetInventoryItemLink then return nil end
  local out = {}
  for _, s in ipairs({ slot, loc ~= "INVTYPE_2HWEAPON" and SECOND[slot] or nil }) do
    local ok, link = pcall(GetInventoryItemLink, "player", s)
    local id = ok and type(link) == "string" and not Util.IsSecret(link) and Items.IdFromLink(link)
    if id then out[#out + 1] = id end
  end
  return #out > 0 and out or nil
end

local function sameSession(d)
  local s = Session.current
  return s and type(d) == "table" and d.sid == s.id and type(d.i) == "number" and s.items[d.i]
end

-- Non-addon players: whisper keywords answer the newest item ("need", "os", "pass").
local KEYWORDS = { need = "ms", ms = "ms", mainspec = "ms", ["1"] = "ms", bid = "ms", os = "os", offspec = "os", greed = "os",
  ["2"] = "os", cosmetic = "cosmetic", tmog = "cosmetic", pass = "pass" }
function Session:OnWhisper(text, sender)
  if not self:IsOwner() or Util.IsSecret(text) or Util.IsSecret(sender) or type(text) ~= "string" then return end
  -- raid loot: words only answer an item nobody rolls for (the council, bids)
  local live = self.current.live
  -- "need", "os 3" (item 3), or just "1" (need) / "2" (off spec)
  local word, num = text:lower():match("^%s*(%a+)%s*(%d*)%s*$")
  if not word then word, num = text:match("^%s*([12])%s*$"), "" end
  local tier = word and KEYWORDS[word]
  if not tier then return end
  -- "bid 50": a sealed bid on the newest item, from a player without the addon
  local bid
  if word == "bid" then bid, num = tonumber(num), "" end
  if word == "bid" and not bid then return end
  local i = tonumber(num)
  if not i then
    -- the newest item that still takes answers
    for idx, item in pairs(self.current.items) do
      if not item.awarded and takesAnswers(item) and (not i or idx > i) then i = idx end
    end
  end
  local item = i and self.current.items[i]
  local who = Util.FullName(sender)
  if not who or not item or not takesAnswers(item) or (live and rolls(item) and item.style ~= "council") then return end
  -- an answer comes from my group. When the game names the whole group, a
  -- whisper from anybody else is not an answer (a guildmate at home could
  -- otherwise win on Warmarks alone).
  if IsInGroup and IsInGroup() then
    local here, sure = HSQ.Raids.GroupKnown()
    if sure and #here > 1 then
      local inGroup = false
      for _, n in ipairs(here) do if n == who then inGroup = true; break end end
      if not inGroup then return end
    end
  end
  if bid then bid = math.max(0, math.min(1e6, math.floor(bid))) end
  self:SetResponse(i, who, { tier = tier, bid = bid })
end

-- /roll results from group chat: each one is used for one item (see "Rolls"
-- near the top of this file).
local rollPattern
local function makeRollPattern()
  local fmt = RANDOM_ROLL_RESULT
  if type(fmt) ~= "string" then return "^(.+) rolls (%d+) %((%d+)%-(%d+)%)$" end
  local p = fmt:gsub("([%(%)%.%-%+%[%]%^%$%?%*])", "%%%1")
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$"
end

function Session:OnSystemMessage(text)
  local s = self.current
  if not s or Util.IsSecret(text) or type(text) ~= "string" then return end
  rollPattern = rollPattern or makeRollPattern()
  local who, roll, lo, hi = text:match(rollPattern)
  if not who or tonumber(lo) ~= 1 or tonumber(hi) ~= 100 then return end -- only standard 1-100 rolls count
  local name = Util.FullName(who)
  roll = tonumber(roll)
  if not name or not roll then return end
  if s.live then return end -- raid loot reads its own rolls (Loot/RaidLoot.lua)
  -- A tie-break the loot master asked for comes first: the oldest open one
  -- this player is in, and the first roll after it was asked for.
  local tie
  for i, item in pairs(s.items) do
    local r = item.responses[name]
    if not item.awarded and item.tiebreak and item.tiebreak[name] and not (r and r.tb) and (tie == nil or keyBefore(i, tie)) then tie = i end
  end
  if tie ~= nil then self:SetResponse(tie, name, { tb = roll }); return end
  local i = self:RollTarget(name)
  -- (nothing of theirs waits for a roll: it counts for nothing, also not for
  -- an answer that comes after it)
  if i ~= nil then self:SetResponse(i, name, { roll = roll }) end
end

-- The open item this player's next roll belongs to, or nil. First the oldest
-- answer (not a pass) that has no roll yet: the roll of somebody who answered
-- in time counts whenever it arrives. Failing that, a reserved item they have
-- not answered: a reserver's roll is their answer, as long as the item takes
-- answers (the loot master knows who reserved it; other clients cannot, and
-- only show what they see).
function Session:RollTarget(name)
  local s = self.current
  if not s then return nil end
  local best, bestN
  for i, item in pairs(s.items) do
    local r = item.responses[name]
    if not item.awarded and rolls(item) and r and r.tier and r.tier ~= "pass" and r.roll == nil then
      local n = r.n or math.huge
      if best == nil or n < bestN or (n == bestN and keyBefore(i, best)) then best, bestN = i, n end
    end
  end
  if best ~= nil then return best end
  local mine = s.owner == HSQ.Members.me
  for i, item in pairs(s.items) do
    if not item.awarded and item.style == "sr" and not item.responses[name] and takesAnswers(item) and (best == nil or keyBefore(i, best)) then
      local reserved = true
      if mine and s.team then reserved = HSQ.Reserves:Streaks(s.team, item.id)[name] ~= nil end
      if reserved then best = i end
    end
  end
  return best
end

function Session:Vote(i, forName)
  local s = self.current
  if s and s.live and s.council then return HSQ.RaidLoot:CastVote(i, forName) end -- (raid loot: the council the loot master picked)
  if not s or not HSQ.Permissions:Can("loot.council") then return end
  self:Broadcast("LV", { sid = s.id, i = i, f = forName })
end

local function tallyVotes(item)
  local counts = {}
  for _, target in pairs(item.votes) do counts[target] = (counts[target] or 0) + 1 end
  for name, r in pairs(item.responses) do r.votes = counts[name] or 0 end
end
Session.Tally = tallyVotes

local GROUP_CHANNEL = { RAID = true, PARTY = true, INSTANCE_CHAT = true }
local MAX_ITEMS = 200       -- items one session may show a raider
local SESSION_IDLE = 1800   -- seconds without news of a session before another may take its place

local function short(v, n) return type(v) == "string" and v:sub(1, n) or nil end

-- Names from a message as a set, or nil: at most 40, each of sane length.
local function nameSet(list)
  if type(list) ~= "table" then return nil end
  local out, n = {}, 0
  for _, v in ipairs(list) do
    if n >= 40 then break end
    if isName(v) then out[v] = true; n = n + 1 end
  end
  return n > 0 and out or nil
end

-- May `sender` replace the session I am following with a new one? Their own
-- earlier session: yes. Somebody else's: only when that session is over (every
-- item awarded, or nothing heard of it for a long while), its owner no longer
-- leads the group, or the group's leader steps in over an assistant. Two loot
-- masters therefore cannot flip everyone's screen back and forth.
local function mayReplace(s, sender)
  if s.owner == sender then return true end
  if GetTime() - (s.seen or 0) > SESSION_IDLE then return true end
  local open = false
  for _, item in pairs(s.items) do if not item.awarded then open = true; break end end
  if not open then return true end
  local Raids = HSQ.Raids
  local theirs, owners = Raids.GroupRole(sender), Raids.GroupRole(s.owner)
  if owners == false or owners == 0 then return true end
  return theirs == 2 and owners ~= 2
end

function Session:OnEnable()
  -- "Item up" (also my own, delivered locally with no channel). From others it
  -- is taken on a group channel only, never a whisper: for a session I already
  -- follow from its owner, and a new session from the group's leader or an assistant.
  register("LS", function(d, sender, channel)
    if type(d) ~= "table" or type(d.link) ~= "string" or #d.link > 400 or type(d.sid) ~= "string" or #d.sid > 40
      or type(d.i) ~= "number" or d.i < 1 or d.i > 1e6 or d.i ~= math.floor(d.i) then return end
    local me = HSQ.Members.me
    local s = Session.current
    if sender ~= me then
      if not GROUP_CHANNEL[channel or ""] then return end
      if s and s.id == d.sid then
        if sender ~= s.owner then return end
      else
        if s and s.owner == me then return end -- I'm running my own
        if not HSQ.Raids.MayLeadLoot(sender) then return end
        if s and not mayReplace(s, sender) then return end
      end
    end
    if not s or s.id ~= d.sid then
      s = { id = d.sid, owner = sender, team = short(d.team, 40), items = {}, plusOnes = {}, roles = {} }
      Session.current = s
    end
    s.seen = GetTime()
    if not s.items[d.i] then
      if sender ~= me and Util.Count(s.items) >= MAX_ITEMS then return end
      local preset = short(d.preset, 16)
      s.items[d.i] = { i = d.i, link = d.link, id = Items.IdFromLink(d.link), desc = Items.Describe(d.link),
        style = short(d.style, 16), preset = preset, ruleText = short(d.rule, 300), responses = {}, votes = {},
        opts = { preset = preset, open = d.open == 1 or nil }, price = tonumber(d.price), minBid = tonumber(d.min),
        live = d.lv == 1 or nil, boss = short(d.b, 120) }
      if d.lv == 1 then
        s.live = true
        s.items[d.i].reservers = nameSet(d.rs)
        if type(d.hr) == "table" then s.items[d.i].only, s.items[d.i].loose = nameSet(d.hr) or {}, d.hx == 1 or nil end
      end
      -- the time to answer, counted from now. An older loot master sends
      -- none, and anything that is not a sane number of seconds is no timer.
      -- Only a new item starts its time: the same item sent again does not.
      local secs = Session.ValidSecs(d.secs)
      if secs then
        arm(s.items[d.i], secs)
        Session:Watch()
      end
    end
    if d.lv == 1 and sender ~= me then HSQ.RaidLoot.TakeCouncil(s, d) end
    HSQ:Fire("LOOT_SESSION_CHANGED")
    HSQ:Fire("LOOT_ITEM_UP", d.i)
  end)
  register("LR", function(d, sender, channel)
    local item = sameSession(d)
    if not item then return end
    -- answers come from the group, on its channel (mine are delivered locally)
    if sender ~= HSQ.Members.me and not GROUP_CHANNEL[channel or ""] then return end
    -- too late: the item is closed (time up or skipped) and the grace is over
    if not takesAnswers(item) then return end
    local tier = d.tier
    if tier ~= "ms" and tier ~= "os" and tier ~= "cosmetic" and tier ~= "pass" then return end
    -- raid loot: the first roll stands. After it an answer can only give way
    -- (main spec to off spec, or pass), never climb.
    if item.live then
      local r = item.responses[sender]
      if r and r.roll and tier ~= "pass" and item.style ~= "council" and not (r.tier == "ms" and tier == "os") then return end
      if tier == "cosmetic" then return end
    end
    local eq = tonumber(d.eq)
    Session:SetResponse(d.i, sender, { tier = tier, note = type(d.note) == "string" and d.note:sub(1, 60) or nil,
      resp = short(d.resp, 16), eq = (eq and eq == eq and eq >= 0 and eq < 1e5) and eq or nil, worn = HSQ.RaidLoot.CleanWorn(d.w) })
  end)
  -- a sealed bid, whispered to me as the loot master
  HSQ.Comm:Register("LB", function(d, sender, channel)
    local item = sameSession(d)
    local bid = type(d) == "table" and tonumber(d.bid)
    if not item or item.awarded or not Session:IsOwner() or not bid or bid < 0 or bid > 1e6 then return end
    if channel ~= "WHISPER" or bid ~= bid then return end -- sealed means whispered; and a bid is a number
    if not takesAnswers(item) then return end -- a bid is an answer: not after the item closed
    Session:SetResponse(d.i, sender, { bid = math.floor(bid) })
  end)
  register("LV", function(d, sender, channel)
    local item = sameSession(d)
    if not item or type(d.f) ~= "string" then return end
    if Session.current.live and Session.current.council then
      if Session:IsOwner() and channel == "WHISPER" then HSQ.RaidLoot:TakeVote(item, sender, d.f) end
      return
    end
    if sender ~= HSQ.Members.me and not GROUP_CHANNEL[channel or ""] then return end
    local isCouncil = sender == HSQ.Members.me and HSQ.Permissions:Can("loot.council") or HSQ.Permissions:Has(sender, "loot.council")
    if not isCouncil then return end
    item.votes[sender] = d.f
    tallyVotes(item)
    if Session:IsOwner() then Session:Recompute(d.i) end
    HSQ:Fire("LOOT_SESSION_CHANGED")
  end)
  register("LT", function(d, sender)
    local item = sameSession(d)
    if not item or sender ~= Session.current.owner or type(d.names) ~= "table" then return end
    if sender ~= HSQ.Members.me then
      item.tiebreak = {}
      for _, n in ipairs(d.names) do if type(n) == "string" then item.tiebreak[n] = true end end
    end
    if item.tiebreak[HSQ.Members.me] and not Session.current.practice then
      -- I'm in the tie: roll again (a real /roll, like the first one)
      if RandomRoll then pcall(RandomRoll, 1, 100) end
      if HSQ.Notify then HSQ.Notify:Show({ title = L["Tie!"], text = (item.link or "") .. "  " .. L["You rolled again to break it."], icon = item.desc and item.desc.icon }) end
    end
    HSQ:Fire("LOOT_SESSION_CHANGED")
  end)
  register("LU", function(d, sender)
    local item = sameSession(d)
    if not item or sender ~= Session.current.owner or sender == HSQ.Members.me then return end
    item.awarded = nil
    HSQ.LootLog:Untold(d.sid, d.i)
    Session:Watch()
    HSQ:Fire("LOOT_SESSION_CHANGED")
  end)
  -- Answers closed for an item (Skip), or a new time to answer for it (Give
  -- more time). Only from the owner of the session it names, on the group
  -- channel (mine is delivered locally). No "secs": closed now. A sane
  -- "secs": open again for that long, counted from now. Anything else: ignored.
  register("LC", function(d, sender, channel)
    local item = sameSession(d)
    if not item or sender ~= Session.current.owner then return end
    if sender ~= HSQ.Members.me and not GROUP_CHANNEL[channel or ""] then return end
    if item.awarded then return end
    if d.secs == nil then
      if item.closed then return end
      close(item, "skip")
    else
      local secs = Session.ValidSecs(d.secs)
      if not secs then return end
      arm(item, secs)
      Session:Watch()
    end
    HSQ:Fire("LOOT_SESSION_CHANGED")
  end)
  -- The countdown of raid loot: rolls count until it is over. From the owner
  -- only, on the group's channel.
  register("LN", function(d, sender, channel)
    local item = sameSession(d)
    if not item or sender ~= Session.current.owner or item.awarded then return end
    if sender ~= HSQ.Members.me and not GROUP_CHANNEL[channel or ""] then return end
    local secs = d.secs
    if Util.IsSecret(secs) or type(secs) ~= "number" or secs ~= math.floor(secs) or secs < 1 or secs > 30 then return end
    arm(item, secs)
    item.ending = true
    Session:Watch()
    HSQ:Fire("LOOT_SESSION_CHANGED")
  end)
  -- Called off: the item is gone from the session.
  register("LY", function(d, sender, channel)
    local item = sameSession(d)
    if not item or sender ~= Session.current.owner or item.awarded then return end
    if sender ~= HSQ.Members.me and not GROUP_CHANNEL[channel or ""] then return end
    Session.current.items[d.i] = nil
    HSQ:Fire("LOOT_SESSION_CHANGED")
  end)
  HSQ.Comm:Register("LZ", function(d, sender)
    local s = Session.current
    if not s or type(d) ~= "table" or d.sid ~= s.id or sender ~= s.owner then return end
    Session.current = nil
    HSQ:Fire("LOOT_SESSION_CHANGED")
  end)
  register("LW", function(d, sender, channel)
    local item = sameSession(d)
    if not item or sender ~= Session.current.owner then return end
    -- (mine is delivered locally; from the owner, on the group's channel only)
    if sender ~= HSQ.Members.me and not GROUP_CHANNEL[channel or ""] then return end
    local to = short(d.to, Util.NAME_MAX)
    if not to or to == "" then return end
    if sender ~= HSQ.Members.me and not item.awarded and not Session.current.practice then HSQ.LootLog:Told(d.sid, item, to, short(d.why, 400)) end
    item.awarded = item.awarded or { to = to, why = short(d.why, 400), price = tonumber(d.price) }
    -- the sealed bids, now open
    if sender ~= HSQ.Members.me and type(d.bids) == "table" then
      local n = 0
      for who, bid in pairs(d.bids) do
        n = n + 1
        if n > 100 then break end
        local b = tonumber(bid)
        if type(who) == "string" and #who <= Util.NAME_MAX and b and b == b and b >= 0 and b <= 1e6 then
          item.responses[who] = item.responses[who] or {}
          item.responses[who].bid = math.floor(b)
        end
      end
    end
    HSQ:Fire("LOOT_SESSION_CHANGED")
    -- (raid loot says it on the card, unless the pop-ups are off)
    if to == HSQ.Members.me and sender ~= HSQ.Members.me and HSQ.Notify and not (item.live and HSQ.Settings:Get("lootPopup")) then
      HSQ.Notify:Show({ title = L["You won loot!"], text = (item.link or "") .. "  " .. (short(d.why, 400) or ""), icon = item.desc and item.desc.icon })
    end
  end)
  HSQ:OnWoW("CHAT_MSG_WHISPER", function(text, sender) Session:OnWhisper(text, sender) end)
  HSQ:OnWoW("CHAT_MSG_SYSTEM", function(text) Session:OnSystemMessage(text) end)
  HSQ:OnWoW("LOOT_OPENED", function()
    if not Session:IsOwner() or Session.current.live or not Settings:Get("lootAutoAdd") then return end
    local minQ = Settings:Get("lootMinQuality")
    -- how many copies of each item the corpse holds
    local onCorpse, linkOf, order = {}, {}, {}
    for slot = 1, (GetNumLootItems and GetNumLootItems() or 0) do
      local okL, link = pcall(GetLootSlotLink, slot)
      local okI, _, _, _, _, quality = pcall(GetLootSlotInfo, slot)
      if okL and type(link) == "string" and not Util.IsSecret(link) and okI and type(quality) == "number"
        and not Util.IsSecret(quality) and quality >= minQ then
        local id = Items.IdFromLink(link)
        if id then
          if not onCorpse[id] then order[#order + 1] = id end
          onCorpse[id], linkOf[id] = (onCorpse[id] or 0) + 1, link
        end
      end
    end
    -- Session items that are still on a corpse: open ones, and awarded ones not
    -- handed over yet. Only the missing copies are added, so opening the corpse
    -- again never re-adds an item, and a second copy of the same item is added.
    for _, id in ipairs(order) do
      local have = 0
      for _, item in pairs(Session.current.items) do
        if item.id == id and not item.handed then have = have + 1 end
      end
      for _ = 1, onCorpse[id] - have do Session:AddItem(linkOf[id]) end
    end
  end)
  -- somebody in my group came back from a reload: the items that are up go out
  -- once more (whoever has them already takes no notice)
  local resend = Util.Throttle(function()
    local s = Session.current
    local channel = Session:Channel()
    if not (s and s.live and s.owner == HSQ.Members.me and channel and HSQ.Comm.enabled) then return end
    for _, item in pairs(s.items) do
      local council = item.style == "council"
      if item.up and not item.awarded and (council or not item.closed) then
        item.up.secs = item.due and Session.ValidSecs(math.max(Session.SECS_MIN, math.floor(item.due - GetTime()))) or nil
        if council then for k, v in pairs(HSQ.RaidLoot.CouncilFields(s)) do item.up[k] = v end end
        HSQ.Comm:Send("LS", item.up, channel, nil, "ALERT")
        -- (the rolls are over and the council still votes: nobody rolls again)
        if item.closed then HSQ.Comm:Send("LC", { sid = s.id, i = item.i }, channel, nil, "ALERT") end
        if council then HSQ.RaidLoot:ShareCouncil(item, true) end
      end
    end
  end, 8)
  HSQ:On("LOOT_ASKED", function() resend() end)
  -- keep my session across a reload
  HSQ:On("LOOT_SESSION_CHANGED", function() Session:Remember() end)
  -- the guild's records changed (a raid was paid, Warmarks corrected, another
  -- officer's award arrived): what I am deciding goes by the new numbers
  HSQ:On("LEDGER_CHANGED", function()
    Session.awardCache = nil
    if Session:IsOwner() then
      Session:RecomputeOpen()
      HSQ:Fire("LOOT_SESSION_CHANGED")
    end
  end)
  HSQ.DB:WhenGuildKnown(function()
    if not Session.current then Session:Restore() end
  end)
end

-- Loot history: newest first. In a guild, from the permanent records; otherwise this PC's log.
function Session:History(filter)
  local out = {}
  if HSQ.DB:GuildKey() then
    local list = Session.Awards()
    for i = #list, 1, -1 do
      local e = list[i]
      out[#out + 1] = { t = e.t, item = e.d.item, link = e.d.link, to = e.d.to, why = e.d.why, price = e.d.price, team = e.d.team, style = e.d.style }
    end
  else
    for _, x in ipairs(HSQ.DB.char.lootLog or {}) do out[#out + 1] = x end
  end
  if filter and filter ~= "" then
    local f, kept = filter:lower(), {}
    for _, x in ipairs(out) do
      if (x.to or ""):lower():find(f, 1, true) or (x.link or ""):lower():find(f, 1, true) then kept[#kept + 1] = x end
    end
    out = kept
  end
  return out
end
