-- The page helper on screen: the round gold question mark (in every page's
-- header and in the title bar of the pop-up windows), the small gold dot on
-- pages not read yet, the info panel that opens inside the window at its right
-- side, the list of all help, the first-time hint and /hsq help.
-- Design: docs/SCREENS-PLAN.md, C1, C2 and C4. The walkthrough is UI/HelpTour.lua.
local _, HSQ = ...
local HelpPanel = HSQ:NewModule("HelpPanel")
local W, L, Help = HSQ.Widgets, HSQ.L, HSQ.Help

local PANEL_W, MARK_SIZE, PAD = 320, 24, 14
local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- a soft white disc
local DOT = "\194\183"

HelpPanel.marks = {}   -- every question mark built
HelpPanel.open = false -- the panel is on show
HelpPanel.key = nil    -- the help key it shows
HelpPanel.mode = nil   -- "info", "none" (no texts yet) or "index"
HelpPanel.pinned = false

local function skinned() return HSQ.Skin and HSQ.Skin:Enabled() end
local function num(v) return type(v) == "number" and v or nil end

---------------------------------------------------------------------------
-- Art: one function per piece. The painted icons (art batch S1: help,
-- guidebook, footprints) are used when the painted look is on; without them
-- each piece is made from what the game has.
---------------------------------------------------------------------------
local function painted(name)
  return skinned() and HSQ.Skin:IconPath(name) or nil
end

-- The question mark medallion: the painted gold coin, or a gold ring, a dark
-- red middle and a gold "?".
function HelpPanel.MarkArt(b)
  local coin = painted("help")
  if coin then
    local art = b:CreateTexture(nil, "ARTWORK")
    art:SetTexture(coin); art:SetAllPoints()
    local over = b:CreateTexture(nil, "HIGHLIGHT")
    over:SetTexture(coin); over:SetAllPoints(); over:SetBlendMode("ADD"); over:SetAlpha(0.35)
    b.art = art
    return
  end
  local ring = b:CreateTexture(nil, "BACKGROUND")
  ring:SetTexture(DISC); ring:SetAllPoints(); ring:SetVertexColor(HSQ.Skin:Role("thumb", 1))
  local fill = b:CreateTexture(nil, "BORDER")
  fill:SetTexture(DISC)
  fill:SetPoint("TOPLEFT", 2, -2); fill:SetPoint("BOTTOMRIGHT", -2, 2)
  fill:SetVertexColor(0.36, 0.09, 0.05) -- fixed color: the dark red middle of the hand-drawn medallion
  local q = b:CreateFontString(nil, "OVERLAY")
  q:SetFont(HSQ.Skin:TitleFont(), 17, "")
  q:SetTextColor(1, 0.85, 0.40) -- fixed color: the gold question mark of the hand-drawn medallion
  q:SetPoint("CENTER", 1, 0)
  q:SetText("?")
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetTexture(DISC); hl:SetAllPoints(); hl:SetVertexColor(1, 0.9, 0.55); hl:SetBlendMode("ADD"); hl:SetAlpha(0.3) -- fixed color: warm light over the medallion
  b.ring, b.fill, b.q = ring, fill, q
end

-- The guide book mark beside the panel's title.
function HelpPanel.BookArt()
  return painted("guidebook") or (HSQ.Skin and HSQ.Skin:IconPath("book")) or "Interface\\Icons\\INV_Misc_Book_09"
end

-- The footprints mark on the Tutorial button.
function HelpPanel.StepsArt()
  return painted("footprints") or (HSQ.Skin and HSQ.Skin:IconPath("compass")) or "Interface\\Icons\\INV_Misc_Map_01"
end

-- The bubble's pointer: a small turned square in the bubble's colour.
function HelpPanel.PointerArt(tex)
  if skinned() then tex:SetColorTexture(HSQ.Skin:Role("paper")) else tex:SetColorTexture(HSQ.Skin:Role("panel", 1)) end
  tex:SetSize(14, 14)
  if tex.SetRotation then pcall(tex.SetRotation, tex, math.pi / 4) end
