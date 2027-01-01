// Builds the separate "Hearthsquare Loot Data" add-on from the CMaNGOS Classic DB
// (GPL-3.0, https://github.com/cmangos/classic-db): every vanilla dungeon and raid,
// its bosses (by the game's own encounter numbers) and what they drop, with chances,
// plus the six outdoor world bosses.
//   node tools/build-lootdata.js
// Input: tools/data/cmangos/ClassicDB.sql.gz (+ LICENSE.md, COPYRIGHT.md, AUTHORS)
// Output: addon/Hearthsquare_LootData/
const fs = require("fs");
const path = require("path");
const FOREVER = require("./forever-items.js"); // names and quality Forever changed
const zlib = require("zlib");

const SRC = path.join(__dirname, "data", "cmangos");
const OUT = path.join(__dirname, "..", "addon", "Hearthsquare_LootData");
const dumpPath = path.join(SRC, "ClassicDB.sql.gz");
if (!fs.existsSync(dumpPath)) { console.log("Missing " + dumpPath); process.exit(1); }

// Vanilla dungeons and raids by map number (English names; the addon learns other languages in game).
const MAPS = {
  389: "Ragefire Chasm", 36: "The Deadmines", 43: "Wailing Caverns", 33: "Shadowfang Keep", 34: "The Stockade",
  48: "Blackfathom Deeps", 90: "Gnomeregan", 47: "Razorfen Kraul", 189: "Scarlet Monastery", 129: "Razorfen Downs",
  70: "Uldaman", 209: "Zul'Farrak", 349: "Maraudon", 109: "The Temple of Atal'Hakkar", 230: "Blackrock Depths",
  229: "Blackrock Spire", 429: "Dire Maul", 289: "Scholomance", 329: "Stratholme",
  409: "Molten Core", 249: "Onyxia's Lair", 469: "Blackwing Lair", 309: "Zul'Gurub", 509: "Ruins of Ahn'Qiraj",
  531: "Temple of Ahn'Qiraj", 533: "Naxxramas",
};
const RAIDS = new Set([409, 249, 469, 309, 509, 531, 533]);
const WANTED = new Set(["instance_template", "instance_dungeon_encounters", "instance_encounters", "creature_template", "creature",
  "creature_loot_template", "reference_loot_template", "gameobject_template", "gameobject", "gameobject_loot_template", "item_template",
  "conditions"]);

