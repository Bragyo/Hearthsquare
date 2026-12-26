-- Small pop-up notifications ("toasts"), used by later features:
-- loot won, event reminders, contract taken, store order ready...
-- Nothing pops up in a fight (the user, 2026-12-11): a notice that arrives in
-- combat is held and shown when the fight ends. Every notice's sound goes
-- through Notify:Sound, so the sounds stay soft and rare.
local _, HSQ = ...
local Notify = HSQ:NewModule("Notify")
local W, L, Settings, Theme = HSQ.Widgets, HSQ.L, HSQ.Settings, HSQ.Theme

Settings:Define({
  key = "toasts", category = "notifications", default = true,
  label = "Pop-up notifications",
  help = "Small notices near the top of the screen for things like loot you won or an event starting soon. They fade by themselves.",
})
Settings:Define({
  key = "toastSound", category = "notifications", default = true,
  label = "Notification sound",
  help = "Plays a soft sound when a pop-up notification appears.",
})

local MAX_SHOWN, LIFETIME, FADE = 3, 6, 0.6
local LONG_LIFE = 20           -- a notice with more to read, or with a button (opts.long, opts.button)
local HEIGHT, BUTTON_H = 56, 22
local shown, pool = {}, {}

Notify.MAX_HELD = 8        -- notices kept through one fight (the oldest goes first when there are more)
Notify.AFTER_FIGHT = 1.5   -- seconds after a fight before the first held notice shows
Notify.STEP = 1.2          -- seconds between two held notices
Notify.READ_TIME = 3       -- a notice on screen this long when a fight starts counts as read
Notify.WINDOW_WAIT = 60    -- seconds a notice waits behind an open pop-up window (the new look)
Notify.SOFT = 18019        -- the game's soft toast sound (SOUNDKIT.UI_BNET_TOAST)
Notify.SOUND_GAP = 4       -- seconds in which only one notice sound plays
local held = {}            -- what waits for the end of the fight, oldest first
local fighting = false     -- the fight events: on from PLAYER_REGEN_DISABLED to PLAYER_REGEN_ENABLED
local locked = false       -- the game's lock was seen on during this fight
local pumping = false
local lastSound = -math.huge

-- In a fight right now? The game's own answer, and the fight events.
-- * A fight starts: the game still says "not locked" in that moment, so the
--   event counts (and it counts alone on a client whose lock never comes on).
-- * A fight ends: the game's lock is off before the event's handlers run, so
--   once the lock was seen on and is off again the fight is over, for every
--   handler of that event, whichever runs first (found by the shopping list,
--   2026-12-11).
function Notify.InCombat()
  if _G.InCombatLockdown ~= nil and _G.InCombatLockdown() then
    if fighting then locked = true end
    return true
  end
  return fighting and not locked
end

-- The sound of a notice: never in a fight, and one sound at most in SOUND_GAP
-- seconds, so several notices at once make one sound. kit: the game's sound kit
-- number, or nil for the soft toast sound. Returns true when it played.
function Notify:Sound(kit)
  if not Settings:Get("toastSound") or not Settings:Get("allSounds") then return false end
  if Notify.InCombat() then return false end
  local now = GetTime()
  if now - lastSound < Notify.SOUND_GAP then return false end
  lastSound = now
  return HSQ.PlaySound(type(kit) == "number" and kit or Notify.SOFT)
end

local function relayout()
  local y = -40
  for _, f in ipairs(shown) do
    f:ClearAllPoints()
    f:SetPoint("TOP", UIParent, "TOP", 0, y)
    y = y - (f.tall or HEIGHT) - 6
  end
  Notify.below = #shown > 0 and -y or 0
  HSQ:Fire("NOTIFY_LAYOUT")
end

-- How far down from the top of the screen the notices reach right now (0: none
-- is up). For what else stands there; NOTIFY_LAYOUT tells when it changes.
function Notify:Below() return self.below or 0 end

