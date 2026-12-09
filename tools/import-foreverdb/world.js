// Imports open-world facts players saw in WoW: Forever from the ForeverDB.net
// Companion into the separate "Hearthsquare Loot Data" add-on: where items drop,
// vendors with where they stand and what they sell, the Merchant's Favor
// vendors, and rare spawns.
//   node tools/import-foreverdb/world.js [version]        (default 0.89.0)
// Input:  tools/data/foreverdb-companion-<version>/companion.zip (see import.js)
// Output: addon/Hearthsquare_LootData/ForeverWorld.lua (global HearthsquareForeverWorld)
//
// The rules (docs/DATA_SOURCES.md):
// - Only Data/Items.lua, Data/NPCs.lua, Data/Rares.lua and Data/Favor.lua are read
//   (through tojson.lua, which runs each in an empty environment). Never a code file.
// - Only what ForeverDB labels as seen in Forever, facts only (ids, counts, chances,
//   positions); every record keeps its source (all of it is ForeverDB's "seen in
//   Forever" part). Item names are not shipped: the game gives them at run time.
//   Creature and vendor names are shipped: the game cannot name a creature by number.
// - Their "-- Data: ForeverDB.net" line stays the first line of the file.
//
// The file's format (HearthsquareForeverWorld):
//   source, url, version, made (the day this file was made), client (the game build they read)
//   drops[item]   = { where, chance, sources, seen, players }: the creature or object
//                   it dropped from most, chance in percent (0 = not measured), how many
//                   creatures and objects drop it, drops players saw, players who saw them
//   vendors[npc]  = { name, title, uiMap, x, y, side }: side "A", "H" or "" (both)
//   stock[npc]    = { item, price, stack, limited, ... } in fours: price in copper (0 =
//                   not known), stack = how many per purchase, limited = the vendor's
//                   limited supply (0 = unlimited)
//   vendorCount[item] = how many vendors sell it, where stock keeps fewer
//   favorCurrency = the currency of the Merchant's Favor
//   favorVendors[npc] = { name, side, uiMap, x, y, profession }
//   favorStock[npc]   = { item, cost, ... } in pairs: cost in Merchant's Favor
//   rares[npc]    = { name, lv = { lo, hi }, rank, spots = { [uiMap] = "x,y;x,y" },
//                   inst = map, loot = { item, chance, ... } }: lv and rank only where
//                   players saw them (rank 1 elite, 2 rare elite, 4 rare), spots where
//                   players saw it, inst the dungeon it lives in, loot the drops players saw
//   Positions: uiMap is the game's map number, x and y are percent of that map.
const fs = require("fs");
const path = require("path");
const { execFileSync } = require("child_process");

const root = path.join(__dirname, "..", "..");
const version = process.argv[2] || "0.89.0";
const SRC = path.join(root, "tools", "data", "foreverdb-companion-" + version);
const OUT = path.join(root, "addon", "Hearthsquare_LootData", "ForeverWorld.lua");
const lua = path.join(root, "tools", "bin", "lua51", "lua5.1.exe");
const FILES = ["Items", "NPCs", "Rares", "Favor"];
const CREDIT = "-- Data: ForeverDB.net (https://foreverdb.net)";

const zip = path.join(SRC, "companion.zip");
const wanted = FILES.map((f) => "ForeverDB/Data/" + f + ".lua");
if (wanted.some((f) => !fs.existsSync(path.join(SRC, f)))) {
  if (!fs.existsSync(zip)) { console.log("Missing " + zip); process.exit(1); }
  execFileSync("unzip", ["-o", "-q", zip, ...wanted, "-d", SRC]);
}

// each file's first line must be their credit line; the one from Items.lua heads ours
let credit = "";
const data = {};
const tmp = fs.mkdtempSync(path.join(require("os").tmpdir(), "hsq-fdb-"));
for (const f of FILES) {
  const file = path.join(SRC, "ForeverDB", "Data", f + ".lua");
  const first = fs.readFileSync(file, "utf8").split(/\r?\n/)[0];
  if (!first.startsWith(CREDIT)) { console.log(f + ".lua does not start with ForeverDB's credit line. Stopped: read docs/DATA_SOURCES.md."); process.exit(1); }
  if (!credit) credit = first;
  const out = path.join(tmp, f + ".json");
  execFileSync(lua, [path.join(__dirname, "tojson.lua"), file, out], { stdio: "inherit" });
  data[f] = JSON.parse(fs.readFileSync(out, "utf8"));
}
fs.rmSync(tmp, { recursive: true, force: true });
const build = (credit.match(/build (\d+(?:\.\d+)*)/) || [])[1] || "";
const made = new Date().toISOString().slice(0, 10);

const isId = (n) => Number.isInteger(n) && n > 0;
const num = (s) => { const n = Number(s); return Number.isFinite(n) ? n : NaN; };
const pctOk = (p) => Number.isFinite(p) && p >= 0 && p <= 100;
const posOk = (x) => Number.isFinite(x) && x >= 0 && x <= 100;
const clean = (s) => String(s).replace(/[\u0000-\u001f]/g, " ").trim();

