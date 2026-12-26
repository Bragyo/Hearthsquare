-- Game Hall core: tables, invites, turns, fair dice and records for the
-- mini-games two players play against each other (free play, no stakes).
--
-- There is no server and no referee: the two addons whisper each other, and
-- every message that comes in is untrusted. So each side keeps the whole game
-- and checks every move against the rules before taking it. A move the rules
-- do not allow, a roll that is not what the dice gave, a move out of turn:
-- all are refused and nothing changes.
--
-- A table is one game between two players:
--   { id, game, host, guest, opt, status = "sealing" | "playing" | "ended",
--     seal = { host, guest (the secrets), hh, gh (their promises) },
--     state, moves = {...}, first, turn, started, last, ended, result }
--   result = { kind = "win" | "draw" | "resign" | "unfinished" | "void", winner, why, by }
-- One live table per player. It is saved for the character with its moves, so
-- a reload or a disconnect does not lose it.
--
-- Sealed dice. When a table opens each player makes a random secret and sends
-- only a promise of it (its hash). Once both promises are in, both show their
-- secret and each side checks the other's against the promise. Every roll of
-- the game (and who starts) then comes from both secrets and a counter, so
-- neither player could pick a secret after seeing the other's, and neither
-- can change a roll. A secret that does not match its promise ends the table
-- as void.
--
-- Messages (whispers, or Battle.net for Battle.net friends):
--   XI invite { id, g, n, v, h }   XA accept { id, h, v }    XD decline { id, r }
--   (v = the game's rules: both sides play by the lower of the two numbers,
--   and a message without v means rules 1, as builds before 1.0.5 send them)
--   XS my secret { id, s }         XM move { id, n, m }      XR leave { id, k }
--   XO draw { id, a }              XQ where are we { id, n } XY moves { id, f, m, o }
--
-- Getting a move across (the rule for every game here, learned 2026-12-06 on
-- the guild's first evening: "red can move, white cannot"). A move is made on
-- my side first and then whispered. If that whisper is not sent, or is lost,
-- the other player never gets a turn and the game stands still, while my own
-- board shows my move. So:
--   1. Whatever belongs to a live table goes to the other player without
--      asking the roster whether they are online (tell). The roster is only
--      as fresh as the game's last answer; a player who just accepted an
--      invite is there. Only once the game itself says "no player named ..."
--      does the addon wait until it sees or hears them again (away).
--   2. No move is taken on trust to have arrived. A few seconds after my
--      move, if nothing came back, my addon asks where the table stands
--      (Nudge), and every minute after that (HEARTBEAT). The two counts of
--      moves are compared and the missing ones are sent again.
--   3. A new game needs no code for any of this: it only has Options, Open,
--      Step and Result. It must never whisper by itself.
--   4. Every game gets the two tests in tests/games_spec.lua under "a move
--      reaches the other player whatever the roster says" and "a move that
--      got lost on the way is sent again": both players move, with a stale
--      roster and with a lost whisper.
local _, HSQ = ...
local Games = HSQ:NewModule("Games")
local Util, Hash, Settings = HSQ.Util, HSQ.Hash, HSQ.Settings
local floor = math.floor

Games.GAMES, Games.ORDER = {}, {}
Games.MAX_INVITES = 5        -- invites that may wait for me
Games.INVITE_LIFE = 120      -- seconds an invite waits for an answer
Games.STALE = 30 * 60        -- a table with no move this long may be closed as unfinished
Games.MAX_MOVES = 1000       -- no game here comes near it
Games.MAX_OPPONENTS = 200    -- opponents kept in the records
Games.KEEP_DONE = 3          -- finished tables kept (to show the result and answer "where are we")
Games.CHUNK = 200            -- moves in one "where are we" answer
Games.DRAW_GAP = 6           -- moves between two draw offers of mine
Games.HEARTBEAT = 60         -- seconds between "where are we" checks while a table is live
Games.NUDGE = 10             -- seconds after my move before I ask whether it arrived
Games.CPU = "Computer"       -- the name of the computer player (real names have two parts, so nobody has it)
Games.CPU_DELAY = 1          -- seconds before the computer takes its turn (a game can set cpuDelay)
Games.CPU_THINK = 6          -- seconds a computer that thinks over several frames may take, at most
Games.CPU_TICK = 0.01        -- seconds between two pieces of its thinking (the next frame)
Games.random = function(n) return math.random(n) end -- the computer's random choices (tests replace it)

Settings:Define({
  key = "gameInvites", category = "general", default = true,
  label = "Game invites",
  help = "Lets guildmates and friends invite you to a game in the Game Hall. Off: invites from others are declined quietly.",
})

-- A game registers itself: { id, label, Options(opts), Open(opts),
-- Step(state, seat, move, die), Result(state), deterministic, draws }.
-- For the computer player it may add Choose(state, seat, random) -> move,
-- and Think(state, seat, random) -> job when choosing takes longer than a
-- frame (see Games:CpuTurn).
function Games:Register(game)
  if type(game) ~= "table" or type(game.id) ~= "string" then return end
  if not self.GAMES[game.id] then self.ORDER[#self.ORDER + 1] = game.id end
  self.GAMES[game.id] = game
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
local function store()
  local char = HSQ.DB.char
  if type(char.games) ~= "table" then char.games = {} end
  if type(char.games.done) ~= "table" then char.games.done = {} end
  return char.games
end

local function records()
  local char = HSQ.DB.char
  if type(char.gameRecords) ~= "table" then char.gameRecords = {} end
  local r = char.gameRecords
  if type(r.games) ~= "table" then r.games = {} end
  if type(r.vs) ~= "table" then r.vs = {} end
  if type(r.cpu) ~= "table" then r.cpu = {} end
  return r
end

local function live() return store().live end

---------------------------------------------------------------------------
-- The table's record. Twice a game stood still in the real game ("red can
-- move, white cannot", then "it is not letting me move") and neither time
-- could the cause be read from the code or made to happen in the tests. So
-- the Game Hall writes down what it does at a table: clicks on the board and
-- what came of them, messages out and in (their kind only), moves taken and
-- refused. The last TRACE_KEEP lines stay in the character's saved data, on
-- this computer only, with no names in them ("me" and "opp"). A report with
-- that file shows what happened.
---------------------------------------------------------------------------
Games.TRACE_KEEP = 120

function Games.Trace(...)
  local ok = pcall(function(...)
    local parts = {}
    for i = 1, select("#", ...) do
      local v = select(i, ...)
      if Util.IsSecret(v) then v = "<hidden>" end
      parts[#parts + 1] = tostring(v)
    end
    local g = store()
    if type(g.trace) ~= "table" then g.trace = {} end
    local stamp = type(date) == "function" and date("%H:%M:%S") or tostring(Util.Now())
    g.trace[#g.trace + 1] = stamp .. " " .. table.concat(parts, " ")
    while #g.trace > Games.TRACE_KEEP do table.remove(g.trace, 1) end
  end, ...)
  return ok
end
local trace = Games.Trace

-- "me", "opp" or "?" for a name at my live table (the record holds no names).
local function whose(name)
  if name == Games.me then return "me" end
  local t = store().live
  if t and (name == t.host or name == t.guest) then return "opp" end
  return "?"
end

-- A table in a few words: status, moves made, whose turn, who is first.
local function brief(t)
  if type(t) ~= "table" then return "no table" end
  return string.format("[%s %s moves=%d turn=%s first=%s%s]", tostring(t.game), tostring(t.status),
    type(t.moves) == "table" and #t.moves or -1, whose(t.turn), whose(t.first), t.cpu and " cpu" or "")
end
Games.Brief = brief

local function fire(what, ...)
  local t = ...
  if what ~= "move" then trace("event", what, type(t) == "table" and t.status and brief(t) or "") end
  HSQ:Fire("GAMES_CHANGED", what, ...)
end

---------------------------------------------------------------------------
-- Sealed dice
---------------------------------------------------------------------------
local TWO52 = 4503599627370496 -- 2^52: whole numbers this size are exact in Lua

-- The promise a player sends for their secret. The table and the seat are
-- part of it, so one player's promise is no use as the other's.
local function promise(id, role, secret)
  return Hash.SHA256(id .. "|" .. role .. "|" .. secret)
end
Games.Promise = promise

local secretCount = 0
local function newSecret()
  secretCount = secretCount + 1
  local parts = {}
  for i = 1, 8 do parts[i] = string.format("%04x", math.random(0, 65535)) end
  parts[#parts + 1] = tostring(GetTime())
  parts[#parts + 1] = tostring(Util.Now())
  parts[#parts + 1] = tostring(Games.me)
  parts[#parts + 1] = tostring(secretCount)
  return Hash.SHA256(table.concat(parts, ":")):sub(1, 32)
end

local function newId()
  return string.format("t%x%04x", Util.Now() % 2147483647, math.random(0, 65535))
end

local function validId(id)
  return type(id) == "string" and #id >= 4 and #id <= 24 and id:match("^%w+$") ~= nil
end
local function validHash(h)
  return type(h) == "string" and #h == 64 and h:match("^%x+$") ~= nil
end
local function validSecret(s)
  return type(s) == "string" and #s >= 16 and #s <= 64 and s:match("^%x+$") ~= nil
end
local function validMove(m)
  if type(m) == "number" then return m == floor(m) and m >= 1 and m <= 1000000 end
  return type(m) == "string" and #m >= 1 and #m <= 40
end

-- Roll number `n` of a table: a whole number from 1 to `range`, the same on
-- both sides. Numbers that would make some results a hair more likely than
-- others are thrown away and the next part of the hash is used instead.
function Games.Roll(hostSecret, guestSecret, id, n, range)
  range = floor(tonumber(range) or 1)
  if range <= 1 then return 1 end
  local digest = Hash.SHA256(hostSecret .. guestSecret .. id .. ":" .. tostring(n))
  local limit = TWO52 - (TWO52 % range)
  local v = 0
  for chunk = 0, 3 do
    local hex = digest:sub(chunk * 13 + 1, chunk * 13 + 13)
    v = tonumber(hex:sub(1, 6), 16) * 268435456 + tonumber(hex:sub(7, 13), 16)
    if v < limit then break end
  end
  return (v % range) + 1
end

function Games:Die(t, n, range)
  return Games.Roll(t.seal.host, t.seal.guest, t.id, n, range)
end

---------------------------------------------------------------------------
-- Who may play, who is online, who runs Hearthsquare
---------------------------------------------------------------------------
local heard = {} -- name -> GetTime() of their last Hearthsquare message
local away = {}  -- name -> GetTime() the game said "no player named ..." about the player at my table

local function note(name)
  if type(name) == "string" then heard[name] = GetTime(); away[name] = nil end
end

-- Tell the Game Hall that this player's Hearthsquare was just heard from.
function Games:Heard(name)
  if type(name) == "string" and name ~= self.me then note(name) end
end

-- A guild member or one of my friends (never me).
function Games:Known(name)
  if type(name) ~= "string" or name == "" or name == self.me then return false end
  if HSQ.Members:Get(name) then return true end
  return HSQ.Friends ~= nil and HSQ.Friends:IsFriend(name) or false
end

function Games:Online(name)
  if type(name) ~= "string" then return false end
  if name == Games.CPU then return true end
  local m = HSQ.Members:Get(name)
  if m and m.online then return true end
  local h = heard[name]
  if h and GetTime() - h < 30 then return true end
  local Friends = HSQ.Friends
  if Friends then
    for _, f in ipairs(Friends:CharacterOnline()) do if f.name == name then return true end end
    for _, f in ipairs(Friends:BattleNetOnline()) do if f.name == name then return true end end
  end
  return false
end

-- May a message of my live table be sent to this player? Yes, unless the
-- game itself said they are not playing and nothing has shown them since.
-- (Not the same as Online: that is a guess from the roster and the friends
-- list, good enough to offer an invite, not good enough to hold a move back.)
function Games:Reachable(name)
  if type(name) ~= "string" then return false end
  return not away[name] or self:Online(name)
end

-- Has this player's Hearthsquare been seen? (This session, as a friend, or by a copy they shared.)
function Games:Runs(name)
  if heard[name] then return true end
  if HSQ.Friends and HSQ.Friends:Runs(name) then return true end
  local Gear = HSQ.Gear
  if Gear and Gear.Get then
    local ok, g = pcall(Gear.Get, Gear, name)
    if ok and type(g) == "table" and g.via == nil then return true end
  end
  return false
end

-- Everyone I could invite right now: online guildmates and friends.
-- Each: { name, class, level, zone, guild, friend, runs }; those seen with
-- Hearthsquare come first.
function Games:Players()
  local out, seen = {}, {}
  local Privacy = HSQ.Privacy
  for name, m in pairs(HSQ.Members.byName) do
    if m.online and not m.mobile and name ~= self.me then
      local row = { name = name, class = m.class, level = m.level, guild = true, runs = self:Runs(name) }
      if type(m.zone) == "string" and not Util.IsSecret(m.zone) and not (Privacy and Privacy:Asked(name, "activity")) then
        row.zone = m.zone
      end
      out[#out + 1], seen[name] = row, true
    end
  end
  local Friends = HSQ.Friends
  local ok, list = false, nil
  if Friends and Friends.All then ok, list = pcall(Friends.All, Friends) end
  if ok and type(list) == "table" then
    for _, f in ipairs(list) do
      if type(f) == "table" and type(f.name) == "string" and f.online and not seen[f.name] and f.name ~= self.me then
        seen[f.name] = true
        out[#out + 1] = { name = f.name, class = f.class, level = f.level, zone = f.area, friend = true,
          runs = (f.addon and true) or self:Runs(f.name) }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.runs ~= b.runs then return a.runs end
    return a.name < b.name
  end)
  return out
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
local function send(name, msgType, data)
  if name == Games.CPU then return false end -- the computer is not on the network
  local Comm = HSQ.Comm
  local sent
  if not HSQ.Members:Get(name) and Comm.bnIds[name] then
    sent = Comm:SendBN(msgType, data, Comm.bnIds[name])
  else
    sent = Comm:Send(msgType, data, "WHISPER", name)
  end
  trace("out", msgType, type(data) == "table" and data.n or "", sent and "sent" or "NOT SENT")
  return sent
end

-- Only to somebody who is online: a whisper to an offline player makes the
-- game print "no player named ..." in chat. For invites and their answers,
-- where nothing is lost when the message is not sent.
local function reach(name, msgType, data)
  if not Games:Online(name) then return false end
  return send(name, msgType, data)
end

-- To the other player at my live table: sent unless the game said they are
-- gone (see "Getting a move across" at the top of this file).
local function tell(name, msgType, data)
  if not Games:Reachable(name) then
    trace("out", msgType, "held back: the game said the other player is gone")
    return false
  end
  return send(name, msgType, data)
end

---------------------------------------------------------------------------
-- Tables
---------------------------------------------------------------------------
function Games:Table() return live() end

-- The table that ended last (to show its result), or nil.
function Games:Last() return store().done[1] end

function Games:Opponent(t)
  t = t or live()
  if not t then return nil end
  return t.host == self.me and t.guest or t.host
end

-- Seat 1 moves first. Which seat does this player have?
function Games:Seat(t, name)
  return (name or self.me) == t.first and 1 or 2
end

local function nameOf(t, seat)
  if seat == 1 then return t.first end
  return t.first == t.host and t.guest or t.host
end
function Games:SeatName(t, seat) return nameOf(t, seat) end

function Games:MyTurn()
  local t = live()
  return t ~= nil and t.status == "playing" and t.turn == self.me
end

-- Both secrets are known: decide who starts and set the game up.
local function open(t)
  local game = Games.GAMES[t.game]
  t.opt = game.Options(t.opt)
  t.first = Games.Roll(t.seal.host, t.seal.guest, t.id, 0, 2) == 1 and t.host or t.guest
  t.state = game.Open(t.opt)
  t.moves = {}
  t.status = "playing"
  t.turn = nameOf(t, t.state.turn)
end

-- One move by `who`, checked by the game's rules. Returns true (and the
-- result, when the move ended the game), or false and why not.
local function step(t, who, m)
  local game = Games.GAMES[t.game]
  if not game or t.status ~= "playing" then return false, "state" end
  local n = #t.moves + 1
  if n > Games.MAX_MOVES then return false, "long" end
  local seal, id = t.seal, t.id
  local state, kept = game.Step(t.state, Games:Seat(t, who), m, function(range)
    return Games.Roll(seal.host, seal.guest, id, n, range)
  end)
  if not state then return false, kept end
  t.state, t.moves[n] = state, kept
  local over, winner, why = game.Result(state)
  if over then
    return true, { kind = winner and "win" or "draw", winner = winner and nameOf(t, winner) or nil, why = why }
  end
  t.turn = nameOf(t, state.turn)
  return true
end

local function shape(row)
  row = type(row) == "table" and row or {}
  local w, l, d, u = tonumber(row.w) or 0, tonumber(row.l) or 0, tonumber(row.d) or 0, tonumber(row.u) or 0
  return { w = w, l = l, d = d, u = u, n = w + l + d + u, t = tonumber(row.t) }
end

-- "w", "l", "d" or "u" for me, or nil when the table does not count (void).
local function outcome(t)
  local r = t.result
  if type(r) ~= "table" then return nil end
  if r.kind == "win" or r.kind == "resign" then return r.winner == Games.me and "w" or "l" end
  if r.kind == "draw" then return "d" end
  if r.kind == "unfinished" then return "u" end
  return nil
end
Games.Outcome = outcome

local function record(t)
  local key = outcome(t)
  if not key then return end
  local r = records()
  if t.cpu then
    -- against the computer: kept apart, never in the guild's or an opponent's record
    local c = r.cpu[t.game]
    if type(c) ~= "table" then c = {}; r.cpu[t.game] = c end
    c[key] = (tonumber(c[key]) or 0) + 1
    return
  end
  local opp = Games:Opponent(t)
  local g = r.games[t.game]
  if type(g) ~= "table" then g = {}; r.games[t.game] = g end
  g[key] = (tonumber(g[key]) or 0) + 1
  local v = r.vs[opp]
  if type(v) ~= "table" then
    -- room for a new opponent: the one not played for the longest goes
    local count, oldest, oldestT = 0, nil, math.huge
    for name, row in pairs(r.vs) do
      count = count + 1
      local rt = type(row) == "table" and tonumber(row.t) or 0
      if rt < oldestT then oldest, oldestT = name, rt end
    end
    if count >= Games.MAX_OPPONENTS and oldest then r.vs[oldest] = nil end
    v = {}
    r.vs[opp] = v
  end
  v[key] = (tonumber(v[key]) or 0) + 1
  v.t = Util.Now()
end

local function finish(t, result)
  local g = store()
  t.status, t.result, t.ended, t.turn, t.draw = "ended", result, Util.Now(), nil, nil
  if g.live == t then g.live = nil end
  table.insert(g.done, 1, t)
  for i = #g.done, Games.KEEP_DONE + 1, -1 do g.done[i] = nil end
  record(t)
  fire("end", t)
end

-- A table that never got going is simply taken away (no result, no record).
local function drop(t, why)
  local g = store()
  if g.live == t then g.live = nil end
  fire("gone", t, why)
end

-- step, then whatever follows from it. Returns true, or false and why not.
local function advance(t, who, m)
  local ok, res = step(t, who, m)
  if not ok then return false, res end
  t.last = Util.Now()
  -- an offer of a draw stands until the other player answers or moves
  if t.draw and t.draw ~= who then t.draw = nil end
  if res then finish(t, res) else fire("move", t, who); if t.cpu then Games:CpuTurn(t) end end
  return true
end

-- The two copies of the game no longer match and cannot be put right.
local function broken(t, opp)
  trace("the two boards no longer match", brief(t))
  tell(opp, "XR", { id = t.id, k = "broken" })
  finish(t, { kind = "unfinished", why = "broken" })
end

-- The other player says the table is over (they left it, or it ended while I
-- was away). Only what cannot be to my cost is taken at their word.
local function closeBy(t, sender, kind, winner, why)
  if t.status == "sealing" and kind ~= "void" then return drop(t, "left") end
  if kind == "resign" then
    if winner == nil or winner == Games.me then
      finish(t, { kind = "resign", winner = Games.me, by = sender })
    else
      finish(t, { kind = "unfinished", why = "broken" }) -- they say I resigned; I did not
    end
  elseif kind == "void" then
    finish(t, { kind = "void", by = Games.me })
  elseif kind == "draw" and why == "agreed" and t.draw == Games.me then
    finish(t, { kind = "draw", why = "agreed" })
  elseif kind == "unfinished" and why ~= "broken" then
    finish(t, { kind = "unfinished", why = "time" })
  elseif kind == "gone" then
    finish(t, { kind = "unfinished", why = "gone" })
  else
    finish(t, { kind = "unfinished", why = "broken" })
  end
end

---------------------------------------------------------------------------
-- Invites
---------------------------------------------------------------------------
local invites = {} -- waiting for me, oldest first: { id, from, game, opt, h, t }
local out          -- the one I sent: { id, to, game, opt, secret, hash, t }

local function pruneInvites()
  local now, changed = Util.Now(), false
  for i = #invites, 1, -1 do
    if now - invites[i].t >= Games.INVITE_LIFE then table.remove(invites, i); changed = true end
  end
  return changed
end

function Games:Invites()
  pruneInvites()
  local list = {}
  for i, inv in ipairs(invites) do list[i] = inv end
  return list
end

function Games:Outgoing() return out end

-- Invite a guildmate or friend. Returns true, or false and why not:
-- "game", "off", "busy", "waiting", "stranger", "offline".
function Games:Invite(name, gameId, opts)
  local game = self.GAMES[gameId]
  if not game then return false, "game" end
  if not HSQ.Comm.enabled then return false, "off" end
  if live() then return false, "busy" end
  if out then return false, "waiting" end
  if not self:Known(name) then return false, "stranger" end
  if not self:Online(name) then return false, "offline" end
  local id, secret = newId(), newSecret()
  local inv = { id = id, to = name, game = game.id, opt = game.Options(opts), secret = secret,
    hash = promise(id, "h", secret), t = Util.Now() }
  out = inv
  send(name, "XI", { id = id, g = game.id, n = inv.opt.n, v = inv.opt.v, h = inv.hash })
  C_Timer.After(self.INVITE_LIFE, function()
    if out ~= inv then return end
    out = nil
    fire("noanswer", inv)
  end)
  fire("invited", inv)
  return true
end

function Games:CancelInvite()
  if not out then return false end
  local inv = out
  out = nil
  reach(inv.to, "XD", { id = inv.id, r = "cancel" })
  fire("cancelled", inv)
  return true
end

-- Play against the computer: no invite, no message, nothing in the guild's
-- records. Both secrets are made here; the computer's rolls come from them
-- the same way a real opponent's would. Returns true, or false and why not:
-- "game", "busy", "waiting".
-- opts.level: "easy", "normal" or "hard" for the games whose computer thinks (game.levels).
Games.LEVELS = { easy = true, normal = true, hard = true }
function Games:PlayComputer(gameId, opts)
  local game = self.GAMES[gameId]
  if not game then return false, "game" end
  if live() then return false, "busy" end
  if out then return false, "waiting" end
  local id, mine, theirs = newId(), newSecret(), newSecret()
  local now = Util.Now()
  local t = { id = id, game = game.id, host = self.me, guest = Games.CPU, cpu = true, opt = game.Options(opts),
    level = Games.LEVELS[type(opts) == "table" and opts.level] and opts.level or nil,
    status = "sealing", seal = { host = mine, guest = theirs, hh = promise(id, "h", mine), gh = promise(id, "g", theirs) },
    moves = {}, started = now, last = now }
  store().live = t
  open(t)
  fire("start", t)
  self:CpuTurn(t)
  return true
end

-- The computer's turn comes after a short pause, so it feels like a turn.
--
-- A game whose computer needs longer than one frame for its move (Chess looks
-- several moves ahead) gives Think(state, seat, random) beside Choose. Think
-- returns a job; job:Work(hurry) does a little of the thinking and returns the
-- move once it has one, or nil for "still thinking". The core calls it once a
-- frame, so the game never stutters; not in a fight (the frames there belong
-- to the fight). After CPU_THINK seconds it calls Work(true): the job must
-- then answer at once with the best move it has. A job that fails, or a move
-- the rules refuse, falls back to Choose.
local pendingCpu = {}
local function thinkTurn(t, game)
  local seat, n = Games:Seat(t, Games.CPU), #t.moves
  local made, job = pcall(game.Think, t.state, seat, function(k) return Games.random(k) end, t.level)
  if not made or type(job) ~= "table" or type(job.Work) ~= "function" then
    pendingCpu[t] = nil
    return Games:CpuPlay()
  end
  local left, at = Games.CPU_THINK, GetTime()
  local function tick()
    -- the table went away or moved on (a resign, a reload): the job is dropped
    if live() ~= t or t.status ~= "playing" or t.turn ~= Games.CPU or #t.moves ~= n then
      pendingCpu[t] = nil
      return
    end
    local now = GetTime()
    if _G.InCombatLockdown and _G.InCombatLockdown() then
      at = now + 1 -- (the time in a fight does not count)
      return C_Timer.After(1, tick)
    end
    left, at = left - math.max(0, now - at), now
    local ok, m = pcall(job.Work, job, left <= 0)
    if ok and m == nil and left > 0 then return C_Timer.After(Games.CPU_TICK, tick) end
    pendingCpu[t] = nil
    if not ok or m == nil or not advance(t, Games.CPU, m) then
      trace("the computer's thinking failed:", ok and "no move" or tostring(m))
      Games:CpuPlay()
    end
  end
  tick()
end

function Games:CpuTurn(t)
  if not t or not t.cpu or t.status ~= "playing" or t.turn ~= Games.CPU or pendingCpu[t] then return end
  pendingCpu[t] = true
  local game = self.GAMES[t.game]
  C_Timer.After((game and game.cpuDelay) or self.CPU_DELAY, function()
    if live() ~= t then pendingCpu[t] = nil; return end
    if game and type(game.Think) == "function" then return thinkTurn(t, game) end
    pendingCpu[t] = nil
    Games:CpuPlay()
  end)
end

-- Is the computer working on its move at this table right now?
function Games:Thinking(t)
  t = t or live()
  return t ~= nil and pendingCpu[t] == true and t.turn == Games.CPU
end

-- The computer moves now (when it is its turn). Returns true, or false and why not.
function Games:CpuPlay()
  local t = live()
  if not t or not t.cpu or t.status ~= "playing" or t.turn ~= Games.CPU then return false, "state" end
  local game = self.GAMES[t.game]
  local m
  if game.Choose then
    m = game.Choose(t.state, self:Seat(t, Games.CPU), function(n) return self.random(n) end, t.level)
    if m == nil then return false, "none" end
  end
  return advance(t, Games.CPU, m)
end

local function findInvite(id)
  pruneInvites()
  for i, inv in ipairs(invites) do
    if inv.id == id then return inv, i end
  end
end

-- Accept an invite: the table opens and the dice are sealed.
function Games:Accept(id)
  local inv, idx = findInvite(id)
  if not inv then return false, "gone" end
  if live() then return false, "busy" end
  if not self.GAMES[inv.game] then return false, "game" end
  if out then self:CancelInvite() end
  table.remove(invites, idx)
  local secret = newSecret()
  local now = Util.Now()
  local t = { id = inv.id, game = inv.game, host = inv.from, guest = self.me, opt = inv.opt, status = "sealing",
    seal = { guest = secret, hh = inv.h, gh = promise(inv.id, "g", secret) }, moves = {}, started = now, last = now }
  store().live = t
  send(inv.from, "XA", { id = t.id, h = t.seal.gh, v = t.opt and t.opt.v })
  -- the host's promise came with the invite, so mine may be shown at once
  send(inv.from, "XS", { id = t.id, s = secret })
  -- one game at a time: everyone else who asked hears so
  for i = #invites, 1, -1 do
    local other = table.remove(invites, i)
    reach(other.from, "XD", { id = other.id, r = "busy" })
  end
  fire("accept", t)
  return true
end

function Games:Decline(id)
  local inv, idx = findInvite(id)
  if not inv then return false end
  table.remove(invites, idx)
  reach(inv.from, "XD", { id = inv.id, r = "no" })
  fire("declined", inv)
  return true
end

---------------------------------------------------------------------------
-- Playing
---------------------------------------------------------------------------
-- Make my move. `m` is what the game's Step takes (nothing for a dice roll).
function Games:Move(m)
  local t = live()
  if not t or t.status ~= "playing" then trace("my move", m, "refused: state", brief(t)); return false, "state" end
  if t.turn ~= self.me then trace("my move", m, "refused: not my turn", brief(t)); return false, "turn" end
  local n = #t.moves + 1
  local opp = self:Opponent(t)
  local ok, why = advance(t, self.me, m)
  if not ok then trace("my move", m, "refused:", why, brief(t)); return false, why end
  trace("my move", m, "made as number", n, brief(t))
  -- if they are gone the table waits: they get the move when they ask where we are
  tell(opp, "XM", { id = t.id, n = n, m = t.moves[n] })
  if live() == t then self:Nudge(t, n) end
  return true
end

-- My move number n was whispered. Nothing says that it arrived, so a little
-- later, if the table has not moved on and the other player has not been
-- heard from since, ask where we are: their addon then fetches what it lacks.
function Games:Nudge(t, n)
  if t.cpu or not (C_Timer and C_Timer.After) then return end
  local at = GetTime()
  C_Timer.After(self.NUDGE, function()
    if live() ~= t or t.status ~= "playing" or #t.moves ~= n then return end
    local h = heard[Games:Opponent(t)]
    if h and h >= at then return end
    Games:Resync()
  end)
end

function Games:Resign()
  local t = live()
  if not t then return false end
  local opp = self:Opponent(t)
  if t.status == "sealing" then
    tell(opp, "XR", { id = t.id, k = "gone" })
    drop(t, "mine")
    return true
  end
  tell(opp, "XR", { id = t.id, k = "resign" })
  finish(t, { kind = "resign", winner = opp, by = self.me })
  return true
end

-- Seconds until the table may be closed as unfinished (0 = now), or nil when there is no game.
function Games:CloseWait()
  local t = live()
  if not t or t.status ~= "playing" then return nil end
  return math.max(0, self.STALE - (Util.Now() - (t.last or 0)))
end

function Games:CanClose() return self:CloseWait() == 0 end

-- Nobody has moved for half an hour: close the table with no winner.
function Games:CloseUnfinished()
  if not self:CanClose() then return false end
  local t = live()
  tell(self:Opponent(t), "XR", { id = t.id, k = "unfinished" })
  finish(t, { kind = "unfinished", why = "time" })
  return true
end

function Games:CanOfferDraw()
  local t = live()
  if not t or t.cpu or t.status ~= "playing" or not self.GAMES[t.game].draws or t.draw then return false end
  return not (t.drawAt and #t.moves - t.drawAt < self.DRAW_GAP)
end

function Games:OfferDraw()
  local t = live()
  if not t or t.cpu or t.status ~= "playing" or not self.GAMES[t.game].draws then return false, "state" end
  local opp = self:Opponent(t)
  if t.draw == opp then return self:AnswerDraw(true) end
  if t.draw == self.me then return false, "waiting" end
  if t.drawAt and #t.moves - t.drawAt < self.DRAW_GAP then return false, "soon" end
  if not self:Reachable(opp) then return false, "offline" end
  t.draw, t.drawAt = self.me, #t.moves
  send(opp, "XO", { id = t.id, a = "offer" })
  fire("draw", t)
  return true
end

function Games:AnswerDraw(yes)
  local t = live()
  if not t or t.status ~= "playing" then return false end
  local opp = self:Opponent(t)
  if t.draw ~= opp then return false end
  if yes then
    tell(opp, "XO", { id = t.id, a = "yes" })
    finish(t, { kind = "draw", why = "agreed" })
  else
    t.draw = nil
    tell(opp, "XO", { id = t.id, a = "no" })
    fire("drawno", t)
  end
  return true
end

-- Ask the other player where we are (after a login, a reload, or a quiet minute).
function Games:Resync()
  local t = live()
  if not t or t.cpu then return false end
  local opp = self:Opponent(t)
  if not self:Reachable(opp) then return false end
  return send(opp, "XQ", { id = t.id, n = #t.moves, z = t.status == "sealing" or nil }) and true or false
end

---------------------------------------------------------------------------
-- Records (kept on this computer only)
---------------------------------------------------------------------------
-- { w, l, d, u, n } for one game, or for every game together.
function Games:Record(game)
  local r = records()
  if game then return shape(r.games[game]) end
  local sum = { w = 0, l = 0, d = 0, u = 0 }
  for _, row in pairs(r.games) do
    local s = shape(row)
    sum.w, sum.l, sum.d, sum.u = sum.w + s.w, sum.l + s.l, sum.d + s.d, sum.u + s.u
  end
  return shape(sum)
end

-- { w, l, d, u, n } against the computer, for one game or for every game.
function Games:ComputerRecord(game)
  local r = records()
  if game then return shape(r.cpu[game]) end
  local sum = { w = 0, l = 0, d = 0, u = 0 }
  for _, row in pairs(r.cpu) do
    local s = shape(row)
    sum.w, sum.l, sum.d, sum.u = sum.w + s.w, sum.l + s.l, sum.d + s.d, sum.u + s.u
  end
  return shape(sum)
end

-- { w, l, d, u, n, t } against one player.
function Games:Against(name)
  return shape(records().vs[name])
end

-- Everyone I have played, most recent first: { name, w, l, d, u, n, t }.
function Games:Opponents()
  local list = {}
  for name, row in pairs(records().vs) do
    if type(name) == "string" then
      local s = shape(row)
      s.name = name
      list[#list + 1] = s
    end
  end
  table.sort(list, function(a, b)
    if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) > (b.t or 0) end
    return a.name < b.name
  end)
  return list
end

---------------------------------------------------------------------------
-- After a login or reload: the saved table is checked and played again from
-- its moves, so a save somebody changed by hand cannot bend the game.
---------------------------------------------------------------------------
local function sound(t)
  local me = Games.me
  if type(t) ~= "table" or not validId(t.id) or not Games.GAMES[t.game] then return false end
  if type(t.host) ~= "string" or type(t.guest) ~= "string" or t.host == t.guest then return false end
  if t.host ~= me and t.guest ~= me then return false end
  if t.status ~= "sealing" and t.status ~= "playing" then return false end
  if type(t.seal) ~= "table" or type(t.moves) ~= "table" or #t.moves > Games.MAX_MOVES then return false end
  local mine = t.host == me and t.seal.host or t.seal.guest
  if t.cpu and t.guest ~= Games.CPU then return false end
  if not validSecret(mine) then return false end
  if t.status == "playing" and not (validSecret(t.seal.host) and validSecret(t.seal.guest)) then return false end
  if type(t.last) ~= "number" then t.last = Util.Now() end
  return true
end

local function rebuild(t)
  if t.status ~= "playing" then return true end
  local moves = t.moves
  open(t)
  for i = 1, #moves do
    if not validMove(moves[i]) then return false end
    local ok, res = step(t, t.turn, moves[i])
    if not ok or res then return false end
  end
  return true
end

function Games:Load()
  local g = store()
  for i = #g.done, 1, -1 do
    local d = g.done[i]
    if type(d) ~= "table" or not validId(d.id) or type(d.result) ~= "table" or type(d.moves) ~= "table" then
      table.remove(g.done, i)
    end
  end
  for i = #g.done, self.KEEP_DONE + 1, -1 do g.done[i] = nil end
  if g.live == nil then return end
  local ok = sound(g.live)
  if ok then
    local built, good = pcall(rebuild, g.live)
    ok = built and good
  end
  if not ok then g.live = nil end
end

---------------------------------------------------------------------------
-- Messages
---------------------------------------------------------------------------
function Games:OnInitialize()
  self.me = HSQ.Members.me or Util.UnitName("player")
end

function Games:OnEnable()
  local Comm = HSQ.Comm
  self.me = HSQ.Members.me or self.me
  self:Load()
  if live() and live().cpu then self:CpuTurn(live()) end

  local lookLimit = Util.Limiter(10, 60)   -- game messages looked at, per sender
  local answerLimit = Util.Limiter(10, 6)  -- answers sent, per sender
  local inviteLimit = Util.Limiter(30, 3)  -- invites looked at, per sender
  local drawLimit = Util.Limiter(20, 1)    -- draw offers shown, per sender
  local askLimit = Util.Limiter(5, 1)      -- my own "where are we", per table

  -- Every game message is a whisper (or Battle.net) with a table id.
  local function pre(d, sender, channel)
    if channel ~= "WHISPER" and channel ~= "BN" then return false end
    if type(d) ~= "table" or not validId(d.id) then return false end
    return lookLimit(sender)
  end

  -- My live table, when this message is about it and from the other player.
  -- kind = the message's name, for the table's record.
  local function mine(d, sender, kind)
    local t = live()
    if t and not t.cpu and t.id == d.id and Games:Opponent(t) == sender then
      if kind then trace("in", kind, d.n or d.f or d.k or d.a or "", brief(t)) end
      return t
    end
    if kind then
      trace("in", kind, "not for my table:", t == nil and "no table" or (t.id ~= d.id and "another table's number" or "not from the other player"))
    end
  end

  local function ask(t)
    if not askLimit(t.id) then return end
    tell(Games:Opponent(t), "XQ", { id = t.id, n = #t.moves, z = t.status == "sealing" or nil })
  end

  local function sendMoves(t, to, from)
    local list = {}
    local last = math.min(#t.moves, from + Games.CHUNK - 1)
    for i = from, last do list[#list + 1] = t.moves[i] end
    local data = { id = t.id, f = from, m = list }
    if last < #t.moves then
      data.more = true
    elseif t.status == "ended" and type(t.result) == "table" then
      data.o = { k = t.result.kind, w = t.result.winner, y = t.result.why }
    end
    send(to, "XY", data)
  end

  -- Invite. Strangers get no answer at all.
  Comm:Register("XI", function(d, sender, channel)
    if not pre(d, sender, channel) or not Games:Known(sender) then return end
    local game = Games.GAMES[d.g]
    if not game or not validHash(d.h) or not inviteLimit(sender) then return end
    note(sender)
    local function no(reason)
      if answerLimit(sender) then send(sender, "XD", { id = d.id, r = reason }) end
    end
    if not Settings:Get("gameInvites") then return no("off") end
    if live() then return no("busy") end
    pruneInvites()
    -- one invite per player: a newer one takes the place of their last
    for i = #invites, 1, -1 do
      if invites[i].from == sender then table.remove(invites, i) end
    end
    if #invites >= Games.MAX_INVITES then return no("busy") end
    local inv = { id = d.id, from = sender, game = game.id, opt = game.Options({ n = d.n, v = tonumber(d.v) or 1 }), h = d.h,
      t = Util.Now() }
    invites[#invites + 1] = inv
    C_Timer.After(Games.INVITE_LIFE + 1, function()
      if pruneInvites() then fire("expired") end
    end)
    fire("invite", inv)
  end)

  -- Accept: the guest's promise. The table opens and I show my secret.
  Comm:Register("XA", function(d, sender, channel)
    if not pre(d, sender, channel) then return end
    local t = mine(d, sender, "XA")
    if t then
      -- said again (they asked where we are): show my secret again
      if t.status == "sealing" and t.host == Games.me and answerLimit(sender) then
        send(sender, "XS", { id = t.id, s = t.seal.host })
      end
      return
    end
    if not out or out.id ~= d.id or out.to ~= sender or not validHash(d.h) or live() then
      if Games:Known(sender) and answerLimit(sender) then send(sender, "XR", { id = d.id, k = "gone" }) end
      return
    end
    note(sender)
    local inv = out
    out = nil
    local now = Util.Now()
    -- the guest plays by rules no newer than its own build knows (no v: rules 1)
    if type(inv.opt) == "table" and inv.opt.v then
      inv.opt.v = math.min(inv.opt.v, tonumber(d.v) or 1)
    end
    t = { id = inv.id, game = inv.game, host = Games.me, guest = sender, opt = inv.opt, status = "sealing",
      seal = { host = inv.secret, hh = inv.hash, gh = d.h }, moves = {}, started = now, last = now }
    store().live = t
    send(sender, "XS", { id = t.id, s = inv.secret })
    fire("accept", t)
  end)

  -- A secret. It must be the one promised, and is only ever taken once.
  Comm:Register("XS", function(d, sender, channel)
    if not pre(d, sender, channel) then return end
    local t = mine(d, sender, "XS")
    if not t or t.status ~= "sealing" then return end
    local host = sender == t.host
    local key, promised = host and "host" or "guest", host and t.seal.hh or t.seal.gh
    if t.seal[key] or not promised then return end
    if not validSecret(d.s) or promise(t.id, host and "h" or "g", d.s) ~= promised then
      send(sender, "XR", { id = t.id, k = "void" })
      finish(t, { kind = "void", by = sender })
      return
    end
    note(sender)
    t.seal[key] = d.s
    if t.seal.host and t.seal.guest then
      open(t)
      t.started = Util.Now()
      t.last = t.started
      fire("start", t)
    end
  end)

  -- A move. Checked by the rules (and the sealed dice) before it counts.
  Comm:Register("XM", function(d, sender, channel)
    if not pre(d, sender, channel) then return end
    local t = mine(d, sender, "XM")
    if not t or t.status ~= "playing" then return end
    local n, m = d.n, d.m
    if type(n) ~= "number" or n ~= floor(n) or n < 1 or n > Games.MAX_MOVES or not validMove(m) then return end
    note(sender)
    local have = #t.moves
    if n > have + 1 then trace("their move", n, "is ahead of my", have, ": asking"); return ask(t) end -- I missed a move
    if n <= have and t.moves[n] == m then return end        -- I have this one already
    if n == have + 1 and t.turn == sender then
      local ok, why = advance(t, sender, m)
      if ok then trace("their move", m, "taken as number", n, brief(t)); return end
      trace("their move", m, "refused by the rules:", why, brief(t))
    else
      trace("their move", m, "number", n, "refused: I have", have, "and the turn is", whose(t.turn))
    end
    -- out of turn, not what the dice gave, against the rules, or not what was
    -- played before: refused, and nothing changes
    t.refused = (t.refused or 0) + 1
    fire("refused", t)
    -- an honest addon that fell behind sees what was really played
    if n <= have and answerLimit(sender) then sendMoves(t, sender, n) end
  end)

  -- "Where are we": the other player's count of moves.
  Comm:Register("XQ", function(d, sender, channel)
    if not pre(d, sender, channel) or not answerLimit(sender) then return end
    local n = type(d.n) == "number" and floor(Util.Clamp(d.n, 0, Games.MAX_MOVES)) or 0
    local t = mine(d, sender, "XQ")
    if t then
      note(sender)
      if t.status == "sealing" or d.z then
        -- the opening again: my promise (as the guest), and my secret once both promises are in
        if t.guest == Games.me then send(sender, "XA", { id = t.id, h = t.seal.gh, v = t.opt and t.opt.v }) end
        if t.seal.hh and t.seal.gh then
          send(sender, "XS", { id = t.id, s = t.host == Games.me and t.seal.host or t.seal.guest })
        end
        if t.status == "sealing" then return end
      end
      if n < #t.moves then sendMoves(t, sender, n + 1)
      elseif n > #t.moves then ask(t) end
      return
    end
    for _, old in ipairs(store().done) do
      if old.id == d.id and (old.host == sender or old.guest == sender) then
        return sendMoves(old, sender, math.min(n, #old.moves) + 1)
      end
    end
    if Games:Known(sender) then send(sender, "XR", { id = d.id, k = "gone" }) end
  end)

  -- The answer: moves I am missing, each checked like any other move.
  Comm:Register("XY", function(d, sender, channel)
    if not pre(d, sender, channel) then return end
    local t = mine(d, sender, "XY")
    if not t or type(d.m) ~= "table" or type(d.f) ~= "number" then return end
    note(sender)
    if t.status ~= "playing" then
      -- still sealing here, over there: the table never got going
      if type(d.o) == "table" then closeBy(t, sender, d.o.k, d.o.w, d.o.y) end
      return
    end
    local game = Games.GAMES[t.game]
    local from = floor(d.f)
    for i = 1, math.min(#d.m, Games.CHUNK) do
      local idx, m = from + i - 1, d.m[i]
      if not validMove(m) or idx < 1 then return end
      if idx <= #t.moves then
        if t.moves[idx] ~= m then return broken(t, sender) end
      elseif idx == #t.moves + 1 then
        local who = t.turn
        -- A move of my own that only they remember (my save is older than the
        -- game): taken when the dice fix it, never when it was a choice.
        if who ~= sender and not game.deterministic then return broken(t, sender) end
        if not advance(t, who, m) then
          t.refused = (t.refused or 0) + 1
          fire("refused", t)
          return
        end
        if t.status ~= "playing" then return end -- that move ended the game
      else
        break
      end
    end
    if d.more then return ask(t) end
    if type(d.o) == "table" then closeBy(t, sender, d.o.k, d.o.w, d.o.y) end
  end)

  -- The other player leaves the table: resigned, closed it, or cannot go on.
  Comm:Register("XR", function(d, sender, channel)
    if not pre(d, sender, channel) then return end
    local t = mine(d, sender, "XR")
    if not t then return end
    local k = d.k
    if k == "resign" then closeBy(t, sender, "resign", Games.me)
    elseif k == "void" then closeBy(t, sender, "void")
    elseif k == "unfinished" then closeBy(t, sender, "unfinished")
    elseif k == "gone" then closeBy(t, sender, "gone")
    else closeBy(t, sender, "broken") end
  end)

  -- An invite turned down (mine), or taken back (theirs).
  Comm:Register("XD", function(d, sender, channel)
    if not pre(d, sender, channel) then return end
    if out and out.id == d.id and out.to == sender then
      local inv = out
      out = nil
      inv.reason = (d.r == "busy" or d.r == "off") and d.r or "no"
      fire("refusal", inv)
      return
    end
    for i, inv in ipairs(invites) do
      if inv.id == d.id and inv.from == sender then
        table.remove(invites, i)
        fire("withdrawn", inv)
        return
      end
    end
  end)

  -- A draw: offered, agreed or turned down.
  Comm:Register("XO", function(d, sender, channel)
    if not pre(d, sender, channel) then return end
    local t = mine(d, sender, "XO")
    if not t or t.status ~= "playing" or not Games.GAMES[t.game].draws then return end
    if d.a == "offer" then
      if t.draw == Games.me then
        -- we both asked
        send(sender, "XO", { id = t.id, a = "yes" })
        finish(t, { kind = "draw", why = "agreed" })
      elseif drawLimit(sender) then
        t.draw = sender
        fire("draw", t)
      end
    elseif d.a == "yes" then
      if t.draw == Games.me then finish(t, { kind = "draw", why = "agreed" }) end
    elseif d.a == "no" then
      if t.draw == Games.me then
        t.draw = nil
        fire("drawno", t)
      end
    end
  end)

  -- Guildmates whose Hearthsquare says anything at all run Hearthsquare.
  HSQ:OnWoW("CHAT_MSG_ADDON", function(prefix, _, _, sender)
    if prefix ~= HSQ.PREFIX or Util.IsSecret(sender) then return end
    local name = Util.FullName(sender)
    if name and name ~= Games.me and HSQ.Members:Get(name) then heard[name] = GetTime() end
  end)

  -- After a login or reload, when the other player comes online, and once a
  -- minute while a table is live: ask where we are. (One small whisper; it is
  -- only answered when the two counts differ.)
  C_Timer.After(6, function() Games:Resync() end)
  HSQ:Ticker(self.HEARTBEAT, function() Games:Resync() end)
  -- The game's own word that a whisper found nobody ("No player named 'X' is
  -- currently playing."): the one thing that stops table messages to X.
  local gone
  HSQ:OnWoW("CHAT_MSG_SYSTEM", function(text)
    local t = live()
    if not t or t.cpu or type(text) ~= "string" or Util.IsSecret(text) then return end
    if not gone then
      local fmt = _G.ERR_CHAT_PLAYER_NOT_FOUND_S
      if type(fmt) ~= "string" then fmt = "No player named '%s' is currently playing." end
      local p = fmt:gsub("([%(%)%.%-%+%[%]%^%$%?%*])", "%%%1")
      p = p:gsub("%%s", "(.+)")
      gone = "^" .. p .. "$"
    end
    local who = Util.FullName(text:match(gone))
    if who and who == Games:Opponent(t) then away[who] = GetTime() end
  end)
  HSQ:On("ROSTER_UPDATED", function(_, diff)
    local t = live()
    if not t or type(diff) ~= "table" or type(diff.cameOnline) ~= "table" then return end
    local opp = Games:Opponent(t)
    for _, name in ipairs(diff.cameOnline) do
      if name == opp then
        away[opp] = nil
        C_Timer.After(3, function() Games:Resync() end)
        return
      end
    end
  end)
end
