-- The black window kit: everything the raid loot windows are made of. Clean
-- black and gray, thin lines, and gold only on the main button and the winner
-- (the user, 2026-12-24). It takes nothing from the Hearthsquare themes on
-- purpose: these windows look the same in the new look, in Classic and with
-- every color theme.
local _, HSQ = ...
local K = {}
HSQ.BlackKit = K
local L, Util, Items = HSQ.L, HSQ.Util, HSQ.Items

local ART = "Interface\\AddOns\\Hearthsquare\\Media\\Raid\\"
local UNKNOWN = "Interface\\Icons\\INV_Misc_QuestionMark"

-- fixed color: the one palette of the black windows
local C = {
  panel = { 0.055, 0.059, 0.067, 0.97 }, head = { 0.082, 0.087, 0.098, 1 }, row = { 0.09, 0.098, 0.11, 1 },
  hover = { 0.14, 0.15, 0.168, 1 }, on = { 0.176, 0.184, 0.204, 1 }, line = { 0.173, 0.184, 0.204, 1 }, edge = { 0.33, 0.345, 0.375, 1 },
  text = { 0.902, 0.902, 0.902, 1 }, dim = { 0.604, 0.616, 0.639, 1 }, off = { 0.42, 0.43, 0.45, 1 },
  gold = { 0.788, 0.635, 0.153, 1 }, goldHover = { 0.88, 0.73, 0.25, 1 }, onGold = { 0.05, 0.045, 0.02, 1 }, bad = { 0.9, 0.42, 0.36, 1 },
}
K.C = C
local function c4(name) local c = C[name]; return c[1], c[2], c[3], c[4] end
K.Color = c4

-- One clean font in every language; the clients whose letters it lacks use their own.
local OWN = { koKR = true, zhCN = true, zhTW = true }
local function fontFile()
  local loc = _G.GetLocale and _G.GetLocale() or "enUS"
  return OWN[loc] and _G.STANDARD_TEXT_FONT or "Fonts\\ARIALN.TTF"
end

K.FontFile = fontFile

