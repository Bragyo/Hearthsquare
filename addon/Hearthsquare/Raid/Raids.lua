-- Raid nights: start/end, attendance snapshots, boss kills (from the game's
-- encounter events, confirmed in Phase 0) and the Warmarks they earn.
-- One person records (an officer or the team's leader); everyone else syncs it.
local _, HSQ = ...
local Raids = HSQ:NewModule("Raids")
local Ledger, L, Util = HSQ.Ledger, HSQ.L, HSQ.Util

local SNAPSHOT_EVERY = 10 * 60
Raids.MAX_HOURS = 12 -- a raid still "running" after this long is ended at login

-- A team's leader may record that team's raids. The team always comes from the
-- raid's own start record ("att" and "boss" name the raid as d.raid, "raid"
-- records as d.id), never from what the new record claims.
local function recorderAllowed(author, d)
  local id = d.raid or d.id
  local r = id and Raids:Get(id)
  local team = (r and r.team) or (d.act == "start" and d.team) or nil
  return team ~= nil and HSQ.Teams:IsLeader(team, author)
end

local function names(t)
  if t == nil then return true end
  if type(t) ~= "table" then return false end
  for _, n in ipairs(t) do if type(n) ~= "string" then return false end end
  return true
end

Ledger:RegisterKind("raid", {
  right = "events.manage", allow = recorderAllowed,
  -- "take": the recording of a running raid goes to the author (Raids:TakeOver)
  validate = function(d)
    return type(d) == "table" and type(d.id) == "string" and (d.act == "start" or d.act == "end" or d.act == "take")
  end,
})
Ledger:RegisterKind("att", {
  right = "events.manage", allow = recorderAllowed,
  validate = function(d) return type(d) == "table" and type(d.raid) == "string" and names(d.names) and names(d.bench) end,
})
Ledger:RegisterKind("boss", {
  right = "events.manage", allow = recorderAllowed,
  validate = function(d) return type(d) == "table" and type(d.raid) == "string" and type(d.enc) == "number" and names(d.names) end,
})

