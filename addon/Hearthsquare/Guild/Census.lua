-- Census: who's in the guild by class, level and role, raid readiness, and
-- recruitment needs (with a ready-made recruiting message).
-- Members can set their main role and spec on their own card.
local _, HSQ = ...
local Census = HSQ:NewModule("Census")
local Ledger, L = HSQ.Ledger, HSQ.L

Census.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
Census.CLASS_LABEL = {
  WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest", SHAMAN = "Shaman",
  MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid", DEATHKNIGHT = "Death Knight", MONK = "Monk",
}
-- Roles a class can fill, to guess a role when a member hasn't set one.
local CLASS_ROLES = {
  WARRIOR = "tank", PALADIN = "heal", HUNTER = "dps", ROGUE = "dps", PRIEST = "heal", SHAMAN = "heal", MAGE = "dps",
  WARLOCK = "dps", DRUID = "heal",
}

Ledger:RegisterKind("prof", {
  right = "self",
  validate = function(d, author)
    return type(d) == "table" and d.name == author and (d.role == nil or d.role == "tank" or d.role == "heal" or d.role == "dps")
      and (d.spec == nil or (type(d.spec) == "string" and #d.spec <= 30))
  end,
})

function Census:Profile(name)
  local e = Ledger:Latest("prof", "name")[name]
  return e and e.d or nil
end

function Census:SetMyProfile(role, spec)
  return Ledger:Add("prof", { name = HSQ.Members.me, role = role, spec = spec })
end

-- A member's role: their own choice, else their latest sign-up, else a class guess.
function Census:RoleOf(name)
  local p = self:Profile(name)
  if p and p.role then return p.role, true end
  local latest
  for _, e in ipairs(Ledger:Entries("signup")) do if e.d.name == name and e.d.role then latest = e.d.role end end
  if latest then return latest, true end
  local m = HSQ.Members:Get(name)
  return m and CLASS_ROLES[m.class or ""] or "dps", false
end

-- Counts over the roster (pure enough for tests): members = list of member records.
function Census.Count(members, roleOf, maxLevel)
  local c = { total = 0, online = 0, max = 0, classes = {}, levels = {}, roles = { tank = 0, heal = 0, dps = 0 } }
  for _, m in ipairs(members) do
    c.total = c.total + 1
    if m.online then c.online = c.online + 1 end
    if m.level == (maxLevel or 60) then c.max = c.max + 1 end
    c.classes[m.class or "?"] = (c.classes[m.class or "?"] or 0) + 1
    local bracket = m.level and (m.level >= (maxLevel or 60) and "max" or tostring(math.floor(m.level / 10) * 10)) or "?"
    c.levels[bracket] = (c.levels[bracket] or 0) + 1
    if not maxLevel or m.level == maxLevel then
      local r = roleOf(m.name)
      c.roles[r] = (c.roles[r] or 0) + 1
    end
  end
  return c
end

function Census:Summary()
  return Census.Count(HSQ.Members:List(), function(n) return (self:RoleOf(n)) end, 60)
end

-- What a raid team is short of, compared with a typical 40-player raid (or targets given).
function Census:Needs(teamId, targets)
  targets = targets or { tank = 4, heal = 10, dps = 26 }
  local have = { tank = 0, heal = 0, dps = 0 }
  for _, name in ipairs(HSQ.Teams:Members(teamId)) do
    local m = HSQ.Members:Get(name)
    if m and m.level == 60 then
      local r = self:RoleOf(name)
      have[r] = (have[r] or 0) + 1
    end
  end
  local short = {}
  for role, want in pairs(targets) do if (have[role] or 0) < want then short[role] = want - (have[role] or 0) end end
  return short, have
end

-- "1 tank", "3 healers": how many of one role, in the player's language (one of them is not "1 tanks")
function Census.RoleCount(role, n)
  local Plural = HSQ.Util.Plural
  if role == "tank" then return Plural(n, L["1 tank"], L["%d tanks"]) end
  if role == "heal" then return Plural(n, L["1 healer"], L["%d healers"]) end
  return Plural(n, L["1 damage dealer"], L["%d damage dealers"])
end

function Census:RecruitMessage(teamId)
  local short = self:Needs(teamId)
  local parts = {}
  for _, role in ipairs({ "tank", "heal", "dps" }) do
    if short[role] then parts[#parts + 1] = Census.RoleCount(role, short[role]) end
  end
  local guild = HSQ.DB:GuildKey() or "our guild"
  if #parts == 0 then return string.format(L["<%s> is recruiting friendly players of all classes. Whisper me."], guild) end
  return string.format(L["<%s> is recruiting: %s. Whisper me for details."], guild, table.concat(parts, ", "))
end

---------------------------------------------------------------------------
-- More numbers for the Hall of Records. Read only: everything here is worked
-- out from data Hearthsquare keeps already, and members' privacy requests are
-- honoured (private data is counted as "not known", never shown).
---------------------------------------------------------------------------
local DAY = 86400

-- May this member's activity (zone, last seen, presence) be shown? Your own always may.
function Census:ActivityShown(name)
  return name == HSQ.Members.me or not HSQ.Privacy:Asked(name, "activity")
end

-- Average level, and how long ago members were last seen:
--   { average = 47.2, seen = { today = n, week = n, month = n, longer = n, unknown = n } }
-- (today includes everyone online now; week = 1 to 7 days; month = 8 to 30 days)
function Census:Activity()
  local now = HSQ.Util.Now()
  local out = { average = 0, seen = { today = 0, week = 0, month = 0, longer = 0, unknown = 0 } }
  local sum, counted = 0, 0
  for name, m in pairs(HSQ.Members.byName) do
    if type(m.level) == "number" then sum, counted = sum + m.level, counted + 1 end
    local bucket = "unknown"
    if self:ActivityShown(name) then
      local days
      if m.online then
        days = 0
      elseif m.lastSeen then
        days = math.floor((now - m.lastSeen) / DAY)
      else
        -- the roster history remembers the days each member was seen online
        local seen = HSQ.History:Activity(name, 60)
        for i = #seen, 1, -1 do
          if seen[i] == 1 then days = #seen - i; break end
        end
      end
      if days then
        bucket = (days <= 0 and "today") or (days <= 7 and "week") or (days <= 30 and "month") or "longer"
      end
    end
    out.seen[bucket] = out.seen[bucket] + 1
  end
  out.average = counted > 0 and sum / counted or 0
  return out
end

-- Who joined and who left in the last `days` days (newest first), from the
-- roster history: the events ({ t, k = "join" or "leave", n = name }), then how
-- many joined and how many left.
function Census:Comings(days)
  local now, span = HSQ.Util.Now(), (days or 30) * DAY
  local out, joined, left = {}, 0, 0
  for _, e in ipairs(HSQ.History:Events()) do
    if e.t and now - e.t <= span then
      if e.k == "join" then
        joined = joined + 1
        out[#out + 1] = e
      elseif e.k == "leave" then
        left = left + 1
        out[#out + 1] = e
      end
    end
  end
  return out, joined, left
end

-- One member's professions as they shared them (their profession windows and
-- their character sheet): a list of { name, skill } sorted by name, or nil when
-- nothing is known. The second result is true when they asked to keep them private.
function Census:ProfessionsOf(name)
  if name ~= HSQ.Members.me and HSQ.Privacy:Asked(name, "professions") then return nil, true end
  local skills, found = {}, false
  local people = HSQ.Professions and HSQ.Professions:People()
  local person = people and people[name]
  if person and type(person.profs) == "table" then
    for prof, p in pairs(person.profs) do
      if type(prof) == "string" then
        skills[prof] = type(p) == "table" and tonumber(p.skill) or false
        found = true
      end
    end
  end
  local gear = HSQ.Gear and HSQ.Gear:Get(name)
  if gear and type(gear.profs) == "table" then
    for _, p in ipairs(gear.profs) do
      -- (the higher of the two numbers: a gathering skill is only read when its window opens)
      if type(p) == "table" and type(p.n) == "string" and (not skills[p.n] or (tonumber(p.r) or 0) > skills[p.n]) then
        skills[p.n] = tonumber(p.r) or false
        found = true
      end
    end
  end
  if not found then return nil, false end
  local out = {}
  for prof, skill in pairs(skills) do out[#out + 1] = { name = prof, skill = skill or nil } end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out, false
end

-- How many members have each profession, from what members shared: a list of
-- { name, count, top, holders, members } (most common first), then how many
-- members shared any. members = { { name, skill } } with the highest skill first
-- (a member whose skill is not known last, then by name); top = the highest skill
-- (nil when none is known); holders = the names that have it. A member who keeps
-- professions private is in none of it (ProfessionsOf gives nothing for them).
function Census:ProfessionCounts()
  local counts, who, sharers = {}, {}, 0
  for name in pairs(HSQ.Members.byName) do
    local profs = self:ProfessionsOf(name)
    if profs then
      sharers = sharers + 1
      for _, p in ipairs(profs) do
        counts[p.name] = (counts[p.name] or 0) + 1
        local list = who[p.name]
        if not list then list = {}; who[p.name] = list end
        list[#list + 1] = { name = name, skill = p.skill }
      end
    end
  end
  local out = {}
  for prof, n in pairs(counts) do
    local list = who[prof]
    table.sort(list, function(a, b)
      if (a.skill or -1) ~= (b.skill or -1) then return (a.skill or -1) > (b.skill or -1) end
      return a.name < b.name
    end)
    local top, holders = list[1].skill, {}
    if top then
      for _, m in ipairs(list) do
        if m.skill == top then holders[#holders + 1] = m.name end
      end
    end
    out[#out + 1] = { name = prof, count = n, top = top, holders = holders, members = list }
  end
  table.sort(out, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    return a.name < b.name
  end)
  return out, sharers
end

-- Has this member's own Hearthsquare been heard from? True when they wrote a
-- guild record themselves (only their own addon can) or shared their professions.
function Census:UsesAddon(name)
  if name == HSQ.Members.me then return true end
  if not self.authors or self.authorsVersion ~= Ledger.version then
    local authors = {}
    for chain, d in pairs(Ledger:Digest()) do
      local author = Ledger.Author(chain)
      if author and (d.v or 0) > 0 then authors[author] = true end
    end
    self.authors, self.authorsVersion = authors, Ledger.version
  end
  if self.authors[name] then return true end
  local people = HSQ.Professions and HSQ.Professions:People()
  return (people ~= nil and people[name] ~= nil) or false
end
