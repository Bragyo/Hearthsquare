-- The watchers for Milestones (docs/MILESTONES-PLAN.md): they notice WHEN a
-- moment happened and hand it to the core (Guild/Milestones.lua), which does
-- every privacy check, sends it once and shows it.
--
-- My own game: my level, my loot line, a Wishlist item in my bags, a
-- profession at the top, a rare recipe, exalted with a faction.
-- The guild: levels and promotions from the roster, guild first kills from the
-- ledger, Hall of Legends titles, a friend at the top level.
--
-- The rule for every watcher: a moment is told only when the state before and
-- the state after were both seen. What a character already has when this runs
-- for the first time is never news, and nothing fires from the first look
-- after login.
local _, HSQ = ...
local Watch = HSQ:NewModule("MilestoneWatch")
local Util, L = HSQ.Util, HSQ.L

Watch.LOOT_WAIT = 0.4      -- seconds after a loot line before deciding (Finder may run after us)
Watch.WISH_KEEP = 5        -- seconds a WISH_LOOTED id is remembered
Watch.BAG_EVERY = 5        -- the bag check runs at most this often
Watch.SKILL_EVERY = 2      -- the profession read runs at most this often
Watch.SKILL_FIRST = 5      -- seconds after login of the first profession read
Watch.RECIPE_WAIT = 2      -- recipes learned within this time are one batch
Watch.KILL_EVERY = 10      -- the boss records are looked at at most this often
Watch.KILL_FRESH = 900     -- a first kill older than this is not news
Watch.TITLE_QUIET = 120    -- seconds after login in which title changes are only noted (what changed while away)
Watch.FRIENDS_EVERY = 10   -- the friends list is looked at at most this often
Watch.EXALTED = 8          -- the reaction of exalted on the classic scale
Watch.FIRST_PEERS = 2      -- other guildmates in a profession before "the first in the guild" means something

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function awake() return not (HSQ.asleep and HSQ.asleep.MilestoneWatch) end

local function core() return HSQ.Milestones end

local function num(v)
  if v == nil or Util.IsSecret(v) or type(v) ~= "number" then return nil end
  return v
end

local function str(v)
  if v == nil or Util.IsSecret(v) or type(v) ~= "string" or not v:find("%S") then return nil end
  return v
end

-- A game call that can fail or answer with hidden values: its results, or nothing.
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f = pcall(fn, ...)
  if ok then return a, b, c, d, e, f end
end

local function inCombat()
  local fn = _G.InCombatLockdown
  if type(fn) ~= "function" then return false end
  local ok, v = pcall(fn)
  return ok and not Util.IsSecret(v) and v and true or false
end

local function me() return HSQ.Members and HSQ.Members.me end

local function announce(kind, d)
  local M = core()
  if M and M.Announce then return M:Announce(kind, d) end
end

local function tellLocal(kind, d)
  local M = core()
  if M and M.Local then return M:Local(kind, d) end
end

local function wishesShared()
  local P = HSQ.Privacy
  return P and P.Allows and P:Allows("wishlists") and true or false
end

local function isWished(id)
  local F = HSQ.Finder
  if not (F and F.IsWished) then return false end
  local ok, yes = pcall(F.IsWished, F, id)
  return ok and yes and true or false
end

-- An item's quality: the game's facts, else the colour of its link.
local function qualityOf(id, link)
  local Items = HSQ.Items
  if Items and Items.Known then
    local ok, _, q = pcall(Items.Known, id)
    if ok and num(q) then return q end
  end
  if type(link) == "string" and Items and Items.QUALITY_BY_COLOUR then
    local colour = link:match("^|c(%x+)|H")
    local q = colour and Items.QUALITY_BY_COLOUR[colour:lower()]
    if q then return q end
  end
  return nil
end

---------------------------------------------------------------------------
-- 1. My level
---------------------------------------------------------------------------
function Watch:OnLevelUp(level)
  level = num(level)
  local M = core()
  if not (level and M and M.LevelMark) then return end
  if M.LevelMark(level) then announce("level", { v = level }) end
end

