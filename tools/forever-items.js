// What WoW: Forever changed on items of the Classic loot tables: names and quality. Read by
// tools/build-lootdata.js for ItemNames.lua, which the addon shows only until the game itself
// has loaded an item. Checked on 2027-01-01 (docs/FOREVER-DATA-CHECK.md).
// Names: the Forever client's, as ForeverDB.net has them (Data from ForeverDB.net, https://foreverdb.net, GPL v3).
// Quality: ForeverDB.net, and the same in the game data read from EverlookDB (https://everlookdb.com) for all but 9398.
const names = {
  9487: "Hi-Tech Supergun", 11922: "Blood-Etched Blade", 12709: "Pip's Skinner", 12728: "Pattern: Invulnerable Mail",
  13285: "The Blackrock Slicer", 18401: "Nostro's Compendium of Dragon Slaying", 22403: "Nacreous Shell Necklace",
  23064: "Ring of the Dreamwalker", 23067: "Ring of the Cryptstalker",
};
// rare (3) in Forever; uncommon in Classic, and Deathcharger's Reins (13335) epic
const rare = [
  872, 2280, 3078, 3191, 3230, 3456, 5192, 5195, 5196, 5197, 5199, 5200, 5970, 6226,
  6314, 6319, 6323, 6340, 6448, 6459, 6465, 6473, 6629, 6633, 6682, 6685, 6686, 6690,
  6902, 6903, 6905, 6908, 7684, 7756, 9387, 9388, 9389, 9390, 9398, 9411, 9414, 9419,
  9448, 9450, 9467, 10403, 10411, 10412, 10765, 10772, 11121, 11311, 13335, 13525, 13526, 13527,
  13528, 13530, 13531, 13532, 13533, 13535, 13537, 13538, 13539, 14145, 14147, 14148, 14149, 14150,
  14151, 17750, 17751, 18301, 18302, 18305, 18306, 18307, 18308, 18347, 18349, 18350, 18351, 18352,
  18353, 18425, 19507, 19508, 19509,
];
module.exports = { names, quality: new Map(rare.map((id) => [id, 3])) };
