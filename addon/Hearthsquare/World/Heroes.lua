-- Hall of Heroes: guild records and leaderboards (achievement points, PvP,
-- deaths, quests), seasonal records from Hearthsquare's own records (bosses,
-- attendance, loot, Crowns), personal bests and PvP.
-- Personal stats are shared on request by guildmates' addons (Privacy: stats).
-- The Hall of Legends (World/Legends.lua) builds its boards and titles for the
-- guild's own records on Heroes:Board, and reads the game's statistics itself.
local _, HSQ = ...
local Heroes = HSQ:NewModule("Heroes")
local Util = HSQ.Util

local STAT_DEATHS, STAT_QUESTS = 60, 98
local ASK_EVERY = 30 * 60

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
end

local function cache()
  local g = HSQ.DB:Guild()
  if not g then return {} end
  g.stats = g.stats or {}
  return g.stats
end

function Heroes:MyStats()
  local hk, rank = call(_G.GetPVPLifetimeStats)
  -- the Hall of Legends knows which statistic is which on this client; the old
  -- fixed numbers are only the fallback
  local Legends = HSQ.Legends
  local deaths = (Legends and Legends:MyValue("deaths")) or tonumber((call(_G.GetStatistic, STAT_DEATHS))) or nil
  local quests = (Legends and Legends:MyValue("quests")) or tonumber((call(_G.GetStatistic, STAT_QUESTS))) or nil
  return { hk = tonumber(hk), pvpRank = tonumber(rank), deaths = deaths, quests = quests, t = Util.Now() }
end

function Heroes:Forget(name)
  local c = cache()
  if c[name] then c[name] = nil; HSQ:Fire("STATS_UPDATED") end
end
HSQ.Privacy:OnForget("stats", function(name) Heroes:Forget(name) end)

function Heroes:Store(name, d)
  if type(d) ~= "table" then return end
  -- a member who asked to keep their statistics private: no copy is kept
  if name ~= HSQ.Members.me and HSQ.Privacy:Asked(name, "stats") then cache()[name] = nil; return end
  cache()[name] = { hk = tonumber(d.hk), pvpRank = tonumber(d.pvpRank), deaths = tonumber(d.deaths), quests = tonumber(d.quests), t = Util.Now() }
  HSQ:Fire("STATS_UPDATED")
end

function Heroes:Ask(force)
  -- Guild data on Light or Manual: an automatic ask waits until data may come (Core/DataFlow.lua)
  local DF = HSQ.DataFlow
  if not force and DF and not DF:Allowed("heavy") then DF:Defer("RQ", function() Heroes:Ask(false) end); return end
  if not force and GetTime() - (self.lastAsk or -math.huge) < ASK_EVERY then return end
  self.lastAsk = GetTime()
  self:Store(HSQ.Members.me, self:MyStats())
  HSQ.Comm:Send("RQ", {}, "GUILD", nil, "BULK")
end

Heroes.BOARDS = {
  { key = "points", label = "Achievement points" }, { key = "hk", label = "Honorable kills" },
  { key = "quests", label = "Quests completed" }, { key = "deaths", label = "Deaths (bravest first)" },
  { key = "bosses", label = "Boss kills attended" }, { key = "loot", label = "Items won" },
  { key = "attendance", label = "Raid attendance" }, { key = "crowns", label = "Crowns earned" },
}

-- Leaderboard: list of { name, value }, biggest first. since / till (optional)
-- keep only what happened from `since` on and before `till`.
function Heroes:Board(key, since, till)
  local rows = {}
  local function within(t) return (not since or (t or 0) >= since) and (not till or (t or 0) < till) end
  local add = function(name, v) if v and v > 0 then rows[#rows + 1] = { name = name, value = v } end end
  if key == "points" then
    for _, m in ipairs(HSQ.Members:List()) do add(m.name, m.points) end
  elseif key == "hk" or key == "quests" or key == "deaths" then
    for name, s in pairs(cache()) do if HSQ.Members:Get(name) then add(name, s[key]) end end
  elseif key == "bosses" then
    local counts = {}
    for _, t in ipairs(HSQ.Teams:All()) do
      for _, r in ipairs(HSQ.Raids:ForTeam(t.id)) do
        if within(r.start) then
          for _, b in ipairs(r.bosses) do for _, n in ipairs(b.names) do counts[n] = (counts[n] or 0) + 1 end end
        end
      end
    end
    for n, v in pairs(counts) do add(n, v) end
  elseif key == "loot" then
    local counts = {}
    for _, e in ipairs(HSQ.Session.Awards()) do if within(e.t) then counts[e.d.to] = (counts[e.d.to] or 0) + 1 end end
    for n, v in pairs(counts) do add(n, v) end
  elseif key == "attendance" then
    for _, t in ipairs(HSQ.Teams:All()) do
      for n, a in pairs(HSQ.Raids:Attendance(t.id, 10)) do add(n, math.floor((a.pct or 0) * 100 + 0.5)) end
    end
  elseif key == "crowns" then
    -- as the Crowns book counts them (a record's own numbers do not decide what it pays)
    for n, v in pairs(HSQ.Crowns:EarnedBetween(since, till)) do add(n, v) end
  end
  table.sort(rows, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.name < b.name end)
  return rows
end

-- This season = since the last weekly reset four weeks ago (a "season" of 4 weeks).
function Heroes:SeasonStart()
  local week = HSQ.Warmarks.WeekOf(Util.Now())
  return 1704207600 + (week - (week % 4)) * 7 * 86400
end

-- My personal bests: { label, value, rank }
function Heroes:Personal(name)
  name = name or HSQ.Members.me
  local out = {}
  for _, b in ipairs(self.BOARDS) do
    for i, row in ipairs(self:Board(b.key)) do
      if row.name == name then out[#out + 1] = { label = b.label, value = row.value, rank = i } break end
    end
  end
  return out
end

function Heroes:OnEnable()
  -- one answer per asker in five minutes (they ask every half hour)
  local askLimit = Util.Limiter(300)
  HSQ.Comm:Register("RQ", function(_, sender)
    if not HSQ.Privacy:Allows("stats") or not askLimit(sender) then return end
    C_Timer.After(Util.Jitter(1, 8), function() HSQ.Comm:Send("RA", Heroes:MyStats(), "WHISPER", sender, "BULK") end)
  end)
  HSQ.Comm:Register("RA", function(d, sender) Heroes:Store(sender, d) end)
end
