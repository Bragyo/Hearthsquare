-- Officers' Quarters: what needs doing (trials, loot disputes, bank requests,
-- store orders, payouts, inactive members), trial members, bulk actions and
-- the invite helper.
-- Every tab is built from the shared page parts: stat tiles on top, cards with
-- rich rows below, and a layout() that runs again whenever the window is resized.
local _, HSQ = ...
local MainWindow, W, L, Theme, Util = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Theme, HSQ.Util
local Officer = HSQ.Officer
local ACTION_LABEL = {
  promote = "Promote", demote = "Demote", remove = "Remove",
}

local GAP, TILE_H = 10, 52
local BAR = 24        -- room a scroll bar takes at the right of a scrolling area
local ROW = 40        -- a row in a to-do card
local FORM_H = 166    -- the "Start a trial" card
local INVITE_H = 176  -- the "Invite helper" card
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"
local QUESTION = ICONS .. "INV_Misc_QuestionMark"

---------------------------------------------------------------------------
-- Pure helpers (the tests call these)
---------------------------------------------------------------------------
local Logic = {}
HSQ.OfficersLogic = Logic

-- A store order in words: "2 orders of 5 Major Mana Potions". A store item named
-- "<name> x<n>" is a bundle of n; any other name is taken as it is.
function Logic.OrderText(qty, itemName)
  qty = tonumber(qty) or 1
  itemName = tostring(itemName or "")
  local base, per = itemName:match("^(.-)%s*[xX]%s*(%d+)$")
  per = tonumber(per)
  if base and base ~= "" and per and per > 1 then
    -- (a plain "s" for a name that is a thing, not a phrase like "Flask of the Titans")
    local name = base
    if not (base:find(" of ", 1, true) or base:sub(-1):lower() == "s") then name = base .. "s" end
    if qty == 1 then return string.format(L["1 order of %d %s"], per, name) end
    return string.format(L["%d orders of %d %s"], qty, per, name)
  end
  if qty == 1 then return itemName end
  return string.format(L["%d orders of %s"], qty, itemName)
end

-- The picture of an item named in text (an item link, or a name the game knows), or nil.
function Logic.ItemIcon(text)
  local Items = HSQ.Items
  if type(text) ~= "string" or text == "" then return nil end
  local link = Items and Items.LinksIn and Items.LinksIn(text)[1]
  if link then
    local ok, d = pcall(Items.Describe, link)
    if ok and type(d) == "table" and d.icon then return d.icon end
  end
  local base = text:match("^(.-)%s*[xX]%s*%d+$") or text
  if C_Item and C_Item.GetItemInfo and not link then
    local ok, name, _, _, _, _, _, _, _, _, ic = pcall(C_Item.GetItemInfo, base)
    if ok and name and ic then return ic end
  end
  return nil
end

-- Items a member was awarded in the raids since a time (nil when there is no record to read).
function Logic.LootSince(name, since)
  local S = HSQ.Session
  if not (S and S.Awards) then return nil end
  local ok, awards = pcall(S.Awards)
  if not ok or type(awards) ~= "table" then return nil end
  local n = 0
  for _, e in ipairs(awards) do
    if e.d and e.d.to == name and (tonumber(e.t) or 0) >= (tonumber(since) or 0) then n = n + 1 end
  end
  return n
end

-- Kudos a member has been given (nil when their page is private or not known here).
function Logic.KudosOf(name)
  local Pages = HSQ.Pages
  if not (Pages and name) then return nil end
  local page
  if name == HSQ.Members.me then
    local ok, mine = pcall(Pages.Mine, Pages)
    page = ok and mine or nil
  elseif not HSQ.Privacy:Asked(name, "page") then
    page = Pages:CachedCopy(name)
  end
  return type(page) == "table" and tonumber(page.kudos) or nil
end

---------------------------------------------------------------------------
-- Small helpers shared by the tabs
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

-- A list inside a card: leaves room below for the "N more (scroll)" note and for
-- a row of buttons (bottom = how much to leave).
local function fill(list, parent, bottom)
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, bottom or 12)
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
-- Each entry is { button, width, shown }. With maxW, buttons that do not fit the width
-- start another row above the first. Returns how many rows are in use.
local function lineUp(parent, buttons, maxW)
  local x, row, any = 0, 0, false
  for _, b in ipairs(buttons) do
    b[1]:SetShown(b[3] and true or false)
    if b[3] then
      any = true
      if maxW and x > 0 and x + b[2] > maxW then x, row = 0, row + 1 end
      b[1]:ClearAllPoints()
      b[1]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", x, row * 28)
      x = x + b[2] + 6
    end
  end
  return any and (row + 1) or 0
end

local function classOf(name)
  local m = name and HSQ.Members:Get(name)
  return m and m.class
end

-- A member's class picture on a texture (a plain picture for names the roster doesn't know).
local function classPicture(name)
  local class = classOf(name)
  return function(tex)
    if class then
      HSQ.MemberCard.ClassIcon(tex, class)
    else
      tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
      tex:SetTexture(icon("people", "INV_Misc_GroupNeedMore"))
    end
  end
end

-- A row about a guild member: class icon and class-colored name. Clicking opens
-- their page, unless the row already does something else.
local function person(row, name)
  local class = classOf(name)
  if name and HSQ.Members:Get(name) then row.member = name end -- pointing at the row shows their hover card
  row.setIcon = classPicture(name)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then row.color = { c.r, c.g, c.b } end
  if class and not row.onClick then row.onClick = function() HSQ.MemberCard:Show(name) end end
  return row
end

local function qualityColor(quality)
  local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  if c then return { c.r, c.g, c.b } end
end

-- Open another section, on one of its tabs when it has that tab.
local function go(section, tab)
  MainWindow:Open(section)
  if not tab or MainWindow.current ~= section then return end
  local page = MainWindow.pages and MainWindow.pages[section]
  local bar = page and page.body and page.body.tabs
  if type(bar) ~= "table" then return end
  for _, b in ipairs(bar.buttons or {}) do
    if b.key == tab then bar:Select(tab) return end
  end
