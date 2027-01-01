-- The main Hearthsquare window (List view): a Blizzard-style frame with the
-- sections listed on the left and the open section on the right.
-- Town view (the town hub) comes in Phase 6 and opens the same sections.
local _, HSQ = ...
local MainWindow = HSQ:NewModule("MainWindow")
local W, L, Settings, Theme = HSQ.Widgets, HSQ.L, HSQ.Settings, HSQ.Theme

local NAV_WIDTH = 196
local MIN_W, MIN_H, MAX_W, MAX_H = 900, 600, 2200, 1400
local SIZE_VERSION = 2 -- bump to reset everyone's saved window size once

-- Default size: big, about 80% of the screen (Hearthsquare's UI units).
function MainWindow.DefaultSize()
  local sw = (UIParent and UIParent:GetWidth()) or 1600
  local sh = (UIParent and UIParent:GetHeight()) or 900
  local w = math.floor(math.max(MIN_W, math.min(1400, sw * 0.80)))
  local h = math.floor(math.max(MIN_H, math.min(900, sh * 0.82)))
  return w, h
end

-- Saved size (or the default), always inside the screen.
local function windowSize()
  local w = HSQ.DB.char.window
  if w.sizeVersion ~= SIZE_VERSION then
    w.width, w.height, w.point = nil, nil, nil
    w.sizeVersion = SIZE_VERSION
  end
  local dw, dh = MainWindow.DefaultSize()
  local sw = (UIParent and UIParent:GetWidth()) or 1600
  local sh = (UIParent and UIParent:GetHeight()) or 900
  return math.min(math.max(w.width or dw, MIN_W), sw), math.min(math.max(w.height or dh, MIN_H), sh)
end

local sections, sectionOrder = {}, {}

-- section = { id, label, line (one-line function), icon, order, right (optional),
--             build = function(page) end, onShow = function(page) end }
function MainWindow:RegisterSection(s)
  if not sections[s.id] then sectionOrder[#sectionOrder + 1] = s.id end
  sections[s.id] = s
  table.sort(sectionOrder, function(a, b) return (sections[a].order or 50) < (sections[b].order or 50) end)
  if self.frame then self:RebuildNav() end
end

Settings:Define({
  key = "uiScale", category = "general", type = "range", min = 0.7, max = 1.3, step = 0.05, default = 1.0,
  label = "Window size",
  help = "Makes the Hearthsquare window bigger or smaller. 1.0 is normal size.",
  format = function(v) return string.format("%.2f", v) end,
  onChange = function(v) if MainWindow.frame then MainWindow.frame:SetScale(v) end end,
})

---------------------------------------------------------------------------
-- Building the frame
---------------------------------------------------------------------------
local function savePosition(f)
  local point, _, relPoint, x, y = f:GetPoint(1)
  local w = HSQ.DB.char.window
  w.point, w.relPoint, w.x, w.y = point, relPoint, x, y
  w.width, w.height = f:GetWidth(), f:GetHeight()
end

MainWindow.SavePosition = savePosition

local function makeCrest(f)
  -- Center the crest exactly on the template's own portrait spot (inside the
  -- round ring), whatever size the game makes it. The template's portrait is
  -- made invisible, and ours is drawn on the frame itself so the ring stays on top.
  local container = type(f.PortraitContainer) == "table" and f.PortraitContainer or nil
  local portrait = (container and type(container.portrait) == "table" and container.portrait)
    or (type(f.portrait) == "table" and f.portrait) or nil
  local anchor
  if portrait then
    portrait:SetAlpha(0)
    anchor = portrait
  else
    -- no template portrait found: use a fixed spot in the top-left ring
    anchor = f:CreateTexture(nil, "BACKGROUND")
    anchor:SetSize(60, 60)
    anchor:SetPoint("TOPLEFT", f, "TOPLEFT", -6, 7)
  end
  local size = math.floor(math.min(anchor:GetWidth() or 0, anchor:GetHeight() or 0))
  if size <= 0 then size = 58 end
  return Theme:NewCrest(f, anchor, size, "BORDER", true)
end

-- Our gold icons for each section in the Hearthsquare look.
MainWindow.SECTION_ICONS = {
  square = "house", tavern = "tankard", records = "book", townhall = "townhall", officers = "quill",
  rights = "crown", warroom = "swords", loot = "chest", lootatlas = "dungeon", barracks = "helmet", treasury = "coins",
  artisans = "hammer", gate = "map", heroes = "trophy", watchtower = "tower", friends = "handshake",
  settings = "gear", storage = "crate", about = "guidebook",
}

-- One short phrase per hall, shown in small text under its name when the window is
-- wide and the rows are tall enough (never at the smallest window).
MainWindow.NAV_HINTS = {
  square = "News and tonight's raid", tavern = "Who is online, guild chat", games = "Deathroll and Checkers",
  friends = "Friends and their pages", records = "Roster and census", townhall = "News, ranks, guild info",
  warroom = "Raids, events, teams", loot = "Reserves and loot rules", lootatlas = "Dungeons, bosses, loot lists",
  barracks = "Bounties, contracts, PvP",
  treasury = "Bank, Crowns, store", artisans = "Crafters and orders", gate = "Plans, finder, wishlists",
  heroes = "Titles and boards", watchtower = "Where guildmates are", officers = "Tasks, trials, invites",
  rights = "Who may do what", settings = "Options for Hearthsquare", storage = "Memory and disk use",
  about = "Credits and data sources",
}
MainWindow.NAV_HINT_MIN_WIDTH = 1150 -- the window must be at least this wide
MainWindow.NAV_HINT_MIN_ROW = 30     -- and each row at least this tall

-- true when the second line under each hall's name is shown
function MainWindow:NavHintsOn(rowHeight)
  local w = self.frame and self.frame.GetWidth and self.frame:GetWidth()
  return type(w) == "number" and w >= MainWindow.NAV_HINT_MIN_WIDTH
    and type(rowHeight) == "number" and rowHeight >= MainWindow.NAV_HINT_MIN_ROW
end

local function skinned() return HSQ.Skin and HSQ.Skin:Enabled() end

local function commonSetup(f)
  HSQ.Widgets.Stack(f)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetResizable(true)
  if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
  elseif f.SetMinResize then f:SetMinResize(MIN_W, MIN_H) end
  local w = HSQ.DB.char.window
  f:SetSize(windowSize())
  if w.point then f:SetPoint(w.point, UIParent, w.relPoint or w.point, w.x or 0, w.y or 0)
  else f:SetPoint("CENTER") end
  f:SetScale(Settings:Get("uiScale"))
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(22, 22)
  grip:SetPoint("BOTTOMRIGHT", -8, 8)
  grip:SetFrameLevel(f:GetFrameLevel() + 20)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing(); savePosition(f) end)
  table.insert(UISpecialFrames, "HearthsquareFrame")
