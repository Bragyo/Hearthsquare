-- The Hub page: big cards on the left, smaller ones on the right, and the switch to the town.
--
-- What the cards say comes from Home/Hub.lua; this file only draws it. The
-- page scrolls as a whole, so a card is exactly as tall as what it has to say,
-- and one with nothing to say folds to a single line.
local _, HSQ = ...
local HubView = HSQ:NewModule("HubView")
local W, L, Util, Hub = HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.Hub

local GAP = 10
local BAR = 24            -- room a scroll bar takes at the right of a scrolling area
HubView.TOP_GAP = 8      -- space between the header rule and where scrolled cards are cut off
local LEFT_SHARE = 0.6    -- the wide column's share of the page
local TITLE_H = 38        -- a card's title row (the title and the card's button)
local HEAD_H = 20         -- the headline under it
local ROW_H = 42          -- a rich row in a big card (its grey line may take two lines)
local FACT_H, FACT2_H, FACT3_H = 20, 34, 46 -- a row in a small card: one line, two, or a second line that wraps
local WHEEL = 60          -- how far one turn of the mouse wheel moves the page
local DATA_H = 26         -- the guild data line under the page title (Collect now)

local function size(f)
  local w, h = f:GetWidth(), f:GetHeight()
  if type(w) ~= "number" or type(h) ~= "number" or w < 10 then return nil end
  return w, h
end

-- A button as wide as its words.
local function fitButton(b, text, min)
  local fs = b.GetFontString and b:GetFontString()
  local w = fs and fs.GetStringWidth and fs:GetStringWidth()
  if type(w) ~= "number" or w <= 0 then w = Util.Chars(text) * 7 end
  b:SetWidth(math.max(min or 70, math.floor(w + 26)))
  return b
end

-- The name of the building a card opens ("War Room"), or nil when I may not open it.
local function buildingName(section)
  local MW = HSQ.MainWindow
  for _, s in ipairs(MW and MW.VisibleSections and MW:VisibleSections() or {}) do
    if s.id == section then return L[s.label] end
  end
  return nil
end

local function hoverMember(row, name)
  local card = HSQ.HoverCard
  return name ~= nil and card ~= nil and card.Show ~= nil and card:Show(row, name) == true
end

local function hideHover()
  GameTooltip:Hide()
  local card = HSQ.HoverCard
  if card and card.Hide then card:Hide() end
end

