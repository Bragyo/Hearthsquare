-- The roll line (docs/ROLLS-PLAN.md, "The new design", the user, 2026-12-14):
-- who rolled what, in one small line on the game's own loot roll cards, and the
-- result when an item is won. Built 2026-12-14, for everybody since 2.0.1.
--
-- Rules this file keeps:
--   * The game's cards stay as the game made them: their place, their size,
--     their buttons and their clock. A frame of ours hangs on each card, so it
--     comes and goes with the card and moves with it. Of the card only its
--     `rollID` is read. No script of the game is hooked, nothing is written to
--     a frame of the game, nothing here can roll.
--   * The mouse goes through everything here: names and results answer to the
--     pointer, never to a click.
--   * It shows in a fight as the game's cards do (the user's own exception to
--     "pop-ups only outside of combat", for loot rolls only).
--   * One error switches the line off for the session. The game's cards do not
--     notice.
--
-- The data is Loot/Rolls.lua (Rolls:Watch). Parts:
--   1. what is said: the names in their seats, a name with its symbol and number
--   2. the line: one box, under a card, beside it, or under the game's "You won!"
--   3. the results: a thin line, or a small card with all names
local _, HSQ = ...
local RollLine = HSQ:NewModule("RollLine")
local Rolls, Settings, Util, L = HSQ.Rolls, HSQ.Settings, HSQ.Util, HSQ.L

Settings:Define({
  key = "rollLine", category = "loot", default = true,
  label = "Names on the loot roll cards",
  help = "A small line on the game's own loot roll cards: everybody in your party, with the two dice for Need, the coin for Greed or a red X for Pass, and the number they rolled.",
})
Settings:Define({
  key = "rollLinePlace", category = "loot", type = "choice", default = "under",
  label = "Roll cards: where the names stand",
  help = "Under the card: two short rows inside the card's frame. Beside the card: one name under the other, a little easier to read and a third wider.",
  choices = { { value = "under", label = "Under the card" }, { value = "side", label = "Beside the card" } },
})
Settings:Define({
  key = "rollResults", category = "loot", type = "choice", default = "thin",
  label = "Who won: how it shows",
  help = "What shows for a moment when an item is won. Thin line: the item, the winner and the number; point at it to see everybody. One at a time: a small card with all names; items won together take turns. Up to three: the same small cards under each other.",
  choices = {
    { value = "thin", label = "Thin line" }, { value = "one", label = "One at a time" },
    { value = "three", label = "Up to three" }, { value = "off", label = "Off" },
  },
})
Settings:Define({
  key = "rollResultsFor", category = "loot", type = "choice", default = "all",
  label = "Who won: for which items",
  help = "Every item the group rolled on, only the items you rolled Need or Greed on, or only blue items and better.",
  choices = {
    { value = "all", label = "Every item" }, { value = "mine", label = "Items I rolled on" },
    { value = "blue", label = "Blue and better" },
  },
})
Settings:Define({
  key = "rollResultsPlace", category = "loot", type = "choice", default = "top",
  label = "Who won: where it shows",
  help = "At the top middle of the screen, or at the right side.",
  choices = { { value = "top", label = "Top middle" }, { value = "right", label = "Right side" } },
})
Settings:Define({
  key = "rollResultsTime", category = "loot", type = "range", min = 3, max = 15, step = 1, default = 8,
  label = "Who won: seconds on screen",
  help = "How long a result stays. A new item takes its place sooner.",
})
Settings:Define({
  key = "rollResultsFight", category = "loot", default = true,
  label = "Who won: also in a fight",
  help = "Shows results at once, as the game does. Switched off, results from a fight wait until it is over.",
})
Settings:Define({
  key = "rollLineRaid", category = "loot", default = true,
  label = "Loot roll names in raids",
  help = "In a raid the line has no room for names: it shows how many chose Need, Greed and Pass, and the best roll. Switched off, raids show nothing new.",
})

RollLine.STEP = 3        -- "One at a time": seconds each result has when more wait
RollLine.ROWS = 3        -- results on screen at once (the other two forms)
RollLine.QUEUE = 10      -- results that wait for their turn at most (the oldest goes first)
RollLine.FADE = 0.6
RollLine.TOP = 56        -- from the top of the screen to the first result
RollLine.BLUE = 3        -- "blue and better"
RollLine.TIP_MAX = 25    -- names in a tooltip at most

-- The game's own symbols (checked on WoW: Forever).
local SYMBOL = {
  need = "lootroll-icon-need", greed = "lootroll-icon-greed",
  pass = "common-icon-redx", transmog = "lootroll-icon-transmog",
}
RollLine.SYMBOL = SYMBOL

local off = false        -- an error: off for this session

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function plain(v, kind)
  if v == nil or Util.IsSecret(v) or type(v) ~= kind then return nil end
  return v
end

local function show(frame, on)
  on = on and true or false
  frame.on = on
  frame:SetShown(on)
end

-- Everything that draws runs through this: one error ends the line for the session.
local function guard(fn)
  return function(...)
    if off then return end
    local ok, err = pcall(fn, ...)
    if not ok then RollLine:SwitchOff(err) end
  end