// ---------------------------------------------------------------- where items drop
// Items.lua: "...|d<source>~<chance x10>~<classic>~<sources>~<chance x100>|s<drops seen>~<players>|..."
const items = data.Items.items || {};
const drops = new Map();
const vendorSeen = new Set(); // items whose vendor facts ForeverDB saw in Forever
for (const [key, text] of Object.entries(items)) {
  const id = Number(key);
  if (!isId(id) || typeof text !== "string") continue;
  let d = null, s = null;
  for (const part of text.split("|")) {
    if (part[0] === "d") d = part.slice(1).split("~");
    else if (part[0] === "s") s = part.slice(1).split("~");
    else if (part[0] === "v") { const v = part.slice(1).split("~"); if (v[3] === "1") vendorSeen.add(id); }
  }
  if (!d || d[2] !== "0" || !d[0]) continue; // "0": seen in Forever, "1": Classic data
  const c100 = num(d[4]), c10 = num(d[1]);
  let chance = c100 > 0 ? c100 / 100 : c10 > 0 ? c10 / 10 : 0;
  if (!pctOk(chance)) chance = 0;
  const sources = Math.max(0, num(d[3]) || 0);
  const seen = s ? Math.max(0, num(s[0]) || 0) : 0, players = s ? Math.max(0, num(s[1]) || 0) : 0;
  drops.set(id, [clean(d[0]), chance, sources, seen, players]);
}

// ---------------------------------------------------------------- vendors and stock
const npcs = data.NPCs.npcs || {};
const vendors = new Map();
for (const [key, v] of Object.entries(npcs)) {
  const id = Number(key);
  if (!isId(id) || !Array.isArray(v) || v[6] !== 1) continue; // 1: seen in Forever
  const [name, title, map, x, y, side] = v;
  if (typeof name !== "string" || !isId(map) || !posOk(x) || !posOk(y)) continue;
  vendors.set(id, [clean(name), clean(title || ""), map, x, y, side === "A" || side === "H" ? side : ""]);
}
const stock = new Map();
for (const [key, list] of Object.entries(data.NPCs.sold || {})) {
  const item = Number(key);
  if (!isId(item) || !Array.isArray(list) || !vendorSeen.has(item)) continue;
  for (let k = 0; k + 3 < list.length; k += 4) {
    const [npc, price, stack, limited] = list.slice(k, k + 4);
    if (!vendors.has(npc)) continue;
    if (!stock.has(npc)) stock.set(npc, []);
    stock.get(npc).push([item, Math.max(0, price | 0), Math.max(1, stack | 0), Math.max(0, limited | 0)]);
  }
}
for (const list of stock.values()) list.sort((a, b) => a[0] - b[0]);
const vendorCount = new Map();
for (const [key, n] of Object.entries(data.NPCs.soldCount || {})) {
  const item = Number(key);
  if (isId(item) && isId(n) && vendorSeen.has(item)) vendorCount.set(item, n);
}

// ---------------------------------------------------------------- Merchant's Favor
const favor = data.Favor.favor || {};
const favorVendors = new Map(), favorStock = new Map();
for (const [key, v] of Object.entries(favor.vendors || {})) {
  const id = Number(key);
  if (!isId(id) || !Array.isArray(v)) continue;
  const [name, side, map, x, y, prof] = v;
  if (typeof name !== "string" || !isId(map) || !posOk(x) || !posOk(y)) continue;
  favorVendors.set(id, [clean(name), side === "A" || side === "H" ? side : "", map, x, y, clean(prof || "")]);
}
for (const [key, list] of Object.entries(favor.offers || {})) {
  const id = Number(key);
  if (!favorVendors.has(id) || !Array.isArray(list)) continue;
  const rows = [];
  for (let k = 0; k + 1 < list.length; k += 2) if (isId(list[k]) && Number.isFinite(list[k + 1]) && list[k + 1] >= 0) rows.push([list[k], list[k + 1]]);
  if (rows.length) favorStock.set(id, rows);
}

// ---------------------------------------------------------------- rare spawns
// name|lvLo|lvHi|lvSrc|rank|rankSrc|type|respawnLo|respawnHi|look|poolLimit|flags|spawns|seenSpots|seenInfo|loot|inst
// (s = seen in Forever, c = Classic data); loot rows "item,quality,chance,src,name~..."
const rares = new Map();
for (const [key, text] of Object.entries(data.Rares.rareRows || {})) {
  const id = Number(key);
  if (!isId(id) || typeof text !== "string") continue;
  const p = text.split("|");
  if (p.length < 17 || !p[0]) continue;
  const r = { name: clean(p[0]) };
  let seen = false;
  const lo = num(p[1]), hi = num(p[2]);
  if (p[3] === "s" && isId(lo) && isId(hi) && lo <= hi && hi <= 63) { r.lv = [lo, hi]; seen = true; }
  const rank = num(p[4]);
  if (p[5] === "s" && Number.isInteger(rank) && rank >= 0 && rank <= 4) { r.rank = rank; seen = true; }
  const spots = {};
  for (const group of (p[13] || "").split(" ").filter(Boolean)) {
    const [mapText, list] = group.split(":");
    const map = num(mapText);
    if (!isId(map) || !list) continue;
    const pts = list.split(";").map((xy) => xy.split(",").map(num)).filter(([x, y]) => posOk(x) && posOk(y));
    if (pts.length) { spots[map] = pts.map(([x, y]) => x + "," + y).join(";"); seen = true; }
  }
  if (Object.keys(spots).length) r.spots = spots;
  const loot = [];
  for (const row of (p[15] || "").split("~").filter(Boolean)) {
    const q = row.split(",");
    const item = num(q[0]), chance = num(q[2]);
    if (q[3] === "s" && isId(item) && pctOk(chance)) loot.push([item, chance]);
  }
  if (loot.length) { r.loot = loot; seen = true; }
  const inst = num(p[16]);
  if (isId(inst)) r.inst = inst;
  if (seen) rares.set(id, r);
}

