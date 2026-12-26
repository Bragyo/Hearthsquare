-- The loot session window (loot master and council) and the raider's loot pop-up.
-- Both are built from the shared kit: a leather window with parchment cards in
-- the Hearthsquare look, the game's plain dialog otherwise.
local _, HSQ = ...
local LootFrames = HSQ:NewModule("LootFrames")
local W, L, Settings, Util = HSQ.Widgets, HSQ.L, HSQ.Settings, HSQ.Util
local Session, Charter, Decide, Items = HSQ.Session, HSQ.Charter, HSQ.Decide, HSQ.Items

local DOT = "  \194\183  "
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local WON_MARK = "Interface\\RaidFrame\\ReadyCheck-Ready"

local function skinOn() return HSQ.Skin ~= nil and HSQ.Skin:Enabled() end
local function isNum(v) return type(v) == "number" end

-- Where both windows read from and whom their buttons call: the real session,
-- or the practice round (Loot/Practice.lua) while one runs. This is the only
-- place that chooses, and a real session always comes first. Each window
-- keeps the source it was last drawn from (f.from), so a button on screen acts
-- on what it shows and on nothing else.
local function source()
  local P = HSQ.Practice
  if P and P.current and not Session.current then return P end
  return Session
end

-- The band both windows carry while they show a practice round.
local BAND_H = 22
local function practiceBand(parent, text)
  local Skin = HSQ.Skin
  local band = CreateFrame("Frame", nil, parent)
  band:SetHeight(BAND_H)
  local paper = Skin:OnParchment(parent)
  local bg = band:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  if paper then bg:SetColorTexture(Skin:Role("band")) else bg:SetColorTexture(Skin:Role("highlight", 0.25)) end
  for _, edge in ipairs({ "TOP", "BOTTOM" }) do
    local line = Util.Crisp(band:CreateTexture(nil, "BORDER"))
    line:SetHeight(1)
    line:SetPoint(edge .. "LEFT"); line:SetPoint(edge .. "RIGHT")
    if paper then line:SetColorTexture(Skin:Role("rule")) else line:SetColorTexture(Skin:Role("trimLine")) end
  end
  band.text = W.Text(band, text, "GameFontNormal", "CENTER")
  band.text:SetPoint("LEFT", 8, 0)
  band.text:SetPoint("RIGHT", -8, 0)
  band.text:SetWordWrap(false)
  band.on = false
  band:Hide()
  return band
end

-- Session data partly comes from other players' addons: whatever arrived is
-- shown as plain text, never trusted to be a string.
local function str(v)
  if type(v) == "string" then return v end
  if type(v) == "number" then return tostring(v) end
  return ""
end

-- Show or hide a control, and remember which (frame.on) for the layout and the tests.
local function show(frame, on)
  on = on and true or false
  frame.on = on
  frame:SetShown(on)
end

local function styleLabel(item)
  local s = L[Charter.STYLES[item.style] or str(item.style)]
  local preset = item.preset or (item.opts and item.opts.preset)
  if item.style == "wm" and preset then s = s .. " (" .. L[HSQ.Warmarks.PRESET_LABEL[preset] or str(preset)] .. ")" end
  return s
end

local function qualityRGB(quality)
  local c = isNum(quality) and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[quality]
  if type(c) == "table" and isNum(c.r) and isNum(c.g) and isNum(c.b) then return c.r, c.g, c.b end
end

local function itemName(item)
  -- looked up each time: the game may have loaded the item since the record was made
  local link = str(item.link)
  if not Items.IdFromLink(link) then return link:match("%[(.-)%]") or link end
  return Items.Label(link)
end