// Fixes found by the loot audit (docs/LOOT-AUDIT.md), all by CMaNGOS creature entry.
// Bosses that are fought as a group: the encounter is credited to one creature, so the
// loot of the others is added to the same encounter (the best chance of each item wins).
const ENCOUNTER_PARTS = {
  230: [9031, 9027, 9032, 9030, 9029, 9028, 16059], // Ring of Law: the six arena bosses and Theldren
  243: [9034, 9035, 9036, 9037, 9038, 9039, 9040], // The Seven
  278: [10339], // Warchief Rend Blackhand: Gyth
  548: [6906, 6907, 6908], // The Lost Dwarves: Baelog, Eric "The Swift", Olaf
  692: [16062, 16063, 16064, 16065], // The Four Horsemen
  710: [15511, 15543, 15544], // Silithid Royalty: Lord Kri, Princess Yauj, Vem
  715: [15275, 15276], // Twin Emperors: Vek'nilash and Vek'lor
  788: [15082, 15083, 15084, 15085], // Edge of Madness: Gri'lek, Hazza'rah, Renataki, Wushoolay
  789: [11347, 11348], // High Priest Thekal: Zealot Lor'Khan and Zealot Zath
};
// Named bosses that are summoned or spawn rarely, so they stand in no spawn list of the
// place, but have loot of their own (by map).
const EXTRA_BOSSES = {
  129: [7356, 7354], // Razorfen Downs: Plaguemaw the Rotting, Ragglesnout
  70: [7023], // Uldaman: Obsidian Sentinel
  189: [6490, 6488, 6489], // Scarlet Monastery: Azshir the Sleepless, Fallen Champion, Ironspine
  429: [14354, 14506, 11467], // Dire Maul: Pusillin, Lord Hel'nurath, Tsu'zee
  229: [16042], // Blackrock Spire: Lord Valthalak
  289: [16118, 14516], // Scholomance: Kormok, Death Knight Darkreaver
  329: [11143, 11121, 11120, 14695], // Stratholme: Postmaster Malown, Black Guard Swordsmith, Crimson Hammersmith, Lord Blackwood
};
// Creatures that are summoned inside a place, so they stand in no spawn list of it. Their own
// gear counts for the `also` list only: players see it drop there in Forever.
const SUMMONED = {
  33: [4627, 3864], // Shadowfang Keep: Arugal's Voidwalker, Fel Steed
  229: [10263], // Blackrock Spire: Burning Felguard
};
// Gear of one place's creature that the CMaNGOS tables do not know at all, seen in Forever.
const SEEN_ALSO = {
  209: [12469], // Zul'Farrak: Mutilator, from Dustwraith (ForeverDB: 18 drops, 14 players)
};
// Encounter names the CMaNGOS copy of the game's table spells differently from the boss
// itself (the creature's own name is used, as the game shows it).
const NAME_FIXES = { "Ghaz'rilla": "Gahz'rilla", "Ramnstein the Gorger": "Ramstein the Gorger" };
// Reference tables shared by the whole world (the random green, blue and purple drops,
// bags, cards, potions and profession recipes every creature of a level can drop, and the
// random blues every world boss and dragon adds) are not loot of a place. They are known
// by the comment on the rows that use them.
const WORLD_REF = /World Drop|Slot Bag|Darkmoon Cards|Potion|Scourge Invasion|Classic World bosses and dragons/;
// A place's "zone drop" table (its rare items any creature there can drop) is listed once,
// under the place's other drops, not under every boss.
const ZONE_REF = /Zone Drop/;
// Rows that drop only during a holiday or event, or only under an aura (the Argent Dawn
// commission's scourgestones), are not part of a place's loot. Condition types in CMaNGOS:
// 10 aura, 12 game event, 26 holiday; -1 and -2 join two other conditions.
const SKIP_CONDITIONS = new Set([10, 12, 26]);
// An item from a world-drop table counts as this place's loot only at this chance or more.
const WORLD_ITEM_MIN = 1;
// The smallest chance (percent) for a piece of gear to count as the place's own in the `also` list.
const ALSO_MIN = 0.5;

// ---------------------------------------------------------------- SQL reading
const sql = zlib.gunzipSync(fs.readFileSync(dumpPath)).toString("utf8");
const columns = {};
const rows = {};
for (const t of WANTED) rows[t] = [];

// column names from CREATE TABLE
for (const m of sql.matchAll(/CREATE TABLE `([a-z_]+)` \(([\s\S]*?)\n\)/g)) {
  if (!WANTED.has(m[1])) continue;
  columns[m[1]] = [...m[2].matchAll(/^\s*`([A-Za-z0-9_]+)`/gm)].map((x) => x[1]);
}

function parseValues(s, i, onRow) {
  // s[i] is at the first "(" of "VALUES (...),(...);"
  const n = s.length;
  while (i < n) {
    while (s[i] !== "(") { if (s[i] === ";") return i; i++; }
    i++;
    const row = [];
    for (;;) {
      const c = s[i];
      if (c === "'") {
        let out = ""; i++;
        for (;;) {
          const ch = s[i];
          if (ch === "\\") { const e = s[i + 1]; out += e === "n" ? "\n" : e === "r" ? "" : e === "t" ? "\t" : e === "0" ? "" : e; i += 2; }
          else if (ch === "'") { if (s[i + 1] === "'") { out += "'"; i += 2; } else { i++; break; } }
          else { out += ch; i++; }
        }
        row.push(out);
      } else {
        let j = i;
        while (s[j] !== "," && s[j] !== ")") j++;
        const raw = s.slice(i, j).trim();
        row.push(raw === "NULL" ? null : Number(raw));
        i = j;
      }
      if (s[i] === ",") { i++; continue; }
      if (s[i] === ")") { i++; break; }
    }
    onRow(row);
    if (s[i] === ",") i++;
    else if (s[i] === ";") return i;
  }
  return i;
}

