-- The journey window (docs/JOURNEY-PLAN.md, docs/journey-mockup.html): the
-- painting of the road on top with the character's name, then a page that
-- scrolls: the four big numbers, The road, Fighting and deaths, Adventuring and
-- gold, Guild and friends. Everything it shows comes from Journey:View(card)
-- (World/Journey.lua): this file only draws.
local _, HSQ = ...
local Window = HSQ:NewModule("JourneyWindow")
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

local WIN_W, WIN_H = 724, 624
local EDGE = 8          -- the painting's distance from the window's edge
local BANNER_H = 176
local BODY_TOP = 214    -- where the page starts, from the window's top
local FOOT_H = 52
local GAP = 8           -- between tiles
local BIG_H, TILE_H = 52, 58
local MARK_H = 92       -- one stop on the road
local CHART_H = 74
local BAR_GAP = 2
local CAUSE_H = 19
local COMP_H = 38
local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- a plain white disc
local CHIME = { "UI_EPICLOOT_TOAST", 31578 }                    -- SOUNDKIT name, and its number

local function num(v) return type(v) == "number" and v or nil end

local function skinned() return HSQ.Skin and HSQ.Skin:Enabled() and true or false end

-- Height of a wrapped text: the game's measure, or an estimate when it gives none.
local function textHeight(fs, text, width, line)
  local h = fs.GetStringHeight and num(fs:GetStringHeight())
  if h and h > 0 then return h end
  local perLine = math.max(10, math.floor(width / 6.5))
  return math.max(1, math.ceil(Util.Chars(text or "") / perLine)) * (line or 15)
end

---------------------------------------------------------------------------
-- Pools: every piece of the page is made once and used again on each redraw
---------------------------------------------------------------------------
local function take(self, kind, make)
  local p = self.pools[kind]
  if not p then
    p = { items = {}, used = 0 }
    self.pools[kind] = p
  end
  p.used = p.used + 1
  local item = p.items[p.used]
  if not item then
    item = make(self.content)
    p.items[p.used] = item
  end
  item:ClearAllPoints()
  item:Show()
  return item
end

local function resetPools(self)
  for _, p in pairs(self.pools) do
    for i = 1, #p.items do p.items[i]:Hide() end
    p.used = 0
  end
end

-- A line of text on the page. font: the game's font name (the page turns it into ink).
local function text(self, font, justify, heading)
  local key = font .. (justify or "LEFT") .. (heading and "H" or "")
  local fs = take(self, key, function(parent) return W.Text(parent, "", font, justify, heading) end)
  fs:SetWordWrap(true)
  fs:SetTextColor(HSQ.Skin:Color(self.content, HSQ.Skin.INK_MAP[font] and HSQ.Skin.INK_MAP[font][4] or "text"))
  return fs
end

local function texture(self, layer)
  local key = "tex" .. (layer or "ARTWORK")
  local t = take(self, key, function(parent) return parent:CreateTexture(nil, layer or "ARTWORK") end)
  t:SetTexCoord(0, 1, 0, 1)
  return t
end

local function makeTile(parent)
  local t = CreateFrame("Frame", nil, parent)
  if skinned() then HSQ.Skin:Card(t) end
  t.value = W.Text(t, "", "GameFontNormalLarge", "CENTER")
  t.value:SetPoint("TOPLEFT", 4, -7)
  t.value:SetPoint("TOPRIGHT", -4, -7)
  t.value:SetWordWrap(false)
  t.label = W.Text(t, "", "GameFontDisableSmall", "CENTER")
  t.label:SetPoint("TOPLEFT", 4, -30)
  t.label:SetPoint("TOPRIGHT", -4, -30)
  t.label:SetJustifyV("TOP")
  t.label:SetWordWrap(true)
  if t.label.SetMaxLines then t.label:SetMaxLines(2) end
  return t
end

