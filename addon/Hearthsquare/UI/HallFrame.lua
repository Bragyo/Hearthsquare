-- The main window in the new look: a wooden hall. The title beam on top, the
-- halls as a row of tabs under it (as many as fit, the rest under More), the
-- page's name on a second beam between two banners, and the page below it, its
-- cards hanging on the wood.
--
-- Only the frame is built here. The sections, the pages and everything they do
-- are MainWindow's (UI/MainWindow.lua), the same as in Classic.
local _, HSQ = ...
local HallFrame = HSQ:NewModule("HallFrame")
local W, L, Util, MainWindow = HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.MainWindow

HallFrame.BAR_H, HallFrame.MENU_H, HallFrame.STRIP_H = 44, 54, 42
HallFrame.POST = 12          -- the wooden posts at the sides
HallFrame.TAB_MIN = 94       -- a tab is at least this wide; more halls show when there is room
local BAR_H, MENU_H, STRIP_H, POST = HallFrame.BAR_H, HallFrame.MENU_H, HallFrame.STRIP_H, HallFrame.POST

-- The halls that may stand in the menu, left to right. first = who gets a place
-- first when there is not room for all (1 before 2). What is not here, or has no
-- room, is under More.
HallFrame.TABS = {
  { id = "square", first = 1 }, { id = "tavern", first = 2 }, { id = "townhall", first = 3 }, { id = "warroom", first = 4 },
  { id = "loot", first = 5 }, { id = "lootatlas", first = 6 }, { id = "artisans", first = 7 }, { id = "treasury", first = 9 },
  { id = "officers", first = 8 }, { id = "games", first = 10 }, { id = "friends", first = 11 }, { id = "records", first = 12 },
  { id = "barracks", first = 13 }, { id = "gate", first = 14 }, { id = "heroes", first = 15 }, { id = "watchtower", first = 16 },
}

-- The painted sign of each hall, on both sides of the page's name.
HallFrame.SIGNS = {
  square = "square", tavern = "tavern", games = "gamehall", friends = "friends", records = "records", townhall = "townhall",
  warroom = "warroom", loot = "loot", lootatlas = "atlas", barracks = "barracks", treasury = "treasury", artisans = "artisans",
  gate = "gate", heroes = "legends", watchtower = "watchtower", officers = "officers", settings = "settings",
  features = "settings", rights = "rights", storage = "storage", about = "about",
}

