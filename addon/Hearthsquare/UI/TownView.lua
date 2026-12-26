-- Town view: the guild's town drawn from the game's own map art, its real
-- buildings as clickable sections, the spotlight, the crest intro, trophies,
-- holiday touches and the Base Builder.
local _, HSQ = ...
local TownView = HSQ:NewModule("TownView")
local W, L, Theme, Util, Settings = HSQ.Widgets, HSQ.L, HSQ.Theme, HSQ.Util, HSQ.Settings
local Towns, Town, Decor = HSQ.Towns, HSQ.Town, HSQ.Decor

local MAP_W, MAP_H, TILE = 1002, 668, 256
TownView.spots = {} -- where each building's sign stands now: { x, y } on the canvas, y down

-- Map position (0-1) -> canvas position, given the current view. On a painted
-- plate the position is across the plate; on the game's map, across the zone map.
local function project(view, x, y)
  if view.kind == "plate" then return view.px + x * view.pw, -(view.py + y * view.ph) end
  return (x * MAP_W) * view.scale + view.ox, -((y * MAP_H) * view.scale + view.oy)
end

-- Canvas position -> map position (for placing decorations).
local function unproject(view, px, py)
  if view.kind == "plate" then return (px - view.px) / view.pw, (-py - view.py) / view.ph end
  return (px - view.ox) / view.scale / MAP_W, (-py - view.oy) / view.scale / MAP_H
end

function TownView:Build(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetAllPoints()
  if f.SetClipsChildren then f:SetClipsChildren(true) end
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  f.bg:SetColorTexture(HSQ.Skin:Role("void"))
  if HSQ.Skin then HSQ.Skin:MarkDark(f) end -- map art and its labels: keep light text
  f.map = CreateFrame("Frame", nil, f)
  f.map:SetSize(MAP_W, MAP_H)
  f.tiles = {}
  for i = 1, 12 do
    local t = f.map:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.tiles[i] = t
  end
  f.plateTex = f:CreateTexture(nil, "BACKGROUND", nil, 1)
  f.plateTex:Hide()
  f.dim = f:CreateTexture(nil, "BACKGROUND", nil, 2)
  f.dim:SetAllPoints()
  f.dim:SetColorTexture(HSQ.Skin:Role("shade", 0.18))
  f.layer = CreateFrame("Frame", nil, f)
  f.layer:SetAllPoints()
  f.hotspots, f.decor, f.extras = {}, {}, {}

  -- town name plate (in a small leather box over a painted plate)
  f.nameBox = CreateFrame("Frame", nil, f)
  f.nameBox:SetFrameLevel(f:GetFrameLevel() + 15)
  f.nameBox:Hide()
  if HSQ.Skin and HSQ.Skin:Enabled() then HSQ.Skin:Dialog(f.nameBox, { corner = 14 }) end
  f.boxName = W.Text(f.nameBox, "", "GameFontNormalLarge")
  f.boxName:SetPoint("TOPLEFT", 14, -9)
  f.boxMood = W.Text(f.nameBox, "", "GameFontHighlightSmall")
  f.boxMood:SetPoint("TOPLEFT", f.boxName, "BOTTOMLEFT", 0, -2)
  f.plate = W.Text(f, "", "GameFontNormalLarge")
  f.plate:SetPoint("BOTTOMLEFT", 12, 34)
  f.mood = W.Text(f, "", "GameFontHighlightSmall")
  f.mood:SetPoint("TOPLEFT", f.plate, "BOTTOMLEFT", 0, -2)

  -- signpost: a small "More places" dropdown for sections this town has no building for
  f.signpost = W.Dropdown(f, 250, { { value = "", label = "More places" } }, function(v)
    if v ~= "" and not TownView.building then HSQ.MainWindow:Open(v) end
    f.signpost:SetValue("")
  end)
  f.signpost:SetFrameLevel(f:GetFrameLevel() + 15)
  f.signpost:Hide()
  W.AttachHelp(f.signpost, L["Signpost"], L["Sections this town has no building for."])
  HSQ.Help:Anchor("town.more", f.signpost)
  f.signpost.buttons = {}

  -- builder controls (Base Builder right)
  f.buildBtn = W.Button(f, L["Base Builder"], 120, function() TownView:ToggleBuilder() end)
  f.buildBtn:SetPoint("BOTTOMRIGHT", -10, 8)
  f.buildBtn:SetFrameLevel(f:GetFrameLevel() + 20)
  -- the way back to the Hub, in the corner where the Hub has its "Town" button
  f.listBtn = W.Button(f, L["Hub"], 100, function() Settings:Set("homeView", "hub") end, "stone")
  f.listBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -2)
  f.listBtn:SetFrameLevel(f:GetFrameLevel() + 20)
  W.AttachHelp(f.listBtn, L["Hub"], L["Switch to the Hub: your cards with what is going on in the guild."])
  if HSQ.MainWindow.hall and HSQ.HubWall then
    -- the new look: the same row of buttons as over the cards, and the town under it on the wood
    local bar = HSQ.HubWall:Bar(parent, true)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", 0, -HSQ.HubWall.BAR_H); f:SetPoint("BOTTOMRIGHT", 0, 0)
    f.bg:Hide()
    f.listBtn:Hide()
    f.bar, f.listBtn = bar, bar.hub
    f:HookScript("OnShow", function() bar:Show() end)
    f:HookScript("OnHide", function() bar:Hide() end)
  end
  HSQ.Help:Anchor("town.hub", f.listBtn)

  -- clicks on the town while building place the selected decoration
  f.layer:EnableMouse(false)
  f.layer:SetScript("OnMouseUp", function(_, button)
    if not TownView.building or button ~= "LeftButton" then return end
    local x, y = GetCursorPosition()
    local s = f.layer:GetEffectiveScale()
    local left, top = f.layer:GetLeft(), f.layer:GetTop()
    if not left then return end
    local mx, my = unproject(TownView.view, x / s - left, y / s - top)
    TownView:PlaceDecor(Util.Round(mx, 3), Util.Round(my, 3))
  end)

  self.frame = f
  f:SetScript("OnSizeChanged", function() TownView:Refresh() end)
  HSQ:On("LEDGER_CHANGED", function() if f:IsVisible() then TownView:Refresh() end end)
  HSQ:On("THEME_CHANGED", function() if f:IsVisible() then TownView:Refresh() end end)
  -- the flags follow who is online, news being read, groups and reserve sheets
  -- (only the flags are redrawn, at most every two seconds)
  local flagsSoon = Util.Throttle(function() if f:IsVisible() then TownView:RefreshFlags() end end, 2)
  for _, ev in ipairs({ "ROSTER_UPDATED", "NEWS_READ", "FINDER_CHANGED", "RESERVES_CHANGED", "PROFESSIONS_UPDATED", "SETTING_CHANGED",
    "LEGENDS_NEWS", "GAMES_CHANGED", "ATLAS_NAMES" }) do
    HSQ:On(ev, flagsSoon)
  end
  return f