-- The new look shows one notice at a time (UI/Notice.lua); the others wait here.
local function hall() local N = HSQ.Notice; return N ~= nil and N:On() and N or nil end

local function release(f)
  for i, x in ipairs(shown) do if x == f then table.remove(shown, i) break end end
  f.opts = nil
  f:Hide()
  pool[#pool + 1] = f
  relayout()
end

local function make()
  local f = CreateFrame("Button", nil, UIParent, "BackdropTemplate")
  f:SetSize(340, 56)
  f:SetFrameStrata("DIALOG")
  if HSQ.Skin and HSQ.Skin:Enabled() then
    HSQ.Skin:Dialog(f, { corner = 16 })
  elseif f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(36, 36)
  f.icon:SetPoint("TOPLEFT", 10, -10) -- (the middle of a notice of the usual height; a taller one grows downwards)
  f.title = W.Text(f, "", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -2)
  f.title:SetPoint("RIGHT", -10, 0)
  f.body = W.Text(f, "", "GameFontHighlightSmall")
  f.body:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
  f.body:SetPoint("RIGHT", -10, 0)
  f.body:SetWordWrap(true)
  f:SetScript("OnClick", function(self)
    if self.onClick then HSQ.SafeCall(self.onClick) end
    release(self)
  end)
  f:SetScript("OnUpdate", function(self)
    local age = GetTime() - self.born
    local life = self.life or LIFETIME
    if age > life + FADE then release(self)
    elseif age > life then self:SetAlpha(1 - (age - life) / FADE) end
  end)
  return f
end

-- The one button a notice may carry (made the first time a notice needs it).
local function actionButton(f)
  if f.action then return f.action end
  local b = W.Button(f, "", 110, nil, "crimson")
  b:SetHeight(BUTTON_H)
  b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 8)
  b:SetScript("OnClick", function(self)
    local fn = self.onClick
    self.onClick = nil
    if fn then HSQ.SafeCall(fn) end
    release(f)
  end)
  f.action = b
  return b
end

-- As tall as its words: a long notice grows downwards, a short one keeps the usual size.
local function fit(f, hasButton)
  local h = f.body.GetStringHeight and f.body:GetStringHeight()
  local tall = HEIGHT
  if f.long and type(h) == "number" then tall = math.max(HEIGHT, math.floor(h + 30)) end
  if hasButton then tall = tall + BUTTON_H + 6 end
  f.tall = math.min(tall, 220)
  f:SetHeight(f.tall)
end

