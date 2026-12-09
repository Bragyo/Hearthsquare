// Reads from EverlookDB (https://everlookdb.com) every quest the game ties to a
// dungeon or raid map, and the quest givers and enders of those quests with the
// zone they stand in. tools/build-questdata.js turns the copy into the Quests
// tab of the Loot Atlas.
//   node tools/import-everlook/quests.js   (asks the site, a few small requests)
// Input:  https://everlookdb.com/api/v1/query (no key; this tool stays under 4 requests a second)
// Kept:   tools/data/everlook/dungeon-quests.json (not in git)
//
// The rules (docs/DATA_SOURCES.md, "Dungeon quests"):
// - Taken: the quest's number, name, levels, side, class, map, rewards (item
//   numbers), experience and money, the step before and after it, the item that
//   starts it, and the names and zones of the people who give and take it.
// - Not taken: quest texts. Who gives a quest in the new dungeons was collected
//   by players (EG Link, AllTheThings) and is passed on by EverlookDB; the user
//   chose on 2026-12-09 to use those facts with a credit line.
const fs = require("fs");
const path = require("path");

const root = path.join(__dirname, "..", "..");
const KEEP = path.join(root, "tools", "data", "everlook");
const RAW = path.join(KEEP, "dungeon-quests.json");
const API = "https://everlookdb.com/api/v1/query";
const QUEST_COLS = "id, name, level, reqlevel, giver, giver_id, giver_evidence, ender_id, ender_evidence, start_item, previous, next, instance_map, type, faction, class, race, event, repeat, xp, money, reward_ids, choice_ids, internal";
const NPC_COLS = "id, name, zone, evidence";

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function ask(q) {
  const res = await fetch(API + "?q=" + encodeURIComponent(q), { headers: { "User-Agent": "loot-data-import" } });
  if (!res.ok) throw new Error("EverlookDB answered " + res.status + " for: " + q);
  const body = await res.json();
  if (body.error) throw new Error("EverlookDB: " + JSON.stringify(body.error));
  return body.result;
}

// rows of a result as objects
function objects(result) {
  const cols = result.columns.map((c) => c.name);
  return result.rows.map((r) => Object.fromEntries(cols.map((c, i) => [c, r[i]])));
}

(async () => {
  const quests = [];
  let last = 0;
  for (;;) {
    const page = objects(await ask("quests | where instance_map > 0 and id > " + last + " | project " + QUEST_COLS + " | sort by id | take 200"));
    if (!page.length) break;
    quests.push(...page);
    last = page[page.length - 1].id;
    if (page.length < 200) break;
    await sleep(300);
  }
  const ids = new Set();
  for (const q of quests) for (const k of ["giver_id", "ender_id"]) if (q[k] > 0) ids.add(q[k]);
  const list = [...ids].sort((a, b) => a - b);
  const npcs = [];
  for (let i = 0; i < list.length; i += 100) {
    await sleep(300);
    npcs.push(...objects(await ask("npcs | where id in (" + list.slice(i, i + 100).join(", ") + ") | project " + NPC_COLS + " | take 200")));
  }
  fs.mkdirSync(KEEP, { recursive: true });
  const read = new Date().toISOString().slice(0, 10);
  fs.writeFileSync(RAW, JSON.stringify({ from: API, read, quests, npcs }));
  console.log("EverlookDB: " + quests.length + " quests on instance maps, " + npcs.length + " of " + list.length + " givers and enders. Kept in " + path.relative(root, RAW));
})().catch((e) => { console.error(e.message); process.exit(1); });
