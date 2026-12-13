-- Player statistics on screen (docs/JOURNEY-PLAN.md, part 2; the design is
-- docs/statistics-mockup.html). World/PlayerStats.lua says what is in the
-- list; this file only draws:
--   StatsView.List(parent, opts)   the list: groups with a tick box each, striped
--                                  rows, a pin at the end of each of my rows
--   StatsView.Tiles(parent)        the pinned numbers as tiles (the Profile tab)
--   StatsView.HallTab(f)           "My statistics" in the Hall of Legends
local _, HSQ = ...
local StatsView = {}
HSQ.StatsView = StatsView
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

local ROW_H = 20
local HEAD_H = 28        -- a group's heading with its rule
local PIN_W = 22         -- room for the pin at the end of a row
local PLACE_W = 76       -- the place in the guild ("#6 of 58"), or a row's second word
local TILE_H = 52
local TILE_GAP = 8
local TILE_TEXT_X = 38
local WIDE = 860         -- the Hall of Legends shows two columns from this width on

local function num(v) return type(v) == "number" and v or nil end

local function icon(name)
  return HSQ.Skin and HSQ.Skin:IconPath(name) or "Interface\\Icons\\INV_Misc_Note_01"
end

local function ink(fs, parent, role)
  if HSQ.Skin and fs.SetTextColor then fs:SetTextColor(HSQ.Skin:Color(parent, role)) end
end

-- Height of a wrapped text: the game's measure, or an estimate when it gives none.
local function textHeight(fs, text, width)
  local h = fs.GetStringHeight and num(fs:GetStringHeight())
  if h and h > 0 then return h end
  local perLine = math.max(10, math.floor(width / 6.5))
  return math.max(1, math.ceil(Util.Chars(text or "") / perLine)) * 14
end

local function tip(frame, title, body)
  GameTooltip:SetOwner(frame, "ANCHOR_RIGHT")
  GameTooltip:SetText(title, 1, 0.82, 0)
  if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
  GameTooltip:Show()
end

-- Pin or unpin one of my numbers; a fifth pin is refused with a line in chat.
local function togglePin(key)
  local P = HSQ.PlayerStats
  if not P then return end
  local res, why = P:TogglePin(key)
  if PlaySound then pcall(PlaySound, res == "off" and 857 or 856) end
  if not res and why == "full" then
    HSQ:Print(L["Four numbers are pinned already. Take one pin away first."])
  end
end

---------------------------------------------------------------------------
-- Pools: every piece of the list is made once and used again on each redraw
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
    item = make(self.content, self)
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

local function makeNote(parent)
  local fs = W.Text(parent, "", "GameFontDisableSmall")
  fs:SetWordWrap(true)
  fs:SetJustifyV("TOP")
  return fs
end

