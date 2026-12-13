-- The guild roster, kept in memory and cached in saved data so last-known
-- information is still there inside instances (where the game hides it).
local _, HSQ = ...
local Members = HSQ:NewModule("Members")
local Util = HSQ.Util

Members.byName = {}
Members.count, Members.online = 0, 0
Members.loaded = false

local REQUEST_INTERVAL = 60 -- ask the game for a fresh roster this often (it limits to one per 10 s)

Members.version = 0 -- goes up whenever somebody joins or leaves

-- A member counts as gone after this many complete scans in a row without
-- them. The game can hand over a roster with rows missing (while it loads, or
-- after a hiccup): one such scan must not write "left the guild" into the
-- guild's history or start the clock on deleting what is kept about them.
Members.MISSED_SCANS = 2

-- Where roster rows come from. The sandbox swaps this for fake members.
-- The row tables are reused from one scan to the next (a thousand members
-- would otherwise mean a thousand new tables every few seconds); Scan copies
-- what it needs out of them.
local rowPool = {}
function Members:ReadRows()
  local rows = rowPool
  local n = GetNumGuildMembers() or 0
  self.readTotal = n -- rows the game says there are (Scan compares with the rows it could read)
  local count = 0
  for i = 1, n do
    local name, rankName, rankIndex, level, _, zone, note, officerNote, online, status, classFile,
      achievementPoints, _, isMobile, _, _, guid = GetGuildRosterInfo(i)
    local short = Util.FullName(name) -- "First Surname", whichever form the roster gives
    local lastOnline
    if not online and _G.GetGuildRosterLastOnline then
      local ok, y, mo, d, h = pcall(_G.GetGuildRosterLastOnline, i)
      if ok and type(y) == "number" then lastOnline = Util.Now() - ((y * 365 + (mo or 0) * 30 + (d or 0)) * 86400 + (h or 0) * 3600) end
    end
    if short then
      -- Scan compares these with the last roster: a hidden ("secret") value cannot be compared
      if Util.IsSecret(rankIndex) then rankIndex = nil end
      if Util.IsSecret(level) then level = nil end
      count = count + 1
      local r = rows[count]
      if not r then r = {}; rows[count] = r end
      r.lastOnline = lastOnline
      r.name, r.rank, r.rankName, r.level, r.class = short, rankIndex, rankName, level, classFile
      r.zone, r.note, r.officerNote, r.online = zone, note, officerNote, online and true or false
      r.status, r.mobile, r.guid, r.points = status, isMobile and true or false, guid, achievementPoints
    end
  end
  for i = #rows, count + 1, -1 do rows[i] = nil end
  return rows
end

