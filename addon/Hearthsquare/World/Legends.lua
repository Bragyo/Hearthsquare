-- Hall of Legends: the game's own statistics for every member who shares them,
-- turned into guild totals, boards and titles.
--
-- Where the numbers come from. Addons cannot read the combat log on this
-- client, so everything is read the way the game's own Statistics window does
-- it: GetStatisticsCategoryList / GetCategoryNumAchievements / GetStatistic,
-- with the name from GetAchievementInfo. Only numbers are kept.
--
-- Which statistic is which. Nothing depends on a statistic's number alone:
-- each title names its statistic by a stable key (Legends.STATS) holding an
-- optional number and English name patterns. On an English client the key is
-- matched against the game's own names; the small key -> number map travels
-- with the numbers, so other languages learn it from an English guildmate.
-- Any statistic at all can still be shown as a board under the game's own name.
--
-- Sharing works like profiles: my own numbers go to the guild at login and
-- when they changed by a meaningful amount; a copy of an offline member is
-- passed on by ONE guildmate who holds it (a one-packet claim first).
-- Privacy category "stats": switched off, nothing is sent; a member who asked
-- for privacy is never stored, listed or given a title.
--
-- Beside the game's statistics the Hall keeps a few things of its own:
--   * dungeon counters (bosses defeated and days visited per dungeon and raid),
--     counted by every member's own Hearthsquare and shared with the statistics,
--     for the dungeon ledger, which also reads the boss kills the game itself
--     keeps (statistics named "... (place)") and shows the larger count;
--   * who held each title last time it was worked out, so a title changing
--     hands becomes news (Legends:RecentChanges);
--   * the item level each member was first seen with in a month, for the gear
--     board's "this month" (gear itself is Guild/Gear.lua's, privacy "gear").
local _, HSQ = ...
local Legends = HSQ:NewModule("Legends")
local Util, Ledger = HSQ.Util, HSQ.Ledger

Legends.MIN_GAP = 600        -- seconds between two of my own broadcasts
Legends.READ_GAP = 60        -- seconds between two reads of my own statistics
Legends.READ_EVERY = 900     -- the slow timer
Legends.ASK_GAP = 600        -- seconds between two requests to the guild (opening the page)
Legends.ASK_FORCED = 30      -- ... and when the Refresh button is pressed
Legends.ASK_NAMES = 30       -- members named in one request
Legends.STALE = 12 * 3600    -- an online member's copy older than this is asked for again
Legends.MAX_STATS = 90       -- statistics sent and kept per member
Legends.MAX_ID = 10000000    -- statistic numbers above this are refused
Legends.MAX_VALUE = 1e13     -- so is any value above this (gold is kept in copper)
Legends.FUTURE_SLACK = 300   -- a passed-on copy may be dated this far ahead (clocks differ)
Legends.MONTHS = 2           -- month baselines kept: this month's and last month's
Legends.MAX_PLACES = 60      -- dungeons and raids counted, sent and kept per member
Legends.MAX_PLACE_NAME = 48  -- a place's name is at most this long
Legends.MAX_RUN = 99999      -- bosses defeated in one place: anything above is cut to this
Legends.MAX_RUN_DAYS = 9999  -- ... and days visited
Legends.NEWS_KEEP = 50       -- title changes remembered
Legends.NEWS_GAP = 3600      -- one change per title is news in this many seconds
Legends.GEAR_ASK_GAP = 300   -- seconds between two rounds of asking for gear (the Gear tab)
Legends.GEAR_ASK = 6         -- members asked for their gear in one round
Legends.version = 0          -- goes up whenever anything that boards are built from changes
Legends.stats = { relayed = 0, quiet = 0, cancelled = 0 }

local MAX_PACKED = Legends.MAX_STATS * 24
-- (every dungeon and raid there is comes to about 750 characters, five packets)
local MAX_RUNS_PACKED = 1600
local MAX_CATEGORY, MAX_READ = 600, 4000 -- statistics looked at per category and per read

---------------------------------------------------------------------------
-- The statistics titles are built on. key = { id (optional, filled in once the
-- game's list is known), names (exact English names), patterns (Lua patterns,
-- tried on the lower-case name), money (the value is an amount of gold) }.
---------------------------------------------------------------------------
Legends.STATS = {
  deaths = { names = { "Total deaths" }, patterns = { "^total deaths$", "^deaths$" } },
  drown = { names = { "Deaths from drowning" }, patterns = { "drown" } },
  fall = { names = { "Deaths from falling" }, patterns = { "deaths from falling", "falling" } },
  fire = { names = { "Deaths from fire and lava" }, patterns = { "fire and lava", "lava" } },
  fatigue = { names = { "Deaths from fatigue" }, patterns = { "fatigue" } },
  hogger = { names = { "Deaths from Hogger" }, patterns = { "hogger" } },
  dungeondeaths = { names = { "Total deaths in 5-player dungeons", "Total deaths in dungeons" }, patterns = { "deaths in .*dungeons" } },
  pvpdeaths = { names = { "Total deaths from other players" }, patterns = { "deaths from other players", "deaths from players", "killed by .*players" } },
  kills = { names = { "Creatures killed" }, patterns = { "^creatures killed", "^total kills$" } },
  critters = { names = { "Critters killed" }, patterns = { "critters killed" } },
  killingblows = { names = { "Total Killing Blows" }, patterns = { "^total killing blows$", "^killing blows$" } },
  hk = { names = { "Total Honorable Kills" }, patterns = { "^total honorable kills$", "^honorable kills$" } },
  duelswon = { names = { "Duels won" }, patterns = { "^duels won" } },
  duelslost = { names = { "Duels lost" }, patterns = { "^duels lost" } },
  bgs = { names = { "Battlegrounds played" }, patterns = { "^battlegrounds played" } },
  quests = { names = { "Quests completed" }, patterns = { "^quests completed$", "^total quests completed" } },
  abandoned = { names = { "Quests abandoned" }, patterns = { "quests abandoned" } },
  flights = { names = { "Flight paths taken" }, patterns = { "flight paths taken", "flights taken" } },
  dungeons = { names = { "Total 5-player dungeons entered", "Dungeons entered" }, patterns = { "dungeons entered" } },
  hearth = { names = { "Hearthstones used", "Number of times hearthed" }, patterns = { "hearthstones? used", "times hearthed" } },
  mounts = { names = { "Mounts owned" }, patterns = { "^mounts owned", "^mounts$" } },
  fish = { names = { "Fish caught", "Fish and other things caught" }, patterns = { "^fish caught", "^fish and other things caught" } },
  goldowned = { names = { "Most gold ever owned" }, patterns = { "gold ever owned" }, money = true },
  goldlooted = { names = { "Gold looted" }, patterns = { "^gold looted", "^gold from loot" }, money = true },
  auctions = { names = { "Auctions posted" }, patterns = { "auctions posted" } },
  need = { names = { "Need rolls made on loot" }, patterns = { "need rolls" } },
  travelgold = { names = { "Gold spent on travel" }, patterns = { "gold spent on travel", "spent on flights" }, money = true },
  epics = { names = { "Epic items acquired" }, patterns = { "^epic items" } },
  food = { names = { "Food eaten" }, patterns = { "^food eaten$", "^total food eaten" } },
  drinks = { names = { "Beverages consumed" }, patterns = { "^beverages consumed$", "^drinks consumed$" } },
  potions = { names = { "Health potions consumed", "Healing potions consumed" }, patterns = { "health potions", "healing potions" } },
  bandages = { names = { "Bandages used" }, patterns = { "bandages used" } },
  healthstones = { names = { "Healthstones used" }, patterns = { "healthstones used" } },
  hugs = { names = { "Number of hugs", "Hugs given" }, patterns = { "hugs" } },
  summons = { names = { "Summons accepted" }, patterns = { "summons accepted" } },
}

-- Boards built from what Hearthsquare records itself (no game statistic needed).
-- periodless: the number is not kept by month. percent: shown as a percentage.
Legends.OWN = {
  bosses = { label = "Boss kills attended" },
  loot = { label = "Items won" },
  attendance = { label = "Raid attendance", periodless = true, percent = true },
  crowns = { label = "Crowns earned" },
  contracts = { label = "Contracts completed" },
  kudos = { label = "Kudos received", periodless = true },
  points = { label = "Achievement points", periodless = true },
  hk = { label = "Honorable kills" },
  prepared = { label = "Most prepared", periodless = true },
}
Legends.OWN_ORDER = { "bosses", "loot", "attendance", "crowns", "contracts", "kudos", "points", "hk", "prepared" }

Legends.CATEGORIES = {
  { id = "mishaps", label = "Deaths and mishaps" },
  { id = "fighting", label = "Fighting" },
  { id = "adventuring", label = "Adventuring" },
  { id = "gold", label = "Gold and trade" },
  { id = "daily", label = "Daily life" },
  { id = "guild", label = "Guild life" },
}

-- The titles. stat = a key of Legends.STATS, own = a key of Legends.OWN.
-- icon = a game icon, skin = one of our own icons (with the game icon as the
-- fallback). art = its own painted picture (Media/Titles). lowest = the smallest number wins, among members of minLevel and up.
Legends.TITLES = {
  { key = "deaths", cat = "mishaps", art = "corpse", stat = "deaths", icon = "Ability_Rogue_FeignDeath",
    title = "Professional Corpse", line = "Most deaths of any kind." },
  { key = "drown", cat = "mishaps", art = "drown", stat = "drown", icon = "Spell_Shadow_DemonBreath",
    title = "Thought It Was Shallow", line = "Most deaths by drowning." },
  { key = "fall", cat = "mishaps", art = "fall", stat = "fall", icon = "Spell_Magic_FeatherFall",
    title = "Parachute Optional", line = "Most deaths by falling." },
  { key = "fire", cat = "mishaps", art = "lava", stat = "fire", icon = "Spell_Fire_Volcano",
    title = "Lava Taste Tester", line = "Most deaths by fire and lava." },
  { key = "fatigue", cat = "mishaps", art = "fatigue", stat = "fatigue", icon = "Spell_Nature_Sleep",
    title = "Swam off the Map", line = "Most deaths by fatigue." },
  { key = "hogger", cat = "mishaps", art = "hyena", stat = "hogger", icon = "Ability_Hunter_Pet_Hyena",
    title = "Hogger's Chew Toy", line = "Most deaths to Hogger." },
  { key = "dungeondeaths", cat = "mishaps", art = "floor", stat = "dungeondeaths", icon = "INV_Misc_Bone_HumanSkull_01",
    title = "Floor Inspector", line = "Most deaths in dungeons." },
  { key = "careful", cat = "mishaps", art = "careful", stat = "deaths", lowest = true, minLevel = 50, skin = "shield", icon = "INV_Shield_04",
    title = "Not a Scratch", line = "Fewest deaths at level 50 or higher." },

  { key = "kills", cat = "fighting", art = "exterminator", stat = "kills", icon = "INV_Sword_27",
    title = "The Exterminator", line = "Most creatures killed." },
  { key = "critters", cat = "fighting", art = "critters", stat = "critters", icon = "Spell_Nature_Polymorph",
    title = "Terror of Small Things", line = "Most critters killed." },
  { key = "killingblows", cat = "fighting", art = "last-hit", stat = "killingblows", icon = "Ability_BackStab",
    title = "Always Gets the Last Hit", line = "Most killing blows." },
  { key = "hk", cat = "fighting", art = "honor", own = "hk", icon = "INV_BannerPVP_02",
    title = "Scourge of the Battlefield", line = "Most honorable kills." },
  { key = "duelswon", cat = "fighting", art = "duel-won", stat = "duelswon", icon = "Ability_DualWield",
    title = "Front Gate Champion", line = "Most duels won." },
  { key = "duelslost", cat = "fighting", art = "duel-lost", stat = "duelslost", icon = "Ability_Druid_Cower",
    title = "Friendly Punching Bag", line = "Most duels lost." },
  { key = "bgs", cat = "fighting", art = "queue", stat = "bgs", icon = "INV_BannerPVP_01",
    title = "Lives in the Queue", line = "Most battlegrounds played." },
  { key = "pvpdeaths", cat = "fighting", art = "free-honor", stat = "pvpdeaths", icon = "Spell_Shadow_DeathScream",
    title = "Free Honor", line = "Most deaths to other players." },

  { key = "quests", cat = "adventuring", art = "quests", stat = "quests", icon = "INV_Misc_Book_09",
    title = "Will Work for Experience", line = "Most quests completed." },
  { key = "abandoned", cat = "adventuring", art = "abandoned", stat = "abandoned", icon = "INV_Misc_Note_02",
    title = "Commitment Issues", line = "Most quests abandoned." },
  { key = "flights", cat = "adventuring", art = "flights", stat = "flights", icon = "Ability_Hunter_EagleEye",
    title = "Gryphon's Best Customer", line = "Most flight paths taken." },
  { key = "dungeons", cat = "adventuring", art = "daylight", stat = "dungeons", skin = "dungeon", icon = "INV_Misc_Key_13",
    title = "Never Sees Daylight", line = "Most dungeons entered." },
  { key = "hearth", cat = "adventuring", art = "hearth", stat = "hearth", icon = "INV_Misc_Rune_01",
    title = "Home in Time for Supper", line = "Most hearthstone uses." },
  { key = "mounts", cat = "adventuring", art = "mounts", stat = "mounts", icon = "Ability_Mount_RidingHorse",
    title = "Stable Hoarder", line = "Most mounts owned." },
  { key = "fish", cat = "adventuring", art = "fish", stat = "fish", icon = "Trade_Fishing",
    title = "Bobber Watcher", line = "Most fish caught." },
  { key = "points", cat = "adventuring", art = "points", own = "points", skin = "star", icon = "Spell_Holy_SurgeOfLight",
    title = "Collects Shiny Points", line = "Most achievement points." },

  { key = "goldowned", cat = "gold", art = "hoard", stat = "goldowned", skin = "coins", icon = "INV_Misc_Coin_01",
    title = "Sits on a Dragon's Hoard", line = "Most gold ever owned." },
  { key = "goldlooted", cat = "gold", art = "copper", stat = "goldlooted", icon = "INV_Misc_Bag_10",
    title = "Pockets Full of Copper", line = "Most gold looted." },
  { key = "auctions", cat = "gold", art = "auction", stat = "auctions", skin = "hammer", icon = "INV_Hammer_04",
    title = "Auction House Regular", line = "Most auctions posted." },
  { key = "need", cat = "gold", art = "need-roll", stat = "need", skin = "dice", icon = "INV_Misc_Dice_01",
    title = "Needs It for Off-Spec", line = "Most need rolls on loot." },
  { key = "travelgold", cat = "gold", art = "travel-gold", stat = "travelgold", icon = "INV_Misc_Map_01",
    title = "Flight Master's Pension", line = "Most gold spent on travel." },
  { key = "epics", cat = "gold", art = "epics", stat = "epics", skin = "gem", icon = "INV_Misc_Gem_Amethyst_02",
    title = "Dressed in Purple", line = "Most epic items acquired." },

  { key = "food", cat = "daily", art = "breakfast", stat = "food", icon = "INV_Misc_Food_15",
    title = "Second Breakfast", line = "Most food eaten." },
  { key = "drinks", cat = "daily", art = "drinks", stat = "drinks", skin = "tankard", icon = "INV_Drink_07",
    title = "Thirst of a Mage", line = "Most drinks consumed." },
  { key = "potions", cat = "daily", art = "red-potion", stat = "potions", icon = "INV_Potion_54",
    title = "Red Potion Enthusiast", line = "Most health potions used." },
  { key = "bandages", cat = "daily", art = "mummy", stat = "bandages", icon = "INV_Misc_Bandage_05",
    title = "Mummy in Training", line = "Most bandages used." },
  { key = "healthstones", cat = "daily", art = "healthstone", stat = "healthstones", icon = "INV_Stone_04",
    title = "Warlock's Best Friend", line = "Most healthstones used." },
  { key = "hugs", cat = "daily", art = "hugs", stat = "hugs", icon = "INV_ValentinesCandy",
    title = "Free Hugs", line = "Most hugs given." },
  { key = "summons", cat = "daily", art = "summon", stat = "summons", icon = "Spell_Shadow_Twilight",
    title = "Too Lazy to Walk", line = "Most summons accepted." },

  { key = "attendance", cat = "guild", art = "first-stone", own = "attendance", skin = "calendar", icon = "INV_Misc_PocketWatch_01",
    title = "First at the Stone", line = "Best raid attendance." },
  { key = "loot", cat = "guild", art = "bag-space", own = "loot", skin = "chest", icon = "INV_Box_01",
    title = "Bag Space Problem", line = "Most items won in raids." },
  { key = "crowns", cat = "guild", art = "favorite", own = "crowns", skin = "crowncoin", icon = "INV_Misc_Coin_02",
    title = "The Guild's Favorite", line = "Most Crowns earned." },
  { key = "contracts", cat = "guild", art = "friend-in-need", own = "contracts", skin = "handshake", icon = "INV_Misc_GroupNeedMore",
    title = "Friend in Need", line = "Most contracts completed for guildmates." },
  { key = "kudos", cat = "guild", art = "heart", own = "kudos", skin = "laurel", icon = "Spell_Holy_PrayerOfHealing",
    title = "Heart of the Guild", line = "Most kudos received." },
  { key = "bosses", cat = "guild", art = "boss-nightmare", own = "bosses", skin = "trophy", icon = "INV_Misc_Head_Dragon_01",
    title = "Boss's Worst Nightmare", line = "Most boss kills attended." },
}

