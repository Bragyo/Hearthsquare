-- Item facts from the game (never from websites), and Warmarks prices.
local _, HSQ = ...
local Items = {}
HSQ.Items = Items

-- How valuable each slot is relative to a chest piece (1.0). GM-editable later.
Items.SLOT_WEIGHTS = {
  INVTYPE_2HWEAPON = 2.0, INVTYPE_WEAPON = 1.5, INVTYPE_WEAPONMAINHAND = 1.5, INVTYPE_RANGED = 1.0,
  INVTYPE_TRINKET = 1.25, INVTYPE_HEAD = 1.0, INVTYPE_CHEST = 1.0, INVTYPE_ROBE = 1.0, INVTYPE_LEGS = 1.0,
  INVTYPE_SHOULDER = 0.75, INVTYPE_HAND = 0.75, INVTYPE_FEET = 0.75, INVTYPE_WAIST = 0.75,
  INVTYPE_NECK = 0.56, INVTYPE_FINGER = 0.56, INVTYPE_CLOAK = 0.56, INVTYPE_WRIST = 0.56,
  INVTYPE_WEAPONOFFHAND = 0.5, INVTYPE_SHIELD = 0.5, INVTYPE_HOLDABLE = 0.5, INVTYPE_RANGEDRIGHT = 0.5,
  INVTYPE_THROWN = 0.5, INVTYPE_RELIC = 0.5,
}

Items.QUALITY_BY_COLOUR = { ff9d9d9d = 0, ffffffff = 1, ff1eff00 = 2, ff0070dd = 3, ffa335ee = 4, ffff8000 = 5 }

function Items.IdFromLink(link)
  if type(link) == "number" then return link end
  if type(link) ~= "string" then return nil end
  return tonumber(link:match("item:(%d+)"))
end

---------------------------------------------------------------------------
-- Names and links as the game knows them. A record may hold a stand-in link
-- ("[Item 17063]", made while the game had not loaded the item): it is never
-- shown as a name. The real name is asked for, and ATLAS_NAMES says when it came.
---------------------------------------------------------------------------
Items.unknown = {}   -- ids the game answered "no such item" for
Items.asked = {}     -- id -> when the game was last asked to load it
local ASK_AGAIN = 15

local function clean(v)
  if type(v) ~= "string" or v == "" then return nil end
  if HSQ.Util and HSQ.Util.IsSecret and HSQ.Util.IsSecret(v) then return nil end
  return v
end

-- The text between the brackets of a link, or nil when it is only the stand-in.
local function bracketText(link)
  if type(link) ~= "string" then return nil end
  local t = link:match("%[(.-)%]")
  if not t or t == "" or t:match("^Item %d+$") then return nil end
  return t
end
Items.BracketText = bracketText

local function isStandIn(link)
  return type(link) == "string" and link:find("|h%[", 1) ~= nil and bracketText(link) == nil
end
Items.IsStandIn = isStandIn

-- Ask the game to load an item (at most every few seconds per item).
-- Returns true when it asked.
function Items.RequestLoad(id)
  if type(id) ~= "number" or id <= 0 or Items.unknown[id] then return end
  local now = GetTime and GetTime() or 0
  if Items.asked[id] and now - Items.asked[id] < ASK_AGAIN then return end
  if not (C_Item and C_Item.RequestLoadItemDataByID) then return end
  Items.asked[id] = now
  if HSQ.Atlas then HSQ.Atlas.namesWanted = true end -- so the answer is announced
  pcall(C_Item.RequestLoadItemDataByID, id)
  return true
end

local function gameName(id)
  if C_Item and C_Item.GetItemNameByID then
    local ok, n = pcall(C_Item.GetItemNameByID, id)
    if ok then return clean(n) end
  end
end

local function number(v)
  if type(v) ~= "number" then return nil end
  if HSQ.Util and HSQ.Util.IsSecret and HSQ.Util.IsSecret(v) then return nil end
  return v
end

