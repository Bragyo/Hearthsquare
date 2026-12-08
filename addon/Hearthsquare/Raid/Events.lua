-- War Room events: raid nights and other guild events, with sign-ups by role,
-- a fair roster builder. Guild calendar events are shown too.
local _, HSQ = ...
local Events = HSQ:NewModule("Events")
local Ledger, L, Util = HSQ.Ledger, HSQ.L, HSQ.Util

Events.STATUSES = { "yes", "tentative", "bench", "no" }
Events.STATUS_LABEL = { yes = "Signed up", tentative = "Tentative", bench = "Standby", no = "Can't come" }
Events.ROLES = { "tank", "heal", "dps" }
Events.ROLE_LABEL = { tank = "Tank", heal = "Healer", dps = "Damage" }
local STATUS_OK = { yes = true, tentative = true, bench = true, no = true }
local ROLE_OK = { tank = true, heal = true, dps = true }

Ledger:RegisterKind("event", {
  right = "events.manage",
  validate = function(d)
    if type(d) ~= "table" or type(d.id) ~= "string" then return false end
    if d.deleted then return true end
    return type(d.title) == "string" and #d.title <= 60 and type(d.when) == "number"
      and (d.notes == nil or (type(d.notes) == "string" and #d.notes <= 300))
  end,
  allow = function(author, d) return d.team ~= nil and HSQ.Teams:IsLeader(d.team, author) end,
})

-- Members sign themselves up; the entry must be about the author.
Ledger:RegisterKind("signup", {
  right = "self",
  validate = function(d, author)
    return type(d) == "table" and type(d.event) == "string" and d.name == author and STATUS_OK[d.status] == true
      and (d.role == nil or ROLE_OK[d.role] == true) and (d.note == nil or (type(d.note) == "string" and #d.note <= 80))
  end,
})

-- The record that stands for each event: id -> entry. An event belongs to the
-- team its first record names (or to no team). A later record for the same id
-- stands when it names that team, or no team at all (only a member with the
-- right to manage events can write that one). So a team's leader edits and
-- deletes that team's events and nobody else's: writing another event's id
-- with their own team on it changes nothing. The same on every client: it is
-- read from the records alone.
local standing, standingVersion
function Events:Records()
  if standing and standingVersion == Ledger.version then return standing end
  local map, teamOf = {}, {}
  for _, e in ipairs(Ledger:Entries("event")) do
    local d = e.d
    if map[d.id] == nil then
      map[d.id], teamOf[d.id] = e, d.team or false
    elseif d.team == nil or d.team == teamOf[d.id] then
      map[d.id] = e
    end
  end
  standing, standingVersion = map, Ledger.version
  return map
end

-- May I change or delete this event? Officers any, a team's leader that team's.
function Events:CanManage(ev)
  if HSQ.Permissions:Can("events.manage") then return true end
  return type(ev) == "table" and ev.team ~= nil and HSQ.Teams:IsLeader(ev.team, HSQ.Members.me) and true or false
end

function Events:All()
  local out = {}
  for _, e in pairs(self:Records()) do
    if not e.d.deleted then out[#out + 1] = e.d end
  end
  -- same time: always the same order on every screen (by id)
  table.sort(out, function(a, b) if a.when ~= b.when then return a.when < b.when end return tostring(a.id) < tostring(b.id) end)
  return out
end

-- What sort of gathering a title names, when it names no dungeon or raid:
-- "meeting", "pvp" or "social", or nil. Pure: it reads only the title and the
-- word lists below (each word in the player's language and in plain English).
-- No field is kept on the record; the answer comes from the title every time.
function Events.KindOf(title)
  if type(title) ~= "string" or title == "" then return nil end
  local lists = {
    { kind = "meeting", L["meeting"], "meeting", L["officer meeting"], "officer meeting" },
    { kind = "pvp", L["pvp"], "pvp", L["battleground"], "battleground", L["arena"], "arena",
      L["world pvp"], "world pvp" },
    { kind = "social", L["fishing"], "fishing", L["feast"], "feast", L["party"], "party",
      L["social"], "social", L["celebration"], "celebration" },
  }
  local text = Util.Lower(title)
  for _, list in ipairs(lists) do
    for _, word in ipairs(list) do
      if type(word) == "string" and word ~= "" and text:find(Util.Lower(word), 1, true) then return list.kind end
    end
  end
  return nil
end

-- Events from 6 hours ago onwards.
function Events:Upcoming()
  local out, cutoff = {}, Util.Now() - 6 * 3600
  for _, ev in ipairs(self:All()) do if ev.when >= cutoff then out[#out + 1] = ev end end
  return out
end

function Events:Get(id)
  local e = self:Records()[id]
  return e and not e.d.deleted and e.d or nil
end

-- Sign-ups for an event: name -> { status, role, note, t }
function Events:Signups(eventId)
  local out = {}
  for _, e in pairs(Ledger:Latest("signup", function(x) return x.d.event .. "\1" .. x.d.name end)) do
    if e.d.event == eventId then
      out[e.d.name] = { status = e.d.status, role = e.d.role, note = e.d.note, t = e.t }
    end
  end
  return out
end

function Events:SignUp(eventId, status, role, note)
  return Ledger:Add("signup", { event = eventId, name = HSQ.Members.me, status = status, role = role, note = note })
end

function Events:Save(ev)
  ev.id = ev.id or Util.NewId("e")
  ev.roles = ev.roles or { tank = 2, heal = 5, dps = 18 }
  return Ledger:Add("event", ev)
end

-- The event's team rides along: the right to write the record is judged by
-- the team it names, so a team's leader can delete what they created.
function Events:Delete(id)
  local ev = self:Get(id)
  return Ledger:Add("event", { id = id, deleted = true, team = ev and ev.team or nil })
end

-- The weekly dates of a series: the same hour on the creator's clock every
-- week, also across a change to or from summer time (seven times 24 hours
-- later would be an hour off after it). first: the first date; count: how many.
function Events.WeeklyDates(first, count)
  local out = { first }
  local ok, t = pcall(date, "*t", first)
  for wk = 1, (count or 1) - 1 do
    local when
    if ok and type(t) == "table" then
      local ok2, v = pcall(time, { year = t.year, month = t.month, day = t.day + 7 * wk, hour = t.hour, min = t.min, sec = t.sec })
      if ok2 and type(v) == "number" then when = v end
    end
    out[#out + 1] = when or (first + wk * 7 * 86400)
  end
  return out
end

-- Also put an event in the game's own guild calendar (needs the game's calendar rights).
function Events:AddToGameCalendar(ev)
  local C = C_Calendar
  if not (C and C.CreateGuildSignUpEvent and C.AddEvent) then return false end
  local d = date("*t", ev.when)
  local ok = pcall(function()
    C.CreateGuildSignUpEvent()
    C.EventSetTitle(ev.title)
    C.EventSetDate(d.month, d.day, d.year)
    C.EventSetTime(d.hour, d.min)
    local types = _G.Enum and _G.Enum.CalendarEventType
    if types and C.EventSetType then C.EventSetType(types.Raid or 0) end
    C.AddEvent()
  end)
  return ok
end

---------------------------------------------------------------------------
-- Roster builder (pure): fills each role from sign-ups, fairly.
--   signups: name -> { status, role, t }
--   needs:   { tank = 2, heal = 5, dps = 18 }
--   stats:   name -> { pct = attendance 0-1, benched = times benched recently }
-- Players who were benched more often get in first, then the best attendance,
-- then whoever signed up first. "Yes" comes before "tentative".
---------------------------------------------------------------------------
function Events.SuggestLineup(signups, needs, stats)
  stats = stats or {}
  local lineup, bench, missing = { tank = {}, heal = {}, dps = {} }, {}, {}
  local byRole = { tank = {}, heal = {}, dps = {} }
  for name, s in pairs(signups) do
    if (s.status == "yes" or s.status == "tentative") and byRole[s.role or "dps"] then
      table.insert(byRole[s.role or "dps"], name)
    elseif s.status == "bench" then
      bench[#bench + 1] = name
    end
  end
  for role, names in pairs(byRole) do
    table.sort(names, function(a, b)
      local sa, sb = signups[a], signups[b]
      if (sa.status == "yes") ~= (sb.status == "yes") then return sa.status == "yes" end
      local ta, tb = stats[a] or {}, stats[b] or {}
      if (ta.benched or 0) ~= (tb.benched or 0) then return (ta.benched or 0) > (tb.benched or 0) end
      if (ta.pct or 0) ~= (tb.pct or 0) then return (ta.pct or 0) > (tb.pct or 0) end
      if (sa.t or 0) ~= (sb.t or 0) then return (sa.t or 0) < (sb.t or 0) end
      return a < b
    end)
    local need = needs[role] or 0
    for i, name in ipairs(names) do
      if i <= need then table.insert(lineup[role], name) else bench[#bench + 1] = name end
    end
    if #names < need then missing[role] = need - #names end
  end
  table.sort(bench)
  return { lineup = lineup, bench = bench, missing = missing }
end

---------------------------------------------------------------------------
-- Guild events from the game's calendar (read only), next 14 days.
---------------------------------------------------------------------------
function Events:CalendarEvents()
  local out = {}
  local C = C_Calendar
  if not (C and C.GetNumDayEvents and C.GetDayEvent and C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime) then return out end
  local okNow, now = pcall(C_DateAndTime.GetCurrentCalendarTime)
  if not okNow or type(now) ~= "table" then return out end
  for offset = 0, 14 do
    local stamp = time({ year = now.year, month = now.month, day = now.monthDay + offset, hour = 12 })
    local d = date("*t", stamp)
    local monthOffset = (d.year - now.year) * 12 + (d.month - now.month)
    local okN, n = pcall(C.GetNumDayEvents, monthOffset, d.day)
    for i = 1, (okN and n or 0) do
      local okE, ev = pcall(C.GetDayEvent, monthOffset, d.day, i)
      if okE and type(ev) == "table" and type(ev.calendarType) == "string" and ev.calendarType:find("GUILD")
        and type(ev.title) == "string" and not Util.IsSecret(ev.title) then
        local st = ev.startTime or {}
        out[#out + 1] = {
          title = ev.title, calendar = true,
          when = time({ year = st.year or d.year, month = st.month or d.month, day = st.monthDay or d.day,
            hour = st.hour or 0, min = st.minute or 0 }),
        }
      end
    end
  end
  table.sort(out, function(a, b) return a.when < b.when end)
  return out
end

-- Reminders (the toasts and the guild chat line) are in Raid/Reminder.lua.
