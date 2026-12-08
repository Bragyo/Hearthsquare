-- The guild's week in review (Town Hall > This week): bosses killed, raids held,
-- loot awarded, who joined and who left, the week's top contributors and what is
-- coming. Only data the addon already has, read through the modules that keep
-- it: raid nights and kills (Raids:Index), loot awards (Session:History), the
-- roster history this PC keeps (History:Events), Crowns (Crowns:Book) and
-- events with their sign-ups (Events). Nothing new is sent, recorded or saved
-- for the guild. A post to guild chat only ever follows a button press and a
-- confirmation, by a member with the right to post news or manage events.
--
-- The pure parts (the tests reach them):
--   WeekReview.Window(now, back)                  -> from, to (from < t <= to)
--   WeekReview.Kills(index, from, to)             -> kills, raidsHeld
--   WeekReview.Loot(history, from, to)            -> { { t, link, to } }
--   WeekReview.People(events, from, to)           -> joined, left
--   WeekReview.Top(index, book, from, to, mainOf) -> { raids = {...}, kills = {...}, crowns = {...} }
--   WeekReview.Coming(events, signupsOf, now, max)
--   WeekReview.ChatLines(summary, maxLines, maxBytes) -> { lines }
--   WeekReview.Cut(text, max), WeekReview.Fit(prefix, entries, maxBytes)
-- The page uses WeekReview:Summary(back), :MayPost(), :Wait(), :Post(lines).
local _, HSQ = ...
local WeekReview = HSQ:NewModule("WeekReview")
local L, Util = HSQ.L, HSQ.Util

WeekReview.WEEK = 7 * 86400
WeekReview.MAX_BACK = 8        -- weeks one can step back
WeekReview.TOP = 3             -- names in each top list
WeekReview.COMING = 4          -- events in "Coming up"
WeekReview.POST_EVERY = 600    -- seconds between two posts
WeekReview.CHAT_BYTES = 255    -- the game's limit for one chat line
WeekReview.CHAT_LINES = 4      -- lines in one post at most
WeekReview.ENTRY_BYTES = 120   -- one entry of a line at most

---------------------------------------------------------------------------
-- The week
---------------------------------------------------------------------------
-- The window `back` weeks before now: a time t is in it when from < t <= to.
-- back is clamped to 0 .. MAX_BACK (0 = the last seven days).
function WeekReview.Window(now, back)
  back = math.floor(tonumber(back) or 0)
  back = math.max(0, math.min(WeekReview.MAX_BACK, back))
  local to = (tonumber(now) or 0) - back * WeekReview.WEEK
  return to - WeekReview.WEEK, to, back
end

local function inside(t, from, to)
  return type(t) == "number" and t > from and t <= to
end
WeekReview.Inside = inside