local function hold(opts, first)
  if first then table.insert(held, 1, opts) else held[#held + 1] = opts end
  while #held > Notify.MAX_HELD do table.remove(held, 1) end
end

local function present(opts)
  local N = hall()
  if N then
    local button = type(opts.button) == "table" and type(opts.button.onClick) == "function" and opts.button or nil
    return N:Show({ title = opts.title or "Hearthsquare", line = opts.text, icon = opts.icon, onClick = opts.onClick,
      long = (opts.long or button) and true or false,
      buttons = button and { { text = button.text or "", onClick = button.onClick } } or nil,
      onGone = function() Notify:Next() end,
      -- sent away by a fight or a window: it comes back when nobody had the time to read it
      aside = function(age) if age < Notify.READ_TIME or button then hold(opts, true); Notify:Next() end end })
  end
  if #shown >= MAX_SHOWN then release(shown[1]) end
  local f = table.remove(pool) or make()
  f.opts = opts
  f.icon:SetTexture(opts.icon or Theme.NEUTRAL_ICON)
  f.title:SetText(opts.title or "Hearthsquare")
  f.title:SetTextColor(Theme:Color("heading"))
  f.body:SetText(opts.text or "")
  if f.SetBackdropBorderColor then f:SetBackdropBorderColor(Theme:Color("trim")) end
  if f.SetBackdropColor then f:SetBackdropColor(HSQ.Skin:Role("panel")) end
  f.onClick = opts.onClick
  local button = type(opts.button) == "table" and type(opts.button.onClick) == "function" and opts.button or nil
  f.long = (opts.long or button) and true or false
  f.life = f.long and LONG_LIFE or LIFETIME
  if button then
    local b = actionButton(f)
    b:SetText(button.text or "")
    W.WidenToWords(b)
    b.onClick = button.onClick
    b:Show()
  elseif f.action then
    f.action.onClick = nil
    f.action:Hide()
  end
  fit(f, button ~= nil)
  f.born = GetTime()
  f:SetAlpha(1)
  f:Show()
  shown[#shown + 1] = f
  relayout()
  Notify:Sound()
end

-- Notify:Show({ title =, text =, icon =, onClick =,
--   long = true (more to read: it grows with its words and stays longer),
--   button = { text =, onClick = } (one button; the notice closes when it is clicked) })
-- In a fight the notice is held (returns "held") and shows when the fight ends.
function Notify:Show(opts)
  if not Settings:Get("toasts") or type(opts) ~= "table" then return end
  if Notify.InCombat() then hold(opts); return "held" end
  local N = hall()
  if N and (#held > 0 or not N:Free()) then
    opts.since = GetTime()
    hold(opts)
    self:Next()
    return "held"
  end
  present(opts)
  return true
end

-- How many notices wait for the end of the fight (for the tests and /hsq support).
function Notify:Held() return #held end

-- The held notices, one after the other.
local function pump()
  pumping = false
  if #held == 0 or Notify.InCombat() then return end -- (a new fight: its end starts this again)
  if not Settings:Get("toasts") then held = {}; return end
  -- one at a time: it waits for the notice that is up, and for an open pop-up window at
  -- most WINDOW_WAIT seconds (a window can stay open while the player is away)
  local N = hall()
  if N and (N:Busy() or (N:WindowOpen() and GetTime() - (held[1].since or 0) < Notify.WINDOW_WAIT)) then
    pumping = true
    C_Timer.After(1, pump)
    return
  end
  HSQ.SafeCall(present, table.remove(held, 1))
  if #held > 0 then
    pumping = true
    C_Timer.After(Notify.STEP, pump)
  end
end

-- Look soon whether the next one can come (the new look).
function Notify:Next()
  if pumping or #held == 0 or Notify.InCombat() then return end
  pumping = true
  C_Timer.After(0.6, pump)
end

-- A fight starts: what is on screen goes away. A notice nobody had the time to
-- read, or one with a button still to press, comes back after the fight.
function Notify:OnFight()
  fighting, locked = true, false
  -- a moment later the game's lock is on: remember that it was seen
  C_Timer.After(0, function() Notify.InCombat() end)
  local N = hall()
  if N then N:StepAside() end
  local now = GetTime()
  for i = #shown, 1, -1 do
    local f = shown[i]
    local opts = f.opts
    local unread = now - (f.born or now) < Notify.READ_TIME
    local button = type(opts) == "table" and type(opts.button) == "table"
    release(f)
    if opts and (unread or button) then hold(opts, true) end
  end
end

-- The fight is over: what waited shows now.
function Notify:AfterFight()
  fighting, locked = false, false
  if pumping or #held == 0 then return end
  pumping = true
  C_Timer.After(Notify.AFTER_FIGHT, pump)
end

function Notify:OnEnable()
  HSQ:OnWoW("PLAYER_REGEN_DISABLED", function() Notify:OnFight() end)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function() Notify:AfterFight() end)
  -- a loading screen can swallow the end of a fight: ask the game again
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", function()
    fighting, locked = false, false
    if not Notify.InCombat() then Notify:AfterFight() end
  end)
end

HSQ:RegisterSlash("toast", function()
  Notify:Show({ title = L["Test notification"], text = L["This is how Hearthsquare notifications look."] })
end, L["show a test notification"])
