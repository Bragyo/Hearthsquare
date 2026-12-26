-- The search box in the main window's title bar and the list that drops under
-- it while typing (NEXT-PLAN item 12). What is found and what a result opens
-- is Core/Search.lua; this file is the box, the list and the keys.
--   * The box sits between the title and the online count. When the title bar
--     has no room for it, a magnifier button stands there and opens the box.
--   * From two letters a list drops under it, in groups with small headers.
--     Up and Down move, Enter opens the chosen (or first) result, Escape closes.
--   * /hsq find <words> opens the window with the box filled.
local _, HSQ = ...
local SearchBox = {}
HSQ.SearchBox = SearchBox
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

SearchBox.MIN_BOX, SearchBox.MAX_BOX = 150, 240 -- the box's width in the title bar
SearchBox.BUTTON = 30                           -- the magnifier button
SearchBox.LIST_W = 360
SearchBox.ROW_H, SearchBox.HEAD_H, SearchBox.PAD = 34, 20, 8
SearchBox.PLAIN_W = 180                         -- the box in the game's own window look

local function skinned() return HSQ.Skin and HSQ.Skin:Enabled() end
local function num(v) return type(v) == "number" and v or nil end

---------------------------------------------------------------------------
-- Room in the title bar (pure, for the tests)
---------------------------------------------------------------------------
-- What the title bar's parts take, left and right of the free middle:
--   left  = logo (16 + 40) + 12 + the wider of the title and the subtitle (22 in) + a gap
--   right = close (14 + its width) + the gear (6 + its width) + 10 + the online count + a gap
--           + extra: the Loot Atlas button and its gap, where there is one
function SearchBox.Used(w)
  local left = 16 + 40 + 12 + math.max(w.title or 0, 22 + (w.subtitle or 0)) + 16
  local right = 14 + (w.close or 32) + ((w.gear or 0) > 0 and (6 + w.gear) or 0) + 10 + (w.online or 0) + 12
    + (w.extra or 0)
  return left, right
end

-- "box", width when the box fits between them; else "button".
function SearchBox.Fit(barW, w)
  local left, right = SearchBox.Used(w or {})
  local room = (num(barW) or 0) - left - right
  if room >= SearchBox.MIN_BOX then return "box", math.min(SearchBox.MAX_BOX, math.floor(room)) end
  return "button", SearchBox.BUTTON
end

