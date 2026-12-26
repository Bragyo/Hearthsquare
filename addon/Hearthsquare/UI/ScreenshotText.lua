local _, HSQ = ...

-- The game's words after a screenshot ("Screen Captured") stay away (the user,
-- 2026-12-25). The game's own frame for them (ActionStatus) is told not to hear
-- of a screenshot that worked; one that failed is still said.
local ScreenshotText = HSQ:NewModule("ScreenshotText")
local Settings = HSQ.Settings
local EVENT = "SCREENSHOT_SUCCEEDED"

Settings:Define({
  key = "hideScreenshotText", category = "general", default = true,
  label = "Hide the screenshot message",
  help = "On: the game's text saying that the screen was captured does not show when you take a screenshot. If a screenshot fails, the game still says so.",
  onChange = function() ScreenshotText:Update() end,
})

function ScreenshotText:Update()
  local f = _G.ActionStatus
  if type(f) ~= "table" or type(f.UnregisterEvent) ~= "function" then return end
  local hide = Settings:Get("hideScreenshotText") and true or false
  if hide and not self.quiet then
    f:UnregisterEvent(EVENT)
    self.quiet = true
  elseif not hide and self.quiet then -- (given back only when it was taken here)
    f:RegisterEvent(EVENT)
    self.quiet = false
  end
end

function ScreenshotText:OnEnable()
  self:Update()
  HSQ:On("SETTING_CHANGED", function(key) if key == "*" then ScreenshotText:Update() end end)
end