end

MainWindow.CommonSetup = commonSetup -- (the new look's frame, UI/HallFrame.lua, starts the same way)

-- The Hearthsquare look: leather and gold chrome, gold-icon menu, parchment page.
function MainWindow:BuildSkinned()
  local Skin = HSQ.Skin
  local f = CreateFrame("Frame", "HearthsquareFrame", UIParent)
  self.frame = f
  commonSetup(f)
  local parts = Skin:Window(f, { title = "Hearthsquare", gear = function() MainWindow:Open("settings") end })
  self.parts = parts
  -- drag by the title bar
  parts.bar:EnableMouse(true)
  parts.bar:RegisterForDrag("LeftButton")
  parts.bar:SetScript("OnDragStart", function() f:StartMoving() end)
  parts.bar:SetScript("OnDragStop", function() f:StopMovingOrSizing(); savePosition(f) end)
  -- Hearthsquare's own crest (a gold house with a hearth fire, on a round crimson medallion) fills the logo square
  local ownCrest = Skin:Path("crest")
  if ownCrest then
    parts.logo.icon:SetTexture(ownCrest)
    parts.logo.icon:SetSize(36, 36)
  end
  -- Guild Theme crest sits centered in the logo square
  self.crest = Theme:NewCrest(parts.logo, parts.logo, 30, "ARTWORK", true)

  local nav = CreateFrame("Frame", nil, parts.content)
  nav:SetPoint("TOPLEFT", 2, -4)
  nav:SetPoint("BOTTOMLEFT", 2, 4)
  nav:SetWidth(NAV_WIDTH)
  self.nav = nav
  HSQ.Help:Anchor("main.menu", nav)
  -- re-fit the menu rows whenever the window is resized
  local lastH, lastWide = 0, false
  nav:SetScript("OnSizeChanged", function(_, _, h)
    local wide = MainWindow:NavHintsOn(MainWindow.navStep and MainWindow.navStep - 4)
    if (h and math.abs(h - lastH) >= 4) or wide ~= lastWide then lastH, lastWide = h or lastH, wide; MainWindow:RebuildNav() end
  end)
  self.navButtons = {}

  local divider = f:CreateTexture(nil, "ARTWORK")
  divider:SetWidth(3)
  divider:SetPoint("TOPLEFT", nav, "TOPRIGHT", 6, 2)
  divider:SetPoint("BOTTOMLEFT", nav, "BOTTOMRIGHT", 6, -2)
  divider:SetColorTexture(HSQ.Skin:Role("chromeLine", 0.5))
  if divider.SetAtlas then pcall(divider.SetAtlas, divider, "gold-divider") end
  self.divider = divider

  local pageArea = CreateFrame("Frame", nil, parts.content)
  pageArea:SetPoint("TOPLEFT", nav, "TOPRIGHT", 14, 0)
  pageArea:SetPoint("BOTTOMRIGHT", parts.content, "BOTTOMRIGHT", -2, 2)
  Skin:Page(pageArea)
  self.pageArea = pageArea
  local content = CreateFrame("Frame", nil, pageArea)
  content:SetPoint("TOPLEFT", 18, -14)
  content:SetPoint("BOTTOMRIGHT", -16, 18) -- the same breathing room at the bottom as at the sides
  self.content = content
  self.pages = {}

  f:SetScript("OnShow", function() MainWindow:OnShown() end)
  f:SetScript("OnHide", function() MainWindow.open = false; HSQ.PlaySound(851) end)
  f:Hide()
  self:RebuildNav()
  self:ApplyTheme()
  self:UpdateStatus()
  self:SetupGamePad()
  if HSQ.SearchBox then HSQ.SearchBox:Attach(self) end -- the search box in the title bar (UI/SearchBox.lua)
  HSQ:On("THEME_CHANGED", function() MainWindow:ApplyTheme() end)
  HSQ:On("RIGHTS_CHANGED", function() MainWindow:Stale(true, false) end)
  HSQ:On("ROSTER_UPDATED", function() MainWindow:OnRoster() end)
end

---------------------------------------------------------------------------
-- Roster events arrive every few seconds in a big guild. The menu depends
-- only on my own rank, and the "online" line is only seen while the window
-- is open: so nothing is redrawn while it is closed, and the menu is rebuilt
-- only when my rank (or the rights setup) changed.
---------------------------------------------------------------------------
function MainWindow:Stale(nav, status)
  if nav then self.navStale = true end
  if status then self.statusStale = true end
  if self.open then self:Refresh() end
end

function MainWindow:OnRoster()
  self:Stale(HSQ.Members:MyRank() ~= self.navRank, true)
end

-- Catch up on what was skipped while the window was closed.
function MainWindow:Refresh()
  if not self.frame then return end
  if self.navStale then self:RebuildNav() end
  if self.statusStale then
    self.statusStale = nil
    self:UpdateStatus()
  end
end

function MainWindow:OnShown()
  HSQ.Widgets.Front(self.frame)
  self.open = true
  self:Refresh()
end

-- Title-bar guild name and the status bar line.
function MainWindow:UpdateStatus()
  local parts = self.parts
  if not parts then return end
  if self.hall then
    self.statusStale = nil
    return HSQ.HallFrame:Status(self)
  end
  local guild = HSQ.DB:GuildKey()
  parts:SetSubtitle(guild or L["Your guild's home"])
  self.statusStale = nil
  -- Members keeps both counts up to date; no need to walk the roster here
  local online, total = HSQ.Members:OnlineCount(), HSQ.Members.count or 0
  -- who's online sits small in the title bar; the version is in the logo's tooltip
  local text = guild and (W.ONLINE_DOT .. string.format(L["%d of %d guildmates online"], online, total)) or L["Not in a guild"]
  if parts.online then parts.online:SetText(text) end
  if parts.statusLeft then parts.statusLeft:SetText(text) end
  if not parts.logoTip then
    parts.logoTip = true
    parts.logo:EnableMouse(true)
    W.AttachHelp(parts.logo, "Hearthsquare " .. tostring(HSQ.version), L["Your guild's home"])
  end
end

function MainWindow:Build()
  if skinned() then
    -- the new look has its own frame; Classic keeps the one below
    if HSQ.HallFrame and HSQ.NewLook:On() then return self:BuildHall() end
    return self:BuildSkinned()
  end
  local f = CreateFrame("Frame", "HearthsquareFrame", UIParent, "ButtonFrameTemplate")
  self.frame = f
  if _G.ButtonFrameTemplate_HideButtonBar then pcall(_G.ButtonFrameTemplate_HideButtonBar, f) end
  HSQ.Widgets.Stack(f)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetResizable(true)
  if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
  elseif f.SetMinResize then f:SetMinResize(MIN_W, MIN_H) end

  if f.SetTitle then f:SetTitle("Hearthsquare")
  elseif type(f.TitleText) == "table" then f.TitleText:SetText("Hearthsquare") end

  local w = HSQ.DB.char.window
  f:SetSize(windowSize())
  if w.point then f:SetPoint(w.point, UIParent, w.relPoint or w.point, w.x or 0, w.y or 0)
  else f:SetPoint("CENTER") end
  f:SetScale(Settings:Get("uiScale"))

  -- drag by the title area
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePosition(self) end)

  -- resize grip
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(22, 22)
  grip:SetPoint("BOTTOMRIGHT", -4, 4)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing(); savePosition(f) end)

  -- Escape closes it
  table.insert(UISpecialFrames, "HearthsquareFrame")

  self.crest = makeCrest(f)

  -- left: navigation
  local inset = (type(f.Inset) == "table") and f.Inset or f
  local nav = CreateFrame("Frame", nil, f)
  nav:SetPoint("TOPLEFT", inset, "TOPLEFT", 6, -6)
  nav:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 6, 6)
  nav:SetWidth(NAV_WIDTH)
  self.nav = nav
  HSQ.Help:Anchor("main.menu", nav)
  self.navButtons = {}

  local divider = HSQ.Util.Crisp(f:CreateTexture(nil, "ARTWORK"))
  divider:SetWidth(1)
  divider:SetPoint("TOPLEFT", nav, "TOPRIGHT", 4, 0)
  divider:SetPoint("BOTTOMLEFT", nav, "BOTTOMRIGHT", 4, 0)
  divider:SetColorTexture(Theme:Color("trim"))
  divider:SetAlpha(0.25)
  self.divider = divider

  -- right: the open section
  local content = CreateFrame("Frame", nil, f)
  content:SetPoint("TOPLEFT", nav, "TOPRIGHT", 14, 0)
  content:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -8, 6)
  self.content = content
  self.pages = {}

  f:SetScript("OnShow", function() MainWindow:OnShown() end)
  f:SetScript("OnHide", function() MainWindow.open = false; HSQ.PlaySound(851) end)
  f:Hide()

  self:RebuildNav()
  self:ApplyTheme()
  self:SetupGamePad()
  if HSQ.SearchBox then HSQ.SearchBox:Attach(self) end -- the search box at the top right (UI/SearchBox.lua)
  HSQ:On("THEME_CHANGED", function() MainWindow:ApplyTheme() end)
  HSQ:On("RIGHTS_CHANGED", function() MainWindow:Stale(true, false) end)
  HSQ:On("ROSTER_UPDATED", function() MainWindow:OnRoster() end)
