-- The loot council for raid loot (docs/LOOT-COUNCIL-PLAN.md; the user, 2026-12-31).
--
-- Players who want the item roll: that shows they want it, and never decides.
-- The council, picked by the loot master and changed whenever they like, votes;
-- the loot master confirms. How votes are seen, and what the raid is told, are
-- the loot master's settings:
--   votes: "secret"  only counts, once everybody voted
--          "council" the council sees who voted for whom
--          "public"  the whole raid sees it
--   tell:  "winner", "why" (and the reason), "count" (and the votes), "votes" (and who voted for whom)
--
-- The loot master's Hearthsquare is the only one that counts. A vote goes to it
-- by whisper. It sends out the table of who wants the item (LP, to the group)
-- and what may be seen of the votes (LO: whispered to the council, or to the
-- group when they are public).
local _, HSQ = ...
local RaidLoot, Session, L, Util = HSQ.RaidLoot, HSQ.Session, HSQ.L, HSQ.Util

RaidLoot.VOTES = { "secret", "council", "public" }
RaidLoot.TELLS = { "winner", "why", "count", "votes" }
RaidLoot.MAX_COUNCIL = 15
RaidLoot.WON_DAYS = 60      -- "items won" counts this far back
RaidLoot.TALK = 40          -- lines of council talk kept
RaidLoot.TALK_LEN = 160
RaidLoot.SHARE_AFTER = 1.2  -- seconds changes are gathered before they go out
local GROUP = { RAID = true, PARTY = true, INSTANCE_CHAT = true }
local PER_MESSAGE = 10      -- rows in one message

local ANSWER, PLACE = {}, { bis = 1, major = 2, minor = 3 }
for _, r in ipairs(Session.COUNCIL_RESPONSES) do ANSWER[r.key] = r end

local function me() return HSQ.Members.me end
local function count(t) return Util.Count(t or {}) end
-- at most n bytes, never half a letter at the end
local function cut(text, n)
  if #text <= n then return text end
  return (text:sub(1, n):gsub("[\192-\255][\128-\191]*$", ""))
end

---------------------------------------------------------------------------
-- Who sits on it
---------------------------------------------------------------------------
-- Does this set-up ask a council? The system itself, or guild rules with a line for it.
function RaidLoot:UsesCouncil(setup)
  if not setup then return false end
  if setup.sys == "council" then return true end
  if setup.sys ~= "guild" or not setup.team then return false end
  local c = HSQ.Charter:ForTeam(setup.team)
  for _, r in ipairs(c and c.rules or {}) do if r.style == "council" then return true end end
  return false
end

-- The names the loot master picked. Nobody picked: the loot master alone, and
-- under the guild's own rules whoever has the right to vote.
function RaidLoot:CouncilNames()
  local run = self.run
  if run and run.council and next(run.council) then return Util.DeepCopy(run.council) end
  local out = { [me()] = true }
  if run and run.sys ~= "council" and run.team then
    local n = 1
    for _, name in ipairs((self:Players())) do
      if name ~= me() and n < self.MAX_COUNCIL and HSQ.Permissions:Has(name, "loot.council") then out[name], n = true, n + 1 end
    end
  end
  return out
end

-- The council of the session is what the night says; told to the raid when it changed.
function RaidLoot:SyncCouncil(tell)
  local s, run = Session.current, self.run
  if not (s and run and s.live and s.id == run.sid and s.owner == me()) then return end
  s.council, s.votes, s.selfVote = self:CouncilNames(), run.votes, run.selfVote or nil
  local up = false
  for _, item in pairs(s.items) do
    if item.style == "council" and not item.awarded then
      up = true
      for who, target in pairs(item.votes) do
        if not s.council[who] or (target == who and not s.selfVote) then item.votes[who] = nil end
      end
      Session.Tally(item)
      Session:Recompute(item.i)
      self:ShareCouncil(item, true)
    end
  end
  if up and tell then
    local d = self.CouncilFields(s)
    d.sid = s.id
    local channel = Session:Channel()
    if channel then HSQ.Comm:Send("LG", d, channel, nil, "ALERT", "LG") end
  end