end

-- The unread dot on the question mark.
function HelpPanel.DotArt(tex)
  tex:SetTexture(DISC)
  tex:SetVertexColor(1, 0.80, 0.20) -- fixed color: the unread dot is always gold
  tex:SetSize(9, 9)
end

---------------------------------------------------------------------------
-- The question mark
---------------------------------------------------------------------------
-- keyFn() gives the help key; hostFn() the frame the panel opens inside.
function HelpPanel:Mark(parent, keyFn, hostFn)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(MARK_SIZE, MARK_SIZE)
  b.isHelpMark = true
  b.keyFn, b.hostFn = keyFn, hostFn
  HelpPanel.MarkArt(b)
  b.glow = b:CreateTexture(nil, "BACKGROUND", nil, -8)
  local glow = HSQ.Skin and HSQ.Skin:Path("glow")
  if glow then b.glow:SetTexture(glow) else b.glow:SetTexture(DISC); b.glow:SetVertexColor(HSQ.Skin:Role("chromeLine", 1)) end
  b.glow:SetBlendMode("ADD")
  b.glow:SetPoint("TOPLEFT", -10, 10); b.glow:SetPoint("BOTTOMRIGHT", 10, -10)
  b.glow:Hide()
  b.dot = b:CreateTexture(nil, "OVERLAY", nil, 2)
  HelpPanel.DotArt(b.dot)
  b.dot:SetPoint("TOPRIGHT", 2, 2)
  b.dot:Hide()
  b:SetScript("OnClick", function(self)
    HelpPanel:Toggle(self.keyFn(), self.hostFn())
  end)
  W.AttachHelp(b, L["What is this page?"], L["What the page is for, and a short tutorial."])
  -- the dot and the pulse follow the page in view (checked a few times a second while shown)
  local since = 0
  b:SetScript("OnUpdate", function(self, elapsed)
    since = since + (tonumber(elapsed) or 0)
    if self.pulse then
      local t = GetTime and GetTime() or 0
      self.glow:SetAlpha(0.35 + 0.35 * math.sin(t * 4))
    end
    if since < 0.25 then return end
    since = 0
    if self.main then Help:Changed() end
    HelpPanel:UpdateMark(self)
  end)
  self.marks[#self.marks + 1] = b
  self:UpdateMark(b)
  return b
end

function HelpPanel:UpdateMark(b)
  local ok, key = pcall(b.keyFn)
  local dot = ok and Help:ShowDot(key) or false
  if b.dotShown ~= dot then
    b.dotShown = dot
    b.dot:SetShown(dot)
  end
  b.glow:SetShown(b.pulse == true)
end

function HelpPanel:UpdateMarks()
  for _, b in ipairs(self.marks) do self:UpdateMark(b) end
end

-- The frame the main window's panel opens in: the parchment page area.
local function mainHost()
  local MW = HSQ.MainWindow
  return MW and (MW.pageArea or MW.content)
end

-- Built once per page, where the main window builds the page header: at the
-- right end of the header rule, level with the page title.
function HelpPanel:PageMark(page)
  local b = self:Mark(page, function() return Help:CurrentKey() end, mainHost)
  b.main = true
  b.page = page
  self:PlaceMark(b)
  return b
end

-- Put a page's question mark in its corner, or just left of `leftOf` (Town
-- Square, whose corner holds Choose cards and Painted town, or Hub on the painted town).
function HelpPanel:PlaceMark(b, leftOf)
  if type(b) ~= "table" then return end
  if HSQ.MainWindow.hall and b.main then return HSQ.HallFrame:PlaceMark(b) end
  b:ClearAllPoints()
  if type(leftOf) == "table" then
    b:SetPoint("RIGHT", leftOf, "LEFT", -8, 0)
    local level = num(leftOf.GetFrameLevel and leftOf:GetFrameLevel())
    if level then b:SetFrameLevel(level + 2) end
  else
    b:SetPoint("TOPRIGHT", b.page or b:GetParent(), "TOPRIGHT", -4, -6)
    local parent = b:GetParent()
    local level = num(parent and parent.GetFrameLevel and parent:GetFrameLevel())
    if level then b:SetFrameLevel(level + 30) end
  end
