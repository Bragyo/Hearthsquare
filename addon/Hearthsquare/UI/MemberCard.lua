-- The member card (opened from a social page): a compact card with a member's
-- class, level and rank, main and alts, notes, officer tools, gear and recent
-- loot. Also the home of small helpers the other screens share: the class
-- picture and colour, and the game's text pop-up (AskText).
local _, HSQ = ...
local MemberCard = HSQ:NewModule("MemberCard")
local W, L, Theme, Util = HSQ.Widgets, HSQ.L, HSQ.Theme, HSQ.Util

local CLASS_ICON = "Interface\\TargetingFrame\\UI-Classes-Circles"

function MemberCard.ClassIcon(texture, class)
  local coords = _G.CLASS_ICON_TCOORDS and class and _G.CLASS_ICON_TCOORDS[class]
  if coords then
    texture:SetTexture(CLASS_ICON)
    texture:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
    texture.hallClass = class -- (a class picture: the new look puts a ring round it)
  else
    texture:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    texture:SetTexCoord(0, 1, 0, 1)
  end
end

local function classColor(class)
  local c = _G.RAID_CLASS_COLORS and class and _G.RAID_CLASS_COLORS[class]
  if c then return string.format("|cff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255) end
  return "|cffffffff"
end
MemberCard.ClassColor = classColor

-- A unit token for this name if they're nearby (target, group), for 3D and inspect.
-- Only ever a player: a creature that carries the same name is passed over.
local function unitFor(name)
  local units = { "target", "mouseover", "focus" }
  for i = 1, 4 do units[#units + 1] = "party" .. i end
  for i = 1, 40 do units[#units + 1] = "raid" .. i end
  for _, u in ipairs(units) do
    if UnitExists(u) and Util.UnitName(u) == name and Util.IsPlayerUnit(u) then return u end
  end
  if name == HSQ.Members.me then return "player" end
end
MemberCard.UnitFor = unitFor

local function lastSeenText(m)
  if not m then return L["unknown"] end
  if m.online then return "|cff40ff40" .. L["Online"] .. "|r" .. (m.zone and (" - " .. m.zone) or "") end
  if not m.lastSeen then return L["Offline"] end
  local days = math.floor((Util.Now() - m.lastSeen) / 86400)
  if days <= 0 then return L["Offline, seen today"] end
  return HSQ.Util.Plural(days, L["Offline, seen yesterday"], L["Offline, seen %d days ago"])
end

---------------------------------------------------------------------------
-- The card: a header on leather, a parchment page of small cards that
-- scrolls, and the actions along the bottom.
---------------------------------------------------------------------------
local DOT = "  \194\183  "
local CARD_W, CARD_H = 440, 580
local PAGE_TOP, PAGE_BOTTOM = 98, 76
local INNER_W = CARD_W - 32 - 34      -- the page, less its margins and the scroll bar
local TEXT_W = INNER_W - 24           -- a card's text, inside the card's own margins
local BTN_W = math.floor((CARD_W - 32 - 12) / 3)
local NOTE_ROW_H = 40

-- Show or hide a control, and remember which (frame.on) for the layout and the tests.
local function show(frame, on)
  on = on and true or false
  frame.on = on
  frame:SetShown(on)
end

local function textHeight(fs)
  local h = fs:GetStringHeight()
  return (type(h) == "number" and h > 0) and h or 14
end

function MemberCard:Build()
  local Skin = HSQ.Skin
  local skinned = Skin ~= nil and Skin:Enabled()
  local f = CreateFrame("Frame", "HearthsquareMemberCard", UIParent, "BackdropTemplate")
  f:SetSize(CARD_W, CARD_H)
  f:SetPoint("CENTER", 260, 0)
  HSQ.Widgets.Stack(f, "card")
  f:SetClampedToScreen(true)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  HSQ.Widgets.DialogBackdrop(f)
  local close = HSQ.Skin:CloseButton(f)
  close:SetPoint("TOPRIGHT", -4, -4)
  table.insert(UISpecialFrames, "HearthsquareMemberCard")
  -- the page helper's question mark, just left of the close button
  if HSQ.HelpPanel then
    f.help = HSQ.HelpPanel:WindowMark(f, "membercard", function() return f end)
    f.help:SetPoint("RIGHT", close, "LEFT", -2, 0)
    local level = f.GetFrameLevel and f:GetFrameLevel()
    if type(level) == "number" then f.help:SetFrameLevel(level + 5) end
  end

  -- header: the class picture in a ring (always centered), name, level, class and rank
  local ring = CreateFrame("Frame", nil, f)
  ring:SetSize(60, 60)
  ring:SetPoint("TOPLEFT", 20, -20)
  f.portrait = ring:CreateTexture(nil, "ARTWORK")
  f.portrait:SetPoint("CENTER")
  f.portrait:SetSize(54, 54)
  -- the painted class figure has a clear background: a dark disc behind it,
  -- and a round cut so its shoulders stay inside the ring
  f.portraitBack = ring:CreateTexture(nil, "BACKGROUND")
  f.portraitBack:SetPoint("CENTER")
  f.portraitBack:SetSize(56, 56)
  f.portraitBack:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  f.portraitBack:Hide()
  local round = ring:CreateMaskTexture()
  round:SetAllPoints(f.portrait)
  round:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  f.portrait:AddMaskTexture(round)
  local border = ring:CreateTexture(nil, "OVERLAY")
  border:SetPoint("CENTER")
  border:SetSize(68, 68)
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetTexCoord(0, 0.6, 0, 0.6)
  if W.Hall() then W.Hall().Ring(border, 66) end
  local function headerLine(font, y, right)
    local fs = W.Text(f, "", font)
    fs:SetPoint("TOPLEFT", f, "TOPLEFT", 94, -y)
    fs:SetPoint("TOPRIGHT", f, "TOPRIGHT", -right, -y)
    fs:SetWordWrap(false)
    return fs
  end
  f.name = headerLine("GameFontNormalLarge", 20, 72) -- clear of the question mark and the close button
  f.sub = headerLine("GameFontHighlight", 42, 20)
  f.seen = headerLine("GameFontHighlightSmall", 60, 20)
  f.presence = headerLine("GameFontHighlightSmall", 75, 20)
  f.presenceTip = HSQ.Glossary and HSQ.Glossary.AttachLabel(f.presence, "presence", f)
  HSQ.Help:Anchor("membercard.header", f.name, f.presence)

  -- the page
  local page = CreateFrame("Frame", nil, f)
  page:SetPoint("TOPLEFT", 16, -PAGE_TOP)
  page:SetPoint("BOTTOMRIGHT", -16, PAGE_BOTTOM)
  if skinned then Skin:Page(page) end
  local scroll = W.Scroll(page)
  scroll:SetPoint("TOPLEFT", 6, -6)
  scroll:SetPoint("BOTTOMRIGHT", -28, 6)
  local child = scroll.child
  child:SetWidth(INNER_W)
  f.scroll = scroll

  local function card(title)
    local c = W.Card(child, title)
    c:Hide()
    return c
  end
  local function prose(c, font)
    local fs = W.Text(c.body, "", font)
    fs:SetPoint("TOPLEFT", 0, 0)
    fs:SetWidth(TEXT_W)
    fs:SetWordWrap(true)
    fs:SetJustifyV("TOP")
    return fs
  end

  -- about: member since, main and alts, role, raid teams
  f.about = card(L["About"])
  HSQ.Help:Anchor("membercard.about", f.about)
  f.aboutText = prose(f.about, "GameFontHighlight")

  -- notes, each with its own Edit button (shown to those the game lets edit it)
  f.notes = card(L["Notes"])
  HSQ.Help:Anchor("membercard.notes", f.notes)
  local function noteRow(label, officer)
    local row = CreateFrame("Frame", nil, f.notes.body)
    row:SetHeight(NOTE_ROW_H)
    row.label = W.Text(row, label, "GameFontNormalSmall")
    row.label:SetPoint("TOPLEFT", 0, -2)
    row.value = W.Text(row, "", "GameFontHighlight")
    row.value:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -17)
    row.value:SetPoint("TOPRIGHT", row, "TOPRIGHT", -70, -17)
    row.value:SetWordWrap(false)
    row.edit = W.Button(row, L["Edit"], 62, function() MemberCard:EditNote(officer) end, "stone")
    row.edit:SetPoint("RIGHT", row, "RIGHT", 0, -2)
    function row:Set(text)
      local has = type(text) == "string" and text ~= ""
      self.text = has and text or ""
      self.value:SetText(has and text or L["No note"])
      self.value:SetAlpha(has and 1 or 0.6)
    end
    return row
  end
  f.publicNote = noteRow(L["Public note"], false)
  f.officerNote = noteRow(L["Officer note"], true)
  f.editNote, f.editOfficerNote = f.publicNote.edit, f.officerNote.edit

  -- officer tools: the ones that change a member's place in the guild ask first
  f.tools = card()
  local toolsHead = W.Text(f.tools.body, L["Officer tools"], "GameFontNormal")
  toolsHead:SetPoint("TOPLEFT", 0, -6)
  f.promote = W.Button(f.tools.body, L["Promote"], 110, function()
    W.Confirm("HSQ_PROMOTE", string.format(L["Promote %s?"], f.member), function() HSQ.Officer:Promote(f.member) end)
  end, "stone")
  f.promote:SetPoint("TOPLEFT", 0, -28)
  f.demote = W.Button(f.tools.body, L["Demote"], 110, function()
    W.Confirm("HSQ_DEMOTE", string.format(L["Demote %s?"], f.member), function() HSQ.Officer:Demote(f.member) end)
  end, "stone")
  f.demote:SetPoint("TOPLEFT", 116, -28)
  -- whose alt this is: an officer sets or removes the link for the member
  f.setMain = W.WidenToWords(W.Button(f.tools.body, L["Set main"], 110, function() MemberCard:SetMainFor(f.member) end, "stone"))
  f.setMain:SetPoint("TOPLEFT", 0, -56)
  W.AttachHelp(f.setMain, L["Set main"], L["Records whose alt this character is, or removes the link. For a member who cannot set it up alone."])

  f.gear = card(L["Gear"])
  f.gearText = prose(f.gear, "GameFontHighlightSmall")
  f.loot = card(L["Recent loot"])
  f.lootText = prose(f.loot, "GameFontHighlightSmall")

  -- the 3D view: a small dark frame over the top of the page while it is on
  local box = CreateFrame("Frame", nil, f, "BackdropTemplate")
  box:SetSize(170, 226)
  box:SetPoint("TOPRIGHT", page, "TOPRIGHT", -26, -6)
  box:SetFrameLevel(f:GetFrameLevel() + 30)
  HSQ.Widgets.DialogBackdrop(box, 16)
  box:Hide()
  f.modelBox = box
  f.model = CreateFrame("PlayerModel", nil, box)
  f.model:SetPoint("TOPLEFT", 8, -8)
  f.model:SetPoint("BOTTOMRIGHT", -8, 8)

  -- the actions, three to a row (those that do not apply leave no gap)
  local function action(text, fn, style) return W.Button(f, text, BTN_W, fn, style or "stone") end
  f.pageBtn = action(L["Character page"], function() if HSQ.SocialPage then HSQ.SocialPage:Show(f.member) end end, "crimson")
  W.AttachHelp(f.pageBtn, L["Character page"], L["Their character, gear and everything about them."])
  f.whisper = action(L["Whisper"], function() HSQ.Util.Whisper(f.member) end)
  f.invite = action(L["Invite"], function() HSQ.Officer:Invite(f.member, false) end)
  f.gearBtn = action(L["Get gear"], function()
    local unit = unitFor(f.member)
    if unit and unit ~= "player" and HSQ.Gear:Inspect(unit) then return end
    HSQ.Gear:Request(f.member)
    HSQ:Print(string.format(L["Asked %s's addon for their gear."], f.member))
  end)
  f.model3d = action(L["3D view"], function()
    if f.modelOn then f.modelOn = false; box:Hide() return end
    -- only a player the game has in view can be drawn: one in my group who is
    -- far away has a unit name but no figure, and the game says so when asked
    local unit = unitFor(f.member)
    if unit and Util.UnitInView(unit) then
      box:Show()
      local ok, drew = pcall(f.model.SetUnit, f.model, unit)
      if ok and drew ~= false then f.modelOn = true return end
      box:Hide()
    end
    HSQ:Print(L["3D view works when they're nearby (target them first)."])
  end)
  f.edit = action(L["Edit my card"], function() MemberCard:EditMine() end)
  HSQ.Help:Anchor("membercard.page", f.pageBtn)
  HSQ.Help:Anchor("membercard.whisper", f.whisper)
  HSQ.Help:Anchor("membercard.gear", f.gearBtn)
  HSQ.Help:Anchor("membercard.edit", f.edit)
  f.actions = { f.pageBtn, f.whisper, f.invite, f.gearBtn, f.model3d, f.edit }

  f:Hide()
  self.frame = f
  HSQ:On("GEAR_UPDATED", function(name) if f:IsShown() and name == f.member then MemberCard:Refresh() end end)
  HSQ:On("ENCHANTS_CHANGED", function() if f:IsShown() and f.member then MemberCard:Refresh() end end)
  HSQ:On("LEDGER_CHANGED", function() if f:IsShown() then MemberCard:Refresh() end end)
  HSQ:On("ATLAS_NAMES", function() if f:IsShown() then MemberCard:Refresh() end end) -- item names arrived
end

function MemberCard:Refresh()
  local f = self.frame
  local name = f.member
  local M = HSQ.Members
  local m = M:Get(name)
  local isMe = name == M.me
  local head = Theme.PageHex and Theme:PageHex("heading") or Theme:Hex("heading")
  local view = { name = name }
  f.view = view

  -- header: the painted class figure in the painted look, the game's class picture otherwise
  local figure = HSQ.Skin and HSQ.Skin.ClassFigure and HSQ.Skin:ClassFigure(m and m.class)
  if figure then
    f.portrait:SetTexture(figure)
    f.portrait:SetTexCoord(0, 1, 0, 1)
  else
    MemberCard.ClassIcon(f.portrait, m and m.class)
  end
  f.portraitBack:SetShown(figure ~= nil)
  f.portraitFigure = figure
  f.name:SetText(classColor(m and m.class) .. name .. "|r")
  local classLabel = m and m.class and HSQ.Census.CLASS_LABEL[m.class] or ""
  local who = Util.Trim((m and m.level and (L["Level"] .. " " .. m.level) or "") .. " " .. L[classLabel])
  view.sub = (who ~= "" and (who .. DOT) or "") .. (m and m.rankName or L["not in the guild"])
  f.sub:SetText(view.sub)
  f.seen:SetText(lastSeenText(m))
  local tier, days = HSQ.History:Presence(name)
  f.presence:SetText(string.format(L["Presence: %s (%d of the last 30 days)"], L[tier.label], days))
  if f.presenceTip then f.presenceTip.glossaryKey = tier.key end -- the tooltip says what this word means

  -- about
  local lines = {}
  local function add(label, value) lines[#lines + 1] = head .. label .. ":|r " .. tostring(value) end
  local since = HSQ.History:MemberSince(name)
  if since then add(L["Member since"], date("%d %b %Y", since)) end
  local main = HSQ.Alts:MainOf(name)
  if main ~= name then add(L["Main"], main) end
  local alts = HSQ.Alts:AltsOf(main)
  if #alts > 0 then add(L["Alts"], table.concat(alts, ", ")) end
  view.main, view.alts = main, alts
  local role = HSQ.Census:RoleOf(name)
  local prof = HSQ.Census:Profile(name)
  add(L["Role"], L[HSQ.Events.ROLE_LABEL[role] or role] .. (prof and prof.spec and (" (" .. prof.spec .. ")") or ""))
  if HSQ.DB:GuildKey() then
    for _, t in ipairs(HSQ.Teams:All()) do
      local st = HSQ.Warmarks:Standings(t.id)[main]
      local att = HSQ.Raids:Attendance(t.id, 10)[main]
      if st or att then
        add(t.name, string.format(L["%s Warmarks, attendance %d%%"], tostring(st and st.bal or 0), att and math.floor(att.pct * 100 + 0.5) or 0))
      end
    end
  end
  -- thanks for what they supplied to the guild (none shown for a giver who is not named)
  local thanked = HSQ.Flowers and HSQ.Flowers.ThankedText and HSQ.Flowers:ThankedText(name)
  if thanked then add(L["Flowers"], thanked) end
  view.thanked = thanked
  local b = HSQ.Bounty:Find(name)
  if b then lines[#lines + 1] = "|cffff4040" .. L["On the Bounty Board: "] .. L[HSQ.Bounty.CATEGORY_LABEL[b.cat] or tostring(b.cat)] .. "|r" end
  view.about = lines
  f.aboutText:SetText(table.concat(lines, "\n"))

  -- notes: the public one for everybody, the officer one for those the game lets read it
  local canPublic, canOfficer = HSQ.Officer:CanEditPublicNote(), HSQ.Officer:CanEditOfficerNote()
  f.publicNote:Set(m and m.note)
  f.officerNote:Set(m and m.officerNote)
  show(f.publicNote, m ~= nil)
  show(f.editNote, m ~= nil and canPublic)
  show(f.officerNote, m ~= nil and canOfficer)
  show(f.editOfficerNote, m ~= nil and canOfficer)
  view.publicNote = m and f.publicNote.text or nil
  view.officerNote = (m and canOfficer) and f.officerNote.text or nil

  -- officer tools
  local manage = not isMe and m ~= nil and HSQ.Permissions:Can("members.manage")
  show(f.promote, manage)
  show(f.demote, manage)
  show(f.setMain, manage)
  view.tools = manage and true or false

  -- gear
  local gear = HSQ.Gear:Get(name)
  local glines = {}
  f.gear:SetTitle(L["Gear"] .. ((gear and gear.slots and gear.ilvl) and string.format(L[" (average item level %d)"], gear.ilvl) or ""))
  if gear and gear.slots then
    -- what the guild thinks of each enchant (Guild/Enchants.lua): nothing where it rated nothing
    local notes = {}
    local Enchants = HSQ.Enchants
    if Enchants and Enchants.NotesFor then
      local okNotes, got = pcall(Enchants.NotesFor, Enchants, name)
      if okNotes and type(got) == "table" then notes = got end
    end
    for _, slot in ipairs(HSQ.Gear.SLOTS) do
      local link = gear.slots[slot]
      if link then
        local words = L[HSQ.Gear.SLOT_NAMES[slot]] .. ": " .. link
        local note = notes[slot]
        if type(note) == "table" and type(note.text) == "string" then
          words = words .. "  " .. HSQ.Theme:PageHex("muted") .. "(" .. note.text .. ")|r"
        end
        glines[#glines + 1] = words
      end
    end
    if gear.t then glines[#glines + 1] = HSQ.Theme:PageHex("muted") .. string.format(L["as of %s"], date("%d %b %H:%M", gear.t)) .. "|r" end
  elseif not isMe and HSQ.Privacy and HSQ.Privacy:Asked(name, "gear") then
    glines[1] = HSQ.Privacy:Notice(name, "gear")
  else
    glines[1] = L["Click Get gear (they need Hearthsquare, or to be nearby)."]
  end
  f.gearText:SetText(table.concat(glines, "\n"))

  -- recent loot
  local won = {}
  for _, x in ipairs(HSQ.Session:History()) do
    if x.to == name and #won < 6 and x.link then won[#won + 1] = date("%d %b", x.t) .. "  " .. HSQ.Items.Display(x.link, f.lootText) end
  end
  f.lootText:SetText(table.concat(won, "\n"))

  -- stack the cards down the page
  local child = f.scroll.child
  local y = 0
  local function stack(c, height)
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
    c:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y)
    c:SetHeight(height)
    c:Show()
    y = y + height + 8
  end
  stack(f.about, 48 + textHeight(f.aboutText))
  if m ~= nil then
    local ny = 0
    for _, row in ipairs({ f.publicNote, f.officerNote }) do
      if row.on then
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f.notes.body, "TOPLEFT", 0, -ny)
        row:SetPoint("TOPRIGHT", f.notes.body, "TOPRIGHT", 0, -ny)
        ny = ny + NOTE_ROW_H
      end
    end
    stack(f.notes, 48 + ny)
  else
    f.notes:Hide()
  end
  if manage then stack(f.tools, 100) else f.tools:Hide() end
  stack(f.gear, 48 + textHeight(f.gearText))
  if #won > 0 then stack(f.loot, 48 + textHeight(f.lootText)) else f.loot:Hide() end
  child:SetHeight(math.max(10, y))

  -- actions
  show(f.pageBtn, true)
  show(f.whisper, not isMe)
  show(f.invite, not isMe)
  show(f.gearBtn, true)
  show(f.model3d, true)
  show(f.edit, isMe)
  local n = 0
  for _, btn in ipairs(f.actions) do
    if btn.on then
      btn:ClearAllPoints()
      btn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + (n % 3) * (BTN_W + 6), 44 - math.floor(n / 3) * 28)
      n = n + 1
    end
  end
end

-- Clicking anyone opens their social page (character, gear and everything about
-- them); the small card with rank, notes and officer tools opens from there.
function MemberCard:Show(name)
  if not name then return end
  if HSQ.SocialPage then return HSQ.SocialPage:Show(name) end
  return self:ShowCard(name)
end

function MemberCard:ShowCard(name, over)
  name = name and (HSQ.Members:FullNameOf(name) or Util.FullName(name))
  if not name then return end
  if not self.frame then self:Build() end
  local f = self.frame
  f.member = name
  f.modelOn = false
  f.modelBox:Hide()
  f.scroll:SetVerticalScroll(0)
  self:Refresh()
  -- the page it was opened from dims behind it (the Hearthsquare window otherwise)
  HSQ.Widgets.ShowDim(f, (over and over.IsVisible and over:IsVisible()) and over or nil)
  f:Show()
  if not HSQ.Gear:Get(name) then HSQ.Gear:Request(name) end
end

-- Small inline editors (the game's popup with an edit box).
local function askText(id, prompt, default, onAccept)
  StaticPopupDialogs[id] = {
    text = prompt, button1 = L["Save"], button2 = L["Cancel"], hasEditBox = true, maxLetters = 120,
    OnShow = function(self) local e = self.editBox or self.EditBox; if e then e:SetText(default or "") end end,
    OnAccept = function(self) local e = self.editBox or self.EditBox; onAccept(e and e:GetText() or "") end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopup_Show(id)
end
MemberCard.AskText = askText

-- Edit a note of the member on the card. officer = true: the officer note;
-- false: the public note; left out: the one you may edit (as before).
function MemberCard:EditNote(officer)
  local name = self.frame and self.frame.member
  if not name then return end
  local m = HSQ.Members:Get(name)
  local prompt = L["Note for %s:"]
  if officer == nil then
    officer = HSQ.Officer:CanEditOfficerNote() and not HSQ.Officer:CanEditPublicNote()
  elseif officer then
    prompt = L["Officer note for %s:"]
  end
  officer = officer and true or false
  askText("HSQ_NOTE", string.format(prompt, name), m and (officer and m.officerNote or m.note) or "", function(text)
    HSQ.Officer:SetNote(name, text, officer)
  end)
end

-- An officer says whose alt the member on the card is (empty = no main).
function MemberCard:SetMainFor(name)
  if not name then return end
  local Alts = HSQ.Alts
  local main = Alts:MainOf(name)
  local start = main ~= name and main or (Alts:ClaimOf(name) or "")
  askText("HSQ_SETMAIN", string.format(L["Main character of %s (leave empty for none):"], name), start, function(text)
    local typed = Util.TypedName(text or "")
    local full
    if typed and typed ~= "" then
      local why
      full, why = HSQ.Members:Resolve(typed)
      if HSQ.Members:WarnAmbiguous(why == "ambiguous" and { typed } or nil) then return end
      if not full then HSQ:Print(string.format(L["%s is not in the guild."], typed)) return end
    end
    local ok, why = Alts:Settle(name, full)
    if ok then return end
    if why == "own" then HSQ:Print(L["Another officer has to settle the links of your own characters."])
    elseif why == "same" then HSQ:Print(L["A character cannot be its own alt."]) end
  end)
end

function MemberCard:EditMine()
  local prof = HSQ.Census:Profile(HSQ.Members.me) or {}
  askText("HSQ_MYROLE", L["Your main role and spec, e.g. \"heal Holy\" (tank / heal / dps):"],
    ((prof.role or "") .. " " .. (prof.spec or "")):gsub("^%s+", ""), function(text)
      local role, spec = text:lower():match("^%s*(%a+)%s*(.-)%s*$")
      if role ~= "tank" and role ~= "heal" and role ~= "dps" then HSQ:Print(L["Start with tank, heal or dps."]) return end
      HSQ.Census:SetMyProfile(role, spec ~= "" and spec or nil)
      C_Timer.After(0.2, function()
        -- characters on this account link themselves; show the account's main as the starting answer
        local _, acctMain = HSQ.Alts:AccountChars()
        local start = (acctMain and acctMain ~= HSQ.Members.me) and acctMain or ""
        askText("HSQ_MYMAIN", L["Your main character (leave empty if this is your main):"], start, function(mainName)
          -- "Neo Andersons", "Neo-Andersons", or "Neo" when only one member has that first name
          mainName = Util.TypedName(mainName or "") or ""
          if mainName ~= "" then
            local full, why = HSQ.Members:Resolve(mainName)
            if HSQ.Members:WarnAmbiguous(why == "ambiguous" and { mainName } or nil) then return end
            mainName = full or mainName
          end
          local how = HSQ.Alts:ChooseMain(mainName)
          if mainName ~= "" and how == "account" then
            HSQ:Print(string.format(L["%s is now the main for your characters on this account. Each one updates the next time you log in on it."], mainName))
          elseif mainName ~= "" then HSQ:Print(string.format(L["Ask %s to list this character as an alt (on their card), or ask an officer to confirm."], mainName))
          else
            askText("HSQ_MYALTS", L["Your alts, separated by commas:"], table.concat(HSQ.Alts:AltsOf(HSQ.Members.me), ", "), function(list)
              local alts, ambiguous = HSQ.Members:ResolveList(list)
              if HSQ.Members:WarnAmbiguous(ambiguous) then return end
              HSQ.Alts:SetMyAlts(alts)
            end)
          end
        end)
      end)
    end)
end

-- "Hearthsquare card" in the game's right-click menus on players.
function MemberCard:OnEnable()
  local Menu = _G.Menu
  if not (Menu and Menu.ModifyMenu) then return end
  for _, tag in ipairs({ "MENU_UNIT_PLAYER", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER", "MENU_UNIT_FRIEND", "MENU_UNIT_GUILD", "MENU_UNIT_TARGET" }) do
    pcall(Menu.ModifyMenu, tag, function(_, root, context)
      -- the game's menus carry the first name and the surname apart (context.name, context.surname)
      local name = context and context.name
      if type(name) ~= "string" or Util.IsSecret(name) then return end
      -- The target's menu is the same one for a player, a creature and a pet.
      -- The card is for players: a menu opened on a unit gets the line only
      -- when the game says that unit is a player. (A name in the chat, the
      -- friends list or the roster has no unit, and is always a player.)
      local unit = context.unit
      if unit ~= nil and not Util.IsPlayerUnit(unit) then return end
      local full = Util.FullName(name, context.surname)
      if not full then return end
      root:CreateDivider()
      root:CreateButton(L["Hearthsquare card"], function() MemberCard:Show(full) end)
    end)
  end
end
