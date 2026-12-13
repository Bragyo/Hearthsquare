-- Crowns: guild points earned by helping the guild, spent in the guild store.
-- Balances are computed from records: raid nights, Loot Atlas finds and first
-- steps (worked out from the guild's own records, nobody hands those out),
-- officers' awards and payouts, minus store orders and money set aside for
-- open contracts and crafting orders (escrow).
local _, HSQ = ...
local Crowns = HSQ:NewModule("Crowns")
local Ledger, Util, L = HSQ.Ledger, HSQ.Util, HSQ.L

Crowns.DEFAULTS = {
  perGold = 0.1,                 -- 1 Crown per 10 gold deposited
  dayCap = 50, weekCap = 200,    -- deposit Crowns caps per player
  contract = { dungeon = 15, quest = 10, attune = 20, other = 10 },
  craft = 5,
  pairLimit = 3,                 -- the same two players rewarding each other per week
  target = 50,                   -- "an active member earns about this much a week" (price helper)
  -- Crowns nobody hands out: a raid night attended (so many raids a week), a
  -- drop recorded first for the Loot Atlas (so many a week), each first step.
  -- 0 switches a source off.
  auto = { raid = 10, raidCap = 3, find = 1, findCap = 10, step = 5 },
}
-- The most each automatic number may be, whatever a record says.
local AUTO_MAX = { raid = 1000, raidCap = 21, find = 100, findCap = 500, step = 1000 }
Crowns.AUTO_ORDER = { "raid", "raidCap", "find", "findCap", "step" }

-- What an officer can reward by hand. The amount is the guild's (v is what a
-- new guild starts with; the Guild Master changes it), never typed: the record
-- names the activity and every client takes the Crowns from the list itself.
Crowns.ACTS = {
  { key = "event", label = "Event attended", help = "Took part in a guild event that is not a raid night.", v = 5 },
  { key = "host", label = "Hosting an event", help = "Planned and ran an event for the guild.", v = 15 },
  { key = "lead", label = "Leading a group", help = "Led a raid or a dungeon run for guildmates.", v = 10 },
  { key = "mentor", label = "Mentoring", help = "Taught a newer member their class, a fight or the game.", v = 5 },
  { key = "help", label = "Helping the guild", help = "Any other help worth a thank-you.", v = 10 },
  { key = "donate", label = "Donating materials", help = "Gave materials or consumables to the guild bank.", v = 10 },
  { key = "recruit", label = "Recruiting a member", help = "Brought in a member who stayed.", v = 25 },
  { key = "guide", label = "Writing a guide", help = "Wrote a guide or a plan the guild uses.", v = 15 },
  { key = "contest", label = "Winning a contest", help = "Won a contest the guild held.", v = 20 },
}
Crowns.ACT_LABEL = {}
Crowns.DEFAULTS.acts = {}
for _, a in ipairs(Crowns.ACTS) do Crowns.ACT_LABEL[a.key] = a.label; Crowns.DEFAULTS.acts[a.key] = a.v end
Crowns.DEFAULTS.actWeek = 5 -- how often a week one activity pays the same member (0 = no limit)
Crowns.ACT_WEEK_BEFORE = 3  -- what that number was before version 1.1.0 (see Crowns.V109_FROM)
-- The most a guild's own numbers may be, whatever a record says.
Crowns.RULE_MAX, Crowns.ACT_WEEK_MAX, Crowns.CAP_MAX = 1000, 50, 100000

-- From this moment (6 December 2026, 00:00 UTC) a record's own numbers no
-- longer decide what it pays: awards by hand pay what the list says, a job
-- pays its helpers the guild's amount, deposits stay under the caps, and a
-- free amount counts only from the Guild Master. Older records stay as they are.
Crowns.SET_FROM = 1796515200

