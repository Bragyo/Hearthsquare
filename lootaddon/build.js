// Builds the separate addon "Hearthsquare Loot" (docs/LOOT-ADDON-PLAN.md): Hearthsquare's own
// loot files out of addon/Hearthsquare, as they are, next to the files in lootaddon/.
//   node lootaddon/build.js            -> dist/Hearthsquare_Loot
//   node lootaddon/build.js install    -> and copies it into the game (the add-on folder of that name only)
//   node lootaddon/build.js strings    -> only lists the texts that have no translation yet
const fs = require("fs"), path = require("path");
const ROOT = path.join(__dirname, ".."), FROM = path.join(ROOT, "addon/Hearthsquare"), NAME = "Hearthsquare_Loot", VERSION = "1.0.0";
// (the tests build into folders of their own: node lootaddon/build.js into=test-1)
const INTO = (process.argv.find((a) => /^into=[\w-]+$/.test(a)) || "").slice(5);
const OUT = path.join(ROOT, "dist", INTO, NAME);
const GAME = "C:/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns";
const LANGS = ["deDE", "esES", "frFR", "ptBR", "ruRU"];
const { rows } = require("./strings.js");

// The order the game loads them in. src/ and ui/ are this addon's own. "alone:" files are its
// own too, but stand in for Hearthsquare, so they are skipped when it lends its engine; every
// other file is Hearthsquare's and is skipped then as well.
const FILES = ["src/Start.lua", "src/Asleep.lua",
  "Core/Init.lua", "Core/Locale.lua", "@locales", "Core/Util.lua", "Core/Bit.lua", "Core/Hash.lua", "Core/Encode.lua", "Core/DB.lua",
  "Core/Settings.lua", "Core/Work.lua", "Core/Comm.lua", "Core/Members.lua", "Core/Permissions.lua", "Core/Ledger.lua", "Core/Sync.lua",
  "Core/Privacy.lua", "Core/DataFlow.lua", "Core/Support.lua",
  "alone:src/Kit.lua", "@parts", "@media",
  "Raid/Teams.lua", "Raid/Events.lua", "Raid/Raids.lua",
  "Loot/Items.lua", "Loot/Warmarks.lua", "Loot/Charter.lua", "Loot/Decide.lua", "Loot/Reserves.lua", "Loot/Session.lua", "Loot/RaidLoot.lua",
  "Loot/RaidReserves.lua", "Loot/RaidLootHands.lua", "Loot/HardReserves.lua", "Loot/LootCouncil.lua", "Loot/RaidLootPractice.lua", "Loot/Tooltip.lua", "Data/LootAtlas.lua", "Data/ItemCatalog.lua",
  "Loot/Atlas.lua", "Loot/Rolls.lua", "Loot/LootLog.lua", "Guild/Alts.lua", "World/Finder.lua", "World/Lists.lua",
  "UI/BlackKit.lua", "UI/BlackLoot.lua", "UI/RaidLootSetup.lua", "UI/RaidLootWindows.lua", "UI/RaidLootRaider.lua", "UI/RaidLootCouncil.lua", "UI/RaidLootHard.lua", "UI/RollLine.lua", "UI/Notify.lua",
  "src/Together.lua"].concat(fs.readdirSync(path.join(__dirname, "ui")).length ? require("./ui/order.json").map((f) => "ui/" + f) : []);
