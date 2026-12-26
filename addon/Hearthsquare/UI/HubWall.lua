-- Town Square in the new look: the Hub's cards as notices on a wooden wall, three
-- or four beside each other, each with its sign, a picture and one button.
--
-- What the cards say comes from Home/Hub.lua and the choice of cards, First steps
-- and the guild data line from UI/HubView.lua, the same as in Classic. This file
-- only draws them.
local _, HSQ = ...
local HubWall = HSQ:NewModule("HubWall")
local W, L, Util, Hub, HubView = HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.Hub, HSQ.HubView

local GAP = 10
local SCROLL = 16          -- room for the scroll bar
local BAR_H = 36           -- the row of buttons over the cards
local CARD_MIN = 270       -- a card is at least this wide; the page takes as many columns as fit
local PAD = 18             -- a card's inner edge
local HEAD_H = 42          -- its sign and name, with the line under them
local BUTTON_H, FOOT_H = 26, 36
local ROW1, ROW2 = 22, 34  -- a row of one line, and of two
local PIC_LEAST, PIC_SPARE = 58, 46
local WHEEL = 60

-- Each card's small gold sign, its picture (a painted scene) and whether the
-- picture is always there or only where the wall has room for it.
HubWall.FACES = {
  raid = { icon = "swords", scene = "warroom", always = true },
  around = { icon = "tankard", scene = "tavern" },
  news = { icon = "scroll", scene = "townhall", always = true },
  week = { icon = "crowncoin", scene = "treasury" },
  loot = { icon = "chest", scene = "loot" },
  professions = { icon = "hammer", scene = "artisans" },
  groups = { icon = "compass", scene = "gate", always = true },
  legends = { icon = "trophy", scene = "legends" },
  prepared = { icon = "backpack", scene = "prepared" },
  games = { icon = "dice", scene = "gamehall" },
  officers = { icon = "quill", scene = "officers" },
  journey = { icon = "map", scene = "welcome", always = true },
}

local function num(v, other) return type(v) == "number" and v or other end

-- How many columns a page of this width has.
function HubWall.Columns(w) return math.max(1, math.min(6, math.floor((w + GAP) / (CARD_MIN + GAP)))) end

-- Which column each card goes to: always the shortest so far, so the cards keep
-- my order from left to right and the wall stays even. heights = one number per
-- card; start = where the columns begin. Returns the column of each card and the
-- height of each column.
function HubWall.Hang(heights, columns)
  local at, tall = {}, {}
  for c = 1, columns do tall[c] = 0 end
  for i, h in ipairs(heights) do
    local best = 1
    for c = 2, columns do if tall[c] < tall[best] - 1 then best = c end end
    at[i] = best
    tall[best] = tall[best] + h + GAP
  end
  return at, tall
end

---------------------------------------------------------------------------
-- One card
---------------------------------------------------------------------------
local function classOf(d)
  local m = d.member and not d.icon and HSQ.Members:Get(d.member)
  return m and m.class
end

