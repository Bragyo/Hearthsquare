-- Loot lists: a character's own named lists of wanted items ("Pre-raid set",
-- "Molten Core", "Recipes to farm"), built from the Loot Atlas.
--   * The Wishlist (World/Finder.lua) is always the first list. It is the one
--     list the guild sees, and looted items leave it.
--   * Every other list is private: saved for this character on this computer,
--     never sent to anyone. Looted items stay on it, ticked as collected.
--   * Any list can become the Wishlist, go to the guild's list library, or
--     travel to a friend as a code. Those are things the player does by hand.
local _, HSQ = ...
local Lists = HSQ:NewModule("Lists")
local Util, L, Items = HSQ.Util, HSQ.L, HSQ.Items

Lists.WISH = "wish"       -- the key of the Wishlist
Lists.MAX_LISTS = 20      -- own lists per character
Lists.MAX_ITEMS = 60      -- items per list (the guild's records take 60 for a wishlist)
Lists.MAX_TITLE = 40

local function store()
  local c = HSQ.DB.char
  if type(c.lootLists) ~= "table" then c.lootLists = {} end
  local s = c.lootLists
  if type(s.order) ~= "table" then s.order = {} end
  if type(s.lists) ~= "table" then s.lists = {} end
  if type(s.got) ~= "table" then s.got = {} end
  return s
end

local function changed() HSQ:Fire("LISTS_CHANGED") end

-- The saved list behind a key (never the Wishlist), or nil.
local function own(key)
  local l = store().lists[key]
  if type(l) == "table" and type(l.items) == "table" then return l end
end

---------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------
function Lists:IsWish(key) return key == self.WISH end

-- Do I have this item? Looted while it was on a list, ticked by hand, or in my
-- bags or on my character right now.
function Lists:Owned(id)
  if store().got[id] then return true end
  if C_Item and C_Item.GetItemCount then
    local ok, n = pcall(C_Item.GetItemCount, id, true)
    if ok and type(n) == "number" and not Util.IsSecret(n) and n > 0 then return true end
  end
  return false
end

-- One list as the screens want it:
-- { key, title, wish, items = { { id, src, got } }, count, got }
function Lists:Get(key)
  local view
  if key == self.WISH then
    view = { key = key, title = L["Wishlist"], wish = true, items = {} }
    for _, w in ipairs(HSQ.Finder:Wishlist()) do view.items[#view.items + 1] = { id = w.id, src = w.src } end
  else
    local l = own(key)
    if not l then return nil end
    view = { key = key, title = l.title, wish = false, items = {} }
    for _, w in ipairs(l.items) do view.items[#view.items + 1] = { id = w.id, src = w.src } end
  end
  view.count, view.got = #view.items, 0
  for _, w in ipairs(view.items) do
    w.got = self:Owned(w.id)
    if w.got then view.got = view.got + 1 end
  end
  return view
end

-- Every list: the Wishlist first, then my own in the order they were made.
function Lists:All()
  local out = { self:Get(self.WISH) }
  for _, key in ipairs(store().order) do
    local v = self:Get(key)
    if v then out[#out + 1] = v end
  end
  return out
end

function Lists:Count() return #store().order end

-- The lists an item is on: { { key, title } }, the Wishlist first.
function Lists:Has(id)
  local out = {}
  if type(id) ~= "number" then return out end
  for _, w in ipairs(HSQ.Finder:Wishlist()) do
    if w.id == id then out[#out + 1] = { key = self.WISH, title = L["Wishlist"] } break end
  end
  local s = store()
  for _, key in ipairs(s.order) do
    local l = own(key)
    for _, w in ipairs(l and l.items or {}) do
      if w.id == id then out[#out + 1] = { key = key, title = l.title } break end
    end
  end
  return out
end

-- The list new items go to from the Atlas (the last one used; the Wishlist at first).
function Lists:Target()
  local key = store().target
  if key and (key == self.WISH or own(key)) then return key end
  return self.WISH
end

function Lists:SetTarget(key)
  if key == self.WISH or own(key) then store().target = key end
end

---------------------------------------------------------------------------
-- Making and changing lists
---------------------------------------------------------------------------
-- A name that can be used: trimmed, not empty, not too long, not taken. Returns name or nil, why.
local function cleanTitle(title, except)
  title = Util.Trim(type(title) == "string" and title or "")
  if title == "" then return nil, L["Give your list a name first."] end
  if Util.Chars(title) > Lists.MAX_TITLE then return nil, string.format(L["A list's name can be up to %d letters."], Lists.MAX_TITLE) end
  local low = title:lower()
  if low == L["Wishlist"]:lower() or low == "wishlist" then return nil, L["You already have a list with that name."] end
  local s = store()
  for _, key in ipairs(s.order) do
    local l = own(key)
    if l and key ~= except and l.title:lower() == low then return nil, L["You already have a list with that name."] end
  end
  return title
end

-- Returns the new list's key, or nil and why not.
function Lists:Create(title, items)
  local s = store()
  if #s.order >= self.MAX_LISTS then return nil, string.format(L["You can keep up to %d lists."], self.MAX_LISTS) end
  local name, why = cleanTitle(title)
  if not name then return nil, why end
  s.seq = (tonumber(s.seq) or 0) + 1
  local key = "l" .. s.seq
  local l = { title = name, items = {}, t = Util.Now() }
  local seen = {}
  for _, w in ipairs(items or {}) do
    local id = type(w) == "table" and w.id or w
    if type(id) == "number" and not seen[id] and #l.items < self.MAX_ITEMS then
      seen[id] = true
      l.items[#l.items + 1] = { id = id, src = type(w) == "table" and w.src or HSQ.Finder:SourceOf(id) }
    end
  end
  s.lists[key] = l
  s.order[#s.order + 1] = key
  changed()
  return key
end

-- A new list under a name that may be taken: "Molten Core", "Molten Core (2)", ...
function Lists:CreateNamed(title, items)
  title = Util.Trim(type(title) == "string" and title or "")
  if title == "" then title = L["New list"] end
  local key, why
  for n = 1, self.MAX_LISTS + 2 do
    key, why = self:Create(n == 1 and title or (title .. " (" .. n .. ")"), items)
    if key or #store().order >= self.MAX_LISTS then break end
  end
  return key, why
end

function Lists:Rename(key, title)
  local l = own(key)
  if not l then return nil, L["That list can't be renamed."] end
  local name, why = cleanTitle(title, key)
  if not name then return nil, why end
  l.title = name
  changed()
  return true
end

function Lists:Delete(key)
  local s = store()
  if not own(key) then return nil end
  s.lists[key] = nil
  for i = #s.order, 1, -1 do if s.order[i] == key then table.remove(s.order, i) end end
  if s.target == key then s.target = nil end
  changed()
  return true
end

-- Add an item (a link or an item number) to a list. src = the place it was picked in.
function Lists:Add(key, item, src)
  local id = Items.IdFromLink(item)
  if not id then return nil, L["Shift-click an item."] end
  if key == self.WISH then
    local ok, why = HSQ.Finder:AddWish(item, src)
    if not ok then return nil, why end
    changed()
    return true
  end
  local l = own(key)
  if not l then return nil, L["That list is gone."] end
  for _, w in ipairs(l.items) do if w.id == id then return nil, L["Already on that list."] end end
  if #l.items >= self.MAX_ITEMS then return nil, string.format(L["A list holds up to %d items."], self.MAX_ITEMS) end
  l.items[#l.items + 1] = { id = id, src = src or HSQ.Finder:SourceOf(id) }
  changed()
  return true
end

function Lists:Remove(key, id)
  if key == self.WISH then
    local ok = HSQ.Finder:RemoveWish(id)
    changed()
    return ok
  end
  local l = own(key)
  if not l then return nil end
  for i = #l.items, 1, -1 do if l.items[i].id == id then table.remove(l.items, i) end end
  changed()
  return true
end

-- Tick an item as collected (or take the tick off again).
function Lists:SetGot(id, got)
  if type(id) ~= "number" then return end
  store().got[id] = got and Util.Now() or nil
  changed()
end

-- Looting an item that is on one of my own lists ticks it. (The Wishlist takes
-- looted items off itself: see Finder:OnLoot.)
function Lists:OnLoot(text)
  if type(text) ~= "string" or Util.IsSecret(text) then return end
  if not Util.NamesMe(text) and not text:find("^You ") then return end
  local s, any = store(), false
  for _, link in ipairs(Items.LinksIn(text)) do
    local id = Items.IdFromLink(link)
    if id and not s.got[id] then
      for _, key in ipairs(s.order) do
        local l = own(key)
        for _, w in ipairs(l and l.items or {}) do
          if w.id == id then s.got[id] = Util.Now(); any = true break end
        end
        if s.got[id] then break end
      end
    end
  end
  if any then changed() end
end

---------------------------------------------------------------------------
-- A list as a plan: where to go for what is still missing
---------------------------------------------------------------------------
-- { { zone, inst (the Atlas's place, when it knows it), items = { {id, src, got} }, count, left } }
-- Places with the most still to get come first; items with no known place last.
function Lists:Places(key)
  local view = self:Get(key)
  local out, by = {}, {}
  if not view then return out end
  for _, w in ipairs(view.items) do
    local zone = w.src or HSQ.Finder:SourceOf(w.id) or ""
    local p = by[zone]
    if not p then
      local inst = zone ~= "" and HSQ.Atlas and HSQ.Atlas:Instance(zone) or nil
      p = { zone = zone, inst = inst, items = {}, count = 0, left = 0 }
      by[zone] = p
      out[#out + 1] = p
    end
    p.items[#p.items + 1] = w
    p.count = p.count + 1
    if not w.got then p.left = p.left + 1 end
  end
  table.sort(out, function(a, b)
    if (a.zone == "") ~= (b.zone == "") then return b.zone == "" end
    if a.left ~= b.left then return a.left > b.left end
    if a.count ~= b.count then return a.count > b.count end
    return a.zone < b.zone
  end)
  return out
end

---------------------------------------------------------------------------
-- Passing lists on
---------------------------------------------------------------------------
-- A code a friend can load.
function Lists:Export(key)
  local view = self:Get(key)
  if not view then return nil end
  return HSQ.Finder.ExportCode(view.wish and "Wishlist" or view.title, view.items)
end

-- Load a code as a NEW list of my own. Returns its key, or nil and why not.
function Lists:Import(code)
  local items, title = HSQ.Finder.ImportCode(code)
  if not items then return nil, L["That isn't a list code."] end
  if title == "Wishlist" or not title then title = L["Loaded list"] end
  return self:CreateNamed(title, items)
end

-- Make one of my own lists the Wishlist (the list the guild sees). Replaces it.
function Lists:MakeWishlist(key)
  local l = own(key)
  if not l then return nil end
  local ok, why = HSQ.Finder:UseList(l.items)
  changed()
  return ok, why
end

-- Put a list in the guild's list library under a title.
function Lists:Publish(key, title)
  local view = self:Get(key)
  if not view then return nil end
  local ids = {}
  for _, w in ipairs(view.items) do ids[#ids + 1] = w.id end
  return HSQ.Finder:Publish(title or view.title, nil, nil, ids)
end

function Lists:OnEnable()
  HSQ:OnWoW("CHAT_MSG_LOOT", function(text) Lists:OnLoot(text) end)
end
