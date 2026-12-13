-- Raid readiness: one row per raider signed up for an event, from data the
-- addon already has: item level and enchants (Guild/Gear.lua), Be Prepared
-- (Raid/Prepared.lua) and attendance (Raid/Raids.lua). Nothing new is sent,
-- recorded or saved for the guild. What a member keeps private, or what the
-- addon never got, is "no data": never a guess.
--
-- The pure parts (the tests reach them):
--   Readiness.Judge(facts, middle)          -> verdict, issues
--   Readiness.Rows(factsList)               -> rows sorted, not ready first
--   Readiness.Count(rows)                   -> { signed, ready, almost, notready, nodata }
--   Readiness.ChatLines(header, entries, maxLines, maxBytes) -> { lines }
--   Readiness.Median(numbers)
-- The page uses Readiness:Board(ev), Readiness:Events(), Readiness:MayPost(ev),
-- Readiness:PostLines(ev, rows) and Readiness:Post(ev, lines).
local _, HSQ = ...
local Readiness = HSQ:NewModule("Readiness")
local L, Util = HSQ.L, HSQ.Util

Readiness.ENCHANTS_BAD = 3     -- this many enchants missing: not ready on its own
Readiness.SHORT_BAD = 3        -- this many Be Prepared things missing: not ready on its own
Readiness.ILVL_GAP = 15        -- this far under the group's middle item level counts against a raider...
Readiness.ILVL_PEERS = 3       -- ...once this many raiders' item levels are known
Readiness.PREP_DAYS = 21       -- a recorded raid night tells the Be Prepared state this long
Readiness.LIVE_SECONDS = 3600  -- the raid recorder's own reading of a raider counts this long
Readiness.ATTEND_RAIDS = 10    -- attendance over this many recent raids
Readiness.OLD_DAYS = 7         -- data older than this many days is marked "old" (the verdict does not change)
Readiness.FRESH_SECONDS = 3600 -- data this young was read just now
Readiness.POST_EVERY = 60      -- seconds between two posts
Readiness.CHAT_BYTES = 255     -- the game's limit for one chat line
Readiness.CHAT_LINES = 4       -- lines in one post at most
Readiness.ENTRY_BYTES = 120    -- one raider's part of a line at most

