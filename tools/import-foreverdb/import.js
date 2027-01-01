// Imports the dungeons and raids that are new in WoW: Forever (their bosses and the
// loot players saw there) from the ForeverDB.net Companion into the separate
// "Hearthsquare Loot Data" add-on. Also the older (vanilla) dungeons and raids:
// the drops players saw there in Forever and the game's own encounter numbers
// (the loot audit, docs/LOOT-AUDIT.md, found Forever adds new items to most
// vanilla bosses and numbers its encounters differently).
//   node tools/import-foreverdb/import.js [version]        (default 0.97.1)
// Input:  tools/data/foreverdb-companion-<version>/companion.zip, the add-on zip
//         from https://foreverdb.net (downloaded by hand, with the user's yes).
// Output: addon/Hearthsquare_LootData/ForeverLoot.lua, ForeverDB-NOTICE.txt and ForeverDB-LICENSE.txt
//
// The rules (docs/DATA_SOURCES.md):
// - Only Data/Loot.lua, Data/Dungeons.lua, Data/Raids.lua and Data/GearSources.lua are
//   read, plus LICENSE.txt and NOTICE.txt. Never a code file. From GearSources.lua only
//   the drops labelled seen in Forever in the two new raids (which item, which creature):
//   Loot.lua lags behind there. Never its scores, groups or lists. From Raids.lua only each raid's
//   map number, size and level (Loot.lua and Dungeons.lua leave them at 0 until
//   players have been inside), never its tips, abilities or wish lists.
// - The raids: a place Loot.lua marks as new and Dungeons.lua calls a raid is
//   written with raid = true. Its bosses are the game's encounter list, as for a
//   dungeon, so each new read replaces them (the lists still change after a patch).
//   A boss nobody has looted yet is written with no items; its rows come in by
//   themselves once ForeverDB's players have seen them drop. A fight the list lacks is
//   added in its place from tools/raid-fights.js, which also says whose loot is whose.
//   A drop seen from a creature goes to its fight, not to the other drops. If Raids.lua ever has
//   loot for a new raid that Loot.lua does not, a warning is printed: look before
//   taking anything from there (docs/DATA_SOURCES.md).
// - Only facts: place, levels, bosses in the game's order with the game's
//   encounter numbers, and the loot rows ForeverDB marks "f" (seen in Forever).
//   For the older places only items of uncommon quality and better (rare and
//   better for other drops), by the game's quality in Dungeons.lua's dgItems.
//   Rows marked "c" (Classic data) are left out: Hearthsquare builds those from
//   CMaNGOS itself. No guides, tips, scores or lists of theirs.
// - Licence: GPL v3 with an attribution term. Their "-- Data: ForeverDB.net"
//   line stays the first line of the file, their NOTICE.txt ships beside it,
//   and "Data from ForeverDB.net (https://foreverdb.net)" is shown in the credits.
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");
const RAID = require("../raid-fights.js");

const root = path.join(__dirname, "..", "..");
const version = process.argv[2] || "0.97.1";
const SRC = path.join(root, "tools", "data", "foreverdb-companion-" + version);
const OUT = path.join(root, "addon", "Hearthsquare_LootData");
const lua = path.join(root, "tools", "bin", "lua51", "lua5.1.exe");
const WANTED = ["ForeverDB/Data/Loot.lua", "ForeverDB/Data/Dungeons.lua", "ForeverDB/Data/Raids.lua", "ForeverDB/Data/GearSources.lua",
  "ForeverDB/LICENSE.txt", "ForeverDB/NOTICE.txt"];

const zip = path.join(SRC, "companion.zip");
if (WANTED.some((f) => !fs.existsSync(path.join(SRC, f)))) {
  if (!fs.existsSync(zip)) { console.log("Missing " + zip); process.exit(1); }
  execFileSync("unzip", ["-o", "-q", zip, ...WANTED, "-d", SRC]);
}
const lootPath = path.join(SRC, "ForeverDB", "Data", "Loot.lua");
const dungeonPath = path.join(SRC, "ForeverDB", "Data", "Dungeons.lua");
const raidsPath = path.join(SRC, "ForeverDB", "Data", "Raids.lua");
const gearPath = path.join(SRC, "ForeverDB", "Data", "GearSources.lua");

