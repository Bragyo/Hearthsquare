// Uploads the release zips to CurseForge through its upload interface
// (https://support.curseforge.com, "CurseForge Upload API").
//
//   node tools/publish-curseforge.js --dry-run          shows what would be sent, sends nothing
//   node tools/publish-curseforge.js --check            asks CurseForge whether the token works and
//                                                       which number the game version has; sends no file
//   node tools/publish-curseforge.js                    uploads Hearthsquare and its Loot Data
//   ... --only main | --only lootdata                   one project only
//   ... --only loot                                     Hearthsquare Loot, the separate addon. It has a version
//                                                       of its own, so it goes up only when it is named here
//                                                       (build it first: node tools/package.js loot)
//   ... --since 1.0.1                                   the main project's text covers every version
//                                                       newer than 1.0.1 (when the store missed one)
//
// The zips must be built first (node tools/package.js release). What goes where is in
// tools/publish.config.json. The token is read from the environment (CF_API_TOKEN), is
// never printed and is never written anywhere: on GitHub it is a repository secret that
// only the owner of the CurseForge account made and saved.
//
// The same version must not be uploaded twice: CurseForge would show two files.
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const { cut, sections } = require("./store-changelog.js");

const root = path.join(__dirname, "..");
const config = JSON.parse(fs.readFileSync(path.join(__dirname, "publish.config.json"), "utf8"));
const args = process.argv.slice(2);
const flag = (name) => args.includes(name);
const value = (name) => (args.includes(name) ? args[args.indexOf(name) + 1] : undefined);

function stop(msg) {
  console.error("Stopped: " + msg);
  process.exit(1);
}

const dryRun = flag("--dry-run");
const checkOnly = flag("--check");
const only = value("--only");
const since = value("--since") || undefined;
if (only && !config.projects.some((p) => p.key === only)) stop("--only takes one of: " + config.projects.map((p) => p.key).join(", "));
if (since && !/^\d+\.\d+\.\d+$/.test(since)) stop("--since takes a version such as 1.0.1");