-- A class color light enough for the dark name plate (a shaman's blue is not).
local function plateInk(class)
  local c = _G.RAID_CLASS_COLORS and class and _G.RAID_CLASS_COLORS[class]
  if not c then return 1, 1, 1 end
  local r, g, b = c.r, c.g, c.b
  local light = 0.3 * r + 0.59 * g + 0.11 * b
  if light < 0.55 then
    local k = (0.55 - light) / (1 - light)
    r, g, b = r + (1 - r) * k, g + (1 - g) * k, b + (1 - b) * k
  end
  return r, g, b
end
HubWall.PlateInk = plateInk

local function rowTip(self)
  local d = self.data
  if not d or HubView.HoverMember(self, d.member) then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if d.link then GameTooltip:SetHyperlink(d.link)
  else
    GameTooltip:SetText(tostring(d.title or ""), 1, 0.82, 0, 1, true)
    if d.line and d.line ~= "" then GameTooltip:AddLine(d.line, 1, 1, 1, true) end
  end
  GameTooltip:Show()
end

-- A row: a small picture (or none), what it is, a number at the right and a
-- smaller second line. A guildmate in the list of who is around stands on the dark
-- row of the class color (HallKit), with the place at its end.
local function row(card, i)
  local r = card.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, card)
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(HSQ.Skin:Role("rowHover"))
  r.rule = r:CreateTexture(nil, "BACKGROUND")
  r.rule:SetHeight(1)
  r.rule:SetPoint("BOTTOMLEFT", 0, 0); r.rule:SetPoint("BOTTOMRIGHT", 0, 0)
  r.rule:SetColorTexture(HSQ.Skin:Role("rule", 0.30))
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.right = W.Text(r, "", "GameFontNormalSmall", "RIGHT")
  r.title = W.Text(r, "", "GameFontHighlight")
  r.title:SetWordWrap(false)
  r.line = W.Text(r, "", "GameFontDisableSmall")
  r.line:SetWordWrap(false)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r:SetScript("OnClick", function(b, button) W.RowClick(b, button, b.data and b.data.onClick) end)
  r:SetScript("OnEnter", rowTip)
  r:SetScript("OnLeave", HubView.HideHover)
  card.rows[i] = r
  return r
end

-- Fill a row and put its parts in place for the width. Returns its height.
local function setRow(r, d, w, named)
  r.data = d
  local class = classOf(d)
  local has = d.icon ~= nil or class ~= nil
  local two = not named and d.line ~= nil and d.line ~= ""
  local h = two and ROW2 or ROW1
  local size = two and 24 or 18
  r.icon:SetShown(has)
  r.icon:SetSize(size, size)
  r.icon:ClearAllPoints()
  r.icon:SetPoint("LEFT", 2, 0)
  if class and HSQ.MemberCard and HSQ.MemberCard.ClassIcon then HSQ.MemberCard.ClassIcon(r.icon, class)
  elseif d.icon then
    r.icon:SetTexture(d.icon)
    local painted = type(d.icon) == "string" and d.icon:find("Hearthsquare", 1, true)
    if painted then r.icon:SetTexCoord(0, 1, 0, 1) else r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
  end
  local x = has and size + 8 or 2
  r:SetHeight(h)
  W.Person(r, named and class or nil, { name = r.title, icon = r.icon, words = { r.line } })
  r.right:SetText(not named and d.right or "")
  r.right:ClearAllPoints()
  r.title:ClearAllPoints(); r.line:ClearAllPoints()
  if named then
    r.title:SetWidth(0)
    r.title:SetText(tostring(d.title or ""))
    r.title:SetWidth(math.min(math.ceil(num(r.title:GetStringWidth(), 80)) + 1, w * 0.6))
    r.title:SetPoint("LEFT", x + 2, 0)
    r.line:SetText(d.line or "")
    r.line:SetPoint("LEFT", r.title, "RIGHT", 7, 0); r.line:SetPoint("RIGHT", -7, 0)
    r.line:SetJustifyH("RIGHT")
  else
    r.title:SetWidth(0)
    r.title:SetText(d.title or "")
    r.line:SetText(two and (d.member and W.GlueName(d.line, d.member) or d.line) or "")
    r.line:SetJustifyH("LEFT")
    if two then
      r.right:SetPoint("TOPRIGHT", -2, -4)
      r.title:SetPoint("TOPLEFT", x, -3); r.title:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
      r.line:SetPoint("TOPLEFT", x, -19); r.line:SetPoint("RIGHT", -2, 0)
    else
      r.right:SetPoint("RIGHT", -2, 0)
      r.title:SetPoint("LEFT", x, 0); r.title:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
    end
  end
  r.rule:SetShown(not named)
  return h
end

local function picture(card) return HSQ.HallKit:Scene(card) end

