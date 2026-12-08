-- The What's new window: the changelog's news for the versions the player has not
-- seen, newest on top, scrolling as a whole. "Got it" (or closing it) marks them seen.
-- Logic and saved state: Help/WhatsNew.lua. Texts: Help/WhatsNewData.lua.
local _, HSQ = ...
local Page = HSQ:NewModule("WhatsNewPage")
HSQ.WhatsNewPage = Page
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

local WIN_W, WIN_H = 660, 470
local GAP = 6
local BULLET_INDENT = 18
local LINE_H = 15

local function num(v) return type(v) == "number" and v or nil end

-- Height of a wrapped text: the game's measure, or an estimate when it gives none.
local function textHeight(fs, text, width)
  local h = fs.GetStringHeight and num(fs:GetStringHeight())
  if h and h > 0 then return h end
  local perLine = math.max(10, math.floor(width / 6.5))
  return math.max(1, math.ceil(Util.Chars(text) / perLine)) * LINE_H
end

---------------------------------------------------------------------------
-- The pieces (kept in a pool, made once)
---------------------------------------------------------------------------
local function piece(self, kind, font)
  local pool = self.pool[kind]
  local n = self.used[kind] + 1
  self.used[kind] = n
  local fs = pool[n]
  if not fs then
    fs = W.Text(self.scroll.child, "", font, "LEFT")
    fs:SetWordWrap(true)
    pool[n] = fs
  end
  fs:ClearAllPoints()
  fs:Show()
  return fs
end

local function recolor(fs, role)
  fs:SetTextColor(HSQ.Skin:Color(fs:GetParent(), role))
end

---------------------------------------------------------------------------
-- Layout: every piece is placed from the top, as tall as its words
---------------------------------------------------------------------------
function Page:Layout()
  local f = self.frame
  if not f or not self.scroll then return end
  local child = self.scroll.child
  local width = num(child:GetWidth())
  if not width or width < 100 then width = num(self.scroll:GetWidth()) end
  if not width or width < 100 then width = WIN_W - 70 end
  for kind, pool in pairs(self.pool) do
    for i = 1, #pool do pool[i]:Hide() end
    self.used[kind] = 0
  end
  local y = 0
  local entries = HSQ.WhatsNew and HSQ.WhatsNew:Entries() or {}
  if #entries == 0 then
    local fs = piece(self, "bullet", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", child, "TOPLEFT", 0, 0)
    fs:SetWidth(width)
    fs:SetText(L["Nothing to show yet."])
    recolor(fs, "muted")
    y = textHeight(fs, L["Nothing to show yet."], width)
  end
  for ei, entry in ipairs(entries) do
    if ei > 1 then y = y + 14 end
    local head = piece(self, "version", "GameFontNormalLarge")
    head:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
    head:SetWidth(width)
    local title = string.format(L["Version %s"], entry.version)
    if entry.date then title = title .. "  (" .. entry.date .. ")" end
    head:SetText(title)
    recolor(head, "heading")
    y = y + 24
    for _, group in ipairs(entry.groups or {}) do
      y = y + 4
      local g = piece(self, "group", "GameFontNormal")
      g:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
      g:SetWidth(width)
      g:SetText(group.title)
      recolor(g, "gold")
      y = y + 20
      for _, b in ipairs(group.bullets or {}) do
        local fs = piece(self, "bullet", "GameFontHighlight")
        local w = width - BULLET_INDENT
        fs:SetPoint("TOPLEFT", child, "TOPLEFT", BULLET_INDENT, -y)
        fs:SetWidth(w)
        local lead = (b.lead and b.lead ~= "") and (HSQ.Theme:Hex("accent") .. b.lead .. "|r ") or ""
        local text = lead .. (b.text or "")
        fs:SetText(text)
        recolor(fs, "text")
        local dot = piece(self, "dot", "GameFontNormal")
        dot:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -y)
        dot:SetWidth(12)
        dot:SetText("\194\183")
        recolor(dot, "gold")
        y = y + textHeight(fs, text, w) + GAP
      end
    end
  end
  child:SetHeight(y + 8)
  if self.scroll.UpdateBar then self.scroll:UpdateBar() end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function build(self)
  local f = CreateFrame("Frame", "HearthsquareWhatsNew", UIParent, "BackdropTemplate")
  f:SetSize(WIN_W, WIN_H)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  W.DialogBackdrop(f)
  W.Dim(f)
  table.insert(UISpecialFrames, "HearthsquareWhatsNew")
  self.frame = f

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)

  f.title = W.Text(f, L["What's new"], "GameFontNormalLarge", "LEFT", true)
  f.title:SetPoint("TOPLEFT", 22, -20)
  f.title:SetTextColor(HSQ.Skin:Color(f, "heading"))
  f.sub = W.Text(f, "", "GameFontDisableSmall", "LEFT")
  f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
  f.sub:SetTextColor(HSQ.Skin:Color(f, "muted"))

  self.scroll = W.Scroll(f)
  self.scroll:SetPoint("TOPLEFT", 22, -66)
  self.scroll:SetPoint("BOTTOMRIGHT", -40, 56)
  self.pool = { version = {}, group = {}, bullet = {}, dot = {} }
  self.used = { version = 0, group = 0, bullet = 0, dot = 0 }

  f.gotIt = W.Button(f, L["Got it"], 120, function() f:Hide() end, "crimson")
  f.gotIt:SetPoint("BOTTOMRIGHT", -24, 18)

  -- closing it any way counts as seen
  f:SetScript("OnHide", function()
    if HSQ.WhatsNew then HSQ.WhatsNew:MarkSeen() end
  end)
  f:SetScript("OnSizeChanged", function() Page:Layout() end)
  self.scroll:HookScript("OnSizeChanged", function() Page:Layout() end)
  return f
end

function Page:Show()
  local f = self.frame or build(self)
  f.sub:SetText(string.format(L["Version %s"], tostring(HSQ.version or "")))
  self:Layout()
  f:Show()
  self:Layout()
  if self.scroll.SetVerticalScroll then self.scroll:SetVerticalScroll(0) end
  return f
end

function Page:Hide()
  if self.frame then self.frame:Hide() end
end
