-- Optional: open Hearthsquare instead of the Blizzard guild window.
-- Shift + the guild key still opens Blizzard's window.
local _, HSQ = ...
local BlizzardGuild = HSQ:NewModule("BlizzardGuild")
local Settings = HSQ.Settings

Settings:Define({
  key = "replaceGuildWindow", category = "general", default = false,
  label = "Open Hearthsquare with the guild key",
  help = "The guild key (J) opens Hearthsquare instead of the Blizzard guild window. Hold Shift to open Blizzard's window anyway.",
})

local function blizzardFrame()
  return _G.CommunitiesFrame or _G.GuildFrame
end

function BlizzardGuild:OnEnable()
  if type(_G.ToggleGuildFrame) ~= "function" or not hooksecurefunc then return end
  hooksecurefunc("ToggleGuildFrame", function()
    if not Settings:Get("replaceGuildWindow") or IsShiftKeyDown() or InCombatLockdown() then return end
    local frame = blizzardFrame()
    if frame and frame:IsShown() then
      if HideUIPanel then pcall(HideUIPanel, frame) else frame:Hide() end
      HSQ.MainWindow:Show()
    end
  end)
end
