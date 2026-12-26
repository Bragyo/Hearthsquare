-- The Game Hall: play a game with a guildmate or a friend.
--   * the section page: Play (start a game, invites, your game), Records, How to play
--   * the game window: its own movable frame with the Deathroll and Checkers screens
--     (a game with a screen of its own adds it with GameHall:AddScreen: UI/ChessScreen.lua)
-- Free play only. The rules, the tables and the fair dice live in Games\*.lua;
-- this file only shows them and passes on what the player clicks.
-- The checkers board and pieces are painted (Media/Games). When the painted
-- look is off they fall back to flat colours and the game's round mask texture.
local _, HSQ = ...
local GameHall = HSQ:NewModule("GameHall")
local MainWindow, W, L, Util = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Util
local Games = HSQ.Games

local GAP, TILE_H = 10, 52
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"
local QUESTION = ICONS .. "INV_Misc_QuestionMark"
local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- a plain round disc
local CROWN = "Interface\\GroupFrame\\UI-Group-LeaderIcon"
local TURN_SOUND = 3175 -- the map ping: short and soft

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or (ICONS .. fallback)
end

local function size(f)
  local w, h = f:GetWidth(), f:GetHeight()
  if type(w) ~= "number" or type(h) ~= "number" or w < 10 then return nil end
  return w, h
end

local function place(frame, parent, x, y, w, h)
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  frame:SetSize(math.max(10, w), math.max(10, h))
end

local function fill(list, parent, bottom)
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, bottom or 12)
end

-- Long "nothing here" notes wrap inside their list; in a short list they sit in the middle.
local function fitEmpty(list, width, middle)
  if not list.empty then return end
  if type(width) ~= "number" then width = list:GetWidth() end
  if type(width) ~= "number" then return end
  list.empty:SetWidth(math.max(40, width - 16))
  list.empty:SetWordWrap(true)
  if middle then
    list.empty:ClearAllPoints()
    list.empty:SetPoint("CENTER", 0, 0)
  end
end

local function wrapped(parent, font)
  local fs = W.Text(parent, "", font or "GameFontHighlightSmall")
  fs:SetWordWrap(true)
  fs:SetJustifyH("LEFT")
  fs:SetJustifyV("TOP")
  fs:SetSpacing(3)
  return fs
end

local function roleColor(parent, role)
  if HSQ.Skin then return HSQ.Skin:Color(parent, role) end
  return HSQ.Theme:Color(role)
end

-- 1000 -> "1,000"
local function num(n)
  n = math.floor(tonumber(n) or 0)
  local text = tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if text:sub(1, 1) == "," then text = text:sub(2) end
  return text
end

local function inCombat()
  return _G.InCombatLockdown ~= nil and _G.InCombatLockdown() and true or false
end

local GAME_ICONS = { deathroll = { "dice", "INV_Misc_Dice_01" }, checkers = { "crown", "INV_Misc_Dice_02" } }

-- A game kept in its own file adds what the Game Hall needs to show it:
--   GameHall:AddScreen(id, {
--     build = function(area) return screen end,  -- a frame with :Draw(t) and .buttons (see checkersScreen)
--     icon = { "skin icon", "game icon" },        -- the Hearthsquare look's icon, and the game's own
--     result = function(t, won, opp) return text end,  -- the sentence for how it ended (nil: the common ones)
--     rules = { paragraphs },                     -- How to play
--     help = key,                                 -- the topic the window's question mark opens
--   })
GameHall.SCREENS = {}
function GameHall:AddScreen(id, def)
  if type(id) ~= "string" or type(def) ~= "table" or type(def.build) ~= "function" then return end
  self.SCREENS[id] = def
  if type(def.icon) == "table" then GAME_ICONS[id] = def.icon end
end

local function gameIcon(id)
  local g = GAME_ICONS[id]
  local paint = W.Thing(id)
  if paint then return paint end
  return g and icon(g[1], g[2]) or QUESTION
end

local function gameName(id)
  local g = Games.GAMES[id]
  return g and L[g.label] or tostring(id)
end

-- A name as the player sees it: the computer has a word, not a name.
local function shown(name)
  if name == Games.CPU then return L["Computer"] end
  return name
end

local function classOf(name)
  if name == HSQ.Members.me and _G.UnitClass then
    local _, file = _G.UnitClass("player")
    if type(file) == "string" and not Util.IsSecret(file) then return file end
  end
  local m = HSQ.Members:Get(name)
  return m and m.class or nil
end

-- A rich row about a player: class icon and class-coloured name.
local function person(row, name, class)
  if type(name) == "string" and name ~= "" then row.menuName = name end -- right-click: the name menu
  class = class or classOf(name)
  local MC = HSQ.MemberCard
  if class and MC then
    row.setIcon = function(tex) MC.ClassIcon(tex, class) end
    local c = _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[class]
    if c then row.color = { c.r, c.g, c.b } end
  else
    row.icon = icon("people", "INV_Misc_GroupNeedMore")
  end
  return row
end

local function tally(rec)
  return string.format(L["%d won, %d lost"], rec.w, rec.l)
end

---------------------------------------------------------------------------
-- Words for how a game ended
---------------------------------------------------------------------------
-- The full sentence shown in the game window.
local function resultText(t)
  local r = t.result
  if type(r) ~= "table" then return "" end
  local me, opp = Games.me, shown(Games:Opponent(t))
  -- a game with its own screen has its own words for its own endings
  local own = GameHall.SCREENS[t.game]
  if own and own.result and (r.kind == "win" or r.kind == "draw") and r.why ~= "agreed" then
    local text = own.result(t, r.winner == me, opp)
    if text then return text end
  end
  if r.kind == "win" then
    local won = r.winner == me
    if t.game == "deathroll" then
      return won and string.format(L["%s rolled 1. You win."], opp) or string.format(L["You rolled 1. %s wins."], opp)
    end
    if r.why == "pieces" then
      return won and string.format(L["%s has no pieces left. You win."], opp)
        or string.format(L["You have no pieces left. %s wins."], opp)
    end
    return won and string.format(L["%s cannot move. You win."], opp) or string.format(L["You cannot move. %s wins."], opp)
  elseif r.kind == "resign" then
    return r.winner == me and string.format(L["%s resigned. You win."], opp) or string.format(L["You resigned. %s wins."], opp)
  elseif r.kind == "draw" then
    return r.why == "agreed" and L["You agreed on a draw."] or L["40 moves without progress. The game is a draw."]
  elseif r.kind == "void" then
    return r.by == opp and string.format(L["%s's dice did not match what was sealed. The game is void."], opp)
      or L["The sealed dice did not match. The game is void."]
  end
  if r.why == "broken" then return L["The two copies of the game no longer matched. It was closed with no winner."] end
  if r.why == "gone" then return string.format(L["%s no longer has this game. It was closed with no winner."], opp) end
  return L["Nobody moved for 30 minutes. The game was closed with no winner."]
end

-- One or two words above it.
local function resultHead(t)
  local key = Games.Outcome(t)
  if key == "w" then return L["You win"] end
  if key == "l" then return L["You lose"] end
  if key == "d" then return L["Draw"] end
  if key == "u" then return L["Unfinished"] end
  return L["Void"]
end

-- One short line for the page and for chat.
local function resultLine(t)
  local key, opp, game = Games.Outcome(t), shown(Games:Opponent(t)), gameName(t.game)
  if key == "w" then return string.format(L["You beat %s at %s."], opp, game) end
  if key == "l" then return string.format(L["%s beat you at %s."], opp, game) end
  if key == "d" then return string.format(L["You and %s drew at %s."], opp, game) end
  if key == "u" then return string.format(L["Your game with %s was left unfinished."], opp) end
  return string.format(L["Your game with %s was void."], opp)
end

local function inviteProblem(why, name)
  if why == "offline" then return string.format(L["%s is offline."], name) end
  if why == "busy" then return L["Finish your game before starting another."] end
  if why == "waiting" then return L["You already have an invite waiting for an answer."] end
  if why == "stranger" then return L["You can only invite guildmates and friends."] end
  if why == "off" then return L["Messaging is turned off, so invites cannot be sent."] end
  return L["Invites cannot be sent right now."]
end

---------------------------------------------------------------------------
-- Notices. Nothing is shown or played during combat: it waits until after.
---------------------------------------------------------------------------
local waiting = {}

