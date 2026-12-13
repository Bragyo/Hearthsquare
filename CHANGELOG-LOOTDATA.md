# Changelog of Hearthsquare Loot Data

The data add-on carries the same version number as Hearthsquare. A version that is not listed here changed nothing in the data: its store text then says so by itself (`tools/publish.config.json`, "noChange").

## 1.1.0 (2026-12-13)

### New
- **The new raids:** The Barrow Deeps and Hyjal Summit are in the Loot Atlas with their bosses, as the game lists them. Nobody has seen their loot drop yet: it fills in as you and your guild loot there, and with each data update.
- **Quest stories:** the quests that are new in WoW: Forever carry their story text now, 82 more quests, so the Quests tab tells the whole quest for them too. The text is the game's own, read from EverlookDB.
- **Hyjal Summit:** the 74 items the game lists for the raid show in the Loot Atlas under "Listed by the game" (with Hearthsquare 1.1.0). The game's item data names sources for them that are not the raid's bosses, so no boss is guessed.
- **Seen by Hearthsquare players:** 19 drops in 7 dungeons that no other source lists yet, from Hearthsquare's own loot records. Items and places only, never a name. The Loot Atlas marks them "seen by Hearthsquare players" (with Hearthsquare 1.1.0).

### Changed
- **Fresh data:** the tables are rebuilt from the ForeverDB.net Companion 0.90.1 (it was 0.89.0) in its data of 11 December, and from EverlookDB as read on 11 December: 129 more drops players saw, most of them on older bosses, and drop chances measured over more kills. The game's item data moved some items to another boss.
- **Fresh data, 12 December:** rebuilt again from the ForeverDB.net Companion 0.91.0 and from EverlookDB as read that day: 76 more drops players saw in the older dungeons (most of them in Zul'Farrak, Stratholme and Dire Maul, many now on the boss that drops them instead of under "Other drops") and 363 drop chances measured over more kills. The game's item data names three more bosses of the older dungeons (Theldren, Mor Grayhoof, Isalien).
- **Credits:** the notice of ForeverDB.net names one more of their own sources.
- **Dungeon quests:** each quest now carries the quests before and after it, what it asks of you (level, side, class, race, profession, reputation), what to bring or kill and who drops it, its story text, its reputation and the spell it teaches. Chains and reputation are game data read from EverlookDB; the texts and the things to bring or kill come from the CMaNGOS Classic DB. 470 quests in 23 dungeons (it was 463). The readme now names the quest file and its sources.

## 1.0.7 (2026-12-09)

### New
- **Dungeon quests:** the Quests tab of the Loot Atlas now lists the quests of 23 dungeons, 463 in all, with their level, side, objective, who gives them and where, where they are handed in, and their rewards, experience and money. The four new dungeons with known quests are in (Hall of Thanes, Ruins of Lordaeron, Excavation Site, City of Dalaran). The other five new dungeons have no known quests yet.

## 1.0.6 (2026-12-08)

### New
- **Older dungeons:** 45 more items on their bosses, marked "listed by the game": the items the game's own item data names for a boss and no other source had (game data read from EverlookDB).
- **Older dungeons:** 56 drops players saw in WoW: Forever now show with their chance. They are the dungeons' own weapons and armor that were too plain in Classic to be listed and that Forever made better (Rhahk'Zor's Hammer, Buzz Saw, Worn Turtle Shell Shield, the Blackened Defias and Scarlet pieces). The random world drops stay out.

### Changed
- **Fresh data:** the tables are rebuilt from the ForeverDB.net Companion 0.89.0 (it was 0.86.0) and from EverlookDB as read on 8 December. Players have run more dungeons since: 87 more drops in the Loot Atlas, most of them new Forever items on older bosses, and 458 drop chances measured over more kills.
- **The game's item data:** each place carries the game's map number, a dungeon with wings is one place, and three holiday items are left out.

## 1.0.3 (2026-12-06)

### Changed
- **Credits:** the licence text of ForeverDB.net now sits beside its notice, and the readme names every data source.
- **Loot tables:** the same as in 1.0.2. The version number follows Hearthsquare 1.0.3.
