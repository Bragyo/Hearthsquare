-- What's new: which versions' news the player has not seen, when the window opens by
-- itself, and where to open it again. The feature cards are written by hand in
-- Help/WhatsNewData.lua; the window is UI/WhatsNew.lua. Plan: docs/WHATSNEW-PLAN.md.
--
-- Saved per account:
--   HSQ.DB:Account().whatsNewSeen   the last version whose news was seen
--     nil      never recorded: a brand new install is set to the current version at once
--              (the welcome covers it); an older install that updates sees the news once.
--   the setting "whatsNewAuto"      switched off: nothing appears after an update
local _, HSQ = ...
local WhatsNew = HSQ:NewModule("WhatsNew")
local L = HSQ.L

WhatsNew.MAX_SHOWN = 3    -- versions in the window when several are new
WhatsNew.WAIT = 8         -- seconds after entering the world before the window may open
WhatsNew.RETRY = 5        -- seconds between tries while something is in the way
WhatsNew.MAX_TRIES = 720  -- an hour of tries, then the next login tries again
WhatsNew.prompted = false -- the small notice was shown this session
WhatsNew.opened = false   -- the window opened by itself this session

---------------------------------------------------------------------------
-- Versions
---------------------------------------------------------------------------
-- "1.0.0-beta" -> { 1, 0, 0 }, "beta"; "1.0.1" -> { 1, 0, 1 }, nil; "dev" -> { 0 }
local function parse(v)
  v = tostring(v or "")
  local nums, rest = v:match("^v?([%d%.]+)(.*)$")
  local parts = {}
  for n in (nums or ""):gmatch("%d+") do parts[#parts + 1] = tonumber(n) end
  if #parts == 0 then parts[1] = 0 end
  local tag = rest and rest:match("^[%-%s_]*(.-)%s*$") or ""
  if tag == "" then tag = nil end
  return parts, tag
end

-- -1 when a is older than b, 0 when equal, 1 when newer. "1.0.0-beta" is older than "1.0.0".
function WhatsNew.CompareVersions(a, b)
  local pa, ta = parse(a)
  local pb, tb = parse(b)
  for i = 1, math.max(#pa, #pb) do
    local x, y = pa[i] or 0, pb[i] or 0
    if x ~= y then return x < y and -1 or 1 end
  end
  if ta == tb then return 0 end
  if ta == nil then return 1 end
  if tb == nil then return -1 end
  return ta < tb and -1 or 1
end

---------------------------------------------------------------------------
-- What is saved
---------------------------------------------------------------------------
local scratch -- used before saved data is loaded (never in the game)

function WhatsNew:Current() return HSQ.version end

function WhatsNew:Seen()
  local acc = HSQ.DB and HSQ.DB.root and HSQ.DB:Account()
  if acc then return acc.whatsNewSeen end
  return scratch
end

local function setSeen(v)
  local acc = HSQ.DB and HSQ.DB.root and HSQ.DB:Account()
  if acc then acc.whatsNewSeen = v else scratch = v end
end

function WhatsNew:MarkSeen()
  setSeen(self:Current())
  HSQ:Fire("WHATSNEW_CHANGED")
end

-- A brand new install (the welcome is still to come) has nothing new to read.
function WhatsNew:Init()
  if self:Seen() ~= nil then return end
  local Wizard = HSQ.Wizard
  if Wizard and Wizard.NeedsWelcome and Wizard:NeedsWelcome() then setSeen(self:Current()) end
end

-- The player's own switch: off means nothing appears after an update, no window and no
-- notice. The news can still be opened by hand.
function WhatsNew:Auto()
  return HSQ.Settings:Get("whatsNewAuto") ~= false
end

---------------------------------------------------------------------------
-- What there is to show
---------------------------------------------------------------------------
function WhatsNew:Data() return HSQ.WhatsNewData or {} end

-- The cards of a version that this player gets to see. A card with a right is only for
-- players who have it (an officer's tool is no news to a member).
function WhatsNew:Cards(entry)
  local out = {}
  local cards = type(entry) == "table" and type(entry.cards) == "table" and entry.cards or {}
  for _, c in ipairs(cards) do
    if type(c) == "table" and (not c.right or (HSQ.Permissions and HSQ.Permissions:Can(c.right))) then
      out[#out + 1] = c
    end
  end
  return out
end

-- The versions the player has not seen and that have a card for them, newest first (at
-- most MAX_SHOWN). With nothing recorded, only the newest. Never newer than this version.
function WhatsNew:Unseen()
  local seen, cur = self:Seen(), self:Current()
  local out = {}
  for _, e in ipairs(self:Data()) do
    if #self:Cards(e) > 0 and self.CompareVersions(e.version, cur) <= 0
      and (seen == nil or self.CompareVersions(e.version, seen) > 0) then
      out[#out + 1] = e
    end
  end
  if seen == nil then return { out[1] } end
  while #out > self.MAX_SHOWN do out[#out] = nil end
  return out
end

function WhatsNew:HasNews()
  return #self:Unseen() > 0
end

-- What the window lists: the unseen versions, else the newest two that have cards.
function WhatsNew:Entries()
  local list = self:Unseen()
  if #list > 0 then return list end
  local out = {}
  for _, e in ipairs(self:Data()) do
    if #out < 2 and #self:Cards(e) > 0 then out[#out + 1] = e end
  end
  return out
end

---------------------------------------------------------------------------
-- Opening by itself: once, the first time the player logs in after an update. It waits
-- out the welcome, a tour, a fight and a dungeon, and it never opens when the player
-- switched it off.
---------------------------------------------------------------------------
local function busy()
  return (HSQ.Wizard and HSQ.Wizard.Busy and HSQ.Wizard:Busy()) or (HSQ.HelpTour and HSQ.HelpTour.active) or false
end

-- What keeps the window from opening by itself right now (nil: nothing does).
function WhatsNew:Blocked()
  if busy() then return "busy" end
  if _G.InCombatLockdown and _G.InCombatLockdown() then return "combat" end
  if _G.IsInInstance then
    local inside = _G.IsInInstance()
    if inside then return "instance" end
  end
  return nil
end

function WhatsNew:TryAuto()
  if self.opened or self.prompted or not self:Auto() or not self:HasNews() then return false end
  if self:Blocked() then return false end
  self.opened = true
  self.prompted = true -- the small notice is not needed any more
  self:Open()
  return true
end

local looping, autoTries = false, 0
local function autoLoop()
  looping = false
  if WhatsNew.opened or WhatsNew.prompted or not WhatsNew:Auto() or not WhatsNew:HasNews() then return end
  local ok, done = HSQ.SafeCall(WhatsNew.TryAuto, WhatsNew)
  if not ok or done then return end
  autoTries = autoTries + 1
  if autoTries < WhatsNew.MAX_TRIES then
    looping = true
    C_Timer.After(WhatsNew.RETRY, autoLoop)
  end
end

-- Login, and every later loading screen (leaving a dungeon starts the tries again).
function WhatsNew:OnEnterWorld()
  self:Init()
  if looping or self.opened then return end
  looping = true
  autoTries = 0
  C_Timer.After(self.WAIT, autoLoop)
end

---------------------------------------------------------------------------
-- The small notice: only when the window could not open by itself yet (a dungeon, a
-- fight) and the player opens Hearthsquare. One per session, never over the welcome
-- or a tour, and never when the player switched the news off.
---------------------------------------------------------------------------
function WhatsNew:Prompt()
  if self.prompted or not self:Auto() or not self:HasNews() then return false end
  if busy() then return false end
  local Notify = HSQ.Notify
  if not (Notify and Notify.Show) then return false end
  self.prompted = true
  Notify:Show({
    title = L["What's new in this version"],
    text = L["Click to see what changed."],
    icon = HSQ.HelpPanel and HSQ.HelpPanel.BookArt and HSQ.HelpPanel.BookArt() or nil,
    onClick = function() WhatsNew:Open() end,
  })
  return true
end

local tries = 0
local function tryPrompt()
  local MW = HSQ.MainWindow
  if WhatsNew.prompted or not (MW and MW.frame and MW.frame:IsShown()) then return end
  if not WhatsNew:Auto() or not WhatsNew:HasNews() then return end
  if busy() then
    tries = tries + 1
    if tries < 300 then C_Timer.After(2, tryPrompt) end
    return
  end
  HSQ.SafeCall(WhatsNew.Prompt, WhatsNew)
end

function WhatsNew:Open()
  if HSQ.WhatsNewPage and HSQ.WhatsNewPage.Show then HSQ.WhatsNewPage:Show() end
end

---------------------------------------------------------------------------
function WhatsNew:OnEnable()
  self:Init()
  local MW = HSQ.MainWindow
  if MW and MW.Show then
    hooksecurefunc(MW, "Show", function()
      WhatsNew:Init()
      tries = 0
      C_Timer.After(1.5, tryPrompt)
    end)
  end
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", function() WhatsNew:OnEnterWorld() end)
  -- (the first loading screen may be over before this runs: start the tries now too)
  self:OnEnterWorld()
end

HSQ.Settings:Define({
  key = "whatsNewAuto", category = "help", scope = "account", default = true,
  label = "Show what's new after each update",
  help = "After an update, a window shows the new features once, the first time you log in. Switched off, nothing appears after an update. You can still open the news with the button here.",
})

HSQ.Settings:Define({
  key = "whatsNewOpen", category = "help", type = "button",
  label = "What's new",
  help = "The new features of this version, each with a button that shows it.",
  run = function() WhatsNew:Open() end,
})

HSQ:RegisterSlash("news", function() WhatsNew:Open() end, L["see what changed in this version"])
