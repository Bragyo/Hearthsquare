-- The introduction's chapter 4, "How loot works" (docs/INTRO-PLAN.md), and the
-- card it shows on the way: the ways loot can be shared.
--
-- The chapter is a plain table at HSQ.Practice.CHAPTER, handed to the
-- introduction's engine (UI/Intro.lua) when that is loaded. Its stops only
-- change what is on screen: a page of the Loot Office, the card, or a practice
-- round (Loot/Practice.lua) in one of the two loot windows. Whatever a stop
-- opened is closed again when the walk leaves it, at any stop.
local _, HSQ = ...
local IntroLoot = HSQ:NewModule("IntroLoot")
local W, L, Practice = HSQ.Widgets, HSQ.L, HSQ.Practice

---------------------------------------------------------------------------
-- The ways loot can be shared: every ready-made set of rules with one plain
-- line, and the guild's own marked. A small window over the Loot Office.
---------------------------------------------------------------------------
local WAYS_W, WAY_H, WAYS_TOP, WAYS_FOOT = 560, 54, 40, 34

function IntroLoot:BuildWays()
  local Skin = HSQ.Skin
  local MW = HSQ.MainWindow
  local host = MW and MW.frame or UIParent
  local f = CreateFrame("Frame", "HearthsquareLootWays", host, "BackdropTemplate")
  f:SetPoint("CENTER", host, "CENTER", 0, 0)
  local level = host.GetFrameLevel and host:GetFrameLevel()
  if type(level) == "number" then f:SetFrameLevel(level + 60) end
  f:EnableMouse(true) -- the page under it waits
  W.DialogBackdrop(f)
  table.insert(UISpecialFrames, "HearthsquareLootWays")
  f:Hide()
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)
  local title = W.Header(f, L["The ways loot can be shared"])
  title:SetPoint("TOPLEFT", 16, -14)

  local card = W.Card(f)
  card:SetPoint("TOPLEFT", 12, -WAYS_TOP)
  card:SetPoint("BOTTOMRIGHT", -12, 12)
  local body = card.body
  f.rows = {}
  local function row(i)
    local r = f.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, body)
    r:SetHeight(WAY_H)
    r:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(i - 1) * WAY_H)
    r:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -(i - 1) * WAY_H)
    -- the guild's own set: a gold wash, and "Your guild" at the right
    r.mark = r:CreateTexture(nil, "BACKGROUND")
    r.mark:SetAllPoints()
    r.mark:SetColorTexture(Skin:Role("rowChosen"))
    r.mark:Hide()
    r.tag = W.Text(r, L["Your guild"], "GameFontNormalSmall", "RIGHT")
    r.tag:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -4)
    r.tag:SetTextColor(Skin:Color(r, "accent"))
    r.tag:Hide()
    r.name = W.Text(r, "", "GameFontNormal")
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -4)
    r.name:SetPoint("RIGHT", r.tag, "LEFT", -8, 0)
    r.name:SetWordWrap(false)
    r.name:SetTextColor(Skin:Color(r, "heading"))
    r.line = W.Text(r, "", "GameFontHighlightSmall")
    r.line:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -19)
    r.line:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -19)
    r.line:SetHeight(WAY_H - 26)
    r.line:SetWordWrap(true)
    r.line:SetJustifyV("TOP")
    f.rows[i] = r
    return r
  end
  local foot = W.Text(body, "", "GameFontDisableSmall")
  foot:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 6, 0)
  foot:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -6, 0)
  foot:SetHeight(WAYS_FOOT - 8)
  foot:SetWordWrap(true)
  foot:SetJustifyV("BOTTOM")

  function f:Refresh()
    local ways, custom = Practice:Ways()
    self.ways, self.custom = ways, custom
    for i, way in ipairs(ways) do
      local r = row(i)
      r.way = way
      r.name:SetText(way.name)
      r.line:SetText(way.text)
      r.mark:SetShown(way.own == true)
      r.tag:SetShown(way.own == true)
      r:Show()
    end
    for i = #ways + 1, #self.rows do self.rows[i]:Hide() end
    -- where the choice is made; and the guild's own rules, when it uses none of these
    if custom then
      self.footText = string.format(L["Your guild uses rules of its own: %s. They are in the Loot Office, on the Loot Charter tab."], custom)
    elseif not HSQ.DB:GuildKey() then
      self.footText = L["Outside a guild, a loot session uses soft reserve and rolls."]
    else
      self.footText = L["Officers choose the rules for each raid team in the Loot Office, on the Loot Charter tab."]
    end
    foot:SetText(self.footText)
    self:SetSize(WAYS_W, WAYS_TOP + 2 + #ways * WAY_H + WAYS_FOOT + 10 + 12)
  end

  -- closed with the main window too: it does not come back when that opens again
  f:SetScript("OnHide", function(window)
    IntroLoot.waysOpen = false
    window:Hide()
  end)

  HSQ.Help:Anchor("loot.ways", f)
  self.ways = f
  return f
end

function IntroLoot:ShowWays()
  if not self.ways then self:BuildWays() end
  self.ways:Show()
  self.ways:Refresh()
  self.waysOpen = true
  return self.ways
end

function IntroLoot:HideWays()
  if self.ways then self.ways:Hide() end
  self.waysOpen = false
end

---------------------------------------------------------------------------
-- What the chapter has open. A stop that opens something holds it; the next
-- stop of the same group takes it over (the practice round is not started
-- again between two stops that both show it), and when the walk leaves the
-- last holder it is closed. This works whichever way round the engine calls
-- one stop's leave and the next stop's enter.
---------------------------------------------------------------------------
local held -- { group = "ways" | "raider" | "runner", stop = id, closing = true once left }

local function closeGroup(group)
  if group == "ways" then
    IntroLoot:HideWays()
  elseif Practice:Active() == group then
    Practice:End("left")
  end
end

local function hold(group, id)
  if held and held.group ~= group then closeGroup(held.group) end
  held = { group = group, stop = id }
end

local function release(id)
  local mine = held
  if not mine or mine.stop ~= id then return end -- a later stop already took over
  mine.closing = true
  local function finish()
    if held ~= mine then return end
    held = nil
    closeGroup(mine.group)
  end
  if C_Timer and C_Timer.After then C_Timer.After(0, finish) else finish() end
end

-- What the chapter holds open right now ("ways", "raider", "runner") or nil.
function IntroLoot:Held() return held and held.group or nil end

local function leaving(id) return function() release(id) end end

local function showWays(id)
  return function()
    hold("ways", id)
    IntroLoot:ShowWays()
  end
end

-- The raider's side. given: the item is already given (with the answer I
-- pressed on the stop before, when there was one).
local function raider(id, given)
  return function()
    hold("raider", id)
    local cur = Practice.current
    local mine = cur and cur.side == "raider"
    if given then
      if mine then Practice:Finish() else Practice:Start("raider", { given = true, answer = Practice.lastAnswer }) end
    elseif not mine or cur.done then
      Practice:Start("raider")
    end
  end
