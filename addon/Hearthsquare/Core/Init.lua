-- Hearthsquare core: namespace, internal events, WoW events, modules, slash commands.
local ADDON, HSQ = ...

HSQ.name = ADDON
HSQ.PREFIX = "HSQ"     -- addon message prefix
HSQ.PROTOCOL = 1       -- bump when the message format changes
HSQ.modules = {}
HSQ.moduleOrder = {}

local function getMeta(field)
  local fn = (C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
  if fn then
    local ok, value = pcall(fn, ADDON, field)
    if ok then return value end
  end
end
HSQ.version = getMeta("Version") or "dev"

---------------------------------------------------------------------------
-- Error-safe calls: errors go to the game's error handler (and Bug Grabber),
-- but never stop the other listeners.
---------------------------------------------------------------------------
local function report(err)
  -- (kept for the support report, Core/Support.lua; this must never raise)
  local S = HSQ.Support
  if S and S.Note then pcall(S.Note, S, err) end
  local handler = geterrorhandler and geterrorhandler()
  if handler then handler(err) else print(err) end
end

-- Lua 5.1's xpcall can't pass arguments, so wrap them.
do
  local plainXpcall = xpcall
  local function safe(fn, ...)
    local n = select("#", ...)
    if n == 0 then return plainXpcall(fn, report) end
    local args = { ... }
    return plainXpcall(function() return fn(unpack(args, 1, n)) end, report)
  end
  HSQ.SafeCall = safe
end

---------------------------------------------------------------------------
-- Internal events (between Hearthsquare parts)
---------------------------------------------------------------------------
local listeners = {}

function HSQ:On(event, fn)
  local list = listeners[event]
  if not list then list = {}; listeners[event] = list end
  list[#list + 1] = fn
  return fn
end

function HSQ:Off(event, fn)
  local list = listeners[event]
  if not list then return end
  for i = #list, 1, -1 do
    if list[i] == fn then table.remove(list, i) end
  end
end

function HSQ:Fire(event, ...)
  local list = listeners[event]
  if not list then return end
  -- copy so listeners can unsubscribe while running
  local copy = { unpack(list) }
  for i = 1, #copy do HSQ.SafeCall(copy[i], ...) end
end

---------------------------------------------------------------------------
-- Owners (feature switches, Core/Features.lua)
--
-- Whatever registers a game event, an addon message type (Core/Comm.lua) or
-- a ticker belongs to the module whose file is loading or whose OnInitialize
-- or OnEnable is running: its owner. While a module is asleep (its feature is
-- switched off) the core drops its game events, its messages and its tickers
-- in one place, so no module has to check a switch itself. Nothing is asleep
-- unless Core/Features.lua says so. Notices between Hearthsquare's own parts
-- (HSQ:On) are never dropped: they keep caches right and follow privacy.
---------------------------------------------------------------------------
local owner            -- the module registering right now, or nil
local asleep = {}      -- [module name] = true while its feature is switched off
local meterKey = {}    -- [module name] = the Work.Meter key its handlers' time is booked under
HSQ.asleep, HSQ.meterKey = asleep, meterKey

function HSQ:Owner() return owner and owner.name or nil end

-- Run one handler of an owner: not at all while it sleeps, timed when its
-- feature has a cost readout.
local function runOwned(who, fn, ...)
  if who == nil then return HSQ.SafeCall(fn, ...) end
  if asleep[who] then return end
  local key = meterKey[who]
  local Work = key and HSQ.Work
  if not Work then return HSQ.SafeCall(fn, ...) end
  local t0 = Work.Clock()
  HSQ.SafeCall(fn, ...)
  Work.Meter.Time(key, Work.Clock() - t0)
end

---------------------------------------------------------------------------
-- WoW events
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local wowHandlers = {}
local wowOwners = {}   -- [event] = { [i] = owner of wowHandlers[event][i], or false }
local listening = {}   -- [event] = false while every handler of it sleeps (the game is told to stop sending it)
HSQ.eventFrame = eventFrame

-- who (optional): the owning module's name, for a handler registered later than OnEnable.
function HSQ:OnWoW(event, fn, who)
  local list = wowHandlers[event]
  if not list then
    list = {}
    wowHandlers[event] = list
    wowOwners[event] = {}
    local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
    if not ok then wowHandlers[event] = nil; wowOwners[event] = nil; return false end
  end
  list[#list + 1] = fn
  wowOwners[event][#list] = who or HSQ:Owner() or false
  if listening[event] == false and not asleep[wowOwners[event][#list]] then
    listening[event] = nil
    pcall(eventFrame.RegisterEvent, eventFrame, event)
  end
  return true
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
  local list = wowHandlers[event]
  if not list then return end
  local who = wowOwners[event]
  for i = 1, #list do runOwned(who[i] or nil, list[i], ...) end
end)

---------------------------------------------------------------------------
-- Tickers: HSQ:Ticker(seconds, fn) is C_Timer.NewTicker with an owner. While
-- the owner sleeps the game's timer is cancelled; it starts again on waking.
-- who (optional): the owning module's name, for a ticker made later than OnEnable.
---------------------------------------------------------------------------
local tickers = {}

local function startTicker(t)
  if t.dead or t.handle or asleep[t.who] then return end
  t.handle = C_Timer.NewTicker(t.seconds, function()
    if t.dead or asleep[t.who] then return end
    local key = meterKey[t.who]
    local Work = key and HSQ.Work
    if not Work then return t.fn(t) end
    local t0 = Work.Clock()
    t.fn(t)
    Work.Meter.Time(key, Work.Clock() - t0)
  end)
end

local function cancelTicker(self)
  self.dead = true
  if self.handle then self.handle:Cancel(); self.handle = nil end
  for i = #tickers, 1, -1 do if tickers[i] == self then table.remove(tickers, i) end end
end

function HSQ:Ticker(seconds, fn, who)
  local t = { seconds = seconds, fn = fn, who = who or HSQ:Owner() or false, Cancel = cancelTicker }
  tickers[#tickers + 1] = t
  startTicker(t)
  return t
end

-- After the set of sleeping modules changed: stop the game sending events
-- nobody awake listens to, send them again when somebody does, and stop or
-- start the tickers.
function HSQ:SyncOwners()
  for event, list in pairs(wowHandlers) do
    local who, awake = wowOwners[event], false
    for i = 1, #list do if not asleep[who[i]] then awake = true; break end end
    if awake and listening[event] == false then
      listening[event] = nil
      pcall(eventFrame.RegisterEvent, eventFrame, event)
    elseif not awake and listening[event] ~= false then
      listening[event] = false
      pcall(eventFrame.UnregisterEvent, eventFrame, event)
    end
  end
  for i = #tickers, 1, -1 do
    local t = tickers[i]
    if asleep[t.who] then
      if t.handle then t.handle:Cancel(); t.handle = nil end
    else
      startTicker(t)
    end
  end
end

-- What is registered, for tests and the cost readout:
-- { events = { [event] = { owners } }, tickers = { { who, seconds, running } } }.
function HSQ:Owned()
  local out = { events = {}, tickers = {} }
  for event, who in pairs(wowOwners) do
    local list = {}
    for i = 1, #wowHandlers[event] do list[i] = who[i] end
    out.events[event] = list
  end
  for i, t in ipairs(tickers) do out.tickers[i] = { who = t.who, seconds = t.seconds, running = t.handle ~= nil } end
  return out
end

---------------------------------------------------------------------------
-- Modules: each part of the addon is a module with optional
-- :OnInitialize() (saved data ready) and :OnEnable() (player in world).
---------------------------------------------------------------------------
function HSQ:NewModule(name)
  local m = self.modules[name]
  if m then
    if not self.ready then owner = m end
    return m
  end
  m = { name = name }
  self.modules[name] = m
  self.moduleOrder[#self.moduleOrder + 1] = m
  self[name] = m
  -- what this file registers from here on is this module's (see Owners above)
  if not self.ready then owner = m end
  return m
end

local started = false
function HSQ:Start()
  if started then return end
  started = true
  for _, m in ipairs(self.moduleOrder) do
    owner = m
    if m.OnInitialize then HSQ.SafeCall(m.OnInitialize, m) end
  end
  for _, m in ipairs(self.moduleOrder) do
    owner = m
    if m.OnEnable then HSQ.SafeCall(m.OnEnable, m) end
  end
  owner = nil
  self.ready = true
  self:Fire("READY")
end

-- Everything starts at PLAYER_LOGIN, when every addon (including the
-- development sandbox) has loaded and saved data is available.
HSQ:OnWoW("PLAYER_LOGIN", function() HSQ:Start() end)

---------------------------------------------------------------------------
-- Chat output
---------------------------------------------------------------------------
local CHAT_TAG = "|cffd4af37Hearthsquare|r: "

function HSQ:Print(msg)
  local frame = DEFAULT_CHAT_FRAME
  if frame then frame:AddMessage(CHAT_TAG .. tostring(msg)) else print(CHAT_TAG .. tostring(msg)) end
end

function HSQ:Debug(...)
  if not (self.Settings and self.Settings.Get and self.Settings:Get("debug")) then return end
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
  self:Print("|cff888888" .. table.concat(parts, " ") .. "|r")
end

---------------------------------------------------------------------------
-- Slash commands: /hsq and /hearthsquare
---------------------------------------------------------------------------
local slash = {}
local slashOrder = {}

function HSQ:RegisterSlash(word, fn, help)
  if not slash[word] then slashOrder[#slashOrder + 1] = word end
  slash[word] = { fn = fn, help = help }
end

local function handleSlash(msg)
  local L = HSQ.L
  msg = msg or ""
  local word, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
  word = (word or ""):lower()
  if word == "" then
    if HSQ.MainWindow and HSQ.MainWindow.Toggle then HSQ.MainWindow:Toggle() end
    return
  end
  local cmd = slash[word]
  if cmd then
    cmd.fn(rest or "")
    return
  end
  HSQ:Print(L["Commands:"])
  HSQ:Print("  /hsq - " .. L["open or close the window"])
  for _, w in ipairs(slashOrder) do
    if slash[w].help then HSQ:Print("  /hsq " .. w .. " - " .. slash[w].help) end
  end
end

SLASH_HEARTHSQUARE1 = "/hsq"
SLASH_HEARTHSQUARE2 = "/hearthsquare"
SlashCmdList.HEARTHSQUARE = handleSlash
HSQ.HandleSlash = handleSlash

---------------------------------------------------------------------------
-- Public API for other addons (read-only views and callbacks). Grows each phase.
---------------------------------------------------------------------------
local public = {}
Hearthsquare = public
public.version = HSQ.version

function public.Toggle()
  if HSQ.MainWindow and HSQ.MainWindow.Toggle then HSQ.MainWindow:Toggle() end
end

-- The separate addon "Banners over Azeroth" runs the war game for both when it is
-- installed too (Games/Banners.lua, StepAside).
function public.LendBanners(api)
  if HSQ.Banners and HSQ.Banners.StepAside then return HSQ.Banners:StepAside(api) end
end

-- The separate addon "Hearthsquare Loot" (lootaddon/, docs/LOOT-ADDON-PLAN.md) is the
-- face of everything about loot when it is installed too. There is only one engine then,
-- this one: it gets the namespace, and Hearthsquare's own loot pages and loot options
-- step aside. It asks while the addons load, before anything has started.
--   api = { version, level = what its window needs of the engine, Open(page, opts),
--           Import(root, char) }  (Import: Core/DB.lua, before anything reads saved data)
-- Returns the namespace, or nil when the two do not fit: Hearthsquare then runs the loot
-- as always, and Hearthsquare Loot stays asleep.
HSQ.LOOT_LEVEL = 1 -- goes up when the engine offers the window something new
function public.LendLoot(api)
  if started or HSQ.lootAddon or type(api) ~= "table" or type(api.Open) ~= "function" then return nil end
  if type(api.level) ~= "number" or api.level > HSQ.LOOT_LEVEL then return nil end
  HSQ.lootAddon, HSQ.lootVersion = api, api.version
  return HSQ
end

-- Open Hearthsquare Loot when it runs the loot pages; false when it is not there.
function HSQ:OpenLoot(page, opts)
  local api = self.lootAddon
  if not api then return false end
  HSQ.SafeCall(api.Open, page, opts)
  return true
end

-- Other addons may listen to a small set of public events.
local PUBLIC_EVENTS = { READY = true, ROSTER_UPDATED = true, THEME_CHANGED = true, LEDGER_CHANGED = true }
function public.RegisterCallback(event, fn)
  if PUBLIC_EVENTS[event] and type(fn) == "function" then HSQ:On(event, fn); return true end
  return false
end

-- Key binding labels (Key Bindings > AddOns) and the functions the binding and
-- the addon compartment (the game's addon menu) call.
BINDING_HEADER_HEARTHSQUARE = "Hearthsquare"
BINDING_NAME_HEARTHSQUARE_TOGGLE = "Open or close Hearthsquare"
function Hearthsquare_Toggle() public.Toggle() end
function Hearthsquare_OnAddonCompartmentClick() public.Toggle() end

--@dev@
-- Development builds only (the release packager removes this block):
-- the separate Hearthsquare_Sandbox addon calls this to switch on the GM sandbox.
function public._ActivateSandbox(sandboxDB)
  if HSQ.Sandbox and not started then HSQ.Sandbox:Prepare(sandboxDB) end
end
-- The addon itself, for the dev-only try-outs in the Sandbox addon (the tavern).
public._HSQ = HSQ
--@end-dev@