end

function MainWindow:ApplyTheme()
  if not self.frame then return end
  Theme:ApplyCrest(self.crest)
  if self.parts then
    -- Guild Theme on: the guild crest; off: Hearthsquare's gold house logo
    local guild = Theme:UsingGuildTheme()
    self.parts.logo.icon:SetShown(not guild)
    for _, t in pairs(self.crest) do if type(t) == "table" and t.SetShown and t ~= self.crest.icon then t:SetShown(guild) end end
    self.crest.icon:SetShown(false)
  end
  if not self.parts then self.divider:SetColorTexture(Theme:Color("trim")) end
  for _, b in ipairs(self.navButtons) do b:UpdateLook() end
  for id, page in pairs(self.pages) do
    if page.header and not self.parts then page.header:SetTextColor(Theme:Color("heading")) end
    local s = sections[id]
    if s and s.onTheme then HSQ.SafeCall(s.onTheme, page) end
  end
end

---------------------------------------------------------------------------
-- Navigation list
---------------------------------------------------------------------------
-- A gold divider that fades out at both ends. Never snapped to the pixel grid,
-- so it can't vanish at some UI scales (a plain 1-pixel line did on some rows).
local function navDivider(parent)
  local d = CreateFrame("Frame", nil, parent)
  d:SetHeight(2)
  local function half(point, from, to)
    local t = d:CreateTexture(nil, "ARTWORK")
    t:SetPoint("TOP"); t:SetPoint("BOTTOM")
    t:SetPoint(point)
    t:SetPoint(point == "LEFT" and "RIGHT" or "LEFT", d, "CENTER")
    t:SetColorTexture(1, 1, 1, 1)
    if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false); t:SetTexelSnappingBias(0) end
    if t.SetGradient and _G.CreateColor then
      pcall(t.SetGradient, t, "HORIZONTAL", _G.CreateColor(unpack(from)), _G.CreateColor(unpack(to)))
    else
      t:SetColorTexture(0.86, 0.66, 0.30, 0.45) -- fixed color: gold fade of the nav divider on the dark window
    end
    return t
  end
  local edge, mid = { 0.86, 0.66, 0.30, 0 }, { 0.95, 0.76, 0.38, 0.6 } -- fixed color: gold fade of the nav divider on the dark window
  d.left = half("LEFT", edge, mid)
  d.right = half("RIGHT", mid, edge)
  return d
