-- Search everything (NEXT-PLAN item 12): one box in the main window's title
-- bar finds members, pages (sections and their tabs), settings, items and help.
-- This file holds the pure parts the tests reach: the folding of text, the
-- matching and ranking, the per kind sources, the caps and the grouping, and
-- what choosing a result opens. The box and its list are in UI/SearchBox.lua.
--
--   HSQ.Search:Find(text)      -> { groups = { { kind, label, rows } }, rows = { flat, in order }, total }
--   HSQ.Search:Open(row)       opens what a row names
--   HSQ.Search:Prepare()       forget the cached pages, settings and help (the box calls it on focus)
--   HSQ.Search:IndexItems(fn)  read the item names once, in slices; fn() runs when done
--
-- Nothing here sends a message, saves guild data or reads more of another
-- player than the roster shows.
local _, HSQ = ...
local Search = HSQ:NewModule("Search")
local L, Util = HSQ.L, HSQ.Util

Search.MIN_CHARS = 2   -- the list opens from two letters
Search.PER_GROUP = 5   -- at most this many results of one kind
Search.TOTAL = 14      -- and this many in all
Search.ITEM_SLICE = 400 -- item names read per step of the sliced index
Search.KINDS = { "member", "page", "setting", "item", "help" } -- the order of the groups on a tie

-- The small header over each group.
function Search.GroupLabel(kind)
  if kind == "member" then return L["Members"] end
  if kind == "page" then return L["Pages"] end
  if kind == "setting" then return L["Settings"] end
  if kind == "item" then return L["Items"] end
  return L["Help"]
end

---------------------------------------------------------------------------
-- Folding and scoring
---------------------------------------------------------------------------
-- Text made ready for comparing: lower case (accents and Cyrillic too, through
-- Util.Lower), a hyphen read as a space (names are written "Neo-Andersons" in
-- links), runs of spaces made one. For comparing only, never for showing.
function Search.Fold(s)
  if type(s) ~= "string" or Util.IsSecret(s) then return "" end
  s = Util.Lower(s)
  s = s:gsub("%-", " "):gsub("%s+", " ")
  return (s:gsub("^ ", ""):gsub(" $", ""))
end
local fold = Search.Fold

-- How well folded text matches a folded query, or nil when it does not:
--   100 the whole text, 80 the text starts with it, 60 a word inside starts with it,
--   40 it is somewhere inside, 30 every word of the query is somewhere inside.
function Search.Score(hay, q)
  if type(hay) ~= "string" or hay == "" or type(q) ~= "string" or q == "" then return nil end
  local at = hay:find(q, 1, true)
  if at == 1 then return #hay == #q and 100 or 80 end
  if at then
    while at do
      if hay:sub(at - 1, at - 1):find("[%s%p]") then return 60 end
      at = hay:find(q, at + 1, true)
    end
    return 40
  end
  if not q:find(" ", 1, true) then return nil end
  for word in q:gmatch("[^ ]+") do
    if not hay:find(word, 1, true) then return nil end
  end
  return 30
end
local score = Search.Score

-- A title match first; a match in the second text (a hint, a help text) ranks lower.
local function best(title, extra, q)
  local s = score(title, q)
  local x = extra and score(extra, q)
  if x then x = math.max(5, x - 35) end
  if s and x then return math.max(s, x) end
  return s or x
end
Search.Best = best

-- Does (s1, t1) come before (s2, t2)? Higher score, then the shorter title, then A to Z.
local function before(s1, t1, s2, t2)
  if s1 ~= s2 then return s1 > s2 end
  if #t1 ~= #t2 then return #t1 < #t2 end
  return t1 < t2
end

-- Keep the n best in `top` (sorted), without making a table for every candidate.
local function offer(top, n, s, title, ref)
  local len = #top
  if len >= n and not before(s, title, top[len].score, top[len].title) then return end
  local pos = len + 1
  while pos > 1 and before(s, title, top[pos - 1].score, top[pos - 1].title) do pos = pos - 1 end
  table.insert(top, pos, { score = s, title = title, ref = ref })
  if #top > n then top[#top] = nil end
