-- The look of the Hearthsquare Loot window (the user's pick, 2026-12-31: the way through
-- the raid, loot as cards, four columns): its colors, round shapes, buttons, cards and boxes.
-- It works the same alone and on Hearthsquare's engine, so it asks nothing of the widget
-- kit but the black windows' own pieces (UI/BlackKit.lua).
local _, HSQ = ...
local F = {}
HSQ.LootLook = F
local K, L, Items = HSQ.BlackKit, HSQ.L, HSQ.Items

local OWN = "Interface\\AddOns\\Hearthsquare_Loot\\Media\\"
F.OWN = OWN

-- fixed color: the one palette of this window
F.C = {
  base = "0b0f0d", edge = "3d5a43", box = "101713", head = "18211b", line = "2b3a2f", thin = "1b251e", bar = "0e1511",
  text = "eeeeee", dim = "a9b8a9", soft = "cfe0cf", off = "7f9282", gold = "e8c14a", light = "ffe08a", dark = "1b1400",
  frame = "7d6126", hot = "ffd34d", bad = "e0876a", good = "8fd08f", green = "1d2a21", rim = "6f8573", pick = "141c17", pickRim = "4c5f50",
  gray = "8fa396", blue = "5fb7d6", done = "6cbf6c", quiet = "b9a9c9", black = "000000", white = "ffffff", low = "26332a", mine = "4a3d10",
}
local rgb = {}
function F.Rgb(c)
  c = F.C[c] or c
  local x = rgb[c]
  if not x then
    x = { tonumber(c:sub(1, 2), 16) / 255, tonumber(c:sub(3, 4), 16) / 255, tonumber(c:sub(5, 6), 16) / 255 }
    rgb[c] = x
  end
  return x[1], x[2], x[3]
end
local function color(c, a)
  local r, g, b = F.Rgb(c)
  return _G.CreateColor(r, g, b, a or 1)
end
function F.Hex(c, text) return "|cff" .. (F.C[c] or c) .. text .. "|r" end

-- The game's own title letters: they have every language's signs.
local function serif()
  local font = _G.GameFontNormal
  local file = font and font.GetFont and font:GetFont()
  return type(file) == "string" and file or "Fonts\\FRIZQT__.TTF"
end

function F.Text(parent, size, tone, justify, title)
  local t = parent:CreateFontString(nil, "OVERLAY")
  t:SetFont(title and serif() or K.FontFile(), size, "")
  t:SetJustifyH(justify or "LEFT")
  t:SetWordWrap(false)
  function t:Tone(c) self:SetTextColor(F.Rgb(c)) end -- fixed color: this window's palette
  t:Tone(tone or "text")
  return t
end
-- On a painting: a dark edge keeps it readable.
function F.Shade(t) t:SetShadowColor(0, 0, 0, 1); t:SetShadowOffset(1, -1); return t end -- fixed color: a shadow

function F.Fill(parent, c, layer, sub, a)
  local t = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
  function t:Tone(x, alpha) local r, g, b = F.Rgb(x); self:SetColorTexture(r, g, b, alpha or 1) end -- fixed color: this window's palette
  t:Tone(c, a)
  return t
end
-- From one color to another, left to right ("HORIZONTAL") or bottom to top ("VERTICAL").
function F.Blend(t, way, from, a1, to, a2)
  t:SetColorTexture(1, 1, 1, 1) -- fixed color: white, the blend gives the color
  t:SetGradient(way, color(from, a1), color(to, a2))
end
function F.Line(parent, c, layer)
  local t = F.Fill(parent, c or "line", layer or "BORDER", 1)
  t:SetHeight(1)
  return t
end