end

local function actionIcon(action)
  if action == "promote" then return icon("laurel", "Spell_ChargePositive") end
  if action == "demote" then return icon("shield", "Spell_ChargeNegative") end
  if action == "remove" then return icon("cancel", "Ability_Rogue_Sprint") end
  return icon("scroll", "INV_Scroll_03")
end

local function storeIcon(kind)
  if kind == "gold" then return icon("coins", "INV_Misc_Coin_01") end
  if kind == "cosmetic" then return icon("gem", "INV_Misc_Gem_01") end
  if kind == "custom" then return icon("star", "INV_Misc_Note_01") end
  return icon("crate", "INV_Crate_01")
end

local function helpIcon(cat)
  if cat == "dungeon" then return icon("dungeon", "INV_Misc_Key_13") end
  if cat == "quest" then return icon("map", "INV_Misc_Map_01") end
  if cat == "attune" then return icon("key", "INV_Misc_Key_03") end
  return icon("handshake", "INV_Misc_GroupNeedMore")
end

local function trialWord(status)
  return L[status == "trial" and "On trial" or (status == "passed" and "Passed" or "Ended")]
end

-- A scrolling area whose scroll bar only shows while there is something to scroll.
local function quietScroll(parent)
  local scroll = W.Scroll(parent)
  scroll.scrollBarHideable = true -- the game's scroll frame shows the bar again when it's needed
  local bar = scroll.ScrollBar
  if type(bar) == "table" and bar.Hide then bar:Hide() end
  return scroll
end

