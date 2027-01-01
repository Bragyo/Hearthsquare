-- Tonight: for the loot master four columns, from the bags to the players' hands, and one
-- item in full; for a raider the item that is up, their reserves and where they stand;
-- without a raid what there is to do, and the last raid.
-- Everything here is done by the loot engine (Loot/RaidLoot.lua): nothing is given before
-- the loot master confirms it.
local _, HSQ = ...
local F, K, L, Util, RL = HSQ.LootLook, HSQ.BlackKit, HSQ.L, HSQ.Util, HSQ.RaidLoot
local Win, Atlas, Reserves, Session, Items = HSQ.LootWindow, HSQ.Atlas, HSQ.Reserves, HSQ.Session, HSQ.Items

local TOP, HIGH = 206, 358
local function me() return HSQ.Members.me end
local function bidding(item) return item.style == "wm" and (item.preset or item.opts and item.opts.preset) == "bid" end

---------------------------------------------------------------------------
-- What is said about an item
---------------------------------------------------------------------------
-- For a raider: who reserved it, as far as the loot master lets it be seen. A hidden list
-- names nobody, and then the item is not called "not reserved".
function Win.ReservedText(it, n)
  if n > 0 then return Util.Plural(n, L["Reserved by 1"], L["Reserved by %d"]) end
  return it.opts and it.opts.open and L["Not reserved"] or L["Only those who reserved it can roll."]
