-- The loot log: who got what, from which boss, when and how, for every raid I
-- am in. It is put together from three places and keeps no second copy of any:
--   the guild's award records (Loot/Session.lua): shared, permanent;
--   HSQ.DB.char.lootLog: what I gave out myself, also in raids without the guild;
--   HSQ.DB.char.lootSeen: what I saw in raids other people run: a loot master's
--     announcements, and blue and better items from the loot chat.
-- The last two stay on this PC and are never sent to anybody.
local _, HSQ = ...
local Log = HSQ:NewModule("LootLog")
local L, Util, Items, Ledger, Session, Atlas = HSQ.L, HSQ.Util, HSQ.Items, HSQ.Ledger, HSQ.Session, HSQ.Atlas

Log.KEEP = 1000           -- lines kept in each of my own two lists
Log.GAP = 5 * 3600        -- a longer pause in the same place is another raid night
Log.SAME = 12 * 3600      -- a pick-up and an award of one item belong together this long
Log.TOLD = 600            -- an announcement and the guild's record of it, clocks apart
Log.MIN_QUALITY = 3       -- blue
Log.NAME_BYTES = 120      -- the longest boss or raid name a record carries

Log.rev = 0
local from = {}           -- item id -> { boss, t }: the game said which boss it came from

local function plain(v, kind) if Util.IsSecret(v) or type(v) ~= kind then return nil end return v end
local function name(v) v = plain(v, "string"); return v and v ~= "" and #v <= Log.NAME_BYTES and v or nil end
Log.Name = name

function Log:Touch()
  self.rev = self.rev + 1
  HSQ:Fire("LOOT_LOG_CHANGED")
end

---------------------------------------------------------------------------
-- Where I am, and which boss an item came from
---------------------------------------------------------------------------
-- The place's name in the game's words, and what kind of place it is.
function Log.Place()
  local ok, inst, kind = pcall(_G.GetInstanceInfo)
  inst, kind = ok and name(inst) or nil, ok and plain(kind, "string") or nil
  if inst and (kind == "raid" or kind == "party") then return inst, kind end
  local okZ, zone = pcall(_G.GetRealZoneText)
  return okZ and name(zone) or nil, kind
end

-- The raid a session's items came from, also when they are given out in a city later.
function Log.ZoneFor(s)
  local zone, kind = Log.Place()
  if kind == "raid" then
    if s then s.zone = zone end
    return zone
  end
  local run = HSQ.RaidLoot.run
  return s and s.zone or (run and s and run.sid == s.id and run.zone) or zone
end

-- A raid: inside one, or a raid group at a world boss that just died.
local function raidPlace()
  local zone, kind = Log.Place()
  if kind == "raid" then return zone, true end
  if (kind == nil or kind == "none") and IsInRaid() and Atlas:BossNow() then return zone, true end
  return zone, false
end

-- bags: the item is no longer on a boss, so the last kill says nothing about it.
function Log:BossFor(id, bags)
  if type(id) ~= "number" then return nil end
  local f = from[id]
  if f and GetTime() - f.t < 3600 then return f.boss end
  local kill = Atlas:BossNow()
  if kill and not bags then return name(kill) end
  -- picked up earlier tonight
  local now = Util.Now()
  for _, x in ipairs(HSQ.DB.char.lootSeen or {}) do
    if now - x.t > self.SAME then break end
    if x.item == id and x.boss then return x.boss end
  end
  -- only one boss here drops it, or the last one killed is among those that do
  local here, one, many = Atlas:Current(), nil, false
  if not here then return nil end
  local last = Atlas.lastKill and Atlas.lastKill.name
  for _, s in ipairs(Atlas:Sources(id)) do
    if s.inst == here and s.boss and s.boss ~= Atlas.OTHER then
      if last and (last == s.boss or last == s.bossLabel) then return name(last) end
      many = many or (one ~= nil and one ~= s.bossLabel)
      one = s.bossLabel
    end
  end
  return not many and name(one) or nil
end

---------------------------------------------------------------------------
-- Writing it down
---------------------------------------------------------------------------
local function put(key, x)
  local list = HSQ.DB.char[key] or {}
  HSQ.DB.char[key] = list
  table.insert(list, 1, x)
  while #list > Log.KEEP do table.remove(list) end
  Log:Touch()
  return x