end

-- Built once in Skin:Window for the pop-up windows: in the title bar, just
-- left of the close (or settings) button. key: a help key or a function.
function HelpPanel:WindowMark(bar, key, hostFn)
  local keyFn = type(key) == "function" and key or function() return key end
  return self:Mark(bar, keyFn, hostFn)
end

---------------------------------------------------------------------------
-- The info panel
---------------------------------------------------------------------------
local function heading(parent, text)
  local fs = W.Text(parent, text, "GameFontNormal")
  fs:SetWordWrap(false)
  return fs
end

local function body(parent, font)
  local fs = W.Text(parent, "", font or "GameFontHighlightSmall")
  fs:SetWordWrap(true)
  fs:SetJustifyV("TOP")
  return fs
end

local function build(host)
  local p = CreateFrame("Frame", nil, host, "BackdropTemplate")
  p:SetWidth(PANEL_W)
  p:SetPoint("TOPRIGHT", host, "TOPRIGHT", -6, -6)
  p:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -6, 6)
  if skinned() then HSQ.Skin:Card(p) else W.DialogBackdrop(p) end
  p:EnableMouse(true)
  local level = num(host.GetFrameLevel and host:GetFrameLevel())
  if level then p:SetFrameLevel(level + 60) end
  p.host = host

  -- the title, with the guide book mark, and the pin in the corner
  p.book = p:CreateTexture(nil, "ARTWORK")
  p.book:SetSize(22, 22)
  p.book:SetPoint("TOPLEFT", PAD, -12)
  p.book:SetTexture(HelpPanel.BookArt())
  p.title = W.Header(p, "")
  p.title:SetPoint("LEFT", p.book, "RIGHT", 8, 0)
  p.title:SetPoint("RIGHT", p, "RIGHT", -40, 0)
  p.title:SetWordWrap(false)
  p.pin = CreateFrame("Button", nil, p)
  p.pin:SetSize(18, 18)
  p.pin:SetPoint("TOPRIGHT", -12, -14)
  p.pin.icon = p.pin:CreateTexture(nil, "ARTWORK")
  p.pin.icon:SetAllPoints()
  p.pin.icon:SetTexture(HSQ.Skin and HSQ.Skin:IconPath("pin") or "Interface\\Icons\\INV_Misc_Note_01")
  p.pin:SetScript("OnClick", function() HelpPanel:SetPinned(not HelpPanel.pinned) end)
  W.AttachHelp(p.pin, L["Keep open"], L["Keeps this panel open when you change page."])
  p.rule = W.Divider(p)
  p.rule:SetPoint("TOPLEFT", PAD, -42)
  p.rule:SetPoint("TOPRIGHT", -PAD, -42)

  -- the texts
  local inner = PANEL_W - 2 * PAD
  p.purposeHead = heading(p, L["What this page is for"])
  p.purposeHead:SetPoint("TOPLEFT", PAD, -52)
  p.purpose = body(p, "GameFontHighlight")
  p.purpose:SetPoint("TOPLEFT", p.purposeHead, "BOTTOMLEFT", 0, -4)
  p.purpose:SetWidth(inner)
  p.canHead = heading(p, L["Here you can"])
  p.canHead:SetPoint("TOPLEFT", p.purpose, "BOTTOMLEFT", 0, -10)
  p.can = {}
  local prev = p.canHead
  for i = 1, 3 do
    local fs = body(p)
    fs:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -4 or -3)
    fs:SetWidth(inner)
    p.can[i] = fs
    prev = fs
  end
  p.tipsHead = heading(p, L["Good to know"])
  p.tipsHead:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -10)
  p.tips = body(p)
  p.tips:SetPoint("TOPLEFT", p.tipsHead, "BOTTOMLEFT", 0, -4)
  p.tips:SetWidth(inner)
  p.status = body(p, "GameFontDisableSmall")
  p.status:SetPoint("TOPLEFT", p.tips, "BOTTOMLEFT", 0, -10)
  p.status:SetWidth(inner)

  -- shown when the page has no texts yet
  p.none = body(p, "GameFontHighlight")
  p.none:SetPoint("TOPLEFT", PAD, -56)
  p.none:SetWidth(inner)

  -- the list of all help
  p.list = W.RichList(p, 34)
  p.list.rightWidth = 1
  p.list:SetPoint("TOPLEFT", PAD - 4, -50)
  p.list:SetPoint("BOTTOMRIGHT", -PAD + 4, 48)

  -- the buttons
  p.tutorial = W.Button(p, L["Tutorial"], 150, function() HelpPanel:StartTutorial() end, "crimson")
  p.tutorial:SetPoint("BOTTOMLEFT", PAD - 2, 14)
  p.close = W.Button(p, L["Close"], 90, function() HelpPanel:Close() end, "stone")
  p.close:SetPoint("LEFT", p.tutorial, "RIGHT", 8, 0)
  p.back = W.Button(p, L["Back"], 90, function() HelpPanel:Open(HelpPanel.lastInfo or Help:CurrentKey(), p.host) end, "stone")
  p.back:SetPoint("BOTTOMLEFT", PAD - 2, 14)
  p.all = CreateFrame("Button", nil, p)
  p.all:SetSize(80, 18)
  p.all:SetPoint("BOTTOMRIGHT", -PAD, 44)
  p.all.text = W.Text(p.all, L["All help"], "GameFontNormalSmall", "RIGHT")
  p.all.text:SetAllPoints()
  p.all:SetScript("OnClick", function() HelpPanel:OpenIndex(p.host) end)
  W.AttachHelp(p.all, L["All help"], L["Every page and tab in one list, with a tick on the tutorials you finished."])

  -- Esc closes the panel (and only the panel)
  p:EnableKeyboard(true)
  if p.SetPropagateKeyboardInput then pcall(p.SetPropagateKeyboardInput, p, true) end
  p:SetScript("OnKeyDown", function(self, key)
    local esc = key == "ESCAPE"
    if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, not esc) end
    if esc then HelpPanel:Close() end
  end)

  -- slides in from the right
  p:SetScript("OnUpdate", function(self)
    if not self.slideFrom then return end
    local t = ((GetTime and GetTime() or 0) - self.slideFrom) / 0.15
    if t >= 1 then t = 1; self.slideFrom = nil end
    self:ClearAllPoints()
    self:SetPoint("TOPRIGHT", self.host, "TOPRIGHT", -6 + 24 * (1 - t), -6)
    self:SetPoint("BOTTOMRIGHT", self.host, "BOTTOMRIGHT", -6 + 24 * (1 - t), 6)
    self:SetAlpha(t)
  end)
  p:SetScript("OnHide", function(self)
    if HelpPanel.panel == self and HelpPanel.open then HelpPanel.open = false end
  end)
  p:Hide()
  return p
