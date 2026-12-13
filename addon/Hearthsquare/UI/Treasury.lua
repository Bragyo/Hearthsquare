-- Treasury: guild bank gold and contents (searchable), item requests, Crowns,
-- the guild store, and the economy view for the Guild Master.
-- Every tab is built from the shared page parts: stat tiles on top, cards with
-- rich rows below, and a layout() that runs again whenever the window is resized.
local _, HSQ = ...
local MainWindow, W, L, Theme, Util = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Theme, HSQ.Util
local Bank, Crowns, Items = HSQ.Bank, HSQ.Crowns, HSQ.Items

local GAP, TILE_H = 10, 52
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"
local QUESTION = ICONS .. "INV_Misc_QuestionMark"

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

-- A stat tile that shows more on hover: set tile.tipTitle and tile.tipBody.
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

-- Tiles are narrow: whole gold once there's plenty, smaller coins otherwise.
-- (The full amount, from the bank's own formatter, is in the tile's hover text.)
local function shortGold(copper)
  copper = math.floor(math.abs(copper or 0))
  local g, s, c = math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100
  if g >= 100 then return string.format("%dg", g) end
  if g > 0 then return string.format("%dg %ds", g, s) end
  return string.format("%ds %dc", s, c)
end

local function signedGold(copper, format)
  if copper == 0 then return "0g" end
  return (copper > 0 and "+" or "-") .. format(math.abs(copper))
end

local function qualityColor(quality)
  local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  if c then return { c.r, c.g, c.b } end
end

-- Color a text like a rich row's title: readable on parchment.
local function tint(fs, parent, c)
  local r, g, b
  if c then
    r, g, b = c[1], c[2], c[3]
    if HSQ.Skin then r, g, b = HSQ.Skin:QualityColor(parent, r, g, b) end
  elseif HSQ.Skin then
    r, g, b = HSQ.Skin:Color(parent, "accent")
  else
    r, g, b = Theme:Color("accent")
  end
  fs:SetTextColor(r, g, b)
end