local function scenePath(face, data)
  local place = data and data.place
  local path = place and HSQ.Skin:PlacePlate(place.map, place.name)
  return path or HSQ.Skin:Path("scene-" .. face.scene)
end

local function buildCard(parent, def)
  local Skin = HSQ.Skin
  local face = HubWall.FACES[def.id] or { icon = "house", scene = "square" }
  local card = CreateFrame("Frame", nil, parent)
  Skin:Card(card)
  Skin:Nails(card)
  card.def, card.face, card.rows = def, face, {}

  -- the head: a red brush stroke with the gold sign, the name, and the fold button
  local head = CreateFrame("Button", nil, card)
  head:SetPoint("TOPLEFT", 14, -6); head:SetPoint("TOPRIGHT", -14, -6)
  head:SetHeight(HEAD_H - 8)
  card.head = head
  card.title = W.Text(head, L[def.label], "GameFontNormalLarge", "CENTER", true)
  card.title:SetPoint("CENTER", head, "CENTER", 14, 1)
  card.title:SetWordWrap(false)
  card.badge = head:CreateTexture(nil, "ARTWORK", nil, 0)
  card.badge:SetSize(30, 30)
  card.badge:SetPoint("RIGHT", card.title, "LEFT", -3, 0)
  card.sign = head:CreateTexture(nil, "ARTWORK", nil, 1)
  card.sign:SetTexture(Skin:IconPath(face.icon))
  card.sign:SetSize(26, 26)
  card.sign:SetPoint("CENTER", card.badge, "CENTER", 0, 0)
  card.foldMark = W.Text(head, "", "GameFontNormalLarge", "CENTER")
  card.foldMark:SetPoint("RIGHT", -6, 1)
  card.divider = card:CreateTexture(nil, "ARTWORK")
  card.divider:SetTexture(Skin:Path("divider"))
  card.divider:SetPoint("TOPLEFT", PAD, -(HEAD_H - 9)); card.divider:SetPoint("TOPRIGHT", -PAD, -(HEAD_H - 9))
  card.divider:SetHeight(12)
  head:SetScript("OnClick", function() Hub:Fold(def.id, not Hub:Folded(def.id)) end)
  head:SetScript("OnEnter", function(self)
    card.foldMark:SetTextColor(Skin:Color(card, "text"))
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(L[def.label], 1, 0.82, 0)
    GameTooltip:AddLine(Hub:Folded(def.id) and L["Click to open this card."] or L["Click to fold this card up."], 1, 1, 1, true)
    GameTooltip:Show()
  end)
  head:SetScript("OnLeave", function() card.foldMark:SetTextColor(Skin:Color(card, "accent")); GameTooltip:Hide() end)

  card.picture = picture(card)
  card.headline = W.Text(card, "", "GameFontNormal", "LEFT")
  W.SetWrap(card.headline, 2)
  card.empty = W.Text(card, "", "GameFontDisable", "CENTER")
  card.empty:SetWordWrap(true)
  card.more = W.Text(card, "", "GameFontDisableSmall", "RIGHT")
  card.more:SetPoint("BOTTOMRIGHT", -PAD, 16)

  -- the card's one button: into its building (a card with a window of its own opens that)
  card.name = (def.open and def.button and L[def.button]) or HubView.BuildingName(def.section) or L["Open"]
  card.button = W.Button(card, "", 100, function()
    if def.open then def.open() return end
    if HSQ.MainWindow then HSQ.MainWindow:Open(def.section) end
  end, "stone")
  card.button:SetHeight(BUTTON_H)
  card.button:SetPoint("BOTTOM", card, "BOTTOM", 0, 11)
  HubWall.IconButton(card.button, card.name, HSQ.MainWindow.SECTION_ICONS[def.section] or face.icon)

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

  function card:Fill(data) self.data = data end

  -- What the card needs at this width: its rows are set, and its height comes
  -- back, without any picture that is only there to fill the wall.
  function card:Measure(w)
    local data = self.data or {}
    self.w, self.folded = w, Hub:Folded(def.id)
    self.foldMark:SetText(self.folded and "+" or "\226\128\147")
    -- the name keeps clear of its sign and of the fold mark
    self.title:SetWidth(0)
    W.FitText(self.title, w - 104, 12)
    self.title:SetWidth(math.min(math.ceil(num(self.title:GetStringWidth(), 80)) + 1, w - 104))
    local inner = w - 2 * PAD
    local open = not self.folded
    local bare = open and data.empty ~= nil
    self.bare, self.spoken = bare, open and data.headline ~= nil
    self.headline:SetShown(self.spoken)
    self.empty:SetShown(bare)
    self.button:SetShown(open)
    self.divider:SetShown(open)
    for i = 3, 4 do if self.nails and self.nails[i] then self.nails[i]:SetShown(open) end end -- a folded card hangs on two
    self.more:SetText(open and data.more and string.format(L["+%d more"], data.more) or "")
    self.button:SetStyle(data.urgent and "crimson" or "stone")
    if self.button.SetAttention then self.button:SetAttention(data.urgent) end
    local shown = open and not bare and data.lines or {}
    self.lineCount = #shown
    local y = 0
    if self.spoken then
      self.headline:SetWidth(inner)
      self.headline:SetText(data.headline or "")
      self.headH = math.max(16, math.min(34, num(self.headline:GetStringHeight(), 16))) + 4
      y = y + self.headH
    end
    if bare then
      self.empty:SetWidth(inner - 10)
      self.empty:SetText(data.empty or "")
      self.emptyH = math.max(16, math.min(48, num(self.empty:GetStringHeight(), 16))) + 12
      y = y + self.emptyH
    end
    for i, d in ipairs(shown) do
      local r = row(self, i)
      r:SetWidth(inner)
      r.h = setRow(r, d, inner, def.id == "around")
      r:Show()
      y = y + r.h
    end
    for i = #shown + 1, #self.rows do self.rows[i]:Hide() end
    local wantAnswer = open and data.answer ~= nil and not bare
    if wantAnswer or self.answerBtns then for _, b in ipairs(self:Answers()) do b:SetShown(wantAnswer) end end
    self.answerH = 0
    if wantAnswer then
      local widest = 0
      for _, b in ipairs(self.answerBtns) do
        local fs = b:GetFontString()
        widest = math.max(widest, num(fs and fs:GetStringWidth(), 60))
      end
      local n = #self.answerBtns
      self.perRow = (inner - (n - 1) * 4) / n >= widest + 12 and n or 2
      self.answerH = math.ceil(n / self.perRow) * 28 + 4
      y = y + self.answerH
    end
    self.textH = y
    self.pic = open and face.always and not bare and PIC_LEAST or 0
    self.most = open and math.floor(inner / 2) or 0 -- the whole scene, as it was painted
    self.path = open and scenePath(face, data) or nil
    if not self.path then self.pic, self.most = 0, 0 end
    if not open then return HEAD_H + 2 end
    return HEAD_H + 2 + (self.pic > 0 and self.pic + 6 or 0) + y + FOOT_H + 4
  end

  -- Put the parts in place in a card this tall; what is over goes to the picture.
  function card:Place(h, spare)
    local w, inner = self.w, self.w - 2 * PAD
    self:SetSize(w, h)
    local pic = self.pic
    if spare > 0 and self.most > 0 then
      if pic > 0 then pic = math.min(self.most, pic + spare)
      elseif spare >= PIC_SPARE + 6 then pic = math.min(self.most, spare - 6) end
    end
    local used = (pic > 0 and pic + 6 or 0) - (self.pic > 0 and self.pic + 6 or 0)
    local y = HEAD_H + 2
    self.picture:SetShown(pic > 0)
    if pic > 0 then
      self.picture:ClearAllPoints()
      self.picture:SetPoint("TOPLEFT", self, "TOPLEFT", PAD - 4, -y)
      self.picture:Show2(self.path, inner + 8, pic)
      y = y + pic + 6
    end
    if self.folded then return end
    -- a little air above the text when there is still room over
    y = y + math.max(0, math.floor((spare - used) / 2))
    local data = self.data or {}
    if self.spoken then
      self.headline:ClearAllPoints()
      self.headline:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -y)
      y = y + self.headH
    end
    if self.bare then
      self.empty:ClearAllPoints()
      self.empty:SetPoint("TOP", self, "TOP", 0, -(y + 4))
      y = y + self.emptyH
    end
    for i = 1, self.lineCount do
      local r = self.rows[i]
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, -y)
      y = y + r.h
    end
    if self.answerH > 0 and data.answer then
      local bw = math.floor((inner - (self.perRow - 1) * 4) / self.perRow)
      for i, b in ipairs(self.answerBtns) do
        local col, line = (i - 1) % self.perRow, math.floor((i - 1) / self.perRow)
        b:SetWidth(bw)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", self, "TOPLEFT", PAD + col * (bw + 4), -(y + 4 + line * 28))
      end
    end
  end
  return card
