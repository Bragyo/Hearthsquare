-- Loot Office: my loot, how it works, the loot master's desk (reserves + sessions),
-- the Loot Charter, Warmarks standings, and loot history.
local _, HSQ = ...
local MainWindow, W, L, Util = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Util
local Teams, Warmarks, Reserves, Session, Charter, Items = HSQ.Teams, HSQ.Warmarks, HSQ.Reserves, HSQ.Session, HSQ.Charter, HSQ.Items

local SPACE = 10                -- between tiles, cards and rows of controls
local CHROME = 46               -- a titled card's heading and bottom edge, around its body
local DOT = "  \194\183  "
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local function teamOptions()
  local out = {}
  for _, t in ipairs(Teams:All()) do out[#out + 1] = { value = t.id, label = t.name } end
  return out
end

local function report(ok, why, success)
  if ok then if success then HSQ:Print(success) end else HSQ:Print(L["Couldn't do that: "] .. tostring(why)) end
end

local function iconPath(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or ("Interface\\Icons\\" .. fallback)
end

-- Put a widget's top left corner at x, y (counted down) inside its parent.
local function putAt(widget, parent, x, y)
  widget:ClearAllPoints()
  widget:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
end

local function clamp(v, low, high) return math.max(low, math.min(high, v)) end

-- How tall a wrapped text is (it needs a set width first).
local function textHeight(fs, least)
  local h = fs:GetStringHeight()
  if type(h) ~= "number" then return least end
  return math.max(least, math.ceil(h))
end

-- A label that belongs to its control, so it hides when the control does.
local function labelled(control, text)
  W.Label(control, text, control)
  return control
end

local RAID_ICON, BOSS_ICON = "Interface\\Icons\\INV_Misc_Head_Dragon_01", "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01"

-- A smaller heading inside a card.
local function subHead(parent, text) return W.Text(parent, text, "GameFontNormal") end

-- The picture, name and quality color of an item, as the start of a rich row.
-- Kept once the game has loaded the item, so long lists stay cheap to refresh.
local faces = {}
local function itemRow(item)
  if item == "" then item = nil end
  local face = item and faces[item]
  if not face then
    local d = Items.Describe(item or "")
    local link = (type(d.link) == "string" and d.link:find("item:%d")) and d.link or nil
    local c = d.quality and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[d.quality]
    face = {
      icon = d.icon or QUESTION,
      title = d.name or (d.id and Items.Label(d.id)) or "?", -- the real name, else Loading... or Unknown item
      color = c and { c.r, c.g, c.b } or nil,
      link = link or (d.id and ("item:" .. d.id)) or nil,
    }
    if item and d.name and not d.provisional then faces[item] = face end
  end
  return { icon = face.icon, title = face.title, color = face.color, link = face.link }
end

local function byTitle(a, b) return a.title < b.title end

-- Open a practice loot round (Loot/Practice.lua): "raider" is the pop-up,
-- "runner" the session window. Nothing in it is sent or recorded.
local function practice(side)
  local P = HSQ.Practice
  if not P then return end
  local ok, why = P:Start(side)
  if not ok and why then HSQ:Print(why) end
end

-- A Practice button is greyed out, with the reason, while a round cannot start.
local function practiceState(button, side)
  local P = HSQ.Practice
  if not P then return end
  local ok, why = P:CanStart(side)
  button:SetEnabledWhy(ok, why)
end

-- The kit centers a list's "nothing here" line, which suits tall lists. Short
-- lists keep it near their top instead.
local function seatEmpty(list, point, y)
  if not list.empty then list.empty = W.Text(list, "", "GameFontDisable", "CENTER") end
  list.empty:ClearAllPoints()
  list.empty:SetPoint(point, list, point, 0, -y)
end

-- A short rich list for a card: its empty line sits in the first row.
local function shortList(parent, rowHeight, rightWidth, emptyText)
  local list = W.RichList(parent, rowHeight)
  list.rightWidth, list.emptyText = rightWidth, emptyText
  seatEmpty(list, "TOP", math.floor((rowHeight - 12) / 2))
  return list
end

-- A small button at the right end of every rich row whose data has an `action`
-- (the kit's rows have no buttons of their own). Leave room with list.rightWidth.
local function rowButtons(list, rowHeight, text, width)
  local buttons, made = {}, 0
  local draw = list.Refresh
  function list:Refresh()
    draw(self)
    local h = self:GetHeight()
    local n = type(h) == "number" and math.max(1, math.floor(h / rowHeight)) or 0
    for i = 1, math.max(n, made) do
      local d = i <= n and self.data[self.offset + i] or nil
      local b = buttons[i]
      if d and d.action then
        if not b then
          b = W.Button(self, text, width, function(btn) if btn.data then btn.data.action(btn.data) end end, "quiet")
          b:SetPoint("TOPRIGHT", self, "TOPRIGHT", -6, -((i - 1) * rowHeight + math.floor((rowHeight - 24) / 2)))
          local level = self:GetFrameLevel()
          if type(level) == "number" then b:SetFrameLevel(level + 5) end
          buttons[i], made = b, math.max(made, i)
        end
        b.data = d
        b:Show()
      elseif b then
        b:Hide()
      end
    end
  end
end

-- Stack a card at `top` on a page; returns where the next one starts.
local function stackCard(card, page, top, width, bodyHeight, shown)
  card:SetShown(shown)
  if not shown then return top end
  putAt(card, page, 0, top)
  card:SetSize(width, bodyHeight + CHROME)
  return top + bodyHeight + CHROME + SPACE
end

---------------------------------------------------------------------------
-- My loot: my numbers, my reserves, what I've won
---------------------------------------------------------------------------
local function myTab(f)
  local ROW = 36
  local state = { open = false, canChange = false, rows = 0 }
  local tiles = {
    W.StatTile(f, iconPath("trophy", "INV_Misc_Token_ArgentCrusade"), L["Your Warmarks"]),
    W.StatTile(f, iconPath("pin", "INV_Misc_Note_01"), L["Reserves used"]),
    W.StatTile(f, iconPath("chest", "INV_Box_02"), L["Items won"]),
    W.StatTile(f, iconPath("people", "INV_Misc_GroupNeedMore"), L["Your place in line"]),
  }
  HSQ.Help:Anchor("loot.mine.tiles", tiles[1], tiles[4])
  -- every team's Warmarks, when you point at the first tile
  local teamLines = {}
  tiles[1]:EnableMouse(true)
  tiles[1]:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(L["Your Warmarks"], 1, 0.82, 0)
    for _, line in ipairs(teamLines) do GameTooltip:AddLine(line, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  tiles[1]:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- reserves
  local res = W.Card(f, L["Your reserves"])
  HSQ.Help:Anchor("loot.mine.reserves", res)
  HSQ.Help:Anchor("loot.mine.own", tiles[1], res) -- my numbers and my reserves, as one lit area
  local atlasBtn = W.Button(res, L["Loot Atlas"], 110, function() HSQ.LootBrowser:Toggle() end, "stone")
  HSQ.Help:Anchor("loot.mine.atlas", atlasBtn)
  atlasBtn:SetPoint("TOPRIGHT", res, "TOPRIGHT", -12, -7)
  W.AttachHelp(atlasBtn, L["Loot Atlas"], L["Browse every dungeon and raid, see what each boss drops, and add items to your Wishlist."])
  local resInfo = W.Text(res.body, "", "GameFontHighlightSmall")
  resInfo:SetPoint("TOPLEFT", 0, 0)
  resInfo:SetWordWrap(true)
  local resList = shortList(res.body, ROW, 92, L["No reserves yet."])
  rowButtons(resList, ROW, L["Cancel"], 84)
  local box = labelled(W.LinkBox(res.body, 170), L["Item"])
  W.AttachHelp(box, L["Reserve an item"], L["Click here, then shift-click the item (from chat, the dungeon journal or a tooltip link) and press Reserve."])
  local resBtn = W.Button(res.body, L["Reserve"], 90, function()
    local link = Items.LinksIn(box:GetText())[1]
    if not link then HSQ:Print(L["Shift-click an item into the box first."]) return end
    Reserves:RequestReserve(link)
    box:SetText("")
  end, "crimson")
  resBtn:SetPoint("LEFT", box, "RIGHT", 6, 0)
  local pickBtn = W.Button(res.body, L["Choose from the Loot Atlas"], 200, function()
    HSQ.LootBrowser:Open({ title = L["Choose an item to reserve"], pickLabel = L["Reserve"], onPick = function(_, link)
      if not link:find("|H") then HSQ:Print(L["That item is still loading. Try again in a moment."]) return end
      Reserves:RequestReserve(link)
    end })
  end, "stone")
  pickBtn:SetPoint("LEFT", resBtn, "RIGHT", 6, 0)
  local cancelBtn = W.Button(res.body, L["Cancel one"], 100, function()
    Reserves:RequestReserve(Items.LinksIn(box:GetText())[1] or "", true)
  end, "quiet")
  cancelBtn:SetPoint("LEFT", pickBtn, "RIGHT", 6, 0)
  W.AttachHelp(cancelBtn, L["Cancel one"], L["Cancels the item in the box, or your latest reserve when the box is empty."])

  -- loot won
  local won = W.Card(f, L["Loot you've won"])
  HSQ.Help:Anchor("loot.mine.won", won)
  -- a link line to the second tab, which says how loot is decided here
  local howLink = W.Button(won, L["How loot works in this guild"], 200, function()
    local body = f.GetParent and f:GetParent()
    if type(body) == "table" and body.tabs and body.tabs.Select then body.tabs:Select("how") end
  end, "quiet")
  howLink:SetPoint("TOPRIGHT", won, "TOPRIGHT", -12, -7)
  f.howLink = howLink
  local wonList = W.RichList(won.body, ROW)
  wonList:SetAllPoints()
  wonList.rightWidth = 70
  wonList.emptyText = L["Nothing won yet. Good luck."]

  local function layout()
    local w, h = f:GetWidth(), f:GetHeight()
    if type(w) ~= "number" or type(h) ~= "number" or w < 10 then return end
    local top = W.LayoutTiles(f, tiles, SPACE, 0) + SPACE + 4 -- as on "How it works"
    local bw = w - 24
    resInfo:SetWidth(bw)
    local y = textHeight(resInfo, 14)
    resList:SetShown(state.open)
    if state.open then
      -- as many reserve rows as fit while the loot card below keeps two of its own
      local room = math.floor((h - top - (CHROME + y + 50) - SPACE - (CHROME + 2 * ROW + 12)) / ROW)
      local rows = clamp(state.rows, 1, math.max(2, room))
      putAt(resList, res.body, 0, y + 6)
      resList:SetSize(bw, rows * ROW)
      y = y + 6 + rows * ROW
      if state.canChange then
        putAt(box, res.body, 0, y + 20)
        y = y + 20 + 24
      elseif state.rows > rows then
        y = y + 12
      end
    end
    for _, c in ipairs({ box, resBtn, pickBtn, cancelBtn }) do c:SetShown(state.canChange) end
    top = stackCard(res, f, top, w, y, true)
    putAt(won, f, 0, top)
    won:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    -- the empty sketch needs room; a short card only says so in words
    local roomy = (h - top - CHROME) >= 170
    wonList.emptySketch = roomy and "loot" or nil
    if not roomy and wonList.sketch then wonList.sketch:Hide() end
    seatEmpty(wonList, roomy and "CENTER" or "TOP", roomy and 40 or 12)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    local me, team = HSQ.Members.me, Teams:Default()
    local guild = HSQ.DB:GuildKey() ~= nil

    -- the reserve sheet someone in my group is running
    local r = Reserves.remote
    local mine = (r and r.open and Reserves.myRemote) or {}
    local per = r and r.per or 2
    state.open = (r and r.open) and true or false
    state.canChange = state.open and not r.locked
    state.rows = #mine
    if state.open then
      resInfo:SetText(string.format(L["%s is taking reserves (%d per player)%s. Yours: %s"], r.owner, per,
        r.locked and (" - " .. L["locked"]) or "", #mine > 0 and string.format(L["%d of %d"], #mine, per) or L["none yet"]))
    else
      resInfo:SetText(L["No reserve sheet is open in your group right now. When the loot master opens one, reserve here or whisper them !sr [item]."])
    end
    layout()
    local rows = {}
    for _, x in ipairs(mine) do
      local row = itemRow(x.link or x.id)
      row.line = HSQ.Atlas and HSQ.Atlas:DropText(x.link or x.id) or ""
      if state.canChange then
        row.action = function() Reserves:RequestReserve(x.link or ("item:" .. x.id), true) end
      end
      rows[#rows + 1] = row
    end
    resList:SetData(rows)

    -- Warmarks: the tile shows my main team, its tooltip every team
    teamLines = {}
    if guild then
      for _, t in ipairs(Teams:All()) do
        local st = Warmarks:Standings(t.id)[HSQ.Alts and HSQ.Alts:MainOf(me) or me] -- kept per main
        if Warmarks:Config(t.id).preset == "ratio" then
          teamLines[#teamLines + 1] = string.format(L["%s: earned %d, spent %d, priority %.2f"], t.name, st and st.ep or 0, st and st.gp or 0, st and st.pr or 0)
        else
          teamLines[#teamLines + 1] = string.format(L["%s: %s Warmarks"], t.name, tostring(st and st.bal or 0))
        end
      end
    else
      teamLines[1] = L["Warmarks belong to guilds. Join a guild to earn them."]
    end

    -- what I've won
    rows = {}
    for _, x in ipairs(Session:History()) do
      if x.to == me then
        local row = itemRow(x.link)
        row.line = date("%d %b", x.t) .. ((x.why or "") ~= "" and (DOT .. x.why) or "")
        row.right = (x.price or 0) > 0 and tostring(x.price) or ""
        rows[#rows + 1] = row
      end
    end
    wonList:SetData(rows)

    local place, ranked = Warmarks:Place(team, me)
    tiles[1]:Set(guild and Warmarks:Balance(team, me) or 0)
    tiles[2]:Set(state.open and string.format(L["%d of %d"], #mine, per) or "-")
    tiles[3]:Set(#rows)
    tiles[4]:Set(place and string.format(L["%d of %d"], place, ranked) or "-")
  end
end

---------------------------------------------------------------------------
-- The loot master's desk: reserve sheet, hard reserves, loot session and
-- priority lists, as cards on a page that scrolls
---------------------------------------------------------------------------
local function masterTab(f)
  local ROW, MAX_ROWS = 36, 5
  local team = Teams:Default()
  local state = { can = true, sheet = false, warn = false, res = 0, hard = 0, hand = 0, prio = 0 }

  local teamBtn = W.Cycle(f, 170, teamOptions(), function(v) team = v; f:Refresh() end)
  teamBtn:SetPoint("TOPLEFT", 0, -16)
  W.Label(f, L["Team"], teamBtn)
  HSQ.Help:Anchor("loot.master.team", teamBtn)
  local note = W.Text(f, "", "GameFontHighlightSmall")
  note:SetPoint("LEFT", teamBtn, "RIGHT", 10, 0)
  note:SetWordWrap(false)
  local tiles = {
    W.StatTile(f, iconPath("pin", "INV_Misc_Note_01"), L["Reserves"]),
    W.StatTile(f, iconPath("padlock", "INV_Misc_Key_03"), L["Hard reserves"]),
    W.StatTile(f, iconPath("hourglass", "INV_Misc_PocketWatch_01"), L["Items waiting"]),
    W.StatTile(f, iconPath("handshake", "INV_Misc_Bag_08"), L["To hand out"]),
  }

  HSQ.Help:Anchor("loot.master.tiles", tiles[1], tiles[4])
  -- reserve sheet
  local resCard = W.Card(f, L["Reserve sheet"])
  HSQ.Help:Anchor("loot.master.sheet", resCard)
  local rb = resCard.body
  local resInfo = W.Text(rb, "", "GameFontHighlightSmall")
  resInfo:SetPoint("TOPLEFT", 0, 0)
  resInfo:SetPoint("TOPRIGHT", 0, 0)
  resInfo:SetWordWrap(false)
  local openBtn = W.Button(rb, L["Open reserves"], 150, function()
    if Reserves:Sheet() then
      W.Confirm("HSQ_REOPEN_SHEET", L["Open a new reserve sheet? The reserves on this one will be cleared."], function() Reserves:Open(team); f:Refresh() end)
    else
      Reserves:Open(team); f:Refresh()
    end
  end, "crimson")
  local lockBtn = W.Button(rb, L["Lock"], 80, function()
    local _, why = Reserves:Lock()
    if why then HSQ:Print(why) end
  end, "stone")
  lockBtn:SetPoint("LEFT", openBtn, "RIGHT", 6, 0)
  W.AttachHelp(lockBtn, L["Lock"], L["Freezes the reserves before the pull. Guild raids also keep a permanent copy, for the reserve bonus next week."])
  local announceBtn = W.Button(rb, L["Announce"], 100, function() Reserves:Announce() end, "stone")
  announceBtn:SetPoint("LEFT", lockBtn, "RIGHT", 6, 0)
  W.AttachHelp(announceBtn, L["Announce"], L["Posts a short how-to-reserve message to group chat."])
  local closeBtn = W.Button(rb, L["Close sheet"], 110, function()
    W.Confirm("HSQ_CLOSE_SHEET", L["Close the reserve sheet? Its reserves will be cleared."], function() Reserves:Close() end)
  end, "stone")
  closeBtn:SetPoint("LEFT", announceBtn, "RIGHT", 6, 0)
  local resWarn = W.Text(rb, "", "GameFontHighlightSmall")
  resWarn:SetWordWrap(true)
  local resList = shortList(rb, 40, 190, L["No reserves yet."])

  -- hard reserves
  local hardCard = W.Card(f, L["Hard reserves"])
  local hb = hardCard.body
  local hardBox = labelled(W.LinkBox(hb, 230), L["Item"])
  local hardName = labelled(W.EditBox(hb, 150), L["Player"])
  hardName:SetPoint("LEFT", hardBox, "RIGHT", 6, 0)
  local hardBtn = W.Button(hb, L["Hard reserve"], 130, function()
    local link = Items.LinksIn(hardBox:GetText())[1]
    local name = HSQ.Members:Typed(hardName:GetText())
    if not name then return end
    if link and name ~= "" then Reserves:SetHard(link, name); hardBox:SetText(""); hardName:SetText("") end
  end, "crimson")
  hardBtn:SetPoint("LEFT", hardName, "RIGHT", 6, 0)
  W.AttachHelp(hardBtn, L["Hard reserve"], L["Shift-click an item into the first box and type a player (or \"bank\") in the second. That item goes to them, announced up front."])
  local hardPick = W.Button(hardCard, L["Choose from the Loot Atlas"], 200, function()
    HSQ.LootBrowser:Open({ title = L["Choose an item to hard reserve"], pickLabel = L["Use this item"], onPick = function(_, link)
      if not link:find("|H") then HSQ:Print(L["That item is still loading. Try again in a moment."]) return end
      hardBox:SetText(link)
    end })
  end, "stone")
  hardPick:SetPoint("TOPRIGHT", hardCard, "TOPRIGHT", -12, -7)
  local hardList = shortList(hb, ROW, 140, L["No hard reserves yet."])

  -- loot session
  local sesCard = W.Card(f, L["Loot session"])
  HSQ.Help:Anchor("loot.master.session", sesCard)
  -- the live loot of a raid, in its own black windows (UI/RaidLootSetup.lua)
  local raidBtn = W.Button(sesCard, L["Raid loot"], 130, function()
    if HSQ.RaidLoot:Active() then HSQ.RaidLootWindows:ShowList() else HSQ.RaidLootSetup:Open() end
  end, "stone")
  raidBtn:SetPoint("TOPRIGHT", sesCard, "TOPRIGHT", -12, -7)
  W.AttachHelp(raidBtn, L["Raid loot"], L["Set up and run the loot of a raid: soft reserves, rolls, winners and handing out. You can also try it alone."])
  local sb = sesCard.body
  local sesInfo = W.Text(sb, "", "GameFontHighlightSmall")
  sesInfo:SetPoint("TOPLEFT", 0, 0)
  sesInfo:SetWordWrap(true)
  local startBtn = W.Button(sb, L["Start session"], 130, function()
    if Session:IsOwner() then
      W.Confirm("HSQ_END_SESSION", L["End the loot session?"], function() Session:End() end)
    else
      local function go()
        local ok, why = Session:Start(team)
        report(ok, why)
        if ok then HSQ.LootFrames:ShowSession() end
      end
      local function begin()
        -- a loot master whose guild data is behind is told so first
        if HSQ.DataFlow then HSQ.DataFlow:BeforeLoot(go) else go() end
      end
      -- An old reserve sheet still counts: the loot master is told how old it
      -- is and decides (the user, 2026-12-10). Nothing is closed by itself.
      -- (Somebody who cannot run loot here is told that instead, by Start.)
      local old = (not HSQ.DB:GuildKey() or Session:CanRun(team)) and Reserves:OldText()
      if old then
        W.Confirm("HSQ_OLD_SHEET", string.format(L["The reserve sheet was opened %s. Its reserves still count in this session. Start the session with this sheet?"], old), begin)
      else
        begin()
      end
    end
  end, "crimson")
  HSQ.Help:Anchor("loot.master.start", startBtn)
  local windowBtn = W.Button(sb, L["Open session window"], 170, function() HSQ.LootFrames:ShowSession() end, "stone")
  windowBtn:SetPoint("LEFT", startBtn, "RIGHT", 6, 0)
  local deBox = labelled(W.EditBox(sb, 118), L["Disenchanter"])
  deBox:SetPoint("LEFT", windowBtn, "RIGHT", 14, 0)
  local bankBox = labelled(W.EditBox(sb, 118), L["Guild banker"])
  bankBox:SetPoint("LEFT", deBox, "RIGHT", 6, 0)
  -- the full name, as the award record and the game's master loot need it
  -- ("Neo" becomes "Neo Andersons"; a first name two members share is asked again)
  local function roleFrom(role, box)
    local name = HSQ.Members:Typed(box:GetText())
    if name == nil then return end
    Session:SetRole(role, name ~= "" and name or nil)
    if name ~= "" and name ~= box:GetText() then box:SetText(name) end
  end
  deBox:SetScript("OnEditFocusLost", function(self) roleFrom("disenchanter", self) end)
  bankBox:SetScript("OnEditFocusLost", function(self) roleFrom("banker", self) end)
  -- how long raiders have to answer each item I put up (kept for this character)
  local timeBtn = labelled(W.Cycle(sb, 170, {
    { value = 0, label = "No timer" }, { value = 30, label = "30 seconds" }, { value = 60, label = "60 seconds" },
    { value = 90, label = "90 seconds" }, { value = 120, label = "120 seconds" },
  }, function(v) Session:SetAnswerTime(v) end), L["Time to answer"])
  W.AttachHelp(timeBtn, L["Time to answer"], L["Each item you put up from now on shows raiders a countdown. When it ends the item takes no more answers. Nothing is awarded by itself."])
  HSQ.Help:Anchor("loot.master.timer", timeBtn)
  -- the session window with pretend items and pretend raiders
  local practiceBtn = W.Button(sb, L["Practice"], 110, function() practice("runner") end, "stone")
  practiceBtn:SetPoint("LEFT", timeBtn, "RIGHT", 14, 0)
  W.AttachHelp(practiceBtn, L["Practice"], L["Opens the session window with pretend items and pretend raiders, so you can try every control. Nothing is sent, recorded or given."])
  HSQ.Help:Anchor("loot.master.practice", practiceBtn)
  f.practiceBtn = practiceBtn
  local handHead = subHead(sb, L["To hand out by trade:"])
  local handList = shortList(sb, ROW, 140, "")

  -- priority lists: who gets an item first (style "Priority list")
  local prioCard = W.Card(f, L["Priority lists"])
  local pb = prioCard.body
  local prioItem = labelled(W.LinkBox(pb, 190), L["Item"])
  local prioNames = labelled(W.EditBox(pb, 250), L["Names, in order"])
  prioNames:SetPoint("LEFT", prioItem, "RIGHT", 6, 0)
  W.AttachHelp(prioNames, L["Priority list"], L["Names in order, separated by commas. Used when the Loot Charter gives an item the Priority list style."])
  local prioSave = W.Button(pb, L["Save list"], 100, function()
    local link = Items.LinksIn(prioItem:GetText())[1]
    -- (a name per comma; a first name alone is enough when only one member has it)
    local names, ambiguous = HSQ.Members:ResolveList(prioNames:GetText() or "")
    if HSQ.Members:WarnAmbiguous(ambiguous) then return end
    if not link or #names == 0 then HSQ:Print(L["Shift-click an item and type the names in order."]) return end
    local ok, why = HSQ.Ledger:Add("prio", { team = team, item = Items.IdFromLink(link), names = names })
    report(ok, why, L["Priority list saved."])
    if ok then prioItem:SetText(""); prioNames:SetText("") end
  end, "crimson")
  prioSave:SetPoint("LEFT", prioNames, "RIGHT", 6, 0)
  local prioList = shortList(pb, ROW, 8, L["No priority lists yet."])

  -- A list as tall as its rows, up to a cap (it scrolls beyond that). Returns the height used.
  local function fitList(list, body, y, width, count, rowHeight)
    local rows = clamp(count, 1, MAX_ROWS)
    putAt(list, body, 0, y)
    list:SetSize(width, rows * rowHeight)
    return rows * rowHeight + (count > rows and 12 or 0)
  end

  local lastHeight
  local function layout()
    local w = f:GetWidth()
    if type(w) ~= "number" or w < 10 then return end
    local can, bw = state.can, w - 24
    note:SetWidth(math.max(40, w - 170 - 14))
    local top = 16 + 24 + SPACE
    top = top + W.LayoutTiles(f, tiles, SPACE, top) + SPACE + 4

    -- reserve sheet: status, buttons, a warning when whispers were unreadable, the reserves
    local y = 14
    for _, b in ipairs({ openBtn, lockBtn, announceBtn, closeBtn }) do b:SetShown(can) end
    if can then putAt(openBtn, rb, 0, y + 6); y = y + 6 + 24 end
    resWarn:SetShown(state.warn)
    if state.warn then
      resWarn:SetWidth(bw)
      putAt(resWarn, rb, 0, y + 6)
      y = y + 6 + textHeight(resWarn, 14)
    end
    resList:SetShown(state.sheet)
    if state.sheet then y = y + 8 + fitList(resList, rb, y + 8, bw, state.res, 40) end
    top = stackCard(resCard, f, top, w, y, true)

    -- hard reserves
    y = 0
    for _, c in ipairs({ hardBox, hardName, hardBtn, hardPick }) do c:SetShown(can) end
    if can then putAt(hardBox, hb, 0, 16); y = 16 + 24 + 8 end
    y = y + fitList(hardList, hb, y, bw, state.hard, ROW)
    top = stackCard(hardCard, f, top, w, y, can or state.hard > 0)

    -- loot session: status, controls, what is still to be traded
    sesInfo:SetWidth(bw)
    y = textHeight(sesInfo, 14)
    for _, c in ipairs({ startBtn, windowBtn, deBox, bankBox, timeBtn }) do c:SetShown(can) end
    practiceBtn:SetShown(can and HSQ.Practice ~= nil)
    if can then
      local boxW = clamp(math.floor((bw - 130 - 6 - 170 - 14 - 6) / 2), 80, 150)
      deBox:SetWidth(boxW); bankBox:SetWidth(boxW)
      putAt(startBtn, sb, 0, y + 6 + 16)
      y = y + 6 + 16 + 24
      putAt(timeBtn, sb, 0, y + 6 + 16)
      y = y + 6 + 16 + 24
    end
    handHead:SetShown(state.hand > 0); handList:SetShown(state.hand > 0)
    if state.hand > 0 then
      putAt(handHead, sb, 0, y + 10)
      y = y + 10 + 14 + 4
      y = y + fitList(handList, sb, y, bw, state.hand, ROW)
    end
    top = stackCard(sesCard, f, top, w, y, true)

    -- priority lists
    prioNames:SetWidth(clamp(bw - 190 - 100 - 12, 120, 320))
    putAt(prioItem, pb, 0, 16)
    y = 16 + 24 + 8
    y = y + fitList(prioList, pb, y, bw, state.prio, ROW)
    top = stackCard(prioCard, f, top, w, y, can)

    -- the page is as tall as its cards (it sits in a scroll frame)
    local total = top - SPACE + 6
    if total ~= lastHeight then lastHeight = total; f:SetHeight(total) end
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    teamBtn:SetOptions(teamOptions())
    teamBtn:SetValue(team)
    local can = not HSQ.DB:GuildKey() or Session:CanRun(team)
    state.can = can and true or false
    note:SetText(can and L["You can run loot for this team."] or L["Only officers and this team's raid leaders run loot."])

    -- the reserve sheet: one row per item, with everyone who reserved it
    local s = Reserves:Sheet()
    local resRows, hardRows, reserves = {}, {}, 0
    if s then
      local byItem = {}
      for name, list in pairs(s.list) do
        for _, x in ipairs(type(list) == "table" and list or {}) do if type(x) == "table" and x.id then
          local e = byItem[x.id]
          if not e then e = { id = x.id, names = {} }; byItem[x.id] = e end
          e.link = e.link or x.link
          e.names[#e.names + 1] = name
          reserves = reserves + 1
        end end
      end
      for _, e in pairs(byItem) do
        table.sort(e.names)
        local row = itemRow(e.link or e.id)
        row.line = table.concat(e.names, ", ")
        row.right = HSQ.Atlas and HSQ.Atlas:DropText(e.link or e.id, true) or ""
        resRows[#resRows + 1] = row
      end
      table.sort(resRows, byTitle)
      for id, who in pairs(s.hard or {}) do
        local row = itemRow(id)
        row.line = HSQ.Atlas and HSQ.Atlas:DropText(id, true) or ""
        row.right = who
        hardRows[#hardRows + 1] = row
      end
      table.sort(hardRows, byTitle)
      resInfo:SetText(s.locked and L["Locked."] or string.format(L["Open: %d per player."], s.perPlayer))
      openBtn:SetText(L["New sheet (clears)"])
    else
      resInfo:SetText(L["No reserve sheet open."])
      openBtn:SetText(L["Open reserves"])
    end
    local unreadable = s and s.unreadable or 0
    resWarn:SetText(unreadable > 0
      and string.format(L["Whispers that couldn't be read: %d (the game hides names here). Ask those players to whisper again outside the instance."], unreadable) or "")
    lockBtn:SetEnabledWhy(s ~= nil and not s.locked, s and L["The sheet is already locked."] or L["Open a reserve sheet first."])
    closeBtn:SetEnabledWhy(s ~= nil, L["Open a reserve sheet first."])
    hardBtn:SetEnabledWhy(s ~= nil, L["Open a reserve sheet first."])
    hardList.emptyText = s and L["No hard reserves yet."] or L["No reserve sheet open."]
    state.sheet, state.warn, state.res, state.hard = s ~= nil, unreadable > 0, #resRows, #hardRows

    -- the loot session
    local cur = Session.current
    local handRows, waiting = {}, 0
    startBtn:SetText(Session:IsOwner() and L["End session"] or L["Start session"])
    if cur then
      local done, keys = 0, {}
      for i, item in pairs(cur.items) do
        if item.awarded then done = done + 1 else waiting = waiting + 1 end
        if item.awarded and item.bagged and not item.handed then keys[#keys + 1] = i end
      end
      table.sort(keys, function(a, b)
        if type(a) == "number" and type(b) == "number" then return a < b end
        return tostring(a) < tostring(b)
      end)
      for _, i in ipairs(keys) do
        local item = cur.items[i]
        local row = itemRow(item.link or item.id)
        row.line = item.awarded.why or ""
        row.right = item.awarded.to
        handRows[#handRows + 1] = row
      end
      sesInfo:SetText(string.format(L["Session by %s: %d open, %d awarded."], cur.owner, waiting, done))
    else
      sesInfo:SetText(L["No session running. Start one, then open the boss's loot (items are added automatically) or shift-click items into the session window."])
    end
    state.hand = #handRows
    local roles = HSQ.DB.char.lootRoles or {}
    if not deBox:HasFocus() then deBox:SetText(roles.disenchanter or "") end
    if not bankBox:HasFocus() then bankBox:SetText(roles.banker or "") end
    timeBtn:SetValue(Session:AnswerTime() or 0)
    practiceState(practiceBtn, "runner")

    -- priority lists saved for this team
    local prioRows = {}
    for _, e in pairs(HSQ.Ledger:Latest("prio", function(x) return x.d.team .. ":" .. x.d.item end)) do
      if e.d.team == team then
        local row = itemRow(e.d.item)
        row.line = table.concat(e.d.names, " > ")
        prioRows[#prioRows + 1] = row
      end
    end
    table.sort(prioRows, byTitle)
    state.prio = #prioRows

    tiles[1]:Set(s and reserves or "-")
    tiles[2]:Set(s and #hardRows or "-")
    tiles[3]:Set(cur and waiting or "-")
    tiles[4]:Set(cur and #handRows or "-")

    layout()
    resList:SetData(resRows)
    hardList:SetData(hardRows)
    handList:SetData(handRows)
    prioList:SetData(prioRows)
  end
end

---------------------------------------------------------------------------
-- Loot Charter: the team's rules in order, ready-made or your own
---------------------------------------------------------------------------
local function charterTab(f)
  local ROW = 28
  local STRIP = 104 -- the rule editor under the list while customizing: two lines of controls
  local team = Teams:Default()
  local chosen, draft
  local adding = false -- the rule editor is showing (while customizing)
  local sel            -- the rule picked for changing (its place in the draft), or nil
  -- the rule editor's fields: what "Add rule" and "Change rule" make a rule from
  local work = { kind = "recipe", quality = "any", style = "roll", bonus = 10, to = "banker", fallback = "roll" }

  local teamBtn = W.Cycle(f, 140, teamOptions(), function(v) team = v; draft = nil; sel = nil; f:Refresh() end)
  teamBtn:SetPoint("TOPLEFT", 0, -16)
  W.Label(f, L["Team"], teamBtn)
  HSQ.Help:Anchor("loot.charter.team", teamBtn)
  local bundleOpts = {}
  for _, key in ipairs(Charter.BUNDLE_ORDER) do bundleOpts[#bundleOpts + 1] = { value = "bundle:" .. key, label = Charter.BUNDLES[key].name } end
  local styleOpts = {}
  for _, k in ipairs({ "roll", "plusone", "boosted", "sr", "hard", "wm", "council", "prio", "give", "group" }) do
    styleOpts[#styleOpts + 1] = { value = k, label = Charter.STYLES[k] }
  end
  local bundleBtn = W.Cycle(f, 210, bundleOpts, function(v) chosen = v; draft = nil; sel = nil; f:Refresh(true) end)
  bundleBtn:SetPoint("LEFT", teamBtn, "RIGHT", 6, 0)
  W.Label(f, L["Loot rules"], bundleBtn)
  HSQ.Help:Anchor("loot.charter.bundle", bundleBtn)
  W.AttachHelp(bundleBtn, L["Loot rules"], L["Click to look through the ready-made Loot Charters, then press Use these rules to apply one to the team."])
  local useBtn = W.Button(f, L["Use these rules"], 130, function()
    local t = Teams:Get(team)
    if not t or not chosen then return end
    local copy = Util.DeepCopy(t)
    copy.charter = chosen
    local ok, why = Teams:Save(copy)
    report(ok, why, L["Loot rules updated for the team."])
  end, "crimson")
  useBtn:SetPoint("LEFT", bundleBtn, "RIGHT", 6, 0)
  HSQ.Help:Anchor("loot.charter.use", useBtn)
  local customBtn = W.Button(f, L["Customize"], 100, function()
    draft = Util.DeepCopy(Charter:Get(chosen))
    draft.id = (chosen and chosen:sub(1, 7) ~= "bundle:") and chosen or nil
    draft.name = (draft.name or "") .. ((chosen and chosen:sub(1, 7) == "bundle:") and (" " .. L["(custom)"]) or "")
    sel = nil
    f:Refresh(true)
  end, "stone")
  customBtn:SetPoint("LEFT", useBtn, "RIGHT", 6, 0)
  HSQ.Help:Anchor("loot.charter.custom", customBtn)
  W.AttachHelp(customBtn, L["Customize"], L["Make your own version of these rules: name it, change any rule, put the rules in your order, remove rules and add new ones."])
  -- while customizing, saving takes the place of "Use these rules"
  local saveBtn = W.Button(f, L["Save and use"], 130, function()
    if not draft then return end
    draft.name = Charter.CleanName(draft.name)
    local ok, why = Charter:Save(draft)
    if ok then
      -- saving the rules and switching the team to them are two rights
      local t = Teams:Get(team)
      local used, whyNot = true, nil
      if t then local copy = Util.DeepCopy(t); copy.charter = draft.id; used, whyNot = Teams:Save(copy) end
      chosen, draft, sel = ok.d.id, nil, nil
      if used then HSQ:Print(L["Custom loot rules saved and in use."]) else report(false, whyNot) end
      f:Refresh(true) -- (the guild's records changed while the draft was still open: show the saved rules now)
    else report(ok, why) end
  end, "crimson")
  saveBtn:SetPoint("LEFT", bundleBtn, "RIGHT", 6, 0)
  -- leaving the editor without saving
  local cancelBtn = W.Button(f, L["Cancel"], 100, function()
    draft, sel = nil, nil
    f:Refresh(true)
  end, "stone")
  cancelBtn:SetPoint("LEFT", saveBtn, "RIGHT", 6, 0)
  -- a member who may not change the rules is told so, not left wondering where the buttons are
  local noRight = W.Text(f, L["Only ranks with the right \"Run loot\" can change these rules. The Guild Master gives rights on the Ranks & Rights page."], "GameFontDisableSmall")
  noRight:SetPoint("LEFT", bundleBtn, "RIGHT", 10, 0)
  noRight:SetPoint("RIGHT", f, "RIGHT", -4, 0)
  noRight:SetJustifyH("LEFT")
  noRight:SetWordWrap(true)

  -- the rules
  local card = W.Card(f, L["The rules, in order"])
  HSQ.Help:Anchor("loot.charter.rules", card)
  local postBtn = W.Button(card, L["Post rules to group"], 160, function()
    local channel = Session:Channel()
    if not channel then HSQ:Print(L["Join a group to announce."]) return end
    local c = draft or Charter:Get(chosen or (Teams:Get(team) or {}).charter or "bundle:sr_wm")
    HSQ.Util.SendChat(L["Loot rules: "] .. c.name, channel)
    for i, rule in ipairs(c.rules) do
      if i > 6 then break end
      HSQ.Util.SendChat(i .. ". " .. Charter.Describe(rule), channel)
    end
  end, "stone")
  postBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -7)
  local nameText = subHead(card.body, "")
  nameText:SetPoint("TOPLEFT", 0, 0)
  nameText:SetPoint("TOPRIGHT", 0, 0)
  nameText:SetWordWrap(false)
  -- while customizing: the name of this set of rules, to type over
  local nameBox = W.EditBox(card.body, 280)
  nameBox:SetPoint("TOPLEFT", 0, 2)
  nameBox:SetMaxLetters(40)
  nameBox:SetScript("OnTextChanged", function(self)
    if draft then draft.name = self:GetText() or "" end
  end)
  W.AttachHelp(nameBox, L["Name of these rules"], L["The name your guild sees for this set of rules."])
  local editingNote = W.Text(card.body, L["(editing)"], "GameFontDisableSmall")
  editingNote:SetPoint("LEFT", nameBox, "RIGHT", 8, 0)
  local hint = W.Text(card.body, L["The first rule that matches an item decides how it's handed out."], "GameFontDisableSmall")
  hint:SetPoint("TOPLEFT", 0, -17)
  hint:SetPoint("TOPRIGHT", 0, -17)
  hint:SetWordWrap(false)
  local scroll = W.Scroll(card.body)

  -- the rule editor's controls (made below; the rows fill them when a rule is picked)
  local kindBtn, qualBtn, styleBtn, bonusBox, toBtn, toName, fallbackBtn

  -- Put a rule's own values into the editor.
  local function loadWork(rule)
    local o = type(rule.opts) == "table" and rule.opts or {}
    work.kind, work.quality = Charter.ReadMatch(rule.match)
    work.style = Charter.STYLES[rule.style] and rule.style or "roll"
    work.bonus = type(o.bonus) == "number" and o.bonus or 0
    work.fallback = type(o.fallback) == "string" and o.fallback or "roll"
    local to = type(o.to) == "string" and o.to or "banker"
    if to == "banker" or to == "disenchanter" then
      work.to = to
    else
      work.to = "name"
      toName:SetText(to)
    end
    bonusBox:SetText(tostring(work.bonus))
  end

  -- The rule the editor's fields make, or nil and why not.
  local function workRule()
    local to = work.to
    if work.style == "give" and to == "name" then
      to = Util.TypedName(toName:GetText() or "")
      if not to or to == "" then return nil, L["Type the name of the player the item goes to."] end
    end
    return Charter.MakeRule(work.kind, work.quality, work.style,
      { bonus = tonumber(bonusBox:GetText() or ""), to = to, fallback = work.fallback })
  end

  local ruleRows = {}
  local function ruleRow(i)
    local r = ruleRows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, scroll.child)
    r.index = i
    r:SetHeight(ROW)
    r:SetPoint("TOPLEFT", scroll.child, "TOPLEFT", 0, -(i - 1) * ROW)
    r:SetPoint("TOPRIGHT", scroll.child, "TOPRIGHT", 0, -(i - 1) * ROW)
    W.Stripe(r, i)
    -- the rule picked for changing
    r.mark = r:CreateTexture(nil, "BORDER")
    r.mark:SetAllPoints()
    r.mark:SetColorTexture(HSQ.Skin:Role("highlight"))
    r.mark:Hide()
    r.num = W.Text(r, i .. ".", "GameFontNormal", "RIGHT")
    r.num:SetPoint("LEFT", 0, 0)
    r.num:SetWidth(24)
    r.text = W.Text(r, "", "GameFontHighlightSmall")
    r.text:SetPoint("LEFT", 32, 0)
    r.text:SetWordWrap(false)
    r.del = W.Button(r, L["Remove"], 76, function()
      local i2 = r.index
      if not (draft and draft.rules and draft.rules[i2]) then return end
      table.remove(draft.rules, i2)
      if sel == i2 then sel = nil elseif sel and sel > i2 then sel = sel - 1 end
      f:Refresh(true)
    end, "quiet")
    r.del:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.down = W.Button(r, L["Down"], 54, function()
      local i2 = r.index
      if draft and draft.rules and i2 < #draft.rules then
        draft.rules[i2], draft.rules[i2 + 1] = draft.rules[i2 + 1], draft.rules[i2]
        if sel == i2 then sel = i2 + 1 elseif sel == i2 + 1 then sel = i2 end
        f:Refresh(true)
      end
    end, "quiet")
    r.down:SetPoint("RIGHT", r.del, "LEFT", -4, 0)
    r.up = W.Button(r, L["Up"], 44, function()
      local i2 = r.index
      if draft and draft.rules and i2 > 1 then
        draft.rules[i2], draft.rules[i2 - 1] = draft.rules[i2 - 1], draft.rules[i2]
        if sel == i2 then sel = i2 - 1 elseif sel == i2 - 1 then sel = i2 end
        f:Refresh(true)
      end
    end, "quiet")
    r.up:SetPoint("RIGHT", r.down, "LEFT", -4, 0)
    r.style = W.Cycle(r, 130, styleOpts, function(v)
      local rule = draft and draft.rules and draft.rules[r.index]
      if not rule then return end
      -- (an item to give away needs somebody to go to: the new style gets its usual start)
      Charter.Restyle(rule, v)
      if sel == r.index then loadWork(rule) end
      f:Refresh(true)
    end)
    r.style:SetPoint("RIGHT", r.up, "LEFT", -4, 0)
    -- a rule cut short by its controls can be read in full by pointing at it;
    -- while customizing, a click picks it for changing in the editor below
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self)
      if not self.full then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
      GameTooltip:SetText(self.full, 1, 1, 1, 1, true)
      if draft then GameTooltip:AddLine(L["Click to change this rule below."], 0.7, 0.7, 0.7, true) end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnMouseUp", function(self)
      local rule = draft and draft.rules and draft.rules[self.index]
      if not rule then return end
      if sel == self.index then sel = nil else sel = self.index; loadWork(rule) end
      f:Refresh(true)
    end)
    ruleRows[i] = r
    return r
  end

  -- The rule editor (custom rules only): two lines under the list. The upper
  -- line says when the rule applies and how the item is handed out; the lower
  -- one holds what that style needs to know, and the two buttons.
  local qualOpts, toOpts, fallbackOpts = {}, {}, {}
  for _, q in ipairs(Charter.QUALITIES) do qualOpts[#qualOpts + 1] = { value = q.value, label = q.label } end
  for _, t in ipairs(Charter.GIVE_TO) do toOpts[#toOpts + 1] = { value = t.value, label = t.label } end
  for _, s in ipairs(Charter.FALLBACKS) do fallbackOpts[#fallbackOpts + 1] = { value = s, label = Charter.STYLES[s] } end
  local addLine = W.Divider(card.body)
  addLine:SetPoint("BOTTOMLEFT", card.body, "BOTTOMLEFT", 0, STRIP - 4)
  addLine:SetPoint("BOTTOMRIGHT", card.body, "BOTTOMRIGHT", 0, STRIP - 4)
  kindBtn = labelled(W.Cycle(card.body, 170, Charter.Kinds(), function(v) work.kind = v end), L["When the item is"])
  kindBtn:SetPoint("BOTTOMLEFT", card.body, "BOTTOMLEFT", 0, 50)
  qualBtn = labelled(W.Cycle(card.body, 150, qualOpts, function(v) work.quality = v end), L["And its quality is"])
  qualBtn:SetPoint("LEFT", kindBtn, "RIGHT", 6, 0)
  styleBtn = labelled(W.Cycle(card.body, 150, styleOpts, function(v) work.style = v; f:Refresh(true) end), L["Hand it out by"])
  styleBtn:SetPoint("LEFT", qualBtn, "RIGHT", 6, 0)
  -- what the style needs to know
  bonusBox = labelled(W.EditBox(card.body, 60), L["Bonus roll for each raid the reserve was kept"])
  bonusBox:SetPoint("BOTTOMLEFT", card.body, "BOTTOMLEFT", 0, 0)
  bonusBox:SetNumeric(true)
  bonusBox:SetMaxLetters(4)
  bonusBox:SetText("10")
  W.AttachHelp(bonusBox, L["Reserve bonus"], L["A player who kept the same reserve from raid to raid adds this much to the roll for each raid. 0 means no bonus."])
  toBtn = labelled(W.Cycle(card.body, 150, toOpts, function(v) work.to = v; f:Refresh(true) end), L["It goes to"])
  toBtn:SetPoint("BOTTOMLEFT", card.body, "BOTTOMLEFT", 0, 0)
  W.AttachHelp(toBtn, L["It goes to"], L["The guild bank and the disenchanter are the players named in the loot session. Or name one player who always gets it."])
  toName = labelled(W.EditBox(card.body, 140), L["Player's name"])
  toName:SetPoint("LEFT", toBtn, "RIGHT", 6, 0)
  toName:SetMaxLetters(40)
  fallbackBtn = labelled(W.Cycle(card.body, 150, fallbackOpts, function(v) work.fallback = v end), L["If nobody on the list wants it"])
  fallbackBtn:SetPoint("BOTTOMLEFT", card.body, "BOTTOMLEFT", 0, 0)
  -- the two buttons
  local changeBtn = W.Button(card.body, L["Change rule"], 150, function()
    if not (draft and sel and draft.rules[sel]) then return end
    local rule, why = workRule()
    if not rule then HSQ:Print(why) return end
    draft.rules[sel] = rule
    f:Refresh(true)
  end, "crimson")
  changeBtn:SetPoint("BOTTOMRIGHT", card.body, "BOTTOMRIGHT", 0, 0)
  local addBtn = W.Button(card.body, L["Add rule"], 110, function()
    if not draft then return end
    if #draft.rules >= Charter.MAX_RULES then
      HSQ:Print(string.format(L["A set of rules holds up to %d rules."], Charter.MAX_RULES))
      return
    end
    local rule, why = workRule()
    if not rule then HSQ:Print(why) return end
    -- above the picked rule, or on top: rules are tried from the top down
    local at = sel or 1
    table.insert(draft.rules, at, rule)
    if sel then sel = sel + 1 end
    f:Refresh(true)
  end, "stone")
  addBtn:SetPoint("RIGHT", changeBtn, "LEFT", -6, 0)
  W.AttachHelp(addBtn, L["Add rule"], L["Adds the rule above the one you picked, or on top when none is picked. Rules are tried from the top down, so put the special cases first."])

  local function layout()
    local w = f:GetWidth()
    if type(w) ~= "number" or w < 10 then return end
    -- the wide dropdown gives way first on a narrow page
    bundleBtn:SetWidth(clamp(w - 140 - 130 - 100 - 24, 150, 230))
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(16 + 24 + SPACE))
    card:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    -- while customizing the name is a box to type in, so the line under it sits lower
    hint:ClearAllPoints()
    hint:SetPoint("TOPLEFT", 0, adding and -26 or -17)
    hint:SetPoint("TOPRIGHT", 0, adding and -26 or -17)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", card.body, "TOPLEFT", 0, adding and -46 or -38)
    scroll:SetPoint("BOTTOMRIGHT", card.body, "BOTTOMRIGHT", -24, adding and STRIP or 0)
  end
  f:SetScript("OnSizeChanged", layout)
  -- the editor's parts and state, for whoever needs to look (the tests do)
  f.editor = { rows = ruleRows, work = work, nameBox = nameBox, kind = kindBtn, quality = qualBtn, style = styleBtn,
    bonus = bonusBox, to = toBtn, toName = toName, fallback = fallbackBtn, add = addBtn, change = changeBtn,
    customize = customBtn, save = saveBtn, cancel = cancelBtn }

  function f:Refresh(keepChoice)
    teamBtn:SetOptions(teamOptions())
    teamBtn:SetValue(team)
    local t = Teams:Get(team)
    -- rules being customised are kept: a change elsewhere in the guild must not throw them away
    if not keepChoice and not draft then chosen = t and t.charter or "bundle:sr_wm" end
    local opts = {}
    for _, o in ipairs(bundleOpts) do opts[#opts + 1] = o end
    for id, e in pairs(HSQ.Ledger:Latest("charter", "id")) do opts[#opts + 1] = { value = id, label = e.d.name or id } end
    bundleBtn:SetOptions(opts)
    bundleBtn:SetValue(chosen)
    local c = draft or Charter:Get(chosen)
    local editing = draft ~= nil
    local can = (HSQ.Permissions:Can("loot.run") or HSQ.Permissions:Can("events.manage")) and true or false
    adding = can and editing
    if sel and not (adding and c.rules[sel]) then sel = nil end
    layout()
    nameText:SetShown(not adding)
    nameBox:SetShown(adding)
    editingNote:SetShown(adding)
    if adding then
      -- (not while it is being typed in: the caret would jump)
      if not nameBox:HasFocus() and nameBox:GetText() ~= (draft.name or "") then nameBox:SetText(draft.name or "") end
      hint:SetText(L["Click a rule to change it below. The first rule that matches an item decides."])
    else
      nameText:SetText((c.name or "") .. ((t and t.charter == chosen) and ("  " .. L["(in use)"]) or ""))
      hint:SetText(L["The first rule that matches an item decides how it's handed out."])
    end
    for i, rule in ipairs(c.rules) do
      local r = ruleRow(i)
      r.full = Charter.Describe(rule)
      r.text:SetText(r.full)
      r.text:SetPoint("RIGHT", r, "RIGHT", editing and -326 or -6, 0)
      r.style:SetShown(editing); r.up:SetShown(editing); r.down:SetShown(editing); r.del:SetShown(editing)
      if editing then r.style:SetValue(rule.style) end
      r.mark:SetShown(adding and sel == i)
      r:Show()
    end
    for i = #c.rules + 1, #ruleRows do ruleRows[i]:Hide() end
    scroll.child:SetHeight(math.max(10, #c.rules * ROW))
    useBtn:SetShown(can and not editing)
    customBtn:SetShown(can and not editing)
    saveBtn:SetShown(adding)
    cancelBtn:SetShown(adding)
    noRight:SetShown(not can)

    -- the rule editor
    for _, x in ipairs({ addLine, kindBtn, qualBtn, styleBtn, addBtn, changeBtn }) do x:SetShown(adding) end
    for _, x in ipairs({ kindBtn, qualBtn, styleBtn }) do
      if x.label then x.label:SetShown(adding) end
    end
    kindBtn:SetValue(work.kind)
    qualBtn:SetValue(work.quality)
    styleBtn:SetValue(work.style)
    toBtn:SetValue(work.to)
    fallbackBtn:SetValue(work.fallback)
    local function show(x, on)
      x:SetShown(on)
      if x.label then x.label:SetShown(on) end
    end
    show(bonusBox, adding and work.style == "sr")
    show(toBtn, adding and work.style == "give")
    show(toName, adding and work.style == "give" and work.to == "name")
    show(fallbackBtn, adding and work.style == "prio")
    changeBtn:SetText(sel and string.format(L["Change rule %d"], sel) or L["Change rule"])
    changeBtn:SetEnabledWhy(sel ~= nil, L["Click a rule in the list first."])
    changeBtn:SetAlpha(sel and 1 or 0.55)
    f.editor.can, f.editor.adding, f.editor.sel, f.editor.draft = can, adding, sel, draft
  end
end

---------------------------------------------------------------------------
-- Warmarks: the standings, and the officers' tools beside them
---------------------------------------------------------------------------
local function warmarksTab(f)
  local team = Teams:Default()
  local state = { officer = false, season = false, suggest = false, noWm = false }
  local teamBtn = W.Cycle(f, 170, teamOptions(), function(v) team = v; f:Refresh() end)
  teamBtn:SetPoint("TOPLEFT", 0, -16)
  W.Label(f, L["Team"], teamBtn)
  HSQ.Help:Anchor("loot.warmarks.team", teamBtn)
  -- a one-line note beside the team picker when the team's charter has no Warmarks rule
  local noWm = W.Text(f, L["This team's charter does not use Warmarks."], "GameFontDisableSmall")
  noWm:SetPoint("LEFT", teamBtn, "RIGHT", 12, 0)
  noWm:SetWordWrap(false)
  noWm:Hide()
  f.noWarmarks = noWm

  -- standings (the team's system is named at the card's top right)
  local standings = W.Card(f, L["Standings"])
  HSQ.Help:Anchor("loot.warmarks.table", standings)
  local presetText = W.Text(standings, "", "GameFontHighlightSmall", "RIGHT")
  presetText:SetPoint("TOPRIGHT", standings, "TOPRIGHT", -14, -15)
  presetText:SetWordWrap(false)
  -- a table's columns are fixed, so there are two: a narrow one for beside the
  -- officers' column in a small window, and a roomy one for when there is space
  local WIDE = 4 + 180 + 4 * 80 + 4 * 6
  local function standingsList(nameW, numW, balW)
    local t = W.List(standings.body, {
      { key = "name", label = "Player", width = nameW }, { key = "bal", label = "Warmarks", width = balW, align = "RIGHT" },
      { key = "ep", label = "Earned", width = numW, align = "RIGHT" }, { key = "gp", label = "Spent", width = numW, align = "RIGHT" },
      { key = "pr", label = "Priority", width = numW, align = "RIGHT" },
    })
    t:SetAllPoints()
    t.emptyText = L["No Warmarks yet. They're earned by raiding."]
    return t
  end
  local narrow, wide = standingsList(92, 45, 58), standingsList(180, 80, 80)

  -- the officers' column scrolls: it holds more settings than fit a small window
  local tools = W.Card(f, L["Officer tools"])
  HSQ.Help:Anchor("loot.warmarks.tools", tools)
  local editScroll = W.Scroll(tools.body)
  editScroll:SetPoint("TOPLEFT", 0, 0)
  editScroll:SetPoint("BOTTOMRIGHT", -24, 0)
  local edit = editScroll.child
  edit:SetHeight(660)

  local adjHead = subHead(edit, L["Adjust"])
  local nameBox = labelled(W.EditBox(edit, 130), L["Player"])
  W.AttachHelp(nameBox, L["Player"], L["Whose Warmarks to adjust."])
  local amountBox = labelled(W.EditBox(edit, 70), L["Amount"])
  amountBox:SetPoint("LEFT", nameBox, "RIGHT", 8, 0)
  W.AttachHelp(amountBox, L["Amount"], L["Positive to give, negative to take away."])
  local whyBox = labelled(W.EditBox(edit, 208), L["Reason"])
  W.AttachHelp(whyBox, L["Reason"], L["Shown in the history, so everyone can see why."])
  local adjustBtn = W.Button(edit, L["Apply"], 100, function()
    local name, amount = HSQ.Members:Typed(nameBox:GetText()), tonumber(amountBox:GetText() or "")
    if not name then return end
    if name == "" or not amount then HSQ:Print(L["Enter a player and an amount."]) return end
    local ok, why = Warmarks:Adjust(team, name, amount, Util.Trim(whyBox:GetText() or ""))
    report(ok, why, L["Warmarks adjusted."])
    if ok then amountBox:SetText(""); whyBox:SetText("") end
  end, "stone")

  local cfgLine = W.Divider(edit)
  local cfgHead = subHead(edit, L["System"])
  local presetOpts = {}
  for _, p in ipairs(Warmarks.PRESETS) do presetOpts[#presetOpts + 1] = { value = p, label = Warmarks.PRESET_LABEL[p] } end
  local cfg
  local presetBtn = W.Cycle(edit, 208, presetOpts, function(v) cfg.preset = v end)
  local decayBtn = W.Cycle(edit, 208, { { value = 0, label = "No weekly decay" }, { value = 0.05, label = "5% weekly decay" },
    { value = 0.1, label = "10% weekly decay" }, { value = 0.15, label = "15% weekly decay" }, { value = 0.2, label = "20% weekly decay" } },
    function(v) cfg.decay = v end)
  W.AttachHelp(decayBtn, L["Weekly decay"], L["Balances shrink by this much a week, a little each day, so no raid night counts for more than another. A change here counts from today; nobody's past is recalculated."])
  local minBtn = W.Cycle(edit, 208, { { value = 0, label = "No minimum attendance" }, { value = 2, label = "Priority after 2 raids" },
    { value = 3, label = "Priority after 3 raids" }, { value = 5, label = "Priority after 5 raids" } }, function(v) cfg.minRaids = v end)
  W.AttachHelp(minBtn, L["Minimum attendance"], L["Players need this many raids before their Warmarks give loot priority. Stops people from joining just before a big drop."])
  local onceBtn = W.Cycle(edit, 208, { { value = false, label = "Any number of items a night" }, { value = true, label = "One Warmarks item a night" } },
    function(v) cfg.onePerNight = v end)
  W.AttachHelp(onceBtn, L["One Warmarks item a night"], L["A raider who already bought a main-spec item tonight only gets another if nobody else wants it."])
  local osBtn = W.Cycle(edit, 208, { { value = 0, label = "Off spec is free" }, { value = 0.25, label = "Off spec costs 25%" }, { value = 0.5, label = "Off spec costs 50%" } },
    function(v) cfg.osShare = v end)
  W.AttachHelp(osBtn, L["Off spec"], L["What an off-spec win costs, as a share of the item's price."])
  local plusBtn = W.Cycle(edit, 208, { { value = "raid", label = "+1s count per raid" }, { value = "week", label = "+1s count per week" }, { value = "season", label = "+1s count per season" } },
    function(v) cfg.plusPeriod = v end)
  W.AttachHelp(plusBtn, L["+1 rolls"], L["For the Roll with +1s style: how long a win keeps you behind raiders with fewer wins. Counted from the guild's loot history."])
  local autoBtn = W.Cycle(edit, 208, { { value = false, label = "An officer confirms prices" }, { value = true, label = "Prices adjust by themselves" } },
    function(v) cfg.autoBalance = v end)
  W.AttachHelp(autoBtn, L["Price level"], L["Hearthsquare works out a balanced price level from your last raids. Either an officer confirms it with one click, or it is applied when a raid is paid."])
  local settings = { presetBtn, decayBtn, minBtn, onceBtn, osBtn, plusBtn, autoBtn }
  local saveCfg = W.Button(edit, L["Save settings"], 208, function()
    local ok, why = Warmarks:SaveConfig(team, cfg)
    report(ok, why, L["Warmarks settings saved."])
  end, "crimson")
  local seasonBtn = W.Button(edit, L["Start a new season"], 208, function()
    W.Confirm("HSQ_NEW_SEASON", L["Start a new season? The +1 counts start again from zero."], function()
      local fresh = Warmarks:Config(team)
      fresh.seasonStart = Util.Now()
      report(Warmarks:SaveConfig(team, fresh))
    end)
  end, "quiet")

  -- balanced prices
  local priceLine = W.Divider(edit)
  local priceHead = subHead(edit, L["Price level"])
  local priceText = W.Text(edit, "", "GameFontHighlightSmall")
  priceText:SetWordWrap(true)
  local useBtn = W.Button(edit, L["Use the suggested level"], 208, function()
    local ok, why = Warmarks:Rebalance(team)
    report(ok, why, L["New price level in use. Items already awarded keep the price they were given at."])
  end, "stone")
  W.AttachHelp(useBtn, L["Price level"], L["Prices are balanced when, over a raid night, what the raid earns is about what its loot costs. Then winning an item moves you down the line and waiting moves you back up."])

  local function layout()
    noWm:SetShown(state.noWm)
    local w = f:GetWidth()
    if type(w) ~= "number" or w < 10 then return end
    local top = 16 + 24 + SPACE
    noWm:SetWidth(math.max(40, w - 170 - 12))
    -- the table keeps its width; the officers' column takes what a wide window adds, up to a point
    local toolsW = state.officer and clamp(math.floor(w * 0.43), 260, 320) or 0
    standings:ClearAllPoints()
    standings:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -top)
    standings:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    local tableW = w - (state.officer and (toolsW + SPACE) or 0)
    standings:SetWidth(tableW)
    -- the system's name stops short of the card's heading
    local titleW = standings.title:GetStringWidth()
    presetText:SetWidth(math.max(40, tableW - 28 - 10 - (type(titleW) == "number" and titleW or 110)))
    wide:SetShown(tableW - 24 >= WIDE)
    narrow:SetShown(tableW - 24 < WIDE)
    tools:SetShown(state.officer)
    if not state.officer then return end
    tools:ClearAllPoints()
    tools:SetPoint("TOPLEFT", standings, "TOPRIGHT", SPACE, 0)
    tools:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)

    -- the officers' column, top to bottom (card edges 24, scroll bar 24, a little air 4)
    local cw = toolsW - 52
    local y = 0
    putAt(adjHead, edit, 0, y); y = y + 18
    nameBox:SetWidth(cw - 78)
    putAt(nameBox, edit, 0, y + 16); y = y + 16 + 22 + 6
    whyBox:SetWidth(cw)
    putAt(whyBox, edit, 0, y + 16); y = y + 16 + 22 + 8
    putAt(adjustBtn, edit, 0, y); y = y + 24 + 12
    putAt(cfgLine, edit, 0, y); cfgLine:SetWidth(cw); y = y + 9
    putAt(cfgHead, edit, 0, y); y = y + 20
    for _, dd in ipairs(settings) do
      dd:SetWidth(cw)
      putAt(dd, edit, 0, y); y = y + 28
    end
    saveCfg:SetWidth(cw)
    putAt(saveCfg, edit, 0, y + 2); y = y + 2 + 24
    seasonBtn:SetShown(state.season)
    if state.season then
      seasonBtn:SetWidth(cw)
      putAt(seasonBtn, edit, 0, y + 4); y = y + 4 + 24
    end
    y = y + 12
    putAt(priceLine, edit, 0, y); priceLine:SetWidth(cw); y = y + 9
    putAt(priceHead, edit, 0, y); y = y + 20
    priceText:SetWidth(cw)
    putAt(priceText, edit, 0, y); y = y + textHeight(priceText, 14)
    useBtn:SetShown(state.suggest)
    if state.suggest then
      useBtn:SetWidth(cw)
      putAt(useBtn, edit, 0, y + 8); y = y + 8 + 24
    end
    edit:SetHeight(y + 10)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    teamBtn:SetOptions(teamOptions())
    teamBtn:SetValue(team)
    cfg = Warmarks:Config(team)
    presetBtn:SetValue(cfg.preset); decayBtn:SetValue(cfg.decay); minBtn:SetValue(cfg.minRaids)
    onceBtn:SetValue(cfg.onePerNight and true or false); osBtn:SetValue(cfg.osShare or 0)
    plusBtn:SetValue(cfg.plusPeriod or "raid"); autoBtn:SetValue(cfg.autoBalance and true or false)
    local sug = Warmarks:SuggestBase(team)
    local lines = { string.format(L["A chest piece of item level %d costs %d Warmarks."], cfg.ref, cfg.priceBase) }
    local differs = sug.ready and math.abs(sug.change - 1) > 0.1
    if differs then
      lines[#lines + 1] = string.format(L["Your last %d raids earned %d Warmarks and %d items were bought with them. A balanced level is %d."],
        sug.raids, sug.earned, sug.items, sug.base)
    elseif sug.ready then
      lines[#lines + 1] = L["That matches what your last raids earned and spent."]
    else
      lines[#lines + 1] = string.format(L["This is the starting level. Once %d items have been bought with Warmarks over at least 2 paid raids (%d so far), Hearthsquare suggests a level that fits your raid."],
        Warmarks.MIN_ITEMS, sug.items)
    end
    priceText:SetText(table.concat(lines, "\n\n"))
    presetText:SetText(L[Warmarks.PRESET_LABEL[cfg.preset] or cfg.preset])
    state.officer = HSQ.Permissions:Can("points.edit") and true or false
    state.season = cfg.plusPeriod == "season"
    state.suggest = differs and true or false
    state.noWm = not Charter.UsesWarmarks(Charter:ForTeam(team))
    layout()

    local me = HSQ.Members.me
    local mine = HSQ.Alts and HSQ.Alts:MainOf(me) or me
    local rows = {}
    for name, r in pairs(Warmarks:Standings(team)) do
      local m = HSQ.Members:Get(name)
      rows[#rows + 1] = { name = name, wood = m and m.class, bal = r.bal, ep = math.floor(r.ep + 0.5), gp = math.floor(r.gp + 0.5),
        pr = string.format("%.2f", r.pr), sort = cfg.preset == "ratio" and r.pr or r.bal, selected = name == mine }
    end
    table.sort(rows, function(a, b) if a.sort ~= b.sort then return a.sort > b.sort end return a.name < b.name end)
    narrow:SetData(rows)
    wide:SetData(rows)
  end
end

---------------------------------------------------------------------------
-- How it works: the rules in plain words, your place in line, recent awards
---------------------------------------------------------------------------
local PRICE_GROUPS = {
  { L["Two-hand weapon"], "INVTYPE_2HWEAPON" }, { L["One-hand weapon"], "INVTYPE_WEAPON" }, { L["Trinket"], "INVTYPE_TRINKET" },
  { L["Head, chest or legs"], "INVTYPE_CHEST" }, { L["Shoulders, hands, feet or belt"], "INVTYPE_SHOULDER" },
  { L["Neck, ring, cloak or wrists"], "INVTYPE_FINGER" }, { L["Off hand or shield"], "INVTYPE_SHIELD" },
}

local function howTab(f)
  local GAP = 10
  local function icon(name, fallback)
    local p = HSQ.Skin and HSQ.Skin:IconPath(name)
    return p or ("Interface\\Icons\\" .. fallback)
  end
  local tiles = {
    W.StatTile(f, icon("trophy", "INV_Misc_Token_ArgentCrusade"), L["Your Warmarks"]),
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Your place in line"]),
    W.StatTile(f, icon("swords", "Ability_Warrior_BattleShout"), L["Earned per raid"]),
    W.StatTile(f, icon("crowncoin", "INV_Misc_Coin_02"), L["Chest piece price"]),
  }
  HSQ.Help:Anchor("loot.how.tiles", tiles[1], tiles[4])
  local rules = W.Card(f, L["The rules"])
  HSQ.Help:Anchor("loot.how.rules", rules)
  -- a practice round for everyone: the loot pop-up with a pretend item
  local practiceBtn = W.Button(rules, L["Practice"], 110, function() practice("raider") end, "stone")
  practiceBtn:SetPoint("TOPRIGHT", rules, "TOPRIGHT", -12, -7)
  W.AttachHelp(practiceBtn, L["Practice"], L["Opens the loot pop-up with a pretend item, so you can try answering. Nothing is sent, recorded or given."])
  HSQ.Help:Anchor("loot.how.practice", practiceBtn)
  f.practiceBtn = practiceBtn
  local scroll = W.Scroll(rules.body)
  scroll:SetPoint("TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", -24, 0)
  local text = W.Text(scroll.child, "", "GameFontHighlightSmall")
  text:SetPoint("TOPLEFT", 0, 0)
  text:SetPoint("RIGHT", scroll.child, "RIGHT", -6, 0)
  text:SetWordWrap(true)
  text:SetJustifyH("LEFT")
  text:SetSpacing(3)
  local recent = W.Card(f, L["Recent awards"])
  HSQ.Help:Anchor("loot.how.recent", recent)
  local recentList = W.RichList(recent.body, 40)
  recentList:SetAllPoints()
  recentList.emptyText = L["No loot recorded yet."]

  local function layout()
    local w = f:GetWidth()
    if type(w) ~= "number" or w < 10 then return end
    local tw = math.floor((w - GAP * (#tiles - 1)) / #tiles)
    for i, t in ipairs(tiles) do
      t:ClearAllPoints()
      t:SetSize(tw, 52)
      t:SetPoint("TOPLEFT", f, "TOPLEFT", (i - 1) * (tw + GAP), 0)
    end
    local top = 52 + GAP + 4
    rules:ClearAllPoints()
    rules:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -top)
    rules:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    rules:SetWidth(math.floor((w - GAP) * 0.56))
    recent:ClearAllPoints()
    recent:SetPoint("TOPLEFT", rules, "TOPRIGHT", GAP, 0)
    recent:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local team, me = Teams:Default(), HSQ.Members.me
    local guild = HSQ.DB:GuildKey() ~= nil
    local cfg = Warmarks:Config(team)
    local place, ranked = Warmarks:Place(team, me)
    tiles[1]:Set(guild and Warmarks:Balance(team, me) or 0)
    tiles[2]:Set(place and string.format(L["%d of %d"], place, ranked) or "-")
    tiles[3]:Set(math.floor(Warmarks:PerRaid(team, cfg) + 0.5))
    tiles[4]:Set(cfg.priceBase)
    practiceBtn:SetShown(HSQ.Practice ~= nil)
    practiceState(practiceBtn, "raider")

    local gold = HSQ.Theme:PageHex("heading")
    local out = {}
    local function head(s) out[#out + 1] = (#out > 0 and "\n" or "") .. gold .. s .. "|r" end
    local function line(s) out[#out + 1] = s end

    head(L["What you earn"])
    line(string.format(L["On time: +%d. Each boss you're there for: +%d. Staying to the end: +%d."], cfg.onTime or 0, cfg.boss or 0, cfg.stay or 0))
    if cfg.benchSame ~= false then line(L["On standby you earn the same as in the raid."]) end
    if (cfg.decay or 0) > 0 then
      line(string.format(L["Warmarks fade by %d%% a week, a little each day, so recent raids count most."], math.floor(cfg.decay * 100 + 0.5)))
    end

    head(L["What things cost"])
    line(L["Prices are balanced: over a raid night, what the raid earns is about what its loot costs. Winning moves you down the line; waiting moves you back up."])
    line(L["Your Warmarks can go below zero. That only means you've had more loot than raids lately."])
    for _, g in ipairs(PRICE_GROUPS) do
      line(string.format("  %s: %d", g[1], Items.Price({ ilvl = cfg.ref, loc = g[2] }, cfg)))
    end
    line(string.format(L["Those are for item level %d. Higher levels cost more: the price doubles every 26 item levels."], cfg.ref))
    if (cfg.osShare or 0) > 0 then
      line(string.format(L["Off spec costs %d%% of the price."], math.floor(cfg.osShare * 100 + 0.5)))
    else
      line(L["Off spec is a free roll."])
    end

    head(L["Who wins"])
    local charter = guild and Charter:ForTeam(team) or Charter.BUNDLES.sr_roll
    line(L["The first rule that matches an item decides how it's handed out."])
    for i, rule in ipairs(charter.rules) do line(string.format("  %d. %s", i, Charter.Describe(rule))) end
    line(L["A tie goes to the higher roll. If that's equal too, the tied players roll once more."])
    if cfg.preset == "ratio" then
      line(L["Priority is what you've earned divided by what you've spent: the highest priority wins."])
    elseif cfg.preset == "bid" then
      line(string.format(L["Bids are sealed: only the loot master sees them until the item is awarded, then everyone does. The winner pays one more than the runner-up's bid. The lowest bid that counts is %d%% of the item's price."],
        math.floor((cfg.minBidShare or 0) * 100 + 0.5)))
      if cfg.zeroSum then line(L["What the winner pays is shared out among the raid."]) end
    end
    if (cfg.minRaids or 0) > 0 then
      line(string.format(L["Warmarks count for you after %d raids. Until then you win only when no regular raider wants the item."], cfg.minRaids))
    end
    if cfg.onePerNight then line(L["One Warmarks item a night: after buying one, you get another only if nobody else wants it."]) end
    -- only for a team whose Loot Charter gives reserves a bonus, with that rule's own number
    for _, rule in ipairs(charter.rules) do
      local bonus = rule.style == "sr" and type(rule.opts) == "table" and tonumber(rule.opts.bonus) or 0
      if bonus > 0 then
        line(string.format(L["Reserved items: +%d to your roll for each raid in a row you attended with the same reserve."], bonus))
        break
      end
    end

    text:SetText(table.concat(out, "\n"))
    local h = text:GetStringHeight()
    scroll.child:SetHeight(type(h) == "number" and (h + 12) or 600)

    local rows = {}
    for i, x in ipairs(Session:History()) do
      if i > 15 then break end
      local d = Items.Describe(x.link or "")
      rows[#rows + 1] = {
        icon = d.icon or "Interface\\Icons\\INV_Misc_QuestionMark",
        title = x.link and Items.Display(x.link, true) or "?", link = x.link,
        line = (x.to or "") .. "  \194\183  " .. (x.why or ""),
        right = (x.price or 0) > 0 and tostring(x.price) or "",
      }
    end
    recentList:SetData(rows)
  end
end

---------------------------------------------------------------------------
-- History: the loot log (Loot/LootLog.lua): raid nights, their bosses, who got what
---------------------------------------------------------------------------
local function historyTab(f)
  local query, picked, pickedKey, open = "", nil, nil, {}
  local Log = HSQ.LootLog
  local search = W.SearchBox(f, 240, L["Player, item, boss or raid"], function(text) query = text; f:Refresh() end)
  search:SetPoint("TOPLEFT", 0, -1)
  HSQ.Help:Anchor("loot.history.search", search)
  local export = W.Button(f, L["Export"], 90, function() HSQ.Export:Show("loot") end, "stone")
  export:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  local dispute = W.Button(f, L["Dispute this award"], 170, function()
    if not picked then HSQ:Print(L["Click an award first."]) return end
    HSQ.MemberCard.AskText("HSQ_DISPUTE", L["What went wrong? Officers will see it."], "", function(text)
      HSQ.Export:Dispute(string.format("%s -> %s: %s", picked.item, picked.to, text))
      HSQ:Print(L["Sent to the officers."])
    end)
  end, "stone")
  dispute:SetPoint("RIGHT", export, "LEFT", -6, 0)
  local window = W.Button(f, L["Own window"], 110, function() HSQ.RaidLootWindows:ShowLog() end, "stone")
  window:SetPoint("RIGHT", dispute, "LEFT", -6, 0)
  W.AttachHelp(window, L["Loot log"], L["The same list in a small window of its own, for the raid."])
  HSQ.Help:Anchor("loot.history.dispute", dispute)
  HSQ.Help:Anchor("loot.history.export", export)

  local card = W.Card(f, L["Loot history"])
  HSQ.Help:Anchor("loot.history.list", card)
  local countText = W.Text(card, "", "GameFontHighlightSmall", "RIGHT")
  countText:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -15)
  local list = W.RichList(card.body, 40)
  list:SetAllPoints()
  list.rightWidth = 70
  list.emptyText = L["No loot recorded yet."]
  list.emptySketch = "loot"

  -- click an award to pick it (for a dispute); it stays marked
  local function pick(row)
    for _, other in ipairs(list.data) do other.selected = false end
    row.selected, picked, pickedKey = true, row, row.key
    dispute:SetEnabledWhy(true)
    list:Refresh()
  end

  local function layout()
    local w = f:GetWidth()
    if type(w) ~= "number" or w < 10 then return end
    search:SetWidth(clamp(w - 170 - 90 - 110 - 12 - 16, 140, 260))
    card:ClearAllPoints()
    card:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(24 + SPACE))
    card:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    picked = nil
    local rows = {}
    local list_, total = Log:Rows(query, open)
    for _, d in ipairs(list_) do
      local row
      if d.night then
        local g = d.night
        row = { icon = RAID_ICON, title = Log.NightTitle(g),
          line = Util.Plural(g.n, L["1 item"], L["%d items"]) .. (g.owed > 0 and DOT .. string.format(L["%d to hand out"], g.owed) or ""),
          right = d.open and L["Close"] or L["Open"], onClick = function() open[g.key] = not d.open; f:Refresh() end }
      elseif d.boss then
        row = { icon = BOSS_ICON, title = Log.BossTitle(d.boss), line = Util.Plural(#d.boss.items, L["1 item"], L["%d items"]) }
      else
        local x = d.e
        row = itemRow(x.link or x.item)
        row.line = (x.to or "") .. DOT .. date("%H:%M", x.t) .. ((x.why or "") ~= "" and (DOT .. x.why) or "")
        row.right = x.owed and L["To hand out"] or (x.price and x.price > 0) and tostring(x.price) or ""
        row.item, row.to = x.link or "", x.to
        row.key = tostring(x.t) .. ":" .. (x.link or "") .. ":" .. tostring(x.to)
        -- (only a record of the guild can be disputed)
        if x.guild then
          row.onClick = pick
          if row.key == pickedKey then row.selected, picked = true, row end
        end
      end
      rows[#rows + 1] = row
    end
    countText:SetText(HSQ.Util.Plural(total, L["1 item"], L["%d items"]))
    list:SetData(rows)
    -- (greyed until an award is picked, and it says why)
    dispute:SetEnabledWhy(picked ~= nil, L["Click an award first."])
  end
end

---------------------------------------------------------------------------
local TABS = { { key = "mine", label = "My loot" }, { key = "how", label = "How it works", help = "How loot is decided in this guild: the rules, your place in line and recent awards." }, { key = "master", label = "Loot master" },
  { key = "charter", label = "Loot Charter" }, { key = "warmarks", label = "Warmarks" }, { key = "history", label = "History" } }
local BUILDERS = { mine = myTab, how = howTab, master = masterTab, charter = charterTab, warmarks = warmarksTab, history = historyTab }

local function build(body)
  local frames = {}
  local function show(key)
    -- (first: a tab that asks for a redraw as it comes up must find itself here, see W.TabbedSection)
    body.tab = key
    for k, fr in pairs(frames) do fr:SetShown(k == key) end
    if frames[key] and frames[key].Refresh then frames[key]:Refresh() end
  end
  local tabs = W.Tabs(body, TABS, show)
  body.tabs = tabs
  body.frames = frames
  tabs:SetPoint("TOPLEFT", 0, 0)
  tabs:SetPoint("RIGHT", body, "RIGHT", 0, 0)
  local kit = W.Hall()
  if kit then kit:PlaceTabs(tabs, body) end
  for _, t in ipairs(TABS) do
    local fr = CreateFrame("Frame", nil, body)
    if kit then kit:PlaceTab(fr, body)
    else
      fr:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, -10)
      fr:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
    end
    if t.key == "master" then
      -- the loot master's desk is taller than the window, so it scrolls
      -- (the tab sets its own height from its cards)
      local sf = W.Scroll(fr)
      sf:SetPoint("TOPLEFT", 0, 0)
      sf:SetPoint("BOTTOMRIGHT", -26, 0)
      sf.child:SetHeight(600)
      BUILDERS[t.key](sf.child)
      fr.Refresh = function() sf.child:Refresh() end
    else
      BUILDERS[t.key](fr)
    end
    frames[t.key] = fr
  end
  body.Refresh = function() show(body.tab or "mine") end
  tabs:Select("mine")
  -- officers hear about it when the last raids call for a different price level
  HSQ:On("WARMARKS_PRICE_SUGGESTED", function(_, s)
    if HSQ.Permissions:Can("points.edit") and HSQ.Notify then
      HSQ.Notify:Show({ title = L["New price level suggested"],
        text = string.format(L["Your last raids suggest a price level of %d instead of %d. Confirm it in the Loot Office, on the Warmarks tab."], s.base, s.current),
        icon = "Interface\\Icons\\INV_Misc_Coin_02" })
    end
  end)
  -- each registered once, for the whole page: only the tab that is showing is refreshed
  for _, ev in ipairs({ "LEDGER_CHANGED", "RESERVES_CHANGED", "LOOT_SESSION_CHANGED", "LOOT_PRACTICE_CHANGED", "LOOT_LOG_CHANGED", "ATLAS_NAMES" }) do
    HSQ:On(ev, function() if body:IsVisible() then body.Refresh() end end)
  end
end

MainWindow:RegisterSection({
  id = "loot", order = 60, icon = "Interface\\Icons\\INV_Box_02",
  label = "Loot Office", line = "Reserves, loot sessions, the Loot Charter, Warmarks and history",
  build = build, onShow = function(body) body.Refresh() end,
})
