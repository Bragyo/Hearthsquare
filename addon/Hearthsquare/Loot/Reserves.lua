-- Soft and hard reserves: an in-game reserve sheet run by the loot master.
-- Raiders with Hearthsquare reserve from their screen; anyone else (PUGs) whispers
-- the loot master "!sr [item]" and gets an automatic reply (allowed by the game,
-- confirmed in Phase 0). Works even when only the loot master has the addon.
local _, HSQ = ...
local Reserves = HSQ:NewModule("Reserves")
local Ledger, L, Settings, Util, Items = HSQ.Ledger, HSQ.L, HSQ.Settings, HSQ.Util, HSQ.Items

Settings:DefineCategory("loot", L["Loot"], 25)
Settings:Define({
  key = "srCommands", category = "loot", type = "choice", default = "!sr|reserve",
  choices = { { value = "!sr|reserve", label = "!sr and reserve" }, { value = "!sr", label = "!sr only" },
    { value = "!res|reserve", label = "!res and reserve" }, { value = "sr|res", label = "sr and res" } },
  label = "Reserve command",
  help = "What players whisper you to reserve an item, for example \"!sr [item]\". \"!sr list\" shows their reserves and \"!sr cancel\" removes one.",
})
Settings:Define({
  key = "srPerPlayer", category = "loot", type = "range", min = 1, max = 6, step = 1, default = 2,
  label = "Reserves per player",
  help = "How many items each player may soft-reserve when you open a reserve sheet.",
})
Settings:Define({
  key = "srAutoReply", category = "loot", default = true,
  label = "Reply to reserve whispers automatically",
  help = "Confirms each reserve with a short whisper back, so players know it worked.",
})

