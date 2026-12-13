-- The practice loot round: both loot windows with pretend items and pretend
-- raiders, for the introduction (UI/IntroLoot.lua) and the Loot Office's
-- Practice buttons.
--
-- Safe by construction. The round lives in Practice.current, never in the real
-- session's own state, and this file has no way out: it sends no message, adds
-- no record, posts no chat line, makes no /roll, hands over no item and saves
-- nothing (tests/practice_spec.lua reads this file and fails when such a call
-- appears). The loot windows choose between the real session and this round in
-- one place, source() in UI/LootFrames.lua, and there a real session always
-- comes first. A real session starting, a raid group, an instance or a fight
-- ends the round at once.
--
-- The round answers the same calls the windows make on a real session
-- (IsOwner, Respond, Award, Undo, Skip, GiveTime, RerollTie, CheckTimers,
-- Unanswered, Others, HandPrice, AddItem, Announce, Vote), all of them on
-- pretend data only.
local _, HSQ = ...
local Practice = HSQ:NewModule("Practice")
local L, Util, Items, Charter, Decide = HSQ.L, HSQ.Util, HSQ.Items, HSQ.Charter, HSQ.Decide
local Real = HSQ.Session -- read only: is a real session open, who may run one, my time to answer

Practice.current = nil    -- the round on screen: { practice = true, side = "raider" | "runner", items = {...}, ... }
Practice.lastAnswer = nil -- what I pressed on the raider's side (kept in memory only, for the introduction)
Practice.myRoll = nil     -- a fixed pretend roll for me (tests); nil picks a number

Practice.SECS = 60        -- the pretend time to answer, when I chose none of my own
Practice.FIRST, Practice.GAP = 1.5, 1.2 -- seconds until the first pretend answer, and between answers
Practice.GIVE_AFTER = 3   -- raider's side: the pretend loot runner gives the item this long after my answer
Practice.MAX_ITEMS = 8

-- Well-known raid items (in the bundled loot data): boots, a two-handed axe, a helm.
Practice.ITEMS = { 16800, 17076, 16866 }

-- The pretend raid. Made-up names, never guildmates (a name that happens to be
-- in the guild is left out). Two share a first name, as real raiders can.
--   share: their Warmarks, as a multiple of the team's price level
--   pr: their priority under the earn and spend ratio; plus: main-spec wins this raid
--   boost: their attendance bonus on a boosted roll
--   answers: for the first, second and third item { tier, roll, bid as a share of the price }; false = no answer
Practice.MASTER = "Hale Ironbrook"
Practice.CAST = {
  { name = "Brena Ashfield", class = "WARRIOR", share = 3.2, pr = 1.84, plus = 1, boost = 16,
    answers = { { "ms", 62, 0.7 }, { "ms", 91, 0.9 }, { "os", 30 } } },
  { name = "Brena Holloway", class = "PRIEST", share = 2.4, pr = 1.37, plus = 0, boost = 12,
    answers = { { "os", 48 }, { "ms", 57, 0.75 }, { "ms", 76, 0.85 } } },
  { name = "Tolan Greywood", class = "MAGE", share = 2.0, pr = 1.12, plus = 0, boost = 20,
    answers = { { "ms", 71, 0.9 }, { "os", 44 }, { "ms", 64, 0.7 } } },
  { name = "Mirel Dawnbrook", class = "DRUID", share = 3.6, pr = 2.05, plus = 0, boost = 8,
    answers = { { "pass" }, { "ms", 23, 0.6 }, { "ms", 88, 0.95 } } },
  { name = "Garrick Stonehand", class = "ROGUE", share = 1.4, pr = 0.92, plus = 0, boost = 18,
    answers = { { "ms", 35, 0.6 }, false, { "cosmetic", 52 } } },
  { name = "Sela Thornwick", class = "HUNTER", share = 2.8, pr = 1.58, plus = 0, boost = 14,
    answers = { { "ms", 80, 0.8 }, { "pass" }, { "ms", 19, 0.5 } } },
}
-- Who reserved the first item on the loot runner's side, and for how many raids in a row.
local RESERVERS = { ["Tolan Greywood"] = 2, ["Sela Thornwick"] = 1 }
-- The officers' pretend priority list for the second item.
local PRIO = { "Brena Holloway", "Brena Ashfield" }
-- Pretend council votes, for the main-spec answers in the order of the cast.
local VOTES = { 1, 3, 2 }