// (a new loot file in Hearthsquare must not be forgotten here: it is either taken along or named as left out)
const LEFT_OUT = ["Loot/QuestBook.lua", "Loot/Practice.lua", "UI/LootOffice.lua", "UI/LootFrames.lua", "UI/LootBrowser.lua", "UI/IntroLoot.lua"];
for (const f of fs.readFileSync(path.join(FROM, "Hearthsquare.toc"), "utf8").split(/\r?\n/)) {
  if (/^(Loot\/|UI\/.*Loot|UI\/Black)/.test(f) && !FILES.includes(f) && !LEFT_OUT.includes(f)) throw new Error("a loot file of Hearthsquare is not taken along: " + f);
}
const kind = (f) => f.startsWith("alone:") ? "alone" : /^(src|ui)\//.test(f) ? "own" : "shared";
const place = (f) => f.replace(/^alone:/, "").replace(/^(src|ui)\//, "Window/");

const read = (f) => fs.readFileSync(f, "utf8").replace(/\r\n/g, "\n");
const lua = (s) => JSON.stringify(s);
const plain = (s) => s.replace(/\\(.)/g, (_, c) => (c === "n" ? "\n" : c === "t" ? "\t" : c)); // (a Lua text as it reads)
function put(rel, body) {
  const to = path.join(OUT, rel);
  fs.mkdirSync(path.dirname(to), { recursive: true });
  fs.writeFileSync(to, body);
}
const undev = (s) => s.replace(/^[ \t]*--@dev@[\s\S]*?--@end-dev@[ \t]*\n/gm, "");

// This addon's own name wherever a text says "Hearthsquare", and its own word for the chat line.
const rename = (s) => s.replace(/(?<![A-Za-z])Hearthsquare(?![A-Za-z_\\]| Loot)/g, "Hearthsquare Loot").replace(/\/hsq\b/g, "/hsl");
const STRING = /"(?:[^"\\\n]|\\.)*"/g;
// (the few names the game knows this addon by; each has to be there, or the file has changed)
const SWAP = {
  "Core/Init.lua": [["Hearthsquare = public", "HearthsquareLoot = public"], ["SLASH_HEARTHSQUARE1", "SLASH_HEARTHSQUARELOOT1"], ["SLASH_HEARTHSQUARE2 = \"/hearthsquare\"", "SLASH_HEARTHSQUARELOOT2 = \"/hsloot\""],
    ["SlashCmdList.HEARTHSQUARE ", "SlashCmdList.HEARTHSQUARELOOT "], ["BINDING_HEADER_HEARTHSQUARE", "BINDING_HEADER_HEARTHSQUARELOOT"], ["BINDING_NAME_HEARTHSQUARE_TOGGLE", "BINDING_NAME_HEARTHSQUARELOOT_TOGGLE"],
    ["function Hearthsquare_Toggle()", "function HearthsquareLoot_Toggle()"], ["function Hearthsquare_OnAddonCompartmentClick()", "function HearthsquareLoot_OnAddonCompartmentClick()"]],
  "Core/Support.lua": [["curseforge.com/wow/addons/hearthsquare\"", "curseforge.com/wow/addons/hearthsquare-loot\""]],
};
const GUARD = { shared: "if select(2, ...).skip then return end ", alone: "if select(2, ...).skip then return end ", own: "if select(2, ...).off then return end " };
function shared(rel) {
  let s = undev(read(path.join(FROM, rel)));
  if (/@dev@/.test(s)) throw new Error("dev block in " + rel);
  for (const [a, b] of SWAP[rel] || []) {
    if (s.split(a).length !== 2) throw new Error(rel + " has changed: " + a);
    s = s.replace(a, () => b);
  }
  return s.replaceAll("Interface\\\\AddOns\\\\Hearthsquare\\\\", "Interface\\\\AddOns\\\\" + NAME + "\\\\")
    .replace(/\bHSQ_CharDB\b/g, "HearthsquareLootCharDB").replace(/\bHSQ_DB\b/g, "HearthsquareLootDB")
    .replace(STRING, rename);
}