---------------------------------------------------------------------------
-- Reading raid history
---------------------------------------------------------------------------
-- All raids: id -> { id, team, start, finish, zone, by, taken, snaps = {...}, bosses = {...} }
-- by: who started it. taken: who took the recording over last (nil: nobody did).
function Raids:Index()
  if self.cacheIndex and self.cacheIndex.stamp == Ledger.version then return self.cacheIndex.data end
  local out = {}
  for _, e in ipairs(Ledger:Entries("raid")) do
    local r = out[e.d.id] or { id = e.d.id, snaps = {}, bosses = {} }
    out[e.d.id] = r
    if e.d.act == "start" then
      -- the first start record decides the team; a later one can't move the raid
      if not r.start then r.team, r.start, r.zone, r.by = e.d.team, e.t, e.d.zone, Ledger.Author(e.c) end
    elseif e.d.act == "take" then
      if not r.finish then r.taken = Ledger.Author(e.c) end -- the latest one names the recorder
    elseif not r.finish then r.finish = e.t end
  end
  for _, e in ipairs(Ledger:Entries("att")) do
    local r = out[e.d.raid]
    if r then r.snaps[#r.snaps + 1] = { t = e.t, names = e.d.names or {}, bench = e.d.bench or {} } end
  end
  for _, e in ipairs(Ledger:Entries("boss")) do
    local r = out[e.d.raid]
    if r then r.bosses[#r.bosses + 1] = { t = e.t, enc = e.d.enc, name = e.d.name, diff = e.d.diff, names = e.d.names or {} } end
  end
  self.cacheIndex = { stamp = Ledger.version, data = out }
  return out
end

function Raids:Get(id) return self:Index()[id] end

-- Who records this raid: whoever took it over last, else whoever started it.
function Raids.Recorder(r)
  return type(r) == "table" and (r.taken or r.by) or nil
end

-- The team's raid that is being recorded right now, by the guild's records:
-- started, not ended, and not older than MAX_HOURS (one left open for ever
-- must not stop the team from raiding again). nil when there is none.
function Raids:Open(teamId)
  local now, best = Util.Now(), nil
  for _, r in pairs(self:Index()) do
    if r.team == teamId and r.start and not r.finish and now - r.start <= Raids.MAX_HOURS * 3600
      and (not best or r.start > best.start) then
      best = r
    end
  end
  return best
end

-- Raids of a team, newest first.
function Raids:ForTeam(teamId)
  local out = {}
  for _, r in pairs(self:Index()) do if r.team == teamId and r.start then out[#out + 1] = r end end
  table.sort(out, function(a, b) return a.start > b.start end)
  return out
end

local function setOf(list)
  local s = {}
  for _, n in ipairs(list or {}) do s[n] = true end
  return s
end

-- Attendance over a team's last `count` raids (pure enough to test):
-- name -> { attended, benched, held, pct, last }
function Raids.AttendanceFrom(raids, count, mapName)
  mapName = mapName or function(n) return n end
  local out, held = {}, 0
  for i = 1, math.min(count or 10, #raids) do
    local r = raids[i]
    held = held + 1
    local here, benched = {}, {}
    for _, s in ipairs(r.snaps) do
      for _, n in ipairs(s.names) do here[mapName(n)] = true end
      for _, n in ipairs(s.bench) do benched[mapName(n)] = true end
    end
    for n in pairs(here) do
      local a = out[n] or { attended = 0, benched = 0 }
      a.attended = a.attended + 1
      a.last = math.max(a.last or 0, r.start or 0)
      out[n] = a
    end
    for n in pairs(benched) do
      if not here[n] then
        local a = out[n] or { attended = 0, benched = 0 }
        a.benched = a.benched + 1
        out[n] = a
      end
    end
  end
  for _, a in pairs(out) do
    a.held = held
    -- standby counts as attending
    a.pct = held > 0 and (a.attended + a.benched) / held or 0
  end
  return out, held
end

-- Kept until the guild's records change: the loot session asks for it once
-- per raider and per open item, and a long history is slow to count each time.
-- (Callers only read the result.)
function Raids:Attendance(teamId, count)
  local cache = self.attCache
  if not cache or cache.stamp ~= Ledger.version then
    cache = { stamp = Ledger.version }
    self.attCache = cache
  end
  local key = tostring(teamId) .. "\1" .. tostring(count or 10)
  local hit = cache[key]
  if not hit then
    local out, held = Raids.AttendanceFrom(self:ForTeam(teamId), count, function(n) return HSQ.Alts and HSQ.Alts:MainOf(n) or n end)
    hit = { out = out, held = held }
    cache[key] = hit
  end
  return hit.out, hit.held
end

-- Boss progress for a team: encounter -> { name, first, kills, lastWeek }
function Raids:Progress(teamId)
  local out = {}
  for _, r in ipairs(self:ForTeam(teamId)) do
    for _, b in ipairs(r.bosses) do
      local p = out[b.enc] or { name = b.name, kills = 0 }
      p.kills = p.kills + 1
      p.first = math.min(p.first or b.t, b.t)
      p.last = math.max(p.last or 0, b.t)
      out[b.enc] = p
    end
  end
  return out
end

-- Warmarks earned in one raid (pure): name -> amount
--   on time (in the first snapshot), each boss killed while present, stayed to
--   the end (in the last snapshot); standby earns what a full attendee earned.
function Raids.EarnedIn(raid, cfg)
  local out = {}
  local snaps = raid.snaps
  if #snaps == 0 then return out end
  local first, last = setOf(snaps[1].names), setOf(snaps[#snaps].names)
  -- a boss killed after the last attendance check also proves who stayed
  local lastBoss = raid.bosses[#raid.bosses]
  if lastBoss and lastBoss.t and snaps[#snaps].t and lastBoss.t > snaps[#snaps].t then
    for _, n in ipairs(lastBoss.names or {}) do last[n] = true end
  end
  local everyone, benched = {}, {}
  for _, s in ipairs(snaps) do
    for _, n in ipairs(s.names) do everyone[n] = true end
    for _, n in ipairs(s.bench) do benched[n] = true end
  end
  local full = (cfg.onTime or 0) + (cfg.stay or 0) + #raid.bosses * (cfg.boss or 0)
  for n in pairs(everyone) do
    local amount = 0
    if first[n] then amount = amount + (cfg.onTime or 0) end
    if last[n] then amount = amount + (cfg.stay or 0) end
    for _, b in ipairs(raid.bosses) do
      if setOf(b.names)[n] then amount = amount + (cfg.boss or 0) end
    end
    if amount > 0 then out[n] = amount end
  end
  if cfg.benchSame ~= false then
    for n in pairs(benched) do if not everyone[n] and full > 0 then out[n] = full end end
  end
  return out
end

---------------------------------------------------------------------------
-- Recording a raid (on the recorder's client)
---------------------------------------------------------------------------
local function groupNames()
  local out, seen = {}, {}
  local function add(unit)
    local n = Util.UnitName(unit)
    if n and not seen[n] then seen[n] = true; out[#out + 1] = n end
  end
  add("player")
  if IsInRaid() then
    for i = 1, 40 do
      local ok, name = pcall(GetRaidRosterInfo, i)
      local n = ok and Util.FullName(name)
      if n and not seen[n] then seen[n] = true; out[#out + 1] = n end
    end
  elseif IsInGroup() then
    for i = 1, 4 do add("party" .. i) end
  end
  return out
end
Raids.GroupNames = groupNames

-- The names in my group, and whether that is everybody. Inside instances and
-- in combat the game can hide names: then the list is short, and nothing may
-- be decided from who is missing from it. Outside a group: just me, and sure.
function Raids.GroupKnown()
  local list = groupNames()
  if not (IsInGroup and IsInGroup()) then return list, true end
  if #list <= 1 then return list, false end
  local count = _G.GetNumGroupMembers
  if type(count) == "function" then
    local ok, n = pcall(count)
    if ok and not Util.IsSecret(n) and type(n) == "number" and n > #list then return list, false end
  end
  return list, true
end

-- A player's standing in my group, from the game itself (a message cannot
-- fake it): 2 = leader, 1 = raid assistant, 0 = member, false = not in my
-- group. nil when the game would not say (names can be hidden in instances).
function Raids.GroupRole(name)
  if type(name) ~= "string" then return false end
  local hidden, seen = false, 0
  if IsInRaid() then
    for i = 1, 40 do
      local ok, who, rank = pcall(GetRaidRosterInfo, i)
      if ok and who ~= nil then
        if Util.IsSecret(who) or Util.IsSecret(rank) then
          hidden = true
        elseif Util.FullName(who) == name then
          return type(rank) == "number" and rank or 0
        else
          seen = seen + 1
        end
      end
    end
  elseif IsInGroup() then
    local isLeader = _G.UnitIsGroupLeader
    for _, unit in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
      local ok, who, surname = pcall(UnitName, unit) -- two values: first name, surname
      if ok and who ~= nil then
        if Util.IsSecret(who) or Util.IsSecret(surname) then
          hidden = true
        elseif Util.FullName(who, surname) == name then
          local okL, lead = pcall(isLeader, unit)
          if not okL or Util.IsSecret(lead) then return nil end
          return lead and 2 or 0
        elseif unit ~= "player" then
          seen = seen + 1
        end
      end
    end
  else
    return false
  end
  -- names hidden, or the game listed nobody but me: it has not said who leads
  if hidden or seen == 0 then return nil end
  return false
end

-- May this player open a loot session or a reserve sheet for my group? The
-- group's leader or an assistant may. When the game hides who leads (inside
-- some instances), a guildmate with the right to run loot is taken instead.
-- The game's master looter by name, or nil (another loot method, nobody, or a
-- name the game hides). Only the group's leader can make somebody that.
function Raids.MasterLooter()
  local P = _G.C_PartyInfo
  if not (P and P.GetLootMethod) then return nil end
  local ok, method, inParty, inRaid = pcall(P.GetLootMethod)
  if not ok or Util.IsSecret(method) or Util.IsSecret(inParty) or Util.IsSecret(inRaid) then return nil end
  if method ~= 2 then return nil end -- Enum.LootMethod.Masterlooter
  if IsInRaid() then
    if type(inRaid) ~= "number" then return nil end
    local okR, who = pcall(GetRaidRosterInfo, inRaid)
    return okR and Util.FullName(who) or nil
  end
  if inParty == 0 then return HSQ.Members.me end
  return type(inParty) == "number" and Util.UnitName("party" .. inParty) or nil
end

function Raids.MayLeadLoot(name)
  if type(name) == "string" and Raids.MasterLooter() == name then return true end
  local role = Raids.GroupRole(name)
  if role == nil then return HSQ.Permissions:Has(name, "loot.run") end
  return role ~= false and role >= 1
end

function Raids:Current()
  local cur = HSQ.DB.char.raid
  if cur and HSQ.DB:GuildKey() == cur.guild then return cur end
  return nil
end

function Raids:CanRecord(teamId)
  return HSQ.Teams:CanManage(teamId)
end

-- Records of the running raid that could not be written when they happened
-- (the game can hide the guild's name inside an instance, and then nothing can
-- be written): kept with the raid, which is saved, and written with the next
-- record. One that is refused for good (no right, not valid) is dropped.
local REFUSED = { ["no right"] = true, ["invalid data"] = true, ["too large"] = true, ["unknown kind"] = true }
local function flush(cur)
  local list = cur.unsaved
  if type(list) ~= "table" then cur.unsaved = nil; return end
  while list[1] do
    local e, err = Ledger:Add(list[1].k, list[1].d)
    if not e and not REFUSED[err or ""] then return end
    table.remove(list, 1)
  end
  cur.unsaved = nil
end

-- Returns the entry; or nil, the reason, and whether the record is kept for later.
local function write(cur, kind, data)
  flush(cur)
  local e, err = Ledger:Add(kind, data)
  if e then return e end
  if REFUSED[err or ""] then return nil, err, false end
  cur.unsaved = type(cur.unsaved) == "table" and cur.unsaved or {}
  if #cur.unsaved >= 40 then return nil, err, false end
  cur.unsaved[#cur.unsaved + 1] = { k = kind, d = data }
  return nil, err, true
end

function Raids:Snapshot()
  local cur = self:Current()
  if not cur then return end
  flush(cur)
  local bench = {}
  for n in pairs(cur.bench or {}) do bench[#bench + 1] = n end
  local present = groupNames()
  -- Skip a check that only sees me: names are hidden right now, or the raid has
  -- already disbanded (so "stayed to the end" is judged from the last real check).
  if #present <= 1 and (IsInGroup() or (cur.most or 0) > 1) then return end
  cur.most = math.max(cur.most or 0, #present)
  cur.last = present
  Ledger:Add("att", { raid = cur.id, names = present, bench = bench })
end

-- Go on recording a raid that is in the guild's records (mine, lost on this
-- PC; or one I just took over): the same raid, the same id.
local function adopt(self, r)
  local bench = {}
  local last = r.snaps[#r.snaps]
  for _, n in ipairs(last and last.bench or {}) do bench[n] = true end
  HSQ.DB.char.raid = { id = r.id, team = r.team, guild = HSQ.DB:GuildKey(), started = r.start, bench = bench }
  self:Snapshot()
  self:StartTicker()
  HSQ:Fire("RAID_CHANGED")
  return r.id
end

local function stopHere(self)
  HSQ.DB.char.raid = nil
  if self.ticker then self.ticker:Cancel(); self.ticker = nil end
  HSQ:Fire("RAID_CHANGED")
end

-- Returns the raid's id; or nil, why, and (when somebody else is recording
-- this team's raid) that raid, which Raids:TakeOver can continue. A raid has
-- one recording: a second start would give one night two histories.
function Raids:Start(teamId)
  if self:Current() then return nil, L["A raid is already running."] end
  if not self:CanRecord(teamId) then return nil, L["You can't record raids for this team."] end
  local open = self:Open(teamId)
  if open then
    local who = Raids.Recorder(open)
    if who == HSQ.Members.me then return adopt(self, open) end
    return nil, string.format(L["%s is already recording this team's raid."], who or "?"), open
  end
  local id = Util.NewId("r")
  local ok, why = Ledger:Add("raid", { id = id, team = teamId, act = "start", zone = GetRealZoneText and GetRealZoneText() or nil })
  if not ok then return nil, why end
  HSQ.DB.char.raid = { id = id, team = teamId, guild = HSQ.DB:GuildKey(), started = Util.Now(), bench = {} }
  self:Snapshot()
  self:StartTicker()
  HSQ:Fire("RAID_CHANGED")
  return id
end

-- Take the recording of a running raid over from whoever has it (they went
-- offline, or handed it on). It stays the same raid; their addon stops
-- recording when it hears of this (Raids:CheckMine).
function Raids:TakeOver(id)
  if self:Current() then return nil, L["A raid is already running."] end
  local r = self:Get(id)
  if not (r and r.start) or r.finish then return nil, L["That raid is over."] end
  if not self:CanRecord(r.team) then return nil, L["You can't record raids for this team."] end
  if Raids.Recorder(r) ~= HSQ.Members.me then
    local e, why = Ledger:Add("raid", { id = id, act = "take" })
    if not e then return nil, why end
  end
  return adopt(self, r)
end

-- The raid I record, by the guild's records: when somebody ended it, or took
-- the recording over, mine stops here.
function Raids:CheckMine()
  local cur = self:Current()
  if not cur then return end
  local r = self:Get(cur.id)
  if not (r and r.start) then return end -- my start record is not counted here yet
  local who = Raids.Recorder(r)
  if r.finish then
    stopHere(self)
    HSQ:Print(L["The raid was ended, so recording stopped here."])
  elseif who and who ~= HSQ.Members.me then
    stopHere(self)
    HSQ:Print(string.format(L["%s took over recording the raid, so recording stopped here."], who))
  end
end

function Raids:SetBench(name, on)
  local cur = self:Current()
  if cur then cur.bench[name] = on and true or nil; HSQ:Fire("RAID_CHANGED") end
end

-- Returns the raid's id; or nil and why. The raid ends here only when its
-- end is in the guild's records: otherwise it would stay open there for ever
-- while this client believed it closed.
function Raids:End()
  local cur = self:Current()
  if not cur then return nil end
  self:Snapshot()
  local e, err = Ledger:Add("raid", { id = cur.id, act = "end" })
  if not e then
    HSQ:Debug("raid end not recorded:", err)
    if err == "no right" then
      -- nothing I write for this team counts any more
      stopHere(self)
      return nil, L["You can no longer record raids for this team, so recording stopped here. An officer can end the raid."]
    end
    return nil, L["The end of the raid could not be saved for the guild, so the raid is still running. Try again."]
  end
  stopHere(self)
  return cur.id
end

function Raids:StartTicker()
  if self.ticker then self.ticker:Cancel() end
  self.ticker = HSQ:Ticker(SNAPSHOT_EVERY, function() Raids:Snapshot() end, "Raids")
end

function Raids:OnEncounterEnd(encounterID, name, difficultyID, groupSize, success)
  local cur = self:Current()
  if not cur or Util.IsSecret(success) or Util.IsSecret(encounterID) then return end
  if success ~= 1 or type(encounterID) ~= "number" then return end
  local bossName = (type(name) == "string" and not Util.IsSecret(name)) and name or nil
  local function plain(n) return (type(n) == "number" and not Util.IsSecret(n)) and n or nil end
  local present = groupNames()
  -- names can be hidden during a fight: fall back to the last attendance check
  if #present <= 1 and cur.last and #cur.last > 1 then present = cur.last end
  local e, _, kept = write(cur, "boss", { raid = cur.id, enc = encounterID, name = bossName, diff = plain(difficultyID), size = plain(groupSize), names = present })
  if HSQ.Notify then
    local text = L["%s: recorded for attendance and Warmarks."]
    if not e then
      text = kept and L["%s: not saved yet. It is kept and saved for the guild as soon as that is possible."]
        or L["%s: could not be saved for the guild."]
    end
    HSQ.Notify:Show({ title = L["Boss defeated"], text = string.format(text, bossName or L["A boss"]),
      icon = "Interface\\Icons\\Achievement_Boss_Ragnaros" })
  end
end

function Raids:OnEnable()
  HSQ:OnWoW("ENCOUNTER_END", function(...) Raids:OnEncounterEnd(...) end)
  -- once the game has named the guild (a raid belongs to one guild)
  HSQ.DB:WhenGuildKnown(function()
    local cur = Raids:Current()
    -- a raid left running overnight is closed, so it can be paid out
    if cur and Util.Now() - (cur.started or 0) > Raids.MAX_HOURS * 3600 then Raids:End()
    elseif cur then Raids:StartTicker() end
  end)
  HSQ:On("LEDGER_CHANGED", function()
    Raids.cacheIndex = nil
    HSQ.SafeCall(Raids.CheckMine, Raids)
  end)
end