-- Halls whose flag means that something waits for me (the others' flags only tell).
HallFrame.WAITING = { townhall = true, loot = true, artisans = true, treasury = true, games = true, officers = true }

-- Which halls show as tabs and which go under More. visible = the sections I may
-- open, in order; room = how many places the row has, More's own included.
-- Returns two lists of sections.
function HallFrame.Split(visible, room)
  local by, tabs, rest, placed = {}, {}, {}, {}
  for _, s in ipairs(visible) do by[s.id] = s end
  local want = {}
  for i, t in ipairs(HallFrame.TABS) do if by[t.id] then want[#want + 1] = { id = t.id, first = t.first, at = i } end end
  table.sort(want, function(a, b) return a.first < b.first end)
  for i = 1, math.min(#want, math.max(1, room - 1)) do placed[want[i].id] = true end
  for _, t in ipairs(HallFrame.TABS) do if placed[t.id] then tabs[#tabs + 1] = by[t.id] end end
  for _, s in ipairs(visible) do if not placed[s.id] then rest[#rest + 1] = s end end
  return tabs, rest
end

---------------------------------------------------------------------------
-- Pieces
---------------------------------------------------------------------------
local function art(parent, name, layer, sub)
  local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub or 0)
  t:SetTexture(HSQ.Skin:Path(name))
  return t
end

-- A brass corner; cx, cy = 1 for the right and the bottom ones (mirrored).
local function corner(parent, point, cx, cy)
  local t = art(parent, "corner", "OVERLAY", 2)
  t:SetSize(30, 30)
  t:SetPoint(point, cx == 1 and 1 or -1, cy == 1 and -1 or 1)
  t:SetTexCoord(cx, 1 - cx, cy, 1 - cy)
  return t
end

local function line(parent, y, layer)
  local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, 1)
  t:SetHeight(1)
  t:SetPoint("TOPLEFT", 0, y); t:SetPoint("TOPRIGHT", 0, y)
  t:SetColorTexture(HSQ.Skin:Role("chromeLine"))
  Util.Crisp(t)
  return t
end

-- A beam of wood across a strip, darkened so gold and cream text reads on it.
local function beam(parent, shade)
  local t = art(parent, "beam", "BACKGROUND", 1)
  t:SetAllPoints()
  t:SetVertexColor(shade, shade, shade)
  return t
end

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------
function MainWindow:BuildHall()
  local Skin = HSQ.Skin
  Skin:EnsureFonts()
  local f = CreateFrame("Frame", "HearthsquareFrame", UIParent)
  self.frame, self.hall = f, true
  self.CommonSetup(f)
  Skin:MarkDark(f)
  f.leather = Skin:Tile(f, "leather", "BACKGROUND", 0)
  -- sunlight through a window, over the wood
  local sun = art(f, "sunlight", "BACKGROUND", 2)
  sun:SetBlendMode("ADD")
  sun:SetPoint("TOPLEFT", 0, -(BAR_H + MENU_H)); sun:SetPoint("BOTTOMRIGHT", 0, 0)
  sun:SetAlpha(0.55)

  local parts = { hall = true }
  self.parts = parts

  -- the title beam
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT"); bar:SetPoint("TOPRIGHT")
  bar:SetHeight(BAR_H)
  beam(bar, 0.46)
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() f:StartMoving() end)
  bar:SetScript("OnDragStop", function() f:StopMovingOrSizing(); self.SavePosition(f) end)
  parts.bar = bar

  local logo = CreateFrame("Frame", nil, bar)
  logo:SetSize(38, 38)
  logo:SetPoint("LEFT", 34, 0) -- clear of the brass corner
  logo.icon = logo:CreateTexture(nil, "ARTWORK")
  logo.icon:SetAllPoints()
  logo.icon:SetTexture(Skin:Path("crest"))
  parts.logo = logo
  self.crest = HSQ.Theme:NewCrest(logo, logo, 30, "ARTWORK", true) -- the guild's crest, with the Guild Theme on

  parts.title = bar:CreateFontString(nil, "OVERLAY")
  parts.title:SetFontObject("HSQTitleFont")
  parts.title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
  parts.title:SetText("Hearthsquare")
  parts.titleLine = bar:CreateTexture(nil, "ARTWORK")
  parts.titleLine:SetSize(1, 18)
  parts.titleLine:SetPoint("LEFT", parts.title, "RIGHT", 10, 0)
  parts.titleLine:SetColorTexture(Skin:Role("chromeLine"))
  parts.subtitle = bar:CreateFontString(nil, "OVERLAY", Skin:Font(bar, "GameFontHighlight"))
  parts.subtitle:SetPoint("LEFT", parts.titleLine, "RIGHT", 10, 0)
  parts.subtitle:SetTextColor(Skin:Role("chromeText"))
  parts.subtitle:SetJustifyH("LEFT")
  parts.subtitle:SetWordWrap(false)
  function parts:SetSubtitle(text) self.subtitle:SetText(text or "") end

  parts.close = Skin:CloseButton(bar)
  parts.close:SetSize(28, 28)
  parts.close:SetPoint("RIGHT", -34, 0)
  parts.close:SetScript("OnClick", function() f:Hide() end)
  W.AttachHelp(parts.close, L["Close"])
  parts.gear = Skin:SquareButton(bar, "gear", 28, function() MainWindow:Open("settings") end, L["Settings"])
  parts.gear:SetPoint("RIGHT", parts.close, "LEFT", -6, 0)
  -- (each page's own question mark stands here: HallFrame:PlaceMark)

  -- who is online, on a small dark plate
  local pill = CreateFrame("Frame", nil, bar)
  pill:SetHeight(26)
  pill:SetPoint("RIGHT", parts.gear, "LEFT", -38, 0)
  Skin:NineSlice(pill, "plate-stone", 7, "BACKGROUND", 0)
  parts.online = pill:CreateFontString(nil, "OVERLAY", Skin:Font(bar, "GameFontHighlightSmall"))
  parts.online:SetPoint("CENTER", 0, 0)
  parts.online:SetTextColor(Skin:Role("chromeText"))
  parts.pill = pill
  pill:EnableMouse(true)

  -- the menu
  local menu = CreateFrame("Frame", nil, f)
  menu:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
  menu:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, 0)
  menu:SetHeight(MENU_H)
  local back = menu:CreateTexture(nil, "BACKGROUND", nil, 1)
  back:SetAllPoints()
  back:SetColorTexture(Skin:Role("panel", 0.82))
  line(menu, 0); line(menu, -(MENU_H - 1))
  self.nav, self.navButtons = menu, {}
  HSQ.Help:Anchor("main.menu", menu)
  local lastRoom
  menu:SetScript("OnSizeChanged", function(_, w)
    local room = HallFrame.Room(w)
    if room ~= lastRoom then lastRoom = room; MainWindow:RebuildNav() else HallFrame:PlaceTabs() end
  end)

  -- the page's name on its own beam
  local strip = CreateFrame("Frame", nil, f)
  strip:SetPoint("TOPLEFT", menu, "BOTTOMLEFT", 0, 0)
  strip:SetPoint("TOPRIGHT", menu, "BOTTOMRIGHT", 0, 0)
  strip:SetHeight(STRIP_H)
  beam(strip, 0.62)
  local under = strip:CreateTexture(nil, "ARTWORK")
  under:SetPoint("TOPLEFT", strip, "BOTTOMLEFT"); under:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT")
  under:SetHeight(6)
  under:SetColorTexture(1, 1, 1, 1)
  if under.SetGradient and _G.CreateColor then
    pcall(under.SetGradient, under, "VERTICAL", _G.CreateColor(0, 0, 0, 0), _G.CreateColor(0, 0, 0, 0.55)) -- fixed color: the shadow a beam throws on the wall
  else under:SetAlpha(0) end
  self.strip = strip

  -- posts, banners and brass corners stand over the wood
  local trim = CreateFrame("Frame", nil, f)
  trim:SetAllPoints()
  trim:SetFrameLevel(f:GetFrameLevel() + 12)
  for i, side in ipairs({ "LEFT", "RIGHT" }) do
    local post = art(trim, "post", "BORDER", 0)
    post:SetWidth(POST)
    post:SetPoint("TOP" .. side, 0, -(BAR_H + MENU_H)); post:SetPoint("BOTTOM" .. side, 0, 0)
    post:SetVertexColor(0.72, 0.72, 0.72) -- fixed color: a darker tint of the post's own wood
    if i == 2 then post:SetTexCoord(1, 0, 0, 1) end
    local cloth = art(trim, "banner", "ARTWORK", 0)
    cloth:SetPoint("TOP" .. side, i == 1 and POST + 4 or -(POST + 4), -(BAR_H + MENU_H - 2))
    cloth.emblem = art(trim, "emblem", "ARTWORK", 1)
    cloth.emblem:SetPoint("CENTER", cloth, "CENTER", 0, 3)
    self["banner" .. i] = cloth
  end
  local foot = trim:CreateTexture(nil, "BORDER", nil, 1)
  foot:SetHeight(4)
  foot:SetPoint("BOTTOMLEFT", 0, 0); foot:SetPoint("BOTTOMRIGHT", 0, 0)
  foot:SetColorTexture(Skin:Role("edge"))
  corner(trim, "TOPLEFT", 0, 0); corner(trim, "TOPRIGHT", 1, 0)
  corner(trim, "BOTTOMLEFT", 0, 1); corner(trim, "BOTTOMRIGHT", 1, 1)
  self.trim = trim

  -- where the pages go
  local pageArea = CreateFrame("Frame", nil, f)
  pageArea:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", POST + 6, -6)
  pageArea:SetPoint("BOTTOMRIGHT", -(POST + 6), 12)
  self.pageArea = pageArea
  local content = CreateFrame("Frame", nil, pageArea)
  content:SetPoint("TOPLEFT", 2, 0); content:SetPoint("BOTTOMRIGHT", -2, 0)
  self.content = content
  self.pages = {}

  f:SetScript("OnShow", function() MainWindow:OnShown() end)
  f:SetScript("OnHide", function() MainWindow.open = false; HallFrame:CloseMore(); HSQ.PlaySound(851) end)
  f:Hide()
  self:RebuildNav()
  self:ApplyTheme()
  self:UpdateStatus()
  self:SetupGamePad()
  if HSQ.SearchBox then HSQ.SearchBox:Attach(self) end
  HSQ:On("THEME_CHANGED", function() MainWindow:ApplyTheme() end)
  HSQ:On("RIGHTS_CHANGED", function() MainWindow:Stale(true, false) end)
  HSQ:On("ROSTER_UPDATED", function() MainWindow:OnRoster() end)
  local soon = Util.Throttle(function() if f:IsVisible() then HallFrame:RefreshMarks() end end, 2)
  for _, ev in ipairs({ "ROSTER_UPDATED", "NEWS_READ", "FINDER_CHANGED", "RESERVES_CHANGED", "PROFESSIONS_UPDATED", "SETTING_CHANGED",
    "LEGENDS_NEWS", "GAMES_CHANGED", "LEDGER_CHANGED" }) do
    HSQ:On(ev, soon)
  end
end

-- The guild, my rank and who is online, in the title beam.
function HallFrame:Status(mw)
  local parts = mw.parts
  local guild = HSQ.DB:GuildKey()
  local me = HSQ.Members.me and HSQ.Members:Get(HSQ.Members.me)
  local rank = me and type(me.rankName) == "string" and not Util.IsSecret(me.rankName) and me.rankName or nil
  parts:SetSubtitle(guild and (guild .. (rank and rank ~= "" and ("  \194\183  " .. rank) or "")) or L["Your guild's home"])
  local online, total = HSQ.Members:OnlineCount(), HSQ.Members.count or 0
  parts.online:SetText(guild and (W.ONLINE_DOT .. string.format(L["%d of %d online"], online, total)) or L["Not in a guild"])
  local w = parts.online:GetStringWidth()
  parts.pill:SetWidth((type(w) == "number" and w or 100) + 24)
  if not parts.logoTip then
    parts.logoTip = true
    parts.logo:EnableMouse(true)
    W.AttachHelp(parts.logo, "Hearthsquare " .. tostring(HSQ.version), L["Your guild's home"])
  end
end

-- The search box: between the guild's name and the online plate, or behind the
-- magnifier when the window is narrow. (UI/SearchBox.lua asks for this.)
function HallFrame:PlaceSearch(sb)
  local parts, box = MainWindow.parts, sb.box
  local barW = parts.bar:GetWidth()
  local function width(fs) local w = fs:GetStringWidth(); return type(w) == "number" and w or 0 end
  if type(barW) ~= "number" then return end
  local left = 34 + 38 + 8 + width(parts.title) + 21
  local right = 34 + 28 + 6 + 28 + 38 + parts.pill:GetWidth() + 10
  local room = barW - left - right
  local wanted = width(parts.subtitle)
  local mode = room >= sb.MIN_BOX + 60 and "box" or "button"
  local boxW = mode == "box" and math.max(sb.MIN_BOX, math.min(300, math.floor(room - wanted - 16))) or sb.BUTTON
  parts.subtitle:SetWidth(math.max(20, math.min(wanted + 2, room - boxW - 14)))
  sb.mode, sb.width = mode, boxW
  if sb.atlas then sb.atlas:Hide() end -- (the Loot Atlas is in the menu)
  sb.button:SetShown(mode == "button")
  sb.button:ClearAllPoints()
  sb.button:SetPoint("RIGHT", parts.pill, "LEFT", -10, 0)
  box:ClearAllPoints()
  box:SetHeight(26)
  if mode == "box" then
    box:SetPoint("RIGHT", parts.pill, "LEFT", -10, 0)
    box:SetWidth(boxW)
    box:Show()
  else
    box:SetPoint("LEFT", parts.title, "LEFT", -4, 0)
    box:SetWidth(sb.MAX_BOX)
    box:SetShown(sb.overlay == true)
  end
end

---------------------------------------------------------------------------
-- The menu
---------------------------------------------------------------------------
-- How many places the row has at this width (More's own is one of them).
function HallFrame.Room(w)
  if type(w) ~= "number" or w <= 0 then return 9 end
  return math.max(4, math.floor((w - 2 * POST) / HallFrame.TAB_MIN))
end

local function badge(b)
  local c = CreateFrame("Frame", nil, b)
  c:SetSize(18, 18)
  c:SetPoint("CENTER", b.icon, "TOPRIGHT", 7, -5)
  c.art = art(c, "count", "ARTWORK")
  c.art:SetAllPoints()
  c.text = c:CreateFontString(nil, "OVERLAY", HSQ.Skin:Font(c, "GameFontHighlightSmall"))
  c.text:SetPoint("CENTER", 0, 0)
  c:Hide()
  return c
end

local function tab(parent)
  local Skin = HSQ.Skin
  local b = CreateFrame("Button", nil, parent)
  b.plate = Skin:Plate(b, "plate-crimson", "BACKGROUND", 2)
  b.plate:SetShown(false)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetSize(24, 24)
  b.icon:SetPoint("TOP", 0, -4)
  b.label = W.Text(b, "", "GameFontNormalSmall", "CENTER")
  b.label:SetJustifyV("MIDDLE")
  b.label:SetPoint("TOPLEFT", 3, -28); b.label:SetPoint("BOTTOMRIGHT", -3, 3)
  b.label:SetWordWrap(true)
  b.sep = b:CreateTexture(nil, "BACKGROUND", nil, 3)
  b.sep:SetWidth(1)
  b.sep:SetPoint("TOPRIGHT", 0, -6); b.sep:SetPoint("BOTTOMRIGHT", 0, 6)
  b.sep:SetColorTexture(Skin:Role("chromeLine", 0.28))
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 2, -2); hl:SetPoint("BOTTOMRIGHT", -2, 2)
  hl:SetColorTexture(Skin:Role("buttonHover"))
  b.badge = badge(b)
  function b:UpdateLook()
    self.plate:SetShown(self.isSelected and true or false)
    if self.isSelected then self.label:SetTextColor(1, 0.96, 0.86) else self.label:SetTextColor(HSQ.Skin:Role("chromeGold")) end -- fixed color: the open hall's name is the brightest tone on the wood
  end
  return b
end

local function hallTip(b, s)
  GameTooltip:SetOwner(b, "ANCHOR_BOTTOM")
  GameTooltip:SetText(L[s.label], 1, 0.82, 0)
  GameTooltip:AddLine(L[s.line], 1, 1, 1, true)
  local hint = MainWindow.NAV_HINTS[s.id]
  if hint then GameTooltip:AddLine(L[hint], 0.82, 0.74, 0.60, true) end
  local flag = HallFrame.flags and HallFrame.flags[s.id]
  if flag then
    GameTooltip:AddLine(flag.text, 1, 0.82, 0, true)
    if flag.tip then GameTooltip:AddLine(flag.tip, 1, 1, 1, true) end
  end
  GameTooltip:Show()
end

function HallFrame:PlaceTabs()
  local menu, n = MainWindow.nav, self.shownTabs or 0
  local w = menu:GetWidth()
  if type(w) ~= "number" or n == 0 then return end
  local each = (w - 2 * POST) / n
  local x = POST
  for i = 1, n do
    local b = MainWindow.navButtons[i]
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", menu, "TOPLEFT", math.floor(x + 0.5), -1)
    b:SetSize(math.floor(x + each + 0.5) - math.floor(x + 0.5), MENU_H - 2)
    x = x + each
    -- a long name takes two lines: a smaller icon makes room for it
    local wide = b.label.GetUnboundedStringWidth and b.label:GetUnboundedStringWidth()
    local two = type(wide) == "number" and wide > each - 6
    b.icon:SetSize(two and 20 or 24, two and 20 or 24)
    b.icon:ClearAllPoints()
    b.icon:SetPoint("TOP", 0, two and -3 or -4)
    b.label:ClearAllPoints()
    b.label:SetPoint("TOPLEFT", 3, two and -22 or -28); b.label:SetPoint("BOTTOMRIGHT", -3, two and 4 or 3)
  end
end

local function dress(b, s)
  b.sectionId = s.id
  b.icon:SetTexture(HSQ.Skin:IconPath(MainWindow.SECTION_ICONS[s.id] or "") or s.icon)
  b.label:SetText(L[s.label])
  b:SetScript("OnClick", function() HallFrame:CloseMore(); MainWindow:Open(s.id) end)
  b:SetScript("OnEnter", function(self) hallTip(self, s) end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Fill the row for my rights and the window's width. (MainWindow:RebuildNav)
function HallFrame:Rebuild(mw)
  local tabs, rest = HallFrame.Split(mw:VisibleSections(), HallFrame.Room(mw.nav:GetWidth()))
  self.tabs, self.rest = tabs, rest
  local n = #tabs + 1
  for i = 1, n do
    local b = mw.navButtons[i]
    if not b then b = tab(mw.nav); mw.navButtons[i] = b end
    local s = tabs[i]
    if s then
      dress(b, s)
      if HSQ.FeatureCover then HSQ.FeatureCover:Nav(b, s.id) end
    else
      b.sectionId = nil
      b:SetAlpha(1)
      b.icon:SetTexture(HSQ.Skin:IconPath("signpost"))
      b.label:SetText(L["More"])
      b:SetScript("OnClick", function() HallFrame:ToggleMore() end)
      b:SetScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["More"], 1, 0.82, 0)
        GameTooltip:AddLine(L["The other halls, the settings and everything else."], 1, 1, 1, true)
        GameTooltip:Show()
      end)
      b:SetScript("OnLeave", function() GameTooltip:Hide() end)
      self.moreTab = b
    end
    b.sep:SetShown(i < n)
    b:Show()
  end
  for i = n + 1, #mw.navButtons do mw.navButtons[i]:Hide() end
  self.shownTabs = n
  self:PlaceTabs()
  self:Mark(mw.current)
  self:RefreshMarks()
  if self.more and self.more.cover:IsShown() then self:FillMore() end
end

-- Light the open hall's tab, or More when the hall is under it.
function HallFrame:Mark(id)
  local found
  for i = 1, self.shownTabs or 0 do
    local b = MainWindow.navButtons[i]
    b.isSelected = id ~= nil and b.sectionId == id
    found = found or b.isSelected
    if b ~= self.moreTab then b:UpdateLook() end
  end
  if self.moreTab then
    self.moreTab.isSelected = id ~= nil and not found
    self.moreTab:UpdateLook()
  end
end

-- The red count on the tabs where something waits for me; More counts its halls.
function HallFrame:RefreshMarks()
  local Town = HSQ.Town
  local flags = Town and Town.Flags and Town:Flags() or {}
  self.flags = flags
  local function waits(id) local fl = flags[id]; return fl ~= nil and (fl.urgent or HallFrame.WAITING[id]) and true or false end
  local under = 0
  for _, s in ipairs(self.rest or {}) do if waits(s.id) then under = under + 1 end end
  for i = 1, self.shownTabs or 0 do
    local b = MainWindow.navButtons[i]
    if b == self.moreTab then
      b.badge.text:SetText(under)
      b.badge:SetShown(under > 0)
    else
      b.badge.text:SetText("!")
      b.badge:SetShown(waits(b.sectionId))
    end
  end
  self.waiting = under
  for _, r in ipairs(self.more and self.more.rows or {}) do r.badge.text:SetText("!"); r.badge:SetShown(r:IsShown() and waits(r.sectionId)) end
end

---------------------------------------------------------------------------
-- More: the other halls, in two columns
---------------------------------------------------------------------------
local ROW_W, ROW_H = 190, 34

local function moreRow(p, i)
  local r = p.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, p)
  r:SetSize(ROW_W, ROW_H - 4)
  r.plate = HSQ.Skin:Plate(r, "plate-stone", "BACKGROUND")
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(20, 20)
  r.icon:SetPoint("LEFT", 12, 0)
  r.label = W.Text(r, "", "GameFontNormal")
  r.label:SetPoint("LEFT", r.icon, "RIGHT", 8, 0); r.label:SetPoint("RIGHT", -8, 0)
  r.label:SetWordWrap(false)
  r.label:SetTextColor(HSQ.Skin:Role("chromeGold"))
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 2, -2); hl:SetPoint("BOTTOMRIGHT", -2, 2)
  hl:SetColorTexture(HSQ.Skin:Role("buttonHover"))
  r.badge = badge(r)
  r.badge:ClearAllPoints()
  r.badge:SetPoint("CENTER", r, "TOPRIGHT", -8, -5)
  p.rows[i] = r
  return r
