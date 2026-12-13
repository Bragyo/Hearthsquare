-- The journey (docs/JOURNEY-PLAN.md): what a character did on the way to the
-- top level. When the top level is reached a window with the whole journey
-- opens by itself (UI/JourneyWindow.lua); before that, and for a character that
-- was already there, the same window opens by hand as "Your journey so far".
--
-- WHERE THE NUMBERS COME FROM
--   The game counts for the whole life of a character: its time played and its
--   own Statistics list (deaths, kills, quests, gold). So those are whole even
--   when Hearthsquare was installed late.
--   Hearthsquare counts from the day it was installed: the day, place and time
--   played of every level, the time in a group with each person, the bosses
--   (World/Legends.lua), games, Crowns, items won.
--
-- SAVED per character, HSQ.DB.char.journey:
--   first  = { t, level, played, start }  the first time this character was seen:
--            its level then, its time played, and the time played at the start
--            of that level
--   levels = { [level] = { t, p, z } }    each level reached since: when, the time
--            played then, the zone
--   with   = { [name] = seconds }         time in a group with each person
--   done   = { level, t, z, stats, own, comp }  the top level was reached: the
--            numbers as they were then (they never change again)
--   pending = true                        the window still has to open by itself
--
-- PRIVATE: nothing leaves this computer by itself. "Share with the guild" asks
-- first, needs "Share my statistics and titles", posts one line in guild chat
-- and sends a card of numbers (message JY). Companions are never sent.
local _, HSQ = ...
local Journey = HSQ:NewModule("Journey")
local Util, L = HSQ.Util, HSQ.L

Journey.WITH_EVERY = 60       -- seconds between two counts of the time in a group
Journey.WITH_MAX = 300        -- companions kept per character
Journey.TOP = 5               -- companions shown
Journey.PLAYED_WAIT = 8       -- seconds the chat stays quiet for the answer to "time played"
Journey.OPEN_WAIT = 4         -- seconds between the level-up and the window
Journey.LIVE_KEEP = 120       -- seconds a read of the statistics is used again
Journey.KEEP = 90 * 86400     -- a guildmate's shared journey is kept this long
Journey.KEEP_MAX = 30         -- shared journeys kept at most
Journey.SHARE_GAP = 600       -- seconds between two shares of mine
Journey.CARD_GAP = 300        -- one shared journey per guildmate in this many seconds
Journey.PLACE_MAX = 48        -- a zone's or dungeon's name is at most this long
Journey.MAX_VALUE = 1e13      -- no number on a card is above this
Journey.MAX_LEVEL = 200

-- The game statistics the window shows (keys of Legends.STATS).
Journey.KEYS = { "deaths", "drown", "fall", "fire", "fatigue", "hogger", "dungeondeaths", "pvpdeaths",
  "kills", "killingblows", "hk", "duelswon", "duelslost", "quests", "flights", "dungeons", "hearth",
  "fish", "goldowned", "goldlooted", "food", "drinks" }
local IS_KEY = {}
for _, key in ipairs(Journey.KEYS) do IS_KEY[key] = true end

-- What kills, in the order of the bars when two are equal.
Journey.CAUSES = {
  { key = "dungeondeaths", label = "In dungeons", place = true },
  { key = "fall", label = "Falling" },
  { key = "pvpdeaths", label = "Other players" },
  { key = "drown", label = "Drowning" },
  { key = "fire", label = "Fire and lava" },
  { key = "hogger", label = "Hogger" },
  { key = "fatigue", label = "Fatigue" },
}

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function awake() return not (HSQ.asleep and HSQ.asleep.Journey) end

-- A number the game did not hide (or nil).
local function num(v)
  if v == nil or Util.IsSecret(v) or type(v) ~= "number" or v ~= v then return nil end
  return v
end

-- A readable, non-empty text of a sensible length (or nil).
local function str(v, max)
  if v == nil or Util.IsSecret(v) or type(v) ~= "string" or v == "" or #v > (max or 64) then return nil end
  return v
end

-- A game call that can fail or not exist on this client.
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if ok then return a, b, c end
end

local function me()
  return (HSQ.Members and HSQ.Members.me) or Util.UnitName("player")
end

local function level()
  local v = num((call(_G.UnitLevel, "player")))
  if v and v >= 1 and v <= Journey.MAX_LEVEL then return math.floor(v) end
  return nil
end

local function top()
  local M = HSQ.Milestones
  if M and M.MaxLevel then
    local ok, n = pcall(M.MaxLevel)
    if ok and type(n) == "number" then return n end
  end
  return 60
end

local function zone()
  return str((call(_G.GetRealZoneText)), Journey.PLACE_MAX)
end

-- In a fight? The notices know the fight's own events as well (the game says
-- "not locked" for a moment while a fight starts), so they are asked first.
local function inCombat()
  local v = call(HSQ.Notify and HSQ.Notify.InCombat)
  if not Util.IsSecret(v) and v then return true end
  v = call(_G.InCombatLockdown)
  return not Util.IsSecret(v) and v and true or false
end

-- true inside a dungeon or raid, false outside, nil when the game will not say.
local function inside()
  local fn = _G.IsInInstance
  if type(fn) ~= "function" then return false end
  local ok, inInstance, kind = pcall(fn)
  if not ok or Util.IsSecret(inInstance) or Util.IsSecret(kind) then return nil end
  return (inInstance and (kind == "party" or kind == "raid")) and true or false
end

local function store()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) ~= "table" then return nil end
  local st = char.journey
  if type(st) ~= "table" then
    st = { v = 1 }
    char.journey = st
  end
  if type(st.levels) ~= "table" then st.levels = {} end
  if type(st.with) ~= "table" then st.with = {} end
  return st
end
Journey._store = store

local function changed() HSQ:Fire("JOURNEY_CHANGED") end

---------------------------------------------------------------------------
-- Words for a length of time and for a day
---------------------------------------------------------------------------
-- The units of a length of time have texts of their own, apart from the same
-- English words elsewhere in the addon: here they stand inside sentences and
-- side by side ("9 days 4 hours of play"), and a language that words a count
-- on its own as a label ("Days: 9") needs another form for that. The English
-- text carries " (time)" to tell the two apart; it is cut off before showing.
local function plain(text) return (text:gsub(" %(time%)$", "")) end
local function spanDays(n) return plain(Util.Plural(n, L["1 day (time)"], L["%d days (time)"])) end
local function spanHours(n) return plain(Util.Plural(n, L["1 hour (time)"], L["%d hours (time)"])) end
local function spanMinutes(n) return plain(Util.Plural(n, L["1 minute (time)"], L["%d minutes (time)"])) end

-- "9 days 4 hours", "7 hours 12 minutes", "11 minutes". short: no minutes
-- beside hours ("7 hours").
function Journey.Span(seconds, short)
  seconds = math.max(0, math.floor(tonumber(seconds) or 0))
  local d, h, m = math.floor(seconds / 86400), math.floor(seconds % 86400 / 3600), math.floor(seconds % 3600 / 60)
  if d > 0 then
    local out = spanDays(d)
    if h > 0 then out = out .. " " .. spanHours(h) end
    return out
  end
  if h > 0 then
    local out = spanHours(h)
    if m > 0 and not short then out = out .. " " .. spanMinutes(m) end
    return out
  end
  return spanMinutes(math.max(1, m))
