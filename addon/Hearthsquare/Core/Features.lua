-- Feature switches and performance profiles (NEXT-PLAN item 19).
--
-- A player chooses which features run. A switched-off feature handles no game
-- events, takes in and sends no addon messages of its own and runs no tickers.
--
-- HOW: every module registers its game events (HSQ:OnWoW), message types
-- (Comm:Register) and tickers (HSQ:Ticker) while its file loads or its
-- OnEnable runs, and Core/Init.lua notes the module as their owner. A feature
-- is a list of modules. Switching it off puts those modules to sleep
-- (HSQ.asleep): the event frame, Comm and the tickers drop their work in one
-- place, and the game is told to stop sending events nobody awake listens to.
-- Switching it on wakes them: nothing needs a reload, because every module
-- was enabled at login as always. A module that must tidy up may define
-- Module:OnFeature(on).
--
-- NEVER ASLEEP: the roster, rights, settings, the ledger and its syncing.
-- Every client stays a correct peer: record kinds stay registered, every
-- record is still checked, kept and passed on, whatever is switched off.
-- Notices between Hearthsquare's own parts (HSQ:On) are not dropped either:
-- they keep caches right and follow privacy changes, so a feature is correct
-- the moment it is switched back on.
--
-- DEFAULT: nothing is saved and everything runs, exactly as before this file.
-- Saved with the settings profile: shared by the characters on that profile,
-- or this character's own when "Settings for this character only" is on (a
-- raider and a bank character can then run different sets).
local _, HSQ = ...
local Features = HSQ:NewModule("Features")
local asleep, meterKey = HSQ.asleep, HSQ.meterKey

---------------------------------------------------------------------------
-- The features. modules: the modules that sleep. warn: switching it off asks
-- first. keys: Work.Meter job keys that are this feature's (its message types
-- are found by their owner).
---------------------------------------------------------------------------
Features.LIST = {
  { id = "loot", modules = { "Session", "Reserves", "RaidLoot", "RaidLootSetup", "RaidLootWindows", "RaidLootRaider", "LootLog" }, warn = true,
    label = "Loot sessions and reserves",
    line = "Loot sessions in a raid, your answers, and reserves." },
  { id = "raids", modules = { "Events", "Raids", "Reminder" },
    label = "Raid nights and events",
    line = "Event reminders, raid night tracking and attendance." },
  { id = "prepared", modules = { "Supplies", "Prepared", "Quartermaster" },
    label = "Be Prepared",
    line = "Raid consumables, ready checks and the guild's supplies." },
  { id = "gear", modules = { "Gear", "Enchants" },
    label = "Gear sharing",
    line = "Shares your gear and reads a guildmate's." },
  { id = "chat", modules = { "Chat" },
    label = "Guild chat in the Tavern",
    line = "Keeps guild and officer chat for the Tavern." },
  { id = "professions", modules = { "Professions" },
    label = "Artisan's Row",
    line = "Shares your recipes and profession cooldowns." },
  { id = "bank", modules = { "Bank" },
    label = "Guild bank contents",
    line = "Reads the guild bank when you open it." },
  { id = "pages", modules = { "Profiles", "Pages" },
    label = "Profiles and social pages",
    line = "Profiles, social pages, the guestbook and kudos." },
  { id = "friends", modules = { "Friends" },
    label = "Friends' Hall",
    line = "Finds your friends who use Hearthsquare." },
  { id = "finder", modules = { "Finder", "Lists" },
    label = "Adventurers' Gate",
    line = "Plans, the group finder, Wishlists and drop notes." },
  { id = "quests", modules = { "Quests" },
    label = "Dungeon quests",
    line = "Shares which dungeon quests you are on." },
  { id = "bounty", modules = { "Bounty" },
    label = "Bounty Board warnings",
    line = "Warns you about players on the Bounty Board." },
  { id = "people", modules = { "People" },
    label = "People I've Met",
    line = "A private book of players you group and trade with." },
  { id = "legends", modules = { "Legends", "Heroes" },
    label = "Hall of Legends",
    line = "Reads your game statistics for titles and boards." },
  { id = "reputation", modules = { "Reputation" },
    label = "Reputation board",
    line = "Reads your reputations and shares them." },
  { id = "map", modules = { "GuildMap" },
    label = "Guild map",
    line = "Sends your position and shows where guildmates are." },
  { id = "games", modules = { "Games", "PartyRoll", "Banners" },
    label = "Game Hall",
    line = "Banners over Azeroth, Chess, Checkers and Deathroll." },
  { id = "families", modules = { "Families" },
    label = "Guild families",
    line = "Chat, events and points shared with allied guilds." },
  { id = "milestones", modules = { "Milestones", "MilestoneWatch" },
    label = "Milestones",
    line = "Notices for big moments of guildmates and friends, and announcing your own." },
  { id = "journey", modules = { "Journey" },
    label = "Your journey",
    line = "Keeps the road of your levels and opens your journey at the top level." },
}

