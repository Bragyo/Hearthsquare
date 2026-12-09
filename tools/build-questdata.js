// Builds addon/Hearthsquare_LootData/QuestData.lua: the quests of every dungeon
// for the Quests tab of the Loot Atlas.
//   node tools/build-questdata.js
// Input:
//   tools/data/everlook/dungeon-quests.json   (node tools/import-everlook/quests.js; not in git)
//       which quests the game ties to which dungeon map, with names, levels, side,
//       rewards, experience, money, givers and enders
//   tools/data/cmangos/ClassicDB.sql.gz       (GPL v3) the objective of every Classic quest,
//       and its giver and ender where EverlookDB names none
//   tools/data/foreverdb-companion-*/ForeverDB/Data/Dungeons.lua   (GPL v3, credit)
//       the dungeon quests ForeverDB.net players confirmed in Forever: a quest it
//       confirms that EverlookDB does not tie to the dungeon is added from CMaNGOS
// Rules (docs/DUNGEON-QUESTS-PLAN.md, "Decided"):
// - dungeons only (the Atlas shows no raids); quests "done in the dungeon": the ones the
//   game ties to the dungeon's map
// - left out: the game's unused quests, holiday quests, and the level 0 "raid" copies of
//   Classic quests some dungeon maps carry
// - no quest texts but the short Classic objective; names, givers and zones in English
//   (the addon asks the game for the quest name in the player's language)
const fs = require("fs");
const path = require("path");
const zlib = require("zlib");

const root = path.join(__dirname, "..");
const RAW = path.join(root, "tools", "data", "everlook", "dungeon-quests.json");
const DUMP = path.join(root, "tools", "data", "cmangos", "ClassicDB.sql.gz");
const OUT = path.join(root, "addon", "Hearthsquare_LootData", "QuestData.lua");
for (const f of [RAW, DUMP]) if (!fs.existsSync(f)) { console.log("Missing " + f); process.exit(1); }

// the newest ForeverDB Companion on disk
const fdbDir = fs.readdirSync(path.join(root, "tools", "data")).filter((d) => /^foreverdb-companion-[\d.]+$/.test(d))
  .sort((a, b) => {
    const va = a.split("-").pop().split(".").map(Number), vb = b.split("-").pop().split(".").map(Number);
    for (let i = 0; i < 3; i++) if (va[i] !== vb[i]) return va[i] - vb[i];
    return 0;
  }).pop();
const FDB = fdbDir && path.join(root, "tools", "data", fdbDir, "ForeverDB", "Data", "Dungeons.lua");

// The dungeons, by the game's map number (raids are out of the Atlas).
const DUNGEONS = {
  389: "Ragefire Chasm", 36: "The Deadmines", 43: "Wailing Caverns", 33: "Shadowfang Keep", 34: "The Stockade",
  48: "Blackfathom Deeps", 90: "Gnomeregan", 47: "Razorfen Kraul", 189: "Scarlet Monastery", 129: "Razorfen Downs",
  70: "Uldaman", 209: "Zul'Farrak", 349: "Maraudon", 109: "The Temple of Atal'Hakkar", 230: "Blackrock Depths",
  229: "Blackrock Spire", 429: "Dire Maul", 289: "Scholomance", 329: "Stratholme",
  3065: "Hall of Thanes", 2999: "Ruins of Lordaeron", 2998: "Excavation Site", 2959: "City of Dalaran",
  3039: "The Drowned City", 2970: "Krol'dok Stronghold", 2994: "Alcaz Prison", 2974: "Blackmaw Hold", 3001: "Shaper's Terrace",
};
const CLASSES = ["Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid"];

// ---------------------------------------------------------------- CMaNGOS
const WANTED = new Set(["quest_template", "creature_template", "creature_questrelation", "creature_involvedrelation", "creature"]);
const sql = zlib.gunzipSync(fs.readFileSync(DUMP)).toString("utf8");
const columns = {}, rows = {};
for (const t of WANTED) rows[t] = [];
for (const m of sql.matchAll(/CREATE TABLE `([a-z_]+)` \(([\s\S]*?)\n\)/g)) {
  if (WANTED.has(m[1])) columns[m[1]] = [...m[2].matchAll(/^\s*`([A-Za-z0-9_]+)`/gm)].map((x) => x[1]);
}
function parseValues(s, i, onRow) {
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
  insertRe.lastIndex = parseValues(sql, insertRe.lastIndex, (r) => { const o = {}; cols.forEach((c, k) => { o[c] = r[k]; }); rows[t].push(o); });
}
for (const t of WANTED) if (!rows[t].length) { console.log("No rows for " + t + " in the CMaNGOS dump"); process.exit(1); }
const cmQuest = new Map(rows.quest_template.map((q) => [q.entry, q]));
const cmNpc = new Map(rows.creature_template.map((c) => [c.Entry, c]));
const firstOf = (list) => { const out = new Map(); for (const r of list) if (!out.has(r.quest)) out.set(r.quest, r.id); return out; };
const cmGiver = firstOf(rows.creature_questrelation), cmEnder = firstOf(rows.creature_involvedrelation);
const cmSpawnMap = new Map();
for (const c of rows.creature) if (!cmSpawnMap.has(c.id)) cmSpawnMap.set(c.id, c.map);

