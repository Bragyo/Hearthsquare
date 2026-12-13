-- The Party Deathroll window: a Deathroll for the whole party or raid on the
-- game's own /roll (the rules and the table live in Games/PartyRoll.lua; this
-- file only shows them and passes on what the player clicks).
--   Left: the big number, the one main button (Join, Start, Roll or New game)
--         and a line on what happens now.
--   Right: the players (turn mark, skull for those out, crown for the winner)
--          and the rolls so far.
--   Foot: the caller's buttons, and Close for everybody.
-- The frame is the Game Hall's game window frame (GameHall.WindowShell); the
-- way in is the Party Deathroll card on the Game Hall's Play tab and /hsq deathroll.
--
-- PartyRollWindow:Open(), :Close(), :IsOpen(), :Refresh(), :Build()
-- It opens by itself for the caller who opens a sign-up and for a player at
-- the moment they join; everybody else in the group gets a notice with Join.
-- Like the game window it goes away in a fight and comes back after.
local _, HSQ = ...
local Window = HSQ:NewModule("PartyRollWindow")
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util
local PR, GameHall = HSQ.PartyRoll, HSQ.GameHall

local AREA_W, AREA_H = 600, 392 -- the room inside the window, as the game window's
local LEFT_W = 292
local RIGHT_X = LEFT_W + 18
local RIGHT_W = AREA_W - RIGHT_X
local ROW_H = 24
local FOOT_Y = AREA_H - 26
local DOT = "  \194\183  "
local DICE_ICON = "Interface\\Icons\\INV_Misc_Dice_01"

local win
-- What the window remembers between draws (never saved):
--   start      the starting number picked for the next sign-up
--   fresh      the table id when a roll just came in (animate it)
--   seenId, seenCount  the table and its seq (PartyRoll.Seq) drawn last
--   anim       "<id>:<seq>" while a roll's animation runs
--   pendingSkull  the player whose 1 is still spinning in (skull waits)
--   winPending the table id when a win came in while the window was open
--   bannerId   the table the banner shows
--   ignoredId, ignoredAt  the last roll that did not count, while no roll counted since
--   problem    why the last click did nothing
local ui = { start = PR.DEFAULT }
Window.ui = ui

local function inCombat()
  return _G.InCombatLockdown ~= nil and _G.InCombatLockdown() and true or false
end

local function me()
  return (HSQ.Members and HSQ.Members.me) or Util.UnitName("player")
end

-- A name as the player sees it: "You" for me, else the full name.
local function display(name)
  if name ~= nil and name == me() then return L["You"] end
  return Util.FullName(name) or tostring(name or "")
end

local function has(list, name)
  for _, p in ipairs(list or {}) do
    if p == name then return true end
  end
  return false
end

local function roleColor(parent, role)
  if HSQ.Skin then return HSQ.Skin:Color(parent, role) end
  return HSQ.Theme:Color(role)
end

local function num(n) return PR.Num(n) end

-- The players to show: the order once the game runs, else the sign-up list.
local function playersOf(t)
  if not t then return {} end
  if t.state then return t.state.order end
  return t.players or {}
end

local function running(t)
  return t ~= nil and (t.phase == "signup" or t.phase == "playing")
end

-- Run one of the table's actions; a refusal is shown under the main button.
local function act(ok, why)
  ui.problem = (not ok and type(why) == "string") and why or nil
  Window:Refresh()
  return ok
end

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
local function headline(t)
  if not t then return L["No game running"] end
  local s = t.state
  if t.phase == "signup" then return L["Sign-up open"] end
  if t.phase == "playing" then
    local cur = PR.Current(s)
    if cur == me() then return L["Your turn"] end
    return string.format(L["%s's turn"], display(cur))
  end
  if s and s.over and s.winner then
    if s.winner == me() then return L["You win"] end
    return string.format(L["%s wins"], display(s.winner))
  end
  return L["Game ended"]
end

local function ignoredText(ig, s)
  local who = Util.FullName(ig.who) or "?"
  if ig.why == "turn" then
    return string.format(L["%s rolled %s. It did not count: not their turn."], who, num(ig.v))
  end
  if ig.why == "range" then
    return string.format(L["%s rolled %s (%s to %s). It did not count: the roll must be 1 to %s."], who, num(ig.v),
      num(ig.lo), num(ig.hi), num(s.ceiling))
  end
  return nil
