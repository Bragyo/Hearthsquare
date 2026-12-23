-- The roll window: Hearthsquare's own window for the game's Need, Greed and
-- Pass rolls (docs/ROLLS-PLAN.md; the data is Loot/Rolls.lua).
--   * One card per item, stacked; more than fit wait behind "Next items".
--   * A card is compact (the user, 2026-12-12, with a picture of three cards:
--     "this is too big on the screen"; design A of docs/ROLLS-PLAN.md): the
--     item, its clock, the three plates (Need with the dice, Greed with the
--     coin, Pass with the cross), then what the others chose in one line of
--     counts. Who chose what, with the numbers, comes when the mouse is on the
--     card. A raid card has a second line: who leads.
--   * A finished roll stays a moment with the winner and every roll, in a card
--     as high as before, so the cards under it do not move.
--   * In a fight only a thin strip shows (the user, 2026-12-11: "any pop ups
--     only happen outside of combat"); a window that is open when a fight
--     starts folds to the strip. The window comes up when the fight ends, on
--     the player's own click on the strip, and, the one exception to that rule
--     (the user, 2026-12-12), by itself when a roll has 15 seconds left, or 30
--     when more than three items wait. Never after the player closed it.
--   * Its sound is the game's soft coin sound, played through Notify:Sound
--     (never in a fight, one sound at most in a few seconds).
--   * A button answers the roll it shows and nothing else: when the cards have
--     just moved, or the window came up by itself, clicks are ignored for a
--     moment (GUARD), so a click meant for something else never rolls.
--   * After a loading screen the game puts its own roll frames up again by
--     itself for the rolls that still wait. For those the cards here step back
--     (Rolls:Sync), so every roll has one way to answer, never two.
-- If this window fails, Rolls:StandDown gives the game's own frames back and
-- the plain emergency box at the end of this file takes the open rolls.
local _, HSQ = ...
local RollFrames = HSQ:NewModule("RollFrames")
local W, L, Settings, Util, Rolls = HSQ.Widgets, HSQ.L, HSQ.Settings, HSQ.Util, HSQ.Rolls

local WIN_W, PAD, TOP = 340, 10, 30
local CARD_W = WIN_W - 2 * PAD
local INNER = CARD_W - 20
local ICON, ICON_Y = 30, 7
local TEXT_X = 10 + ICON + 6            -- the name and the clock start right of the picture
local CLOCK_H = 12
local CLOCK_Y = ICON_Y + ICON - CLOCK_H -- the clock ends where the item's picture ends
local BTN_H, BTN_GAP = 22, 5
local BTN_Y = ICON_Y + ICON + 6         -- the plates' top edge: 6 under the picture
local GEAR = 20
local HEAD_R = 29 + GEAR + 6            -- the close button and the gear, from the window's right edge
local LINE_H = 16
local BASE_H = BTN_Y + BTN_H + 7        -- a card up to its rule: item, clock, buttons
local FOOT = 5                          -- under a card's last line
local CARD_GAP = 5
local MAX_CARDS = 4
local NEXT_W = 120
local STRIP_W, STRIP_H = 300, 26
local LAST_SECONDS = 10 -- the clock turns to the warning color
local GUARD = 0.5       -- seconds the buttons ignore clicks after the cards moved
local GUARD_FIGHT = 1   -- the same when the window came up by itself in a fight: hands are busy there
local DOT = "  \194\183  "
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local STAR = "Interface\\COMMON\\ReputationStar"
-- The game's own roll symbols (atlases, each checked on WoW: Forever).
local SYMBOL = {
  need = "lootroll-icon-need", greed = "lootroll-icon-greed",
  pass = "lootroll-icon-pass", transmog = "lootroll-icon-transmog",
}
local BUTTON_SYMBOL = {
  need = "lootroll-toast-icon-need-up", greed = "lootroll-toast-icon-greed-up",
  pass = "lootroll-toast-icon-pass-up", transmog = "lootroll-toast-icon-transmog-up",
}
local STYLE = { need = "crimson", greed = "gold", pass = "stone", transmog = "gold" }
local SOUND = { "LOOT_WINDOW_COIN_SOUND", 120 } -- the game's coin sound (checked on WoW: Forever)

local function isNum(v) return type(v) == "number" end

local function show(frame, on)
  on = on and true or false
  frame.on = on
  frame:SetShown(on)
end

local function word(state)
  if state == "need" then return L["Need"] end
  if state == "greed" then return L["Greed"] end
  if state == "pass" then return L["Pass"] end
  if state == "transmog" then return L["Transmog"] end
  return L["Waiting"]
end

-- The symbol of a choice, written into a text.
local function mark(state)
  local atlas = SYMBOL[state]
  return atlas and ("|A:" .. atlas .. ":14:14|a ") or ""
end

local function seconds(left)
  return Util.Plural(math.ceil(left), L["1 second left"], L["%d seconds left"])
end

-- A name in its class color (W.Text darkens it where the page is parchment).
local function colored(line)
  local name = line.name or L["Party member"]
  local MC = HSQ.MemberCard
  if MC and MC.ClassColor and line.class then return MC.ClassColor(line.class) .. name .. "|r" end
  return name
end

local function wished(roll)
  local F = HSQ.Finder
  if not (roll.itemId and F and F.IsWished) then return false end
  local ok, yes = pcall(F.IsWished, F, roll.itemId)
  return ok and yes == true
end

-- More people than a party (a raid): the card has a second line, who leads.
local function crowd(roll)
  return #roll.lines > Rolls.PARTY_MAX or (type(_G.IsInRaid) == "function" and _G.IsInRaid() and true or false)
end

-- What the others chose, in one line: every choice somebody took with its
-- symbol and how many took it, then how many have not answered yet. My own
-- choice is not counted: it stands above, in the place of the plates.
local TALLY = { "need", "greed", "transmog", "pass" }
local function tally(roll)
  local n = {}
  for _, line in ipairs(roll.lines) do
    if not line.me then n[line.state] = (n[line.state] or 0) + 1 end
  end
  local parts = {}
  for _, what in ipairs(TALLY) do
    if n[what] then parts[#parts + 1] = mark(what) .. n[what] .. " " .. word(what) end
  end
  if n.wait then parts[#parts + 1] = Util.Plural(n.wait, L["1 waiting"], L["%d waiting"]) end
  return table.concat(parts, "   ")
end

-- A card is as high for a finished roll as it was while the roll ran: nothing
-- under it moves when a roll ends, so no click lands on another card's plate.
local function cardHeight(roll)
  return BASE_H + LINE_H + FOOT + (crowd(roll) and LINE_H or 0)
end

---------------------------------------------------------------------------
-- A card
---------------------------------------------------------------------------
local function itemTooltip(self)
  local roll = self.roll
  if not roll then return end
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  local ok = false
  if not roll.example and roll.id and GameTooltip.SetLootRollItem and not roll.over then
    ok = pcall(GameTooltip.SetLootRollItem, GameTooltip, roll.id)
  end
  if not ok and roll.link then ok = pcall(GameTooltip.SetHyperlink, GameTooltip, roll.link) end
  if ok then GameTooltip:Show() else GameTooltip:Hide() end
end

-- The mouse on a card: what the card has no room for. The item's name, my
-- Wishlist's mark in words or how the item binds, then everybody's choice with
-- its symbol and the number rolled. Rows: { left, right } or { text, tone }.
function RollFrames.TipLines(c)
  local roll = c and c.roll
  if not roll then return nil end
  local out = { { roll.name or L["Unknown item"] } }
  if c.subText and c.subText ~= "" then out[#out + 1] = { c.subText, c.wish and "gold" or "soft" } end
  for _, line in ipairs(roll.lines) do
    out[#out + 1] = { colored(line), mark(line.state) .. word(line.state) .. (line.roll and (" " .. line.roll) or ""), pair = true }
  end
  if #roll.lines == 0 and not roll.over then out[#out + 1] = { L["Nobody has rolled yet."], "soft" } end
  return out
end

local TIP_TONE = { gold = { 1, 0.82, 0 }, soft = { 0.75, 0.75, 0.75 } }
local function cardTooltip(self)
  local rows = RollFrames.TipLines(self)
  if not rows then return end
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  for _, row in ipairs(rows) do
    if row.pair then
      GameTooltip:AddDoubleLine(row[1], row[2], 1, 1, 1, 1, 1, 1)
    else
      local tone = TIP_TONE[row[2]]
      if tone then GameTooltip:AddLine(row[1], tone[1], tone[2], tone[3]) else GameTooltip:AddLine(row[1]) end
    end
  end
  GameTooltip:Show()
end

local function makeCard(parent, win)
  local c = W.Card(parent)
  c:SetSize(CARD_W, BASE_H)
  local Skin = HSQ.Skin
  -- The mouse on the card (not on its picture or a plate, which lie above it):
  -- who chose what. The card still drags the window, as before it took the mouse.
  c:EnableMouse(true)
  c:SetScript("OnEnter", function(self) self.tipOn = true; cardTooltip(self) end)
  c:SetScript("OnLeave", function(self) self.tipOn = false; GameTooltip:Hide() end)
  c:RegisterForDrag("LeftButton")
  c:SetScript("OnDragStart", function() win:StartMoving() end)
  c:SetScript("OnDragStop", function() if win.DragStop then win:DragStop() end end)
  -- the item: its picture in a border of its quality, the name, a line under it
  local ib = CreateFrame("Button", nil, c)
  ib:SetSize(ICON, ICON)
  ib:SetPoint("TOPLEFT", 10, -ICON_Y)
  ib.border = ib:CreateTexture(nil, "ARTWORK", nil, 1)
  ib.border:SetAllPoints()
  ib.icon = ib:CreateTexture(nil, "ARTWORK", nil, 2)
  ib.icon:SetPoint("TOPLEFT", 2, -2)
  ib.icon:SetPoint("BOTTOMRIGHT", -2, 2)
  ib.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  ib.count = W.Text(ib, "", "NumberFontNormal", "RIGHT")
  ib.count:SetPoint("BOTTOMRIGHT", -3, 3)
  ib:SetScript("OnEnter", itemTooltip)
  ib:SetScript("OnLeave", function() GameTooltip:Hide() end)
  ib:SetScript("OnClick", function(self)
    local link = self.roll and self.roll.link
    if link and type(_G.HandleModifiedItemClick) == "function" then pcall(_G.HandleModifiedItemClick, link) end
  end)
  c.iconBtn = ib
  c.name = W.Text(c, "", "GameFontNormal")
  c.name:SetPoint("TOPLEFT", c, "TOPLEFT", TEXT_X, -ICON_Y)
  c.name:SetPoint("TOPRIGHT", c, "TOPRIGHT", -10, -ICON_Y)
  c.name:SetWordWrap(false)
  -- my Wishlist's mark, in front of the name (its words: the mouse on the card)
  c.star = c:CreateTexture(nil, "ARTWORK")
  c.star:SetSize(13, 13)
  c.star:SetPoint("TOPLEFT", c, "TOPLEFT", TEXT_X - 1, -ICON_Y)
  c.star:SetTexture(STAR)
  c.star:SetTexCoord(0, 0.5, 0, 0.5)
  -- the clock ends where the item's picture ends
  c.clock = W.Meter(c, INNER - (TEXT_X - 10), CLOCK_H)
  c.clock:SetPoint("TOPLEFT", c, "TOPLEFT", TEXT_X, -CLOCK_Y)
  -- the three plates (a fourth where the game offers one)
  c.buttons = {}
  for i = 1, 4 do
    local b = W.Button(c, "", 90, nil, "stone")
    b:SetHeight(BTN_H)
    b.sym = b:CreateTexture(nil, "OVERLAY")
    b.sym:SetSize(16, 16)
    b.sym:SetPoint("LEFT", b, "LEFT", 8, 0)
    -- Gold is Greed's own plate here, not "the chosen one": the soft glow of a gold
    -- button would make Greed look picked already. The glow shows on the choice I
    -- clicked (b.lit) and on a red plate while it is held down, as everywhere else.
    if b.ShowLook then
      local showLook = b.ShowLook
      function b:ShowLook(look)
        showLook(self, look)
        self.glowOn = self.lit == true or (look == "gold" and self.style ~= "gold")
        if self.glow then self.glow:SetShown(self.glowOn) end
      end
    end
    b:SetScript("OnClick", function(self)
      -- the cards moved a moment ago, or the window just came up in a fight:
      -- this click was aimed at something else
      local now = GetTime()
      if now - (win.movedAt or 0) < GUARD or now < (win.holdUntil or 0) then return end
      local roll = c.roll
      if roll and self.what then Rolls:Choose(roll.id, self.what) end
    end)
    c.buttons[i] = b
  end
  -- my own choice, in the place of the plates once I chose
  c.status = W.Text(c, "", "GameFontHighlight")
  c.status:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -BTN_Y)
  c.status:SetPoint("TOPRIGHT", c, "TOPRIGHT", -58, -BTN_Y)
  c.status:SetHeight(BTN_H)
  c.status:SetWordWrap(false)
  c.myNum = W.Text(c, "", "GameFontNormalLarge", "RIGHT")
  c.myNum:SetPoint("TOPRIGHT", c, "TOPRIGHT", -12, -(BTN_Y + 3))
  c.myNum:SetWidth(44)
  local Fx = HSQ.RollFx
  if Fx and Fx.Number then c.spin = Fx.Number(c.myNum, function(n) return tostring(n) end) end
  if Fx and Fx.Dice then
    c.dice = Fx.Dice(c, 20)
    c.dice:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -(BTN_Y + 1))
  end
  c.rule = W.Divider(c)
  c.rule:SetPoint("TOPLEFT", c, "TOPLEFT", 10, -(BASE_H - 4))
  c.rule:SetPoint("TOPRIGHT", c, "TOPRIGHT", -10, -(BASE_H - 4))
  -- what the others chose, in one line; in a raid a second line: who leads
  c.tally = W.Text(c, "", "GameFontHighlightSmall")
  c.tally:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -BASE_H)
  c.tally:SetPoint("TOPRIGHT", c, "TOPRIGHT", -12, -BASE_H)
  c.tally:SetWordWrap(false)
  c.leader = W.Text(c, "", "GameFontHighlightSmall")
  c.leader:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -(BASE_H + LINE_H))
  c.leader:SetPoint("TOPRIGHT", c, "TOPRIGHT", -12, -(BASE_H + LINE_H))
  c.leader:SetWordWrap(false)
  -- a finished roll: the winner beside the picture, then every roll under it
  c.result = W.Text(c, "", "GameFontNormal")
  c.result:SetPoint("TOPLEFT", c, "TOPLEFT", TEXT_X, -(ICON_Y + 16))
  c.result:SetPoint("TOPRIGHT", c, "TOPRIGHT", -10, -(ICON_Y + 16))
  c.result:SetWordWrap(false)
  c.rest = W.Text(c, "", "GameFontHighlightSmall")
  c.rest:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -(ICON_Y + ICON + 5))
  c.rest:SetPoint("TOPRIGHT", c, "TOPRIGHT", -12, -(ICON_Y + ICON + 5))
  c.rest:SetHeight(BASE_H + LINE_H - (ICON_Y + ICON + 5))
  c.rest:SetWordWrap(true)
  if c.rest.SetJustifyV then c.rest:SetJustifyV("TOP") end
  if Skin then
    c.rest:SetTextColor(Skin:Color(c, "muted"))
    c.myNum:SetTextColor(Skin:Color(c, "accent"))
  end
  return c
