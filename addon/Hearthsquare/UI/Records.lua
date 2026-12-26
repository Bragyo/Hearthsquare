-- Hall of Records: the roster (search, views, alts folded under their mains and
-- a member preview), the census (who the guild is, in tiles, meters and a chart,
-- with recruitment needs) and the roster history.
-- Every tab is built from the shared page parts: stat tiles on top, cards
-- below, and a layout() that runs again whenever the window is resized.
local _, HSQ = ...
local MainWindow, W, L, Theme, Util = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Theme, HSQ.Util
local MemberCard = HSQ.MemberCard

local GAP, TILE_H = 10, 52
local BAR = 24 -- room a scroll bar takes at the right of a scrolling area
local DAY = 86400
local MAX_LEVEL = 60
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"

---------------------------------------------------------------------------
-- Small helpers shared by the tabs
---------------------------------------------------------------------------
local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or (ICONS .. fallback)
end

-- Width and height of a tab, or nil while it has no size yet.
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

-- A list inside a card: leaves room below for the "N more (scroll)" note.
local function fill(list, parent, bottom)
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, bottom or 12)
end

-- Long "nothing here" notes wrap inside their list instead of running past the card.
local function fitEmpty(list, width)
  if not list.empty then return end
  if type(width) ~= "number" then width = list:GetWidth() end
  if type(width) ~= "number" then return end
  list.empty:SetWidth(math.max(40, width - 16))
  list.empty:SetWordWrap(true)
end

local function wrapped(parent, font)
  local fs = W.Text(parent, "", font or "GameFontHighlightSmall")
  fs:SetWordWrap(true)
  fs:SetJustifyH("LEFT")
  fs:SetJustifyV("TOP")
  fs:SetSpacing(3)
  return fs
end

-- A scrolling area whose scroll bar only shows while there is something to scroll.
local function quietScroll(parent)
  local scroll = W.Scroll(parent)
  scroll.scrollBarHideable = true -- the game's scroll frame shows the bar again when it's needed
  local bar = scroll.ScrollBar
  if type(bar) == "table" and bar.Hide then bar:Hide() end
  return scroll
end

-- Text color for a role ("text", "muted", "accent") on this frame's surface.
local function ink(parent, role)
  if HSQ.Skin then return HSQ.Skin:Color(parent, role) end
  return Theme:Color(role)
end

