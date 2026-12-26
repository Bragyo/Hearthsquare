-- The Hub: the home page's cards, what each one says, and which ones a player chose.
--
-- Every card answers one question and opens one building. The facts come from
-- the same modules the flags on the town's buildings read (Town.FLAG_SOURCES),
-- so the two views of the home page never disagree: a card is the long form of
-- a flag.
--
-- Which cards I see, and in what order, is kept for this character on this
-- computer (HSQ.DB.char.hub). Nothing here is ever sent to anyone.
local _, HSQ = ...
local Hub = HSQ:NewModule("Hub")
local L, Util = HSQ.L, HSQ.Util

local ICONS = "Interface\\Icons\\"
local DOT = "  \194\183  "
local DAY = 86400

Hub.MAX_ROWS = 6        -- rows a big card shows before it says "+3 more"
Hub.MAX_SMALL_ROWS = 4  -- ... and a small one
Hub.RECENT = 7 * DAY    -- how far back loot and title news go

-- The cards, in the order of the "Everything" set.
--   size: "big" cards hold a list and stand in the wide left column,
--         "small" ones are a number or two lines and stand on the right.
--   section: the building the card's button opens. right: who may see it at all.
--   open, button: a card with a window of its own: what its button does, and its word.
Hub.CARDS = {
  { id = "raid", label = "Next raid", size = "big", section = "warroom" },
  { id = "around", label = "Who's around", size = "big", section = "tavern" },
  { id = "news", label = "News", size = "big", section = "townhall" },
  { id = "week", label = "Your week", size = "small", section = "treasury" },
  { id = "loot", label = "Loot", size = "big", section = "loot" },
  { id = "professions", label = "Professions", size = "big", section = "artisans" },
  { id = "groups", label = "Groups", size = "big", section = "gate" },
  { id = "legends", label = "Legends", size = "small", section = "heroes" },
  { id = "prepared", label = "Be Prepared", size = "small", section = "warroom" },
  { id = "games", label = "Games", size = "small", section = "games" },
  { id = "officers", label = "Officer desk", size = "small", section = "officers", right = "officer.view" },
  { id = "journey", label = "Your journey", size = "small", section = "heroes", button = "Open",
    open = function() if HSQ.Journey and HSQ.Journey.Show then HSQ.Journey:Show() end end },
}
Hub.BY_ID = {}
for _, card in ipairs(Hub.CARDS) do Hub.BY_ID[card.id] = card end

-- The starting sets. A player who has not chosen gets the one for their role.
Hub.SET_ORDER = { "raider", "crafter", "officer", "everything" }
Hub.SETS = {
  raider = { key = "raider", label = "Raider",
    cards = { "raid", "loot", "around", "news", "groups", "prepared", "week", "legends", "journey" } },
  crafter = { key = "crafter", label = "Crafter",
    cards = { "professions", "around", "news", "groups", "week", "games", "legends", "journey" } },
  officer = { key = "officer", label = "Officer",
    cards = { "raid", "news", "around", "loot", "officers", "week", "prepared" } },
  everything = { key = "everything", label = "Everything", cards = {} },
}
for _, card in ipairs(Hub.CARDS) do table.insert(Hub.SETS.everything.cards, card.id) end

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or (ICONS .. fallback)
end

-- Text typed by another player, safe to put on screen (no colour or link codes of theirs).
local function plain(text)
  if type(text) ~= "string" or Util.IsSecret(text) then return "" end
  return (text:gsub("|", "||"))
end

local function open(section)
  return function() if HSQ.MainWindow then HSQ.MainWindow:Open(section) end end
end

local function showMember(name)
  return function() if HSQ.MemberCard and HSQ.MemberCard.Show then HSQ.MemberCard:Show(name) end end
end

-- What the flag on a building says right now: text, sentence, urgent.
local function flag(section, me, now)
  local Town = HSQ.Town
  local source = Town and Town.FLAG_SOURCES and Town.FLAG_SOURCES[section]
  if type(source) ~= "function" then return nil end
  local ok, text, tip, urgent = pcall(source, me, now)
  if ok and type(text) == "string" and text ~= "" then
    return text, type(tip) == "string" and tip ~= "" and tip or nil, urgent and true or false
  end
  return nil
end

-- "Ready now" or "in 3h 12m".
local function readyText(ready, now)
  local left = (tonumber(ready) or 0) - now
  if left <= 0 then return L["Ready now"], true end
  return string.format(L["in %dh %dm"], math.floor(left / 3600), math.floor(left % 3600 / 60)), false
end

