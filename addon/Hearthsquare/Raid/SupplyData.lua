-- Be Prepared: the consumables the addon knows and the default lists (a starting point officers edit).
--
-- Every item number here was checked against the classic game data (item name,
-- and for flasks, elixirs, food and protection potions the buff the item gives).
-- The recipes are the game's own: the spell that makes the item and what it
-- takes. Names are English and only a fallback: the game supplies the name in
-- the player's language as soon as it has loaded the item.
--
--   D.ITEMS[itemId]   = { en, kind, buff = the lasting buff's spell, slot, vendor }
--       kind: one of D.KINDS. slot: buffs in the same slot are alternatives
--       (any one of them covers the line), as a flask is a flask.
--   D.RECIPES[itemId] = { spell, makes = how many one craft gives, mats = { { itemId, count } } }
--   D.MATERIALS[itemId] = English name of a material
local _, HSQ = ...
local D = {}
HSQ.SupplyData = D

D.KINDS = { "flask", "elixir", "food", "protection", "potion", "weapon", "bandage", "reagent", "poison", "ammo", "other" }

D.ITEMS = {
  [13510] = { en = "Flask of the Titans", kind = "flask", buff = 17626, slot = "flask" },
  [13512] = { en = "Flask of Supreme Power", kind = "flask", buff = 17628, slot = "flask" },
  [13511] = { en = "Flask of Distilled Wisdom", kind = "flask", buff = 17627, slot = "flask" },
  [13513] = { en = "Flask of Chromatic Resistance", kind = "flask", buff = 17629, slot = "flask" },
  [13452] = { en = "Elixir of the Mongoose", kind = "elixir", buff = 17538, slot = "agility" },
  [9187] = { en = "Elixir of Greater Agility", kind = "elixir", buff = 11334, slot = "agility" },
  [9206] = { en = "Elixir of Giants", kind = "elixir", buff = 11405, slot = "strength" },
  [12451] = { en = "Juju Power", kind = "elixir", buff = 16323, slot = "strength" },
  [13453] = { en = "Elixir of Brute Force", kind = "elixir", buff = 17537, slot = "brute" },
  [12820] = { en = "Winterfall Firewater", kind = "elixir", buff = 17038, slot = "attack" },
  [12460] = { en = "Juju Might", kind = "elixir", buff = 16329, slot = "attack" },
  [13454] = { en = "Greater Arcane Elixir", kind = "elixir", buff = 17539, slot = "spell" },
  [9264] = { en = "Elixir of Shadow Power", kind = "elixir", buff = 11474, slot = "shadow" },
  [21546] = { en = "Elixir of Greater Firepower", kind = "elixir", buff = 26276, slot = "fire" },
  [17708] = { en = "Elixir of Frost Power", kind = "elixir", buff = 21920, slot = "frost" },
  [3825] = { en = "Elixir of Fortitude", kind = "elixir", buff = 3593, slot = "health" },
  [13445] = { en = "Elixir of Superior Defense", kind = "elixir", buff = 11348, slot = "armor" },
  [20004] = { en = "Major Troll's Blood Potion", kind = "elixir", buff = 24361, slot = "regen" },
  [20007] = { en = "Mageblood Potion", kind = "elixir", buff = 24363, slot = "mana" },
  [13447] = { en = "Elixir of the Sages", kind = "elixir", buff = 17535, slot = "sages" },
  [9088] = { en = "Gift of Arthas", kind = "elixir", buff = 11371, slot = "arthas" },
  [20079] = { en = "Spirit of Zanza", kind = "elixir", buff = 24382, slot = "zanza" },
  [20081] = { en = "Swiftness of Zanza", kind = "elixir", buff = 24383, slot = "zanza" },
  [21151] = { en = "Rumsey Rum Black Label", kind = "elixir", buff = 25804, slot = "alcohol" },
  [18269] = { en = "Gordok Green Grog", kind = "elixir", buff = 22789, slot = "alcohol", vendor = true },
  [13928] = { en = "Grilled Squid", kind = "food", buff = 18192, slot = "food" },
  [13931] = { en = "Nightfin Soup", kind = "food", buff = 18194, slot = "food" },
  [20452] = { en = "Smoked Desert Dumplings", kind = "food", buff = 24799, slot = "food" },
  [18254] = { en = "Runn Tum Tuber Surprise", kind = "food", buff = 22730, slot = "food" },
  [21023] = { en = "Dirge's Kickin' Chimaerok Chops", kind = "food", buff = 25661, slot = "food" },
  [18045] = { en = "Tender Wolf Steak", kind = "food", buff = 19710, slot = "food" },
  [12218] = { en = "Monster Omelet", kind = "food", buff = 19710, slot = "food" },
  [13810] = { en = "Blessed Sunfruit", kind = "food", buff = 18125, slot = "food", vendor = true },
  [13813] = { en = "Blessed Sunfruit Juice", kind = "food", buff = 18141, slot = "food", vendor = true },
  [21217] = { en = "Sagefish Delight", kind = "food", buff = 25941, slot = "food" },
  [13446] = { en = "Major Healing Potion", kind = "potion" },
  [13444] = { en = "Major Mana Potion", kind = "potion" },
  [3928] = { en = "Superior Healing Potion", kind = "potion", vendor = true },
  [13443] = { en = "Superior Mana Potion", kind = "potion", vendor = true },
  [18253] = { en = "Major Rejuvenation Potion", kind = "potion" },
  [13455] = { en = "Greater Stoneshield Potion", kind = "potion" },
  [3387] = { en = "Limited Invulnerability Potion", kind = "potion" },
  [5634] = { en = "Free Action Potion", kind = "potion" },
  [13442] = { en = "Mighty Rage Potion", kind = "potion" },
  [9030] = { en = "Restorative Potion", kind = "potion" },
  [13462] = { en = "Purification Potion", kind = "potion" },
  [3386] = { en = "Elixir of Poison Resistance", kind = "potion" },
  [20002] = { en = "Greater Dreamless Sleep Potion", kind = "potion" },
  [7676] = { en = "Thistle Tea", kind = "potion" },
  [20520] = { en = "Dark Rune", kind = "potion" },
  [12662] = { en = "Demonic Rune", kind = "potion" },
  [11951] = { en = "Whipper Root Tuber", kind = "potion" },
  [11952] = { en = "Night Dragon's Breath", kind = "potion" },
  [13457] = { en = "Greater Fire Protection Potion", kind = "protection", buff = 17543, slot = "fire" },
  [13458] = { en = "Greater Nature Protection Potion", kind = "protection", buff = 17546, slot = "nature" },
  [13459] = { en = "Greater Shadow Protection Potion", kind = "protection", buff = 17548, slot = "shadow" },
  [13456] = { en = "Greater Frost Protection Potion", kind = "protection", buff = 17544, slot = "frost" },
  [13461] = { en = "Greater Arcane Protection Potion", kind = "protection", buff = 17549, slot = "arcane" },
  [13460] = { en = "Greater Holy Protection Potion", kind = "protection", buff = 17545, slot = "holy" },
  [20749] = { en = "Brilliant Wizard Oil", kind = "weapon" },
  [20748] = { en = "Brilliant Mana Oil", kind = "weapon" },
  [20750] = { en = "Wizard Oil", kind = "weapon" },
  [20747] = { en = "Lesser Mana Oil", kind = "weapon" },
  [23123] = { en = "Blessed Wizard Oil", kind = "weapon" },
  [12404] = { en = "Dense Sharpening Stone", kind = "weapon" },
  [18262] = { en = "Elemental Sharpening Stone", kind = "weapon" },
  [23122] = { en = "Consecrated Sharpening Stone", kind = "weapon" },
  [12643] = { en = "Dense Weightstone", kind = "weapon" },
  [3829] = { en = "Frost Oil", kind = "weapon" },
  [3824] = { en = "Shadow Oil", kind = "weapon" },
  [14530] = { en = "Heavy Runecloth Bandage", kind = "bandage", vendor = true },
  [21177] = { en = "Symbol of Kings", kind = "reagent", vendor = true },
  [17033] = { en = "Symbol of Divinity", kind = "reagent", vendor = true },
  [17029] = { en = "Sacred Candle", kind = "reagent", vendor = true },
  [17020] = { en = "Arcane Powder", kind = "reagent", vendor = true },
  [17030] = { en = "Ankh", kind = "reagent", vendor = true },
  [6265] = { en = "Soul Shard", kind = "reagent" },
  [17026] = { en = "Wild Thornroot", kind = "reagent", vendor = true },
  [17038] = { en = "Ironwood Seed", kind = "reagent", vendor = true },
  [17032] = { en = "Rune of Portals", kind = "reagent", vendor = true },
  [17031] = { en = "Rune of Teleportation", kind = "reagent", vendor = true },
  [5140] = { en = "Flash Powder", kind = "reagent", vendor = true },
  [8928] = { en = "Instant Poison VI", kind = "poison", vendor = true },
  [20844] = { en = "Deadly Poison V", kind = "poison", vendor = true },
  [3776] = { en = "Crippling Poison II", kind = "poison", vendor = true },
  [10922] = { en = "Wound Poison IV", kind = "poison", vendor = true },
  [9186] = { en = "Mind-numbing Poison III", kind = "poison", vendor = true },
  [18042] = { en = "Thorium Headed Arrow", kind = "ammo", vendor = true },
  [15997] = { en = "Thorium Shells", kind = "ammo", vendor = true },
  [19183] = { en = "Hourglass Sand", kind = "other" },
  [10646] = { en = "Goblin Sapper Charge", kind = "other" },
  [8956] = { en = "Oil of Immolation", kind = "other" },
  [13180] = { en = "Stratholme Holy Water", kind = "other" },
}

D.RECIPES = {
  [13510] = { spell = 17635, makes = 1, mats = { { 8846, 30 }, { 13423, 10 }, { 13468, 1 }, { 8925, 1 } } }, -- Flask of the Titans
  [13512] = { spell = 17637, makes = 1, mats = { { 13463, 30 }, { 13465, 10 }, { 13468, 1 }, { 8925, 1 } } }, -- Flask of Supreme Power
  [13511] = { spell = 17636, makes = 1, mats = { { 13463, 30 }, { 13467, 10 }, { 13468, 1 }, { 8925, 1 } } }, -- Flask of Distilled Wisdom
  [13513] = { spell = 17638, makes = 1, mats = { { 13467, 30 }, { 13465, 10 }, { 13468, 1 }, { 8925, 1 } } }, -- Flask of Chromatic Resistance
  [13452] = { spell = 17571, makes = 1, mats = { { 13465, 2 }, { 13466, 2 }, { 8925, 1 } } }, -- Elixir of the Mongoose
  [9187] = { spell = 11467, makes = 1, mats = { { 8838, 1 }, { 3821, 1 }, { 8925, 1 } } }, -- Elixir of Greater Agility
  [9206] = { spell = 11472, makes = 1, mats = { { 8838, 1 }, { 8846, 1 }, { 8925, 1 } } }, -- Elixir of Giants
  [13453] = { spell = 17557, makes = 1, mats = { { 8846, 2 }, { 13466, 2 }, { 8925, 1 } } }, -- Elixir of Brute Force
  [13454] = { spell = 17573, makes = 1, mats = { { 13463, 3 }, { 13465, 1 }, { 8925, 1 } } }, -- Greater Arcane Elixir
  [9264] = { spell = 11476, makes = 1, mats = { { 8845, 3 }, { 8925, 1 } } }, -- Elixir of Shadow Power
  [21546] = { spell = 26277, makes = 1, mats = { { 6371, 3 }, { 4625, 3 }, { 8925, 1 } } }, -- Elixir of Greater Firepower
  [17708] = { spell = 21923, makes = 1, mats = { { 3819, 2 }, { 3358, 1 }, { 3372, 1 } } }, -- Elixir of Frost Power
  [3825] = { spell = 3450, makes = 1, mats = { { 3355, 1 }, { 3821, 1 }, { 3372, 1 } } }, -- Elixir of Fortitude
  [13445] = { spell = 17554, makes = 1, mats = { { 13423, 2 }, { 8838, 1 }, { 8925, 1 } } }, -- Elixir of Superior Defense
  [20004] = { spell = 24368, makes = 1, mats = { { 8846, 1 }, { 13466, 2 }, { 8925, 1 } } }, -- Major Troll's Blood Potion
  [20007] = { spell = 24365, makes = 1, mats = { { 13463, 1 }, { 13466, 2 }, { 8925, 1 } } }, -- Mageblood Potion
  [13447] = { spell = 17555, makes = 1, mats = { { 13463, 1 }, { 13466, 2 }, { 8925, 1 } } }, -- Elixir of the Sages
  [9088] = { spell = 11466, makes = 1, mats = { { 8836, 1 }, { 8839, 1 }, { 8925, 1 } } }, -- Gift of Arthas
  [13928] = { spell = 18240, makes = 1, mats = { { 13755, 1 }, { 3713, 1 } } }, -- Grilled Squid
  [13931] = { spell = 18243, makes = 1, mats = { { 13759, 1 }, { 159, 1 } } }, -- Nightfin Soup (+1 more)
  [20452] = { spell = 24801, makes = 1, mats = { { 20424, 1 }, { 3713, 1 } } }, -- Smoked Desert Dumplings
  [18254] = { spell = 22761, makes = 1, mats = { { 18255, 1 }, { 3713, 1 } } }, -- Runn Tum Tuber Surprise
  [21023] = { spell = 25659, makes = 5, mats = { { 2692, 1 }, { 9061, 1 }, { 8150, 1 }, { 21024, 1 } } }, -- Dirge's Kickin' Chimaerok Chops (+1 more)
  [18045] = { spell = 22480, makes = 1, mats = { { 12208, 1 }, { 3713, 1 } } }, -- Tender Wolf Steak
  [12218] = { spell = 15933, makes = 1, mats = { { 12207, 1 }, { 3713, 2 } } }, -- Monster Omelet
  [21217] = { spell = 25954, makes = 1, mats = { { 21153, 1 }, { 2692, 1 } } }, -- Sagefish Delight
  [13446] = { spell = 17556, makes = 1, mats = { { 13464, 2 }, { 13465, 1 }, { 8925, 1 } } }, -- Major Healing Potion
  [13444] = { spell = 17580, makes = 1, mats = { { 13463, 3 }, { 13467, 2 }, { 8925, 1 } } }, -- Major Mana Potion
  [3928] = { spell = 11457, makes = 1, mats = { { 8838, 1 }, { 3358, 1 }, { 8925, 1 } } }, -- Superior Healing Potion
  [13443] = { spell = 17553, makes = 1, mats = { { 8838, 2 }, { 8839, 2 }, { 8925, 1 } } }, -- Superior Mana Potion
  [18253] = { spell = 22732, makes = 1, mats = { { 10286, 1 }, { 13464, 4 }, { 13463, 4 }, { 18256, 1 } } }, -- Major Rejuvenation Potion
  [13455] = { spell = 17570, makes = 1, mats = { { 13423, 3 }, { 10620, 1 }, { 8925, 1 } } }, -- Greater Stoneshield Potion
  [3387] = { spell = 3175, makes = 1, mats = { { 8839, 2 }, { 8845, 1 }, { 8925, 1 } } }, -- Limited Invulnerability Potion
  [5634] = { spell = 6624, makes = 1, mats = { { 6370, 2 }, { 3820, 1 }, { 3372, 1 } } }, -- Free Action Potion
  [13442] = { spell = 17552, makes = 1, mats = { { 8846, 3 }, { 8925, 1 } } }, -- Mighty Rage Potion
  [9030] = { spell = 11452, makes = 1, mats = { { 7067, 1 }, { 3821, 1 }, { 8925, 1 } } }, -- Restorative Potion
  [13462] = { spell = 17572, makes = 1, mats = { { 13467, 2 }, { 13466, 2 }, { 8925, 1 } } }, -- Purification Potion
  [3386] = { spell = 3174, makes = 1, mats = { { 1288, 1 }, { 2453, 1 }, { 3372, 1 } } }, -- Elixir of Poison Resistance
  [20002] = { spell = 24366, makes = 1, mats = { { 13463, 2 }, { 13464, 1 }, { 8925, 1 } } }, -- Greater Dreamless Sleep Potion
  [7676] = { spell = 9513, makes = 1, mats = { { 2452, 1 }, { 159, 1 } } }, -- Thistle Tea
  [13457] = { spell = 17574, makes = 1, mats = { { 7068, 1 }, { 13463, 1 }, { 8925, 1 } } }, -- Greater Fire Protection Potion
  [13458] = { spell = 17576, makes = 1, mats = { { 7067, 1 }, { 13463, 1 }, { 8925, 1 } } }, -- Greater Nature Protection Potion
  [13459] = { spell = 17578, makes = 1, mats = { { 3824, 1 }, { 13463, 1 }, { 8925, 1 } } }, -- Greater Shadow Protection Potion
  [13456] = { spell = 17575, makes = 1, mats = { { 7070, 1 }, { 13463, 1 }, { 8925, 1 } } }, -- Greater Frost Protection Potion
  [13461] = { spell = 17577, makes = 1, mats = { { 11176, 1 }, { 13463, 1 }, { 8925, 1 } } }, -- Greater Arcane Protection Potion
  [13460] = { spell = 17579, makes = 1, mats = { { 7069, 1 }, { 13463, 1 }, { 8925, 1 } } }, -- Greater Holy Protection Potion
  [20749] = { spell = 25129, makes = 1, mats = { { 14344, 2 }, { 4625, 3 }, { 18256, 1 } } }, -- Brilliant Wizard Oil
  [20748] = { spell = 25130, makes = 1, mats = { { 14344, 2 }, { 8831, 3 }, { 18256, 1 } } }, -- Brilliant Mana Oil
  [20750] = { spell = 25128, makes = 1, mats = { { 16204, 3 }, { 4625, 2 }, { 8925, 1 } } }, -- Wizard Oil
  [20747] = { spell = 25127, makes = 1, mats = { { 11176, 3 }, { 8831, 2 }, { 8925, 1 } } }, -- Lesser Mana Oil
  [12404] = { spell = 16641, makes = 1, mats = { { 12365, 1 } } }, -- Dense Sharpening Stone
  [18262] = { spell = 22757, makes = 1, mats = { { 7067, 2 }, { 12365, 3 } } }, -- Elemental Sharpening Stone
  [12643] = { spell = 16640, makes = 1, mats = { { 12365, 1 }, { 14047, 1 } } }, -- Dense Weightstone
  [3829] = { spell = 3454, makes = 1, mats = { { 3358, 4 }, { 3819, 2 }, { 3372, 1 } } }, -- Frost Oil
  [3824] = { spell = 3449, makes = 1, mats = { { 3818, 4 }, { 3369, 4 }, { 3372, 1 } } }, -- Shadow Oil
  [14530] = { spell = 18630, makes = 1, mats = { { 14047, 2 } } }, -- Heavy Runecloth Bandage
  [8928] = { spell = 11343, makes = 1, mats = { { 8924, 4 }, { 8925, 1 } } }, -- Instant Poison VI
  [20844] = { spell = 25347, makes = 1, mats = { { 5173, 7 }, { 8925, 1 } } }, -- Deadly Poison V
  [3776] = { spell = 3421, makes = 1, mats = { { 8923, 3 }, { 8925, 1 } } }, -- Crippling Poison II
  [10922] = { spell = 13230, makes = 1, mats = { { 8923, 2 }, { 5173, 2 }, { 8925, 1 } } }, -- Wound Poison IV
  [9186] = { spell = 11400, makes = 1, mats = { { 8924, 2 }, { 8923, 2 }, { 8925, 1 } } }, -- Mind-numbing Poison III
  [15997] = { spell = 19800, makes = 200, mats = { { 12359, 2 }, { 15992, 1 } } }, -- Thorium Shells
  [10646] = { spell = 12760, makes = 1, mats = { { 4338, 1 }, { 10505, 3 }, { 10560, 1 } } }, -- Goblin Sapper Charge
  [8956] = { spell = 11451, makes = 1, mats = { { 4625, 1 }, { 3821, 1 }, { 8925, 1 } } }, -- Oil of Immolation
}

D.MATERIALS = {
  [159] = "Refreshing Spring Water",
  [1288] = "Large Venom Sac",
  [2452] = "Swiftthistle",
  [2453] = "Bruiseweed",
  [2692] = "Hot Spices",
  [3355] = "Wild Steelbloom",
  [3358] = "Khadgar's Whisker",
  [3369] = "Grave Moss",
  [3372] = "Leaded Vial",
  [3713] = "Soothing Spices",
  [3818] = "Fadeleaf",
  [3819] = "Wintersbite",
  [3820] = "Stranglekelp",
  [3821] = "Goldthorn",
  [3824] = "Shadow Oil",
  [4338] = "Mageweave Cloth",
  [4625] = "Firebloom",
  [5173] = "Deathweed",
  [6370] = "Blackmouth Oil",
  [6371] = "Fire Oil",
  [7067] = "Elemental Earth",
  [7068] = "Elemental Fire",
  [7069] = "Elemental Air",
  [7070] = "Elemental Water",
  [8150] = "Deeprock Salt",
  [8831] = "Purple Lotus",
  [8836] = "Arthas' Tears",
  [8838] = "Sungrass",
  [8839] = "Blindweed",
  [8845] = "Ghost Mushroom",
  [8846] = "Gromsblood",
  [8923] = "Essence of Agony",
  [8924] = "Dust of Deterioration",
  [8925] = "Crystal Vial",
  [9061] = "Goblin Rocket Fuel",
  [10286] = "Heart of the Wild",
  [10505] = "Solid Blasting Powder",
  [10560] = "Unstable Trigger",
  [10620] = "Thorium Ore",
  [11176] = "Dream Dust",
  [12207] = "Giant Egg",
  [12208] = "Tender Wolf Meat",
  [12359] = "Thorium Bar",
  [12365] = "Dense Stone",
  [13423] = "Stonescale Oil",
  [13463] = "Dreamfoil",
  [13464] = "Golden Sansam",
  [13465] = "Mountain Silversage",
  [13466] = "Plaguebloom",
  [13467] = "Icecap",
  [13468] = "Black Lotus",
  [13755] = "Winter Squid",
  [13759] = "Raw Nightfin Snapper",
  [14047] = "Runecloth",
  [14344] = "Large Brilliant Shard",
  [15992] = "Dense Blasting Powder",
  [16204] = "Illusion Dust",
  [18255] = "Runn Tum Tuber",
  [18256] = "Imbued Vial",
  [20424] = "Sandworm Meat",
  [21024] = "Chimaerok Tenderloin",
  [21153] = "Raw Greater Sagefish",
}

---------------------------------------------------------------------------
-- Classes and roles
---------------------------------------------------------------------------
D.ROLES = { "tank", "healer", "melee", "caster", "ranged" }

-- The roles each class can play; the first is the one assumed until the player picks.
D.CLASS_ROLES = {
  WARRIOR = { "melee", "tank" },
  PALADIN = { "healer", "tank", "melee" },
  HUNTER = { "ranged" },
  ROGUE = { "melee" },
  PRIEST = { "healer", "caster" },
  SHAMAN = { "healer", "melee", "caster" },
  MAGE = { "caster" },
  WARLOCK = { "caster" },
  DRUID = { "healer", "tank", "melee", "caster" },
}
D.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }

