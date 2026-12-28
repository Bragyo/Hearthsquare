-- Artisan's Row data: your professions and recipes (read when you open a
-- profession window), shared with guildmates who run Hearthsquare (if your
-- Privacy Ledger allows), so anyone can see who crafts what and when shared
-- cooldowns are ready.
local _, HSQ = ...
local Professions = HSQ:NewModule("Professions")
local Util, L, Items = HSQ.Util, HSQ.L, HSQ.Items

local ASK_EVERY = 15 * 60
-- The ask at login and after a loading screen: a member on 1.1.1 or older answers every
-- ask with whole lists, so many of these at once would fill that member's send queue.
Professions.ASK_BY_ITSELF = 4 * 3600
-- How lists reach the guild by themselves (docs/RECIPES-PLAN.md):
Professions.TELL_WAIT = 30      -- seconds after my recipes changed before the guild is told (five recipes at a trainer are one message)
Professions.TELL_MAX = 120      -- ... and never later than this after the first change
Professions.ANSWER_WAIT = 8     -- seconds asks for my lists are gathered, so many askers get one answer
Professions.ANSWER_GUILD = 3    -- from this many askers on the answer goes to the guild once, not one whisper each
Professions.FETCH_EVERY = 10 * 60 -- one member is asked for their lists at most this often
Professions.FETCH_PACE = 2      -- seconds between two members asked
Professions.MAX_RECIPES = 1500  -- recipes in one list (a longer one is not a list the game made)
Professions.MAX_WISHES = 60     -- recipes one member may mark as wanted in one profession

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g end
end

-- Recipe numbers may arrive as numbers or as text, depending on how they travelled.
local function at(t, id)
  if type(t) ~= "table" then return nil end
  local v = t[id]
  if v == nil then v = t[tostring(id)] end
  if v == nil and tonumber(id) then v = t[tonumber(id)] end
  return v
end

-- Is this number in the list?
local function inList(list, id)
  if type(list) ~= "table" then return false end
  local n = tonumber(id)
  for _, v in ipairs(list) do
    if v == id or (n and tonumber(v) == n) then return true end
  end
  return false
end

