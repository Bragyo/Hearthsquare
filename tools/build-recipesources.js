// Writes where every recipe comes from into the separate "Hearthsquare Loot Data"
// add-on: taught by a trainer, or a recipe item, and then who sells it, which
// creatures drop it, which quest gives it.
//   node tools/build-recipesources.js            (asks EverlookDB, about 25 small requests)
//   node tools/build-recipesources.js --offline  (uses the copy from the last run)
// Input:  ForeverDB.net Companion Data/Recipes.lua: how each recipe is learned, and its skill
//         addon/Hearthsquare_LootData/ForeverWorld.lua: vendors and drops players saw in Forever
//         CMaNGOS Classic DB: creatures, chances, vendors and quests of Classic
//         EverlookDB: the zone of a creature, and the quests that give a recipe
// Kept:   tools/data/everlook/recipes.json (not in git)
// Output: addon/Hearthsquare_LootData/RecipeSources.lua (global HearthsquareRecipeSources)
//
// The rules (docs/DATA_SOURCES.md): what players saw in Forever is told apart from
// what only the Classic data says, and a recipe without a source has none: nothing is guessed.
//
// The format:
//   trainer = { recipe, skill, ... }           taught by a trainer of the profession
//   auto    = { recipe, ... }                  known with the profession
//   scroll  = { recipe, item, skill, ... }     learned from a recipe item
//   items[item] = {
//     v = { npc, ... }        sold by; the first vs of them were seen in Forever
//     vs = n, vn = how many sell it in all (only when more than listed)
//     lim = 1                 every seller has only a few
//     seen = { name, chance, creatures, npc }   a drop players saw in Forever (chance 0 = not measured); npc = the Classic
//                             creature of that name, for its level and zone; name "" = ForeverDB does not name it
//     d = { npc, chance, ... }  creatures with the recipe in their own loot (Classic data), best chance first
//     dn = how many creatures in all (only when more than listed)
//     w = { lo, hi }          a world drop: creatures of these levels anywhere (Classic data)
//     q = { quest, ... }      quests that give it
//     rep = { faction, rank }  the standing the recipe asks for (rank as the game counts: 5 Friendly, 6 Honored ...;
//                             Classic data)
//     o = 1, p = 1, c = 1     also in chests and objects, by picking pockets, in containers
//   }
//   npcs[id]   = { name, lo, hi, zone, x, y, side }  zone: the game's map number; below 0 a dungeon's
//                (-map); a name where no number is known; 0 = not known
//   quests[id] = { name, level, zone, side, rep }  rep: the standing it asks for, as EverlookDB writes it ("Guardians of Hyjal 3000")
const fs = require("fs"), os = require("os"), path = require("path"), zlib = require("zlib");
const { execFileSync } = require("child_process");
const root = path.join(__dirname, "..");
const VERSION = "0.97.1";
const FDB = path.join(root, "tools", "data", "foreverdb-companion-" + VERSION);
const OUT = path.join(root, "addon", "Hearthsquare_LootData", "RecipeSources.lua");
const KEEP = path.join(root, "tools", "data", "everlook", "recipes.json");
const lua = path.join(root, "tools", "bin", "lua51", "lua5.1.exe");
const API = "https://everlookdb.com/api/v1/query";
const MOBS = 6, VENDORS = 6; // how many are listed; the rest is a number

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function ask(q) {
  const res = await fetch(API + "?q=" + encodeURIComponent(q), { headers: { "User-Agent": "loot-data-import" } });
  const body = await res.json();
  if (body.error || !body.result) throw new Error("EverlookDB: " + JSON.stringify(body.error || res.status).slice(0, 300));
  await sleep(350);
  return body.result.rows;
}
async function byIds(table, ids, fields) {
  const out = [];
  for (let i = 0; i < ids.length; i += 150) {
    out.push(...await ask(table + " | where id in (" + ids.slice(i, i + 150).join(", ") + ") | project " + fields + " | take 200"));
  }
  return out;
}

