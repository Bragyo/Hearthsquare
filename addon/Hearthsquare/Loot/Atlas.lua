-- The Loot Atlas: every dungeon and raid, its bosses and what they drop.
-- With the optional Hearthsquare Loot Data add-on it starts out filled: the
-- vanilla loot tables (CMaNGOS Classic DB) and, for the dungeons new in WoW:
-- Forever, the loot ForeverDB.net's players saw there (credit: Atlas.FOREVER_CREDIT).
-- Three sources of its own, all from the game itself (never websites):
--   1. the catalog file Data/LootAtlas.lua, built from the game's own drop-source
--      data (the in-game scan, tools/build-atlas.js),
--   2. loot you see yourself in dungeons and raids (loot window and loot rolls),
--      remembered per boss on this PC,
--   3. drops guildmates have seen (shared through the guild ledger).
-- Players pick items from it for wishlists, reserves and plans.
local _, HSQ = ...
local Atlas = HSQ:NewModule("Atlas")
HSQ.Atlas = Atlas
local Items, Util, L = HSQ.Items, HSQ.Util, HSQ.L

Atlas.OTHER = "Other drops"        -- boss name for trash and unknown sources
-- The last entry of a place whose bosses the game lists, for the items the game's own
-- item data names under sources that match none of them: their boss is not known yet.
-- Never one of inst.bosses (pickers and boss counts leave it out): inst.unlisted.
Atlas.UNLISTED = "Listed by the game"
Atlas.WORLD = "World bosses"       -- the place that holds the outdoor raid bosses (Azuregos, Kazzak, the dragons)
Atlas.BOSS_WINDOW = 120            -- seconds after a kill that loot counts as the boss's
-- The Loot Atlas is for dungeons and raids only (the user, 2026-12-04). The
-- outdoor raid bosses ("World bosses") and the open world (rare spawns, vendors,
-- drops by zone) are out of it until they get a place of their own with the
-- farming help (the Watchtower, or a page of its own). Everything for them is
-- still here behind this switch; an item's tooltip still says where it comes from.
Atlas.OUTDOORS = false
-- The raids of classic are not in WoW: Forever (the user, 2026-12-04), so the
-- Atlas does not list them. Their loot tables stay in the data add-on and come
-- back with this switch the day the game has them. Only the Atlas leaves them
-- out: events, supplies and the demo guild still know the names.
-- Onyxia's Lair opened in Forever on 9 December 2026 and is shown again (the user,
-- 2026-12-26). When another one opens, take its name out of the list below.
Atlas.CLASSIC_RAIDS = false
Atlas.CLASSIC_RAID_NAMES = { "Molten Core", "Blackwing Lair", "Zul'Gurub", "Ruins of Ahn'Qiraj",
  "Temple of Ahn'Qiraj", "Naxxramas" }