---------------------------------------------------------------------------
-- One card
---------------------------------------------------------------------------
-- A row of a big card, as the rich list wants it. A guildmate's row gets their
-- class picture and colour unless the row brings a picture of its own.
-- (the new look's cards, UI/HubWall.lua, use the same)
HubView.BuildingName, HubView.HoverMember, HubView.HideHover = buildingName, hoverMember, hideHover

local function richRow(d)
  local row = { title = d.title, line = d.line, right = d.right, icon = d.icon, link = d.link, member = d.member, onClick = d.onClick }
  local m = d.member and HSQ.Members:Get(d.member)
  local class = m and m.class
  if class and not d.icon then
    local MC = HSQ.MemberCard
    if MC and MC.ClassIcon then row.setIcon = function(tex) MC.ClassIcon(tex, class) end end
    -- (the name in its class colour, as the Tavern writes it; on parchment the text is made readable)
    if MC and MC.ClassColor then row.title = MC.ClassColor(class) .. tostring(d.title or "") .. "|r" end
  end
  return row
end

-- A row of a small card: what it is on the left, the number on the right, and
-- a second, smaller line when there is more to say.
local function factRow(card, i)
  local r = card.facts[i]
  if r then return r end
  r = CreateFrame("Button", nil, card)
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(HSQ.Skin:Role("rowHover"))
  r.right = W.Text(r, "", "GameFontNormalSmall", "RIGHT")
  r.right:SetPoint("TOPRIGHT", -4, -4)
  r.title = W.Text(r, "", "GameFontHighlightSmall")
  r.title:SetPoint("TOPLEFT", 4, -4)
  r.title:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
  r.title:SetWordWrap(false)
  r.line = W.Text(r, "", "GameFontDisableSmall")
  r.line:SetPoint("TOPLEFT", 4, -19)
  r.line:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  W.SetWrap(r.line, 2)
  r:SetScript("OnClick", function(self) if self.data and self.data.onClick then self.data.onClick(self.data) end end)
  r:SetScript("OnEnter", function(self)
    local d = self.data
    if not d or hoverMember(self, d.member) then return end
    -- the whole text, for a row the card's width cut short
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(tostring(d.title or ""), 1, 0.82, 0, 1, true)
    if d.line and d.line ~= "" then GameTooltip:AddLine(d.line, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", hideHover)
  card.facts[i] = r
  return r
end

local ANSWER_H = 28 -- a row of answer buttons on the Next raid card

-- Which column each card goes in. items = { { pref = "L" or "R", hL = height in
-- the left column, hR = height in the right one } } in the player's order;
-- returns "L" or "R" for each. A card goes where it prefers (big on the left,
-- small on the right) unless that leaves the page more lopsided than putting it
-- in the other column would, even after a penalty for leaving its own side.
-- (a big card in the narrow column is cramped, so leaving the left costs more)
HubView.LEAVE = { L = 100, R = 40 }
function HubView.Balance(items)
  local out, hl, hr = {}, 0, 0
  for i, it in ipairs(items) do
    local costL = math.max(hl + it.hL, hr) + (it.pref == "L" and 0 or HubView.LEAVE.R)
    local costR = math.max(hl, hr + it.hR) + (it.pref == "R" and 0 or HubView.LEAVE.L)
    local side = costL < costR and "L" or (costR < costL and "R" or it.pref)
    out[i] = side
    if side == "L" then hl = hl + it.hL + GAP else hr = hr + it.hR + GAP end
  end
  return out, hl, hr
end

local function buildCard(parent, def, wheel)
  local card = W.Card(parent, L[def.label])
  card.def, card.facts = def, {}
  card.body:Hide() -- the parts below sit on the card itself, so it can be measured row by row
  card.title:SetWordWrap(false)

  -- the card's one button: into its building (a card with a window of its own opens that)
  local name = (def.open and def.button and L[def.button]) or buildingName(def.section) or L["Open"]
  card.button = fitButton(W.Button(card, name, 100, function()
    if def.open then def.open() return end
    if HSQ.MainWindow then HSQ.MainWindow:Open(def.section) end
  end, "stone"), name)
  card.button:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -8)
  card.title:SetPoint("RIGHT", card.button, "LEFT", -8, 0)

  card.headline = W.Text(card, "", "GameFontHighlight")
  card.headline:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -TITLE_H)
  card.headline:SetPoint("RIGHT", card, "RIGHT", -14, 0)
  card.headline:SetWordWrap(false)

  -- what a card with nothing to say shows instead
  card.empty = W.Text(card, "", "GameFontDisableSmall")
  card.empty:SetJustifyV("TOP")

  card.more = W.Text(card, "", "GameFontDisableSmall", "RIGHT")
  card.more:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -14, 8)

  if def.size == "big" then
    card.list = W.RichList(card, ROW_H)
    card.list.rightWidth = 96
    card.list.wrapLines = true
    -- every row is on show: the wheel moves the page, not the list
    card.list:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)
  end

  -- the answer buttons of the Next raid card, made when first needed
  function card:Answers()
    if self.answerBtns then return self.answerBtns end
    local Events = HSQ.Events
    self.answerBtns = {}
    for i, st in ipairs(Events and Events.STATUSES or {}) do
      local b = W.Button(self, L[Events.STATUS_LABEL[st]], 80, function()
        local a = self.data and self.data.answer
        if not a then return end
        local ok, why = Events:SignUp(a.event, st, a.role)
        if not ok then HSQ:Print(L["Couldn't do that: "] .. tostring(why)) end
        HubView:Refresh()
      end, "stone")
      self.answerBtns[i] = b
    end
    return self.answerBtns
  end

  function card:Fill(data)
    self.data = data
    local wantAnswer = data.answer ~= nil and data.empty == nil
    if wantAnswer or self.answerBtns then
      for _, b in ipairs(self:Answers()) do b:SetShown(wantAnswer) end
    end
    local lines = data.lines or {}
    self.folded = data.empty ~= nil
    self.headline:SetText(data.headline or "")
    self.headline:SetShown(not self.folded and data.headline ~= nil)
    self.empty:SetText(data.empty or "")
    self.empty:SetShown(self.folded)
    self.more:SetText(not self.folded and data.more and string.format(L["+%d more"], data.more) or "")
    -- something that cannot wait gives the button its soft glow
    self.button:SetStyle(data.urgent and "crimson" or "stone")
    if self.button.SetAttention then self.button:SetAttention(data.urgent) end
    local shown = self.folded and 0 or #lines
    if self.list then
      local rows = {}
      for i = 1, shown do rows[i] = richRow(lines[i]) end
      self.list:SetHeight(math.max(1, shown * ROW_H + 2))
      self.list:SetShown(shown > 0)
      self.list:SetData(rows)
    else
      for i = 1, shown do
        local r, d = factRow(self, i), lines[i]
        r.data = d
        r.title:SetText(d.title or "")
        r.right:SetText(d.right or "")
        r.line:SetText(d.member and W.GlueName(d.line or "", d.member) or d.line or "")
        r.tall = d.line ~= nil and d.line ~= ""
        r:Show()
      end
      for i = shown + 1, #self.facts do self.facts[i]:Hide() end
    end
  end

  -- Put the card's parts in place for this width. Returns how tall the card is.
  function card:Arrange(w)
    local data = self.data or {}
    local buttonW = self.button:GetWidth()
    if type(buttonW) ~= "number" then buttonW = 100 end
    W.FitText(self.title, w - buttonW - 14 - 10 - 8, 10)
    self.empty:ClearAllPoints()
    if self.folded then
      -- one line when the sentence fits beside the title, else the sentence below it
      local titleW = self.title.GetStringWidth and self.title:GetStringWidth()
      local measure = self.empty.GetUnboundedStringWidth or self.empty.GetStringWidth
      local textW = measure and measure(self.empty)
      local room = w - 14 - 12 - 8 - buttonW - 10
      if type(titleW) == "number" and type(textW) == "number" and titleW + textW <= room then
        self.empty:SetPoint("LEFT", self.title, "LEFT", titleW + 12, 0)
        self.empty:SetWidth(textW + 2)
        self.empty:SetWordWrap(false)
        return TITLE_H + 2
      end
      self.empty:SetPoint("TOPLEFT", self, "TOPLEFT", 14, -(TITLE_H - 2))
      self.empty:SetWidth(math.max(40, w - 28))
      self.empty:SetWordWrap(true)
      local h = self.empty:GetStringHeight()
      if type(h) ~= "number" or h < 10 then h = 12 end
      return TITLE_H - 2 + math.min(h, 40) + 10
    end
    local y = TITLE_H
    if data.headline then y = y + HEAD_H end
    local lines = data.lines or {}
    if self.list then
      self.list:ClearAllPoints()
      self.list:SetPoint("TOPLEFT", self, "TOPLEFT", 8, -y)
      self.list:SetPoint("RIGHT", self, "RIGHT", -8, 0)
      y = y + #lines * ROW_H
    else
      for i = 1, #lines do
        local r = self.facts[i]
        if r then
          local h = r.tall and FACT2_H or FACT_H
          -- a second line too long for the card takes two lines instead of ending in "..."
          local measure = r.tall and (r.line.GetUnboundedStringWidth or r.line.GetStringWidth)
          local lw = measure and measure(r.line)
          if type(lw) == "number" and type(w) == "number" and lw > w - 28 then h = FACT3_H end
          r:ClearAllPoints()
          r:SetPoint("TOPLEFT", self, "TOPLEFT", 10, -y)
          r:SetPoint("RIGHT", self, "RIGHT", -10, 0)
          r:SetHeight(h)
          y = y + h
        end
      end
    end
    if data.answer and self.answerBtns then
      local inner = w - 20
      local perRow = inner >= 300 and #self.answerBtns or 2
      local bw = math.floor((inner - (perRow - 1) * 4) / perRow)
      for i, b in ipairs(self.answerBtns) do
        local col, row = (i - 1) % perRow, math.floor((i - 1) / perRow)
        b:SetWidth(bw)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", self, "TOPLEFT", 10 + col * (bw + 4), -(y + 4 + row * ANSWER_H))
      end
      y = y + 4 + math.ceil(#self.answerBtns / perRow) * ANSWER_H
    end
    if data.more then y = y + 14 end
    return y + 10
  end

  return card
end

---------------------------------------------------------------------------
-- First steps: a few things to do and the chapters of the introduction not
-- taken yet. What is on it comes from UI/Intro.lua (Intro:FirstSteps). It ticks
-- itself, can be closed, and goes away when all is done. It is kept for this
-- character on this computer; nothing is sent.
---------------------------------------------------------------------------
local STEP_H, CHAPTER_H = 22, 26
local BOX = "Interface\\Buttons\\UI-CheckBox-Up"

local function stepRow(card, i)
  local r = card.steps[i]
  if r then return r end
  r = CreateFrame("Button", nil, card)
  r:SetHeight(STEP_H)
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(HSQ.Skin:Role("rowHover"))
  r.box = r:CreateTexture(nil, "ARTWORK")
  r.box:SetSize(16, 16)
  r.box:SetPoint("LEFT", 4, 0)
  r.title = W.Text(r, "", "GameFontHighlight")
  r.title:SetPoint("LEFT", r.box, "RIGHT", 6, 0)
  r.title:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  r.title:SetWordWrap(false)
  -- a step's row goes to where it is done (a view change only)
  r:SetScript("OnClick", function(self) if self.data and self.data.go then HSQ.SafeCall(self.data.go) end end)
  r:SetScript("OnEnter", function(self)
    local d = self.data
    if not d then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(tostring(d.title or ""), 1, 0.82, 0, 1, true)
    if d.line and d.line ~= "" then GameTooltip:AddLine(d.line, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", hideHover)
  card.steps[i] = r
  return r
end

local function chapterRow(card, i)
  local r = card.chapters[i]
  if r then return r end
  r = CreateFrame("Frame", nil, card)
  r:SetHeight(CHAPTER_H)
  r.button = W.Button(r, "", 70, function()
    if r.data and HSQ.Intro then HSQ.Intro:Start(r.data.key) end
  end, "stone")
  r.button:SetHeight(22)
  r.button:SetPoint("RIGHT", -2, 0)
  r.minutes = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
  r.minutes:SetPoint("RIGHT", r.button, "LEFT", -8, 0)
  r.title = W.Text(r, "", "GameFontHighlight")
  r.title:SetPoint("LEFT", 4, 0)
  r.title:SetPoint("RIGHT", r.minutes, "LEFT", -6, 0)
  r.title:SetWordWrap(false)
  card.chapters[i] = r
  return r
end

local function buildFirst(parent)
  local card = W.Card(parent, L["First steps"])
  card.steps, card.chapters = {}, {}
  card.body:Hide() -- the rows sit on the card itself, as on the other cards
  card.title:SetWordWrap(false)
  card.close = fitButton(W.Button(card, L["Close"], 70, function()
    if HSQ.Intro then HSQ.Intro:CloseSteps() end
  end, "quiet"), L["Close"])
  card.close:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -8)
  card.title:SetPoint("RIGHT", card.close, "LEFT", -8, 0)
  W.AttachHelp(card.close, L["First steps"], L["Takes this card off your Hub. The introduction stays in Settings, under Help, and in the question mark's list of all help."])

  function card:Fill(data)
    self.data = data
    local tick = (HSQ.Skin and HSQ.Skin:IconPath("check")) or "Interface\\Buttons\\UI-CheckBox-Check"
    for i, st in ipairs(data.steps) do
      local r = stepRow(self, i)
      r.data = st
      r.title:SetText(st.title or "")
      r.title:SetTextColor(HSQ.Skin:Color(r, st.done and "muted" or "accent"))
      r.box:SetTexture(st.done and tick or BOX)
      r:Show()
    end
    for i = #data.steps + 1, #self.steps do self.steps[i]:Hide() end
    for i, ch in ipairs(data.chapters) do
      local r = chapterRow(self, i)
      r.data = ch
      r.title:SetText(ch.title or "")
      r.minutes:SetText(ch.minutes or "")
      local word = ch.resume and L["Go on"] or L["Start"]
      r.button:SetText(word)
      fitButton(r.button, word, 64)
      -- the next chapter to take is the card's one crimson button
      r.button:SetStyle(ch.first and "crimson" or "stone")
      r:Show()
    end
    for i = #data.chapters + 1, #self.chapters do self.chapters[i]:Hide() end
  end

  -- The things to do on the left, the chapters on the right (one under the
  -- other in a narrow window). Returns how tall the card is.
  function card:Arrange(w)
    local data = self.data or { steps = {}, chapters = {} }
    local two = w >= 480 and #data.chapters > 0
    local leftW = two and math.floor((w - 20 - GAP * 2) * 0.42) or (w - 20)
    local yl = TITLE_H
    for i = 1, #data.steps do
      local r = self.steps[i]
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", self, "TOPLEFT", 10, -yl)
      r:SetWidth(leftW)
      yl = yl + STEP_H
    end
    local x, yr = 10, yl + 6
    if two then x, yr = 10 + leftW + GAP * 2, TITLE_H - 2 end
    for i = 1, #data.chapters do
      local r = self.chapters[i]
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", self, "TOPLEFT", x, -yr)
      r:SetWidth(math.max(60, w - x - 10))
      yr = yr + CHAPTER_H
    end
    if #data.chapters == 0 then yr = 0 end
    return math.max(yl, yr) + 10
  end

  return card
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
function HubView:Build(parent)
  if self.frame then return self.frame end
  if HSQ.MainWindow.hall and HSQ.HubWall then return HSQ.HubWall:Build(parent) end -- the new look's page
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints()
  self.frame = f
  f.cards = {}

  -- the switch to the town and the card picker (the home page puts them at
  -- the right of the page title: see HubView:Anchor)
  f.townBtn = fitButton(W.Button(f, L["Painted town"], 110, function() HSQ.Settings:Set("homeView", "town") end, "stone"), L["Painted town"])
  f.townBtn:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -4, 30)
  W.AttachHelp(f.townBtn, L["Painted town"], L["Show the painted town again."])
  f.changeBtn = fitButton(W.Button(f, L["Choose cards"], 120, function() HubView:TogglePicker() end, "stone"), L["Choose cards"])
  f.changeBtn:SetPoint("RIGHT", f.townBtn, "LEFT", -6, 0)
  W.AttachHelp(f.changeBtn, L["Choose cards"], L["Choose which cards you see here, and in what order."])
  HSQ.Help:Anchor("hub.change", f.changeBtn)
  HSQ.Help:Anchor("hub.town", f.townBtn)

  -- guild data: when it was last collected, and Collect now (Core/DataFlow.lua)
  local data = CreateFrame("Frame", nil, f)
  data:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -2)
  data:SetPoint("TOPRIGHT", f, "TOPRIGHT", -BAR, -2)
  data:SetHeight(DATA_H - 2)
  data.button = fitButton(W.Button(data, L["Collect now"], 100, function()
    local DF = HSQ.DataFlow
    if DF and DF:CanCollect() then DF:Collect() end
    HubView:RefreshData()
  end, "quiet"), L["Collect now"])
  data.button:SetPoint("RIGHT", data, "RIGHT", 0, 0)
  W.AttachHelp(data.button, L["Collect now"], L["Fetch and read in the guild's records and what your pages asked for, now. Choose when this happens by itself with Guild data in Settings."])
  data.meter = W.Meter(data, 120, 12)
  data.meter:SetPoint("RIGHT", data.button, "LEFT", -8, 0)
  data.meter:Hide()
  data.text = W.Text(data, "", "GameFontDisableSmall")
  data.text:SetPoint("LEFT", data, "LEFT", 4, 0)
  data.text:SetPoint("RIGHT", data.button, "LEFT", -8, 0)
  data.text:SetWordWrap(false)
  f.data = data
  HSQ.Help:Anchor("hub.collect", data.button)
  local dataSince = 0
  data:SetScript("OnUpdate", function(_, elapsed)
    -- the bar moves while collecting; otherwise the "ago" line is read now and then
    dataSince = dataSince + (tonumber(elapsed) or 0)
    local DF = HSQ.DataFlow
    if dataSince >= ((DF and DF:Collecting()) and 0.25 or 20) then dataSince = 0; HubView:RefreshData() end
  end)
  HSQ:On("DATAFLOW_CHANGED", function() if f:IsVisible() then HubView:RefreshData() end end)

  local scroll = W.Scroll(f)
  -- the cards scroll out of sight a little below the page's header rule, not right on it
  scroll:SetPoint("TOPLEFT", 0, -(DATA_H + HubView.TOP_GAP))
  scroll:SetPoint("BOTTOMRIGHT", -BAR, 0)
  scroll.scrollBarHideable = true -- the game's scroll frame shows the bar again when it's needed
  local bar = scroll.ScrollBar
  if type(bar) == "table" and bar.Hide then bar:Hide() end
  f.scroll = scroll
  HSQ.Help:Anchor("hub.cards", scroll)
  -- a soft fade where scrolled cards leave the page (only while scrolled down)
  local fade = CreateFrame("Frame", nil, f)
  fade:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, 0)
  fade:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 0, 0)
  fade:SetHeight(12)
  fade:SetFrameLevel((scroll:GetFrameLevel() or 1) + 20)
  local fadeTex = fade:CreateTexture(nil, "OVERLAY")
  fadeTex:SetAllPoints()
  fadeTex:SetColorTexture(1, 1, 1, 1)
  local p = HSQ.Skin and HSQ.Skin.PARCHMENT
  if p and fadeTex.SetGradient and CreateColor then
    pcall(fadeTex.SetGradient, fadeTex, "VERTICAL", CreateColor(p[1], p[2], p[3], 0), CreateColor(p[1], p[2], p[3], 1))
  else
    fadeTex:SetAlpha(0)
  end
  fade:Hide()
  f.fade = fade
  scroll:HookScript("OnVerticalScroll", function(_, offset)
    fade:SetShown(type(offset) == "number" and offset > 0 and HSQ.Skin and HSQ.Skin:Enabled() and true or false)
  end)
  f.wheel = function(delta)
    local range, at = scroll:GetVerticalScrollRange(), scroll:GetVerticalScroll()
    if type(range) ~= "number" or type(at) ~= "number" then return end
    scroll:SetVerticalScroll(math.max(0, math.min(range, at - delta * WHEEL)))
  end

  -- shown when no card is ticked
  f.none = W.Text(scroll.child, L["No cards chosen. Press Choose cards to pick the ones you want."], "GameFontDisable")
  f.none:SetPoint("TOPLEFT", 4, -8)
  f.none:SetWordWrap(true)
  f.none:Hide()

  f:SetScript("OnSizeChanged", function() HubView:Layout() end)
  f:SetScript("OnHide", function() HubView:ClosePicker() end) -- the picker belongs to this page
  self:Listen(f)
  return f