end
Search.Offer = offer

---------------------------------------------------------------------------
-- Sources
---------------------------------------------------------------------------
local MW = function() return HSQ.MainWindow end

-- The feature a page belongs to, when it is switched off (the result says "Off").
local function offFeature(section, tab)
  local F = HSQ.Features
  if not (F and F.Page) then return nil end
  local ok, def = pcall(F.Page, F, section, tab)
  if ok and def then return def end
  if tab ~= nil then
    ok, def = pcall(F.Page, F, section)
    if ok and def then return def end
  end
  return nil
end

local function sectionIcon(s)
  local mw = MW()
  if mw and mw.parts and HSQ.Skin then return HSQ.Skin:IconPath(mw.SECTION_ICONS[s.id] or "") or s.icon end
  return s.icon
end

-- Every section and tab of the main window the player may open, and the Loot Atlas.
-- Tabs come from the help entries ("section.tab", "section.tab.subtab"), which
-- name every tab with a title: no page needs to be built to know them.
function Search:PageEntries()
  if self.pages then return self.pages end
  local out, mw, Help = {}, MW(), HSQ.Help
  local visible = (mw and mw.VisibleSections) and mw:VisibleSections() or {}
  local hints = mw and mw.NAV_HINTS or {}
  local byId = {}
  for _, s in ipairs(visible) do
    byId[s.id] = s
    local title = L[s.label]
    local hint = hints[s.id] and L[hints[s.id]] or nil
    local line = L[s.line or ""] or ""
    out[#out + 1] = { kind = "page", key = s.id, section = s.id, title = title, line = hint or line,
      icon = sectionIcon(s), fold = fold(title), extra = fold((hint or "") .. " " .. line), off = offFeature(s.id) ~= nil }
  end
  local keys = {}
  for key in pairs(Help and Help.entries or {}) do keys[#keys + 1] = key end
  table.sort(keys)
  for _, key in ipairs(keys) do
    local section, tab, sub = key:match("^([^%.]+)%.([^%.]+)%.?(.*)$")
    local s = section and byId[section]
    local e = Help.entries[key]
    if s and e and type(e.title) == "string" then
      local where = L[s.label]
      if sub ~= "" then
        local parent = Help.entries[section .. "." .. tab]
        where = where .. ", " .. (parent and parent.title or tab)
      end
      out[#out + 1] = { kind = "page", key = key, section = section, title = e.title, line = where,
        icon = sectionIcon(s), fold = fold(e.title), extra = fold(where), off = offFeature(section, tab) ~= nil }
    end
  end
  -- the Loot Atlas is a window of its own
  if HSQ.LootBrowser then
    local title = L["Loot Atlas"]
    local line = L["Every dungeon and raid, and what drops there"]
    out[#out + 1] = { kind = "page", key = "atlas", atlas = true, title = title, line = line,
      icon = "Interface\\Icons\\INV_Misc_Book_09", fold = fold(title), extra = fold(line), off = offFeature("loot") ~= nil }
  end
  self.pages = out
  return out
end

-- Every setting the Settings page shows, by its name and its help text.
function Search:SettingEntries()
  if self.settings then return self.settings end
  local out, S = {}, HSQ.Settings
  for _, cat in ipairs(S and S:Categories() or {}) do
    local where = L[cat.label]
    for _, d in ipairs(S:List(cat.id)) do
      local title = L[d.label]
      out[#out + 1] = { kind = "setting", key = d.key, category = cat.id, title = title, line = where,
        icon = HSQ.Skin and HSQ.Skin:IconPath("gear") or "Interface\\Icons\\INV_Misc_Gear_01",
        fold = fold(title), extra = fold(L[d.help]) }
    end
  end
  self.settings = out
  return out
end

-- The help entries of the pages the player may open.
function Search:HelpEntries()
  if self.helps then return self.helps end
  local out, mw, Help = {}, MW(), HSQ.Help
  local open = {}
  for _, s in ipairs((mw and mw.VisibleSections) and mw:VisibleSections() or {}) do open[s.id] = s end
  local keys = {}
  for key in pairs(Help and Help.entries or {}) do keys[#keys + 1] = key end
  table.sort(keys)
  for _, key in ipairs(keys) do
    local e = Help.entries[key]
    local s = open[key:match("^([^%.]+)") or ""]
    if s and type(e.title) == "string" then
      local purpose = type(e.purpose) == "string" and e.purpose or ""
      out[#out + 1] = { kind = "help", key = key, title = e.title, line = purpose,
        icon = HSQ.Skin and HSQ.Skin:IconPath("help") or "Interface\\Icons\\INV_Misc_QuestionMark",
        fold = fold(e.title), extra = fold(purpose) }
    end
  end
  self.helps = out
  return out
end

-- Folded full names of members, made once per name.
local memberFold = {}

local function memberEntry(m)
  local class = m.class
  local names = _G.LOCALIZED_CLASS_NAMES_MALE
  local className = class and names and names[class] or class
  local parts = {}
  if type(className) == "string" and className ~= "" then parts[#parts + 1] = className end
  if type(m.rankName) == "string" and m.rankName ~= "" and not Util.IsSecret(m.rankName) then parts[#parts + 1] = m.rankName end
  return { kind = "member", key = m.name, member = m.name, title = m.name, line = table.concat(parts, ", "),
    class = class, online = m.online }
end

local function findMembers(q, n)
  local top = {}
  local M = HSQ.Members
  for name, m in pairs(M and M.byName or {}) do
    if type(name) == "string" then
      local f = memberFold[name]
      if not f then f = fold(name); memberFold[name] = f end
      local s = score(f, q)
      if s then
        if m.online then s = s + 1 end -- the same match: who is online first
        offer(top, n, s, name, m)
      end
    end
  end
  for i, t in ipairs(top) do
    local e = memberEntry(t.ref)
    e.score = t.score
    top[i] = e
  end
  return top
end

local function findIn(list, q, n)
  local top = {}
  for _, e in ipairs(list) do
    local s = best(e.fold, e.extra, q)
    if s then offer(top, n, s, e.title, e) end
  end
  for i, t in ipairs(top) do
    local e = {}
    for k, v in pairs(t.ref) do e[k] = v end
    e.score = t.score
    top[i] = e
  end
  return top
end

---------------------------------------------------------------------------
-- Items: every item the Loot Atlas knows and the bundled item catalog, read
-- once (in slices through HSQ.Work) and then searched by folded name.
---------------------------------------------------------------------------
-- items = { ids = {}, folds = {}, n, pending = { ids with no name yet }, at }
function Search:ItemsReady() return self.items ~= nil and self.items.done == true end

local function itemName(id)
  local Items = HSQ.Items
  if not (Items and Items.Known) then return nil end
  local ok, name = pcall(Items.Known, id, true)
  if ok and type(name) == "string" and name ~= "" and not Util.IsSecret(name) then return name end
  return nil
end

local function junk(name)
  local Atlas = HSQ.Atlas
  return Atlas and Atlas.IsJunk and Atlas.IsJunk(name) or false
end

-- The ids to read: the Atlas's own (the Loot Data add-on and what was seen) and the catalog's.
local function itemIds()
  local ids, seen = {}, {}
  local Atlas = HSQ.Atlas
  if Atlas then
    local ok, idx = pcall(Atlas.Index, Atlas)
    if ok and type(idx) == "table" then
      local fromAtlas = {}
      for id in pairs(idx.places or {}) do fromAtlas[#fromAtlas + 1] = id end
      table.sort(fromAtlas)
      for _, id in ipairs(fromAtlas) do if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    end
    local ok2, cat = pcall(Atlas.CatalogIds, Atlas)
    if ok2 and type(cat) == "table" then
      for _, id in ipairs(cat) do if not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    end
  end
  return ids
end

-- Read the names, a slice at a time. Called again later, it only retries the
-- ids that had no name yet (the game may have told us since). onDone runs when done.
Search.RETRY_AFTER = 30 -- seconds before names still missing are looked for again
function Search:IndexItems(onDone)
  local items = self.items
  if items and not items.done then
    if onDone then items.waiting[#items.waiting + 1] = onDone end
    return false
  end
  local todo
  if items then
    if #items.pending == 0 or (GetTime() - (items.at or 0)) < self.RETRY_AFTER then
      if onDone then onDone() end
      return true
    end
    todo, items.pending = items.pending, {}
  else
    items = { ids = {}, folds = {}, names = {}, n = 0, pending = {}, waiting = {} }
    self.items = items
    todo = itemIds()
    -- names ask the game in the background, as the Atlas's own search does
    local Atlas = HSQ.Atlas
    if Atlas and Atlas.WarmNames then pcall(Atlas.WarmNames, Atlas) end
  end
  items.done = false
  if onDone then items.waiting[#items.waiting + 1] = onDone end
  local pos = 1
  local function step()
    local stop = math.min(#todo, pos + self.ITEM_SLICE - 1)
    for i = pos, stop do
      local id = todo[i]
      local name = itemName(id)
      if name then
        if not junk(name) then
          local n = items.n + 1
          items.n, items.ids[n], items.folds[n], items.names[n] = n, id, fold(name), name
        end
      else
        items.pending[#items.pending + 1] = id
      end
    end
    pos = stop + 1
    return pos > #todo
  end
  local function finish()
    items.done, items.at = true, GetTime()
    self.lastItemQ, self.lastItemHits = nil, nil -- the narrowing below starts again
    local waiting = items.waiting
    items.waiting = {}
    for _, fn in ipairs(waiting) do HSQ.SafeCall(fn) end
  end
  local Work = HSQ.Work
  if Work and Work.Run then
    Work:Run("search-items", step, { onDone = finish, progress = function() return #todo > 0 and (pos - 1) / #todo or 1 end })
  else
    while not step() do end
    finish()
  end
  return items.done
end

-- Item hits for a folded query. Typing on (a query that starts with the last
-- one) only looks through the last query's hits, so a key press stays cheap.
local function findItems(self, q, n)
  local items = self.items
  if not (items and items.done) then return {} end
  local hits, from = {}, nil
  local last = self.lastItemQ
  if last and #q >= #last and q:sub(1, #last) == last then from = self.lastItemHits end
  local folds = items.folds
  local top = {}
  local function try(i)
    local s = score(folds[i], q)
    if s then
      hits[#hits + 1] = i
      offer(top, n, s, items.names[i], i)
    end
  end
  if from then
    for _, i in ipairs(from) do try(i) end
  else
    for i = 1, items.n do try(i) end
  end
  self.lastItemQ, self.lastItemHits = q, hits
  local Atlas = HSQ.Atlas
  for k, t in ipairs(top) do
    local id = items.ids[t.ref]
    local line
    if Atlas and Atlas.SourceOf then
      local ok, inst, boss = pcall(Atlas.SourceOf, Atlas, id)
      if ok and inst then
        local place = Atlas.DisplayName and Atlas:DisplayName(inst) or inst
        line = (boss and boss ~= Atlas.OTHER) and (boss .. ", " .. place) or place
      end
    end
    top[k] = { kind = "item", key = id, id = id, title = items.names[t.ref], line = line or L["not seen in a dungeon yet"],
      score = t.score }
  end
  return top
end

---------------------------------------------------------------------------
-- Finding
---------------------------------------------------------------------------
function Search:Prepare()
  self.pages, self.settings, self.helps = nil, nil, nil
end

-- Long enough to search? (letters, not bytes: Cyrillic is two bytes a letter)
function Search.Enough(text)
  return Util.Chars(fold(text)) >= Search.MIN_CHARS
end

-- Share the room: each group in turn gets one more row, up to PER_GROUP each
-- and TOTAL in all, so one kind can never crowd out the others.
function Search.Cap(groups, per, total)
  per, total = per or Search.PER_GROUP, total or Search.TOTAL
  local take, used, more = {}, 0, true
  for i = 1, #groups do take[i] = 0 end
  while more and used < total do
    more = false
    for i, g in ipairs(groups) do
      if used < total and take[i] < per and take[i] < #g.rows then
        take[i], used, more = take[i] + 1, used + 1, true
      end
    end
  end
  for i, g in ipairs(groups) do
    for k = #g.rows, take[i] + 1, -1 do g.rows[k] = nil end
  end
  return groups
end

-- Everything that matches `text`, grouped and capped. The group with the best
-- match comes first (the fixed order of KINDS on a tie); inside a group, the best first.
function Search:Find(text)
  local q = fold(text)
  local out = { groups = {}, rows = {}, total = 0, query = q }
  if not Search.Enough(text) then return out end
  local per = self.PER_GROUP
  local found = {
    member = findMembers(q, per),
    page = findIn(self:PageEntries(), q, per),
    setting = findIn(self:SettingEntries(), q, per),
    item = findItems(self, q, per),
    help = findIn(self:HelpEntries(), q, per),
  }
  -- a help entry for a page already found as a page adds nothing
  local pageKeys = {}
  for _, r in ipairs(found.page) do pageKeys[r.key] = true end
  local helps = {}
  for _, r in ipairs(found.help) do if not pageKeys[r.key] then helps[#helps + 1] = r end end
  found.help = helps
  local groups = {}
  for order, kind in ipairs(self.KINDS) do
    local rows = found[kind]
    if #rows > 0 then groups[#groups + 1] = { kind = kind, label = Search.GroupLabel(kind), rows = rows, order = order, top = rows[1].score } end
  end
  table.sort(groups, function(a, b)
    if a.top ~= b.top then return a.top > b.top end
    return a.order < b.order
  end)
  Search.Cap(groups, per, self.TOTAL)
  for _, g in ipairs(groups) do
    for _, r in ipairs(g.rows) do out.rows[#out.rows + 1] = r end
  end
  out.groups, out.total = groups, #out.rows
  out.itemsPending = not self:ItemsReady()
  return out
end

---------------------------------------------------------------------------
-- Opening a result
---------------------------------------------------------------------------
-- The Loot Atlas on an item: at the place it drops (its boss picked and the
-- item chosen) when it is known to drop somewhere; else every item in the game,
-- searched by its name.
function Search.OpenItem(id, name)
  local LB, Atlas = HSQ.LootBrowser, HSQ.Atlas
  if not (LB and LB.Open and Atlas) then return false end
  local inst = Atlas.SourceOf and Atlas:SourceOf(id)
  if inst and Atlas:Instance(inst) then
    LB:Open({ inst = inst })
    LB.selected = { id = id, inst = inst }
    if LB.ShowSelectedPlace then LB:ShowSelectedPlace() end
    return true
  end
  LB:Open() -- no place of its own: the search finds it among the whole game's items
  if LB.state then
    LB.state.text = name or ""
    if LB.searchBox and LB.searchBox.SetText then LB.searchBox:SetText(name or "") end
    if LB.Refresh then LB:Refresh() end
  end
  return true
end

function Search:Open(row)
  if type(row) ~= "table" then return false end
  local mw, Help = MW(), HSQ.Help
  if row.kind == "member" then
    local card = HSQ.MemberCard
    if card and card.Show then card:Show(row.member) return true end
  elseif row.kind == "page" then
    if row.atlas then
      if HSQ.LootBrowser and HSQ.LootBrowser.Open then HSQ.LootBrowser:Open() return true end
    elseif Help and Help.GoTo and row.key:find(".", 1, true) then
      return Help:GoTo(row.key)
    elseif mw and mw.Open then
      mw:Open(row.key)
      return true
    end
  elseif row.kind == "setting" then
    if mw and mw.OpenSettings then mw:OpenSettings(row.category, row.key) return true end
  elseif row.kind == "item" then
    return Search.OpenItem(row.id, row.title)
  elseif row.kind == "help" then
    if Help and Help.GoTo then Help:GoTo(row.key) end
    if HSQ.HelpPanel and HSQ.HelpPanel.Open then return HSQ.HelpPanel:Open(row.key) end
  end
  return false
end
