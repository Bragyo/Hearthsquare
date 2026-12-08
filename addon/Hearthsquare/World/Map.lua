-- Watchtower: guildmates' map positions (outside instances only, only while
-- moving, and only if their Privacy Ledger allows). If another addon already
-- shares guild positions, Hearthsquare switches its own sharing off.
local _, HSQ = ...
local Map = HSQ:NewModule("GuildMap")
local Util = HSQ.Util

local SEND_EVERY, FORGET_AFTER = 15, 120
Map.KNOWN_MAP_ADDONS = { "Guildon", "TheGuild", "GuildMap", "GuildMapper", "NovaGuildMap", "GuildPositions" }

Map.positions = {} -- name -> { m, x, y, t }

function Map:OtherAddon()
  local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
  if not isLoaded then return nil end
  for _, name in ipairs(self.KNOWN_MAP_ADDONS) do
    local ok, loaded = pcall(isLoaded, name)
    if ok and loaded then return name end
  end
end

function Map:Sharing()
  return HSQ.Privacy:Allows("location") and not self:OtherAddon()
end

function Map:MyPosition()
  if not C_Map or IsInInstance() then return nil end
  local okM, mapID = pcall(C_Map.GetBestMapForUnit, "player")
  if not okM or type(mapID) ~= "number" or Util.IsSecret(mapID) then return nil end
  local okP, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
  if not okP or not pos then return nil end
  local okXY, x, y = pcall(pos.GetXY, pos)
  if not okXY or type(x) ~= "number" then return nil end
  return mapID, x, y
end