end

-- A button with a small gold icon before its words, as wide as they need.
function HubWall.IconButton(b, words, icon)
  local path = icon and HSQ.Skin:IconPath(icon)
  local text = path and ("|T" .. path .. ":16:16:0:0|t " .. words) or words
  b:SetText(text)
  local fs = b:GetFontString()
  local w = num(fs and fs:GetStringWidth(), Util.Chars(words) * 7 + 18)
  b:SetWidth(math.max(96, math.floor(w + 34)))
  return b
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
-- The row of buttons between the two banners, on both views of Town Square: the
-- Guild Hub and the painted town, the one on show in gold.
HubWall.BAR_H = BAR_H
function HubWall:Bar(parent, town)
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetPoint("TOPLEFT", 46, 0); bar:SetPoint("TOPRIGHT", -46, 0)
  bar:SetHeight(BAR_H)
  function bar:Button(words, icon, onClick, style)
    local b = W.Button(self, "", 100, onClick, style)
    b:SetHeight(28)
    return HubWall.IconButton(b, words, icon)
  end
  bar.hub = bar:Button(L["Guild Hub"], "house", function() HSQ.Settings:Set("homeView", "hub") end, town and "stone" or "gold")
  bar.hub:SetPoint("LEFT", 0, 1)
  W.AttachHelp(bar.hub, L["Guild Hub"], L["Switch to the Hub: your cards with what is going on in the guild."])
  bar.town = bar:Button(L["Painted town"], "townhall", function() HSQ.Settings:Set("homeView", "town") end, town and "gold" or "stone")
  bar.town:SetPoint("LEFT", bar.hub, "RIGHT", 6, 0)
  W.AttachHelp(bar.town, L["Painted town"], L["Show the painted town again."])
  return bar