end

local function anyGiven(round)
  for _, item in pairs(round.items) do
    if item.awarded then return true end
  end
  return false
end

-- The loot master's side. rush: every pretend answer is in, so there is a
-- suggested winner to point at. open: nothing is given yet (a round with a
-- gift in it starts again), so the suggestion and the time to answer of
-- whichever item is picked are on screen.
local function runner(id, rush, open)
  return function()
    hold("runner", id)
    local cur = Practice.current
    if not (cur and cur.side == "runner") or (open and anyGiven(cur)) then Practice:Start("runner") end
    if rush then Practice:Rush() end
  end
end

local function mayRun() return Practice:MayRun() end

-- Shown in place of a stop's text when its practice window is not there: the
-- round could not start, or it ended (a real session, a raid, a fight).
local NO_PRACTICE = L["The practice round is not open right now. You can open one later with Practice in the Loot Office."]

---------------------------------------------------------------------------
-- The chapter (the seam is in docs/INTRO-PLAN.md). Texts are plain English;
-- the engine shows title and text through L[...].
---------------------------------------------------------------------------
Practice.CHAPTER = {
  key = "loot", order = 40,
  title = "How loot works",
  blurb = L["Your guild's loot rules, a practice round, and the loot master's tools."],
  minutes = 3,
  -- not for a player who switched loot sessions off (Features): the Loot Office is not there
  who = function() return not HSQ.Features or HSQ.Features:On("loot") end,
  stops = {
    -- for everyone
    { id = "rules", go = "loot.how", at = "loot.how.rules",
      text = "These are your guild's loot rules, in plain words. The first rule that fits an item decides who gets it." },
    { id = "ways", go = "loot.how", at = "loot.ways", enter = showWays("ways"), leave = leaving("ways"),
      text = "These are the ways a guild can share loot. The one your guild uses is marked." },
    { id = "own", go = "loot.mine", at = "loot.mine.own",
      text = "Your Warmarks and your place in line are in these tiles. Your reserves for a raid are in the card below." },
    { id = "popup", go = "loot.how", at = "lootpopup.item", enter = raider("popup"), leave = leaving("popup"),
      text = "A practice item is up, and nothing here is real. Press an answer, as you would in a raid.",
      missing = NO_PRACTICE },
    { id = "given", go = "loot.how", at = "lootpopup.item", enter = raider("given", true), leave = leaving("given"),
      text = "The loot master gave the item. This line says who got it and why. Practice in the Loot Office opens this round again.",
      missing = NO_PRACTICE },
    { id = "history", go = "loot.history", at = "loot.history.list",
      text = "Every real award is kept here, with who got it and why. A practice round leaves nothing behind." },
    -- for those who may run loot
    { id = "window", show = mayRun, go = "loot.master", at = "lootsession.answers",
      enter = runner("window"), leave = leaving("window"),
      text = "This is the loot master's window, in practice. Pretend raiders answer over a few seconds. Their answers fill this list.",
      missing = NO_PRACTICE },
    { id = "ahead", show = mayRun, go = "loot.master", at = "lootsession.suggestion",
      enter = runner("ahead", true, true), leave = leaving("ahead"),
      text = "This line names the raider your guild's rules put first, and why. The list below is in that order.",
      missing = NO_PRACTICE },
    { id = "time", show = mayRun, go = "loot.master", at = "lootsession.timer",
      enter = runner("time", true, true), leave = leaving("time"),
      text = "The bar is the time raiders have to answer. Skip closes the item now. Give more time opens it again.",
      missing = NO_PRACTICE },
    { id = "give", show = mayRun, go = "loot.master", at = "lootsession.actions",
      enter = runner("give", true), leave = leaving("give"),
      text = "Award as suggested gives the item to the raider the rules name. To give it to someone else, click their name, then press Give to a player. Undo award takes it back.",
      missing = NO_PRACTICE },
    { id = "change", show = mayRun, go = "loot.charter", at = "loot.charter.bundle",
      text = "Loot rules are changed here, for each raid team. Pick a set to read it, then press Use these rules." },
    { id = "guard", show = mayRun, go = "loot.master", at = "loot.master.start",
      text = "Start session first takes in waiting loot records, so Warmarks and history are current. If your guild data is still behind, it asks: Collect first, or Start anyway." },
  },
}

if HSQ.Intro and HSQ.Intro.AddChapter then HSQ.Intro:AddChapter(Practice.CHAPTER) end