end

-- Keep the page current while it is open: both looks' pages follow the same things.
function HubView:Listen(f)
  -- the countdown to the raid moves on while the page is open
  local since = 0
  f:SetScript("OnUpdate", function(_, elapsed)
    since = since + (tonumber(elapsed) or 0)
    if since >= 30 then since = 0; HubView:Refresh() end
  end)

  -- the cards follow what the town's flags follow (at most every two seconds, and only while on show)
  local soon = Util.Throttle(function() if f:IsVisible() then HubView:Refresh() end end, 2)
  for _, ev in ipairs({ "ROSTER_UPDATED", "NEWS_READ", "FINDER_CHANGED", "RESERVES_CHANGED", "PROFESSIONS_UPDATED", "SETTING_CHANGED",
    "LEGENDS_NEWS", "GAMES_CHANGED", "SUPPLIES_CHANGED", "LEDGER_CHANGED", "QUESTS_UPDATED", "LISTS_CHANGED", "RIGHTS_CHANGED",
    "THEME_CHANGED", "ATLAS_NAMES" }) do
    HSQ:On(ev, soon)
  end
  -- my own choice shows at once
  HSQ:On("HUB_CHANGED", function()
    if f:IsVisible() then HubView:Refresh() end
    HubView:RefreshPicker()
  end)
  -- First steps follows the introduction (a step ticked, a chapter taken, the card closed)
  HSQ:On("INTRO_CHANGED", function() if f:IsVisible() then HubView:Refresh() end end)
