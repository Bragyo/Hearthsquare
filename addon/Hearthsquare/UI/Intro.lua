-- The introduction (docs/INTRO-PLAN.md): one short walk after the welcome, and
-- more chapters to take when the player wants them. A chapter is a list of
-- stops. At each stop the window dims, one real control is lit with the gold
-- ring and a small bubble beside it says what it is for (the spotlight and the
-- bubble are the page helper's: UI/HelpTour.lua). Nothing here acts for the
-- player: a stop only changes which page or window is on show.
--
--   HSQ.Intro:AddChapter({
--     key = "loot", order = 40,            -- evening 10, settings 20, corner 30, loot 40, officers 50, guild 60
--     title = "How loot works",            -- English; shown through L[...]
--     blurb = L["One line for the list of chapters."], minutes = 2,
--     who = function() return true end,    -- nil: everyone
--     stops = {
--       { go = "loot.rules",               -- a help key (Help:GoTo), or a function that shows the right page or window
--         at = "loot.rules.set",           -- a Help:Anchor name (or a function that gives one); nil: the bubble in the middle
--         text = "English",
--         show = function() return true end,  -- nil: always; a stop whose show says no is left out
--         enter = function() end, leave = function() end,
--         missing = L["Shown instead when the control is not on screen."] },  -- without it such a stop is skipped
--     },
--     done = function() end,               -- after the last stop
--   })
--   HSQ.Intro:Start(key)   :Active()   :Stop()   :Taken(key)
--
-- Kept for this character only (HSQ.DB.char.intro): the chapters taken, the
-- stop reached in each, the first steps done. Nothing is sent to the guild.
local _, HSQ = ...
local Intro = HSQ:NewModule("Intro")
local W, L, Help, Util = HSQ.Widgets, HSQ.L, HSQ.Help, HSQ.Util

Intro.FIRST = "evening" -- the chapter that runs after the welcome
Intro.chapters = {}     -- every chapter, in order
Intro.byKey = {}
Intro.active = false    -- a chapter is on screen
Intro.key = nil         -- its key
Intro.stops = {}        -- the stops that can be shown, in order
Intro.index = 0
Intro.current = nil     -- the stop on screen
Intro.window = nil      -- the window it is shown in
Intro.moving = false    -- between two stops (windows may open and close)
Intro.paused = nil      -- { key, index } of a chapter a fight closed
Intro.offering = false  -- the bubble after the fight is on screen
Intro.cardOpen = false  -- the end card or the list of chapters is on screen

local function skinned() return HSQ.Skin and HSQ.Skin:Enabled() end
local function tr(s) return type(s) == "string" and L[s] or "" end
local function can(right) return HSQ.Permissions ~= nil and HSQ.Permissions:Can(right) and true or false end
local function me() return HSQ.Members and HSQ.Members.me end

local function mainShown()
  local MW = HSQ.MainWindow
  return MW ~= nil and MW.frame ~= nil and MW.frame:IsShown() and true or false
end

---------------------------------------------------------------------------
-- Saved state
---------------------------------------------------------------------------
local scratch = {} -- used before saved data is loaded (never in the game)
local function saved()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) ~= "table" then char = scratch end
  local s = char.intro
  if type(s) ~= "table" then s = {}; char.intro = s end
  if type(s.taken) ~= "table" then s.taken = {} end
  if type(s.step) ~= "table" then s.step = {} end
  if type(s.did) ~= "table" then s.did = {} end
  return s
end

local function firstDone()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) == "table" then char.tutorialDone = true end
end

