// Builds Hearthsquare zips and installs development builds.
//
//   node tools/package.js release        -> dist/Hearthsquare-<version>.zip (no sandbox, no dev code)
//   node tools/package.js dev            -> dist/Hearthsquare-dev.zip (with sandbox)
//   node tools/package.js install-dev    -> copies the dev build straight into WoW: Forever's AddOns
//   node tools/package.js install-release -> copies what the release zips hold into the game (no sandbox),
//                                            after checking them against dist/release-manifest.json
//   node tools/package.js install-release --rebuild -> the old way: rebuilds from the working tree first
//   node tools/package.js loot            -> dist/Hearthsquare_Loot-<its version>.zip (the separate addon)
//   node tools/package.js verify         -> prints the manifest and re-checks the zips' SHA-256
//   node tools/package.js unpack <dir>   -> the same unpacking as install-release, into a folder (for tests)
//
// "release" also writes dist/release-manifest.json (version, Interface, git commit, whether addon/ or
// tools/ had changes, zip names, sizes and SHA-256, loot data versions). Zip entries carry the commit's
// time, so two builds of one commit give the same bytes.
//
// Release builds remove everything between "--@dev@" and "--@end-dev@" in Lua files,
// "#@dev@" / "#@end-dev@" lines in the TOC, and leave out Core/Sandbox.lua and the
// Hearthsquare_Sandbox addon entirely. The build then checks that no dev code survived.
const fs = require("fs");
const path = require("path");
const zlib = require("zlib");
const crypto = require("crypto");
const { spawnSync } = require("child_process");

const root = path.join(__dirname, "..");
const addonDir = path.join(root, "addon");
const dist = path.join(root, "dist");
const WOW_ADDONS = "C:\\Program Files (x86)\\World of Warcraft\\_forever_\\Interface\\AddOns";
const mode = process.argv[2] || "dev";

// Files a release leaves out: the dev tools, and what is built but held back until the
// user says it is ready (nothing right now; the toc lists both between dev marks).
const RELEASE_EXCLUDE = new Set([path.join("Core", "Sandbox.lua")]);

function stripDev(text, isToc) {
  const out = [];
  let skipping = false;
  for (const line of text.split(/\r?\n/)) {
    const t = line.trim();
    if (t === (isToc ? "#@dev@" : "--@dev@")) { skipping = true; continue; }
    if (t === (isToc ? "#@end-dev@" : "--@end-dev@")) { skipping = false; continue; }
    if (!skipping) out.push(line);
  }
  if (skipping) throw new Error("unclosed dev block");
  return out.join("\r\n");
}

function copyAddon(name, dest, release) {
  const src = path.join(addonDir, name);
  const walk = (dir) => {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      const rel = path.relative(src, full);
      if (entry.isDirectory()) { walk(full); continue; }
      if (release && RELEASE_EXCLUDE.has(rel)) continue;
      const target = path.join(dest, name, rel);
      fs.mkdirSync(path.dirname(target), { recursive: true });
      if (release && (entry.name.endsWith(".lua") || entry.name.endsWith(".toc"))) {
        let text = fs.readFileSync(full, "utf8");
        text = stripDev(text, entry.name.endsWith(".toc"));
        fs.writeFileSync(target, text);
      } else {
        fs.copyFileSync(full, target);
      }
    }
  };
  walk(src);
}