local function later(fn)
  if inCombat() then waiting[#waiting + 1] = fn else fn() end
end

local function say(text)
  later(function() HSQ:Print(text) end)
end

-- button (optional): { text =, onClick = }, the notice's one button
local function toast(title, text, texture, onClick, button)
  later(function()
    local Notify = HSQ.Notify
    if Notify and Notify.Show then
      Notify:Show({ title = title, text = text, icon = texture, onClick = onClick, button = button })
    end
  end)
end

-- for the Party Deathroll window (UI/PartyRoll.lua): the same notices, held in a fight
GameHall.Later, GameHall.Toast = later, toast

local function turnSound()
  if inCombat() or HSQ.Settings:Get("townSound") == false then return end
  HSQ.PlaySound(TURN_SOUND)
end

---------------------------------------------------------------------------
-- The game window: pieces shared by both screens
---------------------------------------------------------------------------
local WIN_W, WIN_H = 660, 520
local AREA_W, AREA_H = 600, 392 -- the room a game's screen is laid out for
local win

local function disc(parent, layer, sub, diameter, x, y)
  local t = parent:CreateTexture(nil, layer, nil, sub)
  t:SetTexture(DISC)
  t:SetSize(diameter, diameter)
  t:SetPoint("CENTER", x or 0, y or 0)
  return t
end

-- A player's name plate: class icon, name, one small line, and a gold bar
-- while it is their turn.
local function plate(parent, width)
  local p = CreateFrame("Frame", nil, parent)
  p:SetSize(width, 46)
  p.band = p:CreateTexture(nil, "BACKGROUND")
  p.band:SetAllPoints()
  p.bar = p:CreateTexture(nil, "BORDER")
  p.bar:SetPoint("TOPLEFT"); p.bar:SetPoint("BOTTOMLEFT")
  p.bar:SetWidth(4)
  p.bar:SetColorTexture(HSQ.Skin:Role("wash", 1))
  p.icon = p:CreateTexture(nil, "ARTWORK")
  p.icon:SetSize(32, 32)
  p.icon:SetPoint("LEFT", 12, 0)
  p.name = W.Text(p, "", "GameFontNormal")
  p.name:SetPoint("TOPLEFT", p.icon, "TOPRIGHT", 8, -2)
  p.name:SetPoint("RIGHT", p, "RIGHT", -6, 0)
  p.name:SetWordWrap(false)
  p.sub = W.Text(p, "", "GameFontDisableSmall")
  p.sub:SetPoint("BOTTOMLEFT", p.icon, "BOTTOMRIGHT", 8, 2)
  p.sub:SetPoint("RIGHT", p, "RIGHT", -6, 0)
  p.sub:SetWordWrap(false)
  function p:Set(name, sub, active)
    local class = classOf(name)
    if HSQ.MemberCard then HSQ.MemberCard.ClassIcon(self.icon, class) else self.icon:SetTexture(QUESTION) end
    self.icon:SetDesaturated(false) -- grey only while the Deathroll screen marks a loser
    self.name:SetText(name == Games.me and L["You"] or shown(name) or "")
    self.sub:SetText(sub or "")
    self.band:SetColorTexture(HSQ.Skin:Role("goldLine", active and 0.26 or 0.09))
    self.bar:SetShown(active and true or false)
  end
  return p
end

-- The buttons under a game: which ones show depends on where the table stands.
--   again, accept, decline, draw, resign, unfinished ("Call it off"), leave, close
local function controls(parent, width, perRow, withAgain)
  local c = { list = {} }
  local function add(key, text, style, fn)
    local b = W.Button(parent, text, width, fn, style)
    b:Hide()
    c[key] = b
    c.list[#c.list + 1] = b
  end
  if withAgain then add("again", L["Play again"], "crimson", function() GameHall:PlayAgain() end) end
  add("accept", L["Accept draw"], "stone", function() Games:AnswerDraw(true) end)
  add("decline", L["Decline"], "stone", function() Games:AnswerDraw(false) end)
  add("draw", L["Offer a draw"], "stone", function() GameHall:OfferDraw() end)
  add("resign", L["Resign"], "stone", function() GameHall:AskResign() end)
  add("unfinished", L["Call it off"], "stone", function() GameHall:AskClose() end)
  W.AttachHelp(c.unfinished, L["Call it off"], L["Nobody has moved for 30 minutes. This closes the game with no winner."])
  add("leave", L["Leave table"], "stone", function() Games:Resign() end)
  add("close", L["Close"], "stone", function() GameHall:Close() end)

  -- Show the buttons this table needs, in rows from (x, y) of `anchor`'s top left.
  function c:Show(t, anchor, x, y)
    local want = {}
    local live = Games:Table() == t
    if not live then
      want.again, want.close = Games:Table() == nil and Games:Outgoing() == nil, true
    elseif t.status == "sealing" then
      want.leave = true
    else
      local opp = Games:Opponent(t)
      if t.draw == opp then
        want.accept, want.decline = true, true
      elseif Games.GAMES[t.game].draws and not t.cpu then
        want.draw = true
      end
      want.resign = true
      want.unfinished = Games:CanClose()
    end
    local n = 0
    for _, b in ipairs(self.list) do
      local on = false
      for key, yes in pairs(want) do
        if yes and self[key] == b then on = true end
      end
      b:SetShown(on)
      if on then
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", anchor, "TOPLEFT", x + (n % perRow) * (width + 6), -(y + math.floor(n / perRow) * 30))
        n = n + 1
      end
    end
    if self.draw then
      local at = Games:Table()
      local offered = at and at.draw == Games.me
      self.draw:SetEnabledWhy(live and Games:CanOfferDraw(), offered and L["Your draw offer is waiting for an answer."] or L["You offered a draw a moment ago. Play a few more moves first."])
    end
    return math.ceil(n / perRow) * 30
  end
  return c
end

-- The two lines every screen has: a headline (whose turn, or how it ended)
-- and a sentence under it.
local function words(t)
  local me, opp = Games.me, Games:Opponent(t)
  if t.status == "ended" then
    local detail = resultText(t)
    if GameHall.status then detail = detail .. "\n" .. GameHall.status end
    return resultHead(t), detail
  end
  if t.status == "sealing" then
    return L["Sealing the dice"], string.format(L["Waiting for %s."], shown(opp))
  end
  local head = t.turn == me and L["Your turn"] or string.format(L["%s's turn"], shown(opp))
  local detail
  if t.draw == opp then
    detail = string.format(L["%s offers a draw."], shown(opp))
  elseif t.draw == me then
    detail = L["Draw offered. Waiting for an answer."]
  elseif not Games:Online(opp) then
    detail = string.format(L["%s is offline. The game waits for them."], shown(opp))
  end
  return head, detail
end

---------------------------------------------------------------------------
-- Deathroll screen
---------------------------------------------------------------------------
-- The big number of a Deathroll (both kinds): a shaded panel with a caption,
-- the number in the title font, a headline, two dice and the fall bar.
-- Returns the panel with .caption, .number, .head, .spin, .dice, .fall.
function GameHall.NumberPanel(parent, width)
  local panel = CreateFrame("Frame", nil, parent)
  panel:SetSize(width, 176)
  local shade = panel:CreateTexture(nil, "BACKGROUND")
  shade:SetAllPoints()
  shade:SetColorTexture(HSQ.Skin:Role("zebra", 0.12))
  for _, edge in ipairs({ "TOP", "BOTTOM" }) do
    local line = Util.Crisp(panel:CreateTexture(nil, "BORDER"))
    line:SetHeight(1)
    line:SetPoint(edge .. "LEFT"); line:SetPoint(edge .. "RIGHT")
    line:SetColorTexture(HSQ.Skin:Role("goldLine", 0.75))
  end
  local caption = W.Text(panel, "", "GameFontNormalSmall", "CENTER")
  caption:SetPoint("TOP", 0, -14)
  local number = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
  number:SetFont(HSQ.Skin:TitleFont(), 64, "") -- digits only, so the title face is safe in every language
  number:SetPoint("CENTER", 0, 4)
  number:SetTextColor(roleColor(panel, "heading"))
  local head = W.Text(panel, "", "GameFontNormalLarge", "CENTER", true)
  head:SetPoint("BOTTOM", 0, 12)
  head:SetTextColor(roleColor(panel, "heading"))

  -- the roll animations: the number spins, the dice tumble, the bar falls
  local Fx = HSQ.RollFx
  panel.caption, panel.number, panel.head = caption, number, head
  panel.spin = Fx.Number(number, num)
  panel.dice = Fx.Dice(panel, 24)
  panel.dice:SetPoint("RIGHT", panel, "RIGHT", -12, 6)
  panel.fall = Fx.FallBar(panel, 200)
  panel.fall:SetPoint("BOTTOM", 0, 40)
  return panel
end

local function deathrollScreen(parent)
  local v = CreateFrame("Frame", nil, parent)
  v:SetAllPoints()
  local LEFT_W = 344

  local mine = plate(v, 167)
  mine:SetPoint("TOPLEFT", 0, 0)
  local theirs = plate(v, 167)
  theirs:SetPoint("TOPLEFT", 177, 0)

  -- the number to roll under
  local panel = GameHall.NumberPanel(v, LEFT_W)
  panel:SetPoint("TOPLEFT", 0, -58)
  local caption, head = panel.caption, panel.head
  local Fx = HSQ.RollFx
  local spin, dice, fall = panel.spin, panel.dice, panel.fall
  v.fx = { spin = spin, dice = dice, fall = fall, panel = panel, mine = mine, theirs = theirs }

  local roll = W.Button(v, L["Roll"], 180, function()
    local t = GameHall:Shown()
    if t and t.status == "ended" then GameHall:PlayAgain() else Games:Move() end
  end, "crimson")
  roll:SetHeight(30)
  roll:SetPoint("TOPLEFT", (LEFT_W - 180) / 2, -246)
  local detail = wrapped(v)
  detail:SetJustifyH("CENTER")
  detail:SetPoint("TOPLEFT", 0, -286)
  detail:SetWidth(LEFT_W)
  local buttons = controls(v, 110, 3, false)
  v.buttons = buttons

  -- the rolls so far, newest at the bottom
  local heading = W.Text(v, L["Rolls so far"], "GameFontNormal")
  heading:SetPoint("TOPLEFT", LEFT_W + 16, -2)
  local list = W.List(v, { { key = "who", label = "Player", width = 84 }, { key = "roll", label = "Roll", width = 136 } }, 18)
  list:SetPoint("TOPLEFT", LEFT_W + 14, -24)
  list:SetSize(AREA_W - LEFT_W - 14, AREA_H - 24)
  list.stickToBottom = true
  list.emptyText = L["No rolls yet."]

  -- After a 1: the skull on the loser's plate (greyed), the crown on the winner's.
  local function platesOf(t)
    local winner = t.result and t.result.winner
    if winner == Games.me then return mine, theirs, winner end
    return theirs, mine, winner
  end

  function v:Marks(t, still)
    local won, lost = platesOf(t)
    Fx.Skull(lost, still)
    Fx.Crown(won, still)
    lost.icon:SetDesaturated(true)
  end

  -- The last roll landed on 1: shake, flash, marks and the winner's banner.
  function v:Landed(t)
    if GameHall:Shown() ~= t or GameHall.cleared == t.id then return end
    Fx.Shake(panel)
    Fx.Flash(panel, HSQ.Skin:Role("bad"))
    Fx.Sound("out")
    self:Marks(t, false)
    local _, _, winner = platesOf(t)
    self.bannerId = t.id
    Fx.Winner(v, winner == Games.me and L["You"] or shown(winner), resultText(t), panel)
  end

  -- "Play again": banner, skull and crown go.
  function v:ClearFx()
    local banner = Fx.Banner(v)
    if banner then banner:Dismiss(true) end
    Fx.ClearMarks(mine); Fx.ClearMarks(theirs)
    mine.icon:SetDesaturated(false); theirs.icon:SetDesaturated(false)
  end

  function v:Draw(t)
    local me, opp = Games.me, Games:Opponent(t)
    local state = type(t.state) == "table" and t.state or nil
    local playing = t.status == "playing"
    local first = t.first
    mine:Set(me, first and (first == me and L["Rolls first"] or L["Rolls second"]) or "", playing and t.turn == me)
    theirs:Set(opp, first and (first == opp and L["Rolls first"] or L["Rolls second"]) or "", playing and t.turn == opp)

    local rows = {}
    for _, r in ipairs(state and state.rolls or {}) do
      local who = Games:SeatName(t, r.p)
      rows[#rows + 1] = { who = who == me and L["You"] or shown(who), roll = string.format(L["rolled %s of %s"], num(r.v), num(r.of)) }
    end
    list:SetData(rows)

    local h, d = words(t)
    head:SetText(h)
    local rolls = state and state.rolls or {}
    local lastRoll = rolls[#rolls]
    local start = (state and state.max) or (t.opt and t.opt.n) or 0
    local value
    if t.status == "ended" then
      caption:SetText(lastRoll and L["Last roll"] or L["Starting number"])
      value = lastRoll and lastRoll.v or (t.opt and t.opt.n) or 0
    elseif playing and state then
      caption:SetText(L["Roll from 1 to"])
      value = state.ceiling
    else
      caption:SetText(L["Starting number"])
      value = t.opt and t.opt.n or 0
    end
    detail:SetText(d or L["Whoever rolls 1 loses."])

    -- A roll that just came in plays its animation; any other redraw (the
    -- window opening, a resync, the quiet look) shows where things stand.
    local fresh = GameHall.fresh == t.id and self.seenId == t.id and #rolls == (self.seenCount or 0) + 1
      and lastRoll ~= nil
    if GameHall.fresh == t.id then GameHall.fresh = nil end
    self.seenId, self.seenCount = t.id, #rolls
    local rolledOne = t.status == "ended" and type(t.result) == "table" and t.result.kind == "win"
      and lastRoll ~= nil and lastRoll.v == 1 and GameHall.cleared ~= t.id
    local banner = Fx.Banner(v)
    if banner and banner.shown and (self.bannerId ~= t.id or not rolledOne) then banner:Dismiss() end
    if not rolledOne then
      Fx.ClearMarks(mine); Fx.ClearMarks(theirs)
    end
    if fresh then
      dice:Roll(Fx.SPIN_TIME)
      fall:Set(value, start, true)
      local landed = rolledOne and function() self:Landed(t) end or nil
      spin:Spin(value, lastRoll.of, landed)
    else
      if spin:Busy() ~= value then spin:Set(value) end
      if fall:Busy() ~= Fx.Fraction(value, start) then fall:Set(value, start, false) end
      -- the marks wait while the last roll is still spinning in
      if rolledOne and spin:Busy() == nil then self:Marks(t, true) end
    end

    local ended = t.status == "ended"
    roll:SetText(ended and L["Play again"] or L["Roll"])
    if ended then
      roll:SetEnabledWhy(Games:Table() == nil and Games:Outgoing() == nil, L["Finish your game before starting another."])
    else
      roll:SetEnabledWhy(playing and t.turn == me, playing and L["Wait for your turn."] or L["The game is not running."])
    end
    buttons:Show(t, v, 0, AREA_H - 26)
  end
  return v
end

---------------------------------------------------------------------------
-- Checkers screen
---------------------------------------------------------------------------
local SQ, PAD = 46, 5
-- Painted art for the board and the pieces; nil when the painted look is off.
local PIECE_ART = { { "dark", "darkKing" }, { "light", "lightKing" } } -- red, white
local function gameArt(name)
  local media = HSQ.MediaData
  local file = media and media.games and media.games[name]
  if file and HSQ.Skin and HSQ.Skin:Enabled() then return media.root .. file end
end
local function pieceArt(side, king)
  local names = PIECE_ART[side]
  return names and gameArt(names[king and 2 or 1])
end
local PIECES = {
  { rim = { 0.34, 0.05, 0.04 }, face = { 0.68, 0.14, 0.10 }, ridge = { 0.50, 0.08, 0.06 } }, -- fixed color: checkers piece, red (moves first)
  { rim = { 0.56, 0.48, 0.35 }, face = { 0.96, 0.92, 0.82 }, ridge = { 0.80, 0.74, 0.60 } }, -- fixed color: checkers piece, white
}
local SIDE_NAME = { L["Red"], L["White"] }

-- A row of twelve small discs: the pieces a player has captured.
local function tray(parent)
  local tr = CreateFrame("Frame", nil, parent)
  tr:SetSize(12 * 15, 16)
  tr.discs = {}
  for i = 1, 12 do
    local rim = tr:CreateTexture(nil, "ARTWORK", nil, 0)
    rim:SetTexture(DISC)
    rim:SetSize(14, 14)
    rim:SetPoint("LEFT", (i - 1) * 15, 0)
    local face = tr:CreateTexture(nil, "ARTWORK", nil, 1)
    face:SetTexture(DISC)
    face:SetSize(10, 10)
    face:SetPoint("CENTER", rim, "CENTER", 0, 0.5)
    tr.discs[i] = { rim = rim, face = face }
  end
  function tr:Set(side, count)
    local c = PIECES[side]
    local art = pieceArt(side, false)
    for i, d in ipairs(self.discs) do
      local on = i <= count
      d.rim:SetShown(on); d.face:SetShown(on and not art)
      if on and art then
        d.rim:SetTexture(art)
        d.rim:SetVertexColor(1, 1, 1, 1)
      elseif on then
        d.rim:SetTexture(DISC)
        d.rim:SetVertexColor(c.rim[1], c.rim[2], c.rim[3], 1)
        d.face:SetVertexColor(c.face[1], c.face[2], c.face[3], 1)
      end
    end
  end
  return tr
end

local function checkersScreen(parent)
  local Checkers = HSQ.Checkers
  local v = CreateFrame("Frame", nil, parent)
  v:SetAllPoints()
  v.path = {}
  local BOARD = SQ * 8 + PAD * 2
  local PANEL_X, PANEL_W = BOARD + 16, AREA_W - BOARD - 16

  local board = CreateFrame("Frame", nil, v)
  board:SetSize(BOARD, BOARD)
  board:SetPoint("TOPLEFT", 0, 0)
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
  -- the painted board: eight by eight squares from edge to edge, a light square top left
  local boardArt = gameArt("board")
  if boardArt then
    local painted = board:CreateTexture(nil, "BORDER", nil, 0)
    painted:SetSize(SQ * 8, SQ * 8)
    painted:SetPoint("TOPLEFT", PAD, -PAD)
    painted:SetTexture(boardArt)
  end

  -- The squares. Cells keep their place on screen; which square of the game a
  -- cell shows depends on the side I play (my pieces are always at the bottom).
  local cells = {}
  v.cells = cells
  local function onCell(cell) v:Click(cell.square) end
  for r = 1, 8 do
    for c = 1, 8 do
      local x, y = PAD + (c - 1) * SQ, -(PAD + (r - 1) * SQ)
      if (r + c) % 2 == 0 then
        local light = board:CreateTexture(nil, "BORDER", nil, -1)
        light:SetSize(SQ, SQ)
        light:SetPoint("TOPLEFT", x, y)
        light:SetColorTexture(0.91, 0.82, 0.63, 1) -- fixed color: light board square
      else
        local cell = CreateFrame("Button", nil, board)
        cell:SetSize(SQ, SQ)
        cell:SetPoint("TOPLEFT", x, y)
        cell.row, cell.col = r, c
        local dark = cell:CreateTexture(nil, "BACKGROUND")
        dark:SetAllPoints()
        dark:SetColorTexture(0.47, 0.31, 0.17, boardArt and 0 or 1) -- fixed color: dark board square
        cell.last = cell:CreateTexture(nil, "BORDER")
        cell.last:SetAllPoints()
        cell.last:SetColorTexture(1, 0.86, 0.38, 0.24) -- fixed color: last move mark on a board square
        cell.ring = disc(cell, "ARTWORK", -4, 44)
        cell.shadow = disc(cell, "ARTWORK", -3, 38, 1.5, -2.5)
        cell.rim = disc(cell, "ARTWORK", -2, 38)
        cell.face = disc(cell, "ARTWORK", -1, 32, 0, 1)
        cell.ridge = disc(cell, "ARTWORK", 0, 22, 0, 1)
        cell.top = disc(cell, "ARTWORK", 1, 17, 0, 1)
        cell.crown = cell:CreateTexture(nil, "ARTWORK", nil, 2)
        cell.crown:SetTexture(CROWN)
        cell.crown:SetSize(20, 20)
        cell.crown:SetPoint("CENTER", 0, 1)
        cell.art = cell:CreateTexture(nil, "ARTWORK", nil, 3)
        cell.art:SetSize(SQ - 6, SQ - 6)
        cell.art:SetPoint("CENTER", 0, 1)
        cell.art:Hide()
        cell.dotEdge = disc(cell, "OVERLAY", 0, 18)
        cell.dotEdge:SetVertexColor(0.10, 0.06, 0.02, 0.55) -- fixed color: edge of the dot on a checkers piece
        cell.dot = disc(cell, "OVERLAY", 1, 13)
        cell.dot:SetVertexColor(1, 0.84, 0.30, 1) -- fixed color: gold dot on a checkers piece
        local hl = cell:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.08)
        cell:SetScript("OnClick", onCell)
        cells[#cells + 1] = cell
      end
    end
  end

  -- ring: "pick" (the piece in hand), "must" (has to capture), nil
  local function paint(cell, piece, alpha, ring)
    local side = Checkers.Owner(piece)
    local on = side ~= nil
    local art = on and pieceArt(side, Checkers.IsKing(piece)) or nil
    local flat = on and not art
    cell.shadow:SetShown(on); cell.rim:SetShown(flat); cell.face:SetShown(flat)
    cell.ridge:SetShown(flat); cell.top:SetShown(flat)
    cell.crown:SetShown(flat and Checkers.IsKing(piece))
    cell.art:SetShown(art ~= nil)
    cell.ring:SetShown(on and ring ~= nil)
    if not on then return end
    local c = PIECES[side]
    alpha = alpha or 1
    if art then
      cell.art:SetTexture(art)
      cell.art:SetAlpha(alpha)
    end
    cell.shadow:SetVertexColor(HSQ.Skin:Role("shade", 0.45 * alpha))
    cell.rim:SetVertexColor(c.rim[1], c.rim[2], c.rim[3], alpha)
    cell.face:SetVertexColor(c.face[1], c.face[2], c.face[3], alpha)
    cell.ridge:SetVertexColor(c.ridge[1], c.ridge[2], c.ridge[3], alpha)
    cell.top:SetVertexColor(c.face[1], c.face[2], c.face[3], alpha)
    cell.crown:SetAlpha(alpha)
    if ring == "pick" then cell.ring:SetVertexColor(1, 0.96, 0.62, 1) -- fixed color: pick ring on the board
    elseif ring == "must" then cell.ring:SetVertexColor(1, 0.76, 0.16, 0.95) end -- fixed color: must-jump ring on the board
  end

  -- the side panel: the other player on top, me at the bottom, like the board
  local theirs = plate(v, PANEL_W)
  theirs:SetPoint("TOPLEFT", PANEL_X, 0)
  local theirTray = tray(v)
  theirTray:SetPoint("TOPLEFT", PANEL_X + 2, -52)
  local mine = plate(v, PANEL_W)
  mine:SetPoint("TOPLEFT", PANEL_X, -(BOARD - 46))
  local myTray = tray(v)
  myTray:SetPoint("TOPLEFT", PANEL_X + 2, -(BOARD - 46 - 22))
  local rule = Util.Crisp(v:CreateTexture(nil, "ARTWORK"))
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", PANEL_X, -78)
  rule:SetWidth(PANEL_W)
  rule:SetColorTexture(HSQ.Skin:Role("goldLine", 0.6))
  local head = W.Text(v, "", "GameFontNormalLarge", nil, true)
  head:SetPoint("TOPLEFT", PANEL_X + 2, -90)
  head:SetWidth(PANEL_W - 4)
  head:SetWordWrap(false)
  head:SetTextColor(roleColor(v, "heading"))
  local detail = wrapped(v)
  detail:SetPoint("TOPLEFT", PANEL_X + 2, -116)
  detail:SetWidth(PANEL_W - 4)
  detail:SetHeight(74)
  local buttons = controls(v, math.floor((PANEL_W - 6) / 2), 2, true)
  v.buttons = buttons

  -- What can be done right now, from the table and the piece in hand.
  local function situation(t)
    local s = { state = t.state, targets = {}, movable = {}, taken = {} }
    if type(s.state) ~= "table" or type(s.state.board) ~= "table" then s.state = Checkers.Start() end
    s.seat = t.first and Games:Seat(t) or (t.host == Games.me and 1 or 2)
    s.flip = s.seat == 1
    s.live = Games:Table() == t and t.status == "playing"
    s.myTurn = s.live and t.turn == Games.me
    if not s.myTurn then return s end
    local moves, must = Checkers.Moves(s.state, s.seat)
    s.must = must
    for _, m in ipairs(moves) do s.movable[m.from] = true end
    if v.sel and not s.movable[v.sel] then v.sel, v.path = nil, {} end
    if v.sel then
      -- the moves of the piece in hand that start with the squares clicked so far
      s.options = {}
      for _, m in ipairs(moves) do
        local fits = m.from == v.sel and #m.path > #v.path
        for i = 1, #v.path do
          if m.path[i] ~= v.path[i] then fits = false end
        end
        if fits then
          s.options[#s.options + 1] = m
          s.targets[m.path[#v.path + 1]] = true
        end
      end
      -- part of a multi-jump is done: the pieces jumped so far, and (rules 3)
      -- the move that ends the chain where the piece stands now
      if #v.path > 0 then
        for _, m in ipairs(moves) do
          local same = m.from == v.sel and #m.path == #v.path
          for i = 1, #v.path do
            if m.path[i] ~= v.path[i] then same = false end
          end
          if same then s.stop = m end
        end
      end
      local first = s.options[1] or s.stop
      if first then
        for i = 1, #v.path do
          if first.caps[i] then s.taken[first.caps[i]] = true end
        end
      end
    end
    return s
  end

  -- Send a whole move to the table.
  local function send(self, m, square)
    local t = self.t
    local text = Checkers.Encode(m)
    self.sel, self.path = nil, {}
    local ok, why = Games:Move(text)
    Games.Trace("click", tostring(square), "move", text, ok and "made" or ("REFUSED: " .. tostring(why)))
    -- a move that was not taken must not leave the old picture standing
    if not ok then self:Draw(t) end
  end

  -- "End move" (rules 3): the chain stops where the piece stands.
  local endMove = W.Button(v, L["End move"], PANEL_W - 4, function() v:EndMove() end, "crimson")
  endMove:Hide()
  v.endMove = endMove
  function v:EndMove()
    local t = self.t
    if not t then return false end
    local s = situation(t)
    if not (s.myTurn and s.stop) then return false end
    send(self, s.stop, "end")
    return true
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
    local movable = 0
    for _ in pairs(s.movable) do movable = movable + 1 end
    if s.targets[square] then
      self.path[#self.path + 1] = square
      -- the move ends here unless (rules 3) the piece may jump on from here
      local done, more
      for _, m in ipairs(s.options) do
        if m.path[#self.path] == square then
          if #m.path == #self.path then done = m else more = true end
        end
      end
      if done and not more then return send(self, done, square) end
      Games.Trace("click", square, "jump goes on from", self.sel, done and "(may stop here)" or "")
    elseif s.stop and square == self.path[#self.path] then
      -- the piece in hand clicked where it stands: the chain stops there (rules 3)
      return send(self, s.stop, square)
    elseif s.movable[square] and not (self.sel == square and #self.path == 0) then
      self.sel, self.path = square, {}
      Games.Trace("click", square, "piece picked up, seat", s.seat, "pieces that can move:", movable)
    else
      Games.Trace("click", square, "nothing to pick: seat", s.seat, "piece", tostring(s.state.board[square]),
        "pieces that can move:", movable, "in hand:", tostring(self.sel))
      self.sel, self.path = nil, {}
    end
    self:Draw(t)
  end

  function v:Draw(t)
    if self.t ~= t or self.count ~= #t.moves then self.sel, self.path = nil, {} end
    self.t, self.count = t, #t.moves
    local me, opp = Games.me, Games:Opponent(t)
    local s = situation(t)
    local state = s.state
    local lastMove = state.last
    local marked = {}
    if lastMove then
      marked[lastMove.from] = true
      for _, sq in ipairs(lastMove.path) do marked[sq] = true end
    end
    local hand = (self.sel and #self.path > 0) and self.path[#self.path] or nil
    for _, cell in ipairs(cells) do
      local row, col = cell.row, cell.col
      if s.flip then row, col = 9 - row, 9 - col end
      local sq = Checkers.Square(row, col)
      cell.square = sq
      local piece, alpha, ring = state.board[sq], 1, nil
      if self.sel and hand then
        -- in the middle of a multi-jump: the piece stands where it landed
        if sq == self.sel then piece = 0
        elseif sq == hand then piece = state.board[self.sel]
        elseif s.taken[sq] then alpha = 0.35 end
      end
      if piece ~= 0 then
        if (hand and sq == hand) or (not hand and sq == self.sel) then ring = "pick"
        elseif s.must and not self.sel and s.movable[sq] then ring = "must" end
      end
      paint(cell, piece, alpha, ring)
      local target = s.targets[sq] and true or false
      cell.dot:SetShown(target); cell.dotEdge:SetShown(target)
      cell.last:SetShown(marked[sq] and not self.sel and true or false)
    end

    local theirSeat = 3 - s.seat
    local function count(seat)
      local men, kings = Checkers.Count(state, seat)
      return Util.Plural(men + kings, L["1 piece"], L["%d pieces"])
    end
    local known = t.first ~= nil
    theirs:Set(opp, known and (SIDE_NAME[theirSeat] .. DOT .. count(theirSeat)) or "", s.live and t.turn == opp)
    mine:Set(me, known and (SIDE_NAME[s.seat] .. DOT .. count(s.seat)) or "", s.myTurn)
    local taken = state.taken or { 0, 0 }
    theirTray:Set(s.seat, taken[theirSeat] or 0) -- they hold my pieces
    myTray:Set(theirSeat, taken[s.seat] or 0)

    local h, d = words(t)
    if not d and s.live then
      if s.myTurn then
        if hand and s.stop then d = L["Jump on with the same piece, or end your move here."]
        elseif hand then d = L["Keep jumping with the same piece."]
        elseif self.sel then d = L["Pick the square to move to."]
        elseif s.must then d = L["You must capture. The pieces that can are marked."]
        else d = L["Pick a piece, then the square to move to."] end
      else
        d = (s.seat == 1) and L["You play red."] or L["You play white."]
      end
    end
    head:SetText(h)
    detail:SetText(d or "")
    local used = buttons:Show(t, v, PANEL_X, 196)
    local canStop = s.myTurn and hand ~= nil and s.stop ~= nil
    endMove:SetShown(canStop and true or false)
    if canStop then
      endMove:ClearAllPoints()
      endMove:SetPoint("TOPLEFT", v, "TOPLEFT", PANEL_X, -(196 + (type(used) == "number" and used or 30) + 6))
    end
  end
  return v
end

-- What a screen in another file builds with (UI/ChessScreen.lua).
GameHall.Kit = {
  AREA_W = AREA_W, AREA_H = AREA_H, SQ = SQ, PAD = PAD, DOT = DOT, DISC = DISC, PIECES = PIECES,
  plate = plate, controls = controls, words = words, disc = disc, wrapped = wrapped,
  roleColor = roleColor, art = gameArt, shown = shown,
}

---------------------------------------------------------------------------
-- The game window
---------------------------------------------------------------------------
local function savePlace(f, key)
  local point, _, relPoint, x, y = f:GetPoint(1)
  if type(point) ~= "string" or type(x) ~= "number" or type(y) ~= "number" then return end
  local char = HSQ.DB.char
  if type(char.games) ~= "table" then char.games = {} end
  char.games[key] = { point = point, relPoint = type(relPoint) == "string" and relPoint or point, x = x, y = y }
end

-- The frame of a game window (the Game Hall's and Party Deathroll's): its own
-- movable frame (the title bar drags it, its place is kept in
-- HSQ.DB.char.games[placeKey]), closed with Escape, in the Hearthsquare look
-- or the game's dialog box. Returns the frame and the card body to fill;
-- f:SetSubtitle(text) writes the line beside the title.
function GameHall.WindowShell(name, title, helpKey, placeKey)
  local Skin = HSQ.Skin
  local skinned = Skin and Skin:Enabled()
  local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
  f:SetSize(WIN_W, WIN_H)
  local saved = type(HSQ.DB.char.games) == "table" and HSQ.DB.char.games[placeKey]
  if type(saved) == "table" and type(saved.point) == "string" then
    f:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, tonumber(saved.x) or 0, tonumber(saved.y) or 0)
  else
    f:SetPoint("CENTER", 0, 20)
  end
  HSQ.Widgets.Stack(f)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  table.insert(UISpecialFrames, name) -- Escape closes it

  local content, bar
  if skinned then
    local parts = Skin:Window(f, { title = title, logo = "dice", help = helpKey })
    f.parts = parts
    content, bar = parts.content, parts.bar
  else
    W.DialogBackdrop(f)
    f.titleText = W.Text(f, title, "GameFontNormalLarge")
    f.titleText:SetPoint("TOPLEFT", 20, -18)
    f.subText = W.Text(f, "", "GameFontHighlightSmall")
    f.subText:SetPoint("LEFT", f.titleText, "RIGHT", 12, -1)
    local close = HSQ.Skin:CloseButton(f)
    close:SetPoint("TOPRIGHT", -6, -6)
    bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", 8, -8)
    bar:SetPoint("TOPRIGHT", -40, -8)
    bar:SetHeight(36)
    content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", 18, -48)
    content:SetPoint("BOTTOMRIGHT", -18, 18)
  end
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() f:StartMoving() end)
  bar:SetScript("OnDragStop", function() f:StopMovingOrSizing(); savePlace(f, placeKey) end)
  function f:SetSubtitle(text)
    if self.parts then self.parts:SetSubtitle(text) elseif self.subText then self.subText:SetText(text) end
  end

  local card = W.Card(content)
  card:SetAllPoints(content)
  -- the line at the foot of the window, with the switch for the roll animations
  -- at its right end
  local foot = CreateFrame("Frame", nil, card.body)
  foot:SetPoint("BOTTOMLEFT", 0, 0)
  foot:SetPoint("BOTTOMRIGHT", 0, 0)
  foot:SetHeight(20)
  local footLine = Util.Crisp(foot:CreateTexture(nil, "ARTWORK"))
  footLine:SetHeight(1)
  footLine:SetPoint("TOPLEFT", 0, 4); footLine:SetPoint("TOPRIGHT", 0, 4)
  footLine:SetColorTexture(HSQ.Skin:Role("goldLine", 0.45))
  local fx = W.CheckBox(foot)
  fx:SetSize(22, 22)
  fx:SetPoint("RIGHT", foot, "RIGHT", 0, -1)
  fx.label = W.Text(fx, L["Game animations"], "GameFontDisableSmall", "RIGHT")
  fx.label:SetPoint("RIGHT", fx, "LEFT", -2, 1)
  local lw = fx.label:GetStringWidth()
  fx:SetHitRectInsets(-((type(lw) == "number" and lw or 100) + 4), 0, 0, 0)
  fx:SetScript("OnClick", function(self)
    local on = self:GetChecked() and true or false
    HSQ.PlaySound(on and 856 or 857)
    HSQ.RollFx.Set(on)
  end)
  fx:SetChecked(HSQ.RollFx.On())
  f.fxBox, f.foot = fx, foot
  return f, card.body, foot
end

function GameHall:Build()
  if win then return win end
  -- the question mark opens the help of the game on screen, when it has a topic of its own
  local function helpKey()
    local t = GameHall:Shown()
    local def = t and GameHall.SCREENS[t.game]
    if def and type(def.help) == "string" and HSQ.Help:Has(def.help) then return def.help end
    return "games.window"
  end
  local f, body, foot = GameHall.WindowShell("HearthsquareGameWindow", L["Game Hall"], helpKey, "window")
  local area = CreateFrame("Frame", nil, body)
  area:SetSize(AREA_W, AREA_H)
  area:SetPoint("TOP", 0, -8)
  f.area = area

  -- the line about the dice (Draw shows it under Deathroll only)
  local lock = foot:CreateTexture(nil, "ARTWORK")
  lock:SetSize(14, 14)
  lock:SetPoint("LEFT", 2, -1)
  lock:SetTexture(icon("padlock", "INV_Misc_Key_03"))
  local fx = f.fxBox
  local sealed = W.Text(foot, L["The dice were sealed before the game started. Neither player can change them."], "GameFontDisableSmall")
  sealed:SetPoint("LEFT", lock, "RIGHT", 6, 0)
  sealed:SetPoint("RIGHT", fx.label, "LEFT", -12, 0)
  sealed:SetWordWrap(false)
  f.sealLock, f.sealText = lock, sealed

  f.screens = { deathroll = deathrollScreen(area), checkers = checkersScreen(area) }
  for id, def in pairs(GameHall.SCREENS) do
    if not f.screens[id] then f.screens[id] = def.build(area) end
  end
  for _, screen in pairs(f.screens) do screen:Hide() end
  HSQ.Help:Anchor("games.window.area", area)
  HSQ.Help:Anchor("games.window.sealed", foot)
  HSQ.Help:Anchor("games.window.resign", f.screens.deathroll.buttons.resign)

  -- a quiet look every few seconds: the other player went offline, or the
  -- table may now be closed as unfinished
  f:SetScript("OnUpdate", function(self, elapsed)
    self.quiet = (self.quiet or 0) + (tonumber(elapsed) or 0)
    if self.quiet < 5 then return end
    self.quiet = 0
    if Games:Table() then GameHall:Refresh() end
  end)
  f:SetScript("OnHide", function() GameHall.shown = false end)
  f:Hide()
  win = f
  self.frame = f
  return f
end

-- The table the window shows: the live one, else the one that ended last.
function GameHall:Shown()
  return Games:Table() or Games:Last()
end

function GameHall:Draw()
  local t = self:Shown()
  if not t or not win then return end
  local opp = Games:Opponent(t)
  local sub = gameName(t.game) .. DOT .. string.format(L["You against %s"], shown(opp))
  win:SetSubtitle(sub)
  for id, screen in pairs(win.screens) do screen:SetShown(id == t.game) end
  -- the line about the dice belongs to the dice game only
  local dice = t.game == "deathroll"
  win.sealLock:SetShown(dice)
  win.sealText:SetShown(dice)
  local screen = win.screens[t.game]
  if screen then screen:Draw(t) end
  -- the tutorial points at Resign on whichever game is showing
  if screen and screen.buttons then HSQ.Help:Anchor("games.window.resign", screen.buttons.resign) end
end

-- Open the game window (after combat, when in combat).
function GameHall:Open()
  if not self:Shown() then return false end
  if inCombat() then
    if not self.pendingOpen then say(L["The game opens when you leave combat."]) end
    self.pendingOpen = true
    return false
  end
  self:Build()
  win:SetScale(HSQ.Settings:Get("uiScale") or 1)
  if win.fxBox then win.fxBox:SetChecked(HSQ.RollFx.On()) end
  self.shown = true
  win:Show()
  self:Draw()
  return true
end

function GameHall:Close()
  self.shown, self.pendingOpen = false, nil
  if win then win:Hide() end
end

function GameHall:IsOpen()
  return win ~= nil and self.shown == true
end

function GameHall:Refresh()
  if not self:IsOpen() then return end
  if not self:Shown() then return self:Close() end
  self:Draw()
end

-- the same options with a computer level
function GameHall.WithLevel(opt, level)
  local out = { level = level }
  for k, v in pairs(opt or {}) do out[k] = v end
  return out
end
function GameHall:PlayAgain()
  local t = Games:Last()
  if not t or Games:Table() then return end
  -- the old game's banner, skull and crown go
  self.cleared = t.id
  for _, screen in pairs(win and win.screens or {}) do
    if screen.ClearFx then screen:ClearFx() end
  end
  if t.cpu then
    local started, problem = Games:PlayComputer(t.game, GameHall.WithLevel(t.opt, t.level))
    if not started then
      self.status = inviteProblem(problem)
      self:Refresh()
    end
    return
  end
  local opp = Games:Opponent(t)
  local ok, why = Games:Invite(opp, t.game, t.opt)
  if not ok then
    self.status = inviteProblem(why, opp)
    self:Refresh()
  end
end

-- From a player menu ("Challenge to a game"): open the Game Hall on its Play
-- tab with this player picked as the opponent. (The Play tab reads
-- GameHall.wanted when it draws.) The invite itself is still the player's click.
function GameHall:Challenge(name)
  if type(name) ~= "string" or name == "" or Util.IsSecret(name) then return false end
  self.wanted = name
  MainWindow:Open("games")
  local page = MainWindow.pages and MainWindow.pages.games
  local tabs = page and page.body and page.body.tabs
  if tabs and tabs.Select then tabs:Select("play") end
  return true
end

function GameHall:OfferDraw()
  local ok, why = Games:OfferDraw()
  if not ok and why == "offline" then
    local t = Games:Table()
    if t then say(string.format(L["%s is offline."], shown(Games:Opponent(t)))) end
  end
end

function GameHall:AskResign()
  local t = Games:Table()
  if not t then return end
  W.Confirm("HSQ_GAME_RESIGN", string.format(L["Resign this game? %s wins."], shown(Games:Opponent(t))), function() Games:Resign() end)
end

function GameHall:AskClose()
  if not Games:CanClose() then return end
  W.Confirm("HSQ_GAME_CLOSE", L["Close this game with no winner?"], function() Games:CloseUnfinished() end)
end

function GameHall:OnEnable()
  HSQ:On("GAMES_CHANGED", function(what, info, who)
    local me = Games.me
    if what == "invite" then
      local text = string.format(L["%s invites you to a game of %s."], info.from, gameName(info.game))
      say(text)
      toast(L["Game invite"], text, gameIcon(info.game), function() MainWindow:Open("games") end)
    elseif what == "invited" then
      GameHall.status = string.format(L["Invite sent to %s. Waiting for an answer."], info.to)
    elseif what == "refusal" then
      local text = L["%s declined your invite."]
      if info.reason == "busy" then text = L["%s is in another game."]
      elseif info.reason == "off" then text = L["%s is not taking game invites."] end
      GameHall.status = string.format(text, info.to)
      say(GameHall.status)
    elseif what == "noanswer" then
      GameHall.status = string.format(L["No answer from %s. They may be away, or not have Hearthsquare."], info.to)
      say(GameHall.status)
    elseif what == "cancelled" then
      GameHall.status = L["Invite taken back."]
    elseif what == "accept" then
      GameHall.status = nil
      GameHall:Open()
    elseif what == "start" then
      GameHall.status = nil
      GameHall:Open()
      if info.turn == me then turnSound() end
    elseif what == "move" then
      if info.game == "deathroll" and GameHall:IsOpen() then GameHall.fresh = info.id end -- a roll to animate
      if who ~= me and info.turn == me then
        turnSound()
        if not GameHall:IsOpen() then
          toast(gameName(info.game), string.format(L["%s moved. It is your turn."], who), gameIcon(info.game),
            function() GameHall:Open() end)
        end
      end
    elseif what == "end" then
      if info.game == "deathroll" and GameHall:IsOpen() then GameHall.fresh = info.id end -- the last roll
      GameHall.status = nil
      if not GameHall:IsOpen() then say(resultLine(info)) end
    elseif what == "gone" then
      if who ~= "mine" then
        GameHall.status = string.format(L["The game with %s did not start."], Games:Opponent(info))
        say(GameHall.status)
      end
    elseif what == "draw" then
      if info.draw ~= me and not GameHall:IsOpen() then
        toast(gameName(info.game), string.format(L["%s offers a draw."], info.draw), gameIcon(info.game),
          function() GameHall:Open() end)
      end
    elseif what == "drawno" then
      if info.draw == nil and Games:Table() == info and GameHall:IsOpen() then
        GameHall.status = nil
      end
    end
    GameHall:Refresh()
  end)

  -- Nothing shows during combat: the window goes away and comes back after.
  HSQ:OnWoW("PLAYER_REGEN_DISABLED", function()
    if GameHall:IsOpen() then
      GameHall:Close()
      GameHall.pendingOpen = true
    end
  end)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function()
    local list = waiting
    waiting = {}
    for _, fn in ipairs(list) do HSQ.SafeCall(fn) end
    if GameHall.pendingOpen then
      GameHall.pendingOpen = nil
      GameHall:Open()
    end
  end)
end

---------------------------------------------------------------------------
-- Play: start a game, answer invites, go back to your game
---------------------------------------------------------------------------
-- the line above the players list: why it may be short
function GameHall.RunnersNote(n)
  return string.format(L["Only guildmates who run Hearthsquare can play: %d online"], n)
end

-- the page in the Hearthsquare look (UI/GameHallPlay.lua) uses the same words and rows
GameHall.Page = { person = person, fitEmpty = fitEmpty, inviteProblem = inviteProblem, tally = tally, gameName = gameName,
  gameIcon = gameIcon, num = num, resultLine = resultLine, shown = shown, size = size, place = place }

local function playTab(f)
  if W.Hall() and GameHall.HallPlay then return GameHall.HallPlay(f) end
  local picked = { game = Games.ORDER[1] or "deathroll", start = 1000 }
  local rows = {}

  -- start a game
  -- how to start: three plain steps
  local how = W.Card(f, L["How to start"])
  local steps = wrapped(how.body, "GameFontHighlightSmall")
  steps:SetPoint("TOPLEFT", 2, 0)
  steps:SetPoint("RIGHT", how.body, "RIGHT", -2, 0)
  steps:SetText(L["1. Pick a guildmate or friend who is online."] .. "\n" .. L["2. Press Invite."] .. "\n"
    .. L["3. They accept, and the game begins."])

  local start = W.Card(f, L["Start a game"])
  local b = start.body
  local gameOptions = {}
  for _, id in ipairs(Games.ORDER) do gameOptions[#gameOptions + 1] = { value = id, label = Games.GAMES[id].label } end
  local gameBox = W.Cycle(b, 150, gameOptions, function(value) picked.game = value; f:Refresh() end)
  gameBox:SetPoint("TOPLEFT", 0, -16)
  W.Label(b, L["Game"], gameBox)
  local startOptions = {}
  for _, n in ipairs(HSQ.Deathroll and HSQ.Deathroll.STARTS or { 1000 }) do
    startOptions[#startOptions + 1] = { value = n, label = num(n) }
  end
  local startBox = W.Cycle(b, 110, startOptions, function(value) picked.start = value end)
  startBox:SetPoint("LEFT", gameBox, "RIGHT", 10, 0)
  W.Label(b, L["Starting number"], startBox)
  startBox:SetValue(picked.start)
  W.AttachHelp(startBox, L["Starting number"], L["The first roll is from 1 to this number."])
  local search = W.SearchBox(b, 200, L["Search players"], function() f:Refresh() end)
  search:SetPoint("TOPLEFT", gameBox, "BOTTOMLEFT", 0, -8)
  search:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  -- why the list may be short: only players with Hearthsquare can be picked
  local note = wrapped(b, "GameFontDisableSmall")
  note:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 2, -6)
  note:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  note:SetHeight(26)
  local list = W.RichList(b, 40)
  list.rightWidth = 96
  list:SetPoint("TOPLEFT", note, "BOTTOMLEFT", -2, -4)
  list:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 52)
  local invite = W.Button(b, L["Invite"], 110, function()
    if not picked.name then return end
    local ok, why = Games:Invite(picked.name, picked.game, { n = picked.start })
    if not ok then
      GameHall.status = inviteProblem(why, picked.name)
      f:Refresh()
    end
  end, "crimson")
  invite:SetPoint("BOTTOMRIGHT", 0, 0)
  local cancel = W.Button(b, L["Cancel invite"], 110, function() Games:CancelInvite() end, "stone")
  cancel:SetPoint("BOTTOMRIGHT", 0, 0)
  local computer = W.Button(b, L["Play the computer"], 170, function()
    local ok, why = Games:PlayComputer(picked.game, { n = picked.start })
    if not ok then GameHall.status = inviteProblem(why) end
    f:Refresh()
  end, "stone")
  computer:SetPoint("RIGHT", invite, "LEFT", -6, 0)
  W.AttachHelp(computer, L["Play the computer"],
    L["Play a game on your own. It sends no messages, and it never counts for guild boards, titles or Crowns."])
  -- the one line that says what to do next, or why Invite is off
  local status = W.Text(b, "", "GameFontDisableSmall")
  status:SetPoint("BOTTOMLEFT", 2, 32)
  status:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  status:SetHeight(14)
  status:SetWordWrap(false)
  status:SetJustifyV("MIDDLE")

  -- invites waiting for me
  local inv = W.Card(f, L["Invites"])
  local invList = W.RichList(inv.body, 40)
  invList.rightWidth = 10
  invList.emptyText = L["No invites waiting. When somebody invites you, it shows here."]
  fill(invList, inv.body, 44)
  local pickedInvite
  local waitingNow = 0 -- invites waiting: Accept and Decline show only then
  local accept = W.Button(inv.body, L["Accept"], 100, function()
    if not pickedInvite then return end
    local ok, why = Games:Accept(pickedInvite)
    if not ok and why == "busy" then
      GameHall.status = L["Finish your game before starting another."]
      f:Refresh()
    end
  end, "crimson")
  accept:SetPoint("BOTTOMLEFT", 0, 0)
  local decline = W.Button(inv.body, L["Decline"], 90, function()
    if pickedInvite then Games:Decline(pickedInvite) end
  end, "stone")
  decline:SetPoint("LEFT", accept, "RIGHT", 6, 0)

  -- the game in progress
  local mine = W.Card(f, L["Your game"])
  local mb = mine.body
  local mineIcon = mb:CreateTexture(nil, "ARTWORK")
  mineIcon:SetSize(32, 32)
  mineIcon:SetPoint("TOPLEFT", 0, 0)
  local mineTitle = W.Text(mb, "", "GameFontNormal")
  mineTitle:SetPoint("TOPLEFT", mineIcon, "TOPRIGHT", 8, -1)
  mineTitle:SetPoint("RIGHT", mb, "RIGHT", 0, 0)
  mineTitle:SetWordWrap(false)
  local mineLine = W.Text(mb, "", "GameFontDisableSmall")
  mineLine:SetPoint("BOTTOMLEFT", mineIcon, "BOTTOMRIGHT", 8, 2)
  mineLine:SetPoint("RIGHT", mb, "RIGHT", 0, 0)
  mineLine:SetWordWrap(false)
  local openBtn = W.Button(mb, L["Open game"], 110, function() GameHall:Open() end, "crimson")
  openBtn:SetPoint("BOTTOMLEFT", 0, 0)

  -- Party Deathroll: a strip across the foot of the page (its window: UI/PartyRoll.lua)
  local party = W.Card(f)
  local pb = party.body
  local partyIcon = pb:CreateTexture(nil, "ARTWORK")
  partyIcon:SetSize(32, 32)
  partyIcon:SetPoint("TOPLEFT", 0, -2)
  partyIcon:SetTexture(gameIcon("deathroll"))
  local partyOpen = W.Button(pb, L["Open"], 100, function()
    if HSQ.PartyRollWindow then HSQ.PartyRollWindow:Open() end
  end, "crimson")
  partyOpen:SetPoint("RIGHT", pb, "RIGHT", 0, 0)
  local partyTitle = W.Text(pb, L["Party Deathroll"], "GameFontNormal")
  partyTitle:SetPoint("TOPLEFT", partyIcon, "TOPRIGHT", 8, 0)
  partyTitle:SetTextColor(roleColor(pb, "heading"))
  local partyRecord = W.Text(pb, "", "GameFontDisableSmall")
  partyRecord:SetPoint("LEFT", partyTitle, "RIGHT", 10, 0)
  partyRecord:SetWidth(200)
  partyRecord:SetWordWrap(false)
  local partyLine = wrapped(pb, "GameFontHighlightSmall")
  partyLine:SetPoint("TOPLEFT", partyTitle, "BOTTOMLEFT", 0, -4)
  partyLine:SetPoint("RIGHT", partyOpen, "LEFT", -10, 0)
  partyLine:SetText(L["For your whole party or raid, on the game's own /roll."] .. "\n"
    .. L["Players without Hearthsquare can join in chat."])
  f.partyOpen = partyOpen
  HSQ.Help:Anchor("games.play.party", party)

  HSQ.Help:Anchor("games.play.how", how)
  HSQ.Help:Anchor("games.play.game", gameBox)
  HSQ.Help:Anchor("games.play.players", list)
  HSQ.Help:Anchor("games.play.invite", invite)
  HSQ.Help:Anchor("games.play.computer", computer)
  HSQ.Help:Anchor("games.play.invites", inv)
  HSQ.Help:Anchor("games.play.mine", mine)

  -- Banners over Azeroth (its window: UI/BannersWar.lua): a button beside the tabs, so
  -- nothing of this page moves
  local warOpen = W.Button(f, L["Banners over Azeroth"], 180, function() HSQ.BannersWar:Open() end, "crimson")
  warOpen:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", 0, 8)
  W.AttachHelp(warOpen, L["Banners over Azeroth"], L["Raise an army, take four capitals, hold them."])
  f.warOpen = warOpen
  HSQ.Help:Anchor("games.play.banners", warOpen)

  local banner = W.HallBanner(f, "gamehall", L["Pull up a chair. Play a guildmate or the house."])
  local function layout()
    local w, h = size(f)
    if not w then return end
    -- Party Deathroll across the foot; the painted banner on top; the cards
    -- between them get shorter
    local PARTY_H = 76
    place(party, f, 0, h - PARTY_H, w, PARTY_H)
    h = h - PARTY_H - GAP
    local used = banner:Place(w, h, 282)
    h = h - used
    local leftW = math.floor((w - GAP) * 0.56)
    local rightW = w - leftW - GAP
    local howMin, invMin = 82, 80
    local mineH = math.max(100, math.min(130, h - howMin - invMin - 2 * GAP))
    -- the right column: Invites, then how to start, then my game. With no invite
    -- waiting the Invites card is short and the how-to card takes the space.
    local room = math.max(invMin + howMin, h - mineH - 2 * GAP)
    local invH = waitingNow > 0 and (room - howMin) or invMin
    local howH = room - invH
    place(start, f, 0, used, leftW, h)
    place(inv, f, leftW + GAP, used, rightW, invH)
    place(how, f, leftW + GAP, used + invH + GAP, rightW, howH)
    place(mine, f, leftW + GAP, used + invH + howH + 2 * GAP, rightW, h - invH - howH - 2 * GAP)
    fill(invList, inv.body, waitingNow > 0 and 44 or 0)
    fitEmpty(list, leftW - 24)
    fitEmpty(invList, rightW - 24, true)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    waitingNow = #Games:Invites()
    layout()
    local me = Games.me
    local t, last, out = Games:Table(), Games:Last(), Games:Outgoing()

    -- the game and its options
    gameBox:SetValue(picked.game)
    local dice = picked.game == "deathroll"
    startBox:SetShown(dice)
    if startBox.label then startBox.label:SetShown(dice) end

    -- sent here from a player menu ("Challenge to a game"): that player is the
    -- opponent; when their Hearthsquare has not been heard yet, the search finds them
    local want = GameHall.wanted
    if want then
      GameHall.wanted = nil
      picked.name = want
      GameHall.status = nil
      local listed = false
      for _, p in ipairs(Games:Players()) do if p.name == want and p.runs then listed = true end end
      if not listed and search.SetText then search:SetText(want) end
    end

    -- who can be invited: those seen with Hearthsquare; a search finds anyone online
    local text = Util.Trim(search:GetText() or ""):lower()
    rows = {}
    local stillThere = false
    for _, p in ipairs(Games:Players()) do
      local hit = text == "" or p.name:lower():find(text, 1, true) ~= nil
      if hit and (p.runs or text ~= "") then
        local rec = Games:Against(p.name)
        local parts = {}
        if type(p.level) == "number" then parts[#parts + 1] = string.format(L["Level %d"], p.level) end
        if p.zone then parts[#parts + 1] = p.zone elseif p.friend then parts[#parts + 1] = L["Friend"] end
        if not p.runs then parts[#parts + 1] = L["Hearthsquare not seen yet"] end
        if p.name == picked.name then stillThere = true end
        local name = p.name
        rows[#rows + 1] = person({
          title = name, line = table.concat(parts, DOT), right = rec.n > 0 and tally(rec) or "",
          selected = name == picked.name,
          tooltip = { title = name, body = p.runs and L["Click to pick this player as your opponent."]
            or L["Their Hearthsquare has not been heard from this session. You can still invite them."] },
          onClick = function()
            picked.name = name
            GameHall.status = nil -- the last notice has been read
            f:Refresh()
          end,
        }, name, p.class)
      end
    end
    if not stillThere then
      picked.name = nil
      for _, r in ipairs(rows) do r.selected = false end
    end
    local runners = 0
    for _, p in ipairs(Games:Players()) do if p.runs then runners = runners + 1 end end
    note:SetText(GameHall.RunnersNote(runners))
    list.emptyText = text ~= "" and L["Nobody matches."]
      or L["Nobody with Hearthsquare is online right now. Search a name to invite somebody else."]
    list:SetData(rows)
    fitEmpty(list)

    -- why an invite cannot go out right now (nil when it can)
    local reason
    if t then
      reason = L["Finish your game before starting another."]
    elseif HSQ.Comm and not HSQ.Comm.enabled then
      reason = L["Messaging is turned off, so invites cannot be sent."]
    elseif #rows == 0 and text == "" then
      reason = #Games:Players() == 0 and L["Nobody is online to invite."]
        or L["Nobody online has Hearthsquare yet. Search a name to invite anyone."]
    elseif picked.name == nil then
      reason = L["Pick an opponent from the list."]
    end
    f.inviteReason = reason
    invite:SetShown(out == nil)
    cancel:SetShown(out ~= nil)
    invite:SetEnabledWhy(reason == nil, reason)
    invite:SetAlpha(reason == nil and 1 or 0.55)
    computer:SetShown(out == nil)
    computer:SetEnabledWhy(t == nil, L["Finish your game before starting another."])
    computer:SetAlpha(t == nil and 1 or 0.55)
    if out then
      status:SetText(string.format(L["Waiting for %s to answer."], out.to))
    elseif GameHall.status then
      status:SetText(GameHall.status)
    elseif reason then
      -- (an empty list already says that nobody is there: not twice)
      status:SetText((#rows == 0 and text == "") and "" or reason)
    else
      status:SetText(string.format(L["Opponent: %s"], picked.name))
    end

    -- invites
    local invRows, found = {}, false
    local invites = Games:Invites()
    for _, i in ipairs(invites) do
      if i.id == pickedInvite then found = true end
    end
    if not found then pickedInvite = invites[1] and invites[1].id or nil end
    for _, i in ipairs(invites) do
      local id = i.id
      local line = gameName(i.game)
      if i.game == "deathroll" and i.opt and i.opt.n then
        line = line .. DOT .. string.format(L["from %s"], num(i.opt.n))
      end
      invRows[#invRows + 1] = person({
        title = i.from, line = line, selected = id == pickedInvite,
        onClick = function() pickedInvite = id; f:Refresh() end,
      }, i.from)
    end
    invList:SetData(invRows)
    fitEmpty(invList, nil, true)
    local noInvite = L["No invites waiting. When somebody invites you, it shows here."]
    accept:SetShown(waitingNow > 0)
    decline:SetShown(waitingNow > 0)
    accept:SetEnabledWhy(pickedInvite ~= nil and t == nil, pickedInvite == nil and noInvite or L["Finish your game before starting another."])
    decline:SetEnabledWhy(pickedInvite ~= nil, noInvite)

    -- Party Deathroll: my record
    local PR = HSQ.PartyRoll
    local rec = PR and PR.Record and PR:Record()
    if rec and rec.played > 0 then
      partyRecord:SetText(Util.Plural(rec.played, L["1 played"], L["%d played"]) .. DOT
        .. Util.Plural(rec.won, L["1 won"], L["%d won"]) .. DOT
        .. Util.Plural(rec.out, L["1 knocked out"], L["%d knocked out"]))
    else
      partyRecord:SetText(L["Not played yet"])
    end

    -- my game
    if t then
      local opp = shown(Games:Opponent(t))
      mineIcon:SetTexture(gameIcon(t.game))
      mineTitle:SetText(gameName(t.game) .. DOT .. string.format(L["against %s"], opp))
      if t.status == "sealing" then mineLine:SetText(L["Sealing the dice"])
      elseif t.turn == me then mineLine:SetText(L["Your turn"])
      else mineLine:SetText(string.format(L["%s's turn"], opp)) end
      openBtn:SetEnabled(true)
    elseif last then
      mineIcon:SetTexture(gameIcon(last.game))
      mineTitle:SetText(L["No game in progress"])
      mineLine:SetText(resultLine(last))
      openBtn:SetEnabled(true)
    else
      mineIcon:SetTexture(gameIcon("deathroll"))
      mineTitle:SetText(L["No game in progress"])
      mineLine:SetText(L["Invite somebody to start one."])
      openBtn:SetEnabledWhy(false, L["No game in progress"])
    end
  end
end

---------------------------------------------------------------------------
-- Records: how my games went
---------------------------------------------------------------------------
local function recordsTab(f)
  local tiles = {
    W.StatTile(f, icon("dice", "INV_Misc_Dice_01"), L["Games played"]),
    W.StatTile(f, icon("trophy", "INV_Misc_Coin_01"), L["Won"]),
    W.StatTile(f, icon("skull", "INV_Misc_Bone_HumanSkull_01"), L["Lost"]),
    W.StatTile(f, icon("laurel", "INV_Misc_Herb_01"), L["Win rate"]),
  }
  local byGame = W.Card(f, L["Your record"])
  local gameList = W.RichList(byGame.body, 40)
  gameList.rightWidth = 110
  fill(gameList, byGame.body)
  local versus = W.Card(f, L["Opponents"])
  local list = W.RichList(versus.body, 40)
  list.rightWidth = 110
  list.emptyText = L["Nobody yet. The players you meet at a table show up here."]
  fill(list, versus.body)
  -- shown once there are games against the computer, so the zeros above do not read like a fault
  local apart = W.Text(f, L["Games against the computer are kept apart. They never count for guild boards, titles or Crowns."], "GameFontDisableSmall")
  apart:SetJustifyH("LEFT")
  apart:SetJustifyV("TOP")
  apart:Hide()
  local APART_H = 26
  HSQ.Help:Anchor("games.records.tiles", tiles[1], tiles[4])
  HSQ.Help:Anchor("games.records.games", byGame)
  HSQ.Help:Anchor("games.records.opponents", versus)

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    if apart:IsShown() then
      apart:ClearAllPoints()
      apart:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -top)
      apart:SetSize(w - 8, APART_H)
      top = top + APART_H + 2
    end
    local leftW = math.floor((w - GAP) * 0.44)
    place(byGame, f, 0, top, leftW, h - top)
    place(versus, f, leftW + GAP, top, w - leftW - GAP, h - top)
    fitEmpty(list, w - leftW - GAP - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  local function extras(rec)
    local parts = {}
    if rec.d > 0 then parts[#parts + 1] = Util.Plural(rec.d, L["1 draw"], L["%d draws"]) end
    if rec.u > 0 then parts[#parts + 1] = string.format(L["%d unfinished"], rec.u) end
    return parts
  end

  function f:Refresh()
    apart:SetShown(Games:ComputerRecord().n > 0)
    layout()
    local all = Games:Record()
    tiles[1]:Set(all.n)
    tiles[2]:Set(all.w)
    tiles[3]:Set(all.l)
    local decided = all.w + all.l
    tiles[4]:Set(decided > 0 and string.format("%d%%", math.floor(all.w / decided * 100 + 0.5)) or "-")

    local rows = {}
    for _, id in ipairs(Games.ORDER) do
      local rec = Games:Record(id)
      local parts = extras(rec)
      table.insert(parts, 1, Util.Plural(rec.n, L["1 game played"], L["%d games played"]))
      rows[#rows + 1] = { icon = gameIcon(id), title = gameName(id), line = table.concat(parts, DOT), right = tally(rec) }
    end
    local wars = HSQ.Banners:Record("guild")
    rows[#rows + 1] = { icon = ICONS .. "INV_BannerPVP_02", title = L["Banners over Azeroth"],
      line = Util.Plural(wars.n, L["1 war with guildmates"], L["%d wars with guildmates"]) .. DOT .. Util.Plural(wars.cities, L["1 city taken"], L["%d cities taken"]),
      right = string.format(L["%d won, %d lost"], wars.w, wars.n - wars.w) }
    gameList:SetData(rows)

    rows = {}
    for _, o in ipairs(Games:Opponents()) do
      local name = o.name
      local parts = extras(o)
      if o.t then table.insert(parts, 1, string.format(L["Last played %s"], date("%d %b", o.t))) end
      local row = person({ title = name, line = table.concat(parts, DOT), right = tally(o) }, name)
      if HSQ.Members:Get(name) and HSQ.MemberCard then row.onClick = function() HSQ.MemberCard:Show(name) end end
      rows[#rows + 1] = row
    end
    -- games against the computer are kept apart and marked
    local cpu = Games:ComputerRecord()
    if cpu.n > 0 then
      local parts = extras(cpu)
      table.insert(parts, 1, Util.Plural(cpu.n, L["1 game played"], L["%d games played"]))
      table.insert(parts, 1, L["Against the computer"])
      table.insert(rows, 1, { icon = icon("dice", "INV_Misc_Dice_01"), title = L["Computer"], line = table.concat(parts, DOT),
        right = tally(cpu),
        tooltip = { title = L["Against the computer"], body = L["Games against the computer are kept apart. They never count for guild boards, titles or Crowns."] } })
    end
    local own = HSQ.Banners:Record("cpu")
    if own.n > 0 then
      table.insert(rows, 1, { icon = ICONS .. "INV_BannerPVP_02", title = L["Banners over Azeroth"],
        line = L["Against the computer"] .. DOT .. Util.Plural(own.cities, L["1 city taken"], L["%d cities taken"]),
        right = string.format(L["%d won, %d lost"], own.w, own.n - own.w) })
    end
    list:SetData(rows)
    fitEmpty(list)
  end
end

---------------------------------------------------------------------------
-- How to play
---------------------------------------------------------------------------
local function rulesTab(f)
  -- one game at a time: with three games the rules no longer fit side by side
  local RULES = {
    deathroll = {
      L["Two players take turns to roll. The first roll is from 1 to the starting number. Every roll after that is from 1 to whatever was rolled last, so the numbers keep shrinking."],
      L["Whoever rolls 1 loses."],
      L["The player who invites picks the starting number: 100, 1,000 or 10,000. The dice decide who rolls first."],
    },
    checkers = {
      L["Each player has 12 pieces on the dark squares. The dice decide who plays red, and red moves first."],
      L["A piece moves one square diagonally forward. Jump an enemy piece next to yours to capture it. You may jump or make another move. After a jump the same piece may jump again, or you click End move to stop there."],
      L["A game with a player on an older version of Hearthsquare uses the older rules: a piece that has jumped keeps jumping while it can."],
      L["A piece that reaches the far row becomes a king and the turn ends. Kings also move and capture backward."],
      L["You win when the other player has no pieces or no move. 40 moves with no capture and no ordinary piece moved make a draw."],
    },
  }
  for id, def in pairs(GameHall.SCREENS) do
    if type(def.rules) == "table" then RULES[id] = def.rules end
  end
  RULES.banners = HSQ.BannersWar.Rules()
  local options = {}
  for _, id in ipairs(Games.ORDER) do
    if RULES[id] then options[#options + 1] = { value = id, label = Games.GAMES[id].label } end
  end
  table.insert(options, 1, { value = "banners", label = "Banners over Azeroth" })
  local pickedGame = options[1].value
  local gameBox = W.Cycle(f, 170, options, function(value) pickedGame = value; f:Refresh() end)
  gameBox:SetPoint("TOPLEFT", 0, -16)
  W.Label(f, L["Game"], gameBox)
  f.gameBox = gameBox
  local card = W.Card(f, " ")
  local rulesText = wrapped(card.body)
  local rulesArt = W.Hall() and card.body:CreateTexture(nil, "ARTWORK") or nil
  if rulesArt then rulesArt:SetSize(118, 118); rulesArt:SetPoint("TOPRIGHT", -4, -2) end
  -- (top corners only: the text is as tall as it needs to be, never cut to the card's middle)
  rulesText:SetPoint("TOPLEFT", 2, 0)
  rulesText:SetPoint("TOPRIGHT", card.body, "TOPRIGHT", -2, 0)
  -- the fair dice, in one strip under the rules
  local fair = W.Card(f)
  local lock = fair.body:CreateTexture(nil, "ARTWORK")
  lock:SetSize(22, 22)
  lock:SetPoint("LEFT", 2, 0)
  lock:SetTexture(icon("padlock", "INV_Misc_Key_03"))
  local fairText = wrapped(fair.body)
  fairText:SetJustifyV("MIDDLE")
  fairText:SetPoint("TOPLEFT", fair.body, "TOPLEFT", 34, 0)
  fairText:SetPoint("BOTTOMRIGHT", fair.body, "BOTTOMRIGHT", -2, 0)
  fairText:SetText(L["The dice were sealed before the game started. Neither player can change them."] .. " "
    .. L["Each addon locks in a secret number first, and every roll comes from both secrets together. Games are free: nothing is staked."])

  local function layout()
    local w, h = size(f)
    if not w then return end
    local stripH = 66
    local pickH = 46 -- the game box and its label
    local top = h - stripH - GAP
    place(card, f, 0, pickH, w, top - pickH)
    place(fair, f, 0, top + GAP, w, stripH)
    -- wrapped again at the new width
    rulesText:SetText(table.concat(RULES[pickedGame] or {}, "\n\n"))
  end
  f:SetScript("OnSizeChanged", layout)
  function f:Refresh()
    gameBox:SetValue(pickedGame)
    if card.SetTitle then card:SetTitle(pickedGame == "banners" and L["Banners over Azeroth"] or gameName(pickedGame)) end
    if rulesArt then
      rulesArt:SetTexture(pickedGame == "banners" and ICONS .. "INV_BannerPVP_02" or gameIcon(pickedGame))
      rulesText:SetPoint("TOPRIGHT", card.body, "TOPRIGHT", -132, 0)
    end
    layout()
  end
end

---------------------------------------------------------------------------
-- The section
---------------------------------------------------------------------------
local function build(body)
  W.TabbedSection(body,
    { { key = "play", label = "Play" }, { key = "records", label = "Records" }, { key = "rules", label = "How to play" } },
    { play = playTab, records = recordsTab, rules = rulesTab },
    { "GAMES_CHANGED", "ROSTER_UPDATED", "FRIENDS_CHANGED", "PARTYROLL_CHANGED", "BANNERS_CHANGED" })
end

-- our gold dice in the menu of the Hearthsquare look
if MainWindow.SECTION_ICONS then MainWindow.SECTION_ICONS.games = "dice" end

MainWindow:RegisterSection({
  id = "games", order = 22, icon = ICONS .. "INV_Misc_Dice_01",
  label = "Game Hall", line = "Play a game with a guildmate",
  build = build, onShow = function(body) body.Refresh() end,
})

-- /hsq game: back to the game, or to the Game Hall when there is none
HSQ:RegisterSlash("game", function()
  if GameHall:Shown() then GameHall:Open() else MainWindow:Open("games") end
end, L["open your game"])
