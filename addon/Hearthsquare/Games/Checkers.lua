-- Checkers (the common American rules) on an 8 x 8 board, 12 pieces each, dark
-- squares only. Rules only: no frames, no messages, nothing saved.
--
--   * men move one square diagonally forward
--   * a capture (jumping over an enemy piece next to you) is a choice: a player
--     may make another move instead (the user, 2026-12-07). A piece may stop
--     after any jump of a chain (the owner, 2026-12-10); a multi-jump is still
--     one move, and the move sent says where the chain ended
--   * older rules travel with a table: a table with a player on an older build
--     is played by the older rules on both sides, see Checkers.RULES and Games'
--     invite. Rules 1 (Hearthsquare 1.0.4 and older): captures are mandatory
--     (state.free is nil). Rules 2 (up to 1.0.9): captures are a choice, but a
--     started chain must be finished (state.stop is nil)
--   * a man that reaches the far row becomes a king and the turn ends there
--   * kings move and capture one square in all four diagonals
--   * a player with no piece or no legal move loses
--   * 40 moves in a row with no capture and no man moved: a draw
--
-- The 32 dark squares are numbered 1 to 32, row by row from the top:
-- row 1 holds 1-4, row 8 holds 29-32. Player 1 ("dark", shown red) starts on
-- 1-12 at the top and moves down the rows; player 2 ("light", shown white)
-- starts on 21-32 and moves up. Player 1 moves first.
--
-- A state is { board = { [1..32] = piece }, turn = 1 | 2, quiet, count,
-- taken = { [1] = n, [2] = n }, last = move, free = true when captures are a
-- choice, stop = true when a chain may stop after any jump }. A move is
-- { from, path = { squares... } } (a multi-jump lists every landing square);
-- the moves Checkers.Moves returns also carry caps = { captured squares }.
-- Nothing here changes the state it is given: Apply returns a new one.
local _, HSQ = ...
local Checkers = {}
HSQ.Checkers = Checkers

Checkers.id = "checkers"
Checkers.label = "Checkers"
Checkers.icon = "Interface\\Icons\\INV_Misc_Dice_02"
Checkers.draws = true        -- players may agree on a draw
Checkers.DRAW_AFTER = 40     -- quiet moves before the game is a draw
-- the newest rules: 1 captures mandatory, 2 captures a choice, 3 a chain may stop after any jump
Checkers.RULES = 3
Checkers.EMPTY, Checkers.DARK, Checkers.LIGHT, Checkers.DARK_KING, Checkers.LIGHT_KING = 0, 1, 2, 3, 4

local floor = math.floor
local function clampInt(v, lo, hi)
  v = tonumber(v) or lo
  return v < lo and lo or (v > hi and hi or v)
end

-- The player a piece belongs to (1 or 2), or nil for an empty square.
local function owner(piece)
  if piece == 1 or piece == 3 then return 1 end
  if piece == 2 or piece == 4 then return 2 end
end
Checkers.Owner = owner

local function isKing(piece) return piece == 3 or piece == 4 end
Checkers.IsKing = isKing

-- Square number -> row, column (both 1 to 8, row 1 at the top).
local function rowCol(s)
  local row = floor((s - 1) / 4) + 1
  local k = (s - 1) % 4
  return row, 2 * k + (row % 2 == 1 and 2 or 1)
end
Checkers.RowCol = rowCol

-- Row, column -> square number, or nil for a light square or off the board.
local function square(row, col)
  if row < 1 or row > 8 or col < 1 or col > 8 or (row + col) % 2 == 0 then return nil end
  return (row - 1) * 4 + floor((col - 1) / 2) + 1
end
Checkers.Square = square

local ALL = { { 1, -1 }, { 1, 1 }, { -1, -1 }, { -1, 1 } }
local DOWN = { { 1, -1 }, { 1, 1 } }
local UP = { { -1, -1 }, { -1, 1 } }
local function directions(piece)
  if isKing(piece) then return ALL end
  return piece == 1 and DOWN or UP
end

-- free: captures are a choice (rules 2); otherwise they are mandatory.
-- stop: a chain may stop after any jump (rules 3; only with free).
function Checkers.Start(free, stop)
  local board = {}
  for s = 1, 32 do board[s] = (s <= 12 and 1) or (s >= 21 and 2) or 0 end
  return { board = board, turn = 1, quiet = 0, count = 0, taken = { 0, 0 }, free = free and true or nil,
    stop = (free and stop) and true or nil }
end

