-- The social page: click anyone in Hearthsquare and their page opens.
-- Left: their character in a painted scene, with every piece of gear around it
-- (pictures, tooltips, shift-click to link). Right: stat tiles and tabs with
-- everything about them (profile, showcase and loot, guestbook).
-- Gear, race and spec come from their own addon (shared on request) or from
-- inspecting them when they're nearby; the 3D model shows whenever the game
-- can see them (you, your target, your group, anyone close by).
local _, HSQ = ...
local SocialPage = HSQ:NewModule("SocialPage")
local W, L, Theme, Util, Settings = HSQ.Widgets, HSQ.L, HSQ.Theme, HSQ.Util, HSQ.Settings
local Pages = HSQ.Pages

local SLOT = 40           -- gear slot size
local SLOT_GAP = 6
local PANE_W = 440        -- the character pane
local LEFT_SLOTS = { 1, 2, 3, 15, 5, 4, 19, 9 }
local RIGHT_SLOTS = { 10, 6, 7, 8, 11, 12, 13, 14 }
local BOTTOM_SLOTS = { 16, 17, 18 }
-- race files whose portrait has another name
local RACE_ICON = { Scourge = "undead", HighmountainTauren = "highmountain", LightforgedDraenei = "lightforged",
  ZandalariTroll = "zandalari", EarthenDwarf = "earthen" }

local function find(list, key)
  for _, x in ipairs(list) do if x.key == key then return x end end
  return list[1]
end


local function heading() return Theme:PageHex("heading") end

local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- a plain white disc
local MARK = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"  -- the game's small warning sign
local DOT = "  \194\183  "
local PROF_ROWS, PROF_H = 6, 20   -- profession lines on the Profile tab
local UP_ROWS, UP_H = 3, 36       -- "upgrades a guildmate can craft" on your own page

---------------------------------------------------------------------------
-- Where a member stands in the guild. The lists are worked out once and kept
-- until the data changes (see the events in Build), never per frame.
---------------------------------------------------------------------------
local boards = {}

-- Place among a set of numbers: 1 + how many are higher (ties share a place).
local function placeIn(values, name)
  local mine = values and values[name]
  if not mine then return nil end
  local ahead, count = 0, 0
  for _, v in pairs(values) do
    count = count + 1
    if v > mine then ahead = ahead + 1 end
  end
  return ahead + 1, count
end

-- name -> number for every guild member who may be ranked. Members who asked
-- to keep that category private are left out, so they are never placed and
-- nobody's place gives their number away.
local function board(key)
  if boards[key] then return boards[key] end
  local me, out = HSQ.Members.me, {}
  for _, m in ipairs(HSQ.Members:List()) do
    local name = m.name
    if key == "ilvl" then
      if name == me or not HSQ.Privacy:Asked(name, "gear") then
        local g = HSQ.Gear:Get(name)
        if type(g) == "table" and type(g.ilvl) == "number" then out[name] = g.ilvl end
      end
    elseif key == "points" then
      if type(m.points) == "number" and (name == me or not HSQ.Privacy:Asked(name, "stats")) then out[name] = m.points end
    end
  end
  boards[key] = out
  return out
end

local function placeText(place, count)
  return place and string.format(L["#%d of %d"], place, count) or nil
end

