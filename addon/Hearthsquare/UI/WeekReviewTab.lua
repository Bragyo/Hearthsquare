-- Town Hall > This week: the guild's week in review (Guild/WeekReview.lua).
-- A bar on top steps a week back or forward (up to eight weeks back) and holds
-- the post button; below it the stat tiles and the cards scroll as one page,
-- a whole card at a time.
local _, HSQ = ...
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

local Tab = {}
HSQ.WeekReviewTab = Tab

local GAP, TILE_H, ROW = 10, 52, 36
local BAR_H = 34       -- the strip with the week and the buttons
local SCROLL_BAR = 18  -- room for the page's scroll bar at the right
local MAX_ROWS = 8     -- rows a card shows before its own list scrolls
local POST_W = 250
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"

local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or (ICONS .. fallback)
end

local function dayText(t) return type(t) == "number" and date("%a %d %b", t) or "" end

-- the words under the dates: how far back this week is
local function backText(back)
  if back == 0 then return L["This week"] end
  return Util.Plural(back, L["1 week back"], L["%d weeks back"])
end

-- A member row's class icon, or the given icon for someone not in the roster.
local function personIcon(name, fallback)
  local m = HSQ.Members and HSQ.Members:Get(name)
  local MC = HSQ.MemberCard
  if m and m.class and MC and MC.ClassIcon then
    return nil, function(tex) MC.ClassIcon(tex, m.class) end
  end
  return fallback, nil
end

local function itemFace(link)
  local Items = HSQ.Items
  local ok, d = false, nil
  if Items and Items.Describe and type(link) == "string" then ok, d = pcall(Items.Describe, link) end
  d = ok and type(d) == "table" and d or {}
  local c = d.quality and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[d.quality]
  local title = d.name or (link and HSQ.WeekReview.Plain(link)) or L["Unknown item"]
  if title == "" then title = L["Unknown item"] end
  return d.icon or (ICONS .. "INV_Misc_QuestionMark"), title, c and { c.r, c.g, c.b } or nil, d.link
end

-- The height every card of one row takes: the tallest of their own heights.
function Tab.RowHeight(heights)
  local tallest = 0
  for _, h in pairs(heights or {}) do
    if type(h) == "number" and h > tallest then tallest = h end
  end
  return tallest
end

