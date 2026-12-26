-- GM SANDBOX: development builds only. The release packager leaves this file
-- out completely, so the public addon doesn't contain it.
--
-- Switched on by the separate Hearthsquare_Sandbox addon (installed only on the
-- developer's and testers' PCs). While on:
--   * every Guild Master / officer screen is unlocked for you (you act as rank 0,
--     or any rank you choose, to check what members see)
--   * all data goes to a separate saved file (HSQ_SandboxDB)
--   * NOTHING is sent to or accepted from other players
--   * a red banner shows on screen the whole time
local _, HSQ = ...
local Sandbox = HSQ:NewModule("Sandbox")
local L = HSQ.L

Sandbox.active = false
Sandbox.guildName = "Sandbox Guild"
Sandbox.rank = 0

local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local ZONES = { "Stormwind City", "Duskwood", "Elwynn Forest", "Westfall", "Ironforge", "Stranglethorn Vale",
  "Darkshire", "Lakeshire", "Booty Bay", "Blackrock Mountain", "Winterspring", "Tanaris" }
local START = { "Ael", "Bran", "Cor", "Dra", "El", "Fen", "Gor", "Hal", "Ith", "Jor", "Kel", "Lor", "Mor",
  "Nar", "Or", "Pel", "Quel", "Ror", "Syl", "Tor", "Ul", "Vel", "Wyn", "Yor", "Zan" }
local FINISH = { "ric", "wyn", "dor", "mir", "anna", "eth", "grim", "lia", "nor", "ra", "thas", "vin", "is" }
local RANK_NAMES = { [0] = "Guild Master", "Officer", "Veteran", "Raider", "Member", "Initiate", "Alt" }

-- Called by Hearthsquare_Sandbox before Hearthsquare starts.
function Sandbox:Prepare(db)
  self.active = true
  self.db = db
  db.sandbox = db.sandbox or {}
  self.rank = db.sandbox.rank or 0
  HSQ.DB:UseSandbox(db)
  HSQ.Comm.enabled = false
  HSQ.Sync.enabled = false
  HSQ.Members.ReadRows = function() return Sandbox:Rows() end
  self:UseDemoGuildInfo()
end

-- The demo guild's Message of the Day, Guild Information and guild log, in
-- place of the real guild's (like the roster). Kept in the sandbox save, so
-- editing them works too.
local DEMO_MOTD = "The Barrow Deeps on Friday at 8. Bring a flask and your best gear."
local DEMO_INFO = "Welcome to the Sandbox Guild.\n\nRaids: The Barrow Deeps on Friday, Hyjal Summit on Tuesday.\n"
  .. "Loot: reserve one item, Warmarks for the rest.\n\nAsk any officer for an invite to the raid team."
local DEMO_LOG = { -- kind, who (index in the demo roster, 0 = you), whom, rank, days ago
  { "invite", 0, 1, nil, 26 }, { "join", 1, nil, nil, 26 }, { "invite", 0, 2, nil, 21 }, { "join", 2, nil, nil, 21 },
  { "promote", 0, 1, "Officer", 18 }, { "invite", 1, 3, nil, 14 }, { "join", 3, nil, nil, 14 },
  { "promote", 1, 2, "Veteran", 9 }, { "invite", 1, 4, nil, 6 }, { "join", 4, nil, nil, 6 },
  { "demote", 0, 3, "Initiate", 4 }, { "invite", 2, 5, nil, 2 }, { "join", 5, nil, nil, 2 },
}