-- A row about a guild member: class icon and class-colored name (a coin for
-- names the roster doesn't know). Clicking opens their page.
local function person(row, name)
  local m = HSQ.Members:Get(name)
  local class = m and m.class
  local MC = HSQ.MemberCard
  if class then
    row.setIcon = function(tex) MC.ClassIcon(tex, class) end
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then row.color = { c.r, c.g, c.b } end
  else
    row.icon = icon("coins", "INV_Misc_Coin_01")
  end
  if m and not row.onClick then row.onClick = function() MC:Show(name) end end
  return row
end

-- Tab moves through a form's boxes in order.
local function tabOrder(...)
  local boxes = { ... }
  for i, box in ipairs(boxes) do
    local nextBox = boxes[i % #boxes + 1]
    box:SetScript("OnTabPressed", function() nextBox:SetFocus() end)
  end
end

local function numberBox(parent, width, letters)
  local e = W.EditBox(parent, width)
  e:SetNumeric(true)
  e:SetMaxLetters(letters or 6)
  return e
end

local function wrapped(parent, font)
  local fs = W.Text(parent, "", font or "GameFontHighlightSmall")
  fs:SetWordWrap(true)
  fs:SetJustifyH("LEFT")
  fs:SetJustifyV("TOP")
  fs:SetSpacing(3)
  return fs
end

local function kindIcon(kind)
  if kind == "gold" then return icon("coins", "INV_Misc_Coin_01") end
  if kind == "cosmetic" then return icon("gem", "INV_Misc_Gem_01") end
  if kind == "custom" then return icon("star", "INV_Misc_Note_01") end
  return icon("crate", "INV_Crate_01")
end

local function kindName(kind) return L[Crowns.KIND_LABEL[kind] or kind or "?"] end

---------------------------------------------------------------------------
-- Overview: the bank's gold, how it moved, and who gave and took
---------------------------------------------------------------------------
local function overviewTab(f)
  local tiles = {
    tileTip(W.StatTile(f, icon("coins", "INV_Misc_Coin_01"), L["Gold in the bank"])),
    tileTip(W.StatTile(f, icon("hourglass", "INV_Misc_PocketWatch_01"), L["Change in 7 days"])),
    tileTip(W.StatTile(f, icon("chest", "INV_Box_01"), L["Items worth about"])),
    W.StatTile(f, icon("crowncoin", "INV_Misc_Coin_02"), L["Your Crowns"]),
  }

  HSQ.Help:Anchor("treasury.overview.tiles", tiles[1], tiles[4])

  local trend = W.Card(f, L["Gold over time"])
  HSQ.Help:Anchor("treasury.overview.chart", trend)
  local seen = W.Text(trend, "", "GameFontDisableSmall", "RIGHT")
  seen:SetPoint("TOPRIGHT", trend, "TOPRIGHT", -14, -14)
  seen:SetPoint("LEFT", trend.title, "RIGHT", 8, 0)
  seen:SetWordWrap(false)
  local chart = W.BarChart(trend.body)
  chart:SetAllPoints()
  chart.empty:SetWordWrap(true)

  local givers = W.Card(f, L["Who gave and who took"])
  HSQ.Help:Anchor("treasury.overview.givers", givers)
  local list = W.RichList(givers.body, 36)
  list.rightWidth = 100
  list.emptyText = L["Givers and takers appear after someone opens the bank's money log."]
  fill(list, givers.body)

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local leftW = math.floor((w - GAP) * 0.56)
    place(trend, f, 0, top, leftW, h - top)
    place(givers, f, leftW + GAP, top, w - leftW - GAP, h - top)
    chart.empty:SetWidth(math.max(40, leftW - 44))
    fitEmpty(list, w - leftW - GAP - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local g = Bank:Gold()
    local hist = Bank:GoldHistory(60)
    local me = HSQ.Members.me

    -- gold now
    if g then
      tiles[1]:Set(shortGold(g.gold))
      tiles[1].tipTitle = Bank.FormatGold(g.gold)
      tiles[1].tipBody = string.format(L["seen by %s on %s"], g.by or "?", date("%d %b %H:%M", g.t))
      seen:SetText(tiles[1].tipBody)
    else
      tiles[1]:Set("-")
      tiles[1].tipTitle = nil
      seen:SetText("")
    end

    -- change: against the oldest reading of the last week, or the reading before this one
    local base, label = nil, L["Change in 7 days"]
    local now = Util.Now()
    for i = 1, #hist - 1 do
      if now - hist[i].t <= 7 * 86400 then base = hist[i]; break end
    end
    if not base and #hist > 1 then base, label = hist[#hist - 1], L["Since the last reading"] end
    if g and base then
      local diff = g.gold - base.gold
      tiles[2]:Set(signedGold(diff, shortGold), label)
      tiles[2].tipTitle = signedGold(diff, Bank.FormatGold)
      tiles[2].tipBody = date("%d %b", base.t) .. ": " .. Bank.FormatGold(base.gold)
    else
      tiles[2]:Set("-", label)
      tiles[2].tipTitle = nil
    end

    -- what the items are worth
    local value = Bank:TotalValue()
    tiles[3]:Set(value > 0 and shortGold(value) or "-")
    tiles[3].tipTitle = value > 0 and Bank.FormatGold(value) or nil

    tiles[4]:Set(me and Crowns:Balance(me) or 0)

    -- gold over time: one bar a day, the last 30 readings
    local points, highest = {}, 0
    for i = math.max(1, #hist - 29), #hist do
      local x = hist[i]
      if x.gold > highest then highest = x.gold end
      points[#points + 1] = { label = date("%d %b", x.t), value = x.gold, tip = Bank.FormatGold(x.gold) }
    end
    chart.emptyText = g and L["No readings yet."]
      or L["Nobody with Hearthsquare has opened the guild bank yet. It fills in the next time someone does."]
    chart:SetData(points, #points > 0 and Bank.FormatGold(highest) or nil)

    -- who gave and who took
    local rows = {}
    for _, x in ipairs(Bank:GiversTakers()) do
      local gave = x.amount >= 0
      rows[#rows + 1] = person({
        title = x.name,
        line = gave and L["Gave, last 30 days"] or L["Took, last 30 days"],
        right = (gave and "+" or "-") .. Bank.FormatGold(math.abs(x.amount)),
      }, x.name)
    end
    list:SetData(rows)
    fitEmpty(list)
  end
end

---------------------------------------------------------------------------
-- Contents: search the bank and ask for an item
---------------------------------------------------------------------------
local function contentsTab(f)
  local selected -- the picked search result
  local rows = {}

  local search = W.SearchBox(f, 220, L["Does the bank have...?"], function() f:Refresh() end)
  search:SetPoint("TOPLEFT", 0, 0)
  HSQ.Help:Anchor("treasury.contents.search", search)
  local seen = W.Text(f, "", "GameFontDisableSmall")
  seen:SetWordWrap(false)
  -- the Guild Master's choice of which tabs the guild sees: a menu with one
  -- line per tab, a click shares it or takes it out
  local shareBtn = W.Button(f, L["Shared tabs"], 120, function()
    local entries = {}
    for _, t in ipairs(Bank:TabList()) do
      entries[#entries + 1] = {
        label = string.format(t.shared and L["%s: shared"] or L["%s: not shared"], t.name),
        onPick = function()
          local ok, why = Bank:SetShared(t.tab, not t.shared)
          if not ok then
            if why then HSQ:Print(why) end
          elseif t.shared then
            HSQ:Print(string.format(L["%s is no longer shared with the guild. Hearthsquare stops reading it and hides what was read before."], t.name))
          else
            HSQ:Print(string.format(L["%s is shared with the guild again."], t.name))
          end
        end,
      }
    end
    if #entries == 0 then HSQ:Print(L["Open the guild bank once, so that its tabs are known."]) return end
    W.RowMenu(entries)
  end)
  shareBtn:SetPoint("TOPRIGHT", 0, 0)
  local function placeSeen()
    local mine = HSQ.Permissions:Can("rights.edit") and true or false
    shareBtn:SetShown(mine)
    seen:ClearAllPoints()
    seen:SetPoint("LEFT", search, "RIGHT", 12, 0)
    if mine then seen:SetPoint("RIGHT", shareBtn, "LEFT", -8, 0) else seen:SetPoint("RIGHT", f, "RIGHT", -4, 0) end
  end
  placeSeen()

  local card = W.Card(f, L["In the guild bank"])
  HSQ.Help:Anchor("treasury.contents.list", card)
  local list = W.RichList(card.body, 40)
  list.rightWidth = 50
  list.emptyText = L["Nothing found (or the bank hasn't been read yet)."]
  fill(list, card.body)

  -- the picked item and the request form
  local ask = W.Card(f, L["Request an item"])
  HSQ.Help:Anchor("treasury.contents.ask", ask)
  local b = ask.body
  local pickIcon = b:CreateTexture(nil, "ARTWORK")
  pickIcon:SetSize(32, 32)
  pickIcon:SetPoint("TOPLEFT", 0, 0)
  pickIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local pickName = W.Text(b, "", "GameFontNormal")
  pickName:SetPoint("TOPLEFT", pickIcon, "TOPRIGHT", 8, -1)
  pickName:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  pickName:SetWordWrap(false)
  local pickLine = W.Text(b, "", "GameFontDisableSmall")
  pickLine:SetPoint("BOTTOMLEFT", pickIcon, "BOTTOMRIGHT", 8, 2)
  pickLine:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  pickLine:SetWordWrap(false)
  local countBox = numberBox(b, 70, 4)
  countBox:SetPoint("TOPLEFT", pickIcon, "BOTTOMLEFT", 0, -28)
  countBox:SetText("1")
  W.Label(b, L["How many"], countBox)
  local noteBox = W.EditBox(b, 200)
  noteBox:SetPoint("TOPLEFT", countBox, "BOTTOMLEFT", 0, -26)
  noteBox:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  noteBox:SetMaxLetters(100)
  W.Label(b, L["What for (optional)"], noteBox)
  tabOrder(countBox, noteBox)
  local reqBtn = W.Button(b, L["Request this item"], 170, function()
    if not selected then HSQ:Print(L["Click an item first."]) return end
    local n = tonumber((countBox:GetText() or ""):match("%d+")) or 1
    local note = Util.Trim(noteBox:GetText() or "")
    local ok, why = Bank:Request(selected.id, n, note ~= "" and note or nil)
    HSQ:Print(ok and L["Request sent to the officers."] or (L["Couldn't send: "] .. tostring(why)))
    if ok then noteBox:SetText(""); countBox:SetText("1") end
  end, "crimson")
  reqBtn:SetPoint("TOPLEFT", noteBox, "BOTTOMLEFT", 0, -12)
  HSQ.Help:Anchor("treasury.contents.request", reqBtn)

  local function showPicked()
    if selected then
      local d = Items.Describe(selected.link or selected.id)
      pickIcon:SetTexture(d.icon or QUESTION)
      pickName:SetText(selected.name)
      tint(pickName, b, qualityColor(d.quality))
      pickLine:SetText(string.format(L["%d in %s"], selected.count, selected.tab))
    else
      pickIcon:SetTexture("Interface\\PaperDoll\\UI-PaperDoll-Slot-Generic") -- an empty slot until an item is picked
      pickName:SetText(L["Click an item first."])
      tint(pickName, b)
      pickLine:SetText("")
    end
    reqBtn:SetEnabled(selected ~= nil)
  end
  local function mark()
    for _, r in ipairs(rows) do
      r.selected = selected ~= nil and r.item.id == selected.id and r.item.tab == selected.tab
    end
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    local top = 24 + GAP
    local leftW = math.floor((w - GAP) * 0.6)
    place(card, f, 0, top, leftW, h - top)
    place(ask, f, leftW + GAP, top, w - leftW - GAP, h - top)
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    placeSeen()
    local newest
    for _, c in pairs(Bank:Contents()) do if not newest or c.t > newest.t then newest = c end end
    seen:SetText(newest and string.format(L["as of %s (%s)"], date("%d %b %H:%M", newest.t), newest.by or "?") or "")
    rows = {}
    for _, x in ipairs(Bank:Search(Util.Trim(search:GetText() or ""))) do
      local d = Items.Describe(x.link or x.id)
      -- keep the pick across refreshes (its count may have changed)
      if selected and x.id == selected.id and x.tab == selected.tab then selected = x end
      rows[#rows + 1] = {
        item = x, icon = d.icon, title = x.name, color = qualityColor(d.quality),
        line = x.tab .. (x.value > 0 and (DOT .. L["Value each"] .. ": " .. Bank.FormatGold(x.value)) or ""),
        right = tostring(x.count), link = x.link or ("item:" .. x.id),
        onClick = function() selected = x; mark(); list:Refresh(); showPicked() end,
      }
    end
    mark()
    list:SetData(rows)
    fitEmpty(list)
    showPicked()
  end
end

---------------------------------------------------------------------------
-- Requests: who asked for what, and the officers' answer
---------------------------------------------------------------------------
local function requestsTab(f, nav)
  local selectedId, selected

  local card = W.Card(f, L["Bank requests"])
  HSQ.Help:Anchor("treasury.requests.list", card)
  local list = W.RichList(card.body, 40)
  list.rightWidth = 70
  list.emptyText = L["No requests. Ask for items from the Contents tab."]
  fill(list, card.body, 44)
  local askBtn = W.Button(card.body, L["Request an item"], 170, function() nav("contents") end, "stone")
  askBtn:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("treasury.requests.ask", askBtn)

  local details = W.Card(f, L["Details"])
  HSQ.Help:Anchor("treasury.requests.details", details)
  local info = wrapped(details.body)
  info:SetPoint("TOPLEFT", 0, 0)
  info:SetPoint("BOTTOMRIGHT", details.body, "BOTTOMRIGHT", 0, 32)
  local give = W.Button(details.body, L["Mark as given"], 110, function() if selected then Bank:Resolve(selected.id, true) end end, "crimson")
  give:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("treasury.requests.give", give)
  -- a declined request is a permanent record: asks first, as the Officers page does
  local decline = W.Button(details.body, L["Decline"], 90, function()
    local r = selected
    if r then W.Confirm("HSQ_BANKNO", L["Decline this bank request?"], function() Bank:Resolve(r.id, false) end) end
  end, "stone")
  decline:SetPoint("LEFT", give, "RIGHT", 6, 0)

  local function layout()
    local w, h = size(f)
    if not w then return end
    local leftW = math.floor((w - GAP) * 0.6)
    place(card, f, 0, 0, leftW, h)
    place(details, f, leftW + GAP, 0, w - leftW - GAP, h)
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local can = HSQ.Permissions:Can("store.manage")
    local me = HSQ.Members.me
    local rows, picked = {}, nil
    for _, r in ipairs(Bank:Requests()) do
      if can or r.name == me then
        local d = Items.Describe(r.item)
        local status = r.status == "waiting" and L["Waiting"] or (r.status == "given" and L["Given"] or L["Declined"])
        local row = {
          req = r, status = status, icon = d.icon, color = qualityColor(d.quality),
          title = r.count .. "x " .. (d.name or ("item " .. r.item)),
          line = r.name .. DOT .. date("%d %b", r.t) .. (r.note and r.note ~= "" and (DOT .. r.note) or ""),
          right = status, link = d.link, tooltip = { title = r.name, body = r.note },
          onClick = function() selectedId = r.id; f:Refresh() end,
        }
        if r.id == selectedId then picked = row end
        rows[#rows + 1] = row
      end
    end
    picked = picked or rows[1] -- the newest request unless another was clicked
    selected = picked and picked.req or nil
    selectedId = selected and selected.id or nil
    if picked then picked.selected = true end
    list:SetData(rows)
    fitEmpty(list)

    if picked then
      local out = {
        Theme:PageHex("heading") .. picked.title .. "|r",
        selected.name .. DOT .. W.When(selected.t),
        L["Status"] .. ": " .. picked.status,
      }
      if selected.note and selected.note ~= "" then out[#out + 1] = L["Note"] .. ": " .. selected.note end
      info:SetText(table.concat(out, "\n"))
    else
      info:SetText("")
    end
    give:SetShown(can); decline:SetShown(can)
    give:SetEnabled(selected ~= nil); decline:SetEnabled(selected ~= nil)
  end
end

---------------------------------------------------------------------------
-- Crowns: your balance and your week, how to earn, your last changes, the
-- standings, and the officers' tools
---------------------------------------------------------------------------
local SOURCE_LABEL = {
  raid = "Raid nights",
  find = "Loot Atlas finds",
  step = "First steps",
  deposit = "Gold deposits",
  contract = "Contracts",
  craft = "Crafting orders",
  award = "Officer awards",
}
local SOURCE_ICON = {
  raid = { "swords", "INV_Sword_04" }, find = { "map", "INV_Misc_Map_01" }, step = { "castlegate", "INV_Misc_Key_03" },
  deposit = { "coins", "INV_Misc_Coin_01" }, contract = { "handshake", "INV_Scroll_03" }, craft = { "hammer", "Trade_BlackSmithing" },
  award = { "laurel", "INV_Misc_Note_01" }, store = { "crate", "INV_Crate_01" },
}
local function sourceIcon(src)
  local s = SOURCE_ICON[src] or SOURCE_ICON.award
  return icon(s[1], s[2])
end

-- "How to earn": one row per way to earn that is switched on, with what it
-- pays and, where a week has a limit, how far `me` is this week.
local function earnRows(me)
  local cfg = Crowns:Config()
  local a = cfg.auto
  local week = Crowns:WeekProgress(me)
  local _, stepsDone = Crowns:Steps(me)
  local rows = {}
  local function add(src, line, right, help)
    local title = L[SOURCE_LABEL[src]]
    rows[#rows + 1] = { source = src, icon = sourceIcon(src), title = title, line = line, right = right, tooltip = { title = title, body = help } }
  end
  if a.raid > 0 and a.raidCap > 0 then
    add("raid", string.format(L["Raids: %d of %d this week"], math.min(week.raids, week.raidCap), week.raidCap), Crowns.Text(a.raid),
      L["For every raid night you attend, standby included, as soon as the raid's attendance is recorded. Nobody has to hand these out."])
  end
  if a.find > 0 and a.findCap > 0 then
    add("find", string.format(L["Finds: %d of %d this week"], math.min(week.finds, week.findCap), week.findCap), Crowns.Text(a.find),
      L["For every item you are the first in the guild to record for a dungeon or raid. Hearthsquare records drops by itself while you are inside."])
  end
  if a.step > 0 then
    add("step", string.format(L["Steps: %d of %d done"], stepsDone, #Crowns.STEPS), Crowns.Text(a.step),
      L["Once each: publish your privacy choices, link a main and an alt, sign up for an event."])
  end
  local new = Crowns.NewRules and Crowns.NewRules() -- the rules of version 1.1.0 hold
  local per100 = math.floor((tonumber(cfg.perGold) or 0) * 100 + 0.5)
  if per100 > 0 then
    add("deposit", L["Per 100 gold put in the guild bank"], Crowns.Text(per100),
      L["An officer pays these out from the bank's money log, within a daily and a weekly limit."]
        .. (new and (" " .. L["Alts count with their main."]) or ""))
  end
  local contract = type(cfg.contract) == "table" and cfg.contract or {}
  local lo, hi
  for _, cat in ipairs(HSQ.Contracts and HSQ.Contracts.CATEGORIES or {}) do
    local v = tonumber(contract[cat]) or 0
    if v > 0 then lo, hi = math.min(lo or v, v), math.max(hi or v, v) end
  end
  if hi then
    add("contract", L["Paid when the job is done"], lo == hi and Crowns.Text(hi) or string.format(L["%d to %d"], lo, hi),
      L["Help with a request on the Bounty Board in the Barracks. The poster confirms it and an officer pays. A bounty comes on top."])
  end
  if (tonumber(cfg.craft) or 0) > 0 then
    add("craft", L["Paid when the order is filled"], Crowns.Text(cfg.craft),
      L["Fill a guildmate's crafting order in Artisan's Row. A reward they offered comes on top."])
  end
  add("award", L["Given by an officer"], "", L["For anything else that helps the guild. Officers give these by hand."]
    .. (new and (" " .. string.format(L["At most %s a week for one member."], Crowns.Text(Crowns.HAND_WEEK_MAX))) or ""))
  return rows
end

local function crownsTab(f)
  local officer = false
  local view = "lately" -- what the right-hand card shows: "lately", "standings" or "tools" (officers)
  local tiles = {
    W.StatTile(f, icon("crowncoin", "INV_Misc_Coin_02"), L["Your Crowns"]),
    tileTip(W.StatTile(f, icon("check", "INV_Misc_Coin_04"), L["Free to spend"])),
    tileTip(W.StatTile(f, icon("plus", "INV_Misc_Coin_01"), L["Earned this week"])),
    tileTip(W.StatTile(f, icon("coins", "INV_Misc_Coin_03"), L["Spent this week"])),
  }

  HSQ.Help:Anchor("treasury.crowns.tiles", tiles[1], tiles[4])

  -- how to earn, with my week so far
  local earn = W.Card(f, L["How to earn"])
  HSQ.Help:Anchor("treasury.crowns.earn", earn)
  local earnList = W.RichList(earn.body, 40) -- (two lines and a picture: a title, and under it what it pays)
  earnList.rightWidth = 76
  fill(earnList, earn.body)

  -- the right-hand card: its heading is a menu
  local side = W.Card(f, "")
  HSQ.Help:Anchor("treasury.crowns.side", side)
  local function box()
    local fr = CreateFrame("Frame", nil, side.body)
    fr:SetAllPoints()
    return fr
  end
  local latelyBox, standBox, toolsBox = box(), box(), box()
  local viewPick = W.Cycle(side, 170, { { value = "lately", label = "Lately" }, { value = "standings", label = "Standings" } }, function(v)
    view = v
    f:Refresh()
  end)
  viewPick:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -7)
  HSQ.Help:Anchor("treasury.crowns.view", viewPick)

  -- my last changes
  local lately = W.RichList(latelyBox, 36)
  lately.rightWidth = 44
  lately.emptyText = L["Nothing yet. What you earn and spend shows up here."]
  fill(lately, latelyBox)

  local list = W.RichList(standBox, 36)
  list.rightWidth = 60
  list.emptyText = L["No Crowns yet. Earn them by helping the guild."]
  fill(list, standBox)

  -- officers: reward a member for an activity from the guild's list (the
  -- amount is the list's, never typed) and pay Crowns for gold deposits. The
  -- Guild Master can also give or take a free amount: a correction.
  local b = toolsBox
  local act = Crowns.ACTS[1].key
  local amountBox = W.EditBox(b, 70)
  amountBox:SetPoint("TOPRIGHT", b, "TOPRIGHT", 0, -16)
  amountBox:SetMaxLetters(7)
  W.Label(b, L["Amount"], amountBox)
  -- an activity from the list: what it pays stands where the box would be
  local pays = W.Text(b, "", "GameFontHighlight", "RIGHT")
  pays:SetPoint("RIGHT", amountBox, "RIGHT", -2, 0)
  pays:SetWidth(84)
  pays:SetWordWrap(false)
  local nameBox = W.EditBox(b, 120)
  nameBox:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -16)
  nameBox:SetPoint("RIGHT", amountBox, "LEFT", -8, 0)
  W.Label(b, L["Player"], nameBox)
  tabOrder(nameBox, amountBox)
  local give = W.Button(b, L["Give"], 70, function()
    local n = HSQ.Members:Typed(nameBox:GetText())
    if not n then return end
    local ok, why
    if act == "fix" then
      ok, why = Crowns:Correct(n, tonumber(amountBox:GetText() or ""))
    else
      ok, why = Crowns:Reward(n, act)
    end
    if not ok then HSQ:Print(L["Couldn't save: "] .. tostring(why)) return end
    amountBox:SetText("")
  end, "crimson")
  give:SetPoint("TOPRIGHT", amountBox, "BOTTOMRIGHT", 0, -24)
  HSQ.Help:Anchor("treasury.crowns.give", give)
  local function actOptions()
    local opts = {}
    for i, a in ipairs(Crowns.ACTS) do opts[i] = { value = a.key, label = a.label } end
    if HSQ.Permissions:Can("rights.edit") then opts[#opts + 1] = { value = "fix", label = "Correction" } end
    return opts
  end
  local actBtn
  local function showAmount()
    local fix = act == "fix"
    amountBox:SetShown(fix)
    amountBox.label:SetShown(fix)
    pays:SetShown(not fix)
    if not fix then pays:SetText(Crowns.Text(Crowns:Config().acts[act] or 0)) end
  end
  actBtn = W.Cycle(b, 160, actOptions(), function(v) act = v; showAmount() end)
  actBtn:SetPoint("TOPLEFT", nameBox, "BOTTOMLEFT", 0, -24)
  actBtn:SetPoint("RIGHT", give, "LEFT", -8, 0)
  W.Label(b, L["Activity"], actBtn)
  W.AttachHelp(actBtn, function()
    local body = L["What the member did. The guild's list sets what it pays. The Guild Master changes the list on the Economy tab."]
    if Crowns.NewRules and Crowns.NewRules() then
      body = body .. "\n" .. string.format(L["At most %s a week for one member."], Crowns.Text(Crowns.HAND_WEEK_MAX)) .. " " .. L["Alts count with their main."]
    end
    return L["Activity"], body
  end)
  local function refreshTools()
    if act == "fix" and not HSQ.Permissions:Can("rights.edit") then act = Crowns.ACTS[1].key end
    actBtn:SetOptions(actOptions())
    actBtn:SetValue(act)
    showAmount()
  end

  local rule = W.Divider(b)
  rule:SetPoint("TOPLEFT", actBtn, "BOTTOMLEFT", 0, -10)
  rule:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  local depHead = W.Text(b, L["Gold deposits"], "GameFontNormalSmall")
  depHead:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 2, -8)
  depHead:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  depHead:SetWordWrap(false)
  local payDep = W.Button(b, L["Pay deposit Crowns"], 170, function()
    HSQ:Print(string.format(L["Deposits paid in Crowns: %d."], Crowns:PayDeposits()))
  end, "stone")
  payDep:SetPoint("BOTTOMLEFT", 0, 0)
  W.AttachHelp(payDep, function()
    local body = L["Pays Crowns for gold deposits in the bank's money log (open the bank first). Each deposit is paid only once, within the daily and weekly caps."]
    if Crowns.NewRules and Crowns.NewRules() then body = body .. "\n" .. L["Alts count with their main."] end
    return L["Pay deposit Crowns"], body
  end)
  local depList = W.RichList(b, 36)
  depList.rightWidth = 50
  depList.emptyText = L["Nothing waiting. (Open the guild bank to read new deposits.)"]
  depList:SetPoint("TOPLEFT", depHead, "BOTTOMLEFT", -2, -6)
  depList:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 44)

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local leftW = math.floor((w - GAP) * 0.54)
    local rightW = w - leftW - GAP
    place(earn, f, 0, top, leftW, h - top)
    place(side, f, leftW + GAP, top, rightW, h - top)
    viewPick:SetWidth(math.max(120, math.min(190, rightW - 20)))
    fitEmpty(lately, rightW - 24)
    fitEmpty(list, rightW - 24)
    fitEmpty(depList, rightW - 24)
  end
  f:SetScript("OnSizeChanged", layout)
  f.parts = { tiles = tiles, earn = earnList, lately = lately, standings = list, view = viewPick,
    name = nameBox, act = actBtn, amount = amountBox, pays = pays, give = give }

  function f:Refresh()
    officer = HSQ.Permissions:Can("store.manage") and true or false
    if view == "tools" and not officer then view = "lately" end
    local views = { { value = "lately", label = "Lately" }, { value = "standings", label = "Standings" } }
    if officer then views[3] = { value = "tools", label = "Officer tools" } end
    viewPick:SetOptions(views)
    viewPick:SetValue(view)
    latelyBox:SetShown(view == "lately")
    standBox:SetShown(view == "standings")
    toolsBox:SetShown(view == "tools")
    if view == "tools" then refreshTools() end
    layout()

    local me = HSQ.Members.me
    local balance, free = me and Crowns:Balance(me) or 0, me and Crowns:Available(me) or 0
    local week = Crowns:Earnings(me, Crowns.WeekStart(Util.Now()))
    tiles[1]:Set(balance)
    tiles[2]:Set(free)
    tiles[2].tipTitle = L["Set aside"] .. ": " .. (balance - free)
    tiles[2].tipBody = L["Crowns you promised as a bounty or a crafting reward. They are held until the job is done."]
    tiles[3]:Set(week.total)
    local from = {}
    for _, src in ipairs(Crowns.SOURCES) do
      if week[src] > 0 then from[#from + 1] = L[SOURCE_LABEL[src]] .. ": " .. week[src] end
    end
    tiles[3].tipTitle, tiles[3].tipBody = L["Earned this week"], #from > 0 and table.concat(from, "\n") or L["Nothing yet this week."]
    tiles[4]:Set(week.spent)
    tiles[4].tipTitle, tiles[4].tipBody = L["Spent this week"], L["Store orders, and bounties and rewards you paid out."]

    earnList:SetData(earnRows(me))

    -- my last changes, newest first
    local rows = {}
    for _, x in ipairs(Crowns:Lately(me, 30)) do
      rows[#rows + 1] = {
        icon = sourceIcon(x.src), title = x.text,
        line = date("%d %b", x.t) .. ((x.src == "find" and x.ref) and (DOT .. x.ref) or ""),
        right = (x.v > 0 and "+" or "") .. x.v,
        tooltip = { title = x.text, body = W.When(x.t) },
      }
    end
    lately:SetData(rows)
    fitEmpty(lately)

    -- standings (a stranger who only ever joined a raid night is left out)
    local sorted = {}
    for name, r in pairs(Crowns:Standings()) do
      local guest = false
      if r.spent == 0 and not HSQ.Members:Get(name) then
        local e = Crowns:Earnings(name)
        guest = e.total > 0 and e.raid == e.total
      end
      if not guest then sorted[#sorted + 1] = { name = name, r = r } end
    end
    table.sort(sorted, function(x, y)
      if x.r.balance ~= y.r.balance then return x.r.balance > y.r.balance end
      return x.name < y.name
    end)
    rows = {}
    for i, x in ipairs(sorted) do
      local name = x.name
      local row = {
        title = string.format("%d. %s", i, name),
        line = L["Earned"] .. " " .. x.r.earned .. DOT .. L["Spent"] .. " " .. x.r.spent,
        right = tostring(x.r.balance),
      }
      if officer then
        row.onClick = function()
          nameBox:SetText(name)
          view = "tools"
          f:Refresh()
        end
        row.tooltip = { title = name, body = L["Click to put this name in the Player box."] }
      end
      rows[#rows + 1] = person(row, name)
    end
    list:SetData(rows)
    fitEmpty(list)

    if not officer then return end
    local pending = Crowns:PendingDeposits()
    depHead:SetText(#pending > 0 and string.format(L["Deposits waiting to be paid: %d"], #pending) or L["Gold deposits"])
    rows = {}
    for _, p in ipairs(pending) do
      rows[#rows + 1] = person({ title = p.name, line = Bank.FormatGold(p.gold), right = "+" .. p.crowns }, p.name)
    end
    depList:SetData(rows)
    fitEmpty(depList)
    payDep:SetEnabled(#pending > 0)
  end
end

---------------------------------------------------------------------------
-- Store: rewards, the picked reward, orders, and the officers' reward form
---------------------------------------------------------------------------
local function storeTab(f)
  local officer = false
  local mode = "view"          -- "view": details and orders; "form": the reward form
  local editing                -- the reward being edited in the form (nil = a new one)
  local selectedId, selected   -- the picked reward
  local orderView, viewChosen = "mine", false
  local orderId, order         -- the picked waiting order (officers)
  local orderItem = ""

  -- rewards
  local shop = W.Card(f, L["Rewards"])
  HSQ.Help:Anchor("treasury.store.list", shop)
  local list = W.RichList(shop.body, 40)
  list.rightWidth = 70
  list.emptyText = L["The store is empty. Officers add rewards here."]
  fill(list, shop.body)

  -- the picked reward
  local details = W.Card(f, L["Reward"])
  HSQ.Help:Anchor("treasury.store.details", details)
  details.title:SetPoint("RIGHT", details, "RIGHT", -14, 0)
  details.title:SetWordWrap(false)
  local info = wrapped(details.body)
  info:SetPoint("TOPLEFT", 0, 0)
  info:SetPoint("BOTTOMRIGHT", details.body, "BOTTOMRIGHT", 0, 30)
  local buy = W.Button(details.body, L["Buy"], 70, function()
    local it = selected
    if not it then return end
    W.Confirm("HSQ_BUY", string.format(L["Buy %s for %s?"], it.name, Crowns.Text(it.price)), function()
      local ok, why = Crowns:Buy(it.id, 1)
      HSQ:Print(ok and (it.kind == "cosmetic" and L["Unlocked. Choose it when you design your page."] or L["Ordered. An officer will hand it over in game."])
        or tostring(why))
    end)
  end, "crimson")
  buy:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("treasury.store.buy", buy)

  -- orders: your own, and for officers the ones waiting to be handed out
  local orders = W.Card(f, L["Your orders"])
  HSQ.Help:Anchor("treasury.store.orders", orders)
  local olist = W.RichList(orders.body, 36)
  olist.rightWidth = 70
  fill(olist, orders.body)
  local viewPick = W.Cycle(orders, 160, { { value = "mine", label = "Your orders" }, { value = "waiting", label = "Waiting orders" } }, function(v)
    orderView, viewChosen = v, true
    f:Refresh()
  end)
  viewPick:SetPoint("TOPRIGHT", orders, "TOPRIGHT", -10, -7)
  local fillBtn = W.Button(orders.body, L["Mark as given"], 110, function()
    if order then Crowns:Resolve(order.id, true) end
  end, "crimson")
  fillBtn:SetPoint("BOTTOMLEFT", 0, 0)
  local declineBtn = W.Button(orders.body, L["Decline"], 90, function()
    local o = order
    if not o then return end
    W.Confirm("HSQ_ORDERNO", string.format(L["Decline %s's order for %s? They get their Crowns back."], o.name, orderItem), function()
      Crowns:Resolve(o.id, false)
    end)
  end, "stone")
  declineBtn:SetPoint("LEFT", fillBtn, "RIGHT", 6, 0)

  -- officers: add or change a reward
  local form = W.Card(f, L["Add a reward"])
  local fb = form.body
  local fName = W.EditBox(fb, 200)
  fName:SetPoint("TOPLEFT", 0, -16)
  fName:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  fName:SetMaxLetters(60)
  W.Label(fb, L["Name"], fName)
  local fPrice = numberBox(fb, 100)
  fPrice:SetPoint("TOPLEFT", fName, "BOTTOMLEFT", 0, -24)
  W.Label(fb, L["Price"], fPrice)
  local kind = "goods"
  local cosKey = Crowns.COSMETICS[1].key -- the cosmetic a "Cosmetic" reward unlocks
  local arrange
  -- a cosmetic reward is named after what it unlocks, until the officer types a name of their own
  local function nameCosmetic(old)
    local name = Util.Trim(fName:GetText() or "")
    if name == "" or (old and name == Crowns.CosmeticName(old)) then fName:SetText(Crowns.CosmeticName(cosKey)) end
  end
  local fKind = W.Cycle(fb, 150, { { value = "goods", label = "Bank goods" }, { value = "gold", label = "Gold" },
    { value = "cosmetic", label = "Cosmetic" }, { value = "custom", label = "Custom reward" } }, function(v)
    kind = v
    if v == "cosmetic" then nameCosmetic(nil) end
    arrange()
  end)
  fKind:SetPoint("TOPLEFT", fPrice, "TOPRIGHT", 8, 0)
  fKind:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  W.Label(fb, L["Type"], fKind)
  -- which cosmetic: picked from the catalogue, never typed
  local catalogue = {}
  for _, c in ipairs(Crowns.COSMETICS) do catalogue[#catalogue + 1] = { value = c.key, label = Crowns.CosmeticName(c.key) } end
  local fCos = W.Dropdown(fb, 200, catalogue, function(v)
    local old = cosKey
    cosKey = v
    nameCosmetic(old)
  end)
  fCos:SetPoint("TOPLEFT", fPrice, "BOTTOMLEFT", 0, -24)
  fCos:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  W.Label(fb, L["Unlocks"], fCos)
  W.AttachHelp(fCos, L["Unlocks"], L["What the buyer gets: a page frame, a mark beside their name or a line under it. It is theirs the moment they buy it."])
  local fStock = numberBox(fb, 100)
  W.Label(fb, L["In stock"], fStock)
  -- the "Unlocks" menu takes a row of its own, only for cosmetic rewards
  arrange = function()
    local cosmetic = kind == "cosmetic"
    fCos:SetShown(cosmetic)
    fCos.label:SetShown(cosmetic)
    fStock:ClearAllPoints()
    fStock:SetPoint("TOPLEFT", cosmetic and fCos or fPrice, "BOTTOMLEFT", 0, -24)
  end
  arrange()
  W.AttachHelp(fStock, L["In stock"], L["How many the guild can hand out. Leave it empty for no limit."])
  local fLimit = numberBox(fb, 100, 3)
  fLimit:SetPoint("TOPLEFT", fStock, "TOPRIGHT", 8, 0)
  W.Label(fb, L["Limit per person"], fLimit)
  W.AttachHelp(fLimit, function()
    local body = L["How many one member may buy. Leave it empty for no limit."]
    if Crowns.NewRules and Crowns.NewRules() then body = body .. "\n" .. L["Alts count with their main."] end
    return L["Limit per person"], body
  end)
  local fDesc = W.EditBox(fb, 200)
  fDesc:SetPoint("TOPLEFT", fStock, "BOTTOMLEFT", 0, -24)
  fDesc:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  fDesc:SetMaxLetters(120)
  W.Label(fb, L["Description (optional)"], fDesc)
  tabOrder(fName, fPrice, fStock, fLimit, fDesc)
  local helper = wrapped(fb, "GameFontDisableSmall")
  helper:SetPoint("TOPLEFT", fDesc, "BOTTOMLEFT", 2, -10)
  helper:SetPoint("RIGHT", fb, "RIGHT", 0, 0)

  local function openForm(item)
    editing, mode = item, "form"
    form:SetTitle(item and L["Edit reward"] or L["Add a reward"])
    fName:SetText(item and item.name or "")
    fPrice:SetText(item and tostring(item.price) or "")
    kind = item and item.kind or "goods"
    fKind:SetValue(kind)
    cosKey = (item and item.kind == "cosmetic" and Crowns.Cosmetic(item.key)) and item.key or Crowns.COSMETICS[1].key
    fCos:SetValue(cosKey)
    arrange()
    fStock:SetText(item and item.stock and tostring(item.stock) or "")
    fLimit:SetText(item and item.limit and tostring(item.limit) or "")
    fDesc:SetText(item and item.desc or "")
    f:Refresh()
  end
  local save = W.Button(fb, L["Save"], 100, function()
    local name = Util.Trim(fName:GetText() or "")
    local price = tonumber(fPrice:GetText() or "")
    if name == "" or not price then HSQ:Print(L["Enter a name and a price."]) return end
    -- the same record the old one-line form made, plus the optional extras
    local item = { name = name, price = price, kind = kind, stock = tonumber(fStock:GetText() or ""),
      key = kind == "cosmetic" and cosKey or nil }
    local limit = tonumber(fLimit:GetText() or "")
    if limit and limit > 0 then item.limit = limit
    elseif kind == "cosmetic" then item.limit = 1 end -- owning it twice is Crowns wasted
    local desc = Util.Trim(fDesc:GetText() or "")
    if desc ~= "" then item.desc = desc end
    if editing then item.id = editing.id end
    local ok, why = Crowns:SaveItem(item)
    if not ok then HSQ:Print(L["Couldn't save: "] .. tostring(why)) return end
    selectedId, mode, editing = item.id, "view", nil
    f:Refresh()
  end, "crimson")
  save:SetPoint("BOTTOMLEFT", 0, 0)
  local cancel = W.Button(fb, L["Cancel"], 100, function() mode, editing = "view", nil; f:Refresh() end, "stone")
  cancel:SetPoint("LEFT", save, "RIGHT", 6, 0)

  local add = W.Button(shop.body, L["Add reward"], 130, function() openForm(nil) end, "stone")
  add:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("treasury.store.add", add)
  local edit = W.Button(details.body, L["Edit"], 64, function() if selected then openForm(selected) end end, "stone")
  edit:SetPoint("LEFT", buy, "RIGHT", 6, 0)
  local remove = W.Button(details.body, L["Remove reward"], 130, function()
    local it = selected
    if it then W.Confirm("HSQ_STOREDEL", string.format(L["Remove %s from the store?"], it.name), function() Crowns:DeleteItem(it.id) end) end
  end, "quiet")
  remove:SetPoint("LEFT", edit, "RIGHT", 6, 0)

  local function layout()
    local w, h = size(f)
    if not w then return end
    local leftW = math.floor((w - GAP) * 0.5)
    local x, rightW = leftW + GAP, w - leftW - GAP
    place(shop, f, 0, 0, leftW, h)
    fill(list, shop.body, officer and 44 or 12)
    local top = math.max(150, math.floor(h * 0.4))
    place(details, f, x, 0, rightW, top)
    place(orders, f, x, top + GAP, rightW, h - top - GAP)
    fill(olist, orders.body, (officer and orderView == "waiting") and 44 or 12)
    place(form, f, x, 0, rightW, h)
    fitEmpty(list, leftW - 24)
    fitEmpty(olist, rightW - 24)
  end
  f:SetScript("OnSizeChanged", layout)
  f.parts = { rewards = list, orders = olist, add = add, name = fName, price = fPrice, kind = fKind, unlocks = fCos, save = save, buy = buy }

  function f:Refresh()
    officer = HSQ.Permissions:Can("store.manage") and true or false
    if not officer then mode, editing, orderView = "view", nil, "mine" end
    local me = HSQ.Members.me
    local items, allOrders = Crowns:StoreItems(), Crowns:Orders()
    if officer and not viewChosen then
      -- officers start on the orders that need them, when there are any
      orderView = "mine"
      for _, o in ipairs(allOrders) do if o.status == "waiting" then orderView = "waiting"; break end end
    end
    layout()
    form:SetShown(mode == "form")
    details:SetShown(mode ~= "form")
    orders:SetShown(mode ~= "form")
    add:SetShown(officer); edit:SetShown(officer); remove:SetShown(officer)
    helper:SetText(string.format(L["Price helper: 1 week of activity = %s"], Crowns.Text(Crowns:SuggestPrice(1))))

    -- rewards (the first one is picked until another is clicked)
    local names, kinds = {}, {}
    selected = nil
    for _, it in ipairs(items) do
      names[it.id], kinds[it.id] = it.name, it.kind
      if it.id == selectedId then selected = it end
    end
    selected = selected or items[1]
    selectedId = selected and selected.id or nil
    local rows = {}
    for _, it in ipairs(items) do
      rows[#rows + 1] = {
        icon = kindIcon(it.kind), title = it.name,
        line = kindName(it.kind) .. (it.left and (DOT .. string.format(L["%d left"], it.left)) or ""),
        right = Crowns.Text(it.price), selected = it.id == selectedId,
        onClick = function() selectedId = it.id; f:Refresh() end,
      }
    end
    list:SetData(rows)
    fitEmpty(list)

    -- the picked reward
    local owned = false
    if selected then
      details:SetTitle(selected.name)
      local out = { kindName(selected.kind) .. (selected.left and (DOT .. string.format(L["%d left"], selected.left)) or "") }
      local unlocks = selected.kind == "cosmetic" and Crowns.Cosmetic(selected.key) or nil
      if unlocks then
        owned = me ~= nil and Crowns:Owns(me, selected.key)
        out[1] = out[1] .. DOT .. Crowns.CosmeticName(selected.key)
        out[#out + 1] = owned and L["This one is yours. Choose it when you design your page."]
          or L["Yours the moment you buy it. You choose it when you design your page."]
      elseif type(selected.limit) == "number" then
        out[#out + 1] = string.format(L["Limit: %d per person."], selected.limit)
      end
      if selected.desc and selected.desc ~= "" then out[#out + 1] = selected.desc end
      local free = me and Crowns:Available(me) or 0
      out[#out + 1] = Crowns.Text(selected.price) .. ". " .. Util.Plural(free, L["You have 1 Crown to spend."], L["You have %d Crowns to spend."])
      info:SetText(table.concat(out, "\n"))
    else
      details:SetTitle(L["Reward"])
      info:SetText("")
    end
    buy:SetEnabled(selected ~= nil and not owned); edit:SetEnabled(selected ~= nil); remove:SetEnabled(selected ~= nil)

    -- orders
    local waitingView = officer and orderView == "waiting"
    orders:SetTitle(officer and L["Store orders"] or L["Your orders"])
    viewPick:SetShown(officer)
    viewPick:SetValue(orderView)
    rows, order = {}, nil
    for _, o in ipairs(allOrders) do
      local show
      if waitingView then show = o.status == "waiting" else show = o.name == me end
      if show then
        local status
        if o.status == "waiting" then status = kinds[o.item] == "cosmetic" and L["Unlocked!"] or L["Waiting"]
        else status = o.status == "filled" and L["Given"] or L["Declined"] end
        local when = date("%d %b", o.t)
        local row = {
          order = o, icon = kindIcon(kinds[o.item]),
          title = (o.qty > 1 and (o.qty .. "x ") or "") .. (names[o.item] or L["unknown"]),
          line = waitingView and (o.name .. DOT .. when) or (when .. DOT .. status),
          right = HSQ.Util.Plural(o.price, L["1 Crown"], L["%d Crowns"]),
        }
        if waitingView then
          row.onClick = function() orderId = o.id; f:Refresh() end
          if o.id == orderId then order = o end
        end
        rows[#rows + 1] = row
      end
    end
    if waitingView then
      order = order or (rows[1] and rows[1].order) -- the newest unless another was clicked
      orderId = order and order.id or nil
      orderItem = order and (names[order.item] or L["unknown"]) or ""
      for _, row in ipairs(rows) do row.selected = row.order == order end
    end
    olist:SetData(rows)
    fitEmpty(olist)
    fillBtn:SetShown(waitingView); declineBtn:SetShown(waitingView)
    fillBtn:SetEnabled(order ~= nil); declineBtn:SetEnabled(order ~= nil)
  end
end

---------------------------------------------------------------------------
-- Economy (officers): are Crowns earned and spent in balance?
---------------------------------------------------------------------------
-- The numbers of automatic earning, in the order they are shown and edited.
local AUTO_FIELDS = {
  { key = "raid", label = "Raid night", help = "Crowns for each raid night attended." },
  { key = "raidCap", label = "Raid nights a week", help = "How many raid nights pay in one week." },
  { key = "find", label = "Loot Atlas find", help = "Crowns for each item recorded first." },
  { key = "findCap", label = "Finds a week", help = "How many finds pay in one week." },
  { key = "step", label = "First step", help = "Crowns for each first step, paid once." },
}
local function economyTab(f)
  -- shown instead of the page to anyone who may not manage the store
  local closed = W.Card(f, L["Officers only"])
  local closedNote = wrapped(closed.body, "GameFontHighlight")
  closedNote:SetPoint("TOPLEFT", 0, 0)
  closedNote:SetPoint("RIGHT", closed.body, "RIGHT", 0, 0)
  closedNote:SetText(L["This page shows officers how Crowns are earned and spent."])

  local page = CreateFrame("Frame", nil, f)
  page:SetAllPoints()
  local tiles = {
    tileTip(W.StatTile(page, icon("plus", "INV_Misc_Coin_01"), L["Given out"])),
    tileTip(W.StatTile(page, icon("coins", "INV_Misc_Coin_03"), L["Spent"])),
    W.StatTile(page, icon("crowncoin", "INV_Misc_Coin_02"), L["In circulation"]),
    tileTip(W.StatTile(page, icon("people", "INV_Misc_GroupNeedMore"), L["Typical balance"])),
  }
  tiles[4].tipTitle, tiles[4].tipBody = L["Typical balance"], L["Half the members have more Crowns than this, half have fewer."]

  HSQ.Help:Anchor("treasury.economy.tiles", tiles[1], tiles[4])

  local mode = "view" -- "view": spending and what was bought; "form": the automatic numbers
  local rules = W.Card(page, L["Earning rules"])
  HSQ.Help:Anchor("treasury.economy.rules", rules)
  local ruleList = W.List(rules.body, { { key = "what", label = "Earned for", width = 190 }, { key = "crowns", label = "Crowns", width = 60, align = "RIGHT" } })
  ruleList:SetPoint("TOPLEFT", 0, 0)
  ruleList:SetPoint("BOTTOMRIGHT", rules.body, "BOTTOMRIGHT", 0, 30)

  -- The Crowns nobody hands out: five numbers, each with a line of help.
  local form = W.Card(page, L["Automatic earning"])
  local ROW_H = 40
  local fields = {}
  for i, spec in ipairs(AUTO_FIELDS) do
    local box = numberBox(form.body, 56, 4)
    box:SetPoint("TOPRIGHT", form.body, "TOPRIGHT", 0, -(i - 1) * ROW_H)
    local name = W.Text(form.body, L[spec.label], "GameFontNormalSmall")
    name:SetPoint("TOPLEFT", form.body, "TOPLEFT", 0, -(i - 1) * ROW_H - 1)
    name:SetPoint("RIGHT", box, "LEFT", -8, 0)
    name:SetWordWrap(false)
    local help = wrapped(form.body, "GameFontDisableSmall")
    help:SetSpacing(1)
    help:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
    help:SetPoint("RIGHT", box, "LEFT", -8, 0)
    help:SetText(L[spec.help])
    W.AttachHelp(box, L[spec.label], L[spec.help])
    fields[i] = { key = spec.key, box = box }
  end
  local boxes = {}
  for i, fld in ipairs(fields) do boxes[i] = fld.box end
  tabOrder(unpack(boxes))
  local formNote = wrapped(form.body, "GameFontDisableSmall")
  formNote:SetPoint("TOPLEFT", form.body, "TOPLEFT", 0, -#AUTO_FIELDS * ROW_H - 2)
  formNote:SetPoint("RIGHT", form.body, "RIGHT", 0, 0)
  formNote:SetText(L["0 switches a source off. A change counts from now on: nobody's earlier Crowns change."])
  -- The most each of the five numbers can be (from version 1.1.0 on one
  -- activity pays at most Crowns.ACT_MAX): as the list of rules has it.
  local function autoMax()
    local out = {}
    for _, r in ipairs(Crowns:Rules()) do
      local key = r.key:match("^auto%.(%w+)$")
      if key then out[key] = r.max end
    end
    return out
  end
  local function fillForm()
    local a = Crowns:Config().auto
    for _, fld in ipairs(fields) do fld.box:SetText(tostring(a[fld.key])) end
    local note = L["0 switches a source off. A change counts from now on: nobody's earlier Crowns change."]
    if Crowns.NewRules and Crowns.NewRules() then
      note = note .. " " .. string.format(L["One activity pays at most %s."], Crowns.Text(Crowns.ACT_MAX))
    end
    formNote:SetText(note)
  end
  local saveAuto = W.Button(form.body, L["Save"], 100, function()
    local cfg = Crowns:Config()
    local max = (Crowns.NewRules and Crowns.NewRules()) and autoMax() or {}
    for _, fld in ipairs(fields) do
      local n = tonumber((fld.box:GetText() or ""):match("%d+"))
      -- (a number above its ceiling would count as the ceiling anyway)
      if n then cfg.auto[fld.key] = math.min(n, max[fld.key] or n) end
    end
    local ok, why = Crowns:SaveConfig(cfg)
    if not ok then HSQ:Print(L["Couldn't save: "] .. tostring(why)) return end
    HSQ:Print(L["Saved. The new numbers count from now on."])
    mode = "view"
    f:Refresh()
  end, "crimson")
  saveAuto:SetPoint("BOTTOMLEFT", 0, 0)
  W.AttachHelp(saveAuto, L["Automatic earning"], L["0 switches a source off. A change counts from now on: nobody's earlier Crowns change."])
  local cancelAuto = W.Button(form.body, L["Cancel"], 100, function() mode = "view"; f:Refresh() end, "stone")
  cancelAuto:SetPoint("LEFT", saveAuto, "RIGHT", 6, 0)
  local change = W.Button(rules.body, L["Change automatic earning"], 200, function()
    mode = "form"
    fillForm()
    f:Refresh()
  end, "stone")
  change:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("treasury.economy.change", change)
  -- who may change the list, said where the list is
  local ruleNote = W.Text(rules.body, "", "GameFontDisableSmall")
  ruleNote:SetPoint("BOTTOMLEFT", 2, 8)
  ruleNote:SetPoint("RIGHT", rules.body, "RIGHT", 0, 0)
  ruleNote:SetWordWrap(false)
  -- one number of the list, asked in a small pop-up (the Guild Master only)
  local function askRule(r)
    W.AskCount(string.format(L["%s: how many? It counts from now on."], L[r.label]), r.v, function(n)
      local ok, why = Crowns:SetRule(r.key, n)
      if not ok then HSQ:Print(L["Couldn't save: "] .. tostring(why)) return end
      HSQ:Print(L["Saved. The new numbers count from now on."])
      f:Refresh()
    end, math.min(r.max, 9999), 0)
  end

  local health = W.Card(page, "")
  HSQ.Help:Anchor("treasury.economy.health", health)
  local meter = W.Meter(health.body, 200, 18)
  meter:SetPoint("TOPLEFT", 0, 0)
  local advice = wrapped(health.body)
  advice:SetPoint("TOPLEFT", meter, "BOTTOMLEFT", 0, -8)
  advice:SetPoint("BOTTOMRIGHT", health.body, "BOTTOMRIGHT", 0, 0)

  local bought = W.Card(page, L["Bought from the store"])
  HSQ.Help:Anchor("treasury.economy.bought", bought)
  local list = W.RichList(bought.body, 36)
  list.rightWidth = 80
  fill(list, bought.body)

  local function layout()
    local w, h = size(f)
    if not w then return end
    place(closed, f, 0, 0, w, math.min(h, 110))
    W.LayoutTiles(page, tiles, GAP, 0)
    local top = TILE_H + GAP
    local leftW = math.floor((w - GAP) * 0.5)
    local x, rightW = leftW + GAP, w - leftW - GAP
    place(rules, page, 0, top, leftW, h - top)
    place(health, page, x, top, rightW, 124)
    meter:SetWidth(math.max(40, rightW - 24))
    place(bought, page, x, top + 124 + GAP, rightW, h - top - 124 - GAP)
    place(form, page, x, top, rightW, h - top)
    -- the note under the five numbers shows when the card is tall enough for it
    formNote:SetShown(h - top - 46 >= #AUTO_FIELDS * ROW_H + 30 + 34)
    fitEmpty(list, rightW - 24)
  end
  f:SetScript("OnSizeChanged", layout)
  f.parts = { rules = ruleList, fields = fields, save = saveAuto, change = change }

  function f:Refresh()
    local can = HSQ.Permissions:Can("store.manage") and true or false
    if not can then mode = "view" end
    closed:SetShown(not can)
    page:SetShown(can)
    layout()
    form:SetShown(mode == "form")
    health:SetShown(mode ~= "form")
    bought:SetShown(mode ~= "form")
    if not can then return end

    local h = Crowns:Health(4)
    local period = string.format(L["Last %d weeks"], h.weeks)
    local total = 0
    for _, r in pairs(Crowns:Standings()) do total = total + r.balance end
    tiles[1]:Set(h.issued); tiles[1].tipTitle, tiles[1].tipBody = period, string.format(L["Crowns given out: %d"], h.issued)
    tiles[2]:Set(h.spent); tiles[2].tipTitle, tiles[2].tipBody = period, string.format(L["Crowns spent: %d"], h.spent)
    tiles[3]:Set(total)
    tiles[4]:Set(h.median)

    -- what every activity pays: the whole list, group by group. The Guild
    -- Master clicks a line to change its number; nobody else can.
    local gm = HSQ.Permissions:Can("rights.edit") and true or false
    if not gm then mode = "view" end
    change:SetShown(gm)
    ruleNote:SetShown(not gm)
    ruleNote:SetText(L["Only the Guild Master can change these numbers."])
    local rows = {}
    local new = Crowns.NewRules and Crowns.NewRules() -- version 1.1.0: the ceilings are shown
    for _, r in ipairs(Crowns:Rules()) do
      if r.head then rows[#rows + 1] = { what = HSQ.Theme:PageHex("gold") .. L[r.head] .. "|r", crowns = "", head = true } end
      local body = L[r.help]
      if r.fixed then
        -- a built-in number: shown, never changed
        rows[#rows + 1] = { what = L[r.label], crowns = r.v, rule = r.key, tooltip = { title = L[r.label], body = body } }
      else
        if new then body = body .. "\n" .. string.format(L["The most this can be is %d."], r.max) end
        local row = { what = L[r.label], crowns = r.v, rule = r.key,
          tooltip = { title = L[r.label], body = body .. (gm and ("\n" .. L["Click to change the number."]) or "") } }
        if gm then row.onClick = function() askRule(r) end end
        rows[#rows + 1] = row
      end
    end
    ruleList:SetData(rows)

    -- spent against given out
    health:SetTitle(period)
    meter:Set(h.issued > 0 and h.spent / h.issued or 0, string.format(L["%d of %d spent"], h.spent, h.issued), not h.warning and h.issued > 0)
    advice:SetText(h.warning or (h.issued > 0 and L["Spending is keeping up with earning."] or ""))

    -- what members bought in that time
    local now, span = Util.Now(), h.weeks * 7 * 86400
    local names, kinds = {}, {}
    for _, it in ipairs(Crowns:StoreItems()) do names[it.id], kinds[it.id] = it.name, it.kind end
    local byItem, sold = {}, {}
    for _, o in ipairs(Crowns:Orders()) do
      if o.status ~= "declined" and now - o.t < span then
        local x = byItem[o.item]
        if not x then x = { id = o.item, qty = 0, total = 0 }; byItem[o.item] = x; sold[#sold + 1] = x end
        x.qty, x.total = x.qty + o.qty, x.total + o.price
      end
    end
    table.sort(sold, function(a, b)
      if a.total ~= b.total then return a.total > b.total end
      return a.id < b.id
    end)
    rows = {}
    for _, x in ipairs(sold) do
      rows[#rows + 1] = {
        icon = kindIcon(kinds[x.id]), title = names[x.id] or L["unknown"],
        line = string.format(L["%d bought"], x.qty), right = HSQ.Util.Plural(x.total, L["1 Crown"], L["%d Crowns"]),
      }
    end
    list:SetData(rows)
    fitEmpty(list)
  end
end

local function build(body)
  local tabs = { { key = "overview", label = "Overview" }, { key = "contents", label = "Contents" }, { key = "requests", label = "Requests" },
    { key = "crowns", label = "Crowns" }, { key = "store", label = "Store" }, { key = "flowers", label = "Flowers" },
    { key = "economy", label = "Economy" } }
  local function nav(key) if body.tabs then body.tabs:Select(key) end end
  local builders = { overview = overviewTab, contents = contentsTab, requests = function(fr) requestsTab(fr, nav) end,
    crowns = crownsTab, store = storeTab, economy = economyTab,
    -- who supplied the guild, what members received, Say thanks (UI/FlowersTab.lua)
    flowers = function(fr) if HSQ.FlowersTab then HSQ.FlowersTab.Treasury(fr) end end }
  W.TabbedSection(body, tabs, builders, { "LEDGER_CHANGED", "BANK_UPDATED" })

  -- The Economy tab is for those who manage the store. Its tab button comes and
  -- goes with that right each time the page refreshes, so a rank change needs
  -- no reload. (It also leaves the tab bar's list, so stepping through the tabs
  -- with a controller never lands on a hidden tab.)
  local bar = body.tabs
  local econ
  for _, btn in ipairs(bar.buttons) do if btn.key == "economy" then econ = btn end end
  local function canManage() return HSQ.Permissions:Can("store.manage") and true or false end
  local known
  local function sync()
    known = canManage()
    if not econ then return end
    -- leave the tab first, while its button is still listed, so it is drawn unselected
    if not known and body.tab == "economy" then bar:Select("overview") end
    local at
    for i, btn in ipairs(bar.buttons) do if btn == econ then at = i end end
    if known and not at then bar.buttons[#bar.buttons + 1] = econ
    elseif not known and at then table.remove(bar.buttons, at) end
    econ:SetShown(known)
  end
  sync()
  local showTab = body.Refresh
  body.Refresh = function()
    sync()
    showTab()
  end
  HSQ:On("ROSTER_UPDATED", function()
    if body:IsVisible() and canManage() ~= known then body.Refresh() end
  end)
  -- item names and pictures arrive from the game a moment after they're first asked for
  HSQ:On("ATLAS_NAMES", function()
    if body:IsVisible() and (body.tab == "contents" or body.tab == "requests") then body.Refresh() end
  end)
end

MainWindow:RegisterSection({
  id = "treasury", order = 80, icon = "Interface\\Icons\\INV_Misc_Coin_02",
  label = "Treasury", line = "Guild bank, item requests, Crowns and the guild store",
  build = build, onShow = function(body) body.Refresh() end,
})