local function sortedKeys(items)
  local keys = {}
  for i in pairs(items) do if isNum(i) then keys[#keys + 1] = i end end
  table.sort(keys)
  return keys
end

local function itemTooltip(owner, link)
  if type(link) ~= "string" or link == "" then return end
  GameTooltip:SetOwner(owner, "ANCHOR_LEFT")
  -- a link another addon sent may not be one the game knows
  if pcall(GameTooltip.SetHyperlink, GameTooltip, link) then GameTooltip:Show() end
end

-- An item's picture inside a border in its quality colour. Point at it for the item's tooltip.
local function itemIcon(parent, size)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  b.border = b:CreateTexture(nil, "ARTWORK", nil, 1)
  b.border:SetAllPoints()
  b.icon = b:CreateTexture(nil, "ARTWORK", nil, 2)
  b.icon:SetPoint("TOPLEFT", 2, -2)
  b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b:SetScript("OnEnter", function(self) itemTooltip(self, self.link) end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  function b:SetItem(item)
    local d = item and item.desc
    self.link = item and item.link
    self.icon:SetTexture(d and d.icon or UNKNOWN_ICON)
    local r, g, bl = qualityRGB(d and d.quality)
    if not r then r, g, bl = HSQ.Theme:Color("trim") end
    self.border:SetColorTexture(r, g, bl, 1)
  end
  return b
end

-- The time to answer on a countdown bar (a W.Meter): the seconds left as
-- text, and the bar in the warning color for the last seconds. Returns the
-- text, or nil when the item has no running time.
local LAST_SECONDS = 10
local function setCountdown(bar, item)
  local left = item and Session:TimeLeft(item)
  if not left then return nil end
  local total = (isNum(item.secs) and item.secs > 0) and item.secs or left
  local text = Util.Plural(math.ceil(left), L["1 second left"], L["%d seconds left"])
  bar:Set(total > 0 and left / total or 0, text)
  if left <= LAST_SECONDS then bar.fill:SetColorTexture(HSQ.Skin:Role("bad")) end
  return text
end

-- Why an item takes no more answers.
local function closedLabel(item)
  return item.closedBy == "skip" and L["Closed by the loot master"] or L["Time is up"]
end

-- Run fn about ten times a second while the frame is on screen (the countdown).
local function everyTick(frame, fn)
  local since = 0
  frame:SetScript("OnUpdate", function(_, elapsed)
    since = since + (isNum(elapsed) and elapsed or 0)
    if since < 0.1 then return end
    since = 0
    fn()
  end)
end

-- Text that is cut off at the edge shows in full when you point at it.
local function fullTextOnHover(parent, over, title)
  local hit = CreateFrame("Frame", nil, parent)
  hit:SetAllPoints(over)
  hit:EnableMouse(true)
  hit:SetScript("OnEnter", function(self)
    if not self.text or self.text == "" then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
    GameTooltip:SetText(title, 1, 0.82, 0)
    GameTooltip:AddLine(self.text, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return hit
end

---------------------------------------------------------------------------
-- The answers table: one row per player, in the order the rules rank them.
--   t.show = { resp = true, roll = true, ... }   which columns this item needs
--   t:SetData({ { name, class, title, resp, roll, bid, wm, votes, eq, res,
--                 winner, won, tied, picked, onClick } })
---------------------------------------------------------------------------
local ANSWER_COLS = {
  { key = "resp", label = "Wants it for", width = 88 },
  { key = "roll", label = "Roll", width = 58, align = "RIGHT" },
  { key = "bid", label = "Bid", width = 40, align = "RIGHT" },
  { key = "wm", label = "Warmarks", width = 64, align = "RIGHT" },
  { key = "votes", label = "Votes", width = 40, align = "RIGHT" },
  { key = "eq", label = "Wears", width = 40, align = "RIGHT" },
  { key = "res", label = "Reserved", width = 66, align = "RIGHT" },
}
local ANSWER_ROW_H, ANSWER_HEAD_H, ANSWER_FOOT_H = 24, 22, 14
local NAME_X = 42 -- after the winner's mark and the class picture

local function answerTable(parent)
  local t = CreateFrame("Frame", nil, parent)
  t.data, t.rows, t.offset, t.show = {}, {}, 0, { resp = true, roll = true }
  local skinned = skinOn()

  local header = CreateFrame("Frame", nil, t)
  header:SetPoint("TOPLEFT")
  header:SetPoint("TOPRIGHT")
  header:SetHeight(ANSWER_HEAD_H)
  if skinned then
    local band = header:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    band:SetColorTexture(HSQ.Skin:Role("band"))
    local line = Util.Crisp(header:CreateTexture(nil, "BORDER"))
    line:SetHeight(1)
    line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT")
    line:SetColorTexture(HSQ.Skin:Role("rule"))
  end
  local player = W.Text(header, L["Player"], "GameFontNormalSmall")
  player:SetPoint("LEFT", NAME_X, 0)
  header.cells = {}
  for i, c in ipairs(ANSWER_COLS) do
    header.cells[i] = W.Text(header, L[c.label], "GameFontNormalSmall", c.align)
    header.cells[i]:SetWidth(c.width)
    header.cells[i]:SetWordWrap(false)
  end
  t.footer = W.Text(t, "", "GameFontDisableSmall", "RIGHT")
  t.footer:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -4, 1)
  t.empty = W.Text(t, "", "GameFontDisable", "CENTER")
  t.empty:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -22)
  t.empty:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -22)

  -- The shown columns sit against the right edge; the name takes what is left.
  -- Returns the room they take.
  local function place(cells, anchor)
    local x = 6
    for i = #ANSWER_COLS, 1, -1 do
      local c, fs = ANSWER_COLS[i], cells[i]
      fs:ClearAllPoints()
      if t.show[c.key] then
        fs:SetPoint("RIGHT", anchor, "RIGHT", -x, 0)
        fs:Show()
        x = x + c.width + 6
      else
        fs:Hide()
      end
    end
    return x
  end

  local function row(i)
    local r = t.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, t)
    r:SetHeight(ANSWER_ROW_H)
    r:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -(i - 1) * ANSWER_ROW_H)
    r:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -(i - 1) * ANSWER_ROW_H)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(HSQ.Skin:Role("highlight"))
    W.Stripe(r, i)
    -- the suggested winner (or the tied players) in soft gold, the picked player marked stronger
    r.lead = r:CreateTexture(nil, "BORDER", nil, 0)
    r.lead:SetAllPoints()
    r.lead:SetColorTexture(HSQ.Skin:Role("wash"))
    r.lead:Hide()
    r.sel = r:CreateTexture(nil, "BORDER", nil, 1)
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(HSQ.Skin:Role("wash", 0.30))
    r.sel:Hide()
    r.mark = r:CreateTexture(nil, "ARTWORK")
    r.mark:SetSize(14, 14)
    r.mark:SetPoint("LEFT", 3, 0)
    r.mark:SetTexture(WON_MARK)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(18, 18)
    r.icon:SetPoint("LEFT", 20, 0)
    r.name = W.Text(r, "", "GameFontHighlight")
    r.name:SetWordWrap(false)
    r.cells = {}
    for ci, c in ipairs(ANSWER_COLS) do
      local fs = W.Text(r, "", "GameFontHighlightSmall", c.align)
      fs:SetWidth(c.width)
      fs:SetWordWrap(false)
      r.cells[ci] = fs
    end
    r:SetScript("OnClick", function(self) if self.data and self.data.onClick then self.data.onClick(self.data) end end)
    t.rows[i] = r
    return r
  end

  function t:Refresh()
    local h = self:GetHeight()
    local n = math.max(1, math.floor(((isNum(h) and h or 0) - ANSWER_HEAD_H - ANSWER_FOOT_H) / ANSWER_ROW_H))
    self.offset = math.max(0, math.min(self.offset, #self.data - n))
    place(header.cells, header)
    local MC = HSQ.MemberCard
    for i = 1, n do
      local r, d = row(i), self.data[self.offset + i]
      r.data = d
      if d then
        local taken = place(r.cells, r)
        r.name:ClearAllPoints()
        r.name:SetPoint("LEFT", r, "LEFT", NAME_X, 0)
        r.name:SetPoint("RIGHT", r, "RIGHT", -(taken + 2), 0)
        if MC and MC.ClassIcon then MC.ClassIcon(r.icon, d.class); W.RingIcon(r.icon) end
        W.Person(r, d.class, { name = r.name, icon = r.icon, words = r.cells, selected = d.winner or d.won or d.tied or d.picked })
        r.name:SetText(d.title or d.name or "")
        for ci, c in ipairs(ANSWER_COLS) do r.cells[ci]:SetText(d[c.key] ~= nil and tostring(d[c.key]) or "") end
        r.mark:SetShown((d.winner or d.won) and true or false)
        r.lead:SetShown((d.winner or d.won or d.tied) and true or false)
        r.sel:SetShown(d.picked and true or false)
        r:Show()
      else
        r:Hide()
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
    if #self.data > n then
      self.footer:SetText(string.format(L["%d-%d of %d (scroll for more)"], self.offset + 1, math.min(#self.data, self.offset + n), #self.data))
    else
      self.footer:SetText("")
    end
    self.empty:SetText(#self.data == 0 and (self.emptyText or L["Nothing here yet."]) or "")
  end
  function t:SetData(rows) self.data = rows or {}; self:Refresh() end
  t:EnableMouseWheel(true)
  t:SetScript("OnMouseWheel", function(self, delta) self.offset = math.max(0, self.offset - delta * 3); self:Refresh() end)
  t:SetScript("OnSizeChanged", function(self) self:Refresh() end)
  return t
end

---------------------------------------------------------------------------
-- Session window
---------------------------------------------------------------------------
local SES_W, SES_H, SES_MIN_W, SES_MIN_H = 860, 540, 800, 480
local LEFT_W, ANNOUNCE_W = 286, 160
local TIMER_ROW_H, MORE_W, SKIP_W = 24, 136, 76
local TIER_RANK = { ms = 1, os = 2, cosmetic = 3, pass = 5 }

function LootFrames:BuildSession()
  local Skin = HSQ.Skin
  local skinned = skinOn()
  local f = CreateFrame("Frame", "HearthsquareLootSession", UIParent, not skinned and "BackdropTemplate" or nil)
  f:SetSize(SES_W, SES_H)
  f:SetPoint("CENTER", 0, 60)
  -- on the main window's layer: a click brings either one forward (without
  -- this the window opened behind the main window and stayed there)
  HSQ.Widgets.Stack(f)
  f:SetClampedToScreen(true)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetResizable(true)
  if f.SetResizeBounds then f:SetResizeBounds(SES_MIN_W, SES_MIN_H, 1500, 1100) elseif f.SetMinResize then f:SetMinResize(SES_MIN_W, SES_MIN_H) end
  table.insert(UISpecialFrames, "HearthsquareLootSession")
  f:Hide()

  local content, parts, plainTitle
  if skinned then
    parts = Skin:Window(f, { title = L["Loot session"], logo = "chest", help = "lootsession" })
    parts.title:SetJustifyH("LEFT")
    parts.title:SetWordWrap(false)
    content = parts.content
  else
    W.DialogBackdrop(f)
    local close = HSQ.Skin:CloseButton(f)
    close:SetPoint("TOPRIGHT", -4, -4)
    plainTitle = W.Header(f, L["Loot session"])
    plainTitle:SetPoint("TOPLEFT", 20, -18)
    content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", 16, -46)
    content:SetPoint("BOTTOMRIGHT", -16, 16)
  end
  local function setTitle(text)
    if parts then parts.title:SetText(text) else plainTitle:SetText(text) end
  end
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(22, 22)
  grip:SetPoint("BOTTOMRIGHT", -8, 8)
  grip:SetFrameLevel(f:GetFrameLevel() + 20)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing(); f:Refresh() end)

  -- one parchment page with two cards: the items, and the picked item
  local page = CreateFrame("Frame", nil, content)
  page:SetAllPoints(content)
  if skinned then Skin:Page(page) end
  -- the real session, or the practice round this window was last drawn from
  local function from() return f.from or source() end
  local band = practiceBand(page, L["Practice round: pretend items and pretend raiders. Nothing is sent, recorded or given."])
  band:SetPoint("TOPLEFT", 8, -8)
  band:SetPoint("TOPRIGHT", -8, -8)
  HSQ.Help:Anchor("lootsession.practice", band)

  -- left: the items in the session
  local itemsCard = W.Card(page, L["Items"])
  itemsCard:SetPoint("TOPLEFT", 8, -8)
  itemsCard:SetPoint("BOTTOMLEFT", 8, 8)
  itemsCard:SetWidth(LEFT_W)
  local ib = itemsCard.body
  local addBtn = W.Button(ib, L["Add"], 64, nil, "stone")
  addBtn:SetPoint("TOPRIGHT", ib, "TOPRIGHT", 0, -16)
  local box = W.LinkBox(ib, LEFT_W - 24 - 70)
  box:SetPoint("TOPLEFT", ib, "TOPLEFT", 0, -17)
  W.Label(ib, L["Add an item"], box)
  W.AttachHelp(box, L["Add an item"], L["Click here, shift-click an item, then press Add. Items from the boss's loot window are added automatically."])
  addBtn:SetScript("OnClick", function()
    for _, link in ipairs(Items.LinksIn(box:GetText())) do from():AddItem(link) end
    box:SetText("")
  end)

  local items = W.RichList(ib, 40)
  items.rightWidth = 104
  items.emptyText = L["Add items to start."]
  -- every item's picture gets a border in its quality colour
  local kitRefresh = items.Refresh
  function items:Refresh()
    kitRefresh(self)
    for _, r in ipairs(self.rows) do
      if not r.qborder then
        r.qborder = r:CreateTexture(nil, "ARTWORK", nil, -1)
        r.qborder:SetPoint("TOPLEFT", r.icon, "TOPLEFT", -2, 2)
        r.qborder:SetPoint("BOTTOMRIGHT", r.icon, "BOTTOMRIGHT", 2, -2)
      end
      local cr, cg, cb = qualityRGB(r.data and r.data.quality)
      if not cr then cr, cg, cb = HSQ.Theme:Color("trim") end
      r.qborder:SetColorTexture(cr, cg, cb, 1)
    end
  end

  -- right: the picked item, its answers and what to do with it
  local detail = W.Card(page)
  detail:SetPoint("TOPLEFT", itemsCard, "TOPRIGHT", 8, 0)
  detail:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -8, 8)
  local db = detail.body
  local head = itemIcon(db, 44)
  head:SetPoint("TOPLEFT", 0, -8)
  local itemTitle = W.Text(db, "", "GameFontNormalLarge", nil, true)
  itemTitle:SetPoint("TOPLEFT", db, "TOPLEFT", 54, -8)
  itemTitle:SetPoint("TOPRIGHT", db, "TOPRIGHT", 0, -8)
  itemTitle:SetWordWrap(false)
  local ruleText = W.Text(db, "", "GameFontHighlightSmall")
  ruleText:SetPoint("TOPLEFT", db, "TOPLEFT", 54, -30)
  ruleText:SetPoint("TOPRIGHT", db, "TOPRIGHT", 0, -30)
  ruleText:SetWordWrap(false)
  local dropText = W.Text(db, "", "GameFontDisableSmall")
  dropText:SetPoint("TOPLEFT", db, "TOPLEFT", 54, -44)
  dropText:SetPoint("TOPRIGHT", db, "TOPRIGHT", 0, -44)
  dropText:SetWordWrap(false)
  local ruleHit = fullTextOnHover(db, ruleText, L["Loot Charter"])
  local suggestion = W.Text(db, "", "GameFontNormal")
  suggestion:SetPoint("TOPLEFT", db, "TOPLEFT", 0, -60)
  suggestion:SetPoint("TOPRIGHT", db, "TOPRIGHT", 0, -60)
  suggestion:SetHeight(30)
  suggestion:SetWordWrap(true)
  suggestion:SetJustifyV("TOP")

  -- the time to answer: a countdown bar while it runs, then why the item is
  -- closed and who did not answer; Skip and Give more time for the loot master
  local timerRow = CreateFrame("Frame", nil, db)
  timerRow:SetPoint("TOPLEFT", db, "TOPLEFT", 0, -94)
  timerRow:SetPoint("TOPRIGHT", db, "TOPRIGHT", 0, -94)
  timerRow:SetHeight(TIMER_ROW_H)
  local timerBar = W.Meter(timerRow, 200, 16)
  local closedText = W.Text(timerRow, "", "GameFontHighlightSmall")
  closedText:SetWordWrap(false)
  local closedHit = fullTextOnHover(timerRow, closedText, L["Time to answer"])
  local moreBtn = W.Button(timerRow, L["Give more time"], MORE_W, nil, "stone")
  moreBtn:SetPoint("RIGHT", timerRow, "RIGHT", 0, 0)
  W.AttachHelp(moreBtn, L["Give more time"], L["Opens the item for answers again, for the time to answer you chose (30 seconds when you chose none)."])
  local skipBtn = W.Button(timerRow, L["Skip"], SKIP_W, nil, "stone")
  skipBtn:SetPoint("RIGHT", moreBtn, "LEFT", -6, 0)
  W.AttachHelp(skipBtn, L["Skip"], L["Closes answering for this item now, for everyone. Nothing is awarded: you still decide."])
  HSQ.Help:Anchor("lootsession.timer", timerRow)

  local cands = answerTable(db)

  -- the actions, in the order they were always in: award, re-roll, undo share
  -- the first place (only one of them applies at a time), then give, then announce
  local awardBtn = W.Button(db, L["Award as suggested"], 200, nil, "crimson")
  local rerollBtn = W.Button(db, L["Re-roll the tie"], 200, nil, "stone")
  W.AttachHelp(rerollBtn, L["Re-roll the tie"], L["Asks the tied players to roll once more. Only their new rolls count, and only between them."])
  local undoBtn = W.Button(db, L["Undo award"], 200, nil, "stone")
  W.AttachHelp(undoBtn, L["Undo award"], L["Takes the award back: any Warmarks paid are returned and the item is open again."])
  local giveBtn = W.Button(db, L["Give to a player"], 180, nil, "stone")
  W.AttachHelp(giveBtn, L["Give to a player"], L["Gives the item to the player you picked in the list instead of the suggested winner. On a Warmarks item they still pay for it."])
  local announceBtn = W.Button(db, L["Announce winners"], ANNOUNCE_W, function() from():Announce() end, "stone")
  W.AttachHelp(announceBtn, L["Announce winners"], L["Posts each new award to group chat, with the reason."])
  for _, b in ipairs({ awardBtn, rerollBtn, undoBtn }) do b:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, 30) end
  giveBtn:SetPoint("BOTTOMRIGHT", db, "BOTTOMRIGHT", 0, 30)
  announceBtn:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("lootsession.items", itemsCard)
  HSQ.Help:Anchor("lootsession.answers", cands)
  HSQ.Help:Anchor("lootsession.suggestion", suggestion)
  HSQ.Help:Anchor("lootsession.award", awardBtn)
  HSQ.Help:Anchor("lootsession.give", giveBtn)
  HSQ.Help:Anchor("lootsession.undo", undoBtn)
  -- the answers down to the row the award, give and undo buttons share: one lit
  -- area in which a name can be picked and the item given
  local actionRow = CreateFrame("Frame", nil, db)
  actionRow:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, 30)
  actionRow:SetPoint("BOTTOMRIGHT", db, "BOTTOMRIGHT", 0, 30)
  actionRow:SetHeight(24)
  HSQ.Help:Anchor("lootsession.actions", cands, actionRow)
  local hint = W.Text(db, "", "GameFontDisableSmall")
  hint:SetHeight(26)
  hint:SetWordWrap(true)

  local selected, picked -- the picked item (its number) and the picked player
  -- Anybody in the group can be given the item (the user, 2026-12-10): a
  -- player who answered is picked in the list, one who did not is chosen here.
  -- The names come from the session (Others): only a group the game names in full.
  local NOBODY = ""
  local otherDrop = W.Dropdown(db, 220, { { value = NOBODY, label = L["Somebody who did not answer"] } }, function(v)
    picked = (v ~= NOBODY) and v or nil
    f:Refresh()
  end)
  otherDrop:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", ANNOUNCE_W + 10, 0)
  W.AttachHelp(otherDrop, L["Somebody who did not answer"], L["Anybody in your group can be given the item, also a player who did not answer. On a Warmarks item you choose each time: free, or for a price."])
  show(otherDrop, false)
  awardBtn:SetScript("OnClick", function()
    if selected then
      local ok, why = from():Award(selected)
      if not ok and why then HSQ:Print(why) end
    end
  end)
  rerollBtn:SetScript("OnClick", function() if selected then from():RerollTie(selected) end end)
  skipBtn:SetScript("OnClick", function() if selected then from():Skip(selected) end end)
  moreBtn:SetScript("OnClick", function() if selected then from():GiveTime(selected) end end)
  -- the bar counts down while the window is open
  everyTick(timerRow, function()
    if from():CheckTimers() then return end -- something closed: the window was drawn again
    local s = from().current
    local text = setCountdown(timerBar, s and selected and s.items[selected])
    if f.view and text then f.view.timerText = text end
  end)
  undoBtn:SetScript("OnClick", function()
    local i, src = selected, from()
    if not i then return end
    W.Confirm("HSQ_UNDO_AWARD", L["Take this award back?"], function()
      local _, note = src:Undo(i)
      if note then HSQ:Print(note) end
    end)
  end)
  giveBtn:SetScript("OnClick", function()
    local src = from()
    local s = src.current
    local i, name = selected, picked
    local item = s and i and s.items[i]
    if not item or not name then return end
    local question = string.format(L["Give %s to %s?"], str(Items.Display(item.link)), name)
    local function n(v) return tostring(math.floor(v * 10 + 0.5) / 10) end
    -- A Warmarks item for a player who did not answer: the loot master chooses
    -- each time, free or for the price (the user, 2026-12-10). Three buttons,
    -- each with its own call: Escape and Cancel give nothing.
    local hand = src.HandPrice and src:HandPrice(i, name) or nil
    if hand then
      local text = question .. " " .. string.format(L["%s did not answer. Free, or for %s Warmarks?"], name, n(hand))
      local has = src.PickCost and select(2, src:PickCost(i, name, true)) or nil
      if has and hand > has then
        text = text .. " " .. string.format(L["%s has %s: the price puts them at %s."], name, n(has), n(has - hand))
      end
      local function give(charge)
        -- what was asked must still be true: they did not answer since, and the price is the same
        if src:HandPrice(i, name) ~= hand then
          HSQ:Print(string.format(L["Nothing was given: something changed for %s in the meantime. Look again."], name))
          return
        end
        local ok, why
        if charge then ok, why = src:Award(i, name, true) else ok, why = src:Award(i, name) end
        if not ok and why then HSQ:Print(why) end
      end
      StaticPopupDialogs["HSQ_AWARD_HAND"] = {
        text = text, button1 = string.format(L["Price: %d Warmarks"], hand), button2 = L["Free"], button3 = L["Cancel"],
        selectCallbackByIndex = true,
        OnButton1 = function() give(true) end,
        OnButton2 = function() give(false) end,
        OnButton3 = function() end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
      }
      local dialog = StaticPopup_Show("HSQ_AWARD_HAND")
      if type(dialog) == "table" then W.ShowDim(dialog) end
      return
    end
    -- a pick by hand that costs more Warmarks than the player has: it stands,
    -- and the loot master is told where it leaves them
    local price, has
    if src.PickCost then price, has = src:PickCost(i, name) end
    if price and has and price > has then
      question = question .. " " .. string.format(L["It costs %s Warmarks and %s has %s: this puts them at %s."], n(price), name, n(has), n(has - price))
    end
    W.Confirm("HSQ_AWARD_PICK", question, function()
      local ok, why = src:Award(i, name)
      if not ok and why then HSQ:Print(why) end
    end)
  end)

  local function layout()
    local fw = f:GetWidth()
    if parts and isNum(fw) then parts.title:SetWidth(math.max(120, fw - 170)) end
    local bw = db:GetWidth()
    if not isNum(bw) or bw < 120 then return end
    local main = math.floor((bw - 6) * 0.55)
    awardBtn:SetWidth(main); rerollBtn:SetWidth(main); undoBtn:SetWidth(main)
    giveBtn:SetWidth(bw - 6 - main)
    otherDrop:SetWidth(math.max(140, math.min(240, bw - ANNOUNCE_W - 10 - 16)))
  end
  f:SetScript("OnSizeChanged", layout)

  -- What each player answered for an item, in the order the rules rank them:
  -- the ranking the addon worked out first, then the others by what they asked for.
  local function answerRows(s, item, owner)
    local r = item.result
    local standings = (HSQ.DB:GuildKey() and s.team) and HSQ.Warmarks:Standings(s.team) or {}
    local streaks = (item.style == "sr" and HSQ.Reserves and s.team) and HSQ.Reserves:Streaks(s.team, item.id) or {}
    -- a practice round brings its own pretend raiders, with their pretend Warmarks and reserves
    if s.practice then standings, streaks = s.standings or {}, (s.streaks and s.streaks[item.id]) or {} end
    local MC = HSQ.MemberCard
    local place, why = {}, {}
    if r and type(r.ranking) == "table" then
      for k, x in ipairs(r.ranking) do
        if type(x) == "table" and type(x.name) == "string" and not place[x.name] then place[x.name], why[x.name] = k, x.why end
      end
    end
    local tied = {}
    if r and not item.awarded and type(r.tie) == "table" then
      for _, n in ipairs(r.tie) do tied[n] = true end
    end
    local names = {}
    for name in pairs(item.responses or {}) do if type(name) == "string" then names[name] = true end end
    for name in pairs(place) do names[name] = true end
    local council = HSQ.Permissions:Can("loot.council")
    -- The Bid column shows a bid as it counts, not as it was typed: never more
    -- than the bidder has. While the item is open the loot master's numbers
    -- are capped by the standings the rules use; once it is awarded, each bid
    -- stands as it counted then (resp.counted; from another loot master the
    -- bids arrive as they were sent).
    local capBy
    if owner and not item.awarded and item.style == "wm" and (item.preset or (item.opts and item.opts.preset)) == "bid" then
      local src = from()
      if s.practice then capBy = s.standings elseif src.RuleStandings then capBy = src:RuleStandings() end
    end
    local function shownBid(resp, name)
      if not resp or resp.bid == nil then return "" end
      if resp.counted ~= nil then return resp.counted end
      if capBy then return Decide.CountedBid(resp.bid, capBy, name) end
      return resp.bid
    end
    local rows, seen = {}, { roll = false, votes = false, eq = false }
    for name in pairs(names) do
      local resp = item.responses and item.responses[name]
      local m = (s.practice and s.cast and s.cast[name]) or HSQ.Members:Get(name)
      local class = m and m.class
      local st = standings[HSQ.Alts and HSQ.Alts:MainOf(name) or name]
      local wants = ""
      if resp then
        if type(resp.resp) == "string" then wants = L[resp.resp:sub(1, 40)]
        else wants = L[Decide.TIER_LABEL[resp.tier or ""] or ""] end
      end
      -- the roll, with the bonus the rules added to it, and the tie-break roll after it
      local roll = resp and resp.roll or ""
      local scored = why[name]
      if type(scored) == "string" and scored:find("+", 1, true) then roll = scored end
      if resp and resp.tb then roll = str(roll) .. " / " .. str(resp.tb) end
      local votes = (resp and isNum(resp.votes) and resp.votes > 0) and resp.votes or ""
      local row = {
        name = name, class = class,
        title = (MC and MC.ClassColor and MC.ClassColor(class) or "|cffffffff") .. name .. "|r",
        resp = wants, roll = roll, bid = shownBid(resp, name), wm = st and st.bal or "", votes = votes,
        eq = resp and resp.eq or "",
        res = streaks[name] and Util.Plural(streaks[name], L["1 raid"], L["%d raids"]) or "",
        rank = place[name], tier = TIER_RANK[resp and resp.tier or ""] or 4, rolled = resp and tonumber(resp.roll) or 0,
        winner = not item.awarded and r ~= nil and r.winner == name,
        won = item.awarded ~= nil and item.awarded.to == name,
        tied = tied[name] or false,
        picked = picked == name,
      }
      if roll ~= "" then seen.roll = true end
      if votes ~= "" then seen.votes = true end
      if row.eq ~= "" then seen.eq = true end
      if resp and not item.awarded then
        if owner then
          -- pick this player (again to let go); "Give to ..." hands the item over
          row.onClick = function() picked = (picked ~= name) and name or nil; f:Refresh() end
        elseif council then
          row.onClick = function() from():Vote(selected, name) end
        end
      end
      rows[#rows + 1] = row
    end
    table.sort(rows, function(a, b)
      if (a.rank ~= nil) ~= (b.rank ~= nil) then return a.rank ~= nil end
      if a.rank and a.rank ~= b.rank then return a.rank < b.rank end
      if a.tier ~= b.tier then return a.tier < b.tier end
      if a.rolled ~= b.rolled then return a.rolled > b.rolled end
      return a.name < b.name
    end)
    local preset = item.preset or (item.opts and item.opts.preset)
    local columns = {
      resp = true, roll = item.style ~= "council" or seen.roll,
      bid = item.style == "wm" and preset == "bid",
      wm = (HSQ.DB:GuildKey() and s.team) and true or false,
      votes = item.style == "council" or seen.votes, eq = seen.eq, res = item.style == "sr",
    }
    return rows, columns
  end

  function f:Refresh()
    layout()
    -- what is picked belongs to the session it was picked in
    local src = source()
    if self.from ~= src then selected, picked = nil, nil end
    self.from = src
    local s = src.current
    local practice = s ~= nil and s.practice == true
    local owner = src:IsOwner() and true or false
    if practice then setTitle(L["Practice loot round"])
    else setTitle(s and string.format(L["Loot session (%s)"], str(s.owner)) or L["No loot session"]) end
    -- the practice band, and the cards under it
    show(band, practice)
    itemsCard:SetPoint("TOPLEFT", 8, practice and -(8 + BAND_H + 6) or -8)
    show(box, owner); show(addBtn, owner)
    box.label:SetShown(owner)
    items:ClearAllPoints()
    items:SetPoint("TOPLEFT", ib, "TOPLEFT", 0, owner and -50 or -2)
    items:SetPoint("BOTTOMRIGHT", ib, "BOTTOMRIGHT", 0, 12)

    local rows = {}
    if s then
      local keys = sortedKeys(s.items)
      if not selected or not s.items[selected] then selected, picked = keys[#keys], nil end
      for _, i in ipairs(keys) do
        local item = s.items[i]
        local state
        if item.awarded then state = "|cff40ff40" .. string.format(L["Won by %s"], str(item.awarded.to)) .. "|r"
        elseif item.result and item.result.winner then state = L["suggest: "] .. str(item.result.winner)
        elseif item.result and item.result.tie then state = L["tie"]
        elseif item.closed then state = L["closed"]
        else state = L["waiting"] end
        local qr, qg, qb = qualityRGB(item.desc and item.desc.quality)
        -- "suggest: Tormir" says why on hover (the same sentence the details show)
        local why
        local res = item.result
        if not item.awarded and res and res.winner then
          why = string.format(L["Suggested: %s - %s%s"], str(res.winner), str(res.reason or ""),
            (tonumber(res.price) or 0) > 0 and string.format(L[" (price %d)"], tonumber(res.price)) or "")
        end
        rows[#rows + 1] = {
          tooltip = why and { title = itemName(item), body = why } or nil, tipExtra = why,
          index = i, icon = item.desc and item.desc.icon, quality = item.desc and item.desc.quality,
          title = itemName(item), color = qr and { qr, qg, qb } or nil, line = styleLabel(item), right = state,
          link = type(item.link) == "string" and item.link or nil, selected = i == selected,
          onClick = function() if selected ~= i then selected, picked = i, nil end; f:Refresh() end,
        }
      end
    else
      selected, picked = nil, nil
    end
    items:SetData(rows)

    local item = s and selected and s.items[selected]
    local view = { item = item and selected or nil, owner = owner, practice = practice }
    self.view = view
    -- the time to answer: the bar while it runs; once closed, why, and for the
    -- loot master who did not answer
    local closed = item ~= nil and item.closed ~= nil and not item.awarded
    view.timerText = setCountdown(timerBar, item)
    local running = view.timerText ~= nil
    local timerOn = item ~= nil and not item.awarded and (owner or running or closed)
    if closed then
      view.closedText = closedLabel(item)
      local missing = owner and src:Unanswered(item) or nil
      if missing and #missing > 0 then
        view.closedText = view.closedText .. DOT .. L["No answer from: "] .. table.concat(missing, ", ")
      elseif missing then
        view.closedText = view.closedText .. DOT .. L["Everyone answered."]
      end
    end
    show(timerRow, timerOn)
    show(timerBar, timerOn and running)
    show(skipBtn, timerOn and owner and not closed)
    show(moreBtn, timerOn and owner and (running or closed))
    local taken = owner and (MORE_W + 8 + (closed and 0 or SKIP_W + 6)) or 0
    timerBar:ClearAllPoints()
    timerBar:SetPoint("LEFT", timerRow, "LEFT", 0, 0)
    timerBar:SetPoint("RIGHT", timerRow, "RIGHT", -taken, 0)
    closedText:ClearAllPoints()
    closedText:SetPoint("LEFT", timerRow, "LEFT", 0, 0)
    closedText:SetPoint("RIGHT", timerRow, "RIGHT", -taken, 0)
    closedText:SetText(view.closedText or "")
    closedHit.text = view.closedText
    cands:ClearAllPoints()
    cands:SetPoint("TOPLEFT", db, "TOPLEFT", 0, timerOn and -(96 + TIMER_ROW_H + 2) or -96)
    cands:SetPoint("BOTTOMRIGHT", db, "BOTTOMRIGHT", 0, owner and 62 or 32)
    hint:ClearAllPoints()
    hint:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", owner and (ANNOUNCE_W + 10) or 0, 0)
    hint:SetPoint("BOTTOMRIGHT", db, "BOTTOMRIGHT", -16, 0)
    show(announceBtn, owner)
    announceBtn:SetEnabledWhy(not practice, L["A practice round posts nothing to chat."])
    if not item then
      picked = nil
      head:Hide()
      itemTitle:SetText(""); ruleText:SetText(""); dropText:SetText(""); suggestion:SetText("")
      ruleHit.text = nil
      cands.emptyText = L["Add items to start."]
      cands.show = { resp = true, roll = true }
      cands:SetData({})
      show(awardBtn, false); show(rerollBtn, false); show(undoBtn, false); show(giveBtn, false)
      show(otherDrop, false)
      hint:SetText("")
      return
    end

    head:Show()
    head:SetItem(item)
    itemTitle:SetText(itemName(item))
    local qr, qg, qb = qualityRGB(item.desc and item.desc.quality)
    if qr then
      if Skin then qr, qg, qb = Skin:QualityColor(db, qr, qg, qb) end
      itemTitle:SetTextColor(qr, qg, qb)
    elseif Skin then
      itemTitle:SetTextColor(Skin:Color(db, "heading"))
    else
      itemTitle:SetTextColor(HSQ.Theme:Color("heading"))
    end
    local drop = HSQ.Atlas and HSQ.Atlas:DropText(item.link)
    view.rule = L["Rule: "] .. (item.ruleText or styleLabel(item))
    ruleText:SetText(view.rule)
    dropText:SetText(drop or "")
    ruleHit.text = view.rule .. (drop and ("\n" .. drop) or "")
    local r = item.result
    if item.awarded then
      view.suggestion = string.format(L["Awarded to %s: %s%s"], str(item.awarded.to), str(item.awarded.why),
        (tonumber(item.awarded.price) or 0) > 0 and string.format(L[" (paid %d)"], tonumber(item.awarded.price)) or "")
    elseif r and r.winner then
      view.suggestion = string.format(L["Suggested: %s - %s%s"], r.winner, r.reason or "",
        (r.price or 0) > 0 and string.format(L[" (price %d)"], r.price) or "")
    elseif r and r.tie then
      view.suggestion = L["Tie between "] .. table.concat(r.tie, ", ") .. (item.tiebreak and L[". Waiting for their new rolls."] or L[". Ask them to roll again."])
    else
      view.suggestion = r and r.reason or L["Waiting for responses..."]
    end
    suggestion:SetText(view.suggestion)

    -- who else can be given the item: the players in my group who did not
    -- answer, when the game names the whole group (known = false: it does not)
    local others, known = {}, true
    if owner and not item.awarded and src.Others then others, known = src:Others(item) end
    local isOther = false
    for _, n in ipairs(others) do if n == picked then isOther = true end end
    -- the picked player must still be someone who can be given the item
    if picked and (item.awarded or not ((item.responses and item.responses[picked]) or isOther)) then picked, isOther = nil, false end
    view.picked = picked
    view.others, view.othersKnown = others, known ~= false
    local answers, columns = answerRows(s, item, owner)
    cands.emptyText = L["Waiting for responses..."]
    cands.show = columns
    cands:SetData(answers)

    local open = owner and not item.awarded
    show(awardBtn, open and r ~= nil and r.winner ~= nil)
    show(rerollBtn, open and r ~= nil and r.tie ~= nil)
    show(undoBtn, owner and item.awarded ~= nil)
    show(giveBtn, open)
    awardBtn:SetText(r and r.winner and string.format(L["Award to %s"], r.winner) or L["Award as suggested"])
    giveBtn:SetText(picked and string.format(L["Give to %s"], picked) or L["Give to a player"])
    giveBtn:SetEnabledWhy(picked ~= nil, L["Click a player's name first."])
    -- the players who did not answer, where the hint stands otherwise
    local choices = { { value = NOBODY, label = L["Somebody who did not answer"] } }
    for _, n in ipairs(others) do choices[#choices + 1] = { value = n, label = n } end
    otherDrop:SetOptions(choices)
    otherDrop:SetValue(isOther and picked or NOBODY)
    show(otherDrop, open and #others > 0)
    if item.awarded then view.hint = ""
    elseif owner then
      if #others > 0 then view.hint = ""
      elseif known == false then view.hint = L["The game does not name your whole group here: only players who answered can be given the item."]
      else view.hint = L["To give it to someone else, click their name first."] end
    else view.hint = HSQ.Permissions:Can("loot.council") and L["Click a player to vote for them."] or "" end
    hint:SetText(view.hint)
  end

  f.items, f.answers, f.box, f.hint, f.timer = items, cands, box, hint, timerBar
  f.buttons = { add = addBtn, announce = announceBtn, award = awardBtn, reroll = rerollBtn, undo = undoBtn, give = giveBtn,
    skip = skipBtn, more = moreBtn, others = otherDrop }
  self.session = f
  HSQ:On("LOOT_SESSION_CHANGED", function() if f:IsShown() then f:Refresh() end end)
  HSQ:On("ATLAS_NAMES", function() if f:IsShown() then f:Refresh() end end) -- item names arrived
  -- somebody joined or left my group: the list of who can be given the item follows
  HSQ:OnWoW("GROUP_ROSTER_UPDATE", Util.Throttle(function()
    if f:IsShown() and f.view and f.view.owner then f:Refresh() end
  end, 1))
end

function LootFrames:ShowSession()
  -- the raid's loot runs in the black windows
  if HSQ.RaidLoot:Active() then HSQ.RaidLootWindows:ShowList(); return end
  if not self.session then self:BuildSession() end
  self.session:Show()
  self.session:Raise() -- in front of the main window it was opened from
  self.session:Refresh()
end

---------------------------------------------------------------------------
-- Raider pop-up: one small card per item up for grabs
---------------------------------------------------------------------------
local POP_W, POP_PAD, POP_TOP, MAX_ROWS = 420, 12, 34, 5
local ROW_H, ROW_BID_H, ROW_GAP, BTN_H, BTN_GAP = 104, 120, 6, 28, 6
local ROW_TIMER_H, POP_BAR_H = 22, 12 -- a row grows by this for its countdown bar
local NEXT_W = 140 -- "Next items" in the title line, when more items are up than fit
local ROW_INNER = POP_W - 2 * POP_PAD - 20 -- a card's width inside its own margins
local BID_W = 64

local function makeRow(parent)
  local r = W.Card(parent)
  r:SetSize(POP_W - 2 * POP_PAD, ROW_H)
  if not skinOn() then
    -- the plain look has no card edge: a thin line keeps the items apart
    local line = W.Divider(r)
    line:SetPoint("TOPLEFT", r, "TOPLEFT", 6, 3)
    line:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, 3)
  end
  r.iconBtn = itemIcon(r, 36)
  r.iconBtn:SetPoint("TOPLEFT", 10, -9)
  r.name = W.Text(r, "", "GameFontNormal")
  r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 54, -11)
  r.name:SetPoint("TOPRIGHT", r, "TOPRIGHT", -10, -11)
  r.name:SetWordWrap(false)
  r.rule = W.Text(r, "", "GameFontHighlightSmall")
  r.rule:SetPoint("TOPLEFT", r, "TOPLEFT", 54, -29)
  r.rule:SetPoint("TOPRIGHT", r, "TOPRIGHT", -10, -29)
  r.rule:SetWordWrap(false)
  r.ruleHit = fullTextOnHover(r, r.rule, L["Loot Charter"])
  r.buttons = {}
  for b = 1, 4 do
    local btn = W.Button(r, "", 90, nil, "stone")
    btn:SetHeight(BTN_H)
    r.buttons[b] = btn
  end
  -- the only place in the pop-up that takes the keyboard, and only when clicked
  r.bid = W.EditBox(r, BID_W)
  r.bid:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 10, 12)
  r.bid:SetNumeric(true)
  r.bid:SetAutoFocus(false)
  W.Label(r, L["Your bid"], r.bid)
  r.bidInfo = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
  r.bidInfo:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -10, 40)
  r.bidInfo:SetWidth(ROW_INNER - BID_W - 10)
  r.bidInfo:SetWordWrap(false)
  r.status = W.Text(r, "", "GameFontHighlight")
  r.status:SetHeight(BTN_H)
  r.status:SetWordWrap(true)
  -- what I answered, and why nothing rolled, in two lines under the rule
  r.answer = W.Text(r, "", "GameFontNormalSmall")
  r.answer:SetPoint("TOPLEFT", r, "TOPLEFT", 54, -45)
  r.answer:SetPoint("TOPRIGHT", r, "TOPRIGHT", -10, -45)
  r.answer:SetWordWrap(false)
  r.noRoll = W.Text(r, "", "GameFontDisableSmall")
  r.noRoll:SetPoint("TOPLEFT", r, "TOPLEFT", 54, -59)
  r.noRoll:SetPoint("TOPRIGHT", r, "TOPRIGHT", -10, -59)
  r.noRoll:SetWordWrap(false)
  -- the time left to answer, above the answer buttons
  r.timer = W.Meter(r, ROW_INNER, POP_BAR_H)
  show(r.timer, false)
  return r
end

-- The answer buttons, side by side and equally wide. `left` leaves room for the bid box.
local function setButtons(r, list, left)
  left = left or 0
  local n = #list
  local w = n > 0 and math.floor((ROW_INNER - left - BTN_GAP * (n - 1)) / n) or 0
  for b, btn in ipairs(r.buttons) do
    local spec = list[b]
    btn.spec = spec
    if spec then
      -- the answer I gave is the gold button
      btn.chosen = r.choice ~= nil and spec.answer == r.choice
      btn:SetStyle(btn.chosen and "gold" or spec.style or "stone")
      btn:SetText(L[spec.label])
      btn:SetScript("OnClick", spec.fn)
      btn:SetWidth(w)
      btn:ClearAllPoints()
      btn:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 10 + left + (b - 1) * (w + BTN_GAP), 9)
    end
    show(btn, spec ~= nil)
  end