---------------------------------------------------------------------------
-- Round shapes
---------------------------------------------------------------------------
-- art: disc (full), thin, mid or thick (rings); r: the radius of the corners. tall: the
-- shape is as high as two corners (a pill). :Paint(top, bottom, alpha)
function F.Shape(f, art, r, layer, sub, tall, out)
  local set, o = {}, out or 0
  for row = 1, 3 do for c = 1, 3 do
    if row ~= 2 or not tall then
      local t = f:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
      t:SetTexture(OWN .. "Loot\\" .. art)
      local u, v = (c - 1) / 2, (row - 1) / 2
      t:SetTexCoord(c == 2 and 0.499 or u == 1 and 0.5 or 0, c == 2 and 0.501 or u == 1 and 1 or 0.5,
        row == 2 and 0.499 or v == 1 and 0.5 or 0, row == 2 and 0.501 or v == 1 and 1 or 0.5)
      t:SetPoint("LEFT", f, c == 3 and "RIGHT" or "LEFT", c == 1 and -o or c == 2 and r - o or o - r, 0)
      t:SetPoint("RIGHT", f, c == 1 and "LEFT" or "RIGHT", c == 1 and r - o or c == 2 and o - r or o, 0)
      t:SetPoint("TOP", f, row == 3 and "BOTTOM" or "TOP", 0, row == 1 and o or row == 2 and o - r or r - o)
      t:SetPoint("BOTTOM", f, row == 1 and "TOP" or "BOTTOM", 0, row == 1 and o - r or row == 2 and r - o or -o)
      t.row = row
      set[#set + 1] = t
    end
  end end
  function set:Paint(top, bottom, a)
    local r1, g1, b1 = F.Rgb(top)
    -- (once blended, always by blend: the two ways to color a texture never meet)
    if bottom then self.blended = true elseif self.blended then bottom = top end
    if not bottom then for _, t in ipairs(self) do t:SetVertexColor(r1, g1, b1, a or 1) end return end -- fixed color: this window's palette
    local r2, g2, b2 = F.Rgb(bottom)
    local function at(k) return _G.CreateColor(r1 + (r2 - r1) * k, g1 + (g2 - g1) * k, b1 + (b2 - b1) * k, a or 1) end
    for _, t in ipairs(self) do
      local k1, k2 = 0, 1
      if tall then if t.row == 1 then k2 = 0.5 else k1 = 0.5 end
      elseif t.row == 1 then k2 = 0.04 elseif t.row == 2 then k1, k2 = 0.04, 0.96 else k1 = 0.96 end
      t:SetGradient("VERTICAL", at(k2), at(k1))
    end
  end
  function set:SetShown(on) for _, t in ipairs(self) do t:SetShown(on) end end
  return set
end

-- Light around a frame.
function F.Glow(f, c, a, reach)
  local g = K.Nine(f, "shadow", nil, "BACKGROUND", -8, 22, reach or 12)
  local r, gr, b = F.Rgb(c)
  for _, t in ipairs(g) do t:SetVertexColor(r, gr, b, a or 0.9) end -- fixed color: this window's palette
  return g
end

-- A line symbol of the black windows (Media/Raid), in a color of this window.
function F.Sign(parent, name, size, c)
  local t = parent:CreateTexture(nil, "ARTWORK", nil, 2)
  t:SetTexture(OWN .. "Raid\\" .. name)
  t:SetSize(size, size)
  function t:Tone(x) self:SetVertexColor(F.Rgb(x)) end -- fixed color: this window's palette
  function t:Sign(x) self:SetTexture(OWN .. "Raid\\" .. x) end
  t:Tone(c or "dim")
  return t
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
-- A round button; gold: the one to press. :SetLabel :SetGold :SetUsable(on, why) :SetWidth
function F.Pill(parent, text, onClick, gold, minWidth, high)
  local b = CreateFrame("Button", nil, parent)
  high = high or 28
  b:SetHeight(high)
  b.fill = F.Shape(b, "disc", high / 2, "BACKGROUND", 1, true)
  b.ring = F.Shape(b, "thin", high / 2, "BORDER", 1, true)
  b.label = F.Text(b, high > 30 and 16 or 14, "text", "CENTER")
  b.label:SetPoint("LEFT", 8, 0); b.label:SetPoint("RIGHT", -8, 0)
  b.usable, b.gold = true, gold and true or false
  local function paint(over)
    b.ring:SetShown(not (b.gold and b.usable))
    if not b.usable then b.fill:Paint("box"); b.ring:Paint("line"); b.label:Tone("off")
    elseif b.gold then b.fill:Paint(over and "ffe48c" or "f2d269", over and "e0b440" or "cfa52f"); b.label:Tone("dark")
    else b.fill:Paint(over and "2b3d31" or "green"); b.ring:Paint(b.on and "gold" or "rim"); b.label:Tone(b.on and "light" or "text") end
  end
  b:SetScript("OnEnter", function() paint(true) end)
  b:SetScript("OnLeave", function() paint(false) end)
  b:SetScript("OnClick", function(self) if self.usable and onClick then onClick(self) end end)
  function b:SetLabel(t)
    self.text = t
    self.label:SetText(t)
    self:SetWidth(math.max(minWidth or 64, math.ceil(self.label:GetStringWidth() or 40) + 32))
  end
  function b:SetGold(on) self.gold = on and true or false; paint(false) end
  function b:SetChosen(on) self.on = on and true or false; paint(false) end
  function b:SetUsable(on, why) self.usable = on and true or false; K.Tip(self, not on and why or nil); paint(false) end
  b:SetLabel(text or "")
  paint(false)
  return b
end

-- Buttons in a row that is too narrow for them (long languages): each gives up the same share,
-- its words first lose the air beside them, then end in dots. Returns how wide the row is now.
function F.Fit(list, wide, room)
  if wide <= room then return wide end
  local n, sum = 0, 0
  for _, b in ipairs(list) do if b:IsShown() then n, sum = n + 1, sum + (b:GetWidth() or 60) end end
  local share = (room - (wide - sum)) / math.max(1, sum)
  for _, b in ipairs(list) do if b:IsShown() then b:SetWidth(math.floor((b:GetWidth() or 60) * share)) end end
  return room
end

-- A round choice with a list under it. options(): { { value, label } }, asked when it opens.
-- width nil: as wide as its words.
function F.Pick(parent, width, options, onPick)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(26); b:SetWidth(width or 120)
  b.fill = F.Shape(b, "disc", 13, "BACKGROUND", 1, true); b.fill:Paint("pick")
  b.ring = F.Shape(b, "thin", 13, "BORDER", 1, true); b.ring:Paint("pickRim")
  b.label = F.Text(b, 14, "text"); b.label:SetPoint("LEFT", 13, 0); b.label:SetPoint("RIGHT", -26, 0)
  local arrow = F.Sign(b, "down", 13, "dim"); arrow:SetPoint("RIGHT", -10, 0)
  b.options = options
  function b:Set(v, text)
    self.value = v
    if not text then for _, o in ipairs(options()) do if o.value == v then text = o.label end end end
    self.label:SetText(text or "")
    if not width then self:SetWidth(math.min(240, math.ceil(self.label:GetStringWidth() or 60) + 44)) end
  end
  function b:SetChosen(on) self.ring:Paint(on and "gold" or "pickRim"); self.label:Tone(on and "light" or "text") end
  b:SetScript("OnEnter", function(self) self.fill:Paint("green") end)
  b:SetScript("OnLeave", function(self) self.fill:Paint("pick") end)
  b:SetScript("OnClick", function(self)
    K.OpenMenu(self, options(), self.value, function(v) self:Set(v); onPick(v) end)
  end)
  return b
end

-- A round line to write in. search: with the magnifying glass.
function F.Input(parent, width, hint, onChange, onEnter, search)
  local b = CreateFrame("Frame", nil, parent)
  b:SetSize(width, 26)
  F.Shape(b, "disc", 13, "BACKGROUND", 1, true):Paint("0a0f0c")
  F.Shape(b, "thin", 13, "BORDER", 1, true):Paint("pickRim")
  local left = search and 32 or 13
  if search then F.Sign(b, "search", 13, "off"):SetPoint("LEFT", 12, 0) end
  local e = CreateFrame("EditBox", nil, b)
  e:SetPoint("TOPLEFT", left, 0); e:SetPoint("BOTTOMRIGHT", -12, 0)
  e:SetAutoFocus(false)
  e:SetFont(K.FontFile(), 14, "")
  e:SetTextColor(F.Rgb("text")) -- fixed color: this window's palette
  e:SetMaxLetters(200)
  local h = F.Text(b, 14, "off"); h:SetPoint("LEFT", left, 0); h:SetPoint("RIGHT", -10, 0); h:SetText(hint or "")
  e:SetScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    h:SetShown(t == "")
    if onChange then onChange(t) end
  end)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus(); if onEnter then onEnter(self:GetText() or "") end end)
  b.edit, b.hint = e, h
  return b