-- A stat tile with a third line (the place) and a tooltip. With no place to
-- show, the tile looks exactly like every other tile.
SocialPage.TITLES_SHOWN = 3 -- titles named on the Profile tab before "and N more"
local TILE_TEXT_X = 40-- where a tile's words start (these tiles are narrow: a smaller picture leaves more room)
local function tilePlace(t)
  t.icon:SetSize(24, 24)
  t.icon:ClearAllPoints()
  t.icon:SetPoint("LEFT", 8, 0)
  t.place = W.Text(t, "", "GameFontNormalSmall")
  t.place:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", TILE_TEXT_X, 5)
  t.place:SetPoint("RIGHT", t, "RIGHT", -8, 0)
  t.place:SetWordWrap(false)
  t:EnableMouse(true)
  t:SetScript("OnEnter", function(self)
    if not self.tipTitle then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(self.tipTitle, 1, 0.82, 0)
    if self.tipBody then GameTooltip:AddLine(self.tipBody, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  t:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- value, title, place line (or nil), tooltip sentence (or nil)
  function t:Fill(value, title, place, tip)
    self:Set(value)
    self.tipTitle, self.tipBody = title, tip
    self.value:ClearAllPoints(); self.label:ClearAllPoints()
    if place then -- three lines: value, label, place
      self.value:SetPoint("TOPLEFT", self, "TOPLEFT", TILE_TEXT_X, -4)
      self.label:SetPoint("TOPLEFT", self.value, "BOTTOMLEFT", 0, -1)
    else
      self.value:SetPoint("TOPLEFT", self, "TOPLEFT", TILE_TEXT_X, -10)
      self.label:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", TILE_TEXT_X, 10)
    end
    self.value:SetPoint("RIGHT", self, "RIGHT", -6, 0)
    self.label:SetPoint("RIGHT", self, "RIGHT", -6, 0)
    self.place:SetText(place or "")
    self.placeNow = place
    self:Fit()
  end
  -- the label and the place line shrink a little when the tile is too narrow for them
  function t:Fit()
    local w = self:GetWidth()
    if type(w) ~= "number" then return end
    W.FitText(self.label, w - TILE_TEXT_X - 6, 8)
    W.FitText(self.place, w - TILE_TEXT_X - 6, 8)
  end
  return t
end

-- The empty-slot picture the game uses for a slot.
-- (the game's own paper doll pictures, named here so a client that hands back
-- nothing for a slot still shows the right empty slot, never a question mark)
local EMPTY_ART = {
  [1] = "Head", [2] = "Neck", [3] = "Shoulder", [4] = "Shirt", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet",
  [9] = "Wrists", [10] = "Hands", [11] = "Finger", [12] = "Finger", [13] = "Trinket", [14] = "Trinket", [15] = "Rear",
  [16] = "MainHand", [17] = "SecondaryHand", [18] = "Ranged", [19] = "Tabard",
}
local function emptySlotTexture(slot)
  local art = EMPTY_ART[slot]
  if art then return "Interface\\PaperDoll\\UI-PaperDoll-Slot-" .. art end
  return "Interface\\PaperDoll\\UI-PaperDoll-Slot-Generic"
end
SocialPage.EmptySlotTexture = emptySlotTexture

-- The spec for the header's "(Spec)", or nil. With no spec some clients hand the
-- class name back in its place, which would read "Warrior (Warrior)".
function SocialPage.SpecLabel(spec, class, classLabel)
  if type(spec) ~= "string" or spec == "" then return nil end
  local low = spec:lower()
  if type(classLabel) == "string" and low == classLabel:lower() then return nil end
  if class ~= nil and low == tostring(class):lower() then return nil end
  return spec
end

-- A race portrait atlas name for race file + sex (2 male, 3 female), if the client has it.
local function raceAtlas(race, sex)
  if type(race) ~= "string" then return nil end
  local base = "raceicon128-" .. (RACE_ICON[race] or race:lower()) .. "-" .. (sex == 3 and "female" or "male")
  local CT = _G.C_Texture
  if not (CT and CT.GetAtlasInfo) then return base end
  for _, name in ipairs({ base, base .. "-c60" }) do
    local ok, info = pcall(CT.GetAtlasInfo, name)
    if ok and info then return name end
  end
end

-- A unit token for this player if the game can see them right now.
local UNITS = { "target", "mouseover", "focus" }
for i = 1, 4 do UNITS[#UNITS + 1] = "party" .. i end
for i = 1, 40 do UNITS[#UNITS + 1] = "raid" .. i end
local function unitFor(name)
  if name == HSQ.Members.me then return "player" end
  local m = HSQ.Members:Get(name)
  if m and m.guid and _G.UnitTokenFromGUID then
    local ok, unit = pcall(_G.UnitTokenFromGUID, m.guid)
    if ok and type(unit) == "string" and not Util.IsSecret(unit) then return unit end
  end
  -- only ever a player: a creature that carries the same name is passed over
  -- (it must never be loaded as the 3D character or asked for its gear)
  for _, u in ipairs(UNITS) do
    if UnitExists(u) then
      local n = Util.UnitName(u)
      if n and n == name and Util.IsPlayerUnit(u) then return u end
    end
  end
end
SocialPage.UnitFor = unitFor

---------------------------------------------------------------------------
-- Gear slot buttons
---------------------------------------------------------------------------
local function slotButton(parent, slot)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(SLOT, SLOT)
  b.slot = slot
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.bg:SetColorTexture(HSQ.Skin:Role("shade", 0.55))
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 2, -2); b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
  b.border = b:CreateTexture(nil, "OVERLAY")
  b.border:SetAllPoints()
  b.border:SetTexture("Interface\\Common\\WhiteIconFrame")
  b.ilvl = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  b.ilvl:SetPoint("BOTTOMRIGHT", -2, 2)
  -- the corner mark for "this could be enchanted and is not": a small warning
  -- sign on a dark disc, so it reads on any item picture
  b.markBack = b:CreateTexture(nil, "OVERLAY", nil, 1)
  b.markBack:SetSize(18, 18)
  b.markBack:SetPoint("CENTER", b, "TOPLEFT", 6, -6)
  b.markBack:SetTexture(DISC)
  b.markBack:SetVertexColor(HSQ.Skin:Role("shade", 0.85))
  b.mark = b:CreateTexture(nil, "OVERLAY", nil, 2)
  b.mark:SetSize(15, 15)
  b.mark:SetPoint("CENTER", b.markBack, "CENTER", 0, 0)
  b.mark:SetTexture(MARK)
  b.markBack:Hide(); b.mark:Hide()
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(); hl:SetColorTexture(1, 0.85, 0.4, 0.18) -- fixed color: warm light over a gear slot on the painting
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if self.link then
      GameTooltip:SetHyperlink(self.link)
      if self.noEnchant then GameTooltip:AddLine(L["No enchant on this item"], 1, 0.55, 0.2) end
      -- what the guild thinks of the enchant (Guild/Enchants.lua): nothing where it rated nothing
      local note = self.enchantNote
      if type(note) == "table" and type(note.text) == "string" then
        GameTooltip:AddLine(note.text, 1, 0.82, 0) -- fixed color: the game's own tooltip gold
        if type(note.advice) == "string" then GameTooltip:AddLine(note.advice, 1, 1, 1, true) end
      end
    else GameTooltip:SetText(L[HSQ.Gear.SLOT_NAMES[slot] or ""] or "", 1, 0.82, 0) GameTooltip:AddLine(L["Empty"], 0.7, 0.7, 0.7) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self)
    if not self.link then return end
    if IsModifiedClick and IsModifiedClick("CHATLINK") then Util.LinkInChat(self.link)
    elseif IsModifiedClick and IsModifiedClick("DRESSUP") and _G.DressUpItemLink then
      if HSQ.DressingRoom then HSQ.DressingRoom:Prepare(self.link) end
      pcall(_G.DressUpItemLink, self.link)
    end
  end)
  -- noEnchant: the item could be enchanted and is not (marked in the corner and in the tooltip)
  function b:SetItem(link, noEnchant, note)
    self.link = link
    self.noEnchant = link ~= nil and noEnchant == true
    self.enchantNote = link ~= nil and note or nil -- read when the slot is pointed at
    local d = link and HSQ.Items.Describe(link) or nil
    -- the page redraws often: a slot is only touched when what it shows changed
    local key = tostring(link) .. "|" .. tostring(self.noEnchant) .. "|" .. tostring(d and d.icon) .. "|" .. tostring(d and d.quality) .. "|" .. tostring(d and d.ilvl)
    if key == self.shownKey then return end
    self.shownKey = key
    self.markBack:SetShown(self.noEnchant)
    self.mark:SetShown(self.noEnchant)
    if link then
      self.icon:SetTexture(d.icon or emptySlotTexture(slot))
      self.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
      self.icon:SetDesaturated(false); self.icon:SetAlpha(1)
      local c = d.quality and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[d.quality]
      if c then self.border:SetVertexColor(c.r, c.g, c.b) else self.border:SetVertexColor(0.6, 0.6, 0.6) end -- fixed color: grey border of an empty gear slot (the game's poor quality grey)
      self.border:Show()
      self.ilvl:SetText(d.ilvl and d.ilvl > 1 and tostring(d.ilvl) or "")
    else
      self.icon:SetTexture(emptySlotTexture(slot))
      self.icon:SetTexCoord(0, 1, 0, 1)
      self.icon:SetAlpha(0.7)
      self.border:Hide()
      self.ilvl:SetText("")
    end
  end
  return b
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
function SocialPage:Build()
  local Skin = HSQ.Skin
  local skinned = Skin and Skin:Enabled()
  local f = CreateFrame("Frame", "HearthsquareSocialPage", UIParent, not skinned and "BackdropTemplate" or nil)
  f:SetSize(1000, 660)
  f:SetPoint("CENTER", 0, 10)
  HSQ.Widgets.Stack(f)
  f:SetClampedToScreen(true)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  table.insert(UISpecialFrames, "HearthsquareSocialPage")
  -- the editor belongs to the page: closing the page closes it too
  f:HookScript("OnHide", function() if SocialPage.editor then SocialPage.editor:Hide() end end)
  local content
  if skinned then
    f.parts = Skin:Window(f, { title = "", logo = "people", help = "charpage" })
    content = f.parts.content
  else
    W.DialogBackdrop(f)
    local close = HSQ.Skin:CloseButton(f)
    close:SetPoint("TOPRIGHT", -4, -4)
    f.titleText = W.Text(f, "", "GameFontNormalLarge")
    f.titleText:SetPoint("TOPLEFT", 20, -16)
    f.subText = W.Text(f, "", "GameFontHighlightSmall")
    f.subText:SetPoint("TOPLEFT", f.titleText, "BOTTOMLEFT", 0, -4)
    content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", 16, -56)
    content:SetPoint("BOTTOMRIGHT", -16, 14)
  end
  f.content = content

  -- action bar along the bottom
  local bar = CreateFrame("Frame", nil, content)
  bar:SetPoint("BOTTOMLEFT"); bar:SetPoint("BOTTOMRIGHT")
  bar:SetHeight(28)
  f.whisper = W.Button(bar, L["Whisper"], 100, function() Util.Whisper(f.owner) end)
  f.whisper:SetPoint("LEFT", 0, 0)
  f.invite = W.Button(bar, L["Invite"], 90, function() HSQ.Officer:Invite(f.owner, false) end)
  f.invite:SetPoint("LEFT", f.whisper, "RIGHT", 6, 0)
  f.note = W.Button(bar, L["Leave a note"], 120, function()
    HSQ.MemberCard.AskText("HSQ_PAGENOTE", string.format(L["A note for %s's guestbook:"], f.owner), "", function(text)
      if Pages:LeaveNote(f.owner, text) then HSQ:Print(L["Note sent."]) end
    end)
  end)
  f.note:SetPoint("LEFT", f.invite, "RIGHT", 6, 0)
  f.kudos = W.Button(bar, L["Kudos"], 90, function() Pages:GiveKudos(f.owner); HSQ:Print(L["Kudos sent!"]) end)
  f.kudos:SetPoint("LEFT", f.note, "RIGHT", 6, 0)
  if HSQ.Glossary then HSQ.Glossary.Attach(f.kudos, "kudos") end
  f.edit = W.Button(bar, L["Edit my page"], 130, function() SocialPage:Editor() end, "crimson")
  f.edit:SetPoint("RIGHT", 0, 0)
  f.refresh = W.Button(bar, L["Refresh"], 90, function() SocialPage:FetchAll(f.owner, true) end)
  if W.Hall() then f.invite:SetStyle("stone"); f.refresh:SetStyle("stone") end
  f.refresh:SetPoint("RIGHT", 0, 0)
  f.card = W.Button(bar, L["Loot and attendance"], 150, function() HSQ.MemberCard:ShowCard(f.owner, f) end, "quiet")
  W.AttachHelp(f.card, L["Loot and attendance"], L["Rank, notes and officer tools for this member."])
  -- the journey (World/Journey.lua): my own on my page, a guildmate's when they shared it
  f.journey = W.Button(bar, L["My journey"], 130, function()
    local J = HSQ.Journey
    if not (J and J.Show) then return end
    if f.owner == HSQ.Members.me then J:Show() else J:Show(f.owner) end
  end, "quiet")
  f.journey:SetPoint("LEFT", 0, 0)
  f.journey:Hide()

  -- the character pane: scene, model and gear
  local pane = CreateFrame("Frame", nil, content)
  pane:SetPoint("TOPLEFT")
  pane:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 8)
  pane:SetWidth(PANE_W)
  if skinned then Skin:Dialog(pane, { corner = 20, bare = true }) end
  f.pane = pane
  pane.scene = pane:CreateTexture(nil, "BACKGROUND", nil, 2)
  pane.scene:SetPoint("TOPLEFT", 8, -8); pane.scene:SetPoint("BOTTOMRIGHT", -8, 8)
  pane.shade = pane:CreateTexture(nil, "BACKGROUND", nil, 3)
  pane.shade:SetAllPoints(pane.scene)
  pane.shade:SetColorTexture(HSQ.Skin:Role("shade", 0.25))
  pane.floor = pane:CreateTexture(nil, "BACKGROUND", nil, 4)
  pane.floor:SetPoint("BOTTOMLEFT", pane.scene); pane.floor:SetPoint("BOTTOMRIGHT", pane.scene)
  pane.floor:SetHeight(120)
  pane.floor:SetColorTexture(1, 1, 1, 1)
  if pane.floor.SetGradient and _G.CreateColor then
    pcall(pane.floor.SetGradient, pane.floor, "VERTICAL", _G.CreateColor(HSQ.Skin:Role("shade", 0.75)), _G.CreateColor(0, 0, 0, 0))
  else pane.floor:SetColorTexture(HSQ.Skin:Role("shade")) end

  f.slots = {}
  for i, slot in ipairs(LEFT_SLOTS) do
    local b = slotButton(pane, slot)
    b:SetPoint("TOPLEFT", 16, -16 - (i - 1) * (SLOT + SLOT_GAP))
    f.slots[slot] = b
  end
  for i, slot in ipairs(RIGHT_SLOTS) do
    local b = slotButton(pane, slot)
    b:SetPoint("TOPRIGHT", -16, -16 - (i - 1) * (SLOT + SLOT_GAP))
    f.slots[slot] = b
  end
  for i, slot in ipairs(BOTTOM_SLOTS) do
    local b = slotButton(pane, slot)
    b:SetPoint("BOTTOM", pane, "BOTTOM", (i - 2) * (SLOT + SLOT_GAP * 2), 16)
    f.slots[slot] = b
  end

  -- 3D model (drag to turn, wheel to zoom) or the race portrait
  local model = CreateFrame("DressUpModel", nil, pane)
  model:SetPoint("TOPLEFT", 16 + SLOT + 8, -12)
  model:SetPoint("BOTTOMRIGHT", -(16 + SLOT + 8), 16 + SLOT + 10)
  model:EnableMouse(true); model:EnableMouseWheel(true)
  model.facing, model.zoom = 0, 1
  model:SetScript("OnMouseDown", function(self) self.dragX = GetCursorPosition() end)
  model:SetScript("OnMouseUp", function(self) self.dragX = nil end)
  model:SetScript("OnHide", function(self) self.dragX = nil end)
  model:SetScript("OnUpdate", function(self)
    if not self.dragX then return end
    -- the button was let go somewhere else (over a gear slot, outside the window):
    -- without this the character kept turning with every move of the mouse
    local down = _G.IsMouseButtonDown
    if type(down) == "function" and not down("LeftButton") then self.dragX = nil return end
    local x = GetCursorPosition()
    self.facing = self.facing + (x - self.dragX) * 0.012
    self.dragX = x
    pcall(self.SetFacing, self, self.facing)
  end)
  model:SetScript("OnMouseWheel", function(self, delta)
    self.zoom = math.max(0.45, math.min(1.6, self.zoom - delta * 0.1))
    if self.SetCamDistanceScale then pcall(self.SetCamDistanceScale, self, self.zoom) end
  end)
  f.model = model

  -- The stand-in for a guildmate the game cannot draw (far away): built from the
  -- race, body type and gear their addon shares (UI/StandIn.lua), in the game's
  -- own character sheet scene, whose camera turns with a drag and zooms with the
  -- wheel. Hidden until the body stands dressed.
  local okScene, scene = pcall(CreateFrame, "ModelScene", nil, pane, "ModelSceneMixinTemplate")
  if okScene and scene then
    scene:SetAllPoints(model)
    scene:EnableMouse(true); scene:EnableMouseWheel(true)
    scene:Hide()
    -- (while it stands in, it watches for the real character as the painting does)
    scene:HookScript("OnUpdate", function(_, elapsed) SocialPage:WatchModel(elapsed) end)
    f.standin = scene
  end

  local portrait = CreateFrame("Frame", nil, pane)
  portrait:SetSize(150, 150)
  portrait:SetPoint("CENTER", 0, 40)
  portrait.tex = portrait:CreateTexture(nil, "ARTWORK")
  portrait.tex:SetAllPoints()
  portrait.ring = portrait:CreateTexture(nil, "OVERLAY")
  portrait.ring:SetPoint("CENTER")
  portrait.ring:SetSize(190, 190)
  portrait.ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  portrait.ring:SetTexCoord(0, 0.6, 0, 0.6)
  if W.Hall() then W.Hall().Ring(portrait.ring, 176) end
  portrait.hint = W.Text(pane, "", "GameFontHighlightSmall", "CENTER")
  portrait.hint:SetPoint("TOP", portrait, "BOTTOM", 0, -18)
  portrait.hint:SetWidth(PANE_W - 2 * (16 + SLOT + 12))
  portrait.hint:SetTextColor(HSQ.Skin:Role("chromeMuted"))
  -- the hint sits on its own dark strip under the portrait, not loose on the painting
  portrait.strip = pane:CreateTexture(nil, "ARTWORK", nil, 2)
  portrait.strip:SetColorTexture(HSQ.Skin:Role("panel", 0.72))
  portrait.strip:SetPoint("TOPLEFT", portrait.hint, "TOPLEFT", -8, 5)
  portrait.strip:SetPoint("BOTTOMRIGHT", portrait.hint, "BOTTOMRIGHT", 8, -5)
  -- The painted look: the class figure inside an oval gold frame, over the page's
  -- town plate, and a parchment strip under it that carries the hint and the
  -- numbers. Plain look: the round icon and the dark strip above.
  local paintFrame, paintAspect = nil, nil
  if skinned and Skin.PortraitFrame then paintFrame, paintAspect = Skin:PortraitFrame() end
  portrait.painted = paintFrame ~= nil
  if portrait.painted then
    portrait.paintAspect = paintAspect
    portrait.figure = portrait:CreateTexture(nil, "ARTWORK")
    portrait.figure:SetPoint("CENTER", 0, 0)
    portrait.gold = portrait:CreateTexture(nil, "OVERLAY")
    portrait.gold:SetAllPoints()
    portrait.gold:SetTexture(paintFrame)
    portrait.parch = Skin:Tile(pane, "parchment", "ARTWORK", 2)
    portrait.parchTop = pane:CreateTexture(nil, "ARTWORK", nil, 3)
    portrait.parchTop:SetColorTexture(Skin.INK.gold[1], Skin.INK.gold[2], Skin.INK.gold[3], 0.9)
    portrait.parchTop:SetHeight(1)
    portrait.parchBottom = pane:CreateTexture(nil, "ARTWORK", nil, 3)
    portrait.parchBottom:SetColorTexture(Skin.INK.gold[1], Skin.INK.gold[2], Skin.INK.gold[3], 0.9)
    portrait.parchBottom:SetHeight(1)
    portrait.hint:ClearAllPoints()
    portrait.hint:SetPoint("BOTTOM", pane, "BOTTOM", 0, 106)
    portrait.hint:SetWidth(PANE_W - 2 * (16 + SLOT + 12) - 16)
    portrait.parch:ClearAllPoints()
    portrait.parch:SetPoint("TOPLEFT", portrait.hint, "TOPLEFT", -12, 8)
    portrait.parch:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -60, 52)
    portrait.parchTop:SetPoint("TOPLEFT", portrait.parch, "TOPLEFT"); portrait.parchTop:SetPoint("TOPRIGHT", portrait.parch, "TOPRIGHT")
    portrait.parchBottom:SetPoint("BOTTOMLEFT", portrait.parch, "BOTTOMLEFT"); portrait.parchBottom:SetPoint("BOTTOMRIGHT", portrait.parch, "BOTTOMRIGHT")
    portrait:ClearAllPoints()
    portrait:SetPoint("BOTTOM", portrait.parch, "TOP", 0, 8)
    portrait.ring:Hide(); portrait.tex:Hide()
    portrait.strip:Hide()
    pane:HookScript("OnSizeChanged", function() SocialPage:LayoutPortrait() end)
  end
  f.portrait = portrait
  -- (the painting is on screen only while the character is not: it watches for them)
  portrait:SetScript("OnUpdate", function(_, elapsed) SocialPage:WatchModel(elapsed) end)

  pane.ilvl = pane:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  pane.ilvl:SetPoint("BOTTOM", pane, "BOTTOM", 0, 16 + SLOT + 14)
  pane.ilvl:SetTextColor(HSQ.Skin:Role("bannerTitle"))
  pane.asOf = pane:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  pane.asOf:SetPoint("TOP", pane.ilvl, "BOTTOM", 0, -2)
  -- "Enchanted: 5 of 7", just above the item level (on its own layer so the
  -- 3D model never covers it)
  pane.over = CreateFrame("Frame", nil, pane)
  pane.over:SetAllPoints()
  local level = model:GetFrameLevel()
  if type(level) == "number" then pane.over:SetFrameLevel(level + 2) end
  -- The page frame its owner chose: a broad line and a fine one around the
  -- painting. (On the layer above the 3D character, at the painting's edge,
  -- so it neither covers nor disturbs the model.)
  pane.frameLines = {}
  for i, spec in ipairs({ { 0, 3 }, { 5, 1 } }) do
    local inset, thick = spec[1], spec[2]
    local set = {}
    for side = 1, 4 do
      local tex = pane.over:CreateTexture(nil, "ARTWORK")
      if side == 1 then      -- top
        tex:SetPoint("TOPLEFT", pane.scene, "TOPLEFT", inset, -inset); tex:SetPoint("TOPRIGHT", pane.scene, "TOPRIGHT", -inset, -inset)
        tex:SetHeight(thick)
      elseif side == 2 then  -- bottom
        tex:SetPoint("BOTTOMLEFT", pane.scene, "BOTTOMLEFT", inset, inset); tex:SetPoint("BOTTOMRIGHT", pane.scene, "BOTTOMRIGHT", -inset, inset)
        tex:SetHeight(thick)
      elseif side == 3 then  -- left
        tex:SetPoint("TOPLEFT", pane.scene, "TOPLEFT", inset, -inset); tex:SetPoint("BOTTOMLEFT", pane.scene, "BOTTOMLEFT", inset, inset)
        tex:SetWidth(thick)
      else                   -- right
        tex:SetPoint("TOPRIGHT", pane.scene, "TOPRIGHT", -inset, -inset); tex:SetPoint("BOTTOMRIGHT", pane.scene, "BOTTOMRIGHT", -inset, inset)
        tex:SetWidth(thick)
      end
      tex:Hide()
      set[side] = tex
    end
    pane.frameLines[i] = set
  end
  pane.enchants = pane.over:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  pane.enchants:SetPoint("BOTTOM", pane.ilvl, "TOP", 0, 3)
  pane.enchants:SetTextColor(HSQ.Skin:Role("chromeMuted"))

  -- the information side
  local info = CreateFrame("Frame", nil, content)
  info:SetPoint("TOPLEFT", pane, "TOPRIGHT", 12, 0)
  info:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", 0, 8)
  f.info = info
  f.tiles = {
    W.StatTile(info, HSQ.Skin and HSQ.Skin:IconPath("helmet") or "Interface\\Icons\\INV_Helmet_03", L["Item level"]),
    W.StatTile(info, HSQ.Skin and HSQ.Skin:IconPath("trophy") or "Interface\\Icons\\Achievement_General", L["Achievements"]),
    W.StatTile(info, HSQ.Skin and HSQ.Skin:IconPath("crown") or "Interface\\Icons\\INV_Misc_Coin_02", L["Warmarks"]),
    W.StatTile(info, HSQ.Skin and HSQ.Skin:IconPath("calendar") or "Interface\\Icons\\INV_Misc_PocketWatch_01", L["Attendance"]),
  }
  for _, t in ipairs(f.tiles) do tilePlace(t) end
  f.tabs = W.Tabs(info, {
    { key = "profile", label = "Profile" }, { key = "showcase", label = "Showcase and loot" }, { key = "guestbook", label = "Guestbook" },
    { key = "stats", label = "Statistics" }, { key = "talents", label = "Talents" },
  }, function(key) SocialPage:ShowTab(key) end)
  f.tabs:SetPoint("TOPLEFT", 0, -62)
  f.tabs:SetPoint("RIGHT", info, "RIGHT", 0, 0)

  -- Profile tab: about, details and the player's own text blocks
  -- (on your own page a second card sits under it: upgrades a guildmate can craft)
  f.profile = CreateFrame("Frame", nil, info)
  f.profile:SetPoint("TOPLEFT", f.tabs, "BOTTOMLEFT", 0, -8)
  f.profile:SetPoint("BOTTOMRIGHT", info, "BOTTOMRIGHT", 0, 0)
  -- the numbers the owner pinned (UI/StatsView.lua): a row of tiles above the card, when there are any
  f.pins = HSQ.StatsView.Tiles(f.profile)
  f.pins:SetPoint("TOPLEFT")
  f.pins:Hide()
  f.profileCard = W.Card(f.profile, nil)
  f.profileCard:SetPoint("TOPLEFT")
  f.profileCard:SetPoint("BOTTOMRIGHT")
  local scroll = W.Scroll(f.profileCard.body)
  scroll:SetPoint("TOPLEFT", 2, -2)
  scroll:SetPoint("BOTTOMRIGHT", -24, 2)
  f.profileScroll = scroll
  f.profileText = W.Text(scroll.child, "", "GameFontHighlight")
  f.profileText:SetPoint("TOPLEFT", 4, -4)
  f.profileText:SetPoint("RIGHT", scroll.child, "RIGHT", -6, 0)
  f.profileText:SetWordWrap(true)
  f.profileText:SetSpacing(3)
  if scroll.child.SetHyperlinksEnabled then
    scroll.child:SetHyperlinksEnabled(true)
    scroll.child:SetScript("OnHyperlinkClick", function(_, link) SocialPage:OnLink(link) end)
  end
  -- professions: a name and a skill bar each, between the details and the notes
  f.profBox = CreateFrame("Frame", nil, scroll.child)
  f.profBox:SetPoint("TOPLEFT", f.profileText, "BOTTOMLEFT", 0, -4)
  f.profBox:SetPoint("RIGHT", scroll.child, "RIGHT", -6, 0)
  f.profBox:SetHeight(1)
  f.profRows = {}
  for i = 1, PROF_ROWS do
    local r = CreateFrame("Frame", nil, f.profBox)
    r:SetHeight(PROF_H)
    r:SetPoint("TOPLEFT", 8, -(i - 1) * PROF_H)
    r:SetPoint("RIGHT", f.profBox, "RIGHT", 0, 0)
    r.name = W.Text(r, "", "GameFontHighlight")
    r.name:SetPoint("LEFT", 0, 0)
    r.name:SetWidth(150)
    r.name:SetWordWrap(false)
    r.meter = W.Meter(r, 170, 14)
    r.meter:SetPoint("LEFT", 158, 0)
    r:Hide()
    f.profRows[i] = r
  end
  f.profileMore = W.Text(scroll.child, "", "GameFontHighlight")
  f.profileMore:SetPoint("TOPLEFT", f.profBox, "BOTTOMLEFT", 0, -4)
  f.profileMore:SetPoint("RIGHT", scroll.child, "RIGHT", -6, 0)
  f.profileMore:SetWordWrap(true)
  f.profileMore:SetSpacing(3)

  f.upCard = W.Card(f.profile, L["Upgrades a guildmate can craft"])
  f.upCard:SetPoint("BOTTOMLEFT"); f.upCard:SetPoint("BOTTOMRIGHT")
  f.upCard:SetHeight(46 + UP_ROWS * UP_H)
  local function openUpgrades()
    HSQ.MainWindow:Open("artisans")
    local page = HSQ.MainWindow.pages and HSQ.MainWindow.pages.artisans
    local tabs = page and page.body and page.body.tabs
    if tabs and tabs.Select then tabs:Select("upgrades") end
  end
  f.upAll = W.Button(f.upCard, L["Upgrades for me"], 150, openUpgrades, "stone")
  f.upAll:SetPoint("TOPRIGHT", -12, -7)
  W.AttachHelp(f.upAll, L["Upgrades for me"], L["Opens Artisan's Row with every upgrade your guildmates can craft for you."])
  f.upList = W.RichList(f.upCard.body, UP_H)
  f.upList:SetAllPoints()
  f.upList.rightWidth = 110
  f.openUpgrades = openUpgrades
  f.upCard:Hide()

  -- Showcase & loot tab
  f.showcase = CreateFrame("Frame", nil, info)
  f.showcase:SetPoint("TOPLEFT", f.tabs, "BOTTOMLEFT", 0, -8)
  f.showcase:SetPoint("BOTTOMRIGHT", info, "BOTTOMRIGHT", 0, 0)
  f.showCard = W.Card(f.showcase, L["Showcase"])
  f.showCard:SetPoint("TOPLEFT"); f.showCard:SetPoint("RIGHT")
  f.showCard:SetHeight(200)
  f.showList = W.RichList(f.showCard.body, 38)
  f.showList:SetAllPoints()
  f.showList.emptyText = L["Nothing showcased yet."]
  f.lootCard = W.Card(f.showcase, L["Recent loot"])
  f.lootCard:SetPoint("TOPLEFT", f.showCard, "BOTTOMLEFT", 0, -10)
  f.lootCard:SetPoint("BOTTOMRIGHT")
  f.lootList = W.RichList(f.lootCard.body, 38)
  f.lootList:SetAllPoints()
  f.lootList.emptyText = L["No loot recorded yet."]

  -- Guestbook tab
  f.guest = W.Card(info, L["Guestbook and kudos"])
  f.guest:SetPoint("TOPLEFT", f.tabs, "BOTTOMLEFT", 0, -8)
  f.guest:SetPoint("BOTTOMRIGHT", info, "BOTTOMRIGHT", 0, 0)
  f.guestList = W.RichList(f.guest.body, 44)
  f.guestList:SetAllPoints()
  f.guestList.emptyText = L["No notes yet. Be the first."]

  -- Statistics tab: the character's numbers in groups (World/PlayerStats.lua, UI/StatsView.lua)
  f.stats = W.Card(info, nil)
  f.stats:SetPoint("TOPLEFT", f.tabs, "BOTTOMLEFT", 0, -8)
  f.stats:SetPoint("BOTTOMRIGHT", info, "BOTTOMRIGHT", 0, 0)
  f.statsList = HSQ.StatsView.List(f.stats.body, { hint = true, private = true, foot = true, journey = true })
  f.statsList:SetAllPoints()
  -- Talents tab: the build the character plays, tree by tree (Guild/Talents.lua, UI/TalentsView.lua)
  f.talents = W.Card(info, nil)
  f.talents:SetPoint("TOPLEFT", f.tabs, "BOTTOMLEFT", 0, -8)
  f.talents:SetPoint("BOTTOMRIGHT", info, "BOTTOMRIGHT", 0, 0)
  f.talentsView = HSQ.TalentsView.New(f.talents.body)
  f.talentsView:SetPoint("TOPLEFT", 6, -4)
  f.talentsView:SetPoint("BOTTOMRIGHT", -6, 4)
  HSQ.Help:Anchor("charpage.tiles", f.tiles[1], f.tiles[4])
  HSQ.Help:Anchor("charpage.tabs", f.tabs)
  HSQ.Help:Anchor("charpage.profile", f.profileCard)
  HSQ.Help:Anchor("charpage.note", f.note)
  HSQ.Help:Anchor("charpage.kudos", f.kudos)
  HSQ.Help:Anchor("charpage.edit", f.edit)

  f:SetScript("OnSizeChanged", function() SocialPage:Layout() end)
  f:Hide()
  self.frame = f
  HSQ:On("PAGE_UPDATED", function(name, why)
    if f:IsShown() and name == f.owner then
      if why == "denied" then f.denied = true end
      SocialPage:Render()
    end
  end)
  -- places and upgrades are kept until what they were worked out from changes
  HSQ:On("GEAR_UPDATED", function(name)
    boards.ilvl = nil
    if name == HSQ.Members.me then SocialPage.upgrades = nil end
    if f:IsShown() and name == f.owner then
      f.modelStale = true -- new gear: show the character wearing it
      SocialPage:Render()
    end
  end)
  HSQ:On("LEDGER_CHANGED", function() if f:IsShown() then SocialPage:Render() end end)
  HSQ:On("LEGENDS_UPDATED", function() if f:IsShown() then SocialPage:Render() end end) -- the Titles line
  -- my road moved on (the Statistics tab of my own page)
  HSQ:On("JOURNEY_CHANGED", function() if f:IsShown() and f.owner == HSQ.Members.me then SocialPage:Stats() end end)
  HSQ:On("ROSTER_UPDATED", function() boards.ilvl, boards.points = nil, nil end)
  -- (a privacy request arrives through the ledger; Privacy announces it before the line above runs)
  HSQ:On("PRIVACY_CHANGED", function() boards.ilvl, boards.points = nil, nil end)
  local function upgradesChanged()
    SocialPage.upgrades = nil
    if f:IsShown() and f.owner == HSQ.Members.me then SocialPage:Render() end
  end
  HSQ:On("PROFESSIONS_UPDATED", upgradesChanged)
  -- Item facts arrive from the game a moment after they're asked for. That
  -- happens for every tooltip, so the page only redraws for it at most once
  -- every few seconds.
  local lastNames = 0
  HSQ:On("ATLAS_NAMES", function()
    local now = GetTime()
    if type(now) == "number" and now - lastNames < 3 then return end
    lastNames = type(now) == "number" and now or 0
    upgradesChanged()
  end)
  f.tabs:Select("profile")
