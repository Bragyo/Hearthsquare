-- Saved data. Three levels:
--   account   HSQ_DB          profiles, per-guild data (ledger, config, roster cache)
--   character HSQ_CharDB      chosen profile, window position
--@dev@
--   sandbox   HSQ_SandboxDB   used instead of both while the dev sandbox is on
--@end-dev@
-- Both saved tables carry a schema number (their format). MIGRATIONS upgrade an
-- old save step by step; what each number means is written down in
-- docs/SCHEMA.md. The names HSQ_DB and HSQ_CharDB never change: a renamed
-- table would leave every player's data behind.
--
-- Rules for whoever changes the format:
--   * raise DB.SCHEMA (or DB.CHAR_SCHEMA) by one and add MIGRATIONS[n], the
--     step from n-1 to n; describe it in docs/SCHEMA.md
--   * a step fills the new fields first and removes an old field only once
--     the new one holds its data
--   * new fields with a plain default need no step: Util.ApplyDefaults fills
--     what is missing and never touches a value that is there
-- Safety nets (below): one backup before the first step, every step under
-- pcall, the old data put back when a step fails, "/hsq data restore".
-- A save this version must not write to (from a newer Hearthsquare, or one
-- whose upgrade failed) is never touched: the session runs on a copy that the
-- game does not save (DB.saved holds the real tables).
local _, HSQ = ...
local DB = HSQ:NewModule("DB")
local Util = HSQ.Util
local L = HSQ.L

DB.SCHEMA = 1       -- the account table, HSQ_DB
DB.CHAR_SCHEMA = 1  -- the character table, HSQ_CharDB
DB.BACKUP = "_backup"

-- MIGRATIONS[n] upgrades the account table from schema n-1 to n,
-- CHAR_MIGRATIONS[n] the character table. Add one per format change.
local MIGRATIONS = {}
local CHAR_MIGRATIONS = {}

-- A deep copy of a saved table without its own backup.
local function snapshot(store)
  local copy = {}
  for k, v in pairs(store) do
    if k ~= DB.BACKUP then copy[k] = Util.DeepCopy(v) end
  end
  return copy
end

-- Put a snapshot back into the very same table (the game saves that table,
-- so it is emptied and refilled, never replaced).
local function putBack(store, data)
  for k in pairs(store) do
    if k ~= DB.BACKUP then store[k] = nil end
  end
  for k, v in pairs(data) do
    if k ~= DB.BACKUP then store[k] = Util.DeepCopy(v) end
  end
end

