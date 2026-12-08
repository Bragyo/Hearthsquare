-- Be Prepared: the Consumable Manager's desk.
--
-- A sub-tab of Be Prepared ("Supplies"), shown only to those who may manage raid
-- supplies: tiles, the supply plan (a row per member, opened to its lines), the
-- guild's stock with its low levels, and the editor beside them. And the small
-- panel beside the trade window, which says what the trade partner is owed and
-- carries the "Put their items in" button. The data is Raid/Quartermaster.lua's.
local _, HSQ = ...
local BePreparedManager = HSQ:NewModule("BePreparedManager")
local W, L, Util, Supplies, Q = HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.Supplies, HSQ.Quartermaster

local GAP, TILE_H = 10, 52
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"
local READY, NOT_READY = "Interface\\RaidFrame\\ReadyCheck-Ready", "Interface\\RaidFrame\\ReadyCheck-NotReady"
local RED = { 0.86, 0.27, 0.2 } -- fixed color: red for a missing item, as in the game
local MEMBER = "\1member" -- the "For" choice that is not a raid team

local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or fallback
end

-- Width and height of a tab, or nil while it has no size yet.
local function size(f)
  local w, h = f:GetWidth(), f:GetHeight()
  if type(w) ~= "number" or type(h) ~= "number" or w < 10 then return nil end
  return w, h
end

local function place(frame, parent, x, y, w, h)
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  frame:SetSize(math.max(10, w), math.max(10, h))
end

local function fitEmpty(list, width)
  if not list.empty or type(width) ~= "number" then return end
  list.empty:SetWidth(math.max(40, width - 16))
  list.empty:SetWordWrap(true)
end

local function wrapped(parent, font)
  local fs = W.Text(parent, "", font or "GameFontHighlightSmall")
  fs:SetWordWrap(true)
  fs:SetJustifyH("LEFT")
  fs:SetJustifyV("TOP")
  fs:SetSpacing(3)
  return fs
end

local function qualityColor(id)
  local Atlas = HSQ.Atlas
  if not (Atlas and Atlas.NameOf) then return nil end
  local _, quality = Atlas.NameOf(id, true)
  local c = quality and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[quality]
  if c then return { c.r, c.g, c.b } end
  return nil
end

local function classColor(class)
  local c = _G.RAID_CLASS_COLORS and class and _G.RAID_CLASS_COLORS[class]
  if c then return { c.r, c.g, c.b } end
  return nil
end

-- A tick or a cross drawn inside a line of text.
local function mark(ok)
  local path = ok and icon("check", READY) or icon("cross", NOT_READY)
  return "|T" .. path .. ":14:14|t "
end

-- The item's link when the game has it, else its number (for the item box).
local function boxText(id)
  local d = HSQ.Items and HSQ.Items.Describe and HSQ.Items.Describe(id)
  if d and type(d.link) == "string" and not Util.IsSecret(d.link) then return d.link end
  return tostring(id)
end

local function teamLabel(teamId)
  local Teams = HSQ.Teams
  local t = Teams and Teams.Get and Teams:Get(teamId)
  return t and t.name or teamId
end

