-- Warmarks: the guild's raid points. Balances are always computed from the
-- ledger (awards, corrections, loot purchases), never stored, so every member's
-- addon arrives at exactly the same numbers.
--
-- The maths (docs/LOOT-DESIGN.md):
--   * Balanced prices. Over a raid night, what the raid earns should equal what
--     its loot costs. The price level ("price base") is worked out from the
--     team's own last raids and confirmed by an officer.
--   * A daily fade: the weekly percentage is taken a little each day, so no raid
--     night is worth more than another.
--   * Settings only apply forward: a new fade, cap or price level counts from
--     the moment it is saved. Nobody's past is recalculated.
local _, HSQ = ...
local Warmarks = HSQ:NewModule("Warmarks")
local Ledger, Util = HSQ.Ledger, HSQ.Util

Warmarks.PRESETS = { "sr_wm", "fixed", "ratio", "bid" }
Warmarks.PRESET_LABEL = {
  sr_wm = "Soft reserve + Warmarks",
  fixed = "Fixed price",
  ratio = "Earn/spend ratio (EPGP-style)",
  bid = "Sealed bidding (DKP-style)",
}

-- GM-editable defaults. nil means "worked out for you" (see Config).
Warmarks.DEFAULTS = {
  preset = "sr_wm",
  onTime = 10, boss = 5, stay = 5, benchSame = true,
  decay = 0.10,          -- 10% a week, taken a little each day
  minRaids = 3,          -- raids attended before Warmarks give priority
  cap = nil,             -- optional balance cap
  priceBase = nil,       -- price level; nil = the starting level, until one is confirmed
  ref = 66,
  ratioBase = nil,       -- earn/spend ratio: priority = earned / (spent + base); nil = two raids' worth
  zeroSum = nil,         -- bidding: the winner's payment is shared by the raid; nil = on for bidding only
  minBidShare = 0.5,     -- bidding: the lowest bid allowed, as a share of the item's price
  autoBalance = false,   -- confirm a new price level by itself when a raid is paid
  onePerNight = false,   -- one main-spec Warmarks item per raider a night, unless nobody else wants it
  osShare = 0,           -- off-spec wins cost this share of the price (0 = free)
  plusPeriod = "raid",   -- +1 rolls count wins per "raid", "week" or "season"
  seasonStart = nil,     -- when the current season began (for plusPeriod = "season")
}

Warmarks.ASSUMED_BOSSES = 8 -- bosses in a raid, until the team has raids of its own to go by
Warmarks.LOOT_PER_RAIDER = 0.85 -- price weight of loot one raider buys per raid, on average (starting level only)
Warmarks.WINDOW = 4         -- raids looked at when working out the price level
Warmarks.MIN_ITEMS = 8      -- bought items needed in that window before a level is suggested

-- Days and weeks start at 15:00 UTC (the weekly reset is Tuesday at that hour).
local DAY, WEEK, WEEK_EPOCH = 24 * 3600, 7 * 24 * 3600, 1704207600
local function weekOf(t) return math.floor((t - WEEK_EPOCH) / WEEK) end
local function dayOf(t) return math.floor((t - WEEK_EPOCH) / DAY) end
Warmarks.WeekOf, Warmarks.DayOf = weekOf, dayOf

-- Settings records are read by every client's maths, so every field is
-- checked here: the right kind of value, inside a sane range. A record that
-- fails does not count (the settings before it stay in force).
local function num(v, lo, hi) return type(v) == "number" and v == v and v >= lo and v <= hi end
local function opt(v, check, ...) return v == nil or check(v, ...) end
local function flag(v) return type(v) == "boolean" end
local PRESET_OK = { sr_wm = true, fixed = true, ratio = true, bid = true }
local PERIOD_OK = { raid = true, week = true, season = true }
Warmarks.MAX_PRICE_BASE = 100000