local function makeMark(parent)
  local m = CreateFrame("Frame", nil, parent)
  m.ring = m:CreateTexture(nil, "BORDER")
  m.ring:SetTexture(DISC)
  m.ring:SetSize(36, 36)
  m.ring:SetPoint("TOP", 0, 0)
  m.disc = m:CreateTexture(nil, "ARTWORK")
  m.disc:SetTexture(DISC)
  m.disc:SetSize(31, 31)
  m.disc:SetPoint("CENTER", m.ring, "CENTER", 0, 0)
  m.level = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  m.level:SetPoint("CENTER", m.ring, "CENTER", 0, 0)
  m.day = W.Text(m, "", "GameFontNormalSmall", "CENTER")
  m.day:SetPoint("TOPLEFT", 2, -40)
  m.day:SetPoint("TOPRIGHT", -2, -40)
  m.day:SetWordWrap(false)
  m.zone = W.Text(m, "", "GameFontHighlightSmall", "CENTER")
  m.zone:SetPoint("TOPLEFT", 2, -53)
  m.zone:SetPoint("TOPRIGHT", -2, -53)
  m.zone:SetWordWrap(false)
  m.played = W.Text(m, "", "GameFontDisableSmall", "CENTER")
  m.played:SetPoint("TOPLEFT", 2, -66)
  m.played:SetPoint("TOPRIGHT", -2, -66)
  m.played:SetJustifyV("TOP")
  m.played:SetWordWrap(true)
  if m.played.SetMaxLines then m.played:SetMaxLines(2) end
  return m
end

local function makeCompanion(parent)
  local r = CreateFrame("Frame", nil, parent)
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetAllPoints()
  r.line = r:CreateTexture(nil, "BORDER")
  r.line:SetHeight(1)
  r.line:SetPoint("BOTTOMLEFT"); r.line:SetPoint("BOTTOMRIGHT")
  r.rank = W.Text(r, "", "GameFontNormal", "CENTER")
  r.rank:SetPoint("LEFT", 4, 0)
  r.rank:SetWidth(18)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(26, 26)
  r.icon:SetPoint("LEFT", 30, 0)
  r.name = W.Text(r, "", "GameFontHighlight")
  r.name:SetPoint("LEFT", r.icon, "RIGHT", 10, 0)
  r.name:SetWidth(150)
  r.name:SetWordWrap(false)
  r.right = W.Text(r, "", "GameFontNormal", "RIGHT")
  r.right:SetPoint("RIGHT", -6, 0)
  r.right:SetWordWrap(false)
  r.detail = W.Text(r, "", "GameFontHighlightSmall")
  r.detail:SetPoint("LEFT", r.name, "RIGHT", 8, 0)
  r.detail:SetPoint("RIGHT", r.right, "LEFT", -8, 0)
  r.detail:SetWordWrap(false)
  return r
end

