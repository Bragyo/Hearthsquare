// Builds addon/Hearthsquare_LootData/QuestData.lua: the quests of every dungeon
// for the Quests tab of the Loot Atlas.
//   node tools/build-questdata.js
// Input:
//   tools/data/everlook/dungeon-quests.json   (node tools/import-everlook/quests.js; not in git)
//       which quests the game ties to which dungeon map, with names, levels, side,
//       rewards, experience, money, reputation, givers and enders, the quest before
//       and after each one, and the quests of their chains
//   tools/data/cmangos/ClassicDB.sql.gz       (GPL v3) for every Classic quest: its objective
//       and its story text, what to bring or kill and who drops it, the profession,
//       reputation or money it needs, and its giver and ender where EverlookDB names none
//   tools/data/foreverdb-companion-*/ForeverDB/Data/Dungeons.lua   (GPL v3, credit)
//       the dungeon quests ForeverDB.net players confirmed in Forever: a quest it
//       confirms that EverlookDB does not tie to the dungeon is added from CMaNGOS
// Rules (docs/DUNGEON-QUESTS-PLAN.md, "Decided" under Part C and Part D):
// - dungeons only (the Atlas shows no raids); quests "done in the dungeon": the ones the
//   game ties to the dungeon's map
// - left out: the game's unused quests, holiday quests, and the level 0 "raid" copies of
//   Classic quests some dungeon maps carry
// - texts: the Classic objective and the Classic story text (CMaNGOS). No text is taken
//   from EverlookDB unless its copy was read with --texts (the user's call, Part D,
//   question 5). Names, givers and zones are in English (the addon asks the game for the
//   quest name in the player's language).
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
  2970: "The Drowned City", 3039: "Krol'dok Stronghold", 2994: "Alcaz Prison", 2974: "Blackmaw Hold", 3001: "Shaper's Terrace",
};
const CLASSES = ["Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid"];
const NOT_REWARDS = new Set([10662]); // Filled Egg of Hakkar: the item The God Hakkar asks for
const STORY_MAX = 600;   // a Classic story text is at most 511 letters; anything longer is not one
const SOURCES_MAX = 3;   // "from A, B or C": an item more creatures than this drop names nobody
const CHAIN_MAX = 60;    // quests before one quest, at most (the longest real chain is 28)
// Factions the reputation texts name that no Classic quest pairs with a number by itself.
const FACTION_IDS = { "Booty Bay": 21, "Bloodsail Buccaneers": 87, "Wildhammer Clan": 471, "Horde": 67, "Alliance": 469, "Everlook": 577, "Thorium Brotherhood": 59, "Timbermaw Hold": 576 };

// ---------------------------------------------------------------- CMaNGOS
const WANTED = new Set(["quest_template", "creature_template", "creature_questrelation", "creature_involvedrelation", "creature",
  "gameobject_template", "gameobject_questrelation", "gameobject_involvedrelation", "gameobject", "creature_loot_template", "gameobject_loot_template"]);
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
const cmObject = new Map(rows.gameobject_template.map((g) => [g.entry, g]));
const firstOf = (list) => { const out = new Map(); for (const r of list) if (!out.has(r.quest)) out.set(r.quest, r.id); return out; };
const cmGiver = firstOf(rows.creature_questrelation), cmEnder = firstOf(rows.creature_involvedrelation);
const cmObjGiver = firstOf(rows.gameobject_questrelation), cmObjEnder = firstOf(rows.gameobject_involvedrelation);
const cmSpawnMap = new Map(), cmObjSpawnMap = new Map();
for (const c of rows.creature) if (!cmSpawnMap.has(c.id)) cmSpawnMap.set(c.id, c.map);
for (const g of rows.gameobject) if (!cmObjSpawnMap.has(g.id)) cmObjSpawnMap.set(g.id, g.map);
// who drops an item: the creatures and chests whose loot holds it
const dropsFrom = new Map();
{
  const owners = (list, key, nameKey, ok) => {
    const out = new Map();
    for (const x of list) if (x[key] && (!ok || ok(x))) { if (!out.has(x[key])) out.set(x[key], new Set()); out.get(x[key]).add(x[nameKey]); }
    return out;
  };
  const byLoot = owners(rows.creature_template, "LootId", "Name");
  const byChest = owners(rows.gameobject_template, "data1", "name", (g) => g.type === 3);
  const add = (item, name) => { if (!name) return; if (!dropsFrom.has(item)) dropsFrom.set(item, new Set()); dropsFrom.get(item).add(name); };
  for (const l of rows.creature_loot_template) for (const n of byLoot.get(l.entry) || []) add(l.item, n);
  for (const l of rows.gameobject_loot_template) for (const n of byChest.get(l.entry) || []) add(l.item, n);
}
// "Edwin VanCleef" / "A, B, C" / null (nobody, or too many to name)
function sourceOf(item) {
  const set = dropsFrom.get(item);
  if (!set || !set.size || set.size > SOURCES_MAX) return null;
  return [...set].sort().join(", ");
}

