-- Messaging between Hearthsquare users.
--
-- A message is a type plus a Lua value. It is serialized, compressed by the game
-- when possible, turned into Base64 text, and split into packets that fit the
-- game's 255-byte limit. Packets wait in a queue and go out at a pace the game
-- accepts (Phase 0 measured about 10 at once before throttling).
--
-- Packet text: <protocol digit><z|r><message id>:<part>/<total>:<payload>
--   z = compressed, r = raw
local _, HSQ = ...
local Comm = HSQ:NewModule("Comm")
local Util, Encode, L = HSQ.Util, HSQ.Encode, HSQ.L
-- (Core/Work.lua loads first in the game; a reduced load without it measures nothing)
local NO_METER = { Received = function() end, Sent = function() end, Time = function() end,
  Timed = function(_, fn, ...) return fn(...) end }
local Meter = HSQ.Work and HSQ.Work.Meter or NO_METER
local clock = HSQ.Work and HSQ.Work.Clock or function() return 0 end

local MAX_PACKET = 250          -- game limit is 255 bytes
local HEADER_ROOM = 14          -- longest header we build
local MAX_PARTS = 64            -- longest message: about 15 KB of encoded text
local REASSEMBLY_TIMEOUT = 60   -- seconds to wait for missing parts
local MAX_OPEN_PER_SENDER = 4   -- unfinished messages kept per sender
local BURST = 8                 -- packets we may send at once (game allows ~10)
local REFILL = 1.0              -- packets per second after the burst
local BACKOFF = 2.5             -- pause after the game says "too fast"
local SENDER_WINDOW, SENDER_LIMIT = 10, 60  -- at most 60 packets per 10 s from one player
local MAX_QUEUE = 500           -- packets that may wait to be sent (about 8 minutes' worth)
local BLOCKED_POLL = 3          -- seconds between looks while everything waiting is held back

Comm.enabled = true             -- the sandbox switches messaging off completely
-- shed: packets dropped because the queue was full; coalesced: messages not queued
-- twice; timers: pump timers started; stale: guild packets dropped because the
-- character is in another guild now
Comm.stats = { sent = 0, received = 0, messages = 0, throttled = 0, dropped = 0, failed = 0, queuedMax = 0,
  shed = 0, coalesced = 0, timers = 0, stale = 0 }
Comm.MAX_QUEUE = MAX_QUEUE

local PRIORITIES = { ALERT = 1, NORMAL = 2, BULK = 3 }
local queues = { {}, {}, {} }
local tokens, lastRefill, pausedUntil = BURST, 0, 0

local handlers = {}
-- Which module registered each message type (Core/Init.lua, Owners). While
-- that module sleeps (its feature is switched off, Core/Features.lua) its
-- messages are neither handled nor sent. Ledger and sync types are the core's
-- and never sleep.
local owners = {}
local asleep = HSQ.asleep or {}
Comm.owners = owners
-- who (optional): the owning module's name, for a type registered later than OnEnable.
function Comm:Register(msgType, fn, who)
  -- one handler per message type: a second module using the same name would
  -- silently switch the first one off
  assert(handlers[msgType] == nil, "message type registered twice: " .. tostring(msgType))
  handlers[msgType] = fn
  owners[msgType] = who or (HSQ.Owner and HSQ:Owner()) or nil
end

-- Is this message type's feature switched off right now?
function Comm:Asleep(msgType)
  local who = owners[msgType]
  return who ~= nil and asleep[who] == true
end

---------------------------------------------------------------------------
-- Building packets
---------------------------------------------------------------------------
local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"
local function base36(n)
  local s = ""
  repeat
    local d = n % 36
    s = B36:sub(d + 1, d + 1) .. s
    n = (n - d) / 36
  until n == 0
  return s
end

-- (a second addon of ours on the same prefix counts from far away: two messages of one
-- player must never carry the same id at the same time)
local nextId = math.random(0, 1000) + (HSQ.idsFrom or 0)
local function newMessageId()
  nextId = (nextId + 1) % 1679616 -- 36^4: ids stay 1-4 characters
  return base36(nextId)
end

-- Returns a list of packet strings, or nil and a reason.
function Comm:BuildPackets(msgType, data)
  local ok, body = pcall(Encode.Serialize, { t = msgType, d = data })
  if not ok then return nil, body end
  local packed, compressed = Encode.Compress(body)
  local text = Encode.ToBase64(packed)
  local room = MAX_PACKET - HEADER_ROOM
  local total = math.max(1, math.ceil(#text / room))
  if total > MAX_PARTS then return nil, "message too large" end
  local head = tostring(HSQ.PROTOCOL) .. (compressed and "z" or "r") .. newMessageId() .. ":"
  local packets = {}
  for i = 1, total do
    packets[i] = head .. i .. "/" .. total .. ":" .. text:sub((i - 1) * room + 1, i * room)
  end
  return packets
end

---------------------------------------------------------------------------
-- Reading packets (input comes from other players: check everything)
---------------------------------------------------------------------------
local buffers = {}       -- [sender .. "\1" .. id] = { parts, count, total, flag, started, sender }
local openPerSender = {}
local senderWindows = {} -- [sender] = { start, count }
local newerSeen = false

local function dropBuffer(key)
  local b = buffers[key]
  if not b then return end
  buffers[key] = nil
  openPerSender[b.sender] = math.max(0, (openPerSender[b.sender] or 1) - 1)
end

local function sweep(now)
  for key, b in pairs(buffers) do
    if now - b.started > REASSEMBLY_TIMEOUT then dropBuffer(key) end
  end
end

local function rateLimited(sender, now)
  local w = senderWindows[sender]
  if not w or now - w.start > SENDER_WINDOW then
    w = { start = now, count = 0 }
    senderWindows[sender] = w
  end
  w.count = w.count + 1
  return w.count > SENDER_LIMIT
end

-- Feed one packet. Returns msgType, data when a message is complete.
function Comm:ReadPacket(sender, text)
  local now = GetTime()
  if rateLimited(sender, now) then Comm.stats.dropped = Comm.stats.dropped + 1; return end
  local proto, flag, id, part, total, payload = text:match("^(%d)([zr])(%w+):(%d+)/(%d+):(.*)$")
  if not proto then return end
  proto, part, total = tonumber(proto), tonumber(part), tonumber(total)
  if proto ~= HSQ.PROTOCOL then
    if proto > HSQ.PROTOCOL and not newerSeen then
      newerSeen = true
      HSQ:Fire("NEWER_VERSION_SEEN", sender)
    end
    return
  end
  if part < 1 or total < 1 or part > total or total > MAX_PARTS or #payload > MAX_PACKET then return end

  local key = sender .. "\1" .. id
  local b = buffers[key]
  local whole
  if not b and total == 1 then
    -- A message in one packet is whole already: it takes no place among the
    -- unfinished ones, so unfinished messages can never shut it out (the loot
    -- session's messages are all this small).
    whole = payload
  else
    if not b then
      if (openPerSender[sender] or 0) >= MAX_OPEN_PER_SENDER then
        -- Unfinished messages whose time is up make room first. Without this
        -- a sender whose packets were lost four times (a reload or a loading
        -- screen in the middle of a message) stayed shut out until a sweep
        -- happened to run for somebody else's message.
        sweep(now)
        if (openPerSender[sender] or 0) >= MAX_OPEN_PER_SENDER then return end
      end
      b = { parts = {}, count = 0, total = total, flag = flag, started = now, sender = sender }
      buffers[key] = b
      openPerSender[sender] = (openPerSender[sender] or 0) + 1
    end
    if b.total ~= total or b.flag ~= flag then dropBuffer(key); return end
    if not b.parts[part] then
      b.parts[part] = payload
      b.count = b.count + 1
    end
    if b.count < b.total then
      if math.random() < 0.05 then sweep(now) end
      return
    end
    dropBuffer(key)
    whole = table.concat(b.parts)
  end

  local raw = Encode.FromBase64(whole)
  if not raw then return end
  if flag == "z" then
    raw = Encode.Decompress(raw)
    if not raw then return end
  end
  local msg = Encode.Deserialize(raw)
  if type(msg) ~= "table" or type(msg.t) ~= "string" then return end
  return msg.t, msg.d
end

---------------------------------------------------------------------------
-- Sending queue
--
-- Packets wait in three queues (alerts, normal, bulk). Each belongs to a
-- message record, so a whole message can be dropped or replaced as long as
-- none of its packets has left yet (a half-sent message would only waste the
-- receivers' time).
---------------------------------------------------------------------------
local function inInstance()
  local inside = IsInInstance()
  return inside and true or false
end

-- Guild messages wait while we're inside an instance (the game hides the guild there).
local function channelReady(channel)
  if channel == "GUILD" then return IsInGuild() and not inInstance() end
  if channel == "PARTY" or channel == "RAID" or channel == "INSTANCE_CHAT" then return IsInGroup() end
  return true
end

-- The guild a guild message is for: the game's name of the guild when it was
-- written, looked at again as it leaves. A message for a guild the character
-- has left never goes to the next one (it waited in an instance, behind the
-- pace or while out of any guild). nil while the game does not name a guild.
local function guildName()
  local DB = HSQ.DB
  if not DB or not DB.GuildKey then return nil end
  local key = DB:GuildKey()
  -- inside an instance the game may hide the name: it is the guild it was
  if key == nil and DB.GuildHidden and DB:GuildHidden() then key = DB.activeGuild end
  return key
end

-- May a guild message leave now? Not while the game names no guild (never
-- guess), and never for another guild than the one named now. A message
-- written before the game named the guild (the first seconds of a login)
-- belongs to the first guild named; a switch seen before that drops it
-- (Comm:DropOtherGuilds).
local function guildMayGo(msg, now)
  if now == nil then return false end
  if msg.guild == nil then msg.guild = now end
  return msg.guild == now
end

local queued = 0        -- packets waiting, all priorities
local bySig = {}        -- [signature] = message not fully sent yet (same type, text and target)
local byKey = {}        -- [key] = message none of whose packets has left yet

local function forget(msg)
  if bySig[msg.sig] == msg then bySig[msg.sig] = nil end
  if msg.key and byKey[msg.key] == msg then byKey[msg.key] = nil end
end

-- Take the packets of dropped messages out of one queue.
local function compact(q)
  local n = 0
  for i = 1, #q do
    local item = q[i]
    if not item.msg.dead then n = n + 1; q[n] = item end
  end
  for i = #q, n + 1, -1 do q[i] = nil end
end

-- Drop a whole message that has not started to leave. Returns true when dropped.
local function dropMessage(msg, lazy)
  if msg.dead or msg.sent > 0 then return false end
  msg.dead = true
  queued = queued - msg.n
  forget(msg)
  if not lazy then compact(queues[msg.prio]) end
  return true
end

-- Drop what is left of the guild messages `gone(msg)` picks. A message that
-- already started loses its unsent parts too (the receivers' half message
-- times out). Returns the number of messages dropped.
local function dropGuild(gone)
  local dropped = 0
  for p = 1, 3 do
    local q, changed = queues[p], false
    for i = 1, #q do
      local item = q[i]
      local msg = item.msg
      if item.channel == "GUILD" and not msg.dead and gone(msg) then
        msg.dead = true
        queued = queued - (msg.n - msg.sent)
        Comm.stats.stale = Comm.stats.stale + (msg.n - msg.sent)
        forget(msg)
        dropped, changed = dropped + 1, true
      end
    end
    if changed then compact(q) end
  end
  return dropped
end

-- The character is in another guild, or in none: what waited for the old one
-- goes. newKey: the new guild's name, nil when out of any guild. Messages
-- written before the game named any guild go too (their guild is not sure).
function Comm:DropOtherGuilds(newKey)
  return dropGuild(function(msg) return newKey == nil or msg.guild ~= newKey end)
end

-- The guild named now, seen as a message is written or sent. When it is not
-- the one seen last, what was written for another guild goes (a switch the
-- DB has not noticed yet). Looks at the queue only when the name changes.
local lastGuild
local function noticeGuild(now)
  if now == nil or now == lastGuild then return end
  if lastGuild ~= nil then dropGuild(function(msg) return msg.guild ~= nil and msg.guild ~= now end) end
  lastGuild = now
end

-- Make room for `need` packets of a message of priority `prio`: the oldest
-- waiting bulk messages go first, and only an alert may push out normal ones.
local function makeRoom(need, prio)
  local last = (prio == 1) and 2 or 3
  for p = 3, last, -1 do
    local q, changed = queues[p], false
    for i = 1, #q do
      if queued + need <= MAX_QUEUE then break end
      local msg = q[i].msg
      if dropMessage(msg, true) then
        changed = true
        Comm.stats.shed = Comm.stats.shed + msg.n
      end
    end
    if changed then compact(q) end
    if queued + need <= MAX_QUEUE then return true end
  end
  return queued + need <= MAX_QUEUE
end

local SUCCESS = 0
local function throttleCodes()
  local E = _G.Enum and _G.Enum.SendAddonMessageResult
  return (E and E.AddonMessageThrottle) or 3, (E and E.ChannelThrottle) or 8
end

local function transmit(item)
  if item.channel == "BN" then
    -- Battle.net friends (any guild, or none)
    local send = (C_BattleNet and C_BattleNet.SendGameData) or _G.BNSendGameData
    local okB = send and pcall(send, item.target, HSQ.PREFIX, item.packet)
    return okB and "ok" or "fail"
  end
  -- a whisper goes to a full name: hand it over in the form the game wants, at the last moment
  local target = item.target
  if item.channel == "WHISPER" then target = Util.LinkName(target) end
  local ok, res = pcall(C_ChatInfo.SendAddonMessage, HSQ.PREFIX, item.packet, item.channel, target)
  if not ok then return "fail" end
  if res == nil or res == true or res == SUCCESS then return "ok" end
  local t1, t2 = throttleCodes()
  if res == t1 or res == t2 then return "throttled" end
  return "fail"
end

function Comm:Pump()
  local now = GetTime()
  tokens = math.min(BURST, tokens + (now - lastRefill) * REFILL)
  lastRefill = now
  if now < pausedUntil then self:SchedulePump(pausedUntil - now); return end
  -- guild messages for a guild the character is no longer in never leave
  local guild = guildName()
  noticeGuild(guild)

  local sentSomething = true
  while tokens >= 1 and sentSomething do
    sentSomething = false
    for p = 1, 3 do
      local q = queues[p]
      for i = 1, #q do
        local item = q[i]
        if channelReady(item.channel) and (item.channel ~= "GUILD" or guildMayGo(item.msg, guild)) then
          local result = transmit(item)
          if result == "throttled" then
            Comm.stats.throttled = Comm.stats.throttled + 1
            tokens, pausedUntil = 0, now + BACKOFF
            self:SchedulePump(BACKOFF)
            return
          end
          table.remove(q, i)
          queued = queued - 1
          local msg = item.msg
          msg.sent = msg.sent + 1
          if msg.key and byKey[msg.key] == msg then byKey[msg.key] = nil end -- started: no longer replaceable
          if msg.sent >= msg.n then forget(msg) end
          if result == "ok" then
            Comm.stats.sent = Comm.stats.sent + 1
            tokens = tokens - 1
          else
            Comm.stats.failed = Comm.stats.failed + 1
          end
          sentSomething = true
          break
        end
      end
      if sentSomething then break end
    end
  end

  if queued > 0 then
    if tokens >= 1 then
      -- we may send, yet nothing could leave: every waiting packet is held back
      -- by its channel (guild messages inside an instance). Look again slowly.
      self:SchedulePump(BLOCKED_POLL)
    else
      self:SchedulePump(math.max((1 - tokens) / REFILL, 0.2))
    end
  end
end

-- One timer at most. (Each Send used to start another once-a-second loop while
-- a backlog existed.) A request for an earlier time replaces the waiting timer.
local timerDue, timerId = nil, 0
function Comm:SchedulePump(delay)
  delay = delay or 0
  local due = GetTime() + delay
  if timerDue and timerDue <= due + 0.05 then return end
  timerDue = due
  timerId = timerId + 1
  local id = timerId
  Comm.stats.timers = Comm.stats.timers + 1
  C_Timer.After(delay, function()
    if id ~= timerId then return end -- replaced by an earlier one
    timerDue = nil
    Comm:Pump()
  end)
end

-- Put a built message in its queue.
local function enqueue(msgType, packets, channel, target, priority, key)
  local prio = PRIORITIES[priority or "NORMAL"] or 2
  -- The very same message (type, text, channel, target) is already waiting:
  -- once is enough. Packets differ only in their message id, so compare the text.
  local parts = {}
  for i, packet in ipairs(packets) do parts[i] = packet:match("^[^:]*:%d+/%d+:(.*)$") or packet end
  -- a guild message is for the guild of the moment (nil: not named yet)
  local guild = channel == "GUILD" and guildName() or nil
  noticeGuild(guild)
  local sig = msgType .. "\1" .. tostring(channel) .. "\1" .. tostring(target or "") .. "\1" .. tostring(guild or "")
    .. "\1" .. table.concat(parts)
  local same = bySig[sig]
  if same and not same.dead and same.sent < same.n then
    Comm.stats.coalesced = Comm.stats.coalesced + 1
    return true
  end
  -- a newer message with the same key replaces one that is still waiting whole
  if key and byKey[key] then dropMessage(byKey[key]) end
  if queued + #packets > MAX_QUEUE and not makeRoom(#packets, prio) then
    Comm.stats.shed = Comm.stats.shed + #packets
    HSQ:Debug("send queue full, dropped:", msgType)
    return false, "queue full"
  end
  local msg = { n = #packets, sent = 0, prio = prio, sig = sig, key = key, guild = guild }
  bySig[sig] = msg
  if key then byKey[key] = msg end
  local q = queues[prio]
  for _, packet in ipairs(packets) do
    q[#q + 1] = { packet = packet, channel = channel, target = target, msg = msg }
  end
  queued = queued + #packets
  if queued > Comm.stats.queuedMax then Comm.stats.queuedMax = queued end
  Comm:Pump()
  return true
end

-- Send a message. channel: "GUILD", "PARTY", "RAID", "WHISPER" (with target).
-- priority: "ALERT", "NORMAL" (default) or "BULK" (big syncs).
-- key (optional): at most one message with this key waits; a newer one replaces it.
function Comm:Send(msgType, data, channel, target, priority, key)
  if not self.enabled then return false, "messaging is off" end
  if self:Asleep(msgType) then return false, "feature is off" end
  if channel == "GUILD" and not IsInGuild() then return false, "not in a guild" end
  local packets, err = self:BuildPackets(msgType, data)
  if not packets then HSQ:Debug("send failed:", msgType, err); return false, err end
  local ok, why = enqueue(msgType, packets, channel, target, priority, key)
  if ok then Meter.Sent(msgType) end -- the one-minute readout (Core/Work.lua)
  return ok, why
end

-- Drop a waiting message by its key. True when it was still whole and is now
-- gone; false when it already left (or started to).
function Comm:Cancel(key)
  local msg = key and byKey[key]
  if not msg then return false end
  return dropMessage(msg)
end

-- Is a message with this key still waiting whole?
function Comm:Waiting(key)
  return key ~= nil and byKey[key] ~= nil
end

function Comm:QueueLength() return queued end

-- Battle.net friends: names we heard from over Battle.net -> their game account id.
Comm.bnIds = {}

function Comm:SendBN(msgType, data, gameAccountID, priority)
  if not self.enabled or not gameAccountID or self:Asleep(msgType) then return false end
  local packets = self:BuildPackets(msgType, data)
  if not packets then return false end
  local ok = enqueue(msgType, packets, "BN", gameAccountID, priority)
  if ok then Meter.Sent(msgType) end
  return ok
end

-- Answer someone on the channel they used (Battle.net friends get a Battle.net reply).
function Comm:Reply(msgType, data, sender, channel, priority)
  if channel == "BN" and self.bnIds[sender] then return self:SendBN(msgType, data, self.bnIds[sender], priority) end
  return self:Send(msgType, data, "WHISPER", sender, priority)
end

function Comm:OnBNAddonMessage(prefix, text, _, senderID)
  if prefix ~= HSQ.PREFIX or not self.enabled or type(senderID) ~= "number" then return end
  local name
  local B = C_BattleNet
  if B and B.GetGameAccountInfoByID then
    local ok, info = pcall(B.GetGameAccountInfoByID, senderID)
    if ok and type(info) == "table" then name = Util.FullName(info.characterName) end
  end
  if not name then return end
  self.bnIds[name] = senderID
  self:OnAddonMessage(prefix, text, "BN", name)
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
-- Handlers get (data, sender, channel, where). channel is how the message
-- came ("GUILD", "RAID", "PARTY", "WHISPER", "CHANNEL", "BN"...): the game says
-- so and a sender cannot fake it, so a handler can and should check it.
-- where = { id, name } of the chat channel for "CHANNEL" messages.
function Comm:OnAddonMessage(prefix, text, channel, sender, _, _, localID, channelName)
  if prefix ~= HSQ.PREFIX or not self.enabled then return end
  if Util.IsSecret(sender) or Util.IsSecret(text) or type(text) ~= "string" then return end
  if Util.IsSecret(channel) or type(channel) ~= "string" then return end
  local name = Util.FullName(sender) -- "Neo Andersons", in whichever form the game names the sender
  if not name or name == self.me then return end
  Comm.stats.received = Comm.stats.received + 1
  -- Every message passes here: its count and the time our side spent on it
  -- (reading the packets and its handler) go to the one-minute readout.
  local t0 = clock()
  local msgType, data = self:ReadPacket(name, text)
  if not msgType then
    Meter.Time("packets", clock() - t0)
    return
  end
  Comm.stats.messages = Comm.stats.messages + 1
  Meter.Received(msgType)
  local handler = handlers[msgType]
  -- a switched-off feature's message is counted (it did arrive) and dropped
  if not handler or self:Asleep(msgType) then Meter.Time(msgType, clock() - t0); return end
  local where
  if channel == "CHANNEL" then
    where = { id = (type(localID) == "number" and not Util.IsSecret(localID)) and localID or nil,
      name = (type(channelName) == "string" and not Util.IsSecret(channelName)) and channelName or nil }
  end
  HSQ.SafeCall(handler, data, name, channel, where)
  Meter.Time(msgType, clock() - t0)
end

---------------------------------------------------------------------------
-- Version hello: lets players know when a newer Hearthsquare exists.
---------------------------------------------------------------------------
local function versionNumber(v)
  local a, b, c = tostring(v or ""):match("^(%d+)%.(%d+)%.(%d+)")
  if not a then return 0 end
  return tonumber(a) * 1000000 + tonumber(b) * 1000 + tonumber(c)
end

-- The separate addon Hearthsquare Loot has version numbers of its own. They travel in
-- a field of their own (lv), so nobody ever takes one for the other: v is Hearthsquare's
-- version ("0.0.0" from a player who has only Hearthsquare Loot: HSQ.lootOnly).
function Comm.Hello()
  return { v = HSQ.lootOnly and "0.0.0" or HSQ.version, lv = HSQ.lootVersion }
end

Comm:Register("HI", function(data)
  if type(data) ~= "table" then return end
  if not HSQ.lootOnly and not Comm.toldNewer and versionNumber(data.v) > versionNumber(HSQ.version) then
    Comm.toldNewer = true
    HSQ:Fire("NEWER_VERSION_SEEN")
  end
  if HSQ.lootVersion and not Comm.toldNewerLoot and versionNumber(data.lv) > versionNumber(HSQ.lootVersion) then
    Comm.toldNewerLoot = true
    HSQ:Fire("NEWER_LOOT_SEEN")
  end
end)

HSQ:On("NEWER_VERSION_SEEN", function()
  if Comm.announcedNewer then return end
  Comm.announcedNewer = true
  HSQ:Print(L["A newer version of Hearthsquare is out. Update when you can."])
end)

function Comm:OnInitialize()
  self.me = Util.UnitName("player")
  lastRefill = GetTime()
  pcall(C_ChatInfo.RegisterAddonMessagePrefix, HSQ.PREFIX)
end

function Comm:OnEnable()
  HSQ:OnWoW("CHAT_MSG_ADDON", function(...) Comm:OnAddonMessage(...) end)
  HSQ:OnWoW("BN_CHAT_MSG_ADDON", function(...) Comm:OnBNAddonMessage(...) end)
  -- leaving an instance releases held guild messages
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", function() C_Timer.After(2, function() Comm:Pump() end) end)
  C_Timer.After(Util.Jitter(8, 20), function()
    Comm:Send("HI", Comm.Hello(), "GUILD", nil, "BULK")
  end)
end
