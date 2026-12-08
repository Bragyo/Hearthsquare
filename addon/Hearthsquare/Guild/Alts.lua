-- Mains and alts. A character says "my main is X"; it counts when X also lists
-- that character as an alt (both sides agree), or an officer confirms it.
-- Points, attendance and loot then follow the main.
--
-- Characters on the same game account are linked for you: Hearthsquare's saved
-- data is shared by every character on the account, so each one that logs in is
-- remembered there, and both sides of the agreement are written automatically
-- (the main lists the others, the others name the main). A player can still set
-- a main or alts by hand, for a main played on another account or computer.
local _, HSQ = ...
local Alts = HSQ:NewModule("Alts")
local Ledger, Util = HSQ.Ledger, HSQ.Util

Alts.MAX = 20 -- alts one main can list
Alts.GONE_GRACE = 86400 -- a character missing from the roster is forgotten after a day, not at once

HSQ.Settings:Define({
  key = "autoLinkAlts", category = "general", default = true,
  label = "Link my characters automatically",
  help = "Your characters on this account that are in the guild are linked as main and alts automatically. The first one you log in on is the main until you pick another on your member card.",
})

local function isName(s) return type(s) == "string" and #s >= 2 and #s <= Util.NAME_MAX end

Ledger:RegisterKind("main", {
  right = "self",
  validate = function(d, author) return type(d) == "table" and d.name == author and (d.main == nil or isName(d.main)) end,
})
Ledger:RegisterKind("alts", {
  right = "self",
  validate = function(d, author)
    if type(d) ~= "table" or d.name ~= author or type(d.alts) ~= "table" then return false end
    for _, n in ipairs(d.alts) do if not isName(n) then return false end end
    return #d.alts <= Alts.MAX
  end,
})
Ledger:RegisterKind("altok", {
  right = "members.manage",
  validate = function(d) return type(d) == "table" and isName(d.alt) and (d.main == nil or isName(d.main)) end,
})

-- Build the alt -> main map (cached per ledger version).
function Alts:Map()
  if self.cacheVersion == Ledger.version and self.cache then return self.cache end
  local declared, lists, confirmed = {}, {}, {}
  for name, e in pairs(Ledger:Latest("main", "name")) do declared[name] = e.d.main end
  for name, e in pairs(Ledger:Latest("alts", "name")) do
    local set = {}
    for _, a in ipairs(e.d.alts) do set[a] = true end
    lists[name] = set
  end
  for alt, e in pairs(Ledger:Latest("altok", "alt")) do confirmed[alt] = e.d.main or false end
  local map = {}
  for alt, main in pairs(declared) do
    if main and main ~= alt and ((lists[main] and lists[main][alt]) or confirmed[alt] == main) then map[alt] = main end
  end
  for alt, main in pairs(confirmed) do
    if main and main ~= alt then map[alt] = main elseif main == false then map[alt] = nil end
  end
  -- No chains: an alt's main is never itself an alt. When a main is somebody
  -- else's alt in turn, their own alts follow to the top only if that player
  -- agreed to them as well (lists them, or an officer confirmed it). Otherwise
  -- they stand alone: nobody's points are shared with a character they never
  -- agreed to. Worked out from the direct links, so every client gets the same
  -- answer whatever order the records are read in.
  local direct = map
  map = {}
  for alt, main in pairs(direct) do
    local top, steps = main, 0
    while direct[top] and steps < 8 do top, steps = direct[top], steps + 1 end
    if direct[top] or top == alt then
      top = nil -- a ring of characters naming each other: no link
    elseif top ~= main and not ((lists[top] and lists[top][alt]) or confirmed[alt] == top) then
      top = nil
    end
    map[alt] = top
  end
  self.cache, self.cacheVersion = map, Ledger.version
  return map
end

function Alts:MainOf(name)
  return self:Map()[name] or name
end