-- Upgrade one saved table to schema `target`. Returns what happened:
--   "new"       an empty table: it starts at the current schema
--   "same"      nothing to do
--   "newer"     saved by a newer Hearthsquare: left exactly as it is
--   "upgraded"  every step ran; the data from before is in store._backup
--   "failed"    a step failed: the data is as it was before, see DB.failed
local function upgrade(store, target, steps, what)
  local from = store.schema
  if from == nil and next(store) == nil then store.schema = target; return "new" end
  from = tonumber(from)
  -- no number, or a damaged one: a save from before the number was written,
  -- which is the first format
  if not from or from < 1 or from ~= math.floor(from) then from = 1 end
  if from > target then return "newer" end
  if from == target then store.schema = target; return "same" end
  -- one backup, taken before anything is touched (it replaces an older one)
  local before = snapshot(store)
  before.schema = from
  store[DB.BACKUP] = { schema = from, at = Util.Now(), version = HSQ.version, data = before }
  for n = from + 1, target do
    local step = steps[n]
    if step then
      local ok, err = pcall(step, store)
      if not ok then
        putBack(store, before)
        DB.failed = DB.failed or {}
        DB.failed[#DB.failed + 1] = { what = what, from = from, step = n, err = tostring(err) }
        return "failed"
      end
    end
    store.schema = n
  end
  return "upgraded"
end

-- The account table. A newer save and a failed upgrade both set
-- DB.newerSave: nothing is tidied or rewritten in such a save.
local function migrate(root)
  local state = upgrade(root, DB.SCHEMA, MIGRATIONS, "account")
  if state == "newer" or state == "failed" then DB.newerSave = true end
  if state == "upgraded" then DB.upgraded = true end
  return state
end

local function migrateChar(char)
  local state = upgrade(char, DB.CHAR_SCHEMA, CHAR_MIGRATIONS, "character")
  if state == "newer" or state == "failed" then DB.newerSave = true end
  if state == "upgraded" then DB.upgraded = true end
  return state
end
DB._migrate, DB._MIGRATIONS = migrate, MIGRATIONS
DB._migrateChar, DB._CHAR_MIGRATIONS = migrateChar, CHAR_MIGRATIONS
DB._upgrade = upgrade

--@dev@
-- Called by the sandbox before startup to redirect all saved data.
function DB:UseSandbox(sandboxRoot)
  self.sandboxRoot = sandboxRoot
end
--@end-dev@

function DB:OnInitialize()
  local root, char
  self.newerSave, self.failed, self.upgraded, self.saved = nil, nil, nil, nil
  if self.sandboxRoot then
    root = self.sandboxRoot
    migrate(root)
  else
    -- only a table can hold a save; anything else is not one
    if type(HSQ_DB) ~= "table" then HSQ_DB = {} end
    if type(HSQ_CharDB) ~= "table" then HSQ_CharDB = {} end
    root, char = HSQ_DB, HSQ_CharDB
    migrate(root)
    migrateChar(char)
    if self.newerSave then
      -- Not ours to write to. Everything from here on (defaults, features,
      -- clean-ups) works on copies; the game saves HSQ_DB and HSQ_CharDB,
      -- which stay exactly as they were loaded.
      self.saved = { root = root, char = char }
      root, char = Util.DeepCopy(root), Util.DeepCopy(char)
    end
  end
  Util.ApplyDefaults(root, { profiles = { Default = {} }, guilds = {}, chars = {}, account = {} })
  self.root = root
  -- what Hearthsquare Loot kept while it ran alone (Core/Init.lua, LendLoot): before
  -- anything reads the saved data. Never into a save this version must not write to.
  local lent = HSQ.lootAddon
  if lent and lent.Import and not self.newerSave and not self.sandboxRoot then HSQ.SafeCall(lent.Import, root, char) end

  -- This character, by its full name ("Neo Andersons"). Saves from before
  -- surnames were kept used the first name alone.
  local me = Util.UnitName("player")
  local first = Util.FirstName(me)
  if self.sandboxRoot then
    local key = me or "?"
    if root.chars[key] == nil and first and first ~= key and type(root.chars[first]) == "table" then
      -- a copy, not a move: another of my characters may share that first name
      root.chars[key] = Util.DeepCopy(root.chars[first])
    end
    if type(root.chars[key]) ~= "table" then root.chars[key] = {} end
    self.char = root.chars[key]
    migrateChar(self.char)
  else
    self.char = char
  end
  Util.ApplyDefaults(self.char, { profile = "Default", window = {}, settings = {} })
  -- "Settings for this character only" keeps them under the character's name:
  -- carry settings saved under the first name over to the full name.
  if me and first and first ~= me and not self.newerSave and self.char.profile == "char:" .. first then
    local old, new = "char:" .. first, "char:" .. me
    if root.profiles[new] == nil and type(root.profiles[old]) == "table" then
      root.profiles[new] = Util.DeepCopy(root.profiles[old])
    end
    self.char.profile = new
  end
end

-- The name of the profile that belongs to this character alone.
function DB:CharProfileKey()
  return "char:" .. (Util.UnitName("player") or "?")
end

function DB:Account()
  return self.root and self.root.account
end

function DB:Profile()
  if not self.root then return nil end
  local name = self.char.profile or "Default"
  local p = self.root.profiles[name]
  if not p then p = {}; self.root.profiles[name] = p end
  return p
end

-- The current guild's name, or nil while unknown / not in a guild.
function DB:GuildKey()
  if HSQ.Sandbox and HSQ.Sandbox.active then return HSQ.Sandbox.guildName end
  local name = GetGuildInfo("player")
  if type(name) == "string" and name ~= "" and not Util.IsSecret(name) then return name end
  return nil
end

-- True while the character is in a guild whose name the game has not handed
-- over yet (the first seconds after a login, or while it hides the name).
-- Nothing saved may be judged "from another guild" in that time.
function DB:GuildPending()
  return self:GuildKey() == nil and IsInGuild() and true or false
end

-- True while the game hides the guild's name (it can inside an instance):
-- the guild is the one it was, its name just cannot be read.
function DB:GuildHidden()
  return Util.IsSecret((GetGuildInfo("player"))) and true or false
end

-- The character is in another guild than a moment ago: it left one and joined
-- another without a reload, or it is back in an old one. key: the new guild's
-- name, nil when it is in no guild now. Saved data is kept per guild already.
-- What is kept in memory is not, so it goes here, before anything is read or
-- decided for the new guild: the roster (a rank from the old guild must never
-- judge a record of the new one), the rights, the ledger's caches, what Sync
-- and the data flow had waiting, and the guild messages not sent yet. Everything that compares against
-- Ledger.version or Members.version follows by itself.
function DB:NoteSwitch(key)
  local old = self.activeGuild
  if key == old then return false end
  self.activeGuild = key
  -- the first guild of this session: nothing to forget
  if not self.guildNoted then self.guildNoted = true; return false end
  -- guild messages still waiting for the old guild never reach the new one
  if HSQ.Comm and HSQ.Comm.DropOtherGuilds then HSQ.Comm:DropOtherGuilds(key) end
  local M, Led = HSQ.Members, HSQ.Ledger
  if old ~= nil then
    -- (coming from no guild, all this went when the old guild was left)
    if M and M.Reset then M:Reset() end
    if HSQ.DataFlow and HSQ.DataFlow.Reset then HSQ.DataFlow:Reset() end
    if HSQ.Sync and HSQ.Sync.Reset then HSQ.Sync:Reset() end
  end
  if Led and Led.Changed then
    Led:Changed()
    -- the new guild's rights at once: until then the old guild's would be asked
    if Led.ApplyRights then Led.ApplyRights() end
  end
  HSQ:Fire("GUILD_SWITCHED", old, key)
  if key and M and M.Request then M:Request() end
  return true
end

-- Runs fn once the guild is settled: at once when it is, else as soon as the
-- game names it (never run on a guess). It is asked every 2 seconds for the
-- first 2 minutes and every 10 seconds after that, for as long as it takes:
-- on a very slow login the name can come later than any fixed wait, and
-- giving up would leave a saved loot session or raid unrestored.
-- For what a login decides about saved things that belong to one guild.
DB.GUILD_WAIT_FAST, DB.GUILD_WAIT_SLOW = 2, 10
function DB:WhenGuildKnown(fn)
  if not self:GuildPending() then fn(); return true end
  local tries = 0
  local function again()
    tries = tries + 1
    if not DB:GuildPending() then HSQ.SafeCall(fn)
    else C_Timer.After(tries < 60 and DB.GUILD_WAIT_FAST or DB.GUILD_WAIT_SLOW, again) end
  end
  C_Timer.After(DB.GUILD_WAIT_FAST, again)
  return false
end

-- departed[name] = when this client first saw that a member was gone (the
-- grace period for their data counts from there; a rejoin removes the mark).
local GUILD_DEFAULTS = { ledger = {}, config = {}, roster = {}, departed = {} }

-- Per-guild saved data (created on first use). nil when not in a guild.
function DB:Guild()
  if not self.root then return nil end
  local key = self:GuildKey()
  if not key then return nil end
  -- every guild-wide thing passes here, so this is where a change of guild is noticed
  if key ~= self.activeGuild then self:NoteSwitch(key) end
  local g = self.root.guilds[key]
  if not g then g = {}; self.root.guilds[key] = g end
  return Util.ApplyDefaults(g, GUILD_DEFAULTS)
end

---------------------------------------------------------------------------
-- Keeping the saved file from growing for ever
--
-- Once per login, a little after the roster has arrived, DB:Prune removes:
--   * whole saved guilds the account left long ago (recent ones stay)
--   * everything kept about members who left more than DB.GRACE ago
--     (gear, professions, presence days, first-seen dates, light records)
--   * statistics stored under a name that is not in the roster
--   * my own per-day leftovers: kudos-per-day marks, yesterday's private plan
-- It is one pass over each store, and it never touches points, loot history,
-- privacy requests or anything else in the guild's records that counts
-- (see Ledger:Prune for the one, narrow thing it does there).
---------------------------------------------------------------------------
local DAY = 86400
DB.GRACE = 30 * DAY          -- a member's data is kept this long after they leave
DB.GUILD_GRACE = 60 * DAY    -- a saved guild is kept this long after the account's last character left it
DB.GUILD_UNSEEN = 365 * DAY  -- ... or this long without any of the account's characters logging in there
DB.KUDOS_DAYS = 30           -- kudos-per-day marks kept (the guestbook lists recent ones)
DB.GEAR_DAYS = 30            -- same age limit as Guild/Gear.lua uses when storing
DB.LOG_KEEP = 200            -- lines kept in the officer's own action log

-- Which of this account's characters are in which saved guild. Called at
-- login and whenever the character's guild changes.
function DB:NoteGuild()
  if not self.root or self.newerSave then return end
  local key = self:GuildKey()
  if not key and IsInGuild() then return end -- the game has not told us the guild's name yet
  local me = Util.UnitName("player")
  if not me then return end
  if key then self:Guild() end
  local now = Util.Now()
  local first = Util.FirstName(me)
  for name, g in pairs(self.root.guilds) do
    if type(g) == "table" then
      if name == key then
        -- a mark saved under my first name alone, before surnames were kept
        if first ~= me and g.mine and g.mine[first] then g.mine[first] = nil end
        if first ~= me and g.gone and g.gone[first] then
          g.gone[me] = g.gone[me] or g.gone[first]
          g.gone[first] = nil
        end
        g.seen, g.left = now, nil
        g.mine = g.mine or {}
        g.mine[me] = now
        if g.gone and g.gone[me] then
          -- this character had left this guild and is back
          g.gone[me] = nil
          HSQ:Fire("GUILD_REJOINED", key)
        end
      elseif g.mine and g.mine[me] then
        g.mine[me] = nil
        g.gone = g.gone or {}
        g.gone[me] = now
        if next(g.mine) == nil then g.left = now end
      end
    end
  end
end

-- Remove entries of a table keyed by member name when gone(name) says so.
local function sweep(t, gone)
  local n = 0
  if type(t) ~= "table" then return n end
  for name in pairs(t) do
    if type(name) == "string" and gone(name) then t[name] = nil; n = n + 1 end
  end
  return n
end

-- now: optional (tests pass a later time). Returns what was removed:
-- { guilds, members, stats, entries, days }, or nil when nothing could run.
function DB:Prune(now)
  if not self.root or self.newerSave or self.sandboxRoot then return nil end
  now = now or Util.Now()
  local out = { guilds = 0, members = 0, stats = 0, entries = 0, days = 0 }
  local root, acct = self.root, self.root.account
  self:NoteGuild()
  local key = self:GuildKey()

  -- 1. Whole guilds. Only when we know which guild we are in (or that we are in none).
  if key or not IsInGuild() then
    for name, g in pairs(root.guilds) do
      if name ~= key and type(g) == "table" then
        if not g.seen then g.seen = now end -- saved before this was tracked: the clock starts now
        local known = acct.chars and acct.chars[name]
        if not g.left and not (g.mine and next(g.mine)) and not (type(known) == "table" and next(known)) then
          g.left = now -- none of this account's characters is known to be in it
        end
        if (g.left and now - g.left > DB.GUILD_GRACE) or now - g.seen > DB.GUILD_UNSEEN then
          root.guilds[name] = nil
          for _, field in ipairs({ "chars", "main", "manual" }) do
            if type(acct[field]) == "table" then acct[field][name] = nil end
          end
          out.guilds = out.guilds + 1
        end
      end
    end
  end

  -- 2. This guild's data about members. Needs a real roster (with me in it).
  local M = HSQ.Members
  local g = key and root.guilds[key]
  if g and M and M.loaded and M.count > 0 and M.me and M.byName[M.me] then
    Util.ApplyDefaults(g, GUILD_DEFAULTS)
    local departed, cutoff = g.departed, now - DB.GRACE
    -- gone for longer than the grace period? (Seen missing for the first time: the clock starts.)
    local function gone(name)
      if M.byName[name] then return false end
      local t = departed[name]
      if not t then departed[name] = now; return false end
      return t <= cutoff
    end
    local function leftAt(name)
      if M.byName[name] then return nil end
      local t = departed[name]
      if not t then departed[name] = now end
      return t
    end
    out.members = out.members + sweep(g.gear, gone)
    out.members = out.members + sweep(type(g.professions) == "table" and g.professions.people or nil, gone)
    -- gear copies also age out (Guild/Gear.lua only checks when a new one is stored)
    if type(g.gear) == "table" then
      for name, v in pairs(g.gear) do
        if type(v) ~= "table" or now - (tonumber(v.got) or 0) > DB.GEAR_DAYS * DAY then g.gear[name] = nil end
      end
    end
    -- statistics from anyone who is not in the roster go at once (they are asked for again on a rejoin)
    out.stats = sweep(g.stats, function(name) return not M.byName[name] end)
    if HSQ.History and HSQ.History.Prune then
      local members, days = HSQ.History:Prune(gone, now)
      out.members, out.days = out.members + (members or 0), days or 0
    end
    if HSQ.Ledger and HSQ.Ledger.Prune then out.entries = HSQ.Ledger:Prune(leftAt, cutoff) or 0 end
    -- the marks themselves, once everything they guarded is long gone
    for name, t in pairs(departed) do
      if M.byName[name] or (type(t) == "number" and now - t > 2 * DB.GRACE) then departed[name] = nil end
    end
  end

  -- 3. Downloaded pages not looked at for a month (Social/Pages.lua only trims when one arrives).
  if HSQ.Pages and HSQ.Pages.Trim then HSQ.SafeCall(HSQ.Pages.Trim, HSQ.Pages) end

  -- 4. This character's own leftovers.
  local char = self.char
  if type(char) == "table" then
    local today = math.floor(now / DAY)
    if type(char.kudosDay) == "table" then
      for k in pairs(char.kudosDay) do
        local day = tonumber(tostring(k):match(":(%d+)$"))
        if not day or today - day > DB.KUDOS_DAYS then char.kudosDay[k] = nil; out.days = out.days + 1 end
      end
    end
    if type(char.privatePlan) == "table" and (tonumber(char.privatePlan.day) or 0) < today then char.privatePlan = nil end
    if type(char.officerLog) == "table" then
      for i = #char.officerLog, DB.LOG_KEEP + 1, -1 do char.officerLog[i] = nil end
    end
    if type(char.cdNotified) == "table" and Util.Count(char.cdNotified) > 300 then char.cdNotified = {} end
  end

  root.pruned = now
  HSQ:Debug("saved data tidied:", out.guilds, "guilds,", out.members, "members,", out.stats, "statistics,",
    out.entries, "records,", out.days, "day marks")
  return out
end

---------------------------------------------------------------------------
-- "/hsq data status" and "/hsq data restore"
---------------------------------------------------------------------------
local function weigh(t)
  local Encode = HSQ.Encode
  if type(t) ~= "table" or not (Encode and Encode.Serialize) then return 0 end
  local ok, s = pcall(Encode.Serialize, t)
  return ok and #s or 0
end

local function when(t)
  return type(t) == "number" and date and date("%Y-%m-%d %H:%M", t) or "?"
end

-- The saved tables by the words the commands use: { { what, store, schema } }
-- (The real saved tables, also when the session runs on copies.)
function DB:Stores()
  local out = {}
  local root = self.saved and self.saved.root or self.root
  local char = self.saved and self.saved.char or self.char
  if root then out[#out + 1] = { what = "account", store = root, schema = DB.SCHEMA } end
  if char then out[#out + 1] = { what = "character", store = char, schema = DB.CHAR_SCHEMA } end
  return out
end

-- Lines for "/hsq data status": schema numbers, sizes, the backup, what failed.
function DB:StatusLines()
  local lines = {}
  local names = { account = L["Account data"], character = L["This character's data"] }
  for _, s in ipairs(self:Stores()) do
    local have = tonumber(s.store.schema) or 1
    lines[#lines + 1] = string.format(L["%s: format %d (this version uses %d), %s"], names[s.what], have, s.schema,
      Util.FormatBytes(weigh(snapshot(s.store))))
    if have > s.schema then
      lines[#lines + 1] = "  " .. L["Saved by a newer Hearthsquare. It is left exactly as it is."]
    end
    local b = s.store[DB.BACKUP]
    if type(b) == "table" and type(b.data) == "table" then
      lines[#lines + 1] = "  " .. string.format(L["Backup from before the last upgrade: format %d, taken %s, %s"],
        tonumber(b.schema) or 1, when(b.at), Util.FormatBytes(weigh(b.data)))
    else
      lines[#lines + 1] = "  " .. L["No backup: no upgrade has changed this data yet."]
    end
  end
  if self.root then
    local n = 0
    for _ in pairs(self.root.profiles or {}) do n = n + 1 end
    lines[#lines + 1] = string.format(L["Settings profiles: %d, %s"], n, Util.FormatBytes(weigh(self.root.profiles)))
    for name, g in pairs(self.root.guilds or {}) do
      if type(g) == "table" then
        lines[#lines + 1] = string.format(L["Guild %s: %s"], tostring(name), Util.FormatBytes(weigh(g)))
      end
    end
  end
  for _, f in ipairs(self.failed or {}) do
    lines[#lines + 1] = string.format(L["Upgrade failed at step %d (from format %d). The data was put back as it was."], f.step, f.from)
    lines[#lines + 1] = "  " .. tostring(f.err)
  end
  if self.saved then lines[#lines + 1] = L["Nothing you change in this session is saved, so your saved data stays as it is."] end
  return lines
end

-- Is there a backup to go back to?
function DB:HasBackup()
  for _, s in ipairs(self:Stores()) do
    local b = s.store[DB.BACKUP]
    if type(b) == "table" and type(b.data) == "table" then return true end
  end
  return false
end

-- Put the data from before the last upgrade back. What is there now becomes
-- the backup, so a restore can itself be taken back. Returns how many tables
-- were restored. The interface has to be reloaded right after: every module
-- still holds the tables from before.
function DB:Restore()
  local n = 0
  for _, s in ipairs(self:Stores()) do
    local b = s.store[DB.BACKUP]
    if type(b) == "table" and type(b.data) == "table" then
      local now = snapshot(s.store)
      local old = b.data
      s.store[DB.BACKUP] = { schema = tonumber(s.store.schema) or 1, at = Util.Now(), version = HSQ.version, data = now }
      putBack(s.store, old)
      n = n + 1
    end
  end
  if n > 0 then self.restored = true end
  return n
end

local function dataSlash(rest)
  local word = (rest or ""):lower():match("^%s*(%S*)")
  if word == "status" or word == "" then
    HSQ:Print(L["Saved data:"])
    for _, line in ipairs(DB:StatusLines()) do HSQ:Print("  " .. line) end
    HSQ:Print("  " .. L["/hsq data restore puts back the data from before the last upgrade."])
    return
  end
  if word == "restore" then
    if not DB:HasBackup() then
      HSQ:Print(L["There is no backup to restore: no upgrade has changed your saved data yet."])
      return
    end
    local function go()
      local n = DB:Restore()
      if n == 0 then return end
      HSQ:Print(L["The data from before the last upgrade is back. Reloading the interface now."])
      local reload = (_G.C_UI and _G.C_UI.Reload) or _G.ReloadUI
      if type(reload) == "function" then pcall(reload) end
    end
    local text = L["Put back the saved data from before the last upgrade? What you have now is kept as the backup, and the interface reloads."]
    if HSQ.Widgets and HSQ.Widgets.Confirm then HSQ.Widgets.Confirm("HSQ_DATA_RESTORE", text, go) else go() end
    return
  end
  HSQ:Print("  /hsq data status - " .. L["show the format and size of your saved data"])
  HSQ:Print("  /hsq data restore - " .. L["put back the data from before the last upgrade"])
end
HSQ:RegisterSlash("data", dataSlash, L["saved data: status and restore"])

function DB:OnEnable()
  -- say once, after the login messages, what happened to the save
  if self.failed or self.upgraded or self.saved then
    C_Timer.After(8, function()
      if DB.failed then
        HSQ:Print(L["Your saved data could not be upgraded for this version, so it was left exactly as it was. Nothing is lost. Type /hsq data status for the details."])
      elseif DB.saved then
        HSQ:Print(L["Your saved data is from a newer Hearthsquare, so it is left exactly as it is. Update Hearthsquare to use it."])
      elseif DB.upgraded then
        HSQ:Print(L["Your saved data was upgraded for this version. A copy from before is kept: /hsq data status."])
      end
      if DB.saved then HSQ:Print(L["Nothing you change in this session is saved, so your saved data stays as it is."]) end
    end)
  end
  if self.sandboxRoot then return end
  HSQ:On("GUILD_CHANGED", function() C_Timer.After(5, function() DB:NoteGuild() end) end)
  -- Once per login: wait for the roster (it is needed to know who left), but
  -- not for ever (inside an instance the game may not give it at all).
  local tries = 0
  local function attempt()
    tries = tries + 1
    local M = HSQ.Members
    if IsInGuild() and not (DB:GuildKey() and M and M.loaded) and tries < 10 then
      C_Timer.After(30, attempt)
      return
    end
    DB:Prune()
  end
  C_Timer.After(20, attempt)
end