end

-- The plates, side by side and equally wide.
local function setButtons(c, roll, list)
  local n = #list
  local w = n > 0 and math.floor((INNER - BTN_GAP * (n - 1)) / n) or 0
  for i, b in ipairs(c.buttons) do
    local what = list[i]
    b.what = what
    if what then
      local can = Rolls:Can(roll, what)
      -- the choice I clicked stays lit while the game answers
      b.lit = roll.pending == what
      b:SetStyle(b.lit and "gold" or STYLE[what])
      b:SetText(word(what))
      b:SetWidth(w)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", c, "TOPLEFT", 10 + (i - 1) * (w + BTN_GAP), -BTN_Y)
      -- a choice the game does not allow for this item says why when pointed at
      b.why = (what == "need" and roll.whyNeed) or (what == "greed" and roll.whyGreed) or nil
      b:SetEnabledWhy(can, b.why)
      if b.sym.SetAtlas then b.sym:SetAtlas(BUTTON_SYMBOL[what]) end
      if b.sym.SetDesaturated then b.sym:SetDesaturated(not can) end
    end
    show(b, what ~= nil)
  end
end

local function setClock(c, roll)
  local left = Rolls:TimeLeft(roll)
  c.clock:Set(roll.total > 0 and left / roll.total or 0, seconds(left))
  if left <= LAST_SECONDS then c.clock.fill:SetColorTexture(HSQ.Skin:Role("bad")) end
