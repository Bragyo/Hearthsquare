-- The What's new window: one card for each big addition of the versions the player has
-- not seen (a game icon, the feature's name, a few lines, "Show me", and the feature's
-- own switches). "Got it" or closing it marks them seen. "Show me" puts the window
-- aside, opens the feature and leaves a small "Back to what's new" button on screen.
-- Logic and saved state: Help/WhatsNew.lua. The cards: Help/WhatsNewData.lua.
local _, HSQ = ...
local Page = HSQ:NewModule("WhatsNewPage")
HSQ.WhatsNewPage = Page
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

local WIN_W, WIN_H = 640, 520
local PAD = 12        -- inside a card
local ICON = 36
local BUTTON_W = 96
local CARD_GAP = 8
local CHECK_H = 26
local LINE_H = 15
local BACK_LIFE = 300 -- seconds the "Back to what's new" button stays on screen

local function num(v) return type(v) == "number" and v or nil end

-- Height of a wrapped text: the game's measure, or an estimate when it gives none.
local function textHeight(fs, text, width)
  local h = fs.GetStringHeight and num(fs:GetStringHeight())
  if h and h > 0 then return h end
  local perLine = math.max(10, math.floor(width / 6.5))
  return math.max(1, math.ceil(Util.Chars(text) / perLine)) * LINE_H
end

local function recolor(fs, role)
  fs:SetTextColor(HSQ.Skin:Color(fs:GetParent(), role))
end

---------------------------------------------------------------------------
-- The pieces (kept in pools, made once)
---------------------------------------------------------------------------
local function versionLine(self)
  local n = self.usedLines + 1
  self.usedLines = n
  local fs = self.lines[n]
  if not fs then
    fs = W.Text(self.scroll.child, "", "GameFontNormal", "LEFT")
    self.lines[n] = fs
  end
  fs:ClearAllPoints()
  fs:Show()
  return fs
end

local function cardFrame(self)
  local n = self.usedCards + 1
  self.usedCards = n
  local c = self.cards[n]
  if c then c:ClearAllPoints(); c:Show(); return c end
  c = CreateFrame("Frame", nil, self.scroll.child)
  if HSQ.Skin and HSQ.Skin:Enabled() then HSQ.Skin:Card(c) end
  c.icon = c:CreateTexture(nil, "ARTWORK")
  c.icon:SetSize(ICON, ICON)
  c.icon:SetPoint("TOPLEFT", PAD, -PAD)
  c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  c.title = W.Text(c, "", "GameFontNormal", "LEFT")
  c.title:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", PAD, 0)
  c.text = W.Text(c, "", "GameFontHighlight", "LEFT")
  c.text:SetWordWrap(true)
  c.text:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -4)
  c.show = W.Button(c, L["Show me"], BUTTON_W, function() Page:ShowMe(c.card) end, "quiet")
  c.show:SetPoint("TOPRIGHT", -PAD, -PAD)
  c.checks = {} -- by setting key
  self.cards[n] = c
  return c
end

-- Fills a card frame and gives its height.
local function fillCard(c, card, width)
  c.card = card
  c:SetWidth(width)
  c.icon:SetTexture(card.icon or HSQ.Theme.NEUTRAL_ICON)
  local canOpen = type(card.open) == "function"
  c.show:SetShown(canOpen)
  c.canOpen = canOpen -- (for the tests)
  local textW = width - PAD * 3 - ICON - (canOpen and (BUTTON_W + PAD) or 0)
  local text = card.text
  if type(text) == "function" then
    local ok, got = HSQ.SafeCall(text)
    text = ok and got or ""
  end
  text = type(text) == "string" and text or ""
  c.words = text -- (for the tests)
  c.title:SetWidth(textW)
  c.title:SetText(card.title or "")
  recolor(c.title, "heading")
  c.text:SetWidth(textW)
  c.text:SetText(text)
  recolor(c.text, "text")
  local y = PAD + 16 + 4 + textHeight(c.text, text, textW)
  -- the feature's own switches: the same settings as on the settings page
  for _, cb in pairs(c.checks) do cb:Hide() end
  c.switches = 0
  for _, key in ipairs(type(card.settings) == "table" and card.settings or {}) do
    local def = HSQ.Settings:Def(key)
    if def and def.type == "toggle" then
      local cb = c.checks[key]
      if not cb then
        cb = W.SettingCheck(c, def)
        c.checks[key] = cb
      end
      cb:ClearAllPoints()
      cb:SetPoint("TOPLEFT", c, "TOPLEFT", PAD + ICON + PAD - 4, -(y + 2))
      cb:Refresh()
      cb:Show()
      c.switches = c.switches + 1
      y = y + CHECK_H
    end
  end
  local tall = math.max(y + PAD, ICON + PAD * 2)
  c:SetHeight(tall)
  return tall