-- A locked sheet: r = { name = { item ids } }, hard = { item id = name }.
-- A sheet too large for one record is written in parts that share "lid".
-- Every client checks the whole shape: a record that passes is safe to read.
Reserves.MAX_NAMES, Reserves.MAX_PER_NAME = 200, 12
local function validLock(d)
  if type(d) ~= "table" or type(d.team) ~= "string" or #d.team > 40 or type(d.r) ~= "table" then return false end
  if d.raid ~= nil and (type(d.raid) ~= "string" or #d.raid > 40) then return false end
  if d.lid ~= nil and (type(d.lid) ~= "string" or #d.lid > 40) then return false end
  -- a part says how many parts its sheet has (n) and which one it is (p)
  if d.n ~= nil or d.p ~= nil then
    if type(d.n) ~= "number" or type(d.p) ~= "number" or d.lid == nil then return false end
    if d.n ~= math.floor(d.n) or d.p ~= math.floor(d.p) or d.n < 2 or d.n > 50 or d.p < 1 or d.p > d.n then return false end
  end
  local count = 0
  for name, list in pairs(d.r) do
    count = count + 1
    if count > Reserves.MAX_NAMES or type(name) ~= "string" or name == "" or #name > Util.NAME_MAX then return false end
    if type(list) ~= "table" then return false end
    local n = 0
    for k, id in pairs(list) do
      n = n + 1
      if n > Reserves.MAX_PER_NAME or type(k) ~= "number" or type(id) ~= "number" or id ~= math.floor(id) or id < 1 or id > 1e9 then return false end
    end
  end
  if d.hard ~= nil then
    if type(d.hard) ~= "table" then return false end
    local n = 0
    for id, name in pairs(d.hard) do
      n = n + 1
      if n > Reserves.MAX_NAMES or type(id) ~= "number" or type(name) ~= "string" or #name > Util.NAME_MAX then return false end
    end
  end
  return true
end
Reserves.ValidLock = validLock

Ledger:RegisterKind("reslock", {
  right = "loot.run",
  allow = function(author, d) return type(d) == "table" and HSQ.Teams:IsLeader(d.team, author) end,
  validate = validLock,
})

---------------------------------------------------------------------------
-- The sheet (kept on the loot master's PC)
---------------------------------------------------------------------------
function Reserves:Sheet() return HSQ.DB.char.sheet end

-- how (raid loot, Loot/RaidReserves.lua): the rules of a live sheet: per,
-- twice (the same item may be reserved twice), blocked { [id] = true }, show
-- (everyone may see the list), grace (seconds after closing for those who have none).
function Reserves:Open(teamId, how)
  HSQ.DB.char.sheet = {
    open = true, locked = false, team = teamId, perPlayer = Settings:Get("srPerPlayer"),
    list = {}, hard = {}, unreadable = 0, opened = Util.Now(),
  }
  if how then
    local s = HSQ.DB.char.sheet
    s.live, s.perPlayer, s.twice, s.blocked, s.show, s.grace = true, how.per, how.twice or nil, how.blocked or {}, how.show ~= false, how.grace or 0
  end
  self:Broadcast()
  HSQ:Fire("RESERVES_CHANGED")
  return HSQ.DB.char.sheet
end

function Reserves:Close()
  HSQ.DB.char.sheet = nil
  self:Broadcast() -- (the raiders' screens let go of it too)
  HSQ:Fire("RESERVES_CHANGED")
end

-- An old sheet. A sheet that was never closed still counts in the next
-- session, so the loot master is warned when a session starts with one opened
-- more than OLD_AFTER ago (the user, 2026-12-10). Nothing is closed by itself:
-- the loot master decides.
Reserves.OLD_AFTER = 12 * 3600

-- How long ago the sheet was opened, in seconds. nil with no sheet, or when
-- its saved time cannot be read.
function Reserves:Age()
  local s = self:Sheet()
  local opened = s and s.opened
  if type(opened) ~= "number" or opened ~= opened then return nil end
  return math.max(0, Util.Now() - opened)
end

-- The sheet's age in words ("14 hours ago", "3 days ago") when it is old, else nil.
function Reserves:OldText()
  local age = self:Age()
  if not age or age <= Reserves.OLD_AFTER then return nil end
  local hours = math.floor(age / 3600)
  if hours < 48 then return Util.Plural(hours, L["1 hour ago"], L["%d hours ago"]) end
  return Util.Plural(math.floor(hours / 24), L["1 day ago"], L["%d days ago"])
end

-- May this player still change their reserves? Until the sheet is locked, and
-- on a live sheet for the last minute given to a player who had none.
function Reserves:MayChange(name)
  local s = self:Sheet()
  if not s or not s.open then return false end
  if not s.locked then return true end
  local till = type(s.late) == "table" and s.late[name]
  return type(till) == "number" and Util.Now() <= till
end

-- Add a reserve. Returns ok, message. words: what was typed, for a live sheet
-- (an item can be reserved there by its name alone).
function Reserves:Add(name, link, words)
  local s = self:Sheet()
  if not s or not s.open then return false, L["Reserves aren't open."] end
  if not self:MayChange(name) then return false, L["Reserves are locked."] end
  local id = Items.IdFromLink(link)
  local byName
  if not id and s.live then
    local why
    id, link, why = self:Resolve(words)
    if why then return false, why end
    if not id then byName = link end
  end
  if not id and not byName then return false, L["Link the item first (shift-click it)."] end
  if id and s.live and s.blocked and s.blocked[id] then return false, L["That item cannot be reserved in this raid."] end
  if id and s.live and HSQ.RaidLoot:HardFor(id) then return false, L["That item is hard reserved in this raid."] end
  local mine = s.list[name] or {}
  local same = 0
  for _, r in ipairs(mine) do
    if (id and r.id and Reserves.Same(r.id, id)) or (byName and r.name and r.name:lower() == byName:lower()) then same = same + 1 end
  end
  if same > 0 and not (s.twice and same < 2) then return false, L["You already reserved that."] end
  if #mine >= s.perPlayer then
    return false, string.format(L["You already have the most reserves allowed (%d). Cancel one first."], s.perPlayer)
  end
  -- the link is kept for showing; an over-long one (never a real link) is not
  mine[#mine + 1] = { id = id, link = (id and type(link) == "string" and #link <= 400) and link or nil, name = byName }
  s.list[name] = mine
  HSQ:Fire("RESERVES_CHANGED")
  return true, string.format(L["Reserved %s (%d/%d)."], byName or link, #mine, s.perPlayer)
end

-- Cancel one reserve (a given item, or the most recent one).
function Reserves:Cancel(name, link, words)
  local s = self:Sheet()
  if not s or not self:MayChange(name) then return false, L["Reserves are locked."] end
  local mine = s.list[name]
  if not mine or #mine == 0 then return false, L["You have no reserves."] end
  local id = link and Items.IdFromLink(link)
  words = not id and s.live and type(words) == "string" and words ~= "" and words:lower() or nil
  for i = #mine, 1, -1 do
    local hit = not id or mine[i].id == id
    if words then hit = (self.LabelOf(mine[i]) or ""):lower():find(words, 1, true) ~= nil end
    if hit then
      local removed = table.remove(mine, i)
      HSQ:Fire("RESERVES_CHANGED")
      return true, string.format(L["Canceled %s."], removed.link or removed.name or ("item " .. tostring(removed.id)))
    end
  end
  return false, L["You didn't reserve that."]
end

function Reserves:SetHard(link, name)
  local s = self:Sheet()
  local id = Items.IdFromLink(link)
  if not s or not id then return false end
  s.hard[id] = name
  HSQ:Fire("RESERVES_CHANGED")
  return true
end

function Reserves:ListFor(name)
  local s = self:Sheet()
  return s and s.list[name] or {}
end

-- The sheet as lock records. One record when it fits; a large sheet (a full
-- raid with long names) is cut into parts that share "lid", each small enough
-- for one guild record. Pure: tested offline.
Reserves.PART_BYTES = 1500
function Reserves.LockParts(s, raidId, newId)
  local names = {}
  for name, list in pairs(s.list or {}) do if #list > 0 then names[#names + 1] = name end end
  table.sort(names)
  local parts, r, size = {}, {}, 0
  for _, name in ipairs(names) do
    local ids = {}
    for _, x in ipairs(s.list[name]) do ids[#ids + 1] = x.id end
    local cost = #name + 8 + 8 * #ids
    if size > 0 and size + cost > Reserves.PART_BYTES then
      parts[#parts + 1] = r
      r, size = {}, 0
    end
    r[name], size = ids, size + cost
  end
  parts[#parts + 1] = r
  local out = {}
  local lid = #parts > 1 and newId() or nil
  for i, part in ipairs(parts) do
    out[i] = { team = s.team, raid = raidId, r = part, lid = lid, n = lid and #parts or nil, p = lid and i or nil,
      hard = i == 1 and s.hard or nil }
  end
  return out
end

-- Lock the sheet (before the pull). Guild raids also record it permanently.
-- Returns true, or false and why when the guild record could not be written
-- (the sheet is still locked for tonight; only the bonus for next time is lost).
-- A sheet in parts that stops half-way is not counted by anybody (Streaks
-- wants every part), and locking again writes the whole sheet anew.
function Reserves:Lock()
  local s = self:Sheet()
  if not s then return false end
  s.locked = true
  local failed
  if HSQ.DB:GuildKey() and s.team then
    local cur = HSQ.Raids:Current()
    for _, part in ipairs(Reserves.LockParts(s, cur and cur.id, function() return Util.NewId("k") end)) do
      local e, err = Ledger:Add("reslock", part)
      if not e then failed = err or "?"; break end
    end
  end
  self:Broadcast()
  HSQ:Fire("RESERVES_CHANGED")
  if failed then
    HSQ:Debug("reserve lock not recorded:", failed)
    return false, L["The reserves are locked for tonight, but the sheet could not be saved for the guild. Press Lock again to save it: until then tonight does not count toward the reserve bonus."]
  end
  return true
end

-- How many raids in a row each player has reserved this item (this one included),
-- for the reserve bonus. Winning the item resets it. Each earlier raid counts
-- once, however often its sheet was locked, and only if the player was there.
function Reserves:Streaks(teamId, itemId)
  local s = self:Sheet()
  local out = {}
  if not s then return out end
  for name, list in pairs(s.list) do
    for _, x in ipairs(list) do if Reserves.Is(x, itemId) then out[name] = 1 end end
  end
  if not next(out) then return out end
  -- one locked sheet per raid: the last whole one (sheets locked outside a raid
  -- count per day). A sheet written in parts (the same "lid") is read as one
  -- sheet, and only when every part is there: half a sheet would give some
  -- raiders their night and the others not. (Parts written before they were
  -- numbered carry no count, and are taken as they come.)
  local byId, perKey, keys = {}, {}, {}
  local cur = HSQ.Raids:Current()
  for _, e in ipairs(Ledger:Entries("reslock")) do
    if e.d.team == teamId and e.t < (s.opened or math.huge) and type(e.d.r) == "table"
      and not (cur and e.d.raid ~= nil and e.d.raid == cur.id) then
      local key = e.d.raid ~= nil and ("r" .. tostring(e.d.raid)) or ("d" .. math.floor(e.t / 86400))
      local id = e.d.lid and (Ledger.Author(e.c) .. ":" .. e.d.lid) or (e.c .. ":" .. e.s)
      local sheet = byId[id]
      if not sheet or sheet.key ~= key then
        sheet = { id = id, key = key, t = e.t, n = e.d.lid and tonumber(e.d.n) or nil, got = {}, have = 0,
          d = { raid = e.d.raid, r = {} } }
        byId[id] = sheet
        if not perKey[key] then perKey[key] = {}; keys[#keys + 1] = key end
        local list = perKey[key]
        list[#list + 1] = sheet
      end
      local p = tonumber(e.d.p) or (sheet.have + 1)
      if not sheet.got[p] then sheet.got[p] = true; sheet.have = sheet.have + 1 end
      for name, list in pairs(e.d.r) do sheet.d.r[name] = list end
    end
  end
  local locks = {}
  for _, key in ipairs(keys) do
    local list = perKey[key]
    for i = #list, 1, -1 do
      if not list[i].n or list[i].have >= list[i].n then locks[#locks + 1] = list[i]; break end
    end
  end
  local main = function(n) return HSQ.Alts and HSQ.Alts:MainOf(n) or n end
  -- was this player (or one of their characters) in that raid?
  local function attended(e, name)
    local raid = e.d.raid ~= nil and HSQ.Raids:Get(e.d.raid)
    if not raid or #raid.snaps == 0 then return true end -- no attendance kept for it: give the benefit of the doubt
    local who = main(name)
    for _, snap in ipairs(raid.snaps) do
      for _, n in ipairs(snap.names) do if n == name or main(n) == who then return true end end
      for _, n in ipairs(snap.bench) do if n == name or main(n) == who then return true end end
    end
    return false
  end
  -- winning the item ends the run, whichever of the player's characters won it
  local won = {}
  for _, e in ipairs(HSQ.Session.Awards()) do
    if e.d.team == teamId and Reserves.Same(e.d.item, itemId) then
      local who = main(e.d.to)
      won[who] = math.max(won[who] or 0, e.t)
    end
  end
  for name in pairs(out) do
    local wonAt = won[main(name)]
    for i = #locks, 1, -1 do
      local e = locks[i]
      if wonAt and wonAt >= e.t then break end
      local had = false
      local list = e.d.r[name]
      for _, id in ipairs(type(list) == "table" and list or {}) do if Reserves.Same(id, itemId) then had = true end end
      if not had or not attended(e, name) then break end
      out[name] = out[name] + 1
    end
  end
  return out
end

---------------------------------------------------------------------------
-- Group messages: tell raiders with Hearthsquare that a sheet is open
---------------------------------------------------------------------------
function Reserves:GroupChannel()
  local run = HSQ.RaidLoot and HSQ.RaidLoot.run
  if run and run.practice then return nil end -- a practice raid says nothing to anybody
  if IsInRaid() then return "RAID" elseif IsInGroup() then return "PARTY" end
end

function Reserves:Broadcast()
  local s, channel = self:Sheet(), self:GroupChannel()
  if not channel then return end
  HSQ.Comm:Send("SO", s and { owner = HSQ.Members.me, id = tonumber(s.opened), per = s.perPlayer, locked = s.locked, open = s.open,
    lv = s.live and 1 or nil, tw = s.live and s.twice and 1 or nil, sh = s.live and s.show and 1 or nil } or { open = false },
    channel, nil, "ALERT")
  if s and s.live then self:ShareList() end
end

---------------------------------------------------------------------------
-- Whisper commands (PUG-friendly)
---------------------------------------------------------------------------
local function commandWords()
  local words = {}
  for w in (Settings:Get("srCommands") or "!sr"):gmatch("[^|]+") do words[#words + 1] = w:lower() end
  return words
end

-- Parse "!sr [item]", "!sr list", "!sr cancel [item]". Returns action, link or nil.
function Reserves.Parse(text, words)
  if type(text) ~= "string" then return nil end
  local lower = text:lower()
  for _, w in ipairs(words) do
    local escaped = w:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")
    local rest = lower:match("^%s*" .. escaped .. "%s*(.*)$")
    -- the command is a word of its own: "reserved that, ty" or "result?" is talk
    if rest and w:find("^%w") and lower:match("^%s*" .. escaped .. "[%w\128-\255']") then rest = nil end
    if rest then
      local links = Items.LinksIn(text)
      if rest:match("^list") or rest:match("^info") then return "list" end
      -- the third value is what was typed after the command, in its own letters
      local typed = Util.Trim(text:sub(#lower - #rest + 1))
      if rest:match("^cancel") or rest:match("^remove") then return "cancel", links[1], Util.Trim(typed:sub(7)) end
      return "add", links[1], typed, not w:find("^%w")
    end
  end
  return nil
end

-- An item in an answer goes by its name in brackets: half a link (its color taken
-- off) is something the game may refuse to send.
function Reserves.Plain(text)
  return (text:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]+:", ""):gsub("|r", ""))
end

local replyQueue, replying = {}, false
local function pumpReplies()
  local item = table.remove(replyQueue, 1)
  if not item then replying = false; return end
  HSQ.Util.SendChat(item.text, "WHISPER", item.to)
  C_Timer.After(0.6, pumpReplies)
end
function Reserves:Reply(to, text)
  if not Settings:Get("srAutoReply") then return end
  replyQueue[#replyQueue + 1] = { to = to, text = "[Hearthsquare] " .. Reserves.Plain(text) }
  if not replying then replying = true; pumpReplies() end
end

function Reserves:OnWhisper(text, sender)
  local s = self:Sheet()
  if not s or not s.open then return end
  if Util.IsSecret(sender) or Util.IsSecret(text) then
    s.unreadable = (s.unreadable or 0) + 1
    HSQ:Fire("RESERVES_CHANGED")
    return
  end
  local action, link, words, sure = Reserves.Parse(text, commandWords())
  if not action then return end
  -- a plain word ("reserve ...") without a link is only a reserve when the rest
  -- is an item we know; "reserve me a spot" is talk, and talk gets no answer
  if action == "add" and not link and not sure and not (s.live and self:Resolve(words)) then return end
  local name = Util.FullName(sender)
  if s.live and not self:InRaid(name) then return end
  local ok, msg
  if action == "list" then
    local mine = self:ListFor(name)
    if #mine == 0 then msg = L["You have no reserves."]
    else
      local parts = {}
      for _, x in ipairs(mine) do parts[#parts + 1] = x.link or x.name or ("item " .. tostring(x.id)) end
      msg = L["Your reserves: "] .. table.concat(parts, ", ")
    end
    ok = true
  elseif action == "cancel" then
    ok, msg = self:Cancel(name, link, words)
  else
    ok, msg = self:Add(name, link, words)
  end
  self:Reply(sender, msg)
  return ok
end

-- A short how-to for raid chat (sent from a button click).
function Reserves:AnnounceText()
  local s = self:Sheet()
  local cmd = commandWords()[1] or "!sr"
  return string.format(L["Soft reserve is open: whisper me %s [item] (%d per player). %s list to check, %s cancel to undo."],
    cmd, s and s.perPlayer or 2, cmd, cmd)
end

function Reserves:Announce()
  local channel = self:GroupChannel()
  if not channel then HSQ:Print(L["Join a group to announce."]); return end
  HSQ.Util.SendChat(self:AnnounceText(), channel)
end

---------------------------------------------------------------------------
-- Raider side: reserve through the addon
---------------------------------------------------------------------------
Reserves.ASK_AFTER = 6 -- seconds after a login or reload before I ask what is up
Reserves.remote = nil -- the sheet someone else is running: { owner, per, locked, open }

function Reserves:RequestReserve(link, cancel)
  local r = self.remote
  if not (r and r.open and r.owner) then return false end
  HSQ.Comm:Send("SR", { l = link, cancel = cancel or nil }, "WHISPER", r.owner, "ALERT")
  return true
end

function Reserves:OnEnable()
  HSQ:OnWoW("CHAT_MSG_WHISPER", function(text, sender) Reserves:OnWhisper(text, sender) end)
  -- "A reserve sheet is open" comes on the group's channel from whoever runs
  -- it: the group's leader or an assistant. Never by whisper, and nobody but
  -- the sheet's owner (or the group's leader) closes or replaces it.
  HSQ.Comm:Register("SO", function(d, sender, channel)
    if type(d) ~= "table" or (channel ~= "RAID" and channel ~= "PARTY" and channel ~= "INSTANCE_CHAT") then return end
    local Raids = HSQ.Raids
    local r = Reserves.remote
    if r and r.owner ~= sender then
      -- somebody else's sheet is up: only the leader takes over from an assistant,
      -- or anyone entitled once that owner no longer helps lead the group
      local owners = Raids.GroupRole(r.owner)
      local gone = owners == false or owners == 0
      if not d.open or not (gone or (Raids.GroupRole(sender) == 2 and owners ~= 2)) then return end
    end
    if not Raids.MayLeadLoot(sender) then return end
    if d.open then
      local per = tonumber(d.per)
      per = (per and per == per) and math.floor(math.max(1, math.min(6, per))) or 2
      -- another sheet than the one I knew: what I had on that one is over
      local id = tonumber(d.id)
      local same = r ~= nil and r.owner == sender and r.id == id
      if not same then Reserves.myRemote = nil end
      local list = same and r.list or nil
      Reserves.remote = { owner = sender, id = id, per = per, locked = d.locked and true or false, open = true,
        live = d.lv == 1 or nil, twice = d.tw == 1 or nil, show = d.sh == 1 or nil, list = d.sh == 1 and list or nil }
    else
      Reserves.remote, Reserves.myRemote = nil, nil
    end
    HSQ:Fire("RESERVES_CHANGED")
  end)
  HSQ.Comm:Register("SR", function(d, sender)
    if type(d) ~= "table" or type(d.l) ~= "string" or #d.l > 400 then return end
    local s = Reserves:Sheet()
    if s and s.live and not Reserves:InRaid(sender) then return end
    local ok, msg
    if d.cancel then ok, msg = Reserves:Cancel(sender, d.l, d.l) else ok, msg = Reserves:Add(sender, d.l, d.l) end
    HSQ.Comm:Send("SA", { ok = ok, msg = msg, list = Reserves:ListFor(sender) }, "WHISPER", sender, "ALERT")
  end)
  -- The answer to my reserve: only from the player whose sheet I reserved on,
  -- and only a list of the shape this addon sends.
  HSQ.Comm:Register("SA", function(d, sender)
    if type(d) ~= "table" then return end
    local r = Reserves.remote
    if not (r and r.owner == sender) then return end
    local list = {}
    if type(d.list) == "table" then
      for _, x in ipairs(d.list) do
        if #list >= 12 then break end
        if type(x) == "table" and (type(x.id) == "number" or (r.live and type(x.name) == "string" and #x.name <= Reserves.NAME_LEN)) then
          list[#list + 1] = { id = type(x.id) == "number" and x.id or nil, link = (type(x.link) == "string" and #x.link <= 400) and x.link or nil,
            name = type(x.id) ~= "number" and x.name or nil }
        end
      end
    end
    Reserves.myRemote = list
    if HSQ.Notify and type(d.msg) == "string" then HSQ.Notify:Show({ title = L["Reserves"], text = d.msg:sub(1, 300) }) end
    HSQ:Fire("RESERVES_CHANGED")
  end)
  -- "What is up?": I just logged in or reloaded in a group. Whoever runs the loot
  -- there answers with the sheet and the items that are up.
  HSQ.Comm:Register("LA", function(d, sender, channel)
    if type(d) ~= "table" or (channel ~= "RAID" and channel ~= "PARTY" and channel ~= "INSTANCE_CHAT") then return end
    if sender == HSQ.Members.me or Util.IsSecret(sender) then return end
    HSQ:Fire("LOOT_ASKED", sender)
  end)
  C_Timer.After(Reserves.ASK_AFTER, function()
    local channel = Reserves:GroupChannel()
    if channel and HSQ.Comm.enabled then HSQ.Comm:Send("LA", { v = 1 }, channel, nil, "ALERT") end
  end)
  -- a newly joined raider learns the sheet is open
  HSQ:OnWoW("GROUP_ROSTER_UPDATE", HSQ.Util.Throttle(function()
    local s = Reserves:Sheet()
    if s and s.open then Reserves:Broadcast() end
  end, 10))
end