end

local function setStatus(r, text)
  r.statusText = text
  r.status:ClearAllPoints()
  if text then
    r.status:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 10, 9)
    r.status:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -10, 9)
    r.status:SetText(text)
  end
  r.status:SetShown(text ~= nil)
end

-- My own Warmarks with the loot master's team, when my guild keeps them.
local function myWarmarks(s)
  if not (HSQ.DB:GuildKey() and s.team and HSQ.Warmarks) then return nil end
  local me = HSQ.Members.me
  local st = HSQ.Warmarks:Standings(s.team)[HSQ.Alts and HSQ.Alts:MainOf(me) or me]
  return st and isNum(st.bal) and st.bal or nil
end

function LootFrames:BuildPopup()
  local f = CreateFrame("Frame", "HearthsquareLootPopup", UIParent, "BackdropTemplate")
  f:SetSize(POP_W, POP_TOP + ROW_H + POP_PAD)
  -- beside the middle of the screen, never on it: at least 160 to the right of
  -- the centre, further out on a wide screen
  local sw = UIParent:GetWidth()
  local x = 160
  if isNum(sw) and sw > 0 then x = math.max(x, sw / 2 - POP_W - 110) end
  f:SetPoint("TOPLEFT", UIParent, "CENTER", x, 230)
  -- always over the main window: an item with a clock running must never
  -- sit behind it (it opened behind the Loot Office and could not be clicked forward)
  HSQ.Widgets.Stack(f, "card")
  f:SetClampedToScreen(true)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  W.DialogBackdrop(f)
  local close = HSQ.Skin:CloseButton(f)
  close:SetPoint("TOPRIGHT", -4, -4)
  table.insert(UISpecialFrames, "HearthsquareLootPopup")
  f:Hide()
  local title = W.Header(f, L["Loot"])
  title:SetPoint("TOPLEFT", 16, -12)
  f.rows = {}
  for i = 1, MAX_ROWS do
    f.rows[i] = makeRow(f)
  end
  HSQ.Help:Anchor("lootpopup.item", f.rows[1])
  local band = practiceBand(f, L["Practice round: nothing here is real."])
  band:SetPoint("TOPLEFT", POP_PAD, -POP_TOP)
  band:SetPoint("TOPRIGHT", -POP_PAD, -POP_TOP)
  f.band = band
  -- More items up than fit (the user, 2026-12-10): the ones that wait are a
  -- click away. The pop-up shows MAX_ROWS at a time, the oldest first; "Next
  -- items" goes on to the next ones and from the last back to the first.
  -- It stands in the title line, where nothing moves when the cards change:
  -- a second click can never land on an answer button.
  f.page = 0
  local nextBtn = W.Button(f, L["Next items"], NEXT_W, function()
    f.page = (f.page or 0) + 1 -- past the last: Refresh starts again at the first
    f.wrap = true
    f:Refresh()
  end, "stone")
  nextBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -34, -6)
  W.AttachHelp(nextBtn, L["Next items"], L["More items are up than fit here. This shows the next ones. Every item keeps its own time to answer."])
  local pageText = W.Text(f, "", "GameFontHighlightSmall", "RIGHT")
  pageText:SetPoint("RIGHT", nextBtn, "LEFT", -8, 0)
  pageText:SetWidth(POP_W - 34 - NEXT_W - 8 - 84)
  pageText:SetWordWrap(false)
  show(nextBtn, false)
  pageText:Hide()
  f.next = nextBtn

  function f:Refresh()
    -- the real session, or the practice round: the answer buttons drawn here
    -- call the one they were drawn from
    local src = source()
    self.from = src
    local s = src.current
    local practice = s ~= nil and s.practice == true
    self.practice = practice
    title:SetText(practice and L["Practice"] or L["Loot"])
    show(band, practice)
    local top = POP_TOP + (practice and (BAND_H + 6) or 0)
    local list = {}
    if s then
      for _, i in ipairs(sortedKeys(s.items)) do list[#list + 1] = s.items[i] end
    end
    -- room for MAX_ROWS: items that are done (awarded, or closed for answers)
    -- leave first, oldest first; an item I can still answer stays as long as it can
    local k = 1
    while #list > MAX_ROWS and k <= #list do
      if list[k].awarded or list[k].closed then table.remove(list, k) else k = k + 1 end
    end
    -- still more than fit: none is dropped. They are shown MAX_ROWS at a time.
    local total = #list
    local pages = math.max(1, math.ceil(total / MAX_ROWS))
    local page = tonumber(self.page) or 0
    if page >= pages then page = self.wrap and 0 or (pages - 1) end
    self.page, self.wrap = page, nil
    local first = page * MAX_ROWS
    local paged = total > MAX_ROWS
    self.total, self.pages = total, pages
    show(nextBtn, paged)
    self.footText = paged and string.format(L["Items %d to %d of %d"], first + 1, math.min(total, first + MAX_ROWS), total) or nil
    pageText:SetText(self.footText or "")
    pageText:SetShown(paged)
    local y = top
    for i, r in ipairs(self.rows) do
      local item = list[first + i]
      r.item = item
      if not item then r:Hide() else
        local height = ROW_H
        r.iconBtn:SetItem(item)
        r.name:SetText(itemName(item))
        local qr, qg, qb = qualityRGB(item.desc and item.desc.quality)
        if qr then
          if HSQ.Skin then qr, qg, qb = HSQ.Skin:QualityColor(r, qr, qg, qb) end
          r.name:SetTextColor(qr, qg, qb)
        elseif HSQ.Skin then
          r.name:SetTextColor(HSQ.Skin:Color(r, "accent"))
        end
        local idx = item.i
        local preset = item.preset or (item.opts and item.opts.preset)
        local state, bidding = "ask", false
        show(r.bid, false)
        r.bid.label:Hide()
        r.bidInfo:SetText("")
        -- what I answered (the answer button stays on screen, in gold, and can be pressed again)
        r.choice = item.myResponse and (item.myAnswer or item.myResponse) or nil
        if item.awarded then
          state = "awarded"
          setButtons(r, {})
          local why = str(item.awarded.why)
          setStatus(r, string.format(L["Won by %s"], str(item.awarded.to)) .. (why ~= "" and (DOT .. why) or ""))
        elseif not item.myResponse and (item.style == "hard" or item.style == "give" or item.style == "group") then
          state = "handled"
          setButtons(r, {})
          setStatus(r, L["Handled by the loot master."])
        elseif item.closed then
          -- time up, or skipped by the loot master: no more answers (one already given stays)
          state = "closed"
          setButtons(r, {})
          setStatus(r, closedLabel(item))
        else
          if item.myResponse then state = "answered" end
          setStatus(r, nil)
          if item.style == "council" then
            setButtons(r, {
              { label = "Big upgrade", style = "crimson", answer = "Big upgrade", fn = function() src:Respond(idx, "ms", { resp = "Big upgrade" }) end },
              { label = "Small upgrade", answer = "Small upgrade", fn = function() src:Respond(idx, "ms", { resp = "Small upgrade" }) end },
              { label = "Off spec", answer = "os", fn = function() src:Respond(idx, "os") end },
              { label = "Pass", answer = "pass", fn = function() src:Respond(idx, "pass") end },
            })
          elseif item.style == "wm" and preset == "bid" then
            bidding, height = true, ROW_BID_H
            show(r.bid, true)
            r.bid.label:Show()
            -- the lowest bid that counts, and what I have to bid with
            local info = {}
            if tonumber(item.minBid) then info[#info + 1] = string.format(L["Minimum bid: %d"], tonumber(item.minBid)) end
            local mine = myWarmarks(s)
            if mine then info[#info + 1] = string.format(L["You have %s Warmarks"], tostring(mine)) end
            r.bidText = table.concat(info, DOT)
            r.bidInfo:SetText(r.bidText)
            if item.myBid then r.bid:SetText(tostring(item.myBid)) end
            setButtons(r, {
              { label = "Bid", style = "crimson", answer = "ms", fn = function()
                -- a bid under the minimum would not count: say so instead of sending it
                local bid, least = tonumber(r.bid:GetText() or "") or 0, tonumber(item.minBid)
                if least and bid < least then
                  HSQ:Print(string.format(L["Bid at least %d, or choose Off spec or Pass."], least))
                  return
                end
                src:Respond(idx, "ms", { bid = bid })
              end },
              { label = "Off spec", answer = "os", fn = function() src:Respond(idx, "os") end },
              { label = "Pass", answer = "pass", fn = function() src:Respond(idx, "pass") end },
            }, BID_W + 8)
          elseif item.style == "sr" then
            setButtons(r, {
              { label = "Roll (reserved)", style = "crimson", answer = "ms", fn = function() src:Respond(idx, "ms") end },
              { label = "Pass", answer = "pass", fn = function() src:Respond(idx, "pass") end },
            })
          else
            setButtons(r, {
              { label = "Main spec", style = "crimson", answer = "ms", fn = function() src:Respond(idx, "ms") end },
              { label = "Off spec", answer = "os", fn = function() src:Respond(idx, "os") end },
              { label = "Cosmetic", answer = "cosmetic", fn = function() src:Respond(idx, "cosmetic") end },
              { label = "Pass", answer = "pass", fn = function() src:Respond(idx, "pass") end },
            })
          end
        end
        r.state, r.bidding = state, bidding
        -- the countdown, while I can still answer
        r.timerText = (state == "ask" or state == "answered") and setCountdown(r.timer, item) or nil
        show(r.timer, r.timerText ~= nil)
        if r.timerText then
          r.timer:ClearAllPoints()
          r.timer:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 10, bidding and 58 or 42)
          height = height + ROW_TIMER_H
        end
        -- the status line: my answer, and for a council item why nothing rolls
        if item.myResponse and not item.awarded then
          local a = item.myAnswer
          local label = (type(a) == "string" and not Decide.TIER_LABEL[a]) and a or (Decide.TIER_LABEL[item.myResponse] or str(item.myResponse))
          r.answerText = L["You answered: "] .. L[label]
        else
          r.answerText = nil
        end
        r.noRollText = (item.style == "council" and not item.awarded) and L["No roll for this item: the loot council decides"] or nil
        r.answer:SetText(r.answerText or "")
        r.noRoll:SetText(r.noRollText or "")
        -- the rule in one line; what it costs is said before you answer
        local drop = HSQ.Atlas and HSQ.Atlas:DropText(item.link, true)
        local cost = (not bidding and tonumber(item.minBid) and string.format(L["Minimum bid: %d"], tonumber(item.minBid)))
          or (not tonumber(item.minBid) and tonumber(item.price) and string.format(L["Price: %d Warmarks"], tonumber(item.price))) or nil
        r.ruleText = (item.ruleText or styleLabel(item)) .. (cost and (DOT .. cost) or "") .. (drop and (DOT .. drop) or "")
        r.rule:SetText(r.ruleText)
        r.ruleHit.text = r.ruleText
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", self, "TOPLEFT", POP_PAD, -y)
        r:SetHeight(height)
        r:Show()
        y = y + height + ROW_GAP
      end
    end
    self:SetHeight(math.max(y - ROW_GAP, top + ROW_H) + POP_PAD)
    if #list == 0 then self:Hide() end
  end
  -- the bars count down while the pop-up is open
  everyTick(f, function()
    if (f.from or source()):CheckTimers() then return end -- something closed: the pop-up was drawn again
    for _, r in ipairs(f.rows) do
      if r.item and r.timerText then r.timerText = setCountdown(r.timer, r.item) or r.timerText end
    end
  end)
  self.popup = f
  HSQ:On("LOOT_SESSION_CHANGED", function() if f:IsShown() then f:Refresh() end end)
  HSQ:On("ATLAS_NAMES", function() if f:IsShown() then f:Refresh() end end) -- item names arrived
end

function LootFrames:ShowPopup()
  if not self.popup then self:BuildPopup() end
  self.popup:Show()
  self.popup:Raise()
  self.popup:Refresh()
end

-- An item went up. Never a window in a fight (the user, 2026-12-11): a chat
-- line says so once, and the pop-up opens when the fight ends.
function LootFrames:OnItemUp()
  -- raid loot has its own small card (UI/RaidLootRaider.lua)
  if HSQ.RaidLootRaider:OnItemUp() then return "card" end
  if not Settings:Get("lootPopup") then return false end
  if _G.InCombatLockdown ~= nil and _G.InCombatLockdown() then
    if not self.waiting then
      self.waiting = true
      HSQ:Print(L["Loot is up. The loot window opens when your fight ends."])
    end
    return "held"
  end
  self:ShowPopup()
  return true
end

-- The fight is over: the pop-up that waited opens (it closes itself when nothing is up any more).
function LootFrames:AfterFight()
  if not self.waiting then return false end
  self.waiting = false
  if not Settings:Get("lootPopup") then return false end
  self:ShowPopup()
  return true
end

function LootFrames:OnEnable()
  HSQ:On("LOOT_ITEM_UP", function() LootFrames:OnItemUp() end)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function() LootFrames:AfterFight() end)
  HSQ:RegisterSlash("loot", function() LootFrames:ShowSession() end, L["open the loot session window"])
end