-- Version 1.1.0: five rules, one start. (The name V109, here and in the tests,
-- is from the plan: the batch was planned as 1.0.9, and the emergency fix of
-- 2026-12-11 took that number.) For records dated from this moment on:
--   1. the deposit caps and the store's limit per person are one per player:
--      a main and its alts count together, as the guild's link records stood
--      when the record was written (see linkTimeline)
--   2. a bounty nobody took is free again 30 days after the job was posted
--      (BOUNTY_LIFE); a job its poster confirmed never lapses, but an officer
--      can decline it (the record "jobdecline", Economy/Contracts.lua)
--   3. a bounty is at most as much again as the guild pays for that kind
--   4. one activity pays at most ACT_MAX, and awards by hand give one member
--      at most HAND_WEEK_MAX a week, whatever the guild's numbers say (a
--      settings record with larger numbers stays valid: they count as capped)
--   5. a guild that never set how often a week one activity pays gets
--      DEFAULTS.actWeek (5); before, it was ACT_WEEK_BEFORE (3). A 3 in a
--      settings record written before this moment counts as never set: older
--      versions wrote the number along with every change, so nobody can tell
--      that 3 from a chosen one (the user's answer of 2026-12-12: a 3 becomes 5). Any
--      other number stays, and so does a 3 set from this moment on.
-- Records dated before it count exactly as they did, so older versions and
-- this one agree on them. Everything a rule needs comes from the guild's
-- records and the time each record carries, never from this computer.
-- 16 December 2026, 00:00 UTC: three days after the release of 1.1.0, so that
-- most members have the version when the rules start (the owner's word of
-- 2026-12-12). (Read as Crowns.V109_FROM wherever it is used, never copied.)
Crowns.V109_FROM = 1797379200
Crowns.ACT_MAX = 50
Crowns.HAND_WEEK_MAX = 100
Crowns.BOUNTY_LIFE = 30 * 86400

-- Do the rules of 1.1.0 hold at time t (now, when not given)?
function Crowns.NewRules(t)
  return (t or Util.Now()) >= Crowns.V109_FROM
end

-- Raid nights and Atlas finds recorded before this moment earn nothing, so
-- switching automatic earning on does not pay out a guild's whole history in
-- one go (30 November 2026, 00:00 UTC). First steps are paid whenever they
-- were taken: there are three of them, once each.
Crowns.AUTO_FROM = 1795996800

-- Every way to earn, in the order the pages list them.
Crowns.SOURCES = { "raid", "find", "step", "deposit", "contract", "craft", "award" }
Crowns.STEPS = { "privacy", "alt", "signup" }

-- What every activity pays is the Guild Master's alone to change.
Ledger:RegisterKind("crowncfg", { right = "rights.edit", validate = function(d) return type(d) == "table" end })
Ledger:RegisterKind("crown", {
  right = "store.manage",
  validate = function(d)
    if type(d) ~= "table" or type(d.d) ~= "table" then return false end
    for n, v in pairs(d.d) do if type(n) ~= "string" or type(v) ~= "number" or v ~= v or math.abs(v) > 100000 then return false end end
    if d.act ~= nil and not (type(d.act) == "string" and #d.act <= 16) then return false end
    return true
  end,
})
-- A correction: a free amount, up or down. It is a kind of its own with the
-- Guild Master's right, so the ledger decides once whether it counts and
-- keeps that decision. (Asking "is its author the Guild Master?" each time
-- the book is built would undo every correction on the day the guild gets a
-- new Guild Master.)
Ledger:RegisterKind("crownfix", {
  right = "rights.edit",
  validate = function(d)
    if type(d) ~= "table" or type(d.d) ~= "table" or next(d.d) == nil then return false end
    for n, v in pairs(d.d) do
      if type(n) ~= "string" or type(v) ~= "number" or v ~= v or math.abs(v) > 100000 or v ~= math.floor(v) then return false end
    end
    return d.why == nil or (type(d.why) == "string" and #d.why <= 60)
  end,
})
Ledger:RegisterKind("storeitem", {
  right = "store.manage",
  validate = function(d)
    if type(d) ~= "table" or type(d.id) ~= "string" then return false end
    if d.deleted then return true end
    return type(d.name) == "string" and #d.name <= 60 and type(d.price) == "number" and d.price >= 0
      and (d.kind == "goods" or d.kind == "gold" or d.kind == "cosmetic" or d.kind == "custom")
  end,
})
Ledger:RegisterKind("order", {
  right = "self",
  validate = function(d, author)
    return type(d) == "table" and d.name == author and type(d.id) == "string" and #d.id <= 40 and type(d.item) == "string"
      and type(d.qty) == "number" and d.qty >= 1 and d.qty <= 100 and d.qty == math.floor(d.qty)
      and type(d.price) == "number" and d.price >= 0
  end,
})
Ledger:RegisterKind("orderdone", {
  right = "store.manage",
  validate = function(d) return type(d) == "table" and type(d.id) == "string" and (d.status == "filled" or d.status == "declined") end,
})

-- The automatic numbers a config record carries: whole numbers within bounds,
-- the default for anything missing or malformed. (A record is only checked to
-- be a table when it arrives, so nothing in it is taken on trust.)
-- Two readings of the same record: as it counted before version 1.1.0, and as
-- it counts from Crowns.V109_FROM on (what one activity pays is capped).
local AUTO_PAYS = { raid = true, find = true, step = true }
local function autoOf(d)
  local a = type(d) == "table" and type(d.auto) == "table" and d.auto or nil
  local before, from = {}, {}
  for key, default in pairs(Crowns.DEFAULTS.auto) do
    local v = a and a[key]
    if type(v) ~= "number" or v ~= v or v < 0 then v = default end
    v = math.floor(math.min(v, AUTO_MAX[key]))
    before[key] = v
    from[key] = AUTO_PAYS[key] and math.min(v, Crowns.ACT_MAX) or v
  end
  return before, from
end

-- A guild's number as every client reads it: whole, not negative, under the ceiling.
local function amount(v, default, max)
  if type(v) ~= "number" or v ~= v or v < 0 then v = default end
  return math.floor(math.min(v, max or Crowns.RULE_MAX))
end

-- Did the Guild Master set how often a week one activity pays? Only then does
-- a settings record carry the number: without it the built-in number holds,
-- and that one changed with version 1.1.0.
local function weekSet(d)
  return type(d) == "table" and type(d.actWeek) == "number" and d.actWeek == d.actWeek and d.actWeek >= 0
end

-- Does a settings record written at time t carry a number that counts as the
-- Guild Master's own choice under the rules of 1.1.0? Not a 3 from before the
-- start (rule 5): it reads as 3 until the start and as never set from it on.
-- The number is taken as every client reads it (whole), and the time is the
-- record's own, so every client answers the same.
local function weekChosen(d, t)
  if not weekSet(d) then return false end
  local early = not (type(t) == "number" and t >= Crowns.V109_FROM)
  return not (early and math.floor(math.min(d.actWeek, Crowns.ACT_WEEK_MAX)) == Crowns.ACT_WEEK_BEFORE)
end

-- What jobs, awards by hand and deposits pay, from one settings record (nil =
-- a new guild) written at time t. Two readings, as for autoOf: before version
-- 1.1.0 and from it on.
local function rulesOf(d, t)
  d = type(d) == "table" and d or {}
  local D, top = Crowns.DEFAULTS, Crowns.ACT_MAX
  local before, from = { acts = {}, contract = {} }, { acts = {}, contract = {} }
  local acts = type(d.acts) == "table" and d.acts or {}
  for _, a in ipairs(Crowns.ACTS) do
    local v = amount(acts[a.key], a.v)
    before.acts[a.key], from.acts[a.key] = v, math.min(v, top)
  end
  before.actWeek = amount(d.actWeek, Crowns.ACT_WEEK_BEFORE, Crowns.ACT_WEEK_MAX)
  from.actWeek = amount(weekChosen(d, t) and d.actWeek or nil, D.actWeek, Crowns.ACT_WEEK_MAX)
  local c = type(d.contract) == "table" and d.contract or {}
  for cat, default in pairs(D.contract) do
    local v = amount(c[cat], default)
    before.contract[cat], from.contract[cat] = v, math.min(v, top)
  end
  local craft = amount(d.craft, D.craft)
  before.craft, from.craft = craft, math.min(craft, top)
  local dayCap, weekCap = amount(d.dayCap, D.dayCap, Crowns.CAP_MAX), amount(d.weekCap, D.weekCap, Crowns.CAP_MAX)
  before.dayCap, from.dayCap, before.weekCap, from.weekCap = dayCap, dayCap, weekCap, weekCap
  return before, from
end

-- The guild's numbers as they count for a record written now.
function Crowns:Config()
  local new = Crowns.NewRules()
  local cfg = Util.DeepCopy(Crowns.DEFAULTS)
  local list = Ledger:Entries("crowncfg")
  local e = list[#list]
  if e then for k, v in pairs(e.d) do cfg[k] = v end end
  local autoBefore, autoFrom = autoOf(e and e.d)
  cfg.auto = new and autoFrom or autoBefore
  local before, from = rulesOf(e and e.d, e and e.t)
  local r = new and from or before
  cfg.acts, cfg.actWeek, cfg.contract, cfg.craft, cfg.dayCap, cfg.weekCap = r.acts, r.actWeek, r.contract, r.craft, r.dayCap, r.weekCap
  if type(cfg.perGold) ~= "number" or cfg.perGold ~= cfg.perGold or cfg.perGold < 0 or cfg.perGold > 100 then cfg.perGold = Crowns.DEFAULTS.perGold end
  return cfg
end

-- setWeek: the Guild Master is setting how often a week one activity pays.
-- Otherwise that number is only written when the record in force carries it
-- as a choice (weekChosen; or the caller changed it): a guild that never set
-- it follows the built-in number, also across the start of version 1.1.0, and
-- a 3 that an older version wrote along is not carried on.
function Crowns:SaveConfig(cfg, setWeek)
  if type(cfg) == "table" and cfg.actWeek ~= nil and not setWeek then
    local list = Ledger:Entries("crowncfg")
    local last = list[#list]
    if not weekChosen(last and last.d, last and last.t) and cfg.actWeek == self:Config().actWeek then
      local copy = {}
      for k, v in pairs(cfg) do copy[k] = v end
      copy.actWeek = nil
      cfg = copy
    end
  end
  return Ledger:Add("crowncfg", cfg)
end

-- "1 Crown", "12 Crowns".
function Crowns.Text(n)
  return Util.Plural(n, L["1 Crown"], L["%d Crowns"])
end

-- Weeks run from Monday, 00:00 UTC, the same on every member's computer
-- (1 January 1970 was a Thursday).
local WEEK, WEEK_SHIFT = 7 * 86400, 3 * 86400
function Crowns.WeekOf(t) return math.floor((t + WEEK_SHIFT) / WEEK) end
function Crowns.WeekStart(t) return Crowns.WeekOf(t) * WEEK - WEEK_SHIFT end

---------------------------------------------------------------------------
-- Cosmetics: what the store can sell that is yours the moment you buy it
---------------------------------------------------------------------------
-- A page frame, a mark (a small icon beside your name) or a line (shown under
-- your name on your page). Only art the game already has.
local ICONS = "Interface\\Icons\\"
Crowns.COSMETICS = {
  { key = "frame:gold", kind = "frame", label = "Gold page frame" },
  { key = "frame:guild", kind = "frame", label = "Guild colors page frame" },
  { key = "mark:star", kind = "mark", label = "Star", icon = ICONS .. "Spell_Nature_StarFall" },
  { key = "mark:crown", kind = "mark", label = "Crown", icon = ICONS .. "INV_Crown_01" },
  { key = "mark:shield", kind = "mark", label = "Shield", icon = ICONS .. "INV_Shield_05" },
  { key = "mark:sword", kind = "mark", label = "Sword", icon = ICONS .. "INV_Sword_04" },
  { key = "mark:hammer", kind = "mark", label = "Hammer", icon = ICONS .. "INV_Hammer_05" },
  { key = "mark:tankard", kind = "mark", label = "Tankard", icon = ICONS .. "INV_Drink_04" },
  { key = "mark:key", kind = "mark", label = "Key", icon = ICONS .. "INV_Misc_Key_03" },
  { key = "mark:lantern", kind = "mark", label = "Lantern", icon = ICONS .. "INV_Misc_Lantern_01" },
  { key = "line:keeper", kind = "line", label = "Keeper of the Vault" },
  { key = "line:tavern", kind = "line", label = "Friend of the Tavern" },
  { key = "line:gate", kind = "line", label = "First Through the Gate" },
  { key = "line:square", kind = "line", label = "Heart of the Town Square" },
  { key = "line:watch", kind = "line", label = "Watcher on the Tower" },
  { key = "line:forge", kind = "line", label = "Hammer of the Forge" },
  { key = "line:hearth", kind = "line", label = "Keeper of the Hearth" },
  { key = "line:banner", kind = "line", label = "Bearer of the Banner" },
  { key = "line:road", kind = "line", label = "Always on the Road" },
  { key = "line:legend", kind = "line", label = "Legend in the Making" },
}
local COSMETIC = {}
for _, c in ipairs(Crowns.COSMETICS) do COSMETIC[c.key] = c end

-- The catalogue entry for a key ({ key, kind, label, icon }), or nil.
function Crowns.Cosmetic(key)
  return type(key) == "string" and COSMETIC[key] or nil
end

-- What a cosmetic is called in the store ("Mark: Star").
function Crowns.CosmeticName(key)
  local c = Crowns.Cosmetic(key)
  if not c then return tostring(key or "") end
  if c.kind == "mark" then return string.format(L["Mark: %s"], L[c.label]) end
  if c.kind == "line" then return string.format(L["Line: %s"], L[c.label]) end
  return L[c.label]
end

---------------------------------------------------------------------------
-- Store
---------------------------------------------------------------------------
Crowns.KIND_LABEL = {
  goods = "Bank goods",
  gold = "Gold",
  cosmetic = "Cosmetic",
  custom = "Custom reward",
}

function Crowns:StoreItems()
  local out = {}
  local sold = self:SoldCounts()
  for _, e in pairs(Ledger:Latest("storeitem", "id")) do
    if not e.d.deleted then
      local d = Util.DeepCopy(e.d)
      d.sold = sold[d.id] or 0
      d.left = d.stock and math.max(0, d.stock - d.sold) or nil
      out[#out + 1] = d
    end
  end
  table.sort(out, function(a, b) return a.price < b.price end)
  return out
end

function Crowns:SaveItem(item)
  item.id = item.id or Util.NewId("i")
  return Ledger:Add("storeitem", item)
end

function Crowns:DeleteItem(id) return Ledger:Add("storeitem", { id = id, deleted = true }) end

-- Orders with their status: waiting / filled / declined. Only orders the
-- guild's records back up are listed (see Crowns:Book), each at the store's price.
function Crowns:Orders()
  local out = {}
  for i, o in ipairs(self:Book().orders) do out[i] = o end
  table.sort(out, function(a, b) return a.t > b.t end)
  return out
end

function Crowns:SoldCounts()
  local out = {}
  for _, o in ipairs(self:Orders()) do if o.status ~= "declined" then out[o.item] = (out[o.item] or 0) + o.qty end end
  return out
end

local function mainOf(name)
  return HSQ.Alts and HSQ.Alts:MainOf(name) or name
end

-- Cosmetic unlocks: owned as soon as bought (no officer needed), and kept when
-- the store later stops selling it. Decided by the book, so only an order the
-- buyer could pay for counts. A main and its alts share what they bought.
function Crowns:Owns(name, key)
  if type(name) ~= "string" or type(key) ~= "string" then return false end
  local mine = self:Book().owned[mainOf(name)]
  return mine ~= nil and mine[key] == true
end

-- Is the guild's store selling this cosmetic right now?
function Crowns:Sells(key)
  return self:Book().listed[key] == true
end

-- May this member show this cosmetic? A page frame is free for everyone
-- until the guild's store sells it; marks and lines exist only as store
-- rewards. Either way, what a member bought is theirs.
function Crowns:CanUse(name, key)
  if type(key) ~= "string" then return false end
  if key:sub(1, 6) == "frame:" and not self:Sells(key) then return true end
  return self:Owns(name, key)
end

-- The catalogue entries of one kind ("mark", "line", "frame") a member may use.
function Crowns:Usable(name, kind)
  local out = {}
  for _, c in ipairs(Crowns.COSMETICS) do
    if c.kind == kind and self:CanUse(name, c.key) then out[#out + 1] = c end
  end
  return out
end

function Crowns:Buy(itemId, qty, note)
  qty = qty or 1
  local item
  for _, it in ipairs(self:StoreItems()) do if it.id == itemId then item = it end end
  if not item then return nil, L["That item isn't in the store."] end
  local me = HSQ.Members.me
  local price = item.price * qty
  if self:Available(me) < price then return nil, L["Not enough Crowns."] end
  if item.left and item.left < qty then return nil, L["Not enough left in stock."] end
  if item.limit then
    local mine = 0
    if Crowns.NewRules() then
      -- one limit per player: what my characters bought together, as the book counts it
      mine = self:Book().boughtBy[self:PlayerAt(me) .. "\1" .. itemId] or 0
    else
      for _, o in ipairs(self:Orders()) do if o.name == me and o.item == itemId and o.status ~= "declined" then mine = mine + o.qty end end
    end
    if mine + qty > item.limit then return nil, string.format(L["Limit: %d per person."], item.limit) end
  end
  return Ledger:Add("order", { id = Util.NewId("o"), name = me, item = itemId, qty = qty, price = price, note = note })
end

function Crowns:Resolve(orderId, filled)
  return Ledger:Add("orderdone", { id = orderId, status = filled and "filled" or "declined" })
end

---------------------------------------------------------------------------
-- Automatic earning
--
-- Worked out from records the guild already keeps and already checks, the
-- same way on every member's computer: only from what the records say and the
-- time each one carries, never from this computer's clock or its own data.
-- A tampered addon can therefore mint nothing: it would have to write a record
-- it has no right to, and every other addon throws that record away.
--   * a raid night: everyone in a raid's attendance checks (standby counts, as
--     it does for Warmarks), once per raid, so many raids per calendar week of
--     the raid's own start
--   * a Loot Atlas find: an item nobody recorded for that place before goes to
--     the author of the first record that lists it, so many per week
--   * first steps, once each: publishing privacy choices, linking a main and
--     an alt, signing up for an event
-- The numbers are those of the config record in force when the record was
-- written, so changing them never changes what anybody earned before.
---------------------------------------------------------------------------
-- Text somebody else wrote, safe to show: no colour or picture codes, one line, short.
local function clean(s, max)
  if type(s) ~= "string" then return nil end
  s = s:gsub("[|%c]", ""):sub(1, max or 60)
  return s ~= "" and s or nil
end

local function before(a, b)
  if a.t ~= b.t then return a.t < b.t end
  if a.c ~= b.c then return a.c < b.c end
  return a.s < b.s
end

-- at(t): the automatic numbers in force at time t (a change counts from its
-- own second on), read the way they count at that time: as before version
-- 1.1.0, or as from Crowns.V109_FROM on. Asked in rising order of time this is
-- one step each.
local function configTimeline(make)
  make = make or autoOf
  local list, made = Ledger:Entries("crowncfg"), {}
  local hint = 0
  return function(t)
    local i = hint
    while i > 0 and list[i].t > t do i = i - 1 end
    while list[i + 1] and list[i + 1].t <= t do i = i + 1 end
    hint = i
    local pair = made[i]
    if not pair then
      local old, new = make(i > 0 and list[i].d or nil, i > 0 and list[i].t or nil)
      pair = { old, new }
      made[i] = pair
    end
    return t >= Crowns.V109_FROM and pair[2] or pair[1]
  end
end

---------------------------------------------------------------------------
-- Who is whose alt, at the time of a record
--
-- The links are guild records like any other ("main", "alts", "altok": see
-- Guild/Alts.lua), so every client holds the same ones. The rules of version
-- 1.1.0 that count "per player" read them as they stood at the time of the
-- record being counted: a link made or undone later never changes what an
-- earlier deposit or order counted for.
-- The rules of a link are those of Alts:Map (both sides agree, or an officer
-- confirmed it; an officer's refusal undoes it; no chains, no rings), worked
-- out for one name at a time. tests/crowns_v109_spec.lua checks that the two
-- agree.
-- Returns playerAt(name, t): the main of that character at time t, or the
-- name itself. Asked in rising order of time this is one step each; a step
-- back in time starts over.
---------------------------------------------------------------------------
local function linkTimeline()
  local mains, lists, oks = Ledger:Entries("main"), Ledger:Entries("alts"), Ledger:Entries("altok")
  local declared, listed, confirmed, memo
  local im, il, io, reached
  local function reset()
    declared, listed, confirmed, memo = {}, {}, {}, {}
    im, il, io, reached = 0, 0, 0, -math.huge
  end
  reset()
  local function seek(t)
    if t < reached then reset() end
    local moved = false
    local e = mains[im + 1]
    while e and e.t <= t do
      im, moved = im + 1, true
      if e.t > reached then reached = e.t end
      declared[e.d.name] = e.d.main
      e = mains[im + 1]
    end
    e = lists[il + 1]
    while e and e.t <= t do
      il, moved = il + 1, true
      if e.t > reached then reached = e.t end
      local set = {}
      for _, a in ipairs(e.d.alts) do set[a] = true end
      listed[e.d.name] = set
      e = lists[il + 1]
    end
    e = oks[io + 1]
    while e and e.t <= t do
      io, moved = io + 1, true
      if e.t > reached then reached = e.t end
      confirmed[e.d.alt] = e.d.main or false
      e = oks[io + 1]
    end
    if moved then memo = {} end
  end
  -- the main a character is linked to directly
  local function direct(alt)
    local main, ok = declared[alt], confirmed[alt]
    local to
    if main and main ~= alt and ((listed[main] and listed[main][alt]) or ok == main) then to = main end
    if ok and ok ~= alt then to = ok elseif ok == false then to = nil end
    return to
  end
  local function top(alt)
    local main = direct(alt)
    if not main then return alt end
    local at, steps = main, 0
    local up = direct(at)
    while up and steps < 8 do
      at, steps = up, steps + 1
      up = direct(at)
    end
    if up or at == alt then return alt end -- a ring of characters naming each other: no link
    -- a main that is somebody's alt in turn: only when that player agreed to this character as well
    if at ~= main and not ((listed[at] and listed[at][alt]) or confirmed[alt] == at) then return alt end
    return at
  end
  return function(name, t)
    seek(t)
    local m = memo[name]
    if m == nil then
      m = top(name)
      memo[name] = m
    end
    return m
  end
end

-- The player a character belonged to at time t (now, when not given): its
-- main as the guild's link records stood then, or the name itself.
function Crowns:PlayerAt(name, t)
  if type(name) ~= "string" then return name end
  if not self.links or self.linksVersion ~= Ledger.version then
    self.links, self.linksVersion = linkTimeline(), Ledger.version
  end
  return self.links(name, t or Util.Now())
end

-- Adds one event per record that earns somebody Crowns to `events`:
--   { e = record, t = its time, src, v = Crowns each, ref, names = { mains } }
-- Returns the weekly counts and the first steps taken (for the pages).
local function autoEvents(events, main, linked)
  local from = Crowns.AUTO_FROM or 0
  local at = configTimeline()
  local raidCount, findCount = {}, {}
  local steps = { privacy = {}, alt = {}, signup = {} }

  -- raid nights
  local raids = {}
  for _, e in ipairs(Ledger:Entries("raid")) do
    local d = e.d
    -- the first start record is the raid (as in Raids:Index)
    if d.act == "start" and not raids[d.id] then raids[d.id] = { t = e.t, zone = clean(d.zone, 40), seen = {} } end
  end
  for _, e in ipairs(Ledger:Entries("att")) do
    local d = e.d
    local raid = raids[d.raid]
    if raid and e.t >= from then
      local a = at(e.t)
      local week, ev = nil, nil
      for pass = 1, 2 do
        local list = pass == 1 and d.names or d.bench
        if type(list) == "table" then
          for _, n in ipairs(list) do
            local m = #n <= 48 and main(n) or nil
            -- decided once, at the first check that lists them
            if m and not raid.seen[m] then
              raid.seen[m] = true
              if a.raid > 0 then
                week = week or Crowns.WeekOf(raid.t)
                local key = m .. "\1" .. week
                local had = raidCount[key] or 0
                if had < a.raidCap then
                  raidCount[key] = had + 1
                  if ev then ev.names[#ev.names + 1] = m
                  else
                    ev = { e = e, t = e.t, src = "raid", v = a.raid, ref = raid.zone, names = { m } }
                    events[#events + 1] = ev
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  -- Loot Atlas finds (every record marks what it lists as known, paid or not)
  local known = {}
  for _, e in ipairs(Ledger:Entries("drops")) do
    local d = e.d
    local zone = known[d.zone]
    if not zone then zone = {}; known[d.zone] = zone end
    local new = 0
    for _, id in ipairs(d.items) do
      if type(id) == "number" and not zone[id] then zone[id] = true; new = new + 1 end
    end
    if new > 0 and e.t >= from then
      local a = at(e.t)
      if a.find > 0 then
        local m = main(d.by)
        local key = m .. "\1" .. Crowns.WeekOf(e.t)
        local had = findCount[key] or 0
        local pay = math.min(new, a.findCap - had)
        if pay > 0 then
          findCount[key] = had + pay
          events[#events + 1] = { e = e, t = e.t, src = "find", v = pay * a.find, ref = clean(d.zone, 40), names = { m } }
        end
      end
    end
  end

  -- first steps: the earliest record of each kind, per main
  local function step(key, e, name)
    local m = main(name)
    local first = steps[key][m]
    if first == nil or before(e, first) then steps[key][m] = e end
  end
  for _, e in ipairs(Ledger:Entries("privacy")) do step("privacy", e, e.d.name) end
  -- A main or an alt: only a link that holds (both sides agreed, or an officer
  -- confirmed it). Naming a main who never agreed is no step.
  for _, e in ipairs(Ledger:Entries("main")) do
    if type(e.d.main) == "string" and e.d.main ~= e.d.name and linked[main(e.d.name)] then step("alt", e, e.d.name) end
  end
  for _, e in ipairs(Ledger:Entries("alts")) do
    if e.d.alts[1] ~= nil and linked[main(e.d.name)] then step("alt", e, e.d.name) end
  end
  local planned = {}
  for _, e in ipairs(Ledger:Entries("event")) do planned[e.d.id] = true end
  for _, e in ipairs(Ledger:Entries("signup")) do
    local d = e.d
    -- an event the guild really planned, and an answer other than "can't come"
    if d.status ~= "no" and planned[d.event] then step("signup", e, d.name) end
  end
  for key, firsts in pairs(steps) do
    for m, e in pairs(firsts) do
      local a = at(e.t)
      if a.step > 0 then events[#events + 1] = { e = e, t = e.t, src = "step", v = a.step, ref = key, names = { m } } end
    end
  end
  return raidCount, findCount, steps
end

---------------------------------------------------------------------------
-- The book
--
-- An order or a bounty is written by the player it costs, so what it says
-- about money is only a request. The book replays every record that moves
-- Crowns in the order they were written and decides each one from the
-- guild's own records, the same way on every client:
--   * an order costs what the store asked at that moment (never the price the
--     order names), and counts only if the buyer could pay it then, the item
--     was in stock and the buyer was within the item's limit per person
--   * a bounty or crafting reward counts only if its poster had that many
--     Crowns free at that moment; it is then set aside until the job is paid
--     or cancelled
--   * a job's payout never takes more from the poster than was set aside, and
--     the helpers never get more of a bounty than the poster pays
--   * a job is paid once, and a job that was paid stays paid: its poster
--     cannot cancel it afterwards; a job cancelled first is never paid
--   * a correction (a free amount) is the Guild Master's own kind of record
-- Orders and jobs are known by their id: the first record with an id owns it.
-- Automatic earnings (see above) take their place among these by the time of
-- the record that earned them.
--
-- From Crowns.V109_FROM on (version 1.1.0; older records count as before):
--   * "per player" means a main and its alts together, as the link records
--     stood at the time of the record counted (playerAt): the day's and the
--     week's cap for deposit Crowns, an item's limit per person in the store,
--     and the most awards by hand give one member in a week
--   * a bounty or crafting reward is set aside only up to what the guild pays
--     for that kind of job at that moment
--   * a bounty nobody took: 30 days after the job was posted (and not before
--     V109_FROM) it is free again for its poster, and the job goes on without
--     it. "Nobody took it" means: no record of another member taking the job,
--     and no confirmation, dated before that moment. The book has no clock:
--     the bounty is free for every record dated at that moment or later, and
--     that is all "after 30 days" means here. (Crowns:Available and
--     Crowns:Job add this computer's clock for the pages alone, so the poster
--     sees the Crowns free on the day; no balance depends on it.)
--   * an officer's "jobdecline" record closes a job its poster confirmed, as
--     long as it was not paid or cancelled before: nobody is paid, the bounty
--     goes back, and a later payout record for it does not take
--
-- Each member's row also keeps a log of what changed their Crowns, five
-- values per change: time, Crowns (+ or -), source, a detail (false for none)
-- and the record.
---------------------------------------------------------------------------
local BOOK_KINDS = { "storeitem", "crown", "crownfix", "contract", "craft", "ctcancel", "craftcancel", "jobdecline", "order" }
-- Officers' awards and store changes count a moment early, so an award and the
-- purchase it pays for are never read the wrong way round when both carry the
-- same second. (Not a job's payout: that follows the job.)
local function early(e)
  if e.k == "storeitem" or e.k == "crownfix" then return 1 end
  if e.k == "crown" and not (type(e.d.src) == "string" and e.d.src:find("^c[tr]:")) then return 1 end
  return 0
end
local JOB_PREFIX = { contract = "ct:", craft = "cr:", ctcancel = "ct:", craftcancel = "cr:" }

-- What a payout record was for, from the source it names.
local function crownSource(src)
  if type(src) ~= "string" then return "award" end
  local three = src:sub(1, 3)
  if three == "ct:" then return "contract" end
  if three == "cr:" then return "craft" end
  if src:sub(1, 4) == "dep:" then return "deposit" end
  return "award"
end

function Crowns:Book()
  local start = Crowns.V109_FROM
  if self.book and self.bookVersion == Ledger.version and self.bookStart == start then return self.book end
  local alts = HSQ.Alts and HSQ.Alts:Map() or {}
  local function main(n) return alts[n] or n end
  local rows = {}
  local function row(n) local r = rows[n]; if not r then r = { earned = 0, spent = 0, held = 0, log = {} }; rows[n] = r end return r end
  local function free(n) local r = rows[main(n)]; return r and (r.earned - r.spent - r.held) or 0 end
  local function note(r, t, v, src, ref, e)
    local log = r.log
    local n = #log
    log[n + 1], log[n + 2], log[n + 3], log[n + 4], log[n + 5] = t, v, src, ref or false, e
  end

  local events = {}
  for _, kind in ipairs(BOOK_KINDS) do
    for _, e in ipairs(Ledger:Entries(kind)) do events[#events + 1] = { e = e, t = e.t - early(e) } end
  end
  local linked = {} -- mains with at least one alt
  for _, m in pairs(alts) do linked[m] = true end
  local raidCount, findCount, steps = autoEvents(events, main, linked)
  table.sort(events, function(a, b)
    if a.t ~= b.t then return a.t < b.t end
    if a.e.c ~= b.e.c then return a.e.c < b.e.c end
    return a.e.s < b.e.s
  end)

  local status = {}
  for id, e in pairs(Ledger:Latest("orderdone", "id")) do status[id] = e.d.status end

  local items, sold, bought, jobs, orders, owned = {}, {}, {}, {}, {}, {}
  local seenOrder, seenSrc = {}, {}

  -- From SET_FROM on a payout record's own numbers are only a wish: what it
  -- counts for is worked out here, the same on every computer.
  local rulesAt = configTimeline(rulesOf)
  local facts
  -- What the records say about a job (who posted it, who took it and when,
  -- whether and when its poster confirmed it), or nil.
  local function factsOf(src)
    facts = facts or (HSQ.Contracts and HSQ.Contracts.Facts and HSQ.Contracts.Facts()) or {}
    return facts[src]
  end
  -- The same, when its poster confirmed it with helpers (else nil).
  local function jobFacts(src)
    local f = factsOf(src)
    return f and f.helpers and #f.helpers > 0 and f or nil
  end
  local actCount, depDay, depWeek = {}, {}, {}
  -- Version 1.1.0 counts these per player: a main and its alts together, as
  -- the links stood at the time of the record counted. Older records are added
  -- up here too (they count as before; what they paid is part of the week).
  local playerAt = linkTimeline()
  local handWeek, poolDay, poolWeek, boughtBy = {}, {}, {}, {}
  local function sortedNames(deltas)
    local names = {}
    for n in pairs(deltas) do names[#names + 1] = n end
    table.sort(names)
    return names
  end
  -- Returns name -> Crowns that count, and the words for the history.
  local function counted(e, source, job, why)
    local d, rules, out = e.d, rulesAt(e.t), {}
    if source == "award" then
      local act = d.act
      if type(act) == "string" and rules.acts[act] then
        -- an activity from the list: its amount, so many times a week for one
        -- member. From 1.1.0 on, all awards by hand together give one player
        -- at most HAND_WEEK_MAX a week: an award pays what room is left.
        local v, week = rules.acts[act], Crowns.WeekOf(e.t)
        local capped = e.t >= start
        for _, n in ipairs(sortedNames(d.d)) do
          if d.d[n] > 0 and v > 0 then
            local key = main(n) .. "\1" .. act .. "\1" .. week
            local had = actCount[key] or 0
            if rules.actWeek == 0 or had < rules.actWeek then
              local hk = playerAt(n, e.t) .. "\1" .. week
              local got = handWeek[hk] or 0
              local pay = capped and math.min(v, Crowns.HAND_WEEK_MAX - got) or v
              if pay > 0 then
                actCount[key] = had + 1
                handWeek[hk] = got + pay
                out[n] = pay
              end
            end
          end
        end
        return out, Crowns.ACT_LABEL[act]
      end
      -- no activity from the list: nothing. A free amount is a correction,
      -- which is a record of its own kind ("crownfix", the Guild Master's)
      return out, why
    end
    if source == "deposit" then
      -- the gold itself cannot be checked from here; the caps can. Before
      -- 1.1.0 they are one per character, from it on one per player.
      local day, week = math.floor(e.t / 86400), Crowns.WeekOf(e.t)
      local pooled = e.t >= start
      for _, n in ipairs(sortedNames(d.d)) do
        local p = playerAt(n, e.t)
        local dk, wk = n .. "\1" .. day, n .. "\1" .. week
        local pdk, pwk = p .. "\1" .. day, p .. "\1" .. week
        local room
        if pooled then
          room = math.min(rules.dayCap - (poolDay[pdk] or 0), rules.weekCap - (poolWeek[pwk] or 0))
        else
          room = math.min(rules.dayCap - (depDay[dk] or 0), rules.weekCap - (depWeek[wk] or 0))
        end
        local c = math.min(d.d[n], room)
        if c > 0 then
          out[n] = c
          depDay[dk], depWeek[wk] = (depDay[dk] or 0) + c, (depWeek[wk] or 0) + c
          poolDay[pdk], poolWeek[pwk] = (poolDay[pdk] or 0) + c, (poolWeek[pwk] or 0) + c
        end
      end
      return out, why
    end
    -- a job: the record only says "this job is paid". Its own numbers are not
    -- read at all: every helper the poster confirmed gets the guild's amount
    -- plus their share of what the poster set aside, and the poster pays
    -- exactly those shares. (So a record that leaves out the poster's side,
    -- or names other people or other amounts, pays the same as an honest one.)
    local f = jobFacts(d.src)
    local base = f.craft and rules.craft or (rules.contract[f.cat] or 0)
    local share = math.floor((job and job.funded or 0) / #f.helpers)
    for _, h in ipairs(f.helpers) do
      if base + share > 0 then out[h] = base + share end
    end
    if share > 0 then out[f.by] = (out[f.by] or 0) - share * #f.helpers end
    return out, why
  end
  -- Does a payout record written under the set amounts take effect? Only for
  -- a job the book knows, that its poster confirmed with helpers, and that was
  -- not cancelled before this record. A record that does not take is passed
  -- over, so it cannot use up the job's one payout.
  local function takes(e, src, job)
    if e.t < Crowns.SET_FROM then return true end
    local source = crownSource(src)
    if source ~= "contract" and source ~= "craft" then return true end
    return job and not job.cancelled and not job.declined and jobFacts(src) ~= nil or false
  end
  local function release(job)
    if job.held then
      job.held = false
      local r = row(main(job.by))
      r.held = r.held - job.funded
    end
  end
  -- Version 1.1.0: bounties nobody took, in the order they become free again
  -- (jobs are met in order of time, and every bounty lives the same 30 days).
  local lapsing, nextLapse = {}, 1
  local function lapse(upTo)
    local job = lapsing[nextLapse]
    while job and job.freeAt <= upTo do
      nextLapse = nextLapse + 1
      -- (a job paid, cancelled or declined in the meantime holds nothing any more)
      if job.held then
        release(job)
        job.funded, job.expired = 0, true
      end
      job.freeAt = nil
      job = lapsing[nextLapse]
    end
  end

  for _, ev in ipairs(events) do
    local e = ev.e
    local d, kind = e.d, e.k
    if lapsing[nextLapse] then lapse(ev.t) end
    if ev.src then
      -- earned automatically: the same for everyone this record names
      for _, m in ipairs(ev.names) do
        local r = row(m)
        r.earned = r.earned + ev.v
        note(r, e.t, ev.v, ev.src, ev.ref, e)
      end
    elseif kind == "storeitem" then
      items[d.id] = d
    elseif kind == "crownfix" then
      -- a correction: the ledger let it count, so its author was the Guild
      -- Master when it was written
      local why = clean(d.why, 60) or "Correction"
      for _, n in ipairs(sortedNames(d.d)) do
        local v = d.d[n]
        local r = row(main(n))
        if v > 0 then r.earned = r.earned + v elseif v < 0 then r.spent = r.spent - v end
        if v ~= 0 then note(r, e.t, v, "award", why, e) end
      end
    elseif kind == "crown" then
      local src = d.src
      local job = type(src) == "string" and jobs[src] or nil
      -- a payout with a source is paid once: the earliest record that takes counts
      if (type(src) ~= "string" or not seenSrc[src]) and takes(e, src, job) then
        if type(src) == "string" then seenSrc[src] = true end
        local source, why = crownSource(src), clean(d.why, 60)
        local deltas = d.d
        if e.t >= Crowns.SET_FROM then deltas, why = counted(e, source, job, why) end
        local undo -- name -> Crowns of this record that do not count
        if job then
          release(job)
          job.paid = true
          -- more taken from the poster than was set aside: the rest is undone on both sides
          local excess = -(deltas[job.by] or 0) - job.funded
          if excess > 0 then
            undo = { [job.by] = excess }
            local got = {}
            for n, v in pairs(deltas) do if v > 0 and n ~= job.by then got[#got + 1] = n end end
            table.sort(got)
            local each = #got > 0 and math.floor(excess / #got) or 0
            for i, n in ipairs(got) do undo[n] = each + (i == 1 and (excess - each * #got) or 0) end
          end
        end
        for n, v in pairs(deltas) do
          local r = row(main(n))
          local less = undo and undo[n] or 0
          if v >= 0 then
            r.earned = r.earned + v - less
            if v - less ~= 0 then note(r, e.t, v - less, source, why, e) end
          else
            r.spent = r.spent - v - less
            if v + less ~= 0 then note(r, e.t, v + less, source, why, e) end
          end
        end
      end
    elseif kind == "contract" or kind == "craft" then
      local key = JOB_PREFIX[kind] .. d.id
      if not jobs[key] then
        local asked = (kind == "craft" and d.reward or d.bounty) or 0
        local job = { by = d.by, asked = asked, funded = 0, held = false }
        if e.t >= start then
          -- 1.1.0: at most as much again as the guild pays for that kind of job
          local rules = rulesAt(e.t)
          local most = kind == "craft" and rules.craft or (rules.contract[d.cat] or 0)
          if asked > most then asked = most end
        end
        if asked > 0 and free(d.by) >= asked then
          job.funded, job.held = asked, true
          local r = row(main(d.by))
          r.held = r.held + asked
          -- 1.1.0: free again after 30 days (never before the rule began),
          -- unless another member took the job or its poster confirmed it
          -- before that moment
          local freeAt = math.max(e.t + Crowns.BOUNTY_LIFE, start)
          local f = factsOf(key)
          local taken = f and ((f.taken and f.taken < freeAt) or (f.helpers and f.at and f.at < freeAt))
          if not taken and freeAt < math.huge then
            job.freeAt = freeAt
            lapsing[#lapsing + 1] = job
          end
        end
        jobs[key] = job
      end
    elseif kind == "ctcancel" or kind == "craftcancel" then
      local job = jobs[JOB_PREFIX[kind] .. tostring(d.id)]
      -- once a job is paid it stays paid: a cancel after the payout changes nothing
      if job and job.by == d.by and not job.paid then
        release(job)
        job.cancelled = true
      end
    elseif kind == "jobdecline" then
      -- 1.1.0: an officer declines a job its poster confirmed. Nobody is
      -- paid, the bounty goes back; paid stays paid, cancelled stays cancelled.
      local job = e.t >= start and jobs[d.src] or nil
      local f = job and jobFacts(d.src)
      if f and (f.at or 0) <= e.t and not job.paid and not job.cancelled and not job.declined then
        release(job)
        job.declined = true
      end
    elseif kind == "order" and not seenOrder[d.id] then
      seenOrder[d.id] = true
      local st = status[d.id] or "waiting"
      local item = items[d.item]
      local known = item ~= nil and type(item.price) == "number"
      local price = known and item.price * d.qty or d.price
      local o = { id = d.id, name = d.name, item = d.item, qty = d.qty, price = price, note = d.note, t = e.t, status = st }
      if st == "declined" then
        orders[#orders + 1] = o -- refunded: listed, costs nothing
      else
        -- the item's limit per person: one per character before 1.1.0, one per player from it on
        local who = d.name .. "\1" .. d.item
        local whose = playerAt(d.name, e.t) .. "\1" .. d.item
        local had
        if e.t >= start then had = boughtBy[whose] or 0 else had = bought[who] or 0 end
        local ok = known and not item.deleted and free(d.name) >= price
          and (type(item.stock) ~= "number" or (sold[d.item] or 0) + d.qty <= item.stock)
          and (type(item.limit) ~= "number" or had + d.qty <= item.limit)
        -- an officer who handed the item over has checked it themselves
        if ok or st == "filled" then
          local buyer = main(d.name)
          local r = row(buyer)
          r.spent = r.spent + price
          sold[d.item] = (sold[d.item] or 0) + d.qty
          bought[who] = (bought[who] or 0) + d.qty
          boughtBy[whose] = (boughtBy[whose] or 0) + d.qty
          orders[#orders + 1] = o
          if price ~= 0 then note(r, e.t, -price, "store", clean(item and item.name, 60), e) end
          -- a cosmetic is the buyer's from this moment (as the store described it then)
          if item and item.kind == "cosmetic" and type(item.key) == "string" then
            local mine = owned[buyer]
            if not mine then mine = {}; owned[buyer] = mine end
            mine[item.key] = true
          end
        end
      end
    end
  end
  for _, r in pairs(rows) do r.balance = r.earned - r.spent end
  -- the cosmetics the store sells right now
  local listed = {}
  for _, d in pairs(items) do
    if not d.deleted and d.kind == "cosmetic" and type(d.key) == "string" then listed[d.key] = true end
  end
  -- Bounties still set aside that go back when their 30 days are over, should
  -- nobody take the job (no record has reached that moment yet): for the pages.
  local due = {}
  for i = nextLapse, #lapsing do
    local job = lapsing[i]
    if job.held then due[#due + 1] = { main = main(job.by), crowns = job.funded, at = job.freeAt } else job.freeAt = nil end
  end
  self.book, self.bookVersion, self.bookStart = { rows = rows, orders = orders, jobs = jobs, owned = owned, listed = listed, paid = seenSrc,
    raidCount = raidCount, findCount = findCount, steps = steps, actCount = actCount,
    handWeek = handWeek, poolDay = poolDay, poolWeek = poolWeek, boughtBy = boughtBy, due = due }, Ledger.version, start
  return self.book
end

-- Has this job's bounty gone back by this computer's clock, though no record
-- has reached that moment yet? (For the pages, and for the check before I
-- write a record of my own: that record will carry this clock's time, and the
-- book then counts the bounty as free for it.)
local function lapsedNow(job)
  return job.held and job.freeAt ~= nil and Util.Now() >= job.freeAt
end

-- How many Crowns are set aside right now for a contract ("ct:<id>") or a
-- crafting order ("cr:<id>"): what its poster asked for (from version 1.1.0
-- on at most what the guild pays for that kind), or 0 when they did not have
-- that many, the bounty went back after 30 days, or an officer declined the job.
function Crowns:Funded(key)
  local job = self:Book().jobs[key]
  if not job or job.declined or lapsedNow(job) then return 0 end
  return job.funded
end

-- How a job stands in the book, for the pages (nil when the book has no such job):
--   funded    Crowns set aside right now
--   expired   nobody took it in 30 days: the bounty went back to its poster
--   freeAt    when that happens if nobody takes it (nil when it cannot any more)
--   declined  an officer declined it
function Crowns:Job(key)
  local job = self:Book().jobs[key]
  if not job then return nil end
  local gone = lapsedNow(job)
  return {
    funded = (gone or job.declined) and 0 or job.funded,
    expired = (gone or job.expired) and true or false,
    freeAt = (job.held and not gone) and job.freeAt or nil,
    declined = job.declined and true or false,
  }
end

-- name -> { earned, spent, held, balance, log }
function Crowns:Standings()
  return self:Book().rows
end

function Crowns:Balance(name)
  local r = self:Standings()[mainOf(name)]
  return r and r.balance or 0
end

-- What a player can spend right now (balance minus Crowns set aside). A
-- bounty whose 30 days are over by this computer's clock counts as free: a
-- record written now is dated now, and the book frees it for that record.
function Crowns:Available(name)
  local m = mainOf(name)
  local book = self:Book()
  local r = book.rows[m]
  if not r then return 0 end
  local free = r.balance - r.held
  if book.due[1] then
    local now = Util.Now()
    for _, x in ipairs(book.due) do
      if x.main == m and now >= x.at then free = free + x.crowns end
    end
  end
  return free
end

-- A payout (a job, a deposit). What it counts for is worked out by every
-- client from the guild's numbers: see counted() in Crowns:Book.
function Crowns:Award(deltas, why, src)
  return Ledger:Add("crown", { d = deltas, why = why, src = src })
end

-- How often this member was rewarded for an activity this week.
function Crowns:ActCount(name, act)
  local key = mainOf(name) .. "\1" .. tostring(act) .. "\1" .. Crowns.WeekOf(Util.Now())
  return self:Book().actCount[key] or 0
end

-- An officer rewards a member for an activity from the guild's list. The
-- amount is not typed: every client takes it from the list.
function Crowns:Reward(name, act)
  local cfg = self:Config()
  local v = type(act) == "string" and cfg.acts[act] or nil
  if type(name) ~= "string" or name == "" or not v then return nil, L["Pick a member and an activity."] end
  if v <= 0 then return nil, L["The guild pays nothing for this activity right now."] end
  if cfg.actWeek > 0 and self:ActCount(name, act) >= cfg.actWeek then
    return nil, string.format(L["%s was already rewarded for this %s this week. That is the guild's limit."], name,
      Util.Plural(cfg.actWeek, L["1 time"], L["%d times"]))
  end
  -- 1.1.0: a member's week of awards is full (an award that only partly fits pays what room is left)
  if Crowns.NewRules() and self:HandWeek(name) >= Crowns.HAND_WEEK_MAX then
    return nil, string.format(L["%s already got %s from awards this week. That is the most a member can get."], name,
      Crowns.Text(Crowns.HAND_WEEK_MAX))
  end
  return Ledger:Add("crown", { d = { [name] = v }, why = Crowns.ACT_LABEL[act], act = act })
end

-- The Crowns this member (alts with their main) got from awards by hand this week.
function Crowns:HandWeek(name)
  local now = Util.Now()
  return self:Book().handWeek[tostring(self:PlayerAt(name, now)) .. "\1" .. Crowns.WeekOf(now)] or 0
end

-- A free amount, up or down: the Guild Master's alone. It shows in the
-- member's history as a correction.
function Crowns:Correct(name, crowns)
  if not HSQ.Permissions:Can("rights.edit") then return nil, L["Only the Guild Master can give or take a free amount."] end
  crowns = math.floor(tonumber(crowns) or 0)
  if type(name) ~= "string" or name == "" or crowns == 0 then return nil, L["Enter a member and an amount."] end
  if math.abs(crowns) > 100000 then return nil, L["That amount is too large."] end
  return Ledger:Add("crownfix", { d = { [name] = crowns }, why = "Correction" })
end

-- Every number that decides what an activity pays, in the order the page lists
-- them: { key, label, help, v, max, head (the group's title, on its first row) }.
Crowns.RULE_HEAD_LABEL = {
  auto = "Earned by itself",
  bank = "Gold to the guild bank",
  jobs = "Contracts and crafting orders",
  acts = "Rewarded by an officer",
}
-- pays = true: Crowns for one activity (from version 1.1.0 on at most
-- Crowns.ACT_MAX). fixed = true: built in, shown but never changed.
local RULES = {
  { group = "auto", key = "auto.raid", label = "Raid night", help = "Crowns for each raid night attended.", pays = true },
  { group = "auto", key = "auto.raidCap", label = "Raid nights a week", help = "How many raid nights pay in one week.", max = 21 },
  { group = "auto", key = "auto.find", label = "Loot Atlas find", help = "Crowns for each item recorded first.", max = 100, pays = true },
  { group = "auto", key = "auto.findCap", label = "Finds a week", help = "How many finds pay in one week.", max = 500 },
  { group = "auto", key = "auto.step", label = "First step", help = "Crowns for each first step, paid once.", pays = true },
  { group = "bank", key = "perHundred", label = "Gold deposits, per 100 gold", help = "Crowns for every 100 gold put into the guild bank.", max = 10000 },
  { group = "bank", key = "dayCap", label = "Daily cap for deposits", help = "The most deposit Crowns one member gets in a day.", max = 100000 },
  { group = "bank", key = "weekCap", label = "Weekly cap for deposits", help = "The most deposit Crowns one member gets in a week.", max = 100000 },
  { group = "jobs", key = "contract.*", help = "Crowns for each helper when a contract of this kind is confirmed.", pays = true },
  { group = "jobs", key = "craft", label = "Crafting orders", help = "Crowns for the crafter when a crafting order is confirmed.", pays = true },
  { group = "acts", key = "acts.*", pays = true },
  { group = "acts", key = "actWeek", label = "Times a week per member", help = "How often a week one activity pays the same member. 0 means no limit.", max = 50 },
  { group = "acts", key = "handWeek", label = "Crowns a week per member", help = "The most Crowns one member gets from awards by hand in a week. This number is built in.", fixed = true },
}
function Crowns:Rules()
  local cfg = self:Config()
  local new = Crowns.NewRules()
  local out, last = {}, nil
  local function add(spec, key, label, help, v)
    local max = spec.max or Crowns.RULE_MAX
    if new and spec.pays then max = math.min(max, Crowns.ACT_MAX) end
    out[#out + 1] = { key = key, label = label, help = help, v = v, max = max, group = spec.group, fixed = spec.fixed,
      head = spec.group ~= last and Crowns.RULE_HEAD_LABEL[spec.group] or nil }
    last = spec.group
  end
  local C = HSQ.Contracts
  for _, spec in ipairs(RULES) do
    if spec.key == "contract.*" then
      for _, cat in ipairs(C and C.CATEGORIES or {}) do add(spec, "contract." .. cat, C.CATEGORY_LABEL[cat] or cat, spec.help, cfg.contract[cat] or 0) end
    elseif spec.key == "acts.*" then
      for _, a in ipairs(Crowns.ACTS) do add(spec, "acts." .. a.key, a.label, a.help, cfg.acts[a.key]) end
    elseif spec.fixed then
      -- the built-in ceiling of version 1.1.0: listed once it holds
      if new then add(spec, spec.key, spec.label, spec.help, Crowns.HAND_WEEK_MAX) end
    else
      local group, name = spec.key:match("^(%a+)%.(%w+)$")
      local v = (group and cfg[group][name]) or (spec.key == "perHundred" and math.floor(cfg.perGold * 100 + 0.5)) or cfg[spec.key] or 0
      add(spec, spec.key, spec.label, spec.help, v)
    end
  end
  return out
end

-- The Guild Master changes one of those numbers. It counts from now on.
function Crowns:SetRule(key, n)
  if not HSQ.Permissions:Can("rights.edit") then return nil, L["Only the Guild Master can change what an activity pays."] end
  n = tonumber(n)
  if type(key) ~= "string" or not n or n ~= n or n < 0 then return nil, L["Enter a number, 0 or more."] end
  n = math.floor(n)
  if Crowns.NewRules() then
    -- 1.1.0: a number above its ceiling would count as capped anyway: say so instead
    for _, r in ipairs(self:Rules()) do
      if r.key == key and not r.fixed and n > r.max then return nil, string.format(L["The most this can be is %d."], r.max) end
    end
  end
  local cfg = self:Config()
  local group, name = key:match("^(%a+)%.(%w+)$")
  if group == "auto" or group == "acts" or group == "contract" then
    if type(cfg[group]) ~= "table" or cfg[group][name] == nil then return nil, "unknown" end
    cfg[group][name] = n
  elseif key == "perHundred" then
    cfg.perGold = n / 100
  elseif key == "craft" or key == "dayCap" or key == "weekCap" or key == "actWeek" then
    cfg[key] = n
  else
    return nil, "unknown"
  end
  return self:SaveConfig(cfg, key == "actWeek")
end

-- Was this job or deposit paid? As the book counts it: a payout record that
-- did not take (see takes() in Crowns:Book) has paid nothing.
function Crowns:Paid(src)
  return self:Book().paid[src] and true or false
end

---------------------------------------------------------------------------
-- What a member earned, and why
---------------------------------------------------------------------------
-- The Crowns every member (main) earned from `since` on and before `till`, as the book counts them.
function Crowns:EarnedBetween(since, till)
  local out = {}
  for name, r in pairs(self:Book().rows) do
    local log, sum = r.log, 0
    for i = 1, #log, 5 do
      local t, v = log[i], log[i + 1]
      if v > 0 and (not since or t >= since) and (not till or t < till) then sum = sum + v end
    end
    if sum > 0 then out[name] = sum end
  end
  return out
end

-- Crowns earned since `fromTime` (default: ever), by source:
--   { raid, find, step, deposit, contract, craft, award, total, spent }
-- spent = Crowns that left in that time (store orders, bounties paid, corrections).
function Crowns:Earnings(name, fromTime)
  local out = { total = 0, spent = 0 }
  for _, src in ipairs(Crowns.SOURCES) do out[src] = 0 end
  local r = type(name) == "string" and self:Book().rows[mainOf(name)] or nil
  local log = r and r.log
  if not log then return out end
  fromTime = fromTime or 0
  for i = 1, #log, 5 do
    local t, v, src = log[i], log[i + 1], log[i + 2]
    if t >= fromTime then
      if v > 0 then
        out[src] = (out[src] or 0) + v
        out.total = out.total + v
      else
        out.spent = out.spent - v
      end
    end
  end
  return out
end

-- For the current week (this one reads the clock: it is for the pages only):
--   { raids = paid this week, raidCap, finds = paid this week, findCap }
function Crowns:WeekProgress(name)
  local book, a = self:Book(), self:Config().auto
  local key = mainOf(name or "") .. "\1" .. Crowns.WeekOf(Util.Now())
  return { raids = book.raidCount[key] or 0, raidCap = a.raidCap, finds = book.findCount[key] or 0, findCap = a.findCap }
end

-- The first steps a member has taken: { privacy = bool, alt = bool, signup = bool }, how many.
function Crowns:Steps(name)
  local steps, out, n = self:Book().steps, {}, 0
  local m = mainOf(name or "")
  for _, key in ipairs(Crowns.STEPS) do
    out[key] = steps[key][m] ~= nil
    if out[key] then n = n + 1 end
  end
  return out, n
end

local STEP_TEXT = {
  privacy = "First step: privacy choices",
  alt = "First step: a main or an alt",
  signup = "First step: an event sign-up",
}

-- The words for one change of somebody's Crowns ("Raid night: Molten Core").
function Crowns.Reason(src, ref)
  if src == "raid" then return ref and string.format(L["Raid night: %s"], ref) or L["Raid night"] end
  if src == "find" then return L["Loot Atlas find"] end
  if src == "step" then return L[STEP_TEXT[ref] or "First step"] end
  if src == "store" then return string.format(L["Store: %s"], ref or L["unknown"]) end
  -- payouts carry the words of the officer who paid them
  if src == "deposit" then return ref or L["Gold deposit"] end
  if src == "contract" then return ref or L["Contract"] end
  if src == "craft" then return ref or L["Crafting order"] end
  return ref and string.format(L["Officer award: %s"], L[ref]) or L["Officer award"]
end

-- A member's latest changes, newest first: { { t, v, src, ref, text } }, at most `max` (default 30).
function Crowns:Lately(name, max)
  local out = {}
  local r = type(name) == "string" and self:Book().rows[mainOf(name)] or nil
  local log = r and r.log
  if not log then return out end
  for i = #log - 4, 1, -5 do
    if #out >= (max or 30) then break end
    local ref = log[i + 3] or nil
    out[#out + 1] = { t = log[i], v = log[i + 1], src = log[i + 2], ref = ref, text = Crowns.Reason(log[i + 2], ref) }
  end
  return out
end

---------------------------------------------------------------------------
-- A note when I earn
---------------------------------------------------------------------------
local NOTE_TEXT = {
  raid = "raid night",
  find = "Loot Atlas find",
  step = "first step",
}

-- Tells me about Crowns I earned automatically from records written since I
-- logged in (never older ones: they are not news). Everything new since the
-- last look is summed into one note. Returns the Crowns it told about.
function Crowns:CheckEarned()
  local me, since = HSQ.Members.me, self.since
  if not me or not since then return 0 end
  local r = self:Book().rows[mainOf(me)]
  local log = r and r.log
  if not log then return 0 end
  self.noted = self.noted or {}
  local total, why, named = 0, {}, {}
  for i = #log - 4, 1, -5 do
    local t, v, src, e = log[i], log[i + 1], log[i + 2], log[i + 4]
    -- the log is in order of time, give or take the second an award counts early
    if t < since - 1 then break end
    if t >= since and v > 0 and NOTE_TEXT[src] then
      local id = e.c .. "#" .. e.s
      if not self.noted[id] then
        self.noted[id] = true
        total = total + v
        if not named[src] then named[src] = true; table.insert(why, 1, L[NOTE_TEXT[src]]) end
      end
    end
  end
  if total > 0 and HSQ.Notify then
    HSQ.Notify:Show({
      title = L["Crowns earned"], text = string.format(L["+%d: %s"], total, table.concat(why, ", ")),
      icon = (HSQ.Skin and HSQ.Skin:IconPath("crowncoin")) or (ICONS .. "INV_Misc_Coin_02"),
      onClick = function()
        local MW = HSQ.MainWindow
        if not MW then return end
        MW:Open("treasury")
        local page = MW.pages and MW.pages.treasury
        local bar = page and page.body and page.body.tabs
        if type(bar) == "table" and bar.Select then bar:Select("crowns") end
      end,
    })
  end
  return total
end

---------------------------------------------------------------------------
-- Deposit Crowns (an officer pays them in a batch, never twice)
---------------------------------------------------------------------------
-- Pure: which deposits still need paying, with caps. deposits = { {n, a (copper), d (day)} }
-- who (optional): name -> whose caps a character's deposits count against
-- (version 1.1.0: the player, alts with their main); paidToday and paidWeek
-- are then kept by that key. Without it the caps are one per character.
function Crowns.DepositPayouts(deposits, cfg, alreadyPaid, paidToday, paidWeek, who)
  local out, seen = {}, {}
  local day, week = {}, {}
  for n, v in pairs(paidToday or {}) do day[n] = v end
  for n, v in pairs(paidWeek or {}) do week[n] = v end
  -- The bank log only says "about N hours ago", so the same deposit can land on a
  -- different day each time the bank is opened (never more than a day off).
  -- A deposit in the log is therefore taken as paid when a payment exists for
  -- the same person and amount on its day or a day next to it; each payment
  -- covers one deposit, oldest first. A payment for a deposit that has since
  -- left the log (the game shows only the latest few) is days away from a new
  -- deposit of the same amount, so it no longer makes that one look paid.
  -- What stays unknowable: two equal deposits within a day of each other, the
  -- first paid and gone from the log. The second then reads as paid; a
  -- correction by the Guild Master settles it.
  local paidDays = {}
  for src in pairs(alreadyPaid) do
    local n, a, d = tostring(src):match("^dep:([^:]+):(%d+):(%-?%d+):%d+$")
    if n then
      local key = n .. ":" .. a
      local list = paidDays[key]
      if not list then list = {}; paidDays[key] = list end
      list[#list + 1] = tonumber(d)
    end
  end
  for _, list in pairs(paidDays) do table.sort(list) end
  local function takePaid(key, at)
    local list = paidDays[key]
    for i = 1, #(list or {}) do
      if math.abs(list[i] - at) <= 1 then table.remove(list, i); return true end
    end
    return false
  end
  local sorted = {}
  for i, dep in ipairs(deposits) do sorted[i] = { dep = dep, i = i } end
  table.sort(sorted, function(x, y)
    if x.dep.d ~= y.dep.d then return x.dep.d < y.dep.d end
    return x.i < y.i
  end)
  for _, entry in ipairs(sorted) do
    local dep = entry.dep
    local key = dep.n .. ":" .. string.format("%d", dep.a)
    local base = string.format("dep:%s:%d:%d:", dep.n, dep.a, dep.d)
    local idx = seen[base] or 0
    while alreadyPaid[base .. idx] do idx = idx + 1 end
    local src = base .. idx
    if not takePaid(key, dep.d) then
      seen[base] = idx + 1
      local crowns = math.floor(dep.a / 10000 * cfg.perGold)
      local p = who and who(dep.n) or dep.n
      local room = math.min(cfg.dayCap - (day[p] or 0), cfg.weekCap - (week[p] or 0))
      crowns = math.max(0, math.min(crowns, room))
      if crowns > 0 then
        out[#out + 1] = { name = dep.n, crowns = crowns, src = src, gold = dep.a }
        day[p] = (day[p] or 0) + crowns
        week[p] = (week[p] or 0) + crowns
      end
    end
  end
  return out
end

function Crowns:PendingDeposits()
  local deposits = HSQ.Bank and HSQ.Bank.lastDeposits or {}
  local paid, today, week = {}, {}, {}
  -- the same day and week as the book counts the caps by (Crowns:Book): the
  -- day and the week the payment is written in, not "the last 24 hours"
  local now = Util.Now()
  local day, wk = math.floor(now / 86400), Crowns.WeekOf(now)
  local pooled = Crowns.NewRules(now)
  for _, e in ipairs(Ledger:Entries("crown")) do
    if type(e.d.src) == "string" and e.d.src:sub(1, 4) == "dep:" then
      paid[e.d.src] = true
      if not pooled then
        for n, v in pairs(e.d.d) do
          if math.floor(e.t / 86400) == day then today[n] = (today[n] or 0) + v end
          if Crowns.WeekOf(e.t) == wk then week[n] = (week[n] or 0) + v end
        end
      end
    end
  end
  local who
  if pooled then
    -- 1.1.0: one cap per player (alts with their main), and what the book
    -- counted for that player so far today and this week
    local book = self:Book()
    who = function(n) return self:PlayerAt(n, now) end
    for _, dep in ipairs(deposits) do
      local p = who(dep.n)
      today[p] = book.poolDay[p .. "\1" .. day] or 0
      week[p] = book.poolWeek[p .. "\1" .. wk] or 0
    end
  end
  return Crowns.DepositPayouts(deposits, self:Config(), paid, today, week, who)
end

function Crowns:PayDeposits()
  local n = 0
  for _, p in ipairs(self:PendingDeposits()) do
    if self:Award({ [p.name] = p.crowns }, string.format(L["Gold deposit (%s)"], HSQ.Bank.FormatGold(p.gold)), p.src) then n = n + 1 end
  end
  return n
end

---------------------------------------------------------------------------
-- Economy health (for the Guild Master)
---------------------------------------------------------------------------
-- issued: every Crown members earned in that time, automatic ones included.
function Crowns:Health(weeks)
  weeks = weeks or 4
  local now = Util.Now()
  local span = weeks * 7 * 86400
  local issued, spent = 0, 0
  local balances = {}
  for _, r in pairs(self:Standings()) do
    balances[#balances + 1] = r.balance
    local log = r.log
    for i = 1, #log, 5 do
      if log[i + 1] > 0 and now - log[i] < span then issued = issued + log[i + 1] end
    end
  end
  for _, o in ipairs(self:Orders()) do if o.status ~= "declined" and now - o.t < span then spent = spent + o.price end end
  table.sort(balances)
  local median = #balances > 0 and balances[math.floor((#balances + 1) / 2)] or 0
  local warning
  if issued > 0 and spent < issued / 2 then warning = L["Crowns are piling up faster than they're spent. Consider adding store rewards or raising prices."] end
  return { issued = issued, spent = spent, median = median, weeks = weeks, warning = warning }
end

-- Price helper: a reward worth `weeks` weeks of activity.
function Crowns:SuggestPrice(weeks)
  return math.floor((self:Config().target or 50) * (weeks or 1) + 0.5)
end

function Crowns:OnEnable()
  HSQ.OfficerQueue = HSQ.OfficerQueue or {}
  table.insert(HSQ.OfficerQueue, function()
    if not HSQ.Permissions:Can("store.manage") then return nil end
    local items = {}
    local names = {}
    for _, it in ipairs(Crowns:StoreItems()) do names[it.id] = it.name end
    for _, o in ipairs(Crowns:Orders()) do
      if o.status == "waiting" then items[#items + 1] = string.format("%s: %dx %s (%s)", o.name, o.qty, names[o.item] or "?", Crowns.Text(o.price)) end
    end
    local dep = #Crowns:PendingDeposits()
    if dep > 0 then items[#items + 1] = string.format(L["Gold deposits waiting for Crowns: %d (Treasury > Crowns)"], dep) end
    return L["Store orders"], items
  end)
  -- The note when I earn: only for records written from now on, and at most
  -- one note in five seconds (what arrives in between is summed into the next).
  self.since = Util.Now()
  local check = Util.Throttle(function() Crowns:CheckEarned() end, 5)
  HSQ:On("LEDGER_CHANGED", check)
end
