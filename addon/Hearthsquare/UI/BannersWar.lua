-- The war window of Banners over Azeroth: the war map on the left; on the right what to
-- do now, how the armies stand, and what happened; the battle card over the map. The
-- screens before and after a war are in UI/BannersSetup.lua, the map in UI/BannersBoard.lua.
--
-- It is laid out once at 1402 x 890 and scaled as a whole to the screen, or to the size
-- the player drags it to. It opens only when asked, closes in a fight and comes back
-- after it (a switch in its options).
local _, HSQ = ...
local War = HSQ:NewModule("BannersWar")
local K, B, Board, D = HSQ.WarKit, HSQ.Banners, HSQ.BannersBoard, HSQ.BannersData
local L, Util, W = HSQ.L, HSQ.Util, HSQ.Widgets
local fmt = string.format

local WIDE, HIGH = 1402, 890
War.WIDE, War.HIGH = WIDE, HIGH
local PACE = { slow = 1.7, normal = 1, fast = 0.4 }
local LIMIT = { cities = 10, short = 6 } -- rounds of the ways to play that end by themselves
local LOG = 60 -- lines kept of what happened

local f -- the window

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
local function hex(race, dark)
  local c = race and Board.COLOR[race] or Board.WILD
  local k = dark and 0.72 or 1
  return fmt("|cff%02x%02x%02x", c[1] * 255 * k, c[2] * 255 * k, c[3] * 255 * k)
end
local function who(seat) return hex(B.game.races[seat], true) .. B.Who(seat) .. "|r" end
function War.Armies(n) return Util.Plural(n, L["1 army"], L["%d armies"]) end

-- The line of an order for "What happened", or nil.
local function story(last)
  if last.kind == "place" then return fmt(L["%s: %s more in %s"], who(last.seat), War.Armies(last.n), B.Place(last.to)) end
  if last.kind == "occupy" then
    if B.City(last.to) then return fmt(L["%s: the city of %s is taken!"], who(last.seat), B.City(last.to)) end
    return fmt(L["%s: %s is taken"], who(last.seat), B.Land(last.to))
  end
  if last.kind == "march" then return fmt(L["%s: %s march to %s"], who(last.seat), War.Armies(last.n), B.Place(last.to)) end
end