---------------------------------------------------------------------------
-- The desk
---------------------------------------------------------------------------
local function deskTab(f)
  local view = "plan" -- or "stock"
  local openMember, openTeam, pickedItem -- the plan row that is open, and the picked line of it
  local pickedStock

  local tiles = {
    W.StatTile(f, "people", L["Members supplied"]),
    W.StatTile(f, "hourglass", L["Items owed tonight"]),
    W.StatTile(f, "bell", L["Low stock"]),
    W.StatTile(f, "calendar", L["Nights covered"]),
  }
  tiles[4]:EnableMouse(true)
  HSQ.Help:Anchor("prep.desk.tiles", tiles[1], tiles[4])
  W.AttachHelp(tiles[4], L["Nights covered"], L["How many raid nights the guild bank and what you carry cover, by the supply plan. The item that runs out first decides."])

  local listCard = W.Card(f, L["Supply plan"])
  HSQ.Help:Anchor("prep.desk.list", listCard)
  local swap = W.Button(listCard, L["Show stock"], 116, function()
    view = view == "plan" and "stock" or "plan"
    f:Refresh()
  end, "stone")
  swap:SetPoint("TOPRIGHT", listCard, "TOPRIGHT", -12, -8)
  HSQ.Help:Anchor("prep.desk.swap", swap)
  W.AttachHelp(swap, L["Show stock"], L["Switches between the supply plan and the guild's stock of raid supplies."])
  local list = W.RichList(listCard.body, 36)
  list.rightWidth = 78
  list.emptySketch = "camp"
  list:SetPoint("TOPLEFT", listCard.body, "TOPLEFT", 0, 0)
  list:SetPoint("BOTTOMRIGHT", listCard.body, "BOTTOMRIGHT", 0, 12)

  local formCard = W.Card(f, L["Add or change a line"])
  HSQ.Help:Anchor("prep.desk.form", formCard)
  local fb = formCard.body

  -- the plan's editor: which item, how many, for whom (one member or a team)
  local planForm = CreateFrame("Frame", nil, fb)
  planForm:SetAllPoints(fb)
  local target = MEMBER
  local forDrop
  local itemBox = W.LinkBox(planForm, 200)
  if itemBox.SetMaxBytes then itemBox:SetMaxBytes(200) end
  itemBox:SetPoint("TOPLEFT", planForm, "TOPLEFT", 0, -16)
  itemBox:SetPoint("RIGHT", planForm, "RIGHT", 0, 0)
  W.Label(planForm, L["Item (link or number)"], itemBox)
  W.AttachHelp(itemBox, L["Item (link or number)"], L["Shift-click an item into this box, paste its link, or type its item number."])
  local countBox = W.EditBox(planForm, 54)
  countBox:SetNumeric(true)
  countBox:SetMaxLetters(4)
  countBox:SetPoint("TOPLEFT", itemBox, "BOTTOMLEFT", 0, -22)
  W.Label(planForm, L["Count"], countBox)
  W.AttachHelp(countBox, L["Count"], L["How many the guild hands out per raid night."])
  forDrop = W.Dropdown(planForm, 150, { { value = MEMBER, label = "One member" } }, function(v)
    target = v
    f:Refresh()
  end)
  forDrop:SetPoint("LEFT", countBox, "RIGHT", 8, 0)
  W.Label(planForm, L["For"], forDrop)
  W.AttachHelp(forDrop, L["For"], L["One member, or every member of a raid team. A member's own line wins over their team's."])
  -- one guild member: the picker takes one name at a time (a second pick replaces the first)
  local picker, lastChosen = nil, {}
  local chosenText = wrapped(planForm, "GameFontDisableSmall")
  chosenText:SetWordWrap(false)
  local function showChosen()
    local names = picker and picker:GetNames() or {}
    -- a name too long for a chip beside the search box is written under it
    local hidden = picker and type(picker.hiddenChips) == "number" and picker.hiddenChips > 0
    chosenText:SetText(hidden and names[1] or "")
  end
  local function setName(name)
    picker:SetNames(name and name ~= "" and { name } or {})
    lastChosen = {}
    for _, n in ipairs(picker:GetNames()) do lastChosen[n] = true end
    showChosen()
  end
  picker = W.MemberPicker(planForm, 200, function(names)
    if #names > 1 then
      local fresh
      for _, n in ipairs(names) do if not lastChosen[n] then fresh = n end end
      names = { fresh or names[#names] }
      picker:SetNames(names)
    end
    lastChosen = {}
    for _, n in ipairs(names) do lastChosen[n] = true end
    showChosen()
  end)
  picker:SetPoint("TOPLEFT", countBox, "BOTTOMLEFT", 0, -22)
  W.Label(planForm, L["Guild member"], picker)
  chosenText:SetPoint("TOPLEFT", picker, "BOTTOMLEFT", 2, -4)
  chosenText:SetPoint("RIGHT", planForm, "RIGHT", 0, 0)
  itemBox:SetScript("OnTabPressed", function() countBox:SetFocus() end)
  countBox:SetScript("OnTabPressed", function() picker.search:SetFocus() end)
  picker.search:SetScript("OnTabPressed", function() itemBox:SetFocus() end)
  local note = wrapped(planForm, "GameFontDisableSmall")
  local function say(text) note:SetText(text or "") end

  -- what the form says: the item, the count and the member (the chosen name, else what was typed)
  local function readForm()
    local id = Supplies.ReadItem(itemBox:GetText())
    local count = math.floor(tonumber(countBox:GetText() or "") or 0)
    if count < 1 then count = 1 end
    local name = picker:GetNames()[1] or Util.Trim(picker.search:GetText() or "")
    return id, math.min(count, Supplies.MAX_COUNT), name
  end

  local save = W.Button(planForm, L["Save line"], 96, function()
    local id, count, name = readForm()
    if not id then say(L["Type an item number, or shift-click an item into the box."]) return end
    local ok, why
    if target == MEMBER then
      ok, why = Q:SetLine(name, id, count)
      if ok then
        openMember, openTeam = Q.ResolveMember(name) or name, nil
      end
    else
      ok, why = Q:SetTeamLine(target, id, count)
      if ok then openMember, openTeam = nil, target end
    end
    if not ok then say(why) return end
    pickedItem = id
    say(L["Saved on the supply plan."])
    f:Refresh()
  end, "crimson")
  W.AttachHelp(save, L["Save line"], L["The guild supplies this member, or this raid team, with the item: this many per raid night."])
  local remove = W.Button(planForm, L["Remove"], 80, function()
    local id, _, name = readForm()
    if not id then say(L["Pick a line first."]) return end
    local who = target == MEMBER and name or teamLabel(target)
    if who == "" then say(L["Type a guild member's name."]) return end
    local team = target ~= MEMBER and target or nil
    W.Confirm("HSQ_QM_REMOVE", string.format(L["Take %s off the supply plan for %s?"], Supplies.ItemName(id), who), function()
      local ok, why
      if team then ok, why = Q:RemoveTeamLine(team, id) else ok, why = Q:RemoveLine(name, id) end
      if ok then pickedItem = nil end
      say(ok and L["Taken off the supply plan."] or why)
      f:Refresh()
    end)
  end, "stone")
  remove:SetPoint("LEFT", save, "RIGHT", 8, 0)
  W.AttachHelp(remove, L["Remove"], L["Takes the item in the box off the supply plan for this member or team."])
  note:SetPoint("TOPLEFT", save, "BOTTOMLEFT", 0, -8)
  note:SetPoint("RIGHT", planForm, "RIGHT", 0, 0)

  -- the stock's editor: the picked item and its low level
  local stockForm = CreateFrame("Frame", nil, fb)
  stockForm:SetAllPoints(fb)
  local about = wrapped(stockForm)
  about:SetPoint("TOPLEFT", 0, 0)
  about:SetPoint("RIGHT", stockForm, "RIGHT", 0, 0)
  if about.SetMaxLines then about:SetMaxLines(4) end
  local lowBox = W.EditBox(stockForm, 70)
  lowBox:SetNumeric(true)
  lowBox:SetMaxLetters(5)
  lowBox:SetPoint("TOPLEFT", stockForm, "TOPLEFT", 0, -84)
  W.Label(stockForm, L["Low level"], lowBox)
  W.AttachHelp(lowBox, L["Low level"], L["With fewer than this in the guild bank and on you together, the item counts as low stock."])
  local stockNote = wrapped(stockForm, "GameFontDisableSmall")
  local function sayStock(text) stockNote:SetText(text or "") end
  local saveLow = W.Button(stockForm, L["Save level"], 96, function()
    if not pickedStock then sayStock(L["Pick an item first."]) return end
    local level = math.floor(tonumber(lowBox:GetText() or "") or 0)
    local ok, why = Q:SetLow(pickedStock, level)
    sayStock(ok and (level > 0 and L["Low level saved."] or L["This item has no low level now."]) or why)
    f:Refresh()
  end, "crimson")
  saveLow:SetPoint("TOPLEFT", lowBox, "BOTTOMLEFT", 0, -10)
  W.AttachHelp(saveLow, L["Save level"], L["Sets the low level for the picked item. Every manager sees the same levels."])
  local clearLow = W.Button(stockForm, L["No level"], 84, function()
    if not pickedStock then sayStock(L["Pick an item first."]) return end
    local ok, why = Q:SetLow(pickedStock, 0)
    if ok then lowBox:SetText("") end
    sayStock(ok and L["This item has no low level now."] or why)
    f:Refresh()
  end, "stone")
  clearLow:SetPoint("LEFT", saveLow, "RIGHT", 8, 0)
  W.AttachHelp(clearLow, L["No level"], L["The picked item is never counted as low stock."])
  stockNote:SetPoint("TOPLEFT", saveLow, "BOTTOMLEFT", 0, -8)
  stockNote:SetPoint("RIGHT", stockForm, "RIGHT", 0, 0)
  local reading = wrapped(stockForm, "GameFontDisableSmall")
  reading:SetPoint("BOTTOMLEFT", stockForm, "BOTTOMLEFT", 0, 0)
  reading:SetPoint("RIGHT", stockForm, "RIGHT", 0, 0)
  if reading.SetMaxLines then reading:SetMaxLines(2) end

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.58)
    place(listCard, f, 0, top, leftW, rest)
    place(formCard, f, leftW + GAP, top, w - leftW - GAP, rest)
    fitEmpty(list, leftW - 24)
    -- the form: item, count and For on a row, then the member; the buttons follow the last field
    local fw = w - math.floor((w - GAP) * 0.58) - GAP - 24
    forDrop:SetWidth(math.max(100, math.min(150, fw - 54 - 8)))
    picker:SetWidth(math.max(120, fw))
    showChosen()
    save:ClearAllPoints()
    if target == MEMBER then save:SetPoint("TOPLEFT", chosenText, "BOTTOMLEFT", -2, -6)
    else save:SetPoint("TOPLEFT", countBox, "BOTTOMLEFT", 0, -10) end
  end
  f:SetScript("OnSizeChanged", layout)

  local function pickTeam(row)
    if openTeam == row.team and pickedItem == nil then openTeam = nil else openTeam = row.team end
    openMember, pickedItem, target = nil, nil, row.team
    say("")
    f:Refresh()
  end
  local function pickMember(row)
    if openMember == row.member and pickedItem == nil then openMember = nil else openMember = row.member end
    openTeam, pickedItem, target = nil, nil, MEMBER
    setName(row.member)
    say("")
    f:Refresh()
  end
  -- a line under an open row: the form takes its item and count
  local function pickLine(row)
    pickedItem = row.id
    itemBox:SetText(boxText(row.id))
    countBox:SetText(tostring(row.count or 1))
    if row.team then
      target = row.team
      say(row.owner and string.format(L["This line is the team's: a change is for all of %s."], teamLabel(row.team)) or "")
    else
      target = MEMBER
      setName(row.owner)
      say("")
    end
    f:Refresh()
  end
  local function pickStock(row)
    pickedStock = row.id
    local level = Q:LowLevel(row.id)
    lowBox:SetText(level and tostring(level) or "")
    sayStock("")
    f:Refresh()
  end

  local function planRows()
    local data = {}
    for _, t in ipairs(Q:TeamPlan()) do
      local open = openTeam == t.id
      local row = { team = t.id, icon = icon("banner", ICONS .. "INV_Banner_02"), selected = open and pickedItem == nil,
        right = Util.Plural(#t.lines, L["1 item"], L["%d items"]), onClick = pickTeam }
      row.title = string.format(L["Team: %s"], t.label)
      row.line = Q.ItemsText(t.lines)
      data[#data + 1] = row
      if open then
        for _, l in ipairs(t.lines) do
          local sub = { id = l.id, count = l.count, team = t.id, icon = Supplies.ItemIcon(l.id), link = "item:" .. l.id,
            color = qualityColor(l.id), right = string.format("x%d", l.count), selected = pickedItem == l.id, onClick = pickLine }
          sub.title = Supplies.ItemName(l.id)
          sub.line = L["For every member of the team, per raid night"]
          data[#data + 1] = sub
        end
      end
    end
    local plan = Q:Plan()
    local owed = 0
    for _, p in ipairs(plan) do
      owed = owed + p.owed
      local m = HSQ.Members:Get(p.member)
      local class = m and m.class
      local open = openMember == p.member
      local row = { member = p.member, color = classColor(class), selected = open and pickedItem == nil, onClick = pickMember,
        right = mark(p.owed == 0) .. string.format("%d / %d", p.received, p.received + p.owed),
        setIcon = function(tex) HSQ.MemberCard.ClassIcon(tex, class) end }
      row.title = p.member
      row.line = Q.ItemsText(p.lines)
      data[#data + 1] = row
      if open then
        for _, l in ipairs(p.lines) do
          local words = string.format(L["%d per raid night"], l.count)
          if l.team then words = words .. DOT .. string.format(L["from %s"], teamLabel(l.team)) end
          local sub = { id = l.id, count = l.count, team = l.team, owner = p.member, icon = Supplies.ItemIcon(l.id),
            link = "item:" .. l.id, color = qualityColor(l.id), selected = pickedItem == l.id, onClick = pickLine,
            right = mark(l.owed == 0) .. string.format("%d / %d", math.min(l.received, l.count), l.count) }
          sub.title = Supplies.ItemName(l.id)
          sub.line = words
          data[#data + 1] = sub
        end
      end
    end
    return data, #plan, owed
  end

  local function stockRows()
    local data, found = {}, nil
    for _, s in ipairs(Q:Stock()) do
      local parts = {}
      if s.material then parts[#parts + 1] = L["Material"] end
      parts[#parts + 1] = string.format(L["Bank %d, carried %d"], s.bank, s.carried)
      if s.nights then parts[#parts + 1] = Util.Plural(s.nights, L["Lasts 1 night"], L["Lasts %d nights"]) end
      local right = tostring(s.total)
      if s.low then right = mark(not s.short) .. string.format("%d / %d", s.total, s.low) end
      local row = { id = s.id, stock = s, icon = Supplies.ItemIcon(s.id), link = "item:" .. s.id,
        color = s.short and RED or qualityColor(s.id), right = right, selected = pickedStock == s.id, onClick = pickStock }
      row.title = Supplies.ItemName(s.id)
      row.line = table.concat(parts, DOT)
      data[#data + 1] = row
      if pickedStock == s.id then found = s end
    end
    return data, found
  end

  function f:Refresh()
    layout()
    -- the "For" choices: one member, or a raid team
    local options = { { value = MEMBER, label = "One member" } }
    local known = target == MEMBER
    local Teams = HSQ.Teams
    for _, t in ipairs(Teams and Teams.All and Teams:All() or {}) do
      local words = t.name
      options[#options + 1] = { value = t.id, label = words }
      if t.id == target then known = true end
    end
    if not known then target = MEMBER end
    forDrop:SetOptions(options)
    forDrop:SetValue(target)
    picker:SetShown(target == MEMBER)
    if picker.label then picker.label:SetShown(target == MEMBER) end
    chosenText:SetShown(target == MEMBER)
    layout()

    local low = Q:LowStock()
    local nights = Q:NightsCovered()
    local plan = view == "plan"
    planForm:SetShown(plan)
    stockForm:SetShown(not plan)
    swap:SetText(plan and L["Show stock"] or L["Show the plan"])
    listCard:SetTitle(plan and L["Supply plan"] or L["Guild stock"])
    formCard:SetTitle(plan and L["Add or change a line"] or L["Low level"])
    local members, owed
    if plan then
      local data
      data, members, owed = planRows()
      list.emptyText = L["Nobody is on the supply plan yet. Add a first line on the right."]
      list:SetData(data)
    else
      local data, found = stockRows()
      if pickedStock and not found then pickedStock = nil end
      list.emptyText = L["The guild's lists are empty, so there is no stock to show."]
      list:SetData(data)
      local rows = Q:Plan()
      members, owed = #rows, 0
      for _, p in ipairs(rows) do owed = owed + p.owed end
      if found then
        local lines = { Supplies.ItemName(found.id) }
        lines[#lines + 1] = string.format(L["Guild bank: %d. You carry %d, %d of them in your bags."], found.bank, found.carried, found.bags)
        if found.perNight then
          lines[#lines + 1] = string.format(L["One raid night takes %d by the supply plan."], found.perNight)
        elseif found.material then
          lines[#lines + 1] = L["A material for items on the guild's lists."]
        end
        about:SetText(table.concat(lines, "\n"))
      else
        about:SetText(L["Pick an item to set its low level. Under that level it is marked, counted on the tile, and you get a notice at login."])
      end
      local read = Q:BankReading()
      if read then
        reading:SetText(string.format(L["Guild bank as read by %s, %s."], tostring(read.by or "?"), W.When(read.t)))
      else
        reading:SetText(L["Nobody has read the guild bank yet. Open it once with Hearthsquare running."])
      end
    end
    fitEmpty(list, list:GetWidth())
    tiles[1]:Set(members)
    tiles[2]:Set(owed)
    tiles[3]:Set(#low)
    tiles[4]:Set(nights ~= nil and nights or L["None yet"])
  end
end

---------------------------------------------------------------------------
-- The panel beside the trade window
---------------------------------------------------------------------------
local SHORT_ORDER = { "stock", "slots", "bags", "failed" }

-- The words the panel shows for a trade (see Quartermaster:Trade).
function BePreparedManager.TradeText(t)
  local lines = {}
  if #t.owed == 0 then
    lines[1] = string.format(L["%s has had everything for tonight."], t.partner)
    return table.concat(lines, "\n")
  end
  lines[1] = string.format(L["%s is owed: %s"], t.partner, Q.ItemsText(t.owed))
  local groups = {}
  for _, s in ipairs(t.short or {}) do
    local g = groups[s.why]
    if not g then g = {}; groups[s.why] = g end
    g[#g + 1] = s
  end
  for _, why in ipairs(SHORT_ORDER) do
    local g = groups[why]
    if g then
      local items = Q.ItemsText(g)
      if why == "stock" then lines[#lines + 1] = string.format(L["Not in your bags: %s"], items)
      elseif why == "slots" then lines[#lines + 1] = string.format(L["For the next trade: %s"], items)
      elseif why == "bags" then lines[#lines + 1] = string.format(L["Free a bag slot to split a stack: %s"], items)
      else lines[#lines + 1] = string.format(L["The game would not split a stack: %s"], items) end
    end
  end
  if t.auto and not t.settled then
    lines[#lines + 1] = L["Putting their items in."]
  elseif t.needButton and t.button then
    lines[#lines + 1] = L["The game did not take the items automatically. Use the button."]
  elseif t.failed then
    lines[#lines + 1] = L["The game did not take every item. Try the button again."]
  elseif next(t.window or {}) ~= nil and not t.button then
    lines[#lines + 1] = L["Their items are in. Check the window, then click Trade."]
  end
  return table.concat(lines, "\n")
end

local panel
local function buildPanel()
  local p = CreateFrame("Frame", "HearthsquareSupplyPanel", UIParent, "BackdropTemplate")
  p:SetSize(270, 150)
  p:SetFrameStrata("HIGH")
  p:SetToplevel(true) -- a click brings it in front of the main window, which shares its layer
  p:SetClampedToScreen(true)
  p:EnableMouse(true)
  W.DialogBackdrop(p)
  p.title = W.Header(p, L["Guild supplies"])
  p.title:SetPoint("TOPLEFT", 16, -12)
  p.words = wrapped(p)
  p.words:SetPoint("TOPLEFT", 16, -38)
  p.words:SetPoint("RIGHT", p, "RIGHT", -16, 0)
  p.button = W.Button(p, L["Put their items in"], 170, function() Q:FillTrade() end, "crimson")
  p.button:SetPoint("BOTTOM", p, "BOTTOM", 0, 14)
  W.AttachHelp(p.button, L["Put their items in"], L["Puts what this member is still owed tonight into the trade window from your bags. You click Trade yourself."])
  p:Hide()
  return p
end

-- Show, update or hide the panel for the trade that is open.
function BePreparedManager:ShowTrade()
  local t = Q:Trade()
  if not t then
    if panel then panel:Hide() end
    self.trade = nil
    return
  end
  panel = panel or buildPanel()
  self.panel, self.trade = panel, t
  local window = _G.TradeFrame
  panel:ClearAllPoints()
  if type(window) == "table" and type(window.GetObjectType) == "function" then
    panel:SetPoint("TOPLEFT", window, "TOPRIGHT", 6, -10)
  else
    panel:SetPoint("LEFT", UIParent, "CENTER", 220, 80)
  end
  local words = BePreparedManager.TradeText(t)
  self.tradeText, self.tradeButton = words, t.button and true or false
  panel.words:SetText(words)
  panel.button:SetShown(t.button and true or false)
  local h = panel.words:GetStringHeight()
  if type(h) ~= "number" then h = 60 end
  panel:SetHeight(38 + h + (t.button and 54 or 18))
  panel:Show()
end

function BePreparedManager:OnEnable()
  HSQ:On("QUARTERMASTER_TRADE", function() BePreparedManager:ShowTrade() end)
end

local page = HSQ.BePrepared
if page and page.RegisterTab then
  page:RegisterTab({ key = "desk", label = "Supplies", order = 80, build = deskTab, audience = true,
    visible = function() return Q:CanManage() end })
end