---------------------------------------------------------------------------
-- 2. Guildmates' levels and promotions, from the roster
---------------------------------------------------------------------------
function Watch:OnRoster(first, diff)
  if first or type(diff) ~= "table" then return end
  local Mem, M = HSQ.Members, core()
  local byName = Mem and Mem.byName
  if type(byName) ~= "table" or not M then return end
  local self_ = me()
  for name, old in pairs(type(diff.level) == "table" and diff.level or {}) do
    local row = byName[name]
    local new = row and num(row.level)
    old = num(old)
    if name ~= self_ and old and new and new > old then
      for v = new, old + 1, -1 do
        if M.LevelMark(v) then
          tellLocal("level", { name = name, v = v })
          break
        end
      end
    end
  end
  for name, old in pairs(type(diff.rank) == "table" and diff.rank or {}) do
    local row = byName[name]
    local new = row and num(row.rank)
    old = num(old)
    local rankName = row and str(row.rankName)
    if old and new and new < old and rankName then
      tellLocal("rank", { name = name, n = rankName })
    end
  end
end

---------------------------------------------------------------------------
-- 3. My loot line
---------------------------------------------------------------------------
-- A Lua pattern from one of the game's texts ("You receive loot: %s.").
local function patternOf(text)
  if type(text) ~= "string" or Util.IsSecret(text) or not text:find("%%") then return nil end
  local p = text:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("%%%%%d%%%$s", "(.+)"):gsub("%%%%%d%%%$d", "(%%d+)")
  p = p:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
  return "^" .. p .. "$"
end

