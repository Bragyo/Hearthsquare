# Hearthsquare Loot Data

Vanilla dungeon and raid loot tables (bosses, chests, notable trash drops and drop chances) for the Loot Atlas in **Hearthsquare**. Hearthsquare works without this add-on; with it, the Atlas starts out complete.

## Where the data comes from

The tables are built by Hearthsquare's `tools/build-lootdata.js` from the **CMaNGOS Classic DB** (<https://github.com/cmangos/classic-db>), a community recreation of the vanilla 1.12 world. They may not match WoW: Forever exactly. Each dungeon also carries a short list of its own weapons and armor that Classic kept out of the tables for their low quality (WoW: Forever raised many of them): with it the Atlas shows such an item when players saw it drop there. Inside Hearthsquare, a drop is marked **confirmed on Forever** once you or a guildmate loots it from that boss.

The dungeons that are new in WoW: Forever (The Hall of Thanes, Ruins of Lordaeron, Excavation Site: Wetlands, City of Dalaran, The Drowned City, Krol'dok Stronghold, Alcaz Prison, Blackmaw Hold, Shaper's Terrace) are in `ForeverLoot.lua`: their bosses and the loot players saw there. So are the two new raids (The Barrow Deeps, Hyjal Summit), with their bosses as the game lists them, and four fights of The Barrow Deeps its list does not have yet; their loot fills in as players see it drop. **Data from ForeverDB.net (<https://foreverdb.net>)**, taken from the ForeverDB.net Companion by Hearthsquare's `tools/import-foreverdb/import.js`. Only facts are taken (places, bosses, items, measured chances), and only rows ForeverDB marks as seen in Forever. The chances come from few kills so far.

Since version 1.0.0 two more things come from the same source, both only what ForeverDB's players saw in WoW: Forever: the extra items the vanilla dungeon bosses drop there (in `ForeverLoot.lua`), and open-world facts in `ForeverWorld.lua` (where items drop, vendors and what they sell, rare spawns). **Data from ForeverDB.net (<https://foreverdb.net>).**

The items the game's own item data names for a boss are in `EverlookLoot.lua`, with no drop chances. They fill a new dungeon or raid before players have seen its loot. **Game data read from EverlookDB (<https://everlookdb.com>)**, taken by Hearthsquare's `tools/import-everlook/import.js`. Only item numbers, dungeon names and boss names are taken. The same file adds to every dungeon the items the game lists on a boss that no other source has; the Loot Atlas marks all of these "listed by the game".

The dungeon quests of the Loot Atlas are in `QuestData.lua`. Which quests belong to a dungeon, their levels, side, rewards, experience, money and reputation, the quests before and after them, and who gives and takes them: **game data read from EverlookDB (<https://everlookdb.com>)**; the givers of the new dungeons' quests were collected by players for EG Link and AllTheThings and are passed on by EverlookDB. The objectives and story texts of the older quests, what to bring or kill and who drops it: **CMaNGOS Classic DB**. Which quests players confirmed in WoW: Forever: **Data from ForeverDB.net (<https://foreverdb.net>)**.

Where recipes come from is in `RecipeSources.lua`. How a recipe is learned, and the vendors and drops players saw in WoW: Forever: **Data from ForeverDB.net (<https://foreverdb.net>)**. The creatures that drop it with their levels, places and chances, and the vendors of Classic: **CMaNGOS Classic DB**. The recipe items, zones and quests: **game data read from EverlookDB (<https://everlookdb.com>)**. Hearthsquare marks what only the Classic data says.

The add-on is load on demand: the game reads it only when Hearthsquare first needs it.

## How it is built

The tables are written by small scripts from the sources named above: one reads the CMaNGOS Classic DB dump and writes `LootData.lua`, the others write `ForeverLoot.lua`, `ForeverWorld.lua`, `EverlookLoot.lua`, `QuestData.lua` and `RecipeSources.lua`. The scripts are GPL v3 like this add-on. They are not needed to use it and are not in this folder: they come as a separate download, `Hearthsquare_LootData-<version>-source.zip`, from the place you got this add-on or from its author on request.

## License

This add-on is released under the **GNU General Public License v3**, the same license as the CMaNGOS Classic DB it is built from. The full text is in `LICENSE.md`. CMaNGOS contributors are listed in `CMaNGOS-AUTHORS.txt`.

`ForeverLoot.lua` and `ForeverWorld.lua` come from ForeverDB.net under the GPL v3 with an attribution term (section 7(b)): whoever passes it on keeps the line `-- Data: ForeverDB.net (https://foreverdb.net)` at the top of each file and shows **Data from ForeverDB.net (https://foreverdb.net)** where credits are listed. ForeverDB's own licence text, with that term, is `ForeverDB-LICENSE.txt`; its notice is `ForeverDB-NOTICE.txt`.

World of Warcraft content and materials are trademarks and copyrights of Blizzard Entertainment or its licensors (see `COPYRIGHT.md`). This add-on is free, non-commercial and not affiliated with Blizzard, CMaNGOS, ForeverDB.net or EverlookDB.