---------------------------------------------------------------------------
-- Each section
---------------------------------------------------------------------------
-- Bosses killed in the window, newest first: { { name, enc, zone, t, raid } },
-- and how many raid nights started in it.
function WeekReview.Kills(index, from, to)
  local kills, held = {}, 0
  for _, r in pairs(index or {}) do
    if inside(r.start, from, to) then held = held + 1 end
    for _, b in ipairs(r.bosses or {}) do
      if inside(b.t, from, to) then
        kills[#kills + 1] = { name = b.name, enc = b.enc, zone = r.zone, t = b.t, raid = r.id }
      end
    end
  end
  table.sort(kills, function(a, b)
    if a.t ~= b.t then return a.t > b.t end
    return tostring(a.raid) < tostring(b.raid)
  end)
  return kills, held
end

-- Loot awarded in the window, newest first (history is newest first already;
-- sorted again so any list works).
function WeekReview.Loot(history, from, to)
  local out = {}
  for _, x in ipairs(history or {}) do
    if inside(x.t, from, to) and type(x.to) == "string" then
      out[#out + 1] = { t = x.t, link = x.link, to = x.to }
    end
  end
  table.sort(out, function(a, b) return a.t > b.t end)
  return out
end

-- Who joined and who left in the window, from the roster history, newest first:
-- joined, left = { { name, t } }.
function WeekReview.People(events, from, to)
  local joined, left = {}, {}
  for _, e in ipairs(events or {}) do
    if inside(e.t, from, to) and type(e.n) == "string" then
      if e.k == "join" then joined[#joined + 1] = { name = e.n, t = e.t }
      elseif e.k == "leave" then left[#left + 1] = { name = e.n, t = e.t } end
    end
  end
  local function newest(a, b) if a.t ~= b.t then return a.t > b.t end return a.name < b.name end
  table.sort(joined, newest)
  table.sort(left, newest)
  return joined, left
end

-- The biggest counts first, ties by name; at most `max`, only counts above 0.
local function ranked(counts, max)
  local out = {}
  for name, n in pairs(counts) do if n > 0 then out[#out + 1] = { name = name, n = n } end end
  table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
  for i = #out, (max or WeekReview.TOP) + 1, -1 do out[i] = nil end
  return out
end
WeekReview.Ranked = ranked

-- The week's top contributors, each list { { name, n } }:
--   raids  = raid nights attended (standby counts, as for attendance)
--   kills  = bosses killed while there
--   crowns = Crowns earned (book rows are kept by main already)
-- mainOf folds an alt into its main (the way attendance does); names stay whole.
function WeekReview.Top(index, book, from, to, mainOf, max)
  mainOf = mainOf or function(n) return n end
  local raids, kills, crowns = {}, {}, {}
  for _, r in pairs(index or {}) do
    if inside(r.start, from, to) then
      local here = {}
      for _, s in ipairs(r.snaps or {}) do
        for _, n in ipairs(s.names or {}) do here[mainOf(n)] = true end
        for _, n in ipairs(s.bench or {}) do here[mainOf(n)] = true end
      end
      for n in pairs(here) do raids[n] = (raids[n] or 0) + 1 end
    end
    for _, b in ipairs(r.bosses or {}) do
      if inside(b.t, from, to) then
        local seen = {}
        for _, n in ipairs(b.names or {}) do
          local m = mainOf(n)
          if not seen[m] then seen[m] = true; kills[m] = (kills[m] or 0) + 1 end
        end
      end
    end
  end
  for name, row in pairs(type(book) == "table" and book.rows or {}) do
    local log, sum = row.log, 0
    if type(log) == "table" then
      for i = 1, #log, 5 do
        local t, v = log[i], log[i + 1]
        if type(v) == "number" and v > 0 and inside(t, from, to) then sum = sum + v end
      end
    end
    if sum > 0 then crowns[name] = sum end
  end
  return { raids = ranked(raids, max), kills = ranked(kills, max), crowns = ranked(crowns, max) }
end

-- The next events from now, soonest first, with how many signed up (yes only):
-- { { id, title, when, signed } }.
function WeekReview.Coming(events, signupsOf, now, max)
  local out = {}
  for _, ev in ipairs(events or {}) do
    if type(ev.when) == "number" and ev.when >= now and #out < (max or WeekReview.COMING) then
      local signed = 0
      local ok, list = pcall(signupsOf, ev.id)
      for _, s in pairs(ok and type(list) == "table" and list or {}) do
        if type(s) == "table" and s.status == "yes" then signed = signed + 1 end
      end
      out[#out + 1] = { id = ev.id, title = ev.title, when = ev.when, signed = signed }
    end
  end
  return out
end

---------------------------------------------------------------------------
-- Chat lines
---------------------------------------------------------------------------
-- Cut text to at most `max` bytes without breaking a letter in two.
function WeekReview.Cut(text, max)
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

-- Text safe for chat: an item link becomes its name; no color codes, no other
-- escape sequences, no line breaks.
function WeekReview.Plain(text)
  text = tostring(text or "")
  text = text:gsub("|H.-|h%[?(.-)%]?|h", "%1")
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", ""):gsub("[\r\n]+", " ")
  return text
end

-- One line: the prefix, then the entries joined with "; ". What does not fit
-- in maxBytes is counted at the end ("and 3 more"). No entries: nil.
function WeekReview.Fit(prefix, entries, maxBytes)
  maxBytes = maxBytes or WeekReview.CHAT_BYTES
  if type(entries) ~= "table" or #entries == 0 then return nil end
  prefix = WeekReview.Cut(WeekReview.Plain(prefix), math.floor(maxBytes / 2))
  local items = {}
  for i, e in ipairs(entries) do
    items[i] = WeekReview.Cut(WeekReview.Plain(e), math.min(WeekReview.ENTRY_BYTES, maxBytes))
  end
  local function textOf(n, rest)
    local body = table.concat(items, "; ", 1, n)
    if rest > 0 then
      local tail = string.format(L["and %d more"], rest)
      body = body ~= "" and (body .. "; " .. tail) or tail
    end
    return prefix ~= "" and (prefix .. " " .. body) or body
  end
  local n = #items
  local line = textOf(n, 0)
  while #line > maxBytes and n > 0 do
    n = n - 1
    line = textOf(n, #items - n)
  end
  return WeekReview.Cut(line, maxBytes)
end

local function day(t) return date("%d %b", t) end

-- The lines of a post for a summary (WeekReview:Summary or the same shape):
-- the week in numbers, then the kills, the new members, the top raiders and
-- the loot, as many as fit in maxLines. A week with nothing in it: no lines.
-- Names are plain full names as kept; no color codes, no links.
function WeekReview.ChatLines(s, maxLines, maxBytes)
  maxLines = maxLines or WeekReview.CHAT_LINES
  maxBytes = maxBytes or WeekReview.CHAT_BYTES
  if type(s) ~= "table" then return {} end
  local kills, loot, joined, left = s.kills or {}, s.loot or {}, s.joined or {}, s.left or {}
  local raids = s.raidsHeld or 0
  if #kills + #loot + #joined + #left + raids == 0 then return {} end
  local parts = {
    Util.Plural(#kills, L["1 boss killed"], L["%d bosses killed"]),
    Util.Plural(raids, L["1 raid held"], L["%d raids held"]),
    Util.Plural(#loot, L["1 item awarded"], L["%d items awarded"]),
    Util.Plural(#joined, L["1 new member"], L["%d new members"]),
    Util.Plural(#left, L["1 member left"], L["%d members left"]),
  }
  local head = string.format(L["Our week, %s to %s:"], day(s.from + 1), day(s.to))
  local candidates = { WeekReview.Cut(head .. " " .. table.concat(parts, ", ") .. ".", maxBytes) }

  local entries = {}
  for _, k in ipairs(kills) do
    local name = WeekReview.Plain(k.name or L["Unknown boss"])
    entries[#entries + 1] = k.zone and string.format("%s (%s)", name, WeekReview.Plain(k.zone)) or name
  end
  candidates[#candidates + 1] = WeekReview.Fit(L["Kills:"], entries, maxBytes)

  entries = {}
  for _, p in ipairs(joined) do entries[#entries + 1] = p.name end
  candidates[#candidates + 1] = WeekReview.Fit(L["New members:"], entries, maxBytes)

  entries = {}
  for _, r in ipairs(s.top and s.top.raids or {}) do entries[#entries + 1] = string.format("%s (%d)", r.name, r.n) end
  candidates[#candidates + 1] = WeekReview.Fit(L["Most raids attended:"], entries, maxBytes)

  entries = {}
  for _, x in ipairs(loot) do
    entries[#entries + 1] = string.format(L["%s went to %s"], WeekReview.Plain(x.name or x.link or L["Unknown item"]), x.to)
  end
  candidates[#candidates + 1] = WeekReview.Fit(L["Loot:"], entries, maxBytes)

  local out = {}
  for i = 1, 5 do
    local line = candidates[i]
    if line and #out < maxLines then out[#out + 1] = line end
  end
  return out
end

---------------------------------------------------------------------------
-- Reading the guild (the page calls these)
---------------------------------------------------------------------------
local function safe(fn, ...)
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
  return nil
end

local function mainOf(n)
  local A = HSQ.Alts
  if A and A.MainOf then
    local m = safe(A.MainOf, A, n)
    if type(m) == "string" then return m end
  end
  return n
end

-- An item's name for chat and rows (nil while the game has not told it).
local function itemName(link)
  if type(link) ~= "string" then return nil end
  local shown = link:match("|h%[(.-)%]|h")
  if shown then return shown end
  local Items = HSQ.Items
  local d = Items and Items.Describe and safe(Items.Describe, link)
  return type(d) == "table" and d.name or nil
end

-- Everything the page shows for the week `back` weeks ago:
-- { from, to, back, kills, raidsHeld, loot, joined, left, top, coming }.
function WeekReview:Summary(back, now)
  now = now or Util.Now()
  local from, to
  from, to, back = WeekReview.Window(now, back)
  local R, S, H, C, E = HSQ.Raids, HSQ.Session, HSQ.History, HSQ.Crowns, HSQ.Events
  local index = R and R.Index and safe(R.Index, R) or {}
  local kills, held = WeekReview.Kills(index, from, to)
  local history = S and S.History and HSQ.DB:GuildKey() and safe(S.History, S) or {}
  local loot = WeekReview.Loot(history, from, to)
  for _, x in ipairs(loot) do x.name = itemName(x.link) end
  local joined, left = WeekReview.People(H and H.Events and safe(H.Events, H) or {}, from, to)
  local book = C and C.Book and safe(C.Book, C) or nil
  local top = WeekReview.Top(index, book, from, to, mainOf)
  local coming = {}
  if E and E.Upcoming and E.Signups then
    coming = WeekReview.Coming(safe(E.Upcoming, E) or {}, function(id) return E:Signups(id) end, now)
  end
  return { from = from, to = to, back = back, kills = kills, raidsHeld = held, loot = loot,
    joined = joined, left = left, top = top, coming = coming }
end

---------------------------------------------------------------------------
-- Posting the summary
---------------------------------------------------------------------------
-- Whoever may post news or manage events.
function WeekReview:MayPost()
  local P = HSQ.Permissions
  if not (P and P.Can) then return false end
  return (P:Can("news.post") or P:Can("events.manage")) and true or false
end

-- Seconds until the next post is allowed (0 when it is). Kept on this
-- character, so a reload does not reset it.
function WeekReview:Wait(now)
  local at = HSQ.DB and HSQ.DB.char and HSQ.DB.char.weekPostAt
  if type(at) ~= "number" then return 0 end
  local left = at + self.POST_EVERY - (now or Util.Now())
  return left > 0 and math.ceil(left) or 0
end

-- Post the lines to guild chat (only ever from a button press, after the
-- player confirmed). Returns true, or false and why.
function WeekReview:Post(lines)
  if not self:MayPost() then return false, L["Only members who may post news or manage events can post this."] end
  if type(lines) ~= "table" or #lines == 0 then return false, L["Nothing to post: the week was quiet."] end
  local wait = self:Wait()
  if wait > 0 then return false, string.format(L["Wait %d seconds before posting again."], wait) end
  if HSQ.DB and HSQ.DB.char then HSQ.DB.char.weekPostAt = Util.Now() end
  for i = 1, math.min(#lines, self.CHAT_LINES) do
    Util.SendChat(WeekReview.Cut(WeekReview.Plain(lines[i]), self.CHAT_BYTES), "GUILD")
  end
  return true
end