-- The numbers on top of the page: the first four that can be shown are used.
-- text is the sentence on hover (%s = the guild's total).
Legends.HEADLINES = {
  { stat = "deaths", skin = "skull", icon = "INV_Misc_Bone_HumanSkull_01", label = "Deaths together", text = "Together we have died %s times." },
  { stat = "kills", skin = "swords", icon = "INV_Sword_27", label = "Creatures slain", text = "Together we have slain %s creatures." },
  { stat = "quests", skin = "scroll", icon = "INV_Misc_Book_09", label = "Quests completed", text = "Together we have completed %s quests." },
  { stat = "goldlooted", skin = "coins", icon = "INV_Misc_Coin_01", label = "Gold looted", text = "Together we have looted %s." },
  { own = "bosses", skin = "trophy", icon = "INV_Misc_Head_Dragon_01", label = "Boss kills attended", text = "Together we have stood at %s boss kills." },
  { own = "loot", skin = "chest", icon = "INV_Box_01", label = "Items won", text = "Together we have won %s items." },
  { own = "crowns", skin = "crowncoin", icon = "INV_Misc_Coin_02", label = "Crowns earned", text = "Together we have earned %s Crowns." },
  { own = "points", skin = "star", icon = "Spell_Holy_SurgeOfLight", label = "Achievement points", text = "Together we hold %s achievement points." },
}

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if ok then return a, b, c end
end

local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"
local function b36(n)
  local s = ""
  repeat
    local d = n % 36
    s = B36:sub(d + 1, d + 1) .. s
    n = (n - d) / 36
  until n == 0
  return s
end

-- Base 36 back to a number, or nil. (Not tonumber(s, 36): that stops at
-- 4,294,967,295 on Windows, and gold in copper goes past it.)
local function un36(s)
  local n = #s
  if n == 0 or n > 10 then return nil end
  if n <= 6 then return tonumber(s, 36) end -- (short ones are safe, and this is the quick way)
  local v = 0
  for i = 1, n do
    local c = s:byte(i)
    if c >= 48 and c <= 57 then v = v * 36 + (c - 48)
    elseif c >= 97 and c <= 122 then v = v * 36 + (c - 87)
    else return nil end
  end
  return v
end

-- A calendar month as one number (year * 12 + month - 1), and when it starts.
local function monthOf(t)
  local d = date("*t", t)
  return d.year * 12 + d.month - 1
end
local function monthStart(ym)
  return time({ year = math.floor(ym / 12), month = ym % 12 + 1, day = 1, hour = 0 })
end
Legends.MonthOf, Legends.MonthStart = monthOf, monthStart

local function wholeNumber(n)
  return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function validId(id)
  return wholeNumber(id) and id >= 1 and id <= Legends.MAX_ID and id == math.floor(id)
end

-- This guild's saved statistics: people[name] = { t, s, via, got, b = { [month] = packed },
-- d = packed dungeon counters, e = { [month] = packed dungeon counters } },
-- map[key] = statistic number, mapE[key] = true when it came from English names,
-- money[statistic number] = true for amounts of gold.
-- Made when first needed: held[title key] = { [holder] = since when (0 = not known) },
-- news = { { k = title key, to, from, tie, t }, ... } newest first,
-- ilvl[month] = { [name] = item level first seen that month }.
local function store()
  local g = HSQ.DB:Guild()
  if not g then return nil end
  local st = g.legends
  if type(st) ~= "table" then st = {}; g.legends = st end
  if type(st.people) ~= "table" then st.people = {} end
  if type(st.map) ~= "table" then st.map = {} end
  if type(st.mapE) ~= "table" then st.mapE = {} end
  if type(st.money) ~= "table" then st.money = {} end
  return st
end
Legends._store = store

local function isPrivate(name)
  return HSQ.Privacy:Asked(name, "stats")
end

local function changed()
  Legends.version = Legends.version + 1
  Legends.cache = nil
  if Legends.announce then Legends.announce() end
end

---------------------------------------------------------------------------
-- Reading the game's text for a statistic.
-- Returns the number (gold as copper) and true when it was an amount of gold.
-- "--" (none yet) is 0. nil when the value is hidden, missing or not a number
-- ("Stormwind (12)"): the caller keeps the text for display.
---------------------------------------------------------------------------
local function digits(s)
  local d = s:gsub("%D", "")
  return tonumber(d)
end

-- "1,234,567", "1.234.567", "1 234 567" (also with the no-break spaces some languages use)
local function grouped(s)
  local head, rest = s:match("^(%d%d?%d?)(.*)$")
  if not head or rest == "" then return nil end
  local out = head
  while rest ~= "" do
    local group, after = rest:match("^[,%. ']([%d][%d][%d])(.*)$")
    if not group then group, after = rest:match("^\194\160(%d%d%d)(.*)$") end
    if not group then group, after = rest:match("^\226\128\175(%d%d%d)(.*)$") end
    if not group then return nil end
    out, rest = out .. group, after
  end
  return tonumber(out)
end

function Legends.ParseValue(v)
  if v == nil or Util.IsSecret(v) then return nil end
  if type(v) == "number" then
    if not wholeNumber(v) or v < 0 then return nil end
    return math.floor(v + 0.5), false
  end
  if type(v) ~= "string" then return nil end
  local s = v:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = Util.Trim(s)
  if s == "" then return nil end
  if s == "--" or s == "-" or s == "\226\128\148" then return 0, false end
  -- gold written with coin pictures: 12 [gold] 34 [silver] 56 [copper]
  if s:find("|T", 1, true) then
    local total, coins, other = 0, 0, false
    for num, tex in s:gmatch("(%d[%d%.,%s]*)|T([^|]*)|t") do
      local n = digits(num)
      local low = tex:lower()
      if not n then other = true
      elseif low:find("gold", 1, true) then total, coins = total + n * 10000, coins + 1
      elseif low:find("silver", 1, true) then total, coins = total + n * 100, coins + 1
      elseif low:find("copper", 1, true) then total, coins = total + n, coins + 1
      else other = true end
    end
    if coins > 0 and not other then return total, true end
    s = Util.Trim((s:gsub("|T[^|]*|t", "")))
    if s == "" then return nil end
  end
  if s:match("^%d+$") then return tonumber(s), false end
  local n = grouped(s)
  if n then return n, false end
  -- one or two decimals: counts are whole, so round
  local whole, frac = s:match("^(%d+)[%.,](%d%d?)$")
  if whole then return math.floor(tonumber(whole .. "." .. frac) + 0.5), false end
  -- gold written with letters: 12g 34s 56c
  local rest, total, coins = s:lower(), 0, 0
  while rest ~= "" do
    local num, unit, after = rest:match("^%s*(%d[%d%.,]*)%s*([gsc])(.*)$")
    if not num or (after ~= "" and not after:match("^[%s%d]")) then return nil end
    local amount = digits(num)
    if not amount then return nil end
    total = total + amount * (unit == "g" and 10000 or (unit == "s" and 100 or 1))
    coins, rest = coins + 1, Util.Trim(after)
  end
  if coins > 0 then return total, true end
  return nil
end

