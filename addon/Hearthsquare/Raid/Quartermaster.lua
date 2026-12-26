-- Be Prepared: the Consumable Manager's supply plan, hand-out by trade and stock.
--
-- The supply plan says which member the guild supplies with which items, with a
-- count per raid night. A line is for one member or for a whole raid team (a
-- member's own line wins over their team's). Deliveries and the low-stock
-- levels live beside it. All of it is one kind of guild record ("qmaster"):
--   { a = "p", m = member | g = team id, i = item, n = count }   n = 0 takes the line off
--   { a = "d", to = member, i = { [item] = count } }             one per completed trade
--   { a = "l", i = item, n = level }                              n = 0 clears the level
-- Every client checks every record: its shape when it arrives, and when it is
-- read that its author holds the right "supplies.manage" or was a named
-- Consumable Manager at the record's own time, and that the member is in the guild.
--
-- Hand-out by trade: when a member the guild supplies opens a trade with me (a
-- manager), what they are still owed tonight is put into the trade window from
-- my bags, automatically or by a button (a setting). The addon never accepts a
-- trade. When the game says the trade is complete, what was in the window is
-- written down as delivered. A cancelled trade writes nothing.
--
-- Events fired: QUARTERMASTER_CHANGED (plan, deliveries, levels or the bank
-- reading changed), QUARTERMASTER_TRADE (the trade beside the panel changed).
local _, HSQ = ...
local Quartermaster = HSQ:NewModule("Quartermaster")
local Ledger, L, Util, Settings, Supplies, D = HSQ.Ledger, HSQ.L, HSQ.Util, HSQ.Settings, HSQ.Supplies, HSQ.SupplyData
local Members = HSQ.Members

local KIND = "qmaster"
local RIGHT = Supplies.RIGHT
local MAX_COUNT = Supplies.MAX_COUNT
local MAX_ITEM = 9999999
local MAX_LOW = 99999
local TRADE_SLOTS = 6   -- the seventh slot of the trade window is "will not be traded": never touched
local MAX_PASSES = 6    -- passes of one fill (a split stack arrives in the bags a moment later)
local MAX_SPLITS = 2    -- tries to split a stack for one item in one trade
local MAX_WAITS = 3     -- looks for a split stack to arrive before trying again
local OPEN_WAIT, SETTLE = 0.3, 0.5

Quartermaster.KIND = KIND
Quartermaster.MAX_LOW = MAX_LOW

Settings:Define({
  key = "supplies.handout", category = "general", type = "choice", default = "auto",
  choices = { { value = "auto", label = "Put the items in automatically" }, { value = "button", label = "Show a button" },
    { value = "off", label = "Off" } },
  label = "Hand-out by trade",
  help = "For Consumable Managers. When a member the guild supplies opens a trade with you, Hearthsquare puts the items they are owed into the trade window, or shows a button that does. You always click Trade yourself. What you hand out is recorded in every case.",
})
Settings:Define({
  key = "supplies.lowNotice", category = "notifications", default = true,
  label = "Warn about low guild stock",
  help = "For Consumable Managers. Once per login, a notice lists the raid supplies that are under the low level set for them.",
})

local function whole(n, lo, hi)
  return type(n) == "number" and n >= lo and n <= hi and n == math.floor(n)
end

local function clean(v)
  if Util.IsSecret(v) then return nil end
  return v
end

---------------------------------------------------------------------------
-- The records
---------------------------------------------------------------------------
local function validName(s)
  return type(s) == "string" and s ~= "" and #s <= Util.NAME_MAX and not s:find("%c")
end

local PLAN_KEYS = { a = true, m = true, g = true, i = true, n = true }
local GIVE_KEYS = { a = true, to = true, i = true }
local LOW_KEYS = { a = true, i = true, n = true }
local function only(d, keys)
  for k in pairs(d) do if not keys[k] then return false end end
  return true
end

