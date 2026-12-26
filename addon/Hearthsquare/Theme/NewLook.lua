-- The new look (version 2.0): wood, brass and parchment, with the menu along the
-- top. This file holds the switch between it and Classic (the look before it,
-- left exactly as it was) and the new look's theme, "hall".
--
-- Which look is used is read once, when saved data is ready, and changes with a
-- reload. The choice is kept for the account on this computer, beside the
-- settings and not among them: resetting the settings does not change the look,
-- and changing the look changes no setting.
local _, HSQ = ...
local NewLook = HSQ:NewModule("NewLook")
local Themes, Settings = HSQ.Themes, HSQ.Settings

NewLook.THEME = "hall"
local session -- "new" or "classic", fixed once saved data is ready

-- What is saved: "classic" when the player went back to it, else "new".
function NewLook:Saved()
  local account = HSQ.DB and HSQ.DB.Account and HSQ.DB:Account()
  return type(account) == "table" and account.look == "classic" and "classic" or "new"
end

-- Is the new look in use? (tests set NewLook.forced)
function NewLook:On()
  if self.forced ~= nil then return self.forced end
  if session then return session == "new" end
  if HSQ.DB and HSQ.DB.root then
    session = self:Saved()
    return session == "new"
  end
  return false
end

-- Go to the other look. Never in a fight (the interface reloads). Returns true
-- when it is on its way, else false and why.
function NewLook:Switch()
  local L = HSQ.L
  if type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() then
    return false, L["Not during a fight. Try again when it is over."]
  end
  local account = HSQ.DB and HSQ.DB:Account()
  if type(account) ~= "table" then return false, L["Your saved data is not ready yet."] end
  account.look = self:On() and "classic" or "new"
  local reload = (_G.C_UI and _G.C_UI.Reload) or _G.ReloadUI
  if type(reload) == "function" then pcall(reload) end
  return true
end

local function switch()
  local ok, why = NewLook:Switch()
  if not ok then HSQ:Print(why) end
end

Settings:Define({
  key = "lookClassic", category = "appearance", type = "button",
  label = "Switch to the classic look",
  help = "Brings back the look from before version 2: the menu on the left and the color themes. The interface reloads. Nothing else changes, and you can come back here at any time.",
  visible = function() return NewLook:On() end,
  run = switch,
})
Settings:Define({
  key = "lookNew", category = "appearance", type = "button",
  label = "Switch to the new look",
  help = "The new look of version 2: wood, brass and parchment, with the menu along the top. The interface reloads. Nothing else changes, and you can come back here at any time.",
  visible = function() return not NewLook:On() end,
  run = switch,
})

---------------------------------------------------------------------------
-- The theme: dark wood, brass, warm parchment
---------------------------------------------------------------------------
-- hidden: not in Classic's theme list. The surfaces and plates are measured from
-- the art (tools/build-newlook.js).
Themes:Register({
  key = NewLook.THEME, label = "Hearthsquare", art = "hall", hidden = true,
  darkFonts = true, -- text on the wood in warm cream and gold, not the game's white and grey
  plainGold = true, -- a gold button stands out on dark wood by itself, without the soft glow
  page = { 0.96, 0.83, 0.61 },
  dark = { 0.24, 0.10, 0.04 },
  window = { 0.20, 0.09, 0.04 },
  card = { 0.96, 0.83, 0.61 },
  ink = {
    text = { 0.22, 0.12, 0.06 },
    heading = { 0.48, 0.06, 0.05 },
    accent = { 0.50, 0.09, 0.05 },
    muted = { 0.40, 0.26, 0.14 },
    gold = { 0.52, 0.32, 0.05 },
  },
  darkInk = {
    text = { 0.98, 0.91, 0.76 },
    heading = { 1, 0.85, 0.52 },
    accent = { 1, 0.80, 0.38 },
    muted = { 0.96, 0.87, 0.70 }, -- (help lines and labels stand small on lit wood: nearly as light as the text)
    gold = { 1, 0.80, 0.38 },
    trim = { 0.90, 0.66, 0.26 },
    primary = { 0.56, 0.05, 0.05 },
  },
  titleFont = "Fonts\\MORPHEUS.TTF",
  bodyFont = "Fonts\\FRIZQT__.TTF",
  ornaments = true,
  sketches = true,
  secondary = "plate-stone", -- the plate of the buttons that are not the main one of their card
  roles = {
    zebra = { 0.45, 0.24, 0.08, 0.08 },
    rowHover = { 0.70, 0.35, 0.08, 0.16 },
    rowChosen = { 0.96, 0.62, 0.12, 0.34 },
    wash = { 0.80, 0.48, 0.12, 0.16 },
    band = { 0.62, 0.36, 0.14, 0.30 },
    rule = { 0.48, 0.24, 0.08, 0.45 },
    goldLine = { 0.60, 0.36, 0.10, 0.85 },
    edge = { 0.16, 0.07, 0.02, 0.90 },
    track = { 0.17, 0.07, 0.02, 0.58 },
    fill = { 0.78, 0.46, 0.08, 0.95 },
    good = { 0.36, 0.52, 0.14, 0.95 },
    bad = { 0.76, 0.16, 0.08, 1 },
    pageShade = { 0.34, 0.16, 0.04, 0.30 },
    scrollTrack = { 0.10, 0.04, 0.02, 0.60 },
    thumb = { 0.86, 0.60, 0.20, 1 },
    focus = { 1, 0.96, 0.85, 1 },
    paper = { 0.96, 0.83, 0.61, 1 },
    tickBox = { 0.99, 0.91, 0.74, 1 },
    highlight = { 1, 0.82, 0, 0.14 },
    mark = { 1, 0.78, 0.10, 0.95 },
    buttonHover = { 1, 0.85, 0.45, 0.18 },
    disabled = { 0.55, 0.52, 0.50, 1 },
    chromeLine = { 0.90, 0.62, 0.22, 0.75 },
    shade = { 0.05, 0.02, 0, 0.45 },
    dim = { 0.05, 0.02, 0, 0.55 },
    leather = { 0.20, 0.09, 0.04, 1 },
    void = { 0.07, 0.04, 0.02, 1 },
    panel = { 0.11, 0.05, 0.02, 0.94 },
    trimLine = { 0.86, 0.60, 0.22, 0.95 },
    chromeGold = { 1, 0.86, 0.58, 1 },
    titleText = { 1, 0.85, 0.52, 1 },
    bannerTitle = { 1, 0.87, 0.55, 1 },
    chromeText = { 0.98, 0.90, 0.74, 1 },
    chromeMuted = { 0.92, 0.82, 0.64, 1 },
  },
  plateInk = {
    crimson = { 1, 0.95, 0.82 },
    stone = { 1, 0.91, 0.70 },
    quiet = { 0.44, 0.08, 0.04 },
    gold = { 0.36, 0.10, 0.03 },
  },
  plateColor = {
    crimson = { 0.56, 0.05, 0.05 },
    stone = { 0.26, 0.11, 0.04 },
    quiet = { 0.98, 0.84, 0.61 },
    gold = { 0.99, 0.81, 0.26 },
  },
})

function NewLook:OnInitialize()
  session = nil
end
