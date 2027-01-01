-- Raid loot, the master looter's side: one window, "Loot master", with a tab for
-- each thing there is to do: the loot (boss, rolls, check, handing over), the soft
-- reserves, the rules, the loot log and the end of the raid. The pages read
-- Loot/RaidLoot.lua and keep nothing of their own but what is selected.
local _, HSQ = ...
local Win = HSQ:NewModule("RaidLootWindows")
local K, L, Util, RL = HSQ.BlackKit, HSQ.L, HSQ.Util, HSQ.RaidLoot
local Reserves = HSQ.Reserves

local EVENTS = { "RAID_LOOT_CHANGED", "RESERVES_CHANGED", "ATLAS_NAMES" }

local function fight() return _G.InCombatLockdown ~= nil and _G.InCombatLockdown() and true or false end

-- Did it work? If not, the reason stands in the window's bottom line for a while.
local function say(f, ok, why)
  f.note = not ok and why or nil
  f.noteId = (f.noteId or 0) + 1
  local id = f.noteId
  if f.note then
    C_Timer.After(8, function() if f.noteId == id then f.note = nil; if f:IsShown() then f:Refresh() end end end)
  end
  if f:IsShown() then f:Refresh() end
  return ok
end

---------------------------------------------------------------------------
-- The one window: its pages share a place on the screen, and showing one puts
-- the other away (the user, 2026-12-25: never several windows at once).
---------------------------------------------------------------------------
local PAGES = {}

-- The page on screen, or nil.
function Win:Current()
  for _, f in ipairs(PAGES) do if f:IsShown() then return f end end
end