end

function F.Switch(parent, onChange)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(38, 20)
  b.track = F.Shape(b, "disc", 10, "BACKGROUND", 1, true)
  b.knob = b:CreateTexture(nil, "ARTWORK"); b.knob:SetTexture(OWN .. "Loot\\disc"); b.knob:SetSize(14, 14)
  function b:Set(on)
    self.value = on and true or false
    self.track:Paint(on and "gold" or "low")
    self.knob:SetVertexColor(F.Rgb(on and "dark" or "gray")) -- fixed color: this window's palette
    self.knob:ClearAllPoints(); self.knob:SetPoint(on and "RIGHT" or "LEFT", on and -3 or 3, 0)
  end
  b:SetScript("OnClick", function(self) self:Set(not self.value); onChange(self.value) end)
  b:Set(false)
  return b
end

-- Buttons in a row from the right (or the left) edge, those that are shown.
function F.Row(list, parent, point, x, y, gap)
  local right = point:find("RIGHT") ~= nil
  for _, b in ipairs(list) do
    if b:IsShown() then
      b:ClearAllPoints()
      b:SetPoint(point, parent, point, right and -x or x, y)
      x = x + (b:GetWidth() or 60) + (gap or 8)
    end
  end
  return x
end

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------
-- One item's facts for the eye: { name, icon, quality, id, link }
function F.Facts(x)
  if type(x) ~= "table" then x = { id = x } end
  if x.name and x.icon and x.quality then return x end
  local d = (x.link or x.id) and Items.Describe(x.link or x.id) or {}
  return { id = x.id, link = x.link, name = d.name or x.name or (x.id and L["Loading..."]) or "", icon = d.icon, quality = d.quality }
