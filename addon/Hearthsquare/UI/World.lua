-- Phase 7 screens: Watchtower (guild map and roll call), Adventurers' Gate
-- (plans, group finder, wishlists, best runs, lists), Hall of Legends (titles,
-- guild totals and boards) and Tavern > Family chat. (The guild family's own
-- settings are a card in the Town Hall.)
local _, HSQ = ...
local MainWindow, W, L, Theme, Util = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Theme, HSQ.Util
local Map, Finder, Heroes, Items = HSQ.GuildMap, HSQ.Finder, HSQ.Heroes, HSQ.Items

---------------------------------------------------------------------------
-- Watchtower: the guild map, who is near you, where everyone is, and a roll
-- call of everyone online. Built from the shared page parts: stat tiles on
-- top, cards below, and a layout() that runs again when the window is resized.
---------------------------------------------------------------------------
local GAP, TILE_H = 10, 52
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"
local CIRCLE = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- a plain white disc
local ART_W, ART_H, ART_TILE = 1002, 668, 256 -- a zone map's usual size, when the game doesn't say
local NOTE_H = 34 -- room under the map for the note about sharing (two small lines)

local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or (ICONS .. fallback)
end

-- Width and height of a tab, or nil while it has no size yet.
local function size(f)
  local w, h = f:GetWidth(), f:GetHeight()
  if type(w) ~= "number" or type(h) ~= "number" or w < 10 then return nil end
  return w, h
end

local function put(frame, parent, x, y, w, h)
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  frame:SetSize(math.max(10, w), math.max(10, h))
end

-- A list inside a card: leaves room below for the "N more (scroll)" note and for
-- a row of buttons (bottom = how much to leave).
local function fill(list, parent, bottom)
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, bottom or 12)
end

-- Long "nothing here" notes wrap inside their list instead of running past the card.
-- (centre = true also moves the note to the middle of a short list.)
local function fitEmpty(list, width, centre)
  if not list.empty or type(width) ~= "number" then return end
  list.empty:SetWidth(math.max(40, width - 16))
  list.empty:SetWordWrap(true)
  if centre then
    list.empty:ClearAllPoints()
    list.empty:SetPoint("CENTER", 0, 0)
  end
end