// ---------------------------------------------------------------- EverlookDB and ForeverDB
const raw = JSON.parse(fs.readFileSync(RAW, "utf8"));
const npcs = new Map(raw.npcs.map((n) => [n.id, n]));
const confirmed = {};
if (FDB && fs.existsSync(FDB)) {
  const dg = fs.readFileSync(FDB, "utf8");
  for (const mm of dg.matchAll(/^\[(\d+)\]=\{n="[^"]*"[^\n]*?,q="([\d ]*)"/gm)) confirmed[mm[1]] = new Set(mm[2].split(" ").filter(Boolean).map(Number));
}

function skip(q) {
  if (q.internal || q.event === "yes") return true;
  if (!q.name || /^[<\[]/.test(q.name)) return true;
  // no level: the game's unused quests and the level 0 "raid" copies of Classic quests
  if (!(q.level > 0)) return true;
  return false;
}
// "both" / "alliance" / "horde" -> nil, "A", "H"
const SIDE = { alliance: "A", horde: "H" };
function classesOf(text) {
  if (!text) return null;
  const out = CLASSES.filter((c) => new RegExp("\\b" + c + "\\b", "i").test(text)).map((c) => c.toUpperCase());
  return out.length ? out : null;
}
function ids(text) {
  return String(text || "").split(/[ ,]+/).map(Number).filter((x) => Number.isInteger(x) && x > 0);
}
function npcName(id, fallback) {
  const n = npcs.get(id);
  if (n && n.name) return n.name;
  const c = cmNpc.get(id);
  return (c && c.Name) || fallback || null;
}
function npcZone(id, map) {
  const n = npcs.get(id);
  if (n && n.zone) return n.zone;
  if (cmSpawnMap.get(id) === Number(map)) return DUNGEONS[map];
  return null;
}
// a Classic objective: one line, with the game's own placeholders kept for the addon
function objective(id) {
  const q = cmQuest.get(id);
  const o = q && q.Objectives ? q.Objectives.replace(/\s+/g, " ").trim() : "";
  return o && o.length <= 400 ? o : null;
}
function fromCmangos(id, map) {
  const q = cmQuest.get(id);
  if (!q) return null;
  const races = q.RequiredRaces || 0;
  const ALLIANCE = 1 | 4 | 8 | 64, HORDE = 2 | 16 | 32 | 128;
  const side = races && !(races & HORDE) ? "alliance" : races && !(races & ALLIANCE) ? "horde" : "both";
  return {
    id, name: q.Title, level: q.QuestLevel, reqlevel: q.MinLevel, faction: side, type: q.Type === 81 ? "dungeon" : "normal",
    giver_id: cmGiver.get(id) || 0, ender_id: cmEnder.get(id) || 0, start_item: q.SrcItemId || 0, xp: 0, money: Math.max(0, q.RewOrReqMoney || 0),
    reward_ids: [1, 2, 3, 4].map((k) => q["RewItemId" + k]).filter((x) => x > 0).join(","),
    choice_ids: [1, 2, 3, 4, 5, 6].map((k) => q["RewChoiceItemId" + k]).filter((x) => x > 0).join(","),
    class: "", instance_map: Number(map), from: "cmangos",
  };
}

// ---------------------------------------------------------------- per dungeon
const places = {};
const report = [];
const left = { internal: 0, event: 0, nolevel: 0 };
for (const q of raw.quests) {
  const map = q.instance_map;
  if (!DUNGEONS[map]) continue;
  if (skip(q)) { if (q.internal) left.internal++; else if (q.event === "yes") left.event++; else left.nolevel++; continue; }
  (places[map] = places[map] || new Map()).set(q.id, q);
}
let added = 0;
for (const [map, set] of Object.entries(confirmed)) {
  if (!DUNGEONS[map]) continue;
  for (const id of set) {
    const list = (places[map] = places[map] || new Map());
    if (list.has(id)) continue;
    const q = fromCmangos(id, map);
    if (q) { list.set(id, q); added++; }
    else report.push("ForeverDB confirms quest " + id + " in " + DUNGEONS[map] + ", but no source has its facts");
  }
}

const luaStr = (s) => '"' + String(s).replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/\n/g, "\\n") + '"';
const out = [];
let total = 0, withGiver = 0, withObjective = 0;
const counts = [];
for (const map of Object.keys(DUNGEONS).map(Number).sort((a, b) => a - b)) {
  const list = places[map] ? [...places[map].values()] : [];
  if (!list.length) { counts.push(DUNGEONS[map] + " 0"); continue; }
  list.sort((a, b) => (a.reqlevel || a.level || 0) - (b.reqlevel || b.level || 0) || (a.level || 0) - (b.level || 0) || a.id - b.id);
  const lines = [];
  for (const q of list) {
    const f = ["id = " + q.id, "t = " + luaStr(q.name)];
    if (q.level > 0) f.push("l = " + q.level);
    if (q.reqlevel > 0) f.push("m = " + q.reqlevel);
    if (SIDE[q.faction]) f.push('s = "' + SIDE[q.faction] + '"');
    const cls = classesOf(q.class);
    if (cls) f.push("cl = { " + cls.map((c) => '"' + c + '"').join(", ") + " }");
    const giverId = q.giver_id > 0 ? q.giver_id : cmGiver.get(q.id) || 0;
    const enderId = q.ender_id > 0 ? q.ender_id : cmEnder.get(q.id) || 0;
    const giver = giverId ? npcName(giverId, q.giver) : null;
    if (giver) {
      withGiver++;
      f.push("g = " + luaStr(giver));
      const gz = npcZone(giverId, map);
      if (gz) f.push("gz = " + luaStr(gz));
    }
    if (q.start_item > 0) f.push("si = " + q.start_item);
    const ender = enderId ? npcName(enderId) : null;
    if (ender) {
      f.push("e = " + luaStr(ender));
      const ez = npcZone(enderId, map);
      if (ez) f.push("ez = " + luaStr(ez));
    }
    const o = objective(q.id);
    if (o) { withObjective++; f.push("o = " + luaStr(o)); }
    const rew = ids(q.reward_ids), ch = ids(q.choice_ids);
    if (rew.length) f.push("r = { " + rew.join(", ") + " }");
    if (ch.length) f.push("ch = { " + ch.join(", ") + " }");
    if (q.xp > 0) f.push("xp = " + q.xp);
    if (q.money > 0) f.push("c = " + q.money);
    lines.push("      { " + f.join(", ") + " },");
    total++;
  }
  counts.push(DUNGEONS[map] + " " + list.length);
  out.push("    [" + map + "] = { -- " + DUNGEONS[map] + "\n" + lines.join("\n") + "\n    },");
}

const today = new Date().toISOString().slice(0, 10);
const head = [
  "-- Dungeon quests for Hearthsquare's Loot Atlas (the Quests tab). Generated by tools/build-questdata.js; do not edit by hand.",
  "-- Which quests belong to a dungeon, their levels, side, rewards, experience, money, givers and enders: game data read from",
  "-- EverlookDB (https://everlookdb.com); quest givers of the new Forever dungeons as players collected them (EG Link, AllTheThings),",
  "-- passed on by EverlookDB. Objectives, and the facts of quests EverlookDB lacks: CMaNGOS Classic DB (GPL v3).",
  "-- Quests confirmed in Forever: Data from ForeverDB.net (https://foreverdb.net). World of Warcraft content is (c) Blizzard Entertainment.",
  "-- places[map] = { { id, t = name (English), l = level, m = from level, s = \"A\"/\"H\" (nil: both), cl = classes,",
  "--   g = giver, gz = giver's zone, si = item that starts it, e = ender, ez = ender's zone, o = objective (Classic),",
  "--   r = rewards, ch = choose one, xp = experience, c = money in copper }, ... }",
  "HearthsquareQuestData = {",
  '  source = "EverlookDB, CMaNGOS, ForeverDB.net", read = "' + (raw.read || today) + '", built = "' + today + '",',
  "  places = {",
];
fs.writeFileSync(OUT, head.join("\n") + "\n" + out.join("\n") + "\n  },\n}\n");
console.log("Quest data: " + total + " quests in " + out.length + " dungeons (" + withGiver + " with a giver, " + withObjective + " with an objective; " + added + " added from ForeverDB's confirmations).");
console.log("Left out: " + left.internal + " unused, " + left.event + " holiday, " + left.nolevel + " with no level (unused, and the level 0 raid copies).");
console.log(counts.join(", "));
for (const r of report) console.log(r);