end
local function reserved(d, names)
  local h = not d.freed and RL:HardFor(d.id)
  if h then return L["Hard reserved"] .. ": " .. RL.HardText(h, names and F.Name or nil, names and 4 or 1) end
  if not RL:UsesReserves(RL.run) then return nil end
  local list = {}
  for n in pairs(Reserves:Times(d.id)) do list[#list + 1] = n end
  table.sort(list)
  if #list == 0 then return L["Not reserved"] end
  if names then return string.format(L["Reserved by %s"], F.Names(list, 4)) end
  return Util.Plural(#list, L["Reserved by 1"], L["Reserved by %d"])
end
local function where(d) return d.where == "boss" and L["Still on the boss"] or d.hand and L["Added by hand"] or d.boss or L["In your bags"] end

-- The first of a running roll: the name and the number.
local function leading(d)
  local item = RL:Item(d)
  if not item then return "" end
  if item.style == "council" then
    local voted, all = RL:Voted(item)
    return string.format(L["%d of %d voted"], voted, all)
  end
  local x = RL:Order(d)[1]
  if not x then return L["Nobody has rolled yet"] end
  local r = item.responses[x.name] or {}
  local n = bidding(item) and r.bid or r.roll
  return F.Name(x.name) .. (n and ", " .. tostring(n) or "")
end
-- May I still answer for an item that is up?
local function mayAnswer(item)
  local mine = item and item.responses and item.responses[me()]
  return item ~= nil and not item.closed and not item.awarded and HSQ.RaidLootRaider.Mine(item) and item.myResponse == nil and not (item.myRoll or mine and mine.roll)
end

---------------------------------------------------------------------------
-- My answer: main spec, off spec, pass; a bid; or what the council asks for
---------------------------------------------------------------------------
-- big: the large buttons of the raider's page. :Put(item) returns true while I can answer.
local function answers(parent, big)
  local a = CreateFrame("Frame", nil, parent)
  a:SetSize(420, big and 44 or 30)
  local function give(tier, extra) return function()
    local it = a.item
    if not it then return end
    if tier == "ms" and a.bids then
      local bid, least = tonumber(a.bid.edit:GetText() or "") or 0, tonumber(it.minBid)
      if least and bid < least then Win:Say(false, string.format(L["Minimum bid: %d"], least)); return end
      extra = { bid = bid }
    elseif it.style == "council" then extra = { resp = tier } end
    Session:Respond(it.i, tier, extra)
    Win:Refresh()
  end end
  local high = big and 38 or 28
  a.ms = F.Pill(a, L["Main spec"], give("ms"), true, big and 120 or 80, high)
  a.os = F.Pill(a, L["Off spec"], give("os"), false, big and 100 or 70, high)
  a.pass = F.Pill(a, L["Pass"], give("pass"), false, big and 90 or 60, high)
  a.bid = F.Input(a, 90, L["Bid"]); a.bid.edit:SetNumeric(true); a.bid.edit:SetMaxLetters(6)
  a.note = F.Input(a, 400, L["Note for the council, if you like"]); a.note.edit:SetMaxLetters(60)
  a.want = {}
  for i, r in ipairs(Session.COUNCIL_RESPONSES) do
    if r.key ~= "cosmetic" then
      a.want[#a.want + 1] = F.Pill(a, L[r.label], function()
        if not a.item then return end
        local note = a.note.edit:GetText() or ""
        Session:Respond(a.item.i, r.tier, { resp = r.key, note = note ~= "" and note or nil })
        Win:Refresh()
      end, i == 1, 50)
    end
  end
  function a:Put(item)
    local open = mayAnswer(item) and not (item.due and type(item.due) == "number" and GetTime() >= item.due)
    self:SetShown(open)
    if item ~= self.item then self.bid.edit:SetText(""); self.note.edit:SetText("") end
    self.item = item
    if not open then return false end
    local council = item.style == "council"
    self.bids = bidding(item)
    local two = item.style ~= "sr" and not (item.opts and item.opts.open)
    self.ms:SetLabel(self.bids and L["Bid"] or two and L["Main spec"] or L["Roll"])
    self.ms:SetShown(not council); self.os:SetShown(not council and two); self.pass:SetShown(not council)
    self.bid:SetShown(self.bids and not council); self.note:SetShown(council)
    for _, b in ipairs(self.want) do b:SetShown(council) end
    local list = council and self.want or { self.bid, self.ms, self.os, self.pass }
    -- as many rows as the words need (long languages on the narrow card), the first on top
    local room, rows = self:GetWidth() or 420, {}
    for _, b in ipairs(list) do if b:IsShown() then
      local w = b:GetWidth() or 60
      local row = rows[#rows]
      if not row or row.wide + 8 + w > room then row = { wide = -8 }; rows[#rows + 1] = row end
      row[#row + 1] = b; row.wide = row.wide + 8 + w
    end end
    for r, row in ipairs(rows) do F.Row(row, self, "BOTTOMLEFT", (room - row.wide) / 2, (#rows - r) * (high + 6)) end
    self.note:ClearAllPoints(); self.note:SetPoint("BOTTOM", 0, #rows * (high + 6) + 2)
    return true
  end
  return a
end

---------------------------------------------------------------------------
-- The loot master: four columns
---------------------------------------------------------------------------
local COLUMNS = {
  { key = "bags", label = L["In your bags"], tone = "gray", none = L["Loot shows up here by itself."], wait = true },
  { key = "roll", label = L["Rolling"], tone = "blue", none = L["Start a roll, and it shows here."], roll = true, count = true },
  { key = "check", label = L["Choose the winner"], tone = "gold", none = L["When a roll is over, you choose here. Nothing is given before you confirm it."], check = true },
  { key = "given", label = L["Handed over"], tone = "done", none = L["Who got what tonight."], won = true, given = true },
}

local function act(fn) return function(k) Win:Say(fn(k)); Win:Refresh() end end

-- The words and the button on an item's card.
local function cardOf(d, p)
  local item = RL:Item(d)
  local x = { item = RL:Facts(d), onClick = function() p.sel = d.k; Win:Refresh() end }
  if d.state == "wait" then
    x.sub, x.state, x.button = where(d), reserved(d) or "", L["Roll now"]
    x.onButton = function() act(function(k) return RL:Roll(k) end)(d.k) end
  elseif d.state == "roll" or d.state == "count" then
    local n = #RL:Order(d)
    local left = item and Session:TimeLeft(item)
    if d.state == "count" then left = RL:CountLeft(d) end
    x.sub = Util.Plural(n, L["1 roll"], L["%d rolls"]) .. (left and ", " .. Util.Plural(math.ceil(left), L["1 second left"], L["%d seconds left"]) or "")
    x.state = leading(d)
    if left then x.part = left / math.max(left, d.state == "count" and RL.COUNT_FROM or tonumber(item.secs) or 30, 1) end
    if mayAnswer(item) then x.button, x.buttonGold, x.onButton = L["Your roll"], true, x.onClick
    else x.button, x.usable = L["Finish rolls"], d.state == "roll"; x.onButton = function() act(function(k) return RL:FinishRolls(k) end)(d.k) end end
  elseif d.state == "check" then
    local win, _, tie = RL:Proposed(d)
    x.gold, x.button, x.onButton = true, L["Choose the winner"], x.onClick
    x.sub = Util.Plural(#RL:Order(d), L["1 roll"], L["%d rolls"])
    if item and item.style == "council" then x.sub = L["The loot council decides"]; x.onButton = function() Win:Open("council") end end
    x.state = tie and L["A tie"] .. ": " .. F.Names(tie, 2) or win and leading(d) or L["Nobody rolled for it."]
    if win and item and item.style == "council" then x.state = F.Name(win.name) end
  else
    x.sub = d.kind == "bank" and L["Guild bank"] or d.kind == "de" and L["Disenchant"] or d.boss or ""
    x.state = string.format(L["%s won it"], F.Name(d.to))
    if d.kind then x.state = F.Name(d.to) end
    if d.state == "won" then
      x.gold = true
      local boss = d.where == "boss" and not d.cannot
      x.button = boss and L["Give item"] or L["Handed over"]
      x.onButton = function() act(function(k) if boss then return RL:Give(k) end return RL:MarkGiven(k) end)(d.k) end
      if not boss then x.sub = d.note or L["It goes into the trade by itself."] end
    end
  end
  return x
end
local function slimLine(d)
  if d.state == "wait" then return reserved(d) or where(d) end
  if d.state == "won" or d.state == "given" then return F.Name(d.to) end
  return leading(d)
end

local function buildColumns(p)
  local c = CreateFrame("Frame", nil, p); c:SetAllPoints()
  c.cols, c.top = {}, {}
  for i, def in ipairs(COLUMNS) do
    local x = CreateFrame("Frame", nil, c)
    x:SetPoint("TOPLEFT", 18 + (i - 1) * 228, -TOP); x:SetSize(220, HIGH)
    F.Shape(x, "disc", 5, "BACKGROUND", 0):Paint("box")
    local head = CreateFrame("Frame", nil, x); head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT"); head:SetHeight(33)
    F.Fill(head, "head", "BACKGROUND", 1):SetAllPoints()
    local line = F.Fill(head, def.tone, "ARTWORK", 1); line:SetHeight(3); line:SetPoint("TOPLEFT"); line:SetPoint("TOPRIGHT")
    x.title = F.Text(head, 15, "text", "LEFT", true); x.title:SetPoint("LEFT", 11, -1); x.title:SetPoint("RIGHT", -42, 0); x.title:SetText(def.label)
    local pill = CreateFrame("Frame", nil, head); pill:SetSize(26, 18); pill:SetPoint("RIGHT", -10, -1)
    F.Shape(pill, "disc", 9, "ARTWORK", 1, true):Paint(def.tone)
    x.num = F.Text(pill, 13, "111111", "CENTER"); x.num:SetPoint("CENTER")
    x.card = F.Card(x, 206, 200); x.card:SetPoint("TOPLEFT", 7, -40)
    x.slims = {}
    for k = 1, 6 do x.slims[k] = F.Slim(x, 206, 42) end
    x.more = F.Text(x, 12.5, "dim", "CENTER"); x.more:SetPoint("BOTTOM", 0, 8)
    x.none = F.Text(x, 13.5, "off", "CENTER"); x.none:SetWordWrap(true); x.none:SetWidth(180); x.none:SetPoint("TOP", 0, -74); x.none:SetText(def.none)
    x:EnableMouseWheel(true)
    x.offset, x.def = 0, def
    x:SetScript("OnMouseWheel", function(self, delta) self.offset = math.max(0, self.offset + (delta > 0 and -1 or 1)); Win:Refresh() end)
    c.cols[i] = x
  end
  -- an item by hand: a small plus beside the count of the first column
  c.add = F.Pill(c.cols[1], "+", function() HSQ.RaidLootWindows:ShowPick() end, false, 20, 20)
  c.add:SetPoint("TOPRIGHT", -42, -8); c.add:SetWidth(26); K.Tip(c.add, L["Add an item"], L["Something the addon did not see: from your bags, or by a link."])

  function c:Put()
    local boss = 0
    for i, x in ipairs(self.cols) do
      local def, list = x.def, {}
      for _, d in ipairs(RL:Drops()) do if def[d.state] then list[#list + 1] = d end end
      if i == 4 then table.sort(list, function(a, b) if (a.state == "won") ~= (b.state == "won") then return a.state == "won" end return a.k > b.k end) end
      if i == 1 then for _, d in ipairs(list) do if d.where == "boss" then boss = boss + 1 end end end
      x.num:SetText(tostring(#list)); x.none:SetShown(#list == 0)
      if i == 4 then x.title:SetText(list[1] and list[1].state == "won" and L["Hand over"] or def.label) end
      if i == 1 then x.title:SetText(boss > 0 and boss == #list and L["On the boss"] or def.label) end
      -- the one in full: the one clicked, else the first
      local first = list[1]
      for _, d in ipairs(list) do if d.k == self.top[i] then first = d end end
      x.card:SetShown(first ~= nil)
      local y = 40
      if first then
        local w = cardOf(first, p)
        local h = w.button and 200 or 160
        x.card:SetHeight(h); x.card:Put(w)
        y = y + h + 6
      end
      local rest = {}
      for _, d in ipairs(list) do if d ~= first then rest[#rest + 1] = d end end
      local low = 4
      local fits = math.max(0, math.floor((HIGH - y - low) / 47))
      if #rest > fits then fits = math.max(0, math.floor((HIGH - y - low - 14) / 47)) end
      fits = math.min(fits, #x.slims)
      x.offset = math.max(0, math.min(x.offset, #rest - fits))
      for k, s in ipairs(x.slims) do
        local d = k <= fits and rest[k + x.offset] or nil
        s:SetShown(d ~= nil)
        if d then
          s:ClearAllPoints(); s:SetPoint("TOPLEFT", 7, -y - (k - 1) * 47)
          s:Put({ item = RL:Facts(d), sub = slimLine(d), gold = d.state == "won" or d.state == "check", onClick = function() self.top[i] = d.k; Win:Refresh() end })
        end
      end
      local hidden = #rest - math.min(fits, #rest)
      x.more:SetShown(hidden > 0); x.more:SetText(string.format(L["and %d more"], hidden))
      x.more:ClearAllPoints(); x.more:SetPoint("BOTTOM", 0, 3)
    end
    self.add:SetShown(RL:Active() or false)
  end
  return c
end

---------------------------------------------------------------------------
-- The loot master: one item in full
---------------------------------------------------------------------------
local function buildDetail(p)
  local f = CreateFrame("Frame", nil, p); f:SetAllPoints(); f:Hide()
  f.card = F.Card(f, 290, HIGH, 128, 84); f.card:SetPoint("TOPLEFT", 18, -TOP)
  f.card.name:SetWordWrap(true)
  f.about = F.Text(f.card, 13.5, "soft", "CENTER"); f.about:SetWordWrap(true); f.about:SetPoint("TOPLEFT", f.card.state, "BOTTOMLEFT", 0, -6); f.about:SetPoint("TOPRIGHT", f.card.state, "BOTTOMRIGHT", 0, -6)
  f.own = answers(f.card, false); f.own:SetWidth(270); f.own:SetPoint("BOTTOM", 0, 14)
  local box = F.Box(f, 318, TOP, 604, HIGH, "")
  f.box = box
  f.list = F.Into(F.List(box, 31, function(r)
    r.bar = F.Fill(r, "gold", "BACKGROUND", 3, 0.16); r.bar:SetPoint("TOPLEFT", 0, -1); r.bar:SetPoint("BOTTOMLEFT", 0, 1)
    r.place = F.Text(r, 15, "dim", "CENTER", true); r.place:SetPoint("LEFT", 8, 0); r.place:SetWidth(24)
    r.name = F.Text(r, 14.5); r.name:SetPoint("LEFT", 42, 0); r.name:SetWidth(170)
    r.tier = F.Text(r, 13.5, "dim"); r.tier:SetPoint("LEFT", 220, 0); r.tier:SetPoint("RIGHT", -130, 0)
    r.mid = F.Text(r, 13.5, "dim", "RIGHT"); r.mid:SetPoint("RIGHT", -76, 0)
    r.num = F.Text(r, 16, "text", "RIGHT", true); r.num:SetPoint("RIGHT", -14, 0)
    r:SetScript("OnClick", function(self)
      local d = RL:Get(p.sel)
      if d and d.state == "check" and self.data and not self.data.gray then Win:Say(RL:Pick(d.k, self.data.name)); Win:Refresh() end
    end)
    K.Tip(r)
  end, function(r, x, i)
    r.place:SetText(x.gray and "" or tostring(i)); r.place:Tone(x.first and "light" or "dim")
    r.name:SetText(x.gray and x.name or F.Name(x.name)); r.name:Tone(x.gray and "off" or "text")
    r.tier:SetText(x.gray and x.why or x.tier or ""); r.tier:Tone(x.gray and "off" or "dim")
    r.mid:SetText(x.mid or ""); r.num:SetText(x.num or ""); r.num:Tone(x.gray and "off" or x.first and "light" or "text")
    r.bar:SetShown(x.share ~= nil and x.share > 0)
    if x.share then r.bar:SetWidth(math.max(1, 590 * x.share)) end
    r:SetMine(not x.gray and x.name == f.shown)
    K.Tip(r, nil, x.why)
  end), box, nil, 84)
  f.none = F.Empty(box, 420)
  f.foot = F.Text(box, 13.5, "dim", "CENTER"); f.foot:SetPoint("BOTTOMLEFT", 12, 54); f.foot:SetPoint("BOTTOMRIGHT", -12, 54)
  local B = {}
  f.buttons = B
  local function on(fn) return function() act(fn)(p.sel) end end
  B.back = F.Pill(box, L["Back"], function() p.sel = nil; Win:Refresh() end); B.back:SetPoint("BOTTOMLEFT", 12, 12)
  B.confirm = F.Pill(box, L["Confirm winner"], on(function(k) return RL:ConfirmWinner(k) end), true)
  B.rolloff = F.Pill(box, L["Roll off"], on(function(k) return RL:RollOff(k) end), true)
  B.start = F.Pill(box, L["Roll now"], on(function(k) return RL:Roll(k) end), true)
  B.finish = F.Pill(box, L["Finish rolls"], on(function(k) return RL:FinishRolls(k) end), true)
  B.give = F.Pill(box, L["Give item"], on(function(k) return RL:Give(k) end), true)
  B.given = F.Pill(box, L["Handed over"], on(function(k) return RL:MarkGiven(k) end), true)
  B.next = F.Pill(box, L["Next player"], on(function(k) return RL:Next(k) end))
  B.cancel = F.Pill(box, L["Cancel roll"], on(function(k) return RL:CancelRoll(k) end))
  B.undo = F.Pill(box, L["Undo"], on(function(k) return RL:UndoWinner(k) end))
  -- picked by hand: nothing happens before the yes
  B.yes = F.Pill(box, L["Confirm"], function()
    local a = f.ask
    f.ask = nil
    if a then act(a.fn)(a.k) end
  end, true)
  B.no = F.Pill(box, L["Cancel"], function() f.ask = nil; Win:Refresh() end)
  B.more = F.Pill(box, L["More"], function(self)
    local d = RL:Get(p.sel)
    if not d then return end
    local st, o = d.state, {}
    local function add(key, label, off) o[#o + 1] = { value = key, label = label, off = off } end
    if st == "check" then add("again", L["Roll again"]) end
    if (st == "check" or st == "wait") and RL:CanOpen(d) then add("free", L["Open to all"]) end
    if st == "check" or st == "wait" then
      add("other", L["Give to a player"])
      add("bank", RL.run.bank and string.format(L["Guild bank: %s"], RL.run.bank) or L["No bank player is chosen in the set-up."], not RL.run.bank)
      add("de", RL.run.de and string.format(L["Disenchant: %s"], RL.run.de) or L["No disenchanter is chosen in the set-up."], not RL.run.de)
    end
    if d.where == "boss" and st ~= "given" then add("take", L["Inventory / roll later"]) end
    if st ~= "won" and st ~= "given" then add("out", L["Remove from the rolls"]) end
    add("black", L["Open in the small window"])
    K.OpenMenu(self, o, nil, function(key)
      local k = d.k
      if key == "again" then act(function(x) return RL:Roll(x) end)(k)
      elseif key == "free" then act(function(x) return RL:OpenToAll(x) end)(k)
      elseif key == "black" then Win:Close(); Win.black.ShowRoll(HSQ.RaidLootWindows, k)
      elseif key == "other" then
        C_Timer.After(0, function()
          K.OpenMenu(self, F.Players(), nil, function(name)
            f.ask = { k = k, title = L["Given by the master looter"], name = name, fn = function(x)
              local ok, why = RL:ConfirmWinner(x, name, "gift")
              if ok and RL:Get(x) and RL:Get(x).where == "boss" then return RL:Give(x) end
              return ok, why
            end }
            Win:Refresh()
          end)
        end)
      elseif key == "bank" then f.ask = { k = k, title = L["Guild bank"], name = RL.run.bank, fn = function(x) return RL:ConfirmWinner(x, RL.run.bank, "bank") end }
      elseif key == "de" then f.ask = { k = k, title = L["Disenchant"], name = RL.run.de, fn = function(x) return RL:ConfirmWinner(x, RL.run.de, "de") end }
      elseif key == "take" then
        if d.bop then f.ask = { k = k, title = L["Take it anyway"], text = L["These items bind to you when you pick them up. We do not know yet whether the game lets you trade them afterwards."], fn = function(x) return RL:Take(x) end }
        else act(function(x) return RL:Take(x) end)(k) end
      elseif key == "out" then
        f.ask = { k = k, title = L["Remove it from the rolls?"], text = (st == "roll" or st == "count") and L["Are you sure? The roll stops and every roll for it is void."]
          or st == "check" and L["Are you sure? Every roll for it is void."] or L["Are you sure? Nobody can roll for it then."], fn = function(x) p.sel = nil; return RL:Remove(x) end }
      end
      Win:Refresh()
    end)
  end)
  local ORDER = { "yes", "no", "confirm", "rolloff", "start", "finish", "give", "given", "next", "cancel", "undo", "more" }

  function f:Put(d)
    local item, st, show = RL:Item(d), d.state, {}
    if self.ask and self.ask.k ~= d.k then self.ask = nil end
    local x = cardOf(d, p)
    x.onClick, x.button, x.onButton = nil, nil, nil
    self.card:Put(x)
    self.about:SetText(reserved(d, true) or item and item.style == "council" and L["The loot council decides"] or "")
    local rows, counted = HSQ.RaidLootWindows.RollRows(d)
    self.shown = nil
    local foot, tone = "", "dim"
    if self.ask then
      show.yes, show.no = true, true
      foot = self.ask.text or L["Nothing is given until you confirm."]
      if self.ask.name then self.shown = self.ask.name end
    elseif st == "wait" then show.start, show.more = true, true
    elseif st == "roll" or st == "count" then
      show.finish, show.cancel = st == "roll", true
      foot = string.format(L["Rolls that count: %d"], counted) .. (#rows > counted and "    " .. string.format(L["Not counted: %d"], #rows - counted) or "")
    elseif st == "check" then
      show.more = true
      local win, _, tie = RL:Proposed(d)
      foot = L["Nothing is given until you confirm."]
      if tie then show.rolloff, show.next = true, true; foot = L["A tie"] .. ": " .. F.Names(tie, 4)
      elseif win then
        show.confirm, show.next, self.shown = true, #rows > 1, win.name
        local how = RL:HowText(d, win.name) or win.why or ""
        foot = F.Name(win.name) .. (how ~= "" and ": " .. how or "") .. ((win.price or 0) > 0 and ", " .. string.format(L["pays %d"], win.price) or "")
      end
      if (d.unread or 0) > 0 then foot, tone = string.format(L["The game hid %d chat lines. Ask before you confirm."], d.unread), "bad" end
    else
      show.undo, show.more = true, true
      if st == "won" then
        local boss = d.where == "boss"
        show.give, show.given = boss and not d.cannot, not boss or d.cannot or d.note ~= nil
        foot = d.note or boss and L["Confirmed. Give the item from the boss, or trade it later."] or L["Confirmed. It goes into the trade by itself."]
      else foot = L["Handed over."] end
    end
    self.foot:SetText(foot); self.foot:Tone(tone)
    for key, b in pairs(B) do b:SetShown(key == "back" or show[key] == true) end
    self.own:Put(st == "roll" and item or nil)
    local title = self.ask and self.ask.title or COLUMNS[st == "wait" and 1 or (st == "roll" or st == "count") and 2 or st == "check" and 3 or 4].label
    if st == "won" and not self.ask then title = L["Hand over"] end
    box:SetHead(title, self.ask and self.ask.name and F.Name(self.ask.name) or x.sub)
    self.list:SetData(rows)
    self.none:SetShown(#rows == 0)
    self.none:SetText(self.ask and self.ask.name and F.Name(self.ask.name) or st == "wait" and (reserved(d, true) or L["Nobody has rolled yet"]) or L["Nobody has rolled yet"])
    local list = {}
    for _, key in ipairs(ORDER) do if show[key] then table.insert(list, 1, B[key]) end end
    F.Row(list, box, "BOTTOMRIGHT", 12, 12)
  end
  return f
end

---------------------------------------------------------------------------
-- A raider
---------------------------------------------------------------------------
-- My reserves and where I stand, the right half of two of the three faces of this page.
local function buildSide(p)
  local s = CreateFrame("Frame", nil, p); s:SetAllPoints()
  local r = F.Box(s, 478, TOP, 444, 150, L["My reserves"])
  s.res = r
  r.list = F.Into(F.List(r, 56, function(x)
    x.icon = F.Icon(x, 32); x.icon:SetPoint("LEFT", 11, 0)
    x.name = F.Text(x, 14.5); x.name:SetPoint("TOPLEFT", 54, -10); x.name:SetPoint("RIGHT", -120, 0)
    x.sub = F.Text(x, 13, "dim"); x.sub:SetPoint("BOTTOMLEFT", 54, 10); x.sub:SetPoint("RIGHT", -120, 0)
    x.off = F.Pill(x, L["Take it back"], function() if x.data then HSQ.RaidLootRaider:Do(x.data.what, true); Win:Refresh() end end); x.off:SetPoint("RIGHT", -11, 0)
  end, function(x, d)
    local facts = x.icon:Put(d.item)
    x.name:SetText(F.Hex(F.Shades(facts.quality).name, facts.name)); x.sub:SetText(d.sub); x.off:SetShown(d.open)
  end), r)
  r.none = F.Empty(r, 380)
  r.go = F.Pill(r, L["Reserve"], function() Win:Open("reserves") end, true); r.go:SetPoint("BOTTOM", 0, 14)
  local st = F.Box(s, 478, TOP + 160, 444, 198, L["Where I stand"])
  s.stand = st
  st.tiles = {}
  for i = 1, 3 do
    local t = CreateFrame("Frame", nil, st); t:SetSize(132, 62); t:SetPoint("TOPLEFT", 13 + (i - 1) * 143, -46)
    F.Shape(t, "disc", 6, "BACKGROUND", 1):Paint("head")
    t.num = F.Text(t, 22, "light", "CENTER", true); t.num:SetPoint("TOP", 0, -9)
    t.word = F.Text(t, 13, "dim", "CENTER"); t.word:SetPoint("BOTTOM", 0, 8); t.word:SetWidth(126)
    st.tiles[i] = t
  end
  st.last = CreateFrame("Frame", nil, st); st.last:SetPoint("BOTTOMLEFT", 1, 4); st.last:SetPoint("BOTTOMRIGHT", -1, 4); st.last:SetHeight(74)
  st.icon = F.Icon(st.last, 36); st.icon:SetPoint("LEFT", 13, 0)
  st.name = F.Text(st.last, 14.5); st.name:SetPoint("TOPLEFT", 60, -20); st.name:SetPoint("RIGHT", -10, 0)
  st.sub = F.Text(st.last, 13, "dim"); st.sub:SetPoint("BOTTOMLEFT", 60, 20); st.sub:SetPoint("RIGHT", -10, 0)

  function s:Put()
    local v = Reserves:View()
    local rows = {}
    for _, x in ipairs(v and v.my or {}) do
      local others = 0
      for name, list in pairs(v.list or {}) do if name ~= me() then for _, y in ipairs(list) do if x.id and Reserves.Is(y, x.id) then others = others + 1 break end end end end
      local _, src = nil, nil
      if x.id then _, src = Atlas:SourceOf(x.id) end
      rows[#rows + 1] = { item = x, what = x.link or x.id and (Items.Link(x.id) or "item:" .. x.id) or x.name, open = not v.locked,
        sub = (src or "") .. (others > 0 and (src and ". " or "") .. Util.Plural(others, L["1 other wants it"], L["%d others want it"]) or "") }
    end
    r.list:SetData(rows)
    r:SetHead(L["My reserves"], v and string.format(L["%d of %d"], #rows, v.per) or "")
    r.none:SetShown(#rows == 0); r.none:SetText(v and (v.locked and L["The reserves are closed."] or L["You have not reserved anything yet."]) or L["No soft reserves are running."])
    r.go:SetShown(v ~= nil and not v.locked and #rows == 0)
    local team = HSQ.Teams:Default()
    local bal = HSQ.Warmarks:Balance(team, me())
    local place, count = HSQ.Warmarks:Place(team, me())
    local won, last = 0, nil
    for _, e in ipairs(HSQ.LootLog:Entries()) do if e.to == me() then won = won + 1; last = last or e end end
    local T = st.tiles
    T[1].num:SetText(tostring(math.floor((tonumber(bal) or 0) + 0.5))); T[1].word:SetText("Warmarks")
    T[2].num:SetText(place and count and count > 0 and string.format(L["%d of %d"], place, count) or "-"); T[2].word:SetText(L["in line"])
    T[3].num:SetText(tostring(won)); T[3].word:SetText(L["items won"])
    st.last:SetShown(last ~= nil)
    if last then
      local facts = st.icon:Put({ id = last.item, link = last.link })
      st.name:SetText(F.Hex(F.Shades(facts.quality).name, facts.name))
      st.sub:SetText(string.format(L["I won it on %s"], date("%d.%m.%Y", last.t)) .. (last.boss and ". " .. last.boss or ""))
    end
  end
  return s
end

local function buildRaider(p)
  local f = CreateFrame("Frame", nil, p); f:SetAllPoints()
  local c = F.Card(f, 448, HIGH, 130, 92); c:SetPoint("TOPLEFT", 18, -TOP)
  c.size = 21; c.sub:SetFont(K.FontFile(), 15, ""); c.state:SetFont(K.FontFile(), 15, "")
  c.state:SetWordWrap(true)
  f.card = c
  f.own = answers(c, true); f.own:SetPoint("BOTTOM", 0, 24)
  f.wait = F.Box(f, 18, TOP, 448, HIGH, L["Up for loot"])
  f.wait.none = F.Empty(f.wait, 360)
  function f:Put()
    local it = HSQ.RaidLootRaider:Current()
    if not it then -- (an item somebody else may roll for is shown as well)
      for _, x in pairs(Session.current and Session.current.items or {}) do if x.live and not x.awarded and (not it or x.i > it.i) then it = x end end
    end
    self.item = it
    c:SetShown(it ~= nil); self.wait:SetShown(it == nil)
    if not it then
      local s = Session.current
      self.wait:SetHead(L["Up for loot"], "")
      self.wait.none:SetText(s and s.owner and string.format(L["%s hands out the loot. The next item shows here as soon as it is up."], F.Name(s.owner)) or L["The next item shows here as soon as it is up."])
      return
    end
    local worn = {}
    for _, id in ipairs(Session:Worn(it) or {}) do worn[#worn + 1] = F.ItemName(id) end
    local roll = it.myRoll or it.responses[me()] and it.responses[me()].roll
    local n = it.reservers and Util.Count(it.reservers) or 0
    local how = it.style == "council" and L["The loot council decides"] or it.style == "sr" and Win.ReservedText(it, n)
      or bidding(it) and L["The highest bid wins"] or it.only and L["Hard reserved"] or it.boss or ""
    if it.awarded then how = it.awarded.to == me() and L["You won!"] or string.format(L["Won by %s"], F.Name(it.awarded.to))
    elseif it.myResponse == "pass" then how = L["You passed."]
    elseif it.myResponse or roll then how = bidding(it) and L["Your bid is in."] or roll and string.format(L["You rolled %d."], roll) or L["Your answer is in."]
    elseif not HSQ.RaidLootRaider.Mine(it) then how = L["Only those who reserved it can roll."] end
    c:Put({ item = it.desc and it.desc.name and { id = it.id, link = it.link, name = it.desc.name, quality = it.desc.quality, icon = it.desc.icon } or { id = it.id, link = it.link },
      sub = #worn > 0 and string.format(L["You wear %s"], table.concat(worn, ", ")) or it.boss or "", state = how, gold = mayAnswer(it) or it.awarded and it.awarded.to == me() })
    self.own:Put(it)
    self:Clock()
  end
  function f:Clock()
    local it = self.item
    local left = it and not it.awarded and not it.closed and Session:TimeLeft(it) or nil
    c.time:SetShown(left ~= nil and left > 0)
    if left and left > 0 then c.time:SetWidth(math.max(1, 428 * left / math.max(left, it.ending and RL.COUNT_FROM or tonumber(it.secs) or 30))) end
  end
  return f
end

---------------------------------------------------------------------------
-- No loot runs: what to do, and the last raid
---------------------------------------------------------------------------
local function buildIdle(p)
  local f = CreateFrame("Frame", nil, p); f:SetAllPoints()
  local b = F.Box(f, 18, TOP, 448, HIGH, L["No raid loot is running"])
  f.lines = {}
  local function line(i, sign, title, text, button, fn, gold)
    local r = CreateFrame("Frame", nil, b); r:SetPoint("TOPLEFT", 1, -F.HEAD - (i - 1) * 80); r:SetPoint("RIGHT", -1, 0); r:SetHeight(80)
    F.Sign(r, sign, 24, "gold"):SetPoint("LEFT", 16, 0)
    r.button = F.Pill(r, button, fn, gold); r.button:SetPoint("RIGHT", -12, 0)
    r.title = F.Text(r, 15, "text", "LEFT", true); r.title:SetPoint("TOPLEFT", 54, -12); r.title:SetPoint("RIGHT", r.button, "LEFT", -8, 0); r.title:SetText(title)
    r.text = F.Text(r, 13, "dim"); r.text:SetWordWrap(true); r.text:SetPoint("TOPLEFT", 54, -32); r.text:SetPoint("RIGHT", r.button, "LEFT", -8, 0); r.text:SetText(text)
    if i < 4 then local l = F.Line(r, "thin"); l:SetPoint("BOTTOMLEFT"); l:SetPoint("BOTTOMRIGHT") end
    f.lines[i] = r
    return r
  end
  line(1, "dice", L["You lead a raid"], L["Choose who hands out and how the loot is decided."], L["Set up loot"], function() HSQ.RaidLootSetup:Open() end, true)
  line(2, "people", L["Try it alone"], L["A practice raid with made-up raiders. Nobody hears of it and nothing is recorded."], L["Practice"], function(self) Win:Practice(self) end)
  line(3, "swords", L["Look before the raid"], L["Every boss and what it drops. Put what you want on your Wishlist."], L["Loot Atlas"], function() Win:Open("atlas") end)
  line(4, "scales", L["How your guild decides"], L["The loot rules of your team, line by line."], L["Rules"], function() Win:Open("rules") end)
  local r = F.Box(f, 478, TOP, 444, HIGH, L["The last raid"])
  f.last = r
  r.list = F.Into(F.List(r, 46, function(x)
    x.icon = F.Icon(x, 30); x.icon:SetPoint("LEFT", 11, 0)
    x.name = F.Text(x, 14.5); x.name:SetPoint("TOPLEFT", 52, -7); x.name:SetPoint("RIGHT", -10, 0)
    x.sub = F.Text(x, 13, "dim"); x.sub:SetPoint("BOTTOMLEFT", 52, 7); x.sub:SetPoint("RIGHT", -10, 0)
  end, function(x, e)
    local facts = x.icon:Put({ id = e.item, link = e.link })
    x.name:SetText(F.Hex(F.Shades(facts.quality).name, facts.name)); x.sub:SetText(F.Name(e.to, e.class) .. (e.boss and ", " .. e.boss or ""))
  end), r)
  r.none = F.Empty(r, 340); r.none:SetText(L["Nothing yet. Everything your raids hand out is written down here by itself."])
  function f:Put()
    local night = HSQ.LootLog:Nights()[1]
    local rows = {}
    for _, boss in ipairs(night and night.bosses or {}) do for _, e in ipairs(boss.items) do rows[#rows + 1] = e end end
    r:SetHead(night and night.zone or L["The last raid"], night and date("%d.%m.%Y", night.t) or "")
    r.list:SetData(rows); r.none:SetShown(#rows == 0)
    local can = HSQ.RaidLootSetup:Wanted() and RL:AmLeader()
    self.lines[1].button:SetUsable(can, L["You need to lead a raid, or a group with Master Looter, to set up its loot."])
  end
  return f
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
-- A practice raid, by the system picked from the list at the button.
function Win:Practice(owner)
  local o = {}
  for _, s in ipairs(RL:Systems(nil)) do o[#o + 1] = { value = s.key, label = s.label } end
  K.OpenMenu(owner, o, nil, function(sys)
    if RL:Active() and not RL.run.practice then self:Say(false, L["A raid's loot is running. End it first."]); return end
    local setup = RL:Saved(nil)
    setup.sys, setup.looter = sys, HSQ.Members.me
    HSQ.RaidLootSetup:Practice(setup)
  end)
end

-- Which face: "master", "raider" or "idle".
local function face()
  if RL.run and (RL:Active() or #RL:Drops({ won = true }) > 0) then return "master" end
  local s = Session.current
  if s and s.owner ~= me() or Reserves:View() then return "raider" end
  return "idle"
end

local function boss(b) Win:Open("atlas", { place = Win.scenePlace, boss = b.name }) end

Win:Page("tonight", {
  events = { "RAID_LOOT_CHANGED", "LOOT_SESSION_CHANGED", "RESERVES_CHANGED", "ATLAS_NAMES", "LEDGER_CHANGED", "LOOT_LOG_CHANGED" },
  build = function(p)
    p.columns, p.detail = buildColumns(p), buildDetail(p)
    p.raider, p.side, p.idle = buildRaider(p), buildSide(p), buildIdle(p)
    p.ending = F.Pill(p, L["End raid"], function() HSQ.RaidLootWindows:ShowEnd() end)
    p.start = F.Pill(p, L["Practice: a boss dies"], function() RL:PracticeBoss(); Win:Refresh() end, true)
    p.rules = F.Pill(p, L["How this raid decides"], function() Win:Open("rules") end)
    p.setup = F.Pill(p, L["Change the rules"], function() HSQ.RaidLootSetup:Open(true) end)
  end,
  refresh = function(p)
    local kind = face()
    if p.opts and p.opts.k then p.sel = p.opts.k end
    p.opts = nil
    local d = kind == "master" and p.sel and RL:Get(p.sel) or nil
    if not d then p.sel = nil end
    local inst = Win:Raid()
    Win.scenePlace = inst and inst.name
    local run, name = RL.run, inst and Atlas:DisplayName(inst) or L["Tonight"]
    Win:Scene(Win:Painting(inst, run and run.zone), Win:Bosses(inst), boss)
    p.columns:SetShown(kind == "master" and not d); p.detail:SetShown(d ~= nil)
    p.raider:SetShown(kind == "raider"); p.side:SetShown(kind == "raider"); p.idle:SetShown(kind == "idle")
    local active = RL:Active() or false
    p.ending:SetShown(kind == "master"); p.ending:SetLabel(run and run.practice and L["End practice"] or active and L["End raid"] or L["Tonight's loot"])
    p.setup:SetShown(kind == "master" and active and not run.practice)
    p.start:SetShown(kind == "master" and active and run.practice ~= nil and #RL:Drops() == 0)
    p.rules:SetShown(kind == "raider")
    local sub
    if kind == "master" then
      sub = (run.practice and L["Practice raid"] .. ", " or "") .. Util.Plural(#(RL:Players()), L["1 player"], L["%d players"]) .. ", " .. RL:SystemLabel(run.sys)
      if d then p.detail:Put(d) else p.columns:Put() end
    elseif kind == "raider" then
      local owner = Session.current and Session.current.owner or Reserves.remote and Reserves.remote.owner
      sub = owner and string.format(L["Loot master: %s"], F.Name(owner)) or ""
      p.raider:Put(); p.side:Put()
    else
      sub = inst and Util.Plural(#Win:Bosses(inst), L["1 boss"], L["%d bosses"]) or ""
      p.idle:Put()
    end
    Win:Head(name, sub, { p.ending, p.setup, p.start, p.rules })
  end,
  tick = function(p)
    if p.raider:IsShown() then p.raider:Clock(); return end
    if p.idle:IsShown() then return end
    for _, d in ipairs(RL:Drops()) do if d.state == "roll" or d.state == "count" then p:Refresh(); return end end
  end,
})
