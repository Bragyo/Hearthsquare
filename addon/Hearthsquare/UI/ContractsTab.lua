-- Barracks > Contracts: the guild's requests board. Post what you need help with
-- ("Scholomance run") and the Crowns you offer, guildmates take it, the poster
-- confirms, and an officer pays the Crowns.
-- Built from the shared page parts: stat tiles on top, the requests as rich rows,
-- the picked request with only the actions that apply to it, and a form to post
-- one. layout() runs again whenever the window is resized.
local _, HSQ = ...
local W, L, Util, Theme = HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.Theme
local Contracts = HSQ.Contracts

local GAP, TILE_H = 10, 52
local FORM_H = 166          -- the "Post a request" card
local HELPER_H = 36         -- a row in the helpers list
local WEEK = 7 * 86400
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"
local QUESTION = ICONS .. "INV_Misc_QuestionMark"

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or (ICONS .. fallback)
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

-- Long "nothing here" notes wrap inside their list instead of running past the card.
local function fitEmpty(list, width)
  if not list.empty then return end
  if type(width) ~= "number" then width = list:GetWidth() end
  if type(width) ~= "number" then return end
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

-- Tab moves through a form's boxes in order.
local function tabOrder(...)
  local boxes = { ... }
  for i, box in ipairs(boxes) do
    local nextBox = boxes[i % #boxes + 1]
    box:SetScript("OnTabPressed", function() nextBox:SetFocus() end)
  end
end

-- "Label: value" with the label in the page's heading color.
local function fact(label, value)
  return Theme:PageHex("heading") .. label .. ":|r " .. tostring(value)
end

-- Buttons along the bottom of a card: only the ones that apply are shown, left to right.
-- Each entry is { button, width, shown }.
local function lineUp(parent, buttons)
  local x = 0
  for _, b in ipairs(buttons) do
    b[1]:SetShown(b[3] and true or false)
    if b[3] then
      b[1]:ClearAllPoints()
      b[1]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", x, 0)
      x = x + b[2] + 6
    end
  end
end

-- A row about a guild member: class icon and class-colored name. Clicking opens their page.
local function person(row, name)
  local m = name and HSQ.Members:Get(name)
  if m then row.member = name end -- pointing at the row shows their hover card
  local class = m and m.class
  local MC = HSQ.MemberCard
  if class then
    row.setIcon = function(tex) MC.ClassIcon(tex, class) end
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then row.color = { c.r, c.g, c.b } end
  else
    row.icon = icon("people", "INV_Misc_GroupNeedMore")
  end
  if m and not row.onClick then row.onClick = function() MC:Show(name) end end
  return row
end

-- A picture for each kind of help.
local function kindIcon(cat)
  if cat == "dungeon" then return icon("dungeon", "INV_Misc_Key_13") end
  if cat == "quest" then return icon("map", "INV_Misc_Map_01") end
  if cat == "attune" then return icon("key", "INV_Misc_Key_03") end
  return icon("handshake", "INV_Misc_GroupNeedMore")
end

local function kindName(cat) return L[Contracts.CATEGORY_LABEL[cat] or cat or "?"] end

-- The picked thing at the top of a details card: its picture, a name that may
-- wrap over three lines, and wrapped lines of facts below it. (The kit has no
-- such part; Artisan's Row uses the same one for crafting orders.)
local function detail(body)
  local d = { bottom = 0 }
  d.icon = body:CreateTexture(nil, "ARTWORK")
  d.icon:SetSize(32, 32)
  d.icon:SetPoint("TOPLEFT", 0, 0)
  d.name = W.Text(body, "", "GameFontNormal")
  d.name:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 8, 0)
  d.name:SetWidth(160)
  d.name:SetWordWrap(true)
  d.name:SetJustifyV("TOP")
  if d.name.SetMaxLines then d.name:SetMaxLines(3) end
  d.info = wrapped(body)
  -- the facts start under the picture, or under the name when it is taller
  function d:Place()
    local h = self.name:GetStringHeight()
    if type(h) ~= "number" then h = 16 end
    self.info:ClearAllPoints()
    self.info:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(math.max(32, h) + 8))
    self.info:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, self.bottom)
  end
  function d:Width(w)
    self.name:SetWidth(math.max(40, w - 40))
    self:Place()
  end
  function d:Set(tex, name, lines, bottom)
    self.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    self.icon:SetTexture(tex or QUESTION)
    self.name:SetText(name or "")
    if HSQ.Skin then self.name:SetTextColor(HSQ.Skin:Color(body, "accent")) else self.name:SetTextColor(Theme:Color("accent")) end
    self.info:SetText(type(lines) == "table" and table.concat(lines, "\n") or (lines or ""))
    self.bottom = bottom or 0
    self:Place()
  end
  d:Place()
  return d