const insertRe = /INSERT INTO `([a-z_]+)` VALUES /g;
let m;
while ((m = insertRe.exec(sql))) {
  const t = m[1];
  if (!WANTED.has(t)) continue;
  const cols = columns[t];
  const end = parseValues(sql, insertRe.lastIndex, (r) => {
    const o = {};
    cols.forEach((c, k) => { o[c] = r[k]; });
    rows[t].push(o);
  });
  insertRe.lastIndex = end;
}
for (const t of WANTED) if (!rows[t].length) console.log("warning: no rows for " + t);

// ---------------------------------------------------------------- indexes
const items = new Map(rows.item_template.map((x) => [x.entry, x]));
const ctpl = new Map(rows.creature_template.map((x) => [x.Entry, x]));
const gotpl = new Map(rows.gameobject_template.map((x) => [x.entry, x]));
const groupBy = (list, key) => {
  const mm = new Map();
  for (const x of list) { const k = x[key]; if (!mm.has(k)) mm.set(k, []); mm.get(k).push(x); }
  return mm;
};
const creatureLoot = groupBy(rows.creature_loot_template, "entry");
const refLoot = groupBy(rows.reference_loot_template, "entry");
const goLoot = groupBy(rows.gameobject_loot_template, "entry");

// Which creatures and objects stand in each map
const creaturesInMap = new Map();
for (const c of rows.creature) {
  if (!MAPS[c.map]) continue;
  if (!creaturesInMap.has(c.map)) creaturesInMap.set(c.map, new Set());
  creaturesInMap.get(c.map).add(c.id);
}
const objectsInMap = new Map();
for (const g of rows.gameobject) {
  if (!MAPS[g.map]) continue;
  if (!objectsInMap.has(g.map)) objectsInMap.set(g.map, new Map());
  const mm = objectsInMap.get(g.map);
  mm.set(g.id, (mm.get(g.id) || 0) + 1);
}
// Reference tables the whole world shares (see WORLD_REF), and every item in them
const worldRefs = new Set();
const zoneRefs = new Set();
for (const r of [...rows.creature_loot_template, ...rows.reference_loot_template, ...rows.gameobject_loot_template]) {
  if (r.mincountOrRef < 0 && WORLD_REF.test(r.comments || "")) worldRefs.add(-r.mincountOrRef);
  if (r.mincountOrRef < 0 && ZONE_REF.test(r.comments || "")) zoneRefs.add(-r.mincountOrRef);
}
const worldItems = new Set();
(function collect(ids, depth) {
  for (const id of ids) for (const r of refLoot.get(id) || []) {
    if (r.mincountOrRef < 0) { if (depth < 6) collect([-r.mincountOrRef], depth + 1); } else worldItems.add(r.item);
  }
})(worldRefs, 0);

// Conditions that keep a row out (holidays, events, auras), also inside joined conditions
const conds = new Map(rows.conditions.map((c) => [c.condition_entry, c]));
function skipCondition(id, depth) {
  const c = conds.get(id);
  if (!c || depth > 6) return false;
  if (SKIP_CONDITIONS.has(c.type)) return true;
  if (c.type === -1 || c.type === -2) return skipCondition(c.value1, depth + 1) || skipCondition(c.value2, depth + 1);
  return false;
}