end

local function hotspot(f, i)
  local h = f.hotspots[i]
  if h then return h end
  h = CreateFrame("Button", nil, f.layer)
  h:SetSize(150, 46)
  if i == 1 then HSQ.Help:Anchor("town.flag", h) end
  h.glow = h:CreateTexture(nil, "BACKGROUND")
  h.glow:SetSize(44, 44)
  h.glow:SetPoint("TOP", 0, 6)
  h.glow:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  h.glow:SetBlendMode("ADD")
  h.glow:Hide()
  h.ring = CreateFrame("Frame", nil, h)
  h.ring:SetSize(30, 30)
  h.ring:SetPoint("TOP")
  h.icon = h.ring:CreateTexture(nil, "ARTWORK")
  h.icon:SetPoint("CENTER")
  h.icon:SetSize(26, 26)
  h.banner = h.ring:CreateTexture(nil, "BORDER")
  h.banner:SetPoint("CENTER", 0, -2)
  h.banner:SetSize(34, 44)
  h.crest = Theme:NewCrest(h.ring, h.ring, 22, "ARTWORK", true)
  h.name = W.Text(h, "", "GameFontNormalSmall", "CENTER")
  h.name:SetPoint("TOP", h.ring, "BOTTOM", 0, -1)
  h.func = W.Text(h, "", "GameFontHighlightSmall", "CENTER")
  h.func:SetPoint("TOP", h.name, "BOTTOM", 0, -1)
  h.func:SetTextColor(0.85, 0.85, 0.8) -- fixed color: light text on the dark town banner
  -- painted-plate look: gold section icon in a gold-framed square, name on a parchment plaque
  if HSQ.Skin and HSQ.Skin:Enabled() then
    HSQ.Skin:EnsureFonts()
    h.marker = CreateFrame("Frame", nil, h)
    h.marker:SetSize(30, 30)
    h.marker:SetPoint("TOP")
    h.marker.bg = h.marker:CreateTexture(nil, "BACKGROUND")
    h.marker.bg:SetAllPoints(); h.marker.bg:SetTexture(HSQ.Skin:Path("squarebutton"))
    h.marker.icon = h.marker:CreateTexture(nil, "ARTWORK")
    h.marker.icon:SetSize(18, 18); h.marker.icon:SetPoint("CENTER")
    h.plaque = CreateFrame("Frame", nil, h)
    h.plaque:SetHeight(18)
    h.plaque:SetPoint("TOP", h.marker, "BOTTOM", 0, 1)
    h.plaque.plate = HSQ.Skin:Plate(h.plaque, "plate-quiet", "BACKGROUND")
    h.plaque.text = h.plaque:CreateFontString(nil, "OVERLAY", "HSQInkAccentSmall")
    h.plaque.text:SetPoint("CENTER", 0, 0)
    h.marker:Hide(); h.plaque:Hide()
  end
  -- a small flag over the building when it has something for me (see Town:Flags)
  h.flag = CreateFrame("Frame", nil, h)
  h.flag:SetHeight(17)
  h.flag:SetPoint("BOTTOM", h, "TOP", 0, 1)
  if HSQ.Skin and HSQ.Skin:Enabled() then
    h.flag.plate = HSQ.Skin:Plate(h.flag, "plate-crimson", "BACKGROUND")
  else
    h.flag.bg = h.flag:CreateTexture(nil, "BACKGROUND")
    h.flag.bg:SetAllPoints()
    h.flag.bg:SetColorTexture(0.42, 0.07, 0.07, 0.92) -- fixed color: red flag when the painted plates are off
  end
  h.flag.text = h.flag:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  h.flag.text:SetPoint("CENTER", 0, 0)
  h.flag:Hide()
  -- an urgent flag (a raid within the hour) breathes
  local okPulse, pulse = pcall(h.flag.CreateAnimationGroup, h.flag)
  if okPulse and type(pulse) == "table" and pulse.CreateAnimation then
    local okAnim, anim = pcall(pulse.CreateAnimation, pulse, "Alpha")
    if okAnim and type(anim) == "table" then
      pcall(function()
        anim:SetFromAlpha(1); anim:SetToAlpha(0.45); anim:SetDuration(0.7)
        pulse:SetLooping("BOUNCE")
      end)
      h.flag.pulse = pulse
    end
  end
  h:SetScript("OnEnter", function(self)
    self.glow:Show()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.label, 1, 0.82, 0)
    GameTooltip:AddLine(self.funcText, 1, 1, 1, true)
    local flag = self.flagNow
    if flag then GameTooltip:AddLine(flag.text .. (flag.tip and (": " .. flag.tip) or ""), 1, 0.55, 0.35, true) end
    if self.place then GameTooltip:AddLine(self.place, 0.7, 0.7, 0.7, true) end
    if self.pavilion then GameTooltip:AddLine(L["A guild pavilion (this town has no building for it)."], 0.7, 0.7, 0.7, true) end
    GameTooltip:Show()
  end)
  h:SetScript("OnLeave", function(self) self.glow:Hide(); GameTooltip:Hide() end)
  h:SetScript("OnClick", function(self) if not TownView.building then HSQ.MainWindow:Open(self.section) end end)
  f.hotspots[i] = h
  return h
