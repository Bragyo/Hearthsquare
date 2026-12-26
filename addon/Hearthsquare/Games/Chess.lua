-- Chess, the full rules, and a computer player. Rules only: no frames, no
-- messages, nothing saved.
--
--   * check, checkmate and stalemate
--   * castling on both sides (not out of, through or into check, not after the
--     king or that rook has moved)
--   * en passant, on the very next move only
--   * promotion to a queen, rook, bishop or knight
--   * the automatic draws: the same position three times, 50 moves by each
--     side with no capture and no pawn move, and too few pieces to mate
--
-- Player 1 plays white (bone white on the board) and moves first; player 2
-- plays the dark side (shown in the guild's crimson).
--
-- The 64 squares are numbered 1 to 64 from white's side: a1 = 1, h1 = 8,
-- a8 = 57, h8 = 64 (square = (rank - 1) * 8 + file). A piece is a number:
-- 0 empty, 1 to 6 white pawn, knight, bishop, rook, queen, king, 7 to 12 the
-- same for the dark side.
--
-- A move is short text, the way chess programs write it: "e2e4", and "e7e8q"
-- for a promotion (q, r, b or n). Castling is the king's move: "e1g1".
--
-- A state is { board = { [1..64] = piece }, turn = 1 | 2, c = castling rights
-- (0 to 15: 1 white king side, 2 white queen side, 4 dark king side, 8 dark
-- queen side), ep = the square a pawn may be taken on in passing (0 for
-- none), half = moves since the last capture or pawn move, count = moves
-- made, taken = { [1] = { kinds... }, [2] = { kinds... } }, seen = { [position]
-- = times } since the last capture or pawn move, log = { "e4", "Nf3", ... },
-- last = { from, to, by, cap }, check = true when the player to move is in
-- check, done / winner / why once the game is over }.
-- Nothing here changes the state it is given: Apply returns a new one.
local _, HSQ = ...
local Chess = {}
HSQ.Chess = Chess

Chess.id = "chess"
Chess.label = "Chess"
Chess.icon = "Interface\\Icons\\Ability_Mount_RidingHorse"
Chess.draws = true           -- players may agree on a draw
Chess.RULES = 1              -- the rules number both players' addons agree on
Chess.FIFTY = 100            -- moves (by either side) with no capture and no pawn move: a draw
Chess.REPEAT = 3             -- times the same position makes a draw
Chess.PAWN, Chess.KNIGHT, Chess.BISHOP, Chess.ROOK, Chess.QUEEN, Chess.KING = 1, 2, 3, 4, 5, 6
Chess.START = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"

local floor, max, abs = math.floor, math.max, math.abs

---------------------------------------------------------------------------
-- The board's geometry, worked out once
---------------------------------------------------------------------------
local FILE, RANK = {}, {}            -- [square] = 1..8
local KNIGHT, KING = {}, {}          -- [square] = { squares a knight / king reaches }
local RAY = {}                       -- [square][1..8] = { squares in a line }; 1-4 straight, 5-8 diagonal
local PAWN_HITS = { {}, {} }         -- [player][square] = { squares a pawn of that player attacks }
local FILES = { "a", "b", "c", "d", "e", "f", "g", "h" }

local function at(file, rank)
  if file < 1 or file > 8 or rank < 1 or rank > 8 then return nil end
  return (rank - 1) * 8 + file
end

do
  local jumps = { { 1, 2 }, { 2, 1 }, { 2, -1 }, { 1, -2 }, { -1, -2 }, { -2, -1 }, { -2, 1 }, { -1, 2 } }
  local lines = { { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
  for sq = 1, 64 do
    local f, r = (sq - 1) % 8 + 1, floor((sq - 1) / 8) + 1
    FILE[sq], RANK[sq] = f, r
    local kn, kg, rays = {}, {}, {}
    for _, d in ipairs(jumps) do kn[#kn + 1] = at(f + d[1], r + d[2]) end
    for i, d in ipairs(lines) do
      kg[#kg + 1] = at(f + d[1], r + d[2])
      local ray = {}
      local s = at(f + d[1], r + d[2])
      local step = 1
      while s do
        ray[#ray + 1] = s
        step = step + 1
        s = at(f + d[1] * step, r + d[2] * step)
      end
      rays[i] = ray
    end
    KNIGHT[sq], KING[sq], RAY[sq] = kn, kg, rays
    local up, down = {}, {}
    up[#up + 1] = at(f - 1, r + 1); up[#up + 1] = at(f + 1, r + 1)
    down[#down + 1] = at(f - 1, r - 1); down[#down + 1] = at(f + 1, r - 1)
    PAWN_HITS[1][sq], PAWN_HITS[2][sq] = up, down
  end
end

-- Castling rights are a number from 0 to 15. Lua 5.1 has no bit operators, so
-- the "and" of two such numbers is looked up.
local AND, KEEP = {}, {}
local WHITE_SHORT, WHITE_LONG, DARK_SHORT, DARK_LONG = {}, {}, {}, {}
do
  local function bits(n) return n % 2, floor(n / 2) % 2, floor(n / 4) % 2, floor(n / 8) % 2 end
  for a = 0, 15 do
    AND[a] = {}
    local a1, a2, a3, a4 = bits(a)
    for b = 0, 15 do
      local b1, b2, b3, b4 = bits(b)
      AND[a][b] = a1 * b1 + 2 * a2 * b2 + 4 * a3 * b3 + 8 * a4 * b4
    end
    WHITE_SHORT[a], WHITE_LONG[a], DARK_SHORT[a], DARK_LONG[a] = a1 == 1, a2 == 1, a3 == 1, a4 == 1
  end
  -- a move from or to one of these squares ends a right for good
  for sq = 1, 64 do KEEP[sq] = 15 end
  KEEP[1], KEEP[5], KEEP[8] = 13, 12, 14
  KEEP[57], KEEP[61], KEEP[64] = 7, 3, 11
end

---------------------------------------------------------------------------
-- Small helpers the screen uses too
---------------------------------------------------------------------------
-- The player a piece belongs to (1 or 2), or nil for an empty square.
function Chess.Owner(piece)
  if type(piece) ~= "number" or piece < 1 or piece > 12 then return nil end
  return piece <= 6 and 1 or 2
end

-- What a piece is: 1 pawn, 2 knight, 3 bishop, 4 rook, 5 queen, 6 king (nil when empty).
function Chess.Kind(piece)
  if type(piece) ~= "number" or piece < 1 or piece > 12 then return nil end
  return piece <= 6 and piece or piece - 6
end

-- Square number -> "e4"; "e4" -> square number (nil when it is no square).
function Chess.Name(sq)
  if type(sq) ~= "number" or not FILE[sq] then return nil end
  return FILES[FILE[sq]] .. tostring(RANK[sq])
end

function Chess.Square(name)
  if type(name) ~= "string" or #name ~= 2 then return nil end
  local f, r = name:byte(1) - 96, name:byte(2) - 48
  return at(f, r)
end

function Chess.FileRank(sq) return FILE[sq], RANK[sq] end

---------------------------------------------------------------------------
-- What the pieces are worth and where they stand well (the computer's eye).
-- The tables are written as a board seen from white's side, rank 8 on top.
---------------------------------------------------------------------------
local WORTH = { 100, 320, 330, 500, 900, 0 }
local STAND = {
  { -- pawn
    0, 0, 0, 0, 0, 0, 0, 0,
    50, 50, 50, 50, 50, 50, 50, 50,
    10, 10, 20, 30, 30, 20, 10, 10,
    5, 5, 10, 25, 25, 10, 5, 5,
    0, 0, 0, 20, 20, 0, 0, 0,
    5, -5, -10, 0, 0, -10, -5, 5,
    5, 10, 10, -20, -20, 10, 10, 5,
    0, 0, 0, 0, 0, 0, 0, 0,
  },
  { -- knight
    -50, -40, -30, -30, -30, -30, -40, -50,
    -40, -20, 0, 0, 0, 0, -20, -40,
    -30, 0, 10, 15, 15, 10, 0, -30,
    -30, 5, 15, 20, 20, 15, 5, -30,
    -30, 0, 15, 20, 20, 15, 0, -30,
    -30, 5, 10, 15, 15, 10, 5, -30,
    -40, -20, 0, 5, 5, 0, -20, -40,
    -50, -40, -30, -30, -30, -30, -40, -50,
  },
  { -- bishop
    -20, -10, -10, -10, -10, -10, -10, -20,
    -10, 0, 0, 0, 0, 0, 0, -10,
    -10, 0, 5, 10, 10, 5, 0, -10,
    -10, 5, 5, 10, 10, 5, 5, -10,
    -10, 0, 10, 10, 10, 10, 0, -10,
    -10, 10, 10, 10, 10, 10, 10, -10,
    -10, 5, 0, 0, 0, 0, 5, -10,
    -20, -10, -10, -10, -10, -10, -10, -20,
  },
  { -- rook
    0, 0, 0, 0, 0, 0, 0, 0,
    5, 10, 10, 10, 10, 10, 10, 5,
    -5, 0, 0, 0, 0, 0, 0, -5,
    -5, 0, 0, 0, 0, 0, 0, -5,
    -5, 0, 0, 0, 0, 0, 0, -5,
    -5, 0, 0, 0, 0, 0, 0, -5,
    -5, 0, 0, 0, 0, 0, 0, -5,
    0, 0, 0, 5, 5, 0, 0, 0,
  },
  { -- queen
    -20, -10, -10, -5, -5, -10, -10, -20,
    -10, 0, 0, 0, 0, 0, 0, -10,
    -10, 0, 5, 5, 5, 5, 0, -10,
    -5, 0, 5, 5, 5, 5, 0, -5,
    0, 0, 5, 5, 5, 5, 0, -5,
    -10, 5, 5, 5, 5, 5, 0, -10,
    -10, 0, 5, 0, 0, 0, 0, -10,
    -20, -10, -10, -5, -5, -10, -10, -20,
  },
}
local KING_EARLY = {
  -30, -40, -40, -50, -50, -40, -40, -30,
  -30, -40, -40, -50, -50, -40, -40, -30,
  -30, -40, -40, -50, -50, -40, -40, -30,
  -30, -40, -40, -50, -50, -40, -40, -30,
  -20, -30, -30, -40, -40, -30, -30, -20,
  -10, -20, -20, -20, -20, -20, -20, -10,
  20, 20, 0, 0, 0, 0, 20, 20,
  20, 30, 10, 0, 0, 10, 30, 20,
}
local KING_LATE = {
  -50, -40, -30, -20, -20, -30, -40, -50,
  -30, -20, -10, 0, 0, -10, -20, -30,
  -30, -10, 20, 30, 30, 20, -10, -30,
  -30, -10, 30, 40, 40, 30, -10, -30,
  -30, -10, 30, 40, 40, 30, -10, -30,
  -30, -10, 20, 30, 30, 20, -10, -30,
  -30, -30, 0, 0, 0, 0, -30, -30,
  -50, -30, -30, -30, -30, -30, -30, -50,
}

-- VAL[piece][square]: what the piece adds to white's score there (the dark
-- side's are negative). Kings add nothing here: where a king stands well
-- depends on how much is left on the board, so that is added when a position
-- is weighed.
local VAL = {}
local KING_AT = { early = { {}, {} }, late = { {}, {} } } -- [stage][player][square]
local EDGE = {} -- [square]: how far from the middle of the board (0 to 6)
do
  local function own(sq) return (8 - RANK[sq]) * 8 + FILE[sq] end -- white's place in a table
  local function mirrored(sq) return (RANK[sq] - 1) * 8 + FILE[sq] end -- the dark side's
  for kind = 1, 6 do
    local white, dark = {}, {}
    for sq = 1, 64 do
      if kind == 6 then
        white[sq], dark[sq] = 0, 0
      else
        white[sq] = WORTH[kind] + STAND[kind][own(sq)]
        dark[sq] = -(WORTH[kind] + STAND[kind][mirrored(sq)])
      end
    end
    VAL[kind], VAL[kind + 6] = white, dark
  end
  for sq = 1, 64 do
    KING_AT.early[1][sq], KING_AT.early[2][sq] = KING_EARLY[own(sq)], KING_EARLY[mirrored(sq)]
    KING_AT.late[1][sq], KING_AT.late[2][sq] = KING_LATE[own(sq)], KING_LATE[mirrored(sq)]
    local f, r = FILE[sq] - 1, RANK[sq] - 1
    EDGE[sq] = max(3 - f, f - 4) + max(3 - r, r - 4)
  end
end

---------------------------------------------------------------------------
-- A position the rules work on. It is changed in place and put back (make,
-- unmake), so looking ahead costs no new tables.
--   { b = board, turn, c, ep, half, k = { white king's square, dark king's },
--     score (white's material and placing), sp and the u* stacks for unmake }
---------------------------------------------------------------------------
local function newPos(board, turn, c, ep, half)
  local b, k, score = {}, {}, 0
  for sq = 1, 64 do
    local p = board[sq] or 0
    b[sq] = p
    if p == 6 then k[1] = sq elseif p == 12 then k[2] = sq end
    if p ~= 0 then score = score + VAL[p][sq] end
  end
  return { b = b, turn = turn, c = c or 0, ep = ep or 0, half = half or 0, k = k, score = score, sp = 0,
    uCap = {}, uEp = {}, uHalf = {}, uC = {}, uScore = {}, uFlag = {} }
end

-- Is `sq` attacked by a piece of player `by`?
local function attacked(b, sq, by)
  local base = by == 1 and 0 or 6
  local list = PAWN_HITS[3 - by][sq] -- the squares a pawn of `by` would attack `sq` from
  local want = base + 1
  for i = 1, #list do
    if b[list[i]] == want then return true end
  end
  list, want = KNIGHT[sq], base + 2
  for i = 1, #list do
    if b[list[i]] == want then return true end
  end
  list, want = KING[sq], base + 6
  for i = 1, #list do
    if b[list[i]] == want then return true end
  end
  local rays = RAY[sq]
  local bishop, rook, queen = base + 3, base + 4, base + 5
  for d = 1, 8 do
    local ray = rays[d]
    local line = d <= 4 and rook or bishop
    for i = 1, #ray do
      local p = b[ray[i]]
      if p ~= 0 then
        if p == queen or p == line then return true end
        break
      end
    end
  end
  return false
end

-- A move inside the rules is one number: from, to and the promotion piece.
local function pack(from, to, promo)
  return (from - 1) + (to - 1) * 64 + (promo or 0) * 4096
end
local function unpackMove(m)
  return m % 64 + 1, floor(m / 64) % 64 + 1, floor(m / 4096)
end

-- Every move the player to move could make if their own king's safety did not
-- matter (that is checked by making the move). hitsOnly: only captures and
-- promotions.
local function gen(pos, hitsOnly)
  local b, me, ep = pos.b, pos.turn, pos.ep
  local out, n = {}, 0
  local lo = me == 1 and 1 or 7
  local hi = lo + 5
  for sq = 1, 64 do
    local p = b[sq]
    if p >= lo and p <= hi then
      local kind = p - lo + 1
      local from = sq - 1
      if kind == 1 then
        local dir = me == 1 and 8 or -8
        local rank = RANK[sq]
        local last = rank == (me == 1 and 7 or 2) -- one step from the far row
        local to = sq + dir
        if b[to] == 0 then
          if last then
            local m = from + (to - 1) * 64
            out[n + 1], out[n + 2], out[n + 3], out[n + 4] = m + 20480, m + 16384, m + 12288, m + 8192
            n = n + 4
          elseif not hitsOnly then
            n = n + 1
            out[n] = from + (to - 1) * 64
            if rank == (me == 1 and 2 or 7) and b[to + dir] == 0 then
              n = n + 1
              out[n] = from + (to + dir - 1) * 64
            end
          end
        end
        local hits = PAWN_HITS[me][sq]
        for i = 1, #hits do
          local t = hits[i]
          local q = b[t]
          if (q ~= 0 and (q < lo or q > hi)) or (t == ep and q == 0) then
            local m = from + (t - 1) * 64
            if last then
              out[n + 1], out[n + 2], out[n + 3], out[n + 4] = m + 20480, m + 16384, m + 12288, m + 8192
              n = n + 4
            else
              n = n + 1
              out[n] = m
            end
          end
        end
      elseif kind == 2 or kind == 6 then
        local list = kind == 2 and KNIGHT[sq] or KING[sq]
        for i = 1, #list do
          local t = list[i]
          local q = b[t]
          if q == 0 then
            if not hitsOnly then n = n + 1; out[n] = from + (t - 1) * 64 end
          elseif q < lo or q > hi then
            n = n + 1
            out[n] = from + (t - 1) * 64
          end
        end
        if kind == 6 and not hitsOnly then
          local c = pos.c
          if me == 1 and sq == 5 then
            if WHITE_SHORT[c] and b[6] == 0 and b[7] == 0 and b[8] == 4
              and not attacked(b, 5, 2) and not attacked(b, 6, 2) and not attacked(b, 7, 2) then
              n = n + 1
              out[n] = from + 6 * 64
            end
            if WHITE_LONG[c] and b[4] == 0 and b[3] == 0 and b[2] == 0 and b[1] == 4
              and not attacked(b, 5, 2) and not attacked(b, 4, 2) and not attacked(b, 3, 2) then
              n = n + 1
              out[n] = from + 2 * 64
            end
          elseif me == 2 and sq == 61 then
            if DARK_SHORT[c] and b[62] == 0 and b[63] == 0 and b[64] == 10
              and not attacked(b, 61, 1) and not attacked(b, 62, 1) and not attacked(b, 63, 1) then
              n = n + 1
              out[n] = from + 62 * 64
            end
            if DARK_LONG[c] and b[60] == 0 and b[59] == 0 and b[58] == 0 and b[57] == 10
              and not attacked(b, 61, 1) and not attacked(b, 60, 1) and not attacked(b, 59, 1) then
              n = n + 1
              out[n] = from + 58 * 64
            end
          end
        end
      else
        local rays = RAY[sq]
        local first, final = 1, 8
        if kind == 3 then first = 5 elseif kind == 4 then final = 4 end
        for d = first, final do
          local ray = rays[d]
          for i = 1, #ray do
            local t = ray[i]
            local q = b[t]
            if q == 0 then
              if not hitsOnly then n = n + 1; out[n] = from + (t - 1) * 64 end
            else
              if q < lo or q > hi then n = n + 1; out[n] = from + (t - 1) * 64 end
              break
            end
          end
        end
      end
    end
  end
  return out, n
end

local function make(pos, m)
  local b = pos.b
  local from = m % 64 + 1
  local to = floor(m / 64) % 64 + 1
  local p, cap, me = b[from], b[to], pos.turn
  local sp = pos.sp + 1
  pos.sp = sp
  pos.uCap[sp], pos.uEp[sp], pos.uHalf[sp], pos.uC[sp], pos.uScore[sp] = cap, pos.ep, pos.half, pos.c, pos.score
  local flag, newEp = 0, 0
  local score, half = pos.score - VAL[p][from], pos.half + 1
  if cap ~= 0 then
    score = score - VAL[cap][to]
    half = 0
  end
  b[from] = 0
  if p == 1 or p == 7 then
    half = 0
    local span = to - from
    if to == pos.ep and span ~= 8 and span ~= -8 then
      -- in passing: the pawn taken stands beside, not on the square moved to
      local gone = to + (me == 1 and -8 or 8)
      score = score - VAL[b[gone]][gone]
      b[gone] = 0
      flag = 1
    elseif span == 16 or span == -16 then
      newEp = (from + to) / 2
    end
    if m >= 4096 then p = floor(m / 4096) + (me == 1 and 0 or 6) end
  elseif p == 6 or p == 12 then
    pos.k[me] = to
    local span = to - from
    if span == 2 then
      local rook = b[to + 1]
      b[to + 1], b[to - 1] = 0, rook
      score = score - VAL[rook][to + 1] + VAL[rook][to - 1]
      flag = 2
    elseif span == -2 then
      local rook = b[to - 2]
      b[to - 2], b[to + 1] = 0, rook
      score = score - VAL[rook][to - 2] + VAL[rook][to + 1]
      flag = 3
    end
  end
  b[to] = p
  pos.uFlag[sp] = flag
  pos.score = score + VAL[p][to]
  pos.c = AND[AND[pos.c][KEEP[from]]][KEEP[to]]
  pos.ep, pos.half, pos.turn = newEp, half, 3 - me
end

local function unmake(pos, m)
  local b = pos.b
  local from = m % 64 + 1
  local to = floor(m / 64) % 64 + 1
  local sp = pos.sp
  local me = 3 - pos.turn
  local p = b[to]
  if m >= 4096 then p = me == 1 and 1 or 7 end
  b[from], b[to] = p, pos.uCap[sp]
  local flag = pos.uFlag[sp]
  if flag == 1 then
    b[to + (me == 1 and -8 or 8)] = me == 1 and 7 or 1
  elseif flag == 2 then
    b[to + 1], b[to - 1] = b[to - 1], 0
  elseif flag == 3 then
    b[to - 2], b[to + 1] = b[to + 1], 0
  end
  if p == 6 or p == 12 then pos.k[me] = from end
  pos.ep, pos.half, pos.c, pos.score = pos.uEp[sp], pos.uHalf[sp], pos.uC[sp], pos.uScore[sp]
  pos.turn, pos.sp = me, sp - 1
end

-- The legal moves of the player to move.
local function legalMoves(pos)
  local list, count = gen(pos)
  local out, n = {}, 0
  local me = pos.turn
  local them = 3 - me
  local b, k = pos.b, pos.k
  for i = 1, count do
    local m = list[i]
    make(pos, m)
    if not attacked(b, k[me], them) then n = n + 1; out[n] = m end
    unmake(pos, m)
  end
  return out, n
end

local function inCheck(pos)
  return attacked(pos.b, pos.k[pos.turn], 3 - pos.turn)
end

-- How many ways the game can go on for `depth` moves: the test chess programs
-- use to prove their rules (tests/chess_spec.lua).
local function perft(pos, depth)
  local list, count = gen(pos)
  local me = pos.turn
  local them = 3 - me
  local b, k = pos.b, pos.k
  local total = 0
  for i = 1, count do
    local m = list[i]
    make(pos, m)
    if not attacked(b, k[me], them) then
      total = total + (depth <= 1 and 1 or perft(pos, depth - 1))
    end
    unmake(pos, m)
  end
  return total
end

---------------------------------------------------------------------------
-- Moves as text
---------------------------------------------------------------------------
local PROMO_LETTER = { [2] = "n", [3] = "b", [4] = "r", [5] = "q" }
local PROMO_KIND = { n = 2, b = 3, r = 4, q = 5 }
local SAN_LETTER = { "", "N", "B", "R", "Q", "K" }

local function encode(m)
  local from, to, promo = unpackMove(m)
  return Chess.Name(from) .. Chess.Name(to) .. (PROMO_LETTER[promo] or "")
end

-- "e2e4" or "e7e8q" -> from, to, promotion kind (0 for none); nil when the
-- text is not a move at all.
function Chess.Decode(text)
  if type(text) ~= "string" or #text < 4 or #text > 5 then return nil end
  local a, b, promo = text:match("^([a-h][1-8])([a-h][1-8])([qrbn]?)$")
  if not a then return nil end
  return Chess.Square(a), Chess.Square(b), PROMO_KIND[promo] or 0
end

-- The move in the short notation of chess books ("Nf3", "exd5", "O-O",
-- "e8=Q"), without the mark for check. `legal` are the legal moves of the
-- position, to tell two pieces apart that could both go there ("Nbd2").
local function notation(pos, legal, count, m)
  local from, to, promo = unpackMove(m)
  local b = pos.b
  local p = b[from]
  local kind = p > 6 and p - 6 or p
  if kind == 6 and to - from == 2 then return "O-O" end
  if kind == 6 and from - to == 2 then return "O-O-O" end
  local takes = b[to] ~= 0 or (kind == 1 and to == pos.ep and FILE[from] ~= FILE[to])
  local dest = Chess.Name(to)
  if kind == 1 then
    local text = takes and (FILES[FILE[from]] .. "x" .. dest) or dest
    if promo ~= 0 then text = text .. "=" .. SAN_LETTER[promo] end
    return text
  end
  local others, sameFile, sameRank = false, false, false
  for i = 1, count do
    local o = legal[i]
    local oFrom, oTo = unpackMove(o)
    if oTo == to and oFrom ~= from and b[oFrom] == p then
      others = true
      if FILE[oFrom] == FILE[from] then sameFile = true end
      if RANK[oFrom] == RANK[from] then sameRank = true end
    end
  end
  local which = ""
  if others then
    if not sameFile then which = FILES[FILE[from]]
    elseif not sameRank then which = tostring(RANK[from])
    else which = Chess.Name(from) end
  end
  return SAN_LETTER[kind] .. which .. (takes and "x" or "") .. dest
end

---------------------------------------------------------------------------
-- States
---------------------------------------------------------------------------
local PIECE_CHAR = { [0] = ".", "P", "N", "B", "R", "Q", "K", "p", "n", "b", "r", "q", "k" }
local CHAR_PIECE = {}
for p = 1, 12 do CHAR_PIECE[PIECE_CHAR[p]] = p end

-- The position as text: the board, who is to move, the castling rights and
-- the square a pawn may be taken on in passing (only when a pawn really can).
-- Two positions are the same for the draw rule when this text is the same.
local function positionKey(pos, legal, count)
  local b = pos.b
  local parts = {}
  for sq = 1, 64 do parts[sq] = PIECE_CHAR[b[sq]] end
  local ep = 0
  if pos.ep ~= 0 then
    local pawn = pos.turn == 1 and 1 or 7
    for i = 1, count do
      local from, to = unpackMove(legal[i])
      if to == pos.ep and b[from] == pawn and FILE[from] ~= FILE[to] then ep = pos.ep; break end
    end
  end
  return table.concat(parts) .. pos.turn .. ":" .. pos.c .. ":" .. ep
end

-- Too few pieces for anyone to mate: king against king, a lone knight or
-- bishop, or only bishops that all stand on squares of one colour.
local function bare(b)
  local knights, light, dark = 0, false, false
  for sq = 1, 64 do
    local p = b[sq]
    if p ~= 0 then
      local kind = p > 6 and p - 6 or p
      if kind == 1 or kind == 4 or kind == 5 then return false end
      if kind == 2 then knights = knights + 1 end
      if kind == 3 then
        if (FILE[sq] + RANK[sq]) % 2 == 0 then dark = true else light = true end
      end
    end
  end
  if knights == 0 then return not (light and dark) end
  return knights == 1 and not light and not dark
end

local function copyList(t)
  local out = {}
  for i = 1, #t do out[i] = t[i] end
  return out
end

local function toPos(state)
  return newPos(state.board, state.turn, state.c, state.ep, state.half)
end

-- Fill in what follows from the position: check, and whether the game is over.
-- `seen` already counts this position.
local function settle(state, pos, count, key)
  local me = pos.turn
  local check = inCheck(pos)
  state.check = check or nil
  state.done, state.winner, state.why = nil, nil, nil
  if count == 0 then
    state.done = true
    if check then state.winner, state.why = 3 - me, "mate" else state.why = "stalemate" end
  elseif bare(pos.b) then
    state.done, state.why = true, "material"
  elseif (state.seen[key] or 0) >= Chess.REPEAT then
    state.done, state.why = true, "repeat"
  elseif pos.half >= Chess.FIFTY then
    state.done, state.why = true, "fifty"
  end
  return state
end

-- A position written the way chess programs write it (FEN), for the start,
-- tests and puzzles. Returns a state, or nil when the text is not a position
-- the rules can play (each side needs exactly one king).
function Chess.Fen(text)
  if type(text) ~= "string" or #text > 100 then return nil end
  local rows, side, rights, epName, halfText = text:match("^(%S+)%s+([wb])%s+(%S+)%s+(%S+)%s*(%d*)")
  if not rows then return nil end
  local board = {}
  for sq = 1, 64 do board[sq] = 0 end
  local rank, file = 8, 1
  for ch in rows:gmatch(".") do
    if ch == "/" then
      if file ~= 9 then return nil end
      rank, file = rank - 1, 1
    elseif ch:match("%d") then
      file = file + tonumber(ch)
    else
      local p = CHAR_PIECE[ch]
      if not p or file > 8 or rank < 1 then return nil end
      board[(rank - 1) * 8 + file] = p
      file = file + 1
    end
    if file > 9 then return nil end
  end
  if rank ~= 1 or file ~= 9 then return nil end
  local kings = { 0, 0 }
  for sq = 1, 64 do
    local p = board[sq]
    if p == 6 then kings[1] = kings[1] + 1 elseif p == 12 then kings[2] = kings[2] + 1 end
    -- no pawn can stand on the first or the last row
    if (p == 1 or p == 7) and (RANK[sq] == 1 or RANK[sq] == 8) then return nil end
  end
  if kings[1] ~= 1 or kings[2] ~= 1 then return nil end
  local turn = side == "w" and 1 or 2
  -- a right only counts while the king and that rook stand where they started
  local c = 0
  if rights:find("K", 1, true) and board[5] == 6 and board[8] == 4 then c = c + 1 end
  if rights:find("Q", 1, true) and board[5] == 6 and board[1] == 4 then c = c + 2 end
  if rights:find("k", 1, true) and board[61] == 12 and board[64] == 10 then c = c + 4 end
  if rights:find("q", 1, true) and board[61] == 12 and board[57] == 10 then c = c + 8 end
  local ep = Chess.Square(epName) or 0
  if ep ~= 0 then
    -- only behind a pawn of the player who just moved two squares
    local ok = (turn == 1 and RANK[ep] == 6 and board[ep - 8] == 7 and board[ep] == 0)
      or (turn == 2 and RANK[ep] == 3 and board[ep + 8] == 1 and board[ep] == 0)
    if not ok then ep = 0 end
  end
  local half = math.min(tonumber(halfText) or 0, Chess.FIFTY)
  local pos = newPos(board, turn, c, ep, half)
  -- the player who is not to move may not be in check
  if attacked(pos.b, pos.k[3 - turn], turn) then return nil end
  local state = { board = board, turn = turn, c = c, ep = ep, half = half, count = 0,
    taken = { {}, {} }, seen = {}, log = {} }
  local legal, count = legalMoves(pos)
  local key = positionKey(pos, legal, count)
  state.seen[key] = 1
  return settle(state, pos, count, key)
end

function Chess.Start()
  return Chess.Fen(Chess.START)
end

-- The legal moves of the player to move: { { from, to, promo = "q" | nil,
-- text = "e2e4" }, ... }. A pawn that reaches the far row gives four moves.
function Chess.Moves(state)
  local out = {}
  if type(state) ~= "table" or type(state.board) ~= "table" or state.done then return out end
  local pos = toPos(state)
  if not pos.k[1] or not pos.k[2] then return out end
  local legal, count = legalMoves(pos)
  for i = 1, count do
    local from, to, promo = unpackMove(legal[i])
    out[i] = { from = from, to = to, promo = PROMO_LETTER[promo], text = encode(legal[i]) }
  end
  return out
end

function Chess.Legal(state, text)
  for _, m in ipairs(Chess.Moves(state)) do
    if m.text == text then return true end
  end
  return false
end

-- The square of a player's king.
function Chess.KingSquare(state, player)
  local want = player == 1 and 6 or 12
  for sq = 1, 64 do
    if state.board[sq] == want then return sq end
  end
end

-- The state after the player to move plays `text`, or nil and why not
-- ("state", "over", "format", "illegal").
function Chess.Apply(state, text)
  if type(state) ~= "table" or type(state.board) ~= "table" then return nil, "state" end
  if state.done then return nil, "over" end
  local from, to, promo = Chess.Decode(text)
  if not from then return nil, "format" end
  local pos = toPos(state)
  if not pos.k[1] or not pos.k[2] then return nil, "state" end
  local legal, count = legalMoves(pos)
  local want = pack(from, to, promo)
  local found = false
  for i = 1, count do
    if legal[i] == want then found = true; break end
  end
  if not found then return nil, "illegal" end

  local me = pos.turn
  local piece = pos.b[from]
  local kind = piece > 6 and piece - 6 or piece
  local cap = pos.b[to]
  local passing = kind == 1 and cap == 0 and FILE[from] ~= FILE[to]
  local capKind = passing and 1 or (cap ~= 0 and (cap > 6 and cap - 6 or cap) or nil)
  local san = notation(pos, legal, count, want)
  make(pos, want)

  local taken = { copyList(state.taken and state.taken[1] or {}), copyList(state.taken and state.taken[2] or {}) }
  if capKind then taken[me][#taken[me] + 1] = capKind end
  -- a capture or a pawn move can never be undone: the positions before it cannot come back
  local seen = {}
  if pos.half ~= 0 and type(state.seen) == "table" then
    for k, n in pairs(state.seen) do seen[k] = n end
  end
  local nextLegal, nextCount = legalMoves(pos)
  local key = positionKey(pos, nextLegal, nextCount)
  seen[key] = (seen[key] or 0) + 1

  local next = { board = copyList(pos.b), turn = pos.turn, c = pos.c, ep = pos.ep, half = pos.half,
    count = (state.count or 0) + 1, taken = taken, seen = seen,
    last = { from = from, to = to, by = me, cap = capKind, passing = passing or nil,
      castle = (kind == 6 and abs(to - from) == 2) or nil, promo = PROMO_LETTER[promo] } }
  settle(next, pos, nextCount, key)
  if next.done and next.why == "mate" then san = san .. "#" elseif next.check then san = san .. "+" end
  local log = copyList(state.log or {})
  log[#log + 1] = san
  next.log = log
  return next
end

-- over, winner (1, 2 or nil for a draw), reason ("mate", "stalemate",
-- "repeat", "fifty" or "material")
function Chess.Over(state)
  if type(state) ~= "table" or not state.done then return false end
  return true, state.winner, state.why
end

-- How many positions there are after `depth` moves from this state.
function Chess.Perft(state, depth)
  depth = floor(tonumber(depth) or 0)
  if depth < 1 then return 1 end
  return perft(toPos(state), depth)
end

---------------------------------------------------------------------------
-- What the Game Hall core calls (the same four functions for every game)
---------------------------------------------------------------------------
-- The options a table carries, cleaned: { v = rules }.
function Chess.Options(opts)
  local v = type(opts) == "table" and tonumber(opts.v) or Chess.RULES
  if v < 1 then v = 1 elseif v > Chess.RULES then v = Chess.RULES end
  return { v = floor(v) }
end

function Chess.Open()
  return Chess.Start()
end

-- One move by `seat`, given as text. Returns the new state and the text to
-- remember, or nil and why not.
function Chess.Step(state, seat, text)
  if type(state) ~= "table" then return nil, "state" end
  if seat ~= state.turn then return nil, "turn" end
  local next, why = Chess.Apply(state, text)
  if not next then return nil, why end
  return next, text
end

Chess.Result = Chess.Over

---------------------------------------------------------------------------
-- The computer player: a fair club player. It looks a few moves ahead
-- (deeper along captures and checks), weighs the pieces and where they stand,
-- and only ever plays a legal move. One level.
--
-- Looking ahead takes longer than one frame of the game may, so the work is
-- cut in small pieces: Chess.Think gives a job, and each job:Work() does a few
-- thousandths of a second and says nil until it has the move. The Game Hall
-- core calls it once a frame (Games:CpuTurn). Chess.Choose does the same work
-- in one go (tests, and the core's way out when a job fails).
---------------------------------------------------------------------------
Chess.cpuDelay = 0.6         -- seconds before the computer starts on its move
Chess.DEPTH = 4              -- moves it looks ahead at most (each side's move counts as one)
Chess.NODES = 40000          -- positions it looks at for one move, at most
Chess.SLICE_MS = 4           -- thousandths of a second of thinking in one frame
Chess.SLICE_NODES = 1500     -- and never more positions than this in one frame
Chess.THINK_MS = 2500        -- thousandths of a second of thinking for one move, all frames together

local MATE, INF = 30000, 1000000

-- How good the position is for the player to move.
local function weigh(S, pos)
  local k = pos.k
  local kingAt = S.kingAt
  local score = pos.score + kingAt[1][k[1]] - kingAt[2][k[2]]
  if S.late then
    -- with a clear lead and little left: drive the other king to the edge and bring my own near
    local lead = pos.score
    if lead > 300 or lead < -300 then
      local a, b = k[1], k[2]
      local apart = abs(FILE[a] - FILE[b]) + abs(RANK[a] - RANK[b])
      if lead > 0 then score = score + 10 * EDGE[b] + 4 * (14 - apart)
      else score = score - 10 * EDGE[a] - 4 * (14 - apart) end
    end
  end
  return pos.turn == 1 and score or -score
end

-- The frame's time is up: stop here until the next frame.
local function pace(S)
  if S.hurry then S.stop = true; return end
  local clock = S.clock
  local late = S.nodes - S.sliceNodes >= Chess.SLICE_NODES
  if not late and clock then late = clock() - S.sliceAt >= Chess.SLICE_MS end
  if not late then return end
  if clock then S.spent = S.spent + (clock() - S.sliceAt) end
  coroutine.yield()
  -- (job:Work set sliceAt and sliceNodes again)
  if S.hurry or S.spent >= Chess.THINK_MS then S.stop = true end
end

local function visit(S)
  local n = S.nodes + 1
  S.nodes = n
  if n >= S.cap then S.stop = true; return end
  if S.paced and n % 64 == 0 then pace(S) end
end

-- Captures first, the biggest catch with the smallest piece; then the moves
-- that cut the search short at this depth before; then by where the piece
-- stands better.
local function rate(S, pos, list, n, ply)
  local b = pos.b
  local sign = pos.turn == 1 and 1 or -1
  local k1, k2 = S.killer1[ply], S.killer2[ply]
  local rated = {}
  for i = 1, n do
    local m = list[i]
    local from = m % 64 + 1
    local to = floor(m / 64) % 64 + 1
    local p, cap = b[from], b[to]
    local r
    if cap ~= 0 then
      r = 100000 + 10 * WORTH[cap > 6 and cap - 6 or cap] - WORTH[p > 6 and p - 6 or p]
    elseif m >= 4096 then
      r = 90000 + floor(m / 4096)
    elseif m == k1 then
      r = 80000
    elseif m == k2 then
      r = 70000
    else
      r = sign * (VAL[p][to] - VAL[p][from])
    end
    rated[i] = r
  end
  return rated
end

-- Bring the best-rated move of i..n to place i.
local function pick(list, rated, i, n)
  local best, where = rated[i], i
  for j = i + 1, n do
    if rated[j] > best then best, where = rated[j], j end
  end
  if where ~= i then
    list[i], list[where] = list[where], list[i]
    rated[i], rated[where] = rated[where], rated[i]
  end
  return list[i]
end

-- At the end of the look ahead: play out the captures, so a piece that is
-- about to be taken back is not counted as won.
local function quiet(S, pos, alpha, beta, ply)
  visit(S)
  if S.stop then return 0 end
  local stand = weigh(S, pos)
  if stand >= beta then return beta end
  if stand > alpha then alpha = stand end
  if ply >= S.deepest then return alpha end
  local list, n = gen(pos, true)
  if n == 0 then return alpha end
  local rated = rate(S, pos, list, n, ply)
  local me = pos.turn
  local them = 3 - me
  local b, k = pos.b, pos.k
  for i = 1, n do
    local m = pick(list, rated, i, n)
    make(pos, m)
    if attacked(b, k[me], them) then
      unmake(pos, m)
    else
      local score = -quiet(S, pos, -beta, -alpha, ply + 1)
      unmake(pos, m)
      if S.stop then return 0 end
      if score >= beta then return beta end
      if score > alpha then alpha = score end
    end
  end
  return alpha
end

local function search(S, pos, depth, alpha, beta, ply)
  local me = pos.turn
  local them = 3 - me
  local b, k = pos.b, pos.k
  local check = attacked(b, k[me], them)
  -- a check is looked at one move deeper: it may be the start of a mate
  if check and ply < S.deepest then depth = depth + 1 end
  if depth <= 0 then return quiet(S, pos, alpha, beta, ply) end
  visit(S)
  if S.stop then return 0 end
  local list, n = gen(pos)
  local rated = rate(S, pos, list, n, ply)
  local legal = 0
  for i = 1, n do
    local m = pick(list, rated, i, n)
    make(pos, m)
    if attacked(b, k[me], them) then
      unmake(pos, m)
    else
      legal = legal + 1
      local score
      if pos.half >= Chess.FIFTY then score = 0
      else score = -search(S, pos, depth - 1, -beta, -alpha, ply + 1) end
      unmake(pos, m)
      if S.stop then return 0 end
      if score >= beta then
        if b[floor(m / 64) % 64 + 1] == 0 and m < 4096 and S.killer1[ply] ~= m then
          S.killer2[ply] = S.killer1[ply]
          S.killer1[ply] = m
        end
        return beta
      end
      if score > alpha then alpha = score end
    end
  end
  if legal == 0 then return check and (ply - MATE) or 0 end
  return alpha
end

-- A few first moves, so two games do not start the same way.
local BOOK_FIRST = { "e2e4", "d2d4", "g1f3", "c2c4" }
local BOOK_REPLY = {
  e2e4 = { "e7e5", "c7c5", "e7e6" },
  d2d4 = { "d7d5", "g8f6" },
  g1f3 = { "d7d5", "g8f6" },
  c2c4 = { "e7e5", "g8f6" },
}

local function fromBook(state, random)
  local list
  if state.count == 0 and state.turn == 1 then
    list = BOOK_FIRST
  elseif state.count == 1 and type(state.last) == "table" then
    list = BOOK_REPLY[(Chess.Name(state.last.from) or "") .. (Chess.Name(state.last.to) or "")]
  end
  if not list then return nil end
  local pickAt = floor(tonumber(random(#list)) or 1)
  local text = list[pickAt < 1 and 1 or (pickAt > #list and #list or pickAt)]
  if Chess.Legal(state, text) then return text end
end

-- The whole of one move's thinking. Returns the move as text.
local function think(S)
  local pos, state = S.pos, S.state
  local moves, n = legalMoves(pos)
  if n == 0 then return nil end
  S.best = moves[1]
  if n == 1 then return encode(moves[1]) end
  -- mix the moves first, so that of two equally good ones not always the same is played
  local random = S.random
  for i = n, 2, -1 do
    local j = floor(tonumber(random(i)) or i)
    if j < 1 then j = 1 elseif j > i then j = i end
    moves[i], moves[j] = moves[j], moves[i]
  end
  local rated = rate(S, pos, moves, n, 0)
  for i = 1, n do pick(moves, rated, i, n) end
  S.best = moves[1]

  local seen = type(state.seen) == "table" and state.seen or {}
  for depth = 1, S.depth do
    local alpha, bestMove, bestScore = -INF, nil, -INF
    for i = 1, n do
      local m = moves[i]
      make(pos, m)
      local score
      local again = false
      if pos.half ~= 0 then
        local nextLegal, nextCount = legalMoves(pos)
        again = (seen[positionKey(pos, nextLegal, nextCount)] or 0) >= 1
      end
      if again or pos.half >= Chess.FIFTY then
        score = 0 -- a position that was there before counts as a draw: good when losing, bad when winning
      else
        score = -search(S, pos, depth - 1, -INF, -alpha, 1)
      end
      unmake(pos, m)
      if S.stop then break end
      if score > bestScore then
        bestScore, bestMove = score, m
        if score > alpha then alpha = score end
      end
    end
    -- the best move of the last depth is looked at first, so even a depth cut
    -- short only ever finds something better
    if bestMove then
      S.best, S.score, S.reached = bestMove, bestScore, depth
      for i = 1, n do
        if moves[i] == bestMove then table.remove(moves, i); break end
      end
      table.insert(moves, 1, bestMove)
    end
    if S.stop or bestScore >= MATE - 100 then break end
  end
  return encode(S.best)
end

-- How far the computer looks ahead at each level (none given: hard). On easy every third
-- move is any move at all, as a beginner plays.
Chess.levels = true
local LOOK = { easy = 1, normal = 2 }
local function slip(state, random, level)
  if level ~= "easy" or random(3) ~= 1 then return nil end
  local list = Chess.Moves(state)
  local m = list[math.max(1, math.min(#list, floor(tonumber(random(#list)) or 1)))]
  return m and m.text
end

local function newSearch(state, random, paced, level)
  local pos = toPos(state)
  -- little left on the board: the kings come out
  local heavy = 0
  for sq = 1, 64 do
    local p = pos.b[sq]
    local kind = p > 6 and p - 6 or p
    if kind == 2 or kind == 3 then heavy = heavy + 3 elseif kind == 4 then heavy = heavy + 5 elseif kind == 5 then heavy = heavy + 9 end
  end
  local late = heavy <= 20
  local clock = _G.debugprofilestop
  if type(clock) ~= "function" then clock = nil end
  return { pos = pos, state = state, random = random, paced = paced, late = late,
    kingAt = late and KING_AT.late or KING_AT.early, depth = LOOK[level] or Chess.DEPTH, cap = Chess.NODES,
    deepest = (LOOK[level] or Chess.DEPTH) + 12, nodes = 0, killer1 = {}, killer2 = {},
    clock = clock, spent = 0, sliceAt = 0, sliceNodes = 0 }
end

-- The move the computer plays for `seat` (or nil when it has none), in the
-- text form Step takes, worked out in one go. `random(n)` gives a whole number
-- from 1 to n (math.random by default).
function Chess.Choose(state, seat, random, level)
  if type(state) ~= "table" or seat ~= state.turn or state.done then return nil end
  random = random or math.random
  local book = fromBook(state, random) or slip(state, random, level)
  if book then return book end
  local S = newSearch(state, random, false, level)
  if not S.pos.k[1] or not S.pos.k[2] then return nil end
  return think(S)
end

-- The same, a few thousandths of a second at a time. Returns a job:
--   job:Work(hurry) -> the move as text once it is found, nil while it is
--   still thinking. With `hurry` it answers at once with the best move so far.
--   job.nodes: positions looked at; job.calls: how often Work ran.
function Chess.Think(state, seat, random, level)
  if type(state) ~= "table" or seat ~= state.turn or state.done then return nil end
  random = random or math.random
  local job = { calls = 0, nodes = 0 }
  local book = fromBook(state, random) or slip(state, random, level)
  if book then
    job.move = book
    function job:Work() self.calls = self.calls + 1; return self.move end
    return job
  end
  local S = newSearch(state, random, true, level)
  if not S.pos.k[1] or not S.pos.k[2] then return nil end
  local co = coroutine.create(think)
  function job:Work(hurry)
    self.calls = self.calls + 1
    if self.move then return self.move end
    S.hurry = hurry and true or false
    S.sliceNodes = S.nodes
    S.sliceAt = S.clock and S.clock() or 0
    local ok, text = coroutine.resume(co, S)
    self.nodes, self.depth = S.nodes, S.reached
    if not ok or coroutine.status(co) == "dead" then
      -- (a search that broke still leaves a legal move: the best so far)
      self.move = (ok and text) or (S.best and encode(S.best)) or nil
      self.failed = (not ok) and tostring(text) or nil
      return self.move
    end
    return nil
  end
  return job
end

if HSQ.Games and HSQ.Games.Register then HSQ.Games:Register(Chess) end
