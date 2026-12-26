-- Small Blizzard-style building blocks used by every screen.
-- Each template is created on its matching frame type (Phase 0 lesson).
local _, HSQ = ...
local W = {}
HSQ.Widgets = W
local L = HSQ.L

-- Rows of W.List and W.RichList may carry member = "<character name>": pointing
-- at such a row opens that guildmate's hover card instead of the plain tooltip.
-- (UI/HoverCard.lua loads later, so it is looked up when the mouse arrives.
-- false = no card: hover cards are switched off, and the tooltip shows as before.)
-- The clothes of the new look (UI/HallKit.lua), or nil in Classic.
local function hall()
  local k = HSQ.HallKit
  return k and k:On() and k or nil
end
W.Hall = hall

local function memberCard(row, d)
  local card = HSQ.HoverCard
  return type(d) == "table" and d.member ~= nil and card ~= nil and card.Show ~= nil and card:Show(row, d.member) == true
end
local function hideMemberCard()
  local card = HSQ.HoverCard
  if card and card.Hide then card:Hide() end
end
-- for pages that build their own rows (the Hall of Records roster)
W.MemberCard, W.HideMemberCard = memberCard, hideMemberCard

-- The player's own row. A row of W.List, W.RichList (and the Hall of Legends
-- lists) may carry own = true: a gold line runs down its left edge and the name
-- ends in a gold "(You)". A page sets it with own = W.IsMe(name).
function W.IsMe(name)
  local M = HSQ.Members
  return type(name) == "string" and name ~= "" and M ~= nil and M.me ~= nil and M.me == name
end
function W.OwnName(text, own)
  if not own then return text end
  return (text or "") .. " |cffffd100(" .. L["You"] .. ")|r" -- fixed color: gold mark of my own name (page text is darkened by Skin:InkText)
end
function W.MarkOwn(row, own)
  if own then
    if not row.ownLine then
      row.ownLine = row:CreateTexture(nil, "OVERLAY")
      row.ownLine:SetWidth(3)
      row.ownLine:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
      row.ownLine:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
      row.ownLine:SetColorTexture(HSQ.Skin:Role("mark"))
    end
    row.ownLine:Show()
  elseif row.ownLine then
    row.ownLine:Hide()
  end
end

-- Hover help: title in gold, description in white, wrapped.
-- title may be a function that returns the title and the body, for a button
-- whose job changes (Start raid, End raid).
function W.AttachHelp(frame, title, body)
  frame:HookScript("OnEnter", function(self)
    -- a disabled button with a reason says why instead (W.Button: SetDisabledReason)
    if self.disabledReason and self.IsEnabled and not self:IsEnabled() then return end
    local head, text = title, body
    if type(title) == "function" then head, text = title(self) end
    if type(head) ~= "string" or head == "" then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(head, 1, 0.82, 0, 1, true)
    if text and text ~= "" then GameTooltip:AddLine(text, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Text. On parchment pages (the Hearthsquare look) the game's light fonts become
-- matching dark "ink" fonts automatically, so every screen stays readable.
-- heading = true for a card title or section header: in the title font these
-- are shown in heading case (see Skin.HeadingCase).
function W.Text(parent, text, font, justify, heading)
  local Skin = HSQ.Skin
  local used = Skin and Skin:Font(parent, font) or font or "GameFontHighlight"
  local fs = parent:CreateFontString(nil, "OVERLAY", used)
  fs:SetJustifyH(justify or "LEFT")
  if Skin and Skin:OnParchment(parent) then
    -- colors written into the text (class names, zones, item links) are made readable on parchment
    local set = fs.SetText
    if heading and used == "HSQInkHeader" then
      fs.SetText = function(self, t, ...) return set(self, Skin:InkText(Skin.HeadingCase(t)), ...) end
    else
      -- (hallWood: the class whose dark name row this text stands on just now, see UI/HallKit.lua)
      fs.hallFont = font or "GameFontHighlight"
      fs.SetText = function(self, t, ...)
        if self.hallWood then return set(self, W.Hall():WoodText(t, self.hallWood), ...) end
        return set(self, Skin:InkText(t), ...)
      end
    end
  end
  fs:SetText(text or "")
  return fs
end

function W.Header(parent, text)
  local fs = W.Text(parent, text, "GameFontNormalLarge", nil, true)
  if HSQ.Skin then fs:SetTextColor(HSQ.Skin:Color(parent, "heading")) else fs:SetTextColor(HSQ.Theme:Color("heading")) end
  return fs
end

-- Buttons. style: "crimson" (the default), "stone" (secondary), "quiet" (pale
-- parchment) or "gold" (the chosen one: a selected tab or answer). The user's look
-- (2026-12-01): every button is red, and gold with a soft glow while pressed or chosen.
-- "stone" stays as a name so callers keep saying which buttons are secondary.
-- Without the Hearthsquare look: the game's red button.
-- normal, highlight and disabled font objects for each plate; the first two carry
-- the theme's plate ink (Skin.BUTTON_FONTS)
local BUTTON_FONTS = {
  crimson = { "HSQButtonCrimson", "HSQButtonCrimson", "HSQButtonCrimsonDisabled" },
  stone = { "HSQButtonStone", "HSQButtonStone", "HSQButtonStoneDisabled" },
  quiet = { "HSQButtonQuiet", "HSQButtonQuiet", "HSQButtonQuietDisabled" },
  gold = { "HSQButtonGold", "HSQButtonGold", "HSQButtonGoldDisabled" },
}
local BUTTON_PLATES = { crimson = "plate-crimson", stone = "plate-crimson", quiet = "plate-quiet", gold = "plate-gold" }
-- (the new look gives the secondary buttons a dark wood plate, so one red button stands out)
local function buttonPlate(look)
  local theme = HSQ.Skin.theme
  if look == "stone" and theme and theme.secondary then return theme.secondary end
  return BUTTON_PLATES[look] or "plate-crimson"
end

-- A disabled button says why: b:SetDisabledReason(text) (nil clears it). While the
-- button is disabled, pointing at it shows the reason as a tooltip. A disabled
-- button gets no mouse-over in the game unless it asks for it
-- (SetMotionScriptsWhileDisabled), so that is switched on with the first reason.
-- b:SetEnabledWhy(ok, reason) does both in one call.
local function addDisabledReason(b)
  function b:SetDisabledReason(text)
    self.disabledReason = (type(text) == "string" and text ~= "") and text or nil
    if self.disabledReason and not self.reasonHooked then
      self.reasonHooked = true
      if self.SetMotionScriptsWhileDisabled then self:SetMotionScriptsWhileDisabled(true) end
      self:HookScript("OnEnter", function(s) s:ShowDisabledReason() end)
      self:HookScript("OnLeave", function(s)
        if s.reasonShown then s.reasonShown = false; GameTooltip:Hide() end
      end)
    end
  end
  -- shows the reason when the button is disabled and has one; true when shown
  function b:ShowDisabledReason()
    if not self.disabledReason or self:IsEnabled() then return false end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.disabledReason, 1, 0.82, 0, 1, true)
    GameTooltip:Show()
    self.reasonShown = true
    return true
  end
  function b:SetEnabledWhy(ok, reason)
    self:SetEnabled(ok and true or false)
    self:SetDisabledReason(not ok and reason or nil)
  end
end
W.AddDisabledReason = addDisabledReason

function W.Button(parent, text, width, onClick, style)
  local Skin = HSQ.Skin
  if not (Skin and Skin:Enabled()) then
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 120, 22)
    b:SetText(text)
    if onClick then b:SetScript("OnClick", onClick) end
    function b.SetStyle() end
    addDisabledReason(b)
    return b
  end
  Skin:EnsureFonts()
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width or 120, 24)
  b.plate = Skin:Plate(b, buttonPlate(style or "crimson"), "BACKGROUND")
  -- the soft glow round a gold button, just outside its edge
  local glowPath = not (Skin.theme and Skin.theme.plainGold) and Skin:Path("glow")
  if glowPath then
    b.glow = b:CreateTexture(nil, "BACKGROUND", nil, -8)
    b.glow:SetTexture(glowPath)
    b.glow:SetBlendMode("ADD")
    b.glow:SetPoint("TOPLEFT", -6, 6); b.glow:SetPoint("BOTTOMRIGHT", 6, -6)
    b.glow:SetAlpha(0.45)
    b.glow:Hide()
  end
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 2, -2); hl:SetPoint("BOTTOMRIGHT", -2, 2)
  hl:SetColorTexture(Skin:Role("buttonHover"))
  b:SetHighlightTexture(hl)
  -- how it looks right now (gold while held down, whatever its style)
  function b:ShowLook(look)
    self.plate:SetPlate(buttonPlate(look))
    local fonts = BUTTON_FONTS[look] or BUTTON_FONTS.crimson
    self:SetNormalFontObject(fonts[1]); self:SetHighlightFontObject(fonts[2]); self:SetDisabledFontObject(fonts[3])
    if self.glow then self.glow:SetShown(look == "gold" or self.attention == true) end
    if self.rawText then HSQ.HallKit:ButtonLook(self, look) end
  end
  -- something that cannot wait: a red button with the soft glow (every button is red
  -- now, so the plate alone no longer tells an urgent one apart)
  function b:SetAttention(on)
    self.attention = on and true or false
    self:ShowLook(self.style)
  end
  function b:SetStyle(newStyle)
    self.style = newStyle
    self:ShowLook(newStyle)
  end
  if hall() then hall():Button(b) end
  b:SetStyle(style or "crimson")
  b:SetText(text)
  b:SetPushedTextOffset(1, -1)
  b:HookScript("OnMouseDown", function(self) if self:IsEnabled() and self.style ~= "quiet" then self:ShowLook("gold") end end)
  b:HookScript("OnMouseUp", function(self) self:ShowLook(self.style) end)
  b:HookScript("OnHide", function(self) self:ShowLook(self.style) end)
  b:HookScript("OnDisable", function(self) self.plate:SetVertexColor(Skin:Role("disabled")) end)
  b:HookScript("OnEnable", function(self) self.plate:SetVertexColor(1, 1, 1) end)
  if onClick then b:SetScript("OnClick", onClick) end
  addDisabledReason(b)
  return b
end

-- A tick box (24 by 24 or as sized by the caller).
function W.CheckBox(parent)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  if hall() then hall():Check(cb) end
  return cb
end

-- Checkbox bound to a setting definition.
function W.SettingCheck(parent, def)
  local cb = W.CheckBox(parent)
  cb:SetSize(26, 26)
  cb.label = W.Text(cb, L[def.label], "GameFontHighlight")
  cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 1)
  cb:SetHitRectInsets(0, -260, 0, 0)
  cb:SetScript("OnClick", function(self)
    HSQ.Settings:Set(def.key, self:GetChecked() and true or false)
    HSQ.PlaySound(self:GetChecked() and 856 or 857)
  end)
  function cb:Refresh() self:SetChecked(HSQ.Settings:Get(def.key) and true or false) end
  W.AttachHelp(cb, L[def.label], L[def.help])
  cb:Refresh()
  return cb
end

-- Horizontal slider bound to a setting definition.
function W.SettingSlider(parent, def)
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(320, 40)
  holder.label = W.Text(holder, L[def.label], "GameFontHighlight")
  holder.label:SetPoint("TOPLEFT", 4, 0)
  local s = CreateFrame("Slider", nil, holder, "BackdropTemplate")
  s:SetOrientation("HORIZONTAL")
  s:SetSize(200, 16)
  s:SetPoint("TOPLEFT", holder.label, "BOTTOMLEFT", 0, -6)
  if s.SetBackdrop then
    s:SetBackdrop({ bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
      edgeFile = "Interface\\Buttons\\UI-SliderBar-Border", tile = true, tileSize = 8, edgeSize = 8,
      insets = { left = 3, right = 3, top = 6, bottom = 6 } })
  end
  s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
  if hall() then hall():Slider(s) end
  s:SetMinMaxValues(def.min, def.max)
  s:SetValueStep(def.step or 1)
  if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
  holder.value = W.Text(holder, "", "GameFontHighlightSmall")
  holder.value:SetPoint("LEFT", s, "RIGHT", 8, 0)
  local updating = false
  s:SetScript("OnValueChanged", function(_, v)
    v = math.floor(v / (def.step or 1) + 0.5) * (def.step or 1)
    holder.value:SetText(def.format and def.format(v) or tostring(v))
    if not updating then HSQ.Settings:Set(def.key, v) end
  end)
  function holder:Refresh()
    updating = true
    s:SetValue(HSQ.Settings:Get(def.key))
    holder.value:SetText(def.format and def.format(HSQ.Settings:Get(def.key)) or tostring(HSQ.Settings:Get(def.key)))
    updating = false
  end
  W.AttachHelp(s, L[def.label], L[def.help])
  W.AttachHelp(holder, L[def.label], L[def.help])
  holder:EnableMouse(true)
  holder:Refresh()
  return holder