---------------------------------------------------------------------------
-- Chapters
---------------------------------------------------------------------------
function Intro:AddChapter(def)
  if type(def) ~= "table" or type(def.key) ~= "string" or type(def.stops) ~= "table" then return false end
  local old = self.byKey[def.key]
  if old then
    for i, c in ipairs(self.chapters) do
      if c == old then table.remove(self.chapters, i) break end
    end
  end
  self.byKey[def.key] = def
  self.chapters[#self.chapters + 1] = def
  table.sort(self.chapters, function(a, b)
    local oa, ob = tonumber(a.order) or 1000, tonumber(b.order) or 1000
    if oa ~= ob then return oa < ob end
    return a.key < b.key
  end)
  HSQ:Fire("INTRO_CHANGED")
  return true
end

local function meant(def)
  if type(def.who) ~= "function" then return true end
  local ok, v = pcall(def.who)
  return ok and v and true or false
end

-- The chapters meant for this player, in order.
function Intro:Chapters()
  local out = {}
  for _, def in ipairs(self.chapters) do
    if meant(def) then out[#out + 1] = def end
  end
  return out
end

function Intro:Taken(key) return saved().taken[key] == true end

-- The stop reached in a chapter that was not finished (nil: not begun).
function Intro:Step(key)
  local n = saved().step[key]
  return type(n) == "number" and n > 1 and n or nil
end

-- The next chapter not taken: the first one after `after`, else the first of all.
function Intro:NextChapter(after)
  local list, from = self:Chapters(), 0
  for i, def in ipairs(list) do
    if def.key == after then from = i end
  end
  for i = from + 1, #list do
    if not self:Taken(list[i].key) then return list[i] end
  end
  for i = 1, from do
    if not self:Taken(list[i].key) then return list[i] end
  end
  return nil
end

function Intro.Minutes(def)
  local n = math.max(1, math.floor(tonumber(def and def.minutes) or 1))
  return Util.Plural(n, L["1 minute"], L["%d minutes"])
end

---------------------------------------------------------------------------
-- Running a chapter
---------------------------------------------------------------------------
function Intro:Active() return self.active == true end

-- Something of the introduction is on screen (the first-time hint waits for it).
function Intro:Busy() return self.active or self.cardOpen or self.offering end

-- Start a chapter at the stop reached last time (or `from`). Returns true when
-- it is on screen. In a fight it waits and is offered when the fight is over.
function Intro:Start(key, from)
  local def = self.byKey[key]
  local Tour = HSQ.HelpTour
  if not (def and Tour and meant(def)) then return false end
  if InCombatLockdown and InCombatLockdown() then
    if self.active then self:Close() end
    self:HideCard()
    self.paused = { key = key, index = tonumber(from) }
    return false
  end
  -- one thing at a time: a chapter, a page tutorial, the hint and the help panel
  if self.active or self.offering then self:Close() end
  self:HideCard()
  if Tour.active or Tour.offering then Tour:Close() end
  local HP = HSQ.HelpPanel
  if HP then
    if HP.hintMark then HP:EndHint() end
    if HP.open then HP:Close() end
  end
  local stops = {}
  for _, s in ipairs(def.stops) do
    if type(s) == "table" then
      local on = true
      if type(s.show) == "function" then
        local ok, v = pcall(s.show)
        on = ok and v and true or false
      end
      if on then stops[#stops + 1] = s end
    end
  end
  if #stops == 0 then return false end
  local MW = HSQ.MainWindow
  if MW and MW.Show and not mainShown() then MW:Show() end
  self.active, self.key, self.def, self.stops = true, key, def, stops
  self.paused, self.offering, self.current = nil, false, nil
  local start = tonumber(from) or saved().step[key] or 1
  self.index = math.max(1, math.min(#stops, start))
  HSQ:Fire("INTRO_CHANGED")
  self:Show(1)
  return self.active
end

-- Leave the stop on screen (its `leave` closes what its `enter` or `go` opened).
function Intro:Leave()
  local stop = self.current
  self.current = nil
  if stop and type(stop.leave) == "function" then
    local was = self.moving
    self.moving = true
    HSQ.SafeCall(stop.leave)
    self.moving = was
  end
end

-- The chapter stops when the window it is shown in closes.
function Intro:Watch(win)
  if type(win) ~= "table" or rawget(win, "hsqIntroWatch") or not win.HookScript then return end
  rawset(win, "hsqIntroWatch", true)
  win:HookScript("OnHide", function() Intro:WindowClosed(win) end)
end

function Intro:WindowClosed(win)
  if self.active and self.window == win and not self.moving then self:Close() end
end

-- Draw a stop: the spotlight on its control (none: the whole window waits) and the bubble.
function Intro:Paint(frame, to, text)
  local Tour = HSQ.HelpTour
  local MW = HSQ.MainWindow
  local hole, win = Tour:Light(frame, to, function() Intro:Lost() end, MW and MW.frame)
  if not hole then return self:Close() end
  self.window = win
  self:Watch(win)
  saved().step[self.key] = self.index > 1 and self.index or nil
  local last = self.index >= #self.stops
  local buttons = {
    { text = L["Stop here"], style = "quiet", fn = function() Intro:Stop() end },
    { text = last and L["Done"] or L["Next"], style = "crimson", fn = function() Intro:Next() end },
  }
  if self.index > 1 then table.insert(buttons, 2, { text = L["Back"], style = "stone", fn = function() Intro:Back() end }) end
  self.shown = { text = text, lit = frame ~= nil, buttons = buttons } -- what is on screen (the tests read it)
  Tour:Bubble(frame and hole or nil, text, string.format(L["Step %d of %d"], self.index, #self.stops), buttons, win)
end

-- Show the stop at self.index. dir (1 or -1): which way to go on from a stop
-- that has nothing to show here.
function Intro:Show(dir)
  dir = dir == -1 and -1 or 1
  self:Leave()
  for _ = 1, 200 do
    if not self.active then return end
    if #self.stops == 0 then return self:Close() end
    if self.index < 1 then self.index, dir = 1, 1 end
    if self.index > #self.stops then return self:Finish() end
    local stop = self.stops[self.index]
    self.moving = true
    if type(stop.go) == "function" then HSQ.SafeCall(stop.go)
    elseif type(stop.go) == "string" then HSQ.SafeCall(Help.GoTo, Help, stop.go) end
    if type(stop.enter) == "function" then HSQ.SafeCall(stop.enter) end
    self.moving = false
    if not self.active then return end
    self.current = stop
    local name = stop.at
    if type(name) == "function" then
      local ok, v = HSQ.SafeCall(name)
      name = ok and v or false
    end
    local frame, to
    if type(name) == "string" and Help:AnchorVisible(name) then frame, to = Help:AnchorFrame(name) end
    local text
    if frame or stop.at == nil then text = tr(stop.text)
    elseif stop.missing then text = tr(stop.missing) end
    if text then return self:Paint(frame, to, text) end
    -- nothing to show here (the page is empty in this guild): leave it out
    self:Leave()
    table.remove(self.stops, self.index)
    if dir == -1 then self.index = self.index - 1 end
  end
  self:Close()
end

-- The lit control left the screen while its window stayed: say it in the middle.
function Intro:Lost()
  local stop = self.current
  if not (self.active and stop) or self.moving then return end
  self:Paint(nil, nil, tr(stop.missing or stop.text))
end

function Intro:Next()
  if not self.active then return end
  if self.index >= #self.stops then return self:Finish() end
  self.index = self.index + 1
  self:Show(1)
end

function Intro:Back()
  if not self.active or self.index <= 1 then return end
  self.index = self.index - 1
  self:Show(-1)
end

-- Take the chapter off the screen. The stop reached stays saved.
function Intro:Close()
  local was = self.active
  self:Leave()
  self.active, self.window, self.shown = false, nil, nil
  local Tour = HSQ.HelpTour
  if Tour and (was or self.offering) then
    Tour:Unlight()
    Tour:HideBubble()
  end
  self.paused, self.offering = nil, false
  if was then HSQ:Fire("INTRO_CHANGED") end
end

-- "Stop here" (and Esc): the chapter can be picked up again at this stop.
function Intro:Stop()
  if not self.active then return false end
  local key = self.key
  self:Close()
  -- the walk after the welcome was seen and put aside: it does not start by itself again
  if key == self.FIRST then firstDone() end
  return true
end

function Intro:Finish()
  if not self.active then return end
  local key, def = self.key, self.def
  self:Close()
  local s = saved()
  s.taken[key] = true
  s.step[key] = nil
  if key == self.FIRST then firstDone() end
  if def and type(def.done) == "function" then HSQ.SafeCall(def.done) end
  HSQ:Fire("INTRO_CHANGED")
  self:ShowCard(key)
end

-- After a fight: carry on where the chapter stopped, or leave it for later.
function Intro:Continue()
  local p = self.paused
  self.paused, self.offering = nil, false
  if HSQ.HelpTour then HSQ.HelpTour:HideBubble() end
  if p then return self:Start(p.key, p.index) end
  return false
end

function Intro:Forget()
  self.paused, self.offering = nil, false
  if HSQ.HelpTour then HSQ.HelpTour:HideBubble() end
end

-- Esc in the bubble. Returns true when the bubble was the introduction's.
function Intro:Escape()
  if self.active then self:Stop() return true end
  if self.offering then self:Forget() return true end
  return false
end

---------------------------------------------------------------------------
-- The end card and the list of chapters (one small window, in the chosen look)
---------------------------------------------------------------------------
local CARD_W, CARD_ROW, CARD_TOP, CARD_FOOT = 460, 44, 88, 58

local function buildCard()
  local f = CreateFrame("Frame", "HearthsquareIntro", UIParent, "BackdropTemplate")
  f:SetFrameStrata("DIALOG")
  f:SetFrameLevel(200)
  f:SetClampedToScreen(true)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetScript("OnHide", function() Intro.cardOpen = false end)
  table.insert(UISpecialFrames, "HearthsquareIntro") -- Escape closes it
  -- parchment with the gold edge (the game's dialog box only when the Hearthsquare look is off)
  if skinned() then HSQ.Skin:Card(f) else W.DialogBackdrop(f) end
  W.Dim(f) -- the window behind it dims while it is open
  f.head = W.Header(f, "")
  f.head:SetPoint("TOPLEFT", 20, -18)
  f.head:SetPoint("RIGHT", f, "RIGHT", -20, 0)
  f.head:SetWordWrap(false)
  f.sub = W.Text(f, "", "GameFontHighlight")
  f.sub:SetPoint("TOPLEFT", f.head, "BOTTOMLEFT", 0, -6)
  f.sub:SetWidth(CARD_W - 40)
  f.sub:SetWordWrap(true)
  f.sub:SetJustifyV("TOP")
  f.list = W.RichList(f, CARD_ROW)
  f.list.rightWidth = 84
  f.list.wrapLines = true
  f.list:SetPoint("TOPLEFT", 12, -CARD_TOP)
  f.list:SetPoint("RIGHT", f, "RIGHT", -12, 0)
  f.go = W.Button(f, "", 200, function()
    local key = Intro.cardNext
    if key then Intro:Start(key) end
  end, "gold")
  f.go:SetPoint("BOTTOMRIGHT", -18, 16)
  f.later = W.Button(f, L["Later"], 90, function() Intro:HideCard() end, "quiet")
  f:Hide()
  return f
end

-- The rows of the list of chapters: a tick on those taken, the minutes each takes.
function Intro:ChapterRows(nextDef)
  local tick = (HSQ.Skin and HSQ.Skin:IconPath("check")) or "Interface\\RaidFrame\\ReadyCheck-Ready"
  local steps = (HSQ.HelpPanel and HSQ.HelpPanel.StepsArt and HSQ.HelpPanel.StepsArt()) or "Interface\\Icons\\INV_Misc_Map_01"
  local rows = {}
  for _, def in ipairs(self:Chapters()) do
    local key, taken = def.key, self:Taken(def.key)
    local row = { key = key, taken = taken, icon = taken and tick or steps, selected = def == nextDef, right = Intro.Minutes(def) }
    row.title = tr(def.title)
    row.line = tr(def.blurb)
    row.onClick = function() Intro:Start(key) end
    rows[#rows + 1] = row
  end
  return rows
end

-- ended: the chapter just finished (the end card); nil: the list of chapters.
function Intro:ShowCard(ended)
  local f = self.card
  if not f then f = buildCard(); self.card = f end
  local done = ended and self.byKey[ended]
  local nextDef = self:NextChapter(ended)
  local rows = self:ChapterRows(nextDef)
  self.cardRows, self.cardFor, self.cardNext = rows, ended, nextDef and nextDef.key or nil
  if done then
    f.head:SetText(string.format(L["Done: %s"], tr(done.title)))
    f.sub:SetText(nextDef and L["There is more when you want it. Every walk is short, and you can stop at any stop."]
      or L["That was the last one. You know your way around now."])
  else
    f.head:SetText(L["The introduction"])
    f.sub:SetText(L["Short walks through Hearthsquare. Take them in any order, and stop whenever you like."])
  end
  f.list:SetHeight(#rows * CARD_ROW + 2)
  f.list:SetData(rows)
  f:SetSize(CARD_W, CARD_TOP + #rows * CARD_ROW + 2 + CARD_FOOT)
  f.later:ClearAllPoints()
  if nextDef then
    local label = string.format(L["Go on: %s, %s"], tr(nextDef.title), Intro.Minutes(nextDef))
    f.go:SetText(label)
    f.go:SetWidth(math.max(160, math.min(CARD_W - 150, Util.Chars(label) * 7 + 30)))
    f.go:Show()
    f.later:SetText(L["Later"])
    f.later:SetPoint("RIGHT", f.go, "LEFT", -8, 0)
  else
    f.go:Hide()
    f.later:SetText(L["Close"])
    f.later:SetPoint("BOTTOMRIGHT", -18, 16)
  end
  local MW = HSQ.MainWindow
  f:ClearAllPoints()
  f:SetPoint("CENTER", (mainShown() and MW.frame) or UIParent, "CENTER", 0, 0)
  f:Show()
  self.cardOpen = true
  return f
end

function Intro:HideCard()
  if self.card then self.card:Hide() end
  self.cardOpen = false
end

-- The list of chapters (/hsq tutorial, Settings, Help, the list of all help).
function Intro:ShowList()
  if self.active or self.offering then self:Close() end
  local Tour, HP = HSQ.HelpTour, HSQ.HelpPanel
  if Tour and (Tour.active or Tour.offering) then Tour:Close() end
  if HP and HP.hintMark then HP:EndHint() end
  return self:ShowCard(nil)
end

---------------------------------------------------------------------------
-- First steps (the card on the Hub draws this: UI/HubView.lua)
---------------------------------------------------------------------------
-- An upcoming event holds my answer.
local function signedUp()
  local Events, Ledger, name = HSQ.Events, HSQ.Ledger, me()
  if not (Events and Ledger and name) then return false end
  local soon = {}
  for _, ev in ipairs(Events:Upcoming()) do soon[ev.id] = true end
  if next(soon) == nil then return false end
  for _, e in ipairs(Ledger:Entries("signup")) do
    local d = e.d
    if type(d) == "table" and d.name == name and soon[d.event] then return true end
  end
  return false
end

-- My page says something about me.
local function pageFilled()
  local page = HSQ.DB and HSQ.DB.char and HSQ.DB.char.page
  if type(page) ~= "table" then return false end
  if type(page.bio) == "string" and Util.Trim(page.bio) ~= "" then return true end
  return type(page.pronouns) == "string" and Util.Trim(page.pronouns) ~= ""
end

function Intro:Did(key)
  local s = saved()
  if s.did[key] then return end
  s.did[key] = true
  HSQ:Fire("INTRO_CHANGED")
end

-- The things to do, each { key, title, line, done, go }. A step is ticked by
-- what is really so (an answer to an event, words on my page) or by what I
-- really did (a line in guild chat, a look at the officers' list).
function Intro:Steps()
  local s = saved()
  local out = {}
  -- owner: the module the step leans on. While its feature is switched off
  -- (Core/Features.lua) the step could never tick, so it is left out.
  local function add(key, owner, title, line, check, go)
    local asleep = owner and HSQ.asleep and HSQ.asleep[owner]
    if asleep and not s.did[key] then return end
    if not s.did[key] and check then
      local ok, v = pcall(check)
      if ok and v then s.did[key] = true end
    end
    out[#out + 1] = { key = key, title = title, line = line, done = s.did[key] == true, go = go }
  end
  add("hello", "Chat", L["Say hello in guild chat"], L["Ticks itself when you write a line in guild chat."], nil,
    function() Help:GoTo("tavern.guild") end)
  add("signup", "Events", L["Sign up for an event"], L["Ticks itself when you answer an event in the War Room."], signedUp,
    function() Help:GoTo("warroom.events") end)
  add("page", "Pages", L["Fill in your page"], L["Ticks itself when your page says a few words about you."], pageFilled, function()
    local name = me()
    if HSQ.SocialPage and name then HSQ.SocialPage:Show(name) end
  end)
  if can("officer.view") then
    add("todo", nil, L["Look at the officers' To do list"], L["Ticks itself when you open To do in the Officers' Quarters."], nil,
      function() Help:GoTo("officers.dash") end)
  end
  return out
end

-- What the First steps card shows, or nil when it is closed or all is done:
-- { steps = Intro:Steps(), chapters = { { key, title, minutes, resume, first } } }.
function Intro:FirstSteps()
  local s = saved()
  if s.closed then return nil end
  local steps = self:Steps()
  local left = 0
  for _, st in ipairs(steps) do
    if not st.done then left = left + 1 end
  end
  local nextDef = self:NextChapter()
  local chapters = {}
  for _, def in ipairs(self:Chapters()) do
    if not self:Taken(def.key) then
      local row = { key = def.key, minutes = Intro.Minutes(def), resume = self:Step(def.key) ~= nil, first = def == nextDef }
      row.title = tr(def.title)
      chapters[#chapters + 1] = row
    end
  end
  if left == 0 and #chapters == 0 then return nil end
  return { steps = steps, chapters = chapters, left = left }
end

function Intro:CloseSteps()
  saved().closed = true
  HSQ:Fire("INTRO_CHANGED")
end

---------------------------------------------------------------------------
-- Small helpers for the stops
---------------------------------------------------------------------------
local function hideWindow(module)
  return function()
    local m = HSQ[module]
    local f = m and m.frame
    if type(f) == "table" and f.Hide then f:Hide() end
  end
end

local function settings(category, key)
  return function()
    local MW = HSQ.MainWindow
    if MW and MW.OpenSettings then MW:OpenSettings(category, key) end
  end
end

-- One setting's own row when it is on show, else the whole list.
local function settingAt(key)
  return function()
    local name = "setting." .. key
    return Help:AnchorVisible(name) and name or "settings.list"
  end
end

local function myCard()
  local name = me()
  if HSQ.MemberCard and HSQ.MemberCard.ShowCard and name then HSQ.MemberCard:ShowCard(name) end
end

local function hubShown() return HSQ.Settings:Get("homeView") ~= "town" end

-- My own row in the roster, brought into view (a view change only).
local function myRosterRow()
  local tbl = Help:AnchorFrame("records.roster.rows")
  local name = me()
  if type(tbl) ~= "table" or not name then return false end
  local data, rows = rawget(tbl, "data"), rawget(tbl, "rows")
  if type(data) ~= "table" or type(rows) ~= "table" then return false end
  local at
  for i, d in ipairs(data) do
    if type(d) == "table" and d.who == name then at = i break end
  end
  if not at then return false end
  local function find()
    for _, r in ipairs(rows) do
      local d = rawget(r, "data")
      if type(d) == "table" and d.who == name then
        local ok, v = pcall(r.IsVisible, r)
        if ok and v == true then return r end
      end
    end
  end
  local row = find()
  if not row and type(tbl.Refresh) == "function" then
    tbl.offset = math.max(0, at - 3)
    HSQ.SafeCall(tbl.Refresh, tbl)
    row = find()
  end
  if not row then return false end
  Help:Anchor("intro.me", row)
  return "intro.me"
end

-- The "My loot lists" row of the Loot Atlas (its rows are reused as the list scrolls).
local function atlasLists()
  local LB = HSQ.LootBrowser
  local r = Help:AnchorFrame("atlas.lists")
  local d = type(r) == "table" and rawget(r, "data")
  return LB ~= nil and type(d) == "table" and d.name == LB.LISTS and "atlas.lists"
end

-- The search box (or its magnifier in a narrow window) and this page's question mark.
local function findAndHelp()
  local MW, SB = HSQ.MainWindow, HSQ.SearchBox
  local page = MW and MW.current and MW.pages and MW.pages[MW.current]
  local mark = page and page.help
  local box = SB and ((SB.mode == "button" and SB.button) or SB.box)
  if type(box) ~= "table" then box = nil end
  if type(mark) ~= "table" then mark = nil end
  if not (box or mark) then return false end
  Help:Anchor("intro.find", box or mark, box and mark or nil)
  return "intro.find"
end

---------------------------------------------------------------------------
-- 1. Your first evening (everyone, after the welcome)
---------------------------------------------------------------------------
Intro:AddChapter({
  key = "evening", order = 10, minutes = 1,
  title = "Your first evening",
  blurb = L["The Hub, the halls, guild chat, events, loot lists and where help is."],
  stops = {
    { go = "square", at = "hub.cards",
      text = "This is your guild's home. The cards show what is going on tonight.",
      missing = L["This is your guild's home. It shows the painted town now. The Hub button shows cards with what is going on tonight."] },
    { at = "main.menu",
      text = "Every hall is a building in your town. You will use the top ones most. The rest are there when you need them." },
    { go = "tavern.guild", at = "tavern.guild.input",
      text = "Say hello. Guild chat is here, larger and easier to read.",
      missing = L["Guild chat is here, larger and easier to read. You write in the box at the bottom when your rank may talk in guild chat."] },
    { go = "warroom.events",
      at = function() return HSQ.Events ~= nil and #HSQ.Events:Upcoming() > 0 and "events.answers" end,
      text = "This is where you sign up for a raid, with your role. Pick the event on the left, then press your answer.",
      missing = L["Nothing to sign up for here yet. When an officer plans an event in Hearthsquare, you sign up for it here, with your role."] },
    { go = function() if HSQ.LootBrowser then HSQ.LootBrowser:Open() end end,
      at = atlasLists, leave = hideWindow("LootBrowser"),
      show = function() return HSQ.LootBrowser ~= nil end,
      text = "Tell your guild what you hope to get. Loot is shared by rules everyone can read.",
      missing = L["This is the Loot Atlas: everything that drops, place by place. My loot lists, at the top of the left list, holds what you hope to get."] },
    { go = "records.roster", at = myRosterRow,
      text = "This is you. Click any name, anywhere, for that member's card and page.",
      missing = L["This is the roster. Click any name, anywhere, for that member's card and page."] },
    { at = findAndHelp,
      -- this stop says what the first-time hint says, so the hint has had its turn
      enter = function()
        local s = Help:State()
        if not s.hinted then
          s.hinted = true
          if HSQ.HelpPanel and HSQ.HelpPanel.UpdateMarks then HSQ.HelpPanel:UpdateMarks() end
        end
      end,
      text = "Every page has this gold question mark. It says what the page is for and walks you through it. The search box beside it finds anything.",
      missing = L["Every page has a gold question mark at its top right. It says what the page is for and walks you through it. The search box in the title bar finds anything."] },
  },
})

---------------------------------------------------------------------------
-- 2. The settings that matter (nothing is changed for the player)
---------------------------------------------------------------------------
Intro:AddChapter({
  key = "settings", order = 20, minutes = 1,
  title = "The settings that matter",
  blurb = L["What you share, guild data, features, the loot pop-up and the look."],
  stops = {
    { go = settings("privacy"), at = "settings.list",
      text = "These switches decide what your guild sees about you. Whatever is off never leaves your computer. Most players leave them on." },
    { go = settings("general", "guildData"), at = settingAt("guildData"),
      text = "Guild data sets when the guild's records are read in. Most players keep Automatic. On a slow computer choose Light, or Manual with Collect now on the Hub." },
    { go = "features", at = "features.profile",
      text = "A profile switches whole features on or off: Everything, Balanced, Raid night only or Minimal. Most players keep Everything. Single switches are in the list below." },
    { go = settings("loot", "lootPopup"), at = settingAt("lootPopup"),
      text = "The loot pop-up opens when the loot master puts an item up, so you answer with one click. Raiders keep it on. The loot master sets how long you have to answer." },
    { go = settings("notifications", "toasts"), at = "settings.list",
      text = "Small notices and event reminders. Most players keep both on, so a raid they signed up for never slips by." },
    { go = settings("appearance", "theme"), at = "settings.list",
      text = "The look of the whole addon, and the size of its text. Most players keep the Hearthsquare theme and Normal text." },
    { go = settings("all"), at = "settings.search",
      text = "The other groups are in the list on the left. Type a word in this box to find any setting." },
  },
})

---------------------------------------------------------------------------
-- 3. Your own corner
---------------------------------------------------------------------------
Intro:AddChapter({
  key = "corner", order = 30, minutes = 2,
  title = "Your own corner",
  blurb = L["Your card and page, your Hub cards, your loot lists and your private book."],
  stops = {
    { go = myCard, at = "membercard.edit", leave = hideWindow("MemberCard"),
      text = "This is your member card. Edit my card changes your role, spec, main and alts, any time.",
      missing = L["Your member card holds your role, spec, main and alts. Click your own name anywhere to open it."] },
    { go = function()
        local name = me()
        if HSQ.SocialPage and name then HSQ.SocialPage:Show(name) end
      end,
      at = "charpage.edit", leave = hideWindow("SocialPage"),
      show = function() return HSQ.SocialPage ~= nil end,
      text = "This is your page, what guildmates see when they click your name. Edit my page changes its words, its scene and the page frame.",
      missing = L["Your page is what guildmates see when they click your name. Click your own name to open it and edit it."] },
    { go = "square", at = function() return hubShown() and "hub.change" end,
      text = "Choose cards picks what your home page shows, and in what order. Most players start from the set for their role.",
      missing = L["Your home page shows the painted town now. On the Hub, Choose cards picks what the page shows."] },
    { go = function() if HSQ.LootBrowser then HSQ.LootBrowser:Open({ lists = true }) end end,
      at = "atlas.bosses", leave = hideWindow("LootBrowser"),
      show = function() return HSQ.LootBrowser ~= nil end,
      text = "These are your loot lists. Pick a dungeon or raid on the left and add the items you hope for." },
    { go = "warroom.prepared.mine", at = "prep.mine.list",
      text = "My list in Be Prepared says what to bring to a raid. It follows your role, and you can add things of your own.",
      missing = L["Be Prepared lists what to bring to a raid. It is not on show right now."] },
    { go = "friends.people", at = "friends.people.list",
      show = function() return HSQ.People ~= nil end,
      text = "People I've Met is your private book of players. It is kept on your computer. Nobody else sees it.",
      missing = L["People I've Met is your private book of players. It is switched off right now. Features switches it on."] },
  },
})

---------------------------------------------------------------------------
-- 5. Officer tools (each stop only with the right for it)
---------------------------------------------------------------------------
Intro:AddChapter({
  key = "officers", order = 50, minutes = 2,
  title = "Officer tools",
  blurb = L["To do, trials, invites, alt claims, notes, news, events and Readiness."],
  who = function() return can("officer.view") end,
  stops = {
    { go = "officers.dash", at = "officers.dash.cards",
      text = "This is your To do list: what waits for an officer, each with its buttons. Look here first on a raid day." },
    { go = "officers.trials", at = "officers.trials.details",
      show = function() return can("members.manage") end,
      text = "A trial ends with your word: Passed, Did not pass, or Extend one week. Pick the trial in the list first." },
    { go = "officers.actions", at = "officers.actions.invite",
      show = function() return can("members.manage") end,
      text = "The invite helper writes the invite for a name you type. You press Enter yourself, so nothing is sent by accident." },
    { go = "officers.dash", at = "officers.dash.alts",
      show = function() return can("members.manage") end,
      text = "Alt claims wait here. Confirm when the alt is really theirs, Refuse when it is not.",
      missing = L["No alt claims wait right now. When a member names a main, you confirm or refuse it on this page."] },
    { go = myCard, at = "membercard.notes", leave = hideWindow("MemberCard"),
      show = function() return HSQ.Officer ~= nil and HSQ.Officer:CanEditOfficerNote() end,
      text = "Every member card has the notes. The Edit button beside the officer note is for the ranks the game lets write it." },
    { go = "townhall.news", at = "townhall.news.new",
      show = function() return can("news.post") end,
      text = "New post writes news for the whole guild. Keep it short. Members see it on their Hub." },
    { go = "warroom.events", at = "events.new",
      show = function() return can("events.manage") end,
      text = "New event puts a raid on the calendar. Members sign up for it with their role." },
    { go = "warroom.readiness", at = "readiness.post",
      show = function() return can("events.manage") end,
      text = "Readiness shows who is ready for the raid. Post who is not ready tells the raid in one line.",
      missing = L["Readiness shows who is ready for a raid. With an event planned, you can post who is not."] },
  },
})

---------------------------------------------------------------------------
-- 6. Your guild (the Guild Master)
---------------------------------------------------------------------------
Intro:AddChapter({
  key = "guild", order = 60, minutes = 2,
  title = "Your guild",
  blurb = L["The town, ranks and rights, loot rules per team, Crowns and the setup."],
  who = function() return can("rights.edit") end,
  stops = {
    { go = "townhall.town", at = "townhall.town.list",
      text = "Your guild's town is chosen here. Pick one, then press Make this our town. Every member's window follows." },
    { go = "rights", at = "rights.grid",
      text = "Each row is a right, each column a rank. Tick what a rank may do, then save. Most guilds give officers everything but this page." },
    { go = "warroom.teams", at = "teams.loot",
      text = "Every raid team has its own loot rules. Pick the team on the left, choose the rules here, then save the team." },
    { go = "treasury.economy", at = "treasury.economy.rules",
      text = "Earning rules say what earns Crowns in your guild. Change automatic earning sets the numbers." },
    { text = "To answer the setup questions again, type /hsq setup. Everything it sets can also be changed on the pages you just saw." },
  },
})

---------------------------------------------------------------------------
-- Settings, Help: the list of chapters
---------------------------------------------------------------------------
HSQ.Settings:Define({
  key = "helpIntro", category = "help", type = "button",
  label = "The introduction",
  help = "Short walks through Hearthsquare: your first evening, the settings that matter, your own corner and more.",
  run = function() Intro:ShowList() end,
})

---------------------------------------------------------------------------
function Intro:OnEnable()
  -- a fight closes the chapter; afterwards it offers to go on
  HSQ:OnWoW("PLAYER_REGEN_DISABLED", function()
    if self.active then
      local key, at = self.key, self.index
      self:Close()
      self.paused = { key = key, index = at }
    elseif self.offering then
      local p = self.paused
      self:Forget()
      self.paused = p
    end
  end)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function()
    if not self.paused then return end
    local Tour = HSQ.HelpTour
    -- with the window closed there is nothing to offer: the stop reached is saved
    if not (Tour and mainShown()) then self.paused = nil return end
    self.offering = true
    Tour:Bubble(nil, L["The fight is over."], nil, {
      { text = L["Close"], style = "quiet", fn = function() Intro:Forget() end },
      { text = L["Go on with the introduction"], style = "crimson", fn = function() Intro:Continue() end },
    })
  end)

  -- First steps tick themselves. Guild chat is heard through the chat
  -- module's own notice, never from the game: with the chat feature off
  -- nobody asks the game for guild chat at all.
  HSQ:On("CHAT_ADDED", function(channel)
    if channel ~= "GUILD" or saved().did.hello or not HSQ.Chat then return end
    local list = HSQ.Chat:Messages("GUILD")
    local last, name = list and list[#list], me()
    if last and name and last.n == name then Intro:Did("hello") end
  end)
  HSQ:On("PAGE_UPDATED", function()
    if not saved().did.page and pageFilled() then Intro:Did("page") end
  end)
  HSQ:On("HELP_KEY_CHANGED", function(key)
    -- my own look at the list, not a stop of the walk
    if key == "officers.dash" and not self.active and can("officer.view") then Intro:Did("todo") end
  end)

  -- opening help in the middle of a chapter is "Stop here"
  local HP = HSQ.HelpPanel
  if HP and hooksecurefunc then
    local function stop() if Intro.active and not Intro.moving then Intro:Stop() end end
    if HP.Open then hooksecurefunc(HP, "Open", stop) end
    if HP.OpenIndex then hooksecurefunc(HP, "OpenIndex", stop) end
  end
end