// ---------------------------------------------------------------- EverlookDB and ForeverDB
const raw = JSON.parse(fs.readFileSync(RAW, "utf8"));
const npcs = new Map(raw.npcs.map((n) => [n.id, n]));
const evAll = new Map();                      // every quest of the copy: the dungeons' and their chains'
for (const q of raw.chain || []) evAll.set(q.id, q);
for (const q of raw.quests) evAll.set(q.id, q);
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
// The classes a quest is for: EverlookDB's words, else Classic's (the class bits, or the quest's own
// sort: a class quest is filed under its class). EverlookDB leaves many class quests without a class.
const CLASS_BITS = [[1, "WARRIOR"], [2, "PALADIN"], [4, "HUNTER"], [8, "ROGUE"], [16, "PRIEST"], [64, "SHAMAN"], [128, "MAGE"], [256, "WARLOCK"], [1024, "DRUID"]];
const CLASS_SORT = { 61: "WARLOCK", 81: "WARRIOR", 82: "SHAMAN", 141: "PALADIN", 161: "MAGE", 162: "ROGUE", 261: "HUNTER", 262: "PRIEST", 263: "DRUID" };
let classFromClassic = 0;
function classList(q) {
  const said = classesOf(q.class);
  if (said) return said;
  const c = cmQuest.get(q.id);
  if (!c) return null;
  const bits = c.RequiredClasses || 0;
  const every = CLASS_BITS.reduce((a, b) => a | b[0], 0);
  let out = null;
  if (bits && (bits & every) !== every) out = CLASS_BITS.filter((b) => bits & b[0]).map((b) => b[1]);
  if ((!out || !out.length) && c.ZoneOrSort < 0 && CLASS_SORT[-c.ZoneOrSort]) out = [CLASS_SORT[-c.ZoneOrSort]];
  if (out && out.length) { classFromClassic++; return out; }
  return null;
}
function racesOf(text) {
  const out = String(text || "").split(/,\s*/).map((x) => x.trim()).filter(Boolean);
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
  if (map && cmSpawnMap.get(id) === Number(map)) return DUNGEONS[map];
  return null;
}
// Who gives (or takes) a quest: a person, else the thing it starts at (a poster, a chest).
function starter(q, map, idKey, cmPerson, cmThing) {
  const id = q[idKey] > 0 ? q[idKey] : cmPerson.get(q.id) || 0;
  const name = id ? npcName(id, idKey === "giver_id" ? q.giver : null) : null;
  if (name) return { name, zone: npcZone(id, map) };
  const thing = cmThing.get(q.id);
  const o = thing && cmObject.get(thing);
  if (o && o.name) return { name: o.name, zone: map && cmObjSpawnMap.get(thing) === Number(map) ? DUNGEONS[map] : null };
  return null;
}
const oneLine = (s) => String(s || "").replace(/[ \t]+/g, " ").replace(/\s*\n\s*/g, "$B").trim();
// a Classic objective: one line, with the game's own placeholders kept for the addon
function objective(id) {
  const q = cmQuest.get(id);
  const o = q && q.Objectives ? q.Objectives.replace(/\s+/g, " ").trim() : "";
  return o && o.length <= 400 ? o : null;
}
// The story: the giver's words. Classic's from CMaNGOS; EverlookDB's only from a copy read with --texts.
function story(q) {
  const c = cmQuest.get(q.id);
  let d = c && c.Details ? oneLine(c.Details) : "";
  if (!d && raw.texts && q.description) d = oneLine(String(q.description).replace(/\r/g, "").replace(/\{class\}/g, "$C").replace(/\{race\}/g, "$R").replace(/\{name\}/g, "$N"));
  return d && d.length <= STORY_MAX ? d : null;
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
    previous: q.PrevQuestId > 0 ? String(q.PrevQuestId) : "", next: q.NextQuestInChain > 0 ? String(q.NextQuestInChain) : "",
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
    // a holiday or unused quest stays out, whoever confirms it
    const known = evAll.get(id);
    if (known && (known.internal || known.event === "yes")) continue;
    const q = fromCmangos(id, map);
    if (q) { list.set(id, q); added++; if (!evAll.has(id)) evAll.set(id, q); }
    else report.push("ForeverDB confirms quest " + id + " in " + DUNGEONS[map] + ", but no source has its facts");
  }
}
const shipped = new Set();
for (const list of Object.values(places)) for (const id of list.keys()) shipped.add(id);