-- What the game itself says now: name, quality, item level (each may be nil).
-- quick = skip the item level (one game call less, for long searches).
local function gameFacts(id, quick)
  local name = gameName(id)
  local quality, level
  if C_Item and C_Item.GetItemQualityByID then
    local ok, q = pcall(C_Item.GetItemQualityByID, id)
    if ok then quality = number(q) end
  end
  if name and not quick and C_Item and C_Item.GetItemInfo then
    local ok, n, _, q, l = pcall(C_Item.GetItemInfo, id)
    if ok and clean(n) then quality, level = quality or number(q), number(l) end
  end
  return name, quality, level
end

---------------------------------------------------------------------------
-- Names that show at once. Lookup order for name, quality and item level:
--   1. the game's own answer,
--   2. what the game told this account before (saved, per client language),
--   3. the English names bundled with the Hearthsquare Loot Data add-on,
--   4. nothing (screens show "Loading..." while the item is asked for).
-- Only the game's own answers are saved; bundled English never is.
---------------------------------------------------------------------------
Items.CACHE_MAX = 6000
local book -- this language's saved cache, once opened

local function clientLocale()
  local ok, loc = pcall(function() return GetLocale and GetLocale() end)
  return (ok and type(loc) == "string" and loc ~= "") and loc or "enUS"
end

local function gameBuild()
  local GetBuildInfo = _G.GetBuildInfo
  if type(GetBuildInfo) ~= "function" then return nil end
  local ok, _, build = pcall(GetBuildInfo)
  if ok and (type(build) == "string" or type(build) == "number") then return tostring(build) end
end

-- The saved cache for this client's language: { ids = { [id] = { name, quality, level, order } }, n, seq }.
-- Emptied when the game's build changes (names can change with a patch).
function Items.Cache()
  if book then return book end
  local acc = HSQ.DB and HSQ.DB.Account and HSQ.DB:Account()
  if type(acc) ~= "table" then return nil end
  local root, build = acc.itemCache, gameBuild()
  if type(root) ~= "table" or type(root.langs) ~= "table" or root.build ~= build then
    root = { build = build, langs = {} }
    acc.itemCache = root
  end
  local loc = clientLocale()
  local b = root.langs[loc]
  if type(b) ~= "table" or type(b.ids) ~= "table" then
    b = { ids = {}, n = 0, seq = 0 }
    root.langs[loc] = b
  end
  b.n, b.seq = tonumber(b.n) or 0, tonumber(b.seq) or 0
  book = b
  return b
end

-- Forget the opened cache (a reload, or tests that swap the saved data).
function Items.ResetCache() book = nil end