-- A group's heading: its name, the tick box of my own list at the right, a rule under both.
local function makeHead(parent)
  local h = CreateFrame("Frame", nil, parent)
  h:SetHeight(HEAD_H)
  h.title = W.Text(h, "", "GameFontNormal")
  h.title:SetPoint("LEFT", 4, 1)
  h.title:SetWordWrap(false)
  ink(h.title, h, "heading")
  h.rule = W.Divider(h)
  h.rule:SetPoint("BOTTOMLEFT", 0, 3)
  h.rule:SetPoint("BOTTOMRIGHT", 0, 3)
  -- (the roster's tick box: "Group alts under mains")
  local cb = CreateFrame("CheckButton", nil, h, "UICheckButtonTemplate")
  cb:SetSize(22, 22)
  cb:SetPoint("RIGHT", -1, 1)
  cb.label = W.Text(cb, "", "GameFontHighlightSmall", "RIGHT")
  cb.label:SetPoint("RIGHT", cb, "LEFT", -2, 1)
  cb:SetScript("OnClick", function(self)
    local on = self:GetChecked() and true or false
    if PlaySound then pcall(PlaySound, on and 856 or 857) end
    if HSQ.PlayerStats and h.group then HSQ.PlayerStats:SetShown(h.group, on) end
  end)
  cb:SetScript("OnEnter", function(self)
    tip(self, L["Show this group to guildmates"],
      L["Ticked: guildmates see these numbers on your Statistics tab. Not ticked: only you see them there."])
  end)
  cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
  h.check = cb
  h.title:SetPoint("RIGHT", cb.label, "LEFT", -8, 0)
  return h
end

local function makeRow(parent)
  local r = CreateFrame("Frame", nil, parent)
  r:SetHeight(ROW_H)
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetAllPoints()
  r.value = W.Text(r, "", "GameFontHighlight", "RIGHT")
  r.value:SetWordWrap(false)
  r.label = W.Text(r, "", "GameFontHighlight")
  r.label:SetPoint("LEFT", 6, 0)
  r.label:SetPoint("RIGHT", r.value, "LEFT", -8, 0)
  r.label:SetWordWrap(false)
  r.place = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
  r.place:SetWidth(PLACE_W)
  r.place:SetWordWrap(false)
  local pin = CreateFrame("Button", nil, r)
  pin:SetSize(16, 16)
  pin:SetPoint("RIGHT", -3, 0)
  pin.icon = pin:CreateTexture(nil, "ARTWORK")
  pin.icon:SetAllPoints()
  pin.icon:SetTexture(icon("pushpin"))
  pin:SetScript("OnClick", function() if r.key then togglePin(r.key) end end)
  pin:SetScript("OnEnter", function(self)
    if r.pinned then tip(self, L["Take this pin away"])
    else tip(self, L["Pin this number"], L["It is shown as a tile on your Profile tab. Up to four numbers can be pinned."]) end
  end)
  pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r.pin = pin
  return r
end

local function makeButton(parent)
  return W.Button(parent, "", 140, nil, "stone")
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
local function note(self, text, y, width, role)
  local fs = take(self, "note", makeNote)
  fs:SetWidth(width - 8)
  fs:SetText(text)
  ink(fs, self.content, role or "muted")
  fs:SetPoint("TOPLEFT", self.content, "TOPLEFT", 4, -y)
  return y + textHeight(fs, text, width - 8) + 8
end

local function rowsOf(self, rows, y, width, pins)
  for i, row in ipairs(rows) do
    local r = take(self, "row", makeRow)
    r:SetWidth(width)
    r:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
    r.bg:SetColorTexture(HSQ.Skin:Role("zebra"))
    r.bg:SetShown(i % 2 == 1)
    r.key, r.pinned = row.key, row.pinned and true or false
    local right = pins and PIN_W or 4
    r.place:ClearAllPoints()
    r.place:SetPoint("RIGHT", r, "RIGHT", -right, 0)
    r.value:ClearAllPoints()
    r.value:SetPoint("RIGHT", r, "RIGHT", -(right + PLACE_W + 6), 0)
    r.label:SetText(row.label or "")
    r.value:SetText(row.text or "")
    r.place:SetText(row.place or row.extra or "")
    -- a first place stands out
    ink(r.place, r, row.first and "accent" or "muted")
    r.pin:SetShown(pins and true or false)
    if pins then
      r.pin.icon:SetAlpha(r.pinned and 1 or 0.3)
      if r.pin.icon.SetDesaturated then r.pin.icon:SetDesaturated(not r.pinned) end
    end
    y = y + ROW_H
    self.counts.rows = self.counts.rows + 1
  end
  return y
end

local function draw(self)
  local view = self.view
  local w = num(self.scroll:GetWidth())
  if not view or not w or w < 60 then return end
  local opts = self.opts
  local width = math.floor(w) - 2
  resetPools(self)
  self.counts = { rows = 0, groups = 0, boxes = 0 }
  local y = 4
  if view.off then
    y = note(self, view.notice or L["These statistics are private."], y, width, "text")
  else
    if view.mine and opts.hint then
      y = note(self, string.format(L["Tick a group to show it to guildmates. Pin up to four numbers for your Profile tab (%d of %d pinned)."],
        view.pinned or 0, view.max or 4), y, width)
      if view.unshared then
        y = note(self, L["Guildmates see none of this now: \"Share my statistics and titles\" is switched off."], y, width, "accent")
      end
    end
    local want
    if opts.groups then
      want = {}
      for _, key in ipairs(opts.groups) do want[key] = true end
    end
    for _, group in ipairs(view.groups) do
      if not want or want[group.key] then
        local h = take(self, "head", makeHead)
        h:SetWidth(width)
        h:SetPoint("TOPLEFT", self.content, "TOPLEFT", 0, -y)
        h.group = group.key
        h.title:SetText(group.label)
        h.check:SetShown(view.mine)
        if view.mine then
          h.check:SetChecked(group.shown and true or false)
          h.check.label:SetText(group.shown and L["Guildmates see this"] or L["Only you see this"])
          local lw = num(h.check.label:GetStringWidth())
          h.check:SetHitRectInsets(-((lw or 120) + 4), 0, 0, 0)
          self.counts.boxes = self.counts.boxes + 1
        end
        y = y + HEAD_H
        y = rowsOf(self, group.rows, y, width, view.mine)
        self.counts.groups = self.counts.groups + 1
        if view.mine and group.key == "road" and opts.journey then
          local b = take(self, "button", makeButton)
          b:SetText(L["Open my journey"])
          b:SetScript("OnClick", function() if HSQ.Journey and HSQ.Journey.Show then HSQ.Journey:Show() end end)
          b:SetPoint("TOPLEFT", self.content, "TOPLEFT", 4, -(y + 6))
          y = y + 34
        end
        y = y + 8
      end
    end
    if view.mine and opts.private and view.private then
      local fs = take(self, "note", makeNote)
      fs:SetWidth(width - 8)
      fs:SetText(L["Only you see these"])
      ink(fs, self.content, "muted")
      fs:SetPoint("TOPLEFT", self.content, "TOPLEFT", 4, -(y + 2))
      y = y + 20
      y = rowsOf(self, view.private, y, width, false) + 8
    end
    if view.empty and not opts.groups then
      y = note(self, view.mine and L["No numbers yet. They fill in as you play."]
        or L["No statistics are known for this character yet."], y, width, "text")
    end
    if not view.mine and not opts.groups then
      if #view.hidden > 0 then
        y = note(self, string.format(L["%s keeps to themselves: %s."], view.name, table.concat(view.hidden, ", ")), y, width)
      end
      if not view.empty then y = note(self, L["Numbers as the guild last heard them."], y, width) end
    elseif view.mine and opts.foot then
      y = note(self, L["Unticking a group hides it on your page. The Hall of Legends still counts your numbers for its boards and titles while \"Share my statistics and titles\" is on."],
        y + 2, width)
    end
  end
  self.content:SetHeight(y + 10)
  if self.scroll.UpdateBar then self.scroll:UpdateBar() end
end

-- opts: hint (the line on top of my list), private ("Only you see these"),
-- foot (the note under my list), journey (the button under the road),
-- groups (only these groups; nil = all of them, with the lines about a guildmate).
function StatsView.List(parent, opts)
  local list = CreateFrame("Frame", nil, parent)
  list.opts = opts or {}
  list.pools = {}
  list.counts = { rows = 0, groups = 0, boxes = 0 }
  local scroll = W.Scroll(list)
  scroll:SetPoint("TOPLEFT", 2, -2)
  scroll:SetPoint("BOTTOMRIGHT", -24, 2)
  list.scroll, list.content = scroll, scroll.child
  function list:SetView(view)
    self.view = view
    draw(self)
  end
  function list:SetGroups(groups)
    self.opts.groups = groups
  end
  function list:Redraw() draw(self) end
  list:SetScript("OnSizeChanged", function(self) draw(self) end)
  return list
end

---------------------------------------------------------------------------
-- The pinned numbers as tiles (like the four at the top of the character page)
---------------------------------------------------------------------------
local function makeTile(parent)
  local t = W.StatTile(parent, icon("star"), "", 120)
  t.icon:SetSize(24, 24)
  t.icon:ClearAllPoints()
  t.icon:SetPoint("LEFT", 8, 0)
  t.place = W.Text(t, "", "GameFontNormalSmall")
  t.place:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", TILE_TEXT_X, 5)
  t.place:SetPoint("RIGHT", t, "RIGHT", -6, 0)
  t.place:SetWordWrap(false)
  -- the small pin in the corner says it is a pinned number
  t.mark = t:CreateTexture(nil, "OVERLAY")
  t.mark:SetSize(12, 12)
  t.mark:SetPoint("TOPRIGHT", -3, -3)
  t.mark:SetTexture(icon("pushpin"))
  t:SetScript("OnEnter", function(self)
    if not self.tipTitle then return end
    tip(self, self.tipTitle, self.tipBody)
  end)
  t:SetScript("OnLeave", function() GameTooltip:Hide() end)
  function t:Fill(row, own)
    local sub = own or row.place or row.extra
    self.icon:SetTexture(icon(row.icon or "star"))
    self:Set(row.short or row.text or "", row.tile or row.label)
    self.tipTitle = row.label
    self.tipBody = (row.text or "") .. ((row.place and ("  " .. row.place)) or (row.extra and ("  " .. row.extra)) or "")
    self.value:ClearAllPoints(); self.label:ClearAllPoints()
    if sub then -- three lines: value, name, place
      self.value:SetPoint("TOPLEFT", self, "TOPLEFT", TILE_TEXT_X, -4)
      self.label:SetPoint("TOPLEFT", self.value, "BOTTOMLEFT", 0, -1)
    else
      self.value:SetPoint("TOPLEFT", self, "TOPLEFT", TILE_TEXT_X, -10)
      self.label:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", TILE_TEXT_X, 10)
    end
    self.value:SetPoint("RIGHT", self, "RIGHT", -14, 0)
    self.label:SetPoint("RIGHT", self, "RIGHT", -6, 0)
    self.place:SetText(sub or "")
  end
  function t:Fit()
    local w = num(self:GetWidth())
    if not w then return end
    W.FitText(self.value, w - TILE_TEXT_X - 14, 10)
    W.FitText(self.label, w - TILE_TEXT_X - 6, 8)
    W.FitText(self.place, w - TILE_TEXT_X - 6, 8)
  end
  return t
end

-- A row of up to four tiles. SetPins(rows, mine) returns how many are shown;
-- Arrange(width[, perRow]) lays them out and returns the height used.
function StatsView.Tiles(parent)
  local box = CreateFrame("Frame", nil, parent)
  box:SetSize(10, TILE_H)
  box.tiles, box.count = {}, 0
  function box:SetPins(rows, mine)
    rows = rows or {}
    for i, row in ipairs(rows) do
      local t = self.tiles[i]
      if not t then
        t = makeTile(self)
        self.tiles[i] = t
      end
      -- (a number of a group I keep to myself: guildmates do not see its tile)
      t:Fill(row, mine and not row.shown and L["Only you see this"] or nil)
      t:Show()
    end
    for i = #rows + 1, #self.tiles do self.tiles[i]:Hide() end
    self.count = #rows
    return self.count
  end
  function box:Arrange(width, perRow)
    width = num(width)
    if not width or width < 40 then return 0 end
    perRow = perRow or 4
    local tw = math.floor((width - TILE_GAP * (perRow - 1)) / perRow)
    for i = 1, self.count do
      local t = self.tiles[i]
      local col, line = (i - 1) % perRow, math.floor((i - 1) / perRow)
      t:ClearAllPoints()
      t:SetSize(tw, TILE_H)
      t:SetPoint("TOPLEFT", self, "TOPLEFT", col * (tw + TILE_GAP), -line * (TILE_H + TILE_GAP))
      t:Fit()
    end
    local lines = math.ceil(self.count / perRow)
    local h = lines > 0 and (lines * TILE_H + (lines - 1) * TILE_GAP) or 0
    self:SetSize(width, math.max(1, h))
    return h
  end
  return box
end

---------------------------------------------------------------------------
-- Hall of Legends: "My statistics"
---------------------------------------------------------------------------
-- My own list in two columns (one when the window is narrow), and a card at
-- the side: what is on my Profile tab now, and who sees what.
function StatsView.HallTab(f)
  local left, right, side = W.Card(f, nil), W.Card(f, nil), W.Card(f, L["On your Profile tab"])
  local listA = StatsView.List(left.body, { hint = true, private = true, foot = true })
  listA:SetAllPoints()
  local listB = StatsView.List(right.body, { groups = { "fight", "guild" }, private = true })
  listB:SetAllPoints()
  local tiles = StatsView.Tiles(side.body)
  tiles:SetPoint("TOPLEFT", 4, -4)
  local free = W.Text(side.body, "", "GameFontDisableSmall")
  free:SetWordWrap(true)
  local who = W.Text(side.body, "", "GameFontHighlightSmall")
  who:SetWordWrap(true)
  who:SetSpacing(2)
  local page = W.Button(side.body, L["Open my page"], 120, function()
    local S = HSQ.modules and HSQ.modules.SocialPage
    if S and S.Show and HSQ.Members.me then S:Show(HSQ.Members.me) end
  end, "stone")
  local journey = W.Button(side.body, L["My journey"], 110, function()
    if HSQ.Journey and HSQ.Journey.Show then HSQ.Journey:Show() end
  end, "stone")
  page:SetPoint("BOTTOMLEFT", 4, 4)
  f.statsLists, f.statsTiles = { listA, listB }, tiles
  if HSQ.Help and HSQ.Help.Anchor then
    HSQ.Help:Anchor("heroes.stats.list", left)
    HSQ.Help:Anchor("heroes.stats.side", side)
  end

  local function layout()
    local w = num(f:GetWidth())
    if not w or w < 200 then return end
    local wide = w >= WIDE
    local sideW = wide and 270 or 214
    side:ClearAllPoints()
    side:SetPoint("TOPRIGHT")
    side:SetPoint("BOTTOMRIGHT")
    side:SetWidth(sideW)
    left:ClearAllPoints()
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMLEFT")
    right:SetShown(wide)
    if wide then
      local cw = math.floor((w - sideW - 20) / 2)
      left:SetWidth(cw)
      right:ClearAllPoints()
      right:SetPoint("TOPLEFT", left, "TOPRIGHT", 10, 0)
      right:SetPoint("BOTTOMRIGHT", side, "BOTTOMLEFT", -10, 0)
      listA:SetGroups({ "road", "adv" })
      listA.opts.private = false
    else
      left:SetWidth(w - sideW - 10)
      listA:SetGroups(nil)
      listA.opts.private = true
    end
    f.statsWide = wide
    -- the two buttons: side by side when there is room, else one above the other
    journey:ClearAllPoints()
    if wide then journey:SetPoint("LEFT", page, "RIGHT", 6, 0) else journey:SetPoint("BOTTOMLEFT", page, "TOPLEFT", 0, 6) end
    -- the side card: the tiles two in a row, then the free pins, who sees what
    local inner = sideW - 28
    local used = tiles:Arrange(inner, 2)
    tiles:SetShown(tiles.count > 0)
    free:ClearAllPoints()
    free:SetPoint("TOPLEFT", 6, -(used > 0 and (used + 12) or 6))
    free:SetWidth(inner - 4)
    who:ClearAllPoints()
    who:SetPoint("TOPLEFT", free, "BOTTOMLEFT", 0, -8)
    who:SetWidth(inner - 4)
  end

  function f.Refresh()
    local P = HSQ.PlayerStats
    if not P then return end
    local view = P:View()
    f.statsView = view
    tiles:SetPins(view.pins, true)
    local spare = (view.max or 4) - (view.pinned or 0)
    if (view.pinned or 0) == 0 then
      free:SetText(L["Nothing is pinned yet. Click the pin at the end of a row."])
    elseif spare > 0 then
      free:SetText(Util.Plural(spare, L["One more pin is free."], L["%d more pins are free."]))
    else
      free:SetText(L["All four pins are used."])
    end
    local shown, hidden = {}, {}
    for _, key in ipairs(P.GROUPS) do
      local label = L[P.GROUP_LABEL[key]]
      if P:Shows(key) then shown[#shown + 1] = label else hidden[#hidden + 1] = label end
    end
    local lines = {}
    if view.unshared then
      lines[#lines + 1] = L["Guildmates see none of this now: \"Share my statistics and titles\" is switched off."]
    elseif #shown > 0 then
      lines[#lines + 1] = string.format(L["Guildmates see: %s."], table.concat(shown, ", "))
    end
    if #hidden > 0 then lines[#lines + 1] = string.format(L["Only you see: %s."], table.concat(hidden, ", ")) end
    who:SetText(table.concat(lines, "\n\n"))
    layout()
    listA:SetView(view)
    listB:SetView(view)
  end
  f:SetScript("OnSizeChanged", function() if f.statsView then layout(); listA:Redraw(); listB:Redraw() end end)
  -- my choice or my numbers changed while the tab is open
  local redraw = Util.Throttle(function() if f:IsVisible() then f.Refresh() end end, 1)
  for _, ev in ipairs({ "PLAYERSTATS_CHANGED", "JOURNEY_CHANGED" }) do HSQ:On(ev, redraw) end
end