end

-- The width a dropdown needs to show its longest choice whole (text, left pad, arrow),
-- never less than `least`. Measured in the language in use. Returns `least` when the
-- text cannot be measured.
function W.DropdownWidthFor(options, least)
  least = least or 170
  if type(options) ~= "table" then return least end
  if not W.measureFS then
    local host = _G.UIParent
    if not (host and host.CreateFontString) then return least end
    local skinned = HSQ.Skin and HSQ.Skin:Enabled()
    W.measureFS = host:CreateFontString(nil, "OVERLAY", skinned and "HSQInkBody" or "GameFontHighlight")
    W.measureFS:Hide()
  end
  local measureFS = W.measureFS
  local widest = 0
  for _, o in ipairs(options) do
    if type(o) == "table" and type(o.label) == "string" then
      measureFS:SetText(L[o.label])
      local w = measureFS.GetUnboundedStringWidth and measureFS:GetUnboundedStringWidth() or measureFS:GetStringWidth()
      if type(w) == "number" and w > widest then widest = w end
    end
  end
  return math.max(least, math.ceil(widest) + 8 + 24 + 2)
end

-- A button that cycles through a setting's choices.
function W.SettingChoice(parent, def)
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(320, 26)
  holder.label = W.Text(holder, L[def.label], "GameFontHighlight")
  holder.label:SetPoint("LEFT", 4, 0)
  local b = W.Dropdown(holder, 170, def.choices, function(v) HSQ.Settings:Set(def.key, v) end)
  b:SetPoint("LEFT", holder.label, "RIGHT", 10, 0)
  holder.drop = b
  function holder:NeededWidth(least) return W.DropdownWidthFor(def.choices, least) end
  function holder:Refresh() b:SetValue(HSQ.Settings:Get(def.key)) end
  W.AttachHelp(b, L[def.label], L[def.help])
  holder:EnableMouse(true)
  W.AttachHelp(holder, L[def.label], L[def.help])
  holder:Refresh()
  return holder
end

function W.SettingControl(parent, def)
  if def.type == "range" then return W.SettingSlider(parent, def) end
  if def.type == "choice" then return W.SettingChoice(parent, def) end
  return W.SettingCheck(parent, def)
end

function W.EditBox(parent, width)
  local Skin = HSQ.Skin
  if Skin and Skin:Enabled() then
    Skin:EnsureFonts()
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(width or 200, 22)
    e.plate = Skin:Plate(e, hall() and "field" or "plate-quiet", "BACKGROUND")
    if hall() then Skin:MarkParchment(e) end
    e:SetFontObject("HSQInkBody")
    e:SetTextInsets(8, 8, 0, 0)
    e:SetAutoFocus(false)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:HookScript("OnEditFocusGained", function(self) self.plate:SetVertexColor(Skin:Role("focus")) end)
    e:HookScript("OnEditFocusLost", function(self) self.plate:SetVertexColor(1, 1, 1) end)
    return e
  end
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(width or 200, 20)
  e:SetAutoFocus(false)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  return e
end

-- The scroll bar of the kit: a thin gold thumb on a dark track, no arrow buttons,
-- hidden while everything fits. Without the Hearthsquare look the thumb is the
-- game's own knob. Drag the thumb or click the track; the wheel over the bar
-- scrolls what it belongs to (its parent's OnMouseWheel).
--   bar:SetRange(max, value, visible)  max = how far it can scroll (0: all fits),
--     value = where it is now, visible = how much shows at once (sizes the thumb)
--   onScroll(value) runs when the player moves the bar (not on SetRange)
local BAR_W = 6
function W.ScrollBar(parent, onScroll)
  local skinned = HSQ.Skin and HSQ.Skin:Enabled()
  local s = CreateFrame("Slider", nil, parent)
  s:SetOrientation("VERTICAL")
  s:SetWidth(skinned and (BAR_W + 4) or 16)
  if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(false) end
  s.track = s:CreateTexture(nil, "BACKGROUND")
  s.track:SetPoint("TOP", s, "TOP", 0, 0)
  s.track:SetPoint("BOTTOM", s, "BOTTOM", 0, 0)
  s.track:SetWidth(skinned and BAR_W or 8)
  s.track:SetColorTexture(HSQ.Skin:Role(skinned and "scrollTrack" or "shade"))
  s:SetThumbTexture(skinned and "Interface\\Buttons\\WHITE8X8" or "Interface\\Buttons\\UI-ScrollBar-Knob")
  s.thumb = s.GetThumbTexture and s:GetThumbTexture()
  if s.thumb then
    if skinned then
      s.thumb:SetVertexColor(HSQ.Skin:Role("thumb"))
      s.thumb:SetSize(BAR_W, 30)
    else
      s.thumb:SetSize(16, 24)
    end
  end
  if hall() then hall():ScrollBar(s) end
  s.max, s.value, s.needed, s.styled = 0, 0, false, skinned and true or false
  s:SetMinMaxValues(0, 0)
  s:SetValueStep(1)
  s:SetScript("OnValueChanged", function(self, v)
    if self.quiet or type(v) ~= "number" then return end
    self.value = v
    if onScroll then onScroll(v) end
  end)
  s:EnableMouseWheel(true)
  s:SetScript("OnMouseWheel", function(_, delta)
    local fn = parent.GetScript and parent:GetScript("OnMouseWheel")
    if type(fn) == "function" then fn(parent, delta) end
  end)
  function s:SetRange(max, value, visible)
    max = (type(max) == "number" and max > 0) and max or 0
    value = math.max(0, math.min(max, tonumber(value) or 0))
    self.quiet = true
    self.max, self.value = max, value
    self:SetMinMaxValues(0, max)
    self:SetValue(value)
    self.quiet = false
    self.needed = max > 0
    self:SetShown(self.needed)
    local h = self:GetHeight()
    if self.styled and self.thumb and type(h) == "number" and h > 0 and type(visible) == "number" and visible > 0 then
      self.thumb:SetHeight(math.max(18, math.min(h, h * visible / (visible + max))))
    end
  end
  s:Hide()
  return s
end

-- A vertical scrolling area. Put children on `scroll.child`. In the Hearthsquare
-- look it has the kit's scroll bar (scroll.ScrollBar, outside its right edge like
-- the game's), shown only while there is something to scroll; without it, the
-- game's scroll frame and bar.
local WHEEL_STEP = 40
function W.Scroll(parent)
  if not (HSQ.Skin and HSQ.Skin:Enabled()) then
    local sf = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(10, 10)
    sf:SetScrollChild(child)
    sf:SetScript("OnSizeChanged", function(self, w) child:SetWidth(math.max(10, w)) end)
    sf.child = child
    return sf
  end
  local sf = CreateFrame("ScrollFrame", nil, parent)
  local child = CreateFrame("Frame", nil, sf)
  child:SetSize(10, 10)
  sf:SetScrollChild(child)
  sf.child, sf.styled = child, true
  local bar = W.ScrollBar(sf, function(v) sf:SetVerticalScroll(v) end)
  bar:SetPoint("TOPLEFT", sf, "TOPRIGHT", 6, -2)
  bar:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 6, 2)
  sf.ScrollBar = bar
  function sf:UpdateBar()
    local range, at = self:GetVerticalScrollRange(), self:GetVerticalScroll()
    if type(range) ~= "number" or type(at) ~= "number" then return end
    if range < 0 then range = 0 end
    -- the page got shorter: do not stay scrolled past its end
    if at > range then at = range; self:SetVerticalScroll(range) end
    local h = self:GetHeight()
    bar:SetRange(range, at, type(h) == "number" and h or nil)
  end
  sf:SetScript("OnScrollRangeChanged", function(self) self:UpdateBar() end)
  sf:SetScript("OnVerticalScroll", function(self) self:UpdateBar() end)
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(self, delta)
    local range, at = self:GetVerticalScrollRange(), self:GetVerticalScroll()
    if type(range) ~= "number" or type(at) ~= "number" or type(delta) ~= "number" then return end
    self:SetVerticalScroll(math.max(0, math.min(range, at - delta * WHEEL_STEP)))
  end)
  sf:SetScript("OnSizeChanged", function(self, w)
    if type(w) == "number" then child:SetWidth(math.max(10, w)) end
    self:UpdateBar()
  end)
  return sf
end

-- A thin gold divider line.
function W.Divider(parent)
  local t = HSQ.Util.Crisp(parent:CreateTexture(nil, "ARTWORK"))
  t:SetHeight(1)
  t:SetColorTexture(HSQ.Theme:Color("trim"))
  t:SetAlpha(0.35)
  return t
end