function Tab.Build(f)
  local WR = HSQ.WeekReview
  local back = 0
  local summary, lines = nil, {}

  ---------------------------------------------------------------------------
  -- The strip: earlier, the week, later, and the post button
  ---------------------------------------------------------------------------
  local earlier = W.Button(f, L["Earlier"], 80, nil, "quiet")
  earlier:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -4)
  local later = W.Button(f, L["Later"], 80, nil, "quiet")
  local range = W.Text(f, "", "GameFontNormal", "CENTER")
  range:SetWordWrap(false)
  if HSQ.Skin then range:SetTextColor(HSQ.Skin:Color(f, "heading")) end
  local which = W.Text(f, "", "GameFontDisableSmall", "CENTER")
  which:SetWordWrap(false)
  local postBtn = W.Button(f, L["Post the summary to guild chat"], POST_W, nil, "crimson")
  HSQ.Help:Anchor("townhall.week.step", earlier, later)
  HSQ.Help:Anchor("townhall.week.post", postBtn)

  ---------------------------------------------------------------------------
  -- The page: tiles and cards, scrolling as one
  ---------------------------------------------------------------------------
  local scroll = W.Scroll(f)
  local page = scroll.child
  local stops = {}
  local function wheel(delta)
    local rng, at = scroll:GetVerticalScrollRange(), scroll:GetVerticalScroll()
    if type(rng) ~= "number" or type(at) ~= "number" or type(delta) ~= "number" then return end
    scroll:SetVerticalScroll(Util.NextStop(stops, at, delta < 0, rng))
  end
  scroll:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)

  local tiles = {
    W.StatTile(page, icon("skull", "INV_Misc_Bone_HumanSkull_01"), L["Bosses killed"]),
    W.StatTile(page, icon("swords", "Ability_DualWield"), L["Raids held"]),
    W.StatTile(page, icon("chest", "INV_Box_01"), L["Items awarded"]),
    W.StatTile(page, icon("handshake", "INV_Misc_GroupNeedMore"), L["New members"]),
    W.StatTile(page, icon("castlegate", "Ability_Rogue_Sprint"), L["Left the guild"]),
  }
  HSQ.Help:Anchor("townhall.week.tiles", tiles[1], tiles[5])

  local cards = {}
  -- (no sketch on the empty lists: a card of two rows is too short for one)
  local function card(key, title, empty)
    local c = W.Card(page, title)
    local list = W.RichList(c.body, ROW)
    list.rightWidth = 110
    list.emptyText = empty
    list:SetPoint("TOPLEFT", c.body, "TOPLEFT", 0, 0)
    list:SetPoint("RIGHT", c.body, "RIGHT", 0, 0)
    -- the wheel moves the page; a long list still scrolls with its bar
    list:SetScript("OnMouseWheel", function(_, delta) wheel(delta) end)
    local entry = { key = key, card = c, list = list, rows = {} }
    cards[#cards + 1] = entry
    return entry
  end
  local kills = card("kills", L["Kills"], L["No bosses killed this week."])
  -- who supplied the raid night (Economy/Flowers.lua); its heading names the night
  local supplied = card("supplied", L["Tonight's raid was supplied by"], L["No raid supplies are known for this week."])
  supplied.card.signName = "crate" -- (its heading changes with the night)
  local loot = card("loot", L["Loot"], L["No loot awarded this week."])
  local people = card("people", L["Who joined and who left"], L["Nobody joined or left this week."])
  local top = card("top", L["Top contributors"], L["No raids and no Crowns earned this week."])
  local coming = card("coming", L["Coming up"], L["No events planned. Officers add them in the War Room."])
  HSQ.Help:Anchor("townhall.week.kills", kills.card)
  HSQ.Help:Anchor("townhall.week.loot", loot.card)
  HSQ.Help:Anchor("townhall.week.top", top.card)
  HSQ.Help:Anchor("townhall.week.coming", coming.card)

  local function cardHeight(c)
    local n = math.max(2, math.min(#c.rows, MAX_ROWS))
    return 34 + 2 + n * ROW + 14
  end

  local function layout()
    local w, h = f:GetWidth(), f:GetHeight()
    if type(w) ~= "number" or type(h) ~= "number" or w < 10 then return end
    -- the strip
    later:ClearAllPoints()
    later:SetPoint("LEFT", earlier, "RIGHT", 4, 0)
    local mid = math.max(60, w - 80 * 2 - 8 - (postBtn:IsShown() and (POST_W + 12) or 0))
    range:ClearAllPoints()
    range:SetPoint("TOPLEFT", later, "TOPRIGHT", 4, 2)
    range:SetWidth(mid)
    which:ClearAllPoints()
    which:SetPoint("TOP", range, "BOTTOM", 0, -2)
    which:SetWidth(mid)
    postBtn:ClearAllPoints()
    postBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -4)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -BAR_H)
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -SCROLL_BAR, 0)

    -- the page: tiles in one row when they fit, in rows of three and two otherwise
    local cw = w - SCROLL_BAR
    page:SetWidth(math.max(10, cw))
    for i = #stops, 1, -1 do stops[i] = nil end
    local y
    if cw >= 700 then
      W.LayoutTiles(page, tiles, GAP, 0)
      y = TILE_H + GAP
    else
      local tw3 = math.floor((cw - GAP * 2) / 3)
      local tw2 = math.floor((cw - GAP) / 2)
      for i, t in ipairs(tiles) do
        t:ClearAllPoints()
        if i <= 3 then
          t:SetSize(math.max(10, tw3), TILE_H)
          t:SetPoint("TOPLEFT", page, "TOPLEFT", (i - 1) * (tw3 + GAP), 0)
        else
          t:SetSize(math.max(10, tw2), TILE_H)
          t:SetPoint("TOPLEFT", page, "TOPLEFT", (i - 4) * (tw2 + GAP), -(TILE_H + GAP))
        end
      end
      y = 2 * (TILE_H + GAP)
    end

    -- the cards: two side by side on a wide page, one under the other otherwise
    local cols = cw >= 900 and 2 or 1
    local colW = math.floor((cw - GAP * (cols - 1)) / cols)
    local i = 1
    while i <= #cards do
      stops[#stops + 1] = y
      -- the cards of one row are all as tall as the tallest of them (no hole under the shorter)
      local own = {}
      for col = 1, cols do
        local c = cards[i + col - 1]
        if c then own[col] = cardHeight(c) end
      end
      local rowH = Tab.RowHeight(own)
      for col = 1, cols do
        local c = cards[i]
        if c then
          c.card:ClearAllPoints()
          c.card:SetPoint("TOPLEFT", page, "TOPLEFT", (col - 1) * (colW + GAP), -y)
          c.card:SetSize(math.max(10, colW), rowH)
          c.list:SetHeight(math.max(2, math.min(#c.rows, MAX_ROWS)) * ROW)
          i = i + 1
        end
      end
      y = y + rowH + GAP
    end
    page:SetHeight(math.max(10, y - GAP))
    if scroll.UpdateBar then scroll:UpdateBar() end
  end
  f:SetScript("OnSizeChanged", layout)

  ---------------------------------------------------------------------------
  -- Filling it
  ---------------------------------------------------------------------------
  local function refreshPost()
    local may = WR:MayPost()
    postBtn:SetShown(may)
    if not may then return end
    local wait = WR:Wait()
    if #lines == 0 then
      postBtn:SetEnabledWhy(false, L["Nothing to post: the week was quiet."])
    elseif wait > 0 then
      postBtn:SetEnabledWhy(false, string.format(L["Wait %d seconds before posting again."], wait))
    else
      postBtn:SetEnabledWhy(true)
    end
  end

  local function fillRows()
    local s = summary
    -- kills
    local rows = {}
    for _, k in ipairs(s.kills) do
      local name = k.name or L["Unknown boss"]
      rows[#rows + 1] = { icon = icon("skull", "INV_Misc_Bone_HumanSkull_01"), title = name,
        line = k.zone or L["Raid night"], right = dayText(k.t),
        tooltip = { title = name, body = W.When(k.t) } }
    end
    kills.rows = rows
    -- who supplied the raid: the newest raid night of the week with known givers
    rows = {}
    local F = HSQ.Flowers
    local okNight, night = pcall(function() return F and F.LastNight and F:LastNight(s.from, s.to) or nil end)
    night = okNight and type(night) == "table" and night or nil
    local head = L["Tonight's raid was supplied by"]
    if night then
      if F.Day(night.t) ~= F.Day(Util.Now()) then head = string.format(L["The raid of %s was supplied by"], dayText(night.t)) end
      local function givers(list, what)
        local hidden, hiddenSum = 0, 0
        for _, g in ipairs(list or {}) do
          if F:Named(g.name) then
            local pic, set = personIcon(g.name, icon("potion", "INV_Potion_54"))
            rows[#rows + 1] = { icon = pic, setIcon = set, title = g.name, line = what, right = tostring(g.n),
              member = g.name, own = W.IsMe(g.name) }
          else
            hidden, hiddenSum = hidden + 1, hiddenSum + g.n
          end
        end
        if hidden > 0 then
          -- (a giver who chose not to be named: counted, never named)
          local who = Util.Plural(hidden, L["A guildmate"], L["%d guildmates"])
          rows[#rows + 1] = { icon = icon("people", "INV_Misc_GroupLooking"), title = who, line = what, right = tostring(hiddenSum) }
        end
      end
      givers(night.givers, L["Flasks and consumables"])
      givers(night.mats, L["Materials"])
    end
    supplied.card:SetTitle(head)
    supplied.rows = rows
    -- loot
    rows = {}
    for _, x in ipairs(s.loot) do
      local pic, title, color, link = itemFace(x.link)
      rows[#rows + 1] = { icon = pic, title = title, color = color, link = link,
        line = x.to, right = dayText(x.t), member = x.to, own = W.IsMe(x.to) }
    end
    loot.rows = rows
    -- who joined and who left
    rows = {}
    for _, p in ipairs(s.joined) do
      local pic, set = personIcon(p.name, icon("handshake", "INV_Misc_GroupNeedMore"))
      rows[#rows + 1] = { icon = pic, setIcon = set, title = p.name, line = L["Joined"], right = dayText(p.t),
        member = p.name, own = W.IsMe(p.name) }
    end
    for _, p in ipairs(s.left) do
      local pic, set = personIcon(p.name, icon("castlegate", "Ability_Rogue_Sprint"))
      rows[#rows + 1] = { icon = pic, setIcon = set, title = p.name, line = L["Left"], right = dayText(p.t),
        member = p.name }
    end
    people.rows = rows
    -- top contributors: the top names of each measure
    rows = {}
    local measures = {
      { list = s.top.raids, pic = icon("swords", "Ability_DualWield"), label = L["Raids attended"],
        text = function(n) return Util.Plural(n, L["1 raid"], L["%d raids"]) end },
      { list = s.top.kills, pic = icon("skull", "INV_Misc_Bone_HumanSkull_01"), label = L["Bosses killed"],
        text = function(n) return Util.Plural(n, L["1 boss"], L["%d bosses"]) end },
      { list = s.top.crowns, pic = icon("crowncoin", "INV_Misc_Coin_02"), label = L["Crowns earned"],
        text = function(n) return Util.Plural(n, L["1 Crown"], L["%d Crowns"]) end },
    }
    for _, m in ipairs(measures) do
      for rank, r in ipairs(m.list) do
        local place = m.label .. DOT .. string.format(L["#%d"], rank)
        rows[#rows + 1] = { icon = m.pic, title = r.name, line = place, right = m.text(r.n),
          member = r.name, own = W.IsMe(r.name) }
      end
    end
    top.rows = rows
    -- coming up
    rows = {}
    for _, ev in ipairs(s.coming) do
      local evTitle = tostring(ev.title or "")
      rows[#rows + 1] = { icon = icon("calendar", "INV_Misc_Note_01"), title = evTitle,
        line = W.When(ev.when), right = Util.Plural(ev.signed, L["1 signed up"], L["%d signed up"]) }
    end
    coming.rows = rows
  end

  function f:Refresh()
    summary = WR:Summary(back)
    back = summary.back
    lines = WR.ChatLines(summary)
    fillRows()
    range:SetText(string.format(L["%s to %s"], date("%d %b", summary.from + 1), date("%d %b", summary.to)))
    which:SetText(backText(back))
    earlier:SetEnabledWhy(back < WR.MAX_BACK, L["Eight weeks back is as far as this page goes."])
    later:SetEnabledWhy(back > 0, L["This is the latest week."])
    tiles[1]:Set(#summary.kills)
    tiles[2]:Set(summary.raidsHeld)
    tiles[3]:Set(#summary.loot)
    tiles[4]:Set(#summary.joined)
    tiles[5]:Set(#summary.left)
    refreshPost()
    layout()
    for _, c in ipairs(cards) do c.list:SetData(c.rows) end
  end

  -- the parts the tests reach
  f.parts = { earlier = earlier, later = later, post = postBtn, tiles = tiles, cards = cards, scroll = scroll,
    lines = function() return lines end, back = function() return back end }

  earlier:SetScript("OnClick", function()
    if back < WR.MAX_BACK then back = back + 1; f:Refresh() end
  end)
  later:SetScript("OnClick", function()
    if back > 0 then back = back - 1; f:Refresh() end
  end)

  postBtn:SetScript("OnClick", function()
    if #lines == 0 or not WR:MayPost() then return end
    -- the exact lines shown are the lines posted
    local shown = {}
    for i, l in ipairs(lines) do shown[i] = l end
    -- (the game formats a pop-up's text: a "%" in a boss or item name is doubled to stay a "%")
    local text = (L["Post these lines to guild chat?"] .. "\n\n" .. table.concat(shown, "\n")):gsub("%%", "%%%%")
    W.Confirm("HSQ_POST_WEEK", text, function()
      local ok, why = WR:Post(shown)
      if ok then HSQ:Print(L["Posted the week to guild chat."]) else HSQ:Print(L["Couldn't do that: "] .. tostring(why)) end
      refreshPost()
      if C_Timer and C_Timer.After then
        C_Timer.After(WR.POST_EVERY + 1, function() if f:IsVisible() then refreshPost() end end)
      end
    end)
  end)
end
