-- The recent moments box (docs/MILESTONES-PLAN.md, Round 4): a small box that
-- keeps the latest moments of guildmates and friends on screen until its X is
-- pressed, so a player who was away sees what happened and can still whisper
-- or cheer. Guild/Milestones.lua keeps the list (Milestones:Recent) and fires
-- MILESTONES_RECENT when it changes; this file only draws it. A moment comes
-- into the list when its notice has gone by itself (Round 6), so the box opens
-- after the notice, and never for a notice that was clicked away.
--   MilestoneBox:Refresh()  draws the list; opens when there is something and
--                           nothing is in the way, hides when empty. In a fight it
--                           steps aside (so it never covers the action bars there)
--                           and comes back after
--   MilestoneBox:Close()    the X: the lines go (the Town Hall timeline keeps the guild's)
-- Each line: the picture, the name in class color, how I know them (the tag),
-- what happened, how long ago, Whisper, and Cheer while it can still be cheered.
-- Drag the box to move it; the place is kept per character.
-- Only Classic has this box: the new look has a number on the minimap button and a
-- list that opens on a click (UI/MissedList.lua).
-- A plain table, not a module.
local _, HSQ = ...
local Box = HSQ.MilestoneBox or {}
HSQ.MilestoneBox = Box
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

Box.WIDTH, Box.ROW_H, Box.VISIBLE = 340, 52, 4
local HEAD_H, PAD, ICON = 30, 10, 28
local RETRY = 2 -- seconds between looks while the box waits out a fight
local NAME_MAX = 150
local ROW_W = Box.WIDTH - 2 * PAD - 14 -- (the scroll bar's room on the right)
local TEXT_X = 9 + ICON + 8 -- where the name starts in a line

local function role(name, a)
  if HSQ.Skin then return HSQ.Skin:Role(name, a) end
  return 1, 1, 1, a or 1
end

-- "just now", "12 minutes ago", "3 hours ago", "yesterday", "2 days ago"
function Box.Ago(t)
  if type(t) ~= "number" then return "" end
  local s = Util.Now() - t
  if s < 60 then return L["just now"] end
  if s < 3600 then return Util.Plural(math.floor(s / 60), L["1 minute ago"], L["%d minutes ago"]) end
  if s < 86400 then return Util.Plural(math.floor(s / 3600), L["1 hour ago"], L["%d hours ago"]) end
  return Util.Plural(math.floor(s / 86400), L["yesterday"], L["%d days ago"])
end

-- Where the box stands (per character), and keeping it there after a drag.
local function store()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) ~= "table" then return nil end
  if type(char.milestones) ~= "table" then char.milestones = {} end
  return char.milestones
end

local function place(f)
  local st = store()
  local at = st and st.boxAt
  f:ClearAllPoints()
  if type(at) == "table" and type(at.p) == "string" and type(at.x) == "number" and type(at.y) == "number" then
    f:SetPoint(at.p, UIParent, at.p, at.x, at.y)
  else
    f:SetPoint("RIGHT", UIParent, "RIGHT", -100, 60) -- (clear of the two action bars at the right edge)
  end
end

local function keepPlace(f)
  local p, _, _, x, y = f:GetPoint(1)
  local st = store()
  if st and type(p) == "string" and type(x) == "number" and type(y) == "number" then
    st.boxAt = { p = p, x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
  end
end

---------------------------------------------------------------------------
-- One line
---------------------------------------------------------------------------
local function tooltip(r)
  local view = r.view
  if not view or not GameTooltip then return end
  GameTooltip:SetOwner(r, "ANCHOR_LEFT")
  GameTooltip:SetText(tostring(view.title or ""), role("chromeGold"))
  if view.tag then
    local c = HSQ.MilestoneToast and HSQ.MilestoneToast.WHO_COLORS and HSQ.MilestoneToast.WHO_COLORS[view.who]
    if c then GameTooltip:AddLine(view.tag, c[1], c[2], c[3]) else GameTooltip:AddLine(view.tag) end
  end
  if view.friendGuild then GameTooltip:AddLine(string.format(L["Their guild: %s"], view.friendGuild), role("chromeText")) end
  GameTooltip:AddLine(tostring(view.line or ""), role("chromeText"))
  local t = view.moment and view.moment.t
  if type(t) == "number" then GameTooltip:AddLine(W.When(t), role("muted")) end
  GameTooltip:Show()
end

local function makeRow(parent)
  local r = CreateFrame("Button", nil, parent)
  r:SetHeight(Box.ROW_H)
  r.stripe = r:CreateTexture(nil, "ARTWORK")
  r.stripe:SetWidth(3)
  r.stripe:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -6)
  r.stripe:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 6)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(ICON, ICON)
  r.icon:SetPoint("TOPLEFT", r, "TOPLEFT", 9, -6)
  r.name = W.Text(r, "", "GameFontNormal")
  r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 1)
  r.name:SetJustifyH("LEFT")
  r.name:SetWordWrap(false)
  r.tag = W.Text(r, "", "GameFontNormalSmall")
  r.tag:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
  r.tag:SetJustifyH("LEFT")
  r.tag:SetWordWrap(false)
  r.line = W.Text(r, "", "GameFontHighlightSmall")
  r.line:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
  r.line:SetPoint("RIGHT", r, "RIGHT", -6, 0)
  r.line:SetJustifyH("LEFT")
  r.line:SetWordWrap(false)
  r.ago = W.Text(r, "", "GameFontDisableSmall")
  r.ago:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, -14)
  r.ago:SetJustifyH("LEFT")
  r.cheer = W.Button(r, L["Cheer"], 56, nil, "crimson")
  r.cheer:SetHeight(18)
  W.WidenToWords(r.cheer)
  r.cheer:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -4, 5)
  r.cheer:SetScript("OnClick", function(self)
    local view = r.view
    local M = HSQ.Milestones
    if self.done or not view or not (M and M.Cheer) then return end
    self.done = true
    HSQ.SafeCall(M.Cheer, M, view.moment)
  end)
  r.whisper = W.Button(r, L["Whisper"], 56, nil, "stone")
  r.whisper:SetHeight(18)
  W.WidenToWords(r.whisper)
  r.whisper:SetScript("OnClick", function()
    local view = r.view
    if view and type(view.whisper) == "function" then HSQ.SafeCall(view.whisper) end
  end)
  r.div = r:CreateTexture(nil, "BORDER")
  r.div:SetColorTexture(role("trimLine"))
  r.div:SetHeight(1)
  r.div:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 6, 0)
  r.div:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -6, 0)
  r:SetScript("OnEnter", tooltip)
  r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  r:SetScript("OnClick", function(self)
    local view = self.view
    if view and type(view.onClick) == "function" then HSQ.SafeCall(view.onClick) end
  end)
  return r
