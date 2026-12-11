-- Milestones: a notice for the whole guild (and for friends who run
-- Hearthsquare) when somebody hits a big moment: a level mark, an item from
-- their Wishlist, an epic item, a profession at the top, a rare recipe,
-- exalted with a faction, a guild first kill, a Hall of Legends title, a
-- promotion. Plan and the user's answers: docs/MILESTONES-PLAN.md.
--
-- This file is the core. It knows nothing about the game's events (those are
-- in Guild/MilestoneWatch.lua) and draws nothing (UI/MilestoneToast.lua).
--
--   Milestones:Announce(kind, d)   my own moment: told to the guild once per
--       character, if my privacy choices allow. kind and d:
--         "level"  { v = level }
--         "wish"   { id = item }            an item from my Wishlist
--         "loot"   { id = item }            an epic or better item
--         "prof"   { n = profession, v = skill }
--         "recipe" { id = recipe spell, first = true when nobody else in the guild knows it }
--         "rep"    { id = faction, n = its name }
--       Returns true when it went out; else false and why ("told", "private",
--       "asked", "busy", "unknown").
--   Milestones:Local(kind, d)      a moment this client worked out by itself,
--       nothing is sent: "level" { name, v, friend }, "rank" { name, n = rank },
--       "title" { name, n = title, from, tie }, "kill" { team, n = boss, id }.
--   Milestones:Cheer(moment)       send a cheer back to the member.
--   Milestones:Feed()              what this client saw, newest first, for the timeline.
--   Milestones:View(moment)        what a notice shows: { name, class, title, line,
--       icon, grand, group, canCheer, moment, onClick, who ("guild"/"friend"),
--       tag, canWhisper, whisper }.
--   Milestones:Whisper(moment)     open the chat box to whisper that person.
--
-- The message "MS" is always about its sender: it carries no name, so nobody
-- can announce a moment for somebody else. A build that does not know "MS"
-- drops it (Core/Comm.lua), so mixed versions are safe. "MC" is the cheer back.
local _, HSQ = ...
local Milestones = HSQ:NewModule("Milestones")
local Util, L, Settings = HSQ.Util, HSQ.L, HSQ.Settings

Milestones.LOGIN_QUIET = 30   -- seconds after login in which nothing is shown
Milestones.WAIT_MAX = 600     -- a notice waits out a fight this long, then only the timeline has it
Milestones.STALE = 900        -- a moment older than this on arrival is not shown (timeline only)
Milestones.WINDOW = 300       -- at most WINDOW_MAX notices are shown in this many seconds
Milestones.WINDOW_MAX = 6
Milestones.QUEUE_MAX = 8      -- notices that may wait
Milestones.FEED_KEEP = 40     -- lines kept for the timeline
Milestones.FEED_DAYS = 30
Milestones.SEEN_FOR = 1800    -- the same moment heard again within this time is the same moment
Milestones.FRIENDS_MAX = 15   -- friends told about one moment
Milestones.PROF_TOP = 300     -- the top of a profession
Milestones.DONE_MAX = 500     -- moments remembered as told, per character
Milestones.ASK_FOR = 600      -- a loot moment waits this long for the member's answer
Milestones.CHEER_WAIT = 20    -- cheers that arrive within this time are told in one notice
Milestones.ITEM_TRIES = 4     -- times an item the game has not loaded yet is looked at again
Milestones.SEND_TRIES = 3     -- times my own moment is tried again when it could not be sent
Milestones.RECENT_MAX = 10    -- lines in the recent moments box (the oldest go first)
Milestones.RECENT_DAYS = 3    -- a line older than this leaves the box by itself
Milestones.SEND_AGAIN = 30    -- seconds between those tries

-- group: the switch under Notifications. privacy: the member's own sharing
-- choice it follows. loot: needs the member's yes to share loot, and goes to
-- the guild only. own: announced by the member's own addon ("MS").
Milestones.KINDS = {
  level = { group = "level", own = true },
  wish = { group = "loot", own = true, privacy = "wishlists", loot = true },
  loot = { group = "loot", own = true, loot = true },
  prof = { group = "prof", own = true, privacy = "professions" },
  recipe = { group = "prof", own = true, privacy = "professions" },
  rep = { group = "rep", own = true, privacy = "reputation" },
  kill = { group = "kill" },
  title = { group = "title" },
  rank = { group = "rank" },
}
local KINDS = Milestones.KINDS

Settings:Define({
  key = "milestones", category = "notifications", default = true,
  label = "Milestone notices",
  help = "A notice when a guildmate or a friend hits a big moment: a level mark, a Wishlist item, an epic item, a profession at the top, a rare recipe and more. Never during a fight.",
})
Milestones.GROUPS = {
  { id = "level", label = "Milestones: levels", help = "Every tenth level, and a banner for the top level." },
  { id = "loot", label = "Milestones: loot and Wishlist items", help = "An epic item, or an item from the member's own Wishlist. Only from members who chose to share their loot." },
  { id = "prof", label = "Milestones: professions and recipes", help = "A profession at the top, and a rare recipe learned." },
  { id = "rep", label = "Milestones: reputations", help = "A member reaches exalted with a faction." },
  { id = "kill", label = "Milestones: guild first kills", help = "A banner when the guild defeats a raid boss for the first time." },
  { id = "title", label = "Milestones: titles", help = "A Hall of Legends title changes hands." },
  { id = "rank", label = "Milestones: promotions", help = "A member is promoted to a higher guild rank." },
  { id = "friends", label = "Milestones: friends", help = "Moments of friends who are not in your guild." },
}
for _, g in ipairs(Milestones.GROUPS) do
  Settings:Define({ key = "milestones." .. g.id, category = "notifications", default = true, label = g.label, help = g.help })
