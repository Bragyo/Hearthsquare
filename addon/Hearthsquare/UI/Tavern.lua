-- Tavern: guild and officer chat with history and search, and who's around
-- (class portraits with presence). Friends arrive with the friends camp.
local _, HSQ = ...
local MainWindow, W, L = HSQ.MainWindow, HSQ.Widgets, HSQ.L
local Chat, MemberCard = HSQ.Chat, HSQ.MemberCard

-- Guild and officer chat: the shared chat view (UI/ChatView.lua).
local function chatTab(channel)
  return function(f) HSQ.ChatView.Tab(f, channel) end
end

-- Who's around: tiles on top, buttons for the picked name, then the members
-- online in two or three columns of full height, grouped by where they are.
-- The grouping, the column split and the invite reason are plain functions
-- (HSQ.TavernAround) so the tests can reach them.
local Around = {}
HSQ.TavernAround = Around

Around.GROUPS = { "zone", "instance", "city", "elsewhere" }

local function isCity(zone)
  for _, t in ipairs(HSQ.Towns and HSQ.Towns.LIST or {}) do
    if t.name == zone then return true end
  end
  return false
end

-- Which group a member stands in: "zone" (my zone), "instance" (a dungeon or
-- raid), "city" or "elsewhere" (also the mobile app and a hidden zone).
function Around.GroupOf(m, myZone)
  local zone = m.zone
  if m.mobile or type(zone) ~= "string" or HSQ.Util.IsSecret(zone) or zone == "" then return "elsewhere" end
  if type(myZone) == "string" and not HSQ.Util.IsSecret(myZone) and myZone ~= "" and zone == myZone then return "zone" end
  if HSQ.GuildMap and HSQ.GuildMap.PlaceKind and HSQ.GuildMap:PlaceKind(zone) then return "instance" end
  if isCity(zone) then return "city" end
  return "elsewhere"
end

