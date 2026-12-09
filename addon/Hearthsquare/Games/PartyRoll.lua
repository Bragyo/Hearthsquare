-- Party Deathroll: a Deathroll for the whole party or raid on the game's own
-- /roll, which everybody sees and nobody can fake. One player with
-- Hearthsquare calls the game; everybody else plays with or without the addon.
-- Rules, the live table, the readers and the caller's chat lines. No frames.
-- Plan: docs/DEATHROLL-PLAN.md, Part 1.
--
-- How a game goes: the caller opens a sign-up (a line in group chat); players
-- type 1 in party or raid chat to join; the caller starts, the order is drawn
-- at random; each player in turn does /roll <current number>. A roll above 1
-- is the next player's number. A 1 knocks the roller out, the number goes
-- back to the start and the next player still in rolls first. The last
-- player left wins.
--
-- RULES (pure functions, they never change the state they get)
--   PartyRoll.STARTS = { 100, 1000, 10000 }, PartyRoll.DEFAULT = 1000
--   PartyRoll.CleanStart(n)            -> one of STARTS (anything else: 1000)
--   PartyRoll.New(start, order)        -> state, or nil and "players"
--       order: 2 to MAX_PLAYERS full names, no doubles
--       state = { start, order, out = { [name] = round }, removed = { [name] = true },
--                 turn (index into order), ceiling, round, over, winner,
--                 rolls = { { who, v, of, round } } (the last KEEP_ROLLS),
--                 seq (every roll, skip and remove adds 1; never cut) }
--   PartyRoll.Current(state)           -> the name whose turn it is (nil when over)
--   PartyRoll.Alive(state)             -> names still in, in order
--   PartyRoll.Seq(state)               -> seq (a state from 1.0.6 or older has none: its rolls count)
--   PartyRoll.Apply(state, who, value, lo, hi) -> new state, or nil and "over" | "turn" | "range"
--   PartyRoll.Skip(state)              -> new state (turn moves on, ceiling unchanged), or nil, "over"
--   PartyRoll.Remove(state, name)      -> new state, or nil and "over" | "player"
--   (Skip and Remove called with ":" are the caller's actions below; the rules
--   are also there as PartyRoll.SkipState and PartyRoll.RemoveState.)
--
-- THE LIVE TABLE (one at a time, saved in HSQ.DB.char.games.party)
--   PartyRoll:Table() -> nil or { id, phase = "signup" | "playing" | "ended",
--       caller, start, players (sign-up list, in joining order), state (once
--       playing), hidden (true while the game hides chat lines), ignored (the
--       last roll that did not count: { who, v, lo, hi, why }) }. Read only.
--   PartyRoll:IsCaller(), PartyRoll:MyTurn(), PartyRoll:InGroup(),
--   PartyRoll:Channel() -> "RAID" | "PARTY" | nil
--   Caller: PartyRoll:OpenSignup(start), PartyRoll:Drop(name), PartyRoll:Begin(),
--           PartyRoll:Skip(), PartyRoll:Remove(name), PartyRoll:End()
--   Anyone: PartyRoll:Join(), PartyRoll:Roll(), PartyRoll:Clear(),
--           PartyRoll:Record() -> { played, won, out }
--   Every action returns true, or false and a reason already translated
--   (L[...]) for the window to show.
--
-- EVENTS: HSQ:Fire("PARTYROLL_CHANGED", what, ...) with what =
--   "signup", "joined" (name), "dropped" (name), "begin", "roll" (who, value, of),
--   "ignored" (who, value, why), "out" (who), "skip" (who), "win" (who), "end",
--   "hidden" (bool), "sync" (the caller's answer moved my table on),
--   "clear" ("group" when the table ended because my group no longer holds it).
--
-- THE GROUP: a table in sign-up or play belongs to my group and its caller.
-- When I am in no group, or the caller is surely not in mine (every name in
-- the group could be read), it ends for me quietly after GROUP_WAIT seconds:
-- cleared, nothing said, nothing counted. Other changes in the group keep it.
-- While I am in no group no roll is read.
--
-- MESSAGE "DP" (party or raid channel only, taken only from the table's
-- caller, who must be in my group), field k:
--   o sign-up opened { id, n }      s set-up { id, n, o = order }
--   k skip { id, r, seq }            r remove { id, p = name, r, seq }
--   e end { id }                     q where does the table stand { id, c = caller }
--   a its answer { id, t = the table, with its last 20 rolls } or { id, gone = true }
-- After the set-up every client reads the rolls itself. r is the count of
-- rolls kept (for 1.0.6 and older, which compare it), seq the state's seq;
-- both are taken before the action. A client that sees a gap (a roll that
-- does not fit, or a seq other than mine) asks the caller with "q", one ask at
-- a time and at most one every ASK_GAP seconds, and takes the answer only
-- when it is not behind its own table. The caller answers at most once every
-- ANSWER_GAP seconds; the answer reaches the whole group. Ids start with the
-- time, so the smaller id is the older sign-up: when two sign-ups are open at
-- once, the smaller id wins on every client, and the caller of the winner
-- sends its "o" once more for the clients that only know the other one.
-- 1.0.6 and older ignore the new field seq (in "k", "r" and the state of an
-- answer) and keep the first sign-up they saw.
local _, HSQ = ...
local PartyRoll = HSQ:NewModule("PartyRoll")
local Util, L = HSQ.Util, HSQ.L
local floor = math.floor

PartyRoll.STARTS = { 100, 1000, 10000 }
PartyRoll.DEFAULT = 1000
PartyRoll.MAX_PLAYERS = 40      -- a full raid
PartyRoll.KEEP_ROLLS = 100      -- rolls kept in a state (the oldest go first)
PartyRoll.ASK_WAIT = 10         -- seconds a reloaded client waits for the caller's answer
PartyRoll.ASK_GAP = 6           -- at most one ask every this many seconds (the caller answers one per 5)
PartyRoll.ANSWER_GAP = 2        -- the caller answers at most this often; the answer reaches the whole group
PartyRoll.ANSWER_SAME = 5       -- a client that asks again within this many seconds waits that long for it
PartyRoll.GROUP_WAIT = 3        -- seconds before a table whose group looks gone ends (the roster can lag)
PartyRoll.MSG = "DP"
PartyRoll.random = function(n) return math.random(n) end -- the draw of the order (tests replace it)

local function whole(v)
  return type(v) == "number" and v == floor(v) and v == v and v > -math.huge and v < math.huge
end

local function validName(n)
  return type(n) == "string" and not Util.IsSecret(n) and #n >= 1 and #n <= Util.NAME_MAX
end

local function validId(id)
  return type(id) == "string" and #id >= 1 and #id <= 24 and not id:find("[^%w]")
end

---------------------------------------------------------------------------
-- Rules
---------------------------------------------------------------------------
function PartyRoll.CleanStart(n)
  for _, s in ipairs(PartyRoll.STARTS) do
    if n == s then return s end
  end
  return PartyRoll.DEFAULT
end

local function copy(state)
  local n = {}
  for k, v in pairs(state) do n[k] = v end
  n.order, n.out, n.removed, n.rolls = {}, {}, {}, {}
  for i, v in ipairs(state.order) do n.order[i] = v end
  for k, v in pairs(state.out or {}) do n.out[k] = v end
  for k, v in pairs(state.removed or {}) do n.removed[k] = v end
  for i, r in ipairs(state.rolls or {}) do n.rolls[i] = r end
  return n
end

local function isState(state)
  return type(state) == "table" and type(state.order) == "table" and type(state.out) == "table"
end

function PartyRoll.Seq(state)
  if not isState(state) then return 0 end
  if whole(state.seq) then return state.seq end
  return type(state.rolls) == "table" and #state.rolls or 0
end

function PartyRoll.New(start, order)
  if type(order) ~= "table" or #order < 2 or #order > PartyRoll.MAX_PLAYERS then return nil, "players" end
  local seen, list = {}, {}
  for i, name in ipairs(order) do
    if not validName(name) or seen[name] then return nil, "players" end
    seen[name] = true
    list[i] = name
  end
  start = PartyRoll.CleanStart(start)
  return { start = start, order = list, out = {}, removed = {}, turn = 1, ceiling = start, round = 1,
    rolls = {}, over = false, seq = 0 }
end

function PartyRoll.Current(state)
  if not isState(state) or state.over then return nil end
  return state.order[state.turn]
end

function PartyRoll.Alive(state)
  local list = {}
  if not isState(state) then return list end
  for _, name in ipairs(state.order) do
    if not state.out[name] then list[#list + 1] = name end
  end
  return list
end

-- The index of the next player still in after index `from` (going round).
local function nextIn(state, from)
  local n = #state.order
  for step = 1, n do
    local i = (from - 1 + step) % n + 1
    if not state.out[state.order[i]] then return i end
  end
  return from
end

-- After somebody left the game: over when one player is left, else the turn
-- goes to the next player still in after index `from` (when `move` is set).
local function settle(state, from, move)
  local alive = PartyRoll.Alive(state)
  if #alive <= 1 then
    state.over, state.winner = true, alive[1]
  elseif move then
    state.turn = nextIn(state, from)
  end
  return state
end

function PartyRoll.Apply(state, who, value, lo, hi)
  if not isState(state) or state.over then return nil, "over" end
  if who == nil or who ~= PartyRoll.Current(state) then return nil, "turn" end
  if lo ~= 1 or hi ~= state.ceiling or not whole(value) or value < 1 or value > state.ceiling then
    return nil, "range"
  end
  local n = copy(state)
  n.seq = PartyRoll.Seq(state) + 1
  n.rolls[#n.rolls + 1] = { who = who, v = value, of = state.ceiling, round = state.round }
  while #n.rolls > PartyRoll.KEEP_ROLLS do table.remove(n.rolls, 1) end
  if value == 1 then
    n.out[who] = state.round
    n.round = state.round + 1
    n.ceiling = n.start
    return settle(n, state.turn, true)
  end
  n.ceiling = value
  n.turn = nextIn(n, state.turn)
  return n
end

function PartyRoll.SkipState(state)
  if not isState(state) or state.over then return nil, "over" end
  local n = copy(state)
  n.seq = PartyRoll.Seq(state) + 1
  n.turn = nextIn(n, state.turn)
  return n
end

function PartyRoll.RemoveState(state, name)
  if not isState(state) or state.over then return nil, "over" end
  local found = false
  for _, p in ipairs(state.order) do
    if p == name then found = true end
  end
  if not found or state.out[name] then return nil, "player" end
  local n = copy(state)
  n.seq = PartyRoll.Seq(state) + 1
  n.out[name] = state.round
  n.removed[name] = true
  return settle(n, state.turn, PartyRoll.Current(state) == name)
end

-- A state that came from saved data or another client, checked and rebuilt
-- from known fields only. nil when anything is off.
local function cleanState(s)
  if type(s) ~= "table" then return nil end
  local start = s.start
  if PartyRoll.CleanStart(start) ~= start then return nil end
  local n = PartyRoll.New(start, s.order)
  if not n then return nil end
  local inOrder = {}
  for _, p in ipairs(n.order) do inOrder[p] = true end
  if type(s.out) ~= "table" or (s.removed ~= nil and type(s.removed) ~= "table") then return nil end
  for k, v in pairs(s.out) do
    if not inOrder[k] or not whole(v) or v < 1 or v > 100000 then return nil end
    n.out[k] = v
  end
  for k, v in pairs(s.removed or {}) do
    if not n.out[k] or v ~= true then return nil end
    n.removed[k] = true
  end
  if not whole(s.turn) or s.turn < 1 or s.turn > #n.order then return nil end
  if not whole(s.ceiling) or s.ceiling < 2 or s.ceiling > start then return nil end
  if not whole(s.round) or s.round < 1 or s.round > 100000 then return nil end
  if type(s.rolls) ~= "table" or #s.rolls > PartyRoll.KEEP_ROLLS then return nil end
  for i, r in ipairs(s.rolls) do
    if type(r) ~= "table" or not inOrder[r.who] or not whole(r.of) or r.of < 2 or r.of > start
      or not whole(r.v) or r.v < 1 or r.v > r.of or not whole(r.round) or r.round < 1 then return nil end
    n.rolls[i] = { who = r.who, v = r.v, of = r.of, round = r.round }
  end
  -- seq: every roll adds 1, so it is never below the rolls kept. A state from
  -- 1.0.6 or older has none and stays without (Seq() counts its rolls).
  n.seq = nil
  if s.seq ~= nil then
    if not whole(s.seq) or s.seq < #n.rolls or s.seq > 1000000000 then return nil end
    n.seq = s.seq
  end
  n.turn, n.ceiling, n.round = s.turn, s.ceiling, s.round
  local alive = PartyRoll.Alive(n)
  if s.over == true then
    if #alive > 1 or s.winner ~= alive[1] then return nil end
    n.over, n.winner = true, s.winner
  elseif s.over == false or s.over == nil then
    if #alive < 2 or n.out[n.order[n.turn]] then return nil end
  else
    return nil
  end
  return n
end
PartyRoll.CleanState = cleanState

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
local function store()
  local char = HSQ.DB.char
  if type(char.games) ~= "table" then char.games = {} end
  return char.games
end

local function live() return store().party end

local function running(t)
  return type(t) == "table" and (t.phase == "signup" or t.phase == "playing")
end

local function me()
  return (HSQ.Members and HSQ.Members.me) or Util.UnitName("player")
end

-- A whole table from saved data or the caller's answer, checked. nil when off.
local function cleanTable(t)
  if type(t) ~= "table" or not validId(t.id) or not validName(t.caller) then return nil end
  if t.phase ~= "signup" and t.phase ~= "playing" and t.phase ~= "ended" then return nil end
  local start = t.start
  if PartyRoll.CleanStart(start) ~= start then return nil end
  if type(t.players) ~= "table" or #t.players > PartyRoll.MAX_PLAYERS then return nil end
  local players, seen = {}, {}
  for i, p in ipairs(t.players) do
    if not validName(p) or seen[p] then return nil end
    seen[p], players[i] = true, p
  end
  local n = { id = t.id, phase = t.phase, caller = t.caller, start = start, players = players }
  if t.state ~= nil then
    n.state = cleanState(t.state)
    if not n.state or n.state.start ~= start then return nil end
  elseif t.phase == "playing" then
    return nil
  end
  if t.counted == true then n.counted = true end
  return n
end

local function tag(name)
  if name == nil then return "-" end
  if name == me() then return "me" end
  local t = live()
  if t and name == t.caller then return "caller" end
  local list = t and (t.state and t.state.order or t.players) or {}
  for i, p in ipairs(list) do
    if p == name then return "p" .. i end
  end
  return "?"
end

local function trace(...)
  local G = HSQ.Games
  if G and G.Trace then G.Trace("party", ...) end
end

local function fire(what, ...)
  HSQ:Fire("PARTYROLL_CHANGED", what, ...)
end

---------------------------------------------------------------------------
-- The group
---------------------------------------------------------------------------
function PartyRoll:InGroup()
  local ok, inGroup = pcall(function() return _G.IsInGroup and _G.IsInGroup() end)
  return ok and inGroup == true
end

local function inRaid()
  local ok, yes = pcall(function() return _G.IsInRaid and _G.IsInRaid() end)
  return ok and yes == true
end

function PartyRoll:Channel()
  if not self:InGroup() then return nil end
  return inRaid() and "RAID" or "PARTY"
end

-- One unit of my group: its full name; false when somebody is there whose name
-- cannot be read now (hidden, or not loaded yet); nil when nobody is there.
local function unitEntry(unit)
  local name = Util.UnitName(unit)
  if name and name ~= _G.UNKNOWNOBJECT and name ~= "Unknown" then return name end
  local ok, there = pcall(_G.UnitExists or function() return name ~= nil end, unit)
  if not ok or Util.IsSecret(there) or there then return false end
  return nil
end

-- The full names of everybody in my group (me included), and whether every
-- name could be read.
local function groupState()
  local set, sure = {}, true
  local mine = me()
  if mine then set[mine] = true end
  if not PartyRoll:InGroup() then return set, true end
  local function add(unit)
    local name = unitEntry(unit)
    if name then set[name] = true elseif name == false then sure = false end
  end
  if inRaid() then
    local count = 40
    local ok, n = pcall(_G.GetNumGroupMembers or function() return 40 end)
    if ok and whole(n) and n >= 0 and n <= 40 then count = n end
    for i = 1, count do add("raid" .. i) end
  else
    for i = 1, 4 do add("party" .. i) end
  end
  return set, sure
end

local function groupNames() return (groupState()) end
PartyRoll.GroupNames = groupNames

-- Where a live table stands with my group: "ok", "gone" (I am in no group, or
-- its caller is surely not in mine) or "unsure" (a name cannot be read now).
local function groupVerdict(t)
  if not PartyRoll:InGroup() then return "gone" end
  if t.caller == me() then return "ok" end
  local set, sure = groupState()
  if set[t.caller] then return "ok" end
  return sure and "gone" or "unsure"
end

local function dead(t)
  return running(t) and groupVerdict(t) == "gone"
end

---------------------------------------------------------------------------
-- The caller's chat lines
---------------------------------------------------------------------------
-- 1000 -> "1,000" (the way the Game Hall writes numbers)
local function num(n)
  n = floor(tonumber(n) or 0)
  local text = tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if text:sub(1, 1) == "," then text = text:sub(2) end
  return text
end
PartyRoll.Num = num

local LINE_MAX = 250

local function say(text)
  local channel = PartyRoll:Channel()
  if not channel or type(text) ~= "string" then return false end
  if #text > LINE_MAX then text = text:sub(1, LINE_MAX) end
  return Util.SendChat(text, channel)
end

-- The start lines: the order (cut into more lines when long), then who rolls first.
local function startLines(state)
  local lines = {}
  local head, more = L["Deathroll from %s. Order: %s."], L["Order, continued: %s."]
  local cur, first = {}, true
  local function render(list)
    local names = table.concat(list, ", ")
    if first then return string.format(head, num(state.start), names) end
    return string.format(more, names)
  end
  for _, name in ipairs(state.order) do
    cur[#cur + 1] = name
    if #cur > 1 and #render(cur) > LINE_MAX then
      cur[#cur] = nil
      lines[#lines + 1] = render(cur)
      first = false
      cur = { name }
    end
  end
  lines[#lines + 1] = render(cur)
  lines[#lines + 1] = string.format(L["%s rolls first: /roll %s"], PartyRoll.Current(state), tostring(state.ceiling))
  return lines
end
PartyRoll.StartLines = startLines

local function nextLine(state)
  if state.over then return string.format(L["%s wins the Deathroll."], tostring(state.winner)) end
  return string.format(L["%s rolls next: /roll %s"], PartyRoll.Current(state), tostring(state.ceiling))
end

---------------------------------------------------------------------------
-- Messages
---------------------------------------------------------------------------
local function send(data)
  local channel = PartyRoll:Channel()
  if not channel or not HSQ.Comm then return false end
  trace("out", data.k)
  return (HSQ.Comm:Send(PartyRoll.MSG, data, channel, nil, "NORMAL"))
end

-- The whole table for an answer. Only the last SNAPSHOT_ROLLS rolls go along:
-- 100 rolls would be about 30 packets, and an answer must be quick to help.
local SNAPSHOT_ROLLS = 20
local function snapshot(t)
  local s = { id = t.id, caller = t.caller, phase = t.phase, start = t.start, players = t.players }
  local state = t.state
  if state and #state.rolls > SNAPSHOT_ROLLS then
    local short = {}
    for k, v in pairs(state) do short[k] = v end
    short.rolls = {}
    for i = #state.rolls - SNAPSHOT_ROLLS + 1, #state.rolls do short.rolls[#short.rolls + 1] = state.rolls[i] end
    state = short
  end
  s.state = state
  return s
end

-- Ids have a fixed width and start with the time in seconds (it wraps about
-- every 12 days), so the smaller id is the older sign-up.
local idCount = 0
local function newId()
  idCount = idCount + 1
  return string.format("%05x%04x%02x", Util.Now() % 1048576, math.random(0, 65535), idCount % 256)
end

-- a before b, byte by byte: the same answer on every client, in any language.
local function idBefore(a, b)
  for i = 1, math.min(#a, #b) do
    local x, y = a:byte(i), b:byte(i)
    if x ~= y then return x < y end
  end
  return #a < #b
end
PartyRoll.IdBefore = idBefore

-- How far a copy of one table has come against another: the phase first,
-- then seq (the rolls kept when either has no seq). -1, 0 or 1.
local PHASE = { signup = 1, playing = 2, ended = 3 }
local function progress(a, b)
  local pa, pb = PHASE[a.phase] or 0, PHASE[b.phase] or 0
  if pa ~= pb then return pa < pb and -1 or 1 end
  local sa, sb = a.state, b.state
  if not sa or not sb then return 0 end
  local x, y
  if whole(sa.seq) and whole(sb.seq) then x, y = sa.seq, sb.seq else x, y = #sa.rolls, #sb.rolls end
  if x == y then return 0 end
  return x < y and -1 or 1
end

---------------------------------------------------------------------------
-- Records (mine, on this computer only)
---------------------------------------------------------------------------
local function record()
  local g = store()
  local r = g.partyRecord
  if type(r) ~= "table" then r = {}; g.partyRecord = r end
  for _, k in ipairs({ "played", "won", "out" }) do
    if not whole(r[k]) or r[k] < 0 then r[k] = 0 end
  end
  return r
end

function PartyRoll:Record()
  local r = record()
  return { played = r.played, won = r.won, out = r.out }
end

-- A finished game counts once for me when I was one of the players.
local function count(t)
  local s = t.state
  if t.counted or not s or not s.over then return end
  t.counted = true
  local mine = me()
  local was = false
  for _, p in ipairs(s.order) do
    if p == mine then was = true end
  end
  if not was then return end
  local r = record()
  r.played = r.played + 1
  if s.winner == mine then r.won = r.won + 1 end
  if s.out[mine] and not s.removed[mine] then r.out = r.out + 1 end
end

---------------------------------------------------------------------------
-- The table
---------------------------------------------------------------------------
function PartyRoll:Table() return live() end

function PartyRoll:IsCaller()
  local t = live()
  return t ~= nil and t.caller == me()
end

function PartyRoll:MyTurn()
  local t = live()
  return t ~= nil and t.phase == "playing" and t.state ~= nil and PartyRoll.Current(t.state) == me()
end

local function setHidden(t, on)
  if (t.hidden == true) == on then return end
  t.hidden = on or nil
  trace("hidden", tostring(on))
  fire("hidden", on)
end

-- The game is over (somebody won): the table ends and the records count it.
local function finish(t)
  t.phase = "ended"
  count(t)
  trace("win", tag(t.state.winner))
  fire("win", t.state.winner)
end

local function callerOnly()
  local t = live()
  if not t or t.caller ~= me() then return nil, L["Only the caller can do this."] end
  return t
end

-- My group no longer holds this table (I left, or its caller did): it ends for
-- me quietly. Nothing is said and nothing counts.
local function leave(t, why)
  if live() ~= t then return end
  store().party = nil
  PartyRoll.pending, PartyRoll.reloadAsk = nil, nil
  trace("left", why)
  fire("clear", "group")
end

function PartyRoll:OpenSignup(start)
  if not self:Channel() then return false, L["You are not in a party or raid."] end
  local old = live()
  if running(old) then
    if not dead(old) then return false, L["A Deathroll is already running."] end
    leave(old, "caller")
  end
  local mine = me()
  if not mine then return false, L["You are not in a party or raid."] end
  local t = { id = newId(), phase = "signup", caller = mine, start = PartyRoll.CleanStart(start), players = { mine } }
  store().party = t
  trace("signup", t.start)
  say(string.format(L["Deathroll from %s. Type 1 in chat to join."], num(t.start)))
  send({ k = "o", id = t.id, n = t.start })
  fire("signup")
  return true
end

local function dropFrom(t, name)
  for i, p in ipairs(t.players) do
    if p == name then
      table.remove(t.players, i)
      return true
    end
  end
  return false
end

function PartyRoll:Drop(name)
  local t, why = callerOnly()
  if not t then return false, why end
  if t.phase ~= "signup" then return false, L["The sign-up is not open."] end
  if not dropFrom(t, name) then return false, L["That player is not in the game."] end
  trace("drop", "?")
  send({ k = "r", id = t.id, p = name })
  fire("dropped", name)
  return true
end

function PartyRoll:Begin()
  local t, why = callerOnly()
  if not t then return false, why end
  if t.phase ~= "signup" then return false, L["The sign-up is not open."] end
  if #t.players < 2 then return false, L["At least two players are needed."] end
  local order = {}
  for i, p in ipairs(t.players) do order[i] = p end
  for i = #order, 2, -1 do
    local j = PartyRoll.random(i)
    order[i], order[j] = order[j], order[i]
  end
  local state = PartyRoll.New(t.start, order)
  if not state then return false, L["At least two players are needed."] end
  t.state, t.phase, t.ignored = state, "playing", nil
  trace("begin", #order, t.start)
  for _, line in ipairs(startLines(state)) do say(line) end
  send({ k = "s", id = t.id, n = t.start, o = order })
  fire("begin")
  return true
end

local function liveSkip(self)
  local t, why = callerOnly()
  if not t then return false, why end
  if t.phase ~= "playing" then return false, L["The game is not running."] end
  local who = PartyRoll.Current(t.state)
  local n = PartyRoll.SkipState(t.state)
  if not n then return false, L["The game is not running."] end
  local r, seq = #t.state.rolls, PartyRoll.Seq(t.state)
  t.state = n
  trace("skip", tag(who))
  say(nextLine(n))
  send({ k = "k", id = t.id, r = r, seq = seq })
  fire("skip", who)
  return true
end

local function liveRemove(self, name)
  local t, why = callerOnly()
  if not t then return false, why end
  if t.phase == "signup" then return self:Drop(name) end
  if t.phase ~= "playing" then return false, L["The game is not running."] end
  local wasTurn = PartyRoll.Current(t.state) == name
  local n = PartyRoll.RemoveState(t.state, name)
  if not n then return false, L["That player is not in the game."] end
  local r, seq = #t.state.rolls, PartyRoll.Seq(t.state)
  t.state = n
  trace("remove", tag(name))
  if wasTurn or n.over then say(nextLine(n)) end
  send({ k = "r", id = t.id, p = name, r = r, seq = seq })
  fire("out", name)
  if n.over then finish(t) end
  return true
end

-- Skip and Remove have one name for two jobs: PartyRoll.Skip(state) and
-- PartyRoll.Remove(state, name) are the rules (also SkipState, RemoveState);
-- PartyRoll:Skip() and PartyRoll:Remove(name) are the caller's actions at the
-- live table. Which one runs depends on whether the module itself is the first
-- argument.
function PartyRoll.Skip(a)
  if a == PartyRoll then return liveSkip(a) end
  return PartyRoll.SkipState(a)
end

function PartyRoll.Remove(a, b)
  if a == PartyRoll then return liveRemove(a, b) end
  return PartyRoll.RemoveState(a, b)
end

function PartyRoll:End()
  local t, why = callerOnly()
  if not t then return false, why end
  if not running(t) then return false, L["The game is not running."] end
  t.phase = "ended"
  trace("end")
  say(L["The Deathroll was ended."])
  send({ k = "e", id = t.id })
  fire("end")
  return true
end

function PartyRoll:Clear()
  local t = live()
  if not t then return true end
  if running(t) and t.caller == me() then self:End() end
  store().party = nil
  self.pending = nil
  trace("clear")
  fire("clear")
  return true
end

function PartyRoll:Join()
  local t = live()
  local channel = self:Channel()
  if not channel then return false, L["You are not in a party or raid."] end
  if not t or t.phase ~= "signup" then return false, L["The sign-up is not open."] end
  for _, p in ipairs(t.players) do
    if p == me() then return false, L["You are already in."] end
  end
  return Util.SendChat("1", channel) and true or false
end

function PartyRoll:Roll()
  local t = live()
  if not t or t.phase ~= "playing" then return false, L["The game is not running."] end
  if not self:MyTurn() then return false, L["It is not your turn."] end
  local fn = _G.RandomRoll
  if type(fn) ~= "function" then return false, L["The game is not running."] end
  trace("roll", t.state.ceiling)
  return (pcall(fn, 1, t.state.ceiling))
end

---------------------------------------------------------------------------
-- Readers
---------------------------------------------------------------------------
local rollPattern
local function makeRollPattern()
  local fmt = _G.RANDOM_ROLL_RESULT
  if type(fmt) ~= "string" then return "^(.+) rolls (%d+) %((%d+)%-(%d+)%)$" end
  local p = fmt:gsub("([%(%)%.%-%+%[%]%^%$%?%*])", "%%%1")
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$"
end

local function listed(list, name)
  for _, p in ipairs(list) do
    if p == name then return true end
  end
  return false
end

-- A roll that did not count but would fit a game ahead of my copy: I may have
-- missed a roll, a skip or a remove. A player who is out, or a range no game
-- of this size can have, is only a stray roll.
local function maybeBehind(state, name, why, lo, hi)
  if state.out[name] or lo ~= 1 or not whole(hi) or hi < 2 or hi > state.start then return false end
  return why == "turn" or (why == "range" and hi ~= state.ceiling)
end

-- A system line: a roll goes through the rules. None is read while I am in
-- no group.
function PartyRoll:OnSystem(text)
  local t = live()
  if not running(t) or not self:InGroup() then return end
  if Util.IsSecret(text) then return setHidden(t, true) end
  if type(text) ~= "string" then return end
  setHidden(t, false)
  rollPattern = rollPattern or makeRollPattern()
  local who, v, lo, hi = text:match(rollPattern)
  if not who then return end
  local name = Util.FullName(who)
  v, lo, hi = tonumber(v), tonumber(lo), tonumber(hi)
  if not name or not v then return end
  if t.phase ~= "playing" then
    -- a first roll from somebody signed up: the set-up may have passed me by
    if lo == 1 and hi == t.start and listed(t.players, name) then self:Ask(nil, { who = name, v = v, hi = hi }) end
    return
  end
  if not listed(t.state.order, name) then return end
  local n, why = PartyRoll.Apply(t.state, name, v, lo, hi)
  if not n then
    t.ignored = { who = name, v = v, lo = lo, hi = hi, why = why }
    trace("ignored", tag(name), v, lo, hi, why)
    fire("ignored", name, v, why)
    if maybeBehind(t.state, name, why, lo, hi) then self:Ask(nil, t.ignored) end
    return
  end
  local of = t.state.ceiling
  t.state = n
  trace("roll", tag(name), v, of)
  fire("roll", name, v, of)
  if v == 1 then
    if t.caller == me() then
      if n.over then
        say(string.format(L["%s rolled 1 and is out. %s wins the Deathroll."], name, tostring(n.winner)))
      else
        say(string.format(L["%s rolled 1 and is out. %s rolls next, from %s: /roll %s"], name,
          PartyRoll.Current(n), num(n.ceiling), tostring(n.ceiling)))
      end
    end
    fire("out", name)
    if n.over then finish(t) end
  end
end

-- A party or raid chat line: during the sign-up a "1" from a group member joins.
function PartyRoll:OnGroupChat(text, sender)
  local t = live()
  if not running(t) then return end
  if Util.IsSecret(text) or Util.IsSecret(sender) then return setHidden(t, true) end
  if type(text) ~= "string" then return end
  setHidden(t, false)
  if t.phase ~= "signup" or Util.Trim(text) ~= "1" then return end
  local name = Util.FullName(sender)
  if not validName(name) or not groupNames()[name] then return end
  for _, p in ipairs(t.players) do
    if p == name then return end
  end
  if #t.players >= PartyRoll.MAX_PLAYERS then return end
  t.players[#t.players + 1] = name
  trace("joined", tag(name))
  fire("joined", name)
end

-- C_Timer.After when the game has it; false when it could not be set.
local function after(seconds, fn)
  if not (C_Timer and C_Timer.After) then return false end
  C_Timer.After(seconds, fn)
  return true
end

-- Ask the caller where the table stands: after a reload (wipe) or after I
-- missed something (roll: the roll that did not fit, if a roll made me ask).
-- One ask at a time and at most one every ASK_GAP seconds (a later one waits
-- for its turn); a miss while an ask is out asks once more after the answer,
-- unless the answer holds that roll. Only after a reload does an ask with no
-- answer in ASK_WAIT seconds clear the table quietly (my copy may be stale
-- and the caller gone): a game that is still going for me is kept. The
-- caller never asks.
function PartyRoll:Ask(wipe, roll)
  local t = live()
  if not running(t) or t.caller == me() or not self:Channel() then return false end
  local p = self.pending
  if p and p.id == t.id then
    p.again = true
    if type(roll) == "table" then p.roll = roll else p.gap = true end
    return false
  end
  local now = GetTime()
  local wait = self.lastAsk and (self.lastAsk + self.ASK_GAP - now) or 0
  if wait > 0 then
    if not self.askLater then
      self.askLater = after(wait, function()
        self.askLater = nil
        self:Ask(wipe)
      end)
    end
    return false
  end
  local ask = { id = t.id, wipe = wipe and true or nil }
  self.pending, self.lastAsk = ask, now
  trace("ask", wipe and "reload" or "gap")
  send({ k = "q", id = t.id, c = t.caller })
  after(self.ASK_WAIT, function()
    if self.pending ~= ask then return end
    self.pending = nil
    local cur = live()
    if not running(cur) or cur.id ~= ask.id then return end
    if ask.wipe then
      store().party = nil
      trace("no answer, cleared")
      fire("clear")
    elseif ask.again then
      self:Ask()
    end
  end)
  return true
end

-- The caller's answer goes to the whole group, so one answer every
-- ANSWER_GAP seconds serves every client that asked meanwhile. slow: the
-- client asked again within ANSWER_SAME seconds; its answer waits that long
-- after the last one instead of being dropped (a client on 1.0.6 clears its
-- table when an ask goes unanswered).
function PartyRoll:Answer(id, slow)
  local t = live()
  if not t or t.id ~= id or t.caller ~= me() then return end
  local gap = slow and self.ANSWER_SAME or self.ANSWER_GAP
  local wait = self.answeredAt and (self.answeredAt + gap - GetTime()) or 0
  if wait > 0 then
    if not self.answerLater then
      self.answerLater = after(wait, function()
        self.answerLater = nil
        self:Answer(id)
      end)
    end
    return
  end
  self.answeredAt = GetTime()
  trace("answer", t.phase)
  send({ k = "a", id = id, t = snapshot(t) })
end

-- After a change in my group, and once after loading: a table whose group
-- looks gone ends if it still looks gone GROUP_WAIT seconds later (the roster
-- can lag behind); a reloaded table whose caller is here asks the caller.
function PartyRoll:CheckGroup()
  local t = live()
  if not running(t) then
    self.reloadAsk = nil
    return
  end
  if groupVerdict(t) == "gone" then
    local id = t.id
    if self.groupWait == id then return end
    self.groupWait = id
    local function confirm()
      if self.groupWait == id then self.groupWait = nil end
      local now = live()
      if not running(now) or now.id ~= id then return end
      if groupVerdict(now) == "gone" then return leave(now, self:InGroup() and "caller" or "solo") end
      self:CheckGroup()
    end
    if not after(self.GROUP_WAIT, confirm) then confirm() end
    return
  end
  if self.reloadAsk == t.id then
    self.reloadAsk = nil
    self:Ask(true)
  end
end

local function adopt(t, what)
  store().party = t
  fire(what)
end

local PHASE_EVENT = { signup = "signup", playing = "begin", ended = "end" }

-- Whether a table's kept rolls hold this roll ({ who, v, hi }).
local function holds(t, roll)
  if not (t and t.state and type(roll) == "table") then return false end
  for _, r in ipairs(t.state.rolls) do
    if r.who == roll.who and r.v == roll.v and r.of == roll.hi then return true end
  end
  return false
end

-- A caller's answer (to my ask or to somebody else's: it reaches the whole
-- group). For the table I have, it is taken only when it is not behind my
-- copy: ahead, or level when I asked. A late or doubled answer changes
-- nothing and never counts a game twice.
function PartyRoll:OnAnswer(d, sender, t, fromCaller)
  local p = self.pending
  local asked = fromCaller and p ~= nil and p.id == d.id
  if asked then self.pending = nil end
  if d.gone then
    if asked then
      store().party = nil
      trace("caller has no table, cleared")
      fire("clear")
    end
    return
  end
  local n = cleanTable(d.t)
  if n and n.id == d.id and n.caller == sender and (fromCaller or not running(t)) then
    local ahead = fromCaller and progress(n, t) or 1
    if ahead > 0 or (ahead == 0 and asked) then
      local what = PHASE_EVENT[n.phase]
      if fromCaller then
        if t.counted then n.counted = true end
        n.hidden = t.hidden
        if n.phase == t.phase then what = "sync" end
      end
      trace("adopt", n.phase, n.state and PartyRoll.Seq(n.state) or 0)
      if n.phase == "ended" and n.state and n.state.over then
        store().party = n
        count(n)
        fire("win", n.state.winner)
      else
        adopt(n, what)
      end
    else
      trace("answer", "not newer")
    end
  end
  if asked and p.again and (p.gap or not holds(live(), p.roll)) then self:Ask() end
end

function PartyRoll:OnMessage(d, sender, channel)
  if channel ~= "PARTY" and channel ~= "RAID" then return end
  if type(d) ~= "table" or type(d.k) ~= "string" or not validId(d.id) then return end
  if not validName(sender) or not groupNames()[sender] then
    trace("in", d.k, "not from my group")
    return
  end
  local t = live()
  local k = d.k
  local fromCaller = t ~= nil and t.id == d.id and t.caller == sender
  trace("in", k, fromCaller and "caller" or "other")

  if k == "o" then
    if running(t) then
      if t.id == d.id then return end
      if t.caller == sender then
        -- a caller has one table at a time: mine is over for it (I missed its end)
        trace("signup", "caller moved on")
      elseif dead(t) then
        leave(t, "caller")
      elseif t.phase == "signup" and idBefore(d.id, t.id) then
        -- two sign-ups at once: the older one (the smaller id) wins on every
        -- client; if the one that lost is mine, it is dropped without a word
        trace("signup", "lost")
      else
        -- one table at a time. Mine won: its caller sends it once more, for
        -- the clients that only know the other sign-up.
        if t.phase == "signup" and t.caller == me() and self.announceLimit(d.id) then
          trace("signup", "won")
          send({ k = "o", id = t.id, n = t.start })
        end
        return
      end
    end
    adopt({ id = d.id, phase = "signup", caller = sender, start = PartyRoll.CleanStart(d.n), players = { sender } }, "signup")
  elseif k == "s" then
    if t and t.id == d.id and t.phase ~= "signup" then return end -- I have this game already
    if running(t) and not fromCaller and t.caller ~= sender then -- (from my caller: a newer table)
      if not dead(t) then return end
      leave(t, "caller")
    end
    local state = PartyRoll.New(d.n, d.o)
    if not state or state.start ~= d.n then return end
    local players = {}
    for i, p in ipairs(state.order) do players[i] = p end
    adopt({ id = d.id, phase = "playing", caller = sender, start = state.start, players = players, state = state }, "begin")
  elseif k == "q" then
    if d.c ~= me() then return end
    local fresh = self.answerLimit(sender)
    if t and t.id == d.id and t.caller == me() then
      self:Answer(d.id, not fresh)
    elseif fresh then
      send({ k = "a", id = d.id, gone = true })
    end
  elseif k == "a" then
    self:OnAnswer(d, sender, t, fromCaller)
  elseif fromCaller and running(t) then
    if k == "e" then
      t.phase = "ended"
      fire("end")
    elseif t.phase == "signup" then
      if k == "r" and d.seq == nil and d.r == nil then
        if validName(d.p) and dropFrom(t, d.p) then fire("dropped", d.p) end
      elseif k == "k" or k == "r" then
        return self:Ask() -- a skip or remove in play: the set-up passed me by
      end
    elseif k == "k" or k == "r" then
      local mine, theirs
      if d.seq ~= nil then
        mine, theirs = PartyRoll.Seq(t.state), d.seq
      else
        mine, theirs = #t.state.rolls, d.r -- a caller on 1.0.6 or older
      end
      if theirs ~= mine then -- I missed something, or saw one too many
        trace("gap", mine, whole(theirs) and theirs or "?")
        return self:Ask()
      end
      if k == "k" then
        local who = PartyRoll.Current(t.state)
        local n = PartyRoll.SkipState(t.state)
        if n then t.state = n; fire("skip", who) end
      else
        local n = PartyRoll.RemoveState(t.state, d.p)
        if n then
          t.state = n
          fire("out", d.p)
          if n.over then finish(t) end
        end
      end
    end
  end
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------
-- After a reload: the saved table, checked. A running one that is not mine
-- asks its caller; one whose group is gone ends (see CheckGroup).
function PartyRoll:Load()
  local g = store()
  self.pending, self.reloadAsk = nil, nil
  if g.party == nil then return end
  local t = cleanTable(g.party)
  if t and type(g.party.ignored) == "table" then t.ignored = g.party.ignored end
  g.party = t
  if not running(t) then return end
  if t.caller ~= me() then self.reloadAsk = t.id end
  self:CheckGroup()
end

function PartyRoll:OnEnable()
  self.answerLimit = Util.Limiter(self.ANSWER_SAME, 1)
  self.announceLimit = Util.Limiter(30, 1)
  local look = Util.Limiter(10, 40)
  self:Load()
  HSQ.Comm:Register(self.MSG, function(d, sender, channel)
    if not look(sender) then return end
    PartyRoll:OnMessage(d, sender, channel)
  end)
  HSQ:OnWoW("CHAT_MSG_SYSTEM", function(text) PartyRoll:OnSystem(text) end)
  for _, event in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING" }) do
    HSQ:OnWoW(event, function(text, sender) PartyRoll:OnGroupChat(text, sender) end)
  end
  for _, event in ipairs({ "GROUP_ROSTER_UPDATE", "GROUP_LEFT" }) do
    HSQ:OnWoW(event, function() PartyRoll:CheckGroup() end)
  end
end
