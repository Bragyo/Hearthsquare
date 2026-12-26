-- Skin: Hearthsquare's look. Dark tooled leather, thin gold trim and clean parchment
-- pages (from the user's mockups), built from our own art in Media/ plus a few of
-- the game's standard pieces. Pages on parchment use dark "ink" fonts; dark areas
-- (title bar, menu, pop-ups, tooltips) keep the game's light fonts.
-- Switch it off ("Hearthsquare look") or set Lite mode to "Always on" for the plain
-- game windows.
local _, HSQ = ...
local Skin = {}
HSQ.Skin = Skin
local Settings, L = HSQ.Settings, HSQ.L

Settings:Define({
  key = "skin", category = "appearance", default = true,
  label = "Hearthsquare look",
  help = "On: leather, gold and parchment windows. Off: the game's plain standard windows. Takes effect after /reload.",
  onChange = function() HSQ:Print(L["Type /reload to apply the new look."]) end,
})

-- Text size: small, normal or large for the whole addon. Every font object the
-- addon makes (ink fonts, the copies of the game's light fonts, button and title
-- fonts) is that many points smaller or larger; text that uses them follows at once.
local SIZE_DELTA = { small = -1, normal = 0, large = 2 }
Skin.TEXT_SIZES = SIZE_DELTA
Settings:Define({
  key = "textSize", category = "appearance", type = "choice", default = "normal",
  choices = { { value = "small", label = "Small" }, { value = "normal", label = "Normal" }, { value = "large", label = "Large" } },
  label = "Text size",
  help = "The size of the addon's text. It changes at once; type /reload afterwards so every page fits the new size.",
  onChange = function()
    Skin:ApplyTextSize()
    HSQ:Print(L["Text size changed. Type /reload so every page fits it."])
  end,
})
function Skin:TextDelta() return SIZE_DELTA[Settings:Get("textSize")] or 0 end
-- A point size in the chosen text size (for text that sets its own font).
function Skin:Size(n) return n + self:TextDelta() end

-- Everything below reads the current theme (Theme/Themes.lua): its fonts, its inks,
-- its page color, its art and its painted colors. Skin.INK, Skin.PARCHMENT and
-- Skin.INK_MAP are views of that theme: the same tables, filled by ApplyTheme.
local TITLE_FONT, BODY_FONT

-- Ink colors for text on the page surface ("parchment", whatever the theme makes it)
Skin.INK = {}
Skin.PARCHMENT = {} -- average page color, for contrast checks

function Skin:Enabled()
  if self.forced ~= nil then return self.forced end
  if not Settings:Get("skin") then return false end
  return Settings:Get("liteMode") ~= "on"
end

---------------------------------------------------------------------------
-- Paths
---------------------------------------------------------------------------
-- The current theme's table for a piece: its own art first, else the shared piece.
function Skin:Piece(name)
  local own = HSQ.Themes and HSQ.Themes:OwnPiece(self.theme, name)
  return own or (HSQ.MediaData and HSQ.MediaData.pieces[name])
end

-- Does the theme show ornaments (rule ends, flourishes, brackets)?
function Skin:Ornaments() return not (self.theme and self.theme.ornaments == false) end

-- Texture path without extension: the game picks the .blp we ship. Ornaments are
-- nil in a theme without them.
function Skin:Path(name)
  if type(name) == "string" and name:sub(1, 9) == "ornament-" and not self:Ornaments() then return nil end
  local p = self:Piece(name)
  return p and (HSQ.MediaData.root .. p.file) or nil
end

-- The text color on a button plate (crimson, stone, quiet, gold) in the current theme.
function Skin:PlateInk(look)
  local ink = self.theme and self.theme.plateInk
  local base = HSQ.Themes and HSQ.Themes:Get("hearthsquare")
  return ink and ink[look] or base and base.plateInk[look] or { 1, 1, 1 }
end

-- The text color on a plate while its button is disabled (Themes:DisabledInk).
function Skin:PlateDisabledInk(look)
  local own = self.theme and self.theme.plateDisabled
  local base = HSQ.Themes and HSQ.Themes:Get("hearthsquare")
  return own and own[look] or base and base.plateDisabled and base.plateDisabled[look] or { 0.5, 0.5, 0.5 }
end

function Skin:TitleFont() return TITLE_FONT end
function Skin:BodyFont() return BODY_FONT end

-- A painted color (not text) by its role: r, g, b, a. alpha replaces the role's own.
-- The roles are listed in Themes.ROLES. An unknown role gives Hearthsquare's, then white.
function Skin:Role(name, alpha)
  local roles = self.theme and self.theme.roles
  local c = roles and roles[name]
  if not c then
    local base = HSQ.Themes and HSQ.Themes:Get("hearthsquare")
    c = base and base.roles[name] or { 1, 1, 1, 1 }
  end
  return c[1], c[2], c[3], alpha or c[4] or 1
end

local iconSet
function Skin:IconPath(name)
  if not iconSet then
    iconSet = {}
    for _, n in ipairs(HSQ.MediaData and HSQ.MediaData.icons or {}) do iconSet[n] = true end
  end
  if iconSet[name] then return HSQ.MediaData.root .. "Icons\\" .. name end
end

-- The picture of a title or a guild total (World/Legends.lua): its own painting,
-- one of our icons, or the game icon it names. Second value: true for one
-- of ours, which is drawn whole (a game icon loses its grey edge).
function Skin:TitleArt(def)
  if type(def) ~= "table" then return nil end
  for _, n in ipairs(def.art and HSQ.MediaData and HSQ.MediaData.titles or {}) do
    if n == def.art then return HSQ.MediaData.root .. "Titles\\" .. n, true end
  end
  local sign = def.skin and self:IconPath(def.skin)
  if sign then return sign, true end
  if type(def.icon) == "string" then return "Interface\\Icons\\" .. def.icon, false end
end

---------------------------------------------------------------------------
-- Fonts: ink versions of the game's font objects for parchment pages
---------------------------------------------------------------------------
-- game font -> { ink font name, font file, size, ink role }; the font file is the
-- theme's ("title" or "body", filled in by ApplyTheme)
local INK_MAP = {
  GameFontHighlight = { "HSQInkBody", "body", 13, "text" },
  GameFontHighlightSmall = { "HSQInkBodySmall", "body", 11, "text" },
  GameFontNormal = { "HSQInkAccent", "body", 13, "accent" },
  GameFontNormalSmall = { "HSQInkAccentSmall", "body", 11, "accent" },
  GameFontNormalLarge = { "HSQInkHeader", "title", 19, "heading" },
  GameFontDisable = { "HSQInkMuted", "body", 13, "muted" },
  GameFontDisableSmall = { "HSQInkMutedSmall", "body", 11, "muted" },
}
local INK_FACE = {}
for game, def in pairs(INK_MAP) do INK_FACE[game] = def[2] end
Skin.INK_MAP = INK_MAP

-- Button text: one font object per plate, in the theme's plate ink. The look is
-- the game's light font (crimson, stone) or the accent ink font (quiet, gold).
-- The third and fourth: the font object for the disabled button and the font it
-- starts from (its color is the theme's plateDisabled ink for that plate).
local BUTTON_FONTS = {
  crimson = { "HSQButtonCrimson", "GameFontHighlight", "HSQButtonCrimsonDisabled", "GameFontDisable" },
  stone = { "HSQButtonStone", "GameFontHighlight", "HSQButtonStoneDisabled", "GameFontDisable" },
  quiet = { "HSQButtonQuiet", "HSQInkAccent", "HSQButtonQuietDisabled", "HSQInkMuted" },
  gold = { "HSQButtonGold", "HSQInkAccent", "HSQButtonGoldDisabled", "HSQInkMuted" },
}
Skin.BUTTON_FONTS = BUTTON_FONTS

-- The game's light fonts, for dark areas: our own copies, so the text size setting
-- reaches them too. game font -> our font object's name.
local DARK_MAP = {}
for game, def in pairs(INK_MAP) do DARK_MAP[game] = (def[1]:gsub("^HSQInk", "HSQDark")) end
Skin.DARK_MAP = DARK_MAP

local fontsMade = false
local made = {} -- the font objects, by name, so a theme change can paint them again
-- Our copy of a game font, when the copy can be made here; nil otherwise.
local function darkFont(game)
  local f = made[DARK_MAP[game] or false]
  if f and f.SetFontObject and _G[game] then return f end
end
local function paintFonts()
  local delta = Skin:TextDelta()
  for game in pairs(DARK_MAP) do
    local f = darkFont(game)
    if f then
      f:SetFontObject(_G[game]) -- back to the game's own face, size and color
      if delta ~= 0 and f.GetFont and f.SetFont then
        local file, size, flags = f:GetFont()
        if type(file) == "string" and type(size) == "number" then f:SetFont(file, size + delta, flags or "") end
      end
      -- a theme may write its light text in its own hand and warm inks (the new look, on wood)
      local def = INK_MAP[game]
      local warm = Skin.theme and Skin.theme.darkFonts and Skin.theme.darkInk and Skin.theme.darkInk[def[4]]
      if warm and f.SetTextColor and f.SetFont then
        f:SetFont(BODY_FONT, (def[3] < 12 and 10.5 or math.min(def[3], 16)) + delta, "")
        f:SetTextColor(warm[1], warm[2], warm[3])
      end
    end
  end
  for _, def in pairs(INK_MAP) do
    local f = made[def[1]]
    if f and f.SetFont then
      f:SetFont(def[2], def[3] + delta, "")
      local c = Skin.INK[def[4]]
      f:SetTextColor(c[1], c[2], c[3])
      f:SetShadowOffset(0, 0)
    end
  end
  local title = made.HSQTitleFont
  if title and title.SetFont then
    title:SetFont(TITLE_FONT, 24 + delta, "")
    title:SetTextColor(Skin:Role("titleText"))
    title:SetShadowOffset(1, -1); title:SetShadowColor(Skin:Role("shade", 0.9))
  end
  for look, def in pairs(BUTTON_FONTS) do
    local f = made[def[1]]
    if f and f.SetFont then
      local base = made[def[2]] or darkFont(def[2]) or _G[def[2]]
      if f.SetFontObject and base then f:SetFontObject(base) else f:SetFont(BODY_FONT, 13 + delta, "") end
      local c = Skin:PlateInk(look)
      f:SetTextColor(c[1], c[2], c[3])
    end
    local d = made[def[3]]
    if d and d.SetFont then
      local base = made[def[4]] or darkFont(def[4]) or _G[def[4]]
      if d.SetFontObject and base then d:SetFontObject(base) else d:SetFont(BODY_FONT, 13 + delta, "") end
      local c = Skin:PlateDisabledInk(look)
      d:SetTextColor(c[1], c[2], c[3])
    end
  end
  local number = made.HSQNumberFont -- the numbers on the new look's stat tiles
  if number and number.SetFont then
    number:SetFont(BODY_FONT, 17 + delta, "")
    local c = Skin.INK.heading
    number:SetTextColor(c[1], c[2], c[3])
  end
  local page = made.HSQPageTitleFont
  if page and page.SetFont then
    page:SetFont(TITLE_FONT, 26 + delta, "")
    local c = Skin.INK.heading
    page:SetTextColor(c[1], c[2], c[3])
  end
end
local function makeFonts()
  if fontsMade or not CreateFont then return end
  fontsMade = true
  for _, def in pairs(INK_MAP) do made[def[1]] = CreateFont(def[1]) end
  for _, name in pairs(DARK_MAP) do made[name] = CreateFont(name) end
  for _, def in pairs(BUTTON_FONTS) do made[def[1]] = CreateFont(def[1]); made[def[3]] = CreateFont(def[3]) end
  made.HSQTitleFont = CreateFont("HSQTitleFont")
  made.HSQPageTitleFont = CreateFont("HSQPageTitleFont")
  made.HSQNumberFont = CreateFont("HSQNumberFont")
  paintFonts()
end

function Skin:EnsureFonts() makeFonts() end

-- The text size setting changed: paint every font object again.
function Skin:ApplyTextSize()
  makeFonts()
  if fontsMade then paintFonts() end
end

local inkCodes = {} -- InkText's cache of readable colors, for the current page color

-- Take on a theme: its fonts, inks and page color (in place, so every reader of
-- Skin.INK and Skin.PARCHMENT sees them), its art and its painted colors. Runs at
-- load (Hearthsquare) and again once saved data says which theme was chosen.
function Skin:ApplyTheme(theme)
  if type(theme) ~= "table" then return end
  self.theme = theme
  TITLE_FONT, BODY_FONT = theme.titleFont, theme.bodyFont
  -- in place, down to each color, so a table somebody kept stays current
  for k in pairs(self.INK) do if not theme.ink[k] then self.INK[k] = nil end end
  for k, c in pairs(theme.ink) do
    local mine = self.INK[k] or {}
    mine[1], mine[2], mine[3] = c[1], c[2], c[3]
    self.INK[k] = mine
  end
  self.PARCHMENT[1], self.PARCHMENT[2], self.PARCHMENT[3] = theme.page[1], theme.page[2], theme.page[3]
  for game, def in pairs(INK_MAP) do def[2] = INK_FACE[game] == "title" and TITLE_FONT or BODY_FONT end
  for k in pairs(inkCodes) do inkCodes[k] = nil end
  if fontsMade then paintFonts() end
end
if HSQ.Themes then Skin:ApplyTheme(HSQ.Themes:Current()) end

-- Which surface a frame sits on: the nearest ancestor that says.
function Skin:Surface(frame)
  local depth = 0
  while frame and depth < 40 do
    local s = rawget(frame, "hsqSurface")
    if s then return s end
    frame = frame.GetParent and frame:GetParent() or nil
    depth = depth + 1
  end
  return "dark"
end

function Skin:OnParchment(frame) return self:Enabled() and self:Surface(frame) == "parchment" end

-- The font object to use for text created on this parent.
function Skin:Font(parent, font)
  font = font or "GameFontHighlight"
  if self:OnParchment(parent) then
    makeFonts()
    local def = INK_MAP[font]
    if def then return def[1] end
  elseif DARK_MAP[font] then
    makeFonts()
    if darkFont(font) then return DARK_MAP[font] end
  end
  return font
end

-- Text color for a role, matching the surface.
function Skin:Color(parent, role)
  if self:OnParchment(parent) then
    local c = self.INK[role] or self.INK.text
    return c[1], c[2], c[3]
  end
  return HSQ.Theme:Color(role)
end

function Skin:MarkParchment(frame) rawset(frame, "hsqSurface", "parchment"); return frame end
function Skin:MarkDark(frame) rawset(frame, "hsqSurface", "dark"); return frame end

---------------------------------------------------------------------------
-- Building blocks
---------------------------------------------------------------------------
-- A tiling texture filling the frame.
function Skin:Tile(frame, name, layer, sub)
  local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
  t:SetAllPoints()
  t:SetTexture(self:Path(name), "REPEAT", "REPEAT")
  if t.SetHorizTile then t:SetHorizTile(true); t:SetVertTile(true) end
  return t
end

-- Nine-slice: corners stay `px` pixels, edges stretch, middle fills (unless noCenter).
function Skin:NineSlice(frame, name, px, layer, sub, noCenter)
  local p = self:Piece(name)
  local s = p and p.slice or { l = 0.25, r = 0.25, t = 0.25, b = 0.25 }
  local path = self:Path(name)
  local set = {}
  local cols = { { 0, s.l }, { s.l, 1 - s.r }, { 1 - s.r, 1 } }
  local rows = { { 0, s.t }, { s.t, 1 - s.b }, { 1 - s.b, 1 } }
  local pxw = px
  local pxh = px * ((p and p.slice) and ((s.t * p.h) / math.max(1, s.l * p.w)) or 1)
  for r = 1, 3 do
    for c = 1, 3 do
      if not (noCenter and r == 2 and c == 2) then
        local t = frame:CreateTexture(nil, layer or "BORDER", nil, sub or 0)
        t:SetTexture(path)
        t:SetTexCoord(cols[c][1], cols[c][2], rows[r][1], rows[r][2])
        set[#set + 1] = t
        -- corners and edges keep their size; the rest stretches
        if c ~= 2 then t:SetWidth(pxw) end
        if r ~= 2 then t:SetHeight(pxh) end
        local function anchor(point, rel, x, y) t:SetPoint(point, frame, rel, x, y) end
        if r == 1 and c == 1 then anchor("TOPLEFT", "TOPLEFT", 0, 0)
        elseif r == 1 and c == 3 then anchor("TOPRIGHT", "TOPRIGHT", 0, 0)
        elseif r == 3 and c == 1 then anchor("BOTTOMLEFT", "BOTTOMLEFT", 0, 0)
        elseif r == 3 and c == 3 then anchor("BOTTOMRIGHT", "BOTTOMRIGHT", 0, 0)
        elseif r == 1 then anchor("TOPLEFT", "TOPLEFT", pxw, 0); anchor("TOPRIGHT", "TOPRIGHT", -pxw, 0)
        elseif r == 3 then anchor("BOTTOMLEFT", "BOTTOMLEFT", pxw, 0); anchor("BOTTOMRIGHT", "BOTTOMRIGHT", -pxw, 0)
        elseif c == 1 then anchor("TOPLEFT", "TOPLEFT", 0, -pxh); anchor("BOTTOMLEFT", "BOTTOMLEFT", 0, pxh)
        elseif c == 3 then anchor("TOPRIGHT", "TOPRIGHT", 0, -pxh); anchor("BOTTOMRIGHT", "BOTTOMRIGHT", 0, pxh)
        else anchor("TOPLEFT", "TOPLEFT", pxw, -pxh); anchor("BOTTOMRIGHT", "BOTTOMRIGHT", -pxw, pxh) end
      end
    end
  end
  function set:SetVertexColor(...) for _, t in ipairs(self) do t:SetVertexColor(...) end end
  function set:SetShown(v) for _, t in ipairs(self) do t:SetShown(v) end end
  return set
end

-- A button plate (crimson, stone or quiet): left cap, stretching middle, right cap.
function Skin:Plate(frame, name, layer, sub)
  local p = self:Piece(name)
  local s = p and p.slice or { l = 0.06, r = 0.06 }
  local path = self:Path(name)
  local set = {}
  for i, cx in ipairs({ { 0, s.l }, { s.l, 1 - s.r }, { 1 - s.r, 1 } }) do
    local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
    t:SetTexture(path)
    t:SetTexCoord(cx[1], cx[2], 0, 1)
    set[i] = t
  end
  local function layout()
    local h = frame:GetHeight() or 24
    local cap = math.max(4, math.floor(h * ((s.l * (p and p.w or 512)) / (p and p.h or 128)) + 0.5))
    set[1]:ClearAllPoints(); set[1]:SetPoint("TOPLEFT"); set[1]:SetPoint("BOTTOMLEFT"); set[1]:SetWidth(cap)
    set[3]:ClearAllPoints(); set[3]:SetPoint("TOPRIGHT"); set[3]:SetPoint("BOTTOMRIGHT"); set[3]:SetWidth(cap)
    set[2]:ClearAllPoints(); set[2]:SetPoint("TOPLEFT", set[1], "TOPRIGHT"); set[2]:SetPoint("BOTTOMRIGHT", set[3], "BOTTOMLEFT")
  end
  layout()
  if frame.HookScript then frame:HookScript("OnSizeChanged", layout) end
  function set:SetVertexColor(...) for _, t in ipairs(self) do t:SetVertexColor(...) end end
  function set:SetShown(v) for _, t in ipairs(self) do t:SetShown(v) end end
  function set:SetPlate(newName)
    local np = Skin:Path(newName)
    for _, t in ipairs(self) do t:SetTexture(np) end
  end
  return set
end

-- A thin gold line, optionally ending in the diamond ornament (when the theme has ornaments).
function Skin:Rule(parent, withEnd)
  withEnd = withEnd and self:Ornaments()
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetHeight(10)
  local line = holder:CreateTexture(nil, "ARTWORK")
  line:SetHeight(1)
  line:SetPoint("LEFT", 0, 0)
  line:SetPoint("RIGHT", withEnd and -26 or 0, 0)
  line:SetColorTexture(self:Role("goldLine"))
  HSQ.Util.Crisp(line)
  if withEnd then
    local cap = holder:CreateTexture(nil, "ARTWORK")
    cap:SetTexture(self:Path("ornament-ruleend"))
    cap:SetSize(40, 10)
    cap:SetPoint("RIGHT", 0, 0)
    holder.cap = cap
  end
  holder.line = line
  return holder
end

-- A soft darker edge around a parchment area (four gradients).
local function edgeShade(frame, size, alpha)
  local function g(point1, point2, horizontal, flip)
    local t = frame:CreateTexture(nil, "BORDER", nil, 1)
    t:SetColorTexture(1, 1, 1, 1)
    t:SetPoint(point1); t:SetPoint(point2)
    if horizontal then t:SetWidth(size) else t:SetHeight(size) end
    local sr, sg, sb = Skin:Role("pageShade")
    local dark, clear = { sr, sg, sb, alpha }, { sr, sg, sb, 0 }
    local a, b = dark, clear
    if flip then a, b = clear, dark end
    if t.SetGradient and CreateColor then
      pcall(t.SetGradient, t, horizontal and "HORIZONTAL" or "VERTICAL", CreateColor(unpack(a)), CreateColor(unpack(b)))
    else
      t:SetAlpha(0)
    end
    return t
  end
  g("TOPLEFT", "BOTTOMLEFT", true, false)
  g("TOPRIGHT", "BOTTOMRIGHT", true, true)
  g("BOTTOMLEFT", "BOTTOMRIGHT", false, false)
  g("TOPLEFT", "TOPRIGHT", false, true)
end

-- A parchment page (the main content area): tile, soft edge, thin border.
function Skin:Page(frame)
  self:MarkParchment(frame)
  frame.bg = self:Tile(frame, "parchment", "BACKGROUND", 0)
  edgeShade(frame, 26, 0.35)
  local border = frame:CreateTexture(nil, "BORDER", nil, 2)
  border:SetPoint("TOPLEFT", -1, 1); border:SetPoint("BOTTOMRIGHT", 1, -1)
  border:SetColorTexture(self:Role("edge"))
  border:SetDrawLayer("BACKGROUND", -1)
  return frame
end

-- A lighter parchment card with a thin gold border.
function Skin:Card(frame)
  self:MarkParchment(frame)
  frame.card = self:NineSlice(frame, "card", 14, "BACKGROUND", 1)
  return frame
end

-- Brass nails in a card's corners (the new look; other themes have none).
-- small = closer to the corner, for cards whose content comes near it.
function Skin:Nails(frame, small)
  local path = self:Path("nail")
  if not path then return end
  frame.nails = {}
  local d, size = small and 3 or 6, small and 11 or 13
  for i, p in ipairs({ { "TOPLEFT", d, -d }, { "TOPRIGHT", -d, -d }, { "BOTTOMLEFT", d, d }, { "BOTTOMRIGHT", -d, d } }) do
    local t = frame:CreateTexture(nil, "BORDER", nil, 3)
    t:SetTexture(path)
    t:SetSize(size, size)
    t:SetPoint(p[1], p[2], p[3])
    frame.nails[i] = t
  end
end

-- The X that closes a window: the game's own, or the new look's red plate. It
-- hides its window by itself, as the game's does.
function Skin:CloseButton(parent)
  if not (HSQ.NewLook and HSQ.NewLook:On()) then return CreateFrame("Button", nil, parent, "UIPanelCloseButton") end
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(26, 26)
  b.plate = self:NineSlice(b, "plate-crimson", 7, "BACKGROUND", 0)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 7, -7); b.icon:SetPoint("BOTTOMRIGHT", -7, 7)
  b.icon:SetTexture(self:IconPath("cancel"))
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 2, -2); hl:SetPoint("BOTTOMRIGHT", -2, 2)
  hl:SetColorTexture(self:Role("buttonHover"))
  b:SetScript("OnClick", function() parent:Hide() end)
  return b
end

-- Dark leather panel with the gold-trimmed frame (pop-ups, dialogs).
-- opts.bare: no shade over the new look's wooden boards.
function Skin:Dialog(frame, opts)
  opts = opts or {}
  self:MarkDark(frame)
  frame.leather = self:Tile(frame, "leather", "BACKGROUND", 0)
  frame.border = self:NineSlice(frame, "frame", opts.corner or 28, "BORDER", 0, true)
  if self.theme and self.theme.darkFonts and not opts.bare then -- (small text stands on calm wood, not across the seams)
    frame.shade = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    frame.shade:SetPoint("TOPLEFT", 4, -4); frame.shade:SetPoint("BOTTOMRIGHT", -4, 4)
    frame.shade:SetColorTexture(self:Role("panel", 0.72))
  end
  return frame
end

-- Small square gold-framed button with one of our icons (gear and so on).
function Skin:SquareButton(parent, iconName, size, onClick, tipTitle, tipBody)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size or 30, size or 30)
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(); bg:SetTexture(self:Path("squarebutton"))
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("CENTER")
  b.icon:SetSize((size or 30) * 0.58, (size or 30) * 0.58)
  b.icon:SetTexture(self:IconPath(iconName) or iconName)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(); hl:SetTexture(self:Path("squarebutton")); hl:SetBlendMode("ADD"); hl:SetAlpha(0.35)
  if onClick then b:SetScript("OnClick", onClick) end
  if tipTitle then HSQ.Widgets.AttachHelp(b, tipTitle, tipBody) end
  return b