// their credit line: the first line of the file the loot comes from, kept as it is
const credit = fs.readFileSync(lootPath, "utf8").split(/\r?\n/)[0];
if (!credit.startsWith("-- Data: ForeverDB.net (https://foreverdb.net)")) {
  console.log("Loot.lua does not start with ForeverDB's credit line. Stopped: read docs/DATA_SOURCES.md.");
  process.exit(1);
}

const dump = execFileSync(lua, [path.join(__dirname, "dump.lua"), lootPath, dungeonPath, raidsPath, gearPath], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 });
// Bosses the file names in another language than English (the client of the player
// who saw them), by encounter number: the English name EverlookDB has for them.
const ENGLISH = { 3597: ["Schneekralle", "Snowtalon"] };
const english = (enc, name) => (ENGLISH[enc] && ENGLISH[enc][0] === name) ? ENGLISH[enc][1] : name;
let built = "";
const places = [], older = [], warnings = [], seenFrom = [];
let place = null, boss = null;
for (const line of dump.split(/\r?\n/)) {
  const p = line.split("\t");
  if (p[0] === "V") built = p[1] || "";
  else if (p[0] === "I") { place = { map: +p[1], min: +p[2], max: +p[3], name: p[4], raid: p[5] === "raid", size: +p[6] || 0, bosses: [] }; places.push(place); boss = null; }
  else if (p[0] === "W") warnings.push(p[3] + " (" + p[1] + "): Raids.lua has " + p[2] + " loot rows that are not Classic data, Loot.lua none. Nothing taken; see docs/DATA_SOURCES.md.");
  else if (p[0] === "S") seenFrom.push({ map: +p[1], item: +p[2], name: p[3] });
  else if (p[0] === "O") { place = { map: +p[1], name: p[2], bosses: [] }; older.push(place); boss = null; }
  else if (p[0] === "B" && place) { boss = { enc: +p[1], kills: +p[2], name: english(+p[1], p[3]), items: [] }; place.bosses.push(boss); }
  else if (p[0] === "T" && place) { boss = { trash: true, name: "Other drops", items: [] }; place.bosses.push(boss); }
  else if (p[0] === "R" && boss) {
    for (const row of p[1].split(" ")) {
      const [id, pct] = row.split(":").map(Number);
      if (Number.isInteger(id) && id > 0 && pct >= 0 && pct <= 100) boss.items.push([id, pct]);
    }
  }
}
if (!places.length) { console.log("No new dungeons found in Loot.lua. Stopped."); process.exit(1); }
if (!/^\d{4}-\d{2}-\d{2}$/.test(built)) built = "";

// The new raids: the fights in the order they are met, with the ones the encounter list
// lacks, and then the drops players saw from a creature, each under its fight.
let raidRows = 0;
for (const pl of places) {
  const order = RAID.fights[pl.map];
  if (order) {
    for (const name of order) if (!pl.bosses.some((b) => b.name === name)) pl.bosses.push({ enc: 0, kills: 0, name, items: [] });
    const at = (b) => b.trash ? 1000 : order.includes(b.name) ? order.indexOf(b.name) : 999;
    pl.bosses.sort((a, b) => at(a) - at(b)); // (a fight this list does not know stays, before the other drops)
  }
  for (const s of seenFrom.filter((x) => x.map === pl.map)) {
    const name = (RAID.names[pl.map] || {})[s.name] || s.name;
    const boss = pl.bosses.find((b) => !b.trash && b.name === name);
    if (!boss) { warnings.push(pl.name + ": " + s.name + " dropped " + s.item + " and is no fight of ours (tools/raid-fights.js). Not taken."); continue; }
    if (!boss.items.some(([id]) => id === s.item)) { boss.items.push([s.item, 0]); raidRows++; }
    for (const b of pl.bosses) if (b.trash) b.items = b.items.filter(([id]) => id !== s.item);
  }
}

