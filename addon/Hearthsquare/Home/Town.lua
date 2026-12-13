-- The guild's home town: which town the Guild Master picked, its decorations
-- (Base Builder), earned trophies, seasonal touches and the flags on its buildings.
local _, HSQ = ...
local Town = HSQ:NewModule("Town")
local Ledger, Util, L, Settings, Towns = HSQ.Ledger, HSQ.Util, HSQ.L, HSQ.Settings, HSQ.Towns

Town.MAX_DECOR = 40

local function W_When(t) return HSQ.Widgets and HSQ.Widgets.When and HSQ.Widgets.When(t) or date("%a %H:%M", t) end

-- What the Town Square opens on. (The old on/off setting "townView" is no
-- longer read: everyone starts on the Hub.)
Settings:Define({
  key = "homeView", category = "general", type = "choice", default = "hub",
  choices = { { value = "hub", label = "Hub" }, { value = "town", label = "Painted town" } },
  label = "Home page",
  help = "What the Town Square opens on. Hub: cards with what is going on in your guild. Painted town: your guild's town, whose buildings are the sections.",
})
Settings:Define({
  key = "spotlight", category = "general", default = true,
  label = "Flags on buildings",
  help = "Flies a small flag on a building in the town when it has something for you: guildmates online, news, the next raid, open reserves and more.",
})
Settings:Define({
  key = "intro", category = "appearance", type = "choice", default = "login",
  choices = { { value = "login", label = "Once per login" }, { value = "always", label = "Every time" }, { value = "never", label = "Never" } },
  label = "Crest intro",
  help = "Shows the guild crest and the town's name for a moment when the town opens.",
})
Settings:Define({
  key = "seasonal", category = "appearance", default = true,
  label = "Holiday decorations",
  help = "Decorates the town for the game's holidays (Hallow's End, Winter Veil, Darkmoon Faire...).",
})
Settings:Define({
  key = "liteMode", category = "appearance", type = "choice", default = "auto",
  choices = { { value = "auto", label = "Automatic" }, { value = "on", label = "Always on" }, { value = "off", label = "Always off" } },
  label = "Lite mode",
  help = "Draws the town more simply for slow computers. Automatic switches it on when your frame rate is low.",
})
Settings:Define({
  key = "townSound", category = "appearance", default = true,
  label = "Town sounds",
  help = "Plays a soft sound when the town opens.",
})

Ledger:RegisterKind("towncfg", {
  right = "town.build",
  validate = function(d) return type(d) == "table" and type(d.town) == "string" and Towns.BY_KEY[d.town] ~= nil end,
})
Ledger:RegisterKind("layout", {
  right = "town.build",
  validate = function(d)
    if type(d) ~= "table" or type(d.town) ~= "string" or type(d.items) ~= "table" or #d.items > Town.MAX_DECOR then return false end
    for _, it in ipairs(d.items) do
      if type(it) ~= "table" or type(it.k) ~= "string" or type(it.x) ~= "number" or type(it.y) ~= "number" then return false end
    end
    return true
  end,
})

function Town:Faction()
  local f = UnitFactionGroup and UnitFactionGroup("player")
  return (f == "Horde") and "Horde" or "Alliance"
end

