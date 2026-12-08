-- Be Prepared: the reminder card of the ready check, and three sub-tabs of the
-- War Room's Be Prepared tab (the shell is UI/BePrepared.lua):
--   "My record"      my own raid nights, what I missed, my streak, my reminders
--                    and who else may see how prepared I was (everyone),
--   "Most prepared"  the streak board (everyone),
--   "Summary"        covered, short and unknown for the raid as it stands and
--                    for the last nights, and who was short three raids in a
--                    row (officers and Consumable Managers).
-- Everything shown comes from Raid/Prepared.lua, which also decides who may
-- see what: these screens only ask it.
local _, HSQ = ...
local Page = HSQ:NewModule("BePreparedRecords")
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

local GAP, TILE_H = 10, 52
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"
local READY, NOT_READY, WAITING = "Interface\\RaidFrame\\ReadyCheck-Ready", "Interface\\RaidFrame\\ReadyCheck-NotReady",
  "Interface\\RaidFrame\\ReadyCheck-Waiting"
local LIVE = "\1live"
local CARD_W, CARD_LINES = 280, 4

---------------------------------------------------------------------------
-- Small helpers (the same shapes as the other sub-tabs)
---------------------------------------------------------------------------
local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or fallback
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

local function fill(list, parent, bottom, top)
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(top or 0))
  list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, bottom or 12)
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

local function stateIcon(state)
  if state == "ready" then return icon("check", READY) end
  if state == "short" then return icon("warning", NOT_READY) end
  return icon("hourglass", WAITING)
end

local function stateText(state)
  if state == "ready" then return L["Ready"] end
  if state == "short" then return L["Short"] end
  return L["Unknown"]
end

local function nights(n)
  return Util.Plural(n, L["1 night"], L["%d nights"])
end

-- "Molten Core, 28 Nov" (the day alone when the record names no place).
local function nightTitle(n)
  local day = date(L["%d %b"], n.t or 0)
  if type(n.zone) == "string" and n.zone ~= "" then return n.zone .. ", " .. day end
  return day
end

local function classOf(name)
  local m = HSQ.Members and HSQ.Members:Get(name)
  return m and m.class or nil
end

-- A row for a guildmate: class icon, name in the class's colour, hover card.
local function memberRow(name, words, right)
  local class = classOf(name)
  local MC = HSQ.MemberCard
  local row = { member = name, right = right or "",
    setIcon = function(tex)
      if MC and MC.ClassIcon then MC.ClassIcon(tex, class) else tex:SetTexture(ICONS .. "INV_Misc_QuestionMark") end
    end }
  row.title = (MC and MC.ClassColor and class) and (MC.ClassColor(class) .. name .. "|r") or name
  row.line = words or ""
  return row
end

local function missingText(tokens, most)
  local P = HSQ.Prepared
  return P and P.MissingText and P.MissingText(tokens or {}, most) or ""
end

---------------------------------------------------------------------------
-- The reminder card: small, near the ready check window, gone when the ready
-- check ends or its time is up. Clicking it opens My list.
---------------------------------------------------------------------------
local card

local function anchorCard()
  if not card then return end
  card:ClearAllPoints()
  -- under the game's own ready check window when it is up, else where it would be
  for _, name in ipairs({ "ReadyCheckListenerFrame", "ReadyCheckFrame" }) do
    local frame = _G[name]
    if type(frame) == "table" and type(frame.IsShown) == "function" then
      local ok, shown = pcall(frame.IsShown, frame)
      if ok and shown == true then
        card:SetPoint("TOP", frame, "BOTTOM", 0, -8)
        return
      end
    end
  end
  card:SetPoint("TOP", UIParent, "TOP", 0, -230)
end

