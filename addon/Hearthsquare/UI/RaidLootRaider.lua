-- Raid loot, the raider's side: a small card for the item that is up, and the
-- window to reserve in. Also the list of items the leader blocks, which is the
-- same item list with another button.
local _, HSQ = ...
local Raider = HSQ:NewModule("RaidLootRaider")
local K, L, Util, RL = HSQ.BlackKit, HSQ.L, HSQ.Util, HSQ.RaidLoot
local Session, Reserves, Atlas, Items, Settings = HSQ.Session, HSQ.Reserves, HSQ.Atlas, HSQ.Items, HSQ.Settings

Raider.WON_SHOWN = 10 -- seconds the result stays

local function fight() return _G.InCombatLockdown ~= nil and _G.InCombatLockdown() and true or false end

---------------------------------------------------------------------------
-- The card
---------------------------------------------------------------------------
-- May I answer? Reserved items are for the players who reserved them.
local function mine(item)
  if item.only and not item.loose and not item.only[HSQ.Members.me] then return false end -- (hard reserved for others)
  if item.style == "sr" then return item.reservers == nil or item.reservers[HSQ.Members.me] == true end
  return item.style ~= "hard" and item.style ~= "give" and item.style ~= "group"
end

Raider.Mine = mine

-- The item the card is about: the one that is up, else the last one decided.
function Raider:Current()
  local s = Session.current
  if not s or not s.items then return nil end
  local up, done
  for i, item in pairs(s.items) do
    if item.live and (mine(item) or item.awarded and item.awarded.to == HSQ.Members.me) then
      if item.awarded then
        if self.wonAt and self.wonAt[item] and (not done or i > done.i) and GetTime() - self.wonAt[item] < self.WON_SHOWN then done = item end
      elseif not up or i > up.i then up = item end
    end
  end
  return up or done
end