// ---------------------------------------------------------------- loot math
// Chance (0-100) each item drops from a loot template, following references, the way
// CMaNGOS rolls it: rows of a group drop one item between them (rows with chance 0 share
// what the others leave); a reference row is rolled on its own (never part of a group),
// and when it names a group, only that group of the referenced table is rolled.
function resolve(list, scale, out, depth, onlyGroup, opts) {
  if (!list || depth > 6) return;
  const use = list.filter((r) => !(r.condition_id && skipCondition(r.condition_id, 0)) &&
    (!onlyGroup || (r.groupid === onlyGroup && r.mincountOrRef >= 0)));
  const groups = new Map();
  for (const r of use) if (r.groupid > 0 && r.mincountOrRef >= 0) {
    if (!groups.has(r.groupid)) groups.set(r.groupid, { fixed: 0, zero: 0 });
    const g = groups.get(r.groupid);
    if (r.ChanceOrQuestChance === 0) g.zero++; else g.fixed += Math.abs(r.ChanceOrQuestChance);
  }
  for (const r of use) {
    let chance = Math.abs(r.ChanceOrQuestChance);
    if (r.mincountOrRef < 0) {
      const ref = -r.mincountOrRef;
      if (opts.direct || worldRefs.has(ref) || chance === 0 || (zoneRefs.has(ref) && !opts.zone)) continue;
      const rolls = Math.max(1, r.maxcount || 1);
      resolve(refLoot.get(ref), (scale * chance / 100) * rolls, out, depth + 1, r.groupid || 0, opts);
      continue;
    }
    if (r.groupid > 0 && r.ChanceOrQuestChance === 0) {
      const g = groups.get(r.groupid);
      chance = Math.max(0, 100 - g.fixed) / g.zero;
    }
    if (chance === 0) continue;
    const p = Math.min(100, scale * chance);
    out.set(r.item, Math.min(100, (out.get(r.item) || 0) + p));
  }
}

function keepItem(id, p, minQuality) {
  const it = items.get(id);
  if (!it) return false;
  if (worldItems.has(id) && p < WORLD_ITEM_MIN) return false; // a world drop copied into this table
  if (it.class === 12) return it.Quality >= 2; // quest items: only notable ones
  return it.Quality >= minQuality;
}

function lootOf(list, opts) {
  const out = new Map();
  resolve(list, 1, out, 0, 0, opts);
  return [...out].filter(([id, p]) => p > 0 && keepItem(id, p, opts.minQuality))
    .sort((a, b) => (items.get(b[0]).Quality - items.get(a[0]).Quality) || (b[1] - a[1]) || (a[0] - b[0]));
}

// Loot of several creatures as one list (best chance of each item)
function mergeLoot(lists) {
  const best = new Map();
  for (const list of lists) for (const [id, p] of list) best.set(id, Math.max(best.get(id) || 0, p));
  return [...best].sort((a, b) => (items.get(b[0]).Quality - items.get(a[0]).Quality) || (b[1] - a[1]) || (a[0] - b[0]));
}

// Who else drops an item: true when it sits in a shared (reference) table, or in the own loot
// of a creature or chest that is not one of the given ones. Used for the `also` list: gear that
// only one place's creatures carry is that place's own, whatever its quality.
const sharedItems = new Set(rows.reference_loot_template.filter((r) => r.mincountOrRef >= 0).map((r) => r.item));
const creaturesByLoot = groupBy(rows.creature_template.filter((t) => t.LootId), "LootId");
const chestsByLoot = groupBy(rows.gameobject_template.filter((g) => g.type === 3 && g.data1), "data1");
const creatureOwners = new Map(), chestOwners = new Map();
for (const r of rows.creature_loot_template) if (r.mincountOrRef >= 0) {
  if (!creatureOwners.has(r.item)) creatureOwners.set(r.item, new Set());
  for (const t of creaturesByLoot.get(r.entry) || []) creatureOwners.get(r.item).add(t.Entry);
}
for (const r of rows.gameobject_loot_template) if (r.mincountOrRef >= 0) {
  if (!chestOwners.has(r.item)) chestOwners.set(r.item, new Set());
  for (const g of chestsByLoot.get(r.entry) || []) chestOwners.get(r.item).add(g.entry);
}
function elsewhere(item, creatures, chests) {
  if (sharedItems.has(item) || worldItems.has(item)) return true;
  for (const id of creatureOwners.get(item) || []) if (!creatures.has(id)) return true;
  for (const id of chestOwners.get(item) || []) if (!chests.has(id)) return true;
  return false;
}