-- A position of your own (tests and puzzles): pieces = { [square] = piece }.
function Checkers.Setup(pieces, turn, quiet, free, stop)
  local board = {}
  for s = 1, 32 do
    local p = pieces and pieces[s]
    board[s] = (p == 1 or p == 2 or p == 3 or p == 4) and p or 0
  end
  return { board = board, turn = turn == 2 and 2 or 1, quiet = quiet or 0, count = 0, taken = { 0, 0 },
    free = free and true or nil, stop = (free and stop) and true or nil }
end

local function copyList(t)
  local out = {}
  for i = 1, #t do out[i] = t[i] end
  return out
end

-- Every jump sequence for the piece that started on `origin` and now stands
-- on (row, col). Captured pieces stay on the board until the move is over (so
-- they still block) but cannot be jumped twice. Returns true when it found a jump.
-- stop (rules 3): every landing square of a chain ends a move of its own too.
local function jumps(board, piece, origin, row, col, path, caps, taken, out, stop)
  local found = false
  local me = owner(piece)
  for _, d in ipairs(directions(piece)) do
    local over = square(row + d[1], col + d[2])
    local land = square(row + 2 * d[1], col + 2 * d[2])
    if over and land then
      local victim = board[over]
      if victim ~= 0 and owner(victim) ~= me and not taken[over] and (board[land] == 0 or land == origin) then
        found = true
        taken[over] = true
        path[#path + 1], caps[#caps + 1] = land, over
        local landRow = row + 2 * d[1]
        local crowned = not isKing(piece) and landRow == (me == 1 and 8 or 1)
        if stop then out[#out + 1] = { from = origin, path = copyList(path), caps = copyList(caps) } end
        -- a man that is crowned stops there; anyone else keeps jumping while it can
        -- (rules 1 and 2: must; rules 3: may, the shorter moves are in the list already)
        if crowned then
          if not stop then out[#out + 1] = { from = origin, path = copyList(path), caps = copyList(caps) } end
        elseif not jumps(board, piece, origin, landRow, col + 2 * d[2], path, caps, taken, out, stop) and not stop then
          out[#out + 1] = { from = origin, path = copyList(path), caps = copyList(caps) }
        end
        path[#path], caps[#caps] = nil, nil
        taken[over] = nil
      end
    end
  end
  return found
end

-- All legal moves for `player`, and whether a capture must be made. Captures
-- come first in the list. Mandatory captures (state.free is nil): only
-- captures when any capture exists. Rules 3 (state.stop): a chain cut short
-- after any jump is a move too.
function Checkers.Moves(state, player)
  local board, free = state.board, state.free
  local stop = (free and state.stop) and true or nil
  local captures, steps = {}, {}
  for s = 1, 32 do
    local piece = board[s]
    if piece ~= 0 and owner(piece) == player then
      local row, col = rowCol(s)
      jumps(board, piece, s, row, col, {}, {}, {}, captures, stop)
      if free or #captures == 0 then
        for _, d in ipairs(directions(piece)) do
          local to = square(row + d[1], col + d[2])
          if to and board[to] == 0 then steps[#steps + 1] = { from = s, path = { to }, caps = {} } end
        end
      end
    end
  end
  if free then
    for _, m in ipairs(steps) do captures[#captures + 1] = m end
    return captures, false
  end
  if #captures > 0 then return captures, true end
  return steps, false
end

local function sameMove(a, b)
  if a.from ~= b.from or type(b.path) ~= "table" or #a.path ~= #b.path then return false end
  for i = 1, #a.path do
    if a.path[i] ~= b.path[i] then return false end
  end
  return true
end

-- The legal move that matches `move` (with its captures filled in), or nil.
function Checkers.Find(state, move)
  if type(state) ~= "table" or type(move) ~= "table" then return nil end
  for _, m in ipairs(Checkers.Moves(state, state.turn)) do
    if sameMove(m, move) then return m end
  end
  return nil
end

function Checkers.Legal(state, move)
  return Checkers.Find(state, move) ~= nil
end

-- The state after the player whose turn it is makes `move`, or nil and why not.
function Checkers.Apply(state, move)
  if type(state) ~= "table" then return nil, "state" end
  if Checkers.Over(state) then return nil, "over" end
  local legal = Checkers.Find(state, move)
  if not legal then return nil, "illegal" end
  local board = copyList(state.board)
  local piece = board[legal.from]
  local player = state.turn
  local wasMan = not isKing(piece)
  board[legal.from] = 0
  for _, s in ipairs(legal.caps) do board[s] = 0 end
  local land = legal.path[#legal.path]
  local landRow = rowCol(land)
  if wasMan and landRow == (player == 1 and 8 or 1) then piece = piece + 2 end
  board[land] = piece
  local taken = { state.taken and state.taken[1] or 0, state.taken and state.taken[2] or 0 }
  taken[player] = taken[player] + #legal.caps
  return {
    board = board, turn = 3 - player, count = (state.count or 0) + 1, taken = taken,
    -- a capture or a man's move starts the count again
    quiet = (#legal.caps > 0 or wasMan) and 0 or ((state.quiet or 0) + 1),
    last = { from = legal.from, path = copyList(legal.path), caps = copyList(legal.caps), by = player },
    free = state.free, stop = state.stop,
  }
end

-- over, winner (1, 2 or nil for a draw), reason ("pieces", "blocked" or "quiet")
function Checkers.Over(state)
  if type(state) ~= "table" then return false end
  local player = state.turn
  local pieces = 0
  for s = 1, 32 do
    if owner(state.board[s]) == player then pieces = pieces + 1 end
  end
  if pieces == 0 then return true, 3 - player, "pieces" end
  if #Checkers.Moves(state, player) == 0 then return true, 3 - player, "blocked" end
  if (state.quiet or 0) >= Checkers.DRAW_AFTER then return true, nil, "quiet" end
  return false
end

-- How many men and kings a player has left: men, kings.
function Checkers.Count(state, player)
  local men, kings = 0, 0
  for s = 1, 32 do
    local p = state.board[s]
    if owner(p) == player then
      if isKing(p) then kings = kings + 1 else men = men + 1 end
    end
  end
  return men, kings
end

---------------------------------------------------------------------------
-- Moves as short text, for saving and sending: "11-15", "9-18-27"
---------------------------------------------------------------------------
function Checkers.Encode(move)
  local parts = { tostring(move.from) }
  for _, s in ipairs(move.path) do parts[#parts + 1] = tostring(s) end
  return table.concat(parts, "-")
end

-- Text -> { from, path }, or nil when it is not a list of squares.
function Checkers.Decode(text)
  if type(text) ~= "string" or #text > 40 or not text:match("^%d%d?%-[%d%-]+$") then return nil end
  local squares = {}
  for part in text:gmatch("[^%-]+") do
    local s = tonumber(part)
    if not s or s < 1 or s > 32 or #part > 2 then return nil end
    squares[#squares + 1] = s
  end
  -- every "-" must sit between two squares
  if #squares < 2 or #squares > 13 or Checkers.Encode({ from = squares[1], path = { unpack(squares, 2) } }) ~= text then
    return nil
  end
  return { from = squares[1], path = { unpack(squares, 2) } }
end

---------------------------------------------------------------------------
-- What the Game Hall core calls (the same four functions for every game)
---------------------------------------------------------------------------
-- The options a table carries, cleaned: { v = rules }. No v means the newest
-- rules (my own invite or a game against the computer); an invite from an
-- older build carries none, and Games passes v = 1 for it. A build that knows
-- fewer rules clamps a higher v to its own newest, answers with that, and the
-- inviter takes the lower of the two (Games' "XA"), so both play the same rules.
-- A saved table keeps its v, so a game begun under rules 1 or 2 plays on by them.
function Checkers.Options(opts)
  local v = type(opts) == "table" and tonumber(opts.v) or Checkers.RULES
  return { v = floor(clampInt(v, 1, Checkers.RULES)) }
end

function Checkers.Open(opts)
  local v = Checkers.Options(opts).v
  return Checkers.Start(v >= 2, v >= 3)
end

-- One move by `seat`, given as text. Returns the new state and the text to
-- remember, or nil and why not.
function Checkers.Step(state, seat, text)
  if type(state) ~= "table" then return nil, "state" end
  if seat ~= state.turn then return nil, "turn" end
  local move = Checkers.Decode(text)
  if not move then return nil, "format" end
  local next, why = Checkers.Apply(state, move)
  if not next then return nil, why end
  return next, text
end

Checkers.Result = Checkers.Over

---------------------------------------------------------------------------
-- The computer player. It only ever picks from Checkers.Moves.
---------------------------------------------------------------------------
Checkers.cpuDelay = 0.8 -- seconds before the computer moves

local function crowns(state, move)
  local piece = state.board[move.from]
  if isKing(piece) then return false end
  return (rowCol(move.path[#move.path])) == (owner(piece) == 1 and 8 or 1)
end

-- Can the opponent capture the piece that just landed at the end of `move` at once?
local function exposed(state, move)
  local after = Checkers.Apply(state, move)
  if not after then return true end
  local land = move.path[#move.path]
  for _, r in ipairs((Checkers.Moves(after, after.turn))) do
    for _, s in ipairs(r.caps) do
      if s == land then return true end
    end
  end
  return false
end

local function narrow(list, keep)
  local out = {}
  for _, m in ipairs(list) do
    if keep(m) then out[#out + 1] = m end
  end
  return #out > 0 and out or list
end

-- The move the computer plays for `seat` (or nil when it has none), in the text
-- form Step takes. A capture when there is one (the longest chain: under rules 3
-- it still finishes its chains, though it may stop); otherwise a
-- move that crowns; otherwise one that cannot be captured at once; otherwise any.
-- `random(n)` gives a whole number from 1 to n (math.random by default).
-- level "easy": every second move is any move at all. "hard" thinks ahead (Checkers.Think).
Checkers.levels = true
function Checkers.Choose(state, seat, random, level)
  if type(state) ~= "table" or seat ~= state.turn then return nil end
  random = random or math.random
  local moves = Checkers.Moves(state, seat)
  if #moves == 0 then return nil end
  if level == "easy" and random(2) == 1 then return Checkers.Encode(moves[floor(clampInt(random(#moves), 1, #moves))]) end
  local pool = moves
  -- it takes a capture whenever there is one, also when captures are a choice
  local capturing = #moves[1].caps > 0
  if capturing then
    local most = 0
    for _, m in ipairs(pool) do most = math.max(most, #m.caps) end
    pool = narrow(pool, function(m) return #m.caps == most end)
    pool = narrow(pool, function(m) return crowns(state, m) end)
  else
    pool = narrow(pool, function(m) return crowns(state, m) end)
  end
  pool = narrow(pool, function(m) return not exposed(state, m) end)
  local pick = pool[floor(clampInt(random(#pool), 1, #pool))]
  return Checkers.Encode(pick)
end

-- The hard computer looks up to six moves ahead, a few positions a frame (Games' thinkTurn).
local WORTH = { 10, 10, 17, 17 }
local function after(state, m) -- Checkers.Apply without the checks: the move comes from Checkers.Moves
  local board = copyList(state.board)
  local piece = board[m.from]
  local wasMan = not isKing(piece)
  board[m.from] = 0
  for _, s in ipairs(m.caps) do board[s] = 0 end
  local land = m.path[#m.path]
  if wasMan and rowCol(land) == (state.turn == 1 and 8 or 1) then piece = piece + 2 end
  board[land] = piece
  return { board = board, turn = 3 - state.turn, quiet = (#m.caps > 0 or wasMan) and 0 or (state.quiet or 0) + 1, free = state.free, stop = state.stop }
end
local function worth(state) -- for the player whose turn it is
  local sum = 0
  for s = 1, 32 do
    local p = state.board[s]
    if p ~= 0 then
      local v = WORTH[p]
      if not isKing(p) then local row = rowCol(s); v = v + (owner(p) == 1 and row or 9 - row) * 0.2 end
      sum = sum + (owner(p) == state.turn and v or -v)
    end
  end
  return sum
end
local function look(S, state, depth, alpha, beta)
  S.nodes = S.nodes + 1
  if S.nodes % 40 == 0 and coroutine.running() then coroutine.yield() end
  if (state.quiet or 0) >= Checkers.DRAW_AFTER then return 0 end
  local moves = Checkers.Moves(state, state.turn)
  if #moves == 0 then return -1000 - depth end
  if depth <= 0 and (#moves[1].caps == 0 or depth < -4) then return worth(state) end
  for _, m in ipairs(moves) do
    local v = -look(S, after(state, m), depth - 1, -beta, -alpha)
    if v > alpha then alpha = v end
    if alpha >= beta then break end
  end
  return alpha
end
function Checkers.Think(state, seat, random, level)
  if level ~= "hard" or type(state) ~= "table" or seat ~= state.turn then return nil end
  local moves = Checkers.Moves(state, seat)
  if #moves == 0 then return nil end
  random = random or math.random
  for i = #moves, 2, -1 do local j = floor(clampInt(random(i), 1, i)); moves[i], moves[j] = moves[j], moves[i] end
  local S = { nodes = 0, best = moves[1] }
  local job = { calls = 0 }
  local co = coroutine.create(function()
    if #moves == 1 then return end
    for depth = 2, 6 do
      local alpha, best = -1e9, nil
      for _, m in ipairs(moves) do
        local v = -look(S, after(state, m), depth - 1, -1e9, -alpha)
        if v > alpha then alpha, best = v, m end
      end
      S.best = best
      for i, m in ipairs(moves) do if m == best then table.remove(moves, i); break end end
      table.insert(moves, 1, best)
      if S.nodes > 2500 or math.abs(alpha) >= 900 then return end
    end
  end)
  function job:Work(hurry)
    self.calls = self.calls + 1
    if hurry or coroutine.status(co) == "dead" then return Checkers.Encode(S.best) end
    local ok = coroutine.resume(co)
    if not ok or coroutine.status(co) == "dead" then return Checkers.Encode(S.best) end
    return nil
  end
  return job
end

if HSQ.Games and HSQ.Games.Register then HSQ.Games:Register(Checkers) end