end

function SocialPage:Layout()
  local f = self.frame
  -- Profile tab: the upgrades card (your own page, when there are any) sits under the profile
  local n = f.upCount or 0
  f.upCard:SetShown(n > 0)
  f.profileCard:ClearAllPoints()
  -- the pinned numbers take a row above the card; with none the card starts at the top as before
  local pins = f.pins.count or 0
  local pinsH = pins > 0 and f.pins:Arrange(f.info:GetWidth()) or 0
  f.pins:SetShown(pinsH > 0)
  f.profileCard:SetPoint("TOPLEFT", f.profile, "TOPLEFT", 0, pinsH > 0 and -(pinsH + 8) or 0)
  if n > 0 then
    f.upCard:SetHeight(46 + n * UP_H)
    f.profileCard:SetPoint("BOTTOMRIGHT", f.upCard, "TOPRIGHT", 0, 10)
  else
    f.profileCard:SetPoint("BOTTOMRIGHT")
  end
  local w = f.info:GetWidth()
  if type(w) ~= "number" or w < 10 then return end
  -- five tabs: in a language with long words they shrink together instead of running out of the page
  if f.tabs.Fit then f.tabs:Fit(w) end
  local gap = 8
  local tw = math.floor((w - gap * 3) / 4)
  for i, t in ipairs(f.tiles) do
    t:ClearAllPoints()
    t:SetSize(tw, 52)
    t:SetPoint("TOPLEFT", f.info, "TOPLEFT", (i - 1) * (tw + gap), 0)
    if t.Fit then t:Fit() end
  end
  local h = f.showcase:GetHeight()
  if type(h) == "number" and h > 100 then f.showCard:SetHeight(math.floor((h - 10) * 0.45)) end
