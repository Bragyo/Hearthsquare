-- Banners over Azeroth, the war game of the Game Hall: whose war is on, where it is
-- kept, what it was worth, and the way to the other players. The rules are in
-- Games/BannersRules.lua, the table of two to four players in Games/BannersTable.lua,
-- the board and the window in UI/Banners*.lua.
--
--   Banners.game   the war on the table (mine against the computer, or with guildmates)
--   Banners:Start(draft) / :Resume() / :GiveUp()     a war of my own; it is saved
--   Banners:Host(draft, players, opts) / :Invite(name, seat) / :Accept() / :Decline() / :Leave()
-- HSQ:Fire("BANNERS_CHANGED", what): "war", "move", "ready", "invite", "ended"
--
-- A war against the computer survives a reload and a logout. A war with guildmates
-- lives as long as the table master stays in the game.
-- Message: BW (whispers only; Games/BannersTable.lua says what is in it).
-- Message: BH "I have the game": { v = 1, a = answer me, c = class, l = level }.
--
-- The separate addon "Banners over Azeroth" is built from this very file (banners/build.js).
-- It sets Banners.open: there anybody with the game may play, guild or not. When both are
-- installed, Hearthsquare's own game steps aside for it (Banners:StepAside).
local _, HSQ = ...
local Banners = HSQ:NewModule("Banners")
local Rules, Table, Data = HSQ.BannersRules, HSQ.BannersTable, HSQ.BannersData
local Util, L, Settings = HSQ.Util, HSQ.L, HSQ.Settings

Banners.MSG, Banners.HELLO = "BW", "BH"
Banners.open = false -- (the separate addon: not only guildmates)
Banners.MODES = { "cities", "short", "alliance", "secret", "last" }
Banners.RACES = { "human", "dwarf", "nightelf", "gnome", "orc", "troll", "tauren", "undead" }
Banners.HOME = { human = 1429, dwarf = 1426, gnome = 1426, nightelf = 1438, orc = 1411, troll = 1411, tauren = 1412, undead = 1420 }
Banners.HORDE = { orc = true, troll = true, tauren = true, undead = true }
Banners.TURN, Banners.DEFEND = 90, 5 -- seconds of a turn and of a defender's throw

local node -- my end of the guild table

local function fire(what, extra) HSQ:Fire("BANNERS_CHANGED", what, extra) end

---------------------------------------------------------------------------
-- What is kept (for the character)
---------------------------------------------------------------------------
local function store()
  local char = HSQ.DB.char
  if type(char.banners) ~= "table" then char.banners = {} end
  local b = char.banners
  if type(b.opts) ~= "table" then b.opts = {} end
  if type(b.record) ~= "table" then b.record = {} end
  return b
end