const q = (s) => '"' + String(s).replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"';
const num = (n) => String(Math.round(n * 100) / 100);
const lines = [
  credit,
  "-- Hearthsquare Loot Data: the dungeons and raids that are new in WoW: Forever, their bosses and the loot players saw there.",
  "-- Generated by Hearthsquare's tools/import-foreverdb/import.js from the ForeverDB.net Companion " + version,
  "-- (its Data/Loot.lua, Dungeons.lua, Raids.lua and GearSources.lua), GPL v3 with an attribution term: their NOTICE.txt is ForeverDB-NOTICE.txt",
  "-- in this folder. Only rows ForeverDB marks as seen in Forever are taken. World of Warcraft content is (c) Blizzard Entertainment.",
  "-- items = { itemID, chance%, ... }; chance 0 = seen, chance not measured. kills = looted kills the chances were measured over.",
  "-- size = players (raids). A boss with no items: nobody has looted it yet; its bosses are the game's encounter list of this build.",
  "-- vanilla = the older dungeons and raids in the same shape: the drops players saw there in Forever (uncommon and better;",
  "-- rare and better for other drops) and enc = the encounter number the Forever client gives each boss. Not new places:",
  "-- the vanilla loot tables are LootData.lua's. Do not edit by hand.",
  "HearthsquareForeverLoot = {",
  '  source = "ForeverDB.net", url = "https://foreverdb.net", version = ' + q(version) + ", built = " + q(built) + ",",
  "  instances = {",
];
let bossCount = 0, rowCount = 0, raidCount = 0;
for (const pl of places) {
  if (pl.raid) raidCount++;
  lines.push("    { map = " + pl.map + ", name = " + q(pl.name) + ", raid = " + pl.raid + (pl.size > 0 ? ", size = " + pl.size : "") +
    ", min = " + pl.min + ", max = " + pl.max + ", bosses = {");
  for (const b of pl.bosses) {
    const items = b.items.map(([id, pct]) => id + "," + num(pct)).join(",");
    rowCount += b.items.length;
    if (b.trash) lines.push("      { name = " + q(b.name) + ", trash = true, items = { " + items + " } },");
    else {
      bossCount++;
      lines.push("      { " + (b.enc > 0 ? "enc = " + b.enc + ", " : "") + "name = " + q(b.name) + (b.kills > 0 ? ", kills = " + b.kills : "") + ", items = { " + items + " } },");
    }
  }
  lines.push("    } },");
}
lines.push("  },", "  vanilla = {");
let oldBosses = 0, oldRows = 0;
const bossLine = (b) => b.trash
  ? "      { name = " + q(b.name) + ", trash = true, items = { " + b.items.map(([id, pct]) => id + "," + num(pct)).join(",") + " } },"
  : "      { " + (b.enc > 0 ? "enc = " + b.enc + ", " : "") + "name = " + q(b.name) + (b.kills > 0 ? ", kills = " + b.kills : "") +
    ", items = { " + b.items.map(([id, pct]) => id + "," + num(pct)).join(",") + " } },";
for (const pl of older) {
  lines.push("    { map = " + pl.map + ", name = " + q(pl.name) + ", bosses = {");
  for (const b of pl.bosses) {
    if (!b.trash) oldBosses++;
    oldRows += b.items.length;
    lines.push(bossLine(b));
  }
  lines.push("    } },");
}
lines.push("  },", "}", "");
fs.mkdirSync(OUT, { recursive: true });
fs.writeFileSync(path.join(OUT, "ForeverLoot.lua"), lines.join("\n"));
fs.copyFileSync(path.join(SRC, "ForeverDB", "NOTICE.txt"), path.join(OUT, "ForeverDB-NOTICE.txt"));
// their licence text holds the attribution term (GPL v3 section 7(b)) the notice points to
fs.copyFileSync(path.join(SRC, "ForeverDB", "LICENSE.txt"), path.join(OUT, "ForeverDB-LICENSE.txt"));
for (const w of warnings) console.log("Warning: " + w);
console.log("ForeverDB " + version + ": " + (places.length - raidCount) + " dungeons and " + raidCount + " raids, " + bossCount + " bosses, " + rowCount + " loot rows; " +
  raidRows + " of them from GearSources.lua; " + older.length + " older places, " + oldBosses + " bosses, " + oldRows + " rows -> addon/Hearthsquare_LootData/ForeverLoot.lua");