end

---------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------
local STATES = {
  { value = "any", label = "Any state" }, { value = "open", label = "Open" }, { value = "done", label = "Done, unpaid" },
  { value = "paid", label = "Paid" }, { value = "mine", label = "Your requests" }, { value = "helping", label = "You are helping" },
}

local function contractsTab(f)
  local selectedId, selected          -- the picked request (the first until another is clicked)
  local showKind, showState = "all", "any"
  local cat = "dungeon"               -- the kind of help chosen in the form
  local bodyH = 0                     -- the height inside the details card (set by layout)
  local flagged                       -- why the picked payout deserves a second look (officers)

  local tiles = {
    W.StatTile(f, icon("scroll", "INV_Scroll_03"), L["Open requests"]),
    W.StatTile(f, icon("quill", "INV_Misc_Note_01"), L["Your requests"]),
    W.StatTile(f, icon("crowncoin", "INV_Misc_Coin_02"), L["Crowns on offer"]),
    W.StatTile(f, icon("check", "INV_Misc_Coin_04"), L["Done this week"]),
  }

  HSQ.Help:Anchor("barracks.contracts.tiles", tiles[1], tiles[4])

  -- the board, with a filter for the kind of help and one for the state
  local card = W.Card(f, L["Requests"])
  HSQ.Help:Anchor("barracks.contracts.list", card)
  local kinds = { { value = "all", label = "All kinds" } }
  local formKinds = {}
  for _, c in ipairs(Contracts.CATEGORIES) do
    kinds[#kinds + 1] = { value = c, label = Contracts.CATEGORY_LABEL[c] }
    formKinds[#formKinds + 1] = { value = c, label = Contracts.CATEGORY_LABEL[c] }
  end
  local kindPick = W.Cycle(card.body, 140, kinds, function(v) showKind = v; f:Refresh() end)
  kindPick:SetPoint("TOPLEFT", 0, 0)
  local statePick = W.Cycle(card.body, 140, STATES, function(v) showState = v; f:Refresh() end)
  statePick:SetPoint("TOPLEFT", kindPick, "TOPRIGHT", 8, 0)
  local list = W.RichList(card.body, 40)
  list.rightWidth = 96
  list:SetPoint("TOPLEFT", card.body, "TOPLEFT", 0, -32)
  list:SetPoint("BOTTOMRIGHT", card.body, "BOTTOMRIGHT", 0, 12)

  -- the picked request
  local details = W.Card(f, L["Details"])
  HSQ.Help:Anchor("barracks.contracts.details", details)
  local db = details.body
  local pick = detail(db)
  local helpers = W.RichList(db, HELPER_H)
  helpers.rightWidth = 80
  W.Label(db, L["Helpers"], helpers)
  local take = W.Button(db, L["Take it"], 100, function() if selected then Contracts:Accept(selected.id) end end, "crimson")
  HSQ.Help:Anchor("barracks.contracts.take", take)
  local done = W.Button(db, L["Done, thanks"], 130, function()
    if not selected or selected.by ~= HSQ.Members.me then HSQ:Print(L["Pick one of your own contracts."]) return end
    local names = {}
    for n in pairs(selected.accepted) do names[#names + 1] = n end
    if #names == 0 then HSQ:Print(L["Nobody has taken this contract yet."]) return end
    Contracts:Complete(selected.id, names)
  end, "crimson")
  W.AttachHelp(done, L["Done, thanks"], L["Confirms the helpers did it. Do this while you're still grouped: Hearthsquare notes that you were together."])
  local pay = W.Button(db, L["Pay Crowns"], 120, function()
    local c = selected
    if not (c and c.status == "done") then return end
    if flagged then
      W.Confirm("HSQ_CONTRACTPAY", string.format(L["Check first: %s. Pay it anyway?"], flagged), function() Contracts:Pay(c, false) end)
    else
      Contracts:Pay(c, false)
    end
  end, "crimson")
  -- an officer who will not pay a finished request closes it instead: nobody
  -- is paid and the bounty goes back (version 1.1.0)
  local decline = W.Button(db, L["Decline"], 90, function()
    local c = selected
    if not (c and c.status == "done") then return end
    W.Confirm("HSQ_CONTRACTDECLINE", L["Decline this request? Nobody is paid and the bounty goes back to its poster. This cannot be undone."], function()
      local ok, why = Contracts:Decline(c, false)
      if not ok then HSQ:Print(L["Couldn't save: "] .. tostring(why or "?")) end
    end)
  end, "stone")
  local cancel = W.Button(db, L["Cancel"], 90, function()
    local c = selected
    if not (c and c.by == HSQ.Members.me) then return end
    -- a paid or cancelled request is settled
    if c.status ~= "open" and c.status ~= "done" then return end
    W.Confirm("HSQ_CONTRACTCANCEL", L["Cancel this request?"], function() Contracts:Cancel(c.id) end)
  end, "stone")

  -- post a request
  local form = W.Card(f, L["Post a request"])
  HSQ.Help:Anchor("barracks.contracts.form", form)
  local fb = form.body
  local whatBox = W.EditBox(fb, 200)
  whatBox:SetPoint("TOPLEFT", 0, -16)
  whatBox:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  if whatBox.SetMaxBytes then whatBox:SetMaxBytes(80) end -- the guild's records take 80
  W.Label(fb, L["What do you need help with?"], whatBox)
  local bountyBox = W.EditBox(fb, 90)
  bountyBox:SetNumeric(true)
  bountyBox:SetMaxLetters(5)
  bountyBox:SetPoint("TOPRIGHT", whatBox, "BOTTOMRIGHT", 0, -25)
  W.Label(fb, L["Crowns offered"], bountyBox)
  -- From version 1.1.0 on a bounty has a ceiling (what the guild pays for
  -- that kind of help), and a bounty nobody takes goes back after 30 days.
  local function bountyMax() return Contracts.BountyMax and Contracts.BountyMax(cat, false) or nil end
  local function fitBounty()
    local most, n = bountyMax(), tonumber(bountyBox:GetText() or "")
    if most and n and n > most then bountyBox:SetText(tostring(most)) end
  end
  bountyBox:HookScript("OnTextChanged", function(_, typed) if typed then fitBounty() end end)
  W.AttachHelp(bountyBox, function()
    local body = L["Your own Crowns, shared between the helpers on top of the guild's reward. They are set aside until the job is done."]
    local most = bountyMax()
    if most then
      body = body .. "\n" .. string.format(L["At most %s here: as much again as the guild pays."], HSQ.Crowns.Text(most))
        .. "\n" .. string.format(L["If nobody takes the request in %d days, the bounty goes back to you."], math.floor(HSQ.Crowns.BOUNTY_LIFE / 86400))
    end
    return L["Crowns offered"], body
  end)
  local kindBtn = W.Cycle(fb, 140, formKinds, function(v) cat = v; fitBounty() end)
  kindBtn:SetPoint("TOPLEFT", whatBox, "BOTTOMLEFT", 0, -24)
  kindBtn:SetPoint("RIGHT", bountyBox, "LEFT", -8, 0)
  W.Label(fb, L["Kind of help"], kindBtn)
  tabOrder(whatBox, bountyBox)
  local post = W.Button(fb, L["Post request"], 120, function()
    local title = Util.Trim(whatBox:GetText() or "")
    if title == "" then HSQ:Print(L["Say what you need help with first."]) return end
    local e, why = Contracts:Post(title, cat, nil, tonumber(bountyBox:GetText() or "") or 0)
    if not e then HSQ:Print(L["Couldn't post: "] .. tostring(why or "?")) return end
    whatBox:SetText("")
    bountyBox:SetText("")
    -- show the new request, whatever the filters were
    if type(e) == "table" and type(e.d) == "table" then selectedId = e.d.id end
    showKind, showState = "all", "any"
    kindPick:SetValue(showKind)
    statePick:SetValue(showState)
    f:Refresh()
  end, "crimson")
  post:SetPoint("BOTTOMLEFT", 0, 0)
  -- what you can offer, beside the button (over two lines on a narrow card)
  local spare = W.Text(fb, "", "GameFontDisableSmall")
  spare:SetPoint("LEFT", post, "RIGHT", 8, 0)
  if W.Hall() then spare:SetWidth(170) else spare:SetPoint("RIGHT", fb, "RIGHT", 0, 0) end
  spare:SetWordWrap(true)
  if spare.SetMaxLines then spare:SetMaxLines(2) end

  local function layout()
    local w, h = size(f)
    if not w then return end
    -- small windows give the tiles' room to the cards
    local tilesOn = h >= 430
    for _, t in ipairs(tiles) do t:SetShown(tilesOn) end
    local top = 0
    if tilesOn then
      W.LayoutTiles(f, tiles, GAP, 0)
      top = TILE_H + GAP
    end
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.54)
    local x, rightW = leftW + GAP, w - leftW - GAP
    local formH = math.min(FORM_H, rest)
    place(card, f, 0, top, leftW, rest)
    place(details, f, x, top, rightW, rest - formH - GAP)
    place(form, f, x, top + rest - formH, rightW, formH)
    local half = math.floor((leftW - 24 - 8) / 2)
    kindPick:SetWidth(math.max(60, half))
    statePick:SetWidth(math.max(60, leftW - 24 - 8 - half))
    pick:Width(rightW - 24)
    fitEmpty(list, leftW - 24)
    bodyH = rest - formH - GAP - 46
  end
  -- The picked request and what applies to it now. Runs again when the window is
  -- resized, because the helpers are rows only while the card has room for them.
  local view = {}
  local function paint()
    local picked, me, can = view.picked, view.me, view.can
    local c = picked and picked.job
    flagged = nil
    if not c then
      pick:Set(icon("scroll", "INV_Scroll_03"), L["How requests work"],
        L["Post what you need help with and the Crowns you offer. Guildmates take the request, you confirm when it is done, and an officer pays the helpers: the guild's reward plus your bounty."])
      helpers:Hide()
      helpers.label:Hide()
      lineUp(db, { { take, 100, false }, { done, 130, false }, { pay, 120, false }, { decline, 90, false }, { cancel, 90, false } })
      return
    end
    local isOpen, isMine = c.status == "open", c.by == me
    local base, bounty = picked.base, c.bounty or 0
    local people = isOpen and picked.takers or (c.helpers or {})
    local declined = c.status == "declined" -- nobody is paid for it
    local lines = {
      fact(L["Posted by"], c.by .. DOT .. W.When(c.t)),
      fact(L["Kind of help"], kindName(c.cat)),
    }
    if not declined then lines[#lines + 1] = fact(L["Reward"], string.format(L["Guild reward %d + bounty %d"], base, bounty)) end
    lines[#lines + 1] = fact(L["Status"], picked.status)

    -- the helpers as rows when the card has room, as a line of names otherwise
    local fit = math.floor((bodyH - 150 - 32 - 32) / HELPER_H)
    local listed = #people > 0 and fit >= 1
    local listH = listed and (math.min(#people, fit, 5) * HELPER_H + 4) or 0
    helpers:SetShown(listed)
    helpers.label:SetShown(listed)
    if listed then
      -- each helper gets the guild's reward and an even share of the bounty
      local each = base + math.floor(bounty / #people)
      local hrows = {}
      for _, n in ipairs(people) do
        hrows[#hrows + 1] = person({ title = n, line = isOpen and L["Offered to help"] or L["Helped"],
          right = declined and "" or HSQ.Util.Plural(each, L["1 Crown"], L["%d Crowns"]) }, n)
      end
      helpers:ClearAllPoints()
      helpers:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, 44)
      helpers:SetPoint("RIGHT", db, "RIGHT", 0, 0)
      helpers:SetHeight(listH)
      helpers:SetData(hrows)
    elseif not isOpen and #people > 0 then
      lines[#lines + 1] = fact(L["Helpers"], table.concat(people, ", "))
    end

    if isOpen and isMine then
      if #people == 0 then
        lines[#lines + 1] = L["Nobody has taken this request yet."]
      elseif bodyH >= 200 then -- (on small windows the button's hover text says it)
        lines[#lines + 1] = L["Confirms the helpers did it. Do this while you're still grouped: Hearthsquare notes that you were together."]
      end
      if picked.lapse then lines[#lines + 1] = picked.lapse end
    elseif isOpen and c.accepted[me] then
      lines[#lines + 1] = L["You took this request. Help them out, then they confirm it."]
    elseif isOpen then
      lines[#lines + 1] = L["Take it to offer your help. They confirm when it is done, and an officer pays the Crowns."]
      if picked.lapse and bodyH >= 200 then lines[#lines + 1] = picked.lapse end
    elseif c.status == "declined" then
      lines[#lines + 1] = L["An officer declined this request. Nobody was paid and the bounty went back to its poster."]
    elseif c.status == "done" and can then
      if view.flags then
        flagged = view.flags
        lines[#lines + 1] = fact(L["Check first"], flagged)
      end
    elseif c.status == "done" then
      lines[#lines + 1] = L["Waiting for an officer to pay the helpers."]
    end

    pick:Set(kindIcon(c.cat), c.title, lines, listed and (44 + listH + 22) or 32)
    lineUp(db, {
      { take, 100, isOpen and not isMine and not c.accepted[me] },
      { done, 130, isOpen and isMine },
      { pay, 120, c.status == "done" and can },
      { decline, 90, c.status == "done" and can and view.decline },
      { cancel, 90, isOpen and isMine },
    })
    done:SetEnabled(#people > 0)
  end
  f:SetScript("OnSizeChanged", function() layout(); paint() end)

  function f:Refresh()
    layout()
    local me = HSQ.Members.me
    local can = HSQ.Permissions:Can("store.manage") and true or false
    local cfg = HSQ.Crowns:Config()
    local guildPay = type(cfg.contract) == "table" and cfg.contract or {}
    local now = Util.Now()
    local all = Contracts:All()

    local function matches(c)
      if showKind ~= "all" and c.cat ~= showKind then return false end
      if showState == "mine" then return c.by == me end
      if showState == "helping" then return c.accepted[me] and true or false end
      return showState == "any" or c.status == showState
    end

    -- the numbers on top count every request, whatever the filters show
    local open, mine, offer, week, any = 0, 0, 0, 0, false
    for _, c in ipairs(all) do
      if c.status ~= "cancelled" then
        any = true
        if c.status == "open" then
          open = open + 1
          offer = offer + (tonumber(guildPay[c.cat]) or 0) + (c.bounty or 0)
        end
        if c.by == me and c.status ~= "paid" and c.status ~= "declined" then mine = mine + 1 end
        if c.doneAt and c.status ~= "declined" and now - c.doneAt < WEEK then week = week + 1 end
      end
    end

    local rows, picked = {}, nil
    local function add(c)
      local names = {}
      for n in pairs(c.accepted) do names[#names + 1] = n end
      table.sort(names)
      local long, short
      if c.status == "open" then
        long = #names > 0 and (L["taken by "] .. table.concat(names, ", ")) or L["open"]
        short = #names > 0 and L["taken"] or L["open"]
      elseif c.status == "done" then
        long, short = L["done, unpaid"], L["done, unpaid"]
      elseif c.status == "declined" then
        long, short = L["declined"], L["declined"]
      else
        long, short = L["paid"], L["paid"]
      end
      local base, bounty = tonumber(guildPay[c.cat]) or 0, c.bounty or 0
      -- the bounty's 30 days (version 1.1.0): when it goes back, or that it did
      local lapse
      if c.status == "open" and c.bountyExpired then
        lapse = string.format(L["Nobody took this in %d days, so the bounty went back to its poster."], math.floor(HSQ.Crowns.BOUNTY_LIFE / 86400))
      elseif c.status == "open" and bounty > 0 and c.bountyFreeAt then
        lapse = string.format(L["If nobody takes it by %s, the bounty goes back to its poster."], date("%d %b", c.bountyFreeAt))
      end
      local tip = string.format(L["Guild reward %d + bounty %d"], base, bounty)
      local row = {
        job = c, takers = names, status = long, base = base, lapse = lapse,
        icon = kindIcon(c.cat), title = c.title,
        line = c.by .. DOT .. kindName(c.cat) .. DOT .. date("%d %b", c.t),
        right = c.status == "declined" and short or (HSQ.Util.Plural(base + bounty, L["1 Crown"], L["%d Crowns"]) .. "\n" .. short),
        tooltip = { title = c.title, body = (c.status == "declined" and short) or (lapse and (tip .. "\n" .. lapse)) or tip },
        onClick = function() selectedId = c.id; f:Refresh() end,
      }
      if c.id == selectedId then picked = row end
      rows[#rows + 1] = row
    end
    -- the ones still to do first, then the finished ones (cancelled requests are not shown)
    for _, c in ipairs(all) do if (c.status == "open" or c.status == "done") and matches(c) then add(c) end end
    for _, c in ipairs(all) do if (c.status == "paid" or c.status == "declined") and matches(c) then add(c) end end
    picked = picked or rows[1]
    selected = picked and picked.job or nil
    selectedId = selected and selected.id or nil
    if picked then picked.selected = true end
    list.emptyText = any and L["No request matches these filters."] or L["No contracts. Post one when you need a hand."]
    list:SetData(rows)
    fitEmpty(list)

    tiles[1]:Set(open)
    tiles[2]:Set(mine)
    tiles[3]:Set(offer)
    tiles[4]:Set(week)
    spare:SetText(HSQ.Util.Plural(me and HSQ.Crowns:Available(me) or 0,
      L["You have 1 Crown to spend."], L["You have %d Crowns to spend."]))

    -- officers: what the to-do list flags about a payout, shown before paying
    local flags
    if selected and selected.status == "done" and can then
      flags = {}
      if not selected.grouped then flags[#flags + 1] = L["not grouped when confirmed"] end
      local limit = tonumber(cfg.pairLimit) or 3
      for _, h in ipairs(selected.helpers or {}) do
        if Contracts:PairCount(selected.by, h) > limit then
          flags[#flags + 1] = string.format(L["%s and %s reward each other often"], selected.by, h)
        end
      end
    end
    view.picked, view.me, view.can = picked, me, can
    view.decline = HSQ.Crowns.NewRules and HSQ.Crowns.NewRules() or false -- (declining a finished request: version 1.1.0)
    view.flags = flags and #flags > 0 and table.concat(flags, "; ") or nil
    paint()
  end
end

HSQ.BarracksTabs = HSQ.BarracksTabs or {}
table.insert(HSQ.BarracksTabs, { key = "contracts", label = "Contracts", build = contractsTab })