// ---------------------------------------------------------------- chains
// The quest in the copy, or a Classic one EverlookDB did not hand over (from CMaNGOS).
function questOf(id) {
  if (evAll.has(id)) return evAll.get(id);
  const q = fromCmangos(id, 0);
  if (q) evAll.set(id, q);
  return q;
}
// The quests straight before a quest. EverlookDB's, else Classic's.
function parents(q) {
  let p = ids(q.previous);
  if (!p.length) { const c = cmQuest.get(q.id); if (c && c.PrevQuestId > 0) p = [c.PrevQuestId]; }
  p = p.filter((id) => id !== q.id && questOf(id) && !/^[<\[]/.test(questOf(id).name || "<"));
  if (p.length < 2) return p;
  // several: one that is already an ancestor of another is said twice; keep the nearest ones
  const anc = (id, seen) => { const out = seen || new Set(); for (const x of parentsOf(id)) if (!out.has(x)) { out.add(x); anc(x, out); } return out; };
  const far = new Set();
  for (const id of p) for (const x of anc(id)) far.add(x);
  return p.filter((id) => !far.has(id));
}
const parentMemo = new Map();
function parentsOf(id) {
  if (!parentMemo.has(id)) { parentMemo.set(id, []); parentMemo.set(id, parents(questOf(id))); }
  return parentMemo.get(id);
}
function followers(q) {
  let n = ids(q.next);
  if (!n.length) { const c = cmQuest.get(q.id); if (c && c.NextQuestInChain > 0) n = [c.NextQuestInChain]; }
  return n.filter((id) => id !== q.id && questOf(id) && !skipName(questOf(id)));
}
function skipName(q) { return !q.name || /^[<\[]/.test(q.name) || q.internal; }
// every quest a page may have to name: all the ones before a shipped quest, and the next ones
const named = new Set();
function walkBack(id, depth) {
  if (depth > CHAIN_MAX) return;
  for (const p of parentsOf(id)) if (!named.has(p)) { named.add(p); walkBack(p, depth + 1); }
}
for (const id of shipped) walkBack(id, 0);
// a quest that only follows a dungeon quest is named, no more: its own "before" list would point
// at quests the page never shows
const onlyAfter = new Set();
for (const id of shipped) for (const n of followers(questOf(id))) if (!named.has(n) && !shipped.has(n)) onlyAfter.add(n);
for (const n of onlyAfter) named.add(n);
for (const id of shipped) named.delete(id);

// ---------------------------------------------------------------- reputation
// "Stormwind +200, Ironforge +50" -> [["Stormwind", 200], ...] (said once each)
function repList(text) {
  const out = [], seen = new Set();
  for (const part of String(text || "").split(/,\s*/)) {
    const mm = part.match(/^(.+?) ([+-]?\d+)$/);
    if (!mm) continue;
    const key = mm[1] + mm[2];
    if (!seen.has(key)) { seen.add(key); out.push([mm[1], Number(mm[2])]); }
  }
  return out;
}
// The game's number of a faction, learned where one quest names one faction in both sources.
const factionId = Object.assign({}, FACTION_IDS);
{
  const votes = {};
  for (const q of evAll.values()) {
    const c = cmQuest.get(q.id);
    if (!c || !q.reputation) continue;
    const names = [...new Set(repList(q.reputation).map((r) => r[0]))];
    const nums = [...new Set([1, 2, 3, 4, 5].map((k) => c["RewRepFaction" + k]).filter(Boolean))];
    if (names.length === 1 && nums.length === 1) { const v = (votes[names[0]] = votes[names[0]] || {}); v[nums[0]] = (v[nums[0]] || 0) + 1; }
  }
  for (const [name, v] of Object.entries(votes)) {
    const best = Object.entries(v).sort((a, b) => b[1] - a[1]);
    if (best.length === 1 || best[0][1] >= 3 * best[1][1]) factionId[name] = Number(best[0][0]);
  }
}
const factionName = {};
for (const [name, id] of Object.entries(factionId)) factionName[id] = name;

// ---------------------------------------------------------------- writing
const luaStr = (s) => '"' + String(s).replace(/\\/g, "\\\\").replace(/"/g, '\\"').replace(/\n/g, "\\n") + '"';
const luaList = (list) => "{ " + list.join(", ") + " }";

// What a quest's page and a chain step both show: name, side, classes, races, giver, what starts it, the quests before it.
function commonFields(q, map, noBefore) {
  const f = ["t = " + luaStr(q.name)];
  if (SIDE[q.faction]) f.push('s = "' + SIDE[q.faction] + '"');
  const cls = classList(q);
  if (cls) f.push("cl = " + luaList(cls.map((c) => '"' + c + '"')));
  const races = racesOf(q.race);
  if (races) f.push("rc = " + luaList(races.map(luaStr)));
  const giver = starter(q, map, "giver_id", cmGiver, cmObjGiver);
  if (giver) {
    f.push("g = " + luaStr(giver.name));
    if (giver.zone) f.push("gz = " + luaStr(giver.zone));
  }
  if (q.start_item > 0) {
    f.push("si = " + q.start_item);
    const from = sourceOf(q.start_item);
    if (from) f.push("sif = " + luaStr(from));
  }
  const p = noBefore ? [] : parentsOf(q.id);
  if (p.length === 1) f.push("p = " + p[0]);
  else if (p.length > 1) f.push("p = " + luaList(p));
  return { f, giver };
}

const out = [];
let total = 0, withGiver = 0, withObjective = 0, withStory = 0, withChain = 0, withNeeds = 0, withRep = 0;
const counts = [];
for (const map of Object.keys(DUNGEONS).map(Number).sort((a, b) => a - b)) {
  const list = places[map] ? [...places[map].values()] : [];
  if (!list.length) { counts.push(DUNGEONS[map] + " 0"); continue; }
  list.sort((a, b) => (a.reqlevel || a.level || 0) - (b.reqlevel || b.level || 0) || (a.level || 0) - (b.level || 0) || a.id - b.id);
  const lines = [];
  for (const q of list) {
    const c = cmQuest.get(q.id);
    const { f: common, giver } = commonFields(q, map);
    const f = ["id = " + q.id, common[0]];
    if (q.level > 0) f.push("l = " + q.level);
    if (q.reqlevel > 0) f.push("m = " + q.reqlevel);
    f.push(...common.slice(1));
    if (giver) withGiver++;
    if (parentsOf(q.id).length) withChain++;
    const next = followers(q);
    if (next.length) f.push("n = " + luaList(next));
    if (q.steps > 1 && q.step > 0 && q.steps >= q.step) f.push("st = " + q.steps);
    if (q.repeat && q.repeat !== "no") f.push("rpt = true");
    // what it needs beyond level, side and class: a profession, a standing, money
    if (c && c.RequiredSkill > 0) f.push("sk = " + luaList([c.RequiredSkill, c.RequiredSkillValue || 1]));
    const needRep = repList(q.req_rep)[0] || (c && c.RequiredMinRepFaction > 0 && factionName[c.RequiredMinRepFaction] ? [factionName[c.RequiredMinRepFaction], c.RequiredMinRepValue || 0] : null);
    if (needRep) f.push("rr = " + luaList([luaStr(needRep[0]), needRep[1]].concat(factionId[needRep[0]] ? [factionId[needRep[0]]] : [])));
    if (c && c.RewOrReqMoney < 0) f.push("cost = " + (-c.RewOrReqMoney));
    const ender = starter(q, map, "ender_id", cmEnder, cmObjEnder);
    if (ender) {
      f.push("e = " + luaStr(ender.name));
      if (ender.zone) f.push("ez = " + luaStr(ender.zone));
    }
    const o = objective(q.id);
    if (o) { withObjective++; f.push("o = " + luaStr(o)); }
    // what to bring and what to kill (Classic)
    if (c) {
      const items = [], kills = [];
      for (const k of [1, 2, 3, 4]) {
        const item = c["ReqItemId" + k];
        if (item > 0) {
          const from = sourceOf(item);
          items.push(luaList([item, c["ReqItemCount" + k] || 1].concat(from ? [luaStr(from)] : [])));
        }
        const who = c["ReqCreatureOrGOId" + k];
        if (who) {
          const said = (c["ObjectiveText" + k] || "").trim();
          const name = said || (who > 0 ? (cmNpc.get(who) || {}).Name : (cmObject.get(-who) || {}).name);
          if (name) kills.push(luaList([luaStr(name), c["ReqCreatureOrGOCount" + k] || 1]));
        }
      }
      if (items.length) f.push("ni = " + luaList(items));
      if (kills.length) f.push("nk = " + luaList(kills));
      if (items.length || kills.length) withNeeds++;
    }
    const d = story(q);
    if (d) { withStory++; f.push("d = " + luaStr(d)); }
    const rew = ids(q.reward_ids);
    // (what the quest asks for is no reward: The God Hakkar lists its own Filled Egg)
    const ch = ids(q.choice_ids).filter((x) => !NOT_REWARDS.has(x));
    if (rew.length) f.push("r = " + luaList(rew));
    if (ch.length) f.push("ch = " + luaList(ch));
    if (q.xp > 0) f.push("xp = " + q.xp);
    if (q.money > 0) f.push("c = " + q.money);
    const rep = repList(q.reputation).filter((r) => r[1] !== 0);
    if (rep.length) { withRep++; f.push("rp = " + luaList(rep.map((r) => luaList([luaStr(r[0]), r[1]].concat(factionId[r[0]] ? [factionId[r[0]]] : []))))); }
    if (q.spell_id > 0) f.push("sp = " + luaList([q.spell_id].concat(q.spell ? [luaStr(q.spell)] : [])));
    lines.push("      { " + f.join(", ") + " },");
    total++;
  }
  counts.push(DUNGEONS[map] + " " + list.length);
  out.push("    [" + map + "] = { -- " + DUNGEONS[map] + "\n" + lines.join("\n") + "\n    },");
}
// the quests of the chains that are not a dungeon's own
const chainLines = [];
for (const id of [...named].sort((a, b) => a - b)) {
  const q = questOf(id);
  if (!q || skipName(q)) continue;
  chainLines.push("    [" + id + "] = { " + commonFields(q, 0, onlyAfter.has(id)).f.join(", ") + " },");
}

const today = new Date().toISOString().slice(0, 10);
const head = [
  "-- Dungeon quests for Hearthsquare's Loot Atlas (the Quests tab). Generated by tools/build-questdata.js; do not edit by hand.",
  "-- Which quests belong to a dungeon, their levels, side, rewards, experience, money, reputation, givers and enders, and the",
  "-- quests before and after them: game data read from EverlookDB (https://everlookdb.com); quest givers of the new Forever",
  "-- dungeons as players collected them (EG Link, AllTheThings), passed on by EverlookDB. Objectives, story texts, what to bring",
  "-- or kill and who drops it, and the facts of quests EverlookDB lacks: CMaNGOS Classic DB (GPL v3).",
  "-- Quests confirmed in Forever: Data from ForeverDB.net (https://foreverdb.net). World of Warcraft content is (c) Blizzard Entertainment.",
  "-- places[map] = { { id, t = name (English), l = level, m = from level, s = \"A\"/\"H\" (nil: both), cl = classes, rc = races,",
  "--   g = giver, gz = giver's zone, si = item that starts it, sif = who drops that item, p = the quest before it (a list: all of",
  "--   them, or one of them for my side and class), n = the quests after it, st = steps of its chain, rpt = repeatable,",
  "--   sk = { profession, skill }, rr = { faction, standing points, faction number }, cost = copper it takes,",
  "--   e = ender, ez = ender's zone, o = objective, ni = { { item, count, who drops it } }, nk = { { what to kill or use, count } },",
  "--   d = story text, r = rewards, ch = choose one, xp = experience, c = money in copper,",
  "--   rp = { { faction, points, faction number } }, sp = { spell it teaches, its name } }, ... }",
  "-- chain[id] = { t, s, cl, rc, g, gz, si, sif, p }: the quests of those chains that are not a dungeon's own",
  "HearthsquareQuestData = {",
  '  source = "EverlookDB, CMaNGOS, ForeverDB.net", read = "' + (raw.read || today) + '", built = "' + today + '",',
  "  places = {",
];
fs.writeFileSync(OUT, head.join("\n") + "\n" + out.join("\n") + "\n  },\n  chain = {\n" + chainLines.join("\n") + "\n  },\n}\n");
console.log("Quest data: " + total + " quests in " + out.length + " dungeons (" + withGiver + " with a giver, " + withObjective + " with an objective, " + withStory + " with a story, "
  + withChain + " with quests before them, " + withNeeds + " with things to bring or kill, " + withRep + " with reputation; " + chainLines.length + " chain quests named; "
  + added + " added from ForeverDB's confirmations).");
console.log("Left out: " + left.internal + " unused, " + left.event + " holiday, " + left.nolevel + " with no level (unused, and the level 0 raid copies).");
console.log(counts.join(", "));
for (const r of report) console.log(r);
