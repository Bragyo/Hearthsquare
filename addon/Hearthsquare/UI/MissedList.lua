-- What you missed, in the new look (docs/MILESTONES-PLAN.md, Round 7): a number on the
-- minimap button counts the moments whose notice went by unseen. A click on it opens a
-- small sheet of paper with one plank per person; the X, Escape or a second click on the
-- number closes it. It never opens by itself.
-- Guild/Milestones.lua keeps the moments (Milestones:Recent, MILESTONES_RECENT). Classic
-- keeps its box (UI/MilestoneBox.lua). A plain table, not a module.
local _, HSQ = ...
local List = {}
HSQ.MissedList = List
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

List.WIDTH, List.ROW_H, List.VISIBLE = 372, 34, 4
local PAD, HEAD, FOOT = 16, 42, 28
local ICON, MEDAL, TIME_W = 26, 22, 50
local NAME = "HearthsquareMissed" -- (named for Escape: UISpecialFrames)

function List:On()
  local S = HSQ.Settings
  return W.Hall() ~= nil and S:Get("milestones") and S:Get("milestones.box") and true or false
end

---------------------------------------------------------------------------
-- One line per person
---------------------------------------------------------------------------
-- "now", "5 min", "3 h", "2 d"
function List.Ago(t)
  local s = type(t) == "number" and Util.Now() - t or 0
  if s < 60 then return L["now"] end
  if s < 3600 then return string.format(L["%d min"], math.floor(s / 60)) end
  if s < 86400 then return string.format(L["%d h"], math.floor(s / 3600)) end
  return string.format(L["%d d"], math.floor(s / 86400))
end

