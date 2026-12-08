-- The Chess screen of the Game Hall's game window. The rules and the computer
-- player live in Games\Chess.lua; this file only shows the table and passes on
-- what the player clicks. It plugs into the window with GameHall:AddScreen.
--
-- The look: the tavern board of Checkers (the same painted 8 x 8 picture), my
-- own side at the bottom, bone white against the guild's crimson. The pieces
-- are painted Warcraft figures (Media/Games, names in ART below); until that
-- art exists, and when the painted look is off, each piece is a plain disc with
-- its letter (K, Q, R, B, N, P: the letters of the move list).
--
-- Marked on the board: the piece in hand, the squares it can go to, the last
-- move, and a king in check. A pawn that reaches the far row opens a small
-- picker for the piece it becomes. Sounds and movement come from UI/RollFx.lua
-- (the game's own sound kits, no art): a piece slides to its square, a capture
-- rings and the taken piece fades, check sounds a horn, checkmate drops the
-- winner's banner. The "Game animations" box switches all of it off.
local _, HSQ = ...
local GameHall, Games, Chess = HSQ.GameHall, HSQ.Games, HSQ.Chess
local W, L, Util, Fx = HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.RollFx
if not (GameHall and GameHall.Kit and GameHall.AddScreen and Games and Chess) then return end
local Kit = GameHall.Kit

local SQ, PAD = Kit.SQ, Kit.PAD
local LETTER = { "P", "N", "B", "R", "Q", "K" }               -- chess notation, the same in every language
local ART = { "Pawn", "Knight", "Bishop", "Rook", "Queen", "King" }
local WORTH = { 1, 3, 3, 5, 9, 0 }                             -- the points chess players count pieces by
local PROMOTIONS = { "q", "r", "b", "n" }
local PROMO_KIND = { q = 5, r = 4, b = 3, n = 2 }
local MOVE_ROWS = 5                                            -- full moves shown in the list
local TRAY = 15                                                -- pieces a tray can hold (all but the king)

-- Painted art for a piece (HSQ.MediaData.games.chessWhiteKing, chessRedPawn,
-- ...), or nil while there is none or the painted look is off.
local function pieceArt(piece)
  local side, kind = Chess.Owner(piece), Chess.Kind(piece)
  if not side then return nil end
  return Kit.art((side == 1 and "chessWhite" or "chessRed") .. ART[kind])
end

-- One piece, drawn in the middle of `parent`: painted, or a disc with a letter.
local function newPiece(parent, size)
  local k = size / SQ
  local p = { piece = 0 }
  if size >= 30 then p.shadow = Kit.disc(parent, "ARTWORK", -3, 38 * k, 1.5 * k, -2.5 * k) end
  p.rim = Kit.disc(parent, "ARTWORK", -2, 38 * k)
  p.face = Kit.disc(parent, "ARTWORK", -1, 32 * k, 0, k)
  p.letter = parent:CreateFontString(nil, "ARTWORK", size >= 30 and "GameFontNormalLarge" or "GameFontNormalSmall")
  p.letter:SetPoint("CENTER", 0, k)
  p.art = parent:CreateTexture(nil, "ARTWORK", nil, 3)
  p.art:SetSize(size - 4 * k, size - 4 * k)
  p.art:SetPoint("CENTER", 0, k)

  function p:Set(piece, alpha)
    local side = Chess.Owner(piece)
    local on = side ~= nil
    local art = on and pieceArt(piece) or nil
    local flat = on and not art
    self.piece = on and piece or 0
    self.painted = art ~= nil
    if self.shadow then self.shadow:SetShown(flat) end -- (a painted figure stands on its own base)
    self.rim:SetShown(flat); self.face:SetShown(flat); self.letter:SetShown(flat)
    self.art:SetShown(art ~= nil)
    if not on then return end
    alpha = alpha or 1
    if self.shadow then self.shadow:SetVertexColor(HSQ.Skin:Role("shade", 0.45 * alpha)) end
    if art then
      self.art:SetTexture(art)
      self.art:SetAlpha(alpha)
      return
    end
    -- white is player 1 in chess; the checkers set keeps its colours red first
    local c = Kit.PIECES[side == 1 and 2 or 1]
    self.rim:SetVertexColor(c.rim[1], c.rim[2], c.rim[3], alpha)
    self.face:SetVertexColor(c.face[1], c.face[2], c.face[3], alpha)
    self.letter:SetText(LETTER[Chess.Kind(piece)])
    if side == 1 then
      self.letter:SetTextColor(0.22, 0.14, 0.07, alpha) -- fixed color: the letter on a white chess piece
    else
      self.letter:SetTextColor(1, 0.93, 0.80, alpha) -- fixed color: the letter on a red chess piece
    end
  end
  return p
end

-- A row of small pieces: what a player has taken.
local function tray(parent)
  local tr = CreateFrame("Frame", nil, parent)
  tr:SetSize(TRAY * 13, 16)
  tr.slots = {}
  for i = 1, TRAY do
    local slot = CreateFrame("Frame", nil, tr)
    slot:SetSize(14, 14)
    slot:SetPoint("LEFT", (i - 1) * 13, 0)
    slot.piece = newPiece(slot, 16)
    tr.slots[i] = slot
  end
  -- kinds: the pieces taken (1 pawn .. 5 queen); side: the player they belonged to
  function tr:Set(side, kinds)
    local list = {}
    for _, kind in ipairs(type(kinds) == "table" and kinds or {}) do
      if type(kind) == "number" and LETTER[kind] then list[#list + 1] = kind end
    end
    table.sort(list, function(a, b) return a > b end) -- the biggest catch first
    for i, slot in ipairs(self.slots) do
      local kind = list[i]
      slot.piece:Set(kind and (kind + (side == 1 and 0 or 6)) or 0)
    end
    self.count = math.min(#list, TRAY)
  end
  return tr
end

local function points(kinds)
  local sum = 0
  for _, kind in ipairs(type(kinds) == "table" and kinds or {}) do sum = sum + (WORTH[kind] or 0) end
  return sum
end

-- The sentence for how a game of chess ended (GameHall's resultText asks).
local function resultText(t, won, opp)
  local why = type(t.result) == "table" and t.result.why
  if why == "mate" then
    return won and string.format(L["Checkmate. %s's king has fallen. You win."], opp)
      or string.format(L["Checkmate. Your king has fallen. %s wins."], opp)
  elseif why == "stalemate" then
    return L["Stalemate. No one wins this battle."]
  elseif why == "repeat" then
    return L["The same position came up three times. The game is a draw."]
  elseif why == "fifty" then
    return L["50 moves without a capture or a pawn move. The game is a draw."]
  elseif why == "material" then
    return L["Neither side has the pieces left to mate. The game is a draw."]
  end
end

local function chessScreen(parent)
  local v = CreateFrame("Frame", nil, parent)
  v:SetAllPoints()
  local BOARD = SQ * 8 + PAD * 2
  local PANEL_X, PANEL_W = BOARD + 16, Kit.AREA_W - BOARD - 16
  local SIDE_NAME = { L["White"], L["Red"] }

  local board = CreateFrame("Frame", nil, v)
  board:SetSize(BOARD, BOARD)
  board:SetPoint("TOPLEFT", 0, 0)
  v.board = board
  local wood = board:CreateTexture(nil, "BACKGROUND")
  wood:SetAllPoints()
  wood:SetColorTexture(0.17, 0.10, 0.05, 1) -- fixed color: the board's wooden frame
  -- a thin gold line around the squares
  local function goldLine(point1, point2, horizontal)
    local t = Util.Crisp(board:CreateTexture(nil, "BORDER", nil, 2))
    t:SetColorTexture(HSQ.Skin:Role("trimLine"))
    t:SetPoint(point1, board, point1, (point1:find("LEFT") and PAD - 2 or -(PAD - 2)), (point1:find("TOP") and -(PAD - 2) or PAD - 2))
    t:SetPoint(point2, board, point2, (point2:find("LEFT") and PAD - 2 or -(PAD - 2)), (point2:find("TOP") and -(PAD - 2) or PAD - 2))
    if horizontal then t:SetHeight(1) else t:SetWidth(1) end
  end
  goldLine("TOPLEFT", "TOPRIGHT", true)
  goldLine("BOTTOMLEFT", "BOTTOMRIGHT", true)
  goldLine("TOPLEFT", "BOTTOMLEFT", false)
  goldLine("TOPRIGHT", "BOTTOMRIGHT", false)
  -- the painted board of Checkers: eight by eight squares, a light square top left
  local boardArt = Kit.art("board")
  if boardArt then
    local painted = board:CreateTexture(nil, "BORDER", nil, 0)
    painted:SetSize(SQ * 8, SQ * 8)
    painted:SetPoint("TOPLEFT", PAD, -PAD)
    painted:SetTexture(boardArt)
  end

  -- The squares. Cells keep their place on screen; which square of the game a
  -- cell shows depends on the side I play (my pieces are always at the bottom).
  local cells, cellOf = {}, {}
  v.cells = cells
  local function onCell(cell) v:Click(cell.square) end
  for r = 1, 8 do
    for c = 1, 8 do
      local cell = CreateFrame("Button", nil, board)
      cell:SetSize(SQ, SQ)
      cell:SetPoint("TOPLEFT", PAD + (c - 1) * SQ, -(PAD + (r - 1) * SQ))
      cell.row, cell.col = r, c
      local light = (r + c) % 2 == 0
      local tile = cell:CreateTexture(nil, "BACKGROUND")
      tile:SetAllPoints()
      if light then
        tile:SetColorTexture(0.91, 0.82, 0.63, boardArt and 0 or 1) -- fixed color: light board square
      else
        tile:SetColorTexture(0.47, 0.31, 0.17, boardArt and 0 or 1) -- fixed color: dark board square
      end
      cell.last = cell:CreateTexture(nil, "BORDER")
      cell.last:SetAllPoints()
      cell.last:SetColorTexture(1, 0.86, 0.38, 0.30) -- fixed color: last move mark on a board square
      cell.danger = cell:CreateTexture(nil, "BORDER", nil, 1)
      cell.danger:SetAllPoints()
      cell.danger:SetColorTexture(0.86, 0.12, 0.08, 0.55) -- fixed color: the square of a king in check
      cell.ring = Kit.disc(cell, "ARTWORK", -4, 44)
      cell.piece = newPiece(cell, SQ)
      cell.dotEdge = Kit.disc(cell, "OVERLAY", 0, 18)
      cell.dotEdge:SetVertexColor(0.10, 0.06, 0.02, 0.55) -- fixed color: edge of the dot on a square a piece can go to
      cell.dot = Kit.disc(cell, "OVERLAY", 1, 13)
      cell.dot:SetVertexColor(1, 0.84, 0.30, 1) -- fixed color: gold dot on a square a piece can go to
      -- the board's letters and numbers, small, in the corner of the edge squares
      if r == 8 or c == 1 then
        local function corner(point, x, y)
          local fs = cell:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
          fs:SetPoint(point, x, y)
          if light then
            fs:SetTextColor(0.47, 0.31, 0.17, 0.95) -- fixed color: a board letter on a light square
          else
            fs:SetTextColor(0.91, 0.82, 0.63, 0.95) -- fixed color: a board letter on a dark square
          end
          return fs
        end
        if r == 8 then cell.fileMark = corner("BOTTOMRIGHT", -2, 2) end
        if c == 1 then cell.rankMark = corner("TOPLEFT", 2, -2) end
      end
      local hl = cell:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      hl:SetColorTexture(1, 1, 1, 0.08)
      cell:SetScript("OnClick", onCell)
      cells[#cells + 1] = cell
    end
  end

  -- a piece on its way, and a taken piece fading out
  local function loose()
    local f = CreateFrame("Frame", nil, board)
    f:SetSize(SQ, SQ)
    local level = board.GetFrameLevel and board:GetFrameLevel()
    if type(level) == "number" then f:SetFrameLevel(level + 8) end
    f.piece = newPiece(f, SQ)
    f:Hide()
    return f
  end
  local mover, ghost = loose(), loose()
  v.mover, v.ghost = mover, ghost

  -- the promotion picker: four pieces to choose from, over the middle of the board
  local picker = CreateFrame("Frame", nil, board)
  picker:SetSize(4 * 52 + 20, 96)
  picker:SetPoint("CENTER", board, "CENTER", 0, 0)
  local pickerLevel = board.GetFrameLevel and board:GetFrameLevel()
  if type(pickerLevel) == "number" then picker:SetFrameLevel(pickerLevel + 12) end
  picker:EnableMouse(true)
  local pickerBack = picker:CreateTexture(nil, "BACKGROUND")
  pickerBack:SetAllPoints()
  pickerBack:SetColorTexture(HSQ.Skin:Role("panel"))
  for _, edge in ipairs({ "TOP", "BOTTOM" }) do
    local line = Util.Crisp(picker:CreateTexture(nil, "BORDER"))
    line:SetHeight(1)
    line:SetPoint(edge .. "LEFT"); line:SetPoint(edge .. "RIGHT")
    line:SetColorTexture(HSQ.Skin:Role("trimLine"))
  end
  local pickerTitle = picker:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  pickerTitle:SetPoint("TOP", 0, -10)
  pickerTitle:SetText(L["Promote your pawn"])
  pickerTitle:SetTextColor(HSQ.Skin:Role("chromeGold"))
  local PROMO_NAME = { q = L["Queen"], r = L["Rook"], b = L["Bishop"], n = L["Knight"] }
  picker.buttons = {}
  for i, letter in ipairs(PROMOTIONS) do
    local b = CreateFrame("Button", nil, picker)
    b:SetSize(48, 48)
    b:SetPoint("BOTTOMLEFT", 12 + (i - 1) * 52, 10)
    local back = b:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(HSQ.Skin:Role("highlight"))
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(HSQ.Skin:Role("buttonHover"))
    b.piece = newPiece(b, SQ)
    b.promo = letter
    b:SetScript("OnClick", function() v:Promote(letter) end)
    W.AttachHelp(b, PROMO_NAME[letter], L["Your pawn becomes this piece."])
    picker.buttons[letter] = b
  end
  picker:Hide()
  v.picker = picker

  -- the side panel: the other player on top, me at the bottom, like the board
  local theirs = Kit.plate(v, PANEL_W)
  theirs:SetPoint("TOPLEFT", PANEL_X, 0)
  local theirTray = tray(v)
  theirTray:SetPoint("TOPLEFT", PANEL_X + 2, -50)
  local mine = Kit.plate(v, PANEL_W)
  mine:SetPoint("TOPLEFT", PANEL_X, -(BOARD - 46))
  local myTray = tray(v)
  myTray:SetPoint("TOPLEFT", PANEL_X + 2, -(BOARD - 46 - 22))
  v.mine, v.theirs, v.myTray, v.theirTray = mine, theirs, myTray, theirTray
  local rule = Util.Crisp(v:CreateTexture(nil, "ARTWORK"))
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", PANEL_X, -72)
  rule:SetWidth(PANEL_W)
  rule:SetColorTexture(HSQ.Skin:Role("goldLine", 0.6))
  local head = W.Text(v, "", "GameFontNormalLarge", nil, true)
  head:SetPoint("TOPLEFT", PANEL_X + 2, -80)
  head:SetWidth(PANEL_W - 4)
  head:SetWordWrap(false)
  head:SetTextColor(Kit.roleColor(v, "heading"))
  local detail = Kit.wrapped(v)
  detail:SetPoint("TOPLEFT", PANEL_X + 2, -102)
  detail:SetWidth(PANEL_W - 4)
  detail:SetHeight(56)
  v.head, v.detail = head, detail

  -- the last moves in the short notation of chess books: number, white, red
  local rows = {}
  v.rows = rows
  for i = 1, MOVE_ROWS do
    local y = -(162 + (i - 1) * 14)
    local row = {}
    row.n = W.Text(v, "", "GameFontDisableSmall", "RIGHT")
    row.n:SetPoint("TOPLEFT", PANEL_X, y)
    row.n:SetWidth(26)
    row.white = W.Text(v, "", "GameFontHighlightSmall")
    row.white:SetPoint("TOPLEFT", PANEL_X + 32, y)
    row.white:SetWidth(84)
    row.dark = W.Text(v, "", "GameFontHighlightSmall")
    row.dark:SetPoint("TOPLEFT", PANEL_X + 120, y)
    row.dark:SetWidth(84)
    for _, fs in pairs(row) do fs:SetWordWrap(false) end
    rows[i] = row
  end
  local buttons = Kit.controls(v, math.floor((PANEL_W - 6) / 2), 2, true)
  v.buttons = buttons

  -- what the tutorial points at
  local listArea = CreateFrame("Frame", nil, v)
  listArea:SetPoint("TOPLEFT", PANEL_X, -160)
  listArea:SetSize(PANEL_W, MOVE_ROWS * 14 + 2)
  HSQ.Help:Anchor("games.chess.board", board)
  HSQ.Help:Anchor("games.chess.taken", theirs, theirTray)
  HSQ.Help:Anchor("games.chess.moves", listArea)

  -- What can be done right now, from the table and the piece in hand.
  local function situation(t)
    local s = { state = t.state, targets = {}, movable = {} }
    if type(s.state) ~= "table" or type(s.state.board) ~= "table" then s.state = Chess.Start() end
    s.seat = t.first and Games:Seat(t) or (t.host == Games.me and 1 or 2)
    s.flip = s.seat == 2 -- the dark side sees the board from its own end
    s.live = Games:Table() == t and t.status == "playing"
    s.myTurn = s.live and t.turn == Games.me
    if not s.myTurn then return s end
    s.moves = Chess.Moves(s.state)
    for _, m in ipairs(s.moves) do s.movable[m.from] = true end
    if v.sel and not s.movable[v.sel] then v.sel = nil end
    if v.sel then
      for _, m in ipairs(s.moves) do
        if m.from == v.sel then
          local list = s.targets[m.to]
          if not list then list = {}; s.targets[m.to] = list end
          list[#list + 1] = m
        end
      end
    end
    return s
  end

  local function send(t, text, square)
    v.sel, v.promoting = nil, nil
    picker:Hide()
    local ok, why = Games:Move(text)
    Games.Trace("click", tostring(square), "move", text, ok and "made" or ("REFUSED: " .. tostring(why)))
    -- a move that was not taken must not leave the old picture standing
    if not ok then v:Draw(t) end
  end

  -- (every click is written into the table's record, Games.Trace, with what came of it)
  function v:Click(square)
    local t = self.t
    if not t or not square then
      Games.Trace("click", tostring(square), t and "no square" or "the window has no table")
      return
    end
    local s = situation(t)
    if not s.myTurn then
      Games.Trace("click", square, "not my turn", Games.Brief(t), s.live and "" or "(not the live table)")
      return
    end
    local options = s.targets[square]
    if options then
      if #options == 1 then return send(t, options[1].text, square) end
      -- a pawn reaches the far row: ask which piece it becomes
      self.promoting = { from = self.sel, to = square }
      Games.Trace("click", square, "promotion: asking which piece")
    elseif s.movable[square] and self.sel ~= square then
      self.sel, self.promoting = square, nil
      Games.Trace("click", square, "piece picked up, seat", s.seat)
    else
      Games.Trace("click", square, "nothing to pick: seat", s.seat, "piece", tostring(s.state.board[square]),
        "in hand:", tostring(self.sel))
      self.sel, self.promoting = nil, nil
    end
    self:Draw(t)
  end

  -- The piece chosen in the promotion picker.
  function v:Promote(letter)
    local t, p = self.t, self.promoting
    if not t or not p or not PROMO_KIND[letter] then return end
    local from, to = Chess.Name(p.from), Chess.Name(p.to)
    if not from or not to then return end
    send(t, from .. to .. letter, p.to)
  end

  -- After checkmate: the skull on the loser's plate, the crown on the winner's.
  local function platesOf(t)
    local winner = t.result and t.result.winner
    if winner == Games.me then return mine, theirs, winner end
    return theirs, mine, winner
  end

  function v:Marks(t, still)
    local won, lost = platesOf(t)
    Fx.Skull(lost, still)
    Fx.Crown(won, still)
  end

  -- "Play again": banner, skull and crown go.
  function v:ClearFx()
    local banner = Fx.Banner(v)
    if banner then banner:Dismiss(true) end
    Fx.ClearMarks(mine); Fx.ClearMarks(theirs)
    Fx.Land(mover)
    ghost:Hide()
  end

  local function mated(t)
    return t.status == "ended" and type(t.result) == "table" and t.result.kind == "win" and t.result.why == "mate"
      and GameHall.cleared ~= t.id
  end

  -- The move has landed: the horn and the red square for a check, and for a
  -- checkmate the marks and the banner over the fallen king.
  function v:Landed(t, state)
    if GameHall:Shown() ~= t then return end
    if state.check then
      local king = cellOf[Chess.KingSquare(state, state.turn) or 0]
      Fx.Sound("check")
      if king then Fx.Flash(king, HSQ.Skin:Role("bad")) end
    end
    if mated(t) then
      self:Marks(t, false)
      local _, _, winner = platesOf(t)
      self.bannerId = t.id
      Fx.Winner(v, winner == Games.me and L["You"] or Kit.shown(winner), L["Checkmate. The king has fallen."])
    end
  end

  -- The last move, played out: the piece slides from its old square, a taken
  -- piece stays until it arrives and then fades.
  function v:Animate(t, state)
    local last = state.last
    local a, b = cellOf[last.from], cellOf[last.to]
    if not a or not b then return self:Landed(t, state) end
    local moved = state.board[last.to]
    local carried = last.promo and (last.by == 1 and 1 or 7) or moved -- a pawn until it arrives
    local taken = last.cap and (last.cap + (last.by == 1 and 6 or 0)) or nil
    local takenAt = last.passing and cellOf[last.to + (last.by == 1 and -8 or 8)] or b
    b.piece:Set(0)
    if taken and takenAt then takenAt.piece:Set(taken) end
    mover:ClearAllPoints()
    mover:SetPoint("TOPLEFT", a, "TOPLEFT", 0, 0)
    mover.piece:Set(carried)
    mover:Show()
    local count = #t.moves
    Fx.Slide(mover, (b.col - a.col) * SQ, -(b.row - a.row) * SQ, nil, function()
      mover:Hide()
      -- (a newer picture may already be on the board)
      if self.t ~= t or self.count ~= count then return end
      if taken and takenAt then
        takenAt.piece:Set(0)
        ghost:ClearAllPoints()
        ghost:SetPoint("TOPLEFT", takenAt, "TOPLEFT", 0, 0)
        ghost.piece:Set(taken)
        Fx.FadeOut(ghost, 0.35)
      end
      b.piece:Set(moved)
      Fx.Sound(taken and "capture" or "move")
      self:Landed(t, state)
    end)
  end

  function v:Draw(t)
    -- a move that came in since the last picture is played out; any other
    -- redraw (the window opening, a resync, the quiet look) shows where things stand
    local fresh = self.t == t and self.count ~= nil and #t.moves == self.count + 1
    if self.t ~= t or self.count ~= #t.moves then self.sel, self.promoting = nil, nil end
    Fx.Land(mover)
    self.t, self.count = t, #t.moves
    local me, opp = Games.me, Games:Opponent(t)
    local s = situation(t)
    local state = s.state
    local lastMove = type(state.last) == "table" and state.last or nil
    local checked = state.check and Chess.KingSquare(state, state.turn) or nil
    for sq in pairs(cellOf) do cellOf[sq] = nil end
    for _, cell in ipairs(cells) do
      -- row 1 is the top of the screen: rank 8 for white, rank 1 for the dark side
      local rank, file = 9 - cell.row, cell.col
      if s.flip then rank, file = cell.row, 9 - cell.col end
      local sq = (rank - 1) * 8 + file
      cell.square = sq
      cellOf[sq] = cell
      local piece = state.board[sq] or 0
      cell.piece:Set(piece)
      local inHand = self.sel == sq and piece ~= 0
      local target = s.targets[sq] ~= nil
      -- a ring around the piece in hand, and around a piece that can be taken
      cell.ring:SetShown(inHand or (target and piece ~= 0))
      if inHand then cell.ring:SetVertexColor(1, 0.96, 0.62, 1) -- fixed color: pick ring on the board
      elseif target then cell.ring:SetVertexColor(1, 0.76, 0.16, 0.95) end -- fixed color: ring on a piece that can be taken
      local dot = target and piece == 0
      cell.dot:SetShown(dot); cell.dotEdge:SetShown(dot)
      local wasLast = lastMove ~= nil and not self.sel and (lastMove.from == sq or lastMove.to == sq)
      cell.last:SetShown(wasLast)
      cell.danger:SetShown(checked == sq)
      -- (what is marked, as plain fields: the tests read them)
      cell.inHand, cell.target, cell.wasLast, cell.checked = inHand, target, wasLast, checked == sq
      if cell.fileMark then cell.fileMark:SetText(string.char(96 + file)) end
      if cell.rankMark then cell.rankMark:SetText(tostring(rank)) end
    end

    -- the promotion picker shows my own pieces
    local asking = s.myTurn and self.promoting ~= nil and self.sel == self.promoting.from
    if asking then
      for letter, b in pairs(picker.buttons) do b.piece:Set(PROMO_KIND[letter] + (s.seat == 1 and 0 or 6)) end
    else
      self.promoting = nil
    end
    picker:SetShown(asking)

    -- the plates: side, and who is ahead by the points chess players count
    local theirSeat = 3 - s.seat
    local taken = type(state.taken) == "table" and state.taken or {}
    local lead = points(taken[s.seat]) - points(taken[theirSeat])
    local known = t.first ~= nil
    local function sub(seat, ahead)
      if not known then return "" end
      return SIDE_NAME[seat] .. (ahead > 0 and (Kit.DOT .. "+" .. ahead) or "")
    end
    theirs:Set(opp, sub(theirSeat, -lead), s.live and t.turn == opp)
    mine:Set(me, sub(s.seat, lead), s.myTurn)
    theirTray:Set(s.seat, taken[theirSeat]) -- they hold my pieces
    myTray:Set(theirSeat, taken[s.seat])

    -- the move list: the last full moves
    local log = type(state.log) == "table" and state.log or {}
    local full = math.ceil(#log / 2)
    local first = math.max(1, full - MOVE_ROWS + 1)
    for i, row in ipairs(rows) do
      local n = first + i - 1
      local on = n <= full
      row.n:SetText(on and (n .. ".") or "")
      row.white:SetText(on and log[2 * n - 1] or "")
      row.dark:SetText(on and log[2 * n] or "")
    end
    if full == 0 then rows[1].white:SetText(L["No moves yet."]) end
    self.listed = { first = first, full = full }

    local h, d = Kit.words(t)
    if not d and s.live then
      if s.myTurn then
        if asking then d = L["Pick the piece your pawn becomes."]
        elseif state.check then d = L["Check! Your king is under attack."]
        elseif self.sel then d = L["Pick the square to move to."]
        else d = L["Pick one of your pieces, then the square it moves to."] end
      elseif t.cpu and Games:Thinking(t) then
        d = L["The computer is thinking."]
      elseif state.check then
        d = L["Check!"]
      else
        d = (s.seat == 1) and L["You play white."] or L["You play red."]
      end
    end
    head:SetText(h)
    detail:SetText(d or "")
    self.said = { head = h, detail = d or "", mine = sub(s.seat, lead), theirs = sub(theirSeat, -lead) }
    buttons:Show(t, v, PANEL_X, 238)

    -- the banner and the marks belong to one table's checkmate
    local mate = mated(t)
    local banner = Fx.Banner(v)
    if banner and banner.shown and (self.bannerId ~= t.id or not mate) then banner:Dismiss() end
    if not mate then
      Fx.ClearMarks(mine); Fx.ClearMarks(theirs)
    end
    if fresh and lastMove then
      self:Animate(t, state)
    elseif mate then
      self:Marks(t, true)
    end
  end
  return v
end

GameHall:AddScreen("chess", {
  build = chessScreen,
  icon = { "tower", "Ability_Mount_RidingHorse" },
  result = resultText,
  help = "games.chess",
  rules = {
    L["The dice decide who plays white, and white moves first. Pick a piece and the squares it can go to are marked. Only legal moves can be made."],
    L["Put the other king in check so that it cannot escape: that is checkmate, and you win. You may never leave your own king in check."],
    L["Castling: the king moves two squares toward a rook, and the rook jumps over it. Neither may have moved before. Not while in check, and not through or into check."],
    L["A pawn may take a pawn that just moved two squares past it, as if it had moved only one. A pawn that reaches the far row becomes a queen, rook, bishop or knight."],
    L["Draws: stalemate, the same position three times, 50 moves by each side with no capture and no pawn move, too few pieces to mate, or by agreement."],
  },
})