function luaData(file) {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "hsq-rec-"));
  const out = path.join(tmp, "x.json");
  execFileSync(lua, [path.join(__dirname, "import-foreverdb", "tojson.lua"), file, out], { stdio: "inherit" });
  const data = JSON.parse(fs.readFileSync(out, "utf8"));
  fs.rmSync(tmp, { recursive: true, force: true });
  return data;
}

// ---------------------------------------------------------------- the Classic database
function classic() {
  const WANTED = new Set(["creature_template", "creature", "creature_loot_template", "reference_loot_template", "gameobject_template",
    "gameobject_loot_template", "item_loot_template", "pickpocketing_loot_template", "npc_vendor", "npc_vendor_template", "item_template"]);
  const sql = zlib.gunzipSync(fs.readFileSync(path.join(root, "tools", "data", "cmangos", "ClassicDB.sql.gz"))).toString("utf8");
  const columns = {}, rows = {};
  for (const t of WANTED) rows[t] = [];
  for (const m of sql.matchAll(/CREATE TABLE `([a-z_]+)` \(([\s\S]*?)\n\)/g)) {
    if (WANTED.has(m[1])) columns[m[1]] = [...m[2].matchAll(/^\s*`([A-Za-z0-9_]+)`/gm)].map((x) => x[1]);
  }
  const re = /INSERT INTO `([a-z_]+)` VALUES /g;
  let m;
  while ((m = re.exec(sql))) {
    if (!WANTED.has(m[1])) continue;
    const cols = columns[m[1]];
    let i = re.lastIndex;
    while (sql[i] !== ";") {
      while (sql[i] !== "(") i++;
      i++;
      const o = {};
      for (let k = 0; ; k++) {
        if (sql[i] === "'") {
          let s = ""; i++;
          for (;;) {
            if (sql[i] === "\\") { s += sql[i + 1]; i += 2; } else if (sql[i] === "'") { i++; break; } else s += sql[i++];
          }
          o[cols[k]] = s;
        } else {
          let j = i;
          while (sql[j] !== "," && sql[j] !== ")") j++;
          const raw = sql.slice(i, j);
          o[cols[k]] = raw === "NULL" ? null : Number(raw);
          i = j;
        }
        if (sql[i++] === ")") break;
      }
      rows[m[1]].push(o);
      if (sql[i] === ",") i++;
    }
    re.lastIndex = i;
  }
  return rows;
}
const group = (list, key) => {
  const out = new Map();
  for (const x of list) { if (!out.has(x[key])) out.set(x[key], []); out.get(x[key]).push(x); }
  return out;
};

const str = (s) => '"' + String(s).replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"';
const list = (a) => "{" + a.join(",") + "}";