function K.Text(parent, size, tone, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  fs:SetFont(fontFile(), size or 13, "")
  fs:SetTextColor(c4(tone or "text")) -- fixed color: the black palette
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end
function K.Tone(fs, tone) fs:SetTextColor(c4(tone)) end -- fixed color: the black palette

function K.Fill(parent, tone, layer, sub)
  local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
  t:SetColorTexture(c4(tone)) -- fixed color: the black palette
  return t
end

function K.Line(parent, tone)
  local t = Util.Crisp(K.Fill(parent, tone or "line", "BORDER"))
  t:SetHeight(1)
  return t
end

-- A rounded shape from nine pieces: corners keep their size, the rest stretches.
-- size: how big its corners are; out: how far it reaches over the frame's edge.
function K.Nine(frame, art, tone, layer, sub, size, out)
  local at = frame.shell or frame -- (a page of the loot master window: its tabs lie above it)
  local set, S, O = {}, size or 8, out or 0
  for r = 0, 2 do for c = 0, 2 do
    local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    t:SetTexture(ART .. art)
    t:SetTexCoord(c == 0 and 0 or c == 1 and 0.25 or 0.75, c == 0 and 0.25 or c == 1 and 0.75 or 1,
      r == 0 and 0 or r == 1 and 0.25 or 0.75, r == 0 and 0.25 or r == 1 and 0.75 or 1)
    t:SetPoint("LEFT", at, c == 2 and "RIGHT" or "LEFT", c == 0 and -O or c == 1 and S - O or O - S, 0)
    t:SetPoint("RIGHT", at, c == 0 and "LEFT" or "RIGHT", c == 0 and S - O or c == 1 and O - S or O, 0)
    t:SetPoint("TOP", at, r == 2 and "BOTTOM" or "TOP", 0, r == 0 and O or r == 1 and O - S or S - O)
    t:SetPoint("BOTTOM", at, r == 0 and "TOP" or "BOTTOM", 0, r == 0 and O - S or r == 1 and S - O or -O)
    set[#set + 1] = t
  end end
  function set:Tone(name) for _, t in ipairs(self) do t:SetVertexColor(c4(name)) end end -- fixed color: the black palette
  function set:SetShown(on) for _, t in ipairs(self) do t:SetShown(on) end end
  if tone then set:Tone(tone) end
  return set
end

-- One soft piece (glow, wipe, wash, fade, corner) in a tone of the palette, or any color by Paint.
function K.Soft(parent, art, tone, alpha, layer, sub)
  local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 2)
  t:SetTexture(ART .. art)
  function t:Paint(r, g, b, a) self:SetVertexColor(r, g, b, a) end -- fixed color: the black palette or the item's quality
  local r, g, b = c4(tone or "text")
  t:Paint(r, g, b, alpha or 1)
  return t
end

---------------------------------------------------------------------------
-- How much goes on (the user, 2026-12-25: "options with extra flare")
---------------------------------------------------------------------------
HSQ.Settings:Define({
  key = "lootStyle", category = "loot", type = "choice", default = "gold",
  label = "Loot window style",
  help = "How the black loot windows look, from plain to full flare. It changes at once. Painted and Full flare show the dungeon you are in behind the item.",
  choices = { { value = "plain", label = "Plain" }, { value = "gold", label = "Gold trim" }, { value = "painted", label = "Painted" }, { value = "full", label = "Full flare" } },
})
local LEVEL = { plain = 0, gold = 1, painted = 2, full = 3 }
function K.Level() return LEVEL[HSQ.Settings:Get("lootStyle")] or 1 end

-- fn(level) now, and again whenever another style is picked
local styled = {}
function K.Styled(fn) styled[#styled + 1] = fn; fn(K.Level()) end
HSQ:On("SETTING_CHANGED", function(key)
  if key ~= "lootStyle" and key ~= "*" then return end
  for _, fn in ipairs(styled) do HSQ.SafeCall(fn, K.Level()) end
end)

-- The painting of the dungeon or raid you are in, else the traveler's one.
function K.Painting()
  local media = HSQ.MediaData
  if not (media and media.places) then return nil end
  local ok, map = pcall(function() return (select(8, _G.GetInstanceInfo())) end)
  if not ok or HSQ.Util.IsSecret(map) then map = nil end
  local file = type(map) == "number" and media.places[map]
  if not file and media.placeNames and HSQ.Atlas and HSQ.Atlas.PlaceKey and HSQ.LootLog then
    local zone = HSQ.LootLog.Place()
    file = zone and media.placeNames[HSQ.Atlas.PlaceKey(zone) or ""]
  end
  return media.root .. (file or "Places\\loot-lists")
end

-- A painting behind part of a window, dark enough to read on: gray in the painted
-- style, in color in the full one. high: how far it hangs down from the top edge
-- of host, fading out below; nil: all of host, dark on the left. :Fit() after a
-- change of size or place.
function K.Scene(host, sub, high)
  local s = { art = host:CreateTexture(nil, "BACKGROUND", nil, sub), dark = K.Soft(host, high and "wash" or "wipe", "panel", high and 1 or 0.92, "BACKGROUND", sub + 1) }
  local at = host.shell or host
  for _, t in ipairs({ s.art, s.dark }) do
    if high then t:SetPoint("TOPLEFT", at, 2, -2); t:SetPoint("TOPRIGHT", at, -2, -2); t:SetHeight(high) else t:SetAllPoints() end
  end
  if high then s.dark:SetTexCoord(0, 1, 1, 0) end
  function s:Fit()
    local level = K.Level()
    local on = level > 1
    self.art:SetShown(on); self.dark:SetShown(on)
    if not on then return end
    local path, w, h = K.Painting(), host:GetWidth() or 0, high or host:GetHeight() or 0
    if not path then self.art:Hide(); self.dark:Hide(); return end
    HSQ.Skin:FitPlate(self.art, path, math.max(w, 1), math.max(h, 1))
    self.art:SetDesaturated(level == 2)
    self.art:SetAlpha((level == 2 and 0.4 or 0.52) * (high and 0.65 or 1))
  end
  K.Styled(function() s:Fit() end)
  return s
end

-- Full flare: one band of light over a card, left to right. host cuts it off.
function K.Sweep(host)
  local t = K.Soft(host, "fade", "text", 0, "BORDER", 6)
  t:SetWidth(90); t:SetPoint("TOPLEFT", -90, 0); t:SetPoint("BOTTOMLEFT", -90, 0)
  if t.SetBlendMode then t:SetBlendMode("ADD") end
  local run = t.CreateAnimationGroup and t:CreateAnimationGroup()
  local s = {}
  function s:Run()
    if K.Level() < 3 or not (run and run.CreateAnimation) then return end
    if not self.move then
      self.move = run:CreateAnimation("Translation"); self.move:SetDuration(0.9); self.move:SetSmoothing("IN_OUT")
      run:SetScript("OnPlay", function() t:Paint(1, 0.93, 0.75, 0.32) end) -- fixed color: warm light
      run:SetScript("OnFinished", function() t:Paint(1, 1, 1, 0) end) -- fixed color: gone again
    end
    self.move:SetOffset((host:GetWidth() or 300) + 180, 0)
    run:Stop(); run:Play()
  end
  return s
end

-- What gives a window its depth: a shadow around it, light on its top line, a
-- gold thread under the top line and gold in the four corners. head: how tall
-- the top line is, nil: none. The plain style has none of it.
function K.Dress(f, head)
  local parts, at = {}, f.shell or f
  local shade = K.Nine(f, "shadow", nil, "BACKGROUND", -8, 22, 12)
  parts[1] = shade
  for _, t in ipairs(shade) do t:SetVertexColor(0, 0, 0, 0.9) end -- fixed color: a shadow
  K.Styled(function(level) for _, p in ipairs(parts) do p:SetShown(level > 0) end end)
  local function add(p) parts[#parts + 1] = p; p:SetShown(K.Level() > 0); return p end
  for i = 0, 3 do
    local right, low = i % 2 == 1, i > 1
    local t = add(K.Soft(f, "corner", "gold", 0.9, "BORDER", 4))
    t:SetSize(32, 32)
    t:SetTexCoord(right and 1 or 0, right and 0 or 1, low and 1 or 0, low and 0 or 1)
    t:SetPoint((low and "BOTTOM" or "TOP") .. (right and "RIGHT" or "LEFT"), at)
  end
  local rim = K.Nine(f, "ring", "gold", "BORDER", 3)
  K.Styled(function(level) rim:SetShown(level > 2) end)
  if not head then return end
  local scene = K.Scene(f, 1, 130)
  f:HookScript("OnShow", function() scene:Fit() end)
  local light = add(K.Soft(f, "wash", "text", 0.09, "BACKGROUND", 3))
  light:SetPoint("TOPLEFT", at, 2, -2); light:SetPoint("TOPRIGHT", at, -2, -2); light:SetHeight(head)
  local thread = add(K.Soft(f, "fade", "gold", 0.75, "BORDER", 5))
  thread:SetPoint("TOPLEFT", at, 12, -head); thread:SetPoint("TOPRIGHT", at, -12, -head); thread:SetHeight(1)
end

function K.Symbol(parent, name, size, tone)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetTexture(ART .. name)
  t:SetSize(size, size)
  t:SetVertexColor(c4(tone or "text")) -- fixed color: the black palette
  function t:Tone(x) self:SetVertexColor(c4(x)) end -- fixed color: the black palette
  function t:Symbol(x) self:SetTexture(ART .. x) end
  return t
end

function K.Tip(frame, title, text)
  frame.tipTitle, frame.tipText = title, text
  if frame.hasTip then return end
  frame.hasTip = true
  frame:HookScript("OnEnter", function(self)
    if not self.tipTitle and not self.tipText then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(self.tipTitle or self.tipText, 1, 1, 1, 1, true)
    if self.tipTitle and self.tipText then GameTooltip:AddLine(self.tipText, 0.7, 0.7, 0.7, true) end -- fixed color: gray help under the title
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
-- kind: "gold" (the one main button) or nil. The width follows the text.
function K.Button(parent, text, onClick, kind, minWidth)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(26)
  b.fill = K.Nine(b, "round", kind == "gold" and "gold" or "row", "BACKGROUND", 1)
  b.ring = K.Nine(b, "ring", kind == "gold" and "gold" or "edge", "BORDER", 1)
  b.label = K.Text(b, 13, kind == "gold" and "onGold" or "text", "CENTER")
  b.label:SetPoint("LEFT", 8, 0); b.label:SetPoint("RIGHT", -8, 0)
  b.usable, b.kind = true, kind
  b.shine = K.Soft(b, "wash", "text", kind == "gold" and 0.28 or 0.06, "BACKGROUND", 3) -- light from above
  b.shine:SetPoint("TOPLEFT", 2, -1); b.shine:SetPoint("BOTTOMRIGHT", -2, 2)
  local function paint(over)
    b.shine:SetShown(b.usable and K.Level() > 0)
    if not b.usable then b.fill:Tone("row"); b.ring:Tone("line"); K.Tone(b.label, "off"); return end
    if kind == "gold" then b.fill:Tone(over and "goldHover" or "gold"); b.ring:Tone(over and "goldHover" or "gold"); K.Tone(b.label, "onGold")
    else b.fill:Tone((over or b.chosen) and "hover" or "row"); b.ring:Tone(b.chosen and "text" or "edge"); K.Tone(b.label, "text") end
  end
  b:SetScript("OnEnter", function() paint(true) end)
  b:SetScript("OnLeave", function() paint(false) end)
  b:SetScript("OnClick", function(self) if self.usable and onClick then onClick(self) end end)
  function b:SetLabel(t)
    self.text = t
    self.label:SetText(t)
    self:SetWidth(math.max(minWidth or 72, math.ceil((self.label:GetStringWidth() or 40)) + 24))
  end
  -- off, with the reason when you point at it
  function b:SetUsable(on, why)
    self.usable = on and true or false
    K.Tip(self, not on and why or nil)
    paint(false)
  end
  function b:SetChosen(on) self.chosen = on and true or false; paint(false) end
  b:SetLabel(text)
  K.Styled(function() paint(false) end)
  return b
end

-- Buttons in a row, wrapped when they do not fit (German and Russian are long).
-- Laid out from the bottom right corner of parent, the first one leftmost.
-- Returns the height used.
function K.Flow(parent, buttons, x, y, width)
  local rows, row, w = {}, {}, 0
  for _, b in ipairs(buttons) do
    if b.on ~= false then
      local bw = b:GetWidth() or 72
      if #row > 0 and w + 8 + bw > width then rows[#rows + 1] = row; row, w = {}, 0 end
      w = w + (#row > 0 and 8 or 0) + bw
      row[#row + 1] = b
    end
  end
  if #row > 0 then rows[#rows + 1] = row end
  for i, r in ipairs(rows) do
    local at = 0
    for j = #r, 1, -1 do
      r[j]:ClearAllPoints()
      r[j]:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -x - at, y + (#rows - i) * 32)
      at = at + (r[j]:GetWidth() or 72) + 8
    end
  end
  return #rows * 32 - (#rows > 0 and 6 or 0)
end

function K.Show(b, on) b.on = on and true or false; b:SetShown(b.on) end

-- A small square with a symbol (close, minimize, take away).
function K.IconButton(parent, symbol, size, onClick, tip)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size + 8, size + 8)
  b.icon = K.Symbol(b, symbol, size, "dim")
  b.icon:SetPoint("CENTER")
  b:SetScript("OnEnter", function(self) self.icon:Tone("text") end)
  b:SetScript("OnLeave", function(self) self.icon:Tone("dim") end)
  b:SetScript("OnClick", onClick)
  if tip then K.Tip(b, tip) end
  return b
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local HEAD = 28
K.HEAD = HEAD

local function places()
  local char = HSQ.DB.char
  char.blackPlaces = type(char.blackPlaces) == "table" and char.blackPlaces or {}
  return char.blackPlaces
end

local function movable(f, handle, key)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  handle:EnableMouse(true)
  handle:RegisterForDrag("LeftButton")
  handle:SetScript("OnDragStart", function() f:StartMoving() end)
  handle:SetScript("OnDragStop", function()
    f:StopMovingOrSizing()
    local left, top = f:GetLeft(), f:GetTop()
    if f.shell and type(left) == "number" and type(top) == "number" then
      f:ClearAllPoints(); f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
      places()[key] = { "TOPLEFT", "BOTTOMLEFT", left, top }
      return
    end
    local point, _, rel, x, y = f:GetPoint(1)
    if type(point) == "string" and type(x) == "number" and type(y) == "number" then places()[key] = { point, rel or point, x, y } end
  end)
end

local function place(f, key, at)
  local p = places()[key]
  f:ClearAllPoints()
  if type(p) == "table" and type(p[1]) == "string" and type(p[3]) == "number" and type(p[4]) == "number" then
    local point, y = p[1], p[4]
    if f.shell and not point:find("^TOP") then
      -- (the pages differ in height: held by their top line, so the tabs never jump)
      y = y + (point:find("^BOTTOM") and 1 or 0.5) * 300
      point = "TOP" .. (point:match("LEFT") or point:match("RIGHT") or "")
    end
    if pcall(f.SetPoint, f, point, UIParent, p[2] or p[1], p[3], y) then return end
    f:ClearAllPoints()
  end
  f:SetPoint(at[1], UIParent, at[1], at[2], at[3])
end

-- A black panel that can be moved by hand and remembers its place.
-- page: a page of the loot master window. All pages share one place on the screen
-- and one size sideways; a row of tabs lies on their first line, so what is drawn
-- (f.shell) reaches one line higher.
K.PAGE_W = 620
function K.Panel(key, w, h, at, page)
  local f = CreateFrame("Frame", "HearthsquareRaid" .. key, UIParent)
  f:SetSize(w, h)
  if page then
    f.shell = CreateFrame("Frame", nil, f)
    f.shell:SetPoint("BOTTOMRIGHT")
    at, key = { "TOP", -90, -140 }, "Loot"
    f:HookScript("OnShow", function() place(f, key, at) end)
  end
  HSQ.Widgets.Stack(f)
  f:EnableMouse(true)
  K.Nine(f, "round", "panel", "BACKGROUND", 0)
  K.Nine(f, "ring", "line", "BORDER", 2)
  place(f, key, at or { "CENTER", 0, 40 })
  f:Hide()
  return f
end

-- key names the window (its place is kept under it); at = { point, x, y } the
-- first time. Escape closes it.
K.SIGNS = { Ask = "dice", Reserve = "tag" }
function K.Window(key, w, h, title, at, page)
  local f = K.Panel(key, w, h, at, page)
  local head = CreateFrame("Frame", nil, f)
  head:SetPoint("TOPLEFT", f.shell or f, 1, -1); head:SetPoint("TOPRIGHT", f.shell or f, -1, -1); head:SetHeight(HEAD)
  local line = K.Line(head); line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT")
  f.head, f.key = head, key
  K.Dress(f, HEAD)
  movable(f, head, page and "Loot" or key)
  f.title = K.Text(head, page and 13 or 15, page and "dim" or "text")
  if page then f.brand = K.Text(head, 15, "text"); f.brand:SetText(L["Loot master"]); f.title:SetPoint("LEFT", f.brand, "RIGHT", 12, 0) end
  local first, mark = f.brand or f.title, page and "dice" or K.SIGNS[key]
  local sign = mark and K.Symbol(head, mark, 16, "gold")
  if sign then sign:SetPoint("LEFT", 10, 0) end
  f.sign = sign
  K.Styled(function(level)
    if sign then sign:SetShown(level > 0) end
    first:SetPoint("LEFT", sign and level > 0 and 32 or 12, 0)
  end)
  f.title:SetText(title)
  f.x = K.IconButton(head, "close", 14, function() if f.OnClose then f:OnClose() end; f:Hide() end, L["Close"])
  f.x:SetPoint("RIGHT", -6, 0)
  f.min = K.IconButton(head, "min", 14, function() f:Hide() end, L["Minimize"])
  f.min:SetPoint("RIGHT", f.x, "LEFT", -2, 0)
  f.status = K.Text(head, 12, "dim", "RIGHT")
  f.status:SetPoint("RIGHT", f.min, "LEFT", -10, 0)
  f.title:SetPoint("RIGHT", f.status, "LEFT", -8, 0)
  if type(_G.UISpecialFrames) == "table" then table.insert(_G.UISpecialFrames, "HearthsquareRaid" .. key) end
  return f
end
K.Movable = movable

-- The tabs of a page: list = { { key, label, hot } } (hot: something waits there), or nil for a page on its own.
function K.Tabs(f, list, active, onPick)
  f.tabs = f.tabs or {}
  local up = list and HEAD or 0
  f.shell:SetPoint("TOPLEFT", 0, up)
  f:SetClampRectInsets(0, 0, up, 0)
  if not f.tabLine then f.tabLine = K.Line(f); f.tabLine:SetPoint("TOPLEFT", 1, -HEAD); f.tabLine:SetPoint("TOPRIGHT", -1, -HEAD) end
  f.tabLine:SetShown(list ~= nil)
  local wide = 0
  for i = 1, math.max(#f.tabs, list and #list or 0) do
    local t, b = list and list[i], f.tabs[i]
    if t and not b then
      b = CreateFrame("Button", nil, f)
      b:SetHeight(HEAD)
      b.label = K.Text(b, 13, "dim", "CENTER"); b.label:SetPoint("CENTER")
      b.mark = K.Fill(b, "gold", "ARTWORK"); b.mark:SetHeight(2); b.mark:SetPoint("BOTTOMLEFT", 6, 0); b.mark:SetPoint("BOTTOMRIGHT", -6, 0)
      b:SetScript("OnEnter", function(self) K.Tone(self.label, "text") end)
      b:SetScript("OnLeave", function(self) K.Tone(self.label, self.tone) end)
      b:SetScript("OnClick", function(self) if not self.here then self.pick(self.key) end end)
      f.tabs[i] = b
    end
    if b then b:SetShown(t ~= nil) end
    if t then
      b.key, b.here, b.pick = t.key, t.key == active, onPick
      b.tone = b.here and "text" or t.hot and "gold" or "dim"
      b.label:SetText(t.label); K.Tone(b.label, b.tone); b.mark:SetShown(b.here)
      wide = wide + (b.label:GetStringWidth() or 60)
    end
  end
  if not list then return end
  local pad = math.max(8, math.min(26, (K.PAGE_W - 16 - wide) / #list)) -- (long words sit closer)
  local x = 6
  for i = 1, #list do
    local b = f.tabs[i]
    local w = (b.label:GetStringWidth() or 60) + pad
    b:SetWidth(w); b:ClearAllPoints(); b:SetPoint("TOPLEFT", x, 0)
    x = x + w
  end
end

-- Redraw on these events, once however many come together, and only while shown.
function K.Live(f, events)
  local waiting = false
  local function later()
    if waiting or not f:IsShown() then return end
    waiting = true
    C_Timer.After(0, function() waiting = false; if f:IsShown() then f:Refresh() end end)
  end
  for _, e in ipairs(events) do HSQ:On(e, later) end
  local function bar() if HSQ.RaidLootWindows and HSQ.RaidLootWindows.barSoon then HSQ.RaidLootWindows.barSoon() end end
  f:HookScript("OnShow", function() f:Refresh(); bar() end)
  f:HookScript("OnHide", bar)
end

---------------------------------------------------------------------------
-- Choices
---------------------------------------------------------------------------
function K.Switch(parent, onChange)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(34, 18)
  b.track = K.Nine(b, "round", "line", "BACKGROUND", 1)
  b.knob = b:CreateTexture(nil, "ARTWORK")
  b.knob:SetTexture(ART .. "dot"); b.knob:SetSize(14, 14)
  function b:Set(on)
    self.value = on and true or false
    self.track:Tone(on and "edge" or "line")
    self.knob:SetVertexColor(c4(on and "text" or "off")) -- fixed color: the black palette
    self.knob:ClearAllPoints()
    self.knob:SetPoint(on and "RIGHT" or "LEFT", on and -2 or 2, 0)
  end
  b:SetScript("OnClick", function(self) self:Set(not self.value); onChange(self.value) end)
  b:Set(false)
  return b
end

function K.Check(parent, text, onChange)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(20)
  local box = CreateFrame("Frame", nil, b)
  box:SetSize(16, 16); box:SetPoint("LEFT")
  K.Nine(box, "round", "row", "BACKGROUND", 1); K.Nine(box, "ring", "edge", "BORDER", 1)
  b.tick = K.Symbol(box, "check", 14, "gold"); b.tick:SetPoint("CENTER")
  b.label = K.Text(b, 13, "text"); b.label:SetPoint("LEFT", 24, 0); b.label:SetText(text)
  b:SetWidth(30 + (b.label:GetStringWidth() or 80))
  function b:Set(on) self.value = on and true or false; self.tick:SetShown(self.value) end
  b:SetScript("OnClick", function(self) self:Set(not self.value); onChange(self.value) end)
  b:Set(false)
  return b
end

function K.Radio(parent, text, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(20)
  local ring = b:CreateTexture(nil, "ARTWORK"); ring:SetTexture(ART .. "circle"); ring:SetSize(15, 15); ring:SetPoint("LEFT")
  ring:SetVertexColor(c4("dim")) -- fixed color: the black palette
  b.dot = b:CreateTexture(nil, "OVERLAY"); b.dot:SetTexture(ART .. "dot"); b.dot:SetSize(8, 8); b.dot:SetPoint("CENTER", ring)
  b.label = K.Text(b, 13, "text"); b.label:SetPoint("LEFT", 21, 0); b.label:SetText(text)
  b:SetWidth(27 + (b.label:GetStringWidth() or 60))
  function b:Set(on) self.value = on; self.dot:SetShown(on and true or false) end
  b:SetScript("OnClick", onClick)
  return b
end

-- One drop-down list for all of them; it closes with a click anywhere else.
local menu
local function openMenu(owner, options, value, pick)
  if not menu then
    menu = CreateFrame("Frame", nil, UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouse(true)
    K.Nine(menu, "round", "panel", "BACKGROUND", 0); K.Nine(menu, "ring", "edge", "BORDER", 2)
    menu.catch = CreateFrame("Button", nil, UIParent)
    menu.catch:SetAllPoints(UIParent); menu.catch:SetFrameStrata("FULLSCREEN")
    menu.catch:SetScript("OnClick", function() menu:Hide() end)
    menu:SetScript("OnHide", function() menu.catch:Hide(); menu.owner = nil end)
    menu.list = K.List(menu, 24, function(row)
      row.label = K.Text(row, 13, "text"); row.label:SetPoint("LEFT", 10, 0); row.label:SetPoint("RIGHT", -8, 0)
      row:SetScript("OnClick", function(self) local fn, v = menu.pick, self.data; menu:Hide(); if v and not v.off then fn(v.value) end end)
    end, function(row, o)
      row.label:SetText(o.label)
      K.Tone(row.label, o.off and "off" or "text")
      row:SetChosen(o.value == menu.value)
    end)
    menu.list:SetPoint("TOPLEFT", 2, -3); menu.list:SetPoint("BOTTOMRIGHT", -2, 3)
  end
  if menu.owner == owner and menu:IsShown() then menu:Hide(); return end
  menu.pick, menu.value = pick, value
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
  menu:SetSize(math.max(owner:GetWidth() or 120, 150), math.min(#options, 10) * 24 + 6)
  menu:Show(); menu.catch:Show()
  menu.owner = owner
  menu.list:SetData(options)
end
K.OpenMenu = openMenu
function K.CloseMenu() if menu then menu:Hide() end end
function K.Menu() return menu end

-- options(): { { value, label, off } }, asked each time it opens.
function K.Dropdown(parent, width, options, onPick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(width, 24)
  K.Nine(b, "round", "row", "BACKGROUND", 1)
  b.ring = K.Nine(b, "ring", "edge", "BORDER", 1)
  b.label = K.Text(b, 13, "text"); b.label:SetPoint("LEFT", 10, 0); b.label:SetPoint("RIGHT", -24, 0)
  local arrow = K.Symbol(b, "down", 14, "dim"); arrow:SetPoint("RIGHT", -6, 0)
  b:SetScript("OnEnter", function() b.ring:Tone("text") end)
  b:SetScript("OnLeave", function() b.ring:Tone("edge") end)
  b.options = options
  function b:Set(v, text)
    self.value = v
    if not text then for _, o in ipairs(options()) do if o.value == v then text = o.label end end end
    self.label:SetText(text or "")
  end
  b:SetScript("OnClick", function(self) openMenu(self, options(), self.value, function(v) self:Set(v); onPick(v) end) end)
  return b
end

-- plain: a line to write in, without the magnifying glass.
function K.Input(parent, hint, onChange, onEnter, plain)
  local left = plain and 10 or 30
  local box = CreateFrame("Frame", nil, parent)
  box:SetHeight(26)
  K.Nine(box, "round", "row", "BACKGROUND", 1); K.Nine(box, "ring", "edge", "BORDER", 1)
  local e = CreateFrame("EditBox", nil, box)
  e:SetPoint("TOPLEFT", left, 0); e:SetPoint("BOTTOMRIGHT", -8, 0)
  e:SetAutoFocus(false)
  e:SetFont(fontFile(), 13, "")
  e:SetTextColor(c4("text")) -- fixed color: the black palette
  e:SetMaxLetters(400)
  local s = K.Symbol(box, "search", 14, "dim"); s:SetPoint("LEFT", 9, 0); s:SetShown(not plain)
  local h = K.Text(box, 13, "off"); h:SetPoint("LEFT", left, 0); h:SetPoint("RIGHT", -8, 0); h:SetText(hint)
  e:SetScript("OnTextChanged", function(self) local t = self:GetText() or ""; h:SetShown(t == ""); onChange(t) end)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus(); if onEnter then onEnter(self:GetText() or "") end end)
  box.edit = e
  return box
end

---------------------------------------------------------------------------
-- A list: rows of one height, the wheel and a thin bar to scroll
---------------------------------------------------------------------------
function K.List(parent, rowH, make, fill)
  local f = CreateFrame("Frame", nil, parent)
  f.rows, f.data, f.offset = {}, {}, 0
  f:EnableMouseWheel(true)
  local bar = CreateFrame("Button", nil, f)
  bar:SetWidth(8); bar:SetFrameLevel((f:GetFrameLevel() or 1) + 5)
  local thumb = K.Fill(bar, "edge", "ARTWORK"); thumb:SetPoint("TOPLEFT", 3, 0); thumb:SetPoint("BOTTOMRIGHT", -2, 0)
  function f:Fits() return math.max(1, math.floor(((self:GetHeight() or rowH) + 1) / rowH)) end
  function f:Draw()
    local fits = self:Fits()
    local most = math.max(0, #self.data - fits)
    self.offset = math.max(0, math.min(self.offset, most))
    local scroll = most > 0
    for i = 1, math.max(fits, #self.rows) do
      local d = i <= fits and self.data[i + self.offset] or nil
      local row = self.rows[i]
      if d and not row then
        row = CreateFrame("Button", nil, self)
        row:SetHeight(rowH)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
        row.back = K.Fill(row, "hover", "BACKGROUND", 1); row.back:SetAllPoints(); row.back:Hide()
        row.line = K.Line(row); row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
        function row:SetChosen(on) self.chosen = on; self.back:SetShown(on and true or false) end
        row:SetScript("OnEnter", function(r) if not f.still then r.back:Show() end end)
        row:SetScript("OnLeave", function(r) r.back:SetShown(r.chosen and true or false) end)
        make(row)
        self.rows[i] = row
      end
      if row then
        row.data = d
        row:SetShown(d ~= nil)
        if d then
          row:SetPoint("RIGHT", scroll and -10 or 0, 0)
          fill(row, d, i + self.offset)
        end
      end
    end
    bar:SetShown(scroll)
    if scroll then
      local h = self:GetHeight() or 1
      local size = math.max(18, h * fits / #self.data)
      bar:ClearAllPoints()
      bar:SetPoint("TOPRIGHT", 0, -(h - size) * self.offset / most)
      bar:SetHeight(size)
      f.travel, f.most = h - size, most
    end
  end
  function f:SetData(data) self.data = data; self:Draw() end
  function f:Scroll(n) self.offset = self.offset + n; self:Draw() end
  f:SetScript("OnMouseWheel", function(self, delta) self:Scroll(delta > 0 and -2 or 2) end)
  f:SetScript("OnSizeChanged", function(self) self:Draw() end)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function(self)
    local _, y0 = _G.GetCursorPosition()
    local from, scale = f.offset, self:GetEffectiveScale() or 1
    self:SetScript("OnUpdate", function()
      local _, y = _G.GetCursorPosition()
      local want = from + math.floor((y0 - y) / scale / math.max(1, f.travel or 1) * (f.most or 0) + 0.5)
      if want ~= f.offset then f.offset = want; f:Draw() end
    end)
  end)
  bar:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  return f
end

---------------------------------------------------------------------------
-- Items and names, in the game's own colors
---------------------------------------------------------------------------
function K.Quality(q)
  local c = type(q) == "number" and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[q]
  if type(c) == "table" and type(c.r) == "number" then return c.r, c.g, c.b end
  return c4("text")
end

function K.ItemTip(owner, link)
  if type(link) == "number" then link = "item:" .. link end
  if type(link) ~= "string" or link == "" then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if pcall(GameTooltip.SetHyperlink, GameTooltip, link) then GameTooltip:Show() end
end

-- A picture in a line of its quality color, and the name beside it if wanted.
function K.Item(parent, size, fontSize)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  b.frame = b:CreateTexture(nil, "ARTWORK", nil, 1); b.frame:SetAllPoints()
  b.icon = b:CreateTexture(nil, "ARTWORK", nil, 2)
  b.icon:SetPoint("TOPLEFT", 1.5, -1.5); b.icon:SetPoint("BOTTOMRIGHT", -1.5, 1.5)
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.name = K.Text(b, fontSize or 14, "text")
  b.name:SetPoint("LEFT", b, "RIGHT", 9, 0)
  -- x: { id, link, name, quality, icon }: a drop, a reserve, or an item's facts
  function b:SetItem(x)
    local d = (x and x.icon and x.quality) and x or (x and (x.link or x.id)) and Items.Describe(x.link or x.id) or {}
    self.link = x and (x.link or x.id) or nil
    self.icon:SetTexture(d.icon or UNKNOWN)
    local r, g, bl = K.Quality(d.quality)
    self.frame:SetColorTexture(r, g, bl, 1) -- fixed color: the game's own quality color
    self.name:SetText(d.name or (x and x.name) or (x and x.id and L["Loading..."]) or "")
    self.name:SetTextColor(r, g, bl) -- fixed color: the game's own quality color
  end
  b:SetScript("OnEnter", function(self) K.ItemTip(self, self.link) end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- with Shift or Ctrl: into the chat or the dressing room; else the click is the line's
  b:SetScript("OnClick", function(self, button)
    if _G.IsModifiedClick and _G.IsModifiedClick() then
      if type(self.link) == "string" and _G.HandleModifiedItemClick then pcall(_G.HandleModifiedItemClick, self.link) end
      return
    end
    local line = self:GetParent()
    local fn = line and line.HasScript and line:HasScript("OnClick") and line:GetScript("OnClick")
    if fn then fn(line, button) end
  end)
  return b
end

function K.Name(name, gray)
  if gray then return name end
  local class = HSQ.RaidLoot:ClassOf(name)
  local c = class and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[class]
  if type(c) == "table" and type(c.colorStr) == "string" then return "|c" .. c.colorStr .. name .. "|r" end
  return name
end

function K.Names(list, most)
  local out = {}
  for i, n in ipairs(list) do
    if most and i > most then out[#out + 1] = string.format(L["%d more"], #list - most); break end
    out[#out + 1] = K.Name(n)
  end
  return table.concat(out, ", ")
end

function K.ClassWord(class)
  local t = _G.LOCALIZED_CLASS_NAMES_MALE
  return class and (type(t) == "table" and t[class] or (class:sub(1, 1) .. class:sub(2):lower())) or nil
end