-- Reads the roster and updates Members.byName in place: each member keeps one
-- table for the whole session. Listeners get a second argument saying what
-- changed, so they need not look at every member again:
--   diff = { joined = {names}, left = {names}, rank = { [name] = old rank or false },
--            level = { [name] = old level or false }, cameOnline = {names}, wentOffline = {names},
--            authors = set of names who joined or changed rank (nil when none),
--            any = true when anything above happened }
function Members:Scan()
  -- First of all: asking for the guild's saved data is where a change of guild
  -- is noticed, and the old guild's roster is dropped (Members:Reset).
  local g = HSQ.DB:Guild()
  if self.unsure then
    -- The guild changed and the game has not named the new one yet: these rows
    -- cannot be told from the old guild's, so they wait for the name.
    if not g and HSQ.DB:GuildPending() and not HSQ.DB:GuildHidden() then return end
    self.unsure = nil
  end
  self.readTotal = nil
  local rows = self:ReadRows()
  -- Inside instances the game may return nothing: keep what we knew.
  if #rows == 0 and self.loaded then return end
  -- every row the game counted could be read (a row without a name is skipped)
  local complete = (self.readTotal or #rows) <= #rows
  local now = Util.Now()
  local byName, online = self.byName, 0
  local cache = g and g.roster
  local departed = g and g.departed
  local diff = { joined = {}, left = {}, rank = {}, level = {}, cameOnline = {}, wentOffline = {} }
  local authors
  self.scanId = (self.scanId or 0) + 1
  local scanId, known = self.scanId, 0
  for i = 1, #rows do
    local r = rows[i]
    local name = r.name
    local m = byName[name]
    if not m then
      m = { name = name }
      byName[name] = m
      diff.joined[#diff.joined + 1] = name
      authors = authors or {}
      authors[name] = true
      if r.online then diff.cameOnline[#diff.cameOnline + 1] = name end
      if departed and departed[name] then departed[name] = nil end -- back within the grace period
    elseif m.scan ~= scanId then
      known = known + 1
      if m.rank ~= r.rank then
        diff.rank[name] = m.rank or false
        authors = authors or {}
        authors[name] = true
      end
      if m.level ~= r.level then diff.level[name] = m.level or false end
      if m.online ~= r.online then
        local list = r.online and diff.cameOnline or diff.wentOffline
        list[#list + 1] = name
      end
    end
    m.scan, m.missed = scanId, nil
    for k, v in pairs(r) do m[k] = v end
    m.lastOnline = r.lastOnline -- nil while online: pairs() above cannot clear it
    local c = cache and cache[name]
    m.lastSeen = r.online and now or r.lastOnline or m.lastSeen or (c and c.seen)
    if r.online then online = online + 1 end
    if cache then
      if not c then
        cache[name] = { seen = m.lastSeen, class = m.class, level = m.level, rank = m.rank }
      else
        c.seen, c.class, c.level, c.rank = m.lastSeen, m.class, m.level, m.rank
      end
    end
  end
  -- members who left: only look for them when the numbers say somebody did.
  -- Missing from an incomplete scan counts for nothing; missing from a
  -- complete one counts once, and MISSED_SCANS in a row make it a departure.
  local waiting = 0
  if known < (self.size or 0) then
    for name, m in pairs(byName) do
      if m.scan ~= scanId then
        if complete then m.missed = (m.missed or 0) + 1 end
        if (m.missed or 0) >= Members.MISSED_SCANS then
          byName[name] = nil
          diff.left[#diff.left + 1] = name
          if departed and not departed[name] then departed[name] = now end
        else
          waiting = waiting + 1
          if m.online then
            -- not in the roster right now: at least not online
            m.online = false
            diff.wentOffline[#diff.wentOffline + 1] = name
          end
        end
      end
    end
  end
  -- forget cached members who left the guild (also those cached in an earlier session)
  -- (once per session, at the first complete scan: half a roster says nothing
  -- about who left)
  local first = not self.loaded
  if cache and complete and (not self.cacheChecked or #diff.left > 0) then
    self.cacheChecked = true
    for name in pairs(cache) do
      if not byName[name] then
        cache[name] = nil
        if departed and not departed[name] then departed[name] = now end
      end
    end
  end
  self.count, self.online, self.size = #rows, online, known + #diff.joined + waiting
  if first or #diff.joined > 0 or #diff.left > 0 then self.version = self.version + 1 end
  diff.authors = authors
  diff.any = (#diff.joined > 0 or #diff.left > 0 or #diff.cameOnline > 0 or #diff.wentOffline > 0
    or next(diff.rank) ~= nil or next(diff.level) ~= nil) or nil
  self.loaded = true
  HSQ:Fire("ROSTER_UPDATED", first, diff)
end

-- How many guild members are online, the player included. The one number
-- every page shows (title bar, Tavern, Town Square card, painted town).
function Members:OnlineCount()
  return self.online or 0
end

-- Forget the roster: the character changed guild (DB:NoteSwitch). The next
-- scan starts from nothing, as at login, so nobody is reported as having
-- joined or left and no rank of the old guild is left to ask.
function Members:Reset()
  local byName = self.byName
  for name in pairs(byName) do byName[name] = nil end
  self.count, self.online, self.size, self.loaded, self.cacheChecked = 0, 0, 0, false, nil
  self.version = self.version + 1
end

function Members:Request()
  if not IsInGuild() then return end
  local fn = (C_GuildInfo and C_GuildInfo.GuildRoster) or _G.GuildRoster
  if fn then pcall(fn) end
end

-- First names are not unique ("Rowan Ashby", "Rowan Brightwater"), so a
-- member is known by the full name. firstNames[first] = the one member's full
-- name, or false when two or more share that first name. Built when asked for,
-- once per change of the roster.
local firstNames, firstNamesOf, firstNamesVersion
local function firstNameIndex(self)
  if firstNames and firstNamesOf == self.byName and firstNamesVersion == self.version then return firstNames end
  firstNames, firstNamesOf, firstNamesVersion = {}, self.byName, self.version
  for name in pairs(self.byName) do
    local first = Util.FirstName(name)
    if first then
      if firstNames[first] == nil then firstNames[first] = name else firstNames[first] = false end
    end
  end
  return firstNames
end

-- The full name of the member meant by `name`, or nil. An exact full name
-- first (in either written form); else, when the text has no surname and
-- exactly ONE member has that first name, that member (typed input and data
-- saved before surnames were kept). Never a guess between two: the second
-- value is then "ambiguous".
function Members:FullNameOf(name)
  if type(name) ~= "string" or Util.IsSecret(name) then return nil end
  if self.byName[name] then return name end
  local full = Util.FullName(name)
  if not full then return nil end
  if self.byName[full] then return full end
  if full:find(" ", 1, true) then return nil end
  local hit = firstNameIndex(self)[full]
  if hit then return hit end
  if hit == false then return nil, "ambiguous" end
  return nil
end

-- Is this exact full name in the roster? For anything that decides whether to
-- believe somebody (the sender of a message): no forgiving lookup there.
function Members:Has(name)
  return name ~= nil and self.byName[name] ~= nil
end

function Members:Get(name)
  local m = self.byName[name]
  if m ~= nil or name == nil then return m end
  local full = self:FullNameOf(name)
  return full and self.byName[full] or nil
end

-- A name somebody typed, for a guildmate: "Neo Andersons", "Neo-Andersons",
-- "neo andersons", or just "Neo" when only one member has that first name.
-- Returns the member's full name; or nil and "ambiguous" (two or more members
-- share that first name) or "unknown".
function Members:Resolve(text)
  local typed = Util.TypedName(text)
  if not typed then return nil, "unknown" end
  local full, why = self:FullNameOf(typed)
  if full then return full end
  if why then return nil, why end
  -- the same letters in another case
  local low, found = typed:lower(), nil
  local bare = not typed:find(" ", 1, true)
  for name in pairs(self.byName) do
    local candidate = bare and Util.FirstName(name) or name
    if candidate:lower() == low then
      if found then return nil, "ambiguous" end
      found = name
    end
  end
  if found then return found end
  return nil, "unknown"
end

-- A typed list of names, one per comma, semicolon or line ("Neo, Rowan
-- Ashby; Trinity-Smith"). Returns:
--   names      full names; somebody who is not in the guild stays as typed (in the full form)
--   ambiguous  the typed first names that two or more members share (left out of names)
--   unknown    the typed names that are not in the guild (they are in names)
function Members:ResolveList(text)
  local names, ambiguous, unknown, seen = {}, {}, {}, {}
  for _, typed in ipairs(Util.NameList(text)) do
    local full, why = self:Resolve(typed)
    if why == "ambiguous" then
      ambiguous[#ambiguous + 1] = typed
    else
      if not full then full = typed; unknown[#unknown + 1] = typed end
      if not seen[full] then seen[full] = true; names[#names + 1] = full end
    end
  end
  return names, ambiguous, unknown
end

-- What a name box holds: the member's full name; the name as typed (in the
-- full form) when nobody in the guild fits; "" for an empty box. nil when the
-- first name fits more than one member (the player is told to type more).
function Members:Typed(text)
  local typed = Util.TypedName(text)
  if not typed then return "" end
  local full, why = self:Resolve(typed)
  if full then return full end
  if why == "ambiguous" then self:WarnAmbiguous({ typed }) return nil end
  return typed
end

-- Tell the player which typed first names fit more than one member. Returns
-- true when there were any (the caller then stops).
function Members:WarnAmbiguous(ambiguous)
  if type(ambiguous) ~= "table" or #ambiguous == 0 then return false end
  for _, typed in ipairs(ambiguous) do
    HSQ:Print(string.format(HSQ.L["More than one member is called %s. Type the full name."], typed))
  end
  return true
end

-- A member's guild rank number (0 = Guild Master), or nil if unknown.
function Members:RankOf(name)
  if name == self.me then return self:MyRank() end
  local m = self.byName[name]
  return m and m.rank
end

function Members:MyRank()
  if HSQ.Sandbox and HSQ.Sandbox.active then return HSQ.Sandbox.rank end
  local _, _, rankIndex = GetGuildInfo("player")
  if type(rankIndex) == "number" then return rankIndex end
  local m = self.byName[self.me]
  return m and m.rank
end

-- Rank names by rank number (0 = Guild Master).
function Members:RankNames()
  if HSQ.Sandbox and HSQ.Sandbox.active then return HSQ.Sandbox:RankNames() end
  local names = {}
  local count = (_G.GuildControlGetNumRanks and _G.GuildControlGetNumRanks()) or 0
  for i = 1, count do
    local ok, name = pcall(_G.GuildControlGetRankName, i)
    if ok and type(name) == "string" and not Util.IsSecret(name) then names[i - 1] = name end
  end
  for _, m in pairs(self.byName) do
    if m.rank and m.rankName and not names[m.rank] then names[m.rank] = m.rankName end
  end
  return names
end

-- Sorted list (copies) for screens. sortKey defaults to name.
function Members:List(sortKey)
  local out = {}
  for _, m in pairs(self.byName) do out[#out + 1] = m end
  sortKey = sortKey or "name"
  table.sort(out, function(a, b)
    local x, y = a[sortKey], b[sortKey]
    if x == y then return a.name < b.name end
    if x == nil then return false elseif y == nil then return true end
    return x < y
  end)
  return out
end

function Members:OnInitialize()
  self.me = Util.UnitName("player")
end

function Members:OnEnable()
  local scan = Util.Throttle(function() Members:Scan() end, 2)
  HSQ:OnWoW("GUILD_ROSTER_UPDATE", scan)
  HSQ:OnWoW("PLAYER_GUILD_UPDATE", function()
    local DB = HSQ.DB
    if not IsInGuild() then
      DB:NoteSwitch(nil) -- left the guild: nothing of it stays in memory
    elseif Members.loaded and DB:GuildPending() and not DB:GuildHidden() then
      Members.unsure = true -- maybe another guild: no roster is read before its name is known
    end
    HSQ:Fire("GUILD_CHANGED")
    Members:Request()
  end)
  self.scan = scan
  self:Request()
  C_Timer.NewTicker(REQUEST_INTERVAL, function() Members:Request() end)
end