---------------------------------------------------------------------------
-- The default lists: { itemId, count, level }. A starting point, not a rule
-- book: Required is kept to what a raid leader would truly insist on.
---------------------------------------------------------------------------
local R, C, O = "required", "recommended", "optional"

-- For every raider, whatever the class and role.
D.EVERYONE = {
  { 13446, 5, R },   -- Major Healing Potion
  { 14530, 10, C },  -- Heavy Runecloth Bandage
}

D.ROLE_LISTS = {
  tank = {
    { 13510, 1, C },   -- Flask of the Titans
    { 13452, 2, C },   -- Elixir of the Mongoose
    { 3825, 2, C },    -- Elixir of Fortitude
    { 13445, 2, C },   -- Elixir of Superior Defense
    { 18045, 10, C },  -- Tender Wolf Steak
    { 13455, 5, O },   -- Greater Stoneshield Potion
    { 21151, 5, O },   -- Rumsey Rum Black Label
  },
  healer = {
    { 13444, 10, R },  -- Major Mana Potion
    { 20007, 2, C },   -- Mageblood Potion
    { 13931, 10, C },  -- Nightfin Soup
    { 20748, 1, C },   -- Brilliant Mana Oil
    { 13511, 1, O },   -- Flask of Distilled Wisdom
    { 20520, 5, O },   -- Dark Rune
  },
  melee = {
    { 13452, 2, C },   -- Elixir of the Mongoose
    { 9206, 2, C },    -- Elixir of Giants
    { 20452, 10, C },  -- Smoked Desert Dumplings
    { 12820, 2, O },   -- Winterfall Firewater
    { 3387, 2, O },    -- Limited Invulnerability Potion
  },
  caster = {
    { 13444, 5, R },   -- Major Mana Potion
    { 13454, 2, C },   -- Greater Arcane Elixir
    { 18254, 10, C },  -- Runn Tum Tuber Surprise
    { 20749, 1, C },   -- Brilliant Wizard Oil
    { 13512, 1, O },   -- Flask of Supreme Power
    { 20520, 5, O },   -- Dark Rune
  },
  ranged = {
    { 13452, 2, C },   -- Elixir of the Mongoose
    { 13928, 10, C },  -- Grilled Squid
    { 13444, 5, C },   -- Major Mana Potion
  },
}

