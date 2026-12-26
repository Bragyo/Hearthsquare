# Credits

## Licence
Hearthsquare is free software under the **GNU General Public License v3** (`LICENSE.md`). The separate Hearthsquare Loot Data add-on is under the same licence and carries its own notices. The name "Hearthsquare" is not part of the licence: a changed version must use another name.

## Code
All of Hearthsquare's code is original, written for this project. It uses **no third-party libraries**: messaging, compression handling, serialization, Base64 and SHA-256 are Hearthsquare's own (SHA-256 written from the published standard, FIPS 180-4).

## Sound and the game's own pictures
Sounds, item and spell icons and a few standard window pieces are World of Warcraft's own, referenced from the game while it runs (by file path, file ID or atlas name). None of them is copied or bundled. Hearthsquare's own art is listed under "Art" below.

## Data
In Hearthsquare itself, item, map, recipe and calendar facts come from the game while it runs, and its item list was read from the game by Hearthsquare's own scan. Town landmark positions were measured in game (Darkshire) or estimated by hand. Loot tables and what players saw in WoW: Forever are in the separate Hearthsquare Loot Data add-on; its three sources are named below. Nothing was taken from any other website or add-on.

## Development tools (not shipped)
- Lua 5.1 (LuaBinaries) and luacheck, for offline checks and tests.
- luaparse (Node.js), for syntax checks.

## Translations
German, French, Spanish, Russian and Brazilian Portuguese: first translations by the developer. Corrections from native speakers are welcome.

## Loot tables: CMaNGOS Classic DB
The separate **Hearthsquare Loot Data** add-on is built from the [CMaNGOS Classic DB](https://github.com/cmangos/classic-db) (GPL v3) by `tools/build-lootdata.js`. That add-on is released under the GPL v3 and carries the CMaNGOS license, copyright notice and author list. World of Warcraft content is (c) Blizzard Entertainment. The data is used non-commercially: no paid rewards programs for the data add-on.

## What players saw in WoW: Forever: ForeverDB.net
**Data from ForeverDB.net (https://foreverdb.net).** These things come from the ForeverDB.net Companion (version 0.92.7, GPL v3 with an attribution term), the first three in the Hearthsquare Loot Data add-on:
- the bosses and the loot of the nine dungeons and the two raids that are new in WoW: Forever (`ForeverLoot.lua`, written by `tools/import-foreverdb/import.js`);
- the items the bosses of the older dungeons and raids drop in Forever (the same file);
- open-world facts: where items drop, vendors and what they sell, rare spawns (`ForeverWorld.lua`, written by `tools/import-foreverdb/world.js`);
- in Hearthsquare itself, the consumables that are new or changed in Forever: their names, recipes and materials (`Raid/SupplyData.lua`).

Only facts are taken: drops ForeverDB marks as seen in Forever, and the game's own recipes; none of its code, guides, routes, scores or lists. ForeverDB's licence and notice ship beside the files as `ForeverDB-LICENSE.txt` and `ForeverDB-NOTICE.txt`.

## The game's own item data: EverlookDB
**Game data read from EverlookDB (https://everlookdb.com).** For the dungeons that are new in WoW: Forever, the Loot Atlas lists the bosses and the items the game's own item data names for them, and for the older dungeons the items it names on a boss that no other source has (`EverlookLoot.lua` in the Hearthsquare Loot Data add-on, written by `tools/import-everlook/import.js`). Only item numbers, dungeon names and boss names are taken: no drop chances, no positions, nothing players uploaded and nothing from the projects EverlookDB builds on. World of Warcraft content is (c) Blizzard Entertainment.

## Dungeon quests: EverlookDB, EG Link, AllTheThings, CMaNGOS
The Quests tab of the Loot Atlas (`QuestData.lua` in the Hearthsquare Loot Data add-on, written by `tools/build-questdata.js`) lists the quests of every dungeon. **Game data read from EverlookDB (https://everlookdb.com):** which quests the game ties to a dungeon, their levels, side, rewards, experience, money and reputation, the quests before and after them, and who gives and takes them. **Quest givers of the new Forever dungeons** were collected by players for the EG Link and AllTheThings projects and are passed on by EverlookDB; only the giver's name and zone are taken (the user's choice of 9 December 2026). **Objectives and story texts of the older quests, what to bring or kill and who drops it:** CMaNGOS Classic DB (GPL v3). **Quests confirmed in Forever:** Data from ForeverDB.net (https://foreverdb.net). **Story texts of the quests that are new in WoW: Forever** are the game's own words, read from EverlookDB (the user's choice of 12 December 2026). No text is taken from EG Link or AllTheThings. World of Warcraft content is (c) Blizzard Entertainment.

## Where recipes come from: ForeverDB.net, CMaNGOS, EverlookDB
`RecipeSources.lua` in the Hearthsquare Loot Data add-on (written by `tools/build-recipesources.js`) says where a recipe is learned. **How a recipe is learned, and the vendors and drops players saw in Forever:** Data from ForeverDB.net (https://foreverdb.net), GPL v3 with its credit. **The creatures that drop a recipe, their levels, places and chances, and the vendors of Classic:** CMaNGOS Classic DB (GPL v3). **The recipe items, zones and quests of WoW: Forever:** game data read from EverlookDB (https://everlookdb.com). World of Warcraft content is (c) Blizzard Entertainment.

## Art
All of Hearthsquare's art is original and was made for it: the window kit, the icons, the town maps, the dungeon and raid plates, and the sketches.
- **Art direction and reference library:** the creative director.
- **Generated with:** Higgsfield (GPT Image 2.6) and ChatGPT, working from that direction. Prompts never name Blizzard, the game or any artist.
- **Town maps:** cleaned versions of the reference library's cartographer plates, with the titles and faction emblems removed.
- **Third-party screenshots:** the library's screenshots from other websites were used only to check accuracy by eye. None were fed into the image model, and none ship.
- **From the game:** a few standard UI pieces (the panel button, close button, checkboxes, scrollbars, tooltips) and item and spell icons are referenced from World of Warcraft itself, never copied into the addon. The same goes for Banners over Azeroth: its world map and its moving figures are the game's own, shown by the game while it runs. World of Warcraft is (c) Blizzard Entertainment.