end

-- Put the two buttons at the right of the page title.
function HubView:Anchor(page)
  local f = self.frame
  if not f or f.wall or type(page) ~= "table" then return end
  f.townBtn:ClearAllPoints()
  f.townBtn:SetPoint("TOPRIGHT", page, "TOPRIGHT", -4, -2)
end

function HubView:Card(id)
  local f = self.frame
  if f.wall then return HSQ.HubWall:Card(id) end
  local card = f.cards[id]
  if card then return card end
  local def = Hub.BY_ID[id]
  if not def then return nil end
  card = buildCard(f.scroll.child, def, f.wheel)
  f.cards[id] = card
  if id == "raid" then
    HSQ.Help:Anchor("hub.raid", card)
    HSQ.Help:Anchor("hub.button", card.button)
  end
  return card
end

-- The guild data line: what happened last, the bar while collecting, the button.
function HubView:RefreshData()
  local f = self.frame
  local DF = HSQ.DataFlow
  if not (f and f.data and DF) then return end
  local d = f.data
  d.text:SetText(DF:StatusText())
  local p = DF:Progress()
  d.meter:SetShown(p ~= nil)
  if p then d.meter:Set(p, "") end
  local ok, why = DF:CanCollect()
  d.button:SetEnabledWhy(ok, why)