end

---------------------------------------------------------------------------
-- Layout: the cards of each version from the top, each as tall as its words
---------------------------------------------------------------------------
function Page:Layout()
  local f = self.frame
  if not f or not self.scroll then return end
  local child = self.scroll.child
  local width = num(child:GetWidth())
  if not width or width < 100 then width = num(self.scroll:GetWidth()) end
  if not width or width < 100 then width = WIN_W - 70 end
  for i = 1, #self.cards do self.cards[i]:Hide() end
  for i = 1, #self.lines do self.lines[i]:Hide() end
  self.usedCards, self.usedLines = 0, 0
  self.shown = {} -- the ids of the cards on screen, in order (for the tests)
  local y = 0
  local entries = self.entries or (HSQ.WhatsNew and HSQ.WhatsNew:Entries()) or {}
  for _, entry in ipairs(entries) do
    local cards = HSQ.WhatsNew:Cards(entry)
    if #cards > 0 then
      if #self.shown > 0 then
        -- an older version the player also missed: its own line
        y = y + 6
        local head = versionLine(self)
        head:SetPoint("TOPLEFT", child, "TOPLEFT", 2, -y)
        head:SetWidth(width)
        local title = string.format(L["Version %s"], tostring(entry.version))
        if entry.date then title = title .. "  (" .. entry.date .. ")" end
        head:SetText(title)
        recolor(head, "gold")
        y = y + 22
      end
      for _, card in ipairs(cards) do
        local c = cardFrame(self)
        c:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
        y = y + fillCard(c, card, width) + CARD_GAP
        self.shown[#self.shown + 1] = card.id or card.title or "?"
      end
    end
  end
  if #self.shown == 0 then
    local fs = versionLine(self)
    fs:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
    fs:SetWidth(width)
    fs:SetText(L["Nothing to show yet."])
    recolor(fs, "muted")
    y = LINE_H + 8
  end
  child:SetHeight(y + 4)
  if self.scroll.UpdateBar then self.scroll:UpdateBar() end
end

---------------------------------------------------------------------------
-- "Show me": the window steps aside, the feature opens, and a small button on top of
-- the screen brings the news back
---------------------------------------------------------------------------
local function hideBack()
  if Page.back then Page.back:Hide() end
  Page.backUp = false
end

function Page:ShowBack()
  local b = self.back
  if not b then
    b = W.Button(UIParent, L["Back to what's new"], 200, function() Page:Back() end, "gold")
    b:SetPoint("TOP", UIParent, "TOP", 0, -96)
    b:SetFrameStrata("DIALOG")
    W.WidenToWords(b)
    b.close = HSQ.Skin:CloseButton(b)
    b.close:SetSize(22, 22)
    b.close:SetPoint("LEFT", b, "RIGHT", 2, 0)
    b.close:SetScript("OnClick", hideBack)
    self.back = b
  end
  b:Show()
  self.backUp = true
  -- it leaves by itself after a while, unless a later "Show me" put it up again
  self.backTurn = (self.backTurn or 0) + 1
  local turn = self.backTurn
  C_Timer.After(BACK_LIFE, function()
    if Page.backTurn == turn then hideBack() end
  end)
end

function Page:Back()
  hideBack()
  self:Show(self.kept)
end

function Page:ShowMe(card)
  if type(card) ~= "table" or type(card.open) ~= "function" then return end
  self.kept = self.entries
  self:Close() -- (closing marks the news seen)
  HSQ.SafeCall(card.open)
  self:ShowBack()
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
-- Closing it in any way (Got it, the cross, Escape, "Show me") counts as seen.
local function closed()
  if not Page.open then return end
  Page.open = false
  if HSQ.WhatsNew then HSQ.WhatsNew:MarkSeen() end
end

function Page:Close()
  closed()
  if self.frame then self.frame:Hide() end
end

local function build(self)
  local f = CreateFrame("Frame", "HearthsquareWhatsNew", UIParent, "BackdropTemplate")
  f:SetSize(WIN_W, WIN_H)
  f:SetPoint("CENTER")
  HSQ.Widgets.Stack(f, "card")
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  W.DialogBackdrop(f)
  W.Dim(f)
  table.insert(UISpecialFrames, "HearthsquareWhatsNew")
  self.frame = f

  local close = HSQ.Skin:CloseButton(f)
  close:SetPoint("TOPRIGHT", -4, -4)

  f.title = W.Text(f, L["What's new in Hearthsquare"], "GameFontNormalLarge", "LEFT", true)
  f.title:SetPoint("TOPLEFT", 22, -20)
  f.title:SetTextColor(HSQ.Skin:Color(f, "heading"))
  f.sub = W.Text(f, "", "GameFontDisableSmall", "LEFT")
  f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
  f.sub:SetTextColor(HSQ.Skin:Color(f, "muted"))

  self.scroll = W.Scroll(f)
  self.scroll:SetPoint("TOPLEFT", 22, -66)
  self.scroll:SetPoint("BOTTOMRIGHT", -40, 56)
  self.cards, self.lines = {}, {}
  self.usedCards, self.usedLines = 0, 0

  -- the player's own switch: off, and nothing appears after the next update
  local def = HSQ.Settings:Def("whatsNewAuto")
  f.auto = W.CheckBox(f)
  f.auto:SetSize(24, 24)
  f.auto:SetPoint("BOTTOMLEFT", 20, 16)
  f.auto.label = W.Text(f.auto, L["Show this after each update"], "GameFontHighlightSmall")
  f.auto.label:SetPoint("LEFT", f.auto, "RIGHT", 4, 1)
  f.auto:SetHitRectInsets(0, -220, 0, 0)
  f.auto:SetScript("OnClick", function(cb)
    HSQ.Settings:Set("whatsNewAuto", cb:GetChecked() and true or false)
    HSQ.PlaySound(cb:GetChecked() and 856 or 857)
  end)
  if def then W.AttachHelp(f.auto, L[def.label], L[def.help]) end

  f.gotIt = W.Button(f, L["Got it"], 120, function() Page:Close() end, "crimson")
  f.gotIt:SetPoint("BOTTOMRIGHT", -24, 18)

  -- the way to the other look and back, one click (the same button is in Settings)
  local NewLook = HSQ.NewLook
  if NewLook then
    local on = NewLook:On()
    f.look = W.Button(f, on and L["Switch to the classic look"] or L["Switch to the new look"], 170, function()
      local ok, why = NewLook:Switch()
      if not ok then HSQ:Print(why) end
    end, "quiet")
    W.WidenToWords(f.look)
    f.look:SetPoint("RIGHT", f.gotIt, "LEFT", -8, 0)
    local d = HSQ.Settings:Def(on and "lookClassic" or "lookNew")
    if d then W.AttachHelp(f.look, L[d.label], L[d.help]) end
    f.auto:SetHitRectInsets(0, -170, 0, 0)
    f.auto.label:SetPoint("RIGHT", f.look, "LEFT", -8, 1)
    f.auto.label:SetJustifyH("LEFT")
  end

  f:SetScript("OnHide", closed)
  f:SetScript("OnSizeChanged", function() Page:Layout() end)
  self.scroll:HookScript("OnSizeChanged", function() Page:Layout() end)
  HSQ.Notice:Window(f) -- (one pop-up at a time)
  return f
end

-- Shows the window. `entries` (the versions to list) is only given by "Back to what's
-- new", so the player returns to the same cards.
function Page:Show(entries)
  local f = self.frame or build(self)
  self.entries = entries or (HSQ.WhatsNew and HSQ.WhatsNew:Entries()) or {}
  hideBack()
  self.open = true
  local first = self.entries[1]
  local sub = first and string.format(L["Version %s"], tostring(first.version)) or ""
  if first and first.date then sub = sub .. "  (" .. first.date .. ")" end
  f.sub:SetText(sub)
  f.auto:SetChecked(HSQ.Settings:Get("whatsNewAuto") ~= false)
  self:Layout()
  f:Show()
  self:Layout()
  if self.scroll.SetVerticalScroll then self.scroll:SetVerticalScroll(0) end
  return f
end

function Page:Hide()
  self:Close()
end
