-- Social pages: every player designs their own page (blocks, background, frame),
-- seen by guildmates and friends who run Hearthsquare.
-- Pages are never broadcast: they're fetched when someone looks, only if
-- unchanged copies aren't already stored, and kept small (about 3 KB).
local _, HSQ = ...
local Pages = HSQ:NewModule("Pages")
local Util, Encode, Hash, Settings = HSQ.Util, HSQ.Encode, HSQ.Hash, HSQ.Settings

Pages.MAX_BYTES = 3072      -- as sent (compressed when the game can)
Pages.MAX_RAW = 8192        -- as it is, before any compression
Pages.FUTURE_SLACK = 300    -- seconds a copy's date may be ahead of this computer's clock
Pages.MAX_BLOCKS = 12
Pages.MAX_BIO = 500
Pages.MAX_NOTES = 20

Pages.BLOCK_TYPES = { "about", "chars", "showcase", "guestbook", "text", "picture" }
Pages.BLOCK_LABEL = { about = "About me", chars = "Characters and roles", showcase = "Showcase", guestbook = "Guestbook and kudos",
  text = "Text", picture = "Picture" }

-- In-game art only (referenced by path, never copied).
local LS = "Interface\\Glues\\LoadingScreens\\"
Pages.BACKGROUNDS = {
  { key = "stormwind", label = "Stormwind", path = LS .. "LoadScreenStormwind" },
  { key = "ironforge", label = "Ironforge", path = LS .. "LoadScreenIronforge" },
  { key = "darnassus", label = "Darnassus", path = LS .. "LoadScreenDarnassus" },
  { key = "orgrimmar", label = "Orgrimmar", path = LS .. "LoadScreenOrgrimmar" },
  { key = "thunderbluff", label = "Thunder Bluff", path = LS .. "LoadScreenThunderBluff" },
  { key = "undercity", label = "Undercity", path = LS .. "LoadScreenUndercity" },
  { key = "duskwood", label = "Duskwood", path = LS .. "LoadScreenDuskwood" },
  { key = "dalaran", label = "Dalaran", path = LS .. "LoadScreenDalaran" },
  { key = "moltencore", label = "Molten Core", path = LS .. "LoadScreenMoltenCore" },
  { key = "blackrock", label = "Blackrock Spire", path = LS .. "LoadScreenBlackrockSpire" },
  { key = "scholomance", label = "Scholomance", path = LS .. "LoadScreenScholomance" },
  { key = "deadmines", label = "The Deadmines", path = LS .. "LoadScreenDeadmines" },
  { key = "hyjal", label = "Mount Hyjal", path = LS .. "LoadScreenHyjal" },
  { key = "kalimdor", label = "Kalimdor", path = LS .. "LoadScreenKalimdor" },
  { key = "eastern", label = "Eastern Kingdoms", path = LS .. "LoadScreenEasternKingdom" },
}
-- The backdrops a player may pick: the list without the places the game does not
-- have (Atlas.CLASSIC_RAIDS). A page that already holds one still shows it.
function Pages.VisibleBackgrounds()
  local out = {}
  for _, b in ipairs(Pages.BACKGROUNDS) do
    if not (HSQ.Atlas and HSQ.Atlas.Hidden and HSQ.Atlas.Hidden(b.label)) then out[#out + 1] = b end
  end
  return out
end
Pages.FRAMES = {
  { key = "gold", label = "Gold", edge = "Interface\\DialogFrame\\UI-DialogBox-Border", size = 24 },
  { key = "slim", label = "Slim", edge = "Interface\\Tooltips\\UI-Tooltip-Border", size = 16 },
  { key = "guild", label = "Guild colors", edge = "Interface\\Tooltips\\UI-Tooltip-Border", size = 16, guild = true },
}
-- The frame nobody sells: what a page falls back to when its own frame is one
-- the guild's store sells and its owner has not bought.
Pages.FREE_FRAME = "slim"
-- Scenes for the character: our painted town plates and dungeon and raid plates.
--   key "town:<town key>" or "place:<map id>"
function Pages.Scenes()
  local out = {}
  local media = HSQ.MediaData or {}
  for _, t in ipairs(HSQ.Towns and HSQ.Towns.LIST or {}) do
    if media.towns and media.towns[t.key] then out[#out + 1] = { key = "town:" .. t.key, label = HSQ.L[t.name] } end
  end
  if media.towns and media.towns.friends then out[#out + 1] = { key = "town:friends", label = HSQ.L["Friends' Hearth"] } end
  local places = {}
  for map in pairs(media.places or {}) do
    -- only places the Atlas holds: a painting of a raid the game does not have
    -- (Atlas.CLASSIC_RAIDS) is not offered, and nothing is listed as a bare number
    local inst = HSQ.Atlas and HSQ.Atlas:Instance(map)
    if inst then places[#places + 1] = { key = "place:" .. map, label = HSQ.Atlas:DisplayName(inst) } end
  end
  table.sort(places, function(a, b) return a.label < b.label end)
  for _, p in ipairs(places) do out[#out + 1] = p end
  return out
end

-- Backdrops: upright paintings made for the character page and nothing else
-- (docs/BACKDROPS-PLAN.md; the user, 2026-12-04: a town map seen from above does
-- not suit a standing figure). Seen at eye level, with open ground in the lower
-- middle for the figure. Listed in this order in the page editor.
Pages.BACKDROPS = {
  { key = "hearth", label = "Tavern hearth" }, { key = "gate", label = "City gate at dusk" },
  { key = "clearing", label = "Forest clearing" }, { key = "pass", label = "Snowy mountain pass" },
  { key = "dock", label = "Harbor dock" }, { key = "ruins", label = "Desert ruins" },
  { key = "camp", label = "War camp" }, { key = "throne", label = "Throne hall" },
  { key = "graveyard", label = "Moonlit graveyard" }, { key = "study", label = "Wizard's study" },
  { key = "forge", label = "Forge" }, { key = "temple", label = "Jungle temple" },
}
Pages.BACKDROP_ASPECT = 0.8         -- width / height of the painting
Pages.BACKDROP_BAND = { 0.20, 0.60 } -- the 2:1 band that stands for it where a wide picture is wanted

-- The backdrops this build has paintings for: { { key = "back:hearth", label } }.
function Pages.Backdrops()
  local out = {}
  local media = HSQ.MediaData or {}
  for _, b in ipairs(Pages.BACKDROPS) do
    if media.backdrops and media.backdrops[b.key] then out[#out + 1] = { key = "back:" .. b.key, label = HSQ.L[b.label] } end
  end
  return out
end

-- The texture and crop for a scene key (nil when the Hearthsquare look is off).
-- A wide picture, 2:1 (3:2 for a town): of a backdrop it is the band in the middle.
function Pages.SceneTexture(key)
  if type(key) ~= "string" then return nil end
  local kind, id = key:match("^(%a+):(.+)$")
  if kind == "back" then
    local media = HSQ.MediaData
    local file = media and media.backdrops and media.backdrops[id]
    if file and HSQ.Skin and HSQ.Skin:Enabled() then
      return media.root .. file, 0, 1, Pages.BACKDROP_BAND[1], Pages.BACKDROP_BAND[2]
    end
    return nil
  end
  if kind == "town" and HSQ.Towns.PlateTexture then
    local path, bottom = HSQ.Towns.PlateTexture(id)
    if path then return path, 0, 1, 0, bottom or 1 end
  elseif kind == "place" and HSQ.Skin then
    local path = HSQ.Skin:PlacePlate(tonumber(id))
    if path then return path, 0, 1, 0, 1 end
  end
end

---------------------------------------------------------------------------
-- The banner over the Friends' Hall (each character's own choice, seen only
-- by that player): any painting from the scene list, or a picture of their own.
---------------------------------------------------------------------------
Pages.DEFAULT_BANNER = "town:friends"
Pages.OWN_BANNER = "file" -- the "My own picture" choice; saved as "file:<file name>"
-- Own pictures live in a folder of their own, so updating Hearthsquare never removes them.
Pages.BANNER_FOLDER = "Interface\\AddOns\\HearthsquareBanners\\"

-- A file name the player typed, made safe: letters, numbers, spaces, - and _,
-- ending in .tga or .blp (".tga" is added when left off). nil when it can't be used.
function Pages.BannerFile(name)
  if type(name) ~= "string" then return nil end
  name = Util.Trim(name)
  local base, ext = name:match("^([%w _%-]+)%.(%a+)$")
  if not base then base, ext = name:match("^([%w _%-]+)$"), "tga" end
  if not base or #base > 60 then return nil end
  ext = ext:lower()
  if ext ~= "tga" and ext ~= "blp" then return nil end
  return base .. "." .. ext
end

-- The picture for a banner choice: { path, l, r, t, b, natural } (natural = its
-- width / height), or nil when there is nothing to show for it.
function Pages.BannerArt(key)
  if type(key) ~= "string" then return nil end
  local file = key:match("^file:(.+)$")
  if file then
    file = Pages.BannerFile(file)
    return file and { path = Pages.BANNER_FOLDER .. file, l = 0, r = 1, t = 0, b = 1, natural = 2, own = true } or nil
  end
  local path, l, r, t, b = Pages.SceneTexture(key)
  if path then return { path = path, l = l, r = r, t = t, b = b, natural = key:sub(1, 5) == "town:" and 1.5 or 2 } end
end

-- My banner: the one I chose while it can still be shown, else the default.
function Pages.Banner()
  local key = HSQ.DB.char and HSQ.DB.char.friendsBanner
  if type(key) == "string" and Pages.BannerArt(key) then return key end
  return Pages.DEFAULT_BANNER
end

-- Choose a banner (nil = back to the default). Returns true, or nil when the choice can't be used.
function Pages.SetBanner(key)
  if key ~= nil then
    local file = type(key) == "string" and key:match("^file:(.+)$")
    if file then
      file = Pages.BannerFile(file)
      if not file then return nil end
      key = "file:" .. file
    elseif type(key) ~= "string" or #key > 40 or not key:match("^%a+:[%w_%-]+$") then
      return nil
    end
  end
  HSQ.DB.char.friendsBanner = key ~= Pages.DEFAULT_BANNER and key or nil
  HSQ:Fire("BANNER_CHANGED")
  return true
end

-- The default scene: your guild's town.
function Pages.DefaultScene()
  local t = HSQ.Town and HSQ.Town.Current and HSQ.Town:Current()
  return "town:" .. (t and t.key or "stormwind")
end

-- What stands behind the character on a page that names no scene: the tavern
-- hearth, or the guild's town in a build without the backdrops.
function Pages.DefaultBackdrop()
  if Pages.SceneTexture("back:hearth") then return "back:hearth" end
  return Pages.DefaultScene()
end

-- The whole picture of a scene for the character pane: path, l, r, t, b and the
-- shape of that part (width / height). A backdrop is used whole.
function Pages.SceneFull(key)
  local path, l, r, t, b = Pages.SceneTexture(key)
  if not path then return nil end
  local kind = key:match("^(%a+):")
  if kind == "back" then return path, 0, 1, 0, 1, Pages.BACKDROP_ASPECT end
  return path, l, r, t, b, kind == "town" and 1.5 or 2
end

-- The part of a picture that fills a pane of another shape without stretching:
-- l, r, t, b. A wider picture loses its sides; a taller one loses mostly its top,
-- so the ground the figure stands on stays.
function Pages.FitScene(l, r, t, b, natural, paneAspect)
  if type(natural) ~= "number" or natural <= 0 or type(paneAspect) ~= "number" or paneAspect <= 0 then
    return l, r, t, b
  end
  if paneAspect < natural then
    local keep = (r - l) * paneAspect / natural
    local mid = (l + r) / 2
    return mid - keep / 2, mid + keep / 2, t, b
  elseif paneAspect > natural then
    local cut = (b - t) * (1 - natural / paneAspect)
    return l, r, t + cut * 0.7, b - cut * 0.3
  end
  return l, r, t, b
end

---------------------------------------------------------------------------
-- The look of the character pane (pure). A page may say how its backdrop is
-- lit and how its character stands: four digits in one short field, "look".
--   1: brightness of the backdrop   1 bright, 2 normal, 3 dim
--   2: color of the light           0 none, 1 warm, 2 cold, 3 moonlight
--   3: size of the character        1 smallest ... 3 normal ... 5 largest
--   4: turn of the character        0 facing you, then eighths of a full turn
-- A page without the field looks as every page did before ("2030").
---------------------------------------------------------------------------
Pages.LOOK_DEFAULT = "2030"
Pages.LOOK_PATTERN = "^[1-3][0-3][1-5][0-7]$"
Pages.BRIGHTNESS = {
  { value = 1, label = "Bright", shade = 0.04 },
  { value = 2, label = "Normal", shade = 0.25 },
  { value = 3, label = "Dim", shade = 0.52 },
}
Pages.LIGHTS = {
  { value = 0, label = "No color", color = { 1, 1, 1 } },
  { value = 1, label = "Warm firelight", color = { 1, 0.84, 0.62 } },
  { value = 2, label = "Cold daylight", color = { 0.72, 0.86, 1 } },
  { value = 3, label = "Moonlight", color = { 0.56, 0.64, 0.96 } },
}
-- (zoom is the distance of the camera: smaller is nearer, so the character is larger)
Pages.SIZES = {
  { value = 1, label = "Smallest", zoom = 1.3 },
  { value = 2, label = "Smaller", zoom = 1.15 },
  { value = 3, label = "Normal size", zoom = 1 },
  { value = 4, label = "Larger", zoom = 0.85 },
  { value = 5, label = "Largest", zoom = 0.7 },
}
Pages.TURNS = {
  { value = 0, label = "Facing you" },
  { value = 1, label = "Turned 45 degrees" },
  { value = 2, label = "Turned 90 degrees" },
  { value = 3, label = "Turned 135 degrees" },
  { value = 4, label = "Back to you" },
  { value = 5, label = "Turned 225 degrees" },
  { value = 6, label = "Turned 270 degrees" },
  { value = 7, label = "Turned 315 degrees" },
}

-- The four choices of a look, as numbers: brightness, light, size, turn.
-- Anything that is not exactly four digits in their ranges gives the usual look.
function Pages.Look(text)
  if type(text) ~= "string" or not text:match(Pages.LOOK_PATTERN) then text = Pages.LOOK_DEFAULT end
  return tonumber(text:sub(1, 1)), tonumber(text:sub(2, 2)), tonumber(text:sub(3, 3)), tonumber(text:sub(4, 4))
end

-- The field for four choices: nil for the usual look, so a page that changes
-- nothing carries nothing.
function Pages.MakeLook(brightness, light, size, turn)
  local text = string.format("%d%d%d%d", tonumber(brightness) or 2, tonumber(light) or 0, tonumber(size) or 3, tonumber(turn) or 0)
  if not text:match(Pages.LOOK_PATTERN) or text == Pages.LOOK_DEFAULT then return nil end
  return text
end

-- A look with one of its four choices changed (place 1 to 4).
function Pages.WithLook(text, place, value)
  local parts = { Pages.Look(text) }
  if parts[place] then parts[place] = value end
  return Pages.MakeLook(parts[1], parts[2], parts[3], parts[4])
end

-- What the pane does with a look: how dark the veil over the backdrop is, the
-- colour of the light, the camera's distance and the way the character faces.
function Pages.LookValues(text)
  local brightness, light, size, turn = Pages.Look(text)
  local out = { shade = 0.25, color = { 1, 1, 1 }, tinted = light ~= 0, zoom = 1, facing = turn * math.pi / 4 }
  for _, b in ipairs(Pages.BRIGHTNESS) do if b.value == brightness then out.shade = b.shade end end
  for _, l in ipairs(Pages.LIGHTS) do if l.value == light then out.color = l.color end end
  for _, s in ipairs(Pages.SIZES) do if s.value == size then out.zoom = s.zoom end end
  return out
end

Pages.VISIBILITY = { "guild", "friends", "anyone" }
Pages.VISIBILITY_LABEL = { guild = "Guild only", friends = "Guild and friends", anyone = "Anyone with Hearthsquare" }

Settings:Define({
  key = "downloadPages", category = "privacy", default = true,
  label = "Download other players' pages",
  help = "On: see the pages other players designed. Off: see a basic page for everyone (name, class, rank, characters) and download nothing.",
})
Settings:Define({
  key = "pageCache", category = "advanced", type = "choice", default = 300,
  choices = { { value = 100, label = "100 pages" }, { value = 300, label = "300 pages" }, { value = 600, label = "600 pages" } },
  label = "Pages kept",
  help = "How many downloaded social pages are stored on this computer. The least recently viewed go first; pages not viewed for 30 days expire.",
})

---------------------------------------------------------------------------
-- My page
---------------------------------------------------------------------------
local function defaultPage()
  return {
    v = 1, bio = "", pronouns = nil, bg = "stormwind", frame = "gold", visibility = "guild",
    blocks = { { type = "about" }, { type = "chars" }, { type = "showcase", items = {} }, { type = "guestbook" } },
    guestbook = {}, kudos = 0,
  }
end

function Pages:Mine()
  HSQ.DB.char.page = HSQ.DB.char.page or defaultPage()
  return HSQ.DB.char.page
end

function Pages.Size(page)
  local ok, s = pcall(Encode.Serialize, page)
  if not ok then return math.huge end
  local packed = Encode.Compress(s)
  return #packed
end

function Pages.Fingerprint(page)
  return Hash.Short(Encode.Serialize(page))
end

-- A number from someone else's data, kept within sane bounds (nil when it is none).
local function bounded(v, lo, hi)
  v = tonumber(v)
  if not v or v ~= v then return nil end
  return math.floor(math.max(lo, math.min(hi, v)))
end

local function known(list, key)
  for _, x in ipairs(list) do if x.key == key then return true end end
  return false
end

-- A mark or a line a page names: kept only when it is a key from the guild
-- store's catalogue of that kind ("mark:star", "line:keeper"), nothing else.
local function cosmetic(v, kind)
  if type(v) ~= "string" or #v > 32 or not v:match("^%l+:%l+$") then return nil end
  local Crowns = HSQ.Crowns
  local c = Crowns and Crowns.Cosmetic and Crowns.Cosmetic(v)
  return c ~= nil and c.kind == kind and v or nil
end

-- Clean a page: only known fields, within limits. Returns the cleaned page or nil, reason.
-- Nothing a page carries survives unless it is named here.
function Pages.Sanitize(p)
  if type(p) ~= "table" then return nil, "not a page" end
  local out = { v = 1, kudos = bounded(p.kudos, 0, 1e6) or 0, guestbook = {}, blocks = {} }
  out.bio = type(p.bio) == "string" and p.bio:sub(1, Pages.MAX_BIO) or ""
  out.pronouns = type(p.pronouns) == "string" and p.pronouns:sub(1, 20) or nil
  out.bg = known(Pages.BACKGROUNDS, p.bg) and p.bg or "stormwind"
  out.scene = type(p.scene) == "string" and #p.scene <= 32 and p.scene or nil
  -- four digits, each within its range, or nothing (the usual look is not carried)
  out.look = type(p.look) == "string" and p.look:match(Pages.LOOK_PATTERN) and p.look ~= Pages.LOOK_DEFAULT and p.look or nil
  out.frame = known(Pages.FRAMES, p.frame) and p.frame or "gold"
  -- what the page asks to show beside and under its owner's name; whether the
  -- owner may is decided by whoever looks (Pages.Flair), never by the page
  out.mark = cosmetic(p.mark, "mark")
  out.line = cosmetic(p.line, "line")
  out.visibility = (p.visibility == "guild" or p.visibility == "friends" or p.visibility == "anyone") and p.visibility or "guild"
  -- which statistics the owner shows and pins, and the road's few numbers (World/PlayerStats.lua)
  out.stats = HSQ.PlayerStats and HSQ.PlayerStats.Clean(p.stats) or nil
  -- the talents of the build the owner plays (Guild/Talents.lua): added below, after the
  -- page's own limits (the part has limits of its own, and an older Hearthsquare never
  -- counted it)
  local talents = HSQ.Talents and HSQ.Talents.Clean(p.talents) or nil
  local valid = {}
  for _, t in ipairs(Pages.BLOCK_TYPES) do valid[t] = true end
  for _, b in ipairs(type(p.blocks) == "table" and p.blocks or {}) do
    if #out.blocks >= Pages.MAX_BLOCKS then break end
    if type(b) == "table" and valid[b.type] then
      local nb = { type = b.type, wide = b.wide and true or nil }
      if type(b.text) == "string" then nb.text = b.text:sub(1, 300) end
      if type(b.title) == "string" then nb.title = b.title:sub(1, 40) end
      if type(b.pic) == "string" then nb.pic = b.pic:sub(1, 40) end
      if type(b.items) == "table" then
        nb.items = {}
        for i, link in ipairs(b.items) do if i <= 6 and type(link) == "string" and #link < 200 then nb.items[i] = link end end
      end
      out.blocks[#out.blocks + 1] = nb
    end
  end
  for i, n in ipairs(type(p.guestbook) == "table" and p.guestbook or {}) do
    if i <= Pages.MAX_NOTES and type(n) == "table" and type(n.from) == "string" and type(n.text) == "string" then
      out.guestbook[#out.guestbook + 1] = { from = n.from:sub(1, 24), text = n.text:sub(1, 140), t = bounded(n.t, 0, 1e11) }
    end
  end
  -- Two limits: the page as it is (so a long run of one letter, which packs
  -- down to nothing, does not pass), and the page as it travels.
  local ok, raw = pcall(Encode.Serialize, out)
  if not ok or #raw > Pages.MAX_RAW then return nil, "too large" end
  if Pages.Size(out) > Pages.MAX_BYTES then return nil, "too large" end
  out.talents = talents
  return out
end

-- When my page last changed (so copies passed around can tell old from new).
function Pages:MineTime() return HSQ.DB.char.pageTime or 1 end -- 1: never edited, still newer than nothing
-- why = "guest": changed by a visitor (a note or kudos). Profiles then does not
-- send the whole profile to the guild at once.
local function touched(why)
  HSQ.DB.char.pageTime = Util.Now()
  HSQ:Fire("PAGE_UPDATED", HSQ.Members.me, why)
end

function Pages:SaveMine(page)
  local clean, why = Pages.Sanitize(page)
  if not clean then return nil, why end
  -- a frame, mark or line I may not use is not saved (others would not show it anyway)
  local Crowns, me = HSQ.Crowns, HSQ.Members.me
  if Crowns and Crowns.CanUse and me then
    if clean.mark and not Crowns:CanUse(me, clean.mark) then clean.mark = nil end
    if clean.line and not Crowns:CanUse(me, clean.line) then clean.line = nil end
    if not Crowns:CanUse(me, "frame:" .. clean.frame) then clean.frame = Pages.FREE_FRAME end
  end
  -- the statistics part is not the editor's: what the page holds now stays
  -- (the editor works on a copy made when it was opened)
  local now = HSQ.DB.char.page
  clean.stats = HSQ.PlayerStats and HSQ.PlayerStats.Clean(type(now) == "table" and now.stats or nil) or nil
  -- ... and neither is the talents part (Guild/Talents.lua reads it from the game)
  clean.talents = HSQ.Talents and HSQ.Talents.Clean(type(now) == "table" and now.talents or nil) or nil
  HSQ.DB.char.page = clean
  touched()
  return true
end

-- Which statistics my page shows and pins (World/PlayerStats.lua). why =
-- "quiet": the road's numbers were brought up to date; the page is not sent
-- to the guild for that alone.
function Pages:SetStats(stats, why)
  local page = self:Mine()
  local was = page.stats
  page.stats = HSQ.PlayerStats and HSQ.PlayerStats.Clean(stats) or nil
  if Pages.Size(page) > Pages.MAX_BYTES then
    page.stats = was
    return nil, "too large"
  end
  touched(why)
  return true
end

-- The talents of the build I play (Guild/Talents.lua), kept on my page. They stay on it
-- whether or not I share them: what leaves this computer is decided in Pages:Outgoing.
-- why = "quiet": read at login; the page is not sent to the guild for that alone.
function Pages:SetTalents(build, why)
  local page = self:Mine()
  page.talents = HSQ.Talents and HSQ.Talents.Clean(build) or nil
  touched(why)
  return true
end

-- My page as it leaves this computer. The statistics part goes to guildmates
-- only, and not at all while I keep my statistics private. The talents part goes to
-- everybody who may see the page, while I share my talents (Talents:Outgoing: the
-- build, a note that I keep it private, or nothing).
-- asker: who asked for it (nil = the guild). plain: the asker's Hearthsquare
-- does not know the statistics part (it would drop it, and its fingerprint is of a page
-- without it). noTalents: the same for the talents part.
function Pages:Outgoing(asker, plain, noTalents)
  local page = self:Mine()
  local guild = asker == nil or HSQ.Members:Get(asker) ~= nil
  local stats = page.stats ~= nil and guild and not plain and HSQ.Privacy:Allows("stats") and page.stats or nil
  local talents = not noTalents and HSQ.Talents and HSQ.Talents:Outgoing(page.talents) or nil
  if stats == page.stats and talents == nil and page.talents == nil then return page end
  local out = {}
  for k, v in pairs(page) do out[k] = v end
  out.stats, out.talents = stats, talents
  return out
end

---------------------------------------------------------------------------
-- Other players' pages (cache)
---------------------------------------------------------------------------
local function cache()
  local acc = HSQ.DB:Account()
  if not acc then return {} end
  acc.pages = acc.pages or {}
  return acc.pages
end

function Pages:Cached(name)
  if name == HSQ.Members.me then return self:Mine() end
  if HSQ.Privacy:Asked(name, "page") then return nil end
  local c = cache()[name]
  if c then c.seen = Util.Now() end
  return c and c.page
end

-- When the stored copy of someone's page was made by its owner (nil if none).
function Pages:Forget(name)
  local c = cache()
  if c[name] then c[name] = nil; HSQ:Fire("PAGE_UPDATED", name) end
end
HSQ.Privacy:OnForget("page", function(name) Pages:Forget(name) end)
-- a member asked to keep their statistics private: the copy of their page loses that part
HSQ.Privacy:OnForget("stats", function(name)
  local c = cache()[name]
  if c and type(c.page) == "table" and c.page.stats ~= nil then
    c.page.stats = nil
    c.fp = Pages.Fingerprint(c.page)
    HSQ:Fire("PAGE_UPDATED", name)
  end
end)

function Pages:CachedTime(name)
  local c = cache()[name]
  return c and c.pt
end

-- The stored copy and its time, without counting it as viewed (for passing on).
function Pages:CachedCopy(name)
  local c = cache()[name]
  if c then return c.page, c.pt end
end

-- Who passed on the stored copy (nil when it came from the owner).
function Pages:CachedVia(name)
  local c = cache()[name]
  return c and c.via
end

---------------------------------------------------------------------------
-- Cosmetics from the guild store: frames, marks and lines
--
-- A page only says what its owner would like to show. Whether they may is
-- checked here, on the computer of whoever looks, against the guild's own
-- records (Crowns:CanUse): a page that claims a mark its owner never bought
-- shows nothing.
---------------------------------------------------------------------------
-- The copy of a member's page this computer holds, without counting it as
-- viewed (mine: the one I keep). nil when there is none to show.
local function held(name)
  if type(name) ~= "string" then return nil end
  if name == HSQ.Members.me then return HSQ.DB.char and HSQ.DB.char.page or nil end
  if not Settings:Get("downloadPages") or HSQ.Privacy:Asked(name, "page") then return nil end
  local c = cache()[name]
  return c and c.page or nil
end

-- May this member show this frame ("gold")? Free until the guild's store sells it.
function Pages.FrameAllowed(name, frame)
  local Crowns = HSQ.Crowns
  if type(frame) ~= "string" or not known(Pages.FRAMES, frame) then return false end
  if not (Crowns and Crowns.CanUse) then return true end
  return Crowns:CanUse(name, "frame:" .. frame) and true or false
end

-- The frame to draw around a member's page: their choice when they may use it.
function Pages.Frame(name)
  local page = held(name)
  local frame = type(page) == "table" and page.frame or nil
  if frame and Pages.FrameAllowed(name, frame) then return frame end
  return Pages.FREE_FRAME
end

-- What to show with a member's name: { mark = icon path or nil, line = text or nil }.
-- Cheap enough for lists: two look-ups in records already worked out.
function Pages.Flair(name)
  local out = {}
  local Crowns = HSQ.Crowns
  local page = held(name)
  if type(page) ~= "table" or not (Crowns and Crowns.CanUse and Crowns.Cosmetic) then return out end
  local mark = cosmetic(page.mark, "mark")
  if mark and Crowns:CanUse(name, mark) then out.mark = Crowns.Cosmetic(mark).icon end
  local line = cosmetic(page.line, "line")
  if line and Crowns:CanUse(name, line) then out.line = HSQ.L[Crowns.Cosmetic(line).label] end
  return out
end

-- Store a copy shared with the guild. via = who passed it on (nil = the owner).
-- A passed-on copy never replaces a newer one or the owner's own.
function Pages:StoreShared(owner, page, pt, via)
  if type(owner) ~= "string" or owner == "" or owner == HSQ.Members.me then return false end -- mine is the one I keep
  local clean = Pages.Sanitize(page)
  if not clean then return false end
  local c = cache()
  -- a member who asked to keep their page private: no copy is kept
  if HSQ.Privacy:Asked(owner, "page") then c[owner] = nil; return false end
  -- ... and one who keeps their statistics private: the page is kept without that part
  if HSQ.Privacy:Asked(owner, "stats") then clean.stats = nil end
  local old = c[owner]
  local now = Util.Now()
  if type(pt) ~= "number" or pt ~= pt or pt < 0 then pt = nil end
  if via then
    -- a copy somebody passed on: never over the owner's own copy, never over a
    -- newer one, and never dated in the future (it would beat every later copy)
    if (pt or 0) > now + Pages.FUTURE_SLACK then return false end
    if old and (not old.via or (pt or 0) <= (old.pt or 0)) then return false end
  elseif pt and pt > now then
    pt = now -- the owner's clock runs ahead: their copy still counts, dated now
  end
  c[owner] = { page = clean, fp = Pages.Fingerprint(clean), t = Util.Now(), seen = old and old.seen or Util.Now(), pt = pt, via = via }
  self:Trim()
  HSQ:Fire("PAGE_UPDATED", owner)
  return true
end

function Pages:Trim()
  local c = cache()
  local names, now = {}, Util.Now()
  for n, v in pairs(c) do
    if now - (v.seen or v.t or 0) > 30 * 86400 then c[n] = nil else names[#names + 1] = n end
  end
  local max = Settings:Get("pageCache") or 300
  if #names > max then
    table.sort(names, function(a, b) return (c[a].seen or 0) < (c[b].seen or 0) end)
    for i = 1, #names - max do c[names[i]] = nil end
  end
end

-- Ask the owner for their page (only if downloading is on).
function Pages:Fetch(name)
  if name == HSQ.Members.me or not Settings:Get("downloadPages") then return false end
  local c = cache()[name]
  -- (s: I know the statistics part of a page; k: and the talents part)
  local data = { fp = c and c.fp, s = 1, k = 1 }
  -- an answer ("SP") is only taken from somebody I asked
  self.asked = self.asked or {}
  if Util.Count(self.asked) > 200 then self.asked = {} end
  self.asked[name] = GetTime()
  local bn = HSQ.Comm.bnIds[name]
  if bn then return HSQ.Comm:SendBN("SQ", data, bn, "NORMAL") end
  return HSQ.Comm:Send("SQ", data, "WHISPER", name, "NORMAL")
end

-- May this person see my page?
function Pages:Allowed(name)
  if not HSQ.Privacy:Allows("page") then return false end
  local vis = self:Mine().visibility
  local guildmate = HSQ.Members:Get(name) ~= nil
  if vis == "guild" then return guildmate end
  if vis == "friends" then return guildmate or HSQ.Friends:IsFriend(name) end
  return true
end

-- The basic page, built from what we already know (no download).
function Pages:Basic(name)
  local m = HSQ.Members:Get(name)
  local main = HSQ.Alts:MainOf(name)
  local chars = HSQ.Alts:AltsOf(main)
  table.insert(chars, 1, main)
  return {
    basic = true, bio = "", bg = "stormwind", frame = "slim",
    blocks = { { type = "chars" } }, guestbook = {}, kudos = 0,
    info = m and { level = m.level, class = m.class, rank = m.rankName } or nil, chars = chars,
  }
end

---------------------------------------------------------------------------
-- Guestbook and kudos (kept by the page owner)
---------------------------------------------------------------------------
function Pages:LeaveNote(name, text)
  text = Util.Trim(text or ""):sub(1, 140)
  if text == "" then return false end
  local bn = HSQ.Comm.bnIds[name]
  if bn then return HSQ.Comm:SendBN("SG", { text = text }, bn) end
  return HSQ.Comm:Send("SG", { text = text }, "WHISPER", name)
end

function Pages:GiveKudos(name)
  local bn = HSQ.Comm.bnIds[name]
  if bn then return HSQ.Comm:SendBN("SK", {}, bn) end
  return HSQ.Comm:Send("SK", {}, "WHISPER", name)
end

function Pages:AddNote(from, text)
  local page = self:Mine()
  local blocked = HSQ.DB.char.pageBlocked or {}
  if blocked[from] then return false end
  table.insert(page.guestbook, 1, { from = from, text = Util.Trim(text):sub(1, 140), t = Util.Now() })
  while #page.guestbook > Pages.MAX_NOTES do table.remove(page.guestbook) end
  touched("guest")
  return true
end

function Pages:DeleteNote(i, why)
  local page = self:Mine()
  if type(i) ~= "number" or not page.guestbook[i] then return false end
  table.remove(page.guestbook, i)
  touched(why)
  return true
end

-- An officer asks a guildmate's addon to remove one note from their page. The
-- note is named by who wrote it and when, never by its place in the list: the
-- officer may be looking at an older copy of the page.
function Pages:AskRemoveNote(owner, note)
  if type(note) ~= "table" or type(note.from) ~= "string" or type(note.t) ~= "number" then return false end
  return HSQ.Comm:Send("SX", { from = note.from, t = note.t }, "WHISPER", owner)
end

-- The note on my page that such a request names (its index), or nil.
function Pages:FindNote(from, t)
  if type(from) ~= "string" or type(t) ~= "number" then return nil end
  for i, n in ipairs(self:Mine().guestbook) do
    if n.from == from and n.t == t then return i end
  end
end

function Pages:AddKudos(from)
  local day = math.floor(Util.Now() / 86400)
  HSQ.DB.char.kudosDay = HSQ.DB.char.kudosDay or {}
  local key = from .. ":" .. day
  if HSQ.DB.char.kudosDay[key] then return false end -- one per person per day
  HSQ.DB.char.kudosDay[key] = true
  local page = self:Mine()
  page.kudos = (page.kudos or 0) + 1
  touched("guest")
  return true
end

function Pages:OnEnable()
  local Comm = HSQ.Comm
  -- Per asker: a request is looked at twice in ten seconds at most, and the
  -- whole page (a dozen packets or more) goes out once in thirty seconds.
  local lookLimit, pageLimit = Util.Limiter(10, 2), Util.Limiter(30)
  Comm:Register("SQ", function(d, sender, channel)
    if not lookLimit(sender) then return end
    if not Pages:Allowed(sender) then Comm:Reply("SP", { denied = true }, sender, channel); return end
    local mine = Pages:Outgoing(sender, not (type(d) == "table" and d.s == 1), not (type(d) == "table" and d.k == 1))
    local fp = Pages.Fingerprint(mine)
    if type(d) == "table" and d.fp == fp then Comm:Reply("SP", { fp = fp, same = true }, sender, channel); return end
    if not pageLimit(sender) then return end
    Comm:Reply("SP", { fp = fp, page = mine, pt = Pages:MineTime() }, sender, channel, "BULK")
  end)
  Comm:Register("SP", function(d, sender)
    if type(d) ~= "table" then return end
    -- only an answer to my own question: nobody pushes a page (or a "denied") at me
    local at = Pages.asked and Pages.asked[sender]
    if not at or GetTime() - at > 120 then return end
    local c = cache()
    if d.denied then
      c[sender] = nil
      HSQ:Fire("PAGE_UPDATED", sender, "denied")
    elseif d.same and c[sender] then
      c[sender].t = Util.Now()
      HSQ:Fire("PAGE_UPDATED", sender)
    elseif d.page then
      Pages:StoreShared(sender, d.page, tonumber(d.pt), nil)
    end
  end)
  Comm:Register("SG", function(d, sender)
    if type(d) == "table" and type(d.text) == "string" and Pages:Allowed(sender) then Pages:AddNote(sender, d.text) end
  end)
  Comm:Register("SK", function(_, sender) if Pages:Allowed(sender) then Pages:AddKudos(sender) end end)
  -- officers may remove abusive notes on guildmates' pages
  -- (the note is named by its writer and time: a place in the list would hit
  -- the wrong note whenever the officer's copy of the page is not the latest)
  Comm:Register("SX", function(d, sender)
    if type(d) == "table" and HSQ.Members:Has(sender) and HSQ.Permissions:Has(sender, "members.manage") then
      local i = Pages:FindNote(d.from, d.t)
      if i then Pages:DeleteNote(i, "guest") end
    end
  end)
end