// What the stand-in kit takes over word for word: from a mark in one of Hearthsquare's files up to another.
function cut(rel, from, to) {
  const s = read(path.join(FROM, rel));
  if (s.split(from).length !== 2) throw new Error(rel + " has changed: " + from);
  const a = s.indexOf(from), b = s.indexOf(to, a + from.length);
  if (b < 0) throw new Error(rel + " has changed: " + to);
  return s.slice(a, b);
}
const parts = () => `-- Written by lootaddon/build.js: pieces of Hearthsquare's widget kit, word for word.
local _, HSQ = ...
local W, L, Util, Skin, MemberCard, Quartermaster = HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.Skin, HSQ.MemberCard, HSQ.Quartermaster

${cut("UI/Widgets.lua", "-- Edit boxes that accept shift-clicked item links.", "function W.LinkBox(")}
${cut("UI/Widgets.lua", "-- Confirmation dialog (uses the game's popup system).", "-- The dim layer:")}
${cut("UI/Widgets.lua", "local stack = { window = {}, card = {} }", "function W.UpdateDim()")}
${cut("Theme/Skin.lua", "-- A painting is much larger than most places it hangs in", "-- An event banner:")}
${cut("UI/MemberCard.lua", "local CLASS_ICON =", "-- A unit token for this name")}
local TRADE_SLOTS = 6
${cut("Raid/Quartermaster.lua", "local function clean(v)", "\nend\n")}
end
${cut("Raid/Quartermaster.lua", "local function tradeSlots()", "\nlocal function readWindow()")}
${cut("Raid/Quartermaster.lua", "local function readWindow()", "\nend\n")}
end
${cut("Raid/Quartermaster.lua", "local function holding()", "\nlocal function place(")}
${cut("Raid/Quartermaster.lua", "local function place(C, a, slot)", "\nend\n")}
end
${cut("Raid/Quartermaster.lua", "local function call(fn, ...)", "\nend\n")}
end
${cut("Raid/Quartermaster.lua", "function Quartermaster.TradeNotice(kind, text)", "-- The game's own \"Trade complete.\"")}`;

fs.rmSync(OUT, { recursive: true, force: true });
const text = {};
for (const f of FILES) {
  if (f[0] === "@") continue;
  const k = kind(f), rel = place(f);
  text[rel] = k === "shared" ? shared(f) : read(path.join(__dirname, f.replace("alone:", "")));
  // (the first file decides, the second is for the sleeping one: neither is skipped)
  const guard = f === "src/Start.lua" || f === "src/Asleep.lua" ? "" : GUARD[k];
  put(rel, guard + text[rel]);
}
text["Window/Parts.lua"] = parts();
put("Window/Parts.lua", GUARD.alone + text["Window/Parts.lua"]);
const all = Object.values(text).join("\n");

// pictures: the black windows' own pieces, and the paintings of the dungeons and raids
const media = read(path.join(FROM, "Theme/MediaData.lua"));
const table = (name) => media.slice(media.indexOf("HSQ.MediaData." + name + " = {")).split("\n}")[0] + "\n}\n";
put("Window/MediaData.lua", `${GUARD.alone}-- Written by lootaddon/build.js.\nlocal _, HSQ = ...\nHSQ.MediaData = { root = "Interface\\\\AddOns\\\\${NAME}\\\\Media\\\\" }\n${table("places")}${table("placeNames")}`);
for (const d of ["Raid", "Places"]) fs.cpSync(path.join(FROM, "Media", d), path.join(OUT, "Media", d), { recursive: true });
for (const f of fs.readdirSync(path.join(OUT, "Media/Places"))) if (/^event-|^all-items|^open-world/.test(f)) fs.rmSync(path.join(OUT, "Media/Places", f));
if (fs.existsSync(path.join(__dirname, "media"))) fs.cpSync(path.join(__dirname, "media"), path.join(OUT, "Media"), { recursive: true });

