-- Be Prepared: reminders, the check at the ready check and the pull, records and streaks.
--
-- Three parts:
--   * My own reminders (every raider): a card at the ready check, one line at
--     the pull, a notice when a flask, elixir or food buff is about to end.
--   * The check of the raid (the recorder's addon only, see Raid/Raids.lua):
--     it asks the raid ("ZQ"); each raider's own addon answers ("ZA", a whisper
--     to the asker) with how many of each checklist item it carries and which
--     consumable buffs it has up. Raiders without the addon, or with "Share my
--     raid supplies" off, are read from their buffs, outside combat only. What
--     the game hides is "unknown", never "short".
--   * The guild's records: one record per raid night (kind "prep"), written by
--     the recorder when the raid ends and at most a few times before. Every
--     client checks it again when it is read: the author recorded that raid,
--     the record was written during it, the names were in it.
--
-- Who may see who missed what: officers and Consumable Managers always, a
-- raider their own, and whoever the raider's own setting lets in (kind
-- "prepsee", written by the raider alone, like the privacy choices). Streaks
-- are for everyone.
local _, HSQ = ...
local Prepared = HSQ:NewModule("Prepared")
local Ledger, L, Util, Settings = HSQ.Ledger, HSQ.L, HSQ.Util, HSQ.Settings

local MAX_NAMES = 45          -- raiders in one night's record
local MAX_BOSSES = 14         -- bosses with their own line in a night's record
local MAX_MISS = 8            -- things named for one raider
local MAX_BYTES = 1900        -- a night's record stays under the ledger's limit
local ASK_EVERY = 20          -- seconds between two questions to the raid
local ANSWER_EVERY = 15       -- seconds between two answers of mine
local REPORT_FRESH = 600      -- a raider's report counts this long
local BUFFS_FRESH = 180       -- a reading of somebody's buffs counts this long
local JUDGE_AFTER = 10        -- seconds after the pull: the answers are in
local READ_EVERY = 20         -- the recorder looks at the raid's buffs this often
local WRITE_EVERY = 45 * 60   -- the night's record is updated at most this often...
local MAX_WRITES = 4          -- ...and this many times before the raid ends
local GRACE = 3600            -- a record may come this long after its raid ended
local CARD_SECONDS = 35       -- a ready check lasts about this long

local SEE = { none = 0, team = 1, guild = 2 }
local SEE_NAME = { [0] = "none", [1] = "team", [2] = "guild" }
local STATE = { r = "ready", s = "short", u = "unknown" }
local LETTER = { ready = "r", short = "s", unknown = "u" }
local EXPIRING = { flask = true, elixir = true, food = true }

Prepared.STATES = { "ready", "short", "unknown" }

Settings:Define({
  key = "prepared.readyCheck", category = "notifications", default = true,
  label = "Ready check reminder",
  help = "When a ready check starts in a raid and a Required item or buff from your list is missing, a small card names it. It goes away when you press Ready, or when the ready check ends.",
})
Settings:Define({
  key = "prepared.pull", category = "notifications", default = true,
  label = "Reminder at the pull",
  help = "When a boss fight starts in a raid and something Required is missing, one line in chat names it.",
})
Settings:Define({
  key = "prepared.expiry", category = "notifications", default = true,
  label = "Warn when a flask, elixir or food runs out",
  help = "In a raid, a notice when one of the flask, elixir or food buffs from your list is about to end.",
})
Settings:Define({
  key = "prepared.expiryMinutes", category = "notifications", type = "range", min = 1, max = 15, step = 1, default = 5,
  label = "Minutes left when the warning comes",
  help = "How long before a flask, elixir or food buff ends the warning is shown.",
})
Settings:Define({
  key = "prepared.share", category = "privacy", scope = "char", type = "choice", default = "none",
  choices = {
    { value = "none", label = "Nobody else" },
    { value = "team", label = "My raid team" },
    { value = "guild", label = "The whole guild" },
  },
  label = "Who else may see how prepared I was",
  help = "Officers and Consumable Managers always see who missed what on a raid night, and you always see your own. This decides who else may. Everyone sees streaks.",
})

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function whole(n, lo, hi)
  return type(n) == "number" and n >= lo and n <= hi and n == math.floor(n)
end

local function me()
  return HSQ.Members and HSQ.Members.me or nil
end

local function isMember(name)
  local Members = HSQ.Members
  return name ~= nil and Members ~= nil and (name == Members.me or Members:Get(name) ~= nil)
end

-- A game function's plain yes or no (false when the game hides it or has no such function).
local function yes(fn, ...)
  if type(fn) ~= "function" then return false end
  local ok, v = pcall(fn, ...)
  if not ok or Util.IsSecret(v) then return false end
  return v and true or false
end

local function inRaid() return yes(_G.IsInRaid) end
local function inCombat() return yes(_G.InCombatLockdown) end

local function okName(name)
  return type(name) == "string" and name ~= "" and #name <= Util.NAME_MAX and not name:find("[%c;]")
end

-- A text cut to at most `max` bytes, never inside a letter.
local function clip(text, max)
  if #text <= max then return text end
  local cut = max
  while cut > 0 do
    local b = text:byte(cut + 1)
    if not (b and b >= 128 and b < 192) then break end
    cut = cut - 1
  end
  return text:sub(1, cut)
end

local changing = false
local function changed()
  if changing then return end
  changing = true
  HSQ:Fire("PREPARED_CHANGED")
  changing = false
end

---------------------------------------------------------------------------
-- Tokens: what a raider missed, small enough for the guild's records.
--   "13446"  the item is not in their bags (in the count asked)
--   "b13510" the buff of that item, or of one that does the same, is not up
---------------------------------------------------------------------------
-- The item a token speaks of, and whether it is about the buff.
function Prepared.TokenItem(token)
  if type(token) ~= "string" then return nil, false end
  local isBuff = token:sub(1, 1) == "b"
  return tonumber(isBuff and token:sub(2) or token), isBuff
end

function Prepared.TokenText(token)
  local id, isBuff = Prepared.TokenItem(token)
  if not id then return "" end
  local Supplies = HSQ.Supplies
  local name = Supplies and Supplies.ItemName and Supplies.ItemName(id) or string.format(L["Item %d"], id)
  if not isBuff then return name end
  -- a flask is a flask and food is food: any one of them would have done
  local item = Supplies and Supplies.Item and Supplies.Item(id)
  local kind = item and (item.kind == "flask" or item.kind == "food") and Supplies.KIND_LABEL and Supplies.KIND_LABEL[item.kind]
  if kind then name = L[kind] end
  return string.format(L["%s (not active)"], name)
end

