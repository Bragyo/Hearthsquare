-- The game's dressing room and Hearthsquare. Two things went wrong with a
-- Ctrl-click on an item:
--
-- 1. Layers. The dressing room shares the layer of Hearthsquare's windows, and
--    one that is open already can lie behind them: the click seemed to do nothing.
--    So it comes to the front. (Should a Hearthsquare window sit on a higher
--    layer, the dressing room is lifted there and gets its own layer back after.)
--
-- 2. Fights. In a fight the game does not let add-on code open its panels:
--    ShowUIPanel gives up and the chat says "Interface action failed because of
--    an AddOn". A click in a Hearthsquare window (its chat window, the Loot Atlas,
--    a gear slot) is add-on code, so a Ctrl-click there did nothing in a fight.
--    The dressing room is not a protected frame, so before such a click goes to
--    the game it is opened as a plain window; the game then finds it open, asks
--    for nothing and dresses the item.
local _, HSQ = ...
local DressingRoom = HSQ:NewModule("DressingRoom")

DressingRoom.LAYER = "DIALOG" -- only used over a Hearthsquare window above the normal layer
DressingRoom.NAME = "DressUpFrame"
-- the layers that cover a window on the game's normal layer ("MEDIUM")
local ABOVE = { HIGH = true, DIALOG = true, FULLSCREEN = true, FULLSCREEN_DIALOG = true }

-- Is a Hearthsquare window shown, and does one lie on a higher layer than the game's own?
-- (every Hearthsquare window closes with Escape, so each one is in this list)
function DressingRoom:WindowOpen()
  local list = _G.UISpecialFrames
  if type(list) ~= "table" then return false end
  local open = false
  for i = 1, #list do
    local name = list[i]
    if type(name) == "string" and name:find("^Hearthsquare") then
      local f = _G[name]
      if type(f) == "table" and f.IsShown and f.GetFrameStrata and f:IsShown() then
        open = true
        if ABOVE[f:GetFrameStrata()] then return true, true end
      end
    end
  end
  return open, false
end

-- Escape closes the game's panels through its panel manager. A dressing room
-- opened by Prepare is not in the manager's hands, so for as long as it is open
-- it stands in the list of windows that Escape closes.
function DressingRoom:EscapeCloses(on)
  local list = _G.UISpecialFrames
  if type(list) ~= "table" then return end
  for i = #list, 1, -1 do
    if list[i] == DressingRoom.NAME then
      if on then return end
      table.remove(list, i)
    end
  end
  if on then list[#list + 1] = DressingRoom.NAME end
end

function DressingRoom:Hook(frame)
  if self.hooked or not frame.HookScript then return end
  self.hooked = true
  frame:HookScript("OnHide", function(f) DressingRoom:Closed(f) end)
end

-- Called after the game has shown or refreshed a dressing room frame.
function DressingRoom:Lift(frame)
  if type(frame) ~= "table" or frame ~= _G.DressUpFrame then return end -- the side ones sit in their own window
  if not (frame.SetFrameStrata and frame.GetFrameStrata) then return end
  self:Hook(frame)
  local open, above = self:WindowOpen()
  if not open then return end
  local now = frame:GetFrameStrata()
  if above and now ~= DressingRoom.LAYER then
    if not self.own then self.own = now end
    pcall(frame.SetFrameStrata, frame, DressingRoom.LAYER)
  end
  if frame.Raise then pcall(frame.Raise, frame) end
end

-- The dressing room closed: give it back the layer the game gave it.
function DressingRoom:Restore(frame)
  local own = self.own
  if not own then return end
  self.own = nil
  if type(frame) == "table" and frame.SetFrameStrata then pcall(frame.SetFrameStrata, frame, own) end
end

function DressingRoom:Closed(frame)
  self:Restore(frame)
  if not self.loose then return end
  self.loose = nil
  -- Escape is walking the list right now: take the name out once it is done
  local function out()
    if DressingRoom.loose then return end -- opened again in the meantime
    DressingRoom:EscapeCloses(false)
  end
  if _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(0, out) else out() end
end

local function yes(fn, ...)
  if type(fn) ~= "function" then return false end
  local ok, v = pcall(fn, ...)
  return ok and v and true or false
end

-- the game's own test for its side dressing rooms (auction house, wardrobe)
local function accepts(frame)
  local parent = type(frame) == "table" and frame.parentFrame
  if type(parent) ~= "table" then return false end
  if parent.ShouldAcceptDressUp then return yes(parent.ShouldAcceptDressUp, parent) end
  return yes(parent.IsShown, parent)
end

-- Call this just before a Ctrl-click from a Hearthsquare window goes to the
-- game. Out of a fight it does nothing: the game opens its panel itself. In a
-- fight it opens the dressing room as a plain window (see 2 at the top). Only
-- for an item that can be tried on and only when the game would pick this
-- dressing room. Returns true when it opened it.
function DressingRoom:Prepare(link)
  if type(link) ~= "string" or HSQ.Util.IsSecret(link) then return false end
  if not yes(_G.InCombatLockdown) then return false end
  if not yes(_G.IsModifiedClick, "DRESSUP") or yes(_G.IsModifiedClick, "CHATLINK") then return false end
  local frame = _G.DressUpFrame
  if type(frame) ~= "table" or not (frame.Show and frame.IsShown) then return false end
  if frame:IsShown() or yes(frame.IsProtected, frame) then return false end
  if accepts(_G.SideDressUpFrame) or accepts(_G.TransmogAndMountDressupFrame) then return false end
  if not (_G.C_Item and yes(_G.C_Item.IsDressableItemByID, link)) then return false end
  self:Hook(frame)
  pcall(frame.Show, frame)
  if not frame:IsShown() then return false end
  self.loose = true
  self:EscapeCloses(true)
  -- a fresh model of the player, as the game makes when it opens the room itself
  if type(_G.DressUpFrame_Show) == "function" then pcall(_G.DressUpFrame_Show, frame, nil, true, link) end
  return true
end

function DressingRoom:OnEnable()
  if not hooksecurefunc or type(_G.DressUpFrame_Show) ~= "function" then return end
  hooksecurefunc("DressUpFrame_Show", function(frame) DressingRoom:Lift(frame) end)
end