-- The credit ForeverDB's licence asks for wherever its data is shown or listed (never translated).
Atlas.FOREVER_CREDIT = "Data from ForeverDB.net (https://foreverdb.net)"
-- Shown where rows read from EverlookDB show (the game's own item data).
Atlas.EVERLOOK_CREDIT = "Game data read from EverlookDB (https://everlookdb.com)"

-- Picture (icon) per dungeon or raid; anything else gets the generic chest.
Atlas.ICONS = {
  ["Molten Core"] = "Interface\\Icons\\Achievement_Boss_Ragnaros",
  ["Onyxia's Lair"] = "Interface\\Icons\\Achievement_Boss_Onyxia",
  ["Blackwing Lair"] = "Interface\\Icons\\Achievement_Boss_Nefarion",
  ["Zul'Gurub"] = "Interface\\Icons\\Achievement_Boss_Hakkar",
  ["Ruins of Ahn'Qiraj"] = "Interface\\Icons\\Achievement_Boss_OssirianTheUnscarred",
  ["Temple of Ahn'Qiraj"] = "Interface\\Icons\\Achievement_Boss_CThun",
  ["Naxxramas"] = "Interface\\Icons\\Achievement_Boss_KelThuzad_01",
}
Atlas.DUNGEON_ICON = "Interface\\Icons\\INV_Misc_Key_13"

-- The dungeons that are new in WoW: Forever: name, levels and zone, as Blizzard
-- announced them ("Explore the New Dungeons of World of Warcraft: Forever").
-- The vanilla loot tables know nothing of these places, and the game's own
-- journal is empty, so their bosses and loot fill in as you and your guild run
-- them. map = the game's map number, read from the game's own map table: loot seen
-- there finds its place by this number, whatever language the game runs in.
Atlas.FOREVER_PLACES = {
  { name = "Hall of Thanes", map = 3065, min = 13, max = 18, zone = "Dun Morogh" },
  { name = "Ruins of Lordaeron", map = 2999, min = 15, max = 20, zone = "Tirisfal Glades" },
  { name = "Excavation Site", map = 2998, min = 24, max = 29, zone = "Wetlands" },
  { name = "City of Dalaran", map = 2959, min = 28, max = 33, zone = "Alterac Mountains" },
  { name = "The Drowned City", map = 2970, min = 35, max = 40, zone = "Stranglethorn Vale" },
  { name = "Krol'dok Stronghold", map = 3039, min = 40, max = 45, zone = "Riverglades" },
  { name = "Alcaz Prison", map = 2994, min = 48, max = 53, zone = "Dustwallow Marsh" },
  { name = "Blackmaw Hold", map = 2974, min = 55, max = 60, zone = "Azshara" },
  { name = "Shaper's Terrace", map = 3001, min = 58, max = 60, zone = "Un'Goro Crater" },
  -- the raids new in WoW: Forever, open since 2026-12-09 (Blizzard's raid overview);
  -- the game's data names no zone for them yet. Their bosses come with the Loot Data
  -- (the game's encounter list) or from the first loot seen there.
  { name = "The Barrow Deeps", map = 3052, min = 60, max = 60, raid = true },
  { name = "Hyjal Summit", map = 2981, min = 60, max = 60, raid = true },
}

-- A place's name without the small differences between how it is written here
-- and how the game says it: "The Hall of Thanes" and "Excavation Site: Wetlands"
-- are "hall of thanes" and "excavation site".
function Atlas.PlaceKey(name)
  if type(name) ~= "string" then return nil end
  local key = name:lower():gsub(":.*$", ""):gsub("^the%s+", ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  return key ~= "" and key or nil
end
Atlas.RAID_ICON = "Interface\\Icons\\INV_Misc_Head_Dragon_01"

-- Is a place name one the game does not have (a raid of classic while
-- Atlas.CLASSIC_RAIDS is off)? Every list or picker of places skips such a name;
-- records that already hold one are still shown as they are.
function Atlas.Hidden(name)
  if Atlas.CLASSIC_RAIDS or type(name) ~= "string" then return false end
  local key = Atlas.PlaceKey(name)
  if not key then return false end
  for _, hidden in ipairs(Atlas.CLASSIC_RAID_NAMES) do
    if hidden == name or Atlas.PlaceKey(hidden) == key then return true end
  end
  return false
end

-- Slot groups for the filter dropdown: value -> set of equip locations.
Atlas.SLOTS = {
  { value = "all", label = "All slots" },
  { value = "head", label = "Head", locs = { INVTYPE_HEAD = true } },
  { value = "neck", label = "Neck", locs = { INVTYPE_NECK = true } },
  { value = "shoulder", label = "Shoulder", locs = { INVTYPE_SHOULDER = true } },
  { value = "back", label = "Back", locs = { INVTYPE_CLOAK = true } },
  { value = "chest", label = "Chest", locs = { INVTYPE_CHEST = true, INVTYPE_ROBE = true } },
  { value = "wrist", label = "Wrist", locs = { INVTYPE_WRIST = true } },
  { value = "hands", label = "Hands", locs = { INVTYPE_HAND = true } },
  { value = "waist", label = "Waist", locs = { INVTYPE_WAIST = true } },
  { value = "legs", label = "Legs", locs = { INVTYPE_LEGS = true } },
  { value = "feet", label = "Feet", locs = { INVTYPE_FEET = true } },
  { value = "finger", label = "Finger", locs = { INVTYPE_FINGER = true } },
  { value = "trinket", label = "Trinket", locs = { INVTYPE_TRINKET = true } },
  { value = "weapon", label = "Weapons", locs = { INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true } },
  { value = "offhand", label = "Shields and off-hands", locs = { INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true } },
  { value = "ranged", label = "Ranged and relics", locs = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true, INVTYPE_RELIC = true } },
  { value = "other", label = "Other (recipes, mounts, quest items)", other = true },
}
Atlas.ARMOR = {
  { value = "all", label = "All armor types" },
  { value = 1, label = "Cloth" }, { value = 2, label = "Leather" }, { value = 3, label = "Mail" }, { value = 4, label = "Plate" },
}
Atlas.QUALITY = {
  { value = 0, label = "Any quality" }, { value = 2, label = "Uncommon or better" },
  { value = 3, label = "Rare or better" }, { value = 4, label = "Epic or better" },
}
Atlas.KINDS = { { value = "all", label = "Dungeons and raids" }, { value = "dungeon", label = "Dungeons" }, { value = "raid", label = "Raids" },
  { value = "world", label = "Open world" } }
-- The choices of the "Show" box: without the open world while it is out of the
-- Atlas, and without the raids while the Atlas knows none (then there is nothing
-- to choose between, and the box is left away).
function Atlas.Kinds()
  local raids = false
  for _, inst in ipairs(Atlas:Index().list) do
    if inst.raid then raids = true; break end
  end
  local out = {}
  for _, k in ipairs(Atlas.KINDS) do
    if k.value == "world" then
      if Atlas.OUTDOORS then out[#out + 1] = k end
    elseif raids then
      out[#out + 1] = k
    elseif k.value == "all" then
      out[#out + 1] = { value = "all", label = "Dungeons" }
    end
  end
  return out
end

local slotByValue = {}
for _, s in ipairs(Atlas.SLOTS) do slotByValue[s.value] = s end

---------------------------------------------------------------------------
-- Personal record of loot seen (account-wide, this PC only)
---------------------------------------------------------------------------
function Atlas:Seen()
  local acct = HSQ.DB and HSQ.DB:Account()
  if not acct then return nil end
  acct.atlasSeen = acct.atlasSeen or {}
  return acct.atlasSeen
end

-- Encounter number -> boss name as this game client shows it (learned in fights, kept between sessions)
function Atlas:EncounterNames()
  local acct = HSQ.DB and HSQ.DB:Account()
  if not acct then return self.encounterNames end
  acct.atlasEnc = acct.atlasEnc or {}
  return acct.atlasEnc
end

Atlas.seenVersion = 0

-- Remember that item id dropped from boss in instance. Returns true if it was new.
function Atlas:Remember(inst, boss, id, raid, map)
  local seen = self:Seen()
  if not seen or type(inst) ~= "string" or inst == "" or type(id) ~= "number" then return false end
  boss = (type(boss) == "string" and boss ~= "") and boss or self.OTHER
  local i = seen[inst]
  if not i then i = { bosses = {} }; seen[inst] = i end
  if raid ~= nil then i.raid = raid and true or nil end
  if type(map) == "number" then i.map = map end
  i.bosses[boss] = i.bosses[boss] or {}
  if i.bosses[boss][id] then return false end
  i.bosses[boss][id] = true
  self.seenVersion = self.seenVersion + 1
  self.index = nil
  HSQ:Fire("ATLAS_CHANGED")
  return true
end

---------------------------------------------------------------------------
-- The merged index
--   sources: "data" (Hearthsquare Loot Data add-on, vanilla tables), "forever"
--            (the same add-on: loot seen in the new Forever dungeons, from
--            ForeverDB.net), "game" (catalog scan), "mine" (looted on this PC),
--            "guild" (looted by guildmates)
---------------------------------------------------------------------------
local function newInstance(idx, name, raid, map)
  -- where[id] = the boss most likely to drop it, whereAll[id] = every boss that does
  local inst = { name = name, raid = raid and true or false, map = map, bosses = {}, bossByName = {}, bossByEnc = {},
    count = 0, sources = {}, where = {}, whereAll = {} }
  idx.byName[name] = inst
  local key = Atlas.PlaceKey(name)
  if key and not idx.byKey[key] then idx.byKey[key] = inst end
  if map then idx.byMap[map] = inst end
  idx.list[#idx.list + 1] = inst
  return inst
end

local function newBoss(inst, name, enc)
  local boss = { name = name, enc = enc, items = {}, has = {}, chance = {}, confirmed = {} }
  inst.bossByName[name] = boss
  if enc then inst.bossByEnc[enc] = boss end
  inst.bosses[#inst.bosses + 1] = boss
  return boss
end

local function addItem(idx, inst, boss, id, source, chance)
  if boss.has[id] then return end
  boss.has[id] = source
  boss.chance[id] = chance
  boss.items[#boss.items + 1] = id
  local all = inst.whereAll[id]
  if not all then
    all = {}
    inst.whereAll[id] = all
    inst.count = inst.count + 1 -- different items, however many bosses drop each
    local places = idx.places[id]
    if not places then places = {}; idx.places[id] = places end
    places[#places + 1] = inst
  end
  all[#all + 1] = boss
  -- the one boss to name when only one can be named: the best chance (the first listed on a tie)
  local main = inst.where[id]
  if not main or (chance or 0) > (main.chance[id] or 0) then inst.where[id] = boss end
  -- seen on WoW: Forever, by me, by a guildmate or by ForeverDB's players
  if source == "mine" or source == "guild" or source == "forever" then boss.confirmed[id] = source end
end

-- One bundled table of places, bosses and items (the shape of the Hearthsquare
-- Loot Data add-on's files) into the index. Whatever is not a table, a name or
-- a number is skipped: the file belongs to another add-on.
local function addTables(idx, data, source)
  for _, d in ipairs(data.instances) do
    if type(d) == "table" and type(d.name) == "string" and d.name ~= "" then
      local map = type(d.map) == "number" and d.map or nil
      local inst = (map and idx.byMap[map]) or idx.byName[d.name] or idx.byKey[Atlas.PlaceKey(d.name) or ""]
        or newInstance(idx, d.name, d.raid, map)
      if map and not inst.map then inst.map = map; idx.byMap[map] = inst end
      -- (0 = the file does not know the level: the addon's own list has it)
      if type(d.min) == "number" and d.min > 0 then inst.min = d.min end
      if type(d.max) == "number" and d.max > 0 then inst.max = d.max end
      if d.raid == true then inst.raid = true end
      if type(d.size) == "number" and d.size > 0 then inst.size = d.size end
      inst.sources[source] = true
      for bi, b in ipairs(type(d.bosses) == "table" and d.bosses or {}) do
        if type(b) == "table" and (b.trash or type(b.name) == "string") then
          local name = b.trash and Atlas.OTHER or b.name
          local enc = type(b.enc) == "number" and b.enc or nil
          local boss = inst.bossByName[name] or newBoss(inst, name, enc)
          boss.order, boss.chest = bi, b.chest
          if type(b.kills) == "number" then boss.kills = b.kills end
          local list = type(b.items) == "table" and b.items or {}
          for k = 1, #list - 1, 2 do
            local id, chance = list[k], list[k + 1]
            -- a chance of 0 means "seen, chance not measured"
            if type(id) == "number" then addItem(idx, inst, boss, id, source, (type(chance) == "number" and chance > 0) and chance or nil) end
          end
        end
      end
    end
  end
end

-- Item numbers from here up are new in WoW: Forever (the Classic items CMaNGOS
-- knows end near 24,300; Forever's own start above 240,000).
Atlas.FOREVER_ITEM_MIN = 200000
-- Bosses the Forever client names differently from the vanilla tables.
Atlas.BOSS_ALIASES = { ["Geilhast"] = "Gelihast", ["Kirtonos"] = "Kirtonos the Herald", ["Ras Frostwhisperer"] = "Ras Frostwhisper" }

-- The older dungeons and raids as players saw them in WoW: Forever (ForeverLoot.lua's
-- `vanilla` list, from ForeverDB.net). Never new places, never marked as new
-- Forever dungeons: each boss is found in the vanilla tables by its encounter
-- number, its name or its Forever name, then
--   an item the vanilla tables list there is marked as seen on Forever,
--   an item new in Forever (a number from FOREVER_ITEM_MIN up) is added, source "forever",
--   a Classic item that is the place's own although the vanilla lists leave it out (their
--     `also` list: gear whose Classic quality was too low, raised in Forever; or an item
--     the game's own item data names for the place, EverlookLoot.lua) is added the same way,
--   other Classic items (the world drops the tables leave out on purpose) are skipped.
-- A boss only Forever lists (Obsidian Sentinel) is added when it brings such an item.
-- Forever's own encounter number joins bossByEnc beside the vanilla one.
-- The rows of a vanilla boss that can matter, worked out once per session (the index
-- is rebuilt after every ledger change; the data files never change): Forever's own
-- items, and Classic items the place's vanilla table lists (the rest are world drops).
local vanillaKeep = setmetatable({}, { __mode = "k" })
local vanillaKnown = setmetatable({}, { __mode = "k" })
-- own[map][id] = a Classic item that is this place's own without being in its vanilla
-- lists. Worked out once for the two data files in hand; a change of either file (the
-- tests swap them) starts the kept rows over.
local ownFor, ownSet = {}, nil
local function ownByMap(data, client)
  if ownSet and ownFor[1] == data and ownFor[2] == client then return ownSet end
  local own = {}
  local function put(map, id)
    if type(map) == "number" and type(id) == "number" and id < Atlas.FOREVER_ITEM_MIN then
      local set = own[map] or {}
      own[map] = set
      set[id] = true
    end
  end
  for _, d in ipairs(type(data) == "table" and type(data.instances) == "table" and data.instances or {}) do
    if type(d) == "table" and type(d.also) == "table" then
      for _, id in ipairs(d.also) do put(d.map, id) end
    end
  end
  for _, d in ipairs(type(client) == "table" and type(client.instances) == "table" and client.instances or {}) do
    if type(d) == "table" and type(d.bosses) == "table" then
      for _, b in ipairs(d.bosses) do
        for _, id in ipairs(type(b) == "table" and type(b.items) == "table" and b.items or {}) do put(d.map, id) end
      end
    end
  end
  ownFor, ownSet = { data, client }, own
  vanillaKeep = setmetatable({}, { __mode = "k" })
  return own
end
local function knownByMap(data)
  if type(data) ~= "table" or type(data.instances) ~= "table" then return nil end
  local known = vanillaKnown[data]
  if known then return known end
  known = {}
  for _, d in ipairs(data.instances) do
    if type(d) == "table" and type(d.map) == "number" and type(d.bosses) == "table" then
      local set = known[d.map] or {}
      known[d.map] = set
      for _, b in ipairs(d.bosses) do
        local items = type(b) == "table" and type(b.items) == "table" and b.items or {}
        for k = 1, #items - 1, 2 do if type(items[k]) == "number" then set[items[k]] = true end end
      end
    end
  end
  vanillaKnown[data] = known
  return known
end
local function keepRows(b, map, known, own)
  local rows = vanillaKeep[b]
  if rows then return rows end
  rows = {}
  local items = type(b.items) == "table" and b.items or {}
  local set = known and type(map) == "number" and known[map]
  local mine = own and type(map) == "number" and own[map]
  for k = 1, #items - 1, 2 do
    local id = items[k]
    if type(id) == "number" and (id >= Atlas.FOREVER_ITEM_MIN or not set or set[id] or (mine and mine[id])) then
      rows[#rows + 1] = id
      rows[#rows + 1] = items[k + 1]
    end
  end
  vanillaKeep[b] = rows
  return rows
end

local function addVanilla(idx, list)
  local OTHER, MIN = Atlas.OTHER, Atlas.FOREVER_ITEM_MIN
  local known = knownByMap(_G.HearthsquareLootData)
  local own = ownByMap(_G.HearthsquareLootData, _G.HearthsquareEverlookLoot)
  for _, d in ipairs(list) do
    local inst = type(d) == "table" and type(d.bosses) == "table"
      and ((type(d.map) == "number" and idx.byMap[d.map])
        or (type(d.name) == "string" and (idx.byName[d.name] or idx.byKey[Atlas.PlaceKey(d.name) or ""])))
    if inst and not inst.forever then
      local lower, prevOrder = nil, 0
      local mine = type(d.map) == "number" and own[d.map] or nil
      for _, b in ipairs(d.bosses) do
        if type(b) == "table" and (b.trash or (type(b.name) == "string" and b.name ~= "")) then
          local enc = type(b.enc) == "number" and b.enc or nil
          local boss
          if b.trash then
            boss = inst.bossByName[OTHER]
          else
            -- by name first: Forever renumbered many encounters
            boss = inst.bossByName[b.name] or inst.bossByName[Atlas.BOSS_ALIASES[b.name] or ""]
            if not boss then
              if not lower then
                lower = {}
                for _, x in ipairs(inst.bosses) do lower[x.name:lower()] = x end
              end
              boss = lower[b.name:lower()] or (enc and inst.bossByEnc[enc]) or nil
            end
          end
          local items = keepRows(b, d.map, known, own)
          for k = 1, #items - 1, 2 do
            local id, chance = items[k], items[k + 1]
            do
              local listed = inst.where[id]
              if boss and boss.has[id] then
                boss.confirmed[id] = boss.confirmed[id] or "forever"
              elseif id >= MIN or (mine and mine[id] and not listed) then
                -- new in Forever, or the place's own Classic item the vanilla lists leave out
                if not boss then
                  boss = newBoss(inst, b.trash and OTHER or b.name, enc)
                  boss.order = prevOrder + 0.5 -- where Forever lists it, between the bosses around it
                end
                addItem(idx, inst, boss, id, "forever", (type(chance) == "number" and chance > 0) and chance or nil)
              elseif listed then
                -- listed under another boss of the place: seen there on Forever
                listed.confirmed[id] = listed.confirmed[id] or "forever"
              end
            end
          end
          if boss then
            -- the number this game client reports wins over the vanilla table's
            if enc then inst.bossByEnc[enc] = boss end
            if enc and boss.enc and boss.enc ~= enc then boss.foreverEnc = enc end
            boss.enc = boss.enc or enc
            prevOrder = boss.order or prevOrder
            inst.sources.vanilla = true
          end
        end
      end
    end
  end
end

-- The dungeons as the game's own item data lists them (EverlookLoot.lua of the
-- Loot Data add-on, read from EverlookDB): which boss an item names. No chances,
-- nothing players saw. A new dungeon nobody has data for gets its bosses and
-- their items. Every other place (a new dungeon ForeverDB's players filled, an
-- older dungeon with its vanilla lists) only gets, on the bosses it has, the
-- items no other source lists there: a boss is never added to such a place.
-- Source "client": never marked as seen. A place is found by its map number
-- first, so the file's spelling of a name never makes a second place.
-- A source of such a place that matches none of its bosses is not guessed onto one:
-- its items wait in inst.pendingUnlisted for the place's "Listed by the game" entry
-- (addUnlisted, once every other source is in).
local function addClient(idx, list)
  for _, d in ipairs(list) do
    if type(d) == "table" and type(d.name) == "string" then
      local inst = (type(d.map) == "number" and idx.byMap[d.map]) or idx.byName[d.name] or idx.byKey[Atlas.PlaceKey(d.name) or ""]
      if inst then
        local filled = #inst.bosses > 0 or not inst.forever
        local lower
        for bi, b in ipairs(type(d.bosses) == "table" and d.bosses or {}) do
          if type(b) == "table" and type(b.name) == "string" and b.name ~= "" then
            local name = Atlas.BOSS_ALIASES[b.name] or b.name
            local boss = inst.bossByName[name]
            if not boss and filled then
              -- the same boss written with other capitals (Rhahk'Zor, Rhahk'zor)
              if not lower then
                lower = {}
                for _, x in ipairs(inst.bosses) do lower[x.name:lower()] = x end
              end
              boss = lower[name:lower()]
            end
            if not boss and not filled then
              boss = newBoss(inst, name)
              boss.order = bi
            end
            if boss then
              for _, id in ipairs(type(b.items) == "table" and b.items or {}) do
                if type(id) == "number" and not boss.has[id] then
                  addItem(idx, inst, boss, id, "client")
                  inst.sources.client = true
                end
              end
            elseif type(b.items) == "table" then
              local wait = inst.pendingUnlisted or {}
              inst.pendingUnlisted = wait
              for _, id in ipairs(b.items) do
                if type(id) == "number" then wait[#wait + 1] = id end
              end
            end
          end
        end
      end
    end
  end
end

-- Loot seen in game (by me or the guild): matched to the right place and boss by map
-- and encounter numbers where known, so names in any language line up with the data.
local function addSeen(idx, instName, raid, map, bossName, id, source, encNames)
  if type(id) ~= "number" then return end
  local inst = (map and idx.byMap[map]) or (type(instName) == "string" and (idx.byName[instName] or idx.byKey[Atlas.PlaceKey(instName) or ""]))
  if not inst then
    if type(instName) ~= "string" or instName == "" then return end
    inst = newInstance(idx, instName, raid, map)
  end
  -- a place known by name only learns its map number from the first loot seen there;
  -- a number the game reports that nobody knew also leads to the place from then on
  if map and not inst.map then inst.map = map end
  if map and not idx.byMap[map] then idx.byMap[map] = inst end
  if instName and instName ~= inst.name then inst.localName = instName end
  if raid then inst.raid = true end
  inst.sources[source] = true
  bossName = (type(bossName) == "string" and bossName ~= "") and bossName or Atlas.OTHER
  local boss = inst.bossByName[bossName]
  if not boss and encNames then
    for enc, b in pairs(inst.bossByEnc) do if encNames[enc] == bossName then boss = b break end end
  end
  -- already listed anywhere in this place: it's now confirmed on Forever (on the
  -- boss it was seen on when that boss lists it, else on the likeliest one)
  local listed = inst.where[id]
  if listed then
    if boss and boss.has[id] then listed = boss end
    listed.confirmed[id] = listed.confirmed[id] or source
    return
  end
  boss = boss or newBoss(inst, bossName)
  addItem(idx, inst, boss, id, source)
end

-- The guild's own sightings shipped in the Loot Data (SightedLoot.lua, built by
-- tools/dev/guild-sightings.js --write: place, boss, item number, how many players saw it).
-- Each row goes onto the named boss of a place the Atlas has, source "sighted", no chance.
-- An item the place already lists keeps its source and is marked as seen on Forever there.
-- A place or boss the Atlas does not have is skipped; "Other drops" (trash) is the place's own.
local function addSighted(idx, list)
  local OTHER = Atlas.OTHER
  for _, d in ipairs(list) do
    local inst = type(d) == "table" and type(d.bosses) == "table"
      and ((type(d.map) == "number" and idx.byMap[d.map])
        or (type(d.name) == "string" and (idx.byName[d.name] or idx.byKey[Atlas.PlaceKey(d.name) or ""])))
    if inst then
      local lower
      for _, b in ipairs(d.bosses) do
        local boss
        if type(b) == "table" and b.trash then
          boss = inst.bossByName[OTHER] or newBoss(inst, OTHER)
        elseif type(b) == "table" and type(b.name) == "string" and b.name ~= "" then
          local name = Atlas.BOSS_ALIASES[b.name] or b.name
          boss = inst.bossByName[name]
          if not boss then
            if not lower then
              lower = {}
              for _, x in ipairs(inst.bosses) do lower[x.name:lower()] = x end
            end
            boss = lower[name:lower()]
          end
        end
        local items = boss and type(b.items) == "table" and b.items or {}
        for k = 1, #items - 1, 2 do
          local id = items[k]
          if type(id) == "number" then
            local listed = inst.where[id]
            if listed then
              if boss.has[id] then listed = boss end
              -- (a row of this same file is no second witness)
              if listed.has[id] ~= "sighted" then listed.confirmed[id] = listed.confirmed[id] or "sighted" end
            else
              addItem(idx, inst, boss, id, "sighted")
              inst.sources.sighted = true
            end
          end
        end
      end
    end
  end
end

-- Each place's "Listed by the game" entry (Atlas.UNLISTED): the items its sources that
-- match no boss name (addClient), each once, unless another source already lists the item
-- in the place. Runs after every other source, so loot seen on a real boss wins. A place
-- whose sources all match, or whose waiting items are all listed already, gets none.
local function addUnlisted(idx)
  for _, inst in ipairs(idx.list) do
    local wait = inst.pendingUnlisted
    inst.pendingUnlisted = nil
    for _, id in ipairs(wait or {}) do
      if not inst.whereAll[id] then
        local entry = inst.unlisted
        if not entry then
          entry = { name = Atlas.UNLISTED, unlisted = true, items = {}, has = {}, chance = {}, confirmed = {} }
          inst.unlisted = entry
          inst.bossByName[Atlas.UNLISTED] = entry
        end
        addItem(idx, inst, entry, id, "client")
        inst.sources.client = true
      end
    end
  end
end

local function bossOrder(a, b)
  if (a.name == Atlas.OTHER) ~= (b.name == Atlas.OTHER) then return b.name == Atlas.OTHER end
  if a.order and b.order then return a.order < b.order end
  if a.order or b.order then return a.order ~= nil end
  return a.name < b.name
end

-- Take one place out of the index again (its items keep their other places).
local function dropPlace(idx, name)
  local inst = idx.byName[name]
  if not inst then return end
  for i = #idx.list, 1, -1 do
    if idx.list[i] == inst then table.remove(idx.list, i) end
  end
  for _, map in ipairs({ idx.byName, idx.byMap, idx.byKey }) do
    for k, v in pairs(map) do
      if v == inst then map[k] = nil end
    end
  end
  for id, places in pairs(idx.places) do
    for i = #places, 1, -1 do
      if places[i] == inst then table.remove(places, i) end
    end
    if #places == 0 then idx.places[id] = nil end
  end
end

local function instOrder(a, b)
  if (a.min ~= nil) ~= (b.min ~= nil) then return a.min ~= nil end
  if a.min and b.min and a.min ~= b.min then return a.min < b.min end
  return a.name < b.name
end

function Atlas:Index()
  local ledgerVersion = HSQ.Ledger and HSQ.Ledger.version or 0
  if self.index and self.indexLedger == ledgerVersion then return self.index end
  -- places[id] = every dungeon and raid the item drops in, source[id] = the likeliest one
  local idx = { list = {}, byName = {}, byMap = {}, byKey = {}, source = {}, places = {} }
  -- 1. the Hearthsquare Loot Data add-on (vanilla loot tables with drop chances);
  -- the game reads it now, the first time anything asks for the index
  HSQ.Items.LootData()
  local data = _G.HearthsquareLootData
  idx.hasData = type(data) == "table" and type(data.instances) == "table"
  if idx.hasData then addTables(idx, data, "data") end
  -- 1b. the same add-on's second file: the dungeons new in WoW: Forever, with
  -- the loot ForeverDB.net's players saw there
  local seen = _G.HearthsquareForeverLoot
  idx.hasForever = type(seen) == "table" and type(seen.instances) == "table"
  if idx.hasForever then
    addTables(idx, seen, "forever")
    for _, inst in ipairs(idx.list) do
      if inst.sources.forever then inst.forever = true end
    end
  end
  -- 1c. the older places as seen in Forever: marks, Forever's new items and encounter numbers
  if type(seen) == "table" and type(seen.vanilla) == "table" then addVanilla(idx, seen.vanilla) end
  -- the dungeons new in WoW: Forever are listed even before anyone has looted in them
  for _, p in ipairs(Atlas.FOREVER_PLACES) do
    local inst = (p.map and idx.byMap[p.map]) or idx.byName[p.name] or idx.byKey[Atlas.PlaceKey(p.name) or ""]
      or newInstance(idx, p.name, p.raid, p.map)
    inst.min, inst.max = inst.min or p.min, inst.max or p.max
    inst.zone, inst.forever = p.zone, true
    if p.raid then inst.raid = true end
    if p.map and not inst.map then inst.map = p.map; idx.byMap[p.map] = inst end
  end
  -- 1d. what the game's own item data lists and no other source has (read from EverlookDB)
  local client = _G.HearthsquareEverlookLoot
  if type(client) == "table" and type(client.instances) == "table" then addClient(idx, client.instances) end
  -- 2. the catalog built from the game's own drop data (empty on WoW: Forever so far)
  local scan = HSQ.LootAtlasData
  for _, d in ipairs(scan and scan.instances or {}) do
    for _, b in ipairs(d.bosses or {}) do
      for _, id in ipairs(b.items or {}) do addSeen(idx, d.name, d.raid, nil, b.name, id, "game") end
    end
  end
  -- 3. what I've looted myself, 4. what guildmates have looted
  local encNames = self:EncounterNames()
  for instName, i in pairs(self:Seen() or {}) do
    for bossName, ids in pairs(i.bosses or {}) do
      for id in pairs(ids) do addSeen(idx, instName, i.raid, i.map, bossName, id, "mine", encNames) end
    end
  end
  if HSQ.Ledger and HSQ.DB and HSQ.DB:GuildKey() then
    for _, e in ipairs(HSQ.Ledger:Entries("drops")) do
      for _, id in ipairs(e.d.items or {}) do addSeen(idx, e.d.zone, e.d.raid, e.d.map, e.d.boss, id, "guild", encNames) end
    end
  end
  -- 5. what Hearthsquare players saw drop, shipped in the Loot Data (SightedLoot.lua)
  local sighted = _G.HearthsquareSightedLoot
  if type(sighted) == "table" and type(sighted.instances) == "table" then addSighted(idx, sighted.instances) end
  -- 6. the items the game lists in a place under no boss it has: the place's last entry
  addUnlisted(idx)
  -- the outdoor raid bosses are not a place of the Atlas (see Atlas.OUTDOORS)
  if not Atlas.OUTDOORS then dropPlace(idx, Atlas.WORLD) end
  -- nor are the raids of classic, which WoW: Forever does not have (see Atlas.CLASSIC_RAIDS)
  if not Atlas.CLASSIC_RAIDS then
    for _, name in ipairs(Atlas.CLASSIC_RAID_NAMES) do dropPlace(idx, name) end
  end
  table.sort(idx.list, instOrder)
  for _, inst in ipairs(idx.list) do
    table.sort(inst.bosses, bossOrder)
    -- learned local boss names (other languages) replace the English ones on screen
    for pos, b in ipairs(inst.bosses) do
      b.pos = pos
      local learned = (b.foreverEnc and encNames[b.foreverEnc]) or (b.enc and encNames[b.enc])
      if learned then b.label = learned end
    end
    -- the "Listed by the game" entry comes after every boss, "Other drops" included
    if inst.unlisted then inst.unlisted.pos, inst.unlisted.label = #inst.bosses + 1, L["Listed by the game"] end
    for _, all in pairs(inst.whereAll) do
      if #all > 1 then table.sort(all, function(a, b) return a.pos < b.pos end) end
    end
  end
  -- the one place to name for an item that drops in several: the best chance
  for id, places in pairs(idx.places) do
    local best, bestBoss
    for _, inst in ipairs(places) do
      local b = inst.where[id]
      if not bestBoss or (b.chance[id] or 0) > (bestBoss.chance[id] or 0) then best, bestBoss = inst, b end
    end
    -- (an item of a "Listed by the game" entry has a place but no boss)
    idx.source[id] = { inst = best.name, boss = (not bestBoss.unlisted) and bestBoss.name or nil }
  end
  self.index, self.indexLedger = idx, ledgerVersion
  return idx
end

-- Dungeons and raids: kind = "all" | "dungeon" | "raid"
function Atlas:Instances(kind)
  local out = {}
  for _, inst in ipairs(self:Index().list) do
    -- (the open world lists its zones elsewhere: searches there still cover every place)
    if kind == nil or kind == "all" or kind == "world" or (kind == "raid") == inst.raid then out[#out + 1] = inst end
  end
  return out
end

function Atlas:Instance(name)
  local idx = self:Index()
  return idx.byName[name] or (type(name) == "number" and idx.byMap[name]) or (type(name) == "string" and idx.byKey[Atlas.PlaceKey(name) or ""]) or nil
end

-- The name shown for a place (in the player's language once learned)
function Atlas:DisplayName(inst)
  if type(inst) == "string" then inst = self:Instance(inst) or { name = inst } end
  if inst.name == self.WORLD then return L["World bosses"] end
  return inst.localName or inst.name
end

-- Where an item drops: instance name, boss name (or nil if unknown)
function Atlas:SourceOf(id)
  local s = self:Index().source[Items.IdFromLink(id) or -1]
  if s then return s.inst, s.boss end
end

function Atlas:Icon(inst)
  if type(inst) == "string" then inst = self:Instance(inst) or { name = inst } end
  return self.ICONS[inst.name] or (inst.raid and self.RAID_ICON or self.DUNGEON_ICON)
end

-- The dungeon or raid the player is in right now: Atlas name, raid?, map number. nil outside.
function Atlas:Current()
  if not GetInstanceInfo then return nil end
  local name, kind, _, _, _, _, _, map = GetInstanceInfo()
  if (kind == "party" or kind == "raid") and type(name) == "string" and name ~= "" and not Util.IsSecret(name) then
    if type(map) ~= "number" or Util.IsSecret(map) then map = nil end
    local known = map and self:Index().byMap[map]
    return known and known.name or name, kind == "raid", map, name
  end
end

---------------------------------------------------------------------------
-- Item facts and filters
---------------------------------------------------------------------------
-- Cached instant facts for an item: { loc, classID, subclassID, icon }
local facts = {}
function Atlas.Facts(id)
  local f = facts[id]
  if f then return f end
  f = {}
  if C_Item and C_Item.GetItemInfoInstant then
    local ok, _, _, subType, loc, icon, classID, subclassID = pcall(C_Item.GetItemInfoInstant, id)
    if ok then
      f.loc, f.icon, f.classID, f.subclassID = loc, icon, classID, subclassID
      if type(subType) == "string" and subType ~= "" then f.subType = subType end -- the game's own word for it ("Mail")
    end
  end
  facts[id] = f
  return f
end

-- What kind of thing an item is, for the Atlas's tabs: "gear" (anything worn or
-- wielded), "recipe" (the game's own Recipe class: patterns, plans, formulas,
-- schematics, manuals) or "other" (gems, keys, lockboxes, quest items, mounts).
Atlas.ITEM_KINDS = { "gear", "recipe", "other" }
local NOT_GEAR = { [""] = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_NON_EQUIP = true, INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true }
function Atlas.KindOf(id)
  local f = Atlas.Facts(id)
  if f.classID == 9 then return "recipe" end
  if type(f.loc) == "string" and not NOT_GEAR[f.loc] then return "gear" end
  return "other"
end

-- Name and quality: the game's, else the saved or bundled ones (see Items.Known).
-- Asks the game to load the item when it has not (unless quiet).
function Atlas.NameOf(id, quiet)
  local name, quality, _, from = Items.Known(id, quiet)
  if from ~= "game" and not quiet then Items.RequestLoad(id) end -- the answer is announced (see OnEnable)
  return name, quality
end

-- Does the game say it has no such item? (it answered a load request with "no")
function Atlas.IsUnknown(id) return Items.unknown[id] == true end
-- Can a class ever wear or wield an item? A rule on the game's item facts alone:
-- classID 4 is armor (subclass 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield, 7 libram,
-- 8 idol, 9 totem), classID 2 is a weapon (subclasses as Enum.ItemWeaponSubclass).
-- Anything that is not armor or a weapon, every cloak, ring, neck, trinket, shirt
-- and tabard, a class this table does not know, and a weapon kind it does not
-- list, all count as usable. Class limits written on an item's tooltip are not
-- known here, so they are not applied.
local ARMOR_KINDS = {
  WARRIOR = { 1, 2, 3, 4, 6 }, PALADIN = { 1, 2, 3, 4, 6, 7 }, HUNTER = { 1, 2, 3 },
  ROGUE = { 1, 2 }, PRIEST = { 1 }, SHAMAN = { 1, 2, 3, 6, 9 },
  MAGE = { 1 }, WARLOCK = { 1 }, DRUID = { 1, 2, 8 },
}
-- the weapon kinds a class cannot use (everything else is fine)
local NO_WEAPONS = {
  WARRIOR = { 19 },
  PALADIN = { 2, 3, 10, 13, 15, 16, 18, 19 },
  HUNTER = { 4, 5, 19 },
  ROGUE = { 1, 5, 6, 8, 10, 19 },
  PRIEST = { 0, 1, 2, 3, 5, 6, 7, 8, 13, 16, 18 },
  SHAMAN = { 2, 3, 6, 7, 8, 16, 18, 19 },
  MAGE = { 0, 1, 2, 3, 4, 5, 6, 8, 13, 16, 18 },
  WARLOCK = { 0, 1, 2, 3, 4, 5, 6, 8, 13, 16, 18 },
  DRUID = { 0, 1, 2, 3, 7, 8, 16, 18, 19 },
}
local WEARS_ANYWHERE = { INVTYPE_CLOAK = true, INVTYPE_FINGER = true, INVTYPE_NECK = true, INVTYPE_TRINKET = true,
  INVTYPE_BODY = true, INVTYPE_TABARD = true }
local function listed(list, v)
  for _, x in ipairs(list) do if x == v then return true end end
  return false
end
function Atlas.CanUse(class, classID, subclassID, loc)
  if type(class) ~= "string" or not ARMOR_KINDS[class] then return true end
  if type(classID) ~= "number" or type(subclassID) ~= "number" then return true end
  if classID == 4 then
    if subclassID == 0 or WEARS_ANYWHERE[loc or ""] then return true end
    if subclassID > 9 then return true end
    return listed(ARMOR_KINDS[class], subclassID)
  end
  if classID == 2 then return not listed(NO_WEAPONS[class], subclassID) end
  return true
end

-- Does an item pass the filters? f = { slot, armor, quality, text, usableBy = a class file }
function Atlas.Matches(id, f)
  if not f then return true end
  if f.kind and f.kind ~= "all" and Atlas.KindOf(id) ~= f.kind then return false end
  local x = Atlas.Facts(id)
  local slot = slotByValue[f.slot or "all"]
  if slot and slot.value ~= "all" then
    local loc = x.loc or ""
    if slot.other then
      if loc ~= "" and loc ~= "INVTYPE_NON_EQUIP_IGNORE" then return false end
    elseif not slot.locs[loc] then
      return false
    end
  end
  if f.usableBy and not Atlas.CanUse(f.usableBy, x.classID, x.subclassID, x.loc) then return false end
  if f.armor and f.armor ~= "all" then
    -- cloaks and jewelry count for every armor type
    local loc = x.loc or ""
    local any = loc == "INVTYPE_CLOAK" or loc == "INVTYPE_FINGER" or loc == "INVTYPE_NECK" or loc == "INVTYPE_TRINKET"
    if x.classID == 4 and not any and x.subclassID ~= f.armor and x.subclassID ~= 0 then return false end
    if x.classID == 4 and x.subclassID == 6 then return false end -- shields
    if x.classID == 2 then return false end -- weapons are not armor
  end
  if (f.quality or 0) > 0 or (f.text and f.text ~= "") then
    local name, quality = Atlas.NameOf(id, f.quiet)
    if (f.quality or 0) > 0 and quality and quality < f.quality then return false end
    if f.text and f.text ~= "" then
      -- capitals of every alphabet count as their small letters ("Меч" finds "меч")
      if f.lowOf ~= f.text then f.low, f.lowOf = Atlas.Low(f.text), f.text end
      if not name or not Atlas.Low(name):find(f.low, 1, true) then return false end
    end
  end
  return true
end

-- One row for the item list: the item as one boss drops it.
--   n = how many bosses of this place drop it, bosses = all of them (when n > 1)
local function itemRow(inst, b, id)
  local all = inst.whereAll[id]
  local r = { id = id, boss = b.name, bossLabel = b.label, bossPos = b.pos, inst = inst.name, source = b.has[id],
    chance = b.chance[id], confirmed = b.confirmed[id], n = #all }
  if #all > 1 then r.bosses = all end
  return r
end

-- A place's bosses with its "Listed by the game" entry last, for walking every item.
local function withUnlisted(inst)
  if not inst.unlisted then return inst.bosses end
  local all = {}
  for i, b in ipairs(inst.bosses) do all[i] = b end
  all[#all + 1] = inst.unlisted
  return all
end
Atlas.WithUnlisted = withUnlisted

-- Best chance first; rows with the same chance keep the order they were listed in.
local function byChance(rows)
  for i, r in ipairs(rows) do r.i = i end
  table.sort(rows, function(a, b)
    local ca, cb = a.chance or -1, b.chance or -1
    if ca ~= cb then return ca > cb end
    return a.i < b.i
  end)
  return rows
end

-- Items of one boss, or of a whole place when boss is nil, filtered
-- (filters = { kind, slot, armor, quality, text }).
--   One boss: what that boss drops, best chance first.
--   Whole place: every item ONCE, under the boss most likely to drop it, in the
--   order the bosses are met; items that several bosses drop come last.
function Atlas:Items(instName, bossName, filters)
  local inst = self:Instance(instName)
  local out = {}
  if not inst then return out end
  if bossName then
    local b = inst.bossByName[bossName]
    for _, id in ipairs(b and b.items or {}) do
      if Atlas.Matches(id, filters) then out[#out + 1] = itemRow(inst, b, id) end
    end
    return byChance(out)
  end
  local seen = {}
  for _, b in ipairs(withUnlisted(inst)) do
    for _, id in ipairs(b.items) do
      if not seen[id] then
        seen[id] = true
        if Atlas.Matches(id, filters) then
          local r = itemRow(inst, inst.where[id], id)
          for _, other in ipairs(r.bosses or {}) do r.confirmed = r.confirmed or other.confirmed[id] end
          out[#out + 1] = r
        end
      end
    end
  end
  for i, r in ipairs(out) do r.i = i end
  table.sort(out, function(a, b)
    if (a.n > 1) ~= (b.n > 1) then return b.n > 1 end
    if a.bossPos ~= b.bossPos then return a.bossPos < b.bossPos end
    local ca, cb = a.chance or -1, b.chance or -1
    if ca ~= cb then return ca > cb end
    return a.i < b.i
  end)
  return out
end

-- Whether any source knows loot for a boss (or, with no boss, for a place): false for
-- a boss of a new raid nobody has looted yet, whatever the filters. The page shows
-- "loot not known yet" there instead of "no items match".
function Atlas:LootKnown(instName, bossName)
  local inst = self:Instance(instName)
  if not inst then return false end
  if bossName then
    local b = inst.bossByName[bossName]
    return b ~= nil and #b.items > 0
  end
  return inst.count > 0
end

-- How many different items a boss (or a whole place) has, filtered, without building the rows.
function Atlas:Count(instName, bossName, filters)
  local inst = self:Instance(instName)
  if not inst then return 0 end
  local n = 0
  if bossName then
    local b = inst.bossByName[bossName]
    for _, id in ipairs(b and b.items or {}) do if Atlas.Matches(id, filters) then n = n + 1 end end
    return n
  end
  for id in pairs(inst.whereAll) do if Atlas.Matches(id, filters) then n = n + 1 end end
  return n
end

-- The same count per kind, for the tabs: { gear, recipe, other, all }.
function Atlas:KindCounts(instName, bossName, filters)
  local out = { gear = 0, recipe = 0, other = 0, all = 0 }
  local inst = self:Instance(instName)
  if not inst then return out end
  local f = {}
  for k, v in pairs(filters or {}) do f[k] = v end
  f.kind = nil
  local function count(id)
    if Atlas.Matches(id, f) then
      local kind = Atlas.KindOf(id)
      out[kind], out.all = out[kind] + 1, out.all + 1
    end
  end
  if bossName then
    local b = inst.bossByName[bossName]
    for _, id in ipairs(b and b.items or {}) do count(id) end
  else
    for id in pairs(inst.whereAll) do count(id) end
  end
  return out
end

-- Every boss and place an item drops from, best chance first:
-- { { inst, instLabel, boss, bossLabel, chance, confirmed, raid } }
function Atlas:Sources(item)
  local id = type(item) == "number" and item or Items.IdFromLink(item)
  local out = {}
  if not id then return out end
  for _, inst in ipairs(self:Index().places[id] or {}) do
    for _, b in ipairs(inst.whereAll[id]) do
      -- an item of the "Listed by the game" entry: the place is known, the boss is not
      local label = b.unlisted and L["Boss not known yet"] or (b.name == self.OTHER and L["Other drops"] or (b.label or b.name))
      out[#out + 1] = { inst = inst.name, instLabel = self:DisplayName(inst), boss = (not b.unlisted) and b.name or nil,
        unlisted = b.unlisted, raid = inst.raid, bossLabel = label,
        chance = b.chance[id], confirmed = b.confirmed[id] and true or false }
    end
  end
  return byChance(out)
end

-- Search every dungeon and raid: each item once, at the place most likely to
-- drop it (places = how many places drop it). Stops at limit results.
function Atlas:Search(filters, kind, limit)
  local out, seen = {}, {}
  limit = limit or 400
  local idx = self:Index()
  for _, inst in ipairs(self:Instances(kind)) do
    for _, b in ipairs(withUnlisted(inst)) do
      for _, id in ipairs(b.items) do
        if not seen[id] then
          seen[id] = true
          if Atlas.Matches(id, filters) then
            -- the likeliest place overall, unless that kind of place is filtered away
            local s = idx.source[id]
            local best = s and idx.byName[s.inst]
            if not best or (kind and kind ~= "all" and (kind == "raid") ~= best.raid) then best = inst end
            local r = itemRow(best, best.where[id], id)
            r.places = #idx.places[id]
            out[#out + 1] = r
            if #out >= limit then return out, true end
          end
        end
      end
    end
  end
  return out, false
end

---------------------------------------------------------------------------
-- Every item in the game (Data/ItemCatalog.lua), for searching beyond what's been seen
---------------------------------------------------------------------------
Atlas.ALL = "*all*"   -- the "Every item in the game" entry in the browser

-- The scan the catalog was made from stopped at item 260,000, and most of the gear
-- of Forever's own dungeons and raids has a higher number. Such items come from what
-- the Loot Atlas lists and from the rewards of the dungeon quests.
function Atlas:CatalogIds()
  if self.catalogIds then return self.catalogIds end
  local out, id = {}, 0
  local data = HSQ.ItemCatalogData
  for i, g in ipairs(data and data.gaps or {}) do id = id + g; out[i] = id end
  if id > 0 then
    local last, more, seen = id, {}, {}
    local function take(item)
      if type(item) == "number" and item > last and not seen[item] then seen[item] = true; more[#more + 1] = item end
    end
    for item in pairs(self:Index().source) do take(item) end
    local quests = _G.HearthsquareQuestData
    for _, list in pairs(type(quests) == "table" and type(quests.places) == "table" and quests.places or {}) do
      for _, q in ipairs(list) do
        for _, item in ipairs(type(q.r) == "table" and q.r or {}) do take(item) end
        for _, item in ipairs(type(q.ch) == "table" and q.ch or {}) do take(item) end
      end
    end
    table.sort(more)
    for _, item in ipairs(more) do out[#out + 1] = item end
  end
  self.catalogIds = out
  return out
end

-- Placeholder and test items the game still contains; never offered.
local JUNK = { "^Monster %- ", "^Test ", "^TEST ", "^zz", "^%[PH%]", "^OLD", "^Deprecated", "^Deptecated", "^QA ", "^DEBUG" }
function Atlas.IsJunk(name)
  if type(name) ~= "string" then return false end
  for _, p in ipairs(JUNK) do if name:find(p) then return true end end
  -- developer test items end in "(Test)", in any letter case ("Mail Helmet D (test)")
  if name:lower():find("(test)", 1, true) then return true end
  return false
end

-- Search every item in the game. Needs a name or a slot so the list stays useful.
-- Items already in a dungeon or raid show where they drop; the rest say "not seen yet".
function Atlas:SearchAll(filters, limit)
  local out = {}
  limit = limit or 400
  local f = {}
  for k, v in pairs(filters or {}) do f[k] = v end
  f.quiet = true -- names load in the background (WarmNames), never thousands at once
  filters = f
  if (filters.text or "") == "" and (filters.slot or "all") == "all" then return out, false, true end
  self:WarmNames()
  local idx = self:Index()
  for _, id in ipairs(self:CatalogIds()) do
    if Atlas.Matches(id, filters) and not Atlas.IsJunk((Atlas.NameOf(id, true))) then
      local s = idx.source[id]
      local b = s and idx.byName[s.inst] and idx.byName[s.inst].where[id]
      out[#out + 1] = { id = id, inst = s and s.inst, boss = s and s.boss, source = s and "seen" or "unseen",
        chance = b and b.chance[id], confirmed = b and b.confirmed[id] }
      if #out >= limit then return out, true end
    end
  end
  return out, false
end

-- Ask the game for every item's name, a few dozen at a time, so name
-- searches over the whole game work. Runs once per session, on first use.
Atlas.WARM_BATCH, Atlas.WARM_DELAY = 40, 0.1
function Atlas:WarmNames()
  if self.warming or not (C_Item and C_Item.RequestLoadItemDataByID) then return end
  self.warming = true
  local ids, pos = self:CatalogIds(), 1
  local function batch()
    local stop = math.min(#ids, pos + self.WARM_BATCH - 1)
    for i = pos, stop do
      local id = ids[i]
      if not (C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) then pcall(C_Item.RequestLoadItemDataByID, id) end
    end
    pos = stop + 1
    self.warmAt = stop
    if pos <= #ids then C_Timer.After(self.WARM_DELAY, batch) else self.warmed = true end
  end
  batch()
end

-- How far the names are: how many items the game was asked about so far, and
-- how many there are. Equal once it is done.
function Atlas:WarmProgress()
  local total = #self:CatalogIds()
  if self.warmed then return total, total end
  return math.min(self.warmAt or 0, total), total
end

function Atlas:Counts()
  local n, b, i = 0, 0, 0
  for _, inst in ipairs(self:Index().list) do
    n = n + 1; b = b + #inst.bosses; i = i + inst.count
  end
  return n, b, i
end

---------------------------------------------------------------------------
-- Recording loot as it happens
---------------------------------------------------------------------------
-- The boss loot belongs to right now (killed in the last two minutes), or nil.
function Atlas:BossNow()
  local k = self.lastKill
  if k and GetTime() - k.t <= self.BOSS_WINDOW then return k.name end
end

Atlas.encounterNames = {}   -- encounter id -> boss name, learned as bosses are fought

function Atlas:OnEncounterStart(encounterID, name)
  if type(encounterID) == "number" and not Util.IsSecret(encounterID) and type(name) == "string" and not Util.IsSecret(name) then
    local names = self:EncounterNames()
    if names[encounterID] ~= name then names[encounterID] = name; self.index = nil end
  end
end

function Atlas:OnEncounterEnd(encounterID, name, _, _, success)
  self:OnEncounterStart(encounterID, name)
  if success ~= 1 or type(name) ~= "string" or Util.IsSecret(name) then return end
  self.lastKill = { name = name, t = GetTime() }
end

-- The game says exactly which boss an item came from: the most reliable source.
function Atlas:OnEncounterLoot(encounterID, itemID, itemLink)
  if Util.IsSecret(encounterID) or Util.IsSecret(itemID) then return end
  local boss = type(encounterID) == "number" and self:EncounterNames()[encounterID] or nil
  local link = (type(itemLink) == "string" and not Util.IsSecret(itemLink)) and itemLink or (type(itemID) == "number" and ("item:" .. itemID)) or nil
  if link then self:RecordLink(link, boss) end
end

function Atlas:RecordLink(link, boss)
  local _, raid, map, localName = self:Current()
  if not localName or type(link) ~= "string" or Util.IsSecret(link) then return end
  local d = Items.Describe(link)
  if d.id and (d.quality or 2) >= 2 then self:Remember(localName, boss or self:BossNow(), d.id, raid, map) end
end

-- Loot window: everything in it, from the boss if one just died.
function Atlas:OnLootOpened()
  if not self:Current() then return end
  local count = type(GetNumLootItems) == "function" and GetNumLootItems() or 0
  if type(count) ~= "number" or Util.IsSecret(count) or type(GetLootSlotLink) ~= "function" then return end
  for slot = 1, count do
    local ok, link = pcall(GetLootSlotLink, slot)
    if ok then self:RecordLink(link) end
  end
end

function Atlas:OnLootChat(text)
  if not self:Current() or type(text) ~= "string" or Util.IsSecret(text) then return end
  for _, link in ipairs(Items.LinksIn(text)) do self:RecordLink(link) end
end

function Atlas:OnEnable()
  HSQ:OnWoW("ENCOUNTER_START", function(...) Atlas:OnEncounterStart(...) end)
  HSQ:OnWoW("ENCOUNTER_END", function(...) Atlas:OnEncounterEnd(...) end)
  HSQ:OnWoW("ENCOUNTER_LOOT_RECEIVED", function(...) Atlas:OnEncounterLoot(...) end)
  HSQ:OnWoW("LOOT_OPENED", function() Atlas:OnLootOpened() end)
  HSQ:OnWoW("CHAT_MSG_LOOT", function(text) Atlas:OnLootChat(text) end)
  -- names arrive from the game a moment after they're asked for; tell open screens (at most twice a second)
  -- (the game answers a name request with one event or the other, depending on how it was asked)
  local pending = false
  local function namesArrived()
    if pending then return end
    pending = true
    C_Timer.After(0.5, function() pending = false; HSQ:Fire("ATLAS_NAMES") end)
  end
  -- both events carry (itemID, success): an id the game says it does not know
  -- is remembered, so screens say "Unknown item" instead of "Loading..." for ever
  local function answered(id, success)
    if type(id) == "number" and not Util.IsSecret(id) then Items.Answered(id, success) end
  end
  HSQ:OnWoW("GET_ITEM_INFO_RECEIVED", function(id, success) answered(id, success); namesArrived() end)
  -- This one fires for every item tooltip anywhere in the game, so it only
  -- counts while the Atlas itself is waiting for a name it asked for.
  HSQ:OnWoW("ITEM_DATA_LOAD_RESULT", function(id, success)
    answered(id, success)
    if not Atlas.namesWanted then return end
    Atlas.namesWanted = false
    namesArrived()
  end)
  -- a loot session: ask ahead for the items it puts up
  HSQ:On("LOOT_SESSION_CHANGED", function()
    local s = HSQ.Session and HSQ.Session.current
    if type(s) ~= "table" or type(s.items) ~= "table" then return end
    local ids = {}
    for _, item in pairs(s.items) do
      local id = type(item) == "table" and (item.id or Items.IdFromLink(item.link))
      if type(id) == "number" then ids[#ids + 1] = id end
    end
    Items.Prefetch(ids)
  end)
  HSQ:RegisterSlash("atlas", function() if HSQ.LootBrowser then HSQ.LootBrowser:Open() end end, L["open the Loot Atlas (every dungeon and raid, and what drops there)"])
end

-- Small letters for comparing names. Plain letters take the fast way; a text
-- with accented or Cyrillic letters goes through Util.Lower, which knows them.
function Atlas.Low(s)
  if type(s) ~= "string" then return "" end
  if s:find("[\128-\255]") then return HSQ.Util.Lower(s) end
  return s:lower()
end

-- The dungeon or raid a piece of text names ("Molten Core Friday"), or nil.
function Atlas:FindInText(text)
  if type(text) ~= "string" or text == "" then return nil end
  local low = Atlas.Low(text)
  local best
  for _, inst in ipairs(self:Index().list) do
    for _, name in ipairs({ inst.name, inst.localName }) do
      if name and low:find(Atlas.Low(name), 1, true) and (not best or #name > #best.match) then best = { inst = inst, match = name } end
    end
    -- "The Deadmines" is often written without "The"
    local short = inst.name:gsub("^The ", "")
    if short ~= inst.name and low:find(Atlas.Low(short), 1, true) and (not best or #short > #best.match) then best = { inst = inst, match = short } end
  end
  return best and best.inst or nil
end

-- The place whose painting suits a piece of text: a dungeon or raid, else a battleground
-- ({ map, name }; it has no page in the Atlas), else nil.
Atlas.BATTLEGROUNDS = { { name = "Alterac Valley", map = 30, field = true }, { name = "Warsong Gulch", map = 489, field = true },
  { name = "Arathi Basin", map = 529, field = true }, { name = "Darkspear Islands", field = true } }
function Atlas:PictureOf(text)
  local inst = self:FindInText(text)
  if inst or type(text) ~= "string" then return inst end
  local low = Atlas.Low(text)
  for _, bg in ipairs(Atlas.BATTLEGROUNDS) do
    local own = bg.map and _G.GetRealZoneText and _G.GetRealZoneText(bg.map)
    if low:find(Atlas.Low(bg.name), 1, true) or type(own) == "string" and own ~= "" and low:find(Atlas.Low(own), 1, true) then return bg end
  end
end

-- Where an item drops, for showing next to it anywhere (loot sessions, reserves,
-- wishlists): { inst, boss, chance, confirmed } or nil when the Atlas doesn't know.
function Atlas:DropInfo(item)
  local id = Items.IdFromLink(item)
  if not id then return nil end
  local idx = self:Index()
  local s = idx.source[id]
  if not s then return nil end
  local inst = idx.byName[s.inst]
  local b = inst and inst.where[id]
  -- more = how many other bosses (here or elsewhere) drop it too
  local total = 0
  for _, place in ipairs(idx.places[id] or {}) do total = total + #place.whereAll[id] end
  -- (unlisted: from the place's "Listed by the game" entry, no boss)
  local unlisted = b and b.unlisted or nil
  return { inst = self:DisplayName(inst or s.inst), boss = b and not unlisted and (b.label or b.name) or s.boss, unlisted = unlisted,
    chance = b and b.chance[id], confirmed = b and b.confirmed[id] and true or false, more = math.max(0, total - 1) }
end

-- "Ragnaros, Molten Core, 22% chance, confirmed on Forever" (short = without the place)
function Atlas:DropText(item, short)
  local d = self:DropInfo(item)
  if not d then return nil end
  local parts = {}
  local boss = d.unlisted and L["Boss not known yet"] or ((d.boss and d.boss ~= self.OTHER) and d.boss or L["Other drops"])
  parts[1] = short and boss or (boss .. ", " .. d.inst)
  if d.more > 0 then parts[1] = parts[1] .. " " .. string.format(L["(+%d more)"], d.more) end
  if d.chance then
    local p = d.chance
    parts[#parts + 1] = string.format(L["%s%% chance"], p < 1 and "<1" or ((p >= 10 or p == math.floor(p)) and tostring(math.floor(p + 0.5)) or string.format("%.1f", p)))
  end
  if d.confirmed then parts[#parts + 1] = "|cff40c040" .. L["confirmed on Forever"] .. "|r" end
  return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- The open world (ForeverWorld.lua of the Loot Data add-on, from ForeverDB.net):
-- rare spawns, vendors with limited stock, and where items drop outside
-- dungeons. Built once, the first time it is asked (never at login); it does not
-- change with the ledger, so it stays apart from the index above.
---------------------------------------------------------------------------
Atlas.ZONE_ICON = "Interface\\Icons\\INV_Misc_Map02"
Atlas.VENDOR_ICON = "Interface\\GossipFrame\\VendorGossipIcon"
Atlas.RARE_ICON = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
Atlas.DROPS = "*drops*"   -- the "other drops seen here" source of a zone
-- English zone names, only for when the game cannot name a map (proper names, never translated here)
Atlas.ZONE_NAMES = {
  [1411] = "Durotar", [1412] = "Mulgore", [1413] = "The Barrens", [1414] = "Kalimdor", [1415] = "Eastern Kingdoms",
  [1416] = "Alterac Mountains", [1417] = "Arathi Highlands", [1418] = "Badlands", [1419] = "Blasted Lands",
  [1420] = "Tirisfal Glades", [1421] = "Silverpine Forest", [1422] = "Western Plaguelands", [1423] = "Eastern Plaguelands",
  [1424] = "Hillsbrad Foothills", [1425] = "The Hinterlands", [1426] = "Dun Morogh", [1427] = "Searing Gorge",
  [1428] = "Burning Steppes", [1429] = "Elwynn Forest", [1430] = "Deadwind Pass", [1431] = "Duskwood", [1432] = "Loch Modan",
  [1433] = "Redridge Mountains", [1434] = "Stranglethorn Vale", [1435] = "Swamp of Sorrows", [1436] = "Westfall",
  [1437] = "Wetlands", [1438] = "Teldrassil", [1439] = "Darkshore", [1440] = "Ashenvale", [1441] = "Thousand Needles",
  [1442] = "Stonetalon Mountains", [1443] = "Desolace", [1444] = "Feralas", [1445] = "Dustwallow Marsh", [1446] = "Tanaris",
  [1447] = "Azshara", [1448] = "Felwood", [1449] = "Un'Goro Crater", [1450] = "Moonglade", [1451] = "Silithus",
  [1452] = "Winterspring", [1453] = "Stormwind City", [1454] = "Orgrimmar", [1455] = "Ironforge", [1456] = "Thunder Bluff",
  [1457] = "Darnassus", [1458] = "Undercity", [2521] = "Zephras Isle",
}

-- A zone's name as the game says it (in the player's language), else the English one.
local zoneNames = {}
function Atlas.ZoneName(map)
  if type(map) ~= "number" then return nil end
  local n = zoneNames[map]
  if n then return n end
  if C_Map and C_Map.GetMapInfo then
    local ok, info = pcall(C_Map.GetMapInfo, map)
    local name = ok and type(info) == "table" and info.name
    if type(name) == "string" and name ~= "" and not Util.IsSecret(name) then n = name end
  end
  n = n or Atlas.ZONE_NAMES[map] or string.format(L["Map %d"], map)
  zoneNames[map] = n
  return n
end

local function num(v) return type(v) == "number" and v == v and v or nil end

-- Every item the dungeon and raid tables know, straight from the data files (no
-- index needed): an item listed there has a dungeon source, not an open-world line.
local function dungeonItems(out)
  local function take(list)
    for _, d in ipairs(type(list) == "table" and list or {}) do
      for _, b in ipairs(type(d) == "table" and type(d.bosses) == "table" and d.bosses or {}) do
        local items = type(b) == "table" and type(b.items) == "table" and b.items or {}
        for k = 1, #items - 1, 2 do if type(items[k]) == "number" then out[items[k]] = true end end
      end
    end
  end
  local data, seen = _G.HearthsquareLootData, _G.HearthsquareForeverLoot
  if type(data) == "table" then take(data.instances) end
  if type(seen) == "table" then
    take(seen.instances)
    -- the older places: only Forever's own items join their tables (see addVanilla)
    for _, d in ipairs(type(seen.vanilla) == "table" and seen.vanilla or {}) do
      for _, b in ipairs(type(d) == "table" and type(d.bosses) == "table" and d.bosses or {}) do
        local items = type(b) == "table" and type(b.items) == "table" and b.items or {}
        for k = 1, #items - 1, 2 do
          if type(items[k]) == "number" and items[k] >= Atlas.FOREVER_ITEM_MIN then out[items[k]] = true end
        end
      end
    end
  end
  return out
end

local function sortedKeys(t)
  local out = {}
  for k in pairs(t) do if type(k) == "number" then out[#out + 1] = k end end
  table.sort(out)
  return out
end

-- The open world, by zone:
--   world.zones = { zone, ... } by name; world.byMap[uiMap] = zone
--   zone = { map, name, rares = { rare }, vendors = { vendor }, drops = { { id, from, chance } },
--            sources = { { key, label, icon, kind, n, lo, hi } } (for the middle column), count }
--   world.item[id] = the one open-world source to name for an item (direct read):
--            { kind = "vendor" | "rare" | "drop", name, map, chance, more, limited }
--   world.ids = every item with an open-world source; world.dungeon[id] = true when a
--   dungeon or raid table lists the item; world.has = false without the data.
function Atlas:World()
  if self.world then return self.world end
  local w = { zones = {}, byMap = {}, item = {}, ids = {}, dungeon = {}, has = false }
  HSQ.Items.LootData()
  local data = _G.HearthsquareForeverWorld
  if type(data) ~= "table" then
    self.world = w
    return w
  end
  w.has = true
  dungeonItems(w.dungeon)
  local function zone(map)
    local z = w.byMap[map]
    if not z then
      z = { map = map, world = true, rares = {}, vendors = {}, drops = {}, sources = {}, count = 0, items = {} }
      w.byMap[map] = z
      w.zones[#w.zones + 1] = z
    end
    return z
  end
  local function source(id, s)
    if not w.item[id] then w.item[id] = s; w.ids[#w.ids + 1] = id end
  end
  -- vendors: every vendor names what it sells; zones list those with limited stock
  local vendors, stock, counts = type(data.vendors) == "table" and data.vendors or {}, type(data.stock) == "table" and data.stock or {}, type(data.vendorCount) == "table" and data.vendorCount or {}
  for _, npc in ipairs(sortedKeys(stock)) do
    local v, list = vendors[npc], stock[npc]
    local map = type(v) == "table" and num(v[3])
    if map and type(v[1]) == "string" and type(list) == "table" then
      local rec = { id = npc, name = v[1], title = type(v[2]) == "string" and v[2] or "", x = num(v[4]), y = num(v[5]), side = v[6], items = {} }
      local limited = false
      for k = 1, #list - 3, 4 do
        local id, price, stack, lim = num(list[k]), num(list[k + 1]), num(list[k + 2]), num(list[k + 3])
        if id then
          rec.items[#rec.items + 1] = { id = id, price = price or 0, stack = stack or 1, limited = lim or 0 }
          if (lim or 0) > 0 then limited = true end
          local others = math.max(0, (num(counts[id]) or 1) - 1)
          source(id, { kind = "vendor", name = rec.name, map = map, more = others, limited = (lim or 0) > 0 and lim or nil })
        end
      end
      if limited then local z = zone(map); z.vendors[#z.vendors + 1] = rec end
    end
  end
  -- rare spawns, in each zone players saw them (rares that live in a dungeon are left to the dungeon)
  local rareAt = {} -- rare name -> zone with the most spots
  for _, npc in ipairs(sortedKeys(type(data.rares) == "table" and data.rares or {})) do
    local r = data.rares[npc]
    if type(r) == "table" and type(r.name) == "string" and not r.inst and type(r.spots) == "table" then
      local loot = {}
      local list = type(r.loot) == "table" and r.loot or {}
      for k = 1, #list - 1, 2 do
        local id, chance = num(list[k]), num(list[k + 1])
        if id then loot[#loot + 1] = { id = id, chance = (chance or 0) > 0 and chance or nil } end
      end
      local lv = type(r.lv) == "table" and r.lv or {}
      local best, bestN
      for _, map in ipairs(sortedKeys(r.spots)) do
        local spots = r.spots[map]
        local n = type(spots) == "string" and select(2, spots:gsub(";", ";")) + 1 or 0
        if n > 0 then
          local z = zone(map)
          z.rares[#z.rares + 1] = { id = npc, name = r.name, lo = num(lv[1]), hi = num(lv[2]), rank = num(r.rank), spots = n, loot = loot }
          if not bestN or n > bestN then best, bestN = map, n end
        end
      end
      if best then
        rareAt[r.name] = rareAt[r.name] or best
        for _, x in ipairs(loot) do source(x.id, { kind = "rare", name = r.name, map = best, chance = x.chance }) end
      end
    end
  end
  -- where items drop: the creature they dropped from most (placed in a zone when it is a known rare)
  local drops = type(data.drops) == "table" and data.drops or {}
  for _, id in ipairs(sortedKeys(drops)) do
    local d = drops[id]
    if type(d) == "table" and type(d[1]) == "string" and d[1] ~= "" then
      local chance = num(d[2])
      local map = rareAt[d[1]]
      source(id, { kind = "drop", name = d[1], map = map, chance = (chance or 0) > 0 and chance or nil, more = math.max(0, (num(d[3]) or 1) - 1) })
      if map then
        local z = w.byMap[map]
        local inList = false
        for _, r in ipairs(z.rares) do
          if r.name == d[1] then for _, x in ipairs(r.loot) do if x.id == id then inList = true end end end
        end
        if not inList then z.drops[#z.drops + 1] = { id = id, from = d[1], chance = (chance or 0) > 0 and chance or nil } end
      end
    end
  end
  table.sort(w.ids)
  -- each zone: its name, and the sources of the middle column (rares by level, then vendors, then other drops)
  for _, z in ipairs(w.zones) do
    z.name = Atlas.ZoneName(z.map)
    table.sort(z.rares, function(a, b)
      if (a.lo or 0) ~= (b.lo or 0) then return (a.lo or 0) < (b.lo or 0) end
      return a.name < b.name
    end)
    table.sort(z.vendors, function(a, b) return a.name < b.name end)
    local seen = {}
    local function count(id) if not seen[id] then seen[id] = true; z.count = z.count + 1 end end
    for _, r in ipairs(z.rares) do
      z.sources[#z.sources + 1] = { key = "r" .. r.id, label = r.name, icon = Atlas.RARE_ICON, kind = "rare", rec = r, n = #r.loot, lo = r.lo, hi = r.hi }
      if not z.min or (r.lo and r.lo < z.min) then z.min = r.lo end
      if r.hi and (not z.max or r.hi > z.max) then z.max = r.hi end
      for _, x in ipairs(r.loot) do count(x.id) end
    end
    for _, v in ipairs(z.vendors) do
      z.sources[#z.sources + 1] = { key = "v" .. v.id, label = v.name, icon = Atlas.VENDOR_ICON, kind = "vendor", rec = v, n = #v.items }
      for _, x in ipairs(v.items) do count(x.id) end
    end
    if #z.drops > 0 then
      z.sources[#z.sources + 1] = { key = Atlas.DROPS, label = L["Other drops seen here"], kind = "drops", n = #z.drops }
      for _, x in ipairs(z.drops) do count(x.id) end
    end
    z.bosses = z.sources -- the shape the window's facts and counts read
  end
  table.sort(w.zones, function(a, b) return a.name < b.name end)
  self.world = w
  return w
end

-- One zone (uiMap number) or nil.
function Atlas:Zone(map) return self:World().byMap[map] end

-- One open-world source of a zone, by its key, or nil.
function Atlas:ZoneSource(map, key)
  local z = self:Zone(map)
  for _, s in ipairs(z and z.sources or {}) do if s.key == key then return s end end
  return nil
end

-- The items of a zone (or of one of its sources), filtered: rows for the item list.
--   { id, world = true, zone, boss = source key, bossLabel, kind, chance, price, stack, limited }
-- With no source: every source's items under it, rares first.
function Atlas:WorldItems(map, key, filters)
  local out = {}
  local z = self:Zone(map)
  if not z then return out end
  for _, s in ipairs(z.sources) do
    if not key or key == s.key then
      local function row(id, extra)
        if not Atlas.Matches(id, filters) then return end
        local r = { id = id, world = true, zone = map, boss = s.key, bossLabel = s.label, kind = s.kind }
        for k, v in pairs(extra) do r[k] = v end
        out[#out + 1] = r
      end
      if s.kind == "rare" then
        local rows = {}
        local at = {}
        for k, x in ipairs(s.rec.loot) do rows[#rows + 1] = x; at[x] = k end
        -- equal chances keep the order of the data (the sort alone would shuffle them)
        table.sort(rows, function(a, b)
          local ca, cb = a.chance or -1, b.chance or -1
          if ca ~= cb then return ca > cb end
          return at[a] < at[b]
        end)
        for _, x in ipairs(rows) do row(x.id, { chance = x.chance }) end
      elseif s.kind == "vendor" then
        for _, x in ipairs(s.rec.items) do row(x.id, { price = x.price, stack = x.stack, limited = x.limited > 0 and x.limited or nil }) end
      else
        for _, x in ipairs(z.drops) do row(x.id, { chance = x.chance, from = x.from }) end
      end
    end
  end
  return out
end

-- The one open-world source of an item (a direct read once built), or nil.
function Atlas:WorldSource(item)
  local id = type(item) == "number" and item or Items.IdFromLink(item)
  return id and self:World().item[id] or nil
end

-- "Sold by Corina Steele, Elwynn Forest (+10 more)", "Drops from Gruff Swiftbite,
-- Elwynn Forest, 28%", "Drops from Defias Thug (+206 more)". nil when none is known.
function Atlas.WorldText(s)
  if type(s) ~= "table" then return nil end
  local place = s.name .. (s.map and (", " .. Atlas.ZoneName(s.map)) or "")
  local more = (s.more or 0) > 0 and (" " .. string.format(L["(+%d more)"], s.more)) or ""
  local text
  if s.kind == "vendor" then
    text = string.format(L["Sold by %s"], place) .. more
    if s.limited then text = text .. ", " .. L["limited stock"] end
  else
    text = string.format(L["Drops from %s"], place) .. more
  end
  if s.chance then
    local p = s.chance
    text = text .. ", " .. (p < 1 and "<1" or ((p >= 10 or p == math.floor(p)) and tostring(math.floor(p + 0.5)) or string.format("%.1f", p))) .. "%"
  end
  return text
end

-- Search the open world: each item with an open-world source and no dungeon or
-- raid source, once. skip[id] = already listed. Stops at limit results.
function Atlas:SearchWorld(filters, limit, skip)
  local out = {}
  local w = self:World()
  if not w.has then return out, false end
  local f = {}
  for k, v in pairs(filters or {}) do f[k] = v end
  f.quiet = true
  local source = self:Index().source
  for _, id in ipairs(w.ids) do
    if not (skip and skip[id]) and not source[id] and Atlas.Matches(id, f) then
      out[#out + 1] = { id = id, world = w.item[id], source = "world" }
      if #out >= (limit or 400) then return out, true end
    end
  end
  return out, false
end