-- Keep the newest entries when the cache is over its size.
local function prune(b)
  local list = {}
  for id, e in pairs(b.ids) do list[#list + 1] = { id = id, seq = type(e) == "table" and tonumber(e[4]) or 0 } end
  table.sort(list, function(x, y) return x.seq < y.seq end)
  local keep = math.floor(Items.CACHE_MAX * 0.9) -- a little room, so this runs rarely
  for i = 1, #list - keep do b.ids[list[i].id] = nil end
  b.n = math.min(#list, keep)
end

-- Save what the game told us about an item (only real game answers come here).
function Items.Remember(id, name, quality, level)
  name = clean(name)
  if type(id) ~= "number" or not name then return end
  local b = Items.Cache()
  if not b then return end
  local e = b.ids[id]
  if type(e) ~= "table" then e = nil end
  quality = number(quality) or (e and e[2])
  level = number(level) or (e and e[3])
  if e and e[1] == name and e[2] == quality and e[3] == level then return end
  b.seq = b.seq + 1
  if not e then b.n = b.n + 1 end
  b.ids[id] = { name, quality, level, b.seq }
  if b.n > Items.CACHE_MAX then prune(b) end
end

-- The Hearthsquare Loot Data add-on is "load on demand": the game does not read
-- it at login. The first reader that needs it asks here, once; true when its
-- tables are there. A player without the add-on (or with it switched off) gets
-- false every time, at no cost after the first ask.
local dataAsked = false
function Items.LootData()
  if _G.HearthsquareLootData ~= nil or _G.HearthsquareLootItems ~= nil then return true end
  if dataAsked then return false end
  dataAsked = true
  local load = C_AddOns and C_AddOns.LoadAddOn
  if type(load) == "function" then pcall(load, "Hearthsquare_LootData") end
  return _G.HearthsquareLootData ~= nil or _G.HearthsquareLootItems ~= nil
end

-- The bundled English facts: { name, quality, level } or nil.
local bundledCache = {}
local function bundled(id)
  local hit = bundledCache[id]
  if hit ~= nil then return hit or nil end
  Items.LootData()
  local data = _G.HearthsquareLootItems
  local s = type(data) == "table" and data[id]
  hit = false
  if type(s) == "string" then
    local q, l, n = s:match("^(%d+),(%d+),(.+)$")
    if n then hit = { n, tonumber(q), tonumber(l) } end
  end
  bundledCache[id] = hit
  return hit or nil
end

-- name, quality, item level, and where the name came from ("game" | "cache" | "bundled"),
-- each nil when nobody knows. quick = for long searches: no item level, nothing saved.
function Items.Known(id, quick)
  if type(id) ~= "number" then return nil end
  local name, quality, level = gameFacts(id, quick)
  local from = name and "game" or nil
  if name and not quick then Items.Remember(id, name, quality, level) end
  if name and quality and (level or quick) then return name, quality, level, from end
  local b = Items.Cache()
  local e = b and b.ids[id]
  if type(e) == "table" then
    if not name and type(e[1]) == "string" then name, from = e[1], "cache" end
    quality, level = quality or number(e[2]), level or number(e[3])
  end
  if not (name and quality and level) then
    local x = bundled(id)
    if x then
      if not name then name, from = x[1], "bundled" end
      quality, level = quality or x[2], level or x[3]
    end
  end
  return name, quality, level, from
end

-- The game answered a load request (called by Atlas from the game's events).
-- An item this addon asked for is saved in the cache.
function Items.Answered(id, success)
  if type(id) ~= "number" then return end
  local mine = Items.asked[id] ~= nil
  Items.asked[id] = nil
  if success == false then Items.unknown[id] = true else Items.unknown[id] = nil end
  if mine and success ~= false then
    local name, quality, level = gameFacts(id)
    if name then Items.Remember(id, name, quality, level) end
  end
end

---------------------------------------------------------------------------
-- Asking ahead: a list about to be shown asks the game for what it has not
-- loaded, a few items per frame.
---------------------------------------------------------------------------
Items.BATCH = 10
local queue, head, queued, ticking = {}, 1, {}, false

local function tick()
  local sent = 0
  while sent < Items.BATCH and head <= #queue do
    local id = queue[head]
    head = head + 1
    queued[id] = nil
    if not gameName(id) and Items.RequestLoad(id) then sent = sent + 1 end
  end
  if head > #queue then
    queue, head, ticking = {}, 1, false
  elseif C_Timer and C_Timer.After then
    C_Timer.After(0, tick)
  else
    ticking = false
  end
end

-- ids = a list of item ids (or links). The first batch is asked for at once.
function Items.Prefetch(ids)
  if type(ids) ~= "table" or not (C_Item and C_Item.RequestLoadItemDataByID) then return end
  local added = false
  for _, x in ipairs(ids) do
    local id = Items.IdFromLink(x)
    if id and id > 0 and not queued[id] and not Items.unknown[id] and not gameName(id) then
      queued[id] = true
      queue[#queue + 1] = id
      added = true
    end
  end
  if added and not ticking then
    ticking = true
    tick()
  end
end

local function gameLink(id)
  if C_Item and C_Item.GetItemInfo then
    local ok, _, link = pcall(C_Item.GetItemInfo, id)
    if ok then return clean(link) end
  end
end

-- The name to show and where it came from: the game's ("game"), else what the
-- game told this account before ("cache"), else the text of a real stored link
-- ("link"), else the bundled English one ("bundled"), else nil (show
-- L["Loading..."]). Unless the game had it, the game is asked to load it.
function Items.Name(linkOrId)
  local id = Items.IdFromLink(linkOrId)
  if not id then return bracketText(linkOrId) end
  local name, _, _, from = Items.Known(id)
  if from == "game" then return name, from end
  if from == "cache" then Items.RequestLoad(id); return name, from end
  local text = bracketText(linkOrId)
  if text then return text, "link" end
  Items.RequestLoad(id)
  return name, name and from or nil
end

-- What to print for an item's name: the name, "Unknown item" when the game says
-- there is no such item, else "Loading...".
function Items.Label(linkOrId)
  local name = Items.Name(linkOrId)
  if name then return name end
  local id = Items.IdFromLink(linkOrId)
  if id and Items.unknown[id] then return HSQ.L["Unknown item"] end
  return HSQ.L["Loading..."]
end

-- A link to show: a real stored link as it is, else the game's own, else the
-- stored stand-in (its picture and tooltip still work by item number).
function Items.Link(linkOrId)
  local id = Items.IdFromLink(linkOrId)
  if type(linkOrId) == "string" and not isStandIn(linkOrId) and linkOrId:find("|H", 1, true) then return linkOrId end
  local real = id and gameLink(id)
  if real then return real end
  if id then Items.RequestLoad(id) end
  return type(linkOrId) == "string" and linkOrId or nil
end

Items.QUALITY_HEX = {}
for hex, q in pairs(Items.QUALITY_BY_COLOUR) do Items.QUALITY_HEX[q] = hex end

-- Common (white) items cannot be read on parchment: there they are drawn in the
-- dark ink of the page text. surface: true (a page, when the skin is on) or the
-- frame the text is drawn on.
local function onParchment(surface)
  local Skin = HSQ.Skin
  if not surface or not Skin then return false end
  if type(surface) == "table" then return Skin.OnParchment and Skin:OnParchment(surface) and true or false end
  return Skin.Enabled and Skin:Enabled() and true or false
end
Items.OnParchment = onParchment

function Items.Ink(text, surface)
  if type(text) ~= "string" or not onParchment(surface) then return text end
  local c = HSQ.Skin.INK and HSQ.Skin.INK.text
  if not c then return text end
  local hex = string.format("|cff%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
  return (text:gsub("|c[fF][fF][fF][fF][fF][fF][fF][fF]", hex))
end

-- Text for a title or a line: a real link (coloured, clickable), else the known
-- name in its quality colour (not clickable until the game has the item), else
-- "Loading..." or "Unknown item". surface: see Items.Ink (white turns to ink on parchment).
local display
function Items.Display(linkOrId, surface)
  local text = display(linkOrId)
  if surface then return Items.Ink(text, surface) end
  return text
end

display = function(linkOrId)
  local link = Items.Link(linkOrId)
  if link and not isStandIn(link) then return link end
  local id = Items.IdFromLink(linkOrId)
  if not id then return link or "?" end
  local name = Items.Name(linkOrId)
  if not name then return Items.Label(linkOrId) end
  local _, quality = Items.Known(id, true)
  if quality == nil and type(link) == "string" then
    local colour = link:match("^|c(%x%x%x%x%x%x%x%x)")
    quality = colour and Items.QUALITY_BY_COLOUR[colour:lower()]
  end
  local hex = quality and Items.QUALITY_HEX[quality]
  return hex and ("|c" .. hex .. name .. "|r") or name
end

-- Extract every item link from a piece of text (chat, whispers).
function Items.LinksIn(text)
  local out = {}
  if type(text) ~= "string" then return out end
  for link in text:gmatch("|c%x+|Hitem:[^|]+|h%[[^%]]+%]|h|r") do out[#out + 1] = link end
  if #out == 0 then -- links without colour codes
    for link in text:gmatch("|Hitem:[^|]+|h%[[^%]]+%]|h") do out[#out + 1] = link end
  end
  return out
end

-- Type tags used by the Loot Charter.
local function tagsFor(d)
  local t = {}
  local loc = d.loc or ""
  if d.classID == 2 then t.weapon = true end
  if d.classID == 4 then t.armor = true end
  if loc == "INVTYPE_TRINKET" then t.trinket = true end
  if loc == "INVTYPE_FINGER" then t.ring = true end
  if loc == "INVTYPE_NECK" then t.neck = true end
  if loc == "INVTYPE_CLOAK" then t.cloak = true end
  if d.classID == 9 then t.recipe = true end
  if d.classID == 12 then t.quest = true end
  if d.classID == 7 then t.material = true end
  if d.classID == 15 and d.subclassID == 5 then t.mount = true end
  if d.classID == 15 and d.subclassID == 2 then t.pet = true end
  if d.classID == 15 and d.subclassID == 0 and (d.quality or 0) >= 4 then t.token = true end
  if d.bind == 2 then t.boe = true end
  return t
end
Items.TagsFor = tagsFor

-- A description of an item: { id, link, name, quality, ilvl, loc, classID, subclassID, bind, tags }
-- Returns a partial description while the game is still loading the item.
function Items.Describe(linkOrId)
  local id = Items.IdFromLink(linkOrId)
  local d = { id = id, link = type(linkOrId) == "string" and linkOrId or nil }
  local C = C_Item
  if C and C.GetItemInfo and id then
    local ok, name, link, quality, ilvl, _, _, _, _, loc, icon, _, classID, subclassID, bind = pcall(C.GetItemInfo, linkOrId)
    if ok and name then
      -- a stand-in link is replaced by the game's own
      local keep = d.link ~= nil and not isStandIn(d.link)
      d.name, d.link, d.quality, d.ilvl, d.loc, d.icon = name, keep and d.link or link or d.link, quality, ilvl, loc, icon
      d.classID, d.subclassID, d.bind = classID, subclassID, bind
    end
  end
  if not d.name and id then
    -- the game's name, the saved one, a stored link's text or the bundled one; asks the game to load it
    local from
    d.name, from = Items.Name(linkOrId)
    -- provisional: not the game's own answer yet, so not worth keeping a copy of
    d.provisional = d.name ~= nil and (from == "cache" or from == "bundled") or nil
    local _, quality, level = Items.Known(id, true)
    d.quality, d.ilvl = d.quality or quality, d.ilvl or level
    if isStandIn(d.link) then d.link = gameLink(id) or d.link end
  end
  if C and C.GetItemInfoInstant and id and not d.classID then
    local ok, _, _, _, loc, icon, classID, subclassID = pcall(C.GetItemInfoInstant, id)
    if ok then d.loc, d.icon, d.classID, d.subclassID = d.loc or loc, d.icon or icon, classID, subclassID end
  end
  if d.quality == nil and type(d.link) == "string" then
    -- the link colour tells the quality even before the game has loaded the item
    local colour = d.link:match("^|c(%x%x%x%x%x%x%x%x)")
    d.quality = colour and Items.QUALITY_BY_COLOUR[colour:lower()]
  end
  d.tags = tagsFor(d)
  return d
end

-- An item's price weight: 2^((itemLevel - reference) / 26) x slot weight.
-- (Doubles about every 26 item levels, the curve long used by EPGP guilds.)
-- A chest piece at the reference level weighs 1.
function Items.Weight(d, cfg)
  local ilvl = d.ilvl or cfg.ref
  local weight = Items.SLOT_WEIGHTS[d.loc or ""] or 1.0
  if cfg.slotWeights and cfg.slotWeights[d.loc or ""] then weight = cfg.slotWeights[d.loc] end
  return 2 ^ ((ilvl - cfg.ref) / 26) * weight
end

-- Warmarks price: the team's price level x the item's weight.
function Items.Price(d, cfg)
  if cfg.itemPrices and d.id and cfg.itemPrices[d.id] then return cfg.itemPrices[d.id] end
  return math.max(1, math.floor(cfg.priceBase * Items.Weight(d, cfg) + 0.5))
end