---------------------------------------------------------------------------
-- A member's statistics as one short text: "id.value,id.value" with both
-- numbers in base 36, statistic numbers ascending (so the same numbers always
-- give the same text). This is what is sent and what is saved.
---------------------------------------------------------------------------
function Legends.Pack(stats)
  local ids = {}
  for id in pairs(stats) do ids[#ids + 1] = id end
  table.sort(ids)
  local out = {}
  for i, id in ipairs(ids) do out[i] = b36(id) .. "." .. b36(stats[id]) end
  return table.concat(out, ",")
end

-- The table for a packed text, and how many statistics it holds. nil when the
-- text is not exactly what Pack writes (it may come from another player).
function Legends.Unpack(s)
  if type(s) ~= "string" or #s > MAX_PACKED or s:find("[^0-9a-z%.,]") then return nil end
  local out, n = {}, 0
  if s == "" then return out, 0 end
  local pos = 1
  while pos <= #s do
    local stop = s:find(",", pos, true) or (#s + 1)
    local a, b = s:sub(pos, stop - 1):match("^(%w+)%.(%w+)$")
    local id, v = a and un36(a), b and un36(b)
    if not validId(id) or not wholeNumber(v) or v < 1 or v > Legends.MAX_VALUE or out[id] then return nil end
    n = n + 1
    if n > Legends.MAX_STATS then return nil end
    out[id] = v
    pos = stop + 1
  end
  if s:sub(-1) == "," then return nil end
  return out, n
end

-- Statistics as given to Store: a packed text, or a table { [number] = value }.
-- Returns the checked table, or nil when anything is off.
local function clean(s)
  if type(s) == "string" then return (Legends.Unpack(s)) end
  if type(s) ~= "table" then return nil end
  local out, n = {}, 0
  for id, v in pairs(s) do
    if not validId(id) or not wholeNumber(v) or v < 0 or v > Legends.MAX_VALUE then return nil end
    v = math.floor(v + 0.5)
    if v > 0 then
      n = n + 1
      if n > Legends.MAX_STATS then return nil end
      out[id] = v
    end
  end
  return out
end

---------------------------------------------------------------------------
-- Dungeon counters. The game keeps kills of only some bosses (Legends:PlaceOfStat
-- reads those), so every Hearthsquare also counts for itself, from the day it
-- was installed: per place (the Loot Atlas's name for it) bosses defeated and
-- days visited. The ledger shows the larger of the two counts. The counters
-- travel with the statistics as one text:
-- "place=bosses.days;place=bosses.days", numbers in base 36, places in name order.
---------------------------------------------------------------------------
-- A place's name as it is kept: no control characters, bars or the two marks
-- the packed text is built with, single spaces, not too long. nil when nothing is left.
local function placeName(name)
  if type(name) ~= "string" or Util.IsSecret(name) then return nil end
  name = Util.Trim((name:gsub("[%c|=;]", " "):gsub("%s+", " ")))
  if name == "" or #name > Legends.MAX_PLACE_NAME then return nil end
  return name
end
Legends.PlaceName = placeName

-- runs = { [place] = { b = bosses defeated, d = days visited } }. Numbers are
-- cut to their limits, and at most MAX_PLACES places are written.
function Legends.PackRuns(runs)
  local places = {}
  for name, r in pairs(type(runs) == "table" and runs or {}) do
    if type(r) == "table" and placeName(name) == name and wholeNumber(r.b) and r.b >= 1 then places[#places + 1] = name end
  end
  table.sort(places)
  local out, size = {}, 0
  for i = 1, math.min(#places, Legends.MAX_PLACES) do
    local r = runs[places[i]]
    local b = math.min(math.floor(r.b), Legends.MAX_RUN)
    local d = wholeNumber(r.d) and math.floor(r.d) or 1
    d = math.max(1, math.min(d, Legends.MAX_RUN_DAYS, b))
    local one = places[i] .. "=" .. b36(b) .. "." .. b36(d)
    -- (the whole text has a limit too: what does not fit is left out)
    if size + #one + 1 > MAX_RUNS_PACKED then break end
    out[#out + 1], size = one, size + #one + 1
  end
  return table.concat(out, ";")
end

-- The table for a packed text, and how many places it holds. nil when the text
-- is not what PackRuns writes (it may come from another player). A number above
-- its limit is cut to the limit: nobody's counter is trusted beyond it.
function Legends.UnpackRuns(s)
  if type(s) ~= "string" or #s > MAX_RUNS_PACKED or s:find("[%c|]") then return nil end
  local out, n = {}, 0
  if s == "" then return out, 0 end
  if s:sub(-1) == ";" then return nil end
  local pos = 1
  while pos <= #s do
    local stop = s:find(";", pos, true) or (#s + 1)
    local name, a, b = s:sub(pos, stop - 1):match("^([^=]+)=([0-9a-z]+)%.([0-9a-z]+)$")
    local bosses, days = a and un36(a), b and un36(b)
    if not name or placeName(name) ~= name or out[name] or not wholeNumber(bosses) or bosses < 1
      or not wholeNumber(days) or days < 1 then return nil end
    n = n + 1
    if n > Legends.MAX_PLACES then return nil end
    bosses = math.min(bosses, Legends.MAX_RUN)
    out[name] = { b = bosses, d = math.min(days, Legends.MAX_RUN_DAYS, bosses) }
    pos = stop + 1
  end
  return out, n
end

-- Dungeon counters as given to Store: a packed text, or my own table. Returns
-- the text as it is kept (always exactly what PackRuns writes), or nil when anything is off.
local function cleanRuns(v)
  if type(v) == "string" then
    local t = Legends.UnpackRuns(v)
    return t and Legends.PackRuns(t) or nil
  end
  if type(v) ~= "table" then return nil end
  local n = 0
  for name, r in pairs(v) do
    n = n + 1
    if n > Legends.MAX_PLACES or placeName(name) ~= name or type(r) ~= "table" or not wholeNumber(r.b) or r.b < 1
      or (r.d ~= nil and (not wholeNumber(r.d) or r.d < 0)) then return nil end
  end
  return Legends.PackRuns(v)
end

-- The unpacked tables are kept in memory only, and only while the text they
-- were made from is still the stored one. Stored texts were checked when they
-- came in, so they are read back the quick way.
local curCache, baseCache = {}, {}
local runCache, runBaseCache = {}, {}

local function decode(s)
  local t = {}
  if type(s) ~= "string" then return t end
  for a, b in s:gmatch("(%w+)%.(%w+)") do
    local id, v = un36(a), un36(b)
    if id and v then t[id] = v end
  end
  return t
end

local function current(name, p)
  local c = curCache[name]
  if c and c.src == p.s then return c.t end
  local t = decode(p.s)
  curCache[name] = { src = p.s, t = t }
  return t
end

local function baseline(name, p, ym)
  local src = type(p.b) == "table" and p.b[ym] or nil
  if type(src) ~= "string" then return nil end
  if src == p.s then return current(name, p) end
  local per = baseCache[name]
  if not per then per = {}; baseCache[name] = per end
  local c = per[ym]
  if c and c.src == src then return c.t end
  local t = decode(src)
  per[ym] = { src = src, t = t }
  return t
end

-- The same for dungeon counters: { [place] = { b, d } }.
local NO_RUNS = {}

local function decodeRuns(s)
  local t = {}
  for name, a, b in s:gmatch("([^=;]+)=(%w+)%.(%w+)") do
    local bosses, days = un36(a), un36(b)
    if bosses and days then t[name] = { b = bosses, d = days } end
  end
  return t
end

local function runsOf(name, p)
  local src = p.d
  if type(src) ~= "string" or src == "" then return NO_RUNS end
  local c = runCache[name]
  if c and c.src == src then return c.t end
  local t = decodeRuns(src)
  runCache[name] = { src = src, t = t }
  return t
end

local function runsBaseline(name, p, ym)
  local src = type(p.e) == "table" and p.e[ym] or nil
  if type(src) ~= "string" then return nil end
  if src == "" then return NO_RUNS end
  if src == p.d then return runsOf(name, p) end
  local per = runBaseCache[name]
  if not per then per = {}; runBaseCache[name] = per end
  local c = per[ym]
  if c and c.src == src then return c.t end
  local t = decodeRuns(src)
  per[ym] = { src = src, t = t }
  return t
end

---------------------------------------------------------------------------
-- The game's list of statistics (this character's), and their names
---------------------------------------------------------------------------
local names = {}

local function demo()
  local st = store()
  return st and type(st.demo) == "table" and st.demo or nil
end

-- The game's own (localized) name of a statistic, or nil.
function Legends:StatName(id)
  local d = demo()
  if d and type(d.names) == "table" and d.names[id] then return d.names[id] end
  local n = names[id]
  if type(n) == "string" then return n end
  -- (a name the game could not give is asked for again half a minute later, not on every redraw)
  if n and GetTime() - n < 30 then return nil end
  local _, name = call(_G.GetAchievementInfo, id)
  if type(name) == "string" and name ~= "" and not Util.IsSecret(name) then names[id] = name; return name end
  names[id] = GetTime()
  return nil
end

-- Read every statistic the game keeps for me. Returns { [number] = value } for
-- the ones that are numbers above zero, or nil when the game gave no list.
-- Also remembers the list itself (Legends.catalog) and the texts that were not
-- numbers (Legends.raw), for the boards page.
function Legends:ReadMine()
  local cats = call(_G.GetStatisticsCategoryList)
  if type(cats) ~= "table" then return nil end
  local order = {}
  for k, cat in pairs(cats) do
    if type(k) == "number" and type(cat) == "number" and not Util.IsSecret(cat) then order[#order + 1] = { k = k, cat = cat } end
  end
  table.sort(order, function(a, b) return a.k < b.k end)
  local stats, raw, money = {}, {}, {}
  local catalog = { cats = {}, byId = {}, list = {} }
  local seen = 0
  for _, o in ipairs(order) do
    local cat = o.cat
    local title, parent = call(_G.GetCategoryInfo, cat)
    local entry = { id = cat, stats = {},
      name = (type(title) == "string" and not Util.IsSecret(title)) and title or nil,
      parent = (type(parent) == "number" and not Util.IsSecret(parent)) and parent or nil }
    local n = call(_G.GetCategoryNumAchievements, cat)
    if type(n) ~= "number" or Util.IsSecret(n) then n = 0 end
    for i = 1, math.min(n, MAX_CATEGORY) do
      if seen >= MAX_READ then break end
      seen = seen + 1
      local quantity, skip, id = call(_G.GetStatistic, cat, i)
      if not Util.IsSecret(id) and validId(id) and not Util.IsSecret(skip) and not skip and not catalog.byId[id] then
        catalog.byId[id] = cat
        catalog.list[#catalog.list + 1] = id
        entry.stats[#entry.stats + 1] = id
        local value, gold = Legends.ParseValue(quantity)
        if value then
          if value > 0 and value <= Legends.MAX_VALUE then stats[id] = value end
          if gold then money[id] = true end
        elseif type(quantity) == "string" and not Util.IsSecret(quantity) and quantity ~= "" then
          raw[id] = quantity
        end
      end
    end
    if #entry.stats > 0 then catalog.cats[#catalog.cats + 1] = entry end
  end
  self.catalog, self.raw = catalog, raw
  local st = store()
  if st then for id in pairs(money) do st.money[id] = true end end
  self.cache = nil
  return stats
end

-- The game's text for one of my statistics when it was not a number.
function Legends:MyRaw(id) return self.raw and self.raw[id] or nil end

---------------------------------------------------------------------------
-- Boss kills the game itself keeps. Its Statistics window has a line for some
-- bosses, named with the place in brackets at the end ("Archmage Arugal kills
-- (Shadowfang Keep)"). Such a statistic counts for that place in the dungeon
-- ledger: the game has counted since the character was made, the Hall's own
-- counters only since Hearthsquare was installed. No number is fixed here:
-- whatever the game lists is read, by its name, on every client.
---------------------------------------------------------------------------
-- How the game names a place where the Loot Atlas names it differently
-- (both sides are Atlas.PlaceKey of the English names).
Legends.PLACE_ALIAS = {
  ["blackrock spire"] = "upper blackrock spire",
  ["temple of atal'hakkar"] = "sunken temple",
  ["stormwind stockade"] = "stockade",
}

local placeOf, placeIndex, placeDemo = {}, nil, nil

-- The Loot Atlas's name of the place a statistic counts boss kills for, or nil:
-- not such a statistic, a place the Atlas does not list, or a name the game
-- could not give just now (that one is asked for again).
function Legends:PlaceOfStat(id)
  local Atlas = HSQ.Atlas
  if not (Atlas and Atlas.Index and Atlas.Instance and Atlas.PlaceKey) or not validId(id) then return nil end
  local ok, idx = pcall(Atlas.Index, Atlas)
  if not ok or type(idx) ~= "table" then return nil end
  local d = demo()
  if idx ~= placeIndex or d ~= placeDemo then placeOf, placeIndex, placeDemo = {}, idx, d end
  local known = placeOf[id]
  if known ~= nil then return known or nil end
  local name = self:StatName(id)
  if not name then return nil end
  local place = false
  local text = name:match("%(([^()]+)%)%s*$")
  local key = text and Atlas.PlaceKey(text)
  if key then
    local inst = Atlas:Instance(text) or Atlas:Instance(Legends.PLACE_ALIAS[key] or "")
    if type(inst) == "table" and inst.name ~= Atlas.WORLD and placeName(inst.name) == inst.name then place = inst.name end
  end
  placeOf[id] = place
  return place or nil
end

-- A member's boss kills by the game's own count: { [place] = kills }, or nil
-- when there are none. to = their statistics at the end of the period, from =
-- at its start (nil = from nothing). A statistic missing from a start that is
-- full may only have been cut from it (MAX_STATS are kept), so it is left out
-- rather than counted whole for the period.
function Legends:GameKills(to, from)
  if type(to) ~= "table" then return nil end
  local full = from ~= nil and Util.Count(from) >= self.MAX_STATS
  local out
  for id, v in pairs(to) do
    local place = self:PlaceOfStat(id)
    if place then
      local was = from and from[id] or nil
      if not (full and was == nil) then
        local kills = v - (was or 0)
        if kills > 0 then
          out = out or {}
          out[place] = (out[place] or 0) + kills
        end
      end
    end
  end
  return out
end

---------------------------------------------------------------------------
-- Which statistic a key stands for
---------------------------------------------------------------------------
local function english()
  local loc = GetLocale and GetLocale() or "enUS"
  return type(loc) == "string" and loc:sub(1, 2) == "en"
end

-- Work the map out from the game's own names (English clients) and the fixed
-- numbers. Returns how many keys are known.
function Legends:Resolve()
  local st = store()
  if not st then return 0 end
  local catalog = self.catalog
  -- my own game's names decide, once it has given its list (and a name for everything on it)
  local eng = english() and catalog ~= nil and #catalog.list > 0
  local exact, ordered, unnamed = {}, {}, 0
  if eng then
    for _, id in ipairs(catalog.list) do
      local name = self:StatName(id)
      if name then
        local low = name:lower()
        if not exact[low] then exact[low] = id end
        ordered[#ordered + 1] = { id = id, name = low }
      else
        unnamed = unnamed + 1
      end
    end
  end
  -- fixed numbers and exact names first, for every key; then the patterns, which
  -- never take a statistic another key already has
  local found, taken = {}, {}
  local keys = Util.SortedKeys(self.STATS)
  for _, key in ipairs(keys) do
    local def = self.STATS[key]
    local id
    if def.id and (not catalog or catalog.byId[def.id]) then
      id = def.id
    elseif eng then
      for _, name in ipairs(def.names or {}) do
        id = exact[name:lower()]
        if id then break end
      end
    end
    if id then found[key], taken[id] = id, true end
  end
  if eng then
    for _, key in ipairs(keys) do
      if not found[key] then
        local id
        for _, pattern in ipairs(self.STATS[key].patterns or {}) do
          for _, o in ipairs(ordered) do
            if not taken[o.id] and o.name:find(pattern) then id = o.id; break end
          end
          if id then break end
        end
        if id then found[key], taken[id] = id, true end
      end
    end
  end
  local sure = eng and unnamed == 0
  local touched = false
  for _, key in ipairs(keys) do
    local id = found[key]
    if id then
      if st.map[key] ~= id or not st.mapE[key] then touched = true end
      st.map[key], st.mapE[key] = id, true
    elseif sure and st.map[key] then
      -- my own game says there is no such statistic: a learned number was wrong
      st.map[key], st.mapE[key] = nil, nil
      touched = true
    end
  end
  self.resolved = sure or nil
  if touched then changed() end
  return Util.Count(st.map)
end

-- Learn the map from a guildmate. fromEnglish: they matched it against English names.
function Legends:Learn(map, fromEnglish)
  local st = store()
  if not st or type(map) ~= "string" or #map > 1600 then return false end
  if self.resolved then return false end -- my own client's names are the better source
  local catalog = self.catalog
  local learned, count = false, 0
  for key, num in map:gmatch("([%a]+)=(%w+)") do
    count = count + 1
    if count > 80 then break end
    local def, id = self.STATS[key], un36(num)
    if def and not def.id and validId(id) and (not catalog or catalog.byId[id]) then
      if st.map[key] == nil or (fromEnglish and not st.mapE[key] and st.map[key] ~= id) then
        st.map[key] = id
        st.mapE[key] = fromEnglish and true or nil
        learned = true
      elseif fromEnglish and st.map[key] == id and not st.mapE[key] then
        st.mapE[key] = true
      end
    end
  end
  if learned then changed() end
  return learned
end

local function packMap(st)
  local out = {}
  for _, key in ipairs(Util.SortedKeys(st.map)) do
    if Legends.STATS[key] and validId(st.map[key]) then out[#out + 1] = key .. "=" .. b36(st.map[key]) end
  end
  return table.concat(out, ",")
end

-- The statistic number for a key (nil when nobody could tell yet).
function Legends:StatId(key)
  local st = store()
  local def = self.STATS[key]
  if not st or not def then return nil end
  local d = demo()
  if d and type(d.map) == "table" and d.map[key] then return d.map[key] end
  return st.map[key] or (not self.catalog and def.id) or nil
end

function Legends:IsMoney(id)
  local st = store()
  if st and st.money[id] then return true end
  for key, def in pairs(self.STATS) do
    if def.money and self:StatId(key) == id then return true end
  end
  return false
end

---------------------------------------------------------------------------
-- Storing
---------------------------------------------------------------------------
-- Store a member's statistics. d = { t = when the owner read them, s = packed
-- text or { [number] = value } }. via = who passed the copy on (nil when it
-- came from the owner). Returns true when something new was stored.
function Legends:Store(name, d, via)
  if type(name) ~= "string" or name == "" or #name > Util.NAME_MAX or type(d) ~= "table" then return false end
  local st = store()
  if not st then return false end
  local me = HSQ.Members.me
  if name ~= me then
    -- a member who asked to keep their statistics private: no copy is kept
    if isPrivate(name) then self:Forget(name); return false end
    -- only members are kept (and somebody who left is forgotten at once)
    if not HSQ.Members:Get(name) then return false end
  end
  if not wholeNumber(d.t) or d.t < 0 then return false end
  local stats = clean(d.s)
  if not stats then return false end
  -- dungeon counters come with the statistics (d.d); a copy without them (an
  -- older Hearthsquare) leaves the ones already held alone
  local runs
  if d.d ~= nil then
    runs = cleanRuns(d.d)
    if not runs then return false end
  end
  local now = Util.Now()
  local t = math.floor(d.t)
  if via then
    -- a passed-on copy is never dated in the future (it would beat every later copy)
    if t > now + self.FUTURE_SLACK then return false end
  elseif t > now then
    t = now -- the owner's clock runs ahead
  end
  local packed = Legends.Pack(stats)
  local old = st.people[name]
  if type(old) ~= "table" then old = nil end
  if old then
    if via then
      -- ... and never replaces the owner's own or a newer one
      if old.via == nil or t <= (old.t or 0) then return false end
    elseif old.via == nil then
      if t < (old.t or 0) then return false end
      if old.s == packed and (runs == nil or runs == (old.d or "")) then old.t, old.got = t, now; return false end
    end
  end
  local p = old or {}
  if type(p.b) ~= "table" then p.b = {} end
  -- the month's baseline: what was known when the month began. That is the
  -- copy held until now, or this one when it is the first (or older than the month).
  local ym = monthOf(now)
  if not p.b[ym] then
    if old and type(old.s) == "string" and t >= monthStart(ym) then p.b[ym] = old.s else p.b[ym] = packed end
  end
  for month in pairs(p.b) do
    if type(month) ~= "number" or month <= ym - self.MONTHS or month > ym then p.b[month] = nil end
  end
  if runs ~= nil then
    -- the same baseline for the dungeon counters ("" = none at all when the month began)
    if type(p.e) ~= "table" then p.e = {} end
    if not p.e[ym] then
      if old and t >= monthStart(ym) then p.e[ym] = type(old.d) == "string" and old.d or "" else p.e[ym] = runs end
    end
    for month in pairs(p.e) do
      if type(month) ~= "number" or month <= ym - self.MONTHS or month > ym then p.e[month] = nil end
    end
    p.d = runs ~= "" and runs or nil
    runBaseCache[name] = nil
  end
  p.t, p.s, p.via, p.got = t, packed, via, now
  st.people[name] = p
  baseCache[name] = nil
  changed()
  return true
end

-- Take a member out of the title news: what they took is no longer told, and
-- nobody is said to have taken a title from them.
local function forgetNews(st, name)
  if type(st.news) == "table" then
    for i = #st.news, 1, -1 do
      local n = st.news[i]
      if type(n) ~= "table" or n.to == name then table.remove(st.news, i)
      elseif n.from == name then n.from = nil end
    end
  end
  if type(st.held) == "table" then
    for _, h in pairs(st.held) do
      if type(h) == "table" then h[name] = nil end
    end
  end
end

function Legends:Forget(name)
  local st = store()
  curCache[name], baseCache[name] = nil, nil
  runCache[name], runBaseCache[name] = nil, nil
  if st then forgetNews(st, name) end
  if st and st.people[name] ~= nil then
    st.people[name] = nil
    changed()
    return true
  end
  return false
end
HSQ.Privacy:OnForget("stats", function(name)
  if name ~= HSQ.Members.me then Legends:Forget(name) end
end)
-- a member who keeps their gear private: the item levels noted for them go too
HSQ.Privacy:OnForget("gear", function(name)
  local st = store()
  if not st or name == HSQ.Members.me then return end
  for _, seen in pairs(type(st.ilvl) == "table" and st.ilvl or {}) do
    if type(seen) == "table" then seen[name] = nil end
  end
  Legends.gearCache = nil
end)

-- Forget everybody who is no longer in the guild, and baselines of months long
-- gone. Needs a real roster (with me in it). Returns how many members went.
function Legends:Prune(now)
  local st, M = store(), HSQ.Members
  if not st or HSQ.DB.newerSave or not (M.loaded and M.count > 0 and M.me and M.byName[M.me]) then return nil end
  now = now or Util.Now()
  local ym, gone = monthOf(now), 0
  for name, p in pairs(st.people) do
    if type(name) ~= "string" or type(p) ~= "table" or type(p.s) ~= "string" or not M.byName[name]
      or (name ~= M.me and isPrivate(name)) then
      st.people[name] = nil
      if type(name) == "string" then
        curCache[name], baseCache[name] = nil, nil
        runCache[name], runBaseCache[name] = nil, nil
      end
      gone = gone + 1
    else
      for _, months in ipairs({ p.b, p.e }) do
        for month in pairs(type(months) == "table" and months or {}) do
          if type(month) ~= "number" or month <= ym - self.MONTHS or month > ym then months[month] = nil end
        end
      end
    end
  end
  -- first-seen item levels: two months, members only
  if type(st.ilvl) == "table" then
    for month, seen in pairs(st.ilvl) do
      if type(month) ~= "number" or type(seen) ~= "table" or month <= ym - self.MONTHS or month > ym then
        st.ilvl[month] = nil
      else
        for name in pairs(seen) do
          if not M.byName[name] or (name ~= M.me and HSQ.Privacy:Asked(name, "gear")) then seen[name] = nil end
        end
      end
    end
  end
  -- title news: nothing about anybody who left
  if type(st.news) == "table" then
    for i = #st.news, 1, -1 do
      local n = st.news[i]
      if type(n) ~= "table" or type(n.to) ~= "string" or not M.byName[n.to] or i > self.NEWS_KEEP then table.remove(st.news, i)
      elseif n.from ~= nil and not M.byName[n.from] then n.from = nil end
    end
  end
  if gone > 0 then changed() end
  return gone
end

-- The demo guild's made-up statistics (development sandbox only):
-- demo = { names = { [number] = English name }, map = { key = number },
--          cats = { { name, stats = { numbers } } }, money = { [number] = true } }
function Legends:UseDemo(d)
  local st = store()
  if not st or type(d) ~= "table" then return false end
  st.demo = d
  for id in pairs(d.money or {}) do st.money[id] = true end
  changed()
  return true
end

---------------------------------------------------------------------------
-- My own statistics
---------------------------------------------------------------------------
-- What is kept and sent of everything I have: the statistics titles use first,
-- then the game's boss kills (the dungeon ledger reads them), then the others,
-- each in number order, up to the cap (so everybody shares the same ones).
function Legends:Pick(all)
  local out, n, used = {}, 0, {}
  for key in pairs(self.STATS) do
    local id = self:StatId(key)
    if id and all[id] and not used[id] and n < self.MAX_STATS then out[id], used[id], n = all[id], true, n + 1 end
  end
  local kills, rest = {}, {}
  for id in pairs(all) do
    if not used[id] then
      if self:PlaceOfStat(id) then kills[#kills + 1] = id else rest[#rest + 1] = id end
    end
  end
  table.sort(kills)
  table.sort(rest)
  for _, list in ipairs({ kills, rest }) do
    for _, id in ipairs(list) do
      if n >= self.MAX_STATS then break end
      out[id], n = all[id], n + 1
    end
  end
  return out, n
end

-- Did my numbers move enough to tell the guild again? (A first death by
-- drowning counts; death number 211 after 210 does not.)
function Legends.Meaningful(old, new)
  if type(old) ~= "table" then return next(new) ~= nil end
  for id, v in pairs(new) do
    local was = old[id] or 0
    local d = math.abs(v - was)
    if d >= 1 and d >= 0.05 * math.max(v, was) then return true end
  end
  for id in pairs(old) do if not new[id] then return true end end
  return false
end

-- Read my statistics now (at most once a minute unless forced) and keep them.
-- Returns true when they were read.
function Legends:Refresh(force)
  if not HSQ.DB:GuildKey() or demo() then return false end
  local now = GetTime()
  if not force and now - (self.lastRead or -math.huge) < self.READ_GAP then return false end
  self.lastRead = now
  -- (whatever the game hands back, a read must never stop the timer that asked for it)
  local ok, all = pcall(self.ReadMine, self)
  if not ok then HSQ:Debug("statistics could not be read:", all); all = nil end
  -- my dungeon counters are my own: they are kept and sent also when the game gives no statistics
  local runs = self:MyRuns()
  local hasRuns = next(runs) ~= nil
  if not all and not hasRuns then return false end
  local mine = {}
  if all then
    if not self.resolved then self:Resolve() end
    mine = self:Pick(all)
  end
  if next(mine) ~= nil or hasRuns then self:StoreMine(all and mine or nil) end
  if self.afterRead then self.afterRead(mine, all ~= nil) end
  return all ~= nil
end

---------------------------------------------------------------------------
-- My own dungeon counters (per character, counted from the day this version
-- was installed): legendRuns[place] = { b = bosses defeated, d = days visited,
-- last = the day of the latest visit }.
---------------------------------------------------------------------------
function Legends:MyRuns()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) ~= "table" then return {} end
  if type(char.legendRuns) ~= "table" then char.legendRuns = {} end
  return char.legendRuns
end

-- Keep my statistics and my dungeon counters as my own record. stats = what
-- was just read ({ [number] = value }), or nil to keep the statistics as they are.
function Legends:StoreMine(stats)
  local st, me = store(), HSQ.Members.me
  if not st or not me then return false end
  if not stats then
    local p = st.people[me]
    stats = (type(p) == "table" and type(p.s) == "string") and current(me, p) or {}
  end
  local runs = self:MyRuns()
  return self:Store(me, { t = Util.Now(), s = stats, d = next(runs) ~= nil and Legends.PackRuns(runs) or nil }, nil)
end

-- One more boss defeated in a place. Returns the place's record, or nil when it
-- is not counted (no name, or the list of places is full).
function Legends:CountBoss(place, now)
  place = placeName(place)
  if not place then return nil end
  local runs = self:MyRuns()
  local r = runs[place]
  if type(r) ~= "table" then
    if Util.Count(runs) >= self.MAX_PLACES then return nil end
    r = { b = 0, d = 0 }
    runs[place] = r
  end
  local day = math.floor((now or Util.Now()) / 86400)
  r.b = math.min((tonumber(r.b) or 0) + 1, self.MAX_RUN)
  if r.last ~= day then
    r.d = math.min((tonumber(r.d) or 0) + 1, self.MAX_RUN_DAYS)
    r.last = day
  end
  return r
end

-- Did my dungeon counters move enough to tell the guild again? A first boss in
-- a place does, and so does a new day there or three more bosses; boss number
-- 41 after 40 waits for the next occasion.
function Legends.RunsMeaningful(old, new)
  if type(new) ~= "table" then return false end
  if type(old) ~= "table" then return next(new) ~= nil end
  for place, r in pairs(new) do
    local was = old[place]
    if type(was) ~= "table" or (r.d or 0) ~= (was.d or 0) then return true end
    local gained = (r.b or 0) - (was.b or 0)
    if gained >= 3 and gained >= 0.05 * (r.b or 0) then return true end
  end
  return false
end

-- The game says a boss fight ended (ENCOUNTER_END). A fight won inside a
-- dungeon or raid counts once for the place the Loot Atlas says I am in.
-- Returns true when it was counted.
function Legends:OnEncounterEnd(encounterID, success)
  if Util.IsSecret(success) or not (success == 1 or success == true) then return false end
  local Atlas = HSQ.Atlas
  if not (Atlas and Atlas.Current) then return false end
  local ok, place = pcall(Atlas.Current, Atlas)
  if not ok or type(place) ~= "string" then return false end
  -- (the game may say the same fight ended twice)
  local now = GetTime()
  local id = (type(encounterID) == "number" and not Util.IsSecret(encounterID)) and encounterID or 0
  local last = self.lastBoss
  if last and last.id == id and last.place == place and now - last.t < 20 then return false end
  if not self:CountBoss(place) then return false end
  self.lastBoss = { id = id, place = place, t = now }
  self:StoreMine()
  if HSQ.Privacy:Allows("stats") and self.sendSoon and Legends.RunsMeaningful(self.sentRuns, self:MyRuns()) then self.sendSoon() end
  return true
end

-- My own number for a title statistic (nil when unknown).
function Legends:MyValue(key)
  local st, id = store(), self:StatId(key)
  local p = st and st.people[HSQ.Members.me]
  if not id or not p or type(p.s) ~= "string" then return nil end
  return current(HSQ.Members.me, p)[id]
end

---------------------------------------------------------------------------
-- Sharing
---------------------------------------------------------------------------
-- Send my statistics to the guild (nothing when I keep them private).
function Legends:Broadcast()
  if not HSQ.DB:GuildKey() or not HSQ.Privacy:Allows("stats") then return false end
  local st = store()
  local p = st and st.people[HSQ.Members.me]
  if type(p) ~= "table" or type(p.s) ~= "string" or (p.s == "" and not p.d) then return false end
  local data = { t = p.t, s = p.s, d = p.d }
  -- the key -> number map and the list of gold statistics go out once per session
  if not self.mapSent then
    local map = packMap(st)
    if map ~= "" then data.k = map; data.e = self.resolved and 1 or nil end
    local gold = {}
    local mine = current(HSQ.Members.me, p)
    for id in pairs(st.money) do if mine[id] and #gold < 40 then gold[#gold + 1] = b36(id) end end
    table.sort(gold)
    if #gold > 0 then data.m = table.concat(gold, ",") end
  end
  local ok = HSQ.Comm:Send("HB", data, "GUILD", nil, "BULK", "HB")
  if ok then
    self.mapSent = true
    self.lastSent = GetTime()
    self.sent = Util.DeepCopy(current(HSQ.Members.me, p))
    self.sentRuns = Util.DeepCopy(runsOf(HSQ.Members.me, p))
  end
  return ok and true or false
end

-- Members whose statistics I would like: online ones I have nothing (or only
-- an old copy) of first, then offline ones I have nothing of. Each name is
-- asked for at most once in half an hour.
function Legends:Wanted(limit)
  local st, M = store(), HSQ.Members
  local out, n = {}, 0
  if not st then return out, 0 end
  self.asked = self.asked or {}
  local now, wall = GetTime(), Util.Now()
  local function consider(wantOnline)
    for name, m in pairs(M.byName) do
      if n >= limit then return end
      if name ~= M.me and (m.online and true or false) == wantOnline and not out[name]
        and not (self.asked[name] and now - self.asked[name] < 1800) and not isPrivate(name) then
        local p = st.people[name]
        local have = type(p) == "table" and p.t or nil
        if not have or (wantOnline and wall - (p.got or 0) > self.STALE) then
          out[name], n = have or 0, n + 1
          self.asked[name] = now
        end
      end
    end
  end
  consider(true)
  consider(false)
  return out, n
end

-- Ask the guild for statistics I do not have. force = the Refresh button.
-- Returns true when a request went out; otherwise false and why:
-- "soon" (asked a moment ago), "none" (nobody left to ask about) or "off".
function Legends:Ask(force)
  -- Guild data on Light or Manual: an automatic ask waits until data may come (Core/DataFlow.lua)
  local DF = HSQ.DataFlow
  if not force and DF and not DF:Allowed("heavy") then DF:Defer("HG", function() Legends:Ask(false) end); return false, "later" end
  if not HSQ.DB:GuildKey() then return false, "off" end
  local now = GetTime()
  if now - (self.lastAsk or -math.huge) < (force and self.ASK_FORCED or self.ASK_GAP) then return false, "soon" end
  self.lastAsk = now
  self:Refresh(false)
  local wanted, n = self:Wanted(self.ASK_NAMES)
  if n == 0 then return false, "none" end
  if HSQ.Comm:Send("HG", { n = wanted }, "GUILD", nil, "NORMAL") then return true end
  return false, "off"
end

-- What I can pass on about a member, newer than what the asker has (nil if nothing).
function Legends:CopyFor(name, have)
  local st = store()
  local p = st and st.people[name]
  if type(p) ~= "table" or type(p.s) ~= "string" or (p.s == "" and not p.d) then return nil end
  if name == HSQ.Members.me then
    if not HSQ.Privacy:Allows("stats") then return nil end
  elseif isPrivate(name) or not HSQ.Members:Get(name) then
    return nil
  end
  if (p.t or 0) <= (tonumber(have) or 0) then return nil end
  return { n = name, t = p.t, s = p.s, d = p.d }
end

---------------------------------------------------------------------------
-- Boards. A board is named by a short text:
--   "s:<number>"           a game statistic
--   "o:<key>"              one of Hearthsquare's own records (Legends.OWN)
--   "z:<number>:<level>"   a game statistic where the smallest number wins,
--                          among sharing members of that level and up
-- period: "all", "month" (this calendar month) or "last" (the month before).
---------------------------------------------------------------------------
-- What was worked out is kept until the data it came from changes (and for two
-- minutes at most). records = true: the part that also depends on the guild's
-- own records, which is thrown away whenever those change; the game statistics
-- stay worked out.
function Legends:Cache(records)
  local stamp = self.version .. ":" .. tostring(HSQ.Members.version)
  local now = GetTime()
  if not self.cache or self.cacheStamp ~= stamp or now - (self.cacheAt or 0) > 120 then
    self.cache, self.cacheStamp, self.cacheAt = {}, stamp, now
  end
  if not records then return self.cache end
  local sub = self.cache.records
  if not sub or sub.version ~= Ledger.version then
    sub = { version = Ledger.version, t = {} }
    self.cache.records = sub
  end
  return sub.t
end

-- The start and end of a period, as times (nil = no limit).
local function span(period)
  if period == "month" then return monthStart(monthOf(Util.Now())), nil end
  if period == "last" then
    local ym = monthOf(Util.Now())
    return monthStart(ym - 1), monthStart(ym)
  end
  return nil, nil
end

-- Everybody whose statistics count: members of the guild who share them.
-- { { name, p, cur = their numbers, level } }, worked out once per change, so a
-- board is one quick pass over this list however many boards are built.
local function counted()
  local cache = Legends:Cache()
  local list = cache.counted
  if list then return list end
  list = {}
  local st, M = store(), HSQ.Members
  if st then
    local me = M.me
    local requests = HSQ.Privacy:Requests()
    local mineOff = not HSQ.Privacy:Allows("stats")
    for name, p in pairs(st.people) do
      local m = M.byName[name]
      if m and type(p) == "table" and type(p.s) == "string" then
        local private
        if name == me then private = mineOff
        else
          local set = requests[name]
          private = set ~= nil and set.stats == true
        end
        if not private then
          list[#list + 1] = { name = name, p = p, cur = current(name, p), level = tonumber(m.level) or 0 }
        end
      end
    end
  end
  cache.counted = list
  return list
end

local function statValues(id, period, zeros, minLevel)
  local v = { by = {}, total = 0, n = 0 }
  local list = counted()
  local ym = monthOf(Util.Now())
  local by, total, n = v.by, 0, 0
  for i = 1, #list do
    local e = list[i]
    if not minLevel or e.level >= minLevel then
      local val
      if period == "month" then
        local b = baseline(e.name, e.p, ym)
        if b then val = (e.cur[id] or 0) - (b[id] or 0) end
      elseif period == "last" then
        local b1, b0 = baseline(e.name, e.p, ym), baseline(e.name, e.p, ym - 1)
        if b1 and b0 then val = (b1[id] or 0) - (b0[id] or 0) end
      else
        val = e.cur[id] or (zeros and 0 or nil)
      end
      if val and (val > 0 or (zeros and val == 0)) then
        by[e.name], total, n = val, total + val, n + 1
      end
    end
  end
  v.total, v.n = total, n
  return v
end

local function fromRows(rows, v)
  local M = HSQ.Members
  for _, r in ipairs(rows or {}) do
    if M.byName[r.name] and r.value and r.value > 0 then
      local had = v.by[r.name]
      if not had then
        v.by[r.name] = r.value
        v.total, v.n = v.total + r.value, v.n + 1
      elseif r.value > had then -- listed twice (a member of two raid teams): the better number counts
        v.by[r.name] = r.value
        v.total = v.total + r.value - had
      end
    end
  end
  return v
end

local function ownValues(key, period)
  local def = Legends.OWN[key]
  local v = { by = {}, total = 0, n = 0, periodless = def and def.periodless or nil }
  if not def then return v end
  local M, me = HSQ.Members, HSQ.Members.me
  local since, till = span(period)
  if key == "bosses" or key == "loot" or key == "crowns" or key == "attendance" then
    local ok, rows = pcall(HSQ.Heroes.Board, HSQ.Heroes, key, since, till)
    if ok then fromRows(rows, v) end
  elseif key == "points" then
    for name, m in pairs(M.byName) do
      if type(m.points) == "number" and m.points > 0 and not isPrivate(name) then
        v.by[name] = m.points
        v.total, v.n = v.total + m.points, v.n + 1
      end
    end
  elseif key == "hk" then
    local id = Legends:StatId("hk")
    if id then return statValues(id, period) end
    v.periodless = true
    local g = HSQ.DB:Guild()
    for name, s in pairs(g and type(g.stats) == "table" and g.stats or {}) do
      local hk = type(s) == "table" and tonumber(s.hk) or nil
      if hk and hk > 0 and M.byName[name] and not isPrivate(name) then
        v.by[name] = hk
        v.total, v.n = v.total + hk, v.n + 1
      end
    end
  elseif key == "contracts" then
    local ok, all = pcall(HSQ.Contracts.All, HSQ.Contracts)
    for _, c in ipairs(ok and all or {}) do
      local t = c.doneAt or c.t or 0
      if (c.status == "done" or c.status == "paid") and type(c.helpers) == "table"
        and (not since or t >= since) and (not till or t < till) then
        for _, name in ipairs(c.helpers) do
          if M.byName[name] then
            if not v.by[name] then v.n = v.n + 1 end
            v.by[name] = (v.by[name] or 0) + 1
            v.total = v.total + 1
          end
        end
      end
    end
  elseif key == "prepared" then
    -- the same ranking as the War Room's Most prepared tab: the streak of ready raid nights now
    local P = HSQ.Prepared
    local ok, board = pcall(function() return P and P.Board and P:Board() or {} end)
    for _, s in ipairs(ok and board or {}) do
      if M.byName[s.name] or s.name == me then
        v.by[s.name] = s.current
        v.total, v.n = v.total + s.current, v.n + 1
      end
    end
  elseif key == "kudos" then
    local Pages = HSQ.Pages
    for name in pairs(M.byName) do
      local page
      if name == me then
        local ok, mine = pcall(Pages.Mine, Pages)
        page = ok and mine or nil
      elseif not HSQ.Privacy:Asked(name, "page") then
        page = Pages:CachedCopy(name)
      end
      local k = type(page) == "table" and tonumber(page.kudos) or nil
      if k and k > 0 then
        v.by[name] = k
        v.total, v.n = v.total + k, v.n + 1
      end
    end
  end
  return v
end

-- name -> number for a board, with the guild's total and how many are counted:
-- { by = {}, total, n, periodless }. Worked out once and kept until data changes.
function Legends:Values(ref, period)
  period = period or "all"
  local kind, rest = tostring(ref):match("^(%a):(.+)$")
  local cache = self:Cache(kind == "o")
  local key = tostring(ref) .. "|" .. period
  local v = cache[key]
  if v then return v end
  if kind == "s" and tonumber(rest) then
    v = statValues(tonumber(rest), period)
  elseif kind == "z" then
    local id, level = rest:match("^(%d+):(%d+)$")
    v = statValues(tonumber(id) or 0, period, true, tonumber(level))
    v.lowest = true
  elseif kind == "o" then
    v = ownValues(rest, period)
  else
    v = { by = {}, total = 0, n = 0 }
  end
  cache[key] = v
  return v
end

-- The ranking: { { name, value }, ... } best first (ties in name order), with
-- rows.total, rows.n and rows.periodless.
function Legends:Board(ref, period)
  period = period or "all"
  local cache = self:Cache(tostring(ref):sub(1, 2) == "o:")
  local key = "b|" .. tostring(ref) .. "|" .. period
  local rows = cache[key]
  if rows then return rows end
  local v = self:Values(ref, period)
  rows = {}
  for name, value in pairs(v.by) do rows[#rows + 1] = { name = name, value = value } end
  if v.lowest then
    table.sort(rows, function(a, b) if a.value ~= b.value then return a.value < b.value end return a.name < b.name end)
  else
    table.sort(rows, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.name < b.name end)
  end
  rows.total, rows.n, rows.periodless, rows.lowest = v.total, v.n, v.periodless, v.lowest
  cache[key] = rows
  return rows
end

-- A member's place on a board (ties share a place) and how many are on it.
function Legends:Place(ref, name, period)
  local v = self:Values(ref, period)
  local mine = v.by[name]
  if not mine then return nil, v.n end
  local ahead = 0
  for _, value in pairs(v.by) do
    if (v.lowest and value < mine) or (not v.lowest and value > mine) then ahead = ahead + 1 end
  end
  return ahead + 1, v.n
end

-- The board a title is decided on (nil while its statistic is unknown).
function Legends:TitleRef(def)
  if def.own then return "o:" .. def.own end
  local id = self:StatId(def.stat)
  if not id then return nil end
  if def.lowest then return "z:" .. id .. ":" .. (def.minLevel or 0) end
  return "s:" .. id
end

-- What a board is called, its picture, and how its numbers are written.
function Legends:Info(ref)
  local kind, rest = tostring(ref):match("^(%a):(.+)$")
  if kind == "o" then
    local def = self.OWN[rest]
    return { own = rest, label = def and def.label or rest, periodless = def and def.periodless, percent = def and def.percent }
  end
  local id = tonumber(kind == "z" and rest:match("^(%d+)") or rest)
  return { id = id, name = id and self:StatName(id) or nil, money = id and self:IsMoney(id) or false, lowest = kind == "z" }
end

-- "1,903"
function Legends.Num(n)
  local s = string.format("%.0f", tonumber(n) or 0)
  local sign = ""
  if s:sub(1, 1) == "-" then sign, s = "-", s:sub(2) end
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if out:sub(1, 1) == "," then out = out:sub(2) end
  return sign .. out
end

-- Gold, short: whole gold once there is plenty, smaller coins otherwise.
function Legends.Gold(copper)
  copper = math.floor(math.abs(tonumber(copper) or 0))
  local g, s, c = math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100
  if g >= 100 then return Legends.Num(g) .. "g" end
  if g > 0 then return string.format("%dg %ds", g, s) end
  return string.format("%ds %dc", s, c)
end

-- A board's number as text.
function Legends:Format(ref, value)
  local info = self:Info(ref)
  if info.money then return Legends.Gold(value) end
  if info.percent then return string.format("%d%%", value) end
  return Legends.Num(value)
end

---------------------------------------------------------------------------
-- Titles
---------------------------------------------------------------------------
-- Every title whose board can be built, in page order:
--   { def, ref, holders = { names }, value, runners = { { name, value } x3 }, n, total, mine, periodless }
-- holders is empty while nobody has a number. Ties share the title.
function Legends:Titles(period)
  period = period or "all"
  local cache = self:Cache(true)
  local key = "t|" .. period
  local out = cache[key]
  if out then return out end
  out = {}
  local me = HSQ.Members.me
  local order = {}
  for i, c in ipairs(self.CATEGORIES) do order[c.id] = i end
  for i, def in ipairs(self.TITLES) do
    local ref = self:TitleRef(def)
    if ref then
      local v = self:Values(ref, period)
      local low = def.lowest and true or false
      local best
      for _, value in pairs(v.by) do
        if best == nil or (low and value < best) or (not low and value > best) then best = value end
      end
      local holders, runners = {}, {}
      if best ~= nil then
        for name, value in pairs(v.by) do
          if value == best then
            holders[#holders + 1] = name
          else
            -- keep the three closest behind
            local at = #runners + 1
            for k = 1, #runners do
              local r = runners[k]
              if (low and (value < r.value or (value == r.value and name < r.name)))
                or (not low and (value > r.value or (value == r.value and name < r.name))) then at = k; break end
            end
            if at <= 3 then
              table.insert(runners, at, { name = name, value = value })
              runners[4] = nil
            end
          end
        end
        table.sort(holders)
      end
      local mine = false
      for _, name in ipairs(holders) do if name == me then mine = true end end
      out[#out + 1] = { def = def, ref = ref, holders = holders, value = best, runners = runners, n = v.n, total = v.total,
        mine = mine, periodless = v.periodless, order = (order[def.cat] or 99) * 1000 + i }
    end
  end
  table.sort(out, function(a, b) return a.order < b.order end)
  cache[key] = out
  -- the all-time titles were just worked out: has one changed hands?
  if period == "all" then self:NoteHolders(out) end
  return out
end

---------------------------------------------------------------------------
-- Title news: who held each title last time it was worked out (per guild, on
-- this computer), and the changes since.
---------------------------------------------------------------------------
local titleDef
local function titleByKey(key)
  if not titleDef then
    titleDef = {}
    for _, def in ipairs(Legends.TITLES) do titleDef[def.key] = def end
  end
  return titleDef[key]
end

-- Compare the titles as just worked out with the holders noted last time, and
-- record what changed: { k = title key, to, from, tie, t }. A title seen for
-- the first time is noted without news (nobody knows since when it is held).
-- At most one change per title is recorded in NEWS_GAP seconds: a later one
-- waits, so two members trading a tie back and forth are not news each time.
-- Returns how many changes were recorded.
function Legends:NoteHolders(titles, now)
  local st, M = store(), HSQ.Members
  -- (only with a real roster: before it arrives nobody counts, and nobody would hold anything)
  if not st or HSQ.DB.newerSave or not (M.loaded and (M.count or 0) > 0 and M.me and M.byName[M.me]) then return 0 end
  now = now or Util.Now()
  if type(st.held) ~= "table" then st.held = {} end
  if type(st.news) ~= "table" then st.news = {} end
  local latest = {}
  for _, n in ipairs(st.news) do
    if type(n) == "table" and n.k and not latest[n.k] then latest[n.k] = tonumber(n.t) or 0 end
  end
  local recorded = 0
  for _, t in ipairs(titles) do
    local key = t.def.key
    if #t.holders > 0 then
      local was = st.held[key]
      if type(was) ~= "table" then
        local h = {}
        for _, name in ipairs(t.holders) do h[name] = 0 end
        st.held[key] = h
      else
        local holds, to, kept = {}, nil, 0
        for _, name in ipairs(t.holders) do
          holds[name] = true
          if was[name] == nil then to = to or name else kept = kept + 1 end
        end
        local from
        for name in pairs(was) do
          if not holds[name] and (not from or name < from) then from = name end
        end
        -- too soon after the last change of this title: left as it is, and looked at again next time
        local tooSoon = to and latest[key] and now >= latest[key] and now - latest[key] < self.NEWS_GAP
        if not tooSoon and (to or from) then
          local h = {}
          for _, name in ipairs(t.holders) do h[name] = was[name] or now end
          st.held[key] = h
          if to then
            -- joining a holder who stays is sharing the title, not taking it; and
            -- nobody is named who left the guild or asked for privacy since
            if kept > 0 or (from and (not M.byName[from] or isPrivate(from))) then from = nil end
            table.insert(st.news, 1, { k = key, to = to, from = from, tie = kept > 0 and true or nil, t = now })
            latest[key] = now
            recorded = recorded + 1
          end
        end
      end
    end
  end
  for i = #st.news, self.NEWS_KEEP + 1, -1 do st.news[i] = nil end
  if recorded > 0 then HSQ:Fire("LEGENDS_NEWS") end
  return recorded
end

-- The latest title changes, newest first:
--   { key = title key, def = the title, to, from (nil when nobody lost it), tie, time }
-- Nothing is told about a member who left or keeps their statistics private.
function Legends:RecentChanges(limit)
  local out = {}
  local st, M = store(), HSQ.Members
  if not st or type(st.news) ~= "table" then return out end
  limit = limit or 10
  for _, n in ipairs(st.news) do
    if #out >= limit then break end
    local def = type(n) == "table" and titleByKey(n.k) or nil
    if def and type(n.to) == "string" and M.byName[n.to] and not isPrivate(n.to) then
      local from = n.from
      if type(from) ~= "string" or not M.byName[from] or isPrivate(from) then from = nil end
      out[#out + 1] = { key = n.k, def = def, to = n.to, from = from, tie = n.tie and true or false, time = tonumber(n.t) or 0 }
    end
  end
  return out
end

-- Since when a member has held a title (nil when that is not known).
function Legends:HeldSince(key, name)
  local st = store()
  local h = st and type(st.held) == "table" and st.held[key] or nil
  local t = type(h) == "table" and tonumber(h[name]) or nil
  if t and t > 0 and not isPrivate(name) then return t end
  return nil
end

-- The titles a member holds (all time).
function Legends:TitlesOf(name, period)
  local out = {}
  if not name or isPrivate(name) then return out end
  for _, t in ipairs(self:Titles(period)) do
    for _, holder in ipairs(t.holders) do
      if holder == name then out[#out + 1] = t; break end
    end
  end
  return out
end

-- The titles a member is closest to taking: { title, mine, gap, share } with the
-- smallest share of the leader's number missing first.
function Legends:Closest(name, limit, period)
  local out = {}
  if not name or isPrivate(name) then return out end
  period = period or "all"
  for _, t in ipairs(self:Titles(period)) do
    local v = self:Values(t.ref, period)
    local mine = v.by[name]
    if mine and t.value and mine ~= t.value then
      local gap = math.abs(t.value - mine)
      local share = gap / math.max(1, math.max(t.value, mine))
      out[#out + 1] = { title = t, mine = mine, gap = gap, share = share }
    end
  end
  table.sort(out, function(a, b)
    if a.share ~= b.share then return a.share < b.share end
    return a.title.order < b.title.order
  end)
  for i = #out, (limit or 8) + 1, -1 do out[i] = nil end
  return out
end

-- The numbers on top of the page: up to `count` of { def, ref, total, n }.
function Legends:Headlines(period, count)
  local out = {}
  for _, h in ipairs(self.HEADLINES) do
    if #out >= (count or 4) then break end
    local ref
    if h.own then ref = "o:" .. h.own
    else
      local id = self:StatId(h.stat)
      ref = id and ("s:" .. id) or nil
    end
    if ref then
      local v = self:Values(ref, period)
      if v.n > 0 then out[#out + 1] = { def = h, ref = ref, total = v.total, n = v.n } end
    end
  end
  return out
end

-- How many members share statistics, how many keep them private, and how many there are.
function Legends:Sharing()
  local M = HSQ.Members
  local sharing, private = #counted(), 0
  for name, set in pairs(HSQ.Privacy:Requests()) do
    if name ~= M.me and set.stats and M.byName[name] then private = private + 1 end
  end
  if not HSQ.Privacy:Allows("stats") then private = private + 1 end
  return sharing, private, M.count or 0
end

-- The names of the members whose statistics count, in name order.
function Legends:Sharers()
  local cache = self:Cache()
  if cache.sharers then return cache.sharers end
  local out = {}
  for _, e in ipairs(counted()) do out[#out + 1] = e.name end
  table.sort(out)
  cache.sharers = out
  return out
end

-- How many members have a number for each game statistic: { [number] = members }.
function Legends:Counts()
  local cache = self:Cache()
  if cache.counts then return cache.counts end
  local counts = {}
  for _, e in ipairs(counted()) do
    for id in pairs(e.cur) do counts[id] = (counts[id] or 0) + 1 end
  end
  cache.counts = counts
  return counts
end

-- Everything that can be picked on the boards page, in groups:
--   { { id, label or name, refs = { ... } }, ... }
-- titles' statistics, Hearthsquare's own records, the game's categories (its
-- own names), and statistics only guildmates' clients know.
function Legends:Groups()
  local cache = self:Cache()
  if cache.groups then return cache.groups end
  local groups, listed = {}, {}
  local titles = { id = "titles", label = "Title statistics", refs = {} }
  local seen = {}
  for _, def in ipairs(self.TITLES) do
    if def.stat and not def.lowest then
      local id = self:StatId(def.stat)
      if id and not seen[id] then seen[id] = true; titles.refs[#titles.refs + 1] = "s:" .. id end
    end
  end
  if #titles.refs > 0 then groups[#groups + 1] = titles end
  local own = { id = "own", label = "Hearthsquare records", refs = {} }
  for _, key in ipairs(self.OWN_ORDER) do own.refs[#own.refs + 1] = "o:" .. key end
  groups[#groups + 1] = own
  local d = demo()
  local cats = (d and type(d.cats) == "table" and d.cats) or (self.catalog and self.catalog.cats) or {}
  local catName = {}
  for _, c in ipairs(cats) do if c.id then catName[c.id] = c.name end end
  for i, c in ipairs(cats) do
    local name = c.name or "?"
    if c.parent and catName[c.parent] then name = catName[c.parent] .. " - " .. name end
    local g = { id = "c" .. tostring(c.id or i), name = name, refs = {} }
    for _, id in ipairs(c.stats or {}) do
      listed[id] = true
      g.refs[#g.refs + 1] = "s:" .. id
    end
    if #g.refs > 0 then groups[#groups + 1] = g end
  end
  -- statistics a guildmate shares that my own game does not list
  local ids = {}
  for id in pairs(self:Counts()) do
    if not listed[id] then ids[#ids + 1] = id end
  end
  if #ids > 0 then
    table.sort(ids)
    local g = { id = "other", label = "Other statistics", refs = {} }
    for _, id in ipairs(ids) do g.refs[#g.refs + 1] = "s:" .. id end
    groups[#groups + 1] = g
  end
  cache.groups = groups
  return groups
end

---------------------------------------------------------------------------
-- The dungeon ledger: members against dungeons and raids
---------------------------------------------------------------------------
-- A counted member's dungeon counters for a period: the counters at its end
-- and at its start (nil = from nothing). Nothing at all when the period is not known.
local function runsIn(e, period, ym)
  if period == "month" then
    local base = runsBaseline(e.name, e.p, ym)
    if not base then return nil end
    return runsOf(e.name, e.p), base
  elseif period == "last" then
    local b1, b0 = runsBaseline(e.name, e.p, ym), runsBaseline(e.name, e.p, ym - 1)
    if not (b1 and b0) then return nil end
    return b1, b0
  end
  return runsOf(e.name, e.p), nil
end

-- A counted member's boss kills by the game's own count for a period
-- ({ [place] = kills }), or nil: none, or the period is not known.
local function gameKillsIn(e, period, ym)
  if period == "month" then
    local base = baseline(e.name, e.p, ym)
    if not base then return nil end
    return Legends:GameKills(e.cur, base)
  elseif period == "last" then
    local b1, b0 = baseline(e.name, e.p, ym), baseline(e.name, e.p, ym - 1)
    if not (b1 and b0) then return nil end
    return Legends:GameKills(b1, b0)
  end
  return Legends:GameKills(e.cur, nil)
end

-- The ledger for a period:
--   places = { { name, inst = the Loot Atlas's place, members, bosses } } in the Atlas's order (by level)
--   rows = { { name, cells = { [column] = bosses defeated }, days = { [column] = days visited,
--              nil where only the game's count is known },
--              cleared = places with a boss defeated, bosses } } most places first
-- A cell is the larger of two counts: the Hall's own counters (since Hearthsquare
-- was installed) and the game's statistics for that place's bosses (since ever).
--   total = how many places there are, cleared = how many of them anybody has a boss in, bosses = all of them
-- Counters for a place the Loot Atlas does not know have no column and are left out.
function Legends:DungeonLedger(period)
  period = period or "all"
  local Atlas = HSQ.Atlas
  local index
  if Atlas and Atlas.Index then
    local ok, idx = pcall(Atlas.Index, Atlas)
    index = ok and type(idx) == "table" and idx or nil
  end
  local cache = self:Cache()
  local key = "dl|" .. period
  local out = cache[key]
  if out and out.index == index then return out end
  out = { index = index, places = {}, rows = {}, total = 0, cleared = 0, bosses = 0, boards = {} }
  cache[key] = out
  if not index then return out end
  local column = {}
  for _, inst in ipairs(index.list) do
    if inst.name ~= Atlas.WORLD then
      local i = #out.places + 1
      out.places[i] = { name = inst.name, inst = inst, members = 0, bosses = 0 }
      column[inst] = i
    end
  end
  out.total = #out.places
  local byPlace = {} -- a counter's place name -> its column (false = the Atlas has no such place)
  local function columnOf(place)
    local c = byPlace[place]
    if c == nil then
      local inst = Atlas:Instance(place)
      c = inst and column[inst] or false
      byPlace[place] = c
    end
    return c
  end
  local ym = monthOf(Util.Now())
  for _, e in ipairs(counted()) do
    -- the Hall's own counters, per column: bosses and days
    local mine, days
    local to, from = runsIn(e, period, ym)
    if to then
      for place, r in pairs(to) do
        local was = from and from[place] or nil
        local bosses = r.b - (was and was.b or 0)
        local c = bosses > 0 and columnOf(place)
        if c then
          mine, days = mine or {}, days or {}
          mine[c] = (mine[c] or 0) + bosses
          days[c] = (days[c] or 0) + math.max(1, r.d - (was and was.d or 0))
        end
      end
    end
    -- the game's own count of the same bosses, per column
    local theirs
    local game = gameKillsIn(e, period, ym)
    if game then
      for place, kills in pairs(game) do
        local c = columnOf(place)
        if c then
          theirs = theirs or {}
          theirs[c] = (theirs[c] or 0) + kills
        end
      end
    end
    -- Both count the same thing from different days on, so neither can be
    -- too high: a cell holds the larger one.
    if mine or theirs then
      local row = { name = e.name, cells = {}, days = days or {}, cleared = 0, bosses = 0 }
      for _, src in ipairs({ mine or NO_RUNS, theirs or NO_RUNS }) do
        for c, bosses in pairs(src) do
          local had = row.cells[c]
          if not had or bosses > had then
            local p = out.places[c]
            if not had then
              row.cleared = row.cleared + 1
              p.members = p.members + 1
            end
            local more = bosses - (had or 0)
            row.cells[c] = bosses
            row.bosses = row.bosses + more
            p.bosses = p.bosses + more
            out.bosses = out.bosses + more
          end
        end
      end
      out.rows[#out.rows + 1] = row
    end
  end
  table.sort(out.rows, function(a, b)
    if a.cleared ~= b.cleared then return a.cleared > b.cleared end
    if a.bosses ~= b.bosses then return a.bosses > b.bosses end
    return a.name < b.name
  end)
  for _, p in ipairs(out.places) do
    if p.members > 0 then out.cleared = out.cleared + 1 end
  end
  return out
end

-- One place's ranking: { { name, value = bosses defeated, days } } most bosses
-- first, with rows.n and rows.total. place = the Loot Atlas's name for it.
function Legends:DungeonBoard(place, period)
  local ledger = self:DungeonLedger(period)
  local c
  for i, p in ipairs(ledger.places) do
    if p.name == place then c = i; break end
  end
  if not c then return { n = 0, total = 0 } end
  local rows = ledger.boards[c]
  if rows then return rows end
  rows = {}
  for _, row in ipairs(ledger.rows) do
    local bosses = row.cells[c]
    -- (days = nil when only the game's count is known for this member here)
    if bosses then rows[#rows + 1] = { name = row.name, value = bosses, days = row.days[c] } end
  end
  table.sort(rows, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.name < b.name end)
  rows.n, rows.total = #rows, ledger.places[c].bosses
  ledger.boards[c] = rows
  return rows
end

---------------------------------------------------------------------------
-- The gear board: item level, enchantments and the change in a month, from
-- the gear members share (Guild/Gear.lua; privacy category "gear")
---------------------------------------------------------------------------
-- Note the item level a member is seen with. The first one in a month is kept
-- (two months of them), so the board can say how much it rose since.
function Legends:NoteGear(name, ilvl, now)
  local st, M = store(), HSQ.Members
  if not st or type(name) ~= "string" or not wholeNumber(ilvl) or ilvl <= 0 or ilvl > 1e5 then return false end
  if name ~= M.me and (not M.byName[name] or HSQ.Privacy:Asked(name, "gear")) then return false end
  local ym = monthOf(now or Util.Now())
  if type(st.ilvl) ~= "table" then st.ilvl = {} end
  local month = st.ilvl[ym]
  if type(month) ~= "table" then
    month = {}
    st.ilvl[ym] = month
    for m in pairs(st.ilvl) do
      if type(m) ~= "number" or m <= ym - self.MONTHS or m > ym then st.ilvl[m] = nil end
    end
  end
  if month[name] ~= nil then return false end
  if Util.Count(month) >= 600 then return false end
  month[name] = math.floor(ilvl + 0.5)
  return true
end

-- Members ranked by item level:
--   { { name, ilvl, done, total (enchantments: done of the slots that take one),
--       change (item levels gained in the period, nil when not known), t } }
-- with rows.n, rows.best, rows.sum, rows.enchanted (members with every slot
-- enchanted) and rows.private (members who keep their gear private: they are
-- counted, never listed). period "last" gives last month's change; anything
-- else this month's.
function Legends:GearBoard(period)
  period = period or "all"
  local M, Gear, Privacy = HSQ.Members, HSQ.Gear, HSQ.Privacy
  local now = GetTime()
  local c = self.gearCache
  if not c or c.members ~= M.version or now - c.at > 120 then
    c = { members = M.version, at = now }
    self.gearCache = c
  end
  local key = period == "last" and "last" or "month"
  if c[key] then return c[key] end
  local rows = { n = 0, best = 0, sum = 0, enchanted = 0, private = 0 }
  c[key] = rows
  local g, st = HSQ.DB:Guild(), store()
  if not g or not st or not Gear then return rows end
  local me = M.me
  local ym = monthOf(Util.Now())
  local function add(name, gear)
    local ilvl = type(gear) == "table" and tonumber(gear.ilvl) or nil
    if not ilvl or ilvl ~= ilvl or ilvl <= 0 or ilvl > 1e5 then return end
    ilvl = math.floor(ilvl + 0.5)
    self:NoteGear(name, ilvl)
    local months = type(st.ilvl) == "table" and st.ilvl or {}
    local first = type(months[ym]) == "table" and tonumber(months[ym][name]) or nil
    local before = type(months[ym - 1]) == "table" and tonumber(months[ym - 1][name]) or nil
    local change
    if key == "last" then
      if first and before then change = first - before end
    elseif first then
      change = ilvl - first
    end
    local done, total = 0, 0
    local ok, e = pcall(Gear.EnchantSummary, gear)
    if ok and type(e) == "table" then done, total = tonumber(e.done) or 0, tonumber(e.total) or 0 end
    rows[#rows + 1] = { name = name, ilvl = ilvl, done = done, total = total, change = change,
      t = tonumber(gear.t) or tonumber(gear.got) or nil }
    rows.sum = rows.sum + ilvl
    if ilvl > rows.best then rows.best = ilvl end
    if total > 0 and done >= total then rows.enchanted = rows.enchanted + 1 end
  end
  if me and M.byName[me] and Privacy:Allows("gear") then
    local ok, mine = pcall(Gear.Mine, Gear)
    if ok then add(me, mine) end
  end
  for name, gear in pairs(type(g.gear) == "table" and g.gear or {}) do
    if name ~= me and M.byName[name] and not Privacy:Asked(name, "gear") then add(name, gear) end
  end
  table.sort(rows, function(a, b) if a.ilvl ~= b.ilvl then return a.ilvl > b.ilvl end return a.name < b.name end)
  rows.n = #rows
  for name, set in pairs(Privacy:Requests()) do
    if name ~= me and set.gear and M.byName[name] then rows.private = rows.private + 1 end
  end
  if me and M.byName[me] and not Privacy:Allows("gear") then rows.private = rows.private + 1 end
  return rows
end

-- Ask a few online members for their gear: the ones I hold nothing of first,
-- then the oldest copies (a day and older). A round at most every GEAR_ASK_GAP
-- seconds, and nobody twice in an hour. Returns how many were asked.
function Legends:AskGear(force)
  -- Guild data on Light or Manual: an automatic ask waits until data may come (Core/DataFlow.lua)
  local DF = HSQ.DataFlow
  if not force and DF and not DF:Allowed("heavy") then DF:Defer("HG.gear", function() Legends:AskGear(false) end); return 0 end
  local M, Gear = HSQ.Members, HSQ.Gear
  if not (Gear and Gear.Request) or not HSQ.DB:GuildKey() or demo() then return 0 end
  local now = GetTime()
  if not force and now - (self.lastGearAsk or -math.huge) < self.GEAR_ASK_GAP then return 0 end
  self.lastGearAsk = now
  local asked = self.gearAsked
  if not asked or Util.Count(asked) > 500 then asked = {}; self.gearAsked = asked end
  local g = HSQ.DB:Guild()
  local have = g and type(g.gear) == "table" and g.gear or {}
  local wall = Util.Now()
  local picked = {}
  for name, m in pairs(M.byName) do
    if m.online and not m.mobile and name ~= M.me and not HSQ.Privacy:Asked(name, "gear")
      and not (asked[name] and now - asked[name] < 3600) then
      local got = type(have[name]) == "table" and (tonumber(have[name].got) or 0) or nil
      if not got or wall - got > 86400 then picked[#picked + 1] = { name = name, got = got or 0 } end
    end
  end
  table.sort(picked, function(a, b) if a.got ~= b.got then return a.got < b.got end return a.name < b.name end)
  local n = 0
  for i = 1, math.min(#picked, self.GEAR_ASK) do
    asked[picked[i].name] = now
    if pcall(Gear.Request, Gear, picked[i].name) then n = n + 1 end
  end
  return n
end

---------------------------------------------------------------------------
-- PvP: honorable kills, highest rank, duels and battlegrounds in one table
---------------------------------------------------------------------------
-- The game's number for a PvP rank is 5 for the first rank (1 to 4 are the
-- dishonorable ones). Returns the rank as players say it, 0 for none.
function Legends.RankNumber(raw)
  raw = tonumber(raw)
  if not raw or raw ~= raw or raw < 5 then return 0 end
  return math.min(14, math.floor(raw) - 4)
end

-- { { name, hk, won, lost, bgs (nil = no number), rank (1 to 14, 0 = none) } }
-- most honorable kills first, with the guild's totals (rows.hk, rows.won,
-- rows.lost, rows.bgs), the highest rank (rows.best, rows.bestName), rows.n,
-- rows.periodless (honorable kills are not kept by month here) and
-- rows.unknown = { won, lost, bgs = true } for statistics nobody could name yet.
-- Ranks are always the highest ever reached.
function Legends:PvP(period)
  period = period or "all"
  local cache = self:Cache(true)
  local key = "pvp|" .. period
  local rows = cache[key]
  if rows then return rows end
  rows = { hk = 0, won = 0, lost = 0, bgs = 0, best = 0, n = 0, unknown = {} }
  local M, by = HSQ.Members, {}
  local function row(name)
    local r = by[name]
    if not r then
      r = { name = name, rank = 0 }
      by[name] = r
      rows[#rows + 1] = r
    end
    return r
  end
  local function take(field, ref)
    if not ref then rows.unknown[field] = true; return end
    local v = self:Values(ref, period)
    if field == "hk" then rows.periodless = v.periodless end
    for name, value in pairs(v.by) do
      row(name)[field] = value
      rows[field] = rows[field] + value
    end
  end
  take("hk", "o:hk")
  for _, pair in ipairs({ { "won", "duelswon" }, { "lost", "duelslost" }, { "bgs", "bgs" } }) do
    local id = self:StatId(pair[2])
    take(pair[1], id and ("s:" .. id) or nil)
  end
  local g = HSQ.DB:Guild()
  for name, s in pairs(g and type(g.stats) == "table" and g.stats or {}) do
    local rank = type(s) == "table" and Legends.RankNumber(s.pvpRank) or 0
    if rank > 0 and M.byName[name] and not isPrivate(name) then
      row(name).rank = rank
      if rank > rows.best or (rank == rows.best and name < (rows.bestName or name)) then rows.best, rows.bestName = rank, name end
    end
  end
  table.sort(rows, function(a, b)
    if (a.hk or 0) ~= (b.hk or 0) then return (a.hk or 0) > (b.hk or 0) end
    if a.rank ~= b.rank then return a.rank > b.rank end
    if (a.won or 0) ~= (b.won or 0) then return (a.won or 0) > (b.won or 0) end
    return a.name < b.name
  end)
  rows.n = #rows
  cache[key] = rows
  return rows
end

---------------------------------------------------------------------------
-- Head to head: two members' numbers side by side
---------------------------------------------------------------------------
-- The boards compared: the page's headline numbers first, then every title's
-- statistic (each board once; "lowest wins" titles use a board already listed).
function Legends:VersusRefs()
  local cache = self:Cache()
  if cache.versusRefs then return cache.versusRefs end
  local refs, seen = {}, {}
  local function add(ref, def)
    if ref and not seen[ref] then
      seen[ref] = true
      refs[#refs + 1] = { ref = ref, def = def }
    end
  end
  for _, h in ipairs(self.HEADLINES) do
    local id = h.stat and self:StatId(h.stat)
    add(h.own and ("o:" .. h.own) or (id and ("s:" .. id)) or nil, h)
  end
  for _, def in ipairs(self.TITLES) do
    if not def.lowest then add(self:TitleRef(def), def) end
  end
  cache.versusRefs = refs
  return refs
end

-- { { ref, def, a, b (the two numbers, nil = none), better = "a" | "b" | nil (a tie) } }
-- for every board where at least one of the two has a number, with rows.a and
-- rows.b = how many each is ahead in. A member who keeps their statistics
-- private has no numbers.
function Legends:Versus(a, b, period)
  period = period or "all"
  local rows = { a = 0, b = 0 }
  if not a then return rows end
  -- (b = nil: nobody to compare with yet; a's numbers are listed alone, none marked)
  local hideA, hideB = isPrivate(a), b == nil or isPrivate(b)
  for _, r in ipairs(self:VersusRefs()) do
    local by = self:Values(r.ref, period).by
    local va, vb = not hideA and by[a] or nil, not hideB and by[b] or nil
    if va or vb then
      local better
      if b == nil then better = nil
      elseif (va or 0) > (vb or 0) then better = "a" elseif (vb or 0) > (va or 0) then better = "b" end
      if better then rows[better] = rows[better] + 1 end
      rows[#rows + 1] = { ref = r.ref, def = r.def, a = va, b = vb, better = better }
    end
  end
  return rows
end

---------------------------------------------------------------------------
-- Start-up: reading, sending, answering
---------------------------------------------------------------------------
function Legends:OnEnable()
  local Comm = HSQ.Comm
  local me = HSQ.Members.me

  -- pages hear about changes at most once a second, however many copies arrive
  local fire = Util.Throttle(function() HSQ:Fire("LEGENDS_UPDATED") end, 1)
  self.announce = fire
  HSQ:On("PRIVACY_CHANGED", function() Legends.version = Legends.version + 1; Legends.cache = nil; Legends.gearCache = nil end)
  HSQ:On("STATS_UPDATED", function() Legends.cache = nil end)
  -- somebody's gear arrived (or mine changed): the gear board is worked out
  -- again, and the item level they are first seen with this month is noted
  HSQ:On("GEAR_UPDATED", function(name)
    Legends.gearCache = nil
    local Gear = HSQ.Gear
    if type(name) == "string" and Gear and Gear.Get then
      local ok, gear = pcall(Gear.Get, Gear, name)
      local ilvl = ok and type(gear) == "table" and tonumber(gear.ilvl) or nil
      if ilvl and (name ~= me or HSQ.Privacy:Allows("gear")) then Legends:NoteGear(name, ilvl) end
    end
    fire()
  end)

  -- my own: read a little after login, after a boss dies and on a slow timer;
  -- send at login and when the numbers moved enough
  local send = Util.Throttle(function() Legends:Broadcast() end, Legends.MIN_GAP)
  self.sendSoon = send
  self.afterRead = function(mine, read)
    if not HSQ.Privacy:Allows("stats") then return end
    -- (read = false: the game gave no statistics this time, so only the dungeon counters can have moved)
    if (read ~= false and (not Legends.sent or Legends.Meaningful(Legends.sent, mine)))
      or Legends.RunsMeaningful(Legends.sentRuns, Legends:MyRuns()) then send() end
  end
  local reads = 0
  local function firstRead()
    reads = reads + 1
    -- (the guild's name, or the game's list, may not be there yet right after login)
    if not Legends:Refresh(true) and reads < 5 then C_Timer.After(30, firstRead) end
  end
  C_Timer.After(Util.Jitter(40, 70), firstRead)
  HSQ:Ticker(Legends.READ_EVERY, function() Legends:Refresh(false) end)
  HSQ:OnWoW("ENCOUNTER_END", function(encounterID, _, _, _, success)
    if Util.IsSecret(success) or not (success == 1 or success == true) then return end
    Legends:OnEncounterEnd(encounterID, success)
    C_Timer.After(10, function() Legends:Refresh(false) end)
  end)
  -- The player just confirmed what they share, or switched statistics back on:
  -- send them. A moment later, not at once: the guild must first hear that the
  -- old privacy request is withdrawn, or it would refuse the numbers.
  local sharingOn = false
  local function nowShared()
    if sharingOn then return end
    sharingOn = true
    C_Timer.After(20, function()
      sharingOn = false
      if not HSQ.Privacy:Allows("stats") then return end
      Legends.sent = nil
      if not Legends:Refresh(true) then send() end -- (reading them sends them, when they could be read)
    end)
  end
  HSQ:On("PRIVACY_CONFIRMED", nowShared)
  HSQ:On("SETTING_CHANGED", function(key)
    if key == "share.gear" or key == "*" then Legends.gearCache = nil; fire() end
    if key ~= "share.stats" then return end
    Legends.version = Legends.version + 1
    Legends.cache = nil
    if HSQ.Privacy:Allows("stats") then nowShared() end
    fire()
  end)

  -- members who left are forgotten: once after login, and whenever somebody leaves
  local tries = 0
  local function tidy()
    tries = tries + 1
    if Legends:Prune() == nil and tries < 10 then C_Timer.After(30, tidy) end
  end
  C_Timer.After(45, tidy)
  -- Title news does not wait for the Hall to be opened: the titles are worked
  -- out once, a while after login and out of combat (opening the Hall, or a
  -- member's page, works them out again whenever the numbers changed).
  local newsTries = 0
  local function news()
    newsTries = newsTries + 1
    local M = HSQ.Members
    local busy = type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown()
    if (busy or not (M.loaded and M.me and M.byName[M.me])) and newsTries < 10 then C_Timer.After(60, news); return end
    if HSQ.DB:GuildKey() then pcall(Legends.Titles, Legends, "all") end
  end
  C_Timer.After(Util.Jitter(120, 180), news)
  HSQ:On("ROSTER_UPDATED", function(_, diff)
    if type(diff) == "table" and type(diff.left) == "table" and #diff.left > 0 then
      for _, name in ipairs(diff.left) do Legends:Forget(name) end
    end
  end)

  -- Statistics travel on the guild channel between members (the game says which
  -- channel a message came on): a whisper carrying them is not from the guild.
  local function fromGuild(sender, channel)
    return channel == "GUILD" and HSQ.Members:Has(sender)
  end

  local pendingReply = {}             -- [name] = true while I wait my turn to pass on a copy
  local heard, heardCount = {}, 0     -- [name] = when somebody said they are sending that copy
  local settling = {}                 -- [name] = my claim's number, until the copy goes into the queue
  local myClaim = {}                  -- [name] = { key, nonce }: my copy may still be waiting to leave
  local ownLimit = Util.Limiter(60, 4)   -- broadcasts taken from one member per minute
  local askLimit = Util.Limiter(60, 2)   -- requests looked at, per asker per minute
  local relayLimit = Util.Limiter(60, 60) -- passed-on copies taken from one member per minute
  local SETTLE = 0.6                  -- seconds between my claim and the copy itself

  local function noteHeard(name)
    if not heard[name] then
      if heardCount > 500 then heard, heardCount = {}, 0 end
      heardCount = heardCount + 1
    end
    heard[name] = GetTime()
    pendingReply[name] = nil
  end

  -- a member's own numbers
  Comm:Register("HB", function(d, sender, channel)
    if type(d) ~= "table" or not fromGuild(sender, channel) or not ownLimit(sender) then return end
    -- the owner has spoken: nobody needs my copy of them any more
    noteHeard(sender)
    settling[sender] = nil
    local c = myClaim[sender]
    if c and Comm:Waiting(c.key) and Comm:Cancel(c.key) then
      myClaim[sender] = nil
      Legends.stats.cancelled = Legends.stats.cancelled + 1
    end
    if isPrivate(sender) then Legends:Forget(sender); return end
    if type(d.m) == "string" and #d.m <= 320 and not d.m:find("[^0-9a-z,]") then
      local st, n = store(), 0
      for num in d.m:gmatch("[^,]+") do
        local id = un36(num)
        n = n + 1
        if st and n <= 40 and validId(id) then st.money[id] = true end
      end
    end
    Legends:Learn(d.k, d.e == 1)
    Legends:Store(sender, d, nil)
  end)

  local function sendCopy(name, have, r)
    local copy = Legends:CopyFor(name, have)
    if not copy then return end
    local key = "HR:" .. name
    if Comm:Send("HR", copy, "GUILD", nil, "BULK", key) then
      myClaim[name] = { key = key, nonce = r }
      Legends.stats.relayed = Legends.stats.relayed + 1
    end
  end

  -- Someone asks for copies. A member who is named answers with their own
  -- numbers; for everybody else, whoever holds a copy waits a random moment,
  -- says so in ONE packet ("HC") and sends the copy a moment later, while the
  -- other holders stay quiet.
  local function consider(name, have)
    local now = GetTime()
    if name == me then
      if not HSQ.Privacy:Allows("stats") then return end
      -- mine went to the whole guild less than a minute ago: that was the answer
      if Legends.lastSent and now - Legends.lastSent < 60 then return end
      if pendingReply[name] then return end
      pendingReply[name] = true
      C_Timer.After(0.2, function()
        pendingReply[name] = nil
        Legends:Refresh(false)
        Legends:Broadcast()
      end)
      return
    end
    if pendingReply[name] or settling[name] or (heard[name] and now - heard[name] < 30) then return end
    if not Legends:CopyFor(name, have) then return end
    pendingReply[name] = true
    -- somebody who is online may answer for themselves: give them the time
    local m = HSQ.Members:Get(name)
    local wait = Util.ReplyWait(m and m.online and 2.5 or 0.3, HSQ.Members.online)
    C_Timer.After(wait, function()
      if not pendingReply[name] then return end -- someone else is sending it
      pendingReply[name] = nil
      local r = math.random(1, 1073741824)
      Comm:Send("HC", { n = name, r = r }, "GUILD", nil, "NORMAL")
      settling[name] = r
      C_Timer.After(SETTLE, function()
        if settling[name] ~= r then return end -- lost to a claim made at the same moment
        settling[name] = nil
        sendCopy(name, have, r)
      end)
    end)
  end

  Comm:Register("HG", function(d, sender, channel)
    if type(d) ~= "table" or type(d.n) ~= "table" or not fromGuild(sender, channel) or not askLimit(sender) then return end
    local count = 0
    for name, have in pairs(d.n) do
      count = count + 1
      if count > Legends.ASK_NAMES + 10 then break end
      if type(name) == "string" and #name <= Util.NAME_MAX and name ~= sender then
        consider(name, wholeNumber(have) and have or 0)
      end
    end
  end)

  Comm:Register("HC", function(d, sender, channel)
    if type(d) ~= "table" or type(d.n) ~= "string" or not fromGuild(sender, channel) then return end
    local name = d.n
    if pendingReply[name] then Legends.stats.quiet = Legends.stats.quiet + 1 end
    -- Two of us said so at the same moment: the owner goes ahead, else the
    -- lower number (then the lower name). The other drops the copy, also when
    -- it already waits in the queue but has not started to leave.
    local r = tonumber(d.r) or 0
    local function theyWin(mine)
      return sender == name or r < mine or (r == mine and sender < me)
    end
    if settling[name] and theyWin(settling[name]) then
      settling[name] = nil
      Legends.stats.cancelled = Legends.stats.cancelled + 1
    end
    local c = myClaim[name]
    if c and Comm:Waiting(c.key) and theyWin(c.nonce) and Comm:Cancel(c.key) then
      myClaim[name] = nil
      Legends.stats.cancelled = Legends.stats.cancelled + 1
    end
    noteHeard(name)
  end)

  Comm:Register("HR", function(d, sender, channel)
    if type(d) ~= "table" or type(d.n) ~= "string" or #d.n > Util.NAME_MAX or not fromGuild(sender, channel) then return end
    if not relayLimit(sender) then return end
    noteHeard(d.n) -- answered: no need for another copy
    if d.n == me then return end
    Legends:Store(d.n, d, d.n ~= sender and sender or nil)
  end)
end