-- Where each part of the list goes: { { head = group } or { row = r, index = n }, y, h }, height.
function SearchBox.Layout(result)
  local out, y = {}, SearchBox.PAD
  local n = 0
  for _, g in ipairs(result and result.groups or {}) do
    out[#out + 1] = { head = g, y = y, h = SearchBox.HEAD_H }
    y = y + SearchBox.HEAD_H
    for _, r in ipairs(g.rows) do
      n = n + 1
      out[#out + 1] = { row = r, index = n, y = y, h = SearchBox.ROW_H }
      y = y + SearchBox.ROW_H
    end
  end
  return out, y + SearchBox.PAD
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
local function buildList(self, host)
  local list = CreateFrame("Frame", nil, host, "BackdropTemplate")
  list:SetFrameStrata("DIALOG")
  list:SetToplevel(true)
  list:SetClampedToScreen(true)
  list:EnableMouse(true)
  list:SetWidth(SearchBox.LIST_W)
  if skinned() then
    HSQ.Skin:Dialog(list, { corner = 14 })
  elseif list.SetBackdrop then
    list:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    list:SetBackdropColor(HSQ.Skin:Role("panel", 0.97))
  end
  list.heads, list.rows = {}, {}
  list.note = W.Text(list, "", "GameFontDisableSmall")
  list.note:SetPoint("BOTTOMLEFT", list, "BOTTOMLEFT", 12, 8)
  list.note:SetPoint("RIGHT", list, "RIGHT", -12, 0)
  list.note:SetWordWrap(false)
  -- a click anywhere else closes the list (the text stays in the box)
  local catcher = CreateFrame("Button", nil, UIParent)
  catcher:SetAllPoints(UIParent)
  catcher:SetFrameStrata("DIALOG")
  catcher:SetFrameLevel(1)
  catcher:SetScript("OnClick", function() SearchBox:Dismiss() end)
  catcher:Hide()
  list.catcher = catcher
  list:SetFrameLevel(20)
  list:SetScript("OnShow", function() catcher:Show() end)
  list:SetScript("OnHide", function() catcher:Hide() end)
  list:Hide()
  self.list = list
  return list
end

local function headAt(list, i)
  local h = list.heads[i]
  if h then return h end
  h = W.Text(list, "", "GameFontNormalSmall")
  h:SetTextColor(HSQ.Skin:Role("chromeGold"))
  h:SetWordWrap(false)
  list.heads[i] = h
  return h
end

local function rowAt(list, i)
  local r = list.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, list)
  r:SetHeight(SearchBox.ROW_H)
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(HSQ.Skin:Role("highlight"))
  r.chosen = r:CreateTexture(nil, "BACKGROUND")
  r.chosen:SetAllPoints()
  r.chosen:SetColorTexture(HSQ.Skin:Role("highlight", 0.24))
  r.chosen:Hide()
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(22, 22)
  r.icon:SetPoint("LEFT", 8, 0)
  r.title = W.Text(r, "", "GameFontHighlight")
  r.title:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 1)
  r.title:SetPoint("RIGHT", r, "RIGHT", -44, 0)
  r.title:SetWordWrap(false)
  r.line = W.Text(r, "", "GameFontDisableSmall")
  r.line:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, -1)
  r.line:SetPoint("RIGHT", r, "RIGHT", -10, 0)
  r.line:SetWordWrap(false)
  r.right = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
  r.right:SetPoint("TOPRIGHT", r, "TOPRIGHT", -10, -4)
  r:SetScript("OnClick", function(self) SearchBox:Choose(self.index) end)
  r:SetScript("OnEnter", function(self)
    SearchBox:SetChoice(self.index)
    local d = self.data
    if not d then return end
    if d.member and W.MemberCard and W.MemberCard(self, d) then return end
    if d.kind == "item" and GameTooltip and GameTooltip.SetItemByID then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if pcall(GameTooltip.SetItemByID, GameTooltip, d.id) then GameTooltip:Show() return end
    end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(d.title or "", 1, 0.82, 0) -- fixed color: the game's own tooltip title gold
    if d.line and d.line ~= "" then GameTooltip:AddLine(d.line, 1, 1, 1, true) end -- fixed color: the game's own tooltip text
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function()
    if W.HideMemberCard then W.HideMemberCard() end
    if GameTooltip then GameTooltip:Hide() end
  end)
  list.rows[i] = r
  return r
end