end

local function fillRow(r, item, last)
  local M, T = HSQ.Milestones, HSQ.MilestoneToast
  local m = item.moment
  local view = M:View(m)
  r.view, r.key = view, item.key
  -- the picture: the class, else the moment's own
  local MC = HSQ.MemberCard
  if view.class and MC and MC.ClassIcon then
    MC.ClassIcon(r.icon, view.class)
  else
    r.icon:SetTexture(view.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    if view.iconWhole then r.icon:SetTexCoord(0, 1, 0, 1) else r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  end
  local c = T and T.ColorOf and T.ColorOf(view) or { role("chromeGold") }
  r.stripe:SetColorTexture(c[1], c[2], c[3], 0.9)
  r.colorOf = view.group
  -- the name in class color, the tag right after it
  local title = tostring(view.title or "")
  r.titleText = title
  if view.class and MC and MC.ClassColor then r.name:SetText(MC.ClassColor(view.class) .. title .. "|r") else r.name:SetText(title) end
  local w = r.name.GetStringWidth and r.name:GetStringWidth()
  local nameW = math.min(type(w) == "number" and w + 2 or NAME_MAX, NAME_MAX)
  r.name:SetWidth(nameW)
  local who = T and T.WHO_COLORS and T.WHO_COLORS[view.who]
  r.tagText = view.tag
  r.tag:SetText(view.tag or "")
  r.tag:SetWidth(math.max(40, ROW_W - TEXT_X - nameW - 12)) -- a long tag ends in "..." inside the box
  if who then r.tag:SetTextColor(who[1], who[2], who[3]) end
  r.tag:SetShown(view.tag ~= nil)
  r.lineText = tostring(view.line or "")
  r.line:SetText(r.lineText)
  r.agoText = Box.Ago(m.t or item.at)
  r.ago:SetText(r.agoText)
  -- Cheer while it can be cheered (it says Cheered once done), Whisper for a person
  local cheered = m.live and m.cheered
  r.cheerShown = (view.canCheer or cheered) and true or false
  r.cheer:SetShown(r.cheerShown)
  r.cheer.done = cheered and true or false
  r.cheer:SetText(cheered and L["Cheered"] or L["Cheer"])
  W.WidenToWords(r.cheer)
  if cheered then r.cheer:Disable() else r.cheer:Enable() end
  r.whisperShown = view.canWhisper and true or false
  r.whisper:SetShown(r.whisperShown)
  r.whisper:ClearAllPoints()
  if r.cheerShown then
    r.whisper:SetPoint("RIGHT", r.cheer, "LEFT", -4, 0)
  else
    r.whisper:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -4, 5)
  end
  r.div:SetShown(not last)
  r:Show()