local lootPatterns
local function myLootPatterns()
  if lootPatterns then return lootPatterns end
  local out = {}
  for _, key in ipairs({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF" }) do
    local p = patternOf(_G[key])
    if p then out[#out + 1] = p end
  end
  lootPatterns = out
  return out
end
Watch.PatternOf = patternOf

-- Is this line "You receive loot" for me (not bought, crafted or a quest reward)?
function Watch.IsMyLoot(text)
  if type(text) ~= "string" or Util.IsSecret(text) then return false end
  local patterns = myLootPatterns()
  if #patterns == 0 then
    -- the game's texts are missing: the English line
    return text:find("^You receive loot") ~= nil
  end
  for _, p in ipairs(patterns) do
    if text:find(p) then return true end
  end
  return false
end

local wishLooted = {} -- [item id] = GetTime() of WISH_LOOTED

function Watch:OnWishLooted(id)
  id = num(id)
  if id then wishLooted[id] = GetTime() end
end

local function decideLoot(items)
  if not awake() then return end
  local now = GetTime()
  for id, at in pairs(wishLooted) do
    if now - at > Watch.WISH_KEEP then wishLooted[id] = nil end
  end
  for _, it in ipairs(items) do
    local wished = it.wished or wishLooted[it.id] ~= nil
    if wished and wishesShared() then
      announce("wish", { id = it.id })
    else
      local q = qualityOf(it.id, it.link)
      if q and q >= 4 then announce("loot", { id = it.id }) end
    end
  end
end

function Watch:OnLoot(text)
  if not Watch.IsMyLoot(text) then return end
  local Items = HSQ.Items
  if not (Items and Items.LinksIn and Items.IdFromLink) then return end
  local items = {}
  for _, link in ipairs(Items.LinksIn(text)) do
    local id = Items.IdFromLink(link)
    if id then items[#items + 1] = { id = id, link = link, wished = isWished(id) } end
  end
  if #items == 0 then return end
  C_Timer.After(self.LOOT_WAIT, function() decideLoot(items) end)
end

---------------------------------------------------------------------------
-- 4. A Wishlist item the loot line missed: my bags
---------------------------------------------------------------------------
local bagCounts = {} -- [item id] = count last seen (this session)

local function itemCount(id)
  local C = _G.C_Item
  local fn = C and C.GetItemCount or _G.GetItemCount
  -- (the bank counts too: an item carried from the bank to the bags is not new)
  return num(call(fn, id, true))
end

function Watch:CheckBags()
  if not awake() or inCombat() then return end
  local F = HSQ.Finder
  if not (F and F.Wishlist) then return end
  local ok, list = pcall(F.Wishlist, F)
  if not ok or type(list) ~= "table" then return end
  for _, w in ipairs(list) do
    local id = type(w) == "table" and num(w.id) or nil
    local n = id and itemCount(id)
    if n then
      local before = bagCounts[id]
      bagCounts[id] = n
      if before == 0 and n > 0 and wishesShared() then announce("wish", { id = id }) end
    end
  end
end

---------------------------------------------------------------------------
-- 5. A profession at the top
---------------------------------------------------------------------------
-- Every profession: { { n = name, r = rank, m = max } }
function Watch.ReadProfessions()
  local out = {}
  local fn = _G.GetProfessions
  if type(fn) ~= "function" then return out end
  local got = { pcall(fn) }
  if not got[1] then return out end
  for i = 2, math.min(table.maxn(got), 9) do
    local p = got[i]
    if p ~= nil and not Util.IsSecret(p) then
      local name, _, rank, maxRank = call(_G.GetProfessionInfo, p)
      name, rank, maxRank = str(name), num(rank), num(maxRank)
      if name and #name <= 40 and rank then out[#out + 1] = { n = name, r = rank, m = maxRank or 0 } end
    end
  end
  return out
end

function Watch:CheckSkills()
  if not awake() then return end
  local M = core()
  if not (M and M.Memory) then return end
  local top = M.PROF_TOP or 300
  local memory = M:Memory("skill")
  for _, p in ipairs(Watch.ReadProfessions()) do
    local before = memory[p.n]
    local wasRank, wasMax
    if type(before) == "table" then wasRank, wasMax = tonumber(before.r), tonumber(before.m) or 0
    elseif type(before) == "number" then wasRank, wasMax = before, 0 end
    local atTop = p.r >= top and p.r >= p.m
    local wasTop = wasRank and wasRank >= top and wasRank >= (wasMax or 0)
    memory[p.n] = { r = p.r, m = p.m }
    if wasRank and not wasTop and atTop then
      announce("prof", { n = p.n, v = p.r })
    end
  end
end

---------------------------------------------------------------------------
-- 6. A rare recipe
---------------------------------------------------------------------------
local recipeBatch -- ids learned in this short window, or nil

-- The item a recipe makes.
local function madeItem(id)
  local T = _G.C_TradeSkillUI
  if T and T.GetRecipeOutputItemData then
    local out = call(T.GetRecipeOutputItemData, id)
    local item = type(out) == "table" and num(out.itemID) or nil
    if item and item > 0 then return item end
  end
  local P = HSQ.Professions
  if P and P.MadeItem then
    local ok, item = pcall(P.MadeItem, P, id)
    if ok and num(item) then return item end
  end
  return nil
end

-- Which profession a recipe belongs to.
local function professionOf(id)
  local P = HSQ.Professions
  if P and P.Recipe then
    local ok, e = pcall(P.Recipe, P, id)
    if ok and type(e) == "table" and str(e.prof) then return e.prof end
  end
  local T = _G.C_TradeSkillUI
  if T and T.GetProfessionInfoByRecipeID then
    local info = call(T.GetProfessionInfoByRecipeID, id)
    if type(info) == "table" then
      local name = str(info.parentProfessionName) or str(info.professionName)
      if name then return name end
    end
  end
  if T and T.GetBaseProfessionInfo then
    local info = call(T.GetBaseProfessionInfo)
    if type(info) == "table" and str(info.professionName) then return info.professionName end
  end
  return nil
end

-- Nobody but me knows it, and at least FIRST_PEERS others share the profession.
function Watch.FirstInGuild(id)
  local P = HSQ.Professions
  if not (P and P.CraftersOfRecipe and P.ByProfession) then return false end
  local mine = me()
  local ok, crafters = pcall(P.CraftersOfRecipe, P, id)
  if not ok or type(crafters) ~= "table" then return false end
  for _, c in ipairs(crafters) do
    local who = type(c) == "table" and c.name or c
    if who ~= mine then return false end
  end
  local prof = professionOf(id)
  if not prof then return false end
  local ok2, list = pcall(P.ByProfession, P)
  if not ok2 or type(list) ~= "table" then return false end
  for _, entry in ipairs(list) do
    if entry.name == prof then
      local others = 0
      for _, c in ipairs(entry.crafters or {}) do
        if c.name ~= mine then others = others + 1 end
      end
      return others >= Watch.FIRST_PEERS
    end
  end
  return false
end

local function decideRecipes(ids, again)
  if not awake() then return end
  local Items = HSQ.Items
  local best, waiting
  for _, id in ipairs(ids) do
    local item = madeItem(id)
    local q
    if item then
      q = qualityOf(item)
      if not q and not again then
        waiting = true
        if Items and Items.RequestLoad then pcall(Items.RequestLoad, item) end
      end
    end
    local first = Watch.FirstInGuild(id)
    if (q and q >= 3) or first then
      local c = { id = id, q = q or 0, first = first }
      if not best or c.q > best.q or (c.q == best.q and c.first and not best.first) then best = c end
    end
  end
  if waiting then
    C_Timer.After(1, function() decideRecipes(ids, true) end)
    return
  end
  if best then announce("recipe", { id = best.id, first = best.first or nil }) end
end

function Watch:OnRecipe(id)
  id = num(id)
  if not id then return end
  if recipeBatch then
    if #recipeBatch < 100 then recipeBatch[#recipeBatch + 1] = id end
    return
  end
  recipeBatch = { id }
  C_Timer.After(self.RECIPE_WAIT, function()
    local ids = recipeBatch
    recipeBatch = nil
    decideRecipes(ids or {})
  end)
end

---------------------------------------------------------------------------
-- 7. Exalted
---------------------------------------------------------------------------
local function exalted()
  local m = num(_G.MAX_REPUTATION_REACTION)
  if m and m >= 1 and m <= 20 then return m end
  return Watch.EXALTED
end

local function factionData(id)
  local R = _G.C_Reputation
  local data = R and R.GetFactionDataByID and call(R.GetFactionDataByID, id)
  if type(data) ~= "table" then return nil end
  return num(data.reaction), str(data.name)
end

-- The first look: every faction the game lists, so a later change is seen.
function Watch:NoteFactions()
  local M, R = core(), _G.C_Reputation
  if not (M and M.Memory and R and R.GetNumFactions and R.GetFactionDataByIndex) then return end
  local memory = M:Memory("rep")
  local n = num(call(R.GetNumFactions)) or 0
  for i = 1, math.min(n, 300) do
    local data = call(R.GetFactionDataByIndex, i)
    local id = type(data) == "table" and num(data.factionID) or nil
    local reaction = type(data) == "table" and num(data.reaction) or nil
    if id and id > 0 and reaction then memory[id] = reaction end
  end
end

function Watch:OnStanding(factionID)
  local id = num(factionID)
  local M = core()
  if not (id and M and M.Memory) then return end
  local reaction, name = factionData(id)
  if not reaction then return end
  local memory = M:Memory("rep")
  local before = tonumber(memory[id])
  memory[id] = reaction
  local top = exalted()
  if before and before < top and reaction >= top and name then
    announce("rep", { id = id, n = name })
  end
end

---------------------------------------------------------------------------
-- 8. Guild first kills
---------------------------------------------------------------------------
local killsNoted -- [team id .. "\1" .. encounter] = true; nil before the first look

local function eachKill(fn)
  local T, R = HSQ.Teams, HSQ.Raids
  if not (T and T.All and R and R.Progress) then return end
  local ok, teams = pcall(T.All, T)
  if not ok or type(teams) ~= "table" then return end
  for _, team in ipairs(teams) do
    if type(team) == "table" and team.id ~= nil then
      local ok2, progress = pcall(R.Progress, R, team.id)
      if ok2 and type(progress) == "table" then
        for enc, p in pairs(progress) do
          if type(p) == "table" then fn(team, enc, p) end
        end
      end
    end
  end
end

function Watch:CheckKills()
  if not awake() then return end
  if not killsNoted then
    killsNoted = {}
    eachKill(function(team, enc) killsNoted[tostring(team.id) .. "\1" .. tostring(enc)] = true end)
    return
  end
  local now = Util.Now()
  eachKill(function(team, enc, p)
    local key = tostring(team.id) .. "\1" .. tostring(enc)
    if killsNoted[key] then return end
    killsNoted[key] = true
    local first = tonumber(p.first)
    if first and now - first <= self.KILL_FRESH and now - first >= -60 then
      tellLocal("kill", { team = str(team.name) or tostring(team.id), n = str(p.name), id = enc, t = math.min(first, now) })
    end
  end)
end

---------------------------------------------------------------------------
-- 9. Hall of Legends titles
---------------------------------------------------------------------------
local titlesSince -- the time of the newest change handled
local enabledAt   -- GetTime() of OnEnable

function Watch:CheckTitles()
  local G = HSQ.Legends
  if not (G and G.RecentChanges) then return end
  local ok, list = pcall(G.RecentChanges, G, 5)
  if not ok or type(list) ~= "table" then return end
  local since = titlesSince or Util.Now()
  local newest = since
  -- right after login the Hall of Legends writes down what changed while I was
  -- away, all at once and stamped "now": that is in its own news, not a notice
  local quiet = enabledAt and GetTime() - enabledAt < self.TITLE_QUIET
  for i = #list, 1, -1 do -- oldest first
    local c = list[i]
    local t = type(c) == "table" and tonumber(c.time) or nil
    if t and t > since and type(c.def) == "table" and type(c.def.title) == "string" and str(c.to) then
      if not quiet then
        tellLocal("title", { name = c.to, n = L[c.def.title], from = c.from, tie = c.tie and true or nil, t = t })
      end
      if t > newest then newest = t end
    end
  end
  titlesSince = newest
end

---------------------------------------------------------------------------
-- 10. A friend reaches the top level
---------------------------------------------------------------------------
local friendLevels -- [name] = level (this session); nil before the first look

function Watch:CheckFriends()
  if not awake() then return end
  local F, M, Mem = HSQ.Friends, core(), HSQ.Members
  if not (F and F.GameFriends and M and M.MaxLevel) then return end
  local ok, list = pcall(F.GameFriends, F)
  if not ok or type(list) ~= "table" then return end
  local firstLook = friendLevels == nil
  friendLevels = friendLevels or {}
  local top = M.MaxLevel()
  for _, f in ipairs(list) do
    local name = type(f) == "table" and str(f.name) or nil
    local level = name and num(f.level)
    if name and level then
      local before = friendLevels[name]
      friendLevels[name] = level
      if not firstLook and before and before < top and level == top and not (Mem and Mem.Has and Mem:Has(name)) then
        tellLocal("level", { name = name, v = level, friend = true })
      end
    end
  end
end

---------------------------------------------------------------------------
-- For tests: forget what this session saw.
function Watch:ResetSession()
  wishLooted, bagCounts, recipeBatch = {}, {}, nil
  killsNoted, titlesSince, friendLevels, lootPatterns = nil, nil, nil, nil
end

function Watch:OnEnable()
  titlesSince, enabledAt = Util.Now(), GetTime()
  HSQ:OnWoW("PLAYER_LEVEL_UP", function(level) Watch:OnLevelUp(level) end)
  HSQ:OnWoW("CHAT_MSG_LOOT", function(text) Watch:OnLoot(text) end)
  local bags = Util.Throttle(function() Watch:CheckBags() end, self.BAG_EVERY)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", bags)
  HSQ:OnWoW("BAG_UPDATE_DELAYED", bags)
  local skills = Util.Throttle(function() Watch:CheckSkills() end, self.SKILL_EVERY)
  HSQ:OnWoW("SKILL_LINES_CHANGED", skills)
  HSQ:OnWoW("CHAT_MSG_SKILL", skills)
  HSQ:OnWoW("NEW_RECIPE_LEARNED", function(id) Watch:OnRecipe(id) end)
  HSQ:OnWoW("FACTION_STANDING_CHANGED", function(id) Watch:OnStanding(id) end)
  -- (HSQ:On notices are not dropped while this module sleeps: each checks awake())
  HSQ:On("ROSTER_UPDATED", function(first, diff) if awake() then Watch:OnRoster(first, diff) end end)
  HSQ:On("WISH_LOOTED", function(id) Watch:OnWishLooted(id) end)
  local kills = Util.Throttle(function() Watch:CheckKills() end, self.KILL_EVERY)
  HSQ:On("LEDGER_CHANGED", function() if awake() then kills() end end)
  HSQ:On("LEGENDS_NEWS", function() if awake() then Watch:CheckTitles() end end)
  local friends = Util.Throttle(function() Watch:CheckFriends() end, self.FRIENDS_EVERY)
  HSQ:On("FRIENDS_CHANGED", function() if awake() then friends() end end)
  -- the first looks: they only note what is there
  Watch:CheckKills()
  C_Timer.After(self.SKILL_FIRST, function()
    if not awake() then return end
    Watch:CheckSkills()
    Watch:NoteFactions()
    Watch:CheckBags()
    Watch:CheckFriends()
    if not killsNoted then Watch:CheckKills() end
  end)
end