-- The icon and title color of a result.
local function dress(r, d)
  r.icon:SetTexCoord(0, 1, 0, 1)
  r.title:SetTextColor(HSQ.Skin:Role("chromeText"))
  if d.kind == "member" then
    if HSQ.MemberCard and HSQ.MemberCard.ClassIcon then HSQ.MemberCard.ClassIcon(r.icon, d.class) end
    local cc = _G.RAID_CLASS_COLORS and d.class and _G.RAID_CLASS_COLORS[d.class]
    if cc then r.title:SetTextColor(cc.r, cc.g, cc.b) end -- fixed color: the member's class color
  elseif d.kind == "item" then
    local desc = HSQ.Items and HSQ.Items.Describe and HSQ.Items.Describe(d.id) or {}
    r.icon:SetTexture(desc.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    local q = desc.quality
    if q and C_Item and C_Item.GetItemQualityColor then
      local ok, cr, cg, cb = pcall(C_Item.GetItemQualityColor, q)
      if ok and type(cr) == "number" then r.title:SetTextColor(cr, cg, cb) end -- fixed color: the item's quality color
    end
  else
    r.icon:SetTexture(d.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
  end
end

-- Put the box (or the magnifier) in a main window's title bar. Called once,
-- when the window is built (UI/MainWindow.lua).
function SearchBox:Attach(mw)
  if self.attached == mw.frame or not mw.frame then return end
  self.attached, self.mw = mw.frame, mw
  local parts = mw.parts
  local holder = parts and parts.bar or mw.frame
  self.parts = parts
  local box = W.SearchBox(holder, parts and 220 or self.PLAIN_W, L["Search Hearthsquare"], function(text) SearchBox:Update(text) end)
  box:SetFrameLevel((holder:GetFrameLevel() or 1) + 5)
  box:SetMaxLetters(60)
  if box.SetAltArrowKeyMode then box:SetAltArrowKeyMode(false) end
  box:SetScript("OnEnterPressed", function() SearchBox:Choose() end)
  box:SetScript("OnEscapePressed", function() SearchBox:Close() end)
  box:SetScript("OnArrowPressed", function(_, key)
    if key == "UP" then SearchBox:Move(-1) elseif key == "DOWN" then SearchBox:Move(1) end
  end)
  box:SetScript("OnTabPressed", function() SearchBox:Move(IsShiftKeyDown and IsShiftKeyDown() and -1 or 1) end)
  box:HookScript("OnEditFocusGained", function() SearchBox:OnFocus() end)
  box:HookScript("OnEditFocusLost", function() SearchBox:OnBlur() end)
  self.box = box
  if parts then
    self.button = HSQ.Skin:SquareButton(holder, "search", self.BUTTON, function() SearchBox:OpenBox() end,
      L["Search Hearthsquare"], L["Find members, pages, settings, items and help."])
    self.button:SetFrameLevel((holder:GetFrameLevel() or 1) + 5)
    self.button:Hide()
    -- the Loot Atlas, one click away on every page (the user, 2026-12-04: "it
    -- could easily be overlooked, it needs its own place")
    self.atlas = HSQ.Skin:SquareButton(holder, "dungeon", self.BUTTON, function()
      if HSQ.LootBrowser then HSQ.LootBrowser:Toggle() end
    end, L["Loot Atlas"], L["Every dungeon boss by boss, and your loot lists. This button is on every page."])
    self.atlas:SetFrameLevel((holder:GetFrameLevel() or 1) + 5)
    mw.frame:HookScript("OnSizeChanged", function() SearchBox:Place() end)
    mw.frame:HookScript("OnShow", function() SearchBox:Place() end)
  else
    box:SetPoint("TOPRIGHT", mw.frame, "TOPRIGHT", -30, -2)
    box:SetHeight(20)
    self.mode = "box"
  end
  buildList(self, mw.frame)
  self:Place()
end

-- Fit the box between the title and the online count, or show the magnifier.
function SearchBox:Place()
  local parts, box = self.parts, self.box
  if not (parts and box) then return end
  if parts.hall then return HSQ.HallFrame:PlaceSearch(self) end
  local function sw(fs) return fs and fs.GetStringWidth and num(fs:GetStringWidth()) or 0 end
  local widths = {
    title = sw(parts.title), subtitle = sw(parts.subtitle), online = sw(parts.online),
    close = parts.close and num(parts.close:GetWidth()) or 32,
    gear = parts.gear and num(parts.gear:GetWidth()) or 0,
    extra = self.atlas and (self.BUTTON + 10) or 0,
  }
  local mode, width = SearchBox.Fit(parts.bar:GetWidth(), widths)
  if not num(parts.bar:GetWidth()) then mode, width = "box", 200 end
  self.mode, self.width = mode, width
  local anchor = parts.online or parts.gear or parts.close
  -- the Loot Atlas button sits between the search and the online count
  if self.atlas then
    self.atlas:ClearAllPoints()
    self.atlas:SetPoint("RIGHT", anchor, "LEFT", -10, 0)
    anchor = self.atlas
  end
  if mode == "box" then
    self.button:Hide()
    box:ClearAllPoints()
    box:SetPoint("RIGHT", anchor, "LEFT", -12, 0)
    box:SetWidth(width)
    box:Show()
  else
    self.button:ClearAllPoints()
    self.button:SetPoint("RIGHT", anchor, "LEFT", -10, 0)
    self.button:Show()
    -- the box opens over the title while it is in use
    box:ClearAllPoints()
    box:SetPoint("LEFT", parts.title, "LEFT", -4, -2)
    box:SetWidth(self.MAX_BOX)
    box:SetShown(self.overlay == true)
  end
end

-- The magnifier: show the box over the title and type in it.
function SearchBox:OpenBox()
  if not self.box then return end
  self.overlay = true
  self.box:Show()
  self.box:SetFocus()
end

---------------------------------------------------------------------------
-- Typing, the list and the keys
---------------------------------------------------------------------------
function SearchBox:OnFocus()
  self.focused = true
  if HSQ.Search then
    HSQ.Search:Prepare()
    -- the item names are read once, on first use, in slices; the list fills in when done
    HSQ.Search:IndexItems(function() if SearchBox.text then SearchBox:Update(SearchBox.text) end end)
  end
  if self.text and self.text ~= "" then self:Update(self.text) end
end

function SearchBox:OnBlur()
  self.focused = false
  -- a click on a row takes the focus first: wait a moment before closing
  local function later()
    if self.focused then return end
    if self.list then self.list:Hide() end
    if self.mode == "button" and (self.text or "") == "" then self.overlay = false; self.box:Hide() end
  end
  if C_Timer and C_Timer.After then C_Timer.After(0.2, later) else later() end
end

-- The text changed: find and show.
function SearchBox:Update(text)
  self.text = text or ""
  local list = self.list
  if not (list and HSQ.Search) then return end
  if not HSQ.Search.Enough(self.text) then
    self.result, self.choice = nil, nil
    list:Hide()
    return
  end
  local result = HSQ.Search:Find(self.text)
  self.result = result
  self.choice = result.total > 0 and 1 or nil
  self:Fill()
end

function SearchBox:Fill()
  local list, result = self.list, self.result
  if not (list and result) then return end
  local parts, height = SearchBox.Layout(result)
  local nh, nr = 0, 0
  for _, p in ipairs(parts) do
    if p.head then
      nh = nh + 1
      local h = headAt(list, nh)
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", list, "TOPLEFT", 12, -(p.y + 4))
      h:SetText(p.head.label)
      h:Show()
    else
      nr = nr + 1
      local r = rowAt(list, nr)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", list, "TOPLEFT", 4, -p.y)
      r:SetPoint("RIGHT", list, "RIGHT", -4, 0)
      r.index, r.data = p.index, p.row
      r.member = p.row.member -- (the kit's hover card reads it)
      dress(r, p.row)
      r.title:SetText(p.row.title or "")
      r.line:SetText(p.row.line or "")
      r.right:SetText(p.row.off and L["Off"] or "")
      r:Show()
    end
  end
  for i = nh + 1, #list.heads do list.heads[i]:Hide() end
  for i = nr + 1, #list.rows do list.rows[i]:Hide() end
  local note = ""
  if result.total == 0 then note = L["Nothing matches. Try another word."]
  elseif result.itemsPending then note = L["Still reading the item list"] end
  list.note:SetText(note)
  if result.total == 0 then height = 40 elseif note ~= "" then height = height + 16 end
  list.shownRows = nr
  list:SetHeight(height)
  list:ClearAllPoints()
  if self.mode == "button" then list:SetPoint("TOPLEFT", self.box, "BOTTOMLEFT", 0, -4)
  else list:SetPoint("TOPRIGHT", self.box, "BOTTOMRIGHT", 0, -4) end
  self:MarkChoice()
  list:Show()
end

function SearchBox:MarkChoice()
  local list = self.list
  if not list then return end
  for i = 1, list.shownRows or 0 do
    local r = list.rows[i]
    r.chosen:SetShown(r.index == self.choice)
  end
end

function SearchBox:SetChoice(index)
  if not (self.result and index) then return end
  self.choice = math.max(1, math.min(self.result.total, index))
  self:MarkChoice()
end

-- Up and Down: the chosen row, wrapping around.
function SearchBox:Move(delta)
  local result = self.result
  if not (result and result.total > 0) then return end
  local n = result.total
  self.choice = (((self.choice or 1) - 1 + delta) % n) + 1
  self:MarkChoice()
end

-- Open the chosen result (or the one given, or the first).
function SearchBox:Choose(index)
  local result = self.result
  local row = result and result.rows[index or self.choice or 1]
  if not row then return false end
  self:Close(true)
  return HSQ.Search:Open(row)
end

-- Close the list; the box empties and lets go of the keyboard.
function SearchBox:Close(clear)
  if self.list then self.list:Hide() end
  self.result, self.choice = nil, nil
  if self.box then
    if clear or (self.text or "") ~= "" then self.text = ""; self.box:SetText("") end
    self.box:ClearFocus()
    if self.mode == "button" then self.overlay = false; self.box:Hide() end
  end
  self.focused = false
end

-- A click outside: the list closes and the box lets go, the text stays.
function SearchBox:Dismiss()
  if self.list then self.list:Hide() end
  if self.box then self.box:ClearFocus() end
  self.focused = false
end

-- /hsq find <words>: the window opens with the box filled and the list down.
function SearchBox:Find(words)
  local MW = HSQ.MainWindow
  if not MW then return end
  if not (MW.frame and MW.frame:IsShown()) then MW:Show() end
  if not self.box then return end
  if self.mode == "button" then self.overlay = true; self.box:Show() end
  words = Util.Trim(tostring(words or ""))
  self.text = words
  self.box:SetText(words)
  self.box:SetFocus()
  if not self.focused then self:OnFocus() end -- (the game calls it from SetFocus)
end

HSQ:RegisterSlash("find", function(rest) SearchBox:Find(rest) end, L["search members, pages, settings, items and help"])