end

function HallFrame:BuildMore()
  local f = MainWindow.frame
  -- a click anywhere else in the window closes it
  local cover = CreateFrame("Button", nil, f)
  cover:SetAllPoints()
  cover:SetFrameLevel(f:GetFrameLevel() + 60)
  cover:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  cover:SetScript("OnClick", function() HallFrame:CloseMore() end)
  cover:Hide()
  local p = CreateFrame("Frame", nil, cover)
  HSQ.Skin:Dialog(p, { corner = 26, bare = true })
  p:EnableMouse(true)
  p:SetPoint("TOPRIGHT", MainWindow.nav, "BOTTOMRIGHT", -POST, 2)
  p.rows = {}
  p.cover = cover
  self.more = p
  return p
end

function HallFrame:FillMore()
  local p = self.more
  local list = self.rest or {}
  local perCol = math.ceil(#list / 2)
  for i, s in ipairs(list) do
    local r = moreRow(p, i)
    dress(r, s)
    r.plate:SetPlate(s.id == MainWindow.current and "plate-crimson" or "plate-stone")
    if HSQ.FeatureCover then HSQ.FeatureCover:Nav(r, s.id) end
    local col, row = math.floor((i - 1) / perCol), (i - 1) % perCol
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", p, "TOPLEFT", 18 + col * (ROW_W + 8), -(18 + row * ROW_H))
    r:Show()
  end
  for i = #list + 1, #p.rows do p.rows[i]:Hide() end
  p:SetSize(36 + 2 * ROW_W + 8, 36 + perCol * ROW_H - 4)
  self:RefreshMarks()
end

function HallFrame:ToggleMore()
  local p = self.more or self:BuildMore()
  if p.cover:IsShown() then return self:CloseMore() end
  p.cover:Show(); p:Show()
  self:FillMore()
  HSQ.PlaySound(856)
end

function HallFrame:CloseMore()
  if self.more then self.more.cover:Hide() end
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
-- A page's own parts: its name on the beam between its two painted signs, and
-- the body, which has the whole page to itself.
function HallFrame:PageParts(page, s, id)
  local strip = MainWindow.strip
  page.header = page:CreateFontString(nil, "OVERLAY")
  page.header:SetFontObject("HSQPageTitleFont")
  page.header:SetTextColor(HSQ.Skin:Role("titleText"))
  page.header:SetShadowOffset(1, -2); page.header:SetShadowColor(0, 0, 0, 0.8) -- fixed color: text shadow
  page.header:SetText(HSQ.Skin.HeadingCase(L[s.label]))
  page.header:SetPoint("CENTER", strip, "CENTER", 0, 0)
  local sign = HallFrame.SIGNS[id] and HSQ.Skin:Path("hall-" .. HallFrame.SIGNS[id])
  if sign then
    for i = 1, 2 do
      local t = page:CreateTexture(nil, "ARTWORK")
      t:SetTexture(sign)
      t:SetSize(68, 34)
      if i == 1 then t:SetPoint("RIGHT", page.header, "LEFT", -12, 0)
      else t:SetPoint("LEFT", page.header, "RIGHT", 12, 0); t:SetTexCoord(1, 0, 0, 1) end
      page["sign" .. i] = t
    end
  end
  page.body = CreateFrame("Frame", nil, page)
  page.body:SetAllPoints(page)
  HSQ.Skin:MarkDark(page)
  rawset(page, "hallId", id)
end

-- The page's question mark stands in the title beam, beside the settings.
function HallFrame:PlaceMark(b)
  b:ClearAllPoints()
  b:SetPoint("RIGHT", MainWindow.parts.gear, "LEFT", -7, 0)
  b:SetFrameLevel(MainWindow.parts.bar:GetFrameLevel() + 6)
end

-- A page comes on show: long banners beside a row of tabs, short ones where the
-- page begins with a card.
function HallFrame:Shown(mw, id)
  local page = mw.pages[id]
  local long = id == "square" or (page and page.body and page.body.tabs ~= nil) or false
  for i = 1, 2 do
    local b = mw["banner" .. i]
    b:SetSize(long and 44 or 21, long and 88 or 41)
    b.emblem:SetSize(long and 28 or 14, long and 28 or 14)
  end
  self:Mark(id)
end