end

function SocialPage:ShowTab(key)
  local f = self.frame
  f.tab = key
  f.profile:SetShown(key == "profile")
  f.showcase:SetShown(key == "showcase")
  f.guest:SetShown(key == "guestbook")
  f.stats:SetShown(key == "stats")
  f.talents:SetShown(key == "talents")
  if key == "stats" and f.owner then self:Stats() end
  if key == "talents" and f.owner then self:Talents() end
end

-- The Talents tab: the build of the page's owner (mine read from the game, anybody
-- else's from the copy of their page).
function SocialPage:Talents()
  local f = self.frame
  local T = HSQ.Talents
  if not (f and f.owner and T and f.tab == "talents") then return end
  -- the class picks the painting behind the trees
  local mine = f.owner == HSQ.Members.me
  local gear, m = HSQ.Gear:Get(f.owner), HSQ.Members:Get(f.owner)
  local class = (gear and gear.class) or (m and m.class)
  if not class and mine and _G.UnitClass then class = select(2, _G.UnitClass("player")) end
  f.talentsView:Set(T:Of(f.owner), { name = f.owner, mine = mine, class = class })
end

-- A link in the Profile tab's text ("Talents: ..." opens the Talents tab).
SocialPage.TALENTS_LINK = "hsq:talents"
function SocialPage:OnLink(link)
  local f = self.frame
  if f and link == SocialPage.TALENTS_LINK and f.tabs and f.tabs.Select then f.tabs:Select("talents") end
end

-- The Statistics tab and the pinned numbers of the Profile tab.
-- laidOut: the caller lays the page out itself.
function SocialPage:Stats(laidOut)
  local f = self.frame
  local P = HSQ.PlayerStats
  if not (f and f.owner and P) then return end
  local view = P:View(f.owner)
  f.statsView = view
  local was = f.pins.count or 0
  f.pins:SetPins(view.pins, view.mine)
  if not laidOut and ((f.pins.count or 0) > 0 or was > 0) then self:Layout() end
  if f.tab == "stats" then f.statsList:SetView(view) end
end

---------------------------------------------------------------------------
-- Filling it in
---------------------------------------------------------------------------
local function setTitle(f, title, sub)
  if f.parts then
    f.parts.title:SetText(title)
    f.parts:SetSubtitle(sub)
  else
    f.titleText:SetText(title)
    f.subText:SetText(sub)
  end
end

-- The colours of a page frame: the broad line, then the fine one. Nil for the
-- slim frame everyone has (no lines).
SocialPage.FRAME_GOLD = { { 0.83, 0.69, 0.22 }, { 1, 0.92, 0.60 } } -- fixed color: the gold page frame a player picks
function SocialPage.FrameColors(frame)
  if frame == "gold" then return SocialPage.FRAME_GOLD[1], SocialPage.FRAME_GOLD[2] end
  if frame == "guild" then
    -- the guild's tabard: its cloth around the painting, its emblem's colour inside
    local tabard = Theme.tabard
    if type(tabard) == "table" and type(tabard.bg) == "table" and type(tabard.emblem) == "table" then return tabard.bg, tabard.emblem end
    return { 0.55, 0.09, 0.09 }, SocialPage.FRAME_GOLD[1] -- fixed color: no tabard, so the guild frame is crimson and gold
  end
  return nil
end

-- Size the framed portrait to the room above the parchment strip (painted look).
function SocialPage:LayoutPortrait()
  local f = self.frame
  local p = f and f.portrait
  if not p or not p.painted then return end
  local ph = f.pane:GetHeight()
  if type(ph) ~= "number" or ph < 100 then ph = 520 end
  -- the strip's top is about 150 px above the pane's bottom edge; keep 12 px above the frame
  local h = math.max(140, math.min(300, ph - 150 - 8 - 12))
  p:SetSize(h * (p.paintAspect or 0.78), h)
  local side = h * (p.paintAspect or 0.78) * 0.80
  p.figure:SetSize(side, side)