-- Choices of the player. speed: "slow", "normal", "fast"; back: open again after a fight;
-- moves: figures and dice move; tell: big moments in guild chat (the table master's), off
-- until the player wants it: no guild chat by surprise.
local DEFAULT = { speed = "normal", back = true, moves = true, tell = false, defend = false }
function Banners:Opt(key)
  local v = store().opts[key]
  if type(v) ~= type(DEFAULT[key]) then return DEFAULT[key] end
  return v
end
function Banners:SetOpt(key, value)
  if DEFAULT[key] == nil or type(value) ~= type(DEFAULT[key]) then return end
  store().opts[key] = value
  fire("options")
end

-- The war being set up: the way to play, the map, the armies, the computer's levels.
local MAPS = { world = 4, ["1414"] = 3, ["1415"] = 3 }
function Banners.Seats(map) return MAPS[map] or 4 end
function Banners.OnMap(race, map)
  local home = Data.ZONES[Banners.HOME[race] or 0]
  return home ~= nil and (map == "world" or tostring(home.map) == map)
end

-- Makes a setup that can be played: every army has its own capital on this map, and
-- for two sides both sides are there. Seat 1 keeps its race wherever it can.
function Banners.Repair(d)
  local out = { mode = "cities", map = "world", races = {}, levels = {}, seats = 4 }
  if type(d) ~= "table" then d = {} end
  for _, m in ipairs(Banners.MODES) do if d.mode == m then out.mode = m end end
  if MAPS[d.map] then out.map = d.map end
  local n = tonumber(d.seats) or 4
  out.seats = math.max(2, math.min(Banners.Seats(out.map), math.floor(n)))
  local taken, sides = {}, {}
  local function free(race) return Banners.HOME[race] and Banners.OnMap(race, out.map) and not taken[Banners.HOME[race]] end
  local function take(i, race)
    out.races[i] = race
    taken[Banners.HOME[race]] = true
    sides[Banners.HORDE[race] and 2 or 1] = true
  end
  for i = 1, out.seats do
    local want = type(d.races) == "table" and d.races[i]
    -- the last seat of a war of two sides belongs to the side that has nobody yet
    local need = out.mode == "alliance" and i == out.seats and not (sides[1] and sides[2]) and (sides[1] and 2 or 1) or nil
    local function fits(race) return free(race) and (not need or (Banners.HORDE[race] and 2 or 1) == need) end
    if not fits(want) then
      want = nil
      local other = i % 2 == 0 -- (so a new table has both sides)
      for pass = 1, 2 do
        for _, race in ipairs(Banners.RACES) do
          if not want and fits(race) and (pass == 2 or (Banners.HORDE[race] or false) == other) then want = race end
        end
      end
    end
    if want then take(i, want) end
  end
  for i = 1, 4 do
    local l = type(d.levels) == "table" and d.levels[i]
    out.levels[i] = (l == "easy" or l == "hard") and l or "normal"
  end
  return out
end

local MY_RACE = { Human = "human", Dwarf = "dwarf", NightElf = "nightelf", Gnome = "gnome", Orc = "orc", Troll = "troll", Tauren = "tauren", Scourge = "undead" }
function Banners:Draft()
  local b = store()
  if type(b.draft) ~= "table" then
    local ok, _, race = pcall(_G.UnitRace or function() end, "player")
    b.draft = { races = { ok and MY_RACE[race] or "human" } }
  end
  b.draft = Banners.Repair(b.draft)
  return b.draft
end
function Banners:SetDraft(d)
  store().draft = Banners.Repair(d)
  return store().draft
end

---------------------------------------------------------------------------
-- A war of my own
---------------------------------------------------------------------------
function Banners:Start(draft)
  if node and node.game then return nil, "busy" end
  local d = Banners.Repair(draft or self:Draft())
  local levels = {}
  for i = 1, #d.races do levels[i] = d.levels[i] end
  local game, why = Rules.new({ mode = d.mode, map = d.map, races = d.races, levels = levels, humans = { [1] = true },
    manualDefense = self:Opt("defend") })
  if not game then return nil, why end
  game.localSeat = 1
  self.game = game
  self:Save()
  fire("war")
  return game
end

-- The saved war, checked and ready to go on; nil when there is none.
function Banners:Resume()
  if self.game then return self.game end
  local b = store()
  if type(b.war) ~= "table" then return nil end
  local ok, game = pcall(Rules.load, b.war)
  if not ok or not game then b.war = nil; return nil end
  game.localSeat = 1
  self.game = game
  return game
end

function Banners:Save()
  local g = self.game
  if not g or g.network or not g.save then return end
  local s = g.save()
  store().war = s.state.phase ~= "finished" and s or nil
end

-- Is a war of mine waiting to go on?
function Banners:Waiting()
  if self.game and not self.game.network then return self.game.view(1).phase ~= "finished" end
  return type(store().war) == "table"
end

function Banners:GiveUp()
  if self.game and self.game.network then return self:Leave() end
  self.game = nil
  store().war = nil
  fire("war")
end

-- An order of mine, or one move of a computer's army. ok, and why not; "pending" while
-- the other players' answer is on its way (then the news comes with "move").
local announce
local function moved(ok, why)
  if ok and why ~= "pending" then
    if Banners.game.network then announce(Banners.game) end
    Banners:Moved()
    fire("move")
  end
  return ok, why
end
function Banners:Play(order)
  if not self.game then return false, "war" end
  return moved(self.game.play(order))
end
function Banners:Step()
  if not self.game then return false, "war" end
  return moved(self.game.step())
end

---------------------------------------------------------------------------
-- What the wars came to
---------------------------------------------------------------------------
-- kind: "cpu" (alone against the computer) or "guild". { n, w, cities } and by way to play.
function Banners:Record(kind)
  local r = store().record[kind]
  if type(r) ~= "table" then r = {} end
  local out = { n = tonumber(r.n) or 0, w = tonumber(r.w) or 0, cities = tonumber(r.cities) or 0, by = {} }
  for _, m in ipairs(Banners.MODES) do
    local e = type(r.by) == "table" and r.by[m]
    out.by[m] = { n = type(e) == "table" and tonumber(e.n) or 0, w = type(e) == "table" and tonumber(e.w) or 0 }
  end
  return out
end

-- Did this seat win? (its side, in a war of two sides)
function Banners.Won(s, seat)
  local r = s and s.result
  if not r or not seat or seat < 1 then return false end
  if r.winner == seat then return true end
  return r.team ~= nil and s.teams ~= nil and s.teams[seat] == r.team
end

-- After every order: a war that has just ended is counted, once. cities: capitals I took in it.
function Banners:Moved()
  local g = self.game
  if not g then return end
  local seat = g.localSeat or 1
  local last = g.last()
  local s = g.view(seat)
  if last and last.kind == "occupy" and last.seat == seat and Data.ZONES[last.to].city then g.took = (g.took or 0) + 1 end
  if s.phase == "finished" and not g.counted then
    g.counted = true
    if seat > 0 then
      local kind = g.network and "guild" or "cpu"
      local r = self:Record(kind)
      local won = Banners.Won(s, seat)
      local mode = g.mode or "cities"
      r.n, r.w, r.cities = r.n + 1, r.w + (won and 1 or 0), r.cities + (g.took or 0)
      r.by[mode].n, r.by[mode].w = r.by[mode].n + 1, r.by[mode].w + (won and 1 or 0)
      store().record[kind] = r
    end
    if not g.network then store().war = nil end
    fire("ended")
  end
end

---------------------------------------------------------------------------
-- Names of lands, cities, armies and ways to play
---------------------------------------------------------------------------
local lands = {}
function Banners.Land(id)
  if not lands[id] then
    local M = _G.C_Map
    local ok, info = false, nil
    if M and M.GetMapInfo then ok, info = pcall(M.GetMapInfo, id) end
    local name = ok and type(info) == "table" and info.name
    lands[id] = type(name) == "string" and not Util.IsSecret(name) and name ~= "" and name or (Data.ZONES[id] and Data.ZONES[id].name) or ""
  end
  return lands[id]
end
function Banners.City(id)
  local z = Data.ZONES[id]
  return z and z.city and L[z.city] or nil
end
-- "Stormwind" for the land of a city, else the land's name
function Banners.Place(id) return Banners.City(id) or Banners.Land(id) end
Banners.ARMY_TEXT = { human = "Humans", dwarf = "Dwarves", nightelf = "Night Elves", gnome = "Gnomes", orc = "Orcs", troll = "Trolls",
  tauren = "Tauren", undead = "Forsaken",
}
function Banners.Army(race) return L[Banners.ARMY_TEXT[race] or "Humans"] end
Banners.MODE_TEXT = {
  cities = { "The Eight Cities", "Everyone starts in a capital. Hold %d cities when your turn begins and you win. After ten rounds the most cities win." },
  short = { "The Short War", "All lands are dealt out. Six rounds, then the points are counted: a city is worth 3, every other land 1." },
  alliance = { "Alliance against Horde", "Two sides. Take every capital the other side started in. Partners win together." },
  secret = { "Secret Orders", "All lands are dealt out. Everyone has a secret order to conquer one whole realm. The first to do it wins." },
  last = { "Last Banner Standing", "All lands are dealt out. Defeat every other army. A long war." },
}
function Banners.ModeName(mode) return L[(Banners.MODE_TEXT[mode] or Banners.MODE_TEXT.cities)[1]] end
function Banners.CitiesToWin(map, seats) return map ~= "world" and 3 or (seats == 2 and 5 or 4) end
function Banners.ModeText(mode, map, seats)
  local text = L[(Banners.MODE_TEXT[mode] or Banners.MODE_TEXT.cities)[2]]
  if mode == "cities" then return string.format(text, Banners.CitiesToWin(map, seats)) end
  return text
end
function Banners.MapName(map)
  return map == "1414" and L["Kalimdor"] or map == "1415" and L["Eastern Kingdoms"] or L["The whole world"]
end

---------------------------------------------------------------------------
-- With guildmates
---------------------------------------------------------------------------
-- May the table work right now? My guild's name, or nil and why not.
local function ready()
  local Comm, Members = HSQ.Comm, HSQ.Members
  if Banners.aside then return nil, "off" end
  if (HSQ.Sandbox and HSQ.Sandbox.active) or not Comm.enabled or not HSQ.Features:On("games") or Comm:Asleep(Banners.MSG) then return nil, "off" end
  if not Settings:Get("gameInvites") then return nil, "invites" end
  if not Table.available() then return nil, "fight" end
  if IsInInstance() then return nil, "instance" end
  if Banners.open then return HSQ.Games.me and "open" or nil, "roster" end
  if not IsInGuild() then return nil, "guild" end
  local guild = GetGuildInfo("player")
  if Util.IsSecret(guild) or type(guild) ~= "string" or guild == "" or HSQ.DB.activeGuild ~= guild then return nil, "guild" end
  if not Members.loaded or not HSQ.Games.me then return nil, "roster" end
  return guild
end
Banners.Ready = ready

-- Somebody of my guild the game has not called gone. The roster is only as fresh as the
-- game's last answer, so a stale one never stops a war (the rule of Games/Games.lua).
local function member(name)
  return type(name) == "string" and not Util.IsSecret(name) and name ~= HSQ.Games.me and HSQ.Members:Get(name) ~= nil
    and HSQ.Games:Reachable(name)
end

local keys = {}
local function cancel()
  for key in pairs(keys) do HSQ.Comm:Cancel(key) end
  keys = {}
end
local function send(to, d)
  if not ready() or not member(to) then return false end
  -- the newest message of a kind takes the place of one still waiting to go out
  local key = "BW:" .. to .. ":" .. d.id .. ":" .. d.op
  for k in pairs(keys) do if not HSQ.Comm:Waiting(k) then keys[k] = nil end end
  keys[key] = true
  return HSQ.Comm:Send(Banners.MSG, d, "WHISPER", to, "ALERT", key)
end

-- Big moments, one short line in guild chat, by the table master only.
local told
function announce(g)
  if not g or not g.host or not Banners:Opt("tell") then return end
  local s, last = g.view(), g.last()
  if not last or told == g.view().seq then return end
  told = s.seq
  local text
  if s.phase == "finished" and s.result and s.result.winner and s.result.winner > 0 then
    text = string.format(L["Banners over Azeroth: %s won the war."], Banners.Who(s.result.winner, true))
  elseif last.kind == "occupy" and Data.ZONES[last.to].city and last.rival and last.rival > 0 then
    text = string.format(L["Banners over Azeroth: %s has fallen to %s."], Banners.Place(last.to), Banners.Who(last.seat, true))
  end
  if text then Util.SendChat(text, "GUILD") end
end

-- Whom a seat belongs to: a guildmate's name, or the army's. plain: never "You".
function Banners.Who(seat, plain)
  local g = Banners.game
  if not g or not seat or seat < 1 then return L["Wild"] end
  if seat == (g.localSeat or 1) and not plain then return L["You"] end
  local army = Banners.Army(g.races[seat])
  if g.network and node then
    if seat == g.localSeat then return HSQ.Games.me end
    local name = Banners.names[seat]
    if name and not (g.cpu and g.cpu[seat]) then return name end
  end
  return army
end
Banners.names = {} -- seat -> name, at a guild table

local function changed(game, reason)
  if reason == "invite" then
    local who = node and node.pending()
    if who and who ~= Banners.noticed then
      Banners.noticed = who
      fire("invite", who)
    elseif not who then
      Banners.noticed = nil
      fire("ready")
    end
    return
  end
  if game and game == Banners.game then
    if reason == "move" then
      announce(game)
      Banners:Moved()
    end
    fire(reason == "move" and "move" or reason or "ready")
  end
end

function Banners:Node()
  if not node then
    node = Table.endpoint({
      ready = ready, member = member, send = send, now = GetTime, changed = changed, cancel = cancel,
      members = function()
        local out = {}
        for _, p in ipairs(HSQ.Games:Players()) do if p.guild or Banners.open then out[#out + 1] = p.name end end
        return out
      end,
    })
  end
  return node
end

-- Who of my guild has the game? Asked when the player wants to invite somebody.
local asked = 0
function Banners:AskAround()
  if self.open or not ready() or GetTime() < asked then return false end
  asked = GetTime() + 30
  local ok, _, class = pcall(_G.UnitClass, "player")
  return HSQ.Comm:Send(self.HELLO, { v = 1, a = true, c = ok and class or nil, l = _G.UnitLevel and _G.UnitLevel("player") or nil }, "GUILD")
end

-- The separate addon is installed too: it runs the game for both. From here on whatever
-- Hearthsquare asks of its own game (`mod`) is answered by the other one's (`other`).
local function lend(mod, other)
  local made = {}
  for k in pairs(mod) do if k ~= "name" and k ~= "aside" and other[k] ~= nil then mod[k] = nil end end
  return setmetatable(mod, { __index = function(t, k)
    local v = other[k]
    if type(v) ~= "function" then return v end
    made[k] = made[k] or function(self, ...)
      if self == t then return v(other, ...) end
      return v(self, ...)
    end
    return made[k]
  end })
end
-- api: { Banners =, War = } of the separate addon. Gives back the table the wars and the
-- records are kept in, so both addons show the same.
function Banners:StepAside(api)
  if self.aside or type(api) ~= "table" or type(api.Banners) ~= "table" or type(api.War) ~= "table" then return nil end
  if self.game and not self.game.network then self:Save() end
  if node then node.disable() end
  local kept = store()
  if self.driver then self.driver:Hide() end
  local War = HSQ.BannersWar
  if War then
    if War:IsOpen() then War:Close() end
    War.aside = true
    lend(War, api.War)
  end
  self.aside, self.game = true, nil
  lend(self, api.Banners)
  return kept, function() if HSQ.GameHall then HSQ.GameHall:Refresh() end end
end

-- Open a table: I am the table master in seat 1; players: how many seats are for people.
function Banners:Host(draft, players, turn)
  local d = Banners.Repair(draft or self:Draft())
  self:Save()
  local game, why = self:Node().host({ mode = d.mode, map = d.map, races = d.races, levels = d.levels }, players, self:Opt("defend"),
    turn or self.TURN, self.DEFEND)
  if not game then return nil, why end
  self.game, self.names = game, {}
  told = nil
  fire("war")
  return game
end

-- seat 0: only to watch
function Banners:Invite(name, seat)
  if not node or not node.game then return false end
  if not HSQ.Games:Online(name) then return false end
  local ok = node.invite(name, seat)
  if ok and seat > 0 then self.names[seat] = name end
  fire("ready")
  return ok
end

function Banners:Invited()
  if not node then return nil end
  return node.pending()
end
function Banners:Accept()
  if not node or not node.pending() then return nil, "invite" end
  local host = node.pending()
  self:Save()
  local game, why = node.accept()
  if not game then return nil, why end
  self.game, self.names, self.noticed = game, { [1] = host }, nil
  fire("war")
  return game
end
function Banners:Decline()
  if node then node.decline() end
  self.noticed = nil
  fire("ready")
end
function Banners:Leave()
  if node and node.game then node.leave() end
  self.game, self.names = nil, {}
  fire("war")
end
function Banners:Status() return node and node.game and node.status() or nil end

---------------------------------------------------------------------------
-- Waking up
---------------------------------------------------------------------------
function Banners:OnEnable()
  local allow, invites = Util.Limiter(10, 24), Util.Limiter(30, 3)
  HSQ.Comm:Register(self.MSG, function(d, name, channel)
    if type(name) ~= "string" or channel ~= "WHISPER" or type(d) ~= "table" or not ready() or HSQ.Members:Get(name) == nil then return end
    HSQ.Games:Heard(name)
    if not allow(name) or (d.op == "invite" and not invites(name)) then return end
    self:Node().receive(d, name, channel)
  end)
  -- "I have the game": a guildmate with Hearthsquare or with the separate addon
  if not self.open then
    local hello = Util.Limiter(60, 4)
    HSQ.Comm:Register(self.HELLO, function(d, name, channel)
      if type(name) ~= "string" or (channel ~= "GUILD" and channel ~= "WHISPER") or type(d) ~= "table" or d.v ~= 1 then return end
      if not hello(name) or not ready() or HSQ.Members:Get(name) == nil then return end
      HSQ.Games:Heard(name)
      fire("ready")
      if d.a ~= true then return end
      C_Timer.After(Util.Jitter(0.3, 3), function()
        if not ready() then return end
        local ok, _, class = pcall(_G.UnitClass, "player")
        HSQ.Comm:Send(self.HELLO, { v = 1, c = ok and class or nil, l = _G.UnitLevel and _G.UnitLevel("player") or nil }, "WHISPER", name)
      end)
    end)
  end
  -- the table lives on while its window is hidden: its clocks and its resends
  local driver, waited = CreateFrame("Frame"), 0
  driver:SetScript("OnUpdate", function(_, dt)
    waited = waited + (tonumber(dt) or 0)
    if waited < 0.25 then return end
    local passed = waited
    waited = 0
    if node then node.pump(passed) end
    -- a table master who closed the window still moves the computer's armies for everybody
    local g, War = Banners.game, HSQ.BannersWar
    if g and g.network and g.host and not (War and War:IsOpen()) and g.computerTurn() and not g.behind() then
      Banners.rest = (Banners.rest or 0) + passed
      if Banners.rest >= 1.2 then Banners.rest = 0; Banners:Step() end
    end
  end)
  self.driver = driver
  HSQ:On("GUILD_SWITCHED", function()
    if node then node.disable() end
    if self.game and self.game.network then self.game, self.names = nil, {}; fire("war") end
  end)
  HSQ:OnWoW("PLAYER_LOGOUT", function()
    if self.aside then return end
    self:Save()
    store().t = Util.Now() -- (which copy is the newer one, when the separate addon joins in later)
  end)
end
-- The table master stops the war for a moment, or lets it go on.
function Banners:Pause()
  if node and node.game and node.game.host then node.pause(not node.status().paused) end
  fire("ready")
end