end

local function resultTexts(roll)
  local winner = roll.winner
  local first
  if winner then
    local who = winner.me and L["You won this item."] or string.format(L["Won by %s"], colored(winner))
    local how = winner.state ~= "wait" and (DOT .. mark(winner.state) .. word(winner.state) .. (winner.roll and (" " .. winner.roll) or "")) or ""
    first = who .. how
  elseif roll.allPassed then
    first = L["Everyone passed."]
  else
    first = L["The roll is over."]
  end
  local rest = {}
  for _, line in ipairs(roll.lines) do
    if line ~= winner and not line.win and #rest < 8 then
      local name = line.me and L["You"] or (line.name or L["Party member"])
      if line.state == "pass" then
        rest[#rest + 1] = string.format(L["%s passed"], name)
      elseif line.roll then
        rest[#rest + 1] = name .. " " .. line.roll
      elseif line.state ~= "wait" then
        rest[#rest + 1] = name .. " " .. word(line.state)
      end
    end
  end
  return first, table.concat(rest, ", ")
end

local function drawCard(c, roll)
  local Skin = HSQ.Skin
  local phase = Rolls:Phase(roll)
  c.roll, c.phase = roll, phase
  local ib = c.iconBtn
  ib.roll = roll
  ib.icon:SetTexture(roll.icon or UNKNOWN_ICON)
  local q = isNum(roll.quality) and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[roll.quality]
  local qr, qg, qb
  if type(q) == "table" and isNum(q.r) and isNum(q.g) and isNum(q.b) then qr, qg, qb = q.r, q.g, q.b end
  if qr then ib.border:SetColorTexture(qr, qg, qb, 1) else ib.border:SetColorTexture(HSQ.Theme:Color("trim")) end
  ib.count:SetText((roll.count or 1) > 1 and tostring(roll.count) or "")
  c.name:SetText(roll.name or L["Unknown item"])
  if qr then
    if Skin then qr, qg, qb = Skin:QualityColor(c, qr, qg, qb) end
    c.name:SetTextColor(qr, qg, qb)
  elseif Skin then
    c.name:SetTextColor(Skin:Color(c, "accent"))
  end
  local over = phase == "over"
  -- my Wishlist's star stands in front of the name. Its words, or how the item
  -- binds, have no line of their own any more: they are in the card's tooltip.
  local wish = not over and wished(roll)
  c.wish = wish
  c.star:SetShown(wish)
  c.name:SetPoint("TOPLEFT", c, "TOPLEFT", wish and (TEXT_X + 15) or TEXT_X, -ICON_Y)
  c.subText = (not over) and (wish and L["On your wishlist"] or (roll.bop and L["Binds when picked up"])) or ""
  show(c.clock, not over)
  if not over then setClock(c, roll) end
  -- the plates while I can choose; my choice after
  local asking = phase == "ask"
  local list = {}
  if asking then
    list = { "need", roll.canTransmog and not roll.canGreed and "transmog" or "greed", "pass" }
    if roll.canTransmog and roll.canGreed then table.insert(list, 3, "transmog") end
  end
  setButtons(c, roll, list)
  local status
  if phase == "wait" then
    status = roll.mine and string.format(L["You chose %s."], mark(roll.mine) .. word(roll.mine)) or L["Time is up"]
  end
  c.statusText = status
  c.status:SetText(status or "")
  c.status:SetShown(status ~= nil)
  local num = phase == "wait" and roll.myRoll or nil
  if c.spin then
    if not num then c.spin:Set(0); c.myNum:SetText("") elseif not c.spin:Busy() and c.shownNum ~= num then c.spin:Set(num) end
  else
    c.myNum:SetText(num and tostring(num) or "")
  end
  c.shownNum = num
  c.myNum:SetShown(num ~= nil)
  -- the dice stand beside my choice when it is one that rolls
  local dice = c.dice ~= nil and phase == "wait" and roll.mine ~= nil and roll.mine ~= "pass"
  if c.dice then c.dice:SetShown(dice) end
  c.status:SetPoint("TOPLEFT", c, "TOPLEFT", dice and 66 or 12, -BTN_Y)
  -- the others: one line of counts; in a raid a second line, who leads
  local many = crowd(roll)
  c.many = many
  c.tallyText = (not over) and tally(roll) or ""
  c.tally:SetText(c.tallyText)
  c.tally:SetShown(not over)
  if many and not over then
    local lead = roll.leader
    if lead and lead.roll then
      local who = roll.tied and L["A tie"] or (lead.me and L["You"] or colored(lead))
      c.leaderText = string.format(L["Leading: %s"], who) .. DOT .. mark(lead.state) .. word(lead.state) .. " " .. lead.roll
    else
      c.leaderText = L["Nobody has rolled yet."]
    end
  else
    c.leaderText = nil
  end
  c.leader:SetText(c.leaderText or "")
  c.leader:SetShown(c.leaderText ~= nil)
  c.rule:SetShown(not over and (c.tallyText ~= "" or c.leaderText ~= nil))
  -- a finished roll
  local h = cardHeight(roll)
  c.result:SetShown(over); c.rest:SetShown(over)
  if over then
    c.resultText, c.restText = resultTexts(roll)
    c.result:SetText(c.resultText)
    c.rest:SetText(c.restText)
    c.rest:SetHeight(h - (ICON_Y + ICON + 5) - FOOT)
  else
    c.resultText, c.restText = nil, nil
  end
  c:SetHeight(h)
  c.tall = h
  -- the mouse is on this card: its tooltip follows what changed
  if c.tipOn and GameTooltip.IsOwned and GameTooltip:IsOwned(c) then cardTooltip(c) end
  return h
end

---------------------------------------------------------------------------
-- The window and the strip
---------------------------------------------------------------------------
local function savedPlace()
  local char = HSQ.DB and HSQ.DB.char
  local p = type(char) == "table" and char.rollPlace
  if type(p) == "table" and isNum(p.x) and isNum(p.y) then return p.x, p.y end
end

local function place(f)
  f:ClearAllPoints()
  local x, y = savedPlace()
  if x then
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
    return
  end
  -- right of the middle of the screen, never on it
  local sw = UIParent:GetWidth()
  local dx = 160
  if isNum(sw) and sw > 0 then dx = math.max(dx, sw / 2 - WIN_W - 110) end
  f:SetPoint("TOPLEFT", UIParent, "CENTER", dx, 250)
end

-- The window's and a card's measures, for tests (a card's: down from its top edge).
RollFrames.LAYOUT = { width = WIN_W, top = TOP, pad = PAD, gap = CARD_GAP,
  iconTop = ICON_Y, icon = ICON, clockTop = CLOCK_Y, clockHeight = CLOCK_H,
  buttonsTop = BTN_Y, buttonHeight = BTN_H, base = BASE_H, line = LINE_H, foot = FOOT }

-- The gear: the page of Settings with the switch that turns this window off
-- (the user, 2026-12-12: "a gear icon on the window that takes the players where
-- they can turn that off"). The window stays up: a roll can still be answered.
function RollFrames:OpenSettings()
  local MW = HSQ.MainWindow
  if not (MW and MW.OpenSettings) then return false end
  MW:OpenSettings("loot", "rollWindow")
  return true
end

local function gearButton(parent, onClick, tipTitle, tipBody)
  local Skin = HSQ.Skin
  if Skin and Skin:Enabled() and Skin.SquareButton then
    return Skin:SquareButton(parent, "gear", GEAR, onClick, tipTitle, tipBody)
  end
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(GEAR - 2, GEAR - 2)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexture((Skin and Skin.IconPath and Skin:IconPath("gear")) or "Interface\\Icons\\INV_Misc_Gear_01")
  b:SetScript("OnClick", onClick)
  W.AttachHelp(b, tipTitle, tipBody)
  return b
end

function RollFrames:BuildWindow()
  local f = CreateFrame("Frame", "HearthsquareRollWindow", UIParent, "BackdropTemplate")
  f:SetSize(WIN_W, TOP + BASE_H + PAD)
  place(f)
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  -- (a card hands its own drag to the window and ends it with this)
  function f:DragStop()
    self:StopMovingOrSizing()
    local x, y = self:GetLeft(), self:GetTop()
    local char = HSQ.DB and HSQ.DB.char
    if isNum(x) and isNum(y) and type(char) == "table" then char.rollPlace = { x = x, y = y } end
    self.movedAt = GetTime()
  end
  f:SetScript("OnDragStop", f.DragStop)
  W.DialogBackdrop(f)
  -- no Escape: a key pressed in a fight must never close a roll
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetSize(26, 26)
  close:SetPoint("TOPRIGHT", -3, -2)
  close:SetScript("OnClick", function() RollFrames:Close() end)
  f.gear = gearButton(f, function() RollFrames:OpenSettings() end, L["Settings"],
    L["Opens the roll window's settings. Switch the window off there and the game's own roll frames are back at once."])
  f.gear:SetPoint("RIGHT", close, "LEFT", 0, 0)
  f:Hide()
  f.on = false
  f.title = W.Header(f, L["Loot rolls"])
  f.title:SetPoint("TOPLEFT", 14, -8)
  f.cards = {}
  for i = 1, MAX_CARDS do f.cards[i] = makeCard(f, f) end
  f.first = 0
  local nextBtn = W.Button(f, L["Next items"], NEXT_W, function()
    f.first = (f.first or 0) + math.max(1, f.shown or 1)
    f.wrap = true
    f:Refresh()
  end, "stone")
  nextBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -HEAD_R, -3)
  W.AttachHelp(nextBtn, L["Next items"], L["More items are up than fit here. This shows the next ones. Every item keeps its own time to answer."])
  -- which items are up: it stands in the title's place while there is more than fits
  local pageText = W.Text(f, "", "GameFontHighlightSmall")
  pageText:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -10)
  pageText:SetWidth(WIN_W - 14 - HEAD_R - NEXT_W - 8)
  pageText:SetWordWrap(false)
  show(nextBtn, false)
  pageText:Hide()
  f.next = nextBtn
  f.tops = {}

  function f:Refresh()
    local list = Rolls:List()
    local total = #list
    local first = tonumber(self.first) or 0
    if first >= total then first = 0 end
    self.first, self.wrap = first, nil
    -- as many cards as the screen holds, four at most, one at least
    local sh = UIParent:GetHeight()
    local room = (isNum(sh) and sh > 0) and (sh - 140) or 640
    local y, shown, full = TOP, 0, false
    local tops, moved = {}, false
    for i, c in ipairs(self.cards) do
      local roll = list[first + i]
      local h = roll and cardHeight(roll)
      if roll and not full and (shown == 0 or y + h <= room) then
        drawCard(c, roll)
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -y)
        show(c, true)
        tops[roll.id] = y
        if self.tops[roll.id] and self.tops[roll.id] ~= y then moved = true end
        y = y + h + CARD_GAP
        shown = shown + 1
      else
        full = true
        c.roll = nil
        show(c, false)
      end
    end
    -- a card that moved under the mouse: its buttons wait a moment
    if moved then self.movedAt = GetTime() end
    self.tops, self.shown, self.total = tops, shown, total
    local paged = total > shown
    show(nextBtn, paged)
    self.footText = paged and string.format(L["Items %d to %d of %d"], first + 1, first + shown, total) or nil
    pageText:SetText(self.footText or "")
    pageText:SetShown(paged)
    self.title:SetShown(not paged)
    self.tall = math.max(TOP + PAD, y - CARD_GAP + PAD)
    self:SetHeight(self.tall)
  end

  -- only the clocks: nothing moves
  function f:Clocks()
    for _, c in ipairs(self.cards) do
      if c.on and c.roll and not c.roll.over then setClock(c, c.roll) end
    end
  end
  self.win = f
  return f
end

function RollFrames:BuildStrip()
  local Skin = HSQ.Skin
  local s = CreateFrame("Button", "HearthsquareRollStrip", UIParent)
  s:SetSize(STRIP_W, STRIP_H)
  s:SetPoint("TOPLEFT", self.win, "TOPLEFT", 0, 0)
  s:SetFrameStrata("DIALOG")
  s:SetClampedToScreen(true)
  local bg = s:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(Skin:Role("panel"))
  for _, edge in ipairs({ "TOP", "BOTTOM" }) do
    local line = Util.Crisp(s:CreateTexture(nil, "BORDER"))
    line:SetHeight(1)
    line:SetPoint(edge .. "LEFT"); line:SetPoint(edge .. "RIGHT")
    line:SetColorTexture(Skin:Role("trimLine"))
  end
  s.text = W.Text(s, "", "GameFontNormal", "CENTER")
  s.text:SetPoint("LEFT", 8, 0)
  s.text:SetPoint("RIGHT", -8, 0)
  s.text:SetWordWrap(false)
  s.text:SetTextColor(Skin:Role("chromeGold"))
  s:SetScript("OnClick", function() RollFrames:Open(true) end)
  W.AttachHelp(s, L["Loot rolls"], L["Items are waiting for your roll. Click to open the roll window."])
  s:Hide()
  s.on = false
  self.strip = s
  return s
end

-- The strip's words, and the least seconds left among the rolls I can answer.
local function stripText()
  local n, least = Rolls:Waiting()
  if n == 0 then return nil end
  return Util.Plural(n, L["1 item to roll on"], L["%d items to roll on"]) .. DOT .. seconds(least or 0), least
end

-- The window's sound: the game's soft coin sound, through the addon's one
-- place for notice sounds (UI/Notify.lua): never in a fight, one sound at
-- most in a few seconds. Behind its own switch and the notification sound's.
function RollFrames:Sound()
  if not Settings:Get("rollSound") then return false end
  local N = HSQ.Notify
  if not (N and type(N.Sound) == "function") then return false end
  local kit = type(_G.SOUNDKIT) == "table" and _G.SOUNDKIT[SOUND[1]] or SOUND[2]
  return N:Sound(kit) and true or false
end

-- A roll is about to be lost: the time the window comes up by itself in a
-- fight. 15 seconds before the end, or 30 when more than three items wait for
-- my answer, since they take longer to answer (the user, 2026-12-12: "Open at
-- 15 seconds", then "if its more than 3 items show after 30 seconds"; a roll
-- lasts 60 seconds, so that is 30 seconds left).
function RollFrames.LastCall()
  local n, least = Rolls:Waiting()
  if n == 0 or not least then return false end
  return least <= (n > Rolls.MANY and Rolls.URGENT_MANY or Rolls.URGENT)
end

-- byHand: the player clicked the strip. When the window comes up by itself
-- its buttons wait a moment, so a click that was on its way to something else
-- (the world, an action button) does not roll: half a second, a whole one in
-- a fight. It plays its sound unless `quiet` (never in a fight: Notify:Sound).
function RollFrames:Open(byHand, quiet)
  if not self.ready or Rolls.down then return end
  self.dismissed = false
  if byHand then self.byHand = true end
  show(self.strip, false)
  local was = self.win.on
  show(self.win, true)
  self.win:Raise()
  self.win:Refresh()
  if not was and not byHand then
    local now = GetTime()
    self.win.movedAt = now
    if Rolls.InFight() then self.win.holdUntil = now + GUARD_FIGHT end
    if not quiet and (Rolls:Waiting()) > 0 then self:Sound() end
  end
end

-- The close button: the window goes, the strip stays while a roll waits for me.
function RollFrames:Close()
  self.dismissed, self.byHand, self.lastCall = true, false, false
  show(self.win, false)
  self:Update()
end

-- Window, strip or nothing.
--   * No fight: the window shows what is open, unless I closed it with the X
--     (then it stays away until a new roll).
--   * A fight: a window that is open when the fight starts folds to the strip.
--     My own click on the strip opens it, and so does a roll that is about to
--     be lost (LastCall); then it stays until I close it. After the X it stays
--     away: only the strip turns to its warning color.
--   * The strip shows while the window is away and a roll waits for my answer.
-- why: "new" (a roll arrived), "fight" (a fight began), nil (something
-- changed, a fight ended or the clock moved on). quiet: no sound.
function RollFrames:Update(why, quiet)
  if not self.ready or Rolls.down then return end
  local win, strip = self.win, self.strip
  if #Rolls:List() == 0 then
    show(win, false); show(strip, false)
    self.dismissed, self.byHand, self.lastCall = false, false, false
    win.tops, win.first = {}, 0
    return
  end
  if why == "new" then self.dismissed = false end
  -- the event that starts a fight is a fight already
  local fight = why == "fight" or Rolls.InFight()
  if not fight then self.byHand, self.lastCall = false, false end
  if fight and not self.dismissed and not self.lastCall and RollFrames.LastCall() then self.lastCall = true end
  if not self.dismissed and (not fight or self.byHand or self.lastCall) then
    if win.on then win:Refresh() else self:Open(false, quiet) end
    return
  end
  if win.on then show(win, false) end
  local text, least = stripText()
  self.stripText = text
  if text then
    strip.text:SetText(text)
    -- an item is about to be lost and I closed the window: the strip turns to the warning color
    local urgent = least ~= nil and RollFrames.LastCall()
    if urgent ~= strip.urgent then
      strip.urgent = urgent
      strip.text:SetTextColor(HSQ.Skin:Role(urgent and "bad" or "chromeGold"))
    end
  end
  show(strip, text ~= nil)
end

-- My number is known: the dice tumble and the number lands on it.
function RollFrames:MyRoll(roll)
  local win = self.win
  if not win or not win.on then return end
  for _, c in ipairs(win.cards) do
    if c.on and c.roll == roll and roll.myRoll then
      c.myNum:Show()
      c.shownNum = roll.myRoll
      if c.spin then c.spin:Spin(roll.myRoll, 100) end
      -- (the number and the dice stand still and silent in a fight: UI/RollFx.lua)
      if c.dice then c.dice:Show(); c.dice:Roll(1) end
    end
  end
end

---------------------------------------------------------------------------
-- The emergency box: plain game parts, nothing shared with the window above.
-- Shown only when the roll window stood down while rolls were open. It waits
-- for the end of a fight like every pop-up.
--   * One row for every roll that waits for my answer and that the game's own
--     frames do not hold, however many there are.
--   * A click hands the choice to the game and does nothing else. A row leaves
--     only when its roll is really over for me: the game says so
--     (CANCEL_LOOT_ROLL), the game's own frame took the roll, or the roll's
--     time is long past. So a choice the game refused, or a "this binds"
--     question answered with No, keeps its row.
--   * Need and Greed are off where the game does not allow them.
--   * No close button: a row is answered (Pass is an answer), never lost to a
--     misclick. The box can be dragged out of the way.
---------------------------------------------------------------------------
local BOX_ROW, BOX_TOP = 30, 34
local BOX_GRACE = 5      -- seconds after a roll's time before its row leaves by itself
local BOX_LONGEST = 180  -- a row's time when the game tells none
local BOX_POLL = 1       -- seconds between two looks at what waits

-- The rolls that wait for my answer and that no frame of the game holds.
local function boxOrphans()
  local ids, held = {}, {}
  if Rolls.GameHolds then
    local okHeld, got = pcall(Rolls.GameHolds)
    if okHeld and type(got) == "table" then held = got end
  end
  local okIds, active = pcall(_G.GetActiveLootRollIDs)
  if okIds and type(active) == "table" then
    for _, id in ipairs(active) do
      if not Util.IsSecret(id) and type(id) == "number" and not held[id] then ids[#ids + 1] = id end
    end
  end
  return ids, held
end

-- A row's item and what the game allows for it. Unknown or hidden: the button stays on.
local function boxRead(row)
  local ok, _, name, _, _, _, canNeed, canGreed, _, _, _, _, _, canTransmog = pcall(_G.GetLootRollItemInfo, row.id)
  local known = ok and name ~= nil
  local function no(v) return known and v ~= nil and not Util.IsSecret(v) and not v end
  local function yes(v) return known and v ~= nil and not Util.IsSecret(v) and v and true or false end
  row.name = (known and not Util.IsSecret(name) and type(name) == "string") and name or L["Unknown item"]
  row.label:SetText(row.name)
  -- the second button is Greed, or Transmog where the game offers that in its place
  local second = (no(canGreed) and yes(canTransmog)) and { L["Transmog"], 4, false } or { L["Greed"], 2, no(canGreed) }
  local set = { { L["Need"], 1, no(canNeed) }, second, { L["Pass"], 0, false } }
  for b, btn in ipairs(row.buttons) do
    btn.code, btn.off = set[b][2], set[b][3] and true or false
    btn:SetText(set[b][1])
    if btn.SetEnabled then btn:SetEnabled(not btn.off) end
  end
end

local function boxRow(box, id)
  local row = table.remove(box.spare)
  if not row then
    row = CreateFrame("Frame", nil, box)
    row:SetSize(336, 26)
    row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetPoint("LEFT", 0, 0)
    row.label:SetWidth(140)
    row.label:SetJustifyH("LEFT")
    if row.label.SetWordWrap then row.label:SetWordWrap(false) end
    row.buttons = {}
    for b = 1, 3 do
      local btn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
      btn:SetSize(62, 22)
      btn:SetPoint("LEFT", 142 + (b - 1) * 65, 0)
      -- the click hands the choice to the game; the row stays until the roll is over
      btn:SetScript("OnClick", function()
        if btn.off or not row.id then return end
        pcall(_G.RollOnLoot, row.id, btn.code)
      end)
      row.buttons[b] = btn
    end
  end
  row.id = id
  local left
  local okLeft, ms = pcall(_G.GetLootRollTimeLeft, id)
  if okLeft and not Util.IsSecret(ms) and type(ms) == "number" and ms > 0 then left = ms / 1000 end
  row.ends = GetTime() + (left or BOX_LONGEST) + BOX_GRACE
  boxRead(row)
  row:Show()
  box.rows[#box.rows + 1] = row
  return row
end

-- A row leaves (id nil: all of them).
local function boxDrop(box, id)
  for i = #box.rows, 1, -1 do
    local row = box.rows[i]
    if id == nil or row.id == id then
      table.remove(box.rows, i)
      row.id = nil
      row:Hide()
      box.spare[#box.spare + 1] = row
    end
  end
end

local function boxLayout(box)
  for i, row in ipairs(box.rows) do
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 12, -(BOX_TOP + (i - 1) * BOX_ROW))
  end
  box:SetHeight(46 + math.max(#box.rows, 1) * BOX_ROW)
  show(box, #box.rows > 0)
  if not box.on and box.ticker then
    box.ticker:Cancel()
    box.ticker = nil
  end
end

-- What the box shows now: a row for every roll that waits and has no frame of
-- the game. A row goes when the game's own frame took its roll, or when the
-- roll's time is long past.
local function boxFill(box)
  local ids, held = boxOrphans()
  local now = GetTime()
  for i = #box.rows, 1, -1 do
    local row = box.rows[i]
    if held[row.id] then
      boxDrop(box, row.id)
    elseif now >= row.ends then
      box.gone[row.id] = true
      boxDrop(box, row.id)
    end
  end
  local have = {}
  for _, row in ipairs(box.rows) do
    have[row.id] = true
    boxRead(row)
  end
  for _, id in ipairs(ids) do
    if not have[id] and not box.gone[id] then boxRow(box, id) end
  end
  boxLayout(box)
end

function RollFrames:Emergency()
  local box = self.box
  if not box then
    if #(boxOrphans()) == 0 then return nil end
    box = CreateFrame("Frame", "HearthsquareRollBox", UIParent, "BackdropTemplate")
    box:SetSize(360, 46 + BOX_ROW)
    box:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    box:SetFrameStrata("DIALOG")
    if box.SetBackdrop then
      box:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
    end
    local title = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", 0, -14)
    title:SetText(L["Open rolls"])
    box:SetMovable(true)
    box:EnableMouse(true)
    box:SetClampedToScreen(true)
    box:RegisterForDrag("LeftButton")
    box:SetScript("OnDragStart", function(self) self:StartMoving() end)
    box:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    box.rows, box.spare, box.gone = {}, {}, {}
    -- the game says a roll is over for me (I chose, or its time ran out)
    box:RegisterEvent("CANCEL_LOOT_ROLL")
    box:RegisterEvent("CANCEL_ALL_LOOT_ROLLS")
    box:SetScript("OnEvent", function(_, event, id)
      if event == "CANCEL_LOOT_ROLL" then
        if id == nil or Util.IsSecret(id) then return end
        box.gone[id] = true
        boxDrop(box, id)
      else
        boxDrop(box, nil)
      end
      boxLayout(box)
    end)
    self.box = box
  end
  boxFill(box)
  if box.on and not box.ticker and _G.C_Timer and _G.C_Timer.NewTicker then
    box.ticker = _G.C_Timer.NewTicker(BOX_POLL, function() pcall(boxFill, box) end)
  end
  return box.on and box or nil
end

---------------------------------------------------------------------------
function RollFrames:OnEnable()
  -- built once, here: the rolls are only taken from the game when this worked
  local ok, err = pcall(function()
    RollFrames:BuildWindow()
    RollFrames:BuildStrip()
  end)
  self.ready = ok
  if not ok then
    local h = type(_G.geterrorhandler) == "function" and _G.geterrorhandler()
    if type(h) == "function" then pcall(h, err) end
    return
  end
  -- an error while drawing stands the feature down: the game's frames come
  -- back and the emergency box takes what is open
  local function draw(fn)
    return function(...)
      if Rolls.down then return end
      local okDraw, errDraw = pcall(fn, ...)
      if not okDraw then Rolls:StandDown(errDraw) end
    end
  end
  HSQ:On("ROLLS_NEW", draw(function(roll, quiet)
    if type(roll) == "table" and roll.watched then return end -- the game's own card holds it (UI/RollLine.lua)
    local was = RollFrames.win.on
    RollFrames:Update("new", quiet)
    -- one more item in a window that is up already
    if was and RollFrames.win.on and not quiet then RollFrames:Sound() end
  end))
  HSQ:On("ROLLS_CHANGED", draw(function() RollFrames:Update() end))
  HSQ:On("ROLLS_TICK", draw(function()
    if RollFrames.win.on then RollFrames.win:Clocks() else RollFrames:Update() end
  end))
  -- A fight begins: the window folds to the strip at once. A fight ends: the
  -- window comes back with this, or with the next tick of the clock when
  -- another part of the addon has not heard of the fight's end yet.
  HSQ:On("ROLLS_FIGHT", draw(function(fight)
    RollFrames:Update(fight and "fight" or nil)
  end))
  HSQ:On("ROLLS_MYROLL", function(roll)
    -- an extra: an error here must never cost the card
    pcall(RollFrames.MyRoll, RollFrames, roll)
  end)
  HSQ:On("ROLLS_DOWN", function()
    pcall(function()
      show(RollFrames.win, false)
      show(RollFrames.strip, false)
    end)
    -- no pop-up in a fight: the box waits for the fight's end
    if Rolls.InFight() then RollFrames.boxWaits = true else pcall(RollFrames.Emergency, RollFrames) end
  end)
  HSQ:On("ROLLS_FIGHT", function(fight)
    if fight or not RollFrames.boxWaits then return end
    RollFrames.boxWaits = nil
    pcall(RollFrames.Emergency, RollFrames)
  end)
  Rolls:Activate()
end