end
Settings:Define({
  key = "milestones.box", category = "notifications", default = true,
  label = "Milestones: recent moments box",
  help = "A small box that keeps the latest moments of guildmates and friends on screen until you close it, so nothing is missed while you are away.",
})
-- My own side. These two are plain switches on this computer and not privacy
-- categories: every published build refuses a privacy record that names a
-- category it does not know. Off means the message is never sent; nobody keeps
-- a copy, so nothing else is needed.
Settings:Define({
  key = "milestones.announce", category = "privacy", scope = "char", default = true,
  label = "Announce my milestones",
  help = "Tells your guild, and your friends with Hearthsquare, when you reach a level mark, bring a profession to the top, learn a rare recipe or reach exalted. Each one also follows your sharing choices above.",
})
Settings:Define({
  key = "milestones.shareLoot", category = "privacy", scope = "char", default = false,
  label = "Announce my big loot",
  help = "Tells your guild when you get an epic item or an item from your Wishlist. You are asked once, the first time it happens.",
})

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function int(v, lo, hi)
  return type(v) == "number" and v == math.floor(v) and v >= lo and v <= hi
end

local function words(v, max)
  return type(v) == "string" and #v <= max and v:find("%S") ~= nil
end

local function me() return HSQ.Members and HSQ.Members.me end

-- The top level of the game (60 when the game does not say).
function Milestones.MaxLevel()
  local fn = _G.GetMaxPlayerLevel
  if type(fn) == "function" then
    local ok, n = pcall(fn)
    if ok and type(n) == "number" and not Util.IsSecret(n) and n >= 10 and n <= 200 then return n end
  end
  return 60
end

-- Is this level one that is told (every tenth, and the top)?
function Milestones.LevelMark(level)
  if not int(level, 2, 200) then return false end
  local top = Milestones.MaxLevel()
  return level <= top and (level == top or level % 10 == 0)
end

-- What one moment is called in the "told" list and between clients.
local function keyOf(kind, d)
  if kind == "level" then return "level:" .. tostring(d.v) end
  if kind == "prof" then return "prof:" .. tostring(d.n) end
  return kind .. ":" .. tostring(d.id)
end
Milestones.KeyOf = keyOf

-- My own list (per character): what was told, and the loot answer.
local function mine()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) ~= "table" then return nil end
  local st = char.milestones
  if type(st) ~= "table" then st = {}; char.milestones = st end
  if type(st.done) ~= "table" then st.done = {} end
  return st
end

-- What this client saw (per guild), for the timeline.
local function guildStore()
  local DB = HSQ.DB
  local g = DB and DB.Guild and DB:Guild()
  if not g or DB.newerSave then return nil end
  local st = g.milestones
  if type(st) ~= "table" then st = {}; g.milestones = st end
  if type(st.feed) ~= "table" then st.feed = {} end
  return st
end

---------------------------------------------------------------------------
-- The "told once" list
---------------------------------------------------------------------------
function Milestones:Told(kind, d)
  local st = mine()
  return st ~= nil and st.done[keyOf(kind, d)] ~= nil
end

