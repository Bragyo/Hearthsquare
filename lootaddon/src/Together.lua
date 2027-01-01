-- One set of records, whichever of the two addons is installed (docs/LOOT-ADDON-PLAN.md,
-- "Saved data when one is added or removed"). The game does not load the saved file of an
-- addon that is gone, so each keeps its own:
--   * together, Hearthsquare's file is the one in use. As the player logs out, this addon's
--     file gets what loot needs of it, to go on from when Hearthsquare is removed.
--   * at the first start together, what this addon wrote down while it ran alone goes into
--     Hearthsquare's file. Nothing that is there is overwritten.
-- THE RULE FOR THE GUILD'S RECORDS: one writer for each chain. This addon alone writes to a
-- chain of its own (its "epochs" are never handed on, in either direction), so the two can
-- never write two different records with the same number, which every other client would
-- refuse. The key that proves a record is mine is shared: records of mine that only the
-- guild still holds are taken back whichever addon wrote them.
local _, HSQ = ...
local T = {}
HSQ.LootTogether = T

-- What loot needs of the saved data. guild: of a guild's table, but its records ("ledger");
-- char: of a character's; account: of the account's, by guild or by name.
T.GUILD = { "config", "roster", "departed", "raidLootSetup", "seen", "mine", "gone", "left", "dataAt" }
T.CHAR = { "profile", "settings", "lootLog", "lootSeen", "sheet", "lootRoles", "lootAnswerTime", "raid", "raidLoot", "raidLootSetup", "raidLootAsked",
  "session", "practiceKept", "privateWish", "lootLists", "privacyChosen", "blackPlaces", "lootWindow" }
T.ACCOUNT = { "chars", "main", "manual", "missing", "atlasSeen", "atlasEnc" }

local function tab(t, key) if type(t[key]) ~= "table" then t[key] = {} end return t[key] end

---------------------------------------------------------------------------
-- This addon's file -> Hearthsquare's
---------------------------------------------------------------------------
-- A chain both have: the longer one counts, when it goes on from where the other ends.
local function longer(mine, theirs)
  local at, to = tonumber(mine.v) or 0, tonumber(theirs.v) or 0
  if to <= at then return false end
  if at == 0 then return true end
  local e = type(theirs.e) == "table" and theirs.e[at]
  return type(e) == "table" and e.h == mine.vh
end

function T.Records(mine, theirs)
  local chains, trust, n = tab(mine, "chains"), tab(mine, "trust"), 0
  for c, ch in pairs(type(theirs.chains) == "table" and theirs.chains or {}) do
    if type(ch) == "table" and type(ch.e) == "table" and (chains[c] == nil or longer(chains[c], ch)) then
      chains[c], n = ch, n + 1
      local t = type(theirs.trust) == "table" and theirs.trust[c]
      if type(t) == "table" and not (trust[c] and (trust[c].s or 0) > (t.s or 0)) then trust[c] = t end
    end
  end
  local keys = tab(mine, "keys")
  for name, key in pairs(type(theirs.keys) == "table" and theirs.keys or {}) do if keys[name] == nil then keys[name] = key end end
  return n
end

