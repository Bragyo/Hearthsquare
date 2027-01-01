-- Raid loot, the hands: what lies on the boss, taking it along, handing it to the
-- winner from the boss, and putting won items into the trade window by itself.
-- The last click on Trade is always the player's (the game wants that).
local _, HSQ = ...
local RaidLoot, L, Util, Items = HSQ.RaidLoot, HSQ.L, HSQ.Util, HSQ.Items

RaidLoot.HAND_CHECK = 2   -- seconds before looking whether the game took a hand-over
RaidLoot.TRADE_WAIT = 0.6 -- a moment for the trade window to be ready
RaidLoot.TRADE_CHECK = 1.5 -- after a trade: the bags are up to date
local BOP = 1             -- "binds when picked up" in the game's item facts

local trade -- the open trade with somebody I owe: { who, drops, put, had }
RaidLoot.corpse = nil     -- { name, others = lesser things on it } while a boss is open

local function clean(v) if Util.IsSecret(v) then return nil end return v end

-- Am I the one who hands out? The player the set-up names, or the game's master looter.
function RaidLoot:AmLooter()
  local run = self.run
  if not self:Active() then return false end
  local who = HSQ.Raids.MasterLooter()
  if who then return who == HSQ.Members.me end
  return run.looter == HSQ.Members.me
end

---------------------------------------------------------------------------
-- The boss
---------------------------------------------------------------------------
local function slotItem(slot)
  local okL, link = pcall(GetLootSlotLink, slot)
  local okI, _, _, _, _, quality = pcall(GetLootSlotInfo, slot)
  link, quality = okL and clean(link) or nil, okI and clean(quality) or nil
  return type(link) == "string" and link or nil, type(quality) == "number" and quality or nil
end

-- Which body a thing lies on, when the game says it.
local function source(slot)
  if type(_G.GetLootSourceInfo) ~= "function" then return nil end
  local ok, guid = pcall(_G.GetLootSourceInfo, slot)
  guid = ok and clean(guid) or nil
  return type(guid) == "string" and guid or nil
end

-- Things taken off the list while they lay on a boss: opening it again does not
-- bring them back. run.out = { { id, src, boss, t } }
RaidLoot.OUT_FOR = 900 -- seconds, when the game does not say which body it was
local function wasRemoved(run, id, src, boss, used)
  for i, x in ipairs(run.out or {}) do
    if not used[i] and x.id == id then
      local same
      if src and x.src then same = src == x.src else same = x.boss == boss and Util.Now() - (x.t or 0) < RaidLoot.OUT_FOR end
      if same then used[i] = true; return i end
    end
  end
end
function RaidLoot:LeaveOnBoss(d)
  local run = self.run
  if run.practice then return end
  run.out = run.out or {}
  run.out[#run.out + 1] = { id = d.id, src = d.src, boss = d.boss, t = Util.Now() }
  -- (on the open boss it is one of the other things now: "Take the rest" takes it along)
  local c = self.corpse
  if c and d.slot then
    c.left = c.left or {}
    c.left[d.slot], c.others = d.link, (c.others or 0) + 1
  end
end

-- Reads what lies there. Every item of the chosen quality becomes a drop; one
-- seen before (the boss was opened again) is the same drop. Returns how many,
-- how many other things there are, and those taken off the list (slot -> link).
function RaidLoot:ReadCorpse()
  local run = self.run
  local n = _G.GetNumLootItems and _G.GetNumLootItems() or 0
  local others, mine, taken, left, used = 0, 0, {}, {}, {}
  for slot = 1, n do
    local link, quality = slotItem(slot)
    local id = link and Items.IdFromLink(link)
    if id and quality and quality >= run.minQ then
      local d
      for _, x in ipairs(self:Drops()) do
        if x.id == id and x.where == "boss" and x.state ~= "given" and not taken[x.k] then d = x; break end
      end
      local src, boss = source(slot), HSQ.LootLog:BossFor(id)
      if not d and wasRemoved(run, id, src, boss, used) then left[slot], others = link, others + 1
      else d = d or self:AddDrop(link, { where = "boss", boss = boss }) end
      if d then
        d.src = src or d.src
        d.slot, taken[d.k], mine = slot, true, mine + 1
        d.cannot, d.note = nil, nil
        d.bop = d.bop or Items.Describe(link).bind == BOP or nil
      end
    else
      others = others + 1
    end
  end
  return mine, others, left
end

-- The game's loot window stays open behind ours (closing it would close the
-- boss): it is made invisible and takes no clicks until the loot is closed.
-- The window fades in as it opens and ends fully visible whatever its own alpha
-- was, so what is hidden is everything inside it, not only the window.
local quiet, pale
local function parts(f, fn)
  if f.GetChildren then for _, c in ipairs({ f:GetChildren() }) do fn(c) end end
  if f.GetRegions then for _, c in ipairs({ f:GetRegions() }) do fn(c) end end