end

---------------------------------------------------------------------------
-- A whole window: leather body, gold-trimmed frame, title bar (logo, title,
-- subtitle), close and settings buttons, status bar, and a content area.
--   opts = { title, subtitle, logo (icon name), crest (true = Theme crest), status = true,
--            gear = function, closeName = "Name for UISpecialFrames" }
-- Returns parts: { content, title, subtitle, logo, statusLeft, statusRight, close, gear }
---------------------------------------------------------------------------
-- The frame is a slim wood rim (about 13 px) with brass corner brackets (34 px);
-- EDGE_X and EDGE_B keep content just inside the rim
Skin.TITLE_H, Skin.STATUS_H, Skin.EDGE, Skin.EDGE_X, Skin.EDGE_B = 58, 28, 14, 18, 18

function Skin:Window(f, opts)
  opts = opts or {}
  makeFonts()
  self:MarkDark(f)
  local parts = {}
  f.leather = self:Tile(f, "leather", "BACKGROUND", 0)
  f.border = self:NineSlice(f, "frame", 34, "BORDER", 0, true)

  -- title bar
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", self.EDGE_X, -self.EDGE)
  bar:SetPoint("TOPRIGHT", -self.EDGE_X, -self.EDGE)
  bar:SetHeight(self.TITLE_H - self.EDGE)
  local barLine = bar:CreateTexture(nil, "ARTWORK")
  barLine:SetHeight(1)
  barLine:SetPoint("BOTTOMLEFT", 4, 0); barLine:SetPoint("BOTTOMRIGHT", -4, 0)
  barLine:SetColorTexture(self:Role("chromeLine"))
  HSQ.Util.Crisp(barLine)
  parts.bar = bar

  local logo = CreateFrame("Frame", nil, bar)
  logo:SetSize(40, 40)
  logo:SetPoint("LEFT", 16, 0) -- clear of the corner bracket
  logo.bg = logo:CreateTexture(nil, "BACKGROUND")
  logo.bg:SetAllPoints(); logo.bg:SetTexture(self:Path("squarebutton"))
  logo.icon = logo:CreateTexture(nil, "ARTWORK")
  logo.icon:SetSize(28, 28)
  logo.icon:SetPoint("CENTER") -- emblems are always centered
  logo.icon:SetTexture(self:IconPath(opts.logo or "house"))
  parts.logo = logo

  local title = bar:CreateFontString(nil, "OVERLAY")
  title:SetFontObject("HSQTitleFont")
  title:SetPoint("LEFT", logo, "RIGHT", 12, 5)
  title:SetText(opts.title or "Hearthsquare")
  parts.title = title
  local sub = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 22, -1)
  sub:SetTextColor(self:Role("chromeText"))
  parts.subtitle = sub
  -- small flourishes either side of the subtitle (themes with ornaments)
  parts.subFlourish = {}
  if self:Ornaments() then
    local flL = bar:CreateTexture(nil, "ARTWORK")
    flL:SetTexture(self:Path("ornament-ruleend")); flL:SetSize(18, 5)
    flL:SetTexCoord(1, 0, 0, 1) -- mirrored, diamond pointing in
    flL:SetPoint("RIGHT", sub, "LEFT", -4, 0)
    local flR = bar:CreateTexture(nil, "ARTWORK")
    flR:SetTexture(self:Path("ornament-ruleend")); flR:SetSize(18, 5)
    flR:SetPoint("LEFT", sub, "RIGHT", 4, 0)
    parts.subFlourish = { flL, flR }
  end
  function parts:SetSubtitle(text)
    sub:SetText(text or "")
    local has = text and text ~= ""
    for _, fl in ipairs(self.subFlourish) do fl:SetShown(has) end
  end
  parts:SetSubtitle(opts.subtitle)

  local close = self:CloseButton(bar)
  close:SetPoint("RIGHT", -14, 0) -- clear of the corner bracket
  close:SetScript("OnClick", function() f:Hide() end)
  parts.close = close
  if opts.gear then
    parts.gear = self:SquareButton(bar, "gear", 30, opts.gear, L["Settings"])
    parts.gear:SetPoint("RIGHT", close, "LEFT", -6, 0)
  end
  -- the page helper's question mark, for pop-up windows that name a help key
  -- (opts.help: a key or a function giving one). The main window has its own on each page.
  if opts.help and HSQ.HelpPanel then
    parts.help = HSQ.HelpPanel:WindowMark(bar, opts.help, function() return parts.content end)
    parts.help:SetPoint("RIGHT", parts.gear or close, "LEFT", -8, 0)
  end
  -- small status text in the title bar (who's online and so on)
  parts.online = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  parts.online:SetPoint("RIGHT", parts.help or parts.gear or close, "LEFT", -10, 0)
  parts.online:SetTextColor(self:Role("chromeMuted"))

  -- status bar
  local status
  if opts.status then
    status = CreateFrame("Frame", nil, f)
    status:SetPoint("BOTTOMLEFT", self.EDGE_X, self.EDGE_B)
    status:SetPoint("BOTTOMRIGHT", -self.EDGE_X, self.EDGE_B)
    status:SetHeight(self.STATUS_H - 4)
    local line = status:CreateTexture(nil, "ARTWORK")
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 4, 0); line:SetPoint("TOPRIGHT", -4, 0)
    line:SetColorTexture(self:Role("chromeLine", 0.55))
    HSQ.Util.Crisp(line)
    parts.statusLeft = status:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    parts.statusLeft:SetPoint("LEFT", 10, -1)
    parts.statusLeft:SetTextColor(self:Role("chromeMuted"))
    parts.statusRight = status:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    parts.statusRight:SetPoint("RIGHT", -24, -1)
    parts.status = status
  end

  -- content area between the bars
  local content = CreateFrame("Frame", nil, f)
  content:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  if status then content:SetPoint("BOTTOMRIGHT", status, "TOPRIGHT", 0, 6)
  else content:SetPoint("BOTTOMRIGHT", -self.EDGE_X, self.EDGE_B) end
  parts.content = content
  return parts
