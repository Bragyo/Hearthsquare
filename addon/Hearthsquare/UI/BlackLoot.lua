-- The game's own loot window ("Items") and its "Assign Loot" box in the clean
-- black look of the raid loot windows, for who switches it on: by default the
-- game's own art stays as it is (the user, 2026-12-25). Only the paint changes:
-- every click, tooltip and key stays the game's.
-- At the end: the game's Master Looter menu opens on a click only.
local _, HSQ = ...
local BlackLoot = HSQ:NewModule("BlackLoot")
local K, Util, Settings = HSQ.BlackKit, HSQ.Util, HSQ.Settings

Settings:Define({
  key = "blackLoot", category = "loot", default = false,
  label = "Black loot window",
  help = "Off: the game's own loot window stays as the game made it. On: it and its Assign Loot box get the clean black look. A change shows after a /reload.",
})

BlackLoot.OTHERS = { "ElvUI" } -- (they paint these windows themselves)
local NAME_W, GAP = 132, 4     -- a player's button in Assign Loot; names have two parts

local function clear(x) if x and x.SetAlpha then x:SetAlpha(0) end end
local function letters(fs, size, tone)
  if not (fs and fs.SetFont) then return end
  fs:SetFont(K.FontFile(), size, "")
  if fs.SetShadowOffset then fs:SetShadowOffset(0, 0) end
  if tone then K.Tone(fs, tone) end
end

-- The panel: the game's border and background go, ours lies under everything.
local function panel(f)
  clear(f.NineSlice); clear(f.Bg); clear(f.TopTileStreaks)
  K.Nine(f, "round", "panel", "BACKGROUND", 0)
  K.Nine(f, "ring", "line", "BORDER", 2)
  local line = K.Line(f)
  line:SetPoint("TOPLEFT", 1, -22); line:SetPoint("TOPRIGHT", -1, -22)
  K.Dress(f, 22)
  letters(f.TitleContainer and f.TitleContainer.TitleText, 14, "text")
end

local function cross(b)
  if not b then return end
  for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
    if b[get] then clear(b[get](b)) end
  end
  local x = K.Symbol(b, "close", 12, "dim")
  x:SetPoint("CENTER")
  b:HookScript("OnEnter", function() x:Tone("text") end)
  b:HookScript("OnLeave", function() x:Tone("dim") end)
end

---------------------------------------------------------------------------
-- The loot window's lines
---------------------------------------------------------------------------
-- After the game filled a line: our colors again, and the name where it fits.
local function paint(row)
  local icon = row.Item
  row.NameFrame:Hide(); row.BorderFrame:Hide()
  if row.QualityStripe then row.QualityStripe:Hide() end
  clear(icon.IconBorder); clear(icon.GetNormalTexture and icon:GetNormalTexture())
  local quality = row.GetQuality and row:GetQuality()
  if Util.IsSecret(quality) then quality = nil end
  row.hsqEdge:SetColorTexture(K.Quality(quality)) -- fixed color: the game's own quality color
  if row.QualityText then
    -- the word for the quality under a short name; a long one needs both lines
    local h = row.Text:GetStringHeight()
    local short = type(h) == "number" and not Util.IsSecret(h) and h < 20
    row.QualityText:SetShown(short)
    row.Text:SetJustifyV(short and "TOP" or "MIDDLE")
  end
end

local function dress(row)
  if row.hsqEdge or not (row.Item and row.NameFrame and row.Text) then return end
  local fill = K.Fill(row, "row", "BACKGROUND", 1)
  fill:SetPoint("TOPLEFT", 1, 0); fill:SetPoint("BOTTOMRIGHT", -1, 0)
  row.hsqEdge = row:CreateTexture(nil, "BACKGROUND", nil, 2)
  row.hsqEdge:SetPoint("TOPLEFT", row.Item, -1, 1); row.hsqEdge:SetPoint("BOTTOMRIGHT", row.Item, 1, -1)
  if row.Item.icon then row.Item.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
  for _, t in ipairs({ row.HighlightNameFrame, row.PushedNameFrame }) do
    t:SetColorTexture(K.Color("on")); t:SetAlpha(0.6) -- fixed color: the black palette
  end
  letters(row.Text, 13)
  row.Text:ClearAllPoints()
  row.Text:SetPoint("TOPLEFT", row.Item, "TOPRIGHT", 9, -3); row.Text:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -6, 6)
  row.Text:SetJustifyH("LEFT"); row.Text:SetJustifyV("MIDDLE")
  if row.QualityText then
    letters(row.QualityText, 11, "dim")
    row.QualityText:ClearAllPoints()
    row.QualityText:SetPoint("BOTTOMLEFT", row.Item, "BOTTOMRIGHT", 9, 3)
    row.QualityText:SetJustifyH("LEFT")
  end
  hooksecurefunc(row, "Init", function(self) HSQ.SafeCall(paint, self) end)
  paint(row)
end

---------------------------------------------------------------------------
-- Assign Loot
---------------------------------------------------------------------------
local function players(f)
  local n = 0
  for i = 1, 40 do
    local b = f["player" .. i]
    if b then
      if not b.hsqDone then
        b.hsqDone = true
        b:SetWidth(NAME_W)
        b.Highlight:SetColorTexture(K.Color("on")) -- fixed color: the black palette
        b.Highlight:SetBlendMode("BLEND")
        b.Name:SetWidth(NAME_W - 18)
        letters(b.Name, 13)
      end
      b.Bg:SetColorTexture(K.Color("row")) -- fixed color: the black palette
      if b:IsShown() then n = n + 1 end
    end
  end
  f:SetWidth(math.max(2, math.ceil(n / 10)) * (NAME_W + GAP) + 12)
