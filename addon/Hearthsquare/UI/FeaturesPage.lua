-- Features: which parts of Hearthsquare run (Core/Features.lua), and the one
-- card a switched-off feature's page shows instead of its content.
--
-- The page: the profile on top (Everything, Balanced, Raid night only,
-- Minimal; "Custom" when the switches match none), then a row per feature
-- with one line of what it does, what it cost in the last minute and its
-- switch. Every switch applies at once.
local _, HSQ = ...
local MainWindow, W, L, Util, Features = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.Features

local GAP = 10
local BAR = 24 -- room a scroll bar takes at the right of a scrolling area
local ROW_H = 38
local SWITCH_W, COST_W = 92, 150
local PROFILE_H = 104
local COST_EVERY = 5 -- seconds between fresh cost numbers while the page is open
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"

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

local function ink(parent, role)
  if HSQ.Skin then return HSQ.Skin:Color(parent, role) end
  return HSQ.Theme:Color(role)
end

-- Messages and time in the last minute, as one short text.
local function costText(messages, ms)
  return Util.Plural(messages, L["1 message"], L["%d messages"]) .. DOT .. string.format("%.0f ms", ms)
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
local function switchOff(row)
  if row.warn then
    W.Confirm("HSQ_FEATURE_OFF_" .. row.id,
      L["Switch loot off? In a raid that uses Hearthsquare you will not see loot sessions or reserves, and you cannot answer them."],
      function() Features:Set(row.id, false, true) end)
  else
    Features:Set(row.id, false)
  end
end