-- The guild's town (the GM's choice, or the faction capital until then).
function Town:Current()
  -- a guild family can share one town (see World/Families.lua)
  local famKey = HSQ.Families and HSQ.Families.SharedTown and HSQ.Families:SharedTown()
  local fam = famKey and Towns.BY_KEY[famKey]
  if fam and (fam.faction == "Neutral" or fam.faction == self:Faction()) then return fam, true end
  local list = Ledger:Entries("towncfg")
  local e = list[#list]
  local t = e and Towns.BY_KEY[e.d.town]
  if t and (t.faction == "Neutral" or t.faction == self:Faction()) then return t, true end
  return Towns.Default(self:Faction()), false
end

function Town:SetTown(key)
  return Ledger:Add("towncfg", { town = key })
end

function Town:Layout(townKey)
  local e = Ledger:Latest("layout", "town")[townKey]
  return e and e.d.items or {}
end

function Town:PublishLayout(townKey, items)
  local clean = {}
  for i, it in ipairs(items) do
    if i > Town.MAX_DECOR then break end
    clean[#clean + 1] = { k = it.k, x = Util.Round(it.x, 3), y = Util.Round(it.y, 3), s = it.s }
  end
  return Ledger:Add("layout", { town = townKey, items = clean })
end

-- Base codes: share or back up a layout as text.
function Town.ExportCode(items)
  return "HSQB1:" .. HSQ.Encode.ToBase64(HSQ.Encode.Serialize(items))
end

function Town.ImportCode(code)
  if type(code) ~= "string" then return nil end
  local body = code:match("^%s*HSQB1:(%S+)%s*$")
  if not body then return nil end
  local raw = HSQ.Encode.FromBase64(body)
  local items = raw and HSQ.Encode.Deserialize(raw)
  if type(items) ~= "table" then return nil end
  local out = {}
  for _, it in ipairs(items) do
    if type(it) == "table" and type(it.k) == "string" and HSQ.Decor.BY_KEY[it.k] and type(it.x) == "number" and type(it.y) == "number" then
      out[#out + 1] = { k = it.k, x = it.x, y = it.y }
    end
  end
  return out
end

-- Earned trophies: first kills of each boss across all raid teams.
function Town:Trophies()
  local out = {}
  for _, t in ipairs(HSQ.Teams:All()) do
    for enc, p in pairs(HSQ.Raids:Progress(t.id)) do
      if not out[enc] or out[enc].first > p.first then out[enc] = { name = p.name, first = p.first, team = t.name } end
    end
  end
  local list = {}
  for _, v in pairs(out) do list[#list + 1] = v end
  table.sort(list, function(a, b) return a.first < b.first end)
  return list
end

-- The game's holiday today, if any (for seasonal decorations).
function Town:Holiday()
  if not Settings:Get("seasonal") then return nil end
  local C = C_Calendar
  if not (C and C.GetNumDayEvents and C.GetDayEvent and C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime) then return nil end
  local ok, now = pcall(C_DateAndTime.GetCurrentCalendarTime)
  if not ok or type(now) ~= "table" then return nil end
  local okN, n = pcall(C.GetNumDayEvents, 0, now.monthDay)
  for i = 1, (okN and n or 0) do
    local okE, ev = pcall(C.GetDayEvent, 0, now.monthDay, i)
    if okE and type(ev) == "table" and ev.calendarType == "HOLIDAY" and type(ev.title) == "string" then
      local title = ev.title:lower()
      if title:find("hallow") then return "hallowsend", ev.title end
      if title:find("winter veil") or title:find("feast") then return "winterveil", ev.title end
      if title:find("darkmoon") then return "darkmoon", ev.title end
      if title:find("love") then return "love", ev.title end
      if title:find("lunar") then return "lunar", ev.title end
      if title:find("midsummer") or title:find("fire festival") then return "midsummer", ev.title end
      if title:find("harvest") then return "harvest", ev.title end
    end
  end
  return nil
end

function Town:LiteMode()
  local mode = Settings:Get("liteMode")
  if mode == "on" then return true elseif mode == "off" then return false end
  local fps = GetFramerate and GetFramerate() or 60
  return fps < 25
end

---------------------------------------------------------------------------
-- Flags: what each building has for me right now. The town shows one as a
-- small flag over the building (or beside "More places" when the town has no
-- building for that section), so the news sits where you would click anyway.
--   { [section id] = { text = a few words (9 online), tip = a sentence or nil, urgent = true or nil } }
-- Every source is asked on its own: one that fails or is missing leaves its
-- building bare and never breaks the town.
---------------------------------------------------------------------------
Town.FLAG_SOURCES = {
  -- Tavern: who's around
  tavern = function()
    local n = HSQ.Members:OnlineCount()
    -- the number counts me; the flag is only worth showing when somebody else is there
    if n > 1 then return string.format(L["%d online"], n), Util.Plural(n, L["1 guild member is online."], L["%d guild members are online."]) end
  end,
  -- Town Hall: news I haven't read
  townhall = function()
    local unread = HSQ.News:UnreadCount()
    if unread < 1 then return nil end
    local newest
    for _, p in ipairs(HSQ.News:Posts()) do if not HSQ.News:IsRead(p) then newest = p break end end
    return string.format(L["%d news"], unread), newest and newest.title or nil
  end,
  -- War Room: the next event in the coming two days (urgent in its last hour)
  warroom = function(me, now)
    for _, ev in ipairs(HSQ.Events:Upcoming()) do
      if ev.when > now - 3600 and ev.when - now < 2 * 86400 then
        local mine = HSQ.Events:Signups(ev.id)[me]
        local status = mine and L[HSQ.Events.STATUS_LABEL[mine.status]] or L["Not signed up yet"]
        local today = date("%Y%j", ev.when) == date("%Y%j", now)
        local text = today and string.format(L["Today %s"], date("%H:%M", ev.when)) or W_When(ev.when)
        return text, tostring(ev.title or "") .. ": " .. status, ev.when - now < 3600
      end
    end
  end,
  -- Loot Office: an open reserve sheet, or loot I won in the last day
  loot = function(me, now)
    local sheet = HSQ.Reserves and HSQ.Reserves.remote
    if sheet and sheet.open and not sheet.locked then return L["Reserves open"], L["A reserve sheet is open. Send your reserves before the raid."] end
    local won = HSQ.Session:History()
    if won[1] and won[1].to == me and now - (won[1].t or 0) < 86400 then return L["You won loot"], HSQ.Items.Display(won[1].link) end
  end,
  -- Barracks: requests for help that are still open
  barracks = function(me)
    local open, mine = 0, 0
    for _, c in ipairs(HSQ.Contracts:All()) do
      if c.status == "open" then
        open = open + 1
        if type(c.accepted) == "table" and c.accepted[me] then mine = mine + 1 end
      end
    end
    if open < 1 then return nil end
    return string.format(L["Contracts: %d"], open),
      mine > 0 and Util.Plural(mine, L["You accepted 1 of them."], L["You accepted %d of them."]) or L["Guildmates are asking for help."]
  end,
  -- Adventurers' Gate: groups looking for players
  gate = function()
    local n = #HSQ.Finder:Posts()
    if n > 0 then return string.format(L["Groups: %d"], n), L["Guildmates are looking for a group right now."] end
  end,
  -- Artisan's Row: one of my own cooldowns is ready
  artisans = function(_, now)
    for _, p in ipairs(HSQ.Professions:Mine()) do
      for _, cd in ipairs(p.cds or {}) do
        if type(cd.ready) == "number" and cd.ready <= now then return L["Cooldown ready"], cd.name end
      end
    end
  end,
  -- Treasury: a store order of mine was handed over in the last three days
  treasury = function(me, now)
    for _, o in ipairs(HSQ.Crowns:Orders()) do
      if o.name == me and o.status == "filled" and now - o.t < 3 * 86400 then return L["Order filled"], L["A store order of yours was handed over."] end
    end
  end,
  -- Hall of Legends: a title changed hands in the last day
  heroes = function(me, now)
    local n = HSQ.Legends:RecentChanges(1)[1]
    if not n or now - n.time > 86400 then return nil end
    local title = L[n.def.title]
    local tip = n.from and string.format(L["%s took %s from %s"], n.to, title, n.from)
      or n.tie and string.format(L["%s now shares %s"], n.to, title)
      or string.format(L["%s took %s"], n.to, title)
    return n.to == me and L["Your new title"] or L["New title"], tip
  end,
  -- Game Hall: my turn at a table, or an invite waiting for an answer
  games = function()
    local Games = HSQ.Games
    if Games:MyTurn() then
      local opp = tostring(Games:Opponent() or "")
      if opp == Games.CPU then opp = L["Computer"] end
      return L["Your turn"], string.format(L["You against %s"], opp), true
    end
    local inv = Games:Invites()[1]
    if inv and type(inv.from) == "string" then
      return L["Game invite"], string.format(L["%s invites you to a game."], inv.from)
    end
  end,
  -- Officers' Quarters: things waiting for an officer (the providers answer nothing to anyone else)
  officers = function()
    local n = 0
    for _, provider in ipairs(HSQ.OfficerQueue or {}) do
      local ok, _, items = pcall(provider)
      if ok and type(items) == "table" then n = n + #items end
    end
    if n > 0 then return string.format(L["To do: %d"], n), L["Things waiting for an officer."] end
  end,
}

-- Be Prepared: when the War Room flies its flag for a coming raid, the flag's
-- tooltip also says what my raid checklist still misses, or what is still in
-- my bank.
local warroomFlag = Town.FLAG_SOURCES.warroom
Town.FLAG_SOURCES.warroom = function(me, now)
  local text, tip, urgent = warroomFlag(me, now)
  if not text then return nil end
  local Supplies = HSQ.Supplies
  local ok, st = pcall(function() return Supplies and Supplies.Status and Supplies:Status() end)
  if ok and type(st) == "table" then
    local missing, bank = tonumber(st.missing) or 0, tonumber(st.inBank) or 0
    local more
    if missing > 0 then
      more = Util.Plural(missing, L["1 required item is missing."], L["%d required items are missing."])
    elseif bank > 0 then
      more = L["Still in your bank"] .. ": " .. bank
    end
    if more then tip = (type(tip) == "string" and tip ~= "") and (tip .. "\n" .. more) or more end
  end
  return text, tip, urgent
end

function Town:Flags()
  local out = {}
  if not Settings:Get("spotlight") then return out end
  local me, now = HSQ.Members.me, Util.Now()
  for section, source in pairs(self.FLAG_SOURCES) do
    local ok, text, tip, urgent = pcall(source, me, now)
    if ok and type(text) == "string" and text ~= "" then
      out[section] = { text = text, tip = type(tip) == "string" and tip ~= "" and tip or nil, urgent = urgent and true or nil }
    end
  end
  return out
end