function Map:Tick()
  if not self:Sharing() or not IsInGuild() then return end
  local m, x, y = self:MyPosition()
  if not m then return end
  local last = self.lastSent
  -- only when moving (or once a minute, so others know you're still there)
  if last and last.m == m and math.abs(last.x - x) < 0.004 and math.abs(last.y - y) < 0.004 and GetTime() - last.at < 60 then return end
  self.lastSent = { m = m, x = x, y = y, at = GetTime() }
  HSQ.Comm:Send("MP", { m = m, x = Util.Round(x, 4), y = Util.Round(y, 4) }, "GUILD", nil, "BULK")
end

function Map:Positions(mapID)
  local out, now = {}, GetTime()
  for name, p in pairs(self.positions) do
    if now - p.t > FORGET_AFTER then self.positions[name] = nil
    elseif not mapID or p.m == mapID then out[#out + 1] = { name = name, m = p.m, x = p.x, y = p.y } end
  end
  return out
end

-- Guildmates in the same zone as me (from the roster, works for everyone).
function Map:NearMe()
  local out = {}
  local myZone = GetRealZoneText and GetRealZoneText()
  for _, m in ipairs(HSQ.Members:List()) do
    if m.online and m.name ~= HSQ.Members.me and m.zone == myZone then out[#out + 1] = m end
  end
  return out, myZone
end

-- Online members grouped by zone, biggest groups first.
function Map:ByZone()
  local zones = {}
  for _, m in ipairs(HSQ.Members:List()) do
    if m.online and m.zone then
      zones[m.zone] = zones[m.zone] or {}
      table.insert(zones[m.zone], m.name)
    end
  end
  local out = {}
  for zone, names in pairs(zones) do out[#out + 1] = { zone = zone, names = names } end
  table.sort(out, function(a, b) if #a.names ~= #b.names then return #a.names > #b.names end return a.zone < b.zone end)
  return out
end

-- Keep one guildmate's position (their addon's message arrives here; a demo
-- guild can fill the map the same way). x and y are 0..1 across the map.
-- Returns true when it was kept: never for someone who asked for privacy.
function Map:Store(name, mapID, x, y)
  if type(name) ~= "string" or type(mapID) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return false end
  if x < 0 or x > 1 or y < 0 or y > 1 then return false end
  if HSQ.Privacy:Asked(name, "location") then self.positions[name] = nil; return false end
  self.positions[name] = { m = mapID, x = x, y = y, t = GetTime() }
  HSQ:Fire("MAP_UPDATED")
  return true
end

-- The roster gives a zone's name; the game's maps go by number. Read the zone
-- maps once (they never change while playing) and remember name -> number.
local zoneMaps
local function zoneIndex()
  if zoneMaps then return zoneMaps end
  local idx, found = {}, false
  if C_Map and C_Map.GetMapChildrenInfo and C_Map.GetFallbackWorldMapID and C_Map.GetMapInfo then
    local okTop, top = pcall(C_Map.GetFallbackWorldMapID)
    -- climb to the very top, so every continent is covered
    for _ = 1, 6 do
      local okInfo, info = pcall(C_Map.GetMapInfo, okTop and top or 0)
      local parent = okInfo and type(info) == "table" and info.parentMapID
      if type(parent) ~= "number" or parent <= 0 then break end
      top = parent
    end
    local okList, list = pcall(C_Map.GetMapChildrenInfo, okTop and top or 0, nil, true)
    local ZONE = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    for _, info in ipairs(okList and type(list) == "table" and list or {}) do
      local name, kind = info.name, info.mapType
      if type(name) == "string" and type(info.mapID) == "number" and type(kind) == "number" and kind >= ZONE then
        -- a zone's own map wins over caves and floors that carry the same name
        if kind == ZONE or not idx[name] then idx[name] = info.mapID end
        found = true
      end
    end
  end
  if found then zoneMaps = idx end -- (not kept while the game has no maps to give yet)
  return idx
end

-- The map number for a zone name, or nil (dungeons and raids have none here).
function Map:MapForZone(zone)
  if type(zone) ~= "string" or zone == "" then return nil end
  local id = zoneIndex()[zone]
  if id then return id end
  -- otherwise: the map a guildmate in that zone reported
  for name, p in pairs(self.positions) do
    local m = HSQ.Members:Get(name)
    if m and m.zone == zone then return p.m end
  end
end

function Map:MapName(mapID)
  if type(mapID) ~= "number" or not (C_Map and C_Map.GetMapInfo) then return nil end
  local ok, info = pcall(C_Map.GetMapInfo, mapID)
  if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then return info.name end
end

-- "dungeon" or "raid" when a zone name is a dungeon or raid the Loot Atlas knows
-- (the roster shows the instance's name as the zone of a member inside it).
local placeKinds, placeKindsFrom
function Map:PlaceKind(zone)
  local Atlas = HSQ.Atlas
  if type(zone) ~= "string" or zone == "" or not (Atlas and Atlas.Index) then return nil end
  -- follow the Atlas when it rebuilds its list, but never make it rebuild
  if not placeKinds or (Atlas.index and Atlas.index ~= placeKindsFrom) then
    local idx = Atlas.index or Atlas:Index()
    placeKinds, placeKindsFrom = {}, idx
    for _, inst in ipairs(idx.list or {}) do
      local kind = inst.raid and "raid" or "dungeon"
      placeKinds[inst.name] = kind
      if inst.localName then placeKinds[inst.localName] = kind end
    end
  end
  return placeKinds[zone]
end

-- How far apart two spots on the same map are, in yards (nil when the game can't say).
function Map:Distance(mapID, x1, y1, x2, y2)
  if type(mapID) ~= "number" or not (C_Map and C_Map.GetMapWorldSize) then return nil end
  local ok, w, h = pcall(C_Map.GetMapWorldSize, mapID)
  if not ok or type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return nil end
  local dx, dy = (x1 - x2) * w, (y1 - y2) * h
  return math.sqrt(dx * dx + dy * dy)
end

HSQ.Privacy:OnForget("location", function(name)
  if Map.positions and Map.positions[name] then Map.positions[name] = nil; HSQ:Fire("MAP_UPDATED") end
end)

-- Switched off (Core/Features.lua): nobody's old position stays on the map,
-- and mine is sent afresh once the feature is switched on again.
function Map:OnFeature(on)
  if on then return end
  self.positions = {}
  self.lastSent = nil
  HSQ:Fire("MAP_UPDATED")
end

function Map:OnEnable()
  HSQ.Comm:Register("MP", function(d, sender)
    if type(d) ~= "table" then return end
    Map:Store(sender, d.m, d.x, d.y)
  end)
  HSQ:Ticker(SEND_EVERY, function() Map:Tick() end)
end