-- What can never be switched off (Features:Set refuses these ids).
Features.ALWAYS = { roster = true, rights = true, settings = true, records = true }
-- The one row that stands for them on the Features page.
Features.CORE = {
  id = "records", locked = true,
  label = "Roster, rights, settings and guild records",
  line = "Checks, keeps and passes on the guild's records.",
}

-- The profiles: which features each leaves on. Loot is on in every profile.
local function allBut(keep)
  local on, off = {}, {}
  for _, id in ipairs(keep) do on[id] = true end
  for _, def in ipairs(Features.LIST) do if not on[def.id] then off[#off + 1] = def.id end end
  return off
end

Features.PROFILES = {
  { id = "everything", off = {},
    label = "Everything",
    line = "Every feature runs. This is how Hearthsquare comes." },
  { id = "balanced", off = { "games", "map", "families", "people", "legends", "reputation" },
    label = "Balanced",
    line = "Guild life, raids, loot and crafting. Games, the map and the boards rest." },
  { id = "raid", off = allBut({ "loot", "raids", "prepared", "gear" }),
    label = "Raid night only",
    line = "Loot, raid nights, Be Prepared and gear. Everything else rests." },
  { id = "minimal", off = allBut({ "loot" }),
    label = "Minimal",
    line = "The roster, guild records and loot sessions. Nothing else runs." },
}
-- Shown when the switches match no profile.
Features.CUSTOM = { id = "custom", label = "Custom", line = "Your own choice of features." }

-- Pages: a whole section ("games") or one tab of it ("tavern/guild").
Features.PAGES = {
  loot = "loot", artisans = "professions", games = "games", gate = "finder", heroes = "legends",
  ["heroes/reputation"] = "reputation",
  ["tavern/guild"] = "chat", ["tavern/officer"] = "chat", ["tavern/family"] = "families",
  ["warroom/events"] = "raids", ["warroom/raid"] = "raids", ["warroom/prepared"] = "prepared",
  ["friends/camp"] = "friends", ["friends/pages"] = "pages", ["friends/guestbook"] = "pages",
  ["friends/people"] = "people",
  ["treasury/contents"] = "bank", ["barracks/bounty"] = "bounty", ["watchtower/map"] = "map",
}

-- Work a sleeping module must not start by itself (a login timer or a notice
-- from another part leads here): the method does nothing while it sleeps.
Features.GUARDS = {
  Prepared = { "Publish" }, Quartermaster = { "CheckLow" }, Supplies = { "CheckBank" },
  People = { "ReadGroup" }, Legends = { "Refresh" },
}

local byId, byModule = {}, {}
for _, def in ipairs(Features.LIST) do
  byId[def.id] = def
  for _, name in ipairs(def.modules) do
    byModule[name] = def.id
    meterKey[name] = "~" .. def.id
  end
end

function Features:Def(id) return byId[id] end
function Features:Of(moduleName) return byModule[moduleName] end

---------------------------------------------------------------------------
-- The switches
---------------------------------------------------------------------------
local function store(create)
  local DB = HSQ.DB
  local p = DB and DB.Profile and DB:Profile()
  if not p then return nil end
  local f = p.features
  if type(f) ~= "table" or type(f.off) ~= "table" then
    if not create then return nil end
    f = { off = {} }
    p.features = f
  end
  return f
end

-- Nothing switched off: nothing is kept in saved data.
local function tidy()
  local DB = HSQ.DB
  local p = DB and DB.Profile and DB:Profile()
  if p and type(p.features) == "table" and (type(p.features.off) ~= "table" or next(p.features.off) == nil) then
    p.features = nil
  end
end

-- Hearthsquare Loot runs the loot when it is installed: that feature is on then, and
-- its row is locked. The player's own choice is kept for the day it is gone.
local function lent(id) return id == "loot" and HSQ.lootAddon ~= nil end

-- Is this feature running? (Anything that is not a switch is always on.)
function Features:On(id)
  if not byId[id] or lent(id) then return true end
  local s = store(false)
  return not (s and s.off[id] == true)
end

local shown = {} -- [id] = false once a feature was put to sleep (nil: running)

-- Bring the sleeping modules in line with the switches. quiet: at login,
-- before the modules are enabled (nobody is told).
function Features:Apply(quiet)
  local changed = {}
  for _, def in ipairs(self.LIST) do
    local on = self:On(def.id)
    if (shown[def.id] ~= false) ~= on then
      if on then shown[def.id] = nil else shown[def.id] = false end
      changed[#changed + 1] = def
    end
    for _, name in ipairs(def.modules) do asleep[name] = (not on) and true or nil end
  end
  HSQ:SyncOwners()
  if quiet or #changed == 0 then return #changed end
  for _, def in ipairs(changed) do
    local on = shown[def.id] ~= false
    for _, name in ipairs(def.modules) do
      local m = HSQ.modules[name]
      if m and m.OnFeature then HSQ.SafeCall(m.OnFeature, m, on) end
    end
    HSQ:Fire("FEATURE_CHANGED", def.id, on)
  end
  HSQ:Fire("FEATURES_CHANGED")
  return #changed
end

-- Switch one feature. confirmed: the player said yes to the warning (loot).
-- Returns true, or false and why: "always", "unknown", "warn", "not ready".
function Features:Set(id, on, confirmed)
  local def = byId[id]
  if not def then return false, self.ALWAYS[id] and "always" or "unknown" end
  if lent(id) then return false, "always" end
  on = on and true or false
  if not on and def.warn and confirmed ~= true then return false, "warn" end
  local s = store(true)
  if not s then return false, "not ready" end
  s.off[id] = (not on) and true or nil
  tidy()
  self:Apply()
  return true
end

local function profile(id)
  for _, p in ipairs(Features.PROFILES) do if p.id == id then return p end end
end

-- The profile the switches match: "everything", "balanced", "raid", "minimal" or "custom".
function Features:Profile()
  for _, p in ipairs(self.PROFILES) do
    local off, same = {}, true
    for _, id in ipairs(p.off) do off[id] = true end
    for _, def in ipairs(self.LIST) do
      if (off[def.id] == true) == self:On(def.id) then same = false; break end
    end
    if same then return p.id end
  end
  return "custom"
end

-- Set every switch as a profile has it.
function Features:SetProfile(id)
  local p = profile(id)
  if not p then return false, "unknown" end
  local s = store(true)
  if not s then return false, "not ready" end
  for k in pairs(s.off) do s.off[k] = nil end
  for _, off in ipairs(p.off) do s.off[off] = true end
  tidy()
  self:Apply()
  return true
end

---------------------------------------------------------------------------
-- Cost: messages and milliseconds in the last minute (Core/Work.lua)
---------------------------------------------------------------------------
local jobKeys -- [Work.Meter key] = feature id, for keys that are no message type
local function keyFeature(key)
  if not jobKeys then
    jobKeys = {}
    for _, def in ipairs(Features.LIST) do
      for _, k in ipairs(def.keys or {}) do jobKeys[k] = def.id end
    end
  end
  local owners = HSQ.Comm and HSQ.Comm.owners
  local who = owners and owners[key]
  return (who and byModule[who]) or jobKeys[key] or nil
end

-- The feature a Work.Meter key belongs to, or nil for the always-on core.
function Features:KeyFeature(key) return keyFeature(key) end

-- One feature (or the core: id "records") over the last minute:
-- messages, milliseconds, received, sent.
function Features:Cost(id)
  local Work = HSQ.Work
  local Meter = Work and Work.Meter
  if not Meter then return 0, 0, 0, 0 end
  local recv, sent, ms = 0, 0, 0
  if byId[id] then
    for key, who in pairs(HSQ.Comm and HSQ.Comm.owners or {}) do
      if byModule[who] == id then
        local r, n, t = Meter.Of(key)
        recv, sent, ms = recv + r, sent + n, ms + t
      end
    end
    for _, key in ipairs(byId[id].keys or {}) do
      local r, n, t = Meter.Of(key)
      recv, sent, ms = recv + r, sent + n, ms + t
    end
    -- the time its game events and tickers used
    local _, _, t = Meter.Of("~" .. id)
    ms = ms + t
  else
    -- everything that is nobody's switch: the ledger, syncing, reading packets
    for _, row in ipairs(Meter.List()) do
      if not keyFeature(row.key) then recv, sent, ms = recv + row.recv, sent + row.sent, ms + row.ms end
    end
  end
  return recv + sent, ms, recv, sent
end

-- The rows of the Features page: the core first, then every switch.
-- { id, label, line, on, locked, warn, messages, ms }
function Features:Rows()
  local rows = {}
  local function add(def, on, locked)
    local messages, ms = self:Cost(def.id)
    if lent(def.id) then locked = true end
    rows[#rows + 1] = { id = def.id, label = def.label, line = lent(def.id) and HSQ.L["Hearthsquare Loot runs this."] or def.line, on = on, locked = locked,
      warn = def.warn or false, messages = messages, ms = ms }
  end
  add(self.CORE, true, true)
  for _, def in ipairs(self.LIST) do add(def, self:On(def.id), false) end
  return rows
end

-- The switched-off feature a page belongs to, or nil when the page may show:
-- a whole section (sectionId alone) or one of its tabs (sectionId and tabKey).
function Features:Page(sectionId, tabKey)
  if type(sectionId) ~= "string" then return nil end
  local key = sectionId
  if tabKey ~= nil then
    if type(tabKey) ~= "string" then return nil end
    key = sectionId .. "/" .. tabKey
  end
  local id = self.PAGES[key]
  if id and not self:On(id) then return byId[id] end
  return nil
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------
local guarded = false
local function guard()
  if guarded then return end
  guarded = true
  for name, methods in pairs(Features.GUARDS) do
    local m = HSQ.modules[name]
    for _, method in ipairs(methods) do
      local fn = m and m[method]
      if type(fn) == "function" then
        m[method] = function(...)
          if asleep[name] then return nil end
          return fn(...)
        end
      end
    end
  end
end

function Features:OnInitialize()
  guard()
  -- before any module is enabled: what is switched off never starts working
  self:Apply(true)
end

function Features:OnEnable()
  -- every module has registered its events now: stop the ones nobody awake wants
  HSQ:On("READY", function() HSQ:SyncOwners() end)
  -- the profile was reset, or this character moved to another settings profile
  HSQ:On("SETTING_CHANGED", function(key) if key == "*" then Features:Apply() end end)
end