-- Two lists of loot, newest first: every line once.
local function lines(mine, theirs, most)
  local have, out = {}, {}
  local function name(x) return table.concat({ tostring(x.t), tostring(x.to), tostring(x.link or x.item), tostring(x.i) }, "|") end
  for _, list in ipairs({ mine or {}, theirs or {} }) do
    for _, x in ipairs(type(list) == "table" and list or {}) do
      if type(x) == "table" and not have[name(x)] then have[name(x)] = true; out[#out + 1] = x end
    end
  end
  table.sort(out, function(a, b) return (tonumber(a.t) or 0) > (tonumber(b.t) or 0) end)
  while #out > most do out[#out] = nil end
  return out
end

-- My own lists of wanted items: those the other does not have, by their title.
local function lists(mine, theirs)
  if type(theirs) ~= "table" or type(theirs.lists) ~= "table" then return mine end
  if type(mine) ~= "table" or type(mine.lists) ~= "table" then return theirs end
  local titles = {}
  for _, l in pairs(mine.lists) do if type(l) == "table" then titles[tostring(l.title)] = true end end
  mine.order = type(mine.order) == "table" and mine.order or {}
  for _, key in ipairs(type(theirs.order) == "table" and theirs.order or {}) do
    local l = theirs.lists[key]
    if type(l) == "table" and not titles[tostring(l.title)] then
      mine.seq = (tonumber(mine.seq) or 0) + 1
      local new = "l" .. mine.seq
      while mine.lists[new] do mine.seq = mine.seq + 1; new = "l" .. mine.seq end
      mine.lists[new] = l
      mine.order[#mine.order + 1] = new
    end
  end
  mine.got = type(mine.got) == "table" and mine.got or {}
  for id, v in pairs(type(theirs.got) == "table" and theirs.got or {}) do if mine.got[id] == nil then mine.got[id] = v end end
  return mine
end

local function fill(to, from, keys)
  for _, key in ipairs(keys) do
    if to[key] == nil then to[key] = from[key]
    elseif type(to[key]) == "table" and type(from[key]) == "table" and key == "settings" then
      for k, v in pairs(from[key]) do if to[key][k] == nil then to[key][k] = v end end
    end
  end
end

-- root, char: Hearthsquare's saved tables, before anything has read them (Core/DB.lua).
function T.Import(root, char)
  local own, mine = _G.HearthsquareLootDB, _G.HearthsquareLootCharDB
  -- (alone: this addon ran without Hearthsquare since the last copy)
  if type(own) == "table" and own.alone and (tonumber(own.schema) or 1) <= HSQ.DB.SCHEMA then
    for guild, g in pairs(type(own.guilds) == "table" and own.guilds or {}) do
      if type(g) == "table" then
        local to = tab(root.guilds, guild)
        if type(g.ledger) == "table" then T.Records(tab(to, "ledger"), g.ledger) end
        fill(to, g, T.GUILD)
      end
    end
    local account = type(own.account) == "table" and own.account or {}
    for _, key in ipairs(T.ACCOUNT) do
      if type(account[key]) == "table" then
        local to = tab(root.account, key)
        for k, v in pairs(account[key]) do if to[k] == nil then to[k] = v end end
      end
    end
    for name, p in pairs(type(own.profiles) == "table" and own.profiles or {}) do
      if type(p) == "table" then
        local to = tab(root.profiles, name)
        for k, v in pairs(p) do if to[k] == nil then to[k] = v end end
      end
    end
    own.alone = nil
  end
  if char and type(mine) == "table" and mine.alone and (tonumber(mine.schema) or 1) <= HSQ.DB.CHAR_SCHEMA then
    local keep = 1000 -- (Loot/LootLog.lua, Log.KEEP)
    char.lootLog = lines(char.lootLog, mine.lootLog, keep)
    char.lootSeen = lines(char.lootSeen, mine.lootSeen, keep)
    char.lootLists = lists(char.lootLists, mine.lootLists)
    if type(mine.sheet) == "table" and (type(char.sheet) ~= "table" or (tonumber(mine.sheet.opened) or 0) > (tonumber(char.sheet.opened) or 0)) then
      char.sheet = mine.sheet -- (the newer reserve list)
    end
    fill(char, mine, T.CHAR)
    mine.alone = nil
  end
end

---------------------------------------------------------------------------
-- Hearthsquare's file -> this addon's, as the player logs out
---------------------------------------------------------------------------
-- The very same tables are named in both files; the game writes each file out in full.
function T.Mirror()
  local DB = HSQ.DB
  if DB.saved or DB.newerSave or not DB.root then return false end -- (a save from a newer version: left alone)
  local own = type(_G.HearthsquareLootDB) == "table" and _G.HearthsquareLootDB or {}
  local mine = type(_G.HearthsquareLootCharDB) == "table" and _G.HearthsquareLootCharDB or {}
  _G.HearthsquareLootDB, _G.HearthsquareLootCharDB = own, mine
  own.schema, mine.schema = DB.root.schema, DB.char.schema
  own.profiles = DB.root.profiles
  local before, guilds = type(own.guilds) == "table" and own.guilds or {}, {}
  for guild, g in pairs(DB.root.guilds) do
    if type(g) == "table" then
      local led = type(g.ledger) == "table" and g.ledger or {}
      local old = type(before[guild]) == "table" and type(before[guild].ledger) == "table" and before[guild].ledger or {}
      local copy = { ledger = { chains = led.chains, trust = led.trust, keys = led.keys, epochs = old.epochs } } -- (my own chain stays my own)
      for _, key in ipairs(T.GUILD) do copy[key] = g[key] end
      guilds[guild] = copy
    end
  end
  own.guilds = guilds
  own.account = type(own.account) == "table" and own.account or {}
  for _, key in ipairs(T.ACCOUNT) do own.account[key] = DB.root.account[key] end
  for _, key in ipairs(T.CHAR) do mine[key] = DB.char[key] end
  own.alone, mine.alone = nil, nil
  return true
end

if HSQ.lootOnly then
  -- alone: what is written from here on is new to Hearthsquare
  HSQ:On("READY", function()
    if HSQ.DB.saved then return end
    HSQ.DB.root.alone, HSQ.DB.char.alone = true, true
  end)
else
  -- (listening from READY on: after every other part has said its last word)
  HSQ:On("READY", function() HSQ:OnWoW("PLAYER_LOGOUT", T.Mirror) end)
end