-- What a class adds to its role's list: `any` for every role it plays, then per
-- role. A count of 0 takes the role's line off for that class.
D.CLASS_LISTS = {
  WARRIOR = {
    any = { { 13442, 5, O } },                       -- Mighty Rage Potion
    tank = { { 12404, 5, C } },                      -- Dense Sharpening Stone
    melee = { { 18262, 5, C } },                     -- Elemental Sharpening Stone
  },
  PALADIN = {
    any = { { 21177, 100, R }, { 17033, 2, C } },    -- Symbol of Kings, Symbol of Divinity
    melee = { { 18262, 5, O } },                     -- Elemental Sharpening Stone
  },
  HUNTER = {
    ranged = { { 18042, 1000, C } },                 -- Thorium Headed Arrow
  },
  ROGUE = {
    melee = {
      { 20452, 0 },                                  -- no Smoked Desert Dumplings
      { 13928, 10, C },                              -- Grilled Squid
      { 18262, 5, C },                               -- Elemental Sharpening Stone
      { 8928, 20, C },                               -- Instant Poison VI
      { 7676, 10, C },                               -- Thistle Tea
      { 5140, 10, C },                               -- Flash Powder
      { 20844, 10, O },                              -- Deadly Poison V
    },
  },
  PRIEST = {
    any = { { 17029, 20, R } },                      -- Sacred Candle
    caster = { { 9264, 2, C } },                     -- Elixir of Shadow Power
  },
  SHAMAN = {
    any = { { 17030, 5, C } },                       -- Ankh
  },
  MAGE = {
    caster = { { 17020, 20, R }, { 17708, 2, C }, { 21546, 2, O } }, -- Arcane Powder, Frost Power, Greater Firepower
  },
  WARLOCK = {
    caster = { { 6265, 10, C }, { 9264, 2, C } },    -- Soul Shard, Elixir of Shadow Power
  },
  DRUID = {
    any = { { 17026, 10, R }, { 17038, 5, C } },     -- Wild Thornroot, Ironwood Seed
  },
}