end

-- Quality color for item names, made readable on parchment.
function Skin:QualityColor(parent, r, g, b)
  if not self:OnParchment(parent) then return r, g, b end
  -- common (white) quality: the dark ink of the page text, not a pale grey
  if type(r) == "number" and r >= 0.99 and g >= 0.99 and b >= 0.99 then
    local c = self.INK.text
    return c[1], c[2], c[3]
  end
  local Palette = HSQ.Palette
  if Palette and Palette.EnsureContrast then
    local c = Palette.EnsureContrast({ r, g, b }, self.PARCHMENT, 4.0)
    return c[1], c[2], c[3]
  end
  return r * 0.6, g * 0.6, b * 0.6
end

-- Text with color codes in it (class-colored names, green zone names, item
-- links) written for the game's dark windows: on parchment the light colors
-- vanish. This darkens each color just enough to read, keeping its hue.
function Skin:InkText(text)
  if type(text) ~= "string" or not text:find("|c", 1, true) then return text end
  local Palette = HSQ.Palette
  if not (Palette and Palette.EnsureContrast) then return text end
  return (text:gsub("|c(%x%x)(%x%x)(%x%x)(%x%x)", function(a, r, g, b)
    local key = (r .. g .. b):lower()
    local out = inkCodes[key]
    if not out then
      local c = Palette.EnsureContrast({ tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255 }, self.PARCHMENT, 4.0)
      out = string.format("%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
      inkCodes[key] = out
    end
    return "|c" .. a .. out
  end))
end

-- Headings in the title font. That font draws small letters as little capitals,
-- so a heading written like a sentence ("Who's around") looks unevenly
-- capitalised. Shown in heading case it reads as an inscription: every word
-- starts with a capital, except short joining words in the middle.
-- English only: other languages have their own rules for capitals in titles.
local SMALL_WORDS = { a = true, an = true, ["and"] = true, as = true, at = true, but = true, by = true, ["for"] = true, from = true,
  ["in"] = true, of = true, on = true, ["or"] = true, per = true, the = true, to = true, vs = true, with = true }
function Skin.HeadingCase(text)
  if type(text) ~= "string" or text == "" then return text end
  if HSQ.locale and HSQ.locale:sub(1, 2) ~= "en" then return text end
  -- colour codes, links and line breaks: leave such text exactly as written
  if text:find("|", 1, true) or text:find("\n", 1, true) then return text end
  local first, quoted = true, false
  return (text:gsub("(%S+)", function(word)
    -- words in double quotes are somebody's own words (a search, a list's name): kept as typed
    local _, marks = word:gsub("\"", "")
    local inside = quoted or marks > 0
    if marks % 2 == 1 then quoted = not quoted end
    local lead, letter, rest = word:match("^([%(%[]*)(%a)(.*)$")
    local out = word
    if not inside and letter and letter:match("%l") and (first or not SMALL_WORDS[word:lower()]) then
      out = lead .. letter:upper() .. rest
    end
    first = false
    return out
  end))
