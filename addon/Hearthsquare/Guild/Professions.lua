-- Artisan's Row data: your professions and recipes (read when you open a
-- profession window), shared with guildmates who run Hearthsquare (if your
-- Privacy Ledger allows), so anyone can see who crafts what and when shared
-- cooldowns are ready.
local _, HSQ = ...
local Professions = HSQ:NewModule("Professions")
local Util, L, Items = HSQ.Util, HSQ.L, HSQ.Items

local ASK_EVERY = 15 * 60

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g end
end

local function mine()
  HSQ.DB.char.professions = HSQ.DB.char.professions or {}
  return HSQ.DB.char.professions
end

-- A profession needs a real name: text with something in it, of a sane length.
function Professions.ValidName(name)
  return type(name) == "string" and #name <= 40 and name:find("%S") ~= nil
end

-- A member under the full name ("Neo Andersons"), whichever way it was written or kept
-- (old saved data and some senders have the first name alone).
local function fullName(name)
  if type(name) ~= "string" then return name end
  return HSQ.Members:FullNameOf(name) or Util.FullName(name) or name
end

local index   -- the recipe index (below), thrown away when professions change
local rekeyed -- the roster version the saved people were last re-keyed against

local function cache()
  local g = HSQ.DB:Guild()
  if not g then return nil end
  local c = g.professions
  if type(c) ~= "table" then c = {}; g.professions = c end
  -- a save from an older build may lack one of the three
  if type(c.people) ~= "table" then c.people = {} end
  if type(c.known) ~= "table" then c.known = {} end
  if type(c.names) ~= "table" then c.names = {} end
  local stamp = HSQ.Members and HSQ.Members.version
  if type(c.people) == "table" and rekeyed ~= stamp then
    rekeyed = stamp
    local moves
    for name in pairs(c.people) do
      local full = fullName(name)
      if full ~= name and c.people[full] == nil then moves = moves or {}; moves[name] = full end
    end
    if moves then
      for name, full in pairs(moves) do c.people[full] = c.people[name]; c.people[name] = nil end
      index = nil
    end
  end
  return c
end

-- A recipe's name (recipes are spells in the game's data).
function Professions:RecipeName(id)
  local c = cache()
  if c and c.names[id] then return c.names[id] end
  local name
  if C_Spell and C_Spell.GetSpellName then name = call(C_Spell.GetSpellName, id) end
  if not name and C_Spell and C_Spell.GetSpellInfo then
    local info = call(C_Spell.GetSpellInfo, id)
    name = type(info) == "table" and info.name or nil
  end
  if type(name) ~= "string" or name == "" then name = nil end
  if c and name then c.names[id] = name end
  if name then return name end
  -- the spell has no name here: the item the recipe makes says what it is
  -- (not kept: the game may still be loading the item, or answer better later)
  local item = self:MadeItem(id)
  local made = item and HSQ.Items and HSQ.Items.Name and HSQ.Items.Name(item) or nil
  if type(made) == "string" and made ~= "" then return made end
  return "Recipe " .. id
end

-- The picture the game hands out for a recipe that has none of its own
-- (interface\icons\temp, a gold W). Pages show the made item instead.
Professions.NO_PICTURE = 136235

-- Is this recipe in the game? False only when the game itself says there is
-- no spell with this number. True when the game cannot be asked.
function Professions:InGame(id)
  local n, S = tonumber(id), C_Spell
  if not (n and S and S.DoesSpellExist) then return true end
  local ok, there = pcall(S.DoesSpellExist, n)
  if not ok or there == nil then return true end
  return there and true or false
end

-- The item a recipe makes when its crafter did not share it: the consumables
-- table, then the game's own answer. Asked once per recipe.
local madeBy
local function made(id)
  local n = tonumber(id)
  if not n then return nil end
  if not madeBy then
    madeBy = {}
    local D = HSQ.SupplyData
    for item, r in pairs(D and D.RECIPES or {}) do
      if type(r) == "table" and tonumber(r.spell) then madeBy[tonumber(r.spell)] = item end
    end
  end
  local item = madeBy[n]
  if item == nil then
    item = false
    local T = C_TradeSkillUI
    if T and T.GetRecipeOutputItemData then
      local out = call(T.GetRecipeOutputItemData, n)
      local got = type(out) == "table" and tonumber(out.itemID) or nil
      if got and got > 0 then item = got end
    end
    madeBy[n] = item
  end
  return item or nil