function version() {
  const toc = fs.readFileSync(path.join(addonDir, "Hearthsquare", "Hearthsquare.toc"), "utf8");
  return (toc.match(/^## Version:\s*(.+)$/m) || [, "0"])[1].trim();
}

function verifyRelease(dir) {
  const bad = [];
  const walk = (d) => {
    for (const e of fs.readdirSync(d, { withFileTypes: true })) {
      const full = path.join(d, e.name);
      if (e.isDirectory()) walk(full);
      else {
        const text = fs.readFileSync(full, "utf8");
        if (/@dev@|_ActivateSandbox|_AddAs|Sandbox\.lua|HSQ_SandboxDB/.test(text)) bad.push(path.relative(dir, full));
      }
    }
  };
  walk(dir);
  if (bad.length) throw new Error("dev code left in release build: " + bad.join(", "));
}

// ---- identity of a release build ----------------------------------------------

function git(args) {
  const r = spawnSync("git", args, { cwd: root, encoding: "utf8" });
  if (r.error || r.status !== 0) return null;
  return r.stdout.trim();
}

const BUILD_TIME = new Date();
let stampCache = null;
// The commit's time (same for every build of one commit); the build time when git is not there.
function stampTime() {
  if (!stampCache) {
    const ct = parseInt(git(["log", "-1", "--format=%ct"]) || "", 10);
    stampCache = ct > 0 ? new Date(ct * 1000) : BUILD_TIME;
  }
  return stampCache;
}

function interfaceNumber() {
  const toc = fs.readFileSync(path.join(addonDir, "Hearthsquare", "Hearthsquare.toc"), "utf8");
  return (toc.match(/^## Interface:\s*(.+)$/m) || [, ""])[1].trim();
}

// The ForeverDB build and Companion version that the loot data files state in their header.
function lootDataVersions() {
  const out = {};
  for (const f of ["ForeverLoot.lua", "ForeverWorld.lua"]) {
    const p = path.join(addonDir, "Hearthsquare_LootData", f);
    if (!fs.existsSync(p)) continue;
    const head = fs.readFileSync(p, "utf8").split(/\r?\n/).slice(0, 6).join(" ");
    const build = head.match(/build\s+([0-9]+(?:\.[0-9]+)*)/);
    const comp = head.match(/Companion\s+([0-9]+(?:\.[0-9]+)*)/);
    if (build || comp) out[f] = { foreverdbBuild: build ? build[1] : undefined, companion: comp ? comp[1] : undefined };
  }
  return out;
}

const sha256 = (file) => crypto.createHash("sha256").update(fs.readFileSync(file)).digest("hex");
const manifestPath = path.join(dist, "release-manifest.json");

function writeManifest(zipPaths) {
  const status = git(["status", "--porcelain", "--", "addon", "tools"]);
  const manifest = {
    addon: "Hearthsquare",
    version: version(),
    interface: interfaceNumber(),
    commit: git(["rev-parse", "HEAD"]),
    dirty: status === null ? null : status.length > 0,
    buildTime: BUILD_TIME.toISOString(),
    zipEntryTime: stampTime().toISOString(),
    lootData: lootDataVersions(),
    zips: zipPaths.map((p) => ({ file: path.basename(p), size: fs.statSync(p).size, sha256: sha256(p) })),
  };
  fs.writeFileSync(manifestPath, JSON.stringify(manifest, null, 2) + "\n");
  return manifest;
}

function readManifest() {
  if (!fs.existsSync(manifestPath)) throw new Error("no release manifest at " + manifestPath + ": run 'node tools/package.js release' first");
  return JSON.parse(fs.readFileSync(manifestPath, "utf8"));
}

// Checks every zip against the manifest; returns the list of problems (empty when all is well).
function checkZips(manifest) {
  const problems = [];
  for (const z of manifest.zips) {
    const p = path.join(dist, z.file);
    if (!fs.existsSync(p)) { problems.push("missing zip: " + z.file); continue; }
    const size = fs.statSync(p).size;
    if (size !== z.size) problems.push(`${z.file}: size ${size}, manifest says ${z.size}`);
    const sum = sha256(p);
    if (sum !== z.sha256) problems.push(`${z.file}: SHA-256 ${sum}, manifest says ${z.sha256}`);
  }
  return problems;
}

// Reads a zip written by zip() below (stored or deflated entries, no zip64).
function readZip(zipPath) {
  const buf = fs.readFileSync(zipPath);
  let end = buf.length - 22;
  while (end >= 0 && buf.readUInt32LE(end) !== 0x06054b50) end--;
  if (end < 0) throw new Error("not a zip file: " + zipPath);
  const count = buf.readUInt16LE(end + 10);
  let p = buf.readUInt32LE(end + 16);
  const entries = [];
  for (let i = 0; i < count; i++) {
    if (buf.readUInt32LE(p) !== 0x02014b50) throw new Error("bad zip directory in " + zipPath);
    const method = buf.readUInt16LE(p + 10);
    const crc = buf.readUInt32LE(p + 16);
    const csize = buf.readUInt32LE(p + 20);
    const nlen = buf.readUInt16LE(p + 28), elen = buf.readUInt16LE(p + 30), clen = buf.readUInt16LE(p + 32);
    const off = buf.readUInt32LE(p + 42);
    const name = buf.toString("utf8", p + 46, p + 46 + nlen);
    const start = off + 30 + buf.readUInt16LE(off + 26) + buf.readUInt16LE(off + 28);
    const body = buf.subarray(start, start + csize);
    const data = method === 8 ? zlib.inflateRawSync(body) : Buffer.from(body);
    if (zlib.crc32(data) !== crc) throw new Error(`bad checksum for ${name} in ${zipPath}`);
    entries.push({ name, data });
    p += 46 + nlen + elen + clen;
  }
  return entries;
}

// Unpacks a zip into destDir (which is emptied first).
function unzip(zipPath, destDir) {
  fs.rmSync(destDir, { recursive: true, force: true });
  fs.mkdirSync(destDir, { recursive: true });
  for (const { name, data } of readZip(zipPath)) {
    if (name.split("/").includes("..") || path.isAbsolute(name)) throw new Error("unsafe path in zip: " + name);
    const target = path.join(destDir, ...name.split("/"));
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(target, data);
  }
}

// Writes the zip itself, so every path inside uses "/" as the zip format asks.
// (Windows PowerShell's Compress-Archive writes "\", which unpacks fine on
// Windows but as one flat list of oddly named files on a Mac, on Linux and on
// some upload sites.) Files are stored in name order, so the same input gives
// the same zip.
function zip(srcDir, zipPath) {
  if (fs.existsSync(zipPath)) fs.unlinkSync(zipPath);
  const names = [];
  const walk = (dir, rel) => {
    for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
      const r = rel ? rel + "/" + e.name : e.name;
      if (e.isDirectory()) walk(path.join(dir, e.name), r);
      else names.push(r);
    }
  };
  walk(srcDir, "");
  names.sort();
  // Every entry gets the same fixed time (UTC), so the same input gives the same bytes.
  const stamp = stampTime();
  const dosTime = (stamp.getUTCHours() << 11) | (stamp.getUTCMinutes() << 5) | (stamp.getUTCSeconds() >> 1);
  const dosDate = (Math.max(0, stamp.getUTCFullYear() - 1980) << 9) | ((stamp.getUTCMonth() + 1) << 5) | stamp.getUTCDate();
  const parts = [], central = [];
  let offset = 0;
  for (const name of names) {
    const data = fs.readFileSync(path.join(srcDir, ...name.split("/")));
    const packed = zlib.deflateRawSync(data, { level: 9 });
    const useRaw = packed.length >= data.length;
    const body = useRaw ? data : packed;
    const nameBytes = Buffer.from(name, "utf8");
    const crc = zlib.crc32(data);
    const head = Buffer.alloc(30);
    head.writeUInt32LE(0x04034b50, 0);
    head.writeUInt16LE(20, 4);                 // version needed
    head.writeUInt16LE(0x0800, 6);             // names are UTF-8
    head.writeUInt16LE(useRaw ? 0 : 8, 8);     // stored or deflated
    head.writeUInt16LE(dosTime, 10);
    head.writeUInt16LE(dosDate, 12);
    head.writeUInt32LE(crc, 14);
    head.writeUInt32LE(body.length, 18);
    head.writeUInt32LE(data.length, 22);
    head.writeUInt16LE(nameBytes.length, 26);
    head.writeUInt16LE(0, 28);
    parts.push(head, nameBytes, body);
    const cd = Buffer.alloc(46);
    cd.writeUInt32LE(0x02014b50, 0);
    cd.writeUInt16LE(20, 4);                   // made by
    cd.writeUInt16LE(20, 6);                   // version needed
    cd.writeUInt16LE(0x0800, 8);
    cd.writeUInt16LE(useRaw ? 0 : 8, 10);
    cd.writeUInt16LE(dosTime, 12);
    cd.writeUInt16LE(dosDate, 14);
    cd.writeUInt32LE(crc, 16);
    cd.writeUInt32LE(body.length, 20);
    cd.writeUInt32LE(data.length, 24);
    cd.writeUInt16LE(nameBytes.length, 28);
    cd.writeUInt32LE(offset, 42);              // where this file's header starts
    central.push(cd, nameBytes);
    offset += head.length + nameBytes.length + body.length;
  }
  const cdBytes = Buffer.concat(central);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(names.length, 8);
  end.writeUInt16LE(names.length, 10);
  end.writeUInt32LE(cdBytes.length, 12);
  end.writeUInt32LE(offset, 16);
  fs.writeFileSync(zipPath, Buffer.concat([...parts, cdBytes, end]));
}

function build(release) {
  const stage = path.join(dist, release ? "stage-release" : "stage-dev");
  fs.rmSync(stage, { recursive: true, force: true });
  fs.mkdirSync(stage, { recursive: true });
  copyAddon("Hearthsquare", stage, release);
  if (!release) copyAddon("Hearthsquare_Sandbox", stage, false);
  if (!release) copyAddon("Hearthsquare_LootData", stage, false);
  if (release) verifyRelease(stage);
  return stage;
}

// The loot data add-on is its own download (GPL v3, from the CMaNGOS Classic DB).
function buildLootData() {
  const stage = path.join(dist, "stage-lootdata");
  fs.rmSync(stage, { recursive: true, force: true });
  fs.mkdirSync(stage, { recursive: true });
  copyAddon("Hearthsquare_LootData", stage, true);
  return stage;
}

// The GPL asks for the source of what is shipped: for generated tables that is
// the scripts that build them (the databases they read are named in the README).
// They are not part of the add-on folder (the user, 2026-12-05: the add-on
// folder holds only what the add-on needs, plus the licence and credit files).
// They go into a zip of their own, handed to whoever asks for the source.
function buildLootSource() {
  const stage = path.join(dist, "stage-lootsource");
  fs.rmSync(stage, { recursive: true, force: true });
  const src = path.join(stage, "Hearthsquare_LootData-source");
  fs.mkdirSync(src, { recursive: true });
  for (const f of ["build-lootdata.js", "forever-items.js", "raid-fights.js"]) fs.copyFileSync(path.join(__dirname, f), path.join(src, f));
  // and the scripts that write ForeverLoot.lua and ForeverWorld.lua from the ForeverDB.net Companion's data files
  const imp = path.join(src, "import-foreverdb");
  fs.mkdirSync(imp, { recursive: true });
  for (const f of ["import.js", "dump.lua", "world.js", "tojson.lua"]) fs.copyFileSync(path.join(__dirname, "import-foreverdb", f), path.join(imp, f));
  // and the scripts that write EverlookLoot.lua from EverlookDB's game data, and
  // QuestData.lua from EverlookDB's quests with CMaNGOS filling the gaps
  const ever = path.join(src, "import-everlook");
  fs.mkdirSync(ever, { recursive: true });
  for (const f of ["import.js", "quests.js"]) fs.copyFileSync(path.join(__dirname, "import-everlook", f), path.join(ever, f));
  fs.copyFileSync(path.join(__dirname, "build-questdata.js"), path.join(src, "build-questdata.js"));
  // and the one that writes RecipeSources.lua from all three
  fs.copyFileSync(path.join(__dirname, "build-recipesources.js"), path.join(src, "build-recipesources.js"));
  return stage;
}

// Hearthsquare Loot, the separate addon (lootaddon/): built and zipped on its own, with its own version.
if (mode === "loot") {
  const built = require("child_process").execFileSync(process.execPath, [path.join(__dirname, "../lootaddon/build.js"), "into=stage-loot"], { encoding: "utf8" });
  process.stdout.write(built);
  const stage = path.join(dist, "stage-loot");
  const bad = [];
  (function walk(d) { for (const e of fs.readdirSync(d, { withFileTypes: true })) { const p = path.join(d, e.name); if (e.isDirectory()) walk(p); else if (/\.(lua|toc)$/.test(e.name) && /--@dev@|Hearthsquare_Sandbox/.test(fs.readFileSync(p, "utf8"))) bad.push(p); } })(stage);
  if (bad.length) throw new Error("dev code left in Hearthsquare Loot: " + bad.join(", "));
  const v = /^## Version: (\S+)/m.exec(fs.readFileSync(path.join(stage, "Hearthsquare_Loot/Hearthsquare_Loot.toc"), "utf8"))[1];
  const out = path.join(dist, "Hearthsquare_Loot-" + v + ".zip");
  zip(stage, out);
  // (its own manifest: the upload checks the zip against it, as it does for Hearthsquare's zips)
  fs.writeFileSync(path.join(dist, "loot-manifest.json"), JSON.stringify({ addon: "Hearthsquare Loot", version: v, commit: git(["rev-parse", "HEAD"]), zips: [{ file: path.basename(out), size: fs.statSync(out).size, sha256: sha256(out) }] }, null, 2) + "\n");
  console.log("Hearthsquare Loot build:", out, (fs.statSync(out).size / 1048576).toFixed(1) + " MB");
} else if (mode === "release") {
  const stage = build(true);
  const out = path.join(dist, `Hearthsquare-${version()}.zip`);
  zip(stage, out);
  console.log("release build:", out, "(sandbox removed and verified)");
  const dataOut = path.join(dist, "Hearthsquare_LootData-" + version() + ".zip");
  zip(buildLootData(), dataOut);
  console.log("loot data build:", dataOut, "(separate GPL v3 download)");
  const srcOut = path.join(dist, "Hearthsquare_LootData-" + version() + "-source.zip");
  zip(buildLootSource(), srcOut);
  console.log("loot data source:", srcOut, "(the scripts that build the tables; not for the game, for whoever asks for the source)");
  const m = writeManifest([out, dataOut]);
  console.log("manifest:", manifestPath, "(commit " + (m.commit || "unknown") + (m.dirty ? ", working tree has changes under addon or tools" : "") + ")");
} else if (mode === "dev") {
  const stage = build(false);
  const out = path.join(dist, "Hearthsquare-dev.zip");
  zip(stage, out);
  console.log("dev build:", out);
} else if (mode === "install-dev") {
  const stage = build(false);
  for (const name of ["Hearthsquare", "Hearthsquare_Sandbox", "Hearthsquare_LootData"]) {
    const target = path.join(WOW_ADDONS, name);
    fs.rmSync(target, { recursive: true, force: true });
    fs.cpSync(path.join(stage, name), target, { recursive: true });
    console.log("installed:", target);
  }
} else if (mode === "install-release" || mode === "unpack" || mode === "verify") {
  if (mode === "verify") {
    const manifest = readManifest();
    console.log(JSON.stringify(manifest, null, 2));
    const problems = checkZips(manifest);
    if (problems.length) { console.log("\nVERIFY FAILED:\n  " + problems.join("\n  ")); process.exit(1); }
    console.log("\nverify ok: " + manifest.zips.length + " zips match the manifest");
  } else {
    const names = { ["Hearthsquare-" + version() + ".zip"]: "Hearthsquare", ["Hearthsquare_LootData-" + version() + ".zip"]: "Hearthsquare_LootData" };
    if (process.argv.includes("--rebuild")) {
      // the old behaviour: rebuild from the working tree (no manifest, no checksums)
      const stages = [[build(true), "Hearthsquare"], [buildLootData(), "Hearthsquare_LootData"]];
      for (const [stage, name] of stages) {
        const target = path.join(WOW_ADDONS, name);
        fs.rmSync(target, { recursive: true, force: true });
        fs.cpSync(path.join(stage, name), target, { recursive: true });
        console.log("installed:", target);
      }
    } else {
      // The game gets exactly what the two release zips hold, once each matches the manifest.
      let manifest;
      try { manifest = readManifest(); } catch (e) { console.log("refusing: " + e.message); process.exit(1); }
      const problems = checkZips(manifest);
      for (const n of Object.keys(names)) if (!manifest.zips.some((z) => z.file === n)) problems.push("the manifest does not list " + n);
      if (problems.length) { console.log("refusing, the release zips do not match the manifest:\n  " + problems.join("\n  ") + "\nRun 'node tools/package.js release' again, or use install-release --rebuild."); process.exit(1); }
      // 'unpack <folder>' puts the same tree into a folder instead of the game
      const dest = mode === "unpack" ? path.resolve(process.argv[3] || "") : WOW_ADDONS;
      if (mode === "unpack" && !process.argv[3]) { console.log("usage: node tools/package.js unpack <empty or scratch folder>"); process.exit(1); }
      const tmp = path.join(dist, "stage-unpack");
      for (const [file, name] of Object.entries(names)) {
        unzip(path.join(dist, file), tmp);
        const target = path.join(dest, name);
        fs.rmSync(target, { recursive: true, force: true });
        fs.mkdirSync(dest, { recursive: true });
        fs.cpSync(path.join(tmp, name), target, { recursive: true });
        console.log((mode === "unpack" ? "unpacked: " : "installed: ") + target);
      }
      fs.rmSync(tmp, { recursive: true, force: true });
    }
    // The Sandbox add-on's folder is taken out of the game's AddOns: it is ours, and "install-dev" puts it back.
    if (mode === "install-release") {
      const sandbox = path.join(WOW_ADDONS, "Hearthsquare_Sandbox");
      if (fs.existsSync(sandbox)) { fs.rmSync(sandbox, { recursive: true, force: true }); console.log("removed:", sandbox); }
    }
  }
} else {
  console.log("usage: node tools/package.js release | dev | install-dev | install-release [--rebuild] | verify | unpack <folder>");
  process.exit(1);
}