end

local function panelFor(host)
  host = host or mainHost()
  if type(host) ~= "table" then return nil end
  local p = rawget(host, "hsqHelpPanel")
  if not p then
    p = build(host)
    rawset(host, "hsqHelpPanel", p)
  end
  return p
end

local INFO_PARTS = { "purposeHead", "purpose", "canHead", "tipsHead", "tips", "status", "tutorial", "close", "all" }

local function showParts(p, mode)
  for _, k in ipairs(INFO_PARTS) do p[k]:SetShown(mode == "info") end
  p.can[1]:SetShown(mode == "info"); p.can[2]:SetShown(mode == "info"); p.can[3]:SetShown(mode == "info")
  p.none:SetShown(mode == "none")
  p.list:SetShown(mode == "index")
  p.back:SetShown(mode == "index")
  if mode == "none" then
    p.close:Show(); p.all:Show()
    p.close:ClearAllPoints(); p.close:SetPoint("BOTTOMLEFT", PAD - 2, 14)
  elseif mode == "index" then
    p.close:Show()
    p.close:ClearAllPoints(); p.close:SetPoint("LEFT", p.back, "RIGHT", 8, 0)
  else
    p.close:ClearAllPoints(); p.close:SetPoint("LEFT", p.tutorial, "RIGHT", 8, 0)
  end