local MANY = { title = true, loot = true, recipe = true }
-- What one kind of moment is in a few words: "level 60", "3 titles", an item's name.
local function words(kind, ms)
  local M, m = HSQ.Milestones, ms[1]
  if kind == "level" then
    for _, x in ipairs(ms) do if (x.v or 0) > (m.v or 0) then m = x end end
    return M:What(m)
  end
  if #ms == 1 or not MANY[kind] then
    if kind == "title" then return string.format(L["title %s"], tostring(m.n or "?")) end
    if kind == "rank" then return tostring(m.n or "?") end
    return M:What(m)
  end
  local text = kind == "title" and L["%d titles"] or kind == "loot" and L["%d items"] or L["%d recipes"]
  return string.format(text, #ms)
end

-- The moments, one entry per person, the newest person first:
-- { name, class, t, kind, moments, words }. A guild first kill is an entry of its own.
function List.People(recent)
  local out, by = {}, {}
  for _, item in ipairs(recent or {}) do
    local m = item.moment
    local key = m.kind ~= "kill" and m.name
    local p = key and by[key]
    if not p then
      p = { name = key or nil, t = m.t or item.at, kind = m.kind, moments = {} }
      out[#out + 1] = p
      if key then by[key] = p end
    end
    p.moments[#p.moments + 1] = m
    p.class = p.class or HSQ.Milestones:View(m).class
  end
  for _, p in ipairs(out) do
    if p.name then
      local kinds, order = {}, {}
      for _, m in ipairs(p.moments) do
        local k = m.kind == "wish" and "loot" or m.kind
        if not kinds[k] then kinds[k] = {}; order[#order + 1] = k end
        table.insert(kinds[k], m)
      end
      local parts = {}
      for _, k in ipairs(order) do parts[#parts + 1] = words(k, kinds[k]) end
      p.words = table.concat(parts, ", ")
    else
      p.words = tostring(p.moments[1].n or "")
    end
  end
  return out
end

-- The first of a person's moments that can still be cheered.
local function toCheer(p)
  for _, m in ipairs(p.moments) do if m.live and not m.cheered then return m end end
end

---------------------------------------------------------------------------
-- The rows
---------------------------------------------------------------------------
local function tooltip(r)
  local p = r.person
  if not p then return end
  local Skin, T = HSQ.Skin, HSQ.MilestoneToast
  GameTooltip:SetOwner(r, "ANCHOR_LEFT")
  GameTooltip:SetText(p.name or L["Guild first kill"], Skin:Role("chromeGold"))
  local view = HSQ.Milestones:View(p.moments[1])
  local c = T.WHO_COLORS[view.who]
  if view.tag then
    if c then GameTooltip:AddLine(view.tag, c[1], c[2], c[3]) else GameTooltip:AddLine(view.tag) end
  end
  if view.friendGuild then GameTooltip:AddLine(string.format(L["Their guild: %s"], view.friendGuild), Skin:Role("chromeText")) end
  for i, m in ipairs(p.moments) do
    if i > 8 then GameTooltip:AddLine(string.format(L["and %d more"], #p.moments - 8), Skin:Role("muted")) break end
    GameTooltip:AddDoubleLine(HSQ.Milestones:Line(m), List.Ago(m.t), 1, 1, 1, 0.7, 0.7, 0.7)
  end
  GameTooltip:Show()
end

local function point(r, on)
  r.over = on
  local m = on and r.person and toCheer(r.person)
  r.cheer:SetShown(m ~= nil and m ~= false)
  r.ago:SetShown(not m)
  r.medal:SetShown(not m and r.person ~= nil and r.person.name ~= nil) -- (a first kill has its medal at the left)
end

local function makeRow(f)
  local Kit = W.Hall()
  local r = CreateFrame("Button", nil, f)
  HSQ.Skin:MarkParchment(r)
  r:SetSize(List.WIDTH - 2 * PAD, List.ROW_H - 2)
  r.icon = r:CreateTexture(nil, "ARTWORK", nil, 2)
  r.icon:SetSize(ICON, ICON)
  r.icon:SetPoint("LEFT", 3, 0)
  Kit:Picture(r.icon, r)
  -- (the dark disc behind the medal of a first kill)
  r.disc = r:CreateTexture(nil, "ARTWORK", nil, 1)
  r.disc:SetTexture("Interface\\Buttons\\WHITE8X8")
  r.disc:SetVertexColor(HSQ.Skin:Role("panel", 1))
  r.disc:SetAllPoints(r.icon)
  local mask = r:CreateMaskTexture()
  mask:SetAllPoints(r.disc)
  mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  r.disc:AddMaskTexture(mask)
  r.name = W.Text(r, "", "GameFontNormal", "LEFT")
  r.name:SetPoint("LEFT", r.icon, "RIGHT", 9, 0)
  r.name:SetWordWrap(false)
  r.ago = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
  r.ago:SetPoint("RIGHT", -8, 0)
  r.ago:SetWidth(TIME_W)
  r.ago:SetWordWrap(false)
  r.medal = r:CreateTexture(nil, "ARTWORK", nil, 2)
  r.medal:SetSize(MEDAL, MEDAL)
  r.medal:SetPoint("RIGHT", r.ago, "LEFT", -2, 0)
  r.words = W.Text(r, "", "GameFontHighlightSmall", "LEFT")
  r.words:SetPoint("LEFT", r.name, "RIGHT", 7, 0)
  r.words:SetPoint("RIGHT", r.medal, "LEFT", -5, 0)
  r.words:SetWordWrap(false)
  r.cheer = W.Button(r, L["Cheer"], 56, nil, "crimson")
  r.cheer:SetHeight(20)
  W.WidenToWords(r.cheer)
  r.cheer:SetPoint("RIGHT", -5, 0)
  r.cheer:Hide()
  r.cheer:SetScript("OnClick", function()
    local m = r.person and toCheer(r.person)
    if m then HSQ.SafeCall(HSQ.Milestones.Cheer, HSQ.Milestones, m) end
    point(r, r.over)
  end)
  r.cheer:HookScript("OnEnter", function() point(r, true) end)
  r.cheer:HookScript("OnLeave", function() point(r, false) end)
  r:SetScript("OnEnter", function(self) point(self, true); tooltip(self) end)
  r:SetScript("OnLeave", function(self)
    GameTooltip:Hide()
    if not self.cheer:IsMouseOver() then point(self, false) end
  end)
  -- a click opens their card; somebody who is not in the guild has none: a whisper
  r:SetScript("OnClick", function(self)
    local p = self.person
    if not p or not p.name then return end
    if HSQ.Members:Has(p.name) then
      f:Hide()
      HSQ.MemberCard:ShowCard(p.name)
    else
      HSQ.Milestones:Whisper(p.moments[1])
    end
  end)
  return r
end

local function fillRow(r, p)
  local Kit = W.Hall()
  local class = p.class and Kit.Stain(p.class) and p.class or "HOUSE"
  r.person = p
  if p.class then
    HSQ.MemberCard.ClassIcon(r.icon, p.class)
  else
    r.icon:SetTexture(HSQ.Notice.Medal(p.kind))
    r.icon:SetTexCoord(0, 1, 0, 1)
  end
  Kit:Framed(r.icon)
  r.disc:SetShown(p.class == nil)
  if not p.class then r.icon.ring:Show() end
  Kit:Person(r, class, { name = r.name, icon = r.icon, words = { r.words, r.ago } })
  r.nameText, r.wordsText, r.agoText = p.name or L["Guild first kill"], p.words, List.Ago(p.t)
  r.name:SetWidth(0)
  r.name:SetText(r.nameText)
  local w = r.name:GetStringWidth()
  r.name:SetWidth(math.min(type(w) == "number" and w + 2 or 150, 170))
  r.words:SetText(r.wordsText)
  r.ago:SetText(r.agoText)
  r.medal:SetTexture(HSQ.Notice.Medal(p.kind))
  r.medal:SetWidth(p.name and MEDAL or 1)
  point(r, r.over)
  r:Show()
end

---------------------------------------------------------------------------
-- The sheet
---------------------------------------------------------------------------
local function textButton(f, onClick)
  local b = CreateFrame("Button", nil, f)
  HSQ.Skin:MarkParchment(b)
  b.text = W.Text(b, "", "GameFontNormalSmall", "LEFT")
  b.text:SetPoint("LEFT")
  b.text:SetTextColor(HSQ.Skin:Color(b, "heading"))
  function b:Say(text)
    self.text:SetText(text)
    local w = self.text:GetStringWidth()
    self:SetSize(type(w) == "number" and w + 4 or 80, 18)
  end
  b:SetScript("OnClick", onClick)
  b:SetScript("OnEnter", function(self) self.text:SetAlpha(0.7) end)
  b:SetScript("OnLeave", function(self) self.text:SetAlpha(1) end)
  return b
end

local function build()
  local Skin = HSQ.Skin
  local f = CreateFrame("Frame", NAME, UIParent)
  List.frame = f
  f:SetSize(List.WIDTH, 200)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  Skin:Card(f)
  W.Stack(f, "card")
  table.insert(UISpecialFrames, NAME) -- Escape closes it
  f.title = W.Header(f, L["Lately in the guild"])
  f.title:SetPoint("TOPLEFT", PAD + 2, -15)
  f.close = Skin:CloseButton(f)
  f.close:SetPoint("TOPRIGHT", -PAD + 2, -10)
  f.more = textButton(f, function()
    f.all = not f.all
    List:Refresh()
  end)
  f.more:SetPoint("BOTTOMLEFT", PAD + 2, 9)
  f.clear = textButton(f, function()
    HSQ.Milestones:ClearRecent()
    f:Hide()
  end)
  f.clear:Say(L["Clear all"])
  f.clear:SetPoint("BOTTOMRIGHT", -PAD, 9)
  f.rows = {}
  f:Hide()
  f:HookScript("OnHide", function() f.all = false; GameTooltip:Hide() end)
  HSQ.Notice:Window(f)
  return f
end

local function shown() return List.frame ~= nil and List.frame:IsShown() and true or false end

-- Beside the minimap button; at the right edge when the player switched that off.
local function place(f)
  local b = HSQ.MinimapButton and HSQ.MinimapButton.button
  f:ClearAllPoints()
  if b and b:IsVisible() then f:SetPoint("TOPRIGHT", b, "TOPLEFT", -6, 8)
  else f:SetPoint("RIGHT", UIParent, "RIGHT", -100, 60) end
end

-- Draw it again while it is open; an empty list closes.
function List:Refresh()
  self:Badge()
  if not shown() then return false end
  local people = self:On() and List.People(HSQ.Milestones:Recent()) or {}
  local f = self.frame
  if #people == 0 then f:Hide() return false end
  local n = f.all and #people or math.min(#people, List.VISIBLE)
  for i = 1, n do
    local r = f.rows[i]
    if not r then
      r = makeRow(f)
      r:SetPoint("TOPLEFT", PAD, -HEAD - (i - 1) * List.ROW_H)
      f.rows[i] = r
    end
    fillRow(r, people[i])
  end
  for i = n + 1, #f.rows do f.rows[i].person = nil; f.rows[i]:Hide() end
  f.count = n
  f.more:SetShown(#people > List.VISIBLE)
  f.more:Say(f.all and L["Show less"] or string.format(L["%d more"], #people - n))
  f:SetHeight(HEAD + n * List.ROW_H + FOOT + 6)
  return true
end

function List:Open()
  if not self:On() then
    HSQ:Print(L["Recent moments are off. Turn them on under Settings, Notifications."])
    return false
  end
  if #HSQ.Milestones:Recent() == 0 then
    HSQ:Print(L["No recent moments."])
    return false
  end
  local f = self.frame or build()
  place(f)
  f:Show()
  HSQ.Milestones:LookedAt()
  return self:Refresh()
end

function List:Toggle()
  if shown() then self.frame:Hide() return false end
  return self:Open()
end

-- The rows on screen (for the tests).
function List:Rows()
  local out = {}
  if shown() then for i = 1, self.frame.count or 0 do out[i] = self.frame.rows[i] end end
  return out
end

---------------------------------------------------------------------------
-- The number on the minimap button: red while there is something new, quiet once
-- looked at, gone with an empty list
---------------------------------------------------------------------------
local function makeBadge(b)
  local c = CreateFrame("Button", nil, b)
  c:SetSize(20, 20)
  c:SetPoint("CENTER", b, "TOPRIGHT", -3, -4)
  c:SetFrameLevel(b:GetFrameLevel() + 3)
  c.art = c:CreateTexture(nil, "ARTWORK")
  c.art:SetAllPoints()
  c.art:SetTexture(HSQ.Skin:Path("count"))
  c.text = c:CreateFontString(nil, "OVERLAY", HSQ.Skin:Font(c, "GameFontHighlightSmall"))
  c.text:SetPoint("CENTER", 0, 0)
  c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  c:SetScript("OnClick", function(_, which)
    GameTooltip:Hide()
    if which == "RightButton" then HSQ.MainWindow:OpenSettings("notifications", "milestones.amount") else List:Toggle() end
  end)
  c:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(L["Lately in the guild"], HSQ.Skin:Role("chromeGold"))
    GameTooltip:AddLine(L["Click: see what you missed"], 1, 1, 1)
    GameTooltip:AddLine(L["Right-click: choose what pops up"], 1, 1, 1)
    GameTooltip:Show()
  end)
  c:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return c
end

function List:Badge()
  local b = HSQ.MinimapButton and HSQ.MinimapButton.button
  if not b then return end
  local list = self:On() and HSQ.Milestones:Recent() or {}
  local new = 0
  for _, item in ipairs(list) do if not item.looked then new = new + 1 end end
  local c = b.badge
  if not c then
    if #list == 0 then return end
    c = makeBadge(b)
    b.badge = c
  end
  c.number = new > 0 and new or #list
  c.text:SetText(tostring(c.number))
  c.new = new > 0
  c.art:SetDesaturated(not c.new)
  c:SetAlpha(c.new and 1 or 0.75)
  c:SetShown(#list > 0)
end

HSQ:On("MILESTONES_RECENT", function() List:Refresh() end)
HSQ:On("SETTING_CHANGED", function(key)
  if key == "milestones.box" or key == "milestones" or key == "minimapButton" or key == "*" then List:Refresh() end
end)
HSQ:OnWoW("PLAYER_REGEN_DISABLED", function() if shown() then List.frame:Hide() end end)