local ROLLS = { roll = true, plusone = true, boosted = true, sr = true, wm = true, prio = true }
local NO_ANSWERS = { hard = true, give = true, group = true } -- styles nobody answers
local TIERS = { ms = true, os = true, cosmetic = true, pass = true }

---------------------------------------------------------------------------
-- When a round may run
---------------------------------------------------------------------------
-- A yes or no from the game. A value the game hides counts as yes: it only
-- hides them in a fight or an instance.
local function yes(fn)
  if type(fn) ~= "function" then return false end
  local ok, v = pcall(fn)
  if not ok then return false end
  return Util.IsSecret(v) or v == true
end

-- Why a practice round cannot run right now: one line for the player and a
-- short code, or nil when it can.
local fighting = false -- between the game's "fight began" and "fight over"
function Practice:Blocked()
  -- loot sessions switched off (Features): no loot windows, not even pretend ones
  if HSQ.Features and not HSQ.Features:On("loot") then
    return L["Loot sessions are switched off. Switch them on in Features to practice."], "off"
  end
  if Real.current then return L["A real loot session is open. Practice when it is over."], "session" end
  if yes(_G.IsInRaid) then return L["You are in a raid group. Practice when you have left it."], "raid" end
  if yes(_G.IsInInstance) then return L["You are in an instance. Practice outside it."], "instance" end
  if fighting or yes(_G.InCombatLockdown) then return L["You are in combat. Practice after the fight."], "combat" end
  return nil
end

-- The team whose loot I may run (my own team first), or nil. Outside a guild
-- anyone may run loot, as for a real session.
local function runTeam()
  local Teams = HSQ.Teams
  local own = Teams:Default()
  if not HSQ.DB:GuildKey() or Real:CanRun(own) then return own end
  for _, t in ipairs(Teams:All()) do
    if Real:CanRun(t.id) then return t.id end
  end
  return nil
end

-- May I open the loot runner's side? Only those who may run a real session.
function Practice:MayRun() return runTeam() ~= nil end

-- Can this side start now? true, or false and why.
function Practice:CanStart(side)
  local why = self:Blocked()
  if why then return false, why end
  if side == "runner" and not self:MayRun() then
    return false, L["Only officers and raid leaders who run loot can practice the loot master's window."]
  end
  return true
end

-- "raider", "runner" or nil.
function Practice:Active() return self.current and self.current.side or nil end

---------------------------------------------------------------------------
-- The ways loot can be shared: every ready-made set of rules in one plain
-- line each, with the guild's own marked (the introduction's card).
---------------------------------------------------------------------------
local WAY_LINE = {
  sr_wm = L["Raiders reserve items before the raid and roll for those. Everything else goes to the raider with the most Warmarks, who pays its price."],
  sr_roll = L["Raiders reserve items before the raid and roll for those. Everything else is an open roll, main spec before off spec."],
  plusone = L["Everyone rolls. Raiders with fewer wins in this raid go first."],
  council = L["Raiders say how much they want the item. The loot council decides."],
  ratio = L["Your priority is what you earned divided by what you spent. The highest priority wins."],
  bid = L["Raiders bid Warmarks in secret. The highest bid wins and pays one more than the second highest."],
  prio = L["Officers keep a list of names for an item. The first raider on it who wants the item gets it."],
}

-- The set of rules my guild's team uses: a ready-made set's key, or nil and the
-- name of the guild's own rules. Outside a guild: nil, nil.
function Practice:GuildWay()
  if not HSQ.DB:GuildKey() then return nil, nil end
  local t = HSQ.Teams:Get(HSQ.Teams:Default())
  local id = t and t.charter or "bundle:sr_wm"
  if type(id) == "string" and id:sub(1, 7) == "bundle:" and Charter.BUNDLES[id:sub(8)] then return id:sub(8), nil end
  local own = Charter:Get(id)
  return nil, own and own.name or nil
end