end

local function inRaid() return type(_G.IsInRaid) == "function" and _G.IsInRaid() and true or false end

local function qualityColor(q)
  local c = q and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[q]
  if type(c) == "table" and type(c.r) == "number" then return c.r, c.g, c.b end
  return 0.62, 0.62, 0.62
end

---------------------------------------------------------------------------
-- 1. What is said
---------------------------------------------------------------------------
-- The people of a roll in their seats: me first, then the party, the order the
-- party had when the item dropped. The loot history sorts its people anew with
-- every roll; on the card a name never moves.
function RollLine.People(roll)
  local out, used = {}, {}
  local function take(fits)
    for i, line in ipairs(roll.lines) do
      if not used[i] and fits(line) then used[i] = true; return line end
    end
  end
  local win = roll.winner
  local function add(name, class, me, line)
    local won = line ~= nil and line.win or false
    if not won and win then won = (me and win.me) or (not me and name ~= nil and win.name == name) or false end
    out[#out + 1] = { name = name, class = class, me = me, state = line and line.state or "wait", roll = line and line.roll, win = won }
  end
  for _, seat in ipairs(roll.seats or {}) do
    local line = take(function(l) return seat.me and l.me or (not seat.me and not l.me and l.name ~= nil and l.name == seat.name) end)
      or (not seat.me and take(function(l) return not l.me and l.name ~= nil and l.name == Util.FirstName(seat.name) end))
      or nil
    add(seat.name, seat.class or (line and line.class), seat.me, line)
  end
  for i, line in ipairs(roll.lines) do
    if not used[i] then add(line.name, line.class, line.me, line) end
  end
  return out
end

-- Short names for the small line: the first name, and where two share it the
-- surname's first letter with it ("Neo A.", "Neo S.").
function RollLine.ShortNames(people)
  local n = {}
  for _, p in ipairs(people) do
    local first = Util.FirstName(p.name)
    if first then n[first] = (n[first] or 0) + 1 end
  end
  for _, p in ipairs(people) do
    local first, last = Util.FirstName(p.name), Util.Surname(p.name)
    if first and n[first] > 1 and last then
      p.short = first .. " " .. (last:match("^[%z\1-\127\194-\244][\128-\191]*") or "") .. "."
    else
      p.short = first or L["Party member"]
    end
  end
  return people
end

-- More people than the line has room for: counts and the best roll.
function RollLine.Crowd(roll)
  return roll.crowd or inRaid() or #roll.lines > Rolls.PARTY_MAX
end

local function symbol(state, size, dim)
  local atlas = SYMBOL[state]
  if not atlas then return "" end
  return ("|A:%s:%d:%d%s|a"):format(atlas, size, size, dim and ":0:0:150:150:150" or "")
end

-- fixed color: the winner, everybody else, and a number while the roll runs, on the game's own dark card
local GREEN, GREY, WHITE = "|cff3dff3d", "|cff8b8b8b", "|cffffffff"

local function classColor(class)
  local MC = HSQ.MemberCard
  return MC and MC.ClassColor and MC.ClassColor(class) or WHITE
end

-- One person: the name, the symbol of the choice, the number. While the roll
-- runs the name has its class color; once it is decided the winner is green
-- and everybody else grey, with the same symbols and numbers.
function RollLine.Say(p, decided, size, full)
  size = size or 11
  local tone = decided and (p.win and GREEN or GREY) or classColor(p.class)
  local text = tone .. ((full and p.name) or p.short or p.name or L["Party member"]) .. "|r"
  if SYMBOL[p.state] then text = text .. " " .. symbol(p.state, size, decided and not p.win) end
  if p.roll then text = text .. " " .. (decided and tone or WHITE) .. p.roll .. "|r" end
  return text
end

local COUNTED = { "need", "greed", "transmog", "pass" }
function RollLine.Counts(roll, decided)
  local parts = {}
  for _, what in ipairs(COUNTED) do
    local n = roll.counts and roll.counts[what] or 0
    if n > 0 then parts[#parts + 1] = symbol(what, 12, decided) .. " " .. (decided and GREY or WHITE) .. n .. "|r" end
  end
  return table.concat(parts, "   ")
end

-- The best roll so far, or the winner.
function RollLine.Best(roll, decided)
  local best = decided and roll.winner or (not decided and roll.leader) or nil
  if not best then
    if decided then return "" end
    for _, line in ipairs(roll.lines) do
      if line.roll and (not best or (line.state == "need" and best.state ~= "need")
        or (line.state == best.state and line.roll > best.roll)) then best = line end
    end
  end
  if not best or not best.name then return "" end
  local p = { name = best.name, short = Util.FirstName(best.name), class = best.class, state = best.state, roll = best.roll, win = decided }
  local text = RollLine.Say(p, decided, 12)
  return decided and text or L["Best: %s"]:format(text)
end

local function decided(roll) return roll.over and (roll.winner ~= nil or roll.allPassed) and true or false end
RollLine.Decided = decided

-- Everybody's choice in full, for the tooltip: { left, right } rows, the winner
-- first, then Need, Greed and Pass, high numbers first.
local RANK = { need = 1, greed = 2, transmog = 2, pass = 3, wait = 4 }
function RollLine.TipRows(roll)
  local people, over = RollLine.People(roll), decided(roll)
  for i, p in ipairs(people) do p.at = i end
  table.sort(people, function(a, b)
    if a.win ~= b.win then return a.win end
    local x, y = RANK[a.state] or 5, RANK[b.state] or 5
    if x ~= y then return x < y end
    if (a.roll or 0) ~= (b.roll or 0) then return (a.roll or 0) > (b.roll or 0) end
    return a.at < b.at
  end)
  local rows = {}
  for i, p in ipairs(people) do
    if i > RollLine.TIP_MAX then rows[#rows + 1] = { L["and %d more"]:format(#people - RollLine.TIP_MAX), "" }; break end
    local right = SYMBOL[p.state] and (symbol(p.state, 14) .. (p.roll and (" " .. p.roll) or "")) or L["Waiting"]
    rows[#rows + 1] = { ((over and p.win) and GREEN or classColor(p.class)) .. (p.name or L["Party member"]) .. "|r", right }
  end
  if over and roll.allPassed then rows[#rows + 1] = { L["Everyone passed"], "" } end
  return rows
end

---------------------------------------------------------------------------
-- 2. The line
---------------------------------------------------------------------------
-- The frame is cut from the game's own card art, so the line looks like a part
-- of the card: the metal edge (286 by 76 on the sheet) and the plain dark
-- ground. The sheet is 1024 by 256.
local SHEET = "Interface\\LootFrame\\LootToast"
local EDGE_X, EDGE_Y, EDGE_W, EDGE_H = 1, 112, 286, 76
local function cut(tex, x, y, w, h) tex:SetTexCoord(x / 1024, (x + w) / 1024, y / 256, (y + h) / 256) end

-- open: the side that joins the card ("top" or "left"), or nil for a whole
-- frame. scale: how thick the edge is (1 = as on the game's card).
local function edge(f, open, scale)
  local c = 10 * (scale or 1)
  local parts = {}
  local function part(x, y, w, h)
    local t = f:CreateTexture(nil, "BORDER")
    t:SetTexture(SHEET)
    cut(t, EDGE_X + x, EDGE_Y + y, w, h)
    parts[#parts + 1] = t
    return t
  end
  local top, left = open ~= "top", open ~= "left"
  if top and left then local t = part(0, 0, 10, 10); t:SetSize(c, c); t:SetPoint("TOPLEFT") end
  if top then local t = part(EDGE_W - 10, 0, 10, 10); t:SetSize(c, c); t:SetPoint("TOPRIGHT") end
  if left then local t = part(0, EDGE_H - 10, 10, 10); t:SetSize(c, c); t:SetPoint("BOTTOMLEFT") end
  do local t = part(EDGE_W - 10, EDGE_H - 10, 10, 10); t:SetSize(c, c); t:SetPoint("BOTTOMRIGHT") end
  if top then
    local t = part(20, 0, 240, 10)
    t:SetHeight(c); t:SetPoint("TOPLEFT", left and c or 0, 0); t:SetPoint("TOPRIGHT", -c, 0)
  end
  do
    local t = part(20, EDGE_H - 10, 240, 10)
    t:SetHeight(c); t:SetPoint("BOTTOMLEFT", left and c or 0, 0); t:SetPoint("BOTTOMRIGHT", -c, 0)
  end
  if left then
    local t = part(0, 20, 10, 36)
    t:SetWidth(c); t:SetPoint("TOPLEFT", 0, top and -c or 0); t:SetPoint("BOTTOMLEFT", 0, c)
  end
  do
    local t = part(EDGE_W - 10, 20, 10, 36)
    t:SetWidth(c); t:SetPoint("TOPRIGHT", 0, top and -c or 0); t:SetPoint("BOTTOMRIGHT", 0, c)
  end
  f.edges = parts
end

-- The ground: the plain corner of the game's own card background.
local function ground(f, l, t, r, b)
  local g = f:CreateTexture(nil, "BACKGROUND")
  g:SetTexture(SHEET)
  cut(g, 490, 126, 70, 18)
  g:SetPoint("TOPLEFT", l, -t)
  g:SetPoint("BOTTOMRIGHT", -r, b)
  return g
end

local function tint(f, quality)
  local r, g, b = qualityColor(quality)
  for _, t in ipairs(f.edges) do t:SetVertexColor(r, g, b) end
end

-- One text of the line, with the green glow a winner gets behind it.
local GLOW = "Interface\\QuestFrame\\UI-QuestLogTitleHighlight"
local function spot(f, x, y, w, justify)
  local s = { w = w }
  s.glow = f:CreateTexture(nil, "ARTWORK", nil, -1)
  s.glow:SetTexture(GLOW)
  s.glow:SetBlendMode("ADD")
  s.glow:SetVertexColor(0.1, 0.85, 0.1) -- fixed color: the green glow of the winner
  s.glow:SetHeight(15)
  s.glow:Hide()
  s.fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  s.fs:SetJustifyH(justify or "LEFT")
  s.fs:SetWordWrap(false)
  s.fs:SetWidth(w)
  local side = justify == "RIGHT" and "RIGHT" or "LEFT"
  s.fs:SetPoint(side, f, "TOPLEFT", x, -y)
  s.glow:SetPoint(side, f, "TOPLEFT", justify == "RIGHT" and x + 6 or x - 6, -y)
  return s
end

-- Write into a spot. A text wider than its room gets a little smaller, never cut in the middle of a number.
local function say(s, text, glow)
  s.text = text or ""
  s.lit = glow and true or false
  if s.fs.SetTextScale then s.fs:SetTextScale(1) end
  s.fs:SetText(s.text)
  local w = s.fs.GetUnboundedStringWidth and s.fs:GetUnboundedStringWidth()
  w = plain(w, "number") or s.w
  if w > s.w and s.fs.SetTextScale then
    s.fs:SetTextScale(math.max(0.7, s.w / w))
    w = s.w
  end
  s.glow:SetWidth(math.min(w, s.w) + 12)
  s.glow:SetShown(s.lit)
  return w
end

local function tooltip(self)
  local roll = self.roll
  if not roll then return end
  GameTooltip:SetOwner(self, self.tipAnchor or "ANCHOR_RIGHT")
  local r, g, b = qualityColor(roll.quality)
  GameTooltip:AddLine(roll.name or L["Unknown item"], r, g, b)
  for _, row in ipairs(RollLine.TipRows(roll)) do
    GameTooltip:AddDoubleLine(row[1], row[2], 1, 1, 1, 1, 1, 1)
  end
  GameTooltip:Show()
end

-- The pointer is seen, a click goes through to what is behind.
local function pointable(f)
  f:SetScript("OnEnter", guard(function(self) self.pointed = true; tooltip(self) end))
  f:SetScript("OnLeave", function(self) self.pointed = false; GameTooltip:Hide() end)
  if f.SetMouseMotionEnabled then f:SetMouseMotionEnabled(true) end
  if f.SetMouseClickEnabled then f:SetMouseClickEnabled(false) end
end

-- The names (or a raid's counts) in a box's spots.
local function fill(box, roll)
  box.roll = roll
  local over = decided(roll)
  local crowd = RollLine.Crowd(roll)
  local people = not crowd and RollLine.ShortNames(RollLine.People(roll)) or {}
  for i, s in ipairs(box.spots) do
    local p = people[i]
    say(s, p and RollLine.Say(p, over) or "", p and over and p.win)
  end
  box.crowd = crowd
  if crowd then
    local counts = RollLine.Counts(roll, over)
    if counts == "" and not over then counts = GREY .. L["Nobody has rolled yet."] .. "|r" end
    local best = RollLine.Best(roll, over)
    if over and roll.allPassed then best = GREY .. L["Everyone passed"] .. "|r" end
    say(box.counts, counts)
    say(box.best, best, over and roll.winner ~= nil)
  else
    say(box.counts, ""); say(box.best, "")
  end
  if box.edges then tint(box, roll.quality) end
end

-- A box of one shape. "under": two rows of three under a card (or under the
-- game's "You won!", which is a little narrower). "side": one name per row.
local function makeUnder(parent, width)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(width, 33.5)
  ground(f, 5, 4, 5, 4)
  edge(f, "top")
  f.spots = {}
  local cell = math.floor((width - 17) / 3)
  for i = 1, 6 do f.spots[i] = spot(f, 12 + ((i - 1) % 3) * cell, i <= 3 and 11 or 22, cell - 3) end
  f.counts = spot(f, 12, 16.5, 130)
  f.best = spot(f, width - 10, 16.5, width - 154, "RIGHT")
  pointable(f)
  show(f, false)
  return f
end

local function makeSide(parent)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(140, 76)
  ground(f, 4, 5, 5, 5)
  edge(f, "left")
  f.spots = {}
  for i = 1, 5 do f.spots[i] = spot(f, 11, 14 + (i - 1) * 12, 120) end
  f.counts = spot(f, 11, 26, 120)
  f.best = spot(f, 11, 50, 120)
  pointable(f)
  show(f, false)
  return f
end

-- One frame of ours per card of the game: it is a child of the card, so it
-- shows, moves and goes with it.
local hung = {} -- [card] = our frame on it
RollLine.hung = hung

function RollLine:Hang(card)
  if hung[card] then return hung[card] end
  local h = CreateFrame("Frame", nil, card)
  h:SetAllPoints(card)
  h.card = card
  hung[card] = h
  h:SetScript("OnShow", guard(function(me) RollLine:DrawCard(me) end))
  return h
end

local function wanted()
  return Settings:Get("rollLine") and (not inRaid() or Settings:Get("rollLineRaid"))
end

function RollLine:DrawCard(h)
  local id = plain(h.card.rollID, "number")
  local roll = id and Rolls.open[id] or nil
  if not roll or not wanted() then
    if h.under then show(h.under, false) end
    if h.side then show(h.side, false) end
    return
  end
  local side = Settings:Get("rollLinePlace") == "side"
  local key, other = side and "side" or "under", side and "under" or "side"
  if h[other] then show(h[other], false) end
  local box = h[key]
  if not box then
    if side then
      box = makeSide(h)
      box:SetPoint("TOPLEFT", h, "TOPRIGHT", -5, 4.5)
    else
      box = makeUnder(h, EDGE_W)
      box:SetPoint("TOPLEFT", h, "BOTTOMLEFT", -4.5, 5)
    end
    local level = h.card.GetFrameLevel and plain(h.card:GetFrameLevel(), "number")
    if level then box:SetFrameLevel(level + 3) end
    h[key] = box
  end
  fill(box, roll)
  show(box, true)
end

-- The game's four cards (and, in a try-out, the example cards).
function RollLine:DrawCards()
  for i = 1, 4 do
    local card = _G["GroupLootFrame" .. i]
    if type(card) == "table" and not hung[card] then self:Hang(card) end
  end
  for _, h in pairs(hung) do self:DrawCard(h) end
end

---------------------------------------------------------------------------
-- The game's "You won!": the same line under it
---------------------------------------------------------------------------
local toasts = {} -- [toast of the game] = our frame on it

local function toastsOn()
  local C = _G.C_CVar
  if type(C) ~= "table" or type(C.GetCVarBool) ~= "function" then return true end
  local ok, on = pcall(C.GetCVarBool, "enableLootToasts")
  return not ok or on ~= false
end

-- The "You won!" that is up for this item and has no line yet.
local function toastOf(link)
  local S = _G.LootAlertSystem
  local pool = type(S) == "table" and S.alertFramePool
  if not link or type(pool) ~= "table" or type(pool.EnumerateActive) ~= "function" then return nil end
  for f in pool:EnumerateActive() do
    if type(f) == "table" and plain(f.hyperlink, "string") == link and f:IsShown()
      and not (toasts[f] and toasts[f].box.on) then return f end
  end
end

function RollLine:HangToast(toast, roll)
  local h = toasts[toast]
  if not h then
    h = CreateFrame("Frame", nil, toast)
    h:SetAllPoints(toast)
    h.box = makeUnder(h, 258)
    h.box:SetPoint("TOP", h, "TOP", 0, -79)
    local level = toast.GetFrameLevel and plain(toast:GetFrameLevel(), "number")
    if level then h.box:SetFrameLevel(level + 3) end
    -- the game uses the frame again for its next "You won!": no old names on it
    h:SetScript("OnHide", function(me) show(me.box, false) end)
    toasts[toast] = h
  end
  fill(h.box, roll)
  show(h.box, true)
end
RollLine.toasts = toasts

---------------------------------------------------------------------------
-- 3. The results
---------------------------------------------------------------------------
local rows = {}                         -- the results on screen, the newest first
local queue = {}                        -- "One at a time": who waits for a turn
local held = {}                         -- from a fight, when the player wants none in a fight
local pool = { thin = {}, card = {} }
RollLine.rows, RollLine.queue, RollLine.held = rows, queue, held

local area
local function resultArea()
  if area then return area end
  area = CreateFrame("Frame", nil, UIParent)
  area:SetSize(EDGE_W, 1)
  area:SetFrameStrata("MEDIUM")
  area:SetScript("OnUpdate", guard(function() RollLine:Step() end))
  show(area, false)
  return area
end

local function makeIcon(f, size, x)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(size, size)
  f.icon:SetPoint("LEFT", x, 0)
  f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  f.count = f:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  f.count:SetPoint("BOTTOMRIGHT", f.icon, "BOTTOMRIGHT", 1, 0)
end

local function makeResult(kind)
  local f = CreateFrame("Frame", nil, resultArea())
  f.kind = kind
  f.tipAnchor = "ANCHOR_BOTTOM"
  f.spots = {}
  if kind == "thin" then
    f:SetSize(EDGE_W, 22)
    f.tall = 22
    ground(f, 2, 2, 2, 2)
    edge(f, nil, 0.5)
    makeIcon(f, 15, 4)
    f.name = spot(f, 24, 11, 130)
    f.best = spot(f, EDGE_W - 8, 11, 122, "RIGHT")
  else
    f:SetSize(EDGE_W, 44)
    f.tall = 44
    ground(f, 2, 2, 2, 2)
    edge(f, nil, 0.5)
    makeIcon(f, 32, 6)
    f.name = spot(f, 44, 10.5, 234)
    for i = 1, 6 do f.spots[i] = spot(f, 44 + ((i - 1) % 3) * 79, i <= 3 and 22.5 or 33.5, 76) end
    f.counts = spot(f, 44, 28, 110)
    f.best = spot(f, EDGE_W - 8, 28, 120, "RIGHT")
  end
  pointable(f)
  show(f, false)
  return f
end

local function drawResult(f, roll)
  f.icon:SetTexture(roll.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
  f.count:SetText((roll.count or 1) > 1 and tostring(roll.count) or "")
  local r, g, b = qualityColor(roll.quality)
  f.name.fs:SetTextColor(r, g, b)
  if f.kind == "thin" then
    f.roll = roll
    local best = roll.winner and RollLine.Best(roll, true) or (GREY .. L["Everyone passed"] .. "|r " .. symbol("pass", 11, true))
    say(f.best, best, roll.winner ~= nil)
    tint(f, roll.quality)
  else
    fill(f, roll)
  end
  say(f.name, roll.name or L["Unknown item"])
end

local function layout()
  local a = resultArea()
  a:ClearAllPoints()
  if Settings:Get("rollResultsPlace") == "right" then
    a:SetPoint("RIGHT", UIParent, "RIGHT", -70, 60)
  else
    -- under Hearthsquare's own notices, when some are up
    local N = HSQ.Notify
    local below = N and N.Below and N:Below() or 0
    RollLine.at = math.max(RollLine.TOP, below)
    a:SetPoint("TOP", UIParent, "TOP", 0, -RollLine.at)
  end
  local y = 0
  for _, f in ipairs(rows) do
    f:ClearAllPoints()
    f:SetPoint("TOP", a, "TOP", 0, -y)
    y = y + f.tall + 3
  end
  show(a, #rows > 0)
end

local function drop(f)
  for i, x in ipairs(rows) do if x == f then table.remove(rows, i); break end end
  if f.pointed then f.pointed = false; GameTooltip:Hide() end
  f.roll = nil
  show(f, false)
  pool[f.kind][#pool[f.kind] + 1] = f
end

local function present(roll, kind)
  local f = table.remove(pool[kind]) or makeResult(kind)
  drawResult(f, roll)
  f.born = GetTime()
  f:SetAlpha(1)
  table.insert(rows, 1, f)
  show(f, true)
  layout()
end

-- A result comes up, in the form the player chose.
function RollLine:Push(roll)
  local style = Settings:Get("rollResults")
  if style == "off" then return end
  if style == "one" then
    local f = rows[1]
    if f and GetTime() - f.born < RollLine.STEP then
      queue[#queue + 1] = roll
      while #queue > RollLine.QUEUE do table.remove(queue, 1) end
      return
    end
    if f then drop(f) end
    present(roll, "card")
  else
    while #rows >= RollLine.ROWS do drop(rows[#rows]) end
    present(roll, style == "three" and "card" or "thin")
  end
end

-- The clock of the results: the next one in line, the fading, the end. A
-- result under the pointer stays.
function RollLine:Step()
  local now, life, gone = GetTime(), Settings:Get("rollResultsTime"), false
  local first = rows[1]
  if #queue > 0 and (not first or (now - first.born >= RollLine.STEP and not first.pointed)) then
    if first then drop(first) end
    present(table.remove(queue, 1), "card")
    return
  end
  for i = #rows, 1, -1 do
    local f = rows[i]
    local age = now - f.born
    if f.pointed and age > life - 1 then
      f.born = now - life + 1
      f:SetAlpha(1)
    elseif age >= life + RollLine.FADE then
      drop(f)
      gone = true
    else
      f:SetAlpha(age > life and 1 - (age - life) / RollLine.FADE or 1)
    end
  end
  if gone then layout() end
end

function RollLine:ClearResults()
  for i = #rows, 1, -1 do drop(rows[i]) end
  while #queue > 0 do table.remove(queue) end
  while #held > 0 do table.remove(held) end
  if area then layout() end
end

-- Does the player want a result for this item?
function RollLine.Wants(roll)
  if Settings:Get("rollResults") == "off" then return false end
  if RollLine.Crowd(roll) and not Settings:Get("rollLineRaid") then return false end
  local which = Settings:Get("rollResultsFor")
  if which == "mine" then return roll.mine ~= nil and roll.mine ~= "pass" end
  if which == "blue" then return (roll.quality or 0) >= RollLine.BLUE end
  return true
end

local function showOrHold(roll)
  if not RollLine.Wants(roll) then return end
  if not Settings:Get("rollResultsFight") and Rolls.InFight() then
    held[#held + 1] = roll
    while #held > RollLine.QUEUE do table.remove(held, 1) end
    return
  end
  RollLine:Push(roll)
end

-- An item is decided. When I won it the game shows its own "You won!": that one
-- gets the line, and no second result comes up for the same item. The game may
-- be a moment later than the loot history, so it is looked for a few times.
local LOOKS = { 0.1, 0.5, 1 }
function RollLine:Result(roll)
  local mine = roll.winner and roll.winner.me and not roll.example and toastsOn()
  if not mine or not _G.LootAlertSystem then return showOrHold(roll) end
  local function look(n)
    local toast = toastOf(roll.link)
    if toast and wanted() then
      self:HangToast(toast, roll)
    elseif toast then
      return -- the game says it, and the line is switched off
    elseif LOOKS[n + 1] then
      C_Timer.After(LOOKS[n + 1] - LOOKS[n], guard(function() look(n + 1) end))
    else
      showOrHold(roll)
    end
  end
  C_Timer.After(LOOKS[1], guard(function() look(1) end))
end

---------------------------------------------------------------------------
-- On, off, and what changes
---------------------------------------------------------------------------
function RollLine:Update()
  for _, roll in ipairs(Rolls:Watched()) do
    if not roll.told and decided(roll) then
      roll.told = true
      self:Result(roll)
    end
  end
  self:DrawCards()
  for _, f in ipairs(rows) do if f.roll then drawResult(f, f.roll) end end
  for _, h in pairs(toasts) do if h.box.on and h.box.roll then fill(h.box, h.box.roll) end end
end

local function hideAll()
  for _, h in pairs(hung) do
    if h.under then show(h.under, false) end
    if h.side then show(h.side, false) end
  end
  for _, h in pairs(toasts) do show(h.box, false) end
end

function RollLine:SwitchOff(err)
  if off then return end
  off = true
  RollLine.off = true
  pcall(Rolls.Watch, Rolls, false)
  pcall(hideAll)
  pcall(function() self:ClearResults() end)
  local h = type(_G.geterrorhandler) == "function" and _G.geterrorhandler()
  if err and type(h) == "function" then pcall(h, err) end
end

-- The rolls are followed while something here wants them.
function RollLine:Apply()
  if off then return end
  Rolls:Watch(Settings:Get("rollLine") or Settings:Get("rollResults") ~= "off")
  self:DrawCards()
end

function RollLine:OnEnable()
  local update = guard(function() RollLine:Update() end)
  HSQ:On("ROLLS_NEW", update)
  HSQ:On("ROLLS_CHANGED", update)
  HSQ:On("ROLLS_MYROLL", update)
  HSQ:On("ROLLS_UNWATCHED", function() pcall(hideAll) end)
  HSQ:On("ROLLS_FIGHT", guard(function(fight)
    if fight then return end
    local list = {}
    while #held > 0 do list[#list + 1] = table.remove(held, 1) end
    for _, roll in ipairs(list) do RollLine:Push(roll) end
  end))
  HSQ:On("NOTIFY_LAYOUT", guard(function() if #rows > 0 then layout() end end))
  HSQ:On("SETTING_CHANGED", guard(function(key)
    if key ~= "*" and not (type(key) == "string" and (key:find("^rollLine") or key:find("^rollResults"))) then return end
    if key == "*" or key == "rollResults" then RollLine:ClearResults() end
    if key == "rollResultsPlace" and #rows > 0 then layout() end
    RollLine:Apply()
  end))
  guard(function() RollLine:Apply() end)()
end

--@dev@
---------------------------------------------------------------------------
-- Development builds only (the release packager removes this block).
-- The try-out: example items, so the line can be seen (and shown to others)
-- without a real drop. Every name is an example. Nothing here touches the game.
--   /hsq rollline          three cards with buttons that work, then the results
--   /hsq rollline raid     the same with a raid's counts
--   /hsq rollline won      three finished rolls at once: only the results
--   /hsq rollline status   what is on
---------------------------------------------------------------------------
local EXAMPLES = {
  { name = "Example Greatsword", icon = "Interface\\Icons\\INV_Sword_04", quality = 4 },
  { name = "Example Ring", icon = "Interface\\Icons\\INV_Jewelry_Ring_03", quality = 3 },
  { name = "Example Cloth", icon = "Interface\\Icons\\INV_Fabric_Linen_01", quality = 2, count = 3 },
}
local PEOPLE = {
  { name = "Rogue", class = "ROGUE", me = true }, { name = "Warrior", class = "WARRIOR" }, { name = "Mage", class = "MAGE" },
  { name = "Druid", class = "DRUID" }, { name = "Priest", class = "PRIEST" },
}
local PICKS = { "need", "greed", "pass", "greed" }
local CARD_W, CARD_H, EXAMPLE_TIME = 277, 67, 25
local nextId, stage = -5000, {}

local function tally(roll)
  local c = { need = 0, greed = 0, pass = 0, transmog = 0, wait = 0 }
  for _, line in ipairs(roll.lines) do c[line.state] = c[line.state] + 1 end
  roll.counts = c
end

local function choose(roll, line, what)
  if line.state ~= "wait" then return end
  line.state = what
  if what ~= "pass" then line.roll = math.random(100) end
  if line.me then roll.mine, roll.closed = what, true end
  tally(roll)
end

local function finish(roll)
  local best
  for _, line in ipairs(roll.lines) do
    if line.roll and (not best or (line.state == "need" and best.state ~= "need")
      or (line.state == best.state and line.roll > best.roll)) then best = line end
  end
  if best then best.win = true; roll.winner = best else roll.allPassed = true end
  Rolls:Finish(roll, true)
end

local function exampleRoll(ex, raid)
  nextId = nextId - 1
  local roll = {
    id = nextId, example = true, crowd = raid or nil, name = ex.name, icon = ex.icon, quality = ex.quality,
    count = ex.count or 1, total = EXAMPLE_TIME, started = GetTime(), lines = {}, seats = {}, src = "history",
  }
  for i = 1, raid and 20 or #PEOPLE do
    local p = PEOPLE[(i - 1) % #PEOPLE + 1]
    roll.lines[i] = { name = i > #PEOPLE and (p.name .. " " .. i) or p.name, class = p.class, me = i == 1, state = "wait" }
    roll.seats[i] = { name = roll.lines[i].name, class = p.class, me = i == 1 }
  end
  tally(roll)
  Rolls.open[roll.id] = roll
  Rolls.order[#Rolls.order + 1] = roll.id
  Rolls:StartTicker()
  return roll
end

-- A card that looks like the game's, with the game's art, at the game's place.
local function exampleCard(i)
  if stage[i] then return stage[i] end
  local c = CreateFrame("Frame", nil, UIParent)
  stage[i] = c
  c:SetSize(CARD_W, CARD_H)
  c:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 245 + (i - 1) * 100)
  c:SetFrameStrata("DIALOG")
  local bg = c:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetTexture(SHEET)
  bg:SetTexCoord(0.28222656, 0.55273438, 0.30859375, 0.57031250)
  c.border = c:CreateTexture(nil, "BORDER")
  c.border:SetTexture(SHEET)
  c.border:SetSize(EDGE_W, EDGE_H)
  c.border:SetPoint("CENTER")
  cut(c.border, EDGE_X, EDGE_Y, EDGE_W, EDGE_H)
  c.icon = c:CreateTexture(nil, "ARTWORK")
  c.icon:SetSize(34, 34)
  c.icon:SetPoint("TOPLEFT", 10, -11)
  c.name = c:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  c.name:SetSize(125, 30)
  c.name:SetPoint("TOPLEFT", 60, -15)
  c.name:SetJustifyH("LEFT")
  c.bar = c:CreateTexture(nil, "ARTWORK")
  c.bar:SetColorTexture(0.9, 0.78, 0.1) -- fixed color: the yellow clock of the game's card
  c.bar:SetPoint("BOTTOMLEFT", 3, 2)
  c.bar:SetHeight(8)
  for what, at in pairs({ need = { 202, -7 }, pass = { 240, -5 }, greed = { 202, -34 } }) do
    local b = CreateFrame("Button", nil, c)
    b:SetSize(32, 32)
    b:SetPoint("TOPLEFT", at[1], at[2])
    b:SetNormalAtlas("lootroll-toast-icon-" .. what .. "-up")
    b:SetPushedAtlas("lootroll-toast-icon-" .. what .. "-down")
    b:SetScript("OnClick", function() RollLine:ExampleClick(c, what) end)
  end
  c:SetScript("OnUpdate", function(me)
    local roll = me.roll
    if roll then me.bar:SetWidth(math.max(1, 190 * Rolls:TimeLeft(roll) / roll.total)) end
  end)
  RollLine:Hang(c)
  return c
end

-- As the game does it: the card goes at once after Greed and Pass, 5 seconds after Need.
function RollLine:ExampleClick(c, what)
  local roll = c.roll
  if not roll or roll.mine then return end
  choose(roll, roll.lines[1], what)
  local function away() if c.roll == roll then c.roll, c.rollID = nil, nil; show(c, false) end end
  if what == "need" then C_Timer.After(5, away) else away() end
  HSQ:Fire("ROLLS_CHANGED")
end

local function exampleStep(roll, c)
  if not Rolls.open[roll.id] or roll.over then return end
  local n = 0
  for _, line in ipairs(roll.lines) do
    if line.state == "wait" and not line.me then
      n = n + 1
      if n <= (#roll.lines > 5 and 4 or 1) then choose(roll, line, PICKS[math.random(#PICKS)]) end
    end
  end
  if n == 0 and (roll.mine or GetTime() - roll.started > 12) then
    if not roll.mine and c then RollLine:ExampleClick(c, "greed") end
    finish(roll)
  else
    C_Timer.After(1.3 + math.random() * 0.6, function() exampleStep(roll, c) end)
  end
  HSQ:Fire("ROLLS_CHANGED")
end

function RollLine:Example(arg)
  if arg == "won" then
    for i, ex in ipairs(EXAMPLES) do
      local roll = exampleRoll(ex)
      for k, line in ipairs(roll.lines) do choose(roll, line, i == 3 and "pass" or PICKS[(k + i) % #PICKS + 1]) end
      finish(roll)
    end
    HSQ:Fire("ROLLS_CHANGED")
    return
  end
  for i, ex in ipairs(EXAMPLES) do
    local c = exampleCard(i)
    local roll = exampleRoll(ex, arg == "raid")
    c.roll, c.rollID = roll, roll.id
    c.icon:SetTexture(ex.icon)
    c.name:SetText(ex.name)
    local r, g, b = qualityColor(ex.quality)
    c.name:SetTextColor(r, g, b)
    c.border:SetVertexColor(r, g, b)
    show(c, true)
    C_Timer.After(1 + i * 0.5, function() exampleStep(roll, c) end)
  end
  HSQ:Fire("ROLLS_CHANGED")
end

HSQ:RegisterSlash("rollline", function(arg)
  if arg == "status" then
    HSQ:Print("roll line: watching=" .. tostring(Rolls.watching) .. " off=" .. tostring(off)
      .. " open=" .. #Rolls.order .. " results=" .. #rows)
    return
  end
  if not Rolls.watching then HSQ:Print("roll line: switched off in the settings (or by an error)"); return end
  RollLine:Example(arg)
end, "dev: try the names on the loot roll cards with example items (raid, won, status)")
--@end-dev@
