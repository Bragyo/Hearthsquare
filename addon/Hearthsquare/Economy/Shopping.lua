-- The shopping list (docs/SHOPPING-PLAN.md): a character's lists of things to
-- buy, shown in a small pop-out window (UI/ShoppingWindow.lua).
--   * "For the raid" is always the first list. It is not saved: it is what Be
--     Prepared says I still miss for tonight's raid (Supplies:Shopping), read
--     afresh each time.
--   * Every other list is the player's own: up to MAX_LISTS, named by them,
--     saved for this character on this computer.
--   * A line counts by itself: what my bags and my bank hold against what I want.
--   * At a vendor the list knows what that vendor sells and what the missing
--     amount costs. Shopping:Buy and Shopping:BuyAll are only ever called from
--     a button the player pressed. Where a question came first ("Buy all", or
--     a line that costs as much as the game's own vendor window asks about),
--     the yes buys exactly what the question showed, or nothing.
--   * At the auction house it only searches: the game's own search for one
--     line, or every open line at once through Auctionator when that addon is
--     installed. It never bids and never buys there; what the player buys counts
--     at once, as on its way by mail. Auctionator is reached
--     only through the public door it offers other addons (Auctionator.API.v1);
--     its files are never read.
--   * A list goes to a guildmate only when the player sends it (message "SH",
--     a whisper); the receiver is asked before it becomes one of their lists.
-- Events: SHOPPING_CHANGED (a list changed), SHOPPING_PLACE (a vendor or the
-- auction house opened or closed), SHOPPING_OFFER (a list arrived, or its
-- question was answered).
local _, HSQ = ...
local Shopping = HSQ:NewModule("Shopping")
local Util, L, Items = HSQ.Util, HSQ.L, HSQ.Items

Shopping.RAID = "raid"       -- the key of the list that fills itself
Shopping.MAX_LISTS = 10      -- own lists per character
Shopping.MAX_ITEMS = 40      -- lines per list
Shopping.MAX_COUNT = 9999
Shopping.MAX_TITLE = 40
Shopping.CHAT_LINES = 4      -- chat lines one "write into chat" may take
Shopping.CHAT_ITEMS = 12     -- items named in them
Shopping.CHAT_BYTES = 255
Shopping.HOLD = 3            -- seconds a line rests after its Buy button was pressed
Shopping.ASK_FROM = 1500000  -- a line that costs this much copper or more asks first (when the game names no price of its own)
Shopping.visit = 0           -- counts the openings of a vendor window
Shopping.OFFER_EVERY = 60    -- a guildmate may send me one list in this many seconds
Shopping.QUIET_AFTER_NO = 600 -- after "No" that guildmate's lists are dropped for this long
Shopping.ANSWER_WINDOW = 600 -- how long an answer to a list I sent is listened for
Shopping.MAIL_SETTLE = 70 * 60 -- a purchase is surely in the mailbox after this long (seconds)
Shopping.MAIL_KEEP = 31 * 86400 -- the game's mail is gone after this long, so the note about it goes too
Shopping.CALLER = "Hearthsquare" -- the name Hearthsquare gives when it asks Auctionator

HSQ.Settings:Define({
  key = "shopping.auto", category = "general", default = true,
  label = "Shopping list opens by itself",
  help = "Opens your shopping list at a vendor who sells something on it, and at the auction house when a list has something to buy. It closes again with that window.",
})

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function whole(n, lo, hi)
  return type(n) == "number" and n == math.floor(n) and n >= lo and n <= hi
end

-- A game function that may be missing or may fail: its answers, or nothing.
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
end

local function num(v)
  if type(v) == "number" and not Util.IsSecret(v) then return v end
end

-- Text from a player, safe to show: no color or link codes, no line breaks.
local function cleanText(s)
  if type(s) ~= "string" or Util.IsSecret(s) then return "" end
  s = s:gsub("|", ""):gsub("%c", " ")
  return Util.Trim(s)
end

local function changed() HSQ:Fire("SHOPPING_CHANGED") end

---------------------------------------------------------------------------
-- Saved lists
---------------------------------------------------------------------------
-- Saved data that does not fit is put right, once a session. The order holds
-- each list once and only lists that are there; a list the order lost comes
-- back at its end (nothing of the player's goes); a list gets its name and its
-- lines back as tables; a line is an item with a count, each item once.
local mended
local function mend(s)
  local seen, order = {}, {}
  for i = 1, #s.order do
    local key = s.order[i]
    if type(key) == "string" and type(s.lists[key]) == "table" and not seen[key] then
      seen[key] = true
      order[#order + 1] = key
    end
  end
  local lost = {}
  for key, l in pairs(s.lists) do
    if type(key) == "string" and type(l) == "table" and not seen[key] then lost[#lost + 1] = key end
  end
  table.sort(lost)
  for _, key in ipairs(lost) do order[#order + 1] = key end
  s.order = order
  for _, key in ipairs(order) do
    local l = s.lists[key]
    if type(l.title) ~= "string" or l.title == "" then l.title = L["Shopping list"] end
    local lines, at = {}, {}
    for _, it in ipairs(type(l.items) == "table" and l.items or {}) do
      if type(it) == "table" and whole(it.id, 1, 9999999) then
        local n = math.floor(tonumber(it.n) or 1)
        n = math.max(1, math.min(Shopping.MAX_COUNT, n))
        if at[it.id] then
          at[it.id].n = math.max(at[it.id].n, n) -- (the same item twice: one line, the larger count)
        else
          it.n = n
          at[it.id] = it
          lines[#lines + 1] = it
        end
      end
    end
    l.items = lines
  end
end

local function store()
  local c = HSQ.DB.char
  local s = c.shopping
  if type(s) ~= "table" then
    -- a character starts with one list of its own
    local first = L["My list"]
    s = { order = { "l1" }, lists = { l1 = { title = first, items = {} } }, seq = 1 }
    c.shopping = s
  end
  if type(s.order) ~= "table" then s.order = {} end
  if type(s.lists) ~= "table" then s.lists = {} end
  s.seq = tonumber(s.seq) or 0
  if mended ~= s then
    mended = s
    mend(s)
  end
  return s
end
Shopping.Store = store

-- The saved list behind a key (never the raid list), or nil.
local function own(key)
  local l = type(key) == "string" and store().lists[key] or nil
  if type(l) == "table" and type(l.items) == "table" then return l end
end

-- A name that can be used: trimmed, not empty, not too long, not taken. Returns name or nil, why.
local function cleanTitle(title, except)
  title = cleanText(title)
  if title == "" then return nil, L["Give your list a name first."] end
  if Util.Chars(title) > Shopping.MAX_TITLE then
    return nil, string.format(L["A list's name can be up to %d letters."], Shopping.MAX_TITLE)
  end
  local s = store()
  local low = Util.Lower(title)
  for _, key in ipairs(s.order) do
    local l = own(key)
    if l and key ~= except and Util.Lower(l.title or "") == low then
      return nil, L["You already have a list with that name."]
    end
  end
  return title
end

---------------------------------------------------------------------------
-- What I carry
---------------------------------------------------------------------------
-- In my bags, and in my bank on top of that. Asked fresh each time: a list is
-- short, and a count must be right the moment after something was bought.
-- Where the game hides the numbers (a fight, an instance) the last ones it gave stay.
local lastCount = {}
local function carried(id)
  local C = _G.C_Item
  local was = lastCount[id]
  local bags, total = was and was[1] or 0, was and was[2] or 0
  if C and C.GetItemCount then
    local b, t = num(call(C.GetItemCount, id, false)), num(call(C.GetItemCount, id, true))
    if b then
      bags, total = b, math.max(b, t or b)
      lastCount[id] = { bags, total }
    end
  end
  return bags, math.max(0, total - bags)
end
Shopping.Carried = carried

---------------------------------------------------------------------------
-- What I bought at the auction house and have not taken from the mail yet
-- (the user, 2026-12-26: a purchase counts the moment it is made).
--   store().mail[itemId] = { n = how many, t = when the last one was bought }
-- The game says so itself: the purchase it was asked for (item and amount),
-- and an event when it went through. The chat line names no amount, so it is
-- not read. Whoever starts the purchase, the game's window or another addon,
-- goes through the same two game functions; they are only watched here.
---------------------------------------------------------------------------
local ordered          -- the goods purchase waiting for the game's answer: { id, n }
local wanted = {}      -- auctions I put money on: [auctionID] = { id, n }
local mailOpen         -- at the mailbox: what I carried of each noted item, by item

local function mailNotes()
  local s = store()
  if type(s.mail) ~= "table" then s.mail = {} end
  return s.mail
end

-- How many of an item wait in the mail, as far as I know.
local function inMail(id)
  local notes = store().mail
  local e = type(notes) == "table" and notes[id]
  if type(e) ~= "table" or not whole(e.n, 1, 1e9) then return 0 end
  if type(e.t) ~= "number" or Util.Now() - e.t > Shopping.MAIL_KEEP then
    notes[id] = nil
    return 0
  end
  return e.n
end
Shopping.InMail = inMail

local function setMail(id, n, at)
  local notes = mailNotes()
  if n <= 0 then notes[id] = nil else notes[id] = { n = n, t = at } end
end

-- A purchase went through.
local function boughtByMail(p)
  if not (p and whole(p.id, 1, 9999999) and whole(p.n, 1, 1e6)) then return end
  setMail(p.id, inMail(p.id) + p.n, Util.Now())
  changed()
end

local function carriedInAll(id)
  local bags, bank = carried(id)
  return bags + bank
end

-- At the mailbox: what came into my bags came out of the mail.
local function mailTaken()
  if not mailOpen then return end
  for id in pairs(mailNotes()) do
    local waiting, now = inMail(id), carriedInAll(id)
    local before = mailOpen[id] or now
    mailOpen[id] = now
    if waiting > 0 and now > before then setMail(id, waiting - (now - before), mailNotes()[id].t) end
  end
end

-- What the open mailbox holds: { [itemId] = count }, or nil when it does not show every mail.
local function inbox()
  local shown, total = call(_G.GetInboxNumItems)
  shown, total = num(shown), num(total)
  if not (shown and total) or shown < total or type(_G.GetInboxItem) ~= "function" then return nil end
  local out = {}
  for i = 1, shown do
    for k = 1, tonumber(_G.ATTACHMENTS_MAX_RECEIVE) or 16 do
      local ok, _, id, _, count = pcall(_G.GetInboxItem, i, k)
      id, count = num(id), num(count)
      if not ok then return nil end
      if id then out[id] = (out[id] or 0) + (count or 1) end
    end
  end
  return out
end

-- A note that is old enough to have arrived is held against the mailbox: what
-- is not there was taken while Hearthsquare was off, and must not count for ever.
local function mailSettled()
  if not mailOpen then return end
  local held
  for id, e in pairs(mailNotes()) do
    local waiting = inMail(id)
    if waiting > 0 and Util.Now() - e.t > Shopping.MAIL_SETTLE then
      held = held or inbox()
      if not held then return end
      if (held[id] or 0) < waiting then setMail(id, held[id] or 0, e.t) end
    end
  end
end

local function watchPurchases()
  local hook, C = _G.hooksecurefunc, _G.C_AuctionHouse
  if type(hook) ~= "function" or type(C) ~= "table" then return end
  if type(C.ConfirmCommoditiesPurchase) == "function" then
    pcall(hook, C, "ConfirmCommoditiesPurchase", function(id, n)
      id, n = num(id), num(n)
      ordered = id and n and { id = id, n = n } or nil
    end)
  end
  if type(C.PlaceBid) == "function" then
    pcall(hook, C, "PlaceBid", function(auction)
      auction = num(auction)
      local info = auction and call(C.GetAuctionInfoByID, auction)
      local key = type(info) == "table" and info.itemKey
      local id = type(key) == "table" and num(key.itemID)
      if id then wanted[auction] = { id = id, n = num(info.quantity) or 1 } end
    end)
  end
end

---------------------------------------------------------------------------
-- The raid list (Be Prepared)
---------------------------------------------------------------------------
-- Is there a raid list at all? Not with Be Prepared switched off.
function Shopping:HasRaid()
  local S, F = HSQ.Supplies, HSQ.Features
  if not (S and S.Shopping) then return false end
  if F and F.On and not F:On("prepared") then return false end
  return true
end

-- The raid "tonight" means (the one being recorded, else the next planned
-- one): its place and the words to show for it. Nil with no raid.
local function raidPlace()
  local Q, S = HSQ.Quartermaster, HSQ.Supplies
  local ok, place, _, ev
  if Q and Q.Tonight then
    ok, place, _, ev = pcall(Q.Tonight, Q)
  elseif S and S.Tonight then
    ok, place, _, ev = pcall(S.Tonight, S)
  end
  if not ok or type(place) ~= "string" then return nil end
  local shown = type(ev) == "table" and type(ev.title) == "string" and not Util.IsSecret(ev.title) and ev.title or place
  return place, shown
end

local function raidRows()
  local S = HSQ.Supplies
  local place = raidPlace()
  local ok, rows = pcall(S.Shopping, S, place)
  if not ok or type(rows) ~= "table" then return {} end
  return rows
end

---------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------
function Shopping:IsRaid(key) return key == self.RAID end
function Shopping:IsOwn(key) return own(key) ~= nil end
function Shopping:Count() return #store().order end

-- The name on screen of a list, or nil for a key that is nobody's.
function Shopping:Title(key)
  if key == self.RAID then
    if not self:HasRaid() then return nil end
    local _, shown = raidPlace()
    if shown then return string.format(L["For the raid: %s"], shown) end
    return L["For the raid"]
  end
  local l = own(key)
  return l and l.title or nil
end

-- Every list, the raid list first: { { key, title, raid } }.
function Shopping:Lists()
  local out = {}
  if self:HasRaid() then
    local words = self:Title(self.RAID)
    out[1] = { key = self.RAID, title = words, raid = true }
  end
  for _, key in ipairs(store().order) do
    local l = own(key)
    if l then
      local words = l.title
      out[#out + 1] = { key = key, title = words, raid = false }
    end
  end
  return out
end

-- Does the raid list ask for attention by itself? Only with a raid ahead (one
-- being recorded, or a planned one) and something still to get for it.
local function raidCalls()
  return Shopping:HasRaid() and raidPlace() ~= nil and #raidRows() > 0
end

-- The list the window shows: the one picked last; else the raid list when a
-- raid is ahead and it has something to get; else my first own list.
function Shopping:Current()
  local s = store()
  local key = s.open
  if key == self.RAID and self:HasRaid() then return key end
  if own(key) then return key end
  if raidCalls() then return self.RAID end
  for _, k in ipairs(s.order) do if own(k) then return k end end
  return self:HasRaid() and self.RAID or nil
end

-- Remember which list is on screen. Says nothing to anybody (the window that
-- picks a list draws itself afterwards).
function Shopping:Select(key)
  if (key == self.RAID and self:HasRaid()) or own(key) then
    store().open = key
    return true
  end
  return false
end

-- What the addon and the guild know about an item beyond its count.
local function facts(id)
  local D, P = HSQ.SupplyData, HSQ.Professions
  local known = D and D.ITEMS and D.ITEMS[id]
  local online, crafters = 0, 0
  if P and P.CraftersOf then
    local ok, names, on = pcall(P.CraftersOf, P, id)
    if ok and type(names) == "table" then crafters, online = #names, tonumber(on) or 0 end
  end
  return known and known.vendor or false, crafters, online
end

-- The name of an item for the screen ("Item 123" while the game loads it).
local function nameOf(id)
  local S = HSQ.Supplies
  return (S and S.ItemName and S.ItemName(id)) or string.format(L["Item %d"], id)
end
Shopping.Name = nameOf

local function describe(row)
  local S, Atlas = HSQ.Supplies, HSQ.Atlas
  local id = row.id
  row.name = nameOf(id)
  if Atlas and Atlas.NameOf then
    local _, quality = Atlas.NameOf(id, true)
    row.quality = num(quality)
  end
  row.icon = (S and S.ItemIcon and S.ItemIcon(id)) or "Interface\\Icons\\INV_Misc_QuestionMark"
  row.have, row.bank = carried(id)
  row.mail = inMail(id)
  row.missing = math.max(0, row.need - row.have - row.bank - row.mail)
  row.done = row.missing == 0
  return row
end

-- One list as the window wants it:
--   { key, title, raid, rows, open = lines still to get, done = finished lines, total }
-- Each row: { id, name, quality, icon, need (how many I want), have (bags), bank,
--   mail (bought at the auction house, still in the mail), missing, done, vendor (vendors sell it), crafters, online (guild crafters),
--   level (raid list: required, recommended, optional), craftable,
--   offer (at a vendor who sells it, see Shopping:Offer) }.
-- Open lines first, the ones this vendor sells on top; done lines at the bottom.
function Shopping:View(key)
  local view = { key = key, rows = {}, raid = key == self.RAID }
  if view.raid then
    if not self:HasRaid() then return nil end
    for _, r in ipairs(raidRows()) do
      local row = describe({ id = r.id, need = r.count or r.need, level = r.level,
        vendor = r.vendor and true or false, craftable = r.craftable and true or false,
        crafters = type(r.crafters) == "table" and #r.crafters or 0, online = tonumber(r.online) or 0 })
      view.rows[#view.rows + 1] = row
    end
  else
    local l = own(key)
    if not l then return nil end
    for _, it in ipairs(l.items) do
      if whole(it.id, 1, 9999999) and whole(it.n, 1, self.MAX_COUNT) then
        local row = describe({ id = it.id, need = it.n })
        row.vendor, row.crafters, row.online = facts(it.id)
        row.craftable = self:MaterialsOf(it.id) ~= nil
        view.rows[#view.rows + 1] = row
      end
    end
  end
  view.title = self:Title(key)
  view.total, view.open, view.done = #view.rows, 0, 0
  local sells = self:Vendor()
  for i, row in ipairs(view.rows) do
    row.at = i
    if row.done then view.done = view.done + 1 else view.open = view.open + 1 end
    if sells and not row.done then row.offer = self:Offer(row) end
  end
  table.sort(view.rows, function(a, b)
    if a.done ~= b.done then return b.done end
    if (a.offer ~= nil) ~= (b.offer ~= nil) then return a.offer ~= nil end
    return a.at < b.at
  end)
  return view
end

---------------------------------------------------------------------------
-- Making and changing lists
---------------------------------------------------------------------------
function Shopping:Create(title)
  local s = store()
  if #s.order >= self.MAX_LISTS then
    return nil, string.format(L["You can keep up to %d shopping lists."], self.MAX_LISTS)
  end
  local name, why = cleanTitle(title)
  if not name then return nil, why end
  s.seq = s.seq + 1
  local key = "l" .. s.seq
  while s.lists[key] do
    s.seq = s.seq + 1
    key = "l" .. s.seq
  end
  s.lists[key] = { title = name, items = {} }
  s.order[#s.order + 1] = key
  changed()
  return key
end

function Shopping:Rename(key, title)
  local l = own(key)
  if not l then return nil, L["That list is not one of yours."] end
  local name, why = cleanTitle(title, key)
  if not name then return nil, why end
  l.title = name
  changed()
  return true
end

function Shopping:Delete(key)
  local s = store()
  if not own(key) then return false end
  s.lists[key] = nil
  for i, k in ipairs(s.order) do
    if k == key then table.remove(s.order, i) break end
  end
  if s.open == key then s.open = nil end
  changed()
  return true
end

-- The own list new things go to from other pages (a recipe's materials): the
-- one on screen when it is mine, else my first, else a new one.
function Shopping:Target()
  local s = store()
  if own(s.open) then return s.open end
  for _, k in ipairs(s.order) do if own(k) then return k end end
  return (self:Create(L["My list"]))
end

local function lineOf(l, id)
  for i, it in ipairs(l.items) do
    if it.id == id then return it, i end
  end
end

-- Put an item on one of my lists. An item that is on it already gets the count on top.
function Shopping:Add(key, id, count, quiet)
  local l = own(key)
  if not l then return nil, L["Pick one of your own lists first."] end
  if not whole(id, 1, 9999999) then return nil, L["That is not an item."] end
  if not whole(count, 1, self.MAX_COUNT) then
    return nil, string.format(L["Type how many: a number from 1 to %d."], self.MAX_COUNT)
  end
  local it = lineOf(l, id)
  if it then
    it.n = math.min(self.MAX_COUNT, (tonumber(it.n) or 0) + count)
  else
    if #l.items >= self.MAX_ITEMS then
      return nil, string.format(L["A shopping list holds up to %d items."], self.MAX_ITEMS)
    end
    l.items[#l.items + 1] = { id = id, n = count }
  end
  if not quiet then changed() end
  return true
end

-- "I want this many in the end" (the window's add box): a line that is there
-- gets this count, else a new line is written. Returns true, and the count a
-- line that was there had before; or nil and why.
function Shopping:Want(key, id, count)
  local l = own(key)
  if not l then return nil, L["Pick one of your own lists first."] end
  if not whole(id, 1, 9999999) then return nil, L["That is not an item."] end
  local it = lineOf(l, id)
  if not it then return self:Add(key, id, count) end
  local was = tonumber(it.n) or 0
  local ok, why = self:SetCount(key, id, count)
  if not ok then return nil, why end
  return true, was
end

function Shopping:SetCount(key, id, count)
  local l = own(key)
  local it = l and lineOf(l, id)
  if not it then return nil, L["That line is not on this list."] end
  if not whole(count, 1, self.MAX_COUNT) then
    return nil, string.format(L["Type how many: a number from 1 to %d."], self.MAX_COUNT)
  end
  it.n = count
  changed()
  return true
end

function Shopping:Remove(key, id)
  local l = own(key)
  local it, i = nil, nil
  if l then it, i = lineOf(l, id) end
  if not it then return false end
  table.remove(l.items, i)
  changed()
  return true
end

-- Move a line to another of my lists (its count goes on top of a line already there).
function Shopping:Move(key, id, toKey)
  local from, to = own(key), own(toKey)
  if not (from and to) or key == toKey then return nil, L["Pick one of your own lists first."] end
  local it, i = lineOf(from, id)
  if not it then return nil, L["That line is not on this list."] end
  local ok, why = self:Add(toKey, id, it.n, true)
  if not ok then return nil, why end
  table.remove(from.items, i)
  changed()
  return true
end

-- Take the finished lines off a list. Returns how many went.
function Shopping:ClearDone(key)
  local l = own(key)
  if not l then return 0 end
  local kept, gone = {}, 0
  for _, it in ipairs(l.items) do
    local bags, bank = carried(it.id)
    if bags + bank >= (tonumber(it.n) or 0) then gone = gone + 1 else kept[#kept + 1] = it end
  end
  if gone > 0 then
    l.items = kept
    changed()
  end
  return gone
end

---------------------------------------------------------------------------
-- Materials
---------------------------------------------------------------------------
-- How many one craft of a recipe makes: what the game says (the least, where
-- it varies), else what the addon's consumables say about the item it makes,
-- else one.
local madeCount = {}
local function makesOf(recipeId, itemId)
  local id = tonumber(recipeId)
  if id and madeCount[id] then return madeCount[id] end
  local T = _G.C_TradeSkillUI
  local schematic = id and T and call(T.GetRecipeSchematic, id, false)
  local n = type(schematic) == "table" and num(schematic.quantityMin) or nil
  if n and n >= 1 then
    madeCount[id] = math.floor(n)
    return madeCount[id]
  end
  local D = HSQ.SupplyData
  local data = itemId and D and D.RECIPES and D.RECIPES[itemId]
  return math.max(1, math.floor(tonumber(type(data) == "table" and data.makes or nil) or 1))
end

-- What one craft of an item takes: { { item, need } }, and how many it makes.
-- From a guildmate's shared recipe when the game tells its materials, else
-- from the consumables the addon ships. Nil when nobody knows.
local recipeByItem, recipeStamp
function Shopping:MaterialsOf(itemId)
  local D, P = HSQ.SupplyData, HSQ.Professions
  if P and P.Recipes and P.Materials then
    local ok, list = pcall(P.Recipes, P)
    if ok and type(list) == "table" then
      if recipeStamp ~= list then
        recipeByItem, recipeStamp = {}, list
        for _, e in ipairs(list) do
          local item = tonumber(e.item)
          if item and not recipeByItem[item] then recipeByItem[item] = e end
        end
      end
      local e = recipeByItem[itemId]
      local told = e and select(2, pcall(P.Materials, P, e.id))
      if type(told) == "table" and #told > 0 then
        local out = {}
        for _, m in ipairs(told) do
          if whole(m.item, 1, 9999999) and whole(m.need, 1, self.MAX_COUNT) then out[#out + 1] = { item = m.item, need = m.need } end
        end
        if #out > 0 then return out, makesOf(e.id, itemId) end
      end
    end
  end
  local data = D and D.RECIPES and D.RECIPES[itemId]
  if type(data) == "table" and type(data.mats) == "table" then
    local out = {}
    for _, m in ipairs(data.mats) do
      if whole(m[1], 1, 9999999) and whole(m[2], 1, self.MAX_COUNT) then out[#out + 1] = { item = m[1], need = m[2] } end
    end
    if #out > 0 then return out, math.max(1, tonumber(data.makes) or 1) end
  end
  return nil
end

-- Put materials on a list: mats = { { item, need } }, times = how many crafts.
-- All of them or none. Returns how many lines were written, or nil and why.
function Shopping:AddMaterials(key, mats, times)
  local l = own(key)
  if not l then return nil, L["Pick one of your own lists first."] end
  if type(mats) ~= "table" or #mats == 0 then return nil, L["The materials of this one are not known."] end
  times = whole(times, 1, self.MAX_COUNT) and times or 1
  local fresh = 0
  for _, m in ipairs(mats) do
    if not (type(m) == "table" and whole(m.item, 1, 9999999) and whole(m.need, 1, self.MAX_COUNT)) then
      return nil, L["The materials of this one are not known."]
    end
    if not lineOf(l, m.item) then fresh = fresh + 1 end
  end
  if #l.items + fresh > self.MAX_ITEMS then
    return nil, string.format(L["A shopping list holds up to %d items."], self.MAX_ITEMS)
  end
  for _, m in ipairs(mats) do
    self:Add(key, m.item, math.min(self.MAX_COUNT, m.need * times), true)
  end
  changed()
  return #mats
end

-- The materials for enough crafts of an item to make `count` of it, onto a list.
function Shopping:AddMaterialsOf(key, itemId, count)
  local mats, makes = self:MaterialsOf(itemId)
  if not mats then return nil, L["The materials of this one are not known."] end
  local crafts = math.ceil(math.max(1, tonumber(count) or 1) / math.max(1, makes or 1))
  return self:AddMaterials(key, mats, crafts)
end

-- What one craft of a recipe takes: as the game tells it, else (the game says
-- nothing about the recipe) the materials of what it makes, when that is a
-- consumable the addon knows. Nil when nobody knows.
function Shopping:RecipeMaterials(recipeId)
  local P = HSQ.Professions
  local ok, mats = false, nil
  if P and P.Materials then ok, mats = pcall(P.Materials, P, recipeId) end
  if ok and type(mats) == "table" and #mats > 0 then return mats end
  local made = P and P.MadeItem and select(2, pcall(P.MadeItem, P, recipeId))
  return type(made) == "number" and self:MaterialsOf(made) or nil
end

-- How many one craft of a recipe makes (see makesOf).
function Shopping:RecipeMakes(recipeId)
  local P = HSQ.Professions
  local made = P and P.MadeItem and select(2, pcall(P.MadeItem, P, recipeId))
  return makesOf(recipeId, type(made) == "number" and made or nil)
end

-- The materials of a recipe (Artisans: a recipe, a crafting order) onto the
-- list new things go to: enough crafts to make `count` of what it makes (an
-- order of twenty of something a craft makes five of takes four crafts).
-- Returns the list's key and how many lines, or nil and why.
function Shopping:AddRecipe(recipeId, count)
  local mats = self:RecipeMaterials(recipeId)
  if not mats then return nil, L["The materials of this one are not known."] end
  local key = self:Target()
  if not key then return nil, string.format(L["You can keep up to %d shopping lists."], self.MAX_LISTS) end
  local crafts = math.ceil(math.max(1, tonumber(count) or 1) / self:RecipeMakes(recipeId))
  local n, why = self:AddMaterials(key, mats, crafts)
  if not n then return nil, why end
  return key, n
end

---------------------------------------------------------------------------
-- An item from what was typed or shift-clicked
---------------------------------------------------------------------------
local function matchIn(want, exact, partial, id, name)
  if type(name) ~= "string" or name == "" then return end
  local low = Util.Lower(name)
  if low == want then exact[id] = true
  elseif low:find(want, 1, true) then partial[id] = true end
end

local function only(set)
  local first = next(set)
  if first ~= nil and next(set, first) == nil then return first end
  return nil, first ~= nil
end

-- An item number from a link, a number or a name. A name is looked up in what
-- the game has in mind, then in the names the addon knows (its consumables and
-- materials, and every name the game told this account before).
-- Returns the number, or nil and why.
function Shopping.FindItem(text)
  if type(text) == "number" then
    if whole(text, 1, 9999999) then return text end
    return nil, L["That is not an item."]
  end
  if type(text) ~= "string" or Util.IsSecret(text) then return nil, L["That is not an item."] end
  local id = tonumber(text:match("item:(%d+)")) or tonumber(Util.Trim(text))
  if id then
    if whole(id, 1, 9999999) then return id end
    return nil, L["That is not an item."]
  end
  local typed = Util.Trim(cleanText(text))
  if typed == "" then return nil, L["Shift-click an item into the box, or type its name or number."] end
  local C = _G.C_Item
  if C and C.GetItemInfoInstant then
    local got = num(call(C.GetItemInfoInstant, typed))
    if got and whole(got, 1, 9999999) then return got end
  end
  local want = Util.Lower(typed)
  local exact, partial = {}, {}
  local D = HSQ.SupplyData
  if D then
    for itemId, d in pairs(D.ITEMS or {}) do
      -- (what is not in the game yet is found by its whole name only)
      matchIn(want, exact, D.Live(itemId) and partial or {}, itemId, d.en)
    end
    for itemId, en in pairs(D.MATERIALS or {}) do matchIn(want, exact, partial, itemId, en) end
  end
  local book = Items and Items.Cache and Items.Cache()
  for itemId, e in pairs(type(book) == "table" and type(book.ids) == "table" and book.ids or {}) do
    if type(e) == "table" then matchIn(want, exact, partial, itemId, e[1]) end
  end
  local hit, several = only(exact)
  if hit then return hit end
  if not several then
    hit, several = only(partial)
    if hit then return hit end
  end
  if several then return nil, L["Several items have that name. Type more of it, or shift-click the item."] end
  return nil, L["No item with that name is known here. Shift-click the item, or type its number."]
end

-- The item's link (for chat, and for a shift-click), or nil while the game has not loaded it.
function Shopping.Link(id)
  local link = Items and Items.Link and Items.Link(id)
  if type(link) == "string" and link:find("|H", 1, true) then return link end
end

---------------------------------------------------------------------------
-- Money
---------------------------------------------------------------------------
function Shopping.MoneyText(copper)
  copper = math.max(0, math.floor(tonumber(copper) or 0))
  local C = _G.C_CurrencyInfo
  local text = C and call(C.GetCoinTextureString, copper)
  if type(text) == "string" and text ~= "" then return text end
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. (_G.GOLD_AMOUNT_SYMBOL or "g") end
  if s > 0 then parts[#parts + 1] = s .. (_G.SILVER_AMOUNT_SYMBOL or "s") end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. (_G.COPPER_AMOUNT_SYMBOL or "c") end
  return table.concat(parts, " ")
end

local function money() return num(call(_G.GetMoney)) or 0 end

---------------------------------------------------------------------------
-- At a vendor
---------------------------------------------------------------------------
-- Where I am shopping right now: "vendor", "auction" or nil.
function Shopping:Place() return self.place end

local VENDOR_FIELDS = { "price", "stackCount", "numAvailable", "hasExtendedCost", "currencyID", "isPurchasable" }

-- What the open vendor sells, by item:
--   { index, pack (how many one purchase gives), price (of one pack),
--     stock (how many are left, nil when it never runs out), max (the most one
--     purchase may take), special (it costs something other than money), ok }
-- Nil with no vendor window open.
function Shopping:Vendor()
  if self.place ~= "vendor" then return nil end
  if self.vendorCache then return self.vendorCache end
  local out = {}
  local M = _G.C_MerchantFrame
  local n = num(call(_G.GetMerchantNumItems)) or 0
  for i = 1, math.min(n, 500) do
    local id = num(call(_G.GetMerchantItemID, i))
    local info = M and call(M.GetItemInfo, i)
    if id and type(info) == "table" and not out[id] then
      -- Where the game hides the price or the pack (or does not tell the
      -- price), the window never buys: a cost it cannot show is no cost to
      -- agree to. Such a line is marked like one with a special price.
      local hidden = type(info.price) ~= "number"
      for _, field in ipairs(VENDOR_FIELDS) do
        if Util.IsSecret(info[field]) then hidden = true end
      end
      if hidden then
        out[id] = { index = i, pack = 1, price = 0, max = 1, special = true, ok = true }
      else
        local pack = math.max(1, num(info.stackCount) or 1)
        local stock = num(info.numAvailable)
        out[id] = {
          index = i, pack = pack, price = math.max(0, info.price),
          stock = (stock and stock >= 0) and stock or nil,
          max = math.max(pack, num(call(_G.GetMerchantItemMaxStack, i)) or pack),
          special = (info.hasExtendedCost == true or info.currencyID ~= nil) and true or false,
          ok = info.isPurchasable ~= false,
        }
      end
    end
  end
  self.vendorCache = out
  return out
end

-- What a click on Buy would do for a row at this vendor, or nil when the
-- vendor does not sell it:
--   { qty (rounded up to whole packs, never more than is left), cost, afford,
--     special, soldOut, resting (its Buy button was just pressed),
--     visit (which opening of a vendor window it is from) }
function Shopping:Offer(row)
  local sells = self:Vendor()
  local v = sells and type(row) == "table" and sells[row.id]
  if not v or not v.ok then return nil end
  local missing = tonumber(row.missing) or 0
  if missing <= 0 then return nil end
  local packs = math.ceil(missing / v.pack)
  if v.stock then packs = math.min(packs, v.stock) end
  local qty = packs * v.pack
  local cost = packs * v.price
  local hold = self.holds and self.holds[row.id]
  return {
    qty = qty, cost = cost, afford = money() >= cost, special = v.special,
    soldOut = v.stock == 0, resting = hold ~= nil and GetTime() < hold or false,
    visit = self.visit,
  }
end

-- Buy `qty` of what the vendor has at `v`, in purchases the vendor accepts.
local function purchase(v, qty)
  local left, guard = qty, 0
  while left > 0 and guard < 200 do
    guard = guard + 1
    local take = math.min(left, v.max)
    take = math.max(v.pack, math.floor(take / v.pack) * v.pack)
    if not pcall(_G.BuyMerchantItem, v.index, take) then return false end
    left = left - take
  end
  return true
end

-- From this cost on (in copper) a line's Buy asks first. The game's own
-- vendor window asks from the same price (MERCHANT_HIGH_PRICE_COST).
function Shopping.AskFrom()
  local n = num(_G.MERCHANT_HIGH_PRICE_COST)
  return (n and n > 0) and n or Shopping.ASK_FROM
end

-- Why a line cannot be bought right now, or nil when it can.
local function whyNot(offer)
  if not offer then return L["This vendor does not sell it."] end
  if offer.special then return L["It has a special price: buy it in the vendor window."] end
  if offer.soldOut or offer.qty <= 0 then return L["The vendor has none left."] end
  if offer.resting then return L["Wait a moment: your last purchase is still arriving."] end
  if not offer.afford then return L["You cannot pay for that."] end
  if type(_G.BuyMerchantItem) ~= "function" then return L["This vendor does not sell it."] end
  return nil
end

-- The Buy button of one line. Only ever called from the player's click.
-- Buys what is missing (rounded up to whole packs).
--   shown: the offer a question showed the player, when one was asked. Then
--   exactly that is bought (the same amount, the same cost, the same visit to
--   the vendor), or nothing.
-- Returns true; or nil and why; or "ask", the offer and the item's name for a
-- line that costs Shopping.AskFrom() or more and has not been asked about:
-- nothing is bought, the caller asks and calls again with that offer on a yes.
function Shopping:Buy(key, id, shown)
  local view = self:View(key)
  local row
  for _, r in ipairs(view and view.rows or {}) do if r.id == id then row = r end end
  local offer = row and row.offer
  local asked = type(shown) == "table"
  if asked and not (offer and offer.qty == shown.qty and offer.cost == shown.cost and offer.visit == shown.visit) then
    return nil, L["The vendor or your list changed. Nothing was bought."]
  end
  local why = whyNot(offer)
  if why then return nil, why end
  if not asked and offer.cost >= Shopping.AskFrom() then return "ask", offer, row.name end
  self.holds = self.holds or {}
  self.holds[id] = GetTime() + self.HOLD
  if not purchase(self:Vendor()[id], offer.qty) then return nil, L["The purchase did not go through."] end
  HSQ:Fire("SHOPPING_CHANGED")
  return true
end

-- What "Buy all" would take from this vendor for a list:
--   { key, visit (which opening of a vendor window), lines = { { id, qty, cost } }, total, afford }
function Shopping:BuyPlan(key)
  local plan = { key = key, visit = self.visit, lines = {}, total = 0 }
  local view = self:View(key)
  for _, r in ipairs(view and view.rows or {}) do
    local o = r.offer
    if o and not o.special and not o.soldOut and not o.resting and o.qty > 0 then
      plan.lines[#plan.lines + 1] = { id = r.id, qty = o.qty, cost = o.cost }
      plan.total = plan.total + o.cost
    end
  end
  plan.afford = money() >= plan.total
  return plan
end

-- Is this still the plan a question showed? The same list, the same visit to
-- the vendor, the same lines with the same amounts and costs.
local function samePlan(shown, now)
  if shown.key ~= now.key or shown.visit ~= now.visit or shown.total ~= now.total then return false end
  if #shown.lines ~= #now.lines then return false end
  for i, line in ipairs(shown.lines) do
    local other = now.lines[i]
    if type(line) ~= "table" or line.id ~= other.id or line.qty ~= other.qty or line.cost ~= other.cost then
      return false
    end
  end
  return true
end

-- Buy every line of a plan. Only ever called after the player said yes to the
-- question that showed it: `shown` is that plan (Shopping:BuyPlan), and
-- exactly that is bought. When the list, the vendor or a price is no longer
-- what the question showed, nothing is bought.
-- Returns how many lines were bought, or nil and why.
function Shopping:BuyAll(shown)
  if type(shown) ~= "table" or type(shown.lines) ~= "table" then
    return nil, L["The vendor or your list changed. Nothing was bought."]
  end
  local plan = self:BuyPlan(shown.key)
  if not samePlan(shown, plan) then return nil, L["The vendor or your list changed. Nothing was bought."] end
  if #plan.lines == 0 then return 0 end
  if not plan.afford then return nil, L["You cannot pay for all of it."] end
  if type(_G.BuyMerchantItem) ~= "function" then return 0 end
  local sells, done = self:Vendor(), 0
  self.holds = self.holds or {}
  for _, line in ipairs(plan.lines) do
    self.holds[line.id] = GetTime() + self.HOLD
    if purchase(sells[line.id], line.qty) then done = done + 1 end
  end
  HSQ:Fire("SHOPPING_CHANGED")
  return done
end

---------------------------------------------------------------------------
-- At the auction house (searching only)
---------------------------------------------------------------------------
local function auctionFrame()
  local AH = _G.AuctionHouseFrame
  if type(AH) == "table" and type(AH.IsShown) == "function" then
    local ok, shown = pcall(AH.IsShown, AH)
    if ok and shown then return AH end
  end
end

-- The name the auction house knows an item by (the game's own, in the
-- player's language), or nil while the game has not loaded it.
local function searchName(id)
  local name, _, _, from = nil, nil, nil, nil
  if Items and Items.Known then name, _, _, from = Items.Known(id) end
  if type(name) ~= "string" or name == "" then
    if Items and Items.RequestLoad then Items.RequestLoad(id) end
    return nil
  end
  if from == "bundled" and HSQ.locale ~= "enUS" and HSQ.locale ~= "enGB" then
    if Items.RequestLoad then Items.RequestLoad(id) end -- an English name finds nothing in another language
    return nil
  end
  return name
end

-- Auctionator's public door for other addons, or nil.
local function auctionator()
  local A = _G.Auctionator
  local v1 = type(A) == "table" and type(A.API) == "table" and A.API.v1 or nil
  if type(v1) == "table" and (type(v1.MultiSearchExact) == "function" or type(v1.MultiSearch) == "function"
    or type(v1.MultiSearchAdvanced) == "function") then
    return v1
  end
end

function Shopping:HasAuctionator() return auctionator() ~= nil end

-- Ask Auctionator to search for these lines ({ { name, qty } }). True when it took them.
local function askAuctionator(lines)
  local v1 = auctionator()
  if not v1 or #lines == 0 then return false end
  if type(v1.MultiSearchAdvanced) == "function" then
    local terms = {}
    for i, x in ipairs(lines) do terms[i] = { searchString = x.name, isExact = true, quantity = x.qty } end
    if pcall(v1.MultiSearchAdvanced, Shopping.CALLER, terms) then return true end
  end
  local names = {}
  for i, x in ipairs(lines) do names[i] = x.name end
  if type(v1.MultiSearchExact) == "function" and pcall(v1.MultiSearchExact, Shopping.CALLER, names) then return true end
  if type(v1.MultiSearch) == "function" and pcall(v1.MultiSearch, Shopping.CALLER, names) then return true end
  return false
end

-- The game's own auction search for one name. True when it started.
local function gameSearch(name)
  local AH = auctionFrame()
  if not AH then return false end
  local ok, done = pcall(function()
    local bar = AH.SearchBar
    if type(bar) ~= "table" or type(bar.StartSearch) ~= "function" then return false end
    if type(AH.SetSearchText) == "function" and AH:SetSearchText(name) then
      bar:StartSearch()
      return true
    end
    -- on the Sell or the Auctions tab: go to Buy first
    local modes = _G.AuctionHouseFrameDisplayMode
    if type(AH.SetDisplayMode) == "function" and type(modes) == "table" and modes.Buy then
      AH:SetDisplayMode(modes.Buy)
      if type(bar.SetSearchText) == "function" then
        bar:SetSearchText(name)
        bar:StartSearch()
        return true
      end
    end
    return false
  end)
  return ok and done == true
end

-- A click on a line at the auction house: search for that item. Through
-- Auctionator when it is installed (its own window is the one on screen
-- then), else in the game's own auction window. Returns true, or nil and why.
function Shopping:Search(id)
  if self.place ~= "auction" then return nil, L["Open the auction house first."] end
  local name = searchName(id)
  if not name then return nil, L["The game is still loading this item. Try again in a moment."] end
  if askAuctionator({ { name = name } }) then return true end
  if gameSearch(name) then return true end
  return nil, L["The auction search did not start. Type the name into the auction window."]
end

-- The lines "Shop with Auctionator" would search for: the open ones that
-- vendors do not sell. { { id, name, qty } }, and how many were left out
-- because the game has not loaded their names yet.
function Shopping:ShopLines(key)
  local out, waiting = {}, 0
  local view = self:View(key)
  for _, r in ipairs(view and view.rows or {}) do
    if not r.done and not r.vendor then
      local name = searchName(r.id)
      if name then out[#out + 1] = { id = r.id, name = name, qty = r.missing } else waiting = waiting + 1 end
    end
  end
  return out, waiting
end

-- Every open line of a list at once, in Auctionator. Returns how many lines
-- it searches for, or nil and why.
function Shopping:ShopAll(key)
  if self.place ~= "auction" then return nil, L["Open the auction house first."] end
  if not self:HasAuctionator() then return nil, L["Auctionator is not installed."] end
  local lines = self:ShopLines(key)
  if #lines == 0 then return nil, L["Nothing on this list is bought at the auction house."] end
  if not askAuctionator(lines) then return nil, L["Auctionator did not take the list. Click the lines one by one."] end
  return #lines
end

-- A shift-click on a line: the same as a shift-click on the item in my bags
-- (a link into the chat box, or into an auction search that listens for it).
function Shopping:ShiftClick(id)
  local link = Shopping.Link(id)
  if not link then return false end
  if type(_G.HandleModifiedItemClick) == "function" then
    local ok, done = pcall(_G.HandleModifiedItemClick, link)
    if ok and done then return true end
  end
  return pcall(Util.InsertLink, link) and true or false
end

---------------------------------------------------------------------------
-- Into chat
---------------------------------------------------------------------------
-- The open lines of a list as chat lines (item links with counts), at most
-- CHAT_LINES of them, each short enough for the game.
function Shopping:ChatLines(key)
  local view = self:View(key)
  if not view then return {} end
  local parts, more = {}, 0
  for _, r in ipairs(view.rows) do
    if not r.done then
      if #parts < self.CHAT_ITEMS then
        parts[#parts + 1] = string.format("%s x%d", Shopping.Link(r.id) or ("[" .. r.name .. "]"), r.missing)
      else
        more = more + 1
      end
    end
  end
  if #parts == 0 then return {} end
  local lines, line = {}, string.format(L["Shopping list %s:"], view.title or "")
  local function push()
    lines[#lines + 1] = line
    line = ""
  end
  for i, part in ipairs(parts) do
    local joined = line == "" and part or (line .. (line:sub(-1) == ":" and " " or ", ") .. part)
    if #joined > self.CHAT_BYTES and line ~= "" then
      if #lines + 1 >= self.CHAT_LINES then
        more = more + (#parts - i + 1)
        break
      end
      push()
      joined = part
    end
    line = joined
  end
  if more > 0 then
    local tail = " " .. Util.Plural(more, L["and 1 more"], L["and %d more"])
    if #line + #tail <= self.CHAT_BYTES then line = line .. tail end
  end
  if line ~= "" then push() end
  return lines
end

-- Write a list into chat. channel: "GUILD", "PARTY", "RAID" or "WHISPER" (with
-- a name). Only ever called from the player's click. Returns how many lines went.
function Shopping:Post(key, channel, target)
  local lines = self:ChatLines(key)
  if #lines == 0 then return nil, L["Nothing on this list is left to get."] end
  local sent = 0
  for _, text in ipairs(lines) do
    if Util.SendChat(text, channel, target) then sent = sent + 1 end
  end
  if sent == 0 then return nil, L["The chat did not take it."] end
  return sent
end

---------------------------------------------------------------------------
-- To a guildmate (message "SH", whispered)
---------------------------------------------------------------------------
local function packItems(items)
  local parts = {}
  for _, it in ipairs(items) do parts[#parts + 1] = it.id .. "x" .. it.n end
  return table.concat(parts, ",")
end

-- The lines of a packed list, or nil when anything in it is not right.
local function unpackItems(text)
  if type(text) ~= "string" or #text > Shopping.MAX_ITEMS * 14 then return nil end
  local out, seen = {}, {}
  for part in text:gmatch("[^,]+") do
    local id, n = part:match("^(%d+)x(%d+)$")
    id, n = tonumber(id), tonumber(n)
    if not (id and n and whole(id, 1, 9999999) and whole(n, 1, Shopping.MAX_COUNT)) then return nil end
    if seen[id] or #out >= Shopping.MAX_ITEMS then return nil end
    seen[id] = true
    out[#out + 1] = { id = id, n = n }
  end
  if #out == 0 then return nil end
  return out
end
Shopping.Unpack = unpackItems

-- Send one of my lists to a guildmate who is online. They are asked first.
function Shopping:Send(key, name)
  local view = self:View(key)
  if not view then return nil, L["That list is not one of yours."] end
  local Members, Comm = HSQ.Members, HSQ.Comm
  local m = Members and Members:Get(name)
  if not m or m.name == Members.me then return nil, L["Pick a guildmate."] end
  if not m.online then return nil, string.format(L["%s is not online."], m.name) end
  local items = {}
  for _, r in ipairs(view.rows) do
    -- the raid list goes as what is still missing; my own lists as they are
    local n = view.raid and r.missing or r.need
    if n > 0 and #items < self.MAX_ITEMS then items[#items + 1] = { id = r.id, n = n } end
  end
  if #items == 0 then return nil, L["There is nothing on this list to send."] end
  local title = cleanText(view.raid and L["For the raid"] or view.title)
  if not Comm:Send("SH", { t = title, i = packItems(items) }, "WHISPER", m.name) then
    return nil, L["The list could not be sent."]
  end
  self.sentTo = self.sentTo or {}
  self.sentTo[m.name] = GetTime()
  return true
end

local offerLimit = Util.Limiter(Shopping.OFFER_EVERY)

-- The list a guildmate sent that waits for my answer: { from, title, items }, or nil.
function Shopping:Offered() return self.offer end

-- A title for an arriving list that none of my lists has yet.
local function freeTitle(title)
  local base = cleanText(title)
  if base == "" then base = L["Shopping list"] end
  if Util.Chars(base) > Shopping.MAX_TITLE then base = L["Shopping list"] end
  local try, n = base, 1
  while not cleanTitle(try) and n < 50 do
    n = n + 1
    try = base .. " " .. n
    if Util.Chars(try) > Shopping.MAX_TITLE then try = L["Shopping list"] .. " " .. n end
  end
  return try
end

local function answer(to, code)
  if HSQ.Comm then HSQ.Comm:Send("SH", { a = code }, "WHISPER", to) end
end

-- Yes: the offered list becomes one of mine. Returns its key, or nil and why.
function Shopping:Accept()
  local o = self.offer
  if not o then return nil end
  self.offer = nil
  local key, why = self:Create(freeTitle(o.title))
  if not key then
    answer(o.from, 2)
    HSQ:Fire("SHOPPING_OFFER")
    return nil, why
  end
  for _, it in ipairs(o.items) do self:Add(key, it.id, it.n, true) end
  store().open = key
  answer(o.from, 1)
  changed()
  HSQ:Fire("SHOPPING_OFFER")
  return key
end

-- No: the list is dropped, and that guildmate's lists stay away for a while.
function Shopping:Decline()
  local o = self.offer
  if not o then return end
  self.offer = nil
  self.quiet = self.quiet or {}
  self.quiet[o.from] = GetTime() + self.QUIET_AFTER_NO
  answer(o.from, 0)
  HSQ:Fire("SHOPPING_OFFER")
end

-- What the guildmate I sent a list to answered (1 yes, 0 no, 2 no room).
local function answerWords(code)
  if code == 1 then return L["%s added your shopping list."] end
  if code == 0 then return L["%s did not take your shopping list."] end
  if code == 2 then return L["%s has no room for another shopping list."] end
end

local function onMessage(data, sender, channel)
  if channel ~= "WHISPER" or type(data) ~= "table" then return end
  -- Only guildmates, and only by their exact full name: the forgiving lookup
  -- (a first name alone) is not for deciding whether to believe a sender.
  local Members = HSQ.Members
  if not (Members and sender ~= nil and Members:Has(sender)) then return end
  local m = Members:Get(sender)
  if not m then return end
  -- an answer to a list I sent
  if data.a ~= nil then
    local at = Shopping.sentTo and Shopping.sentTo[m.name]
    local words = answerWords(data.a)
    if at and words and GetTime() - at <= Shopping.ANSWER_WINDOW then
      Shopping.sentTo[m.name] = nil
      HSQ:Print(string.format(words, m.name))
    end
    return
  end
  -- a list for me
  local quiet = Shopping.quiet and Shopping.quiet[m.name]
  if quiet and GetTime() < quiet then return end
  if Shopping.offer or not offerLimit(m.name) then return end
  local items = unpackItems(data.i)
  if not items then return end
  local title = cleanText(data.t)
  if Util.Chars(title) > Shopping.MAX_TITLE then return end
  if #store().order >= Shopping.MAX_LISTS then
    answer(m.name, 2)
    return
  end
  local shown = title ~= "" and title or L["Shopping list"]
  Shopping.offer = { from = m.name, title = shown, items = items }
  HSQ:Fire("SHOPPING_OFFER")
end
Shopping.OnMessage = onMessage
HSQ.Comm:Register("SH", onMessage)

---------------------------------------------------------------------------
-- Is there something to buy here?
---------------------------------------------------------------------------
-- The list to show at the place I am: the one on screen when it has something
-- for this place, else the first list that has. Nil when no list has.
--   at a vendor: a line this vendor sells; at the auction house: any open line
--   that vendors do not sell. The raid list only with a raid ahead.
function Shopping:Wants()
  local place = self.place
  if not place then return nil end
  local function fits(key)
    local view = self:View(key)
    for _, r in ipairs(view and view.rows or {}) do
      if not r.done then
        if place == "vendor" and r.offer then return true end
        if place == "auction" and not r.vendor then return true end
      end
    end
    return false
  end
  -- (the raid list only counts with a raid ahead: no window at every reagent
  -- vendor for somebody who is not raiding)
  local function counts(key) return key ~= self.RAID or raidCalls() end
  local current = self:Current()
  if current and counts(current) and fits(current) then return current end
  for _, l in ipairs(self:Lists()) do
    if l.key ~= current and counts(l.key) and fits(l.key) then return l.key end
  end
  return nil
end

---------------------------------------------------------------------------
-- Game events
---------------------------------------------------------------------------
local function setPlace(place)
  Shopping.vendorCache = nil
  if Shopping.place == place then
    if place == "vendor" then HSQ:Fire("SHOPPING_CHANGED") end -- (the vendor's goods changed)
    return
  end
  Shopping.place = place
  if place ~= "vendor" then Shopping.holds = nil end
  HSQ:Fire("SHOPPING_PLACE", place)
end
Shopping.SetPlace = setPlace

function Shopping:OnEnable()
  HSQ:OnWoW("MERCHANT_SHOW", function()
    -- (a new visit: a question asked at the vendor before this one buys nothing here)
    Shopping.visit = (Shopping.visit or 0) + 1
    setPlace("vendor")
  end)
  HSQ:OnWoW("MERCHANT_UPDATE", function() if Shopping.place == "vendor" then setPlace("vendor") end end)
  HSQ:OnWoW("MERCHANT_CLOSED", function() if Shopping.place == "vendor" then setPlace(nil) end end)
  HSQ:OnWoW("AUCTION_HOUSE_SHOW", function() setPlace("auction") end)
  HSQ:OnWoW("AUCTION_HOUSE_CLOSED", function() if Shopping.place == "auction" then setPlace(nil) end end)
  -- a purchase at the auction house, and the mail it comes in
  watchPurchases()
  HSQ:OnWoW("COMMODITY_PURCHASE_SUCCEEDED", function()
    local p = ordered
    ordered = nil
    boughtByMail(p)
  end)
  HSQ:OnWoW("COMMODITY_PURCHASE_FAILED", function() ordered = nil end)
  HSQ:OnWoW("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auction)
    auction = num(auction)
    local p = auction and wanted[auction]
    if p then wanted[auction] = nil; boughtByMail(p) end
  end)
  HSQ:OnWoW("MAIL_SHOW", function()
    mailOpen = {}
    for id in pairs(mailNotes()) do mailOpen[id] = carriedInAll(id) end
  end)
  HSQ:OnWoW("MAIL_INBOX_UPDATE", function() mailTaken(); mailSettled() end)
  HSQ:OnWoW("MAIL_CLOSED", function() mailTaken(); mailOpen = nil end)
  HSQ:OnWoW("BAG_UPDATE_DELAYED", mailTaken)
  -- my bags or my bank changed: the counts on the lines follow
  local bags = Util.Throttle(function() HSQ:Fire("SHOPPING_CHANGED") end, 0.3)
  for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED", "BANKFRAME_OPENED", "PLAYER_MONEY" }) do
    HSQ:OnWoW(ev, bags)
  end
  HSQ:RegisterSlash("shop", function()
    local Window = HSQ.ShoppingWindow
    if Window and Window.Toggle then Window:Toggle() end
  end, L["open or close your shopping list"])
end