-- When an event starts, in words: "Today 20:00, in 2h 15m" or "Sat 05 Dec, 20:00".
local function whenText(when, now)
  if when <= now then return L["Started"] end
  if when - now <= 3600 and HSQ.Reminder and HSQ.Reminder.StartsIn then
    return HSQ.Reminder.StartsIn(when - now)
  end
  local clock = date("%H:%M", when)
  local soon = string.format(L["in %dh %dm"], math.floor((when - now) / 3600), math.floor((when - now) % 3600 / 60))
  if date("%Y%j", when) == date("%Y%j", now) then return string.format(L["Today %s"], clock) .. ", " .. soon end
  if when - now < DAY then return date("%a %H:%M", when) .. ", " .. soon end
  return date("%a %d %b, %H:%M", when)
end

local function count(t)
  local n = 0
  for _ in pairs(type(t) == "table" and t or {}) do n = n + 1 end
  return n
end

-- Keep the first `max` rows; returns how many were left out.
local function cap(lines, max)
  local over = #lines - max
  for i = #lines, max + 1, -1 do lines[i] = nil end
  return over > 0 and over or nil
end

---------------------------------------------------------------------------
-- What each card says. Every source answers
--   { headline = a sentence or nil, lines = { row, ... }, empty = text or nil,
--     urgent = bool, more = rows left out or nil }
-- A row is { title, line, right, member = guildmate's name, onClick, icon, link }.
-- A card with no headline and no rows has nothing to say: it shows `empty`
-- and folds to one line.
---------------------------------------------------------------------------
local SOURCES = {}

-- Next raid: the next event, when it starts, my sign-up and my reserves.
SOURCES.raid = function(me, now)
  local Events = HSQ.Events
  local out = { lines = {}, empty = L["Nothing planned yet."] }
  if not (Events and Events.Upcoming) then return out end
  local coming = {}
  for _, ev in ipairs(Events:Upcoming()) do
    if type(ev) == "table" and type(ev.when) == "number" and ev.when > now - 3600 then coming[#coming + 1] = ev end
  end
  local nextEv = coming[1]
  if not nextEv then return out end
  local toWarRoom = open("warroom")
  out.headline = plain(tostring(nextEv.title or "")) .. ": " .. whenText(nextEv.when, now)
  out.urgent = nextEv.when - now < 3600
  -- where it goes, for the card's picture (the new look)
  local okPlace, place = pcall(function() return HSQ.Atlas and HSQ.Atlas:PictureOf(tostring(nextEv.title or "")) end)
  if okPlace and type(place) == "table" then out.place = place end

  local signups = Events.Signups and Events:Signups(nextEv.id) or {}
  local mine = signups[me]
  local status = mine and L[Events.STATUS_LABEL[mine.status] or mine.status] or L["Not signed up yet"]
  local role = mine and mine.role and Events.ROLE_LABEL[mine.role]
  local team = HSQ.Teams and nextEv.team and HSQ.Teams:Get(nextEv.team)
  out.lines[#out.lines + 1] = {
    icon = icon("swords", "Ability_Warrior_BattleShout"),
    title = L["Your sign-up"],
    line = status .. (role and (DOT .. L[role]) or "") .. (team and (DOT .. plain(team.name)) or ""),
    right = string.format(L["%d signed up"], count(signups)),
    onClick = toWarRoom,
  }
  -- not answered yet: the card carries the answer buttons (the same call the War Room makes)
  if not mine and me then
    local myRole = HSQ.Supplies and HSQ.Supplies.MyRole and HSQ.Supplies:MyRole()
    if myRole ~= "tank" and myRole ~= "heal" and myRole ~= "dps" then myRole = "dps" end
    out.answer = { event = nextEv.id, role = myRole }
  end

  -- my reserves, while a reserve sheet is open (mine, or the one I reserve on)
  local Reserves = HSQ.Reserves
  if Reserves then
    local remote = Reserves.remote
    local sheet = Reserves.Sheet and Reserves:Sheet()
    local list, per
    if type(remote) == "table" and remote.open then
      list, per = Reserves.myRemote, remote.per
    elseif type(sheet) == "table" and sheet.open then
      list, per = Reserves:ListFor(me), sheet.perPlayer
    end
    if per then
      local names = {}
      for _, r in ipairs(type(list) == "table" and list or {}) do
        if type(r) == "table" then names[#names + 1] = type(r.link) == "string" and (HSQ.Items and HSQ.Items.Display and HSQ.Items.Display(r.link, true) or r.link) or ("#" .. tostring(r.id)) end
      end
      local reserved = string.format("%d / %d", #names, tonumber(per) or #names)
      out.lines[#out.lines + 1] = {
        icon = icon("chest", "INV_Box_02"),
        title = L["Your reserves"],
        line = #names > 0 and table.concat(names, ", ") or L["No reserves yet."],
        right = reserved,
        onClick = open("loot"),
      }
    end
  end

  -- what comes after it
  for i = 2, math.min(#coming, 3) do
    local ev = coming[i]
    local t = HSQ.Teams and ev.team and HSQ.Teams:Get(ev.team)
    out.lines[#out.lines + 1] = {
      icon = icon("calendar", "INV_Misc_PocketWatch_01"),
      title = plain(tostring(ev.title or "")),
      line = date("%a %d %b, %H:%M", ev.when) .. (t and (DOT .. plain(t.name)) or ""),
      right = string.format(L["%d signed up"], count(Events.Signups and Events:Signups(ev.id))),
      onClick = toWarRoom,
    }
  end
  return out
end

-- Who's around: guildmates online, grouped by what they are doing.
local AROUND_ORDER = { raid = 1, dungeon = 2, world = 3, quiet = 4, mobile = 5 }
SOURCES.around = function(me, now)
  local M = HSQ.Members
  local out = { lines = {}, empty = L["Nobody else is online."] }
  local Atlas, Privacy = HSQ.Atlas, HSQ.Privacy
  local rows = {}
  for name, m in pairs(M.byName or {}) do
    if m.online and name ~= me then
      local zone = type(m.zone) == "string" and not Util.IsSecret(m.zone) and m.zone or ""
      local doing, where = "world", zone
      if m.mobile then
        doing = "mobile"
        where = L["Mobile app"]
      elseif Privacy and Privacy.Asked and Privacy:Asked(name, "activity") then
        -- they keep what they are doing to themselves
        doing = "quiet"
        where = ""
      elseif zone ~= "" and Atlas and Atlas.Instance then
        local ok, inst = pcall(Atlas.Instance, Atlas, zone)
        if ok and type(inst) == "table" then
          doing = inst.raid and "raid" or "dungeon"
          where = (inst.raid and L["In a raid"] or L["In a dungeon"]) .. ": " .. zone
        end
      end
      rows[#rows + 1] = {
        title = name, line = where, doing = doing, member = name,
        right = type(m.rankName) == "string" and not Util.IsSecret(m.rankName) and m.rankName or "",
      }
    end
  end
  table.sort(rows, function(a, b)
    if a.doing ~= b.doing then return AROUND_ORDER[a.doing] < AROUND_ORDER[b.doing] end
    return a.title < b.title
  end)
  out.lines = rows
  if #rows > 0 then
    local _, tip = flag("tavern", me, now)
    out.headline = tip or Util.Plural(M:OnlineCount(), L["1 guild member is online."], L["%d guild members are online."])
  end
  out.more = cap(rows, Hub.MAX_ROWS + 2)
  -- a click opens their card (only the rows that are shown get one: a big guild has hundreds online)
  for _, row in ipairs(rows) do row.onClick = showMember(row.member) end
  return out
end

-- News: the posts I have not read, pinned first, then newest first.
SOURCES.news = function(_, now)
  local News = HSQ.News
  local out = { lines = {}, empty = L["No news yet."] }
  if not (News and News.Posts) then return out end
  local posts = News:Posts()
  local toTownHall = open("townhall")
  for _, p in ipairs(posts) do
    if not (News.IsRead and News:IsRead(p)) then
      local snippet = (type(p.body) == "string" and p.body or ""):gsub("[\r\n]+", " ")
      if #snippet > 90 then snippet = snippet:sub(1, 87) .. "..." end
      out.lines[#out.lines + 1] = {
        icon = icon(p.pinned and "pin" or "scroll", "INV_Misc_Note_02"),
        title = tostring(p.title or ""),
        line = tostring(p.author or "") .. DOT .. snippet,
        right = date("%d %b", p.t or now),
        onClick = toTownHall,
      }
    end
  end
  local unread = #out.lines
  if unread > 0 then
    out.headline = Util.Plural(unread, L["1 unread post"], L["%d unread posts"])
  elseif #posts > 0 then
    out.empty = L["You have read all the news."]
  end
  out.more = cap(out.lines, 4)
  return out
end

-- Your week: Crowns earned, raids attended, Warmarks and my place in line.
SOURCES.week = function(me, now)
  local out = { lines = {}, empty = L["Nothing yet this week."] }
  local Crowns, Warmarks, Teams, Raids = HSQ.Crowns, HSQ.Warmarks, HSQ.Teams, HSQ.Raids
  local weekStart = Crowns and Crowns.WeekStart and Crowns.WeekStart(now) or (now - 7 * DAY)
  local toTreasury = open("treasury")

  local earned, balance = 0, 0
  if Crowns and Crowns.Earnings then
    earned = Crowns:Earnings(me, weekStart).total or 0
    balance = Crowns:Balance(me) or 0
  end

  -- raids I was at since Monday (an alt's raid counts for its main, as everywhere else)
  local raids = 0
  if Raids and Raids.Index then
    local main = HSQ.Alts and HSQ.Alts.MainOf and HSQ.Alts:MainOf(me) or me
    for _, r in pairs(Raids:Index()) do
      if type(r.start) == "number" and r.start >= weekStart then
        local there = false
        for _, snap in ipairs(r.snaps or {}) do
          for _, n in ipairs(snap.names or {}) do
            if n == me or n == main or (HSQ.Alts and HSQ.Alts.MainOf and HSQ.Alts:MainOf(n) == main) then there = true end
          end
        end
        if there then raids = raids + 1 end
      end
    end
  end

  local marks, place, ranked = 0, nil, 0
  if Warmarks and Teams and Teams.Default then
    local team = Teams:Default()
    marks = Warmarks:Balance(team, me) or 0
    place, ranked = Warmarks:Place(team, me)
  end

  if earned == 0 and raids == 0 and marks == 0 and balance == 0 and not place then return out end
  out.headline = L["Earned this week"] .. ": " .. (Crowns and Crowns.Text and Crowns.Text(earned) or tostring(earned))
  local function fact(what, value)
    out.lines[#out.lines + 1] = { title = what, right = tostring(value), onClick = toTreasury }
  end
  fact(L["Raids attended"], raids)
  fact(L["Your Warmarks"], marks)
  if place then fact(L["Place in line"], string.format(L["%d of %d"], place, ranked or place)) end
  fact(L["Your Crowns"], balance)
  return out
end

-- Loot: an open reserve sheet, loot I won, and items from my lists that dropped.
SOURCES.loot = function(me, now)
  local out = { lines = {}, empty = L["No loot news."] }
  local Reserves, Session, Lists, Items = HSQ.Reserves, HSQ.Session, HSQ.Lists, HSQ.Items
  local toLoot = open("loot")

  local remote = Reserves and Reserves.remote
  if type(remote) == "table" and remote.open and not remote.locked then
    local mine = count(Reserves.myRemote)
    out.lines[#out.lines + 1] = {
      icon = icon("chest", "INV_Box_02"),
      title = L["Reserve sheet"],
      line = L["A reserve sheet is open. Send your reserves before the raid."],
      right = string.format("%d / %d", mine, tonumber(remote.per) or mine),
      onClick = toLoot,
    }
  end

  local won, wished = 0, 0
  for _, x in ipairs(Session and Session.History and Session:History() or {}) do
    if type(x) == "table" and type(x.link) == "string" and now - (x.t or 0) < Hub.RECENT then
      local row
      if x.to == me then
        won = won + 1
        row = { title = Items and Items.Display and Items.Display(x.link, true) or x.link, line = L["You won this"], link = x.link }
      else
        -- somebody else got it: worth a line when it is on one of my lists
        local id = Items and Items.IdFromLink and Items.IdFromLink(x.link)
        local on = id and Lists and Lists.Has and Lists:Has(id) or {}
        if on[1] then
          wished = wished + 1
          row = { title = Items and Items.Display and Items.Display(x.link, true) or x.link, link = x.link,
            line = string.format(L["On your list: %s"], tostring(on[1].title or "")) .. DOT
              .. string.format(L["Won by %s"], tostring(x.to or "?")) }
        end
      end
      if row then
        row.icon = Items and Items.Describe and Items.Describe(x.link).icon or (ICONS .. "INV_Misc_QuestionMark")
        row.right = date("%d %b", x.t or now)
        row.onClick = toLoot
        out.lines[#out.lines + 1] = row
      end
    end
  end

  if #out.lines == 0 then return out end
  local text = flag("loot", me, now)
  if text then out.headline = text
  elseif won > 0 then out.headline = L["You won loot"]
  else out.headline = Util.Plural(wished, L["1 item from your lists dropped"], L["%d items from your lists dropped"]) end
  out.more = cap(out.lines, Hub.MAX_ROWS)
  return out
end

-- Professions: my cooldowns, crafting orders I could fill, and crafters who are online.
SOURCES.professions = function(me, now)
  local out = { lines = {}, empty = L["Nothing to craft right now."] }
  local Prof, Contracts, M = HSQ.Professions, HSQ.Contracts, HSQ.Members
  local toArtisans = open("artisans")

  local readyName, cooldowns = nil, {}
  for _, p in ipairs(Prof and Prof.Mine and Prof:Mine() or {}) do
    for _, cd in ipairs(p.cds or {}) do
      if type(cd.ready) == "number" then
        local text, ready = readyText(cd.ready, now)
        if ready and not readyName then readyName = cd.name end
        cooldowns[#cooldowns + 1] = {
          icon = icon("hourglass", "INV_Misc_PocketWatch_01"),
          title = tostring(cd.name or ""), line = tostring(p.name or ""), right = text, at = cd.ready, onClick = toArtisans,
        }
      end
    end
  end
  table.sort(cooldowns, function(a, b) return a.at < b.at end)
  for i = 1, math.min(#cooldowns, 3) do out.lines[#out.lines + 1] = cooldowns[i] end

  local orders = 0
  for _, c in ipairs(Contracts and Contracts.CraftOrders and Contracts:CraftOrders() or {}) do
    if c.status == "open" and c.by ~= me and type(c.what) == "string" then
      orders = orders + 1
      if orders <= 3 then
        local reward = tonumber(c.reward) or 0
        out.lines[#out.lines + 1] = {
          icon = icon("hammer", "Trade_BlackSmithing"),
          title = c.what, line = L["Crafting order"] .. DOT .. tostring(c.by or ""),
          right = reward > 0 and HSQ.Crowns and HSQ.Crowns.Text and HSQ.Crowns.Text(reward) or "",
          member = c.by, onClick = toArtisans,
        }
      end
    end
  end

  local crafters, seen = 0, {}
  for _, prof in ipairs(Prof and Prof.ByProfession and Prof:ByProfession() or {}) do
    local online = {}
    for _, c in ipairs(prof.crafters or {}) do
      local m = c.name ~= me and M:Get(c.name)
      if m and m.online then
        online[#online + 1] = c.name
        if not seen[c.name] then seen[c.name] = true; crafters = crafters + 1 end
      end
    end
    if #online > 0 then
      table.sort(online)
      local shown = {}
      for i = 1, math.min(#online, 3) do shown[i] = online[i] end
      if #online > 3 then shown[#shown + 1] = string.format(L["+%d more"], #online - 3) end
      out.lines[#out.lines + 1] = {
        icon = icon("people", "INV_Misc_GroupNeedMore"),
        title = tostring(prof.name), line = table.concat(shown, ", "),
        right = string.format(L["%d online"], #online),
        member = #online == 1 and online[1] or nil, onClick = toArtisans,
      }
    end
  end

  if #out.lines == 0 then return out end
  if readyName then out.headline = L["Cooldown ready"] .. ": " .. tostring(readyName)
  elseif orders > 0 then out.headline = L["Open orders"] .. ": " .. orders
  elseif cooldowns[1] then out.headline = cooldowns[1].title .. ": " .. cooldowns[1].right
  elseif crafters > 0 then out.headline = L["Crafters online"] .. ": " .. crafters end
  out.more = cap(out.lines, Hub.MAX_ROWS + 2)
  return out
end

-- Groups: groups looking for players, and guildmates on my dungeon quests.
SOURCES.groups = function(me, now)
  local out = { lines = {}, empty = L["Nobody is looking for a group."] }
  local Finder, Quests, Events = HSQ.Finder, HSQ.Quests, HSQ.Events
  local toGate = open("gate")

  local posts = Finder and Finder.Posts and Finder:Posts() or {}
  for _, p in ipairs(posts) do
    local needs = {}
    for _, role in ipairs(Events and Events.ROLES or {}) do
      local n = type(p.need) == "table" and tonumber(p.need[role])
      if n and n > 0 then needs[#needs + 1] = math.floor(n) .. " " .. L[Events.ROLE_LABEL[role]] end
    end
    out.lines[#out.lines + 1] = {
      icon = icon("compass", "INV_Misc_Map_01"),
      title = plain(p.what),
      line = tostring(p.by or "") .. (#needs > 0 and (DOT .. L["Needs"] .. ": " .. table.concat(needs, ", ")) or ""),
      right = string.format(L["%d min"], math.max(0, math.floor((now - (p.t or now)) / 60))),
      member = p.by ~= me and p.by or nil, onClick = toGate,
    }
  end

  -- my dungeon and raid quests that a guildmate carries too
  local together = 0
  local places = {}
  for _, q in ipairs(Quests and Quests.Mine and Quests:Mine() or {}) do
    if type(q.place) == "string" and not places[q.place] then
      places[q.place] = true
      for _, row in ipairs(Quests:ForPlace(q.place)) do
        local others = {}
        for _, w in ipairs(row.who or {}) do if not w.me then others[#others + 1] = w end end
        if row.mine and #others > 0 then
          together = together + 1
          out.lines[#out.lines + 1] = {
            icon = icon("dungeon", "INV_Misc_Book_08"),
            title = plain(row.title),
            line = plain(q.place) .. DOT .. Quests.WhoText({ who = others }, 3),
            member = #others == 1 and others[1].name or nil, onClick = toGate,
          }
        end
      end
    end
  end

  if #out.lines == 0 then return out end
  if #posts > 0 then
    out.headline = Util.Plural(#posts, L["1 group is looking for players."], L["%d groups are looking for players."])
  else
    out.headline = Util.Plural(together, L["A guildmate is on one of your dungeon quests."], L["Guildmates are on %d of your dungeon quests."])
  end
  out.more = cap(out.lines, Hub.MAX_ROWS)
  return out
end

-- Legends: titles that changed hands, and the titles within my reach.
SOURCES.legends = function(me, now)
  local out = { lines = {}, empty = L["No title news yet."] }
  local Legends = HSQ.Legends
  if not Legends then return out end
  local toHeroes = open("heroes")

  for _, n in ipairs(Legends.RecentChanges and Legends:RecentChanges(3) or {}) do
    if type(n) == "table" and type(n.def) == "table" and now - (n.time or 0) < Hub.RECENT then
      local title = L[n.def.title]
      local what = n.from and string.format(L["%s took %s from %s"], n.to, title, n.from)
        or n.tie and string.format(L["%s now shares %s"], n.to, title)
        or string.format(L["%s took %s"], n.to, title)
      out.lines[#out.lines + 1] = { title = title, line = what, right = date("%d %b", n.time), member = n.to, onClick = toHeroes }
    end
  end
  local changes = #out.lines

  local reach = Legends.Closest and Legends:Closest(me, 2) or {}
  for _, c in ipairs(reach) do
    local t = c.title
    if type(t) == "table" and type(t.def) == "table" then
      out.lines[#out.lines + 1] = {
        title = L[t.def.title],
        line = string.format(L["%s has %s, you have %s"], tostring(t.holders and t.holders[1] or "?"),
          Legends:Format(t.ref, t.value), Legends:Format(t.ref, c.mine)),
        right = string.format(t.def.lowest and L["%s too many"] or L["%s to go"], Legends:Format(t.ref, c.gap)),
        onClick = toHeroes,
      }
    end
  end

  if #out.lines == 0 then return out end
  local text = flag("heroes", me, now)
  if text then out.headline = text
  elseif changes > 0 then out.headline = L["New title"]
  else out.headline = L["Within reach"] .. ": " .. out.lines[1].title end
  out.more = cap(out.lines, Hub.MAX_SMALL_ROWS)
  return out
end

-- Be Prepared: my raid checklist (Raid/Supplies.lua works it out).
SOURCES.prepared = function(me, now)
  local out = { lines = {}, empty = L["Your raid checklist appears here once the guild has one."] }
  local Supplies = HSQ.Supplies
  if not (Supplies and type(Supplies.Status) == "function") then return out end
  local s = Supplies:Status()
  if type(s) ~= "table" then return out end
  local required = math.max(0, math.floor(tonumber(s.required) or 0))
  local missing = math.max(0, math.floor(tonumber(s.missing) or 0))
  local inBank = math.max(0, math.floor(tonumber(s.inBank) or 0))
  local recommended = math.max(0, math.floor(tonumber(s.recommendedMissing) or 0))
  local toWarRoom = open("warroom")
  local ready = s.ready and true or (s.ready == nil and missing == 0)
  if ready then out.headline = L["You have everything the raid needs."]
  else out.headline = Util.Plural(missing, L["1 required item is missing."], L["%d required items are missing."]) end
  if required > 0 then
    local have = string.format("%d / %d", math.max(0, required - missing), required)
    out.lines[#out.lines + 1] = { title = L["Required items"], right = have, onClick = toWarRoom }
  end
  if inBank > 0 then out.lines[#out.lines + 1] = { title = L["Still in your bank"], right = tostring(inBank), onClick = toWarRoom } end
  if recommended > 0 then
    out.lines[#out.lines + 1] = { title = L["Recommended, not packed yet"], right = tostring(recommended), onClick = toWarRoom }
  end
  -- missing something with the raid about to start is worth a nudge
  if not ready then
    local _, _, soon = flag("warroom", me, now)
    out.urgent = soon and true or false
  end
  return out
end

-- Games: my turn at a table, and invites waiting for an answer.
SOURCES.games = function()
  local out = { lines = {}, empty = L["No games waiting."] }
  local Games = HSQ.Games
  if not Games then return out end
  local toGames = open("games")
  local t = Games.Table and Games:Table()
  if type(t) == "table" and t.status == "playing" then
    local opp = tostring(Games.Opponent and Games:Opponent(t) or "")
    if opp == Games.CPU then opp = L["Computer"] end
    local mine = Games.MyTurn and Games:MyTurn() and true or false
    out.headline = mine and L["Your turn"] or string.format(L["%s's turn"], opp)
    out.urgent = mine
    out.lines[#out.lines + 1] = { title = string.format(L["You against %s"], opp), member = opp ~= "" and opp or nil, onClick = toGames }
  elseif Games.MyTurn and Games:MyTurn() then
    -- (a table this module cannot read, but it is my move)
    local opp = tostring(Games.Opponent and Games:Opponent() or "")
    if opp == Games.CPU then opp = L["Computer"] end
    out.headline, out.urgent = L["Your turn"], true
    out.lines[#out.lines + 1] = { title = string.format(L["You against %s"], opp), member = opp ~= "" and opp or nil, onClick = toGames }
  end
  for _, inv in ipairs(Games.Invites and Games:Invites() or {}) do
    if type(inv) == "table" and type(inv.from) == "string" then
      out.headline = out.headline or L["Game invite"]
      out.lines[#out.lines + 1] = { title = string.format(L["%s invites you to a game."], inv.from), member = inv.from, onClick = toGames }
    end
  end
  out.more = cap(out.lines, Hub.MAX_SMALL_ROWS)
  return out
end

-- Officer desk: what is waiting for an officer. The providers answer nothing
-- to anyone else, and the card is not shown to them at all.
SOURCES.officers = function()
  local out = { lines = {}, empty = L["Nothing is waiting for an officer."] }
  if not (HSQ.Permissions and HSQ.Permissions:Can("officer.view")) then return out end
  local toOfficers = open("officers")
  local waiting = 0
  for _, provider in ipairs(HSQ.OfficerQueue or {}) do
    local ok, title, items = pcall(provider)
    if ok and title and type(items) == "table" and #items > 0 then
      waiting = waiting + #items
      out.lines[#out.lines + 1] = { title = tostring(title), line = tostring(items[1]), right = tostring(#items), onClick = toOfficers }
    end
  end
  if waiting > 0 then out.headline = Util.Plural(waiting, L["1 thing is waiting."], L["%d things are waiting."]) end
  out.more = cap(out.lines, Hub.MAX_SMALL_ROWS)
  return out
end

-- Your journey: the level, the time played and three numbers of the road
-- (World/Journey.lua). Its rows open the journey window.
SOURCES.journey = function()
  local out = { lines = {}, empty = L["Your journey shows here once the game has told your time played."] }
  local Journey = HSQ.Journey
  if not (Journey and Journey.Brief) then return out end
  if HSQ.asleep and HSQ.asleep.Journey then
    out.empty = L["Your journey is switched off on the Features page."]
    return out
  end
  local brief = Journey:Brief()
  if type(brief) ~= "table" then return out end
  local card = Hub.BY_ID.journey
  out.headline = brief.headline
  for _, row in ipairs(type(brief.lines) == "table" and brief.lines or {}) do
    out.lines[#out.lines + 1] = { title = row.title, right = row.right, onClick = card and card.open }
  end
  out.more = cap(out.lines, Hub.MAX_SMALL_ROWS)
  return out
end

Hub.SOURCES = SOURCES

-- What a card shows right now. A source that fails, or a module that is not
-- there, leaves its card folded: it never breaks the page.
function Hub:Data(id)
  local card = self.BY_ID[id]
  local source = card and SOURCES[id]
  if not source then return { lines = {}, urgent = false } end
  local ok, out = pcall(source, HSQ.Members and HSQ.Members.me, Util.Now())
  if not ok or type(out) ~= "table" then
    out = { lines = {}, empty = L["Nothing here yet."], failed = not ok and tostring(out) or nil }
  end
  if type(out.lines) ~= "table" then out.lines = {} end
  out.urgent = out.urgent and true or false
  if out.headline == nil and #out.lines == 0 then
    out.empty = out.empty or L["Nothing here yet."]
  else
    out.empty = nil
  end
  return out
end

---------------------------------------------------------------------------
-- My cards
---------------------------------------------------------------------------
local function store()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) ~= "table" then return nil end
  if type(char.hub) ~= "table" then char.hub = {} end
  return char.hub
end

-- May I see this card at all? (The Officer desk is for officers.)
function Hub:Allowed(id)
  local card = self.BY_ID[id]
  if not card then return false end
  if card.right then return HSQ.Permissions ~= nil and HSQ.Permissions:Can(card.right) and true or false end
  return true
end

-- Known cards, each once, in the order given.
local function clean(ids)
  local out, seen = {}, {}
  for _, id in ipairs(type(ids) == "table" and ids or {}) do
    if type(id) == "string" and Hub.BY_ID[id] and not seen[id] then
      seen[id] = true
      out[#out + 1] = id
    end
  end
  return out
end

-- The set for my role, worked out here: an officer, else a raider (on a raid
-- team, or signed up for a raid that is coming), else a crafter, else everything.
function Hub:RoleSet()
  local me = HSQ.Members and HSQ.Members.me
  local ok, key = pcall(function()
    if HSQ.Permissions and HSQ.Permissions:Can("officer.view") then return "officer" end
    -- a team that names its members (the automatic team has everyone in it and says nothing)
    for _, t in ipairs(HSQ.Teams and HSQ.Teams.All and HSQ.Teams:All() or {}) do
      if not t.virtual and me and ((type(t.members) == "table" and t.members[me]) or (type(t.leaders) == "table" and t.leaders[me])) then
        return "raider"
      end
    end
    local Events = HSQ.Events
    for _, ev in ipairs(Events and Events.Upcoming and Events:Upcoming() or {}) do
      local mine = me and Events:Signups(ev.id)[me]
      if mine and mine.status ~= "no" then return "raider" end
    end
    local Prof = HSQ.Professions
    if Prof and Prof.Mine and #Prof:Mine() > 0 then return "crafter" end
    return "everything"
  end)
  return ok and self.SETS[key] and key or "everything"
end

-- The set I picked, the set my role gives me while I have not chosen, or nil
-- once I changed single cards.
function Hub:CurrentSet()
  local s = store()
  if s and type(s.cards) == "table" then return self.SETS[s.set] and s.set or nil end
  return self:RoleSet()
end

-- Have I chosen (a set or single cards), or do I follow my role?
function Hub:Chosen()
  local s = store()
  return s ~= nil and type(s.cards) == "table"
end

-- My chosen cards in order, before the ones I may not see are left out.
function Hub:Picked()
  local s = store()
  if s and type(s.cards) == "table" then return clean(s.cards) end
  return clean(self.SETS[self:RoleSet()].cards)
end

-- The cards I see, in order.
function Hub:Shown()
  local out = {}
  for _, id in ipairs(self:Picked()) do
    if self:Allowed(id) then out[#out + 1] = id end
  end
  return out
end

function Hub:IsShown(id)
  for _, shown in ipairs(self:Shown()) do if shown == id then return true end end
  return false
end

-- Choose my cards and their order. Returns the list that was kept.
function Hub:SetShown(ids)
  local s = store()
  if not s then return {} end
  s.cards, s.set = clean(ids), nil
  HSQ:Fire("HUB_CHANGED")
  return self:Shown()
end

-- Start from one of the sets. Returns true, or false for a set that does not exist.
function Hub:UseSet(key)
  local set = self.SETS[key]
  local s = store()
  if not set or not s then return false end
  s.cards, s.set = clean(set.cards), key
  HSQ:Fire("HUB_CHANGED")
  return true
end

-- Forget my choice: the cards follow my role again.
function Hub:FollowRole()
  local s = store()
  if not s then return end
  s.cards, s.set = nil, nil
  HSQ:Fire("HUB_CHANGED")
end

-- Show or hide one card. A card that comes back goes to the end of the list.
function Hub:Toggle(id, on)
  if not self.BY_ID[id] then return false end
  local list, at = self:Picked(), nil
  for i, shown in ipairs(list) do if shown == id then at = i end end
  if on and not at then list[#list + 1] = id
  elseif not on and at then table.remove(list, at)
  else return false end
  self:SetShown(list)
  return true
end

-- Fold a card up to its name, or open it again (the new look). Kept with my cards.
function Hub:Folded(id)
  local s = store()
  return s ~= nil and type(s.folded) == "table" and s.folded[id] == true
end
function Hub:Fold(id, on)
  local s = store()
  if not s or not self.BY_ID[id] then return false end
  if type(s.folded) ~= "table" then s.folded = {} end
  s.folded[id] = on and true or nil
  HSQ:Fire("HUB_CHANGED")
  return true
end

-- Move a card up (-1) or down (+1) among the cards of its own size: big cards
-- share the left column and small ones the right, so that is the order seen.
-- (The new look has one wall for all of them, so there it moves past any card.)
function Hub:Move(id, delta)
  local card = self.BY_ID[id]
  if not card or (delta ~= 1 and delta ~= -1) then return false end
  local list, at = self:Picked(), nil
  for i, shown in ipairs(list) do if shown == id then at = i end end
  if not at then return false end
  local other = at + delta
  local wall = HSQ.NewLook and HSQ.NewLook:On()
  while list[other] and not ((wall or self.BY_ID[list[other]].size == card.size) and self:Allowed(list[other])) do other = other + delta end
  if not list[other] then return false end
  list[at], list[other] = list[other], list[at]
  self:SetShown(list)
  return true
end

function Hub:OnEnable()
  -- a saved choice from a newer or damaged file never breaks the page
  local s = store()
  if s and s.cards ~= nil and type(s.cards) ~= "table" then s.cards, s.set = nil, nil end
end