end

---------------------------------------------------------------------------
-- Painted plates and sketches
---------------------------------------------------------------------------
-- Texture path of a dungeon or raid plate, or nil: by map number, and for the
-- dungeons new in WoW: Forever (no map number without the Loot Data add-on) by name.
function Skin:PlacePlate(map, name)
  local media = HSQ.MediaData
  if not media or not self:Enabled() then return nil end
  local file = map and media.places and media.places[map]
  if not file and type(name) == "string" and media.placeNames and HSQ.Atlas and HSQ.Atlas.PlaceKey then
    file = media.placeNames[HSQ.Atlas.PlaceKey(name) or ""]
  end
  if file then return media.root .. file end
end

-- A wide hall banner (4:1, fills its whole texture): { path, natural, focus }, or nil.
local BANNER_FOCUS = { watchtower = 0.42 }
function Skin:HallBanner(key)
  local media = HSQ.MediaData
  local file = key and media and media.banners and media.banners[key]
  if file and self:Enabled() then
    return { path = media.root .. file, natural = 4, focus = BANNER_FOCUS[key] or 0.5 }
  end
end

-- Texture path of a 2:1 scene painting (event kinds, Loot Atlas lists), or nil.
function Skin:Scene(key)
  local media = HSQ.MediaData
  local file = key and media and media.scenes and media.scenes[key]
  if file and self:Enabled() then return media.root .. file end