local function classRGB(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then return c.r, c.g, c.b end
end

-- Color a text in a member's class color, readable on parchment (the accent color when unknown).
local function tintClass(fs, parent, class)
  local r, g, b = classRGB(class)
  if r then
    if HSQ.Skin then r, g, b = HSQ.Skin:QualityColor(parent, r, g, b) end
  else
    r, g, b = ink(parent, "accent")
  end
  fs:SetTextColor(r, g, b)
end

-- A stat tile that shows more on hover: set tile.tipTitle and tile.tipBody.
local function tileTip(tile)
  tile:EnableMouse(true)
  tile:SetScript("OnEnter", function(self)
    if not self.tipTitle then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(self.tipTitle, 1, 0.82, 0, 1, true)
    if self.tipBody and self.tipBody ~= "" then GameTooltip:AddLine(self.tipBody, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return tile
end

-- A small check box with its words to the left of it (the kit's check box is
-- tied to a setting). onChange(true or false).
local function checkBox(parent, text, onChange)
  local cb = W.CheckBox(parent)
  cb:SetSize(24, 24)
  cb.label = W.Text(cb, text, "GameFontHighlightSmall", "RIGHT")
  cb.label:SetPoint("RIGHT", cb, "LEFT", -2, 1)
  -- the words can be clicked too
  local lw = cb.label:GetStringWidth()
  cb:SetHitRectInsets(-((type(lw) == "number" and lw or 140) + 4), 0, 0, 0)
  cb:SetScript("OnClick", function(self)
    local on = self:GetChecked() and true or false
    HSQ.PlaySound(on and 856 or 857)
    onChange(on)
  end)
  return cb
end

-- The "Members" tile: with alts grouped on the roster it counts players and
-- characters, otherwise the members as before.
local function membersTile(tile, total)
  local view = HSQ.DB.char.rosterView
  if view and view.group and HSQ.Alts and HSQ.Alts.Players then
    local players, characters = HSQ.Alts:Players()
    local both = players .. " / " .. characters
    tile:Set(both, L["Players / characters"])
  else
    tile:Set(total, L["Members"])
  end
end

-- The picture for a kind of roster event.
local KIND_ICON = {
  join = { "handshake", "INV_Misc_GroupNeedMore" }, leave = { "castlegate", "Ability_Rogue_Sprint" },
  promote = { "laurel", "Spell_ChargePositive" }, demote = { "shield", "Spell_ChargeNegative" },
  level = { "star", "Spell_Holy_SurgeOfLight" },
}
local function kindIcon(kind)
  local k = KIND_ICON[kind]
  if k then return icon(k[1], k[2]) end
  return icon("scroll", "INV_Misc_Note_01")
end

-- What happened, in words: "joined the guild", "was promoted: Veteran", "reached level 60".
local function eventText(e, rankNames)
  local fmt = L[HSQ.History.EVENT_TEXT[e.k] or e.k]
  if e.k == "level" then return string.format(fmt, e.to or 0) end
  local rank = (e.k == "promote" or e.k == "demote") and rankNames and rankNames[e.to]
  if rank and rank ~= "" then return fmt .. ": " .. rank end
  return fmt
end

-- Rich rows for roster events (newest first, as the history keeps them). The
-- same thing happening to the same member on the same day is told once:
-- "joined the guild (3 times)". filter: lower-case text to look for, or nil.
local function eventRows(events, filter, dateFormat)
  local rows, seen = {}, {}
  local M = HSQ.Members
  local rankNames = M:RankNames()
  for _, e in ipairs(events) do
    local name = tostring(e.n or "?")
    local text = tostring(eventText(e, rankNames) or "")
    if not filter or (name .. " " .. text):lower():find(filter, 1, true) then
      local key = (e.t and date("%Y-%m-%d", e.t) or "") .. "\n" .. tostring(e.k) .. "\n" .. name .. "\n" .. text
      local row = seen[key]
      if row then
        row.times = row.times + 1
        row.line = string.format(L["%s (%d times)"], row.text, row.times)
      else
        row = {
          times = 1, text = text, who = name, icon = kindIcon(e.k), title = name, line = text,
          right = e.t and date(dateFormat, e.t) or "",
          tooltip = { title = name .. " " .. text, body = e.t and W.When(e.t) or nil },
          onClick = function() MemberCard:Show(e.n) end,
        }
        local m = M:Get(name)
        local r, g, b = classRGB(m and m.class)
        if r then row.color, row.wood = { r, g, b }, m.class end
        seen[key] = row
        rows[#rows + 1] = row
      end
    end
  end
  return rows
end

---------------------------------------------------------------------------
-- The roster table. The kit's W.List has fixed column widths; this one looks
-- the same but its columns grow with the page (and a column marked optional
-- steps aside when the page is too narrow). Extras: a class icon and an indent
-- in the first column, a small mark for members who use Hearthsquare, and
-- headers you can click to sort.
--   columns = { { key, label, min, flex, align, sort, dim, optional, help } }
--   t:SetData(rows): row = { [key] = text, class, indent, mark, offline, selected }
--   t.onClick(row), t.onOpen(row) (double click), t.onSort(sortKey),
--   t.tip(row) -> title, body.  t:Layout(width), t:SetSort(sortKey), t.emptyText.
---------------------------------------------------------------------------
local PAD, COL_GAP = 4, 6
local FOLD_CLOSED, FOLD_OPEN = "Interface\\Buttons\\UI-PlusButton-Up", "Interface\\Buttons\\UI-MinusButton-Up"
local HEAD_INDENT, ALT_INDENT = 16, 32 -- with alts grouped: room for the plus, and the alts a step further in

local function rosterTable(parent, columns, markTexture, rowHeight)
  rowHeight = rowHeight or 20
  local skinned = HSQ.Skin and HSQ.Skin:Enabled()
  local headH = skinned and 22 or 18
  local t = CreateFrame("Frame", nil, parent)
  t.offset, t.data, t.rows, t.heads, t.cols, t.stamp = 0, {}, {}, {}, {}, 0
  local nameIn = W.Hall() and 3 or 0 -- (room for the ring round the class picture)

  local header = CreateFrame("Frame", nil, t)
  header:SetPoint("TOPLEFT")
  header:SetPoint("TOPRIGHT")
  header:SetHeight(headH)
  if skinned then
    local band = header:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    band:SetColorTexture(HSQ.Skin:Role("band"))
    local line = header:CreateTexture(nil, "BORDER")
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT")
    line:SetColorTexture(HSQ.Skin:Role("rule"))
    Util.Crisp(line)
  end
  for ci, c in ipairs(columns) do
    local b = CreateFrame("Button", nil, header)
    b:SetHeight(headH)
    b.text = W.Text(b, L[c.label], "GameFontNormalSmall", c.align)
    b.text:SetPoint("LEFT", 0, 0)
    b.text:SetPoint("RIGHT", 0, 0)
    b.text:SetWordWrap(false)
    if c.sort then
      -- a line under the heading the table is sorted by
      b.mark = b:CreateTexture(nil, "ARTWORK")
      b.mark:SetHeight(2)
      b.mark:SetPoint("BOTTOMLEFT", 0, 1); b.mark:SetPoint("BOTTOMRIGHT", 0, 1)
      b.mark:SetColorTexture(HSQ.Skin:Role("rule", 0.9))
      b.mark:Hide()
      local hl = b:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      hl:SetColorTexture(HSQ.Skin:Role("highlight"))
      b:SetScript("OnClick", function() if t.onSort then t.onSort(c.sort) end end)
    end
    if c.help then W.AttachHelp(b, L[c.label], L[c.help]) end
    t.heads[ci] = b
  end

  local footer = W.Text(t, "", "GameFontDisableSmall", "RIGHT")
  footer:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -4, 2)
  local empty = W.Text(t, "", "GameFontDisable", "CENTER")
  empty:SetPoint("TOP", header, "BOTTOM", 0, -36)
  t.footer = footer

  local function visible()
    local h = t:GetHeight()
    if type(h) ~= "number" then h = 200 end
    return math.max(1, math.floor((h - headH - 18) / rowHeight))
  end

  -- put a row's cells on the current columns (the first column is placed per member)
  local function lay(r)
    for ci in ipairs(columns) do
      local col, fs = t.cols[ci], r.cells[ci]
      if col then
        if ci > 1 then
          fs:ClearAllPoints()
          fs:SetPoint("LEFT", r, "LEFT", col.x, 0)
          fs:SetWidth(col.w)
        end
        fs:Show()
      else
        fs:Hide()
      end
    end
    r.stamp = t.stamp
  end

  local function row(i)
    local r = t.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, t)
    r:SetHeight(rowHeight)
    r:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -(i - 1) * rowHeight)
    r:SetPoint("RIGHT", t, "RIGHT", 0, 0)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(HSQ.Skin:Role("highlight"))
    W.Stripe(r, i)
    r.sel = r:CreateTexture(nil, "BORDER")
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(HSQ.Skin:Role("rowChosen"))
    r.sel:Hide()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(rowHeight - 4, rowHeight - 4)
    r.mark = r:CreateTexture(nil, "ARTWORK")
    r.mark:SetSize(12, 12)
    r.mark:SetTexture(markTexture)
    r.mark:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    -- the small plus or minus that unfolds a player's alts (rows with d.fold)
    r.fold = CreateFrame("Button", nil, r)
    r.fold:SetSize(14, 14)
    r.fold.tex = r.fold:CreateTexture(nil, "ARTWORK")
    r.fold.tex:SetAllPoints()
    r.fold:SetScript("OnClick", function()
      HSQ.PlaySound(856)
      if r.data and t.onFold then t.onFold(r.data) end
    end)
    r.fold:SetScript("OnEnter", function(self)
      if not (r.data and r.data.fold) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(r.data.fold == "open" and L["Hide the alts"] or L["Show the alts"], 1, 0.82, 0)
      GameTooltip:Show()
    end)
    r.fold:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.fold:Hide()
    r.cells = {}
    for ci, c in ipairs(columns) do
      local fs = W.Text(r, "", "GameFontHighlightSmall", c.align)
      fs:SetWordWrap(false)
      r.cells[ci] = fs
    end
    r.inkText, r.inkMuted = { ink(r, "text") }, { ink(r, "muted") }
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, button) W.RowClick(self, button, t.onClick) end)
    r:SetScript("OnDoubleClick", function(self, button)
      if button ~= "RightButton" and self.data and t.onOpen then t.onOpen(self.data) end
    end)
    r:SetScript("OnEnter", function(self)
      if W.MemberCard(self, self.data) then return end
      if not (self.data and t.tip) then return end
      local title, body = t.tip(self.data)
      if not title then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(title, 1, 0.82, 0)
      if body and body ~= "" then GameTooltip:AddLine(body, 1, 1, 1, true) end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide(); W.HideMemberCard() end)
    t.rows[i] = r
    return r
  end

  -- Share the width among the columns. quiet = don't repaint (Refresh is doing it).
  function t:Layout(width, quiet)
    if type(width) ~= "number" then width = self:GetWidth() end
    if type(width) ~= "number" or width < 10 then return end
    local shown = {}
    for ci in ipairs(columns) do shown[ci] = true end
    local extra, flex
    while true do
      local total, count = PAD * 2, 0
      flex = 0
      for ci, c in ipairs(columns) do
        if shown[ci] then total, count, flex = total + c.min, count + 1, flex + (c.flex or 0) end
      end
      total = total + COL_GAP * math.max(0, count - 1)
      extra = width - total
      if extra >= 0 then break end
      -- too narrow: leave out the least important optional column and try again
      local drop, rank
      for ci, c in ipairs(columns) do
        if shown[ci] and c.optional and (not rank or c.optional > rank) then drop, rank = ci, c.optional end
      end
      if not drop then extra = 0; break end
      shown[drop] = false
    end
    local x = PAD
    for ci, c in ipairs(columns) do
      local head = self.heads[ci]
      if shown[ci] then
        local cw = c.min + (flex > 0 and math.floor(extra * (c.flex or 0) / flex) or 0)
        self.cols[ci] = { x = x, w = cw }
        head:ClearAllPoints()
        head:SetPoint("LEFT", header, "LEFT", x, 0)
        head:SetWidth(cw)
        head:Show()
        x = x + cw + COL_GAP
      else
        self.cols[ci] = false
        head:Hide()
      end
    end
    self.stamp = self.stamp + 1
    if not quiet then self:Refresh() end
  end

  function t:SetSort(key)
    for ci, c in ipairs(columns) do
      local head = self.heads[ci]
      if head.mark then head.mark:SetShown(c.sort == key) end
    end
  end

  function t:Refresh()
    if not self.cols[1] then self:Layout(nil, true) end
    local first = self.cols[1]
    if not first then return end
    local n = visible()
    local maxOffset = math.max(0, #self.data - n)
    if self.offset > maxOffset then self.offset = maxOffset end
    for i = 1, n do
      local r = row(i)
      if r.stamp ~= self.stamp then lay(r) end
      local d = self.data[self.offset + i]
      r.data = d
      if d then
        local wood = W.Hall() and W.Hall():ListRow(r, d.name, r.cells[1], r.cells, d, r.icon)
        for ci, c in ipairs(columns) do
          if self.cols[ci] then
            local fs = r.cells[ci]
            local v = d[c.key]
            fs:SetText(v ~= nil and tostring(v) or "")
            if c.dim and not wood then
              local color = d.offline and r.inkMuted or r.inkText
              fs:SetTextColor(color[1], color[2], color[3])
            end
          end
        end
        -- the first column: indent (alts under their main), class icon, name, mark
        local indent = d.indent or 0
        local name = r.cells[1]
        r.icon:ClearAllPoints()
        r.icon:SetPoint("LEFT", r, "LEFT", first.x + indent, 0)
        MemberCard.ClassIcon(r.icon, d.class)
        W.RingIcon(r.icon)
        if d.fold then
          r.fold:ClearAllPoints()
          r.fold:SetPoint("LEFT", r, "LEFT", first.x, 0)
          r.fold.tex:SetTexture(d.fold == "open" and FOLD_OPEN or FOLD_CLOSED)
          r.fold:Show()
        else
          r.fold:Hide()
        end
        name:ClearAllPoints()
        name:SetPoint("LEFT", r, "LEFT", first.x + indent + rowHeight + nameIn, 0)
        name:SetWidth(math.max(10, first.w - indent - rowHeight - nameIn - (d.mark and 14 or 0)))
        r.mark:ClearAllPoints()
        r.mark:SetPoint("LEFT", r, "LEFT", first.x + first.w - 12, 0)
        r.mark:SetShown(d.mark and true or false)
        r.sel:SetShown(d.selected and true or false)
        r:Show()
      else
        r:Hide()
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
    if #self.data > n then
      footer:SetText(string.format(L["%d-%d of %d (scroll for more)"], self.offset + 1, math.min(#self.data, self.offset + n), #self.data))
    else
      footer:SetText("")
    end
    empty:SetText(#self.data == 0 and (self.emptyText or L["Nothing here yet."]) or "")
  end

  function t:SetData(rows)
    self.data = rows or {}
    self:Refresh()
  end

  t:EnableMouseWheel(true)
  t:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, self.offset - delta * 3)
    self:Refresh()
  end)
  t:SetScript("OnSizeChanged", function(self) self:Refresh() end)
  return t
end

---------------------------------------------------------------------------
-- Roster: the table, with the picked member's preview beside it when there's room
---------------------------------------------------------------------------
local VIEWS = {
  { value = "all", label = "Everyone" }, { value = "online", label = "Online now" }, { value = "max", label = "Level 60" },
  { value = "officers", label = "Officers" }, { value = "trials", label = "Trial members" }, { value = "mains", label = "Mains only" },
  { value = "inactive", label = "Inactive" },
}
local SORTS = {
  { value = "name", label = "Sort: name" }, { value = "rank", label = "Sort: rank" }, { value = "level", label = "Sort: level" },
  { value = "class", label = "Sort: class" }, { value = "seen", label = "Sort: last seen" }, { value = "presence", label = "Sort: presence" },
  { value = "ilvl", label = "Sort: item level" },
}
local COLUMNS = {
  { key = "name", label = "Name", min = 126, flex = 3, sort = "name" },
  { key = "level", label = "Level", min = 38, align = "RIGHT", sort = "level" },
  { key = "rank", label = "Rank", min = 74, flex = 1.5, sort = "rank" },
  { key = "where", label = "Zone / last seen", min = 110, flex = 2.5, sort = "seen", dim = true },
  { key = "presence", label = "Presence", min = 60, flex = 0.5, sort = "presence", dim = true },
  { key = "ilvl", label = "Item level", min = 58, align = "RIGHT", sort = "ilvl",
    help = "The average item level of the gear they shared. Empty when it isn't known or they keep it private." },
  { key = "note", label = "Note", min = 60, flex = 3, optional = 1 },
}
local PRESENCE_RANK = { stalwart = 4, regular = 3, wanderer = 2, away = 1 }
local PREVIEW_FROM = 880 -- the page width from which the preview fits beside the table
local CONTROLS_W = 124 + 124 + 134 + 3 * 8 -- the three dropdowns and the gaps before them

local function option(list, value)
  for _, o in ipairs(list) do if o.value == value then return o end end
end

local function rosterTab(f)
  local state = HSQ.DB.char.rosterView or { view = "all", sort = "name", search = "" }
  HSQ.DB.char.rosterView = state
  local picked        -- the member in the preview (your own character until a row is clicked)
  local wide = false  -- is there room for the preview beside the table?
  local ready = false
  local classKey = ""

  -- controls: search, view, class, sort
  local search = W.SearchBox(f, 200, L["Search name, zone or note"], function() if ready then f:Refresh() end end)
  search:SetPoint("TOPLEFT", 0, -17)
  search:SetText(state.search or "")
  HSQ.Help:Anchor("records.roster.search", search)
  local viewBtn = W.Cycle(f, 124, VIEWS, function(v) state.view = v; f:Refresh() end)
  viewBtn:SetValue(option(VIEWS, state.view) and state.view or "all")
  W.Label(f, L["View"], viewBtn)
  HSQ.Help:Anchor("records.roster.view", viewBtn)
  W.AttachHelp(viewBtn, L["View"], L["Click to switch between saved views of the roster."])
  local allClasses = { value = "", label = "All classes" }
  local classBtn = W.Cycle(f, 124, { allClasses }, function(v) state.class = v ~= "" and v or nil; f:Refresh() end)
  W.Label(f, L["Class"], classBtn)
  local sortBtn = W.Cycle(f, 134, SORTS, function(v) state.sort = v; f:Refresh() end)

  -- the table, with what is shown and the alts switch in the card's heading
  local card = W.Card(f, L["Roster"])
  HSQ.Help:Anchor("records.roster.table", card)
  local group = checkBox(card, L["Group alts under mains"], function(on) state.group = on or nil; f:Refresh() end)
  group:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -7)
  W.AttachHelp(group, L["Group alts under mains"], L["Shows one row for each player: the main, with the number of alts beside the name. Click the plus to see the alts."])
  HSQ.Help:Anchor("records.roster.group", group)
  local open = {} -- the players whose alts are unfolded (until the window is reloaded)
  local strip = W.Text(card, "", "GameFontDisableSmall")
  strip:SetPoint("LEFT", card.title, "RIGHT", 12, -2)
  strip:SetPoint("RIGHT", group.label, "LEFT", -10, 0)
  strip:SetWordWrap(false)
  local markTexture = icon("house", "INV_Misc_Rune_01")
  local tbl = rosterTable(card.body, COLUMNS, markTexture)
  tbl:SetAllPoints()
  HSQ.Help:Anchor("records.roster.rows", tbl)
  tbl.emptyText = L["Nobody matches."]
  local legendIcon = tbl:CreateTexture(nil, "ARTWORK")
  legendIcon:SetSize(12, 12)
  legendIcon:SetPoint("BOTTOMLEFT", tbl, "BOTTOMLEFT", 4, 3)
  legendIcon:SetTexture(markTexture)
  legendIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local legend = W.Text(tbl, L["Uses Hearthsquare"], "GameFontDisableSmall")
  legend:SetPoint("LEFT", legendIcon, "RIGHT", 4, 0)

  -- the picked member
  local preview = W.Card(f)
  HSQ.Help:Anchor("records.roster.preview", preview)
  local pb = preview.body
  local pIcon = pb:CreateTexture(nil, "ARTWORK")
  pIcon:SetSize(40, 40)
  pIcon:SetPoint("TOPLEFT", 0, -8)
  local pName = W.Header(pb, "")
  pName:SetPoint("TOPLEFT", pIcon, "TOPRIGHT", 10, -1)
  pName:SetPoint("RIGHT", pb, "RIGHT", 0, 0)
  pName:SetJustifyH("LEFT")
  pName:SetWordWrap(false)
  local pSub = W.Text(pb, "", "GameFontDisableSmall")
  pSub:SetPoint("BOTTOMLEFT", pIcon, "BOTTOMRIGHT", 10, 1)
  pSub:SetPoint("RIGHT", pb, "RIGHT", 0, 0)
  pSub:SetWordWrap(false)
  local rule = W.Divider(pb)
  rule:SetPoint("TOPLEFT", pIcon, "BOTTOMLEFT", 0, -8)
  rule:SetPoint("RIGHT", pb, "RIGHT", 0, 0)
  local pInfo = wrapped(pb)
  pInfo:SetPoint("TOPLEFT", pIcon, "BOTTOMLEFT", 0, -17)
  pInfo:SetPoint("BOTTOMRIGHT", pb, "BOTTOMRIGHT", 0, 62)
  local pageBtn = W.Button(pb, L["See their page"], 160, function() if picked then MemberCard:Show(picked) end end, "crimson")
  pageBtn:SetPoint("BOTTOMLEFT", 0, 0)
  pageBtn:SetPoint("RIGHT", pb, "RIGHT", 0, 0)
  local whisper = W.Button(pb, L["Whisper"], 100, function() if picked then Util.Whisper(picked) end end, "stone")
  whisper:SetPoint("BOTTOMLEFT", 0, 30)
  local invite = W.Button(pb, L["Invite"], 100, function() if picked then HSQ.Officer:Invite(picked, false) end end, "stone")
  invite:SetPoint("LEFT", whisper, "RIGHT", 6, 0)

  local function showPicked()
    if not wide then return end
    local M, Census = HSQ.Members, HSQ.Census
    local m = picked and M:Get(picked)
    pageBtn:SetEnabled(m ~= nil)
    whisper:SetShown(m ~= nil and picked ~= M.me)
    invite:SetShown(m ~= nil and picked ~= M.me)
    if not m then
      MemberCard.ClassIcon(pIcon, nil)
      pName:SetText("")
      pSub:SetText("")
      pInfo:SetText(L["Nobody matches."])
      return
    end
    local name = m.name
    MemberCard.ClassIcon(pIcon, m.class)
    pName:SetText(name)
    tintClass(pName, pb, m.class)
    local classLabel = m.class and Census.CLASS_LABEL[m.class]
    pSub:SetText(L["Level"] .. " " .. tostring(m.level or "?") .. (classLabel and (" " .. L[classLabel]) or "")
      .. ((m.rankName and m.rankName ~= "") and (DOT .. m.rankName) or ""))

    local head = Theme:PageHex("heading")
    local lines = {}
    local function add(label, value) lines[#lines + 1] = head .. label .. ":|r " .. tostring(value) end
    if not Census:ActivityShown(name) then
      add(L["Last seen"], L["Private"])
    else
      if m.online then
        lines[#lines + 1] = L["Online"] .. ((m.zone and m.zone ~= "") and (DOT .. m.zone) or "")
      elseif m.lastSeen then
        local days = math.floor((Util.Now() - m.lastSeen) / DAY)
        lines[#lines + 1] = days <= 0 and L["Offline, seen today"] or HSQ.Util.Plural(days, L["Offline, seen yesterday"], L["Offline, seen %d days ago"])
      else
        lines[#lines + 1] = L["Offline"]
      end
      local tier, days = HSQ.History:Presence(name)
      lines[#lines + 1] = string.format(L["Presence: %s (%d of the last 30 days)"], L[tier.label], days)
    end
    local main = HSQ.Alts:MainOf(name)
    if main ~= name then add(L["Main"], main) end
    local claimed = HSQ.Alts:ClaimOf(name)
    if claimed then add(L["Main"], string.format(L["%s (claimed, not confirmed)"], claimed)) end
    local alts = HSQ.Alts:AltsOf(main)
    if #alts > 0 then add(L["Alts"], table.concat(alts, ", ")) end
    local profs, private = Census:ProfessionsOf(name)
    if private then
      add(L["Professions"], L["Private"])
    elseif profs then
      local parts = {}
      for _, p in ipairs(profs) do parts[#parts + 1] = p.name .. (p.skill and (" " .. p.skill) or "") end
      add(L["Professions"], table.concat(parts, ", "))
    end
    if name ~= M.me and HSQ.Privacy:Asked(name, "gear") then
      add(L["Item level"], L["Private"])
    else
      local gear = HSQ.Gear:Get(name)
      if gear and gear.ilvl then add(L["Item level"], gear.ilvl) end
    end
    -- attendance (the best of the guild's teams) and the last items they won
    if HSQ.Teams and HSQ.Raids and HSQ.Raids.Attendance and HSQ.DB:GuildKey() then
      local best
      for _, t in ipairs(HSQ.Teams:All()) do
        local att = HSQ.Raids:Attendance(t.id, 10)[main]
        if att and type(att.pct) == "number" and (not best or att.pct > best) then best = att.pct end
      end
      if best then add(L["Attendance"], string.format("%d%%", math.floor(best * 100 + 0.5))) end
    end
    if HSQ.Session and HSQ.Session.History and HSQ.Items and HSQ.Items.Display then
      local won = 0
      for _, x in ipairs(HSQ.Session:History()) do
        if x.to == name and x.link then
          if won == 0 then lines[#lines + 1] = head .. L["Recent loot"] .. ":|r" end
          won = won + 1
          lines[#lines + 1] = HSQ.Items.Display(x.link, pb)
          if won >= 3 then break end
        end
      end
    end
    if m.note and m.note ~= "" then add(L["Note"], m.note) end
    if Census:UsesAddon(name) then lines[#lines + 1] = L["Uses Hearthsquare"] end
    pInfo:SetText(table.concat(lines, "\n"))
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    local sw = math.max(150, math.min(240, w - CONTROLS_W))
    search:SetWidth(sw)
    local x = sw + 8
    for _, dd in ipairs({ viewBtn, classBtn, sortBtn }) do
      dd:ClearAllPoints()
      dd:SetPoint("TOPLEFT", f, "TOPLEFT", x, -16)
      x = x + dd:GetWidth() + 8
    end
    local top = 16 + 24 + GAP
    wide = w >= PREVIEW_FROM
    local pw = wide and math.max(270, math.min(340, math.floor(w * 0.28))) or 0
    local cw = wide and (w - pw - GAP) or w
    place(card, f, 0, top, cw, h - top)
    preview:SetShown(wide)
    if wide then
      place(preview, f, cw + GAP, top, pw, h - top)
      local half = math.floor((pw - 24 - 6) / 2)
      whisper:SetWidth(half)
      invite:SetWidth(half)
    end
    tbl:Layout(cw - 24, true)
  end
  f:SetScript("OnSizeChanged", function()
    local was = wide
    layout()
    if ready and wide ~= was then f:Refresh() else tbl:Refresh() end
  end)

  -- a row for one member (the same member always gives the same sort keys)
  local function seenText(now, lastSeen)
    local days = math.floor((now - lastSeen) / DAY)
    return days <= 0 and L["Today"] or HSQ.Util.Plural(days, L["1 day ago"], L["%d days ago"])
  end

  local function memberRow(m, now, mutedHex, map)
    local Census, name = HSQ.Census, m.name
    local shared = Census:ActivityShown(name)
    local where, presence, seenKey, presenceKey
    if shared then
      local tier = HSQ.History:Presence(name)
      presence, presenceKey = L[tier.label], -(PRESENCE_RANK[tier.key] or 0)
      if m.online then
        where, seenKey = (m.zone and m.zone ~= "") and m.zone or L["Online"], -now
      elseif m.lastSeen then
        where, seenKey = seenText(now, m.lastSeen), -m.lastSeen
      else
        where, seenKey = L["Offline"], 0
      end
    else
      -- they asked to keep their activity private: it sorts last
      where, presence, seenKey, presenceKey = L["Private"], "", 1, 1
    end
    local gear = HSQ.Gear:Get(name)
    local ilvl = gear and tonumber(gear.ilvl) or nil
    local main = map[name]
    -- a main it names that has not agreed, and that no officer has confirmed: shown as a claim, never folded
    local claimed = not main and HSQ.Alts:ClaimOf(name) or nil
    local tag = main and ("(" .. main .. ")") or (claimed and ("(" .. string.format(L["claims %s"], claimed) .. ")")) or nil
    local level = tonumber(m.level)
    return {
      who = name, member = name, class = m.class, main = main, claimed = claimed, plain = MemberCard.ClassColor(m.class) .. name .. "|r",
      name = MemberCard.ClassColor(m.class) .. name .. "|r" .. (tag and (" " .. mutedHex .. tag .. "|r") or ""),
      -- for the player's row when alts are grouped (nothing of a character that keeps its activity private)
      on = (shared and m.online) and true or false, zone = (shared and m.online and m.zone ~= "") and m.zone or nil,
      seen = (shared and not m.online) and m.lastSeen or nil, lvl = level, gear = ilvl,
      level = m.level or "", rank = m.rankName or "", where = where, presence = presence,
      ilvl = ilvl or "", note = m.note or "", offline = not m.online, mark = Census:UsesAddon(name),
      s_name = name, s_rank = m.rank or 99, s_level = -(m.level or 0), s_class = m.class or "", s_seen = seenKey,
      s_presence = presenceKey, s_ilvl = -(ilvl or 0),
    }
  end

  function f:Refresh()
    layout()
    local M = HSQ.Members
    local typed = Util.Trim(search:GetText() or "")
    local text = typed:lower()
    state.search = search:GetText()
    local view = option(VIEWS, state.view) and state.view or "all"
    local sort = option(SORTS, state.sort) and state.sort or "name"
    local trials, inactive
    if view == "trials" then
      trials = {}
      for _, t in ipairs(HSQ.Officer:Trials()) do if t.status == "trial" then trials[t.name] = true end end
    elseif view == "inactive" then
      inactive = {}
      for _, x in ipairs(HSQ.Officer:Inactive()) do inactive[x.name] = true end
    end
    local now = Util.Now()
    local map = HSQ.Alts:Map()
    local mutedHex = Theme:PageHex("muted")

    -- the classes in the guild, for the class dropdown
    local present = {}
    for _, m in pairs(M.byName) do
      if m.class then present[m.class] = true end
    end
    local classes = {}
    for class in pairs(present) do classes[#classes + 1] = class end
    table.sort(classes)
    local key = table.concat(classes, ",")
    if key ~= classKey then
      classKey = key
      local options = { allClasses }
      for _, class in ipairs(classes) do options[#options + 1] = { value = class, label = HSQ.Census.CLASS_LABEL[class] or class } end
      classBtn:SetOptions(options)
    end
    if state.class and not present[state.class] then state.class = nil end
    classBtn:SetValue(state.class or "")
    viewBtn:SetValue(view)
    sortBtn:SetValue(sort)
    group:SetChecked(state.group and true or false)

    local sortKey = "s_" .. sort
    local function before(a, b)
      if a[sortKey] ~= b[sortKey] then return a[sortKey] < b[sortKey] end
      return a.s_name < b.s_name
    end
    local function passes(m)
      local show = true
      if view == "online" then show = m.online
      elseif view == "max" then show = m.level == MAX_LEVEL
      elseif view == "officers" then show = HSQ.Permissions:RankHas(m.rank, "officer.view")
      elseif view == "trials" then show = trials[m.name]
      elseif view == "mains" then show = not map[m.name]
      elseif view == "inactive" then show = inactive[m.name] end
      if show and state.class then show = m.class == state.class end
      if show and text ~= "" then
        show = (m.name:lower():find(text, 1, true) or (m.zone or ""):lower():find(text, 1, true) or (m.note or ""):lower():find(text, 1, true)) and true or false
      end
      return show and true or false
    end

    local rows = {}
    local players, characters
    if state.group then
      -- one row per player: the main, with what the player's characters add up
      -- to; the alts unfold under it (HSQ.Alts.FoldRows does the folding)
      local narrowed = text ~= "" or state.class ~= nil
      local all = {}
      for _, m in pairs(M.byName) do
        local r = memberRow(m, now, mutedHex, map)
        r.match = passes(m)
        r.hit = narrowed and r.match
        -- an alt whose main has left the guild stands alone
        if r.main and not M.byName[r.main] then r.main = nil end
        all[#all + 1] = r
      end
      rows, players, characters = HSQ.Alts.FoldRows(all, { sort = sortKey, open = open, headIndent = HEAD_INDENT, altIndent = ALT_INDENT })
      for _, r in ipairs(rows) do
        local t = r.total
        if r.alt then
          r.name = r.plain
        elseif t then
          if t.count > 0 then r.name = r.plain .. " " .. mutedHex .. "+" .. t.count .. "|r" end
          r.level = t.level or ""
          r.ilvl = t.gear or ""
          if t.online then
            -- online on the main: where it is; on an alt: which one
            if t.onlineAs == r.who then
              r.where = t.zone or L["Online"]
            else
              r.where = string.format(L["On %s"], t.onlineAs)
            end
          elseif t.seen then
            r.where = seenText(now, t.seen)
          end
          r.offline = not t.online
        end
      end
    else
      for _, m in pairs(M.byName) do
        if passes(m) then rows[#rows + 1] = memberRow(m, now, mutedHex, map) end
      end
      table.sort(rows, before)
    end

    -- the preview shows your own character until a row is clicked
    if not (picked and M:Get(picked)) then
      picked = M:Get(M.me) and M.me or (rows[1] and rows[1].who) or nil
    end
    if wide then
      for _, r in ipairs(rows) do r.selected = r.who == picked end
    end
    tbl:SetSort(sort)
    tbl:SetData(rows)

    -- which filter is on, and how many it shows
    local parts = { L[option(VIEWS, view).label] }
    if state.class then parts[#parts + 1] = L[HSQ.Census.CLASS_LABEL[state.class] or state.class] end
    if typed ~= "" then parts[#parts + 1] = "\"" .. typed .. "\"" end
    if players then
      parts[#parts + 1] = HSQ.Util.Plural(players, L["1 player"], L["%d players"])
      parts[#parts + 1] = HSQ.Util.Plural(characters, L["1 character"], L["%d characters"])
      parts[#parts + 1] = string.format(L["%d online"], M.online)
    else
      parts[#parts + 1] = string.format(L["%d shown, %d online"], #rows, M.online)
    end
    strip:SetText(table.concat(parts, DOT))
    showPicked()
  end

  tbl.onSort = function(key) state.sort = key; f:Refresh() end
  tbl.onOpen = function(d) MemberCard:Show(d.who) end
  tbl.onFold = function(d)
    open[d.who] = not open[d.who] or nil
    f:Refresh()
  end
  tbl.onClick = function(d)
    if not wide then MemberCard:Show(d.who) return end
    picked = d.who
    for _, r in ipairs(tbl.data) do r.selected = r.who == picked end
    tbl:Refresh()
    showPicked()
  end
  tbl.tip = function(d)
    if not wide then return d.who, L["Click for the member card."] end
    if d.note ~= "" then return d.who, d.note end
  end
  -- item names in the side panel arrive from the game a moment after they're asked for
  HSQ:On("ATLAS_NAMES", function() if f:IsVisible() and ready and wide then showPicked() end end)
  ready = true
end

---------------------------------------------------------------------------
-- Census: who the guild is
---------------------------------------------------------------------------
-- Rows of "name, bar, count" inside a card (classes, last seen, professions).
--   box:Set({ { label, count, fraction, share, class } })   class = icon and bar in the class color
--   box:Fit(width, height)   spreads the rows over the room there is
local function meterRows(parent, labelW, icons)
  local box = CreateFrame("Frame", nil, parent)
  box.rows, box.n, box.w, box.h = {}, 0, 0, 0
  local left = (icons and 20 or 0) + labelW + 6
  local COUNT_W = 66
  local function row(i)
    local r = box.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, box)
    if icons then
      r.icon = r:CreateTexture(nil, "ARTWORK")
      r.icon:SetSize(14, 14)
      r.icon:SetPoint("LEFT", 0, 0)
    end
    r.label = W.Text(r, "", "GameFontHighlightSmall")
    r.label:SetPoint("LEFT", icons and 20 or 0, 0)
    r.label:SetWidth(labelW)
    r.label:SetWordWrap(false)
    r.count = W.Text(r, "", "GameFontHighlightSmall", "RIGHT")
    r.count:SetPoint("RIGHT", 0, 0)
    r.count:SetWidth(COUNT_W)
    r.count:SetWordWrap(false)
    r.meter = W.Meter(r, 80, 12)
    r.meter:SetPoint("LEFT", left, 0)
    -- a row may carry a tip ({ title, body }), shown on hover
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self)
      local tip = self.tip
      if type(tip) ~= "table" then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(tip.title or "", 1, 0.82, 0)
      if tip.body and tip.body ~= "" then GameTooltip:AddLine(tip.body, 1, 1, 1, true) end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    box.rows[i] = r
    return r
  end
  local function arrange()
    local n, w, h = box.n, box.w, box.h
    if n == 0 or w < 10 then return end
    local pitch = math.max(15, math.min(34, math.floor(h / n)))
    local bar = math.max(9, math.min(16, pitch - 8))
    for i = 1, n do
      local r = row(i)
      -- rows that don't fit are left out rather than drawn over the card's edge
      if i * pitch <= h + 2 then
        place(r, box, 0, (i - 1) * pitch, w, pitch)
        r.meter:SetSize(math.max(20, w - left - COUNT_W - 6), bar)
        r:Show()
      else
        r:Hide()
      end
    end
  end
  function box:Fit(w, h)
    self.w, self.h = w, h
    arrange()
  end
  function box:Set(data)
    self.n = #data
    for i, d in ipairs(data) do
      local r = row(i)
      r.label:SetText(d.label or "")
      local pct = d.share and string.format("  (%d%%)", math.floor(d.share * 100 + 0.5)) or ""
      r.count:SetText(tostring(d.count or 0) .. pct)
      r.meter:Set(d.fraction or 0, "")
      r.tip = d.tip
      local cr, cg, cb = classRGB(d.class)
      if cr then r.meter.fill:SetColorTexture(cr, cg, cb, 0.85) end
      if r.icon then MemberCard.ClassIcon(r.icon, d.class); W.RingIcon(r.icon) end
    end
    for i = #data + 1, #self.rows do self.rows[i]:Hide() end
    arrange()
  end
  return box
end

-- What hovering a profession row shows: the highest skill and who has it, then the
-- members with their skill, highest first. Only members who share their
-- professions are in it (Census:ProfessionCounts leaves out the private ones).
local TIP_MEMBERS, TIP_HOLDERS = 12, 3
local function professionTip(p)
  local lines = {}
  if p.top and #p.holders > 0 then
    local shown = {}
    for i = 1, math.min(#p.holders, TIP_HOLDERS) do shown[i] = p.holders[i] end
    local who = table.concat(shown, ", ")
    if #p.holders > #shown then who = string.format(L["%s and %d more"], who, #p.holders - #shown) end
    lines[#lines + 1] = string.format(L["Highest skill: %d, %s"], p.top, who)
    lines[#lines + 1] = " "
  end
  for i = 1, math.min(#p.members, TIP_MEMBERS) do
    local m = p.members[i]
    lines[#lines + 1] = m.skill and (m.name .. ", " .. m.skill) or m.name
  end
  if #p.members > TIP_MEMBERS then lines[#lines + 1] = string.format(L["and %d more"], #p.members - TIP_MEMBERS) end
  lines[#lines + 1] = " "
  lines[#lines + 1] = L["Only members who share their professions are counted."]
  return { title = p.name .. " (" .. HSQ.Util.Plural(p.count, L["1 member"], L["%d members"]) .. ")", body = table.concat(lines, "\n") }
end

local CARD_MIN = 280
local LEVEL_BANDS = { "0", "10", "20", "30", "40", "50", "max" }

local function censusTab(f)
  local team = HSQ.Teams:Default()
  local tiles = {
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Members"]),
    W.StatTile(f, icon("tankard", "INV_Misc_GroupNeedMore"), L["Online now"]),
    W.StatTile(f, icon("trophy", "INV_Misc_Token_ArgentCrusade"), L["Level 60"]),
    W.StatTile(f, icon("handshake", "INV_Misc_GroupNeedMore"), L["Joined (30 days)"]),
    W.StatTile(f, icon("star", "Spell_Holy_SurgeOfLight"), L["Average level"]),
  }
  local firstFour = { tiles[1], tiles[2], tiles[3], tiles[4] }
  HSQ.Help:Anchor("records.census.tiles", tiles[1], tiles[4])

  local scroll = quietScroll(f)
  local page = scroll.child

  -- classes: a bar for each, in the class color
  local classCard = W.Card(page, L["Classes"])
  HSQ.Help:Anchor("records.census.classes", classCard)
  local classRows = meterRows(classCard.body, 78, true)
  classRows:SetPoint("TOPLEFT", 0, 0)

  -- levels: a column for each band of ten levels
  local levelCard = W.Card(page, L["Levels"])
  HSQ.Help:Anchor("records.census.levels", levelCard)
  local average = W.Text(levelCard, "", "GameFontDisableSmall", "RIGHT")
  average:SetPoint("TOPRIGHT", levelCard, "TOPRIGHT", -14, -16)
  local chart = W.BarChart(levelCard.body)
  chart:SetAllPoints()
  -- every column gets its own label and number here, instead of the chart's first and last
  chart.first:Hide()
  chart.last:Hide()
  local barLabels, barValues = {}, {}
  local function labelBars(points)
    for i, p in ipairs(points) do
      local bar = chart.bars[i]
      if bar then
        if not barLabels[i] then
          barLabels[i] = W.Text(chart, "", "GameFontDisableSmall", "CENTER")
          barLabels[i]:SetPoint("TOP", bar, "BOTTOM", 0, -3)
          barValues[i] = W.Text(chart, "", "GameFontHighlightSmall", "CENTER")
          barValues[i]:SetPoint("BOTTOM", bar, "TOP", 0, 2)
        end
        barLabels[i]:SetText(p.label)
        barValues[i]:SetText(p.value > 0 and tostring(p.value) or "")
      end
    end
    for i = #points + 1, #barLabels do
      barLabels[i]:SetText("")
      barValues[i]:SetText("")
    end
  end

  -- last seen
  local seenCard = W.Card(page, L["Last seen"])
  local seenRows = meterRows(seenCard.body, 92, false)
  seenRows:SetPoint("TOPLEFT", 0, 0)

  -- roles at the level cap, what the raid team is short of, and the recruiting message
  local roleCard = W.Card(page, L["Roles at level 60"])
  HSQ.Help:Anchor("records.census.roles", roleCard)
  local rb = roleCard.body
  local roleRows = meterRows(rb, 70, false)
  roleRows:SetPoint("TOPLEFT", 0, 0)
  local needHead = W.Text(rb, L["Recruitment needs (for a full raid)"], "GameFontNormalSmall")
  needHead:SetPoint("TOPLEFT", 0, -70)
  needHead:SetPoint("RIGHT", rb, "RIGHT", 0, 0)
  needHead:SetWordWrap(false)
  local needText = W.Text(rb, "", "GameFontHighlightSmall")
  needText:SetPoint("TOPLEFT", 0, -86)
  needText:SetPoint("RIGHT", rb, "RIGHT", 0, 0)
  needText:SetWordWrap(false)
  local recruit = wrapped(rb, "GameFontDisableSmall")
  local post = W.Button(rb, L["Post to guild chat"], 150, function() HSQ.Util.SendChat(HSQ.Census:RecruitMessage(team), "GUILD") end, "crimson")
  local trade = W.Button(rb, L["Post to Trade chat"], 150, function()
    local id = GetChannelName and GetChannelName("Trade - City") or 0
    if not id or id == 0 then id = GetChannelName and GetChannelName(2) or 0 end
    if id and id > 0 then HSQ.Util.SendChat(HSQ.Census:RecruitMessage(team), "CHANNEL", id)
    else HSQ:Print(L["Trade chat isn't available here (you need to be in a city)."]) end
  end, "stone")
  W.AttachHelp(trade, L["Recruiting message"], L["Posts the recruiting message above. Only works in a city with Trade chat."])

  -- who joined and who left lately
  local comeCard = W.Card(page, L["Comings and goings"])
  local comeList = W.RichList(comeCard.body, 36)
  comeList.rightWidth = 56
  comeList.emptyText = L["Nobody joined or left in the last 30 days."]
  fill(comeList, comeCard.body)

  -- professions (only once somebody has shared theirs)
  local profCard = W.Card(page, L["Professions"])
  local profRows = meterRows(profCard.body, 104, false)
  profRows:SetPoint("TOPLEFT", 0, 0)

  -- each card, and how it fits its content into the room it gets
  local function rowsCard(card, rows)
    return { card = card, fit = function(w, h) rows:SetSize(math.max(10, w), math.max(10, h)); rows:Fit(w, h) end }
  end
  local cards = {
    rowsCard(classCard, classRows),
    { card = levelCard, fit = function(w) chart.empty:SetWidth(math.max(40, w - 20)) end },
    rowsCard(seenCard, seenRows),
    { card = roleCard, fit = function(w)
      roleRows:SetSize(math.max(10, w), 62)
      roleRows:Fit(w, 62)
      -- the two buttons sit side by side when there's room, one above the other when not
      local stacked = w < 2 * 140 + 6
      local bw = stacked and w or math.floor((w - 6) / 2)
      post:ClearAllPoints(); trade:ClearAllPoints()
      post:SetPoint("BOTTOMLEFT", rb, "BOTTOMLEFT", 0, stacked and 28 or 0)
      trade:SetPoint("BOTTOMLEFT", rb, "BOTTOMLEFT", stacked and 0 or (bw + 6), 0)
      post:SetWidth(math.max(40, bw)); trade:SetWidth(math.max(40, bw))
      recruit:ClearAllPoints()
      recruit:SetPoint("TOPLEFT", rb, "TOPLEFT", 0, -106)
      recruit:SetPoint("BOTTOMRIGHT", rb, "BOTTOMRIGHT", 0, stacked and 58 or 30)
    end },
    { card = comeCard, fit = function(w) fitEmpty(comeList, w) end },
    rowsCard(profCard, profRows),
  }
  local shown = {}

  local function layout()
    local w, h = size(f)
    if not w then return end
    -- five tiles when they fit with their words, four when not
    local five = w >= 700
    tiles[5]:SetShown(five)
    W.LayoutTiles(f, five and tiles or firstFour, GAP, 0)
    local top = TILE_H + GAP
    local avail = math.max(CARD_MIN, h - top)
    local n = #shown
    if n == 0 then
      place(scroll, f, 0, top, w, avail)
      return
    end
    -- three columns when wide, two, then one; the cards grow to fill the page
    -- and the page scrolls when they can't all fit
    local function grid(sw)
      local cols = math.min(n, sw >= 960 and 3 or (sw >= 580 and 2 or 1))
      return cols, math.ceil(n / cols)
    end
    local sw = w
    local cols, rows = grid(sw)
    if rows * CARD_MIN + (rows - 1) * GAP > avail then
      sw = w - BAR
      cols, rows = grid(sw)
    end
    local ch = math.max(CARD_MIN, math.floor((avail - GAP * (rows - 1)) / rows))
    place(scroll, f, 0, top, sw, avail)
    page:SetSize(sw, rows * ch + (rows - 1) * GAP)
    for i, c in ipairs(shown) do
      local r = math.floor((i - 1) / cols)
      -- a last row with fewer cards shares the whole width
      local inRow = (r < rows - 1) and cols or (n - cols * (rows - 1))
      local cw = math.floor((sw - GAP * (inRow - 1)) / inRow)
      place(c.card, page, ((i - 1) % cols) * (cw + GAP), r * (ch + GAP), cw, ch)
      c.fit(cw - 24, ch - 46)
    end
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    local Census = HSQ.Census
    local c = Census:Summary()
    local activity = Census:Activity()
    local events, joined = Census:Comings(30)
    local profs, sharers = Census:ProfessionCounts()
    shown = { cards[1], cards[2], cards[3], cards[4], cards[5] }
    if #profs > 0 then shown[#shown + 1] = cards[6] end
    profCard:SetShown(#profs > 0)
    layout()

    local total = math.max(1, c.total)
    local averageLevel = math.floor(activity.average + 0.5)
    membersTile(tiles[1], c.total)
    tiles[2]:Set(c.online)
    tiles[3]:Set(c.max)
    tiles[4]:Set(joined)
    tiles[5]:Set(averageLevel)

    -- classes, most members first
    local classes, most = {}, 1
    for class, n in pairs(c.classes) do
      classes[#classes + 1] = { class = class, n = n }
      if n > most then most = n end
    end
    table.sort(classes, function(a, b)
      if a.n ~= b.n then return a.n > b.n end
      return a.class < b.class
    end)
    local data = {}
    for _, x in ipairs(classes) do
      data[#data + 1] = { label = L[Census.CLASS_LABEL[x.class] or x.class], count = x.n, share = x.n / total,
        fraction = x.n / most, class = x.class }
    end
    classRows:Set(data)

    -- levels
    local points = {}
    for _, band in ipairs(LEVEL_BANDS) do
      local from = tonumber(band)
      local label = (band == "max" and tostring(MAX_LEVEL)) or (from == 0 and "1-9") or (from .. "-" .. (from + 9))
      local n = c.levels[band] or 0
      points[#points + 1] = { label = label, value = n, tip = HSQ.Util.Plural(n, L["1 member"], L["%d members"]) }
    end
    if c.total == 0 then points = {} end
    chart:SetData(points)
    labelBars(points)
    average:SetText(c.total > 0 and (L["Average level"] .. " " .. averageLevel) or "")

    -- last seen
    local seen = activity.seen
    data = {
      { label = L["Today"], count = seen.today }, { label = L["1 to 7 days"], count = seen.week },
      { label = L["8 to 30 days"], count = seen.month }, { label = L["Longer"], count = seen.longer },
    }
    if seen.unknown > 0 then data[#data + 1] = { label = L["Not known"], count = seen.unknown } end
    for _, d in ipairs(data) do d.share = d.count / total; d.fraction = d.share end
    seenRows:Set(data)

    -- roles among the level 60 members, and what the raid team needs
    local capped = math.max(1, c.max)
    data = {}
    for _, role in ipairs({ "tank", "heal", "dps" }) do
      local n = c.roles[role] or 0
      data[#data + 1] = { label = L[HSQ.Events.ROLE_LABEL[role] or role], count = n, share = n / capped, fraction = n / capped }
    end
    roleRows:Set(data)
    local short = Census:Needs(team)
    local needs = {}
    for _, r in ipairs({ "tank", "heal", "dps" }) do if short[r] then needs[#needs + 1] = Census.RoleCount(r, short[r]) end end
    needText:SetText(#needs > 0 and table.concat(needs, ", ") or L["none, the team is full"])
    recruit:SetText(L["Message: "] .. Census:RecruitMessage(team))

    -- comings and goings
    comeList:SetData(eventRows(events, nil, "%d %b"))
    fitEmpty(comeList)

    -- professions: the bar is the share of the members who shared theirs
    data = {}
    for _, p in ipairs(profs) do
      data[#data + 1] = { label = p.name, count = p.count, share = p.count / math.max(1, sharers), fraction = p.count / math.max(1, profs[1].count),
        tip = professionTip(p) }
    end
    profRows:Set(data)
  end
end

---------------------------------------------------------------------------
-- History: what changed in the roster, newest first
---------------------------------------------------------------------------
local function historyTab(f)
  local tiles = {
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Members"]),
    W.StatTile(f, icon("handshake", "INV_Misc_GroupNeedMore"), L["Joined (30 days)"]),
    W.StatTile(f, icon("castlegate", "Ability_Rogue_Sprint"), L["Left (30 days)"]),
    tileTip(W.StatTile(f, icon("hourglass", "INV_Misc_PocketWatch_01"), L["Net change"])),
  }
  tiles[4].tipTitle, tiles[4].tipBody = L["Net change"], L["Members who joined minus members who left, in the last 30 days."]
  HSQ.Help:Anchor("records.history.tiles", tiles[1], tiles[4])

  local card = W.Card(f, L["History"])
  local list = W.RichList(card.body, 40)
  list.rightWidth = 90
  list.emptyText = L["Changes to the roster show here as Hearthsquare notices them."]
  HSQ.Help:Anchor("records.history.list", list)
  fill(list, card.body)
  -- the search box sits in the card's heading
  local search = W.SearchBox(card, 200, nil, function() if f.Refresh then f:Refresh() end end)
  search:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -8)
  HSQ.Help:Anchor("records.history.search", search)
  card.title:SetPoint("RIGHT", search, "LEFT", -8, 0)
  card.title:SetWordWrap(false)

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    place(card, f, 0, top, w, h - top)
    search:SetWidth(math.max(120, math.min(260, math.floor(w * 0.33))))
    fitEmpty(list, w - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local _, joined, left = HSQ.Census:Comings(30)
    local net = joined - left
    membersTile(tiles[1], HSQ.Members.count or 0)
    tiles[2]:Set(joined)
    tiles[3]:Set(left)
    tiles[4]:Set(net > 0 and ("+" .. net) or tostring(net))

    local query = Util.Trim(search:GetText() or ""):lower()
    list.emptyText = query ~= "" and L["Nobody matches."] or L["Changes to the roster show here as Hearthsquare notices them."]
    list:SetData(eventRows(HSQ.History:Events(), query ~= "" and query or nil, "%d %b %Y"))
    fitEmpty(list)
  end
end

local TABS = { { key = "roster", label = "Roster" }, { key = "census", label = "Census" }, { key = "history", label = "History" } }
local BUILDERS = { roster = rosterTab, census = censusTab, history = historyTab }

MainWindow:RegisterSection({
  id = "records", order = 30, icon = "Interface\\Icons\\INV_Misc_Book_09",
  label = "Hall of Records", line = "The roster, census and roster history",
  build = function(body) W.TabbedSection(body, TABS, BUILDERS, { "ROSTER_UPDATED", "LEDGER_CHANGED" }) end,
  onShow = function(body) body.Refresh() end,
})
