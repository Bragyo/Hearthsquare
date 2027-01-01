-- The window and the loot engine, joined: who shows what.
--   This window shows the list, a roll, the reserves, the council and the log. The small black
--   windows (UI/RaidLoot*.lua) stay for what happens over the game itself: the set-up, the
--   corpse of a boss, a player's roll card, adding an item by hand, and the end of the raid.
--   Never both at once.
-- Loaded last, on this addon's own engine or on Hearthsquare's.
local _, HSQ = ...
local Join = HSQ:NewModule("LootJoin")
local F, L, RL, Settings = HSQ.LootLook, HSQ.L, HSQ.RaidLoot, HSQ.Settings
local Win, Black, Setup, Raider, Council = HSQ.LootWindow, HSQ.RaidLootWindows, HSQ.RaidLootSetup, HSQ.RaidLootRaider, HSQ.RaidLootCouncil

Settings:Define({
  key = "lootMinimap", category = "loot", default = HSQ.lootOnly and true or false,
  label = "Button at the minimap", help = "Shows a button for Hearthsquare Loot at the edge of the minimap. Drag it to move it.",
  onChange = function() Join:Minimap() end,
})

---------------------------------------------------------------------------
-- One loot window at a time
---------------------------------------------------------------------------
local old = {}
for _, k in ipairs({ "Current", "Tabs", "ShowRoll", "ShowReserves", "ShowList", "ShowLog" }) do old[k] = Black[k] end
Win.black = old
function Win:BlackPage() return old.Current(Black) end

-- While this window is open it is "the page that is up": no black one opens over it when a roll
-- ends, the small bar stays away, and a trade puts it aside and brings it back.
function Black:Current()
  local f = old.Current(self)
  if f then return f end
  if Win:Shown() then return Win.frame end
end
function Black:Tabs(f) if f ~= Win.frame then return old.Tabs(self, f) end end
function Black:ShowReserves() return Win:Open("reserves") end
function Black:ShowList() return Win:Open("tonight") end
function Black:ShowLog() return Win:Open("log") end
function Black:ShowRoll(k) return Win:Open("tonight", { k = k }) end

-- A practice raid starts in this window.
function Setup:Practice(setup)
  local run, err = RL:StartPractice(setup)
  if not run then Win:Say(false, err); return false end
  if RL:UsesReserves(run) then Win:Open("reserves") else RL:PracticeBoss(); Win:Open("tonight") end
  return true
end

local councilOpen, councilLook, itemUp = Council.Open, Council.Look, Raider.OnItemUp
-- Asked for: the page. By itself, for a member of the council: the small window, as in Hearthsquare.
function Council:Open() if not self:Current() then return false end return Win:Open("council") end
function Council:Look()
  if Win:Shown() then return end
  local mine = Council.Open
  Council.Open = councilOpen
  HSQ.SafeCall(councilLook, self)
  Council.Open = mine
end
-- (my answer is asked for on the page that is open)
function Raider:OnItemUp()
  if Win:Shown("tonight") and self:Current() then Win:Refresh(); return true end
  return itemUp(self)
end

---------------------------------------------------------------------------
-- It opens by itself once: loot is set up and I hand it out
---------------------------------------------------------------------------
function Join:First()
  local run = RL:Active() and RL.run or nil
  if not run or run.practice then return end
  local id = tostring(run.t)
  if Win.Saved().opened == id then return end
  Win.Saved().opened = id
  if not Settings:Get("lootWindowOpen") or F.Fight() or Win:Shown() or Win:BlackPage() then return end
  Win:Open(RL:UsesReserves(run) and "reserves" or "tonight")
end

---------------------------------------------------------------------------
-- Ways in: the chat line, the minimap, the game's list of addons
---------------------------------------------------------------------------
local function toggle() Win:Toggle() end
if not HSQ.lootOnly then
  SLASH_HEARTHSQUARELOOT1, SLASH_HEARTHSQUARELOOT2 = "/hsl", "/hsloot"
  -- the same words as alone; one it does not know opens the window
  local WORD = { atlas = "atlas", lootlog = "log", log = "log", sr = "reserves", reserves = "reserves", council = "council", rules = "rules", options = "options", settings = "options", standings = "standings" }
  function SlashCmdList.HEARTHSQUARELOOT(text)
    local word = WORD[(tostring(text or ""):match("^%s*(%S*)") or ""):lower()]
    if word then Win:Open(word) else toggle() end
  end
  _G.HearthsquareLoot_OnAddonCompartmentClick, _G.HearthsquareLoot_Toggle = toggle, toggle
