// Reads from EverlookDB (https://everlookdb.com) which boss of which dungeon
// the game's own item data names for an item, and writes it into the separate
// "Hearthsquare Loot Data" add-on. It fills the dungeons that are new in
// WoW: Forever and that ForeverDB.net has no loot for yet, and adds to every
// other dungeon the items the game lists on a boss that no other source has.
//   node tools/import-everlook/import.js            (asks the site, a few small requests)
//   node tools/import-everlook/import.js --offline  (uses the copy from the last run)
// Input:  https://everlookdb.com/api/v1/query (no key; this tool stays under 4 requests a second)
// Kept:   tools/data/everlook/dungeon-items.json (not in git)
// Output: addon/Hearthsquare_LootData/EverlookLoot.lua
//
// The rules (docs/DATA_SOURCES.md):
// - Only three facts per item are taken: its number, the dungeon and the boss.
//   On EverlookDB these sit in the item's "game_client" part: they are the
//   game's own data, not something a player uploaded. No names of items, no
//   chances, no positions, nothing from the sources EverlookDB builds on.
// - EverlookDB publishes no licence for its own work, and says its tables hold
//   game data only. It is credited where Hearthsquare lists its sources:
//   "Game data read from EverlookDB (https://everlookdb.com)".
const fs = require("fs");
const path = require("path");
const RAID = require("../raid-fights.js").names; // the new raids: the creature the item data names -> its fight

const root = path.join(__dirname, "..", "..");
const KEEP = path.join(root, "tools", "data", "everlook");
const RAW = path.join(KEEP, "dungeon-items.json");
const OUT = path.join(root, "addon", "Hearthsquare_LootData", "EverlookLoot.lua");
const API = "https://everlookdb.com/api/v1/query";
const QUALITY = { uncommon: 2, rare: 3, epic: 4, legendary: 5 };

// The name table: EverlookDB's name of a place -> the game's map number and, for
// the older places, the name Hearthsquare's tables use. Wings of one dungeon
// ("Scarlet Monastery - Library", "Dire Maul (North)", "Upper Blackrock Spire")
// are one place here, as in the vanilla tables. The Atlas finds a place by its
// map number, so a name written differently never makes a second place.
// The map numbers of the nine new dungeons are the game's own (its map table).
// A place that is not in this table is written without a number and a warning is printed.
const PLACES = {
  "Ragefire Chasm": [389], "Deadmines": [36, "The Deadmines"], "Wailing Caverns": [43], "Blackfathom Deeps": [48],
  "Shadowfang Keep": [33], "Stormwind Stockades": [34, "The Stockade"], "Gnomeregan": [90], "Razorfen Kraul": [47],
  "Scarlet Monastery - Graveyard": [189, "Scarlet Monastery"], "Scarlet Monastery - Library": [189, "Scarlet Monastery"],
  "Scarlet Monastery - Armory": [189, "Scarlet Monastery"], "Scarlet Monastery - Cathedral": [189, "Scarlet Monastery"],
  "Razorfen Downs": [129], "Maraudon": [349], "Uldaman": [70], "Zul'Farrak": [209], "Blackrock Depths": [230],
  "Sunken Temple": [109, "The Temple of Atal'Hakkar"], "The Temple of Atal'hakkar": [109, "The Temple of Atal'Hakkar"],
  "Blackrock Spire": [229], "Lower Blackrock Spire": [229, "Blackrock Spire"], "Upper Blackrock Spire": [229, "Blackrock Spire"],
  "Dire Maul": [429], "Dire Maul (East)": [429, "Dire Maul"], "Dire Maul (North)": [429, "Dire Maul"], "Dire Maul (West)": [429, "Dire Maul"],
  "Scholomance": [289], "Stratholme": [329], "Onyxia's Lair": [249],
  "Hall of Thanes": [3065], "Ruins of Lordaeron": [2999], "Excavation Site: Wetlands": [2998], "City of Dalaran": [2959],
  "The Drowned City": [2970], "Krol'dok Stronghold": [3039], "Alcaz Prison": [2994], "Blackmaw Hold": [2974],
  "The Shaper's Terrace": [3001],
  // the raids new in Forever (open since 2026-12-09); EverlookDB names items in Hyjal Summit from 2026-12-12
  "The Barrow Deeps": [3052], "Barrow Deeps": [3052, "The Barrow Deeps"], "Hyjal Summit": [2981],
};
// Bosses the game's item data names differently from its own encounter list
// (the name a player sees in the fight, which ForeverDB and the vanilla tables
// use). Written under the encounter's name, so no boss is listed twice.
const BOSSES = {
  "Hall of Thanes": { "Magmatus": "Infurnus" },
  "Ruins of Lordaeron": { "The Baron": "The Butcher" },
  "City of Dalaran": { "Arcanic Enigma": "Mana Elemental" },
  "Blackrock Depths": { "Doom'rel": "Chest of The Seven" },
  "The Barrow Deeps": RAID[3052], "Barrow Deeps": RAID[3052], "Hyjal Summit": RAID[2981],
};
// Holiday items the game's item data files under a boss (Hallow's End, Winter
// Veil, Love is in the Air). The loot tables leave holiday rows out (docs/LOOT-AUDIT.md).
const HOLIDAY = { 20400: true, 21524: true, 22206: true };

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function ask(q) {
  const res = await fetch(API + "?q=" + encodeURIComponent(q), { headers: { "User-Agent": "loot-data-import" } });
  if (!res.ok) throw new Error("EverlookDB answered " + res.status + " for: " + q);
  const body = await res.json();
  if (body.error) throw new Error("EverlookDB: " + JSON.stringify(body.error));
  return body.result.rows;
}

