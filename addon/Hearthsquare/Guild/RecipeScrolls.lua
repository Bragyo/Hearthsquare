-- Recipe scrolls I carry that a guildmate still needs: my bags as they are now, my
-- bank as it was when I last stood at it. Nothing here opens, pings or sends anything:
-- the Recipe book (Artisan's Row) reads it when the player looks (docs/RECIPES-PLAN.md).
local _, HSQ = ...
local Scrolls = HSQ:NewModule("RecipeScrolls")
local Util, Items = HSQ.Util, HSQ.Items

Scrolls.RECIPE_KIND = 9 -- the game's item class for recipes (patterns, plans, formulas)
Scrolls.LAST_BAG = 5    -- the backpack, four bags, the reagent bag
Scrolls.BANK_TABS = 9   -- Enum.BagIndex.CharacterBankTab_1 to _9
Scrolls.MAX_KEPT = 200  -- scrolls remembered from the bank

local function clean(v)
  if Util.IsSecret(v) then return nil end
  return v
end

-- Is this item a recipe scroll?
local function isScroll(id)
  local C = _G.C_Item
  if C and C.GetItemInfoInstant then
    local ok, _, _, _, _, _, classID = pcall(C.GetItemInfoInstant, id)
    if ok and classID ~= nil then return clean(classID) == Scrolls.RECIPE_KIND end
  end
  return Items.Describe(id).classID == Scrolls.RECIPE_KIND
end

-- The recipe scrolls in some bags that can still be handed on (not bound to me):
-- { [item] = how many }. nil when the game says nothing about these bags (the bank
-- from afar, a fight).
local function read(bags)
  local C = _G.C_Container
  if not (type(C) == "table" and type(C.GetContainerNumSlots) == "function" and type(C.GetContainerItemInfo) == "function") then
    return nil
  end
  local out, any = {}, false
  for _, bag in ipairs(bags) do
    local ok, n = pcall(C.GetContainerNumSlots, bag)
    n = ok and clean(n) or nil
    if type(n) == "number" and n > 0 then
      any = true
      for slot = 1, math.min(n, 200) do
        local ok2, item = pcall(C.GetContainerItemInfo, bag, slot)
        if ok2 and type(item) == "table" then
          local id, count = clean(item.itemID), clean(item.stackCount)
          if type(id) == "number" and not clean(item.isBound) and isScroll(id) then
            out[id] = (out[id] or 0) + (type(count) == "number" and count or 1)
          end
        end
      end
    end
  end
  return any and out or nil
end

local function myBags()
  local out = {}
  for bag = 0, Scrolls.LAST_BAG do out[#out + 1] = bag end
  return out
end

local function bankBags()
  local E = _G.Enum and _G.Enum.BagIndex
  local out = {}
  for i = 1, Scrolls.BANK_TABS do
    local bag = type(E) == "table" and E["CharacterBankTab_" .. i] or nil
    if type(bag) == "number" then out[#out + 1] = bag end
  end
  return out
end

-- I stand at my bank: the scrolls in it are kept until the next visit.
function Scrolls:ReadBank()
  if not self.bankOpen or not HSQ.DB.char then return false end
  local found = read(bankBags())
  if not found then return false end
  local kept, n = {}, 0
  for id in pairs(found) do
    if n < Scrolls.MAX_KEPT then
      kept[id] = true
      n = n + 1
    end
  end
  HSQ.DB.char.bankScrolls = kept
  HSQ:Fire("RECIPE_SCROLLS")
  return true
end

-- How many of an item my bank holds right now, or nil when the game does not say.
local function inBank(id)
  local C = _G.C_Item
  if not (C and C.GetItemCount) then return nil end
  local ok1, bags = pcall(C.GetItemCount, id, false)
  local ok2, total = pcall(C.GetItemCount, id, true)
  bags, total = ok1 and clean(bags) or nil, ok2 and clean(total) or nil
  if type(bags) ~= "number" or type(total) ~= "number" then return nil end
  return math.max(0, total - bags)
end

-- The skill a scroll asks for and the profession it names, from the game's tooltip
-- text for the item (kept once it was read; the game may still be loading the item).
local needOf = {}
local function scrollNeed(id)
  local hit = needOf[id]
  if hit then return hit end
  local T, P = _G.C_TooltipInfo, HSQ.Professions
  if not (type(T) == "table" and type(T.GetItemByID) == "function" and P and P.ScrollNeed) then return nil end
  local ok, data = pcall(T.GetItemByID, id)
  if not ok or type(data) ~= "table" then return nil end
  local skill, prof = P.ScrollNeed(data)
  if not skill then return nil end
  hit = { skill = skill, prof = prof }
  needOf[id] = hit
  return hit
end

-- The scrolls I carry that a guildmate still needs, the ones somebody marked as wanted
-- first, then the ones with the most takers:
--   { { item, name, link, quality, icon, count, where = "bags" or "bank", recipe, prof, need,
--       needers = { { name, skill, wants, can, t } } } }
-- needers is Professions:Needers without me. Only scrolls whose recipe is in the recipe
-- book, and only members whose list for that profession is here.
function Scrolls:List()
  local P = HSQ.Professions
  local out = {}
  if not (P and P.RecipeOfScroll and P.Needers) then return out end
  local me = HSQ.Members.me
  local function add(id, where, count)
    local d = Items.Describe(id)
    if type(d.name) ~= "string" or Util.IsSecret(d.name) then return end
    local n = scrollNeed(id)
    local recipe, prof = P:RecipeOfScroll(d.name, n and n.prof or nil)
    if not recipe then return end
    if n and P.NoteNeed then P:NoteNeed(recipe, n.skill) end
    local needers, wanted = {}, 0
    for _, who in ipairs(P:Needers(recipe, n and n.skill or nil)) do
      if who.name ~= me then
        needers[#needers + 1] = who
        if who.wants then wanted = wanted + 1 end
      end
    end
    if #needers == 0 then return end
    out[#out + 1] = { item = id, name = d.name, link = d.link, quality = d.quality, icon = d.icon, count = count, where = where,
      recipe = recipe, prof = prof, need = n and n.skill or nil, needers = needers, wanted = wanted }
  end
  local bags = read(myBags()) or {}
  for id, count in pairs(bags) do add(id, "bags", count) end
  local kept = HSQ.DB.char and HSQ.DB.char.bankScrolls
  for raw in pairs(type(kept) == "table" and kept or {}) do
    local id = tonumber(raw)
    if id and not bags[id] then
      local count = inBank(id)
      -- gone from the bank since (the game counts it without a visit): not listed
      if count == nil or count > 0 then add(id, "bank", count or 1) end
    end
  end
  table.sort(out, function(a, b)
    if (a.wanted > 0) ~= (b.wanted > 0) then return a.wanted > 0 end
    if #a.needers ~= #b.needers then return #a.needers > #b.needers end
    if a.name ~= b.name then return a.name < b.name end
    return a.item < b.item
  end)
  return out
end

function Scrolls:OnEnable()
  HSQ:OnWoW("BANKFRAME_OPENED", function()
    Scrolls.bankOpen = true
    C_Timer.After(0.5, function() pcall(Scrolls.ReadBank, Scrolls) end)
  end)
  HSQ:OnWoW("BANKFRAME_CLOSED", function() Scrolls.bankOpen = false end)
  -- something moved while I stand at the bank
  HSQ:OnWoW("PLAYERBANKSLOTS_CHANGED", Util.Throttle(function() pcall(Scrolls.ReadBank, Scrolls) end, 2))
end
