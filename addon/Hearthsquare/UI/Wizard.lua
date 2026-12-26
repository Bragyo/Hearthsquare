-- First-time help, in three parts:
--   * the welcome wizard every player sees once (what you share with the guild,
--     who you are, a few settings),
--   * the Guild Master's setup wizard (town, loot rules, Crowns, officer rights),
--   * the introduction's first chapter, "Your first evening" (UI/Intro.lua).
-- The two wizards are the same window: leather and gold frame, the steps down the
-- left with the current one marked, a parchment page, Back and Next along the bottom.
local _, HSQ = ...
local Wizard = HSQ:NewModule("Wizard")
local W, L, Theme, Util = HSQ.Widgets, HSQ.L, HSQ.Theme, HSQ.Util

local GAP = 10
local DOT = "  \194\183  "
local RAIL_W, BAR_H, STEP_H = 170, 28, 36
local WELCOME_W, WELCOME_H = 760, 640 -- (tall enough for the twelve two-line rows of step 2)
local SETUP_W, SETUP_H = 640, 440

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function skinOn() return HSQ.Skin and HSQ.Skin:Enabled() end

local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or fallback
end

local function wrapped(parent, font, justify)
  local fs = W.Text(parent, "", font or "GameFontHighlight", justify)
  fs:SetWordWrap(true)
  fs:SetJustifyV("TOP")
  fs:SetSpacing(3)
  return fs
end

-- Room a button needs for its words (counted in letters, so Cyrillic fits too).
local function widthFor(text, least)
  return math.max(least or 90, Util.Chars(text) * 7 + 28)
end

-- A text color for a role (heading, accent, muted) that suits where the text sits.
local function tint(fs, parent, role)
  if HSQ.Skin then fs:SetTextColor(HSQ.Skin:Color(parent, role)) else fs:SetTextColor(Theme:Color(role)) end
end

-- Mark a button as the chosen one of a set (crimson in the Hearthsquare look,
-- the game's highlight otherwise).
local function mark(button, on)
  if skinOn() then button:SetStyle(on and "gold" or "stone")
  elseif on then button:LockHighlight() else button:UnlockHighlight() end
end

local function zebra(row, i)
  if skinOn() and i % 2 == 0 then
    local z = row:CreateTexture(nil, "BACKGROUND")
    z:SetAllPoints()
    z:SetColorTexture(HSQ.Skin:Role("zebra"))
  end
end

-- A page's heading with the gold rule under it. Returns the rule, to hang the
-- page's content under.
local function heading(p, title)
  p.head = W.Header(p, title)
  p.head:SetPoint("TOPLEFT", 0, 0)
  p.head:SetPoint("RIGHT", p, "RIGHT", 0, 0)
  p.head:SetWordWrap(true)
  local rule
  if skinOn() then
    rule = HSQ.Skin:Rule(p, true)
  else
    rule = CreateFrame("Frame", nil, p)
    rule:SetHeight(10)
    local line = W.Divider(rule)
    line:SetPoint("LEFT", 0, 0)
    line:SetPoint("RIGHT", 0, 0)
  end
  rule:SetPoint("TOPLEFT", p.head, "BOTTOMLEFT", 0, -4)
  rule:SetPoint("RIGHT", p, "RIGHT", 0, 0)
  p.rule = rule
  return rule
end

-- Controller: the shoulder buttons (or D-pad left and right) are Back and Next,
-- B closes. Only while a controller is switched on.
local function padNav(f, onBack, onNext)
  local pad = _G.C_GamePad
  if not (f.EnableGamePadButton and pad and pad.IsEnabled) then return end
  local function update()
    local ok, on = pcall(pad.IsEnabled)
    f:EnableGamePadButton(ok and on and f:IsShown() or false)
  end
  f:SetScript("OnGamePadButtonDown", function(_, button)
    if button == "PADLSHOULDER" or button == "PADDLEFT" then onBack()
    elseif button == "PADRSHOULDER" or button == "PADDRIGHT" then onNext()
    elseif button == "PAD2" then f:Hide() end
  end)
  f:HookScript("OnShow", update)
  f:HookScript("OnHide", function() f:EnableGamePadButton(false) end)
  update()
end

---------------------------------------------------------------------------
-- The wizard window: title bar, the steps on the left, a page, a button bar.
-- Returns the frame with .page (put the step's content here; .pageW x .pageH),
-- .bar (for Back and Next) and :SetStep(index, count).
---------------------------------------------------------------------------
local function wizardWindow(name, w, h, title, logo, labels)
  local Skin = HSQ.Skin
  local skinned = skinOn()
  local f = CreateFrame("Frame", name, UIParent, not skinned and "BackdropTemplate" or nil)
  f:SetSize(w, h)
  f:SetPoint("CENTER", 0, 10)
  HSQ.Widgets.Stack(f, "card") -- above the Hearthsquare window, below dropdown lists
  f:SetClampedToScreen(true) -- can never end up off the screen
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  table.insert(UISpecialFrames, name) -- Escape closes it
  local content
  if skinned then
    f.parts = Skin:Window(f, { title = title, logo = logo })
    -- a long title (other languages) is cut off before the close button
    f.parts.title:SetWidth(w - 170)
    f.parts.title:SetJustifyH("LEFT")
    f.parts.title:SetWordWrap(false)
    content = f.parts.content
  else
    W.DialogBackdrop(f)
    local close = HSQ.Skin:CloseButton(f)
    close:SetPoint("TOPRIGHT", -4, -4)
    f.titleText = W.Header(f, title)
    f.titleText:SetPoint("TOPLEFT", 22, -18)
    f.subText = W.Text(f, "", "GameFontHighlightSmall")
    f.subText:SetPoint("TOPLEFT", f.titleText, "BOTTOMLEFT", 0, -4)
    content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", 18, -64)
    content:SetPoint("BOTTOMRIGHT", -18, 18)
  end
  f.content = content

  -- the steps
  local rail = CreateFrame("Frame", nil, content)
  rail:SetPoint("TOPLEFT", 2, -4)
  rail:SetPoint("BOTTOMLEFT", 2, BAR_H + GAP)
  rail:SetWidth(RAIL_W)
  rail.rows = {}
  if W.Hall() then -- (calm wood behind the steps, not the seams of the boards)
    local shade = rail:CreateTexture(nil, "BACKGROUND", nil, -4)
    shade:SetPoint("TOPLEFT", -2, 4); shade:SetPoint("BOTTOMRIGHT", 5, 0)
    shade:SetColorTexture(Skin:Role("panel", 0.72))
  end
  for i, label in ipairs(labels) do
    local r = CreateFrame("Frame", nil, rail)
    r:SetHeight(STEP_H - 4)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * STEP_H)
    r:SetPoint("RIGHT", rail, "RIGHT", 0, 0)
    if skinned then
      r.plate = Skin:Plate(r, "plate-crimson", "BACKGROUND")
    else
      r.plate = r:CreateTexture(nil, "BACKGROUND")
      r.plate:SetAllPoints()
      r.plate:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
      r.plate:SetBlendMode("ADD")
      r.plate:SetVertexColor(Theme:Color("accent"))
    end
    r.plate:SetShown(false)
    r.num = W.Text(r, tostring(i), "GameFontNormal", "CENTER")
    r.num:SetPoint("LEFT", 8, 0)
    r.num:SetWidth(22)
    r.check = r:CreateTexture(nil, "ARTWORK")
    r.check:SetSize(16, 16)
    r.check:SetPoint("CENTER", r.num, "CENTER", 0, 0)
    r.check:SetTexture(icon("check", "Interface\\Buttons\\UI-CheckBox-Check"))
    r.label = W.Text(r, label, "GameFontNormal")
    r.label:SetPoint("LEFT", 36, 0)
    r.label:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.label:SetWordWrap(false)
    if skinned and i < #labels and HSQ.MainWindow.NavDivider then
      local sep = HSQ.MainWindow.NavDivider(r)
      sep:SetPoint("TOPLEFT", r, "BOTTOMLEFT", 8, -1)
      sep:SetPoint("TOPRIGHT", r, "BOTTOMRIGHT", -8, -1)
    end
    rail.rows[i] = r
  end
  f.rail = rail

  local divider = Util.Crisp(content:CreateTexture(nil, "ARTWORK"))
  divider:SetWidth(1)
  divider:SetPoint("TOPLEFT", rail, "TOPRIGHT", 5, 2)
  divider:SetPoint("BOTTOMLEFT", rail, "BOTTOMRIGHT", 5, -2)
  if skinned then
    divider:SetColorTexture(HSQ.Skin:Role("chromeLine", 0.45))
  else
    divider:SetColorTexture(Theme:Color("trim"))
    divider:SetAlpha(0.25)
  end

  -- the page
  local area = CreateFrame("Frame", nil, content)
  area:SetPoint("TOPLEFT", rail, "TOPRIGHT", 12, 4)
  area:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -2, BAR_H + GAP)
  if skinned then Skin:Page(area) end
  f.page = CreateFrame("Frame", nil, area)
  f.page:SetPoint("TOPLEFT", 18, -14)
  f.page:SetPoint("BOTTOMRIGHT", -16, 16)
  -- the window has one size, so the page's room is known: window, minus the
  -- frame (36 x 82), the steps and gaps (186), the bar (38) and the page's margins (34 x 30)
  f.pageW, f.pageH = w - 256, h - 150

  -- Back and Next
  f.bar = CreateFrame("Frame", nil, content)
  f.bar:SetPoint("BOTTOMLEFT", 2, 2)
  f.bar:SetPoint("BOTTOMRIGHT", -2, 2)
  f.bar:SetHeight(BAR_H)

  function f:SetSub(text)
    if self.parts then self.parts:SetSubtitle(text) else self.subText:SetText(text or "") end
  end
  function f:SetStep(index, count)
    for i, r in ipairs(rail.rows) do
      r.plate:SetShown(i == index)
      r.check:SetShown(i < index)
      r.num:SetShown(i >= index)
      local cr, cg, cb
      if i == index then cr, cg, cb = 1, 0.96, 0.88           -- fixed color: where you are, the brightest tone on the dark rail
      elseif i < index then cr, cg, cb = HSQ.Skin:Role("chromeGold")   -- done
      else cr, cg, cb = 0.66, 0.58, 0.44 end                  -- fixed color: still to come, a dim tone on the dark rail
      r.label:SetTextColor(cr, cg, cb)
      r.num:SetTextColor(cr, cg, cb)
    end
    self:SetSub(string.format(L["Step %d of %d"], index, count))
  end
  f:Hide()
  return f