end

---------------------------------------------------------------------------
-- The box
---------------------------------------------------------------------------
local function build()
  local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  f:SetSize(Box.WIDTH, HEAD_H + Box.ROW_H + PAD)
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  if HSQ.Skin and HSQ.Skin:Enabled() then
    HSQ.Skin:Dialog(f, { corner = 12 })
  elseif f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  if HSQ.Skin then HSQ.Skin:MarkDark(f) end
  -- drag it anywhere
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    keepPlace(self)
  end)
  f.title = W.Text(f, "", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 2, -10)
  f.title:SetTextColor(role("chromeGold"))
  -- the X: small, in the corner, one click
  f.close = HSQ.Skin:CloseButton(f)
  f.close:SetSize(26, 26)
  f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
  f.close:SetScript("OnClick", function() Box:Close() end)
  -- the gear, left of the X: a small menu to change how many moments pop up
  local gearIcon = HSQ.Skin and HSQ.Skin.IconPath and HSQ.Skin:IconPath("gear")
  if HSQ.Skin and HSQ.Skin:Enabled() and HSQ.Skin.SquareButton then
    f.gear = HSQ.Skin:SquareButton(f, "gear", 20, function() Box:ToggleMenu() end, L["Settings"])
  else
    f.gear = CreateFrame("Button", nil, f)
    f.gear:SetSize(18, 18)
    f.gear.icon = f.gear:CreateTexture(nil, "ARTWORK")
    f.gear.icon:SetAllPoints()
    f.gear.icon:SetTexture(gearIcon or "Interface\\Icons\\INV_Misc_Gear_01")
    f.gear:SetScript("OnClick", function() Box:ToggleMenu() end)
    W.AttachHelp(f.gear, L["Settings"])
  end
  f.gear:SetPoint("RIGHT", f.close, "LEFT", -2, 0)
  -- the menu goes with the box (it would come back with it otherwise)
  f:SetScript("OnHide", function(self) if self.menu then self.menu.Close() end end)
  f.scroll = W.Scroll(f)
  f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -HEAD_H)
  f.scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -(PAD + 14), PAD)
  f.rows = {}
  place(f)
  f:Hide()
  return f
end