function Sandbox:UseDemoGuildInfo()
  local Info = HSQ.GuildInfo
  if not Info then return end
  local Util = HSQ.Util
  local function store() return self.db.sandbox end
  function Info:MOTD() return store().motd or DEMO_MOTD end
  function Info:Text() return store().infoText or DEMO_INFO end
  function Info:CanEditMOTD() return Sandbox.rank <= 1 end
  function Info:CanEditText() return Sandbox.rank <= 1 end
  function Info:SetMOTD(text)
    if not self:CanEditMOTD() then return false end
    store().motd = tostring(text or "")
    HSQ:Fire("GUILD_INFO_UPDATED")
    return true
  end
  function Info:SetText(text)
    if not self:CanEditText() then return false end
    store().infoText = tostring(text or "")
    HSQ:Fire("GUILD_INFO_UPDATED")
    return true
  end
  function Info:RequestLog() HSQ:Fire("GUILD_LOG_UPDATED") end
  function Info:Log(filter)
    if not store().members then Sandbox:Fill(40) end
    local members, me = store().members, HSQ.Members.me or "?"
    local function who(i)
      if i == 0 then return me end
      local m = i and members[i]
      return m and m.name or "?"
    end
    local out, now = {}, Util.Now()
    for i = #DEMO_LOG, 1, -1 do -- newest first, as the game gives its log
      local x = DEMO_LOG[i]
      local a, b = who(x[2]), who(x[3])
      local text = string.format(L[Info.LOG_TEXT[x[1]] or "%s %s"], a, b, tostring(x[4] or ""))
      local row = { kind = x[1], text = text, t = now - x[5] * 86400, a = a, b = b }
      if not filter or filter == "" or text:lower():find(filter:lower(), 1, true) then out[#out + 1] = row end
    end
    return out
  end
end

function Sandbox:Fill(count)
  count = math.max(1, math.min(count or 40, 1000))
  local members, used = {}, {}
  local seed = 7
  local function rand(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n + 1 end
  while #members < count do
    local name = START[rand(#START)] .. FINISH[rand(#FINISH)]
    if used[name] then name = name .. string.char(96 + rand(26)) end
    if not used[name] then
      used[name] = true
      local rank = (rand(100) <= 3) and 1 or (rand(100) <= 30 and 3 or (rand(100) <= 50 and 4 or 5))
      members[#members + 1] = {
        name = name, rank = rank, rankName = RANK_NAMES[rank], level = (rand(100) <= 45) and 60 or (10 + rand(50)),
        class = CLASSES[rand(#CLASSES)], zone = ZONES[rand(#ZONES)], online = rand(100) <= 25,
        mobile = rand(100) <= 3, status = 0, note = "", officerNote = "", points = rand(3000),
      }
    end
  end
  self.db.sandbox.members = members
  return #members
end

function Sandbox:Rows()
  if not self.db.sandbox.members then self:Fill(40) end
  local rows, sim = {}, self.sim
  for i, m in ipairs(self.db.sandbox.members) do
    local r = {}
    for k, v in pairs(m) do r[k] = v end
    -- while the demo replays past days, `sim` says who was online that day
    if sim then r.online = sim[m.name] or false end
    -- members marked away were last online that many days ago (the Inactive lists)
    if m.away and not r.online then r.lastOnline = HSQ.Util.Now() - m.away * 86400 end
    rows[i] = r
  end
  local me = HSQ.Members.me
  local classFile = UnitClass and select(2, UnitClass("player")) or "WARRIOR"
  rows[#rows + 1] = { name = me, rank = self.rank, rankName = RANK_NAMES[self.rank] or ("Rank " .. self.rank),
    level = UnitLevel and UnitLevel("player") or 60, class = classFile, zone = "Sandbox", online = true,
    status = 0, note = "", officerNote = "", points = 0 }
  return rows
end

function Sandbox:RankNames()
  local out = {}
  for k, v in pairs(RANK_NAMES) do out[k] = v end
  return out
end

function Sandbox:SetRank(rank)
  self.rank = rank
  self.db.sandbox.rank = rank
  HSQ.Members:Scan()
  HSQ:Fire("RIGHTS_CHANGED")
  self:UpdateBanner()
end

function Sandbox:Reset()
  for k in pairs(self.db) do self.db[k] = nil end
  HSQ:Print(L["Sandbox data cleared. Type /reload to start fresh."])
end

---------------------------------------------------------------------------
-- The red banner
---------------------------------------------------------------------------
function Sandbox:UpdateBanner()
  if not self.banner then return end
  local rankText = RANK_NAMES[self.rank] or ("Rank " .. self.rank)
  self.banner.text:SetText(string.format(L["SANDBOX: only you see this. Nothing is sent to other players. Acting as: %s (rank %d)"],
    rankText, self.rank))
end

function Sandbox:ShowBanner()
  local f = CreateFrame("Frame", "HearthsquareSandboxBanner", UIParent, "BackdropTemplate")
  f:SetPoint("TOP", UIParent, "TOP", 0, -4)
  f:SetSize(720, 24)
  f:SetFrameStrata("DIALOG")
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    f:SetBackdropColor(0.55, 0.02, 0.02, 0.9)
    f:SetBackdropBorderColor(1, 0.2, 0.2, 1)
  end
  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.text:SetPoint("CENTER")
  self.banner = f
  self:UpdateBanner()
end

---------------------------------------------------------------------------
-- Demo raid data: a raid team, past raids with attendance and bosses,
-- Warmarks, loot history, upcoming events with sign-ups and a reserve sheet.
---------------------------------------------------------------------------
local DEMO_TEAM = "tdemo1"
local DEMO_ITEMS = { 16800, 16805, 17076, 18814, 18821, 16901, 19137, 17063, 18820, 16866 }
local BOSSES = { { 3491, "Chillhowl" }, { 3484, "Amethrax" }, { 3486, "Elder Tangleclaw" }, { 3490, "Sonya Darkhallow" } }

local DAY, HOUR, MIN = 86400, 3600, 60
local QUALITY_HEX = { [1] = "ffffffff", [2] = "ff1eff00", [3] = "ff0070dd", [4] = "ffa335ee", [5] = "ffff8000" }

-- The game's own link when it has the item loaded, else a stand-in of the given quality.
local function itemLink(id, quality)
  local ok, _, link = false, nil, nil
  if C_Item and C_Item.GetItemInfo then ok, _, link = pcall(C_Item.GetItemInfo, id) end
  if ok and link then return link end
  return string.format("|c%s|Hitem:%d::::::::60:::::|h[Item %d]|h|r", QUALITY_HEX[quality or 4], id, id)
end

-- Every module stamps what it stores with HSQ.Util.Now(). back() runs one step
-- with that clock set back, so demo records go through the modules' own
-- functions and checks and still spread over the last hours and weeks.
local function back(seconds, fn, ...)
  local Util = HSQ.Util
  local real, shift = Util.Now, math.floor(seconds)
  Util.Now = function() return real() - shift end
  local ok, a, b = pcall(fn, ...)
  Util.Now = real
  if not ok then error(a, 0) end
  return a, b
end

local function pick(list, n, seed)
  local copy, out = {}, {}
  for i, v in ipairs(list) do copy[i] = v end
  for i = 1, math.min(n, #copy) do
    seed = (seed * 1103515245 + 12345) % 2147483648
    local j = seed % #copy + 1
    out[i] = table.remove(copy, j)
  end
  return out
end

function Sandbox:Demo()
  if not self.db.sandbox.members then self:Fill(40) end
  local Ledger, Teams, Events, Raids, Warmarks, Reserves = HSQ.Ledger, HSQ.Teams, HSQ.Events, HSQ.Raids, HSQ.Warmarks, HSQ.Reserves
  local me = HSQ.Members.me
  local names = {}
  for i = 1, 25 do names[i] = self.db.sandbox.members[i].name end
  local roster = { [me] = true }
  for _, n in ipairs(names) do roster[n] = true end
  names[#names + 1] = me
  Teams:Save({ id = DEMO_TEAM, name = "Main Raid", members = roster, leaders = { [me] = true }, charter = "bundle:sr_wm" })

  for r = 1, 3 do
    local id = "rdemo" .. r
    local present = pick(names, 20, r * 7)
    local late = pick(present, 3, r * 11)
    local early = {}
    for _, n in ipairs(present) do early[#early + 1] = n end
    for _ = 1, 2 do table.remove(early) end
    Ledger:Add("raid", { id = id, team = DEMO_TEAM, act = "start", zone = "The Barrow Deeps" })
    local first = {}
    local lateSet = {}
    for _, n in ipairs(late) do lateSet[n] = true end
    for _, n in ipairs(present) do if not lateSet[n] then first[#first + 1] = n end end
    Ledger:Add("att", { raid = id, names = first, bench = pick(names, 2, r * 13) })
    for _, b in ipairs(BOSSES) do
      Ledger:Add("boss", { raid = id, enc = b[1], name = b[2], diff = 9, size = 40, names = present })
    end
    Ledger:Add("att", { raid = id, names = early, bench = {} })
    Ledger:Add("raid", { id = id, act = "end" })
    if r < 3 then -- leave the last raid unpaid, so the Raid night tab shows its preview
      local raid = Raids:Get(id)
      if raid then Warmarks:Award(DEMO_TEAM, Raids.EarnedIn(raid, Warmarks:Config(DEMO_TEAM)), "Raid attendance", id) end
    end
  end

  for i = 1, 5 do
    local winner = names[(i * 5) % #names + 1]
    Ledger:Add("award", { team = DEMO_TEAM, raid = "rdemo1", item = DEMO_ITEMS[i], link = itemLink(DEMO_ITEMS[i]), to = winner,
      boss = i < 5 and (i < 3 and "Chillhowl" or "Amethrax") or nil, style = (i % 2 == 0) and "sr" or "wm", price = (i % 2 == 0) and 0 or 20 + i * 5,
      why = (i % 2 == 0) and "Reserved, roll 88" or "Most Warmarks" })
  end

  local now = HSQ.Util.Now()
  local base = date("*t", now + 86400)
  local e1 = Events:Save({ title = "The Barrow Deeps", team = DEMO_TEAM,
    when = time({ year = base.year, month = base.month, day = base.day, hour = 20, min = 0 }), roles = { tank = 2, heal = 5, dps = 13 } })
  local base2 = date("*t", now + 3 * 86400)
  Events:Save({ title = "Hyjal Summit", team = DEMO_TEAM,
    when = time({ year = base2.year, month = base2.month, day = base2.day, hour = 19, min = 30 }), roles = { tank = 1, heal = 3, dps = 8 } })
  local roles = { "tank", "heal", "dps", "dps", "dps", "heal", "dps" }
  local statuses = { "yes", "yes", "yes", "tentative", "yes", "bench", "no" }
  if e1 then
    for i, n in ipairs(pick(names, 18, 99)) do
      if n ~= me then
        Ledger:_AddAs(n, "signup", { event = e1.d.id, name = n, status = statuses[i % #statuses + 1], role = roles[i % #roles + 1] })
      end
    end
  end

  -- the open reserve sheet: a dozen raiders (half of them with two reserves), your own
  -- two, two hard reserves, and two priority lists for the loot master's desk
  Reserves:Open(DEMO_TEAM)
  for i, n in ipairs(pick(names, 12, 5)) do
    if n ~= me then
      Reserves:Add(n, itemLink(DEMO_ITEMS[i <= 6 and (i % 3) + 1 or (i % 6) + 4]))
      if i % 2 == 0 then Reserves:Add(n, itemLink(DEMO_ITEMS[(i % 5) + 5])) end
    end
  end
  Reserves:Add(me, itemLink(DEMO_ITEMS[4]))
  Reserves:Add(me, itemLink(DEMO_ITEMS[8]))
  Reserves:SetHard(itemLink(18563, 5), names[1])  -- Bindings of the Windseeker, for the main tank
  Reserves:SetHard(itemLink(17204, 5), names[12]) -- Eye of Sulfuras
  Ledger:Add("prio", { team = DEMO_TEAM, item = DEMO_ITEMS[8], names = { names[3], names[9], names[14] } })
  Ledger:Add("prio", { team = DEMO_TEAM, item = DEMO_ITEMS[9], names = { names[6], names[20], names[8], names[16] } })
  self:DemoGuild(names)
  self.db.sandbox.demo = true
  return true
end

-- The rest of the guild: news, chat, watch list, trials, bank, Crowns, store,
-- contracts, crafting, plans, wishlists, professions and records.
function Sandbox:DemoGuild(names)
  local Ledger, me = HSQ.Ledger, HSQ.Members.me
  local a, b, c, d = names[1], names[2], names[3], names[4]
  HSQ.News:Save({ title = "Welcome to Hearthsquare!", body = "Our guild now lives in town. Sign up for raids in the War Room and reserve loot in the Loot Office.", pinned = true })
  HSQ.News:Save({ title = "The Barrow Deeps tomorrow", body = "Bring flasks and food. Reserves lock at the pull." })
  -- (said seven hours ago, so that later chat follows in order)
  for i, line in ipairs({ "anyone up for Scholomance?", "need a healer for Strat", "grats on the drop!", "raid invites in 10 minutes", "lol" }) do
    back(7 * HOUR - i * 4 * MIN, HSQ.Chat.Add, HSQ.Chat, "GUILD", line, names[i])
  end
  back(7 * HOUR, HSQ.Chat.Add, HSQ.Chat, "OFFICER", "let's review the trials on Sunday", a)
  HSQ.Bounty:Add("Ninjathief", "ninja", "Rolled need on every BoE and left", nil, true)
  HSQ.Bounty:Add("Goldscam", "scam", "Asked for gold up front for a carry", nil, false)
  HSQ.Officer:StartTrial(d, 14, "Recruited from Trade")
  -- bank (as seen by you at a banker)
  Ledger:Add("bankgold", { by = me, gold = 48250000, net = { [a] = 1200000, [b] = 450000, [c] = -300000 } })
  Ledger:Add("banktab", { by = me, tab = 1, name = "Raid supplies", items = { [13444] = 40, [13446] = 25, [20747] = 12 } })
  Ledger:Add("banktab", { by = me, tab = 2, name = "Crafting", items = { [12360] = 8, [7078] = 15, [14047] = 120 } })
  -- Crowns, the store and an order
  -- (dated before Crowns.SET_FROM: from then on a free amount counts only from the Guild Master)
  back(math.max(3600, HSQ.Util.Now() - HSQ.Crowns.SET_FROM + 86400), HSQ.Crowns.Award, HSQ.Crowns, { [a] = 120, [b] = 80, [c] = 60, [me] = 150 }, "Helping the guild")
  HSQ.Crowns:SaveItem({ name = "Flask of the Titans", price = 60, kind = "goods", stock = 5 })
  HSQ.Crowns:SaveItem({ name = "Gold page frame", price = 40, kind = "cosmetic", key = "frame:gold" })
  HSQ.Crowns:SaveItem({ name = "An officer runs your dungeon", price = 100, kind = "custom" })
  local item = HSQ.Crowns:StoreItems()[1]
  if item then Ledger:_AddAs(a, "order", { id = "odemo1", name = a, item = item.id, qty = 1, price = item.price }) end
  -- contracts and crafting orders from guildmates
  Ledger:_AddAs(b, "contract", { id = "kdemo1", by = b, title = "Need help with Scholomance", cat = "dungeon", bounty = 20 })
  Ledger:_AddAs(c, "ctaccept", { id = "kdemo1", name = c })
  Ledger:_AddAs(a, "craft", { id = "wdemo1", by = a, what = "Flask of Supreme Power", reward = 15 })
  -- today's plans, wishlists and drops seen in dungeons
  local day = math.floor(HSQ.Util.Now() / 86400)
  Ledger:_AddAs(a, "plan", { name = a, day = day, acts = { { kind = "dungeon", what = "Scholomance", when = "evening" } }, role = "tank" })
  Ledger:_AddAs(b, "plan", { name = b, day = day, acts = { { kind = "raid", what = "The Barrow Deeps", when = "evening" } }, role = "heal" })
  Ledger:_AddAs(c, "wish", { name = c, list = { { id = 13398, src = "Scholomance" }, { id = 18814, src = "The Barrow Deeps" } } })
  Ledger:_AddAs(a, "drops", { by = a, zone = "Scholomance", items = { 13398, 13955, 14024 } })
  Ledger:_AddAs(b, "drops", { by = b, zone = "The Barrow Deeps", items = { 18814, 16800, 17076 } })
  Ledger:_AddAs(a, "wishlib", { id = "ldemo1", by = a, title = "Protection Warrior pre-raid", class = "Warrior", spec = "Protection", items = { 13398, 14024 } })
  -- professions and records shared by guildmates
  HSQ.Professions:Store(a, { Alchemy = { skill = 300, r = { 17636, 17637, 17187 }, o = {}, cd = { [17187] = HSQ.Util.Now() + 3600 } } })
  HSQ.Professions:Store(b, { Blacksmithing = { skill = 300, r = { 16969, 16985 }, o = {} } })
  HSQ.Heroes:Store(a, { hk = 1520, deaths = 210, quests = 640, pvpRank = 8 })
  HSQ.Heroes:Store(b, { hk = 880, deaths = 95, quests = 720, pvpRank = 5 })
  HSQ.Finder.posts.gdemo = { id = "gdemo", by = c, what = "Upper Blackrock Spire", need = { tank = 1, heal = 1 }, t = HSQ.Util.Now(), joins = {} }
end

---------------------------------------------------------------------------
-- The full demo guild (/hsq sandbox demo full): weeks of guild life on top of
-- the demo above, so every section and tab has something to show.
-- Nothing is written into saved data by hand: what you would do goes through
-- the modules' own functions (as the pretend Guild Master), what guildmates'
-- addons would send goes through Ledger:_AddAs and the modules' Store
-- functions, and past days are replayed through the fake roster.
-- The lists below are positional (who, when, text...) to stay compact; a
-- member number picks from the cast (level 60 members first), 0 is you.
---------------------------------------------------------------------------
local AWAY_DAYS = { 33, 38, 46, 61, 88 }           -- how long the inactive members have been gone
local PRESENCE = { [0] = 95, 88, 78, 68, 45, 28, 15 } -- chance (%) to be online on a day, by rank
local JOINERS = { -- name, class, level, joined (days ago), left (days ago), online now, trial note
  { "Tavrin", "ROGUE", 60, 27, 12, false, "Met in a Blackrock Depths group" },
  { "Osric", "PALADIN", 60, 26, nil, true, "Friend of a raider, asked in a whisper" },
  { "Maela", "PRIEST", 60, 17, nil, false, "Healer, answered the recruiting post" },
  { "Brynn", "HUNTER", 58, 5, nil, true, "Great with traps in Stratholme" },
}
local PAST_RAIDS = { -- days ago, id, zone, bosses { encounter, name }, loot { item, raider, style, price, why }
  { 27, "rdemo4", "The Barrow Deeps", { { 3491, "Chillhowl" }, { 3484, "Amethrax" } },
    { { 17109, 3, "sr", 0, "Reserved, roll 74" }, { 17069, 13, "wm", 30, "Most Warmarks" } } },
  { 20, "rdemo5", "The Barrow Deeps", { { 3491, "Chillhowl" }, { 3484, "Amethrax" }, { 3486, "Elder Tangleclaw" }, { 3490, "Sonya Darkhallow" } },
    { { 16805, 20, "sr", 0, "Reserved, roll 91" }, { 17105, 4, "wm", 35, "Most Warmarks" }, { 18832, 7, "sr", 0, "Reserved, only one" } } },
  { 19, "rdemo6", "Hyjal Summit", { { 3337, "Bandalar, Summit Guardian" } },
    { { 17078, 8, "wm", 25, "Most Warmarks" }, { 18813, 12, "sr", 0, "Reserved, roll 66" } } },
  { 13, "rdemo7", "Hyjal Summit", { { 3337, "Bandalar, Summit Guardian" }, { 3338, "Old Gloomlurker" }, { 3339, "Time-Lost Battalion" },
    { 3340, "Sylvestris and Stormwraith" }, { 3341, "Priestess of the Eclipse" }, { 3342, "The Restoration of Ala'ro" } },
    { { 17077, 6, "sr", 0, "Reserved, roll 58" }, { 17071, 10, "wm", 40, "Most Warmarks" }, { 16814, 16, "sr", 0, "Reserved, roll 83" } } },
  { 6, "rdemo8", "Hyjal Summit", { { 3337, "Bandalar, Summit Guardian" }, { 3338, "Old Gloomlurker" }, { 3339, "Time-Lost Battalion" },
    { 3340, "Sylvestris and Stormwraith" }, { 3341, "Priestess of the Eclipse" }, { 3342, "The Restoration of Ala'ro" },
    { 3343, "Tracker Stillwind" }, { 3344, "Ancient of Decay" } },
    { { 17103, 8, "wm", 45, "Most Warmarks" }, { 17072, 5, "sr", 0, "Reserved, roll 97" }, { 17065, 1, "wm", 30, "Most Warmarks" },
      { 18842, 9, "sr", 0, "Reserved, roll 41" } } },
}
local NEWS = { -- hours ago, heading, body
  { 19 * 24, "Bandalar is down!", "Our first Bandalar kill, on the second pull of the night. Thank you to everyone who farmed flasks and food, "
    .. "and to the healers who kept the tanks standing through phase three. We celebrate at the gates of Stormwind on Thursday at eight." },
  { 12 * 24, "New raid times from next week", "After the vote in the Tavern, raids move to Wednesday and Sunday: invites at 19:45, first pull at 20:00.\n\n"
    .. "Please sign up in the War Room as early as you can, so the raid leaders can plan the groups. If you cannot make a night, pick \"Can't come\" "
    .. "rather than leaving it empty. It really helps.\n\nStandby players earn the same Warmarks as everyone inside, and we rotate them in after the "
    .. "first few bosses. Reserves still lock at the first pull. Questions go to any officer." },
  { 6 * 24, "The bank is restocked", "Potions, flasks and oils are back in the raid supplies tab. Ask for what you need in the Treasury." },
  { 5, "Fishing contest on Sunday", "Meet at the Booty Bay docks at 14:00. The biggest fish wins 50 Crowns, and there is a prize for the oddest catch." },
}
local GUILD_CHAT = { -- member, line (oldest first)
  { 1, "good evening all" }, { 4, "evening! how did the Scholomance run go?" },
  { 1, "two wipes on Gandling, then a clean kill. no Headmaster's Charge though" },
  { 7, "does anyone have a spare Greater Fire Protection Potion for tomorrow?" },
  { 2, "there are 55 in the bank, raid supplies tab. just put in a request" }, { 7, "oh nice, thank you" },
  { 20, "ding! not far to 60 now" }, { 4, "grats!" }, { 3, "grats :)" }, { 12, "well done, mount time soon" },
  { 20, "thanks! only 40 gold short for the mount..." },
  { 5, "one more healer for Stratholme live side and we are full" }, { 11, "I can heal, give me two minutes to hearth" },
  { 5, "perfect, invite coming" }, { 6, "is the Bandalar party still on in Stormwind?" },
  { 2, "it starts again at eight, be at the gates" },
  { 14, "can anyone craft Flask of the Titans? I have the mats" },
  { 3, "check Artisan's Row, we have three alchemists with it" }, { 14, "found one, thanks" },
  { 8, "who took the last Arcanite Bar from the bank? no worries, just update the request list please" },
  { 10, "that was me, it is for the Lionheart Helm. the request is marked now" },
  { 13, "selling nothing, just here to say this guild is great" }, { 4, "aww" },
  { 15, "anyone up for Warsong Gulch tonight? we have four" }, { 12, "count me in after the dungeon" }, { 6, "me too" },
  { 1, "reminder: reserves for The Barrow Deeps lock at the first pull tomorrow" },
  { 16, "is it too late to sign up as standby?" }, { 1, "not at all, sign up in the War Room and pick Standby" },
  { 11, "Baron down! no mount, as usual" }, { 5, "run 37 without it. one day" },
  { 18, "does someone have a lockpicker around? I have three junkboxes" }, { 10, "bring them to Ironforge, I am at the bank" },
  { 20, "can a mage make me some water please? Stormwind" }, { 8, "on my way" },
  { 3, "thanks for the Scholomance run everyone, see you tomorrow" },
  { 2, "good night! flasks and food for tomorrow, please" }, { 7, "night all" },
}
local OFFICER_CHAT = { -- officer (0 = you), minutes ago, line
  { 1, 300, "Maela's trial ended three days ago. she has been to both raids, I vote we promote" },
  { 0, 296, "agreed, she is friendly and always on time" },
  { 2, 240, "there is a loot dispute on the Band of Accuria from last week, can someone look at it?" },
  { 1, 236, "I will take it. I think the reserve list was read wrong" },
  { 0, 150, "the bank is at 4825 gold. shall we add a second gold reward to the store?" },
  { 2, 147, "yes, 10 gold for repairs sounds good" },
  { 1, 40, "five members have been away for more than a month, see the inactive list" },
  { 0, 37, "leave them for now, two of them told me they are on holiday" },
}
local BANK_GOLD = { -- days ago, gold in the bank
  { 41, 3120 }, { 38, 3185 }, { 34, 3340 }, { 31, 3295 }, { 27, 3510 }, { 24, 3660 }, { 20, 3580 }, { 17, 3875 },
  { 13, 4040 }, { 10, 4215 }, { 8, 4130 }, { 6, 4390 }, { 4, 4555 }, { 2, 4690 }, { 1, 4760 },
}
local BANK_NET = { 250, 120, 85, 40, 15, -30, -75, -140 } -- who gave and took (gold), cast members 1 to 8
local BANK_TABS = { -- name, { item = count }
  { "Raid supplies", { [13446] = 60, [13444] = 85, [13452] = 40, [13510] = 6, [13512] = 4, [13511] = 5, [13457] = 55, [20750] = 18, [14530] = 80 } },
  { "Cloth and leather", { [2589] = 140, [2592] = 96, [4306] = 180, [4338] = 220, [14047] = 360, [8170] = 120, [17012] = 9, [14342] = 3 } },
  { "Metal and gems", { [2840] = 80, [3575] = 64, [3860] = 90, [12359] = 150, [12360] = 11, [17010] = 7, [17011] = 5, [7078] = 15 } },
  { "Herbs and enchanting", { [13468] = 4, [13463] = 120, [13465] = 60, [14344] = 26, [16203] = 18, [16204] = 95, [12811] = 8 } },
}
local BANK_REQUESTS = { -- member, hours ago, item, count, note, outcome ("given", "declined" or nil = waiting)
  { 6, 9 * 24, 13457, 10, "for my first Barrow Deeps run", "given" },
  { 10, 6 * 24, 12360, 1, "last bar for the Lionheart Helm", "given" },
  { 13, 4 * 24, 13468, 4, "for my own flasks", "declined" },
  { 7, 26, 13444, 5 }, { 14, 3, 14047, 40, "leveling First Aid" }, { 9, 1, 16204, 10, "to enchant the new tank gloves" },
}
local CROWN_AWARDS = { -- days ago, why, { member = Crowns } or a number for the whole cast
  { 26, "Donated raid consumables to the bank", { [1] = 40, [3] = 25, [8] = 30, [12] = 20 } },
  { 22, "Helped guildmates with their attunement quests", { [4] = 45, [10] = 45, [2] = 30 } },
  { 19, "First Bandalar kill: thank you all", 15 },
  { 15, "Ran three Scholomance groups for new members", { [5] = 50, [7] = 35 } },
  { 12, "Won the hide and seek in Stormwind", { [9] = 50 } },
  { 9, "Sorted and restocked the guild bank", { [6] = 40, [0] = 30 } },
  { 7, "Brought two new members to the guild", { [11] = 40 } },
  { 5, "Crafted gear for the raid", { [2] = 60, [13] = 45, [14] = 30 } },
  { 3, "Raid attendance this week", { [0] = 20, [1] = 20, [2] = 20, [3] = 20, [4] = 20, [5] = 20, [6] = 20, [7] = 20, [8] = 20, [9] = 20,
    [10] = 20, [15] = 20, [16] = 20 } },
  { 1, "Correction: last week's attendance was counted twice", { [16] = -20 } },
}
local STORE = { -- name, price, kind, stock, limit per person, description, cosmetic key
  { "Major Mana Potion x5", 15, "goods", 20, 4, "Five potions from the raid supplies tab." },
  { "Greater Fire Protection Potion x5", 20, "goods", 11, 2, "For The Barrow Deeps and Hyjal Summit." },
  { "Arcanite Bar", 45, "goods", 6, 1, "One bar from the guild bank, for your own crafting." },
  { "Runecloth Bag", 25, "goods", 8, 2 },
  { "50 gold toward your epic mount", 120, "gold", nil, 1, "Paid out by an officer at the bank." },
  { "Guild colors page frame", 35, "cosmetic", nil, nil, "A frame in the guild's colors for your social page.", "frame:guild" },
  { "Pick the next guild event", 80, "custom", nil, 1, "A fishing contest, hide and seek, a gnome race: your call." },
}
local ORDERS = { -- member, hours ago, store reward (number above), how many, note, outcome ("filled", "declined" or nil = waiting)
  { 2, 15 * 24, 5, 1, nil, "filled" }, { 5, 8 * 24, 3, 1, "for my Arcanite Reaper", "filled" },
  { 9, 4 * 24, 2, 3, "three packs please", "declined" }, { 4, 2 * 24, 6, 1 }, { 3, 20, 1, 2 }, { 12, 2, 4, 1 },
}
local BOUNTIES = { -- name, why, details, days ago, on the guild list, expires after (days)
  { "Lootgoblin", "toxic", "Blamed the healers for a whole Stratholme run, then left before the last boss", 16, true },
  { "Brokenpromise", "scam", "Took 30 gold for an enchant and logged off", 9, true, 60 },
  { "Afktank", "other", "Joined as the tank, went away for twenty minutes, twice", 4, true },
  { "Needroller", "ninja", "Rolled need on Dal'Rend's sword as a hunter", 2, false },
  { "Spamseller", "other", "Whispers gold offers every few minutes", 1, false },
}
local CONTRACTS = { -- member, days ago, what, category, bounty, takers, outcome ("done", "paid", "cancelled" or nil = open)
  { 5, 9, "Help me kill Araj the Summoner", "quest", 10, { 3, 8 }, "paid" },
  { 7, 6, "Attunement quest: the Jail Break escort", "attune", 15, { 1 }, "done" },
  { 12, 4, "A lockpicker for three junkboxes", "other", 0, {}, "cancelled" },
  { 16, 2, "Escort for the Tanaris turtle quest", "quest", 0, {} },
  { 10, 1, "Tank for a Dire Maul tribute run", "dungeon", 25, { 2 } },
  { 14, 0.2, "A summon to Winterspring for the flight path", "other", 5, {} },
}
local CRAFT_ORDERS = { -- member, days ago, what, reward, crafter, outcome
  { 9, 8, "Robe of the Archmage, all materials ready", 30, 3, "paid" },
  { 11, 5, "Two Flasks of the Titans for Sunday", 20, 1, "done" },
  { 6, 3, "Crusader on my new sword", 15, 7 },
  { 13, 2, "A new cloak before the weekend", 10 },
  { 15, 6, "A Mooncloth Bag", 12, nil, "cancelled" },
}
-- Recipes are the game's own spell numbers, so their names come from the game.
local RECIPES = {
  Alchemy = { 17635, 17636, 17637, 17638, 17187, 1244436, 17580, 17571, 17574, 17575, 17576, 17578, 11467, 17573, 17555, 11472, 22732,
    17570, 6624, 3175, 11479, 11480 },
  Blacksmithing = { 16729, 16746, 16741, 27829, 16994, 16990, 16970, 21161, 20872, 20873, 23636, 23637, 20876, 23650, 23652, 23653,
    27832, 16651, 16641, 22757 },
  Tailoring = { 18560, 18445, 18455, 18456, 18457, 18458, 18405, 18401, 26086, 26087, 20849, 20848, 23666, 23667, 22902, 22759, 22866,
    18454, 19435, 18406 },
  Enchanting = { 20034, 20032, 13898, 20029, 22749, 22750, 20025, 20010, 20036, 13890, 20014, 20017, 20011, 20026, 23800, 20033, 13947,
    23802, 20012, 25084 },
  Leatherworking = { 19084, 19097, 19093, 22927, 22727, 20854, 19085, 19058, 20855, 23707, 23710, 23709, 23708 },
  Engineering = { 22797, 22795, 22793, 19830, 22704, 23079, 23078, 12760, 19790, 23070, 19814, 19833, 23077, 24356 },
  Cooking = { 25659, 22761, 18243, 15933, 22480, 8238 },
}
-- What the gear recipes make (recipe = item), for "Upgrades for me".
local CRAFTED = {
  [16729] = 12640, [16746] = 12641, [16741] = 12639, [27829] = 22385, [16994] = 12784, [16990] = 12790, [21161] = 17193, [20872] = 16989,
  [20873] = 16988, [23636] = 19148, [23637] = 19164, [20876] = 17013, [23650] = 19170, [23652] = 19168, [23653] = 19169, [27832] = 22383,
  [18456] = 14154, [18457] = 14152, [18458] = 14153, [20849] = 16979, [20848] = 16980, [23666] = 19156, [23667] = 19165, [22902] = 18486,
  [22759] = 18263, [22866] = 18405, [18454] = 14146, [19435] = 15802, [19084] = 15063, [19097] = 15062, [19093] = 15138, [22927] = 18510,
  [20854] = 16983, [19085] = 15050, [20855] = 16984, [23707] = 19149, [23710] = 19163, [23709] = 19162, [23708] = 19157, [22797] = 18168,
  [22795] = 18282, [19833] = 16007, [24356] = 19999,
}
local CRAFTERS = { -- member, { profession, skill, first and last recipe known from the list above }...
  { 1, { "Alchemy", 300, 1, 22 }, { "Cooking", 300, 1, 6 } }, { 2, { "Blacksmithing", 300, 1, 20 } },
  { 3, { "Tailoring", 300, 1, 20 }, { "Enchanting", 285, 1, 15 } }, { 4, { "Alchemy", 290, 1, 14 } },
  { 5, { "Leatherworking", 300, 1, 13 } }, { 6, { "Engineering", 300, 1, 14 } }, { 7, { "Enchanting", 300, 1, 20 } },
  { 8, { "Blacksmithing", 275, 5, 20 } }, { 9, { "Tailoring", 262, 1, 10 } },
  { 10, { "Alchemy", 300, 1, 10 }, { "Engineering", 240, 5, 12 } }, { 11, { "Leatherworking", 281, 3, 11 } },
  { 12, { "Cooking", 300, 1, 6 }, { "Enchanting", 225, 10, 17 } }, { 13, { "Tailoring", 300, 1, 20 } },
  { 14, { "Blacksmithing", 300, 5, 17 } }, { 15, { "Alchemy", 245, 6, 20 } }, { 16, { "Engineering", 300, 1, 14 } },
}
local COOLDOWNS = { -- member, profession, recipe, ready in (hours; below zero = ready now)
  { 1, "Alchemy", 17187, 3.2 }, { 4, "Alchemy", 17187, -2 }, { 10, "Alchemy", 17187, 26 },
  { 3, "Tailoring", 18560, 52 }, { 13, "Tailoring", 18560, 11 }, { 9, "Tailoring", 18560, -5 },
}
local DROPS = { -- zone, raid, instance map, boss, items guildmates saw drop there
  { "The Barrow Deeps", true, 3052, "Chillhowl", { 17077, 17109, 16800, 16805, 18870 } },
  { "The Barrow Deeps", true, 3052, "Amethrax", { 17065, 17069, 17073, 18203, 16814 } },
  { "The Barrow Deeps", true, 3052, "Sonya Darkhallow", { 17105, 17066, 17071, 18832, 16813 } },
  { "The Barrow Deeps", true, 3052, "Umbrinoth", { 17103, 17072, 18842 } },
  { "The Barrow Deeps", true, 3052, "Elder Tangleclaw", { 18803, 18805, 18806, 18808, 18809, 18810, 18811, 18812, 19139, 19140 } },
  { "Hyjal Summit", true, 2981, "The Wild King", { 17076, 17102, 17104, 17106, 17107, 17063, 18814, 18816, 19137 } },
  { "Hyjal Summit", true, 2981, "Bandalar, Summit Guardian", { 17064, 17067, 17068, 17075, 17078, 18205, 18813, 17966 } },
  { "Scholomance", false, 289, "Darkmaster Gandling", { 13937, 13953, 13951, 13398 } },
  { "Scholomance", false, 289, "Ras Frostwhisper", { 13952, 14340, 18693 } },
  { "Scholomance", false, 289, "Jandice Barov", { 14541, 22394 } },
  { "Scholomance", false, 289, "Rattlegore", { 14538, 14539, 18686 } },
  { "Stratholme", false, 329, "Baron Rivendare", { 13335, 13340, 13346, 13505, 13345 } },
  { "Stratholme", false, 329, "Magistrate Barthilas", { 13376, 18727 } },
  { "Stratholme", false, 329, "Ramstein the Gorger", { 13373, 13515 } },
  { "Blackrock Spire", false, 229, "General Drakkisath", { 12592, 12602, 13141, 22269 } },
  { "Blackrock Spire", false, 229, "Warchief Rend Blackhand", { 12939, 12940, 12936, 12935 } },
  { "Blackrock Spire", false, 229, "The Beast", { 12731, 12967, 12968 } },
}
local MY_WISHES = { -- item, where it drops
  { 18814, "The Barrow Deeps" }, { 17063, "The Barrow Deeps" }, { 17102, "The Barrow Deeps" }, { 17068, "Hyjal Summit" }, { 18205, "Hyjal Summit" },
  { 13340, "Stratholme" }, { 12940, "Blackrock Spire" }, { 13953, "Scholomance" },
}
local PLANS = { -- member (0 = you), role, { activity, where, when }...
  { 0, "dps", { "dungeon", "Scholomance", "evening" }, { "dungeon", "Stratholme", "afternoon" }, { "pvp", "Warsong Gulch", "late" } },
  { 1, "tank", { "dungeon", "Scholomance", "evening" }, { "pvp", "Warsong Gulch", "late" } },
  { 2, "heal", { "dungeon", "Scholomance", "evening" } },
  { 3, "dps", { "dungeon", "Stratholme", "afternoon" }, { "dungeon", "Scholomance", "evening" } },
  { 4, "heal", { "dungeon", "Stratholme", "afternoon" } },
  { 5, "dps", { "dungeon", "Blackrock Spire", "now" }, { "pvp", "Warsong Gulch", "late" } },
  { 6, "dps", { "dungeon", "Blackrock Spire", "now" } },
  { 7, "heal", { "dungeon", "Blackrock Spire", "now" }, { "craft", "Enchanting, bring your materials", "evening" } },
  { 8, "tank", { "dungeon", "Stratholme", "afternoon" } },
  { 9, "dps", { "quest", "Winterspring", "afternoon" }, { "pvp", "Warsong Gulch", "late" } },
  { 10, "dps", { "quest", "Winterspring", "afternoon" } },
  { 23, "dps", { "level", "Stranglethorn Vale", "now" }, { "dungeon", "Scarlet Monastery", "evening" } },
  { 24, "tank", { "dungeon", "Scarlet Monastery", "evening" } },
  { 25, "heal", { "level", "Stranglethorn Vale", "now" } },
}
local LIBRARY = { -- member, name, class, spec, items
  { 4, "Holy Priest before raiding", "Priest", "Holy", { 13346, 18469, 22394, 14340, 13373, 18727 } },
  { 2, "Fury Warrior: Barrow Deeps and Hyjal Summit", "Warrior", "Fury", { 17076, 17068, 19137, 17063, 18821, 18832, 18205 } },
  { 6, "Flasks for Umbrinoth", nil, nil, { 16989, 16988, 19148, 15138, 18811, 17107 } },
}
local FINDER_POSTS = { -- member, minutes ago, what for, needed (tank, healer, damage), note
  { 5, 6, "Blackrock Spire, upper", 1, 1, 2, "Rend run, going now" },
  { 9, 21, "Winterspring elite quests", nil, 1, 1 },
  { 23, 38, "Scarlet Monastery, all wings", 1, nil, 2, "levels 34 to 40" },
}
-- Gear by class: the first raid set (head, shoulder, chest, wrist, hands, waist, legs, feet), then
-- neck, back, two rings, two trinkets, main hand, off hand and ranged (0 = nothing in that slot).
local SET_SLOTS, KIT_SLOTS = { 1, 3, 5, 9, 10, 6, 7, 8 }, { 2, 15, 11, 12, 13, 14, 16, 17, 18 }
local GEAR = { -- spec, role, race, race number, set, kit
  WARRIOR = { "Protection", "tank", "Human", 1, { 16866, 16868, 16865, 16861, 16863, 16864, 16867, 16862 },
    { 18404, 13340, 19325, 13098, 13965, 11815, 18832, 17066, 17072 } },
  PALADIN = { "Holy", "heal", "Dwarf", 3, { 16854, 16856, 16853, 16857, 16860, 16858, 16855, 16859 },
    { 17109, 18510, 19140, 19147, 17064, 12930, 17105, 17106, 0 } },
  HUNTER = { "Marksmanship", "dps", "NightElf", 4, { 16846, 16848, 16845, 16850, 16852, 16851, 16847, 16849 },
    { 18404, 17102, 19325, 13098, 13965, 11815, 18203, 0, 18713 } },
  ROGUE = { "Combat", "dps", "Gnome", 7, { 16821, 16823, 16820, 16825, 16826, 16827, 16822, 16824 },
    { 18404, 13340, 19325, 13098, 13965, 11815, 18816, 18805, 17069 } },
  PRIEST = { "Holy", "heal", "Human", 1, { 16813, 16816, 16815, 16819, 16812, 16817, 16814, 16811 },
    { 17109, 18510, 19140, 19147, 17064, 18469, 17105, 19142, 17077 } },
  SHAMAN = { "Restoration", "heal", "Dwarf", 3, { 16842, 16844, 16841, 16840, 16839, 16838, 16843, 16837 },
    { 17109, 18510, 19140, 19147, 17064, 12930, 17105, 17106, 0 } },
  MAGE = { "Frost", "dps", "Gnome", 7, { 16795, 16797, 16798, 16799, 16801, 16802, 16796, 16800 },
    { 17109, 17078, 19147, 19138, 18820, 12930, 17103, 19142, 17077 } },
  WARLOCK = { "Destruction", "dps", "Human", 1, { 16808, 16807, 16809, 16804, 16805, 16806, 16810, 16803 },
    { 17109, 17078, 19147, 19138, 18820, 12930, 17103, 19142, 17077 } },
  DRUID = { "Restoration", "heal", "NightElf", 4, { 16834, 16836, 16833, 16830, 16831, 16828, 16835, 16829 },
    { 17109, 18510, 19140, 19147, 17064, 12930, 17105, 19142, 0 } },
}
local PAGES = { -- about me, scene, backdrop, frame, a "Looking for" note
  { "Raid leader on Wednesdays and Sundays, fisherman the rest of the week. If you need a hand with a dungeon or an attunement, whisper me.",
    "town:stormwind", "stormwind", "gold", "A steady group for Dire Maul tribute runs." },
  { "I heal, I bake, and I always have spare water. Ask me about the Darkmoon Faire: I have opinions.", "town:ironforge", "ironforge", "slim" },
  { "With the guild since our first Deadmines run. Still looking for the other Dal'Rend sword.", "town:darkshire", "duskwood", "gold",
    "Dal'Rend's Tribal Guardian. Any day now." },
  { "Mostly here for the company and the bad jokes in the Tavern. Enchanter, so bring me your shards.", "town:bootybay", "eastern", "guild" },
  { "Night owl. I am usually online after ten and happy to run anything short.", "place:36", "deadmines", "slim",
    "Friends for late Stratholme runs." },
  { "Collector of pets, recipes and unfinished quests. I craft at cost for guildmates.", "town:goldshire", "stormwind", "gold" },
  { "New to raiding and loving it. Thank you all for being patient on my first Barrow Deeps run.", "town:lakeshire", "blackrock", "slim" },
  { "Alchemist with every flask recipe. Bring the herbs and the Black Lotus, I bring the cauldron.", "place:33", "scholomance", "guild",
    "Black Lotus, always." },
}
local LOOKING_FOR = "Looking for"
local PAGE_NOTES = { "Thanks for the Scholomance run!", "Best group leader in the guild. Do not tell the others.",
  "Your flasks saved the Umbrinoth attempt.", "Thank you for the bag, it was exactly what I needed.", "See you in Warsong Gulch tonight?",
  "Congratulations on the new helm!" }
local DISPUTES = { -- member, days ago, item, winner (raider), what went wrong, settled
  { 9, 11, 16800, 6, "I think the roll was read wrong, mine was 91", true },
  { 6, 4, 17063, 3, "Reserved three raids in a row, please check the sheet" },
}
local ABSENCES = { { 11, "Away until Sunday, visiting family" }, { 15, "No raids this week, exams" } }

-- Replay the last four weeks on the fake roster: who was online each day, recruits
-- joining (one leaves again) with their trials, promotions and level-ups. The roster
-- history, presence, last-seen times and inactive lists then fill in the real way.
local function demoRoster(self)
  local members, Officer = self.db.sandbox.members, HSQ.Officer
  local byName, steps = {}, {}
  for _, m in ipairs(members) do byName[m.name] = m end
  local function on(day, fn) steps[day] = steps[day] or {}; table.insert(steps[day], fn) end
  local function setRank(m, rank) m.rank, m.rankName = rank, RANK_NAMES[rank] end
  local gone = 0
  for i, m in ipairs(members) do
    if i > 25 and not m.online and m.rank >= 4 and gone < #AWAY_DAYS then gone = gone + 1; m.away = AWAY_DAYS[gone] end
  end
  for i, j in ipairs(JOINERS) do
    local name = j[1]
    if not byName[name] then
      on(j[4], function()
        members[#members + 1] = { name = name, rank = 5, rankName = RANK_NAMES[5], level = j[3], class = j[2], zone = ZONES[i],
          online = false, mobile = false, status = 0, note = "", officerNote = "", points = 400 + i * 310 }
        byName[name] = members[#members]
        Officer:StartTrial(name, i == 4 and 21 or 14, j[7])
      end)
      if j[5] then
        on(j[5] + 1, function() Officer:EndTrial(name, false) end)
        on(j[5], function()
          for k = #members, 1, -1 do if members[k].name == name then table.remove(members, k) end end
        end)
      elseif i == 2 then
        on(12, function() Officer:EndTrial(name, true); setRank(byName[name], 4) end)
      end
    end
  end
  local promoted, raised, levelled, capped = 0, false, 0, false
  local promoDays, levelDays = { 20, 9 }, { 22, 16, 11, 6, 2 }
  for i, m in ipairs(members) do
    if i <= 25 and m.level == 60 then
      if m.rank == 5 and promoted < #promoDays then promoted = promoted + 1; on(promoDays[promoted], function() setRank(m, 4) end)
      elseif m.rank == 4 and not raised then raised = true; on(14, function() setRank(m, 3) end) end
    end
    if not m.away then
      if m.level % 10 == 9 and levelled < #levelDays then levelled = levelled + 1; on(levelDays[levelled], function() m.level = m.level + 1 end)
      elseif m.level >= 55 and m.level < 59 and not capped then capped = true; on(4, function() m.level = 60 end) end
    end
  end
  for d = 29, 1, -1 do
    back(d * DAY, function()
      for _, fn in ipairs(steps[d] or {}) do fn() end
      local online = {}
      for i, m in ipairs(members) do
        local chance = (PRESENCE[m.rank] or 30) + (i * 13) % 31 - 15 + (m.online and 10 or 0)
        if not m.away and (i * 7919 + d * 104729 + i * d * 131) % 100 < chance then online[m.name] = true end
      end
      self.sim = online
      HSQ.Members:Scan()
    end)
  end
  self.sim = nil
  for _, j in ipairs(JOINERS) do if byName[j[1]] and not j[5] then byName[j[1]].online = j[6] end end
  HSQ.Members:Scan()
  return true
end

-- Who the rest of the demo is about: active members, level 60 first.
local function demoCast(self, me)
  local members = self.db.sandbox.members
  local cast, rest, officers, raiders = {}, {}, {}, {}
  for i, m in ipairs(members) do
    if i <= 25 then raiders[#raiders + 1] = m.name end
    if not m.away then
      if m.level == 60 then cast[#cast + 1] = m else rest[#rest + 1] = m end
      if m.rank <= 1 then officers[#officers + 1] = m.name end
    end
  end
  raiders[#raiders + 1] = me
  table.sort(rest, function(a, b) if a.level ~= b.level then return a.level > b.level end return a.name < b.name end)
  for _, m in ipairs(rest) do cast[#cast + 1] = m end
  local x = { me = me, cast = cast, raiders = raiders }
  function x.member(i) return cast[(i - 1) % #cast + 1] end
  function x.who(i) return i == 0 and me or x.member(i).name end
  function x.raider(i) return raiders[(i - 1) % #raiders + 1] end
  function x.officer(i) return i == 0 and me or officers[(i - 1) % math.max(#officers, 1) + 1] or me end
  return x
end

-- Earlier raid nights, so first kills, attendance, Warmarks and loot history span weeks.
local function demoRaids(x)
  local Ledger, Raids, Warmarks = HSQ.Ledger, HSQ.Raids, HSQ.Warmarks
  local team = HSQ.Util.DeepCopy(HSQ.Teams:Get(DEMO_TEAM))
  if team and type(team.members) == "table" then
    -- the recruits who stayed are on the raid team now
    for _, j in ipairs(JOINERS) do if not j[5] and HSQ.Members:Get(j[1]) then team.members[j[1]] = true end end
    HSQ.Teams:Save(team)
  end
  for r, raid in ipairs(PAST_RAIDS) do
    local days, id, bosses, loot = raid[1], raid[2], raid[4], raid[5]
    local present = pick(x.raiders, 20 + r, r * 23)
    for _, j in ipairs(JOINERS) do if j[4] > days and (j[5] or 0) < days then present[#present + 1] = j[1] end end
    local here = false
    for _, n in ipairs(present) do if n == x.me then here = true end end
    if not here then present[#present + 1] = x.me end -- the raid leader records the raid and is in it
    local onTime = {}
    for i, n in ipairs(present) do if i > 2 then onTime[#onTime + 1] = n end end
    local start = days * DAY
    local finish = start - (#bosses + 1) * 25 * MIN
    back(start, Ledger.Add, Ledger, "raid", { id = id, team = DEMO_TEAM, act = "start", zone = raid[3] })
    back(start - 5 * MIN, Ledger.Add, Ledger, "att", { raid = id, names = onTime, bench = pick(x.raiders, 2, r * 29) })
    for b, boss in ipairs(bosses) do
      back(start - b * 25 * MIN, Ledger.Add, Ledger, "boss", { raid = id, enc = boss[1], name = boss[2], diff = 9, size = 40, names = present })
    end
    back(finish, function()
      Ledger:Add("att", { raid = id, names = present, bench = {} })
      Ledger:Add("raid", { id = id, act = "end" })
      for k, l in ipairs(loot) do
        Ledger:Add("award", { team = DEMO_TEAM, raid = id, boss = bosses[(k - 1) % #bosses + 1][2], item = l[1], link = itemLink(l[1]), to = x.raider(l[2]), style = l[3], price = l[4], why = l[5] })
      end
      local done = Raids:Get(id)
      if done then Warmarks:Award(DEMO_TEAM, Raids.EarnedIn(done, Warmarks:Config(DEMO_TEAM)), "Raid attendance", id) end
    end)
  end
end

-- Town Hall: more news of different lengths (the older posts already read).
local function demoNews()
  local News = HSQ.News
  for i, p in ipairs(NEWS) do back(p[1] * HOUR, News.Save, News, { id = "ndemo" .. i, title = p[2], body = p[3] }) end
  local now = HSQ.Util.Now()
  for _, p in ipairs(News:Posts()) do
    if p.pinned or now - (p.t or now) > 5 * DAY then News:MarkRead(p) end
  end
end

-- Tavern: an evening of guild chat and some officer chat; the last lines are still unread.
local function demoChat(x)
  local Chat, n = HSQ.Chat, #GUILD_CHAT
  for i, c in ipairs(GUILD_CHAT) do
    back(math.floor((n - i) * 330 * MIN / n) + (i * 37) % 120 + 2 * MIN, Chat.Add, Chat, "GUILD", c[2], x.who(c[1]))
  end
  for _, c in ipairs(OFFICER_CHAT) do back(c[2] * MIN, Chat.Add, Chat, "OFFICER", c[3], x.officer(c[1])) end
  back(45 * MIN, Chat.MarkRead, Chat, "GUILD")
  back(2 * HOUR, Chat.MarkRead, Chat, "OFFICER")
end

-- Treasury: six weeks of gold readings, four bank tabs, requests, Crowns, the store and orders.
local function demoTreasury(x)
  local Ledger, Bank, Crowns, me = HSQ.Ledger, HSQ.Bank, HSQ.Crowns, x.me
  for i, g in ipairs(BANK_GOLD) do
    local by = x.who(i % 6 + 1)
    back(g[1] * DAY, Ledger._AddAs, Ledger, by, "bankgold", { by = by, gold = g[2] * 10000, net = { [by] = (i % 3 + 1) * 150000 } })
  end
  -- today's reading, by you: the same gold, with the month's givers and takers
  local net = { [me] = 600000 }
  for i, gold in ipairs(BANK_NET) do net[x.who(i)] = gold * 10000 end
  Ledger:Add("bankgold", { by = me, gold = 48250000, net = net })
  for tab, t in ipairs(BANK_TABS) do
    if tab == 1 then Ledger:Add("banktab", { by = me, tab = tab, name = t[1], items = t[2] })
    else local by = x.who(tab); Ledger:_AddAs(by, "banktab", { by = by, tab = tab, name = t[1], items = t[2] }) end
  end
  for i, r in ipairs(BANK_REQUESTS) do
    local name, id = x.who(r[1]), "qdemo" .. i
    back(r[2] * HOUR, Ledger._AddAs, Ledger, name, "bankreq", { id = id, name = name, item = r[3], count = r[4], note = r[5] })
    if r[6] then back(r[2] * HOUR / 2, Bank.Resolve, Bank, id, r[6] == "given") end
  end
  back(20 * MIN, Bank.Request, Bank, 13446, 5, "for Thursday's raid")

  for _, a in ipairs(CROWN_AWARDS) do
    local deltas = {}
    if type(a[3]) == "number" then
      for i = 1, math.min(16, #x.cast) do deltas[x.who(i)] = a[3] end
      deltas[me] = a[3]
    else
      for i, amount in pairs(a[3]) do deltas[x.who(i)] = (deltas[x.who(i)] or 0) + amount end
    end
    back(a[1] * DAY, Crowns.Award, Crowns, deltas, a[2])
  end
  for i, s in ipairs(STORE) do
    back((30 - i) * DAY, Crowns.SaveItem, Crowns, { id = "idemo" .. i, name = s[1], price = s[2], kind = s[3], stock = s[4], limit = s[5], desc = s[6], key = s[7] })
  end
  for i, o in ipairs(ORDERS) do
    local name, id, reward = x.who(o[1]), "odemo" .. (i + 1), STORE[o[3]]
    back(o[2] * HOUR, Ledger._AddAs, Ledger, name, "order", { id = id, name = name, item = "idemo" .. o[3], qty = o[4], price = reward[2] * o[4], note = o[5] })
    if o[6] then back(o[2] * HOUR / 2, Crowns.Resolve, Crowns, id, o[6] == "filled") end
  end
  -- your own orders: a flask (waiting for an officer) and a page frame (yours at once)
  for _, it in ipairs(Crowns:StoreItems()) do
    if it.name == "Flask of the Titans" then back(3 * HOUR, Crowns.Buy, Crowns, it.id, 1, "for Umbrinoth") end
    if it.key == "frame:gold" then back(6 * DAY, Crowns.Buy, Crowns, it.id, 1) end
  end
end

-- Barracks: the Bounty Board and contracts of every kind and state.
local function demoBarracks(x)
  local Ledger, Bounty, Contracts = HSQ.Ledger, HSQ.Bounty, HSQ.Contracts
  for i, b in ipairs(BOUNTIES) do
    local officer = x.officer(i)
    if b[5] and i % 2 == 0 and officer ~= x.me then
      -- an officer's addon added this one
      back(b[4] * DAY, function()
        Ledger:_AddAs(officer, "bounty", { name = b[1], cat = b[2], reason = b[3], expires = b[6] and (HSQ.Util.Now() + b[6] * DAY) or nil })
      end)
    else
      back(b[4] * DAY, Bounty.Add, Bounty, b[1], b[2], b[3], b[6], b[5])
    end
  end
  local function finish(id, pay)
    if not pay then return end
    for _, job in ipairs(Contracts:All()) do if job.id == id and job.status == "done" then Contracts:Pay(job, false) end end
  end
  for i, c in ipairs(CONTRACTS) do
    local by, id, ago, helpers = x.who(c[1]), "kdemo" .. (i + 1), c[2] * DAY, {}
    back(ago, Ledger._AddAs, Ledger, by, "contract", { id = id, by = by, title = c[3], cat = c[4], bounty = c[5] })
    for _, t in ipairs(c[6]) do
      helpers[#helpers + 1] = x.who(t)
      back(ago * 0.9, Ledger._AddAs, Ledger, x.who(t), "ctaccept", { id = id, name = x.who(t) })
    end
    if c[7] == "cancelled" then
      back(ago * 0.5, Ledger._AddAs, Ledger, by, "ctcancel", { id = id, by = by })
    elseif c[7] then
      back(ago * 0.6, Ledger._AddAs, Ledger, by, "ctdone", { id = id, by = by, helpers = helpers, grouped = true })
      back(ago * 0.4, finish, id, c[7] == "paid")
    end
  end
  -- one of your own: two guildmates took it and you confirmed it (not grouped any more, so it is flagged)
  local mine = back(3 * DAY, Contracts.Post, Contracts, "Upper Blackrock Spire for my key", "attune", nil, 20)
  if mine then
    local id = mine.d.id
    for _, t in ipairs({ 4, 6 }) do back(2.8 * DAY, Ledger._AddAs, Ledger, x.who(t), "ctaccept", { id = id, name = x.who(t) }) end
    back(1.5 * DAY, Contracts.Complete, Contracts, id, { x.who(4), x.who(6) })
  end
end

-- Artisan's Row: professions, shared recipes and cooldowns, crafting orders in every state.
-- Returns name -> professions, for the character sheets.
local function demoArtisans(x)
  local Ledger, Professions, Contracts, now = HSQ.Ledger, HSQ.Professions, HSQ.Contracts, HSQ.Util.Now()
  local sheets = {}
  for _, c in ipairs(CRAFTERS) do
    local name, profs = x.who(c[1]), {}
    sheets[name] = {}
    for p = 2, #c do
      local prof, skill, from, to = c[p][1], c[p][2], c[p][3], c[p][4]
      local known, outputs, cds = {}, {}, {}
      for k = from, math.min(to, #RECIPES[prof]) do
        local recipe = RECIPES[prof][k]
        known[#known + 1] = recipe
        if CRAFTED[recipe] then outputs[recipe] = CRAFTED[recipe] end
      end
      for _, cd in ipairs(COOLDOWNS) do
        if cd[1] == c[1] and cd[2] == prof then cds[cd[3]] = now + math.floor(cd[4] * HOUR) end
      end
      profs[prof] = { skill = skill, r = known, o = outputs, cd = cds }
      table.insert(sheets[name], { n = prof, r = skill, m = 300 })
    end
    back((c[1] * 7) % 50 * HOUR, Professions.Store, Professions, name, profs)
  end
  for i, c in ipairs(CRAFT_ORDERS) do
    local by, id, ago = x.who(c[1]), "wdemo" .. (i + 1), c[2] * DAY
    back(ago, Ledger._AddAs, Ledger, by, "craft", { id = id, by = by, what = c[3], reward = c[4] })
    if c[5] then back(ago * 0.9, Ledger._AddAs, Ledger, x.who(c[5]), "craftaccept", { id = id, name = x.who(c[5]) }) end
    if c[6] == "cancelled" then
      back(ago * 0.5, Ledger._AddAs, Ledger, by, "craftcancel", { id = id, by = by })
    elseif c[6] then
      back(ago * 0.6, Ledger._AddAs, Ledger, by, "craftdone", { id = id, by = by, crafter = x.who(c[5]) })
      if c[6] == "paid" then
        back(ago * 0.4, function()
          for _, job in ipairs(Contracts:CraftOrders()) do if job.id == id and job.status == "done" then Contracts:Pay(job, true) end end
        end)
      end
    end
  end
  local mine = back(1.2 * DAY, Contracts.PostCraft, Contracts, "Lionheart Helm, I have the Arcanite Bars", 25)
  if mine then back(1 * DAY, Ledger._AddAs, Ledger, x.who(2), "craftaccept", { id = mine.d.id, name = x.who(2) }) end
  return sheets
end

-- Adventurers' Gate: drops seen by guildmates (they also fill the Loot Atlas), wishlists
-- that overlap yours, today's plans, the list library and the group finder.
local function demoGate(self, x)
  local Ledger, Finder = HSQ.Ledger, HSQ.Finder
  local flat = {}
  for i, d in ipairs(DROPS) do
    local by = x.who(i % 9 + 1)
    back((i * 31) % 26 * DAY + i * HOUR, Ledger._AddAs, Ledger, by, "drops",
      { by = by, zone = d[1], boss = d[4], raid = d[2] or nil, map = d[3], items = d[5] })
    for _, id in ipairs(d[5]) do flat[#flat + 1] = { id = id, src = d[1] } end
  end
  local mine = {}
  for i, w in ipairs(MY_WISHES) do mine[i] = { id = w[1], src = w[2] } end
  back(4 * DAY, Finder.SaveWishlist, Finder, mine)
  for k = 1, math.min(10, #x.cast) do
    local name, list, seen = x.who(k), {}, {}
    local function want(w) if not seen[w.id] then seen[w.id] = true; list[#list + 1] = { id = w.id, src = w.src, rank = #list + 1 } end end
    want(mine[k % #mine + 1])
    for j = 0, 3 + k % 3 do want(flat[(k * 5 + j * 7) % #flat + 1]) end
    back(k * DAY, Ledger._AddAs, Ledger, name, "wish", { name = name, list = list })
  end
  -- two loot lists of your own (private, beside the Wishlist), one of them part collected
  local Lists = HSQ.Lists
  if Lists and Lists:Count() == 0 then
    Lists:Create("Pre-raid set", { 13340, 12940, 12939, 13098, 12587, 13142, 11684, 13953 })
    Lists:Create("The Barrow Deeps", { 16866, 16863, 17076, 18832, 18814, 17063, 18252, 18259, 18257 })
    Lists:SetGot(13340, true)
    Lists:SetGot(12587, true)
    Lists:SetGot(13953, true)
  end
  local day = math.floor(HSQ.Util.Now() / DAY)
  for _, p in ipairs(PLANS) do
    local acts = {}
    for a = 3, #p do acts[#acts + 1] = { kind = p[a][1], what = p[a][2], when = p[a][3] } end
    if p[1] == 0 then Finder:SetPlans(acts, p[2])
    else local name = x.who(p[1]); back(p[1] * 9 * MIN, Ledger._AddAs, Ledger, name, "plan", { name = name, day = day, acts = acts, role = p[2] }) end
  end
  for i, l in ipairs(LIBRARY) do
    local by = x.who(l[1])
    back(i * 6 * DAY, Ledger._AddAs, Ledger, by, "wishlib", { id = "ldemo" .. (i + 1), by = by, title = l[2], class = l[3], spec = l[4], items = l[5] })
  end
  back(2 * DAY, Finder.Publish, Finder, "My Barrow Deeps and Hyjal Summit wishlist")
  self:DemoPosts()
end

-- Hall of Heroes and the PvP tab: shared statistics for most members.
local function demoHeroes(self)
  for i, m in ipairs(self.db.sandbox.members) do
    if i % 7 ~= 0 then
      local hk = (m.level >= 20 and i % 4 ~= 0) and ((i * i * 97 + m.level * 13) % 4200 + 15) or nil
      back((i * 5) % 72 * HOUR, HSQ.Heroes.Store, HSQ.Heroes, m.name, { hk = hk, pvpRank = hk and math.min(11, 1 + math.floor(hk / 400)) or nil,
        deaths = m.level * 2 + (i * 53) % 140, quests = m.level * 11 + (i * 37) % 90 })
    end
  end
end

-- Hall of Legends: made-up game statistics (numbers, English names and the
-- game's categories) for most members and for you, read three times over the
-- last months, so every title has a holder and "this month" and "last month"
-- have something to show. Everything goes through Legends:Store, as a
-- guildmate's own addon would send it.
local LEGEND_CATS = { "Deaths", "Combat", "Quests and travel", "Wealth", "Consumables", "Social" }
local LEGEND_STATS = { -- key of Legends.STATS (or false), number, English name, category, about how much at level 60, gold
  { "deaths", 60, "Total deaths", 1, 260 }, { "drown", 112, "Deaths from drowning", 1, 9 },
  { "fatigue", 113, "Deaths from fatigue", 1, 4 }, { "fall", 114, "Deaths from falling", 1, 22 },
  { "fire", 115, "Deaths from fire and lava", 1, 7 }, { "hogger", 1717, "Deaths from Hogger", 1, 3 },
  { "dungeondeaths", 918, "Total deaths in 5-player dungeons", 1, 70 },
  { "pvpdeaths", 1501, "Total deaths from other players", 1, 120 },
  { false, 1229, "Resurrected by priests", 1, 45 },
  { "kills", 1198, "Creatures killed", 2, 42000 }, { "critters", 108, "Critters killed", 2, 310 },
  { "killingblows", 1487, "Total Killing Blows", 2, 900 }, { "hk", 588, "Total Honorable Kills", 2, 2400 },
  { "duelswon", 319, "Duels won", 2, 40 }, { "duelslost", 320, "Duels lost", 2, 35 },
  { "bgs", 839, "Battlegrounds played", 2, 160 }, { false, 1503, "Largest hit dealt", 2, 4200 },
  { "quests", 98, "Quests completed", 3, 1150 }, { "abandoned", 94, "Quests abandoned", 3, 60 },
  { "flights", 349, "Flight paths taken", 3, 780 }, { "dungeons", 932, "Total 5-player dungeons entered", 3, 210 },
  { "hearth", 353, "Hearthstones used", 3, 640 }, { "mounts", 339, "Mounts owned", 3, 6 },
  { "fish", 1456, "Fish caught", 3, 900 }, { false, 377, "Most factions at Exalted", 3, 3 },
  { "goldowned", 334, "Most gold ever owned", 4, 9000000, true }, { "goldlooted", 1457, "Gold looted", 4, 5200000, true },
  { "travelgold", 1146, "Gold spent on travel", 4, 380000, true }, { false, 753, "Gold from vendors", 4, 2600000, true },
  { "auctions", 329, "Auctions posted", 4, 420 }, { false, 330, "Auction purchases", 4, 150 },
  { "need", 1043, "Need rolls made on loot", 4, 190 }, { false, 1044, "Greed rolls made on loot", 4, 520 },
  { "epics", 341, "Epic items acquired", 4, 28 },
  { "food", 347, "Food eaten", 5, 1900 }, { "drinks", 346, "Beverages consumed", 5, 2300 },
  { "potions", 1774, "Health potions consumed", 5, 260 }, { "bandages", 345, "Bandages used", 5, 480 },
  { "healthstones", 812, "Healthstones used", 5, 75 }, { false, 811, "Flasks consumed", 5, 30 },
  { "hugs", 1045, "Number of hugs", 6, 55 }, { "summons", 2277, "Summons accepted", 6, 90 },
  { false, 1047, "Total cheers", 6, 130 }, { false, 1042, "Total times LOL'd", 6, 210 },
}

local function demoLegends(self)
  local Legends, Util = HSQ.Legends, HSQ.Util
  local demo = { names = {}, map = {}, cats = {}, money = {} }
  for i, name in ipairs(LEGEND_CATS) do demo.cats[i] = { id = i, name = name, stats = {} } end
  for _, s in ipairs(LEGEND_STATS) do
    demo.names[s[2]] = s[3]
    if s[1] then demo.map[s[1]] = s[2] end
    if s[6] then demo.money[s[2]] = true end
    table.insert(demo.cats[s[4]].stats, s[2])
  end
  Legends:UseDemo(demo)

  -- what member number i has of everything, at a share of today's numbers
  local function numbers(i, level, share, boost)
    local out = {}
    for j, s in ipairs(LEGEND_STATS) do
      local luck = ((i * 131 + j * 977 + i * j * 7) % 151) / 100 + 0.25
      local v = s[5] * (level / 60) ^ 1.5 * luck * ((boost and boost[s[1]]) or 1)
      -- the rare ones (Hogger, fatigue, mounts) are simply missing for some
      if s[5] < 30 and (i + j * 3) % 4 == 0 then v = 0 end
      v = math.floor(v * share + 0.5)
      if v > 0 then out[s[2]] = v end
    end
    return out
  end

  -- three readings: in the middle of the month before last, in the middle of last month, and lately
  local now = Util.Now()
  local thisMonth = Legends.MonthStart(Legends.MonthOf(now))
  -- bosses defeated in the Atlas's dungeons and raids: higher levels have been
  -- to more places, and nobody has been everywhere
  local places = {}
  local okIndex, idx = pcall(function() return HSQ.Atlas:Index() end)
  for _, inst in ipairs(okIndex and type(idx) == "table" and idx.list or {}) do
    if type(inst) == "table" and type(inst.name) == "string" and inst.name ~= HSQ.Atlas.WORLD then places[#places + 1] = inst.name end
  end
  local function runs(i, level, share)
    local out = {}
    for p, place in ipairs(places) do
      if (i * 7 + p * 3) % 4 ~= 0 and p <= math.floor(#places * level / 60 + 0.5) then
        local bosses = math.floor((1 + (i * 13 + p * 29) % 40) * share)
        if bosses >= 1 then out[place] = { b = bosses, d = 1 + bosses % 9 } end
      end
    end
    return Legends.PackRuns(out)
  end
  -- how they stand with twenty factions (standing 4 is neutral, 8 exalted)
  local function standings(i, level)
    local out = {}
    for f = 1, 20 do
      if (i + f) % 3 ~= 0 then
        local s = 4 + (i * 5 + f * 11) % 5
        if level < 60 and s > 6 then s = 6 end
        out[40 + f * 23] = s
      end
    end
    return out
  end
  local function readings(name, i, level, boost, lately)
    back(now - (thisMonth - 45 * DAY), function() Legends:Store(name, { t = Util.Now(), s = numbers(i, level, 0.70, boost), d = runs(i, level, 0.6) }) end)
    back(now - (thisMonth - 15 * DAY), function() Legends:Store(name, { t = Util.Now(), s = numbers(i, level, 0.82 + (i % 5) * 0.03, boost), d = runs(i, level, 0.8) }) end)
    back(math.max(0, math.min(lately, now - thisMonth - 60)), function() Legends:Store(name, { t = Util.Now(), s = numbers(i, level, 1, boost), d = runs(i, level, 1) }) end)
    -- (a few keep their reputations to themselves: the board is not everyone)
    if HSQ.Reputation and i % 5 ~= 0 then HSQ.Reputation:Store(name, { t = now - (i % 9) * HOUR, s = standings(i, level) }) end
  end
  local private = 0
  for i, m in ipairs(self.db.sandbox.members) do
    if i % 7 ~= 0 then
      readings(m.name, i, m.level or 60, nil, (i * 5) % 72 * HOUR)
    elseif private < 2 then
      -- two members keep their statistics private (the page counts them, and never lists them)
      private = private + 1
      HSQ.Ledger:_AddAs(m.name, "privacy", { name = m.name, off = { "stats" } })
    end
  end
  -- you: a homebody with a healthy appetite
  readings(HSQ.Members.me, 3, 60, { hearth = 3.2, food = 2.9, fish = 0.9 }, 0)
  return true
end

-- Friends Camp and member cards: character sheets (gear, race, spec, professions) for a dozen
-- members, social pages for eight of them, and a filled-in page with guestbook notes for you.
local function demoPages(x, sheets)
  local Pages, visited = HSQ.Pages, { 0.2, 1, 2, 3, 5, 8, 11, 15 }
  for i = 1, math.min(12, #x.cast) do
    local m = x.member(i)
    local g = GEAR[m.class]
    if g and m.level == 60 then
      local ago = (visited[i] or (i + 6)) * DAY
      back(ago, function()
        local slots = {}
        for k, slot in ipairs(SET_SLOTS) do slots[slot] = itemLink(g[5][k]) end
        for k, slot in ipairs(KIT_SLOTS) do if g[6][k] ~= 0 then slots[slot] = itemLink(g[6][k]) end end
        local profile = { gear = { slots = slots, ilvl = 64 + (i * 3) % 6, t = HSQ.Util.Now(), race = g[3], raceId = g[4], sex = 2 + i % 2,
          class = m.class, spec = g[1], level = m.level, ach = m.points, profs = sheets[m.name] } }
        local p = PAGES[i]
        if p then
          local blocks = { { type = "about" }, { type = "chars" }, { type = "showcase", items = { slots[16], slots[1], slots[13] } } }
          if p[5] then blocks[#blocks + 1] = { type = "text", title = LOOKING_FOR, text = p[5] } end
          blocks[#blocks + 1] = { type = "guestbook" }
          local notes = {}
          for k = 1, 1 + i % 3 do
            notes[k] = { from = x.who(i + k * 3), text = PAGE_NOTES[(i + k * 2) % #PAGE_NOTES + 1], t = HSQ.Util.Now() - k * 7 * HOUR }
          end
          profile.page = { bio = p[1], scene = p[2], bg = p[3], frame = p[4], visibility = "guild", blocks = blocks, guestbook = notes, kudos = 3 + (i * 5) % 14 }
          profile.pt = HSQ.Util.Now()
        end
        HSQ.Profiles:Store(m.name, profile, nil)
        HSQ.Ledger:_AddAs(m.name, "prof", { name = m.name, role = g[2], spec = g[1] })
      end)
    end
  end
  -- your own page, unless you have already written one in the sandbox
  local mine = HSQ.Util.DeepCopy(Pages:Mine())
  if (mine.bio or "") == "" then
    mine.bio = "I look after the guild bank and the raid schedule. My door in the Town Hall is always open, and so is my bag of spare potions."
    back(9 * DAY, Pages.SaveMine, Pages, mine)
    for k = 3, 1, -1 do back(k * 2 * DAY, Pages.AddNote, Pages, x.who(k * 2), PAGE_NOTES[k * 2]) end
    for k = 1, 5 do back(k * DAY, Pages.AddKudos, Pages, x.who(k)) end
  end
end

-- Officers' Quarters: loot disputes (one settled) and absence notes. Trials and the
-- inactive list come from the roster replay above.
local function demoOfficers(x)
  local Ledger = HSQ.Ledger
  for i, d in ipairs(DISPUTES) do
    local by, id = x.who(d[1]), "ddemo" .. i
    -- the same text the Loot Office writes: item -> winner: what went wrong (200 letters at most)
    local link = itemLink(d[3])
    local what = string.format("%s -> %s: %s", link, x.raider(d[4]), d[5])
    if #what > 200 then what = string.format("%s -> %s: %s", link:match("%[(.-)%]") or "?", x.raider(d[4]), d[5]) end
    back(d[2] * DAY, Ledger._AddAs, Ledger, by, "dispute", { id = id, by = by, what = what })
    if d[6] then back((d[2] - 1) * DAY, HSQ.Export.ResolveDispute, HSQ.Export, id) end
  end
  for _, a in ipairs(ABSENCES) do
    local name = x.who(a[1])
    back(2 * DAY, function() Ledger:_AddAs(name, "away", { name = name, note = a[2], t = HSQ.Util.Now() }) end)
  end
end

-- Group finder posts live in memory for an hour, so the full demo puts them back
-- after every reload. Yours goes through Finder:Post; guildmates' posts are placed
-- on the board the way the first demo post above is.
function Sandbox:DemoPosts()
  local Finder, x = HSQ.Finder, demoCast(self, HSQ.Members.me)
  if #x.cast == 0 then return end
  local now = HSQ.Util.Now()
  for i, p in ipairs(FINDER_POSTS) do
    local id = "gdemo" .. i
    Finder.posts[id] = { id = id, by = x.who(p[1]), what = p[3], need = { tank = p[4], heal = p[5], dps = p[6] }, note = p[7], t = now - p[2] * MIN, joins = {} }
  end
  local posted = false
  for _, p in pairs(Finder.posts) do if p.by == x.me then posted = true end end
  if not posted then
    local mine = Finder:Post("Stratholme, live side", { tank = 1, heal = 1 }, "Baron run after, if there is time")
    if mine then mine.joins[x.who(4)] = "heal" end
  end
  HSQ:Fire("FINDER_CHANGED")
end

-- Be Prepared: how ready each raider was on the past raid nights (written through
-- Prepared.Pack and the "prep" record, as a recorded night is), two rulings on the
-- guild's list and a few supply lines with one hand-out. All of it is sandbox data.
local PREP_MISSES = { { "13510" }, { "b13510", "13452" }, { "13446" }, { "13511", "b13511" }, { "b13452" } }
local PREP_YOU = { "r", "s", "r", "r", "r" } -- your nights, oldest first: a streak of three now
local function demoPrepared(x)
  local Ledger, Raids, Prepared, Supplies, Q = HSQ.Ledger, HSQ.Raids, HSQ.Prepared, HSQ.Supplies, HSQ.Quartermaster
  if not (Prepared and Prepared.Pack) then return end
  for r, raid in ipairs(PAST_RAIDS) do
    local days, id, bosses = raid[1], raid[2], raid[4]
    local rd = Raids:Get(id)
    local names = {}
    for _, n in ipairs(rd and rd.bosses[1] and rd.bosses[1].names or {}) do names[#names + 1] = n end
    if #names > 0 then
      local night = { raid = id, pulls = #bosses + 2, who = {}, bosses = {} }
      local letters = {}
      for i, name in ipairs(names) do
        local h = (i * 7 + r * 13) % 10
        local letter = h <= 1 and "s" or (h == 2 and "u" or "r")
        if name == x.me then letter = PREP_YOU[r] or "r" end
        letters[name] = letter
        local w = {}
        if letter == "s" then w.s, w.miss = 1, PREP_MISSES[(i + r) % #PREP_MISSES + 1]
        elseif letter == "u" then w.u = 1
        else w.r = 1 end
        night.who[name] = w
      end
      for b, boss in ipairs(bosses) do
        local st = {}
        for _, name in ipairs(names) do st[name] = letters[name] end
        night.bosses[b] = { n = boss[2], c = 1 + (b + r) % 2, st = st }
      end
      local d = Prepared.Pack(night)
      -- written a little before the raid ended, as the recorder's addon does
      if d then back(days * DAY - (#bosses + 1) * 25 * MIN + 2 * MIN, Ledger.Add, Ledger, "prep", d) end
    end
  end
  -- two rulings on the guild's list
  back(4 * DAY, Supplies.SetGuildLine, Supplies, Supplies.ALL, 13510, 1, "required")
  back(4 * DAY, Supplies.SetGuildLine, Supplies, Supplies.ALL, 13446, 5, "recommended")
  -- supply lines: two members, you, and one hand-out
  if Q then
    back(3 * DAY, Q.SetLine, Q, x.who(1), 13510, 1)
    back(3 * DAY, Q.SetLine, Q, x.who(2), 13452, 2)
    back(3 * DAY, Q.SetLine, Q, x.me, 13511, 2)
    back(2 * DAY, Q.RecordDelivery, Q, x.who(1), { [13510] = 1 })
  end
end

function Sandbox:DemoFull()
  local box = self.db.sandbox
  if box.full then
    -- a demo guild built before Be Prepared existed gets its records now
    if not box.prepared then
      local ok, err = pcall(function() demoPrepared(demoCast(self, HSQ.Members.me)) end)
      if not ok then geterrorhandler()("Hearthsquare sandbox demo (prepared): " .. tostring(err)) end
      box.prepared = true
    end
    -- a demo guild built before the Hall of Legends existed gets its statistics now
    if not box.legends then
      local ok, err = pcall(demoLegends, self)
      if not ok then geterrorhandler()("Hearthsquare sandbox demo (legends): " .. tostring(err)) end
      box.legends = true
    end
    self:DemoPosts()
    return false
  end
  local built = box.demo
  for _, t in ipairs(HSQ.Teams:All()) do if t.id == DEMO_TEAM then built = true end end
  if not built then self:Demo() end
  local me = HSQ.Members.me
  -- one section failing (say, after a change elsewhere) must not stop the others
  local function run(what, fn, ...)
    local ok, a = pcall(fn, ...)
    self.sim = nil
    if not ok then geterrorhandler()("Hearthsquare sandbox demo (" .. what .. "): " .. tostring(a)) return nil end
    return a
  end
  if run("roster", demoRoster, self) == nil then HSQ.Members:Scan() end -- (stopped half-way: back to today's roster)
  local x = demoCast(self, me)
  if #x.cast == 0 then return false end
  run("raids", demoRaids, x)
  run("prepared", demoPrepared, x)
  box.prepared = true
  run("news", demoNews)
  run("chat", demoChat, x)
  run("treasury", demoTreasury, x)
  run("barracks", demoBarracks, x)
  local sheets = run("artisans", demoArtisans, x) or {}
  run("gate", demoGate, self, x)
  run("heroes", demoHeroes, self)
  run("legends", demoLegends, self)
  box.legends = true
  run("pages", demoPages, x, sheets)
  run("officers", demoOfficers, x)
  box.full = true
  return true
end

-- A live loot session with responses already coming in.
function Sandbox:DemoLoot()
  local Session = HSQ.Session
  if not Session:Start(DEMO_TEAM) then Session:Start() end
  local s = Session.current
  local names = {}
  for i = 1, 12 do names[i] = self.db.sandbox.members[i].name end
  local tiers = { "ms", "ms", "os", "ms", "pass", "ms", "cosmetic", "ms" }
  for k, id in ipairs({ DEMO_ITEMS[2], DEMO_ITEMS[3], DEMO_ITEMS[4] }) do
    local i = Session:AddItem(itemLink(id))
    if i then
      for j, n in ipairs(pick(names, 6, k * 17)) do
        Session:SetResponse(i, n, { tier = tiers[j % #tiers + 1], roll = ((k * 31 + j * 17) % 100) + 1 })
      end
      local reservers = HSQ.Reserves:Streaks(s.team, id)
      for n in pairs(reservers) do Session:OnSystemMessage(string.format("%s rolls %d (1-100)", n, (#n * 13) % 100 + 1)) end
    end
  end
  HSQ.LootFrames:ShowSession()
end

---------------------------------------------------------------------------
-- Checking the themes together (/hsq sandbox themes [key])
---------------------------------------------------------------------------
-- Every contrast the themes promise: each ink on its surface, each plate's ink on
-- its plate, and the disabled ink on the dimmed plate. Returns the failures as
-- lines ({} when every theme passes) and how many pairs were checked.
function Sandbox:ThemeFailures()
  local Themes, P = HSQ.Themes, HSQ.Palette
  local out, checked = {}, 0
  local function check(theme, what, a, b, need)
    checked = checked + 1
    local c = P.Contrast(a, b)
    if c < need then
      out[#out + 1] = string.format(L["%s: %s reaches %.1f, needs %.1f"], theme.label, what, c, need)
    end
  end
  for _, theme in ipairs(Themes:List()) do
    for _, ink in ipairs(Themes.INKS) do
      check(theme, "ink." .. ink, theme.ink[ink], theme.page, ink == "gold" and 3 or 4.5)
      check(theme, "darkInk." .. ink, theme.darkInk[ink], theme.dark, 4.5)
    end
    for _, look in ipairs(Themes.PLATES) do
      check(theme, "plateInk." .. look, theme.plateInk[look], theme.plateColor[look], 4.5)
      check(theme, "plateDisabled." .. look, theme.plateDisabled[look], Themes:DisabledPlate(theme, look), 3)
    end
  end
  return out, checked
end

-- Print the report, then pick the next theme (or the named one) for after /reload.
function Sandbox:ThemeCheck(arg)
  local Themes, Settings = HSQ.Themes, HSQ.Settings
  local failures, checked = self:ThemeFailures()
  HSQ:Print(string.format(L["Theme check: %d themes, %d color pairs."], #Themes:List(), checked))
  for _, line in ipairs(failures) do HSQ:Print("|cffff4040" .. line .. "|r") end
  if #failures == 0 then HSQ:Print("|cff40ff40" .. L["All themes pass."] .. "|r") end
  local list = Themes:List()
  local chosen
  arg = (arg or ""):lower()
  if arg ~= "" then
    chosen = Themes:Get(arg)
    if not chosen then
      local keys = {}
      for _, t in ipairs(list) do keys[#keys + 1] = t.key end
      HSQ:Print(string.format(L["No theme called %s. The themes: %s"], arg, table.concat(keys, ", ")))
      return false
    end
  else
    local now = Settings:Get("theme")
    for i, t in ipairs(list) do
      if t.key == now then chosen = list[i % #list + 1] end
    end
    chosen = chosen or list[1]
  end
  Settings:Set("theme", chosen.key)
  HSQ:Print(string.format(L["Next theme: %s. Type /reload to see it, then open the Hub, a list page and the loot pop-up."], L[chosen.label]))
  return chosen.key
end

---------------------------------------------------------------------------
-- /hsq sandbox ...
---------------------------------------------------------------------------
local function slash(rest)
  local word, arg = rest:match("^(%S*)%s*(.-)$")
  word = (word or ""):lower()
  if word == "fill" then
    local n = Sandbox:Fill(tonumber(arg) or 40)
    HSQ.Members:Scan()
    HSQ:Print(string.format(L["Sandbox guild now has %d fake members."], n))
  elseif word == "rank" and tonumber(arg) then
    Sandbox:SetRank(math.max(0, math.min(9, math.floor(tonumber(arg)))))
    HSQ:Print(string.format(L["You now act as rank %d."], Sandbox.rank))
  elseif word == "reset" then
    Sandbox:Reset()
  elseif word == "demo" and arg:lower() == "full" then
    if Sandbox:DemoFull() then
      HSQ:Print(L["The full demo guild is ready: weeks of raids, news, chat, bank, Crowns, contracts, crafting, plans, records and pages. Open any section."])
    else
      HSQ:Print(L["The full demo guild is already there. Type /hsq sandbox reset and /reload to start again."])
    end
  elseif word == "demo" then
    Sandbox:Demo()
    HSQ:Print(L["Demo raid data added: a raid team, 3 past raids, Warmarks, loot history, 2 events with sign-ups and an open reserve sheet. Open the War Room and Loot Office."])
  elseif word == "themes" then
    Sandbox:ThemeCheck(arg)
  elseif word == "loot" then
    Sandbox:DemoLoot()
    HSQ:Print(L["Demo loot session started, with responses coming in."])
  else
    HSQ:Print(L["Sandbox commands:"])
    HSQ:Print("  /hsq sandbox fill <n> - " .. L["make n fake guild members (up to 1000)"])
    HSQ:Print("  /hsq sandbox rank <n> - " .. L["act as rank n (0 = Guild Master) to see what that rank sees"])
    HSQ:Print("  /hsq sandbox demo - " .. L["add demo raid data (team, raids, Warmarks, events, reserves)"])
    HSQ:Print("  /hsq sandbox demo full - " .. L["the demo plus weeks of guild life, so every section and tab is filled"])
    HSQ:Print("  /hsq sandbox loot - " .. L["start a demo loot session"])
    HSQ:Print("  /hsq sandbox themes [name] - " .. L["check every theme's colors, then switch to the next theme (or the named one)"])
    HSQ:Print("  /hsq sandbox reset - " .. L["clear all sandbox data"])
  end
end

function Sandbox:OnEnable()
  if not self.active then return end
  self:ShowBanner()
  HSQ:RegisterSlash("sandbox", slash, L["GM test sandbox (development builds only)"])
  HSQ.Members:Scan()
  HSQ:Print(L["Sandbox is ON. Nothing you do is sent to other players."])
  -- ask the game to load the demo's items now, so their real names and links are there when the demo is built
  if C_Item and C_Item.RequestLoadItemDataByID then
    local function load(id) if type(id) == "number" and id > 0 then pcall(C_Item.RequestLoadItemDataByID, id) end end
    for _, id in ipairs(DEMO_ITEMS) do load(id) end
    for _, g in pairs(GEAR) do
      for _, id in ipairs(g[5]) do load(id) end
      for _, id in ipairs(g[6]) do load(id) end
    end
    for _, d in ipairs(DROPS) do for _, id in ipairs(d[5]) do load(id) end end
  end
  -- the group finder board is not saved: put the full demo's posts back after a reload
  if self.db.sandbox.full then C_Timer.After(3, function() Sandbox:DemoPosts() end) end
end