function Alts:AltsOf(main)
  local out = {}
  for alt, m in pairs(self:Map()) do if m == main then out[#out + 1] = alt end end
  table.sort(out)
  return out
end

function Alts:IsAlt(name) return self:Map()[name] ~= nil end

-- My side of the link.
function Alts:SetMyMain(main)
  return Ledger:Add("main", { name = HSQ.Members.me, main = (main and main ~= "") and main or nil })
end

function Alts:SetMyAlts(list)
  return Ledger:Add("alts", { name = HSQ.Members.me, alts = list })
end

-- Officer confirmation (main = nil to unlink).
function Alts:Confirm(alt, main)
  return Ledger:Add("altok", { alt = alt, main = main })
end

---------------------------------------------------------------------------
-- Same-account linking
---------------------------------------------------------------------------
-- What I have declared myself: my main (or nil), and my list of alts.
function Alts:Declared()
  local me = HSQ.Members.me
  local m = Ledger:Latest("main", "name")[me]
  local a = Ledger:Latest("alts", "name")[me]
  return m and m.d.main or nil, a and a.d.alts or {}
end

-- My characters in this guild that this account has logged in on (sorted),
-- and the one that is the account's main.
function Alts:AccountChars()
  local acct, guild = HSQ.DB:Account(), HSQ.DB:GuildKey()
  if not acct or not guild then return {}, nil end
  local out = {}
  for n in pairs(acct.chars and acct.chars[guild] or {}) do out[#out + 1] = n end
  table.sort(out)
  return out, acct.main and acct.main[guild] or nil
end

-- A main I named that hasn't listed me back yet (nil when linked or none).
function Alts:PendingMain(name)
  local e = Ledger:Latest("main", "name")[name]
  local main = e and e.d.main
  if main and main ~= name and self:Map()[name] ~= main then return main end
  return nil
end

-- Remember this character on the account and write my side of the link.
-- Returns true when a record was written.
function Alts:AutoLink()
  local acct, guild, me = HSQ.DB:Account(), HSQ.DB:GuildKey(), HSQ.Members.me
  if not acct or not guild or not me then return false end
  acct.chars, acct.main, acct.manual = acct.chars or {}, acct.main or {}, acct.manual or {}
  local chars = acct.chars[guild] or {}
  acct.chars[guild] = chars
  -- Saved before surnames were kept: this character under its first name
  -- alone. It moves to the full name (the first of my characters with that
  -- first name to log in takes it; they are all mine).
  local first = Util.FirstName(me)
  if first ~= me and not HSQ.Members:Has(first) then
    if chars[first] then chars[me] = chars[me] or chars[first]; chars[first] = nil end
    if acct.main[guild] == first then acct.main[guild] = me end
    local manual = acct.manual[guild]
    if manual and manual[first] then manual[me] = manual[me] or manual[first]; manual[first] = nil end
  end
  -- a character marked "not mine" on this computer stays off the account's list
  if acct.manual[guild] and acct.manual[guild][me] and not chars[me] then return false end
  chars[me] = chars[me] or Util.Now()
  -- forget characters that left the guild: only once the roster is known, and
  -- only when they have been missing for a day (one short roster must not
  -- unlink a main: the records written below are permanent)
  if (HSQ.Members.count or 0) > 1 then
    acct.missing = acct.missing or {}
    local missing = acct.missing[guild] or {}
    acct.missing[guild] = missing
    local now = Util.Now()
    for n in pairs(chars) do
      if n == me or HSQ.Members:Has(n) then
        missing[n] = nil
      else
        missing[n] = missing[n] or now
        if now - missing[n] >= Alts.GONE_GRACE then chars[n], missing[n] = nil, nil end
      end
    end
    for n in pairs(missing) do if not chars[n] then missing[n] = nil end end
  end
  local main = acct.main[guild]
  if not main or not chars[main] then
    -- the character seen first is the main until the player picks another
    main = nil
    for n, t in pairs(chars) do
      if not main or t < chars[main] or (t == chars[main] and n < main) then main = n end
    end
    acct.main[guild] = main
  end
  if not HSQ.Settings:Get("autoLinkAlts") then return false end
  if acct.manual[guild] and acct.manual[guild][me] then return false end -- linked by hand: leave it
  local declaredMain, declaredAlts = self:Declared()
  local changed = false
  if main == me then
    local set, list = {}, {}
    for _, n in ipairs(declaredAlts) do if not set[n] then set[n] = true; list[#list + 1] = n end end
    local before = #list
    for n in pairs(chars) do if n ~= me and not set[n] then set[n] = true; list[#list + 1] = n end end
    if #list > before and #list <= Alts.MAX then
      table.sort(list)
      changed = self:SetMyAlts(list) and true or changed
    end
    if declaredMain then changed = self:SetMyMain(nil) and true or changed end
  elseif declaredMain ~= main then
    -- my half; the link is complete once the main has logged in and listed me
    changed = self:SetMyMain(main) and true or changed
  end
  return changed
end

-- The player's own choice (member card). name = nil or "" means "this character
-- is my main". One of my account's characters becomes the account's main; any
-- other name is a hand-made link, which needs that player to list me back.
-- Returns "account" or "manual".
function Alts:ChooseMain(name)
  local acct, guild, me = HSQ.DB:Account(), HSQ.DB:GuildKey(), HSQ.Members.me
  if name == "" or name == me then name = nil end
  if not acct or not guild then self:SetMyMain(name); return "manual" end
  self:AutoLink() -- makes sure this character is on the account's list
  acct.manual[guild] = acct.manual[guild] or {}
  local chars = acct.chars[guild] or {}
  if name == nil or chars[name] then
    acct.main[guild] = name or me
    acct.manual[guild][me] = nil
    if not self:AutoLink() and not HSQ.Settings:Get("autoLinkAlts") then self:SetMyMain(name) end
    return "account"
  end
  acct.manual[guild][me] = true
  self:SetMyMain(name)
  return "manual"
end

-- "Not mine": a character on this computer that belongs to someone else (a
-- shared computer or a copied settings folder). It leaves my list and is never
-- linked to my characters again; its own links are left for its owner to set.
function Alts:NotMine(name)
  local acct, guild = HSQ.DB:Account(), HSQ.DB:GuildKey()
  if not acct or not guild or not name or name == HSQ.Members.me then return false end
  acct.chars, acct.main, acct.manual = acct.chars or {}, acct.main or {}, acct.manual or {}
  acct.manual[guild] = acct.manual[guild] or {}
  acct.manual[guild][name] = true -- that character no longer links itself by account
  if acct.chars[guild] then acct.chars[guild][name] = nil end
  if acct.main[guild] == name then acct.main[guild] = nil end
  -- take it off my own list of alts, and stop naming it as my main
  local declaredMain, declaredAlts = self:Declared()
  local keep = {}
  for _, n in ipairs(declaredAlts) do if n ~= name then keep[#keep + 1] = n end end
  if #keep ~= #declaredAlts then self:SetMyAlts(keep) end
  if declaredMain == name then self:SetMyMain(nil) end
  self:AutoLink()
  return true
end

---------------------------------------------------------------------------
-- Claims, and the officers' answer
---------------------------------------------------------------------------
-- A character that names a main which has not listed it back has made a claim.
-- An officer with "Manage members" settles it with the existing "altok" record:
-- confirm (main = the name) or refuse (main left out). No new record kind.

-- Does record a come after record b? (The ledger's own reading order.)
local function later(a, b)
  if a.t ~= b.t then return a.t > b.t end
  if a.c ~= b.c then return a.c > b.c end
  return a.s > b.s
end

-- name -> { state, main } for every character with a link or a claim (cached
-- per ledger version, like the map).
function Alts:States()
  if self.statesVersion == Ledger.version and self.states then return self.states end
  local map, out = self:Map(), {}
  local oks = Ledger:Latest("altok", "alt")
  for alt, main in pairs(map) do
    local ok = oks[alt]
    out[alt] = { (ok and ok.d.main) and "confirmed" or "agreed", main }
  end
  for name, e in pairs(Ledger:Latest("main", "name")) do
    local claim = e.d.main
    if not out[name] and claim and claim ~= name then
      local ok = oks[name]
      -- a refusal stands until the character claims again
      local refused = ok and ok.d.main == nil and later(ok, e)
      out[name] = { refused and "refused" or "claimed", claim }
    end
  end
  self.states, self.statesVersion = out, Ledger.version
  return out
end

-- How a character's link stands. Returns the state and the main it is about:
--   "confirmed"  an officer confirmed it
--   "agreed"     both characters named each other
--   "claimed"    it names a main that has not agreed, and no officer has answered yet
--   "refused"    an officer refused the claim
--   nil          no link and no claim
function Alts:LinkState(name)
  local s = self:States()[name]
  if s then return s[1], s[2] end
  return nil
end

-- The main a character claims without anyone agreeing yet (nil otherwise).
-- Only between two characters that are in the guild now.
function Alts:ClaimOf(name)
  local s = self:States()[name]
  local M = HSQ.Members
  if s and s[1] == "claimed" and M:Has(name) and M:Has(s[2]) then return s[2] end
  return nil
end

-- The claims waiting for an officer, oldest first: { { alt, main, t } }.
function Alts:Claims()
  local out = {}
  local mains = Ledger:Latest("main", "name")
  for name in pairs(self:States()) do
    local main = self:ClaimOf(name)
    if main then out[#out + 1] = { alt = name, main = main, t = mains[name] and mains[name].t or 0 } end
  end
  table.sort(out, function(a, b)
    if a.t ~= b.t then return a.t < b.t end
    return a.alt < b.alt
  end)
  return out
end

-- May I settle a link between these two? An officer with the right, and never
-- for the officer's own characters (another officer does that).
-- Returns true, or false and "right" or "own".
function Alts:CanSettle(alt, main)
  if not HSQ.Permissions:Can("members.manage") then return false, "right" end
  local me = HSQ.Members.me
  local mine = self:MainOf(me)
  for _, n in ipairs({ alt, main }) do
    if n and (n == me or n == mine or self:MainOf(n) == mine) then return false, "own" end
  end
  return true
end

-- The officers' answer. main = a name: "alt is an alt of main" (this is also
-- how an officer sets a link for a member). main = nil: refuse or unlink.
-- Both characters have to be in the guild. Returns the record, or nil and why
-- ("right", "own", "unknown", "same").
function Alts:Settle(alt, main)
  local M = HSQ.Members
  if main == "" then main = nil end
  if not isName(alt) or not M:Has(alt) or (main ~= nil and (not isName(main) or not M:Has(main))) then return nil, "unknown" end
  if alt == main then return nil, "same" end
  local ok, why = self:CanSettle(alt, main)
  if not ok then return nil, why end
  return self:Confirm(alt, main)
end

---------------------------------------------------------------------------
-- The roster, one row per player ("Group alts")
---------------------------------------------------------------------------
-- How many players the guild has: its characters, less the alts whose main is
-- in the guild too.
function Alts:Players()
  local M = HSQ.Members
  local map, players, characters = self:Map(), 0, 0
  for name in pairs(M.byName) do
    characters = characters + 1
    local main = map[name]
    if not (main and M.byName[main]) then players = players + 1 end
  end
  return players, characters
end

-- Fold a list of character rows into one row per player. Nothing here reads the
-- game or the saved data: the page hands over the rows and paints the result.
--   rows: one per character in the roster, each
--     who      full name                 main    its main (counts when that one has a row too)
--     match    passes the page's filters hit     found by the search or the class filter
--     on       online (and not private)  zone    where, when online
--     lvl      level                     gear    item level, or nil
--     seen     last seen (a time), or nil
--     presence the presence word, and the sort keys s_name, s_rank, s_level,
--     s_class, s_seen, s_presence, s_ilvl (smaller sorts first)
--   opt: sort = "s_name" (a sort key), open = { [main] = true } (unfolded by hand),
--     headIndent, altIndent (pixels)
-- A player shows when any of their characters matches. The player's row is a
-- copy of the main's with .total = { count, online, onlineAs, zone, level,
-- gear, seen } and .fold ("open" or "closed") when there are alts. Unfolded by
-- hand: every alt follows, by name. Otherwise only the alts that were found
-- (.hit), so a search for an alt shows it under its main.
-- Returns the rows to show, the number of players and of their characters.
function Alts.FoldRows(rows, opt)
  opt = opt or {}
  local sortKey = opt.sort or "s_name"
  local open = opt.open or {}
  local byName = {}
  for _, r in ipairs(rows) do byName[r.who] = r end
  local groups, order = {}, {}
  for _, r in ipairs(rows) do
    local head = (r.main and r.main ~= r.who and byName[r.main]) and r.main or r.who
    local g = groups[head]
    if not g then
      g = { head = byName[head], alts = {} }
      groups[head] = g
      order[#order + 1] = g
    end
    if r.who ~= head then g.alts[#g.alts + 1] = r end
  end
  local heads, characters = {}, 0
  for _, g in ipairs(order) do
    local h = g.head
    table.sort(g.alts, function(a, b) return a.s_name < b.s_name end)
    local shown = h.match and true or false
    for _, a in ipairs(g.alts) do if a.match then shown = true end end
    if shown then
      local row = {}
      for k, v in pairs(h) do row[k] = v end
      local t = { count = #g.alts, online = h.on and true or false, onlineAs = h.on and h.who or nil,
        zone = h.on and h.zone or nil, level = h.lvl, gear = h.gear, seen = h.seen }
      for _, a in ipairs(g.alts) do
        if a.on and not t.online then t.online, t.onlineAs, t.zone = true, a.who, a.zone end
        if a.lvl and (not t.level or a.lvl > t.level) then t.level = a.lvl end
        if a.gear and (not t.gear or a.gear > t.gear) then t.gear = a.gear end
        if a.seen and (not t.seen or a.seen > t.seen) then t.seen = a.seen end
        for _, key in ipairs({ "s_level", "s_seen", "s_ilvl" }) do
          if a[key] ~= nil and (row[key] == nil or a[key] < row[key]) then row[key] = a[key] end
        end
        if a.s_presence ~= nil and (row.s_presence == nil or a.s_presence < row.s_presence) then
          row.s_presence, row.presence = a.s_presence, a.presence
        end
      end
      row.total, row.indent, row.alt = t, opt.headIndent, nil
      if #g.alts > 0 then row.fold = open[h.who] and "open" or "closed" end
      g.row = row
      heads[#heads + 1] = g
      characters = characters + 1 + #g.alts
    end
  end
  table.sort(heads, function(a, b)
    local x, y = a.row, b.row
    if x[sortKey] ~= y[sortKey] then
      if x[sortKey] == nil then return false end
      if y[sortKey] == nil then return true end
      return x[sortKey] < y[sortKey]
    end
    return x.s_name < y.s_name
  end)
  local out = {}
  for _, g in ipairs(heads) do
    out[#out + 1] = g.row
    local all = open[g.head.who]
    for _, a in ipairs(g.alts) do
      if all or a.hit then
        local row = {}
        for k, v in pairs(a) do row[k] = v end
        row.indent, row.alt = opt.altIndent or 16, true
        out[#out + 1] = row
      end
    end
  end
  return out, #heads, characters
end

function Alts:OnEnable()
  -- claims are among the things waiting for officers (the Hub counts them; the
  -- Officers' Quarters has a card for them)
  HSQ.OfficerQueue = HSQ.OfficerQueue or {}
  table.insert(HSQ.OfficerQueue, function()
    if not HSQ.Permissions:Can("members.manage") then return nil end
    local items = {}
    for _, c in ipairs(Alts:Claims()) do items[#items + 1] = string.format(HSQ.L["%s: alt of %s?"], c.alt, c.main) end
    return HSQ.L["Alt claims"], items
  end)
  -- once per login, after the roster has arrived
  local done = false
  HSQ:On("ROSTER_UPDATED", function()
    if done or not HSQ.DB:GuildKey() then return end
    done = true
    C_Timer.After(5, function() Alts:AutoLink() end)
  end)
end

-- Fold a name -> value table onto mains (for points and attendance).
function Alts:ByMain(tbl)
  local out = {}
  for name, v in pairs(tbl) do
    local m = self:MainOf(name)
    out[m] = out[m] or v
  end
  return out
end
