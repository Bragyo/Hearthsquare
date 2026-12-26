-- Themes: the whole look of the addon as one table per theme. Every theme has the
-- same layout, the same piece shapes and the same spacing; only the material
-- (art), the colors and the fonts change. Skin reads the current theme for every
-- piece path, font and ink; pages read painted colors with Skin:Role(name).
-- The theme is read once, when saved data is ready, and applies after /reload
-- (like the "Hearthsquare look" switch).
--
-- A theme = {
--   key, label        "modern", "Modern" (label goes through L when shown)
--   art               nil: the pieces in Media/UI. A key: the pieces in
--                     HSQ.MediaData.themes[key].pieces (same fields as MediaData.pieces,
--                     files under Media/Themes/<key>/), written by tools/build-media.js
--   page              average color of the page surface (parchment), for contrast checks
--   dark              average color of the dark surface (window, menu, pop-ups)
--   window, card      flat colors of the window and of a card, for themes without art
--   ink               text colors on the page: text, heading, accent, muted, gold
--   darkInk           text colors on the dark surface: the same five plus trim and primary
--   titleFont, bodyFont   font files
--   ornaments         true: rule ends, flourishes and brackets show (false: the ornament
--                     pieces are not needed)
--   sketches          true: empty pages show an ink sketch (false: no sketch, for dark pages)
--   roles             colors pages paint by hand (Themes.ROLES), each { r, g, b, a }
--   plateInk          text color on each button plate: crimson, stone, quiet, gold
--   plateColor        average color of each button plate (for the contrast check)
--   plateDisabled     optional: text color on each plate while the button is disabled.
--                     Missing ones are derived when the theme is added (Themes:DisabledInk)
-- }
-- The crest (title bar, store logo) is shared by every theme: it is not a theme piece.
local _, HSQ = ...
local Themes = HSQ:NewModule("Themes")
local Settings, Palette = HSQ.Settings, HSQ.Palette

local DEFAULT = "hearthsquare"
local themes, order = {}, {}
local current -- the theme this session uses, fixed once saved data is ready

