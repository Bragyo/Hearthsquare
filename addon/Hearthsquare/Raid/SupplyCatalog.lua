-- Be Prepared: the catalog a player picks consumables from (the user, 2026-12-04:
-- "a list of consumables they can scroll through to add to their lists").
-- Three sources, in this order:
--   the consumables the addon ships (Raid/SupplyData.lua), by kind, those that are
--     in the game now (D.Live);
--   what the guild's crafters can make (shared recipes), when the game says it is a consumable;
--   the other consumables in my own bags.
-- Nothing here is typed from memory: the last two come from the game itself.
local _, HSQ = ...
local Util = HSQ.Util
local D = HSQ.SupplyData

local Catalog = {}
HSQ.SupplyCatalog = Catalog

-- The sections in the order they are shown (labels are English keys for L).
Catalog.SECTIONS = {
  { key = "flask", label = "Flasks" },
  { key = "elixir", label = "Elixirs" },
  { key = "food", label = "Food" },
  { key = "protection", label = "Protection potions" },
  { key = "potion", label = "Potions" },
  { key = "weapon", label = "Weapon oils and stones" },
  { key = "bandage", label = "Bandages" },
  { key = "reagent", label = "Reagents" },
  { key = "poison", label = "Poisons" },
  { key = "ammo", label = "Ammunition" },
  { key = "other", label = "Other" },
  { key = "crafted", label = "Made by guild crafters" },
  { key = "bags", label = "More from your bags" },
}

-- How many of an item a new line starts with, by kind (changed with a right-click afterwards).
local COUNT = { flask = 1, elixir = 2, food = 5, protection = 2, potion = 5, weapon = 2, bandage = 10,
  reagent = 5, poison = 5, ammo = 200, other = 1 }
Catalog.FALLBACK_COUNT = 5

function Catalog.DefaultCount(id)
  local d = D.ITEMS[tonumber(id) or -1]
  return d and COUNT[d.kind or "other"] or Catalog.FALLBACK_COUNT
end

-- Does the game call this item a consumable? (item class 0)
local function isConsumable(id)
  local C = _G.C_Item
  if not (C and C.GetItemInfoInstant) then return false end
  local ok, _, _, _, _, _, class = pcall(C.GetItemInfoInstant, id)
  return ok and not Util.IsSecret(class) and class == 0
end
Catalog.IsConsumable = isConsumable

-- The consumables in my bags: item numbers, each once. Empty where the game hides the bags.
function Catalog.Bags()
  local out, seen = {}, {}
  local C = _G.C_Container
  if not (C and C.GetContainerNumSlots and C.GetContainerItemID) then return out end
  for bag = 0, 4 do
    local ok, slots = pcall(C.GetContainerNumSlots, bag)
    if ok and not Util.IsSecret(slots) and type(slots) == "number" then
      for slot = 1, math.min(slots, 64) do
        local ok2, id = pcall(C.GetContainerItemID, bag, slot)
        if ok2 and not Util.IsSecret(id) and type(id) == "number" and not seen[id] then
          seen[id] = true
          if isConsumable(id) then out[#out + 1] = id end
        end
      end
    end
  end
  return out
end

-- The consumables the guild's crafters can make: item numbers, each once.
function Catalog.Crafted()
  local out, seen = {}, {}
  local P = HSQ.Professions
  if not (P and P.Recipes) then return out end
  local ok, list = pcall(P.Recipes, P)
  if not ok or type(list) ~= "table" then return out end
  for _, e in ipairs(list) do
    local id = type(e) == "table" and e.item or nil
    if type(id) == "number" and not seen[id] then
      seen[id] = true
      if isConsumable(id) then out[#out + 1] = id end
    end
  end
  return out
end

local function nameOf(id)
  local Supplies = HSQ.Supplies
  return Supplies and Supplies.ItemName and Supplies.ItemName(id) or (D.ITEMS[id] and D.ITEMS[id].en) or tostring(id)
end

-- The whole catalog, built once when the list opens:
--   { { key, label, items = { { id, name, lower, en, kind, section } } } }  (no empty sections)
function Catalog.Build()
  local by, listed = {}, {}
  local function put(section, id, kind)
    if listed[id] then return end
    listed[id] = true
    local name = nameOf(id)
    local d = D.ITEMS[id]
    local items = by[section]
    if not items then items = {}; by[section] = items end
    items[#items + 1] = { id = id, name = name, lower = name:lower(), en = d and d.en and d.en:lower() or nil,
      kind = kind, section = section }
  end
  for id, d in pairs(D.ITEMS) do
    local kind = d.kind or "other"
    if D.Live(id) then put(COUNT[kind] and kind or "other", id, kind) end
  end
  for _, id in ipairs(Catalog.Crafted()) do put("crafted", id, nil) end
  for _, id in ipairs(Catalog.Bags()) do put("bags", id, nil) end
  local out = {}
  for _, s in ipairs(Catalog.SECTIONS) do
    local items = by[s.key]
    if items and #items > 0 then
      table.sort(items, function(a, b)
        if a.lower ~= b.lower then return a.lower < b.lower end
        return a.id < b.id
      end)
      out[#out + 1] = { key = s.key, label = s.label, items = items }
    end
  end
  return out
end

-- The sections of a built catalog that are left for a search and a section
-- choice (nil or "" for none): the same shape, only what matches.
function Catalog.Filter(built, query, section)
  local q = type(query) == "string" and Util.Trim(query):lower() or ""
  local out = {}
  for _, s in ipairs(built or {}) do
    if not section or section == "" or section == s.key then
      local items = {}
      for _, it in ipairs(s.items) do
        if q == "" or it.lower:find(q, 1, true) or (it.en and it.en:find(q, 1, true)) or tostring(it.id) == q then
          items[#items + 1] = it
        end
      end
      if #items > 0 then out[#out + 1] = { key = s.key, label = s.label, items = items } end
    end
  end
  return out
end