// ---------------------------------------------------------------- build
const encByMap = groupBy(rows.instance_dungeon_encounters.filter((e) => MAPS[e.MapId] && e.Difficulty === 0), "MapId");
const credit = new Map(rows.instance_encounters.map((e) => [e.entry, e]));
const out = [];
let bossCount = 0, itemCount = 0, alsoCount = 0;
for (const mapId of Object.keys(MAPS).map(Number)) {
  const tpl = rows.instance_template.find((x) => x.map === mapId);
  // every vanilla dungeon and raid ends at level 60; the table leaves some at 0
  const inst = { map: mapId, name: MAPS[mapId], raid: RAIDS.has(mapId), min: tpl && tpl.levelMin, max: (tpl && tpl.levelMax) || 60, bosses: [] };
  const bossCreatures = new Set();
  const encs = (encByMap.get(mapId) || []).sort((a, b) => a.EncounterIndex - b.EncounterIndex);
  const ownLoot = (id, minQuality) => { const t = ctpl.get(id); return t && t.LootId ? lootOf(creatureLoot.get(t.LootId), { minQuality }) : []; };
  for (const e of encs) {
    const c = credit.get(e.Id);
    const parts = new Set(ENCOUNTER_PARTS[e.Id] || []);
    if (c && c.creditType === 0) parts.add(c.creditEntry);
    for (const id of parts) bossCreatures.add(id);
    const loot = mergeLoot([...parts].map((id) => ownLoot(id, 2)));
    inst.bosses.push({ enc: e.Id, name: NAME_FIXES[e.EncounterName] || e.EncounterName, items: loot });
  }
  // other rare elites and named creatures with their own loot (bosses without an encounter number)
  const extras = new Set(EXTRA_BOSSES[mapId] || []);
  for (const id of creaturesInMap.get(mapId) || []) {
    const t = ctpl.get(id);
    if (t && (t.Rank === 3 || t.Rank === 2 || (t.Rank === 1 && /boss/i.test(t.ScriptName || "")))) extras.add(id);
  }
  for (const id of extras) {
    const t = ctpl.get(id);
    if (!t || bossCreatures.has(id) || !t.LootId) continue;
    const loot = ownLoot(id, 3);
    if (loot.length) { inst.bosses.push({ name: t.Name, items: loot }); bossCreatures.add(id); }
  }
  // named chests that are placed once (boss caches like the Cache of the Firelord)
  for (const [goId, count] of objectsInMap.get(mapId) || []) {
    const g = gotpl.get(goId);
    if (!g || g.type !== 3 || count > 1 || !g.data1) continue;
    const loot = lootOf(goLoot.get(g.data1), { minQuality: 3 });
    if (loot.some(([id]) => items.get(id).Quality >= 4) || loot.length >= 3) inst.bosses.push({ name: g.name, chest: true, items: loot });
  }
  // notable trash drops (rare and better; the world's shared tables are left out)
  const trash = new Map();
  for (const id of creaturesInMap.get(mapId) || []) {
    const t = ctpl.get(id);
    if (!t || bossCreatures.has(id) || !t.LootId) continue;
    for (const [item, p] of lootOf(creatureLoot.get(t.LootId), { minQuality: 3, zone: true })) {
      trash.set(item, Math.max(trash.get(item) || 0, p));
    }
  }
  const seenItems = new Set(inst.bosses.flatMap((b) => b.items.map(([id]) => id)));
  const trashList = [...trash].filter(([id]) => !seenItems.has(id)).sort((a, b) => items.get(b[0]).Quality - items.get(a[0]).Quality || b[1] - a[1]);
  if (trashList.length) inst.bosses.push({ name: "Other drops", trash: true, items: trashList });
  // The place's own gear the tables above leave out because its Classic quality is below the
  // cut (a common boss weapon, an uncommon piece only this place's creatures carry). WoW: Forever
  // raised many of these, and players see them drop there: this list lets the Atlas tell such
  // an item from a random world drop. Weapons and armor only, from the own rows of the loot of the
  // place's creatures and chests (never a shared table), at ALSO_MIN percent or more, and only
  // when nothing outside the place drops the item (see elsewhere()).
  const listed = new Set(inst.bosses.flatMap((b) => b.items.map(([id]) => id)));
  const also = new Set();
  const hereCreatures = new Set([...(creaturesInMap.get(mapId) || []), ...bossCreatures, ...(SUMMONED[mapId] || [])]);
  const hereObjects = objectsInMap.get(mapId) || new Map();
  const consider = (list) => {
    const got = new Map();
    resolve(list, 1, got, 0, 0, { direct: true }); // the table's own rows only: shared tables hold the world's random gear
    for (const [id, p] of got) {
      const it = items.get(id);
      if (it && (it.class === 2 || it.class === 4) && p >= ALSO_MIN && !listed.has(id) && !elsewhere(id, hereCreatures, hereObjects)) also.add(id);
    }
  };
  for (const id of hereCreatures) {
    const t = ctpl.get(id);
    if (t && t.LootId) consider(creatureLoot.get(t.LootId));
  }
  for (const [goId] of objectsInMap.get(mapId) || []) {
    const g = gotpl.get(goId);
    if (g && g.type === 3 && g.data1) consider(goLoot.get(g.data1));
  }
  for (const id of SEEN_ALSO[mapId] || []) if (items.has(id) && !listed.has(id)) also.add(id);
  inst.also = [...also].sort((a, b) => a - b);
  alsoCount += inst.also.length;
  inst.bosses = inst.bosses.filter((b) => b.items.length > 0 || b.enc);
  bossCount += inst.bosses.length;
  itemCount += inst.bosses.reduce((n, b) => n + b.items.length, 0);
  out.push(inst);
}
// World bosses: outdoors, so they have no map of their own. Their own loot tables only
// (rare and better); the world-drop tables every creature shares are left out.
const WORLD_BOSSES = ["Azuregos", "Lord Kazzak", "Emeriss", "Lethon", "Taerar", "Ysondre"];
const world = { name: "World bosses", raid: true, min: 60, max: 60, bosses: [] };
for (const name of WORLD_BOSSES) {
  const t = rows.creature_template.filter((x) => x.Name === name && x.LootId).sort((x, y) => y.Rank - x.Rank)[0];
  if (!t) { console.log("warning: world boss not found: " + name); continue; }
  const loot = lootOf(creatureLoot.get(t.LootId), { minQuality: 3 });
  if (loot.length) world.bosses.push({ name, items: loot });
  else console.log("warning: no loot found for world boss " + name);
}
if (world.bosses.length) {
  bossCount += world.bosses.length;
  itemCount += world.bosses.reduce((n, x) => n + x.items.length, 0);
  out.push(world);
}
out.sort((a, b) => (a.raid - b.raid) || ((a.min || 0) - (b.min || 0)) || a.name.localeCompare(b.name));