-- Painted colors, by what they are for. Pages call Skin:Role(name[, alpha]).
Themes.ROLES = {
  -- on the page (parchment)
  "zebra",       -- the light stripe on every second row of a list
  "rowHover",    -- a row under the mouse
  "rowChosen",   -- the picked row
  "wash",        -- a soft colored wash behind a block, a marked cell or a hovered tile
  "band",        -- the band behind a table's column headings
  "rule",        -- the thin line under a band, a chart's base line, a quiet divider
  "goldLine",    -- the gold rule line (Skin:Rule) and gold frames on the page
  "edge",        -- the thin dark frame round the page, a picture or a plate
  "track",       -- the empty part of a meter, a picture still loading
  "fill",        -- the filled part of a meter or a bar of a chart
  "good",        -- a full meter, a done or ready mark
  "bad",         -- a warning mark, a missing or late thing
  "pageShade",   -- the soft dark edge round the page
  "scrollTrack", -- the scroll bar's track
  "thumb",       -- the scroll bar's thumb
  "focus",       -- tint of an edit box while typing in it
  "paper",       -- a flat pale panel a page paints by hand (the help bubble's pointer); text on it uses the page inks
  "tickBox",     -- the face of a tick box drawn on the page (the rights grid); the tick is a painted icon on it
  -- on the dark surface (window, menu, pop-ups)
  "highlight",   -- a row or button under the mouse on a dark list
  "mark",        -- the strong gold mark beside my own row
  "buttonHover", -- the light over a button under the mouse
  "disabled",    -- tint of a button that cannot be pressed
  "chromeLine",  -- the gold line under the title bar and over the status bar
  "shade",       -- a dark band over a picture (captions), a dark well
  "dim",         -- the dark layer over the window while a pop-up waits
  "leather",     -- the window's own color, for fades into it
  "void",        -- the dark behind a 3D view or a map
  "panel",       -- the dark backdrop of a pop-up, a strip or a panel on the window
  "trimLine",    -- a thin gold frame or edge line on the dark surface (hover card, thumbnails)
  "chromeGold",  -- warm gold labels on the window (nav labels, steps done, a banner's name)
  -- fixed text colors on the dark surface
  "titleText",   -- the window title
  "bannerTitle", -- the title on a banner
  "chromeText",  -- light text on the window (subtitle, captions)
  "chromeMuted", -- quieter light text on the window (status bar)
}
Themes.INKS = { "text", "heading", "accent", "muted", "gold" }
Themes.DARK_INKS = { "text", "heading", "accent", "muted", "gold", "trim", "primary" }
Themes.COLORS = { "page", "dark", "window", "card" }
Themes.PLATES = { "crimson", "stone", "quiet", "gold" }

local function isColor(c, n)
  if type(c) ~= "table" then return false end
  for i = 1, n or 3 do if type(c[i]) ~= "number" then return false end end
  return true
end

-- Why a theme table is not complete, or nil when it is.
function Themes:Problem(def)
  if type(def) ~= "table" then return "not a table" end
  if type(def.key) ~= "string" or def.key == "" then return "key" end
  if type(def.label) ~= "string" then return "label" end
  if def.art ~= nil and type(def.art) ~= "string" then return "art" end
  for _, k in ipairs(self.COLORS) do if not isColor(def[k]) then return k end end
  if type(def.ink) ~= "table" or type(def.darkInk) ~= "table" or type(def.roles) ~= "table" then return "ink" end
  for _, k in ipairs(self.INKS) do if not isColor(def.ink[k]) then return "ink." .. k end end
  for _, k in ipairs(self.DARK_INKS) do if not isColor(def.darkInk[k]) then return "darkInk." .. k end end
  for _, k in ipairs(self.ROLES) do if not isColor(def.roles[k], 4) then return "roles." .. k end end
  if type(def.plateInk) ~= "table" or type(def.plateColor) ~= "table" then return "plateInk" end
  for _, k in ipairs(self.PLATES) do
    if not isColor(def.plateInk[k]) then return "plateInk." .. k end
    if not isColor(def.plateColor[k]) then return "plateColor." .. k end
  end
  if type(def.titleFont) ~= "string" or type(def.bodyFont) ~= "string" then return "font" end
  if type(def.ornaments) ~= "boolean" then return "ornaments" end
  if type(def.sketches) ~= "boolean" then return "sketches" end
  if def.plateDisabled ~= nil then
    if type(def.plateDisabled) ~= "table" then return "plateDisabled" end
    for k, c in pairs(def.plateDisabled) do if not isColor(c) then return "plateDisabled." .. tostring(k) end end
  end
end

-- How a plate looks while its button is disabled: the plate dimmed by the theme's
-- "disabled" tint.
function Themes:DisabledPlate(def, look)
  local p, d = def.plateColor[look], def.roles.disabled
  return { p[1] * d[1], p[2] * d[2], p[3] * d[3] }
end

-- Text on a disabled plate: the plate's ink faded toward the dimmed plate, then moved
-- away from it (darker for a dark ink, lighter for a light one) until it reads (3.5).
function Themes:DisabledInk(def, look)
  local plate = self:DisabledPlate(def, look)
  local ink = def.plateInk[look]
  local c = Palette.Mix(ink, plate, 0.35)
  if Palette.Contrast(c, plate) >= 3.5 then return c end
  local dark = Palette.Luminance(ink) < Palette.Luminance(plate)
  -- its own side first; a plate dimmed to a middle tone may only read the other way
  for _, target in ipairs(dark and { { 0, 0, 0 }, { 1, 1, 1 } } or { { 1, 1, 1 }, { 0, 0, 0 } }) do
    for step = 1, 20 do
      local tried = Palette.Mix(c, target, step * 0.05)
      if Palette.Contrast(tried, plate) >= 3.5 then return tried end
    end
  end
  return Palette.TextOn(plate)
end

-- Add a theme (or replace one with the same key). False when it is incomplete.
function Themes:Register(def)
  if self:Problem(def) then return false end
  def.plateDisabled = def.plateDisabled or {}
  for _, look in ipairs(self.PLATES) do
    if not def.plateDisabled[look] then def.plateDisabled[look] = self:DisabledInk(def, look) end
  end
  -- (a hidden theme is not a choice: the new look's, Theme/NewLook.lua)
  if not themes[def.key] and not def.hidden then order[#order + 1] = def.key end
  themes[def.key] = def
  local setting = Settings:Def("theme")
  if setting then
    local choices = {}
    for _, key in ipairs(order) do choices[#choices + 1] = { value = key, label = themes[key].label } end
    setting.choices = choices
  end
  return true
end

function Themes:Get(key) return themes[key] end

-- Every theme in the order it was added (the dropdown's order).
function Themes:List()
  local out = {}
  for _, key in ipairs(order) do out[#out + 1] = themes[key] end
  return out
end

-- The theme this session uses: the saved choice, or Hearthsquare when the saved
-- key is unknown. Read once, when saved data is ready; before that, Hearthsquare.
function Themes:Current()
  if current then return current end
  if HSQ.DB and HSQ.DB.root then
    local look = HSQ.NewLook
    current = look and look:On() and themes[look.THEME] or themes[Settings:Get("theme")] or themes[DEFAULT]
    return current
  end
  return themes[DEFAULT]
end

-- Switch the theme now (tests, and the sandbox's theme check). Players switch
-- with the setting and a reload.
function Themes:Use(key)
  current = themes[key] or themes[DEFAULT]
  if HSQ.Skin and HSQ.Skin.ApplyTheme then HSQ.Skin:ApplyTheme(current) end
  if HSQ.Theme and HSQ.Theme.Refresh and HSQ.Theme.palette then HSQ.Theme:Refresh() end
  return current
end

-- A theme's own table for a piece (nil: it uses the shared piece in Media/UI).
function Themes:OwnPiece(theme, name)
  local media = HSQ.MediaData
  local set = theme and theme.art and media and media.themes and media.themes[theme.art]
  return set and set.pieces and set.pieces[name] or nil
end

-- Pieces every theme shares, never a theme's own.
Themes.SHARED = { crest = true }

-- Does a theme with art need its own copy of this piece? Not the shared ones, and
-- not the ornaments when the theme shows none.
function Themes:NeedsPiece(theme, name)
  if self.SHARED[name] then return false end
  if theme.ornaments == false and name:sub(1, 9) == "ornament-" then return false end
  return true
end

-- The pieces a theme with art still lacks (empty for a theme without art).
function Themes:MissingPieces(theme)
  local out = {}
  if not (theme and theme.art) then return out end
  local media = HSQ.MediaData
  for name in pairs(media and media.pieces or {}) do
    if self:NeedsPiece(theme, name) and not self:OwnPiece(theme, name) then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

-- The dark-surface colors as a palette (the guild theme mixes its tabard into this).
function Themes:Palette(theme)
  theme = theme or self:Current()
  local d = theme.darkInk
  return { name = "neutral", panel = theme.dark, primary = d.primary, trim = d.trim, accent = d.accent,
    heading = d.heading, text = d.text, muted = d.muted, gold = d.gold }
end

---------------------------------------------------------------------------
-- Hearthsquare: dark tooled leather, gold trim, parchment pages
---------------------------------------------------------------------------
local N = Palette.NEUTRAL
Themes:Register({
  key = "hearthsquare",
  label = "Hearthsquare",
  art = nil,
  page = { 0.93, 0.85, 0.66 },
  dark = N.panel,
  window = { 0.13, 0.08, 0.05 },
  card = { 0.96, 0.91, 0.78 },
  ink = {
    text = { 0.20, 0.13, 0.07 },
    heading = { 0.36, 0.11, 0.05 },
    accent = { 0.48, 0.16, 0.06 },
    muted = { 0.43, 0.33, 0.22 },
    gold = { 0.62, 0.45, 0.12 },
  },
  darkInk = { text = N.text, heading = N.heading, accent = N.accent, muted = N.muted, gold = N.trim,
    trim = N.trim, primary = N.primary },
  titleFont = "Fonts\\MORPHEUS.TTF",
  bodyFont = "Fonts\\FRIZQT__.TTF",
  ornaments = true,
  sketches = true,
  roles = {
    zebra = { 0.45, 0.30, 0.12, 0.07 },
    rowHover = { 0.80, 0.55, 0.15, 0.12 },
    rowChosen = { 0.80, 0.55, 0.15, 0.24 },
    wash = { 0.80, 0.55, 0.15, 0.14 },
    band = { 0.80, 0.66, 0.42, 0.45 },
    rule = { 0.55, 0.38, 0.14, 0.70 },
    goldLine = { 0.62, 0.45, 0.12, 0.85 },
    edge = { 0.12, 0.07, 0.03, 0.90 },
    track = { 0.45, 0.30, 0.12, 0.20 },
    fill = { 0.80, 0.55, 0.15, 0.85 },
    good = { 0.42, 0.56, 0.20, 0.85 },
    bad = { 0.85, 0.35, 0.15, 1 },
    pageShade = { 0.30, 0.18, 0.06, 0.35 },
    scrollTrack = { 0.20, 0.12, 0.05, 0.50 },
    thumb = { 0.86, 0.66, 0.26, 0.95 },
    focus = { 1, 0.96, 0.85, 1 },
    paper = { 0.93, 0.86, 0.68, 1 },
    tickBox = { 0.96, 0.91, 0.78, 1 },
    highlight = { 1, 0.82, 0, 0.12 },
    mark = { 1, 0.82, 0, 0.95 },
    buttonHover = { 1, 0.85, 0.45, 0.16 },
    disabled = { 0.55, 0.55, 0.55, 1 },
    chromeLine = { 1, 0.78, 0.30, 0.65 },
    shade = { 0, 0, 0, 0.35 },
    dim = { 0.02, 0.01, 0, 0.45 },
    leather = { 0.13, 0.08, 0.05, 1 },
    void = { 0.05, 0.05, 0.04, 1 },
    panel = { 0.06, 0.05, 0.04, 0.92 },
    trimLine = { 0.80, 0.62, 0.25, 0.90 },
    chromeGold = { 0.98, 0.84, 0.52, 1 },
    titleText = { 1, 0.82, 0.35, 1 },
    bannerTitle = { 1, 0.85, 0.45, 1 },
    chromeText = { 0.92, 0.84, 0.66, 1 },
    chromeMuted = { 0.90, 0.84, 0.70, 1 },
  },
  -- text on each button plate: light on the red and stone plates, the accent ink on the pale and gold ones
  plateInk = {
    crimson = { 1, 1, 1 },
    stone = { 1, 1, 1 },
    quiet = { 0.48, 0.16, 0.06 },
    gold = { 0.48, 0.16, 0.06 },
  },
  plateColor = {
    crimson = { 0.45, 0.10, 0.08 },
    stone = { 0.45, 0.10, 0.08 }, -- drawn with the red plate
    quiet = { 0.88, 0.80, 0.62 },
    gold = { 0.86, 0.66, 0.22 },
  },
  -- the game's grey on the dimmed red plate, as before themes; the pale and gold
  -- plates are derived (the muted ink did not read on them once dimmed)
  plateDisabled = {
    crimson = { 0.5, 0.5, 0.5 },
    stone = { 0.5, 0.5, 0.5 },
  },
})

---------------------------------------------------------------------------
-- The setting, with a small preview card in the picked theme
---------------------------------------------------------------------------
local PREVIEW_H = 92

-- A card that shows a theme before the reload: its page color, a title and a line
-- of text in its inks and fonts, and one button plate. Built from the theme table.
local function previewCard(parent)
  local L = HSQ.L
  local f = CreateFrame("Frame", nil, parent)
  f.height = PREVIEW_H
  f:SetHeight(PREVIEW_H - 8)
  f.edge = f:CreateTexture(nil, "BACKGROUND", nil, 0)
  f.edge:SetAllPoints()
  f.page = f:CreateTexture(nil, "BACKGROUND", nil, 1)
  f.page:SetPoint("TOPLEFT", 1, -1); f.page:SetPoint("BOTTOMRIGHT", -1, 1)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.title:SetPoint("TOPLEFT", 12, -10)
  f.title:SetText(L["Guild news"])
  f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.body:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6)
  f.body:SetText(L["Text on a page looks like this."])
  f.plate = f:CreateTexture(nil, "ARTWORK")
  f.plate:SetSize(96, 22)
  f.plate:SetPoint("BOTTOMRIGHT", -10, 10)
  f.button = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.button:SetPoint("CENTER", f.plate, "CENTER", 0, 0)
  f.button:SetText(L["Button"])
  f.note = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.note:SetPoint("BOTTOMLEFT", 12, 12)
  f.note:SetText(L["Applies after a reload."])
  function f:Refresh()
    local theme = Themes:Get(Settings:Get("theme")) or Themes:Get(DEFAULT)
    self.shown = theme.key
    local e = theme.roles.edge
    self.edge:SetColorTexture(e[1], e[2], e[3], e[4])
    self.page:SetColorTexture(theme.page[1], theme.page[2], theme.page[3], 1)
    self.title:SetFont(theme.titleFont, 17, "")
    self.title:SetTextColor(theme.ink.heading[1], theme.ink.heading[2], theme.ink.heading[3])
    self.title:SetShadowOffset(0, 0)
    self.body:SetFont(theme.bodyFont, 12, "")
    self.body:SetTextColor(theme.ink.text[1], theme.ink.text[2], theme.ink.text[3])
    self.body:SetShadowOffset(0, 0)
    self.note:SetFont(theme.bodyFont, 11, "")
    self.note:SetTextColor(theme.ink.muted[1], theme.ink.muted[2], theme.ink.muted[3])
    self.note:SetShadowOffset(0, 0)
    local piece = Themes:OwnPiece(theme, "plate-crimson") or (HSQ.MediaData and HSQ.MediaData.pieces["plate-crimson"])
    if piece then
      self.plate:SetTexture(HSQ.MediaData.root .. piece.file)
      self.plate:SetTexCoord(0, 1, 0, 1)
    else
      local c = theme.roles.fill
      self.plate:SetColorTexture(c[1], c[2], c[3], 1)
    end
    self.button:SetFont(theme.bodyFont, 12, "")
    local ink = theme.plateInk.crimson
    self.button:SetTextColor(ink[1], ink[2], ink[3])
  end
  return f
end
Themes.PreviewCard = previewCard

Settings:Define({
  key = "theme", category = "appearance", scope = "account", type = "choice", default = DEFAULT,
  label = "Theme",
  help = "The look of the whole addon: its materials, colors and fonts. Applies after a reload.",
  choices = { { value = DEFAULT, label = "Hearthsquare" } },
  below = previewCard,
  visible = function() return not (HSQ.NewLook and HSQ.NewLook:On()) end, -- the color themes belong to Classic
  onChange = function() HSQ:Print(HSQ.L["Type /reload to apply the new look."]) end,
})
-- the choices follow the registered themes
Themes:Register(themes[DEFAULT])

-- Apply the saved theme as soon as saved data is ready (before any page is built).
function Themes:OnInitialize()
  current = nil
  if HSQ.Skin and HSQ.Skin.ApplyTheme then HSQ.Skin:ApplyTheme(self:Current()) end
end
