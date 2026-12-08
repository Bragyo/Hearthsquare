-- Theme: the neutral look for everyone, or (when the player switches on Guild
-- Theme) their own guild's tabard colors and crest. The crest is drawn with the
-- game's own tabard function, which Phase 0 confirmed draws correctly.
local _, HSQ = ...
local Theme = HSQ:NewModule("Theme")
local Palette, Settings = HSQ.Palette, HSQ.Settings

Theme.NEUTRAL_ICON = "Interface\\Icons\\INV_Misc_Rune_01" -- the hearthstone

Settings:Define({
  key = "guildTheme", category = "appearance", default = false,
  label = "Guild theme",
  help = "Off: Hearthsquare's neutral look. On: the whole addon uses your guild's tabard colors and crest (and so does your guild's town, once built).",
  onChange = function() Theme:Refresh() end,
})

local function rgb(color)
  if type(color) == "table" then
    if color.GetRGB then return { color:GetRGB() } end
    if color.r then return { color.r, color.g, color.b } end
  end
end

-- The guild's tabard, or nil (no guild, no tabard, or the game won't say).
function Theme:ReadTabard()
  if not (C_GuildInfo and C_GuildInfo.GetGuildTabardInfo) or not IsInGuild() then return nil end
  local ok, info = pcall(C_GuildInfo.GetGuildTabardInfo, "player")
  if not ok or type(info) ~= "table" then return nil end
  local bg, border, emblem = rgb(info.backgroundColor), rgb(info.borderColor), rgb(info.emblemColor)
  if not (bg and border and emblem) then return nil end
  return { info = info, bg = bg, border = border, emblem = emblem }
end

function Theme:UsingGuildTheme()
  return Settings:Get("guildTheme") and self.tabard ~= nil
end

-- The dark-surface colors of the current theme (Theme/Themes.lua): the neutral
-- look, and the base a guild tabard is mixed into.
function Theme:Base()
  local Themes = HSQ.Themes
  return Themes and Themes.Palette and Themes:Palette() or Palette.NEUTRAL
end

function Theme:Refresh()
  self.tabard = self:ReadTabard()
  if self:UsingGuildTheme() then
    self.palette = Palette.FromTabard(self.tabard.bg, self.tabard.border, self.tabard.emblem, self:Base())
  else
    self.palette = self:Base()
  end
  HSQ:Fire("THEME_CHANGED", self.palette)
end

function Theme:Get()
  return self.palette or self:Base()
end

-- Color helpers for widgets.
function Theme:Color(role)
  local c = self:Get()[role] or self:Base()[role] or Palette.NEUTRAL[role] or { 1, 1, 1 }
  return c[1], c[2], c[3]
end

function Theme:Hex(role)
  local r, g, b = self:Color(role)
  return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- Draw the crest into a set of textures: { bg, border, emblem, icon }.
-- Neutral (or no tabard): the Hearthsquare emblem icon.
function Theme:ApplyCrest(set)
  if self:UsingGuildTheme() and SetLargeGuildTabardTextures then
    local ok = pcall(SetLargeGuildTabardTextures, "player", set.emblem, set.bg, set.border, self.tabard.info)
    if ok then
      set.icon:Hide()
      set.bg:Show(); set.border:Show(); set.emblem:Show()
      return
    end
  end
  set.bg:Hide(); set.border:Hide(); set.emblem:Hide()
  set.icon:SetTexture(self.NEUTRAL_ICON)
  set.icon:Show()
end

-- Make a crest that is always centered on `anchor` (any frame or texture):
-- every layer is a square of `size` pinned to the anchor's center, so the
-- emblem sits dead-center in rings, banners, seals and cards alike.
-- size: a number, or nil to fit the anchor's smaller side. round: clip to a circle.
function Theme:NewCrest(parent, anchor, size, layer, round)
  local set = {}
  local fit = size or math.min(anchor:GetWidth() or 0, anchor:GetHeight() or 0)
  if not fit or fit <= 0 then fit = 58 end
  local function tex(sub)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub)
    t:ClearAllPoints()
    t:SetPoint("CENTER", anchor, "CENTER", 0, 0)
    t:SetSize(fit, fit)
    return t
  end
  set.bg, set.border, set.emblem, set.icon = tex(1), tex(2), tex(3), tex(4)
  set.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) -- trim the icon's own edge so it centers cleanly
  if round then
    local mask = parent:CreateMaskTexture()
    mask:SetPoint("CENTER", anchor, "CENTER", 0, 0)
    mask:SetSize(fit, fit)
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    for _, t in pairs(set) do t:AddMaskTexture(mask) end
  end
  function set:SetSize(n)
    for _, t in pairs(self) do if type(t) == "table" and t.SetSize then t:SetSize(n, n) end end
  end
  return set
end

function Theme:OnEnable()
  self:Refresh()
  HSQ:OnWoW("PLAYER_GUILD_UPDATE", function() Theme:Refresh() end)
  -- the tabard can arrive a little after login
  HSQ:On("ROSTER_UPDATED", function(first) if first then Theme:Refresh() end end)
end
