-- Flowers: who supplied the guild, told to the members who received it, and
-- thanks for the givers.
--
-- Nearly everything is worked out from records the guild already keeps:
--   * what a member received: the Consumable Manager's deliveries (all of one
--     bank day are one hand-out), bank requests marked given, store orders
--     filled, crafting orders and contracts done
--   * gold: the bank's money log as the Treasury already reads it (its own line)
-- New records, each small, each checked by every client:
--   flowerlog   { by, n = { names }, r = { { day, name index, item, count } } }
--               item deposits a member read in the guild bank's own log, summed
--               per bank day. A reading counts when an officer made it or when it
--               is about somebody other than the reader. Readings of one day are
--               merged by the largest count: two readers never add up.
--   flowerfix   { i = item (0 = gold, in gold), m = member, n = whole number }
--               an officer's correction: plus adds, minus takes from the giver's
--               newest amounts up to that day.
--   flowerthx   { h = hand-out key }   thanks. No names inside: every client works
--               the givers out, so a giver who is "a guildmate" is written nowhere.
--   flowernight { i = { item ids }, r = raid id }   tonight's supplies (the alert)
--   flowercfg   { open = bool } or { alert = "auto" | "hand" | "off" }
-- No addon message of its own: only these records leave a client, and none of
-- them before the player has confirmed what they share.
--
-- A bank day runs from 10:00 UTC (5 in the morning US Eastern), the same on
-- every member's computer.
local _, HSQ = ...
local Flowers = HSQ:NewModule("Flowers")
local Ledger, Util, L, Members, Privacy = HSQ.Ledger, HSQ.Util, HSQ.L, HSQ.Members, HSQ.Privacy
local D = HSQ.SupplyData

local RIGHT = "store.manage"
local CATEGORY = "flowers"
local DAY, DAY_SHIFT = 86400, 10 * 3600
local STOCK_DAYS = 30      -- who "has stock in": gave in this many days before a hand-out
local LOG_REACH = 35       -- days a bank log reading may reach back from its own day
local MAX_ROWS, MAX_NAMES = 30, 30
local MAX_ITEM, MAX_COUNT = 9999999, 100000
local MAX_NIGHT_ITEMS = 40
local MIN_DAY, MAX_DAY = 19000, 99999
local MAX_TABS = 8
local KEY_MAX = 48
local ALERT_AGE = 3 * 3600 -- a raid-night alert older than this is not shown any more
local ALERT_EVERY = 600    -- seconds between two alerts by one member

Flowers.RIGHT = RIGHT
Flowers.CATEGORY = CATEGORY
Flowers.STOCK_DAYS = STOCK_DAYS
Flowers.ALERTS = { "auto", "hand", "off" }
Flowers.ALERT_LABEL = {
  auto = "By itself when raid night begins",
  hand = "By hand",
  off = "Off",
}

function Flowers.Day(t) return math.floor((t - DAY_SHIFT) / DAY) end
function Flowers.DayStart(day) return day * DAY + DAY_SHIFT end

---------------------------------------------------------------------------
-- The records
---------------------------------------------------------------------------
local function whole(n, lo, hi)
  return type(n) == "number" and n >= lo and n <= hi and n == math.floor(n)
end

local function validName(s)
  return type(s) == "string" and s ~= "" and #s <= Util.NAME_MAX and not s:find("%c")
end

local function only(d, keys)
  for k in pairs(d) do if not keys[k] then return false end end
  return true
end

-- a plain list of 1 to `max` entries, nothing else in the table
local function array(t, max)
  if type(t) ~= "table" then return false end
  local n = #t
  if n < 1 or n > max then return false end
  local count = 0
  for _ in pairs(t) do count = count + 1 end
  return count == n
end

local LOG_KEYS = { by = true, n = true, r = true }
local function validLog(d, author)
  if type(d) ~= "table" or not only(d, LOG_KEYS) or d.by ~= author then return false end
  if not array(d.n, MAX_NAMES) or not array(d.r, MAX_ROWS) then return false end
  local seen = {}
  for _, name in ipairs(d.n) do
    if not validName(name) or seen[name] then return false end
    seen[name] = true
  end
  for _, row in ipairs(d.r) do
    if not (array(row, 4) and #row == 4 and whole(row[1], MIN_DAY, MAX_DAY) and whole(row[2], 1, #d.n)
      and whole(row[3], 1, MAX_ITEM) and whole(row[4], 1, MAX_COUNT)) then
      return false
    end
  end
  return true
end

local FIX_KEYS = { i = true, m = true, n = true }
local function validFix(d)
  return type(d) == "table" and only(d, FIX_KEYS) and whole(d.i, 0, MAX_ITEM) and validName(d.m)
    and whole(d.n, -MAX_COUNT, MAX_COUNT) and d.n ~= 0
end

local THANKS_KEYS = { h = true }
local function validKey(h)
  return type(h) == "string" and #h >= 3 and #h <= KEY_MAX and h:find("^[sbock]:[^%c%s]+$") ~= nil
end
local function validThanks(d)
  return type(d) == "table" and only(d, THANKS_KEYS) and validKey(d.h)
end

