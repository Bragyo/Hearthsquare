-- Raid loot: what the black windows run (docs/RAID-LOOT-PLAN.md).
--
-- A run is one raid night: which system, its rules, and every drop on its way
-- from the boss to the winner. A drop is always in one state:
--   wait   nobody rolls yet (on the boss, or in the master looter's bags)
--   roll   the raid rolls; at most one item at a time, so a /roll is never
--          for the wrong item
--   count  the last seconds, counted down in raid chat; rolls still count
--   check  the roll is over. NOTHING goes on by itself from here: the master
--          looter looks at every roll and confirms (the user, 2026-12-24)
--   won    confirmed, the raid was told; the item is still to be handed over
--   given  handed over
--
-- Who wins is decided by Loot/Decide.lua through the live session of
-- Loot/Session.lua, which also writes the guild's record, so every system the
-- guild has works here too. In a raid without the guild nothing is written.
local _, HSQ = ...
local RaidLoot = HSQ:NewModule("RaidLoot")
local L, Util, Items, Session, Charter, Decide = HSQ.L, HSQ.Util, HSQ.Items, HSQ.Session, HSQ.Charter, HSQ.Decide
local Settings = HSQ.Settings

Settings:Define({
  key = "raidLootAsk", category = "loot", default = true,
  label = "Ask me to set up raid loot",
  help = "When you lead a raid, or switch your group to Master Looter, a small window asks once whether to set up loot. It never opens in a fight.",
})

RaidLoot.KEEP_HOURS = 12
RaidLoot.COUNT_FROM = 5       -- "Roll ending in 5"
RaidLoot.AFTER_ZERO = 1       -- a roll sent at the last moment is still on its way
RaidLoot.TIMES = { 15, 20, 30, 45, 60, 90 }
RaidLoot.GRACES = { 0, 30, 60, 120, 180 }
RaidLoot.MAX_LOG = 160        -- rolls kept for one item
RaidLoot.MAX_DROPS = 200
RaidLoot.LINE = 250           -- bytes of one chat line

-- The systems, in the order of the set-up window. guild: only in a guild run.
-- bundle: the ready-made rules behind it (Loot/Charter.lua).
RaidLoot.SYSTEMS = {
  { key = "guild", icon = "people", label = "Guild rules", help = "Set by your Guild Master and officers", guild = true },
  { key = "sr", icon = "tag", label = "Soft res", help = "Reserve before the raid" },
  { key = "plusone", icon = "dice", label = "Roll +1", help = "Fewest wins goes first" },
  { key = "msos", icon = "swords", label = "MS/OS", help = "Main spec before off spec" },
  { key = "wm", icon = "coins", label = "Warmarks", help = "Earned points decide", guild = true, bundle = "sr_wm", preset = "sr_wm" },
  { key = "council", icon = "scales", label = "Loot council", help = "The players you choose vote", bundle = "council" },
  { key = "bid", icon = "gavel", label = "Bidding", help = "Highest bid wins", guild = true, bundle = "bid", preset = "bid" },
  { key = "ratio", icon = "chart", label = "EPGP-style", help = "Effort against gear", guild = true, bundle = "ratio", preset = "ratio" },
  { key = "prio", icon = "list", label = "Priority lists", help = "The officers' order decides", guild = true, bundle = "prio" },
}
RaidLoot.BY_KEY = {}
for _, s in ipairs(RaidLoot.SYSTEMS) do RaidLoot.BY_KEY[s.key] = s end

-- The game's loot methods (Enum.LootMethod), in the order the window shows them.
RaidLoot.METHODS = {
  -- (game: the client's own name for it, in its own language)
  { value = 0, label = "Free for All", game = "LOOT_FREE_FOR_ALL" }, { value = 1, label = "Round Robin", game = "LOOT_ROUND_ROBIN" },
  { value = 3, label = "Group Loot", game = "LOOT_GROUP_LOOT" }, { value = 4, label = "Need Before Greed", game = "LOOT_NEED_BEFORE_GREED" },
  { value = 2, label = "Master Looter", game = "MASTER_LOOTER" },
}
RaidLoot.MASTER = 2

local BASE = { sys = "sr", minQ = 3, timer = false, per = 2, twice = false, plus = false, open = "msos", grace = 60, show = true, votes = "council", tell = "why" }

RaidLoot.run = nil -- the night I run, also in HSQ.DB.char.raidLoot

local function me() return HSQ.Members.me end
local function inFight() return _G.InCombatLockdown ~= nil and _G.InCombatLockdown() and true or false end

function RaidLoot.TimeText(secs)
  if secs >= 60 and secs % 60 == 0 then return Util.Plural(secs / 60, L["1 minute"], L["%d minutes"]) end
  return Util.Plural(secs, L["1 second"], L["%d seconds"])
end

function RaidLoot:Changed()
  HSQ:Fire("RAID_LOOT_CHANGED")
end

---------------------------------------------------------------------------
-- The raid
---------------------------------------------------------------------------
-- Names in my raid, me included. sure = false when the game hides some.
function RaidLoot:Players()
  local run = self.run
  if run and run.practice then return run.players, true end
  return HSQ.Raids.GroupKnown()
end

function RaidLoot:ClassOf(name)
  local run = self.run
  if run and run.practice and run.classes[name] then return run.classes[name] end
  local m = HSQ.Members:Get(name)
  if m and m.class then return m.class end
  if IsInRaid() then
    for i = 1, 40 do
      local ok, who, _, _, _, _, file = pcall(GetRaidRosterInfo, i)
      if ok and who and not Util.IsSecret(who) and Util.FullName(who) == name and type(file) == "string" and not Util.IsSecret(file) then return file end
    end
  end
  for _, unit in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
    if Util.UnitName(unit) == name and _G.UnitClass then
      local ok, _, file = pcall(_G.UnitClass, unit)
      if ok and type(file) == "string" and not Util.IsSecret(file) then return file end
    end
  end
end

-- The winner's spec, when their own Hearthsquare shared it. nil = not known.
function RaidLoot:SpecOf(name)
  local run = self.run
  if run and run.practice then return run.specs and run.specs[name] or nil end
  local g = HSQ.Gear and HSQ.Gear.Get and HSQ.Gear:Get(name)
  local spec = type(g) == "table" and g.spec
  return type(spec) == "string" and spec ~= "" and spec or nil
end

-- Which raid team is with me? The team most of the raid is on, when the leader
-- is a guildmate and at least half of the raid is in the guild. Returns the
-- team, and every other team that fits as well.
function RaidLoot:WhichTeam()
  if not HSQ.DB:GuildKey() then return nil, {} end
  local _, where = IsInInstance()
  if where == "party" then return nil, {} end -- (five friends in a dungeon are not the raid team: its rules stay as they are)
  local here = self:Players()
  if #here < 1 then return nil, {} end
  local guildies = 0
  for _, n in ipairs(here) do if HSQ.Members:Has(n) then guildies = guildies + 1 end end
  if guildies * 2 < #here then return nil, {} end
  local fits = {}
  for _, t in ipairs(HSQ.Teams:All()) do
    local on = 0
    if type(t.members) == "table" then
      for _, n in ipairs(here) do
        if t.members[n] or (HSQ.Alts and t.members[HSQ.Alts:MainOf(n) or ""]) then on = on + 1 end
      end
      if on * 2 >= #here then fits[#fits + 1] = { team = t, on = on } end
    else
      fits[#fits + 1] = { team = t, on = 0 } -- a team without a list is everybody
    end
  end
  -- an event of one of them around now settles a doubt
  local near = {}
  for _, ev in ipairs(HSQ.Events and HSQ.Events:All() or {}) do
    if ev.team and type(ev.when) == "number" and math.abs(ev.when - Util.Now()) < 4 * 3600 then near[ev.team] = true end
  end
  table.sort(fits, function(a, b)
    if (near[a.team.id] or false) ~= (near[b.team.id] or false) then return near[a.team.id] or false end
    if a.on ~= b.on then return a.on > b.on end
    return a.team.name < b.team.name
  end)
  local list = {}
  for i, f in ipairs(fits) do list[i] = f.team end
  return list[1], list
end

-- The systems I can choose for this team (nil = a raid without the guild):
-- { key, label, help, icon, ok, why }.
function RaidLoot:Systems(teamId)
  local out = {}
  local can = teamId ~= nil and Session:CanRun(teamId)
  for _, s in ipairs(self.SYSTEMS) do
    if teamId ~= nil or not s.guild then
      local ok = not s.guild or can
      out[#out + 1] = { key = s.key, label = L[s.label], help = L[s.help], icon = s.icon, ok = ok,
        why = not ok and L["Only officers and this team's raid leaders can use the guild's loot rules."] or nil }
    end
  end
  return out
end

function RaidLoot:SystemLabel(key)
  local s = self.BY_KEY[key]
  return s and L[s.label] or ""
end

-- Does this set-up work with soft reserves? (Soft res itself, and guild rules
-- that have a line for reserved items.)
function RaidLoot:UsesReserves(setup)
  if not setup then return false end
  if setup.sys == "sr" then return true end
  if setup.sys == "wm" then return true end
  if setup.sys == "guild" and setup.team then
    local c = Charter:ForTeam(setup.team)
    for _, r in ipairs(c and c.rules or {}) do if r.match and r.match.reserved then return true end end
  end
  return false
end

---------------------------------------------------------------------------
-- The set-up: kept per raid team on this account, and for raids without the
-- guild on this character.
---------------------------------------------------------------------------
local function store(teamId)
  if teamId then
    local g = HSQ.DB:Guild()
    if not g then return nil end
    g.raidLootSetup = type(g.raidLootSetup) == "table" and g.raidLootSetup or {}
    return g.raidLootSetup, teamId
  end
  return HSQ.DB.char, "raidLootSetup"
end

local function among(v, list, other)
  for _, x in ipairs(list) do if x == v then return v end end
  return other
end

-- A set-up with every field present and sane, whatever was saved.
function RaidLoot:Clean(d)
  d = type(d) == "table" and d or {}
  local out = {}
  out.sys = self.BY_KEY[d.sys] and d.sys or BASE.sys
  out.minQ = among(d.minQ, { 2, 3, 4 }, BASE.minQ)
  out.timer = among(d.timer, self.TIMES, false)
  out.per = among(d.per, { 1, 2, 3, 4 }, BASE.per)
  out.open = among(d.open, { "msos", "plusone", "open" }, BASE.open)
  out.grace = among(d.grace, self.GRACES, BASE.grace)
  out.twice, out.plus, out.show = d.twice == true, d.plus == true, d.show ~= false
  out.de = type(d.de) == "string" and d.de ~= "" and d.de or nil
  out.bank = type(d.bank) == "string" and d.bank ~= "" and d.bank or nil
  out.votes, out.tell, out.selfVote = among(d.votes, self.VOTES, BASE.votes), among(d.tell, self.TELLS, BASE.tell), d.selfVote == true
  out.council = RaidLoot.NameSet(d.council, self.MAX_COUNCIL)
  out.hard = RaidLoot.CleanHard(d.hard)
  out.blocked = {}
  for id, on in pairs(type(d.blocked) == "table" and d.blocked or {}) do if type(id) == "number" and on then out.blocked[id] = true end end
  return out
end

-- What was used last with this team (or without the guild): set-up, true when
-- there was one.
function RaidLoot:Saved(teamId)
  local t, key = store(teamId)
  local had = t and type(t[key]) == "table"
  local d = self:Clean(had and t[key] or nil)
  local s = self.BY_KEY[d.sys]
  if s.guild and (teamId == nil or not Session:CanRun(teamId)) then d.sys, had = BASE.sys, false end
  d.team = teamId
  return d, had and true or false
end

function RaidLoot:Keep(setup)
  local t, key = store(setup.team)
  if t then t[key] = self:Clean(setup) end
end

---------------------------------------------------------------------------
-- The game's loot method
---------------------------------------------------------------------------
function RaidLoot:Method()
  local P = _G.C_PartyInfo
  if not (P and P.GetLootMethod) then return nil end
  local ok, m = pcall(P.GetLootMethod)
  if not ok or type(m) ~= "number" or Util.IsSecret(m) then return nil end
  return m, m == self.MASTER and HSQ.Raids.MasterLooter() or nil
end

-- The methods this group can choose, for the dropdown.
function RaidLoot:MethodList()
  local P, out = _G.C_PartyInfo, {}
  for _, m in ipairs(self.METHODS) do
    local ok, yes = true, true
    if P and P.IsLootMethodAvailable then ok, yes = pcall(P.IsLootMethodAvailable, m.value) end
    if not ok or Util.IsSecret(yes) or yes ~= false then out[#out + 1] = { value = m.value, label = type(_G[m.game]) == "string" and _G[m.game] or L[m.label] } end
  end
  return out
end

function RaidLoot:AmLeader()
  local run = self.run
  if run and run.practice then return true end
  local fn = _G.UnitIsGroupLeader
  if type(fn) ~= "function" then return false end
  local ok, yes = pcall(fn, "player")
  return ok and not Util.IsSecret(yes) and yes == true
end

-- Set the method (and, for Master Looter, who and from which quality). The game
-- marks this call as restricted, so whether it took is looked at a moment
-- later: done(true), or done(false, what to do instead).
function RaidLoot:SetMethod(method, looter, minQ, done)
  local P = _G.C_PartyInfo
  local function finish()
    local now, who = RaidLoot:Method()
    local good = now == method and (method ~= RaidLoot.MASTER or not looter or who == nil or who == looter)
    if good and minQ and _G.SetLootThreshold then pcall(_G.SetLootThreshold, minQ) end
    if done then
      done(good, not good and L["The game did not take it. Right-click your own portrait and choose the loot method there."] or nil)
    end
    RaidLoot:Changed()
  end
  local now, who = self:Method()
  if now == method and (method ~= self.MASTER or looter == nil or who == looter) then finish(); return end
  if P and P.SetLootMethod then
    if method == self.MASTER then pcall(P.SetLootMethod, method, Util.LinkName(looter or me())) else pcall(P.SetLootMethod, method) end
  end
  C_Timer.After(1.5, finish)
end

---------------------------------------------------------------------------
-- What is said. One line after another: the game drops lines sent too fast.
---------------------------------------------------------------------------
local lines, speaking = {}, false
local function speak()
  local x = table.remove(lines, 1)
  if not x then speaking = false; return end
  speaking = true
  if x.practice then
    local run = RaidLoot.run
    if run and run.practice then
      run.said[#run.said + 1] = { text = x.text, to = x.to }
      HSQ:Fire("RAID_LOOT_SAID", x.text, x.to)
    end
  else
    local channel = x.to and "WHISPER" or (IsInRaid() and "RAID") or (IsInGroup() and "PARTY") or nil
    if channel then Util.SendChat(x.text, channel, x.to) end
  end
  if x.after then HSQ.SafeCall(x.after) end
  C_Timer.After(x.to and 0.6 or 0.35, speak)
end

-- to = nil: the raid. now = true: before anything that waits (the countdown).
function RaidLoot:Say(text, to, after, now)
  if type(text) ~= "string" or text == "" then return end
  local x = { text = text, to = to, after = after, practice = self.run and self.run.practice or nil }
  if now then table.insert(lines, 1, x) else lines[#lines + 1] = x end
  if not speaking then speak() end
end

function RaidLoot:ChatLocked()
  local C = _G.C_ChatInfo
  if not (C and C.InChatMessagingLockdown) then return false end
  local ok, yes = pcall(C.InChatMessagingLockdown)
  return ok and not Util.IsSecret(yes) and yes == true
end

-- An item in chat: its real link when the game knows it, else its name.
function RaidLoot.ChatItem(d)
  local link = d.link
  if type(link) == "string" and link:find("|Hitem:", 1, true) and not Items.IsStandIn(link) and #link < 180 then return link end
  return "[" .. (d.name or L["Item"]) .. "]"
end

-- Names cut into lines that each fit into one chat line.
local function nameLines(head, names)
  local out, line = {}, head
  for i, n in ipairs(names) do
    local piece = n .. (i < #names and ", " or "")
    if #line + #piece > RaidLoot.LINE then out[#out + 1] = line; line = "" end
    line = line .. piece
  end
  out[#out + 1] = line
  return out
end
RaidLoot.NameLines = nameLines

---------------------------------------------------------------------------
-- A night
---------------------------------------------------------------------------
function RaidLoot:Active() return self.run ~= nil and not self.run.ended end

-- Do I run the loot? (Any run I have is mine: a raider's client has none.)
function RaidLoot:Mine() return self:Active() end

local function save()
  local run = RaidLoot.run
  if run and run.practice then return end
  HSQ.DB.char.raidLoot = run
end

-- The live session behind the night. Made anew when it is gone.
function RaidLoot:EnsureSession()
  local run = self.run
  local s = Session.current
  if s and s.live and s.id == run.sid and s.owner == me() then return s end
  local err
  s, err = Session:Start(run.team, { live = true, free = run.team == nil, practice = run.practice })
  if not s then return nil, err end
  s.plusOnes = run.wins
  run.sid = s.id
  -- the old session is gone, and its items with it
  for _, d in pairs(run.drops) do
    d.i = nil
    if d.state ~= "won" and d.state ~= "given" then d.state, d.log, d.pick, d.zero = "wait", nil, nil, nil end
  end
  return s
end

-- setup: see Clean, and team = the raid team (nil: a raid without the guild),
-- looter = who hands out. Returns the run, or nil and why not.
function RaidLoot:StartRun(setup, practice)
  if not practice and self.run and self.run.practice then self:Drop() end
  if practice and self:Active() and not self.run.practice then return nil, L["Loot is running. End the raid first."] end
  local d = self:Clean(setup)
  d.team = setup.team
  local sys = self.BY_KEY[d.sys]
  if sys.guild and not (d.team and Session:CanRun(d.team)) then
    return nil, L["Only officers and this team's raid leaders can use the guild's loot rules."]
  end
  -- a guild run by somebody who may not write its records is a raid like any other
  local team = d.team and Session:CanRun(d.team) and d.team or nil
  local old = self:Active() and self.run or nil
  local run = d
  -- (named hard reserves made in the Loot Office before the raid count tonight)
  local sheet0 = not practice and HSQ.Reserves:Sheet()
  if sheet0 and sheet0.open and sheet0.team == team and (HSQ.Reserves:Age() or 0) < HSQ.Reserves.KEEP then
    for id, name in pairs(type(sheet0.hard) == "table" and sheet0.hard or {}) do
      if type(id) == "number" and type(name) == "string" and not self:HardFor(id, run.hard) then run.hard[id] = { who = "names", names = { [name] = true } } end
    end
  end
  run.team, run.looter, run.practice = team, setup.looter or me(), practice and true or nil
  local t = team and HSQ.Teams:Get(team)
  run.teamName = t and t.name or nil
  if old then
    -- the rules changed in the middle of the night: what dropped stays
    run.id, run.t, run.drops, run.n, run.wins = old.id, old.t, old.drops, old.n, old.wins
    run.sid = (old.team == team) and old.sid or nil
  else
    run.id, run.t, run.drops, run.n, run.wins = Util.NewId("n"), Util.Now(), {}, 0, {}
  end
  if practice then
    run.players, run.classes, run.specs, run.said = practice.players, practice.classes, practice.specs, {}
    run.guildies, run.standing = practice.guildies, practice.standing
  end
  self.run = run
  save()
  if not practice then self:Keep(setup) end
  local roles = { disenchanter = run.de, banker = run.bank }
  -- (a practice raid borrows the reserve sheet and the roles; they are put back)
  if practice then HSQ.DB.char.practiceKept = { roles = HSQ.DB.char.lootRoles, sheet = HSQ.DB.char.sheet } end
  HSQ.DB.char.lootRoles = roles
  local s, err = self:EnsureSession()
  if not s then self.run = nil; save(); return nil, err end
  s.roles = roles
  self:SyncCouncil(true)
  if self:UsesReserves(run) then
    local sheet = HSQ.Reserves:Sheet()
    local how = { per = run.per, twice = run.twice, blocked = run.blocked, show = run.show, grace = run.grace }
    -- (a night set up long before the raid can be over by the clock: the reserves
    -- people already sent in stay)
    if sheet and sheet.live and not practice and (old or sheet.team == run.team and (HSQ.Reserves:Age() or 0) < HSQ.Reserves.KEEP) then
      sheet.perPlayer, sheet.twice, sheet.blocked, sheet.show, sheet.grace = how.per, how.twice or nil, how.blocked, how.show, how.grace
      HSQ.Reserves:Broadcast()
      HSQ:Fire("RESERVES_CHANGED")
    else
      HSQ.Reserves:Open(run.team, how)
    end
  end
  self:Changed()
  return run
end

-- Forget the night without a word (a practice raid, or a raid never used).
function RaidLoot:Drop()
  local run = self.run
  if not run then return end
  if Session.current and Session.current.id == run.sid then Session:End() end
  self.run = nil
  if run.practice then
    self:PutBack()
  else
    HSQ.DB.char.raidLoot = nil
  end
  self:Changed()
end

function RaidLoot:PutBack()
  local kept = HSQ.DB.char.practiceKept
  if type(kept) ~= "table" then return end
  HSQ.DB.char.lootRoles, HSQ.DB.char.sheet, HSQ.DB.char.practiceKept = kept.roles, kept.sheet, nil
  HSQ:Fire("RESERVES_CHANGED")
end

---------------------------------------------------------------------------
-- Drops
---------------------------------------------------------------------------
function RaidLoot:Get(k) return self.run and self.run.drops[k] or nil end

-- Every drop, oldest first; only = a set of states.
function RaidLoot:Drops(only)
  local out = {}
  for _, d in pairs(self.run and self.run.drops or {}) do if not only or only[d.state] then out[#out + 1] = d end end
  table.sort(out, function(a, b) return a.k < b.k end)
  return out
end

function RaidLoot:AddDrop(link, how)
  local run = self.run
  if not self:Active() or run.n >= self.MAX_DROPS then return nil end
  local desc = how and how.desc or Items.Describe(link)
  if not desc.id then return nil end
  run.n = run.n + 1
  local d = { k = run.n, id = desc.id, link = desc.link or link, name = desc.name, quality = desc.quality, icon = desc.icon,
    state = "wait", where = how and how.where or "bags", boss = how and how.boss or not how and HSQ.LootLog:BossFor(desc.id, true) or nil, t = Util.Now(), slot = how and how.slot or nil }
  run.drops[d.k] = d
  local zone, kind = HSQ.LootLog.Place()
  if kind == "raid" and not run.practice then run.zone = zone end
  self:Changed()
  return d
end

-- Off the list: nobody rolls for it any more. The item itself stays where it is.
-- A roll that is running is called off; a confirmed winner is undone first.
function RaidLoot:Remove(k)
  local d = self:Get(k)
  if not d or not self:Active() or d.state == "won" or d.state == "given" then return false end
  if d.state ~= "wait" and not self:CancelRoll(k) then return false end
  self.run.drops[k] = nil
  if d.where == "boss" then self:LeaveOnBoss(d) end
  self:Changed()
  return true
end

-- What the item is, now that the game may have loaded it.
function RaidLoot:Facts(d)
  if not d.name or not d.icon or d.quality == nil then
    local x = Items.Describe(d.link or d.id)
    d.name, d.quality, d.icon = d.name or x.name, d.quality or x.quality, d.icon or x.icon
    if x.link and Items.IsStandIn(d.link) then d.link = x.link end
  end
  return d
end

function RaidLoot:Item(d) -- its item in the live session, or nil
  local s = Session.current
  if not (d and d.i and s and self.run and s.id == self.run.sid) then return nil end
  return s.items[d.i]
end

function RaidLoot:DropOf(item) -- the drop of an item in the live session, or nil
  for _, d in pairs(self.run and self.run.drops or {}) do if item.i and d.i == item.i then return d end end
end

function RaidLoot:Rolling() -- the one item the raid rolls for, or nil
  for _, d in pairs(self.run and self.run.drops or {}) do if d.state == "roll" or d.state == "count" then return d end end
end

-- Which rule decides this drop.
local function openRule(run)
  if run.open == "plusone" then return { style = "plusone", opts = {}, label = "" } end
  return { style = "roll", opts = { open = run.open == "open" or nil }, label = "" }
end
function RaidLoot:RuleFor(d)
  local h = not d.freed and self:HardFor(d.id) or nil
  if h then
    local one = RaidLoot.HardOne(h)
    if one then return { hard = h, hardFor = one, rule = { style = "hard", opts = {}, label = "" } } end
    if h.open then return { hard = h, rule = { style = "roll", opts = { open = true }, label = "" } } end
  end
  local how = self:SystemRule(d, h ~= nil or d.freed)
  how.hard = h
  return how
end
-- plain = true: soft reserves do not decide it.
function RaidLoot:SystemRule(d, plain)
  local run = self.run
  if run.sys == "sr" then
    if not plain and next(HSQ.Reserves:Due(d.id, d)) then return { rule = { style = "sr", opts = { plus = run.plus or nil }, label = "" } } end
    return { rule = openRule(run) }
  elseif run.sys == "plusone" then return { rule = { style = "plusone", opts = {}, label = "" } }
  elseif run.sys == "msos" then return { rule = { style = "roll", opts = {}, label = "" } }
  elseif run.sys == "council" and not run.team then return { rule = { style = "council", opts = {}, label = "" } } end
  local sys = self.BY_KEY[run.sys]
  return { charter = sys.bundle and Charter.BUNDLES[sys.bundle] or Charter:ForTeam(run.team), preset = sys.preset }
end

local function sorted(set)
  local out = {}
  for n in pairs(set) do out[#out + 1] = n end
  table.sort(out)
  return out
end

-- Styles where nobody rolls and nobody answers: straight to the check.
local SETTLED = { hard = true, give = true, group = true }

-- The lines that put an item up.
function RaidLoot:RollLines(d, item)
  local it = RaidLoot.ChatItem(d)
  local style, preset = item.style, item.opts.preset
  if style == "sr" then
    return nameLines(string.format(L["Roll now: %s. Only those who reserved it, /roll 100: "], it), sorted(HSQ.Reserves:Due(d.id, d)))
  elseif item.opts.open and item.hard then return { string.format(L["Roll now: %s. /roll 100."], it) }
  elseif item.opts.open then return { string.format(L["Roll now: %s. Everyone /roll 100."], it) }
  elseif style == "plusone" then
    return { string.format(L["Roll now: %s. Main spec /roll 100, off spec /roll 99. Fewest wins tonight goes first."], it) }
  elseif style == "council" then
    return { string.format(L["Now up: %s. The loot council decides. Roll if you want it: main spec /roll 100, off spec /roll 99."], it) }
  elseif style == "wm" and preset == "bid" then
    return { string.format(L["Now up: %s. Sealed bids. Without the addon whisper me: bid and your number."], it) }
  elseif style == "wm" then
    return { string.format(L["Now up: %s for %d Warmarks. Main spec /roll 100, off spec /roll 99. Most Warmarks wins."], it, item.price or 0) }
  end
  return { string.format(L["Roll now: %s. Main spec /roll 100, off spec /roll 99."], it) }
end

-- Put a drop up for the raid. Returns true, or false and why not.
function RaidLoot:Roll(k)
  local d = self:Get(k)
  if not d or not self:Active() then return false end
  if d.state ~= "wait" and d.state ~= "check" then return false end
  if self:Rolling() then return false, L["One item at a time: finish the roll that is running first."] end
  if inFight() then return false, L["Not in a fight. Roll when it is over."] end
  if not self.run.practice and self:ChatLocked() then return false, L["The game holds back chat right now. Try again in a moment."] end
  local s, err = self:EnsureSession()
  if not s then return false, err end
  if d.state == "check" and d.i then Session:TakeDown(d.i) end -- rolled again: the old rolls are void
  self:Facts(d)
  local how = self:RuleFor(d)
  if how.hard then
    local why = self:HardStop(how.hard)
    if why then return false, why end
  end
  local times = how.hard and {} or HSQ.Reserves:Due(d.id, d)
  how.secs = self.run.timer or nil
  how.reservers = self.run.show and next(times) and sorted(times) or nil
  if d.name then how.desc = Items.Describe(d.link or d.id) end
  local i = Session:AddItem(d.link or d.id, d.boss, how)
  local item = i and s.items[i]
  if not item then return false, L["This item could not be put up."] end
  d.i, d.log, d.pick, d.cut, d.unread = i, {}, nil, nil, nil
  d.reason = nil
  if SETTLED[item.style] then
    d.state = "check"
  else
    d.state = "roll"
    for _, line in ipairs(item.hard and self:HardPrefix(d, item.hard) or {}) do self:Say(line) end
    for _, line in ipairs(self:RollLines(d, item)) do self:Say(line) end
    self:Tick()
  end
  self:Changed()
  return true
end

-- The clock of a roll with a timer: its last seconds are counted down.
local clock
function RaidLoot:Tick()
  if clock then return end
  clock = HSQ:Ticker(0.25, function(t)
    local d = RaidLoot:Rolling()
    if not d then t:Cancel(); clock = nil; return end
    if d.state == "roll" then
      local left = Session:TimeLeft(RaidLoot:Item(d))
      if left and left <= RaidLoot.COUNT_FROM then RaidLoot:FinishRolls(d.k) end
    end
  end, "RaidLoot")
end

-- "Finish rolls": 5, 4, 3, 2, 1 in raid chat. Rolls count until it is over.
function RaidLoot:FinishRolls(k)
  local d = self:Get(k)
  if not d or d.state ~= "roll" then return false end
  local item = self:Item(d)
  if not item then d.state = "wait"; self:Changed(); return false end
  d.state = "count"
  d.count = (d.count or 0) + 1
  local token, from = d.count, self.COUNT_FROM
  d.zero = GetTime() + from
  Session:CountDown(d.i, from)
  for n = from, 1, -1 do
    C_Timer.After(from - n, function()
      if d.state ~= "count" or d.count ~= token then return end
      RaidLoot:Say(n == from and string.format(L["Roll ending in %d"], n) or tostring(n), nil, nil, true)
      RaidLoot:Changed()
    end)
  end
  C_Timer.After(from + self.AFTER_ZERO, function()
    if d.state ~= "count" or d.count ~= token then return end
    RaidLoot:EndRolls(d)
  end)
  self:Changed()
  return true
end

function RaidLoot:EndRolls(d)
  d.state, d.zero, d.ended = "check", nil, GetTime()
  if d.i then Session:Recompute(d.i) end
  self:Changed()
  HSQ:Fire("RAID_LOOT_ROLLED", d.k)
end

function RaidLoot:CountLeft(d) return d.zero and math.max(0, math.ceil(d.zero - GetTime())) or nil end

-- "Cancel roll": the item waits again, every roll for it is void.
function RaidLoot:CancelRoll(k)
  local d = self:Get(k)
  if not d or not (d.state == "roll" or d.state == "count" or d.state == "check") then return false end
  local told = d.state ~= "check"
  if d.i then Session:TakeDown(d.i) end
  d.state, d.i, d.log, d.pick, d.zero, d.freed, d.reason = "wait", nil, nil, nil, nil, nil, nil
  d.count = (d.count or 0) + 1
  if told then self:Say(string.format(L["The roll for %s is called off."], RaidLoot.ChatItem(d))) end
  self:Changed()
  return true
end

---------------------------------------------------------------------------
-- Rolls as the game reports them
---------------------------------------------------------------------------
local pattern
local function readRoll(text)
  if not pattern then
    local fmt = _G.RANDOM_ROLL_RESULT
    if type(fmt) ~= "string" then pattern = "^(.+) rolls (%d+) %((%d+)%-(%d+)%)$"
    else
      local p = fmt:gsub("([%(%)%.%-%+%[%]%^%$%?%*])", "%%%1")
      pattern = "^" .. p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$"
    end
  end
  local who, roll, lo, hi = text:match(pattern)
  roll, lo, hi = tonumber(roll), tonumber(lo), tonumber(hi)
  if not (who and roll and lo and hi) then return nil end
  return Util.FullName(who), roll, lo, hi
end
RaidLoot.ReadRoll = readRoll

-- Why a roll does not count (shown in gray under it).
RaidLoot.WHY = {
  second = L["Second roll, not counted"], odd = L["Not a roll of 100 or 99, not counted"], notres = L["Did not reserve it, not counted"],
  late = L["Too late, not counted"], tie = L["Not in the tie, not counted"], off = L["Reserved: roll 100, not counted"],
  left = L["Not in the raid, not counted"], used = L["Reserve already used, not counted"],
}

-- One /roll of somebody. Returns true when it counted.
function RaidLoot:TakeRoll(name, roll, lo, hi)
  local d = self:Rolling()
  local late
  if not d then
    -- a roll just after the end is shown, in gray
    for _, x in pairs(self.run and self.run.drops or {}) do
      if x.state == "check" and x.ended and GetTime() - x.ended < 20 and (not d or x.ended > d.ended) then d = x end
    end
    late = true
  end
  local item = self:Item(d)
  if not item then return false end
  d.log = d.log or {}
  local e = { name = name, roll = roll, lo = lo, hi = hi }
  if #d.log < self.MAX_LOG then d.log[#d.log + 1] = e end
  local function no(why) e.why = why; self:Changed(); return false end
  if late then return no("late") end
  local r = item.responses[name]
  if item.tiebreak then
    if lo ~= 1 or hi ~= 100 then return no("odd") end
    if not item.tiebreak[name] then return no("tie") end
    if r and r.tb then return no("second") end
    e.tb = true
    Session:SetResponse(d.i, name, { tb = roll })
    self:Changed()
    return true
  end
  if lo ~= 1 or (hi ~= 100 and hi ~= 99) then return no("odd") end
  if item.hard then
    local ok, why = self:MayRoll(item.hard, name)
    if not ok then return no(why) end
  end
  local allowed = 1
  if item.style == "sr" then
    local times = HSQ.Reserves:Due(d.id, d)
    if not times[name] then return no(HSQ.Reserves:Times(d.id)[name] and "used" or "notres") end
    if hi ~= 100 then return no("off") end
    allowed = times[name]
  elseif item.opts.open and hi ~= 100 then return no("odd") end
  local used = r and r.used or 0
  if used >= allowed then return no("second") end
  -- 99 is off spec. An older Hearthsquare rolls 100 for both and says "off spec" itself.
  local tier = (hi == 99 or (r and r.tier == "os")) and "os" or "ms"
  if item.style == "sr" or item.opts.open then tier = "ms" end
  e.tier = tier
  Session:SetResponse(d.i, name, { roll = math.max(roll, r and r.roll or 0), tier = tier, used = used + 1 })
  self:Changed()
  return true
end

function RaidLoot:OnSystem(text)
  local s = Session.current
  if not s or not s.live then return end
  if Util.IsSecret(text) or type(text) ~= "string" then
    local d = self:Rolling()
    if d then d.unread = (d.unread or 0) + 1; self:Changed() end
    return
  end
  local name, roll, lo, hi = readRoll(text)
  if not name then return end
  if s.owner == me() then
    if self.run then self:TakeRoll(name, roll, lo, hi) end
    return
  end
  -- a raider's own card shows their roll
  if name ~= me() then return end
  local last
  for i, item in pairs(s.items) do if not item.awarded and not item.closed and (not last or i > last) then last = i end end
  local item = last and s.items[last]
  if item and lo == 1 and not item.myRoll then
    item.myRoll, item.myTop = roll, hi
    HSQ:Fire("LOOT_SESSION_CHANGED")
  end
end

---------------------------------------------------------------------------
-- The check
---------------------------------------------------------------------------
-- Everybody who counts, in the order they would get the item: worked out by
-- asking the rules again without the ones before. Players who tie for a place
-- carry the same tie number.
function RaidLoot:Order(d)
  local item = self:Item(d)
  if not item then return {} end
  local ctx = Session:Context(item)
  local left, out, tie = {}, {}, 0
  for n, r in pairs(Session.Counted(item)) do left[n] = r end
  for _ = 1, 45 do
    local res = Decide.Winner(item.style, left, ctx, item.opts)
    if SETTLED[item.style] then
      if res.winner then out[1] = { name = res.winner, why = res.reason } end
      break
    end
    local names = res.tie or (res.winner and { res.winner }) or {}
    if #names == 0 then break end
    if res.tie then tie = tie + 1; table.sort(names) end
    for _, n in ipairs(names) do
      out[#out + 1] = { name = n, tie = res.tie and tie or nil, why = res.winner and res.reason or nil, price = res.price }
      left[n] = { tier = "pass" }
    end
  end
  return out
end

-- Who is proposed: the player the master looter went on to, or the winner by the
-- rules. Returns the entry, its place, and the names of a tie for first place.
function RaidLoot:Proposed(d)
  local order = self:Order(d)
  local item = self:Item(d)
  if item and item.style == "council" and not d.pick then
    -- (nobody voted: nobody is proposed)
    local top = 0
    for _, r in pairs(Session.Counted(item)) do top = math.max(top, r.votes or 0) end
    if top == 0 then return nil, nil, nil, order end
  end
  if d.pick then
    for i, x in ipairs(order) do if x.name == d.pick then return x, i, nil, order end end
    return { name = d.pick }, nil, nil, order
  end
  local first = order[1]
  if first and first.tie then
    local names = {}
    for _, x in ipairs(order) do if x.tie == first.tie then names[#names + 1] = x.name end end
    return nil, nil, names, order
  end
  return first, first and 1 or nil, nil, order
end

-- "Next player": the one after the proposed one.
function RaidLoot:Next(k)
  local d = self:Get(k)
  if not d or d.state ~= "check" then return false end
  local _, at, tie, order = self:Proposed(d)
  local n = tie and 1 or (at or 0) + 1
  if not order[n] then return false, L["Nobody else rolled for it."] end
  d.pick = order[n].name
  self:Changed()
  return true
end

function RaidLoot:Pick(k, name)
  local d = self:Get(k)
  if not d or d.state ~= "check" then return false end
  d.pick = name
  self:Changed()
  return true
end

-- "Roll off": only the tied players, only their new rolls.
function RaidLoot:RollOff(k)
  local d = self:Get(k)
  local item = self:Item(d)
  if not item or d.state ~= "check" then return false end
  if self:Rolling() then return false, L["One item at a time: finish the roll that is running first."] end
  local _, _, tie = self:Proposed(d)
  if not tie then return false end
  Session:Recompute(d.i)
  if not (item.result and item.result.tie) then return false end
  item.tiebreak = {}
  for _, n in ipairs(tie) do item.tiebreak[n] = true; item.responses[n].tb = nil end
  item.closed, item.ending = nil, nil
  d.state, d.ended = "roll", nil
  d.log[#d.log + 1] = { mark = true }
  Session:Broadcast("LT", { sid = Session.current.id, i = d.i, names = tie })
  for _, line in ipairs(nameLines(string.format(L["Tie on %s. Roll off, /roll 100: "], RaidLoot.ChatItem(d)), tie)) do self:Say(line) end
  self:Changed()
  return true
end

local function tierText(tier) return tier == "os" and L["off spec"] or L["main spec"] end

-- How they won, short: "main spec, 87".
function RaidLoot:HowText(d, name)
  local item = self:Item(d)
  local r = item and item.responses[name]
  if item and item.style == "council" then return (self:CouncilSays(d, name)) end
  if item and item.style == "hard" and item.hardFor == name then return L["hard reserved"] end
  if not (r and r.roll) then return nil end
  if item.style == "wm" and r.tier == "ms" then
    local st = Session:RuleStandings()
    st = st and st[name]
    return string.format(L["main spec, %s Warmarks"], tostring(st and st.bal or 0))
  end
  if item.opts.open then return string.format(L["rolled %d"], r.roll) end
  if item.style == "sr" then return string.format(L["reserved, %d"], r.roll) end
  return string.format("%s, %d", tierText(r.tier), r.roll)
end

-- "Confirm winner": now, and only now, it is recorded and the raid is told.
-- kind: nil (the proposed winner or a pick), "bank", "de", "gift" (any player).
-- Returns true, or false and why not.
function RaidLoot:ConfirmWinner(k, name, kind)
  local d = self:Get(k)
  if not d or not self:Active() then return false end
  if d.state == "wait" and kind then
    -- straight to the bank or a player, without a roll
    if self:Rolling() then return false, L["One item at a time: finish the roll that is running first."] end
    local s, err = self:EnsureSession()
    if not s then return false, err end
    self:Facts(d)
    d.i = Session:AddItem(d.link or d.id, d.boss, { rule = { style = "roll", opts = {}, label = "" } })
    if not d.i then return false end
    d.state, d.log = "check", {}
  end
  if d.state ~= "check" then return false end
  local item = self:Item(d)
  if not item then d.state, d.i = "wait", nil; self:Changed(); return false, L["The roll is gone. Roll for it again."] end
  local entry
  if not name then
    entry = self:Proposed(d)
    name = entry and entry.name
  end
  if not name then return false, L["No winner yet."] end
  local r = item.responses[name]
  local how = self:HowText(d, name)
  local why = kind == "bank" and L["Guild bank"] or kind == "de" and L["Disenchant"] or kind == "gift" and L["Given by the master looter"] or nil
  Session:Recompute(d.i)
  local suggested = item.result and item.result.winner == name
  local own
  local council = item.style == "council" and not kind
  local votes = council and self:VoteLines(d) or {}
  if council then how, why, own = self:CouncilSays(d, name) end
  if not why and not suggested and how then why = string.format(L["Chosen by the master looter (%s)"], how) end
  if kind and not r then item.responses[name] = {} end -- (somebody the game does not name: the master looter vouches)
  local plus = not kind and not item.opts.open and (r == nil or r.tier ~= "os")
  local ok, err = Session:Award(d.i, name, nil, { why = why, plus = plus, own = own })
  if not ok then return false, err end
  d.byRes = not kind and item.style == "sr" or nil
  d.state, d.to, d.kind, d.how, d.roll, d.tier, d.won = "won", name, kind, how, r and r.roll or nil, r and r.tier or nil, Util.Now()
  local it = RaidLoot.ChatItem(d)
  if kind == "bank" then self:Say(string.format(L["%s goes to the bank (%s)."], it, name))
  elseif kind == "de" then self:Say(string.format(L["%s will be disenchanted (%s)."], it, name))
  elseif how then self:Say(string.format(L["%s goes to %s (%s)."], it, name, how))
  else self:Say(string.format(L["%s goes to %s."], it, name)) end
  for _, line in ipairs(votes) do self:Say(line) end
  if name == me() and d.where == "bags" then d.state = "given"
  elseif d.where == "bags" then self:TellWinner(d) end
  self:Changed()
  return true
end

local told = setmetatable({}, { __mode = "k" })
function RaidLoot:TellWinner(d, again)
  if d.to == me() then return end
  if not again and told[d] and GetTime() - told[d] < 30 then return end -- (once is enough)
  told[d] = GetTime()
  self:Say(string.format(L["You won %s. Trade me to get it."], RaidLoot.ChatItem(d)), d.to)
end

-- Taken back: the wrong player was confirmed. The check is open again.
function RaidLoot:UndoWinner(k)
  local d = self:Get(k)
  if not d or (d.state ~= "won" and d.state ~= "given") then return false end
  if self:Item(d) then
    local ok, err = Session:Undo(d.i)
    if not ok then return false, err end
  end
  local was = d.to
  d.state = self:Item(d) and "check" or "wait"
  if d.state == "wait" then d.i = nil end
  told[d] = nil
  d.to, d.kind, d.how, d.pick, d.ended, d.byRes = nil, nil, nil, nil, nil, nil
  self:Say(string.format(L["Correction: %s does not go to %s."], RaidLoot.ChatItem(d), was))
  self:Changed()
  return true
end

function RaidLoot:MarkGiven(k)
  local d = self:Get(k)
  if not d or d.state ~= "won" then return false end
  d.state = "given"
  self:Changed()
  return true
end

---------------------------------------------------------------------------
-- The end of the raid
---------------------------------------------------------------------------
function RaidLoot:Counts()
  local toRoll, toGive, given = 0, 0, 0
  for _, d in pairs(self.run and self.run.drops or {}) do
    if d.state == "won" then toGive = toGive + 1 elseif d.state == "given" then given = given + 1 else toRoll = toRoll + 1 end
  end
  return toRoll, toGive, given
end

-- The report for the raid: a title, then one line per item.
function RaidLoot:ReportLines()
  local run = self.run
  local list = self:Drops({ won = true, given = true })
  local out = { run.teamName and string.format(L["Tonight's loot, %s: %s"], run.teamName, Util.Plural(#list, L["1 item"], L["%d items"]))
    or string.format(L["Tonight's loot: %s"], Util.Plural(#list, L["1 item"], L["%d items"])) }
  for i, d in ipairs(list) do
    local to = d.to
    if d.kind == "bank" then to = L["bank"] elseif d.kind == "de" then to = L["disenchanted"] end
    out[#out + 1] = string.format("%d. %s: %s%s", i, RaidLoot.ChatItem(d), to, d.how and (" (" .. d.how .. ")") or "")
  end
  return out
end

-- "End raid": who still waits for an item gets a whisper; the report goes out
-- only when the master looter ticked it. Trades still fill themselves after it.
function RaidLoot:EndRaid(report)
  local run = self.run
  if not self:Active() then return false end
  if self:Rolling() then return false, L["Finish the roll that is running first."] end
  for _, d in ipairs(self:Drops({ won = true })) do self:TellWinner(d, true) end
  if report then for _, line in ipairs(self:ReportLines()) do self:Say(line) end end
  if Session.current and Session.current.id == run.sid then Session:End() end
  if self:UsesReserves(run) then
    local s = HSQ.Reserves:Sheet()
    if s and s.live then
      HSQ.Reserves:Close()
    end
  end
  run.ended = Util.Now()
  save()
  self:Changed()
  return true
end

---------------------------------------------------------------------------
-- After a reload
---------------------------------------------------------------------------
function RaidLoot:Restore()
  local run = HSQ.DB.char.raidLoot
  if type(run) ~= "table" then return false end
  if type(run.drops) ~= "table" or type(run.t) ~= "number" or not self.BY_KEY[run.sys]
    or Util.Now() - run.t > self.KEEP_HOURS * 3600 then
    HSQ.DB.char.raidLoot = nil
    return false
  end
  run.wins, run.blocked = type(run.wins) == "table" and run.wins or {}, type(run.blocked) == "table" and run.blocked or {}
  run.hard, run.council = RaidLoot.CleanHard(run.hard), RaidLoot.NameSet(run.council, self.MAX_COUNCIL)
  run.votes, run.tell = among(run.votes, self.VOTES, BASE.votes), among(run.tell, self.TELLS, BASE.tell)
  self.run = run
  self:Settle()
  return true
end

-- What was rolling when the game reloaded: with its session still here the roll
-- is open again (the countdown starts anew); without it, it waits again.
function RaidLoot:Settle()
  local run = self.run
  if not run then return end
  local s = Session.current
  if s and s.id == run.sid then run.wins = s.plusOnes end
  for _, d in pairs(run.drops) do
    d.zero, d.ended = nil, nil
    if d.state == "roll" or d.state == "count" or d.state == "check" then
      local item = self:Item(d)
      if not item then d.state, d.i, d.log = "wait", nil, nil
      elseif d.state == "count" or (d.state == "roll" and item.closed) then d.state = "roll"; item.closed, item.due, item.secs = nil, nil, nil end
    end
  end
  self:SyncCouncil(true)
  self:Tick()
  self:Changed()
end

function RaidLoot:OnEnable()
  self:EnableHands()
  self:PutBack() -- (the game was reloaded in the middle of a practice raid)
  HSQ:OnWoW("CHAT_MSG_SYSTEM", function(text) RaidLoot:OnSystem(text) end)
  HSQ.DB:WhenGuildKnown(function()
    C_Timer.After(0, function()
      if not RaidLoot.run then RaidLoot:Restore() end
      HSQ.Reserves:Wake()
    end)
  end)
  HSQ:On("LOOT_SESSION_CHANGED", function() if RaidLoot.run then RaidLoot:Changed() end end)
end