// ---------------------------------------------------------------- write the add-on
const esc = (s) => String(s).replace(/\\/g, "\\\\").replace(/"/g, '\\"');
const pct = (p) => (p >= 10 ? Math.round(p) : p >= 1 ? Math.round(p * 10) / 10 : Math.max(0.01, Math.round(p * 100) / 100));
const lines = [
  "-- Hearthsquare Loot Data: vanilla dungeon and raid loot tables.",
  "-- Generated by Hearthsquare's tools/build-lootdata.js from the CMaNGOS Classic DB",
  "-- (https://github.com/cmangos/classic-db), released under the GPL v3 (see LICENSE.md).",
  "-- World of Warcraft content is (c) Blizzard Entertainment; see COPYRIGHT.md. Non-commercial use only.",
  "-- items = { itemID, chance%, itemID, chance%, ... }. also = { itemID, ... }: the place's own weapons and armor",
  "-- that are not in its lists because their Classic quality is too low (WoW: Forever raised many of them). Do not edit by hand.",
  "HearthsquareLootData = {",
  `  source = "CMaNGOS Classic DB",`,
  `  built = "${new Date().toISOString().slice(0, 10)}",`,
  "  instances = {",
];
for (const inst of out) {
  lines.push(`    { ${inst.map ? "map = " + inst.map + ", " : ""}name = "${esc(inst.name)}", raid = ${inst.raid}, min = ${inst.min || 0}, max = ${inst.max || 0}, bosses = {`);
  for (const b of inst.bosses) {
    const flat = b.items.map(([id, p]) => `${id},${pct(p)}`).join(",");
    const extra = (b.enc ? `enc = ${b.enc}, ` : "") + (b.chest ? "chest = true, " : "") + (b.trash ? "trash = true, " : "");
    lines.push(`      { ${extra}name = "${esc(b.name)}", items = { ${flat} } },`);
  }
  lines.push("    }" + (inst.also && inst.also.length ? ", also = { " + inst.also.join(",") + " }" : "") + " },");
}
lines.push("  },", "}", "");
fs.mkdirSync(OUT, { recursive: true });
fs.writeFileSync(path.join(OUT, "LootData.lua"), lines.join("\n"));

// English name, quality and item level of every item in the loot tables above,
// so screens can show them before the game has loaded the item.
// Each entry is "quality,itemLevel,name" (the name may hold commas; it comes last).
const ids = new Set();
for (const inst of out) for (const b of inst.bosses) for (const [id] of b.items) ids.add(id);
const named = [...ids].filter((id) => items.has(id)).sort((a, b) => a - b);
const itemLines = [
  "-- Hearthsquare Loot Data: English names, quality and item level of the items in LootData.lua.",
  "-- Generated by Hearthsquare's tools/build-lootdata.js from the CMaNGOS Classic DB",
  "-- (https://github.com/cmangos/classic-db), released under the GPL v3 (see LICENSE.md).",
  "-- Names and quality that Forever changed: Data from ForeverDB.net (https://foreverdb.net), GPL v3 (tools/forever-items.js).",
  "-- World of Warcraft content is (c) Blizzard Entertainment; see COPYRIGHT.md. Non-commercial use only.",
  "-- [itemID] = \"quality,itemLevel,name\". Shown only until the game has loaded the item. Do not edit by hand.",
  "HearthsquareLootItems = {",
];
for (const id of named) {
  const it = items.get(id);
  const quality = FOREVER.quality.get(id) || it.Quality | 0;
  itemLines.push(`[${id}]="${quality},${it.ItemLevel | 0},${esc(FOREVER.names[id] || it.name)}",`);
}
itemLines.push("}", "");
fs.writeFileSync(path.join(OUT, "ItemNames.lua"), itemLines.join("\n"));
console.log(`${named.length} item names -> addon/Hearthsquare_LootData/ItemNames.lua (${fs.statSync(path.join(OUT, "ItemNames.lua")).size} bytes)`);
for (const f of ["LICENSE.md", "COPYRIGHT.md", "AUTHORS"]) fs.copyFileSync(path.join(SRC, f), path.join(OUT, f === "AUTHORS" ? "CMaNGOS-AUTHORS.txt" : f));
console.log(`${out.length} dungeons and raids, ${bossCount} bosses and chests, ${itemCount} drops, ${alsoCount} more own gear -> addon/Hearthsquare_LootData/LootData.lua`);