end

-- Read every card again and lay the page out.
function HubView:Refresh()
  local f = self.frame
  if not f then return end
  if f.wall then return HSQ.HubWall:Refresh() end
  self:RefreshData()
  local shown = Hub:Shown()
  self.shown = shown
  local on = {}
  for _, id in ipairs(shown) do
    local card = self:Card(id)
    if card then
      on[id] = true
      card:Fill(Hub:Data(id))
      card:Show()
    end
  end
  for id, card in pairs(f.cards) do if not on[id] then card:Hide() end end
  f.none:SetShown(#shown == 0)
  self:RefreshFirst(f)
  self:Layout()
end

-- First steps sits above the cards while there is something left on it.
function HubView:RefreshFirst(f)
  local Intro = HSQ.Intro
  local first = Intro and Intro.FirstSteps and Intro:FirstSteps() or nil
  if first then
    if not f.first then f.first = buildFirst(f.scroll.child) end
    f.first:Fill(first)
    f.first:Show()
  elseif f.first then
    f.first:Hide()
  end
  f.firstOn = first ~= nil
end

-- Two columns: the big cards on the left, the small ones on the right, each in
-- my order. With cards of one size only, they take the whole width.
function HubView:Layout()
  local f = self.frame
  if not f then return end
  if f.wall then return HSQ.HubWall:Layout() end
  local w = size(f)
  if not w then return end
  w = math.max(100, w - BAR)
  local page = f.scroll.child
  local big, small = {}, {}
  for _, id in ipairs(self.shown or {}) do
    local card = f.cards[id]
    if card then table.insert(card.def.size == "big" and big or small, card) end
  end
  local leftW = math.floor((w - GAP) * LEFT_SHARE)
  local rightW = w - GAP - leftW
  local rightX = leftW + GAP
  if #small == 0 then leftW = w elseif #big == 0 then rightW, rightX = w, 0 end
  local function put(card, x, y, width)
    local h = card:Arrange(width)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", page, "TOPLEFT", x, -y)
    card:SetSize(width, h)
    card.at = { x = x, y = y, w = width, h = h } -- kept for the tests
    return h
  end
  -- First steps takes the whole width above the two columns
  local top = 0
  if f.firstOn and f.first then top = put(f.first, 0, 0, w) + GAP end
  f.none:ClearAllPoints()
  f.none:SetPoint("TOPLEFT", page, "TOPLEFT", 4, -(top + 8))
  local height
  if #small == 0 or #big == 0 then
    -- one size only: one column, the whole width
    local y = top
    for _, card in ipairs(big) do y = y + put(card, 0, y, leftW) + GAP end
    for _, card in ipairs(small) do y = y + put(card, rightX, y, rightW) + GAP end
    height = math.max(y, top + 20)
  else
    -- both sizes: the cards stay in my order, and each goes to the column that
    -- keeps the two about as tall as each other (big ones left, small ones right
    -- where that does not fight the balance)
    local ordered, items = {}, {}
    for _, id in ipairs(self.shown or {}) do
      local card = f.cards[id]
      if card then
        ordered[#ordered + 1] = card
        items[#items + 1] = { pref = card.def.size == "big" and "L" or "R", hL = card:Arrange(leftW), hR = card:Arrange(rightW) }
      end
    end
    local sides = HubView.Balance(items)
    local yl, yr = top, top
    for i, card in ipairs(ordered) do
      if sides[i] == "L" then yl = yl + put(card, 0, yl, leftW) + GAP
      else yr = yr + put(card, rightX, yr, rightW) + GAP end
    end
    height = math.max(yl, yr, 20)
  end
  f.none:SetWidth(math.max(40, w - 8))
  page:SetSize(w, height)
end

---------------------------------------------------------------------------
-- Choose cards: tick the ones to show, move them up or down, or start from a set
---------------------------------------------------------------------------
local PICK_W, PICK_ROW = 380, 26
local ARROW = "Interface\\Buttons\\UI-ScrollBar-Scroll"

local function arrow(parent, dir, onClick, tip)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(22, 22)
  local art = W.Hall() and HSQ.Skin:Path("drop")
  b:SetNormalTexture(art or ARROW .. dir .. "Button-Up")
  b:SetPushedTexture(art or ARROW .. dir .. "Button-Down")
  b:SetDisabledTexture(art or ARROW .. dir .. "Button-Disabled")
  b:SetHighlightTexture(art or ARROW .. dir .. "Button-Highlight")
  if art then
    for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
      local t = b[get] and b[get](b)
      if t then
        if dir == "Up" then t:SetTexCoord(0, 1, 1, 0) end
        if get == "GetDisabledTexture" then t:SetAlpha(0.35) end
        if get == "GetHighlightTexture" then t:SetBlendMode("ADD"); t:SetAlpha(0.35) end
      end
    end
  end
  b:SetScript("OnClick", onClick)
  W.AttachHelp(b, tip)
  return b
end

local function pickerRow(p, i)
  local r = p.rows[i]
  if r then return r end
  r = CreateFrame("Frame", nil, p)
  r:SetHeight(PICK_ROW)
  r.check = W.CheckBox(r)
  r.check:SetSize(24, 24)
  r.check:SetPoint("LEFT", 0, 0)
  r.check:SetHitRectInsets(0, -200, 0, 0)
  r.check:SetScript("OnClick", function(self)
    local on = self:GetChecked() and true or false
    HSQ.PlaySound(on and 856 or 857)
    Hub:Toggle(r.id, on)
  end)
  r.name = W.Text(r, "", "GameFontHighlight")
  r.name:SetPoint("LEFT", r.check, "RIGHT", 4, 1)
  r.down = arrow(r, "Down", function() Hub:Move(r.id, 1) end, L["Move down"])
  r.down:SetPoint("RIGHT", 0, 0)
  r.up = arrow(r, "Up", function() Hub:Move(r.id, -1) end, L["Move up"])
  r.up:SetPoint("RIGHT", r.down, "LEFT", -2, 0)
  p.rows[i] = r
  return r
end

function HubView:BuildPicker()
  if self.picker then return self.picker end
  local p = CreateFrame("Frame", "HearthsquareHubPicker", UIParent, "BackdropTemplate")
  self.picker = p
  W.Stack(p, "card") -- above the Hearthsquare window, below dropdown lists
  W.Dim(p) -- the window behind it dims while it is open
  p:SetClampedToScreen(true)
  p:SetMovable(true); p:EnableMouse(true); p:RegisterForDrag("LeftButton")
  p:SetScript("OnDragStart", p.StartMoving)
  p:SetScript("OnDragStop", p.StopMovingOrSizing)
  table.insert(UISpecialFrames, "HearthsquareHubPicker") -- Escape closes it
  W.DialogBackdrop(p)
  p.rows = {}

  p.title = W.Header(p, L["Choose cards"])
  p.title:SetPoint("TOPLEFT", 20, -16)
  local wall = HSQ.MainWindow.hall and true or false -- the new look: one list, for one wall
  p.hint = W.Text(p, wall and L["Tick the cards you want to see. The arrows move a card forward or back on the wall."]
    or L["Tick the cards you want to see. The arrows move a card up or down on its side of the page."], "GameFontHighlightSmall")
  p.hint:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -6)
  p.hint:SetWidth(PICK_W - 40)
  p.hint:SetWordWrap(true)
  p.hint:SetJustifyV("TOP")

  -- start again from one of the sets
  p.set = W.Dropdown(p, 200, {}, function(key)
    if Hub.SETS[key] then Hub:UseSet(key) else HubView:RefreshPicker() end
  end)
  p.set:SetPoint("TOPLEFT", p, "TOPLEFT", 20, -104)
  W.Label(p, L["Starting set"], p.set)
  W.AttachHelp(p.set, L["Starting set"], L["Raider, Crafter, Officer or Everything. Until you choose, you get the set that fits your role."])

  p.bigHead = W.Text(p, wall and L["Your cards"] or L["Big cards, on the left"], "GameFontNormal")
  p.smallHead = W.Text(p, L["Small cards, on the right"], "GameFontNormal")

  p.note = W.Text(p, L["Kept for this character on this computer. Nothing is sent."], "GameFontDisableSmall")
  p.note:SetWidth(PICK_W - 150)
  p.note:SetWordWrap(true)
  p.note:SetJustifyV("TOP")
  p.done = W.Button(p, L["Done"], 96, function() HubView:ClosePicker() end, "crimson")
  p.done:SetPoint("BOTTOMRIGHT", -18, 16)
  p.note:SetPoint("BOTTOMLEFT", 20, 16)
  p:SetScript("OnHide", function() p.open = false end) -- closed with Escape
  p:Hide()
  return p
end

function HubView:ClosePicker()
  local p = self.picker
  if not p then return end
  p.open = false
  p:Hide()
end

-- The picker's rows: for each size, my cards in my order, then the ones I left out.
function HubView:RefreshPicker()
  local p = self.picker
  if not p then return end
  local picked = Hub:Picked()
  local on, order = {}, {}
  for _, id in ipairs(picked) do on[id] = true; order[#order + 1] = id end
  for _, def in ipairs(Hub.CARDS) do if not on[def.id] then order[#order + 1] = def.id end end

  -- the sets, and "your own choice" once single cards were changed
  local current = Hub:CurrentSet()
  local options = {}
  for _, key in ipairs(Hub.SET_ORDER) do
    local name = Hub.SETS[key].label
    options[#options + 1] = { value = key, label = name }
  end
  if not current then table.insert(options, 1, { value = "own", label = "Your own choice" }) end
  p.set:SetOptions(options)
  p.set:SetValue(current or "own")

  local y, n = 142, 0
  p.shownRows = {}
  local function group(head, cardSize)
    head:ClearAllPoints()
    head:SetPoint("TOPLEFT", p, "TOPLEFT", 20, -y)
    y = y + 20
    local ids = {}
    for _, id in ipairs(order) do
      if (cardSize == nil or Hub.BY_ID[id].size == cardSize) and Hub:Allowed(id) then ids[#ids + 1] = id end
    end
    local last = 0
    for i, id in ipairs(ids) do if on[id] then last = i end end
    for i, id in ipairs(ids) do
      n = n + 1
      local r = pickerRow(p, n)
      r.id = id
      r.name:SetText(L[Hub.BY_ID[id].label])
      r.check:SetChecked(on[id] and true or false)
      -- only a card on show can move, and only past another one on show
      r.up:SetEnabled(on[id] == true and i > 1)
      r.down:SetEnabled(on[id] == true and i < last)
      r.canUp, r.canDown = on[id] == true and i > 1, on[id] == true and i < last
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", p, "TOPLEFT", 20, -y)
      r:SetPoint("RIGHT", p, "RIGHT", -20, 0)
      r:Show()
      p.shownRows[#p.shownRows + 1] = r
      y = y + PICK_ROW
    end
    y = y + 8
  end
  if HSQ.MainWindow.hall then
    p.smallHead:Hide()
    group(p.bigHead, nil)
  else
    group(p.bigHead, "big")
    group(p.smallHead, "small")
  end
  for i = n + 1, #p.rows do p.rows[i]:Hide() end
  p:SetSize(PICK_W, y + 56)
end

function HubView:TogglePicker()
  local p = self.picker
  if p and p.open and p:IsShown() then
    self:ClosePicker()
    return
  end
  p = self:BuildPicker()
  self:RefreshPicker()
  if not p.placed then
    p.placed = true
    p:SetPoint("CENTER", UIParent, "CENTER", 0, 10)
  end
  p.open = true
  p:Show()
end

function HubView:OnEnable()
end