local function buildCard()
  local f = K.Panel("Card", 330, 122, { "CENTER", 300, -120 })
  K.Dress(f)
  local drag = CreateFrame("Frame", nil, f); drag:SetAllPoints()
  K.Movable(f, drag, "Card")
  local top = CreateFrame("Frame", nil, f); top:SetAllPoints(); top:SetFrameLevel((drag:GetFrameLevel() or 1) + 2)
  -- light in the item's own color, gold for what I won
  local lit = CreateFrame("Frame", nil, f); lit:SetPoint("TOPLEFT", 1, -1); lit:SetPoint("BOTTOMRIGHT", -1, 1)
  if lit.SetClipsChildren then lit:SetClipsChildren(true) end
  f.scene = K.Scene(lit, 1)
  f.wipe = K.Soft(lit, "wipe", "text", 0.2, "BACKGROUND", 3); f.wipe:SetAllPoints()
  f.glow = K.Soft(lit, "glow", "text", 0.5, "BACKGROUND", 4); f.glow:SetSize(130, 130); f.glow:SetPoint("CENTER", lit, "TOPLEFT", 32, -32)
  f.sweep = K.Sweep(lit)
  K.Styled(function() if f:IsShown() then f:Refresh() end end)
  f.item = K.Item(top, 42, 15); f.item:SetPoint("TOPLEFT", 12, -12)
  f.item.name:ClearAllPoints(); f.item.name:SetPoint("TOPLEFT", f.item, "TOPRIGHT", 10, -3); f.item.name:SetPoint("RIGHT", f, "RIGHT", -34, 0)
  f.sub = K.Text(top, 13, "dim"); f.sub:SetPoint("BOTTOMLEFT", f.item, "BOTTOMRIGHT", 10, 3); f.sub:SetPoint("RIGHT", f, "RIGHT", -12, 0)
  f.x = K.IconButton(top, "close", 12, function() if f.shownItem then f.shownItem.myHidden = true end; f:Hide() end, L["Close"])
  f.x:SetPoint("TOPRIGHT", -5, -5)
  f.text = K.Text(top, 13, "text"); f.text:SetPoint("BOTTOMLEFT", 14, 18); f.text:SetPoint("RIGHT", -14, 0)
  local function answer(tier) return function()
    local it = f.shownItem
    if it then Session:Respond(it.i, tier, f.bidding and tier == "ms" and { bid = tonumber(f.bid.edit:GetText() or "") or 0 } or nil) end
  end end
  f.ms = K.Button(top, L["Main spec"], function()
    local it = f.shownItem
    if not it then return end
    local least = f.bidding and tonumber(it.minBid)
    if least and (tonumber(f.bid.edit:GetText() or "") or 0) < least then
      f.sub:SetText(string.format(L["Minimum bid: %d"], least)); K.Tone(f.sub, "bad")
      return
    end
    answer("ms")()
  end, "gold", 88)
  f.os = K.Button(top, L["Off spec"], answer("os"), nil, 80)
  f.pass = K.Button(top, L["Pass"], answer("pass"), nil, 62)
  -- the council wants to know how much, and why
  local function want(key, tier) return function()
    local it = f.shownItem
    if it then Session:Respond(it.i, tier, { resp = key, note = f.note.edit:GetText() ~= "" and f.note.edit:GetText() or nil }) end
  end end
  f.answers = {}
  for i, r in ipairs(Session.COUNCIL_RESPONSES) do
    if r.key ~= "cosmetic" then f.answers[#f.answers + 1] = K.Button(top, L[r.label], want(r.key, r.tier), i == 1 and "gold" or nil, 62) end
  end
  f.note = K.Input(top, L["Note for the council, if you like"], function() end, nil, true); f.note.edit:SetMaxLetters(60)
  f.note:SetPoint("TOPLEFT", 12, -62); f.note:SetPoint("RIGHT", -12, 0)
  f.see = K.Button(top, L["See the votes"], function() HSQ.RaidLootCouncil:Open() end)
  f.bid = K.Input(top, L["Bid"], function() end); f.bid:SetWidth(88)
  f.bid.edit:SetNumeric(true); f.bid.edit:SetMaxLetters(6)
  f.clock = K.Fill(top, "gold", "OVERLAY"); f.clock:SetHeight(2); f.clock:SetPoint("BOTTOMLEFT", 5, 3)

  function f:Refresh()
    local it = Raider:Current()
    if not it or it.myHidden then self.shownItem = nil; self:Hide(); return end
    if it ~= self.shownItem then self.bid.edit:SetText(""); self.note.edit:SetText("") end
    self.shownItem = it
    self.item:SetItem(it.desc and it.desc.name and { id = it.id, link = it.link, name = it.desc.name, quality = it.desc.quality, icon = it.desc.icon } or { link = it.link, id = it.id })
    K.Tone(self.sub, "dim")
    local show, text = {}, ""
    self.bidding = it.style == "wm" and (it.preset or it.opts and it.opts.preset) == "bid"
    local council = it.style == "council"
    local closed = it.closed or (type(it.due) == "number" and GetTime() >= it.due)
    local me = HSQ.Members.me
    local roll = it.myRoll or (it.responses[me] and it.responses[me].roll)
    if it.awarded then
      self.sub:SetText(it.awarded.to == me and L["You won!"] or string.format(L["Won by %s"], K.Name(it.awarded.to)))
      text = it.awarded.to == me and L["The master looter hands it to you."] or (roll and string.format(L["You rolled %d."], roll) or "")
    else
      local n = it.reservers and Util.Count(it.reservers) or 0
      self.sub:SetText(it.style == "sr" and (n > 1 and Util.Plural(n - 1, L["Reserved by you and 1 other"], L["Reserved by you and %d others"]) or L["Reserved by you"])
        or it.style == "council" and L["The loot council decides"]
        or it.only and it.only[me] and (Util.Count(it.only) > 1 and string.format(L["Hard reserved: %d can roll, you are one of them"], Util.Count(it.only)) or L["Hard reserved for you"]) or it.boss or L["Up for loot"])
      if it.myResponse == "pass" then text = L["You passed."]
      elseif it.myResponse then
        text = self.bidding and L["Your bid is in."] or council and (roll and string.format(L["You rolled %d. The council decides."], roll) or L["Your answer is in."])
          or roll and string.format(L["You rolled %d."], roll) or L["Rolling..."]
      elseif closed then text = council and L["Closed. The council votes."] or L["Closed. The master looter checks the rolls."]
      elseif council then
        show.want = true
        -- (they see what I wear in that place: said here, before I answer)
        local worn = {}
        for _, id in ipairs(Session:Worn(it) or {}) do worn[#worn + 1] = Items.Name(id) end
        if #worn > 0 then self.sub:SetText(string.format(L["The council decides, and sees that you wear %s"], table.concat(worn, ", "))) end
      else
        show.ms, show.pass = true, true
        show.os = it.style ~= "sr" and not (it.opts and it.opts.open)
        self.ms:SetLabel(self.bidding and L["Bid"] or show.os and L["Main spec"] or L["Roll"])
      end
    end
    self.text:SetText(text)
    local level, won = K.Level(), it.awarded and it.awarded.to == me
    local cr, cg, cb = K.Quality(it.desc and it.desc.quality)
    self.glow:Paint(cr, cg, cb, level > 2 and 0.8 or 0.5); self.glow:SetShown(level > 0)
    if won then cr, cg, cb = K.Color("gold") end
    self.wipe:Paint(cr, cg, cb, level > 2 and 0.3 or 0.18); self.wipe:SetShown(level > 0)
    self.scene:Fit()
    local news = (won and "won" or "up") .. tostring(it.i)
    if news ~= self.news then self.news = news; self.sweep:Run() end
    K.Show(self.ms, show.ms); K.Show(self.os, show.os); K.Show(self.pass, show.pass)
    self.bid:SetShown(show.ms and self.bidding or false)
    for _, b in ipairs(self.answers) do K.Show(b, show.want) end
    self.note:SetShown(show.want or false)
    K.Show(self.see, council and not show.want and not it.awarded and Session.current and Session.current.votes == "public" or false)
    local buttons = { self.ms, self.os, self.pass, self.see }
    if show.want then buttons = self.answers end
    local w = 24
    for _, b in ipairs(buttons) do if b.on then w = w + (b:GetWidth() or 80) + 8 end end
    if self.bidding and show.ms then w = w + 96 end
    self:SetWidth(math.max(330, w))
    self:SetHeight((show.want and 118 or 96) + math.max(26, K.Flow(self, buttons, 12, 14, 600))) -- (long words: a second row)
    if show.ms and self.bidding then self.bid:ClearAllPoints(); self.bid:SetPoint("RIGHT", self.ms, "LEFT", -8, 0) end
    self:Clock()
  end
  -- the time left as a thin line, and the last seconds as a number
  function f:Clock()
    local it = self.shownItem
    local left = it and not it.awarded and not it.closed and Session:TimeLeft(it) or nil
    self.clock:SetShown(left ~= nil and left > 0)
    if left and left > 0 then
      local all = math.max(left, it.ending and RL.COUNT_FROM or tonumber(it.secs) or 30)
      self.clock:SetWidth(math.max(1, ((self:GetWidth() or 330) - 10) * left / all))
      K.Tone(self.sub, it.ending and "text" or "dim")
      if it.ending then self.sub:SetText(string.format(L["Roll ending in %d"], math.ceil(left))) end
    end
  end
  local wait = 0
  f:SetScript("OnUpdate", function(self, dt)
    wait = wait + (dt or 0)
    if wait < 0.1 then return end
    wait = 0
    self:Clock()
    local it = self.shownItem
    if it and it.awarded and not Raider:Current() then self:Hide() end
  end)
  K.Live(f, { "LOOT_SESSION_CHANGED", "RAID_LOOT_CHANGED", "ATLAS_NAMES" })
  return f
end

function Raider:ShowCard()
  local it = self:Current()
  if not it or it.myHidden then return false end
  self.card = self.card or buildCard()
  self.card:Show(); self.card:Refresh()
  return true
end

-- An item went up (from UI/LootFrames.lua): true when it belongs to the card.
function Raider:OnItemUp()
  local it = self:Current()
  if not it then return Session.current ~= nil and Session.current.live == true or self:AnyLive() end
  if HSQ.RaidLootWindows.OwnRoll(it) then return true end -- (I hand out: my roll is in the loot window)
  if not Settings:Get("lootPopup") then return true end
  if fight() then
    if not self.held then
      self.held = true
      HSQ:Print(L["Loot is up. The loot window opens when your fight ends."])
    end
    return true
  end
  self:ShowCard()
  return true
end
function Raider:AnyLive()
  for _, item in pairs(Session.current and Session.current.items or {}) do if item.live and not item.awarded then return true end end
  return false
end

function Raider:Watch()
  self.wonAt = self.wonAt or setmetatable({}, { __mode = "k" })
  for _, item in pairs(Session.current and Session.current.items or {}) do
    if item.live and item.awarded and not self.wonAt[item] then
      self.wonAt[item] = GetTime()
      -- the result comes back even when the card was closed after rolling, for the winner
      if item.awarded.to == HSQ.Members.me and not RL:Mine() and Settings:Get("lootPopup") and self.ready then
        item.myHidden = nil
        if fight() then self.held = true else self:ShowCard() end
      end
    end
  end
end

---------------------------------------------------------------------------
-- The item list: by boss in one raid, or by name everywhere
---------------------------------------------------------------------------
-- { { title } | { id, name, boss } }
function Raider:ItemRows(place, text)
  local rows = {}
  text = Util.Trim(text or "")
  local list
  if text ~= "" then
    local f = { text = text, quiet = true }
    list = place and Atlas:Items(place, nil, f) or {}
    if #list == 0 then list = (Atlas:Search(f, "raid", 80)) end
    if #list == 0 then list = (Atlas:SearchAll(f, 60)) end
  else
    list = place and Atlas:Items(place, nil, { quiet = true }) or {}
  end
  local last
  for _, r in ipairs(list) do
    local boss = (r.n or 1) > 1 and L["Several bosses"] or r.boss or r.inst or L["Other items"]
    if boss ~= last then rows[#rows + 1] = { title = boss }; last = boss end
    rows[#rows + 1] = { id = r.id }
  end
  return rows
end

local function itemWindow(key, title, h, page)
  local w = page and K.PAGE_W or 380
  local f = K.Window(key, w, h, title, nil, page)
  f.place = K.Dropdown(f, w - 28, function()
    local out = {}
    for _, i in ipairs(Atlas:Instances("raid")) do out[#out + 1] = { value = i.name, label = Atlas:DisplayName(i) } end
    return out
  end, function(v) f.at = v; f.list.offset = 0; f:Refresh() end)
  f.search = K.Input(f, L["Search an item"], function(t)
    f.text = t; f.list.offset = 0
    if f:IsShown() then f:Fill() end
  end)
  f.list = K.List(f, 32, function(r)
    r.title = K.Text(r, 13, "dim"); r.title:SetPoint("BOTTOMLEFT", 4, 6); r.title:SetPoint("RIGHT", -4, 0)
    r.item = K.Item(r, 24, 13); r.item:SetPoint("LEFT", 4, 0); r.item.name:SetPoint("RIGHT", r, "RIGHT", -96, 0)
    r.go = K.Button(r, L["Reserve"], function() if r.data and r.data.id then f:Act(r.data.id) end end); r.go:SetHeight(22); r.go:SetPoint("RIGHT", -4, 0)
  end, function(r, x)
    r.title:SetShown(x.title ~= nil); r.item:SetShown(x.id ~= nil); r.go:SetShown(x.id ~= nil)
    if x.title then r.title:SetText(x.title); return end
    r.item:SetItem({ id = x.id })
    local label, on, chosen = f:State(x.id)
    r.go:SetLabel(label); r.go:SetUsable(on); r.go:SetChosen(chosen)
  end)
  f.none = K.Text(f, 13, "off", "CENTER"); f.none:SetWordWrap(true)
  f.none:SetPoint("TOP", f.list, "TOP", 0, -30); f.none:SetWidth(320)
  function f:Fill()
    if not self.at then
      local here, raid = Atlas:Current()
      local all = Atlas:Instances("raid")
      self.at = raid and Atlas:Instance(here) and here or all[1] and all[1].name
      self.place:Set(self.at)
    end
    local rows = Raider:ItemRows(self.at, self.text)
    self.none:SetShown(#rows == 0)
    self.none:SetText(self.byName and L["Nothing found here. Press Enter to reserve what you typed by its name."] or L["Nothing found."])
    self.list:SetData(rows)
  end
  return f
end

Raider.ItemWindow = itemWindow

---------------------------------------------------------------------------
-- Reserve (everyone with Hearthsquare)
---------------------------------------------------------------------------
local function buildReserve()
  local f = itemWindow("Reserve", L["Soft reserve"], 460)
  f.byName = true
  f.count = K.Text(f, 13, "text"); f.count:SetPoint("TOPLEFT", 14, -40)
  f.my = {}
  for i = 1, 4 do
    local r = CreateFrame("Frame", nil, f); r:SetHeight(28)
    r.item = K.Item(r, 24, 13); r.item:SetPoint("LEFT"); r.item.name:SetPoint("RIGHT", r, "RIGHT", -30, 0)
    r.off = K.IconButton(r, "close", 12, function() Raider:Do(r.what, true) end, L["Take it back"]); r.off:SetPoint("RIGHT")
    f.my[i] = r
  end
  f.all = K.Button(f, L["Everyone's list"], function() f.whole = not f.whole; f:Refresh() end)
  f.others = K.List(f, 30, function(r)
    r.name = K.Text(r, 13, "text"); r.name:SetPoint("LEFT", 4, 0); r.name:SetWidth(120)
    r.what = K.Text(r, 13, "dim"); r.what:SetPoint("LEFT", 128, 0); r.what:SetPoint("RIGHT", -4, 0)
  end, function(r, x) r.name:SetText(K.Name(x.name)); r.what:SetText(x.text); r.tipText = x.text; K.Tip(r, nil, x.text) end)
  f.search.edit:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
    local t = Util.Trim(self:GetText() or "")
    if t ~= "" and #Raider:ItemRows(f.at, t) == 0 then Raider:Do(t); self:SetText("") end
  end)
  function f:State(id)
    local v = Reserves:View()
    if not v then return L["Reserve"], false end
    local n = 0
    for _, x in ipairs(v.my) do if x.id == id then n = n + 1 end end
    if n > 0 and not (v.twice and n < 2 and #v.my < v.per) then return n > 1 and L["Reserved twice"] or L["Reserved"], false, true end
    return n > 0 and L["Once more"] or L["Reserve"], not v.locked and #v.my < v.per
  end
  function f:Act(id) Raider:Do(Items.Link(id) or ("item:" .. id)) end
  function f:Refresh()
    local v = Reserves:View()
    if not v then self:Hide(); return end
    self.status:SetText(v.locked and L["CLOSED"] or L["OPEN"])
    self.count:SetText(string.format(L["Your reserves: %d of %d"], #v.my, v.per))
    local y = -60
    for i, r in ipairs(self.my) do
      local x = v.my[i]
      r:SetShown(x ~= nil)
      if x then
        r.what = x.link or x.id and (Items.Link(x.id) or "item:" .. x.id) or x.name
        r.item:SetItem(x); r.off:SetShown(not v.locked)
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", 14, y); r:SetPoint("RIGHT", -10, 0)
        y = y - 30
      end
    end
    K.Show(self.all, v.show)
    self.all:ClearAllPoints(); self.all:SetPoint("TOPRIGHT", -12, -34)
    self.whole = self.whole and v.show
    self.all:SetLabel(self.whole and L["Back"] or L["Everyone's list"])
    y = y - 6
    self.place:SetShown(not self.whole); self.search:SetShown(not self.whole); self.list:SetShown(not self.whole)
    self.others:SetShown(self.whole and true or false)
    self.place:ClearAllPoints(); self.place:SetPoint("TOPLEFT", 14, y)
    self.search:ClearAllPoints(); self.search:SetPoint("TOPLEFT", 14, y - 30); self.search:SetPoint("RIGHT", -14, 0)
    self.list:ClearAllPoints(); self.list:SetPoint("TOPLEFT", 12, y - 62); self.list:SetPoint("BOTTOMRIGHT", -12, 12)
    self.others:ClearAllPoints(); self.others:SetPoint("TOPLEFT", 12, y); self.others:SetPoint("BOTTOMRIGHT", -12, 12)
    if self.whole then
      self.none:Hide()
      local rows = {}
      for name, list in pairs(v.list) do
        local t = {}
        for _, x in ipairs(list) do t[#t + 1] = Reserves.LabelOf(x) or "?" end
        if #t > 0 then rows[#rows + 1] = { name = name, text = table.concat(t, ", ") } end
      end
      table.sort(rows, function(a, b) return a.name < b.name end)
      self.others:SetData(rows)
    else self:Fill() end
  end
  K.Live(f, { "RESERVES_CHANGED", "ATLAS_NAMES" })
  return f
end

function Raider:Do(what, cancel)
  local ok, msg = Reserves:Mine(what, cancel)
  if msg and not ok then HSQ:Print(msg) end
end

function Raider:ShowReserve()
  if not Reserves:View() then HSQ:Print(L["No soft reserves are running."]); return false end
  self.reserve = self.reserve or buildReserve()
  self.reserve:Show(); self.reserve:Refresh()
  return true
end

-- The list opened: my window comes up once for it, never in a fight. The master
-- looter has their own.
function Raider:OnReserves()
  local v = Reserves:View()
  if not v then self.askedFor = nil; return end
  if v.mine or v.locked or self.askedFor == v.owner or not Settings:Get("lootPopup") then return end
  if fight() then self.heldReserve = true; return end
  self.askedFor = v.owner
  if #v.my < v.per then self:ShowReserve() end
end

---------------------------------------------------------------------------
-- Blocked items (the leader's set-up)
---------------------------------------------------------------------------
function Raider:ShowBlocked(draft, done)
  if not self.blocked then
    local f = itemWindow("Blocked", L["Blocked items"], 440, true)
    f.place:SetPoint("TOPLEFT", 14, -40)
    f.search:SetPoint("TOPLEFT", 14, -70); f.search:SetPoint("RIGHT", -14, 0)
    f.list:SetPoint("TOPLEFT", 12, -102); f.list:SetPoint("BOTTOMRIGHT", -12, 50)
    function f:State(id)
      local on = self.draft.blocked and self.draft.blocked[id]
      return on and L["Blocked"] or L["Block"], true, on
    end
    function f:Act(id)
      self.draft.blocked = self.draft.blocked or {}
      self.draft.blocked[id] = not self.draft.blocked[id] or nil
      self:Refresh()
    end
    f.ok = K.Button(f, L["Done"], function() f:Hide(); f.done() end, "gold")
    K.Flow(f, { f.ok }, 14, 12, 590)
    function f:Refresh() self:Fill(); self.status:SetText(string.format(L["%d blocked"], Util.Count(self.draft.blocked or {}))) end
    K.Live(f, { "ATLAS_NAMES" })
    self.blocked = HSQ.RaidLootWindows.Page(f, "rules")
  end
  self.blocked.draft, self.blocked.done = draft, done
  self.blocked:Show(); self.blocked:Refresh()
end

function Raider:OnEnable()
  self:Watch()
  self.ready = true
  HSQ:On("LOOT_SESSION_CHANGED", function() Raider:Watch() end)
  HSQ:On("RESERVES_CHANGED", function() Raider:OnReserves() end)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function()
    if Raider.held then Raider.held = nil; Raider:ShowCard() end
    if Raider.heldReserve then Raider.heldReserve = nil; Raider:OnReserves() end
  end)
  HSQ:RegisterSlash("sr", function() Raider:ShowReserve() end, L["open the soft reserve window"])
end