// ---------------------------------------------------------------- write
const q = (s) => '"' + String(s).replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"';
const n = (x) => String(Math.round(x * 100) / 100);
const sorted = (m) => [...m.keys()].sort((a, b) => a - b);
const lines = [
  credit,
  "-- Hearthsquare Loot Data: open-world facts players saw in WoW: Forever: where items drop, vendors and what they sell,",
  "-- the Merchant's Favor vendors, and rare spawns. Generated by Hearthsquare's tools/import-foreverdb/world.js from the",
  "-- ForeverDB.net Companion " + version + " (its Data/Items.lua, NPCs.lua, Rares.lua and Favor.lua), GPL v3 with an attribution",
  "-- term: their NOTICE.txt is ForeverDB-NOTICE.txt in this folder. Only what ForeverDB marks as seen in Forever is taken.",
  "-- World of Warcraft content is (c) Blizzard Entertainment. The format is described at the top of world.js.",
  "-- Positions: uiMap = the game's map number, x and y in percent of that map. Do not edit by hand.",
  "HearthsquareForeverWorld = {",
  "  source = \"ForeverDB.net\", url = \"https://foreverdb.net\", version = " + q(version) + ", made = " + q(made) + ", client = " + q(build) + ",",
  "  drops = {",
];
// the big lists are written without spaces to keep the file small
for (const id of sorted(drops)) { const [w, c, s, seen, pl] = drops.get(id); lines.push(`[${id}]={${q(w)},${n(c)},${s},${seen},${pl}},`); }
lines.push("  },", "  vendors = {");
for (const id of sorted(vendors)) { const [nm, t, m, x, y, side] = vendors.get(id); lines.push(`[${id}]={${q(nm)},${q(t)},${m},${n(x)},${n(y)},${q(side)}},`); }
lines.push("  },", "  stock = {");
for (const id of sorted(stock)) lines.push(`[${id}]={${stock.get(id).map((r) => r.join(",")).join(",")}},`);
lines.push("  },", "  vendorCount = {");
for (const id of sorted(vendorCount)) lines.push(`[${id}]=${vendorCount.get(id)},`);
lines.push("  },", "  favorCurrency = " + (isId(favor.cur) ? favor.cur : 0) + ",", "  favorVendors = {");
for (const id of sorted(favorVendors)) { const [nm, side, m, x, y, prof] = favorVendors.get(id); lines.push(`    [${id}] = { ${q(nm)}, ${q(side)}, ${m}, ${n(x)}, ${n(y)}, ${q(prof)} },`); }
lines.push("  },", "  favorStock = {");
for (const id of sorted(favorStock)) lines.push(`    [${id}] = { ${favorStock.get(id).map((r) => r.join(",")).join(",")} },`);
lines.push("  },", "  rares = {");
for (const id of sorted(rares)) {
  const r = rares.get(id);
  const parts = ["name = " + q(r.name)];
  if (r.lv) parts.push(`lv = { ${r.lv[0]}, ${r.lv[1]} }`);
  if (r.rank !== undefined) parts.push("rank = " + r.rank);
  if (r.spots) parts.push("spots = { " + Object.keys(r.spots).map((m) => `[${m}] = ${q(r.spots[m])}`).join(", ") + " }");
  if (r.inst) parts.push("inst = " + r.inst);
  if (r.loot) parts.push("loot = { " + r.loot.map(([i, c]) => i + "," + n(c)).join(",") + " }");
  lines.push(`    [${id}] = { ${parts.join(", ")} },`);
}
lines.push("  },", "}", "");
fs.writeFileSync(OUT, lines.join("\n"));
const stockRows = [...stock.values()].reduce((a, l) => a + l.length, 0);
console.log(`ForeverDB ${version}: ${drops.size} item drop sources, ${vendors.size} vendors, ${stockRows} stock rows at ${stock.size} vendors, ` +
  `${favorVendors.size} Merchant's Favor vendors, ${rares.size} rares -> addon/Hearthsquare_LootData/ForeverWorld.lua (${fs.statSync(OUT).size} bytes)`);