end
MainWindow.NavDivider = navDivider

local function skinnedNavButton(parent)
  local Skin = HSQ.Skin
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(34)
  b.plate = Skin:Plate(b, "plate-crimson", "BACKGROUND")
  b.plate:SetShown(false)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(20, 20)
  b.icon:SetPoint("LEFT", 10, 0)
  b.label = W.Text(b, "", "GameFontNormal")
  b.label:SetPoint("LEFT", b.icon, "RIGHT", 10, 0)
  b.label:SetPoint("RIGHT", -6, 0)
  b.label:SetWordWrap(false)
  -- the line under this button (centered in the gap before the next one)
  b.sep = navDivider(b)
  b.sep:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 8, 0)
  b.sep:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", -8, 0)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 2, -2); hl:SetPoint("BOTTOMRIGHT", -2, 2)
  hl:SetColorTexture(HSQ.Skin:Role("buttonHover", 0.10))
  function b:UpdateLook()
    self.plate:SetShown(self.isSelected and true or false)
    if self.isSelected then self.label:SetTextColor(1, 0.96, 0.88) else self.label:SetTextColor(HSQ.Skin:Role("chromeGold")) end -- fixed color: the picked label is the brightest tone on the dark window
  end
  return b
end

local function navButton(parent)
  if skinned() then return skinnedNavButton(parent) end
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(28)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(20, 20)
  b.icon:SetPoint("LEFT", 6, 0)
  b.label = W.Text(b, "", "GameFontNormal")
  b.label:SetPoint("LEFT", b.icon, "RIGHT", 8, 0)
  b.label:SetPoint("RIGHT", -4, 0)
  b.label:SetWordWrap(false)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
  hl:SetBlendMode("ADD")
  b.selected = b:CreateTexture(nil, "BACKGROUND")
  b.selected:SetAllPoints()
  b.selected:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
  b.selected:SetBlendMode("ADD")
  b.selected:Hide()
  function b:UpdateLook()
    if self.isSelected then
      self.selected:Show()
      self.selected:SetVertexColor(Theme:Color("accent"))
      self.label:SetTextColor(1, 1, 1)
    else
      self.selected:Hide()
      self.label:SetTextColor(Theme:Color("heading"))
    end
  end
  return b
