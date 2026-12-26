-- The parts of the war windows (Banners over Azeroth) and of the Game Hall's pictures:
-- carved wood, brass, parchment, painted plates. They look the same in the new look, in
-- Classic and with every color theme, as a game board does (like the black raid loot
-- windows, UI/BlackKit.lua). The art is the new look's own.
local _, HSQ = ...
local K = {}
HSQ.WarKit = K
local Util = HSQ.Util

-- fixed color: the one palette of the war windows
local C = {
  cream = { 1, 0.95, 0.84, 1 }, gold = { 1, 0.85, 0.52, 1 }, soft = { 0.93, 0.83, 0.64, 1 }, white = { 1, 1, 1, 1 },
  ink = { 0.25, 0.14, 0.07, 1 }, inkSoft = { 0.42, 0.28, 0.16, 1 }, red = { 0.52, 0.06, 0.05, 1 }, off = { 0.62, 0.55, 0.46, 1 },
  brass = { 0.80, 0.58, 0.22, 1 }, bright = { 1, 0.88, 0.50, 1 }, dark = { 0.07, 0.03, 0.01, 1 }, wine = { 0.27, 0.04, 0.03, 1 },
  shade = { 0.05, 0.02, 0.01, 0.94 }, night = { 0.05, 0.07, 0.09, 1 }, rule = { 0.55, 0.32, 0.12, 0.55 },
}
K.C = C
function K.Color(name, alpha) local c = C[name]; return c[1], c[2], c[3], alpha or c[4] end

local function hall() return HSQ.Themes:Get("hall") end
local function piece(name) return HSQ.Themes:OwnPiece(hall(), name) end
function K.Art(name)
  local p = piece(name)
  return p and (HSQ.MediaData.root .. p.file) or nil
end

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------
-- face: "title" (carved letters) or nil (plain)
function K.Text(parent, size, tone, face, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY")
  local t = hall()
  fs:SetFont(face == "title" and t.titleFont or t.bodyFont, size or 14, "")
  fs:SetTextColor(K.Color(tone or "cream")) -- fixed color: the war palette
  if tone == "ink" or tone == "inkSoft" or tone == "red" then fs:SetShadowOffset(0, 0)
  else
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.9) -- fixed color: a black shadow under light letters
  end
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  fs.size, fs.face = size or 14, face
  return fs
end
function K.Tone(fs, tone) fs:SetTextColor(K.Color(tone)) end -- fixed color: the war palette

-- One line that must fit: the letters get smaller, down to `least`, before the game cuts them.
function K.Fit(fs, width, least)
  local t = hall()
  local file = fs.face == "title" and t.titleFont or t.bodyFont
  local size = fs.size
  fs:SetFont(file, size, "")
  local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
  if type(w) == "number" and w > width and w > 0 then
    size = math.max(least or 10, math.floor(size * width / w * 2) / 2)
    fs:SetFont(file, size, "")
  end
end

---------------------------------------------------------------------------
-- Surfaces
---------------------------------------------------------------------------
function K.Fill(parent, tone, alpha, layer, sub)
  local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
  t:SetColorTexture(K.Color(tone, alpha)) -- fixed color: the war palette
  return t
end

-- A fade from one side: way "HORIZONTAL" (left to right) or "VERTICAL" (bottom to top)
function K.Fade(parent, way, a, b, tone, layer, sub)
  local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
  t:SetColorTexture(1, 1, 1, 1) -- fixed color: white under the fade
  local r, g, bl = K.Color(tone or "shade")
  if type(_G.CreateColor) == "function" then t:SetGradient(way, _G.CreateColor(r, g, bl, a), _G.CreateColor(r, g, bl, b))
  else t:SetColorTexture(r, g, bl, (a + b) / 2) end -- fixed color: the war palette
  return t
end

-- Four lines around a frame. Answers a table with :Tone(name)
function K.Edge(frame, tone, thick, out, layer, sub)
  local set, n, o = {}, thick or 2, out or 0
  local function line(a, b, horizontal)
    local t = Util.Crisp(K.Fill(frame, tone or "brass", nil, layer or "OVERLAY", sub or 0))
    t:SetPoint(a, frame, a, a:find("LEFT") and -o or o, a:find("TOP") and o or -o)
    t:SetPoint(b, frame, b, b:find("LEFT") and -o or o, b:find("TOP") and o or -o)
    if horizontal then t:SetHeight(n) else t:SetWidth(n) end
    set[#set + 1] = t
  end
  line("TOPLEFT", "TOPRIGHT", true); line("BOTTOMLEFT", "BOTTOMRIGHT", true)
  line("TOPLEFT", "BOTTOMLEFT"); line("TOPRIGHT", "BOTTOMRIGHT")
  function set:Tone(name) for _, t in ipairs(self) do t:SetColorTexture(K.Color(name)) end end -- fixed color: the war palette
  function set:SetShown(on) for _, t in ipairs(self) do t:SetShown(on) end end
  return set
end

-- The brass frame of a picture or a card: dark, brass, dark.
function K.Frame(frame)
  K.Edge(frame, "dark", 5, 1, "OVERLAY", 5)
  return K.Edge(frame, "brass", 2, 0, "OVERLAY", 6)
end

-- The wall of planks behind everything
function K.Wood(frame, layer)
  local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, -8)
  t:SetAllPoints()
  t:SetTexture(K.Art("leather"), "REPEAT", "REPEAT")
  if t.SetHorizTile then t:SetHorizTile(true); t:SetVertTile(true) end
  return t