---------------------------------------------------------------------------
-- Time: things that happen a moment later, and how long a move is looked at
---------------------------------------------------------------------------
local jobs = {}
local function later(seconds, fn) jobs[#jobs + 1] = { t = seconds, fn = fn } end
local function flush()
  local list = jobs
  jobs = {}
  for _, j in ipairs(list) do j.fn() end
end
local function pace() return PACE[B:Opt("speed")] or 1 end
local function moving() return B:Opt("moves") and War:IsOpen() end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function store()
  local char = HSQ.DB.char
  if type(char.games) ~= "table" then char.games = {} end
  return char.games
end

-- As large as the screen allows, or as the player left it.
local function fitScale()
  local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
  if type(sw) ~= "number" or type(sh) ~= "number" or sw < 100 or sh < 100 then return 1 end
  return math.min(sw * 0.95 / WIDE, sh * 0.93 / HIGH)
end
function War:Scale(k)
  local most = fitScale() / 0.93
  k = math.max(math.min(0.45, most), math.min(most, k or fitScale()))
  f:SetScale(k)
  if f.board then f.board:Rescaled() end
  if self.battle then self.battle.stage:Moved() end
  if self.setup and self.setup.stage then self.setup.stage:Moved() end
  return k
end
-- (a place is kept in the units of the screen, not of the scaled window)
local function savePlace()
  local x, y = f:GetCenter()
  local ux, uy = UIParent:GetCenter()
  local k = f:GetScale()
  if type(x) ~= "number" or type(ux) ~= "number" then return end
  store().war = { k = k, x = x * k - ux, y = y * k - uy }
end
local function place()
  local p = store().war
  local k = War:Scale(type(p) == "table" and tonumber(p.k) or nil)
  f:ClearAllPoints()
  f:SetPoint("CENTER", UIParent, "CENTER", type(p) == "table" and (tonumber(p.x) or 0) / k or 0, type(p) == "table" and (tonumber(p.y) or 0) / k or 0)
end

function War:Build()
  if f then return f end
  f = CreateFrame("Frame", "HearthsquareWar", UIParent)
  self.frame = f
  f:SetSize(WIDE, HIGH)
  W.Stack(f)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  table.insert(UISpecialFrames, "HearthsquareWar") -- Escape closes it
  K.Wood(f)
  K.Frame(f)

  local beam = CreateFrame("Frame", nil, f)
  beam:SetPoint("TOPLEFT", 2, -2); beam:SetPoint("TOPRIGHT", -2, -2)
  beam:SetHeight(56)
  local bt = beam:CreateTexture(nil, "BACKGROUND")
  bt:SetAllPoints(); bt:SetTexture(K.Art("beam"))
  local under = K.Fill(beam, "dark", 0.8, "BORDER")
  under:SetPoint("BOTTOMLEFT"); under:SetPoint("BOTTOMRIGHT"); under:SetHeight(3)
  beam:EnableMouse(true)
  beam:RegisterForDrag("LeftButton")
  beam:SetScript("OnDragStart", function() f:StartMoving() end)
  beam:SetScript("OnDragStop", function() f:StopMovingOrSizing(); savePlace() end)
  f.beam = beam
  f.title = K.Text(beam, 30, "gold", "title", "CENTER")
  f.title:SetPoint("CENTER", 0, 0)
  f.state = K.Text(beam, 15, "cream")
  f.state:SetPoint("LEFT", 26, 0)
  f.close = K.Button(beam, 88, 36, "crimson", L["Close"], function() War:Close() end)
  f.close:SetPoint("RIGHT", -18, 0)
  f.how = K.Button(beam, 124, 36, "stone", L["How to play"], function() War:HowTo() end)
  f.how:SetPoint("RIGHT", f.close, "LEFT", -8, 0)
  f.opts = K.Button(beam, 104, 36, "stone", L["Options"], function() War:Overlay("options") end)
  f.opts:SetPoint("RIGHT", f.how, "LEFT", -8, 0)

  -- the corner that makes the window larger or smaller
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(26, 26)
  grip:SetPoint("BOTTOMRIGHT", -3, 3)
  grip:SetFrameLevel(400)
  local g = grip:CreateTexture(nil, "OVERLAY")
  g:SetAllPoints(); g:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetScript("OnMouseDown", function(self)
    local size, left, top = tonumber(f:GetScale()), tonumber(f:GetLeft()), tonumber(f:GetTop())
    if not (size and left and top) then return end -- no place on the screen yet
    self.x, self.k, self.left, self.top = GetCursorPosition(), size, left * size, top * size
    -- the top left corner stays where it is while the size changes
    self:SetScript("OnUpdate", function()
      local now = GetCursorPosition()
      local ui = UIParent:GetEffectiveScale()
      local k = War:Scale(self.k + (now - self.x) / ui / WIDE)
      f:ClearAllPoints()
      f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", self.left / k, self.top / k)
    end)
  end)
  local function drop(self)
    if not self.x then return end
    self.x = nil
    self:SetScript("OnUpdate", nil)
    savePlace()
  end
  grip:SetScript("OnMouseUp", drop)
  grip:SetScript("OnHide", drop)
  f.grip = grip

  f:SetScript("OnUpdate", function(_, dt) HSQ.SafeCall(War.Tick, War, tonumber(dt) or 0) end)
  f:SetScript("OnShow", function() HSQ.PlaySound(844) end)
  f:SetScript("OnHide", function()
    flush()
    War.keep = nil
    B:Save()
    HSQ.PlaySound(845)
  end)
  f:Hide()
  place()
  return f
end

function War:IsOpen() return f ~= nil and f:IsShown() end

-- what: nil (the war that is on, else choosing an army), "army", "invite" (guildmates)
function War:Open(what)
  if _G.InCombatLockdown and _G.InCombatLockdown() then
    HSQ:Print(L["Not during a fight. Try again when it is over."])
    return false
  end
  HSQ.BannersStage.Warm()
  self:Build()
  B:Resume()
  if B:Invited() and not (B.game and B.game.network) then what = "invited"
  elseif B.game and what ~= "army" and what ~= "invite" then what = "war"
  elseif B.game and B.game.network then what = B:Status() and B:Status().state == "hosting" and "invite" or "war" end
  f:Show()
  if what == "war" then self:ShowWar()
  else
    self:ShowSetup()
    if what == "invite" or what == "invited" then self:Overlay(what) end
  end
  return true
end
function War:Close() if f then f:Hide() end end
function War:Toggle() if self:IsOpen() then self:Close() else self:Open() end end
function War:HowTo()
  if self:IsOpen() or self:Open() then self:Overlay(self.over == "howto" and "" or "howto") end
end
-- the rules in plain words (also on the How to play tab of the Game Hall)
function War.Rules()
  return {
    L["Two to four armies fight over the 43 lands of Kalimdor and the Eastern Kingdoms. Your army starts in its capital. Lands nobody holds have their own defenders."],
    L["Your turn has three steps. Muster: place your fresh armies on your lands. Attack: as often as you like, from a land with two armies or more into a land beside it. March: move armies once between your own lands, and your turn ends."],
    L["You throw up to three dice, the defender up to two, or three in a city. The highest dice are compared, then the next. The lower one loses an army; a tie goes to the defender."],
    L["Fresh armies come from your lands, your cities and whole realms. Take at least one land in your turn and you get a spoil. Three spoils bring more armies."],
    L["Roads, boats, zeppelins and the Deeprun Tram join lands that do not touch. There are five ways to play, each with its own goal."],
  }
end

---------------------------------------------------------------------------
-- The war screen
---------------------------------------------------------------------------
local function rowOf(parent, i)
  local r = CreateFrame("Frame", nil, parent)
  r:SetSize(320, 45)
  r:SetPoint("TOP", 0, -48 - (i - 1) * 50)
  r.fill = K.Fill(r, "wine")
  r.fill:SetAllPoints()
  K.Fade(r, "HORIZONTAL", 0, 0.55, "dark", "BORDER"):SetAllPoints()
  r.edge = K.Edge(r, "dark", 1)
  r.name = K.Text(r, 15, "cream")
  r.name:SetPoint("TOPLEFT", 10, -6); r.name:SetPoint("RIGHT", -56, 0)
  r.line = K.Text(r, 12, "soft")
  r.line:SetPoint("BOTTOMLEFT", 10, 6); r.line:SetPoint("RIGHT", -56, 0)
  r.count = K.Text(r, 20, "cream", nil, "RIGHT")
  r.count:SetPoint("RIGHT", -12, 0)
  return r
end

function War:BuildWar()
  if self.war then return end
  local war = CreateFrame("Frame", nil, f)
  war:SetPoint("TOPLEFT", 0, -58); war:SetPoint("BOTTOMRIGHT")
  self.war = war
  -- the map
  local scale = 800 / D.H
  local board = Board.New(war, scale)
  board.frame:SetPoint("TOPLEFT", 20, -16)
  local rim = CreateFrame("Frame", nil, war)
  rim:SetAllPoints(board.frame)
  rim:SetFrameLevel(board.frame:GetFrameLevel() + 12)
  K.Frame(rim)
  f.board = board
  board.onClick = function(id) War:Click(id) end
  board.onHover = function(id) War:Point(id) end
  -- what lies under the mouse, at the foot of the map
  local tag = CreateFrame("Frame", nil, rim)
  tag:SetPoint("BOTTOM", 0, 10); tag:SetSize(620, 32)
  K.Fill(tag, "shade", 0.82):SetAllPoints(); K.Edge(tag, "brass", 1)
  tag.text = K.Text(tag, 16, "cream", nil, "CENTER")
  tag.text:SetPoint("LEFT", 10, 0); tag.text:SetPoint("RIGHT", -10, 0)
  tag:Hide()
  self.tag = tag

  local x = 20 + D.W * scale + 16
  local w = WIDE - x - 20
  -- what to do now
  local p = K.Paper(war)
  p:SetPoint("TOPLEFT", x, -14); p:SetSize(w, 304)
  p.text = K.Text(p, 14, "ink", nil, "CENTER")
  p.text:SetPoint("TOP", 0, -46); p.text:SetWidth(w - 40); p.text:SetHeight(52)
  p.text:SetWordWrap(true); p.text:SetJustifyV("MIDDLE")
  p.step = K.Stepper(p, w - 48, L["All"], function() War:Panel() end)
  p.step:SetPoint("TOP", 0, -104)
  p.dice = {}
  for n = 1, 3 do
    local b = K.Button(p, 96, 38, "stone", tostring(n), function() War.throw = n; War:Panel() end, 17)
    b:SetPoint("TOP", (n - 2) * 104, -104)
    p.dice[n] = b
  end
  p.speed = K.Choice(p, w - 48, 34, { { "slow", L["Slow"] }, { "normal", L["Normal"] }, { "fast", L["Fast"] } }, function(v) B:SetOpt("speed", v) end)
  p.speed:SetPoint("TOP", 0, -106)
  p.main = K.Button(p, w - 48, 48, "crimson", "", function() War:Press("main") end, 17)
  p.main:SetPoint("TOP", 0, -150)
  p.second = K.Button(p, w - 48, 38, "stone", "", function() War:Press("second") end)
  p.second:SetPoint("TOP", 0, -204)
  p.third = K.Button(p, w - 48, 38, "stone", "", function() War:Press("third") end)
  p.third:SetPoint("TOP", 0, -248)
  self.panel = p
  -- how the armies stand
  local t = K.Paper(war, L["The war table"])
  t:SetPoint("TOPLEFT", p, "BOTTOMLEFT", 0, -6); t:SetSize(w, 304)
  t.rows = {}
  for i = 1, 4 do t.rows[i] = rowOf(t, i) end
  t.goal = K.Text(t, 13, "ink", nil, "CENTER")
  t.goal:SetPoint("BOTTOM", 0, 12); t.goal:SetWidth(w - 36); t.goal:SetHeight(34); t.goal:SetWordWrap(true); t.goal:SetJustifyV("MIDDLE")
  self.table = t
  -- what happened: the newest line on top, the wheel turns back
  local h = K.Paper(war, L["What happened"])
  h:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -6); h:SetSize(w, HIGH - 58 - 14 - 304 - 304 - 12 - 12)
  h.lines, h.at = {}, 0
  for i = 1, 6 do
    local l = K.Text(h, 13, "ink")
    l:SetPoint("TOPLEFT", 22, -46 - (i - 1) * 21); l:SetPoint("RIGHT", -18, 0)
    h.lines[i] = l
  end
  h:EnableMouseWheel(true)
  h:SetScript("OnMouseWheel", function(_, d) h.at = math.max(0, math.min(#War.log - #h.lines, h.at - d)); War:History() end)
  self.happened = h
  self.log = self.log or {}
  self:BuildBattle(rim)
end

function War:ShowWar()
  self:BuildWar()
  if self.setup then self.setup:Hide() end
  self:Overlay(nil)
  self.war:Show()
  f.opts:Show()
  if self.onGame ~= B.game then -- another war than the one drawn last
    self.onGame = B.game
    self.log, self.from, self.to, self.mode, self.keep, self.seen, self.throw = {}, nil, nil, "attack", nil, nil, 3
    self.happened.at = 0
    self.battle:Hide()
    self.resultSeen = nil
  end
  local g = B.game
  f.title:SetText(B.ModeName(g.mode))
  f.board:Halt()
  self.busy = 0
  self:Sync()
end

-- Everything as it stands now, without any movement.
function War:Sync()
  local g = B.game
  if not g or not self.war then return end
  local s = g.view(1)
  self.view, self.seen = s, s.seq
  f.board:Show(s, g.races)
  self:Panel(); self:Table(); self:History()
  if s.phase == "finished" and not self.resultSeen then self.resultSeen = true; self:Overlay("result") end
end

local function mySeat() return B.game and B.game.localSeat or 1 end

-- Whose decision is it? "me", "defend" (my dice), "computer", "other" (a guildmate), "wait" (the table)
function War:Turn()
  local g, s = B.game, self.view
  if s.phase == "finished" then return "over" end
  if g.network then
    if g.stopped then return "closed" end
    if g.computerTurn() then return "computer" end
    if g.waiting() then return (g.paused() or g.rolling) and "wait" or "other" end
  end
  if s.phase == "battle" and s.battle.manual then return s.battle.defender == mySeat() and "defend" or "other" end
  if s.seat == mySeat() and not (g.cpu and g.cpu[s.seat]) then return "me" end
  return "computer"
end

---------------------------------------------------------------------------
-- What to do now
---------------------------------------------------------------------------
local WHY_TEXT = {
  hosting = "Waiting for the invited players.", paused = "The table master stopped the war for a moment.",
  blocked = "Waiting for a player who is away: in a fight, in an instance or loading.", syncing = "Catching up with the war.",
  waiting = "Your order is on its way.", rolling = "The dice are being sealed by two players.",
}
local function income()
  local g = B.game
  local i = g.income and g.income()
  if not i then return nil end
  local out = { fmt(L["lands %d"], i.base) }
  if i.cities > 0 then out[#out + 1] = fmt(L["cities %d"], i.cities) end
  if i.realms > 0 then out[#out + 1] = fmt(L["whole realms %d"], i.realms) end
  if i.trades > 0 then out[#out + 1] = fmt(L["spoils %d"], i.trades) end
  return fmt(L["This turn: %s."], table.concat(out, ", "))
end

-- Fills the panel. what: { title, text, step = {lo, hi, value}, dice = most, speed, main, second, third }
-- (main, second, third: { label, function, reason it is off })
local function fill(p, what)
  p.title:SetText(what.title); K.Fit(p.title, p:GetWidth() - 40, 14)
  p.text:SetText(what.text or "")
  p.step:SetShown(what.step ~= nil)
  if what.step then
    local key = what.step.key
    if p.step.key ~= key or p.step.hi ~= what.step[2] or p.step.lo ~= what.step[1] then
      p.step.key = key
      p.step:Range(what.step[1], what.step[2], what.step[3])
    end
  end
  for n, b in ipairs(p.dice) do
    b:SetShown(what.dice ~= nil)
    if what.dice then b:SetOn(n <= what.dice); b:SetLook(n == War.throw and "gold" or "stone") end
  end
  p.speed:SetShown(what.speed == true)
  if what.speed then p.speed:Pick(B:Opt("speed")) end
  for _, k in ipairs({ "main", "second", "third" }) do
    local b, d = p[k], what[k]
    b:SetShown(d ~= nil)
    b.act = d and d[2]
    if d then b:SetLabel(d[1]); b:SetOn(d[3] == nil, d[3]); b.tip, b.tipBody = d.tip and d[1], d.tip end
  end
end

function War:Press(key)
  local act = self.panel[key].act
  if act then act() end
end

function War:Panel()
  local g, s, p = B.game, self.view, self.panel
  if not g or not s then return end
  local turn = self:Turn()
  local me = mySeat()
  local round = LIMIT[g.mode] and fmt(L["Round %d of %d"], s.round, LIMIT[g.mode]) or fmt(L["Round %d"], s.round)
  local clock = g.network and g.clockText and g.clockText()
  f.state:SetText(round .. (turn == "over" and "" or ", " .. (s.seat == me and L["your turn"] or fmt(L["now playing: %s"], B.Who(s.seat)))) .. (clock and "   " .. clock or ""))
  local pos = s.pos
  local function where(id) return B.Place(id) end

  if turn == "over" then
    return fill(p, { title = L["The war is over"], text = B.Won(s, me) and L["Your banners fly over Azeroth."] or L["Another day, another war."],
      main = { L["See the result"], function() War:Overlay("result") end }, second = { L["New war"], function() War:NewWar() end } })
  elseif turn == "closed" then
    return fill(p, { title = L["The table is closed"], text = L["The table master left, or the connection broke."],
      main = { L["Back"], function() B:Leave(); War:Open("army") end } })
  elseif turn == "wait" then
    local st = B:Status()
    local text = st and WHY_TEXT[st.state]
    return fill(p, { title = L["One moment"], text = text and L[text] or "",
      third = { L["Leave the war"], function() War:GiveUp() end } })
  elseif turn == "other" then
    return fill(p, { title = L["A guildmate plays"], text = fmt(L["Now playing: %s."], B.Who(s.phase == "battle" and s.battle.defender or s.seat)) })
  elseif turn == "computer" then
    if (self.busy or 0) > 0 and s.seat == me then return end -- (my last move still plays)
    return fill(p, { title = L["The others move"], text = fmt(L["Now playing: %s."], who(s.seat)), speed = true,
      main = not g.network and { L["Skip to my turn"], function() War:Skip() end } or nil })
  elseif turn == "defend" then
    local b = s.battle
    if not self.defending then self.defending = true; self.throw = b.defenseMax end
    self.throw = math.min(self.throw or 1, b.defenseMax)
    return fill(p, { title = fmt(L["Defend %s"], where(b.to)), text = fmt(L["%s attacks with %s against your %d."], who(s.seat), War.Armies(pos[b.from].armies), pos[b.to].armies),
      dice = b.defenseMax, main = { L["Throw the dice"], function() War:Order({ kind = "defend", n = War.throw }) end } })
  end
  self.defending = nil
  local playing = (self.busy or 0) > 0 and L["Wait for the dice."] or nil

  if s.phase == "muster" then
    local at = self.to and pos[self.to] and pos[self.to].owner == me and self.to or nil
    return fill(p, { title = L["Muster"], text = (at and fmt(L["%s to place. More in %s?"], War.Armies(s.muster), where(at)) or fmt(L["You have %s to place."], War.Armies(s.muster)) .. " " .. L["Click a land of yours."])
        .. "\n" .. (income() or ""),
      step = { 1, s.muster, s.muster, key = "muster" .. s.seq },
      main = { at and fmt(L["Place %d in %s"], p.step.key == "muster" .. s.seq and p.step.value or s.muster, where(at)) or L["Place the armies"], function() War:Place() end, not at and L["Click one of your lands on the map first."] or playing } })
  elseif s.phase == "occupy" then
    local b = s.battle
    local most = pos[b.from].armies - 1
    return fill(p, { title = fmt(L["%s is yours!"], where(b.to)), text = fmt(L["How many armies move in? At least %d must."], b.minimum),
      step = { b.minimum, most, most, key = "occupy" .. s.seq },
      main = { L["Move in"], function() War:Order({ kind = "occupy", n = p.step.value }) end, playing } })
  end

  local from, to = self.from, self.to
  if self.mode == "march" then
    local ready = from and to
    return fill(p, { title = L["March"], text = not from and L["Pick a land of yours whose armies should move, or end your turn."]
        or not to and fmt(L["From %s to where? The green lands can be reached."], where(from))
        or fmt(L["From %s to %s. The march ends your turn."], where(from), where(to)),
      step = ready and { 1, pos[from].armies - 1, pos[from].armies - 1, key = "march" .. from .. to .. s.seq } or nil,
      main = ready and { L["March and end the turn"], function() War:Order({ kind = "march", from = from, to = to, n = p.step.value }) end } or nil,
      second = { ready and L["End the turn, no march"] or L["End the turn"], function() War:Order({ kind = "pass" }) end },
      third = { L["Back to attacks"], function() War:Mode("attack") end } })
  end
  local ready = from and to
  local most = from and math.min(3, pos[from].armies - 1) or 0
  if ready then self.throw = math.max(1, math.min(self.throw or 3, most)) end
  if self.keep then
    return fill(p, { title = L["Attack"], text = fmt(L["From %s to %s, %d against %d."], where(self.keep.from), where(self.keep.to), pos[self.keep.from].armies, pos[self.keep.to].armies),
      main = { L["Stop"], function() War.keep = nil; War:Panel() end } })
  end
  return fill(p, { title = L["Attack"], text = not from and (self:CanAny() and L["Pick a land of yours with two armies or more. The red lands are the ones it can attack."] or L["None of your lands can attack now."])
      or not to and fmt(L["From %s to where? The red lands can be attacked."], where(from))
      or fmt(L["From %s to %s, %d against %d."], where(from), where(to), pos[from].armies, pos[to].armies) .. "\n" .. L["Pick how many dice you throw."],
    dice = ready and most or nil,
    main = ready and { L["Throw the dice"], function() War:Throw() end, playing } or nil,
    second = ready and { L["Attack until it ends"], function() War.keep = { from = from, to = to }; War:Throw() end, playing,
      tip = L["Throws again and again until the land is yours or you have 3 armies left. You can stop it at any time."] } or nil,
    third = { L["End attacks, march"], function() War:Mode("march") end, playing } })
end

function War:CanAny()
  local g, s = B.game, self.view
  for a, c in pairs(s.pos) do
    if c.owner == s.seat and c.armies > 1 then
      for b in pairs(Board.Roads()[a] or {}) do if s.pos[b] and g.canAttack(a, b, mySeat()) then return true end end
    end
  end
  return false
end

---------------------------------------------------------------------------
-- How the armies stand
---------------------------------------------------------------------------
function War:Table()
  local g, s, t = B.game, self.view, self.table
  local sum = {}
  for i = 1, #g.races do sum[i] = { lands = 0, cities = 0, armies = 0 } end
  for id, c in pairs(s.pos) do
    local e = sum[c.owner]
    if e then
      e.lands, e.armies = e.lands + 1, e.armies + c.armies
      if D.ZONES[id].city then e.cities = e.cities + 1 end
    end
  end
  self.sum = sum
  for i, r in ipairs(t.rows) do
    local race = g.races[i]
    r:SetShown(race ~= nil)
    if race then
      local c, e = Board.COLOR[race], sum[i]
      local out = s.alive and s.alive[i] == false
      r.fill:SetColorTexture(c[1] * 0.62, c[2] * 0.62, c[3] * 0.62, out and 0.35 or 1) -- fixed color: the color of the army
      local army, name = B.Army(race), B.Who(i)
      if i == mySeat() then name = fmt(L["%s, you"], army) elseif name ~= army then name = name .. ", " .. army end
      if s.teams and i ~= mySeat() and s.teams[i] == s.teams[mySeat()] then name = fmt(L["%s, with you"], name) end
      r.name:SetText(name); K.Fit(r.name, 250, 11)
      local line = out and L["Out of the war"] or Util.Plural(e.cities, L["1 city"], L["%d cities"]) .. ", " .. Util.Plural(e.lands, L["1 land"], L["%d lands"])
      if not out and s.scores and s.scores[i] then line = line .. ", " .. fmt(L["%d points"], s.scores[i]) end
      if not out and s.spoils[i] > 0 then line = line .. ", " .. fmt(L["spoils %d"], s.spoils[i]) end
      r.line:SetText(line)
      r.count:SetText(out and "" or tostring(e.armies))
      r.edge:Tone(i == s.seat and s.phase ~= "finished" and "bright" or "dark")
    end
  end
  local goal
  if g.mode == "secret" and s.order and D.REALMS[s.order] then goal = fmt(L["Your secret order: conquer all of %s."], L[D.REALMS[s.order][1]])
  elseif g.mode == "cities" then goal = fmt(L["Goal: hold %d cities when your turn begins."], s.target or 4)
  elseif g.mode == "short" then goal = L["Goal: the most points after six rounds. A city is worth 3, a land 1."]
  elseif g.mode == "alliance" then goal = L["Goal: take every capital the other side started in."]
  else goal = L["Goal: defeat every other army."] end
  t.goal:SetText(goal)
end

function War:Tell(text)
  if not text then return end
  table.insert(self.log, 1, text)
  self.log[LOG + 1] = nil
end
function War:History()
  local h = self.happened
  for i, l in ipairs(h.lines) do
    local text = self.log[i + h.at]
    l:SetText(text or (i == 1 and #self.log == 0 and (self.view.round > 1 and L["The war goes on."] or L["The war begins."]) or ""))
    K.Fit(l, h:GetWidth() - 42, 10)
  end
end

-- The land under the mouse, in words
function War:Point(id)
  local tag, s = self.tag, self.view
  local c = id and s and s.pos[id]
  tag:SetShown(c ~= nil)
  if not c then return end
  local name = B.City(id) and B.City(id) .. ", " .. B.Land(id) or B.Land(id)
  tag.text:SetText(fmt("%s   %s%s|r   %s", name, hex(B.game.races[c.owner]), c.owner > 0 and B.Who(c.owner) or L["Nobody"], War.Armies(c.armies)))
  K.Fit(tag.text, 600, 11)
end

---------------------------------------------------------------------------
-- My moves
---------------------------------------------------------------------------
function War:Order(order)
  if (self.busy or 0) > 0 then return false end
  local ok, why = B:Play(order)
  if not ok then
    self.keep = nil
    if why == "witness" or why == "connection" then HSQ:Print(L["The other players cannot be reached right now. Try again in a moment."]) end
    self:Sync()
  elseif why == "pending" then self:Panel() end
  return ok
end

function War:Mode(mode)
  self.mode = mode
  self:Pick(nil)
end

-- The land the next order goes out from, with everything it can reach.
function War:Pick(from, to)
  local g, s = B.game, self.view
  local targets
  if from and s.phase == "attack" then
    targets = {}
    if self.mode == "march" then
      for id, c in pairs(s.pos) do if id ~= from and c.owner == s.seat and g.canMarch(from, id, mySeat()) then targets[id] = "march" end end
    else
      for id in pairs(Board.Roads()[from] or {}) do if s.pos[id] and g.canAttack(from, id, mySeat()) then targets[id] = "attack" end end
    end
    if not next(targets) then from, targets = nil, nil end
  end
  self.from, self.to = from, to
  f.board:Mark(from or (s.phase == "muster" and to or nil), targets, from and to or nil)
  self:Panel()
  return from ~= nil
end

function War:Click(id)
  local s = self.view
  if not s or (self.busy or 0) > 0 or self.keep or self:Turn() ~= "me" then return end
  if id == "back" then return self:Pick(nil) end
  local c = id and s.pos[id]
  if not c then return end
  local mine = c.owner == s.seat
  if s.phase == "muster" then
    if not mine then return end
    if self.to == id then return self:Place() end
    HSQ.PlaySound(856)
    return self:Pick(nil, id)
  elseif s.phase == "attack" then
    local t = self.from and f.board.targets and f.board.targets[id]
    if t then
      if self.to == id then
        if t == "attack" then return self:Throw() end
        return self:Order({ kind = "march", from = self.from, to = id, n = self.panel.step.value })
      end
      HSQ.PlaySound(856)
      if t == "attack" and self.to ~= id then self.throw = 3 end
      return self:Pick(self.from, id)
    elseif mine and c.armies > 1 then
      HSQ.PlaySound(856)
      self:Pick(id)
    end
  end
end

function War:Place()
  if self.to and self.view.phase == "muster" then self:Order({ kind = "place", to = self.to, n = self.panel.step.value }) end
end
function War:Throw()
  local a = self.keep or self
  if not a.from or not a.to then return end
  local c = self.view.pos[a.from]
  self:Order({ kind = "attack", from = a.from, to = a.to, n = math.min(self.keep and 3 or self.throw or 3, c.armies - 1) })
end

function War:GiveUp()
  W.Confirm("HEARTHSQUARE_WAR_GIVEUP", B.game and B.game.network and L["Leave this war? The others go on without you, or the table closes if it is yours."] or L["Give up this war?"], function()
    B:GiveUp()
    War.onGame = nil
    War:Open("army")
  end)
end
function War:NewWar()
  if B.game and B.game.network then
    if self.view and self.view.phase ~= "finished" and not B.game.stopped then return self:GiveUp() end
    B:Leave()
  end
  self:ShowSetup()
end

---------------------------------------------------------------------------
-- A move is shown
---------------------------------------------------------------------------
function War:OnMove()
  local g = B.game
  if not self:IsOpen() or not self.war or not self.war:IsShown() or self.onGame ~= g then return end
  flush()
  local last, s, old = g.last(), g.view(1), self.view
  if not last or s.seq == self.seen then return end
  self.view, self.seen = s, s.seq
  local k = moving() and pace() or 0
  local me = mySeat()
  local races = g.races
  local function settle() f.board:Show(s, races); self:Table() end
  if last.kind ~= "resolve" then self:Tell(story(last)) end

  if last.kind == "attack" then
    self.busy = 0.8 * k
    f.board:Show(s, races)
    f.board:Mark(last.from, nil, last.to)
    self:Fight(old, last, k)
  elseif last.kind == "resolve" then
    self.busy = (last.seat == me and 1.25 or 1.7) * k
    self:Battle(last)
    if last.seat ~= me then f.board:Mark(last.from, nil, last.to) end
    self:Fight(old, last, k)
    if k > 0 then later(0.75 * k, settle) else settle() end
    -- the lines of one battle become one line
  elseif last.kind == "occupy" or last.kind == "march" then
    self.fought = nil
    self.battle:Close(0.2)
    self.busy = 1.0 * k
    f.board:Mark(nil)
    if k > 0 then
      f.board:March(last.from, last.to, races[last.seat], 0.9 * k, settle)
      later(1.0 * k, function() f.board:Halt(); settle() end)
    else settle() end
    if last.kind == "occupy" and B.City(last.to) then HSQ.PlaySound(8455) end
  else
    self.fought = nil
    self.battle:Close(0.2)
    self.busy = (last.kind == "place" and 0.55 or 0.25) * k
    f.board:Mark(last.kind == "place" and last.to or nil)
    settle()
  end
  self.busy = math.max(self.busy, 0.01) -- (without moving armies too: the next frame puts the marks and the buttons right)
  -- whose move it is next
  if last.kind == "occupy" and last.seat == me and s.phase == "attack" then
    self.keep, self.from, self.to = nil, last.to, nil -- the winner goes on from the new land
  elseif s.seat ~= me or s.phase ~= "attack" or (old and old.seat ~= s.seat) then
    self.from, self.to = nil, nil
    if s.phase ~= "attack" then self.mode = "attack" end
  end
  if s.seat == me and old and old.seat ~= me then
    self.mode, self.keep, self.throw = "attack", nil, 3
    later(self.busy, function() HSQ.PlaySound(8960) end)
  end
  self:Table(); self:History(); self:Panel()
end

-- One battle, however many throws, is one line of the story.
function War:Battle(last)
  local g = B.game
  local rival = last.rival or 0
  local e = self.fought
  if not (e and e.from == last.from and e.to == last.to) then
    e = { from = last.from, to = last.to, a = 0, d = 0 }
    self.fought = e
    table.insert(self.log, 1, "")
    self.log[LOG + 1] = nil
  end
  e.a, e.d = e.a + last.attackLoss, e.d + last.defenseLoss
  self.log[1] = fmt(L["%s: battle for %s, lost %d, beat %d"], who(last.seat), B.Place(last.to), e.a, e.d)
  if rival == mySeat() and g then HSQ.PlaySound(3175) end
end

-- The computer's armies until it is my turn, at once.
function War:Skip()
  flush()
  self.skipping = true
end

function War:Tick(dt)
  if self.setup and self.setup:IsShown() then self:SetupTick(dt) end
  local g = B.game
  if not self.war or not self.war:IsShown() then return end
  f.board:Tick(dt)
  self.battle:Tick(dt)
  for i = #jobs, 1, -1 do
    local j = jobs[i]
    j.t = j.t - dt
    if j.t <= 0 then table.remove(jobs, i); j.fn() end
  end
  if not g or not self.view then return end
  if g.network then
    self.clock = (self.clock or 0) - dt
    if self.clock <= 0 then self.clock = 0.5; self:Panel() end
  end
  if self.skipping then
    local fast = B:Opt("moves")
    for _ = 1, 12 do -- (a few moves a frame: the game never stands still)
      if self:Turn() ~= "computer" or g.network then self.skipping = nil; break end
      B.quiet = true
      local ok = B:Step()
      B.quiet = nil
      if not ok then self.skipping = nil; break end
      local last = g.last()
      self.view = g.view(1)
      if last.kind == "resolve" then self:Battle(last) else self.fought = nil; self:Tell(story(last)) end
    end
    self.seen = self.view.seq
    if not self.skipping then
      self.battle:Close(0)
      self.busy, self.mode, self.throw = 0, "attack", 3
      f.board:Halt()
      self:Pick(nil); self:Sync()
      if fast then HSQ.PlaySound(8960) end
    end
    return
  end
  if self.busy and self.busy > 0 then
    self.busy = self.busy - dt
    if self.busy > 0 then return end
    self.busy = 0
    if self.keep then
      local a = self.keep
      local mine, theirs = self.view.pos[a.from], self.view.pos[a.to]
      if self.view.phase == "attack" and theirs.owner ~= self.view.seat and mine.armies > 3 then return self:Throw() end
      self.keep = nil
    end
    if self:Turn() == "me" and self.view.phase == "attack" then
      local a, t = self.from, self.to
      if a and t and not (self.mode == "march" or g.canAttack(a, t, mySeat())) then t = nil end
      if a then self:Pick(a, t) else self:Pick(nil) end
    elseif self:Turn() ~= "computer" then
      f.board:Mark(nil)
      self:Panel()
    end
    if self.view.phase == "finished" and not self.resultSeen then self.resultSeen = true; self:Overlay("result") end
    return
  end
  if self:Turn() == "computer" and not self.over and not (g.behind and g.behind()) then
    self.idle = (self.idle or 0) + dt
    if self.idle >= (moving() and 0.25 * pace() or 0) then
      self.idle = 0
      B:Step()
    end
  end
end

---------------------------------------------------------------------------
-- The battle card
---------------------------------------------------------------------------
local TOWN = { [1429] = "stormwind", [1411] = "orgrimmar", [1412] = "thunderbluff", [1420] = "undercity", [1426] = "ironforge",
  [1438] = "darnassus", [1416] = "dalaran", [1445] = "theramore", [1413] = "crossroads", [1436] = "sentinelhill", [1424] = "southshore",
  [1421] = "sepulcher", [1431] = "darkshire", [1433] = "lakeshire", [1437] = "menethil", [1434] = "bootybay", [1446] = "gadgetzan", [1452] = "everlook" }
function War.PlacePicture(id)
  local media = HSQ.MediaData
  local file = TOWN[id] and media.towns[TOWN[id]] or "Backdrops\\pass"
  return media.root .. file
end

local PIPS = { { 5 }, { 1, 9 }, { 1, 5, 9 }, { 1, 3, 7, 9 }, { 1, 3, 5, 7, 9 }, { 1, 3, 4, 6, 7, 9 } }
local function die(parent)
  local d = CreateFrame("Frame", nil, parent)
  d:SetSize(46, 46)
  K.Fill(d, "dark", 0.9):SetAllPoints()
  d.fill = K.Fill(d, "wine", nil, "BORDER")
  d.fill:SetPoint("TOPLEFT", 2, -2); d.fill:SetPoint("BOTTOMRIGHT", -2, 2)
  K.Fade(d, "VERTICAL", 0.35, 0, "dark", "ARTWORK"):SetAllPoints(d.fill)
  K.Edge(d, "cream", 1, -2)
  d.pips = {}
  for i = 1, 9 do
    local t = Board.Piece(d, "dot", 0, 0, "OVERLAY", 2)
    t:ClearAllPoints()
    t:SetSize(12, 12)
    t:SetPoint("CENTER", ((i - 1) % 3 - 1) * 12, (1 - math.floor((i - 1) / 3)) * 12)
    d.pips[i] = t
  end
  function d:Face(n)
    self.face = n
    local on = {}
    for _, i in ipairs(PIPS[n] or {}) do on[i] = true end
    for i, t in ipairs(self.pips) do t:SetShown(on[i] == true) end
  end
  return d
end

function War:BuildBattle(over)
  local c = CreateFrame("Frame", nil, over)
  c:SetSize(570, 262)
  c:SetFrameLevel(over:GetFrameLevel() + 5)
  c:EnableMouse(true)
  c.back = c:CreateTexture(nil, "BACKGROUND", nil, -6)
  c.back:SetAllPoints()
  K.Fade(c, "VERTICAL", 0.95, 0.25, "shade", "BORDER"):SetAllPoints()
  local head = K.Fade(c, "VERTICAL", 0, 0.85, "shade", "BORDER", 1)
  head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT"); head:SetHeight(70)
  c.stage = HSQ.BannersStage.New(c, 570, 262, c:GetFrameLevel() + 2)
  local top = CreateFrame("Frame", nil, c)
  top:SetAllPoints(); top:SetFrameLevel(c:GetFrameLevel() + 6)
  K.Frame(top)
  c.title = K.Text(top, 24, "gold", "title", "CENTER")
  c.title:SetPoint("TOP", 0, -14)
  c.line = K.Text(top, 15, "cream", nil, "CENTER")
  c.line:SetPoint("BOTTOM", 0, 14)
  c.left, c.right = K.Text(top, 14, "cream", nil, "LEFT"), K.Text(top, 14, "cream", nil, "RIGHT")
  c.left:SetPoint("BOTTOMLEFT", 16, 14); c.right:SetPoint("BOTTOMRIGHT", -16, 14)
  c.a, c.d = {}, {}
  for i = 1, 3 do
    c.a[i], c.d[i] = die(top), die(top)
    c.a[i]:SetPoint("TOPRIGHT", top, "TOP", -12, -56 - (i - 1) * 51)
    c.d[i]:SetPoint("TOPLEFT", top, "TOP", 12, -56 - (i - 1) * 51)
  end
  function c:Close(seconds) if self:IsShown() then self.gone = seconds or 0 end end
  function c:Tick(dt)
    if not self:IsShown() then return end
    self.stage:Tick(dt)
    if self.gone then
      self.gone = self.gone - dt
      if self.gone <= 0 then self.gone = nil; self:Hide(); return end
    end
    if self.rolling then
      self.rolling = self.rolling - dt
      if self.rolling <= 0 then self.rolling = nil; self:Land() return end
      self.flip = (self.flip or 0) - dt
      if self.flip <= 0 then
        self.flip = 0.07
        for _, set in ipairs({ self.a, self.d }) do
          for _, d in ipairs(set) do if d:IsShown() then d:Face(math.random(1, 6)) end end
        end
      end
    end
  end
  c:SetScript("OnHide", function() c.rolling, c.gone = nil, nil end)
  c:Hide()
  self.battle = c
end

-- Two armies face each other: declared (no dice yet) or thrown.
function War:Fight(old, last, k)
  local c, g = self.battle, B.game
  local rival = last.rival or 0
  local races = g.races
  local mine, theirs = races[last.seat], races[rival]
  c.gone = nil
  -- away from the two lands: at the top of the map, or at its foot
  local z1, z2 = D.ZONES[last.from], D.ZONES[last.to]
  local low = math.min(z1.y, z2.y) < D.H * 0.42
  c:ClearAllPoints()
  c:SetPoint(low and "BOTTOM" or "TOP", 0, low and 54 or -24)
  if c.at ~= last.to then
    c.at = last.to
    HSQ.Skin:FitPlate(c.back, War.PlacePicture(last.to), 570, 262)
    c.title:SetText(fmt(L["The battle for %s"], B.Place(last.to))); K.Fit(c.title, 520, 14)
  end
  c.stage:Put("a1", { race = mine, kind = "rider", x = 95, y = 200, size = 2.3 })
  c.stage:Put("a2", { race = mine, kind = "soldier", x = 172, y = 212, size = 2.1 })
  if theirs then
    c.stage:Put("d1", { race = theirs, kind = "rider", x = 475, y = 200, size = 2.3, flip = true })
    c.stage:Put("d2", { race = theirs, kind = "soldier", x = 398, y = 212, size = 2.1, flip = true })
  else
    -- wild lands: nobody's army, no banner to fly
    c.stage:Drop("d1"); c.stage:Drop("d2")
  end
  local function tint(set, race, list)
    local col = race and Board.COLOR[race] or Board.WILD
    for i, d in ipairs(set) do
      d:SetShown(list ~= nil and list[i] ~= nil)
      d.fill:SetColorTexture(col[1] * 0.8, col[2] * 0.8, col[3] * 0.8, 1) -- fixed color: the color of the army
      d:SetAlpha(1)
    end
  end
  local cells = (old or self.view).pos
  c.left:SetText(fmt("%s  %d", B.Who(last.seat), cells[last.from].armies))
  c.right:SetText(fmt("%d  %s", cells[last.to].armies, B.Who(rival)))
  c.line:SetText("")
  if last.kind == "resolve" then
    local a, d = { unpack(last.attack) }, { unpack(last.defense) }
    table.sort(a, function(x, y) return x > y end); table.sort(d, function(x, y) return x > y end)
    tint(c.a, mine, a); tint(c.d, theirs, d)
    c.last, c.sorted = last, { a, d }
    c:Show()
    if k > 0 then
      c.rolling = 0.7 * k
      HSQ.RollFx.Sound("roll")
      c.stage:Act("a2", "attack")
    else c:Land() end
  else
    tint(c.a, mine); tint(c.d, theirs)
    c.last = nil
    c.line:SetText(L["The armies meet."])
    c:Show()
  end
  function c:Land()
    if not self.last then return end
    local a, d = self.sorted[1], self.sorted[2]
    for i, box in ipairs(self.a) do if a[i] then box:Face(a[i]) end end
    for i, box in ipairs(self.d) do if d[i] then box:Face(d[i]) end end
    for i = 1, math.min(#a, #d) do (a[i] > d[i] and self.d or self.a)[i]:SetAlpha(0.42) end
    for i = math.min(#a, #d) + 1, 3 do self.a[i]:SetAlpha(0.42); self.d[i]:SetAlpha(0.42) end
    local now = War.view.pos
    self.left:SetText(fmt("%s  %d", B.Who(self.last.seat), now[self.last.from].armies))
    self.right:SetText(fmt("%d  %s", now[self.last.to].armies, B.Who(self.last.rival or 0)))
    self.line:SetText(now[self.last.to].armies == 0 and L["The land is won!"] or fmt(L["Lost: %d and %d"], self.last.attackLoss, self.last.defenseLoss))
    if self.last.defenseLoss > 0 then self.stage:Act("d2", now[self.last.to].armies == 0 and "fall" or "hit") else self.stage:Act("d2", "attack") end
    if self.last.attackLoss > 0 then self.stage:Act("a2", "hit") elseif now[self.last.to].armies == 0 then self.stage:Act("a2", "cheer") end
    if k > 0 then HSQ.RollFx.Sound("land") end
    if self.last.seat ~= mySeat() then self:Close(1.1) end
  end
  if k == 0 and last.kind == "resolve" then c:Land() end
end

---------------------------------------------------------------------------
-- Waking up
---------------------------------------------------------------------------
function War:OnEnable()
  HSQ:On("BANNERS_CHANGED", function(what, info)
    if what == "move" then
      if not B.quiet then War:OnMove() end
    elseif what == "invite" then
      local text = fmt(L["%s invites you to a war in Banners over Azeroth."], info)
      HSQ.GameHall.Toast(L["Game invite"], text, "Interface\\Icons\\INV_BannerPVP_02", function() War:Open() end)
    elseif what == "war" or what == "sync" then
      if War:IsOpen() and B.game and B.game.network then
        if War.onGame ~= B.game and B:Status() and B:Status().state ~= "hosting" then War:ShowWar()
        elseif War.onGame == B.game and War.war and War.war:IsShown() then War:Sync() end
      end
    elseif what == "ready" and War:IsOpen() then
      -- the last guildmate sat down: the war begins
      local st = B:Status()
      if B.game and B.game.network and st and st.state ~= "hosting" and War.onGame ~= B.game then War:ShowWar()
      elseif War.war and War.war:IsShown() then War:Panel() end
      War:LobbyRefresh()
    elseif what == "ended" and not War:IsOpen() then
      HSQ:Print(B.Won(B.game.view(1), B.game.localSeat) and L["Banners over Azeroth: your army won the war."] or L["Banners over Azeroth: the war is over."])
    end
    HSQ.GameHall:Refresh()
  end)
  -- never open in a fight; it comes back after, when the player wants that
  HSQ:OnWoW("PLAYER_REGEN_DISABLED", function()
    if War:IsOpen() then War:Close(); War.comeBack = B:Opt("back") end
  end)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function()
    if War.comeBack then War.comeBack = nil; War:Open() end
  end)
end

-- /hsq banners: your war, or choosing an army
HSQ:RegisterSlash("banners", function() War:Open() end, L["open Banners over Azeroth"])