end

function MainWindow:RebuildNav()
  if not self.frame then return end
  self.navStale = nil
  self.navRank = HSQ.Members:MyRank()
  self.navBuilds = (self.navBuilds or 0) + 1 -- counted so tests can see the menu is not rebuilt needlessly
  if self.hall then
    HSQ.HallFrame:Rebuild(self)
    return self:LeaveClosedHall()
  end
  local visible = {}
  for _, id in ipairs(sectionOrder) do
    local s = sections[id]
    if not s.right or HSQ.Permissions:Can(s.right) then visible[#visible + 1] = s end
  end
  -- rows share the menu's height so every section fits (Hearthsquare look)
  local step = self.parts and 36 or 30
  if self.parts then
    local avail = self.nav:GetHeight() or 0
    if avail > 0 and #visible > 0 then step = math.max(20, math.min(36, math.floor(avail / #visible))) end
  end
  self.navStep = step
  for i, s in ipairs(visible) do
    local b = self.navButtons[i]
    if not b then
      b = navButton(self.nav)
      self.navButtons[i] = b
    end
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", self.nav, "TOPLEFT", 0, -(i - 1) * step)
    b:SetPoint("RIGHT", self.nav, "RIGHT", 0, 0)
    if self.parts then
      b:SetHeight(step - 4)
      b.sep:ClearAllPoints()
      b.sep:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 8, -1)
      b.sep:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", -8, -1)
      b.sep:SetShown(i < #visible)
      local small = step < 28
      b.icon:SetSize(small and 16 or 20, small and 16 or 20)
      b.label:SetFontObject(HSQ.Skin:Font(b, small and "GameFontNormalSmall" or "GameFontNormal"))
      -- the second line: what is in this hall
      local hint = MainWindow.NAV_HINTS[s.id]
      if not b.sub then
        b.sub = W.Text(b, "", "GameFontHighlightSmall")
        b.sub:SetWordWrap(false)
        b.sub:SetTextColor(0.78, 0.72, 0.60) -- fixed color: quiet hint under a nav label on the dark window
      end
      b.label:ClearAllPoints()
      if hint and self:NavHintsOn(step - 4) then
        b.label:SetPoint("TOPLEFT", b, "TOPLEFT", 40, -4)
        b.label:SetPoint("RIGHT", b, "RIGHT", -6, 0)
        b.sub:ClearAllPoints()
        b.sub:SetPoint("TOPLEFT", b.label, "BOTTOMLEFT", 0, -1)
        b.sub:SetPoint("RIGHT", b, "RIGHT", -6, 0)
        b.sub:SetText(L[hint])
        b.sub:Show()
      else
        b.label:SetPoint("LEFT", b.icon, "RIGHT", 10, 0)
        b.label:SetPoint("RIGHT", b, "RIGHT", -6, 0)
        b.sub:Hide()
      end
    end
    b.sectionId = s.id
    b.icon:SetTexture(self.parts and HSQ.Skin:IconPath(MainWindow.SECTION_ICONS[s.id] or "") or s.icon)
    if self.parts then b.icon:SetTexCoord(0, 1, 0, 1) end
    b.label:SetText(L[s.label])
    b:SetScript("OnClick", function() MainWindow:Open(s.id) end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(L[s.label], 1, 0.82, 0)
      GameTooltip:AddLine(L[s.line], 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b.isSelected = (s.id == self.current)
    b:UpdateLook()
    if HSQ.FeatureCover then HSQ.FeatureCover:Nav(b, s.id) end -- a switched-off feature's entry stays, dimmed
    b:Show()
  end
  for i = #visible + 1, #self.navButtons do self.navButtons[i]:Hide() end
  self:LeaveClosedHall()
end

-- If the open section is no longer allowed (rank changed), go home.
function MainWindow:LeaveClosedHall()
  if self.current and sections[self.current] and sections[self.current].right
    and not HSQ.Permissions:Can(sections[self.current].right) then
    self:Open(sectionOrder[1])
  end
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
function MainWindow:Page(id)
  local page = self.pages[id]
  if page then return page end
  local s = sections[id]
  page = CreateFrame("Frame", nil, self.content)
  page:SetAllPoints()
  if self.hall then
    HSQ.HallFrame:PageParts(page, s, id)
  elseif self.parts then
    page.header = page:CreateFontString(nil, "OVERLAY")
    page.header:SetFontObject("HSQPageTitleFont")
    page.header:SetText(L[s.label])
    page.header:SetPoint("TOPLEFT", 2, -2)
    page.subheader = W.Text(page, L[s.line], "GameFontDisableSmall")
    page.subheader:SetPoint("TOPLEFT", page.header, "BOTTOMLEFT", 2, -3)
    page.rule = HSQ.Skin:Rule(page, true)
    page.rule:SetPoint("TOPLEFT", page.subheader, "BOTTOMLEFT", -2, -6)
    page.rule:SetPoint("RIGHT", page, "RIGHT", -4, 0)
    page.body = CreateFrame("Frame", nil, page)
    page.body:SetPoint("TOPLEFT", page.rule, "BOTTOMLEFT", 2, -10)
    page.body:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
  else
    page.header = W.Header(page, L[s.label])
    page.header:SetPoint("TOPLEFT", 2, -2)
    page.subheader = W.Text(page, L[s.line], "GameFontHighlightSmall")
    page.subheader:SetPoint("TOPLEFT", page.header, "BOTTOMLEFT", 0, -4)
    page.subheader:SetTextColor(Theme:Color("muted"))
    page.body = CreateFrame("Frame", nil, page)
    page.body:SetPoint("TOPLEFT", page.subheader, "BOTTOMLEFT", 0, -12)
    page.body:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
  end
  -- the page helper's question mark, at the right end of the header (UI/HelpPanel.lua)
  if HSQ.HelpPanel then page.help = HSQ.HelpPanel:PageMark(page) end
  page.body.sectionId = id -- (UI/FeaturesPage.lua covers a switched-off feature's tab by it)
  if s.build then HSQ.SafeCall(s.build, page.body, page) end
  page:Hide()
  self.pages[id] = page
  return page
end

function MainWindow:Open(id)
  -- (Hearthsquare Loot runs the loot: its window opens instead, this one stays on its page)
  if id == "loot" and HSQ:OpenLoot() then return end
  if not self.frame then self:Build() end
  local s = sections[id]
  if not s or (s.right and not HSQ.Permissions:Can(s.right)) then id = sectionOrder[1]; s = sections[id] end
  for pid, p in pairs(self.pages) do if pid ~= id then p:Hide() end end
  local page = self:Page(id)
  if self.hall then HSQ.HallFrame:Shown(self, id) end
  page:Show()
  self.current = id
  HSQ.DB.char.lastSection = id
  -- a switched-off feature's section shows one card instead of its content (UI/FeaturesPage.lua)
  local off = HSQ.FeatureCover and HSQ.FeatureCover:Section(page, id)
  if s.onShow and not off then HSQ.SafeCall(s.onShow, page.body, page) end
  for _, b in ipairs(self.navButtons) do
    b.isSelected = (b.sectionId == id)
    b:UpdateLook()
  end
  if self.hall then HSQ.HallFrame:Mark(id) end
  if not self.frame:IsShown() then self:Show() else self.open = true end
  if HSQ.Help then HSQ.Help:Changed() end
end

function MainWindow:Show()
  if not self.frame then self:Build() end
  local start = debugprofilestop and debugprofilestop()
  self.frame:Show()
  self:OnShown()
  HSQ.PlaySound(850)
  if not self.current then
    local last = HSQ.DB.char.lastSection
    self:Open((last == "loot" and HSQ.lootAddon) and sectionOrder[1] or last or sectionOrder[1])
  elseif sections[self.current] and sections[self.current].onShow
    and not (HSQ.FeatureCover and HSQ.FeatureCover:Section(self.pages[self.current], self.current)) then
    HSQ.SafeCall(sections[self.current].onShow, self.pages[self.current].body, self.pages[self.current])
  end
  if start then HSQ.Perf.lastOpenMs = debugprofilestop() - start end
end

---------------------------------------------------------------------------
-- Controller support: D-pad up/down moves between sections, left/right (or
-- the shoulder buttons) between tabs, B closes. Only while a controller is on.
---------------------------------------------------------------------------
function MainWindow:PadMove(delta)
  local list = self:VisibleSections()
  local idx = 1
  for i, s in ipairs(list) do if s.id == self.current then idx = i end end
  idx = ((idx - 1 + delta) % #list) + 1
  self:Open(list[idx].id)
end

function MainWindow:PadTab(delta)
  local page = self.current and self.pages[self.current]
  local bar = page and page.body and page.body.tabs
  if not bar or not bar.buttons or #bar.buttons == 0 then return end
  local idx = 1
  for i, b in ipairs(bar.buttons) do if b.key == bar.selected then idx = i end end
  idx = ((idx - 1 + delta) % #bar.buttons) + 1
  bar:Select(bar.buttons[idx].key)
end

local PAD = {
  PADDUP = function() MainWindow:PadMove(-1) end, PADDDOWN = function() MainWindow:PadMove(1) end,
  PADDLEFT = function() MainWindow:PadTab(-1) end, PADDRIGHT = function() MainWindow:PadTab(1) end,
  PADLSHOULDER = function() MainWindow:PadTab(-1) end, PADRSHOULDER = function() MainWindow:PadTab(1) end,
  PAD2 = function() MainWindow.frame:Hide() end,
}

function MainWindow:SetupGamePad()
  local f = self.frame
  if not (f.EnableGamePadButton and C_GamePad and C_GamePad.IsEnabled) then return end
  local function update()
    local ok, on = pcall(C_GamePad.IsEnabled)
    f:EnableGamePadButton(ok and on and f:IsShown() or false)
  end
  f:SetScript("OnGamePadButtonDown", function(_, button)
    local fn = PAD[button]
    if fn then fn() end
  end)
  f:HookScript("OnShow", update)
  f:HookScript("OnHide", function() f:EnableGamePadButton(false) end)
  HSQ:OnWoW("GAME_PAD_ACTIVE_CHANGED", update)
  update()
end

-- Sections this player may open, in order.
function MainWindow:VisibleSections()
  local out = {}
  for _, id in ipairs(sectionOrder) do
    local s = sections[id]
    if not s.right or HSQ.Permissions:Can(s.right) then out[#out + 1] = s end
  end
  return out
end

function MainWindow:Toggle()
  if not HSQ.ready then return end
  if self.frame and self.frame:IsShown() then self.frame:Hide() else self:Show() end
end

HSQ:RegisterSlash("settings", function() MainWindow:Open("settings") end, L["open settings"])