end

-- Read the open profession window.
function Professions:Scan()
  local T = C_TradeSkillUI
  if not (T and T.GetAllRecipeIDs) then return end
  local profName, skill
  if T.GetBaseProfessionInfo then
    local info = call(T.GetBaseProfessionInfo)
    if type(info) == "table" then profName, skill = info.professionName, info.skillLevel end
  end
  if not Professions.ValidName(profName) and T.GetTradeSkillLine then
    local _, name, rank = call(T.GetTradeSkillLine)
    profName, skill = name, rank
  end
  -- the game answers with an empty name while the window is still filling in
  if not Professions.ValidName(profName) then return end
  local ids = call(T.GetAllRecipeIDs) or {}
  local learned, all, outputs, cds = {}, {}, {}, {}
  local c = cache()
  local now = Util.Now()
  local before = mine()[profName]
  local oldCds = type(before) == "table" and type(before.cds) == "table" and before.cds or {}
  for _, id in ipairs(ids) do
    local info = T.GetRecipeInfo and call(T.GetRecipeInfo, id)
    local known = false
    all[#all + 1] = id
    if type(info) == "table" then
      if c and info.name then c.names[id] = info.name end
      if info.learned then
        learned[#learned + 1] = id
        known = true
      end
    end
    if T.GetRecipeOutputItemData then
      local out = call(T.GetRecipeOutputItemData, id)
      if type(out) == "table" and out.itemID then outputs[id] = out.itemID end
    end
    if T.GetRecipeCooldown then
      local secs = call(T.GetRecipeCooldown, id)
      local old = oldCds[id]
      if type(secs) == "number" and secs > 0 then
        cds[id] = now + secs
      elseif known and type(old) == "number" and old <= now then
        -- a cooldown seen earlier that has ended: kept, so the recipe still shows as ready
        cds[id] = old
      end
    end
  end
  -- a window that is still filling in can answer with no learned recipe at
  -- all: a list read earlier is never replaced by an empty one
  if #learned == 0 and type(before) == "table" and type(before.recipes) == "table" and #before.recipes > 0 then return end
  local p = mine()
  p[profName] = { skill = skill, recipes = learned, outputs = outputs, cds = cds, t = now }
  if c then
    c.known[profName] = c.known[profName] or {}
    for _, id in ipairs(all) do c.known[profName][id] = true end
    self:Store(HSQ.Members.me, self:Summary())
  end
  HSQ:Fire("PROFESSIONS_UPDATED")
end

-- What we share: { [profession] = { skill, r = {ids}, o = {id = item}, cd = {id = readyAt} } }
function Professions:Summary()
  local out = {}
  for name, p in pairs(mine()) do
    out[name] = { skill = p.skill, r = p.recipes, o = p.outputs, cd = p.cds }
  end
  return out
end

function Professions:Forget(name)
  local c = cache()
  if c and c.people[name] then c.people[name] = nil; HSQ:Fire("PROFESSIONS_UPDATED") end
end
HSQ.Privacy:OnForget("professions", function(name) Professions:Forget(name) end)

function Professions:Store(name, data)
  name = fullName(name)
  local c = cache()
  if not c or type(data) ~= "table" then return end
  -- a member who asked to keep their professions private: no copy is kept
  if name ~= HSQ.Members.me and HSQ.Privacy:Asked(name, "professions") then c.people[name] = nil; return end
  local clean = {}
  for prof, p in pairs(data) do
    if Professions.ValidName(prof) and type(p) == "table" and type(p.r) == "table" and #p.r <= 1500 then
      clean[prof] = { skill = tonumber(p.skill), r = p.r, o = type(p.o) == "table" and p.o or {}, cd = type(p.cd) == "table" and p.cd or {} }
    end
  end
  c.people[name] = { profs = clean, t = Util.Now() }
  HSQ:Fire("PROFESSIONS_UPDATED")
end

function Professions:People() local c = cache(); return c and c.people or {} end

-- Recipe numbers may arrive as numbers or as text, depending on how they travelled.
local function at(t, id)
  if type(t) ~= "table" then return nil end
  local v = t[id]
  if v == nil then v = t[tostring(id)] end
  if v == nil and tonumber(id) then v = t[tonumber(id)] end
  return v
end

-- A crafter's recipes in one profession without the ones the game does not
-- know (a list from another version of the game, or a made-up one). Kept per
-- list, so the game is asked once.
local inGame = setmetatable({}, { __mode = "k" })
function Professions.RecipesIn(p)
  local r = type(p) == "table" and type(p.r) == "table" and p.r or nil
  if not r then return {} end
  local out = inGame[r]
  if not out then
    out = {}
    for _, id in ipairs(r) do
      if Professions:InGame(id) then out[#out + 1] = id end
    end
    inGame[r] = out
  end
  return out
end

---------------------------------------------------------------------------
-- Reading for the screens (Artisan's Row)
---------------------------------------------------------------------------
-- May this member be listed? Never when they asked to keep their professions private.
function Professions:Listed(name)
  return name == HSQ.Members.me or not HSQ.Privacy:Asked(name, "professions")
end

---------------------------------------------------------------------------
-- The recipe index: every shared recipe once with who knows it, and every
-- crafted item with who makes it. Built the first time it is needed and thrown
-- away when professions change, so a search or an item tooltip never walks
-- through every member. Members who keep their professions private are not in it.
---------------------------------------------------------------------------
-- (index is declared above cache)

local function buildIndex(people)
  local ix = { people = people, byId = {}, list = {}, items = {}, have = {}, cover = {}, order = {} }
  local names = {}
  for name, person in pairs(people) do
    if type(person) == "table" and type(person.profs) == "table" and Professions:Listed(name) then names[#names + 1] = name end
  end
  table.sort(names) -- so every recipe's crafters come out in name order
  for _, name in ipairs(names) do
    for prof, p in pairs(people[name].profs) do
      local have = ix.have[prof]
      if not have then
        have = {}
        ix.have[prof] = have
      end
      for _, raw in ipairs(Professions.RecipesIn(p)) do
        local id = tonumber(raw) or raw
        have[id] = true
        local e = ix.byId[id]
        if not e then
          local recipe = Professions:RecipeName(id)
          e = { id = id, prof = prof, name = recipe, lower = recipe:lower(), crafters = {} }
          ix.byId[id] = e
          ix.list[#ix.list + 1] = e
        end
        if e.crafters[#e.crafters] ~= name then e.crafters[#e.crafters + 1] = name end
        -- what it makes: only recipes somebody has learned count (the shared
        -- output lists also cover recipes their owner hasn't learned)
        local item = at(p.o, raw) or made(raw)
        item = tonumber(item) or item
        if type(item) == "number" or type(item) == "string" then
          e.item = e.item or item
          local makers = ix.items[item]
          if not makers then
            makers = {}
            ix.items[item] = makers
          end
          if makers[#makers] ~= name then makers[#makers + 1] = name end
        end
      end
    end
  end
  table.sort(ix.list, function(a, b)
    if a.lower ~= b.lower then return a.lower < b.lower end
    return tostring(a.id) < tostring(b.id)
  end)
  return ix
end

local function theIndex()
  local c = cache()
  local people = c and c.people or nil
  if not index or index.people ~= people then index = buildIndex(people or {}) end
  return index
end

HSQ:On("PROFESSIONS_UPDATED", function() index = nil end)
HSQ:On("PRIVACY_CHANGED", function() index = nil end)
-- who is online changes the order crafters are named in
HSQ:On("ROSTER_UPDATED", function() if index then index.order = {} end end)

-- Every shared recipe, sorted by name: { { id, name, lower, prof, item, crafters = { names } } }
-- (lower = the name in lower case, for searching; item = what it makes, when known).
-- The list is shared: read it, don't change it.
function Professions:Recipes() return theIndex().list end

-- The item a recipe makes, or nil: what its crafters shared, else the
-- consumables table or the game's own answer.
function Professions:MadeItem(id)
  local e = index and index.byId[tonumber(id) or id]
  if e and e.item then return e.item end
  return made(id)
end

-- One shared recipe by its number (the same entry as in Recipes), or nil.
function Professions:Recipe(id) return theIndex().byId[tonumber(id) or id] end

-- The crafters of one recipe with what the page says about each, in name order:
-- { { name, skill, max, t, ready } } (t = when their list was read, ready = when
-- this recipe's cooldown ends, only for those it was seen running for).
function Professions:CraftersOfRecipe(id)
  local out = {}
  local e = self:Recipe(id)
  if not e then return out end
  local people = self:People()
  for _, name in ipairs(e.crafters) do
    local person = people[name]
    if person and self:Listed(name) then
      local p = person.profs[e.prof]
      local row = { name = name, t = person.t }
      if type(p) == "table" then
        row.skill, row.max, row.ready = p.skill, self:MaxSkill(name, e.prof, p.skill), at(p.cd, e.id)
      end
      out[#out + 1] = row
    end
  end
  return out
end

-- How much of a profession the guild knows: how many of the recipes the game
-- listed for it (seen when its window was opened here) at least one member has
-- learned, and how many the game listed. 0, 0 until that window was opened once.
function Professions:Coverage(prof)
  local c = cache()
  local all = c and c.known[prof]
  if type(all) ~= "table" then return 0, 0 end
  local ix = theIndex()
  local memo = ix.cover[prof]
  if not memo then
    local have, known, total = ix.have[prof] or {}, 0, 0
    for id in pairs(all) do
      total = total + 1
      if have[tonumber(id) or id] then known = known + 1 end
    end
    memo = { known, total }
    ix.cover[prof] = memo
  end
  return memo[1], memo[2]
end

-- Guildmates whose recipes make this item, the ones online first (then by name),
-- and how many of them are online. Never anyone who keeps professions private.
-- Runs for every item tooltip: one lookup in the index, remembered until the
-- roster or the professions change. The list is shared: read it, don't change it.
function Professions:CraftersOf(itemId)
  local id = tonumber(itemId) or itemId
  if id == nil then return {}, 0 end
  local ix = theIndex()
  local hit = ix.order[id]
  if hit then return hit.names, hit.online end
  local makers = ix.items[id]
  if not makers then return {}, 0 end
  local names, off = {}, {}
  for _, name in ipairs(makers) do
    if self:Listed(name) then
      local m = HSQ.Members:Get(name)
      if m and m.online then names[#names + 1] = name else off[#off + 1] = name end
    end
  end
  local online = #names
  for _, name in ipairs(off) do names[#names + 1] = name end
  ix.order[id] = { names = names, online = online }
  return names, online
end

-- What a recipe needs, as the game tells it (also for recipes I haven't learned):
-- { { item = id, need = count } }, or nil when the game says nothing.
local materials = {}
function Professions:Materials(recipeId)
  local id = tonumber(recipeId)
  if not id then return nil end
  if materials[id] then return materials[id] end
  local T = _G.C_TradeSkillUI
  if not (T and T.GetRecipeSchematic) then return nil end
  local schematic = call(T.GetRecipeSchematic, id, false)
  local slots = type(schematic) == "table" and schematic.reagentSlotSchematics
  if type(slots) ~= "table" then return nil end
  local kinds = _G.Enum and _G.Enum.CraftingReagentType
  local basic = type(kinds) == "table" and kinds.Basic or nil
  local out = {}
  for _, slot in ipairs(slots) do
    -- the plain materials only: no optional or finishing extras
    if type(slot) == "table" and slot.required ~= false and (basic == nil or slot.reagentType == nil or slot.reagentType == basic) then
      local first = type(slot.reagents) == "table" and slot.reagents[1]
      local item, need = type(first) == "table" and first.itemID, slot.quantityRequired
      if not Util.IsSecret(item) and not Util.IsSecret(need) and type(item) == "number" and type(need) == "number"
        and need > 0 and #out < 8 then
        out[#out + 1] = { item = item, need = need }
      end
    end
  end
  if #out == 0 then return nil end
  materials[id] = out
  return out
end

-- The top of a profession's skill bar: what the member's character sheet says
-- when it is known, else 300 (or the next step of 75 above their skill).
function Professions:MaxSkill(name, prof, skill)
  local gear = HSQ.Gear and HSQ.Gear:Get(name)
  for _, p in ipairs(type(gear) == "table" and type(gear.profs) == "table" and gear.profs or {}) do
    if p.n == prof and type(p.m) == "number" and p.m > 0 then return math.max(p.m, tonumber(skill) or 0) end
  end
  local cap = 300
  while type(skill) == "number" and skill > cap do cap = cap + 75 end
  return cap
end

-- Every profession somebody shared, with its crafters, sorted by name:
-- { { name, crafters = { { name, skill, max, recipes, t, cd } } } }
-- (t = when their list was read, cd = when their soonest shared cooldown ends)
function Professions:ByProfession()
  local byName, out = {}, {}
  for name, person in pairs(self:People()) do
    if self:Listed(name) then
      for prof, p in pairs(person.profs) do
        local entry = byName[prof]
        if not entry then
          entry = { name = prof, crafters = {} }
          byName[prof] = entry
          out[#out + 1] = entry
        end
        local soonest
        for _, ready in pairs(type(p.cd) == "table" and p.cd or {}) do
          if type(ready) == "number" and (not soonest or ready < soonest) then soonest = ready end
        end
        entry.crafters[#entry.crafters + 1] = { name = name, skill = p.skill, max = self:MaxSkill(name, prof, p.skill),
          recipes = #Professions.RecipesIn(p), t = person.t, cd = soonest }
      end
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- One crafter's recipes in a profession, sorted by name: { { id, name, item, ready } }
-- (item = what it makes, ready = when its cooldown ends; both only when known).
function Professions:RecipesOf(name, prof)
  local out = {}
  local person = self:People()[name]
  local p = person and self:Listed(name) and person.profs[prof]
  if not p then return out end
  for _, id in ipairs(Professions.RecipesIn(p)) do
    out[#out + 1] = { id = id, name = self:RecipeName(id), item = at(p.o, id) or made(id), ready = at(p.cd, id) }
  end
  table.sort(out, function(a, b) if a.name ~= b.name then return a.name < b.name end return tostring(a.id) < tostring(b.id) end)
  return out
end

-- My own professions, sorted by name: { { name, skill, max, recipes, cds = { { id, name, ready } }, t } }
-- recipes is nil for a profession whose window hasn't been opened yet.
function Professions:Mine()
  local me, out, seen = HSQ.Members.me, {}, {}
  for name, p in pairs(mine()) do
    local cds = {}
    for id, ready in pairs(p.cds or {}) do cds[#cds + 1] = { id = id, name = self:RecipeName(tonumber(id) or id), ready = ready } end
    table.sort(cds, function(a, b) return a.ready < b.ready end)
    seen[name] = true
    out[#out + 1] = { name = name, skill = p.skill, max = self:MaxSkill(me, name, p.skill), recipes = #(p.recipes or {}), cds = cds, t = p.t }
  end
  -- professions the character sheet knows but whose window was never opened
  local gear = HSQ.Gear and HSQ.Gear:Mine()
  for _, p in ipairs(type(gear) == "table" and type(gear.profs) == "table" and gear.profs or {}) do
    if type(p.n) == "string" and not seen[p.n] then
      seen[p.n] = true
      out[#out + 1] = { name = p.n, skill = p.r, max = self:MaxSkill(me, p.n, p.r), cds = {} }
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- Ask online guildmates' addons for their professions (at most every 15 minutes).
function Professions:AskGuild(force)
  -- Guild data on Light or Manual: an automatic ask waits until data may come (Core/DataFlow.lua)
  local DF = HSQ.DataFlow
  if not force and DF and not DF:Allowed("heavy") then DF:Defer("PQ", function() Professions:AskGuild(false) end); return end
  local last = self.lastAsk or 0
  if not force and GetTime() - last < ASK_EVERY then return end
  self.lastAsk = GetTime()
  HSQ.Comm:Send("PQ", {}, "GUILD", nil, "BULK")
end

-- Who can craft something whose recipe name contains `text`.
function Professions:WhoCrafts(text)
  local f, out = (text or ""):lower(), {}
  if f == "" then return out end
  for name, person in pairs(self:People()) do
    for prof, p in pairs(person.profs) do
      for _, id in ipairs(Professions.RecipesIn(p)) do
        local rn = self:RecipeName(id)
        if rn:lower():find(f, 1, true) then out[#out + 1] = { name = name, recipe = rn, prof = prof, id = id, item = at(p.o, id) or made(id) } end
      end
    end
  end
  table.sort(out, function(a, b) if a.recipe ~= b.recipe then return a.recipe < b.recipe end return a.name < b.name end)
  return out
end

-- Shared cooldowns: { name, prof, recipe, ready, id, item }
function Professions:Cooldowns()
  local out = {}
  for name, person in pairs(self:People()) do
    for prof, p in pairs(person.profs) do
      for id, ready in pairs(p.cd or {}) do
        out[#out + 1] = { name = name, prof = prof, recipe = self:RecipeName(tonumber(id) or id), ready = ready,
          id = tonumber(id) or id, item = at(p.o, id) }
      end
    end
  end
  table.sort(out, function(a, b) return a.ready < b.ready end)
  return out
end

-- Cooldowns of one person's recipes that come back at the same moment (ten
-- Transmutes share one timer) are one entry: { cd = the first, recipes = { names } }.
-- `list` is Professions:Cooldowns() (soonest first); `keep(c)` may drop entries.
function Professions.GroupCooldowns(list, keep)
  local groups = {}
  for _, c in ipairs(list or {}) do
    if not keep or keep(c) then
      local g
      for i = #groups, math.max(1, #groups - 12), -1 do
        local o = groups[i]
        if o.cd.name == c.name and o.cd.prof == c.prof and math.abs(o.cd.ready - c.ready) <= 60 then g = o; break end
      end
      if g then g.recipes[#g.recipes + 1] = c.recipe else groups[#groups + 1] = { cd = c, recipes = { c.recipe } } end
    end
  end
  return groups
end

-- Recipes seen in the game's lists that nobody in the guild has learned (for recruiting).
function Professions:Missing(prof)
  local c = cache()
  if not c or not c.known[prof] then return {} end
  local have = theIndex().have[prof] or {} -- what the members who may be listed have learned
  local out = {}
  for id in pairs(c.known[prof]) do
    if not have[tonumber(id) or id] then out[#out + 1] = { id = id, name = self:RecipeName(id) } end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- Does the guild's data for this profession exist? True when at least one member
-- who may be listed (never a private one) shared it, so "nobody knows" means
-- something. Without that, a recipe nobody is known to have is just unknown.
function Professions:HasData(prof)
  return theIndex().have[prof] ~= nil
end

-- Recipes seen in the game's lists that none of the listed members has learned, kept
-- until professions change: by the item they make (from shared output lists) and by
-- lower case recipe name. Only for professions somebody shared (HasData).
local function unclaimed(ix)
  if ix.lost then return ix.lost end
  local lost = { byItem = {}, byName = {} }
  ix.lost = lost
  for name, person in pairs(ix.people) do
    if type(person) == "table" and type(person.profs) == "table" and Professions:Listed(name) then
      for prof, p in pairs(person.profs) do
        local have = ix.have[prof]
        if have and type(p) == "table" and type(p.o) == "table" then
          for recipe, item in pairs(p.o) do
            local item_ = tonumber(item)
            if item_ and not have[tonumber(recipe) or recipe] and not ix.items[item_] then lost.byItem[item_] = prof end
          end
        end
      end
    end
  end
  local c = cache()
  for prof, ids in pairs(c and c.known or {}) do
    local have = ix.have[prof]
    if have and type(ids) == "table" then
      for id in pairs(ids) do
        local rid = tonumber(id) or id
        if not have[rid] then
          local key = Professions:RecipeName(rid):lower()
          lost.byName[key] = lost.byName[key] or prof
        end
      end
    end
  end
  return lost
end

-- The profession of a crafted item whose recipe nobody in the guild is known to have
-- learned, or nil (also nil when nothing is known about it, or about its profession).
function Professions:UnclaimedItem(itemId)
  local id = tonumber(itemId)
  if not id then return nil end
  return unclaimed(theIndex()).byItem[id]
end

-- The same for a recipe item ("Pattern: Runecloth Bag"), by the recipe's name: text
-- before a colon is the kind of recipe and is left off.
function Professions:UnclaimedRecipeItem(itemName)
  if type(itemName) ~= "string" or Util.IsSecret(itemName) then return nil end
  local bare = itemName:match("^[^:]+:%s*(.+)$") or itemName
  return unclaimed(theIndex()).byName[bare:lower()]
end

-- Crafted items a guildmate can make that beat what I wear in that slot.
function Professions:UpgradesForMe()
  local out = {}
  local gear = HSQ.Gear:Mine()
  local SLOT_FOR = { INVTYPE_HEAD = 1, INVTYPE_NECK = 2, INVTYPE_SHOULDER = 3, INVTYPE_CHEST = 5, INVTYPE_ROBE = 5, INVTYPE_WAIST = 6,
    INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_FINGER = 11, INVTYPE_TRINKET = 13,
    INVTYPE_CLOAK = 15, INVTYPE_WEAPON = 16, INVTYPE_2HWEAPON = 16, INVTYPE_WEAPONMAINHAND = 16, INVTYPE_SHIELD = 17,
    INVTYPE_HOLDABLE = 17, INVTYPE_WEAPONOFFHAND = 17, INVTYPE_RANGED = 18 }
  local seen = {}
  for name, person in pairs(self:People()) do
    if name ~= HSQ.Members.me then
      for prof, p in pairs(person.profs) do
        -- the shared output lists also cover recipes their owner hasn't learned
        local learned = {}
        for _, id in ipairs(p.r) do learned[tonumber(id) or id] = true end
        for recipe, itemId in pairs(p.o or {}) do
          if learned[tonumber(recipe) or recipe] and not seen[itemId] then
            local d = Items.Describe(itemId)
            local slot = d.loc and SLOT_FOR[d.loc]
            if slot and d.ilvl then
              local wornLink = gear.slots and gear.slots[slot]
              local worn = wornLink and Items.Describe(wornLink).ilvl or 0
              if d.ilvl > worn + 4 then
                seen[itemId] = true
                out[#out + 1] = { crafter = name, link = d.link or d.name, ilvl = d.ilvl, worn = worn, recipe = self:RecipeName(tonumber(recipe) or recipe),
                  item = itemId, prof = prof, slot = slot, wornLink = wornLink }
              end
            end
          end
        end
      end
    end
  end
  table.sort(out, function(a, b) return (a.ilvl - a.worn) > (b.ilvl - b.worn) end)
  return out
end

function Professions:CheckMyCooldowns()
  local now = Util.Now()
  HSQ.DB.char.cdNotified = HSQ.DB.char.cdNotified or {}
  for prof, p in pairs(mine()) do
    for id, ready in pairs(p.cds or {}) do
      local key = prof .. id .. ready
      if ready <= now and not HSQ.DB.char.cdNotified[key] then
        HSQ.DB.char.cdNotified[key] = true
        if HSQ.Notify then HSQ.Notify:Show({ title = L["Cooldown ready"], text = self:RecipeName(id), icon = "Interface\\Icons\\Trade_Alchemy" }) end
      end
    end
  end
end

-- Throw away nameless professions saved by older versions (mine and the guild's).
function Professions:DropNameless()
  for name in pairs(mine()) do
    if not Professions.ValidName(name) then mine()[name] = nil end
  end
  -- and a member's entry without a list of professions: every reader expects the list
  local people = self:People()
  for name, person in pairs(people) do
    if type(person) ~= "table" or type(person.profs) ~= "table" then
      people[name] = nil
    else
      for prof, p in pairs(person.profs) do
        if not Professions.ValidName(prof) or type(p) ~= "table" or type(p.r) ~= "table" then person.profs[prof] = nil end
      end
    end
  end
  local c = cache()
  for prof in pairs(c and c.known or {}) do
    if not Professions.ValidName(prof) then c.known[prof] = nil end
  end
end

function Professions:OnEnable()
  pcall(Professions.DropNameless, Professions)
  HSQ:OnWoW("TRADE_SKILL_SHOW", function() C_Timer.After(1, function() pcall(Professions.Scan, Professions) end) end)
  HSQ:OnWoW("TRADE_SKILL_LIST_UPDATE", Util.Throttle(function() pcall(Professions.Scan, Professions) end, 5))
  HSQ.Comm:Register("PQ", function(_, sender)
    if not HSQ.Privacy:Allows("professions") or not next(mine()) then return end
    C_Timer.After(Util.Jitter(1, 6), function() HSQ.Comm:Send("PA", Professions:Summary(), "WHISPER", sender, "BULK") end)
  end)
  HSQ.Comm:Register("PA", function(d, sender) Professions:Store(sender, d) end)
  HSQ:Ticker(60, function() Professions:CheckMyCooldowns() end)
end
