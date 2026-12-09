# Changelog of Hearthsquare Loot Data

The data add-on carries the same version number as Hearthsquare. A version that is not listed here changed nothing in the data: its store text then says so by itself (`tools/publish.config.json`, "noChange").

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
