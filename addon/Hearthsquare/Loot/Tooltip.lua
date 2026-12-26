-- Item tooltips everywhere: who reserved it, who can craft it, its Warmarks price, and when you won it.
local _, HSQ = ...
local Tooltip = HSQ:NewModule("LootTooltip")
local L, Items, Settings = HSQ.L, HSQ.Items, HSQ.Settings

Settings:Define({
  key = "lootTooltips", category = "loot", default = true,
  label = "Loot details in item tooltips",
  help = "Adds Hearthsquare lines to item tooltips: reserves, the Warmarks price for your raid team, when you won it, and which guildmates can craft it.",
})

Settings:Define({
  key = "titleTooltips", category = "general", default = true,
  label = "Guildmate titles in player tooltips",
  help = "When you hover over a guildmate who holds a Hall of Legends title, adds one line with the title to their tooltip.",
})

Settings:Define({
  key = "unclaimedRecipes", category = "loot", default = true,
  label = "Mark recipes nobody in the guild knows",
  help = "Says so in an item's tooltip when no guildmate is known to have learned its recipe. Only when guildmates have shared that profession.",
})

Settings:Define({
  key = "recipeKnowers", category = "loot", default = true,
  label = "Who knows a recipe, in its tooltip",
  help = "On a recipe you can learn from (a pattern, plans, a formula), says how many guildmates with that profession know it and who still needs it. Only guildmates who shared their recipe list are counted.",
})

Settings:Define({
  key = "recipeSources", category = "loot", default = true,
  label = "Where a recipe comes from, in its tooltip",
  help = "On a recipe you can learn from, adds one line with the vendor, quest or creature it comes from. Needs the Hearthsquare Loot Data add-on.",
})

local GOLD = "|cffd4af37"
Tooltip.CRAFTERS_SHOWN = 3 -- crafters named in "Craftable by"; the rest are counted
Tooltip.NEEDERS_SHOWN = 3 -- members named in "Still needs it"; the rest are counted
Tooltip.RECIPE_KIND = 9 -- the game's item class for recipes (patterns, plans, formulas)

-- The skill a recipe scroll asks for and the profession it names, read from the
-- scroll's own tooltip line (Professions.ScrollNeed). nil when it has no such line.
function Tooltip.SkillNeeded(data)
  local P = HSQ.Professions
  if not (P and P.ScrollNeed) then return nil end
  return P.ScrollNeed(data)
end

