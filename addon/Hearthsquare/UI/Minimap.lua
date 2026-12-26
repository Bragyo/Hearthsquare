-- Minimap button (drag it around the edge), plus the welcome line on first use.
local _, HSQ = ...
local MinimapButton = HSQ:NewModule("MinimapButton")
local L, Settings = HSQ.L, HSQ.Settings

Settings:Define({
  key = "minimapButton", category = "general", default = true,
  label = "Minimap button",
  help = "Shows the Hearthsquare button on the edge of the minimap. Left-click opens Hearthsquare, right-click opens settings, drag to move it.",
  onChange = function(on) MinimapButton:Update(on) end,
})

local RADIUS_PAD = 10

local function place(b, angle)
  local r = (Minimap:GetWidth() / 2) + RADIUS_PAD
  b:ClearAllPoints()
  b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

function MinimapButton:Build()
  if not Minimap then return end
  local b = CreateFrame("Button", "HearthsquareMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(Minimap:GetFrameLevel() + 8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetSize(20, 20)
  bg:SetPoint("CENTER")
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetSize(18, 18)
  icon:SetPoint("CENTER")
  b.icon = icon
  local mask = b:CreateMaskTexture()
  mask:SetAllPoints(icon)
  mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  icon:AddMaskTexture(mask)
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  b:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
      HSQ.MainWindow:Open("settings")
    elseif HSQ.ShoppingWindow and type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() then
      HSQ.ShoppingWindow:Toggle() -- (UI/ShoppingWindow.lua)
    else
      HSQ.MainWindow:Toggle()
    end
  end)
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      local angle = math.atan2(cy / scale - my, cx / scale - mx)
      HSQ.DB.char.minimapAngle = angle
      place(self, angle)
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Hearthsquare", 1, 0.82, 0)
    GameTooltip:AddLine(L["Left-click: open Hearthsquare"], 1, 1, 1)
    GameTooltip:AddLine(L["Right-click: open settings"], 1, 1, 1)
    GameTooltip:AddLine(L["Shift-click: open your shopping list"], 1, 1, 1)
    GameTooltip:AddLine(L["Drag: move this button"], 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  place(b, HSQ.DB.char.minimapAngle or math.rad(205))
  self.button = b
  self:Paint()
end

-- The button's picture: in the painted look the house and hearth fire of
-- Hearthsquare's own crest (the crimson middle of the medallion: its gold rim
-- is left out, the button has a ring of its own), the game's rune otherwise.
MinimapButton.CREST_CUT = { 0.08, 0.92, 0.08, 0.92 }
function MinimapButton:Paint()
  local icon = self.button and self.button.icon
  if not icon then return end
  local crest = HSQ.Skin and HSQ.Skin:Enabled() and HSQ.Skin:Path("crest")
  if crest then
    local c = MinimapButton.CREST_CUT
    icon:SetTexture(crest)
    icon:SetTexCoord(c[1], c[2], c[3], c[4])
  else
    icon:SetTexture(HSQ.Theme.NEUTRAL_ICON)
    icon:SetTexCoord(0, 1, 0, 1)
  end
  self.painted = crest and true or false
end

function MinimapButton:Update(on)
  if on == nil then on = Settings:Get("minimapButton") end
  if on and not self.button then self:Build() end
  if self.button then self.button:SetShown(on) end
  if HSQ.MissedList then HSQ.MissedList:Badge() end
end

function MinimapButton:OnEnable()
  self:Update()
  HSQ:On("THEME_CHANGED", function() MinimapButton:Paint() end)
  local account = HSQ.DB:Account()
  if account and not account.welcomed then
    account.welcomed = true
    HSQ:Print(L["Welcome! Type /hsq or click the minimap button to open Hearthsquare."])
  end
end