function Warmarks.ValidConfig(d)
  if type(d) ~= "table" or type(d.team) ~= "string" or #d.team > 40 then return false end
  if d.preset ~= nil and not PRESET_OK[d.preset] then return false end
  if d.plusPeriod ~= nil and not PERIOD_OK[d.plusPeriod] then return false end
  if not (opt(d.onTime, num, 0, 10000) and opt(d.boss, num, 0, 10000) and opt(d.stay, num, 0, 10000)
    and opt(d.minRaids, num, 0, 1000) and opt(d.ref, num, 1, 10000)
    and opt(d.minBidShare, num, 0, 10) and opt(d.osShare, num, 0, 1) and opt(d.seasonStart, num, 0, 1e11)) then return false end
  -- the fade is a share of the balance a week: 0 up to (not including) all of it
  if d.decay ~= nil and not (num(d.decay, 0, 1) and d.decay < 1) then return false end
  if not (opt(d.cap, num, 0, 1e6) and opt(d.priceBase, num, 1, Warmarks.MAX_PRICE_BASE) and opt(d.ratioBase, num, 1, 1e6)) then return false end
  if not (opt(d.benchSame, flag) and opt(d.zeroSum, flag) and opt(d.autoBalance, flag) and opt(d.onePerNight, flag)) then return false end
  if d.slotWeights ~= nil then
    if type(d.slotWeights) ~= "table" then return false end
    for slot, w in pairs(d.slotWeights) do
      if type(slot) ~= "string" or #slot > 40 or not num(w, 0, 100) then return false end
    end
  end
  if d.itemPrices ~= nil then
    if type(d.itemPrices) ~= "table" then return false end
    for id, price in pairs(d.itemPrices) do
      if type(id) ~= "number" or not num(price, 0, 1e6) then return false end
    end
  end
  return true
end