end

-- An ink sketch for an empty page, or nil (themes with dark pages show none:
-- sepia ink on a clear ground vanishes there).
function Skin:Sketches() return not (self.theme and self.theme.sketches == false) end
function Skin:SketchPath(name)
  if not self:Sketches() then return nil end
  local media = HSQ.MediaData
  local file = media and media.sketches and media.sketches[name]
  if file and self:Enabled() then return media.root .. file end
end

-- The painted class figure for a class token (WARRIOR ...): a square texture
-- with a see-through background. Nil when the painted look is off, the class is
-- unknown or the art is missing.
function Skin:ClassFigure(token)
  local media = HSQ.MediaData
  local file = type(token) == "string" and media and media.classes and media.classes[token]
  if file and self:Enabled() then return media.root .. file end
end

-- The upright oval gold picture frame: its path and its width / height when
-- shown (the art is stored stretched into a square). The oval opening is about
-- the inner 80 percent of the frame. Nil when the painted look is off.
function Skin:PortraitFrame()
  local media = HSQ.MediaData
  if media and media.portraitFrame and self:Enabled() then
    return media.root .. media.portraitFrame, media.portraitFrameAspect or 0.78
  end
end

-- A painting is much larger than most places it hangs in: the game must use its
-- smaller copies there ("TRILINEAR", as the game does for its maps), or it flickers.
function Skin:Paint(tex, path) tex:SetTexture(path, nil, nil, "TRILINEAR") end

