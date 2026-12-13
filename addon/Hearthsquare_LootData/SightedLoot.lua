-- Loot Hearthsquare players saw drop in WoW: Forever that the other Loot Data files do not list yet.
-- Built by Hearthsquare's tools/dev/guild-sightings.js --write from the addon's own records. Items only:
-- place, boss, item number and how many players saw it; no names, no dates. World of Warcraft content is
-- (c) Blizzard Entertainment. map = the game's map number. items = { itemID, seenBy, ... }. Do not edit by hand.
-- luacheck: globals HearthsquareSightedLoot
HearthsquareSightedLoot = {
  source = "Hearthsquare",
  instances = {
    { map = 2994, name = "Alcaz Prison", bosses = {
      { trash = true, items = { 287020,1 } },
    } },
    { map = 229, name = "Blackrock Spire", bosses = {
      { name = "Gizrul the Slavener", items = { 277497,1,277500,1,277501,1 } },
      { name = "Urok Doomhowl", items = { 15867,1 } },
    } },
    { map = 349, name = "Maraudon", bosses = {
      { trash = true, items = { 249425,1 } },
    } },
    { map = 3065, name = "The Hall of Thanes", bosses = {
      { name = "Faldrim Anvilmar", items = { 279899,1 } },
      { name = "Plunder", items = { 248702,2 } },
    } },
    { map = 109, name = "The Temple of Atal'Hakkar", bosses = {
      { name = "Dreamscythe", items = { 251405,1 } },
    } },
    { map = 70, name = "Uldaman", bosses = {
      { name = "Archaedas", items = { 252868,1 } },
      { name = "Obsidian Sentinel", items = { 254038,1,254048,1,277498,1 } },
      { name = "Revelosh", items = { 251399,1,251400,1 } },
    } },
    { map = 209, name = "Zul'Farrak", bosses = {
      { name = "Hydromancer Velratha", items = { 277496,1 } },
      { name = "Nekrum Gutchewer", items = { 252846,1 } },
      { trash = true, items = { 251400,1,252843,1 } },
    } },
  },
}