---------------------------------------------------------------------------
-- The parts of the page. Each puts its pieces at `y` (pixels below the top of
-- the page) and gives back the y below itself.
---------------------------------------------------------------------------
-- A row (or more) of tiles, `perRow` across.
local function tiles(self, list, y, width, perRow, big)
  if #list == 0 then return y end
  -- (fewer tiles than a row holds fill the row; a short last row keeps the width of the rows above)
  local n = math.min(perRow, #list)
  local tw = math.floor((width - GAP * (n - 1)) / n)
  local th = big and BIG_H or TILE_H
  for i, item in ipairs(list) do
    local col, row = (i - 1) % n, math.floor((i - 1) / n)
    local t = take(self, "tile", makeTile)
    t:SetSize(tw, th)
    t:SetPoint("TOPLEFT", self.content, "TOPLEFT", col * (tw + GAP), -(y + row * (th + GAP)))
    t.value:SetText(item.value or "")
    t.value:SetTextColor(HSQ.Skin:Color(t, big and "accent" or "heading"))
    W.FitText(t.value, tw - 10, 10)
    t.label:SetText(item.label or "")
    t.label:SetTextColor(HSQ.Skin:Color(t, "muted"))
    self.counts.tiles = self.counts.tiles + 1
  end
  local rows = math.ceil(#list / n)
  return y + rows * th + (rows - 1) * GAP
end

-- A section's heading: its name, a word on the right, a line under both.
local function heading(self, title, right, y, width)
  y = y + 16
  local fs = text(self, "GameFontNormalLarge", "LEFT", true)
  fs:SetWordWrap(false)
  fs:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
  fs:SetWidth(math.floor(width * 0.56))
  fs:SetText(title)
  if right and right ~= "" then
    local r = text(self, "GameFontDisableSmall", "RIGHT")
    r:SetWordWrap(false)
    r:SetPoint("TOPRIGHT", self.content, "TOPLEFT", width, -(y + 6))
    r:SetWidth(math.floor(width * 0.42))
    r:SetText(right)
  end
  local line = texture(self, "BORDER")
  line:SetColorTexture(HSQ.Skin:Role("rule"))
  line:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -(y + 23))
  line:SetSize(width, 1)
  self.counts.sections = self.counts.sections + 1
  return y + 28
end

-- A sentence across the page.
local function words(self, sentence, y, width, font)
  if not sentence or sentence == "" then return y end
  local fs = text(self, font or "GameFontHighlight")
  fs:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
  fs:SetWidth(width)
  fs:SetText(sentence)
  return y + textHeight(fs, sentence, width, font and 13 or 15) + 8
end

-- The stops of the road: a disc for every tenth level, joined by a line.
local function marks(self, road, y, width)
  local list = road.marks
  local n = #list
  if n == 0 then return y end
  local cw = width / n
  local line = texture(self, "BACKGROUND")
  line:SetColorTexture(HSQ.Skin:Role("rule"))
  line:SetPoint("TOPLEFT", self.content, "TOPLEFT", cw / 2, -(y + 17))
  line:SetSize(math.max(1, cw * (n - 1)), 2)
  for i, mark in ipairs(list) do
    local m = take(self, "mark", makeMark)
    m:SetSize(cw, MARK_H)
    m:SetPoint("TOPLEFT", self.content, "TOPLEFT", (i - 1) * cw, -y)
    m.ring:SetVertexColor(HSQ.Skin:Role("goldLine", 1))
    local seen = mark.state == "seen"
    if seen and mark.top then
      -- the top level: a crimson disc with a gold number
      local r, g, b = HSQ.Skin:Color(self.content, "accent")
      m.disc:SetVertexColor(r, g, b, 1)
      m.level:SetTextColor(HSQ.Skin:Role("bannerTitle"))
    elseif seen then
      m.disc:SetVertexColor(HSQ.Skin:Role("paper", 1))
      m.level:SetTextColor(HSQ.Skin:Color(self.content, "heading"))
    else
      m.disc:SetVertexColor(HSQ.Skin:Role("band", 1))
      m.level:SetTextColor(HSQ.Skin:Color(self.content, "muted"))
    end
    m.level:SetText(tostring(mark.level))
    m.day:SetText(mark.day or "")
    m.day:SetTextColor(HSQ.Skin:Color(m, seen and "text" or "muted"))
    m.zone:SetText(mark.zone or "")
    m.played:SetText(mark.played or "")
    W.FitText(m.day, cw - 4, 9)
    W.FitText(m.zone, cw - 4, 9)
  end
  return y + MARK_H
end

-- Which bar of the chart the mouse is over (for its tooltip).
local function barUnderMouse(chart)
  local view = chart.road
  if not view or not chart.step then return nil end
  local x = GetCursorPosition()
  local scale = chart:GetEffectiveScale()
  local left = chart:GetLeft()
  if type(x) ~= "number" or type(scale) ~= "number" or scale <= 0 or type(left) ~= "number" then return nil end
  local n = math.floor((x / scale - left) / chart.step) + 1
  if n < 1 or n > view.count then return nil end
  return n
end

local function chartTip(chart)
  local n = barUnderMouse(chart)
  if n == chart.tipFor then return end
  chart.tipFor = n
  if not n then GameTooltip:Hide() return end
  local d = chart.road.bars[n]
  GameTooltip:SetOwner(chart, "ANCHOR_CURSOR")
  GameTooltip:SetText(string.format(L["Level %d"], n), 1, 0.82, 0)
  GameTooltip:AddLine(d and HSQ.Journey.Span(d) or L["not recorded"], 1, 1, 1)
  GameTooltip:Show()
end

local function makeChart(parent)
  local c = CreateFrame("Frame", nil, parent)
  c.bars = {}
  c.base = c:CreateTexture(nil, "ARTWORK")
  c.base:SetHeight(1)
  c.base:SetPoint("BOTTOMLEFT"); c.base:SetPoint("BOTTOMRIGHT")
  c:EnableMouse(true)
  c:SetScript("OnEnter", function(self) self.over = true; self.tipFor = false end)
  c:SetScript("OnLeave", function(self) self.over = false; self.tipFor = nil; GameTooltip:Hide() end)
  c:SetScript("OnUpdate", function(self) if self.over then chartTip(self) end end)
  return c
end

-- A bar for every level: the time spent on it. The longest is red, the
-- shortest green, a level nobody saw is a faint full bar.
local function chart(self, road, y, width)
  local c = take(self, "chart", makeChart)
  c:SetSize(width, CHART_H)
  c:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -(y + 8))
  c.base:SetColorTexture(HSQ.Skin:Role("rule"))
  c.road = road
  local n = road.count
  local step = (width + BAR_GAP) / n
  c.step = step
  local bw = math.max(1, step - BAR_GAP)
  local most = 0
  for i = 1, n do
    local d = road.bars[i]
    if d and d > most then most = d end
  end
  for i = 1, n do
    local bar = c.bars[i]
    if not bar then
      bar = c:CreateTexture(nil, "BORDER")
      c.bars[i] = bar
    end
    local d = road.bars[i]
    local tall
    if d then
      tall = math.max(2, math.floor(d / math.max(1, most) * (CHART_H - 2) + 0.5))
      if i == road.longest then bar:SetColorTexture(HSQ.Skin:Role("bad"))
      elseif i == road.shortest then bar:SetColorTexture(HSQ.Skin:Role("good", 1))
      else bar:SetColorTexture(HSQ.Skin:Role("fill")) end
    else
      tall = CHART_H - 2
      bar:SetColorTexture(HSQ.Skin:Role("track"))
    end
    bar:ClearAllPoints()
    bar:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", (i - 1) * step, 1)
    bar:SetSize(bw, tall)
    bar:Show()
  end
  for i = n + 1, #c.bars do c.bars[i]:Hide() end
  self.counts.bars = n
  y = y + 8 + CHART_H + 2
  -- the levels under the bars: the first, every tenth, the last
  local at = { 1 }
  for lv = 10, n - 1, 10 do at[#at + 1] = lv end
  if at[#at] ~= n then at[#at + 1] = n end
  for i, lv in ipairs(at) do
    local fs = text(self, "GameFontDisableSmall", i == 1 and "LEFT" or (i == #at and "RIGHT" or "CENTER"))
    fs:SetWordWrap(false)
    fs:SetWidth(70)
    local x = (lv - 1) * step + bw / 2
    if i == 1 then fs:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
    elseif i == #at then fs:SetPoint("TOPRIGHT", self.content, "TOPLEFT", width, -y)
    else fs:SetPoint("TOP", self.content, "TOPLEFT", x, -y) end
    fs:SetText(i == 1 and string.format(L["Level %d"], lv) or tostring(lv))
  end
  return y + 14
end

-- "What killed you": a bar for every cause, in two columns.
local function causes(self, fight, y, width, mine)
  local list = fight.causes
  if #list == 0 then return y end
  local head = text(self, "GameFontNormalSmall")
  head:SetWordWrap(false)
  head:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -(y + 4))
  head:SetWidth(width)
  head:SetText(mine and L["What killed you"] or L["Deaths by cause"])
  y = y + 22
  local colW = math.floor((width - 14) / 2)
  local labelW, numberW = 112, 44
  local room = math.max(10, colW - labelW - numberW - 12)
  local left = math.ceil(#list / 2)
  for i, c in ipairs(list) do
    local col = i <= left and 0 or 1
    local row = col == 0 and (i - 1) or (i - left - 1)
    local x, top = col * (colW + 14), y + row * CAUSE_H
    local label = text(self, "GameFontHighlightSmall")
    label:SetWordWrap(false)
    label:SetPoint("TOPLEFT", self.content, "TOPLEFT", x, -(top + 3))
    label:SetWidth(labelW)
    label:SetText(c.label)
    local bar = texture(self, "ARTWORK")
    bar:SetColorTexture(HSQ.Skin:Role(c.rest and "fill" or "bad"))
    local bw = math.max(3, math.floor(c.n / math.max(1, fight.most) * room + 0.5))
    bar:SetPoint("TOPLEFT", self.content, "TOPLEFT", x + labelW + 6, -(top + 5))
    bar:SetSize(bw, 9)
    local n = text(self, "GameFontNormalSmall")
    n:SetWordWrap(false)
    n:SetPoint("TOPLEFT", self.content, "TOPLEFT", x + labelW + 6 + bw + 6, -(top + 3))
    n:SetWidth(numberW)
    n:SetText(HSQ.Journey.Num(c.n))
    self.counts.causes = self.counts.causes + 1
  end
  return y + left * CAUSE_H + 4
end

-- The companions: rank, class, name, what we did together, the time together.
local function companions(self, friends, y, width)
  for i, c in ipairs(friends.comp) do
    local r = take(self, "companion", makeCompanion)
    r:SetSize(width, COMP_H)
    r:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
    r.bg:SetColorTexture(HSQ.Skin:Role("zebra"))
    r.bg:SetShown(i % 2 == 1 and not W.Hall())
    r.line:SetColorTexture(HSQ.Skin:Role("rule", 0.25))
    r.rank:SetText(tostring(c.rank))
    r.rank:SetTextColor(HSQ.Skin:Color(r, "gold"))
    HSQ.MemberCard.ClassIcon(r.icon, c.class)
    W.RingIcon(r.icon)
    local wood = W.Person(r, c.class, { name = r.name, icon = r.icon, words = { r.detail, r.right } })
    r.name:SetText(HSQ.MemberCard.ClassColor(c.class) .. c.name .. "|r")
    r.detail:SetText(c.detail or "")
    r.right:SetText(c.right or "")
    if not wood then r.right:SetTextColor(HSQ.Skin:Color(r, "heading")) end
    y = y + COMP_H
    self.counts.companions = self.counts.companions + 1
  end
  return y
end

---------------------------------------------------------------------------
-- Layout: the whole page from the top
---------------------------------------------------------------------------
function Window:Layout()
  local f, view = self.frame, self.view
  if not f or not view or not self.scroll then return end
  local child = self.content
  local width = num(child:GetWidth())
  if not width or width < 100 then width = num(self.scroll:GetWidth()) end
  if not width or width < 100 then width = WIN_W - 80 end
  width = math.floor(width) - 4
  resetPools(self)
  self.counts = { tiles = 0, sections = 0, bars = 0, causes = 0, companions = 0 }
  local y = 10

  y = tiles(self, view.big4, y, width, 4, true)

  -- The road
  local road = view.road
  y = heading(self, L["The road"], road.right, y, width)
  y = words(self, road.words, y, width)
  y = marks(self, road, y, width)
  y = chart(self, road, y, width)
  y = words(self, road.caption, y + 2, width, "GameFontHighlightSmall")
  if road.joined then
    local top = y
    local note = text(self, "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", self.content, "TOPLEFT", 12, -(top + 6))
    note:SetWidth(width - 22)
    note:SetText(road.joined)
    local h = textHeight(note, road.joined, width - 22, 13) + 12
    local wash = texture(self, "BACKGROUND")
    wash:SetColorTexture(HSQ.Skin:Role("wash"))
    wash:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -top)
    wash:SetSize(width, h)
    local edge = texture(self, "BORDER")
    edge:SetColorTexture(HSQ.Skin:Role("goldLine"))
    edge:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -top)
    edge:SetSize(3, h)
    y = top + h + 4
  end

  -- Fighting and deaths
  local fight = view.fight
  if #fight.tiles > 0 or #fight.causes > 0 or fight.words then
    y = heading(self, L["Fighting and deaths"], nil, y, width)
    y = words(self, fight.words, y, width)
    y = tiles(self, fight.tiles, y, width, 4)
    y = causes(self, fight, y + 4, width, view.mine)
  end

  -- Adventuring and gold
  local adv = view.adventure
  if #adv.tiles > 0 or adv.words then
    y = heading(self, L["Adventuring and gold"], nil, y, width)
    y = words(self, adv.words, y, width)
    y = tiles(self, adv.tiles, y, width, 5)
  end

  -- Guild and friends (my own journey only)
  local friends = view.friends
  if friends then
    y = heading(self, L["Guild and friends"], L["your companions"], y, width)
    y = words(self, friends.words, y, width)
    if #friends.comp > 0 then
      y = companions(self, friends, y, width)
      y = words(self, friends.note, y + 6, width, "GameFontDisableSmall")
    else
      y = words(self, friends.empty, y, width, "GameFontDisableSmall")
    end
    y = tiles(self, friends.tiles, y + 2, width, 6)
  end

  child:SetHeight(y + 14)
  if self.scroll.UpdateBar then self.scroll:UpdateBar() end
end

---------------------------------------------------------------------------
-- The head: the painting, the class picture, the name, "Level 60"
---------------------------------------------------------------------------
local function fillHead(self)
  local f, view = self.frame, self.view
  local Skin = HSQ.Skin
  local art = Skin.HallBanner and Skin:HallBanner("journey") or nil
  f.banner:SetShown(art ~= nil)
  f.shade:SetShown(art ~= nil)
  if art then
    f.banner:SetArt(art, WIN_W - EDGE * 2 - 2, BANNER_H - 2)
  end
  -- the class picture in its ring
  local figure = Skin.ClassFigure and Skin:ClassFigure(view.class) or nil
  if figure then
    f.pic:SetTexture(figure)
    f.pic:SetTexCoord(0, 1, 0, 1)
  else
    HSQ.MemberCard.ClassIcon(f.pic, view.class)
  end
  self.figure = figure
  local c = _G.RAID_CLASS_COLORS and view.class and _G.RAID_CLASS_COLORS[view.class]
  f.name:SetText(view.name or "")
  if c then f.name:SetTextColor(c.r, c.g, c.b) else f.name:SetTextColor(Skin:Role("bannerTitle")) end
  f.sub:SetText(view.sub or "")
  f.sub2:SetText(view.sub2 or "")
  f.small:SetText(view.small or "")
  f.big:SetText(view.big or "")
  W.FitText(f.name, WIN_W - 22 - 96 - 14 - 230, 14)
  f.foot:SetText(view.foot or "")
  -- sharing: my own journey only, and only when it may go out
  local J = HSQ.Journey
  f.share:SetShown(view.mine)
  if view.mine and J and J.CanShare then
    local ok, why = J:CanShare()
    f.share:SetEnabledWhy(ok, why)
  end
end

function Window:Refresh()
  if not (self.frame and self.view) then return end
  fillHead(self)
  self:Layout()
end

---------------------------------------------------------------------------
-- Sharing: asked first, with the exact line that goes to guild chat
---------------------------------------------------------------------------
function Window:AskShare()
  local J = HSQ.Journey
  if not J then return false end
  local ok, why = J:CanShare()
  if not ok then
    HSQ:Print(why)
    return false
  end
  local line = J:ShareLine()
  if not line then return false end
  self.shareLine = line -- (for the tests)
  local question = L["Share your journey with the guild?"] .. "\n\n" .. L["This line goes to guild chat:"] .. "\n" .. line
    .. "\n\n" .. L["Guildmates with Hearthsquare can also open your journey card. Your companions are not on it."]
  -- (the game reads this text as a pattern: a percent sign in it must be doubled)
  W.Confirm("HSQ_JOURNEY_SHARE", (question:gsub("%%", "%%%%")), function()
    local sent, err = J:Share()
    if sent then HSQ:Print(L["Your journey is shared with the guild."])
    else HSQ:Print(L["Couldn't do that: "] .. tostring(err)) end
    Window:Refresh()
  end)
  return true
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function build(self)
  local Skin = HSQ.Skin
  local f = CreateFrame("Frame", "HearthsquareJourney", UIParent, "BackdropTemplate")
  f:SetSize(WIN_W, WIN_H)
  f:SetPoint("CENTER")
  HSQ.Widgets.Stack(f)
  f:SetClampedToScreen(true)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  W.DialogBackdrop(f)
  table.insert(UISpecialFrames, "HearthsquareJourney")
  self.frame = f

  -- the painting, and a soft dark band along its bottom for the words on it
  f.banner = W.Picture(f)
  f.banner:SetPoint("TOPLEFT", EDGE, -EDGE)
  f.banner:SetSize(WIN_W - EDGE * 2, BANNER_H)
  local head = CreateFrame("Frame", nil, f)
  head:SetPoint("TOPLEFT", EDGE, -EDGE)
  head:SetSize(WIN_W - EDGE * 2, BODY_TOP - EDGE)
  if head.SetFrameLevel and f.banner.GetFrameLevel then
    local lv = f.banner:GetFrameLevel()
    if type(lv) == "number" then head:SetFrameLevel(lv + 3) end
  end
  f.head = head
  f.shade = head:CreateTexture(nil, "BACKGROUND")
  f.shade:SetPoint("TOPLEFT", head, "TOPLEFT", 1, -(BANNER_H * 0.42))
  f.shade:SetPoint("BOTTOMRIGHT", head, "TOPRIGHT", -1, -(BANNER_H - 1))
  f.shade:SetColorTexture(1, 1, 1, 1)
  local sr, sg, sb = Skin:Role("leather")
  if f.shade.SetGradient and _G.CreateColor then
    pcall(f.shade.SetGradient, f.shade, "VERTICAL", _G.CreateColor(sr, sg, sb, 0.92), _G.CreateColor(sr, sg, sb, 0))
  else
    f.shade:SetVertexColor(sr, sg, sb, 0.5)
  end

  local close = HSQ.Skin:CloseButton(head)
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
  close:SetScript("OnClick", function() Window:Hide() end)

  -- the class picture: a gold ring, a pale disc, the figure cut round
  local ring = CreateFrame("Frame", nil, head)
  ring:SetSize(96, 96)
  ring:SetPoint("TOPLEFT", f, "TOPLEFT", 22, -112)
  local gold = ring:CreateTexture(nil, "BACKGROUND")
  gold:SetAllPoints()
  gold:SetTexture(DISC)
  gold:SetVertexColor(Skin:Role("trimLine", 1))
  local back = ring:CreateTexture(nil, "BORDER")
  back:SetPoint("CENTER")
  back:SetSize(90, 90)
  back:SetTexture(DISC)
  back:SetVertexColor(Skin:Role("paper", 1))
  f.pic = ring:CreateTexture(nil, "ARTWORK")
  f.pic:SetPoint("CENTER")
  f.pic:SetSize(88, 88)
  if ring.CreateMaskTexture then
    local round = ring:CreateMaskTexture()
    round:SetAllPoints(f.pic)
    round:SetTexture(DISC, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    f.pic:AddMaskTexture(round)
  end
  f.ring = ring

  -- name and the lines under it (light text: they stand on the painting)
  local title = Skin.TitleFont and Skin:TitleFont()
  f.name = head:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
  f.name:SetPoint("TOPLEFT", ring, "TOPRIGHT", 14, -8)
  f.name:SetJustifyH("LEFT")
  if type(title) == "string" and skinned() then f.name:SetFont(title, 24, "") end
  f.name:SetShadowOffset(1, -2)
  f.sub = head:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.sub:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -4)
  f.sub:SetTextColor(Skin:Role("chromeText"))
  f.sub2 = head:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.sub2:SetPoint("TOPLEFT", f.sub, "BOTTOMLEFT", 0, -3)
  f.sub2:SetTextColor(Skin:Role("chromeText"))
  -- on the right: "Your journey to" and "Level 60"
  f.big = head:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
  f.big:SetPoint("BOTTOMRIGHT", head, "TOPRIGHT", -16, -(BANNER_H - 4))
  f.big:SetJustifyH("RIGHT")
  if type(title) == "string" and skinned() then f.big:SetFont(title, 38, "") end
  f.big:SetTextColor(Skin:Role("bannerTitle"))
  f.big:SetShadowOffset(1, -2)
  f.small = head:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.small:SetPoint("BOTTOMRIGHT", f.big, "TOPRIGHT", -2, 2)
  f.small:SetJustifyH("RIGHT")
  f.small:SetTextColor(Skin:Role("chromeText"))

  -- the page
  local page = CreateFrame("Frame", nil, f)
  page:SetPoint("TOPLEFT", 14, -BODY_TOP)
  page:SetPoint("BOTTOMRIGHT", -14, FOOT_H)
  if skinned() then Skin:Page(page) end
  f.page = page
  self.scroll = W.Scroll(page)
  self.scroll:SetPoint("TOPLEFT", 16, -4)
  self.scroll:SetPoint("BOTTOMRIGHT", -24, 6)
  self.content = self.scroll.child
  self.pools = {}

  -- the foot
  f.foot = W.Text(f, "", "GameFontDisableSmall")
  f.foot:SetPoint("BOTTOMLEFT", 20, 21)
  f.close = W.Button(f, L["Close"], 90, function() Window:Hide() end, "stone")
  f.close:SetPoint("BOTTOMRIGHT", -16, 14)
  f.share = W.Button(f, L["Share with the guild"], 170, function() Window:AskShare() end, "crimson")
  f.share:SetPoint("RIGHT", f.close, "LEFT", -10, 0)
  W.WidenToWords(f.share)
  f.foot:SetPoint("RIGHT", f.share, "LEFT", -12, 0)
  f.foot:SetWordWrap(false)

  f:SetScript("OnHide", function() Window.open = false end)
  self.scroll:HookScript("OnSizeChanged", function() Window:Layout() end)
  return f
end

-- Show a journey. view: Journey:View(card). fanfare: it opened by itself at
-- the top level: one chime, by the rule of every notice sound (never in a
-- fight, not twice within a few seconds, silent when notice sounds are off).
function Window:Show(view, fanfare)
  if type(view) ~= "table" then return nil end
  local f = self.frame or build(self)
  self.view = view
  self.open = true
  fillHead(self)
  self:Layout()
  f:Show()
  if f.Raise then f:Raise() end
  self:Layout()
  if self.scroll.SetVerticalScroll then self.scroll:SetVerticalScroll(0) end
  self.fanfare = false
  if fanfare and HSQ.Notify and HSQ.Notify.Sound then
    local kit = type(_G.SOUNDKIT) == "table" and _G.SOUNDKIT[CHIME[1]] or CHIME[2]
    self.fanfare = HSQ.Notify:Sound(kit) and true or false
  end
  return f
end

function Window:Hide()
  self.open = false
  if self.frame then self.frame:Hide() end
end

-- My numbers changed while my own journey is open: draw it again.
function Window:OnEnable()
  HSQ:On("JOURNEY_CHANGED", function()
    if not (Window.open and Window.view and Window.view.mine and Window.frame) then return end
    if Window.view.card and Window.view.card.test then return end
    local J = HSQ.Journey
    local card = J and J:Card()
    local view = card and J:View(card)
    if view then
      Window.view = view
      Window:Refresh()
    end
  end)
end