-- The lines for a recipe scroll: "Alchemy: 1 of 3 know it" and, when somebody still
-- needs it, "Still needs it: A, B" (who marked it as wanted first, then who can learn
-- it now; at most NEEDERS_SHOWN names, the rest counted). nil when the item is no
-- recipe scroll, its recipe is in no shared list, or nobody shared that profession:
-- nothing is known then, and nothing is said. data: the game's tooltip data (optional).
function Tooltip:RecipeLines(itemId, data)
  local P = HSQ.Professions
  if not (P and P.RecipeOfScroll and P.Standing and P.Needers) or not Settings:Get("recipeKnowers") then return nil end
  local d = Items.Describe(itemId)
  if d.classID ~= Tooltip.RECIPE_KIND or type(d.name) ~= "string" then return nil end
  -- the recipe book is not put together for a tooltip in the middle of a fight
  if P.BookReady and not P:BookReady() then
    local lock = _G.InCombatLockdown
    if type(lock) == "function" and lock() then return nil end
  end
  local skill, prof = Tooltip.SkillNeeded(data)
  local id = P:RecipeOfScroll(d.name, prof)
  local s = id and P:Standing(id)
  if not s then return nil end
  -- the skill this scroll asks for is kept: the Recipe book then says who can learn it now
  if skill and P.NoteNeed then P:NoteNeed(id, skill) end
  local lines = { string.format(L["%s: %d of %d know it"], s.prof, #s.know, s.total) }
  if #s.need > 0 then
    local me, names = HSQ.Members.me, {}
    local needers = P:Needers(id, skill)
    for i = 1, math.min(#needers, Tooltip.NEEDERS_SHOWN) do
      names[i] = needers[i].name == me and L["You"] or needers[i].name
    end
    local text = table.concat(names, ", ")
    if #needers > #names then text = string.format(L["%s and %d more"], text, #needers - #names) end
    lines[2] = string.format(L["Still needs it: %s"], text)
  end
  return lines
end

-- The title line for a guildmate's tooltip: their first Hall of Legends title, and
-- how many more they hold. nil for anyone who is not in the guild, who keeps their
-- statistics private, or who holds none.
function Tooltip:TitleLine(name)
  local M = HSQ.Members
  if type(name) ~= "string" or HSQ.Util.IsSecret(name) or not (M and M:Has(name)) then return nil end
  if name ~= M.me and HSQ.Privacy:Asked(name, "stats") == true then return nil end
  local Legends = HSQ.Legends
  if not (Legends and Legends.TitlesOf) then return nil end
  local ok, held = pcall(Legends.TitlesOf, Legends, name, "all")
  if not ok or type(held) ~= "table" then return nil end
  local first, more
  for _, t in ipairs(held) do
    local title = type(t) == "table" and type(t.def) == "table" and t.def.title
    if type(title) == "string" then
      if first then more = (more or 0) + 1 else first = title end
    end
  end
  if not first then return nil end
  if more then return string.format(L["%s and %d more"], L[first], more) end
  return L[first]
end

-- "Nobody in the guild knows this yet" for a crafted item or a recipe item whose
-- recipe no listed guildmate has learned; only when somebody shared that profession.
function Tooltip:UnclaimedLine(itemId)
  local P = HSQ.Professions
  if not (P and P.UnclaimedItem) or not Settings:Get("unclaimedRecipes") then return nil end
  local prof = P:UnclaimedItem(itemId)
  if not prof then
    local d = Items.Describe(itemId)
    if d.classID == Tooltip.RECIPE_KIND then prof = P:UnclaimedRecipeItem(d.name) end
  end
  if prof then return L["Nobody in the guild knows this yet"] end
  return nil
end

-- Where an item comes from in the open world, from ForeverDB.net's facts, when the
-- Loot Atlas knows no dungeon or raid source: "Sold by Corina Steele, Elwynn Forest"
-- or "Drops from Gruff Swiftbite, Elwynn Forest, 28%". A direct read per hover once
-- the open world is built; the first ask reads the Loot Data add-on, never in combat.
-- nil without the add-on.
Tooltip.WORLD_CREDIT = " (ForeverDB.net)"
function Tooltip:WorldLine(itemId)
  local A = HSQ.Atlas
  if type(itemId) ~= "number" or not (A and A.World) then return nil end
  local w = A.world
  if not w then
    local lock = _G.InCombatLockdown or (_G.C_RestrictedActions and _G.C_RestrictedActions.InCombatLockdown)
    if type(lock) == "function" and lock() then return nil end
    w = A:World()
  end
  if not w.has or w.dungeon[itemId] then return nil end
  -- loot guildmates saw in a dungeon (the index as it stands; never rebuilt here)
  local idx = A.index
  if idx and idx.source[itemId] then return nil end
  local text = A.WorldText(w.item[itemId])
  return text and (text .. Tooltip.WORLD_CREDIT) or nil
end

-- Where a recipe scroll comes from: "Drop: Legashi Blackguard, Azshara (+2 more)"
-- (Guild/RecipeSources.lua). Like WorldLine it reads the Loot Data add-on on the first
-- ask, never in combat. nil for anything that is no recipe scroll.
function Tooltip:SourceLine(itemId)
  local RS = HSQ.RecipeSources
  if type(itemId) ~= "number" or not RS or not Settings:Get("recipeSources") then return nil end
  if type(_G.HearthsquareRecipeSources) ~= "table" then
    local lock = _G.InCombatLockdown or (_G.C_RestrictedActions and _G.C_RestrictedActions.InCombatLockdown)
    if type(lock) == "function" and lock() then return nil end
  end
  local text, seen = RS.ScrollLine(itemId)
  return text and (seen and (text .. Tooltip.WORLD_CREDIT) or text) or nil
end

-- The Hearthsquare lines of an item's tooltip. data: the game's tooltip data (optional).
-- lines.wrap[i] marks a line that may be long (names): it is folded, never widens the tooltip.
function Tooltip:Lines(itemId, data)
  local lines = { wrap = {} }
  if not itemId then return lines end
  local sheet = HSQ.Reserves:Sheet()
  if sheet then
    local count = 0
    for _, list in pairs(sheet.list) do for _, x in ipairs(list) do if x.id == itemId then count = count + 1 end end end
    if count > 0 then lines[#lines + 1] = string.format(L["Reserves on this item: %d"], count) end
    if sheet.hard and sheet.hard[itemId] then lines[#lines + 1] = string.format(L["Hard-reserved for %s"], sheet.hard[itemId]) end
  end
  if HSQ.Finder then
    local wanters = HSQ.Finder:Wanters(itemId)
    if #wanters > 0 then lines[#lines + 1] = string.format(L["Guildmates who want this: %d"], #wanters) end
  end
  -- my own loot lists (the Wishlist and the lists I made in the Loot Atlas)
  if HSQ.Lists and HSQ.DB.char then
    local names = {}
    for _, l in ipairs(HSQ.Lists:Has(itemId)) do names[#names + 1] = l.title end
    if #names > 0 then lines[#lines + 1] = string.format(L["On your list: %s"], table.concat(names, ", ")) end
  end
  -- guildmates who can craft it (from the professions they shared; one lookup, see Professions:CraftersOf)
  local P = HSQ.Professions
  if P and P.CraftersOf then
    local ok, names, online = pcall(P.CraftersOf, P, itemId)
    if ok and (type(names) ~= "table" or #names == 0) then
      -- a recipe scroll: how many know it and who still needs it; else, for a crafted
      -- item (or a scroll nothing is known about), the "nobody knows" line
      local okR, recipe = pcall(Tooltip.RecipeLines, Tooltip, itemId, data)
      if okR and type(recipe) == "table" and #recipe > 0 then
        for i, line in ipairs(recipe) do
          lines[#lines + 1] = line
          if i > 1 then lines.wrap[#lines] = true end
        end
      else
        local okU, line = pcall(Tooltip.UnclaimedLine, Tooltip, itemId)
        if okU and line then lines[#lines + 1] = line end
      end
    end
    if ok and type(names) == "table" and #names > 0 then
      local shown = {}
      for i = 1, math.min(#names, Tooltip.CRAFTERS_SHOWN) do
        shown[i] = i <= (online or 0) and (names[i] .. " (" .. L["online"] .. ")") or names[i]
      end
      local text = table.concat(shown, ", ")
      if #names > #shown then text = string.format(L["%s and %d more"], text, #names - #shown) end
      lines[#lines + 1] = string.format(L["Craftable by: %s"], text)
    end
  end
  if HSQ.DB:GuildKey() then
    local team = HSQ.Teams:Default()
    local d = Items.Describe(itemId)
    if d.ilvl and (d.quality or 0) >= 3 then
      lines[#lines + 1] = string.format(L["Warmarks price: %d"], Items.Price(d, HSQ.Warmarks:Config(team)))
    end
    local me = HSQ.Members.me
    local list = HSQ.Session.Awards()
    for i = #list, 1, -1 do
      local e = list[i]
      if e.d.item == itemId and e.d.to == me then
        lines[#lines + 1] = string.format(L["You won this on %s"], date("%d %b %Y", e.t))
        break
      end
    end
  end
  -- where it comes from, one line: a recipe scroll's own, else the open world's
  local okS, source = pcall(Tooltip.SourceLine, Tooltip, itemId)
  source = okS and source or nil
  if source then lines[#lines + 1] = source; lines.wrap[#lines] = true end
  local okW, world = pcall(Tooltip.WorldLine, Tooltip, itemId)
  if okW and world and not source then lines[#lines + 1] = world end
  return lines
end

function Tooltip:OnEnable()
  local P = _G.TooltipDataProcessor
  local E = _G.Enum and _G.Enum.TooltipDataType
  if not (P and P.AddTooltipPostCall and E) then return end
  -- a guildmate under the mouse: their title, one line
  if E.Unit then
    P.AddTooltipPostCall(E.Unit, function(tooltip)
      if tooltip ~= GameTooltip or not Settings:Get("titleTooltips") then return end
      local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
      if not ok or type(unit) ~= "string" or HSQ.Util.IsSecret(unit) then return end
      local okP, isPlayer = pcall(_G.UnitIsPlayer, unit)
      if not okP or HSQ.Util.IsSecret(isPlayer) or not isPlayer then return end
      local name = HSQ.Util.UnitName(unit)
      if not name then return end
      local okT, line = pcall(Tooltip.TitleLine, Tooltip, name)
      if okT and line then tooltip:AddLine(GOLD .. "Hearthsquare:|r " .. line, 1, 1, 1) end
    end)
  end
  if not E.Item then return end
  P.AddTooltipPostCall(E.Item, function(tooltip, data)
    if not Settings:Get("lootTooltips") or tooltip ~= GameTooltip then return end
    local id = data and data.id
    if type(id) ~= "number" or HSQ.Util.IsSecret(id) then return end
    local ok, lines = pcall(Tooltip.Lines, Tooltip, id, data)
    if ok and type(lines) == "table" and #lines > 0 then
      tooltip:AddLine(" ")
      local wrap = type(lines.wrap) == "table" and lines.wrap or {}
      for i, line in ipairs(lines) do
        tooltip:AddLine(GOLD .. "Hearthsquare:|r " .. line, 1, 1, 1, wrap[i] == true)
      end
    end
  end)
end