-- One row per ready-made set, in the Loot Charter's order:
-- { key, name, text, own = true for the guild's }. Second value: the name of
-- the guild's own rules, when it uses none of the ready-made sets.
function Practice:Ways()
  local mine, custom = self:GuildWay()
  local out = {}
  for _, key in ipairs(Charter.BUNDLE_ORDER) do
    local b = Charter.BUNDLES[key]
    if b then
      -- a set added later says its last rule (the one for "everything else") until it has a line here
      local last = b.rules[#b.rules]
      local way = { key = key, own = key == mine }
      way.name = L[b.name]
      way.text = WAY_LINE[key] or (last and Charter.Describe(last)) or ""
      out[#out + 1] = way
    end
  end
  return out, custom
end

---------------------------------------------------------------------------
-- The round's parts
---------------------------------------------------------------------------
local ticker

-- Draw the loot windows again, and tell the pages that show a Practice button.
local function redraw()
  local LF = HSQ.LootFrames
  if LF then
    if LF.session and LF.session:IsShown() then LF.session:Refresh() end
    if LF.popup and LF.popup:IsShown() then LF.popup:Refresh() end
  end
  HSQ:Fire("LOOT_PRACTICE_CHANGED")
end

-- The time to answer, as in a real session: seconds, counted on the game's clock.
local function arm(item, secs)
  item.secs, item.due = secs, GetTime() + secs
  item.closed, item.closedBy, item.closedAt = nil, nil, nil
end

local function close(item, by)
  item.closed, item.closedBy, item.closedAt = true, by, GetTime()
  item.due = nil
end

local function takes(item)
  if item.awarded or item.closed then return false end
  return not (type(item.due) == "number" and GetTime() >= item.due)
end

-- The game's own link when it has the item loaded, else a stand-in the windows
-- show the bundled name for.
local function itemLink(id)
  local link = Items.Link(id)
  if type(link) == "string" and link:find("|H", 1, true) then return link end
  return string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[Item %d]|h|r", id, id)
end

-- What the guild's rules need to know about an item, from the pretend raid.
local function context(s, item)
  local ctx = { roles = s.roles, plusOnes = s.plusOnes, standings = s.standings, boosts = s.boosts,
    reservers = s.streaks[item.id] or {}, prio = s.prio[item.id] }
  ctx.reserved = next(ctx.reservers) ~= nil
  local cfg = s.cfg
  if cfg then
    ctx.preset = cfg.preset
    ctx.price = Items.Price(item.desc, cfg)
    if cfg.preset == "bid" and (cfg.minBidShare or 0) > 0 then ctx.minBid = math.max(1, math.ceil(ctx.price * cfg.minBidShare)) end
    local share = math.max(0, math.min(1, cfg.osShare or 0))
    if share > 0 then ctx.osPrice = math.max(1, math.floor(ctx.price * share + 0.5)) end
    -- one main-spec Warmarks item a night, as in a real session
    if cfg.onePerNight then
      ctx.wonTonight = {}
      for _, other in pairs(s.items) do
        local a = other.awarded
        if a and other.style == "wm" and a.plus and (a.price or 0) > 0 then ctx.wonTonight[a.to] = true end
      end
    end
  end
  return ctx
end

-- The guild's rule for the item. A practice item must be one raiders answer:
-- when the rule hands it straight to somebody, the guild's rule for
-- "everything else" stands in (the last one raiders answer), else an open roll.
local function ruleFor(charter, desc, ctx)
  local rule = Charter.Evaluate(charter, desc, ctx)
  if not NO_ANSWERS[rule.style] then return rule end
  local rules = charter.rules or {}
  for k = #rules, 1, -1 do
    if not NO_ANSWERS[rules[k].style] and not (rules[k].match and rules[k].match.reserved) then return rules[k] end
  end
  local open = { style = "roll" }
  return open
end

local function recompute(s, item)
  if item.awarded then return end
  item.result = Decide.Winner(item.style, item.responses, context(s, item), item.opts)
end

local function bidding(item)
  return item.style == "wm" and (item.opts and item.opts.preset) == "bid"
end

-- A tie is settled with pretend new rolls, which are in at once.
local function breakTie(s, item)
  local tie = not item.awarded and item.result and item.result.tie
  if not tie then return false end
  item.tiebreak = {}
  for k, n in ipairs(tie) do
    item.tiebreak[n] = true
    item.responses[n] = item.responses[n] or {}
    item.responses[n].tb = math.max(1, 97 - k * 7)
  end
  recompute(s, item)
  return true
end

-- Put a pretend item up. k: which of the cast's three sets of answers it gets.
local function putUp(s, link, k, reservers)
  local desc = Items.Describe(link)
  if not desc.id then return nil end
  s.n = s.n + 1
  local item = { i = s.n, link = desc.link or link, id = desc.id, desc = desc, responses = {}, votes = {}, k = k }
  if reservers then s.streaks[item.id] = reservers end
  local ctx = context(s, item)
  local rule = ruleFor(s.charter, desc, ctx)
  -- a copy: the rule's own options belong to the guild's rules and must not change
  item.style, item.opts = rule.style, Util.DeepCopy(rule.opts or {})
  if item.style == "wm" then item.opts.preset = item.opts.preset or ctx.preset end
  item.ruleText = Charter.Describe(rule)
  if item.style == "wm" then item.price, item.minBid = ctx.price, bidding(item) and ctx.minBid or nil end
  arm(item, s.secs)
  s.items[item.i] = item
  recompute(s, item)
  return item
end

-- The pretend raiders' answers for an item arrive one after another.
local function schedule(s, item, first)
  local at = GetTime() + first
  for _, c in ipairs(s.castList) do
    local a = c.answers[item.k]
    if a then
      s.script[#s.script + 1] = { at = at, i = item.i, name = c.name, a = a }
      at = at + Practice.GAP
    end
  end
  if item.style == "council" then s.script[#s.script + 1] = { at = at, i = item.i, votes = true } end
end

local give -- (below)

-- The script in the order it plays: by time, then by item, votes after answers.
local function inOrder(a, b)
  if a.at ~= b.at then return a.at < b.at end
  if a.i ~= b.i then return a.i < b.i end
  if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
  return (a.votes and 1 or 0) < (b.votes and 1 or 0)
end

-- One step of the script: an answer, the council's votes, or the item is given.
local function deliver(s, e, late)
  local item = s.items[e.i]
  if not item or item.awarded then return end
  if e.give then give(s, item); return end
  if e.votes then
    local n = 0
    for _, c in ipairs(s.castList) do
      local r = item.responses[c.name]
      if r and r.tier == "ms" then n = n + 1; r.votes = VOTES[n] or 0 end
    end
    recompute(s, item)
    return
  end
  -- a closed item takes no late answers (so "No answer from" has somebody to name)
  if not late and not takes(item) then return end
  -- on a reserved item only its reservers answer
  if item.style == "sr" and not (s.streaks[item.id] or {})[e.name] then return end
  local a = e.a
  local r = { tier = a[1] }
  if a[1] ~= "pass" then
    if bidding(item) then
      if a[1] == "ms" then r.bid = math.max(item.minBid or 1, math.floor((item.price or 0) * (a[3] or 0.5))) end
    elseif ROLLS[item.style] then
      r.roll = a[2]
    end
  end
  item.responses[e.name] = r
  recompute(s, item)
end

-- Run the script: the steps that are due (all = every step, whatever its time).
-- True when something happened.
local function runScript(s, all)
  local now, ran = GetTime(), false
  table.sort(s.script, inOrder)
  while s.script[1] and (all or s.script[1].at <= now) do
    local e = table.remove(s.script, 1)
    deliver(s, e, all)
    ran = true
    if Practice.current ~= s then break end
  end
  return ran
end

-- Raider's side: the pretend loot runner gives the item. Every pretend answer
-- still on its way arrives first.
give = function(s, item)
  if item.awarded then return end
  local rest = {}
  for _, e in ipairs(s.script) do
    if e.i == item.i and not e.give then deliver(s, e, true) elseif e.i ~= item.i then rest[#rest + 1] = e end
  end
  s.script = rest
  recompute(s, item)
  breakTie(s, item)
  local r = item.result or {}
  local to, why, price = r.winner, r.reason, r.price
  if not to then
    -- nobody wanted it: the pretend loot runner picks somebody
    to, why, price = s.castList[1] and s.castList[1].name or Practice.MASTER, L["Loot master's choice"], 0
  end
  item.awarded = { to = to, why = why, price = price or 0 }
  s.done = true
end

-- Raider's side: the item is given a little after my answer (or after its time ran out).
local function giveSoon(s, item, after)
  for k = #s.script, 1, -1 do
    if s.script[k].give and s.script[k].i == item.i then table.remove(s.script, k) end
  end
  s.script[#s.script + 1] = { at = GetTime() + after, i = item.i, give = true }
end

---------------------------------------------------------------------------
-- Starting and ending
---------------------------------------------------------------------------
local function stopTicker()
  if ticker then ticker:Cancel(); ticker = nil end
end

-- Is the window this round opened still on screen? Closing it ends the round.
local function windowShown(s)
  local LF = HSQ.LootFrames
  local f = LF and (s.side == "runner" and LF.session or LF.popup)
  if not f then return true end
  local ok, shown = pcall(f.IsShown, f)
  return not ok or shown ~= false
end

-- A new, empty round with its pretend raid.
local function newRound(side, team)
  local me = HSQ.Members.me
  local guild = HSQ.DB:GuildKey() ~= nil
  local s = {
    id = "practice", practice = true, side = side, team = team,
    owner = side == "runner" and me or Practice.MASTER,
    items = {}, n = 0, script = {}, roles = {},
    plusOnes = {}, boosts = {}, standings = {}, streaks = {}, prio = {}, cast = {}, castList = {},
  }
  s.charter = guild and Charter:ForTeam(team) or Charter.BUNDLES.sr_roll
  s.cfg = guild and HSQ.Warmarks:Config(team) or nil
  -- my own time to answer when I chose one, so the bar runs as it will for my raids
  s.secs = (side == "runner" and Real:AnswerTime()) or Practice.SECS
  local base = s.cfg and tonumber(s.cfg.priceBase) or 0
  for _, c in ipairs(Practice.CAST) do
    -- never a real guildmate, and never me
    if c.name ~= me and not HSQ.Members:Has(c.name) then
      s.castList[#s.castList + 1] = c
      s.cast[c.name] = { name = c.name, class = c.class }
      s.plusOnes[c.name], s.boosts[c.name] = c.plus, c.boost
      if s.cfg then s.standings[c.name] = { bal = math.floor(base * c.share + 0.5), pr = c.pr } end
    end
  end
  -- my own Warmarks are read, never changed: the round works on a copy
  if s.cfg and type(me) == "string" then
    local main = HSQ.Alts and HSQ.Alts:MainOf(me) or me
    local st = HSQ.Warmarks:Standings(team)[main]
    if type(st) == "table" then
      local copy = { bal = st.bal, pr = st.pr }
      s.standings[me], s.standings[main] = copy, copy
    end
  end
  return s
end

-- Start a round. side: "raider" (the pop-up) or "runner" (the session window).
-- opts.given (raider's side): the item is already given, with opts.answer as my
-- answer ({ tier, resp, bid }) when there is one.
-- Returns the round, or nil and one line that says why not.
function Practice:Start(side, opts)
  side = side == "runner" and "runner" or "raider"
  local ok, why = self:CanStart(side)
  if not ok then return nil, why end
  if self.current then self:End() end
  local team = side == "runner" and runTeam() or HSQ.Teams:Default()
  local s = newRound(side, team)
  if side == "runner" then
    -- three items; the last one is the one the window shows first, so its answers come first
    local ups = {}
    for k, id in ipairs(Practice.ITEMS) do
      ups[k] = putUp(s, itemLink(id), k, k == 1 and Util.DeepCopy(RESERVERS) or nil)
      if k == 2 and ups[k] then s.prio[ups[k].id] = PRIO; recompute(s, ups[k]) end
    end
    local wait = Practice.FIRST
    for k = #Practice.ITEMS, 1, -1 do
      if ups[k] then schedule(s, ups[k], wait); wait = wait + 0.4 end
    end
  else
    local item = putUp(s, itemLink(Practice.ITEMS[1]), 1)
    if item then schedule(s, item, Practice.FIRST) end
  end
  if s.n == 0 then return nil, L["The practice items could not be read. Try again in a moment."] end
  self.current = s
  if not ticker and C_Timer and C_Timer.NewTicker then
    ticker = HSQ:Ticker(0.25, function() Practice:Tick() end, "Practice")
  end
  local LF = HSQ.LootFrames
  if LF then
    if side == "runner" then LF:ShowSession() else LF:ShowPopup() end
  end
  if side == "raider" and opts and opts.given then
    local a = type(opts.answer) == "table" and opts.answer or nil
    if a and TIERS[a.tier] then self:Respond(1, a.tier, { resp = a.resp, bid = a.bid }) end
    self:Finish()
  end
  redraw()
  return s
end

local function endedLine(code)
  if code == "session" then return L["The practice round ended: a real loot session started."] end
  if code == "raid" then return L["The practice round ended: you joined a raid group."] end
  if code == "instance" then return L["The practice round ended: you entered an instance."] end
  if code == "combat" then return L["The practice round ended: you entered combat."] end
  return nil
end

-- End the round. code: why ("session", "raid", "instance", "combat" tell the
-- player in one line; anything else is silent).
function Practice:End(code)
  local s = self.current
  if not s then return false end
  self.current = nil
  stopTicker()
  -- the window the round opened closes with it, unless a real session now shows in it
  local LF = HSQ.LootFrames
  if LF and not Real.current then
    if s.side == "runner" and LF.session then LF.session:Hide() end
    if s.side == "raider" and LF.popup then LF.popup:Hide() end
  end
  redraw()
  local line = endedLine(code)
  if line then HSQ:Print(line) end
  return true
end

-- End the round when it may no longer run. True when it ended.
function Practice:Guard()
  if not self.current then return false end
  local why, code = self:Blocked()
  if not why then return false end
  self:End(code)
  return true
end

-- Four times a second while a round runs: the guard, the window, the times to
-- answer and the script.
function Practice:Tick()
  local s = self.current
  if not s then stopTicker(); return end
  if self:Guard() then return end
  if not windowShown(s) then self:End("closed"); return end
  local changed = self:CheckTimers(true)
  if runScript(s) then changed = true end
  if changed and self.current == s then redraw() end
end

-- The next pretend step happens now (tests, and the introduction).
function Practice:Step()
  local s = self.current
  if not s or not s.script[1] then return false end
  table.sort(s.script, inOrder)
  deliver(s, table.remove(s.script, 1), true)
  if self.current == s then redraw() end
  return true
end

-- Every pretend answer that is still on its way arrives now.
function Practice:Rush()
  local s = self.current
  if not s then return false end
  local gives = {}
  for k = #s.script, 1, -1 do
    if s.script[k].give then table.insert(gives, 1, table.remove(s.script, k)) end
  end
  runScript(s, true)
  if self.current ~= s then return true end
  for _, e in ipairs(gives) do s.script[#s.script + 1] = e end
  redraw()
  return true
end

-- Raider's side: the round plays out now, and the item is given.
function Practice:Finish()
  local s = self.current
  if not s or s.side ~= "raider" then return false end
  for _, item in pairs(s.items) do give(s, item) end
  s.script = {}
  redraw()
  return true
end

---------------------------------------------------------------------------
-- The calls the loot windows make (the same names as the real session's)
---------------------------------------------------------------------------
function Practice:IsOwner()
  return self.current ~= nil and self.current.owner == HSQ.Members.me
end

-- Close every item whose time is up. True when something closed.
function Practice:CheckTimers(quiet)
  local s = self.current
  if not s then return false end
  local now, changed = GetTime(), false
  for _, item in pairs(s.items) do
    if not item.awarded and not item.closed and type(item.due) == "number" and now >= item.due then
      close(item, "time")
      changed = true
      -- raider's side: the round goes on without my answer
      if s.side == "raider" then giveSoon(s, item, Practice.GIVE_AFTER) end
    end
  end
  if changed and not quiet then redraw() end
  return changed
end

-- My answer, from the pop-up. No /roll is made: a pretend number stands in for it.
function Practice:Respond(i, tier, extra)
  local s = self.current
  local item = s and s.items[i]
  if not item or item.awarded or not TIERS[tier] then return end
  if not takes(item) then return end
  local me = HSQ.Members.me
  if type(me) ~= "string" then return end
  local r = item.responses[me] or {}
  r.tier = tier
  r.resp = (extra and type(extra.resp) == "string") and extra.resp:sub(1, 40) or nil
  local bid = extra and tonumber(extra.bid)
  if bid and bid == bid then
    r.bid = math.max(0, math.min(1e6, math.floor(bid)))
    item.myBid = r.bid
  end
  -- one pretend roll per item: changing my answer keeps it
  if tier ~= "pass" and not r.roll and ROLLS[item.style] and not bidding(item) then
    r.roll = tonumber(self.myRoll) or math.random(1, 100)
    item.myRolled = true
  end
  item.responses[me] = r
  item.myResponse = tier
  item.myAnswer = r.resp or tier
  recompute(s, item)
  if s.side == "raider" then
    self.lastAnswer = { tier = tier, resp = r.resp, bid = r.bid }
    giveSoon(s, item, Practice.GIVE_AFTER)
  end
  redraw()
end

-- A Warmarks item for a pretend raider who did not answer: free, or this price
-- (as in a real session: the item's price, or under sealed bidding the lowest
-- bid that counts). nil when there is nothing to choose.
local function handPrice(s, item, name)
  if item.style ~= "wm" or type(name) ~= "string" or item.responses[name] then return nil end
  local ctx = context(s, item)
  local price
  if bidding(item) then price = ctx.minBid else price = ctx.price end
  if type(price) ~= "number" or price <= 0 then return nil end
  return price
end

-- What a pick by hand pays, as the real session works it out, on pretend numbers.
-- charge: a raider who did not answer pays (handPrice) instead of getting it free.
local function manualPrice(s, item, name, charge)
  if item.style ~= "wm" then return 0 end
  local r = item.responses[name]
  if not r then return charge == true and handPrice(s, item, name) or 0 end
  local ctx = context(s, item)
  if r.tier == "os" then return ctx.osPrice or 0 end
  if r.tier ~= "ms" then return 0 end
  if bidding(item) then
    -- as in a real session: nobody bids more than they have
    return math.max(Decide.CountedBid(r.bid, ctx.standings, name), ctx.minBid or 0)
  end
  return ctx.price or 0
end

-- The pretend raiders who did not answer an item: they can be given it too,
-- as anybody in a real group can.
function Practice:Others(item)
  local s = self.current
  if not s or not self:IsOwner() or type(item) ~= "table" or item.awarded then return {}, true end
  local out = {}
  for _, c in ipairs(s.castList) do
    if not (item.responses and item.responses[c.name]) then out[#out + 1] = c.name end
  end
  table.sort(out)
  return out, true
end

function Practice:HandPrice(i, name)
  local s = self.current
  local item = s and s.items[i]
  if not item or item.awarded or not self:IsOwner() then return nil end
  return handPrice(s, item, name)
end

-- Every open item is worked out again (a win changes the pretend numbers).
local function recomputeAll(s)
  for _, item in pairs(s.items) do recompute(s, item) end
end

-- Give an item: the raider the rules name, or the one I picked. Nothing is
-- recorded and nobody is told; only the round's pretend numbers move.
-- charge = true: a raider who did not answer pays for it (see handPrice).
function Practice:Award(i, name, charge)
  local s = self.current
  local item = s and s.items[i]
  if not item or not self:IsOwner() then return false end
  if item.awarded then return false, L["This item is already awarded. Undo the award first to change it."] end
  if type(name) ~= "string" then name = nil end
  name = name or (item.result and item.result.winner)
  if not name then return false, L["No winner yet."] end
  local suggested = item.result and item.result.winner == name
  -- a pick by hand: a raider who answered, or one of the pretend raid
  if not suggested and not item.responses[name] and not s.cast[name] then return false end
  local why = suggested and item.result.reason or L["Loot master's choice"]
  local price
  if suggested then price = item.result.price or 0 else price = manualPrice(s, item, name, charge) end
  local tier = item.responses[name] and item.responses[name].tier
  local plus = tier == nil or tier == "ms"
  -- sealed bids stay on screen as they counted at this moment
  if bidding(item) then
    for who, r in pairs(item.responses) do
      if r.bid then r.counted = Decide.CountedBid(r.bid, s.standings, who) end
    end
  end
  item.awarded = { to = name, why = why, price = price, plus = plus or nil }
  if plus then s.plusOnes[name] = (s.plusOnes[name] or 0) + 1 end
  local st = s.standings[name]
  if st and price > 0 and type(st.bal) == "number" then st.bal = st.bal - price end
  recomputeAll(s)
  redraw()
  return true
end

-- Take a gift back: the item is open again and the pretend numbers return.
function Practice:Undo(i)
  local s = self.current
  local item = s and s.items[i]
  if not item or not item.awarded or not self:IsOwner() then return false end
  local a = item.awarded
  if a.plus then s.plusOnes[a.to] = math.max(0, (s.plusOnes[a.to] or 1) - 1) end
  local st = s.standings[a.to]
  if st and (a.price or 0) > 0 and type(st.bal) == "number" then st.bal = st.bal + a.price end
  item.awarded = nil
  for _, r in pairs(item.responses) do r.counted = nil end
  recomputeAll(s)
  redraw()
  return true
end

-- A tie: the tied raiders "roll again" (pretend rolls, in at once).
function Practice:RerollTie(i)
  local s = self.current
  local item = s and s.items[i]
  if not item or not self:IsOwner() then return false end
  if not breakTie(s, item) then return false end
  redraw()
  return true
end

-- Skip: the item stops taking answers now. Nothing is given.
function Practice:Skip(i)
  local s = self.current
  local item = s and s.items[i]
  if not item or not self:IsOwner() or item.awarded or item.closed then return false end
  close(item, "skip")
  redraw()
  return true
end

-- Give more time: the item takes answers again.
function Practice:GiveTime(i, secs)
  local s = self.current
  local item = s and s.items[i]
  if not item or not self:IsOwner() or item.awarded then return false end
  if secs == nil then secs = Real:AnswerTime() or Real.MORE_TIME end
  secs = Real.ValidSecs(secs)
  if not secs then return false end
  arm(item, secs)
  redraw()
  return true
end

-- Which pretend raiders have not answered an item (on a reserved item only
-- its reservers are expected to).
function Practice:Unanswered(item)
  local s = self.current
  if not s or type(item) ~= "table" then return nil end
  local only = item.style == "sr" and s.streaks[item.id] or nil
  local out = {}
  for _, c in ipairs(s.castList) do
    if not (item.responses and item.responses[c.name]) and (not only or only[c.name]) then out[#out + 1] = c.name end
  end
  table.sort(out)
  return out
end

-- Loot runner's side: one more pretend item, from a link in the window's box.
function Practice:AddItem(link)
  local s = self.current
  if not s or not self:IsOwner() or type(link) ~= "string" then return nil end
  if s.n >= Practice.MAX_ITEMS then return nil end
  local item = putUp(s, link, s.n % #Practice.ITEMS + 1)
  if not item then return nil end
  schedule(s, item, Practice.FIRST)
  redraw()
  return item.i
end

-- Nothing is posted to chat and nobody votes in a practice round.
function Practice:Announce() return false end
function Practice:Vote() return false end

---------------------------------------------------------------------------
-- The world changed (group, zone, fight): end a round that may no longer run,
-- and tell the pages with a Practice button when what blocks one has changed.
local lastCode
function Practice:Watch()
  local ended = self:Guard()
  local _, code = self:Blocked()
  if code ~= lastCode then
    lastCode = code
    if not ended then HSQ:Fire("LOOT_PRACTICE_CHANGED") end
  end
end

function Practice:OnEnable()
  -- a real session (mine or somebody's) ends the round at once
  HSQ:On("LOOT_SESSION_CHANGED", function() Practice:Guard() end)
  HSQ:On("LOOT_ITEM_UP", function() Practice:Guard() end)
  HSQ:OnWoW("GROUP_ROSTER_UPDATE", function() Practice:Watch() end)
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", function() Practice:Watch() end)
  HSQ:OnWoW("ZONE_CHANGED_NEW_AREA", function() Practice:Watch() end)
  -- (the game says a fight began a moment before it reports being in one)
  HSQ:OnWoW("PLAYER_REGEN_DISABLED", function() fighting = true; Practice:Watch() end)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function() fighting = false; Practice:Watch() end)
end
