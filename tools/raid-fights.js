// The fights of the two raids that are new in WoW: Forever, for both loot importers
// (import-foreverdb and import-everlook).
//
// The game's encounter list names a fight ("Council of Thorns"), the item data and the
// creature that drops the loot carry the creature's own name ("Elder Sendariel"). Loot is
// written under the fight, so a player finds it where the boss is. How each pair was
// settled, with the sources: docs/FOREVER-DATA-CHECK.md, "The newer raids".
//
// fights[map] = the fights in the order they are met. A fight the encounter list of the
//   build does not have yet is added by import-foreverdb/import.js, without a number.
// names[map]  = a creature's name (or its number, as "NPC 250081") -> its fight
const fights = {
  3052: ["Chillhowl", "Elder Tangleclaw", "Khalith the Dreadspinner", "Well of Sorrow", "Amethrax",
    "Del'lynar Songwood", "Ravus and Darlissa", "Sonya Darkhallow", "Umbrinoth"],
};
const names = {
  3052: {
    "Ravus": "Ravus and Darlissa", "Darlissa": "Ravus and Darlissa", "NPC 259906": "Ravus and Darlissa",
  },
  2981: {
    "Bandalar": "Bandalar, Summit Guardian",
    "Vaelorian": "Time-Lost Battalion", "Astraea": "Time-Lost Battalion", "Basaltus": "Time-Lost Battalion",
    "Time-Lost Battalion Controller": "Time-Lost Battalion", "NPC 250081": "Time-Lost Battalion",
    "Sylvestris Dusksong": "Sylvestris and Stormwraith", "Stormwraith": "Sylvestris and Stormwraith",
    "Anara Chillwind": "Priestess of the Eclipse",
    "Elder Minderel": "The Restoration of Ala'ro",
    "Kathris": "Kathris the Haunted",
    "Elder Sendariel": "Council of Thorns", "Mave Whisperwind": "Council of Thorns", "Lady Starsong": "Council of Thorns",
    "NPC 250085": "Council of Thorns",
    "Valdrus Blackthorne": "The Wild King",
  },
};
module.exports = { fights, names };