end

local function place(b)
  local angle = tonumber(Win.Saved().angle) or math.rad(160)
  local r = (Minimap:GetWidth() or 140) / 2 + 10
  b:ClearAllPoints(); b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end
function Join:Minimap()
  local on = Settings:Get("lootMinimap")
  if on and not self.button and _G.Minimap then
    local b = CreateFrame("Button", "HearthsquareLootMinimapButton", Minimap)
    b:SetSize(31, 31); b:SetFrameStrata("MEDIUM"); b:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp"); b:RegisterForDrag("LeftButton")
    local back = b:CreateTexture(nil, "BACKGROUND"); back:SetTexture(F.OWN .. "Loot\\disc"); back:SetSize(24, 24); back:SetPoint("CENTER"); back:SetVertexColor(F.Rgb("box")) -- fixed color: this window's palette
    F.Sign(b, "dice", 17, "gold"):SetPoint("CENTER")
    local ring = b:CreateTexture(nil, "OVERLAY"); ring:SetSize(53, 53); ring:SetPoint("TOPLEFT"); ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    b:SetScript("OnClick", function(_, button) if button == "RightButton" then Win:Open("options") else toggle() end end)
    b:SetScript("OnDragStart", function(self)
      self:SetScript("OnUpdate", function()
        local mx, my = Minimap:GetCenter()
        local cx, cy = GetCursorPosition()
        local scale = Minimap:GetEffectiveScale()
        Win.Saved().angle = math.atan2(cy / scale - my, cx / scale - mx)
        place(self)
      end)
    end)
    b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:SetText("Hearthsquare Loot", 1, 0.82, 0)
      GameTooltip:AddLine(L["Left-click: open the loot window"], 1, 1, 1); GameTooltip:AddLine(L["Right-click: open settings"], 1, 1, 1); GameTooltip:AddLine(L["Drag: move this button"], 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    place(b)
    self.button = b
  end
  if self.button then self.button:SetShown(on and true or false) end
end

---------------------------------------------------------------------------
-- What I keep private stays private, whichever of the two addons is installed
---------------------------------------------------------------------------
-- Alone: a request I made with Hearthsquare is in the guild's records. Its choices are taken
-- over into the switches here, so that no later record of this addon takes them back.
function Join:Privacy()
  if not HSQ.lootOnly or HSQ.Privacy:Chosen() then return end
  local mine = HSQ.Members.me and HSQ.Ledger:Latest("privacy", "name")[HSQ.Members.me]
  if not mine then return end
  for _, id in ipairs(mine.d.off or {}) do Settings:Set("share." .. id, false) end
  HSQ.DB.char.privacyChosen = true
  HSQ:Fire("PRIVACY_CHANGED")
end

function Join:OnEnable()
  self:Minimap()
  HSQ:On("RAID_LOOT_CHANGED", function() Join:First() end)
  HSQ:On("LEDGER_CHANGED", function() Join:Privacy() end)
  HSQ:On("READY", function()
    Join:Privacy()
    -- (these words belong to the black windows or to Hearthsquare's old pages; asked for later, so they are this window's)
    HSQ:RegisterSlash("loot", function() Win:Open("tonight") end, L["open the loot window"])
    HSQ:RegisterSlash("lootlog", function() Win:Open("log") end, L["open the loot log"])
    HSQ:RegisterSlash("council", function() Win:Open("council") end, L["open the loot council's window"])
    HSQ:RegisterSlash("raidloot", function() if RL:Active() then Win:Open("tonight") else Setup:Open() end end, L["set up and run raid loot"])
  end)
  -- (Hearthsquare says this from its Loot Office, which is never opened beside this addon)
  HSQ:On("WARMARKS_PRICE_SUGGESTED", function(_, s)
    if HSQ.Permissions:Can("points.edit") then HSQ:Print(string.format(L["Your last raids suggest a price level of %d instead of %d. Confirm it on the page Standings."], s.base, s.current)) end
  end)
  local told = false
  HSQ:On("NEWER_LOOT_SEEN", function()
    if told then return end
    told = true
    HSQ:Print(L["A newer Hearthsquare Loot is out. Somebody in your group has it."])
  end)
end
