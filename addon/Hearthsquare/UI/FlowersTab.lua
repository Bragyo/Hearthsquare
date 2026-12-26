-- Flowers on the page: the Flowers tab of the Treasury (who supplied the guild,
-- what members received, Say thanks, the officers' corrections and switches) and
-- the Providers board of the Hall of Legends. The data is Economy/Flowers.lua.
local _, HSQ = ...
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util
local Flowers = HSQ.Flowers
local Tab = {}
HSQ.FlowersTab = Tab

local GAP, TILE_H = 10, 52
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"

---------------------------------------------------------------------------
-- Small helpers (the same as the other tabs of the Treasury use)
---------------------------------------------------------------------------
local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or (ICONS .. fallback)
end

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
  if not list.empty then return end
  if type(width) ~= "number" then width = list:GetWidth() end
  if type(width) ~= "number" then return end
  list.empty:SetWidth(math.max(40, width - 16))
  list.empty:SetWordWrap(true)
end

-- A stat tile that says more on hover: set tile.tipTitle and tile.tipBody.
local function tileTip(tile)
  tile:EnableMouse(true)
  tile:SetScript("OnEnter", function(self)
    if not self.tipTitle then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(self.tipTitle, 1, 0.82, 0, 1, true)
    if self.tipBody and self.tipBody ~= "" then GameTooltip:AddLine(self.tipBody, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return tile
end

-- A row about a guild member: class icon and class-colored name.
local function person(row, name)
  local m = HSQ.Members:Get(name)
  local class = m and m.class
  local MC = HSQ.MemberCard
  if class and MC and MC.ClassIcon then
    row.setIcon = function(tex) MC.ClassIcon(tex, class) end
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then row.color = { c.r, c.g, c.b } end
  else
    row.icon = icon("people", "INV_Misc_GroupLooking")
  end
  row.own = W.IsMe(name)
  return row
end

local function wrapped(parent, font)
  local fs = W.Text(parent, "", font or "GameFontHighlightSmall")
  fs:SetWordWrap(true)
  fs:SetJustifyH("LEFT")
  fs:SetJustifyV("TOP")
  fs:SetSpacing(3)
  return fs
end

local function itemIcon(id)
  local S = HSQ.Supplies
  return (S and S.ItemIcon and S.ItemIcon(id)) or (ICONS .. "INV_Misc_QuestionMark")
end

local function say(ok, why, done)
  if ok then
    if done then HSQ:Print(done) end
  elseif why then
    HSQ:Print(why)
  end
end

-- The picture of a hand-out: its item, or what kind of help it was.
local function handoutIcon(h)
  if h.items then
    local first
    for id in pairs(h.items) do if not first or id < first then first = id end end
    if first then return itemIcon(first) end
  end
  if h.kind == "store" then return icon("crowncoin", "INV_Misc_Coin_02") end
  if h.kind == "craft" then return icon("hammer", "Trade_BlackSmithing") end
  if h.kind == "contract" then return icon("handshake", "INV_Misc_Note_01") end
  return icon("crate", "INV_Crate_01")
end

-- Givers as rows: the named ones each on a row, the others together as "a guildmate".
--   list = { { name, n } }, amount(n) = the text at the right, onPick(name, n) for officers
local function giverRows(list, amount, onPick)
  local rows, hidden, hiddenSum = {}, 0, 0
  for _, g in ipairs(list) do
    if Flowers:Named(g.name) then
      local name, n = g.name, g.n
      local row = person({ title = name, right = amount(n) }, name)
      if onPick then
        row.onClick = function() onPick(name, n) end
      else
        row.member = name
      end
      rows[#rows + 1] = row
    else
      hidden, hiddenSum = hidden + 1, hiddenSum + g.n
    end
  end
  if hidden > 0 then
    local who = Util.Plural(hidden, L["A guildmate"], L["%d guildmates"])
    rows[#rows + 1] = { icon = icon("people", "INV_Misc_GroupLooking"), title = who, right = amount(hiddenSum),
      tooltip = { title = who, body = L["They chose not to be named. Thanks still reach them."] } }
  end
  return rows
end

---------------------------------------------------------------------------
-- The Flowers tab of the Treasury
---------------------------------------------------------------------------
function Tab.Treasury(f)
  local view = "received" -- what the right-hand card shows
  local pick              -- the item whose givers show (0 = gold)
  local chosen            -- the key of the hand-out picked in "received"
  local tiles = {
    tileTip(W.StatTile(f, icon("handshake", "INV_Misc_Flower_02"), L["Thanks to you"])),
    tileTip(W.StatTile(f, icon("crate", "INV_Crate_01"), L["Supplied by you"])),
    tileTip(W.StatTile(f, icon("people", "INV_Misc_GroupLooking"), L["Givers"])),
    tileTip(W.StatTile(f, icon("backpack", "INV_Misc_Bag_08"), L["Handed to you"])),
  }
  HSQ.Help:Anchor("treasury.flowers.tiles", tiles[1], tiles[4])

  -- who supplied the guild, a row per kind of item (gold first)
  local main = W.Card(f, L["Supplied in the last 30 days"])
  HSQ.Help:Anchor("treasury.flowers.list", main)
  local list = W.RichList(main.body, 44)
  list.rightWidth = 60
  list.wrapLines = true
  list.emptyText = L["Nothing is known yet. Open the guild bank: its log is read there."]
  local note = wrapped(main.body, "GameFontDisableSmall")
  note:SetPoint("BOTTOMLEFT", main.body, "BOTTOMLEFT", 2, 0)
  note:SetPoint("RIGHT", main.body, "RIGHT", -2, 0)

  -- the right-hand card: its heading is a menu
  local side = W.Card(f, "")
  HSQ.Help:Anchor("treasury.flowers.side", side)
  local function box()
    local fr = CreateFrame("Frame", nil, side.body)
    fr:SetAllPoints()
    return fr
  end
  local receivedBox, giversBox, fixesBox, officeBox = box(), box(), box(), box()
  local viewPick = W.Cycle(side, 190, { { value = "received", label = "What you received" }, { value = "givers", label = "Who gave it" } }, function(v)
    view = v
    f:Refresh()
  end)
  viewPick:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -7)
  HSQ.Help:Anchor("treasury.flowers.view", viewPick)

  -- what members received, with Say thanks for my own
  local got = W.RichList(receivedBox, 48)
  got.rightWidth = 46
  got.wrapLines = true
  got.emptyText = L["Nothing yet. What the guild hands you shows up here, with who supplied it."]
  got:SetPoint("TOPLEFT", receivedBox, "TOPLEFT", 0, 0)
  got:SetPoint("BOTTOMRIGHT", receivedBox, "BOTTOMRIGHT", 0, 40)
  local function thankable(h)
    return h ~= nil and W.IsMe(h.to) and not Flowers:HasThanked(h.to, h.key) and Flowers:ThankCount(h) > 0
  end
  local thank = W.Button(receivedBox, L["Say thanks"], 110, function()
    local h = chosen and Flowers:Handout(nil, chosen)
    if not thankable(h) then return end
    local e, why = Flowers:Thank(h.key)
    say(e, why, L["Thanks sent."])
    f:Refresh()
  end, "crimson")
  thank:SetPoint("BOTTOMRIGHT", receivedBox, "BOTTOMRIGHT", 0, 0)
  W.WidenToWords(thank)
  HSQ.Help:Anchor("treasury.flowers.thanks", thank)
  local thankHint = wrapped(receivedBox, "GameFontDisableSmall")
  thankHint:SetPoint("BOTTOMLEFT", receivedBox, "BOTTOMLEFT", 2, 0)
  thankHint:SetPoint("RIGHT", thank, "LEFT", -8, 0)
  thankHint:SetHeight(26)
  thankHint:SetJustifyV("MIDDLE")

  -- who gave one kind of item; officers correct it below the list
  local itemPick = W.Dropdown(giversBox, 200, { { value = 0, label = "Gold" } }, function(v)
    pick = v
    f:Refresh()
  end)
  itemPick:SetPoint("TOPLEFT", giversBox, "TOPLEFT", 0, 0)
  itemPick:SetPoint("RIGHT", giversBox, "RIGHT", 0, 0)
  local who = W.RichList(giversBox, 30)
  who.rightWidth = 70
  who.emptyText = L["Nobody is known to have supplied this yet."]
  local form = CreateFrame("Frame", nil, giversBox)
  form:SetPoint("BOTTOMLEFT", giversBox, "BOTTOMLEFT", 0, 0)
  form:SetPoint("BOTTOMRIGHT", giversBox, "BOTTOMRIGHT", 0, 0)
  form:SetHeight(72)
  local amountBox = W.EditBox(form, 64)
  amountBox:SetPoint("TOPRIGHT", form, "TOPRIGHT", 0, -16)
  amountBox:SetNumeric(true)
  amountBox:SetMaxLetters(6)
  W.Label(form, L["Amount"], amountBox)
  local nameBox = W.EditBox(form, 120)
  nameBox:SetPoint("TOPLEFT", form, "TOPLEFT", 0, -16)
  nameBox:SetPoint("RIGHT", amountBox, "LEFT", -8, 0)
  nameBox:SetMaxLetters(Util.NAME_MAX or 48)
  W.Label(form, L["Player"], nameBox)
  nameBox:SetScript("OnTabPressed", function() amountBox:SetFocus() end)
  amountBox:SetScript("OnTabPressed", function() nameBox:SetFocus() end)
  local function typedName()
    local n = HSQ.Members:Typed(nameBox:GetText())
    if n == nil then return nil end -- (two members share the name: the roster said so)
    if n == "" then HSQ:Print(L["Type a guild member's name."]) return nil end
    return n
  end
  local setBtn = W.Button(form, L["Set amount"], 100, function()
    local name = typedName()
    local amount = tonumber(amountBox:GetText() or "")
    if not name or pick == nil then return end
    if not amount then HSQ:Print(L["An amount is a whole number from 0 to 100000."]) return end
    local ok, why = Flowers:SetAmount(name, pick, amount)
    say(ok, why)
    if ok then amountBox:SetText("") end
    f:Refresh()
  end, "crimson")
  setBtn:SetPoint("BOTTOMRIGHT", form, "BOTTOMRIGHT", 0, 0)
  W.WidenToWords(setBtn)
  W.AttachHelp(setBtn, L["Set amount"], L["Adds this member to the list or changes what they gave. Your name and the time are kept with the correction."])
  HSQ.Help:Anchor("treasury.flowers.correct", setBtn)
  local removeBtn = W.Button(form, L["Remove"], 80, function()
    local name = typedName()
    if not name or pick == nil then return end
    local item = pick
    W.Confirm("HSQ_FLOWERS_REMOVE", string.format(L["Take %s off this list?"], name), function()
      local ok, why = Flowers:SetAmount(name, item, 0)
      say(ok, why)
      f:Refresh()
    end)
  end, "stone")
  removeBtn:SetPoint("RIGHT", setBtn, "LEFT", -6, 0)
  W.WidenToWords(removeBtn)

  -- the officers' corrections, newest first
  local fixes = W.RichList(fixesBox, 40)
  fixes.rightWidth = 54
  fixes.wrapLines = true
  fixes.emptyText = L["No corrections yet. Officers can add a giver, change an amount or take a line off."]
  fixes:SetPoint("TOPLEFT", fixesBox, "TOPLEFT", 0, 0)
  fixes:SetPoint("BOTTOMRIGHT", fixesBox, "BOTTOMRIGHT", 0, 12)

  -- the guild's two switches and the raid-night alert
  local seePick = W.Dropdown(officeBox, 220, { { value = "officers", label = "The receiver and officers" }, { value = "guild", label = "The whole guild" } }, function(v)
    say(Flowers:SetOpen(v == "guild"))
    f:Refresh()
  end)
  seePick:SetPoint("TOPLEFT", officeBox, "TOPLEFT", 0, -16)
  seePick:SetPoint("RIGHT", officeBox, "RIGHT", 0, 0)
  W.Label(officeBox, L["Who sees what a member received"], seePick)
  local alertOptions = {}
  for i, id in ipairs(Flowers.ALERTS) do
    local words = Flowers.ALERT_LABEL[id]
    alertOptions[i] = { value = id, label = words }
  end
  local alertPick = W.Dropdown(officeBox, 220, alertOptions, function(v)
    say(Flowers:SetAlert(v))
    f:Refresh()
  end)
  alertPick:SetPoint("TOPLEFT", seePick, "BOTTOMLEFT", 0, -24)
  alertPick:SetPoint("RIGHT", officeBox, "RIGHT", 0, 0)
  W.Label(officeBox, L["Raid-night alert"], alertPick)
  local send = W.Button(officeBox, L["Send tonight's flowers"], 190, function()
    local e, why = Flowers:Announce()
    say(e, why, L["The raid-night alert was sent to your raid."])
    f:Refresh()
  end, "crimson")
  send:SetPoint("BOTTOMLEFT", officeBox, "BOTTOMLEFT", 0, 0)
  W.WidenToWords(send)
  W.AttachHelp(send, L["Send tonight's flowers"], L["Shows everyone in your raid who supplied tonight's flasks and consumables. It is a notice inside Hearthsquare, never a chat line."])
  HSQ.Help:Anchor("treasury.flowers.alert", send)
  local preview = wrapped(officeBox)
  preview:SetPoint("TOPLEFT", alertPick, "BOTTOMLEFT", 2, -10)
  preview:SetPoint("RIGHT", officeBox, "RIGHT", -2, 0)
  preview:SetPoint("BOTTOM", send, "TOP", 0, 6)

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local leftW = math.floor((w - GAP) * 0.52)
    local rightW = w - leftW - GAP
    place(main, f, 0, top, leftW, h - top)
    place(side, f, leftW + GAP, top, rightW, h - top)
    viewPick:SetWidth(math.max(120, math.min(210, rightW - 20)))
    fitEmpty(list, leftW - 24)
    fitEmpty(got, rightW - 24)
    fitEmpty(who, rightW - 24)
    fitEmpty(fixes, rightW - 24)
  end
  f:SetScript("OnSizeChanged", layout)
  f.parts = { tiles = tiles, list = list, view = viewPick, received = got, givers = who, fixes = fixes,
    thank = thank, itemPick = itemPick, nameBox = nameBox, amountBox = amountBox, setBtn = setBtn, removeBtn = removeBtn,
    seePick = seePick, alertPick = alertPick, send = send, note = note, preview = preview, form = form }
  -- for the tests and for a notice that opens the tab on one view
  function f:SetView(v, item)
    view = v
    if item ~= nil then pick = item end
    self:Refresh()
  end

  local function goldAmount(copper) return Flowers.GoldText(copper) end
  local function plainAmount(n) return tostring(n) end

  function f:Refresh()
    local me = HSQ.Members.me
    local officer = Flowers:CanCorrect()
    local sees = HSQ.Permissions:Can("officer.view") and true or false
    local announcer = Flowers:CanAnnounce() and true or false
    local all = Flowers:CanSeeReceived(nil) and true or false
    if (view == "office" and not (officer or announcer)) or (view == "fixes" and not (officer or sees)) then view = "received" end
    local receivedWords = all and L["What members received"] or L["What you received"]
    local views = { { value = "received", label = receivedWords }, { value = "givers", label = "Who gave it" } }
    if officer or sees then views[#views + 1] = { value = "fixes", label = "Corrections" } end
    if officer or announcer then views[#views + 1] = { value = "office", label = "Officer tools" } end
    viewPick:SetOptions(views)
    viewPick:SetValue(view)
    receivedBox:SetShown(view == "received")
    giversBox:SetShown(view == "givers")
    fixesBox:SetShown(view == "fixes")
    officeBox:SetShown(view == "office")
    layout()

    -- the left card: gold, then a row per kind of item
    local lines, gold = Flowers:Lines(), Flowers:Gold()
    local givers, mineItems = {}, 0
    for _, line in ipairs(lines) do
      for _, g in ipairs(line.givers) do
        givers[g.name] = true
        if g.name == me then mineItems = mineItems + g.n end
      end
    end
    local goldTotal, mineGold = 0, 0
    for _, g in ipairs(gold) do
      givers[g.name] = true
      goldTotal = goldTotal + g.n
      if g.name == me then mineGold = g.n end
    end
    local giverCount = 0
    for _ in pairs(givers) do giverCount = giverCount + 1 end
    if pick == nil then pick = lines[1] and lines[1].id or 0 end

    local rows = {}
    if #gold > 0 then
      local shown = {}
      for i, g in ipairs(gold) do shown[i] = { name = g.name, n = math.floor(g.n / 10000), detail = Flowers.GoldText(g.n) } end
      local names = Flowers:NamesText(shown, 4, "g")
      rows[#rows + 1] = { icon = icon("coins", "INV_Misc_Coin_01"), title = L["Gold"], line = names, right = Flowers.GoldText(goldTotal),
        selected = pick == 0, tooltip = { title = L["Gold"], body = names .. "\n" .. L["What members put into the guild bank, less what they took out, over the last 30 days."] },
        onClick = function() pick = 0; view = "givers"; f:Refresh() end }
    end
    for _, line in ipairs(lines) do
      local id = line.id
      local name = Flowers.ItemName(id)
      local names = Flowers:NamesText(line.givers, 4)
      local under = line.material and (L["Materials"] .. DOT .. names) or names
      rows[#rows + 1] = { icon = itemIcon(id), title = name, line = under, right = tostring(line.total), selected = pick == id,
        tooltip = { title = name, body = names .. "\n" .. L["From the guild bank's log and the officers' corrections. The log keeps only its last lines: an officer can add what is missing."] },
        onClick = function() pick = id; view = "givers"; f:Refresh() end }
    end
    list:SetData(rows)
    fitEmpty(list)
    local hiddenMe = me ~= nil and not Flowers:Named(me)
    note:SetText(hiddenMe and L["You give as a guildmate: your name is not shown. Change it under Settings, Privacy."] or "")
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", main.body, "TOPLEFT", 0, 0)
    list:SetPoint("BOTTOMRIGHT", main.body, "BOTTOMRIGHT", 0, hiddenMe and 40 or 12)

    -- the tiles
    local thanks = me and Flowers:ThanksOf(me) or 0
    tiles[1]:Set(thanks)
    tiles[1].tipTitle = L["Thanks to you"]
    tiles[1].tipBody = L["How often a guildmate said thanks for something you supplied, made or helped with."]
    tiles[2]:Set(mineItems)
    tiles[2].tipTitle = L["Supplied by you"]
    tiles[2].tipBody = L["Items you put into the guild bank in the last 30 days, as its log shows them."]
      .. (mineGold > 0 and ("\n" .. L["Gold"] .. ": " .. Flowers.GoldText(mineGold)) or "")
    tiles[3]:Set(giverCount)
    tiles[3].tipTitle = L["Givers"]
    tiles[3].tipBody = L["Members who supplied items or gold in the last 30 days."]
    local mineGot, since = 0, Util.Now() - Flowers.STOCK_DAYS * 86400
    local received = Flowers:Received(nil, 80)
    for _, h in ipairs(me and Flowers:Received(me, 200) or {}) do if h.t >= since then mineGot = mineGot + 1 end end
    tiles[4]:Set(mineGot)
    tiles[4].tipTitle = L["Handed to you"]
    tiles[4].tipBody = L["How often the guild handed you something in the last 30 days: raid supplies, bank requests, store orders and help with your orders."]

    -- what members received
    if view == "received" then
      if chosen and not Flowers:Handout(nil, chosen) then chosen = nil end
      if not chosen then
        for _, h in ipairs(received) do if thankable(h) then chosen = h.key break end end
      end
      rows = {}
      for _, h in ipairs(received) do
        local mine = W.IsMe(h.to)
        local what, from = Flowers:WhatText(h), Flowers:GiversText(h)
        local head = mine and what or (h.to .. ": " .. what)
        local thanked = Flowers:HasThanked(h.to, h.key)
        local tip = from .. "\n" .. W.When(h.t) .. (thanked and ("\n" .. L["Thanks were said for this."]) or "")
        local key = h.key
        local row = { icon = handoutIcon(h), title = head, line = from, right = date("%d %b", h.t),
          selected = mine and chosen == key, tooltip = { title = head, body = tip } }
        if mine then row.onClick = function() chosen = key; f:Refresh() end end
        rows[#rows + 1] = row
      end
      got:SetData(rows)
      fitEmpty(got)
      local h = chosen and Flowers:Handout(nil, chosen)
      local can = thankable(h)
      thank:SetEnabled(can)
      if can then
        thankHint:SetText(Util.Plural(Flowers:ThankCount(h), L["Your thanks reach 1 guildmate."], L["Your thanks reach %d guildmates."]))
      elseif h and Flowers:HasThanked(h.to, h.key) then
        thankHint:SetText(L["You said thanks for this."])
      elseif h then
        thankHint:SetText(L["There is nobody to thank for this one."])
      else
        thankHint:SetText(#rows > 0 and all and L["Pick something you received to say thanks."] or "")
      end
    end

    -- who gave one kind of item
    if view == "givers" then
      local options, seen = { { value = 0, label = "Gold" } }, { [0] = true }
      local function option(id)
        if seen[id] then return end
        seen[id] = true
        local words = Flowers.ItemName(id)
        options[#options + 1] = { value = id, label = words, sort = words }
      end
      for _, line in ipairs(lines) do option(line.id) end
      if pick ~= nil then option(pick) end
      if officer then
        -- an officer may start a line for anything on the raid checklist
        local D = HSQ.SupplyData
        local extra = {}
        for id in pairs(D and D.ITEMS or {}) do if not seen[id] and D.Live(id) then extra[#extra + 1] = id end end
        for id in pairs(D and D.MATERIALS or {}) do if not seen[id] and not (D.ITEMS and D.ITEMS[id]) then extra[#extra + 1] = id end end
        local first = #options + 1
        for _, id in ipairs(extra) do option(id) end
        local tail = {}
        for i = #options, first, -1 do tail[#tail + 1] = table.remove(options, i) end
        table.sort(tail, function(a, b)
          if a.sort ~= b.sort then return a.sort < b.sort end
          return a.value < b.value
        end)
        for _, o in ipairs(tail) do options[#options + 1] = o end
      end
      itemPick:SetOptions(options)
      itemPick:SetValue(pick)
      local onPick
      if officer then
        onPick = function(name, n)
          nameBox:SetText(name)
          amountBox:SetText(tostring(pick == 0 and math.floor(n / 10000) or n))
        end
      end
      if pick == 0 then
        who:SetData(giverRows(gold, goldAmount, onPick))
      else
        who:SetData(giverRows(Flowers:GiversOf(pick), plainAmount, onPick))
      end
      fitEmpty(who)
      form:SetShown(officer)
      who:ClearAllPoints()
      who:SetPoint("TOPLEFT", itemPick, "BOTTOMLEFT", 0, -6)
      who:SetPoint("BOTTOMRIGHT", giversBox, "BOTTOMRIGHT", 0, officer and 80 or 12)
      if amountBox.label then amountBox.label:SetText(pick == 0 and L["Gold"] or L["Amount"]) end
    end

    -- the corrections
    if view == "fixes" then
      rows = {}
      for _, x in ipairs(Flowers:Corrections(60)) do
        local what = x.i == 0 and L["Gold"] or Flowers.ItemName(x.i)
        local whom = Flowers:Named(x.m) and x.m or L["A guildmate"]
        local change = (x.n > 0 and "+" or "") .. x.n .. (x.i == 0 and "g" or "")
        local head = whom .. ": " .. what
        local under = string.format(L["By %s"], x.by) .. DOT .. W.When(x.t)
        rows[#rows + 1] = { icon = x.i == 0 and icon("coins", "INV_Misc_Coin_01") or itemIcon(x.i), title = head, line = under,
          right = change, tooltip = { title = head, body = change .. "\n" .. under } }
      end
      fixes:SetData(rows)
      fitEmpty(fixes)
    end

    -- the switches and the alert
    if view == "office" then
      local cfg = Flowers:Config()
      seePick:SetValue(cfg.open and "guild" or "officers")
      alertPick:SetValue(cfg.alert)
      seePick:SetShown(officer)
      alertPick:SetShown(officer)
      if seePick.label then seePick.label:SetShown(officer) end
      if alertPick.label then alertPick.label:SetShown(officer) end
      send:SetEnabled(announcer and cfg.alert ~= "off")
      local items = Flowers:TonightItems()
      local suppliers, mats = Flowers:SuppliersOf(items)
      local text = Flowers:NightText({ givers = suppliers, mats = mats })
      if cfg.alert == "off" then
        text = L["The raid-night alert is switched off."]
      elseif #items == 0 then
        text = L["Nothing to announce: there is no supply plan and nothing was handed out today."]
      elseif text == "" then
        text = L["Nobody is known to have supplied tonight's items yet. Open the guild bank so its log is read."]
      end
      preview:SetText(text)
    end
  end

  HSQ:On("PRIVACY_CHANGED", function() if f:IsVisible() then f:Refresh() end end)
  HSQ:On("ATLAS_NAMES", function() if f:IsVisible() then f:Refresh() end end)
end

---------------------------------------------------------------------------
-- The Providers board of the Hall of Legends
---------------------------------------------------------------------------
function Tab.Providers(f, hall)
  local period, sort = "week", "items"
  local periodPick = W.Cycle(f, 150, { { value = "week", label = "This week" }, { value = "month", label = "This month" },
    { value = "ever", label = "All time" } }, function(v)
    period = v
    f:Refresh()
  end)
  HSQ.Help:Anchor("heroes.providers.period", periodPick)
  local sortPick = W.Cycle(f, 180, { { value = "items", label = "By items supplied" }, { value = "thanks", label = "By thanks" } }, function(v)
    sort = v
    f:Refresh()
  end)
  HSQ.Help:Anchor("heroes.providers.sort", sortPick)
  local tiles = {
    W.StatTile(f, icon("people", "INV_Misc_GroupLooking"), L["Providers"]),
    W.StatTile(f, icon("crate", "INV_Crate_01"), L["Items supplied"]),
    W.StatTile(f, icon("handshake", "INV_Misc_Flower_02"), L["Thanks"]),
  }
  HSQ.Help:Anchor("heroes.providers.tiles", tiles[1], tiles[3])
  local card = W.Card(f, L["Providers"])
  HSQ.Help:Anchor("heroes.providers.board", card)
  local list = W.RichList(card.body, 40)
  list.rightWidth = 120
  list.emptyText = L["Nobody yet. Whoever supplies the guild bank, fills an order or helps with a contract is honored here."]
  local note = wrapped(card.body, "GameFontDisableSmall")
  note:SetPoint("BOTTOMLEFT", card.body, "BOTTOMLEFT", 2, 0)
  note:SetPoint("RIGHT", card.body, "RIGHT", -2, 0)

  local function layout()
    local w, h = size(f)
    if not w then return end
    if hall and hall.fit then hall.fit() end
    periodPick:ClearAllPoints()
    periodPick:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    sortPick:ClearAllPoints()
    sortPick:SetPoint("LEFT", periodPick, "RIGHT", GAP, 0)
    local top = 24 + GAP
    W.LayoutTiles(f, tiles, GAP, top)
    top = top + TILE_H + GAP
    place(card, f, 0, top, w, h - top)
    fitEmpty(list, w - 24)
  end
  f:SetScript("OnSizeChanged", layout)
  f.parts = { period = periodPick, sort = sortPick, tiles = tiles, list = list, note = note }
  function f:SetBoard(newPeriod, newSort)
    period, sort = newPeriod or period, newSort or sort
    self:Refresh()
  end

  function f:Refresh()
    layout()
    periodPick:SetValue(period)
    sortPick:SetValue(sort)
    local board, hidden = Flowers:Board(period, sort)
    local items, thanks = 0, 0
    local rows = {}
    for i, r in ipairs(board) do
      items, thanks = items + r.items, thanks + r.thanks
      local name = r.name
      local parts = {}
      local gave = Util.Plural(r.items, L["1 item"], L["%d items"])
      local thanked = r.thanks > 0 and Util.Plural(r.thanks, L["Thanked 1 time"], L["Thanked %d times"]) or nil
      if sort == "thanks" then
        if r.items > 0 then parts[#parts + 1] = gave end
      elseif thanked then
        parts[#parts + 1] = thanked
      end
      if r.kinds > 1 then parts[#parts + 1] = string.format(L["%d kinds of item"], r.kinds) end
      if r.orders > 0 then parts[#parts + 1] = Util.Plural(r.orders, L["1 crafting order filled"], L["%d crafting orders filled"]) end
      if r.contracts > 0 then parts[#parts + 1] = Util.Plural(r.contracts, L["1 contract helped"], L["%d contracts helped"]) end
      local head = i .. ". " .. name
      local under = table.concat(parts, DOT)
      local big
      if sort == "thanks" then big = thanked or "" else big = r.items > 0 and gave or "" end
      rows[#rows + 1] = person({ title = head, line = under, right = big, member = name,
        onClick = function() if HSQ.MemberCard and HSQ.MemberCard.Show then HSQ.MemberCard:Show(name) end end }, name)
    end
    list:SetData(rows)
    fitEmpty(list)
    tiles[1]:Set(#board)
    tiles[2]:Set(items)
    tiles[3]:Set(thanks)
    local hid = (hidden or 0) > 0
    note:SetText(hid and Util.Plural(hidden, L["1 member gives as a guildmate and is not listed."], L["%d members give as a guildmate and are not listed."]) or "")
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", card.body, "TOPLEFT", 0, 0)
    list:SetPoint("BOTTOMRIGHT", card.body, "BOTTOMRIGHT", 0, hid and 28 or 12)
  end
end