local function buildCard()
  local f = CreateFrame("Button", nil, UIParent, "BackdropTemplate")
  f:SetSize(CARD_W, 90)
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  W.DialogBackdrop(f, 14)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(30, 30)
  f.icon:SetPoint("TOPLEFT", 14, -14)
  f.icon:SetTexture(icon("crate", ICONS .. "INV_Crate_01"))
  f.title = W.Text(f, L["Be Prepared"], "GameFontNormal")
  f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, 0)
  f.sub = W.Text(f, "", "GameFontDisableSmall")
  f.sub:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
  f.body = W.Text(f, "", "GameFontHighlightSmall")
  f.body:SetPoint("TOPLEFT", f.icon, "BOTTOMLEFT", 0, -8)
  f.body:SetWidth(CARD_W - 28)
  f.body:SetJustifyH("LEFT")
  f.body:SetJustifyV("TOP")
  f.body:SetSpacing(4)
  f.body:SetWordWrap(false)
  f:SetScript("OnClick", function()
    Page:HideCard()
    local inFight = _G.InCombatLockdown and _G.InCombatLockdown()
    if not inFight and HSQ.BePrepared and HSQ.BePrepared.Open then HSQ.BePrepared:Open("mine") end
  end)
  f:SetScript("OnUpdate", function(self)
    if self.ends and GetTime() >= self.ends then Page:HideCard() end
  end)
  W.AttachHelp(f, L["Be Prepared"], L["These Required items or buffs are missing. Click to open your list."])
  f:Hide()
  return f
end

