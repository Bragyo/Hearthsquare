// Reads from EverlookDB (https://everlookdb.com) every quest the game ties to a
// dungeon or raid map, the quests that lead up to them and follow them (their
// chains), and the quest givers and enders of all of those with the zone they
// stand in. tools/build-questdata.js turns the copy into the Quests tab of the
// Loot Atlas.
//   node tools/import-everlook/quests.js   (asks the site, a few small requests)
// Input:  https://everlookdb.com/api/v1/query (no key; this tool stays under 4 requests a second)
// Kept:   tools/data/everlook/dungeon-quests.json (not in git)
//
// The rules (docs/DATA_SOURCES.md, "Dungeon quests"):
// - Taken: the quest's number, name, levels, side, class, race, map, zone, rewards
//   (item numbers), experience, money, reputation, the reputation or item it needs,
//   the step before and after it and its place in a chain, the item that starts it,
//   where it is handed in, and the names and zones of the people who give and take it.
// - Not taken: quest texts (the "description" column), unless the tool is run with
//   --texts. The user decides that (docs/DUNGEON-QUESTS-PLAN.md, "Part D", question 5).
//   Who gives a quest in the new dungeons was collected by players (EG Link,
//   AllTheThings) and is passed on by EverlookDB; the user chose on 2026-12-09 to use
//   those facts with a credit line.
const fs = require("fs");
const path = require("path");

const root = path.join(__dirname, "..", "..");
const KEEP = path.join(root, "tools", "data", "everlook");
const RAW = path.join(KEEP, "dungeon-quests.json");
const API = "https://everlookdb.com/api/v1/query";
const TEXTS = process.argv.includes("--texts");
const QUEST_COLS = "id, name, level, reqlevel, maxlevel, zone, zone_id, giver, giver_id, giver_evidence, ender_id, ender_evidence, end_at, start_item, needs_item, needs_from, "
  + "previous, next, chain, storyline, step, steps, instance_map, type, faction, class, race, event, repeat, xp, money, reputation, req_rep, spell, spell_id, reward_ids, choice_ids, internal"
  + (TEXTS ? ", description" : "");
const NPC_COLS = "id, name, zone, evidence";
const CHAIN_DEPTH = 24; // a chain is followed back at most this many steps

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
const numbers = (text) => String(text || "").split(/[ ,]+/).map(Number).filter((x) => Number.isInteger(x) && x > 0);

async function questsById(ids) {
  const out = [];
  for (let i = 0; i < ids.length; i += 100) {
    await sleep(300);
    out.push(...objects(await ask("quests | where id in (" + ids.slice(i, i + 100).join(", ") + ") | project " + QUEST_COLS + " | take 200")));
  }
  return out;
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
  // the chains: every quest before a dungeon quest (all the way back) and the one after it
  const known = new Map(quests.map((q) => [q.id, q]));
  const chain = [];
  let want = new Set();
  for (const q of quests) for (const id of [...numbers(q.previous), ...numbers(q.next)]) if (!known.has(id)) want.add(id);
  for (let depth = 0; depth < CHAIN_DEPTH && want.size; depth++) {
    const got = await questsById([...want].sort((a, b) => a - b));
    for (const id of want) if (!known.has(id)) known.set(id, null); // asked; not asked again
    want = new Set();
    for (const q of got) {
      known.set(q.id, q);
      chain.push(q);
      for (const id of numbers(q.previous)) if (!known.has(id)) want.add(id); // backwards only
    }
  }
  const ids = new Set();
  for (const q of [...quests, ...chain]) for (const k of ["giver_id", "ender_id"]) if (q[k] > 0) ids.add(q[k]);
  const list = [...ids].sort((a, b) => a - b);
  const npcs = [];
  for (let i = 0; i < list.length; i += 100) {
    await sleep(300);
    npcs.push(...objects(await ask("npcs | where id in (" + list.slice(i, i + 100).join(", ") + ") | project " + NPC_COLS + " | take 200")));
  }
  fs.mkdirSync(KEEP, { recursive: true });
  const read = new Date().toISOString().slice(0, 10);
  fs.writeFileSync(RAW, JSON.stringify({ from: API, read, texts: TEXTS, quests, chain, npcs }));
  console.log("EverlookDB: " + quests.length + " quests on instance maps, " + chain.length + " more in their chains, " + npcs.length + " of " + list.length
    + " givers and enders" + (TEXTS ? ", with the quest texts" : "") + ". Kept in " + path.relative(root, RAW));
})().catch((e) => { console.error(e.message); process.exit(1); });