-- The picked thing at the top of a details card: its picture, a name that may
-- wrap over three lines, and wrapped lines of facts below it. (The kit has no
-- such part; the Barracks and Artisan's Row use the same one.)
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
  -- tex: a picture, or a function(texture) that sets one (a class picture)
  function d:Set(tex, name, color, lines, bottom)
    if type(tex) == "function" then
      tex(self.icon)
    else
      self.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
      self.icon:SetTexture(tex or QUESTION)
    end
    self.name:SetText(name or "")
    local r, g, b
    if color then
      r, g, b = color[1], color[2], color[3]
      if HSQ.Skin then r, g, b = HSQ.Skin:QualityColor(body, r, g, b) end
    elseif HSQ.Skin then
      r, g, b = HSQ.Skin:Color(body, "accent")
    else
      r, g, b = Theme:Color("accent")
    end
    self.name:SetTextColor(r, g, b)
    self.info:SetText(type(lines) == "table" and table.concat(lines, "\n") or (lines or ""))
    self.bottom = bottom or 0
    self:Place()
  end
  d:Place()
  return d
end

---------------------------------------------------------------------------
-- To do: a card for every queue that has something waiting, with the action
-- that settles the picked item; the empty queues share one short card
---------------------------------------------------------------------------
-- A queue's card: its items as rich rows (rows with an id can be picked) and
-- buttons that act on the picked one.
local function queueCard(parent, title, idle, forward)
  local q = { title = title, idle = idle, rows = {}, buttons = {}, on = true }
  q.card = W.Card(parent, title)
  q.list = W.RichList(q.card.body, ROW)
  q.list.rightWidth = 96
  -- the wheel scrolls the card's own rows when it has more than fit, the page otherwise
  local own = q.list:GetScript("OnMouseWheel")
  q.list:SetScript("OnMouseWheel", function(self, delta)
    local h = self:GetHeight()
    local fit = type(h) == "number" and math.max(1, math.floor(h / ROW)) or 1
    if #self.data > fit and own then own(self, delta) else forward(delta) end
  end)

  -- needsPick: the button acts on the picked row, so it is off while nothing is picked
  -- help: one line that says what the button does (shown when pointed at)
  function q:Button(text, width, style, needsPick, fn, help)
    local entry = { nil, width, true, needsPick = needsPick }
    entry[1] = W.Button(self.card.body, text, width, function()
      if self.picked or not needsPick then fn(self.picked) end
    end, style)
    if help then W.AttachHelp(entry[1], text, help) end
    self.buttons[#self.buttons + 1] = entry
    return entry
  end
  function q:Mark()
    self.picked = nil
    for _, r in ipairs(self.rows) do
      r.selected = r.id ~= nil and r.id == self.pickedId
      if r.selected then self.picked = r.item end
    end
    for _, b in ipairs(self.buttons) do
      if b.needsPick then b[1]:SetEnabledWhy(self.picked ~= nil, L["Pick a row first."]) end
    end
  end
  function q:Set(rows)
    self.rows = rows
    local picked
    for _, r in ipairs(rows) do
      if r.id ~= nil then
        if not r.onClick then
          r.onClick = function() self.pickedId = r.id; self:Mark(); self.list:Refresh() end
        end
        if r.id == self.pickedId then picked = r end
      end
    end
    if not picked then
      for _, r in ipairs(rows) do if r.id ~= nil then picked = r break end end
    end
    self.pickedId = picked and picked.id or nil
    self:Mark()
    self.card:SetTitle(#rows > 0 and string.format("%s (%d)", self.title, #rows) or self.title)
    fill(self.list, self.card.body, self:Foot())
    self.list:SetData(rows)
    lineUp(self.card.body, self.buttons)
  end
  -- room under the rows: a row of buttons, or just the "N more (scroll)" note
  function q:Foot() return #self.buttons > 0 and 44 or 12 end
  function q:Height(maxRows)
    return 50 + math.max(1, math.min(#self.rows, maxRows)) * ROW + self:Foot()
  end
  return q
end

local function dashboardTab(f, nav)
  -- other files add what is waiting for officers here; the queues this page
  -- knows get a card of their own, anything else is listed under "Also waiting"
  HSQ.OfficerQueue = HSQ.OfficerQueue or {}
  local OWN_TITLES = {
    [L["Bank requests"]] = true, [L["Store orders"]] = true, [L["Loot disputes"]] = true,
    [L["Contracts and crafting orders to pay (Barracks > Contracts)"]] = true,
    [L["Alt claims"]] = true,
  }
  local handled = {} -- providers whose queue has a card of its own

  local scroll = quietScroll(f)
  HSQ.Help:Anchor("officers.dash.cards", scroll)
  local page = scroll.child
  -- the page moves by whole cards: stops = where each card starts (set when the cards are placed)
  local stops = {}
  local function wheel(delta)
    local range, at = scroll:GetVerticalScrollRange(), scroll:GetVerticalScroll()
    if type(range) ~= "number" or type(at) ~= "number" or type(delta) ~= "number" then return end
    scroll:SetVerticalScroll(Util.NextStop(stops, at, delta < 0, range))
  end
  scroll:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)

  local ORDER = { "trials", "alts", "disputes", "bank", "orders", "payouts", "inactive", "other" }
  local queues, tiles = {}, {}
  local function queue(key, title, idle, tileIcon)
    local q = queueCard(page, title, idle, wheel)
    queues[key] = q
    if tileIcon then tiles[key] = W.StatTile(f, tileIcon, title) end
    return q
  end

  -- trials that are over
  local trials = queue("trials", L["Trials to decide"], L["No trials to decide."], icon("hourglass", "INV_Misc_PocketWatch_01"))
  local passBtn = trials:Button(L["Passed"], 90, "crimson", true, function(s) Officer:EndTrial(s.name, true) end,
    L["Records that the member passed the trial."])
  local failBtn = trials:Button(L["Did not pass"], 110, "stone", true, function(s)
    W.Confirm("HSQ_TRIALEND", string.format(L["End %s's trial? They did not pass."], s.name), function() Officer:EndTrial(s.name, false) end)
  end, L["Ends the trial as not passed. Asks first."])
  trials:Button(L["Trials"], 90, "quiet", false, function() nav("trials") end)
  HSQ.Help:Anchor("officers.dash.tiles", tiles.trials)

  -- characters that name a main which has not agreed: an officer confirms or refuses
  local altsQ = queue("alts", L["Alt claims"], L["No alt claims to settle."])
  local function settle(c, yes)
    local ok, why = HSQ.Alts:Settle(c.alt, yes and c.main or nil)
    if not ok and why == "own" then HSQ:Print(L["Another officer has to settle the links of your own characters."]) end
  end
  altsQ:Button(L["Confirm"], 100, "crimson", true, function(c) settle(c, true) end,
    L["Records that this character is an alt of the main it names. Its points and attendance then count for the main."])
  altsQ:Button(L["Refuse"], 100, "stone", true, function(c)
    W.Confirm("HSQ_ALTNO", string.format(L["Refuse the claim that %s is an alt of %s?"], c.alt, c.main), function() settle(c, false) end)
  end, L["Records that the claim was refused. Asks first."])
  altsQ:Button(L["Hall of Records"], 140, "quiet", false, function() go("records", "roster") end)
  HSQ.Help:Anchor("officers.dash.alts", altsQ.card)

  -- loot disputes members raised
  local disputes = queue("disputes", L["Loot disputes"], L["No open loot disputes."], icon("chest", "INV_Box_01"))
  disputes:Button(L["Settled"], 100, "crimson", true, function(d)
    W.Confirm("HSQ_DISPUTEDONE", L["Mark this loot dispute as settled?"], function() HSQ.Export:ResolveDispute(d.id) end)
  end, L["Closes this dispute for everyone. Asks first."])
  disputes:Button(L["Loot Office"], 110, "quiet", false, function() go("loot", "history") end)

  -- items asked from the guild bank
  local bank = queue("bank", L["Bank requests"], L["No bank requests waiting."], icon("crate", "INV_Crate_01"))
  bank:Button(L["Mark as given"], 110, "crimson", true, function(r) HSQ.Bank:Resolve(r.id, true) end,
    L["Records that the item was handed over."])
  bank:Button(L["Decline request"], 120, "stone", true, function(r)
    W.Confirm("HSQ_BANKNO", L["Decline this bank request?"], function() HSQ.Bank:Resolve(r.id, false) end)
  end, L["Records that the request was declined. Asks first."])
  bank:Button(L["Treasury"], 100, "quiet", false, function() go("treasury", "requests") end)
  HSQ.Help:Anchor("officers.dash.bank", bank.card)

  -- rewards bought in the guild store
  local orders = queue("orders", L["Store orders"], L["No store orders waiting."], icon("coins", "INV_Misc_Coin_01"))
  orders:Button(L["Mark as given"], 110, "crimson", true, function(o) HSQ.Crowns:Resolve(o.id, true) end,
    L["Records that the reward was handed over."])
  orders:Button(L["Decline order"], 110, "stone", true, function(o)
    W.Confirm("HSQ_ORDERNO", string.format(L["Decline %s's order for %s? They get their Crowns back."], o.name, o.itemName), function()
      HSQ.Crowns:Resolve(o.id, false)
    end)
  end, L["Declines the order and gives the Crowns back. Asks first."])
  orders:Button(L["Treasury"], 100, "quiet", false, function() go("treasury", "store") end)

  -- finished requests and crafting orders whose helpers wait for their Crowns
  local payouts = queue("payouts", L["Payouts waiting"], L["Nothing to pay out."], icon("crowncoin", "INV_Misc_Coin_02"))
  payouts:Button(L["Pay Crowns"], 120, "crimson", true, function(p)
    if p.flags then
      W.Confirm("HSQ_CONTRACTPAY", string.format(L["Check first: %s. Pay it anyway?"], p.flags), function() HSQ.Contracts:Pay(p.job, p.craft) end)
    else
      local what = p.job and (p.craft and p.job.what or p.job.title) or ""
      W.Confirm("HSQ_CONTRACTPAY2", string.format(L["Pay the Crowns for \"%s\"? This cannot be undone."], tostring(what)), function() HSQ.Contracts:Pay(p.job, p.craft) end)
    end
  end, L["Pays the helpers their Crowns for this job. Asks first."])
  payouts:Button(L["Open its page"], 130, "quiet", true, function(p)
    if p.craft then go("artisans", "orders") else go("barracks", "contracts") end
  end)

  -- members who have been away a long time
  local inactive = queue("inactive", L["Inactive members"], L["Nobody has been away for long."], icon("castlegate", "Ability_Rogue_Sprint"))
  inactive:Button(L["Hall of Records"], 140, "quiet", false, function() go("records", "roster") end)

  -- anything another part of Hearthsquare reports (no card of its own yet)
  local other = queue("other", L["Also waiting"])

  -- the queues with nothing in them, in a few friendly lines
  local clear = W.Card(page, L["All clear"])
  local clearText = wrapped(clear.body, "GameFontHighlight")
  clearText:SetPoint("TOPLEFT", 0, 0)
  clearText:SetPoint("RIGHT", clear.body, "RIGHT", 0, 0)
  local lantern = clear.body:CreateTexture(nil, "ARTWORK")
  lantern:SetSize(110, 110)
  lantern:SetAlpha(0.85)
  lantern:Hide()

  local idleLines = 0
  local function arrange()
    local w, h = size(f)
    if not w then return end

    -- tiles for the queues this officer may handle: one row when they fit, two otherwise
    local shown = {}
    for _, key in ipairs(ORDER) do
      local t = tiles[key]
      if t then
        local on = queues[key].on and h >= 430
        t:SetShown(on)
        if on then shown[#shown + 1] = t end
      end
    end
    local top = 0
    if #shown > 0 then
      local perRow = (#shown <= 4 or w >= #shown * 150 + (#shown - 1) * GAP) and #shown or math.ceil(#shown / 2)
      local first, second = {}, {}
      for i, t in ipairs(shown) do
        if i <= perRow then first[#first + 1] = t else second[#second + 1] = t end
      end
      W.LayoutTiles(f, first, GAP, 0)
      top = TILE_H + GAP
      if #second > 0 then
        W.LayoutTiles(f, second, GAP, top)
        top = top + TILE_H + GAP
      end
    end
    local avail = math.max(60, h - top)

    -- the queues with something waiting come first, the empty ones share one card
    local busy = {}
    for _, key in ipairs(ORDER) do
      local q = queues[key]
      local on = q.on and #q.rows > 0
      q.card:SetShown(on)
      if on then busy[#busy + 1] = q end
    end
    local clearH = idleLines > 0 and (56 + idleLines * 18) or 0
    clear:SetShown(idleLines > 0)

    -- one column, or two side by side on a wide page; a lone queue may use the page's height
    local maxRows = h >= 560 and 6 or 4
    if #busy == 1 then maxRows = math.max(maxRows, math.floor((avail - clearH - GAP - 50 - busy[1]:Foot()) / ROW)) end
    local function plan(sw)
      local cols = (sw >= 700 and #busy > 1) and 2 or 1
      local cw = math.floor((sw - GAP * (cols - 1)) / cols)
      local used, spots = { 0, 0 }, {}
      for i, q in ipairs(busy) do
        local c = (cols == 2 and used[2] < used[1]) and 2 or 1
        local qh = q:Height(maxRows)
        spots[i] = { (c - 1) * (cw + GAP), used[c], cw, qh }
        used[c] = used[c] + qh + GAP
      end
      local below = math.max(used[1], used[2])
      return spots, below, below + (clearH > 0 and clearH or -GAP)
    end
    local sw = w
    local spots, below, total = plan(sw)
    if total > avail then
      sw = w - BAR
      spots, below, total = plan(sw)
    end
    place(scroll, f, 0, top, sw, avail)
    page:SetWidth(math.max(10, sw))
    page:SetHeight(math.max(10, total, #busy == 0 and avail or 0))
    local starts, seen = {}, {}
    for i, q in ipairs(busy) do
      local s = spots[i]
      place(q.card, page, s[1], s[2], s[3], s[4])
      if not seen[s[2]] then seen[s[2]] = true; starts[#starts + 1] = s[2] end
    end
    if idleLines > 0 and #busy > 0 and not seen[below] then starts[#starts + 1] = below end
    table.sort(starts)
    stops = starts
    if idleLines > 0 then
      -- with nothing waiting at all, the card takes the page
      local alone = #busy == 0
      local ch = alone and math.max(clearH, avail) or clearH
      place(clear, page, 0, below, sw, ch)
      local path = nil -- no drawing here: the owner found the lantern sketch odd on pages (in-game fix 20)
      local room = ch - 46 - idleLines * 18 - 24
      if path and room >= 120 then
        lantern:SetTexture(path)
        lantern:ClearAllPoints()
        lantern:SetPoint("TOP", clear.body, "TOP", 0, -(idleLines * 18 + 24))
        lantern:Show()
      else
        lantern:Hide()
      end
    end
  end
  f:SetScript("OnSizeChanged", arrange)

  function f:Refresh()
    local P = HSQ.Permissions
    local canTrial = P:Can("members.manage") and true or false
    local canStore = P:Can("store.manage") and true or false
    local canLoot = P:Can("loot.run") and true or false
    local Items, Bank, Crowns, Contracts = HSQ.Items, HSQ.Bank, HSQ.Crowns, HSQ.Contracts
    local rows

    -- trials to decide
    rows = {}
    for _, s in ipairs(Officer:Suggestions()) do
      rows[#rows + 1] = person({
        id = s.name, item = s, title = s.name, line = s.text,
        right = s.good and L["Good attendance"] or L["Low attendance"],
        tooltip = { title = s.name, body = s.text },
      }, s.name)
      rows[#rows].onClick = nil -- a click picks the row (their page is a click away on the Trials tab)
    end
    passBtn[3], failBtn[3] = canTrial, canTrial
    trials:Set(rows)

    -- alt claims
    altsQ.on = canTrial
    rows = {}
    if canTrial and HSQ.Alts and HSQ.Alts.Claims then
      for _, c in ipairs(HSQ.Alts:Claims()) do
        local said = string.format(L["Says %s is the main"], c.main)
        rows[#rows + 1] = person({
          id = c.alt, item = c, title = c.alt, line = said, right = date("%d %b", c.t),
          tooltip = { title = c.alt, body = said },
        }, c.alt)
        rows[#rows].onClick = nil -- a click picks the row
      end
    end
    altsQ:Set(rows)

    -- loot disputes
    disputes.on = canLoot
    rows = {}
    if canLoot then
      for _, d in ipairs(HSQ.Export:OpenDisputes()) do
        rows[#rows + 1] = {
          id = d.id, item = d, icon = Logic.ItemIcon(d.what) or icon("chest", "INV_Box_01"), title = d.what,
          line = d.by .. DOT .. W.When(d.t), link = Items.LinksIn(d.what)[1],
          tooltip = { title = d.by, body = d.what },
        }
      end
    end
    disputes:Set(rows)

    -- bank requests
    bank.on = canStore
    rows = {}
    if canStore then
      for _, r in ipairs(Bank:Requests()) do
        if r.status == "waiting" then
          local d = Items.Describe(r.item)
          rows[#rows + 1] = {
            id = r.id, item = r, icon = d.icon, color = qualityColor(d.quality),
            title = r.count .. "x " .. (d.name or ("item " .. r.item)),
            line = r.name .. DOT .. date("%d %b", r.t) .. (r.note and r.note ~= "" and (DOT .. r.note) or ""),
            link = d.link, tooltip = { title = r.name, body = r.note },
          }
        end
      end
    end
    bank:Set(rows)

    -- store orders, and gold deposits that still earn Crowns
    orders.on = canStore
    rows = {}
    local waiting = 0
    if canStore then
      local names, kinds = {}, {}
      for _, it in ipairs(Crowns:StoreItems()) do names[it.id], kinds[it.id] = it.name, it.kind end
      for _, o in ipairs(Crowns:Orders()) do
        if o.status == "waiting" then
          waiting = waiting + 1
          local itemName = names[o.item] or L["unknown"]
          rows[#rows + 1] = {
            id = o.id, item = { id = o.id, name = o.name, itemName = itemName },
            icon = (kinds[o.item] == "goods" and Logic.ItemIcon(itemName)) or storeIcon(kinds[o.item]),
            title = Logic.OrderText(o.qty, itemName),
            line = o.name .. DOT .. date("%d %b", o.t), right = HSQ.Util.Plural(o.price, L["1 Crown"], L["%d Crowns"]),
          }
        end
      end
      local deposits = #Crowns:PendingDeposits()
      if deposits > 0 then
        rows[#rows + 1] = {
          icon = icon("coins", "INV_Misc_Coin_01"),
          title = string.format(L["Gold deposits waiting for Crowns: %d (Treasury > Crowns)"], deposits),
          line = L["Click to pay them in the Treasury."],
          onClick = function() go("treasury", "crowns") end,
        }
      end
    end
    orders:Set(rows)

    -- payouts: finished requests and crafting orders
    payouts.on = canStore
    rows = {}
    if canStore then
      local cfg = Crowns:Config()
      local limit = tonumber(cfg.pairLimit) or 3
      local function crowns(job, craft)
        local n = 0
        for _, v in pairs(Contracts.Payout(job, cfg, craft)) do if v > 0 then n = n + v end end
        return HSQ.Util.Plural(n, L["1 Crown"], L["%d Crowns"])
      end
      for _, c in ipairs(Contracts:All()) do
        if c.status == "done" then
          local flags = {}
          if not c.grouped then flags[#flags + 1] = L["not grouped when confirmed"] end
          for _, h in ipairs(c.helpers or {}) do
            if Contracts:PairCount(c.by, h) > limit then flags[#flags + 1] = string.format(L["%s and %s reward each other often"], c.by, h) end
          end
          local why = #flags > 0 and table.concat(flags, "; ") or nil
          local who = c.by .. DOT .. L["Helpers"] .. ": " .. table.concat(c.helpers or {}, ", ")
          rows[#rows + 1] = {
            id = "ct:" .. c.id, item = { job = c, craft = false, flags = why }, icon = helpIcon(c.cat), title = c.title,
            line = why and (L["Check first"] .. ": " .. why) or who,
            right = crowns(c, false) .. (why and ("\n" .. L["Check first"]) or ""),
            tooltip = { title = c.title, body = who .. (why and ("\n" .. why) or "") },
          }
        end
      end
      for _, c in ipairs(Contracts:CraftOrders()) do
        if c.status == "done" then
          rows[#rows + 1] = {
            id = "cr:" .. c.id, item = { job = c, craft = true }, icon = icon("hammer", "Trade_BlackSmithing"), title = c.what,
            line = c.by .. DOT .. L["crafting order"] .. DOT .. table.concat(c.helpers or {}, ", "),
            right = crowns(c, true), link = Items.LinksIn(c.what)[1],
            tooltip = { title = c.what, body = c.by .. DOT .. table.concat(c.helpers or {}, ", ") },
          }
        end
      end
    end
    payouts:Set(rows)

    -- inactive members (a click opens their page)
    rows = {}
    for _, x in ipairs(Officer:Inactive()) do
      rows[#rows + 1] = person({ title = x.name, line = x.rank or "", right = HSQ.Util.Plural(x.days, L["1 day ago"], L["%d days ago"]) }, x.name)
    end
    inactive:Set(rows)

    -- what other parts of Hearthsquare report
    rows = {}
    for _, provider in ipairs(HSQ.OfficerQueue) do
      if not handled[provider] then
        local ok, title, items = pcall(provider)
        if ok and title then
          if OWN_TITLES[title] then
            handled[provider] = true
          elseif type(items) == "table" then
            for _, it in ipairs(items) do
              rows[#rows + 1] = { icon = icon("scroll", "INV_Scroll_03"), title = tostring(it), line = tostring(title) }
            end
          end
        end
      end
    end
    other:Set(rows)

    -- the numbers on top
    tiles.trials:Set(#trials.rows)
    tiles.disputes:Set(#disputes.rows)
    tiles.bank:Set(#bank.rows)
    tiles.orders:Set(waiting)
    tiles.payouts:Set(#payouts.rows)
    tiles.inactive:Set(#inactive.rows)

    -- the empty queues, as one short card
    local lines, busy = {}, #other.rows
    for _, key in ipairs(ORDER) do
      local q = queues[key]
      if q.on and q.idle then
        if #q.rows == 0 then lines[#lines + 1] = q.idle else busy = busy + 1 end
      end
    end
    idleLines = #lines
    clear:SetTitle(busy == 0 and L["All clear"] or L["Nothing waiting here"])
    clearText:SetText(table.concat(lines, "\n"))
    arrange()
  end
end

---------------------------------------------------------------------------
-- Trials: the trial members, the picked one, and the form to start a trial
---------------------------------------------------------------------------
-- the trial's own picture, for a member the roster has no class for
local function trialPicture(tex)
  tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  tex:SetTexture(icon("hourglass", "INV_Misc_PocketWatch_01"))
end

local function trialsTab(f)
  local can = false
  local selectedName, selected -- the picked trial (the one ending first until another is clicked)
  local days = 14

  local tiles = {
    W.StatTile(f, icon("hourglass", "INV_Misc_PocketWatch_01"), L["On trial"]),
    W.StatTile(f, icon("scroll", "INV_Scroll_03"), L["Trials to decide"]),
    W.StatTile(f, icon("check", "INV_Misc_Coin_04"), L["Passed"]),
    W.StatTile(f, icon("cancel", "Ability_Rogue_Sprint"), L["Ended"]),
  }

  HSQ.Help:Anchor("officers.trials.tiles", tiles[1], tiles[4])
  local card = W.Card(f, L["Trial members"])
  HSQ.Help:Anchor("officers.trials.list", card)
  local list = W.RichList(card.body, 40)
  list.rightWidth = 96
  list.emptyText = L["No trial members."]
  fill(list, card.body)

  -- the picked trial
  local details = W.Card(f, L["Details"])
  HSQ.Help:Anchor("officers.trials.details", details)
  local db = details.body
  local pick = detail(db)
  local pass = W.Button(db, L["Passed"], 90, function() if selected then Officer:EndTrial(selected.name, true) end end, "crimson")
  local fail = W.Button(db, L["Did not pass"], 110, function()
    local t = selected
    if not t then return end
    W.Confirm("HSQ_TRIALEND", string.format(L["End %s's trial? They did not pass."], t.name), function() Officer:EndTrial(t.name, false) end)
  end, "stone")
  local extend = W.Button(db, L["Extend one week"], 130, function()
    local t = selected
    if not t then return end
    local ok = Officer:ExtendTrial(t.name, 7)
    if not ok then HSQ:Print(L["This trial cannot be extended any further."]) end
  end, "stone")
  local detailW = 200 -- the width the Details card's body has (set by layout)
  local function buttonsFor(t)
    return { { pass, 90, can and t ~= nil and t.status ~= "passed" }, { fail, 110, can and t ~= nil and t.status ~= "ended" },
      { extend, 130, can and t ~= nil and t.status ~= "passed" } }
  end

  -- start a trial
  local form = W.Card(f, L["Start a trial"])
  HSQ.Help:Anchor("officers.trials.start", form)
  local fb = form.body
  local daysBtn = W.Cycle(fb, 110, { { value = 7, label = "7 days" }, { value = 14, label = "14 days" }, { value = 21, label = "21 days" }, { value = 30, label = "30 days" } },
    function(v) days = v end)
  daysBtn:SetPoint("TOPRIGHT", fb, "TOPRIGHT", 0, -16)
  daysBtn:SetValue(14)
  W.Label(fb, L["Trial length"], daysBtn)
  local nameBox = W.EditBox(fb, 130)
  nameBox:SetPoint("TOPLEFT", 0, -17)
  nameBox:SetPoint("RIGHT", daysBtn, "LEFT", -8, 0)
  W.Label(fb, L["Name"], nameBox)
  W.AttachHelp(nameBox, L["Name"], L["The member to start a trial for."])
  local noteBox = W.EditBox(fb, 200)
  noteBox:SetPoint("TOPLEFT", nameBox, "BOTTOMLEFT", 0, -24)
  noteBox:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  noteBox:SetMaxLetters(80)
  W.Label(fb, L["Note (optional)"], noteBox)
  tabOrder(nameBox, noteBox)
  local start = W.Button(fb, L["Start trial"], 120, function()
    local name = HSQ.Members:Typed(nameBox:GetText())
    if not name then return end
    if name == "" then HSQ:Print(L["Enter a name first."]) return end
    local note = Util.Trim(noteBox:GetText() or "")
    local ok, why = Officer:StartTrial(name, days, note ~= "" and note or nil)
    if not ok then HSQ:Print(L["Couldn't start the trial: "] .. tostring(why or "?")) return end
    nameBox:SetText("")
    noteBox:SetText("")
    selectedName = name
    f:Refresh()
  end, "crimson")
  start:SetPoint("BOTTOMLEFT", 0, 0)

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
    local formH = can and math.min(FORM_H, rest) or 0
    place(card, f, 0, top, leftW, rest)
    place(details, f, x, top, rightW, can and (rest - formH - GAP) or rest)
    place(form, f, x, top + rest - formH, rightW, formH)
    pick:Width(rightW - 24)
    detailW = rightW - 24
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    can = HSQ.Permissions:Can("members.manage") and true or false
    form:SetShown(can)
    layout()
    local now = Util.Now()
    local att = HSQ.Raids:Attendance(HSQ.Teams:Default(), 10)
    local function attendance(name)
      local a = att[name]
      return a and math.floor(a.pct * 100 + 0.5) or nil
    end

    local rows, picked = {}, nil
    local onTrial, due, passed, ended = 0, 0, 0, 0
    for _, t in ipairs(Officer:Trials()) do
      local over = t.status == "trial" and now >= t.due
      if t.status == "trial" then onTrial = onTrial + 1 elseif t.status == "passed" then passed = passed + 1 else ended = ended + 1 end
      if over then due = due + 1 end
      local pct = attendance(t.name)
      local status = over and L["Trial is over"] or trialWord(t.status)
      -- the parts that have something to say, one separator between each
      local parts = {}
      if pct then parts[#parts + 1] = L["Attendance"] .. ": " .. string.format("%d%%", pct) end
      if type(t.note) == "string" and t.note ~= "" then parts[#parts + 1] = t.note end
      local row = person({
        trial = t, status = status, pct = pct, over = over, title = t.name,
        line = table.concat(parts, DOT),
        right = status .. "\n" .. date("%d %b", t.due),
        onClick = function() selectedName = t.name; nameBox:SetText(t.name); f:Refresh() end,
      }, t.name)
      -- a member the roster has no class for gets the trial's own picture, not the people icon
      if not classOf(t.name) then row.setIcon = trialPicture end
      if t.name == selectedName then picked = row end
      rows[#rows + 1] = row
    end
    picked = picked or rows[1]
    selected = picked and picked.trial or nil
    selectedName = selected and selected.name or nil
    if picked then picked.selected = true end
    list:SetData(rows)
    fitEmpty(list)

    tiles[1]:Set(onTrial)
    tiles[2]:Set(due)
    tiles[3]:Set(passed)
    tiles[4]:Set(ended)

    -- the picked trial and what applies to it now
    local t = selected
    if not t then
      pick:Set(icon("hourglass", "INV_Misc_PocketWatch_01"), L["How trials work"], nil,
        L["Start a trial for a new member and pick how long it lasts. When it is over, it shows up on the To do tab with their raid attendance, and you decide: passed, did not pass, or one more week."])
      lineUp(db, buttonsFor(nil), detailW)
      return
    end
    local left = math.ceil((t.due - now) / 86400)
    local lines = {
      fact(L["Status"], picked.status),
      fact(L["Started"], date("%d %b %Y", t.start)),
      fact(L["Trial ends"], date("%d %b %Y", t.due) .. ((t.status == "trial" and left > 0) and (DOT .. string.format(L["Days left: %d"], left)) or "")),
      fact(L["Attendance"], picked.pct and string.format("%d%%", picked.pct) or L["no raids yet"]),
    }
    -- what they got and gave since the trial began
    local loot = Logic.LootSince(t.name, t.start)
    lines[#lines + 1] = fact(L["Loot received"], loot == nil and L["unknown"] or (loot == 0 and L["none yet"] or loot))
    local kudos = Logic.KudosOf(t.name)
    lines[#lines + 1] = fact(L["Kudos"], kudos == nil and L["unknown"] or kudos)
    lines[#lines + 1] = fact(L["Sponsor's note"], (t.note and t.note ~= "") and t.note or L["none"])
    if picked.over then
      lines[#lines + 1] = string.format(L["%s's trial is over (attendance %d%%). Promote or end it?"], t.name, picked.pct or 0)
    end
    local class = classOf(t.name)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    -- a decided trial can still be changed to the other outcome, or given more time
    local btnRows = lineUp(db, buttonsFor(t), detailW)
    pick:Set(class and classPicture(t.name) or trialPicture, t.name, c and { c.r, c.g, c.b } or nil, lines, btnRows > 0 and (btnRows * 28 + 4) or 0)
  end
end

---------------------------------------------------------------------------
-- Actions: bulk promote, demote or remove (with a preview), the invite helper,
-- and what was done lately
---------------------------------------------------------------------------
local function actionsTab(f)
  local can = false
  local action = "promote"
  local list = {}        -- the members the last Preview found: what "Do it" acts on
  local previewed = false
  local previewRows = {}

  -- bulk actions
  local bulk = W.Card(f, L["Bulk actions"])
  local bb = bulk.body
  -- the members are picked from the guild (search, tick, chips), never typed with commas
  local names = W.MemberPicker(bb, 200)
  names:SetPoint("TOPLEFT", 0, -16)
  names:SetPoint("RIGHT", bb, "RIGHT", 0, 0)
  W.Label(bb, L["Members to act on"], names)
  HSQ.Help:Anchor("officers.actions.names", names)
  W.AttachHelp(names.search, L["Members"], L["Search the guild and tick the members to act on."])
  f.namePicker = names
  local caption = W.Text(bb, "", "GameFontHighlightSmall")
  local plist = W.RichList(bb, 36)
  plist.rightWidth = 10
  local HINT = L["Pick the members, pick what to do and click Preview. Nothing changes until you click Do it."]
  plist.emptyText = "" -- the hint sits above the list, under the buttons, not low in the middle of it
  local function showPreview()
    local hint = false
    if #list > 0 then
      caption:SetText(string.format(L["%s: %s"], L[ACTION_LABEL[action]], table.concat(list, ", ")))
    elseif previewed then
      caption:SetText(L["None of these names is in the guild."])
    else
      caption:SetText(HINT)
      hint = true
    end
    local role = hint and "muted" or "text"
    if HSQ.Skin then caption:SetTextColor(HSQ.Skin:Color(caption, role)) else caption:SetTextColor(Theme:Color(role)) end
    plist:SetData(previewRows)
    fitEmpty(plist)
  end
  local doIt = W.Button(bb, L["Do it"], 76, function()
    if #list == 0 then HSQ:Print(L["Click Preview first."]) return end
    W.Confirm("HSQ_BULK", string.format(L["%s everyone listed (%d)? This uses the game's own guild permissions."], L[ACTION_LABEL[action]], #list), function()
      Officer:Bulk(action, list, function()
        HSQ:Print(L["Done."])
        list, previewed, previewRows = {}, false, {}
        f:Refresh()
      end)
    end)
  end, "crimson")
  doIt:SetPoint("TOPRIGHT", names, "BOTTOMRIGHT", 0, -24)
  local previewBtn = W.Button(bb, L["Preview"], 90, function()
    list, previewed, previewRows = {}, true, {}
    -- every picked full name; one that has left the guild is shown as "not in the guild"
    local seen = {}
    for _, typed in ipairs(names:GetNames()) do
      local n, why = HSQ.Members:Resolve(typed)
      local m = n and HSQ.Members:Get(n)
      if m and not seen[n] then
        seen[n] = true
        list[#list + 1] = n
        previewRows[#previewRows + 1] = person({ title = n, line = m.rankName or "?" }, n)
      elseif not m then
        previewRows[#previewRows + 1] = { icon = icon("cancel", "Ability_Rogue_Sprint"), title = typed,
          line = why == "ambiguous" and L["(more than one member has this first name: type the full name)"] or L["(not in the guild)"] }
      end
    end
    showPreview()
  end, "stone")
  previewBtn:SetPoint("RIGHT", doIt, "LEFT", -6, 0)
  local actionBtn = W.Cycle(bb, 120, { { value = "promote", label = "Promote" }, { value = "demote", label = "Demote" }, { value = "remove", label = "Remove" } },
    function(v) action = v; showPreview() end)
  actionBtn:SetPoint("TOPLEFT", names, "BOTTOMLEFT", 0, -24)
  actionBtn:SetPoint("RIGHT", previewBtn, "LEFT", -6, 0)
  W.Label(bb, L["What to do"], actionBtn)
  HSQ.Help:Anchor("officers.actions.action", actionBtn)
  caption:SetPoint("TOPLEFT", actionBtn, "BOTTOMLEFT", 2, -10)
  caption:SetPoint("RIGHT", bb, "RIGHT", 0, 0)
  caption:SetWordWrap(true)
  caption:SetJustifyV("TOP")
  caption:SetHeight(30)
  plist:SetPoint("TOPLEFT", bb, "TOPLEFT", 0, -130)
  plist:SetPoint("BOTTOMRIGHT", bb, "BOTTOMRIGHT", 0, 12)

  -- invite helper
  local invite = W.Card(f, L["Invite helper"])
  HSQ.Help:Anchor("officers.actions.invite", invite)
  local ib = invite.body
  local inviteName = W.EditBox(ib, 160)
  inviteName:SetPoint("TOPLEFT", 0, -16)
  inviteName:SetPoint("RIGHT", ib, "RIGHT", 0, 0)
  W.Label(ib, L["Name"], inviteName)
  local guildInv = W.Button(ib, L["Invite to guild"], 120, function() Officer:Invite(Util.Trim(inviteName:GetText() or ""), true) end, "crimson")
  guildInv:SetPoint("TOPLEFT", inviteName, "BOTTOMLEFT", 0, -10)
  local groupInv = W.Button(ib, L["Invite to group"], 120, function() Officer:Invite(Util.Trim(inviteName:GetText() or ""), false) end, "stone")
  groupInv:SetPoint("LEFT", guildInv, "RIGHT", 6, 0)
  local note = wrapped(ib, "GameFontDisableSmall")
  note:SetPoint("TOPLEFT", guildInv, "BOTTOMLEFT", 2, -8)
  note:SetPoint("BOTTOMRIGHT", ib, "BOTTOMRIGHT", 0, 0)
  note:SetText(L["Addons can't invite by themselves: this fills in the chat box, and you press Enter."])

  -- recent actions
  local recent = W.Card(f, L["Recent actions"])
  HSQ.Help:Anchor("officers.actions.recent", recent)
  local log = W.RichList(recent.body, 36)
  log.rightWidth = 96
  log.emptyText = L["Nothing yet."]
  log.emptySketch = "ledger"
  fill(log, recent.body)

  local function layout()
    local w, h = size(f)
    if not w then return end
    local inviteH = math.min(INVITE_H, h)
    local sideW
    if can then
      local leftW = math.floor((w - GAP) * 0.54)
      local x = leftW + GAP
      sideW = w - leftW - GAP
      place(bulk, f, 0, 0, leftW, h)
      place(invite, f, x, 0, sideW, inviteH)
      place(recent, f, x, inviteH + GAP, sideW, h - inviteH - GAP)
      fitEmpty(plist, leftW - 24)
    else
      -- without the bulk actions, the other two take the whole page, one above the other
      sideW = w
      place(invite, f, 0, 0, w, inviteH)
      place(recent, f, 0, inviteH + GAP, w, h - inviteH - GAP)
    end
    -- the name box and the two buttons under it share the card's width (up to a point)
    local inner = math.max(186, math.min(320, sideW - 24))
    inviteName:SetPoint("RIGHT", ib, "LEFT", inner, 0)
    local bw = math.floor((inner - 6) / 2)
    guildInv:SetWidth(bw)
    groupInv:SetWidth(bw)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    can = HSQ.Permissions:Can("members.manage") and true or false
    bulk:SetShown(can)
    layout()
    showPreview()
    local rows = {}
    for i, x in ipairs(HSQ.DB.char.officerLog or {}) do
      if i > 40 then break end
      rows[#rows + 1] = {
        icon = actionIcon(x.action), title = x.name, line = L[ACTION_LABEL[x.action] or x.action],
        right = date("%d %b", x.t) .. "\n" .. date("%H:%M", x.t),
        onClick = classOf(x.name) and function() HSQ.MemberCard:Show(x.name) end or nil,
      }
    end
    log:SetData(rows)
    fitEmpty(log)
  end
end

---------------------------------------------------------------------------
-- The section
---------------------------------------------------------------------------
local TABS = { { key = "dash", label = "To do" }, { key = "trials", label = "Trials" }, { key = "actions", label = "Actions" } }

local function build(body)
  local function nav(key) if body.tabs then body.tabs:Select(key) end end
  local builders = { dash = function(fr) dashboardTab(fr, nav) end, trials = trialsTab, actions = actionsTab }
  W.TabbedSection(body, TABS, builders, { "LEDGER_CHANGED", "ROSTER_UPDATED" })
end

MainWindow:RegisterSection({
  id = "officers", order = 130, icon = "Interface\\Icons\\INV_Misc_Key_03", right = "officer.view",
  label = "Officers' Quarters", line = "What needs doing, trials, bulk actions and invites",
  build = build,
  onShow = function(body) body.Refresh() end,
})