local NIGHT_KEYS = { i = true, r = true }
local function validNight(d)
  if type(d) ~= "table" or not only(d, NIGHT_KEYS) or not array(d.i, MAX_NIGHT_ITEMS) then return false end
  local seen = {}
  for _, id in ipairs(d.i) do
    if not whole(id, 1, MAX_ITEM) or seen[id] then return false end
    seen[id] = true
  end
  return d.r == nil or (type(d.r) == "string" and d.r ~= "" and #d.r <= 24 and not d.r:find("%c"))
end

local CFG_KEYS = { open = true, alert = true }
local function validCfg(d)
  if type(d) ~= "table" or not only(d, CFG_KEYS) then return false end
  if (d.open == nil) == (d.alert == nil) then return false end -- one setting a record
  if d.open ~= nil then return type(d.open) == "boolean" end
  return Flowers.ALERT_LABEL[d.alert] ~= nil
end

Flowers._valid = { log = validLog, fix = validFix, thanks = validThanks, night = validNight, cfg = validCfg }

-- Is this member the leader of the team that raid belongs to?
local function raidLeader(author, raidId)
  local Raids, Teams = HSQ.Raids, HSQ.Teams
  if type(raidId) ~= "string" or not (Raids and Raids.Get and Teams and Teams.IsLeader) then return false end
  local r = Raids:Get(raidId)
  return r ~= nil and r.team ~= nil and Teams:IsLeader(r.team, author) == true
end

-- May this member send the raid-night alert? Those who manage raid supplies,
-- events or the store, a Consumable Manager (at that time, when one is given:
-- without one, anybody who ever was) and the leader of that raid's team.
local function mayAnnounce(author, t, d)
  if not author then return false end
  local P = HSQ.Permissions
  if P:Has(author, "supplies.manage") or P:Has(author, "events.manage") or P:Has(author, RIGHT) then return true end
  local S = HSQ.Supplies
  if S then
    if t == nil then
      if S.WasManager and S.WasManager(author) then return true end
    elseif S.IsManager and S:IsManager(author, t) then
      return true
    end
  end
  return raidLeader(author, type(d) == "table" and d.r or nil)
end

Ledger:RegisterKind("flowerlog", { right = "self", validate = validLog })
Ledger:RegisterKind("flowerthx", { right = "self", validate = validThanks })
Ledger:RegisterKind("flowerfix", { right = RIGHT, validate = validFix })
Ledger:RegisterKind("flowercfg", { right = RIGHT, validate = validCfg })
Ledger:RegisterKind("flowernight", {
  right = "supplies.manage",
  validate = validNight,
  -- whether a manager was one at the record's own time is checked when it is read
  allow = function(author, d) return mayAnnounce(author, nil, d) end,
})

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function isMember(name)
  return name ~= nil and (name == Members.me or Members:Has(name))
end

local function isOfficer(name)
  local P = HSQ.Permissions
  return P:Has(name, RIGHT) or P:Has(name, "officer.view")
end

-- Nothing of mine is written before I confirmed what I share.
local function canShare()
  return Members.me ~= nil and HSQ.DB:GuildKey() ~= nil and Privacy ~= nil and Privacy:Chosen()
end

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h, i, j = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h, i, j end
end

local function plain(v)
  if Util.IsSecret(v) then return nil end
  return v
end

local function put(book, giver, item, day, n)
  local items = book[giver]
  if not items then items = {}; book[giver] = items end
  local days = items[item]
  if not days then days = {}; items[item] = days end
  if n > (days[day] or 0) then days[day] = n end
end

local function at(book, giver, item, day)
  local items = book[giver]
  local days = items and items[item]
  return days and days[day] or 0
end

-- { [name] = n } as { { name, n } }, most first.
local function ranked(sum)
  local out = {}
  for name, n in pairs(sum) do if n > 0 then out[#out + 1] = { name = name, n = n } end end
  table.sort(out, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return a.name < b.name
  end)
  return out
end

local function itemName(id)
  local S = HSQ.Supplies
  if S and S.ItemName then return S.ItemName(id) end
  return string.format(L["Item %d"], id)
end
Flowers.ItemName = itemName

-- Is this giver shown by name? (Their own Privacy switch; for me, mine.)
function Flowers:Named(name)
  return not (Privacy and Privacy:Asked(name, CATEGORY))
end

---------------------------------------------------------------------------
-- Who gave: the bank log readings and the officers' corrections
---------------------------------------------------------------------------
local rev = 0 -- goes up when ranks, rights or the roster change (who counts may change with them)
local derived, derivedKey

local function build()
  local key = Ledger.version .. ":" .. tostring(Members.version) .. ":" .. rev
  if derived and derivedKey == key then return derived end
  local S = {}
  -- 1. the readings, merged by the largest count of each day
  local merged, mine, officer = {}, {}, {}
  for _, e in ipairs(Ledger:Entries("flowerlog")) do
    local reader = Ledger.Author(e.c)
    local last = Flowers.Day(e.t)
    local off = officer[reader]
    if off == nil then off = isOfficer(reader) and true or false; officer[reader] = off end
    local own = reader == Members.me
    for _, row in ipairs(e.d.r) do
      local day, giver, item, n = row[1], e.d.n[row[2]], row[3], row[4]
      if day <= last and day >= last - LOG_REACH then
        if own then put(mine, giver, item, day, n) end
        -- nobody is the only witness of their own gift, an officer apart
        if (off or giver ~= reader) and isMember(giver) then put(merged, giver, item, day, n) end
      end
    end
  end
  -- 2. a giver's lines of one item, oldest first
  local lines = {}
  for giver, items in pairs(merged) do
    local mineOf = {}
    lines[giver] = mineOf
    for item, days in pairs(items) do
      local list = {}
      for day, n in pairs(days) do list[#list + 1] = { day = day, n = n } end
      table.sort(list, function(a, b) return a.day < b.day end)
      mineOf[item] = list
    end
  end
  -- 3. the officers' corrections, in the order they were written
  local fixes, goldFix = {}, {}
  for _, e in ipairs(Ledger:Entries("flowerfix")) do
    local d = e.d
    if isMember(d.m) then
      fixes[#fixes + 1] = { t = e.t, by = Ledger.Author(e.c), m = d.m, i = d.i, n = d.n }
      if d.i == 0 then
        local list = goldFix[d.m]
        if not list then list = {}; goldFix[d.m] = list end
        list[#list + 1] = { t = e.t, n = d.n }
      else
        local day = Flowers.Day(e.t)
        local mineOf = lines[d.m]
        if not mineOf then mineOf = {}; lines[d.m] = mineOf end
        local list = mineOf[d.i]
        if not list then list = {}; mineOf[d.i] = list end
        if d.n > 0 then
          local pos = #list + 1
          while pos > 1 and list[pos - 1].day > day do pos = pos - 1 end
          table.insert(list, pos, { day = day, n = d.n, fix = true })
        else
          -- takes from the newest amounts up to that day, never from later ones
          local take = -d.n
          for k = #list, 1, -1 do
            if take <= 0 then break end
            local row = list[k]
            if row.day <= day then
              local x = math.min(row.n, take)
              row.n, take = row.n - x, take - x
            end
          end
        end
      end
    end
  end
  -- 4. by item, for "who supplied this"
  local byItem = {}
  for giver, items in pairs(lines) do
    for item, list in pairs(items) do
      for _, row in ipairs(list) do
        if row.n > 0 then
          local rows = byItem[item]
          if not rows then rows = {}; byItem[item] = rows end
          rows[#rows + 1] = { m = giver, day = row.day, n = row.n }
        end
      end
    end
  end
  S.merged, S.mine, S.byItem, S.fixes, S.goldFix = merged, mine, byItem, fixes, goldFix
  derived, derivedKey = S, key
  return S
end

-- Who supplied an item in the days up to a time (now, without one; the last 30
-- days, without a number): { { name, n } }, most first.
function Flowers:GiversOf(item, when, days)
  local last = Flowers.Day(when or Util.Now())
  local first = last - (days or STOCK_DAYS) + 1
  local sum = {}
  for _, row in ipairs(build().byItem[item] or {}) do
    if row.day >= first and row.day <= last then sum[row.m] = (sum[row.m] or 0) + row.n end
  end
  return ranked(sum)
end

-- Everything supplied in the last 30 days, a row per kind of item:
-- { { id, total, givers = { { name, n } }, material = true for a material } },
-- consumables first, then by name.
function Flowers:Lines(when)
  local out = {}
  local materials = D and D.MATERIALS or {}
  local known = D and D.ITEMS or {}
  for item in pairs(build().byItem) do
    local givers = self:GiversOf(item, when)
    if #givers > 0 then
      local total = 0
      for _, g in ipairs(givers) do total = total + g.n end
      out[#out + 1] = { id = item, total = total, givers = givers, sort = itemName(item),
        material = (materials[item] ~= nil and known[item] == nil) or nil }
    end
  end
  table.sort(out, function(a, b)
    if (a.material or false) ~= (b.material or false) then return not a.material end
    if a.sort ~= b.sort then return a.sort < b.sort end
    return a.id < b.id
  end)
  return out
end

-- Gold, its own line: who put gold into the bank over the last 30 days (the
-- bank's own money log, as the Treasury reads it) with the officers'
-- corrections: { { name, n = copper } }, most first.
function Flowers:Gold()
  local sum = {}
  local Bank = HSQ.Bank
  local ok, g = pcall(function() return Bank and Bank.Gold and Bank:Gold() end)
  for name, copper in pairs(ok and type(g) == "table" and type(g.net) == "table" and g.net or {}) do
    if type(copper) == "number" and copper > 0 and isMember(name) then sum[name] = copper end
  end
  local now = Util.Now()
  for name, list in pairs(build().goldFix) do
    for _, x in ipairs(list) do
      if now - x.t < STOCK_DAYS * DAY then sum[name] = (sum[name] or 0) + x.n * 10000 end
    end
  end
  return ranked(sum)
end

-- "120g" (or the smaller coins under one gold).
function Flowers.GoldText(copper)
  copper = math.floor(math.max(0, copper or 0))
  local g = math.floor(copper / 10000)
  if g >= 1 then return string.format("%dg", g) end
  return string.format("%ds %dc", math.floor(copper / 100), copper % 100)
end

-- What the Flowers tab shows for this giver and item (0 = gold, in whole gold).
function Flowers:AmountOf(name, item)
  local list = item == 0 and self:Gold() or self:GiversOf(item)
  for _, g in ipairs(list) do
    if g.name == name then return item == 0 and math.floor(g.n / 10000) or g.n end
  end
  return 0
end

-- The officers' corrections, newest first: { { t, by, m, i, n } }, at most `max`.
function Flowers:Corrections(max)
  local fixes, out = build().fixes, {}
  for k = #fixes, math.max(1, #fixes - (tonumber(max) or 30) + 1), -1 do out[#out + 1] = fixes[k] end
  return out
end

function Flowers:CanCorrect()
  return HSQ.Permissions:Can(RIGHT) and true or false
end

-- An officer sets what a giver supplied of an item (0 = gold, in whole gold),
-- as the Flowers tab shows it: a new giver, another amount, or 0 to take the
-- line off. Their name and the time are on the record.
function Flowers:SetAmount(name, item, amount)
  if not self:CanCorrect() then return nil, L["Only those who run the guild store can correct this list."] end
  if not canShare() then return nil, L["Confirm what you share first (Settings, Privacy)."] end
  item, amount = tonumber(item), tonumber(amount)
  if not (whole(item, 0, MAX_ITEM) and whole(amount, 0, MAX_COUNT)) then
    return nil, L["An amount is a whole number from 0 to 100000."]
  end
  local who = type(name) == "string" and (isMember(name) and name or Members:Resolve(name)) or nil
  if not who or not isMember(who) then return nil, L["Type a guild member's name."] end
  local delta = amount - self:AmountOf(who, item)
  if delta == 0 then return true end
  local e = Ledger:Add("flowerfix", { i = item, m = who, n = delta })
  if not e then return nil, L["That correction could not be written."] end
  return e
end

---------------------------------------------------------------------------
-- Hand-outs: what members received from the guild
---------------------------------------------------------------------------
local function author(e) return e and Ledger.Author(e.c) or nil end

local function storeNames()
  local names = {}
  for _, e in pairs(Ledger:Latest("storeitem", "id")) do
    if type(e.d.name) == "string" then names[e.d.id] = e.d.name end
  end
  return names
end

-- Every hand-out: { key, kind = "supplies" | "bank" | "store" | "craft" | "contract",
--   to = who received, t, items = { [item] = count } or what = a text, qty,
--   by = { [who handed it over] = true } or helpers = { names } }.
local function handouts()
  local S = build()
  if S.handouts then return S end
  local list, byKey, delivered = {}, {}, {}
  local function add(h)
    -- (a key a thanks record could not carry is no hand-out: an id with a space, or far too long)
    if type(h.to) ~= "string" or type(h.t) ~= "number" or not validKey(h.key) then return nil end
    local k = h.to .. "\1" .. h.key
    if byKey[k] then return nil end
    list[#list + 1] = h
    byKey[k] = h
    return h
  end
  -- the Consumable Manager's deliveries: one hand-out per receiver and bank day
  local Q = HSQ.Quartermaster
  local okQ, gives = pcall(function() return Q and Q.Deliveries and Q:Deliveries(100000) or {} end)
  gives = okQ and type(gives) == "table" and gives or {}
  for k = #gives, 1, -1 do -- oldest first
    local g = gives[k]
    if type(g) == "table" and type(g.to) == "string" and type(g.t) == "number" and type(g.items) == "table" then
      local day = Flowers.Day(g.t)
      local key = "s:" .. day
      local h = byKey[g.to .. "\1" .. key] or add({ key = key, kind = "supplies", to = g.to, t = g.t, items = {}, by = {}, day = day })
      if h then
        if g.t > h.t then h.t = g.t end
        if g.by then h.by[g.by] = true end
        local ofDay = delivered[day]
        if not ofDay then ofDay = { t = g.t, items = {} }; delivered[day] = ofDay end
        if g.t > ofDay.t then ofDay.t = g.t end
        for id, n in pairs(g.items) do
          if whole(id, 1, MAX_ITEM) and type(n) == "number" and n > 0 then
            h.items[id] = (h.items[id] or 0) + n
            ofDay.items[id] = (ofDay.items[id] or 0) + n
          end
        end
      end
    end
  end
  -- bank requests an officer marked as given
  local done, seen = Ledger:Latest("bankreqdone", "id"), {}
  for _, e in ipairs(Ledger:Entries("bankreq")) do
    local d = e.d
    local fin = done[d.id]
    if not seen[d.id] and fin and fin.d.status == "given" and whole(d.item, 1, MAX_ITEM) then
      seen[d.id] = true
      add({ key = "b:" .. d.id, kind = "bank", to = d.name, t = fin.t,
        items = { [d.item] = math.max(1, math.floor(tonumber(d.count) or 1)) }, by = { [author(fin) or ""] = true } })
    end
  end
  -- store orders an officer filled
  local Crowns = HSQ.Crowns
  local okO, orders = pcall(function() return Crowns and Crowns.Orders and Crowns:Orders() or {} end)
  if okO and type(orders) == "table" then
    local filled, names = Ledger:Latest("orderdone", "id"), storeNames()
    for _, o in ipairs(orders) do
      local fin = filled[o.id]
      if o.status == "filled" and fin and type(o.id) == "string" then
        local shown = names[o.item] or L["A store reward"]
        add({ key = "o:" .. o.id, kind = "store", to = o.name, t = fin.t, what = shown, qty = o.qty,
          by = { [author(fin) or ""] = true } })
      end
    end
  end
  -- crafting orders and contracts: the poster received, the helpers gave
  local Contracts = HSQ.Contracts
  local function jobs(fn, kind, prefix, field)
    local ok, all = pcall(function() return Contracts and Contracts[fn] and Contracts[fn](Contracts) or {} end)
    for _, c in ipairs(ok and type(all) == "table" and all or {}) do
      if (c.status == "done" or c.status == "paid") and type(c.helpers) == "table" and type(c.id) == "string" then
        local text = type(c[field]) == "string" and c[field] or ""
        add({ key = prefix .. c.id, kind = kind, to = c.by, t = c.doneAt or c.t, what = text, helpers = c.helpers })
      end
    end
  end
  jobs("CraftOrders", "craft", "c:", "what")
  jobs("All", "contract", "k:", "title")
  table.sort(list, function(a, b)
    if a.t ~= b.t then return a.t > b.t end
    if a.to ~= b.to then return a.to < b.to end
    return a.key < b.key
  end)
  S.handouts, S.byKey, S.delivered = list, byKey, delivered
  return S
end

-- One hand-out of a member (mine, without a name), or nil.
function Flowers:Handout(name, key)
  name = name or Members.me
  if type(name) ~= "string" or type(key) ~= "string" then return nil end
  return handouts().byKey[name .. "\1" .. key]
end

-- May I see what this member received? The receiver and officers; everyone
-- once an officer has opened it to the guild.
function Flowers:CanSeeReceived(name)
  if name ~= nil and name == Members.me then return true end
  local P = HSQ.Permissions
  if P:Can(RIGHT) or P:Can("officer.view") then return true end
  local S = HSQ.Supplies
  if S and S.CanEdit and S:CanEdit() then return true end
  return self:Config().open == true
end

-- The hand-outs I may see, newest first; with a name, that member's only.
function Flowers:Received(name, max)
  local out = {}
  max = tonumber(max) or 200
  local all = name == nil and self:CanSeeReceived(nil)
  for _, h in ipairs(handouts().handouts) do
    if #out >= max then break end
    if (name ~= nil and h.to == name and self:CanSeeReceived(name)) or (name == nil and (all or h.to == Members.me)) then
      out[#out + 1] = h
    end
  end
  return out
end

-- The givers of a hand-out:
--   list  = { { name, n } }                    who supplied the items, most first
--   mats  = { { name, n, items = { { id, n } } } }   who supplied the materials
--   hands = { names }   who handed it over, made it or helped (used when nobody
--                       is known to have supplied it, and for orders and contracts)
--   all   = set of every name above: the members a thanks reaches
function Flowers:GiversFor(h)
  if type(h) ~= "table" then return { list = {}, mats = {}, hands = {}, all = {} } end
  if h.givers then return h.givers end
  local out = { list = {}, mats = {}, hands = {}, all = {} }
  if h.items then
    local sum, matIds = {}, {}
    for id in pairs(h.items) do
      for _, g in ipairs(self:GiversOf(id, h.t)) do sum[g.name] = (sum[g.name] or 0) + g.n end
      local recipe = D and D.RECIPES and D.RECIPES[id]
      for _, m in ipairs(recipe and recipe.mats or {}) do matIds[m[1]] = true end
    end
    out.list = ranked(sum)
    local matSum, matOf = {}, {}
    for id in pairs(matIds) do
      for _, g in ipairs(self:GiversOf(id, h.t)) do
        matSum[g.name] = (matSum[g.name] or 0) + g.n
        local items = matOf[g.name]
        if not items then items = {}; matOf[g.name] = items end
        items[#items + 1] = { id = id, n = g.n }
      end
    end
    out.mats = ranked(matSum)
    for _, g in ipairs(out.mats) do
      g.items = matOf[g.name]
      table.sort(g.items, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.id < b.id
      end)
    end
  end
  if #out.list == 0 and #out.mats == 0 then
    local names = {}
    for name in pairs(h.by or {}) do if isMember(name) then names[#names + 1] = name end end
    local seen = {}
    for _, name in ipairs(h.helpers or {}) do
      if type(name) == "string" and not seen[name] and isMember(name) then seen[name] = true; names[#names + 1] = name end
    end
    table.sort(names)
    out.hands = names
  end
  for _, g in ipairs(out.list) do out.all[g.name] = true end
  for _, g in ipairs(out.mats) do out.all[g.name] = true end
  for _, name in ipairs(out.hands) do out.all[name] = true end
  h.givers = out
  return out
end

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
local function joined(parts, max)
  max = max or 6
  local n = #parts
  if n == 0 then return "" end
  if n == 1 then return parts[1] end
  if n > max then
    return string.format(L["%s and %d more"], table.concat(parts, ", ", 1, max), n - max)
  end
  return string.format(L["%s and %s"], table.concat(parts, ", ", 1, n - 1), parts[n])
end

-- "Neo Andersons (10), Trinity Moss (10) and a guildmate (5)" from
-- { { name, n, detail } }: a giver who is not named counts as "a guildmate".
-- unit: written after the sum of those who are not named ("g" for gold).
function Flowers:NamesText(list, max, unit)
  local parts, hidden, hiddenSum = {}, 0, 0
  for _, g in ipairs(list or {}) do
    local name = type(g) == "table" and g.name or g
    local n = type(g) == "table" and g.n or nil
    if self:Named(name) then
      local inside = type(g) == "table" and g.detail or (n and tostring(n)) or nil
      parts[#parts + 1] = inside and (name .. " (" .. inside .. ")") or name
    else
      hidden, hiddenSum = hidden + 1, hiddenSum + (n or 0)
    end
  end
  if hidden > 0 then
    local who = Util.Plural(hidden, L["a guildmate"], L["%d guildmates"])
    parts[#parts + 1] = hiddenSum > 0 and (who .. " (" .. hiddenSum .. (unit or "") .. ")") or who
  end
  return joined(parts, max)
end

-- "2 Flask of the Titans, 4 Elixir of the Mongoose" from { [item] = count }.
function Flowers.ItemsText(items)
  local rows = {}
  for id, n in pairs(items or {}) do rows[#rows + 1] = { id = id, n = n, name = itemName(id) } end
  table.sort(rows, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  local parts = {}
  for i, r in ipairs(rows) do parts[i] = r.n .. " " .. r.name end
  return table.concat(parts, ", ")
end

-- What a hand-out was: "2 Flask of the Titans", "Guild tabard", "Help me with Scholomance".
function Flowers:WhatText(h)
  if h.items then return Flowers.ItemsText(h.items) end
  local what = (type(h.what) == "string" and h.what ~= "") and h.what or L["Unknown item"]
  if h.kind == "store" and (tonumber(h.qty) or 1) > 1 then return h.qty .. " " .. what end
  return what
end

-- Who it came from, as a sentence: "Supplied by Neo Andersons (10) and Trinity
-- Moss (10); materials: Lia Dawnwhisper (40 Gromsblood)."
function Flowers:GiversText(h)
  local g = self:GiversFor(h)
  local mats = {}
  for _, m in ipairs(g.mats) do
    local parts = {}
    for i = 1, math.min(2, #m.items) do parts[i] = m.items[i].n .. " " .. itemName(m.items[i].id) end
    mats[#mats + 1] = { name = m.name, n = m.n, detail = table.concat(parts, ", ") }
  end
  -- (a giver who is not named shows the sum, never which materials)
  if #g.list > 0 and #mats > 0 then
    return string.format(L["Supplied by %s; materials: %s."], self:NamesText(g.list), self:NamesText(mats, 4))
  elseif #g.list > 0 then
    return string.format(L["Supplied by %s."], self:NamesText(g.list))
  elseif #mats > 0 then
    return string.format(L["Materials from %s."], self:NamesText(mats, 4))
  elseif #g.hands > 0 then
    if h.kind == "craft" then return string.format(L["Made by %s."], self:NamesText(g.hands)) end
    if h.kind == "contract" then return string.format(L["Helped by %s."], self:NamesText(g.hands)) end
    return string.format(L["Handed over by %s."], self:NamesText(g.hands))
  end
  return L["Nobody is known to have supplied this yet."]
end

-- The notice a receiver reads.
function Flowers:NoticeText(h)
  return string.format(L["Your %s came from the guild."], self:WhatText(h)) .. " " .. self:GiversText(h)
end

---------------------------------------------------------------------------
-- Thanks
---------------------------------------------------------------------------
-- { to = [name] = { { t, from, h } }, done = [from \1 key] = time }
local function thanks()
  local S = handouts()
  if S.thanks then return S.thanks end
  local T = { to = {}, done = {} }
  for _, e in ipairs(Ledger:Entries("flowerthx")) do
    local from = author(e)
    local k = tostring(from) .. "\1" .. e.d.h
    -- once per receiver and hand-out, and only for a hand-out the records show
    if from and not T.done[k] then
      local h = S.byKey[k]
      if h then
        T.done[k] = e.t
        for name in pairs(Flowers:GiversFor(h).all) do
          if name ~= from then -- never oneself
            local list = T.to[name]
            if not list then list = {}; T.to[name] = list end
            list[#list + 1] = { t = e.t, from = from, h = h }
          end
        end
      end
    end
  end
  S.thanks = T
  return T
end

function Flowers:HasThanked(name, key)
  name = name or Members.me
  return name ~= nil and thanks().done[name .. "\1" .. tostring(key)] ~= nil
end

-- How many members a thanks for this hand-out would reach (never me).
function Flowers:ThankCount(h)
  local n = 0
  for name in pairs(self:GiversFor(h).all) do if name ~= h.to then n = n + 1 end end
  return n
end

-- Say thanks for one of my hand-outs: one record, reaching every giver of it.
function Flowers:Thank(key)
  local me = Members.me
  if not canShare() then return nil, L["Confirm what you share first (Settings, Privacy)."] end
  local h = self:Handout(me, key)
  if not h then return nil, L["That is not something the guild handed you."] end
  if self:HasThanked(me, key) then return nil, L["You already said thanks for this."] end
  if self:ThankCount(h) == 0 then return nil, L["There is nobody to thank for this one."] end
  local e = Ledger:Add("flowerthx", { h = key })
  if not e then return nil, L["Your thanks could not be written."] end
  return e
end

-- How often this member was thanked, since a time (ever, without one).
function Flowers:ThanksOf(name, from, to)
  local n = 0
  for _, x in ipairs(thanks().to[name] or {}) do
    if (not from or x.t >= from) and (not to or x.t <= to) then n = n + 1 end
  end
  return n
end

-- The count a page may show for this member: nil when it is not mine to see
-- (a giver who is "a guildmate" keeps it to themselves).
function Flowers:ThanksShown(name)
  if type(name) ~= "string" then return nil end
  if name ~= Members.me and not self:Named(name) then return nil end
  return self:ThanksOf(name)
end

-- "Thanked 14 times", or nil when there is nothing to show.
function Flowers:ThankedText(name)
  local n = self:ThanksShown(name)
  if not n or n <= 0 then return nil end
  return Util.Plural(n, L["Thanked 1 time"], L["Thanked %d times"])
end

---------------------------------------------------------------------------
-- The Providers board
---------------------------------------------------------------------------
Flowers.PERIODS = { "week", "month", "ever" }

-- period: "week" (since Monday), "month" (the last 30 days) or "ever".
-- sort: "items" or "thanks". Rows { name, items, kinds, orders, contracts,
-- thanks }, only members who are named; second value: how many givers are not.
function Flowers:Board(period, sort)
  local now = Util.Now()
  local from
  if period == "week" then
    local Crowns = HSQ.Crowns
    from = Crowns and Crowns.WeekStart and Crowns.WeekStart(now) or (now - 7 * DAY)
  elseif period == "month" then
    from = now - 30 * DAY
  end
  local firstDay = from and Flowers.Day(from) or nil
  local rows = {}
  local function row(name)
    local r = rows[name]
    if not r then r = { name = name, items = 0, kinds = 0, orders = 0, contracts = 0, thanks = 0 }; rows[name] = r end
    return r
  end
  local S = handouts()
  for _, list in pairs(S.byItem) do
    local had = {}
    for _, x in ipairs(list) do
      if not firstDay or x.day >= firstDay then
        local r = row(x.m)
        r.items = r.items + x.n
        if not had[x.m] then had[x.m] = true; r.kinds = r.kinds + 1 end
      end
    end
  end
  for _, h in ipairs(S.handouts) do
    if (h.kind == "craft" or h.kind == "contract") and (not from or h.t >= from) then
      local seen = {}
      for _, name in ipairs(h.helpers or {}) do
        if type(name) == "string" and not seen[name] and isMember(name) and name ~= h.to then
          seen[name] = true
          local r = row(name)
          if h.kind == "craft" then r.orders = r.orders + 1 else r.contracts = r.contracts + 1 end
        end
      end
    end
  end
  for name in pairs(thanks().to) do
    local n = self:ThanksOf(name, from)
    if n > 0 and isMember(name) then row(name).thanks = n end
  end
  local out, hidden = {}, 0
  for name, r in pairs(rows) do
    if r.items + r.orders + r.contracts + r.thanks > 0 then
      if self:Named(name) then out[#out + 1] = r else hidden = hidden + 1 end
    end
  end
  table.sort(out, function(a, b)
    if sort == "thanks" and a.thanks ~= b.thanks then return a.thanks > b.thanks end
    if a.items ~= b.items then return a.items > b.items end
    local ja, jb = a.orders + a.contracts, b.orders + b.contracts
    if ja ~= jb then return ja > jb end
    if a.thanks ~= b.thanks then return a.thanks > b.thanks end
    return a.name < b.name
  end)
  return out, hidden
end

---------------------------------------------------------------------------
-- The guild's two switches
---------------------------------------------------------------------------
-- { open = may everyone see who received what, alert = "auto" | "hand" | "off" }
function Flowers:Config()
  local cfg = { open = false, alert = "hand" }
  for _, e in ipairs(Ledger:Entries("flowercfg")) do
    if e.d.open ~= nil then cfg.open = e.d.open end
    if e.d.alert ~= nil then cfg.alert = e.d.alert end
  end
  return cfg
end

local function setCfg(d, same)
  if not HSQ.Permissions:Can(RIGHT) then return nil, L["Only those who run the guild store can change this."] end
  if not canShare() then return nil, L["Confirm what you share first (Settings, Privacy)."] end
  if same then return true end
  return Ledger:Add("flowercfg", d)
end

function Flowers:SetOpen(on)
  on = on and true or false
  return setCfg({ open = on }, self:Config().open == on)
end

function Flowers:SetAlert(mode)
  if not Flowers.ALERT_LABEL[mode] then return nil end
  return setCfg({ alert = mode }, self:Config().alert == mode)
end

---------------------------------------------------------------------------
-- Raid night: who supplied tonight
---------------------------------------------------------------------------
-- Tonight's consumables, for whoever sends the alert: everything on the supply
-- plan and everything handed out today. Without either: the raid consumables
-- (the checklist's items) somebody supplied in the last 30 days.
function Flowers:TonightItems()
  local set = {}
  local Q = HSQ.Quartermaster
  local ok, per = pcall(function() return Q and Q.PerNight and Q:PerNight() or {} end)
  for id in pairs(ok and type(per) == "table" and per or {}) do if whole(id, 1, MAX_ITEM) then set[id] = true end end
  local today = handouts().delivered[Flowers.Day(Util.Now())]
  for id in pairs(today and today.items or {}) do set[id] = true end
  if next(set) == nil then
    -- no plan and nothing handed out yet: the raid consumables the guild was given lately
    local known = D and D.ITEMS or {}
    for id in pairs(build().byItem) do
      if known[id] and #self:GiversOf(id) > 0 then set[id] = true end
    end
  end
  local out = {}
  for id in pairs(set) do out[#out + 1] = id end
  table.sort(out)
  while #out > MAX_NIGHT_ITEMS do out[#out] = nil end
  return out
end

-- The alert records that count, oldest first: { t, by, items, raid }.
local function nights()
  local S = build()
  if S.nights then return S.nights end
  local out = {}
  for _, e in ipairs(Ledger:Entries("flowernight")) do
    local by = author(e)
    if mayAnnounce(by, e.t, e.d) then out[#out + 1] = { t = e.t, by = by, items = e.d.i, raid = e.d.r } end
  end
  S.nights = out
  return out
end

-- Who supplied these items up to that time, added up: givers { { name, n } }
-- and materials givers { { name, n } }.
function Flowers:SuppliersOf(items, when)
  local sum, matSum, matIds = {}, {}, {}
  for _, id in ipairs(items or {}) do
    for _, g in ipairs(self:GiversOf(id, when)) do sum[g.name] = (sum[g.name] or 0) + g.n end
    local recipe = D and D.RECIPES and D.RECIPES[id]
    for _, m in ipairs(recipe and recipe.mats or {}) do matIds[m[1]] = true end
  end
  for id in pairs(matIds) do
    for _, g in ipairs(self:GiversOf(id, when)) do matSum[g.name] = (matSum[g.name] or 0) + g.n end
  end
  return ranked(sum), ranked(matSum)
end

-- The raid night of one bank day, or nil when nothing was announced or handed
-- out: { day, t, by = who sent the alert or nil, announced, items = { ids },
-- givers = { { name, n } }, mats = { { name, n } } }.
function Flowers:NightOf(day)
  local S = handouts()
  S.nightOf = S.nightOf or {}
  local hit = S.nightOf[day]
  if hit ~= nil then return hit or nil end
  local set, t, by, announced = {}, nil, nil, false
  for _, n in ipairs(nights()) do
    if Flowers.Day(n.t) == day then
      for _, id in ipairs(n.items) do set[id] = true end
      t, by, announced = n.t, n.by, true
    end
  end
  local given = S.delivered[day]
  if given then
    for id in pairs(given.items) do set[id] = true end
    if not t or given.t > t then t = given.t end
  end
  local night = false
  if t then
    local items = {}
    for id in pairs(set) do items[#items + 1] = id end
    table.sort(items)
    night = { day = day, t = t, by = by, announced = announced, items = items }
    night.givers, night.mats = self:SuppliersOf(items, t)
  end
  S.nightOf[day] = night
  return night or nil
end

-- The newest raid night between two times that has known givers, or nil.
function Flowers:LastNight(from, to)
  local now = Util.Now()
  to = math.min(tonumber(to) or now, now)
  from = tonumber(from) or (to - 7 * DAY)
  local first = math.max(Flowers.Day(from), Flowers.Day(to) - 60)
  for day = Flowers.Day(to), first, -1 do
    local n = self:NightOf(day)
    if n and (#n.givers > 0 or #n.mats > 0) then return n end
  end
  return nil
end

-- "Tonight's flasks and consumables were supplied by Neo Andersons (20) and
-- Trinity Moss (10). Materials: Lia Dawnwhisper (40)."
function Flowers:NightText(night)
  if not night then return "" end
  local text = ""
  if #night.givers > 0 then
    text = string.format(L["Tonight's flasks and consumables were supplied by %s."], self:NamesText(night.givers, 12))
  end
  if #night.mats > 0 then
    text = text .. (text ~= "" and " " or "") .. string.format(L["Materials: %s."], self:NamesText(night.mats, 8))
  end
  return text
end

function Flowers:CanAnnounce()
  local cur = HSQ.Raids and HSQ.Raids.Current and HSQ.Raids:Current()
  return mayAnnounce(Members.me, Util.Now(), cur and { r = cur.id } or nil)
end

-- Send the raid-night alert: one record naming tonight's consumables. Every
-- client grouped with me shows who supplied them, inside the addon.
function Flowers:Announce(raidId)
  if not self:CanAnnounce() then return nil, L["You may not send the raid-night alert."] end
  if not canShare() then return nil, L["Confirm what you share first (Settings, Privacy)."] end
  if self:Config().alert == "off" then return nil, L["The raid-night alert is switched off."] end
  local now = Util.Now()
  local list = nights()
  for k = #list, 1, -1 do
    if list[k].by == Members.me then
      if now - list[k].t < ALERT_EVERY then return nil, L["You sent the alert a moment ago."] end
      break
    end
  end
  local items = self:TonightItems()
  if #items == 0 then return nil, L["Nothing to announce: there is no supply plan and nothing was handed out today."] end
  local givers, mats = self:SuppliersOf(items, now)
  if #givers == 0 and #mats == 0 then
    return nil, L["Nobody is known to have supplied tonight's items yet. Open the guild bank so its log is read."]
  end
  local cur = HSQ.Raids and HSQ.Raids.Current and HSQ.Raids:Current()
  raidId = raidId or (cur and cur.id) or nil
  local e = Ledger:Add("flowernight", { i = items, r = type(raidId) == "string" and raidId or nil })
  if not e then return nil, L["The alert could not be written."] end
  return e
end

---------------------------------------------------------------------------
-- Reading the guild bank's item log (at the banker)
---------------------------------------------------------------------------
local function logName(name)
  local who = Util.FullName(name)
  if not who then return nil end
  return Members:FullNameOf(who) or who
end

local function number(v)
  v = plain(v)
  return type(v) == "number" and v or 0
end

-- The deposits the game's log shows right now: [giver][item][day] = count.
function Flowers:LogNow()
  local out, any = {}, false
  local count, line = _G.GetNumGuildBankTransactions, _G.GetGuildBankTransaction
  if type(count) ~= "function" or type(line) ~= "function" then return out, any end
  local now = Util.Now()
  local tabs = number(call(_G.GetNumGuildBankTabs))
  for tab = 1, math.min(tabs, MAX_TABS) do
    local n = number(call(count, tab))
    for i = 1, math.min(n, 100) do
      local kind, name, link, amount, _, _, years, months, days, hours = call(line, tab, i)
      kind, name, link = plain(kind), plain(name), plain(link)
      if kind == "deposit" and type(name) == "string" and type(link) == "string" then
        local id = HSQ.Items and HSQ.Items.IdFromLink(link)
        local who = logName(name)
        -- (a line months old says too little about its day, and is long past the 30 days)
        if type(id) == "number" and whole(id, 1, MAX_ITEM) and who and validName(who)
          and number(years) == 0 and number(months) == 0 then
          local ago = (number(days) * 24 + number(hours)) * 3600
          local day = Flowers.Day(now - ago)
          amount = number(amount)
          amount = whole(amount, 1, MAX_COUNT) and amount or 1
          local items = out[who]
          if not items then items = {}; out[who] = items end
          local ofItem = items[id]
          if not ofItem then ofItem = {}; items[id] = ofItem end
          ofItem[day] = math.min(MAX_COUNT, (ofItem[day] or 0) + amount)
          any = true
        end
      end
    end
  end
  return out, any
end

-- Write down what the log shows and the guild's records do not hold yet.
-- Returns how many lines were written.
function Flowers:ReadLog()
  if not canShare() then return 0 end
  local F = HSQ.Features
  if F and F.On and not F:On("bank") then return 0 end
  local seen, any = self:LogNow()
  if not any then return 0 end
  local S = build()
  local me = Members.me
  local officer = isOfficer(me)
  local rows = {}
  for giver, items in pairs(seen) do
    -- my own gifts need another witness: there is no use in writing them down myself
    -- (and a name the roster does not know would count for nothing)
    if (officer or giver ~= me) and isMember(giver) then
      for item, days in pairs(items) do
        for day, n in pairs(days) do
          if n > at(S.merged, giver, item, day) and n > at(S.mine, giver, item, day) then
            rows[#rows + 1] = { day, giver, item, n }
          end
        end
      end
    end
  end
  if #rows == 0 then return 0 end
  table.sort(rows, function(a, b)
    if a[1] ~= b[1] then return a[1] > b[1] end
    if a[2] ~= b[2] then return a[2] < b[2] end
    return a[3] < b[3]
  end)
  local written, k = 0, 1
  while k <= #rows and written < 120 do
    local names, index, out = {}, {}, {}
    while k <= #rows and #out < MAX_ROWS do
      local r = rows[k]
      local ix = index[r[2]]
      if not ix then
        if #names >= MAX_NAMES then break end
        names[#names + 1] = r[2]
        ix = #names
        index[r[2]] = ix
      end
      out[#out + 1] = { r[1], ix, r[3], r[4] }
      k = k + 1
    end
    if #out == 0 then break end
    if not Ledger:Add("flowerlog", { by = me, n = names, r = out }) then break end
    written = written + #out
  end
  return written
end

local askedLog = -math.huge
function Flowers:OnBankOpened()
  -- (the game may tell of one opening twice: the logs are asked for once)
  local t = GetTime()
  if t - askedLog < 5 then return end
  askedLog = t
  local tabs = number(call(_G.GetNumGuildBankTabs))
  for tab = 1, math.min(tabs, MAX_TABS) do call(_G.QueryGuildBankLog, tab) end
  C_Timer.After(3, function() pcall(Flowers.ReadLog, Flowers) end)
end

---------------------------------------------------------------------------
-- Notices: to the receiver, to the giver, and the raid-night alert
---------------------------------------------------------------------------
local function saved()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) ~= "table" then return nil end
  if type(char.flowers) ~= "table" then char.flowers = {} end
  return char.flowers
end

local function openTab()
  local MW = HSQ.MainWindow
  if not (MW and MW.Open) then return end
  MW:Open("treasury")
  local page = MW.pages and MW.pages.treasury
  local bar = page and page.body and page.body.tabs
  if bar and bar.Select then bar:Select("flowers") end
end
Flowers.OpenTab = openTab

local function notify(opts)
  local Notify = HSQ.Notify
  if Notify and Notify.Show then Notify:Show(opts) end
end

-- Flowers tells a member what the guild handed them (Be Prepared's own short
-- notice then stays away).
function Flowers:TellsReceiver()
  return HSQ.Notify ~= nil
end

local function sayThanks(key)
  local e, why = Flowers:Thank(key)
  if e then HSQ:Print(L["Thanks sent."]) elseif why then HSQ:Print(why) end
end

-- One notice about what I was handed, with the Say thanks button.
function Flowers:TellReceived(h, items)
  local shown = h
  if items then -- only what is new of a night's hand-out
    shown = { key = h.key, kind = h.kind, to = h.to, t = h.t, items = items, by = h.by }
  end
  local text = self:NoticeText(shown)
  self.lastNotice = { key = h.key, text = text }
  local can = canShare() and not self:HasThanked(Members.me, h.key) and self:ThankCount(h) > 0
  local first = h.items and next(h.items) or nil
  local S = HSQ.Supplies
  notify({ title = L["Flowers"], text = text, long = true,
    icon = (first and S and S.ItemIcon and S.ItemIcon(first)) or "Interface\\Icons\\INV_Misc_Flower_02",
    button = can and { text = L["Say thanks"], onClick = function() sayThanks(h.key) end } or nil,
    onClick = openTab })
end

function Flowers:CheckReceived()
  local s, me = saved(), Members.me
  if not (s and me) then return end
  local now = Util.Now()
  local seen = tonumber(s.seen) or now
  if seen > now + 600 then seen = now end -- a clock that was set back
  local newest = seen
  local S = handouts()
  -- tonight's deliveries: only what is new since the last notice
  local Q = HSQ.Quartermaster
  local ok, gives = pcall(function() return Q and Q.Deliveries and Q:Deliveries(200) or {} end)
  local fresh, key = {}, nil
  for _, g in ipairs(ok and type(gives) == "table" and gives or {}) do
    if g.t <= seen then break end
    if g.t > newest then newest = g.t end
    if g.to == me and g.by ~= me then
      key = key or ("s:" .. Flowers.Day(g.t))
      if key == "s:" .. Flowers.Day(g.t) then
        for id, n in pairs(g.items) do fresh[id] = (fresh[id] or 0) + n end
      end
    end
  end
  local tell = {}
  if key and S.byKey[me .. "\1" .. key] then tell[#tell + 1] = { h = S.byKey[me .. "\1" .. key], items = fresh } end
  for _, h in ipairs(S.handouts) do
    if h.t <= seen then break end
    if h.t > newest then newest = h.t end
    if h.to == me and (h.kind == "bank" or h.kind == "store") and not (h.by and h.by[me]) then tell[#tell + 1] = { h = h } end
  end
  s.seen = newest
  for i = 1, math.min(#tell, 3) do self:TellReceived(tell[i].h, tell[i].items) end
end

local function thanksWords(x)
  local kind = x.h and x.h.kind
  if kind == "supplies" then return string.format(L["%s thanked you for the raid supplies."], x.from) end
  if kind == "craft" then return string.format(L["%s thanked you for filling a crafting order."], x.from) end
  if kind == "contract" then return string.format(L["%s thanked you for your help."], x.from) end
  return string.format(L["%s thanked you for what you gave the guild."], x.from)
end

function Flowers:CheckThanks()
  local s, me = saved(), Members.me
  if not (s and me) then return end
  local now = Util.Now()
  local seen = tonumber(s.thanks) or now
  if seen > now + 600 then seen = now end
  local newest, fresh = seen, {}
  for _, x in ipairs(thanks().to[me] or {}) do
    if x.t > seen then
      fresh[#fresh + 1] = x
      if x.t > newest then newest = x.t end
    end
  end
  s.thanks = newest
  if #fresh == 0 then return end
  local text = #fresh == 1 and thanksWords(fresh[1])
    or Util.Plural(#fresh, L["1 guildmate thanked you."], L["%d guildmates thanked you."])
  self.lastThanks = { n = #fresh, text = text }
  notify({ title = L["Flowers"], text = text .. " " .. Util.Plural(self:ThanksOf(me), L["Thanked 1 time"], L["Thanked %d times"]) .. ".",
    icon = "Interface\\Icons\\INV_Misc_Flower_02", onClick = openTab })
end

-- Am I in a group with this member? (The alert goes to the raid.)
local function groupedWith(name)
  local inGroup = (_G.IsInGroup and _G.IsInGroup()) or (_G.IsInRaid and _G.IsInRaid()) or false
  if name == Members.me then
    return inGroup or (HSQ.Raids ~= nil and HSQ.Raids.Current ~= nil and HSQ.Raids:Current() ~= nil)
  end
  local Raids = HSQ.Raids
  if not inGroup or not (Raids and Raids.GroupRole) then return false end
  local ok, role = pcall(Raids.GroupRole, name)
  if not ok then return false end
  -- names hidden (inside an instance): the game would not say who is in my group
  if role == nil then return true end
  return role ~= false
end
Flowers._groupedWith = groupedWith

function Flowers:CheckNight()
  local s = saved()
  if not s then return end
  local now = Util.Now()
  local seen = tonumber(s.night) or now
  if seen > now + 600 then seen = now end
  local list = nights()
  local n = list[#list]
  if not n or n.t <= seen then
    if s.night == nil then s.night = seen end
    return
  end
  s.night = n.t
  if now - n.t > ALERT_AGE or not groupedWith(n.by) then return end
  local night = self:NightOf(Flowers.Day(n.t))
  local text = self:NightText(night)
  if text == "" then return end
  self.lastAlert = { t = n.t, by = n.by, text = text }
  notify({ title = L["Tonight's flowers"], text = text, long = true,
    icon = "Interface\\Icons\\INV_Misc_Flower_02", onClick = openTab })
end

function Flowers:OnRecords()
  if not (Members.me and HSQ.DB:GuildKey()) then return end
  HSQ.SafeCall(self.CheckReceived, self)
  HSQ.SafeCall(self.CheckThanks, self)
  HSQ.SafeCall(self.CheckNight, self)
end

-- A raid night began on this computer: send the alert when the guild chose
-- "by itself".
function Flowers:OnRaid()
  local s = saved()
  local cur = HSQ.Raids and HSQ.Raids.Current and HSQ.Raids:Current()
  if not (s and cur and type(cur.id) == "string") or s.raid == cur.id then return end
  s.raid = cur.id
  if self:Config().alert ~= "auto" then return end
  local e, why = self:Announce(cur.id)
  self.lastAuto = e and true or why
end

function Flowers:OnEnable()
  HSQ:OnWoW("GUILDBANKFRAME_OPENED", function() Flowers:OnBankOpened() end)
  HSQ:OnWoW("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
    local E = _G.Enum and _G.Enum.PlayerInteractionType
    if E and E.GuildBanker ~= nil and kind == E.GuildBanker then Flowers:OnBankOpened() end
  end)
  HSQ:OnWoW("GUILDBANKLOG_UPDATE", Util.Throttle(function() pcall(Flowers.ReadLog, Flowers) end, 5))
  -- (records arrive in bursts while the guild syncs: one look for all of them)
  HSQ:On("LEDGER_CHANGED", Util.Throttle(function() Flowers:OnRecords() end, 2))
  HSQ:On("RIGHTS_CHANGED", function() rev = rev + 1 end)
  HSQ:On("ROSTER_UPDATED", function(first, diff)
    -- (who is a member is in Members.version; this is for a rank that changed)
    if first or type(diff) ~= "table" or diff.authors then rev = rev + 1 end
  end)
  HSQ:On("RAID_CHANGED", function() HSQ.SafeCall(Flowers.OnRaid, Flowers) end)
  self:OnRecords()
end
