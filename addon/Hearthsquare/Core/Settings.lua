-- Settings: every option is defined once, with a label and a hover description.
-- Scopes: "profile" (default, shared by characters on the same profile),
--         "char" (this character only), "account" (all characters).
local _, HSQ = ...
local Settings = HSQ:NewModule("Settings")
local L, Util = HSQ.L, HSQ.Util

local defs, order = {}, {}
local categories, categoryOrder = {}, {}

function Settings:DefineCategory(id, label, sortOrder)
  if not categories[id] then categoryOrder[#categoryOrder + 1] = id end
  categories[id] = { id = id, label = label, order = sortOrder or 50 }
  table.sort(categoryOrder, function(a, b) return categories[a].order < categories[b].order end)
end

-- def = { key, category, type = "toggle" | "range" | "choice", default, label, help,
--         scope, min, max, step, choices = { {value=, label=}, ... }, onChange }
function Settings:Define(def)
  assert(def.key and def.label and def.help, "a setting needs key, label and help")
  def.scope = def.scope or "profile"
  def.type = def.type or "toggle"
  if not defs[def.key] then order[#order + 1] = def.key end
  defs[def.key] = def
  return def
end

function Settings:Def(key) return defs[key] end

local function storeFor(scope)
  local DB = HSQ.DB
  if not DB.root then return nil end
  if scope == "account" then return DB:Account() end
  if scope == "char" then return DB.char.settings end
  return DB:Profile()
end

function Settings:Get(key)
  local d = defs[key]
  if not d then return nil end
  local store = storeFor(d.scope)
  local v = store and store[key]
  if v == nil then return d.default end
  return v
end

local function valid(d, value)
  if d.type == "toggle" then return type(value) == "boolean" end
  if d.type == "range" then
    return type(value) == "number" and value >= d.min and value <= d.max
  end
  if d.type == "choice" then
    for _, c in ipairs(d.choices) do if c.value == value then return true end end
    return false
  end
  return true
end

function Settings:Set(key, value)
  local d = defs[key]
  if not d or not valid(d, value) then return false end
  local store = storeFor(d.scope)
  if not store then return false end
  local old = self:Get(key)
  store[key] = value
  if old ~= value then
    if d.onChange then HSQ.SafeCall(d.onChange, value, old) end
    HSQ:Fire("SETTING_CHANGED", key, value, old)
  end
  return true
end

-- Ordered definitions, optionally for one category.
function Settings:List(category)
  local out = {}
  for _, key in ipairs(order) do
    local d = defs[key]
    if not category or d.category == category then out[#out + 1] = d end
  end
  return out
end

-- (the loot options are in Hearthsquare Loot's own window when it is installed: a
-- category it runs is on no page here, but its settings are the same and count as always)
local function elsewhere(id) return id == "loot" and HSQ.lootAddon ~= nil end
function Settings:Categories()
  local out = {}
  for _, id in ipairs(categoryOrder) do if not elsewhere(id) then out[#out + 1] = categories[id] end end
  return out
end

-- Case-insensitive search through labels and descriptions.
function Settings:Search(text)
  text = Util.Trim((text or "")):lower()
  if text == "" then return self:List() end
  local out = {}
  for _, key in ipairs(order) do
    local d = defs[key]
    local hay = (L[d.label] .. " " .. L[d.help]):lower()
    if not elsewhere(d.category) and hay:find(text, 1, true) then out[#out + 1] = d end
  end
  return out
end

-- Put every setting in the current profile back to its default.
function Settings:ResetProfile()
  local store = storeFor("profile")
  if not store then return end
  for k in pairs(store) do store[k] = nil end
  HSQ:Fire("SETTING_CHANGED", "*")
end

---------------------------------------------------------------------------
-- Core settings
---------------------------------------------------------------------------
Settings:DefineCategory("general", L["General"], 10)
Settings:DefineCategory("appearance", L["Appearance"], 20)
Settings:DefineCategory("notifications", L["Notifications"], 30)
Settings:DefineCategory("privacy", L["Privacy"], 40)
Settings:DefineCategory("advanced", L["Advanced"], 90)

-- First in the list on purpose: the one switch a player looks for.
Settings:Define({
  key = "allSounds", category = "general", default = true,
  label = "All Hearthsquare sounds",
  help = "Off: Hearthsquare plays no sounds at all. The game's own question boxes keep theirs. On: the other sound switches decide, one by one.",
})

-- Every sound of Hearthsquare goes through here and nowhere else, so that the
-- switch above silences all of it (tests/mute_spec.lua reads the files for a
-- sound played past it). True when the game was asked to play it.
function HSQ.PlaySound(kit)
  if not kit or Settings:Get("allSounds") == false or type(_G.PlaySound) ~= "function" then return false end
  pcall(_G.PlaySound, kit)
  return true
end

Settings:Define({
  key = "charProfile", category = "general", scope = "char", default = false,
  label = "Settings for this character only",
  help = "Off: this character shares settings with your other characters. On: this character gets its own settings.",
  onChange = function(on)
    local DB = HSQ.DB
    DB.char.profile = on and DB:CharProfileKey() or "Default"
    HSQ:Fire("SETTING_CHANGED", "*")
  end,
})

Settings:Define({
  key = "debug", category = "advanced", default = false,
  label = "Show debug messages",
  help = "Prints extra technical messages in chat. Only useful when reporting a problem.",
})