end

-- The colors of a card out of the item's quality: deep on top, dark below, light for the edge and the name.
local function mix(q, a, b) return string.format("%02x%02x%02x", math.floor(math.min(1, q[1] * a + b) * 255), math.floor(math.min(1, q[2] * a + b) * 255), math.floor(math.min(1, q[3] * a + b) * 255)) end
local shades = {}
function F.Shades(quality)
  local r, g, b = K.Quality(quality)
  local key = string.format("%.2f%.2f%.2f", r, g, b)
  if not shades[key] then
    local q = { r, g, b }
    shades[key] = { top = mix(q, 0.2, 0.04), low = mix(q, 0.07, 0.03), edge = mix(q, 0.45, 0.52), name = mix(q, 0.58, 0.42), full = mix(q, 1, 0) }
  end
  return shades[key]
end

-- An item's picture in a line of its color; a click is the row's or card's, Shift and Ctrl as in the game.
function F.Icon(parent, size)
  local b = K.Item(parent, size, 14)
  b.name:Hide()
  function b:Put(x)
    local d = F.Facts(x)
    self:SetItem({ id = d.id, link = d.link, name = d.name, icon = d.icon, quality = d.quality })
    local r, g, bl = F.Rgb(F.Shades(d.quality).edge)
    self.frame:SetColorTexture(r, g, bl, 1) -- fixed color: out of the game's own quality color
    return d
  end
  return b
end
function F.ItemName(x)
  local d = F.Facts(x)
  return F.Hex(F.Shades(d.quality).name, d.name)
end