end

-- Beside the loot window, not on top of it.
local function beside(f, loot)
  if _G.InputUtil and _G.InputUtil.IsGamepadUIEnabled and _G.InputUtil.IsGamepadUIEnabled() then return end
  local right, w, screen = loot:GetRight(), f:GetWidth(), UIParent:GetWidth()
  local left = type(right) == "number" and type(w) == "number" and type(screen) == "number" and right + w + 6 > screen
  f:ClearAllPoints()
  if left then f:SetPoint("TOPRIGHT", loot, "TOPLEFT", -6, 0) else f:SetPoint("TOPLEFT", loot, "TOPRIGHT", 6, 0) end
end

local function assign(f, loot)
  panel(f); cross(f.CloseButton)
  local it = f.Item
  for _, key in ipairs({ "NameBorderLeft", "NameBorderRight", "NameBorderMid", "IconBorder" }) do if it[key] then it[key]:Hide() end end
  local edge = it:CreateTexture(nil, "BACKGROUND", nil, -2)
  edge:SetPoint("TOPLEFT", it.Icon, -1, 1); edge:SetPoint("BOTTOMRIGHT", it.Icon, 1, -1)
  it.Icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  letters(it.ItemName, 13); it.ItemName:SetJustifyH("LEFT")
  hooksecurefunc("MasterLooterFrame_UpdatePlayers", function() HSQ.SafeCall(players, f) end)
  hooksecurefunc("MasterLooterFrame_Show", function()
    edge:SetColorTexture(K.Quality(loot.selectedQuality)) -- fixed color: the game's own quality color
    HSQ.SafeCall(beside, f, loot)
  end)
end

function BlackLoot:Taken()
  local is = (_G.C_AddOns and _G.C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
  for _, name in ipairs(self.OTHERS) do
    local ok, on = pcall(is, name)
    if ok and on then return true end
  end
  return false
end

function BlackLoot:Dress()
  local f, m = _G.LootFrame, _G.MasterLooterFrame
  if self.on or not Settings:Get("blackLoot") or self:Taken() then return false end
  if not (type(f) == "table" and f.NineSlice and f.ScrollBox and _G.ScrollUtil and _G.ScrollUtil.AddInitializedFrameCallback) then return false end
  self.on = true
  panel(f); cross(f.ClosePanelButton)
  _G.ScrollUtil.AddInitializedFrameCallback(f.ScrollBox, function(_, row) HSQ.SafeCall(dress, row) end, self, false)
  if type(m) == "table" and m.Item and m.player1 and type(_G.MasterLooterFrame_Show) == "function" then assign(m, f) end
  return true
end

---------------------------------------------------------------------------
-- The game's Master Looter menu ("Assign Loot", "Request Roll")
---------------------------------------------------------------------------
-- With the game's auto loot on, the game takes every line itself as a corpse
-- opens. For a master looter that opens this menu before anything was clicked,
-- and it can still point at the item of the corpse before. So a menu that comes
-- before the first click on a line goes away at once; after a click it is the
-- game's own again (the user, 2026-12-25: "let me right click it myself").
BlackLoot.MENU = "MENU_GROUP_LOOT" -- (the game's name for that menu)

local function closeMenu()
  local Menu = _G.Menu
  if not (Menu and Menu.GetManager and Menu.GetOpenMenuTags) then return false end
  for _, tag in pairs(Menu.GetOpenMenuTags() or {}) do
    if tag == BlackLoot.MENU then Menu.GetManager():CloseMenus(); return true end
  end
  return false
end

-- True when the menu that opens now was not asked for: the game takes the lines
-- itself (auto loot), its own window is the one in use, and no line was clicked.
function BlackLoot:Unasked()
  local f = _G.LootFrame
  if not (self.watching and self.auto) or self.clicked then return false end
  return type(f) == "table" and f.IsEventRegistered ~= nil and f:IsEventRegistered("LOOT_OPENED") and true or false
end

function BlackLoot:OnMenu()
  if not self:Unasked() or closeMenu() then return end
  C_Timer.After(0, function() if BlackLoot:Unasked() then HSQ.SafeCall(closeMenu) end end) -- (the game's part ran after ours)
end

function BlackLoot:WatchMenu()
  local f, S = _G.LootFrame, _G.ScrollUtil
  if self.watching or not (type(f) == "table" and f.ScrollBox and S and S.AddInitializedFrameCallback) then return false end
  self.watching = true
  local function click() BlackLoot.clicked = true end
  S.AddInitializedFrameCallback(f.ScrollBox, function(_, row)
    if row.hsqClick or not (row.Item and row.Item.HookScript) then return end
    row.hsqClick = true
    row.Item:HookScript("PreClick", click) -- (before the game's own click opens the menu)
  end, {}, false)
  local function start(auto) BlackLoot.auto, BlackLoot.clicked = auto == true, false end
  HSQ:OnWoW("LOOT_READY", start)
  HSQ:OnWoW("LOOT_OPENED", start)
  HSQ:OnWoW("LOOT_CLOSED", function() BlackLoot.clicked = false end)
  HSQ:OnWoW("OPEN_MASTER_LOOT_LIST", function() BlackLoot:OnMenu() end)
  return true
end

function BlackLoot:OnEnable()
  HSQ.SafeCall(self.Dress, self)
  HSQ.SafeCall(self.WatchMenu, self)
end