local function fill(f, list)
  f.titleText = string.format("%s (%d)", L["Recent moments"], #list)
  f.title:SetText(f.titleText)
  local child = f.scroll.child
  child:SetWidth(ROW_W)
  child:SetHeight(#list * Box.ROW_H)
  for i, item in ipairs(list) do
    local r = f.rows[i]
    if not r then
      r = makeRow(child)
      f.rows[i] = r
    end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -(i - 1) * Box.ROW_H)
    r:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -(i - 1) * Box.ROW_H)
    fillRow(r, item, i == #list)
  end
  for i = #list + 1, #f.rows do f.rows[i]:Hide(); f.rows[i].view = nil end
  f.count = #list
  f:SetHeight(HEAD_H + math.min(#list, Box.VISIBLE) * Box.ROW_H + PAD)
  if f.scroll.UpdateBar then f.scroll:UpdateBar() end
end

-- Draw the list. True when the box is on screen afterwards.
-- self.wanted: the box is meant to be up (a loud moment's notice went by itself or
-- never came, or /hsq moments).
-- It stays so through a fight's step-aside; only the X or an empty list ends it.
-- A list of quiet lines only (a big guild) never brings a closed box up.
function Box:Refresh()
  if W.Hall() then return false end -- (the new look has UI/MissedList.lua)
  local M, Settings = HSQ.Milestones, HSQ.Settings
  local on = M and M.Recent and Settings and Settings:Get("milestones") and Settings:Get("milestones.box")
  local list = on and M:Recent() or {}
  if #list == 0 then
    if self.frame then self.frame:Hide() end
    self.open, self.wanted = false, false
    return false
  end
  if not self.wanted then
    for _, item in ipairs(list) do
      if not item.quiet then self.wanted = true break end
    end
    if not self.wanted then
      if self.frame then self.frame:Hide() end
      self.open = false
      return false
    end
  end
  -- it shows only when nothing is in the way: in a fight it steps aside and comes back after
  if M.CanShow and not M:CanShow() then
    if self.frame then self.frame:Hide() end
    if self.open and GameTooltip then GameTooltip:Hide() end
    self.open = false
    if not self.waiting then
      self.waiting = true
      C_Timer.After(RETRY, function()
        Box.waiting = false
        Box:Refresh()
      end)
    end
    return false
  end
  self.frame = self.frame or build()
  fill(self.frame, list)
  self.frame:Show()
  self.open = true
  return true
end

-- The X: the box and its lines go until the next moment.
function Box:Close()
  self.open, self.wanted = false, false
  if self.frame then self.frame:Hide() end
  if GameTooltip then GameTooltip:Hide() end
  local M = HSQ.Milestones
  if M and M.ClearRecent then M:ClearRecent() end
end

-- /hsq moments: open the box by hand with what it holds (quiet lines too).
-- True when it is on screen (or will be, after a fight).
function Box:Show()
  if W.Hall() then return HSQ.MissedList:Open() end
  local M, Settings = HSQ.Milestones, HSQ.Settings
  local on = M and M.Recent and Settings and Settings:Get("milestones") and Settings:Get("milestones.box")
  if not on then
    HSQ:Print(L["Recent moments are off. Turn them on under Settings, Notifications."])
    return false
  end
  if #M:Recent() == 0 then
    HSQ:Print(L["No recent moments."])
    return false
  end
  self.wanted = true
  self:Refresh()
  return true
end

---------------------------------------------------------------------------
-- The gear's menu
---------------------------------------------------------------------------
local MENU_W, MENU_ROW_H, MENU_PAD = 220, 22, 8
local MENU_NAME = "HearthsquareMilestoneMenu" -- (named for Escape: UISpecialFrames)

-- The menu's lines: { id, label, tick } (tick nil: a plain line, no tick box).
function Box.MenuItems()
  local S = HSQ.Settings
  return {
    { id = "big", label = L["Big moments only"], tick = S:Get("milestones.amount") == "big" },
    { id = "recipe", label = L["Recipe notices"], tick = S:Get("milestones.recipe") and true or false },
    { id = "off", label = L["Turn milestones off"] },
    { id = "settings", label = L["Open the notice settings"] },
  }
end

-- What a line of the menu does.
function Box:MenuAct(id)
  local S = HSQ.Settings
  if id == "big" then
    -- off goes back to Automatic
    S:Set("milestones.amount", S:Get("milestones.amount") == "big" and "auto" or "big")
  elseif id == "recipe" then
    S:Set("milestones.recipe", not S:Get("milestones.recipe"))
  elseif id == "off" then
    S:Set("milestones", false)
    HSQ:Print(L["Milestone notices are off. Turn them on again under Settings, Notifications."])
  elseif id == "settings" then
    local MW = HSQ.MainWindow
    if MW and MW.OpenSettings then MW:OpenSettings("notifications", "milestones.amount") end
  end
end

local function buildMenu(f)
  local menu = CreateFrame("Frame", MENU_NAME, f, "BackdropTemplate")
  menu:SetFrameStrata("FULLSCREEN_DIALOG")
  menu:SetFrameLevel(10)
  menu:SetClampedToScreen(true)
  menu:EnableMouse(true)
  if HSQ.Skin and HSQ.Skin:Enabled() then
    HSQ.Skin:Dialog(menu, { corner = 12 })
  elseif menu.SetBackdrop then
    menu:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    menu:SetBackdropColor(role("panel", 0.97))
  end
  if HSQ.Skin then HSQ.Skin:MarkDark(menu) end
  -- a click anywhere else closes it (the box's child: it hides with the box)
  local catcher = CreateFrame("Button", nil, f)
  catcher:SetAllPoints(UIParent)
  catcher:SetFrameStrata("FULLSCREEN_DIALOG")
  catcher:SetFrameLevel(1)
  catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local function close()
    menu.up = false
    catcher:Hide()
    menu:Hide()
  end
  menu.Close = close
  catcher:SetScript("OnClick", close)
  catcher:Hide()
  menu.catcher = catcher
  -- Escape (UISpecialFrames) and the box hiding come through here
  menu:SetScript("OnHide", function()
    menu.up = false
    catcher:Hide()
  end)
  menu.rows = {}
  for i = 1, 4 do
    local r = CreateFrame("Button", nil, menu)
    r:SetHeight(MENU_ROW_H)
    r:SetPoint("TOPLEFT", menu, "TOPLEFT", MENU_PAD, -MENU_PAD - (i - 1) * MENU_ROW_H)
    r:SetPoint("RIGHT", menu, "RIGHT", -MENU_PAD, 0)
    r.box = r:CreateTexture(nil, "ARTWORK")
    r.box:SetSize(18, 18)
    r.box:SetPoint("LEFT", r, "LEFT", 0, 0)
    r.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    r.check = r:CreateTexture(nil, "OVERLAY")
    r.check:SetAllPoints(r.box)
    r.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    r.text = W.Text(r, "", "GameFontHighlight")
    r.text:SetPoint("LEFT", r.box, "RIGHT", 4, 0)
    r.text:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.text:SetJustifyH("LEFT")
    r.text:SetWordWrap(false)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(role("highlight", 0.18))
    r:SetScript("OnClick", function(self)
      close()
      if self.id then HSQ.SafeCall(Box.MenuAct, Box, self.id) end
    end)
    menu.rows[i] = r
  end
  menu:SetSize(MENU_W, 2 * MENU_PAD + 4 * MENU_ROW_H)
  menu:Hide()
  if type(_G.UISpecialFrames) == "table" then table.insert(_G.UISpecialFrames, MENU_NAME) end
  return menu
end

-- The gear: open the menu under it, or close it when it is open.
function Box:ToggleMenu()
  local f = self.frame
  if not f then return false end
  f.menu = f.menu or buildMenu(f)
  local menu = f.menu
  if menu.up then menu.Close() return false end
  local widest = 0
  for i, item in ipairs(Box.MenuItems()) do
    local r = menu.rows[i]
    r.id, r.label, r.ticked = item.id, item.label, item.tick
    r.text:SetText(item.label)
    r.box:SetShown(item.tick ~= nil)
    r.check:SetShown(item.tick == true)
    local w = r.text.GetStringWidth and r.text:GetStringWidth()
    if type(w) == "number" and w > widest then widest = w end
  end
  -- as wide as its longest line (the words are longer in other languages)
  menu:SetWidth(math.max(MENU_W, math.ceil(widest) + 18 + 4 + 2 + 2 * MENU_PAD + 6))
  menu:ClearAllPoints()
  menu:SetPoint("TOPRIGHT", f.gear, "BOTTOMRIGHT", 0, -2)
  menu.catcher:Show()
  menu:Show()
  menu.up = true
  return true
end

HSQ:RegisterSlash("moments", function() Box:Show() end, L["see the recent moments"])

-- The lines on screen, for tests and for code that wants to point at them.
function Box:Rows()
  local out = {}
  local f = self.frame
  if not (f and self.open) then return out end
  -- (rows are kept and reused; only the first f.count hold a line)
  for i = 1, f.count or 0 do out[#out + 1] = f.rows[i] end
  return out
end

HSQ:On("MILESTONES_RECENT", function() Box:Refresh() end)
HSQ:On("SETTING_CHANGED", function(key)
  -- ("*": another profile was loaded)
  if key == "milestones.box" or key == "milestones" or key == "*" then Box:Refresh() end
end)
-- a fight starts: the box steps aside at once (the next looks bring it back)
HSQ:OnWoW("PLAYER_REGEN_DISABLED", function() if Box.open then Box:Refresh() end end)