---------------------------------------------------------------------------
-- The loot card, full and slim
---------------------------------------------------------------------------
-- :Put{ item, sub, state, button, gold, onButton, onClick }; picture: how high its picture box is.
function F.Card(parent, w, h, picture, icon)
  local c = CreateFrame("Button", nil, parent)
  c:SetSize(w, h)
  c.glow = F.Glow(c, "hot", 0.75, 12)
  c.back = F.Shape(c, "disc", 9, "BACKGROUND", 0)
  c.ring = F.Shape(c, "thick", 9, "BORDER", 2)
  local p = CreateFrame("Frame", nil, c)
  p:SetPoint("TOPLEFT", 9, -9); p:SetPoint("TOPRIGHT", -9, -9); p:SetHeight(picture or 78)
  p.back = F.Shape(p, "disc", 6, "BACKGROUND", 1)
  p.ring = F.Shape(p, "mid", 6, "BORDER", 2); p.ring:Paint("frame")
  p.light = p:CreateTexture(nil, "BACKGROUND", nil, 3); p.light:SetTexture(OWN .. "Raid\\glow"); p.light:SetPoint("TOPLEFT", -6, 10); p.light:SetPoint("BOTTOMRIGHT", 6, -10)
  c.picture = p
  c.icon = F.Icon(p, icon or 56); c.icon:SetPoint("CENTER")
  c.icon:SetScript("OnClick", function(self, button)
    if _G.IsModifiedClick and _G.IsModifiedClick() then
      if type(self.link) == "string" and _G.HandleModifiedItemClick then pcall(_G.HandleModifiedItemClick, self.link) end
    elseif c.onClick then c.onClick(c, button) end
  end)
  c.name = F.Text(c, 15, "text", "CENTER", true); c.name:SetPoint("TOPLEFT", p, "BOTTOMLEFT", -2, -7); c.name:SetPoint("TOPRIGHT", p, "BOTTOMRIGHT", 2, -7)
  c.sub = F.Text(c, 13.5, "quiet", "CENTER"); c.sub:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -3); c.sub:SetPoint("TOPRIGHT", c.name, "BOTTOMRIGHT", 0, -3)
  c.state = F.Text(c, 14.5, "text", "CENTER"); c.state:SetPoint("TOPLEFT", c.sub, "BOTTOMLEFT", 0, -4); c.state:SetPoint("TOPRIGHT", c.sub, "BOTTOMRIGHT", 0, -4)
  c.button = F.Pill(c, "", function() if c.onButton then c.onButton(c) end end)
  c.button:SetPoint("BOTTOMLEFT", 11, 11); c.button:SetPoint("BOTTOMRIGHT", -11, 11)
  c.time = F.Fill(c, "gold", "ARTWORK", 3); c.time:SetHeight(3); c.time:SetPoint("BOTTOMLEFT", 10, 5); c.time:Hide()
  c:SetScript("OnClick", function(self, button) if self.onClick then self.onClick(self, button) end end)
  c:SetScript("OnEnter", function(self) if self.onClick and not self.gold then self.ring:Paint("gold") end end)
  c:SetScript("OnLeave", function(self) self.ring:Paint(self.gold and "hot" or "frame") end)
  function c:Put(x)
    local d = self.icon:Put(x.item)
    local s = F.Shades(d.quality)
    self.gold, self.onClick, self.onButton = x.gold and true or false, x.onClick, x.onButton
    self.back:Paint(s.top, s.low); p.back:Paint(s.top)
    local r, g, b = F.Rgb(s.full)
    p.light:SetVertexColor(r, g, b, 0.75) -- fixed color: the game's own quality color
    self.ring:Paint(self.gold and "hot" or "frame"); self.glow:SetShown(self.gold)
    -- (a long name in smaller letters before it is cut)
    local file = self.name:GetFont()
    if type(file) == "string" then self.name:SetFont(file, self.size or 15, "") end
    self.name:SetText(F.Hex(s.name, d.name)); self.sub:SetText(x.sub or ""); self.state:SetText(x.state or "")
    local room, wide = (self:GetWidth() or 0) - 16, self.name:GetStringWidth() or 0
    if type(file) == "string" and room > 60 and wide > room then self.name:SetFont(file, math.max(11.5, (self.size or 15) * room / wide - 0.3), "") end
    self.button:SetShown(x.button ~= nil)
    if x.button then
      self.button.label:SetText(x.button)
      self.button:SetGold(x.buttonGold or x.gold); self.button:SetUsable(x.usable ~= false, x.why)
    end
    self.time:SetShown(x.part ~= nil)
    if x.part then self.time:SetWidth(math.max(1, (self:GetWidth() - 20) * math.max(0, math.min(1, x.part)))) end
    self:Show()
  end
  return c
end

function F.Slim(parent, w, h)
  local c = CreateFrame("Button", nil, parent)
  c:SetSize(w, h or 42)
  c.back = F.Shape(c, "disc", 7, "BACKGROUND", 0)
  c.ring = F.Shape(c, "mid", 7, "BORDER", 2)
  c.icon = F.Icon(c, 29); c.icon:SetPoint("LEFT", 8, 0)
  c.name = F.Text(c, 14, "text"); c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 9, 1); c.name:SetPoint("RIGHT", -6, 0)
  c.sub = F.Text(c, 12.5, "quiet"); c.sub:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 9, -1); c.sub:SetPoint("RIGHT", -6, 0)
  c:SetScript("OnClick", function(self, button) if self.onClick then self.onClick(self, button) end end)
  c:SetScript("OnEnter", function(self) self.ring:Paint("gold") end)
  c:SetScript("OnLeave", function(self) self.ring:Paint(self.gold and "hot" or "frame") end)
  function c:Put(x)
    local d = self.icon:Put(x.item)
    local s = F.Shades(d.quality)
    self.gold, self.onClick = x.gold and true or false, x.onClick
    self.back:Paint(s.top, s.low); self.ring:Paint(self.gold and "hot" or "frame")
    self.name:SetText(F.Hex(s.name, d.name)); self.sub:SetText(x.sub or "")
    self:Show()
  end
  return c