Ledger:RegisterKind("wmcfg", {
  right = "points.edit",
  validate = Warmarks.ValidConfig,
})
Ledger:RegisterKind("wm", {
  right = "points.edit",
  validate = function(d)
    if type(d) ~= "table" or type(d.team) ~= "string" or #d.team > 40 or type(d.d) ~= "table" then return false end
    if d.raid ~= nil and (type(d.raid) ~= "string" or #d.raid > 40) then return false end
    if d.why ~= nil and (type(d.why) ~= "string" or #d.why > 300) then return false end
    local count = 0
    for name, amount in pairs(d.d) do
      count = count + 1
      if count > 200 or type(name) ~= "string" or name == "" or #name > Util.NAME_MAX
        or type(amount) ~= "number" or amount ~= amount or math.abs(amount) > 100000 then return false end
    end
    return true
  end,
})

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
-- What one raider earns in a full raid of the assumed length.
function Warmarks.RaidEarnings(cfg)
  return (cfg.onTime or 0) + (cfg.stay or 0) + Warmarks.ASSUMED_BOSSES * (cfg.boss or 0)
end

-- The starting price level, before the team has raids to measure: a raider's
-- earnings for one raid, divided by the loot one raider buys in a raid.
function Warmarks.StartBase(cfg)
  local base = Warmarks.RaidEarnings(cfg) / Warmarks.LOOT_PER_RAIDER
  return math.max(1, math.floor(base / 5 + 0.5) * 5)
end

-- The team's paid raids, oldest first: { e = the payout record, raid = id }.
-- A raid paid twice counts once (the earliest payout).
local function payouts(team)
  local out, seen = {}, {}
  for _, e in ipairs(Ledger:Entries("wm")) do
    local id = e.d.raid
    if id ~= nil and not seen[id] then
      seen[id] = true
      if e.d.team == team then out[#out + 1] = e end
    end
  end
  return out
end

-- What a raider really earns per raid in this team (from its last paid raids).
function Warmarks:PerRaid(team, cfg)
  local list = payouts(team)
  local total, people = 0, 0
  for i = math.max(1, #list - Warmarks.WINDOW + 1), #list do
    for _, amount in pairs(list[i].d.d) do
      if amount > 0 then total, people = total + amount, people + 1 end
    end
  end
  if people > 0 then return total / people end
  return Warmarks.RaidEarnings(cfg or Warmarks.DEFAULTS)
end

function Warmarks:Config(team)
  if self.cfgVersion ~= Ledger.version then self.cfgCache, self.cfgVersion = {}, Ledger.version end
  local cached = self.cfgCache[team]
  if not cached then
    local e = Ledger:Latest("wmcfg", "team")[team]
    cached = Util.DeepCopy(Warmarks.DEFAULTS)
    if e then for k, v in pairs(e.d) do if k ~= "team" then cached[k] = v end end end
    -- the values that are worked out when nobody set them
    cached.priceAuto = cached.priceBase == nil or nil
    cached.priceBase = cached.priceBase or Warmarks.StartBase(cached)
    cached.ratioAuto = cached.ratioBase == nil or nil
    cached.ratioBase = cached.ratioBase or math.max(1, math.floor(2 * self:PerRaid(team, cached) + 0.5))
    cached.zeroAuto = cached.zeroSum == nil or nil
    if cached.zeroSum == nil then cached.zeroSum = cached.preset == "bid" end
    self.cfgCache[team] = cached
  end
  return Util.DeepCopy(cached)
end

function Warmarks:SaveConfig(team, cfg)
  local data = Util.DeepCopy(cfg)
  data.team = team
  -- worked-out values stay worked out, unless they were set on purpose
  if data.priceAuto then data.priceBase = nil end
  if data.ratioAuto then data.ratioBase = nil end
  if data.zeroAuto then data.zeroSum = nil end
  data.priceAuto, data.ratioAuto, data.zeroAuto = nil, nil, nil
  return Ledger:Add("wmcfg", data)
end

---------------------------------------------------------------------------
-- Folding history into standings (pure: tested offline).
--   events: list of
--     { t, wm = {name = amount} }                              points given or taken
--     { t, award = { to, price, share = {names} } }            an item bought
--     { t, set = { decay, cap, zeroSum } }                     settings changed from here on
--   cfg: the settings in force before the first "set" event (decay, cap,
--        zeroSum), plus ratioBase for the priority number.
-- Returns name -> { bal, ep, gp, pr }
---------------------------------------------------------------------------
function Warmarks.Fold(events, cfg, now)
  for i, ev in ipairs(events) do ev.i = i end
  table.sort(events, function(a, b)
    if a.t ~= b.t then return a.t < b.t end
    return a.i < b.i
  end)
  local s, day = {}, nil
  local active = { decay = cfg.decay, cap = cfg.cap, zeroSum = cfg.zeroSum }
  local function row(name)
    local r = s[name]
    if not r then r = { bal = 0, ep = 0, gp = 0 }; s[name] = r end
    return r
  end
  -- the weekly fade, taken day by day
  local function fadeTo(d)
    if day and d > day then
      local keep = 1 - (active.decay or 0)
      if keep < 1 then
        local f = keep ^ ((d - day) / 7)
        for _, r in pairs(s) do r.bal, r.ep, r.gp = r.bal * f, r.ep * f, r.gp * f end
      end
    end
    if not day or d > day then day = d end
  end
  for _, ev in ipairs(events) do
    fadeTo(dayOf(ev.t))
    if ev.set then
      active = { decay = ev.set.decay, cap = ev.set.cap, zeroSum = ev.set.zeroSum }
    elseif ev.wm then
      for name, amount in pairs(ev.wm) do
        local r = row(name)
        r.bal = r.bal + amount
        if amount > 0 then r.ep = r.ep + amount else r.gp = r.gp - amount end
        if active.cap and r.bal > active.cap then r.bal = active.cap end
      end
    elseif ev.award and ev.award.price and ev.award.price > 0 then
      local r = row(ev.award.to)
      r.bal = r.bal - ev.award.price
      r.gp = r.gp + ev.award.price
      local share = ev.award.share
      if active.zeroSum and type(share) == "table" and #share > 0 then
        local each = ev.award.price / #share
        for _, name in ipairs(share) do
          local x = row(name)
          x.bal = x.bal + each
          x.ep = x.ep + each
          if active.cap and x.bal > active.cap then x.bal = active.cap end
        end
      end
    end
  end
  fadeTo(dayOf(now or (events[#events] and events[#events].t) or 0))
  for _, r in pairs(s) do
    r.bal = Util.Round(r.bal, 1)
    r.pr = r.ep / (r.gp + (cfg.ratioBase or 100))
  end
  return s
end

-- Current standings for a team (cached until the ledger changes).
function Warmarks:Standings(team)
  if self.cacheVersion ~= Ledger.version then self.cache, self.cacheVersion = {}, Ledger.version end
  if self.cache[team] then return self.cache[team] end
  local events = {}
  local main = function(n) return HSQ.Alts and HSQ.Alts:MainOf(n) or n end
  -- a raid is paid once: if two officers paid the same raid, only the earliest counts
  -- (entries come oldest first, in the same order on every client)
  local paidRaid = {}
  for _, e in ipairs(Ledger:Entries("wm")) do
    local first = true
    if e.d.raid ~= nil then
      first = paidRaid[e.d.raid] == nil
      if first then paidRaid[e.d.raid] = e end
    end
    if e.d.team == team and first then
      local d = {}
      for n, v in pairs(e.d.d) do d[main(n)] = (d[main(n)] or 0) + v end
      events[#events + 1] = { t = e.t, wm = d }
    end
  end
  for _, e in ipairs(HSQ.Session.Awards()) do
    if e.d.team == team and (e.d.price or 0) > 0 then
      local share
      if type(e.d.share) == "table" then share = {}; for _, n in ipairs(e.d.share) do share[#share + 1] = main(n) end end
      events[#events + 1] = { t = e.t, award = { to = main(e.d.to), price = e.d.price, share = share } }
    end
  end
  -- settings apply from the moment they were saved; before the first save, the defaults
  local cfg = self:Config(team)
  local start = { decay = Warmarks.DEFAULTS.decay, cap = nil, zeroSum = false, ratioBase = cfg.ratioBase }
  local changed = false
  for _, e in ipairs(Ledger:Entries("wmcfg")) do
    if e.d.team == team then
      changed = true
      local zeroSum = e.d.zeroSum
      if zeroSum == nil then zeroSum = (e.d.preset or Warmarks.DEFAULTS.preset) == "bid" end
      local decay = e.d.decay
      if type(decay) ~= "number" or decay < 0 or decay >= 1 then decay = Warmarks.DEFAULTS.decay end
      events[#events + 1] = { t = e.t, set = { decay = decay, cap = type(e.d.cap) == "number" and e.d.cap or nil, zeroSum = zeroSum } }
    end
  end
  local result = Warmarks.Fold(events, changed and start or cfg, Util.Now())
  self.cache[team] = result
  return result
end

function Warmarks:Balance(team, name)
  local r = self:Standings(team)[HSQ.Alts and HSQ.Alts:MainOf(name) or name]
  return r and r.bal or 0
end

-- Where a player stands in the team: place (1 = first in line) and how many are ranked.
function Warmarks:Place(team, name)
  local cfg = self:Config(team)
  local key = cfg.preset == "ratio" and "pr" or "bal"
  local standings = self:Standings(team)
  local mine = standings[HSQ.Alts and HSQ.Alts:MainOf(name) or name]
  local count, ahead = 0, 0
  for _, r in pairs(standings) do
    count = count + 1
    if mine and r[key] > mine[key] then ahead = ahead + 1 end
  end
  return mine and (ahead + 1) or nil, count
end

---------------------------------------------------------------------------
-- Balanced prices
---------------------------------------------------------------------------
-- Work out the price level from the team's last raids:
--   Warmarks the raid earned / price weight of the items bought with Warmarks.
-- Returns { current, starting, raids, items, earned, ready, base, change }.
function Warmarks:SuggestBase(team)
  local cfg = self:Config(team)
  local out = { current = cfg.priceBase, starting = cfg.priceAuto and true or false, raids = 0, items = 0, earned = 0 }
  local list = payouts(team)
  local window = {}
  for i = math.max(1, #list - Warmarks.WINDOW + 1), #list do
    window[list[i].d.raid] = true
    out.raids = out.raids + 1
    for _, amount in pairs(list[i].d.d) do if amount > 0 then out.earned = out.earned + amount end end
  end
  local weight = 0
  for _, e in ipairs(HSQ.Session.Awards()) do
    if e.d.team == team and e.d.raid ~= nil and window[e.d.raid] and e.d.style == "wm" and (e.d.price or 0) > 0 then
      local w = e.d.w
      if type(w) ~= "number" or w <= 0 then w = e.d.price / cfg.priceBase end -- older records
      weight = weight + w
      out.items = out.items + 1
    end
  end
  if out.raids >= 2 and out.items >= Warmarks.MIN_ITEMS and weight > 0 then
    out.base = math.max(1, math.min(Warmarks.MAX_PRICE_BASE, math.floor(out.earned / weight + 0.5)))
    out.change = out.base / cfg.priceBase
    out.ready = true
  end
  return out
end

-- Confirm the suggested price level (an officer's click, or by itself when the
-- team is set to automatic). Prices change from now on; past awards keep theirs.
function Warmarks:Rebalance(team)
  local s = self:SuggestBase(team)
  if not s.ready then return nil, "not enough raids yet" end
  local cfg = self:Config(team)
  cfg.priceBase, cfg.priceAuto = s.base, nil
  return self:SaveConfig(team, cfg)
end

---------------------------------------------------------------------------
-- Giving and taking
---------------------------------------------------------------------------
-- Give (or take, with negative amounts) Warmarks: deltas = { name = amount }.
function Warmarks:Award(team, deltas, why, raidId)
  local e, err = Ledger:Add("wm", { team = team, d = deltas, why = why, raid = raidId })
  if e and raidId ~= nil then
    -- a raid was paid: the price level may want adjusting
    local s = self:SuggestBase(team)
    if s.ready and math.abs(s.change - 1) > 0.1 then
      if self:Config(team).autoBalance then self:Rebalance(team)
      else HSQ:Fire("WARMARKS_PRICE_SUGGESTED", team, s) end
    end
  end
  return e, err
end

function Warmarks:Adjust(team, name, amount, why)
  return self:Award(team, { [name] = amount }, why)
end

-- Has this player attended enough raids for Warmarks to give priority?
function Warmarks:Eligible(team, name)
  local att = HSQ.Raids:Attendance(team, 50)[HSQ.Alts and HSQ.Alts:MainOf(name) or name]
  return (att and (att.attended + att.benched) or 0) >= (self:Config(team).minRaids or 0)
end

function Warmarks:OnEnable()
  HSQ:On("LEDGER_CHANGED", function() Warmarks.cache, Warmarks.cacheVersion = nil, nil end)
end