-- Show the card naming what is missing: a list of { text, id } (Prepared:MyMissing).
-- It hides itself after `seconds`.
function Page:ShowCard(missing, seconds, preview)
  if type(missing) ~= "table" or #missing == 0 then return false end
  card = card or buildCard()
  self.card = card
  local Supplies = HSQ.Supplies
  local lines = {}
  for i = 1, math.min(CARD_LINES, #missing) do
    local m = missing[i]
    local tex = Supplies and Supplies.ItemIcon and m.id and Supplies.ItemIcon(m.id) or (ICONS .. "INV_Misc_QuestionMark")
    lines[i] = "|T" .. tostring(tex) .. ":14:14|t " .. tostring(m.text or "")
  end
  if #missing > CARD_LINES then lines[#lines + 1] = string.format(L["and %d more"], #missing - CARD_LINES) end
  card.sub:SetText(preview and L["This is how the reminder looks"] or L["Ready check: still missing"])
  card.body:SetText(table.concat(lines, "\n"))
  card:SetHeight(62 + #lines * 18)
  seconds = tonumber(seconds) or 35
  card.ends = GetTime() + math.max(2, math.min(seconds, 120))
  card.shown, card.missing, card.rows = true, missing, lines
  anchorCard()
  card:SetAlpha(1)
  card:Show()
  -- the game's own window may come up a moment after the event
  C_Timer.After(0.2, function() if card and card.shown then anchorCard() end end)
  return true
end

function Page:HideCard()
  if not (card and card.shown) then return false end
  card.shown, card.ends = false, nil
  card:Hide()
  return true
end

-- Is the card up right now?
function Page:CardShown()
  return card ~= nil and card.shown == true
end

---------------------------------------------------------------------------
-- My record
---------------------------------------------------------------------------
local frames = {} -- the sub-tabs that were built, to refresh the visible one

local function recordTab(f)
  local P = HSQ.Prepared
  local Settings = HSQ.Settings
  local tiles = {
    W.StatTile(f, "laurel", L["Current streak"]),
    W.StatTile(f, "trophy", L["Best streak"]),
    W.StatTile(f, "calendar", L["Raid nights"]),
  }
  HSQ.Help:Anchor("prep.record.tiles", tiles[1], tiles[3])
  local listCard = W.Card(f, L["My raid nights"])
  HSQ.Help:Anchor("prep.record.list", listCard)
  local list = W.RichList(listCard.body, 36)
  list.rightWidth = 64
  list.emptyText = L["No raid night of yours is on record yet. They appear here after a recorded raid."]
  list.emptySketch = "ledger"
  fill(list, listCard.body, 12)

  local sideCard = W.Card(f, L["Reminders and sharing"])
  HSQ.Help:Anchor("prep.record.side", sideCard)
  local sb = sideCard.body
  local now = wrapped(sb)
  now:SetPoint("TOPLEFT", 0, 0)
  now:SetPoint("RIGHT", sb, "RIGHT", 0, 0)
  if now.SetMaxLines then now:SetMaxLines(2) end
  -- the three reminders, each with its own switch (the same ones as in the settings)
  local checks = {}
  for i, key in ipairs({ "prepared.readyCheck", "prepared.pull", "prepared.expiry" }) do
    local def = Settings and Settings.Def and Settings:Def(key)
    if def then
      local cb = W.SettingCheck(sb, def)
      cb:SetPoint("TOPLEFT", sb, "TOPLEFT", -2, -34 - (i - 1) * 24)
      checks[#checks + 1] = cb
    end
  end
  local shareDef = Settings and Settings.Def and Settings:Def("prepared.share")
  local share = W.Dropdown(sb, 170, shareDef and shareDef.choices or { { value = "none", label = "Nobody else" } }, function(v)
    if Settings then Settings:Set("prepared.share", v) end
    f:Refresh()
  end)
  share:SetPoint("TOPLEFT", sb, "TOPLEFT", 0, -34 - #checks * 24 - 50)
  W.Label(sb, L["Who else may see how prepared I was"], share)
  W.AttachHelp(share, L["Who else may see how prepared I was"],
    L["Officers and Consumable Managers always see who missed what on a raid night, and you always see your own. This decides who else may. Everyone sees streaks."])
  local shareNote = wrapped(sb, "GameFontDisableSmall")
  shareNote:SetPoint("TOPLEFT", share, "BOTTOMLEFT", 2, -8)
  shareNote:SetPoint("RIGHT", sb, "RIGHT", 0, 0)
  if shareNote.SetMaxLines then shareNote:SetMaxLines(3) end
  shareNote:SetText(L["Officers and Consumable Managers always see it. Everyone sees your streak."])
  local preview = W.Button(sb, L["Preview the reminder"], 150, function()
    local missing = P and P.MyMissing and P:MyMissing() or {}
    if #missing == 0 then
      -- nothing is missing: show the card with the first lines of my list
      local Supplies = HSQ.Supplies
      for _, r in ipairs(Supplies and Supplies.List and Supplies:List() or {}) do
        if #missing < 2 then
          local words = Supplies.ItemName(r.id)
          missing[#missing + 1] = { text = words, id = r.id }
        end
      end
    end
    if #missing == 0 then
      local words = L["Flask"]
      missing[1] = { text = words }
    end
    Page:ShowCard(missing, 8, true)
  end, "quiet")
  preview:SetPoint("TOPLEFT", sb, "TOPLEFT", 0, -34 - #checks * 24 - 4) -- right under the three switches
  HSQ.Help:Anchor("prep.record.preview", preview)
  W.AttachHelp(preview, L["Preview the reminder"], L["Shows the card a ready check brings up when something Required is missing, for a few seconds."])

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.56)
    local sideW = w - leftW - GAP
    place(listCard, f, 0, top, leftW, rest)
    place(sideCard, f, leftW + GAP, top, sideW, rest)
    fitEmpty(list, leftW - 24)
    share:SetWidth(math.max(120, math.min(200, sideW - 24)))
    for _, cb in ipairs(checks) do
      if cb.label then
        cb.label:SetWidth(math.max(40, sideW - 24 - 30))
        cb.label:SetWordWrap(false)
        W.FitText(cb.label, sideW - 24 - 30, 9)
      end
    end
    if share.label then W.FitText(share.label, sideW - 24, 9) end
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local current, best = 0, 0
    if P and P.Streak then current, best = P:Streak() end
    local mine = P and P.MyNights and P:MyNights(60) or {}
    tiles[1]:Set(nights(current))
    tiles[2]:Set(nights(best))
    tiles[3]:Set(#mine)
    local data = {}
    for _, n in ipairs(mine) do
      local words
      if n.state == "ready" then words = L["Ready at every pull"]
      elseif n.state == "short" then words = string.format(L["Missed: %s"], missingText(n.missing, 3))
      else words = L["Could not be checked"] end
      local byBoss = {}
      for _, b in ipairs(n.bosses) do byBoss[#byBoss + 1] = b.name .. ": " .. stateText(b.state) end
      if n.state == "short" and #n.missing > 0 then byBoss[#byBoss + 1] = string.format(L["Missed: %s"], missingText(n.missing, 8)) end
      local head, body = nightTitle(n), table.concat(byBoss, "\n")
      local row = { icon = stateIcon(n.state), right = Util.Plural(n.pulls or 0, L["1 pull"], L["%d pulls"]),
        tooltip = { title = head, body = body } }
      row.title = head
      row.line = words
      data[#data + 1] = row
    end
    list:SetData(data)
    fitEmpty(list, list:GetWidth())
    for _, cb in ipairs(checks) do if cb.Refresh then cb:Refresh() end end
    share:SetValue(P and P.ShareOf and P:ShareOf() or "none")
    local missing = P and P.MyMissing and P:MyMissing() or {}
    if #missing == 0 then
      now:SetText(L["Right now nothing Required is missing."])
    else
      now:SetText(string.format(L["Missing right now: %s."], missingText(missing, 3)))
    end
  end
  frames[#frames + 1] = f
end

---------------------------------------------------------------------------
-- Most prepared
---------------------------------------------------------------------------
local function boardTab(f)
  local P = HSQ.Prepared
  local tiles = {
    W.StatTile(f, "laurel", L["Longest streak now"]),
    W.StatTile(f, "trophy", L["Best streak ever"]),
    W.StatTile(f, "star", L["Your place"]),
  }
  HSQ.Help:Anchor("prep.board.tiles", tiles[1], tiles[3])
  local listCard = W.Card(f, L["Most prepared"])
  HSQ.Help:Anchor("prep.board.list", listCard)
  local list = W.RichList(listCard.body, 36)
  list.rightWidth = 84
  list.emptyText = L["No streaks yet. They start with the first recorded raid night."]
  list.emptySketch = "noticeboard"
  fill(list, listCard.body, 12)

  local howCard = W.Card(f, L["How streaks work"])
  HSQ.Help:Anchor("prep.board.how", howCard)
  local how = wrapped(howCard.body)
  how:SetPoint("TOPLEFT", 0, 0)
  how:SetPoint("RIGHT", howCard.body, "RIGHT", 0, 0)
  how:SetText(L["A raid night counts when you were ready at every boss pull you were checked at."] .. "\n\n"
    .. L["Only Required items and buffs can end a streak. Recommended and Optional ones never do."] .. "\n\n"
    .. L["A night on which you could not be checked changes nothing."])

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.62)
    place(listCard, f, 0, top, leftW, rest)
    place(howCard, f, leftW + GAP, top, w - leftW - GAP, rest)
    how:SetWidth(math.max(40, w - leftW - GAP - 24))
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local board = P and P.Board and P:Board() or {}
    local me = HSQ.Members and HSQ.Members.me
    local data = {}
    local bestRow, myRank
    for _, s in ipairs(board) do
      if not bestRow or s.best > bestRow.best then bestRow = s end
      if s.name == me then myRank = s.rank end
      local words = string.format(L["Best: %s"], nights(s.best)) .. DOT .. string.format(L["Ready on %d of %d nights"], s.ready, s.nights)
      local row = memberRow(s.name, words, s.current > 0 and nights(s.current) or "-")
      row.title = s.rank .. ". " .. row.title
      row.selected = s.name == me
      data[#data + 1] = row
    end
    list:SetData(data)
    fitEmpty(list, list:GetWidth())
    -- "Longest streak now: Neo Andersons" under the number of nights
    local top = board[1]
    if top and top.current > 0 then
      tiles[1]:Set(nights(top.current), string.format("%s: %s", L["Longest streak now"], top.name))
    else
      tiles[1]:Set(L["None yet"], L["Longest streak now"])
    end
    if bestRow then
      tiles[2]:Set(nights(bestRow.best), string.format("%s: %s", L["Best streak ever"], bestRow.name))
    else
      tiles[2]:Set(L["None yet"], L["Best streak ever"])
    end
    tiles[3]:Set(myRank and string.format(L["#%d of %d"], myRank, #board) or L["None yet"])
    local tileW = tiles[1]:GetWidth()
    if type(tileW) == "number" then
      for i = 1, 2 do W.FitText(tiles[i].label, tileW - 58, 8) end
    end
  end
  frames[#frames + 1] = f
end

---------------------------------------------------------------------------
-- Summary (officers and Consumable Managers)
---------------------------------------------------------------------------
local ORDER = { short = 1, unknown = 2, ready = 3 }

local function summaryTab(f)
  local P = HSQ.Prepared
  local picked -- LIVE, or a raid night's id
  local tiles = {
    W.StatTile(f, "check", L["Covered"]),
    W.StatTile(f, "warning", L["Short"]),
    W.StatTile(f, "hourglass", L["Unknown"]),
  }
  HSQ.Help:Anchor("prep.summary.tiles", tiles[1], tiles[3])
  local listCard = W.Card(f, L["Raiders"])
  HSQ.Help:Anchor("prep.summary.list", listCard)
  local nightDrop = W.Dropdown(listCard, 190, { { value = LIVE, label = "The raid right now" } }, function(v)
    picked = v
    f:Refresh()
  end)
  nightDrop:SetPoint("TOPRIGHT", listCard, "TOPRIGHT", -12, -8)
  HSQ.Help:Anchor("prep.summary.night", nightDrop)
  W.AttachHelp(nightDrop, L["Raid night"], L["The raid as it stands while you record it, or one of the last recorded nights."])
  local list = W.RichList(listCard.body, 36)
  list.rightWidth = 30
  list.emptySketch = "camp"
  fill(list, listCard.body, 12)

  local rowCard = W.Card(f, L["Short three raids in a row"])
  local repeatList = W.RichList(rowCard.body, 32)
  repeatList.rightWidth = 1
  repeatList.emptyText = L["Nobody right now."]
  fill(repeatList, rowCard.body, 12)

  local bossCard = W.Card(f, L["Boss by boss"])
  HSQ.Help:Anchor("prep.summary.boss", bossCard)
  local bossList = W.RichList(bossCard.body, 30)
  bossList.rightWidth = 30
  bossList.emptyText = L["Appears once the night is on record."]
  fill(bossList, bossCard.body, 12)

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.56)
    local sideW = w - leftW - GAP
    local half = math.floor((rest - GAP) / 2)
    place(listCard, f, 0, top, leftW, rest)
    place(rowCard, f, leftW + GAP, top, sideW, half)
    place(bossCard, f, leftW + GAP, top + half + GAP, sideW, rest - half - GAP)
    nightDrop:SetWidth(math.max(120, math.min(190, leftW - 130)))
    fitEmpty(list, leftW - 24)
    fitEmpty(repeatList, sideW - 24)
    fitEmpty(bossList, sideW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  local function mark(state)
    return "|T" .. stateIcon(state) .. ":16:16|t"
  end

  function f:Refresh()
    layout()
    local live = P and P.Live and P:Live() or nil
    local recorded = P and P.Nights and P:Nights(8) or {}
    local options, byId = {}, {}
    if live then options[#options + 1] = { value = LIVE, label = "The raid right now" } end
    for _, n in ipairs(recorded) do
      local words = nightTitle(n)
      options[#options + 1] = { value = n.id, label = words }
      byId[n.id] = n
    end
    local known = false
    for _, o in ipairs(options) do if o.value == picked then known = true end end
    if not known then picked = options[1] and options[1].value or nil end
    if #options == 0 then options[1] = { value = LIVE, label = "No raid night yet" } end
    nightDrop:SetOptions(options)
    nightDrop:SetValue(picked or options[1].value)

    local night = (picked == LIVE and live) or (picked and byId[picked]) or nil
    local data = {}
    if night then
      local names = {}
      for _, name in ipairs(night.names) do names[#names + 1] = name end
      table.sort(names, function(a, b)
        local oa, ob = ORDER[night.state[a]] or 9, ORDER[night.state[b]] or 9
        if oa ~= ob then return oa < ob end
        return a < b
      end)
      for _, name in ipairs(names) do
        local state = night.state[name]
        local parts = {}
        if state == "short" then
          local tokens = night.missing[name] or {}
          if #tokens > 0 then parts[1] = string.format(L["Missed: %s"], missingText(tokens, 3)) else parts[1] = stateText(state) end
          if night.private and night.private[name] and HSQ.Privacy and HSQ.Privacy.Notice then
            parts[#parts + 1] = HSQ.Privacy:Notice(name, "supplies")
          end
        elseif state == "ready" then
          parts[1] = L["Ready"]
        else
          parts[1] = L["Unknown: could not be read"]
        end
        if night.source then
          parts[#parts + 1] = night.source[name] == "addon" and L["Told by their addon"] or L["Read from their buffs"]
        end
        data[#data + 1] = memberRow(name, table.concat(parts, DOT), mark(state))
      end
    end
    if night and night.live then
      list.emptyText = L["No reading yet. One is taken at the ready check and at the pull."]
    else
      list.emptyText = L["No raid night is on record yet. The summary fills in after the first recorded raid."]
    end
    list:SetData(data)
    fitEmpty(list, list:GetWidth())
    tiles[1]:Set(night and night.ready or 0)
    tiles[2]:Set(night and night.short or 0)
    tiles[3]:Set(night and night.unknown or 0)

    local again = {}
    for _, s in ipairs(P and P.ShortInARow and P:ShortInARow(3) or {}) do
      local words = string.format(L["Short on %d raid nights running"], s.nights)
      if #s.missing > 0 then words = words .. DOT .. missingText(s.missing, 2) end
      again[#again + 1] = memberRow(s.name, words, "")
    end
    repeatList:SetData(again)
    fitEmpty(repeatList, repeatList:GetWidth())

    local bosses = {}
    for _, b in ipairs(night and night.bosses or {}) do
      local words = string.format(L["%d ready, %d short, %d unknown"], b.ready or 0, b.short or 0, b.unknown or 0)
      local row = { icon = icon("skull", ICONS .. "INV_Misc_Bone_HumanSkull_01"), right = string.format("x%d", b.pulls or 1),
        tooltip = { title = b.name, body = Util.Plural(b.pulls or 1, L["1 pull"], L["%d pulls"]) } }
      row.title = b.name
      row.line = words
      bosses[#bosses + 1] = row
    end
    bossList:SetData(bosses)
    fitEmpty(bossList, bossList:GetWidth())
  end
  frames[#frames + 1] = f
end

---------------------------------------------------------------------------
-- The sub-tabs join the shell; the visible one follows the readings and records
---------------------------------------------------------------------------
local Shell = HSQ.BePrepared
if Shell and Shell.RegisterTab then
  Shell:RegisterTab({ key = "record", label = "My record", order = 50, build = recordTab })
  Shell:RegisterTab({ key = "board", label = "Most prepared", order = 60, build = boardTab })
  Shell:RegisterTab({ key = "summary", label = "Summary", order = 70, build = summaryTab, audience = true,
    visible = function() return HSQ.Prepared ~= nil and HSQ.Prepared.SeesAll ~= nil and HSQ.Prepared:SeesAll() end })
end

function Page:OnEnable()
  local refresh = Util.Throttle(function()
    for _, f in ipairs(frames) do
      if f.IsVisible and f:IsVisible() and type(f.Refresh) == "function" then HSQ.SafeCall(f.Refresh, f) end
    end
  end, 0.5)
  HSQ:On("PREPARED_CHANGED", refresh)
  HSQ:On("SETTING_CHANGED", function(key)
    if key == "*" or (type(key) == "string" and key:sub(1, 9) == "prepared.") then refresh() end
  end)
end