---------------------------------------------------------------------------
-- Boss presets, by the Loot Atlas's place and boss names: only where a
-- consumable clearly matters. Every other boss starts empty.
---------------------------------------------------------------------------
local FIRE, NATURE, SHADOW, FROST = 13457, 13458, 13459, 13456
D.BOSSES = {
  ["Molten Core"] = {
    ["Baron Geddon"] = { { FIRE, 1, C } },
    ["Ragnaros"] = { { FIRE, 2, C } },
  },
  ["Onyxia's Lair"] = {
    ["Onyxia"] = { { FIRE, 1, C } },
  },
  ["Blackwing Lair"] = {
    ["Vaelastrasz the Corrupt"] = { { FIRE, 2, C } },
    ["Firemaw"] = { { FIRE, 1, O } },
    ["Chromaggus"] = { { 19183, 5, C } },            -- Hourglass Sand
    ["Nefarian"] = { { SHADOW, 1, O } },
  },
  ["Temple of Ahn'Qiraj"] = {
    ["Princess Huhuran"] = { { NATURE, 2, C } },
    ["Viscidus"] = { { NATURE, 1, C } },
  },
  ["Naxxramas"] = {
    ["Loatheb"] = { { SHADOW, 3, C }, { 11951, 2, O } }, -- and Whipper Root Tuber
    ["Sapphiron"] = { { FROST, 3, C } },
    ["Kel'Thuzad"] = { { FROST, 2, C } },
  },
  ["World bosses"] = {
    ["Lord Kazzak"] = { { SHADOW, 2, C } },
    ["Emeriss"] = { { NATURE, 2, C } },
    ["Lethon"] = { { NATURE, 2, C }, { SHADOW, 1, O } },
    ["Taerar"] = { { NATURE, 2, C } },
    ["Ysondre"] = { { NATURE, 2, C } },
  },
}

