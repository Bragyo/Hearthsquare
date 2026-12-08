-- What's new: which versions the player has not seen the news of, when to point
-- at it, and where to open it again. The texts come from Help/WhatsNewData.lua
-- (built from the changelog by tools/build-whatsnew.js); the page is UI/WhatsNew.lua.
--
-- Saved per account: HSQ.DB:Account().whatsNewSeen = the last version whose news was seen.
--   nil      never recorded: a brand new install is set to the current version at once
--            (the welcome covers it); an older install that updates sees the news once.
local _, HSQ = ...
local WhatsNew = HSQ:NewModule("WhatsNew")
local L = HSQ.L

WhatsNew.MAX_SHOWN = 3   -- versions on the page when several are new
WhatsNew.prompted = false -- the toast was shown this session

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

---------------------------------------------------------------------------
-- What there is to show
---------------------------------------------------------------------------
function WhatsNew:Data() return HSQ.WhatsNewData or {} end

-- The versions the player has not seen, newest first (at most MAX_SHOWN). With nothing
-- recorded, only the newest. Never newer than this version.
function WhatsNew:Unseen()
  local seen, cur = self:Seen(), self:Current()
  local out = {}
  for _, e in ipairs(self:Data()) do
    if self.CompareVersions(e.version, cur) <= 0 and (seen == nil or self.CompareVersions(e.version, seen) > 0) then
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

-- What the page lists: the unseen versions, else the newest two.
function WhatsNew:Entries()
  local list = self:Unseen()
  if #list > 0 then return list end
  local out = {}
  for _, e in ipairs(self:Data()) do
    if #out < 2 then out[#out + 1] = e end
  end
  return out
end

---------------------------------------------------------------------------
-- Pointing at it: one small notice per session, never over the welcome or a tour
---------------------------------------------------------------------------
local function busy()
  return (HSQ.Wizard and HSQ.Wizard.Busy and HSQ.Wizard:Busy()) or (HSQ.HelpTour and HSQ.HelpTour.active) or false
end

function WhatsNew:Prompt()
  if self.prompted or not self:HasNews() then return false end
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
  if not WhatsNew:HasNews() then return end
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
end

HSQ.Settings:Define({
  key = "whatsNewOpen", category = "help", type = "button",
  label = "What's new",
  help = "A short list of what changed in each version.",
  run = function() WhatsNew:Open() end,
})

HSQ:RegisterSlash("news", function() WhatsNew:Open() end, L["see what changed in this version"])