end
function RaidLoot.CouncilFields(s)
  local list = {}
  for n in pairs(s.council or {}) do list[#list + 1] = n end
  table.sort(list)
  return { cl = list, cv = s.votes, cs = s.selfVote and 1 or nil }
end
function RaidLoot.TakeCouncil(s, d)
  if type(d.cl) ~= "table" then return end
  s.council = RaidLoot.NameSet(d.cl, RaidLoot.MAX_COUNCIL)
  s.votes = (d.cv == "secret" or d.cv == "public") and d.cv or "council"
  s.selfVote = d.cs == 1 or nil
end

function RaidLoot:SetCouncil(holder, name, on)
  holder.council = holder.council or {}
  if on and count(holder.council) >= self.MAX_COUNCIL then return false, string.format(L["A council has %d members at most."], self.MAX_COUNCIL) end
  holder.council[name] = on and true or nil
  if holder == self.run then self:SyncCouncil(true) end
  self:HolderChanged(holder)
  return true
end

function RaidLoot:OnCouncil(name)
  local s = Session.current
  return s ~= nil and s.council ~= nil and s.council[name or me()] == true
end

---------------------------------------------------------------------------
-- Voting
---------------------------------------------------------------------------
local function wants(item, name)
  local r = Session.Counted(item)[name]
  return r ~= nil and r.tier ~= nil and r.tier ~= "pass"
end

-- My vote; the same name again takes it back.
function RaidLoot:CastVote(i, forName)
  local s = Session.current
  local item = s and s.items[i]
  if not item or item.awarded or not self:OnCouncil() then return false end
  if forName == me() and not s.selfVote then return false, L["You cannot vote for yourself in this raid."] end
  local want = item.myVote ~= forName and forName or ""
  if s.owner == me() then self:TakeVote(item, me(), want)
  else HSQ.Comm:Send("LV", { sid = s.id, i = i, f = want }, "WHISPER", s.owner, "ALERT") end
  item.myVote = want ~= "" and want or nil
  HSQ:Fire("LOOT_SESSION_CHANGED")
  return true
end

-- A vote reaches the loot master.
function RaidLoot:TakeVote(item, voter, f)
  local s = Session.current
  if not (s and s.owner == me() and s.council and s.council[voter]) or item.awarded or type(f) ~= "string" then return false end
  if f == "" then item.votes[voter] = nil
  elseif not wants(item, f) or (f == voter and not s.selfVote) then return false
  else item.votes[voter] = f end
  if voter == me() then item.myVote = item.votes[voter] end
  Session.Tally(item)
  Session:Recompute(item.i)
  self:ShareCouncil(item)
  HSQ:Fire("LOOT_SESSION_CHANGED")
  return true
end

-- How many of the council in the raid voted: voted, of how many.
function RaidLoot:Voted(item)
  local s = Session.current
  if not s then return 0, 0 end
  if s.owner ~= me() then
    local v = item.voted or {}
    return v.n or 0, v.t or count(s.council)
  end
  local here, sure = self:Players()
  local set = {}
  for _, n in ipairs(here) do set[n] = true end
  local voted, all = 0, 0
  for n in pairs(s.council or {}) do
    if set[n] or not sure then
      all = all + 1
      if item.votes[n] and wants(item, item.votes[n]) then voted = voted + 1 end
    end
  end
  return voted, all
end

-- May the counts be seen now? Secret votes stay closed until everybody voted;
-- the loot master sees them once the rolls are over, to decide.
function RaidLoot:CountsOpen(item)
  local s = Session.current
  if not s or s.votes ~= "secret" then return true end
  if s.owner ~= me() then return item.counts ~= nil end
  local voted, all = self:Voted(item)
  if voted >= all then return true end
  local d = self:DropOf(item)
  return d ~= nil and d.state ~= "roll" and d.state ~= "count"
end

-- Who voted for a player, when that may be seen: names in order, or nil.
function RaidLoot:VotersFor(item, name)
  local s = Session.current
  if not s or s.votes == "secret" then return nil end
  local out = {}
  for who, target in pairs(s.owner == me() and item.votes or item.voters or {}) do if target == name then out[#out + 1] = who end end
  table.sort(out)
  return out
end

---------------------------------------------------------------------------
-- The table: everyone who wants the item
---------------------------------------------------------------------------
-- What the loot master's records say of a player: items won lately, and how
-- often they raid (nil = not known).
local won, wonAt
function RaidLoot:Standing(name)
  local main = function(n) return HSQ.Alts and HSQ.Alts:MainOf(n) or n end
  local run = self.run
  if run and run.practice then
    local x = run.standing and run.standing[name] or {}
    return x[1] or 0, x[2]
  end
  local list = HSQ.LootLog:Entries()
  if won == nil or wonAt ~= list then
    won, wonAt = {}, list
    local from = Util.Now() - self.WON_DAYS * 86400
    for _, e in ipairs(list) do
      if e.t < from then break end
      if not e.along and not e.seen and e.why ~= L["Guild bank"] and e.why ~= L["Disenchant"] then won[main(e.to)] = (won[main(e.to)] or 0) + 1 end
    end
  end
  local att = run and run.team and HSQ.Raids:Attendance(run.team, 10)[main(name)]
  return won[main(name)] or 0, att and att.pct and math.floor(att.pct * 100 + 0.5) or nil
end

function RaidLoot.AnswerText(x)
  local a = x.resp and ANSWER[x.resp]
  if a and a.key ~= "pass" and a.tier == x.tier then return L[a.label] end
  return x.tier == "os" and L["Off spec"] or L["Main spec"]
end

-- { name, tier, resp, note, eq, worn, roll, won, att, votes, first }, most votes
-- first, then by how much they want it. The loot master's come from the
-- answers, everybody else's from what the loot master sent.
function RaidLoot:CouncilRows(item)
  local s, out = Session.current, {}
  if not s then return out end
  local mine, open = s.owner == me(), self:CountsOpen(item)
  if mine then
    for n, r in pairs(Session.Counted(item)) do
      if r.tier and r.tier ~= "pass" then
        local w, a = self:Standing(n)
        out[#out + 1] = { name = n, tier = r.tier, resp = r.resp, note = r.note, eq = r.eq, worn = r.worn, roll = r.roll, tb = r.tb, won = w, att = a, votes = open and (r.votes or 0) or nil }
      end
    end
  else
    for n, r in pairs(item.table or {}) do
      out[#out + 1] = { name = n, tier = r.tier, resp = r.resp, note = r.note, eq = r.eq, worn = r.worn, roll = r.roll, won = r.won, att = r.att, votes = open and (item.counts and item.counts[n] or 0) or nil }
    end
  end
  local function place(x) return x.tier == "os" and 5 or PLACE[x.resp or ""] or 4 end
  table.sort(out, function(a, b)
    if (a.votes or 0) ~= (b.votes or 0) then return (a.votes or 0) > (b.votes or 0) end
    if (a.tb or 0) ~= (b.tb or 0) then return (a.tb or 0) > (b.tb or 0) end
    if place(a) ~= place(b) then return place(a) < place(b) end
    return a.name < b.name
  end)
  if out[1] and (out[1].votes or 0) > 0 then out[1].first = true end
  return out
end

---------------------------------------------------------------------------
-- Sending it out
---------------------------------------------------------------------------
local waiting, sent = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })

local function wire(x)
  return { n = x.name, t = x.tier == "os" and 2 or 1, p = x.resp, o = x.note, e = x.eq, w = x.worn, r = x.roll, c = x.won, a = x.att }
end
local function stamp(w)
  return table.concat({ w.t, w.p or "", w.o or "", w.e or "", w.w and table.concat(w.w, "+") or "", w.r or "", w.c or "", w.a or "" }, "\1")
end

local function send(item)
  local s, channel = Session.current, Session:Channel()
  if not (s and channel and s.owner == me() and s.items[item.i] == item and not item.awarded and HSQ.Comm.enabled) then return end
  local others = {}
  for n in pairs(s.council or {}) do if n ~= me() then others[#others + 1] = n end end
  if #others == 0 and s.votes ~= "public" then return end
  local had, rows, now = sent[item] or {}, {}, {}
  for _, x in ipairs(RaidLoot:CouncilRows(item)) do
    local w = wire(x)
    now[x.name] = stamp(w)
    if had[x.name] ~= now[x.name] then rows[#rows + 1] = w end
  end
  for n in pairs(had) do if n ~= "votes" and not now[n] then rows[#rows + 1] = { n = n, t = 0 } end end -- (passed after all)
  for i = 1, #rows, PER_MESSAGE do
    local part = {}
    for j = i, math.min(#rows, i + PER_MESSAGE - 1) do part[#part + 1] = rows[j] end
    HSQ.Comm:Send("LP", { sid = s.id, i = item.i, r = part }, channel, nil, "ALERT")
  end
  -- the votes, as far as they may be seen
  local voted, all = RaidLoot:Voted(item)
  local d = { sid = s.id, i = item.i, n = voted, t = all }
  if s.votes == "secret" then
    if voted >= all then
      d.c = {}
      for n in pairs(now) do local v = item.responses[n] and item.responses[n].votes or 0; if v > 0 then d.c[n] = v end end
    end
  else
    d.v = {}
    for who, target in pairs(item.votes) do if now[target] then d.v[who] = target end end
  end
  local parts = { d.n, d.t }
  for _, key in ipairs({ "c", "v" }) do
    local list = {}
    for a, b in pairs(d[key] or {}) do list[#list + 1] = a .. "=" .. b end
    table.sort(list)
    parts[#parts + 1] = d[key] and key .. table.concat(list, ",") or ""
  end
  now.votes = table.concat(parts, "\1")
  if had.votes ~= now.votes then
    if s.votes == "public" then HSQ.Comm:Send("LO", d, channel, nil, "ALERT", "LO" .. item.i)
    else for _, n in ipairs(others) do HSQ.Comm:Send("LO", d, "WHISPER", n, "ALERT", "LO" .. item.i .. n) end end
  end
  sent[item] = now
end

-- all = true: everything once more (somebody just came, or the council changed).
function RaidLoot:ShareCouncil(item, all)
  local s = Session.current
  if not (s and s.live and s.council and s.owner == me()) or s.practice or item.style ~= "council" then return end
  if all then sent[item] = nil end
  if waiting[item] then return end
  waiting[item] = true
  C_Timer.After(self.SHARE_AFTER, function() waiting[item] = nil; send(item) end)
end

---------------------------------------------------------------------------
-- Receiving it (the council, and everybody when the votes are public)
---------------------------------------------------------------------------
local function whole(v, most) return type(v) == "number" and v == math.floor(v) and v >= 0 and v <= most and v or nil end
function RaidLoot.CleanWorn(list)
  if type(list) ~= "table" then return nil end
  local out = {}
  for i = 1, 2 do if whole(list[i], 1e9) and list[i] > 0 then out[#out + 1] = list[i] end end
  return #out > 0 and out or nil
end
local function name(v) return type(v) == "string" and v ~= "" and #v <= Util.NAME_MAX and v or nil end

local function fromOwner(d, sender)
  local s = Session.current
  if type(d) ~= "table" or not s or d.sid ~= s.id or sender ~= s.owner or s.owner == me() then return nil end
  return s, type(d.i) == "number" and s.items[d.i] or nil
end

HSQ.Comm:Register("LP", function(d, sender, channel)
  local s, item = fromOwner(d, sender)
  if not s or not item or not GROUP[channel or ""] or type(d.r) ~= "table" then return end
  item.table = item.table or {}
  local n = Util.Count(item.table)
  for i = 1, PER_MESSAGE do
    local w = d.r[i]
    local who = type(w) == "table" and name(w.n)
    if who then
      if w.t == 0 then item.table[who] = nil
      elseif item.table[who] or n < 60 then
        if not item.table[who] then n = n + 1 end
        item.table[who] = { tier = w.t == 2 and "os" or "ms", resp = type(w.p) == "string" and ANSWER[w.p] and w.p or nil,
          note = type(w.o) == "string" and w.o:sub(1, 60) or nil, eq = whole(w.e, 1e5), worn = RaidLoot.CleanWorn(w.w), roll = whole(w.r, 100),
          won = whole(w.c, 1e4), att = whole(w.a, 100) }
      end
    end
  end
  HSQ:Fire("LOOT_SESSION_CHANGED")
end, "RaidLoot")

HSQ.Comm:Register("LO", function(d, sender, channel)
  local s, item = fromOwner(d, sender)
  if not s or not item or not (channel == "WHISPER" or GROUP[channel or ""]) then return end
  item.voted = { n = whole(d.n, 40) or 0, t = whole(d.t, 40) or 0 }
  item.counts, item.voters = nil, nil
  if type(d.c) == "table" then
    item.counts = {}
    for who, v in pairs(d.c) do if name(who) and whole(v, 40) then item.counts[who] = v end end
  elseif type(d.v) == "table" and s.votes ~= "secret" then
    item.counts, item.voters = {}, {}
    for who, target in pairs(d.v) do
      if name(who) and name(target) then item.voters[who] = target; item.counts[target] = (item.counts[target] or 0) + 1 end
    end
    item.myVote = item.voters[me()]
  end
  HSQ:Fire("LOOT_SESSION_CHANGED")
end, "RaidLoot")

HSQ.Comm:Register("LG", function(d, sender, channel)
  local s = fromOwner(d, sender)
  if not s or not GROUP[channel or ""] then return end
  RaidLoot.TakeCouncil(s, d)
  HSQ:Fire("LOOT_SESSION_CHANGED")
end, "RaidLoot")

---------------------------------------------------------------------------
-- Council talk
---------------------------------------------------------------------------
local function heard(s, who, text)
  s.talk = s.talk or {}
  s.talk[#s.talk + 1] = { who = who, text = text }
  while #s.talk > RaidLoot.TALK do table.remove(s.talk, 1) end
  HSQ:Fire("LOOT_SESSION_CHANGED")
end
function RaidLoot:CouncilTalk(text)
  local s = Session.current
  text = type(text) == "string" and Util.Trim((text:gsub("|", ""))) or ""
  text = cut(text, self.TALK_LEN)
  if text == "" or not s or not (self:OnCouncil() or s.owner == me() and s.council) then return false end
  if not s.practice and HSQ.Comm.enabled then
    local to = Util.DeepCopy(s.council)
    to[s.owner], to[me()] = true, nil
    for n in pairs(to) do HSQ.Comm:Send("LK", { sid = s.id, t = text }, "WHISPER", n, "ALERT") end
  end
  heard(s, me(), text)
  return true
end
HSQ.Comm:Register("LK", function(d, sender, channel)
  local s = Session.current
  if type(d) ~= "table" or channel ~= "WHISPER" or not s or d.sid ~= s.id or not s.council or type(d.t) ~= "string" then return end
  if not (s.council[sender] or sender == s.owner) or not (s.council[me()] or s.owner == me()) then return end
  local text = d.t:gsub("|", ""):sub(1, RaidLoot.TALK_LEN)
  if text ~= "" then heard(s, sender, text) end
end, "RaidLoot")

---------------------------------------------------------------------------
-- The decision
---------------------------------------------------------------------------
-- Why they get it: what the loot master chose, else the winner's own answer.
function RaidLoot:CouncilReason(d, who)
  if d.reason ~= nil then return d.reason ~= "" and d.reason or nil end
  local item = self:Item(d)
  local r = item and item.responses[who]
  return r and r.tier and r.tier ~= "pass" and RaidLoot.AnswerText(r) or nil
end
function RaidLoot:SetReason(k, text)
  local d = self:Get(k)
  if not d then return end
  d.reason = type(text) == "string" and cut(Util.Trim((text:gsub("|", ""))), 60) or nil
  self:Changed()
end

function RaidLoot:VoteText(item, who)
  local voted = self:Voted(item)
  local got = item.responses[who] and item.responses[who].votes or 0
  if voted == 1 then return string.format(L["%d of 1 vote"], got) end
  return string.format(L["%d of %d votes"], got, voted)
end

-- Three texts: what the raid is told, what is written beside the item, and
-- what only the loot master's own log keeps.
function RaidLoot:CouncilSays(d, who)
  local item, tell = self:Item(d), self.run.tell
  local reason, votes = self:CouncilReason(d, who), self:VoteText(item, who)
  local seen = {}
  if tell ~= "winner" and reason then seen[1] = reason end
  if tell == "count" or tell == "votes" then seen[#seen + 1] = votes end
  local say = #seen > 0 and table.concat(seen, ", ") or nil
  local function written(t) return t and L["Loot council"] .. ": " .. t or L["Loot council"] end
  return say, written(say), written(reason and reason .. ", " .. votes or votes)
end

-- "Votes: A for B, C for D", when the raid may know.
function RaidLoot:VoteLines(d)
  local item, s = self:Item(d), Session.current
  if self.run.tell ~= "votes" or not s or s.votes == "secret" then return {} end
  local list = {}
  for who, target in pairs(item.votes) do if wants(item, target) then list[#list + 1] = string.format(L["%s for %s"], who, target) end end
  if #list == 0 then return {} end
  table.sort(list)
  return RaidLoot.NameLines(L["Votes: "], list)
end

-- every change of an item the council decides goes out by itself
HSQ:On("LOOT_SESSION_CHANGED", function()
  local s = Session.current
  if not (s and s.live and s.council and s.owner == me()) or s.practice then return end
  for _, item in pairs(s.items) do if item.style == "council" and not item.awarded then RaidLoot:ShareCouncil(item) end end
end)