-- Note a moment as told (or as passed in silence: it is never told later).
function Milestones:MarkTold(kind, d)
  local st = mine()
  if not st then return end
  st.done[keyOf(kind, d)] = Util.Now()
  local n = 0
  for _ in pairs(st.done) do n = n + 1 end
  if n > self.DONE_MAX then
    -- the oldest go: a moment that old is not told again in practice
    local keys = {}
    for k, t in pairs(st.done) do keys[#keys + 1] = { k = k, t = tonumber(t) or 0 } end
    table.sort(keys, function(a, b) return a.t < b.t end)
    for i = 1, n - self.DONE_MAX do st.done[keys[i].k] = nil end
  end
end

-- A small table the watcher keeps between sessions (per character), by name:
-- Milestones:Memory("skill") holds the last skill seen for each profession, so
-- a profession is told only when it was seen below the top before.
function Milestones:Memory(name)
  local st = mine()
  if not st then return {} end
  if type(st[name]) ~= "table" then st[name] = {} end
  return st[name]
end

---------------------------------------------------------------------------
-- Sharing my own loot: asked once
---------------------------------------------------------------------------
-- "yes", "no", or nil while the member was never asked.
function Milestones:LootChoice()
  if Settings:Get("milestones.shareLoot") then return "yes" end
  local st = mine()
  if st and st.lootAsked then return "no" end
  return nil
end

function Milestones:AnswerLoot(yes)
  local st = mine()
  if st then st.lootAsked = true end
  local pending = self.pendingLoot or {}
  self.pendingLoot, self.asking = nil, false
  Settings:Set("milestones.shareLoot", yes and true or false)
  local now = GetTime()
  for _, p in ipairs(pending) do
    if yes and now - p.at <= self.ASK_FOR then self:Announce(p.kind, p.d) else self:MarkTold(p.kind, p.d) end
  end
end

-- Put the question on screen as soon as nothing is in the way (never in a fight).
function Milestones:TryAsk()
  local pending = self.pendingLoot
  local now = GetTime()
  for i = #(pending or {}), 1, -1 do
    if now - pending[i].at > self.ASK_FOR then
      -- nobody answered in time: this item is not told, and the next one asks again
      self:MarkTold(pending[i].kind, pending[i].d)
      table.remove(pending, i)
    end
  end
  if not pending or #pending == 0 then self.pendingLoot, self.asking = nil, false; return end
  if self.popupUp then return end
  local W = HSQ.Widgets
  if not self:CanShow() or not (W and W.Confirm) then
    C_Timer.After(5, function() Milestones:TryAsk() end)
    return
  end
  local Items = HSQ.Items
  local item = Items and Items.Display and Items.Display(pending[1].d.id) or "?"
  self.popupUp = true
  local function answer(yes)
    Milestones.popupUp = false
    Milestones:AnswerLoot(yes)
  end
  W.Confirm("HSQ_MILESTONE_LOOT",
    string.format(L["You got %s. Tell the guild about your big loot (epic items and items from your Wishlist)? You are asked once, and you can change it under Privacy."], item),
    function() answer(true) end)
  local visible = _G.StaticPopup_Visible
  if type(visible) == "function" and not visible("HSQ_MILESTONE_LOOT") then
    -- the game had no room for it (other questions are open): ask again later
    self.popupUp = false
    C_Timer.After(5, function() Milestones:TryAsk() end)
    return
  end
  local dialog = type(_G.StaticPopupDialogs) == "table" and _G.StaticPopupDialogs["HSQ_MILESTONE_LOOT"] or nil
  if type(dialog) == "table" then
    dialog.OnCancel = function(_, _, reason)
      if reason == "clicked" or reason == nil then
        answer(false)
      else
        -- the game took the question away (another one replaced it, or it timed out): ask again later
        Milestones.popupUp = false
        C_Timer.After(5, function() Milestones:TryAsk() end)
      end
    end
  end
end

local function askLoot(self, kind, d)
  self.pendingLoot = self.pendingLoot or {}
  local pending = self.pendingLoot
  for _, p in ipairs(pending) do if keyOf(p.kind, p.d) == keyOf(kind, d) then return end end
  if #pending >= 5 then return end
  pending[#pending + 1] = { kind = kind, d = d, at = GetTime() }
  if not self.asking then
    self.asking = true
    C_Timer.After(1, function() Milestones:TryAsk() end)
  end
end

---------------------------------------------------------------------------
-- Telling my own moment
---------------------------------------------------------------------------
local sendLimit = Util.Limiter(60, 3)
local sendTries = {}     -- [moment key] = tries so far of a moment that could not be sent

-- My moment could not be sent (no room in the queue, the guild channel is not
-- there right now): tried again a few times, then let go.
local function sendLater(self, kind, d)
  local key = keyOf(kind, d)
  local tries = (sendTries[key] or 0) + 1
  if tries > self.SEND_TRIES then
    sendTries[key] = nil
    self:MarkTold(kind, d)
    return false, "failed"
  end
  sendTries[key] = tries
  C_Timer.After(self.SEND_AGAIN, function() Milestones:Announce(kind, d) end)
  return false, "later"
end

-- Friends who run Hearthsquare, are online and are not in my guild: { name, id }
local function friendsToTell()
  local F, M = HSQ.Friends, HSQ.Members
  local out = {}
  if not (F and F.WithAddon and F.BattleNetOnline and F.CharacterOnline) then return out end
  local online = {}
  for _, f in ipairs(F:BattleNetOnline()) do online[f.name] = f.id or true end
  for _, f in ipairs(F:CharacterOnline()) do online[f.name] = online[f.name] or true end
  for _, f in ipairs(F:WithAddon()) do
    if #out >= Milestones.FRIENDS_MAX then break end
    local how = online[f.name]
    if how and not (M and M:Has(f.name)) then
      out[#out + 1] = { name = f.name, id = type(how) == "number" and how or nil }
    end
  end
  return out
end

function Milestones:Announce(kind, d)
  local def = KINDS[kind]
  if not (def and def.own) or type(d) ~= "table" then return false, "unknown" end
  local st = mine()
  if not st or not me() then return false, "unknown" end
  if st.done[keyOf(kind, d)] then return false, "told" end
  local P = HSQ.Privacy
  if not Settings:Get("milestones.announce") or not (P and P:Chosen()) or (def.privacy and not P:Allows(def.privacy)) then
    self:MarkTold(kind, d)
    return false, "private"
  end
  if def.loot then
    local choice = self:LootChoice()
    if choice == "no" then self:MarkTold(kind, d); return false, "private" end
    if choice == nil then askLoot(self, kind, d); return false, "asked" end
  end
  if not sendLimit("me") then self:MarkTold(kind, d); return false, "busy" end
  local now = Util.Now()
  local msg = { k = kind, v = d.v, id = d.id, n = d.n, f = d.first and 1 or nil, t = now }
  local Comm = HSQ.Comm
  -- told only once it is on its way (a character in no guild tells friends only)
  if IsInGuild() and not Comm:Send("MS", msg, "GUILD", nil, "NORMAL") then return sendLater(self, kind, d) end
  sendTries[keyOf(kind, d)] = nil
  self:MarkTold(kind, d)
  -- loot is for the guild only (that is what the member was asked)
  if not def.loot then
    for _, f in ipairs(friendsToTell()) do
      if f.id then Comm:SendBN("MS", msg, f.id, "BULK") else Comm:Send("MS", msg, "WHISPER", f.name, "BULK") end
    end
  end
  self.sent = self.sent or {}
  self.sent[keyOf(kind, d)] = { kind = kind, v = d.v, id = d.id, n = d.n, at = GetTime() }
  -- my own timeline has it too (it is never shown to me as a notice)
  self:Push({ kind = kind, name = me(), v = d.v, id = d.id, n = d.n, first = d.first and true or nil, t = now, mine = true })
  HSQ:Fire("MILESTONE_ANNOUNCED", kind, d)
  return true
end

---------------------------------------------------------------------------
-- Words and pictures
---------------------------------------------------------------------------
local ICONS = {
  level = "Interface\\Icons\\Spell_Holy_SurgeOfLight",
  prof = "Interface\\Icons\\INV_Misc_Book_09",
  recipe = "Interface\\Icons\\INV_Scroll_03",
  rep = "Interface\\Icons\\Achievement_Reputation_01",
  kill = "Interface\\Icons\\Achievement_Boss_Ragnaros",
  title = "Interface\\Icons\\INV_Misc_Token_ArgentDawn", -- (a title's own picture comes first: titleDef)
  rank = "Interface\\Icons\\Spell_ChargePositive",
  loot = "Interface\\Icons\\INV_Misc_Bag_10",
}

local function itemText(id)
  local Items = HSQ.Items
  return Items and Items.Display and Items.Display(id) or tostring(id)
end

local function recipeText(id)
  local P = HSQ.Professions
  return P and P.RecipeName and P:RecipeName(id) or tostring(id)
end

local function factionName(id)
  local R = _G.C_Reputation
  if R and R.GetFactionDataByID then
    local ok, data = pcall(R.GetFactionDataByID, id)
    if ok and type(data) == "table" and words(data.name, 80) and not Util.IsSecret(data.name) then return data.name end
  end
  return nil
end

-- The line under the name (for a kill: the whole line).
function Milestones:Line(m)
  local kind = m.kind
  if kind == "level" then return string.format(L["reached level %d"], m.v or 0) end
  if kind == "wish" then return string.format(L["got %s from their Wishlist"], itemText(m.id)) end
  if kind == "loot" then return string.format(L["looted %s"], itemText(m.id)) end
  if kind == "prof" then return string.format(L["is now a master of %s (%d)"], tostring(m.n or "?"), m.v or 0) end
  if kind == "recipe" then
    if m.first then return string.format(L["learned %s, the first in the guild"], recipeText(m.id)) end
    return string.format(L["learned %s"], recipeText(m.id))
  end
  if kind == "rep" then return string.format(L["is now exalted with %s"], factionName(m.id) or tostring(m.n or "?")) end
  if kind == "title" then
    if m.tie then return string.format(L["now shares the title %s"], tostring(m.n or "?")) end
    if m.from then return string.format(L["took the title %s from %s"], tostring(m.n or "?"), m.from) end
    return string.format(L["took the title %s"], tostring(m.n or "?"))
  end
  if kind == "rank" then return string.format(L["was promoted to %s"], tostring(m.n or "?")) end
  if kind == "kill" then return string.format(L["%s defeated %s"], tostring(m.team or "?"), tostring(m.n or L["A boss"])) end
  return ""
end

-- A few words for what a moment was (for the cheer notice).
function Milestones:What(m)
  local kind = m.kind
  if kind == "level" then return string.format(L["level %d"], m.v or 0) end
  if kind == "wish" or kind == "loot" then return itemText(m.id) end
  if kind == "prof" then return tostring(m.n or "?") end
  if kind == "recipe" then return recipeText(m.id) end
  if kind == "rep" then return factionName(m.id) or tostring(m.n or "?") end
  return ""
end

-- The Hall of Legends title a "title" moment names (m.n: the title as it was
-- told, in English or in the player's language).
local function titleDef(m)
  local G = HSQ.Legends
  if type(m.n) ~= "string" or not (G and type(G.TITLES) == "table") then return nil end
  for _, def in ipairs(G.TITLES) do
    if type(def.title) == "string" and (def.title == m.n or L[def.title] == m.n) then return def end
  end
  return nil
end

-- The moment's picture. Second value: true for one of our own icons, which is
-- drawn whole (a game icon loses its grey edge).
function Milestones:Icon(m)
  local kind = m.kind
  -- a title shows the picture the Hall of Legends gives it (the user, 2026-12-09:
  -- a title that changed hands showed an empty frame)
  if kind == "title" then
    local def = titleDef(m)
    local own = def and def.skin and HSQ.Skin and HSQ.Skin.IconPath and HSQ.Skin:IconPath(def.skin)
    if own then return own, true end
    if def and type(def.icon) == "string" then return "Interface\\Icons\\" .. def.icon end
  end
  if (kind == "wish" or kind == "loot") and _G.C_Item and _G.C_Item.GetItemIconByID then
    local ok, icon = pcall(_G.C_Item.GetItemIconByID, m.id)
    if ok and icon and not Util.IsSecret(icon) then return icon end
  end
  if kind == "recipe" and _G.C_Spell and _G.C_Spell.GetSpellTexture then
    local ok, icon = pcall(_G.C_Spell.GetSpellTexture, m.id)
    if ok and icon and not Util.IsSecret(icon) and icon ~= (HSQ.Professions and HSQ.Professions.NO_PICTURE) then return icon end
  end
  return ICONS[kind] or ICONS.loot
end

-- Is this one of the few grand moments (the banner)?
-- The big banner (the user, 2026-12-09: for guildmates and friends alike): the
-- top level, exalted, a profession at the top, a legendary item, a guild first kill.
function Milestones:Grand(m)
  if m.kind == "kill" or m.kind == "rep" or m.kind == "prof" then return true end
  if m.kind == "level" then return m.v == Milestones.MaxLevel() end
  if m.kind == "loot" or m.kind == "wish" then return (m.q or 0) >= 5 end
  return false
end

-- How I know the person of a moment: "guild" (a guildmate), "both" (a guildmate
-- who is also my friend), "bn" (a Battle.net friend), "friend" (on the game's
-- friends list), nil for the guild's own moments (a first kill). Second value:
-- a friend's guild, when their Hearthsquare said it.
function Milestones.TagOf(how)
  if how == "both" then return L["Guildmate and friend"] end
  if how == "bn" then return L["Battle.net friend"] end
  if how == "friend" then return L["Friend"] end
  return L["Guildmate"]
end

function Milestones:KnowHow(m)
  if type(m) ~= "table" or m.kind == "kill" or type(m.name) ~= "string" then return nil end
  local M, F = HSQ.Members, HSQ.Friends
  local member = not m.friend and M and M:Has(m.name) and true or false
  local noted = F and type(F.list) == "table" and F.list[m.name] or nil
  if type(noted) ~= "table" then noted = nil end
  local bn = m.channel == "BN" or (noted ~= nil and noted.via == "bn")
  if not bn and F and F.BattleNetOnline then
    for _, f in ipairs(F:BattleNetOnline()) do
      if f.name == m.name then bn = true break end
    end
  end
  local friend = bn or noted ~= nil or (F and F.OnGameLists and F:OnGameLists(m.name)) and true or false
  local guild = noted and noted.guild or nil
  if member then return friend and "both" or "guild", nil end
  if bn then return "bn", guild end
  if friend or m.friend then return "friend", guild end
  return "guild", nil -- (somebody the roster told of)
end

local function classOf(m)
  local M = HSQ.Members
  local row = m.name and M and M.byName and M.byName[m.name]
  if row and row.class then return row.class end
  if m.friend and HSQ.Friends and HSQ.Friends.GameFriends then
    for _, f in ipairs(HSQ.Friends:GameFriends()) do
      if f.name == m.name and f.class then return f.class end
    end
  end
  return m.class -- (kept with a line of the recent box)
end

-- Open the chat box to whisper the person of a moment: a Battle.net friend
-- through Battle.net (it reaches them on any character), anybody else by name.
function Milestones:Whisper(m)
  if type(m) ~= "table" or type(m.name) ~= "string" then return false end
  local CFU = _G.ChatFrameUtil
  if m.friend and HSQ.Friends and HSQ.Friends.GameFriends and CFU and type(CFU.SendBNetTell) == "function" then
    for _, f in ipairs(HSQ.Friends:GameFriends() or {}) do
      if f.name == m.name and f.bnName then return pcall(CFU.SendBNetTell, f.bnName) and true or false end
    end
  end
  Util.Whisper(m.name)
  return true
end

-- What a notice shows. Every notice of a person says how I know them (the
-- tag, in guild green or Battle.net blue), so a friend's moment never looks
-- like the guild's; a friend's big banner is drawn in blue (UI/MilestoneToast.lua).
function Milestones:View(m)
  local icon, whole = self:Icon(m)
  local view = { moment = m, name = m.name, class = classOf(m), icon = icon, iconWhole = whole and true or nil, grand = self:Grand(m),
    group = KINDS[m.kind] and KINDS[m.kind].group or m.kind, canCheer = (m.live and not m.cheered) and true or false }
  local heading = m.name
  if m.kind == "kill" then heading = L["Guild first kill"] end
  view.title = heading or ""
  view.line = self:Line(m)
  if m.kind ~= "kill" and type(m.name) == "string" then
    local how, guild = m.how, m.friendGuild
    if not how then how, guild = self:KnowHow(m) end
    view.how = how or "guild"
    view.who = (view.how == "guild" or view.how == "both") and "guild" or "friend"
    view.tag = Milestones.TagOf(view.how)
    view.friendGuild = guild
    view.canWhisper = true
    view.whisper = function() return Milestones:Whisper(m) end
  end
  local M = HSQ.Members
  if m.name and M and M:Has(m.name) and HSQ.MemberCard and HSQ.MemberCard.Show then
    view.onClick = function() HSQ.MemberCard:Show(m.name) end
  end
  return view
end

---------------------------------------------------------------------------
-- The timeline's lines
---------------------------------------------------------------------------
local function addToFeed(m)
  if m.friend then return end -- a friend's moment is not the guild's history
  local st = guildStore()
  if not st then return end
  table.insert(st.feed, 1, { t = m.t, k = m.kind, n = m.name, v = m.v, id = m.id, x = m.n, from = m.from,
    tie = m.tie, team = m.team, first = m.first, q = m.q })
  for i = #st.feed, Milestones.FEED_KEEP + 1, -1 do st.feed[i] = nil end
end

-- Newest first: { t, kind, name, text }. Old lines are dropped as they are read.
function Milestones:Feed()
  local out = {}
  local st = guildStore()
  if not st then return out end
  local now = Util.Now()
  for i = #st.feed, 1, -1 do
    local e = st.feed[i]
    if type(e) ~= "table" or not KINDS[e.k] or type(e.t) ~= "number" or now - e.t > self.FEED_DAYS * 86400 then
      table.remove(st.feed, i)
    end
  end
  local P = HSQ.Privacy
  for _, e in ipairs(st.feed) do
    local def = KINDS[e.k]
    local hidden = def.privacy and e.n and e.n ~= me() and P and P:Asked(e.n, def.privacy)
    if not hidden then
      local m = { kind = e.k, name = e.n, v = e.v, id = e.id, n = e.x, from = e.from, tie = e.tie, team = e.team,
        first = e.first, q = e.q, t = e.t }
      local line = self:Line(m)
      out[#out + 1] = { t = e.t, kind = e.k, name = e.n, text = e.n and (e.n .. " " .. line) or line }
    end
  end
  return out
end

-- A member asked to keep something private: their lines of that kind go (the
-- timeline's and the recent box's), and so does a notice of that kind still
-- waiting to be shown.
local function forget(name, category)
  local q = Milestones.queue or {}
  for i = #q, 1, -1 do
    local def = KINDS[q[i].kind]
    if def and def.privacy == category and q[i].name == name then table.remove(q, i) end
  end
  local own = mine()
  if own and type(own.recent) == "table" then
    local gone = false
    for i = #own.recent, 1, -1 do
      local e = own.recent[i]
      local def = type(e) == "table" and KINDS[e.k] or nil
      if def and def.privacy == category and e.n == name then table.remove(own.recent, i); gone = true end
    end
    if gone then HSQ:Fire("MILESTONES_RECENT") end
  end
  local st = guildStore()
  if not st then return end
  for i = #st.feed, 1, -1 do
    local e = st.feed[i]
    local def = type(e) == "table" and KINDS[e.k] or nil
    if def and def.privacy == category and e.n == name then table.remove(st.feed, i) end
  end
end
for _, category in ipairs({ "professions", "reputation", "wishlists" }) do
  HSQ.Privacy:OnForget(category, function(name) forget(name, category) end)
end

---------------------------------------------------------------------------
-- The recent moments box's list (UI/MilestoneBox.lua draws it). Kept per
-- character, so a player logged out while away still finds it; a line leaves
-- when the box is closed, after RECENT_DAYS, or when ten newer ones came.
---------------------------------------------------------------------------
local liveRecent = {}    -- [key] = the moment itself while this session has it (it can be cheered)

local function recentKey(m)
  return tostring(m.name or m.team or "") .. "\1" .. m.kind .. "\1" .. tostring(m.v or "") .. "\1" .. tostring(m.id or m.n or "")
end

local function recentList()
  local st = mine()
  if not st then return nil end
  if type(st.recent) ~= "table" then st.recent = {} end
  return st.recent
end

local function fromEntry(e)
  return { kind = e.k, name = e.n, v = e.v, id = e.id, n = e.x, first = e.first, from = e.from, tie = e.tie,
    team = e.team, q = e.q, t = e.t, friend = e.fr, channel = e.bn and "BN" or nil, how = e.h, friendGuild = e.g,
    class = e.c }
end

-- Put a moment at the top of the box's list and tell the box.
function Milestones:Remember(m)
  if not Settings:Get("milestones.box") then return false end
  local list = recentList()
  if not list then return false end
  local key = recentKey(m)
  for i = #list, 1, -1 do
    if type(list[i]) ~= "table" or list[i].key == key then table.remove(list, i) end
  end
  table.insert(list, 1, { key = key, at = Util.Now(), t = m.t, k = m.kind, n = m.name, v = m.v, id = m.id, x = m.n,
    first = m.first, from = m.from, tie = m.tie, team = m.team, q = m.q, fr = m.friend, bn = m.channel == "BN" or nil,
    h = m.how, g = m.friendGuild, c = classOf(m) })
  liveRecent[key] = m
  for i = #list, self.RECENT_MAX + 1, -1 do
    liveRecent[list[i].key] = nil
    list[i] = nil
  end
  HSQ:Fire("MILESTONES_RECENT")
  return true
end

-- The box's lines, newest first: { key, at, moment } (moment: the live one
-- while this session has it, else rebuilt from what was kept).
function Milestones:Recent()
  local out = {}
  local list = recentList()
  if not list then return out end
  local cutoff = Util.Now() - self.RECENT_DAYS * 86400
  for i = #list, 1, -1 do
    local e = list[i]
    local P = HSQ.Privacy
    local def = type(e) == "table" and KINDS[e.k] or nil
    local bad = not def or type(e.at) ~= "number" or e.at < cutoff or type(e.key) ~= "string"
      or (e.k ~= "kill" and type(e.n) ~= "string")
      or (def and def.privacy and type(e.n) == "string" and P and P:Asked(e.n, def.privacy))
    if bad then
      if type(e) == "table" and type(e.key) == "string" then liveRecent[e.key] = nil end
      table.remove(list, i)
    end
  end
  for _, e in ipairs(list) do
    out[#out + 1] = { key = e.key, at = e.at, moment = liveRecent[e.key] or fromEntry(e) }
  end
  return out
end

-- The box was closed: its lines go (the timeline keeps the guild's).
function Milestones:ClearRecent()
  local st = mine()
  if st then st.recent = {} end
  liveRecent = {}
  HSQ:Fire("MILESTONES_RECENT")
end

---------------------------------------------------------------------------
-- Showing: the queue that waits out fights
---------------------------------------------------------------------------
Milestones.queue = {}
local seen = {}          -- [moment key] = { at, m }
local shownAt = {}       -- GetTime() of the notices shown lately
local showLimit = Util.Limiter(60, 1) -- one notice per member per minute

local momentKey = recentKey -- (one moment, one key: the box and the "heard twice" check agree)

-- May a notice go on screen right now?
function Milestones:CanShow()
  if GetTime() - (self.loginAt or 0) < self.LOGIN_QUIET then return false end
  if _G.InCombatLockdown and _G.InCombatLockdown() then return false end
  local E = _G.C_InstanceEncounter
  if E and E.IsEncounterInProgress then
    local ok, busy = pcall(E.IsEncounterInProgress)
    if ok and not Util.IsSecret(busy) and busy then return false end
  end
  return true
end

-- Kept private by its member (asked of the guild): never shown, never kept.
local function private(m)
  local def = KINDS[m.kind]
  local P = HSQ.Privacy
  return def and def.privacy and m.name and m.name ~= me() and P and P:Asked(m.name, def.privacy) and true or false
end

local function wanted(m)
  if not Settings:Get("toasts") or not Settings:Get("milestones") then return false end
  local def = KINDS[m.kind]
  if not Settings:Get("milestones." .. def.group) then return false end
  if m.friend and not Settings:Get("milestones.friends") then return false end
  return true
end

local function present(view)
  local Toast = HSQ.MilestoneToast
  if Toast and Toast.Show then return Toast:Show(view) end
  -- no notice of its own (a reduced load): the plain one
  local N = HSQ.Notify
  local title = view.tag and string.format("%s (%s)", tostring(view.title), view.tag) or view.title
  if N and N.Show then N:Show({ title = title, text = view.line, icon = view.icon, onClick = view.onClick }) end
  return true
end

local function roomFor(view)
  local Toast = HSQ.MilestoneToast
  if Toast and Toast.Room then return Toast:Room(view.grand) and true or false end
  return true
end

function Milestones:SchedulePump(delay)
  if self.pumping then return end
  self.pumping = true
  C_Timer.After(delay or 1, function() Milestones.pumping = false; Milestones:Pump() end)
end

function Milestones:Pump()
  local q, now = self.queue, GetTime()
  for i = #q, 1, -1 do
    if now - q[i].queued > self.WAIT_MAX then table.remove(q, i) end
  end
  if #q == 0 then return end
  if self:CanShow() then
    for i = #shownAt, 1, -1 do
      if now - shownAt[i] > self.WINDOW then table.remove(shownAt, i) end
    end
    local i = 1
    while i <= #q do
      local m = q[i]
      if not wanted(m) or private(m) or #shownAt >= self.WINDOW_MAX then
        -- switched off or made private meanwhile, or too many in a short time
        table.remove(q, i)
      else
        local view = self:View(m)
        if roomFor(view) then
          table.remove(q, i)
          shownAt[#shownAt + 1] = now
          HSQ.SafeCall(present, view)
        else
          i = i + 1
        end
      end
    end
  end
  if #q > 0 then self:SchedulePump(1) end
end

-- Every moment passes here, whoever noticed it. Returns "queued" (it will be
-- shown), "feed" (the timeline only), or false (dropped).
function Milestones:Push(m)
  local def = type(m) == "table" and KINDS[m.kind] or nil
  if not def then return false end
  if private(m) then return false end
  m.t = type(m.t) == "number" and m.t or Util.Now()
  local now, key = GetTime(), momentKey(m)
  for k, s in pairs(seen) do
    if now - s.at > self.SEEN_FOR then seen[k] = nil end
  end
  local before = seen[key]
  if before then
    -- heard twice (the roster and the member's own addon): once is enough;
    -- the one from their addon is the one that can be cheered
    if m.live and not before.m.live then before.m.live, before.m.channel = true, m.channel end
    return false
  end
  seen[key] = { at = now, m = m }
  addToFeed(m)
  HSQ:Fire("MILESTONES_CHANGED")
  if m.mine or m.name == me() then return "feed" end
  if not wanted(m) then return "feed" end
  if Util.Now() - m.t > self.STALE then return "feed" end
  if m.kind ~= "kill" and type(m.name) == "string" and not m.how then m.how, m.friendGuild = self:KnowHow(m) end
  -- the box keeps it even when the notices are held back (too many at once)
  self:Remember(m)
  if not showLimit(m.name or m.kind) then return "feed" end
  local q = self.queue
  if #q >= self.QUEUE_MAX then table.remove(q, 1) end
  m.queued = now
  q[#q + 1] = m
  self:SchedulePump(0)
  return "queued"
end

-- A moment this client worked out by itself (the roster, the guild's records,
-- title news, the friends list).
function Milestones:Local(kind, d)
  local def = KINDS[kind]
  if not def or type(d) ~= "table" then return false end
  if kind ~= "kill" and not words(d.name, Util.NAME_MAX) then return false end
  return self:Push({ kind = kind, name = d.name, v = d.v, id = d.id, n = d.n, from = d.from, tie = d.tie and true or nil,
    team = d.team, friend = d.friend and true or nil, t = d.t })
end

---------------------------------------------------------------------------
-- A moment arrives from somebody's addon
---------------------------------------------------------------------------
-- as many as a member's own addon may send (3 a minute); only one of them
-- becomes a notice (showLimit in Push), the timeline keeps them all
local perMinute = Util.Limiter(60, 3)
local perTen = Util.Limiter(600, 8)

-- An item the game has not loaded yet is looked at again a few times; one the
-- game does not know at all is dropped.
local function withItem(self, m, tries)
  local Items = HSQ.Items
  local name, quality
  if Items and Items.Known then name, quality = Items.Known(m.id) end
  if name and quality then
    if m.kind == "loot" and quality < 4 then return end -- not an epic by this client's own data
    m.q = quality
    self:Push(m)
    return
  end
  if tries >= self.ITEM_TRIES then return end
  if Items and Items.RequestLoad then Items.RequestLoad(m.id) end
  C_Timer.After(2, function() withItem(Milestones, m, tries + 1) end)
end

function Milestones:OnMessage(d, sender, channel)
  if type(d) ~= "table" or type(sender) ~= "string" then return end
  local def = KINDS[d.k]
  if not (def and def.own) then return end
  local M, F = HSQ.Members, HSQ.Friends
  local member = M and M:Has(sender) or false
  local friend = false
  if channel == "GUILD" then
    if not member then return end
  elseif channel == "WHISPER" or channel == "BN" then
    if not member then
      if def.loot then return end -- loot is told to the guild only
      if channel ~= "BN" and not (F and F.OnGameLists and F:OnGameLists(sender)) then return end
      friend = true
    end
  else
    return
  end
  local kind = d.k
  local m = { kind = kind, name = sender, live = true, channel = channel, friend = friend or nil }
  if kind == "level" then
    if not Milestones.LevelMark(d.v) then return end
    local row = M and M.byName and M.byName[sender]
    local known = row and row.level
    -- close to what the roster says (it may not have heard of the new level yet)
    if type(known) == "number" and (d.v < known or d.v > known + 2) then return end
    m.v = d.v
  elseif kind == "wish" or kind == "loot" then
    if not int(d.id, 1, 1e7) then return end
    m.id = d.id
  elseif kind == "prof" then
    if not words(d.n, 40) or not int(d.v, self.PROF_TOP, 1e4) then return end
    m.n, m.v = d.n, d.v
  elseif kind == "recipe" then
    if not int(d.id, 1, 1e7) then return end
    local P = HSQ.Professions
    if P and P.InGame and not P:InGame(d.id) then return end
    m.id = d.id
    if d.f == 1 or d.f == true then
      -- "the first in the guild" only when this client knows of nobody else
      local alone = true
      if P and P.CraftersOfRecipe then
        for _, c in ipairs(P:CraftersOfRecipe(d.id) or {}) do
          local who = type(c) == "table" and c.name or c
          if who ~= sender then alone = false end
        end
      end
      m.first = alone or nil
    end
  elseif kind == "rep" then
    if not int(d.id, 1, 1e7) then return end
    if not factionName(d.id) and not words(d.n, 60) then return end
    m.id, m.n = d.id, words(d.n, 60) and d.n or nil
  end
  if not perMinute(sender) or not perTen(sender) then return end
  local now = Util.Now()
  m.t = int(d.t, 0, 1e11) and math.min(d.t, now) or now
  if m.id and (kind == "wish" or kind == "loot") then
    withItem(self, m, 1)
  else
    self:Push(m)
  end
end

---------------------------------------------------------------------------
-- Cheers
---------------------------------------------------------------------------
-- One cheer per moment, to a member whose own addon announced it.
function Milestones:Cheer(m)
  if type(m) ~= "table" or not m.live or m.cheered or not m.name or m.name == me() then return false end
  local def = KINDS[m.kind]
  if not (def and def.own) then return false end
  m.cheered = true
  HSQ:Fire("MILESTONES_RECENT") -- (the box shows it as cheered)
  return HSQ.Comm:Reply("MC", { k = m.kind, v = m.v, id = m.id, n = m.kind == "prof" and m.n or nil }, m.name, m.channel == "BN" and "BN" or "WHISPER", "BULK") and true or false
end

local cheerLimit = Util.Limiter(30, 2)

local function tellCheers(key)
  local c = Milestones.cheers and Milestones.cheers[key]
  if not c then return end
  Milestones.cheers[key] = nil
  local N = HSQ.Notify
  if not (N and N.Show) or #c.names == 0 then return end
  local what = Milestones:What(c.moment)
  local text
  if #c.names == 1 then
    text = string.format(L["%s cheered for you: %s."], c.names[1], what)
  elseif #c.names == 2 then
    text = string.format(L["%s and 1 other cheered for you: %s."], c.names[1], what)
  else
    text = string.format(L["%s and %d others cheered for you: %s."], c.names[1], #c.names - 1, what)
  end
  N:Show({ title = L["Milestones"], text = text, icon = Milestones:Icon(c.moment), long = true })
end

function Milestones:OnCheer(d, sender, channel)
  if type(d) ~= "table" or type(sender) ~= "string" then return end
  if channel ~= "WHISPER" and channel ~= "BN" then return end
  local def = KINDS[d.k]
  if not (def and def.own) then return end
  local M, F = HSQ.Members, HSQ.Friends
  if not (M and M:Has(sender)) and channel ~= "BN" and not (F and F.OnGameLists and F:OnGameLists(sender)) then return end
  if not cheerLimit(sender) then return end
  -- only for something I announced a short while ago
  local key = keyOf(d.k, d)
  local mineSent = self.sent and self.sent[key]
  if not mineSent or GetTime() - mineSent.at > self.SEEN_FOR then return end
  self.cheers = self.cheers or {}
  local c = self.cheers[key]
  if not c then
    c = { names = {}, by = {}, moment = { kind = mineSent.kind, v = mineSent.v, id = mineSent.id, n = mineSent.n } }
    self.cheers[key] = c
    C_Timer.After(self.CHEER_WAIT, function() tellCheers(key) end)
  end
  if c.by[sender] or #c.names >= 40 then return end
  c.by[sender] = true
  c.names[#c.names + 1] = sender
end

---------------------------------------------------------------------------
function Milestones:OnEnable()
  self.loginAt = GetTime()
  HSQ.Comm:Register("MS", function(d, sender, channel) Milestones:OnMessage(d, sender, channel) end)
  HSQ.Comm:Register("MC", function(d, sender, channel) Milestones:OnCheer(d, sender, channel) end)
  -- switching "Announce my big loot" by hand is an answer too
  HSQ:On("SETTING_CHANGED", function(key)
    if key == "milestones.shareLoot" then
      local st = mine()
      if st then st.lootAsked = true end
    end
  end)
  -- a fight starts: the notices on screen step aside (nothing pops up or stays over a fight)
  HSQ:OnWoW("PLAYER_REGEN_DISABLED", function()
    local T = HSQ.MilestoneToast
    if T and T.FadeAll then T:FadeAll() end
  end)
  -- a fight ended: what waited may show
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function()
    if #Milestones.queue > 0 then Milestones:SchedulePump(1) end
  end)
  -- what the box kept from before the login shows once the first quiet seconds are over
  C_Timer.After(self.LOGIN_QUIET + 1, function() HSQ:Fire("MILESTONES_RECENT") end)
end

-- /hsq cheer: a friend's small notice and a guildmate's banner, and three lines
-- in the recent moments box. /hsq cheer friend: a Battle.net friend's banner.
HSQ:RegisterSlash("cheer", function(arg)
  local name = me() or Util.UnitName("player") or "?"
  local now = Util.Now()
  local tests
  if arg == "friend" then
    tests = { { kind = "rep", name = name, id = 529, n = "Argent Dawn", t = now, friend = true, how = "bn" } }
  else
    tests = {
      { kind = "level", name = name, v = 40, t = now, friend = true, how = "friend" },
      { kind = "level", name = name, v = Milestones.MaxLevel(), t = now, how = "guild" },
    }
  end
  for _, m in ipairs(tests) do
    local view = Milestones:View(m)
    view.onClick = nil
    HSQ.SafeCall(present, view)
  end
  if arg ~= "friend" then
    Milestones:Remember({ kind = "prof", name = name, n = L["Alchemy"], v = Milestones.PROF_TOP, t = now - 3600, how = "both" })
    Milestones:Remember({ kind = "rep", name = name, id = 529, n = "Argent Dawn", t = now - 600, friend = true, how = "bn" })
    Milestones:Remember({ kind = "level", name = name, v = Milestones.MaxLevel(), t = now, how = "guild" })
  end
end, L["show a test milestone notice"])