end

local function sectionLabel(key)
  local MW = HSQ.MainWindow
  local id = type(key) == "string" and key:match("^([^%.]+)")
  for _, s in ipairs(MW and MW.VisibleSections and MW:VisibleSections() or {}) do
    if s.id == id then return L[s.label] end
  end
  return L["Help"]
end

local function tick() return "|T" .. (HSQ.Skin and HSQ.Skin:IconPath("check") or "Interface\\RaidFrame\\ReadyCheck-Ready") .. ":14:14|t" end

-- The "Nothing to show yet" words for an entry.
function HelpPanel.NothingYet(entry)
  return string.format(L["Nothing to show yet: %s"], entry and entry.waits or L["this page fills as your guild uses it."])
end

function HelpPanel:FillTutorialButton(p, entry, key)
  local Tour = HSQ.HelpTour
  local available = Tour and Tour:Available(key) or 0
  -- another page's help (from the list of all help): its controls are counted once it is in view
  if key ~= Help:CurrentKey() then available = #entry.steps end
  local b = p.tutorial
  local label
  local done = Help:Done(key)
  if Tour and Tour.paused == key or Help:Step(key) then label = L["Continue the tutorial"]
  elseif done == "done" then label = L["Tutorial, done"] .. " " .. tick()
  elseif done == "updated" then label = L["Tutorial, updated"]
  else label = L["Tutorial"] end
  b:SetText("|T" .. HelpPanel.StepsArt() .. ":14:14|t " .. label)
  local fs = b.GetFontString and b:GetFontString()
  local w = num(fs and fs.GetStringWidth and fs:GetStringWidth())
  b:SetWidth(math.max(130, math.min(190, (w or 120) + 30)))
  if #entry.steps == 0 then
    b:Hide()
    p.close:ClearAllPoints(); p.close:SetPoint("BOTTOMLEFT", PAD - 2, 14)
    p.status:SetText("")
  elseif available < 2 then
    b:Show()
    b:SetEnabledWhy(false, HelpPanel.NothingYet(entry))
    p.status:SetText(HelpPanel.NothingYet(entry))
  else
    b:Show()
    b:SetEnabledWhy(true)
    p.status:SetText(done == "updated" and L["This page changed since you took its tutorial."] or "")
  end
end