-- A stat tile that shows more on hover: set tile.tipTitle and tile.tipBody.
local function tileTip(tile)
  tile:EnableMouse(true)
  tile:SetScript("OnEnter", function(self)
    if not self.tipTitle then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(self.tipTitle, 1, 0.82, 0, 1, true)
    if self.tipBody and self.tipBody ~= "" then GameTooltip:AddLine(self.tipBody, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return tile
end

-- Members who asked to keep their location private are counted, never placed.
local function hidden(name) return HSQ.Privacy:Asked(name, "location") end

local function classRGB(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then return c.r, c.g, c.b end
end

-- "Level 60 Mage"
local function levelClass(m)
  local out = m.level and (L["Level"] .. " " .. m.level) or ""
  local label = m.class and HSQ.Census and HSQ.Census.CLASS_LABEL[m.class]
  if label then out = out .. (out ~= "" and " " or "") .. L[label] end
  return out
end

-- A rich row about a member: class icon and class-colored name.
local function memberRow(m, row)
  local class = m.class
  row.setIcon = function(tex) HSQ.MemberCard.ClassIcon(tex, class) end
  local r, g, b = classRGB(class)
  if r then row.color = { r, g, b } end
  row.title = row.title or m.name
  if row.member == nil and m.name and HSQ.Members:Get(m.name) then row.member = m.name end -- pointing at the row shows their hover card
  return row
end

-- Is this zone name one of the capital cities? (By the English name, or by the
-- map the game gives the zone, so a client in another language still counts it.)
local function inCity(zone)
  local T = HSQ.Towns
  if type(zone) ~= "string" or zone == "" or not (T and T.LIST) then return false end
  local id = Map:MapForZone(zone)
  for _, t in ipairs(T.LIST) do
    if t.kind == "capital" and (t.name == zone or (id and t.map == id)) then return true end
  end
  return false
end

-- Pure helpers the pages use (and the tests call).
local Logic = {}
HSQ.WorldLogic = Logic
Logic.InCity = inCity

-- Where a scroll area lands after one wheel notch when it moves by whole rows (Util.NextStop).
Logic.NextStop = Util.NextStop

-- Places for a list sorted best first: { { place = 1, tied = true }, ... }. Equal
-- values share a place (competition ranking: 1, 1, 3) and are marked tied.
function Logic.Places(values)
  local out, place, last = {}, 0, nil
  for i, v in ipairs(values) do
    if i == 1 or v ~= last then place, last = i, v end
    out[i] = { place = place }
  end
  for i = 1, #out do
    out[i].tied = (out[i - 1] and out[i - 1].place == out[i].place) or (out[i + 1] and out[i + 1].place == out[i].place) or false
  end
  return out
end

-- What the Gear page's side card shows, from Legends:GearBoard rows: the guild's
-- average item level, the member with the most gear enchanted (ties go to the
-- higher item level), and the biggest climb of the period (nobody when none rose).
function Logic.GearHighlights(board)
  local out = {}
  if type(board) ~= "table" or (board.n or 0) <= 0 then return out end
  out.avg = math.floor((board.sum or 0) / board.n + 0.5)
  for _, r in ipairs(board) do
    if (r.total or 0) > 0 then
      local frac = r.done / r.total
      local b = out.enchanted
      if not b or frac > b.frac or (frac == b.frac and r.ilvl > b.ilvl) then
        out.enchanted = { name = r.name, done = r.done, total = r.total, frac = frac, ilvl = r.ilvl }
      end
    end
    if r.change and r.change > 0 and (not out.climb or r.change > out.climb.change) then
      out.climb = { name = r.name, change = r.change }
    end
  end
  return out
end

-- How far along the way to a title I am, 0 to 1: my number against the holder's
-- (for a title the lowest number holds, the holder's number against mine).
function Logic.Progress(lowest, mine, top)
  mine, top = tonumber(mine), tonumber(top)
  if not mine or not top or mine <= 0 or top <= 0 then return 0 end
  local f = lowest and (top / mine) or (mine / top)
  return math.max(0, math.min(1, f))
end

-- Make the wheel of a W.Scroll area move by whole rows: getStops() gives the row tops.
local function snapWheel(scroll, getStops)
  scroll:SetScript("OnMouseWheel", function(self, delta)
    local range, at = self:GetVerticalScrollRange(), self:GetVerticalScroll()
    if type(range) ~= "number" or type(at) ~= "number" or type(delta) ~= "number" then return end
    self:SetVerticalScroll(Logic.NextStop(getStops(), at, delta < 0, range))
  end)
end

-- Everyone online, counted once: by zone (most guildmates first), in my zone,
-- in dungeons and raids, in a city, on the mobile app, and keeping their location private.
local function census()
  local M = HSQ.Members
  local me = M.me
  local myZone = GetRealZoneText and GetRealZoneText() or nil
  if type(myZone) ~= "string" or myZone == "" then myZone = nil end
  local c = { online = {}, zones = {}, near = {}, private = 0, mobile = 0, dungeons = 0, raids = 0, away = 0, cities = 0,
    myZone = myZone, total = M.count or 0 }
  local byZone = {}
  for _, m in ipairs(M:List()) do
    if m.online then
      c.online[#c.online + 1] = m
      if m.status == 1 or m.status == 2 then c.away = c.away + 1 end
      if hidden(m.name) then
        c.private = c.private + 1
      elseif m.mobile then
        c.mobile = c.mobile + 1
      elseif type(m.zone) == "string" and m.zone ~= "" then
        local z = byZone[m.zone]
        if not z then
          local kind = Map:PlaceKind(m.zone)
          z = { zone = m.zone, members = {}, kind = kind, city = not kind and inCity(m.zone) or false }
          byZone[m.zone] = z
          c.zones[#c.zones + 1] = z
        end
        z.members[#z.members + 1] = m
        if z.kind == "raid" then c.raids = c.raids + 1 elseif z.kind then c.dungeons = c.dungeons + 1
        elseif z.city then c.cities = c.cities + 1 end
        if m.zone == myZone and m.name ~= me then c.near[#c.near + 1] = m end
      end
    end
  end
  table.sort(c.zones, function(a, b)
    if #a.members ~= #b.members then return #a.members > #b.members end
    return a.zone < b.zone
  end)
  return c
end

-- Where a member is, as shown in a list (never the zone of someone who asked for privacy).
local function whereText(m)
  if hidden(m.name) then return L["Private"] end
  if m.mobile then return L["Mobile app"] end
  return type(m.zone) == "string" and m.zone or ""
end

-- A scrolling list of slim rows, each with a small picture, a name and a meter
-- holding a count (zones, classes).
--   list:SetData({ { icon, setIcon, title, color = {r,g,b}, muted, count, selected,
--                    tooltip = {title, body}, onClick } })
--   list.meterWidth, list.emptyText
local function meterList(parent, rowHeight)
  rowHeight = rowHeight or 26
  local list = CreateFrame("Frame", nil, parent)
  list.rows, list.data, list.offset, list.meterWidth = {}, {}, 0, 80
  local function visible()
    local h = list:GetHeight()
    return math.max(1, math.floor((type(h) == "number" and h or rowHeight) / rowHeight))
  end
  local function makeRow(i)
    local r = CreateFrame("Button", nil, list)
    r:SetHeight(rowHeight)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
    r:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("rowHover"))
    W.Stripe(r, i)
    r.sel = r:CreateTexture(nil, "BORDER")
    r.sel:SetAllPoints(); r.sel:SetColorTexture(HSQ.Skin:Role("rowChosen")); r.sel:Hide()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(rowHeight - 8, rowHeight - 8)
    r.icon:SetPoint("LEFT", 4, 0)
    r.meter = W.Meter(r, list.meterWidth, rowHeight - 10)
    r.meter:SetPoint("RIGHT", -6, 0)
    r.title = W.Text(r, "", "GameFontNormal")
    r.title:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
    r.title:SetPoint("RIGHT", r.meter, "LEFT", -8, 0)
    r.title:SetWordWrap(false)
    r:SetScript("OnClick", function(b) if b.data and b.data.onClick then b.data.onClick(b.data) end end)
    r:SetScript("OnEnter", function(b)
      local tip = b.data and b.data.tooltip
      if not tip then return end
      GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
      GameTooltip:SetText(tip.title or "", 1, 0.82, 0)
      if tip.body and tip.body ~= "" then GameTooltip:AddLine(tip.body, 1, 1, 1, true) end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return r
  end
  function list:Refresh()
    local n = visible()
    self.offset = math.max(0, math.min(self.offset, #self.data - n))
    local most = 1
    for _, d in ipairs(self.data) do if (d.count or 0) > most then most = d.count end end
    for i = 1, n do
      local r = self.rows[i]
      if not r then r = makeRow(i); self.rows[i] = r end
      local d = self.data[self.offset + i]
      r.data = d
      if d then
        if d.setIcon then d.setIcon(r.icon)
        else
          r.icon:SetTexCoord(0, 1, 0, 1)
          r.icon:SetTexture(d.icon or (ICONS .. "INV_Misc_QuestionMark"))
        end
        r.title:SetText(d.title or "")
        local cr, cg, cb
        if d.color then
          cr, cg, cb = d.color[1], d.color[2], d.color[3]
          if HSQ.Skin then cr, cg, cb = HSQ.Skin:QualityColor(r, cr, cg, cb) end
        elseif HSQ.Skin then
          cr, cg, cb = HSQ.Skin:Color(r, d.muted and "muted" or "accent")
        else
          cr, cg, cb = Theme:Color(d.muted and "muted" or "accent")
        end
        r.title:SetTextColor(cr, cg, cb)
        r.meter:SetWidth(self.meterWidth)
        r.meter:Set((d.count or 0) / most, tostring(d.count or 0))
        r.sel:SetShown(d.selected and true or false)
        r:Show()
      else
        r:Hide()
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
    local below = #self.data - self.offset - n
    if below > 0 and not self.more then
      self.more = W.Text(self, "", "GameFontDisableSmall", "RIGHT")
      self.more:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -6, -12)
    end
    if self.more then self.more:SetText(below > 0 and string.format(L["%d more"], below) or "") end
    if #self.data == 0 then
      if not self.empty then
        self.empty = W.Text(self, "", "GameFontDisable", "CENTER")
        self.empty:SetPoint("CENTER", 0, 0)
      end
      self.empty:SetText(self.emptyText or L["Nothing here yet."])
      self.empty:Show()
    elseif self.empty then
      self.empty:Hide()
    end
  end
  function list:SetData(rows) self.data = rows or {}; self:Refresh() end
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta) self.offset = math.max(0, self.offset - delta * 2); self:Refresh() end)
  list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
  return list
end

-- The map I am on right now (nil inside most instances and before the game knows).
local function bestMap()
  if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
  local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
  if ok and type(id) == "number" and not Util.IsSecret(id) then return id end
end

-- A zone map's picture: the game cuts it into square tiles, listed row by row.
local function artFor(mapID)
  if type(mapID) ~= "number" or not (C_Map and C_Map.GetMapArtLayerTextures) then return nil end
  local ok, ids = pcall(C_Map.GetMapArtLayerTextures, mapID, 1)
  if not ok or type(ids) ~= "table" or not ids[1] then return nil end
  local art = { ids = ids, w = ART_W, h = ART_H, tw = ART_TILE, th = ART_TILE }
  if C_Map.GetMapArtLayers then
    local okL, layers = pcall(C_Map.GetMapArtLayers, mapID)
    local l = okL and type(layers) == "table" and layers[1]
    if type(l) == "table" and type(l.layerWidth) == "number" and type(l.layerHeight) == "number"
      and type(l.tileWidth) == "number" and type(l.tileHeight) == "number"
      and l.layerWidth > 0 and l.layerHeight > 0 and l.tileWidth > 0 and l.tileHeight > 0 then
      art.w, art.h, art.tw, art.th = l.layerWidth, l.layerHeight, l.tileWidth, l.tileHeight
    end
  end
  art.cols, art.rows = math.ceil(art.w / art.tw), math.ceil(art.h / art.th)
  art.count = math.min(#ids, art.cols * art.rows, 96)
  return art
end

---------------------------------------------------------------------------
-- Guild map: the framed map with pins, who is near you, where everyone is
---------------------------------------------------------------------------
local function mapTab(f)
  local MC = HSQ.MemberCard
  local skinned = HSQ.Skin and HSQ.Skin:Enabled()
  local RIM = skinned and 5 or 2 -- how far the map sits inside its frame
  local view                    -- the zone picked for the map (nil = where I am)
  local picked                  -- the name picked in "Near you"
  local shown = { pins = {} }   -- what the map shows now: mapID, art, cw, ch, pins, note
  local nearRows = {}

  local tiles = {
    tileTip(W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Online now"])),
    tileTip(W.StatTile(f, icon("pin", "INV_Misc_Map_01"), L["In your zone"])),
    tileTip(W.StatTile(f, icon("dungeon", "INV_Misc_Key_03"), L["In instances"])),
    tileTip(W.StatTile(f, icon("eye", "INV_Misc_Spyglass_02"), L["Sharing location"])),
  }

  -- the map: a card named after the zone, with the zone picker in its heading
  local mapCard = W.Card(f, L["Guild map"])
  local picker = W.Cycle(mapCard, 150, { { value = "", label = "Where I am" } }, function(v)
    view = v ~= "" and v or nil
    f:Refresh()
  end)
  picker:SetPoint("TOPRIGHT", mapCard, "TOPRIGHT", -10, -7)
  W.AttachHelp(picker, L["Zone"], L["Pick a zone where guildmates are right now to see it on the map."])
  mapCard.title:SetPoint("RIGHT", picker, "LEFT", -8, 0)
  mapCard.title:SetWordWrap(false)

  local box = CreateFrame("Frame", nil, mapCard.body) -- the picture frame
  local canvas = CreateFrame("Frame", nil, box)       -- the map itself, just inside it
  canvas:SetPoint("TOPLEFT", RIM, -RIM)
  canvas:SetPoint("BOTTOMRIGHT", -RIM, RIM)
  if canvas.SetClipsChildren then canvas:SetClipsChildren(true) end
  local ground = canvas:CreateTexture(nil, "BACKGROUND")
  ground:SetAllPoints()
  local blank = canvas:CreateTexture(nil, "ARTWORK")
  blank:SetSize(44, 44)
  blank:SetPoint("CENTER", 0, 26)
  blank:SetTexture(icon("compass", "INV_Misc_Map_01"))
  blank:SetAlpha(0.7)
  -- inside a dungeon or raid there is no map: its painting hangs there instead
  local painting = canvas:CreateTexture(nil, "ARTWORK", nil, 1)
  painting:SetAllPoints()
  painting:Hide()
  local artTiles = {}

  -- the frame is drawn over the map's edge: gold-trimmed in the Hearthsquare look
  local rim = CreateFrame("Frame", nil, box)
  rim:SetAllPoints()
  if skinned then
    HSQ.Skin:NineSlice(rim, "frame", 16, "BORDER", 0, true)
  else
    local edge = box:CreateTexture(nil, "BACKGROUND")
    edge:SetAllPoints()
    edge:SetColorTexture(Theme:Color("trim"))
  end

  -- a line of light text on a dark band, for when the map has nothing to show
  local band = CreateFrame("Frame", nil, box)
  if HSQ.Skin then HSQ.Skin:MarkDark(band) end
  local bandBg = band:CreateTexture(nil, "BACKGROUND")
  bandBg:SetAllPoints()
  bandBg:SetColorTexture(HSQ.Skin:Role("shade", 0.66))
  local bandText = W.Text(band, "", "GameFontHighlightSmall", "CENTER")
  bandText:SetPoint("CENTER", 0, 0)
  bandText:SetWordWrap(true)

  -- pins sit above everything (and keep the game's light text: the map is dark)
  local pinLayer = CreateFrame("Frame", nil, box)
  pinLayer:SetAllPoints(canvas)
  if HSQ.Skin then HSQ.Skin:MarkDark(pinLayer) end
  local level = canvas:GetFrameLevel()
  if type(level) == "number" then
    rim:SetFrameLevel(level + 1)
    band:SetFrameLevel(level + 2)
    pinLayer:SetFrameLevel(level + 3)
  end

  local function makePin(iconSize)
    local pin = CreateFrame("Button", nil, pinLayer)
    pin:SetSize(iconSize + 6, iconSize + 6)
    pin.ring = pin:CreateTexture(nil, "BACKGROUND")
    pin.ring:SetAllPoints()
    pin.ring:SetTexture(CIRCLE)
    pin.tex = pin:CreateTexture(nil, "ARTWORK")
    pin.tex:SetSize(iconSize, iconSize)
    pin.tex:SetPoint("CENTER", 0, 0)
    local hl = pin:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(CIRCLE)
    hl:SetVertexColor(1, 1, 1, 0.35)
    pin.label = W.Text(pin, "", "GameFontHighlightSmall", "CENTER")
    pin.label:SetPoint("TOP", pin, "BOTTOM", 0, -1)
    pin:SetScript("OnClick", function(self) if self.name then MC:Show(self.name) end end)
    pin:SetScript("OnEnter", function(self)
      local name = self.name
      if not name then return end
      local m = HSQ.Members:Get(name)
      local r, g, b = classRGB(m and m.class)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(name, r or 1, g or 0.82, b or 0)
      if m then
        local who = levelClass(m)
        if who ~= "" then GameTooltip:AddLine(who, 1, 1, 1) end
        if m.rankName then GameTooltip:AddLine(m.rankName, 1, 1, 1) end
      end
      if self.zone then GameTooltip:AddLine(self.zone, 0.8, 0.8, 0.8) end
      GameTooltip:AddLine(L["Click to open their page."], 0.6, 0.6, 0.6)
      GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return pin
  end
  local pins = {}
  -- my own spot: larger, ringed in gold, and labelled
  local mePin = makePin(22)
  mePin.ring:SetVertexColor(1, 0.82, 0.2) -- fixed color: the gold ring of my own pin on the map
  mePin.label:SetText(L["You"])
  -- (above my pin: a guildmate standing on the same spot has their name under theirs, and "You" sat on top of it)
  mePin.label:ClearAllPoints()
  mePin.label:SetPoint("BOTTOM", mePin, "TOP", 0, 1)
  if type(level) == "number" then mePin:SetFrameLevel(level + 6) end
  mePin:Hide()

  local function placeMe()
    local m, x, y = Map:MyPosition()
    if m and (Util.IsSecret(x) or Util.IsSecret(y)) then m = nil end
    if m and m == shown.mapID and shown.cw then
      local me = HSQ.Members.me
      local mine = me and HSQ.Members:Get(me)
      mePin.name, mePin.zone = me, mine and mine.zone or nil
      MC.ClassIcon(mePin.tex, mine and mine.class)
      mePin:ClearAllPoints()
      mePin:SetPoint("CENTER", pinLayer, "TOPLEFT", x * shown.cw, -y * shown.ch)
      mePin:Show()
    else
      mePin:Hide()
    end
  end

  local function placePins()
    local cw, ch = shown.cw, shown.ch
    if not cw then return end
    local list = shown.pins
    local labels = #list <= 12 -- names under the pins while they have room
    for i, p in ipairs(list) do
      local pin = pins[i]
      if not pin then pin = makePin(18); pins[i] = pin end
      pin.name, pin.zone = p.name, p.zone
      MC.ClassIcon(pin.tex, p.class)
      local r, g, b = classRGB(p.class)
      pin.ring:SetVertexColor(r or 0.9, g or 0.9, b or 0.9)
      pin.label:SetText(labels and p.name or "")
      pin:ClearAllPoints()
      pin:SetPoint("CENTER", pinLayer, "TOPLEFT", p.x * cw, -p.y * ch)
      pin:Show()
    end
    for i = #list + 1, #pins do pins[i]:Hide() end
    placeMe()
  end

  -- Load a map's picture (only when the map changes; tried again while the game has none to give).
  local function setMap(mapID)
    if mapID == shown.mapID and shown.art then return end
    shown.mapID = mapID
    local art = artFor(mapID)
    shown.art = art
    local n = art and art.count or 0
    for i = 1, n do
      local tex = artTiles[i]
      if not tex then tex = canvas:CreateTexture(nil, "BACKGROUND", nil, 1); artTiles[i] = tex end
      tex:SetTexture(art.ids[i])
    end
    for i = n + 1, #artTiles do artTiles[i]:Hide() end
    if art then ground:SetColorTexture(HSQ.Skin:Role("void")) else ground:SetColorTexture(0.30, 0.20, 0.09, 0.55) end -- fixed color: map ground when the painted map is missing
    blank:SetShown(not art)
  end

  -- The painting of the place I am in, when there is no map to show.
  local function placePainting(inside)
    if shown.art or view or not (inside and HSQ.Skin) then return nil end
    local name, _, map = HSQ.Atlas:Current()
    return name and HSQ.Skin:PlacePlate(map, name) or nil
  end

  -- Fit the frame to the map's own shape inside the card, then the tiles, the band and the pins.
  local function arrange(bw, bh)
    local art = shown.art
    local aspect = art and (art.w / art.h) or (ART_W / ART_H)
    local mw = math.max(60, bw)
    local mh = mw / aspect
    local room = math.max(60, bh - NOTE_H)
    if mh > room then mh = room; mw = mh * aspect end
    mw, mh = math.floor(mw), math.floor(mh)
    put(box, mapCard.body, math.floor((bw - mw) / 2), 0, mw, mh)
    local cw, ch = mw - 2 * RIM, mh - 2 * RIM
    shown.cw, shown.ch = cw, ch
    if art then
      local sx, sy = cw / art.w, ch / art.h
      for i = 1, art.count do
        local tex = artTiles[i]
        local col, row = (i - 1) % art.cols, math.floor((i - 1) / art.cols)
        tex:ClearAllPoints()
        tex:SetPoint("TOPLEFT", canvas, "TOPLEFT", col * art.tw * sx, -row * art.th * sy)
        tex:SetSize(art.tw * sx, art.th * sy)
        tex:Show()
      end
    end
    painting:SetShown(shown.painting ~= nil)
    blank:SetShown(not art and not shown.painting)
    if shown.painting then HSQ.Skin:FitPlate(painting, shown.painting, cw, ch) end
    -- the band: along the bottom of a map, in the middle of an empty frame
    band:SetShown(shown.note ~= nil)
    if shown.note then
      bandText:SetWidth(math.max(40, cw - 24))
      bandText:SetText(shown.note)
      local th = bandText:GetStringHeight()
      band:ClearAllPoints()
      band:SetHeight((type(th) == "number" and th or 24) + 12)
      if art or shown.painting then
        band:SetPoint("BOTTOMLEFT", canvas, "BOTTOMLEFT", 0, 0)
        band:SetPoint("BOTTOMRIGHT", canvas, "BOTTOMRIGHT", 0, 0)
      else
        band:SetPoint("LEFT", canvas, "LEFT", 0, -22)
        band:SetPoint("RIGHT", canvas, "RIGHT", 0, -22)
      end
    end
    placePins()
  end

  local note = W.Text(mapCard.body, "", "GameFontDisableSmall")
  note:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 2, -6)
  note:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", -2, -6)
  note:SetWordWrap(true)
  note:SetJustifyH("LEFT")
  if note.SetMaxLines then note:SetMaxLines(2) end

  -- near you: pick someone, then whisper or invite them
  local near = W.Card(f, L["Near you"])
  local nearZone = W.Text(near, "", "GameFontDisableSmall", "RIGHT")
  nearZone:SetPoint("TOPRIGHT", near, "TOPRIGHT", -14, -14)
  nearZone:SetPoint("LEFT", near.title, "RIGHT", 8, 0)
  nearZone:SetWordWrap(false)
  local nearList = W.RichList(near.body, 36)
  nearList.rightWidth = 74
  nearList.emptyText = L["Nobody right now."]
  nearList.emptySketch = "spyglass"
  fill(nearList, near.body, 44)
  local whisper = W.Button(near.body, L["Whisper"], 100, function()
    if picked then Util.Whisper(picked) end
  end, "stone")
  whisper:SetPoint("BOTTOMLEFT", 0, 0)
  local invite = W.Button(near.body, L["Invite"], 100, function()
    if picked then HSQ.Officer:Invite(picked, false) end
  end, "stone")
  invite:SetPoint("LEFT", whisper, "RIGHT", 6, 0)
  W.AttachHelp(invite, L["Invite"], L["Writes the invite in your chat box. Press Enter to send it."])

  -- where everyone is: one row a zone, most guildmates first
  local where = W.Card(f, L["Where everyone is"])
  local zoneList = meterList(where.body, 26)
  zoneList.emptyText = L["Nobody right now."]
  fill(zoneList, where.body)

  f.parts = { picker = picker, pins = pins, mePin = mePin, near = nearList, zones = zoneList, whisper = whisper, invite = invite }
  HSQ.Help:Anchor("watchtower.map.tiles", tiles[1], tiles[4])
  HSQ.Help:Anchor("watchtower.map.picker", picker)
  HSQ.Help:Anchor("watchtower.map.box", box)
  HSQ.Help:Anchor("watchtower.map.near", near)
  HSQ.Help:Anchor("watchtower.map.whisper", whisper)
  HSQ.Help:Anchor("watchtower.map.zones", where)

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local ch = h - top
    -- the map card is as wide as its map wants, and always leaves the lists their room
    local ideal = (ch - 46 - NOTE_H) * (ART_W / ART_H) + 24
    local leftW = math.floor(math.max(w * 0.5, math.min(ideal, w * 0.66, w - GAP - 250)))
    local x, rightW = leftW + GAP, w - leftW - GAP
    put(mapCard, f, 0, top, leftW, ch)
    arrange(leftW - 24, ch - 46)
    local nearH = math.floor((ch - GAP) * 0.55)
    zoneList.meterWidth = math.max(56, math.min(120, math.floor((rightW - 24) * 0.3)))
    put(near, f, x, top, rightW, nearH)
    put(where, f, x, top + nearH + GAP, rightW, ch - nearH - GAP)
    local half = math.max(40, math.floor((rightW - 24 - 6) / 2))
    whisper:SetWidth(half); invite:SetWidth(half)
    fitEmpty(nearList, rightW - 24, true)
    fitEmpty(zoneList, rightW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  local function markNear()
    for _, row in ipairs(nearRows) do row.selected = row.name == picked end
    whisper:SetEnabledWhy(picked ~= nil, L["Pick someone from the list first."])
    invite:SetEnabledWhy(picked ~= nil, L["Pick someone from the list first."])
    -- grey until a row is picked (the dimmed plate alone still looks bright on red)
    whisper:SetAlpha(picked ~= nil and 1 or 0.45)
    invite:SetAlpha(picked ~= nil and 1 or 0.45)
  end

  function f:Refresh()
    local c = census()
    local me = HSQ.Members.me

    -- which map: the picked zone's, or the one I am on
    local mapID, title, inside
    if view then
      mapID, title, inside = Map:MapForZone(view), view, Map:PlaceKind(view) ~= nil
    else
      mapID = bestMap()
      title = Map:MapName(mapID) or c.myZone or L["Guild map"]
      inside = IsInInstance and IsInInstance() and true or false
    end
    setMap(mapID)
    shown.painting = placePainting(inside)

    -- guildmates' positions (never of someone who asked for privacy)
    local spots, sharing = {}, 0
    for _, p in ipairs(Map:Positions()) do
      if p.name ~= me and not hidden(p.name) then
        spots[p.name] = p
        sharing = sharing + 1
      end
    end
    shown.pins = {}
    if mapID then
      for name, p in pairs(spots) do
        if p.m == mapID then
          local m = HSQ.Members:Get(name)
          shown.pins[#shown.pins + 1] = { name = name, x = p.x, y = p.y, class = m and m.class, zone = m and m.zone }
        end
      end
      table.sort(shown.pins, function(a, b) return a.name < b.name end)
    end
    if inside then shown.note = L["Guildmates inside dungeons and raids are not shown on the map."]
    elseif not mapID then shown.note = L["There is no map to show for this place."]
    elseif #shown.pins == 0 then
      shown.note = L["No guildmates are sharing a position here right now. Positions show for guildmates with Hearthsquare who share their location, outside instances."]
    else shown.note = nil end
    layout()
    mapCard:SetTitle(title)

    -- the zone picker: where guildmates are right now, most first (only places that have a map:
    -- dungeons and raids don't)
    local opts = { { value = "", label = "Where I am" } }
    for _, z in ipairs(c.zones) do
      if not z.kind and Map:MapForZone(z.zone) then
        opts[#opts + 1] = { value = z.zone, label = string.format("%s (%d)", z.zone, #z.members) }
      end
    end
    picker:SetOptions(opts)
    picker:SetValue(view or "")

    local other = Map:OtherAddon()
    if other then note:SetText(string.format(L["Guild map provided by %s: Hearthsquare's own location sharing is off so they don't clash."], other))
    elseif not HSQ.Privacy:Allows("location") then note:SetText(L["You're not sharing your location (Privacy settings)."])
    else note:SetText(L["Positions are shared only inside the guild, never in instances."]) end

    -- tiles
    tiles[1]:Set(string.format("%d / %d", #c.online, c.total))
    tiles[1].tipTitle = string.format(L["%d members, %d online"], c.total, #c.online)
    tiles[1].tipBody = c.mobile > 0 and (L["Mobile app"] .. ": " .. c.mobile) or nil
    tiles[2]:Set(#c.near)
    tiles[2].tipTitle, tiles[2].tipBody = c.myZone, L["Guildmates in the same zone as you."]
    tiles[3]:Set(c.dungeons + c.raids)
    tiles[3].tipTitle = L["In instances"]
    tiles[3].tipBody = string.format(L["%d in dungeons, %d in raids"], c.dungeons, c.raids)
    tiles[4]:Set(sharing, c.private > 0 and string.format(L["Sharing, %d private"], c.private) or L["Sharing location"])
    tiles[4].tipTitle = L["Sharing location"]
    tiles[4].tipBody = L["Guildmates whose position the map can show right now."]
      .. (c.private > 0 and ("\n" .. string.format(L["%d asked to keep their location private."], c.private)) or "")

    -- near you: closest first when the map knows how far
    local myMap, myX, myY = Map:MyPosition()
    if myMap and (Util.IsSecret(myX) or Util.IsSecret(myY)) then myMap = nil end
    nearZone:SetText(c.myZone or "")
    local stillThere = false
    nearRows = {}
    for _, m in ipairs(c.near) do
      local name = m.name
      local p = myMap and spots[name]
      local yards = p and p.m == myMap and Map:Distance(myMap, myX, myY, p.x, p.y) or nil
      if name == picked then stillThere = true end
      nearRows[#nearRows + 1] = memberRow(m, {
        name = name, yards = yards,
        line = levelClass(m) .. DOT .. m.zone,
        right = yards and string.format(L["%d yd"], math.floor(yards + 0.5)) or L["Same zone"],
        tooltip = { title = name, body = L["Click to pick. Click again to open their page."] },
        onClick = function()
          if picked == name then MC:Show(name) return end
          picked = name
          markNear()
          nearList:Refresh()
        end,
      })
    end
    table.sort(nearRows, function(a, b)
      if (a.yards ~= nil) ~= (b.yards ~= nil) then return a.yards ~= nil end
      if a.yards and a.yards ~= b.yards then return a.yards < b.yards end
      return a.name < b.name
    end)
    if not stillThere then picked = nil end
    markNear()
    nearList:SetData(nearRows)
    fitEmpty(nearList, nearList:GetWidth(), true)

    -- where everyone is
    local rows = {}
    local showing = view or c.myZone
    for _, z in ipairs(c.zones) do
      local names = {}
      for i, m in ipairs(z.members) do
        if i > 15 then names[#names + 1] = "..." break end
        names[#names + 1] = m.name
      end
      local zone = z.zone
      rows[#rows + 1] = {
        icon = z.kind and icon("dungeon", "INV_Misc_Key_03") or icon("map", "INV_Misc_Map_01"),
        title = zone, count = #z.members, selected = zone == showing,
        tooltip = { title = zone, body = table.concat(names, ", ")
          .. (z.kind and "" or ("\n" .. L["Click to show this zone on the map."])) },
        onClick = function() view = zone; f:Refresh() end,
      }
    end
    if c.private > 0 then
      rows[#rows + 1] = { icon = icon("padlock", "INV_Misc_Key_03"), title = L["Keeping their location private"], count = c.private, muted = true,
        tooltip = { title = L["Keeping their location private"], body = L["These guildmates asked Hearthsquare not to show where they are."] } }
    end
    -- the mobile app is not a place: its own line, last, with a phone mark
    if c.mobile > 0 then
      rows[#rows + 1] = { icon = icon("phone", "INV_Misc_Note_01"), title = L["Mobile app"], count = c.mobile, muted = true,
        tooltip = { title = L["Mobile app"], body = L["Guildmates online through the Blizzard mobile app. They are not in any zone."] } }
    end
    zoneList:SetData(rows)
    fitEmpty(zoneList, zoneList:GetWidth())
  end

  -- my own marker follows me while the page is open (and the map follows me into a new zone)
  local waited = 0
  pinLayer:SetScript("OnUpdate", function(_, elapsed)
    waited = waited + (type(elapsed) == "number" and elapsed or 0)
    if waited < 1 then return end
    waited = 0
    if not view and bestMap() ~= shown.mapID then f:Refresh() else placeMe() end
  end)
end

---------------------------------------------------------------------------
-- Roll call: everyone online, with where they are and what they are up to
---------------------------------------------------------------------------
-- a small phone picture in front of "Mobile app" (nothing when the art is missing)
local function phoneMark()
  local p = HSQ.Skin and HSQ.Skin:IconPath("phone")
  return p and ("|T" .. p .. ":14|t ") or ""
end

local ROLL_SORTS = { { value = "zone", label = "Sort: zone" }, { value = "name", label = "Sort: name" },
  { value = "level", label = "Sort: level" }, { value = "rank", label = "Sort: rank" } }

local function rollTab(f)
  local sort, query, onlyClass = "zone", "", nil

  local search = W.SearchBox(f, 220, L["Search name, zone or note"], function(text)
    query = (text or ""):lower()
    if f.Refresh then f:Refresh() end
  end)
  search:SetPoint("TOPLEFT", 0, 0)
  local sortBtn = W.Cycle(f, 150, ROLL_SORTS, function(v) sort = v; f:Refresh() end)
  sortBtn:SetPoint("LEFT", search, "RIGHT", 8, 0)

  local tiles = {
    tileTip(W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Online now"])),
    W.StatTile(f, icon("map", "INV_Misc_Map_01"), L["Different zones"]),
    tileTip(W.StatTile(f, icon("hourglass", "INV_Misc_PocketWatch_01"), L["Away"])),
    tileTip(W.StatTile(f, icon("calendar", "INV_Misc_Note_01"), L["Plans for today"])),
    tileTip(W.StatTile(f, icon("dungeon", "INV_Misc_Key_03"), L["In a dungeon or raid"])),
    tileTip(W.StatTile(f, icon("castlegate", "INV_Misc_Map_01"), L["In a city"])),
  }
  tiles[5].tipTitle, tiles[5].tipBody = L["In a dungeon or raid"], L["Guildmates inside a dungeon or a raid right now."]
  tiles[6].tipTitle, tiles[6].tipBody = L["In a city"], L["Guildmates in a capital city right now."]
  tiles[3].tipTitle, tiles[3].tipBody = L["Away"], L["Guildmates marked away or busy in the game."]
  tiles[4].tipTitle, tiles[4].tipBody = L["Plans for today"], L["Online guildmates who wrote down what they want to do today (Adventurers' Gate)."]

  local card = W.Card(f, L["Who's around"])
  local list = W.RichList(card.body, 36)
  list.rightWidth = 150
  list.emptyText = L["Nobody matches."]
  fill(list, card.body)

  local classes = W.Card(f, L["Classes"])
  local classList = meterList(classes.body, 26)
  fill(classList, classes.body)
  f.parts = { list = list, classes = classList, search = search, sort = sortBtn, tiles = tiles }
  HSQ.Help:Anchor("watchtower.roll.search", search)
  HSQ.Help:Anchor("watchtower.roll.sort", sortBtn)
  HSQ.Help:Anchor("watchtower.roll.tiles", tiles[1], tiles[6])
  HSQ.Help:Anchor("watchtower.roll.list", card)
  HSQ.Help:Anchor("watchtower.roll.classes", classes)

  local banner = W.HallBanner(f, "watchtower", L["Where the guild is right now."])
  local function layout()
    local w, h = size(f)
    if not w then return end
    -- the painted banner on top; everything below moves down and the list gets shorter
    local used = banner:Place(w, h, 270)
    search:ClearAllPoints()
    search:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -used)
    local top = used + 24 + GAP
    -- six tiles in two rows of three: each is wide enough to read its whole label
    W.LayoutTiles(f, { tiles[1], tiles[2], tiles[3] }, GAP, top)
    W.LayoutTiles(f, { tiles[4], tiles[5], tiles[6] }, GAP, top + TILE_H + GAP)
    top = top + 2 * (TILE_H + GAP)
    local leftW = math.floor((w - GAP) * 0.64)
    local rightW = w - leftW - GAP
    classList.meterWidth = math.max(56, math.min(120, math.floor((rightW - 24) * 0.34)))
    put(card, f, 0, top, leftW, h - top)
    put(classes, f, leftW + GAP, top, rightW, h - top)
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local c = census()
    local plans = Finder:Plans()
    -- who is out in a group, and where (from guildmates who share their dungeon quests)
    local Quests = HSQ.Quests
    local out = Quests and Quests.People and Quests:People() or {}
    if Quests and Quests.AskGuild then Quests:AskGuild() end

    -- what each online member is up to: away or busy, their group, and today's first plan
    local planning = 0
    local rows, byClass, classOrder = {}, {}, {}
    for _, m in ipairs(c.online) do
      local name = m.name
      local doing = {}
      if m.status == 1 then doing[#doing + 1] = L["Away"] elseif m.status == 2 then doing[#doing + 1] = L["Busy"] end
      local group = type(out[name]) == "table" and out[name].group or nil
      if type(group) == "table" and type(group.size) == "number" and group.size > 1 then
        local here = type(out[name].here) == "string" and out[name].here or nil
        doing[#doing + 1] = here and string.format(L["In a group of %d in %s"], group.size, here)
          or string.format(L["In a group of %d"], group.size)
      end
      local plan = plans[name]
      local act = plan and not HSQ.Privacy:Asked(name, "plans") and type(plan.acts) == "table" and plan.acts[1]
      if act then
        planning = planning + 1
        doing[#doing + 1] = L[Finder.ACTIVITY_LABEL[act.kind] or "Today"] .. (act.what and (": " .. act.what) or "")
      end
      if m.class then
        local k = byClass[m.class]
        if not k then k = { class = m.class, count = 0 }; byClass[m.class] = k; classOrder[#classOrder + 1] = k end
        k.count = k.count + 1
      end
      local spot = whereText(m)
      local mobileOnly = m.mobile and not hidden(name)
      local hay = (name .. " " .. spot .. " " .. (m.note or "")):lower()
      if (not onlyClass or m.class == onlyClass) and (query == "" or hay:find(query, 1, true)) then
        local line = levelClass(m)
        if m.rankName then line = line .. (line ~= "" and DOT or "") .. m.rankName end
        if #doing > 0 then line = line .. DOT .. table.concat(doing, DOT) end
        rows[#rows + 1] = memberRow(m, {
          name = name, level = m.level or 0, rank = m.rank or 99,
          -- no zone sorts last, and the mobile app after those
          zone = mobileOnly and "\255\255" or ((hidden(name) or spot == "") and "\255" or spot),
          line = line, right = mobileOnly and (phoneMark() .. spot) or spot,
          onClick = function() HSQ.MemberCard:Show(name) end,
        })
      end
    end
    table.sort(rows, function(a, b)
      if sort == "level" and a.level ~= b.level then return a.level > b.level end
      if sort == "rank" and a.rank ~= b.rank then return a.rank < b.rank end
      if sort == "zone" and a.zone ~= b.zone then return a.zone < b.zone end
      return a.name < b.name
    end)
    list:SetData(rows)
    fitEmpty(list, list:GetWidth())

    tiles[1]:Set(string.format("%d / %d", #c.online, c.total))
    tiles[1].tipTitle = string.format(L["%d members, %d online"], c.total, #c.online)
    tiles[2]:Set(#c.zones)
    tiles[3]:Set(c.away)
    tiles[4]:Set(planning)
    tiles[5]:Set(c.dungeons + c.raids)
    tiles[6]:Set(c.cities)

    -- classes online: click one to see only that class
    table.sort(classOrder, function(a, b)
      if a.count ~= b.count then return a.count > b.count end
      return a.class < b.class
    end)
    local crows = {}
    for _, k in ipairs(classOrder) do
      local class = k.class
      local label = HSQ.Census and HSQ.Census.CLASS_LABEL[class]
      local r, g, b = classRGB(class)
      crows[#crows + 1] = {
        setIcon = function(tex) HSQ.MemberCard.ClassIcon(tex, class) end,
        title = label and L[label] or class, color = r and { r, g, b } or nil, count = k.count,
        selected = class == onlyClass,
        tooltip = { title = label and L[label] or class, body = L["Click to show only this class. Click again to show everyone."] },
        onClick = function()
          if onlyClass == class then onlyClass = nil else onlyClass = class end
          f:Refresh()
        end,
      }
    end
    classList:SetData(crows)
  end
end

MainWindow:RegisterSection({
  id = "watchtower", order = 120, icon = "Interface\\Icons\\INV_Misc_Spyglass_02",
  label = "Watchtower", line = "Where guildmates are, and who's near you",
  build = function(body)
    W.TabbedSection(body, { { key = "map", label = "Guild map" }, { key = "roll", label = "Roll call" } },
      { map = mapTab, roll = rollTab }, { "ROSTER_UPDATED", "QUESTS_UPDATED" })
    -- the first line of the page: who sees my position, with a link to the setting
    local privacy = CreateFrame("Frame", nil, body)
    privacy:SetHeight(22)
    privacy:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
    privacy:SetPoint("RIGHT", body, "RIGHT", 0, 0)
    local privacyLink = W.Button(privacy, L["Privacy settings"], 130, function()
      if HSQ.MainWindow.OpenSettings then HSQ.MainWindow:OpenSettings("privacy") end
    end, "quiet")
    privacyLink:SetHeight(20)
    privacyLink:SetPoint("RIGHT", privacy, "RIGHT", 0, 0)
    local privacyText = W.Text(privacy, "", "GameFontDisableSmall")
    privacyText:SetPoint("LEFT", privacy, "LEFT", 2, 0)
    privacyText:SetPoint("RIGHT", privacyLink, "LEFT", -8, 0)
    privacyText:SetWordWrap(false)
    privacyText:SetJustifyH("LEFT")
    body.privacyLine, body.privacyLink = privacyText, privacyLink
    if W.Hall() then -- beside the two tabs, between the banners
      privacy:ClearAllPoints()
      privacy:SetPoint("TOPRIGHT", body, "TOPRIGHT", -54, -5)
      privacy:SetPoint("LEFT", body.tabs.buttons[2], "RIGHT", 14, 0)
      privacyText:SetWordWrap(true)
      if privacyText.SetMaxLines then privacyText:SetMaxLines(2) end
      privacyText:SetJustifyH("RIGHT")
    else
      body.tabs:ClearAllPoints()
      body.tabs:SetPoint("TOPLEFT", privacy, "BOTTOMLEFT", 0, -4)
      body.tabs:SetPoint("RIGHT", body, "RIGHT", 0, 0)
    end
    local tabsRefresh = body.Refresh
    body.Refresh = function()
      privacyText:SetText(HSQ.Privacy:Allows("location")
        and L["Guildmates can see where you are on the map. Never inside instances."]
        or L["You are not sharing your location. Guildmates cannot see you on the map."])
      tabsRefresh()
    end
    -- positions arrive in bursts, and privacy requests change what may be shown: one refresh for both
    local soon = Util.Throttle(function() if body:IsVisible() then body.Refresh() end end, 2)
    HSQ:On("MAP_UPDATED", soon)
    HSQ:On("PRIVACY_CHANGED", soon)
  end,
  onShow = function(body) body.Refresh() end,
})

---------------------------------------------------------------------------
-- Adventurers' Gate: who is doing what today and who wants company, the
-- group finder, your wishlist with the best runs for it, and the guild's
-- library of lists. Built from the same page parts as the Watchtower above.
---------------------------------------------------------------------------
local QUESTION = ICONS .. "INV_Misc_QuestionMark"
local ROLES = { "tank", "heal", "dps" }
local ROLE_OPTS = { { value = "dps", label = "Damage" }, { value = "tank", label = "Tank" }, { value = "heal", label = "Healer" } }
local ACTIVITY_ICON = { dungeon = ICONS .. "INV_Misc_Key_13", raid = ICONS .. "INV_Misc_Head_Dragon_01", quest = ICONS .. "INV_Misc_Book_09",
  craft = ICONS .. "Trade_BlackSmithing", pvp = ICONS .. "INV_BannerPVP_02", level = ICONS .. "Ability_Rogue_Sprint" }
local FORM_H = 120 -- Today's form: two rows of labelled dropdowns and a row of buttons
local KIND_ORDER, TIME_ORDER = {}, {}
for i, k in ipairs(Finder.ACTIVITIES) do KIND_ORDER[k] = i end
for i, t in ipairs(Finder.TIMES) do TIME_ORDER[t] = i end

-- Members who asked to keep their plans or wishlists private are never shown here.
local function plansPrivate(name) return name ~= HSQ.Members.me and HSQ.Privacy:Asked(name, "plans") end
local function wishPrivate(name) return name ~= HSQ.Members.me and HSQ.Privacy:Asked(name, "wishlists") end

-- Words typed by other players are shown as written: no color codes, pictures or links.
local function plain(text)
  if type(text) ~= "string" then return "" end
  return (text:gsub("|", "||"))
end

local function roleLabel(role)
  local key = type(role) == "string" and HSQ.Events.ROLE_LABEL[role]
  return key and L[key] or ""
end

local function activityLabel(kind) return L[Finder.ACTIVITY_LABEL[kind] or "Today"] end

local function timeLabel(when)
  local key = type(when) == "string" and Finder.TIME_LABEL[when]
  return key and L[key] or ""
end

-- The dungeon or raid a plan, a post or a wishlist source names (nil when the Loot Atlas doesn't know it).
local function placeOf(text)
  if type(text) ~= "string" or text == "" then return nil end
  return HSQ.Atlas:Instance(text) or HSQ.Atlas:FindInText(text)
end

-- A row's small wide picture: the place's painted plate when there is one, a band of its icon otherwise.
local function thumb(row, inst, fallback, h)
  h = h or 28
  local plate = inst and HSQ.Skin and HSQ.Skin:PlacePlate(inst.map, inst.name)
  local path = inst and HSQ.Atlas:Icon(inst) or fallback or QUESTION
  row.setIcon = function(tex)
    tex:SetSize(h * 2, h)
    if plate then
      HSQ.Skin:FitPlate(tex, plate, h * 2, h)
    else
      tex:SetTexture(path)
      tex:SetTexCoord(0.07, 0.93, 0.285, 0.715)
    end
  end
  return row
end

-- A row about a player: class icon (a plain picture for players the roster doesn't know).
-- colored = true also writes the title in their class color.
local function personRow(name, row, colored)
  local m = HSQ.Members:Get(name)
  local class = m and m.class
  row.name = name
  row.menuName = name -- right-click: the name menu
  row.title = row.title or name
  if class then
    row.setIcon = function(tex) HSQ.MemberCard.ClassIcon(tex, class) end
    local r, g, b = classRGB(class)
    if colored and r then row.color = { r, g, b } end
  else
    row.icon = icon("people", "INV_Misc_GroupNeedMore")
  end
  return row
end

-- A name in its class color, for use inside a line of text.
local function inkName(name)
  local m = HSQ.Members:Get(name)
  if not (m and m.class) then return plain(name) end
  return HSQ.MemberCard.ClassColor(m.class) .. name .. "|r"
end

-- "Gm, Lia, +3"
local function nameList(names, most, colored)
  local out = {}
  for i, n in ipairs(names) do
    if i > most then out[#out + 1] = "+" .. (#names - most) break end
    out[#out + 1] = colored and inkName(n) or n
  end
  return table.concat(out, ", ")
end

-- A line of names that fits its text field: as many entries as fit, then "+N more" for
-- the rest. A name is never cut in half. prefix comes first (and stays when nothing fits).
-- Without a measured width everything is listed.
local function fitList(fs, prefix, entries, sep)
  sep = sep or ", "
  local function build(n)
    local out = prefix .. table.concat(entries, sep, 1, n)
    if n < #entries then out = out .. (n > 0 and sep or "") .. string.format(L["+%d more"], #entries - n) end
    return out
  end
  local w = fs and fs.GetWidth and fs:GetWidth()
  local measure = fs and (fs.GetUnboundedStringWidth or fs.GetStringWidth)
  if type(w) ~= "number" or w < 10 or not measure then return build(#entries) end
  for n = #entries, 1, -1 do
    local text = build(n)
    fs:SetText(text)
    local tw = measure(fs)
    if type(tw) ~= "number" or tw <= w then return text end
  end
  -- not even one name with its "+N more": the first name and a short +N (the game ends it in "..." at worst)
  if #entries == 0 then return prefix end
  return prefix .. entries[1] .. (#entries > 1 and " +" .. (#entries - 1) or "")
end
HSQ.WorldFitList = fitList

local function qualityRGB(quality)
  local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  if c then return { c.r, c.g, c.b } end
end

-- A row about an item: its picture, its name in its quality color, and its tooltip on hover.
local function itemRow(id, row)
  local d = Items.Describe(id)
  local name, quality = d.name, d.quality
  if not name then
    local n, q = HSQ.Atlas.NameOf(id)
    name, quality = n, quality or q
  end
  row.id = id
  row.icon = d.icon or QUESTION
  row.title = name or ("item " .. id)
  row.color = qualityRGB(quality)
  row.link = d.link or ("item:" .. id)
  return row
end

local function oneLine(parent, font, justify)
  local fs = W.Text(parent, "", font or "GameFontHighlightSmall", justify)
  fs:SetWordWrap(false)
  return fs
end

-- Tab moves through a form's boxes in order.
local function tabOrder(...)
  local boxes = { ... }
  for i, box in ipairs(boxes) do
    local nextBox = boxes[i % #boxes + 1]
    box:SetScript("OnTabPressed", function() nextBox:SetFocus() end)
  end
end

-- How wide a piece of text is on screen (nil before the game has measured it).
local function textWidth(fs)
  local w = fs and fs.GetStringWidth and fs:GetStringWidth()
  if type(w) == "number" and w > 0 then return w end
end

-- A button as wide as its words need (other languages run longer than English), at least `least`.
local function fitButton(button, least)
  local w = textWidth(button.GetFontString and button:GetFontString())
  w = math.max(least, w and math.floor(w + 26) or least)
  button:SetWidth(w)
  return w
end

-- Buttons along the bottom of a card, left to right: items = { { button, width }, ... }. One that
-- doesn't fit starts a new row. Returns the height the rows take.
local function flowUp(parent, items, width)
  local rows, x = { {} }, 0
  for _, it in ipairs(items) do
    local w = math.min(it[2], math.max(40, width))
    if x > 0 and x + w > width then rows[#rows + 1] = {}; x = 0 end
    local row = rows[#rows]
    row[#row + 1] = { it[1], x, w }
    x = x + w + 6
  end
  for i, row in ipairs(rows) do
    for _, c in ipairs(row) do
      c[1]:ClearAllPoints()
      c[1]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", c[2], (#rows - i) * 30)
      c[1]:SetWidth(c[3])
    end
  end
  return #rows * 30
end

---------------------------------------------------------------------------
-- Today: what I am up to, who fits my plans, and what everyone else plans
---------------------------------------------------------------------------
local function plansTab(f, nav)
  local acts = {}
  local kind, place, time, role = "dungeon", "", "evening", "dps"
  local picking, roleSet = false, false -- picking: the place comes from the Loot Atlas's list
  local picked                          -- the guildmate picked in Matches
  local matchRows, wide = {}, {}

  local tiles = {
    W.StatTile(f, icon("calendar", "INV_Misc_Note_01"), L["Plans for today"]),
    tileTip(W.StatTile(f, icon("handshake", "INV_Misc_GroupNeedMore"), L["Matches for you"])),
    tileTip(W.StatTile(f, icon("people", "INV_Misc_GroupLooking"), L["Groups looking"])),
    tileTip(W.StatTile(f, icon("star", "INV_Misc_Note_01"), L["On your Wishlist"])),
  }
  tiles[2].tipTitle, tiles[2].tipBody = L["Matches for you"], L["Guildmates whose plans fit yours, or who want items from where you're going."]
  tiles[3].tipTitle, tiles[3].tipBody = L["Groups looking"], L["Click to open the group finder."]
  tiles[4].tipTitle, tiles[4].tipBody = L["On your Wishlist"], L["Click to open your Wishlist."]
  tiles[3]:SetScript("OnMouseUp", function() nav("finder") end)
  tiles[4]:SetScript("OnMouseUp", function() nav("wish") end)
  HSQ.Help:Anchor("gate.plans.tiles", tiles[1], tiles[4])

  -- the form, with my own plans beside it
  local form = W.Card(f, L["What are you up to today?"])
  HSQ.Help:Anchor("gate.plans.form", form)
  local formNote = oneLine(form, "GameFontDisableSmall", "RIGHT")
  formNote:SetPoint("TOPRIGHT", form, "TOPRIGHT", -14, -14)
  formNote:SetPoint("LEFT", form.title, "RIGHT", 8, 0)
  local b = form.body

  local kindOpts, timeOpts = {}, {}
  for _, k in ipairs(Finder.ACTIVITIES) do kindOpts[#kindOpts + 1] = { value = k, label = Finder.ACTIVITY_LABEL[k] } end
  for _, t in ipairs(Finder.TIMES) do timeOpts[#timeOpts + 1] = { value = t, label = Finder.TIME_LABEL[t] } end
  local what, placeBtn
  -- dungeons and raids are picked from the Loot Atlas; anything else is typed
  local function placeOptions()
    local opts = { { value = "", label = "Anywhere" } }
    if kind == "dungeon" or kind == "raid" then
      for _, inst in ipairs(HSQ.Atlas:Instances(kind)) do opts[#opts + 1] = { value = inst.name, label = HSQ.Atlas:DisplayName(inst) } end
    end
    return opts
  end
  local function updatePlace()
    local opts = placeOptions()
    picking = #opts > 1
    placeBtn:SetOptions(opts)
    if not picking then place = "" end
    placeBtn:SetValue(place or "")
    placeBtn:SetShown(picking)
    what:SetShown(not picking)
  end
  local kindBtn = W.Cycle(b, 110, kindOpts, function(v) kind = v; place = ""; updatePlace() end)
  W.Label(b, L["Activity"], kindBtn)
  what = W.EditBox(b, 140)
  if what.SetMaxBytes then what:SetMaxBytes(60) end -- the guild's records take 60
  W.Label(b, L["Where"], what)
  W.AttachHelp(what, L["Where"], L["The dungeon, raid or zone, e.g. Scholomance (optional)."])
  placeBtn = W.Dropdown(b, 140, { { value = "", label = "Anywhere" } }, function(v) place = v end)
  W.AttachHelp(placeBtn, L["Where"], L["Pick the dungeon or raid from the Loot Atlas."])
  local timeBtn = W.Cycle(b, 136, timeOpts, function(v) time = v end)
  timeBtn:SetValue("evening")
  W.Label(b, L["When"], timeBtn)
  local roleBtn = W.Cycle(b, 116, ROLE_OPTS, function(v) role = v end)
  W.Label(b, L["Your role"], roleBtn)
  local add = W.Button(b, L["Add plan"], 100, function()
    if #acts >= 6 then return end
    local wtext = picking and (place or "") or Util.Trim(what:GetText() or "")
    acts[#acts + 1] = { kind = kind, what = wtext ~= "" and wtext or nil, when = time }
    Finder:SetPlans(acts, role)
    what:SetText("")
    f:Refresh() -- show it right away (the guild's records announce changes a moment later)
  end, "crimson")
  HSQ.Help:Anchor("gate.plans.add", add)
  local clear = W.Button(b, L["Clear my plans"], 130, function()
    if #acts == 0 then return end
    W.Confirm("HSQ_CLEARPLANS", L["Clear all your plans for today?"], function()
      acts = {}
      Finder:SetPlans(acts, role)
      f:Refresh()
    end)
  end, "stone")
  local mine = W.RichList(b, 36)
  mine.rightWidth = 96
  mine.emptyText = L["No plans yet. Guildmates see your plans and Hearthsquare matches you up."]

  -- guildmates whose plans fit mine: pick one, then whisper or invite them
  local matches = W.Card(f, L["Matches"])
  HSQ.Help:Anchor("gate.plans.matches", matches)
  local invite = W.Button(matches, L["Invite"], 76, function()
    if picked then HSQ.Officer:Invite(picked, false) end
  end, "crimson")
  W.AttachHelp(invite, L["Invite"], L["Writes the invite in your chat box. Press Enter to send it."])
  local whisper = W.Button(matches, L["Whisper"], 84, function()
    if picked then Util.Whisper(picked) end
  end, "stone")
  matches.title:SetWordWrap(false)
  local matchList = W.RichList(matches.body, 36)
  matchList.rightWidth = 64
  matchList.emptyText = L["No matches yet. They appear as guildmates add plans and Wishlists."]

  -- everyone else's plans, one row an activity and place
  local all = W.Card(f, L["Everyone's plans today"])
  local allList = W.RichList(all.body, 36)
  allList.rightWidth = 96
  allList.emptyText = L["Nobody else has plans yet. Add yours and they may join you."]
  fill(allList, all.body)

  f.parts = { tiles = tiles, kind = kindBtn, what = what, place = placeBtn, time = timeBtn, role = roleBtn, add = add, clear = clear,
    mine = mine, matches = matchList, all = allList, whisper = whisper, invite = invite }

  local function fit()
    fitEmpty(mine, wide.mine, true)
    fitEmpty(matchList, wide.matches, true)
    fitEmpty(allList, wide.all, true)
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    -- the form card is as tall as its form, and grows with my plans while there is room
    local rowsWanted = math.max(3, math.min(6, #acts))
    local topH = math.max(46 + FORM_H, math.min(46 + 12 + rowsWanted * 36, math.floor((h - top) * 0.42)))
    put(form, f, 0, top, w, topH)
    local bw = w - 24
    -- the form takes half the card, or what its two buttons need; my plans get the rest
    local addW, clearW = fitButton(add, 90), fitButton(clear, 110)
    local formW = math.max(236, math.min(340, math.floor(bw * 0.5)))
    formW = math.max(formW, math.min(addW + 6 + clearW, bw - 160))
    local kindW, timeW = math.floor((formW - 6) * 0.44), math.floor((formW - 6) * 0.54)
    put(kindBtn, b, 0, 16, kindW, 24)
    put(what, b, kindW + 6, 16, formW - kindW - 6, 22)
    put(placeBtn, b, kindW + 6, 16, formW - kindW - 6, 24)
    put(timeBtn, b, 0, 62, timeW, 24)
    put(roleBtn, b, timeW + 6, 62, formW - timeW - 6, 24)
    put(add, b, 0, 96, addW, 24)
    put(clear, b, addW + 6, 96, math.min(clearW, formW - addW - 6), 24)
    mine:ClearAllPoints()
    mine:SetPoint("TOPLEFT", b, "TOPLEFT", formW + 14, 0)
    mine:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 12)
    local y = top + topH + GAP
    local leftW = math.floor((w - GAP) * 0.46)
    put(matches, f, 0, y, leftW, h - y)
    put(all, f, leftW + GAP, y, w - leftW - GAP, h - y)
    -- Whisper and Invite sit in the card's heading while they fit beside its title, else along the bottom
    local whisperW, inviteW = fitButton(whisper, 76), fitButton(invite, 76)
    local inHeading = 14 + (textWidth(matches.title) or 80) + 8 + whisperW + 6 + inviteW + 10 <= leftW
    whisper:ClearAllPoints(); invite:ClearAllPoints()
    if inHeading then
      invite:SetPoint("TOPRIGHT", matches, "TOPRIGHT", -10, -7)
      whisper:SetPoint("RIGHT", invite, "LEFT", -6, 0)
      matches.title:SetPoint("RIGHT", whisper, "LEFT", -8, 0)
      fill(matchList, matches.body)
    else
      local half = math.max(40, math.floor((leftW - 24 - 6) / 2))
      whisper:SetWidth(half); invite:SetWidth(half)
      whisper:SetPoint("BOTTOMLEFT", matches.body, "BOTTOMLEFT", 0, 0)
      invite:SetPoint("LEFT", whisper, "RIGHT", 6, 0)
      matches.title:SetPoint("RIGHT", matches, "RIGHT", -14, 0)
      fill(matchList, matches.body, 44)
    end
    wide.mine, wide.matches, wide.all = bw - formW - 14, leftW - 24, w - leftW - GAP - 24
    fit()
  end
  f:SetScript("OnSizeChanged", layout)

  local function mark()
    for _, r in ipairs(matchRows) do r.selected = r.name == picked end
    whisper:SetEnabledWhy(picked ~= nil, L["Pick someone from the list first."])
    invite:SetEnabledWhy(picked ~= nil, L["Pick someone from the list first."])
  end

  -- Guildmates who plan the same as me, or want items from where I'm going. Returns how many.
  local function fillMatches(plans)
    local found, people, stillThere = {}, 0, false
    matchRows = {}
    for i, m in ipairs(Finder:Matches()) do
      local act = m.act
      local low = (act.what or ""):lower()
      local where = act.what and plain(act.what) or activityLabel(act.kind)
      local here = {}
      local function rowFor(name, group)
        if not found[name] then found[name] = true; people = people + 1 end
        if name == picked then stillThere = true end
        local row = personRow(name, { order = i, group = group, line = "", right = "",
          tooltip = { title = name, body = L["Click to pick. Click again to open their page."] },
          onClick = function()
            if picked == name then HSQ.MemberCard:Show(name) return end
            picked = name
            mark()
            matchList:Refresh()
          end }, true)
        here[name] = row
        matchRows[#matchRows + 1] = row
        return row
      end
      for _, name in ipairs(m.together) do
        if not here[name] and not plansPrivate(name) then
          local p = plans[name]
          local theirs
          for _, a in ipairs(p and p.acts or {}) do
            if a.kind == act.kind and (low == "" or (a.what or ""):lower() == low) then theirs = a break end
          end
          local row = rowFor(name, 1)
          local spot = theirs and theirs.what and plain(theirs.what) or (act.what and where)
          row.line = activityLabel(act.kind) .. (spot and (": " .. spot) or "")
          local whenText = timeLabel(theirs and theirs.when)
          if whenText ~= "" then row.line = row.line .. DOT .. whenText end
          row.right = roleLabel(p and p.role)
        end
      end
      for _, wn in ipairs(m.wanters) do
        if not wishPrivate(wn.name) then
          local row = here[wn.name]
          local wants = string.format(L["Items wanted: %d, from %s"], wn.count, where)
          if row then
            row.line = row.line .. DOT .. wants
          else
            row = rowFor(wn.name, 2)
            row.line, row.right = wants, L["Wishlist"]
          end
          row.tooltip.body = string.format(L["%s wants items (%d) from %s. Ask them along?"], wn.name, wn.count, where) .. "\n" .. row.tooltip.body
        end
      end
    end
    table.sort(matchRows, function(x, y)
      if x.order ~= y.order then return x.order < y.order end
      if x.group ~= y.group then return x.group < y.group end
      return x.name < y.name
    end)
    if not stillThere then picked = nil end
    mark()
    matchList:SetData(matchRows)
    return people
  end

  -- Everyone else's plans, grouped by activity and place. Returns how many guildmates have plans.
  local function fillEveryone(plans, me)
    local groups, order, planners = {}, {}, 0
    for name, p in pairs(plans) do
      if name ~= me and not plansPrivate(name) and type(p.acts) == "table" then
        local any = false
        for _, a in ipairs(p.acts) do
          if type(a) == "table" and KIND_ORDER[a.kind] then
            any = true
            local key = a.kind .. "\1" .. (a.what or ""):lower()
            local g = groups[key]
            if not g then
              g = { kind = a.kind, what = a.what, people = {}, has = {} }
              groups[key] = g
              order[#order + 1] = g
            end
            if not g.has[name] then
              g.has[name] = true
              g.people[#g.people + 1] = { name = name, when = a.when, role = p.role }
            end
          end
        end
        if any then planners = planners + 1 end
      end
    end
    table.sort(order, function(x, y)
      if #x.people ~= #y.people then return #x.people > #y.people end
      if x.kind ~= y.kind then return KIND_ORDER[x.kind] < KIND_ORDER[y.kind] end
      return (x.what or "") < (y.what or "")
    end)
    local rows = {}
    for _, g in ipairs(order) do
      table.sort(g.people, function(x, y) return x.name < y.name end)
      local inst = placeOf(g.what)
      local names, tip, soonest = {}, {}, nil
      for _, p in ipairs(g.people) do
        names[#names + 1] = p.name
        local bits = { p.name }
        if roleLabel(p.role) ~= "" then bits[#bits + 1] = roleLabel(p.role) end
        if timeLabel(p.when) ~= "" then bits[#bits + 1] = timeLabel(p.when) end
        tip[#tip + 1] = table.concat(bits, DOT)
        local t = type(p.when) == "string" and TIME_ORDER[p.when]
        if t and (not soonest or t < soonest) then soonest = t end
      end
      tip[#tip + 1] = L["Click to put this plan in the form."]
      local spot = inst and HSQ.Atlas:DisplayName(inst) or (g.what and plain(g.what))
      local title = spot or activityLabel(g.kind)
      local when = soonest and Finder.TIMES[soonest]
      rows[#rows + 1] = thumb({
        title = #g.people > 1 and string.format("%s (%d)", title, #g.people) or title,
        line = (spot and (activityLabel(g.kind) .. DOT) or "") .. nameList(names, 8, true),
        right = timeLabel(when),
        tooltip = { title = title, body = table.concat(tip, "\n") },
        onClick = function()
          kind, place = g.kind, ""
          kindBtn:SetValue(kind)
          updatePlace()
          if picking then
            -- only places the Loot Atlas offers can be picked
            for _, want in ipairs({ g.what or "", inst and inst.name or "" }) do
              for _, o in ipairs(placeBtn.options) do
                if place == "" and want ~= "" and o.value == want then place = want end
              end
            end
            placeBtn:SetValue(place)
          else
            -- (words with color codes or pictures in them are not copied)
            what:SetText((g.what and not g.what:find("|", 1, true)) and g.what or "")
          end
          if when then time = when; timeBtn:SetValue(time) end
        end,
      }, inst, ACTIVITY_ICON[g.kind])
    end
    allList:SetData(rows)
    return planners
  end

  function f:Refresh()
    local me = HSQ.Members.me
    local plans = Finder:Plans()
    local own = plans[me]
    acts = own and Util.DeepCopy(own.acts) or {}
    if not roleSet then
      -- start from the role of my plans, else the role the guild knows me by
      roleSet = true
      local r = (own and own.role) or (me and HSQ.Census:RoleOf(me))
      if r == "tank" or r == "heal" or r == "dps" then role = r end
    end
    layout()
    updatePlace()
    roleBtn:SetValue(role)
    add:SetEnabled(#acts < 6)
    clear:SetEnabled(#acts > 0)
    formNote:SetText(HSQ.Privacy:Wants("plans") and "" or L["You're not sharing your plans (Privacy settings)."])

    local rows = {}
    for _, a in ipairs(acts) do
      local inst = placeOf(a.what)
      rows[#rows + 1] = thumb({
        title = inst and HSQ.Atlas:DisplayName(inst) or (a.what and plain(a.what)) or activityLabel(a.kind),
        line = activityLabel(a.kind) .. (own and roleLabel(own.role) ~= "" and (DOT .. roleLabel(own.role)) or ""),
        right = timeLabel(a.when),
      }, inst, ACTIVITY_ICON[a.kind])
    end
    mine:SetData(rows)

    local people = fillMatches(plans)
    local planners = fillEveryone(plans, me)
    fit()

    tiles[1]:Set(planners + (#acts > 0 and 1 or 0))
    tiles[2]:Set(people)
    tiles[3]:Set(#Finder:Posts())
    tiles[4]:Set(#Finder:Wishlist())
  end
end

---------------------------------------------------------------------------
-- Group finder: the board of groups looking, the picked group, and a form to post one
---------------------------------------------------------------------------
local function finderTab(f)
  local selectedId, selected -- the picked post
  local wide = {}

  local tiles = {
    W.StatTile(f, icon("people", "INV_Misc_GroupLooking"), L["Groups looking"]),
    W.StatTile(f, icon("shield", "INV_Shield_04"), L["Tanks wanted"]),
    W.StatTile(f, icon("cross", "Spell_Holy_Heal"), L["Healers wanted"]),
    W.StatTile(f, icon("swords", "INV_Sword_04"), L["Damage wanted"]),
  }

  HSQ.Help:Anchor("gate.finder.tiles", tiles[1], tiles[4])

  local board = W.Card(f, L["Looking for group"])
  HSQ.Help:Anchor("gate.finder.board", board)
  local list = W.RichList(board.body, 40)
  list.rightWidth = 56
  list.emptyText = L["No groups looking right now. Post one."]
  fill(list, board.body)

  -- the picked group
  local details = W.Card(f, L["Details"])
  HSQ.Help:Anchor("gate.finder.details", details)
  local d = details.body
  local pickIcon = d:CreateTexture(nil, "ARTWORK")
  pickIcon:SetSize(32, 32)
  pickIcon:SetPoint("TOPLEFT", 0, 0)
  local pickName = oneLine(d, "GameFontNormal")
  pickName:SetPoint("TOPLEFT", pickIcon, "TOPRIGHT", 8, -1)
  pickName:SetPoint("RIGHT", d, "RIGHT", 0, 0)
  local pickLine = oneLine(d, "GameFontDisableSmall")
  pickLine:SetPoint("BOTTOMLEFT", pickIcon, "BOTTOMRIGHT", 8, 2)
  pickLine:SetPoint("RIGHT", d, "RIGHT", 0, 0)
  local needs = oneLine(d, "GameFontHighlightSmall")
  needs:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -40)
  needs:SetPoint("RIGHT", d, "RIGHT", 0, 0)
  local note = oneLine(d, "GameFontHighlightSmall")
  note:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -56)
  note:SetPoint("RIGHT", d, "RIGHT", 0, 0)
  -- someone else's group: how asking works. My own group: who asked to join.
  local hint = W.Text(d, "", "GameFontDisableSmall")
  hint:SetWordWrap(true)
  hint:SetJustifyH("LEFT")
  hint:SetJustifyV("TOP")
  local askers = W.RichList(d, 36)
  askers.rightWidth = 4
  askers.emptyText = L["Nobody right now."]
  local join = W.Button(d, L["Ask to join"], 110, function()
    if selected then Finder:Join(selected, HSQ.Census:RoleOf(HSQ.Members.me)) end
  end, "crimson")
  HSQ.Help:Anchor("gate.finder.join", join)
  local whisper = W.Button(d, L["Whisper"], 90, function()
    if selected and selected.by ~= HSQ.Members.me then Util.Whisper(selected.by) end
  end, "stone")
  local close = W.Button(d, L["Close my post"], 130, function()
    if selected and selected.by == HSQ.Members.me then Finder:Close(selected.id) end
  end, "stone")

  -- post a group: what for, and how many of each role are still needed
  local post = W.Card(f, L["Post a group"])
  HSQ.Help:Anchor("gate.finder.post", post)
  local p = post.body
  local whatBox = W.EditBox(p, 200)
  whatBox:SetMaxLetters(60)
  W.Label(p, L["What for"], whatBox)
  W.AttachHelp(whatBox, L["What for"], L["The dungeon, raid or quest, e.g. Stockades."])
  local needBox = {}
  for _, r in ipairs(ROLES) do
    local e = W.EditBox(p, 52)
    e:SetNumeric(true)
    e:SetMaxLetters(2)
    W.Label(p, roleLabel(r), e)
    W.AttachHelp(e, roleLabel(r), L["How many you still need. Leave it empty for none."])
    needBox[r] = e
  end
  tabOrder(whatBox, needBox.tank, needBox.heal, needBox.dps)
  local postBtn = W.Button(p, L["Post"], 90, function()
    local text = Util.Trim(whatBox:GetText() or "")
    if text == "" then HSQ:Print(L["Say what the group is for first."]) return end
    local need = {}
    for _, r in ipairs(ROLES) do
      local n = tonumber((needBox[r]:GetText() or ""):match("%d+"))
      if n and n > 0 then need[r] = n end
      needBox[r]:SetText("")
    end
    whatBox:SetText("")
    whatBox:ClearFocus()
    local made = Finder:Post(text, need)
    if made then selectedId = made.id end
    f:Refresh()
  end, "crimson")

  local postNote = oneLine(p, "GameFontDisableSmall")
  postNote:SetPoint("LEFT", postBtn, "RIGHT", 12, 0)
  postNote:SetPoint("RIGHT", p, "RIGHT", 0, 0)
  postNote:SetText(L["Posts stay up for an hour, or until you close them."])

  f.parts = { tiles = tiles, list = list, askers = askers, join = join, whisper = whisper, close = close,
    what = whatBox, need = needBox, post = postBtn }

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local postH = 46 + 16 + 24
    local midH = h - top - postH - GAP
    local leftW = math.floor((w - GAP) * 0.58)
    put(board, f, 0, top, leftW, midH)
    put(details, f, leftW + GAP, top, w - leftW - GAP, midH)
    put(post, f, 0, h - postH, w, postH)
    -- the picked group's buttons: side by side while they fit, one above the other otherwise
    local dw = w - leftW - GAP - 24
    local lift = math.max(flowUp(d, { { join, fitButton(join, 100) }, { whisper, fitButton(whisper, 80) } }, dw),
      flowUp(d, { { close, fitButton(close, 110) } }, dw))
    hint:ClearAllPoints()
    hint:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -76)
    hint:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", 0, lift)
    askers:ClearAllPoints()
    askers:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -92)
    askers:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", 0, lift + 12)
    -- one row: what for, the three roles, the button
    local postW = fitButton(postBtn, 80)
    local whatW = math.max(80, math.min(460, w - 24 - 3 * 64 - 8 - postW))
    put(whatBox, p, 0, 16, whatW, 22)
    for i, r in ipairs(ROLES) do put(needBox[r], p, whatW + 8 + (i - 1) * 64, 16, 56, 22) end
    put(postBtn, p, whatW + 8 + 3 * 64, 15, postW, 24)
    postNote:SetShown(w - 24 - (whatW + 8 + 3 * 64 + postW) - 12 >= 150)
    wide.list, wide.askers = leftW - 24, dw
    fitEmpty(list, wide.list)
    fitEmpty(askers, wide.askers, true)
  end
  f:SetScript("OnSizeChanged", layout)

  -- "1 Tank, 2 Damage" (numbers come from other players: anything else is left out)
  local function needText(pst, want)
    local out = {}
    for _, r in ipairs(ROLES) do
      local n = type(pst.need) == "table" and tonumber(pst.need[r])
      if n and n > 0 then
        n = math.floor(n)
        out[#out + 1] = n .. " " .. roleLabel(r)
        if want then want[r] = want[r] + n end
      end
    end
    return table.concat(out, ", ")
  end

  local function showPicked(now)
    local me = HSQ.Members.me
    local pst = selected
    local own = pst ~= nil and pst.by == me
    join:SetShown(not own); whisper:SetShown(not own); close:SetShown(own)
    join:SetEnabled(pst ~= nil); whisper:SetEnabled(pst ~= nil)
    askers:SetShown(own)
    local how = L["Your role"] .. ": " .. roleLabel(HSQ.Census:RoleOf(me)) .. "\n"
      .. L["Ask to join and the leader gets a note with your role, and can invite you from it."]
    if not pst then
      pickIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
      pickIcon:SetTexture(icon("people", "INV_Misc_GroupLooking"))
      pickName:SetText(L["Nothing here yet."])
      pickLine:SetText("")
      needs:SetText(""); note:SetText(""); hint:SetText(how)
      return
    end
    local m = HSQ.Members:Get(pst.by)
    HSQ.MemberCard.ClassIcon(pickIcon, m and m.class)
    pickName:SetText(plain(pst.what))
    pickLine:SetText(L["Leader"] .. ": " .. inkName(pst.by) .. DOT .. L["Posted"] .. ": "
      .. string.format(L["%d min"], math.max(0, math.floor((now - pst.t) / 60))))
    local need = needText(pst)
    needs:SetText(need ~= "" and (L["Needs"] .. ": " .. need) or "")
    note:SetText(plain(pst.note))
    if own then
      hint:SetText(L["Asked to join"])
      local rows = {}
      for name, r in pairs(pst.joins) do
        rows[#rows + 1] = personRow(name, {
          line = roleLabel(r),
          tooltip = { title = L["Invite"], body = L["Writes the invite in your chat box. Press Enter to send it."] },
          onClick = function() HSQ.Officer:Invite(name, false) end,
        }, true)
      end
      table.sort(rows, function(x, y) return x.name < y.name end)
      askers:SetData(rows)
      fitEmpty(askers, wide.askers, true)
    else
      hint:SetText(how)
    end
  end

  function f:Refresh()
    layout()
    local now = Util.Now()
    local posts = Finder:Posts()
    selected = nil
    for _, pst in ipairs(posts) do if pst.id == selectedId then selected = pst end end
    if not selected then selected = posts[1]; selectedId = selected and selected.id or nil end
    local want = { tank = 0, heal = 0, dps = 0 }
    local rows = {}
    for _, pst in ipairs(posts) do
      local id = pst.id
      local need = needText(pst, want)
      local joins = 0
      for _ in pairs(pst.joins) do joins = joins + 1 end
      rows[#rows + 1] = personRow(pst.by, {
        title = plain(pst.what),
        line = inkName(pst.by) .. (need ~= "" and (DOT .. L["Needs"] .. ": " .. need) or "")
          .. (joins > 0 and string.format(L[" (%d asked)"], joins) or ""),
        right = string.format(L["%d min"], math.max(0, math.floor((now - pst.t) / 60))),
        selected = id == selectedId,
        onClick = function() selectedId = id; f:Refresh() end,
      })
    end
    list:SetData(rows)
    fitEmpty(list, wide.list)
    showPicked(now)
    tiles[1]:Set(#posts)
    tiles[2]:Set(want.tank)
    tiles[3]:Set(want.heal)
    tiles[4]:Set(want.dps)
  end
end

---------------------------------------------------------------------------
-- Wishlist: the items I am hoping for, and the best places to go for them
---------------------------------------------------------------------------
local function wishTab(f)
  local Lists = HSQ.Lists
  local selected -- the picked wishlist entry
  local rows, wide = {}, {}
  local current = Lists.WISH -- the list on show: the Wishlist, or one of my own loot lists
  local hasLists = false     -- the list picker only shows once I have lists of my own

  local tiles = {
    W.StatTile(f, icon("star", "INV_Misc_Note_01"), L["On your Wishlist"]),
    W.StatTile(f, icon("map", "INV_Misc_Map_01"), L["Places to go"]),
    tileTip(W.StatTile(f, icon("dungeon", "INV_Misc_Key_03"), L["Best runs for you"])),
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Want the same items"]),
  }

  HSQ.Help:Anchor("gate.wish.tiles", tiles[1], tiles[4])
  local card = W.Card(f, L["Your Wishlist"])
  HSQ.Help:Anchor("gate.wish.list", card)
  -- items picked in the Atlas go to the list on show here
  local atlas = W.Button(card, L["Choose from the Loot Atlas"], 196, function() Lists:SetTarget(current); HSQ.LootBrowser:Open() end, "crimson")
  HSQ.Help:Anchor("gate.wish.atlas", atlas)
  W.AttachHelp(atlas, L["Loot Atlas"], L["Browse every dungeon and raid, see what each boss drops, and add items to your Wishlist."])
  card.title:SetWordWrap(false)
  -- takes the heading's place once there is more than the Wishlist to choose from
  local picker = W.Cycle(card, 170, { { value = Lists.WISH, label = "Wishlist" } }, function(v)
    current = v
    selected = nil
    f:Refresh()
  end)
  picker:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -6)
  picker:Hide()
  W.AttachHelp(picker, L["List"], L["Your Wishlist, or one of your own loot lists. Make lists in the Loot Atlas under \"My loot lists\"."])
  local b = card.body
  local box
  local add = W.Button(b, L["Add"], 64, function()
    local links = Items.LinksIn(box:GetText())
    if #links == 0 then HSQ:Print(L["Shift-click an item."]) end
    for _, link in ipairs(links) do
      local ok, why = Lists:Add(current, link)
      if not ok and why then HSQ:Print(why) end
    end
    box:SetText("")
    f:Refresh()
  end, "stone")
  add:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, -15)
  box = W.LinkBox(b, 220)
  box:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -16)
  box:SetPoint("RIGHT", add, "LEFT", -6, 0)
  W.Label(b, L["Add to Wishlist"], box)
  W.AttachHelp(box, L["Add to Wishlist"], L["Click here, then shift-click an item (from chat, a tooltip or the loot list) and press Add."])
  local list = W.RichList(b, 40)
  list.rightWidth = 92
  list.emptyText = L["Your Wishlist is empty. Choose items from the Loot Atlas or shift-click them into the box above."]
  -- about the picked item: who else wants it, or where it drops
  local info = oneLine(b, "GameFontDisableSmall")
  local remove = W.Button(b, L["Remove"], 90, function()
    if selected then Lists:Remove(current, selected.id); selected = nil; f:Refresh() end
  end, "stone")
  local show = W.Button(b, L["Show in the Loot Atlas"], 170, function()
    local inst = selected and HSQ.Atlas:SourceOf(selected.id)
    HSQ.LootBrowser:Open({ inst = inst })
  end, "stone")

  local runs = W.Card(f, L["Best runs for you"])
  HSQ.Help:Anchor("gate.wish.runs", runs)
  local runList = W.RichList(runs.body, 40)
  runList.rightWidth = 52
  runList.emptyText = L["Add items to your Wishlist and the best places to go appear here."]
  fill(runList, runs.body)

  f.parts = { tiles = tiles, list = list, runs = runList, box = box, add = add, remove = remove, show = show, atlas = atlas, picker = picker }

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local leftW = math.floor((w - GAP) * 0.57)
    put(card, f, 0, top, leftW, h - top)
    put(runs, f, leftW + GAP, top, w - leftW - GAP, h - top)
    fitButton(add, 60)
    -- the Loot Atlas button sits in the card's heading while it fits beside the title,
    -- else it leads the buttons along the bottom
    local atlasW = fitButton(atlas, 150)
    local inHeading = 14 + (hasLists and 170 or (textWidth(card.title) or 110)) + 8 + atlasW + 10 <= leftW
    local buttons = { { remove, fitButton(remove, 80) }, { show, fitButton(show, 120) } }
    if inHeading then
      atlas:ClearAllPoints()
      atlas:SetPoint("TOPRIGHT", card, "TOPRIGHT", -10, -7)
      card.title:SetPoint("RIGHT", atlas, "LEFT", -8, 0)
    else
      table.insert(buttons, 1, { atlas, atlasW })
      card.title:SetPoint("RIGHT", card, "RIGHT", -14, 0)
    end
    local lift = flowUp(b, buttons, leftW - 24)
    info:ClearAllPoints()
    info:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 2, lift)
    info:SetPoint("RIGHT", b, "RIGHT", 0, 0)
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -46)
    list:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, lift + 28)
    wide.list, wide.runs = leftW - 24, w - leftW - GAP - 24
    fitEmpty(list, wide.list, true)
    fitEmpty(runList, wide.runs)
  end
  f:SetScript("OnSizeChanged", layout)

  -- Guildmates (who share their wishlists) with this item on theirs.
  local function othersWanting(id, me)
    local out = {}
    for _, n in ipairs(Finder:Wanters(id)) do
      if n ~= me and not wishPrivate(n) then out[#out + 1] = n end
    end
    return out
  end

  local function showPicked()
    local picked
    for _, r in ipairs(rows) do
      r.selected = selected ~= nil and r.id == selected.id
      if r.selected then picked = r end
    end
    remove:SetEnabledWhy(picked ~= nil, L["Pick an item first."])
    show:SetEnabledWhy(picked ~= nil, L["Pick an item first."])
    if picked and #picked.others > 0 then
      info:SetText(L["Also wanted by"] .. ": " .. nameList(picked.others, 6, true))
    elseif picked then
      info:SetText(picked.where)
    elseif current ~= Lists.WISH then
      info:SetText(L["Only you see this list."])
    else
      info:SetText(HSQ.Privacy:Wants("wishlists") and "" or L["You're not sharing your Wishlist (Privacy settings)."])
    end
  end

  function f:Refresh()
    -- the lists to choose from, and the one on show
    local all = Lists:All()
    hasLists = #all > 1
    local view = Lists:Get(current)
    if not view then current = Lists.WISH; view = Lists:Get(current) end
    local choices = {}
    for _, v in ipairs(all) do choices[#choices + 1] = { value = v.key, label = v.title } end
    picker.value = current
    picker:SetOptions(choices)
    picker:SetShown(hasLists)
    card.title:SetShown(not hasLists)
    local isWish = view.wish
    if box.label then box.label:SetText(isWish and L["Add to Wishlist"] or L["Add to this list"]) end
    list.emptyText = isWish and L["Your Wishlist is empty. Choose items from the Loot Atlas or shift-click them into the box above."]
      or L["This list is empty. Choose items from the Loot Atlas or shift-click them into the box above."]
    layout()
    local me = HSQ.Members.me
    local wishes = view.items
    local sharing, sharers, stillThere = {}, 0, false
    rows = {}
    for _, w in ipairs(wishes) do
      local others = othersWanting(w.id, me)
      for _, n in ipairs(others) do
        if not sharing[n] then sharing[n] = true; sharers = sharers + 1 end
      end
      local where = HSQ.Atlas:DropText(w.id) or w.src or ""
      -- on my own lists a collected item stays, marked
      if w.got and not isWish then where = L["collected"] .. (where ~= "" and DOT or "") .. where end
      if selected and selected.id == w.id then selected = w; stillThere = true end
      rows[#rows + 1] = itemRow(w.id, {
        others = others, where = where, line = where, right = nameList(others, 2),
        onClick = function() selected = w; showPicked(); list:Refresh() end,
      })
    end
    if not stillThere then selected = nil end
    showPicked()
    list:SetData(rows)
    fitEmpty(list, wide.list, true)

    -- best runs: the places with the most items I want, most first
    -- (for my own lists: the places with the most still to collect)
    local best
    if isWish then
      best = Finder:BestRuns()
    else
      best = {}
      for _, p in ipairs(Lists:Places(current)) do
        if p.zone ~= "" and p.left > 0 then best[#best + 1] = { zone = p.zone, count = p.left, others = {} } end
      end
    end
    table.sort(best, function(x, y)
      if x.count ~= y.count then return x.count > y.count end
      return x.zone < y.zone
    end)
    local runRows = {}
    for _, r in ipairs(best) do
      local zone = r.zone
      local inst = placeOf(zone)
      local others, items = {}, {}
      for _, n in ipairs(r.others) do if not wishPrivate(n) then others[#others + 1] = n end end
      for _, w in ipairs(wishes) do
        if (w.src or Finder:SourceOf(w.id)) == zone and (isWish or not w.got) then
          local d = Items.Describe(w.id)
          items[#items + 1] = d.name or HSQ.Atlas.NameOf(w.id, true) or ("item " .. w.id)
        end
      end
      local title = inst and HSQ.Atlas:DisplayName(inst) or plain(zone)
      local kindText = inst and (inst.raid and L["Raid"] or L["Dungeon"]) or ""
      r.title, r.items = title, items
      runRows[#runRows + 1] = thumb({
        title = title,
        line = kindText .. ((kindText ~= "" and #others > 0) and DOT or "") .. nameList(others, 4, true),
        right = HSQ.Util.Plural(r.count, L["1 item"], L["%d items"]),
        tooltip = { title = title, body = L["Items you want"] .. ": " .. table.concat(items, ", ")
          .. (#others > 0 and ("\n" .. L["Guildmates who want items there"] .. ": " .. table.concat(others, ", ")) or "")
          .. (inst and ("\n" .. L["Click to open this place in the Loot Atlas."]) or "") },
        onClick = function() if inst then HSQ.LootBrowser:Open({ inst = inst.name }) end end,
      }, inst, ACTIVITY_ICON.dungeon, 32)
    end
    runList:SetData(runRows)
    fitEmpty(runList, wide.runs)

    tiles[1]:Set(#wishes, isWish and L["On your Wishlist"] or L["On this list"])
    tiles[2]:Set(#best)
    local topRun = best[1]
    if topRun then
      tiles[3]:Set(HSQ.Util.Plural(topRun.count, L["1 item"], L["%d items"]), topRun.title)
      tiles[3].tipTitle, tiles[3].tipBody = topRun.title, L["Items you want"] .. ": " .. table.concat(topRun.items, ", ")
    else
      tiles[3]:Set("-", L["Best runs for you"])
      tiles[3].tipTitle = nil
    end
    tiles[4]:Set(sharers)
  end
end

---------------------------------------------------------------------------
-- Lists: the guild's library of published wishlists, and sharing my own
---------------------------------------------------------------------------
local SHARE_H = 46 + 16 + 24 + 6 + 16 + 24

-- "Priest" or "PRIEST" -> PRIEST, when the game has a class by that name.
local function classOf(text)
  if type(text) ~= "string" or text == "" then return nil end
  local key = (text:upper():gsub("%s", ""))
  local coords = _G.CLASS_ICON_TCOORDS
  if coords and coords[key] then return key end
  for file, label in pairs(HSQ.Census.CLASS_LABEL) do
    if label == text or L[label] == text then return file end
  end
end

local function listsTab(f)
  local selectedId, selected -- the picked list
  local lastCode = ""
  local wide = {}

  local library = W.Card(f, L["Guild library"])
  HSQ.Help:Anchor("gate.lists.library", library)
  local list = W.RichList(library.body, 40)
  list.rightWidth = 64
  list.emptyText = L["No lists in the guild library yet. Publish your Wishlist as one."]
  fill(list, library.body)

  -- the picked list: its items, and the button to make it mine
  local details = W.Card(f, L["Details"])
  HSQ.Help:Anchor("gate.lists.details", details)
  details.title:SetPoint("RIGHT", details, "RIGHT", -14, 0)
  details.title:SetWordWrap(false)
  local d = details.body
  local sub = oneLine(d, "GameFontDisableSmall")
  sub:SetPoint("TOPLEFT", d, "TOPLEFT", 2, 0)
  sub:SetPoint("RIGHT", d, "RIGHT", 0, 0)
  local items = W.RichList(d, 36)
  items.rightWidth = 4
  items:SetPoint("TOPLEFT", d, "TOPLEFT", 0, -18)
  items:SetPoint("BOTTOMRIGHT", d, "BOTTOMRIGHT", 0, 42)
  local use = W.Button(d, L["Use this list"], 130, function()
    local l = selected
    if l then
      W.Confirm("HSQ_USELIST", string.format(L["Replace your Wishlist with \"%s\"?"], plain(l.title)), function()
        Finder:UseList(l.items)
        f:Refresh()
      end)
    end
  end, "crimson")
  use:SetPoint("BOTTOMLEFT", 0, 0)
  -- keep a library list beside my Wishlist instead of replacing it
  HSQ.Help:Anchor("gate.lists.use", use)
  local keep = W.Button(d, L["Save as my own list"], 150, function()
    local l = selected
    if not l then return end
    local key, why = HSQ.Lists:CreateNamed(plain(l.title), l.items)
    if key then HSQ:Print(string.format(L["Saved as your own list: %s"], HSQ.Lists:Get(key).title)) elseif why then HSQ:Print(why) end
  end, "stone")
  keep:SetPoint("LEFT", use, "RIGHT", 6, 0)
  W.AttachHelp(keep, L["Save as my own list"], L["Copies this list to your own loot lists. Your Wishlist stays as it is. Find the copy in the Loot Atlas under \"My loot lists\"."])

  -- my own wishlist: into the library under a title, or to a friend as a code
  local share = W.Card(f, L["Share your Wishlist"])
  HSQ.Help:Anchor("gate.lists.share", share)
  local s = share.body
  local titleBox
  local publish = W.Button(s, L["Publish"], 100, function()
    local title = Util.Trim(titleBox:GetText() or "")
    if title == "" then HSQ:Print(L["Give your list a name first."]) return end
    Finder:Publish(title)
    titleBox:SetText("")
    titleBox:ClearFocus()
    f:Refresh()
  end, "stone")
  publish:SetPoint("TOPRIGHT", s, "TOPRIGHT", 0, -15)
  titleBox = W.EditBox(s, 120)
  if titleBox.SetMaxBytes then titleBox:SetMaxBytes(60) end -- the guild's records take 60
  titleBox:SetPoint("TOPLEFT", s, "TOPLEFT", 0, -16)
  titleBox:SetPoint("RIGHT", publish, "LEFT", -6, 0)
  W.Label(s, L["Title"], titleBox)
  W.AttachHelp(titleBox, L["Title"], L["The name of your list in the guild library, e.g. \"Protection Warrior pre-raid\"."])
  local codeBox
  local loadBtn = W.Button(s, L["Load"], 90, function()
    local loaded, title = Finder.ImportCode(codeBox:GetText())
    if not loaded then HSQ:Print(L["That isn't a list code."]) return end
    W.Confirm("HSQ_USELIST", string.format(L["Replace your Wishlist with \"%s\"?"], plain(title or L["Wishlist"])), function()
      Finder:UseList(loaded)
      HSQ:Print(L["Wishlist loaded."])
      codeBox:SetText("")
      codeBox:ClearFocus()
      f:Refresh()
    end)
  end, "stone")
  loadBtn:SetPoint("TOPRIGHT", s, "TOPRIGHT", 0, -61)
  codeBox = W.EditBox(s, 120)
  codeBox:SetPoint("TOPLEFT", s, "TOPLEFT", 0, -62)
  codeBox:SetPoint("RIGHT", loadBtn, "LEFT", -6, 0)
  codeBox:HookScript("OnEditFocusGained", function(self) self:HighlightText() end)
  W.Label(s, L["Share or load a code"], codeBox)
  W.AttachHelp(codeBox, L["Share or load a code"], L["Copy this code to give your Wishlist to a friend, or paste a friend's code and press Load."])
  tabOrder(titleBox, codeBox)

  f.parts = { list = list, items = items, use = use, keep = keep, publish = publish, load = loadBtn, title = titleBox, code = codeBox }

  local function layout()
    local w, h = size(f)
    if not w then return end
    local leftW = math.floor((w - GAP) * 0.5)
    local libH = h - SHARE_H - GAP
    put(library, f, 0, 0, leftW, libH)
    put(share, f, 0, libH + GAP, leftW, SHARE_H)
    put(details, f, leftW + GAP, 0, w - leftW - GAP, h)
    -- buttons as wide as their words; the boxes beside them take what is left
    fitButton(publish, 90); fitButton(loadBtn, 70); fitButton(use, 110); fitButton(keep, 120)
    wide.list, wide.items = leftW - 24, w - leftW - GAP - 24
    fitEmpty(list, wide.list)
    fitEmpty(items, wide.items)
  end
  f:SetScript("OnSizeChanged", layout)

  local function showPicked()
    local l = selected
    use:SetEnabled(l ~= nil)
    keep:SetEnabled(l ~= nil)
    local rows = {}
    if l then
      details:SetTitle(plain(l.title))
      local bits = {}
      local spec = plain(l.class) .. ((type(l.spec) == "string" and l.spec ~= "") and (" " .. plain(l.spec)) or "")
      if spec ~= "" then bits[#bits + 1] = spec end
      bits[#bits + 1] = L["By"] .. ": " .. inkName(l.by)
      bits[#bits + 1] = HSQ.Util.Plural(#l.items, L["1 item"], L["%d items"])
      sub:SetText(table.concat(bits, DOT))
      for _, x in ipairs(l.items) do
        local id = type(x) == "table" and x.id or x
        if type(id) == "number" then
          local where = HSQ.Atlas:DropText(id) or ""
          local mine = Finder:IsWished(id)
          rows[#rows + 1] = itemRow(id, { line = (mine and (L["On your Wishlist"] .. (where ~= "" and DOT or "")) or "") .. where })
        end
      end
    else
      details:SetTitle(L["Details"])
      sub:SetText("")
    end
    items:SetData(rows)
    fitEmpty(items, wide.items)
  end

  function f:Refresh()
    layout()
    local me = HSQ.Members.me
    local lists = {}
    -- a member who keeps their wishlists private has their published lists left out too
    for _, l in ipairs(Finder:Library()) do
      if type(l.items) == "table" and not wishPrivate(l.by) then lists[#lists + 1] = l end
    end
    selected = nil
    for _, l in ipairs(lists) do if l.id == selectedId then selected = l end end
    if not selected then selected = lists[1]; selectedId = selected and selected.id or nil end
    local rows = {}
    for _, l in ipairs(lists) do
      local id = l.id
      local class = classOf(l.class)
      local spec = plain(l.class) .. ((type(l.spec) == "string" and l.spec ~= "") and (" " .. plain(l.spec)) or "")
      local row = {
        title = plain(l.title),
        line = (spec ~= "" and (spec .. DOT) or "") .. L["By"] .. ": " .. (l.by == me and L["You"] or inkName(l.by)),
        right = HSQ.Util.Plural(#l.items, L["1 item"], L["%d items"]),
        selected = id == selectedId,
        onClick = function() selectedId = id; f:Refresh() end,
      }
      if class then
        row.wood = false -- (the class the list is for, not a player)
        row.setIcon = function(tex) HSQ.MemberCard.ClassIcon(tex, class) end
      else
        row.icon = icon("scroll", "INV_Scroll_03")
      end
      rows[#rows + 1] = row
    end
    list:SetData(rows)
    fitEmpty(list, wide.list)
    showPicked()

    -- my own code, kept fresh unless a friend's code was pasted in
    local code = Finder.ExportCode("Wishlist", Finder:Wishlist())
    local shown = codeBox:GetText() or ""
    if not codeBox:HasFocus() and (shown == "" or shown == lastCode) then
      codeBox:SetText(code)
      if codeBox.SetCursorPosition then codeBox:SetCursorPosition(0) end
    end
    lastCode = code
  end
end

MainWindow:RegisterSection({
  id = "gate", order = 100, icon = "Interface\\Icons\\INV_Misc_Map_01",
  label = "Adventurers' Gate", line = "Today's plans, the group finder, Wishlists and best runs",
  build = function(body)
    local function nav(key) body.tabs:Select(key) end
    W.TabbedSection(body, { { key = "plans", label = "Today" }, { key = "finder", label = "Group finder" }, { key = "wish", label = "Wishlist" },
      { key = "lists", label = "Lists" } },
      { plans = function(f) plansTab(f, nav) end, finder = finderTab, wish = wishTab, lists = listsTab },
      { "LEDGER_CHANGED", "ATLAS_CHANGED", "FINDER_CHANGED", "LISTS_CHANGED" })
  end,
  onShow = function(body) body.Refresh() end,
})

---------------------------------------------------------------------------
-- Hall of Legends: the game's statistics of everyone who shares them, as guild
-- totals, title cards, boards and a page about you (World/Legends.lua holds the
-- numbers). Built from the same page parts as the sections above. The section
-- keeps its old id, "heroes", so links and saved places still work.
---------------------------------------------------------------------------
local Legends = HSQ.Legends
local BAR = 24 -- room a scroll bar takes at the right of a scrolling area
local PERIODS = { { value = "all", label = "All time" }, { value = "month", label = "This month" }, { value = "last", label = "Last month" } }
local TITLE_W, TITLE_H, TITLE_GAP = 180, 124, 8 -- a title card: least width, height, room between two
local HEAD_H = 26 -- a category heading in the gallery

-- What a board is called: Hearthsquare's words for its own records, the game's for a statistic.
local function boardLabel(ref)
  local info = Legends:Info(ref)
  if info.own then return L[info.label] end
  return info.name or string.format(L["Statistic %d"], info.id or 0)
end

-- A title's or headline's picture: one of our own icons, or the game icon it falls back to.
local function legendIcon(def)
  if HSQ.Skin then return HSQ.Skin:TitleArt(def) end
  return ICONS .. def.icon, false
end

-- (our own icons are drawn whole; game icons lose their grey edge)
local function showIcon(tex, path, whole)
  if whole and HSQ.Skin then HSQ.Skin:Paint(tex, path) else tex:SetTexture(path) end
  if whole then tex:SetTexCoord(0, 1, 0, 1) else tex:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
end

local function inkColor(fs, parent, role)
  if HSQ.Skin then fs:SetTextColor(HSQ.Skin:Color(parent, role)) else fs:SetTextColor(Theme:Color(role)) end
end

-- The Refresh button: ask guildmates' Hearthsquare for numbers I do not have.
local function askGuild()
  Heroes:Ask(true)
  local ok, why = Legends:Ask(true)
  if ok then HSQ:Print(L["Asked the guild for the statistics you don't have yet."])
  elseif why == "soon" then HSQ:Print(L["You asked a moment ago. Try again in half a minute."])
  elseif why == "none" then HSQ:Print(L["Nothing to ask for: you already have everyone's numbers."]) end
end

-- Show a board on the Boards tab.
local function openBoard(hall, nav, ref)
  if not ref then return end
  hall.picked, hall.jump = ref, true
  nav("boards")
end

-- Rows about a guild member carry member = "<name>": pointing at one opens that
-- guildmate's hover card, as W.List and W.RichList do. false = no card (hover
-- cards are switched off, or there is none): the row's own tooltip shows instead.
local function memberHover(row, d)
  local card = HSQ.HoverCard
  return type(d) == "table" and d.member ~= nil and card ~= nil and card.Show ~= nil and card:Show(row, d.member) == true
end
local function memberHoverOff()
  local card = HSQ.HoverCard
  if card and card.Hide then card:Hide() end
end

-- The period switch: every tab that can honour it has one, and they all set
-- the same choice (hall.period), so it stays as it is from tab to tab.
-- (tab = the tab to draw again when it is not the frame the switch sits on)
local function periodCycle(parent, hall, tab)
  tab = tab or parent
  local b = W.Cycle(parent, 130, PERIODS, function(v) hall.period = v; tab:Refresh() end)
  W.Label(parent, L["Period"], b)
  return b
end

-- "Today", "1 day ago", "12 days ago"
local function ago(t)
  local days = math.floor((Util.Now() - (tonumber(t) or 0)) / 86400)
  if days <= 0 then return L["Today"] end
  return Util.Plural(days, L["1 day ago"], L["%d days ago"])
end

-- A small tick to put in front of a number ("the better one").
local function tickMark()
  local path = (HSQ.Skin and HSQ.Skin:IconPath("check")) or "Interface\\RaidFrame\\ReadyCheck-Ready"
  return "|T" .. path .. ":12:12|t"
end

-- Seven tabs in a row: when their words need more room than the window has
-- (a narrow window, a language with longer words), every tab gives up a little.
local function fitTabs(bar, width)
  if not bar or type(width) ~= "number" or width < 100 then return end
  local n = #bar.buttons
  local natural, sum = {}, 0
  for i, b in ipairs(bar.buttons) do
    local w = b.hallWidth
    if not w then
      w = b:GetWidth()
      if type(w) ~= "number" or w <= 0 then w = 90 end
      b.hallWidth = w
    end
    natural[i], sum = w, sum + w
  end
  local room = width - 4 * (n - 1)
  local scale = (sum > room and sum > 0) and (room / sum) or 1
  local x = 0
  for i, b in ipairs(bar.buttons) do
    local w = math.max(40, math.floor(natural[i] * scale))
    b:ClearAllPoints()
    b:SetPoint("LEFT", bar, "LEFT", x, 0)
    b:SetWidth(w)
    x = x + w + 4
  end
end

-- A scrolling table for the Hall's member tables. One column (flex = true)
-- takes whatever room is left, so the table fills its card at any window size.
--   columns = { { key, label, width, align, flex, kind = "member" (class icon and
--               class-colored name) or "meter" (a bar holding the text) } }
--   list:SetData({ { [key] = text, class, name (member column), meter = { fraction, full },
--                    selected, tooltip = { title, body }, onClick } })
--   list:SetHead(key, text), list.emptyText
local function hallTable(parent, columns, rowHeight)
  rowHeight = rowHeight or 22
  local HEAD, FOOT = 22, 14
  local list = CreateFrame("Frame", nil, parent)
  list.rows, list.data, list.offset = {}, {}, 0
  local skinned = HSQ.Skin and HSQ.Skin:Enabled()
  local header = CreateFrame("Frame", nil, list)
  header:SetPoint("TOPLEFT")
  header:SetPoint("TOPRIGHT")
  header:SetHeight(HEAD)
  if skinned then
    local band = header:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    band:SetColorTexture(HSQ.Skin:Role("band"))
    local line = Util.Crisp(header:CreateTexture(nil, "BORDER"))
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT")
    line:SetColorTexture(HSQ.Skin:Role("rule"))
  end
  local heads = {}
  for i, c in ipairs(columns) do
    heads[i] = W.Text(header, L[c.label], "GameFontNormalSmall", c.align)
    heads[i]:SetWordWrap(false)
  end
  local footer = W.Text(list, "", "GameFontDisableSmall", "RIGHT")
  footer:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -4, 0)
  local empty = W.Text(list, "", "GameFontDisable", "CENTER")
  empty:SetPoint("CENTER", 0, -8)
  empty:SetWordWrap(true)
  empty:Hide()
  list.empty = empty

  -- where each column starts and how wide it is, at the width the table has now
  local xs, ws = {}, {}
  local function measure()
    local w = list:GetWidth()
    if type(w) ~= "number" then w = 0 end
    local fixed = 4
    for _, c in ipairs(columns) do fixed = fixed + c.width + 6 end
    local spare = math.max(0, w - fixed)
    local x = 4
    for i, c in ipairs(columns) do
      xs[i], ws[i] = x, c.width + (c.flex and spare or 0)
      x = x + ws[i] + 6
    end
    for i in ipairs(columns) do
      heads[i]:ClearAllPoints()
      heads[i]:SetPoint("LEFT", header, "LEFT", xs[i], 0)
      heads[i]:SetWidth(ws[i])
    end
    empty:SetWidth(math.max(40, w - 32))
  end
  local function visible()
    local h = list:GetHeight()
    return math.max(1, math.floor(((type(h) == "number" and h or 0) - HEAD - FOOT) / rowHeight))
  end
  local function makeRow(i)
    local r = CreateFrame("Button", nil, list)
    r:SetHeight(rowHeight)
    r:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -(i - 1) * rowHeight)
    r:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("rowHover"))
    W.Stripe(r, i)
    r.sel = r:CreateTexture(nil, "BORDER")
    r.sel:SetAllPoints(); r.sel:SetColorTexture(HSQ.Skin:Role("rowChosen")); r.sel:Hide()
    r.cells, r.words = {}, {}
    for ci, c in ipairs(columns) do
      if c.kind == "meter" then
        r.cells[ci] = W.Meter(r, c.width, rowHeight - 8)
      else
        local fs = W.Text(r, "", c.kind == "member" and "GameFontNormal" or (c.font or "GameFontHighlightSmall"), c.align)
        fs:SetWordWrap(false)
        r.cells[ci] = fs
        if r.nameCell then r.words[#r.words + 1] = fs end -- (a place number before the name stays on the paper)
        if c.kind == "member" then
          r.nameCell = fs
          r.icon = r:CreateTexture(nil, "ARTWORK")
          r.icon:SetSize(rowHeight - 6, rowHeight - 6)
        end
      end
    end
    r:SetScript("OnClick", function(b) if b.data and b.data.onClick then b.data.onClick(b.data) end end)
    r:SetScript("OnEnter", function(b)
      if memberHover(b, b.data) then return end
      local tip = b.data and b.data.tooltip
      if not tip then return end
      GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
      GameTooltip:SetText(tip.title or "", 1, 0.82, 0)
      if tip.body and tip.body ~= "" then GameTooltip:AddLine(tip.body, 1, 1, 1, true) end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide(); memberHoverOff() end)
    return r
  end
  local function place(r)
    for ci, c in ipairs(columns) do
      local cell = r.cells[ci]
      cell:ClearAllPoints()
      if c.kind == "member" then
        r.icon:ClearAllPoints()
        r.icon:SetPoint("LEFT", r, "LEFT", xs[ci], 0)
        cell:SetPoint("LEFT", r, "LEFT", xs[ci] + rowHeight + 2, 0)
        cell:SetWidth(math.max(10, ws[ci] - rowHeight - 2))
      else
        cell:SetPoint("LEFT", r, "LEFT", xs[ci], 0)
        cell:SetWidth(math.max(10, ws[ci]))
      end
    end
  end
  function list:Refresh()
    measure()
    local n = visible()
    self.offset = math.max(0, math.min(self.offset, #self.data - n))
    for i = 1, n do
      local r = self.rows[i]
      if not r then r = makeRow(i); self.rows[i] = r end
      place(r)
      local d = self.data[self.offset + i]
      r.data = d
      if d then
        local wood = W.Person(r, d.class, { name = r.nameCell, icon = r.icon, words = r.words, selected = d.selected })
        for ci, c in ipairs(columns) do
          local cell = r.cells[ci]
          if c.kind == "meter" then
            local m = d.meter or {}
            cell:Set(m.fraction or 0, d[c.key] ~= nil and tostring(d[c.key]) or "", m.full)
          elseif c.kind == "member" then
            HSQ.MemberCard.ClassIcon(r.icon, d.class)
            W.RingIcon(r.icon)
            cell:SetText(W.OwnName(d[c.key] ~= nil and tostring(d[c.key]) or "", d.own))
            local cr, cg, cb = classRGB(d.class)
            if cr and not wood then
              if HSQ.Skin then cr, cg, cb = HSQ.Skin:QualityColor(r, cr, cg, cb) end
              cell:SetTextColor(cr, cg, cb)
            elseif not wood then
              inkColor(cell, r, "accent")
            end
          else
            cell:SetText(d[c.key] ~= nil and tostring(d[c.key]) or "")
          end
        end
        W.MarkOwn(r, d.own)
        r.sel:SetShown(d.selected and true or false)
        r:Show()
      else
        r:Hide()
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
    if #self.data > n then
      footer:SetText(string.format(L["%d-%d of %d (scroll for more)"], self.offset + 1, math.min(#self.data, self.offset + n), #self.data))
    else
      footer:SetText("")
    end
    empty:SetShown(#self.data == 0)
    if #self.data == 0 then empty:SetText(self.emptyText or L["Nothing here yet."]) end
  end
  function list:SetData(rows) self.data = rows or {}; self:Refresh() end
  function list:SetHead(key, text)
    for i, c in ipairs(columns) do
      if c.key == key then heads[i]:SetText(text) end
    end
  end
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta) self.offset = math.max(0, self.offset - delta * 3); self:Refresh() end)
  list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
  return list
end

-- A scrolling ranking: place, class icon, class-colored name with a grey line
-- under it, and a meter against the leader that holds the number.
--   list:SetData({ { place, name, class, line, fraction, text, full, selected, onClick } })
--   list.meterWidth, list.emptyText
local function rankList(parent, rowHeight)
  rowHeight = rowHeight or 36
  local list = CreateFrame("Frame", nil, parent)
  list.rows, list.data, list.offset, list.meterWidth = {}, {}, 0, 130
  local function visible()
    local h = list:GetHeight()
    return math.max(1, math.floor((type(h) == "number" and h or rowHeight) / rowHeight))
  end
  local function makeRow(i)
    local r = CreateFrame("Button", nil, list)
    r:SetHeight(rowHeight)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
    r:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("rowHover"))
    W.Stripe(r, i)
    r.sel = r:CreateTexture(nil, "BORDER")
    r.sel:SetAllPoints(); r.sel:SetColorTexture(HSQ.Skin:Role("rowChosen")); r.sel:Hide()
    r.place = W.Text(r, "", "GameFontNormal", "RIGHT")
    r.place:SetPoint("LEFT", 0, 0)
    r.place:SetWidth(30)
    r.place:SetWordWrap(false)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(rowHeight - 10, rowHeight - 10)
    r.icon:SetPoint("LEFT", 36, 0)
    r.meter = W.Meter(r, list.meterWidth, 16)
    r.meter:SetPoint("RIGHT", -6, 0)
    r.title = W.Text(r, "", "GameFontNormal")
    r.title:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 0)
    r.title:SetPoint("RIGHT", r.meter, "LEFT", -8, 0)
    r.title:SetWordWrap(false)
    r.line = W.Text(r, "", "GameFontDisableSmall")
    r.line:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, 0)
    r.line:SetPoint("RIGHT", r.meter, "LEFT", -8, 0)
    r.line:SetWordWrap(false)
    r:SetScript("OnClick", function(b) if b.data and b.data.onClick then b.data.onClick(b.data) end end)
    r:SetScript("OnEnter", function(b) memberHover(b, b.data) end)
    r:SetScript("OnLeave", memberHoverOff)
    return r
  end
  function list:Refresh()
    local n = visible()
    self.offset = math.max(0, math.min(self.offset, #self.data - n))
    for i = 1, n do
      local r = self.rows[i]
      if not r then r = makeRow(i); self.rows[i] = r end
      local d = self.data[self.offset + i]
      r.data = d
      if d then
        W.Place(r, r.place, d.place, d.place and (d.place .. ".") or "")
        HSQ.MemberCard.ClassIcon(r.icon, d.class)
        W.RingIcon(r.icon)
        local wood = W.Person(r, d.class, { name = r.title, icon = r.icon, words = { r.line }, selected = d.selected })
        r.title:SetText(W.OwnName(d.name or "", d.own))
        W.MarkOwn(r, d.own)
        local cr, cg, cb = classRGB(d.class)
        if cr and not wood then
          if HSQ.Skin then cr, cg, cb = HSQ.Skin:QualityColor(r, cr, cg, cb) end
          r.title:SetTextColor(cr, cg, cb)
        elseif not wood then
          inkColor(r.title, r, "accent")
        end
        r.line:SetText(d.line or "")
        r.meter:SetWidth(self.meterWidth)
        r.meter:Set(d.fraction or 0, d.text or "", d.full)
        r.sel:SetShown(d.selected and true or false)
        r:Show()
      else
        r:Hide()
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
    local below = #self.data - self.offset - n
    if below > 0 and not self.more then
      self.more = W.Text(self, "", "GameFontDisableSmall", "RIGHT")
      self.more:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -6, -12)
    end
    if self.more then self.more:SetText(below > 0 and string.format(L["%d more"], below) or "") end
    if #self.data == 0 then
      if not self.empty then
        self.empty = W.Text(self, "", "GameFontDisable", "CENTER")
        self.empty:SetPoint("CENTER", 0, 0)
      end
      self.empty:SetText(self.emptyText or L["Nothing here yet."])
      self.empty:Show()
    elseif self.empty then
      self.empty:Hide()
    end
  end
  function list:SetData(rows) self.data = rows or {}; self:Refresh() end
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta) self.offset = math.max(0, self.offset - delta * 2); self:Refresh() end)
  list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
  return list
end

---------------------------------------------------------------------------
-- Legends: what the guild did together, and a gallery of title cards
---------------------------------------------------------------------------
local function legendsTab(f, hall, nav)
  local search = ""
  local shown = {}      -- the gallery, top to bottom: { head = text }, { title = t, label } or { trophy = t }
  local tilesShown = {}

  local periodBtn = periodCycle(f, hall)
  local searchBox = W.SearchBox(f, 190, L["Find a title or a name..."], function(text)
    search = text:lower()
    if f.Fill then f:Fill() end
  end)
  local refresh = W.Button(f, L["Refresh from guild"], 150, askGuild, "stone")
  W.AttachHelp(refresh, L["Refresh from guild"],
    L["Asks guildmates' Hearthsquare for statistics you don't have yet. For members who are offline, one guildmate who holds a copy passes it on."])

  local tiles = {}
  for i = 1, 4 do tiles[i] = tileTip(W.StatTile(f, QUESTION, "")) end
  local note = oneLine(f, "GameFontDisableSmall")
  local banner = W.HallBanner(f, "legends", L["The guild's great deeds, kept for good."])

  local scroll = W.Scroll(f)
  local page = scroll.child
  local stops = {} -- where each row of cards starts: the wheel moves by whole rows
  snapWheel(scroll, function() return stops end)
  HSQ.Help:Anchor("heroes.legends.tiles", tiles[1], tiles[4])
  HSQ.Help:Anchor("heroes.legends.period", periodBtn)
  HSQ.Help:Anchor("heroes.legends.search", searchBox)
  HSQ.Help:Anchor("heroes.legends.refresh", refresh)
  HSQ.Help:Anchor("heroes.legends.cards", scroll)

  -- "Lately": the titles that changed hands, on top of the gallery
  local LATELY_MAX, LATELY_LINE = 5, 16
  local news = {}
  local lately = CreateFrame("Frame", nil, page)
  if HSQ.Skin and HSQ.Skin:Enabled() then
    HSQ.Skin:Card(lately)
  else
    local bg = lately:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, 0.05)
  end
  lately.title = W.Text(lately, L["Lately"], "GameFontNormal", nil, true)
  lately.title:SetPoint("TOPLEFT", 12, -9)
  inkColor(lately.title, lately, "heading")
  lately.lines = {}
  for i = 1, LATELY_MAX do
    local when = oneLine(lately, "GameFontDisableSmall", "RIGHT")
    when:SetPoint("TOPRIGHT", -12, -(12 + i * LATELY_LINE))
    when:SetWidth(90)
    local text = oneLine(lately, "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", 12, -(12 + i * LATELY_LINE))
    text:SetPoint("RIGHT", when, "LEFT", -8, 0)
    lately.lines[i] = { text = text, when = when }
  end
  local function latelyHeight() return 12 + (math.max(1, math.min(#news, LATELY_MAX)) + 1) * LATELY_LINE + 10 end

  local heads = {}
  local function head(i)
    local h = heads[i]
    if h then return h end
    h = CreateFrame("Frame", nil, page)
    h:SetHeight(HEAD_H)
    h.text = W.Text(h, "", "GameFontNormal")
    h.text:SetPoint("BOTTOMLEFT", 2, 7)
    inkColor(h.text, h, "heading")
    h.rule = W.Divider(h)
    h.rule:SetPoint("BOTTOMLEFT", 0, 3)
    h.rule:SetPoint("BOTTOMRIGHT", 0, 3)
    heads[i] = h
    return h
  end

  local cells = {}
  local function cell(i)
    local b = cells[i]
    if b then return b end
    b = CreateFrame("Button", nil, page)
    if HSQ.Skin and HSQ.Skin:Enabled() then
      HSQ.Skin:Card(b)
    else
      local bg = b:CreateTexture(nil, "BACKGROUND")
      bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, 0.05)
    end
    b.sel = b:CreateTexture(nil, "BORDER")
    b.sel:SetPoint("TOPLEFT", 3, -3); b.sel:SetPoint("BOTTOMRIGHT", -3, 3)
    b.sel:SetColorTexture(HSQ.Skin:Role("wash", 0.22))
    b.sel:Hide()
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 3, -3); hl:SetPoint("BOTTOMRIGHT", -3, 3)
    hl:SetColorTexture(HSQ.Skin:Role("wash"))
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(34, 34)
    b.icon:SetPoint("TOPLEFT", 10, -10)
    b.star = b:CreateTexture(nil, "OVERLAY")
    b.star:SetSize(16, 16)
    b.star:SetPoint("TOPRIGHT", -8, -8)
    b.star:SetTexture(icon("star", "Spell_Holy_SurgeOfLight"))
    b.star:Hide()
    -- the title, in the heading color, on up to two lines beside the picture
    b.title = W.Text(b, "", "GameFontNormal")
    b.title:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 8, 1)
    b.title:SetPoint("BOTTOMRIGHT", b, "TOPRIGHT", -10, -46)
    b.title:SetWordWrap(true)
    b.title:SetJustifyV("MIDDLE")
    if b.title.SetMaxLines then b.title:SetMaxLines(2) end
    inkColor(b.title, b, "heading")
    b.who = W.Text(b, "", "GameFontHighlight")
    b.who:SetPoint("TOPLEFT", 10, -50)
    b.who:SetPoint("RIGHT", b, "RIGHT", -10, 0)
    b.who:SetWordWrap(false)
    b.num = W.Text(b, "", "GameFontHighlightSmall")
    b.num:SetPoint("TOPLEFT", 10, -67)
    b.num:SetPoint("RIGHT", b, "RIGHT", -10, 0)
    -- what is counted may take two lines instead of ending in "..."
    W.SetWrap(b.num, 2)
    b.more = W.Text(b, "", "GameFontDisableSmall")
    b.more:SetPoint("TOPLEFT", b.num, "BOTTOMLEFT", 0, -3)
    b.more:SetPoint("RIGHT", b, "RIGHT", -10, 0)
    W.SetWrap(b.more, 2) -- how long it has been held, and under it who follows
    b:SetScript("OnClick", function(self)
      local it = self.item
      if it and it.title then openBoard(hall, nav, it.title.ref) end
    end)
    b:SetScript("OnEnter", function(self)
      local it = self.item
      if not it then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if it.trophy then
        GameTooltip:SetText(plain(it.trophy.name or "?"), 1, 0.82, 0)
        GameTooltip:AddLine(L["First kill"] .. DOT .. date("%d %b %Y", it.trophy.first), 1, 1, 1, true)
      else
        local t = it.title
        GameTooltip:SetText(L[t.def.title], 1, 0.82, 0)
        GameTooltip:AddLine(L[t.def.line], 1, 1, 1, true)
        GameTooltip:AddLine(it.label, 0.75, 0.75, 0.75, true)
        local listed = 0
        for _, name in ipairs(t.holders) do
          if listed < 5 then
            listed = listed + 1
            GameTooltip:AddDoubleLine("1. " .. name, Legends:Format(t.ref, t.value), 1, 0.82, 0, 1, 1, 1)
          end
        end
        for k, r in ipairs(t.runners) do
          if listed < 6 then
            listed = listed + 1
            GameTooltip:AddDoubleLine((#t.holders + k) .. ". " .. r.name, Legends:Format(t.ref, r.value), 1, 1, 1, 1, 1, 1)
          end
        end
        if t.mine then GameTooltip:AddLine(L["This title is yours."], 1, 0.82, 0, true) end
        if it.since then
          GameTooltip:AddLine(string.format(L["Held since %s."], date("%d %b %Y", it.since)), 0.75, 0.75, 0.75, true)
        end
        if t.periodless and hall.period ~= "all" then
          GameTooltip:AddLine(L["This number isn't kept by month: it's the all-time total."], 0.75, 0.75, 0.75, true)
        end
        GameTooltip:AddLine(L["Click to see the whole board."], 0.75, 0.75, 0.75, true)
      end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cells[i] = b
    return b
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    hall.fit()
    -- the painted banner on top; everything below moves down and the gallery gets shorter
    local used = banner:Place(w, h, 230)
    -- controls: 130 + 10 + 190 on the left, the 150 button on the right (490 of 612)
    put(periodBtn, f, 0, used + 16, 130, 24)
    put(searchBox, f, 140, used + 16, math.max(100, math.min(190, w - 140 - 160)), 22)
    refresh:ClearAllPoints()
    refresh:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -(used + 16))
    local top = used + 40 + GAP
    if #tilesShown > 0 then
      W.LayoutTiles(f, tilesShown, GAP, top)
      top = top + TILE_H + 6
    end
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -top)
    note:SetPoint("RIGHT", f, "RIGHT", -2, 0)
    top = top + 14 + 6
    -- the gallery: as many cards in a row as fit, more as the window grows
    local sw = w - BAR
    put(scroll, f, 0, top, sw, h - top)
    page:SetWidth(math.max(10, sw))
    local cols = math.max(1, math.floor((sw + TITLE_GAP) / (TITLE_W + TITLE_GAP)))
    local cw = math.floor((sw - TITLE_GAP * (cols - 1)) / cols)
    local y, col, nh, nc = 0, 0, 0, 0
    stops = {}
    local afterHead = false -- a heading and the row under it move together
    for _, it in ipairs(shown) do
      if it.lately then
        stops[#stops + 1] = y
        put(lately, page, 0, y, sw, latelyHeight())
        y = y + latelyHeight() + 4
      elseif it.head then
        if col > 0 then y, col = y + TITLE_H + TITLE_GAP, 0 end
        nh = nh + 1
        stops[#stops + 1] = y
        afterHead = true
        put(head(nh), page, 0, y, sw, HEAD_H)
        y = y + HEAD_H + 4
      else
        nc = nc + 1
        if col == 0 then
          if not afterHead then stops[#stops + 1] = y end
          afterHead = false
        end
        put(cell(nc), page, col * (cw + TITLE_GAP), y, cw, TITLE_H)
        col = col + 1
        if col >= cols then y, col = y + TITLE_H + TITLE_GAP, 0 end
      end
    end
    if col > 0 then y = y + TITLE_H + TITLE_GAP end
    page:SetHeight(math.max(10, y))
  end
  f:SetScript("OnSizeChanged", layout)

  -- Work out what the gallery shows (titles by category, then the guild's first
  -- kills), lay it out and fill the cards in.
  function f:Fill()
    local period = hall.period
    shown = {}
    local catLabel = {}
    for _, c in ipairs(Legends.CATEGORIES) do catLabel[c.id] = c.label end
    local titles = Legends:Titles(period)
    -- (working the titles out is also what notices a title changing hands, so the news is read after it)
    news = Legends:RecentChanges(LATELY_MAX)
    if search == "" then shown[1] = { lately = true } end
    local lastCat
    for _, t in ipairs(titles) do
      local def = t.def
      local label = boardLabel(t.ref)
      local match = search == ""
      if not match then
        local hay = (L[def.title] .. " " .. L[def.line] .. " " .. label .. " " .. table.concat(t.holders, " ")):lower()
        match = hay:find(search, 1, true) ~= nil
      end
      if match then
        if def.cat ~= lastCat then
          lastCat = def.cat
          shown[#shown + 1] = { head = L[catLabel[def.cat] or def.cat] }
        end
        -- since when it has been held: all-time titles only, and only when that is
        -- known for everyone who holds it (the one who has had it longest counts)
        local since
        if period == "all" then
          for _, name in ipairs(t.holders) do
            local at = Legends:HeldSince(def.key, name)
            if not at then since = nil; break end
            if not since or at < since then since = at end
          end
        end
        shown[#shown + 1] = { title = t, label = label, since = since }
      end
    end
    local firstTrophy = true
    for _, t in ipairs(HSQ.Town:Trophies()) do
      if search == "" or tostring(t.name or ""):lower():find(search, 1, true) then
        if firstTrophy then firstTrophy = false; shown[#shown + 1] = { head = L["Trophies: first kills"] } end
        shown[#shown + 1] = { trophy = t }
      end
    end

    -- the guild's totals
    local headlines = Legends:Headlines(period, 4)
    tilesShown = {}
    for i, tile in ipairs(tiles) do
      local hl = headlines[i]
      tile:SetShown(hl ~= nil)
      if hl then
        tilesShown[#tilesShown + 1] = tile
        local path, whole = legendIcon(hl.def)
        showIcon(tile.icon, path, whole)
        local total = Legends:Format(hl.ref, hl.total)
        tile:Set(total, L[hl.def.label])
        tile.tipTitle = string.format(L[hl.def.text], total)
        tile.tipBody = boardLabel(hl.ref) .. DOT .. string.format(L["Members counted: %d"], hl.n)
      end
    end
    local sharing, private, total = Legends:Sharing()
    note:SetText(string.format(L["%d of %d members share their statistics. Kept private: %d."], sharing, total, private))

    layout()
    local trophyIcon, trophyWhole = legendIcon({ skin = "trophy", icon = "INV_Misc_Head_Dragon_01" })
    -- the news: "Tal took Slayer from Harrow", newest first
    lately:SetShown(search == "")
    for i, line in ipairs(lately.lines) do
      local n = news[i]
      if n then
        local title = L[n.def.title]
        if n.from then line.text:SetText(string.format(L["%s took %s from %s"], inkName(n.to), title, inkName(n.from)))
        elseif n.tie then line.text:SetText(string.format(L["%s now shares %s"], inkName(n.to), title))
        else line.text:SetText(string.format(L["%s took %s"], inkName(n.to), title)) end
        inkColor(line.text, lately, "text")
        line.when:SetText(ago(n.time))
      else
        line.text:SetText(i == 1 and L["No title has changed hands yet."] or "")
        if i == 1 then inkColor(line.text, lately, "muted") end
        line.when:SetText("")
      end
    end
    local nh, nc = 0, 0
    for _, it in ipairs(shown) do
      if it.head then
        nh = nh + 1
        local h = head(nh)
        h.text:SetText(it.head)
        h:Show()
      elseif not it.lately then
        nc = nc + 1
        local b = cell(nc)
        b.item = it
        if it.trophy then
          local t = it.trophy
          showIcon(b.icon, trophyIcon, trophyWhole)
          b.title:SetText(plain(t.name or "?"))
          b.who:SetText(plain(tostring(t.team or "")))
          inkColor(b.who, b, "text")
          b.num:SetText(L["First kill"] .. DOT .. date("%d %b %Y", t.first))
          b.more:SetText("")
          b.sel:Hide()
          b.star:Hide()
          b.title:SetPoint("BOTTOMRIGHT", b, "TOPRIGHT", -10, -46)
        else
          local t = it.title
          local path, whole = legendIcon(t.def)
          showIcon(b.icon, path, whole)
          b.title:SetText(L[t.def.title])
          if #t.holders > 0 then
            local holderNames = {}
            for i, n in ipairs(t.holders) do holderNames[i] = inkName(n) end
            b.who:SetText(fitList(b.who, "", holderNames))
            inkColor(b.who, b, "text")
            b.num:SetText(Legends:Format(t.ref, t.value) .. DOT .. it.label)
            -- the last line: for how long it has been held (when known), then who follows
            local parts = {}
            for i, r in ipairs(t.runners) do
              if i <= (it.since and 1 or 2) then parts[#parts + 1] = plain(r.name) .. " " .. Legends:Format(t.ref, r.value) end
            end
            local held
            if it.since then
              local days = math.floor((Util.Now() - it.since) / 86400)
              held = days <= 0 and L["Held since today"] or Util.Plural(days, L["Held for 1 day"], L["Held for %d days"])
            end
            if #parts > 0 then
              local after = fitList(b.more, L["Then:"] .. " ", parts)
              b.more:SetText(held and (held .. "\n" .. after) or after)
            else
              b.more:SetText(held or "")
            end
          else
            -- nobody holds it yet: say how to earn it
            b.who:SetText(L["Nobody yet"])
            inkColor(b.who, b, "muted")
            b.num:SetText(L[t.def.line])
            b.more:SetText(it.label)
          end
          -- my own titles are marked: a warm tint and a star (the title makes room for it)
          b.sel:SetShown(t.mine)
          b.star:SetShown(t.mine)
          b.title:SetPoint("BOTTOMRIGHT", b, "TOPRIGHT", t.mine and -28 or -10, -46)
        end
        b:Show()
      end
    end
    for i = nh + 1, #heads do heads[i]:Hide() end
    for i = nc + 1, #cells do cells[i].item = nil; cells[i]:Hide() end
  end

  function f:Refresh()
    periodBtn:SetValue(hall.period)
    self:Fill()
  end
  -- opening the page reads my own numbers again and asks for missing ones (both rate-limited)
  f:SetScript("OnShow", function() Heroes:Ask(false); Legends:Ask(false) end)
end

---------------------------------------------------------------------------
-- Boards: pick any statistic and see the ranking
---------------------------------------------------------------------------
local function boardsTab(f, hall)
  local search = ""
  local lastBoard, lastRows -- the ranking rows are rebuilt only when the board itself changed

  -- controls: 200 + 10 + 170 + 10 + 130 = 520 of 612
  local groupBtn = W.Cycle(f, 200, { { value = "own", label = "Hearthsquare records" } }, function(v) hall.group = v; f:Refresh() end)
  W.Label(f, L["Statistics from"], groupBtn)
  local searchBox = W.SearchBox(f, 170, L["Find a statistic..."], function(text)
    search = text:lower()
    if f.Refresh then f:Refresh() end
  end)
  local periodBtn = W.Cycle(f, 130, PERIODS, function(v) hall.period = v; f:Refresh() end)
  W.Label(f, L["Period"], periodBtn)

  local tiles = {
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Guild total"]),
    W.StatTile(f, icon("funnel", "INV_Misc_Note_01"), L["Average"]),
    W.StatTile(f, icon("laurel", "INV_Misc_Token_ArgentCrusade"), L["Leader"]),
    W.StatTile(f, icon("star", "Spell_Holy_SurgeOfLight"), L["Your place"]),
  }

  local pick = W.Card(f, L["Pick a statistic"])
  -- a statistic's name may take two lines (it was cut after a few words)
  local stats = W.List(pick.body, { { key = "name", label = "Statistic", width = 130, wrap = true }, { key = "n", label = "Who has it", width = 62, align = "RIGHT" } }, 30)
  stats:SetAllPoints()
  stats.emptyText = L["No statistic matches."]

  local rankCard = W.Card(f, " ")
  local counted = oneLine(rankCard, "GameFontDisableSmall", "RIGHT")
  counted:SetPoint("TOPRIGHT", rankCard, "TOPRIGHT", -14, -16)
  counted:SetWidth(120)
  rankCard.title:SetPoint("RIGHT", counted, "LEFT", -8, 0)
  rankCard.title:SetWordWrap(false)
  local ranks = rankList(rankCard.body, 36)
  fill(ranks, rankCard.body)
  HSQ.Help:Anchor("heroes.boards.group", groupBtn)
  HSQ.Help:Anchor("heroes.boards.period", periodBtn)
  HSQ.Help:Anchor("heroes.boards.tiles", tiles[1], tiles[4])
  HSQ.Help:Anchor("heroes.boards.statistics", pick)
  HSQ.Help:Anchor("heroes.boards.ranking", rankCard)

  local function pickRow(row) hall.picked = row.ref; f:Refresh() end
  local function openMember(row) HSQ.MemberCard:Show(row.name) end

  local function layout()
    local w, h = size(f)
    if not w then return end
    hall.fit()
    put(groupBtn, f, 0, 16, 200, 24)
    put(searchBox, f, 210, 16, math.max(100, math.min(170, w - 210 - 140)), 22)
    put(periodBtn, f, math.max(320, math.min(390, w - 130)), 16, 130, 24)
    local top = 40 + GAP
    W.LayoutTiles(f, tiles, GAP, top)
    top = top + TILE_H + GAP
    -- the list of statistics keeps its width (240: 130 + 62, the scroll bar and the card's edges); the ranking gets the rest
    local leftW = 240
    put(pick, f, 0, top, leftW, h - top)
    put(rankCard, f, leftW + GAP, top, w - leftW - GAP, h - top)
    local rw = w - leftW - GAP - 24
    ranks.meterWidth = math.max(90, math.min(220, math.floor(rw * 0.36)))
    if ranks.empty then
      ranks.empty:SetWidth(math.max(40, rw - 16))
      ranks.empty:SetWordWrap(true)
    end
  end
  f:SetScript("OnSizeChanged", function() layout(); ranks:Refresh() end)

  function f:Refresh()
    layout()
    local period = hall.period
    periodBtn:SetValue(period)
    local me = HSQ.Members.me

    -- the groups: titles' statistics, our own records, the game's categories
    local groups = Legends:Groups()
    local opts, byId = {}, {}
    for _, g in ipairs(groups) do
      opts[#opts + 1] = { value = g.id, label = g.label or g.name }
      byId[g.id] = g
    end
    if hall.jump and hall.picked then
      -- came from a title card: show the group that statistic is in
      hall.jump = nil
      for _, g in ipairs(groups) do
        local found = false
        for _, ref in ipairs(g.refs) do if ref == hall.picked then found = true; break end end
        if found then hall.group = g.id; break end
      end
    end
    if not byId[hall.group] then hall.group = groups[1] and groups[1].id or nil end
    if not hall.picked then
      local g = byId[hall.group]
      hall.picked = g and g.refs[1] or "o:bosses"
    end
    groupBtn:SetOptions(opts)
    groupBtn:SetValue(hall.group)

    -- the statistics to pick from: the chosen group, or every group while searching
    local counts = Legends:Counts()
    local rows, listed = {}, {}
    local function add(ref)
      if listed[ref] then return end
      local label = boardLabel(ref)
      if search ~= "" and not label:lower():find(search, 1, true) then return end
      listed[ref] = true
      local id = tonumber(ref:match("^s:(%d+)$"))
      local n = id and (counts[id] or 0) or Legends:Values(ref, "all").n
      rows[#rows + 1] = { ref = ref, name = ref == hall.picked and (HSQ.Theme:PageHex("gold") .. label .. "|r") or label, n = n > 0 and n or "", selected = ref == hall.picked, onClick = pickRow,
        tooltip = { title = label, body = n > 0 and string.format(L["Members counted: %d"], n) or L["Nobody has a number here yet."] } }
    end
    if search ~= "" then
      for _, g in ipairs(groups) do for _, ref in ipairs(g.refs) do add(ref) end end
    else
      for _, ref in ipairs(byId[hall.group] and byId[hall.group].refs or {}) do add(ref) end
    end
    stats:SetData(rows)

    -- the ranking
    local ref = hall.picked
    local board = Legends:Board(ref, period)
    rankCard:SetTitle(boardLabel(ref))
    if board.periodless and period ~= "all" then
      counted:SetText(L["All-time numbers"])
    else
      counted:SetText(HSQ.Util.Plural(board.n or 0, L["1 member"], L["%d members"]))
    end
    if board ~= lastBoard then
      lastBoard, lastRows = board, {}
      local best = board[1] and board[1].value or 0
      local place, last
      for i, r in ipairs(board) do
        if r.value ~= last then place, last = i, r.value end
        local m = HSQ.Members:Get(r.name)
        local fraction
        if board.lowest then fraction = (r.value <= best) and 1 or (best / r.value)
        else fraction = best > 0 and r.value / best or 0 end
        lastRows[i] = { place = place, name = r.name, member = r.name, own = W.IsMe(r.name), class = m and m.class, line = m and levelClass(m) or "",
          fraction = fraction, text = Legends:Format(ref, r.value), full = place == 1, selected = r.name == me, onClick = openMember }
      end
    end
    local info = Legends:Info(ref)
    local raw = info.id and Legends:MyRaw(info.id)
    if raw then
      ranks.emptyText = string.format(L["The game keeps this as text, not a number. Yours reads: %s"], plain(raw))
    elseif period ~= "all" then
      ranks.emptyText = L["No numbers for this period yet. A month is counted from the first numbers your Hearthsquare saw."]
    else
      ranks.emptyText = L["Nobody has a number here yet."]
    end
    ranks:SetData(lastRows)
    if ranks.empty then
      ranks.empty:SetWordWrap(true)
      local rw = rankCard.body:GetWidth()
      if type(rw) == "number" then ranks.empty:SetWidth(math.max(40, rw - 16)) end
    end

    -- the tiles: a sum of percentages says nothing, so attendance shows the average alone
    local n = board.n or 0
    tiles[1]:Set((n > 0 and not info.percent and not board.lowest) and Legends:Format(ref, board.total) or "-")
    tiles[2]:Set(n > 0 and Legends:Format(ref, math.floor(board.total / n + 0.5)) or "-")
    tiles[3]:Set(board[1] and board[1].name or "-")
    local place, of = Legends:Place(ref, me, period)
    tiles[4]:Set(place and string.format(L["#%d of %d"], place, of) or "-")
  end
end

---------------------------------------------------------------------------
-- Dungeons: the dungeon ledger. Members down the side, one narrow column for
-- every dungeon and raid in level order, a tick where a boss was defeated.
---------------------------------------------------------------------------
local LEDGER_ROW, LEDGER_HEAD, LEDGER_END, LEDGER_NAME = 18, 38, 56, 150 -- (the name column holds "12. First Surname" whole)
local LEDGER_COL, LEDGER_COL_MAX = 24, 30 -- a column: its least and greatest width (room for a three-letter short name)
local MEDAL = 20 -- every column head's picture is this size
local STRIP_H = 92 -- the picked dungeon under the grid: its picture and name, then its ranking

local function openMemberRow(row) if row and row.name then HSQ.MemberCard:Show(row.name) end end

-- The first n letters of a word (letters, not bytes: names may be in any language).
local function letters(s, n)
  local out, count = "", 0
  for ch in tostring(s):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    out, count = out .. ch, count + 1
    if count >= n then break end
  end
  return out
end

-- A place's name in two or three letters, for a column head that has no
-- picture of its own: "Hall of Thanes" is "HT", "Uldaman" is "Ul".
local SMALL_WORDS = { the = true, of = true, ["and"] = true, ["in"] = true }
local function initials(name, most)
  local words = {}
  for word in tostring(name):gmatch("[^%s%-:]+") do
    if not SMALL_WORDS[word:lower()] then words[#words + 1] = word end
  end
  if #words == 0 then return "?" end
  if #words == 1 then return letters(words[1], 2) end
  local out = ""
  for i = 1, math.min(most or 2, #words) do out = out .. letters(words[i], 1) end
  return out
end

-- The short names players use for the old dungeons and raids (three letters at most,
-- so they fit under a column). Keys are Atlas.PlaceKey of the English name.
local SHORT_NAMES = {
  ["ragefire chasm"] = "RFC", ["wailing caverns"] = "WC", ["deadmines"] = "DM", ["shadowfang keep"] = "SFK",
  ["blackfathom deeps"] = "BFD", ["stockade"] = "STK", ["gnomeregan"] = "GNO", ["razorfen kraul"] = "RFK",
  ["scarlet monastery"] = "SM", ["razorfen downs"] = "RFD", ["uldaman"] = "ULD", ["zul'farrak"] = "ZF",
  ["maraudon"] = "MAR", ["sunken temple"] = "ST", ["blackrock depths"] = "BRD", ["lower blackrock spire"] = "LRS",
  ["upper blackrock spire"] = "URS", ["dire maul"] = "DIM", ["scholomance"] = "SCH", ["stratholme"] = "STR",
  ["zul'gurub"] = "ZG", ["ruins of ahn'qiraj"] = "RAQ", ["molten core"] = "MC", ["onyxia's lair"] = "ONY",
  ["shaper's terrace"] = "SHT", ["barrow deeps"] = "BAR", ["hyjal summit"] = "HYJ",
  ["blackwing lair"] = "BWL", ["temple of ahn'qiraj"] = "TAQ", ["naxxramas"] = "NAX",
}

-- The short name of a place for a column head: the known one, else its initials.
local function shortName(inst)
  local key = HSQ.Atlas.PlaceKey(inst.name)
  return SHORT_NAMES[key] or initials(HSQ.Atlas:DisplayName(inst), 3)
end
Logic.ShortName = shortName

-- "Levels 13-18, Dun Morogh" (what the Loot Atlas knows of a place)
local function placeFacts(inst)
  local parts = {}
  parts[1] = inst.raid and L["Raid"] or L["Dungeon"]
  if inst.min and inst.max then parts[#parts + 1] = L["Levels"] .. " " .. inst.min .. "-" .. inst.max end
  if type(inst.zone) == "string" then parts[#parts + 1] = inst.zone end
  return table.concat(parts, DOT)
end

-- The grid itself.
--   grid.ledger = Legends:DungeonLedger(period), grid.picked = the marked column,
--   grid.me = my name, grid.emptyText; grid:Refresh(); onPick(place name)
-- Rows scroll with the mouse wheel; when the window is too narrow for every
-- column, the two arrows (or Shift and the wheel) move through the dungeons.
local function ledgerGrid(parent, onPick)
  local grid = CreateFrame("Frame", nil, parent)
  grid.rows, grid.heads, grid.offset, grid.first = {}, {}, 0, 0
  local skinned = HSQ.Skin and HSQ.Skin:Enabled()
  local tick = tickMark()
  local header = CreateFrame("Frame", nil, grid)
  header:SetPoint("TOPLEFT")
  header:SetPoint("TOPRIGHT")
  header:SetHeight(LEDGER_HEAD)
  if skinned then
    local band = header:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    band:SetColorTexture(HSQ.Skin:Role("band"))
    local line = Util.Crisp(header:CreateTexture(nil, "BORDER"))
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT")
    line:SetColorTexture(HSQ.Skin:Role("rule"))
  end
  local nameHead = oneLine(header, "GameFontNormalSmall")
  nameHead:SetText(L["Member"])
  nameHead:SetPoint("LEFT", 4, 0)
  local endHead = oneLine(header, "GameFontNormalSmall", "RIGHT")
  endHead:SetText(L["Cleared"])
  endHead:SetPoint("RIGHT", -4, 0)
  endHead:SetWidth(LEDGER_END - 4)
  local back = W.Button(header, "<", 18, function() grid:Slide(-1) end, "quiet")
  local forth = W.Button(header, ">", 18, function() grid:Slide(1) end, "quiet")
  W.AttachHelp(back, L["Lower-level dungeons"], L["Shows the dungeons before these. Holding Shift and turning the mouse wheel does the same."])
  W.AttachHelp(forth, L["Higher-level dungeons"], L["Shows the dungeons after these. Holding Shift and turning the mouse wheel does the same."])
  -- the picked dungeon's column is tinted from head to foot
  local over = W.Hall() and CreateFrame("Frame", nil, grid) or grid -- (over the players' dark rows)
  if over ~= grid then
    over:SetAllPoints()
    local level = grid:GetFrameLevel()
    if type(level) == "number" then over:SetFrameLevel(level + 5) end
  end
  local band = over:CreateTexture(nil, "BACKGROUND")
  band:SetColorTexture(HSQ.Skin:Role("wash", 0.16))
  band:Hide()
  local footer = oneLine(grid, "GameFontDisableSmall", "RIGHT")
  footer:SetPoint("BOTTOMRIGHT", grid, "BOTTOMRIGHT", -4, 0)
  local span = oneLine(grid, "GameFontDisableSmall")
  span:SetPoint("BOTTOMLEFT", grid, "BOTTOMLEFT", 4, 0)
  local empty = W.Text(grid, "", "GameFontDisable", "CENTER")
  empty:SetPoint("CENTER", 0, -10)
  empty:SetWordWrap(true)
  empty:Hide()
  grid.empty = empty

  -- how much fits at the size the grid has now
  local geo = { cw = LEDGER_COL, cols = 0, vis = 1, x0 = LEDGER_NAME, nameW = LEDGER_NAME, arrows = false }
  local function geometry()
    local w, h = grid:GetWidth(), grid:GetHeight()
    if type(w) ~= "number" or type(h) ~= "number" then return false end
    local total = grid.ledger and #grid.ledger.places or 0
    local room = math.max(LEDGER_COL, w - LEDGER_NAME - LEDGER_END)
    local cw, cols, arrows = LEDGER_COL, total, false
    if total * LEDGER_COL > room then
      arrows = true
      cols = math.max(1, math.min(total, math.floor((room - 40) / LEDGER_COL)))
    elseif total > 0 then
      cw = math.max(LEDGER_COL, math.min(LEDGER_COL_MAX, math.floor(room / total)))
    end
    geo.cw, geo.cols, geo.arrows = cw, cols, arrows
    -- the names take whatever the columns leave
    geo.nameW = math.max(60, w - LEDGER_END - cols * cw - (arrows and 40 or 0))
    geo.x0 = geo.nameW + (arrows and 20 or 0)
    geo.vis = math.max(1, math.floor((h - LEDGER_HEAD - 14) / LEDGER_ROW))
    geo.w = w
    return true
  end

  local function headTip(b)
    local p = b.place
    if not p then return end
    GameTooltip:SetOwner(b, "ANCHOR_TOP")
    GameTooltip:SetText(plain(HSQ.Atlas:DisplayName(p.inst)), 1, 0.82, 0)
    GameTooltip:AddLine(placeFacts(p.inst), 1, 1, 1, true)
    if p.members > 0 then
      GameTooltip:AddLine(Util.Plural(p.members, L["1 member has defeated a boss here."], L["%d members have defeated a boss here."]), 0.75, 0.75, 0.75, true)
    else
      GameTooltip:AddLine(L["Nobody has defeated a boss here yet."], 0.75, 0.75, 0.75, true)
    end
    GameTooltip:AddLine(L["Click to see this place's ranking."], 0.75, 0.75, 0.75, true)
    GameTooltip:Show()
  end
  local function head(j)
    local b = grid.heads[j]
    if b then return b end
    b = CreateFrame("Button", nil, header)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("wash", 0.30))
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetPoint("TOP", 0, -3)
    b.abbr = oneLine(b, "GameFontNormalSmall", "CENTER")
    b.abbr:SetPoint("BOTTOM", 0, 3)
    b:SetScript("OnClick", function(self) if self.place then onPick(self.place.name) end end)
    b:SetScript("OnEnter", headTip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    grid.heads[j] = b
    return b
  end

  local function rowTip(r)
    local d, ledger = r.data, grid.ledger
    if not (d and ledger) then return end
    GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
    GameTooltip:SetText(d.name, 1, 0.82, 0)
    GameTooltip:AddLine(string.format(L["Cleared %d of %d"], d.cleared, ledger.total) .. DOT
      .. L["Bosses defeated"] .. ": " .. Legends.Num(d.bosses), 1, 1, 1, true)
    -- the places with the most bosses, and on how many days
    local best = {}
    for c, bosses in pairs(d.cells) do best[#best + 1] = { c = c, bosses = bosses } end
    table.sort(best, function(a, b) if a.bosses ~= b.bosses then return a.bosses > b.bosses end return a.c < b.c end)
    for i = 1, math.min(8, #best) do
      local p = ledger.places[best[i].c]
      -- (no days where only the game's own count is known)
      local days = d.days[best[i].c]
      local count = Util.Plural(best[i].bosses, L["1 boss"], L["%d bosses"])
      if days then count = count .. ", " .. Util.Plural(days, L["1 day"], L["%d days"]) end
      GameTooltip:AddDoubleLine(plain(HSQ.Atlas:DisplayName(p.inst)), count, 0.9, 0.9, 0.9, 1, 1, 1)
    end
    if #best > 8 then GameTooltip:AddLine(string.format(L["and %d more"], #best - 8), 0.75, 0.75, 0.75) end
    GameTooltip:Show()
  end
  local function makeRow(i)
    local r = CreateFrame("Button", nil, grid)
    r:SetHeight(LEDGER_ROW)
    r:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -(i - 1) * LEDGER_ROW)
    r:SetPoint("RIGHT", grid, "RIGHT", 0, 0)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("rowHover"))
    W.Stripe(r, i)
    r.sel = r:CreateTexture(nil, "BORDER")
    r.sel:SetAllPoints(); r.sel:SetColorTexture(HSQ.Skin:Role("rowChosen")); r.sel:Hide()
    r.name = oneLine(r, "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", 4, 0)
    r.last = oneLine(r, "GameFontHighlightSmall", "RIGHT")
    r.last:SetPoint("RIGHT", -4, 0)
    r.last:SetWidth(LEDGER_END - 4)
    r.cells = {}
    r:SetScript("OnClick", function(self) openMemberRow(self.data) end)
    r:SetScript("OnEnter", rowTip)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return r
  end

  function grid:Refresh()
    if not geometry() then return end
    local ledger = self.ledger
    local places = ledger and ledger.places or {}
    local rows = ledger and ledger.rows or {}
    local total, cw, cols, x0 = #places, geo.cw, geo.cols, geo.x0
    self.first = math.max(0, math.min(self.first, total - cols))
    self.offset = math.max(0, math.min(self.offset, #rows - geo.vis))
    back:SetShown(geo.arrows)
    forth:SetShown(geo.arrows)
    if geo.arrows then
      back:ClearAllPoints(); back:SetPoint("LEFT", header, "LEFT", geo.nameW, 0)
      forth:ClearAllPoints(); forth:SetPoint("LEFT", header, "LEFT", x0 + cols * cw + 2, 0)
      back:SetEnabledWhy(self.first > 0, L["This is the first place."])
      forth:SetEnabledWhy(self.first + cols < total, L["This is the last place."])
    end
    nameHead:SetWidth(math.max(20, geo.nameW - 8))
    -- the column heads: the place's painting when there is one, its own icon, or its initials
    band:Hide()
    for j = 1, cols do
      local b = head(j)
      local p = places[self.first + j]
      b.place = p
      b:ClearAllPoints()
      b:SetPoint("LEFT", header, "LEFT", x0 + (j - 1) * cw, 0)
      b:SetSize(cw, LEDGER_HEAD)
      if p then
        local inst = p.inst
        local plate = HSQ.Skin and HSQ.Skin:PlacePlate(inst.map, inst.name)
        local own = HSQ.Atlas.ICONS[inst.name]
        -- the same medallion size for all, with the short name under it
        b.tex:SetSize(MEDAL, MEDAL)
        if plate then
          HSQ.Skin:FitPlate(b.tex, plate, MEDAL, MEDAL)
        else
          b.tex:SetTexture(own or (inst.raid and HSQ.Atlas.RAID_ICON or HSQ.Atlas.DUNGEON_ICON))
          b.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        end
        b.tex:Show()
        b.abbr:SetText(plain(shortName(inst)))
        b.abbr:SetWidth(cw + 6)
        -- a short name does not touch its neighbour: the text shrinks to fit the column with a
        -- gap (the box stays wider than the column, so a name is never cut with dots)
        W.FitText(b.abbr, cw - 3, 7)
        b.tex:SetAlpha(p.members > 0 and 1 or 0.45)
        b.abbr:SetAlpha(p.members > 0 and 1 or 0.55)
        if self.picked == self.first + j then
          band:ClearAllPoints()
          band:SetPoint("TOPLEFT", grid, "TOPLEFT", x0 + (j - 1) * cw, 0)
          band:SetSize(cw, LEDGER_HEAD + math.max(1, math.min(geo.vis, #rows)) * LEDGER_ROW)
          band:Show()
        end
        b:Show()
      else
        b:Hide()
      end
    end
    for j = cols + 1, #self.heads do self.heads[j]:Hide() end
    -- the members
    for i = 1, geo.vis do
      local r = self.rows[i]
      if not r then r = makeRow(i); self.rows[i] = r end
      local d = rows[self.offset + i]
      r.data = d
      if d then
        local m = HSQ.Members:Get(d.name)
        for j = #r.cells + 1, cols do r.cells[j] = oneLine(r, "GameFontHighlightSmall", "CENTER") end
        r.words = r.words or { r.last }
        for j = #r.words, #r.cells do r.words[j + 1] = r.cells[j] end
        local wood = W.Person(r, m and m.class, { name = r.name, words = r.words, selected = d.name == self.me })
        r.name:SetText(W.OwnName((self.offset + i) .. ". " .. d.name, W.IsMe(d.name)))
        W.MarkOwn(r, W.IsMe(d.name))
        r.name:SetWidth(math.max(20, geo.nameW - 8))
        local cr, cg, cb = classRGB(m and m.class)
        if cr and not wood then
          if HSQ.Skin then cr, cg, cb = HSQ.Skin:QualityColor(r, cr, cg, cb) end
          r.name:SetTextColor(cr, cg, cb)
        elseif not wood then
          inkColor(r.name, r, "accent")
        end
        r.last:SetText(string.format(L["%d of %d"], d.cleared, total))
        for j = 1, cols do
          local cell = r.cells[j]
          cell:ClearAllPoints()
          cell:SetPoint("LEFT", r, "LEFT", x0 + (j - 1) * cw - 2, 0)
          cell:SetWidth(cw + 4)
          local bosses = d.cells[self.first + j]
          -- a tick for one boss, the number for more (two figures fit; the tooltip has the rest)
          cell:SetText(not bosses and "" or (bosses == 1 and tick or tostring(math.min(bosses, 99))))
          cell:Show()
        end
        for j = cols + 1, #r.cells do r.cells[j]:Hide() end
        r.sel:SetShown(d.name == self.me)
        r:Show()
      else
        r:Hide()
      end
    end
    for i = geo.vis + 1, #self.rows do self.rows[i]:Hide() end
    footer:SetText(#rows > geo.vis and string.format(L["%d-%d of %d (scroll for more)"], self.offset + 1,
      math.min(#rows, self.offset + geo.vis), #rows) or "")
    span:SetText(geo.arrows and string.format(L["Dungeons %d to %d of %d"], self.first + 1, self.first + cols, total) or "")
    empty:SetShown(#rows == 0)
    if #rows == 0 then
      empty:SetWidth(math.max(40, geo.w - 60))
      empty:SetText(self.emptyText or L["Nothing here yet."])
    end
  end
  -- move through the dungeons, half a screen at a time
  function grid:Slide(direction)
    self.first = self.first + direction * math.max(1, math.floor(geo.cols / 2))
    self:Refresh()
  end
  grid:EnableMouseWheel(true)
  grid:SetScript("OnMouseWheel", function(self, delta)
    if geo.arrows and IsShiftKeyDown and IsShiftKeyDown() then
      self.first = self.first - delta * 2
    else
      self.offset = math.max(0, self.offset - delta * 3)
    end
    self:Refresh()
  end)
  grid:SetScript("OnSizeChanged", function(self) self:Refresh() end)
  return grid
end

local function dungeonsTab(f, hall)
  local shownPlace -- the place whose ranking the strip shows

  local periodBtn = periodCycle(f, hall)
  local totals = oneLine(f, "GameFontHighlightSmall")
  -- (said once, here: where the numbers come from)
  local note = W.Text(f, L["From the boss kills the game itself keeps, and from what every member's own Hearthsquare has counted since it was installed."], "GameFontDisableSmall")
  note:SetWordWrap(true)
  note:SetJustifyV("TOP")
  if note.SetMaxLines then note:SetMaxLines(2) end

  local card = W.Card(f)
  local grid = ledgerGrid(card.body, function(name) hall.place = name; f:Refresh() end)
  grid:SetAllPoints()
  HSQ.Help:Anchor("heroes.dungeons.period", periodBtn)
  HSQ.Help:Anchor("heroes.dungeons.grid", card)

  local strip = W.Card(f)
  HSQ.Help:Anchor("heroes.dungeons.strip", strip)
  local sb = strip.body
  local picture = sb:CreateTexture(nil, "ARTWORK")
  picture:SetSize(64, 32)
  picture:SetPoint("TOPLEFT", 0, -2)
  local atlasBtn = W.Button(sb, L["Open in the Loot Atlas"], 170, function()
    if shownPlace and HSQ.LootBrowser then HSQ.LootBrowser:Open({ inst = shownPlace }) end
  end, "stone")
  atlasBtn:SetPoint("TOPRIGHT", 0, -4)
  W.AttachHelp(atlasBtn, L["Open in the Loot Atlas"], L["Shows this place's bosses and what they drop."])
  HSQ.Help:Anchor("heroes.dungeons.atlas", atlasBtn)
  local placeTitle = oneLine(sb, "GameFontNormal")
  placeTitle:SetPoint("TOPLEFT", 72, -3)
  placeTitle:SetPoint("RIGHT", atlasBtn, "LEFT", -8, 0)
  inkColor(placeTitle, sb, "heading")
  local placeLine = oneLine(sb, "GameFontDisableSmall")
  placeLine:SetPoint("TOPLEFT", 72, -20)
  placeLine:SetPoint("RIGHT", atlasBtn, "LEFT", -8, 0)
  local nobody = oneLine(sb, "GameFontDisable")
  nobody:SetPoint("TOPLEFT", 0, -52)
  nobody:SetPoint("RIGHT", sb, "RIGHT", 0, 0)

  -- the picked place's ranking: the first few members side by side
  local chips, chipCount, chipW = {}, 4, 140
  local function chip(i)
    local c = chips[i]
    if c then return c end
    c = CreateFrame("Button", nil, sb)
    local hl = c:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("wash"))
    c.place = oneLine(c, "GameFontNormal", "RIGHT")
    c.place:SetPoint("LEFT", 0, 0)
    c.place:SetWidth(W.Hall() and 19 or 22) -- (clear of the ring round the class picture)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(24, 24)
    c.icon:SetPoint("LEFT", 26, 0)
    c.name = oneLine(c, "GameFontNormal")
    c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 6, 3)
    c.name:SetPoint("RIGHT", c, "RIGHT", -4, 0)
    c.line = oneLine(c, "GameFontDisableSmall")
    c.line:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 6, -3)
    c.line:SetPoint("RIGHT", c, "RIGHT", -4, 0)
    c:SetScript("OnClick", function(self) openMemberRow(self.row) end)
    c:SetScript("OnEnter", function(self)
      local r = self.row
      if not r then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(r.name, 1, 0.82, 0)
      local count = Util.Plural(r.value, L["1 boss defeated here"], L["%d bosses defeated here"])
      if r.days then count = count .. ", " .. Util.Plural(r.days, L["on 1 day"], L["on %d days"]) end
      GameTooltip:AddLine(count, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    chips[i] = c
    return c
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    hall.fit()
    put(periodBtn, f, 0, 16, 130, 24)
    totals:ClearAllPoints()
    totals:SetPoint("TOPLEFT", f, "TOPLEFT", 142, -4)
    totals:SetPoint("RIGHT", f, "RIGHT", -2, 0)
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", f, "TOPLEFT", 142, -20)
    note:SetPoint("RIGHT", f, "RIGHT", -2, 0)
    note:SetHeight(24)
    local top = 40 + GAP
    put(card, f, 0, top, w, h - top - STRIP_H - GAP)
    put(strip, f, 0, h - STRIP_H, w, STRIP_H)
    chipCount = math.max(1, math.min(8, math.floor((w - 24) / 136)))
    chipW = math.floor((w - 24) / chipCount)
  end
  f:SetScript("OnSizeChanged", function() layout(); grid:Refresh() end)

  function f:Refresh()
    layout()
    local period = hall.period
    periodBtn:SetValue(period)
    local me = HSQ.Members.me
    local ledger = Legends:DungeonLedger(period)
    -- the place whose ranking shows: the one clicked, else the first anybody has a boss in
    local picked
    for i, p in ipairs(ledger.places) do
      if p.name == hall.place then picked = i; break end
    end
    if not picked then
      for i, p in ipairs(ledger.places) do
        if p.members > 0 then picked = i; break end
      end
    end
    if not picked and ledger.places[1] then picked = 1 end
    grid.ledger, grid.picked, grid.me = ledger, picked, me
    grid.emptyText = period == "all"
      and L["No dungeon bosses are known yet. The ledger fills in as members run dungeons and raids."]
      or L["No dungeon bosses were counted in this period."]
    grid:Refresh()
    totals:SetText(string.format(L["Dungeons cleared: %d of %d"], ledger.cleared, ledger.total) .. DOT
      .. L["Bosses defeated"] .. ": " .. Legends.Num(ledger.bosses) .. DOT
      .. Util.Plural(#ledger.rows, L["1 member"], L["%d members"]))

    -- the picked place
    local p = picked and ledger.places[picked] or nil
    shownPlace = p and p.name or nil
    atlasBtn:SetShown(p ~= nil and HSQ.LootBrowser ~= nil)
    picture:SetShown(p ~= nil)
    local board = p and Legends:DungeonBoard(p.name, period) or {}
    if p then
      local inst = p.inst
      local plate = HSQ.Skin and HSQ.Skin:PlacePlate(inst.map, inst.name)
      if plate then
        HSQ.Skin:FitPlate(picture, plate, 64, 32)
      else
        picture:SetTexture(HSQ.Atlas:Icon(inst))
        picture:SetTexCoord(0.07, 0.93, 0.285, 0.715)
      end
      placeTitle:SetText(plain(HSQ.Atlas:DisplayName(inst)))
      local line = placeFacts(inst)
      if p.members > 0 then
        line = line .. DOT .. Util.Plural(p.members, L["1 member"], L["%d members"]) .. ", "
          .. Util.Plural(p.bosses, L["1 boss"], L["%d bosses"])
      end
      placeLine:SetText(line)
      nobody:SetText(#board == 0 and L["Nobody has defeated a boss here yet."] or "")
    else
      placeTitle:SetText("")
      placeLine:SetText("")
      nobody:SetText(L["The Loot Atlas lists no dungeons yet."])
    end
    -- the ranking: the first few, and my own place at the end when I am further down
    local shown, mine = {}, nil
    for i, r in ipairs(board) do
      if i <= chipCount then shown[i] = { place = i, row = r } end
      if r.name == me then mine = i end
    end
    if mine and mine > chipCount then shown[chipCount] = { place = mine, row = board[mine] } end
    -- (few members here: each takes more of the row, so a whole name fits instead of ending in "...")
    local wide = chipW
    if #shown > 0 and #shown < chipCount then wide = math.min(260, math.floor(chipW * chipCount / #shown)) end
    for i = 1, math.max(chipCount, #chips) do
      local s = shown[i]
      if s then
        local c = chip(i)
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", sb, "TOPLEFT", (i - 1) * wide, -42)
        c:SetSize(wide - 4, 34)
        c.row = s.row
        local m = HSQ.Members:Get(s.row.name)
        W.Place(c, c.place, s.place, s.place .. ".")
        HSQ.MemberCard.ClassIcon(c.icon, m and m.class)
        W.RingIcon(c.icon)
        local wood = W.Person(c, m and m.class, { name = c.name, icon = c.icon, words = { c.line } })
        c.name:SetText(s.row.name)
        local cr, cg, cb = classRGB(m and m.class)
        if cr and not wood then
          if HSQ.Skin then cr, cg, cb = HSQ.Skin:QualityColor(c, cr, cg, cb) end
          c.name:SetTextColor(cr, cg, cb)
        elseif not wood then
          inkColor(c.name, c, "accent")
        end
        c.line:SetText(Util.Plural(s.row.value, L["1 boss"], L["%d bosses"]))
        c:Show()
      elseif chips[i] then
        chips[i].row = nil
        chips[i]:Hide()
      end
    end
  end
end

---------------------------------------------------------------------------
-- Gear: members ranked by item level, with their enchantments and how much
-- they gained in a month. Only gear that members share is used.
---------------------------------------------------------------------------
local function gearTab(f, hall)
  local periodBtn = periodCycle(f, hall)
  local note = W.Text(f, "", "GameFontDisableSmall")
  note:SetWordWrap(true)
  note:SetJustifyV("TOP")
  if note.SetMaxLines then note:SetMaxLines(3) end

  local tiles = {
    W.StatTile(f, icon("helmet", "INV_Helmet_03"), L["Average item level"]),
    tileTip(W.StatTile(f, icon("laurel", "INV_Misc_Token_ArgentCrusade"), L["Highest item level"])),
    tileTip(W.StatTile(f, icon("gem", "INV_Misc_Gem_Amethyst_02"), L["Fully enchanted"])),
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Members listed"]),
  }

  local card = W.Card(f)
  local list = hallTable(card.body, {
    { key = "place", label = "#", width = 40, align = "RIGHT" },
    { key = "name", label = "Member", width = 100, flex = true, kind = "member" },
    { key = "ilvl", label = "Item level", width = 92, kind = "meter" },
    { key = "enchants", label = "Enchanted", width = 62, align = "CENTER" },
    { key = "change", label = "This month", width = 66, align = "RIGHT" },
  }, 22)
  list:SetAllPoints()

  -- the card on the right: the guild's average, who has the most gear enchanted, who climbed most
  local side = W.Card(f, L["Standouts"])
  local blocks = {}
  for i = 1, 3 do
    local b = CreateFrame("Button", nil, side.body)
    b:SetPoint("TOPLEFT", side.body, "TOPLEFT", 0, -(i - 1) * 62)
    b:SetPoint("RIGHT", side.body, "RIGHT", 0, 0)
    b:SetHeight(58)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("rowHover"))
    b.label = W.Text(b, "", "GameFontDisableSmall")
    b.label:SetPoint("TOPLEFT", 2, -2)
    b.label:SetPoint("RIGHT", b, "RIGHT", -2, 0)
    b.label:SetWordWrap(false)
    b.value = W.Text(b, "", "GameFontNormal")
    b.value:SetPoint("TOPLEFT", b.label, "BOTTOMLEFT", 0, -3)
    b.value:SetPoint("RIGHT", b, "RIGHT", -2, 0)
    b.value:SetWordWrap(false)
    b.detail = W.Text(b, "", "GameFontHighlightSmall")
    b.detail:SetPoint("TOPLEFT", b.value, "BOTTOMLEFT", 0, -2)
    b.detail:SetPoint("RIGHT", b, "RIGHT", -2, 0)
    b.detail:SetWordWrap(false)
    b:SetScript("OnClick", function(self) if self.who then HSQ.MemberCard:Show(self.who) end end)
    blocks[i] = b
  end
  HSQ.Help:Anchor("heroes.gear.standouts", side)
  HSQ.Help:Anchor("heroes.gear.period", periodBtn)
  HSQ.Help:Anchor("heroes.gear.tiles", tiles[1], tiles[4])
  HSQ.Help:Anchor("heroes.gear.table", card)

  local function layout()
    local w, h = size(f)
    if not w then return end
    hall.fit()
    put(periodBtn, f, 0, 16, 130, 24)
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", f, "TOPLEFT", 142, -4)
    note:SetPoint("RIGHT", f, "RIGHT", -2, 0)
    note:SetHeight(38)
    local top = 40 + GAP
    W.LayoutTiles(f, tiles, GAP, top)
    top = top + TILE_H + GAP
    local sideW = 170
    put(card, f, 0, top, w - sideW - GAP, h - top)
    put(side, f, w - sideW, top, sideW, h - top)
  end
  f:SetScript("OnSizeChanged", function() layout(); list:Refresh() end)

  -- one standout: a label, a name in its class color (or a dash) and a detail line
  local function standout(b, label, name, detail)
    b.label:SetText(label)
    b.who = name
    if name then
      b.value:SetText(name)
      local m = HSQ.Members:Get(name)
      local cr, cg, cb = classRGB(m and m.class)
      if cr then
        if HSQ.Skin then cr, cg, cb = HSQ.Skin:QualityColor(b, cr, cg, cb) end
        b.value:SetTextColor(cr, cg, cb)
      else
        inkColor(b.value, b, "accent")
      end
    else
      b.value:SetText("-")
      inkColor(b.value, b, "muted")
    end
    b.detail:SetText(detail or "")
  end

  function f:Refresh()
    layout()
    local period = hall.period
    periodBtn:SetValue(period)
    local me = HSQ.Members.me
    local board = Legends:GearBoard(period)
    list:SetHead("change", period == "last" and L["Last month"] or L["This month"])
    local rows = {}
    local values = {}
    for i, r in ipairs(board) do values[i] = r.ilvl end
    local places = Logic.Places(values)
    local listed = {}
    for i, r in ipairs(board) do
      local place = places[i].place
      listed[r.name] = true
      local m = HSQ.Members:Get(r.name)
      local change = ""
      if r.change and r.change > 0 then change = "+" .. r.change
      elseif r.change and r.change < 0 then change = tostring(r.change)
      elseif r.change then change = "0" end
      rows[i] = { place = places[i].tied and (place .. " " .. L["tied"]) or (place .. "."), name = r.name, member = r.name, own = W.IsMe(r.name), class = m and m.class, ilvl = r.ilvl,
        meter = { fraction = board.best > 0 and r.ilvl / board.best or 0, full = place == 1 },
        enchants = r.total > 0 and string.format(L["%d of %d"], r.done, r.total) or "",
        change = change, selected = r.name == me, onClick = openMemberRow,
        tooltip = { title = r.name, body = string.format(L["Item level %d"], r.ilvl)
          .. (r.total > 0 and ("\n" .. string.format(L["Enchanted: %d of %d"], r.done, r.total)) or "")
          .. (r.t and ("\n" .. string.format(L["Gear seen: %s"], ago(r.t))) or "") } }
    end
    -- everyone else in the guild is listed too, after those with numbers: a row says why it has none
    local rest = {}
    for _, m in ipairs(HSQ.Members:List("name")) do
      if type(m.name) == "string" and not listed[m.name] then rest[#rest + 1] = m end
    end
    for _, m in ipairs(rest) do
      local private = m.name ~= me and HSQ.Privacy:Asked(m.name, "gear")
      rows[#rows + 1] = { place = "-", name = m.name, member = m.name, own = W.IsMe(m.name), class = m.class, ilvl = private and L["Private"] or L["Not shared"],
        meter = { fraction = 0 }, enchants = "", change = "", selected = m.name == me, onClick = openMemberRow,
        tooltip = { title = m.name, body = private and L["This member keeps their gear private."]
          or L["No gear from this member yet. It arrives when they are online with Hearthsquare."] } }
    end
    list.emptyText = L["No shared gear yet. It fills in as members with Hearthsquare are asked for theirs, a few at a time while this page is open."]
    list:SetData(rows)

    local hi = Logic.GearHighlights(board)
    standout(blocks[1], L["Guild average"], nil, Util.Plural(board.n, L["1 member counted"], L["%d members counted"]))
    blocks[1].value:SetText(hi.avg and string.format(L["Item level %d"], hi.avg) or "-")
    standout(blocks[2], L["Best enchanted"], hi.enchanted and hi.enchanted.name or nil,
      hi.enchanted and string.format(L["Enchanted: %d of %d"], hi.enchanted.done, hi.enchanted.total) or L["Nobody has shared enchantments yet."])
    standout(blocks[3], period == "last" and L["Biggest climb last month"] or L["Biggest climb this month"], hi.climb and hi.climb.name or nil,
      hi.climb and string.format(L["+%d item levels"], hi.climb.change) or L["Nobody has climbed yet."])

    tiles[1]:Set(board.n > 0 and math.floor(board.sum / board.n + 0.5) or "-")
    tiles[2]:Set(board[1] and board[1].ilvl or "-")
    tiles[2].tipTitle = board[1] and board[1].name or nil
    tiles[3]:Set(board.n > 0 and string.format(L["%d of %d"], board.enchanted, board.n) or "-")
    tiles[3].tipTitle = L["Fully enchanted"]
    tiles[3].tipBody = L["Members whose chest, cloak, wrists, hands, feet and weapons are all enchanted."]
    tiles[4]:Set(board.n)
    local lines = {}
    if board.private > 0 then
      lines[#lines + 1] = Util.Plural(board.private, L["1 member keeps their gear private."], L["%d members keep their gear private."])
    end
    lines[#lines + 1] = L["Item levels come from the gear members share. The change counts from the first time your Hearthsquare saw their gear in the month."]
    note:SetText(table.concat(lines, " "))
  end
  -- opening the page asks a few online members for their gear (rate-limited)
  f:SetScript("OnShow", function() Legends:AskGear(false) end)
end

---------------------------------------------------------------------------
-- PvP: honorable kills, highest rank, duels and battlegrounds, member by member
---------------------------------------------------------------------------
local function pvpTab(f, hall)
  local periodBtn = periodCycle(f, hall)
  local note = W.Text(f, "", "GameFontDisableSmall")
  note:SetWordWrap(true)
  note:SetJustifyV("TOP")
  if note.SetMaxLines then note:SetMaxLines(3) end

  local tiles = {
    W.StatTile(f, icon("swords", "INV_BannerPVP_02"), L["Honorable kills"]),
    W.StatTile(f, icon("shield", "Ability_DualWield"), L["Duels won"]),
    W.StatTile(f, icon("banner", "INV_BannerPVP_01"), L["Battlegrounds played"]),
    tileTip(W.StatTile(f, icon("laurel", "INV_Misc_Token_ArgentCrusade"), L["Highest rank"])),
  }

  local card = W.Card(f)
  local list = hallTable(card.body, {
    { key = "place", label = "#", width = 26, align = "RIGHT" },
    { key = "name", label = "Member", width = 110, flex = true, kind = "member" },
    { key = "hk", label = "Honorable kills", width = 90, align = "RIGHT" },
    { key = "rank", label = "Highest rank", width = 76, align = "RIGHT" },
    { key = "won", label = "Duels won", width = 62, align = "RIGHT" },
    { key = "lost", label = "Duels lost", width = 62, align = "RIGHT" },
    { key = "bgs", label = "Battlegrounds", width = 80, align = "RIGHT" },
  }, 22)
  list:SetAllPoints()
  HSQ.Help:Anchor("heroes.pvp.period", periodBtn)
  HSQ.Help:Anchor("heroes.pvp.tiles", tiles[1], tiles[4])
  HSQ.Help:Anchor("heroes.pvp.table", card)

  local function layout()
    local w, h = size(f)
    if not w then return end
    hall.fit()
    put(periodBtn, f, 0, 16, 130, 24)
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", f, "TOPLEFT", 142, -4)
    note:SetPoint("RIGHT", f, "RIGHT", -2, 0)
    note:SetHeight(38)
    local top = 40 + GAP
    W.LayoutTiles(f, tiles, GAP, top)
    top = top + TILE_H + GAP
    put(card, f, 0, top, w, h - top)
  end
  f:SetScript("OnSizeChanged", function() layout(); list:Refresh() end)

  -- a rank as players say it, with the game's own name for it when it has one
  local function rankName(rank)
    if type(_G.GetPVPRankInfo) ~= "function" then return nil end
    local ok, name = pcall(_G.GetPVPRankInfo, rank + 4)
    if ok and type(name) == "string" and name ~= "" and not Util.IsSecret(name) then return name end
    return nil
  end

  function f:Refresh()
    layout()
    local period = hall.period
    periodBtn:SetValue(period)
    local me = HSQ.Members.me
    local board = Legends:PvP(period)
    local function num(v) return v and Legends.Num(v) or "" end
    local rows = {}
    for i, r in ipairs(board) do
      local m = HSQ.Members:Get(r.name)
      local title = r.rank > 0 and rankName(r.rank) or nil
      rows[i] = { place = i .. ".", name = r.name, member = r.name, own = W.IsMe(r.name), class = m and m.class, hk = num(r.hk),
        rank = r.rank > 0 and string.format(L["Rank %d"], r.rank) or "", won = num(r.won), lost = num(r.lost), bgs = num(r.bgs),
        selected = r.name == me, onClick = openMemberRow,
        tooltip = { title = r.name, body = (m and levelClass(m) or "") .. (title and ("\n" .. L["Highest rank"] .. ": " .. plain(title)) or "") } }
    end
    list.emptyText = period == "all" and L["PvP records appear as guildmates share their statistics."]
      or L["No numbers for this period yet. A month is counted from the first numbers your Hearthsquare saw."]
    list:SetData(rows)

    tiles[1]:Set(board.n > 0 and Legends.Num(board.hk) or "-")
    tiles[2]:Set(board.unknown.won and "-" or Legends.Num(board.won))
    tiles[3]:Set(board.unknown.bgs and "-" or Legends.Num(board.bgs))
    tiles[4]:Set(board.best > 0 and string.format(L["Rank %d"], board.best) or "-")
    tiles[4].tipTitle = board.bestName
    tiles[4].tipBody = board.best > 0 and (rankName(board.best) or "") or nil
    local lines = {}
    if period ~= "all" then
      if board.periodless then
        lines[#lines + 1] = L["Honorable kills"] .. ": " .. L["This number isn't kept by month: it's the all-time total."]
      end
      lines[#lines + 1] = L["The highest rank is always the highest ever reached."]
    end
    lines[#lines + 1] = L["Members who keep their statistics private are not listed."]
    note:SetText(table.concat(lines, " "))
  end
  f:SetScript("OnShow", function() Heroes:Ask(false); Legends:Ask(false) end)
end

---------------------------------------------------------------------------
-- Reputation: how members stand with the game's factions (World/Reputation.lua;
-- only members who share their reputations)
---------------------------------------------------------------------------
local function reputationTab(f, hall)
  local Reputation = HSQ.Reputation
  local tiles = {
    tileTip(W.StatTile(f, icon("handshake", "INV_Misc_GroupNeedMore"), L["Factions met"])),
    tileTip(W.StatTile(f, icon("crown", "INV_Crown_01"), L["Exalted"])),
    tileTip(W.StatTile(f, icon("laurel", "INV_Misc_Token_ArgentCrusade"), L["Revered or higher"])),
    tileTip(W.StatTile(f, icon("star", "Spell_Holy_SurgeOfLight"), L["Honored or higher"])),
  }
  tiles[1].tipTitle = L["Factions met"]
  tiles[1].tipBody = L["Different factions that at least one member has met."]
  tiles[2].tipTitle = L["Exalted"]
  tiles[2].tipBody = L["Exalted standings of all listed members, added together."]
  tiles[3].tipTitle = L["Revered or higher"]
  tiles[3].tipBody = L["Revered and exalted standings of all listed members, added together."]
  tiles[4].tipTitle = L["Honored or higher"]
  tiles[4].tipBody = L["Honored, revered and exalted standings of all listed members, added together."]
  local note = oneLine(f, "GameFontDisableSmall")

  local card = W.Card(f)
  local list = hallTable(card.body, {
    { key = "name", label = "Member", width = 120, flex = true, kind = "member" },
    { key = "exalted", label = "Exalted", width = 60, align = "RIGHT" },
    { key = "revered", label = "Revered", width = 60, align = "RIGHT" },
    { key = "honored", label = "Honored", width = 60, align = "RIGHT" },
    { key = "friendly", label = "Friendly", width = 60, align = "RIGHT" },
    { key = "met", label = "Factions met", width = 76, align = "RIGHT" },
    { key = "read", label = "Read", width = 80, align = "RIGHT" },
  }, 22)
  list:SetAllPoints()
  HSQ.Help:Anchor("heroes.reputation.tiles", tiles[1], tiles[4])
  HSQ.Help:Anchor("heroes.reputation.table", card)

  local function layout()
    local w, h = size(f)
    if not w then return end
    hall.fit()
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + 6
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -top)
    note:SetPoint("RIGHT", f, "RIGHT", -2, 0)
    top = top + 14 + 6
    put(card, f, 0, top, w, h - top)
  end
  f:SetScript("OnSizeChanged", function() layout(); list:Refresh() end)

  function f:Refresh()
    layout()
    local me = HSQ.Members.me
    -- (a board that cannot be built is an empty board: the page still draws, with its empty line)
    local empty = { n = 0, factions = 0, exalted = 0, revered = 0, honored = 0, private = 0 }
    local board = empty
    if Reputation then
      local ok, got = HSQ.SafeCall(Reputation.Summary, Reputation)
      if ok and type(got) == "table" then board = got end
    end
    local function count(n) return n > 0 and n or "" end
    local rows = {}
    for i, r in ipairs(board) do
      local m = HSQ.Members:Get(r.name)
      rows[i] = { name = r.name, member = r.name, own = W.IsMe(r.name), class = m and m.class, exalted = count(r.exalted), revered = count(r.revered),
        honored = count(r.honored), friendly = count(r.friendly), met = r.met, read = ago(r.t),
        selected = r.name == me, onClick = openMemberRow,
        tooltip = { title = r.name, body = string.format(L["Read on %s"], date("%d %b %Y", r.t)) } }
    end
    list.emptyText = L["No reputations yet. They arrive from online members who share them, a moment after this page opens."]
    list:SetData(rows)
    tiles[1]:Set(board.n > 0 and board.factions or "-")
    tiles[2]:Set(board.n > 0 and board.exalted or "-")
    tiles[3]:Set(board.n > 0 and board.revered or "-")
    tiles[4]:Set(board.n > 0 and board.honored or "-")
    local text = Util.Plural(board.n, L["1 member shares their reputations."], L["%d members share their reputations."])
      .. " " .. string.format(L["Kept private: %d."], board.private)
    if not HSQ.Privacy:Allows("reputation") then text = text .. " " .. L["Yours are private: you are not listed."] end
    note:SetText(text)
  end
  -- opening the page reads my own standings and asks the guild for theirs (both rate-limited)
  -- (inside SafeCall, which reports the error but carries on: a failed read or send must never stop the tab from drawing, the tab
  -- row shows a tab's page before it refreshes it)
  f:SetScript("OnShow", function() if Reputation then HSQ.SafeCall(Reputation.Ask, Reputation, false) end end)
  layout()
end

---------------------------------------------------------------------------
-- My legend: my titles, the ones within reach, and my numbers head to head
-- with a guildmate's (with my place on each board)
---------------------------------------------------------------------------
local RIVALS = 150 -- guildmates offered in the "Against" menu (online ones first)

local function mineTab(f, hall, nav)
  local shared = true
  local rivalStamp -- the menu of guildmates is rebuilt only when the guild's numbers or the roster changed
  local tick = tickMark()
  local tiles = {
    W.StatTile(f, icon("laurel", "INV_Misc_Token_ArgentCrusade"), L["Titles held"]),
    tileTip(W.StatTile(f, icon("trophy", "INV_Misc_Head_Dragon_01"), L["Best place"])),
    tileTip(W.StatTile(f, icon("hourglass", "INV_Misc_PocketWatch_01"), L["Closest title"])),
    W.StatTile(f, icon("eye", "INV_Misc_Eye_01"), L["Your statistics"]),
  }

  local held = W.Card(f, L["Your titles"])
  -- the way into my journey (World/Journey.lua): the road of my levels in numbers
  local journeyBtn = W.Button(held, L["My journey"], 110, function()
    if HSQ.Journey and HSQ.Journey.Show then HSQ.Journey:Show() end
  end, "stone")
  journeyBtn:SetPoint("TOPRIGHT", held, "TOPRIGHT", -10, -7)
  W.WidenToWords(journeyBtn)
  held.title:SetPoint("RIGHT", journeyBtn, "LEFT", -8, 0)
  held.title:SetWordWrap(false)
  W.AttachHelp(journeyBtn, L["My journey"],
    L["Opens your journey: the road of your levels, your fights, your adventures and your companions. Only you see it."])
  local heldList = W.RichList(held.body, 36)
  heldList.rightWidth = 70
  heldList.emptyText = L["No titles yet. The ones within reach are listed below."]
  fill(heldList, held.body)
  -- with statistics kept private there are no titles: the card says so and offers the way to the setting
  local shareText = W.Text(held.body, "", "GameFontDisableSmall")
  shareText:SetWordWrap(true)
  shareText:SetJustifyV("TOP")
  shareText:SetPoint("TOPLEFT", 0, 0)
  shareText:SetPoint("RIGHT", held.body, "RIGHT", 0, 0)
  local shareBtn = W.Button(held.body, L["Privacy settings"], 150, function() HSQ.MainWindow:Open("settings") end, "stone")
  shareBtn:SetPoint("BOTTOMLEFT", 0, 0)
  W.AttachHelp(shareBtn, L["Privacy settings"],
    L["Opens Settings. Under Privacy, \"Share my statistics and titles\" decides whether your numbers count here."])

  -- under my titles: the next few within reach, a bar each, in whatever room the titles leave
  local NEXT_ROW, NEXT_HEAD, NEXT_MAX = 34, 20, 3
  local nextBox = CreateFrame("Frame", nil, held.body)
  nextBox:SetPoint("BOTTOMLEFT", held.body, "BOTTOMLEFT", 0, 0)
  nextBox:SetPoint("BOTTOMRIGHT", held.body, "BOTTOMRIGHT", 0, 0)
  nextBox.head = W.Text(nextBox, L["Next within reach"], "GameFontNormalSmall")
  nextBox.head:SetPoint("TOPLEFT", 2, 0)
  inkColor(nextBox.head, nextBox, "heading")
  nextBox.rows = {}
  for i = 1, NEXT_MAX do
    local r = CreateFrame("Button", nil, nextBox)
    r:SetPoint("TOPLEFT", nextBox, "TOPLEFT", 0, -(NEXT_HEAD + (i - 1) * NEXT_ROW))
    r:SetPoint("RIGHT", nextBox, "RIGHT", 0, 0)
    r:SetHeight(NEXT_ROW - 2)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("rowHover"))
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(24, 24)
    r.icon:SetPoint("LEFT", 2, 0)
    r.right = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
    r.right:SetPoint("TOPRIGHT", -2, -2)
    r.title = W.Text(r, "", "GameFontHighlightSmall")
    r.title:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, 0)
    r.title:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
    r.title:SetWordWrap(false)
    r.meter = W.Meter(r, 100, 8)
    r.meter:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, 0)
    r.meter:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r:SetScript("OnClick", function(self) if self.ref then openBoard(hall, nav, self.ref) end end)
    r:SetScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(self.tip.title or "", 1, 0.82, 0)
      if self.tip.body then GameTooltip:AddLine(self.tip.body, 1, 1, 1, true) end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    nextBox.rows[i] = r
  end
  local heldCount, nextItems = 0, {}
  -- how many bars fit under the titles right now; the titles list gives up that room
  local function placeNext()
    local bh = held.body:GetHeight()
    local fit = 0
    if type(bh) == "number" and shared then
      fit = math.min(#nextItems, NEXT_MAX, math.floor((bh - math.max(1, heldCount) * 36 - NEXT_HEAD) / NEXT_ROW))
    end
    fit = math.max(0, fit)
    nextBox:SetShown(fit > 0)
    nextBox:SetHeight(NEXT_HEAD + fit * NEXT_ROW)
    fill(heldList, held.body, fit > 0 and (NEXT_HEAD + fit * NEXT_ROW + 6) or 12)
    for i = 1, NEXT_MAX do
      local r, c = nextBox.rows[i], nextItems[i]
      r:SetShown(i <= fit and c ~= nil)
    end
  end

  local reach = W.Card(f, L["Within reach"])
  local reachList = W.RichList(reach.body, 36)
  reachList.rightWidth = 80
  reachList.emptyText = L["Nothing within reach yet."]
  fill(reachList, reach.body)

  -- Head to head: my numbers beside a guildmate's, the better one ticked, and
  -- my place on each board.
  local versus = W.Card(f, L["Head to head"])
  local score = oneLine(versus, "GameFontDisableSmall", "RIGHT")
  score:SetPoint("TOPRIGHT", versus, "TOPRIGHT", -14, -16)
  versus.title:SetPoint("RIGHT", score, "LEFT", -8, 0)
  versus.title:SetWordWrap(false)
  local rivalBtn = W.Cycle(versus.body, 170, { { value = "", label = "Nobody yet" } }, function(v)
    hall.rival = v ~= "" and v or nil
    f:Refresh()
  end)
  W.Label(versus.body, L["Against"], rivalBtn)
  local periodBtn = periodCycle(versus.body, hall, f)
  local list = hallTable(versus.body, {
    { key = "label", label = "Statistic", width = 96, flex = true },
    { key = "mine", label = "You", width = 72, align = "RIGHT" },
    { key = "theirs", label = "Guildmate", width = 72, align = "RIGHT" },
    { key = "place", label = "Your place", width = 70, align = "RIGHT" },
  }, 22)
  list:SetPoint("TOPLEFT", 0, -46)
  list:SetPoint("BOTTOMRIGHT", 0, 0)
  list.emptyText = L["No numbers to compare yet."]
  HSQ.Help:Anchor("heroes.mine.tiles", tiles[1], tiles[4])
  HSQ.Help:Anchor("heroes.mine.titles", held)
  HSQ.Help:Anchor("heroes.mine.reach", reach)
  HSQ.Help:Anchor("heroes.mine.versus", versus)
  HSQ.Help:Anchor("heroes.mine.rival", rivalBtn)

  local function open(row) openBoard(hall, nav, row.ref) end

  local function layout()
    local w, h = size(f)
    if not w then return end
    hall.fit()
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    -- my titles and the ones within reach on the left; the comparison keeps the larger side
    local leftW = math.max(230, math.floor((w - GAP) * 0.40))
    local rightW = w - leftW - GAP
    local half = math.floor((h - top - GAP) / 2)
    put(held, f, 0, top, leftW, half)
    put(reach, f, 0, top + half + GAP, leftW, h - top - half - GAP)
    put(versus, f, leftW + GAP, top, rightW, h - top)
    local bodyW = rightW - 24
    put(rivalBtn, versus.body, 0, 16, math.max(100, math.min(170, bodyW - 138)), 24)
    put(periodBtn, versus.body, math.max(110, bodyW - 130), 16, 130, 24)
    -- the card's title keeps the room its words need; the score line takes what is left
    local tw = versus.title and versus.title.GetUnboundedStringWidth and versus.title:GetUnboundedStringWidth()
    if type(tw) ~= "number" or tw <= 0 then tw = textWidth(versus.title) or 120 end
    score:SetWidth(math.max(40, rightW - 28 - math.ceil(tw) - 12))
    fitEmpty(heldList, leftW - 24, true)
    fitEmpty(reachList, leftW - 24, true)
    placeNext()
  end
  f:SetScript("OnSizeChanged", function() layout(); list:Refresh() end)

  -- The guildmates to compare with: members who share their statistics, the
  -- ones online first, each group by name.
  local function rivals(me)
    local on, off = {}, {}
    for _, name in ipairs(Legends:Sharers()) do
      if name ~= me then
        local m = HSQ.Members:Get(name)
        local group = (m and m.online) and on or off
        group[#group + 1] = name
      end
    end
    local opts, listed = {}, {}
    for _, group in ipairs({ on, off }) do
      for _, name in ipairs(group) do
        if #opts < RIVALS then
          opts[#opts + 1] = { value = name, label = name }
          listed[name] = true
        end
      end
    end
    return opts, listed
  end

  -- Who to compare with before anybody was picked: the member just ahead of
  -- me on the first board I am on (the one to catch), else the one just behind.
  local function nearest(me, known)
    for _, r in ipairs(Legends:VersusRefs()) do
      local board = Legends:Board(r.ref, "all")
      for i, row in ipairs(board) do
        if row.name == me then
          local ahead, behind = board[i - 1], board[i + 1]
          if ahead and known[ahead.name] then return ahead.name end
          if behind and known[behind.name] then return behind.name end
          break
        end
      end
    end
    return nil
  end

  function f:Refresh()
    local me = HSQ.Members.me
    local period = hall.period
    shared = HSQ.Privacy:Allows("stats") and true or false
    layout()
    periodBtn:SetValue(period)
    heldList:SetShown(shared)
    shareBtn:SetShown(not shared)
    shareText:SetShown(not shared)
    shareText:SetText(shared and "" or L["Your statistics are private: you are not ranked and earn no titles."])

    -- my titles (and for how long, when that is known)
    local mine = Legends:TitlesOf(me, period)
    local rows = {}
    for i, t in ipairs(mine) do
      local path, whole = legendIcon(t.def)
      local line = L[t.def.line]
      local since = period == "all" and Legends:HeldSince(t.def.key, me) or nil
      if since then
        local days = math.floor((Util.Now() - since) / 86400)
        line = days <= 0 and L["Held since today"] or Util.Plural(days, L["Held for 1 day"], L["Held for %d days"])
      end
      rows[i] = { ref = t.ref, setIcon = function(tex) showIcon(tex, path, whole) end, title = L[t.def.title], line = line,
        right = Legends:Format(t.ref, t.value), tooltip = { title = L[t.def.title], body = L[t.def.line] .. "\n" .. boardLabel(t.ref) },
        onClick = open }
    end
    heldCount = #mine
    heldList:SetData(rows)

    -- the titles I am closest to taking
    local closest = Legends:Closest(me, 8, period)
    nextItems = closest
    for i = 1, NEXT_MAX do
      local c, r = closest[i], nextBox.rows[i]
      if c then
        local t = c.title
        local path, whole = legendIcon(t.def)
        showIcon(r.icon, path, whole)
        r.ref = t.ref
        r.title:SetText(L[t.def.title])
        r.right:SetText(string.format(t.def.lowest and L["%s too many"] or L["%s to go"], Legends:Format(t.ref, c.gap)))
        r.meter:Set(Logic.Progress(t.def.lowest, c.mine, t.value))
        r.tip = { title = L[t.def.title], body = string.format(L["%s has %s, you have %s"], plain(t.holders[1] or "?"), Legends:Format(t.ref, t.value), Legends:Format(t.ref, c.mine)) }
      else
        r.ref, r.tip = nil, nil
      end
    end
    placeNext()
    rows = {}
    for i, c in ipairs(closest) do
      local t = c.title
      local path, whole = legendIcon(t.def)
      rows[i] = { ref = t.ref, setIcon = function(tex) showIcon(tex, path, whole) end, title = L[t.def.title],
        line = string.format(L["%s has %s, you have %s"], plain(t.holders[1] or "?"), Legends:Format(t.ref, t.value), Legends:Format(t.ref, c.mine)),
        right = string.format(t.def.lowest and L["%s too many"] or L["%s to go"], Legends:Format(t.ref, c.gap)),
        tooltip = { title = L[t.def.title], body = L[t.def.line] }, onClick = open }
    end
    reachList:SetData(rows)

    -- who I am compared with
    local stamp = Legends.version .. ":" .. tostring(HSQ.Members.version)
    if stamp ~= rivalStamp or (hall.rival and rivalBtn.value ~= hall.rival) then
      rivalStamp = stamp
      local opts, listed = rivals(me)
      if hall.rival and not listed[hall.rival] then
        -- (picked before, and still sharing: kept in the menu even when it is full)
        local still = false
        for _, name in ipairs(Legends:Sharers()) do
          if name == hall.rival then still = true; break end
        end
        if still then opts[#opts + 1] = { value = hall.rival, label = hall.rival }; listed[hall.rival] = true
        else hall.rival = nil end
      end
      if not hall.rival then hall.rival = nearest(me, listed) or (opts[1] and opts[1].value) or nil end
      if #opts == 0 then opts[1] = { value = "", label = "Nobody yet" } end
      rivalBtn:SetOptions(opts)
      rivalBtn:SetValue(hall.rival or "")
    end
    local rival = hall.rival

    -- the comparison: every headline number and title statistic either of us has
    local vs = Legends:Versus(me, rival, period)
    rows = {}
    local best, bestLabel
    for i, r in ipairs(vs) do
      local label = boardLabel(r.ref)
      local place, of = Legends:Place(r.ref, me, period)
      if place and (not best or place < best) then best, bestLabel = place, label end
      local body = place and string.format(L["Your place: #%d of %d"], place, of) or L["You have no number here."]
      if r.def and r.def.line then body = L[r.def.line] .. "\n" .. body end
      rows[i] = { ref = r.ref, label = label,
        mine = r.a and ((r.better == "a" and (tick .. " ") or "") .. Legends:Format(r.ref, r.a)) or "-",
        theirs = r.b and ((r.better == "b" and (tick .. " ") or "") .. Legends:Format(r.ref, r.b)) or "-",
        place = place and string.format(L["#%d of %d"], place, of) or "",
        tooltip = { title = label, body = body }, onClick = open }
    end
    list:SetHead("theirs", rival and plain(rival) or L["Guildmate"])
    list:SetData(rows)
    if rival and #vs > 0 then
      score:SetText(string.format(L["You are ahead in %d, %s in %d"], vs.a, plain(rival), vs.b))
    else
      score:SetText("")
    end

    -- (a title is a first place too)
    if mine[1] and (not best or best > 1) then best, bestLabel = 1, boardLabel(mine[1].ref) end
    tiles[1]:Set(#mine)
    tiles[2]:Set(best and ("#" .. best) or "-")
    tiles[2].tipTitle = bestLabel
    -- (the smallest gap: the same one the Within reach list shows with the fewest to go)
    local c = closest[1]
    for _, cand in ipairs(closest) do
      if cand.gap < c.gap then c = cand end
    end
    if c then
      tiles[3]:Set(string.format(c.title.def.lowest and L["%s too many"] or L["%s to go"], Legends:Format(c.title.ref, c.gap)))
      tiles[3].tipTitle = L[c.title.def.title]
      tiles[3].tipBody = L[c.title.def.line]
    else
      tiles[3]:Set("-")
      tiles[3].tipTitle = nil
    end
    tiles[4]:Set(shared and L["Shared"] or L["Private"])
  end
end

MainWindow:RegisterSection({
  id = "heroes", order = 110, icon = "Interface\\Icons\\INV_Misc_Head_Dragon_01",
  label = "Hall of Legends", line = "Titles, guild totals and boards from everyone's game statistics",
  build = function(body)
    local hall = { period = "all" }
    -- (nine tabs: they share the row when the window is narrow)
    function hall.fit() if not W.Hall() then fitTabs(body.tabs, body:GetWidth()) end end -- (the new look's row fits itself)
    local function nav(key) body.tabs:Select(key) end
    W.TabbedSection(body, { { key = "legends", label = "Legends" }, { key = "boards", label = "Boards" },
        { key = "dungeons", label = "Dungeons" }, { key = "gear", label = "Gear" }, { key = "pvp", label = "PvP" },
        { key = "reputation", label = "Reputation" }, { key = "providers", label = "Providers" },
        { key = "mine", label = "My legend" }, { key = "stats", label = "My statistics" } },
      { legends = function(f) legendsTab(f, hall, nav) end, boards = function(f) boardsTab(f, hall) end,
        dungeons = function(f) dungeonsTab(f, hall) end, gear = function(f) gearTab(f, hall) end,
        pvp = function(f) pvpTab(f, hall) end, reputation = function(f) reputationTab(f, hall) end,
        -- who supplied the guild (UI/FlowersTab.lua)
        providers = function(f) if HSQ.FlowersTab then HSQ.FlowersTab.Providers(f, hall) end end,
        mine = function(f) mineTab(f, hall, nav) end,
        -- my own numbers in groups, what guildmates see of them, my pins (UI/StatsView.lua)
        stats = function(f) if HSQ.StatsView then HSQ.StatsView.HallTab(f) end end }, {})
    hall.fit()
    -- numbers arrive in bursts while the guild syncs: one redraw for all of them
    local redraw = Util.Throttle(function() if body:IsVisible() then body.Refresh() end end, 3)
    for _, ev in ipairs({ "LEGENDS_UPDATED", "STATS_UPDATED", "LEDGER_CHANGED", "PRIVACY_CHANGED", "REPUTATION_UPDATED",
      "ATLAS_CHANGED" }) do HSQ:On(ev, redraw) end
  end,
  onShow = function(body) body.Refresh() end,
})

---------------------------------------------------------------------------
-- Family chat (Tavern) and family setup (Town Hall)
---------------------------------------------------------------------------
-- the shared chat view (UI/ChatView.lua): newest at the bottom, each line with its guild
local function familyChatTab(f)
  HSQ.ChatView.Tab(f, "FAMILY")
end
HSQ.TavernTabs = HSQ.TavernTabs or {}
table.insert(HSQ.TavernTabs, { key = "family", label = "Family chat", build = familyChatTab })
