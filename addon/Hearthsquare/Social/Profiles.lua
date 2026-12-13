-- Profile sharing: everyone with Hearthsquare keeps a copy of their guildmates'
-- character sheets (gear, race, spec, professions) and social pages, so a page
-- opens even when its owner is offline.
--   * On login, and whenever your gear or page changes, your addon sends your
--     profile to the guild once (respecting your Privacy Ledger).
--   * Opening the page of someone who's offline, with no copy stored, asks the
--     guild: one guildmate who has a newer copy passes it on, for everyone.
-- Copies passed on by someone else are marked with who shared them; the owner's
-- own copy always wins.
local _, HSQ = ...
local Profiles = HSQ:NewModule("Profiles")
local Util = HSQ.Util

Profiles.MIN_GAP = 60          -- seconds between two of your own broadcasts
Profiles.ASK_GAP = 300         -- seconds before asking the guild again for the same person
Profiles.GUEST_GAP = 1800      -- guestbook notes and kudos reach the guild at most this often
Profiles.stats = { relayed = 0, quiet = 0, cancelled = 0 }

-- What you share: gear (if allowed), professions (if allowed) and your page (if allowed).
function Profiles:Mine()
  local Privacy, Pages, Gear = HSQ.Privacy, HSQ.Pages, HSQ.Gear
  local out = { t = Util.Now() }
  -- gear: my Privacy Ledger allows it and "Gear sharing" is switched on
  -- (this module belongs to another feature, so it has to ask for that itself)
  if Privacy:Allows("gear") and (not HSQ.Features or HSQ.Features:On("gear")) then out.gear = Gear:Shareable() end
  if Privacy:Allows("page") then
    out.page = Pages:Outgoing() -- (without its statistics part while my statistics are private)
    out.pt = Pages:MineTime()
  end
  return out
end

function Profiles:Broadcast()
  if not HSQ.DB:GuildKey() then return false end
  local data = self:Mine()
  if not data.gear and not data.page then return false end
  self.lastSent = GetTime()
  return HSQ.Comm:Send("PB", data, "GUILD", nil, "BULK")
end

-- Store a profile. via = who passed it on (nil when it came from the owner).
-- Returns true when anything new was stored.
function Profiles:Store(owner, d, via)
  if type(d) ~= "table" or type(owner) ~= "string" or owner == HSQ.Members.me then return false end
  local stored = false
  local gear = HSQ.Gear.Clean(d.gear)
  if gear then
    local old = HSQ.Gear:Get(owner)
    local now = Util.Now()
    local newer
    if via then
      -- a passed-on copy never replaces the owner's own or a newer one, and is
      -- never dated in the future (it would beat every later copy)
      newer = (gear.t or 0) <= now + HSQ.Pages.FUTURE_SLACK and (not old or (old.via ~= nil and (gear.t or 0) > (old.t or 0)))
    else
      if (gear.t or 0) > now then gear.t = now end -- the owner's clock runs ahead
      newer = not old or old.via ~= nil or (gear.t or 0) > (old.t or 0)
    end
    if newer then gear.via = via; HSQ.Gear:Store(owner, gear); stored = true end
  end
  if type(d.page) == "table" and HSQ.Settings:Get("downloadPages") then
    stored = HSQ.Pages:StoreShared(owner, d.page, tonumber(d.pt), via) or stored
  end
  return stored
end

-- Ask the guild for a copy of someone's profile (they're offline or unknown).
function Profiles:Ask(name)
  if not name or name == HSQ.Members.me or not HSQ.DB:GuildKey() then return false end
  self.asked = self.asked or {}
  if self.asked[name] and GetTime() - self.asked[name] < self.ASK_GAP then return false end
  self.asked[name] = GetTime()
  local gear = HSQ.Gear:Get(name)
  return HSQ.Comm:Send("PG", { n = name, gt = gear and gear.t, pt = HSQ.Pages:CachedTime(name) }, "GUILD", nil, "NORMAL")
end

-- What we can pass on for a name, newer than what the asker has (nil if nothing).
function Profiles:CopyFor(name, haveGearT, havePageT)
  if name == HSQ.Members.me then
    local mine = self:Mine()
    mine.n = name
    return mine
  end
  local out, any = { n = name }, false
  local gear = HSQ.Gear:Get(name)
  if gear and (gear.t or 0) > (tonumber(haveGearT) or 0) then
    local g = Util.DeepCopy(gear)
    g.via, g.got = nil, nil
    out.gear, any = g, true
  end
  local page, pt = HSQ.Pages:CachedCopy(name)
  if page and (pt or 0) > (tonumber(havePageT) or 0) then out.page, out.pt, any = page, pt, true end
  return any and out or nil
end

