-- Treasury data: whenever someone with Hearthsquare opens the guild bank, its
-- gold, contents and money log are read and shared, so every member can see
-- the bank (and search it) without standing at a banker.
local _, HSQ = ...
local Bank = HSQ:NewModule("Bank")
local Ledger, Util, L, Items = HSQ.Ledger, HSQ.Util, HSQ.L, HSQ.Items

local MAX_TABS = 8
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h, i, j = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h, i, j end
end

-- Snapshots are observations by whoever opened the bank (any member): each
-- says who read it, and readers prefer an officer's or a confirmed reading
-- (see Bank:Gold). Everything in one is checked, since screens add it up.
local MAX_GOLD = 1e13 -- copper; far above any guild bank

local function sane(v, lo)
  return type(v) == "number" and v == v and v >= lo and v <= MAX_GOLD
end

Ledger:RegisterKind("banktab", {
  right = "self",
  validate = function(d, author)
    if not (type(d) == "table" and d.by == author and type(d.tab) == "number" and d.tab >= 1 and d.tab <= MAX_TABS
      and d.tab == math.floor(d.tab) and type(d.items) == "table") then return false end
    if d.name ~= nil and (type(d.name) ~= "string" or #d.name > 60) then return false end
    for id, count in pairs(d.items) do
      if type(id) ~= "number" or id < 1 or id ~= math.floor(id) or not sane(count, 0) then return false end
    end
    return true
  end,
})
-- Which tabs are shared (the user, 2026-12-05). Whoever opens the bank reads
-- every tab they can see, also one that only officers can open. The Guild
-- Master can take tabs out: the newest record lists the tabs that are NOT
-- shared, lowest first. Without a record every tab is shared. A tab taken out
-- is read by nobody's addon any more and its earlier readings are shown on no
-- client (they stay in the guild's records, which cannot be unwritten).
Ledger:RegisterKind("bankshare", {
  right = "rights.edit",
  validate = function(d)
    if type(d) ~= "table" or type(d.off) ~= "table" then return false end
    local n, last = 0, 0
    for _ in pairs(d.off) do n = n + 1 end
    if n > MAX_TABS then return false end
    for i = 1, n do
      local t = d.off[i]
      if type(t) ~= "number" or t ~= math.floor(t) or t <= last or t > MAX_TABS then return false end
      last = t
    end
    return true
  end,
})
Ledger:RegisterKind("bankgold", {
  right = "self",
  validate = function(d, author)
    if not (type(d) == "table" and d.by == author and sane(d.gold, 0)) then return false end
    if d.net ~= nil then
      if type(d.net) ~= "table" then return false end
      for name, v in pairs(d.net) do
        if type(name) ~= "string" or #name > Util.NAME_MAX or not sane(v, -MAX_GOLD) then return false end
      end
    end
    return true
  end,
})
-- Members ask for items; officers mark requests done.
Ledger:RegisterKind("bankreq", {
  right = "self",
  validate = function(d, author)
    return type(d) == "table" and d.name == author and type(d.id) == "string" and type(d.item) == "number"
      and type(d.count) == "number" and d.count >= 1 and d.count <= 1000
  end,
})
Ledger:RegisterKind("bankreqdone", {
  right = "store.manage",
  validate = function(d) return type(d) == "table" and type(d.id) == "string" and (d.status == "given" or d.status == "declined") end,
})

---------------------------------------------------------------------------
-- Which tabs are shared
---------------------------------------------------------------------------
-- The tabs the Guild Master took out: { [tab] = true }, and the record.
function Bank:Unshared()
  local list = Ledger:Entries("bankshare")
  local e = list[#list]
  local off = {}
  if e then for _, t in ipairs(e.d.off) do off[t] = true end end
  return off, e
end

function Bank:Shared(tab)
  return not self:Unshared()[tab]
end

-- Share a tab or take it out (Guild Master). true, or nil and why.
function Bank:SetShared(tab, on)
  if not HSQ.Permissions:Can("rights.edit") then return nil, L["Only the Guild Master can choose which bank tabs are shared."] end
  if type(tab) ~= "number" or tab ~= math.floor(tab) or tab < 1 or tab > MAX_TABS then return nil end
  local off = self:Unshared()
  if (off[tab] == true) == (not on) then return true end -- already so
  off[tab] = (not on) or nil
  local list = {}
  for t = 1, MAX_TABS do if off[t] then list[#list + 1] = t end end
  if not Ledger:Add("bankshare", { off = list }) then
    return nil, string.format(L["%s: could not be saved for the guild."], L["Shared tabs"])
  end
  return true
end

-- Every tab that is known, for the Guild Master's choice: { tab, name, shared }.
-- From the game while the bank is at hand, and from what was read before.
function Bank:TabList()
  local names, top = {}, 0
  for _, e in ipairs(Ledger:Entries("banktab")) do
    if e.d.name then names[e.d.tab] = e.d.name end
    if e.d.tab > top then top = e.d.tab end
  end
  local live = call(_G.GetNumGuildBankTabs)
  if type(live) == "number" and not Util.IsSecret(live) then top = math.max(top, math.min(math.floor(live), MAX_TABS)) end
  local off = self:Unshared()
  for t in pairs(off) do if t > top then top = t end end
  local out = {}
  for tab = 1, top do
    local name = call(_G.GetGuildBankTabInfo, tab)
    if type(name) ~= "string" or Util.IsSecret(name) or name == "" then name = names[tab] end
    out[#out + 1] = { tab = tab, name = name or string.format(L["Tab %d"], tab), shared = not off[tab] }
  end
  return out
end

---------------------------------------------------------------------------
-- Reading the bank (at the banker)
---------------------------------------------------------------------------
-- A name from the bank's log as the member's full name. Should the log give a
-- first name alone, it is the one member with that first name (never a guess
-- between two: the name then stays as the log wrote it).
local function logName(name)
  local who = Util.FullName(name)
  if not who then return nil end
  return HSQ.Members:FullNameOf(who) or who
end

function Bank:ReadGold()
  local money = call(_G.GetGuildBankMoney)
  if type(money) ~= "number" then return end
  local net = {}
  local n = call(_G.GetNumGuildBankMoneyTransactions) or 0
  for i = 1, n do
    local kind, name, amount, years, months, days = call(_G.GetGuildBankMoneyTransaction, i)
    local who = logName(name)
    if who and type(amount) == "number" and ((years or 0) == 0 and (months or 0) == 0 and (days or 0) <= 30) then
      local sign = (kind == "deposit") and 1 or ((kind == "withdraw" or kind == "repair") and -1 or 0)
      net[who] = (net[who] or 0) + sign * amount
    end
  end
  local deposits = {}
  for i = 1, n do
    local kind, name, amount, years, months, days, hours = call(_G.GetGuildBankMoneyTransaction, i)
    if kind == "deposit" and logName(name) and type(amount) == "number" then
      local ago = (((years or 0) * 365 + (months or 0) * 30 + (days or 0)) * 24 + (hours or 0)) * 3600
      local day = math.floor((Util.Now() - ago) / 86400)
      deposits[#deposits + 1] = { n = logName(name), a = amount, d = day }
    end
  end
  self.lastDeposits = deposits
  local last = self:Gold()
  -- record at most once an hour unless the amount changed
  if last and last.gold == money and Util.Now() - last.t < 3600 then return end
  Ledger:Add("bankgold", { by = HSQ.Members.me, gold = money, net = net })
end

function Bank:ReadTab(tab)
  local name, icon, viewable = call(_G.GetGuildBankTabInfo, tab)
  if _G.GetGuildBankTabInfo and not viewable then return end
  -- a tab the Guild Master took out of sharing is not read at all
  if not self:Shared(tab) then return end
  local items = {}
  for slot = 1, 98 do
    local link = call(_G.GetGuildBankItemLink, tab, slot)
    if not link and C_TooltipInfo and C_TooltipInfo.GetGuildBankItem then
      local data = call(C_TooltipInfo.GetGuildBankItem, tab, slot)
      if type(data) == "table" then link = data.hyperlink or (data.id and ("item:" .. data.id)) end
    end
    if type(link) == "string" then
      local id = Items.IdFromLink(link)
      local _, count = call(_G.GetGuildBankItemInfo, tab, slot)
      if id then items[id] = (items[id] or 0) + (count or 1) end
    end
  end
  local tabName = type(name) == "string" and name or ("Tab " .. tab)
  -- The fingerprint covers the tab's name and icon as well as its contents,
  -- so a renamed tab or a new icon is shared too. It is kept only once the
  -- record was written: a failed write is tried again on the next reading.
  local key = HSQ.Encode.Serialize({ n = tabName, i = icon, items = items })
  if self.lastTab and self.lastTab[tab] == key then return end
  local entry = Ledger:Add("banktab", { by = HSQ.Members.me, tab = tab, name = tabName, icon = icon, items = items })
  if entry then
    self.lastTab = self.lastTab or {}
    self.lastTab[tab] = key
  end
end

function Bank:OnOpened()
  local tabs = call(_G.GetNumGuildBankTabs) or 0
  for tab = 1, math.min(tabs, MAX_TABS) do call(_G.QueryGuildBankTab, tab) end
  call(_G.QueryGuildBankLog, MAX_TABS + 1)
  C_Timer.After(2, function()
    for tab = 1, math.min(tabs, MAX_TABS) do pcall(Bank.ReadTab, Bank, tab) end
    pcall(Bank.ReadGold, Bank)
    HSQ:Fire("BANK_UPDATED")
  end)
end

---------------------------------------------------------------------------
-- Reading what everyone shared
---------------------------------------------------------------------------
-- Any member can write a reading, so a made-up one is possible. Which reading
-- to believe, among a list (oldest first):
--   * one I made myself, or one by an officer (somebody who may run the store
--     or see the Officers' Quarters), is trusted
--   * so is one that another member's reading agrees with (the same value
--     within CONFIRM_WINDOW)
--   * the newest trusted reading wins, unless it is more than a day older
--     than the newest reading of all; then that one is shown, as before
-- same(a, b): do two readings say the same thing?
-- Returns the entry and whether it is a trusted one.
local TRUST_WINDOW = 86400
local CONFIRM_WINDOW = 6 * 3600

local function byOfficer(name)
  local P = HSQ.Permissions
  return name == HSQ.Members.me or P:Has(name, "store.manage") or P:Has(name, "officer.view")
end

local function believed(list, same)
  local newest = list[#list]
  if not newest then return nil end
  for i = #list, 1, -1 do
    local e = list[i]
    if newest.t - e.t > TRUST_WINDOW then break end
    if byOfficer(e.d.by) then return e, true end
    -- agreed with by somebody else, shortly before or after
    for j = i - 1, 1, -1 do
      local o = list[j]
      if e.t - o.t > CONFIRM_WINDOW then break end
      if o.d.by ~= e.d.by and same(e.d, o.d) then return e, true end
    end
    for j = i + 1, #list do
      local o = list[j]
      if o.t - e.t > CONFIRM_WINDOW then break end
      if o.d.by ~= e.d.by and same(e.d, o.d) then return e, true end
    end
  end
  return newest, false
end

local function sameGold(a, b) return a.gold == b.gold end
local function sameItems(a, b)
  for id, n in pairs(a.items) do if b.items[id] ~= n then return false end end
  for id in pairs(b.items) do if a.items[id] == nil then return false end end
  return true
end

-- The bank's gold: { gold, t, by (who read it), net, trusted }.
function Bank:Gold()
  local e, trusted = believed(Ledger:Entries("bankgold"), sameGold)
  return e and { gold = e.d.gold, t = e.t, by = e.d.by, net = e.d.net or {}, trusted = trusted } or nil
end

-- Gold per day (the reading believed for each day), oldest first.
function Bank:GoldHistory(days)
  local perDay, order = {}, {}
  for _, e in ipairs(Ledger:Entries("bankgold")) do
    local day = math.floor(e.t / 86400)
    if not perDay[day] then perDay[day] = {}; order[#order + 1] = day end
    table.insert(perDay[day], e)
  end
  local out, today = {}, math.floor(Util.Now() / 86400)
  for _, day in ipairs(order) do
    if today - day < (days or 90) then
      local e = believed(perDay[day], sameGold)
      out[#out + 1] = { t = e.t, gold = e.d.gold }
    end
  end
  table.sort(out, function(a, b) return a.t < b.t end)
  return out
end

-- Contents: tab -> { name, items = {id = count}, t, by (who read it), trusted }
function Bank:Contents()
  local perTab = {}
  local off = self:Unshared() -- readings of a tab taken out of sharing are not shown, older ones included
  for _, e in ipairs(Ledger:Entries("banktab")) do
    if not off[e.d.tab] then
      perTab[e.d.tab] = perTab[e.d.tab] or {}
      table.insert(perTab[e.d.tab], e)
    end
  end
  local out = {}
  for tab, list in pairs(perTab) do
    local e, trusted = believed(list, sameItems)
    out[tab] = { name = e.d.name, icon = e.d.icon, items = e.d.items, t = e.t, by = e.d.by, trusted = trusted }
  end
  return out
end

-- Search the bank by item name: list of { id, name, count, tab }
function Bank:Search(text)
  local out, f = {}, (text or ""):lower()
  for tab, c in pairs(self:Contents()) do
    for id, count in pairs(c.items) do
      local d = Items.Describe(id)
      local name = d.name or Items.Label(id) -- the name whenever it is known, else Loading... or Unknown item
      if f == "" or name:lower():find(f, 1, true) then
        out[#out + 1] = { id = id, name = name, link = d.link, count = count, tab = c.name or ("Tab " .. tab), value = self:Value(id) }
      end
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- Item value in copper: TSM or Auctionator when installed, otherwise the vendor price.
function Bank:Value(id)
  local TSM = _G.TSM_API
  if TSM and TSM.GetCustomPriceValue then
    local v = call(TSM.GetCustomPriceValue, "dbmarket", "i:" .. id)
    if type(v) == "number" then return v, "TSM" end
  end
  local A = _G.Auctionator
  if A and A.API and A.API.v1 and A.API.v1.GetAuctionPriceByItemID then
    local v = call(A.API.v1.GetAuctionPriceByItemID, "Hearthsquare", id)
    if type(v) == "number" then return v, "Auctionator" end
  end
  if C_Item and C_Item.GetItemInfo then
    local ok, _, _, _, _, _, _, _, _, _, _, sell = pcall(C_Item.GetItemInfo, id)
    if ok and type(sell) == "number" then return sell, "vendor" end
  end
  return 0, nil
end

function Bank:TotalValue()
  local total = 0
  for _, c in pairs(self:Contents()) do
    for id, count in pairs(c.items) do total = total + (self:Value(id) or 0) * count end
  end
  return total
end

-- Who gave and who took (net gold over the last 30 days), biggest first.
function Bank:GiversTakers()
  local g = self:Gold()
  local out = {}
  for name, amount in pairs(g and g.net or {}) do out[#out + 1] = { name = name, amount = amount } end
  table.sort(out, function(a, b) return a.amount > b.amount end)
  return out
end

---------------------------------------------------------------------------
-- Requests
---------------------------------------------------------------------------
function Bank:Request(itemId, count, note)
  return Ledger:Add("bankreq", { id = Util.NewId("q"), name = HSQ.Members.me, item = itemId, count = count or 1, note = note })
end

function Bank:Requests()
  local done = Ledger:Latest("bankreqdone", "id")
  local out = {}
  for _, e in ipairs(Ledger:Entries("bankreq")) do
    local d = done[e.d.id]
    out[#out + 1] = { id = e.d.id, name = e.d.name, item = e.d.item, count = e.d.count, note = e.d.note, t = e.t,
      status = d and d.d.status or "waiting" }
  end
  table.sort(out, function(a, b) return a.t > b.t end)
  return out
end

function Bank:Resolve(id, given)
  return Ledger:Add("bankreqdone", { id = id, status = given and "given" or "declined" })
end

function Bank.FormatGold(copper)
  copper = math.floor(copper or 0)
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  local c = copper % 100
  return string.format("%dg %ds %dc", g, s, c)
end

function Bank:OnEnable()
  HSQ:OnWoW("GUILDBANKFRAME_OPENED", function() Bank:OnOpened() end)
  HSQ:OnWoW("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(kind)
    local E = _G.Enum and _G.Enum.PlayerInteractionType
    if E and kind == E.GuildBanker then Bank:OnOpened() end
  end)
  HSQ:OnWoW("GUILDBANKLOG_UPDATE", function() pcall(Bank.ReadGold, Bank) end)
  HSQ.OfficerQueue = HSQ.OfficerQueue or {}
  table.insert(HSQ.OfficerQueue, function()
    if not HSQ.Permissions:Can("store.manage") then return nil end
    local items = {}
    for _, r in ipairs(Bank:Requests()) do
      if r.status == "waiting" then
        local d = Items.Describe(r.item)
        -- (the item's name whenever it is known; the officer lists are on parchment)
        items[#items + 1] = string.format("%s: %dx %s%s", r.name, r.count, Items.Display(d.link or r.item, true), r.note and (" (" .. r.note .. ")") or "")
      end
    end
    return L["Bank requests"], items
  end)
end