local GO = {
  loot = function() Win:ShowList() end, reserves = function() Win:ShowReserves() end, log = function() Win:ShowLog() end,
  rules = function() HSQ.RaidLootSetup:Open(true) end, hard = function() HSQ.RaidLootHard:Show() end, council = function() HSQ.RaidLootCouncil:ShowPick() end, ending = function() Win:ShowEnd() end,
}
-- Only the tabs there is something behind right now. No loot running: no tabs.
local function tabs()
  local run = RL.run
  if not run then return nil end
  -- (the Loot tab is gold while a winner waits to be chosen)
  local on, out = RL:Active(), { { key = "loot", label = L["Loot"], hot = false } }
  for _, d in ipairs(RL:Drops()) do if d.state == "check" then out[1].hot = true end end
  if on and RL:UsesReserves(run) then out[#out + 1] = { key = "reserves", label = L["Soft reserves"] } end
  if on and RL:UsesCouncil(run) then out[#out + 1] = { key = "council", label = L["Council"] } end
  if on then out[#out + 1] = { key = "hard", label = L["Hard reserves"] } end
  if on and not run.practice then out[#out + 1] = { key = "rules", label = L["Rules"] } end
  out[#out + 1] = { key = "log", label = L["Loot log"] }
  out[#out + 1] = { key = "ending", label = run.practice and L["End practice"] or on and L["End raid"] or L["Tonight's loot"] }
  return out
end
function Win:Tabs(f)
  local list = tabs()
  K.Tabs(f, list, f.tab, function(key) if GO[key] then GO[key]() end end)
  -- the log on its own (also for raiders): just the log
  if f.tab == "log" then f.brand:SetText(list and L["Loot master"] or L["Loot log"]) end
end

-- Makes a window (K.Window with page = true) a page under a tab.
function Win.Page(f, tab)
  f.tab = tab
  PAGES[#PAGES + 1] = f
  f:HookScript("OnShow", function()
    Win.tucked = nil
    for _, o in ipairs(PAGES) do if o ~= f and o:IsShown() then o:Hide() end end
    Win:Tabs(f)
  end)
  return f
end

local function reservedText(d, names)
  local h = not d.freed and RL:HardFor(d.id)
  if h then return L["Hard reserved"] .. ": " .. RL.HardText(h, names and K.Name, names and 4 or 1), 0 end
  if not RL:UsesReserves(RL.run) then return d.boss or "", 0 end
  local list = {}
  for n in pairs(Reserves:Times(d.id)) do list[#list + 1] = n end
  table.sort(list)
  if #list == 0 then return L["Not reserved"], 0 end
  if names then return string.format(L["Reserved by %s"], K.Names(list, 4)), #list end
  return Util.Plural(#list, L["Reserved by 1"], L["Reserved by %d"]), #list
end

local function people(first)
  local out = {}
  for _, n in ipairs((RL:Players())) do out[#out + 1] = { value = n, label = K.Name(n), plain = n } end
  table.sort(out, function(a, b) return a.plain < b.plain end)
  if first then table.insert(out, 1, first) end
  return out
end

---------------------------------------------------------------------------
-- Soft reserves
---------------------------------------------------------------------------
local function buildReserves()
  local f = K.Window("Reserves", K.PAGE_W, 480, "", nil, true)
  f.count = K.Text(f, 13, "dim"); f.count:SetPoint("TOPLEFT", 14, -40); f.count:SetPoint("RIGHT", -14, 0)
  f.list = K.List(f, 36, function(r)
    r.name = K.Text(r, 13, "text"); r.name:SetPoint("LEFT", 8, 0); r.name:SetWidth(138)
    r.none = K.Text(r, 13, "off"); r.none:SetPoint("LEFT", 152, 0); r.none:SetText(L["No reserve yet"])
    r.items = {}
    for i = 1, 4 do
      local it = K.Item(r, 24, 13)
      it.cut = K.Line(it, "dim"); it.cut:SetPoint("LEFT", it.name, "LEFT", 0, 0); it.cut:SetPoint("RIGHT", it.name, "RIGHT", 0, 0)
      it.gave = K.Text(it, 11, "dim"); it.gave:SetPoint("TOPLEFT", it, "RIGHT", 7, -1)
      r.items[i] = it
    end
    r.mark = K.Symbol(r, "check", 15, "text"); r.mark:SetPoint("RIGHT", -8, 0)
    r:SetScript("OnClick", function(self) f:Menu(self) end)
  end, function(r, d)
    r.name:SetText(K.Name(d.name))
    local n = #d.list
    r.none:SetShown(n == 0)
    r.mark:Symbol(n > 0 and "check" or "min"); r.mark:Tone(n > 0 and "text" or "off")
    local per = math.max(2, math.min(4, RL.run and RL.run.per or 2))
    local w = ((r:GetWidth() or 590) - 152 - 34) / per
    for i, it in ipairs(r.items) do
      local x = d.list[i]
      it:SetShown(x ~= nil)
      if x then
        it:ClearAllPoints(); it:SetPoint("LEFT", 152 + (i - 1) * w, 0)
        it.name:SetWidth(math.max(20, w - 40))
        it:SetItem(x)
        -- dealt with: struck through, with who got it
        local got
        for _, y in ipairs(RL:Drops({ won = true, given = true })) do if Reserves.Is(x, y.id) and not y.kind then got = y.to end end
        it.cut:SetShown(got ~= nil); it.gave:SetShown(got ~= nil)
        it.name:ClearAllPoints()
        it.name:SetPoint("LEFT", it, "RIGHT", 7, got and 7 or 0)
        if got then it.gave:SetText(got == d.name and L["Got it"] or string.format(L["Given to %s"], got)); it.gave:SetWidth(w - 40) end
        it.cut:SetPoint("RIGHT", it.name, "LEFT", math.min(w - 40, it.name:GetStringWidth() or 40), 0)
      end
    end
  end)
  f.list:SetPoint("TOPLEFT", 12, -62); f.list:SetPoint("BOTTOMRIGHT", -12, 52)
  -- a click on a player: take one of their reserves off
  function f:Menu(row)
    local d, opts = row.data, {}
    if not d then return end
    for i, x in ipairs(d.list) do opts[#opts + 1] = { value = i, label = string.format(L["Take off: %s"], Reserves.LabelOf(x) or "?") } end
    if #opts == 0 then return end
    K.OpenMenu(row, opts, nil, function(i)
      table.remove(d.list, i)
      HSQ:Fire("RESERVES_CHANGED")
    end)
  end
  f.send = K.Button(f, L["Send message"], function() Reserves:SendOpen() end)
  K.Tip(f.send, L["Send message"], L["Tells the raid how to reserve: whisper !sr and the item."])
  f.remind = K.Button(f, L["Remind"], function() Reserves:Remind() end)
  K.Tip(f.remind, L["Remind"], L["Whispers everyone who has no reserve yet."])
  f.add = K.Button(f, L["Add by hand"], function() Win:ShowAdd() end)
  f.close = K.Button(f, L["Close reserves"], function()
    local s = Reserves:Sheet()
    if s and s.locked then Reserves:Reopen() else Reserves:CloseLive() end
    f:Refresh()
  end, "gold")
  f.go = K.Button(f, L["Practice: a boss dies"], function() f:Hide(); RL:PracticeBoss(); Win:ShowBoss() end)
  function f:Refresh()
    local s = Reserves:Sheet()
    local rows, have = Reserves:Rows()
    if not (s and s.live) then
      self.count:SetText(L["No soft reserves are running."]); self.list:SetData({})
      for _, b in ipairs({ self.send, self.remind, self.add, self.close, self.go }) do K.Show(b, false) end
      self.status:SetText("")
      return
    end
    local late = s.locked and Reserves:LateLeft()
    self.status:SetText(s.locked and (late and string.format(L["LAST CALL %d"], math.ceil(late)) or L["CLOSED"]) or L["OPEN"])
    K.Tone(self.status, s.locked and "dim" or "text")
    local _, sure = RL:Players()
    self.count:SetText(string.format(L["%d of %d players have reserved"], have, #rows) .. (sure == false and "  " .. L["(the game hides some names here)"] or "")
      .. ((s.unreadable or 0) > 0 and "  " .. string.format(L["%d whispers could not be read"], s.unreadable) or ""))
    self.list:SetData(rows)
    K.Show(self.send, not s.locked); K.Show(self.remind, not s.locked); K.Show(self.add, true); K.Show(self.close, true)
    self.close:SetLabel(s.locked and L["Open again"] or L["Close reserves"])
    K.Show(self.go, RL.run and RL.run.practice and #RL:Drops() == 0)
    local foot = K.Flow(self, { self.go, self.send, self.remind, self.add, self.close }, 12, 12, 596)
    self.list:SetPoint("BOTTOMRIGHT", -12, foot + 26)
    if late and not self.ticking then
      self.ticking = true
      C_Timer.After(1, function() f.ticking = nil; if f:IsShown() then f:Refresh() end end)
    end
  end
  K.Live(f, EVENTS)
  return f
end
function Win:ShowReserves() self.reserves = self.reserves or Win.Page(buildReserves(), "reserves"); self.reserves:Show(); self.reserves:Refresh() end

-- Add by hand: a player and an item, by link or by name.
local function buildAdd()
  local f = K.Window("Add", K.PAGE_W, 146, L["Add a reserve"], nil, true)
  f.who = K.Dropdown(f, 220, function() return people() end, function(v) f.name = v; f.note:SetText("") end); f.who:SetPoint("TOPLEFT", 14, -42)
  f.what = K.Input(f, L["Item link or name"], function() f.note:SetText("") end, function() f:Go() end)
  f.what:SetPoint("TOPLEFT", 244, -42); f.what:SetPoint("RIGHT", -14, 0)
  HSQ.Widgets.TakeLinks(f.what.edit)
  f.note = K.Text(f, 12, "dim"); f.note:SetPoint("TOPLEFT", 14, -78); f.note:SetPoint("RIGHT", -14, 0)
  function f:Go()
    local text = Util.Trim(self.what.edit:GetText() or "")
    if not self.name then self.note:SetText(L["Choose a player first."]); return end
    local s = Reserves:Sheet()
    if not s then return end
    -- (the master looter may add after closing as well)
    local locked, late = s.locked, s.late
    s.locked = false
    local ok, msg = Reserves:Add(self.name, HSQ.Items.LinksIn(text)[1], text)
    s.locked, s.late = locked, late
    self.note:SetText(msg or "")
    if ok then self.what.edit:SetText(""); self.note:SetText(msg) end
  end
  f.ok = K.Button(f, L["Add"], function() f:Go() end, "gold")
  f.done = K.Button(f, L["Back"], function() Win:ShowReserves() end)
  K.Flow(f, { f.done, f.ok }, 14, 12, 590)
  function f:Refresh() end
  return f
end
function Win:ShowAdd()
  self.add = self.add or Win.Page(buildAdd(), "reserves")
  self.add.name = nil; self.add.who:Set(nil, L["Player"]); self.add.what.edit:SetText(""); self.add.note:SetText("")
  self.add:Show()
end

---------------------------------------------------------------------------
-- The plus: put an item on the list by hand. Click one of the bags' things,
-- shift-click or drop any item, or type a name.
---------------------------------------------------------------------------
-- An item held on the cursor goes onto the list. True when there was one.
local function fromCursor()
  if not (_G.GetCursorInfo and RL:Active()) then return false end
  local kind, id, link = _G.GetCursorInfo()
  if kind ~= "item" then return false end
  if _G.ClearCursor then _G.ClearCursor() end
  Win:Put(type(link) == "string" and link or id)
  return true
end
local function takesDrops(b) b:SetScript("OnReceiveDrag", fromCursor) end

-- Adds it and shows it chosen in the list; if it cannot be, the open page says why.
function Win:Put(link, slot)
  local d, why = RL:AddByHand(link, slot)
  if d then
    if slot and RL.corpse and not RL.run.practice then RL:QuietGame(true) end
    Win:ShowRoll(d.k)
    return true
  end
  local f = Win:Current()
  if f and why then say(f, false, why) end
  return false
end

local function buildPick()
  local f = K.Window("Pick", K.PAGE_W, 400, L["Add an item"], nil, true)
  f.what = K.Input(f, L["Click here, then shift-click an item or type its name"], function(text)
    local link = HSQ.Items.LinksIn(text)[1]
    if link then f.what.edit:SetText(""); Win:Put(link) end
  end, function() f:Go() end)
  HSQ.Widgets.TakeLinks(f.what.edit)
  f.ok = K.Button(f, L["Add"], function() f:Go() end, "gold")
  f.ok:SetPoint("TOPRIGHT", -14, -42)
  f.what:SetPoint("TOPLEFT", 14, -42); f.what:SetPoint("RIGHT", f.ok, "LEFT", -8, 0)
  f.foot = K.Text(f, 13, "dim"); f.foot:SetPoint("BOTTOMLEFT", 14, 18)
  f.back = K.Button(f, L["Back"], function() Win:ShowList() end)
  K.Flow(f, { f.back }, 14, 12, 590)
  f.foot:SetPoint("RIGHT", f.back, "LEFT", -10, 0)
  f.items = K.List(f, 36, function(r)
    r.item = K.Item(r, 26, 14); r.item:SetPoint("LEFT", 6, 0)
    r.sub = K.Text(r, 12, "dim", "RIGHT"); r.sub:SetPoint("RIGHT", -10, 0)
    r.item.name:SetPoint("RIGHT", r, "RIGHT", -170, 0)
    r:SetScript("OnClick", function(self) if not fromCursor() and self.data then Win:Put(self.data.link, self.data.slot) end end)
    takesDrops(r); takesDrops(r.item)
  end, function(r, x)
    r.item:SetItem(x)
    r.sub:SetText(x.slot and L["Still on the boss"] or x.bound and L["Soulbound"] or "")
  end)
  f.items:SetPoint("TOPLEFT", 12, -78); f.items:SetPoint("BOTTOMRIGHT", -12, 50)
  f.none = K.Text(f, 13, "dim", "CENTER"); f.none:SetPoint("CENTER", f.items); f.none:SetText(L["Nothing in your bags to add."])
  takesDrops(f)
  f:SetScript("OnMouseUp", fromCursor)
  function f:Go()
    local link, why, slot = RL:FindItem(self.what.edit:GetText())
    if not link then say(self, false, why); return end
    self.what.edit:SetText("")
    Win:Put(link, slot)
  end
  function f:Refresh()
    if not RL:Active() then self:Hide(); return end
    local list = RL:Addable()
    self.items:SetData(list); self.none:SetShown(#list == 0)
    self.foot:SetText(self.note or L["Click an item to add it, or drop one here."])
    K.Tone(self.foot, self.note and "bad" or "dim")
  end
  K.Live(f, EVENTS)
  return f
end
function Win:ShowPick()
  self.pick = self.pick or Win.Page(buildPick(), "loot")
  self.pick.note = nil; self.pick.what.edit:SetText("")
  self.pick:Show(); self.pick:Refresh()
end

---------------------------------------------------------------------------
-- The one window of the master looter: the items on the left, everything about
-- the chosen one on the right (roll, the check, the winner, handing over).
-- It also stands in for the game's loot window.
---------------------------------------------------------------------------
local STATE = { roll = L["Rolling"], count = L["Ending"], check = L["Choose the winner"], won = L["Hand over"], given = L["Done"] }
local WIDE, SIDE, ROW = K.PAGE_W, 206, 46
local RIGHT = WIDE - SIDE - 24
local CARD = 74             -- the chosen item's card
local BELOW = CARD + 16     -- where the rolls begin, under the top line

local function onBoss()
  local out = {}
  for _, d in ipairs(RL:Drops()) do if d.where == "boss" and d.state ~= "given" and (d.slot or RL.run.practice) then out[#out + 1] = d end end
  return out
end

-- What wants doing first: a running roll, a winner to choose, an item to hand over, the next item.
local ORDER_OF = { roll = 1, count = 1, check = 2, won = 3, wait = 4 }
local function nextDrop(list)
  local best
  for _, d in ipairs(list) do
    local o = ORDER_OF[d.state]
    if o and (not best or o < ORDER_OF[best.state]) then best = d end
  end
  return best
end

local function tierLabel(item, e, r)
  if item.style == "sr" then return L["Reserved"] end
  if item.opts.open then return "" end
  local t = e and e.tier or r and r.tier
  return t == "os" and L["Off spec"] or t == "ms" and L["Main spec"] or ""
end

-- The rows of the table: everyone who counts in the order of the rules, then
-- every roll that does not count, in gray, with the reason.
local function rollRows(d)
  local item = RL:Item(d)
  if not item then return {}, 0 end
  local rows, counted = {}, 0
  local council = item.style == "council" -- (its players stand in a table of their own)
  local plus = item.style == "plusone" or (item.style == "sr" and item.opts.plus)
  local stand = item.style == "wm" and HSQ.Session:RuleStandings() or nil
  for i, x in ipairs(council and {} or RL:Order(d)) do
    local r = item.responses[x.name] or {}
    counted = counted + 1
    local mid = plus and ("+" .. tostring(HSQ.Session.current.plusOnes[x.name] or 0)) or ""
    if stand and item.opts.preset ~= "bid" then mid = tostring(stand[x.name] and stand[x.name].bal or 0) end
    local num = r.roll
    if item.style == "wm" and item.opts.preset == "bid" then num = r.bid end
    if r.tb then num = string.format("%d / %d", r.roll or 0, r.tb) end
    -- (share: how full the bar behind the roll is)
    rows[#rows + 1] = { name = x.name, tier = tierLabel(item, nil, r), mid = mid, num = num ~= nil and tostring(num) or "", tie = x.tie, first = i == 1,
      share = num == r.roll and type(num) == "number" and math.max(0, math.min(1, num / 100)) or nil }
  end
  for _, e in ipairs(d.log or {}) do
    if e.why then rows[#rows + 1] = { name = e.name, gray = true, why = RL.WHY[e.why], num = e.hi == 100 and tostring(e.roll) or string.format("%d (%d-%d)", e.roll, e.lo, e.hi) } end
  end
  return rows, counted
end
Win.RollRows = rollRows

-- The master looter rolls and bids here too, not on a card of its own.
function Win.OwnRoll(item)
  return item ~= nil and RL:Mine() and HSQ.RaidLootRaider.Mine(item) or false
end
local function isBid(item) return item.style == "wm" and (item.preset or item.opts and item.opts.preset) == "bid" end

local function leftLine(d)
  if d.state == "won" or d.state == "given" then return STATE[d.state] .. ": " .. K.Name(d.to) end
  if d.state ~= "wait" then return STATE[d.state] end
  if RL:UsesReserves(RL.run) or not d.freed and RL:HardFor(d.id) then return (reservedText(d)) end
  return Win.WhereText(d)
end
function Win.WhereText(d) return d.where == "boss" and L["Still on the boss"] or d.hand and L["Added by hand"] or L["In your bags"] end

-- Can it be taken off the list? A confirmed item cannot: Undo comes first.
local OPEN = { wait = true, roll = true, count = true, check = true }

local function buildMain()
  local f = K.Window("Loot", WIDE, 300, "", nil, true)
  local side = K.Line(f); side:ClearAllPoints(); side:SetWidth(1)
  side:SetPoint("TOPLEFT", SIDE, -K.HEAD); side:SetPoint("BOTTOMLEFT", SIDE, 1)

  -- left: the items, and what concerns all of them
  f.items = K.List(f, ROW, function(r)
    r.item = K.Item(r, 32, 13); r.item:SetPoint("LEFT", 6, 0)
    r.item.name:ClearAllPoints(); r.item.name:SetPoint("TOPLEFT", r.item, "TOPRIGHT", 8, -1); r.item.name:SetPoint("RIGHT", r, "RIGHT", -26, 0)
    r.sub = K.Text(r, 12, "dim"); r.sub:SetPoint("BOTTOMLEFT", r.item, "BOTTOMRIGHT", 8, 0); r.sub:SetPoint("RIGHT", -4, 0)
    r.mark = K.Fill(r, "gold", "ARTWORK"); r.mark:SetWidth(2); r.mark:SetPoint("TOPLEFT", 0, -2); r.mark:SetPoint("BOTTOMLEFT", 0, 3)
    r.tint = K.Soft(r, "wipe", "gold", 0.16, "BACKGROUND", 2); r.tint:SetAllPoints()
    r:SetScript("OnClick", function(self) if not fromCursor() and self.data then f:Choose(self.data.k) end end)
    takesDrops(r); takesDrops(r.item)
    -- the cross: off the list, after a question
    r.x = K.IconButton(r, "close", 14, function() if r.data then f:Ask(r.data.k) end end, L["Remove from the rolls"])
    r.x:SetPoint("TOPRIGHT", -1, -2)
  end, function(r, d)
    r.item:SetItem(RL:Facts(d)); r.sub:SetText(leftLine(d))
    K.Tone(r.sub, (d.state == "check" or d.state == "roll" or d.state == "count") and "gold" or "dim")
    r.x:SetShown(RL:Active() and OPEN[d.state] == true)
    r:SetChosen(d.k == f.sel); r.mark:SetShown(d.k == f.sel); r.tint:SetShown(d.k == f.sel)
  end)
  f.left = CreateFrame("Frame", nil, f)
  f.left:SetPoint("BOTTOMLEFT"); f.left:SetSize(SIDE, 10)
  f.all = K.Button(f.left, "", function() f:TakeAll() end)
  f.others = K.Button(f.left, "", function() RL:TakeOthers() end)
  f.plus = K.Button(f.left, "+  " .. L["Add an item"], function() if not fromCursor() then Win:ShowPick() end end)
  f.plus:SetPoint("BOTTOMLEFT", 8, 10); f.plus:SetWidth(SIDE - 16)
  takesDrops(f.plus)

  -- right: the chosen item
  local top = CreateFrame("Frame", nil, f)
  top:SetPoint("TOPLEFT", SIDE + 10, -K.HEAD - 8); top:SetPoint("RIGHT", -10, 0); top:SetHeight(CARD)
  K.Nine(top, "round", "row", "BACKGROUND", 0)
  top.ring = K.Nine(top, "ring", "gold", "BORDER", 3)
  -- light in the item's own color behind it, gold once there is a winner
  local lit = CreateFrame("Frame", nil, top); lit:SetPoint("TOPLEFT", 1, -1); lit:SetPoint("BOTTOMRIGHT", -1, 1)
  if lit.SetClipsChildren then lit:SetClipsChildren(true) end
  lit:SetFrameLevel(top:GetFrameLevel() or 1)
  top.scene = K.Scene(lit, 1)
  top.wipe = K.Soft(lit, "wipe", "text", 0.2, "BACKGROUND", 3); top.wipe:SetAllPoints()
  top.glow = K.Soft(lit, "glow", "text", 0.5, "BACKGROUND", 4); top.glow:SetSize(150, 150); top.glow:SetPoint("CENTER", lit, "LEFT", 35, 0)
  top.shine = K.Soft(lit, "glow", "gold", 0.35, "BACKGROUND", 4); top.shine:SetSize(120, 120); top.shine:SetPoint("CENTER", lit, "RIGHT", -30, 0)
  top.crown = K.Symbol(top, "crown", 32, "gold"); top.crown:SetPoint("RIGHT", -14, 0)
  top.big = K.Text(top, 32, "gold", "RIGHT"); top.big:SetPoint("RIGHT", -16, 0)
  top.time = K.Fill(top, "gold", "ARTWORK"); top.time:SetHeight(2); top.time:SetPoint("BOTTOMLEFT", 3, 2)
  top.item = K.Item(top, 52, 16); top.item:SetPoint("LEFT", 9, 0)
  top.item.name:Hide()
  top.who = K.Text(top, 16, "text"); top.who:SetPoint("TOPLEFT", 74, -11); top.who:SetPoint("RIGHT", -8, 0)
  top.about = K.Text(top, 13, "dim"); top.about:SetPoint("TOPLEFT", 74, -32); top.about:SetPoint("RIGHT", -8, 0)
  top.how = K.Text(top, 13, "text"); top.how:SetPoint("TOPLEFT", 74, -49); top.how:SetPoint("RIGHT", -8, 0)
  f.top = top
  top.sweep = K.Sweep(lit)
  K.Styled(function() if f:IsShown() then f:Refresh() end end)
  f.empty = K.Text(f, 13, "dim", "CENTER"); f.empty:SetWordWrap(true)
  f.empty:SetPoint("TOPLEFT", SIDE + 24, -K.HEAD - 40); f.empty:SetPoint("RIGHT", -24, 0)

  -- my own roll
  local own = CreateFrame("Frame", nil, f); own:SetHeight(26)
  own:SetPoint("TOPLEFT", SIDE + 10, -K.HEAD - BELOW); own:SetPoint("RIGHT", -10, 0)
  own.text = K.Text(own, 13, "text"); own.text:SetPoint("LEFT", 4, 0)
  local function answer(tier) return function()
    local d = RL:Get(f.sel)
    local item = d and RL:Item(d)
    if not item then return end
    local bid = isBid(item) and tier == "ms" and (tonumber(own.bid.edit:GetText() or "") or 0) or nil
    local least = bid and tonumber(item.minBid)
    if least and bid < least then own.text:SetText(string.format(L["Minimum bid: %d"], least)); K.Tone(own.text, "bad"); return end
    K.Tone(own.text, "text")
    HSQ.Session:Respond(item.i, tier, bid and { bid = bid } or item.style == "council" and { resp = tier } or nil); f:Refresh()
  end end
  own.ms = K.Button(own, L["Main spec"], function(self)
    local d = RL:Get(f.sel)
    local item = d and RL:Item(d)
    if not (item and item.style == "council") then answer("ms")(); return end
    -- how much I want it
    local opts = {}
    for _, r in ipairs(HSQ.Session.COUNCIL_RESPONSES) do if r.tier == "ms" then opts[#opts + 1] = { value = r.key, label = L[r.label] } end end
    K.OpenMenu(self, opts, nil, function(key) HSQ.Session:Respond(item.i, "ms", { resp = key }); f:Refresh() end)
  end); own.os = K.Button(own, L["Off spec"], answer("os")); own.pass = K.Button(own, L["Pass"], answer("pass"), nil, 56)
  own.bid = K.Input(own, L["Bid"], function() end); own.bid:SetWidth(88); own.bid.edit:SetNumeric(true); own.bid.edit:SetMaxLetters(6)
  f.own = own

  f.rolls = K.List(f, 24, function(r)
    r.bar = K.Soft(r, "wipe", "text", 0.1, "BACKGROUND", 2); r.bar:SetPoint("TOPLEFT", 0, -1); r.bar:SetPoint("BOTTOMLEFT", 0, 1)
    r.class = r:CreateTexture(nil, "ARTWORK"); r.class:SetSize(16, 16); r.class:SetPoint("LEFT", 4, 0)
    r.crown = K.Symbol(r, "crown", 15, "gold"); r.crown:SetPoint("RIGHT", -36, 0)
    r.name = K.Text(r, 13, "text"); r.name:SetPoint("LEFT", 26, 0); r.name:SetWidth(116)
    r.tier = K.Text(r, 13, "dim"); r.tier:SetPoint("LEFT", 146, 0); r.tier:SetPoint("RIGHT", -108, 0)
    r.why = K.Text(r, 12, "off"); r.why:SetPoint("LEFT", 146, 0); r.why:SetPoint("RIGHT", -76, 0)
    r.mid = K.Text(r, 13, "dim", "RIGHT"); r.mid:SetPoint("RIGHT", -68, 0)
    r.num = K.Text(r, 14, "text", "RIGHT"); r.num:SetPoint("RIGHT", -6, 0)
    K.Tip(r, nil)
    r:SetScript("OnClick", function(self)
      local d = RL:Get(f.sel)
      if not (d and self.data) or self.data.gray then return end
      if d.state == "check" then RL:Pick(d.k, self.data.name) end
    end)
  end, function(r, x)
    r.name:SetText(K.Name(x.name, x.gray)); K.Tone(r.name, x.gray and "off" or "text")
    r.tier:SetText(x.tier or ""); r.mid:SetText(x.mid or ""); r.why:SetText(x.why or "")
    r.num:SetText(x.num or ""); K.Tone(r.num, x.gray and "off" or x.first and "gold" or "text")
    local class = RL:ClassOf(x.name)
    r.class:SetShown(class ~= nil); if class then HSQ.MemberCard.ClassIcon(r.class, class); r.class:SetAlpha(x.gray and 0.4 or 1) end
    r.crown:SetShown(x.first == true and not x.tie and x.share ~= nil and K.Level() > 0)
    r.bar:SetShown(x.share ~= nil and x.share > 0 and K.Level() > 0)
    if x.share then
      r.bar:SetWidth(math.max(1, (r:GetWidth() or RIGHT) * x.share))
      local cr, cg, cb = K.Color(x.first and "gold" or "text")
      r.bar:Paint(cr, cg, cb, x.first and 0.3 or 0.13)
    end
    r.tipText = x.why
    r:SetChosen(x.name == f.shown and not x.gray)
  end)
  f.foot = K.Text(f, 13, "dim"); f.foot:SetWordWrap(true); f.foot:SetJustifyH("CENTER")

  -- the council: who wants it, why the winner gets it, and the talk
  f.table = HSQ.RaidLootCouncil.Table(f, false, function(name)
    local d = RL:Get(f.sel)
    if d and d.state == "check" then RL:Pick(d.k, name) end
  end)
  f.talk = HSQ.RaidLootCouncil.Talk(f)
  local why = CreateFrame("Frame", nil, f); why:SetHeight(26)
  why:SetPoint("TOPLEFT", SIDE + 10, -K.HEAD - BELOW); why:SetPoint("RIGHT", -10, 0)
  why.text = K.Text(why, 13, "dim"); why.text:SetPoint("LEFT", 4, 0); why.text:SetText(L["Why"])
  why.drop = K.Dropdown(why, 170, function()
    local out = {}
    for _, t in ipairs({ L["Best in slot"], L["Biggest upgrade"], L["Long without loot"], L["Tank first"], L["Set piece"] }) do out[#out + 1] = { value = t, label = t } end
    out[#out + 1] = { value = "", label = L["No reason"] }
    out[#out + 1] = { value = "own", label = L["My own words"] }
    return out
  end, function(v) f.words = v == "own" and f.sel or nil; RL:SetReason(f.sel, v ~= "own" and v or why.own.edit:GetText()); f:Refresh() end)
  why.drop:SetPoint("LEFT", math.max(40, (why.text:GetStringWidth() or 30) + 14), 0)
  why.own = K.Input(why, L["Why they get it"], function(t) if f.words == f.sel and f.sel then RL:SetReason(f.sel, t) end end, nil, true)
  why.own.edit:SetMaxLetters(60)
  why.own:SetPoint("LEFT", why.drop, "RIGHT", 8, 0); why.own:SetPoint("RIGHT")
  f.why = why

  local function act(fn) return function() say(f, fn(f.sel)) end end
  local B = {}
  f.buttons = B
  B.start = K.Button(f, L["Roll now"], act(function(k) return RL:Roll(k) end), "gold")
  B.finish = K.Button(f, L["Finish rolls"], act(function(k) return RL:FinishRolls(k) end), "gold")
  B.cancel = K.Button(f, L["Cancel roll"], act(function(k) return RL:CancelRoll(k) end))
  B.confirm = K.Button(f, L["Confirm winner"], act(function(k) return RL:ConfirmWinner(k) end), "gold")
  B.rolloff = K.Button(f, L["Roll off"], act(function(k) return RL:RollOff(k) end), "gold")
  B.next = K.Button(f, L["Next player"], act(function(k) return RL:Next(k) end))
  B.again = K.Button(f, L["Roll again"], act(function(k) return RL:Roll(k) end))
  B.free = K.Button(f, L["Open to all"], act(function(k) return RL:OpenToAll(k) end))
  K.Tip(B.free, L["Open to all"], L["Everyone may roll for this one, by the raid's rules."])
  B.bank = K.Button(f, L["Bank"], act(function(k) return RL:ConfirmWinner(k, RL.run.bank, "bank") end))
  B.de = K.Button(f, L["Disenchant"], act(function(k) return RL:ConfirmWinner(k, RL.run.de, "de") end))
  -- any player: picked here, nothing happens before Confirm
  B.other = K.Button(f, L["Give to a player"], function(self)
    K.OpenMenu(self, people(), nil, function(name) f.assign = { k = f.sel, name = name }; f:Refresh() end)
  end)
  B.yes = K.Button(f, L["Confirm"], function()
    local a = f.assign
    f.assign = nil
    if not a or not say(f, RL:ConfirmWinner(a.k, a.name, "gift")) then return end
    local d = RL:Get(a.k)
    if d and d.state == "won" and d.where == "boss" then say(f, RL:Give(a.k)) end
  end, "gold")
  B.no = K.Button(f, L["Cancel"], function() f.assign = nil; f:Refresh() end)
  B.take = K.Button(f, L["Inventory / roll later"], function()
    -- some items cannot be traded once picked up: asked once, never silently
    local d = RL:Get(f.sel)
    if d and d.bop and f.sure ~= d.k then f.sure = d.k; f:Refresh(); return end
    f.sure = nil
    say(f, RL:Take(f.sel))
  end)
  B.give = K.Button(f, L["Give item"], act(function(k) return RL:Give(k) end), "gold")
  B.given = K.Button(f, L["Handed over"], act(function(k) return RL:MarkGiven(k) end))
  B.undo = K.Button(f, L["Undo"], act(function(k) return RL:UndoWinner(k) end))
  -- the answer to "Remove it from the rolls?"
  B.out = K.Button(f, L["Remove"], function()
    local k = f.asked
    f.asked = nil
    if not k then return end
    f.byHand = f.byHand or not RL.corpse -- (the list stays open for the next one)
    say(f, RL:Remove(k))
  end, "gold")
  B.keep = K.Button(f, L["Keep it"], function() f.asked = nil; f:Refresh() end)
  local ORDER = { "out", "keep", "yes", "no", "start", "finish", "cancel", "confirm", "rolloff", "give", "next", "free", "again", "take", "other", "bank", "de", "given", "undo" }

  function f:Choose(k) self.sel, self.look, self.note, self.assign, self.sure, self.asked = k, k, nil, nil, nil, nil; self:Refresh() end
  function f:Ask(k) self:Choose(k); self.asked = k; self:Refresh() end

  function f:TakeAll()
    local bound = false
    for _, d in ipairs(onBoss()) do if d.bop then bound = true end end
    if bound and self.sure ~= "all" then self.sure = "all"; self:Refresh(); return end
    self.sure = nil
    for _, d in ipairs(onBoss()) do say(self, RL:Take(d.k)) end
  end

  -- The cross closes the boss as well; minimize and Escape leave it open.
  function f:OnClose()
    self.sure, self.assign, self.asked = nil, nil, nil
    if RL.corpse and not (RL.run and RL.run.practice) and _G.CloseLoot then pcall(_G.CloseLoot) end
  end

  -- an item dropped onto the window is added
  takesDrops(f)
  f:SetScript("OnMouseUp", fromCursor)

  -- What the right side says about item d: its three lines, the buttons, the bottom line.
  function f:Say(d, rows, counted)
    local item, st = RL:Item(d), d.state
    local r, g, b = K.Quality(d.quality)
    local name = string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, d.name or L["Loading..."])
    local x = { a = name, b = (reservedText(d, true)), c = "", show = {}, foot = "" }
    local show = x.show
    if self.asked then
      show.out, show.keep = true, true
      x.a, x.b = L["Remove it from the rolls?"], name
      x.c = d.where == "boss" and L["The item stays on the boss."] or not d.hand and L["The item stays in your bags."] or ""
      x.foot = (st == "roll" or st == "count") and L["Are you sure? The roll stops and every roll for it is void."]
        or st == "check" and L["Are you sure? Every roll for it is void."] or L["Are you sure? Nobody can roll for it then."]
    elseif self.assign then
      show.yes, show.no, x.gold = true, true, true
      x.a, x.b, x.c = K.Name(self.assign.name), L["Given by the master looter"], name
      x.foot = L["Nothing is given until you confirm."]
    elseif st == "wait" then
      show.start, show.other, show.bank, show.de, show.take, show.free = true, true, true, true, d.where == "boss", RL:CanOpen(d)
      x.c = Win.WhereText(d)
    elseif st == "roll" or st == "count" then
      show.finish, show.cancel = st == "roll", true
      local left = item and HSQ.Session:TimeLeft(item)
      if st == "count" then x.big, x.part = RL:CountLeft(d) or 0, (RL:CountLeft(d) or 0) / RL.COUNT_FROM
      elseif left then x.big, x.part = math.ceil(left), left / math.max(left, tonumber(item.secs) or 30, 1) end
      if st == "count" then x.c = string.format(L["Ending in %d"], RL:CountLeft(d) or 0)
      elseif left then x.c = string.format(L["%d seconds left"], math.ceil(left)) else x.c = L["Rolling until you press Finish"] end
      x.foot = string.format(L["Rolls that count: %d"], counted) .. (#rows > counted and "    " .. string.format(L["Not counted: %d"], #rows - counted) or "")
      if item and item.style == "council" then
        local voted, all = RL:Voted(item)
        x.foot = Util.Plural(#RL:CouncilRows(item), L["1 player wants it"], L["%d players want it"]) .. "    " .. string.format(L["%d of %d voted"], voted, all)
          .. (#rows > 0 and "    " .. string.format(L["Not counted: %d"], #rows) or "")
      end
      if item and item.tiebreak then x.b = L["Roll-off between the tied players"] end
    elseif st == "check" then
      local win, _, tie = RL:Proposed(d)
      show.again, show.bank, show.de, show.other = true, true, true, true
      show.free = RL:CanOpen(d)
      x.foot = L["Nothing is given until you confirm."]
      local council = item and item.style == "council"
      if council then
        local voted, all = RL:Voted(item)
        x.foot = string.format(L["%d of %d voted"], voted, all) .. ".  " .. x.foot
      end
      if tie then
        show.rolloff, show.next, x.gold = true, true, true
        x.a, x.b, x.c = L["A tie"], K.Names(tie, 4), L["Only their new rolls will count."]
      elseif win then
        show.confirm, show.next, x.gold = true, #rows > 1 and not council, true
        self.shown, x.crown = win.name, true
        local class, spec = RL:ClassOf(win.name), RL:SpecOf(win.name)
        x.a = K.Name(win.name)
        x.b = table.concat({ K.ClassWord(class) or L["Class not known"], spec or L["spec not known"] }, ", ")
        local how = RL:HowText(d, win.name)
        local resp = item and item.responses[win.name]
        x.c = how or win.why or ""
        if council then
          local reason = RL:CouncilReason(d, win.name)
          x.c = (reason and reason .. ", " or "") .. RL:VoteText(item, win.name)
          self.whyFor = d
        end
        if item and item.style == "sr" then x.c = string.format(L["Reserved it, rolled %d"], resp and resp.roll or 0)
        elseif how and not council and item.style ~= "hard" and resp and item.style ~= "wm" and not item.opts.open then
          x.c = string.format(resp.tier == "os" and L["Off spec, rolled %d"] or L["Main spec, rolled %d"], resp.roll)
        end
        if win.price and win.price > 0 then x.c = x.c .. ", " .. string.format(L["pays %d"], win.price) end
      elseif council and #RL:CouncilRows(item) > 0 then
        x.b, x.c = L["Nobody voted yet."], L["Wait for the votes, or click a name."]
      else
        x.b = L["Nobody rolled for it."]
      end
      if (d.unread or 0) > 0 then x.foot = string.format(L["The game hid %d chat lines. Ask before you confirm."], d.unread) end
    else
      local won = st == "won"
      show.give, show.given, show.undo, show.take = won, won, true, won and d.where == "boss" and (d.cannot or d.note ~= nil)
      x.gold, x.crown = true, true
      x.a, x.b = K.Name(d.to), d.kind == "bank" and L["Guild bank"] or d.kind == "de" and L["Disenchant"] or d.how or L["Given by the master looter"]
      x.c = name
      x.foot = d.note or st == "given" and L["Handed over."] or d.where == "boss" and L["Confirmed. Give the item from the boss, or trade it later."]
        or L["Confirmed. It goes into the trade by itself."]
    end
    if self.sure then x.foot, x.bad = L["These items bind to you when you pick them up. We do not know yet whether the game lets you trade them afterwards."], true end
    if self.note then x.foot, x.bad = self.note, true end
    return x
  end

  function f:Own(d)
    local item = d and d.state == "roll" and RL:Item(d) or nil
    local on = Win.OwnRoll(item) and not item.closed
    self.own:SetShown(on)
    if not on then return 0 end
    local mine = item.responses[HSQ.Members.me]
    local roll = item.myRoll or mine and mine.roll
    local open = item.myResponse == nil and not roll
    local bidding, least = isBid(item), tonumber(item.minBid)
    if self.own.item ~= item then self.own.item = item; self.own.bid.edit:SetText(""); K.Tone(self.own.text, "text") end
    self.own.text:SetText(open and (bidding and (least and string.format(L["Minimum bid: %d"], least) or "") or L["Your roll"]) or bidding and item.myResponse ~= "pass" and L["Your bid is in."] or item.myResponse == "pass" and L["You passed."] or item.style == "council" and L["Your answer is in."]
      or roll and string.format(L["You rolled %d."], roll) or L["Rolling..."])
    if item.style == "council" then self.own.text:SetText(open and L["Your answer"] or item.myResponse == "pass" and L["You passed."] or L["Your answer is in."]) end
    local two = item.style ~= "sr" and not (item.opts and item.opts.open)
    self.own.ms:SetLabel(bidding and L["Bid"] or item.style == "council" and L["I want it"] or two and L["Main spec"] or L["Roll"])
    K.Show(self.own.ms, open); K.Show(self.own.os, open and two); K.Show(self.own.pass, open)
    K.Flow(self.own, { self.own.ms, self.own.os, self.own.pass }, 0, 0, RIGHT)
    self.own.bid:SetShown(open and bidding)
    if open and bidding then self.own.bid:ClearAllPoints(); self.own.bid:SetPoint("RIGHT", self.own.ms, "LEFT", -8, 0) end
    return 32
  end

  function f:Refresh()
    if not RL.run then self:Hide(); return end
    local list = {}
    for _, d in ipairs(RL:Drops()) do if d.state ~= "given" or d.k == self.look then list[#list + 1] = d end end
    local d = RL:Get(self.sel)
    if d and d.state == "given" and d.k ~= self.look then d = nil end
    if not d then
      d = nextDrop(list) or list[1]
      if (d and d.k) ~= self.sel then self.sel, self.assign, self.sure = d and d.k, nil, nil end
    end
    -- all dealt with: out of the way, unless it was opened by hand
    if not d and not self.byHand and not RL.run.practice then self:Hide(); return end
    if self.assign and (not d or self.assign.k ~= d.k or d.state ~= "wait" and d.state ~= "check") then self.assign = nil end

    if self.asked and (not d or self.asked ~= d.k or not OPEN[d.state] or not RL:Active()) then self.asked = nil end

    local boss = onBoss()
    self.title:SetText(#boss > 0 and RL.corpse and RL.corpse.name and string.format(L["Boss loot: %s"], RL.corpse.name) or #boss > 0 and L["Boss loot"] or "")
    Win:Tabs(self)
    self.status:SetText(RL:SystemLabel(RL.run.sys))
    self.items:SetData(list)
    local more = #boss > 0 and RL.corpse and RL.corpse.others or 0
    self.all:SetLabel(self.sure == "all" and L["Take it anyway"] or string.format(L["All to your bags (%d)"], #boss))
    self.others:SetLabel(string.format(L["Take the rest (%d)"], more))
    K.Show(self.all, #boss > 1); K.Show(self.others, more > 0)
    local plus = RL:Active() and 32 or 0
    self.plus:SetShown(plus > 0)
    local low = K.Flow(self.left, { self.all, self.others }, 8, 10 + plus, SIDE - 16)
    low = low > 0 and low + plus or math.max(0, plus - 6)
    self.items:ClearAllPoints()
    self.items:SetPoint("TOPLEFT", 5, -K.HEAD - 5); self.items:SetPoint("BOTTOMRIGHT", self, "BOTTOMLEFT", SIDE - 5, low + 18)

    self.shown, self.whyFor = nil, nil
    self.top:SetShown(d ~= nil); self.empty:SetShown(d == nil); self.foot:SetShown(d ~= nil)
    self.empty:SetText(L["Nothing waits. Loot shows up here by itself."] .. "\n\n" .. L["Press the plus to add an item, or drag one here from your bags."])
    local rows, x = {}, { show = {} }
    if d then
      RL:Facts(d)
      local counted
      rows, counted = rollRows(d)
      x = self:Say(d, rows, counted)
      if self.assign or self.asked then rows = {} end
      self.top.item:SetItem(d)
      local card, gold, level = self.top, x.gold and true or false, K.Level()
      card.ring:Tone(gold and "gold" or "line")
      local qr, qg, qb = K.Quality(d.quality)
      card.glow:Paint(qr, qg, qb, level > 2 and 0.85 or 0.55); card.glow:SetShown(level > 0)
      if gold then qr, qg, qb = K.Color("gold") end
      card.wipe:Paint(qr, qg, qb, level > 2 and 0.34 or 0.22); card.wipe:SetShown(level > 0)
      card.scene:Fit()
      -- a band of light runs over the card when a winner stands or another item goes up
      local news = (x.crown and "won" or x.big and "roll" or "") .. d.k
      if news ~= card.news then card.news = news; if x.crown or x.big then card.sweep:Run() end end
      card.crown:SetShown(x.crown == true and level > 0); card.shine:SetShown(level > 0 and (x.crown == true or x.big ~= nil))
      card.big:SetText(x.big and tostring(x.big) or "")
      card.time:SetShown(x.part ~= nil)
      if x.part then card.time:SetWidth(math.max(1, (RIGHT - 6) * math.min(1, x.part))) end
      local edge = (x.crown and level > 0 or x.big) and -54 or -8
      card.who:SetPoint("RIGHT", edge, 0); card.about:SetPoint("RIGHT", edge, 0); card.how:SetPoint("RIGHT", edge, 0)
      card.who:SetText(x.a); card.about:SetText(x.b or ""); card.how:SetText(x.c or "")
      if (d.state == "roll" or d.state == "count") and not self.ticking then
        self.ticking = true
        C_Timer.After(0.25, function() f.ticking = nil; if f:IsShown() then f:Refresh() end end)
      end
    end
    B.bank:SetUsable(RL.run.bank ~= nil, L["No bank player is chosen in the set-up."])
    B.de:SetUsable(RL.run.de ~= nil, L["No disenchanter is chosen in the set-up."])
    B.take:SetLabel(d and self.sure == d.k and L["Take it anyway"] or L["Inventory / roll later"])
    local use = {}
    for _, key in ipairs(ORDER) do K.Show(B[key], x.show[key]); if x.show[key] then use[#use + 1] = B[key] end end
    local h = K.Flow(self, use, 12, 12, RIGHT)
    self.foot:SetText(x.foot or ""); K.Tone(self.foot, x.bad and "bad" or "dim")
    self.foot:ClearAllPoints()
    self.foot:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", SIDE + 12, h + 18); self.foot:SetPoint("RIGHT", self, "RIGHT", -12, 0)
    local ownH = self:Own(not self.asked and d or nil)
    -- the council's part: the reason, the table, and the talk under it
    local item = d and not self.asked and not self.assign and (d.state == "roll" or d.state == "count" or d.state == "check") and RL:Item(d) or nil
    local council = item and item.style == "council"
    self.why:SetShown(council and self.whyFor ~= nil or false)
    if council and self.whyFor then
      ownH = 32
      local reason = RL:CouncilReason(d, self.shown)
      self.why.own:SetShown(self.words == d.k)
      if self.words == d.k then self.why.drop:Set("own") else self.why.drop:Set(reason or "", reason or L["No reason"]) end
    end
    local many = council and #self.table:Put(item, d.state == "check" and self.shown or nil) or 0
    local tableH = math.min(many, 6) * HSQ.RaidLootCouncil.ROW
    local s = HSQ.Session.current
    local talks = council and s and Util.Count(s.council or {}) > 1 or false
    self.table:SetShown(many > 0); self.talk:SetShown(talks)
    local talkH = talks and self.talk:Put() + 6 or 0
    local footH = (x.foot or "") ~= "" and math.max(18, math.ceil(self.foot:GetStringHeight() or 16)) or 0
    self.rolls:SetShown(#rows > 0)
    self.rolls:ClearAllPoints()
    self.rolls:SetPoint("TOPLEFT", SIDE + 8, -K.HEAD - BELOW - ownH - tableH); self.rolls:SetPoint("BOTTOMRIGHT", -8, h + footH + 28 + talkH)
    self.table:ClearAllPoints(); self.table:SetPoint("TOPLEFT", SIDE + 8, -K.HEAD - BELOW - ownH); self.table:SetPoint("RIGHT", -8, 0); self.table:SetHeight(math.max(1, tableH))
    self.talk:ClearAllPoints(); self.talk:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", SIDE + 10, h + footH + 28); self.talk:SetPoint("RIGHT", self, "RIGHT", -10, 0)
    -- only as tall as what it shows
    local right = K.HEAD + BELOW + ownH + math.min(math.max(#rows, d and d.state == "roll" and not self.asked and not council and 3 or 0), council and 4 or 8) * 24 + tableH + talkH + footH + h + 30
    local left = K.HEAD + 10 + math.min(math.max(#list, 1), 6) * ROW + low + 18
    self:SetHeight(math.max(190, right, left))
    self.rolls:SetData(rows); self.table:Draw()
  end
  K.Live(f, EVENTS)
  return f
end

local function show(k, byHand)
  local f = Win.roll
  if not f then f = Win.Page(buildMain(), "loot"); Win.roll = f end
  f.byHand, f.note, f.assign, f.sure, f.asked = byHand or false, nil, nil, nil, nil
  f.sel, f.look = k, byHand and k or nil
  f:Show(); f:Refresh()
  return f:IsShown()
end

function Win:ShowRoll(k) return show(k, true) end
function Win:ShowList() return show(nil, true) end
function Win:ShowBoss() local d = nextDrop(onBoss()); return show(d and d.k) end
function Win:BossShown() return self.roll ~= nil and self.roll:IsShown() and #onBoss() > 0 end

---------------------------------------------------------------------------
-- Tonight's loot, and the end of the raid
---------------------------------------------------------------------------
local function buildEnd()
  local f = K.Window("End", K.PAGE_W, 470, "", nil, true)
  f.count = K.Text(f, 13, "dim"); f.count:SetPoint("TOPLEFT", 14, -40); f.count:SetPoint("RIGHT", -14, 0)
  f.list = K.List(f, 32, function(r)
    r.item = K.Item(r, 24, 13); r.item:SetPoint("LEFT", 4, 0); r.item.name:SetWidth(196)
    r.who = K.Text(r, 13, "text"); r.who:SetPoint("LEFT", 238, 0); r.who:SetWidth(130)
    r.how = K.Text(r, 12, "dim"); r.how:SetPoint("LEFT", 374, 0); r.how:SetPoint("RIGHT", -88, 0)
    r.dot = K.Symbol(r, "dot", 6, "gold"); r.dot:SetPoint("RIGHT", -80, 0)
    r.wait = K.Text(r, 12, "text"); r.wait:SetPoint("RIGHT", -4, 0); r.wait:SetWidth(72)
    r:SetScript("OnClick", function(self) if self.data then Win:ShowRoll(self.data.k) end end)
  end, function(r, d)
    r.item:SetItem(RL:Facts(d)); r.who:SetText(K.Name(d.to))
    r.how:SetText(d.kind == "bank" and L["Guild bank"] or d.kind == "de" and L["Disenchant"] or d.how or "")
    local w = d.state == "won"
    r.dot:SetShown(w); r.wait:SetShown(w); r.wait:SetText(L["To hand out"])
  end)
  f.list:SetPoint("TOPLEFT", 10, -62); f.list:SetPoint("BOTTOMRIGHT", -10, 150)
  f.post = K.Check(f, L["Post a report to the raid"], function() f:Refresh() end); f.post:SetPoint("BOTTOMLEFT", 14, 122)
  local box = CreateFrame("Frame", nil, f); box:SetPoint("BOTTOMLEFT", 14, 50); box:SetPoint("RIGHT", -14, 0); box:SetHeight(66)
  K.Nine(box, "ring", "line", "BORDER", 1)
  f.preview = {}
  for i = 1, 4 do f.preview[i] = K.Text(box, 12, "dim"); f.preview[i]:SetPoint("TOPLEFT", 8, 8 - i * 14); f.preview[i]:SetPoint("RIGHT", -8, 0) end
  f.keep = K.Button(f, L["Keep raid open"], function() if RL:Active() then Win:ShowList() else f:Hide() end end)
  f.stop = K.Button(f, L["End raid"], function()
    if RL.run.practice then f:Hide(); RL:Drop(); return end
    local ok, why = RL:EndRaid(f.post.value)
    if say(f, ok, why) then f:Hide() end
  end, "gold")
  function f:Refresh()
    if not RL.run then self:Hide(); return end
    local toRoll, toGive, given = RL:Counts()
    self.count:SetText(self.note or (string.format(L["%d given, %d to hand out"], given, toGive) .. (toRoll > 0 and ", " .. string.format(L["%d not rolled yet"], toRoll) or "")))
    K.Tone(self.count, self.note and "bad" or "dim")
    local got = RL:Drops({ won = true, given = true })
    self:SetHeight(222 + math.max(2, math.min(#got, 9)) * 32) -- (as tall as its list)
    self.list:SetData(got)
    local lines = RL:ReportLines()
    for i, t in ipairs(self.preview) do
      t:SetText(i == 4 and #lines > 4 and string.format(L["%d more lines"], #lines - 3) or lines[i] or "")
      K.Tone(t, self.post.value and "text" or "off")
    end
    local open = RL:Active()
    K.Show(self.stop, open); K.Show(self.keep, true)
    self.keep:SetLabel(open and L["Keep raid open"] or L["Close"])
    self.stop:SetLabel(RL.run.practice and L["End practice"] or L["End raid"])
    K.Flow(self, { self.keep, self.stop }, 14, 12, 590)
  end
  K.Live(f, EVENTS)
  return f
end
function Win:ShowEnd() self.ending = self.ending or Win.Page(buildEnd(), "ending"); self.ending:Show(); self.ending:Refresh() end

---------------------------------------------------------------------------
-- The loot log: every raid night, its bosses, and who got what (Loot/LootLog.lua)
---------------------------------------------------------------------------
local Log = HSQ.LootLog
local function classed(e)
  local c = e.class and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[e.class]
  if type(c) == "table" and type(c.colorStr) == "string" then return "|c" .. c.colorStr .. e.to .. "|r" end
  return K.Name(e.to)
end

local function buildLog()
  local f = K.Window("Log", K.PAGE_W, 480, "", nil, true)
  f.open, f.query = {}, ""
  f.search = K.Input(f, L["Player, item, boss or raid"], function(t) f.query = t; f.list.offset = 0; f:Refresh() end)
  f.search:SetPoint("TOPLEFT", 12, -K.HEAD - 10); f.search:SetPoint("RIGHT", -12, 0)
  f.list = K.List(f, 30, function(r)
    r.fold = K.Symbol(r, "down", 12, "dim"); r.fold:SetPoint("LEFT", 6, 0)
    r.head = K.Text(r, 14, "text"); r.head:SetPoint("LEFT", 26, 0); r.head:SetPoint("RIGHT", -190, 0)
    r.sum = K.Text(r, 12, "dim", "RIGHT"); r.sum:SetPoint("RIGHT", -8, 0); r.sum:SetWidth(178)
    r.item = K.Item(r, 22, 13); r.item:SetPoint("LEFT", 26, 0); r.item.name:SetWidth(166)
    r.who = K.Text(r, 13, "text"); r.who:SetPoint("LEFT", 230, 0); r.who:SetWidth(118)
    r.how = K.Text(r, 12, "dim"); r.how:SetPoint("LEFT", 354, 0); r.how:SetPoint("RIGHT", -56, 0)
    r.at = K.Text(r, 12, "dim", "RIGHT"); r.at:SetPoint("RIGHT", -8, 0); r.at:SetWidth(44)
    r:SetScript("OnClick", function(self)
      local d = self.data
      if d.night then f.open[d.night.key] = not d.open; f:Refresh()
      elseif d.e and d.e.owed then
        K.OpenMenu(self.how, { { value = "done", label = L["It was handed over"] } }, nil, function() Log:HandedOver(d.e) end)
      end
    end)
  end, function(r, d)
    local night, e = d.night, d.e
    r.fold:SetShown(night ~= nil); r.sum:SetShown(night ~= nil); r.head:SetShown(not e)
    r.item:SetShown(e ~= nil); r.who:SetShown(e ~= nil); r.how:SetShown(e ~= nil); r.at:SetShown(e ~= nil)
    if night then
      r.fold:Symbol(d.open and "down" or "right")
      r.head:SetText(Log.NightTitle(night)); K.Tone(r.head, "text")
      local n = Util.Plural(night.n, L["1 item"], L["%d items"])
      r.sum:SetText(night.owed > 0 and string.format(L["%s, %d to hand out"], n, night.owed) or n)
    elseif d.boss then
      r.head:SetText(Log.BossTitle(d.boss)); K.Tone(r.head, "dim")
    else
      r.item:SetItem({ id = e.item, link = e.link }); r.who:SetText(classed(e)); r.at:SetText(date("%H:%M", e.t))
      r.how:SetText(e.owed and L["Not handed over yet"] or e.why or ""); K.Tone(r.how, e.owed and "gold" or "dim")
    end
  end)
  f.list:SetPoint("TOPLEFT", 10, -K.HEAD - 44); f.list:SetPoint("BOTTOMRIGHT", -10, 34)
  f.empty = K.Text(f, 13, "dim", "CENTER"); f.empty:SetPoint("TOPLEFT", 40, -K.HEAD - 90); f.empty:SetPoint("RIGHT", -40, 0)
  f.foot = K.Text(f, 12, "off"); f.foot:SetPoint("BOTTOMLEFT", 14, 11); f.foot:SetPoint("RIGHT", -14, 0)
  function f:Refresh()
    local rows, total = Log:Rows(self.query, self.open)
    self.status:SetText(Util.Plural(total, L["1 item"], L["%d items"]))
    self.empty:SetShown(#rows == 0)
    self.empty:SetText(self.query:find("%S") and L["Nothing found."] or L["No loot yet. Every item from your raids shows up here by itself."])
    self.foot:SetText(L["Click a raid to open or close it. Click an item that is not handed over to mark it."])
    self.list:SetData(rows)
  end
  K.Live(f, { "LOOT_LOG_CHANGED", "LEDGER_CHANGED", "ATLAS_NAMES" })
  return f
end
function Win:ShowLog() self.log = self.log or Win.Page(buildLog(), "log"); self.log:Show(); self.log:Refresh() end

---------------------------------------------------------------------------
-- The bar: a small strip that brings the windows back
---------------------------------------------------------------------------
local function buildBar()
  local f = K.Panel("Bar", 250, 28, { "BOTTOM", 0, 190 })
  local b = CreateFrame("Button", nil, f); b:SetAllPoints()
  f.text = K.Text(b, 13, "text"); f.text:SetPoint("LEFT", 12, 0)
  f.up = K.Symbol(b, "up", 13, "dim"); f.up:SetPoint("RIGHT", -9, 0)
  K.Movable(f, b, "Bar")
  b:SetScript("OnEnter", function() f.up:Tone("text") end)
  b:SetScript("OnLeave", function() f.up:Tone("dim") end)
  b:SetScript("OnClick", function() Win:FromBar() end)
  f.button = b
  return f
end

function Win:BarText()
  local run = RL.run
  if run and (RL:Active() or #RL:Drops({ won = true }) > 0) then
    if RL:Rolling() then return L["Loot: rolling"] end
    local toRoll, toGive = RL:Counts()
    local s = Reserves:Sheet()
    if RL:UsesReserves(run) and s and s.live and not s.locked and #RL:Drops() == 0 then
      local rows, have = Reserves:Rows()
      return string.format(L["Soft reserves: %d of %d"], have, #rows)
    end
    return string.format(L["Loot: %d to roll, %d to hand out"], toRoll, toGive)
  end
  -- "Not now" was pressed: the way back to the set-up
  if HSQ.RaidLootSetup:Wanted() and RL:AmLeader() and HSQ.DB.char.raidLootAsked and not (HSQ.RaidLootSetup.ask and HSQ.RaidLootSetup.ask:IsShown()) then return L["Set up loot"] end
end

function Win:UpdateBar()
  local text = self:BarText()
  -- (the window is open: the bar would only say the same)
  local page = self:Current()
  if page and (RL.run or page ~= self.log) then text = nil end
  if not text then if self.bar then self.bar:Hide() end return end
  self.bar = self.bar or buildBar()
  self.bar.text:SetText(text)
  self.bar:SetWidth(math.max(150, (self.bar.text:GetStringWidth() or 100) + 44))
  self.bar:Show()
end

function Win:FromBar()
  if not RL.run or not RL:Active() and #RL:Drops({ won = true }) == 0 then HSQ.RaidLootSetup:Open(); return end
  local d = RL:Rolling()
  if d then self:ShowRoll(d.k); return end
  if RL.corpse and #onBoss() > 0 then self:ShowBoss(); return end
  local s = Reserves:Sheet()
  if RL:UsesReserves(RL.run) and s and s.live and not s.locked and #RL:Drops() == 0 then self:ShowReserves(); return end
  self:ShowList()
end

function Win:OnEnable()
  local bar = Util.Throttle(function() Win:UpdateBar() end, 0.3)
  for _, e in ipairs({ "RAID_LOOT_CHANGED", "RESERVES_CHANGED" }) do HSQ:On(e, bar) end
  self.barSoon = bar
  -- the roll is over: the master looter decides now (never in a fight)
  HSQ:On("RAID_LOOT_ROLLED", function(k)
    local page = Win:Current()
    -- (in the middle of the rules or a reserve by hand: the Loot tab turns gold instead)
    if fight() or page and (page == Win.roll or page.tab == "rules" or page == Win.add or page == Win.pick) then return end
    show(k)
  end)
  -- the last item left the boss: what still lies there is the game's window's again
  HSQ:On("RAID_LOOT_CHANGED", function()
    if RL.corpse and RL.run and not RL.run.practice and #onBoss() == 0 then RL:QuietGame(false) end
    local page = Win:Current()
    if page then Win:Tabs(page) end
  end)
  -- while I trade, the bags and the trade window have the screen
  HSQ:OnWoW("TRADE_SHOW", function()
    local f = Win:Current()
    if f then f:Hide(); Win.tucked = f end
  end)
  HSQ:OnWoW("TRADE_CLOSED", function()
    C_Timer.After(2, function()
      local f = Win.tucked
      if not f or fight() then return end
      Win.tucked = nil
      local toRoll, toGive = RL:Counts()
      if not Win:Current() and (f ~= Win.roll or RL:Active() and toRoll + toGive > 0) then f:Show() end
    end)
  end)
  HSQ:OnWoW("BAG_UPDATE_DELAYED", function() if Win.pick and Win.pick:IsShown() then Win.pick:Refresh() end end)
  HSQ:OnWoW("GROUP_ROSTER_UPDATE", bar)
  HSQ:OnWoW("PARTY_LOOT_METHOD_CHANGED", bar)
end