end

---------------------------------------------------------------------------
-- Boxes and lists
---------------------------------------------------------------------------
local HEAD = 34
F.HEAD = HEAD
-- A dark box with a gold heading and a word at its right. :SetHead(title, right)
function F.Box(parent, x, y, w, h, title)
  local b = CreateFrame("Frame", nil, parent)
  b:SetPoint("TOPLEFT", x, -y); b:SetSize(w, h)
  F.Shape(b, "disc", 6, "BACKGROUND", 0):Paint("box")
  F.Shape(b, "mid", 6, "BORDER", 2):Paint("line")
  b.title = F.Text(b, 15.5, "gold", "LEFT", true); b.title:SetPoint("LEFT", b, "TOPLEFT", 13, -HEAD / 2)
  b.right = F.Text(b, 13.5, "dim", "RIGHT"); b.right:SetPoint("RIGHT", b, "TOPRIGHT", -13, -HEAD / 2)
  b.title:SetPoint("RIGHT", b.right, "LEFT", -8, 0)
  local line = F.Line(b); line:SetPoint("TOPLEFT", 1, -HEAD); line:SetPoint("TOPRIGHT", -1, -HEAD)
  function b:SetHead(t, r) self.title:SetText(t or ""); self.right:SetText(r or "") end
  b:SetHead(title)
  return b
end

-- Rows of one height with a thin line between them; gold light on the one that is mine or chosen.
function F.List(parent, rowH, make, fill)
  return K.List(parent, rowH, function(r)
    r.back:SetColorTexture(F.Rgb("head")) -- fixed color: this window's palette
    r.line:SetColorTexture(F.Rgb("thin")) -- fixed color: this window's palette
    r.lit = r:CreateTexture(nil, "BACKGROUND", nil, 2); r.lit:SetAllPoints(); F.Blend(r.lit, "HORIZONTAL", "mine", 1, "box", 1); r.lit:Hide()
    function r:SetMine(on) self.lit:SetShown(on and true or false) end
    make(r)
  end, fill)
end

-- A box of its own for a list, from under the heading down to low over its foot.
function F.Into(list, box, top, low)
  list:SetPoint("TOPLEFT", box, "TOPLEFT", 2, -(top or HEAD) - 1)
  list:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -2, low or 4)
  return list
end

-- A few words in the middle of an empty place.
function F.Empty(parent, width)
  local t = F.Text(parent, 14, "dim", "CENTER")
  t:SetWordWrap(true); t:SetWidth(width); t:SetPoint("CENTER", 0, -8)
  return t
end

---------------------------------------------------------------------------
-- Names
---------------------------------------------------------------------------
-- The class by whoever knows it: the raid, else the guild.
function F.ClassOf(name)
  if type(name) ~= "string" then return nil end
  local m = HSQ.Members and HSQ.Members:Get(name)
  return HSQ.RaidLoot:ClassOf(name) or m and m.class or nil
end
function F.Name(name, class)
  class = class or F.ClassOf(name)
  local c = class and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[class]
  if type(c) == "table" and type(c.colorStr) == "string" then return "|c" .. c.colorStr .. tostring(name) .. "|r" end
  return tostring(name or "")
end
function F.Names(list, most)
  local out = {}
  for i, n in ipairs(list) do
    if most and i > most then out[#out + 1] = string.format(L["%d more"], #list - most); break end
    out[#out + 1] = F.Name(n)
  end
  return table.concat(out, ", ")
end
function F.Players()
  local out = {}
  for _, n in ipairs((HSQ.RaidLoot:Players())) do out[#out + 1] = { value = n, label = F.Name(n), plain = n } end
  table.sort(out, function(a, b) return a.plain < b.plain end)
  return out
end
function F.Fight() return _G.InCombatLockdown ~= nil and _G.InCombatLockdown() and true or false end