-- Members (online ones only) sorted into groups, empty groups left out:
-- { { key = "zone", members = { ... } }, ... }
function Around.Group(members, myZone)
  local by, out = {}, {}
  for _, m in ipairs(members) do
    if m.online then
      local k = Around.GroupOf(m, myZone)
      by[k] = by[k] or {}
      by[k][#by[k] + 1] = m
    end
  end
  for _, k in ipairs(Around.GROUPS) do
    local list = by[k]
    if list then
      table.sort(list, function(a, b)
        if (a.rank or 9) ~= (b.rank or 9) then return (a.rank or 9) < (b.rank or 9) end
        return a.name < b.name
      end)
      out[#out + 1] = { key = k, members = list }
    end
  end
  return out
end

-- Split a flat list of rows ({ head = key } or { member = m, group = key })
-- into `cols` columns of about the same height. A heading never ends a
-- column, and a group that carries on in the next column gets its heading again.
function Around.Columns(items, cols)
  cols = math.max(1, cols or 1)
  local out, cur = {}, {}
  local target = math.ceil(#items / cols)
  for _, it in ipairs(items) do
    if #cur >= target and #out < cols - 1 then
      local last = cur[#cur]
      local carry
      if last and last.head then carry = table.remove(cur) end
      out[#out + 1] = cur
      cur = {}
      if carry then
        cur[1] = carry
      elseif not it.head then
        cur[1] = { head = it.group, more = true }
      end
    end
    cur[#cur + 1] = it
  end
  out[#out + 1] = cur
  return out
end

-- Why the Invite button is off (nil when it can invite). me is my own name.
function Around.InviteReason(picked, member, me, canInvite)
  if not picked then return L["Pick a name first"] end
  if picked == me then return L["That is you"] end
  if member and member.mobile then return L["On the mobile app, who cannot join a group"] end
  if canInvite == false then return L["Only the group leader can invite"] end
  return nil
end

local function onlineTab(f)
  local GAP, BAR_H, ROW_H = 10, 24, 44
  local TOP = 0 -- room taken by the painted banner above the tiles (set in layout)
  local banner = W.HallBanner(f, "tavern", L["See who is around and find a group."])
  local function icon(name, fallback)
    local p = HSQ.Skin and HSQ.Skin:IconPath(name)
    return p or ("Interface\\Icons\\" .. fallback)
  end
  local tiles = {
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Online now"]),
    W.StatTile(f, icon("pin", "INV_Misc_Map_01"), L["In your zone"]),
    W.StatTile(f, icon("scroll", "INV_Misc_Note_02"), L["On the mobile app"]),
  }
  HSQ.Help:Anchor("tavern.tiles", tiles[1], tiles[#tiles])

  local picked, byName, columns = nil, {}, {}
  local function me() return HSQ.Members and HSQ.Members.me end
  local function canInvite()
    local P = _G.C_PartyInfo
    if type(P) == "table" and type(P.CanInvite) == "function" then
      local ok, v = pcall(P.CanInvite)
      if ok and not HSQ.Util.IsSecret(v) then return v and true or false end
    end
    return true
  end

  local whisper = W.Button(f, L["Whisper"], 90, function()
    if picked then HSQ.Util.Whisper(picked) end
  end, "stone")
  local invite = W.Button(f, L["Invite"], 90, function()
    if not picked or Around.InviteReason(picked, byName[picked], me(), canInvite()) then return end
    local to = HSQ.Util.LinkName(picked)
    local P = _G.C_PartyInfo
    if type(P) == "table" and type(P.InviteUnit) == "function" and type(to) == "string" then pcall(P.InviteUnit, to) end
  end, "stone")
  local ask = W.Button(f, L["Ask who wants to group"], 170, function()
    HSQ.Util.OpenChat("/g " .. L["Who wants to group up?"])
  end, "stone")
  local cardBtn = W.Button(f, L["Member card"], 100, function()
    if picked then MemberCard:Show(picked) end
  end, "quiet")
  whisper:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  invite:SetPoint("LEFT", whisper, "RIGHT", 6, 0)
  cardBtn:SetPoint("LEFT", invite, "RIGHT", 6, 0)
  ask:SetPoint("LEFT", cardBtn, "RIGHT", 6, 0)
  W.AttachHelp(ask, L["Ask who wants to group"], L["Puts a line in the guild chat box for you to send. Nothing is sent until you press Enter."])
  HSQ.Help:Anchor("tavern.actions", whisper, ask)

  local card = W.Card(f, L["Who's around"])
  local body = card.body
  HSQ.Help:Anchor("tavern.grid", card)
  local lists = {}
  local function listAt(i)
    local l = lists[i]
    if l then return l end
    l = W.RichList(body, ROW_H)
    l.rightWidth = 74
    l.wrapLines = true
    l.emptyText = L["Nobody is online right now."]
    lists[i] = l
    return l
  end

  local function buttons()
    local why = Around.InviteReason(picked, picked and byName[picked], me(), canInvite())
    invite:SetEnabledWhy(why == nil, why)
    local wwhy = (not picked and L["Pick a name first"]) or (picked == me() and L["That is you"]) or nil
    whisper:SetEnabledWhy(wwhy == nil, wwhy)
    cardBtn:SetEnabledWhy(picked ~= nil, L["Pick a name first"])
  end

  local GROUP_LABEL = {
    zone = L["In your zone"], instance = L["In a dungeon or raid"], city = L["In a city"], elsewhere = L["Elsewhere"],
  }
  local counts = {}
  local function rowOf(it)
    if it.head then
      local n = counts[it.head] or 0
      local text = GROUP_LABEL[it.head] .. " (" .. n .. ")"
      return { title = text, color = { HSQ.Theme:Color("heading") }, setIcon = function(t) t:SetTexture(nil) end, line = "" }
    end
    local m = it.member
    local tier = HSQ.History:Presence(m.name)
    local c = _G.RAID_CLASS_COLORS and m.class and _G.RAID_CLASS_COLORS[m.class]
    local zone = m.mobile and L["Mobile app"] or (type(m.zone) == "string" and not HSQ.Util.IsSecret(m.zone) and m.zone or "")
    local line = zone ~= "" and (zone .. ", " .. L[tier.label]) or L[tier.label]
    return {
      title = m.name, color = c and { c.r, c.g, c.b } or nil, line = line, right = m.rankName or "",
      member = m.name, selected = (m.name == picked),
      setIcon = function(t) MemberCard.ClassIcon(t, m.class) end,
      onClick = function() picked = m.name; buttons(); f:DrawLists() end,
    }
  end

  local function colCount()
    local w = f:GetWidth()
    if type(w) ~= "number" then return 2 end
    return (w - 24) >= 840 and 3 or 2
  end

  function f:DrawLists()
    local bw = f:GetWidth()
    bw = (type(bw) == "number" and bw > 24) and (bw - 24) or 584
    local n = math.max(1, #columns)
    local cw = math.floor((bw - GAP * (n - 1)) / n)
    for i = 1, n do
      local l = listAt(i)
      l:ClearAllPoints()
      l:SetPoint("TOPLEFT", body, "TOPLEFT", (i - 1) * (cw + GAP), 0)
      l:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", (i - 1) * (cw + GAP), 0)
      l:SetWidth(cw)
      local rows = {}
      for _, it in ipairs(columns[i] or {}) do rows[#rows + 1] = rowOf(it) end
      l:SetData(rows)
      l:Show()
    end
    for i = n + 1, #lists do lists[i]:Hide() end
  end

  local function split()
    local items = {}
    for _, g in ipairs(f.groups or {}) do
      counts[g.key] = #g.members
      items[#items + 1] = { head = g.key }
      for _, m in ipairs(g.members) do items[#items + 1] = { member = m, group = g.key } end
    end
    columns = #items > 0 and Around.Columns(items, colCount()) or { {} }
  end

  local function layout()
    local w, h = f:GetWidth(), f:GetHeight()
    if type(w) ~= "number" or type(h) ~= "number" or w < 10 then return end
    TOP = banner:Place(w, h, 190)
    local top = W.LayoutTiles(f, tiles, GAP, TOP) + GAP + TOP
    whisper:ClearAllPoints()
    whisper:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -top)
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(top + BAR_H + GAP))
    card:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    split()
    f:DrawLists()
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    local roster = HSQ.Members:List()
    local myZone = GetRealZoneText and GetRealZoneText() or nil
    byName = {}
    local here, mobile, total, online = 0, 0, 0, 0
    for _, m in ipairs(roster) do
      total = total + 1
      byName[m.name] = m
      if m.online then
        online = online + 1
        if m.mobile then mobile = mobile + 1
        elseif Around.GroupOf(m, myZone) == "zone" and m.name ~= me() then here = here + 1 end
      end
    end
    if picked and not (byName[picked] and byName[picked].online) then picked = nil end
    f.groups = Around.Group(roster, myZone)
    tiles[1]:Set(string.format("%d / %d", HSQ.Members:OnlineCount(), total))
    tiles[2]:Set(here)
    tiles[3]:Set(mobile)
    buttons()
    layout()
  end
end

local function build(body)
  local tabs = { { key = "around", label = "Who's around" }, { key = "guild", label = "Guild chat" } }
  local builders = { around = onlineTab, guild = chatTab("GUILD") }
  if Chat:CanReadOfficer() then
    tabs[#tabs + 1] = { key = "officer", label = "Officer chat" }
    builders.officer = chatTab("OFFICER")
  end
  for _, t in ipairs(HSQ.TavernTabs or {}) do
    tabs[#tabs + 1] = { key = t.key, label = t.label }
    builders[t.key] = t.build
  end
  W.TabbedSection(body, tabs, builders, { "ROSTER_UPDATED" })
  HSQ.Help:Anchor("tavern.tabs", body.tabs)
end

MainWindow:RegisterSection({
  id = "tavern", order = 20, icon = "Interface\\Icons\\INV_Drink_05",
  label = "Tavern", line = "Who's around, guild chat and officer chat",
  build = build, onShow = function(body) body.Refresh() end,
})