(async () => {
  const raw = path.join(FDB, "ForeverDB", "Data", "Recipes.lua");
  if (!fs.existsSync(raw)) execFileSync("unzip", ["-o", "-q", path.join(FDB, "companion.zip"), "ForeverDB/Data/Recipes.lua", "-d", FDB]);
  const credit = fs.readFileSync(raw, "utf8").split(/\r?\n/)[0];
  if (!credit.startsWith("-- Data: ForeverDB.net")) throw new Error("Recipes.lua does not start with ForeverDB's credit line");
  const recipes = luaData(raw).recipes;

  // 1. how each recipe is learned
  const trainer = [], auto = [], scroll = [], wanted = new Set();
  for (const prof of Object.keys(recipes).sort()) for (const r of recipes[prof]) {
    const [spell, , skill] = r, how = r[9];
    if (how === "a") auto.push(spell);
    else if (how === "t") trainer.push(spell, skill);
    else if (/^i\d+$/.test(how) && how !== "i0") { scroll.push(spell, +how.slice(1), skill); wanted.add(+how.slice(1)); }
  }

  // 2. Classic: chances, sellers, the rest
  const db = classic();
  const ctpl = new Map(db.creature_template.map((c) => [c.Entry, c]));
  const itpl = new Map(db.item_template.map((c) => [c.entry, c]));
  const refs = group(db.reference_loot_template, "entry");
  const WORLD = /World Drop|Darkmoon Cards|Potion|Scourge Invasion|Classic World bosses and dragons/;
  const worldRefs = new Set();
  for (const r of [...db.creature_loot_template, ...db.reference_loot_template, ...db.gameobject_loot_template]) {
    if (r.mincountOrRef < 0 && WORLD.test(r.comments || "")) worldRefs.add(-r.mincountOrRef);
  }
  // the chance (percent) of every wanted item in a loot table; world = only through a table the whole world shares
  function resolve(rows, scale, own, world, inWorld, depth, only) {
    if (!rows || depth > 6) return;
    const use = only ? rows.filter((r) => r.groupid === only && r.mincountOrRef >= 0) : rows;
    const groups = new Map();
    for (const r of use) if (r.groupid > 0 && r.mincountOrRef >= 0) {
      const g = groups.get(r.groupid) || { fixed: 0, zero: 0 };
      if (r.ChanceOrQuestChance === 0) g.zero++; else g.fixed += Math.abs(r.ChanceOrQuestChance);
      groups.set(r.groupid, g);
    }
    for (const r of use) {
      let chance = Math.abs(r.ChanceOrQuestChance);
      if (r.mincountOrRef < 0) {
        const ref = -r.mincountOrRef;
        resolve(refs.get(ref), scale * chance / 100 * Math.max(1, r.maxcount || 1), own, world, inWorld || worldRefs.has(ref), depth + 1, r.groupid || 0);
        continue;
      }
      if (!wanted.has(r.item)) continue;
      if (r.groupid > 0 && r.ChanceOrQuestChance === 0) { const g = groups.get(r.groupid); chance = Math.max(0, 100 - g.fixed) / g.zero; }
      const to = inWorld ? world : own;
      if (chance > 0) to.set(r.item, Math.min(100, (to.get(r.item) || 0) + scale * chance));
    }
  }
  const spawns = new Map(); // creature -> the maps it stands in
  for (const s of db.creature) { if (!spawns.has(s.id)) spawns.set(s.id, new Set()); spawns.get(s.id).add(s.map); }
  const loot = group(db.creature_loot_template, "entry");
  const drops = new Map(), worlds = new Map(); // item -> { npc: chance }, item -> [lo, hi, n]
  for (const c of db.creature_template) {
    if (!c.LootId || !loot.has(c.LootId)) continue;
    const own = new Map(), world = new Map();
    resolve(loot.get(c.LootId), 1, own, world, false, 0, 0);
    for (const [id, p] of own) { if (!drops.has(id)) drops.set(id, new Map()); drops.get(id).set(c.Entry, p); }
    for (const id of world.keys()) {
      const w = worlds.get(id) || [99, 0, 0];
      worlds.set(id, [Math.min(w[0], c.MinLevel), Math.max(w[1], c.MaxLevel), w[2] + 1]);
    }
  }
  const has = (rows) => { const s = new Set(), t = group(rows, "entry"); for (const l of t.values()) { const a = new Map(), b = new Map(); resolve(l, 1, a, b, false, 0, 0); for (const k of [...a.keys(), ...b.keys()]) s.add(k); } return s; };
  const inObjects = has(db.gameobject_loot_template), inPockets = has(db.pickpocketing_loot_template), inBoxes = has(db.item_loot_template);
  const sellers = new Map(), addSeller = (item, npc, lim) => { if (!sellers.has(item)) sellers.set(item, new Map()); sellers.get(item).set(npc, lim); };
  for (const v of db.npc_vendor) if (wanted.has(v.item)) addSeller(v.item, v.entry, v.maxcount > 0);
  const byTemplate = group(db.creature_template.filter((c) => c.VendorTemplateId), "VendorTemplateId");
  for (const v of db.npc_vendor_template) if (wanted.has(v.item)) for (const c of byTemplate.get(v.entry) || []) addSeller(v.item, c.Entry, v.maxcount > 0);

  // 3. seen in Forever (our own file, written by tools/import-foreverdb/world.js)
  const world = fs.readFileSync(path.join(root, "addon", "Hearthsquare_LootData", "ForeverWorld.lua"), "utf8");
  const part = (a, b) => world.slice(world.indexOf("  " + a + " = {"), world.indexOf("  " + b + " = {"));
  const seenDrop = new Map(), seenVendor = new Map(), seenStock = new Map();
  for (const x of part("drops", "vendors").matchAll(/^\[(\d+)\]=\{"((?:[^"\\]|\\.)*)",([\d.]+),(\d+)/gm)) seenDrop.set(+x[1], [x[2].replace(/\\(.)/g, "$1"), +x[3], +x[4]]);
  for (const x of part("vendors", "stock").matchAll(/^\[(\d+)\]=\{"((?:[^"\\]|\\.)*)","(?:[^"\\]|\\.)*",(\d+),([\d.]+),([\d.]+),"([AH]?)"/gm)) {
    seenVendor.set(+x[1], { name: x[2].replace(/\\(.)/g, "$1"), map: +x[3], x: +x[4], y: +x[5], side: x[6] });
  }
  for (const x of world.slice(world.indexOf("  stock = {"), world.indexOf("  rares = {")).matchAll(/^\[(\d+)\]=\{([\d.,]*)\}/gm)) {
    const v = x[2].split(",").map(Number);
    for (let i = 0; i < v.length; i += 4) if (wanted.has(v[i])) {
      if (!seenStock.has(v[i])) seenStock.set(v[i], new Map());
      seenStock.get(v[i]).set(+x[1], v[i + 3] > 0);
    }
  }

  const byName = new Map(); // the creature of a name; of several the one with loot that stands somewhere
  for (const c of db.creature_template) {
    const old = byName.get(c.Name), worth = (x) => (spawns.has(x.Entry) ? 2 : 0) + (x.LootId ? 1 : 0);
    if (!old || worth(c) > worth(old)) byName.set(c.Name, c);
  }

  // 4. EverlookDB: quests, sellers of Forever's own recipes, and the zones
  let kept = fs.existsSync(KEEP) ? JSON.parse(fs.readFileSync(KEEP, "utf8")) : null;
  if (!process.argv.includes("--offline") || !kept) {
    const items = await ask("items | where category == 'Recipe' | project id, name, type, skill, quality, binds, source, source_ids, source_names, droprate, obtainable | take 3000");
    kept = { from: API, read: new Date().toISOString().slice(0, 10), items, npcs: [], quests: [] };
    const quests = new Set(), npcs = new Set();
    for (const r of items) for (const s of String(r[7] || "").split(/,\s*/)) { const [k, id] = s.split(":"); if (k === "quest") quests.add(+id); else if (k === "vendor" || k === "drop") npcs.add(+id); }
    for (const m of [...drops.values(), ...sellers.values()]) for (const id of m.keys()) npcs.add(id);
    for (const id of wanted) { const c = seenDrop.has(id) && byName.get(seenDrop.get(id)[0]); if (c) npcs.add(c.Entry); }
    kept.quests = await byIds("quests", [...quests], "id, name, level, zone, faction, req_rep");
    kept.npcs = await byIds("npcs", [...npcs], "id, name, title, level, zone");
    fs.mkdirSync(path.dirname(KEEP), { recursive: true });
    fs.writeFileSync(KEEP, JSON.stringify(kept));
  }
  const ZONES = new Map();
  for (const x of fs.readFileSync(path.join(root, "addon", "Hearthsquare", "Loot", "Atlas.lua"), "utf8").match(/Atlas\.ZONE_NAMES = \{[\s\S]*?\n\}/)[0].matchAll(/\[(\d+)\] = "([^"]+)"/g)) ZONES.set(x[2], +x[1]);
  ZONES.set("Stormwind", 1453);
  const DUNGEONS = new Set([389, 36, 43, 33, 34, 48, 90, 47, 189, 129, 70, 209, 349, 109, 230, 229, 429, 289, 329, 409, 249, 469, 309, 509, 531, 533]);
  // EverlookDB's names of places without a creature in the Classic tables
  const PLACES = { "Excavation Site: Wetlands": 2998, "City of Dalaran": 2959, "The Shaper's Terrace": 3001, "Ruins of Lordaeron": 2999,
    "Hall of Thanes": 3065, "The Drowned City": 2970, "Krol'dok Stronghold": 3039, "Alcaz Prison": 2994, "Blackmaw Hold": 2974,
    "Barrow Deeps": 3052, "Hyjal Summit": 2981, "Sunken Temple": 109, "Ahn'Qiraj Temple": 531, "Deadmines": 36, "Stormwind Stockades": 34,
    "Upper Blackrock Spire": 229, "Lower Blackrock Spire": 229, Gnomeregan: 90, "Zul'Farrak": 209, Stratholme: 329, "Scarlet Monastery": 189,
    "Shadowfang Keep": 33, "Molten Core": 409, Naxxramas: 533, "Wailing Caverns": 43, "Razorfen Downs": 129, "Blackfathom Deeps": 48,
    Scholomance: 289, "Blackrock Depths": 230 };
  const noZone = new Map();
  const everNpc = new Map(kept.npcs.map((r) => [r[0], r]));
  const zoneOf = (name, id) => {
    for (const map of spawns.get(id) || []) if (DUNGEONS.has(map)) return -map;
    if (ZONES.has(name)) return ZONES.get(name);
    const place = PLACES[String(name || "").split(",")[0].replace(/ - .*| \(.*/, "")];
    if (place) return -place;
    if (name) noZone.set(name, (noZone.get(name) || 0) + 1);
    return name ? str(name) : 0; // a zone without a number here keeps its English name
  };
  const everItem = new Map(kept.items.map((r) => [r[0], r]));
  const quests = new Map(kept.quests.map((r) => [r[0], r]));

  // 5. put together
  const usedNpc = new Map(), usedQuest = new Set(), out = [];
  const count = { scrolls: wanted.size, seen: 0, classic: 0, quest: 0, none: 0 };
  const useNpc = (id) => {
    if (usedNpc.has(id)) return true;
    const s = seenVendor.get(id), c = ctpl.get(id), e = everNpc.get(id);
    if (!s && !c && !e) return false;
    const n = [str(s ? s.name : c ? c.Name : e[1]), c ? c.MinLevel : (e && e[3]) || 0, c ? c.MaxLevel : (e && e[3]) || 0, s ? s.map : zoneOf(e && e[4], id)];
    if (s) n.push(s.x, s.y, str(s.side));
    usedNpc.set(id, list(n));
    return true;
  };
  for (const id of [...wanted].sort((a, b) => a - b)) {
    const f = [], ever = everItem.get(id);
    const ids = { vendor: [], drop: [], quest: [] };
    for (const s of String((ever && ever[7]) || "").split(/,\s*/)) { const [k, n] = s.split(":"); if (ids[k]) ids[k].push(+n); }
    // sellers: seen in Forever first
    const lim = new Map(), order = [];
    for (const [npc, l] of seenStock.get(id) || []) if (useNpc(npc)) { order.push(npc); lim.set(npc, l); }
    const nSeen = order.length;
    for (const [npc, l] of sellers.get(id) || []) if (!lim.has(npc) && useNpc(npc)) { order.push(npc); lim.set(npc, l); }
    for (const npc of ids.vendor) if (!lim.has(npc) && useNpc(npc)) { order.push(npc); lim.set(npc, false); }
    if (order.length) {
      f.push("v=" + list(order.slice(0, VENDORS)));
      if (nSeen) f.push("vs=" + Math.min(nSeen, VENDORS));
      if (order.length > VENDORS) f.push("vn=" + order.length);
      if ([...lim.values()].every(Boolean)) f.push("lim=1");
    }
    const sd = seenDrop.get(id);
    if (sd) {
      const c = byName.get(sd[0]);
      f.push("seen=" + list([str(sd[0] === "a creature in Forever" ? "" : sd[0]), sd[1], sd[2], ...(c && useNpc(c.Entry) ? [c.Entry] : [])]));
    }
    const mobs = [...(drops.get(id) || [])];
    if (!mobs.length && !worlds.has(id)) for (const npc of ids.drop) mobs.push([npc, 0]); // Forever's own: no chance is known
    mobs.sort((a, b) => b[1] - a[1] || a[0] - b[0]);
    const shown = [];
    for (const mob of mobs) { if (shown.length === MOBS) break; if (useNpc(mob[0])) shown.push(mob); }
    if (shown.length) f.push("d=" + list(shown.map(([n, p]) => n + "," + (p >= 1 ? Math.round(p * 10) / 10 : Math.round(p * 1000) / 1000))));
    if (mobs.length > shown.length) f.push("dn=" + mobs.length);
    if (worlds.has(id)) f.push("w=" + list(worlds.get(id).slice(0, 2)));
    const qs = ids.quest.filter((q) => quests.has(q));
    if (qs.length) { f.push("q=" + list(qs.slice(0, 4))); for (const q of qs.slice(0, 4)) usedQuest.add(q); }
    const it = itpl.get(id);
    if (it && it.RequiredReputationFaction && order.length) f.push("rep=" + list([it.RequiredReputationFaction, it.RequiredReputationRank + 1]));
    if (inObjects.has(id)) f.push("o=1");
    if (inPockets.has(id)) f.push("p=1");
    if (inBoxes.has(id)) f.push("c=1");
    if (nSeen || sd) count.seen++; else if (order.length || shown.length || worlds.has(id)) count.classic++; else if (qs.length) count.quest++; else if (!f.length) count.none++;
    if (f.length) out.push("[" + id + "]={" + f.join(",") + "},");
  }
  const flat = (a, step) => { const lines = []; for (let i = 0; i < a.length; i += step * 12) lines.push("    " + a.slice(i, i + step * 12).join(",") + ","); return lines.join("\n"); };
  const text = `${credit}
-- Hearthsquare Loot Data: where every recipe comes from. Written by Hearthsquare's tools/build-recipesources.js; do not
-- edit by hand. The format is described at the top of that file.
-- How a recipe is learned, and the vendors and drops players saw in Forever: ForeverDB.net Companion ${VERSION}, GPL v3 with an
-- attribution term (ForeverDB-NOTICE.txt in this folder). Creatures, chances and vendors of Classic: CMaNGOS Classic DB (GPL v3).
-- Zones and quests: game data read from EverlookDB (https://everlookdb.com), ${kept.read}.
-- World of Warcraft content is (c) Blizzard Entertainment.
HearthsquareRecipeSources = {
  made = "${new Date().toISOString().slice(0, 10)}",
  trainer = {
${flat(trainer, 2)}
  },
  auto = {
${flat(auto, 1)}
  },
  scroll = {
${flat(scroll, 3)}
  },
  items = {
${out.join("\n")}
  },
  npcs = {
${[...usedNpc].sort((a, b) => a[0] - b[0]).map(([id, n]) => "[" + id + "]=" + n + ",").join("\n")}
  },
  quests = {
${[...usedQuest].sort((a, b) => a - b).map((id) => { const q = quests.get(id); return "[" + id + "]=" + list([str(q[1]), q[2] || 0, ZONES.get(q[3]) || (q[3] ? str(q[3]) : 0), str(q[4] === "alliance" ? "A" : q[4] === "horde" ? "H" : ""), ...(q[5] ? [str(q[5])] : [])]) + ","; }).join("\n")}
  },
}
`;
  fs.writeFileSync(OUT, text);
  console.log("recipes: trainer " + trainer.length / 2 + ", with the profession " + auto.length + ", recipe items " + scroll.length / 3);
  console.log("recipe items: " + JSON.stringify(count) + ", creatures and vendors named " + usedNpc.size + ", quests " + usedQuest.size);
  console.log(Math.round(text.length / 1024) + " KB; places without a map number: " + ([...noZone].sort((a, b) => b[1] - a[1]).slice(0, 25).map((x) => x.join(" ")).join(", ") || "none"));
})().catch((e) => { console.error(e.message); process.exit(1); });