end

-- The painted pictures for a class token: the figure's path, then the frame's
-- path and width over height. Nil when the painted look is off.
function SocialPage.PortraitArt(class)
  local Skin = HSQ.Skin
  if not Skin or not Skin.PortraitFrame then return nil end
  local figure = Skin:ClassFigure(class)
  local frame, aspect = Skin:PortraitFrame()
  if not frame then return nil end
  return figure, frame, aspect
end

function SocialPage:RenderCharacter(page, gear)
  local f = self.frame
  local owner = f.owner
  local pane = f.pane
  -- the page frame (a redraw with the same frame touches nothing)
  local frameKind = Pages.Frame and Pages.Frame(owner) or nil
  local broad, fine = SocialPage.FrameColors(frameKind)
  local frameKey = broad and (frameKind .. table.concat(broad, ",") .. table.concat(fine, ",")) or "none"
  if pane.frameKey ~= frameKey then
    pane.frameKey, pane.frameKind = frameKey, broad and frameKind or nil
    for i, set in ipairs(pane.frameLines or {}) do
      local c = i == 1 and broad or fine
      for _, tex in ipairs(set) do
        if c then tex:SetColorTexture(c[1], c[2], c[3], 1); tex:Show() else tex:Hide() end
      end
    end
  end
  -- scene
  local path, l, r, t, b, natural = Pages.SceneFull(page.scene or Pages.DefaultBackdrop())
  local pw, ph = pane.scene:GetWidth(), pane.scene:GetHeight()
  if type(pw) ~= "number" or pw < 10 then pw = 424 end
  if type(ph) ~= "number" or ph < 10 then ph = 500 end
  local bg = not path and find(Pages.BACKGROUNDS, page.bg) or nil
  -- (set only when the painting or the pane's shape changed: redraws are frequent)
  local sceneKey = tostring(path or (bg and bg.path)) .. "|" .. math.floor(pw) .. "x" .. math.floor(ph)
  if pane.sceneKey ~= sceneKey then
    pane.sceneKey = sceneKey
    if path then
      HSQ.Skin:Paint(pane.scene, path)
      -- fill the pane without stretching: a wide plate loses its sides, an upright
      -- backdrop a little of its top (a town plate is 3:2, not 2:1: it used to be
      -- drawn twice as wide as it is)
      pane.scene:SetTexCoord(Pages.FitScene(l, r, t, b, natural, pw / math.max(1, ph)))
    else
      pane.scene:SetTexture(bg.path)
      pane.scene:SetTexCoord(0.25, 0.75, 0.05, 0.95)
    end
  end
  -- the look the page asks for: how bright the backdrop is, the colour of the
  -- light, and how the character stands when the page opens
  local look = Pages.LookValues(page.look)
  local lookKey = tostring(owner) .. "|" .. tostring(page.look)
  if pane.lookKey ~= lookKey then
    pane.lookKey = lookKey
    pane.look = look
    pane.shade:SetColorTexture(HSQ.Skin:Role("shade", look.shade))
    pane.scene:SetVertexColor(look.color[1], look.color[2], look.color[3])
    -- the character starts as the page says; the mouse may still turn and zoom it
    f.model.facing, f.model.zoom = look.facing, look.zoom
    if f.modelLoaded then SocialPage.Stand(f.model, look) end
  end
  -- gear
  -- (gear is nil for a member who keeps it private: no items, no marks, no count)
  local slots = gear and gear.slots or {}
  local ench = HSQ.Gear.EnchantSummary(gear)
  f.enchant = ench
  local notes = {}
  local Enchants = HSQ.Enchants
  if gear and Enchants and Enchants.NotesFor then
    local okNotes, got = pcall(Enchants.NotesFor, Enchants, owner)
    if okNotes and type(got) == "table" then notes = got end
  end
  for slot, btn in pairs(f.slots) do btn:SetItem(slots[slot], ench.missing[slot], notes[slot]) end
  pane.enchants:SetText(ench.total > 0 and string.format(L["Enchanted: %d of %d"], ench.done, ench.total) or "")
  pane.ilvl:SetText(gear and gear.ilvl and string.format(L["Item level %d"], gear.ilvl) or "")
  local asOf = ""
  if gear and gear.t and owner ~= HSQ.Members.me then
    asOf = string.format(L["as of %s"], date("%d %b %H:%M", gear.t))
    if gear.via then asOf = asOf .. "  \194\183  " .. string.format(L["shared by %s"], gear.via) end
  end
  -- a member who asked to keep their gear private: say so where it would be
  if owner ~= HSQ.Members.me and HSQ.Privacy:Asked(owner, "gear") then
    asOf = HSQ.Privacy:Notice(owner, "gear")
  end
  pane.asOf:SetText(asOf)
  -- model or portrait
  local drawn = self:LoadModel(look)
  if not drawn then
    local m = HSQ.Members:Get(owner)
    local cls = (gear and gear.class) or (m and m.class)
    local pt = f.portrait
    local figure
    if pt.painted then
      self:LayoutPortrait()
      figure = SocialPage.PortraitArt(cls)
      pt.figurePath = figure
      if figure then pt.figure:SetTexture(figure); pt.figure:SetTexCoord(0, 1, 0, 1)
      else HSQ.MemberCard.ClassIcon(pt.figure, cls) end
    end
    -- (the painted frame shows the class figure; the round icon below is for the plain look)
    if not pt.painted then
      local atlas = gear and raceAtlas(gear.race, gear.sex)
      if atlas and pt.tex.SetAtlas then
        pt.tex:SetAtlas(atlas)
      else
        HSQ.MemberCard.ClassIcon(pt.tex, cls)
      end
    end
    f.portrait.hint:SetText(L["Their 3D character shows here when they're nearby (target them or group up)."])
  end
end

-- The 3D character, or the painting in its place. True when the character is
-- on the page.
-- Loading the character resets its camera, and this page redraws often (item
-- names arriving while you hover an item, guild records coming in). So the
-- character is loaded once for a page and then left alone:
--   * loaded again only when the page is opened or their gear changed;
--   * kept on screen once loaded. The game's name for a nearby player comes
--     and goes ("the one under your mouse", "your target"): losing it must
--     not take a character that is already drawn off the page, and getting
--     another name for the same player must not load them again.
-- Only a player the game has in view can be drawn: a guildmate in my group who
-- is far away has a unit name but no figure. The game says so when asked to
-- load them, and then the painting stays (it used to be hidden, leaving an
-- empty space where the character should stand).
function SocialPage:LoadModel(look)
  local f = self.frame
  local owner = f.owner
  local pane = f.pane
  local unit = unitFor(owner)
  if unit and not Util.UnitInView(unit) then unit = nil end
  if f.modelOwner ~= owner then f.modelOwner, f.modelLoaded, f.modelStale = owner, false, true end
  -- a page opened again: what was drawn before may have gone with the closed
  -- window (the game can drop a hidden model), so it is kept only if it loads again
  if f.modelFresh then
    f.modelFresh = nil
    if not unit then f.modelLoaded = false end
  end
  if unit and (f.modelStale or not f.modelLoaded) then
    f.modelLoads = (f.modelLoads or 0) + 1
    -- the game draws into a model that is shown (its own inspect window shows it
    -- first), so a model hidden behind the painting is shown for the try
    local hidden = not f.model:IsShown()
    if hidden then f.model:Show() end
    local ok, drew = pcall(f.model.SetUnit, f.model, unit)
    if ok and drew ~= false then
      f.modelStale, f.modelLoaded = nil, true
      -- (the turn and the zoom the player chose with the mouse are kept)
      SocialPage.Stand(f.model, look)
    else
      -- nothing to draw: the painting stands in, and the next look tries again
      f.modelLoaded = false
      if hidden then f.model:Hide() end
    end
  end
  -- the real character first; a guildmate the game cannot draw gets the stand-in
  -- built from what their addon shares; the painting when neither can be had
  local real = f.modelLoaded == true
  local standing = false
  if real then self:DropStandIn() else standing = self:StandIn() end
  if f.modelReal ~= real then f.modelReal = real; f.model:SetShown(real) end
  local drawn = real or standing
  if f.modelDrawn ~= drawn then
    f.modelDrawn = drawn
    local pt = f.portrait
    pt:SetShown(not drawn); pt.hint:SetShown(not drawn); pt.strip:SetShown(not drawn and not pt.painted)
    if pt.painted then
      pt.parch:SetShown(not drawn); pt.parchTop:SetShown(not drawn); pt.parchBottom:SetShown(not drawn)
      -- ink on the parchment, light text on the painting or the model
      local ink = not drawn and HSQ.Skin.INK
      if ink then pt.hint:SetTextColor(ink.text[1], ink.text[2], ink.text[3]) else pt.hint:SetTextColor(HSQ.Skin:Role("chromeMuted")) end
      if ink then
        pane.enchants:SetTextColor(ink.text[1], ink.text[2], ink.text[3])
        pane.ilvl:SetTextColor(ink.heading[1], ink.heading[2], ink.heading[3])
        pane.asOf:SetTextColor(ink.muted[1], ink.muted[2], ink.muted[3])
      else
        pane.enchants:SetTextColor(HSQ.Skin:Role("chromeMuted"))
        pane.ilvl:SetTextColor(HSQ.Skin:Role("bannerTitle"))
        pane.asOf:SetTextColor(0.5, 0.5, 0.5) -- fixed color: the game's grey for the "as of" line on the painting
      end
    end
  end
  return drawn
end

local function mySex()
  local ok, sex = pcall(_G.UnitSex, "player")
  if ok and not Util.IsSecret(sex) then return sex end
end

-- The stand-in for a guildmate the game cannot draw (UI/StandIn.lua). True when
-- it stands on the page. While it is built (it loads unseen) and when it cannot
-- be built (no shared gear, gear kept private, the game would not dress the
-- body), the painting stays. Built again when the page is opened, for another
-- member, or when their shared gear changed.
function SocialPage:StandIn()
  local f = self.frame
  local scene, S = f.standin, HSQ.StandIn
  if not (scene and S) then return false end
  local owner = f.owner
  local plan = S.Plan(HSQ.Gear:Get(owner), mySex())
  local key = plan and (tostring(owner) .. "|" .. plan.key) or nil
  if key ~= f.standinKey then
    f.standinKey, f.standinState = key, nil
    S.Stop(scene)
    scene:Hide()
    if not plan then return false end
    f.standinState = "building"
    f.standinBuilds = (f.standinBuilds or 0) + 1
    scene:SetAlpha(0)
    scene:Show()
    local inside = true
    S.Build(scene, plan, function(ok)
      if f.standinKey ~= key then return end
      f.standinState = ok and "ready" or "failed"
      if ok then scene:SetAlpha(1) else scene:Hide() end
      -- (an answer that comes later puts the figure on the page by itself)
      if not inside then SocialPage:LoadModel(f.pane.look) end
    end)
    inside = false
  end
  return f.standinState == "ready"
end

-- The real character is on the page: the stand-in goes.
-- (Always hidden: opening a page forgets which stand-in was built, and the last
-- member's must not stay over this one's real character.)
function SocialPage:DropStandIn()
  local f = self.frame
  if not f.standin then return end
  if f.standinKey or f.standinState then
    if HSQ.StandIn then HSQ.StandIn.Stop(f.standin) end
    f.standinKey, f.standinState = nil, nil
  end
  f.standin:Hide()
end

-- While the painting or the stand-in is on the page, look once a second whether
-- the game can draw the real character now: I targeted them, they came close,
-- they joined my group nearby. (Nothing else redraws the page at that moment.)
function SocialPage:WatchModel(elapsed)
  local f = self.frame
  if not (f and f.owner and f:IsShown()) or f.modelLoaded then return end
  self.modelWait = (self.modelWait or 0) + (tonumber(elapsed) or 0)
  if self.modelWait < 1 then return end
  self.modelWait = 0
  self:LoadModel(f.pane.look)
end

function SocialPage:Render()
  local f = self.frame
  local owner = f.owner
  local isMe = owner == HSQ.Members.me
  local page = Pages:Cached(owner)
  local basic = false
  if not page or (not Settings:Get("downloadPages") and not isMe) then page = Pages:Basic(owner); basic = true end
  -- while I design my page it shows the design: a redraw from elsewhere (and
  -- they are frequent) must not put the saved page back under the editor
  if isMe and self.editing and self.draft then page, basic = self.draft, false end
  local m = HSQ.Members:Get(owner)
  local gear = HSQ.Gear:Get(owner)
  local main = HSQ.Alts:MainOf(owner)

  -- title: name, then level, race, class, spec and rank
  local class = (gear and gear.class) or (m and m.class)
  local classLabel = class and HSQ.Census.CLASS_LABEL[class] and L[HSQ.Census.CLASS_LABEL[class]] or ""
  local raceName
  if gear and gear.raceId and _G.C_CreatureInfo and _G.C_CreatureInfo.GetRaceInfo then
    local ok, ri = pcall(_G.C_CreatureInfo.GetRaceInfo, gear.raceId)
    raceName = ok and ri and ri.raceName or nil
  end
  local level = (m and m.level) or (gear and gear.level)
  local sub = {}
  local who = Util.Trim(string.format("%s %s %s", level and (L["Level"] .. " " .. level) or "", raceName or "", classLabel))
  -- no spec: some clients hand back the class name in its place, which would read "Warrior (Warrior)"
  local spec = SocialPage.SpecLabel(gear and gear.spec, class, classLabel)
  if spec then who = who .. " (" .. spec .. ")" end
  if who ~= "" then sub[#sub + 1] = who end
  if m and m.rankName then sub[#sub + 1] = m.rankName end
  if page.pronouns then sub[#sub + 1] = page.pronouns end
  -- a mark before the name and a line under it, when the guild's records say they are this member's
  local flair = Pages.Flair and Pages.Flair(owner) or {}
  if flair.line then table.insert(sub, 1, flair.line) end
  local mark = flair.mark and ("|T" .. flair.mark .. ":18:18:0:0:64:64:5:59:5:59|t ") or ""
  setTitle(f, mark .. HSQ.MemberCard.ClassColor(class) .. owner .. "|r", table.concat(sub, "  \194\183  "))

  -- the title icon is the member's class icon (the people icon when the class is unknown)
  local logo = f.parts and f.parts.logo and f.parts.logo.icon
  if logo then
    if class and _G.CLASS_ICON_TCOORDS and _G.CLASS_ICON_TCOORDS[class] then
      HSQ.MemberCard.ClassIcon(logo, class)
    else
      logo:SetTexture(HSQ.Skin:IconPath("people")); logo:SetTexCoord(0, 1, 0, 1)
    end
  end

  self:RenderCharacter(page, gear)

  -- tiles: the number, and under it the member's place for that number when
  -- this computer can work it out. A category the member keeps private shows
  -- no number and no place.
  local Privacy = HSQ.Privacy
  local gearPrivate = not isMe and Privacy:Asked(owner, "gear")
  local statsPrivate = not isMe and Privacy:Asked(owner, "stats")
  local place, count = nil, nil
  if gear and gear.ilvl and not gearPrivate then place, count = placeIn(board("ilvl"), owner) end
  f.tiles[1]:Fill(gear and gear.ilvl or "-", L["Item level"], placeText(place, count),
    (gearPrivate and Privacy:Notice(owner, "gear"))
    or (place and string.format(L["Place %d of %d among the guild members whose gear is known here."], place, count)) or nil)
  place, count = nil, nil
  if not statsPrivate then place, count = placeIn(board("points"), owner) end
  f.tiles[2]:Fill(statsPrivate and "-" or (gear and gear.ach) or (m and m.points) or "-", L["Achievement points"], placeText(place, count),
    (statsPrivate and Privacy:Notice(owner, "stats"))
    or (place and string.format(L["Place %d of %d in the guild."], place, count)) or nil)
  local team = HSQ.Teams and HSQ.Teams:ForPlayer(main)[1]
  if not team and isMe and HSQ.Teams then
    local okT, t = pcall(HSQ.Teams.Default, HSQ.Teams)
    team = okT and t or nil
  end
  local marks, att = "-", "-"
  local markPlace, markCount, attPlace, attCount
  local teamName
  if team and type(team) == "string" and HSQ.DB:GuildKey() then
    local okN, t = pcall(HSQ.Teams.Get, HSQ.Teams, team)
    teamName = okN and type(t) == "table" and t.name or nil
    local okS, st = pcall(function() return HSQ.Warmarks:Standings(team)[main] end)
    if okS and st then
      marks = st.bal or 0
      local okP, p, n = pcall(HSQ.Warmarks.Place, HSQ.Warmarks, team, main)
      if okP and p then markPlace, markCount = p, n end
    end
    local okA, all = pcall(HSQ.Raids.Attendance, HSQ.Raids, team, 10)
    local a = okA and type(all) == "table" and all[main] or nil
    if a then
      att = math.floor(a.pct * 100 + 0.5) .. "%"
      local pcts = {}
      for n, x in pairs(all) do pcts[n] = x.pct end
      attPlace, attCount = placeIn(pcts, main)
    end
  end
  local function inTeam(p, n)
    if not p then return nil end
    return teamName and string.format(L["Place %d of %d in %s."], p, n, teamName) or string.format(L["%d of %d"], p, n)
  end
  f.tiles[3]:Fill(marks, L["Warmarks"], placeText(markPlace, markCount), inTeam(markPlace, markCount))
  f.tiles[4]:Fill(att, L["Attendance"], placeText(attPlace, attCount), inTeam(attPlace, attCount))

  -- profile text
  local gold = heading()
  local lines = {}
  local function add(label, value) if value and value ~= "" then lines[#lines + 1] = gold .. L[label] .. ":|r  " .. tostring(value) end end
  if basic then
    lines[#lines + 1] = HSQ.Theme:PageHex("muted") .. (f.denied and L["This page is private."]
      or (not Settings:Get("downloadPages") and L["Basic page (downloading pages is off in your settings)."])
      or (m and not m.online and L["They're offline: asking guildmates with Hearthsquare for the copy they keep..."])
      or L["Fetching their page... (they need Hearthsquare and must be online)"]) .. "|r"
    lines[#lines + 1] = ""
  end
  lines[#lines + 1] = gold .. L["About me"] .. "|r"
  lines[#lines + 1] = (page.bio and page.bio ~= "") and page.bio or (HSQ.Theme:PageHex("muted") .. L["Nothing here yet."] .. "|r")
  if not basic then
    local via = not isMe and Pages:CachedVia(owner)
    local extra = via and ("  \194\183  " .. string.format(L["copy shared by %s"], via)) or ""
    lines[#lines + 1] = HSQ.Theme:PageHex("muted") .. string.format(L["%d kudos"], page.kudos or 0) .. extra .. "|r"
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = gold .. L["Details"] .. "|r"
  if m and not isMe and Privacy:Asked(owner, "activity") then
    -- where they are and when they were last seen: private on request
    lines[#lines + 1] = HSQ.Theme:PageHex("muted") .. Privacy:Notice(owner, "activity") .. "|r"
  elseif m then
    local seen
    if m.online then seen = "|cff40ff40" .. L["Online"] .. "|r" .. (m.zone and (" - " .. m.zone) or "")
    elseif m.lastSeen then
      local days = math.floor((Util.Now() - m.lastSeen) / 86400)
      seen = days <= 0 and L["Offline, seen today"] or HSQ.Util.Plural(days, L["Offline, seen yesterday"], L["Offline, seen %d days ago"])
    end
    add("Status", seen)
    local tier, days = HSQ.History:Presence(owner)
    add("Presence", string.format(L["%s (%d of the last 30 days)"], L[tier.label], days))
  end
  local since = HSQ.History:MemberSince(owner)
  if since then add("Member since", date("%d %b %Y", since)) end
  if main ~= owner then add("Main", main) end
  local alts = HSQ.Alts:AltsOf(main)
  if #alts > 0 then add("Alts", table.concat(alts, ", ")) end
  local role = HSQ.Census:RoleOf(owner)
  local prof = HSQ.Census:Profile(owner)
  add("Role", L[HSQ.Events.ROLE_LABEL[role] or role] .. (prof and prof.spec and (" (" .. prof.spec .. ")") or ""))
  -- the build they play, in one line that opens the Talents tab (nothing while there is none to show)
  local build = HSQ.Talents and HSQ.Talents.Line(HSQ.Talents:Of(owner))
  f.talentsLine = build
  if build then add("Talents", "|H" .. SocialPage.TALENTS_LINK .. "|h" .. build .. "|h") end
  -- thanks for what they supplied to the guild (none shown for a giver who is not named)
  local thanked = HSQ.Flowers and HSQ.Flowers.ThankedText and HSQ.Flowers:ThankedText(owner)
  f.thanked = thanked
  if thanked then lines[#lines + 1] = gold .. L["Flowers"] .. ":|r  " .. thanked end
  -- titles from the Hall of Legends (none for a member who keeps their statistics private)
  if HSQ.Legends and not statsPrivate then
    local held = {}
    for _, t in ipairs(HSQ.Legends:TitlesOf(owner, "all")) do held[#held + 1] = L[t.def.title] end
    -- the first few by name; the whole list lives in the Hall of Legends
    local shown = table.concat(held, ", ", 1, math.min(#held, SocialPage.TITLES_SHOWN))
    if #held > SocialPage.TITLES_SHOWN then shown = string.format(L["%s and %d more"], shown, #held - SocialPage.TITLES_SHOWN) end
    if #held > 0 then lines[#lines + 1] = gold .. L["Titles"] .. ":|r  " .. shown end
  end
  -- professions: a skill bar each (the heading closes the first block of text,
  -- the bars follow, then the rest of the text)
  local profs = 0
  if not isMe and Privacy:Asked(owner, "professions") then
    lines[#lines + 1] = HSQ.Theme:PageHex("muted") .. Privacy:Notice(owner, "professions") .. "|r"
  elseif gear and type(gear.profs) == "table" and #gear.profs > 0 then
    lines[#lines + 1] = gold .. L["Professions"] .. ":|r"
    for _, p in ipairs(gear.profs) do
      local row = f.profRows[profs + 1]
      if not row then break end
      profs = profs + 1
      local rank, max = tonumber(p.r), tonumber(p.m)
      if rank and max and max > 0 then
        row.name:SetText(p.n)
        row.meter:Set(rank / max, rank .. " / " .. max, rank >= max)
        row.meter:Show()
      else -- an older copy without the maximum: the number alone
        row.name:SetText(p.n .. (rank and (" " .. rank) or ""))
        row.meter:Hide()
      end
      row:Show()
    end
  end
  for i = profs + 1, #f.profRows do f.profRows[i]:Hide() end
  f.profCount = profs
  f.profBox:SetHeight(math.max(1, profs * PROF_H))
  local more = {}
  local function addMore(label, value) more[#more + 1] = gold .. L[label] .. ":|r  " .. tostring(value) end
  if m and m.note and m.note ~= "" then addMore("Note", m.note) end
  if m and m.officerNote and m.officerNote ~= "" and HSQ.Officer:CanEditOfficerNote() then addMore("Officer note", m.officerNote) end
  for _, b in ipairs(page.blocks or {}) do
    if b.type == "text" and b.text and b.text ~= "" then
      more[#more + 1] = ""
      more[#more + 1] = gold .. (b.title or L["Text"]) .. "|r"
      more[#more + 1] = b.text
    end
  end
  f.profileText:SetText(table.concat(lines, "\n"))
  f.profileMore:SetText(table.concat(more, "\n"))
  local textH = f.profileText:GetStringHeight()
  local moreH = #more > 0 and f.profileMore:GetStringHeight() or 0
  if type(textH) ~= "number" then textH = 0 end
  if type(moreH) ~= "number" then moreH = 0 end
  f.profileScroll.child:SetHeight(textH + (profs > 0 and profs * PROF_H + 8 or 4) + moreH + 16)

  -- upgrades a guildmate can craft: your own page only, and only when there are some
  local ups = {}
  if isMe and HSQ.Professions then
    if not self.upgrades then
      local okU, list = pcall(HSQ.Professions.UpgradesForMe, HSQ.Professions)
      self.upgrades = okU and type(list) == "table" and list or {}
    end
    for _, u in ipairs(self.upgrades) do
      if #ups >= UP_ROWS then break end
      -- never a crafter who keeps their professions private
      if HSQ.Professions:Listed(u.crafter) then
        local d = HSQ.Items.Describe(u.item or u.link)
        local c = d.quality and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[d.quality]
        local slot = u.slot and HSQ.Gear.SLOT_NAMES[u.slot]
        ups[#ups + 1] = {
          icon = d.icon, title = d.name or HSQ.Items.Label(u.item or u.link), color = c and { c.r, c.g, c.b },
          line = (slot and (L[slot] .. DOT) or "") .. L["Crafter"] .. ": " .. u.crafter,
          right = HSQ.Util.Plural(u.ilvl - u.worn, L["+1 item level"], L["+%d item levels"]),
          link = u.item and ("item:" .. u.item) or (type(u.link) == "string" and u.link:find("|H", 1, true) and u.link or nil),
          onClick = f.openUpgrades,
        }
      end
    end
  end
  f.upCount = #ups
  f.upList:SetData(ups)

  -- showcase and loot
  local rows = {}
  for _, b in ipairs(page.blocks or {}) do
    if b.type == "showcase" then
      for _, link in ipairs(b.items or {}) do
        local d = HSQ.Items.Describe(link)
        local c = d.quality and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[d.quality]
        rows[#rows + 1] = { icon = d.icon, title = d.name or HSQ.Items.Label(link), color = c and { c.r, c.g, c.b }, link = link,
          line = HSQ.Atlas and HSQ.Atlas:DropText(link, true) or "", right = d.ilvl and tostring(d.ilvl) or "",
          onClick = function() if IsModifiedClick and IsModifiedClick("CHATLINK") then Util.LinkInChat(link) end end }
      end
    end
  end
  f.showList:SetData(rows)
  rows = {}
  for _, x in ipairs(HSQ.Session:History()) do
    if x.to == owner and #rows < 30 and x.link then
      local d = HSQ.Items.Describe(x.link)
      local c = d.quality and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[d.quality]
      rows[#rows + 1] = { icon = d.icon, title = d.name or HSQ.Items.Label(x.link), color = c and { c.r, c.g, c.b }, link = x.link,
        line = HSQ.Atlas and HSQ.Atlas:DropText(x.link, true) or "", right = date("%d %b", x.t) }
    end
  end
  f.lootList:SetData(rows)

  -- guestbook
  rows = {}
  for i, n in ipairs(page.guestbook or {}) do
    rows[#rows + 1] = {
      icon = HSQ.Skin and HSQ.Skin:IconPath("quill") or "Interface\\Icons\\INV_Feather_05",
      title = n.from, line = n.text, right = n.t and date("%d %b", n.t) or "",
      onClick = isMe and function()
        W.Confirm("HSQ_DELNOTE", string.format(L["Remove the note from %s?"], n.from), function() Pages:DeleteNote(i) end)
      end or nil,
    }
  end
  f.guestList:SetData(rows)

  -- buttons
  f.note:SetShown(not isMe and not basic)
  f.kudos:SetShown(not isMe and not basic)
  f.whisper:SetShown(not isMe)
  f.invite:SetShown(not isMe)
  f.edit:SetShown(isMe)
  f.refresh:SetShown(not isMe)
  f.card:ClearAllPoints()
  f.card:SetPoint("RIGHT", isMe and f.edit or f.refresh, "LEFT", -6, 0)
  f.card:SetShown(m ~= nil)
  local J = HSQ.Journey
  local hasJourney = J ~= nil and (isMe or (J.HasShared ~= nil and J:HasShared(owner)))
  f.journey:SetText(isMe and L["My journey"] or L["Their journey"])
  f.journey:ClearAllPoints()
  if isMe then f.journey:SetPoint("LEFT", 0, 0) else f.journey:SetPoint("LEFT", f.kudos, "RIGHT", 6, 0) end
  f.journey:SetShown(hasJourney and true or false)
  self:Stats(true)
  self:Talents()
  self:Layout()
end

-- Ask for their page and gear (or inspect them if they're close).
-- (Offline: ask guildmates for the copy they keep, instead of whispering.)
function SocialPage:FetchAll(name, force)
  if name == HSQ.Members.me then return end
  local m = HSQ.Members:Get(name)
  if m and not m.online then
    if force and HSQ.Profiles.asked then HSQ.Profiles.asked[name] = nil end
    if force or not HSQ.Gear:Get(name) or not Pages:CachedTime(name) then HSQ.Profiles:Ask(name) end
    return
  end
  Pages:Fetch(name)
  local unit = unitFor(name)
  if unit and HSQ.Gear:Inspect(unit) then return end
  if force or not HSQ.Gear:Get(name) then HSQ.Gear:Request(name) end
end

function SocialPage:Show(name)
  -- a guildmate under their full name, whichever way the name was written or typed
  name = name and (HSQ.Members:FullNameOf(name) or Util.FullName(name))
  if not name then return end
  if not self.frame then self:Build() end
  local f = self.frame
  f.owner, f.denied = name, false
  -- places and upgrades are worked out afresh each time a page is opened
  boards.ilvl, boards.points = nil, nil
  self.upgrades = nil
  f.model.facing, f.model.zoom = 0, 1
  f.pane.lookKey = nil -- and stands as its page says
  f.modelStale = true -- a page being opened always loads its character afresh
  f.modelFresh = true
  f.standinKey = nil  -- (and builds a stand-in afresh)
  f:Show()
  self:Render()
  -- the profile text always opens at its top, never where the last page was left
  f.profileScroll:SetVerticalScroll(0)
  self:FetchAll(name)
end

-- Put the character the way it should stand: its turn, its distance, and the
-- colour of the light on it. The light is only touched when a page asks for a
-- colour, or to take a colour off again; otherwise the game's own light stays.
function SocialPage.Stand(model, look)
  pcall(model.SetFacing, model, model.facing or 0)
  if model.SetCamDistanceScale then pcall(model.SetCamDistanceScale, model, model.zoom or 1) end
  local tinted = look and look.tinted
  if not (tinted or model.lit) then return end
  local Color, Vector = _G.CreateColor, _G.CreateVector3D
  if not (model.SetLight and Color and Vector) then return end
  local c = tinted and look.color or { 1, 1, 1 }
  local ok = pcall(model.SetLight, model, true, {
    omnidirectional = false, point = Vector(-1, 0, 0),
    ambientIntensity = 0.7, ambientColor = Color(0.7 * c[1], 0.7 * c[2], 0.7 * c[3]),
    diffuseIntensity = 0.6, diffuseColor = Color(c[1], c[2], c[3]),
  })
  if ok then model.lit = tinted and true or nil end
end

---------------------------------------------------------------------------
-- Editor
---------------------------------------------------------------------------
function SocialPage:Editor()
  if not self.editor then self:BuildEditor() end
  self.draft = Util.DeepCopy(Pages:Mine())
  self.draft.scene = self.draft.scene or Pages.DefaultBackdrop()
  self.editing = true
  self.editor:Show()
  self:RenderEditor()
end

local NO_FLAIR = "none" -- the "None" choice of the mark and line menus

function SocialPage:BuildEditor()
  local e = CreateFrame("Frame", "HearthsquarePageEditor", UIParent, "BackdropTemplate")
  e:SetSize(440, 740)
  e:SetPoint("LEFT", self.frame, "RIGHT", 8, 0)
  HSQ.Widgets.Stack(e, "card")
  e:SetClampedToScreen(true)
  e:SetMovable(true); e:EnableMouse(true); e:RegisterForDrag("LeftButton")
  e:SetScript("OnDragStart", e.StartMoving)
  e:SetScript("OnDragStop", e.StopMovingOrSizing)
  -- closed any way (its buttons, the cross, Escape): the page shows what is saved again
  e:SetScript("OnHide", function()
    if not self.editing then return end
    self.editing = nil
    if self.frame and self.frame:IsShown() then self:Render() end
  end)
  HSQ.Widgets.DialogBackdrop(e)
  table.insert(UISpecialFrames, "HearthsquarePageEditor")
  local close = HSQ.Skin:CloseButton(e)
  close:SetPoint("TOPRIGHT", -4, -4)
  local head = W.Header(e, L["Design your page"])
  head:SetPoint("TOPLEFT", 18, -16)
  e.meter = W.Text(e, "", "GameFontHighlightSmall")
  e.meter:SetPoint("TOPRIGHT", -40, -20)

  local y = -48
  local function row(label, widget)
    local t = W.Text(e, L[label], "GameFontNormalSmall")
    t:SetPoint("TOPLEFT", 18, y)
    widget:SetPoint("TOPLEFT", 150, y + 4)
    y = y - 30
    return widget
  end
  local d = function() return self.draft end
  -- the backdrops made for this page first, then the towns and the dungeons
  local scenes = {}
  for _, s in ipairs(Pages.Backdrops()) do scenes[#scenes + 1] = { value = s.key, label = s.label } end
  for _, s in ipairs(Pages.Scenes()) do scenes[#scenes + 1] = { value = s.key, label = s.label } end
  e.scene = row("Scene", W.Dropdown(e, 240, scenes, function(v) d().scene = v; self:Preview() end))
  -- how the backdrop is lit and how the character stands: two boxes to a row
  local function lookBox(place, options, title, help)
    local box = W.Dropdown(e, 118, options, function(v)
      d().look = Pages.WithLook(d().look, place, v)
      self:Preview()
    end)
    W.AttachHelp(box, title, help)
    return box
  end
  e.bright = row("Backdrop light", lookBox(1, Pages.BRIGHTNESS, L["Brightness"], L["How bright the picture behind your character is. Dim makes the gear around it easier to read."]))
  e.light = lookBox(2, Pages.LIGHTS, L["Color of the light"], L["A color over the picture and on your character: warm like a fire, cold like a clear day, or moonlight."])
  e.light:SetPoint("LEFT", e.bright, "RIGHT", 4, 0)
  e.size = row("Your character", lookBox(3, Pages.SIZES, L["Size"], L["How large your character stands when somebody opens your page. They can still zoom with the mouse wheel."]))
  e.turn = lookBox(4, Pages.TURNS, L["Turn"], L["Which way your character faces when somebody opens your page. They can still turn it with the mouse."])
  e.turn:SetPoint("LEFT", e.size, "RIGHT", 4, 0)
  local vis = {}
  for _, k in ipairs(Pages.VISIBILITY) do vis[#vis + 1] = { value = k, label = Pages.VISIBILITY_LABEL[k] } end
  e.vis = row("Who can see it", W.Dropdown(e, 240, vis, function(v) d().visibility = v end))
  -- From the guild store: a frame the store sells is listed but cannot be
  -- chosen until it is mine; marks and lines list only what I own.
  -- (Their choices are filled in each time the editor opens: see RenderEditor.)
  e.framePick = row("Page frame", W.Dropdown(e, 240, { { value = Pages.FREE_FRAME, label = "Slim" } }, function(v)
    if Pages.FrameAllowed(HSQ.Members.me, v) then
      d().frame = v
    else
      HSQ:Print(L["That frame is a reward in the guild store."])
      e.framePick:SetValue(d().frame)
    end
    self:Meter()
  end))
  local function flairPick(field)
    return function(v)
      d()[field] = v ~= NO_FLAIR and v or nil
      self:Preview()
    end
  end
  e.mark = row("Mark", W.Dropdown(e, 240, { { value = NO_FLAIR, label = "None" } }, flairPick("mark")))
  W.AttachHelp(e.mark, L["Mark"], L["A small icon shown beside your name. Marks are rewards in the guild store."])
  e.line = row("Line under your name", W.Dropdown(e, 240, { { value = NO_FLAIR, label = "None" } }, flairPick("line")))
  W.AttachHelp(e.line, L["Line under your name"], L["A short line shown under your name on your page. Lines are rewards in the guild store."])
  e.pronouns = row("Pronouns (optional)", W.EditBox(e, 120))
  e.pronouns:SetScript("OnTextChanged", function(box) local t = Util.Trim(box:GetText() or ""); d().pronouns = t ~= "" and t or nil; self:Meter() end)
  local bioLabel = W.Text(e, L["About me"], "GameFontNormalSmall")
  bioLabel:SetPoint("TOPLEFT", 18, y)
  e.bio = CreateFrame("EditBox", nil, e, "InputBoxTemplate")
  e.bio:SetMultiLine(true); e.bio:SetAutoFocus(false); e.bio:SetMaxLetters(Pages.MAX_BIO)
  e.bio:SetPoint("TOPLEFT", 24, y - 16)
  e.bio:SetPoint("RIGHT", e, "RIGHT", -24, 0)
  e.bio:SetHeight(70)
  e.bio:SetScript("OnTextChanged", function(box) d().bio = box:GetText() or ""; self:Meter() end)
  y = y - 100
  local showLabel = W.Text(e, L["Showcase (shift-click up to 6 items)"], "GameFontNormalSmall")
  showLabel:SetPoint("TOPLEFT", 18, y)
  e.showcase = W.LinkBox(e, 300)
  e.showcase:SetPoint("TOPLEFT", 24, y - 16)
  e.showcase:SetScript("OnTextChanged", function(box)
    for _, b in ipairs(d().blocks) do if b.type == "showcase" then b.items = HSQ.Items.LinksIn(box:GetText() or "") end end
    self:Meter()
  end)
  y = y - 50
  local blocksLabel = W.Text(e, L["Your own sections (shown on your Profile tab)"], "GameFontNormalSmall")
  blocksLabel:SetPoint("TOPLEFT", 18, y)
  e.blockRows = {}
  e.blockY = y - 18
  e.add = W.Button(e, L["Add a text section"], 160, function()
    if #d().blocks >= Pages.MAX_BLOCKS then HSQ:Print(L["That's the most sections a page can have."]) return end
    SocialPage.AskSection(nil, function(title, text)
      table.insert(d().blocks, { type = "text", title = title, text = text })
      self:RenderEditor()
    end)
  end)
  e.add:SetPoint("BOTTOMLEFT", 18, 46)
  e.save = W.Button(e, L["Save page"], 120, function()
    local ok, why = Pages:SaveMine(d())
    if ok then HSQ:Print(L["Page saved."]); self.editing = nil; e:Hide(); SocialPage:Render() else HSQ:Print(L["Couldn't save: "] .. tostring(why)) end
  end, "crimson")
  e.save:SetPoint("BOTTOMRIGHT", -18, 16)
  e.cancel = W.Button(e, L["Cancel"], 90, function() self.editing = nil; e:Hide(); SocialPage:Render() end)
  e.cancel:SetPoint("RIGHT", e.save, "LEFT", -6, 0)
  e:Hide()
  self.editor = e
end

-- Two small prompts: a section's title, then its text.
function SocialPage.AskSection(block, onDone)
  local Ask = HSQ.MemberCard.AskText
  Ask("HSQ_SECTIONTITLE", L["Section title:"], block and block.title or "", function(title)
    title = Util.Trim(title or ""):sub(1, 40)
    if title == "" then title = L["Text"] end
    C_Timer.After(0.2, function()
      Ask("HSQ_SECTIONTEXT", L["Section text:"], block and block.text or "", function(text)
        onDone(title, Util.Trim(text or ""):sub(1, 300))
      end)
    end)
  end)
end

function SocialPage:Meter()
  local size = Pages.Size(self.draft)
  local pct = math.floor(size / Pages.MAX_BYTES * 100 + 0.5)
  self.editor.meter:SetText(string.format(L["Page size: %d%%"], pct))
  self.editor.meter:SetTextColor(pct > 100 and 1 or 0.8, pct > 100 and 0.3 or 0.8, pct > 100 and 0.3 or 0.8)
end

function SocialPage:Preview()
  -- the draft stands in for the saved page while it is drawn; whatever the
  -- drawing does, the saved page goes back
  local real = HSQ.DB.char.page
  HSQ.DB.char.page = self.draft
  if self.frame and self.frame:IsShown() then HSQ.SafeCall(self.Render, self) end
  HSQ.DB.char.page = real
  self:Meter()
end

function SocialPage:RenderEditor()
  local e, d = self.editor, self.draft
  e.scene:SetValue(d.scene); e.vis:SetValue(d.visibility)
  local brightness, light, size, turn = Pages.Look(d.look)
  e.bright:SetValue(brightness); e.light:SetValue(light); e.size:SetValue(size); e.turn:SetValue(turn)
  -- frames: one the store sells and I have not bought says so, and is never the draft's
  local me, Crowns = HSQ.Members.me, HSQ.Crowns
  local frames = {}
  for _, fr in ipairs(Pages.FRAMES) do
    local mine = Pages.FrameAllowed(me, fr.key)
    frames[#frames + 1] = { value = fr.key, label = mine and fr.label or string.format(L["%s (in the guild store)"], L[fr.label]) }
  end
  if not Pages.FrameAllowed(me, d.frame) then d.frame = Pages.FREE_FRAME end
  e.framePick:SetOptions(frames)
  e.framePick:SetValue(d.frame)
  -- marks and lines: "None" and what I own
  for _, field in ipairs({ "mark", "line" }) do
    local options = { { value = NO_FLAIR, label = "None" } }
    for _, c in ipairs(Crowns and Crowns.Usable and Crowns:Usable(me, field) or {}) do
      options[#options + 1] = { value = c.key, label = c.label }
    end
    local chosen = NO_FLAIR
    for _, o in ipairs(options) do if o.value == d[field] then chosen = o.value end end
    if chosen == NO_FLAIR then d[field] = nil end
    e[field]:SetOptions(options)
    e[field]:SetValue(chosen)
  end
  e.pronouns:SetText(d.pronouns or "")
  e.bio:SetText(d.bio or "")
  local links = {}
  for _, b in ipairs(d.blocks) do if b.type == "showcase" then links = b.items or {} end end
  e.showcase:SetText(table.concat(links, ""))
  for _, r in ipairs(e.blockRows) do r:Hide() end
  local shown = 0
  for i, b in ipairs(d.blocks) do
    if b.type == "text" then
      shown = shown + 1
      local r = e.blockRows[shown]
      if not r then
        r = CreateFrame("Frame", nil, e)
        r:SetSize(400, 22)
        r.label = W.Text(r, "", "GameFontHighlightSmall")
        r.label:SetPoint("LEFT", 0, 0)
        r.label:SetWidth(170)
        r.label:SetWordWrap(false)
        r.editBtn = W.Button(r, L["Edit"], 56); r.editBtn:SetPoint("LEFT", 176, 0)
        r.up = W.Button(r, L["Up"], 46); r.up:SetPoint("LEFT", r.editBtn, "RIGHT", 2, 0)
        r.del = W.Button(r, L["Remove"], 76); r.del:SetPoint("LEFT", r.up, "RIGHT", 2, 0)
        e.blockRows[shown] = r
      end
      r:SetPoint("TOPLEFT", e, "TOPLEFT", 24, e.blockY - (shown - 1) * 24)
      r.label:SetText(b.title or L["Text"])
      r.editBtn:SetScript("OnClick", function()
        SocialPage.AskSection(b, function(title, text) b.title, b.text = title, text; self:RenderEditor() end)
      end)
      r.up:SetScript("OnClick", function() if i > 1 then d.blocks[i], d.blocks[i - 1] = d.blocks[i - 1], d.blocks[i]; self:RenderEditor() end end)
      r.del:SetScript("OnClick", function() table.remove(d.blocks, i); self:RenderEditor() end)
      r:Show()
    end
  end
  self:Preview()
end

function SocialPage:OnEnable()
  HSQ:RegisterSlash("page", function(rest)
    -- "/hsq page Neo Andersons", "/hsq page Neo-Andersons", or "/hsq page Neo"
    -- when only one member has that first name (two: the player is told)
    local name = HSQ.Members:Typed(rest)
    if not name then return end
    SocialPage:Show(name ~= "" and name or HSQ.Members.me)
  end, L["open your social page (or /hsq page Name)"])
end
