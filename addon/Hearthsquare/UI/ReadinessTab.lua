-- War Room tab "Readiness": one board before a raid. Pick an upcoming event;
-- every raider signed up gets a row with item level, missing enchants, Be
-- Prepared and attendance, and one verdict. Raid leaders may post who is not
-- ready to raid chat (guild chat outside a raid), after a confirmation.
-- The logic is in Raid/Readiness.lua; this file only shows it.
local _, HSQ = ...
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

local Tab = {}
HSQ.ReadinessTab = Tab

local GAP, TOP_ROW, TILE_H, ROW_H = 10, 50, 52, 44
local POST_W, VERDICT_W = 170, 100
local DOT = "  \194\183  "

local function iconPath(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or ("Interface\\Icons\\" .. fallback)
end

local function classRGB(class)
  local c = RAID_CLASS_COLORS and class and RAID_CLASS_COLORS[class]
  if c then return { c.r, c.g, c.b } end
end

-- "|cffrrggbb" for a theme role of the page, or nil
local function roleHex(role)
  if not (role and HSQ.Skin and HSQ.Skin.Role) then return nil end
  local r, g, b = HSQ.Skin:Role(role)
  if type(r) ~= "number" then return nil end
  return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- How old the data is, in words: just now, today, 1 day ago, 5 days ago.
local function ageWords(seconds)
  if seconds <= HSQ.Readiness.FRESH_SECONDS then return L["just now"] end
  local days = math.floor(seconds / 86400)
  if days <= 0 then return L["Today"] end
  return Util.Plural(days, L["1 day ago"], L["%d days ago"])
end

-- "Data: 12 days ago, old" (the word old in the theme's caution color), or nil
-- when nothing carries a time.
local function dataAgeText(r)
  if type(r.dataAge) ~= "number" then return nil end
  local text = string.format(L["Data: %s"], ageWords(r.dataAge))
  if r.old then
    local old = L["old"]
    local hex = roleHex("fill")
    text = text .. ", " .. (hex and (hex .. old .. "|r") or old)
    if hex and HSQ.Skin.InkText then text = HSQ.Skin:InkText(text) end
  end
  return text
end

-- the verdict in the page's colors: an icon and the word, painted with its theme role
local function verdictText(verdict)
  local R = HSQ.Readiness
  local label = R.Label(verdict)
  local role = R.ROLE[verdict]
  local hex
  if role and HSQ.Skin then
    local r, g, b = HSQ.Skin:Role(role)
    if type(r) == "number" then
      hex = string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
    end
  elseif HSQ.Theme and HSQ.Theme.PageHex then
    hex = HSQ.Theme:PageHex("muted")
  end
  local icon = "|T" .. R.ICON[verdict] .. ":14:14|t "
  local shown = icon .. (hex and (hex .. label .. "|r") or label)
  return HSQ.Skin and HSQ.Skin.InkText and HSQ.Skin:InkText(shown) or shown
end

local function noData(why)
  return why == "private" and L["Kept private"] or L["No data"]
end

local function roleText(r)
  local E = HSQ.Events
  local text = L[E and E.ROLE_LABEL[r.role or "dps"] or "Damage"]
  if r.status == "tentative" then text = text .. ", " .. L["Tentative"]
  elseif r.status == "bench" then text = text .. ", " .. L["Standby"] end
  return text
end

local function enchantText(g)
  local n, weak = #(g.missing or {}), #(g.weak or {})
  if n == 0 and weak == 0 then return L["Enchanted"] end
  local parts = {}
  if n > 0 then parts[#parts + 1] = Util.Plural(n, L["1 enchant missing"], L["%d enchants missing"]) end
  if weak > 0 then parts[#parts + 1] = Util.Plural(weak, L["1 weak enchant"], L["%d weak enchants"]) end
  return table.concat(parts, ", ")
end

local function slotName(slot)
  local Gear = HSQ.Gear
  local label = Gear and Gear.SLOT_NAMES and Gear.SLOT_NAMES[slot]
  return label and L[label] or tostring(slot)
end

local function prepText(r)
  local p = r.prep
  if not p then return string.format(L["Be Prepared: %s"], noData(r.prepWhy)) end
  if p.state == "ready" then return string.format(L["Be Prepared: %s"], L["Ready"]) end
  local P = HSQ.Prepared
  local missing = p.missing or {}
  if #missing > 0 and P and P.MissingText then return string.format(L["Be Prepared: %s"], P.MissingText(missing, 2)) end
  return string.format(L["Be Prepared: %s"], L["Short"])
end

local function attText(r)
  if not r.att then return string.format(L["Attendance: %s"], L["No data"]) end
  return string.format(L["Attendance: %s"], string.format("%d%%", math.floor(r.att.pct * 100 + 0.5)))
end

-- The grey line under the name: role, item level, enchants, Be Prepared, attendance.
local function lineOf(r)
  local parts = { roleText(r) }
  if r.gear then
    if r.gear.ilvl then parts[#parts + 1] = string.format(L["Item level %d"], r.gear.ilvl) end
    parts[#parts + 1] = enchantText(r.gear)
  else
    parts[#parts + 1] = string.format(L["Gear: %s"], noData(r.gearWhy))
  end
  parts[#parts + 1] = prepText(r)
  parts[#parts + 1] = attText(r)
  local age = dataAgeText(r)
  if age then parts[#parts + 1] = age end
  return table.concat(parts, DOT)
end

-- The verdict's tooltip: why, the slots without an enchant, what Be Prepared misses.
local function detailOf(r)
  local lines = {}
  for _, i in ipairs(r.issues or {}) do
    if i.kind == "partial" then lines[#lines + 1] = L["Not everything could be checked."] end
    if i.kind == "ilvl" then lines[#lines + 1] = L["Item level well under the rest of the raid."] end
  end
  if r.gear then
    local il = r.gear.ilvl and string.format(L["Item level %d"], r.gear.ilvl) or string.format(L["Item level: %s"], L["No data"])
    lines[#lines + 1] = il
    local names = {}
    for _, slot in ipairs(r.gear.missing or {}) do names[#names + 1] = slotName(slot) end
    local weak, soft = r.gear.weak or {}, r.gear.soft or {}
    if #names > 0 then
      lines[#lines + 1] = string.format(L["No enchant: %s"], table.concat(names, ", "))
    elseif #weak == 0 then
      lines[#lines + 1] = L["Enchanted"]
    end
    -- the guild's ratings (Guild/Enchants.lua): a weak enchant on a required slot counts, elsewhere it is only said
    for _, slot in ipairs(weak) do lines[#lines + 1] = string.format(L["%s: weak enchant"], slotName(slot)) end
    for _, slot in ipairs(soft) do lines[#lines + 1] = string.format(L["%s: weak enchant, not required"], slotName(slot)) end
    if r.gear.t then lines[#lines + 1] = string.format(L["Gear seen %s"], date("%d %b", r.gear.t)) end
  else
    lines[#lines + 1] = string.format(L["Gear: %s"], noData(r.gearWhy))
  end
  local p = r.prep
  if p and p.state == "short" then
    local P = HSQ.Prepared
    local missing = p.missing or {}
    lines[#lines + 1] = string.format(L["Be Prepared: %s"], #missing > 0 and P and P.MissingText and P.MissingText(missing, 6) or L["Short"])
  else
    lines[#lines + 1] = prepText(r)
  end
  if p and p.when == "night" and p.t then lines[#lines + 1] = string.format(L["From the raid night of %s"], date("%d %b", p.t)) end
  if r.att then
    lines[#lines + 1] = string.format(L["%d of %d raids"], r.att.attended, r.att.held)
  else
    lines[#lines + 1] = attText(r)
  end
  local age = dataAgeText(r)
  if age then lines[#lines + 1] = age end
  return table.concat(lines, "\n")
end

local function rowFor(r)
  local M = HSQ.Members
  local m = M and M:Get(r.name)
  local class = m and m.class
  local detail = detailOf(r)
  return {
    name = r.name, title = r.name, color = classRGB(class), line = lineOf(r), right = verdictText(r.verdict),
    own = W.IsMe(r.name),
    member = m and r.name or nil, -- pointing at the name shows the hover card
    setIcon = function(tex) HSQ.MemberCard.ClassIcon(tex, class) end,
    tooltip = { title = r.name, body = detail },
    onClick = m and function() HSQ.MemberCard:Show(r.name) end or nil,
    readiness = { title = r.name .. ": " .. HSQ.Readiness.Label(r.verdict), body = detail },
  }
end

-- The verdict at the right of each row has its own tooltip (the row's own hover
-- shows the member's card): the slots without an enchant, what is missing.
local function addVerdictTips(list)
  for _, r in ipairs(list.rows or {}) do
    if not r.verdictTip then
      local t = CreateFrame("Frame", nil, r)
      t:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, 0)
      t:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
      t:SetWidth(VERDICT_W + 8)
      t:EnableMouse(true)
      t:SetScript("OnEnter", function(self)
        local d = r.data and r.data.readiness
        if not d then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(d.title, 1, 0.82, 0) -- fixed color: the game's own tooltip gold for a title
        GameTooltip:AddLine(d.body, 1, 1, 1, true)
        GameTooltip:Show()
      end)
      t:SetScript("OnLeave", function() GameTooltip:Hide() end)
      t:SetScript("OnMouseUp", function()
        local d = r.data
        if d and d.onClick then d.onClick(d) end
      end)
      r.verdictTip = t
    end
  end
end

function Tab:Build(f)
  local R = HSQ.Readiness
  local chosen      -- the picked event's id
  local current     -- the event on the board
  local board = { rows = {}, counts = R.Count({}) }

  local eventBtn = W.Dropdown(f, 280, {}, function(v) chosen = v; f:Refresh() end)
  eventBtn:SetPoint("TOPLEFT", 0, -16)
  W.Label(f, L["Event"], eventBtn)
  HSQ.Help:Anchor("readiness.event", eventBtn)

  local postBtn = W.Button(f, L["Post who is not ready"], POST_W, nil, "crimson")
  postBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -16)
  HSQ.Help:Anchor("readiness.post", postBtn)

  local tiles = {
    W.StatTile(f, iconPath("people", "INV_Misc_GroupNeedMore"), L["Signed up"]),
    W.StatTile(f, "Interface\\RaidFrame\\ReadyCheck-Ready", L["Ready"]),
    W.StatTile(f, "Interface\\RaidFrame\\ReadyCheck-Waiting", L["Almost"]),
    W.StatTile(f, "Interface\\RaidFrame\\ReadyCheck-NotReady", L["Not ready"]),
    W.StatTile(f, iconPath("help", "INV_Misc_QuestionMark"), L["No data"]),
  }
  HSQ.Help:Anchor("readiness.tiles", tiles[1], tiles[5])

  local card = W.Card(f, L["Raiders"])
  HSQ.Help:Anchor("readiness.list", card)
  local list = W.RichList(card.body, ROW_H)
  list.rightWidth = VERDICT_W
  list.wrapLines = true -- the facts may take two lines at the smallest window
  list:SetPoint("TOPLEFT", card.body, "TOPLEFT", 0, 0)
  list:SetPoint("BOTTOMRIGHT", card.body, "BOTTOMRIGHT", 0, 14)
  local listRefresh = list.Refresh
  function list:Refresh()
    listRefresh(self)
    addVerdictTips(self)
  end

  f.readiness = { eventBtn = eventBtn, postBtn = postBtn, tiles = tiles, card = card, list = list }

  local function layout()
    local w, h = f:GetWidth(), f:GetHeight()
    if type(w) ~= "number" or type(h) ~= "number" or w < 10 then return end
    eventBtn:SetWidth(math.max(160, math.min(300, w - POST_W - GAP)))
    -- with no event to pick (and nothing to post) the band for the picker closes up
    local band = f.bandOpen == false and 0 or TOP_ROW
    W.LayoutTiles(f, tiles, GAP, band)
    local top = band + TILE_H + GAP
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -top)
    card:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  end
  f:SetScript("OnSizeChanged", layout)

  local function refreshPost()
    local may = R:MayPost(current)
    postBtn:SetShown(may)
    if not may then return end
    local lines = R:PostLines(current, board.rows)
    local wait = R:Wait()
    if #lines == 0 then
      postBtn:SetEnabledWhy(false, L["Nobody to name: everyone is ready or has no data."])
    elseif wait > 0 then
      postBtn:SetEnabledWhy(false, string.format(L["Wait %d seconds before posting again."], wait))
    else
      postBtn:SetEnabledWhy(true)
    end
  end

  postBtn:SetScript("OnClick", function()
    if not current then return end
    local lines = R:PostLines(current, board.rows)
    if #lines == 0 then return end
    local ask = R:Channel() == "RAID" and L["Post who is not ready to raid chat?"] or L["Post who is not ready to guild chat?"]
    local ev = current
    W.Confirm("HSQ_POST_READINESS", ask .. "\n\n" .. table.concat(lines, "\n"), function()
      local ok, why = R:Post(ev, R:PostLines(ev, board.rows))
      if ok then HSQ:Print(L["Posted who is not ready."]) else HSQ:Print(L["Couldn't do that: "] .. tostring(why)) end
      refreshPost()
      -- the button comes back once the minute is over
      if C_Timer and C_Timer.After then
        C_Timer.After(R.POST_EVERY + 1, function() if f:IsVisible() then refreshPost() end end)
      end
    end)
  end)

  function f:Refresh()
    layout()
    local evs = R:Events()
    local opts = {}
    for _, ev in ipairs(evs) do
      local text = ev.title .. ", " .. W.When(ev.when)
      opts[#opts + 1] = { value = ev.id, label = text }
    end
    current = nil
    for _, ev in ipairs(evs) do if ev.id == chosen then current = ev end end
    current = current or evs[1]
    chosen = current and current.id or nil
    eventBtn:SetOptions(opts)
    eventBtn:SetValue(chosen)
    eventBtn:SetShown(#opts > 0)
    if eventBtn.label then eventBtn.label:SetShown(#opts > 0) end

    board = current and R:Board(current) or { rows = {}, counts = R.Count({}) }
    local c = board.counts
    tiles[1]:Set(c.signed); tiles[2]:Set(c.ready); tiles[3]:Set(c.almost); tiles[4]:Set(c.notready); tiles[5]:Set(c.nodata)
    card:SetTitle(current and string.format(L["Raiders for %s"], current.title) or L["Raiders"])
    if not current then
      list.emptyText = L["No upcoming events. Make one on the Events tab."]
    else
      list.emptyText = L["Nobody has signed up for this event yet."]
    end
    local rows = {}
    for _, r in ipairs(board.rows) do rows[#rows + 1] = rowFor(r) end
    list:SetData(rows)
    refreshPost()
    local open = #opts > 0 or R:MayPost(current) == true
    if f.bandOpen ~= open then f.bandOpen = open; layout() end
  end

  -- a guildmate's gear arrived: the board may change (registered once, here)
  HSQ:On("GEAR_UPDATED", function() if f:IsVisible() and f.Refresh then f:Refresh() end end)
  -- so may it when the guild rates an enchant or requires a slot
  HSQ:On("ENCHANTS_CHANGED", function() if f:IsVisible() and f.Refresh then f:Refresh() end end)
end