-- The list without one number (a new list: lists are shared between tables).
local function without(list, id)
  local out, n = {}, tonumber(id)
  for _, v in ipairs(type(list) == "table" and list or {}) do
    if not (v == id or (n and tonumber(v) == n)) then out[#out + 1] = v end
  end
  return out
end

-- Do two lists hold the same numbers (in any order)?
local function sameList(a, b)
  if type(a) ~= "table" or type(b) ~= "table" or #a ~= #b then return false end
  local seen = {}
  for _, v in ipairs(a) do seen[tonumber(v) or v] = true end
  for _, v in ipairs(b) do
    if not seen[tonumber(v) or v] then return false end
  end
  return true
end

local function mine()
  HSQ.DB.char.professions = HSQ.DB.char.professions or {}
  return HSQ.DB.char.professions
end

-- A profession needs a real name: text with something in it, of a sane length.
function Professions.ValidName(name)
  return type(name) == "string" and #name <= 40 and name:find("%S") ~= nil
end

---------------------------------------------------------------------------
-- Which profession is which. The game has a number for each (its skill line). A
-- character has at most two main ones; the others (cooking, fishing, first aid, a
-- rogue's poisons) come on top. The character sheet says which are really there.
---------------------------------------------------------------------------
local MAIN = { [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy", [182] = "Herbalism", [186] = "Mining",
  [197] = "Tailoring", [202] = "Engineering", [333] = "Enchanting", [393] = "Skinning" }
local SIDE = { [129] = "First Aid", [185] = "Cooking", [356] = "Fishing" }
Professions.MAIN, Professions.MAX_MAIN = MAIN, 2

-- [name] = number: the game's own words in my language, and the English ones
local lines
local function lineByName(name)
  if not lines then
    local T = C_TradeSkillUI
    local get, made = T and T.GetTradeSkillDisplayName, {}
    for _, set in ipairs({ MAIN, SIDE }) do
      for id, english in pairs(set) do
        made[english] = id
        local own = call(get, id)
        if type(own) == "string" and not Util.IsSecret(own) and own ~= "" then made[own] = id end
      end
    end
    if type(get) ~= "function" then return made[name] end -- (asked again once the game can answer)
    lines = made
  end
  return lines[name]
end

-- The number of a shared or saved profession: by its name, else (a name in another
-- language) by what the game says about its recipes. nil when neither is known.
function Professions.LineOf(name, recipes)
  local line = lineByName(name)
  if line then return line end
  local T = C_TradeSkillUI
  local ask = T and T.GetTradeSkillLineForRecipe
  if type(ask) ~= "function" or type(recipes) ~= "table" then return nil end
  for i = 1, math.min(#recipes, 3) do
    local id, _, parent = call(ask, tonumber(recipes[i]))
    if not Util.IsSecret(id) and not Util.IsSecret(parent) then
      for _, n in ipairs({ parent or 0, id or 0 }) do
        if MAIN[n] or SIDE[n] then return n end
      end
    end
  end
  return nil
end

-- My professions of right now, from the character sheet: { { name, line } }. nil while
-- the game does not say (the first moments after login, or a hidden value).
function Professions.Sheet()
  local slots = { pcall(_G.GetProfessions or error) }
  if not slots[1] then return nil end
  local out = {}
  for i = 2, 8 do -- two main ones, then up to five others
    local slot = slots[i]
    if slot ~= nil then
      if Util.IsSecret(slot) then return nil end
      local name, _, _, _, _, _, line = call(_G.GetProfessionInfo, slot)
      if Util.IsSecret(name) or Util.IsSecret(line) or not Professions.ValidName(name) then return nil end
      out[#out + 1] = { name = name, line = tonumber(line) or lineByName(name) }
    end
  end
  return #out > 0 and out or nil
end

-- Is this profession on a sheet?
local function onSheet(sheet, name, line)
  for _, s in ipairs(sheet) do
    if s.name == name or (line and s.line == line) then return true end
  end
  return false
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
  if type(c.need) ~= "table" then c.need = {} end -- [recipe] = the skill its scroll asks for, where one was seen
  -- 2.0.2 and older only ever added to a profession's list of all recipes, so one reading
  -- while the window changed from Alchemy to Enchanting left both in both lists. Started
  -- again once, from my own windows; the others come back when they are opened.
  if c.knownFix ~= 1 then
    c.knownFix = 1
    c.known = {}
    for prof, p in pairs(mine()) do
      if type(p) == "table" and type(p.unlearned) == "table" then
        local all = {}
        for _, list in ipairs({ p.recipes or {}, p.unlearned }) do
          for _, id in ipairs(list) do all[tonumber(id) or id] = true end
        end
        for id in pairs(type(p.outputs) == "table" and p.outputs or {}) do all[tonumber(id) or id] = true end
        c.known[prof] = all
      end
    end
  end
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

-- Is the open profession window the player's own list? Not one opened from a link
-- in chat, the game's guild view of a member, or a crafting window at an NPC: those
-- show somebody else's recipes (the game's own window makes the same check).
Professions.FOREIGN = { "IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember", "IsNPCCrafting" }
function Professions.OwnWindow()
  local T = C_TradeSkillUI
  if not T then return false end
  for _, name in ipairs(Professions.FOREIGN) do
    local fn = T[name]
    if type(fn) == "function" then
      local ok, foreign = pcall(fn)
      if ok and foreign then return false end
    end
  end
  return true
end

-- Is the window changing from one profession to another right now? Then the name and the
-- recipes may belong to two different ones (the game's own window waits here as well).
function Professions.Changing()
  local T = C_TradeSkillUI
  if not T then return false end
  if type(T.IsDataSourceChanging) == "function" and call(T.IsDataSourceChanging) == true then return true end
  return type(T.IsTradeSkillReady) == "function" and call(T.IsTradeSkillReady) == false
end

-- Read the open profession window (only my own: see OwnWindow).
Professions.SCAN_TRIES = 5 -- a window that is still changing is read again a second later, this often
function Professions:Scan(try)
  local T = C_TradeSkillUI
  if not (T and T.GetAllRecipeIDs) then return end
  if not Professions.OwnWindow() then return end
  if Professions.Changing() then
    try = tonumber(try) or 0
    if try < Professions.SCAN_TRIES and not self.scanAgain then
      self.scanAgain = true
      C_Timer.After(1, function()
        Professions.scanAgain = nil
        pcall(Professions.Scan, Professions, try + 1)
      end)
    end
    return
  end
  local profName, skill, line
  if T.GetBaseProfessionInfo then
    local info = call(T.GetBaseProfessionInfo)
    if type(info) == "table" then profName, skill, line = info.professionName, info.skillLevel, tonumber(info.professionID) end
  end
  if not Professions.ValidName(profName) and T.GetTradeSkillLine then
    local _, name, rank = call(T.GetTradeSkillLine)
    profName, skill = name, rank
  end
  -- the game answers with an empty name while the window is still filling in
  if not Professions.ValidName(profName) then return end
  local ids = call(T.GetAllRecipeIDs) or {}
  -- a main profession that is not on my character sheet is not mine, whatever window this is
  line = (MAIN[line] or SIDE[line]) and line or Professions.LineOf(profName, ids)
  local sheet = MAIN[line] and Professions.Sheet()
  if sheet and not onSheet(sheet, profName, line) then return end
  -- rest: the recipes not learned that make no item (an enchant); the others not
  -- learned are the keys of outputs. Together with learned: the game's full list.
  local learned, all, outputs, cds, rest = {}, {}, {}, {}, {}
  local c = cache()
  local now = Util.Now()
  local before = mine()[profName]
  local oldCds = type(before) == "table" and type(before.cds) == "table" and before.cds or {}
  for _, id in ipairs(ids) do
    local info = T.GetRecipeInfo and call(T.GetRecipeInfo, id)
    local known, makes = false, false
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
      if type(out) == "table" and out.itemID then outputs[id] = out.itemID; makes = true end
    end
    if not known and not makes then rest[#rest + 1] = id end
    if T.GetRecipeCooldown then
      local secs = call(T.GetRecipeCooldown, id)
      local old = oldCds[id]
      if type(secs) == "number" and secs > 0 then
        cds[id] = math.floor(now + secs + 0.5)
      elseif known and type(old) == "number" and old <= now then
        -- a cooldown seen earlier that has ended: kept, so the recipe still shows as ready
        cds[id] = old
      end
    end
  end
  -- a window that is still filling in can answer with no learned recipe at
  -- all: a list read earlier is never replaced by an empty one
  if #learned == 0 and type(before) == "table" and type(before.recipes) == "table" and #before.recipes > 0 then return end
  -- what I marked as wanted stays, without what I have learned since
  local wants = {}
  for _, id in ipairs(type(before) == "table" and type(before.wants) == "table" and before.wants or {}) do
    if not inList(learned, id) then wants[#wants + 1] = id end
  end
  -- the guild hears of it when the recipes themselves changed (not for a skill point or a cooldown)
  local changed = type(before) ~= "table" or not sameList(before.recipes, learned) or not sameList(before.unlearned, rest)
  local p = mine()
  p[profName] = { skill = skill, recipes = learned, outputs = outputs, cds = cds, unlearned = rest, wants = wants, t = now }
  if HSQ.DB.char then HSQ.DB.char.profEmptied = nil end
  self.myDigest = nil
  if c then
    -- the list as it is now, never added to an older one: a wrong reading does not stay
    c.known[profName] = {}
    for _, id in ipairs(all) do c.known[profName][id] = true end
    self:Store(HSQ.Members.me, self:Summary())
  end
  HSQ:Fire("PROFESSIONS_UPDATED")
  if changed then self:TellGuild() end
end

-- Which of my professions a recipe belongs to: the one whose window listed it,
-- else what the game says about the recipe. nil when none of mine is known to hold it.
local function myProfessionOf(id)
  local c = cache()
  for prof, p in pairs(mine()) do
    if type(p) == "table" and type(p.recipes) == "table" then
      if at(p.outputs, id) ~= nil or inList(p.unlearned, id) or inList(p.recipes, id)
        or (c and type(c.known[prof]) == "table" and at(c.known[prof], id)) then
        return prof
      end
    end
  end
  local T = C_TradeSkillUI
  local info = T and T.GetProfessionInfoByRecipeID and call(T.GetProfessionInfoByRecipeID, id)
  if type(info) == "table" then
    for _, field in ipairs({ "parentProfessionName", "professionName" }) do
      local name = info[field]
      local p = type(name) == "string" and not Util.IsSecret(name) and mine()[name]
      if type(p) == "table" and type(p.recipes) == "table" then return name end
    end
  end
  return nil
end

-- A recipe learned just now (the game says so, whichever window is open or none): it
-- joins my saved list at once and the guild is told. True when the list changed. A
-- recipe of a profession whose window was never opened here waits for that window.
function Professions:Learned(recipeId)
  local id = tonumber(recipeId)
  if not id or Util.IsSecret(recipeId) then return false end
  local prof = myProfessionOf(id)
  local p = prof and mine()[prof]
  if not p or inList(p.recipes, id) then return false end
  -- new lists, never a changed one: the saved copy for the pages shares these tables
  local learned = {}
  for i, v in ipairs(p.recipes) do learned[i] = v end
  learned[#learned + 1] = id
  p.recipes = learned
  p.unlearned = without(p.unlearned, id)
  p.wants = without(p.wants, id)
  if at(p.outputs, id) == nil then
    local item = made(id)
    if item then
      p.outputs = type(p.outputs) == "table" and p.outputs or {}
      p.outputs[id] = item
    end
  end
  self.myDigest = nil
  local c = cache()
  if c then
    c.known[prof] = type(c.known[prof]) == "table" and c.known[prof] or {}
    c.known[prof][id] = true
    self:Store(HSQ.Members.me, self:Summary())
  else
    HSQ:Fire("PROFESSIONS_UPDATED")
  end
  self:TellGuild()
  return true
end

-- My saved lists changed by my own hand (a wish, a profession forgotten): my own copy
-- for the pages follows, and the guild is told.
local function mineChanged(self)
  self.myDigest = nil
  if cache() then self:Store(HSQ.Members.me, self:Summary()) else HSQ:Fire("PROFESSIONS_UPDATED") end
  self:TellGuild()
end

-- Did I mark this recipe as wanted?
function Professions:Wished(recipeId)
  local id = tonumber(recipeId)
  if not id then return false end
  for _, p in pairs(mine()) do
    if type(p) == "table" and inList(p.wants, id) then return true end
  end
  return false
end

-- Mark a recipe of one of my professions as wanted, or take the mark off. Only a recipe
-- I have not learned. True when the mark changed; false (and why, when there is a reason
-- to tell) when not. Guildmates see who wants a recipe first under "Still needs it".
function Professions:SetWish(recipeId, on)
  local id = tonumber(recipeId)
  local prof = id and myProfessionOf(id)
  local p = prof and mine()[prof]
  if type(p) ~= "table" then return false end
  on = on and true or false
  if on == inList(p.wants, id) then return false end
  if on then
    if inList(p.recipes, id) then return false end
    local had = type(p.wants) == "table" and p.wants or {}
    if #had >= Professions.MAX_WISHES then
      return false, string.format(L["You can mark %d recipes of one profession as wanted."], Professions.MAX_WISHES)
    end
    local wants = {}
    for i, v in ipairs(had) do wants[i] = v end
    wants[#wants + 1] = id
    p.wants = wants
  else
    p.wants = without(p.wants, id)
  end
  mineChanged(self)
  return true
end

-- Did I drop my last saved profession not long ago? Then the guild still hears "none",
-- so a copy kept by somebody who was offline that day goes too.
Professions.EMPTY_SAID = 30 * 86400
function Professions:JustEmptied()
  local t = HSQ.DB.char and tonumber(HSQ.DB.char.profEmptied)
  return t ~= nil and next(mine()) == nil and Util.Now() - t < Professions.EMPTY_SAID
end

-- Forget one of my saved professions: one I dropped, or a list that was never mine (a
-- version before 1.2 read a linked profession as my own). The guild is told. Opening
-- the profession's window reads it again.
function Professions:ForgetMine(prof)
  local p, c = mine(), cache()
  if p[prof] == nil and not (c and c.known[prof] ~= nil) then return false end
  p[prof] = nil
  if c then c.known[prof] = nil end
  if next(p) == nil and HSQ.DB.char then HSQ.DB.char.profEmptied = Util.Now() end
  mineChanged(self)
  return true
end

-- My saved main professions that are not on my character sheet go: one I dropped, or a
-- guildmate's that 1.1.1 and older read from a link in the chat as my own. The guild hears
-- of it once. Only after two looks at the sheet some seconds apart that say the same, so a
-- sheet the game is still filling in takes nothing away. Returns what does not belong.
Professions.LOOK_AGAIN = 10
function Professions:NotMine()
  local sheet, out = Professions.Sheet(), {}
  if not sheet then return out end
  for prof, p in pairs(mine()) do
    local line = Professions.LineOf(prof, type(p) == "table" and p.recipes or nil)
    if MAIN[line] and not onSheet(sheet, prof, line) then out[#out + 1] = prof end
  end
  table.sort(out)
  return out
end
function Professions:CheckMine()
  if self.looking then return end
  local first = self:NotMine()
  if #first == 0 then return end
  self.looking = true
  C_Timer.After(Professions.LOOK_AGAIN, function()
    Professions.looking = nil
    local still, gone = {}, false
    for _, prof in ipairs(Professions:NotMine()) do still[prof] = true end
    local p, c = mine(), cache()
    for _, prof in ipairs(first) do
      if still[prof] then
        p[prof] = nil
        if c then c.known[prof] = nil end
        gone = true
      end
    end
    if not gone then return end
    if next(p) == nil and HSQ.DB.char then HSQ.DB.char.profEmptied = Util.Now() end
    mineChanged(Professions)
  end)
end

-- The skill a recipe scroll asks for and the profession it names, read from the scroll's
-- own tooltip line ("Requires Alchemy (275)": the game's ITEM_MIN_SKILL, in whichever
-- language the game runs). data: the game's tooltip data. nil when there is no such line.
local skillPattern
function Professions.ScrollNeed(data)
  local fmt = _G.ITEM_MIN_SKILL
  if type(fmt) ~= "string" or type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
  if not skillPattern then
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^])", "%%%1")
    p = p:gsub("%%%d+%$s", "(.-)"):gsub("%%s", "(.-)")
    p = p:gsub("%%%d+%$d", "(%%d+)"):gsub("%%d", "(%%d+)")
    skillPattern = p
  end
  for i = 1, math.min(#data.lines, 20) do
    local line = data.lines[i]
    local text = type(line) == "table" and line.leftText or nil
    if type(text) == "string" and not Util.IsSecret(text) then
      text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      local a, b = text:match(skillPattern)
      if a and b then
        -- the number is the skill, the other part the profession (their order follows the language)
        if tonumber(b) then return tonumber(b), a end
        if tonumber(a) then return tonumber(a), b end
      end
    end
  end
  return nil
end

-- The skill a recipe's scroll asks for, kept from the day such a scroll was seen (in a
-- tooltip, or in my bags): with it the pages can say who can learn a recipe now.
function Professions:NoteNeed(recipeId, skill)
  local id, n, c = tonumber(recipeId), tonumber(skill), cache()
  if not (id and n and c) or n < 1 or n > 2000 then return end
  if c.need[id] ~= n then c.need[id] = n end
end
function Professions:NeedOf(recipeId)
  local id, c = tonumber(recipeId), cache()
  return id and c and tonumber(c.need[id]) or nil
end

-- What we share: { [profession] = { skill, r = {ids}, o = {id = item}, cd = {id = readyAt},
--   u = {ids}, w = {ids}, t } }
-- r = learned, o = what each recipe of the window makes (learned or not), u = the recipes
-- not learned that make no item (r, the keys of o and u are the game's full list), w = the
-- recipes I marked as wanted, t = when the window was last read. A version that does not
-- know u, w or t leaves them out.
function Professions:Summary()
  local out = {}
  for name, p in pairs(mine()) do
    out[name] = { skill = p.skill, r = p.recipes, o = p.outputs, cd = p.cds, u = p.unlearned, w = p.wants, t = p.t }
  end
  return out
end

-- A short fingerprint of shared lists (a Summary, or the saved copy of a member's):
-- the same lists give the same text on every computer, so two sides can tell with one
-- packet whether a copy is current. When a window was read (t) and what recipes make
-- (o, which follows from the recipes) are not part of it.
local function joined(list)
  local ids = {}
  for _, v in ipairs(type(list) == "table" and list or {}) do ids[#ids + 1] = tonumber(v) or 0 end
  table.sort(ids)
  return table.concat(ids, ",")
end
function Professions.Digest(profs)
  if type(profs) ~= "table" then return nil end
  local names = {}
  for name, p in pairs(profs) do
    if Professions.ValidName(name) and type(p) == "table" and type(p.r) == "table" and #p.r <= Professions.MAX_RECIPES then
      names[#names + 1] = name
    end
  end
  if #names == 0 then return nil end
  table.sort(names)
  local out = {}
  for _, name in ipairs(names) do
    local p = profs[name]
    local cds = {}
    for id, ready in pairs(type(p.cd) == "table" and p.cd or {}) do
      if tonumber(id) and tonumber(ready) then cds[#cds + 1] = tonumber(id) .. "=" .. math.floor(tonumber(ready) + 0.5) end
    end
    table.sort(cds)
    out[#out + 1] = table.concat({ name, tostring(tonumber(p.skill) or ""), joined(p.r),
      tostring(type(p.u) == "table" and #p.u or 0), joined(p.w), table.concat(cds, ",") }, "|")
  end
  return HSQ.Hash.Short(table.concat(out, "\n")):sub(1, 16)
end

-- The fingerprint of my own lists, or nil while I share none.
function Professions:MyDigest()
  if not HSQ.Privacy:Allows("professions") or not next(mine()) then return nil end
  if not self.myDigest then self.myDigest = Professions.Digest(self:Summary()) or false end
  return self.myDigest or nil
end

function Professions:Forget(name)
  local c = cache()
  if c and c.people[name] then c.people[name] = nil; HSQ:Fire("PROFESSIONS_UPDATED") end
end
HSQ.Privacy:OnForget("professions", function(name) Professions:Forget(name) end)

-- Only recipe numbers: a list with anything else in it would break the pages that read it.
local function numbers(list)
  local ok = true
  for _, id in ipairs(list) do if type(id) ~= "number" then ok = false break end end
  if ok then return list end
  local out = {}
  for _, id in ipairs(list) do if type(id) == "number" then out[#out + 1] = id end end
  return out
end

-- A guildmate's lists against their character sheet, which travels with their gear: a main
-- profession that is not on it is put aside (person.aside) and shown nowhere. A member on
-- 2.0.2 or older still shares lists that were never theirs, or that they dropped. Nothing is
-- judged without a sheet, or by a sheet in a language I cannot read. A list read after the
-- sheet was made may be a profession they have just learned: it stays, unless that makes
-- more than two main ones. True when something changed.
function Professions:Judge(name)
  local c = cache()
  local person = c and c.people[name]
  if type(person) ~= "table" or type(person.profs) ~= "table" or name == HSQ.Members.me then return false end
  local all, main = {}, 0
  for _, set in ipairs({ type(person.aside) == "table" and person.aside or {}, person.profs }) do
    for prof, p in pairs(set) do if type(p) == "table" and type(p.r) == "table" then all[prof] = p end end
  end
  local gear = HSQ.Gear and HSQ.Gear:Get(name)
  local sheet, readable, mains = {}, true, 0
  for _, s in ipairs(type(gear) == "table" and type(gear.profs) == "table" and gear.profs or {}) do
    local line = lineByName(s.n)
    if not line then readable = false end
    if MAIN[line] then mains = mains + 1 end
    sheet[#sheet + 1] = { name = s.n, line = line }
  end
  local line = {}
  for prof, p in pairs(all) do
    line[prof] = Professions.LineOf(prof, p.r)
    if MAIN[line[prof]] then main = main + 1 end
  end
  local profs, aside = {}, {}
  for prof, p in pairs(all) do
    local wrong = readable and mains > 0 and MAIN[line[prof]] ~= nil and not onSheet(sheet, prof, line[prof])
      and (main > Professions.MAX_MAIN or (tonumber(gear.t) or 0) >= (tonumber(p.t) or tonumber(person.t) or 0))
    if wrong then aside[prof] = p else profs[prof] = p end
  end
  local changed = false
  for prof in pairs(all) do if (profs[prof] ~= nil) ~= (person.profs[prof] ~= nil) then changed = true end end
  person.profs, person.aside = profs, next(aside) ~= nil and aside or nil
  return changed
end

-- Everything a member shared, also what was put aside: their fingerprint is made of it.
local function shared(person)
  if type(person.aside) ~= "table" then return person.profs end
  local all = {}
  for _, set in ipairs({ person.aside, person.profs }) do
    for prof, p in pairs(set) do all[prof] = p end
  end
  return all
end

function Professions:Store(name, data)
  name = fullName(name)
  local c = cache()
  if not c or type(data) ~= "table" then return end
  -- a member who asked to keep their professions private: no copy is kept
  if name ~= HSQ.Members.me and HSQ.Privacy:Asked(name, "professions") then c.people[name] = nil; return end
  local clean, now = {}, Util.Now()
  for prof, p in pairs(data) do
    if Professions.ValidName(prof) and type(p) == "table" and type(p.r) == "table" and #p.r <= Professions.MAX_RECIPES then
      local entry = { skill = tonumber(p.skill), r = numbers(p.r), o = type(p.o) == "table" and p.o or {}, cd = type(p.cd) == "table" and p.cd or {} }
      -- the rest of the game's full list, the wanted recipes, when the window was read
      -- (a version that sends none of them leaves them out)
      if type(p.u) == "table" and #p.u <= Professions.MAX_RECIPES then entry.u = numbers(p.u) end
      if type(p.w) == "table" and #p.w <= Professions.MAX_WISHES then entry.w = numbers(p.w) end
      local read = tonumber(p.t)
      if read and read > 0 then entry.t = math.min(read, now) end
      clean[prof] = entry
    end
  end
  -- t = when this copy arrived, ok = when it was last known to equal the member's own lists
  -- (a member who has no list left has no entry)
  c.people[name] = next(clean) ~= nil and { profs = clean, t = now, ok = now } or nil
  self:Judge(name)
  if self.wanted then self.wanted[name] = nil end -- the lists are here: no need to ask for them
  HSQ:Fire("PROFESSIONS_UPDATED")
end

function Professions:People() local c = cache(); return c and c.people or {} end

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

---------------------------------------------------------------------------
-- The guild's recipe book: every recipe the game listed for a profession (on my
-- own window or on a guildmate's, who passed the list on), and who shared a list
-- for it. Built when first asked for and kept until professions change.
--   key[name]     the profession a list with this name belongs to. Two names for one
--                 profession (clients of two languages) are one: their lists share
--                 at least half their recipes. A recipe or two in common is not enough:
--                 tailors and leatherworkers both make the Synthetic Gordok Ogre Suit.
--                 Two names the game has different numbers for are never one.
--                 My own windows come first, so the name is in my language.
--   all[key]      { [recipe] = true }: the game's full list, learned by somebody or not
--   of[recipe]    its profession (key)
--   sharers[key]  the members whose list for it is here, by name; never a private one,
--                 never somebody who is not in the guild (once the roster is known)
--   entry[key][member]  that member's list
--   shared[key]   somebody who may be listed shared it (member of the guild or not)
--   full[key]     the list is the game's whole list: it came from my own window, or
--                 from a guildmate whose version passes the whole list on (u). A list
--                 put together from older versions' answers has the learned recipes
--                 and the ones that make an item, so nothing is counted against it.
---------------------------------------------------------------------------
local exists = {} -- [recipe] = is it in the game (asked once)
local function inGameOnce(id)
  local v = exists[id]
  if v == nil then
    v = Professions:InGame(id)
    exists[id] = v
  end
  return v
end

-- Walk the recipe numbers of some lists ({ table, keyed }): fn(id) for each, until it returns true.
local function eachId(sets, fn)
  for _, set in ipairs(sets) do
    local t, keyed = set[1], set[2]
    if type(t) == "table" then
      if keyed then
        for id in pairs(t) do
          if fn(tonumber(id) or id) then return end
        end
      else
        for _, id in ipairs(t) do
          if fn(tonumber(id) or id) then return end
        end
      end
    end
  end
end

local function book(ix)
  -- (put together again when somebody joined or left: only members are counted)
  local stamp = HSQ.Members and HSQ.Members.version
  if ix.book and ix.book.stamp == stamp then return ix.book end
  local b = { stamp = stamp, key = {}, line = {}, all = {}, of = {}, sharers = {}, entry = {}, shared = {}, full = {}, standing = {} }
  ix.book = b
  -- the profession these recipes already stand under by another name, or nil
  local function sameAs(sets, line)
    if line then
      for key, other in pairs(b.line) do if other == line then return key end end
    end
    local seen, size, hits = {}, 0, {}
    eachId(sets, function(id)
      if type(id) ~= "number" or seen[id] or not inGameOnce(id) then return end
      seen[id], size = true, size + 1
      local under = b.of[id]
      if under then hits[under] = (hits[under] or 0) + 1 end
    end)
    local best, most
    for key, n in pairs(hits) do
      if not (line and b.line[key]) and n * 2 >= math.min(size, Util.Count(b.all[key])) and (not most or n > most or n == most and key < best) then best, most = key, n end
    end
    return best
  end
  local function take(prof, sets)
    local key = b.key[prof]
    if not key then
      local line = lineByName(prof)
      key = sameAs(sets, line) or prof
      b.key[prof] = key
      b.line[key] = b.line[key] or line
    end
    local all = b.all[key]
    if not all then
      all = {}
      b.all[key] = all
    end
    eachId(sets, function(id)
      if type(id) == "number" and b.of[id] == nil and inGameOnce(id) then
        b.of[id] = key
        all[id] = true
      end
    end)
    return key
  end
  -- my own windows first
  local c = cache()
  local own = {}
  for prof, ids in pairs(c and c.known or {}) do
    if Professions.ValidName(prof) and type(ids) == "table" then own[#own + 1] = prof end
  end
  table.sort(own)
  for _, prof in ipairs(own) do b.full[take(prof, { { c.known[prof], true } })] = true end
  -- then every list a guildmate shared
  local M = HSQ.Members
  local roster = M and M.me and M.Has and M:Has(M.me) -- the roster is read: only members count
  local names = {}
  for name, person in pairs(ix.people) do
    if type(person) == "table" and type(person.profs) == "table" and Professions:Listed(name) then names[#names + 1] = name end
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local profs = {}
    for prof, p in pairs(ix.people[name].profs) do
      if Professions.ValidName(prof) and type(p) == "table" and type(p.r) == "table" then profs[#profs + 1] = prof end
    end
    table.sort(profs)
    for _, prof in ipairs(profs) do
      local p = ix.people[name].profs[prof]
      local key = take(prof, { { p.r, false }, { p.o, true }, { p.u, false } })
      b.shared[key] = true
      if type(p.u) == "table" then b.full[key] = true end
      if not roster or M:Has(name) then
        local list = b.sharers[key]
        if not list then
          list = {}
          b.sharers[key] = list
          b.entry[key] = {}
        end
        if not b.entry[key][name] then
          list[#list + 1] = name
          b.entry[key][name] = p
        end
      end
    end
  end
  return b
end

-- The professions of the recipe book, by name: { { name, sharers = n, recipes = n, full } }
-- (full = the game's whole list is here, see the book).
function Professions:Books()
  local b = book(theIndex())
  local out = {}
  for key, ids in pairs(b.all) do
    out[#out + 1] = { name = key, sharers = #(b.sharers[key] or {}), recipes = Util.Count(ids), full = b.full[key] == true }
  end
  table.sort(out, function(x, y) return x.name < y.name end)
  return out
end

-- How the guild stands with one recipe, among the members whose list for its profession
-- is here: { id, prof, know = { names }, need = { names }, total }. The lists are in name
-- order and shared: read them, don't change them. nil when the recipe is in no list or
-- nobody shared its profession (then nothing is known, and nothing may be said).
function Professions:Standing(recipeId)
  local id = tonumber(recipeId)
  if not id then return nil end
  local ix = theIndex()
  local b = book(ix)
  local memo = b.standing[id]
  if memo ~= nil then return memo or nil end
  local key = b.of[id]
  local sharers = key and b.sharers[key]
  if not sharers or #sharers == 0 then
    b.standing[id] = false
    return nil
  end
  local knows = {}
  local e = ix.byId[id]
  for _, name in ipairs(e and e.crafters or {}) do knows[name] = true end
  local out = { id = id, prof = key, know = {}, need = {}, total = #sharers }
  for _, name in ipairs(sharers) do
    local list = knows[name] and out.know or out.need
    list[#list + 1] = name
  end
  b.standing[id] = out
  return out
end

-- The members who still need a recipe, in the order a scroll should go: first who marked
-- it as wanted, then who can learn it now (their skill reaches `skill`, the scroll's need,
-- when that is known), then the rest; by name within each.
-- { { name, skill, wants, can } } (can = nil when the scroll's need is not known).
function Professions:Needers(recipeId, skill)
  local s = self:Standing(recipeId)
  local out = {}
  if not s then return out end
  local ix = theIndex()
  local entries = book(ix).entry[s.prof] or {}
  local need = tonumber(skill) or self:NeedOf(s.id)
  for _, name in ipairs(s.need) do
    local p = entries[name]
    local person = ix.people[name]
    local has = type(p) == "table" and tonumber(p.skill) or nil
    local can
    if need and has then can = has >= need end
    out[#out + 1] = { name = name, skill = has, wants = type(p) == "table" and inList(p.w, s.id) or false, can = can,
      t = type(person) == "table" and (person.ok or person.t) or nil }
  end
  table.sort(out, function(x, y)
    if x.wants ~= y.wants then return x.wants end
    if (x.can == true) ~= (y.can == true) then return x.can == true end
    return x.name < y.name
  end)
  return out
end

-- The members who know a recipe (of those whose list for its profession is here), by
-- name: { { name, skill, t } } (t = when their list was last known to be current).
function Professions:Knowers(recipeId)
  local s = self:Standing(recipeId)
  local out = {}
  if not s then return out end
  local ix = theIndex()
  local entries = book(ix).entry[s.prof] or {}
  for _, name in ipairs(s.know) do
    local p, person = entries[name], ix.people[name]
    out[#out + 1] = { name = name, skill = type(p) == "table" and tonumber(p.skill) or nil,
      t = type(person) == "table" and (person.ok or person.t) or nil }
  end
  return out
end

-- Every recipe of one profession of the recipe book, by name:
-- { { id, name, lower, item, know, total, wanted } } (know of total members who shared the
-- profession know it; wanted = how many of the others marked it). Kept until professions
-- change. The list is shared: read it, don't change it.
function Professions:BookRecipes(prof)
  local ix = theIndex()
  local b = book(ix)
  local key = b.key[prof] or prof
  b.rows = b.rows or {}
  if b.rows[key] then return b.rows[key] end
  local out = {}
  b.rows[key] = out
  local wished = {}
  for _, p in pairs(b.entry[key] or {}) do
    for _, raw in ipairs(type(p.w) == "table" and p.w or {}) do
      local id = tonumber(raw)
      if id and not inList(p.r, id) then wished[id] = (wished[id] or 0) + 1 end
    end
  end
  for id in pairs(b.all[key] or {}) do
    local s = self:Standing(id)
    local e = ix.byId[id]
    local name = self:RecipeName(id)
    out[#out + 1] = { id = id, name = name, lower = name:lower(), item = e and e.item or nil,
      know = s and #s.know or 0, total = s and s.total or 0, wanted = wished[id] or 0 }
  end
  table.sort(out, function(x, y)
    if x.lower ~= y.lower then return x.lower < y.lower end
    return x.id < y.id
  end)
  return out
end

-- The members who keep their professions private (the pages say how many are not counted).
function Professions:PrivateCount()
  local n, M = 0, HSQ.Members
  for name in pairs(M and M.byName or {}) do
    if name ~= M.me and HSQ.Privacy:Asked(name, "professions") then n = n + 1 end
  end
  return n
end

-- Every recipe the game listed for one of my professions, by name:
-- { { id, name, lower, item, known, wants } }. nil for a profession whose window was
-- never opened here.
function Professions:MyRecipes(prof)
  local p = mine()[prof]
  if type(p) ~= "table" or type(p.recipes) ~= "table" then return nil end
  local c = cache()
  local known, out, seen = {}, {}, {}
  for _, raw in ipairs(p.recipes) do
    local id = tonumber(raw)
    if id then known[id] = true end
  end
  eachId({ { p.recipes, false }, { p.outputs, true }, { p.unlearned, false }, { c and c.known[prof], true } }, function(id)
    if type(id) == "number" and not seen[id] then
      seen[id] = true
      if inGameOnce(id) then
        local name = self:RecipeName(id)
        out[#out + 1] = { id = id, name = name, lower = name:lower(), item = at(p.outputs, id),
          known = known[id] == true, wants = not known[id] and inList(p.wants, id) or false }
      end
    end
  end)
  table.sort(out, function(x, y)
    if x.lower ~= y.lower then return x.lower < y.lower end
    return x.id < y.id
  end)
  return out
end

-- "Transmute: Arcanite" and "Transmute Arcanite" are one recipe: lower case, no punctuation.
local function plain(text)
  text = text:lower():gsub("%p", " "):gsub("%s+", " ")
  return (text:gsub("^ ", ""):gsub(" $", ""))
end

-- The recipe a scroll teaches ("Recipe: Elixir of the Mongoose"), found by its name in
-- the recipe book: text before a colon is the kind of scroll and is left off. Returns the
-- recipe's number and its profession, or nil. prof (optional): the profession the scroll
-- names, for two recipes of one name.
function Professions:RecipeOfScroll(itemName, prof)
  if type(itemName) ~= "string" or Util.IsSecret(itemName) then return nil end
  local b = book(theIndex())
  if not b.scroll then
    b.scroll = {}
    for key, ids in pairs(b.all) do
      for id in pairs(ids) do
        local name = self:RecipeName(id)
        if name ~= "Recipe " .. id then
          local k = plain(name)
          local hit = b.scroll[k]
          if not hit then
            b.scroll[k] = { id = id, prof = key }
          elseif hit.id ~= id then
            hit.more = hit.more or {}
            hit.more[#hit.more + 1] = { id = id, prof = key }
          end
        end
      end
    end
  end
  local bare = itemName:match("^[^:]+:%s*(.+)$") or itemName
  local hit = b.scroll[plain(bare)]
  if not hit then return nil end
  local named = prof and (b.key[prof] or prof)
  if named and hit.prof ~= named then
    for _, other in ipairs(hit.more or {}) do
      if other.prof == named then return other.id, other.prof end
    end
    -- the scroll names another profession of this book: better nothing than a wrong line
    if b.key[prof] then return nil end
  end
  return hit.id, hit.prof
end

-- Is the recipe book built already? (An item tooltip in a fight does not build it.)
function Professions:BookReady()
  local b = index and index.book
  return b ~= nil and b.scroll ~= nil and b.stamp == (HSQ.Members and HSQ.Members.version)
end

-- How much of a profession the guild knows: how many of the recipes the game
-- listed for it (on my own window or a guildmate's) at least one member has
-- learned, and how many the game listed. 0, 0 while the game's whole list of it is
-- not here.
function Professions:Coverage(prof)
  local ix = theIndex()
  local b = book(ix)
  local key = b.key[prof] or prof
  local all = b.all[key]
  if type(all) ~= "table" or not b.full[key] then return 0, 0 end
  local memo = ix.cover[key]
  if not memo then
    local known, total = 0, 0
    for id in pairs(all) do
      total = total + 1
      if ix.byId[id] then known = known + 1 end
    end
    memo = { known, total }
    ix.cover[key] = memo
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
  -- the skill of right now, from the character sheet: the saved one is as old as the last
  -- time the profession's window was open (gathering has hardly any reason to open it)
  local sheet, now = HSQ.Gear and HSQ.Gear:MyProfessions() or {}, {}
  for _, p in ipairs(sheet) do if type(p.n) == "string" then now[p.n] = tonumber(p.r) end end
  for name, p in pairs(mine()) do
    local cds, skill = {}, now[name] or p.skill
    for id, ready in pairs(p.cds or {}) do cds[#cds + 1] = { id = id, name = self:RecipeName(tonumber(id) or id), ready = ready } end
    table.sort(cds, function(a, b) return a.ready < b.ready end)
    seen[name] = true
    out[#out + 1] = { name = name, skill = skill, max = self:MaxSkill(me, name, skill), recipes = #(p.recipes or {}), cds = cds, t = p.t }
  end
  -- professions the character sheet knows but whose window was never opened
  for _, p in ipairs(sheet) do
    if type(p.n) == "string" and not seen[p.n] then
      seen[p.n] = true
      out[#out + 1] = { name = p.n, skill = p.r, max = self:MaxSkill(me, p.n, p.r), cds = {} }
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

---------------------------------------------------------------------------
-- How lists travel (docs/RECIPES-PLAN.md, "Fixed")
--   PQ { v, h }  to the guild: "who has lists?", with the fingerprint of my own. Sent a
--                while after login and after a loading screen (at most every 15 minutes),
--                when Artisan's Row opens, and by its Refresh button.
--   PD { h }     the answer of a member whose version knows fingerprints: one packet.
--                The asker fetches that member's lists only when its copy differs.
--   PQ {}        by whisper to one member: "send me your lists" (also what 1.1.0 and
--                older send to the whole guild).
--   PA lists     the lists: by whisper to the asker, or once to the guild when several
--                asked at the same time, and to the guild whenever my recipes changed.
-- A version before this one answers every PQ with its whole lists and never sends by
-- itself; it takes in a PA sent to the guild like any other.
---------------------------------------------------------------------------
local function sendMine(channel, target)
  if not HSQ.Privacy:Allows("professions") then return false end
  -- no list: nothing to say, unless my last one went not long ago (then "none" is the news)
  if not next(mine()) and not Professions:JustEmptied() then return false end
  if channel == "GUILD" then return HSQ.Comm:Send("PA", Professions:Summary(), "GUILD", nil, "BULK", "PA:guild") end
  return HSQ.Comm:Send("PA", Professions:Summary(), "WHISPER", target, "BULK")
end

-- My recipes changed: the guild gets my lists, once, a short while after the last
-- change in a row.
function Professions:TellGuild()
  local now = GetTime()
  self.tellAt = now + Professions.TELL_WAIT
  if self.telling then return end
  self.telling = now
  local function go()
    local t = GetTime()
    local wait = (Professions.tellAt or 0) - t
    if wait > 0.05 and t - Professions.telling < Professions.TELL_MAX then C_Timer.After(wait, go); return end
    Professions.telling = nil
    sendMine("GUILD")
  end
  C_Timer.After(Professions.TELL_WAIT, go)
end

-- Somebody asked for my lists. Asks of a few seconds are answered together: one
-- message to the guild when several asked, a whisper each otherwise (and always a
-- whisper inside a dungeon or raid, where a message to the guild would wait).
local askers
function Professions:Answer(sender)
  if type(sender) ~= "string" then return end
  if askers then askers[sender] = true; return end
  askers = { [sender] = true }
  C_Timer.After(Professions.ANSWER_WAIT + Util.Jitter(0, 3), function()
    local names = {}
    for name in pairs(askers) do names[#names + 1] = name end
    askers = nil
    local inside = IsInInstance()
    if #names >= Professions.ANSWER_GUILD and not inside then sendMine("GUILD"); return end
    for _, name in ipairs(names) do sendMine("WHISPER", name) end
  end)
end

-- A member's fingerprint of their own lists arrived. When my copy of them gives the
-- same one it is current (and says so with the time); when not, their lists are
-- fetched. True when the copy was current.
local digests = setmetatable({}, { __mode = "k" }) -- [saved copy of a member] = its fingerprint
function Professions:Heard(name, h)
  name = fullName(name)
  if type(name) ~= "string" or type(h) ~= "string" or #h > 64 or name == HSQ.Members.me then return false end
  if HSQ.Privacy:Asked(name, "professions") then return false end
  local c = cache()
  if not c then return false end
  local person = c.people[name]
  -- "" = they share no list any more: my copy goes, nothing is fetched
  if h == "" then
    if person ~= nil then c.people[name] = nil; HSQ:Fire("PROFESSIONS_UPDATED") end
    return true
  end
  if type(person) == "table" and type(person.profs) == "table" then
    local mineOfThem = digests[person]
    if mineOfThem == nil then
      mineOfThem = Professions.Digest(shared(person)) or false
      digests[person] = mineOfThem
    end
    if mineOfThem == h then person.ok = Util.Now(); return true end
  end
  self:Fetch(name)
  return false
end

-- Ask one member for their lists: one member after the other, each at most every
-- ten minutes, only while guild data may come in (Core/DataFlow.lua).
function Professions:Fetch(name, force)
  self.wanted, self.wantList, self.fetched = self.wanted or {}, self.wantList or {}, self.fetched or {}
  if not force and GetTime() - (self.fetched[name] or -math.huge) < Professions.FETCH_EVERY then return end
  if self.wanted[name] then return end
  self.wanted[name] = true
  self.wantList[#self.wantList + 1] = name
  self:FetchPump()
end

function Professions:FetchPump()
  if self.fetching then return end
  self.fetching = true
  local function step()
    local DF = HSQ.DataFlow
    if DF and not DF:Allowed("heavy") then
      Professions.fetching = false
      DF:Defer("PF", function() Professions:FetchPump() end)
      return
    end
    local name = table.remove(Professions.wantList, 1)
    if not name then Professions.fetching = false; return end
    if Professions.wanted[name] then
      Professions.wanted[name] = nil
      Professions.fetched[name] = GetTime()
      -- never a whisper to somebody who is offline (the game would say so in chat)
      local m = HSQ.Members:Get(name)
      if m and m.online and not HSQ.Privacy:Asked(name, "professions") then
        HSQ.Comm:Send("PQ", {}, "WHISPER", name, "BULK")
      end
    end
    C_Timer.After(Professions.FETCH_PACE, step)
  end
  C_Timer.After(Util.Jitter(1, 4), step)
end

-- Ask the guild who has lists (at most every 15 minutes). Members on this version
-- answer with a fingerprint, older ones with their whole lists.
function Professions:AskGuild(force)
  -- Guild data on Light or Manual: an automatic ask waits until data may come (Core/DataFlow.lua)
  local DF = HSQ.DataFlow
  if not force and DF and not DF:Allowed("heavy") then DF:Defer("PQ", function() Professions:AskGuild(false) end); return end
  local last = self.lastAsk or -math.huge -- (GetTime counts from when the computer started)
  if not force and GetTime() - last < ASK_EVERY then return end
  self.lastAsk = GetTime()
  if force then self.fetched = {} end -- the Refresh button: every copy that differs is fetched now
  if HSQ.DB.char then HSQ.DB.char.profAsked = Util.Now() end
  HSQ.Comm:Send("PQ", { v = 2, h = self:MyDigest() or (self:JustEmptied() and HSQ.Privacy:Allows("professions") and "" or nil) },
    "GUILD", nil, "BULK")
end

-- The automatic ask: a while after login and after a loading screen, when the last
-- one is four hours old (kept in saved data, so a reload does not ask again). Changes
-- made meanwhile arrive by themselves; opening Artisan's Row asks after 15 minutes.
function Professions:AskSoon()
  if self.askSoon then return end
  self.askSoon = true
  C_Timer.After(Util.Jitter(25, 45), function()
    Professions.askSoon = nil
    local last = HSQ.DB.char and tonumber(HSQ.DB.char.profAsked) or 0
    local since = Util.Now() - last
    if since >= 0 and since < Professions.ASK_BY_ITSELF then return end
    Professions:AskGuild(false)
  end)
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
  local ix = theIndex()
  local b = book(ix)
  local key = b.key[prof] or prof
  local all = b.all[key]
  local out = {}
  if type(all) ~= "table" or not b.full[key] then return out end
  for id in pairs(all) do
    -- learned by nobody who may be listed (a recipe is one number in every profession's list)
    if not ix.byId[id] then out[#out + 1] = { id = id, name = self:RecipeName(id) } end
  end
  table.sort(out, function(x, y) if x.name ~= y.name then return x.name < y.name end return x.id < y.id end)
  return out
end

-- Does the guild's data for this profession exist? True when at least one member
-- who may be listed (never a private one) shared it, so "nobody knows" means
-- something. Without that, a recipe nobody is known to have is just unknown.
function Professions:HasData(prof)
  local ix = theIndex()
  if ix.have[prof] ~= nil then return true end
  local b = book(ix)
  return b.shared[b.key[prof] or prof] == true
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
  -- by name, from the game's full lists (my own windows and the ones guildmates passed
  -- on): a recipe counts as known when anybody who may be listed has learned it, under
  -- whichever name their client gives the profession
  local b = book(ix)
  for key, ids in pairs(b.all) do
    if b.shared[key] then
      for id in pairs(ids) do
        if not ix.byId[id] then
          local name = Professions:RecipeName(id):lower()
          lost.byName[name] = lost.byName[name] or key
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
  -- my saved list against my character sheet, a while after login and whenever a skill changes
  HSQ:OnWoW("SKILL_LINES_CHANGED", Util.Throttle(function() pcall(Professions.CheckMine, Professions) end, 5))
  C_Timer.After(20, function()
    pcall(Professions.CheckMine, Professions)
    local changed = false
    for name in pairs(Professions:People()) do
      local ok, did = pcall(Professions.Judge, Professions, name)
      changed = ok and did or changed
    end
    if changed then HSQ:Fire("PROFESSIONS_UPDATED") end
  end)
  -- a guildmate's sheet arrived with their gear
  HSQ:On("GEAR_UPDATED", function(name)
    if type(name) == "string" and Professions:Judge(name) then HSQ:Fire("PROFESSIONS_UPDATED") end
  end)
  HSQ:OnWoW("TRADE_SKILL_SHOW", function() C_Timer.After(1, function() pcall(Professions.Scan, Professions) end) end)
  HSQ:OnWoW("TRADE_SKILL_LIST_UPDATE", Util.Throttle(function() pcall(Professions.Scan, Professions) end, 5))
  -- a recipe learned with the window closed (a scroll from the bags) counts at once
  HSQ:OnWoW("NEW_RECIPE_LEARNED", function(id) pcall(Professions.Learned, Professions, id) end)
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", function() Professions:AskSoon() end)
  -- sharing switched back on: every other Hearthsquare threw its copy away when it went
  -- off, so the guild gets the lists again
  Professions.wasAllowed = HSQ.Privacy:Allows("professions") and true or false
  HSQ:On("PRIVACY_CHANGED", function()
    Professions.myDigest = nil
    local allowed = HSQ.Privacy:Allows("professions") and true or false
    if allowed and not Professions.wasAllowed and next(mine()) then Professions:TellGuild() end
    -- a list still waiting to go out (in a dungeon it waits for the end) stays here
    if not allowed then HSQ.Comm:Cancel("PA:guild") end
    Professions.wasAllowed = allowed
  end)
  HSQ.Comm:Register("PQ", function(d, sender)
    -- an asker whose version compares fingerprints says so (v) and names its own (h)
    local modern = type(d) == "table" and d.v ~= nil
    if modern then Professions:Heard(sender, d.h) end
    if not HSQ.Privacy:Allows("professions") then return end
    if not next(mine()) and not Professions:JustEmptied() then return end
    if modern then
      C_Timer.After(Util.Jitter(1, 6), function()
        local h = Professions:MyDigest() or (Professions:JustEmptied() and "" or nil)
        if h and HSQ.Privacy:Allows("professions") then HSQ.Comm:Send("PD", { h = h }, "WHISPER", sender, "BULK") end
      end)
      return
    end
    Professions:Answer(sender)
  end)
  HSQ.Comm:Register("PD", function(d, sender)
    if type(d) == "table" then Professions:Heard(sender, d.h) end
  end)
  HSQ.Comm:Register("PA", function(d, sender) Professions:Store(sender, d) end)
  Professions:AskSoon()
  HSQ:Ticker(60, function() Professions:CheckMyCooldowns() end)
end