end

-- "11 December" or "11 December 2026".
function Journey.Day(t, year)
  if type(t) ~= "number" then return "" end
  local text = date(year and "%d %B %Y" or "%d %B", t)
  return (tostring(text):gsub("^0", ""))
end

local function fmt(n)
  local G = HSQ.Legends
  if G and G.Num then return G.Num(n) end
  return string.format("%.0f", tonumber(n) or 0)
end
Journey.Num = fmt

local function gold(copper)
  local G = HSQ.Legends
  if G and G.Gold then return G.Gold(copper) end
  return fmt(math.floor((tonumber(copper) or 0) / 10000)) .. "g"
end

-- A count in words, with the thousands apart: many has %s in it.
local function count(n, one, many)
  if n == 1 then return one end
  return string.format(many, fmt(n))
end

-- A time together, told in hours however many: "31 hours", "40 minutes".
local function hours(seconds)
  seconds = math.max(0, tonumber(seconds) or 0)
  local h = math.floor(seconds / 3600)
  if h >= 1 then return spanHours(h) end
  return spanMinutes(math.max(1, math.floor(seconds / 60)))
end

-- The levels with a stop on the road: every tenth, and the top one.
function Journey.Marks(topLevel)
  local out = {}
  for n = 10, topLevel, 10 do out[#out + 1] = n end
  if out[#out] ~= topLevel then out[#out + 1] = topLevel end
  return out
end

---------------------------------------------------------------------------
-- Time played. The game tells it when asked (and prints it in the chat): the
-- chat frames stop listening for that one answer, so nothing is printed.
---------------------------------------------------------------------------
local clock    -- { total = seconds played, at = GetTime() when the game said so }
local quiet    -- the chat frames that stopped listening while my question is out
local lastDing -- the level of the newest level-up seen (the game's own number may lag a moment)

local function restoreChat()
  local frames = quiet
  quiet = nil
  for _, cf in ipairs(frames or {}) do pcall(cf.RegisterEvent, cf, "TIME_PLAYED_MSG") end
end

-- Seconds played right now, or nil while the game has not said.
function Journey:Played()
  if not clock then return nil end
  return clock.total + math.max(0, GetTime() - clock.at)
end

function Journey:AskPlayed()
  local fn = _G.RequestTimePlayed
  if type(fn) ~= "function" or not awake() then return false end
  if not quiet then
    local frames = {}
    for i = 1, math.min(tonumber(_G.NUM_CHAT_WINDOWS) or 10, 20) do
      local cf = _G["ChatFrame" .. i]
      if type(cf) == "table" and cf.IsEventRegistered and cf.UnregisterEvent and cf.RegisterEvent then
        local ok, on = pcall(cf.IsEventRegistered, cf, "TIME_PLAYED_MSG")
        if ok and on then
          pcall(cf.UnregisterEvent, cf, "TIME_PLAYED_MSG")
          frames[#frames + 1] = cf
        end
      end
    end
    quiet = frames
    -- no answer: the chat listens again anyway
    C_Timer.After(self.PLAYED_WAIT, function() if quiet == frames then restoreChat() end end)
  end
  return (pcall(fn))
end

-- The game's answer: total = seconds played, thisLevel = seconds on this level.
function Journey:OnPlayed(total, thisLevel)
  -- (the chat frames listen again from the next frame on, so this answer is not printed)
  if quiet then C_Timer.After(0, restoreChat) end
  total, thisLevel = num(total), num(thisLevel)
  if not total or total < 0 then return end
  clock = { total = total, at = GetTime() }
  local st, lv = store(), level()
  if not st or not lv then return end
  if lastDing and lastDing > lv then lv = lastDing end
  local start = (thisLevel and thisLevel >= 0) and math.max(0, math.floor(total - thisLevel)) or nil
  if type(st.first) ~= "table" then
    st.first = { t = Util.Now(), level = lv, played = math.floor(total), start = start }
  elseif st.first.level == lv and start and not st.first.start then
    st.first.start = start
  end
  -- a level-up seen: the game's own number for its start replaces my estimate
  local rec = st.levels[lv]
  if type(rec) == "table" and start then rec.p = start end
  self:CatchUp()
  changed()
end

---------------------------------------------------------------------------
-- The road: one entry for every level reached
---------------------------------------------------------------------------
function Journey:OnLevelUp(newLevel)
  newLevel = num(newLevel)
  local st = store()
  if not (st and newLevel) or newLevel < 2 or newLevel > self.MAX_LEVEL then return end
  newLevel = math.floor(newLevel)
  lastDing = newLevel
  local now = Util.Now()
  if type(st.first) ~= "table" then st.first = { t = now, level = newLevel - 1 } end
  if type(st.levels[newLevel]) ~= "table" then
    local played = self:Played()
    st.levels[newLevel] = { t = now, p = played and math.floor(played) or nil, z = zone() }
  end
  -- (the top level first: the answer about the time played must find the journey finished,
  -- not take it for a level-up nobody saw)
  if newLevel >= top() and type(st.done) ~= "table" then self:Reach(newLevel) end
  self:AskPlayed()
  changed()
end

-- Seconds played when level n was reached, or nil when nobody saw it.
local function reachedAt(st, n)
  if n == 1 then return 0 end
  local rec = st.levels[n]
  local p = type(rec) == "table" and tonumber(rec.p) or nil
  if p then return p end
  local first = st.first
  if type(first) == "table" and first.level == n then return tonumber(first.start) end
  return nil
end

-- Seconds played when a level was reached (nil when nobody saw it).
function Journey:ReachedAt(n)
  local st = store()
  if not st or type(n) ~= "number" then return nil end
  return reachedAt(st, n)
end

---------------------------------------------------------------------------
-- The game's statistics, by the keys of the Hall of Legends
---------------------------------------------------------------------------
local function english()
  local loc = _G.GetLocale and _G.GetLocale() or "enUS"
  return type(loc) == "string" and loc:sub(1, 2) == "en"
end

-- Which statistic each key is, from the fixed numbers and the game's own
-- English names: the way the Hall of Legends works it out, for a character
-- without a guild (the Hall keeps its map with the guild's data).
local matched, matchedFor
local function byName(G)
  local catalog = G.catalog
  if type(catalog) ~= "table" or type(catalog.list) ~= "table" then return {} end
  if matched and matchedFor == catalog then return matched end
  local eng = english()
  local exact, ordered, whole = {}, {}, true
  for _, id in ipairs(eng and catalog.list or {}) do
    local name = G:StatName(id)
    if name then
      local low = name:lower()
      if not exact[low] then exact[low] = id end
      ordered[#ordered + 1] = { id = id, name = low }
    else
      whole = false
    end
  end
  local found, taken = {}, {}
  local keys = Util.SortedKeys(G.STATS)
  for _, key in ipairs(keys) do
    local def = G.STATS[key]
    if def.id and type(catalog.byId) == "table" and catalog.byId[def.id] then
      found[key], taken[def.id] = def.id, true
    else
      for _, name in ipairs(def.names or {}) do
        local id = exact[name:lower()]
        if id then found[key], taken[id] = id, true; break end
      end
    end
  end
  for _, key in ipairs(keys) do
    if not found[key] then
      for _, pattern in ipairs(G.STATS[key].patterns or {}) do
        for _, o in ipairs(ordered) do
          if not taken[o.id] and o.name:find(pattern) then found[key], taken[o.id] = o.id, true; break end
        end
        if found[key] then break end
      end
    end
  end
  -- (a name the game could not give just now is asked for again next time)
  if whole then matched, matchedFor = found, catalog end
  return found
end

-- { [key] = statistic number } for the keys the window shows.
function Journey:StatIds()
  local G = HSQ.Legends
  local ids = {}
  if not (G and G.STATS) then return ids end
  local names
  for _, key in ipairs(self.KEYS) do
    local ok, id = pcall(G.StatId, G, key)
    if not (ok and type(id) == "number") then
      names = names or byName(G)
      id = names[key]
    end
    if type(id) == "number" then ids[key] = id end
  end
  return ids
end

-- Read my statistics now: { [key] = value }, a zero for a statistic the game
-- lists and has not counted yet. Nil when the game gives nothing right now, or
-- when nobody can tell yet which statistic is which.
function Journey:ReadStats()
  local G = HSQ.Legends
  if not (G and G.ReadMine) then return nil end
  local ok, all = pcall(G.ReadMine, G)
  if not ok or type(all) ~= "table" or next(all) == nil then return nil end
  local out, known = {}, 0
  for key, id in pairs(self:StatIds()) do
    local v = all[id]
    out[key] = (type(v) == "number" and v > 0 and v <= self.MAX_VALUE) and v or 0
    known = known + 1
  end
  if known == 0 then return nil end
  if (out.hk or 0) == 0 then
    local hk = num((call(_G.GetPVPLifetimeStats)))
    if hk and hk > 0 then out.hk = math.floor(hk) end
  end
  return out
end

-- My numbers: frozen once the top level is reached, read from the game before.
-- Second value: true when they are the frozen ones.
function Journey:Stats(fresh)
  local st = store()
  local done = st and st.done
  if type(done) == "table" and type(done.stats) == "table" then return done.stats, true end
  local live = self.live
  if live and not fresh and GetTime() - live.at < self.LIVE_KEEP then return live.stats, false end
  -- (in a fight the game hides numbers: the last read stays)
  if live and inCombat() then return live.stats, false end
  local stats = self:ReadStats() or (live and live.stats) or {}
  self.live = { at = GetTime(), stats = stats }
  return stats, false
end

---------------------------------------------------------------------------
-- What Hearthsquare counted itself
---------------------------------------------------------------------------
-- The book of People I've Met (kept for every character of this computer), or nil.
local function book()
  if not HSQ.People then return nil end
  local acc = HSQ.DB and HSQ.DB.Account and HSQ.DB:Account()
  return type(acc) == "table" and type(acc.people) == "table" and acc.people or nil
end

local function metBy(rec, mine)
  for _, n in ipairs(type(rec.mine) == "table" and rec.mine or {}) do
    if n == mine then return true end
  end
  return false
end

-- { met, runs, bosses, fav, favb, games, won, crowns, items, kudos }: each only
-- when its part of the addon can tell.
function Journey:OwnNumbers()
  local out, mine = {}, me()
  local b = book()
  if b and mine then
    local met, runs, seen = 0, 0, {}
    for _, rec in pairs(b) do
      if type(rec) == "table" and metBy(rec, mine) then
        met = met + 1
        for _, r in ipairs(type(rec.runs) == "table" and rec.runs or {}) do
          if type(r) == "table" and r.as == mine then
            -- one run with four others is still one run
            local key = tostring(r.place) .. "\1" .. tostring(r.t)
            if not seen[key] then seen[key] = true; runs = runs + 1 end
          end
        end
      end
    end
    out.met, out.runs = met, runs
  end
  local G = HSQ.Legends
  if G and G.MyRuns then
    local ok, places = pcall(G.MyRuns, G)
    if ok and type(places) == "table" then
      local total, best, bestN = 0, nil, 0
      for place, r in pairs(places) do
        local n = type(r) == "table" and tonumber(r.b) or 0
        total = total + n
        if type(place) == "string" and (n > bestN or (n == bestN and best ~= nil and place < best)) then best, bestN = place, n end
      end
      out.bosses = total
      if best and bestN > 0 then out.fav, out.favb = best, bestN end
    end
  end
  local games, won, any = 0, 0, false
  if HSQ.Games and HSQ.Games.Record then
    local ok, r = pcall(HSQ.Games.Record, HSQ.Games)
    if ok and type(r) == "table" then
      games, won, any = games + (tonumber(r.n) or 0), won + (tonumber(r.w) or 0), true
    end
  end
  if HSQ.PartyRoll and HSQ.PartyRoll.Record then
    local ok, r = pcall(HSQ.PartyRoll.Record, HSQ.PartyRoll)
    if ok and type(r) == "table" then
      games, won, any = games + (tonumber(r.played) or 0), won + (tonumber(r.won) or 0), true
    end
  end
  if any then out.games, out.won = games, won end
  local inGuild = HSQ.DB and HSQ.DB.GuildKey and HSQ.DB:GuildKey()
  if inGuild and mine then
    if HSQ.Crowns and HSQ.Crowns.Earnings then
      local ok, e = pcall(HSQ.Crowns.Earnings, HSQ.Crowns, mine)
      if ok and type(e) == "table" and tonumber(e.total) then out.crowns = math.floor(e.total) end
    end
    if HSQ.Session and HSQ.Session.Awards then
      local ok, list = pcall(HSQ.Session.Awards)
      if ok and type(list) == "table" then
        local n = 0
        for _, e in ipairs(list) do
          if type(e) == "table" and type(e.d) == "table" and e.d.to == mine then n = n + 1 end
        end
        out.items = n
      end
    end
  end
  if HSQ.Pages and HSQ.Pages.Mine then
    local ok, page = pcall(HSQ.Pages.Mine, HSQ.Pages)
    if ok and type(page) == "table" and tonumber(page.kudos) then out.kudos = math.floor(page.kudos) end
  end
  return out
end

---------------------------------------------------------------------------
-- Companions: the people this character spent the most time with in a group.
-- Minutes are counted from the day Hearthsquare was installed; for the time
-- before, the book of People I've Met says how often we were grouped.
---------------------------------------------------------------------------
-- Once a minute: a minute more for everybody in my group.
function Journey:CountTogether()
  local st = store()
  if not st or type(st.done) == "table" then return end -- (the journey is over: its companions stay)
  local People = HSQ.People
  if not (People and People.With) or (HSQ.asleep and HSQ.asleep.People) then return end
  if HSQ.Settings and HSQ.Settings:Get("rememberPeople") == false then return end
  local ok, names = pcall(People.With, People)
  if not ok or type(names) ~= "table" or #names == 0 then return end
  for _, name in ipairs(names) do
    if type(name) == "string" and #name <= Util.NAME_MAX then
      st.with[name] = (tonumber(st.with[name]) or 0) + self.WITH_EVERY
    end
  end
  -- room for the newest: the ones with the least time go
  local n = Util.Count(st.with)
  if n > self.WITH_MAX then
    local list = {}
    for name, secs in pairs(st.with) do list[#list + 1] = { name = name, secs = tonumber(secs) or 0 } end
    table.sort(list, function(a, c) if a.secs ~= c.secs then return a.secs < c.secs end return a.name < c.name end)
    for i = 1, n - self.WITH_MAX do st.with[list[i].name] = nil end
  end
end

-- Somebody was forgotten in People I've Met: they leave the journey too.
function Journey:Sweep()
  local st, b = store(), book()
  if not st or not b then return end
  local gone = false
  for name in pairs(st.with) do
    if type(b[name]) ~= "table" then st.with[name] = nil; gone = true end
  end
  local comp = type(st.done) == "table" and st.done.comp or nil
  if type(comp) == "table" then
    for i = #comp, 1, -1 do
      if type(comp[i]) ~= "table" or type(b[comp[i].name]) ~= "table" then table.remove(comp, i); gone = true end
    end
  end
  if gone then changed() end
end

-- The companions, most time together first:
--   { name, class, secs, runs, raids, groups, games }
function Journey:Companions(limit)
  local st, b, mine = store(), book(), me()
  if not (st and b and mine) then return {} end
  local Games = HSQ.Games
  local list = {}
  for name, rec in pairs(b) do
    if type(name) == "string" and type(rec) == "table" then
      local secs = tonumber(st.with[name]) or 0
      if secs > 0 or metBy(rec, mine) then
        local runs, raids = 0, 0
        for _, r in ipairs(type(rec.runs) == "table" and rec.runs or {}) do
          if type(r) == "table" and r.as == mine then
            if r.raid then raids = raids + 1 else runs = runs + 1 end
          end
        end
        -- (how often we were grouped is counted for all my characters together:
        -- it is this character's number only when nobody else of mine met them)
        local only = type(rec.mine) == "table" and #rec.mine == 1 and rec.mine[1] == mine
        local groups = only and (tonumber(rec.groups) or 0) or 0
        if secs >= 60 or runs + raids > 0 or groups > 0 then
          local games = 0
          if Games and Games.Against then
            local ok, r = pcall(Games.Against, Games, name)
            if ok and type(r) == "table" then games = tonumber(r.n) or 0 end
          end
          list[#list + 1] = { name = name, class = str(rec.class, 20), secs = secs, runs = runs, raids = raids, groups = groups, games = games }
        end
      end
    end
  end
  table.sort(list, function(a, c)
    if a.secs ~= c.secs then return a.secs > c.secs end
    if a.runs + a.raids ~= c.runs + c.raids then return a.runs + a.raids > c.runs + c.raids end
    if a.groups ~= c.groups then return a.groups > c.groups end
    return a.name < c.name
  end)
  for i = #list, (limit or self.TOP) + 1, -1 do list[i] = nil end
  return list
end

---------------------------------------------------------------------------
-- The top level
---------------------------------------------------------------------------
-- Keep the numbers as they are now, for good. False while the game hides them
-- (a fight): it is tried again when the fight ends and before the window opens.
function Journey:Freeze()
  local st = store()
  local done = st and st.done
  if type(done) ~= "table" then return false end
  if type(done.stats) == "table" then return true end
  if inCombat() then return false end
  local stats = self:ReadStats()
  if not stats then return false end
  done.stats = stats
  done.own = self:OwnNumbers()
  done.comp = self:Companions(self.TOP)
  self.live = nil
  changed()
  return true
end

-- late: the level-up itself was not seen (Hearthsquare was switched off that day).
function Journey:Reach(lv, late)
  local st = store()
  if not st or type(st.done) == "table" then return false end
  st.done = { level = lv, t = (not late) and Util.Now() or nil, z = (not late) and zone() or nil }
  st.pending = true
  self.noticed = nil
  self:Freeze()
  -- a moment for the level-up itself, then the window
  C_Timer.After(self.OPEN_WAIT, function() Journey:Settle() end)
  return true
end

-- A character seen below the top level that is there now, with no level-up seen.
function Journey:CatchUp()
  local st, lv = store(), level()
  if not (st and lv) or type(st.done) == "table" or type(st.first) ~= "table" then return false end
  local topLevel = top()
  if lv < topLevel or (tonumber(st.first.level) or topLevel) >= topLevel then return false end
  return self:Reach(topLevel, true)
end

-- The small notice inside a dungeon or raid.
function Journey:Notice()
  local st = store()
  local lv = st and type(st.done) == "table" and tonumber(st.done.level) or top()
  if not (HSQ.Notify and HSQ.Notify.Show) then return false end
  HSQ.Notify:Show({
    title = string.format(L["You reached level %d"], lv),
    text = L["Your journey is ready to look at."],
    icon = "Interface\\Icons\\Spell_Holy_SurgeOfLight",
    button = { text = L["See your journey"], onClick = function() Journey:Celebrate(true) end },
  })
  return true
end

-- Open the window of the finished journey. quietly: no chime (the player
-- pressed a button for it).
function Journey:Celebrate(quietly)
  local st = store()
  if not st or type(st.done) ~= "table" then return false end
  self:Freeze()
  if not self:Show(nil, not quietly) then return false end
  st.pending = nil
  st.shown = Util.Now()
  return true
end

-- Is it time for the window to open by itself? After the fight, and not in a
-- dungeon or raid: in there a small notice says it is ready.
function Journey:Settle()
  local st = store()
  if not (st and st.pending and type(st.done) == "table") or not awake() then return false end
  if inCombat() then return false end
  self:Freeze()
  if inside() ~= false then
    if not self.noticed then
      self.noticed = true
      self:Notice()
    end
    return false
  end
  return self:Celebrate()
end

---------------------------------------------------------------------------
-- A journey as plain data (a "card"): mine, built here; a guildmate's, as it
-- arrived. The window is drawn from Journey:View(card).
---------------------------------------------------------------------------
-- light: without what Hearthsquare counted and the companions (the Hub's card).
function Journey:Card(fresh, light)
  local st, lv = store(), level()
  if not (st and lv) then return nil end
  local done = type(st.done) == "table" and st.done or nil
  local topLevel = top()
  local shown = done and (tonumber(done.level) or topLevel) or lv
  local _, class = call(_G.UnitClass, "player")
  local race = call(_G.UnitRace, "player")
  local first = type(st.first) == "table" and st.first or nil
  local card = {
    v = 1, mine = true, name = me() or "?", class = str(class, 20), race = str(race, 40),
    lv = shown, top = math.max(topLevel, shown), done = done and true or nil,
    at = done and tonumber(done.t) or nil, z = done and str(done.z, self.PLACE_MAX) or nil,
    from = first and tonumber(first.level) or shown, start = first and tonumber(first.start) or nil,
    fromT = first and tonumber(first.t) or nil, t = Util.Now(),
    stops = {}, dur = {},
  }
  if done then
    card.played = reachedAt(st, shown)
  else
    local played = self:Played()
    card.played = played and math.floor(played) or nil
  end
  local told = type(HSQ.DB.char.milestones) == "table" and HSQ.DB.char.milestones.done or nil
  for _, n in ipairs(Journey.Marks(card.top)) do
    local rec = st.levels[n]
    if type(rec) == "table" then
      card.stops[n] = { t = tonumber(rec.t), p = tonumber(rec.p), z = str(rec.z, self.PLACE_MAX) }
    elseif type(told) == "table" and tonumber(told["level:" .. n]) and n <= shown then
      -- (the Milestones kept the day of a tenth level, nothing else)
      card.stops[n] = { t = tonumber(told["level:" .. n]) }
    end
  end
  for n = 1, shown - 1 do
    local a, b = reachedAt(st, n), reachedAt(st, n + 1)
    if a and b and b >= a then card.dur[n] = b - a end
  end
  local stats, frozen = self:Stats(fresh)
  card.s = stats
  if light then
    card.o, card.comp = {}, {}
  elseif frozen then
    card.o = type(done.own) == "table" and done.own or {}
    card.comp = type(done.comp) == "table" and done.comp or {}
  else
    card.o = self:OwnNumbers()
    card.comp = self:Companions(self.TOP)
  end
  return card
end

-- A tile: the value as text and its label. Nil when the number is not known.
local function tile(value, label, text)
  if value == nil then return nil end
  return { value = text or fmt(value), label = label, n = value }
end

local function add(list, t) if t then list[#list + 1] = t end end

-- Everything the window shows for a card, in words.
function Journey:View(card)
  if type(card) ~= "table" then return nil end
  local mine = card.mine and true or false
  local s = type(card.s) == "table" and card.s or {}
  local o = type(card.o) == "table" and card.o or {}
  local lv, topLevel = tonumber(card.lv) or 1, tonumber(card.top) or 60
  local Census = HSQ.Census
  local classLabel = card.class and Census and Census.CLASS_LABEL and Census.CLASS_LABEL[card.class]
  local who = classLabel and L[classLabel] or ""
  if mine and card.race then who = Util.Trim(card.race .. " " .. who) end
  local view = { card = card, mine = mine, name = card.name, class = card.class, done = card.done and true or false }

  -- the head
  if card.done then
    view.small = mine and L["Your journey to"] or L["The journey to"]
    view.big = string.format(L["Level %d"], lv)
    view.sub = who
    if card.at and card.z then
      view.sub2 = string.format(L["Reached level %d on %s in %s"], lv, Journey.Day(card.at, true), card.z)
    elseif card.at then
      view.sub2 = string.format(L["Reached level %d on %s"], lv, Journey.Day(card.at, true))
    end
  else
    view.small = mine and L["Your journey"] or L["The journey"]
    view.big = L["So far"]
    local parts = {}
    if who ~= "" then parts[#parts + 1] = who end
    parts[#parts + 1] = string.format(L["level %d"], lv)
    if card.played then parts[#parts + 1] = string.format(L["%s played"], Journey.Span(card.played, true)) end
    view.sub = table.concat(parts, ", ")
  end

  -- the four big numbers
  view.big4 = {}
  add(view.big4, card.played and tile(card.played, L["Time played"], Journey.Span(card.played, true)))
  add(view.big4, tile(s.quests, L["Quests completed"]))
  add(view.big4, tile(s.kills, L["Creatures killed"]))
  add(view.big4, tile(s.deaths, L["Deaths"]))

  -- the road
  local road = { marks = {}, bars = {}, count = math.max(1, topLevel - 1) }
  local from = math.max(1, math.min(tonumber(card.from) or lv, lv))
  road.from = from
  local last = card.done and card.at or card.t
  if card.fromT and last and from < lv then
    local days = math.floor((last - card.fromT) / 86400)
    if days == 1 then road.right = string.format(L["1 day from level %d to %d"], from, lv)
    elseif days > 1 then road.right = string.format(L["%d days from level %d to %d"], days, from, lv) end
  end
  if mine and card.played then
    if card.done then road.words = string.format(L["%s of play carried you from level 1 to %d."], Journey.Span(card.played), lv)
    else road.words = string.format(L["%s of play brought you to level %d so far."], Journey.Span(card.played), lv) end
  end
  local stops = type(card.stops) == "table" and card.stops or {}
  for _, n in ipairs(Journey.Marks(topLevel)) do
    local stop = stops[n]
    local mark = { level = n, top = n == topLevel }
    if type(stop) == "table" and (stop.t or stop.p) then
      mark.state = "seen"
      mark.day = stop.t and Journey.Day(stop.t) or nil
      mark.zone = stop.z
      mark.played = stop.p and string.format(L["%s played"], Journey.Span(stop.p, true)) or nil
    elseif n <= lv then
      mark.state = "missed"
      mark.day = L["not recorded"]
    else
      mark.state = "ahead"
      mark.day = L["still ahead"]
    end
    road.marks[#road.marks + 1] = mark
  end
  local dur = type(card.dur) == "table" and card.dur or {}
  local known, longest, shortest = 0, nil, nil
  for n = 1, road.count do
    local d = tonumber(dur[n])
    road.bars[n] = d or false
    if d then
      known = known + 1
      if not longest or d > dur[longest] then longest = n end
      if not shortest or d < dur[shortest] then shortest = n end
    end
  end
  road.known, road.longest = known, longest
  road.shortest = (known >= 2 and shortest ~= longest) and shortest or nil
  local caption = { L["Time spent on each level."] }
  if longest then
    caption[#caption + 1] = string.format(mine and L["Level %d took you the longest: %s."] or L["Level %d took the longest: %s."],
      longest, Journey.Span(dur[longest]))
  end
  if road.shortest then
    caption[#caption + 1] = string.format(L["Level %d flew by in %s."], road.shortest, Journey.Span(dur[road.shortest]))
  end
  road.caption = table.concat(caption, " ")
  if from > 1 then
    if not mine then
      road.joined = string.format(L["Hearthsquare joined this journey at level %d."], from)
    elseif card.start then
      road.joined = string.format(L["Hearthsquare joined your journey at level %d. The levels before it took %s of play in all; their days were not recorded."],
        from, Journey.Span(card.start))
    else
      road.joined = string.format(L["Hearthsquare joined your journey at level %d. The levels before it were not recorded."], from)
    end
  end
  view.road = road

  -- fighting and deaths
  local fight = { tiles = {}, causes = {} }
  add(fight.tiles, tile(s.kills, L["Creatures killed"]))
  add(fight.tiles, tile(s.killingblows, L["Killing blows"]))
  add(fight.tiles, tile(s.hk, L["Honorable kills"]))
  if s.duelswon or s.duelslost then
    add(fight.tiles, tile((s.duelswon or 0) + (s.duelslost or 0), L["Duels"],
      string.format(L["%d won, %d lost"], s.duelswon or 0, s.duelslost or 0)))
  end
  local named, worst = 0, nil
  for i, c in ipairs(self.CAUSES) do
    local n = tonumber(s[c.key]) or 0
    if n > 0 then
      fight.causes[#fight.causes + 1] = { label = L[c.label], n = n, order = i }
      named = named + n
      if not c.place and (not worst or n > worst.n) then worst = { label = L[c.label], n = n } end
    end
  end
  table.sort(fight.causes, function(a, c) if a.n ~= c.n then return a.n > c.n end return a.order < c.order end)
  if s.deaths and s.deaths > named and #fight.causes > 0 then
    fight.causes[#fight.causes + 1] = { label = L["Everything else"], n = s.deaths - named, rest = true }
  end
  fight.most = 0
  for _, c in ipairs(fight.causes) do if c.n > fight.most then fight.most = c.n end end
  if mine and s.deaths then
    if s.deaths == 0 then
      fight.words = L["You never died on the way."]
    else
      fight.words = count(s.deaths, L["You died once on the way."], L["You died %s times on the way."])
      if worst then fight.words = fight.words .. " " .. string.format(L["The deadliest: %s (%s)."], worst.label, fmt(worst.n)) end
    end
  end
  view.fight = fight

  -- adventuring and gold
  local adv = { tiles = {} }
  add(adv.tiles, tile(s.quests, L["Quests completed"]))
  add(adv.tiles, tile(s.dungeons, L["Dungeons entered"]))
  add(adv.tiles, tile(o.bosses, L["Bosses defeated"]))
  add(adv.tiles, tile(s.flights, L["Flight paths taken"]))
  add(adv.tiles, tile(s.hearth, L["Hearthstones used"]))
  add(adv.tiles, s.goldlooted and tile(s.goldlooted, L["Gold looted"], gold(s.goldlooted)))
  add(adv.tiles, s.goldowned and tile(s.goldowned, L["Most gold owned"], gold(s.goldowned)))
  add(adv.tiles, tile(s.fish, L["Fish caught"]))
  add(adv.tiles, tile(s.food, L["Food eaten"]))
  add(adv.tiles, tile(s.drinks, L["Drinks"]))
  if mine and o.fav and (tonumber(o.favb) or 0) > 0 then
    adv.words = o.favb == 1 and string.format(L["Your favorite dungeon was %s: 1 boss defeated there."], o.fav)
      or string.format(L["Your favorite dungeon was %s: %s bosses defeated there."], o.fav, fmt(o.favb))
  elseif mine and (tonumber(s.quests) or 0) > 1 then
    adv.words = string.format(L["You completed %s quests on the way."], fmt(s.quests))
  end
  view.adventure = adv

  -- guild and friends (never on a shared card)
  if mine then
    local friends = { tiles = {}, comp = {} }
    for i, c in ipairs(type(card.comp) == "table" and card.comp or {}) do
      if type(c) == "table" and type(c.name) == "string" then
        local parts = {}
        local timed = (tonumber(c.secs) or 0) >= 60
        if not timed and (c.groups or 0) > 0 then parts[#parts + 1] = Util.Plural(c.groups, L["Grouped once"], L["Grouped %d times"]) end
        if (c.runs or 0) > 0 then parts[#parts + 1] = Util.Plural(c.runs, L["1 dungeon run"], L["%d dungeon runs"]) end
        if (c.raids or 0) > 0 then parts[#parts + 1] = Util.Plural(c.raids, L["1 raid"], L["%d raids"]) end
        if (c.games or 0) > 0 then parts[#parts + 1] = Util.Plural(c.games, L["1 game played"], L["%d games played"]) end
        friends.comp[#friends.comp + 1] = {
          rank = i, name = c.name, class = c.class, detail = table.concat(parts, ", "),
          right = timed and string.format(L["%s together"], hours(c.secs)) or L["before the count"],
        }
      end
    end
    friends.note = L["Time together is counted since Hearthsquare was installed. Before that it goes by how often you were grouped. Only you see your companions."]
    add(friends.tiles, tile(o.met, L["People met"]))
    add(friends.tiles, tile(o.runs, L["Dungeon runs in a group"]))
    if o.games then
      add(friends.tiles, tile(o.games, (o.won or 0) > 0 and string.format(L["Games played, %d won"], o.won) or L["Games played"]))
    end
    add(friends.tiles, tile(o.crowns, L["Crowns earned"]))
    add(friends.tiles, tile(o.items, L["Items won"]))
    add(friends.tiles, tile(o.kudos, L["Kudos on your page"]))
    local words = {}
    if (o.met or 0) > 0 then words[#words + 1] = count(o.met, L["You met 1 person on the way."], L["You met %s people on the way."]) end
    if friends.comp[1] then words[#words + 1] = string.format(L["%s was at your side the longest."], friends.comp[1].name) end
    if #words > 0 then friends.words = table.concat(words, " ") end
    if #friends.comp == 0 then friends.empty = L["Nobody yet. The people you group with show here."] end
    view.friends = friends
    view.foot = L["Only you see this window."]
  else
    view.foot = string.format(L["Shared by %s on %s."], tostring(card.name), Journey.Day(tonumber(card.t), true))
  end
  return view
end

-- For the Hub: { headline, lines = { { title, right } } }, or nil when there is nothing to say.
function Journey:Brief()
  local card = self:Card(false, true)
  if not card then return nil end
  local out = { lines = {} }
  if card.done then
    out.headline = card.at and string.format(L["Reached level %d on %s"], card.lv, Journey.Day(card.at, true))
      or string.format(L["Level %d"], card.lv)
  elseif card.played then
    out.headline = string.format(L["Level %d"], card.lv) .. ", " .. string.format(L["%s played"], Journey.Span(card.played, true))
  else
    out.headline = string.format(L["Level %d"], card.lv)
  end
  local s = card.s or {}
  if card.done and card.played then out.lines[#out.lines + 1] = { title = L["Time played"], right = Journey.Span(card.played, true) } end
  if s.quests then out.lines[#out.lines + 1] = { title = L["Quests completed"], right = fmt(s.quests) } end
  if s.kills then out.lines[#out.lines + 1] = { title = L["Creatures killed"], right = fmt(s.kills) } end
  if s.deaths then out.lines[#out.lines + 1] = { title = L["Deaths"], right = fmt(s.deaths) } end
  return out
end

---------------------------------------------------------------------------
-- Opening the window
---------------------------------------------------------------------------
-- name: a guildmate whose shared journey is kept (nil: my own).
-- fanfare: the window opened by itself at the top level (one chime).
function Journey:Show(name, fanfare)
  local Window = HSQ.JourneyWindow
  if not (Window and Window.Show) then return false end
  local card
  if name and name ~= me() then
    card = self:Shared(name)
    if not card then return false end
  else
    card = self:Card(true)
    if not card then
      HSQ:Print(L["Your journey is not ready yet. Try again in a moment."])
      return false
    end
  end
  local view = self:View(card)
  if not view then return false end
  Window:Show(view, fanfare)
  return true
end

---------------------------------------------------------------------------
-- Sharing with the guild: one line in guild chat and a card of numbers
---------------------------------------------------------------------------
local lastShare

-- May I share now? false and the reason when not.
function Journey:CanShare()
  local inGuild = call(_G.IsInGuild)
  if not inGuild or Util.IsSecret(inGuild) then return false, L["You are not in a guild."] end
  local P = HSQ.Privacy
  if not (P and P:Allows("stats")) then
    return false, L["Your statistics are private. Switch on \"Share my statistics and titles\" in the privacy settings to share your journey."]
  end
  if not awake() then return false, L["Your journey is switched off on the Features page."] end
  if lastShare and GetTime() - lastShare < self.SHARE_GAP then return false, L["You shared your journey a moment ago."] end
  return true
end

-- The line for guild chat.
function Journey:ShareLine(card)
  card = card or self:Card()
  if not card then return nil end
  local s = type(card.s) == "table" and card.s or {}
  local head
  if card.done then
    head = card.played and string.format(L["I reached level %d after %s played"], card.lv, Journey.Span(card.played, true))
      or string.format(L["I reached level %d"], card.lv)
  else
    head = card.played and string.format(L["My journey so far: level %d after %s played"], card.lv, Journey.Span(card.played, true))
      or string.format(L["My journey so far: level %d"], card.lv)
  end
  local parts = {}
  if (s.quests or 0) > 0 then parts[#parts + 1] = count(s.quests, L["1 quest"], L["%s quests"]) end
  if (s.kills or 0) > 0 then parts[#parts + 1] = count(s.kills, L["1 creature killed"], L["%s creatures killed"]) end
  if s.deaths then parts[#parts + 1] = count(s.deaths, L["1 death"], L["%s deaths"]) end
  if #parts > 0 then head = head .. ": " .. table.concat(parts, ", ") end
  return head .. "."
end

local function whole(v, max)
  v = tonumber(v)
  if not v or v ~= v or v < 0 or v > (max or Journey.MAX_VALUE) then return nil end
  return math.floor(v)
end

-- Text from another player, safe to put on screen.
local function words(v, max)
  if type(v) ~= "string" or v == "" or #v > (max or Journey.PLACE_MAX) or v:find("[%c]") then return nil end
  return (v:gsub("|", "||"))
end

-- What goes to the guild: numbers and places, no names of other people.
function Journey:Wire(card)
  local out = {
    v = 1, t = Util.Now(), lv = card.lv, top = card.top, d = card.done and 1 or nil, at = card.at, z = card.z,
    c = card.class, p = card.played, f = card.from, fs = card.start, ft = card.fromT,
    st = {}, du = {}, s = {}, o = {},
  }
  for n, stop in pairs(card.stops or {}) do out.st[n] = { t = stop.t, p = stop.p, z = stop.z } end
  for n, d in pairs(card.dur or {}) do out.du[n] = d end
  for key, v in pairs(card.s or {}) do if IS_KEY[key] then out.s[key] = v end end
  local o = card.o or {}
  out.o.b, out.o.f, out.o.fb = o.bosses, o.fav, o.favb
  return out
end

-- A card as it arrived, made safe: only what the window shows, every number
-- in range, every text short and plain. Nil when it is not a journey.
function Journey.Clean(d, name)
  if type(d) ~= "table" or d.v ~= 1 then return nil end
  local lv, topLevel = whole(d.lv, Journey.MAX_LEVEL), whole(d.top, Journey.MAX_LEVEL)
  if not lv or lv < 1 or not topLevel or topLevel < lv then return nil end
  local card = {
    v = 1, name = name, class = type(d.c) == "string" and d.c:match("^%u+$") and #d.c <= 20 and d.c or nil,
    lv = lv, top = topLevel, done = (d.d == 1 or d.d == true) and true or nil,
    at = whole(d.at), z = words(d.z), played = whole(d.p),
    from = whole(d.f, Journey.MAX_LEVEL) or lv, start = whole(d.fs), fromT = whole(d.ft), t = whole(d.t) or Util.Now(),
    stops = {}, dur = {}, s = {}, o = {},
  }
  -- (a clock that runs ahead does not put a journey in the future)
  local now = Util.Now()
  if card.t > now then card.t = now end
  if card.at and card.at > now + 300 then card.at = nil end
  local marks = {}
  for _, n in ipairs(Journey.Marks(topLevel)) do marks[n] = true end
  if type(d.st) == "table" then
    for n, stop in pairs(d.st) do
      if marks[n] and type(stop) == "table" then
        card.stops[n] = { t = whole(stop.t), p = whole(stop.p), z = words(stop.z) }
      end
    end
  end
  if type(d.du) == "table" then
    for n = 1, math.min(lv - 1, Journey.MAX_LEVEL) do
      local v = whole(d.du[n], 1e9)
      if v then card.dur[n] = v end
    end
  end
  if type(d.s) == "table" then
    for _, key in ipairs(Journey.KEYS) do
      local v = whole(d.s[key])
      if v then card.s[key] = v end
    end
  end
  if type(d.o) == "table" then
    card.o.bosses, card.o.fav, card.o.favb = whole(d.o.b, 1e7), words(d.o.f), whole(d.o.fb, 1e7)
    if not card.o.fav then card.o.favb = nil end
  end
  return card
end

local function shared()
  local g = HSQ.DB and HSQ.DB.Guild and HSQ.DB:Guild()
  if type(g) ~= "table" then return nil end
  if type(g.journeys) ~= "table" then g.journeys = {} end
  return g.journeys
end

-- Old cards go, and the oldest when there are too many.
function Journey:Prune(now)
  local kept = shared()
  if not kept then return end
  now = now or Util.Now()
  local list = {}
  for name, card in pairs(kept) do
    local t = type(card) == "table" and tonumber(card.got) or nil
    if type(name) ~= "string" or not t or now - t > self.KEEP then kept[name] = nil
    else list[#list + 1] = { name = name, t = t } end
  end
  table.sort(list, function(a, c) if a.t ~= c.t then return a.t > c.t end return a.name < c.name end)
  for i = self.KEEP_MAX + 1, #list do kept[list[i].name] = nil end
end

-- A guildmate's shared journey as a card (nil: none kept, they left the guild,
-- or they went private).
function Journey:Shared(name)
  local kept = shared()
  local raw = kept and type(name) == "string" and kept[name] or nil
  if type(raw) ~= "table" then return nil end
  local M = HSQ.Members
  if not (M and M:Has(name)) then return nil end
  local P = HSQ.Privacy
  if P and P.Asked and P:Asked(name, "stats") then return nil end
  return Journey.Clean(raw, name)
end

function Journey:HasShared(name)
  return self:Shared(name) ~= nil
end

function Journey:Forget(name)
  local kept = shared()
  if kept and kept[name] ~= nil then
    kept[name] = nil
    changed()
  end
end
HSQ.Privacy:OnForget("stats", function(name) Journey:Forget(name) end)

-- Share my journey. The window asks first and shows the line (JourneyWindow).
-- Returns true, or false and the reason.
function Journey:Share()
  local ok, why = self:CanShare()
  if not ok then return false, why end
  local card = self:Card(true)
  if not card then return false, L["Your journey is not ready yet. Try again in a moment."] end
  local line = self:ShareLine(card)
  local sent, err = HSQ.Comm:Send("JY", self:Wire(card), "GUILD", nil, "BULK", "journey")
  if not sent then return false, tostring(err or "?") end
  lastShare = GetTime()
  local st = store()
  if st then st.shared = Util.Now() end
  if line then Util.SendChat(line, "GUILD") end
  return true
end

-- A guildmate shared theirs.
local cardLimit = Util.Limiter(Journey.CARD_GAP)
function Journey:OnCard(d, sender, channel)
  if channel ~= "GUILD" or type(sender) ~= "string" or #sender > Util.NAME_MAX then return false end
  local M, P = HSQ.Members, HSQ.Privacy
  if sender == me() or not (M and M:Has(sender)) then return false end
  if P and P.Asked and P:Asked(sender, "stats") then return false end
  local card = Journey.Clean(d, sender)
  if not card then return false end
  if not cardLimit(sender) then return false end
  local kept = shared()
  if not kept then return false end
  local raw = Util.DeepCopy(d)
  raw.got = Util.Now()
  kept[sender] = raw
  self:Prune(raw.got)
  changed()
  if HSQ.Notify and HSQ.Notify.Show then
    HSQ.Notify:Show({
      title = sender,
      text = card.done and string.format(L["Shared their journey to level %d."], card.lv) or L["Shared their journey so far."],
      icon = "Interface\\Icons\\Spell_Holy_SurgeOfLight",
      button = { text = L["See it"], onClick = function() Journey:Show(sender) end },
    })
  end
  return true
end

---------------------------------------------------------------------------
-- For tests: forget what this session saw.
function Journey:ResetSession()
  clock, quiet, lastDing, lastShare = nil, nil, nil, nil
  matched, matchedFor = nil, nil
  self.live, self.noticed = nil, nil
  cardLimit = Util.Limiter(self.CARD_GAP)
end

function Journey:OnEnable()
  HSQ.Comm:Register("JY", function(d, sender, channel) Journey:OnCard(d, sender, channel) end)
  HSQ:OnWoW("PLAYER_LEVEL_UP", function(newLevel) Journey:OnLevelUp(newLevel) end)
  HSQ:OnWoW("TIME_PLAYED_MSG", function(total, thisLevel) Journey:OnPlayed(total, thisLevel) end)
  -- the window that waits: after the fight, on the way out of a dungeon, at the next login
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function()
    local st = store()
    if st and st.pending then C_Timer.After(1.5, function() Journey:Settle() end) end
  end)
  local function arrived()
    local st = store()
    if not (st and st.pending) then return end
    if inside() == false then Journey.noticed = nil end
    C_Timer.After(4, function() Journey:Settle() end)
  end
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", arrived)
  HSQ:OnWoW("ZONE_CHANGED_NEW_AREA", arrived)
  HSQ:Ticker(self.WITH_EVERY, function() Journey:CountTogether() end)
  -- (not dropped while this module sleeps: a forgotten person leaves at once)
  HSQ:On("PEOPLE_CHANGED", function() Journey:Sweep() end)
  -- the first look: the time played (quietly), then whatever waits
  C_Timer.After(6, function()
    if not awake() then return end
    Journey:AskPlayed()
    Journey:Prune()
    C_Timer.After(4, function()
      Journey:CatchUp()
      Journey:Settle()
    end)
  end)
end

HSQ:RegisterSlash("journey", function(arg)
  --@dev@
  if type(arg) == "string" and arg:match("^test") then
    Journey:Test(arg:match("^test%s*(.-)%s*$"))
    return
  end
  --@end-dev@
  Journey:Show()
end, L["show your journey: the road to the top level in numbers"])

--@dev@
-- /hsq journey test          the finished journey of the mock-up (made-up numbers)
-- /hsq journey test late     the same, with Hearthsquare installed at level 30
-- /hsq journey test sofar    a journey still on its way (level 34)
-- /hsq journey test pop      the window as it opens by itself (with its chime)
-- /hsq journey test notice   the small notice of a dungeon or raid
-- /hsq journey test shared   a guildmate's shared journey: their notice, then "See it"
-- Nothing is saved and nothing is sent.
function Journey:TestCard(kind)
  local now = Util.Now()
  local day = 86400
  local topLevel = top()
  local late = kind == "late"
  local sofar = kind == "sofar"
  local lv = sofar and 34 or topLevel
  local _, class = call(_G.UnitClass, "player")
  local card = {
    v = 1, test = true, mine = kind ~= "shared", name = me() or "Neo Andersons", class = str(class, 20) or "MAGE",
    race = str((call(_G.UnitRace, "player")), 40), lv = lv, top = topLevel, done = (not sofar) and true or nil,
    at = (not sofar) and now or nil, z = (not sofar) and (zone() or "Winterspring") or nil,
    from = late and 30 or 1, fromT = now - (late and 36 or 47) * day, t = now, stops = {}, dur = {},
  }
  -- time on each level: a little longer every level, level 54 the longest
  local seed, at, reached = 7, 0, { [1] = 0 }
  for n = 1, lv - 1 do
    seed = (seed * 9301 + 49297) % 233280
    local minutes = (6 + n * 0.9) * (0.55 + seed / 233280 * 0.9) * 7.5
    if n == 54 then minutes = 552 elseif n == 3 then minutes = 11 end
    at = at + math.floor(minutes * 60)
    reached[n + 1] = at
    if not late or n >= 30 then card.dur[n] = math.floor(minutes * 60) end
  end
  card.played = at
  if late then card.start = reached[30] end
  local zones = { "Elwynn Forest", "Redridge Mountains", "Stranglethorn Vale", "Tanaris", "Un'Goro Crater", "Winterspring" }
  for i, n in ipairs(Journey.Marks(topLevel)) do
    if n <= lv and (not late or n >= 30) then
      card.stops[n] = { t = card.fromT + math.floor((now - card.fromT) * (reached[n] or at) / math.max(1, at)), p = reached[n], z = zones[i] or zones[#zones] }
    end
  end
  local part = sofar and 0.4 or 1
  local function n(v) return math.floor(v * part) end
  card.s = { deaths = n(121), drown = n(3), fall = n(14), fire = n(2), fatigue = 1, hogger = 2, dungeondeaths = n(31), pvpdeaths = n(9),
    kills = n(18304), killingblows = n(12950), hk = n(37), duelswon = 4, duelslost = 6, quests = n(1204), flights = n(612),
    dungeons = n(86), hearth = n(148), fish = n(233), goldowned = n(3180000), goldlooted = n(4120000), food = n(890), drinks = n(1140) }
  card.o = { met = n(212), runs = n(64), bosses = n(143), fav = "Scarlet Monastery", favb = n(23), games = 34, won = 19, crowns = 460, items = 7, kudos = 12 }
  card.comp = {
    { name = "Guildie A", class = "ROGUE", secs = 31 * 3600, runs = 9, raids = 2, groups = 0, games = 4 },
    { name = "Guildie B", class = "PALADIN", secs = 22 * 3600, runs = 7, raids = 0, groups = 0, games = 1 },
    { name = "Guildie C", class = "WARRIOR", secs = 19 * 3600, runs = 12, raids = 0, groups = 0, games = 0 },
    { name = "Guildie D", class = "HUNTER", secs = 8 * 3600, runs = 3, raids = 0, groups = 0, games = 6 },
    { name = "Guildie E", class = "WARLOCK", secs = 0, runs = 2, raids = 0, groups = 14, games = 0 },
  }
  return card
end

function Journey:Test(kind)
  kind = type(kind) == "string" and kind:lower() or ""
  local Window = HSQ.JourneyWindow
  if kind == "notice" then
    if HSQ.Notify and HSQ.Notify.Show then
      HSQ.Notify:Show({
        title = string.format(L["You reached level %d"], top()),
        text = L["Your journey is ready to look at."],
        icon = "Interface\\Icons\\Spell_Holy_SurgeOfLight",
        button = { text = L["See your journey"], onClick = function() Journey:Test("") end },
      })
    end
    return
  end
  if kind == "shared" then
    local who = "Guildie A"
    local card = Journey.Clean(self:Wire(self:TestCard("shared")), who)
    if HSQ.Notify and HSQ.Notify.Show and card then
      HSQ.Notify:Show({
        title = who, text = string.format(L["Shared their journey to level %d."], card.lv),
        icon = "Interface\\Icons\\Spell_Holy_SurgeOfLight",
        button = { text = L["See it"], onClick = function() if Window then Window:Show(Journey:View(card)) end end },
      })
    end
    if Window and card then Window:Show(self:View(card)) end
    return
  end
  if not Window then return end
  Window:Show(self:View(self:TestCard(kind)), kind == "pop")
end
--@end-dev@