Readiness.ORDER = { notready = 1, almost = 2, nodata = 3, ready = 4 }
Readiness.ICON = {
  ready = "Interface\\RaidFrame\\ReadyCheck-Ready",
  almost = "Interface\\RaidFrame\\ReadyCheck-Waiting",
  notready = "Interface\\RaidFrame\\ReadyCheck-NotReady",
  nodata = "Interface\\Icons\\INV_Misc_QuestionMark",
}
-- the theme role each verdict is painted with (nil: the page's muted ink)
Readiness.ROLE = { ready = "good", almost = "fill", notready = "bad" }

function Readiness.Label(verdict)
  if verdict == "ready" then return L["Ready"] end
  if verdict == "almost" then return L["Almost"] end
  if verdict == "notready" then return L["Not ready"] end
  return L["No data"]
end

---------------------------------------------------------------------------
-- Pure parts
---------------------------------------------------------------------------
-- The middle value of a list of numbers (nil for an empty list).
function Readiness.Median(list)
  local t = {}
  for _, v in ipairs(list or {}) do if type(v) == "number" then t[#t + 1] = v end end
  if #t == 0 then return nil end
  table.sort(t)
  local mid = math.floor((#t + 1) / 2)
  if #t % 2 == 1 then return t[mid] end
  return math.floor((t[mid] + t[mid + 1]) / 2 + 0.5)
end

-- One raider's verdict from their facts:
--   facts = { name, gear = { ilvl, missing = { slots }, weak = { slots } } or nil,
--             prep = { state = "ready" | "short", missing = { tokens } } or nil }
--   middle = the group's middle item level, or nil when too few are known
-- Returns the verdict ("ready", "almost", "notready", "nodata") and the issues:
--   { kind = "enchants" | "prep" | "ilvl" | "partial", major = bool, count }
-- Rules: nothing known is no data. A major issue (3 or more enchants missing,
-- 3 or more Be Prepared things missing) or two issues of any size: not ready.
-- A weak enchant on a slot the guild requires (gear.weak, from
-- Guild/Enchants.lua) counts like a missing one.
-- One small issue: almost. No issue but only part known: almost. Gear and Be
-- Prepared both known and clean: ready. Attendance never changes the verdict.
function Readiness.Judge(facts, middle)
  local issues = {}
  local g = type(facts) == "table" and type(facts.gear) == "table" and facts.gear or nil
  local p = type(facts) == "table" and type(facts.prep) == "table" and facts.prep or nil
  if p and p.state ~= "ready" and p.state ~= "short" then p = nil end
  if not g and not p then return "nodata", issues end
  if g then
    local n = #(g.missing or {}) + #(g.weak or {})
    if n > 0 then issues[#issues + 1] = { kind = "enchants", count = n, major = n >= Readiness.ENCHANTS_BAD } end
    local ilvl = tonumber(g.ilvl)
    if ilvl and type(middle) == "number" and middle - ilvl >= Readiness.ILVL_GAP then
      issues[#issues + 1] = { kind = "ilvl", count = ilvl, major = false }
    end
  end
  if p and p.state == "short" then
    local n = #(p.missing or {})
    issues[#issues + 1] = { kind = "prep", count = n, major = n >= Readiness.SHORT_BAD }
  end
  local major = false
  for _, i in ipairs(issues) do if i.major then major = true end end
  if major or #issues >= 2 then return "notready", issues end
  if #issues == 1 then return "almost", issues end
  if g and p then return "ready", issues end
  issues[#issues + 1] = { kind = "partial", major = false }
  return "almost", issues
end

-- When the oldest piece of a raider's data was taken: gear.t (when it was
-- shared), a Be Prepared reading taken now (now), a recorded raid night (its
-- time). Nil when nothing carries a time.
function Readiness.DataTime(f, now)
  if type(f) ~= "table" then return nil end
  local oldest
  local function take(t)
    t = tonumber(t)
    if t and (not oldest or t < oldest) then oldest = t end
  end
  if type(f.gear) == "table" then take(f.gear.t) end
  if type(f.prep) == "table" then
    if f.prep.when == "now" then take(now) else take(f.prep.t) end
  end
  return oldest
end

-- Every raider's row: the facts plus verdict and issues, not ready first, then
-- almost, no data and ready; by name inside each. Each row also says how old
-- its data is: dataAt (a time or nil), dataAge (seconds) and old (older than
-- OLD_DAYS days). The verdict does not depend on it.
function Readiness.Rows(factsList, now)
  now = tonumber(now) or Util.Now()
  local levels = {}
  for _, f in ipairs(factsList or {}) do
    if type(f.gear) == "table" and tonumber(f.gear.ilvl) then levels[#levels + 1] = tonumber(f.gear.ilvl) end
  end
  local middle = #levels >= Readiness.ILVL_PEERS and Readiness.Median(levels) or nil
  local rows = {}
  for _, f in ipairs(factsList or {}) do
    local verdict, issues = Readiness.Judge(f, middle)
    local row = {}
    for k, v in pairs(f) do row[k] = v end
    row.verdict, row.issues = verdict, issues
    row.dataAt = Readiness.DataTime(f, now)
    if row.dataAt then
      row.dataAge = math.max(0, now - row.dataAt)
      row.old = row.dataAge > Readiness.OLD_DAYS * 86400
    end
    rows[#rows + 1] = row
  end
  table.sort(rows, function(a, b)
    local oa, ob = Readiness.ORDER[a.verdict], Readiness.ORDER[b.verdict]
    if oa ~= ob then return oa < ob end
    return tostring(a.name) < tostring(b.name)
  end)
  return rows, middle
end

function Readiness.Count(rows)
  local c = { signed = 0, ready = 0, almost = 0, notready = 0, nodata = 0 }
  for _, r in ipairs(rows or {}) do
    c.signed = c.signed + 1
    if c[r.verdict] then c[r.verdict] = c[r.verdict] + 1 end
  end
  return c
end

-- Cut text to at most `max` bytes without breaking a letter in two.
function Readiness.Cut(text, max)
  text = tostring(text or "")
  if #text <= max then return text end
  local n = max
  while n > 0 do
    local b = text:byte(n + 1)
    if not b or b < 128 or b >= 192 then break end
    n = n - 1
  end
  return text:sub(1, n)
end

-- Text safe for chat: no color codes, no other escape sequences, no line breaks.
function Readiness.Plain(text)
  text = tostring(text or "")
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", ""):gsub("[\r\n]+", " ")
  return text
end

-- Chat lines: the header, then each entry, joined with "; ". A line never
-- passes maxBytes; at most maxLines lines; what does not fit is counted at the
-- end ("and 3 more"). No entries: no lines.
function Readiness.ChatLines(header, entries, maxLines, maxBytes)
  maxLines = maxLines or Readiness.CHAT_LINES
  maxBytes = maxBytes or Readiness.CHAT_BYTES
  if type(entries) ~= "table" or #entries == 0 then return {} end
  header = Readiness.Cut(Readiness.Plain(header), math.floor(maxBytes / 2))
  local lines = { { prefix = header, items = {} } }
  local function textOf(l, extra)
    local body = table.concat(l.items, "; ")
    if extra then body = body ~= "" and (body .. "; " .. extra) or extra end
    if l.prefix ~= "" and body ~= "" then return l.prefix .. " " .. body end
    return l.prefix .. body
  end
  for _, e in ipairs(entries) do
    e = Readiness.Cut(Readiness.Plain(e), math.min(Readiness.ENTRY_BYTES, maxBytes))
    local l = lines[#lines]
    if #textOf(l, e) > maxBytes and (#l.items > 0 or l.prefix ~= "") then
      l = { prefix = "", items = {} }
      lines[#lines + 1] = l
    end
    l.items[#l.items + 1] = e
  end
  if #lines > maxLines then
    local rest = 0
    for i = maxLines + 1, #lines do rest = rest + #lines[i].items; lines[i] = nil end
    local last = lines[maxLines]
    local tail = string.format(L["and %d more"], rest)
    while #last.items > 0 and #textOf(last, tail) > maxBytes do
      table.remove(last.items)
      rest = rest + 1
      tail = string.format(L["and %d more"], rest)
    end
    local out = {}
    for i = 1, maxLines - 1 do out[i] = textOf(lines[i]) end
    out[maxLines] = Readiness.Cut(textOf(last, tail), maxBytes)
    return out
  end
  local out = {}
  for i, l in ipairs(lines) do out[i] = textOf(l) end
  return out
end

-- What one raider lacks, in a few words (for chat and the row): nil when the
-- issues name nothing missing.
function Readiness.MissingWords(row)
  local parts = {}
  for _, i in ipairs(row.issues or {}) do
    if i.kind == "enchants" then
      parts[#parts + 1] = Util.Plural(i.count, L["1 enchant"], L["%d enchants"])
    elseif i.kind == "prep" then
      local tokens = row.prep and row.prep.missing or {}
      local P = HSQ.Prepared
      if #tokens > 0 and P and P.MissingText then
        parts[#parts + 1] = P.MissingText(tokens, 2)
      else
        parts[#parts + 1] = L["Be Prepared"]
      end
    elseif i.kind == "ilvl" then
      parts[#parts + 1] = string.format(L["item level %d"], i.count)
    end
  end
  if #parts == 0 then return nil end
  return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Reading the addon's data
---------------------------------------------------------------------------
local function me() return HSQ.Members and HSQ.Members.me end

local function asked(name, category)
  local P = HSQ.Privacy
  return name ~= me() and P ~= nil and P.Asked ~= nil and P:Asked(name, category) and true or false
end

-- Gear facts: { ilvl, missing = { slots }, weak = { slots }, soft = { slots }, t },
-- or nil and "private" | "none". missing: no enchant where one can go, or where
-- the guild requires one. weak: a weak enchant on a required slot (counts).
-- soft: a weak enchant on a slot that is not required (shown, never counted).
-- A guild that rated nothing gets what it got before: only the missing slots.
function Readiness:GearOf(name)
  local Gear = HSQ.Gear
  if asked(name, "gear") then return nil, "private" end
  if not (Gear and Gear.Get and Gear.EnchantSummary) then return nil, "none" end
  local ok, g = pcall(Gear.Get, Gear, name)
  if not ok or type(g) ~= "table" or type(g.slots) ~= "table" or next(g.slots) == nil then return nil, "none" end
  local missing, weak, soft = {}, {}, {}
  local E = HSQ.Enchants
  local rated = false
  if E and E.Rate and E.RoleOf then
    local okRole, role = pcall(E.RoleOf, E, name)
    local okRate, rate = pcall(E.Rate, E, g, okRole and role or nil)
    if okRate and type(rate) == "table" and type(rate.missing) == "table" then
      missing = rate.missing
      weak = type(rate.weak) == "table" and rate.weak or weak
      soft = type(rate.soft) == "table" and rate.soft or soft
      rated = true
    end
  end
  if not rated then
    local ok2, sum = pcall(Gear.EnchantSummary, g)
    if ok2 and type(sum) == "table" then
      for slot in pairs(sum.missing or {}) do missing[#missing + 1] = slot end
    end
    table.sort(missing)
  end
  local ilvl = g.ilvl
  if Util.IsSecret(ilvl) then ilvl = nil else ilvl = tonumber(ilvl) end
  return { ilvl = ilvl, missing = missing, weak = weak, soft = soft, t = tonumber(g.got) or tonumber(g.t) }
end

-- Be Prepared facts: { state, missing = { tokens }, when = "now" | "night", t },
-- or nil and "private" | "none". A reading taken now counts first (my own
-- bags; the raid recorder's check); else the latest recorded raid night of
-- the last few weeks. A night they could not be checked on is no data.
function Readiness:PrepOf(name, nights)
  local P = HSQ.Prepared
  if not P then return nil, "none" end
  local my = me()
  if name ~= my and P.CanSee then
    local ok, may = pcall(P.CanSee, P, nil, name)
    if not ok or not may then return nil, "private" end
  end
  if P.Check then
    local ok, r = pcall(P.Check, P, name)
    local fresh = ok and type(r) == "table" and (name == my
      or (type(r.at) == "number" and GetTime() - r.at >= 0 and GetTime() - r.at <= self.LIVE_SECONDS))
    if fresh and (r.state == "ready" or r.state == "short") then
      -- before the raid nobody has a flask up yet: only what is carried counts
      local missing = {}
      for _, t in ipairs(r.missing or {}) do
        if type(t) == "string" and t:sub(1, 1) ~= "b" then missing[#missing + 1] = t end
      end
      return { state = #missing > 0 and "short" or "ready", missing = missing, when = "now" }
    end
  end
  local cutoff = Util.Now() - self.PREP_DAYS * 86400
  for _, n in ipairs(nights or {}) do
    if (tonumber(n.t) or 0) < cutoff then break end
    local st = type(n.state) == "table" and n.state[name]
    if st then
      if st == "ready" or st == "short" then
        return { state = st, missing = (n.missing and n.missing[name]) or {}, when = "night", t = n.t }
      end
      return nil, "none"
    end
  end
  return nil, "none"
end

-- Upcoming events with sign-ups (the game calendar's have none), soonest first.
function Readiness:Events()
  local E = HSQ.Events
  if not (E and E.Upcoming) then return {} end
  local ok, evs = pcall(E.Upcoming, E)
  return ok and type(evs) == "table" and evs or {}
end

-- The board for an event: rows (sorted), counts, the middle item level and
-- how many raids the attendance covers.
function Readiness:Board(ev)
  local out = { rows = {}, counts = Readiness.Count({}), held = 0 }
  local E = HSQ.Events
  if type(ev) ~= "table" or not (E and E.Signups) then return out end
  local ok, signups = pcall(E.Signups, E, ev.id)
  if not ok or type(signups) ~= "table" then return out end
  local nights = {}
  local P = HSQ.Prepared
  if P and P.Nights then
    local ok2, n = pcall(P.Nights, P, 30)
    if ok2 and type(n) == "table" then nights = n end
  end
  local att, held = {}, 0
  local Raids, Teams = HSQ.Raids, HSQ.Teams
  local team = ev.team
  if not team and Teams and Teams.Default then
    local ok3, t = pcall(Teams.Default, Teams)
    if ok3 then team = t end
  end
  if team and Raids and Raids.Attendance then
    local ok4, a, h = pcall(Raids.Attendance, Raids, team, self.ATTEND_RAIDS)
    if ok4 and type(a) == "table" then att, held = a, tonumber(h) or 0 end
  end
  local Alts = HSQ.Alts
  local facts = {}
  for name, s in pairs(signups) do
    if type(name) == "string" and type(s) == "table" and s.status ~= "no" then
      local f = { name = name, role = s.role or "dps", status = s.status }
      f.gear, f.gearWhy = self:GearOf(name)
      f.prep, f.prepWhy = self:PrepOf(name, nights)
      if held > 0 then
        local main = Alts and Alts.MainOf and Alts:MainOf(name) or name
        local a = att[main] or att[name]
        f.att = { pct = a and a.pct or 0, attended = a and (a.attended + (a.benched or 0)) or 0, held = held }
      end
      facts[#facts + 1] = f
    end
  end
  out.rows, out.middle = Readiness.Rows(facts)
  out.counts, out.held = Readiness.Count(out.rows), held
  return out
end

---------------------------------------------------------------------------
-- Posting who is not ready
---------------------------------------------------------------------------
-- Raid leaders of the event's team and whoever may manage events.
function Readiness:MayPost(ev)
  if type(ev) ~= "table" then return false end
  local Teams, P = HSQ.Teams, HSQ.Permissions
  if ev.team and Teams and Teams.CanManage then return Teams:CanManage(ev.team) and true or false end
  return P ~= nil and P:Can("events.manage") and true or false
end

-- The lines to post for these rows: everyone with something named missing,
-- not ready first. Names as kept: full names, plain.
function Readiness:PostLines(ev, rows)
  local entries = {}
  for _, r in ipairs(rows or {}) do
    if r.verdict == "notready" or r.verdict == "almost" then
      local words = Readiness.MissingWords(r)
      if words then entries[#entries + 1] = string.format("%s (%s)", r.name, words) end
    end
  end
  local title = type(ev) == "table" and ev.title or ""
  return Readiness.ChatLines(string.format(L["Not ready for %s:"], Readiness.Cut(Readiness.Plain(title), 60)), entries)
end

-- Seconds until the next post is allowed (0 when it is).
function Readiness:Wait()
  if not self.lastPost then return 0 end
  local left = self.POST_EVERY - (GetTime() - self.lastPost)
  return left > 0 and math.ceil(left) or 0
end

function Readiness:Channel()
  local ok, raid = pcall(_G.IsInRaid)
  return ok and raid and "RAID" or "GUILD"
end

-- Post the lines (only ever from a button press, after the player confirmed).
-- Returns true and the channel, or false and why.
function Readiness:Post(ev, lines)
  if not self:MayPost(ev) then return false, L["Only raid leaders and officers can post this."] end
  if type(lines) ~= "table" or #lines == 0 then return false, L["Nobody to name: everyone is ready or has no data."] end
  local wait = self:Wait()
  if wait > 0 then return false, string.format(L["Wait %d seconds before posting again."], wait) end
  self.lastPost = GetTime()
  local channel = self:Channel()
  for i = 1, math.min(#lines, self.CHAT_LINES) do
    Util.SendChat(Readiness.Cut(lines[i], self.CHAT_BYTES), channel)
  end
  return true, channel
end