end

-- An item I gave out (Session:Award).
function Log:Add(x) return put("lootLog", x) end

-- My award was taken back.
function Log:Remove(t, to, link)
  for k, x in ipairs(HSQ.DB.char.lootLog or {}) do
    if x.t == t and x.to == to and x.link == link then table.remove(HSQ.DB.char.lootLog, k); self:Touch(); return true end
  end
end

-- A loot master somebody else is said who gets an item (LW), or took it back (LU).
function Log:Told(sid, item, to, why)
  local zone = Log.ZoneFor(Session.current)
  return put("lootSeen", { t = Util.Now(), item = item.id, link = item.link, to = to, why = why, boss = name(item.boss), zone = zone,
    class = HSQ.RaidLoot:ClassOf(to), told = true, sid = sid, i = item.i })
end
function Log:Untold(sid, i)
  for k, x in ipairs(HSQ.DB.char.lootSeen or {}) do
    if x.told and x.sid == sid and x.i == i then table.remove(HSQ.DB.char.lootSeen, k); self:Touch(); return true end
  end
end

-- "X receives loot: [item]." Returns who (my own name for me) and the link.
local patterns
local KEYS = { { "LOOT_ITEM_SELF_MULTIPLE", true }, { "LOOT_ITEM_SELF", true }, { "LOOT_ITEM_MULTIPLE" }, { "LOOT_ITEM" } }
function Log.ForgetPatterns() patterns = nil end -- tests set the game's texts
function Log.Read(text)
  if not patterns then
    patterns = {}
    for _, k in ipairs(KEYS) do
      local p, order = HSQ.Rolls.PatternOf(_G[k[1]])
      if p then patterns[#patterns + 1] = { p = p, order = order, mine = k[2] } end
    end
  end
  local link = Items.LinksIn(text)[1]
  if not link then return nil end
  for _, p in ipairs(patterns) do
    local caps = { text:match(p.p) }
    if caps[1] then
      if p.mine then return HSQ.Members.me, link end
      for i in ipairs(p.order) do
        if caps[i] and not caps[i]:find("|Hitem:", 1, true) and not caps[i]:match("^%d+$") then return Util.FullName(caps[i]), link end
      end
    end
  end
end

-- Not worth a line: food and potions, and what enchanters make of gear.
local function dull(d) return d.classID == 0 or (d.classID == 7 and d.subclassID == 12) end

-- Is this the player who takes the items along for the raid?
local function takesAlong(who)
  if HSQ.Raids.MasterLooter() == who then return true end
  local s = Session.current
  return s ~= nil and not s.practice and s.owner == who and (who == HSQ.Members.me or GetTime() - (s.seen or 0) < Log.SAME)
end

function Log:OnChat(text)
  text = plain(text, "string")
  if not text then return end
  local zone, raid = raidPlace()
  if not raid then return end
  local who, link = Log.Read(text)
  if not who or #link > 400 then return end
  local d = Items.Describe(link)
  if not d.id or dull(d) or (d.quality and d.quality < self.MIN_QUALITY) then return end
  put("lootSeen", { t = Util.Now(), item = d.id, link = link, to = who, boss = self:BossFor(d.id), zone = zone,
    class = HSQ.RaidLoot:ClassOf(who), along = takesAlong(who) or nil })
end

-- The game names the boss of an item; it may come just after the loot chat.
function Log:OnEncounterLoot(enc, id)
  enc, id = plain(enc, "number"), plain(id, "number")
  local boss = enc and id and name(Atlas:EncounterNames()[enc])
  if not boss then return end
  from[id] = { boss = boss, t = GetTime() }
  local changed
  for k, x in ipairs(HSQ.DB.char.lootSeen or {}) do
    if k > 40 or Util.Now() - x.t > 30 then break end
    if x.item == id and not x.told and x.boss ~= boss then x.boss, changed = boss, true end
  end
  for _, d in ipairs(HSQ.RaidLoot:Drops({ wait = true })) do if d.id == id and not d.boss then d.boss = boss end end
  if changed then self:Touch() end
end

---------------------------------------------------------------------------
-- Handed over or not: the master looter's PC knows
---------------------------------------------------------------------------
local function mine(sid, i)
  for _, x in ipairs(HSQ.DB.char.lootLog or {}) do if x.sid == sid and x.i == i then return x end end
end

function Log:SyncRun()
  local run = HSQ.RaidLoot.run
  if not run or run.practice or not run.sid then return end
  local changed
  for _, d in pairs(run.drops) do
    if d.i and (d.state == "won" or d.state == "given") then
      local owed = d.state == "won" or nil
      if d.logged ~= (owed and "owed" or "done") then
        local x = mine(run.sid, d.i)
        if x then
          d.logged = owed and "owed" or "done"
          if x.owed ~= owed then x.owed, changed = owed, true end
        end
      end
    else d.logged = nil end
  end
  if changed then self:Touch() end
end

-- "It was handed over" for a line of the log.
function Log:HandedOver(e)
  local x = e and e.own
  if not (x and x.owed) then return false end
  local run = HSQ.RaidLoot.run
  if run and run.sid == x.sid then
    for _, d in pairs(run.drops) do if d.i == x.i and d.state == "won" then return HSQ.RaidLoot:MarkGiven(d.k) end end
  end
  x.owed = nil
  self:Touch()
  return true
end

---------------------------------------------------------------------------
-- Reading it
---------------------------------------------------------------------------
-- Every line, newest first: { t, item, link, to, why, price, boss, zone, team,
-- class, owed, guild = a guild record, along = only picked up for the raid, own }.
function Log:Entries()
  local guild = HSQ.DB:GuildKey()
  local stamp = tostring(guild) .. ":" .. tostring(Ledger.version) .. ":" .. self.rev
  if self.cache and self.cache.stamp == stamp then return self.cache.list end
  local out, byRef, byItem = {}, {}, {}
  local function add(e)
    out[#out + 1] = e
    e.n = e.guild and #out or -#out -- (in one second: the guild's list is oldest first, mine newest first)
    if not e.along then byItem[e.item] = byItem[e.item] or {}; table.insert(byItem[e.item], e) end
    return e
  end
  -- the nearest award of an item that fits and has no such partner yet
  local function partner(x, within, used, anybody)
    local best
    for _, e in ipairs(byItem[x.item] or {}) do
      local far = math.abs(e.t - x.t)
      if not e[used] and not e.seen and far <= within and (anybody or e.to == x.to) and (not best or far < math.abs(best.t - x.t)) then best = e end
    end
    if best then best[used] = true end
    return best
  end
  if guild then
    for _, e in ipairs(Session.Awards()) do
      local d = e.d
      local r = d.raid and HSQ.Raids:Get(d.raid)
      byRef[e.c .. ":" .. e.s] = add({ t = e.t, item = d.item, link = d.link, to = d.to, why = d.why, price = d.price, team = d.team,
        boss = name(d.boss), zone = name(d.zone) or (r and name(r.zone)) or nil, guild = true })
    end
  end
  for _, x in ipairs(HSQ.DB.char.lootLog or {}) do
    if type(x.item) == "number" and type(x.t) == "number" and type(x.to) == "string" then
      local g = x.ref and byRef[x.ref] or (guild and not x.ref and not x.free and partner(x, 5, "hasOwn")) or nil
      if g then
        g.own, g.owed, g.class, g.boss, g.zone = x, x.owed, x.class, g.boss or x.boss, g.zone or x.zone
      elseif not (x.ref and x.guild == guild) then -- (an officer took that award back)
        add({ t = x.t, item = x.item, link = x.link, to = x.to, why = x.why, price = x.price, boss = x.boss, zone = x.zone, class = x.class,
          owed = x.owed, own = x })
      end
    end
  end
  local seen = HSQ.DB.char.lootSeen or {}
  for _, x in ipairs(seen) do
    if x.told then
      local e = partner(x, self.TOLD, "hasTold")
      if e then e.boss, e.zone, e.class = e.boss or x.boss, e.zone or x.zone, e.class or x.class
      else add({ t = x.t, item = x.item, link = x.link, to = x.to, why = x.why, boss = x.boss, zone = x.zone, class = x.class }) end
    end
  end
  for _, x in ipairs(seen) do
    if not x.told then
      -- the winner taking it, or the master looter taking it along: one line, the award's
      local e = partner(x, self.SAME, "hasSeen") or (x.along and partner(x, self.SAME, "hasAlong", true)) or nil
      if e then e.boss, e.zone, e.class = e.boss or x.boss, e.zone or x.zone, e.class or (e.to == x.to and x.class or nil)
      else
        add({ t = x.t, item = x.item, link = x.link, to = x.to, boss = x.boss, zone = x.zone, class = x.class, along = x.along, seen = true,
          why = x.along and L["Picked up for the raid"] or L["Looted"] })
      end
    end
  end
  table.sort(out, function(a, b) if a.t ~= b.t then return a.t > b.t end return a.n > b.n end)
  self.cache = { stamp = stamp, list = out }
  return out
end

local function low(s) return Atlas.Low(s or "") end
local function fits(e, f)
  return low(e.to):find(f, 1, true) or low(Items.Name(e.link or e.item) or e.link):find(f, 1, true) or low(e.boss):find(f, 1, true)
    or low(e.zone):find(f, 1, true)
end

-- The raid nights, newest first: { key, t, last, zone, team, n, owed, bosses = { { name, items } } },
-- bosses and items in the order things happened, items of no known boss last.
function Log:Nights(filter)
  local f = type(filter) == "string" and low(filter):match("^%s*(.-)%s*$") or ""
  local list, nights = self:Entries(), {}
  for k = #list, 1, -1 do
    local e = list[k]
    if f == "" or fits(e, f) then
      local night
      for i = #nights, math.max(1, #nights - 5), -1 do
        local g = nights[i]
        if e.t - g.last <= self.GAP and (g.zone == e.zone or not g.zone or not e.zone) and (g.team == e.team or not g.team or not e.team) then night = g; break end
      end
      if not night then
        night = { t = e.t, n = 0, owed = 0, bosses = {}, by = {} }
        nights[#nights + 1] = night
      end
      night.last, night.zone, night.team, night.n = e.t, night.zone or e.zone, night.team or e.team, night.n + 1
      if e.owed then night.owed = night.owed + 1 end
      local b = night.by[e.boss or false]
      if not b then
        b = { name = e.boss, items = {} }
        night.by[e.boss or false] = b
        night.bosses[#night.bosses + 1] = b
      end
      b.items[#b.items + 1] = e
    end
  end
  local out = {}
  for i = #nights, 1, -1 do
    local g = nights[i]
    if g.by[false] and #g.bosses > 1 then
      for k, b in ipairs(g.bosses) do if not b.name then table.insert(g.bosses, table.remove(g.bosses, k)); break end end
    end
    g.by, g.key = nil, tostring(g.t) .. ":" .. (g.zone or "")
    out[#out + 1] = g
  end
  return out
end

function Log.NightTitle(g)
  local team = not g.zone and g.team and HSQ.Teams:Get(g.team)
  return (g.zone or team and team.name or L["Raid"]) .. ", " .. date("%d %b %Y", g.t)
end
function Log.BossTitle(b) return b.name or L["Boss not known"] end

-- The rows a window shows: { night = g, open } / { boss = b } / { e = line }.
-- open: night key -> true or false; without a word the newest is open. A search opens all.
function Log:Rows(filter, open)
  local rows, total = {}, 0
  local searching = type(filter) == "string" and filter:find("%S") ~= nil
  for i, g in ipairs(self:Nights(filter)) do
    total = total + g.n
    local is = searching or open[g.key]
    if is == nil then is = i == 1 end
    rows[#rows + 1] = { night = g, open = is and true or false }
    if is then
      for _, b in ipairs(g.bosses) do
        rows[#rows + 1] = { boss = b }
        for _, e in ipairs(b.items) do rows[#rows + 1] = { e = e } end
      end
    end
  end
  return rows, total
end

function Log:OnEnable()
  HSQ:OnWoW("CHAT_MSG_LOOT", function(text) Log:OnChat(text) end)
  HSQ:OnWoW("ENCOUNTER_LOOT_RECEIVED", function(enc, id) Log:OnEncounterLoot(enc, id) end)
  HSQ:On("RAID_LOOT_CHANGED", function() Log:SyncRun() end)
end
