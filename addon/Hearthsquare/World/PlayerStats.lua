-- Player statistics (docs/JOURNEY-PLAN.md, part 2; docs/statistics-mockup.html):
-- one list of a character's numbers in four groups. It is shown on the
-- character page (the Statistics tab, and up to four pinned numbers on the
-- Profile tab) and in the Hall of Legends (My statistics).
--
-- Nothing new is sent for it but a small part of the page (page.stats):
--   g = "fag"              which groups the owner shows (the letters of GROUP_LETTER)
--   p = { "quests", ... }  up to four pinned numbers
--   r = { ... }            the road's few numbers, only while the road is shown
-- A guildmate's game numbers are the ones the Hall of Legends holds already
-- (under "Share my statistics and titles"); their guild counts come from the
-- guild's records. "Only you see these" never leaves this computer.
-- This file works the numbers out; UI/StatsView.lua draws them.
local _, HSQ = ...
local PlayerStats = HSQ:NewModule("PlayerStats")
local Util, L = HSQ.Util, HSQ.L

PlayerStats.MAX_PINS = 4
PlayerStats.LIVE_KEEP = 30       -- seconds my own game numbers are kept before they are read again
PlayerStats.MAX_SECONDS = 4e8    -- no time played is longer (twelve years)
PlayerStats.MAX_LEVEL = 80
PlayerStats.GROUPS = { "road", "fight", "adv", "guild" }
PlayerStats.GROUP_LABEL = {
  road = "The road", fight = "Fighting and deaths", adv = "Adventuring and gold", guild = "Guild and friends",
}
PlayerStats.GROUP_LETTER = { road = "r", fight = "f", adv = "a", guild = "g" }
-- What guildmates see until the owner chooses: the groups the Hall of Legends
-- shows already. The road starts private.
PlayerStats.DEFAULT_SHOWN = "fag"

-- Every number, in the order of the list. stat = a game statistic by its key in
-- the Hall of Legends (it is listed under the game's own name; label is the
-- short name of its tile). own = a count from the guild's records.
PlayerStats.ROWS = {
  { key = "level", group = "road", label = "Level", icon = "star" },
  { key = "played", group = "road", label = "Time played", icon = "hourglass" },
  { key = "onlevel", group = "road", label = "Time on this level", icon = "hourglass" },
  { key = "since", group = "road", label = "On the road since", icon = "footprints" },
  { key = "longest", group = "road", label = "The longest level", icon = "hourglass" },
  { key = "shortest", group = "road", label = "The shortest level", icon = "hourglass" },
  { key = "top", group = "road", label = "Top level reached", icon = "star" },

  { key = "kills", group = "fight", stat = "kills", label = "Creatures killed", icon = "swords" },
  { key = "killingblows", group = "fight", stat = "killingblows", label = "Killing blows", icon = "swords" },
  { key = "hk", group = "fight", stat = "hk", label = "Honorable kills", icon = "swords" },
  { key = "duelswon", group = "fight", stat = "duelswon", label = "Duels won", icon = "swords" },
  { key = "duelslost", group = "fight", stat = "duelslost", label = "Duels lost", icon = "swords" },
  { key = "deaths", group = "fight", stat = "deaths", label = "Deaths", icon = "skull" },
  { key = "dungeondeaths", group = "fight", stat = "dungeondeaths", label = "Deaths in dungeons", icon = "skull" },
  { key = "fall", group = "fight", stat = "fall", label = "Deaths from falling", icon = "skull" },
  { key = "pvpdeaths", group = "fight", stat = "pvpdeaths", label = "Deaths from players", icon = "skull" },
  { key = "drown", group = "fight", stat = "drown", label = "Deaths from drowning", icon = "skull" },
  { key = "fire", group = "fight", stat = "fire", label = "Deaths from fire", icon = "skull" },

  { key = "quests", group = "adv", stat = "quests", label = "Quests completed", icon = "scroll" },
  { key = "dungeons", group = "adv", stat = "dungeons", label = "Dungeons entered", icon = "compass" },
  { key = "flights", group = "adv", stat = "flights", label = "Flight paths taken", icon = "compass" },
  { key = "hearth", group = "adv", stat = "hearth", label = "Hearthstones used", icon = "compass" },
  { key = "fish", group = "adv", stat = "fish", label = "Fish caught", icon = "compass" },
  { key = "food", group = "adv", stat = "food", label = "Food eaten", icon = "scroll" },
  { key = "drinks", group = "adv", stat = "drinks", label = "Drinks", icon = "scroll" },
  { key = "goldowned", group = "adv", stat = "goldowned", label = "Most gold owned", icon = "coins" },
  { key = "goldlooted", group = "adv", stat = "goldlooted", label = "Gold looted", icon = "coins" },

  { key = "bosses", group = "guild", own = "bosses", label = "Boss kills attended", icon = "trophy" },
  { key = "loot", group = "guild", own = "loot", label = "Items won", icon = "trophy" },
  { key = "crowns", group = "guild", own = "crowns", label = "Crowns earned", icon = "crown" },
  { key = "contracts", group = "guild", own = "contracts", label = "Contracts completed", icon = "scroll" },
  { key = "kudos", group = "guild", own = "kudos", label = "Kudos received", icon = "people" },
}
local ROW = {}
for _, def in ipairs(PlayerStats.ROWS) do ROW[def.key] = def end

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
  return nil
