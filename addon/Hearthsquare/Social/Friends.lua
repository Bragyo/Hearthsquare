-- Friends who run Hearthsquare (Battle.net friends and character friends), for
-- the friends camp and for social pages shown to "guild + friends".
local _, HSQ = ...
local Friends = HSQ:NewModule("Friends")
local Util = HSQ.Util

Friends.list = {} -- name -> { via = "bn" | "char", id = gameAccountID, guild, t }

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if ok then return a, b, c end
end

-- Battle.net friends online in WoW on the same game: { name, id }
function Friends:BattleNetOnline()
  local out = {}
  local B = C_BattleNet
  local n = call(_G.BNGetNumFriends) or 0
  local project = _G.WOW_PROJECT_ID
  for i = 1, n do
    local accounts = (B and B.GetFriendNumGameAccounts and call(B.GetFriendNumGameAccounts, i)) or 0
    for j = 1, accounts do
      local info = B.GetFriendGameAccountInfo and call(B.GetFriendGameAccountInfo, i, j)
      if type(info) == "table" and info.isOnline and info.clientProgram == "WoW" and info.characterName
        and (not project or not info.wowProjectID or info.wowProjectID == project) then
        local name = Util.FullName(info.characterName)
        if name then out[#out + 1] = { name = name, id = info.gameAccountID } end
      end
    end
  end
  return out
end

-- Character friends online: { name }
function Friends:CharacterOnline()
  local out = {}
  local F = C_FriendList
  local n = (F and F.GetNumFriends and call(F.GetNumFriends)) or 0
  for i = 1, n do
    local info = F.GetFriendInfoByIndex and call(F.GetFriendInfoByIndex, i)
    if type(info) == "table" and info.connected and info.name then
      local name = Util.FullName(info.name)
      if name then out[#out + 1] = { name = name } end
    end
  end
  return out
end

-- Is this name one of my friends (Battle.net or character)? Doesn't need their addon.
function Friends:IsFriend(name)
  if self.list[name] then return true end
  for _, f in ipairs(self:BattleNetOnline()) do if f.name == name then return true end end
  for _, f in ipairs(self:CharacterOnline()) do if f.name == name then return true end end
  return false
end

function Friends:Hello()
  local data = { v = HSQ.version, guild = HSQ.DB:GuildKey() }
  for _, f in ipairs(self:BattleNetOnline()) do HSQ.Comm:SendBN("FH", data, f.id, "BULK") end
  for _, f in ipairs(self:CharacterOnline()) do
    if not HSQ.Members:Get(f.name) then HSQ.Comm:Send("FH", data, "WHISPER", f.name, "BULK") end
  end
end

-- Remember a friend who runs Hearthsquare. via = "bn" (Battle.net) or "char"
-- (friends list); guild = their guild's name, if they have one. The message
-- handlers below use this, and so can a demo.
function Friends:Note(name, via, guild)
  if type(name) ~= "string" or name == "" then return false end
  self.list[name] = { via = via == "bn" and "bn" or "char", id = HSQ.Comm.bnIds[name],
    guild = type(guild) == "string" and guild ~= "" and guild:sub(1, 48) or nil, t = Util.Now() }
  HSQ:Fire("FRIENDS_CHANGED")
  return true
end

-- Is this character on one of my own friends lists in the game (online or
-- not)? Only I can put somebody there.
function Friends:OnGameLists(name)
  if type(name) ~= "string" or name == "" then return false end
  local F = C_FriendList
  local n = (F and F.GetNumFriends and call(F.GetNumFriends)) or 0
  if type(n) ~= "number" or Util.IsSecret(n) then n = 0 end
  for i = 1, n do
    local info = F.GetFriendInfoByIndex and call(F.GetFriendInfoByIndex, i)
    if type(info) == "table" and Util.FullName(info.name) == name then return true end
  end
  for _, f in ipairs(self:BattleNetOnline()) do if f.name == name then return true end end
  return false
end

-- A "hello" only makes somebody a friend when they already are one in the
-- game: anyone can whisper an addon message, and a friend sees friends-only
-- pages and may ask for my gear. (Battle.net messages only ever come from
-- Battle.net friends.)
local function note(sender, channel, d)
  if channel ~= "BN" and not Friends:OnGameLists(sender) then return false end
  return Friends:Note(sender, channel == "BN" and "bn" or "char", type(d) == "table" and d.guild or nil)
end

-- What Hearthsquare knows about a friend who runs it ({ via, id, guild, t }), or nil.
function Friends:Runs(name)
  return name and self.list[name] or nil
end

---------------------------------------------------------------------------
-- The game's own friends lists (read only)
---------------------------------------------------------------------------
-- Names and details from the game can be hidden values: anything hidden is left out.
local function text(v)
  if type(v) == "string" and v ~= "" and not Util.IsSecret(v) then return v end
end
local function number(v)
  if type(v) == "number" and not Util.IsSecret(v) then return v end
end
local function flag(v)
  if Util.IsSecret(v) then return false end
  return v and true or false
end

-- The class file ("MAGE") for what the game gives: a file name or the class's name in the player's language.
local classFiles
local function classFile(file, localized)
  file = text(file)
  if file and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[file:upper()] then return file:upper() end
  localized = text(localized)
  if not localized then return nil end
  if not classFiles then
    classFiles = {}
    local male, female = _G.LOCALIZED_CLASS_NAMES_MALE, _G.LOCALIZED_CLASS_NAMES_FEMALE
    if type(male) == "table" then for f, n in pairs(male) do classFiles[n] = f end end
    if type(female) == "table" then for f, n in pairs(female) do classFiles[n] = f end end
  end
  return classFiles[localized]
end

-- Ask the game for a fresh friends list (it answers with its own event).
function Friends:Request()
  local F = C_FriendList
  if F and F.ShowFriends then call(F.ShowFriends) end
end

-- Everyone on the game's friends lists, online or not (character friends first,
-- then Battle.net friends). Each: { key, name, tag, via, online, elsewhere, class,
-- level, area, seen, note, bnName }
--   name: their character, when the game shows one; tag: their Battle.net name otherwise
--   elsewhere: online on Battle.net but not in this game; seen: when they were last online
function Friends:GameFriends()
  local out, byName = {}, {}
  local F = C_FriendList
  local n = number(F and F.GetNumFriends and call(F.GetNumFriends)) or 0
  for i = 1, n do
    pcall(function()
      local info = F.GetFriendInfoByIndex and call(F.GetFriendInfoByIndex, i)
      local name = type(info) == "table" and Util.FullName(info.name)
      if not name or byName[name] then return end
      local r = { key = name, name = name, via = "char", online = flag(info.connected), class = classFile(nil, info.className),
        level = number(info.level), area = text(info.area), note = text(info.notes) }
      if r.level and r.level <= 0 then r.level = nil end
      byName[name] = r
      out[#out + 1] = r
    end)
  end
  local B = C_BattleNet
  local project = _G.WOW_PROJECT_ID
  n = number(call(_G.BNGetNumFriends)) or 0
  for i = 1, n do
    pcall(function()
      local acc = B and B.GetFriendAccountInfo and call(B.GetFriendAccountInfo, i)
      if type(acc) ~= "table" then return end
      local game = type(acc.gameAccountInfo) == "table" and acc.gameAccountInfo or {}
      local online = flag(game.isOnline)
      local gameProject = number(game.wowProjectID)
      local here = online and text(game.clientProgram) == "WoW" and (not project or not gameProject or gameProject == project)
      local name = here and Util.FullName(game.characterName) or nil
      local tag = text(acc.battleTag)
      tag = tag and tag:match("^([^#]+)") or text(acc.accountName)
      if not name and not tag then return end
      local r = name and byName[name]
      if not r then
        r = { key = name or ("bn:" .. tostring(number(acc.bnetAccountID) or i)) }
        out[#out + 1] = r
        if name then byName[name] = r end
      end
      r.name, r.tag, r.via, r.bnName = name, tag, "bn", text(acc.accountName)
      r.online, r.elsewhere = here and true or false, online and not here
      if here then
        r.class = classFile(game.classFilename, game.className) or r.class
        r.level = number(game.characterLevel) or r.level
        r.area = text(game.areaName) or r.area
      end
      local last = number(acc.lastOnlineTime)
      if last and last > 0 then r.seen = last end
      r.note = text(acc.note) or r.note
    end)
  end
  return out
end

-- Every friend worth showing: the game's friends lists plus anyone who answered
-- as a Hearthsquare friend. The GameFriends fields, plus addon (true when they
-- run Hearthsquare), guild (their guild's name, when they said) and heard (when
-- their Hearthsquare last answered).
function Friends:All()
  local out = self:GameFriends()
  local byName, now = {}, Util.Now()
  for _, r in ipairs(out) do if r.name then byName[r.name] = r end end
  for name, f in pairs(self.list) do
    local r = byName[name]
    if not r then
      r = { key = name, name = name, via = f.via, online = now - f.t < 3600 }
      out[#out + 1] = r
    end
    r.addon, r.guild, r.heard = true, f.guild, f.t
  end
  return out
end

-- Friends with Hearthsquare, sorted, seen in the last hour.
function Friends:WithAddon()
  local out, now = {}, Util.Now()
  for name, f in pairs(self.list) do
    if now - f.t < 3600 then out[#out + 1] = { name = name, guild = f.guild, via = f.via } end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

function Friends:OnEnable()
  local helloLimit = Util.Limiter(60, 2) -- hellos answered per sender per minute
  HSQ.Comm:Register("FH", function(d, sender, channel)
    if (channel ~= "WHISPER" and channel ~= "BN") or not helloLimit(sender) then return end
    note(sender, channel, d)
    -- The answer goes to anyone who asks (I may be on their friends list and
    -- they not on mine): it says only what the game shows about me anyway.
    HSQ.Comm:Reply("FA", { v = HSQ.version, guild = HSQ.DB:GuildKey() }, sender, channel, "BULK")
  end)
  HSQ.Comm:Register("FA", function(d, sender, channel)
    if channel == "WHISPER" or channel == "BN" then note(sender, channel, d) end
  end)
  -- the game's own friends lists changed: screens showing them refresh (once a second at most)
  local waiting = false
  local function changed()
    if waiting then return end
    waiting = true
    C_Timer.After(1, function() waiting = false; HSQ:Fire("FRIENDS_CHANGED") end)
  end
  for _, event in ipairs({ "FRIENDLIST_UPDATE", "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_LIST_SIZE_CHANGED" }) do
    HSQ:OnWoW(event, changed)
  end
  C_Timer.After(Util.Jitter(20, 40), function() Friends:Hello() end)
  HSQ:Ticker(20 * 60, function() Friends:Hello() end)
end
