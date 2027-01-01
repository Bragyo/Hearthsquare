-- Hearthsquare Loot: the first file. It decides which of three this session is
-- (docs/LOOT-ADDON-PLAN.md):
--   alone      no Hearthsquare: the shared files below start the engine as this addon's own
--   together   Hearthsquare lends its engine: the shared files do nothing, only the window
--              of this addon is loaded, on Hearthsquare's engine. So there is one ledger, one
--              queue of messages and one loot session, whatever is installed.
--   asleep     a Hearthsquare that does not know this addon yet: nothing is loaded, sent or
--              saved, and Hearthsquare runs the loot as always
-- lootaddon/build.js puts one line at the top of every other file, which reads the two
-- marks set here: skip (the shared files) and off (this addon's own).
local ADDON, HSQ = ...

local version = "dev"
local meta = (_G.C_AddOns and _G.C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
if meta then
  local ok, v = pcall(meta, ADDON, "Version")
  if ok and type(v) == "string" then version = v end
end

local api = { version = version, level = 1 } -- level: what the window needs of the engine (Core/Init.lua, LOOT_LEVEL)
-- (the window and the saved data are this addon's own files; they are there when these are called)
function api.Open(page, opts) if HSQ.LootWindow then HSQ.LootWindow:Open(page, opts) end end
function api.Import(root, char) return HSQ.LootTogether.Import(root, char) end

HearthsquareLoot_Mode = "alone"
local home = _G.Hearthsquare
if type(home) ~= "table" then
  HSQ.lootOnly, HSQ.lootVersion = true, version
  return
end
local engine = type(home.LendLoot) == "function" and home.LendLoot(api) or nil
if engine then
  HearthsquareLoot_Mode = "together"
  HSQ.skip = true
  -- what the files of this addon read and write is Hearthsquare's from here on
  setmetatable(HSQ, { __index = engine, __newindex = engine })
else
  HearthsquareLoot_Mode = "asleep"
  HSQ.skip, HSQ.off = true, true
end