local function valid(d, author)
  if type(d) ~= "table" then return false end
  if d.a == "p" then
    if not only(d, PLAN_KEYS) or (d.m == nil) == (d.g == nil) then return false end
    if d.m ~= nil and not validName(d.m) then return false end
    if d.g ~= nil and not (type(d.g) == "string" and d.g ~= "" and #d.g <= 24 and not d.g:find("%c")) then return false end
    return whole(d.i, 1, MAX_ITEM) and whole(d.n, 0, MAX_COUNT)
  elseif d.a == "d" then
    if not only(d, GIVE_KEYS) or not validName(d.to) or d.to == author or type(d.i) ~= "table" then return false end
    local kinds = 0
    for id, n in pairs(d.i) do
      kinds = kinds + 1
      if kinds > TRADE_SLOTS or not whole(id, 1, MAX_ITEM) or not whole(n, 1, MAX_COUNT) then return false end
    end
    return kinds > 0
  elseif d.a == "l" then
    return only(d, LOW_KEYS) and whole(d.i, 1, MAX_ITEM) and whole(d.n, 0, MAX_LOW)
  end
  return false
end

-- Members who were ever named a Consumable Manager (by somebody with the right).
local everCache, everVersion
local function everManager(author)
  if everVersion ~= Ledger.version or not everCache then
    everCache, everVersion = {}, Ledger.version
    for _, e in ipairs(Ledger:Entries("supmgr")) do everCache[e.d.name] = true end
  end
  return everCache[author] == true
end

Ledger:RegisterKind(KIND, {
  right = RIGHT,
  validate = valid,
  -- somebody who was ever named a manager may write; whether they were one at
  -- the record's own time is checked when the records are read
  allow = function(author) return everManager(author) end,
})

-- Does a record by this author, written at that time, count?
local function counted(author, t)
  if not author then return false end
  if HSQ.Permissions:Has(author, RIGHT) then return true end
  -- never a named manager: the ledger let the record count on the author's
  -- rank (or an officer's word for somebody demoted since)
  if not everManager(author) then return true end
  return Supplies:IsManager(author, t)
end

local rev = 0 -- goes up when ranks, rights or the roster change (who counts may change with them)
local cache, cacheKey

-- { members = [name][item] = count, teams = [team id][item] = count,
--   low = [item] = level, gives = { { to, items, t, by } } oldest first }
local function read()
  local key = Ledger.version .. ":" .. rev
  if cache and cacheKey == key then return cache end
  local members, teams, low, gives = {}, {}, {}, {}
  for _, e in ipairs(Ledger:Entries(KIND)) do
    local author = Ledger.Author(e.c)
    local d = e.d
    if counted(author, e.t) then
      if d.a == "p" then
        local book, who = teams, d.g
        if d.m ~= nil then book, who = members, d.m end
        local lines = book[who]
        if d.n == 0 then
          if lines then
            lines[d.i] = nil
            if next(lines) == nil then book[who] = nil end
          end
        else
          if not lines then lines = {}; book[who] = lines end
          lines[d.i] = d.n
        end
      elseif d.a == "l" then
        low[d.i] = d.n > 0 and d.n or nil
      elseif d.a == "d" then
        gives[#gives + 1] = { to = d.to, items = d.i, t = e.t, by = author }
      end
    end
  end
  cache, cacheKey = { members = members, teams = teams, low = low, gives = gives }, key
  return cache
end

local function isMe(name)
  return name ~= nil and (name == Members.me or name == Util.UnitName("player"))
end

local function inGuild(name)
  return name ~= nil and (isMe(name) or Members:Get(name) ~= nil)
end

local KIND_ORDER = {}
for i, kind in ipairs(D.KINDS) do KIND_ORDER[kind] = i end
local function byKindName(a, b)
  local ia, ib = D.ITEMS[a.id], D.ITEMS[b.id]
  local ka, kb = KIND_ORDER[ia and ia.kind or "other"] or 99, KIND_ORDER[ib and ib.kind or "other"] or 99
  if ka ~= kb then return ka < kb end
  local na, nb = ia and ia.en or "", ib and ib.en or ""
  if na ~= nb then return na < nb end
  return a.id < b.id
end

-- The raid teams that have lines on the plan and still exist:
-- { { id, label, members = set of names or nil for everyone, lines = [item] = count } }
local function teamList(r)
  local out = {}
  local Teams = HSQ.Teams
  if not (Teams and Teams.Get) then return out end
  for id, lines in pairs(r.teams) do
    local t = Teams:Get(id)
    if t then
      local shown = t.name
      out[#out + 1] = { id = id, label = shown, members = type(t.members) == "table" and t.members or nil, lines = lines }
    end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

-- A member's lines: their teams' (the larger count where two teams give the
-- same item), then their own over those.
local function mergedLines(name, r, teams)
  local out, at = {}, {}
  for _, t in ipairs(teams) do
    if t.members == nil or t.members[name] then
      for id, n in pairs(t.lines) do
        local x = at[id]
        if not x then
          x = { id = id, count = n, team = t.id }
          at[id] = x
          out[#out + 1] = x
        elseif n > x.count then
          x.count, x.team = n, t.id
        end
      end
    end
  end
  for id, n in pairs(r.members[name] or {}) do
    local x = at[id]
    if x then
      x.count, x.team = n, nil
    else
      out[#out + 1] = { id = id, count = n }
    end
  end
  table.sort(out, byKindName)
  return out
end

---------------------------------------------------------------------------
-- Tonight
---------------------------------------------------------------------------
-- A raid night runs from six in the morning (this computer's clock) to the
-- next: the start of the one that time `now` falls in.
function Quartermaster:NightStart(now)
  now = tonumber(now) or Util.Now()
  local ok, t = pcall(date, "*t", now)
  if not ok or type(t) ~= "table" then return now - 16 * 3600 end
  local ok2, start = pcall(time, { year = t.year, month = t.month, day = t.day, hour = 6, min = 0, sec = 0 })
  if not ok2 or type(start) ~= "number" then return now - 16 * 3600 end
  if start > now then start = start - 86400 end
  return start
end

-- Which raid "tonight" means: the raid being recorded right now wins (its
-- place from the zone it started in, its team), even with no event planned or
-- with an event for another place. With no raid running it is the next planned
-- event (Supplies:Tonight). Returns place, bosses, event, team, running.
-- The event is only given when it is for the same place.
function Quartermaster:Tonight()
  local Raids = HSQ.Raids
  local cur = Raids and Raids.Current and Raids:Current()
  if type(cur) == "table" and cur.id then
    local okR, rec = pcall(Raids.Get, Raids, cur.id)
    local zone = okR and type(rec) == "table" and type(rec.zone) == "string" and rec.zone or nil
    local place
    if zone and not Util.IsSecret(zone) then
      local okP, p = pcall(Supplies.PlaceOf, Supplies, { place = zone, title = zone })
      if okP then place = p end
    end
    local planned, bosses, ev = Supplies:Tonight()
    if not place then
      place = planned
    elseif place ~= planned then
      bosses, ev = Supplies:Bosses(place), nil
    end
    return place, bosses, ev, cur.team, true
  end
  local place, bosses, ev = Supplies:Tonight()
  if not place then return nil end
  return place, bosses, ev, type(ev) == "table" and ev.team or nil, false
end

-- What the guild handed each member since a time: [name][item] = count.
local function receivedAll(since)
  local out = {}
  local gives = read().gives
  for i = #gives, 1, -1 do
    local g = gives[i]
    if g.t < since then break end
    local got = out[g.to]
    if not got then got = {}; out[g.to] = got end
    for id, n in pairs(g.items) do got[id] = (got[id] or 0) + n end
  end
  return out
end

-- What the guild handed this member (me, without a name) since a time (tonight,
-- without one): { [item] = count }.
function Quartermaster:Received(name, sinceTime)
  name = Util.FullName(name or Members.me)
  local out = {}
  if not name then return out end
  sinceTime = tonumber(sinceTime) or self:NightStart()
  local mine = isMe(name)
  local gives = read().gives
  for i = #gives, 1, -1 do
    local g = gives[i]
    if g.t < sinceTime then break end
    if g.to == name or (mine and isMe(g.to)) then
      for id, n in pairs(g.items) do out[id] = (out[id] or 0) + n end
    end
  end
  return out
end

-- Every delivery, newest first: { { to, items = [item] = count, t, by } }, at most `max`.
function Quartermaster:Deliveries(max)
  local out = {}
  local gives = read().gives
  for i = #gives, math.max(1, #gives - (tonumber(max) or 50) + 1), -1 do out[#out + 1] = gives[i] end
  return out
end

-- A member's lines of the supply plan (mine, without a name), with tonight's
-- count: { { id, count, team = the raid team the line comes from, received, owed } }.
-- Empty for somebody the guild does not supply, or who is not in the guild.
function Quartermaster:LinesOf(name)
  name = Util.FullName(name or Members.me)
  if not name or not inGuild(name) then return {} end
  local r = read()
  local lines = mergedLines(name, r, teamList(r))
  if #lines == 0 then return lines end
  local got = self:Received(name)
  for _, l in ipairs(lines) do
    l.received = got[l.id] or 0
    l.owed = math.max(0, l.count - l.received)
  end
  return lines
end

-- What this member is still owed tonight, after what was delivered:
-- { { id, count = still owed, plan = per raid night, received, team } }.
function Quartermaster:OwedTo(name)
  local out = {}
  for _, l in ipairs(self:LinesOf(name)) do
    if l.owed > 0 then out[#out + 1] = { id = l.id, count = l.owed, plan = l.count, received = l.received, team = l.team } end
  end
  return out
end

local planCache, planKey
-- The supply plan, a row per member the guild supplies (by name):
--   { member, lines = { { id, count, team, received, owed } }, owed = items still
--     owed tonight, received = items handed out tonight (of the plan) }
function Quartermaster:Plan()
  local since = self:NightStart()
  local key = Ledger.version .. ":" .. rev .. ":" .. tostring(Members.version) .. ":" .. since
  if planCache and planKey == key then return planCache end
  local r = read()
  local teams = teamList(r)
  local names, seen = {}, {}
  local function add(name)
    if name and not seen[name] and inGuild(name) then
      seen[name] = true
      names[#names + 1] = name
    end
  end
  for name in pairs(r.members) do add(name) end
  for _, t in ipairs(teams) do
    if t.members then
      for name in pairs(t.members) do add(name) end
    else
      for name in pairs(Members.byName) do add(name) end
      add(Members.me)
    end
  end
  table.sort(names)
  local got = receivedAll(since)
  local out = {}
  for _, name in ipairs(names) do
    local lines = mergedLines(name, r, teams)
    if #lines > 0 then
      local mine = got[name] or {}
      local owed, received = 0, 0
      for _, l in ipairs(lines) do
        l.received = mine[l.id] or 0
        l.owed = math.max(0, l.count - l.received)
        owed = owed + l.owed
        received = received + math.min(l.received, l.count)
      end
      out[#out + 1] = { member = name, lines = lines, owed = owed, received = received }
    end
  end
  planCache, planKey = out, key
  return out
end

-- The raid teams with lines of their own: { { id, label, everyone, lines = { { id, count } } } }.
function Quartermaster:TeamPlan()
  local out = {}
  for _, t in ipairs(teamList(read())) do
    local lines = {}
    for id, n in pairs(t.lines) do lines[#lines + 1] = { id = id, count = n } end
    table.sort(lines, byKindName)
    local shown = t.label
    out[#out + 1] = { id = t.id, label = shown, everyone = t.members == nil, lines = lines }
  end
  table.sort(out, function(a, b)
    if a.label ~= b.label then return a.label < b.label end
    return a.id < b.id
  end)
  return out
end

-- How many of each item one raid night takes, over everybody on the plan: { [item] = count }.
function Quartermaster:PerNight()
  local out = {}
  for _, row in ipairs(self:Plan()) do
    for _, l in ipairs(row.lines) do out[l.id] = (out[l.id] or 0) + l.count end
  end
  return out
end

---------------------------------------------------------------------------
-- Editing the plan and the low levels
---------------------------------------------------------------------------
-- May this member (me, without a name) run the desk?
function Quartermaster:CanManage(name)
  return Supplies:CanEdit(name) and true or false
end

local function noEdit() return L["You may not change the supply plan."] end
local function badLine() return L["That line is not valid: it needs an item and a count."] end

local function write(d)
  local e, why = Ledger:Add(KIND, d)
  if e then return e end
  if why == "no right" then return nil, noEdit() end
  return nil, badLine()
end

local function setLine(field, who, id, count)
  id, count = tonumber(id), tonumber(count)
  if not (whole(id, 1, MAX_ITEM) and whole(count, 0, MAX_COUNT)) then return nil, badLine() end
  local r = read()
  local book = field == "m" and r.members or r.teams
  local now = book[who] and book[who][id] or 0
  if now == count then return true end
  local d = { a = "p", i = id, n = count }
  d[field] = who
  return write(d)
end

-- A name as typed: the member it means, or nil and why not.
local function resolveMember(name)
  name = type(name) == "string" and Util.FullName(Util.Trim(name)) or nil
  if not name then return nil, L["Type a guild member's name."] end
  if inGuild(name) then return name end
  local lower = name:lower()
  for _, m in ipairs(Members:List()) do
    if type(m.name) == "string" and m.name:lower() == lower then return m.name end
  end
  return nil, string.format(L["%s is not in the guild."], name)
end
Quartermaster.ResolveMember = resolveMember

-- The guild supplies this member with `count` of an item per raid night.
function Quartermaster:SetLine(name, itemId, count)
  if not Supplies:CanEdit() then return nil, noEdit() end
  local who, why = resolveMember(name)
  if not who then return nil, why end
  if not whole(tonumber(count), 1, MAX_COUNT) then return nil, badLine() end
  return setLine("m", who, itemId, count)
end

-- Take an item off a member's own lines (a line from their raid team stays).
function Quartermaster:RemoveLine(name, itemId)
  if not Supplies:CanEdit() then return nil, noEdit() end
  local who = type(name) == "string" and (resolveMember(name) or Util.FullName(Util.Trim(name))) or nil
  if not who then return nil, L["Type a guild member's name."] end
  return setLine("m", who, itemId, 0)
end

local function teamKnown(teamId)
  local Teams = HSQ.Teams
  return type(teamId) == "string" and Teams ~= nil and Teams.Get ~= nil and Teams:Get(teamId) ~= nil
end

-- The same for every member of a raid team.
function Quartermaster:SetTeamLine(teamId, itemId, count)
  if not Supplies:CanEdit() then return nil, noEdit() end
  if not teamKnown(teamId) then return nil, L["That raid team no longer exists."] end
  if not whole(tonumber(count), 1, MAX_COUNT) then return nil, badLine() end
  return setLine("g", teamId, itemId, count)
end

function Quartermaster:RemoveTeamLine(teamId, itemId)
  if not Supplies:CanEdit() then return nil, noEdit() end
  if type(teamId) ~= "string" or teamId == "" or #teamId > 24 then return nil, L["That raid team no longer exists."] end
  return setLine("g", teamId, itemId, 0)
end

-- The low level of an item: under it, the item counts as low stock. 0 clears it.
function Quartermaster:SetLow(itemId, level)
  if not Supplies:CanEdit() then return nil, noEdit() end
  itemId, level = tonumber(itemId), tonumber(level) or 0
  if not (whole(itemId, 1, MAX_ITEM) and whole(level, 0, MAX_LOW)) then
    return nil, L["A low level is a whole number from 0 to 99999."]
  end
  if (read().low[itemId] or 0) == level then return true end
  return write({ a = "l", i = itemId, n = level })
end

function Quartermaster:LowLevel(itemId)
  return read().low[itemId]
end

-- Write down what a member was handed: items = { [item] = count }, at most six kinds.
function Quartermaster:RecordDelivery(name, items)
  if not Supplies:CanEdit() then return nil, noEdit() end
  name = Util.FullName(name)
  if not name or type(items) ~= "table" then return nil, badLine() end
  local copy = {}
  for id, n in pairs(items) do copy[id] = n end
  local d = { a = "d", to = name, i = copy }
  if not valid(d, Members.me) then return nil, badLine() end
  return write(d)
end

---------------------------------------------------------------------------
-- Stock
---------------------------------------------------------------------------
-- What the guild bank held at its last reading: { [item] = count }, and the
-- newest reading { t, by, trusted } (nil when nobody has read the bank yet).
local function bankCounts()
  local counts, reading = {}, nil
  local Bank = HSQ.Bank
  if not (Bank and Bank.Contents) then return counts, reading end
  local ok, tabs = pcall(Bank.Contents, Bank)
  if not ok or type(tabs) ~= "table" then return counts, reading end
  for _, tab in pairs(tabs) do
    if type(tab) == "table" then
      for id, n in pairs(type(tab.items) == "table" and tab.items or {}) do
        if type(id) == "number" and type(n) == "number" then counts[id] = (counts[id] or 0) + n end
      end
      if type(tab.t) == "number" and (not reading or tab.t > reading.t) then
        reading = { t = tab.t, by = tab.by, trusted = tab.trusted and true or false }
      end
    end
  end
  return counts, reading
end

-- When the guild bank was last read and by whom: { t, by, trusted }, or nil.
function Quartermaster:BankReading()
  local _, reading = bankCounts()
  return reading
end

local listedCache, listedKey
-- Every consumable on the guild's lists (the general lists, the boss presets,
-- the supply plan and anything with a low level): a set of item numbers.
local function listedItems()
  local key = Ledger.version .. ":" .. rev
  if listedCache and listedKey == key then return listedCache end
  local set, scopes = {}, {}
  local function take(scope)
    if not scope or scopes[scope] then return end
    scopes[scope] = true
    for _, r in ipairs(Supplies:GuildLines(scope)) do
      if not r.off then set[r.id] = true end
    end
  end
  take(Supplies.ALL)
  for _, class in ipairs(D.CLASSES) do
    for _, role in ipairs(D.RolesOf(class)) do take(Supplies.ClassScope(class, role)) end
  end
  for place, bosses in pairs(D.BOSSES) do
    for boss in pairs(bosses) do take(Supplies.BossScope(place, boss)) end
  end
  for _, e in ipairs(Ledger:Entries("supply")) do
    local scope = type(e.d) == "table" and e.d.s
    if type(scope) == "string" and scope:sub(1, 2) == "b:" then take(scope) end
  end
  local r = read()
  for _, book in ipairs({ r.members, r.teams }) do
    for _, lines in pairs(book) do
      for id in pairs(lines) do set[id] = true end
    end
  end
  for id in pairs(r.low) do set[id] = true end
  listedCache, listedKey = set, key
  return set
end

-- The guild's stock of every consumable on its lists and of their materials:
--   { id, bank = in the guild bank at its last reading, carried = in my bags and
--     my own bank, bags = of those in my bags, total, low = the low level or nil,
--     short = under its level, material = true for a material, perNight = what
--     one raid night takes by the plan, nights = how many nights the stock covers }
-- Low stock first, consumables before materials, then by name.
function Quartermaster:Stock()
  local items = listedItems()
  local bank = bankCounts()
  local low = read().low
  local perNight = self:PerNight()
  local rows, at = {}, {}
  local function add(id, material)
    local row = at[id]
    if row then
      if not material then row.material = nil end
      return
    end
    local bags, own = Supplies.Carried(id)
    bags, own = tonumber(bags) or 0, tonumber(own) or 0
    row = { id = id, bank = bank[id] or 0, carried = bags + own, bags = bags, low = low[id], material = material or nil }
    row.total = row.bank + row.carried
    row.short = row.low ~= nil and row.total < row.low
    local need = perNight[id]
    if need and need > 0 then
      row.perNight = need
      row.nights = math.floor(row.total / need)
    end
    row.sort = Supplies.ItemName(id)
    at[id] = row
    rows[#rows + 1] = row
  end
  for id in pairs(items) do add(id, false) end
  for id in pairs(items) do
    local recipe = D.RECIPES[id]
    for _, m in ipairs(recipe and recipe.mats or {}) do add(m[1], true) end
  end
  table.sort(rows, function(a, b)
    if a.short ~= b.short then return a.short end
    if (a.material or false) ~= (b.material or false) then return not a.material end
    if a.sort ~= b.sort then return a.sort < b.sort end
    return a.id < b.id
  end)
  return rows
end

-- The rows of the stock that are under their low level.
function Quartermaster:LowStock()
  local out = {}
  local bank = bankCounts()
  for id, level in pairs(read().low) do
    local bags, own = Supplies.Carried(id)
    local total = (bank[id] or 0) + (tonumber(bags) or 0) + (tonumber(own) or 0)
    if total < level then out[#out + 1] = { id = id, total = total, low = level, short = true } end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

-- How many raid nights the stock covers given the supply plan, and the item
-- that runs out first. Nil when the plan is empty.
function Quartermaster:NightsCovered()
  local bank = bankCounts()
  local best, limit
  for id, need in pairs(self:PerNight()) do
    if need > 0 then
      local bags, own = Supplies.Carried(id)
      local nights = math.floor(((bank[id] or 0) + (tonumber(bags) or 0) + (tonumber(own) or 0)) / need)
      if not best or nights < best or (nights == best and id < limit) then best, limit = nights, id end
    end
  end
  return best, limit
end

-- "1 Flask of the Titans, 4 Elixir of the Mongoose" from { { id, count } }.
function Quartermaster.ItemsText(list)
  local parts = {}
  for _, x in ipairs(list or {}) do
    parts[#parts + 1] = string.format("%d %s", x.count or 0, Supplies.ItemName(x.id))
  end
  return table.concat(parts, ", ")
end

local function shortNames(rows)
  local names = {}
  for i = 1, math.min(3, #rows) do names[i] = Supplies.ItemName(rows[i].id) end
  local text = table.concat(names, ", ")
  if #rows > 3 then text = string.format(L["%s and %d more"], text, #rows - 3) end
  return text
end

local function openDesk(key)
  local page = HSQ.BePrepared
  if page and page.Open then page:Open(key) end
end

-- One notice per login for a manager, the first time something is under its level.
function Quartermaster:CheckLow()
  if self.lowNoticed or Settings:Get("supplies.lowNotice") == false or not Supplies:CanEdit() then return false end
  local low = self:LowStock()
  if #low == 0 then return false end
  self.lowNoticed = true
  self.lastLowNotice = low
  local Notify = HSQ.Notify
  if Notify and Notify.Show then
    Notify:Show({ title = L["Be Prepared"], text = string.format(L["Guild stock is low: %s."], shortNames(low)),
      icon = Supplies.ItemIcon(low[1].id), onClick = function() openDesk("desk") end })
  end
  return true
end

---------------------------------------------------------------------------
-- A member is told when the guild hands them something
---------------------------------------------------------------------------
local function savedChar()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) ~= "table" then return nil end
  if type(char.quartermaster) ~= "table" then char.quartermaster = {} end
  return char.quartermaster
end

function Quartermaster:CheckDeliveries()
  local s = savedChar()
  if not (s and Members.me) then return end
  local now = Util.Now()
  local seen = tonumber(s.seen) or now
  if seen > now + 600 then seen = now end -- a clock that was set back
  local newest, got, any = seen, {}, false
  local gives = read().gives
  for i = #gives, 1, -1 do
    local g = gives[i]
    if g.t <= seen then break end
    if g.t > newest then newest = g.t end
    if isMe(g.to) and not isMe(g.by) then
      for id, n in pairs(g.items) do got[#got + 1] = { id = id, count = n } end
      any = true
    end
  end
  s.seen = newest
  if not any then return end
  table.sort(got, byKindName)
  self.lastDelivery = got
  -- Flowers tells the member instead, with who supplied it and a way to say thanks
  local Flowers = HSQ.Flowers
  if Flowers and Flowers.TellsReceiver and Flowers:TellsReceiver() then return end
  local Notify = HSQ.Notify
  if Notify and Notify.Show then
    Notify:Show({ title = L["Be Prepared"], text = string.format(L["The guild supplied you: %s."], Quartermaster.ItemsText(got)),
      icon = Supplies.ItemIcon(got[1].id), onClick = function() openDesk("mine") end })
  end
end

---------------------------------------------------------------------------
-- Hand-out by trade
---------------------------------------------------------------------------
local trade -- the trade with a member the guild supplies, while it is open (and a moment after)

local function tradeSlots()
  local n = tonumber(clean(_G.MAX_TRADABLE_ITEMS)) or TRADE_SLOTS
  return math.max(0, math.min(TRADE_SLOTS, math.floor(n)))
end

-- My side of the trade window: { [item] = count }, the free slots in order, and
-- whether the window could be read at all.
local function readWindow()
  local counts, free = {}, {}
  local info, link = _G.GetTradePlayerItemInfo, _G.GetTradePlayerItemLink
  if type(info) ~= "function" then return counts, free, false end
  for slot = 1, tradeSlots() do
    local ok, _, texture, count, _, _, _, _, id = pcall(info, slot)
    if not ok then return {}, {}, false end
    -- (the game says item 0 for an empty place, never nil)
    local known = clean(id)
    if known == 0 or (id == nil and texture == nil) then
      free[#free + 1] = slot
    else
      id, count = clean(id), clean(count)
      if type(id) ~= "number" and type(link) == "function" then
        local ok2, text = pcall(link, slot)
        text = ok2 and clean(text) or nil
        id = type(text) == "string" and tonumber(text:match("item:(%d+)")) or nil
      end
      -- (a slot that holds something unreadable is simply not free)
      if type(id) == "number" then
        counts[id] = (counts[id] or 0) + ((type(count) == "number" and count > 0) and count or 1)
      end
    end
  end
  return counts, free, true
end

-- My bags: every stack { bag, slot, id, count, locked }, and the empty slots of
-- plain bags (a quiver or a herb bag cannot take a split stack).
local function readBags()
  local stacks, empty = {}, {}
  local C = _G.C_Container
  if not (type(C) == "table" and type(C.GetContainerNumSlots) == "function" and type(C.GetContainerItemInfo) == "function") then
    return stacks, empty
  end
  local last = tonumber(clean(_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS)) or tonumber(clean(_G.NUM_BAG_SLOTS)) or 4
  for bag = 0, math.min(last, 12) do
    local ok, n = pcall(C.GetContainerNumSlots, bag)
    n = ok and clean(n) or nil
    if type(n) == "number" and n > 0 then
      local plain = true
      if type(C.GetContainerNumFreeSlots) == "function" then
        local ok2, _, family = pcall(C.GetContainerNumFreeSlots, bag)
        family = ok2 and clean(family) or nil
        if type(family) == "number" and family ~= 0 then plain = false end
      end
      for slot = 1, math.min(n, 200) do
        local ok3, item = pcall(C.GetContainerItemInfo, bag, slot)
        if ok3 and type(item) == "table" then
          local id, count = clean(item.itemID), clean(item.stackCount)
          if type(id) == "number" and not clean(item.isBound) then
            stacks[#stacks + 1] = { bag = bag, slot = slot, id = id, count = type(count) == "number" and count or 1,
              locked = clean(item.isLocked) and true or false }
          end
        elseif ok3 and item == nil and plain then
          empty[#empty + 1] = { bag = bag, slot = slot }
        end
      end
    end
  end
  return stacks, empty
end

-- What to do to get the owed items into the window. Pure: nothing is touched.
--   owed = { { id, count } }, inWindow = { [item] = count already there },
--   stacks = my bags, freeTrade = free trade slots, freeBag = empty bag slots,
--   tried = { [item] = splits already started in this trade }
-- Returns the actions in order ({ bag, slot, id, count } puts a whole stack in;
-- with split = true that many are first split off into an empty bag slot) and
-- what cannot go in now: { { id, count, why } } with why =
--   "stock" (not in my bags), "slots" (the window is full: the next trade),
--   "bags" (no empty bag slot to split a stack into), "split" (being split,
--   follows in a moment), "failed" (the game would not split it).
local function planFill(owed, inWindow, stacks, freeTrade, freeBag, tried)
  local actions, short = {}, {}
  local byItem = {}
  for _, s in ipairs(stacks) do
    if not s.locked and s.count > 0 then
      local list = byItem[s.id]
      if not list then list = {}; byItem[s.id] = list end
      list[#list + 1] = s
    end
  end
  for _, line in ipairs(owed) do
    local still = line.count - (inWindow[line.id] or 0)
    if still > 0 then
      local list = byItem[line.id] or {}
      table.sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
      end)
      -- whole stacks that fit, largest first
      local used = {}
      for i, s in ipairs(list) do
        if freeTrade <= 0 or still <= 0 then break end
        if s.count <= still then
          actions[#actions + 1] = { bag = s.bag, slot = s.slot, id = s.id, count = s.count }
          used[i] = true
          freeTrade = freeTrade - 1
          still = still - s.count
        end
      end
      if still > 0 then
        local have, from = 0, nil
        for i, s in ipairs(list) do
          if not used[i] then
            have = have + s.count
            if s.count > still and (not from or s.count < from.count) then from = s end
          end
        end
        local lacking = math.max(0, still - have)
        if lacking > 0 then short[#short + 1] = { id = line.id, count = lacking, why = "stock" } end
        local rest = still - lacking
        if rest > 0 then
          local why = "failed"
          if freeTrade <= 0 then
            why = "slots"
          elseif from then
            if (tried[line.id] or 0) >= MAX_SPLITS then
              why = "failed"
            elseif freeBag <= 0 then
              why = "bags"
            else
              actions[#actions + 1] = { split = true, bag = from.bag, slot = from.slot, id = line.id, count = rest }
              freeBag = freeBag - 1
              freeTrade = freeTrade - 1
              why = "split"
            end
          end
          short[#short + 1] = { id = line.id, count = rest, why = why }
        end
      end
    end
  end
  return actions, short
end
Quartermaster._planFill = planFill

local function holding()
  local fn = _G.CursorHasItem
  if type(fn) ~= "function" then return false end
  local ok, has = pcall(fn)
  return ok and clean(has) and true or false
end

local function dropCursor()
  if type(_G.ClearCursor) == "function" then pcall(_G.ClearCursor) end
end

-- One stack from my bags into one free trade slot. False when the game refused.
local function place(C, a, slot)
  dropCursor()
  if not pcall(C.PickupContainerItem, a.bag, a.slot) then
    dropCursor()
    return false
  end
  local ok = pcall(_G.ClickTradeButton, slot)
  if holding() then -- still on the cursor: the window did not take it
    dropCursor()
    return false
  end
  return ok
end

-- Split `count` off a stack into an empty bag slot (a split stack cannot go
-- straight into the trade window: it has to be a stack of its own first).
local function split(C, a, dest)
  if not dest or type(C.SplitContainerItem) ~= "function" then return false end
  dropCursor()
  if not pcall(C.SplitContainerItem, a.bag, a.slot, a.count) then
    dropCursor()
    return false
  end
  local ok = pcall(C.PickupContainerItem, dest.bag, dest.slot)
  if holding() then
    dropCursor()
    return false
  end
  return ok
end

local function tell()
  HSQ:Fire("QUARTERMASTER_TRADE")
end

-- Look at the window and my bags: is there anything left that I could put in?
local function assess(t)
  local inWindow, free, readable = readWindow()
  local stacks, empty = readBags()
  local actions, short = planFill(t.owed, inWindow, stacks, #free, #empty, t.splits)
  if readable then
    t.window = inWindow
    if next(inWindow) ~= nil then t.lastFull = inWindow end
  end
  t.left = #actions > 0
  t.short = short
  t.button = t.left and t.mode ~= "off" and (not t.auto or t.needButton == true)
end

local settle
local function settleSoon(t)
  t.settleId = (t.settleId or 0) + 1
  local id = t.settleId
  C_Timer.After(SETTLE, function()
    if t.settleId == id then settle(t) end
  end)
end

-- Did every stack that was put in show up in the window?
local function arrived(t, inWindow)
  for id, n in pairs(t.expect) do
    if (inWindow[id] or 0) < n then return false end
  end
  return true
end

-- Are the stacks that were split off in my bags yet, as stacks of their own?
local function splitsReady(t)
  local stacks = readBags()
  for _, want in ipairs(t.splitting) do
    local found = false
    for _, s in ipairs(stacks) do
      if s.id == want.id and s.count == want.count and not s.locked then found = true break end
    end
    if not found then return false end
  end
  return true
end

-- A moment after a fill: did everything arrive, and is a split stack ready to go in?
settle = function(t)
  if trade ~= t or not t.open then return end
  local inWindow = readWindow()
  t.failed = t.refused or not arrived(t, inWindow)
  if t.splitting and not t.failed and t.passes < MAX_PASSES then
    -- the game needs a moment to make the split stack: wait for it rather than split again
    if t.waits < MAX_WAITS and not splitsReady(t) then
      t.waits = t.waits + 1
      settleSoon(t)
      return
    end
    Quartermaster:FillTrade(true)
    return
  end
  t.splitting = nil
  t.settled = true
  -- automatic did not get everything in: the button takes over at once
  if t.auto and t.failed then t.needButton = true end
  assess(t)
  if t.auto and t.left then
    t.needButton = true
    t.button = t.mode ~= "off"
  end
  tell()
end

-- Put what the trade partner is still owed into the trade window from my bags
-- (what the button calls; the automatic hand-out calls it too). Returns what
-- went in, { { id, count } }, and what could not, { { id, count, why } } (see
-- planFill for `why`). The trade is never accepted here: I click Trade myself.
function Quartermaster:FillTrade(continued)
  local t = trade
  local went = {}
  if not (t and t.open) or t.mode == "off" then return went, {} end
  if continued ~= true then t.passes = 0 end
  t.passes = t.passes + 1
  t.waits = 0
  local C = _G.C_Container
  local inWindow, free, readable = readWindow()
  local stacks, empty = readBags()
  local actions, short = planFill(t.owed, inWindow, stacks, #free, #empty, t.splits)
  local can = readable and type(C) == "table" and type(C.PickupContainerItem) == "function"
    and type(_G.ClickTradeButton) == "function"
  local failed, splitting = false, nil
  local expect, at = {}, {}
  for _, a in ipairs(actions) do
    if not can then
      failed = true
    elseif a.split then
      t.splits[a.id] = (t.splits[a.id] or 0) + 1
      if split(C, a, table.remove(empty)) then
        splitting = splitting or {}
        splitting[#splitting + 1] = { id = a.id, count = a.count }
      else
        failed = true
      end
    else
      local slot = table.remove(free, 1)
      if slot and slot <= TRADE_SLOTS and place(C, a, slot) then
        expect[a.id] = (expect[a.id] or inWindow[a.id] or 0) + a.count
        local x = at[a.id]
        if not x then
          x = { id = a.id, count = 0 }
          at[a.id] = x
          went[#went + 1] = x
        end
        x.count = x.count + a.count
      else
        failed = true
      end
    end
  end
  -- refused = the game said no on the spot; failed = that, or a stack that never showed up
  t.expect, t.refused, t.failed, t.splitting, t.short = expect, failed, failed, splitting, short
  t.settled = false
  if failed and t.auto then
    t.needButton = true -- fall back to the button at once
    t.button = true
  end
  if #actions > 0 and (splitting or next(expect) ~= nil) then
    settleSoon(t)
  else
    t.splitting = nil
    t.settled = true
    assess(t)
    if failed and t.auto then t.button = t.left end
  end
  tell()
  return went, short
end

-- The trade the panel shows, or nil: { partner, owed = { { id, count } } (what
-- they were still owed when the window opened), lines, window = { [item] = count
-- in the window }, short = { { id, count, why } }, mode, auto, needButton,
-- button = show "Put their items in", settled, failed }.
function Quartermaster:Trade()
  local t = trade
  if not (t and t.open) or t.mode == "off" then return nil end
  return t
end

function Quartermaster:OnTradeShow()
  local had = trade ~= nil
  trade = nil
  local partner = Supplies:CanEdit() and Util.UnitName("NPC") or nil
  if not partner or isMe(partner) or not inGuild(partner) then
    if had then tell() end
    return
  end
  local lines = self:LinesOf(partner)
  if #lines == 0 then -- not somebody the guild supplies
    if had then tell() end
    return
  end
  local mode = Settings:Get("supplies.handout")
  if mode ~= "auto" and mode ~= "button" and mode ~= "off" then mode = "auto" end
  local t = { partner = partner, open = true, lines = lines, owed = self:OwedTo(partner), mode = mode,
    window = {}, short = {}, expect = {}, splits = {}, passes = 0, waits = 0, settled = true }
  trade = t
  assess(t)
  if mode == "auto" and #t.owed > 0 then
    t.auto, t.settled, t.button = true, false, false
    -- a moment for the window to be ready
    C_Timer.After(OPEN_WAIT, function()
      if trade == t and t.open then Quartermaster:FillTrade() end
    end)
  end
  tell()
end

-- Something in my side of the window changed (by the addon or by hand).
function Quartermaster:OnTradeItems()
  local t = trade
  if not (t and t.open) then return end
  local inWindow, _, readable = readWindow()
  if readable then
    t.window = inWindow
    if next(inWindow) ~= nil then t.lastFull = inWindow end
  end
  if t.settled then
    -- a stack that showed up late after all is no failure
    if t.failed and not t.refused and readable and arrived(t, inWindow) then t.failed = false end
    assess(t)
  end
  tell()
end

-- I clicked Trade: what is in the window now is what the trade will hand over
-- (the game takes the acceptance back when anything changes after it).
function Quartermaster:OnTradeAccept(mine)
  local t = trade
  if not (t and t.open) or clean(mine) ~= 1 then return end
  local inWindow, _, readable = readWindow()
  if readable then t.accepted = inWindow end
end

function Quartermaster:OnTradeClosed()
  local t = trade
  if not (t and t.open) then return end
  t.open = false
  t.settleId = (t.settleId or 0) + 1
  tell()
  -- "Trade complete." may come a moment after the window closed
  C_Timer.After(5, function()
    if trade == t then trade = nil end
  end)
end

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a = pcall(fn, ...)
  if ok then return a end
  return nil
end

-- What a notice of the game says about a trade: done, cancelled.
-- (Also read by Loot/RaidLoot.lua, which puts won items into the trade.)
function Quartermaster.TradeNotice(kind, text)
  local done, cancelled = false, false
  if not Util.IsSecret(text) and type(text) == "string" then
    done = _G.ERR_TRADE_COMPLETE ~= nil and text == _G.ERR_TRADE_COMPLETE
    cancelled = _G.ERR_TRADE_CANCELLED ~= nil and text == _G.ERR_TRADE_CANCELLED
  end
  if not done and not cancelled and not Util.IsSecret(kind) and type(kind) == "number" then
    local id = clean(call(_G.GetGameMessageInfo, kind))
    done, cancelled = id == "ERR_TRADE_COMPLETE", id == "ERR_TRADE_CANCELLED"
  end
  return done, cancelled
end
Quartermaster.ReadWindow, Quartermaster.Place = readWindow, place

-- The game's own "Trade complete." notice is the only sign a trade went through.
function Quartermaster:OnInfoMessage(kind, text)
  local t = trade
  if not t then return end
  local done, cancelled = Quartermaster.TradeNotice(kind, text)
  if not done and not cancelled then return end
  trade = nil
  t.open = false
  t.settleId = (t.settleId or 0) + 1
  if done then
    -- what was in the window, as far as it is on this member's plan
    local final = t.accepted or t.lastFull or {}
    local items, any = {}, false
    for _, l in ipairs(t.lines) do
      local n = final[l.id]
      if type(n) == "number" and n > 0 then
        items[l.id] = math.min(n, MAX_COUNT)
        any = true
      end
    end
    if any then
      local e = self:RecordDelivery(t.partner, items)
      self.lastRecorded = e and { to = t.partner, items = items } or nil
      if e then
        HSQ:Fire("QUARTERMASTER_CHANGED")
        self:CheckLow()
      end
    end
  end
  tell()
end

---------------------------------------------------------------------------
function Quartermaster:OnEnable()
  HSQ:OnWoW("TRADE_SHOW", function() Quartermaster:OnTradeShow() end)
  HSQ:OnWoW("TRADE_CLOSED", function() Quartermaster:OnTradeClosed() end)
  HSQ:OnWoW("TRADE_PLAYER_ITEM_CHANGED", function() Quartermaster:OnTradeItems() end)
  HSQ:OnWoW("TRADE_ACCEPT_UPDATE", function(mine) Quartermaster:OnTradeAccept(mine) end)
  HSQ:OnWoW("UI_INFO_MESSAGE", function(kind, text) Quartermaster:OnInfoMessage(kind, text) end)
  -- the plan, the deliveries, the levels, the bank's readings and the raid teams live in the guild's records
  local last
  local function recordsChanged()
    local stamp = #Ledger:Entries(KIND) .. ":" .. #Ledger:Entries("banktab") .. ":" .. #Ledger:Entries("bankshare") .. ":" .. #Ledger:Entries("team") .. ":" .. rev
    if stamp == last then return end
    local first = last == nil
    last = stamp
    if not first then HSQ:Fire("QUARTERMASTER_CHANGED") end
    Quartermaster:CheckDeliveries()
  end
  HSQ:On("LEDGER_CHANGED", recordsChanged)
  HSQ:On("RIGHTS_CHANGED", function() rev = rev + 1; recordsChanged() end)
  HSQ:On("ROSTER_UPDATED", function(first, diff)
    if first or type(diff) ~= "table" or diff.authors or (type(diff.left) == "table" and #diff.left > 0) then
      rev = rev + 1
      recordsChanged()
    end
  end)
  HSQ:On("BANK_UPDATED", function()
    HSQ:Fire("QUARTERMASTER_CHANGED")
    Quartermaster:CheckLow()
  end)
  recordsChanged()
  C_Timer.After(15, function() Quartermaster:CheckLow() end)
  C_Timer.After(75, function() Quartermaster:CheckLow() end)
end