-- Show the help for a key inside a host frame (the main window when nil).
function HelpPanel:Open(key, host)
  local p = panelFor(host)
  if not p then return false end
  if self.panel and self.panel ~= p then self.panel:Hide() end
  self.panel = p
  local entry, found = Help:Get(key)
  self.key = key
  if entry then
    self.mode = "info"
    self.lastInfo = key
    showParts(p, "info")
    p.title:SetText(entry.title or sectionLabel(found))
    p.purpose:SetText(entry.purpose or "")
    for i = 1, 3 do p.can[i]:SetText(DOT .. " " .. (entry.can[i] or "")) end
    local tips = {}
    if entry.needs then tips[#tips + 1] = entry.needs end
    for _, t in ipairs(entry.tips) do tips[#tips + 1] = t end
    p.tipsHead:SetShown(#tips > 0)
    p.tips:SetText(table.concat(tips, "\n"))
    self:FillTutorialButton(p, entry, found)
    Help:MarkRead(found)
  else
    self.mode = "none"
    self.lastInfo = key
    showParts(p, "none")
    p.title:SetText(sectionLabel(key))
    p.none:SetText(L["Help for this page is on its way."])
  end
  p.pin.icon:SetAlpha(self.pinned and 1 or 0.45)
  if not (self.open and p:IsShown()) then p.slideFrom = GetTime and GetTime() or nil end
  p:Show()
  self.open = true
  self:UpdateMarks()
  return true
end

function HelpPanel:Close()
  if self.panel then self.panel:Hide() end
  self.open = false
  self.mode = nil
end

function HelpPanel:Toggle(key, host)
  if self.open and self.key == key and (host == nil or not self.panel or self.panel.host == host) and self.mode ~= "index" then
    self:Close()
  else
    self:Open(key, host)
  end
end

function HelpPanel:SetPinned(on)
  self.pinned = on and true or false
  if self.panel then self.panel.pin.icon:SetAlpha(self.pinned and 1 or 0.45) end
end

function HelpPanel:StartTutorial()
  local key = self.key
  local entry, found = Help:Get(key)
  if not entry or not HSQ.HelpTour then return end
  -- help opened from the list of all help: go to that page first (a view change)
  if self.panel and self.panel.host == mainHost() and found ~= Help:CurrentKey() then Help:GoTo(found) end
  local ok, why = HSQ.HelpTour:Start(found)
  if ok then
    if not self.pinned then self:Close() end
  elseif self.panel then
    self.panel.status:SetText(why or "")
  end
end

---------------------------------------------------------------------------
-- All help: every page and tab in one list
---------------------------------------------------------------------------
function HelpPanel:IndexRows()
  local MW = HSQ.MainWindow
  local rows = {}
  local keys = {}
  for k in pairs(Help.entries) do keys[#keys + 1] = k end
  table.sort(keys)
  local function row(key, entry, icon)
    local done = entry and Help:Done(key)
    local line
    if not entry then line = L["Help for this page is on its way."]
    elseif done == "done" then line = L["Tutorial done"]
    elseif done == "updated" then line = L["Tutorial updated"]
    elseif Help:IsRead(key) then line = L["Read"]
    else line = L["Not read yet"] end
    rows[#rows + 1] = {
      key = key, title = entry and entry.title or sectionLabel(key), line = line,
      icon = done == "done" and (HSQ.Skin and HSQ.Skin:IconPath("check") or icon) or icon,
      -- shows that page's help here; its Tutorial button goes to the page
      onClick = function() HelpPanel:Open(key, HelpPanel.panel and HelpPanel.panel.host) end,
    }
  end
  -- first the chapters of the introduction (UI/Intro.lua): clicking one starts its walk
  local Intro = HSQ.Intro
  for _, def in ipairs(Intro and Intro.Chapters and Intro:Chapters() or {}) do
    local chapter, taken = def.key, Intro:Taken(def.key)
    local r = { key = "intro:" .. chapter, chapter = chapter }
    r.title = L["Introduction"] .. ": " .. L[def.title or ""]
    r.line = taken and L["Done"] or Intro.Minutes(def)
    r.icon = taken and (HSQ.Skin and HSQ.Skin:IconPath("check")) or HelpPanel.StepsArt()
    r.onClick = function()
      HelpPanel:Close()
      Intro:Start(chapter)
    end
    rows[#rows + 1] = r
  end
  for _, s in ipairs(MW and MW.VisibleSections and MW:VisibleSections() or {}) do
    local icon = MW.parts and HSQ.Skin:IconPath(MW.SECTION_ICONS[s.id] or "") or s.icon
    local any = false
    for _, k in ipairs(keys) do
      if k == s.id or k:sub(1, #s.id + 1) == s.id .. "." then
        any = true
        local e = Help.entries[k]
        row(k, e, icon)
        rows[#rows].title = (k == s.id) and e.title or (L[s.label] .. ": " .. e.title)
      end
    end
    if not any then row(s.id, nil, icon) end
  end
  return rows
end

function HelpPanel:OpenIndex(host)
  local MW = HSQ.MainWindow
  if not host and MW and not (MW.frame and MW.frame:IsShown()) then MW:Show() end
  local p = panelFor(host)
  if not p then return false end
  if self.panel and self.panel ~= p then self.panel:Hide() end
  self.panel = p
  self.mode = "index"
  showParts(p, "index")
  p.title:SetText(L["All help"])
  self.indexRows = self:IndexRows()
  p.list:SetData(self.indexRows)
  if not (self.open and p:IsShown()) then p.slideFrom = GetTime and GetTime() or nil end
  p:Show()
  self.open = true
  return true
end

---------------------------------------------------------------------------
-- The first-time hint: once, the question mark pulses and one bubble points at it
---------------------------------------------------------------------------
local function currentMark()
  local MW = HSQ.MainWindow
  local page = MW and MW.current and MW.pages and MW.pages[MW.current]
  return page and page.help
end

function HelpPanel:ShowHint()
  local s = Help:State()
  if s.hinted then return false end
  local mark = currentMark()
  local Tour = HSQ.HelpTour
  if not mark or not Tour then return false end
  s.hinted = true
  mark.pulse = true
  self.hintMark = mark
  self:UpdateMark(mark)
  Tour:Bubble(mark, L["New here? Every page has a question mark. It says what the page is for and can walk you through it."], nil, {
    { text = L["Got it"], style = "stone", fn = function() HelpPanel:EndHint() end },
    { text = L["Show me"], style = "crimson", fn = function() HelpPanel:ShowMe() end },
  })
  return true
end

function HelpPanel:EndHint()
  if self.hintMark then self.hintMark.pulse = false; self:UpdateMark(self.hintMark) end
  self.hintMark = nil
  if HSQ.HelpTour then HSQ.HelpTour:HideBubble() end
  self:UpdateMarks()
end

-- "Show me": the Town Square tutorial (the home page in its current view).
function HelpPanel:ShowMe()
  self:EndHint()
  local view = HSQ.Settings:Get("homeView") == "town" and "town" or "hub"
  local key = "square." .. view
  Help:GoTo(key)
  if HSQ.HelpTour then HSQ.HelpTour:Start(key) end
end

-- Try the hint when the window opens, once nothing else is on screen
-- (the welcome, the guild setup or a chapter of the introduction go first).
local tries = 0
local function tryHint()
  local MW = HSQ.MainWindow
  if Help:State().hinted or not (MW.frame and MW.frame:IsShown()) then return end
  local busy = (HSQ.Wizard and HSQ.Wizard.Busy and HSQ.Wizard:Busy()) or (HSQ.HelpTour and HSQ.HelpTour.active)
  if busy then
    tries = tries + 1
    if tries < 300 then C_Timer.After(2, tryHint) end
    return
  end
  HSQ.SafeCall(HelpPanel.ShowHint, HelpPanel)
end

---------------------------------------------------------------------------
function HelpPanel:OnEnable()
  HSQ:On("HELP_KEY_CHANGED", function(key)
    if not self.open or not self.panel or self.panel.host ~= mainHost() then return end
    if self.pinned then self:Open(key) else self:Close() end
  end)
  HSQ:On("HELP_STATE_CHANGED", function() self:UpdateMarks() end)
  local MW = HSQ.MainWindow
  if MW and MW.Show then
    hooksecurefunc(MW, "Show", function()
      if Help:State().hinted then return end
      tries = 0
      C_Timer.After(1, tryHint)
    end)
  end
end

HSQ:RegisterSlash("help", function()
  local MW = HSQ.MainWindow
  if not MW then return end
  if not (MW.frame and MW.frame:IsShown()) then MW:Show() end
  Help:Changed()
  HelpPanel:Open(Help:CurrentKey())
end, L["what this page is for, and its tutorial"])