-- Fill a texture with a 2:1 plate, cropped to the texture's own shape. A thin strip
-- shows the middle, or the height where the painting has its subject.
local PLATE_FOCUS = { naxxramas = 0.36 }
function Skin:FitPlate(tex, path, w, h)
  self:Paint(tex, path)
  local aspect = (w and h and h > 0) and (w / h) or 2
  if aspect >= 2 then
    local part = 2 / aspect
    local focus = type(path) == "string" and PLATE_FOCUS[path:match("([^\\]+)$") or ""] or 0.5
    local v = math.max(0, math.min(1 - part, focus - part / 2))
    tex:SetTexCoord(0, 1, v, v + part)
  else
    local u = (1 - aspect / 2) / 2
    tex:SetTexCoord(u, 1 - u, 0, 1)
  end
end

-- An event banner: a dark strip with the place's painting on the left fading
-- into the leather, like the mockup's raid board header.
function Skin:EventBanner(parent, height)
  local b = CreateFrame("Frame", nil, parent)
  b:SetHeight(height or 72)
  self:Dialog(b, { corner = 16 })
  b.art = b:CreateTexture(nil, "BORDER", nil, 1)
  b.art:SetPoint("TOPLEFT", 6, -6); b.art:SetPoint("BOTTOMLEFT", 6, 6)
  b.art:SetWidth((height or 72) * 2.6)
  b.fade = b:CreateTexture(nil, "BORDER", nil, 2)
  b.fade:SetPoint("TOPRIGHT", b.art, "TOPRIGHT"); b.fade:SetPoint("BOTTOMRIGHT", b.art, "BOTTOMRIGHT")
  b.fade:SetWidth((height or 72) * 1.2)
  b.fade:SetColorTexture(1, 1, 1, 1)
  if b.fade.SetGradient and CreateColor then
    local r, g, bl = Skin:Role("leather")
    pcall(b.fade.SetGradient, b.fade, "HORIZONTAL", CreateColor(r, g, bl, 0), CreateColor(r, g, bl, 1))
  end
  b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  b.title:SetFont(Skin:TitleFont(), 22, "")
  b.title:SetTextColor(Skin:Role("bannerTitle"))
  b.title:SetPoint("TOPLEFT", b.art, "TOPRIGHT", 14, -6)
  b.sub = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.sub:SetTextColor(Skin:Role("chromeText"))
  b.sub:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -4)
  -- scene: a scene painting (Skin:Scene) for an event with no known place;
  -- place: the place's English name (the plates of the Forever dungeons go by name)
  function b:Set(map, title, sub, scene, place)
    local path = Skin:PlacePlate(map, place) or Skin:Scene(scene)
    if not path then self:Hide() return false end
    Skin:FitPlate(self.art, path, self.art:GetWidth(), (height or 72) - 12)
    self.title:SetText(title or "")
    self.sub:SetText(sub or "")
    self:Show()
    return true
  end
  b:Hide()
  return b
end

-- Inline color code for headings inside page text: dark ink on parchment in the
-- Hearthsquare look, the theme's gold otherwise.
function HSQ.Theme:PageHex(role)
  if Skin:Enabled() then
    local c = Skin.INK[role] or Skin.INK.heading
    return string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
  end
  return self:Hex(role == "gold" and "trim" or role)
end
