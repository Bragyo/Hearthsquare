-- The towns a guild can call home. Each uses the game's own map art (map IDs
-- confirmed on WoW: Forever by the Phase 0 probe). Landmarks are map positions
-- (0-1 across the zone map) of real buildings, matched to Hearthsquare sections.
-- Sections a town has no building for get a guild pavilion near the square.
-- Darkshire's spots were measured in game; the others are first estimates to
-- be checked in testing.
local _, HSQ = ...
local Towns = {}
HSQ.Towns = Towns

-- r = how much of the map to show (fraction of the map's width, radius).
Towns.LIST = {
  -- Capitals
  { key = "stormwind", name = "Stormwind City", faction = "Alliance", kind = "capital", map = 1453, cx = 0.60, cy = 0.55, r = 0.32,
    mood = "Stone streets, canals and the cathedral bells",
    landmarks = {
      { s = "square", name = "Trade District", x = 0.62, y = 0.70 }, { s = "tavern", name = "The Gilded Rose", x = 0.60, y = 0.76 },
      { s = "treasury", name = "Stormwind Counting House", x = 0.63, y = 0.80 }, { s = "heroes", name = "Cathedral of Light", x = 0.52, y = 0.44 },
      { s = "townhall", name = "Stormwind Keep", x = 0.79, y = 0.36 }, { s = "officers", name = "The Royal Chambers", x = 0.84, y = 0.30 },
      { s = "barracks", name = "Old Town Barracks", x = 0.74, y = 0.58 }, { s = "artisans", name = "Dwarven District", x = 0.63, y = 0.34 },
      { s = "gate", name = "Gryphon Master", x = 0.66, y = 0.62 }, { s = "records", name = "Royal Library", x = 0.73, y = 0.47 },
      { s = "watchtower", name = "Stormwind Harbor Tower", x = 0.43, y = 0.88 }, { s = "loot", name = "The Vault", x = 0.57, y = 0.80 },
    } },
  { key = "ironforge", name = "Ironforge", faction = "Alliance", kind = "capital", map = 1455, cx = 0.50, cy = 0.50, r = 0.36,
    mood = "The roar of the Great Forge",
    landmarks = {
      { s = "square", name = "The Great Forge", x = 0.52, y = 0.44 }, { s = "tavern", name = "Stonefire Tavern", x = 0.18, y = 0.51 },
      { s = "treasury", name = "The Vault of Ironforge", x = 0.36, y = 0.60 }, { s = "townhall", name = "The High Seat", x = 0.39, y = 0.55 },
      { s = "records", name = "Hall of Explorers", x = 0.74, y = 0.12 }, { s = "barracks", name = "Military Ward", x = 0.67, y = 0.86 },
      { s = "artisans", name = "The Great Forge", x = 0.50, y = 0.40 }, { s = "gate", name = "Gryphon Master", x = 0.56, y = 0.48 },
      { s = "heroes", name = "Hall of Mysteries", x = 0.30, y = 0.15 }, { s = "loot", name = "Commons", x = 0.27, y = 0.75 },
    } },
  { key = "darnassus", name = "Darnassus", faction = "Alliance", kind = "capital", map = 1457, cx = 0.52, cy = 0.50, r = 0.36,
    mood = "Moonwells and whispering trees",
    landmarks = {
      { s = "square", name = "Craftsmen's Terrace", x = 0.60, y = 0.32 }, { s = "tavern", name = "Craftsmen's Terrace Inn", x = 0.67, y = 0.16 },
      { s = "treasury", name = "Bank of Darnassus", x = 0.40, y = 0.42 }, { s = "heroes", name = "Temple of the Moon", x = 0.39, y = 0.82 },
      { s = "barracks", name = "Warrior's Terrace", x = 0.58, y = 0.35 }, { s = "townhall", name = "Cenarion Enclave", x = 0.35, y = 0.10 },
      { s = "artisans", name = "Craftsmen's Terrace", x = 0.62, y = 0.24 },
    } },
  { key = "orgrimmar", name = "Orgrimmar", faction = "Horde", kind = "capital", map = 1454, cx = 0.52, cy = 0.55, r = 0.34,
    mood = "Drums and red stone",
    landmarks = {
      { s = "square", name = "Valley of Strength", x = 0.49, y = 0.70 }, { s = "tavern", name = "Orgrimmar Inn", x = 0.54, y = 0.68 },
      { s = "treasury", name = "Bank of Orgrimmar", x = 0.49, y = 0.83 }, { s = "townhall", name = "Grommash Hold", x = 0.39, y = 0.37 },
      { s = "officers", name = "Thrall's Chamber", x = 0.33, y = 0.36 }, { s = "barracks", name = "Valley of Honor", x = 0.75, y = 0.35 },
      { s = "artisans", name = "The Drag", x = 0.58, y = 0.55 }, { s = "gate", name = "Wind Rider Master", x = 0.45, y = 0.63 },
      { s = "heroes", name = "Valley of Spirits", x = 0.37, y = 0.86 }, { s = "records", name = "Valley of Wisdom", x = 0.40, y = 0.30 },
    } },
  { key = "thunderbluff", name = "Thunder Bluff", faction = "Horde", kind = "capital", map = 1456, cx = 0.48, cy = 0.50, r = 0.36,
    mood = "Wind over the mesas",
    landmarks = {
      { s = "square", name = "Central Mesa", x = 0.45, y = 0.58 }, { s = "tavern", name = "Thunder Bluff Inn", x = 0.45, y = 0.65 },
      { s = "treasury", name = "Bank of Thunder Bluff", x = 0.47, y = 0.59 }, { s = "gate", name = "Wind Rider Master", x = 0.47, y = 0.50 },
      { s = "heroes", name = "Spirit Rise", x = 0.25, y = 0.20 }, { s = "barracks", name = "Hunter Rise", x = 0.55, y = 0.80 },
      { s = "townhall", name = "Elder Rise", x = 0.75, y = 0.30 }, { s = "artisans", name = "Central Mesa Crafters", x = 0.40, y = 0.55 },
    } },
  { key = "undercity", name = "Undercity", faction = "Horde", kind = "capital", map = 1458, cx = 0.66, cy = 0.55, r = 0.30,
    mood = "Green light under the old capital",
    landmarks = {
      { s = "square", name = "Trade Quarter", x = 0.66, y = 0.44 }, { s = "tavern", name = "Undercity Inn", x = 0.68, y = 0.38 },
      { s = "treasury", name = "Bank of Undercity", x = 0.66, y = 0.45 }, { s = "gate", name = "Bat Handler", x = 0.63, y = 0.48 },
      { s = "townhall", name = "Royal Quarter", x = 0.57, y = 0.91 }, { s = "barracks", name = "War Quarter", x = 0.48, y = 0.72 },
      { s = "artisans", name = "The Apothecarium", x = 0.82, y = 0.70 }, { s = "records", name = "Magic Quarter", x = 0.84, y = 0.17 },
    } },
  -- Neutral towns (any faction)
  { key = "bootybay", name = "Booty Bay", faction = "Neutral", kind = "hub", map = 1434, cx = 0.27, cy = 0.76, r = 0.04,
    mood = "Gulls, surf and goblin bargains",
    landmarks = {
      { s = "square", name = "Booty Bay Docks", x = 0.27, y = 0.76 }, { s = "tavern", name = "The Salty Sailor Tavern", x = 0.27, y = 0.775 },
      { s = "treasury", name = "Bank of Booty Bay", x = 0.265, y = 0.765 }, { s = "gate", name = "Flight Master", x = 0.275, y = 0.775 },
      { s = "watchtower", name = "Lighthouse", x = 0.25, y = 0.73 },
    } },
  { key = "gadgetzan", name = "Gadgetzan", faction = "Neutral", kind = "hub", map = 1446, cx = 0.52, cy = 0.28, r = 0.035,
    mood = "Desert heat and engineering",
    landmarks = {
      { s = "square", name = "Gadgetzan Square", x = 0.52, y = 0.28 }, { s = "tavern", name = "Gadgetzan Inn", x = 0.524, y = 0.278 },
      { s = "treasury", name = "Bank of Gadgetzan", x = 0.522, y = 0.287 }, { s = "gate", name = "Flight Master", x = 0.51, y = 0.29 },
      { s = "artisans", name = "Engineering Workshop", x = 0.53, y = 0.27 },
    } },
  { key = "everlook", name = "Everlook", faction = "Neutral", kind = "hub", map = 1452, cx = 0.61, cy = 0.38, r = 0.03,
    mood = "Snow and frost-breath",
    landmarks = {
      { s = "square", name = "Everlook Square", x = 0.61, y = 0.38 }, { s = "tavern", name = "Everlook Inn", x = 0.615, y = 0.385 },
      { s = "treasury", name = "Everlook Bank", x = 0.605, y = 0.375 }, { s = "gate", name = "Flight Master", x = 0.62, y = 0.365 },
    } },
  -- Alliance hubs
  { key = "darkshire", name = "Darkshire", faction = "Alliance", kind = "hub", map = 1431, cx = 0.756, cy = 0.466, r = 0.045, measured = true,
    mood = "Mist, candlelight and lanterns",
    landmarks = {
      { s = "square", name = "Darkshire Square", x = 0.744, y = 0.468 }, { s = "tavern", name = "Scarlet Raven Tavern", x = 0.738, y = 0.460 },
      { s = "townhall", name = "Darkshire Town Hall", x = 0.729, y = 0.468 }, { s = "artisans", name = "Darkshire Smithy", x = 0.740, y = 0.482 },
      { s = "loot", name = "Stables", x = 0.741, y = 0.461 }, { s = "barracks", name = "Night Watch Barracks", x = 0.752, y = 0.482 },
      { s = "gate", name = "Flight Master", x = 0.776, y = 0.444 }, { s = "heroes", name = "Darkshire Graveyard", x = 0.797, y = 0.474 },
    } },
  { key = "goldshire", name = "Goldshire", faction = "Alliance", kind = "hub", map = 1429, cx = 0.43, cy = 0.655, r = 0.035,
    mood = "Gentle fields and a busy inn",
    landmarks = {
      { s = "square", name = "Goldshire Crossroads", x = 0.425, y = 0.655 }, { s = "tavern", name = "Lion's Pride Inn", x = 0.436, y = 0.658 },
      { s = "artisans", name = "Goldshire Smithy", x = 0.417, y = 0.655 },
    } },
  { key = "lakeshire", name = "Lakeshire", faction = "Alliance", kind = "hub", map = 1433, cx = 0.28, cy = 0.48, r = 0.05,
    mood = "Lakeside bridge and mountain air",
    landmarks = {
      { s = "square", name = "Lakeshire Bridge", x = 0.30, y = 0.48 }, { s = "tavern", name = "Lakeshire Inn", x = 0.27, y = 0.45 },
      { s = "townhall", name = "Lakeshire Town Hall", x = 0.30, y = 0.44 }, { s = "gate", name = "Flight Master", x = 0.30, y = 0.59 },
    } },
  { key = "sentinelhill", name = "Sentinel Hill", faction = "Alliance", kind = "hub", map = 1436, cx = 0.56, cy = 0.49, r = 0.04,
    mood = "Wheat, wind and the People's Militia",
    landmarks = {
      { s = "square", name = "Sentinel Hill", x = 0.56, y = 0.48 }, { s = "watchtower", name = "Sentinel Tower", x = 0.56, y = 0.47 },
      { s = "tavern", name = "Sentinel Hill Inn", x = 0.53, y = 0.53 }, { s = "gate", name = "Flight Master", x = 0.56, y = 0.52 },
    } },
  { key = "southshore", name = "Southshore", faction = "Alliance", kind = "hub", map = 1424, cx = 0.50, cy = 0.56, r = 0.045,
    mood = "Sea breeze and old rivalries",
    landmarks = {
      { s = "square", name = "Southshore", x = 0.50, y = 0.57 }, { s = "tavern", name = "Southshore Inn", x = 0.51, y = 0.59 },
      { s = "townhall", name = "Southshore Town Hall", x = 0.48, y = 0.59 }, { s = "gate", name = "Flight Master", x = 0.49, y = 0.52 },
    } },
  { key = "menethil", name = "Menethil Harbor", faction = "Alliance", kind = "hub", map = 1437, cx = 0.09, cy = 0.59, r = 0.045,
    mood = "Ships' bells and the marsh",
    landmarks = {
      { s = "square", name = "Menethil Harbor", x = 0.10, y = 0.60 }, { s = "tavern", name = "Deepwater Tavern", x = 0.107, y = 0.609 },
      { s = "townhall", name = "Menethil Keep", x = 0.10, y = 0.55 }, { s = "gate", name = "Flight Master", x = 0.095, y = 0.597 },
      { s = "watchtower", name = "The Docks", x = 0.05, y = 0.63 },
    } },
  { key = "theramore", name = "Theramore Isle", faction = "Alliance", kind = "hub", map = 1445, cx = 0.67, cy = 0.49, r = 0.045,
    mood = "Stone walls by the sea",
    landmarks = {
      { s = "square", name = "Theramore", x = 0.67, y = 0.49 }, { s = "tavern", name = "Theramore Inn", x = 0.665, y = 0.455 },
      { s = "townhall", name = "Foothold Citadel", x = 0.68, y = 0.48 }, { s = "gate", name = "Flight Master", x = 0.67, y = 0.51 },
      { s = "watchtower", name = "Theramore Docks", x = 0.71, y = 0.52 },
    } },
  -- Horde hubs
  { key = "crossroads", name = "The Crossroads", faction = "Horde", kind = "hub", map = 1413, cx = 0.52, cy = 0.30, r = 0.035,
    mood = "Dust and caravans",
    landmarks = {
      { s = "square", name = "The Crossroads", x = 0.52, y = 0.30 }, { s = "tavern", name = "Crossroads Inn", x = 0.519, y = 0.297 },
      { s = "gate", name = "Wind Rider Master", x = 0.514, y = 0.304 }, { s = "watchtower", name = "Crossroads Tower", x = 0.52, y = 0.285 },
    } },
  { key = "razorhill", name = "Razor Hill", faction = "Horde", kind = "hub", map = 1411, cx = 0.52, cy = 0.42, r = 0.035,
    mood = "Red earth and spiked walls",
    landmarks = {
      { s = "square", name = "Razor Hill", x = 0.52, y = 0.42 }, { s = "tavern", name = "Razor Hill Inn", x = 0.516, y = 0.416 },
      { s = "barracks", name = "Razor Hill Barracks", x = 0.53, y = 0.44 }, { s = "watchtower", name = "Razor Hill Tower", x = 0.54, y = 0.42 },
    } },
  { key = "brill", name = "Brill", faction = "Horde", kind = "hub", map = 1420, cx = 0.61, cy = 0.52, r = 0.035,
    mood = "Gothic, like Darkshire's dark twin",
    landmarks = {
      { s = "square", name = "Brill", x = 0.61, y = 0.52 }, { s = "tavern", name = "Gallows' End Tavern", x = 0.61, y = 0.515 },
      { s = "townhall", name = "Brill Town Hall", x = 0.60, y = 0.51 }, { s = "heroes", name = "Brill Graveyard", x = 0.61, y = 0.54 },
    } },
  { key = "tarrenmill", name = "Tarren Mill", faction = "Horde", kind = "hub", map = 1424, cx = 0.62, cy = 0.20, r = 0.035,
    mood = "Mill wheels and ghostly hills",
    landmarks = {
      { s = "square", name = "Tarren Mill", x = 0.62, y = 0.20 }, { s = "tavern", name = "Tarren Mill Inn", x = 0.62, y = 0.19 },
      { s = "gate", name = "Bat Handler", x = 0.60, y = 0.19 },
    } },
  { key = "bloodhoof", name = "Bloodhoof Village", faction = "Horde", kind = "hub", map = 1412, cx = 0.47, cy = 0.59, r = 0.035,
    mood = "Tents on the open plains",
    landmarks = {
      { s = "square", name = "Bloodhoof Village", x = 0.47, y = 0.59 }, { s = "tavern", name = "Bloodhoof Inn", x = 0.46, y = 0.61 },
      { s = "gate", name = "Wind Rider Master", x = 0.47, y = 0.58 },
    } },
  { key = "sepulcher", name = "The Sepulcher", faction = "Horde", kind = "hub", map = 1421, cx = 0.43, cy = 0.41, r = 0.035,
    mood = "Crypt stones and gray pines",
    landmarks = {
      { s = "square", name = "The Sepulcher", x = 0.43, y = 0.41 }, { s = "tavern", name = "Sepulcher Inn", x = 0.43, y = 0.415 },
      { s = "gate", name = "Bat Handler", x = 0.45, y = 0.42 }, { s = "heroes", name = "The Crypt", x = 0.425, y = 0.40 },
    } },
  { key = "gromgol", name = "Grom'gol Base Camp", faction = "Horde", kind = "hub", map = 1434, cx = 0.32, cy = 0.28, r = 0.035,
    mood = "Jungle drums and the zeppelin tower",
    landmarks = {
      { s = "square", name = "Grom'gol", x = 0.32, y = 0.28 }, { s = "tavern", name = "Grom'gol Inn", x = 0.32, y = 0.29 },
      { s = "gate", name = "Zeppelin Tower", x = 0.31, y = 0.30 },
    } },
}

Towns.BY_KEY = {}
for _, t in ipairs(Towns.LIST) do Towns.BY_KEY[t.key] = t end

-- What each section is called on its building label.
Towns.SECTION_FUNCTION = {
  square = "News, raids and who's around", tavern = "Who's around and chat", records = "Roster and census",
  townhall = "News, guild info and ranks", warroom = "Events and raid nights", loot = "Loot and Warmarks",
  barracks = "Bounty Board and contracts", treasury = "Bank, Crowns and store", artisans = "Professions and orders",
  gate = "Group finder and plans", heroes = "Titles and boards", watchtower = "Guild map", officers = "Officer tools",
  friends = "Friends and pages", games = "Games with guildmates",
}
Towns.SECTION_ICON = {
  square = "poi-town", tavern = "Innkeeper", records = "Campaign-QuestLog-LoreBook", townhall = "poi-majorcity",
  warroom = "BattleMaster", loot = "Banker", barracks = "VignetteKill", treasury = "Auctioneer", artisans = "Profession",
  gate = "FlightMaster", heroes = "poi-graveyard-neutral", watchtower = "Waypoint-MapPin-Tracked", officers = "poi-door",
  friends = "communities-icon-chat", games = "charactercreate-icon-dice",
}

-- Towns a guild of this faction may pick: its own faction and neutral.
function Towns.Allowed(faction)
  local out = {}
  for _, t in ipairs(Towns.LIST) do
    if t.faction == "Neutral" or t.faction == faction then out[#out + 1] = t end
  end
  return out
end

function Towns.Default(faction)
  return faction == "Horde" and Towns.BY_KEY.orgrimmar or Towns.BY_KEY.stormwind
end