end

function HubWall:Build(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints()
  f.wall, f.cards = true, {}
  self.frame, HubView.frame = f, f

  local bar = self:Bar(f)
  f.bar, f.hubBtn, f.townBtn = bar, bar.hub, bar.town
  f.changeBtn = bar:Button(L["Choose cards"], "checklist", function() HubView:TogglePicker() end, "stone")
  f.changeBtn:SetPoint("LEFT", f.townBtn, "RIGHT", 6, 0)
  W.AttachHelp(f.changeBtn, L["Choose cards"], L["Choose which cards you see here, and in what order."])
  HSQ.Help:Anchor("hub.change", f.changeBtn)
  HSQ.Help:Anchor("hub.town", f.townBtn)

  -- guild data: when it was last collected, and Collect now (Core/DataFlow.lua)
  local data = CreateFrame("Frame", nil, bar)
  data:SetPoint("LEFT", f.changeBtn, "RIGHT", 6, 0)
  data:SetPoint("RIGHT", bar, "RIGHT", 0, 1)
  data:SetHeight(28)
  data.button = W.Button(data, "", 100, function()
    local DF = HSQ.DataFlow
    if DF and DF:CanCollect() then DF:Collect() end
    HubView:RefreshData()
  end, "stone")
  data.button:SetHeight(28)
  HubWall.IconButton(data.button, L["Collect now"], "coins")
  data.button:SetPoint("LEFT", 0, 0)
  W.AttachHelp(data.button, L["Collect now"], L["Fetch and read in the guild's records and what your pages asked for, now. Choose when this happens by itself with Guild data in Settings."])
  data.meter = W.Meter(data, 90, 12)
  data.meter:SetPoint("LEFT", data.button, "RIGHT", 10, 0)
  data.meter:Hide()
  data.text = W.Text(data, "", "GameFontHighlightSmall", "RIGHT")
  data.text:SetPoint("LEFT", data.button, "RIGHT", 10, 0)
  data.text:SetPoint("RIGHT", data, "RIGHT", 0, 0)
  data.text:SetTextColor(HSQ.Skin:Role("chromeMuted"))
  W.SetWrap(data.text, 2)
  f.data = data
  HSQ.Help:Anchor("hub.collect", data.button)
  local dataSince = 0
  data:SetScript("OnUpdate", function(_, elapsed)
    dataSince = dataSince + (tonumber(elapsed) or 0)
    local DF = HSQ.DataFlow
    if dataSince >= ((DF and DF:Collecting()) and 0.25 or 20) then dataSince = 0; HubView:RefreshData() end
  end)
  HSQ:On("DATAFLOW_CHANGED", function() if f:IsVisible() then HubView:RefreshData() end end)

  local scroll = W.Scroll(f)
  scroll:SetPoint("TOPLEFT", 0, -BAR_H)
  scroll:SetPoint("BOTTOMRIGHT", -SCROLL, 0)
  f.scroll = scroll
  HSQ.Help:Anchor("hub.cards", scroll)
  f.wheel = function(delta)
    local range, at = scroll:GetVerticalScrollRange(), scroll:GetVerticalScroll()
    if type(range) ~= "number" or type(at) ~= "number" then return end
    scroll:SetVerticalScroll(math.max(0, math.min(range, at - delta * WHEEL)))
  end

  f.none = W.Text(scroll.child, L["No cards chosen. Press Choose cards to pick the ones you want."], "GameFontHighlight")
  f.none:SetWordWrap(true)
  f.none:Hide()

  f:SetScript("OnSizeChanged", function() HubWall:Layout() end)
  f:SetScript("OnHide", function() HubView:ClosePicker() end)
  HubView:Listen(f)
  return f
end

function HubWall:Card(id)
  local f = self.frame
  local card = f.cards[id]
  if card then return card end
  local def = Hub.BY_ID[id]
  if not def then return nil end
  card = buildCard(f.scroll.child, def)
  f.cards[id] = card
  if id == "raid" then
    HSQ.Help:Anchor("hub.raid", card)
    HSQ.Help:Anchor("hub.button", card.button)
  end
  return card
end

-- Read every card again and hang them up.
function HubWall:Refresh()
  local f = self.frame
  if not f then return end
  HubView:RefreshData()
  local shown, on = Hub:Shown(), {}
  HubView.shown = shown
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
  HubView:RefreshFirst(f)
  self:Layout()
end

-- Where one column of the wall ends early: a painting of the town with the guild's
-- name, so the wall has no hole. It says nothing and is there only for the eye.
local PLAQUE_LEAST = 120
function HubWall:Plaque(x, y, w, h)
  local f = self.frame
  local p = f.plaque
  if not p then
    p = CreateFrame("Frame", nil, f.scroll.child)
    HSQ.Skin:Card(p)
    HSQ.Skin:Nails(p)
    p.picture = picture(p)
    p.name = W.Text(p, "", "GameFontNormalLarge", "CENTER")
    p.name:SetWordWrap(false)
    f.plaque = p
  end
  p:SetSize(w, h)
  p:ClearAllPoints()
  p:SetPoint("TOPLEFT", f.scroll.child, "TOPLEFT", x, -y)
  local pic = math.min(math.floor((w - 2 * PAD) / 2), h - 62)
  local over = math.floor((h - 62 - pic) / 2)
  p.picture:ClearAllPoints()
  p.picture:SetPoint("TOP", p, "TOP", 0, -(16 + over))
  p.picture:Show2(HSQ.Skin:Path("scene-square"), w - 2 * PAD, pic)
  p.name:ClearAllPoints()
  p.name:SetPoint("TOP", p.picture, "BOTTOM", 0, -7)
  p.name:SetText(HSQ.DB:GuildKey() or "Hearthsquare")
  W.FitText(p.name, w - 2 * PAD, 12)
  p:Show()
end

function HubWall:Layout()
  local f = self.frame
  if not f then return end
  local w, viewH = f:GetWidth(), f.scroll:GetHeight()
  if type(w) ~= "number" or w < 100 then return end
  w = w - SCROLL
  local page = f.scroll.child
  local top = 0
  if f.firstOn and f.first then
    local h = f.first:Arrange(w)
    f.first:ClearAllPoints()
    f.first:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    f.first:SetSize(w, h)
    top = h + GAP
  end
  local cards, heights = {}, {}
  for _, id in ipairs(HubView.shown or {}) do cards[#cards + 1] = f.cards[id] end
  local columns = math.min(HubWall.Columns(w), math.max(1, #cards))
  local each = math.floor((w - (columns - 1) * GAP) / columns)
  for i, card in ipairs(cards) do heights[i] = card:Measure(each) end
  local at, tall = HubWall.Hang(heights, columns)
  -- the wall is as tall as its tallest column, and at least fills the window;
  -- the pictures of the shorter columns grow until all end on one line
  local goal = 0
  for c = 1, columns do goal = math.max(goal, tall[c]) end
  if type(viewH) == "number" then goal = math.max(goal, viewH - top + GAP) end
  local y, left, count = {}, {}, {}
  for c = 1, columns do y[c], left[c], count[c] = top, goal - tall[c], 0 end
  for i, card in ipairs(cards) do if not card.folded then count[at[i]] = count[at[i]] + 1 end end
  for i, card in ipairs(cards) do
    local c, spare = at[i], 0
    if not card.folded and count[c] > 0 then
      spare = math.floor(left[c] / count[c])
      local room = card.most > 0 and (card.most - card.pic + (card.pic > 0 and 0 or 6)) or 0
      spare = math.min(spare, room + 28) -- (a card grows by its picture and a little air, never into an empty sheet)
      left[c], count[c] = left[c] - spare, count[c] - 1
    end
    local h = heights[i] + spare
    card:Place(h, spare)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", page, "TOPLEFT", (c - 1) * (each + GAP), -y[c])
    card.at = { x = (c - 1) * (each + GAP), y = y[c], w = each, h = h } -- kept for the tests
    y[c] = y[c] + h + GAP
  end
  -- the largest hole left in the wall gets the painting
  local hole, deep = nil, PLAQUE_LEAST
  for c = 1, columns do
    local room = top + goal - GAP - y[c]
    if #cards > 0 and room > deep then hole, deep = c, room end
  end
  if hole then self:Plaque((hole - 1) * (each + GAP), y[hole], each, math.min(deep, 320))
  elseif f.plaque then f.plaque:Hide() end
  local height = top + 20
  for c = 1, columns do height = math.max(height, y[c] - GAP) end
  f.none:ClearAllPoints()
  f.none:SetPoint("TOPLEFT", page, "TOPLEFT", 8, -(top + 12))
  f.none:SetWidth(math.max(40, w - 16))
  page:SetSize(w, height)
end