function tocVersion(rel) {
  const toc = fs.readFileSync(path.join(root, rel), "utf8");
  return (toc.match(/^## Version:\s*(\S+)/m) || [])[1];
}
const version = tocVersion("addon/Hearthsquare/Hearthsquare.toc");
if (!/^\d+\.\d+\.\d+$/.test(version || "")) stop("the toc's version is not three numbers: " + version);
if (tocVersion("addon/Hearthsquare_LootData/Hearthsquare_LootData.toc") !== version) stop("the two toc files carry different versions.");

// A project with "versionFrom" has a version of its own (Hearthsquare Loot); the others carry Hearthsquare's.
function versionOf(project) {
  if (!project.versionFrom) return version;
  const own = (fs.readFileSync(path.join(root, project.versionFrom), "utf8").match(/\bVERSION = "(\d+\.\d+\.\d+)"/) || [])[1];
  if (!own) stop("no version found in " + project.versionFrom);
  return own;
}
const fill = (text, project) => text.replace(/\{version\}/g, versionOf(project));

// The store text of one project for this version.
function changelogOf(project) {
  const file = path.join(root, project.changelog);
  const newest = fs.existsSync(file) ? (sections(file)[0] || {}).version : undefined;
  const wanted = versionOf(project);
  if (newest === wanted) return cut(file, project.key === "main" ? since : undefined).text;
  if (project.noChange) return fill(project.noChange, project);
  stop(project.changelog + " has no entry for " + wanted + " (its newest is " + newest + "). Write the entry first.");
}

// The zip of one project, checked against the release manifest.
function zipOf(project) {
  const name = fill(project.zip, project);
  const build = "node tools/package.js " + (project.versionFrom ? "loot" : "release"), list = project.manifest || "release-manifest.json";
  const file = path.join(root, "dist", name);
  if (!fs.existsSync(file)) stop("missing " + name + " in dist. Run: " + build);
  const manifestFile = path.join(root, "dist", list);
  if (!fs.existsSync(manifestFile)) stop("dist has no " + list + ". Run: " + build);
  const manifest = JSON.parse(fs.readFileSync(manifestFile, "utf8"));
  const entry = (manifest.zips || []).find((z) => z.file === name);
  const data = fs.readFileSync(file);
  const sum = crypto.createHash("sha256").update(data).digest("hex");
  if (!entry || entry.sha256 !== sum) stop(name + " does not match the release manifest. Build the release again.");
  return { name, data, sum };
}

// `optional`: gives null instead of stopping when CurseForge refuses or has no such page.
async function api(pathname, token, init, optional) {
  const res = await fetch(config.site + pathname, Object.assign({}, init, { headers: Object.assign({ "X-Api-Token": token }, (init && init.headers) || {}) }));
  const body = await res.text();
  if (!res.ok) {
    if (optional) return null;
    const hint = res.status === 401 || res.status === 403 ? " (the token is missing, wrong, or may not touch this project)" : "";
    stop("CurseForge answered " + res.status + hint + " for " + pathname + ": " + body.slice(0, 500));
  }
  try { return JSON.parse(body); } catch (e) {
    if (optional) return null;
    stop("CurseForge's answer for " + pathname + " is not JSON: " + body.slice(0, 200));
  }
}

// The number CurseForge gives the game version (config.gameVersion, e.g. "1.60.1").
async function gameVersionId(token) {
  if (config.gameVersionId) return config.gameVersionId;
  const all = await api("/api/game/versions", token);
  let hits = all.filter((v) => v.name === config.gameVersion);
  if (hits.length > 1) {
    // the same number in several flavours of the game: take the one of WoW Forever
    const types = (await api("/api/game/version-types", token, undefined, true)) || [];
    const forever = types.filter((t) => /forever/i.test(String(t.name) + " " + String(t.slug))).map((t) => t.id);
    const narrowed = hits.filter((v) => forever.includes(v.gameVersionTypeID));
    if (narrowed.length) hits = narrowed;
  }
  if (hits.length === 1) return hits[0].id;
  if (!hits.length) stop("CurseForge knows no game version named " + config.gameVersion + ". Set gameVersion in tools/publish.config.json.");
  stop("CurseForge has " + hits.length + " game versions named " + config.gameVersion + ": " + hits.map((v) => "id " + v.id + " (type " + v.gameVersionTypeID + ")").join(", ") + ". Put the right id into gameVersionId in tools/publish.config.json.");
}

async function main() {
  const projects = config.projects.filter((p) => (only ? p.key === only : !p.versionFrom));
  const jobs = projects.map((p) => ({ project: p, zip: zipOf(p), changelog: changelogOf(p) }));

  if (dryRun) {
    console.log("Dry run for version " + versionOf(projects[0]) + ": nothing is sent.\n");
    for (const j of jobs) {
      console.log("== " + j.project.name + " (project " + j.project.id + ")");
      console.log("file: " + j.zip.name + ", " + j.zip.data.length + " bytes, sha256 " + j.zip.sum.slice(0, 16) + "...");
      console.log("display name: " + fill(j.project.displayName, j.project) + ", " + config.releaseType + ", game version " + config.gameVersion);
      console.log("relations: " + (j.project.relations || []).map((r) => r.slug + " (" + r.type + ")").join(", "));
      console.log("changelog (markdown):\n" + j.changelog);
    }
    return;
  }

  const token = process.env.CF_API_TOKEN;
  if (!token) stop("no CurseForge token. On GitHub: save it as the repository secret CF_API_TOKEN.");
  const versionId = await gameVersionId(token);
  console.log("The token works. Game version " + config.gameVersion + " is id " + versionId + " on CurseForge.");
  if (checkOnly) return;

  for (const j of jobs) {
    const metadata = {
      changelog: j.changelog,
      changelogType: "markdown",
      displayName: fill(j.project.displayName, j.project),
      gameVersions: [versionId],
      releaseType: config.releaseType,
    };
    // The add-on links (Loot Data needs Hearthsquare). Set on every file, as the project defaults are not applied to API uploads for sure.
    if (j.project.relations && j.project.relations.length) metadata.relations = { projects: j.project.relations };
    const form = new FormData();
    form.append("metadata", JSON.stringify(metadata));
    form.append("file", new Blob([j.zip.data], { type: "application/zip" }), j.zip.name);
    const answer = await api("/api/projects/" + j.project.id + "/upload-file", token, { method: "POST", body: form });
    console.log("Uploaded " + j.zip.name + " to " + j.project.name + ": file id " + answer.id);
  }
}

main().catch((e) => stop(e && e.message ? e.message : String(e)));