local function build(body)
  local f = CreateFrame("Frame", nil, body)
  f:SetAllPoints()

  -- the profile
  local profileCard = W.Card(f, L["Profile"])
  local options = {}
  for _, p in ipairs(Features.PROFILES) do options[#options + 1] = { value = p.id, label = p.label } end
  local custom = { value = Features.CUSTOM.id, label = Features.CUSTOM.label }
  local picker = W.Dropdown(profileCard.body, 200, options, function(value)
    if value ~= Features.CUSTOM.id then Features:SetProfile(value) end
    body.Refresh()
  end)
  picker:SetPoint("TOPLEFT", 0, -2)
  local profileLine = W.Text(profileCard.body, "", "GameFontHighlight")
  profileLine:SetPoint("LEFT", picker, "RIGHT", 12, 0)
  profileLine:SetPoint("RIGHT", profileCard.body, "RIGHT", 0, 0)
  profileLine:SetWordWrap(true)
  local note = W.Text(profileCard.body, L["A switched-off feature does no work: no game events, no messages, no timers. Guild records always stay in step."], "GameFontDisableSmall")
  note:SetPoint("TOPLEFT", picker, "BOTTOMLEFT", 2, -8)
  note:SetPoint("RIGHT", profileCard.body, "RIGHT", 0, 0)
  note:SetWordWrap(true)

  -- the switches
  local listCard = W.Card(f, L["Features"])
  local scroll = W.Scroll(listCard.body)
  scroll.scrollBarHideable = true
  scroll:SetPoint("TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", -BAR, 0)
  local child = scroll.child
  local rows, count = {}, 0

  HSQ.Help:Anchor("features.profile", profileCard)
  HSQ.Help:Anchor("features.list", listCard)

  local function row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, child)
    if i % 2 == 0 and HSQ.Skin and HSQ.Skin:Enabled() then
      local z = r:CreateTexture(nil, "BACKGROUND")
      z:SetAllPoints()
      z:SetColorTexture(HSQ.Skin:Role("zebra"))
    end
    r.name = W.Text(r, "", "GameFontNormal")
    r.name:SetPoint("TOPLEFT", 6, -5)
    r.name:SetWordWrap(false)
    r.line = W.Text(r, "", "GameFontDisableSmall")
    r.line:SetPoint("TOPLEFT", 6, -21)
    r.line:SetWordWrap(false)
    r.switch = W.Button(r, L["Turn off"], SWITCH_W, function()
      local info = r.info
      if not info or info.locked then return end
      if info.on then switchOff(info) else Features:Set(info.id, true) end
    end, "stone")
    r.switch:SetPoint("RIGHT", -4, 0)
    r.always = W.Text(r, L["Always on"], "GameFontDisableSmall", "CENTER")
    r.always:SetPoint("RIGHT", -4, 0)
    r.always:SetWidth(SWITCH_W)
    r.cost = W.Text(r, "", "GameFontHighlightSmall", "RIGHT")
    r.cost:SetPoint("RIGHT", r, "RIGHT", -(4 + SWITCH_W + 8), 0)
    r.cost:SetWidth(COST_W)
    r.cost:SetWordWrap(false)
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self)
      local info = self.info
      if not info then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(L[info.label], 1, 0.82, 0, 1, true)
      GameTooltip:AddLine(L[info.line], 1, 1, 1, true)
      GameTooltip:AddLine(L["In the last minute:"] .. " " .. costText(info.messages, info.ms), 1, 1, 1, true)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = r
    return r
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    place(profileCard, f, 0, 0, w, PROFILE_H)
    place(listCard, f, 0, PROFILE_H + GAP, w, h - PROFILE_H - GAP)
    local rowW = math.max(200, w - 24 - BAR)
    child:SetSize(rowW, math.max(10, count * ROW_H))
    local nameW = math.max(120, rowW - 6 - (4 + SWITCH_W + 8 + COST_W + 8))
    for i = 1, count do
      local r = rows[i]
      place(r, child, 0, (i - 1) * ROW_H, rowW, ROW_H)
      r.name:SetWidth(nameW)
      r.line:SetWidth(nameW)
      W.FitText(r.name, nameW, 10)
      W.FitText(r.line, nameW, 9)
    end
  end
  f:SetScript("OnSizeChanged", layout)

  -- the numbers only (every few seconds while the page is open)
  local function costs()
    local data = Features:Rows()
    for i, info in ipairs(data) do
      local r = rows[i]
      if r then
        r.info = info
        if info.on then
          r.cost:SetText(costText(info.messages, info.ms))
          r.cost:SetTextColor(ink(r, "text"))
        else
          r.cost:SetText(L["Switched off"])
          r.cost:SetTextColor(ink(r, "muted"))
        end
      end
    end
    return data
  end

  body.Refresh = function()
    local data = Features:Rows()
    count = #data
    for i = 1, count do row(i) end
    layout()
    costs()
    local anchored = false
    for i, info in ipairs(data) do
      local r = rows[i]
      r.name:SetText(L[info.label])
      r.line:SetText(L[info.line])
      r.switch:SetShown(not info.locked)
      r.always:SetShown(info.locked and true or false)
      r.switch:SetText(info.on and L["Turn off"] or L["Turn on"])
      r.switch:SetStyle(info.on and "stone" or "crimson")
      if not info.locked and not anchored then
        anchored = true
        HSQ.Help:Anchor("features.switch", r.switch)
      end
      r:Show()
    end
    for i = count + 1, #rows do rows[i]:Hide() end

    local id = Features:Profile()
    local shownProfile = Features.CUSTOM
    for _, p in ipairs(Features.PROFILES) do if p.id == id then shownProfile = p end end
    if id == Features.CUSTOM.id then
      local withCustom = {}
      for i, o in ipairs(options) do withCustom[i] = o end
      withCustom[#withCustom + 1] = custom
      picker:SetOptions(withCustom)
    else
      picker:SetOptions(options)
    end
    picker:SetValue(id)
    profileLine:SetText(L[shownProfile.line])
    -- what is on show, for anything that wants to know (the tests do)
    body.view = { profile = id, rows = data, frames = rows, picker = picker }
  end

  local waited = 0
  f:SetScript("OnUpdate", function(_, elapsed)
    waited = waited + (type(elapsed) == "number" and elapsed or 0)
    if waited < COST_EVERY then return end
    waited = 0
    costs()
  end)

  HSQ:On("FEATURES_CHANGED", function() if body:IsVisible() then body.Refresh() end end)
end

MainWindow.SECTION_ICONS.features = "hourglass"
do
  -- the phrase under the hall's name in a wide window
  local line = "What runs and its cost"
  MainWindow.NAV_HINTS.features = line
end

MainWindow:RegisterSection({
  id = "features", order = 905, icon = ICONS .. "INV_Misc_PocketWatch_01",
  label = "Features", line = "Choose what runs, and see what each feature costs",
  build = build, onShow = function(body) body.Refresh() end,
})

---------------------------------------------------------------------------
-- The card on a switched-off feature's page
---------------------------------------------------------------------------
local Cover = {}
HSQ.FeatureCover = Cover
Cover.HEIGHT = 136

local function coverCard(parent)
  local c = W.Card(parent, L["Switched off"])
  c.text = W.Text(c.body, "", "GameFontHighlight")
  c.text:SetPoint("TOPLEFT", 2, -2)
  c.text:SetPoint("RIGHT", c.body, "RIGHT", -2, 0)
  c.text:SetWordWrap(true)
  c.what = W.Text(c.body, "", "GameFontDisableSmall")
  c.what:SetPoint("TOPLEFT", c.text, "BOTTOMLEFT", 0, -6)
  c.what:SetPoint("RIGHT", c.body, "RIGHT", -2, 0)
  c.what:SetWordWrap(true)
  c.button = W.Button(c.body, L["Turn on"], 140, function()
    if c.feature then Features:Set(c.feature, true) end
  end, "crimson")
  c.button:SetPoint("BOTTOMLEFT", 0, 0)
  function c:Fill(def)
    self.feature = def.id
    self.text:SetText(string.format(L["%s is switched off, so it does no work and shows nothing here."], L[def.label]))
    self.what:SetText(L[def.line])
  end
  return c
end

local function cover(holder, parent, over, def)
  local c = holder.featureCover
  if not c then
    c = coverCard(parent)
    holder.featureCover = c
  end
  c:ClearAllPoints()
  c:SetPoint("TOPLEFT", over, "TOPLEFT", 0, 0)
  c:SetPoint("TOPRIGHT", over, "TOPRIGHT", 0, 0)
  c:SetHeight(Cover.HEIGHT)
  c:Fill(def)
  c:Show()
  return c
end

-- A whole section (the main window calls this when it opens one). True when
-- the section's feature is switched off and the card shows instead.
function Cover:Section(page, id)
  if type(page) ~= "table" then return false end
  local def = Features:Page(id)
  if not def then
    if page.featureCover then page.featureCover:Hide() end
    if page.featureHidden then
      page.featureHidden = nil
      if page.body then page.body:Show() end
    end
    return false
  end
  if page.body then
    page.body:Hide()
    page.featureHidden = true
  end
  cover(page, page, page.body or page, def)
  return true
end

-- One tab of a section (W.TabbedSection calls this when it shows a tab).
function Cover:Tab(body, key, frame)
  if type(body) ~= "table" or type(frame) ~= "table" then return false end
  -- the card of the tab that was on show makes way
  for _, fr in pairs(body.frames or {}) do
    if fr.featureCover then fr.featureCover:Hide() end
  end
  if frame.featureCover then frame.featureCover:Hide() end
  local def = Features:Page(body.sectionId, key)
  if not def then return false end
  frame:Hide()
  cover(frame, body, frame, def)
  return true
end

-- The section's entry in the left menu: it stays, dimmed.
function Cover:Nav(button, id)
  local off = Features:Page(id) ~= nil
  button.featureOff = off
  if button.SetAlpha then button:SetAlpha(off and 0.45 or 1) end
end

HSQ:On("FEATURES_CHANGED", function()
  local frame = MainWindow.frame
  if not frame then return end
  MainWindow:RebuildNav()
  if MainWindow.current and frame:IsShown() then MainWindow:Open(MainWindow.current) end
end)