function Profiles:OnEnable()
  local Comm = HSQ.Comm
  local pendingReply = {}             -- [name] = true while I wait my turn to pass on a copy
  local heard, heardCount = {}, 0     -- [name] = when somebody said they are sending that copy
  local settling = {}                 -- [name] = my claim's number, until the copy goes into the queue
  local myClaim = {}                  -- [name] = { key, nonce }: my copy may still be waiting to leave
  local askLimit = Util.Limiter(60, 6) -- requests looked at, per asker per minute
  local SETTLE = 0.6                  -- seconds between my claim and the copy itself

  local function noteHeard(name)
    if not heard[name] then
      if heardCount > 500 then heard, heardCount = {}, 0 end
      heardCount = heardCount + 1
    end
    heard[name] = GetTime()
    pendingReply[name] = nil
  end

  -- Profiles travel on the guild channel between members (the game says which
  -- channel a message came on): a whisper carrying one is not from the guild.
  local function fromGuild(sender, channel)
    return channel == "GUILD" and HSQ.Members:Has(sender)
  end
  -- A copy may be kept for guildmates, and for people on my own friends lists.
  local function keepable(name)
    return HSQ.Members:Get(name) ~= nil or (HSQ.Friends ~= nil and HSQ.Friends:IsFriend(name))
  end

  Comm:Register("PB", function(d, sender, channel)
    if not fromGuild(sender, channel) then return end
    if Profiles:Store(sender, d, nil) then HSQ:Fire("PROFILE_SHARED", sender) end
  end)

  local function sendCopy(name, d, r)
    local copy = Profiles:CopyFor(name, d.gt, d.pt)
    if not copy or not (copy.gear or copy.page) then return end
    local key = "PR:" .. name
    if Comm:Send("PR", copy, "GUILD", nil, "BULK", key) then
      myClaim[name] = { key = key, nonce = r }
      Profiles.stats.relayed = Profiles.stats.relayed + 1
    end
    if name == HSQ.Members.me then Profiles.lastSent = GetTime() end
  end

  -- Someone asks for a copy. The owner answers at once; everyone else who
  -- holds one waits a random moment. Whoever goes first says so in ONE packet
  -- ("PC"), and sends the copy itself (twenty packets or more) a moment later;
  -- the rest stay quiet. (Before, all of them had started sending by the time
  -- the first whole copy arrived.)
  Comm:Register("PG", function(d, sender, channel)
    if type(d) ~= "table" or type(d.n) ~= "string" or d.n == sender then return end
    if not fromGuild(sender, channel) or not askLimit(sender) then return end
    local name, now = d.n, GetTime()
    local mine = name == HSQ.Members.me
    -- my own profile went to the whole guild less than a minute ago: that was the answer
    if mine and Profiles.lastSent and now - Profiles.lastSent < Profiles.MIN_GAP then return end
    if pendingReply[name] or settling[name] or (heard[name] and now - heard[name] < 30) then return end
    if not mine and not Profiles:CopyFor(name, d.gt, d.pt) then return end
    pendingReply[name] = true
    local wait = mine and 0.2 or Util.ReplyWait(0.3, HSQ.Members.online)
    C_Timer.After(wait, function()
      if not pendingReply[name] then return end -- someone else is sending it
      pendingReply[name] = nil
      local r = math.random(1, 1073741824)
      Comm:Send("PC", { n = name, r = r }, "GUILD", nil, "NORMAL")
      if mine then sendCopy(name, d, r); return end -- nobody goes ahead of the owner
      settling[name] = r
      C_Timer.After(SETTLE, function()
        if settling[name] ~= r then return end -- lost to a claim made at the same moment
        settling[name] = nil
        sendCopy(name, d, r)
      end)
    end)
  end)

  Comm:Register("PC", function(d, sender, channel)
    if type(d) ~= "table" or type(d.n) ~= "string" or not fromGuild(sender, channel) then return end
    local name = d.n
    local me = HSQ.Members.me
    if pendingReply[name] then Profiles.stats.quiet = Profiles.stats.quiet + 1 end
    -- Two of us said so at the same moment: the owner goes ahead, else the
    -- lower number (then the lower name). The other drops the copy, also when
    -- it already waits in the queue but has not started to leave.
    local r = tonumber(d.r) or 0
    local function theyWin(mine)
      return sender == name or (me ~= name and (r < mine or (r == mine and sender < me)))
    end
    if settling[name] and theyWin(settling[name]) then
      settling[name] = nil
      Profiles.stats.cancelled = Profiles.stats.cancelled + 1
    end
    local c = myClaim[name]
    if c and Comm:Waiting(c.key) and theyWin(c.nonce) and Comm:Cancel(c.key) then
      myClaim[name] = nil
      Profiles.stats.cancelled = Profiles.stats.cancelled + 1
    end
    noteHeard(name)
  end)

  Comm:Register("PR", function(d, sender, channel)
    if type(d) ~= "table" or type(d.n) ~= "string" or #d.n > Util.NAME_MAX or not fromGuild(sender, channel) then return end
    noteHeard(d.n) -- answered: no need for another copy
    local via = d.n ~= sender and sender or nil
    -- a passed-on copy must be about a guildmate or a friend of mine: not any name at all
    if via and not keepable(d.n) then return end
    if Profiles:Store(d.n, d, via) then HSQ:Fire("PROFILE_SHARED", d.n) end
  end)

  -- send yours: soon after login, and when your gear or page changes
  local send = Util.Throttle(function() Profiles:Broadcast() end, Profiles.MIN_GAP)
  C_Timer.After(Util.Jitter(25, 45), send)
  HSQ:On("GEAR_UPDATED", function(name) if name == HSQ.Members.me then send() end end)
  local guestTimer = false
  HSQ:On("PAGE_UPDATED", function(name, why)
    if name ~= HSQ.Members.me then return end
    -- (the road's numbers of the Statistics tab, brought up to date: they go out with the next profile)
    if why == "quiet" then return end
    if why ~= "guest" then send(); return end
    -- A guestbook note or kudos makes the page newer, but that is no reason to
    -- send the whole profile to the guild each time somebody leaves one.
    -- Anyone who opens the page still gets the latest straight from me.
    if guestTimer then return end
    guestTimer = true
    local noted = GetTime()
    C_Timer.After(Profiles.GUEST_GAP, function()
      guestTimer = false
      if (Profiles.lastSent or -math.huge) < noted then send() end
    end)
  end)
  -- the player just confirmed what they share: send it now
  HSQ:On("PRIVACY_CONFIRMED", function() send() end)
end
