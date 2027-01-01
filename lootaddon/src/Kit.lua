-- Alone only: a small stand-in for what the shared files ask of Hearthsquare's widget kit,
-- in the look of the black windows. What the build script takes over word for word out of
-- Hearthsquare (the layer the windows share, boxes that take links, the trade window) is
-- in Parts.lua, which it writes itself.
local _, HSQ = ...
local W = {}
HSQ.Widgets = W

function W.ShowDim() end
function W.Dim() end
function W.WidenToWords(b) if b.SetLabel then b:SetLabel(b.text or "") end end

local SIZE = { GameFontNormal = 14, GameFontNormalLarge = 16, GameFontHighlightSmall = 12, GameFontDisableSmall = 12 }
local TONE = { GameFontHighlightSmall = "text", GameFontDisableSmall = "dim" }
function W.Text(parent, text, font, justify)
  local K = HSQ.BlackKit
  local t = K.Text(parent, SIZE[font] or 13, TONE[font] or (SIZE[font] and "gold") or "text", justify)
  t:SetText(text or "")
  return t
end
function W.Button(parent, text, width, onClick, style)
  local b = HSQ.BlackKit.Button(parent, text or "", nil, style == "crimson" and "gold" or nil, width)
  b:SetScript("OnClick", onClick)
  b.SetText = b.SetLabel
  return b
end
function W.DialogBackdrop(f)
  local K = HSQ.BlackKit
  K.Nine(f, "round", "panel", "BACKGROUND", 0); K.Nine(f, "ring", "line", "BORDER", 2); K.Dress(f)
end
function W.Scroll(parent)
  local f = CreateFrame("ScrollFrame", nil, parent)
  f.child = CreateFrame("Frame", nil, f)
  f.child:SetSize(10, 10)
  f:SetScrollChild(f.child)
  f:EnableMouseWheel(true)
  f:SetScript("OnSizeChanged", function(self, w) self.child:SetWidth(w) end)
  f:SetScript("OnMouseWheel", function(self, delta)
    self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange() or 0, (self:GetVerticalScroll() or 0) - delta * 40)))
  end)
  return f
end

HSQ.Theme = { NEUTRAL_ICON = "Interface\\Icons\\INV_Box_02" }
-- (the colors the notices of UI/Notify.lua ask for, in the black windows' own)
local AS = { heading = "gold", trim = "line", panel = "panel" }
function HSQ.Theme:Color(role) return HSQ.BlackKit.Color(AS[role] or "text") end
local Skin = {}
HSQ.Skin = Skin
function Skin:Enabled() return true end
function Skin:OnParchment() return false end
function Skin:Role(role) return HSQ.BlackKit.Color(AS[role] or "text") end
function Skin:Dialog(f) W.DialogBackdrop(f) end

-- The window is this addon's main window, for whoever asks for one (Core/Support.lua, Core/DataFlow.lua).
HSQ.MainWindow = {
  Open = function(_, page) if HSQ.LootWindow then HSQ.LootWindow:Open(page == "settings" and "options" or page) end end,
  Toggle = function() if HSQ.LootWindow then HSQ.LootWindow:Toggle() end end,
}
HSQ.LootBrowser = { Open = function(_, opts) if HSQ.LootWindow then HSQ.LootWindow:Open("atlas", opts) end end }

HSQ.MemberCard, HSQ.Quartermaster = {}, { Trade = function() return nil end } -- (Parts.lua fills them)