-- "Flask (not active), Major Healing Potion and 2 more"
function Prepared.MissingText(tokens, most)
  most = most or 3
  local names = {}
  for i = 1, math.min(most, #(tokens or {})) do
    local t = tokens[i]
    names[i] = type(t) == "table" and t.text or Prepared.TokenText(t)
  end
  local text = table.concat(names, ", ")
  if #tokens > most then text = string.format(L["%s and %d more"], text, #tokens - most) end
  return text
end

local function readTokens(text)
  if type(text) ~= "string" or text == "" or #text > MAX_MISS * 10 then return nil end
  local out, from = {}, 1
  while true do
    local stop = text:find(",", from, true)
    local token = text:sub(from, (stop or #text + 1) - 1)
    if #token > 9 or not token:find("^b?%d+$") then return nil end
    out[#out + 1] = token
    if #out > MAX_MISS then return nil end
    if not stop then break end
    from = stop + 1
  end
  return out
end

---------------------------------------------------------------------------
-- The guild's records
---------------------------------------------------------------------------
-- The names of a night's record: "Neo Andersons;Trinity" (";" cannot be in a name).
local function splitNames(who)
  if type(who) ~= "string" or who == "" or #who > MAX_NAMES * (Util.NAME_MAX + 1) then return nil end
  local names, seen, from = {}, {}, 1
  while true do
    local stop = who:find(";", from, true)
    local name = who:sub(from, (stop or #who + 1) - 1)
    if not okName(name) or seen[name] then return nil end
    seen[name] = true
    names[#names + 1] = name
    if #names > MAX_NAMES then return nil end
    if not stop then break end
    from = stop + 1
  end
  return names
end

-- One raid night:
--   { id = the raid, p = boss pulls judged, who = names, sum = a letter per name
--     for the whole night (r ready at every pull they were judged at, s short at
--     one or more, u never readable), miss = { [name's place] = tokens } for the
--     short ones, b = { { n = boss, c = pulls, s = a letter per name, "-" = not there } } }
local NIGHT_KEYS = { id = true, p = true, who = true, sum = true, miss = true, b = true }
local function validNight(d)
  if type(d) ~= "table" then return false end
  for k in pairs(d) do if not NIGHT_KEYS[k] then return false end end
  if type(d.id) ~= "string" or d.id == "" or #d.id > 24 then return false end
  if not whole(d.p, 1, 999) then return false end
  local names = splitNames(d.who)
  if not names then return false end
  local n = #names
  if type(d.sum) ~= "string" or #d.sum ~= n or d.sum:find("[^rsu]") then return false end
  if d.miss ~= nil then
    if type(d.miss) ~= "table" then return false end
    for i, text in pairs(d.miss) do
      if not whole(i, 1, n) or d.sum:sub(i, i) ~= "s" or not readTokens(text) then return false end
    end
  end
  if d.b ~= nil then
    if type(d.b) ~= "table" then return false end
    local count = 0
    for _ in pairs(d.b) do count = count + 1 end
    if count == 0 or count ~= #d.b or count > MAX_BOSSES then return false end
    for _, b in ipairs(d.b) do
      if type(b) ~= "table" then return false end
      for k in pairs(b) do if k ~= "n" and k ~= "c" and k ~= "s" then return false end end
      if type(b.n) ~= "string" or b.n == "" or #b.n > 40 or b.n:find("%c") then return false end
      if not whole(b.c, 1, 999) then return false end
      if type(b.s) ~= "string" or #b.s ~= n or b.s:find("[^rsu%-]") then return false end
    end
  end
  return true
end
Prepared.ValidNight = validNight

Ledger:RegisterKind("prep", {
  right = "events.manage",
  validate = validNight,
  -- a team's leader records that team's raids (the team comes from the raid's own start record)
  allow = function(author, d)
    local Raids, Teams = HSQ.Raids, HSQ.Teams
    if type(d) ~= "table" or type(d.id) ~= "string" or not (Raids and Raids.Get and Teams and Teams.IsLeader) then return false end
    local r = Raids:Get(d.id)
    return r ~= nil and r.team ~= nil and Teams:IsLeader(r.team, author) and true or false
  end,
})

-- Who else may see how prepared I was: { name = me, see = 0 nobody | 1 my raid team | 2 the guild }.
Ledger:RegisterKind("prepsee", {
  right = "self",
  validate = function(d, author)
    if type(d) ~= "table" or d.name ~= author or not whole(d.see, 0, 2) then return false end
    for k in pairs(d) do if k ~= "name" and k ~= "see" then return false end end
    return true
  end,
})

-- Everything read from the records, kept until they change:
--   nights = oldest first, each { id, t = start, finish, by, team, zone, pulls,
--            names, state = { [name] = "ready" | "short" | "unknown" },
--            missing = { [name] = tokens }, bosses = { { name, pulls, state } } }
--   streaks[name] = { current, best, nights, ready, short, last }
local cache, cacheVersion

local function attendance(id)
  local here = {}
  local Raids = HSQ.Raids
  local r = Raids and Raids.Get and Raids:Get(id)
  if not r then return here end
  local function add(list)
    for _, n in ipairs(list or {}) do
      local name = Util.FullName(n)
      if name then here[name] = true end
    end
  end
  for _, s in ipairs(r.snaps or {}) do add(s.names) end
  for _, b in ipairs(r.bosses or {}) do add(b.names) end
  return here
end

local function index()
  if cache and cacheVersion == Ledger.version then return cache end
  local Raids = HSQ.Raids
  local longest = ((Raids and Raids.MAX_HOURS) or 12) * 3600
  -- who recorded each raid, and when it ran
  local raids = {}
  for _, e in ipairs(Ledger:Entries("raid")) do
    local d = e.d
    local r = raids[d.id]
    if d.act == "start" then
      if not r then raids[d.id] = { by = Ledger.Author(e.c), start = e.t, team = d.team, zone = d.zone } end
    elseif r and not r.finish then
      r.finish = e.t
    end
  end
  -- the latest record of each raid that its own recorder wrote during it
  local latest = {}
  for _, e in ipairs(Ledger:Entries("prep")) do
    local r = raids[e.d.id]
    if r and r.by ~= nil and r.by == Ledger.Author(e.c) and e.t >= r.start
      and e.t <= (r.finish or (r.start + longest)) + GRACE then
      latest[e.d.id] = e
    end
  end
  local nights = {}
  for id, e in pairs(latest) do
    local d, r = e.d, raids[id]
    local names = splitNames(d.who) or {}
    local here = attendance(id)
    local zone = type(r.zone) == "string" and r.zone or nil
    local n = { id = id, t = r.start, finish = r.finish, by = r.by, team = r.team, zone = zone, pulls = d.p,
      written = e.t, names = {}, state = {}, missing = {}, bosses = {} }
    for i, name in ipairs(names) do
      -- only raiders the raid's own attendance knows
      if here[name] then
        local state = STATE[d.sum:sub(i, i)]
        n.names[#n.names + 1] = name
        n.state[name] = state
        if state == "short" and d.miss and d.miss[i] then n.missing[name] = readTokens(d.miss[i]) end
      end
    end
    for _, b in ipairs(d.b or {}) do
      local boss = { name = b.n, pulls = b.c, state = {} }
      for i, name in ipairs(names) do
        local state = STATE[b.s:sub(i, i)]
        if here[name] and state then boss.state[name] = state end
      end
      n.bosses[#n.bosses + 1] = boss
    end
    if #n.names > 0 then nights[#nights + 1] = n end
  end
  table.sort(nights, function(a, b)
    if a.t ~= b.t then return a.t < b.t end
    return a.id < b.id
  end)
  -- Streaks: a ready night adds one, a short night ends the run, an unknown
  -- night (or one the raider was not at) changes nothing.
  local streaks = {}
  for _, n in ipairs(nights) do
    for _, name in ipairs(n.names) do
      local state = n.state[name]
      if state ~= "unknown" then
        local s = streaks[name]
        if not s then s = { current = 0, best = 0, nights = 0, ready = 0, short = 0 }; streaks[name] = s end
        s.nights = s.nights + 1
        s.last = n.t
        if state == "ready" then
          s.ready = s.ready + 1
          s.current = s.current + 1
          if s.current > s.best then s.best = s.current end
        else
          s.short = s.short + 1
          s.current = 0
        end
      end
    end
  end
  cache, cacheVersion = { nights = nights, streaks = streaks }, Ledger.version
  return cache
end

-- A raider's streak of ready raid nights: the run now, and the longest ever.
function Prepared:Streak(name)
  name = name or me()
  local s = name and index().streaks[name]
  if not s then return 0, 0 end
  return s.current, s.best
end

-- "Most prepared": guild members with a streak to their name, the longest
-- running one first: { { name, current, best, nights, ready, rank } }.
function Prepared:Board(limit)
  local out = {}
  for name, s in pairs(index().streaks) do
    if s.best > 0 and isMember(name) then
      out[#out + 1] = { name = name, current = s.current, best = s.best, nights = s.nights, ready = s.ready, last = s.last }
    end
  end
  table.sort(out, function(a, b)
    if a.current ~= b.current then return a.current > b.current end
    if a.best ~= b.best then return a.best > b.best end
    if a.ready ~= b.ready then return a.ready > b.ready end
    return a.name < b.name
  end)
  for i = #out, (limit or #out) + 1, -1 do out[i] = nil end
  for i, row in ipairs(out) do row.rank = i end
  return out
end

---------------------------------------------------------------------------
-- Who may see who missed what
---------------------------------------------------------------------------
local shareCache, shareVersion
local function shares()
  if shareCache and shareVersion == Ledger.version then return shareCache end
  local out = {}
  for name, e in pairs(Ledger:Latest("prepsee", "name")) do out[name] = SEE_NAME[e.d.see] end
  shareCache, shareVersion = out, Ledger.version
  return out
end

-- A member's own choice: "none", "team" or "guild".
function Prepared:ShareOf(name)
  if name == nil or name == me() then
    local mine = Settings:Get("prepared.share")
    return SEE[mine] and mine or "none"
  end
  return shares()[name] or "none"
end

-- Officers, those who manage the raid supplies and the named Consumable Managers.
function Prepared:SeesAll(viewer)
  viewer = viewer or me()
  if type(viewer) ~= "string" then return false end
  local P, Supplies = HSQ.Permissions, HSQ.Supplies
  if P and P:Has(viewer, "officer.view") then return true end
  return Supplies ~= nil and Supplies.CanEdit ~= nil and Supplies:CanEdit(viewer) and true or false
end

local function sharesTeam(a, b)
  local Teams = HSQ.Teams
  if not (Teams and Teams.All) then return false end
  local function inTeam(t, name)
    if type(t.leaders) == "table" and t.leaders[name] then return true end
    return type(t.members) ~= "table" or t.members[name] ~= nil
  end
  for _, t in ipairs(Teams:All()) do
    if inTeam(t, a) and inTeam(t, b) then return true end
  end
  return false
end

-- May `viewer` (me, when nil) see what `name` missed? Nothing but the streak is
-- shown to anybody this says no to.
function Prepared:CanSee(viewer, name)
  viewer = viewer or me()
  if type(viewer) ~= "string" or type(name) ~= "string" then return false end
  if viewer == name then return true end
  if not isMember(viewer) then return false end
  if self:SeesAll(viewer) then return true end
  local see = self:ShareOf(name)
  if see == "guild" then return true end
  if see == "team" then return sharesTeam(viewer, name) end
  return false
end

-- My choice goes to the guild when it changed (nothing is written for the
-- normal choice, "nobody else", unless I had said otherwise before).
function Prepared:Publish()
  local my = me()
  if not my or not (HSQ.DB and HSQ.DB.GuildKey and HSQ.DB:GuildKey()) then return false end
  local mine = SEE[Settings:Get("prepared.share")] or 0
  local e = Ledger:Latest("prepsee", "name")[my]
  if mine == (e and e.d.see or 0) then return false end
  return Ledger:Add("prepsee", { name = my, see = mine }) and true or false
end

---------------------------------------------------------------------------
-- Reading the records for the screens
---------------------------------------------------------------------------
local function tally(row, state)
  row[state] = (row[state] or 0) + 1
end

-- What `viewer` may see of one raider's missed things on a night. Item counts
-- came from the raider's own report: if they asked to keep their raid supplies
-- private since, only what anyone could see (their buffs) is left.
local function shownMissing(tokens, name, viewer)
  local Privacy = HSQ.Privacy
  if name == viewer or not (Privacy and Privacy.Asked and Privacy:Asked(name, "supplies")) then return tokens or {}, false end
  local out = {}
  for _, t in ipairs(tokens or {}) do
    if t:sub(1, 1) == "b" then out[#out + 1] = t end
  end
  return out, #out ~= #(tokens or {})
end

-- The recorded raid nights, newest first, as `viewer` (me, when nil) may see
-- them: only the raiders whose detail the viewer is allowed.
--   { id, t, finish, by, team, zone, pulls, names, state, missing, private =
--     { [name] = true when part was held back }, bosses = { { name, pulls, state,
--     ready, short, unknown } }, ready, short, unknown, hidden = raiders left out }
function Prepared:Nights(limit, viewer)
  viewer = viewer or me()
  local all = index().nights
  local out, may = {}, {}
  local function allowed(name)
    if may[name] == nil then may[name] = self:CanSee(viewer, name) end
    return may[name]
  end
  for i = #all, 1, -1 do
    local n = all[i]
    local copy = { id = n.id, t = n.t, finish = n.finish, by = n.by, team = n.team, zone = n.zone, pulls = n.pulls,
      names = {}, state = {}, missing = {}, private = {}, bosses = {}, ready = 0, short = 0, unknown = 0, hidden = 0 }
    for _, name in ipairs(n.names) do
      if allowed(name) then
        local state = n.state[name]
        copy.names[#copy.names + 1] = name
        copy.state[name] = state
        tally(copy, state)
        if state == "short" then
          local tokens, held = shownMissing(n.missing[name], name, viewer)
          copy.missing[name] = tokens
          if held then copy.private[name] = true end
        end
      else
        copy.hidden = copy.hidden + 1
      end
    end
    for _, b in ipairs(n.bosses) do
      local boss = { name = b.name, pulls = b.pulls, state = {}, ready = 0, short = 0, unknown = 0 }
      for _, name in ipairs(copy.names) do
        local state = b.state[name]
        if state then
          boss.state[name] = state
          tally(boss, state)
        end
      end
      copy.bosses[#copy.bosses + 1] = boss
    end
    if #copy.names > 0 then
      out[#out + 1] = copy
      if limit and #out >= limit then break end
    end
  end
  return out
end

-- My own nights, newest first: { id, t, zone, pulls, state, missing, bosses = { { name, state } } }.
function Prepared:MyNights(limit)
  local my = me()
  local out = {}
  if not my then return out end
  local all = index().nights
  for i = #all, 1, -1 do
    local n = all[i]
    local state = n.state[my]
    if state then
      local row = { id = n.id, t = n.t, zone = n.zone, pulls = n.pulls, state = state, missing = n.missing[my] or {}, bosses = {} }
      for _, b in ipairs(n.bosses) do
        if b.state[my] then row.bosses[#row.bosses + 1] = { name = b.name, state = b.state[my] } end
      end
      out[#out + 1] = row
      if limit and #out >= limit then break end
    end
  end
  return out
end

-- Raiders who were short on each of their last `n` raid nights (3 when not
-- given; nights they could not be read on do not count either way), as the
-- viewer may see them: { { name, nights = short nights running, missing = the latest } }.
function Prepared:ShortInARow(n, viewer)
  n = tonumber(n) or 3
  viewer = viewer or me()
  local all = index().nights
  local run, done, latest = {}, {}, {}
  for i = #all, 1, -1 do
    local night = all[i]
    for _, name in ipairs(night.names) do
      local state = night.state[name]
      if not done[name] and state ~= "unknown" then
        if state == "short" then
          run[name] = (run[name] or 0) + 1
          latest[name] = latest[name] or night.missing[name]
        else
          done[name] = true
        end
      end
    end
  end
  local out = {}
  for name, nights in pairs(run) do
    if nights >= n and isMember(name) and self:CanSee(viewer, name) then
      out[#out + 1] = { name = name, nights = nights, missing = (shownMissing(latest[name], name, viewer)) }
    end
  end
  table.sort(out, function(a, b)
    if a.nights ~= b.nights then return a.nights > b.nights end
    return a.name < b.name
  end)
  return out
end

---------------------------------------------------------------------------
-- My raid group
---------------------------------------------------------------------------
local rosterCache, rosterAt
local RAID_UNITS = {}
for i = 1, 40 do RAID_UNITS[i] = "raid" .. i end

-- The members of my raid group: { { unit, name } }, me under the name the
-- guild roster knows me by. Raiders whose name the game hides are left out.
local function raidUnits()
  local now = GetTime()
  if rosterCache and now >= rosterAt and now - rosterAt < 1 then return rosterCache end
  local out, seen = {}, {}
  local my = me()
  if inRaid() then
    for _, unit in ipairs(RAID_UNITS) do
      if yes(_G.UnitExists, unit) then
        local name
        if yes(_G.UnitIsUnit, unit, "player") then name = my else name = Util.UnitName(unit) end
        if okName(name) and not seen[name] then
          seen[name] = true
          out[#out + 1] = { unit = unit, name = name }
        end
      end
    end
    if my and not seen[my] then out[#out + 1] = { unit = "player", name = my } end
  end
  rosterCache, rosterAt = out, now
  return out
end

local function inMyRaid(name)
  for _, u in ipairs(raidUnits()) do if u.name == name then return true end end
  return false
end

-- The raid I am recording right now (Raid/Raids.lua), while I am in a raid group.
function Prepared:Recording()
  local Raids = HSQ.Raids
  local cur = Raids and Raids.Current and Raids:Current()
  if cur and inRaid() then return cur end
  return nil
end

-- May this member record a raid: the right to manage events, or the lead of a team.
local function mayRecord(name)
  local P, Teams = HSQ.Permissions, HSQ.Teams
  if P and P:Has(name, "events.manage") then return true end
  if Teams and Teams.All then
    for _, t in ipairs(Teams:All()) do
      if type(t.leaders) == "table" and t.leaders[name] == true then return true end
    end
  end
  return false
end

-- The place I am in when the Loot Atlas knows it, and the boss an encounter's
-- name stands for there (nil when it knows neither).
local function whereNow(encounter)
  local Atlas, Supplies = HSQ.Atlas, HSQ.Supplies
  if not (Atlas and Atlas.Current and Atlas.Instance and Supplies and Supplies.Bosses) then return nil, nil end
  local ok, place = pcall(Atlas.Current, Atlas)
  if not ok or type(place) ~= "string" then return nil, nil end
  local inst = Atlas:Instance(place)
  if not inst then return nil, nil end
  local boss
  if type(encounter) == "string" and encounter ~= "" then
    local key = encounter:lower()
    for _, b in ipairs(Supplies:Bosses(inst.name)) do
      if b.name:lower() == key or (type(b.label) == "string" and b.label:lower() == key) then boss = b.name break end
    end
  end
  return inst.name, boss
end

---------------------------------------------------------------------------
-- Buffs
---------------------------------------------------------------------------
local spellList
-- Every lasting buff a consumable of the addon's data gives. The list is kept once
-- the game has told the buff of every item whose data names none (Supplies.Item).
local function buffSpells()
  if spellList then return spellList end
  local seen, out, all = {}, {}, true
  local D, Supplies = HSQ.SupplyData, HSQ.Supplies
  for id, item in pairs(D and D.ITEMS or {}) do
    local buff = item.buff
    if not buff and item.slot and item.kind ~= "food" and D.Live(id) and Supplies and Supplies.Item then
      buff = Supplies.Item(id).buff
      if not buff then all = false end
    end
    if type(buff) == "number" and not seen[buff] then
      seen[buff] = true
      out[#out + 1] = buff
    end
  end
  table.sort(out)
  if all then spellList = out end
  return out
end

-- My own consumable buffs. Outside a fight the game says exactly what is up.
-- In a fight it may hide them: then what was up before the fight and has not
-- run out still counts. { [spell] = when it ends, 0 when unknown }
local mine = { up = {}, at = nil }
local KEEP_UNDATED = 1800

-- The consumable buffs on me: { [spell] = true }, or nil when the game does not say.
function Prepared:MyBuffs()
  local C = _G.C_UnitAuras
  if not (type(C) == "table" and type(C.GetPlayerAuraBySpellID) == "function") then return nil end
  local now = GetTime()
  local found, hidden = {}, inCombat()
  for _, spell in ipairs(buffSpells()) do
    local ok, aura = pcall(C.GetPlayerAuraBySpellID, spell)
    if not ok or Util.IsSecret(aura) then
      hidden = true
    elseif type(aura) == "table" then
      local ends = aura.expirationTime
      if Util.IsSecret(ends) or type(ends) ~= "number" then ends = 0 end
      found[spell] = ends
    end
  end
  if not hidden then
    mine.up, mine.at = found, now
  else
    if not mine.at then return nil end
    for spell, ends in pairs(mine.up) do
      if found[spell] == nil and ((ends > now) or (ends == 0 and now - mine.at < KEEP_UNDATED)) then found[spell] = ends end
    end
  end
  local up = {}
  for spell in pairs(found) do up[spell] = true end
  return up
end

-- The buffs on another raider: { [spell] = true }, or nil when the game does
-- not say (a fight, out of sight, hidden values, or nothing readable at all).
local function unitBuffs(unit)
  if inCombat() then return nil end
  local C = _G.C_UnitAuras
  if type(C) ~= "table" then return nil end
  if not yes(_G.UnitIsVisible, unit) then return nil end
  if type(_G.UnitAffectingCombat) == "function" then
    local ok, fighting = pcall(_G.UnitAffectingCombat, unit)
    if not ok or Util.IsSecret(fighting) or fighting then return nil end
  end
  local up, read = {}, 0
  if type(C.GetBuffDataByIndex) == "function" then
    for i = 1, 64 do
      local ok, aura = pcall(C.GetBuffDataByIndex, unit, i)
      if not ok then return nil end
      if aura == nil then break end
      if Util.IsSecret(aura) or type(aura) ~= "table" then return nil end
      local spell = aura.spellId
      if spell == nil or Util.IsSecret(spell) then return nil end
      read = read + 1
      if type(spell) == "number" then up[spell] = true end
    end
  elseif type(C.GetUnitAuraBySpellID) == "function" then
    for _, spell in ipairs(buffSpells()) do
      local ok, aura = pcall(C.GetUnitAuraBySpellID, unit, spell)
      if not ok or Util.IsSecret(aura) then return nil end
      if type(aura) == "table" then
        read = read + 1
        up[spell] = true
      end
    end
  end
  -- a raider with no buff at all is rare; the game holding back is not
  if read == 0 then return nil end
  return up
end

---------------------------------------------------------------------------
-- Judging one raider
---------------------------------------------------------------------------
-- lines  = the list's rows (Supplies:List), wanted = Supplies:BuffsWanted,
-- counts = function(item) -> how many they carry, or nil when nobody said,
-- up     = the buffs on them, or nil when unknown,
-- full   = the items they were seen carrying in the count asked on this raid
--          night (filled in here): using them up later is what they are for.
-- Only Required lines count. Returns the state and the tokens of what is missing.
local function judge(lines, wanted, counts, up, full)
  local missing = {}
  local unknown, unchecked, checked = false, false, 0
  local buffOn = {} -- item -> is its buff, or one that does the same, up?
  for _, e in ipairs(wanted or {}) do
    if e.level == "required" and e.items[1] then
      if up == nil then
        unknown = true
      else
        checked = checked + 1
        local on = false
        for _, spell in ipairs(e.spells) do if up[spell] then on = true break end end
        for _, id in ipairs(e.items) do buffOn[id] = on end
        if not on and #missing < MAX_MISS then missing[#missing + 1] = "b" .. e.items[1] end
      end
    end
  end
  for _, r in ipairs(lines or {}) do
    if r.level == "required" then
      local n = counts and counts(r.id) or nil
      if n ~= nil and n >= r.count and full then full[r.id] = true end
      if buffOn[r.id] ~= nil then
        -- judged by its buff: up, or named above
        checked = checked + 1
      elseif full and full[r.id] then
        checked = checked + 1
      elseif n == nil then
        unchecked = true
      elseif r.buff and up == nil then
        -- too few in the bags, but the one that counts may be the one they drank
        unknown = true
      else
        checked = checked + 1
        if #missing < MAX_MISS then missing[#missing + 1] = tostring(r.id) end
      end
    end
  end
  if #missing > 0 then return "short", missing end
  if unknown or (unchecked and checked == 0) then return "unknown", missing end
  return "ready", missing
end
Prepared.Judge = judge

-- The list and the wanted buffs for a class in a role. With a boss: that
-- boss's preset on top of the general list. Without one, at a ready check: the
-- bags are asked for every boss of the place, the buffs for the general list
-- only (nobody drinks fire protection for a boss three rooms away).
local function listsFor(name, class, role, place, boss, atPull)
  local Supplies = HSQ.Supplies
  if boss then
    return Supplies:List(place, boss, name), Supplies:BuffsWanted(class, role, place, boss)
  end
  return Supplies:List((not atPull) and place or nil, nil, name), Supplies:BuffsWanted(class, role)
end

---------------------------------------------------------------------------
-- My own check, and the three reminders
---------------------------------------------------------------------------
local sessionFull = {} -- [name] = { [item] = true }: seen with the full count (when I record nothing)
-- (replaced further down by the one that knows the night being recorded)
Prepared.FullOf = function(name)
  sessionFull[name] = sessionFull[name] or {}
  return sessionFull[name]
end

-- What the ready-check card would name right now: { { token, text, id, buff } }.
-- With an encounter's name: what the pull notice would name for that boss.
function Prepared:MyMissing(encounter)
  local out = {}
  local Supplies = HSQ.Supplies
  if not (Supplies and Supplies.List and Supplies.BuffsWanted and Supplies.MyClass and Supplies.Carried) then return out end
  local class = Supplies.MyClass()
  if not class then return out end
  local place, boss = whereNow(encounter)
  local atPull = encounter ~= nil
  local role = Supplies:MyRole()
  local lines, wanted
  if boss then
    lines, wanted = Supplies:List(place, boss), Supplies:BuffsWanted(class, role, place, boss)
  else
    lines, wanted = Supplies:List((not atPull) and place or nil), Supplies:BuffsWanted(class, role)
  end
  local _, missing = judge(lines, wanted, function(id) return (Supplies.Carried(id)) end, self:MyBuffs(), Prepared.FullOf(me() or "?"))
  for _, token in ipairs(missing) do
    local id, isBuff = Prepared.TokenItem(token)
    local words = Prepared.TokenText(token)
    out[#out + 1] = { token = token, text = words, id = id, buff = isBuff }
  end
  return out
end

-- The soft notice sound, and never in a fight (it was the raid warning).
local function sound()
  if Settings:Get("townSound") == false then return end
  local N = HSQ.Notify
  if N and N.Sound then N:Sound() end
end

local function card()
  local Page = HSQ.BePreparedRecords
  return Page and Page.ShowCard and Page or nil
end

function Prepared:OnReadyCheck(timeLeft)
  if not inRaid() then return end
  local now = GetTime()
  -- one ready check, one card (the game can say it twice)
  if self.checking and self.readyAt and now >= self.readyAt and now - self.readyAt < 3 then return end
  self.checking, self.readyAt = true, now
  if Settings:Get("prepared.readyCheck") ~= false then
    local missing = self:MyMissing()
    if #missing > 0 then
      local seconds = CARD_SECONDS
      if type(timeLeft) == "number" and not Util.IsSecret(timeLeft) and timeLeft > 0 and timeLeft <= 120 then seconds = timeLeft end
      self.lastCard = { missing = missing, at = now, seconds = seconds }
      self.cards = (self.cards or 0) + 1
      local Page = card()
      if Page and not inCombat() then
        HSQ.SafeCall(Page.ShowCard, Page, missing, seconds)
      else
        -- never a window in a fight
        HSQ:Print(string.format(L["Ready check: you are missing %s."], Prepared.MissingText(missing)))
      end
      sound()
    end
  end
  if self:Recording() then
    self:Ask()
    self:ReadBuffs()
    self:JudgeAll()
  end
end

function Prepared:OnReadyCheckEnd()
  self.checking = false
  local Page = HSQ.BePreparedRecords
  if Page and Page.HideCard then HSQ.SafeCall(Page.HideCard, Page) end
end

-- I answered the ready check. With Ready the card has done its job and goes at
-- once (the end of the check comes only when everybody has answered). With Not
-- ready it stays: that player is about to fetch what it names.
function Prepared:OnMyAnswer(ready)
  if not self.checking or Util.IsSecret(ready) or not ready then return end
  local Page = HSQ.BePreparedRecords
  if Page and Page.HideCard then HSQ.SafeCall(Page.HideCard, Page) end
end

function Prepared:OnPull(encounterID, encounterName)
  if not inRaid() then return end
  local name = (not Util.IsSecret(encounterName) and type(encounterName) == "string" and encounterName ~= "") and encounterName or nil
  local id = (not Util.IsSecret(encounterID) and type(encounterID) == "number") and encounterID or 0
  local now = GetTime()
  local last = self.lastPull
  if last and last.id == id and now >= last.at and now - last.at < 5 then return end -- the same pull, said twice
  self.lastPull = { id = id, name = name, at = now }
  if Settings:Get("prepared.pull") ~= false then
    local missing = self:MyMissing(name or "")
    if #missing > 0 then
      self.lastNotice = { missing = missing, at = now }
      self.notices = (self.notices or 0) + 1
      HSQ:Print(string.format(L["Missing for this pull: %s."], Prepared.MissingText(missing)))
    end
  end
  if self:Recording() then
    self:Ask()
    self:ReadBuffs()
    C_Timer.After(JUDGE_AFTER, function() Prepared:JudgePull(name) end)
  end
end

-- A notice when one of the flask, elixir or food buffs of my list is about to
-- end: once for each time the buff was put on. Returns how many were given.
local warned = {} -- [spell] = the end it was warned about
function Prepared:CheckExpiry()
  if Settings:Get("prepared.expiry") == false or not inRaid() then return 0 end
  local Supplies, C = HSQ.Supplies, _G.C_UnitAuras
  if not (Supplies and Supplies.BuffsWanted and Supplies.MyClass and type(C) == "table" and type(C.GetPlayerAuraBySpellID) == "function") then return 0 end
  local class = Supplies.MyClass()
  if not class then return 0 end
  local limit = (tonumber(Settings:Get("prepared.expiryMinutes")) or 5) * 60
  local now, given = GetTime(), 0
  local place = whereNow()
  for _, e in ipairs(Supplies:BuffsWanted(class, Supplies:MyRole(), place)) do
    if EXPIRING[e.kind] then
      for i, spell in ipairs(e.spells) do
        local ok, aura = pcall(C.GetPlayerAuraBySpellID, spell)
        local ends
        if ok and not Util.IsSecret(aura) and type(aura) == "table" then ends = aura.expirationTime end
        if not Util.IsSecret(ends) and type(ends) == "number" and ends > 0 then
          local left = ends - now
          local before = warned[spell]
          if left > 0 and left <= limit and not (before and math.abs(before - ends) < 2) then
            warned[spell] = ends
            given = given + 1
            -- the item that gives this buff, for its name and icon
            local item = e.items[1]
            for _, id in ipairs(e.items) do
              local known = Supplies.Item(id)
              if known and known.buff == spell then item = id break end
            end
            local minutes = math.max(1, math.ceil(left / 60))
            local words = string.format(L["%s runs out in %s."], Supplies.ItemName(item),
              Util.Plural(minutes, L["1 minute"], L["%d minutes"]))
            self.lastExpiry = { spell = spell, item = item, left = left, slot = e.slot, index = i }
            self.expiries = (self.expiries or 0) + 1
            local Notify = HSQ.Notify
            if Notify and Notify.Show and Settings:Get("toasts") ~= false and not inCombat() then
              Notify:Show({ title = L["Be Prepared"], text = words, icon = Supplies.ItemIcon(item) })
            else
              HSQ:Print(words)
            end
          end
        end
      end
    end
  end
  return given
end

---------------------------------------------------------------------------
-- The check of the raid (the recorder's side)
---------------------------------------------------------------------------
local live = {}    -- [name] = { state, missing, source, at }: the latest reading
local reports = {} -- [name] = { counts, up, at }: what their own addon said
local buffs = {}   -- [name] = { up, at }: what I read from their buffs

local function savedData()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) ~= "table" then return nil end
  if type(char.prepared) ~= "table" then char.prepared = {} end
  return char.prepared
end

-- The night being put together (kept with my character, so a reload loses nothing):
--   { raid, began, pulls, who = { [name] = { r, s, u, miss = { tokens }, full = { [item] = true } } },
--     bosses = { { n, c, st = { [name] = letter } } }, writes, wrote, dirty }
local function workingNight()
  local s = savedData()
  local night = s and s.night
  if type(night) ~= "table" then return nil end
  if type(night.raid) ~= "string" or type(night.who) ~= "table" or type(night.bosses) ~= "table" then
    s.night = nil
    return nil
  end
  return night
end

local function nightFor(id)
  local s = savedData()
  if not s then return nil end
  local night = workingNight()
  if night and night.raid ~= id then
    Prepared:Write(true) -- an earlier raid's night that was never closed
    night = nil
  end
  if not night then
    night = { raid = id, began = Util.Now(), pulls = 0, who = {}, bosses = {}, writes = 0 }
    s.night = night
  end
  return night
end

local function nightEntry(night, name)
  local w = night.who[name]
  if not w then
    if Util.Count(night.who) >= MAX_NAMES or not okName(name) then return nil end
    w = { r = 0, s = 0, u = 0 }
    night.who[name] = w
  end
  return w
end

-- The record of a night as it goes to the guild (nil when there is nothing to say).
function Prepared.Pack(night)
  local names = {}
  for name, w in pairs(night.who) do
    if (w.r or 0) + (w.s or 0) + (w.u or 0) > 0 then names[#names + 1] = name end
  end
  if #names == 0 or (night.pulls or 0) < 1 then return nil end
  table.sort(names)
  local function build(count, bossLines, withMissing)
    local who, sum, miss = {}, {}, {}
    for i = 1, count do
      local name = names[i]
      local w = night.who[name]
      local letter = (w.s or 0) > 0 and "s" or ((w.r or 0) > 0 and "r" or "u")
      who[i], sum[i] = name, letter
      if withMissing and letter == "s" and type(w.miss) == "table" and #w.miss > 0 then
        miss[i] = table.concat(w.miss, ",", 1, math.min(#w.miss, MAX_MISS))
      end
    end
    local d = { id = night.raid, p = math.min(night.pulls, 999), who = table.concat(who, ";"), sum = table.concat(sum) }
    if next(miss) then d.miss = miss end
    local bosses = {}
    for _, b in ipairs(night.bosses) do
      if #bosses < bossLines then
        local letters = {}
        for i = 1, count do letters[i] = b.st[names[i]] or "-" end
        bosses[#bosses + 1] = { n = b.n, c = math.min(b.c or 1, 999), s = table.concat(letters) }
      end
    end
    if #bosses > 0 then d.b = bosses end
    return d
  end
  -- Too long for one record: the bosses' own lines go first, then what was
  -- missed, then (with names of sixty letters) the last raiders. The night's
  -- verdict stays.
  local count, bossLines, withMissing = #names, math.min(MAX_BOSSES, #night.bosses), true
  while true do
    local d = build(count, bossLines, withMissing)
    if #HSQ.Encode.Serialize(d) <= MAX_BYTES then return d end
    if bossLines > 0 then bossLines = bossLines - 1
    elseif withMissing then withMissing = false
    elseif count > 1 then count = count - 1
    else return nil end
  end
end

-- Write the night to the guild's records. final = the raid is over: the night is closed.
function Prepared:Write(final)
  local s = savedData()
  local night = workingNight()
  if not night then return false end
  local wrote = false
  if night.dirty then
    local d = Prepared.Pack(night)
    if d and Ledger:Add("prep", d) then
      wrote = true
      night.dirty = nil
      night.writes = (night.writes or 0) + 1
      night.wrote = Util.Now()
    end
  end
  if final then s.night = nil end
  return wrote
end

-- Ask the raid for its reports (not more often than every twenty seconds).
local askLimit = Util.Limiter(ASK_EVERY)
function Prepared:Ask()
  if not self:Recording() or not HSQ.Comm or not askLimit("ask") then return false end
  self.asked = (self.asked or 0) + 1
  return HSQ.Comm:Send("ZQ", { v = 1 }, "RAID", nil, "NORMAL", "prep:ask") and true or false
end

-- Look at the buffs of everybody in the raid (outside a fight). What cannot be
-- read keeps its earlier reading, which goes stale by itself.
function Prepared:ReadBuffs()
  if not self:Recording() or inCombat() then return 0 end
  local now, n = GetTime(), 0
  local my = me()
  for _, u in ipairs(raidUnits()) do
    if u.name ~= my then
      local up = unitBuffs(u.unit)
      if up then
        buffs[u.name] = { up = up, at = now }
        n = n + 1
      end
    end
  end
  return n
end

local function fullOf(name)
  local night = workingNight()
  local w = night and nightEntry(night, name)
  if w then
    if type(w.full) ~= "table" then w.full = {} end
    return w.full
  end
  sessionFull[name] = sessionFull[name] or {}
  return sessionFull[name]
end
Prepared.FullOf = fullOf

-- One raider's reading right now. lists: this pass's lists by class and role,
-- so forty raiders are not forty merges.
local function judgeOne(name, place, boss, atPull, lists)
  local Supplies, Members = HSQ.Supplies, HSQ.Members
  if not (Supplies and Supplies.List and Supplies.BuffsWanted and Supplies.RoleOf) then return nil end
  local my = me()
  local m = Members:Get(name)
  if not (m or name == my) then return nil end -- not of the guild: not ours to judge
  local class = (name == my and Supplies.MyClass and Supplies.MyClass()) or (m and m.class) or nil
  local now = GetTime()
  local reading = { state = "unknown", missing = {}, source = "buffs", at = now }
  if type(class) ~= "string" then return reading end
  local role = Supplies:RoleOf(name)
  local key = class .. ":" .. tostring(role)
  local set = lists[key]
  if not set then
    set = {}
    set.lines, set.wanted = listsFor(name, class, role, place, boss, atPull)
    lists[key] = set
  end
  if not set.lines then return reading end
  local counts, up
  if name == my then
    reading.source = "addon"
    counts = function(id) return (Supplies.Carried(id)) end
    up = Prepared:MyBuffs()
  else
    local rep, seen = reports[name], buffs[name]
    if rep and (now < rep.at or now - rep.at > REPORT_FRESH) then rep = nil end
    if seen and (now < seen.at or now - seen.at > BUFFS_FRESH) then seen = nil end
    if rep then
      reading.source = "addon"
      counts = function(id) return rep.counts[id] or 0 end
      up = rep.up or (seen and seen.up) or nil
    elseif seen then
      up = seen.up
    else
      return reading
    end
  end
  reading.state, reading.missing = judge(set.lines, set.wanted, counts, up, fullOf(name))
  return reading
end

-- Judge everybody of the guild in my raid; the readings are what Check gives.
function Prepared:JudgeAll(encounter, atPull)
  local cur = self:Recording()
  if not cur then return {} end
  nightFor(cur.id)
  local place, boss = whereNow(encounter)
  local lists, out, stamp = {}, {}, {}
  for _, u in ipairs(raidUnits()) do
    local reading = judgeOne(u.name, place, boss, atPull, lists)
    if reading then
      out[u.name] = reading
      live[u.name] = reading
      stamp[#stamp + 1] = u.name .. ":" .. reading.state .. ":" .. table.concat(reading.missing, ",")
    end
  end
  stamp = table.concat(stamp, ";")
  if stamp ~= self.liveStamp then
    self.liveStamp = stamp
    changed()
  end
  return out
end

-- A boss was pulled: who was supplied, who missed what, who is unknown.
function Prepared:JudgePull(encounter)
  local cur = self:Recording()
  if not cur then return false end
  local night = nightFor(cur.id)
  if not night then return false end
  local readings = self:JudgeAll(encounter or "", true)
  if next(readings) == nil then return false end
  local bossName = L["A boss"]
  if type(encounter) == "string" and encounter ~= "" then bossName = (encounter:gsub("%c", " ")) end
  bossName = clip(bossName, 40)
  local boss
  for _, b in ipairs(night.bosses) do if b.n == bossName then boss = b end end
  if not boss and #night.bosses < MAX_BOSSES then
    boss = { n = bossName, c = 0, st = {} }
    night.bosses[#night.bosses + 1] = boss
  end
  if boss then boss.c = (boss.c or 0) + 1 end
  night.pulls = (night.pulls or 0) + 1
  for name, reading in pairs(readings) do
    local w = nightEntry(night, name)
    if w then
      local letter = LETTER[reading.state] or "u"
      w[letter] = (w[letter] or 0) + 1
      if reading.state == "short" then
        w.miss = type(w.miss) == "table" and w.miss or {}
        for _, token in ipairs(reading.missing) do
          local known = false
          for _, t in ipairs(w.miss) do if t == token then known = true end end
          if not known and #w.miss < MAX_MISS then w.miss[#w.miss + 1] = token end
        end
      end
      if boss then
        -- short at one pull of this boss is short for the boss; ready beats unknown
        local before = boss.st[name]
        if letter == "s" or before == nil or (letter == "r" and before == "u") then boss.st[name] = letter end
      end
    end
  end
  night.dirty = true
  self.pullsJudged = (self.pullsJudged or 0) + 1
  -- now and then the guild gets the night so far (the raid's end writes the rest)
  if (night.writes or 0) < MAX_WRITES and Util.Now() - (night.wrote or night.began or 0) >= WRITE_EVERY then self:Write(false) end
  changed()
  return true
end

-- The latest reading of a raid member: { state = "ready" | "short" | "unknown",
-- missing = { tokens }, source = "addon" | "buffs", at }. For me it is always
-- known; for the others only on the client that records the raid (nil elsewhere).
function Prepared:Check(name)
  local my = me()
  name = name or my
  if name == nil then return nil end
  if name == my and not live[name] then
    local missing = {}
    for _, x in ipairs(self:MyMissing()) do missing[#missing + 1] = x.token end
    return { state = #missing > 0 and "short" or "ready", missing = missing, source = "addon", at = GetTime() }
  end
  return live[name]
end

-- The raid as it stands (only on the recorder's client, nil elsewhere), as the
-- viewer may see it: { id, live = true, t, pulls, names, state, missing,
-- private, source = { [name] = "addon" | "buffs" }, ready, short, unknown, hidden }.
function Prepared:Live(viewer)
  local cur = self:Recording()
  if not cur then return nil end
  viewer = viewer or me()
  local night = workingNight()
  local out = { id = cur.id, live = true, t = cur.started, team = cur.team, pulls = night and night.raid == cur.id and night.pulls or 0,
    names = {}, state = {}, missing = {}, private = {}, source = {}, bosses = {}, ready = 0, short = 0, unknown = 0, hidden = 0 }
  for _, u in ipairs(raidUnits()) do
    local reading = live[u.name]
    if reading then
      if self:CanSee(viewer, u.name) then
        out.names[#out.names + 1] = u.name
        out.state[u.name] = reading.state
        out.source[u.name] = reading.source
        tally(out, reading.state)
        if reading.state == "short" then out.missing[u.name] = reading.missing end
      else
        out.hidden = out.hidden + 1
      end
    end
  end
  table.sort(out.names)
  return out
end

---------------------------------------------------------------------------
-- Reports between addons
---------------------------------------------------------------------------
local answerLimit = Util.Limiter(ANSWER_EVERY)
local acceptLimit = Util.Limiter(3)

-- What my addon tells whoever records the raid: how many of each checklist item
-- I carry (those I have none of are left out), the consumable buffs I have up
-- and my role. Nil when "Share my raid supplies" is off.
function Prepared:MyReport()
  local Supplies = HSQ.Supplies
  local report = Supplies and Supplies.Report and Supplies:Report()
  if type(report) ~= "table" then return nil end
  local counts = {}
  for id, n in pairs(report) do
    if whole(id, 1, 9999999) and whole(n, 1, 99999) then counts[id] = math.min(n, 9999) end
  end
  local out = { c = counts, r = Supplies.MyRole and Supplies:MyRole() or nil }
  local up = self:MyBuffs()
  if up then
    out.u = {}
    for spell in pairs(up) do out.u[#out.u + 1] = spell end
    table.sort(out.u)
  else
    out.h = true -- my buffs are hidden from me right now
  end
  return out
end

-- Somebody asked the raid. Answered only inside a raid group, to a guildmate
-- of my raid who may record raids, and not more often than every fifteen seconds.
function Prepared:OnAsk(sender, channel, replyTo)
  if channel ~= "RAID" or not okName(sender) or not inRaid() then return false end
  if not (HSQ.Members:Get(sender) and inMyRaid(sender) and mayRecord(sender)) then return false end
  if not (HSQ.Privacy and HSQ.Privacy:Allows("supplies")) then return false end
  if not answerLimit("answer") then return false end
  self.answered = (self.answered or 0) + 1
  -- a moment apart, so forty answers do not arrive at once
  C_Timer.After(Util.Jitter(0.2, 2.5), function()
    if not inRaid() then return end
    local report = Prepared:MyReport()
    if report and HSQ.Comm then HSQ.Comm:Send("ZA", report, "WHISPER", replyTo or sender, "NORMAL", "prep:answer") end
  end)
  return true
end

-- A raider's report. Taken only while I record a raid, from a guildmate who is
-- in my raid and did not ask to keep their raid supplies private.
function Prepared:OnAnswer(sender, d, channel)
  if channel ~= "WHISPER" or not okName(sender) or type(d) ~= "table" then return false end
  local cur = self:Recording()
  if not cur then return false end
  if not (HSQ.Members:Get(sender) and inMyRaid(sender)) then return false end
  if HSQ.Privacy and HSQ.Privacy.Asked and HSQ.Privacy:Asked(sender, "supplies") then return false end
  if type(d.c) ~= "table" then return false end
  local counts, n = {}, 0
  for id, count in pairs(d.c) do
    n = n + 1
    if n > 100 or not whole(id, 1, 9999999) or not whole(count, 0, 99999) then return false end
    counts[id] = math.min(count, 9999)
  end
  local up
  if d.u ~= nil then
    if type(d.u) ~= "table" then return false end
    up, n = {}, 0
    for _, spell in pairs(d.u) do
      n = n + 1
      if n > 100 or not whole(spell, 1, 9999999) then return false end
      up[spell] = true
    end
  end
  if not acceptLimit(sender) then return false end
  local Supplies = HSQ.Supplies
  if type(d.r) == "string" and #d.r <= 12 and Supplies and Supplies.NoteRole then Supplies:NoteRole(sender, d.r) end
  reports[sender] = { counts = counts, up = up, at = GetTime() }
  nightFor(cur.id)
  -- judged at once: the reading is fresh, and what they carry in full is remembered for the night
  local place, boss = whereNow()
  local reading = judgeOne(sender, place, boss, false, {})
  if reading then live[sender] = reading end
  changed()
  return true
end

if HSQ.Comm then
  HSQ.Comm:Register("ZQ", function(d, sender, channel)
    if type(d) ~= "table" then return end
    Prepared:OnAsk(Util.FullName(sender), channel, sender)
  end)
  HSQ.Comm:Register("ZA", function(d, sender, channel)
    Prepared:OnAnswer(Util.FullName(sender), d, channel)
  end)
end

---------------------------------------------------------------------------
-- A raid starts or ends
---------------------------------------------------------------------------
function Prepared:OnRaidChanged()
  local Raids = HSQ.Raids
  local cur = Raids and Raids.Current and Raids:Current()
  local night = workingNight()
  if night and not (cur and cur.id == night.raid) then
    -- the raid is over: the night goes to the guild's records
    self:Write(true)
    live, reports, buffs = {}, {}, {}
    self.liveStamp = nil
  end
  if cur and inRaid() then
    nightFor(cur.id)
    self:Ask()
    self:ReadBuffs()
    self:JudgeAll()
  end
  changed()
end

function Prepared:OnEnable()
  HSQ:OnWoW("READY_CHECK", function(_, timeLeft) Prepared:OnReadyCheck(timeLeft) end)
  HSQ:OnWoW("READY_CHECK_FINISHED", function() Prepared:OnReadyCheckEnd() end)
  -- the game's Ready and Not ready buttons (and the old global) all go through this one
  local party = _G.C_PartyInfo
  if type(_G.hooksecurefunc) == "function" and type(party) == "table" and type(party.ConfirmReadyCheck) == "function" then
    hooksecurefunc(party, "ConfirmReadyCheck", function(ready) HSQ.SafeCall(Prepared.OnMyAnswer, Prepared, ready) end)
  end
  HSQ:OnWoW("ENCOUNTER_START", function(id, name) Prepared:OnPull(id, name) end)
  HSQ:OnWoW("GROUP_ROSTER_UPDATE", function() rosterCache = nil end)
  HSQ:OnWoW("GROUP_LEFT", function()
    rosterCache = nil
    sessionFull = {}
    Prepared:OnReadyCheckEnd()
  end)
  HSQ:On("RAID_CHANGED", function() Prepared:OnRaidChanged() end)
  -- a raid that ended while this was not listening (closed at login, see Raid/Raids.lua).
  -- Judged only once the game has named the guild: before that no raid looks
  -- like mine, and the night's record would be closed unwritten.
  HSQ.DB:WhenGuildKnown(function()
    local Raids = HSQ.Raids
    local cur = Raids and Raids.Current and Raids:Current()
    local night = workingNight()
    if night and not (cur and cur.id == night.raid) then Prepared:Write(true) end
  end)

  -- the records and the choices of others
  local last
  HSQ:On("LEDGER_CHANGED", function()
    local stamp = #Ledger:Entries("prep") .. ":" .. #Ledger:Entries("prepsee") .. ":" .. #Ledger:Entries("raid") .. ":" .. #Ledger:Entries("att")
    if stamp == last then return end
    local first = last == nil
    last = stamp
    if not first then changed() end
  end)
  -- members who ask to keep their raid supplies private: their reports go
  if HSQ.Privacy and HSQ.Privacy.OnForget then
    HSQ.Privacy:OnForget("supplies", function(name)
      if reports[name] then
        reports[name] = nil
        live[name] = nil
      end
    end)
  end

  -- my own choice follows the setting (a moment later, so a burst of clicks is one record)
  local pending = false
  local function soon(delay)
    if pending then return end
    pending = true
    C_Timer.After(delay, function() pending = false; Prepared:Publish() end)
  end
  HSQ:On("SETTING_CHANGED", function(key)
    if key == "prepared.share" or key == "*" then
      soon(2)
      changed()
    end
  end)
  local started = false
  HSQ:On("ROSTER_UPDATED", function()
    if started or not (HSQ.DB and HSQ.DB:GuildKey()) then return end
    started = true
    C_Timer.After(Util.Jitter(12, 24), function() Prepared:Publish() end)
  end)

  -- in a raid: my buffs that are about to end, and (recording) the raid's buffs before the next pull
  HSQ:Ticker(READ_EVERY, function()
    if not inRaid() then return end
    HSQ.SafeCall(Prepared.CheckExpiry, Prepared)
    if Prepared:Recording() and not inCombat() then
      Prepared:ReadBuffs()
      Prepared:JudgeAll()
    end
  end)
end
