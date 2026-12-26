-- War Room: events and sign-ups, raid night recording, raid teams, attendance.
-- Every tab is built from the shared page parts (cards, stat tiles, rich rows)
-- and lays itself out from its own size, down to the smallest window.
local _, HSQ = ...
local MainWindow, W, L, Util = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Util
local Teams, Events, Raids, Warmarks = HSQ.Teams, HSQ.Events, HSQ.Raids, HSQ.Warmarks

local GAP = 10
local DOT = "  \194\183  "
local CARD_PAD = 24  -- a card's body is this much narrower than the card
local TOP_ROW = 50   -- a row with a labelled dropdown: 16 for the label, 24 for the control, 10 below
local TILE_H = 52

local function teamOptions()
  local out = {}
  for _, t in ipairs(Teams:All()) do out[#out + 1] = { value = t.id, label = t.name } end
  return out
end

local function say(ok, why, success)
  if ok then if success then HSQ:Print(success) end else HSQ:Print(L["Couldn't do that: "] .. tostring(why)) end
end

local function splitNames(text)
  local out = {}
  -- a name per comma ("Neo Andersons, Trinity"): a space stands inside a name
  local names, ambiguous = HSQ.Members:ResolveList(text)
  HSQ.Members:WarnAmbiguous(ambiguous)
  for _, n in ipairs(names) do out[#out + 1] = n end
  return out
end

local function iconPath(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or ("Interface\\Icons\\" .. fallback)
end

-- The frame's size, or nil while it has none (and in the test stub's odd cases).
local function sizeOf(frame)
  local w, h = frame:GetWidth(), frame:GetHeight()
  if type(w) ~= "number" or type(h) ~= "number" or w < 10 then return nil end
  return w, h
end

-- A list inside a card: leaves room below for its "N more (scroll)" note, so
-- the card's bottom edge never cuts it.
local function fill(list, parent)
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 14)
end

local function classRGB(class)
  local c = RAID_CLASS_COLORS and class and RAID_CLASS_COLORS[class]
  if c then return { c.r, c.g, c.b } end
end

-- A rich row for a player: class icon, class-colored name, a grey line and a
-- right-hand text. Without a line it shows the class. Guild members open their page.
local function person(name, line, right)
  local m = HSQ.Members:Get(name)
  local class = m and m.class
  if line == nil then
    local label = class and HSQ.Census and HSQ.Census.CLASS_LABEL[class]
    line = label and L[label] or ""
  end
  return {
    name = name, title = name, color = classRGB(class), line = line, right = right,
    member = m and name or nil, -- pointing at the row shows their hover card
    setIcon = function(tex) HSQ.MemberCard.ClassIcon(tex, class) end,
    tooltip = { title = name, body = line ~= "" and line or nil },
    onClick = m and function() HSQ.MemberCard:Show(name) end or nil,
  }
end

-- The kit's "nothing here" text is one line, placed for tall lists. In these
-- shorter cards it sits in the middle and wraps, so a whole sentence fits.
local function fitEmpty(list)
  local fs = list.empty
  if not fs then return end
  fs:ClearAllPoints()
  fs:SetPoint("CENTER", list, "CENTER", 0, 0)
  local w = list:GetWidth()
  if type(w) == "number" and w > 60 then fs:SetWidth(w - 20) end
  fs:SetWordWrap(true)
end

local function setData(list, rows)
  list:SetData(rows)
  fitEmpty(list)
end

---------------------------------------------------------------------------
-- Events tab: the upcoming events on the left; on the right the picked event:
-- banner, role meters, your sign-up and everyone who answered.
---------------------------------------------------------------------------
local ROLE_OPTIONS = { { value = "dps", label = "Damage" }, { value = "tank", label = "Tank" }, { value = "heal", label = "Healer" } }
local STATUS_ORDER = { yes = 1, tentative = 2, bench = 3, no = 4 }
local ROLE_ORDER = { tank = 1, heal = 2, dps = 3 }
local BANNER_H, HEAD_H, METER_H, MINE_H = 64, 34, 20, 136
local MONTH_NAV, MONTH_WEEK, MONTH_ROW = 16, 12, 14
local MONTH_H = MONTH_NAV + MONTH_WEEK + 6 * MONTH_ROW -- the small month under the Events list
-- one colour and one gold icon per role (the icon falls back to a game icon)
local ROLE_LOOK = {
  tank = { icon = "shield", fallback = "INV_Shield_06", color = { 0.25, 0.45, 0.80 } }, -- fixed color: tank role blue
  heal = { icon = "cross", fallback = "Spell_Holy_FlashHeal", color = { 0.30, 0.65, 0.32 } }, -- fixed color: healer role green
  dps = { icon = "swords", fallback = "Ability_Warrior_BattleShout", color = { 0.78, 0.30, 0.22 } }, -- fixed color: damage role red
}

-- The month grid: how many days, and where the 1st falls (Monday is the first column).
--   View.MonthGrid(year, month) -> { days = 31, offset = 0..6, rows = 4..6 }
--   View.DayKey(timestamp) -> year * 10000 + month * 100 + day
local View = {}
HSQ.WarRoomView = View
function View.MonthGrid(year, month)
  local first = date("*t", time({ year = year, month = month, day = 1, hour = 12 }))
  local last = date("*t", time({ year = year, month = month + 1, day = 0, hour = 12 }))
  local offset = (first.wday - 2) % 7
  return { days = last.day, offset = offset, rows = math.ceil((offset + last.day) / 7) }
end
function View.DayKey(ts)
  local t = date("*t", ts)
  return t.year * 10000 + t.month * 100 + t.day
end
-- the first letter of a weekday name (UTF-8 safe); wday 1 = Sunday
local function weekdayLetter(wday)
  local names = _G.CALENDAR_WEEKDAY_NAMES
  local name = type(names) == "table" and names[wday]
  if type(name) ~= "string" or name == "" then return nil end
  return name:match("^[%z\1-\127\194-\244][\128-\191]*")
end
local function monthTitle(year, month)
  local names = _G.CALENDAR_FULLDATE_MONTH_NAMES
  local name = type(names) == "table" and names[month]
  if type(name) ~= "string" or name == "" then name = date("%B", time({ year = year, month = month, day = 1, hour = 12 })) end
  return name .. " " .. year
end

local function dayOptions()
  local out = {}
  for d = 0, 13 do
    local t = Util.Now() + d * 86400
    out[#out + 1] = { value = d, label = d == 0 and L["Today"] or (d == 1 and L["Tomorrow"] or date("%a %d %b", t)) }
  end
  return out
end

local function sameEvent(a, b)
  if not a or not b then return false end
  if a.calendar or b.calendar then return a.calendar == b.calendar and a.title == b.title and a.when == b.when end
  return a.id == b.id
end

local function eventsTab(f)
  local selected
  local rows = {}
  local role = "dps"
  -- formOpen: the New event form is up. Nothing that happens in the guild may
  -- close it or wipe what's being typed. lineupFor / roleFor: the event whose
  -- suggested lineup or role choice is on screen, kept through refreshes.
  local formOpen, lineupFor, roleFor = false, nil, nil
  -- what the picked event shows (read by layout)
  local hasBanner, showMeters = false, false

  -- the dungeon or raid an event's title names (looked up once per title)
  local places, placesVersion = {}, nil
  local function placeOf(text)
    if not HSQ.Atlas or type(text) ~= "string" then return nil end
    local version = HSQ.Ledger and HSQ.Ledger.version
    if version ~= placesVersion then places, placesVersion = {}, version end
    local hit = places[text]
    if hit == nil then
      hit = HSQ.Atlas:PictureOf(text) or false
      places[text] = hit
    end
    return hit or nil
  end

  -- The new look: the month and the events at the left, the picked event with its
  -- painting in the middle, everyone who answered at the right.
  local kit = W.Hall()
  local monthCard = kit and W.Card(f, "") or nil
  if monthCard then monthCard.signName = "calendar"; monthCard:SetPoint("TOPLEFT", 0, 0) end

  -- left: the upcoming events
  local listCard = W.Card(f, kit and L["Coming up"] or L["Events"])
  if monthCard then
    listCard.signName = "hourglass"; listCard:SetTitle(L["Coming up"])
    listCard:SetPoint("TOPLEFT", monthCard, "BOTTOMLEFT", 0, -GAP)
  else listCard:SetPoint("TOPLEFT", 0, 0) end
  listCard:SetPoint("BOTTOMLEFT", 0, 0)
  local list = W.RichList(listCard.body, kit and 36 or 40)
  list.rightWidth = 50
  fill(list, listCard.body)
  list.emptyText = L["No events yet."]
  list.emptySketch = "noticeboard"
  local newBtn = W.WidenToWords(W.Button(listCard, L["New event"], 100, nil, "stone"))
  if kit then newBtn:SetStyle("crimson"); newBtn:SetPoint("BOTTOMLEFT", listCard.body, "BOTTOMLEFT", 0, 0)
  else newBtn:SetPoint("TOPRIGHT", -10, -7) end
  HSQ.Help:Anchor("events.list", listCard)
  HSQ.Help:Anchor("events.new", newBtn)

  -- right: the picked event
  local detail = CreateFrame("Frame", nil, f)
  detail:SetPoint("TOPLEFT", monthCard or listCard, "TOPRIGHT", GAP, 0)
  detail:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  local raidCard, scene, seal
  if kit then
    raidCard = W.Card(detail, L["Event details"])
    scene = kit:Scene(raidCard.body)
    seal = kit:Seal(raidCard.body, 44)
  end
  local host = raidCard and raidCard.body or detail
  local banner = not kit and HSQ.Skin and HSQ.Skin:Enabled() and HSQ.Skin:EventBanner(detail, BANNER_H) or nil
  if banner then
    banner:SetPoint("TOPLEFT", 0, 0)
    banner:SetPoint("RIGHT", detail, "RIGHT", 0, 0)
    -- long names are cut off at the banner's edge
    for _, fs in ipairs({ banner.title, banner.sub }) do
      fs:SetPoint("RIGHT", banner, "RIGHT", -10, 0)
      fs:SetJustifyH("LEFT")
      fs:SetWordWrap(false)
    end
  end
  -- left, under the list: a small month with a dot on each event day
  local month = CreateFrame("Frame", nil, monthCard and monthCard.body or listCard.body)
  month:SetHeight(MONTH_H)
  if monthCard then month:SetPoint("TOPLEFT", 0, 0); month:SetPoint("TOPRIGHT", 0, 0)
  else
    month:SetPoint("BOTTOMLEFT", listCard.body, "BOTTOMLEFT", 0, 0)
    month:SetPoint("BOTTOMRIGHT", listCard.body, "BOTTOMRIGHT", 0, 0)
  end
  local nowT = date("*t", Util.Now())
  local viewYear, viewMonth = nowT.year, nowT.month
  local monthTitleFs = monthCard and monthCard.title or W.Text(month, "", "GameFontNormalSmall", "CENTER")
  if not monthCard then monthTitleFs:SetPoint("TOP", month, "TOP", 0, -1) end
  local function stepMonth(by)
    viewMonth = viewMonth + by
    if viewMonth < 1 then viewMonth, viewYear = 12, viewYear - 1 end
    if viewMonth > 12 then viewMonth, viewYear = 1, viewYear + 1 end
    if listCard.RefreshMonth then listCard.RefreshMonth() end
  end
  local prevMonth = W.Button(month, "<", 24, function() stepMonth(-1) end, "quiet")
  prevMonth:SetHeight(MONTH_NAV)
  prevMonth:SetPoint("TOPLEFT", month, "TOPLEFT", 0, 0)
  local nextMonth = W.Button(month, ">", 24, function() stepMonth(1) end, "quiet")
  nextMonth:SetHeight(MONTH_NAV)
  nextMonth:SetPoint("TOPRIGHT", month, "TOPRIGHT", 0, 0)
  if monthCard then
    for _, b in ipairs({ prevMonth, nextMonth }) do b:SetParent(monthCard); b:SetSize(22, 20); b:ClearAllPoints() end
    prevMonth:SetPoint("TOPLEFT", 16, -8); nextMonth:SetPoint("TOPRIGHT", -16, -8)
    kit:InHead(monthCard, prevMonth, nextMonth)
  end
  local weekLetters, cells = {}, {}
  for c = 1, 7 do
    local wday = c % 7 + 1 -- Monday first
    weekLetters[c] = W.Text(month, weekdayLetter(wday) or "", "GameFontDisableSmall", "CENTER")
  end
  for i = 1, 42 do
    local cell = CreateFrame("Button", nil, month)
    cell:SetHeight(MONTH_ROW)
    cell.num = W.Text(cell, "", "GameFontHighlightSmall", "CENTER")
    cell.num:SetPoint("TOP", cell, "TOP", 0, -1)
    cell.today = cell:CreateTexture(nil, "BACKGROUND")
    cell.today:SetAllPoints()
    cell.today:SetColorTexture(HSQ.Skin:Role("highlight", 0.28))
    cell.today:Hide()
    cell.dot = cell:CreateTexture(nil, "OVERLAY")
    cell.dot:SetSize(4, 4)
    cell.dot:SetPoint("BOTTOM", cell, "BOTTOM", 0, 0)
    cell.dot:SetColorTexture(HSQ.Skin:Role("bad"))
    cell.dot:Hide()
    if kit then kit:Day(cell) end
    cell:SetScript("OnClick", function(self) if self.onPick then self.onPick() end end)
    cell:SetScript("OnEnter", function(self)
      if self.tip and GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tip, 1, 0.82, 0, 1, true)
        GameTooltip:Show()
      end
    end)
    cell:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    cells[i] = cell
  end
  local function layoutMonth()
    local w = month:GetWidth()
    if type(w) ~= "number" or w < 20 then return end
    local cw = math.floor(w / 7)
    local grid = View.MonthGrid(viewYear, viewMonth)
    local top, rowH = MONTH_NAV, MONTH_ROW
    if monthCard then top, rowH = 0, monthCard.rowH or 23 end
    for c = 1, 7 do
      weekLetters[c]:ClearAllPoints()
      weekLetters[c]:SetPoint("TOPLEFT", month, "TOPLEFT", (c - 1) * cw, -top)
      weekLetters[c]:SetWidth(cw)
    end
    for i, cell in ipairs(cells) do
      local slot = i - 1 - grid.offset -- the day number minus one
      cell:SetWidth(cw)
      if monthCard then cell:SetSize(cw - 2, rowH - 2) end
      cell:ClearAllPoints()
      cell:SetPoint("TOPLEFT", month, "TOPLEFT", ((i - 1) % 7) * cw, -(top + MONTH_WEEK + (monthCard and 3 or 0) + math.floor((i - 1) / 7) * rowH))
      cell:SetShown(slot >= 0 and slot < grid.days)
    end
  end
  local head = CreateFrame("Frame", nil, host)
  head:SetHeight(HEAD_H)
  local title = W.Header(head, "")
  title:SetPoint("TOPLEFT", 2, 0)
  title:SetPoint("RIGHT", head, "RIGHT", -4, 0)
  title:SetWordWrap(false)
  local info = W.Text(head, "", "GameFontHighlightSmall")
  info:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
  info:SetPoint("RIGHT", head, "RIGHT", -4, 0)
  info:SetWordWrap(false)

  -- one meter per role: Tank 2/2, Healer 4/5, Damage 12/18
  local meters = {}
  for i, r in ipairs(Events.ROLES) do
    local m = W.Meter(host, 100, METER_H)
    local look = ROLE_LOOK[r]
    if look then
      m.roleIcon = m:CreateTexture(nil, "OVERLAY")
      m.roleIcon:SetSize(METER_H - 4, METER_H - 4)
      m.roleIcon:SetPoint("LEFT", m, "LEFT", 3, 0)
      m.roleIcon:SetTexture(iconPath(look.icon, look.fallback))
      m.roleColor = look.color
    end
    if kit then kit:RoleMeter(m, host, r) end
    meters[i] = m
  end
  HSQ.Help:Anchor("events.roles", meters[1], meters[#meters])

  -- your sign-up: role, answer, and the away note
  local mineCard = kit and kit:Part(host) or W.Card(detail, L["Your sign-up"])
  local awayBtn = W.Button(mineCard, L["Away for a while..."], 130, function()
    HSQ.MemberCard.AskText("HSQ_AWAY", L["When are you away? e.g. \"3-10 Dec, holiday\" (leave empty when you're back)"], "", function(text)
      HSQ.Export:SetAway(HSQ.Util.Trim(text or ""))
    end)
  end, "quiet")
  if monthCard then
    awayBtn:SetParent(monthCard); awayBtn:SetStyle("stone"); W.WidenToWords(awayBtn)
    awayBtn:SetPoint("BOTTOM", monthCard, "BOTTOM", 0, 10)
  else awayBtn:SetPoint("TOPRIGHT", -10, -7) end
  mineCard.title:SetPoint("RIGHT", awayBtn, "LEFT", -8, 0)
  mineCard.title:SetWordWrap(false)
  local roleBtn = W.Cycle(mineCard.body, 110, ROLE_OPTIONS, function(v) role = v end)
  roleBtn:SetPoint("TOPLEFT", 0, -18)
  local roleLabel = W.Label(mineCard.body, L["1. Your role"], roleBtn)
  W.AttachHelp(roleBtn, L["Your role"], L["Click to choose the role you sign up as."])
  HSQ.Help:Anchor("events.role", roleBtn)
  local mineText = W.Text(mineCard.body, "", "GameFontHighlightSmall")
  mineText:SetPoint("LEFT", roleBtn, "RIGHT", 10, 0)
  mineText:SetPoint("RIGHT", mineCard.body, "RIGHT", 0, 0)
  mineText:SetWordWrap(false)
  -- the answers sit in one row that stretches with the card; yours is the red one
  local statusButtons = {}
  for i, st in ipairs(Events.STATUSES) do
    local b = W.Button(mineCard.body, L[Events.STATUS_LABEL[st]], 80, function()
      if selected and not selected.calendar then say(Events:SignUp(selected.id, st, role)) end
    end, "stone")
    b.status = st
    statusButtons[i] = b
  end
  local answerLabel = W.Label(mineCard.body, L["2. Your answer"], statusButtons[1])
  HSQ.Help:Anchor("events.answers", statusButtons[1], statusButtons[#statusButtons])
  local function paintAnswers(mine, enabled, why)
    for _, b in ipairs(statusButtons) do
      b:SetStyle(mine and mine.status == b.status and "gold" or "stone")
      b:SetEnabledWhy(enabled, why)
    end
  end

  -- everyone who answered (or the suggested lineup), with the organiser's buttons
  local signCard = W.Card(detail, L["Sign-ups"])
  HSQ.Help:Anchor("events.signups", signCard)
  local signList = W.RichList(signCard.body, 36)
  signList.rightWidth = 84
  fill(signList, signCard.body)
  local deleteBtn = W.Button(signCard, L["Delete event"], 104, nil, "quiet")
  deleteBtn:SetPoint("TOPRIGHT", -10, -7)
  local lineupBtn = W.Button(signCard, L["Suggest lineup"], 116, nil, "stone")
  lineupBtn:SetPoint("RIGHT", deleteBtn, "LEFT", -6, 0)
  W.AttachHelp(lineupBtn, L["Suggest lineup"], L["Fills each role from the sign-ups: players most recently on standby first, then best attendance, then who signed up first."])
  if kit then
    deleteBtn:SetParent(raidCard); deleteBtn:ClearAllPoints()
    deleteBtn:SetPoint("BOTTOMRIGHT", raidCard, "BOTTOMRIGHT", -12, 11)
    lineupBtn:SetStyle("crimson"); W.WidenToWords(lineupBtn); lineupBtn:ClearAllPoints()
    lineupBtn:SetPoint("BOTTOMRIGHT", signCard, "BOTTOMRIGHT", -12, 11)
    roleLabel:Hide(); answerLabel:Hide()
  else
    signCard.title:SetPoint("RIGHT", lineupBtn, "LEFT", -8, 0)
    signCard.title:SetWordWrap(false)
  end

  -- new event form: a card over the right side
  local form = W.Card(f, L["New event"])
  form:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, 0)
  form:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", 0, 0)
  form:Hide()
  local fb = form.body
  local titleBox = W.EditBox(fb, 220)
  titleBox:SetPoint("TOPLEFT", 0, -18)
  W.Label(fb, L["Title"], titleBox)
  local day, hour, minute, team = 1, 20, 0, Teams:Default()
  local dayBtn = W.Cycle(fb, 130, dayOptions(), function(v) day = v end)
  dayBtn:SetPoint("TOPLEFT", 0, -66)
  dayBtn:SetValue(1)
  W.Label(fb, L["Day and time"], dayBtn)
  local hourOpts = {}
  for h = 0, 23 do hourOpts[#hourOpts + 1] = { value = (h + 17) % 24, label = string.format("%02d", (h + 17) % 24) } end
  local hourBtn = W.Cycle(fb, 64, hourOpts, function(v) hour = v end)
  hourBtn:SetPoint("LEFT", dayBtn, "RIGHT", 6, 0)
  hourBtn:SetValue(20)
  local minBtn = W.Cycle(fb, 64, { { value = 0, label = ":00" }, { value = 15, label = ":15" }, { value = 30, label = ":30" }, { value = 45, label = ":45" } },
    function(v) minute = v end)
  minBtn:SetPoint("LEFT", hourBtn, "RIGHT", 6, 0)
  local teamBtn = W.Cycle(fb, 160, teamOptions(), function(v) team = v end)
  teamBtn:SetPoint("TOPLEFT", 0, -116)
  teamBtn:SetValue(team)
  W.Label(fb, L["Raid team"], teamBtn)
  local repeats = 1
  local repeatBtn = W.Cycle(fb, 160, { { value = 1, label = "Just once" }, { value = 4, label = "Weekly, 4 weeks" }, { value = 8, label = "Weekly, 8 weeks" } }, function(v) repeats = v end)
  repeatBtn:SetPoint("LEFT", teamBtn, "RIGHT", 8, 0)
  W.Label(fb, L["Repeat"], repeatBtn)
  local gameCal = false
  local calBtn = W.Cycle(fb, 220, { { value = false, label = "Hearthsquare only" }, { value = true, label = "Also in the game calendar" } }, function(v) gameCal = v end)
  calBtn:SetPoint("TOPLEFT", 0, -166)
  W.Label(fb, L["Game calendar"], calBtn)
  W.AttachHelp(calBtn, L["Game calendar"], L["Also create a guild sign-up event in the game's own calendar (needs a guild rank that may add events)."])
  local saveBtn = W.Button(fb, L["Save event"], 110, nil, "crimson")
  saveBtn:SetPoint("TOPLEFT", 0, -204)
  local cancelBtn = W.Button(fb, L["Cancel"], 90, function() formOpen = false; form:Hide(); detail:Show() end, "stone")
  cancelBtn:SetPoint("LEFT", saveBtn, "RIGHT", 6, 0)
  saveBtn:SetScript("OnClick", function()
    local name = Util.Trim(titleBox:GetText() or "")
    if name == "" then HSQ:Print(L["Give the event a title."]) return end
    local base = date("*t", Util.Now() + day * 86400)
    local when = time({ year = base.year, month = base.month, day = base.day, hour = hour, min = minute })
    local ok, why
    for _, at in ipairs(Events.WeeklyDates(when, repeats)) do
      ok, why = Events:Save({ title = name, when = at, team = team })
      if not ok then break end
    end
    say(ok, why, L["Event saved and shared with the guild."])
    if ok and gameCal then
      if not Events:AddToGameCalendar({ title = name, when = when }) then
        HSQ:Print(L["Couldn't add it to the game calendar (needs calendar rights)."])
      elseif repeats > 1 then
        -- the game's calendar takes one event at a time: say which one it has
        HSQ:Print(L["Only the first date was added to the game calendar. The later weeks are in Hearthsquare alone."])
      else
        HSQ:Print(L["Also added to the game calendar."])
      end
    end
    if ok then formOpen = false; form:Hide(); detail:Show() end
  end)

  -- the new look's three columns
  local sceneOf = nil -- the painting of the picked event
  local totals = kit and W.Text(host, "", "GameFontNormalSmall") or nil
  local needed = kit and W.Text(host, "", "GameFontNormalSmall", "RIGHT") or nil
  local function hallLayout(w, h)
    local leftW = math.max(236, math.min(300, math.floor(w * 0.285)))
    local rightW = math.max(240, math.min(440, math.floor(w * 0.305)))
    local midW = w - leftW - rightW - 2 * GAP
    -- the month: as high as its weeks
    local weeks = View.MonthGrid(viewYear, viewMonth).rows
    monthCard.rowH = h >= 520 and 28 or 23
    local monthH = 38 + MONTH_WEEK + 3 + weeks * monthCard.rowH + 8 + 24 + 10
    monthCard:SetSize(leftW, monthH)
    month:SetHeight(MONTH_WEEK + 3 + weeks * monthCard.rowH)
    listCard:SetWidth(leftW)
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", 0, 0)
    list:SetPoint("BOTTOMRIGHT", 0, newBtn:IsShown() and 30 or 12)
    layoutMonth()
    -- the picked event
    raidCard:ClearAllPoints()
    raidCard:SetPoint("TOPLEFT", 0, 0); raidCard:SetPoint("BOTTOMLEFT", 0, 0)
    raidCard:SetWidth(midW)
    local inner, room = midW - 24, h - 46
    local barsH = showMeters and 18 + #meters * 19 + 6 or 0
    local foot = deleteBtn:IsShown() and 30 or 0
    local picH = math.max(0, math.min(math.floor(inner * 0.5), room - (HEAD_H + 6 + barsH + 66 + foot)))
    scene:SetShown(picH >= 50)
    local y = 0
    if picH >= 50 then
      scene:ClearAllPoints(); scene:SetPoint("TOP", 0, 2)
      scene:Show2(sceneOf or kit.PlaceScene(nil, "warroom"), inner, picH)
      y = picH + 2
    end
    head:SetShown(true); head:ClearAllPoints()
    head:SetPoint("TOPLEFT", 0, -y); head:SetPoint("RIGHT", 0, 0)
    title:SetPoint("RIGHT", head, "RIGHT", -52, 0)
    seal:ClearAllPoints(); seal:SetPoint("TOPRIGHT", 0, -(y - 6))
    seal:SetShown(selected ~= nil)
    y = y + HEAD_H + 6
    totals:SetShown(showMeters); needed:SetShown(showMeters)
    for _, m in ipairs(meters) do m:SetShown(showMeters); m.word:SetShown(showMeters); m.count:SetShown(showMeters) end
    if showMeters then
      totals:ClearAllPoints(); totals:SetPoint("TOPLEFT", 2, -y)
      needed:ClearAllPoints(); needed:SetPoint("TOPRIGHT", -2, -y)
      y = y + 18
      for i, m in ipairs(meters) do m:Place(y + (i - 1) * 19, inner) end
      y = y + #meters * 19 + 6
    end
    mineCard:ClearAllPoints()
    mineCard:SetPoint("TOPLEFT", 0, -y); mineCard:SetPoint("RIGHT", 0, 0)
    mineCard:SetHeight(60)
    roleBtn:SetPoint("TOPLEFT", 0, 0)
    mineText:ClearAllPoints()
    mineText:SetPoint("LEFT", roleBtn, "RIGHT", 10, 0)
    mineText:SetWidth(math.max(40, inner - 124))
    -- everyone who answered
    signCard:ClearAllPoints()
    signCard:SetPoint("TOPLEFT", raidCard, "TOPRIGHT", GAP, 0)
    signCard:SetPoint("BOTTOMRIGHT", 0, 0)
    signList:ClearAllPoints()
    signList:SetPoint("TOPLEFT", 0, 0)
    signList:SetPoint("BOTTOMRIGHT", 0, lineupBtn:IsShown() and 42 or 12)
    local sw = math.floor((inner - 4 * (#statusButtons - 1)) / #statusButtons)
    for i, b in ipairs(statusButtons) do
      b:SetWidth(math.min(150, sw))
      if W.Hall() then W.Hall():OneLine(b) end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", mineCard, "TOPLEFT", (i - 1) * (math.min(150, sw) + 4), -31)
    end
    local bw = w - leftW - GAP - CARD_PAD -- (the form lies over both columns)
    titleBox:SetWidth(math.max(120, math.min(320, bw)))
    teamBtn:SetWidth(200); repeatBtn:SetWidth(200); calBtn:SetWidth(240)
    fitEmpty(list)
    fitEmpty(signList)
  end

  local function layout()
    local w, h = sizeOf(f)
    if not w then return end
    if kit then return hallLayout(w, h) end
    local leftW = math.max(236, math.min(340, math.floor(w * 0.34)))
    listCard:SetWidth(leftW)
    local rw = math.max(120, w - leftW - GAP)
    -- The banner carries the event's title and date; the plain heading is for events without one.
    local headOn = not hasBanner
    local y = 0
    if banner and hasBanner then y = BANNER_H + 8 end
    local monthOn = h >= 340
    month:SetShown(monthOn)
    list:ClearAllPoints()
    list:SetPoint("TOPLEFT", listCard.body, "TOPLEFT", 0, 0)
    list:SetPoint("BOTTOMRIGHT", listCard.body, "BOTTOMRIGHT", 0, (monthOn and (MONTH_H + 6) or 0) + 14)
    layoutMonth()
    head:SetShown(headOn)
    if headOn then
      head:ClearAllPoints()
      head:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -y)
      head:SetPoint("RIGHT", detail, "RIGHT", 0, 0)
      y = y + HEAD_H + 6
    end
    local mw = math.max(40, math.floor((rw - 8 * (#meters - 1)) / #meters))
    for i, m in ipairs(meters) do
      m:SetShown(showMeters)
      m:ClearAllPoints()
      m:SetSize(mw, METER_H)
      m:SetPoint("TOPLEFT", detail, "TOPLEFT", (i - 1) * (mw + 8), -y)
    end
    if showMeters then y = y + METER_H + 8 end
    mineCard:ClearAllPoints()
    mineCard:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -y)
    mineCard:SetPoint("RIGHT", detail, "RIGHT", 0, 0)
    mineCard:SetHeight(MINE_H)
    y = y + MINE_H + GAP
    signCard:ClearAllPoints()
    signCard:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -y)
    signCard:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", 0, 0)
    -- the organiser's buttons shrink a little so the card's title keeps its room
    lineupBtn:SetWidth(rw < 420 and 104 or 120)
    deleteBtn:SetWidth(rw < 420 and 92 or 108)
    -- the answers: one row across the card
    local bw = rw - CARD_PAD
    local sw = math.max(40, math.min(130, math.floor((bw - 4 * (#statusButtons - 1)) / #statusButtons)))
    for i, b in ipairs(statusButtons) do
      b:SetWidth(sw)
      if W.Hall() then W.Hall():OneLine(b) end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", mineCard.body, "TOPLEFT", (i - 1) * (sw + 4), -66)
    end
    -- the form's inputs never run past the card
    titleBox:SetWidth(math.max(120, math.min(320, bw)))
    local half = math.max(100, math.min(200, math.floor((bw - 8) / 2)))
    teamBtn:SetWidth(half)
    repeatBtn:SetWidth(half)
    calBtn:SetWidth(math.max(120, math.min(240, bw)))
    fitEmpty(list)
    fitEmpty(signList)
  end
  f:SetScript("OnSizeChanged", layout)

  local function markSelected()
    for _, r in ipairs(rows) do r.selected = sameEvent(r.ev, selected) end
    setData(list, rows)
    if kit and listCard.RefreshMonth then listCard.RefreshMonth() end
  end

  -- Everyone who answered: yes first, then tentative, standby and no; away notes included.
  local function signupRows(signups)
    local away = {}
    for _, a in ipairs(HSQ.Export:Absences()) do away[a.name] = a.note end
    local out = {}
    for name, s in pairs(signups) do
      local line = L[Events.ROLE_LABEL[s.role or "dps"]] or ""
      if s.note and s.note ~= "" then line = line .. DOT .. s.note end
      if away[name] then
        line = line .. DOT .. L["Away"] .. ": " .. away[name]
        away[name] = nil
      end
      local row = person(name, line, L[Events.STATUS_LABEL[s.status]])
      row.order = (STATUS_ORDER[s.status] or 5) * 10 + (ROLE_ORDER[s.role or "dps"] or 3)
      out[#out + 1] = row
    end
    for name, note in pairs(away) do
      local row = person(name, note, L["Away"])
      row.order = 90
      out[#out + 1] = row
    end
    table.sort(out, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.name < b.name end)
    return out
  end

  -- auto = true when called from a refresh (something changed in the guild),
  -- false or nil when the player picked an event.
  local function showDetail(ev, auto)
    selected = ev
    if kit then sceneOf = ev and kit.PlaceScene(placeOf(ev.title), "warroom") or nil end
    if auto and formOpen then return end
    if not auto then lineupFor = nil end
    formOpen = false
    form:Hide()
    detail:Show()
    if not ev then
      hasBanner, showMeters = false, false
      if banner then banner:Hide() end
      title:SetText(#rows > 0 and L["Pick an event"] or L["No events yet."])
      info:SetText(L["Sign-ups, roles and the lineup show here."])
      mineText:SetText("")
      local pickFirst = L["Pick an event first."]
      paintAnswers(nil, false, pickFirst)
      lineupBtn:SetEnabledWhy(false, pickFirst); deleteBtn:SetEnabledWhy(false, pickFirst)
      signCard:SetTitle(L["Sign-ups"])
      lineupBtn:SetText(L["Suggest lineup"])
      signList.emptyText = nil
      setData(signList, {})
      layout()
      return
    end
    title:SetText(ev.title)
    -- painted banner for events in a known dungeon or raid
    local teamObj = ev.team and Teams:Get(ev.team)
    local whenText = W.When(ev.when) .. (teamObj and (DOT .. teamObj.name) or "")
    local place = banner and placeOf(ev.title)
    local notes = ev.notes and ev.notes:gsub("[\r\n]+", " ") or nil
    -- no known place: a scene by kind (meeting, pvp, social) when the title says so
    local kind = banner and not place and Events.KindOf and Events.KindOf(ev.title) or nil
    local sub = whenText .. (notes and (DOT .. notes) or "")
    hasBanner = banner and (place or kind) and banner:Set(place and place.map, ev.title, sub, kind, place and place.name) or false
    if banner and not hasBanner then banner:Hide() end
    if ev.calendar then
      showMeters = false
      info:SetText(W.When(ev.when) .. DOT .. L["from the guild calendar"])
      mineText:SetText("")
      local inGame = L["This event is in the game's calendar. Sign up there."]
      paintAnswers(nil, false, inGame)
      lineupBtn:SetEnabledWhy(false, inGame); deleteBtn:SetEnabledWhy(false, inGame)
      signCard:SetTitle(L["Sign-ups"])
      lineupBtn:SetText(L["Suggest lineup"])
      signList.emptyText = L["This event is in the game's calendar. Sign up there."]
      setData(signList, {})
      layout()
      return
    end
    showMeters = true
    lineupBtn:SetEnabledWhy(true)
    deleteBtn:SetEnabledWhy(Events:CanManage(ev), L["Only an officer or this event's own team leader can delete it."])
    info:SetText(whenText .. (ev.notes and (DOT .. ev.notes:gsub("[\r\n]+", " ")) or ""))
    local signups = Events:Signups(ev.id)
    local mine = signups[HSQ.Members.me]
    -- show my saved role when I open an event, but don't undo a choice I'm making
    if mine and mine.role and roleFor ~= ev.id then roleBtn:SetValue(mine.role); role = mine.role end
    roleFor = ev.id
    mineText:SetText(mine and (L["You: "] .. L[Events.STATUS_LABEL[mine.status]] .. " (" .. L[Events.ROLE_LABEL[mine.role or "dps"]] .. ")")
      or L["You haven't answered yet."])
    paintAnswers(mine, true)
    -- how full each role is (yes and tentative count, as in the lineup)
    local have = { tank = 0, heal = 0, dps = 0 }
    for _, s in pairs(signups) do
      local r = s.role or "dps"
      if (s.status == "yes" or s.status == "tentative") and have[r] then have[r] = have[r] + 1 end
    end
    local roles = ev.roles or {}
    local inAll, short = 0, 0
    for i, r in ipairs(Events.ROLES) do
      local n, want = have[r] or 0, tonumber(roles[r]) or 0
      local m = meters[i]
      inAll, short = inAll + n, short + math.max(0, want - n)
      if m.count then m.count:SetText(want > 0 and (n .. " / " .. want) or tostring(n)) end
      m:Set(want > 0 and n / want or (n > 0 and 1 or 0), string.format("%s %d/%d", L[Events.ROLE_LABEL[r]], n, want), want > 0 and n >= want)
      if m.roleColor then -- the filled part takes the role's colour; a full role is brighter
        local c = m.roleColor
        m.fill:SetColorTexture(c[1], c[2], c[3], (want > 0 and n >= want) and 1 or 0.8)
      end
    end
    if kit then
      totals:SetText(string.format(L["%d signed up"], inAll))
      needed:SetText(short > 0 and string.format(L["%d more needed"], short) or "")
    end
    layout()
    if auto and lineupFor == ev.id then return end -- keep the suggested lineup on screen
    signCard:SetTitle(L["Sign-ups"])
    lineupBtn:SetText(L["Suggest lineup"])
    signList.emptyText = L["Nobody has answered yet."]
    setData(signList, signupRows(signups))
  end

  lineupBtn:SetScript("OnClick", function()
    if not selected or selected.calendar then return end
    if lineupFor == selected.id then -- back to the sign-ups
      lineupFor = nil
      showDetail(selected, true)
      return
    end
    local att = Raids:Attendance(selected.team or Teams:Default(), 10)
    local stats = {}
    for name, a in pairs(att) do stats[name] = { pct = a.pct, benched = a.benched } end
    local signups = Events:Signups(selected.id)
    local r = Events.SuggestLineup(signups, selected.roles or { tank = 2, heal = 5, dps = 18 }, stats)
    -- the grey line under a name: role (standby rows), tentative, attendance; nil shows the class
    local function note(name, first)
      local parts = { first }
      local s = signups[name]
      if s and s.status == "tentative" then parts[#parts + 1] = L["Tentative"] end
      if stats[name] then parts[#parts + 1] = string.format("%s %d%%", L["Attendance"], math.floor(stats[name].pct * 100 + 0.5)) end
      return #parts > 0 and table.concat(parts, DOT) or nil
    end
    local out = {}
    for _, role2 in ipairs(Events.ROLES) do
      local label = L[Events.ROLE_LABEL[role2]]
      for _, name in ipairs(r.lineup[role2]) do out[#out + 1] = person(name, note(name), label) end
      if r.missing[role2] then
        out[#out + 1] = { icon = iconPath("people", "INV_Misc_GroupNeedMore"), title = label .. string.format(L["  (%d more needed)"], r.missing[role2]),
          line = L["Not enough sign-ups for this role."] }
      end
    end
    for _, name in ipairs(r.bench) do
      local s = signups[name]
      out[#out + 1] = person(name, note(name, L[Events.ROLE_LABEL[s and s.role or "dps"]]), L["Standby"])
    end
    lineupFor = selected.id
    signCard:SetTitle(L["Suggested lineup"])
    lineupBtn:SetText(L["Show sign-ups"])
    signList.emptyText = L["Nobody has answered yet."]
    setData(signList, out)
  end)
  deleteBtn:SetScript("OnClick", function()
    if not selected or selected.calendar then return end
    W.Confirm("HSQ_DELETE_EVENT", string.format(L["Delete %s?"], selected.title), function()
      say(Events:Delete(selected.id))
      showDetail(nil)
      f:Refresh() -- shows the next event
    end)
  end)
  newBtn:SetScript("OnClick", function()
    teamBtn:SetOptions(teamOptions())
    dayBtn:SetOptions(dayOptions())
    titleBox:SetText("")
    formOpen = true
    detail:Hide()
    form:Show()
  end)

  function f:Refresh()
    layout()
    local canManage = HSQ.Permissions:Can("events.manage")
    for _, t in ipairs(Teams:All()) do if Teams:IsLeader(t.id, HSQ.Members.me) then canManage = true end end
    newBtn:SetShown(canManage); lineupBtn:SetShown(canManage); deleteBtn:SetShown(canManage)
    local evs = Events:Upcoming()
    for _, ev in ipairs(Events:CalendarEvents()) do evs[#evs + 1] = ev end
    table.sort(evs, function(a, b) return a.when < b.when end)
    rows = {}
    for _, ev in ipairs(evs) do
      local teamObj = ev.team and Teams:Get(ev.team)
      local when = W.When(ev.when)
      local row = { ev = ev, title = ev.title, line = when .. (teamObj and not kit and (DOT .. teamObj.name) or ""),
        onClick = function() showDetail(ev); markSelected() end }
      local tip = { when .. (teamObj and (DOT .. teamObj.name) or "") }
      if ev.calendar then
        row.icon, row.right = iconPath("calendar", "INV_Misc_PocketWatch_01"), ""
        tip[#tip + 1] = L["This event is in the game's calendar. Sign up there."]
      else
        local count, want = 0, 0
        for _, s in pairs(Events:Signups(ev.id)) do if s.status == "yes" or s.status == "tentative" then count = count + 1 end end
        for _, r in ipairs(Events.ROLES) do want = want + (tonumber(ev.roles and ev.roles[r]) or 0) end
        local place = placeOf(ev.title)
        row.icon = place and not place.field and HSQ.Atlas:Icon(place) or iconPath("swords", "Ability_Warrior_BattleShout")
        local plate = kit and place and HSQ.Skin:PlacePlate(place.map, place.name)
        if plate then row.setIcon = function(tex) HSQ.Skin:FitPlate(tex, plate, 1, 1) end end
        row.right = want > 0 and string.format("%d/%d", count, want) or tostring(count)
        tip[#tip + 1] = string.format(L["%d signed up"], count)
        if ev.notes then tip[#tip + 1] = ev.notes end
      end
      row.tooltip = { title = ev.title, body = table.concat(tip, "\n") }
      rows[#rows + 1] = row
    end
    if selected and not selected.calendar then selected = Events:Get(selected.id) end
    -- nothing picked (or the picked event is gone): show the next one
    if not selected then selected = evs[1] end
    markSelected()
    showDetail(selected, true)
    listCard.RefreshMonth()
  end

  -- the month: the number of each day, a dot where an event falls, today marked;
  -- a click on an event day picks that event in the list
  f.monthCells = cells
  function listCard.RefreshMonth()
    local grid = View.MonthGrid(viewYear, viewMonth)
    monthTitleFs:SetText(monthTitle(viewYear, viewMonth))
    layoutMonth()
    local byDay = {}
    local function add(ev)
      local k = View.DayKey(ev.when)
      byDay[k] = byDay[k] or {}
      byDay[k][#byDay[k] + 1] = ev
    end
    for _, ev in ipairs(Events:Upcoming()) do add(ev) end
    for _, ev in ipairs(Events:CalendarEvents()) do add(ev) end
    local todayKey = View.DayKey(Util.Now())
    for i, cell in ipairs(cells) do
      local d = i - grid.offset
      if d >= 1 and d <= grid.days then
        local key = viewYear * 10000 + viewMonth * 100 + d
        local evs = byDay[key]
        if evs then table.sort(evs, function(a, b) return a.when < b.when end) end
        cell.day, cell.dayEvents = d, evs
        cell.num:SetText(tostring(d))
        cell.num:SetAlpha(evs and 1 or 0.6)
        cell.dot:SetShown(evs ~= nil)
        cell.today:SetShown(key == todayKey)
        if cell.Paint then cell:Paint(evs ~= nil, evs ~= nil and selected ~= nil and View.DayKey(selected.when) == key) end
        cell.tip = evs and evs[1].title or nil
        cell.onPick = evs and function() showDetail(evs[1]); markSelected() end or nil
      else
        cell.day, cell.dayEvents, cell.tip, cell.onPick = nil, nil, nil, nil
      end
    end
  end
end

---------------------------------------------------------------------------
-- Raid night tab: a live board. Tiles for the running raid, who's in it and
-- on standby, and the Warmarks waiting to be awarded.
---------------------------------------------------------------------------
local function raidTab(f)
  local team = Teams:Default()
  local teamBtn = W.Cycle(f, 170, teamOptions(), function(v) team = v; f:Refresh() end)
  teamBtn:SetPoint("TOPLEFT", 0, -16)
  W.Label(f, L["Raid team"], teamBtn)
  HSQ.Help:Anchor("raid.team", teamBtn)
  local startBtn = W.Button(f, L["Start raid"], 120, nil, "crimson")
  startBtn:SetPoint("LEFT", teamBtn, "RIGHT", 10, 0)
  HSQ.Help:Anchor("raid.start", startBtn)
  W.AttachHelp(startBtn, function()
    if Raids:Current() then return L["End raid"], L["Stops recording. It asks first."] end
    return L["Start raid"], L["Starts recording: who's here (every 10 minutes), bosses killed and standby. Only you need to do this; everyone else gets the records."]
  end)
  -- Raids:Start adds the start record and begins attendance checks; it posts nothing in chat
  local startNote = W.Text(f, L["Starts the record only. No chat message is sent."], "GameFontDisableSmall")
  startNote:SetPoint("TOPLEFT", startBtn, "BOTTOMLEFT", 2, -2)
  local snapBtn = W.Button(f, L["Check attendance now"], 170, function() Raids:Snapshot(); f:Refresh() end, "stone")
  snapBtn:SetPoint("LEFT", startBtn, "RIGHT", 6, 0)

  local tiles = {
    W.StatTile(f, iconPath("swords", "Ability_Warrior_BattleShout"), L["Raid"]),
    W.StatTile(f, iconPath("scroll", "INV_Misc_Note_02"), L["Attendance checks"]),
    W.StatTile(f, iconPath("trophy", "INV_Misc_Token_ArgentCrusade"), L["Bosses defeated"]),
    W.StatTile(f, iconPath("people", "INV_Misc_GroupNeedMore"), L["On standby"]),
  }
  HSQ.Help:Anchor("raid.tiles", tiles[1], tiles[4])

  -- who's here, with the standby controls under the list while I'm recording
  local raidCard = W.Card(f, L["In the raid"])
  local raidList = W.RichList(raidCard.body, 36)
  raidList.rightWidth = 70
  local benchBox = W.EditBox(raidCard.body, 200)
  benchBox:SetPoint("BOTTOMLEFT", 0, 30)
  benchBox:SetPoint("RIGHT", raidCard.body, "RIGHT", 0, 0)
  W.Label(raidCard.body, L["Players on standby (comma-separated)"], benchBox)
  W.AttachHelp(benchBox, L["Standby"], L["Type the names of players on standby, separated by commas. They earn attendance and Warmarks as if they were in the raid."])
  local benchAdd = W.Button(raidCard.body, L["Add to standby"], 130, function()
    for _, n in ipairs(splitNames(benchBox:GetText())) do Raids:SetBench(n, true) end
    benchBox:SetText(""); f:Refresh()
  end, "stone")
  benchAdd:SetPoint("BOTTOMLEFT", 0, 0)
  local benchRemove = W.Button(raidCard.body, L["Remove"], 90, function()
    for _, n in ipairs(splitNames(benchBox:GetText())) do Raids:SetBench(n, false) end
    benchBox:SetText(""); f:Refresh()
  end, "quiet")
  benchRemove:SetPoint("LEFT", benchAdd, "RIGHT", 4, 0)

  -- the latest finished raid that hasn't been paid yet
  local payCard = W.Card(f, L["Warmarks to award"])
  HSQ.Help:Anchor("raid.pay", payCard)
  local payNote = W.Text(payCard.body, "", "GameFontHighlightSmall")
  payNote:SetPoint("TOPLEFT", 0, 0)
  payNote:SetPoint("RIGHT", payCard.body, "RIGHT", 0, 0)
  payNote:SetHeight(26)
  payNote:SetWordWrap(true)
  payNote:SetJustifyV("TOP")
  local payList = W.RichList(payCard.body, 36)
  payList.rightWidth = 60
  payList.emptyText = L["Warmarks from finished raids wait here to be awarded."]
  local awardBtn = W.Button(payCard.body, L["Award these Warmarks"], 190, nil, "crimson")
  awardBtn:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("raid.award", awardBtn)
  W.AttachHelp(awardBtn, L["Award these Warmarks"], L["Records the Warmarks earned in this raid (on time, bosses, staying to the end, standby). Needs the Edit Warmarks right."])
  local pendingRaid, pendingAmounts
  local benchOn, canAward = false, false

  local function layout()
    local w = sizeOf(f)
    if not w then return end
    local rowH = TOP_ROW + 10 -- room for the small line under Start raid
    W.LayoutTiles(f, tiles, GAP, rowH)
    local top = rowH + TILE_H + GAP
    raidCard:ClearAllPoints()
    raidCard:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -top)
    raidCard:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    raidCard:SetWidth(math.floor((w - GAP) / 2))
    payCard:ClearAllPoints()
    payCard:SetPoint("TOPLEFT", raidCard, "TOPRIGHT", GAP, 0)
    payCard:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    raidList:ClearAllPoints()
    raidList:SetPoint("TOPLEFT", raidCard.body, "TOPLEFT", 0, 0)
    raidList:SetPoint("BOTTOMRIGHT", raidCard.body, "BOTTOMRIGHT", 0, benchOn and 84 or 0)
    payList:ClearAllPoints()
    payList:SetPoint("TOPLEFT", payCard.body, "TOPLEFT", 0, pendingRaid and -30 or 0)
    payList:SetPoint("BOTTOMRIGHT", payCard.body, "BOTTOMRIGHT", 0, canAward and 40 or 0)
    fitEmpty(raidList)
    fitEmpty(payList)
  end
  f:SetScript("OnSizeChanged", layout)

  startBtn:SetScript("OnClick", function()
    if Raids:Current() then
      W.Confirm("HSQ_END_RAID", L["End the raid and stop recording?"], function()
        local _, why = Raids:End()
        if why then HSQ:Print(why) end
        f:Refresh()
      end)
    else
      local _, why, open = Raids:Start(team)
      if open then
        -- somebody else records this raid: one raid has one recording, so offer to take it over
        W.Confirm("HSQ_TAKE_RAID", why .. " " .. L["Take over the recording? It stays the same raid."], function()
          local _, no = Raids:TakeOver(open.id)
          if no then HSQ:Print(no) end
          f:Refresh()
        end)
      elseif why then
        HSQ:Print(why)
      end
      f:Refresh()
    end
  end)
  awardBtn:SetScript("OnClick", function()
    if not pendingRaid then return end
    local ok, why = Warmarks:Award(pendingRaid.team, pendingAmounts, L["Raid attendance"], pendingRaid.id)
    say(ok, why, L["Warmarks awarded."])
    f:Refresh()
  end)

  function f:Refresh()
    layout()
    teamBtn:SetOptions(teamOptions())
    teamBtn:SetValue(team)
    local cur = Raids:Current()
    local canRecord = Raids:CanRecord(team)
    startBtn:SetShown(canRecord)
    startNote:SetShown(canRecord and cur == nil)
    snapBtn:SetShown(canRecord and cur ~= nil)
    startBtn:SetText(cur and L["End raid"] or L["Start raid"])
    benchOn = cur ~= nil
    benchBox:SetShown(benchOn); benchBox.label:SetShown(benchOn); benchAdd:SetShown(benchOn); benchRemove:SetShown(benchOn)

    -- The raid on the board: the one I'm recording, or else this team's raid that
    -- someone else is recording right now (its records arrive on their own).
    local live, started = cur and Raids:Get(cur.id), cur and cur.started
    if not cur then
      local newest = Raids:ForTeam(team)[1]
      if newest and not newest.finish and Util.Now() - newest.start < Raids.MAX_HOURS * 3600 then live, started = newest, newest.start end
    end
    local lastCheck = live and live.snaps[#live.snaps]
    local standby, seen = {}, {}
    if cur then
      for n in pairs(cur.bench or {}) do standby[#standby + 1] = n end
    else
      for _, n in ipairs(lastCheck and lastCheck.bench or {}) do standby[#standby + 1] = n end
    end
    table.sort(standby)
    if started then tiles[1]:Set(date("%H:%M", started), L["Running since"]) else tiles[1]:Set(L["Not running"], L["Raid"]) end
    -- before a raid the tiles say 0, not a bare dash
    tiles[2]:Set(live and #live.snaps or 0)
    tiles[3]:Set(live and #live.bosses or 0)
    tiles[4]:Set(started and #standby or 0)

    local rows = {}
    for _, n in ipairs(standby) do
      seen[n] = true
      rows[#rows + 1] = person(n, nil, L["Standby"])
    end
    local present = {}
    for _, n in ipairs(lastCheck and lastCheck.names or {}) do if not seen[n] then seen[n] = true; present[#present + 1] = n end end
    table.sort(present)
    for _, n in ipairs(present) do rows[#rows + 1] = person(n, nil, "") end
    if started then raidList.emptyText = L["No attendance check yet."]
    else raidList.emptyText = canRecord and L["Pick a team above and press Start raid."] or L["The raid leader records raids. Your attendance and Warmarks appear here automatically."] end
    setData(raidList, rows)

    -- Warmarks preview for the latest finished raid that hasn't been paid yet
    pendingRaid, pendingAmounts = nil, nil
    local paid = {}
    for _, e in ipairs(HSQ.Ledger:Entries("wm")) do if e.d.raid then paid[e.d.raid] = true end end
    for _, r in ipairs(Raids:ForTeam(team)) do
      if r.finish and not paid[r.id] then pendingRaid = r; break end
    end
    rows = {}
    if pendingRaid then
      pendingAmounts = Raids.EarnedIn(pendingRaid, Warmarks:Config(team))
      local here, kills = {}, {}
      for _, s in ipairs(pendingRaid.snaps) do for _, n in ipairs(s.names) do here[n] = true end end
      for _, b in ipairs(pendingRaid.bosses) do for _, n in ipairs(b.names) do kills[n] = (kills[n] or 0) + 1 end end
      for name, amount in pairs(pendingAmounts) do
        local row = person(name, here[name] and string.format(L["%d of %d bosses"], kills[name] or 0, #pendingRaid.bosses) or L["On standby"], "+" .. tostring(amount))
        row.amount = amount
        rows[#rows + 1] = row
      end
      table.sort(rows, function(a, b) if a.amount ~= b.amount then return a.amount > b.amount end return a.name < b.name end)
      payNote:SetText(string.format(L["Warmarks earned on %s (not yet awarded)"], date("%d %b", pendingRaid.start)))
    else
      payNote:SetText("")
    end
    canAward = pendingRaid ~= nil and HSQ.Permissions:Can("points.edit")
    awardBtn:SetShown(canAward)
    layout() -- the lists make room for the standby controls and the Award button
    setData(payList, rows)
  end
  HSQ:On("RAID_CHANGED", function() if f:IsVisible() then f:Refresh() end end)
end

---------------------------------------------------------------------------
-- Teams tab: the raid teams on the left, the picked team's details on the right.
---------------------------------------------------------------------------
local function teamsTab(f)
  local current
  local editOn = false

  local listCard = W.Card(f, L["Raid teams"])
  HSQ.Help:Anchor("teams.list", listCard)
  local list = W.RichList(listCard.body, 40)
  list.rightWidth = 76
  fill(list, listCard.body)
  local newBtn = W.WidenToWords(W.Button(listCard, L["New team"], 100, nil, "stone"))
  newBtn:SetPoint("TOPRIGHT", -10, -7)
  HSQ.Help:Anchor("teams.new", newBtn)

  local edit = W.Card(f, L["Team details"])
  HSQ.Help:Anchor("teams.edit", edit)
  local eb = edit.body
  local nameBox = W.EditBox(eb, 220)
  nameBox:SetPoint("TOPLEFT", 0, -18)
  W.Label(eb, L["Name"], nameBox)
  -- members and leaders are picked from the guild (search, tick, chips), never typed with commas
  local everyone, membersBox
  membersBox = W.MemberPicker(eb, 260, function(names)
    -- picking somebody means the team is not everyone any more
    if #names > 0 and everyone and everyone:GetChecked() then everyone:SetChecked(false) end
  end)
  membersBox:SetPoint("TOPLEFT", 0, -66)
  W.Label(eb, L["Members"], membersBox)
  -- no names to type or pick: tick this and the team is the whole guild
  everyone = W.CheckBox(eb)
  everyone:SetSize(22, 22)
  everyone:SetPoint("TOPLEFT", eb, "TOPLEFT", 90, -45)
  everyone.text = W.Text(everyone, L["Everyone in the guild"], "GameFontHighlightSmall")
  everyone.text:SetPoint("LEFT", everyone, "RIGHT", 2, 1)
  everyone:SetHitRectInsets(0, -150, 0, 0)
  local function showPicker()
    local all = everyone:GetChecked() and true or false
    membersBox:SetShown(not all)
  end
  everyone:SetScript("OnClick", function(self)
    if self:GetChecked() then membersBox:SetNames(nil) end
    showPicker()
  end)
  W.AttachHelp(everyone, L["Everyone in the guild"], L["The team is the whole guild. Untick it to pick the members one by one."])
  local leadersBox = W.MemberPicker(eb, 260)
  leadersBox:SetPoint("TOPLEFT", 0, -114)
  W.Label(eb, L["Raid leaders"], leadersBox)
  W.AttachHelp(leadersBox.search, L["Raid leaders"], L["Leaders may create events, record raids and run loot for this team, even without an officer rank."])
  f.teamPickers = { members = membersBox, leaders = leadersBox }
  f.everyoneBox = everyone
  local charterOpts = {}
  for _, key in ipairs(HSQ.Charter.BUNDLE_ORDER) do charterOpts[#charterOpts + 1] = { value = "bundle:" .. key, label = HSQ.Charter.BUNDLES[key].name } end
  local charterValue = "bundle:sr_wm"
  local charterBtn = W.Cycle(eb, 220, charterOpts, function(v) charterValue = v end)
  charterBtn:SetPoint("TOPLEFT", 0, -162)
  HSQ.Help:Anchor("teams.loot", charterBtn)
  W.Label(eb, L["Loot rules"], charterBtn)
  local saveBtn = W.Button(eb, L["Save team"], 100, nil, "crimson")
  saveBtn:SetPoint("TOPLEFT", 0, -200)
  HSQ.Help:Anchor("teams.save", saveBtn)
  local deleteBtn = W.Button(eb, L["Delete team"], 100, nil, "stone")
  deleteBtn:SetPoint("LEFT", saveBtn, "RIGHT", 6, 0)

  -- Roles: the same card turned over. Every member of the team with the role
  -- they raid in; a click picks one, the box under the list sets the role.
  local rolesOn, roleFor = false, nil
  local rolesBtn = W.Button(eb, L["Roles"], 80, nil, "stone")
  rolesBtn:SetPoint("LEFT", deleteBtn, "RIGHT", 6, 0)
  W.AttachHelp(rolesBtn, L["Roles"], L["Set the role each member raids in: tank, healer, melee, caster or ranged. Their Be Prepared list and enchant advice follow it."])
  HSQ.Help:Anchor("teams.roles", rolesBtn)
  local roleList = W.RichList(eb, 30)
  roleList.rightWidth = 110
  roleList.emptyText = L["This team has no members yet."]
  local OWN = "\1own" -- the "their own choice" line of the role box
  local roleDrop = W.Dropdown(eb, 170, { { value = OWN, label = "Their own choice" } }, nil)
  roleDrop:SetPoint("BOTTOMLEFT", eb, "BOTTOMLEFT", 0, 0)
  local roleLabel = W.Label(eb, L["Pick a member above"], roleDrop)
  local backBtn = W.Button(eb, L["Back to the team"], 140, nil, "stone")
  backBtn:SetPoint("BOTTOMRIGHT", eb, "BOTTOMRIGHT", 0, 0)
  roleList:SetPoint("TOPLEFT", eb, "TOPLEFT", 0, 0)
  roleList:SetPoint("BOTTOMRIGHT", eb, "BOTTOMRIGHT", 0, 46)
  f.teamRoles = { button = rolesBtn, list = roleList, drop = roleDrop, back = backBtn }

  local function layout()
    local w = sizeOf(f)
    if not w then return end
    -- without the details card (members who can't edit teams) the list takes the page
    local leftW = editOn and math.max(250, math.min(460, math.floor((w - GAP) * 0.46))) or w
    listCard:ClearAllPoints()
    listCard:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    listCard:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    listCard:SetWidth(leftW)
    edit:ClearAllPoints()
    edit:SetPoint("TOPLEFT", f, "TOPLEFT", leftW + GAP, 0)
    edit:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    local bw = math.max(120, w - leftW - GAP - CARD_PAD)
    nameBox:SetWidth(math.min(260, bw))
    membersBox:SetWidth(math.min(420, bw))
    leadersBox:SetWidth(math.min(420, bw))
    charterBtn:SetWidth(math.min(240, bw))
    fitEmpty(list)
  end
  f:SetScript("OnSizeChanged", layout)

  local makingNew = false -- New team pressed: the details stay empty for the new one
  local function showTeam(t)
    current = t
    nameBox:SetText(t and t.name or "")
    membersBox:SetNames(t and type(t.members) == "table" and t.members or nil)
    everyone:SetChecked(#membersBox:GetNames() == 0)
    showPicker()
    leadersBox:SetNames(t and type(t.leaders) == "table" and t.leaders or nil)
    charterValue = t and t.charter or "bundle:sr_wm"
    charterBtn:SetValue(charterValue)
  end
  saveBtn:SetScript("OnClick", function()
    local name = Util.Trim(nameBox:GetText() or "")
    if name == "" then HSQ:Print(L["Give the team a name."]) return end
    local team = { id = current and not current.virtual and current.id or nil, name = name, charter = charterValue, leaders = {} }
    local members = membersBox:GetNames()
    if #members == 0 and not everyone:GetChecked() then HSQ:Print(L["Pick the members, or tick Everyone in the guild."]) return end
    if #members > 0 then team.members = {}; for _, n in ipairs(members) do team.members[n] = true end end
    -- the roles stay with the team (of those who are still in it)
    if current and type(current.roles) == "table" then
      for n, role in pairs(current.roles) do
        if team.members == nil or team.members[n] then
          team.roles = team.roles or {}
          team.roles[n] = role
        end
      end
    end
    for _, n in ipairs(leadersBox:GetNames()) do team.leaders[n] = true end
    local ok, why = Teams:Save(team)
    say(ok, why, L["Team saved and shared with the guild."])
  end)
  deleteBtn:SetScript("OnClick", function()
    if not current or current.virtual then return end
    W.Confirm("HSQ_DELETE_TEAM", string.format(L["Delete the team %s? Its records are kept."], current.name), function()
      say(Teams:Delete(current.id)); showTeam(nil); makingNew = false
    end)
  end)
  newBtn:SetScript("OnClick", function() showTeam(nil); makingNew = true; rolesOn = false; f:Refresh() end)
  rolesBtn:SetScript("OnClick", function() rolesOn, roleFor = true, nil; f:Refresh() end)
  backBtn:SetScript("OnClick", function() rolesOn = false; f:Refresh() end)
  roleDrop.onChange = function(v)
    if not (current and roleFor) then return end
    local saved, why = Teams:SetRole(current.id, roleFor, v ~= OWN and v or nil)
    say(saved, why)
    -- (the automatic team gets a number of its own when it is first saved)
    if saved and saved.id then current = Teams:Get(saved.id) or current end
    f:Refresh()
  end
  -- the details and the roles share the card: one of the two shows
  local function turn()
    local details = not rolesOn
    for _, x in ipairs({ nameBox, leadersBox, charterBtn, saveBtn, everyone }) do
      x:SetShown(details)
      if x.label then x.label:SetShown(details) end
    end
    if membersBox.label then membersBox.label:SetShown(details) end
    if details then showPicker() else membersBox:Hide() end
    for _, x in ipairs({ roleList, roleDrop, backBtn }) do x:SetShown(rolesOn) end
    roleLabel:SetShown(rolesOn)
    edit:SetTitle(rolesOn and L["Roles in the team"] or L["Team details"])
  end

  function f:Refresh()
    -- with nothing picked (or the picked team gone), the first team shows its details
    local all = Teams:All()
    local still = false
    for _, t in ipairs(all) do if current and current.id == t.id then still = true end end
    if not still and not (makingNew and current == nil) then
      if all[1] then showTeam(all[1]) elseif current then showTeam(nil) end
    end
    local canEdit = HSQ.Permissions:Can("events.manage")
    editOn = (canEdit or (current and Teams:IsLeader(current.id, HSQ.Members.me))) and true or false
    edit:SetShown(editOn)
    newBtn:SetShown(canEdit)
    -- roles are for a team that exists: not while a new one is being made
    if rolesOn and not (editOn and current) then rolesOn = false end
    turn()
    deleteBtn:SetShown(canEdit and not rolesOn)
    rolesBtn:SetShown(editOn and current ~= nil and not rolesOn)
    layout()
    if rolesOn then
      local Supplies = HSQ.Supplies
      local roleRows, found = {}, false
      for _, name in ipairs(Teams:Members(current.id)) do
        local set = Teams:RoleOf(name, current.id)
        local now = set or (Supplies and Supplies.RoleOf and Supplies:RoleOf(name)) or nil
        local words = now and Supplies and Supplies.ROLE_LABEL[now] and L[Supplies.ROLE_LABEL[now]] or ""
        local row = person(name, set and L["Set by the team"] or L["Their own choice"], words)
        row.member = nil -- a click picks the member here, it does not open their card
        row.selected = roleFor == name
        row.onClick = function() roleFor = name; f:Refresh() end
        roleRows[#roleRows + 1] = row
        if roleFor == name then found = true end
      end
      if not found then roleFor = nil end
      setData(roleList, roleRows)
      local options = { { value = OWN, label = "Their own choice" } }
      if roleFor then
        local m = HSQ.Members:Get(roleFor)
        for _, role in ipairs(HSQ.SupplyData.RolesOf(m and m.class)) do
          options[#options + 1] = { value = role, label = Supplies.ROLE_LABEL[role] }
        end
      end
      roleDrop:SetOptions(options)
      roleDrop:SetValue(roleFor and Teams:RoleOf(roleFor, current.id) or OWN)
      roleLabel:SetText(roleFor and string.format(L["Role of %s"], roleFor) or L["Pick a member above"])
      roleDrop:SetAlpha(roleFor and 1 or 0.5)
    end
    local rows = {}
    for _, t in ipairs(Teams:All()) do
      local n = type(t.members) == "table" and Util.Count(t.members) or nil
      local c = HSQ.Charter:Get(t.charter or "bundle:sr_wm")
      local rules = c and type(c.name) == "string" and L[c.name] or ""
      local leaders = {}
      if type(t.leaders) == "table" then for name in pairs(t.leaders) do leaders[#leaders + 1] = name end end
      table.sort(leaders)
      local tip = { L["Loot rules"] .. ": " .. rules }
      if #leaders > 0 then tip[#tip + 1] = L["Raid leaders"] .. ": " .. table.concat(leaders, ", ") end
      rows[#rows + 1] = {
        icon = iconPath("swords", "Ability_Warrior_BattleShout"), title = t.name, line = rules,
        right = n and HSQ.Util.Plural(n, L["1 member"], L["%d members"]) or L["everyone"],
        selected = current ~= nil and current.id == t.id,
        tooltip = { title = t.name, body = table.concat(tip, "\n") },
        onClick = function() makingNew = false; showTeam(t); f:Refresh() end,
      }
    end
    setData(list, rows)
  end
end

---------------------------------------------------------------------------
-- Attendance tab: tiles, every raider's attendance, and the bosses defeated.
---------------------------------------------------------------------------
local function attendanceTab(f)
  local team = Teams:Default()
  local teamBtn = W.Cycle(f, 170, teamOptions(), function(v) team = v; f:Refresh() end)
  teamBtn:SetPoint("TOPLEFT", 0, -16)
  W.Label(f, L["Raid team"], teamBtn)
  HSQ.Help:Anchor("attendance.team", teamBtn)

  local tiles = {
    W.StatTile(f, iconPath("calendar", "INV_Misc_PocketWatch_01"), L["Raids held"]),
    W.StatTile(f, iconPath("people", "INV_Misc_GroupNeedMore"), L["Average attendance"]),
    W.StatTile(f, iconPath("trophy", "INV_Misc_Token_ArgentCrusade"), L["Bosses defeated"]),
  }
  HSQ.Help:Anchor("attendance.tiles", tiles[1], tiles[3])
  local attCard = W.Card(f, L["Attendance"])
  HSQ.Help:Anchor("attendance.list", attCard)
  local attList = W.RichList(attCard.body, 36)
  attList.rightWidth = 50
  fill(attList, attCard.body)
  attList.emptyText = L["No raids recorded yet."]
  local bossCard = W.Card(f, L["Boss progress"])
  HSQ.Help:Anchor("attendance.boss", bossCard)
  local bossList = W.RichList(bossCard.body, 36)
  bossList.rightWidth = 70
  fill(bossList, bossCard.body)
  bossList.emptyText = L["No bosses recorded yet."]

  local function layout()
    local w, h = sizeOf(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, TOP_ROW)
    local top = TOP_ROW + TILE_H + GAP
    attCard:ClearAllPoints()
    bossCard:ClearAllPoints()
    attCard:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -top)
    bossCard:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    if w >= 520 then -- side by side
      attCard:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
      attCard:SetWidth(math.floor((w - GAP) * 0.56))
      bossCard:SetPoint("TOPLEFT", attCard, "TOPRIGHT", GAP, 0)
    else -- stacked, half the height each
      attCard:SetPoint("RIGHT", f, "RIGHT", 0, 0)
      attCard:SetHeight(math.max(60, math.floor((h - top - GAP) / 2)))
      bossCard:SetPoint("TOPLEFT", attCard, "BOTTOMLEFT", 0, -GAP)
    end
    fitEmpty(attList)
    fitEmpty(bossList)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    teamBtn:SetOptions(teamOptions())
    teamBtn:SetValue(team)
    local att, held = Raids:Attendance(team, 10)
    local rows, sum = {}, 0
    for name, a in pairs(att) do
      local parts = { string.format(L["%d of %d raids"], a.attended, a.held) }
      if a.benched > 0 then parts[#parts + 1] = string.format(L["%d on standby"], a.benched) end
      if a.last then parts[#parts + 1] = L["Last raid"] .. " " .. date("%d %b", a.last) end
      local row = person(name, table.concat(parts, DOT), string.format("%d%%", math.floor(a.pct * 100 + 0.5)))
      row.sort = a.pct
      rows[#rows + 1] = row
      sum = sum + a.pct
    end
    table.sort(rows, function(a, b) if a.sort ~= b.sort then return a.sort > b.sort end return a.name < b.name end)
    attCard:SetTitle(held > 0 and HSQ.Util.Plural(held, L["Attendance (last raid)"], L["Attendance (last %d raids)"]) or L["Attendance"])
    setData(attList, rows)

    local prog = {}
    for _, p in pairs(Raids:Progress(team)) do prog[#prog + 1] = p end
    table.sort(prog, function(a, b) return (a.first or 0) < (b.first or 0) end)
    local bossRows = {}
    for _, p in ipairs(prog) do
      local name = p.name or L["A boss"]
      local first = string.format(L["First kill %s"], date("%d %b %Y", p.first))
      bossRows[#bossRows + 1] = {
        icon = iconPath("trophy", "INV_Misc_Token_ArgentCrusade"), title = name, line = first,
        right = string.format(L["Kills: %d"], p.kills),
        tooltip = { title = name, body = first .. "\n" .. string.format(L["Last kill %s"], date("%d %b %Y", p.last)) },
      }
    end
    setData(bossList, bossRows)

    tiles[1]:Set(#Raids:ForTeam(team))
    tiles[2]:Set(#rows > 0 and string.format("%d%%", math.floor(sum / #rows * 100 + 0.5)) or "-")
    tiles[3]:Set(#prog)
  end
end

---------------------------------------------------------------------------
local TABS = { { key = "events", label = "Events" }, { key = "raid", label = "Raid night" }, { key = "teams", label = "Raid teams" },
  { key = "attendance", label = "Attendance" }, { key = "readiness", label = "Readiness" }, { key = "prepared", label = "Be Prepared" } }
-- Readiness and Be Prepared live in UI/ReadinessTab.lua and UI/BePrepared.lua, which
-- load after this file: they are looked up when the page is built.
local function readinessTab(f)
  local page = HSQ.ReadinessTab
  if page and page.Build then page:Build(f) end
end
local function preparedTab(f)
  local page = HSQ.BePrepared
  if page and page.Build then page:Build(f) end
end
local BUILDERS = { events = eventsTab, raid = raidTab, teams = teamsTab, attendance = attendanceTab, readiness = readinessTab,
  prepared = preparedTab }

-- W.TabbedSection keeps body.tabs, body.tab and body.Refresh, and refreshes the
-- visible tab on these two events (each registered once, here).
local function build(body)
  W.TabbedSection(body, TABS, BUILDERS, { "LEDGER_CHANGED", "ROSTER_UPDATED" })
end

MainWindow:RegisterSection({
  id = "warroom", order = 50, icon = "Interface\\Icons\\Ability_Warrior_BattleShout",
  label = "War Room", line = "Events, raid nights, raid teams and attendance",
  build = build, onShow = function(body) body.Refresh() end,
})