// texts: every text the files say, in five languages (Hearthsquare's translations, and our own rows)
const said = new Set([...all.matchAll(STRING)].map((m) => plain(m[0].slice(1, -1))));
const keys = new Set([...all.matchAll(/L\[("(?:[^"\\\n]|\\.)*")\]/g)].map((m) => plain(m[1].slice(1, -1))));
const known = new Set(require("../tools/strings-enUS.json").map(rename)); // (labels and help texts are said without L[...])
for (const k of said) if (known.has(k)) keys.add(k);
const missing = {};
LANGS.forEach((lang, i) => {
  const theirs = new Map(), ours = new Map();
  for (const m of read(path.join(FROM, "Locales", lang + ".lua")).matchAll(/^  \[("(?:[^"\\]|\\.)*")\] = ("(?:[^"\\]|\\.)*"),$/gm)) {
    const key = rename(plain(m[1].slice(1, -1)));
    if (said.has(key)) theirs.set(key, rename(m[2]));
  }
  for (const r of rows) ours.set(r[0], lua(r[i + 1]));
  for (const k of keys) if (!theirs.has(k) && !ours.has(k) && /[A-Za-z]{2}/.test(k)) (missing[k] = missing[k] || []).push(lang);
  const write = (map) => [...map].map(([k, v]) => `  [${lua(k)}] = ${v},`).join("\n");
  // (Hearthsquare has its own translations: with its engine only this addon's own rows are added)
  put("Locales/" + lang + ".lua", `if select(2, ...).off then return end -- Written by lootaddon/build.js.\nlocal _, HSQ = ...\nif not HSQ.skip then HSQ:AddLocale("${lang}", {\n${write(theirs)}\n}) end\nHSQ:AddLocale("${lang}", {\n${write(ours)}\n})\n`);
});
const lost = Object.keys(missing);
if (lost.length) { console.error("no translation (" + lost.length + "):\n" + lost.map((k) => "  " + lua(k) + (missing[k].length < 5 ? " " + missing[k] : "")).join("\n")); process.exitCode = 1; }
for (const r of rows) if (!said.has(r[0])) { console.error("not said any more: " + r[0]); process.exitCode = 1; }

const list = FILES.flatMap((f) => f === "@locales" ? LANGS.map((l) => `Locales/${l}.lua [AllowLoadTextLocale ${l}]`) : f === "@media" ? ["Window/MediaData.lua"] : f === "@parts" ? ["Window/Parts.lua"] : [place(f)]);
put(NAME + ".toc", `## Interface: 16001
## Title: Hearthsquare Loot
## Notes: Raid loot for any guild: rolls, soft reserves, loot council, points, a loot log and the Loot Atlas in one window.
## Author: Hearthsquare
## Version: ${VERSION}
## X-License: GPL-3.0
## X-Credits: names of the raid bosses: Data from ForeverDB.net (https://foreverdb.net)
## X-Website: https://github.com/Bragyo/Hearthsquare
## SavedVariables: HearthsquareLootDB
## SavedVariablesPerCharacter: HearthsquareLootCharDB
## OptionalDeps: Hearthsquare, Hearthsquare_LootData
## IconTexture: Interface\\AddOns\\${NAME}\\Media\\Raid\\dice
## AddonCompartmentFunc: HearthsquareLoot_OnAddonCompartmentClick

${list.join("\n")}
`);
fs.copyFileSync(path.join(ROOT, "LICENSE.md"), path.join(OUT, "LICENSE.md"));

let bytes = 0, count = 0;
(function walk(d) { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const p = path.join(d, e.name); if (e.isDirectory()) walk(p); else { bytes += fs.statSync(p).size; count++; } } })(OUT);
console.log(`${NAME} ${VERSION}: ${count} files, ${(bytes / 1048576).toFixed(1)} MB`);
if (process.argv[2] === "install" && !process.exitCode) {
  const to = path.join(GAME, NAME);
  if (!fs.existsSync(GAME)) throw new Error("no game folder");
  if (fs.existsSync(to) && !fs.existsSync(path.join(to, NAME + ".toc"))) throw new Error(to + " is something else");
  fs.rmSync(to, { recursive: true, force: true });
  fs.cpSync(OUT, to, { recursive: true });
  console.log("installed: " + to);
}