end

local function statusText(t)
  local lines = {}
  local mine = me()
  if not t then
    lines[1] = PR:InGroup() and L["Open a sign-up. Your group joins by typing 1 in chat."]
      or L["You are not in a party or raid."]
  elseif t.phase == "signup" then
    if t.caller == mine then
      lines[1] = L["Players type 1 in group chat to join. Start when everyone is in."]
    elseif has(t.players, mine) then
      lines[1] = L["You are in. The caller starts the game."]
    else
      lines[1] = L["Press Join, or type 1 in group chat."]
    end
  elseif t.phase == "playing" then
    local s = t.state
    local cur = PR.Current(s)
    if cur == mine then
      lines[1] = string.format(L["Your turn: /roll %s"], tostring(s.ceiling))
    else
      lines[1] = string.format(L["%s rolls next: /roll %s"], display(cur), tostring(s.ceiling))
    end
    local ig = t.ignored
    if type(ig) == "table" and ui.ignoredId == t.id and ui.ignoredAt == PR.Seq(s) then
      lines[#lines + 1] = ignoredText(ig, s)
    end
  else
    local s = t.state
    if s and s.over and s.winner then
      lines[1] = s.winner == mine and L["You win the Deathroll."] or string.format(L["%s wins the Deathroll."], display(s.winner))
      local round = s.out[mine]
      if round and not s.removed[mine] then lines[2] = string.format(L["You were out in round %d."], round) end
    else
      lines[1] = L["The Deathroll was ended."]
    end
  end
  if t and t.hidden then lines[#lines + 1] = L["The game hides chat here. The table waits."] end
  if ui.problem then lines[#lines + 1] = ui.problem end
  return table.concat(lines, "\n")
end

-- The main button: its words, whether it works, why not, and what it does.
local function mainButton(t)
  local mine = me()
  if t and t.phase == "signup" then
    if t.caller == mine then
      return L["Start"], #t.players >= 2, L["At least two players are needed."], "start"
    end
    return L["Join"], not has(t.players, mine), L["You are already in."], "join"
  elseif t and t.phase == "playing" then
    local s = t.state
    if not has(s.order, mine) then return L["Roll"], false, L["You are not in this game."], "roll" end
    if s.out[mine] then return L["Roll"], false, L["You are out of this game."], "roll" end
    return L["Roll"], PR:MyTurn(), L["Wait for your turn."], "roll"
  end
  return L["New game"], PR:InGroup(), L["You are not in a party or raid."], "new"
end

-- One short line on a player's row.
local function rowLine(t, name)
  local s = t.state
  if s then
    if s.removed[name] then return L["Removed"] end
    if s.out[name] then return string.format(L["Out in round %d"], s.out[name]) end
    if s.over and s.winner == name then return L["Winner"] end
    if t.phase == "playing" and PR.Current(s) == name then return name == me() and L["Your turn"] or L["Rolls now"] end
    return ""
  end
  if name == t.caller then return L["Caller"] end
  return ""
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function playerRow(parent, i)
  local r = CreateFrame("Button", nil, parent)
  r:SetHeight(ROW_H)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  r:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
  r.band = r:CreateTexture(nil, "BACKGROUND")
  r.band:SetAllPoints()
  r.bar = r:CreateTexture(nil, "BORDER")
  r.bar:SetPoint("TOPLEFT"); r.bar:SetPoint("BOTTOMLEFT")
  r.bar:SetWidth(4)
  r.bar:SetColorTexture(HSQ.Skin:Role("wash", 1))
  r.idx = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
  r.idx:SetPoint("LEFT", 6, 0)
  r.idx:SetWidth(20)
  r.right = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
  r.right:SetPoint("RIGHT", r, "RIGHT", -34, 0)
  r.right:SetWidth(96)
  r.right:SetWordWrap(false)
  r.name = W.Text(r, "", "GameFontHighlight")
  r.name:SetPoint("LEFT", r.idx, "RIGHT", 6, 0)
  r.name:SetPoint("RIGHT", r.right, "LEFT", -4, 0)
  r.name:SetJustifyH("LEFT")
  r.name:SetWordWrap(false)
  r:SetScript("OnClick", function(self) Window:RowClicked(self.player) end)
  r:Hide()
  return r
end

function Window:Build()
  if win then return win end
  local f, body, foot = GameHall.WindowShell("HearthsquarePartyRollWindow", L["Party Deathroll"], "games.party", "partyWindow")
  local area = CreateFrame("Frame", nil, body)
  area:SetSize(AREA_W, AREA_H)
  area:SetPoint("TOP", 0, -8)
  f.area = area

  -- the line at the foot
  local note = W.Text(foot, L["Rolls are read from the game's own /roll lines, so nobody can fake them."], "GameFontDisableSmall")
  note:SetPoint("LEFT", 2, 0)
  note:SetPoint("RIGHT", f.fxBox.label, "LEFT", -12, 0)
  note:SetWordWrap(false)

  -- left: the number, the main button, the line under it
  local panel = GameHall.NumberPanel(area, LEFT_W)
  panel:SetPoint("TOPLEFT", 0, 0)
  f.panel = panel
  local main = W.Button(area, L["Roll"], 180, function() Window:Main() end, "crimson")
  main:SetHeight(30)
  main:SetPoint("TOPLEFT", (LEFT_W - 180) / 2, -188)
  f.main = main
  local status = W.Text(area, "", "GameFontHighlightSmall")
  status:SetWordWrap(true)
  status:SetJustifyH("CENTER")
  status:SetJustifyV("TOP")
  status:SetSpacing(3)
  status:SetPoint("TOPLEFT", 0, -228)
  status:SetWidth(LEFT_W)
  f.status = status

  -- right top: the players
  local heading = W.Text(area, L["Players"], "GameFontNormal")
  heading:SetPoint("TOPLEFT", RIGHT_X, -2)
  local count = W.Text(area, "", "GameFontDisableSmall", "RIGHT")
  count:SetPoint("TOPRIGHT", area, "TOPRIGHT", 0, -4)
  f.count = count
  local scroll = W.Scroll(area)
  scroll:SetPoint("TOPLEFT", RIGHT_X, -22)
  scroll:SetSize(RIGHT_W - 14, 186)
  scroll.child:SetWidth(RIGHT_W - 14)
  f.scroll = scroll
  f.rows = {}
  for i = 1, PR.MAX_PLAYERS do f.rows[i] = playerRow(scroll.child, i) end

  -- right bottom: the rolls so far, newest at the bottom
  local rollsHead = W.Text(area, L["Rolls so far"], "GameFontNormal")
  rollsHead:SetPoint("TOPLEFT", RIGHT_X, -218)
  local list = W.List(area, { { key = "who", label = "Player", width = 150 }, { key = "roll", label = "Roll", width = 120 } }, 18)
  list:SetPoint("TOPLEFT", RIGHT_X - 2, -238)
  list:SetSize(RIGHT_W + 2, FOOT_Y - 8 - 238)
  list.stickToBottom = true
  list.emptyText = L["No rolls yet."]
  f.rolls = list

  -- the foot: the caller's buttons, and Close
  local starts = {}
  for _, n in ipairs(PR.STARTS) do starts[#starts + 1] = { value = n, label = num(n) } end
  local startBox = W.Dropdown(area, 100, starts, function(value) ui.start = PR.CleanStart(value) end)
  startBox:SetPoint("TOPLEFT", 0, -FOOT_Y)
  startBox:SetValue(ui.start)
  W.AttachHelp(startBox, L["Starting number"], L["The first roll is from 1 to this number."])
  local open = W.Button(area, L["Open sign-up"], 120, function() act(PR:OpenSignup(ui.start)) end, "stone")
  open:SetPoint("LEFT", startBox, "RIGHT", 6, 0)
  local skip = W.Button(area, L["Skip turn"], 110, function() act(PR:Skip()) end, "stone")
  skip:SetPoint("TOPLEFT", 0, -FOOT_Y)
  W.AttachHelp(skip, L["Skip turn"], L["The player whose turn it is gets passed over. The number stays."])
  local finish = W.Button(area, L["End game"], 110, function() Window:AskEnd() end, "stone")
  finish:SetPoint("LEFT", skip, "RIGHT", 6, 0)
  local close = W.Button(area, L["Close"], 100, function() Window:Close() end, "stone")
  close:SetPoint("TOPRIGHT", area, "TOPRIGHT", 0, -FOOT_Y)
  f.caller = { startBox = startBox, open = open, skip = skip, finish = finish }
  f.close = close

  f:SetScript("OnHide", function() Window.shown = false end)
  f:Hide()
  win = f
  self.frame = f
  return f
end

function Window:IsOpen()
  return win ~= nil and self.shown == true
end

-- Open the window (after the fight, when in one).
function Window:Open()
  if inCombat() then
    if not self.pendingOpen then HSQ:Print(L["The game opens when you leave combat."]) end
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

function Window:Close()
  self.shown, self.pendingOpen = false, nil
  if win then win:Hide() end
end

function Window:Refresh()
  if self:IsOpen() then self:Draw() end
end

function Window:Main()
  local t = PR:Table()
  local _, _, _, what = mainButton(t)
  if what == "start" then return act(PR:Begin()) end
  if what == "join" then return act(PR:Join()) end
  if what == "roll" then return act(PR:Roll()) end
  return act(PR:OpenSignup(ui.start))
end

function Window:AskEnd()
  if not PR:IsCaller() or not running(PR:Table()) then return end
  W.Confirm("HSQ_PARTYROLL_END", L["End this Deathroll for everyone?"], function() act(PR:End()) end)
end

-- The caller clicks a player: take them off the list, or out of the game.
function Window:RowClicked(name)
  local t = PR:Table()
  if not t or not PR:IsCaller() or type(name) ~= "string" or name == me() then return false end
  if t.phase == "signup" then
    return W.RowMenu({ { label = L["Take off the list"], onPick = function() act(PR:Drop(name)) end } })
  elseif t.phase == "playing" and not t.state.out[name] then
    return W.RowMenu({ { label = L["Remove player"], onPick = function()
      W.Confirm("HSQ_PARTYROLL_REMOVE", string.format(L["Remove %s from the game?"], display(name)),
        function() act(PR:Remove(name)) end)
    end } })
  end
  return false
end

---------------------------------------------------------------------------
-- Drawing, and the animations
---------------------------------------------------------------------------
local function rowOf(name)
  local t = PR:Table()
  if not win or not t then return nil end
  for i, p in ipairs(playersOf(t)) do
    if p == name then return win.rows[i] end
  end
  return nil
end

local function hideMark(row, kind)
  local m = HSQ.RollFx.MarkOf(row, kind)
  if m and m.shown then m:Hide() end
end

-- Banner, skulls and crown go (a new sign-up, New game).
function Window:ClearFx()
  ui.anim, ui.pendingSkull, ui.winPending, ui.bannerId, ui.fresh = nil, nil, nil, nil, nil
  if not win then return end
  local Fx = HSQ.RollFx
  local banner = Fx.Banner(win)
  if banner then banner:Dismiss(true) end
  for _, row in ipairs(win.rows) do Fx.ClearMarks(row) end
end

-- The crown on the winner's row and the banner inside the number panel.
function Window:Crown(t, pop)
  local Fx, s, mine = HSQ.RollFx, t.state, me()
  local row = rowOf(s.winner)
  if row then Fx.Crown(row, not pop) end
  ui.winPending, ui.bannerId = nil, t.id
  local sub = s.winner == mine and L["Last one standing. You win the Deathroll."] or L["Last one standing. Wins the Deathroll."]
  local round = s.out[mine]
  if round and not s.removed[mine] then sub = sub .. "\n" .. string.format(L["You were out in round %d."], round) end
  Fx.Winner(win, display(s.winner), sub, win.panel)
end

-- A roll's number has landed. A 1: shake, flash, the skull pops; then the
-- crown and banner, or the number spins back up to the start.
function Window:Landed(id, key, roll)
  if ui.anim ~= key then return end
  local t = PR:Table()
  if not win or not t or t.id ~= id or not t.state or roll.v ~= 1 then
    ui.anim = nil
    return
  end
  local Fx, panel = HSQ.RollFx, win.panel
  Fx.Shake(panel)
  Fx.Flash(panel, HSQ.Skin:Role("bad"))
  Fx.Sound("out")
  ui.pendingSkull = nil
  local row = rowOf(roll.who)
  if row then
    Fx.Skull(row, false)
    row.name:SetTextColor(roleColor(row, "muted"))
  end
  if t.state.over then
    ui.anim = nil
    if t.state.winner then self:Crown(t, true) end
    return
  end
  -- the next round: back up to the start once the 1 has been seen
  local start = t.start
  local function up()
    if ui.anim ~= key then return end
    panel.fall:Set(start, start, true)
    panel.spin:Spin(start, 1, function() if ui.anim == key then ui.anim = nil end end)
  end
  if Fx.On() and not inCombat() and _G.C_Timer then _G.C_Timer.After(0.6, up) else up() end
end

function Window:Draw()
  if not win then return end
  local Fx = HSQ.RollFx
  local t = PR:Table()
  local s = t and t.state
  local mine = me()
  local list = playersOf(t)
  local panel = win.panel

  win:SetSubtitle(t and (string.format(L["From %s"], num(t.start)) .. DOT
    .. Util.Plural(#list, L["1 player"], L["%d players"])) or "")

  -- the rolls so far
  local rolls = s and s.rolls or {}
  local rows = {}
  for _, r in ipairs(rolls) do
    rows[#rows + 1] = { who = display(r.who), roll = string.format(L["rolled %s of %s"], num(r.v), num(r.of)) }
  end
  win.rolls:SetData(rows)

  -- the number
  local last = rolls[#rolls]
  local start = t and t.start or ui.start
  local value
  if t and t.phase == "playing" and s then
    panel.caption:SetText(L["Roll from 1 to"])
    value = s.ceiling
  elseif t and t.phase == "ended" and last then
    panel.caption:SetText(L["Last roll"])
    value = last.v
  else
    panel.caption:SetText(L["Starting number"])
    value = start
  end
  panel.head:SetText(headline(t))

  -- A roll that just came in plays its animation; any other redraw (the window
  -- opening, a message, a click) shows where things stand.
  -- (counted by the state's seq: the kept rolls stop growing at 100)
  local id = t and t.id
  local seq = s and PR.Seq(s) or 0
  local key = t and (t.id .. ":" .. seq)
  local fresh = t ~= nil and ui.fresh == id and ui.seenId == id and seq == (ui.seenCount or 0) + 1 and last ~= nil
  ui.fresh = nil
  ui.seenId, ui.seenCount = id, seq
  if fresh then
    ui.anim = key
    ui.pendingSkull = last.v == 1 and last.who or nil
  elseif ui.anim ~= nil and ui.anim ~= key then
    ui.anim, ui.pendingSkull = nil, nil -- something else happened meanwhile
  end
  local animating = ui.anim ~= nil

  -- the players
  local ended = t ~= nil and t.phase == "ended"
  local winner = ended and s and s.over and s.winner or nil
  local isCaller = PR:IsCaller()
  -- the banner: only for this table's win (a win that came in while the window
  -- was open and no roll is still landing: the crown pops and the banner drops)
  local banner = Fx.Banner(win)
  if banner and banner.shown and (ui.bannerId ~= id or not winner) then banner:Dismiss() end
  if winner and not animating and ui.winPending == id then self:Crown(t, true) end

  win.count:SetText(Util.Plural(#list, L["1 player"], L["%d players"]))
  win.scroll.child:SetHeight(math.max(10, #list * ROW_H))
  for i, row in ipairs(win.rows) do
    local name = list[i]
    if name then
      row.player = name
      row.idx:SetText(tostring(i))
      row.name:SetText(display(name))
      row.right:SetText(rowLine(t, name))
      local out = s and s.out[name] and name ~= ui.pendingSkull
      local current = t.phase == "playing" and s and PR.Current(s) == name
      row.bar:SetShown(current and true or false)
      row.band:SetColorTexture(HSQ.Skin:Role("goldLine", current and 0.26 or (i % 2 == 0 and 0.08 or 0.02)))
      row.name:SetTextColor(roleColor(row, out and "muted" or "text"))
      if out then Fx.Skull(row, true) else hideMark(row, "skull") end
      if winner == name and not animating then Fx.Crown(row, true) else hideMark(row, "crown") end
      row:EnableMouse(isCaller and running(t) and name ~= mine)
      row:Show()
    else
      row.player = nil
      Fx.ClearMarks(row)
      row:Hide()
    end
  end

  -- the number, the dice and the fall bar
  if fresh then
    panel.dice:Roll(Fx.SPIN_TIME)
    panel.fall:Set(last.v, start, true)
    panel.spin:Spin(last.v, last.of, function() Window:Landed(id, key, last) end)
  elseif not animating then
    if panel.spin:Busy() ~= value then panel.spin:Set(value) end
    if panel.fall:Busy() ~= Fx.Fraction(value, start) then panel.fall:Set(value, start, false) end
  end

  -- the main button and the line under it
  local text, ok, why = mainButton(t)
  win.main:SetText(text)
  win.main:SetEnabledWhy(ok, why)
  win.status:SetText(statusText(t))

  -- the caller's buttons; Close for everybody
  local c = win.caller
  local free = not running(t)
  c.startBox:SetShown(free)
  c.open:SetShown(free)
  if free then
    c.startBox:SetValue(ui.start)
    c.open:SetEnabledWhy(PR:InGroup(), L["You are not in a party or raid."])
  end
  c.skip:SetShown(isCaller and t ~= nil and t.phase == "playing")
  c.finish:SetShown(isCaller and running(t))
  if t and t.phase == "signup" then
    c.finish:ClearAllPoints()
    c.finish:SetPoint("TOPLEFT", win.area, "TOPLEFT", 0, -FOOT_Y)
  else
    c.finish:ClearAllPoints()
    c.finish:SetPoint("LEFT", c.skip, "RIGHT", 6, 0)
  end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local function signupNotice(t)
  local text = string.format(L["%s opened a Deathroll from %s. Click to look."], display(t.caller), num(t.start))
  local icon = (HSQ.Skin and HSQ.Skin:IconPath("dice")) or DICE_ICON
  GameHall.Toast(L["Party Deathroll"], text, icon, function() Window:Open() end, {
    text = L["Join"],
    onClick = function()
      local ok, why = PR:Join()
      if not ok and why then HSQ:Print(why) end
    end,
  })
end

function Window:OnEnable()
  HSQ:On("PARTYROLL_CHANGED", function(what, who)
    local t = PR:Table()
    local mine = me()
    if what == "signup" or what == "clear" then
      Window:ClearFx()
      ui.problem, ui.ignoredId = nil, nil
    end
    if what == "signup" and t then
      if PR:IsCaller() then Window:Open() else signupNotice(t) end
    elseif what == "joined" then
      if who == mine then
        ui.problem = nil
        Window:Open()
      end
    elseif what == "begin" then
      ui.problem = nil
      if t and t.state and has(t.state.order, mine) and not Window:IsOpen() then
        GameHall.Toast(L["Party Deathroll"], L["The Deathroll has started. Click to open it."],
          (HSQ.Skin and HSQ.Skin:IconPath("dice")) or DICE_ICON, function() Window:Open() end)
      end
    elseif what == "roll" then
      ui.problem = nil
      if t and Window:IsOpen() then ui.fresh = t.id end
    elseif what == "ignored" then
      if t and t.state then ui.ignoredId, ui.ignoredAt = t.id, PR.Seq(t.state) end
    elseif what == "win" then
      -- (a 1 that landed at once may have shown the banner already)
      if t and Window:IsOpen() and ui.bannerId ~= t.id then ui.winPending = t.id end
    end
    Window:Refresh()
  end)

  -- Nothing shows during combat: the window goes away and comes back after.
  HSQ:OnWoW("PLAYER_REGEN_DISABLED", function()
    if Window:IsOpen() then
      Window:Close()
      Window.pendingOpen = true
    end
  end)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function()
    if Window.pendingOpen then
      Window.pendingOpen = nil
      Window:Open()
    end
  end)
end

-- /hsq deathroll
HSQ:RegisterSlash("deathroll", function() Window:Open() end, L["open the Party Deathroll window"])
