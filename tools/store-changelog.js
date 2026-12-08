// Cuts the text for a store's "Changelog" box out of CHANGELOG.md.
//
//   node tools/store-changelog.js            the newest version only
//   node tools/store-changelog.js 1.0.1      every version newer than 1.0.1
//
// The second form is for a store that missed a version: name the last version
// that store already has, and the text covers everything its players have not
// seen yet. The text is Markdown (CurseForge's changelog box is set to
// "Markdown": paste it as it is; headings and bullet points then show properly).
// It is written to dist/curseforge-changelog-<newest version>.md and printed.
//
// tools/publish-curseforge.js uses the same cut for the automatic uploads.
const fs = require("fs");
const path = require("path");

const root = path.join(__dirname, "..");

// One section per "## <version> (<date>)" heading of a changelog file, newest first.
function sections(file) {
  const text = fs.readFileSync(file, "utf8").replace(/\r\n/g, "\n");
  const out = [];
  for (const part of text.split(/\n(?=## )/)) {
    const m = part.match(/^## (\d+\.\d+\.\d+)\b/);
    if (m) out.push({ version: m[1], body: part.trim() });
  }
  return out;
}

// The store text: the newest version, or every version newer than `since`.
// Gives { text, versions } or throws an Error that says what is wrong.
function cut(file, since) {
  const all = sections(file);
  if (!all.length) throw new Error("No \"## <version>\" heading found in " + path.basename(file));
  let take = all.slice(0, 1);
  if (since) {
    const at = all.findIndex((s) => s.version === since);
    if (at < 0) throw new Error(path.basename(file) + " has no version " + since);
    if (at === 0) throw new Error(since + " is the newest version: nothing is newer.");
    take = all.slice(0, at);
  }
  const text = take.map((s) => s.body).join("\n\n") + "\n";
  const dashes = [String.fromCharCode(0x2013), String.fromCharCode(0x2014)];
  if (dashes.some((d) => text.includes(d))) throw new Error("The text holds an en or em dash. Fix " + path.basename(file) + " first.");
  return { text, versions: take.map((s) => s.version) };
}

module.exports = { sections, cut };

if (require.main === module) {
  let got;
  try {
    got = cut(path.join(root, "CHANGELOG.md"), process.argv[2]);
  } catch (e) {
    console.error(e.message);
    process.exit(1);
  }
  const dist = path.join(root, "dist");
  fs.mkdirSync(dist, { recursive: true });
  const file = path.join(dist, "curseforge-changelog-" + got.versions[0] + ".md");
  fs.writeFileSync(file, got.text);
  console.log(got.text);
  console.log("-> " + path.relative(root, file) + " (" + got.versions.join(", ") + ")");
}