end
local function eachChild(f, fn, depth)
  fn(f)
  if depth > 8 or not f.GetChildren then return end
  for _, c in ipairs({ f:GetChildren() }) do eachChild(c, fn, depth + 1) end
end
function RaidLoot:QuietGame(on)
  local f = _G.LootFrame
  if not (f and f.SetAlpha) then return end
  if on then
    quiet, pale = quiet or {}, pale or {}
    f:SetAlpha(0)
    parts(f, function(c)
      if c.SetAlpha and c.GetAlpha then
        if pale[c] == nil then pale[c] = c:GetAlpha() or 1 end
        c:SetAlpha(0)
      end
    end)
    eachChild(f, function(c)
      if c.IsMouseEnabled and c:IsMouseEnabled() and not (c.IsProtected and c:IsProtected()) then quiet[c] = true; c:EnableMouse(false) end
    end, 0)
  elseif quiet then
    for c in pairs(quiet) do c:EnableMouse(true) end
    for c, a in pairs(pale) do c:SetAlpha(a) end
    quiet, pale = nil, nil
    f:SetAlpha(1)
  end
end

function RaidLoot:OnLootOpened()
  self:QuietGame(false) -- (this one may be the game's own again)
  if not self:Active() or self.run.practice or not self:AmLooter() then return end
  local n, others, left = self:ReadCorpse()
  if n == 0 then return end -- nothing for the raid: the game's own window as always
  self.corpse = { name = HSQ.Atlas and HSQ.Atlas:BossNow() or nil, others = others, left = left }
  -- our window first; only when it is really up does the game's step back
  local shown = HSQ.SafeCall(function() return HSQ.RaidLootWindows:ShowBoss() end)
  if shown == false or not HSQ.RaidLootWindows:BossShown() then return end
  self:QuietGame(true)
  C_Timer.After(0, function() if RaidLoot.corpse then RaidLoot:QuietGame(true) end end) -- (its rows may come a moment later)
end

function RaidLoot:OnSlotCleared(slot)
  if not self.run then return end
  local c = self.corpse
  if c and c.left and c.left[slot] then
    c.left[slot], c.others = nil, math.max(0, (c.others or 0) - 1)
    self:Changed()
    return
  end
  for _, d in pairs(self.run.drops) do
    if d.slot == slot and d.where == "boss" then
      d.slot = nil
      if d.giving then d.state, d.where, d.giving = "given", "gone", nil
      else
        d.where, d.taking = "bags", nil
        if d.state == "won" then
          if d.to == HSQ.Members.me then d.state = "given" else self:TellWinner(d) end
        end
      end
      self:Changed()
      return
    end
  end
end

function RaidLoot:OnLootClosed()
  -- (a moment later: the game's window still fades out)
  C_Timer.After(0.5, function() if not RaidLoot.corpse then RaidLoot:QuietGame(false) end end)
  if not self.corpse then return end
  self.corpse = nil
  for _, d in pairs(self.run and self.run.drops or {}) do d.slot, d.taking = nil, nil end
  self:Changed()
end

local function candidate(slot, name)
  if type(_G.GetMasterLootCandidate) ~= "function" then return nil end
  for c = 1, 40 do
    local ok, who = pcall(_G.GetMasterLootCandidate, slot, c)
    who = ok and clean(who) or nil
    if who and Util.FullName(who) == name then return c end
  end
end

-- One thing of the open boss into my own bags.
local function pocket(slot)
  local c = candidate(slot, HSQ.Members.me)
  if not (c and pcall(_G.GiveMasterLoot, slot, c)) then pcall(_G.LootSlot, slot) end
end

-- "Take the rest": the lesser things, the gold, and what was taken off the list.
function RaidLoot:TakeOthers()
  local run = self.run
  if not self.corpse then return end
  local left = self.corpse.left or {}
  for slot = 1, _G.GetNumLootItems and _G.GetNumLootItems() or 0 do
    local link, quality = slotItem(slot)
    if left[slot] then pocket(slot)
    elseif not (link and quality and quality >= run.minQ) then pcall(_G.LootSlot, slot) end
  end
  self.corpse.others = 0
  self:Changed()
end

-- "Inventory / roll later": into my bags.
function RaidLoot:Take(k)
  local d = self:Get(k)
  if not d or d.where ~= "boss" then return false end
  if self.run.practice then d.where = "bags"; self:Changed(); return true end
  if not d.slot then return false, L["Open the boss again first."] end
  d.taking = true
  pocket(d.slot)
  return true
end

-- "Give item": from the boss when it is open and the game allows it, else a trade.
function RaidLoot:Give(k)
  local d = self:Get(k)
  if not d or d.state ~= "won" then return false end
  if self.run.practice then d.state = "given"; self:Changed(); return true end
  if d.where == "boss" then
    if not d.slot then return false, L["Open the boss again, or take the item along and trade it."] end
    local c = candidate(d.slot, d.to)
    if not c then d.cannot = true; return false, L["The game does not offer this player for this item. Take it along and trade it."] end
    d.giving = true
    local slot = d.slot
    pcall(_G.GiveMasterLoot, slot, c)
    C_Timer.After(self.HAND_CHECK, function()
      if not d.giving then return end
      d.giving = nil
      local link = slotItem(slot)
      if link and Items.IdFromLink(link) == d.id then
        d.note = L["The game did not hand it over (full bags, or too far away)."]
      else
        d.state, d.where, d.slot = "given", "gone", nil
      end
      RaidLoot:Changed()
    end)
    return true
  end
  -- from my bags: into the trade that is open, else open one when they stand here, and remind them
  if trade and not trade.shut and trade.who == d.to then
    trade.drops = self:OwedTo(d.to)
    self:FillTrade()
    return true
  end
  local unit = self:UnitOf(d.to)
  if unit and _G.InitiateTrade then pcall(_G.InitiateTrade, unit) end
  self:TellWinner(d)
  return true
end

function RaidLoot:UnitOf(name)
  local kind, n = "party", 4
  if IsInRaid() then kind, n = "raid", 40 end
  for i = 1, n do if Util.UnitName(kind .. i) == name then return kind .. i end end
end

---------------------------------------------------------------------------
-- Trades that fill themselves
---------------------------------------------------------------------------
-- What this player still gets from me.
function RaidLoot:OwedTo(name)
  local out = {}
  if not self.run or self.run.practice or not name then return out end
  for _, d in ipairs(self:Drops({ won = true })) do if d.to == name and d.where == "bags" then out[#out + 1] = d end end
  return out
end

-- Where an item lies in my bags; used = places already taken for this trade.
local function find(id, used)
  local C = _G.C_Container
  if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return nil end
  for bag = 0, 5 do
    local ok, n = pcall(C.GetContainerNumSlots, bag)
    n = ok and clean(n) or 0
    for slot = 1, type(n) == "number" and math.min(n, 200) or 0 do
      local ok2, x = pcall(C.GetContainerItemInfo, bag, slot)
      if ok2 and type(x) == "table" and clean(x.itemID) == id and not clean(x.isLocked) and not used[bag .. ":" .. slot] then
        return { bag = bag, slot = slot, id = id }
      end
    end
  end
end

-- How many of an item my bags hold (one lying in the trade window still counts); nil: cannot be read.
local function have(id)
  local C = _G.C_Container
  if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return nil end
  local sum = 0
  for bag = 0, 5 do
    local ok, n = pcall(C.GetContainerNumSlots, bag)
    n = ok and clean(n) or 0
    for slot = 1, type(n) == "number" and math.min(n, 200) or 0 do
      local ok2, x = pcall(C.GetContainerItemInfo, bag, slot)
      if ok2 and type(x) == "table" and clean(x.itemID) == id then sum = sum + 1 end
    end
  end
  return sum
end

---------------------------------------------------------------------------
-- The plus: an item put on the list by hand
---------------------------------------------------------------------------
-- How many of an item are on the list as lying in my bags.
local function listed(self, id)
  local n = 0
  for _, d in ipairs(self:Drops()) do if d.id == id and d.where == "bags" and not d.hand and d.state ~= "given" then n = n + 1 end end
  return n
end

-- What can be added: things taken off the list that still lie on the open boss,
-- then the better things in my bags that are not on the list yet.
function RaidLoot:Addable()
  local out, bags, skip = {}, {}, {}
  for slot, link in pairs(self.corpse and self.corpse.left or {}) do out[#out + 1] = { slot = slot, link = link, id = Items.IdFromLink(link) } end
  table.sort(out, function(a, b) return a.slot < b.slot end)
  local C = _G.C_Container
  if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return out end
  for bag = 0, 5 do
    local ok, n = pcall(C.GetContainerNumSlots, bag)
    n = ok and clean(n) or 0
    for slot = 1, type(n) == "number" and math.min(n, 200) or 0 do
      local ok2, x = pcall(C.GetContainerItemInfo, bag, slot)
      local id, q = ok2 and type(x) == "table" and clean(x.itemID) or nil, ok2 and type(x) == "table" and clean(x.quality) or nil
      if id and type(q) == "number" and q >= 2 then
        skip[id] = skip[id] or listed(self, id)
        if skip[id] > 0 then skip[id] = skip[id] - 1
        else
          local link = clean(x.hyperlink)
          bags[#bags + 1] = { id = id, link = type(link) == "string" and link or id, quality = q, bound = clean(x.isBound) == true, at = bag * 1000 + slot }
        end
      end
    end
  end
  table.sort(bags, function(a, b) if a.quality ~= b.quality then return a.quality > b.quality end return a.at < b.at end)
  for _, x in ipairs(bags) do out[#out + 1] = x end
  return out
end

-- Onto the list. slot: it lies on the open boss. Returns the drop, or nil and why not.
function RaidLoot:AddByHand(link, slot)
  if not self:Active() then return nil end
  local run, id = self.run, Items.IdFromLink(link)
  if not id then return nil, L["This item could not be put up."] end
  if run.n >= self.MAX_DROPS then return nil, L["The list is full."] end
  local c = self.corpse
  if slot and c and c.left and c.left[slot] then
    local boss, src = HSQ.LootLog:BossFor(id), source(slot)
    local i = wasRemoved(run, id, src, boss, {})
    if i then table.remove(run.out, i) end
    c.left[slot], c.others = nil, math.max(0, (c.others or 0) - 1)
    local d = self:AddDrop(link, { where = "boss", boss = boss, slot = slot })
    if not d then return nil, L["This item could not be put up."] end
    d.src, d.bop = src, Items.Describe(link).bind == BOP or nil
    self:Changed()
    return d
  end
  -- (typed by name and not in my bags: the list says so)
  local free = (have(id) or 0) - listed(self, id)
  local d = self:AddDrop(link)
  if not d then return nil, L["This item could not be put up."] end
  d.hand = free <= 0 or nil
  self:Changed()
  return d
end

-- Words from the plus: an item of my bags by its name, else one Hearthsquare knows.
function RaidLoot:FindItem(words)
  words = Util.Trim(words or "")
  local link = Items.LinksIn(words)[1]
  if link then return link end
  if #words < 3 then return nil, L["Shift-click the item, or write more of its name."] end
  local want, hit, n = words:lower(), nil, 0
  for _, x in ipairs(self:Addable()) do
    local name = Items.Describe(x.link).name
    if name and name:lower():find(want, 1, true) then
      if not hit or hit.id ~= x.id then n = n + 1 end
      hit = hit or x
    end
  end
  if n == 1 then return hit.link, nil, hit.slot end
  local id, known, why = HSQ.Reserves:Resolve(words)
  if id then return known or id end
  return nil, why or L["Hearthsquare does not know this item. Shift-click it instead."]
end

---------------------------------------------------------------------------
-- The trade that fills itself, continued
---------------------------------------------------------------------------
-- Puts what is owed into the open trade. The bags can be busy for a moment, so
-- what is missing is tried once more before it says so.
function RaidLoot:FillTrade(last)
  local t = trade
  if not t then return 0 end
  local QM = HSQ.Quartermaster
  if t.shut then return 0 end
  local C = _G.C_Container
  local _, free, readable = QM.ReadWindow()
  if not readable then return 0 end
  local used, n, inside, missing = {}, 0, {}, false
  for _, d in ipairs(t.put) do inside[d] = true end
  t.had = t.had or {}
  for _, d in ipairs(t.drops) do if not inside[d] then
    t.had[d.id] = t.had[d.id] or have(d.id)
    local at = find(d.id, used)
    if not free[1] then
      d.note = L["The trade window is full."]
    elseif at then
      used[at.bag .. ":" .. at.slot] = true
      if QM.Place(C, at, free[1]) then
        table.remove(free, 1)
        t.put[#t.put + 1] = d
        d.note = nil
        n = n + 1
      else
        d.note = L["The game does not let this item be traded."]
      end
    else
      d.note = L["Not found in your bags."]
    end
    missing = missing or d.note ~= nil
  end end
  self:Changed()
  if missing and not last then
    C_Timer.After(1, function() if trade == t then RaidLoot:FillTrade(true) end end)
    return n
  end
  -- (the loot window is out of the way during a trade: say why something stays behind)
  for _, d in ipairs(t.drops) do if d.note then HSQ:Print((d.link or d.name or "") .. " " .. d.note) end end
  return n
end

function RaidLoot:OnTradeShow()
  trade = nil
  local who = Util.UnitName("NPC")
  local owed = self:OwedTo(who)
  if #owed == 0 then return end
  local t = { who = who, drops = owed, put = {} }
  trade = t
  -- (the guild's supplies for the same player go in first)
  local wait = self.TRADE_WAIT
  if HSQ.Quartermaster:Trade() then wait = wait + 1.5 end
  C_Timer.After(wait, function() if trade == t then RaidLoot:FillTrade() end end)
end

function RaidLoot:OnTradeNotice(kind, text)
  local t = trade
  if not t then return end
  local done, cancelled = HSQ.Quartermaster.TradeNotice(kind, text)
  if not done and not cancelled then return end
  trade = nil
  if not done then return end
  -- The bags say what really went: an item taken out of the window again is still owed.
  C_Timer.After(self.TRADE_CHECK, function()
    for _, d in ipairs(t.put) do
      local before, now = t.had[d.id], have(d.id)
      if d.state == "won" and (before == nil or now == nil or now < before) then
        d.state, d.where, d.note = "given", "gone", nil
        if before then t.had[d.id] = before - 1 end
      end
    end
    RaidLoot:Changed()
  end)
end

function RaidLoot:EnableHands()
  HSQ:OnWoW("LOOT_OPENED", function() RaidLoot:OnLootOpened() end)
  HSQ:OnWoW("LOOT_SLOT_CLEARED", function(slot) RaidLoot:OnSlotCleared(slot) end)
  HSQ:OnWoW("LOOT_CLOSED", function() RaidLoot:OnLootClosed() end)
  HSQ:OnWoW("TRADE_SHOW", function() RaidLoot:OnTradeShow() end)
  HSQ:OnWoW("TRADE_CLOSED", function()
    local t = trade
    if t then t.shut = true end
    C_Timer.After(5, function() if trade == t then trade = nil end end)
  end)
  HSQ:OnWoW("UI_INFO_MESSAGE", function(kind, text) RaidLoot:OnTradeNotice(kind, text) end)
end

---------------------------------------------------------------------------
-- Somebody else hands out: the leader's set-up goes to their Hearthsquare
---------------------------------------------------------------------------
RaidLoot.HAND_WAIT = 6
local asked -- { to, done } while I wait for the answer
function RaidLoot:HandTo(name, setup, done)
  local blocked = {}
  for id in pairs(setup.blocked or {}) do if #blocked < 60 then blocked[#blocked + 1] = id end end
  local d = self:Clean(setup)
  d.blocked, d.team, d.hard = blocked, setup.team, RaidLoot.PackHard(setup.hard)
  local me = { to = name, done = done }
  asked = me
  HSQ.Comm:Send("YL", { d = d }, "WHISPER", name, "ALERT")
  C_Timer.After(self.HAND_WAIT, function()
    if asked == me then asked = nil; done(false) end
  end)
end

HSQ.Comm:Register("YL", function(m, sender, channel)
  if type(m) ~= "table" or type(m.d) ~= "table" or channel ~= "WHISPER" then return end
  -- only the leader of my raid gives me the loot
  if HSQ.Raids.GroupRole(sender) ~= 2 then return end
  if RaidLoot:Active() and not RaidLoot.run.practice then return end
  local set = {}
  for _, id in ipairs(type(m.d.blocked) == "table" and m.d.blocked or {}) do if type(id) == "number" then set[id] = true end end
  m.d.blocked = set
  local setup = RaidLoot:Clean(m.d)
  local team = type(m.d.team) == "string" and HSQ.DB:GuildKey() and HSQ.Teams:Get(m.d.team) and m.d.team or nil
  setup.team, setup.looter = team, HSQ.Members.me
  if RaidLoot.BY_KEY[setup.sys].guild and not (team and HSQ.Session:CanRun(team)) then return end -- (no answer: the leader's own addon runs it)
  HSQ.Comm:Send("YK", { ok = true }, "WHISPER", sender, "ALERT")
  HSQ:Print(string.format(L["%s made you master looter. Hearthsquare runs the loot from your side."], sender))
  HSQ.RaidLootSetup:Begin(setup, true)
end, "RaidLoot")

HSQ.Comm:Register("YK", function(_, sender)
  local a = asked
  if a and a.to == sender then asked = nil; a.done(true) end
end, "RaidLoot")