async function pull() {
  const rows = [];
  let last = 0;
  for (;;) {
    const page = await ask('items | where instance != "" and id > ' + last + " | project id, instance, boss, quality | sort by id | take 200");
    if (!page.length) break;
    for (const r of page) rows.push(r);
    last = page[page.length - 1][0];
    if (page.length < 200) break;
    await sleep(300);
  }
  return rows;
}

function luaString(s) {
  return '"' + String(s).replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"';
}

(async () => {
  let rows, read = new Date().toISOString().slice(0, 10);
  if (process.argv.includes("--offline")) {
    const kept = JSON.parse(fs.readFileSync(RAW, "utf8"));
    rows = kept.rows;
    if (/^\d{4}-\d{2}-\d{2}$/.test(kept.read || "")) read = kept.read; // the day the site was asked
  } else {
    rows = await pull();
    fs.mkdirSync(KEEP, { recursive: true });
    fs.writeFileSync(RAW, JSON.stringify({ from: API, read, rows }));
  }
  // whole bosses the site once listed and then left out (last-seen.json): an item of
  // theirs stays as it was, until the site names the item again, wherever that is
  const named = new Set(rows.map((r) => r[0]));
  const seen = JSON.parse(fs.readFileSync(path.join(__dirname, "last-seen.json"), "utf8")).rows.filter((r) => !named.has(r[0]));
  if (seen.length) console.log(seen.length + " items kept from an earlier read (last-seen.json)");
  rows = rows.concat(seen).sort((a, b) => a[0] - b[0]);
  // dungeon -> boss -> items, each in the order of the lowest item number
  const places = new Map(), maps = new Map(), unknown = new Set();
  let kept = 0;
  for (const [id, instance, bossName, quality] of rows) {
    if (typeof id !== "number" || !instance || !bossName || !QUALITY[quality] || HOLIDAY[id]) continue;
    const known = PLACES[instance];
    if (!known) unknown.add(instance);
    const place = (known && known[1]) || instance;
    const boss = (BOSSES[instance] && BOSSES[instance][bossName]) || bossName;
    if (known) maps.set(place, known[0]);
    if (!places.has(place)) places.set(place, new Map());
    const bosses = places.get(place);
    if (!bosses.has(boss)) bosses.set(boss, []);
    if (!bosses.get(boss).includes(id)) { bosses.get(boss).push(id); kept++; }
  }
  for (const name of unknown) console.log("Not in the name table (written without a map number): " + name);
  const built = new Date().toISOString().slice(0, 10);
  const out = [
    "-- Game data read from EverlookDB (https://everlookdb.com): the dungeon and the boss the game's own item data names for an item.",
    "-- Generated by Hearthsquare's tools/import-everlook/import.js. Only item numbers, dungeon names and boss names are taken:",
    "-- no chances, no positions, nothing a player uploaded. World of Warcraft content is (c) Blizzard Entertainment.",
    "-- map = the game's map number of the place; the older places carry the name the vanilla tables use, and a",
    "-- boss the item data names differently from the game's encounter list is written under the encounter's name.",
    "-- bosses are in the order of their lowest item number; items = { itemID, ... }. Do not edit by hand.",
    "HearthsquareEverlookLoot = {",
    '  source = "EverlookDB", url = "https://everlookdb.com", read = "' + read + '", built = "' + built + '",',
    "  instances = {",
  ];
  const names = [...places.keys()].sort();
  let nBoss = 0;
  for (const name of names) {
    out.push("    { " + (maps.has(name) ? "map = " + maps.get(name) + ", " : "") + "name = " + luaString(name) + ", bosses = {");
    for (const [boss, items] of places.get(name)) {
      nBoss++;
      out.push("      { name = " + luaString(boss) + ", items = { " + items.join(",") + " } },");
    }
    out.push("    } },");
  }
  out.push("  },", "}", "");
  fs.writeFileSync(OUT, out.join("\n"));
  console.log("EverlookDB: " + names.length + " places, " + nBoss + " bosses, " + kept + " items (of " + rows.length + " rows read) -> " + path.relative(root, OUT));
})().catch((e) => { console.log(String(e.message || e)); process.exit(1); });
