-- Small pop-up notifications ("toasts"), used by later features:
-- loot won, event reminders, contract taken, store order ready...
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

local function relayout()
  local y = -40
  for _, f in ipairs(shown) do
    f:ClearAllPoints()
    f:SetPoint("TOP", UIParent, "TOP", 0, y)
    y = y - (f.tall or HEIGHT) - 6
  end
end

local function release(f)
  for i, x in ipairs(shown) do if x == f then table.remove(shown, i) break end end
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

-- Notify:Show({ title =, text =, icon =, onClick =,
--   long = true (more to read: it grows with its words and stays longer),
--   button = { text =, onClick = } (one button; the notice closes when it is clicked) })
function Notify:Show(opts)
  if not Settings:Get("toasts") then return end
  if #shown >= MAX_SHOWN then release(shown[1]) end
  local f = table.remove(pool) or make()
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
  if Settings:Get("toastSound") and PlaySound then pcall(PlaySound, 18019) end
end

HSQ:RegisterSlash("toast", function()
  Notify:Show({ title = L["Test notification"], text = L["This is how Hearthsquare notifications look."] })
end, L["show a test notification"])