-- Short names people give the raids in an event's title ("MC Thursday").
D.SHORT = {
  ["Molten Core"] = { "mc" },
  ["Onyxia's Lair"] = { "ony", "onyxia" },
  ["Blackwing Lair"] = { "bwl" },
  ["Zul'Gurub"] = { "zg" },
  ["Ruins of Ahn'Qiraj"] = { "aq20" },
  ["Temple of Ahn'Qiraj"] = { "aq40" },
  ["Naxxramas"] = { "naxx" },
}

---------------------------------------------------------------------------
-- Reading the defaults
---------------------------------------------------------------------------
-- The roles a class can play (every role for a class the addon does not know).
function D.RolesOf(class)
  return D.CLASS_ROLES[class or ""] or D.ROLES
end

local function add(out, at, lines)
  for _, l in ipairs(lines or {}) do
    local id, count = l[1], l[2]
    local i = at[id]
    if count <= 0 then
      if i then out[i] = false end
      at[id] = nil
    else
      if not i then i = #out + 1; at[id] = i end
      out[i] = { id = id, count = count, level = l[3] }
    end
  end
end

-- The default list of a class in a role: { { id, count, level } }, a fresh table.
local built = {}
function D.Default(class, role)
  local key = tostring(class) .. ":" .. tostring(role)
  local list = built[key]
  if not list then
    local out, at = {}, {}
    local ok = false
    for _, r in ipairs(D.RolesOf(class)) do if r == role then ok = true end end
    if ok then
      local extra = D.CLASS_LISTS[class or ""] or {}
      add(out, at, D.ROLE_LISTS[role])
      add(out, at, extra.any)
      add(out, at, extra[role])
    end
    list = {}
    for _, l in ipairs(out) do if l then list[#list + 1] = l end end
    built[key] = list
  end
  local copy = {}
  for i, l in ipairs(list) do copy[i] = { id = l.id, count = l.count, level = l.level } end
  return copy
end

-- The lines for every raider: { { id, count, level } }, a fresh table.
function D.Everyone()
  local out = {}
  for i, l in ipairs(D.EVERYONE) do out[i] = { id = l[1], count = l[2], level = l[3] } end
  return out
end

-- A boss's preset: { { id, count, level } }, a fresh table (empty when there is none).
function D.Boss(place, boss)
  local out = {}
  local p = D.BOSSES[place or ""]
  for i, l in ipairs(p and p[boss or ""] or {}) do out[i] = { id = l[1], count = l[2], level = l[3] } end
  return out
end