end

---------------------------------------------------------------------------
-- Welcome wizard (every player, first open)
---------------------------------------------------------------------------
Wizard.WELCOME = {
  { key = "welcome", label = "Welcome" },
  { key = "share", label = "What you share" },
  { key = "about", label = "About you" },
  { key = "comfort", label = "Comfort" },
  { key = "done", label = "You're set" },
}

-- Settings worth a look on the first day (only the ones that exist are shown).
local COMFORT = { "lootPopup", "toasts", "replaceGuildWindow", "autoLinkAlts" }

function Wizard:NeedsWelcome()
  local char = HSQ.DB and HSQ.DB.char
  return char ~= nil and not char.welcomeDone
end

-- A town's painted picture cropped to a wide strip (plates are 3:2), with the
-- town's name along its bottom edge. :Set(town) returns false when there is no
-- painting (a town without one, or the plain look).
local function townPicture(parent, w, h)
  local p = CreateFrame("Frame", nil, parent)
  p:SetSize(w, h)
  local edge = p:CreateTexture(nil, "BACKGROUND")
  edge:SetAllPoints()
  edge:SetColorTexture(HSQ.Skin:Role("edge"))
  p.tex = p:CreateTexture(nil, "ARTWORK")
  p.tex:SetPoint("TOPLEFT", 1, -1)
  p.tex:SetPoint("BOTTOMRIGHT", -1, 1)
  p.band = p:CreateTexture(nil, "ARTWORK", nil, 2)
  p.band:SetPoint("BOTTOMLEFT", 1, 1)
  p.band:SetPoint("BOTTOMRIGHT", -1, 1)
  p.band:SetHeight(20)
  p.band:SetColorTexture(HSQ.Skin:Role("shade", 0.62))
  -- light text on the dark band (not the page's ink font)
  p.tag = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  p.tag:SetPoint("CENTER", p.band, "CENTER", 0, 0)
  function p:Set(town)
    local path, bottom
    if town and HSQ.Towns and HSQ.Towns.PlateTexture then path, bottom = HSQ.Towns.PlateTexture(town.key) end
    if not path then return false end
    bottom = bottom or 1
    local aspect = w / h
    HSQ.Skin:Paint(self.tex, path)
    if aspect >= 1.5 then
      -- wider than the plate: keep the full width, trim top and bottom evenly
      local keep = bottom * 1.5 / aspect
      local v = (bottom - keep) / 2
      self.tex:SetTexCoord(0, 1, v, v + keep)
    else
      local keep = aspect / 1.5
      local u = (1 - keep) / 2
      self.tex:SetTexCoord(u, u + keep, 0, bottom)
    end
    self.tag:SetText(L["Our town: "] .. L[town.name])
    return true
  end
  return p
end

-- Step 1: what Hearthsquare is, with the guild's town.
local function buildWelcomePage(f, p)
  local PIC_H, CARD_H = 150, 104
  local pic = townPicture(p, f.pageW, PIC_H)
  pic:SetPoint("TOPLEFT", 0, 0)
  p.pic = pic
  p.head = W.Header(p, "")
  p.head:SetWordWrap(false)
  p.text = wrapped(p, "GameFontHighlight")
  p.text:SetPoint("TOPLEFT", p.head, "BOTTOMLEFT", 0, -8)
  p.text:SetPoint("RIGHT", p, "RIGHT", 0, 0)
  p.text:SetText(L["Hearthsquare is your guild's home: one window for everything your guild does together."] .. " "
    .. L["See who's around, sign up for raids, follow loot that is shared by clear rules, and visit the town your guild calls home."]
    .. "\n\n" .. L["First, a few quick questions. You decide what your guild can see about you, and nothing personal is shared until you have chosen."])

  -- what's inside, in four small pictures
  local card = W.Card(p, nil)
  card:SetPoint("BOTTOMLEFT", 0, 0)
  card:SetPoint("BOTTOMRIGHT", 0, 0)
  card:SetHeight(CARD_H)
  local cells = {
    { "tankard", "INV_Drink_05", L["Tavern"], L["Who's around and guild chat"] },
    { "swords", "Ability_Warrior_BattleShout", L["War Room"], L["Raids, events and sign-ups"] },
    { "chest", "INV_Box_02", L["Loot Office"], L["Loot shared by clear rules"] },
    { "house", "INV_Misc_Rune_01", L["Town Square"], L["The town your guild calls home"] },
  }
  local cw = math.floor((f.pageW - 24 - GAP) / 2)
  for i, c in ipairs(cells) do
    local cell = CreateFrame("Frame", nil, card.body)
    cell:SetSize(cw, 42)
    cell:SetPoint("TOPLEFT", ((i - 1) % 2) * (cw + GAP), -math.floor((i - 1) / 2) * 46)
    local tex = cell:CreateTexture(nil, "ARTWORK")
    tex:SetSize(28, 28)
    tex:SetPoint("LEFT", 2, 0)
    tex:SetTexture(icon(c[1], "Interface\\Icons\\" .. c[2]))
    local title = W.Text(cell, c[3], "GameFontNormal")
    title:SetPoint("TOPLEFT", tex, "TOPRIGHT", 8, 4)
    title:SetPoint("RIGHT", cell, "RIGHT", 0, 0)
    title:SetWordWrap(false)
    local line = wrapped(cell, "GameFontDisableSmall")
    line:SetSpacing(1)
    line:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    line:SetPoint("RIGHT", cell, "RIGHT", 0, 0)
    line:SetHeight(24)
    line:SetText(c[4])
  end

  function p:Refresh()
    local town = HSQ.Town and HSQ.Town:Current()
    local painted = pic:Set(town)
    pic:SetShown(painted)
    self.head:ClearAllPoints()
    self.head:SetPoint("TOPLEFT", self, "TOPLEFT", 0, painted and -(PIC_H + GAP) or 0)
    self.head:SetPoint("RIGHT", self, "RIGHT", 0, 0)
    self.head:SetText(string.format(L["Welcome, %s!"], HSQ.Members.me or ""))
  end
end

-- Step 2: the list of what is shared. Nothing is written until Next.
local function buildSharePage(f, p)
  local Privacy = HSQ.Privacy
  local cats = Privacy.CATEGORIES
  local NOTE_H = 56
  local EYE = icon("eye", "Interface\\RaidFrame\\ReadyCheck-Ready")
  local LOCK = icon("padlock", "Interface\\RaidFrame\\ReadyCheck-NotReady")
  local toggleW = math.max(widthFor(L["Shared"], 92), widthFor(L["Private"], 92))
  local top = heading(p, L["What do you want to share with your guild?"])

  local note = wrapped(p, "GameFontHighlightSmall")
  note:SetPoint("BOTTOMLEFT", 0, 0)
  note:SetPoint("BOTTOMRIGHT", 0, 0)
  note:SetHeight(NOTE_H)
  note:SetText(L["Whatever you switch off never leaves your computer."] .. " "
    .. L["Your guildmates' Hearthsquare is told you asked for privacy, deletes any copy it has and shows \"asked to keep this private\" instead."]
    .. " " .. L["You can change this any time in Settings."])

  local rows = {}
  p.rows = {}
  local function paint()
    local shared = 0
    for i, c in ipairs(cats) do
      local r, on = rows[i], f.share[c.id] and true or false
      if on then shared = shared + 1 end
      r.icon:SetTexture(on and EYE or LOCK)
      r.toggle:SetText(on and L["Shared"] or L["Private"])
      mark(r.toggle, on)
      tint(r.title, r, on and "accent" or "muted")
    end
    p.count:SetText(string.format(L["%d of %d shared"], shared, #cats))
  end
  local function setAll(on)
    for _, c in ipairs(cats) do f.share[c.id] = on end
    paint()
  end

  local all = W.Button(p, L["Share everything"], widthFor(L["Share everything"], 150), function() setAll(true) end, "stone")
  all:SetPoint("BOTTOMLEFT", 0, NOTE_H + 8)
  local none = W.Button(p, L["Keep everything private"], widthFor(L["Keep everything private"], 190), function() setAll(false) end, "stone")
  none:SetPoint("LEFT", all, "RIGHT", 8, 0)
  p.all, p.none = all, none
  p.count = W.Text(p, "", "GameFontDisableSmall", "RIGHT")
  p.count:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -2, NOTE_H + 14)
  -- in a language with long button words there is no room left for the count
  local used = widthFor(L["Share everything"], 150) + 8 + widthFor(L["Keep everything private"], 190)
  p.count:SetShown(used + 110 <= f.pageW)

  local card = W.Card(p, nil)
  card:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -6)
  card:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, NOTE_H + 8 + 24 + GAP)
  local body = card.body
  for i, c in ipairs(cats) do
    local r = CreateFrame("Button", nil, body)
    zebra(r, i)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(HSQ.Skin:Role("rowHover"))
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(20, 20)
    r.icon:SetPoint("LEFT", 6, 0)
    local function flip()
      f.share[c.id] = not f.share[c.id]
      HSQ.PlaySound(f.share[c.id] and 856 or 857)
      paint()
    end
    r.toggle = W.Button(r, "", toggleW, flip, "crimson")
    r.toggle:SetPoint("RIGHT", -4, 0)
    r.title = W.Text(r, L[c.short], "GameFontNormal")
    r.title:SetPoint("BOTTOMLEFT", r, "LEFT", 34, 1)
    r.title:SetPoint("RIGHT", r.toggle, "LEFT", -8, 0)
    r.title:SetWordWrap(false)
    r.line = W.Text(r, L[c.what], "GameFontDisableSmall")
    r.line:SetPoint("TOPLEFT", r, "LEFT", 34, -1)
    r.line:SetPoint("RIGHT", r.toggle, "LEFT", -8, 0)
    r.line:SetWordWrap(false)
    r:SetScript("OnClick", flip) -- the whole row is the switch
    W.AttachHelp(r, L[c.short], L[c.help])
    rows[i] = r
    p.rows[c.id] = r
  end
  -- the rows share the card's height evenly
  local function layout()
    local h = body:GetHeight()
    if type(h) ~= "number" or h < 40 then h = #rows * 32 end
    local rh = math.max(24, math.min(40, math.floor(h / math.max(1, #rows))))
    -- two lines of text need 28: in a lower row only the name shows (the rest is in its tooltip)
    local two = rh >= 28
    for i, r in ipairs(rows) do
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(i - 1) * rh)
      r:SetPoint("RIGHT", body, "RIGHT", 0, 0)
      r:SetHeight(rh)
      r.title:ClearAllPoints()
      if two then r.title:SetPoint("BOTTOMLEFT", r, "LEFT", 34, 1) else r.title:SetPoint("LEFT", r, "LEFT", 34, 0) end
      r.title:SetPoint("RIGHT", r.toggle, "LEFT", -8, 0)
      r.line:SetShown(two)
    end
    p.twoLines = two
  end
  body:SetScript("OnSizeChanged", layout)
  layout()

  function p:Refresh() layout(); paint() end
  -- leaving with Next: write the switches and confirm (this is what starts sharing)
  function p:Leave()
    for _, c in ipairs(cats) do
      HSQ.Settings:Set("share." .. c.id, f.share[c.id] and true or false)
    end
    Privacy:Confirm()
  end
end

-- A spec name the guild's records accept: trimmed, at most 30 bytes, whole letters.
local function cleanSpec(text)
  local s = Util.Trim(tostring(text or ""))
  while #s > 30 do
    local cut = s:gsub("[%z\1-\127\192-\255][\128-\191]*$", "")
    if #cut >= #s then cut = s:sub(1, 30) end
    s = cut
  end
  s = Util.Trim(s)
  return s ~= "" and s or nil
end

-- Step 3: your role and spec, and your characters on this account.
local function buildAboutPage(f, p)
  local Events, Alts, Census = HSQ.Events, HSQ.Alts, HSQ.Census
  local CHAR_ROWS, CHAR_H, NOTE_H = 5, 30, 30
  local top = heading(p, L["About you"])

  -- role and spec (room for a hint of two lines)
  local roleCard = W.Card(p, L["Your role"])
  roleCard:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -6)
  roleCard:SetPoint("RIGHT", p, "RIGHT", 0, 0)
  roleCard:SetHeight(124)
  local rb = roleCard.body
  p.roleButtons = {}
  local x, first = 0, nil
  for _, role in ipairs(Events.ROLES) do
    local text = L[Events.ROLE_LABEL[role]]
    local b = W.Button(rb, text, widthFor(text, 92), function()
      f.role = role
      HSQ.PlaySound(856)
      p:Refresh()
    end, "stone")
    b:SetPoint("TOPLEFT", x, -16)
    x = x + b:GetWidth() + 6
    p.roleButtons[role] = b
    first = first or b
  end
  W.Label(rb, L["Main role"], first)
  p.spec = W.EditBox(rb, 150)
  p.spec:SetPoint("TOPLEFT", x + 12, -17)
  p.spec:SetPoint("RIGHT", rb, "RIGHT", 0, 0)
  p.spec:SetMaxBytes(31) -- the guild's records take 30
  W.Label(rb, L["Spec (optional)"], p.spec)
  p.roleHint = wrapped(rb, "GameFontDisableSmall")
  p.roleHint:SetPoint("TOPLEFT", 2, -48)
  p.roleHint:SetPoint("RIGHT", rb, "RIGHT", 0, 0)

  -- characters
  local charCard = W.Card(p, L["Your characters"])
  charCard:SetPoint("TOPLEFT", roleCard, "BOTTOMLEFT", 0, -GAP)
  charCard:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
  local cb = charCard.body
  p.charNote = wrapped(cb, "GameFontHighlightSmall")
  p.charNote:SetPoint("TOPLEFT", 2, 0)
  p.charNote:SetPoint("RIGHT", cb, "RIGHT", 0, 0)
  p.more = W.Text(charCard, "", "GameFontDisableSmall", "RIGHT")
  p.more:SetPoint("TOPRIGHT", -14, -16)

  local offset = 0
  local notMineW = widthFor(L["Not mine"], 90)
  local mainW = math.max(widthFor(L["Main"], 100), widthFor(L["Make main"], 100))
  p.charRows = {}
  for i = 1, CHAR_ROWS do
    local r = CreateFrame("Frame", nil, cb)
    r:SetHeight(CHAR_H - 2)
    r:SetPoint("TOPLEFT", 0, -(NOTE_H + 6) - (i - 1) * CHAR_H)
    r:SetPoint("RIGHT", cb, "RIGHT", 0, 0)
    zebra(r, i)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(24, 24)
    r.icon:SetPoint("LEFT", 4, 0)
    r.notMine = W.Button(r, L["Not mine"], notMineW, function()
      local name = r.charName
      if not name then return end
      W.Confirm("HSQ_NOTMINE", string.format(L["Is %s someone else's character? It will no longer be linked to your characters on this computer."], name), function()
        Alts:NotMine(name)
        if f.mainPick == name then f.mainPick, f.mainTouched = nil, false end
        p:Refresh()
      end)
    end, "quiet")
    r.notMine:SetPoint("RIGHT", -2, 0)
    W.AttachHelp(r.notMine, L["Not mine"], L["For a shared computer: takes this character off your list, so it is never linked to yours."])
    r.main = W.Button(r, "", mainW, function()
      if not r.charName then return end
      f.mainPick, f.mainTouched = r.charName, true
      HSQ.PlaySound(856)
      p:Refresh()
    end, "stone")
    r.main:SetPoint("RIGHT", -(notMineW + 8), 0)
    r.name = W.Text(r, "", "GameFontNormal")
    r.name:SetPoint("BOTTOMLEFT", r, "LEFT", 36, 0)
    r.name:SetPoint("RIGHT", r.main, "LEFT", -8, 0)
    r.name:SetWordWrap(false)
    r.line = W.Text(r, "", "GameFontDisableSmall")
    r.line:SetPoint("TOPLEFT", r, "LEFT", 36, -1)
    r.line:SetPoint("RIGHT", r.main, "LEFT", -8, 0)
    r.line:SetWordWrap(false)
    p.charRows[i] = r
  end
  cb:EnableMouseWheel(true)
  cb:SetScript("OnMouseWheel", function(_, delta)
    offset = math.max(0, offset - delta)
    p:Refresh()
  end)

  -- This account's characters in the guild (always with the one played now),
  -- the account's main, and a main set by hand on the member card (another account).
  local function characters()
    local me = HSQ.Members.me
    local list, acctMain = Alts:AccountChars()
    local out, seen = {}, {}
    for _, n in ipairs(list) do out[#out + 1] = n; seen[n] = true end
    if me and not seen[me] then table.insert(out, 1, me); seen[me] = true end
    local byHand
    if HSQ.DB:GuildKey() then
      local declared = Alts:Declared()
      if declared and not seen[declared] then byHand = declared end
    end
    return out, acctMain, byHand
  end
  p.Characters = characters

  -- The main the summary shows: the pick made here, else what is already set.
  function p:MainName()
    local _, acctMain, byHand = characters()
    return f.mainPick or byHand or acctMain or HSQ.Members.me
  end

  function p:Reset()
    offset = 0
    local prof = Census:Profile(HSQ.Members.me)
    self.spec:SetText(prof and prof.spec or "")
  end

  function p:Refresh()
    local me = HSQ.Members.me
    local inGuild = HSQ.DB:GuildKey() ~= nil
    for role, b in pairs(self.roleButtons) do
      mark(b, f.role == role)
      b:SetEnabled(inGuild)
    end
    if not inGuild then
      self.roleHint:SetText(L["Join a guild to set your role and your characters."])
    elseif f.role then
      self.roleHint:SetText(L["Raid leaders see this when they build groups."])
    else
      local guess = Census:RoleOf(me)
      self.roleHint:SetText(string.format(L["Not set yet. Until you pick one, Hearthsquare assumes %s."], L[Events.ROLE_LABEL[guess] or guess]))
    end

    local list, acctMain, byHand = characters()
    local shownMain = f.mainPick or (not byHand and (acctMain or me)) or nil
    local note
    if #list <= 1 then
      note = L["This is your only character in the guild on this account, so it is your main."]
    else
      note = L["Your characters in the guild on this account. Pick your main; the others become its alts."]
    end
    if byHand then note = note .. " " .. string.format(L["Your main is %s, set by hand on your member card."], byHand) end
    self.charNote:SetText(note)
    local many = #list > 1
    offset = math.max(0, math.min(offset, #list - CHAR_ROWS))
    for i, r in ipairs(self.charRows) do
      local name = many and list[offset + i] or nil
      r.charName = name
      if name then
        local m = HSQ.Members:Get(name)
        local class = m and m.class
        HSQ.MemberCard.ClassIcon(r.icon, class)
        r.name:SetText(HSQ.MemberCard.ClassColor(class) .. name .. "|r")
        local bits = {}
        if m and m.level then bits[#bits + 1] = L["Level"] .. " " .. m.level end
        if class and Census.CLASS_LABEL[class] then bits[#bits + 1] = L[Census.CLASS_LABEL[class]] end
        if name == me then bits[#bits + 1] = L["this character"] end
        r.line:SetText(table.concat(bits, DOT))
        local isMain = name == shownMain
        r.main:SetText(isMain and L["Main"] or L["Make main"])
        mark(r.main, isMain)
        r.notMine:SetShown(name ~= me)
        r:Show()
      else
        r:Hide()
      end
    end
    local below = many and (#list - offset - CHAR_ROWS) or 0
    self.more:SetText(below > 0 and string.format(L["%d more"], below) or "")
  end

  -- leaving with Next: save what changed
  function p:Leave()
    if not HSQ.DB:GuildKey() then return end
    local me = HSQ.Members.me
    local spec = cleanSpec(self.spec:GetText())
    local prof = Census:Profile(me)
    local oldRole, oldSpec = prof and prof.role or nil, prof and prof.spec or nil
    if f.role ~= oldRole or spec ~= oldSpec then Census:SetMyProfile(f.role, spec) end
    if f.mainTouched and f.mainPick then
      Alts:ChooseMain(f.mainPick == me and "" or f.mainPick)
      f.mainTouched = false
    end
  end
end

-- Step 4: a few settings, each with what it does written under it.
local function buildComfortPage(f, p)
  local top = heading(p, L["A few settings to start with"])
  local more = wrapped(p, "GameFontDisableSmall")
  more:SetPoint("BOTTOMLEFT", 2, 0)
  more:SetPoint("BOTTOMRIGHT", 0, 0)
  more:SetHeight(16)
  more:SetText(L["All other settings are in Settings. You can change these there too, any time."])
  local card = W.Card(p, nil)
  card:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -6)
  card:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 16 + GAP)
  local body = card.body
  p.controls = {}
  local above
  for _, key in ipairs(COMFORT) do
    local def = HSQ.Settings:Def(key)
    if def then
      local control = W.SettingControl(body, def)
      if above then control:SetPoint("TOPLEFT", above, "BOTTOMLEFT", -32, -16) else control:SetPoint("TOPLEFT", 0, -4) end
      local help = wrapped(body, "GameFontDisableSmall")
      help:SetPoint("TOPLEFT", control, "BOTTOMLEFT", 32, 0)
      help:SetWidth(f.pageW - 24 - 40)
      help:SetText(L[def.help])
      p.controls[key] = control
      above = help
    end
  end
  function p:Refresh()
    for _, control in pairs(self.controls) do control:Refresh() end
  end
end

-- Step 5: what was chosen, then the walk through the first evening (or straight in).
local function buildDonePage(f, p)
  local top = heading(p, L["You're all set"])
  local card = W.Card(p, L["Your choices"])
  card:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -6)
  card:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 76)
  p.summary = wrapped(card.body, "GameFontHighlight")
  p.summary:SetPoint("TOPLEFT", 2, -2)
  p.summary:SetPoint("BOTTOMRIGHT", -2, 2)

  -- the main button is the walk; skipping it is the quiet one
  p.open = W.Button(p, L["Skip for now"], widthFor(L["Skip for now"], 130), function() Wizard:FinishWelcome(false) end, "quiet")
  p.open:SetPoint("BOTTOMRIGHT", p, "BOTTOM", -4, 34)
  p.tour = W.Button(p, L["Show me around (1 minute)"], widthFor(L["Show me around (1 minute)"], 200), function() Wizard:FinishWelcome(true) end, "gold")
  p.tour:SetPoint("BOTTOMLEFT", p, "BOTTOM", 4, 34)
  local again = wrapped(p, "GameFontDisableSmall", "CENTER")
  again:SetPoint("BOTTOMLEFT", 0, 0)
  again:SetPoint("BOTTOMRIGHT", 0, 0)
  again:SetHeight(26)
  again:SetText(L["To see this welcome again, type /hsq welcome."])

  function p:Refresh()
    local Privacy = HSQ.Privacy
    local hex = Theme:PageHex("heading")
    local shared, private = {}, {}
    for _, c in ipairs(Privacy.CATEGORIES) do
      local list = Privacy:Wants(c.id) and shared or private
      list[#list + 1] = L[c.short]
    end
    local lines = {}
    local function add(label, value) lines[#lines + 1] = hex .. label .. ":|r  " .. value end
    add(L["Shared with your guild"], #shared > 0 and table.concat(shared, ", ") or L["Nothing"])
    add(L["Kept private"], #private > 0 and table.concat(private, ", ") or L["Nothing"])
    if HSQ.DB:GuildKey() then
      local me = HSQ.Members.me
      local prof = HSQ.Census:Profile(me)
      local role = prof and prof.role and L[HSQ.Events.ROLE_LABEL[prof.role] or prof.role] or L["Not set"]
      if prof and prof.spec then role = role .. " (" .. prof.spec .. ")" end
      add(L["Your role"], role)
      local about = f.pageFor.about
      add(L["Your main character"], about and about.MainName and about:MainName() or me)
    end
    if Wizard:NeedsSetup() then
      lines[#lines + 1] = hex .. L["Next: a few questions to set up Hearthsquare for your guild."] .. "|r"
    end
    lines[#lines + 1] = L["Every page has a question mark at its top right."]
    self.summary:SetText(table.concat(lines, "\n\n"))
  end
end

local WELCOME_PAGES = {
  welcome = buildWelcomePage, share = buildSharePage, about = buildAboutPage,
  comfort = buildComfortPage, done = buildDonePage,
}

function Wizard:BuildWelcome()
  local labels = {}
  for i, s in ipairs(self.WELCOME) do labels[i] = L[s.label] end
  local f = wizardWindow("HearthsquareWelcome", WELCOME_W, WELCOME_H, L["Welcome to Hearthsquare"], "house", labels)
  f.index, f.share = 1, {}
  f.pages, f.pageFor = {}, {}
  for i, s in ipairs(self.WELCOME) do
    local p = CreateFrame("Frame", nil, f.page)
    p:SetAllPoints()
    f.pages[i], f.pageFor[s.key] = p, p
    WELCOME_PAGES[s.key](f, p)
    p:Hide()
  end
  f.back = W.Button(f.bar, L["Back"], widthFor(L["Back"], 100), function() Wizard:WelcomeBack() end, "stone")
  f.back:SetPoint("LEFT", 0, 0)
  f.next = W.Button(f.bar, L["Next"], math.max(widthFor(L["Next"], 120), widthFor(L["Done"], 120)), function() Wizard:WelcomeNext() end, "crimson")
  f.next:SetPoint("RIGHT", 0, 0)
  f.hint = W.Text(f.bar, L["You can close this and finish later: it comes back next time."], "GameFontDisableSmall", "CENTER")
  f.hint:SetPoint("LEFT", f.back, "RIGHT", 10, 0)
  f.hint:SetPoint("RIGHT", f.next, "LEFT", -10, 0)
  f.hint:SetWordWrap(false)
  padNav(f, function() Wizard:WelcomeBack() end, function() Wizard:WelcomeNext() end)
  self.welcome = f
  return f
end

function Wizard:ShowWelcome()
  local f = self.welcome or self:BuildWelcome()
  if HSQ.Intro then HSQ.Intro:Close(); HSQ.Intro:HideCard() end -- one thing at a time
  f.index = 1
  -- the rows start from the switches as they are now
  f.share = {}
  for _, c in ipairs(HSQ.Privacy.CATEGORIES) do f.share[c.id] = HSQ.Privacy:Wants(c.id) end
  local prof = HSQ.Census:Profile(HSQ.Members.me)
  f.role = prof and prof.role or nil
  f.mainPick, f.mainTouched = nil, false
  for _, p in ipairs(f.pages) do if p.Reset then p:Reset() end end
  f:Show()
  self:RenderWelcome()
end

function Wizard:RenderWelcome()
  local f = self.welcome
  local count = #self.WELCOME
  for i, p in ipairs(f.pages) do p:SetShown(i == f.index) end
  local p = f.pages[f.index]
  if p.Refresh then p:Refresh() end
  f:SetStep(f.index, count)
  local last = f.index >= count
  f.back:SetShown(f.index > 1)
  f.next:SetText(last and L["Done"] or L["Next"])
  -- on the last step the page's own "Show me around" is the main button
  f.next:SetStyle(last and "stone" or "crimson")
end

function Wizard:WelcomeBack()
  local f = self.welcome
  if not f or f.index <= 1 then return end
  f.index = f.index - 1
  self:RenderWelcome()
end

function Wizard:WelcomeNext()
  local f = self.welcome
  if not f then return end
  local p = f.pages[f.index]
  if p.Leave then p:Leave() end
  if f.index >= #self.WELCOME then return self:FinishWelcome(false) end
  f.index = f.index + 1
  self:RenderWelcome()
end

-- The welcome is done (only here: closing it early brings it back next time).
-- A Guild Master who has not set the guild up yet goes on to that wizard.
function Wizard:FinishWelcome(tour)
  local char = HSQ.DB.char
  char.welcomeDone = true
  if self.welcome then self.welcome:Hide() end
  local MW = HSQ.MainWindow
  if not (MW.frame and MW.frame:IsShown()) then MW:Show() end
  -- the walk was offered here, so it no longer starts by itself
  if not tour then char.tutorialDone = true end
  if self:NeedsSetup() then
    self:ShowSetup()
    self.tourAfterSetup = tour and true or nil -- the walk follows the setup
  elseif tour then
    self:StartTutorial(true)
  end
end

---------------------------------------------------------------------------
-- Setup wizard (Guild Master, first open)
---------------------------------------------------------------------------
function Wizard:NeedsSetup()
  if not HSQ.DB:GuildKey() or not HSQ.Permissions:Can("rights.edit") then return false end
  local g = HSQ.DB:Guild()
  if g.config.wizardDone then return false end
  local _, chosen = HSQ.Town:Current()
  return not chosen
end

function Wizard:ShowSetup()
  local f = self.setup
  if not f then
    local labels = {}
    for i, s in ipairs(self.STEPS) do labels[i] = L[s.label] end
    f = wizardWindow("HearthsquareSetupWizard", SETUP_W, SETUP_H, L["Set up Hearthsquare for your guild"], "crown", labels)
    local page = f.page
    local top = heading(page, "")
    f.heading = page.head
    f.body = wrapped(page, "GameFontHighlight")
    f.body:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -4)
    f.body:SetPoint("RIGHT", page, "RIGHT", 0, 0)
    -- the answer, with what it means under it
    local card = W.Card(page, nil)
    card:SetPoint("BOTTOMLEFT", 0, 0)
    card:SetPoint("BOTTOMRIGHT", 0, 0)
    card:SetHeight(132)
    f.choice = W.Dropdown(card.body, math.min(320, f.pageW - 24), { { value = "", label = "" } }, function(v) f.value = v; Wizard:RenderSetup() end)
    f.choice:SetPoint("TOPLEFT", 0, -18)
    W.Label(card.body, "", f.choice)
    f.detail = wrapped(card.body, "GameFontHighlightSmall")
    f.detail:SetPoint("TOPLEFT", f.choice, "BOTTOMLEFT", 2, -8)
    f.detail:SetPoint("BOTTOMRIGHT", card.body, "BOTTOMRIGHT", 0, 0)

    local function back() f.index = math.max(1, f.index - 1); Wizard:RenderSetup(true) end
    local function forward()
      f.answers[f.index] = f.value
      if f.index >= #Wizard.STEPS then Wizard:FinishSetup(false) else f.index = f.index + 1; Wizard:RenderSetup(true) end
    end
    f.back = W.Button(f.bar, L["Back"], widthFor(L["Back"], 100), back, "stone")
    f.back:SetPoint("LEFT", 0, 0)
    f.skip = W.Button(f.bar, L["Skip, keep defaults"], widthFor(L["Skip, keep defaults"], 160), function() Wizard:FinishSetup(true) end, "stone")
    f.skip:SetPoint("CENTER", 0, 0)
    f.next = W.Button(f.bar, L["Next"], math.max(widthFor(L["Next"], 120), widthFor(L["Finish"], 120)), forward, "crimson")
    f.next:SetPoint("RIGHT", 0, 0)
    padNav(f, back, forward)
    self.setup = f
  end
  f.index, f.answers = 1, {}
  -- a second run: the guild is set up already
  local g = HSQ.DB:Guild()
  f.rerun = g ~= nil and g.config.wizardDone and true or false
  self.tourAfterSetup = nil
  f:Show()
  self:RenderSetup(true)
end

Wizard.STEPS = {
  { label = "Town", title = "Choose your guild's town", text = "Your guild lives in a real town. Its buildings become Hearthsquare's sections. You can change this later in the Town Hall.",
    options = function()
      local out = {}
      for _, t in ipairs(HSQ.Towns.Allowed(HSQ.Town:Faction())) do out[#out + 1] = { value = t.key, label = t.name } end
      return out
    end,
    default = function() return HSQ.Town:Current().key end,
    current = function() return HSQ.Town:Current().key end,
    always = true, -- the first setup also marks the town as chosen
    apply = function(v) HSQ.Town:SetTown(v) end,
    detail = function(v) local t = HSQ.Towns.BY_KEY[v]; return t and ((t.kind == "capital" and L["Capital city"] or L["Town"]) .. " - " .. (t.mood or "")) or "" end },
  { label = "Loot rules", title = "Pick your loot rules", text = "How loot is shared in your raids. Every style is supported, and you can fine-tune or change it any time in the Loot Office.",
    options = function()
      local out = {}
      for _, k in ipairs(HSQ.Charter.BUNDLE_ORDER) do out[#out + 1] = { value = k, label = HSQ.Charter.BUNDLES[k].name } end
      return out
    end,
    default = function() return "sr_wm" end,
    -- the main raid's rules when they are one of the ready-made sets (nil: the guild's own)
    current = function()
      local team = HSQ.Teams:Get(HSQ.Teams:Default())
      local key = team and type(team.charter) == "string" and team.charter:match("^bundle:(.+)$")
      return key and HSQ.Charter.BUNDLES[key] and key or nil
    end,
    always = true,
    apply = function(v)
      local team = HSQ.Teams:Get(HSQ.Teams:Default())
      if not (team and HSQ.Charter.BUNDLES[v]) then return end
      local copy = Util.DeepCopy(team)
      copy.charter = "bundle:" .. v
      HSQ.Teams:Save(copy)
      local preset = HSQ.Charter.BUNDLES[v].preset
      if preset then
        local cfg = HSQ.Warmarks:Config(copy.id)
        cfg.preset = preset
        HSQ.Warmarks:SaveConfig(copy.id, cfg)
      end
    end,
    detail = function(v)
      local b = HSQ.Charter.BUNDLES[v]
      local last = b and b.rules[#b.rules]
      return last and HSQ.Charter.Describe(last) or ""
    end },
  { label = "Crowns", title = "Crowns for gold deposits", text = "Crowns are guild points members earn by helping the guild and spend in the guild store. Should depositing gold earn Crowns?",
    options = function() return { { value = "on", label = "Yes, 1 Crown per 10 gold" }, { value = "off", label = "No, only contracts, crafting and events" } } end,
    default = function() return "on" end,
    current = function() return HSQ.Crowns:Config().perGold > 0 and "on" or "off" end,
    -- both answers count: "Yes" after an earlier "No" switches deposits back on
    apply = function(v)
      local cfg = HSQ.Crowns:Config()
      cfg.perGold = v == "off" and 0 or HSQ.Crowns.DEFAULTS.perGold
      HSQ.Crowns:SaveConfig(cfg)
    end,
    detail = function() return L["Daily and weekly caps stop anyone from simply buying Crowns."] end },
  { label = "Officers", title = "Who are your officers?", text = "Officers can run loot, edit Warmarks, post news and run the store. You can fine-tune every right later (in Ranks & Rights).",
    options = function()
      local names = HSQ.Members:RankNames()
      local out = {}
      for r = 1, 3 do if names[r] then out[#out + 1] = { value = r, label = string.format(L["Ranks 1 to %d (up to %s)"], r, names[r]) } end end
      if #out == 0 then out[1] = { value = 1, label = L["The rank below Guild Master"] } end
      return out
    end,
    default = function() return 1 end,
    -- n when ranks 1 to n hold every right but "Change rights" and nobody
    -- below them holds any (nil: rights the Guild Master set one by one)
    current = function()
      local P = HSQ.Permissions
      local n = 0
      for r = 1, 9 do
        local all, any = true, false
        for _, right in ipairs(P.RIGHTS) do
          if right.id ~= "rights.edit" then
            if P:RankHas(r, right.id) then any = true else all = false end
          end
        end
        if all and r == n + 1 then n = r elseif any then return nil end
      end
      return n >= 1 and n <= 3 and n or nil
    end,
    apply = function(v)
      if type(v) ~= "number" then return end
      local cfg = {}
      for r = 1, v do
        cfg[r] = {}
        for _, right in ipairs(HSQ.Permissions.RIGHTS) do if right.id ~= "rights.edit" then cfg[r][right.id] = true end end
      end
      HSQ.Ledger:Add("rights", cfg)
    end,
    detail = function() return L["The Guild Master always has every right."] end },
}

-- On a second run a step whose present setup is none of its answers (loot
-- rules or rights the guild made its own) offers this one first.
local KEEP = "_keep"

-- The answers of one step, and the one it opens on. A first setup opens on
-- the step's default; a second run opens on what the guild has now, so going
-- through it without changing anything changes nothing.
local function setupChoices(f, s)
  local options = s.options()
  if not f.rerun then return options, s.default() end
  local now = s.current and s.current()
  local listed = false
  for _, o in ipairs(options) do if o.value == now then listed = true end end
  if now ~= nil and listed then return options, now end
  table.insert(options, 1, { value = KEEP, label = "Keep what the guild has now" })
  return options, KEEP
end

-- The steps whose answer changes something: { { step, value, label } }.
function Wizard:SetupChanges()
  local f, out = self.setup, {}
  for i, s in ipairs(self.STEPS) do
    local v = f.answers[i]
    if v ~= nil and v ~= KEEP then
      local now = s.current and s.current()
      if (not f.rerun and s.always) or v ~= now then
        local label = tostring(v)
        for _, o in ipairs(s.options()) do if o.value == v then label = L[o.label] end end
        out[#out + 1] = { step = s, value = v, label = label }
      end
    end
  end
  return out
end

function Wizard:RenderSetup(resetChoice)
  local f = self.setup
  local s = self.STEPS[f.index]
  f:SetStep(f.index, #self.STEPS)
  f.heading:SetText(L[s.title])
  f.body:SetText(L[s.text])
  f.choice.label:SetText(L[s.label])
  if resetChoice then
    local options, first = setupChoices(f, s)
    f.choice:SetOptions(options)
    f.value = f.answers[f.index]
    if f.value == nil then f.value = first end
    f.choice:SetValue(f.value)
  end
  f.detail:SetText(f.value == KEEP and L["This part of your guild's setup stays exactly as it is."] or s.detail(f.value))
  f.back:SetShown(f.index > 1)
  f.next:SetText(f.index >= #self.STEPS and L["Finish"] or L["Next"])
end

-- confirmed: the Guild Master said yes to the list of changes (second run only).
function Wizard:FinishSetup(skipped, confirmed)
  local f = self.setup
  if not skipped then
    local changes = self:SetupChanges()
    if f.rerun then
      -- the guild is set up already: nothing changes without the Guild Master
      -- seeing what, and an answer that is what the guild has now changes nothing
      if #changes == 0 then
        HSQ:Print(L["Nothing was changed: every answer is what your guild has now."])
      elseif not confirmed then
        local parts = {}
        for i, c in ipairs(changes) do parts[i] = L[c.step.label] .. ": " .. c.label end
        W.Confirm("HSQ_SETUP_AGAIN", string.format(L["This changes your guild's setup for everyone: %s. Go on?"], table.concat(parts, "; ")),
          function() Wizard:FinishSetup(false, true) end)
        return
      end
    end
    for _, c in ipairs(changes) do c.step.apply(c.value) end
    if not f.rerun or #changes > 0 then HSQ:Print(L["All set! Your guild's Hearthsquare is ready."]) end
  end
  HSQ.DB:Guild().config.wizardDone = true
  f:Hide()
  -- the walk, when it was asked for at the end of the welcome
  if self.tourAfterSetup then
    self.tourAfterSetup = nil
    self:StartTutorial(true)
  end
end

---------------------------------------------------------------------------
-- The walk: the introduction's first chapter (UI/Intro.lua). force = asked for
-- by hand: when that chapter was taken already, the list of chapters opens.
---------------------------------------------------------------------------
function Wizard:StartTutorial(force)
  local char, Intro = HSQ.DB.char, HSQ.Intro
  if not Intro then return end
  if char.tutorialDone and not force then return end
  if force and Intro:Taken(Intro.FIRST) then return Intro:ShowList() end
  return Intro:Start(Intro.FIRST)
end

---------------------------------------------------------------------------
-- First open and slash commands
---------------------------------------------------------------------------
-- One of the three is already on screen.
function Wizard:Busy()
  local function shown(f) return f ~= nil and f:IsShown() and true or false end
  return shown(self.welcome) or shown(self.setup) or (HSQ.Intro ~= nil and HSQ.Intro:Busy() and true or false)
end

-- The first time the window opens in a session: the welcome for a character that
-- has not finished it, else the guild setup for a Guild Master who has not done
-- that, else the walk through the first evening for anyone who has not seen it.
function Wizard:FirstOpen()
  if self:Busy() then return end
  if self:NeedsWelcome() then self:ShowWelcome()
  elseif self:NeedsSetup() then self:ShowSetup()
  else self:StartTutorial(false) end
end

function Wizard:OnEnable()
  HSQ:RegisterSlash("welcome", function() Wizard:ShowWelcome() end, L["see the welcome again and choose what you share"])
  HSQ:RegisterSlash("tutorial", function()
    if HSQ.Intro then HSQ.Intro:ShowList() end
  end, L["the introduction: short walks through Hearthsquare"])
  HSQ:RegisterSlash("setup", function()
    if HSQ.Permissions:Can("rights.edit") then Wizard:ShowSetup() else HSQ:Print(L["Only the Guild Master can run the setup."]) end
  end, L["Guild Master setup wizard"])
  local first = true
  hooksecurefunc(HSQ.MainWindow, "Show", function()
    if not first then return end
    first = false
    C_Timer.After(0.3, function() HSQ.SafeCall(Wizard.FirstOpen, Wizard) end)
  end)
end