end

-- A stretched picture of nine parts (parchment)
function K.Nine(frame, name, px, layer)
  local p = piece(name)
  local s, path = p.slice, K.Art(name)
  local xs, ys = { 0, s.l, 1 - s.r, 1 }, { 0, s.t, 1 - s.b, 1 }
  for r = 1, 3 do for c = 1, 3 do
    local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, -4)
    t:SetTexture(path)
    t:SetTexCoord(xs[c], xs[c + 1], ys[r], ys[r + 1])
    t:SetPoint("LEFT", frame, c == 3 and "RIGHT" or "LEFT", c == 1 and 0 or c == 2 and px or -px, 0)
    t:SetPoint("RIGHT", frame, c == 1 and "LEFT" or "RIGHT", c == 1 and px or c == 2 and -px or 0, 0)
    t:SetPoint("TOP", frame, r == 3 and "BOTTOM" or "TOP", 0, r == 1 and 0 or r == 2 and -px or px)
    t:SetPoint("BOTTOM", frame, r == 1 and "TOP" or "BOTTOM", 0, r == 1 and -px or r == 2 and px or 0)
  end end
end

-- A sheet of parchment with a carved heading: p.title, p.top (where its content starts)
function K.Paper(parent, title)
  local p = CreateFrame("Frame", nil, parent)
  K.Nine(p, "card", 22)
  p.title = K.Text(p, 23, "red", "title", "CENTER")
  p.title:SetPoint("TOP", 0, -14)
  p.title:SetText(title or "")
  p.top = -48
  return p
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
local INK = { crimson = "cream", stone = "gold", gold = "wine", quiet = "red" }
-- look: "crimson" (the main one), "stone", "gold" (chosen) or "quiet". b:SetLook, b:SetLabel, b:SetReason
function K.Button(parent, w, h, look, label, onClick, size)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, h)
  local parts = {}
  for i = 1, 3 do parts[i] = b:CreateTexture(nil, "BACKGROUND", nil, 1) end
  local cap = math.max(4, math.floor(h * 0.24 + 0.5))
  parts[1]:SetPoint("TOPLEFT"); parts[1]:SetPoint("BOTTOMLEFT"); parts[1]:SetWidth(cap)
  parts[3]:SetPoint("TOPRIGHT"); parts[3]:SetPoint("BOTTOMRIGHT"); parts[3]:SetWidth(cap)
  parts[2]:SetPoint("TOPLEFT", parts[1], "TOPRIGHT"); parts[2]:SetPoint("BOTTOMRIGHT", parts[3], "BOTTOMLEFT")
  b.text = K.Text(b, size or 14, "cream", nil, "CENTER")
  b.text:SetPoint("LEFT", 8, 0); b.text:SetPoint("RIGHT", -8, 0)
  local over = K.Fill(b, "bright", 0.16, "HIGHLIGHT")
  over:SetPoint("TOPLEFT", 3, -3); over:SetPoint("BOTTOMRIGHT", -3, 3)
  local function paint()
    local on = b:IsEnabled()
    local s = piece("plate-" .. b.look).slice
    local cut = { 0, s.l, 1 - s.r, 1 }
    for i = 1, 3 do
      parts[i]:SetTexture(K.Art("plate-" .. b.look))
      parts[i]:SetTexCoord(cut[i], cut[i + 1], 0, 1)
      if on then parts[i]:SetVertexColor(1, 1, 1) else parts[i]:SetVertexColor(0.55, 0.52, 0.5) end -- fixed color: the war palette
    end
    K.Tone(b.text, on and INK[b.look] or "off")
  end
  function b:SetLook(name) if self.look ~= name then self.look = name; paint() end end
  function b:SetLabel(text)
    self.label = text
    self.text:SetText(text or "")
    K.Fit(self.text, self:GetWidth() - 14, 9)
  end
  -- why it is off right now, said when the player points at it
  function b:SetOn(on, reason)
    self.reason = not on and reason or nil
    if on then self:Enable() else self:Disable() end
    paint()
  end
  b:SetScript("OnClick", function(self, ...)
    HSQ.PlaySound(856)
    if onClick then onClick(self, ...) end
  end)
  if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
  b:SetScript("OnEnter", function(self)
    local head, body = self.reason or self.tip, not self.reason and self.tipBody or nil
    if not head then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(head, 1, 0.82, 0, 1, true) -- fixed color: the game's own tooltip gold
    if body then GameTooltip:AddLine(body, 1, 1, 1, true) end -- fixed color: the game's own tooltip white
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b.look = look or "stone"
  paint()
  b:SetLabel(label or "")
  return b
end

-- Buttons of one choice side by side: the picked one is gold. choices: { { value, label, tip } }
function K.Choice(parent, w, h, choices, onPick, size)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, h)
  f.buttons = {}
  local each = (w - (#choices - 1) * 6) / #choices
  for i, c in ipairs(choices) do
    local b = K.Button(f, each, h, "stone", c[2], function() f:Pick(c[1]); if onPick then onPick(c[1]) end end, size)
    b:SetPoint("LEFT", (i - 1) * (each + 6), 0)
    b.value, b.tip, b.tipBody = c[1], c[3] and c[2], c[3]
    f.buttons[i] = b
  end
  function f:Pick(v)
    self.value = v
    for _, b in ipairs(self.buttons) do b:SetLook(b.value == v and "gold" or "stone") end
  end
  return f
end

-- [-]  12  [+]  All: a number between lo and hi. s:Range(lo, hi, value), s.value, onChange(value)
function K.Stepper(parent, w, allLabel, onChange)
  local s = CreateFrame("Frame", nil, parent)
  s:SetSize(w, 38)
  s.lo, s.hi, s.value = 1, 1, 1
  local function show()
    s.number:SetText(tostring(s.value))
    s.less:SetOn(s.value > s.lo); s.more:SetOn(s.value < s.hi); s.all:SetOn(s.value < s.hi)
  end
  function s:Set(v, quiet)
    self.value = math.max(self.lo, math.min(self.hi, math.floor(v)))
    show()
    if onChange and not quiet then onChange(self.value) end
  end
  local function by(n)
    return function() s:Set(s.value + n * (_G.IsShiftKeyDown and _G.IsShiftKeyDown() and 5 or 1)) end
  end
  s.less = K.Button(s, 44, 38, "stone", "-", by(-1), 20)
  s.less:SetPoint("LEFT")
  s.more = K.Button(s, 44, 38, "stone", "+", by(1), 20)
  s.more:SetPoint("LEFT", 44 + 66, 0)
  s.number = K.Text(s, 26, "ink", nil, "CENTER")
  s.number:SetPoint("CENTER", s, "LEFT", 44 + 33, 0)
  s.all = K.Button(s, w - 160, 38, "stone", allLabel, function() s:Set(s.hi) end)
  s.all:SetPoint("RIGHT")
  function s:Range(lo, hi, value)
    self.lo, self.hi = lo, math.max(lo, hi)
    self:Set(value or hi, true)
  end
  s:EnableMouseWheel(true)
  s:SetScript("OnMouseWheel", function(_, d) s:Set(s.value + d) end)
  return s
end

-- A tick box with its words beside it, on parchment
function K.Tick(parent, w, label, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w, 26)
  b.box = b:CreateTexture(nil, "ARTWORK")
  b.box:SetSize(22, 22); b.box:SetPoint("LEFT"); b.box:SetTexture(K.Art("box"))
  b.mark = b:CreateTexture(nil, "OVERLAY")
  b.mark:SetSize(22, 22); b.mark:SetPoint("CENTER", b.box); b.mark:SetTexture(K.Art("tick"))
  b.text = K.Text(b, 14, "ink")
  b.text:SetPoint("LEFT", b.box, "RIGHT", 8, 0); b.text:SetPoint("RIGHT")
  b.text:SetText(label)
  K.Fit(b.text, w - 32, 10)
  function b:Set(on) self.on = on and true or false; self.mark:SetShown(self.on) end
  b:SetScript("OnClick", function(self)
    self:Set(not self.on)
    HSQ.PlaySound(self.on and 856 or 857)
    if onClick then onClick(self.on) end
  end)
  b:Set(false)
  return b
end

-- A painting that fills a frame, cut to its shape. The path may be any 2:1 picture.
function K.Picture(frame, path, w, h, layer, sub)
  local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub or -6)
  t:SetAllPoints()
  HSQ.Skin:FitPlate(t, path, w, h)
  return t
end