end

-- Lay out every section the player can open: on its building, or a pavilion.
function TownView:Refresh()
  local f = self.frame
  if not f then return end
  local town = Town:Current()
  self.town = town
  local w, h = f:GetWidth(), f:GetHeight()
  if not w or w <= 0 then return end
  local lite = Town:LiteMode()
  local plateFile, plateBottom = Towns.PlateTexture(town.key)
  local plateSpots = Towns.PLATES and Towns.PLATES[town.key]
  local painted = plateFile and plateSpots and not lite
  self.painted = painted and true or false
  self.layoutKey = painted and (town.key .. "@plate") or town.key
  local view
  if painted then
    -- the whole plate, as large as fits, centered (3:2)
    local pw = math.min(w, h * 1.5)
    view = { kind = "plate", pw = pw, ph = pw / 1.5 }
    view.px, view.py = (w - pw) / 2, (h - view.ph) / 2
    f.plateTex:ClearAllPoints()
    f.plateTex:SetPoint("TOPLEFT", f, "TOPLEFT", view.px, -view.py)
    f.plateTex:SetSize(view.pw, view.ph)
    HSQ.Skin:Paint(f.plateTex, plateFile)
    f.plateTex:SetTexCoord(0, 1, 0, plateBottom)
    f.plateTex:Show()
    f.dim:Hide()
    local sq = plateSpots.square or { 0.5, 0.5 }
    self.center = { x = sq[1], y = sq[2] }
  else
    f.plateTex:Hide()
    f.dim:Show()
    -- view: fit the town's area into the canvas, centered on the square
    local scale = math.max(0.5, w / (2 * town.r * MAP_W))
    view = { scale = scale }
    view.ox = w / 2 - town.cx * MAP_W * scale
    view.oy = h / 2 - town.cy * MAP_H * scale
    self.center = { x = town.cx, y = town.cy }
  end
  self.view = view
  -- map tiles (the game's own art)
  local tiles
  if not lite and not painted and C_Map and C_Map.GetMapArtLayerTextures then
    local ok, t = pcall(C_Map.GetMapArtLayerTextures, town.map, 1)
    if ok and type(t) == "table" then tiles = t end
  end
  local scale = view.scale or 1
  f.map:ClearAllPoints()
  if painted then
    f.map:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  else
    f.map:SetPoint("TOPLEFT", f, "TOPLEFT", view.ox, -view.oy)
    f.map:SetSize(MAP_W * scale, MAP_H * scale)
  end
  for i, tex in ipairs(f.tiles) do
    local id = tiles and tiles[i]
    if id then
      local col, row = (i - 1) % 4, math.floor((i - 1) / 4)
      tex:ClearAllPoints()
      tex:SetPoint("TOPLEFT", f.map, "TOPLEFT", col * TILE * scale, -row * TILE * scale)
      tex:SetSize(TILE * scale, TILE * scale)
      tex:SetTexture(id)
      tex:Show()
    else
      tex:Hide()
    end
  end
  f.plate:SetText(town.name)
  f.mood:SetText(town.mood or "")
  if painted then
    f.plate:Hide(); f.mood:Hide()
    f.boxName:SetText(town.name)
    f.boxMood:SetText(town.mood or "")
    f.nameBox:ClearAllPoints(); f.nameBox:SetPoint("BOTTOMLEFT", 10, 10)
    f.nameBox:SetSize(math.max(180, (f.boxName:GetStringWidth() or 120) + 32, (f.boxMood:GetStringWidth() or 120) + 32), 50)
    f.nameBox:Show()
  else
    f.nameBox:Hide()
    f.plate:Show(); f.mood:Show()
    f.plate:ClearAllPoints(); f.plate:SetPoint("BOTTOMLEFT", 12, 34)
  end

  -- sections the player may open, each on its landmark or a pavilion ring
  local placed = {}
  for _, lm in ipairs(town.landmarks) do
    if painted then
      local spot = plateSpots[lm.s]
      if spot then placed[lm.s] = { s = lm.s, name = lm.name, x = spot[1], y = spot[2] } end
    else
      placed[lm.s] = lm
    end
  end
  local signs = {}
  local sections = {}
  for _, s in ipairs(HSQ.MainWindow:VisibleSections()) do
    if Towns.SECTION_FUNCTION[s.id] and s.id ~= "settings" then sections[#sections + 1] = s end
  end
  local guild = Theme:UsingGuildTheme()
  local pav, idx = 0, 0
  local missing = 0
  for _, s in ipairs(sections) do if not placed[s.id] then missing = missing + 1 end end
  for _, s in ipairs(sections) do
    local lm = placed[s.id]
    if painted and not lm then signs[#signs + 1] = s end
  end
  local flags = Town:Flags()
  self.signs = painted and signs or {}
  -- one hotspot per section the player may open (on a painted plate, only those with a building)
  local function place(s, lm)
    idx = idx + 1
    local hs = hotspot(f, idx)
    local px, py
    if lm then
      px, py = project(view, lm.x, lm.y)
      -- the plaque says what the building opens; its own name is in the tooltip
      hs.label, hs.pavilion, hs.place = L[s.label], false, lm.name
    else
      pav = pav + 1
      local angle = (pav / math.max(1, missing)) * math.pi * 2 - math.pi / 2
      local radius = math.min(w, h) * 0.30
      px, py = w / 2 + math.cos(angle) * radius, -(h / 2 + math.sin(angle) * radius * 0.8)
      hs.label, hs.pavilion, hs.place = L[s.label], true, nil
    end
    -- keep every building on screen
    px = Util.Clamp(px, 60, w - 60)
    py = Util.Clamp(py, -(h - 60), -40)
    hs:ClearAllPoints()
    hs:SetPoint("TOP", f.layer, "TOPLEFT", px, py + 15)
    TownView.spots[idx] = { x = px, y = -py } -- (the holiday touches keep clear of it)
    hs.section = s.id
    TownView.SetFlag(hs, flags[s.id])
    hs.funcText = L[Towns.SECTION_FUNCTION[s.id]]
    hs.name:SetText(hs.label)
    hs.func:SetText(hs.funcText)
    if hs.marker then
      hs.marker:SetShown(painted and true or false)
      hs.plaque:SetShown(painted and true or false)
      hs.ring:SetShown(not painted)
      hs.name:SetShown(not painted)
      hs.func:SetShown(not painted)
    end
    if painted then
      hs.marker.icon:SetTexture(HSQ.Skin:IconPath(HSQ.MainWindow.SECTION_ICONS[s.id] or "") or s.icon)
      hs.plaque.text:SetText(hs.label)
      hs.plaque:SetWidth((hs.plaque.text:GetStringWidth() or 80) + 18)
    elseif guild and HSQ.DB:GuildKey() then
      hs.banner:SetAtlas("communities-guildbanner-background")
      hs.banner:SetVertexColor(Theme:Color("primary"))
      hs.banner:Show()
      Theme:ApplyCrest(hs.crest)
      hs.icon:Hide()
    else
      hs.banner:Hide()
      for _, t in pairs(hs.crest) do if type(t) == "table" and t.Hide then t:Hide() end end
      local ok = pcall(hs.icon.SetAtlas, hs.icon, Towns.SECTION_ICON[s.id] or "poi-town")
      if not ok then hs.icon:SetTexture(s.icon) end
      hs.icon:Show()
    end
    hs:Show()
  end
  for _, s in ipairs(sections) do
    local lm = placed[s.id]
    if not (painted and not lm) then place(s, lm) end
  end
  for i = idx + 1, #f.hotspots do f.hotspots[i]:Hide() end
  for i = #self.spots, idx + 1, -1 do self.spots[i] = nil end
  self:RefreshSignpost(self.signs, flags)

  self:RefreshDecor(lite)
  f.buildBtn:SetShown(HSQ.Permissions:Can("town.build") and HSQ.DB:GuildKey() ~= nil)
end

local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- a plain round disc

-- An item icon's square edge is dark: the holiday touches are cut round.
local function setRound(e, on)
  if on and not e.mask then
    e.mask = e:CreateMaskTexture()
    e.mask:SetAllPoints(e.tex)
    e.mask:SetTexture(DISC, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  end
  -- (a brass ring round it: on its own the dark disc looked like a hole in the painting)
  if on and not e.ring then
    e.ring = e:CreateTexture(nil, "OVERLAY")
    e.ring:SetPoint("CENTER")
    e.ring:SetTexture(HSQ.Skin:Path("ring"))
  end
  if e.ring then
    if on then e.ring:SetSize(26, 26) end
    e.ring:SetShown(on)
  end
  if not e.mask or (e.masked or false) == on then return end
  if on then e.tex:AddMaskTexture(e.mask) else e.tex:RemoveMaskTexture(e.mask) end
  e.masked = on
end

-- Up to `count` places around (cx, cy) (canvas, y down) that keep clear of
-- every building's sign and of the map's edges, and of each other.
TownView.HOLIDAY_COUNT = 3
local SIGN_HALF_W, SIGN_ABOVE, SIGN_BELOW = 70, 40, 50 -- a sign's marker, plaque and flag around its point
local EDGE, BOTTOM = 36, 80 -- the map's edge, and its bottom band (the town's name, More places)
function TownView.HolidaySpots(cx, cy, spots, w, h, count)
  local out = {}
  local function clear(x, y)
    if w and w > 0 and (x < EDGE or x > w - EDGE) then return false end
    if h and h > 0 and (y < EDGE or y > h - BOTTOM) then return false end
    for _, s in ipairs(spots) do
      if math.abs(x - s.x) < SIGN_HALF_W and y > s.y - SIGN_ABOVE and y < s.y + SIGN_BELOW then return false end
    end
    for _, o in ipairs(out) do
      if (x - o.x) ^ 2 + (y - o.y) ^ 2 < 50 * 50 then return false end
    end
    return true
  end
  for _, r in ipairs({ { 95, 60 }, { 135, 85 }, { 175, 110 } }) do
    for step = 0, 11 do
      local angle = step / 12 * math.pi * 2 + math.pi / 12
      local x, y = cx + math.cos(angle) * r[1], cy + math.sin(angle) * r[2]
      if #out < count and clear(x, y) then out[#out + 1] = { x = x, y = y } end
    end
  end
  return out
end

local function extra(f, i)
  local t = f.extras[i]
  if not t then
    t = CreateFrame("Frame", nil, f.layer)
    t:SetSize(24, 24)
    t.tex = t:CreateTexture(nil, "ARTWORK")
    t.tex:SetAllPoints()
    t:EnableMouse(true)
    t:SetScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(self.tip, 1, 0.82, 0)
      GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function() GameTooltip:Hide() end)
    t:SetScript("OnMouseUp", function(self, button)
      if TownView.building and button == "RightButton" and self.decorIndex then TownView:RemoveDecor(self.decorIndex) end
    end)
    f.extras[i] = t
  end
  return t
end

-- Decorations (published layout or the builder's draft), trophies and holiday touches.
function TownView:RefreshDecor(lite)
  local f, view, town = self.frame, self.view, self.town
  local n = 0
  local items = self.building and self.draft or Town:Layout(self.layoutKey or town.key)
  if not lite then
    for i, it in ipairs(items) do
      local d = Decor.BY_KEY[it.k]
      if d then
        n = n + 1
        local e = extra(f, n)
        setRound(e, false)
        Decor.Apply(e.tex, d)
        if d.tint then e.tex:SetVertexColor(Theme:Color(d.tint)) else e.tex:SetVertexColor(1, 1, 1) end
        e:SetSize(d.size, d.size)
        local px, py = project(view, it.x, it.y)
        e:ClearAllPoints()
        e:SetPoint("CENTER", f.layer, "TOPLEFT", px, py)
        e.tip, e.decorIndex = L[d.label] .. (self.building and ("  " .. L["(right-click to remove)"]) or ""), i
        e:Show()
      end
    end
    -- trophies: a row by the Hall of Heroes (or the square)
    local heroes
    if self.painted then
      local p = Towns.PLATES[town.key].heroes
      if p then heroes = { x = p[1], y = p[2] } end
    else
      for _, lm in ipairs(town.landmarks) do if lm.s == "heroes" then heroes = lm end end
    end
    heroes = heroes or self.center
    for i, tr in ipairs(Town:Trophies()) do
      if i > 8 then break end
      n = n + 1
      local e = extra(f, n)
      setRound(e, false)
      pcall(e.tex.SetAtlas, e.tex, "VignetteKill")
      e.tex:SetVertexColor(1, 0.85, 0.3) -- fixed color: gold tint of a boss kill mark on the map
      e:SetSize(18, 18)
      local px, py = project(view, heroes.x, heroes.y)
      e:ClearAllPoints()
      e:SetPoint("CENTER", f.layer, "TOPLEFT", px - 40 + (i - 1) * 12, py - 52)
      e.tip, e.decorIndex = string.format(L["Trophy: first kill of %s (%s, %s)"], tr.name or "?", tr.team, date("%d %b %Y", tr.first)), nil
      e:Show()
    end
    -- holiday decorations around the square
    local holiday = Town:Holiday()
    local set = holiday and Decor.SEASONAL[holiday]
    if set then
      -- a few round touches near the square, never over a building's sign
      local cx, cy = project(view, self.center.x, self.center.y)
      local places = TownView.HolidaySpots(cx, -cy, self.spots, f:GetWidth(), f:GetHeight(), self.HOLIDAY_COUNT)
      for i, at in ipairs(places) do
        n = n + 1
        local e = extra(f, n)
        e.tex:SetTexture(set[(i - 1) % #set + 1])
        e.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        e.tex:SetVertexColor(1, 1, 1)
        setRound(e, true)
        e:SetSize(20, 20)
        e:ClearAllPoints()
        e:SetPoint("CENTER", f.layer, "TOPLEFT", at.x, -at.y)
        e.tip, e.decorIndex = L["Holiday decorations"], nil
        e:Show()
      end
    end
  end
  for i = n + 1, #f.extras do f.extras[i]:Hide() end
end

-- Show (or take down) the flag over one building.
function TownView.SetFlag(hs, flag)
  hs.flagNow = flag
  local fl = hs.flag
  if not flag then
    fl:Hide()
    if fl.pulse then pcall(fl.pulse.Stop, fl.pulse) end
    return
  end
  fl.text:SetText(flag.text)
  local w = fl.text:GetStringWidth()
  if type(w) ~= "number" or w <= 0 then w = Util.Chars(flag.text) * 6 end
  fl:SetWidth(math.floor(w + 18))
  fl:SetAlpha(1)
  fl:Show()
  if fl.pulse then pcall(flag.urgent and fl.pulse.Play or fl.pulse.Stop, fl.pulse) end
end

-- Only the flags (and the notes beside "More places"): cheap enough to run
-- whenever somebody comes online or a group is posted.
function TownView:RefreshFlags()
  local f = self.frame
  if not f then return end
  local flags = Town:Flags()
  for _, hs in ipairs(f.hotspots) do
    if hs:IsShown() and hs.section then TownView.SetFlag(hs, flags[hs.section]) end
  end
  self:RefreshSignpost(self.signs or {}, flags)
end

-- Signpost: the sections this painted town has no building for. One with
-- something for me says so in the list, and the signpost counts them.
function TownView:RefreshSignpost(list, flags)
  local sp = self.frame.signpost
  flags = flags or {}
  local waiting = 0
  local opts = {}
  for _, s in ipairs(list) do
    local flag = flags[s.id]
    if flag then waiting = waiting + 1 end
    opts[#opts + 1] = { value = s.id, label = flag and (L[s.label] .. ": " .. flag.text) or s.label }
  end
  local head = string.format(L["More places (%d)"], #list)
  if waiting > 0 then head = string.format(L["More places (%d), %d with news"], #list, waiting) end
  table.insert(opts, 1, { value = "", label = head })
  sp.flagged = waiting
  sp.buttons = list -- kept for tests: the sections listed here
  sp:SetOptions(opts)
  sp:SetValue("")
  sp:ClearAllPoints()
  sp:SetPoint("BOTTOMLEFT", self.frame.nameBox, "BOTTOMRIGHT", 8, 4)
  sp:SetShown(#list > 0)
end

---------------------------------------------------------------------------
-- Crest intro (once per login by default)
---------------------------------------------------------------------------
function TownView:Intro()
  local mode = Settings:Get("intro")
  if mode == "never" or (mode == "login" and self.introDone) then return end
  self.introDone = true
  local f = self.frame
  if not f.intro then
    local o = CreateFrame("Frame", nil, f)
    o:SetAllPoints()
    o:SetFrameLevel(f:GetFrameLevel() + 40)
    o.bg = o:CreateTexture(nil, "BACKGROUND")
    o.bg:SetAllPoints()
    o.bg:SetColorTexture(HSQ.Skin:Role("shade", 0.85))
    o.anchor = o:CreateTexture(nil, "BACKGROUND")
    o.anchor:SetSize(110, 110)
    o.anchor:SetPoint("CENTER", 0, 20)
    o.crest = Theme:NewCrest(o, o.anchor, 110, "ARTWORK", true)
    o.name = W.Text(o, "", "GameFontNormalLarge", "CENTER")
    o.name:SetPoint("TOP", o.anchor, "BOTTOM", 0, -12)
    f.intro = o
  end
  local o = f.intro
  Theme:ApplyCrest(o.crest)
  o.name:SetText((HSQ.DB:GuildKey() or "Hearthsquare") .. "\n" .. (self.town and self.town.name or ""))
  o:SetAlpha(1)
  o:Show()
  local start = GetTime()
  o:SetScript("OnUpdate", function(self)
    local t = GetTime() - start
    if t > 1.4 then self:Hide(); self:SetScript("OnUpdate", nil)
    elseif t > 0.8 then self:SetAlpha(1 - (t - 0.8) / 0.6) end
  end)
end

---------------------------------------------------------------------------
-- Base Builder
---------------------------------------------------------------------------
function TownView:ToggleBuilder()
  if self.building then self:CloseBuilder(false) return end
  if not HSQ.Permissions:Can("town.build") then return end
  self.building = true
  self.draft = HSQ.Util.DeepCopy(Town:Layout(self.layoutKey or self.town.key))
  self.undo, self.redo = {}, {}
  self.frame.layer:EnableMouse(true)
  self:BuildPalette()
  self.palette:Show()
  self:Refresh()
end

function TownView:CloseBuilder(publish)
  if publish then
    local ok, why = Town:PublishLayout(self.layoutKey or self.town.key, self.draft)
    HSQ:Print(ok and L["Town published to the guild."] or (L["Couldn't publish: "] .. tostring(why)))
  end
  self.building = false
  self.frame.layer:EnableMouse(false)
  if self.palette then self.palette:Hide() end
  self:Refresh()
end

local function snapshot(self)
  table.insert(self.undo, HSQ.Util.DeepCopy(self.draft))
  self.redo = {}
end

function TownView:PlaceDecor(x, y)
  if #self.draft >= Town.MAX_DECOR then HSQ:Print(string.format(L["A town holds up to %d decorations."], Town.MAX_DECOR)) return end
  snapshot(self)
  -- snap to a fine grid so rows line up
  x, y = math.floor(x * 200 + 0.5) / 200, math.floor(y * 200 + 0.5) / 200
  table.insert(self.draft, { k = self.selected or "banner", x = x, y = y })
  self:RefreshDecor(false)
end

function TownView:RemoveDecor(i)
  snapshot(self)
  table.remove(self.draft, i)
  self:RefreshDecor(false)
end

function TownView:BuildPalette()
  if self.palette then return end
  local p = CreateFrame("Frame", nil, self.frame, "BackdropTemplate")
  p:SetSize(220, 360)
  p:SetPoint("TOPLEFT", 8, -8)
  p:SetFrameLevel(self.frame:GetFrameLevel() + 30)
  if p.SetBackdrop then
    p:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    p:SetBackdropColor(HSQ.Skin:Role("panel", 0.95))
  end
  local head = W.Header(p, L["Base Builder"])
  head:SetPoint("TOPLEFT", 10, -8)
  local hint = W.Text(p, L["Pick a decoration, then click the town. Right-click one to remove it."], "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -4)
  hint:SetWidth(200)
  hint:SetWordWrap(true)
  local cols = 5
  for i, d in ipairs(Decor.LIST) do
    local b = CreateFrame("Button", nil, p)
    b:SetSize(34, 34)
    b:SetPoint("TOPLEFT", 12 + ((i - 1) % cols) * 40, -70 - math.floor((i - 1) / cols) * 40)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    Decor.Apply(b.tex, d)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(HSQ.Skin:Role("highlight", 0.25))
    b:SetScript("OnClick", function() TownView.selected = d.key; HSQ:Print(L["Selected: "] .. L[d.label]) end)
    W.AttachHelp(b, L[d.label], L["Click, then click the town to place it."])
  end
  local by = -70 - math.ceil(#Decor.LIST / cols) * 40 - 6
  local function btn(label, x, y, fn) local b = W.Button(p, L[label], 96, fn); b:SetPoint("TOPLEFT", x, y); return b end
  btn("Undo", 10, by, function()
    local prev = table.remove(TownView.undo)
    if prev then table.insert(TownView.redo, TownView.draft); TownView.draft = prev; TownView:RefreshDecor(false) end
  end)
  btn("Redo", 112, by, function()
    local nxt = table.remove(TownView.redo)
    if nxt then table.insert(TownView.undo, TownView.draft); TownView.draft = nxt; TownView:RefreshDecor(false) end
  end)
  btn("Base code", 10, by - 26, function()
    HSQ.MemberCard.AskText("HSQ_BASECODE", L["Copy this code to share or back up your layout, or paste one to load it:"], Town.ExportCode(TownView.draft), function(text)
      local items = Town.ImportCode(text)
      if items then snapshot(TownView); TownView.draft = items; TownView:RefreshDecor(false); HSQ:Print(L["Layout loaded (not published yet)."]) end
    end)
  end)
  btn("Clear all", 112, by - 26, function() snapshot(TownView); TownView.draft = {}; TownView:RefreshDecor(false) end)
  btn("Publish", 10, by - 56, function() TownView:CloseBuilder(true) end)
  btn("Cancel", 112, by - 56, function() TownView:CloseBuilder(false) end)
  p:SetHeight(-(by - 56) + 34)
  self.palette = p
end

function TownView:OnEnable()
  HSQ:On("SETTING_CHANGED", function(key)
    if (key == "homeView" or key == "*") and HSQ.MainWindow.current == "square" and HSQ.MainWindow.frame and HSQ.MainWindow.frame:IsShown() then
      HSQ.MainWindow:Open("square")
    end
  end)
end