end

-- A whole number within bounds, from data somebody else may have written (or nil).
local function whole(v, lo, hi)
  if type(v) ~= "number" or v ~= v or v < lo or v > hi then return nil end
  return math.floor(v)
end

local function me()
  return (HSQ.Members and HSQ.Members.me) or Util.UnitName("player")
end

local function inCombat()
  local v = call(HSQ.Notify and HSQ.Notify.InCombat)
  if not Util.IsSecret(v) and v then return true end
  v = call(_G.InCombatLockdown)
  return not Util.IsSecret(v) and v and true or false
end

-- The journey keeps the road. Switched off, it has nothing current to say.
local function journey()
  local J = HSQ.Journey
  if not J or (HSQ.asleep and HSQ.asleep.Journey) then return nil end
  return J
end

local function shows(choice, group)
  local letter = PlayerStats.GROUP_LETTER[group]
  return letter ~= nil and choice.g:find(letter, 1, true) ~= nil
end

---------------------------------------------------------------------------
-- The part of a page: cleaned on the way in and on the way out
---------------------------------------------------------------------------
-- The road's numbers. Seconds and days are whole and within what a life can hold.
local function cleanRoad(r)
  if type(r) ~= "table" then return nil end
  local S = PlayerStats.MAX_SECONDS
  local out = {
    l = whole(r.l, 1, PlayerStats.MAX_LEVEL),   -- level
    p = whole(r.p, 0, S),                       -- seconds played
    c = whole(r.c, 0, S),                       -- seconds on this level
    s = whole(r.s, 1, 1e11),                    -- the day the road was first kept
    f = whole(r.f, 1, PlayerStats.MAX_LEVEL),   -- the level it was first kept at
    d = whole(r.d, 1, 1e11),                    -- the day of the top level
  }
  -- the longest and the shortest level: a time and its level, or neither
  local ld, ll = whole(r.ld, 0, S), whole(r.ll, 1, PlayerStats.MAX_LEVEL)
  if ld and ll then out.ld, out.ll = ld, ll end
  local sd, sl = whole(r.sd, 0, S), whole(r.sl, 1, PlayerStats.MAX_LEVEL)
  if sd and sl then out.sd, out.sl = sd, sl end
  if next(out) == nil then return nil end
  return out
end