-- A button that grows to its words when they are wider than it (other languages
-- run longer than English). Only for a button with free room on the side it
-- grows to: alone on its row, or anchored by its right edge. Returns the button.
function W.WidenToWords(b, pad)
  local fs = b and b.GetFontString and b:GetFontString()
  local w = fs and fs.GetStringWidth and fs:GetStringWidth()
  local now = b and b.GetWidth and b:GetWidth()
  if b and rawget(b, "signRoom") then pad = (pad or 24) + 20 end -- (the new look's sign before the words)
  if type(w) == "number" and w > 0 and type(now) == "number" and w + (pad or 24) > now then
    b:SetWidth(math.floor(w + (pad or 24)))
  end
  return b
end

-- A row of tabs. tabs = { {key, label}, ... }; onSelect(key).
function W.Tabs(parent, tabs, onSelect)
  local bar = CreateFrame("Frame", nil, parent)
  bar:SetHeight(24)
  bar.buttons = {}
  local x = 0
  for _, t in ipairs(tabs) do
    -- as wide as its words (measured by the game; counted in letters, not bytes, as a fallback)
    local b = W.Button(bar, L[t.label], 90, nil, "stone")
    local fs = b.GetFontString and b:GetFontString()
    local textW = fs and fs.GetStringWidth and fs:GetStringWidth()
    if type(textW) ~= "number" or textW <= 0 then textW = HSQ.Util.Chars(L[t.label]) * 7 end
    b:SetWidth(math.max(80, math.floor(textW + 26)))
    b:SetPoint("LEFT", bar, "LEFT", x, 0)
    b.key = t.key
    b.wide, b.words = b:GetWidth(), math.floor(textW + 12) -- its full width, and the least its words need
    if hall() then hall():Tab(b, t.label, textW) end
    b:SetScript("OnClick", function() bar:Select(t.key) end)
    -- a tab may say what it holds when pointed at: { key, label, help = a line of text }
    if type(t.help) == "string" and t.help ~= "" then W.AttachHelp(b, L[t.label], L[t.help]) end
    x = x + b:GetWidth() + 4
    bar.buttons[#bar.buttons + 1] = b
  end
  function bar:Select(key)
    self.selected = key
    for _, b in ipairs(self.buttons) do
      if HSQ.Skin and HSQ.Skin:Enabled() then
        b:SetStyle(b.key == key and "gold" or "stone")
      elseif b.key == key then b:LockHighlight() else b:UnlockHighlight() end
    end
    onSelect(key)
  end
  -- Many tabs or long words (German, Russian): when the row is wider than its
  -- place, the tabs first give up their side room, then shrink together.
  function bar:Fit(room)
    local n = #self.buttons
    if type(room) ~= "number" or room <= 1 or n == 0 then return end
    local gap, full, tight = 4, 0, 0
    for _, b in ipairs(self.buttons) do full, tight = full + b.wide, tight + math.min(b.wide, b.words) end
    local space = room - gap * (n - 1)
    local at = 0
    for _, b in ipairs(self.buttons) do
      local w = b.wide
      if full > space then
        w = math.min(b.wide, b.words)
        if tight > space then w = math.max(24, math.floor(w * space / tight)) end
      end
      b:SetWidth(w)
      b:ClearAllPoints()
      b:SetPoint("LEFT", self, "LEFT", at, 0)
      at = at + w + gap
      local fs = b.GetFontString and b:GetFontString()
      if fs and fs.SetWidth and fs.SetWordWrap then
        fs:SetWordWrap(false)
        fs:SetWidth(math.max(10, w - 8))
      end
    end
    self.fitted = room
  end
  local function fit()
    local w = bar:GetWidth()
    if type(w) ~= "number" or w <= 1 then w = parent and parent.GetWidth and parent:GetWidth() end
    if w ~= bar.fitted then bar:Fit(w) end
  end
  bar:SetScript("OnSizeChanged", fit)
  bar:SetScript("OnShow", fit)
  if parent and parent.HookScript then parent:HookScript("OnSizeChanged", fit) end
  return bar
end

-- A button that cycles through options: options = { {value, label} }, onChange(value).
-- Every choice in Hearthsquare is a dropdown menu (see W.Dropdown below).
function W.Cycle(parent, width, options, onChange)
  return W.Dropdown(parent, width or 150, options, onChange)
end

-- A dropdown menu: click it, a list of every option opens, click one to choose.
-- Same calls as W.Cycle (SetValue, SetOptions, .value). Long lists scroll with the mouse wheel.
local DROP_ROWS, DROP_ROW_H = 12, 20
local dropList, dropCatcher

-- "somebody is online": the game's own green dot (no font of ours has that sign)
W.ONLINE_DOT = "|TInterface\\COMMON\\Indicator-Green:12:12|t "

local function closeDropdown()
  if dropList then dropList:Hide() end
  if dropCatcher then dropCatcher:Hide() end
end
W.CloseDropdown = closeDropdown

local function buildDropList()
  -- clicking anywhere outside the list closes it
  dropCatcher = CreateFrame("Button", nil, UIParent)
  dropCatcher:SetAllPoints(UIParent)
  dropCatcher:SetFrameStrata("FULLSCREEN_DIALOG")
  dropCatcher:SetFrameLevel(1)
  dropCatcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  dropCatcher:SetScript("OnClick", closeDropdown)
  dropCatcher:Hide()
  dropList = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  dropList:SetFrameStrata("FULLSCREEN_DIALOG")
  dropList:SetFrameLevel(10)
  dropList:SetClampedToScreen(true)
  if HSQ.Skin and HSQ.Skin:Enabled() then
    HSQ.Skin:Dialog(dropList, { corner = 14 })
  elseif dropList.SetBackdrop then
    dropList:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    dropList:SetBackdropColor(HSQ.Skin:Role("panel", 0.97))
  end
  dropList.rows = {}
  for i = 1, DROP_ROWS do
    local r = CreateFrame("Button", nil, dropList)
    r:SetHeight(DROP_ROW_H)
    r:SetPoint("TOPLEFT", dropList, "TOPLEFT", 6, -6 - (i - 1) * DROP_ROW_H)
    r:SetPoint("RIGHT", dropList, "RIGHT", -6, 0)
    r.check = r:CreateTexture(nil, "ARTWORK")
    r.check:SetSize(14, 14)
    r.check:SetPoint("LEFT", 0, 0)
    r.check:SetTexture(W.TickArt())
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.text:SetPoint("LEFT", r.check, "RIGHT", 4, 0)
    r.text:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.text:SetJustifyH("LEFT")
    r.text:SetWordWrap(false)
    -- a thin line above an option that starts a new group (option.rule = true)
    r.rule = r:CreateTexture(nil, "ARTWORK")
    r.rule:SetHeight(1)
    r.rule:SetPoint("TOPLEFT", r, "TOPLEFT", 2, 0)
    r.rule:SetPoint("TOPRIGHT", r, "TOPRIGHT", -2, 0)
    r.rule:SetColorTexture(HSQ.Skin:Role("highlight", 0.45))
    r.rule:Hide()
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(HSQ.Skin:Role("highlight", 0.18))
    r:SetScript("OnClick", function(self)
      local owner = dropList.owner
      closeDropdown()
      if owner and self.option then
        owner:SetValue(self.option.value)
        owner.onChange(self.option.value)
      end
    end)
    dropList.rows[i] = r
  end
  dropList.more = dropList:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  dropList.more:SetPoint("BOTTOMRIGHT", -8, 4)
  dropList:EnableMouseWheel(true)
  dropList:SetScript("OnMouseWheel", function(self, delta)
    local n = #self.owner.options
    self.offset = math.max(0, math.min(n - DROP_ROWS, self.offset - delta * 3))
    self:Fill()
  end)
  function dropList:Fill()
    local owner, n = self.owner, #self.owner.options
    for i, r in ipairs(self.rows) do
      local o = owner.options[self.offset + i]
      r.option = o
      if o then
        r.text:SetText(L[o.label])
        r.check:SetShown(o.value == owner.value)
        r.rule:SetShown(o.rule == true and i > 1)
        r:Show()
      else
        r:Hide()
      end
    end
    self.more:SetText(n > DROP_ROWS and string.format("%d-%d / %d", self.offset + 1, math.min(n, self.offset + DROP_ROWS), n) or "")
  end
end

function W.Dropdown(parent, width, options, onChange)
  local skinned = HSQ.Skin and HSQ.Skin:Enabled()
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(width or 180, 24)
  if skinned then
    HSQ.Skin:EnsureFonts()
    b.plate = HSQ.Skin:Plate(b, hall() and "field" or "plate-quiet", "BACKGROUND")
  elseif b.SetBackdrop then
    b:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    b:SetBackdropColor(HSQ.Skin:Role("panel", 0.95))
  end
  b.text = b:CreateFontString(nil, "OVERLAY", skinned and "HSQInkBody" or "GameFontHighlight")
  b.text:SetPoint("LEFT", 8, 0)
  b.text:SetPoint("RIGHT", -24, 0)
  b.text:SetJustifyH("LEFT")
  b.text:SetWordWrap(false)
  b.arrow = b:CreateTexture(nil, "ARTWORK")
  b.arrow:SetSize(18, 18)
  b.arrow:SetPoint("RIGHT", -4, 0)
  b.arrow:SetTexture(hall() and HSQ.Skin:Path("drop") or "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 3, -3)
  hl:SetPoint("BOTTOMRIGHT", -3, 3)
  hl:SetColorTexture(HSQ.Skin:Role("highlight"))
  b.options, b.onChange = options, onChange
  -- (new look: a choice too long for its button is written a little smaller before it is cut)
  local function fit()
    if not hall() then return end
    local w = b:GetWidth()
    if type(w) == "number" then W.FitText(b.text, w - 32, 9) end
  end
  -- A word written before the button has its place (a page in a scroll frame) can stay
  -- undrawn, and writing the same word again does nothing: so take it away and write it
  -- once more when the button is on screen. (The Loot master's team menu was an empty box.)
  local function again()
    local words = b.text:GetText() -- (some menus carry a word of their own, not a choice)
    if type(words) ~= "string" or words == "" then return end
    b.text:SetText("")
    b.text:SetText(words)
    fit()
  end
  if hall() then
    b:HookScript("OnSizeChanged", fit)
    b:HookScript("OnShow", function() C_Timer.After(0, again) end)
  end
  function b:SetValue(v)
    self.value = v
    local words = v ~= nil and tostring(v) or ""
    for _, o in ipairs(self.options) do if o.value == v then words = L[o.label] break end end
    self.text:SetText(words)
    fit()
  end
  function b:SetOptions(opts) self.options = opts; self:SetValue(self.value) end
  function b:Open()
    if not dropList then buildDropList() end
    if dropList:IsShown() and dropList.owner == self then closeDropdown() return end
    dropList.owner = self
    -- start the list scrolled so the current choice is visible
    local idx = 1
    for i, o in ipairs(self.options) do if o.value == self.value then idx = i end end
    dropList.offset = math.max(0, math.min(#self.options - DROP_ROWS, idx - 3))
    local rows = math.min(DROP_ROWS, #self.options)
    -- (as wide as its longest line, so a narrow button does not cut the names in its menu)
    local wide = math.min(360, W.DropdownWidthFor(self.options, 0) + 6)
    dropList:SetSize(math.max(self:GetWidth(), 160, wide), rows * DROP_ROW_H + 12 + (#self.options > DROP_ROWS and 12 or 0))
    dropList:ClearAllPoints()
    dropList:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
    dropList:Fill()
    dropCatcher:Show()
    dropList:Show()
  end
  b:SetScript("OnClick", function(self) self:Open() end)
  b:SetScript("OnHide", function(self) if dropList and dropList.owner == self then closeDropdown() end end)
  if options[1] then b:SetValue(options[1].value) end
  return b
end

-- The name menu: right-click a row about a player and choose what to do with
-- them. A row of W.List or W.RichList has it when it carries member = name (a
-- guildmate) or menuName = name (any other player).
function W.NameMenuOptions(name)
  local Util, M = HSQ.Util, HSQ.Members
  if type(name) ~= "string" or name == "" or Util.IsSecret(name) then return {} end
  local me = M and M.me
  local member = M and M.Get and M:Get(name) or nil
  local opts = {}
  if name ~= me then
    opts[#opts + 1] = { value = "whisper", label = L["Whisper"] }
    if not (member and member.mobile) then opts[#opts + 1] = { value = "invite", label = L["Invite to group"] } end
    -- to the guild: only with the right to invite, and never a guildmate
    local O = HSQ.Officer
    if not member and O and O.CanGuildInvite and O:CanGuildInvite() then
      opts[#opts + 1] = { value = "guild", label = L["Invite to the guild"] }
    end
  end
  if HSQ.SocialPage and HSQ.SocialPage.Show then
    opts[#opts + 1] = { value = "page", label = name == me and L["Your page"] or L["See their page"] }
  end
  if member and HSQ.MemberCard and HSQ.MemberCard.Show then opts[#opts + 1] = { value = "card", label = L["Member card"] } end
  local P = HSQ.People
  if P and P.CanAddFriend and P:CanAddFriend(name) then opts[#opts + 1] = { value = "friend", label = L["Add friend"] } end
  if name ~= me then
    -- a game: both sides need Hearthsquare, so a guildmate or friend who is online
    local G, F = HSQ.Games, HSQ.Features
    if G and G.Known and G:Known(name) and G:Online(name) and HSQ.GameHall and HSQ.GameHall.Challenge
      and not (F and F.On and not F:On("games")) then
      opts[#opts + 1] = { value = "game", label = L["Challenge to a game"] }
    end
  end
  W.NameMenuExtras(name, opts)
  return opts
end

-- The lines every player menu ends with (added to `opts`; a thin line stands
-- above each group): my own book (a star, a note, are they online), Copy name,
-- then my blacklist and the game's Ignore list. The star, the note and the
-- check are only for people in the book.
function W.NameMenuExtras(name, opts)
  local Util, M, P, F = HSQ.Util, HSQ.Members, HSQ.People, HSQ.Features
  if type(name) ~= "string" or name == "" or Util.IsSecret(name) then return opts end
  local isMe = name == (M and M.me)
  local book = P and P.Get and not (F and F.On and not F:On("people"))
  local from = #opts
  if book and not isMe then
    local rec = P:Get(name)
    if rec then
      if not rec.black then opts[#opts + 1] = { value = "star", label = rec.star and L["Remove star"] or L["Add star"] } end
      opts[#opts + 1] = { value = "note", label = L["Write a note"] }
      if P:CanCheck(name) then opts[#opts + 1] = { value = "check", label = L["Check if online"] } end
    end
  end
  opts[#opts + 1] = { value = "copy", label = L["Copy name"] }
  if opts[from + 1] and from > 0 then opts[from + 1].rule = true end
  from = #opts
  if book and P.CanBlacklist and P:CanBlacklist(name) then
    opts[#opts + 1] = { value = "blacklist", label = P:Blacklisted(name) and L["Remove from blacklist"] or L["Add to blacklist"] }
  end
  if P and P.CanIgnore and P:CanIgnore(name) then
    opts[#opts + 1] = { value = "ignore", label = P:IsIgnored(name) and L["Stop ignoring"] or L["Ignore"] }
  end
  if opts[from + 1] then opts[from + 1].rule = true end
  return opts
end

-- Put a piece of text on the clipboard with the game's own call. Where the
-- client has none, the text goes into the chat box to be copied from there.
function W.CopyText(text)
  if type(text) ~= "string" or text == "" or HSQ.Util.IsSecret(text) then return false end
  if type(_G.CopyToClipboard) == "function" and pcall(_G.CopyToClipboard, text) then
    HSQ:Print(string.format(L["Copied: %s"], text))
    return true
  end
  HSQ.Util.OpenChat(text)
  return false
end

-- Do one of the menu's actions for a full name (never split).
function W.NameMenuAct(action, name)
  local Util, P = HSQ.Util, HSQ.People
  if type(name) ~= "string" or name == "" or Util.IsSecret(name) then return end
  if action == "whisper" then
    Util.Whisper(name)
  elseif action == "invite" then
    if HSQ.Officer and HSQ.Officer.Invite then HSQ.Officer:Invite(name, false) end
  elseif action == "page" then
    if HSQ.SocialPage and HSQ.SocialPage.Show then HSQ.SocialPage:Show(name) end
  elseif action == "card" then
    if HSQ.MemberCard and HSQ.MemberCard.Show then HSQ.MemberCard:Show(name) end
  elseif action == "friend" then
    if P and P.AddFriend then P:AddFriend(name) end
  elseif action == "guild" then
    W.Confirm("HSQ_NAME_GUILD_INVITE", string.format(L["Invite %s to the guild?"], name), function()
      if HSQ.Officer and HSQ.Officer.Invite and HSQ.Officer:Invite(name, true) then
        HSQ:Print(string.format(L["Asked the game to invite %s to the guild."], name))
      end
    end)
  elseif action == "game" then
    if HSQ.GameHall and HSQ.GameHall.Challenge then HSQ.GameHall:Challenge(name) end
  elseif action == "copy" then
    W.CopyText(name)
  elseif not P then
    return
  elseif action == "star" then
    local rec = P:Get(name)
    if rec then P:SetStar(name, not rec.star) end
  elseif action == "note" then
    if not P:Get(name) then return end
    W.AskText("HSQ_PEOPLE_NOTE", string.format(L["Your note about %s. Only you see it."], name), P:Note(name) or "",
      function(text) P:SetNote(name, text) end, P.NOTE_MAX)
  elseif action == "check" then
    -- (a who-search is only allowed from a click: this runs inside the menu's click)
    local asked, why = P:Check(name, true)
    if not asked and why == "wait" then HSQ:Print(L["One check every five seconds. Try again in a moment."]) end
  elseif action == "blacklist" then
    if P:Blacklisted(name) then
      if P:Unblacklist(name) then HSQ:Print(string.format(L["%s is off your blacklist."], name)) end
    elseif P:CanBlacklist(name) then
      W.AskText("HSQ_PEOPLE_BLACKLIST", string.format(L["Add %s to your blacklist? You can write why. Only you see it."], name), "",
        function(text)
          if P:Blacklist(name, text) then HSQ:Print(string.format(L["%s is on your blacklist now."], name)) end
        end, P.WHY_MAX, L["Add"])
    end
  elseif action == "ignore" then
    P:SetIgnored(name, not P:IsIgnored(name))
  end
end

-- Open the menu at the pointer. Returns true when it opened.
local nameMenu
function W.NameMenu(name)
  local opts = W.NameMenuOptions(name)
  if #opts == 0 then return false end
  if not nameMenu then
    -- the kit's dropdown list with an unseen button as its owner
    nameMenu = W.Dropdown(UIParent, 210, {}, function(action) W.NameMenuAct(action, nameMenu.target) end)
    nameMenu:SetHeight(2)
    nameMenu:SetAlpha(0)
    nameMenu:EnableMouse(false)
  end
  nameMenu.target = name
  nameMenu.value = nil
  nameMenu:SetOptions(opts)
  local x, y = 0, 0
  if _G.GetCursorPosition then x, y = _G.GetCursorPosition() end
  local s = tonumber(UIParent:GetEffectiveScale()) or 1
  if s <= 0 then s = 1 end
  nameMenu:ClearAllPoints()
  nameMenu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (tonumber(x) or 0) / s, (tonumber(y) or 0) / s)
  if dropList then dropList.owner = nil end -- (a second right-click opens the new menu, it does not close the old one)
  nameMenu:Open()
  hideMemberCard()
  return true
end

-- A menu of its own for any list row: the row carries
--   menu = { { label = text, onPick = function() ... end }, ... }
-- (or a function that gets the row and returns such a list), and a right-click
-- opens it at the pointer. Returns true when it opened.
local rowMenu
function W.RowMenu(entries)
  if type(entries) ~= "table" or #entries == 0 then return false end
  if not rowMenu then
    rowMenu = W.Dropdown(UIParent, 190, {}, function(i)
      local e = rowMenu.entries and rowMenu.entries[i]
      if e and type(e.onPick) == "function" then e.onPick() end
    end)
    rowMenu:SetHeight(2)
    rowMenu:SetAlpha(0)
    rowMenu:EnableMouse(false)
  end
  local opts = {}
  for i, e in ipairs(entries) do opts[i] = { value = i, label = e.label or "" } end
  rowMenu.entries = entries
  rowMenu.value = nil
  rowMenu:SetOptions(opts)
  local x, y = 0, 0
  if _G.GetCursorPosition then x, y = _G.GetCursorPosition() end
  local s = tonumber(UIParent:GetEffectiveScale()) or 1
  if s <= 0 then s = 1 end
  rowMenu:ClearAllPoints()
  rowMenu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (tonumber(x) or 0) / s, (tonumber(y) or 0) / s)
  if dropList then dropList.owner = nil end -- (a second right-click opens the new menu, it does not close the old one)
  rowMenu:Open()
  hideMemberCard()
  W.rowMenu = rowMenu
  return true
end

-- Ask for a whole number in the game's small pop-up with a box ("How many?").
-- onAccept(n) runs with a number from min to max (1 and 9999 when not given;
-- min 0 lets the player answer 0).
function W.AskCount(text, current, onAccept, max, min)
  max, min = max or 9999, min or 1
  local function read(box)
    local n = tonumber(box and box.GetText and box:GetText() or "")
    if not n then return end
    n = math.floor(n)
    if n >= min then onAccept(math.min(n, max)) end
  end
  StaticPopupDialogs["HSQ_ASK_COUNT"] = {
    text = text, button1 = L["Save"], button2 = L["Cancel"], hasEditBox = true, maxLetters = 4,
    OnShow = function(self)
      local e = self.editBox or self.EditBox
      if not e then return end
      e:SetText(current and tostring(current) or "")
      if e.HighlightText then e:HighlightText() end
      if e.SetFocus then e:SetFocus() end
    end,
    OnAccept = function(self) read(self.editBox or self.EditBox) end,
    EditBoxOnEnterPressed = function(self)
      read(self)
      if _G.StaticPopup_Hide then _G.StaticPopup_Hide("HSQ_ASK_COUNT") end
    end,
    EditBoxOnEscapePressed = function() if _G.StaticPopup_Hide then _G.StaticPopup_Hide("HSQ_ASK_COUNT") end end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  local dialog = StaticPopup_Show("HSQ_ASK_COUNT")
  if type(dialog) == "table" then W.ShowDim(dialog) end
end

-- Ask for one line of text in the game's small pop-up with a box. onAccept(text)
-- runs with what was typed (it may be empty). accept: the word on the first
-- button ("Save" when not given).
function W.AskText(id, text, current, onAccept, maxLetters, accept)
  local function read(box)
    local typed = box and box.GetText and box:GetText() or ""
    onAccept(type(typed) == "string" and typed or "")
  end
  StaticPopupDialogs[id] = {
    text = text, button1 = accept or L["Save"], button2 = L["Cancel"], hasEditBox = true,
    maxLetters = maxLetters or 80, editBoxWidth = 260,
    OnShow = function(self)
      local e = self.editBox or self.EditBox
      if not e then return end
      e:SetText(current or "")
      if e.HighlightText then e:HighlightText() end
      if e.SetFocus then e:SetFocus() end
    end,
    OnAccept = function(self) read(self.editBox or self.EditBox) end,
    EditBoxOnEnterPressed = function(self)
      read(self)
      if _G.StaticPopup_Hide then _G.StaticPopup_Hide(id) end
    end,
    EditBoxOnEscapePressed = function() if _G.StaticPopup_Hide then _G.StaticPopup_Hide(id) end end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  local dialog = StaticPopup_Show(id)
  if type(dialog) == "table" then W.ShowDim(dialog) end
end

-- What a click on a list row does. Right-click: the row's own menu when it
-- has one, else the name menu on a row about a player. Shift-click on a row
-- about a player: whisper. Anything else: the row's own onClick.
function W.RowClick(row, button, onClick)
  local d = row and row.data
  if type(d) ~= "table" then return end
  local name = d.member or d.menuName
  if type(name) ~= "string" or name == "" then name = nil end
  if button == "RightButton" then
    local menu = d.menu
    if type(menu) == "function" then menu = menu(d) end
    if type(menu) == "table" and #menu > 0 then W.RowMenu(menu) return end
    if name then W.NameMenu(name) end
    return
  end
  if name and not W.IsMe(name) and type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() then
    return HSQ.Util.Whisper(name)
  end
  if onClick then onClick(d) end
end

-- Edit boxes that accept shift-clicked item links.
local linkBoxes = {}

-- A shift-click on a stack in the bags (or on a vendor's goods) does two things
-- in the game: it offers the item's link, and when nobody took the link it
-- opens the small window that splits the stack. The chat box is spared the
-- second (the game sees that chat took the link); an add-on's box is not, so
-- the split window opened on top of every item put into one of these boxes
-- (the user, 2026-12-14). So when a box here has just taken a link, the split
-- window that this very click opens is closed again. Nothing else changes:
-- with no box of ours in focus a shift-click splits a stack as always.
-- With a controller the split window is part of the game's own controller
-- handling and is left alone. Closing it writes one field of the clicked bag
-- button (hasStackSplit) from add-on code; the game reads that field only
-- when the button hides, to close this same window, so nothing is blocked.
local linkClick = false -- true from a taken link until that click is over (the next frame)
local function splitWindow()
  local S = _G.StackSplitFrame
  if type(S) ~= "table" or type(S.IsShown) ~= "function" or type(S.Hide) ~= "function" then return nil end
  local IU = _G.InputUtil
  if type(IU) == "table" and type(IU.IsGamepadUIEnabled) == "function" then
    local ok, on = pcall(IU.IsGamepadUIEnabled)
    if not ok or on then return nil end
  end
  return S
end
local function linkTaken()
  local S = splitWindow()
  if not S or linkClick then return end
  if not W.splitHooked and type(S.HookScript) == "function" then
    W.splitHooked = true
    -- the game opens it right after the link was offered, inside the same click
    S:HookScript("OnShow", function(self) if linkClick then pcall(self.Hide, self) end end)
  end
  -- one that is open already is only moved to the clicked stack, and tells nobody
  local wasShown, wasOwner = S:IsShown() and true or false, S.owner
  linkClick = true
  local function over()
    linkClick = false
    -- (a key held down while it was open: the game lets go of that key when the window
    -- closes, which an add-on must not set off, so it stays)
    if type(S.down) == "table" and next(S.down) ~= nil then return end
    if S:IsShown() and (not wasShown or S.owner ~= wasOwner) then pcall(S.Hide, S) end
  end
  if _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(0, over) else over() end
end

-- A box that takes shift-clicked links while it has the cursor.
function W.TakeLinks(e)
  linkBoxes[#linkBoxes + 1] = e
  if not W.linkHooked and hooksecurefunc then
    -- shift-clicked links reach ChatFrameUtil.InsertLink on current clients;
    -- older ones use the ChatEdit_InsertLink global. Hook whichever exists.
    local function onLink(text)
      local took = false
      if HSQ.Util.IsSecret(text) then return end -- a link the game hides cannot be read
      for _, box in ipairs(linkBoxes) do
        if box:IsVisible() and box:HasFocus() and type(text) == "string" then
          box:Insert(text)
          took = true
        end
      end
      if took then pcall(linkTaken) end
    end
    local CFU = _G.ChatFrameUtil
    if CFU and type(CFU.InsertLink) == "function" then
      hooksecurefunc(CFU, "InsertLink", onLink); W.linkHooked = true
    elseif _G.ChatEdit_InsertLink then
      hooksecurefunc("ChatEdit_InsertLink", onLink); W.linkHooked = true
    end
  end
  return e
end
function W.LinkBox(parent, width) return W.TakeLinks(W.EditBox(parent, width)) end

-- Row text may wrap onto a second line instead of ending in "...". A name must
-- never break in half, so the space inside a known name is made a no-break space.
local NBSP = "\194\160"
function W.GlueName(text, name)
  if type(text) ~= "string" or type(name) ~= "string" or not name:find(" ", 1, true) then return text end
  local glued = name:gsub(" ", NBSP)
  local out, from = {}, 1
  while true do
    local s, e = text:find(name, from, true)
    if not s then break end
    out[#out + 1] = text:sub(from, s - 1)
    out[#out + 1] = glued
    from = e + 1
  end
  out[#out + 1] = text:sub(from)
  return table.concat(out)
end

-- Let a font string wrap to `lines` lines (nil or false: one line, cut at the edge).
local function setWrap(fs, lines)
  fs.wraps = lines and true or false
  fs:SetWordWrap(fs.wraps)
  if fs.SetMaxLines then fs:SetMaxLines(lines or 1) end
end
W.SetWrap = setWrap

-- What tells the rows of a list apart: a stripe on every second one, or in the new
-- look a thin line under each. i = the row's place on screen.
function W.Stripe(r, i)
  if hall() then hall():RowLine(r)
  elseif HSQ.Skin and HSQ.Skin:Enabled() and i % 2 == 0 then
    local z = r:CreateTexture(nil, "BACKGROUND")
    z:SetAllPoints()
    z:SetColorTexture(HSQ.Skin:Role("zebra"))
  end
end

-- A scrolling list with columns. Rows are reused, so long lists stay light.
--   columns = { {key, label, width, align, font, wrap}, ... }   wrap = true: the
--     cell may take two lines (give the list a row height of 28 or more)
--   list:SetData(rows) where each row is { [key] = text, onClick = fn, tooltip = {title, body}, member }
--   list.emptyText, list.emptySketch, list.emptyHint: what an empty list shows
--   list.bar: the kit's scroll bar, at the right below the header while rows are hidden
function W.List(parent, columns, rowHeight)
  rowHeight = rowHeight or 20
  local list = CreateFrame("Frame", nil, parent)
  list.offset, list.data, list.rows = 0, {}, {}
  local header = CreateFrame("Frame", nil, list)
  header:SetPoint("TOPLEFT")
  header:SetPoint("TOPRIGHT")
  header:SetHeight(18)
  if HSQ.Skin and HSQ.Skin:Enabled() then
    header:SetHeight(22)
    local band = header:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    band:SetColorTexture(HSQ.Skin:Role("band"))
    local line = header:CreateTexture(nil, "BORDER")
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT")
    line:SetColorTexture(HSQ.Skin:Role("rule"))
    HSQ.Util.Crisp(line)
  end
  local x = 4
  for _, c in ipairs(columns) do
    local t = W.Text(header, L[c.label], "GameFontNormalSmall", c.align)
    t:SetPoint("LEFT", header, "LEFT", x, 0)
    t:SetWidth(c.width)
    -- a column headed with one of the guild's words explains it (HSQ.Glossary)
    local key = HSQ.Glossary and HSQ.Glossary.KeyFor(c.label)
    if key then HSQ.Glossary.AttachLabel(t, key, header) end
    x = x + c.width + 6
  end
  local footer = W.Text(list, "", "GameFontDisableSmall", "RIGHT")
  footer:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -4, 2)
  list.footer = footer

  -- the column that holds the name, where the "(You)" tag goes
  local nameCol = 1
  for ci, c in ipairs(columns) do if c.key == "name" then nameCol = ci; break end end
  local function visibleCount()
    return math.max(1, math.floor((list:GetHeight() - 40) / rowHeight))
  end
  local function row(i)
    local r = list.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, list)
    r:SetHeight(rowHeight)
    r:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -(i - 1) * rowHeight)
    r:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(HSQ.Skin:Role("highlight"))
    W.Stripe(r, i)
    -- the picked row (rows with selected = true) stays marked
    r.sel = r:CreateTexture(nil, "BORDER")
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(HSQ.Skin:Role("rowChosen"))
    r.sel:Hide()
    r.cells = {}
    local cx = 4
    for ci, c in ipairs(columns) do
      local fs = W.Text(r, "", c.font or "GameFontHighlightSmall", c.align)
      fs:SetPoint("LEFT", r, "LEFT", cx, 0)
      fs:SetWidth(c.width)
      setWrap(fs, c.wrap and 2 or nil)
      if c.wrap then fs:SetHeight(rowHeight) end
      r.cells[ci] = fs
      cx = cx + c.width + 6
    end
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, button) W.RowClick(self, button, self.data and self.data.onClick) end)
    r:SetScript("OnEnter", function(self)
      if memberCard(self, self.data) then return end
      local tip = self.data and self.data.tooltip
      if tip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if tip.link then GameTooltip:SetHyperlink(tip.link) else
          GameTooltip:SetText(tip.title or "", 1, 0.82, 0)
          if tip.body then GameTooltip:AddLine(tip.body, 1, 1, 1, true) end
        end
        GameTooltip:Show()
      end
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide(); hideMemberCard() end)
    list.rows[i] = r
    return r
  end

  function list:Refresh()
    local n = visibleCount()
    local maxOffset = math.max(0, #self.data - n)
    -- chat-style lists keep the newest line at the bottom until you scroll up
    if self.stickToBottom and self.atBottom ~= false then self.offset = maxOffset end
    if self.offset > maxOffset then self.offset = maxOffset end
    if self.stickToBottom then self.atBottom = self.offset >= maxOffset end
    for i = 1, n do
      local r = row(i)
      local d = self.data[self.offset + i]
      r.data = d
      if d then
        if hall() then hall():ListRow(r, d[columns[nameCol].key], r.cells[nameCol], r.cells, d) end
        for ci, c in ipairs(columns) do
          local v = d[c.key] ~= nil and tostring(d[c.key]) or ""
          if c.wrap and d.member then v = W.GlueName(v, d.member) end
          if d.own and ci == nameCol then v = W.OwnName(v, true) end
          r.cells[ci]:SetText(v)
        end
        W.MarkOwn(r, d.own)
        r.sel:SetShown(d.selected and true or false)
        -- leave room for the scroll bar while it shows
        r:SetPoint("RIGHT", list, "RIGHT", maxOffset > 0 and -(BAR_W + 8) or 0, 0)
        r:Show()
      else
        r:Hide()
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
    self.bar:SetRange(maxOffset, self.offset, n)
    if #self.data > n then
      self.footer:SetText(string.format(L["%d-%d of %d (scroll for more)"], self.offset + 1, math.min(#self.data, self.offset + n), #self.data))
    else
      self.footer:SetText("")
    end
    -- an empty list says so in the upper third, under its header
    if #self.data == 0 then
      if not self.emptyBox then
        self.emptyBox = W.Empty(self)
        self.emptyBox:ClearAllPoints()
        self.emptyBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, 0)
        self.emptyBox:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", 0, 0)
        self.empty, self.sketch = self.emptyBox.line, self.emptyBox.sketch
      end
      self.emptyBox:Set(self.emptyText or L["Nothing here yet."], self.emptyHint, self.emptySketch)
      self.emptyBox:Show()
    elseif self.emptyBox then
      self.emptyBox:Hide()
    end
  end
  function list:SetData(rows)
    self.data = rows or {}
    self:Refresh()
  end
  list.bar = W.ScrollBar(list, function(v)
    list.offset = math.floor(v + 0.5)
    if list.stickToBottom then list.atBottom = list.offset >= math.max(0, #list.data - visibleCount()) end
    list:Refresh()
  end)
  list.bar:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", -2, -2)
  list.bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -2, 16)
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta)
    self.offset = math.max(0, self.offset - delta * 3)
    if self.stickToBottom then self.atBottom = delta < 0 and self.offset >= math.max(0, #self.data - visibleCount()) end
    self:Refresh()
  end)
  list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
  return list
end

-- Simple date formatting for screens.
function W.When(t)
  if not t then return "" end
  return date("%a %d %b, %H:%M", t)
end

-- A section body with tabs: tabs = {{key,label}}, builders[key](frame) builds each tab,
-- events refresh the visible tab.
function W.TabbedSection(body, tabs, builders, events)
  local frames = {}
  local function show(key)
    -- (first of all: a tab that reads something as it comes up can ask the whole page to
    -- redraw before this function ends, and that redraw goes by body.tab. Set last, it
    -- showed the tab before it again and left the clicked tab's page blank.)
    body.tab = key
    for k, fr in pairs(frames) do fr:SetShown(k == key) end
    -- a tab whose feature is switched off shows one card instead (UI/FeaturesPage.lua)
    local off = HSQ.FeatureCover and HSQ.FeatureCover:Tab(body, key, frames[key])
    if not off and frames[key] and frames[key].Refresh then frames[key]:Refresh() end
  end
  local bar = W.Tabs(body, tabs, show)
  body.tabs = bar
  bar:SetPoint("TOPLEFT", 0, 0)
  bar:SetPoint("RIGHT", body, "RIGHT", 0, 0)
  local kit = hall()
  if kit then kit:PlaceTabs(bar, body) end
  for _, t in ipairs(tabs) do
    local fr = CreateFrame("Frame", nil, body)
    if kit then kit:PlaceTab(fr, body)
    else
      fr:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -10)
      fr:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
    end
    builders[t.key](fr)
    frames[t.key] = fr
  end
  body.frames = frames
  body.Refresh = function() show(body.tab or tabs[1].key) end
  bar:Select(tabs[1].key)
  for _, ev in ipairs(events or {}) do
    HSQ:On(ev, function() if body:IsVisible() then body.Refresh() end end)
  end
end

-- Confirmation dialog (uses the game's popup system).
function W.Confirm(id, text, onAccept)
  StaticPopupDialogs[id] = {
    text = text, button1 = L["Yes"], button2 = L["No"], OnAccept = onAccept,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  local dialog = StaticPopup_Show(id)
  if type(dialog) == "table" then W.ShowDim(dialog) end
end

-- The dim layer: a soft dark layer over the Hearthsquare window while one of its
-- pop-ups is open. It follows its pop-ups: gone as soon as none is shown, however
-- they were closed (it checks every frame while it is up, so it is never left behind).
--   W.Dim(popup, over)      for the addon's own pop-up windows: dims while it shows
--   W.ShowDim(frame, over)  dim now, until that frame hides (W.Confirm uses it)
-- over: the window to dim (the Loot Atlas, say); the Hearthsquare window when nil.
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }
local dimLayer
local function mainFrame() return HSQ.MainWindow and HSQ.MainWindow.frame end

local function buildDim()
  dimLayer = CreateFrame("Frame", nil, UIParent)
  dimLayer.tex = dimLayer:CreateTexture(nil, "BACKGROUND")
  dimLayer.tex:SetAllPoints()
  dimLayer.tex:SetColorTexture(HSQ.Skin:Role("dim"))
  -- the window under it cannot be clicked while a pop-up waits for an answer
  dimLayer:EnableMouse(true)
  dimLayer.owners = {}
  dimLayer.on = false
  dimLayer:Hide()
  dimLayer:SetScript("OnUpdate", function() W.UpdateDim() end)
  W.DimLayer = dimLayer
end

---------------------------------------------------------------------------
-- What lies on top
---------------------------------------------------------------------------
-- Hearthsquare's windows share the layer of the bags and the game's own windows,
-- so whatever was opened or clicked last is in front (the user, 2026-12-25). Its
-- small cards ("card") stay over its windows, but not over the bags for good.
local stack = { window = {}, card = {} }
W.WindowStack = stack

local function raise(f)
  if not (f and f.Raise) then return end
  -- (a window with a button the game protects cannot be moved about in a fight)
  if _G.InCombatLockdown and _G.InCombatLockdown() and f.IsProtected and f:IsProtected() then return end
  f:Raise()
end
local function depth(f) local n = f.GetFrameLevel and f:GetFrameLevel(); return type(n) == "number" and n or 0 end

-- A click or a new window can bring a Hearthsquare window over its cards: back over it.
function W.TidyStack()
  local top = -1
  for _, f in ipairs(stack.window) do if f:IsVisible() then top = math.max(top, depth(f)) end end
  local under = {}
  for _, f in ipairs(stack.card) do if f:IsVisible() and depth(f) < top then under[#under + 1] = f end end
  table.sort(under, function(a, b) return depth(a) < depth(b) end)
  for _, f in ipairs(under) do raise(f) end
end

-- For a window with its own OnShow script: call it there (that script replaces the one below).
function W.Front(f) raise(f); W.TidyStack() end

-- The game lifts a clicked window itself, a moment after the click; its cards then
-- have to follow. The game's mouse is listened to only while a card is on screen,
-- never for the right button and never while the camera turns: windows that change
-- places then could bring the cursor back (the user, 2026-12-25).
local watch
local function cardUp() for _, f in ipairs(stack.card) do if f:IsVisible() then return true end end return false end
local function turning() return type(_G.IsMouselooking) == "function" and _G.IsMouselooking() == true end
local function listen()
  if not watch then
    watch = CreateFrame("Frame")
    watch:SetScript("OnEvent", function(self, _, button)
      if not cardUp() then self:UnregisterEvent("GLOBAL_MOUSE_DOWN") return end -- (a card that went without a word)
      if button ~= "LeftButton" or turning() then return end
      C_Timer.After(0, function() if not turning() then W.TidyStack() end end)
    end)
  end
  if cardUp() then watch:RegisterEvent("GLOBAL_MOUSE_DOWN") else watch:UnregisterEvent("GLOBAL_MOUSE_DOWN") end
end

function W.Stack(f, kind)
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true)
  local list = stack[kind or "window"]
  list[#list + 1] = f
  f:HookScript("OnShow", W.Front)
  raise(f) -- (a frame is born shown)
  if kind == "card" then
    f:HookScript("OnShow", listen)
    f:HookScript("OnHide", listen)
    listen()
  end
end

function W.UpdateDim()
  if not dimLayer then return end
  local keep, top = {}, nil
  for _, o in ipairs(dimLayer.owners) do
    if o.IsVisible and o:IsVisible() then keep[#keep + 1] = o; top = o end
  end
  dimLayer.owners = keep
  local main = top and (rawget(top, "hsqDimOver") or mainFrame())
  local on = top ~= nil and main ~= nil and main.IsVisible ~= nil and main:IsVisible() and true or false
  if on then
    -- just under the newest pop-up: one layer of drawing below it, high in that layer
    local strata = top.GetFrameStrata and top:GetFrameStrata()
    local idx = 5
    for i, s in ipairs(STRATA) do if s == strata then idx = i end end
    if idx > 4 then
      dimLayer:SetFrameStrata(STRATA[idx - 1])
      dimLayer:SetFrameLevel(2000)
    else
      local level = top.GetFrameLevel and top:GetFrameLevel()
      dimLayer:SetFrameStrata(STRATA[idx])
      dimLayer:SetFrameLevel(type(level) == "number" and math.max(0, level - 1) or 0)
    end
    dimLayer:ClearAllPoints()
    dimLayer:SetAllPoints(main)
    dimLayer:Show()
  else
    dimLayer:Hide()
  end
  dimLayer.on = on
end

function W.ShowDim(owner, over)
  if type(owner) ~= "table" then return end
  if not dimLayer then buildDim() end
  if over then rawset(owner, "hsqDimOver", over) end
  for _, o in ipairs(dimLayer.owners) do if o == owner then W.UpdateDim() return end end
  dimLayer.owners[#dimLayer.owners + 1] = owner
  W.UpdateDim()
end

function W.Dim(popup, over)
  if type(popup) ~= "table" or popup.hsqDims then return popup end
  popup.hsqDims = true
  if over then rawset(popup, "hsqDimOver", over) end
  popup:HookScript("OnShow", function(self) W.ShowDim(self) end)
  popup:HookScript("OnHide", function() W.UpdateDim() end)
  -- a pop-up made on show (frames start shown) dims at once
  if popup.IsVisible and popup:IsVisible() then W.ShowDim(popup) end
  return popup
end

-- Dialog and pop-up background: leather with the gold-trimmed frame in the
-- Hearthsquare look, the game's dark dialog box otherwise.
function W.DialogBackdrop(f, corner)
  if HSQ.Skin and HSQ.Skin:Enabled() then
    HSQ.Skin:Dialog(f, { corner = corner })
  elseif f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      tile = true, tileSize = 32, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
  end
end


---------------------------------------------------------------------------
-- Shared page parts (used by every section so pages look like one set)
---------------------------------------------------------------------------
-- A section card: lighter parchment with a gold edge and a small heading.
-- Put content on card.body. Without the Hearthsquare look: a plain frame.
function W.Card(parent, title)
  local card = CreateFrame("Frame", nil, parent)
  if HSQ.Skin and HSQ.Skin:Enabled() then HSQ.Skin:Card(card) end
  local top = 0
  if title then
    card.title = W.Text(card, title, "GameFontNormalLarge", nil, true)
    if HSQ.Skin then card.title:SetTextColor(HSQ.Skin:Color(card, "heading")) end
    card.title:SetPoint("TOPLEFT", 14, -10)
    top = 34
  end
  card.body = CreateFrame("Frame", nil, card)
  card.body:SetPoint("TOPLEFT", 12, -(top + 2))
  card.body:SetPoint("BOTTOMRIGHT", -12, 10)
  function card:SetTitle(t) if self.title then self.title:SetText(t) end end
  if hall() then hall():Card(card) end
  return card
end

-- A stat tile: icon, big value and a small label (Tanks 2/2, Your Warmarks 120).
function W.StatTile(parent, iconName, label, width)
  local t = CreateFrame("Frame", nil, parent)
  t:SetSize(width or 150, 52)
  if HSQ.Skin and HSQ.Skin:Enabled() then HSQ.Skin:Card(t) end
  t.icon = t:CreateTexture(nil, "ARTWORK")
  t.icon:SetSize(28, 28)
  t.icon:SetPoint("LEFT", 12, 0)
  t.icon:SetTexture(HSQ.Skin and HSQ.Skin:IconPath(iconName) or iconName)
  t.value = W.Text(t, "", "GameFontNormalLarge")
  t.value:SetPoint("TOPLEFT", t.icon, "TOPRIGHT", 10, 2)
  t.label = W.Text(t, label or "", "GameFontDisableSmall")
  t.label:SetPoint("BOTTOMLEFT", t.icon, "BOTTOMRIGHT", 10, -2)
  -- long text is cut off at the tile's edge instead of spilling out
  for _, fs in ipairs({ t.value, t.label }) do
    fs:SetPoint("RIGHT", t, "RIGHT", -8, 0)
    fs:SetWordWrap(false)
  end
  if hall() then hall():Tile(t) end
  function t:Set(value, labelText)
    self.value:SetText(value ~= nil and tostring(value) or "")
    if labelText then self.label:SetText(labelText) end
  end
  -- a tile labelled with one of the guild's words (Warmarks, Crowns, Kudos...) explains it
  if t.EnableMouse and t.HookScript then
    t:EnableMouse(true)
    t:HookScript("OnEnter", function(self)
      local g = HSQ.Glossary
      local key = g and g.KeyFor(self.label:GetText())
      if key then g.Show(self, key) end
    end)
    t:HookScript("OnLeave", function() GameTooltip:Hide() end)
  end
  return t
end

-- Shrink a line of text until it fits `width` (never below minSize points), so a
-- long label in a narrow tile reads whole instead of ending in dots. Safe to
-- call again whenever the text or the room changes.
function W.FitText(fs, width, minSize)
  if not (fs and fs.GetFont and fs.SetFont) or type(width) ~= "number" or width < 10 then return end
  local font, size, flags = fs:GetFont()
  if type(font) ~= "string" or type(size) ~= "number" then return end
  fs.fitBase = fs.fitBase or size
  size = fs.fitBase
  fs:SetFont(font, size, flags)
  local measure = fs.GetUnboundedStringWidth or fs.GetStringWidth
  for _ = 1, 6 do
    local w = measure and measure(fs)
    if type(w) ~= "number" or w <= width or size <= (minSize or 8) then break end
    size = size - 0.5
    fs:SetFont(font, size, flags)
  end
end

-- Lay stat tiles out in one even row across the top of a page. Returns the
-- height used (so the next thing can start below it).
function W.LayoutTiles(parent, tiles, gap, y)
  gap, y = gap or 10, y or 0
  local w = parent:GetWidth()
  if type(w) ~= "number" or w < 10 or #tiles == 0 then return 52 end
  local tw = math.floor((w - gap * (#tiles - 1)) / #tiles)
  for i, t in ipairs(tiles) do
    t:ClearAllPoints()
    t:SetSize(tw, 52)
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", (i - 1) * (tw + gap), -y)
  end
  return 52
end

-- A small label above an input box, dropdown or any control. Leave 16 pixels
-- of room above the control for it.
function W.Label(parent, text, control)
  local fs = W.Text(parent, text, "GameFontNormalSmall")
  fs:SetPoint("BOTTOMLEFT", control, "TOPLEFT", 2, 3)
  control.label = fs
  return fs
end

-- A search box: grey hint while empty, onChange(text) as you type.
function W.SearchBox(parent, width, hint, onChange)
  local e = W.EditBox(parent, width or 180)
  e.hint = W.Text(e, hint or L["Search..."], "GameFontDisableSmall")
  e.hint:SetPoint("LEFT", 10, 0)
  local function update() e.hint:SetShown((e:GetText() or "") == "" and not e:HasFocus()) end
  e:HookScript("OnEditFocusGained", update)
  e:HookScript("OnEditFocusLost", update)
  e:SetScript("OnTextChanged", function(self)
    update()
    if onChange then onChange(HSQ.Util.Trim(self:GetText() or "")) end
  end)
  return e
end

-- A meter: a bar filled to a fraction, with text on it (Tanks 2/2, attendance 80%).
--   m:Set(fraction 0..1, text, full) - full = true draws it in green-gold
function W.Meter(parent, width, height)
  local m = CreateFrame("Frame", nil, parent)
  m:SetSize(width or 140, height or 16)
  local bg = m:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(HSQ.Skin:Role("track"))
  m.fill = m:CreateTexture(nil, "BORDER")
  m.fill:SetPoint("TOPLEFT"); m.fill:SetPoint("BOTTOMLEFT")
  m.fill:SetColorTexture(HSQ.Skin:Role("fill"))
  m.text = W.Text(m, "", "GameFontHighlightSmall", "CENTER")
  m.text:SetPoint("CENTER", 0, 0)
  if hall() then hall():Meter(m) end
  m.fraction = 0
  local function draw()
    local w = m:GetWidth()
    if type(w) ~= "number" then return end
    m.fill:SetWidth(math.max(0.001, w * m.fraction))
    m.fill:SetShown(m.fraction > 0)
  end
  function m:Set(fraction, text, full)
    self.fraction = math.max(0, math.min(1, tonumber(fraction) or 0))
    self.fill:SetColorTexture(HSQ.Skin:Role(full and "good" or "fill"))
    self.text:SetText(text or "")
    draw()
  end
  m:SetScript("OnSizeChanged", draw)
  return m
end

-- A simple column chart (gold over time, raids per week).
--   chart:SetData({ { label, value, tip }, ... }, caption)   oldest first; label is a short date
function W.BarChart(parent)
  local c = CreateFrame("Frame", nil, parent)
  c.bars, c.data = {}, {}
  c.top = W.Text(c, "", "GameFontDisableSmall")
  c.top:SetPoint("TOPLEFT", 0, 0)
  c.first = W.Text(c, "", "GameFontDisableSmall")
  c.first:SetPoint("BOTTOMLEFT", 0, 0)
  c.last = W.Text(c, "", "GameFontDisableSmall", "RIGHT")
  c.last:SetPoint("BOTTOMRIGHT", 0, 0)
  c.empty = W.Text(c, "", "GameFontDisable", "CENTER")
  c.empty:SetPoint("CENTER", 0, 0)
  local base = HSQ.Util.Crisp(c:CreateTexture(nil, "ARTWORK"))
  base:SetHeight(1)
  base:SetPoint("BOTTOMLEFT", 0, 14); base:SetPoint("BOTTOMRIGHT", 0, 14)
  base:SetColorTexture(HSQ.Skin:Role("rule"))
  local function draw()
    local w, h = c:GetWidth(), c:GetHeight()
    local n = #c.data
    for i = n + 1, #c.bars do c.bars[i]:Hide() end
    c.empty:SetShown(n == 0)
    c.empty:SetText(n == 0 and (c.emptyText or L["Nothing here yet."]) or "")
    if type(w) ~= "number" or type(h) ~= "number" or n == 0 then return end
    local max = 0
    for _, d in ipairs(c.data) do if (d.value or 0) > max then max = d.value end end
    local room = math.max(10, h - 14 - 16) -- above the baseline, below the top caption
    local gap = n > 40 and 1 or 3
    local bw = math.max(1, (w - gap * (n - 1)) / n)
    for i, d in ipairs(c.data) do
      local b = c.bars[i]
      if not b then
        b = CreateFrame("Frame", nil, c)
        b.tex = b:CreateTexture(nil, "ARTWORK")
        b.tex:SetAllPoints()
        b.tex:SetColorTexture(HSQ.Skin:Role("fill"))
        if hall() then hall():Column(b) end
        b:SetScript("OnEnter", function(self)
          if not self.d then return end
          GameTooltip:SetOwner(self, "ANCHOR_TOP")
          GameTooltip:SetText(self.d.label or "", 1, 0.82, 0)
          GameTooltip:AddLine(self.d.tip or tostring(self.d.value or ""), 1, 1, 1)
          GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        c.bars[i] = b
      end
      b.d = d
      b:ClearAllPoints()
      b:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", (i - 1) * (bw + gap), 15)
      b:SetSize(bw, math.max(1, room * (max > 0 and (d.value or 0) / max or 0)))
      b:Show()
    end
    c.top:SetText(c.data[1] and (c.caption or "") or "")
    c.first:SetText(c.data[1].label or "")
    c.last:SetText(n > 1 and (c.data[n].label or "") or "")
  end
  function c:SetData(points, caption)
    self.data, self.caption = points or {}, caption
    draw()
  end
  c:SetScript("OnSizeChanged", draw)
  return c
end

-- A scrolling list of rich rows: item or class icon, a colored title and a grey line.
--   list:SetData({ { icon, setIcon, title, color = {r,g,b}, line, right, link, tooltip = {title, body},
--                    selected, onClick } })
--   list.rightWidth: room for the right-hand text (default 100).
--   list.rightOneLine = true: the right-hand text stays on one line (set before the first SetData).
--   list.emptyText, list.emptySketch, list.emptyHint: what an empty list shows (W.Empty).
--   list.wrapLines = true: the grey line may take two lines instead of ending in
--     "..." (the title, often a name, stays on one line). Best with rows of 44 or more.
--   list.bar: the kit's scroll bar at the right edge, shown while rows are hidden.
local function wrapRow(r, on)
  setWrap(r.line, on and 2 or nil)
  -- (written from the top: a text too long for its two lines keeps the room of all its
  -- lines, and the game centres the two it draws in that room, a line too low and over
  -- the row below)
  if r.line.SetJustifyV then r.line:SetJustifyV(on and "TOP" or "MIDDLE") end
  r.line:ClearAllPoints()
  if on then
    r.line:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -2)
  else
    r.line:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", r.lineIn or 8, r.lineDrop or 2)
  end
  -- (ClearAllPoints took the right edge too: without it the line runs under the right-hand text)
  r.line:SetPoint("RIGHT", r, "RIGHT", -((r.rightW or 100) + 10), 0)
end

function W.RichList(parent, rowHeight)
  rowHeight = rowHeight or 40
  local list = CreateFrame("Frame", nil, parent)
  list.rows, list.data, list.offset = {}, {}, 0
  local function count() return math.max(1, math.floor((list:GetHeight() or rowHeight) / rowHeight)) end
  function list:Refresh()
    local n = count()
    self.offset = math.max(0, math.min(self.offset, #self.data - n))
    local scrolls = #self.data > n
    local inset = scrolls and (BAR_W + 8) or 0
    for i = 1, n do
      local r = self.rows[i]
      if not r then
        r = CreateFrame("Button", nil, self)
        r:SetHeight(rowHeight)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
        r:SetPoint("RIGHT", self, "RIGHT", 0, 0)
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("rowHover"))
        W.Stripe(r, i)
        r.sel = r:CreateTexture(nil, "BORDER")
        r.sel:SetAllPoints(); r.sel:SetColorTexture(HSQ.Skin:Role("rowChosen")); r.sel:Hide()
        local rw = self.rightWidth or 100
        r.rightW = rw
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(rowHeight - 8, rowHeight - 8)
        r.icon:SetPoint("LEFT", 4, 0)
        r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        r.title = W.Text(r, "", "GameFontNormal")
        r.title:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, -2)
        r.title:SetPoint("RIGHT", r, "RIGHT", -(rw + 10), 0)
        r.title:SetWordWrap(false)
        r.line = W.Text(r, "", "GameFontDisableSmall")
        r.line:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 2)
        r.line:SetPoint("RIGHT", r, "RIGHT", -(rw + 10), 0)
        r.line:SetWordWrap(false)
        r.right = W.Text(r, "", "GameFontHighlightSmall", "RIGHT")
        r.right:SetPoint("RIGHT", -8, 0)
        r.right:SetWidth(rw)
        -- (a long text there ends in "..." instead of folding onto a second line over the row below)
        if self.rightOneLine then r.right:SetWordWrap(false) end
        if hall() then hall():RichMade(r) end
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r:SetScript("OnClick", function(b, button) W.RowClick(b, button, b.data and b.data.onClick) end)
        r:SetScript("OnEnter", function(b)
          local d = b.data
          if memberCard(b, d) then return end
          if d and d.link then
            GameTooltip:SetOwner(b, "ANCHOR_RIGHT"); GameTooltip:SetHyperlink(d.link)
            if d.tipExtra then GameTooltip:AddLine(d.tipExtra, 0.4, 0.87, 0.4, true) end
            GameTooltip:Show()
          elseif d and d.tooltip then
            GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
            GameTooltip:SetText(d.tooltip.title or "", 1, 0.82, 0)
            if d.tooltip.body then GameTooltip:AddLine(d.tooltip.body, 1, 1, 1, true) end
            GameTooltip:Show()
          end
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide(); hideMemberCard() end)
        self.rows[i] = r
      end
      local wrap = self.wrapLines and true or false
      if r.line.wraps ~= wrap then wrapRow(r, wrap) end
      r:SetPoint("RIGHT", self, "RIGHT", -inset, 0)
      local d = self.data[self.offset + i]
      r.data = d
      if d then
        if d.setIcon then d.setIcon(r.icon) -- e.g. a class icon with its own crop
        else
          r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
          r.icon:SetTexture(d.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        end
        local wood = hall() and hall():RichRow(r, d) -- (a player: the dark row in the class color)
        r.title:SetText(W.OwnName(d.title or "", d.own))
        W.MarkOwn(r, d.own)
        local c = d.color
        if c and not wood then
          local cr, cg, cb = c[1], c[2], c[3]
          if HSQ.Skin then cr, cg, cb = HSQ.Skin:QualityColor(r, cr, cg, cb) end
          r.title:SetTextColor(cr, cg, cb)
        elseif HSQ.Skin and not wood then
          r.title:SetTextColor(HSQ.Skin:Color(r, "accent"))
        end
        r.line:SetText(wrap and d.member and W.GlueName(d.line or "", d.member) or d.line or "")
        r.right:SetText(d.right or "")
        r.sel:SetShown(d.selected and true or false)
        r:Show()
      else
        r:Hide()
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
    -- say so when there's more below
    local below = #self.data - self.offset - n
    if below > 0 and not self.more then
      self.more = W.Text(self, "", "GameFontDisableSmall", "RIGHT")
      self.more:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -6, -12)
    end
    if self.more then
      self.more:SetText(below > 0 and string.format(L["%d more"], below) or "")
    end
    self.bar:SetRange(math.max(0, #self.data - n), self.offset, n)
    -- an empty list says so in its upper third (list.empty is the line, as before)
    if #self.data == 0 then
      if not self.emptyBox then
        self.emptyBox = W.Empty(self)
        self.empty, self.sketch = self.emptyBox.line, self.emptyBox.sketch
      end
      self.emptyBox:Set(self.emptyText or L["Nothing here yet."], self.emptyHint, self.emptySketch)
      self.emptyBox:Show()
    elseif self.emptyBox then
      self.emptyBox:Hide()
    end
  end
  function list:SetData(rows) self.data = rows or {}; self:Refresh() end
  list.bar = W.ScrollBar(list, function(v) list.offset = math.floor(v + 0.5); list:Refresh() end)
  list.bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", -2, -2)
  list.bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -2, 2)
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta) self.offset = math.max(0, self.offset - delta * 2); self:Refresh() end)
  list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
  return list
end

---------------------------------------------------------------------------
-- An empty state: an optional sketch, a line and a smaller hint, centered in the
-- upper third of `parent` (it covers the parent; move it with ClearAllPoints).
--   sketch: a sketch name (Skin:SketchPath) or a texture path; nil for none
--   e:Set(line, hint, sketch) changes it; e.line, e.hint, e.sketch are its parts
---------------------------------------------------------------------------
local SKETCH = 96
function W.Empty(parent, sketch, line, hint)
  local e = CreateFrame("Frame", nil, parent)
  e:SetAllPoints(parent)
  e.sketch = e:CreateTexture(nil, "ARTWORK")
  e.sketch:SetSize(SKETCH, SKETCH)
  e.sketch:SetAlpha(0.85)
  e.sketch:Hide()
  e.line = W.Text(e, "", "GameFontDisable", "CENTER")
  e.hint = W.Text(e, "", "GameFontDisableSmall", "CENTER")
  e.line:SetWordWrap(true)
  e.hint:SetWordWrap(true)
  -- a page may change the words on the line itself (list.empty:SetText): keep the stack placed
  local setLine = e.line.SetText
  e.line.SetText = function(fs, t, ...)
    setLine(fs, t, ...)
    if e.Layout then e:Layout() end
  end
  function e:Layout()
    local w, h = self:GetWidth(), self:GetHeight()
    if type(w) ~= "number" or type(h) ~= "number" or w < 10 then return end
    local textW = math.max(40, math.min(w - 16, 420))
    self.line:SetWidth(textW)
    self.hint:SetWidth(textW)
    local sk = self.hasSketch and (SKETCH + 8) or 0
    local lh = self.line:GetStringHeight()
    lh = type(lh) == "number" and lh or 14
    local hh = 0
    if self.hasHint then
      hh = self.hint:GetStringHeight()
      hh = (type(hh) == "number" and hh or 12) + 4
    end
    -- the middle of the stack sits a third of the way down
    self.top = math.max(6, math.floor(h / 3 - (sk + lh + hh) / 2))
    self.sketch:ClearAllPoints()
    self.sketch:SetPoint("TOP", self, "TOP", 0, -self.top)
    self.line:ClearAllPoints()
    self.line:SetPoint("TOP", self, "TOP", 0, -(self.top + sk))
    self.hint:ClearAllPoints()
    self.hint:SetPoint("TOP", self.line, "BOTTOM", 0, -4)
  end
  function e:Set(text, hintText, sketchName)
    self.line:SetText(text or "")
    self.hasHint = type(hintText) == "string" and hintText ~= ""
    self.hint:SetText(self.hasHint and hintText or "")
    self.hint:SetShown(self.hasHint)
    local path
    -- no sketch at all in a theme without them (dark pages), even one given by its path
    if type(sketchName) == "string" and not (HSQ.Skin and HSQ.Skin.Sketches and not HSQ.Skin:Sketches()) then
      if sketchName:find("\\", 1, true) then path = sketchName
      else path = HSQ.Skin and HSQ.Skin:SketchPath(sketchName) end
    end
    -- (no words means the list is full: no painting over its rows)
    if hall() then
      local says = self.hasHint or (type(text) == "string" and text ~= "")
      path = says and hall():EmptyArt(sketchName, text, self:GetWidth(), self:GetHeight()) or nil
    end
    self.hasSketch = path ~= nil
    if path then self.sketch:SetTexture(path) end
    self.sketch:SetShown(self.hasSketch)
    self:Layout()
  end
  e:SetScript("OnSizeChanged", function(self) self:Layout() end)
  e:Set(line, hint, sketch)
  return e
end

---------------------------------------------------------------------------
-- A member picker: a search box, a tick list of guildmates that opens under it,
-- and the chosen names as chips beside it (click a chip to take it off). As tall
-- as an edit box (22 px), so it fits where a "comma-separated" box was.
--   p = W.MemberPicker(parent, width, onChange)   onChange(names) after each change
--   p:SetNames(list or set)   p:GetNames() -> sorted full names
--   p:Toggle(name)   p:Matches(text) -> the names the list shows for that search
-- Names are full names (docs/NAMES.md). A chosen name that is not in the guild
-- (an old record) stays chosen until it is taken off.
---------------------------------------------------------------------------
local PICK_ROWS, PICK_ROW_H, CHIP_GAP, SEARCH_W = 10, 20, 4, 150

local function memberNames()
  local out = {}
  local M = HSQ.Members
  if M and M.List then
    for _, m in ipairs(M:List("name")) do
      if type(m.name) == "string" then out[#out + 1] = m.name end
    end
  end
  return out
end

function W.MemberPicker(parent, width, onChange)
  local p = CreateFrame("Frame", nil, parent)
  p:SetSize(width or 300, 22)
  p.chosen, p.chips, p.onChange, p.text = {}, {}, onChange, ""
  p.search = W.SearchBox(p, SEARCH_W, L["Add a member..."], function(text) p.text = text; p:Fill() end)
  p.search:SetPoint("LEFT", p, "LEFT", 0, 0)
  p.more = W.Button(p, "", 60, function() p:Open() end, "quiet")
  p.more:SetHeight(20)
  p.more:Hide()

  function p:GetNames()
    local out = {}
    for n in pairs(self.chosen) do out[#out + 1] = n end
    table.sort(out)
    return out
  end
  function p:SetNames(names)
    self.chosen = {}
    if type(names) == "table" then
      for k, v in pairs(names) do
        -- a list { "Neo Andersons" } or a set { ["Neo Andersons"] = true }
        local n = type(k) == "number" and v or k
        if type(n) == "string" and n ~= "" and (type(k) == "number" or v) then self.chosen[n] = true end
      end
    end
    self:Layout()
    self:Fill()
  end
  function p:Toggle(name)
    if type(name) ~= "string" or name == "" then return end
    if self.chosen[name] then self.chosen[name] = nil else self.chosen[name] = true end
    self:Layout()
    self:Fill()
    if self.onChange then self.onChange(self:GetNames()) end
  end
  -- the chosen first, then everybody else, filtered by the search text
  function p:Matches(text)
    local q = type(text) == "string" and HSQ.Util.Trim(text):lower() or ""
    local out, seen = {}, {}
    local function add(n)
      if seen[n] then return end
      if q == "" or n:lower():find(q, 1, true) then out[#out + 1] = n; seen[n] = true end
    end
    for _, n in ipairs(self:GetNames()) do add(n) end
    for _, n in ipairs(memberNames()) do add(n) end
    return out
  end

  -- chips: as many as fit beside the search box, then "+N more" (opens the list)
  local function chip(i)
    local c = p.chips[i]
    if c then return c end
    c = W.Button(p, "", 80, function(self) if self.name then p:Toggle(self.name) end end, "quiet")
    c:SetHeight(20)
    W.AttachHelp(c, L["Remove"], L["Click to take this name off."])
    p.chips[i] = c
    return c
  end
  function p:Layout()
    local w = self:GetWidth()
    if type(w) ~= "number" then w = width or 300 end
    local names = self:GetNames()
    local x, shown = SEARCH_W + 6, 0
    for i, n in ipairs(names) do
      local c = chip(i)
      c:SetText(n)
      local fs = c.GetFontString and c:GetFontString()
      local tw = fs and fs.GetStringWidth and fs:GetStringWidth()
      if type(tw) ~= "number" or tw <= 0 then tw = HSQ.Util.Chars(n) * 7 end
      local cw = math.floor(tw + 18)
      -- keep room for "+N more" unless this is the last name
      if cw > w - x - (i < #names and 64 or 0) then break end
      c.name = n
      c:ClearAllPoints()
      c:SetWidth(cw)
      c:SetPoint("LEFT", self, "LEFT", x, 0)
      c:Show()
      x = x + cw + CHIP_GAP
      shown = i
    end
    for i = shown + 1, #self.chips do self.chips[i]:Hide(); self.chips[i].name = nil end
    self.shownChips = shown
    local hidden = #names - shown
    self.hiddenChips = hidden
    if hidden > 0 then
      self.more:SetText(string.format(L["+%d more"], hidden))
      self.more:ClearAllPoints()
      self.more:SetPoint("LEFT", self, "LEFT", x, 0)
      self.more:Show()
    else
      self.more:Hide()
    end
  end

  -- the tick list, under the picker; a click anywhere else closes it
  local catcher, panel
  local function build()
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(1)
    catcher:SetScript("OnClick", function() p:Close() end)
    catcher:Hide()
    panel = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    panel:SetFrameStrata("FULLSCREEN_DIALOG")
    panel:SetFrameLevel(10)
    panel:SetClampedToScreen(true)
    W.DialogBackdrop(panel, 14)
    panel.rows, panel.offset, panel.list = {}, 0, {}
    for i = 1, PICK_ROWS do
      local r = CreateFrame("Button", nil, panel)
      r:SetHeight(PICK_ROW_H)
      r:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -6 - (i - 1) * PICK_ROW_H)
      r:SetPoint("RIGHT", panel, "RIGHT", -8, 0)
      r.box = r:CreateTexture(nil, "ARTWORK")
      r.box:SetSize(18, 18)
      r.box:SetPoint("LEFT", 0, 0)
      r.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
      r.check = r:CreateTexture(nil, "OVERLAY")
      r.check:SetSize(18, 18)
      r.check:SetPoint("LEFT", 0, 0)
      r.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
      r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      r.text:SetPoint("LEFT", r.box, "RIGHT", 4, 0)
      r.text:SetPoint("RIGHT", r, "RIGHT", -2, 0)
      r.text:SetJustifyH("LEFT")
      r.text:SetWordWrap(false)
      local hl = r:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      hl:SetColorTexture(HSQ.Skin:Role("highlight", 0.18))
      r:SetScript("OnClick", function(self) if self.name then p:Toggle(self.name) end end)
      panel.rows[i] = r
    end
    panel.none = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    panel.none:SetPoint("TOPLEFT", 10, -10)
    panel.none:SetText(L["Nobody by that name."])
    panel:EnableMouseWheel(true)
    panel:SetScript("OnMouseWheel", function(self, delta)
      self.offset = math.max(0, math.min(math.max(0, #self.list - PICK_ROWS), self.offset - delta * 3))
      p:Fill()
    end)
    panel:Hide()
    p.panel = panel
  end
  function p:Open()
    if not panel then build() end
    panel.offset = 0
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
    local w = self:GetWidth()
    panel:SetWidth(math.max(200, math.min(280, type(w) == "number" and w or 200)))
    self.open = true
    catcher:Show()
    panel:Show()
    self:Fill()
  end
  function p:Close()
    self.open = false
    if panel then panel:Hide() end
    if catcher then catcher:Hide() end
  end
  function p:Fill()
    if not (panel and self.open) then return end
    local list = self:Matches(self.text)
    panel.list = list
    panel.offset = math.max(0, math.min(panel.offset, #list - PICK_ROWS))
    for i, r in ipairs(panel.rows) do
      local n = list[panel.offset + i]
      r.name = n
      if n then
        r.text:SetText(n)
        r.check:SetShown(self.chosen[n] == true)
        r:Show()
      else
        r:Hide()
      end
    end
    panel.none:SetShown(#list == 0)
    panel:SetHeight(math.max(1, math.min(PICK_ROWS, #list)) * PICK_ROW_H + 12)
  end
  -- Enter takes the one name the search leaves, or the name typed in full
  function p:TakeTyped()
    local free = {}
    for _, n in ipairs(self:Matches(self.text)) do if not self.chosen[n] then free[#free + 1] = n end end
    local pick
    if #free == 1 then pick = free[1]
    elseif HSQ.Members and HSQ.Members.Resolve then pick = HSQ.Members:Resolve(self.text) end
    if pick and not self.chosen[pick] then self:Toggle(pick) end
    self.search:SetText("")
    self.text = ""
    self:Fill()
    return pick
  end
  p.search:HookScript("OnEditFocusGained", function() p:Open() end)
  p.search:SetScript("OnEnterPressed", function() p:TakeTyped() end)
  p.search:SetScript("OnEscapePressed", function(self) self:ClearFocus(); p:Close() end)
  p:SetScript("OnHide", function(self) self:Close() end)
  p:SetScript("OnSizeChanged", function(self) self:Layout() end)
  return p
end

---------------------------------------------------------------------------
-- Picture: a painting cropped to its frame's shape, never stretched
---------------------------------------------------------------------------
-- The texture window for a painting in a frame of w x h (pure, for tests).
--   art: { l, r, t, b (where the painting sits in its texture), natural (its
--   width / height), focus (0 to 1, default 0.5) }
-- When the frame is wider than the painting, top and bottom are trimmed and
-- focus says where the middle of the kept band sits (clamped inside the
-- painting). Returns left, right, top, bottom texture coordinates.
function W.TrimArt(art, w, h)
  local l, r, t, b = art.l or 0, art.r or 1, art.t or 0, art.b or 1
  local shape = art.natural or 1.5
  local aspect = (type(w) == "number" and type(h) == "number" and h > 0) and (w / h) or shape
  if aspect >= shape then
    local keep = (b - t) * shape / aspect
    local focus = type(art.focus) == "number" and math.max(0, math.min(1, art.focus)) or 0.5
    local v = t + (b - t) * focus - keep / 2
    v = math.max(t, math.min(b - keep, v))
    return l, r, v, v + keep
  end
  local keep = (r - l) * aspect / shape
  local u = l + ((r - l) - keep) / 2
  return u, u + keep, t, b
end

-- A painted picture cropped to its frame's shape, never stretched, with an
-- optional caption on a dark band along its bottom edge.
--   pic:SetArt({ path, l, r, t, b, natural, focus }, width, height, caption, class)
function W.Picture(parent, bandHeight, font, justify)
  local p = CreateFrame("Frame", nil, parent)
  local edge = p:CreateTexture(nil, "BACKGROUND")
  edge:SetAllPoints()
  edge:SetColorTexture(HSQ.Skin:Role("edge"))
  p.tex = p:CreateTexture(nil, "ARTWORK")
  p.tex:SetPoint("TOPLEFT", 1, -1)
  p.tex:SetPoint("BOTTOMRIGHT", -1, 1)
  -- the person's class figure stands in front of the painting (painted look only)
  p.figure = p:CreateTexture(nil, "ARTWORK", nil, 1)
  p.figure:Hide()
  p.band = p:CreateTexture(nil, "ARTWORK", nil, 2)
  p.band:SetPoint("BOTTOMLEFT", 1, 1)
  p.band:SetPoint("BOTTOMRIGHT", -1, 1)
  p.band:SetHeight(bandHeight or 18)
  p.band:SetColorTexture(HSQ.Skin:Role("shade", 0.62))
  -- light text on the dark band (not the page's ink font)
  p.tag = p:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  p.tag:SetPoint("LEFT", p.band, "LEFT", 8, 0)
  p.tag:SetPoint("RIGHT", p.band, "RIGHT", -8, 0)
  p.tag:SetJustifyH(justify or "CENTER")
  p.tag:SetWordWrap(false)
  function p:SetArt(art, w, h, tag, class)
    if art and art.path then
      self.tex:SetTexture(art.path)
      self.tex:SetTexCoord(W.TrimArt(art, w, h))
    else
      self.tex:SetTexCoord(0, 1, 0, 1)
      self.tex:SetColorTexture(HSQ.Skin:Role("track", 0.25))
    end
    self.band:SetShown(tag ~= nil)
    self.tag:SetText(tag or "")
    -- a page shows the person: their class figure in front, the plate only behind it
    local figure = HSQ.Skin and HSQ.Skin.ClassFigure and HSQ.Skin:ClassFigure(class)
    self.figurePath = figure
    if figure then
      if type(w) ~= "number" then w = self:GetWidth() end
      if type(h) ~= "number" then h = self:GetHeight() end
      local band = tag ~= nil and (bandHeight or 18) or 0
      local side = math.max(10, math.min((h or 60) - band - 2, (w or 100) * 0.7))
      self.figure:ClearAllPoints()
      self.figure:SetPoint("BOTTOM", self, "BOTTOM", 0, band + 1)
      self.figure:SetSize(side, side)
      self.figure:SetTexture(figure)
      self.figure:Show()
    else
      self.figure:Hide()
    end
  end
  return p
end

-- The banner height for a content width: width / 7.7, between 80 and 144.
function W.BannerHeight(width)
  if type(width) ~= "number" then return 80 end
  return math.max(80, math.min(144, math.floor(width / 7.7 + 0.5)))
end

-- A wide painted hall banner at the top of a tab (painted look only).
--   local banner = W.HallBanner(f, "tavern", caption)
--   local used = banner:Place(f:GetWidth(), f:GetHeight(), 250)  -- from layout()
-- Place puts the banner at the top of the tab and returns the height the page
-- must leave (the banner plus 8), or 0 when there is no banner: the plain look,
-- or a tab shorter than the banner plus minRest pixels for the rest.
function W.HallBanner(parent, key, caption)
  local pic = W.Picture(parent, 22, "GameFontHighlight", "LEFT")
  pic:Hide()
  function pic:Place(width, height, minRest)
    local art = HSQ.Skin and HSQ.Skin.HallBanner and HSQ.Skin:HallBanner(key)
    local bh = W.BannerHeight(width)
    if not art or type(width) ~= "number" or width < 10
      or (type(height) == "number" and height < bh + 8 + (minRest or 0)) then
      self:Hide()
      return 0
    end
    self:ClearAllPoints()
    self:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    self:SetSize(width, bh)
    self:SetArt(art, width - 2, bh - 2, caption)
    self:Show()
    return bh + 8
  end
  return pic
end
