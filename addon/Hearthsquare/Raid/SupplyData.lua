-- Be Prepared: the consumables the addon knows and the default lists (a starting point officers edit).
--
-- Every item number here was checked against the classic game data (item name,
-- and for flasks, elixirs, food and protection potions the buff the item gives),
-- and on 2026-12-26 against what is live in WoW: Forever (docs/LOOT-DATA-AUDIT.md).
-- The recipes are the game's own: the spell that makes the item and what it
-- takes. What is new or changed in Forever (items, names, recipes):
-- Data from ForeverDB.net (https://foreverdb.net), GPL v3.
-- Names are English and only a fallback: the game supplies the name in the
-- player's language as soon as it has loaded the item.
--
--   D.ITEMS[itemId]   = { en, kind, buff = the lasting buff's spell, slot, vendor, wait }
--       kind: one of D.KINDS. slot: buffs in the same slot are alternatives
--       (any one of them covers the line), as a flask is a flask.
--       A flask, elixir or protection potion without a buff here: Supplies.Item asks
--       the game for it. Food gives another buff than its own spell, so without a
--       buff here food is only counted.
--       wait: a key of D.OPEN. The item cannot be had in the game yet.
--   D.RECIPES[itemId] = { spell, makes = how many one craft gives, mats = { { itemId, count } } }
--   D.MATERIALS[itemId] = English name of a material
local _, HSQ = ...
local D = {}
HSQ.SupplyData = D

D.KINDS = { "flask", "elixir", "food", "protection", "potion", "weapon", "bandage", "reagent", "poison", "ammo", "other" }

-- What the game has not opened yet. An item that waits for one of these is known
-- (a saved list, a guild's line or a bag that holds it works and shows its name),
-- but nothing offers it: not the catalog, the pickers, the search by part of a
-- name or the standard lists. The day it opens in Forever: false becomes true here,
-- nothing else.
D.OPEN = {
  zandalar = false,  -- Zul'Gurub and the Zandalar Tribe, who sell these recipes and the Zanza
  blackwing = false, -- Blackwing Lair
  invasion = false,  -- the Scourge invasion
}

D.ITEMS = {
  [13510] = { en = "Flask of the Titans", kind = "flask", buff = 17626, slot = "flask" },
  [13512] = { en = "Flask of Supreme Power", kind = "flask", buff = 17628, slot = "flask" },
  [13511] = { en = "Flask of Distilled Wisdom", kind = "flask", buff = 17627, slot = "flask" },
  [13513] = { en = "Flask of Chromatic Resistance", kind = "flask", buff = 17629, slot = "flask" },
  -- 30 Stamina, and 2% hit, critical strike, "harder to dodge or parry" and haste, each only in
  -- Mount Hyjal, Hyjal Summit and the Barrow Deeps. (The game's data calls the haste buff
  -- "Flask of Natural Accuracy" too; its text is that of the Swiftness flask.)
  [274273] = { en = "Flask of Natural Accuracy", kind = "flask", buff = 1293740, slot = "flask" },
  [274274] = { en = "Flask of Natural Aggression", kind = "flask", buff = 1293741, slot = "flask" },
  [274275] = { en = "Flask of Natural Precision", kind = "flask", buff = 1293742, slot = "flask" },
  [274276] = { en = "Flask of Natural Swiftness", kind = "flask", buff = 1293743, slot = "flask" },
  [13506] = { en = "Flask of Petrification", kind = "flask", slot = "petrification" },
  [13452] = { en = "Elixir of the Mongoose", kind = "elixir", buff = 17538, slot = "agility" },
  [9187] = { en = "Elixir of Greater Agility", kind = "elixir", buff = 11334, slot = "agility" },
  [9206] = { en = "Elixir of Greater Strength", kind = "elixir", buff = 11405, slot = "strength" },
  [12451] = { en = "Juju Power", kind = "elixir", buff = 16323, slot = "strength" },
  [13453] = { en = "Elixir of Brute Force", kind = "elixir", buff = 17537, slot = "brute" },
  [12820] = { en = "Winterfall Firewater", kind = "elixir", buff = 17038, slot = "attack" },
  [12460] = { en = "Juju Might", kind = "elixir", buff = 16329, slot = "attack" },
  [13454] = { en = "Greater Arcane Elixir", kind = "elixir", buff = 17539, slot = "spell" },
  [9264] = { en = "Elixir of Shadow Power", kind = "elixir", buff = 11474, slot = "shadow" },
  [21546] = { en = "Elixir of Holy Power", kind = "elixir", slot = "holy" },
  [17708] = { en = "Elixir of Frost Power", kind = "elixir", buff = 21920, slot = "frost" },
  [3825] = { en = "Elixir of Lesser Fortitude", kind = "elixir", buff = 3593, slot = "health" },
  [13445] = { en = "Elixir of Greater Defense", kind = "elixir", buff = 11348, slot = "armor" },
  [20004] = { en = "Major Troll's Blood Elixir", kind = "elixir", buff = 24361, slot = "regen", wait = "zandalar" },
  [20007] = { en = "Mageblood Elixir", kind = "elixir", buff = 24363, slot = "mana", wait = "zandalar" },
  [13447] = { en = "Elixir of the Sages", kind = "elixir", buff = 17535, slot = "sages" },
  [9088] = { en = "Gift of Arthas", kind = "elixir", buff = 11371, slot = "arthas" },
  [20079] = { en = "Spirit of Zanza", kind = "elixir", buff = 24382, slot = "zanza", wait = "zandalar" },
  [20081] = { en = "Swiftness of Zanza", kind = "elixir", buff = 24383, slot = "zanza", wait = "zandalar" },
  [21151] = { en = "Rumsey Rum Black Label", kind = "elixir", buff = 25804, slot = "alcohol" },
  [18269] = { en = "Gordok Green Grog", kind = "elixir", buff = 22789, slot = "alcohol", vendor = true },
  [250341] = { en = "Greater Mageblood Elixir", kind = "elixir", slot = "mana" },
  [250333] = { en = "Greater Cleric's Elixir", kind = "elixir", slot = "healing" },
  [250329] = { en = "Elixir of the Phalanx", kind = "elixir", slot = "phalanx" },
  [250335] = { en = "Elixir of Greater Fortitude", kind = "elixir", slot = "health" },
  [250343] = { en = "Elixir of Nature Power", kind = "elixir", slot = "nature" },
  [250348] = { en = "Elixir of the Whale", kind = "elixir", slot = "spirit" },
  [250347] = { en = "Elixir of Greater Spirit", kind = "elixir", slot = "spirit" },
  [250351] = { en = "Elixir of the Grizzly", kind = "elixir", slot = "strength" },
  [250350] = { en = "Elixir of Ferocity", kind = "elixir", slot = "strength" },
  [250337] = { en = "Elixir of the Owl", kind = "elixir", slot = "intellect" },
  [250338] = { en = "Elixir of Sages", kind = "elixir", slot = "sages" },
  [250328] = { en = "Elixir of Cunning", kind = "elixir", slot = "cunning" },
  [250336] = { en = "Elixir of Wicked Regeneration", kind = "elixir", slot = "wicked" },
  [246948] = { en = "Distilled Firewater", kind = "elixir", slot = "attack" },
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
  -- Forever has one Well Fed buff for each bonus, so the food's own text tells which it is. Strength has
  -- two, and the jam's speed too: those three name none, and only count in the bags.
  [13935] = { en = "Baked Salmon", kind = "food", buff = 1249520, slot = "food" },
  [13933] = { en = "Lobster Stew", kind = "food", buff = 1249520, slot = "food" },
  [13934] = { en = "Mightfish Steak", kind = "food", buff = 1249519, slot = "food" },
  [250069] = { en = "Flank au Poivre", kind = "food", buff = 1248420, slot = "food" },
  [250072] = { en = "Swiftstrike Steak", kind = "food", buff = 1248420, slot = "food" },
  [250070] = { en = "Bear Bruscitti", kind = "food", slot = "food" },
  [250071] = { en = "Steaming Stag Steak", kind = "food", slot = "food" },
  [250067] = { en = "Bat Hachee", kind = "food", buff = 1248421, slot = "food" },
  [250075] = { en = "Prehistoric Pulled Raptor", kind = "food", buff = 1248421, slot = "food" },
  [250068] = { en = "Savory Turtle Stew", kind = "food", buff = 1248406, slot = "food" },
  [286152] = { en = "Plated Armorfish", kind = "food", buff = 1319310, slot = "food" },
  [267341] = { en = "Sweetpaw Jam", kind = "food", slot = "food" },
  [249870] = { en = "Sage's Tea", kind = "food", buff = 1249927, slot = "food" },
  [249876] = { en = "Wicked Smoothie", kind = "food", buff = 1249926, slot = "food" },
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
  [3386] = { en = "Potion of Poison Cleansing", kind = "potion" },
  [20002] = { en = "Greater Dreamless Sleep Potion", kind = "potion", wait = "zandalar" },
  [7676] = { en = "Thistle Tea", kind = "potion" },
  [20520] = { en = "Dark Rune", kind = "potion" },
  [12662] = { en = "Demonic Rune", kind = "potion" },
  [11951] = { en = "Whipper Root Tuber", kind = "potion" },
  [11952] = { en = "Night Dragon's Breath", kind = "potion" },
  [250943] = { en = "Major Frenzy Potion", kind = "potion" },
  [250937] = { en = "Major Spellblasting Potion", kind = "potion" },
  [250949] = { en = "Major Mender's Potion", kind = "potion" },
  [250955] = { en = "Potion of Beast Slaying", kind = "potion" },
  [250954] = { en = "Potion of Elemental Purging", kind = "potion" },
  [250953] = { en = "Dragonfire Potion", kind = "potion" },
  [250951] = { en = "Caustic Smog Potion", kind = "potion" },
  [250950] = { en = "Potion of Venomous Blood", kind = "potion" },
  [241650] = { en = "Major Discolored Healing Potion", kind = "potion" },
  [13457] = { en = "Greater Fire Protection Potion", kind = "protection", buff = 17543, slot = "fire" },
  [13458] = { en = "Greater Nature Protection Potion", kind = "protection", buff = 17546, slot = "nature" },
  [13459] = { en = "Greater Shadow Protection Potion", kind = "protection", buff = 17548, slot = "shadow" },
  [13456] = { en = "Greater Frost Protection Potion", kind = "protection", buff = 17544, slot = "frost" },
  [13461] = { en = "Greater Arcane Protection Potion", kind = "protection", buff = 17549, slot = "arcane" },
  [13460] = { en = "Greater Holy Protection Potion", kind = "protection", buff = 17545, slot = "holy" },
  [20749] = { en = "Brilliant Wizard Oil", kind = "weapon", wait = "zandalar" },
  [20748] = { en = "Brilliant Mana Oil", kind = "weapon", wait = "zandalar" },
  [20750] = { en = "Wizard Oil", kind = "weapon" },
  [20747] = { en = "Lesser Mana Oil", kind = "weapon" },
  [23123] = { en = "Blessed Wizard Oil", kind = "weapon", wait = "invasion" },
  [12404] = { en = "Dense Sharpening Stone", kind = "weapon" },
  [18262] = { en = "Elemental Sharpening Stone", kind = "weapon" },
  [23122] = { en = "Consecrated Sharpening Stone", kind = "weapon", wait = "invasion" },
  [12643] = { en = "Dense Weightstone", kind = "weapon" },
  [3829] = { en = "Frost Oil", kind = "weapon" },
  [3824] = { en = "Shadow Oil", kind = "weapon" },
  [20746] = { en = "Lesser Wizard Oil", kind = "weapon" },
  [20745] = { en = "Minor Mana Oil", kind = "weapon" },
  [20744] = { en = "Minor Wizard Oil", kind = "weapon" },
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
  [19183] = { en = "Hourglass Sand", kind = "other", wait = "blackwing" },
  [10646] = { en = "Goblin Sapper Charge", kind = "other" },
  [8956] = { en = "Oil of Immolation", kind = "other" },
  [13180] = { en = "Stratholme Holy Water", kind = "other" },
}

-- Can this item be had in the game now? True for an item the addon does not know.
function D.Live(id)
  local item = D.ITEMS[id]
  return not (item and item.wait) or D.OPEN[item.wait] == true
end

D.RECIPES = {
  [13510] = { spell = 17635, makes = 1, mats = { { 8846, 20 }, { 13423, 6 }, { 13468, 1 }, { 8925, 1 } } }, -- Flask of the Titans
  [13512] = { spell = 17637, makes = 1, mats = { { 13463, 20 }, { 13465, 6 }, { 13468, 1 }, { 8925, 1 } } }, -- Flask of Supreme Power
  [13511] = { spell = 17636, makes = 1, mats = { { 13463, 20 }, { 13467, 6 }, { 13468, 1 }, { 8925, 1 } } }, -- Flask of Distilled Wisdom
  [13513] = { spell = 17638, makes = 1, mats = { { 13467, 20 }, { 13465, 6 }, { 13468, 1 }, { 8925, 1 } } }, -- Flask of Chromatic Resistance
  [274273] = { spell = 1293559, makes = 1, mats = { { 248822, 1 }, { 248821, 12 }, { 13464, 9 }, { 18256, 1 } } }, -- Flask of Natural Accuracy
  [274274] = { spell = 1293560, makes = 1, mats = { { 248822, 1 }, { 248821, 18 }, { 13465, 6 }, { 18256, 1 } } }, -- Flask of Natural Aggression
  [274275] = { spell = 1293561, makes = 1, mats = { { 248822, 1 }, { 248823, 12 }, { 13463, 9 }, { 18256, 1 } } }, -- Flask of Natural Precision
  [274276] = { spell = 1293562, makes = 1, mats = { { 248822, 1 }, { 248823, 18 }, { 13467, 6 }, { 18256, 1 } } }, -- Flask of Natural Swiftness
  [13506] = { spell = 17634, makes = 1, mats = { { 13423, 30 }, { 13465, 10 }, { 13468, 1 }, { 8925, 1 } } }, -- Flask of Petrification
  [13452] = { spell = 17571, makes = 1, mats = { { 13465, 2 }, { 13466, 2 }, { 8925, 1 } } }, -- Elixir of the Mongoose
  [9187] = { spell = 11467, makes = 1, mats = { { 8838, 1 }, { 3821, 1 }, { 8925, 1 } } }, -- Elixir of Greater Agility
  [9206] = { spell = 11472, makes = 1, mats = { { 8838, 1 }, { 8846, 1 }, { 8925, 1 } } }, -- Elixir of Greater Strength
  [13453] = { spell = 17557, makes = 1, mats = { { 8846, 2 }, { 13466, 2 }, { 8925, 1 } } }, -- Elixir of Brute Force
  [13454] = { spell = 17573, makes = 1, mats = { { 13463, 2 }, { 13465, 1 }, { 8925, 1 } } }, -- Greater Arcane Elixir
  [9264] = { spell = 11476, makes = 1, mats = { { 8845, 2 }, { 8925, 1 } } }, -- Elixir of Shadow Power
  [21546] = { spell = 26277, makes = 1, mats = { { 6371, 3 }, { 4625, 3 }, { 8925, 1 } } }, -- Elixir of Holy Power
  [17708] = { spell = 21923, makes = 1, mats = { { 3819, 2 }, { 3358, 1 }, { 3372, 1 } } }, -- Elixir of Frost Power
  [3825] = { spell = 3450, makes = 1, mats = { { 3355, 1 }, { 3821, 1 }, { 3372, 1 } } }, -- Elixir of Lesser Fortitude
  [13445] = { spell = 17554, makes = 1, mats = { { 13423, 2 }, { 8838, 1 }, { 8925, 1 } } }, -- Elixir of Greater Defense
  [20004] = { spell = 24368, makes = 1, mats = { { 8846, 1 }, { 13466, 2 }, { 8925, 1 } } }, -- Major Troll's Blood Elixir
  [20007] = { spell = 24365, makes = 1, mats = { { 13463, 1 }, { 13466, 2 }, { 8925, 1 } } }, -- Mageblood Elixir
  [13447] = { spell = 17555, makes = 1, mats = { { 13463, 1 }, { 13466, 2 }, { 8925, 1 } } }, -- Elixir of the Sages
  [9088] = { spell = 11466, makes = 1, mats = { { 8836, 1 }, { 8839, 1 }, { 8925, 1 } } }, -- Gift of Arthas
  [250341] = { spell = 1250790, makes = 1, mats = { { 8839, 2 }, { 8836, 1 }, { 8925, 1 } } }, -- Greater Mageblood Elixir
  [250333] = { spell = 1250782, makes = 1, mats = { { 8836, 2 }, { 8831, 1 }, { 8925, 1 } } }, -- Greater Cleric's Elixir
  [250329] = { spell = 1250778, makes = 1, mats = { { 13464, 2 }, { 8838, 2 }, { 8925, 1 } } }, -- Elixir of the Phalanx
  [250335] = { spell = 1250784, makes = 1, mats = { { 8838, 3 }, { 8925, 1 } } }, -- Elixir of Greater Fortitude
  [250343] = { spell = 1250792, makes = 1, mats = { { 13464, 3 }, { 8838, 1 }, { 8925, 1 } } }, -- Elixir of Nature Power
  [250348] = { spell = 1250797, makes = 1, mats = { { 13463, 2 }, { 8846, 1 }, { 8925, 1 } } }, -- Elixir of the Whale
  [250347] = { spell = 1250796, makes = 1, mats = { { 8836, 2 }, { 8831, 2 }, { 8925, 1 } } }, -- Elixir of Greater Spirit
  [250351] = { spell = 1250800, makes = 1, mats = { { 8846, 2 }, { 8839, 1 }, { 8925, 1 } } }, -- Elixir of the Grizzly
  [250350] = { spell = 1250799, makes = 1, mats = { { 8846, 2 }, { 8845, 1 }, { 8925, 1 } } }, -- Elixir of Ferocity
  [250337] = { spell = 1250786, makes = 1, mats = { { 13463, 3 }, { 13465, 2 }, { 8925, 1 } } }, -- Elixir of the Owl
  [250338] = { spell = 1250787, makes = 1, mats = { { 13463, 3 }, { 13464, 2 }, { 8925, 1 } } }, -- Elixir of Sages
  [250328] = { spell = 1250777, makes = 1, mats = { { 13463, 3 }, { 8846, 1 }, { 8925, 1 } } }, -- Elixir of Cunning
  [250336] = { spell = 1250785, makes = 1, mats = { { 13464, 3 }, { 13463, 1 }, { 8925, 1 } } }, -- Elixir of Wicked Regeneration
  [246948] = { spell = 1244421, makes = 1, mats = { { 3819, 4 }, { 8846, 1 }, { 3372, 1 } } }, -- Distilled Firewater
  [13928] = { spell = 18240, makes = 1, mats = { { 13755, 1 }, { 3713, 1 } } }, -- Grilled Squid
  [13931] = { spell = 18243, makes = 1, mats = { { 13759, 1 }, { 159, 1 } } }, -- Nightfin Soup (+1 more)
  [20452] = { spell = 24801, makes = 1, mats = { { 20424, 1 }, { 3713, 1 } } }, -- Smoked Desert Dumplings
  [18254] = { spell = 22761, makes = 1, mats = { { 18255, 1 }, { 3713, 1 } } }, -- Runn Tum Tuber Surprise
  [21023] = { spell = 25659, makes = 5, mats = { { 2692, 1 }, { 9061, 1 }, { 8150, 1 }, { 21024, 1 } } }, -- Dirge's Kickin' Chimaerok Chops (+1 more)
  [18045] = { spell = 22480, makes = 1, mats = { { 12208, 1 }, { 3713, 1 } } }, -- Tender Wolf Steak
  [12218] = { spell = 15933, makes = 1, mats = { { 12207, 1 }, { 3713, 2 } } }, -- Monster Omelet
  [21217] = { spell = 25954, makes = 1, mats = { { 21153, 1 }, { 2692, 1 } } }, -- Sagefish Delight
  [13935] = { spell = 18247, makes = 1, mats = { { 13889, 1 }, { 3713, 1 } } }, -- Baked Salmon
  [13933] = { spell = 18245, makes = 1, mats = { { 13888, 1 }, { 159, 1 } } }, -- Lobster Stew
  [13934] = { spell = 18246, makes = 1, mats = { { 13893, 1 }, { 2692, 1 }, { 3713, 1 } } }, -- Mightfish Steak
  [250069] = { spell = 1250146, makes = 1, mats = { { 12203, 3 }, { 3713, 3 } } }, -- Flank au Poivre
  [250072] = { spell = 1250149, makes = 1, mats = { { 12202, 3 }, { 3713, 2 } } }, -- Swiftstrike Steak
  [250070] = { spell = 1250147, makes = 1, mats = { { 3730, 3 }, { 3713, 3 } } }, -- Bear Bruscitti
  [250071] = { spell = 1250148, makes = 1, mats = { { 5471, 3 }, { 3713, 4 } } }, -- Steaming Stag Steak
  [250067] = { spell = 1250144, makes = 1, mats = { { 12223, 3 }, { 3713, 2 } } }, -- Bat Hachee
  [250075] = { spell = 1250152, makes = 1, mats = { { 12184, 3 }, { 3713, 4 } } }, -- Prehistoric Pulled Raptor
  [250068] = { spell = 1250145, makes = 1, mats = { { 3712, 3 }, { 3713, 3 } } }, -- Savory Turtle Stew
  [286152] = { spell = 1319313, makes = 1, mats = { { 13890, 1 }, { 3713, 1 } } }, -- Plated Armorfish
  [267341] = { spell = 1294014, makes = 1, mats = { { 249796, 3 }, { 3713, 1 } } }, -- Sweetpaw Jam
  [249870] = { spell = 1249962, makes = 1, mats = { { 8766, 1 }, { 13465, 2 } } }, -- Sage's Tea
  [249876] = { spell = 1249968, makes = 1, mats = { { 8766, 1 }, { 3713, 4 }, { 8146, 1 } } }, -- Wicked Smoothie
  [13446] = { spell = 1244436, makes = 1, mats = { { 8925, 1 }, { 3713, 3 }, { 13464, 1 } } }, -- Major Healing Potion
  [13444] = { spell = 17580, makes = 1, mats = { { 13463, 2 }, { 13467, 1 }, { 8925, 1 } } }, -- Major Mana Potion
  [3928] = { spell = 1244435, makes = 1, mats = { { 8925, 1 }, { 3713, 1 }, { 8838, 1 } } }, -- Superior Healing Potion
  [13443] = { spell = 17553, makes = 1, mats = { { 8838, 1 }, { 8839, 1 }, { 8925, 1 } } }, -- Superior Mana Potion
  [18253] = { spell = 22732, makes = 1, mats = { { 10286, 1 }, { 13464, 4 }, { 13463, 4 }, { 18256, 1 } } }, -- Major Rejuvenation Potion
  [13455] = { spell = 17570, makes = 1, mats = { { 13423, 3 }, { 10620, 1 }, { 8925, 1 } } }, -- Greater Stoneshield Potion
  [3387] = { spell = 3175, makes = 1, mats = { { 8839, 2 }, { 8845, 1 }, { 8925, 1 } } }, -- Limited Invulnerability Potion
  [5634] = { spell = 6624, makes = 1, mats = { { 6370, 2 }, { 3820, 1 }, { 3372, 1 } } }, -- Free Action Potion
  [13442] = { spell = 17552, makes = 1, mats = { { 8846, 2 }, { 8925, 1 } } }, -- Mighty Rage Potion
  [9030] = { spell = 11452, makes = 1, mats = { { 7067, 1 }, { 3821, 1 }, { 8925, 1 } } }, -- Restorative Potion
  [13462] = { spell = 17572, makes = 1, mats = { { 13467, 2 }, { 13466, 2 }, { 8925, 1 } } }, -- Purification Potion
  [3386] = { spell = 3174, makes = 1, mats = { { 1288, 1 }, { 2453, 1 }, { 3372, 1 } } }, -- Potion of Poison Cleansing
  [20002] = { spell = 24366, makes = 1, mats = { { 13463, 2 }, { 13464, 1 }, { 8925, 1 } } }, -- Greater Dreamless Sleep Potion
  [7676] = { spell = 9513, makes = 1, mats = { { 2452, 1 }, { 159, 1 } } }, -- Thistle Tea
  [250943] = { spell = 1251740, makes = 1, mats = { { 13466, 2 }, { 8839, 2 }, { 8925, 1 } } }, -- Major Frenzy Potion
  [250937] = { spell = 1251734, makes = 1, mats = { { 13463, 2 }, { 13465, 1 }, { 8925, 1 } } }, -- Major Spellblasting Potion
  [250949] = { spell = 1251747, makes = 1, mats = { { 13463, 2 }, { 8838, 1 }, { 8925, 1 } } }, -- Major Mender's Potion
  [250955] = { spell = 1251753, makes = 1, mats = { { 8846, 2 }, { 13466, 2 }, { 18256, 1 } } }, -- Potion of Beast Slaying
  [250954] = { spell = 1251752, makes = 1, mats = { { 4625, 2 }, { 3819, 2 }, { 8925, 1 } } }, -- Potion of Elemental Purging
  [250953] = { spell = 1251751, makes = 1, mats = { { 13465, 2 }, { 4625, 2 }, { 8925, 1 } } }, -- Dragonfire Potion
  [250951] = { spell = 1251749, makes = 1, mats = { { 8845, 2 }, { 3369, 2 }, { 8925, 1 } } }, -- Caustic Smog Potion
  [250950] = { spell = 1251748, makes = 1, mats = { { 8846, 3 }, { 13466, 2 }, { 8925, 1 } } }, -- Potion of Venomous Blood
  [241650] = { spell = 1231583, makes = 1, mats = { { 8925, 1 }, { 13466, 1 }, { 730, 1 } } }, -- Major Discolored Healing Potion
  [13457] = { spell = 17574, makes = 1, mats = { { 7068, 1 }, { 13463, 1 }, { 8925, 1 } } }, -- Greater Fire Protection Potion
  [13458] = { spell = 17576, makes = 1, mats = { { 7067, 1 }, { 13463, 1 }, { 8925, 1 } } }, -- Greater Nature Protection Potion
  [13459] = { spell = 17578, makes = 1, mats = { { 3824, 1 }, { 13463, 1 }, { 8925, 1 } } }, -- Greater Shadow Protection Potion
  [13456] = { spell = 17575, makes = 1, mats = { { 7070, 1 }, { 13463, 1 }, { 8925, 1 } } }, -- Greater Frost Protection Potion
  [13461] = { spell = 17577, makes = 1, mats = { { 11176, 1 }, { 13463, 1 }, { 8925, 1 } } }, -- Greater Arcane Protection Potion
  [13460] = { spell = 17579, makes = 1, mats = { { 7069, 1 }, { 13463, 1 }, { 8925, 1 } } }, -- Greater Holy Protection Potion
  [20749] = { spell = 25129, makes = 1, mats = { { 14344, 2 }, { 4625, 3 }, { 18256, 1 } } }, -- Brilliant Wizard Oil
  [20748] = { spell = 25130, makes = 1, mats = { { 14344, 2 }, { 8831, 3 }, { 18256, 1 } } }, -- Brilliant Mana Oil
  [20750] = { spell = 25128, makes = 1, mats = { { 16204, 3 }, { 4625, 2 }, { 8925, 1 } } }, -- Wizard Oil
  [20747] = { spell = 25127, makes = 1, mats = { { 11176, 1 }, { 8831, 1 }, { 8925, 1 } } }, -- Lesser Mana Oil
  [12404] = { spell = 16641, makes = 1, mats = { { 12365, 1 } } }, -- Dense Sharpening Stone
  [18262] = { spell = 22757, makes = 1, mats = { { 7067, 2 }, { 12365, 3 } } }, -- Elemental Sharpening Stone
  [12643] = { spell = 16640, makes = 1, mats = { { 12365, 1 } } }, -- Dense Weightstone
  [3829] = { spell = 3454, makes = 2, mats = { { 3358, 4 }, { 3819, 2 }, { 3372, 1 } } }, -- Frost Oil
  [3824] = { spell = 3449, makes = 2, mats = { { 3818, 4 }, { 3369, 4 }, { 3372, 1 } } }, -- Shadow Oil
  [20746] = { spell = 25126, makes = 1, mats = { { 11137, 1 }, { 17035, 2 }, { 3372, 1 } } }, -- Lesser Wizard Oil
  [20745] = { spell = 25125, makes = 1, mats = { { 11083, 1 }, { 17034, 2 }, { 3372, 1 } } }, -- Minor Mana Oil
  [20744] = { spell = 25124, makes = 1, mats = { { 10940, 1 }, { 17034, 1 }, { 3371, 1 } } }, -- Minor Wizard Oil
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
  [730] = "Murloc Eye",
  [1288] = "Large Venom Sac",
  [2452] = "Swiftthistle",
  [2453] = "Bruiseweed",
  [2692] = "Hot Spices",
  [3355] = "Wild Steelbloom",
  [3358] = "Khadgar's Whisker",
  [3369] = "Grave Moss",
  [3371] = "Empty Vial",
  [3372] = "Leaded Vial",
  [3712] = "Turtle Meat",
  [3713] = "Soothing Spices",
  [3730] = "Big Bear Meat",
  [3818] = "Fadeleaf",
  [3819] = "Wintersbite",
  [3820] = "Stranglekelp",
  [3821] = "Goldthorn",
  [3824] = "Shadow Oil",
  [4338] = "Mageweave Cloth",
  [4625] = "Firebloom",
  [5173] = "Deathweed",
  [5471] = "Stag Meat",
  [6370] = "Blackmouth Oil",
  [6371] = "Fire Oil",
  [7067] = "Elemental Earth",
  [7068] = "Elemental Fire",
  [7069] = "Elemental Air",
  [7070] = "Elemental Water",
  [8146] = "Wicked Claw",
  [8150] = "Deeprock Salt",
  [8766] = "Morning Glory Dew",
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
  [10940] = "Strange Dust",
  [11083] = "Soul Dust",
  [11137] = "Vision Dust",
  [11176] = "Dream Dust",
  [12184] = "Raptor Flesh",
  [12202] = "Tiger Meat",
  [12203] = "Red Wolf Meat",
  [12207] = "Giant Egg",
  [12208] = "Tender Wolf Meat",
  [12223] = "Meaty Bat Wing",
  [12359] = "Thorium Bar",
  [12365] = "Dense Stone",
  [13423] = "Stonescale Oil",
  [13463] = "Dreamfoil",
  [13464] = "Golden Sansam",
  [13465] = "Mountain Silversage",
  [13466] = "Plaguebloom",
  [13467] = "Icecap",
  [13468] = "Black Lotus",
  [13755] = "Raw Winter Squid",
  [13759] = "Raw Nightfin Snapper",
  [13888] = "Darkclaw Lobster",
  [13889] = "Raw Whitescale Salmon",
  [13890] = "Raw Plated Armorfish",
  [13893] = "Large Raw Mightfish",
  [14047] = "Runecloth",
  [14344] = "Large Brilliant Shard",
  [15992] = "Dense Blasting Powder",
  [16204] = "Illusion Dust",
  [17034] = "Maple Seed",
  [17035] = "Stranglethorn Seed",
  [18255] = "Runn Tum Tuber",
  [18256] = "Imbued Vial",
  [20424] = "Sandworm Meat",
  [21024] = "Chimaerok Tenderloin",
  [21153] = "Raw Greater Sagefish",
  [248821] = "Demonsage",
  [248822] = "Death Lotus",
  [248823] = "Marefoil",
  [249796] = "Hyjal Berries",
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
    { 3825, 2, C },    -- Elixir of Lesser Fortitude
    { 13445, 2, C },   -- Elixir of Greater Defense
    { 18045, 10, C },  -- Tender Wolf Steak
    { 13455, 5, O },   -- Greater Stoneshield Potion
    { 21151, 5, O },   -- Rumsey Rum Black Label
  },
  healer = {
    { 13444, 10, R },  -- Major Mana Potion
    { 250341, 2, C },  -- Greater Mageblood Elixir
    { 13931, 10, C },  -- Nightfin Soup
    { 20747, 1, C },   -- Lesser Mana Oil
    { 13511, 1, O },   -- Flask of Distilled Wisdom
    { 20520, 5, O },   -- Dark Rune
  },
  melee = {
    { 13452, 2, C },   -- Elixir of the Mongoose
    { 9206, 2, C },    -- Elixir of Greater Strength
    { 20452, 10, C },  -- Smoked Desert Dumplings
    { 12820, 2, O },   -- Winterfall Firewater
    { 3387, 2, O },    -- Limited Invulnerability Potion
  },
  caster = {
    { 13444, 5, R },   -- Major Mana Potion
    { 13454, 2, C },   -- Greater Arcane Elixir
    { 18254, 10, C },  -- Runn Tum Tuber Surprise
    { 20750, 1, C },   -- Wizard Oil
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
    caster = { { 17020, 20, R }, { 17708, 2, C } }, -- Arcane Powder, Elixir of Frost Power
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

-- (an item that is not in the game yet is on no standard list)
local function add(out, at, lines)
  for _, l in ipairs(lines or {}) do
    local id, count = l[1], l[2]
    local i = at[id]
    if count <= 0 then
      if i then out[i] = false end
      at[id] = nil
    elseif D.Live(id) then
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
  for _, l in ipairs(D.EVERYONE) do
    if D.Live(l[1]) then out[#out + 1] = { id = l[1], count = l[2], level = l[3] } end
  end
  return out
end

-- A boss's preset: { { id, count, level } }, a fresh table (empty when there is none).
-- An item that is not in the game yet is left out.
function D.Boss(place, boss)
  local out = {}
  local p = D.BOSSES[place or ""]
  for _, l in ipairs(p and p[boss or ""] or {}) do
    if D.Live(l[1]) then out[#out + 1] = { id = l[1], count = l[2], level = l[3] } end
  end
  return out
end