-- A clean copy of a page's statistics part, or nil. Nothing survives that is
-- not named here: the groups by their letters, the pins by their keys, the
-- road's numbers only while the road is among the groups.
function PlayerStats.Clean(s)
  if type(s) ~= "table" or type(s.g) ~= "string" or #s.g > 8 then return nil end
  local out = { g = "", p = {} }
  for _, group in ipairs(PlayerStats.GROUPS) do
    local letter = PlayerStats.GROUP_LETTER[group]
    if s.g:find(letter, 1, true) then out.g = out.g .. letter end
  end
  local seen = {}
  if type(s.p) == "table" then
    for i = 1, PlayerStats.MAX_PINS do
      local key = s.p[i]
      if type(key) == "string" and ROW[key] and not seen[key] then
        seen[key] = true
        out.p[#out.p + 1] = key
      end
    end
  end
  if shows(out, "road") then out.r = cleanRoad(s.r) end
  return out
end

local function default()
  return { g = PlayerStats.DEFAULT_SHOWN, p = {} }
end

-- My choice: a copy I may change and hand to Save.
function PlayerStats:Choice()
  local Pages = HSQ.Pages
  local page = Pages and Pages.Mine and Pages:Mine() or nil
  return PlayerStats.Clean(page and page.stats) or default()
end

-- A guildmate's choice, from the copy of their page held here. A page without
-- the part (an older Hearthsquare, or a copy passed on by one) shows what the
-- Hall of Legends shows of them anyway.
function PlayerStats:ChoiceOf(name)
  if name == me() then return self:Choice() end
  local Pages = HSQ.Pages
  local page = Pages and Pages.Cached and Pages:Cached(name) or nil
  return PlayerStats.Clean(type(page) == "table" and page.stats or nil) or default()
end

function PlayerStats:Save(choice, why)
  local Pages = HSQ.Pages
  if not (Pages and Pages.SetStats) then return nil, "no page" end
  local ok, err = Pages:SetStats(choice, why)
  if ok then HSQ:Fire("PLAYERSTATS_CHANGED") end
  return ok, err
end

function PlayerStats:Shows(group)
  return shows(self:Choice(), group)
end

-- Tick or untick a group. The road's numbers go into the page with its tick
-- and leave it with it.
function PlayerStats:SetShown(group, on)
  if not self.GROUP_LETTER[group] then return nil, "unknown" end
  on = on and true or false
  local c = self:Choice()
  if shows(c, group) == on then return true end
  local g = ""
  for _, key in ipairs(self.GROUPS) do
    local want = shows(c, key)
    if key == group then want = on end
    if want then g = g .. self.GROUP_LETTER[key] end
  end
  c.g = g
  if group == "road" then c.r = on and self:RoadNumbers() or nil end
  return self:Save(c)
end

function PlayerStats:IsPinned(key)
  for _, k in ipairs(self:Choice().p) do if k == key then return true end end
  return false
end

-- Pin a number, or take its pin away. Returns "on" or "off"; nil and "full"
-- when four are pinned already.
function PlayerStats:TogglePin(key)
  if not ROW[key] then return nil, "unknown" end
  local c = self:Choice()
  for i, k in ipairs(c.p) do
    if k == key then
      table.remove(c.p, i)
      local ok, err = self:Save(c)
      return ok and "off" or nil, err
    end
  end
  if #c.p >= self.MAX_PINS then return nil, "full" end
  c.p[#c.p + 1] = key
  local ok, err = self:Save(c)
  return ok and "on" or nil, err
end

---------------------------------------------------------------------------
-- My own numbers
---------------------------------------------------------------------------
-- The game's statistics by key, read now (not the journey's, which stand still
-- from the day of the top level).
function PlayerStats:Live(fresh)
  local live = self.live
  if live and not fresh and GetTime() - live.at < self.LIVE_KEEP then return live.stats end
  -- (in a fight the game hides numbers: the last read stays)
  if live and inCombat() then return live.stats end
  local J = HSQ.Journey
  local stats = J and J.ReadStats and call(J.ReadStats, J) or nil
  if type(stats) ~= "table" then return live and live.stats or {} end
  self.live = { at = GetTime(), stats = stats }
  return stats
end

-- The road in numbers, as the page carries it (nil when the journey has none).
function PlayerStats:RoadNumbers()
  local J = journey()
  if not (J and J.Card) then return nil end
  local card = call(J.Card, J, false, true)
  if type(card) ~= "table" then return nil end
  local lv = call(_G.UnitLevel, "player")
  if Util.IsSecret(lv) or type(lv) ~= "number" then lv = card.lv end
  local out = { l = lv, s = card.fromT, f = card.from, d = card.done and card.at or nil }
  local played = J.Played and call(J.Played, J) or nil
  if type(played) == "number" then
    out.p = played
    local at = J.ReachedAt and call(J.ReachedAt, J, lv) or nil
    if type(at) == "number" and played >= at then out.c = played - at end
  end
  -- the longest and the shortest level, among the levels whose length is known
  local longest, shortest, known = nil, nil, 0
  local dur = type(card.dur) == "table" and card.dur or {}
  for n, d in pairs(dur) do
    if type(n) == "number" and type(d) == "number" then
      known = known + 1
      if not longest or d > dur[longest] or (d == dur[longest] and n < longest) then longest = n end
      if not shortest or d < dur[shortest] or (d == dur[shortest] and n < shortest) then shortest = n end
    end
  end
  if longest then out.ld, out.ll = dur[longest], longest end
  if shortest and known >= 2 and shortest ~= longest then out.sd, out.sl = dur[shortest], shortest end
  return cleanRoad(out)
end

-- Keep the road's numbers in my page current: once a session and at every new
-- level, without sending the page for it (it goes out with the next profile).
function PlayerStats:RefreshRoad()
  local c = self:Choice()
  if not shows(c, "road") then return false end
  local road = self:RoadNumbers()
  if not road or not road.p then return false end
  local was = c.r
  if self.refreshed and was and was.l == road.l and was.d == road.d then return false end
  self.refreshed = true
  c.r = road
  return self:Save(c, "quiet") and true or false
end

---------------------------------------------------------------------------
-- The list, in words
---------------------------------------------------------------------------
local function legends() return HSQ.Legends end

local function num(n)
  local G = legends()
  if G and G.Num then return G.Num(n) end
  return string.format("%.0f", tonumber(n) or 0)
end

local function span(seconds, short)
  local J = HSQ.Journey
  if J and J.Span then return J.Span(seconds, short) end
  return num(math.floor((tonumber(seconds) or 0) / 3600))
end

local function day(t, year)
  local J = HSQ.Journey
  if J and J.Day then return J.Day(t, year) end
  return date("%d %B", t)
end

-- "#6 of 58" and whether that is the first place.
local function placeOf(ref, name)
  local G = legends()
  if not (G and G.Place and ref) then return nil end
  local ok, place, n = pcall(G.Place, G, ref, name)
  if not ok or type(place) ~= "number" or type(n) ~= "number" then return nil end
  return string.format(L["#%d of %d"], place, n), place == 1
end

-- The road's rows from its numbers.
local function roadRows(r, rows)
  if type(r) ~= "table" then return end
  local function add(key, text, extra, short, label)
    rows[#rows + 1] = { key = key, label = label or L[ROW[key].label], text = text, extra = extra, short = short or text }
  end
  if r.l then add("level", tostring(r.l)) end
  if r.p then
    -- (a tile has room for the biggest unit alone: "4 days")
    local days = math.floor(r.p / 86400)
    add("played", span(r.p), nil, days >= 1 and span(days * 86400) or span(r.p, true))
  end
  if r.c then add("onlevel", span(r.c, true)) end
  if r.s then
    local days = math.floor((Util.Now() - r.s) / 86400)
    local length = days >= 1 and span(days * 86400) or nil
    local sameYear = date("%Y", r.s) == date("%Y", Util.Now())
    -- a road first seen above level 1 was begun before Hearthsquare kept it
    add("since", day(r.s, not sameYear), length, length or day(r.s), (r.f and r.f > 1) and L["Journey kept since"] or nil)
  end
  if r.ld and r.ll then add("longest", span(r.ld, true), string.format(L["level %d"], r.ll)) end
  if r.sd and r.sl then add("shortest", span(r.sd, true), string.format(L["level %d"], r.sl)) end
  if r.d then add("top", day(r.d, true), nil, day(r.d)) end
end

-- A game statistic's row (nil when its number is not known or nothing yet).
local function statRow(def, name, mine, live, ids)
  local G = legends()
  local id = G and G.StatId and call(G.StatId, G, def.stat) or nil
  local ref = id and ("s:" .. id) or nil
  local value
  if mine then
    value = live[def.stat]
    if not id then id = ids[def.stat] end
  elseif ref and G.Values then
    local ok, v = pcall(G.Values, G, ref)
    value = ok and type(v) == "table" and type(v.by) == "table" and v.by[name] or nil
  end
  if type(value) ~= "number" or value <= 0 then return nil end
  local gameName = id and G and G.StatName and call(G.StatName, G, id) or nil
  local text
  if id and G and G.IsMoney and G.Gold and call(G.IsMoney, G, id) then text = G.Gold(value) else text = num(value) end
  local row = { key = def.key, label = type(gameName) == "string" and gameName or L[def.label], tile = L[def.label],
    text = text, short = text, n = value }
  row.place, row.first = placeOf(ref, name)
  return row
end

-- A count from the guild's records.
local function ownRow(def, name)
  local G = legends()
  if not (G and G.Values) then return nil end
  local ref = "o:" .. def.own
  local ok, v = pcall(G.Values, G, ref)
  local value = ok and type(v) == "table" and type(v.by) == "table" and v.by[name] or nil
  if type(value) ~= "number" or value <= 0 then return nil end
  local text = G.Format and call(G.Format, G, ref, value) or num(value)
  local row = { key = def.key, label = L[def.label], text = text, short = text, n = value }
  row.place, row.first = placeOf(ref, name)
  return row
end

-- Everything the list shows for a character:
--   mine      it is my own list (tick boxes and pins)
--   off       their statistics are private: notice is the line to show
--   groups    { key, label, shown, rows = { { key, label, text, extra, place, first, pinned, icon } } }
--             (mine: every group that has numbers; a guildmate's: the groups they show)
--   hidden    the labels of the groups a guildmate keeps to themselves
--   private   my "Only you see these" rows
--   pins      the pinned rows a reader of the Profile tab sees, in the owner's order
function PlayerStats:View(name)
  local my = me()
  name = name or my
  local mine = name == my
  local Privacy = HSQ.Privacy
  local view = { name = name, mine = mine, groups = {}, hidden = {}, pins = {}, pinned = 0, max = self.MAX_PINS }
  if not mine and Privacy and Privacy.Asked and Privacy:Asked(name, "stats") then
    view.off = true
    view.notice = Privacy.Notice and Privacy:Notice(name, "stats") or nil
    return view
  end
  -- (my own list shows me everything; guildmates get none of it while I keep my statistics private)
  view.unshared = mine and Privacy and Privacy.Allows and not Privacy:Allows("stats") or false
  local choice = self:ChoiceOf(name)
  local pinned = {}
  for i, key in ipairs(choice.p) do pinned[key] = i end
  view.pinned = #choice.p
  local live, ids = {}, {}
  if mine then
    live = self:Live()
    local J = HSQ.Journey
    ids = J and J.StatIds and call(J.StatIds, J) or {}
  end
  local byKey = {}
  for _, group in ipairs(self.GROUPS) do
    local shown = shows(choice, group)
    if mine or shown then
      local rows = {}
      if group == "road" then
        roadRows(mine and self:RoadNumbers() or choice.r, rows)
      else
        for _, def in ipairs(self.ROWS) do
          if def.group == group then
            local row
            if def.stat then row = statRow(def, name, mine, live, ids) elseif def.own then row = ownRow(def, name) end
            rows[#rows + 1] = row
          end
        end
      end
      for _, row in ipairs(rows) do
        row.icon = ROW[row.key].icon
        row.group, row.shown = group, shown
        row.pinned = pinned[row.key] ~= nil
        byKey[row.key] = row
      end
      -- (a group with no known number is left out)
      if #rows > 0 then
        view.groups[#view.groups + 1] = { key = group, label = L[self.GROUP_LABEL[group]], shown = shown, rows = rows }
      end
    else
      view.hidden[#view.hidden + 1] = L[self.GROUP_LABEL[group]]
    end
  end
  for _, key in ipairs(choice.p) do
    local row = byKey[key]
    -- (a reader sees a pin only while its group is shown; I see all of mine)
    if row and (mine or row.shown) then view.pins[#view.pins + 1] = row end
  end
  if mine then
    local J = HSQ.Journey
    local own = J and J.OwnNumbers and call(J.OwnNumbers, J) or nil
    local rows = {}
    if type(own) == "table" then
      if (own.met or 0) > 0 then rows[#rows + 1] = { key = "met", label = L["People met"], text = num(own.met) } end
      if (own.runs or 0) > 0 then rows[#rows + 1] = { key = "runs", label = L["Dungeon runs in a group"], text = num(own.runs) } end
      if (own.games or 0) > 0 then
        rows[#rows + 1] = { key = "games", label = L["Games played"], text = num(own.games),
          extra = string.format(L["%d won"], own.won or 0) }
      end
    end
    if #rows > 0 then view.private = rows end
  end
  view.empty = #view.groups == 0 and not view.private
  return view
end

function PlayerStats:OnEnable()
  -- the road's numbers in my page follow the journey (the time played at login, a new level)
  HSQ:On("JOURNEY_CHANGED", function() PlayerStats:RefreshRoad() end)
end
