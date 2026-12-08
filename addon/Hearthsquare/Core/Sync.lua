-- Keeps everyone's ledger copies in step, using as few messages as possible.
--
-- A guild with a thousand members has well over a thousand record chains, far
-- too many to list in one message. So nobody lists them any more:
--
--   YS  summary  one or two packets: a short check value for each of up to 64
--                "buckets" of chains. Equal summaries mean equal ledgers.
--   YB  detail   the chains of the buckets that differ, each with how many
--                entries the sender holds.
--   YR  request  "send me these chains from entry N" / "confirm these chains".
--   YC  claim    one packet: "I am about to send this". Everyone else who
--                could have sent it stays quiet.
--   LE  entries  a batch of entries (plus, from a chain's author or an
--                officer, the confirmation of that chain).
--
-- Who sends what:
--   * A summary goes out at login, after an instance, and every 15 minutes
--     unless someone with the very same ledger already announced it.
--   * Whoever hears a summary that differs from their own publishes their
--     detail for the differing buckets: after a random wait and a claim, so
--     one client does it and not three hundred.
--   * Whoever hears a detail asks for what they lack (a few chains at a time,
--     at their own pace), and sends what the other lacks when that is little.
--
-- Older versions sent the whole list ("LD") and asked chain by chain ("LQ").
-- Both are still understood, so old and new clients can share a guild; the
-- whole list is never sent any more (it stopped fitting at about 130 chains).
local _, HSQ = ...
local Sync = HSQ:NewModule("Sync")
local Util = HSQ.Util
local floor = math.floor

local DIGEST_INTERVAL = 15 * 60
local BATCH = 25             -- entries per LE message
local MAX_BATCHES = 8        -- LE messages per answer; the rest follows on the next request
local SEEN_WINDOW = 30       -- seconds an observed answer or claim suppresses ours
local DETAIL_WINDOW = 60     -- seconds a published detail is not published again
local CLAIM_SETTLE = 1.0     -- seconds between a claim and what it announces (claims made at the same moment sort themselves out)
local INLINE_MAX = 8         -- up to this many chains, the summary simply lists them
local FINE = 64              -- buckets (by a check value of the chain's name)
local PUSH_MAX = 30          -- entries sent unasked to someone who is a little behind
local DETAIL_CHAINS = 60     -- chains per YB message
local MAX_LIST = 400         -- chains read from one detail
local CLAIM_BUCKETS = 8      -- buckets one client details per claim
local CLAIM_CHAINS = 4       -- chains one client answers per claim (keeps the claim one packet)
local REQUEST_CHAINS = 12    -- chains per YR
local MAX_INFLIGHT = 24      -- chains asked for and not answered yet
local ASK_TIMEOUT = 20       -- seconds before asking again when nobody claimed the answer
local PATIENCE = 120         -- seconds to wait for someone who did (their queue may be long)
local WANT_TTL = 600         -- seconds a wanted chain is remembered without news of it
local MAX_TRIES = 6          -- unanswered requests before giving up until the next summary
local REPEAT_GAP = 120       -- seconds before the same entries go to the same asker again
local TRUST_GAP = 600        -- seconds before asking again for a chain's confirmation (doubles each time)
local MAX_WANTS = 4000       -- chains remembered as wanted (what others say they hold is only a claim)
local MAX_ENTRIES = 60       -- entries read from one LE message (an honest one carries BATCH)
local VOUCH_RIGHT = "officer.view"
local SLOW_ANSWER = 5        -- seconds added before an answer turn on Light or Manual (well under ASK_TIMEOUT, so askers wait for it)
-- (Core/Work.lua loads first in the game; a reduced load without it measures nothing)
local NO_METER = { Received = function() end, Sent = function() end, Time = function() end,
  Timed = function(_, fn, ...) return fn(...) end }
local Meter = HSQ.Work and HSQ.Work.Meter or NO_METER

-- Guild data on Light or Manual (Core/DataFlow.lua): this client's own asking
-- waits while heavy work is not allowed; it still answers others, more slowly.
local function heavyOK()
  local DF = HSQ.DataFlow
  return not DF or DF:Allowed("heavy")
end

local function later(key, fn)
  local DF = HSQ.DataFlow
  if DF then DF:Defer(key, fn) end
end

local function slowWait()
  local DF = HSQ.DataFlow
  return (DF and DF:Slow()) and SLOW_ANSWER or 0
end
Sync.SLOW_ANSWER = SLOW_ANSWER

Sync.enabled = true
Sync.FINE, Sync.INLINE_MAX = FINE, INLINE_MAX
-- quiet: answers not sent because someone else claimed them; cancelled: dropped after my own claim lost a tie
Sync.stats = { summaries = 0, details = 0, requests = 0, claims = 0, answers = 0, cancelled = 0, quiet = 0 }

---------------------------------------------------------------------------
-- Check values. Plain arithmetic, so every client gets the same numbers.
---------------------------------------------------------------------------
local PRIME, M24 = 16777213, 16777216
local function hash24(s)
  local h = 7
  for i = 1, #s do h = (h * 31 + s:byte(i) * 131) % PRIME end
  return h
end

local nameBucket, nameCount = {}, 0
local function bucketOf(c)
  local b = nameBucket[c]
  if not b then
    if nameCount > 20000 then nameBucket, nameCount = {}, 0 end
    b = hash24(c) % FINE
    nameBucket[c] = b
    nameCount = nameCount + 1
  end
  return b
end

-- My holdings sorted into buckets: { hold = { [chain] = n }, sums = { [bucket] = check value },
-- lists = { [bucket] = { chains } }, count }. Rebuilt only when the ledger or the roster changed.
local state
local function myState(fresh)
  local hold = HSQ.Ledger:Holdings(fresh)
  if state and state.hold == hold then return state end
  local sums, lists, count = {}, {}, 0
  for j = 0, FINE - 1 do sums[j], lists[j] = 0, {} end
  for c, n in pairs(hold) do
    local j = bucketOf(c)
    sums[j] = (sums[j] + hash24(c .. ":" .. n)) % M24
    local list = lists[j]
    list[#list + 1] = c
    count = count + 1
  end
  state = { hold = hold, sums = sums, lists = lists, count = count }
  return state
end

-- Fewer, bigger buckets for small ledgers (so the summary stays one packet).
local function bucketsFor(count)
  if count <= 128 then return 8 elseif count <= 256 then return 16 elseif count <= 512 then return 32 end
  return FINE
end

-- The check values of `B` buckets as text, three bytes each.
local function vector(st, B)
  local out = {}
  for i = 0, B - 1 do
    local sum = 0
    for j = i, FINE - 1, B do sum = sum + st.sums[j] end
    sum = sum % M24
    out[i + 1] = string.char(floor(sum / 65536), floor(sum / 256) % 256, sum % 256)
  end
  return table.concat(out)
end

local function me() return HSQ.Members.me end

-- Sync messages are only taken from guild members, and only once we know the roster.
local function usable(sender)
  local M = HSQ.Members
  return M.loaded and sender ~= nil and M.byName[sender] ~= nil -- the exact name: never a guess by first name
end

local function validChain(c)
  return type(c) == "string" and #c <= HSQ.Ledger.CHAIN_MAX and HSQ.Ledger.Author(c) ~= nil
end

local function validSeq(n)
  return type(n) == "number" and n >= 1 and n <= 1e7 and n == floor(n)
end

---------------------------------------------------------------------------
-- What has been seen on the air lately
---------------------------------------------------------------------------
local recentlyCovered = {}   -- [chain] = { upto = seq, at = time } seen in LE traffic
local claims = {}            -- [chain] = { upto = seq, at = time } somebody said they are sending it
local trustClaims = {}       -- [chain] = time somebody said they are confirming it
local plans = {}             -- my own claims, waiting out CLAIM_SETTLE before I send what they announce
local myClaims = {}          -- messages of mine that a later claim may still stop: { key, nonce, at, b / c / t }
local sentTo = {}            -- [asker .. "\1" .. chain] = { upto = seq, at = time } what I sent to whom
local sentCount = 0

local function covered(c, upto)
  local r = recentlyCovered[c]
  return r and GetTime() - r.at < SEEN_WINDOW and r.upto >= upto
end

local function noteCovered(entries)
  local now = GetTime()
  for _, e in ipairs(entries) do
    if type(e) == "table" and type(e.c) == "string" and type(e.s) == "number" then
      local r = recentlyCovered[e.c]
      if not r or now - r.at >= SEEN_WINDOW or e.s > r.upto then
        recentlyCovered[e.c] = { upto = e.s, at = now }
      end
      -- whoever claimed this chain is still delivering: their claim stays alive
      local cl = claims[e.c]
      if cl and cl.upto > e.s then cl.at = now end
    end
  end
end

local function claimed(c, from, window)
  local cl = claims[c]
  return cl ~= nil and GetTime() - cl.at < (window or SEEN_WINDOW) and cl.upto >= from
end

local function noteSent(key)
  if not sentTo[key] then
    if sentCount > 4000 then sentTo, sentCount = {}, 0 end
    sentCount = sentCount + 1
  end
end

-- Does a claim with number `r` from `sender` go ahead of mine with `mine`?
-- The lower number wins, then the lower name: both sides reach the same verdict.
local function beats(r, sender, mine)
  return r ~= nil and (r < mine or (r == mine and sender < me()))
end

---------------------------------------------------------------------------
-- Summary
---------------------------------------------------------------------------
function Sync:Summary()
  local Ledger = HSQ.Ledger
  local st = myState(true) -- counted afresh: what goes out must be exact
  local out = { n = st.count }
  if st.count <= INLINE_MAX then
    local l = {}
    for c, n in pairs(st.hold) do l[c] = n end
    out.l = l
  else
    out.b = vector(st, bucketsFor(st.count))
  end
  -- My own chain's head. The author's word is what lets others trust copies
  -- of a chain that reached them through somebody else.
  local c = Ledger:MyChain()
  local d = c and Ledger:DigestOf(c)
  if d and d.v > 0 then out.m = { c = c, v = d.v, h = d.h } end
  return out
end

-- Announce what I hold. (The name is from when this was the whole list.)
-- Inside an instance the guild cannot hear us: nothing is queued, only the
-- fact that one summary is due, and it goes out once on the way out.
function Sync:SendDigest()
  if not self.enabled or not HSQ.DB:Guild() then return false end
  if IsInInstance() then
    self.held = true
    return false
  end
  self.held = nil
  if not heavyOK() then
    -- my summary makes the guild send me what I lack: that waits until data may come
    later("summary", function() Sync:SendDigest() end)
    return false
  end
  self.lastSent = GetTime()
  self.stats.summaries = self.stats.summaries + 1
  -- keyed: a newer summary replaces one that has not left yet
  return HSQ.Comm:Send("YS", self:Summary(), "GUILD", nil, "BULK", "YS")
end

---------------------------------------------------------------------------
-- Publishing my detail for some buckets
---------------------------------------------------------------------------
local detailPending = {}   -- [bucket] = true: my list for it should be published
local detailSeen = {}      -- [bucket] = { [check value] = time a list with it was published }
local detailTimer = false

local function detailCovered(j, st)
  local seen = detailSeen[j]
  local at = seen and seen[st.sums[j]]
  return at ~= nil and GetTime() - at < DETAIL_WINDOW
end

local function noteDetail(j, sum)
  local now = GetTime()
  local seen = detailSeen[j]
  if not seen then seen = {}; detailSeen[j] = seen end
  for s, at in pairs(seen) do if now - at >= DETAIL_WINDOW then seen[s] = nil end end
  seen[sum] = now
end

function Sync:ArmDetail()
  if detailTimer or next(detailPending) == nil then return end
  detailTimer = true
  C_Timer.After(Util.ReplyWait(1, HSQ.Members.online) + slowWait(), function()
    detailTimer = false
    Meter.Timed("sync", Sync.PublishDetail, Sync)
  end)
end

local function removePlan(plan)
  for i = #plans, 1, -1 do if plans[i] == plan then table.remove(plans, i) end end
end

-- My turn: claim some buckets, and a moment later send my lists for them.
function Sync:PublishDetail()
  if not self.enabled or IsInInstance() or not HSQ.DB:Guild() then
    detailPending = {}
    return
  end
  local st = myState()
  local ids, set = {}, {}
  for j = 0, FINE - 1 do
    if detailPending[j] then
      if detailCovered(j, st) then
        detailPending[j] = nil
      elseif #ids < CLAIM_BUCKETS then
        ids[#ids + 1] = j
        set[j] = st.sums[j]
        detailPending[j] = nil
        noteDetail(j, st.sums[j]) -- as good as published: no second claim for it meanwhile
      end
    end
  end
  if #ids > 0 then
    local plan = { nonce = math.random(1, 1073741824), b = set }
    plans[#plans + 1] = plan
    self.stats.claims = self.stats.claims + 1
    HSQ.Comm:Send("YC", { b = ids, r = plan.nonce }, "GUILD", nil, "NORMAL")
    C_Timer.After(CLAIM_SETTLE, function() Sync:DeliverDetail(plan) end)
  end
  self:ArmDetail() -- more buckets wait: somebody else may take them first
end

function Sync:DeliverDetail(plan)
  removePlan(plan)
  if not self.enabled or IsInInstance() or not HSQ.DB:Guild() then return end
  local Comm, st, now = HSQ.Comm, myState(), GetTime()
  local group, list, size = {}, {}, 0
  local function flush()
    if #group == 0 then return end
    local key = "YB" .. plan.nonce .. ":" .. group[1]
    local set = {}
    for _, j in ipairs(group) do set[j] = true end
    self.stats.details = self.stats.details + 1
    if Comm:Send("YB", { i = group, l = list }, "GUILD", nil, "BULK", key) then
      myClaims[#myClaims + 1] = { key = key, nonce = plan.nonce, at = now, b = set }
    end
    group, list, size = {}, {}, 0
  end
  for j = 0, FINE - 1 do
    if plan.b[j] then
      local names = st.lists[j]
      if size > 0 and size + #names > DETAIL_CHAINS then flush() end
      group[#group + 1] = j
      for _, c in ipairs(names) do list[c] = st.hold[c] end
      size = size + #names
      noteDetail(j, st.sums[j])
    end
  end
  flush()
end

---------------------------------------------------------------------------
-- Asking for what I lack
---------------------------------------------------------------------------
local wants = {}           -- [chain] = { upto, at, asked, tries, have, legacy, busy }
local wantCount = 0
local trustAsked = {}      -- [chain] = { at = time, gap = seconds }
local trustCount = 0
local trustDirty, trustCheckAt = false, 0
local pumpTimer = false

function Sync:ArmPump(delay)
  if pumpTimer then return end
  pumpTimer = true
  C_Timer.After(delay, function()
    pumpTimer = false
    Meter.Timed("sync", Sync.RequestPump, Sync)
  end)
end

-- Somebody holds chain c up to entry `upto` and I hold less.
function Sync:Want(c, upto, legacy)
  local w = wants[c]
  if not w then
    if wantCount >= MAX_WANTS then return end
    wantCount = wantCount + 1
    w = { tries = 0 }
    wants[c] = w
  end
  if not w.upto or upto > w.upto then w.upto = upto end
  w.at = GetTime()
  if legacy then w.legacy = true end
  -- a random moment first: when many lack the same thing, one asks and the rest hear it
  self:ArmPump(Util.Jitter(0.5, 0.5 + Util.Clamp((HSQ.Members.online or 0) / 30, 2, 10)))
end

-- How many chains I am still waiting for (for tests and "/hsq perf").
function Sync:Wanted()
  return wantCount
end

-- Chains waiting for the author's or an officer's word, not asked about lately.
local function trustNeeds(now, max)
  if not trustDirty or now < trustCheckAt then return nil end
  trustDirty, trustCheckAt = false, now + 30
  local t, n = nil, 0
  for c, held in pairs((HSQ.Ledger:Unconfirmed(200))) do
    local a = trustAsked[c]
    if not a or now - a.at >= a.gap then
      if n >= max then trustDirty = true; break end
      t = t or {}
      t[c] = held
      n = n + 1
      if not a then
        if trustCount > 5000 then trustAsked, trustCount = {}, 0 end
        trustCount = trustCount + 1
      end
      trustAsked[c] = { at = now, gap = a and math.min(a.gap * 2, 4 * 3600) or TRUST_GAP }
    end
  end
  return t
end

function Sync:RequestPump()
  if not self.enabled or not HSQ.DB:Guild() then return end
  if IsInInstance() then
    wants, wantCount = {}, 0 -- nothing reaches the guild from in here; the summary on the way out starts over
    return
  end
  if not heavyOK() then
    -- what I lack is remembered; asking for it waits (Guild data: Light or Manual)
    later("requests", function() Sync:ArmPump(0.5) end)
    return
  end
  local Ledger, Comm, now = HSQ.Ledger, HSQ.Comm, GetTime()
  local inflight, left = 0, 0
  for c, w in pairs(wants) do
    local have = Ledger:Held(c)
    if w.have and have > w.have then w.tries = 0 end
    w.have = have
    if Ledger:Known(c) >= w.upto or now - w.at > WANT_TTL or w.tries >= MAX_TRIES then
      wants[c] = nil
      wantCount = wantCount - 1
    else
      left = left + 1
      w.busy = (w.asked ~= nil and now - w.asked < ASK_TIMEOUT) or claimed(c, have + 1, PATIENCE)
      if w.busy then inflight = inflight + 1 end
    end
  end
  local q, n, old = nil, 0, 0
  for c, w in pairs(wants) do
    if inflight + n + old >= MAX_INFLIGHT then break end
    if not w.busy then
      if w.legacy and old < 4 then
        -- heard of it from an old version: ask the old way, which everyone understands
        old = old + 1
        w.asked, w.tries = now, w.tries + 1
        Comm:Send("LQ", { c = c, f = w.have + 1 }, "GUILD", nil, "NORMAL")
      elseif not w.legacy and n < REQUEST_CHAINS then
        q = q or {}
        q[c] = w.have + 1
        n = n + 1
        w.asked, w.tries = now, w.tries + 1
      end
    end
  end
  local t = trustNeeds(now, REQUEST_CHAINS)
  if q or t then
    self.stats.requests = self.stats.requests + 1
    Comm:Send("YR", { q = q, t = t }, "GUILD", nil, "NORMAL")
  end
  if left > 0 then
    self:ArmPump(3)
  elseif trustDirty then
    self:ArmPump(math.max(3, trustCheckAt - now))
  end
end

---------------------------------------------------------------------------
-- Answering: entries somebody lacks, and confirmations
---------------------------------------------------------------------------
local answerPending = {}   -- [chain] = { from = seq, at = time, who = asker }
local trustPending = {}    -- [chain] = true: I could confirm it (author or officer)
local answerTimer = false

function Sync:ArmAnswer(mineOnly)
  if answerTimer then return end
  answerTimer = true
  -- a chain's author answers at once; everyone else waits a random moment
  -- (on Light or Manual, answers for other people's chains come more slowly)
  local wait = mineOnly and 0.2 or (Util.ReplyWait(1, HSQ.Members.online) + slowWait())
  C_Timer.After(wait, function()
    answerTimer = false
    Meter.Timed("sync", Sync.Answer, Sync)
  end)
end

-- Entries of chain c from `from` on are wanted by `who`.
function Sync:ScheduleAnswer(c, from, who)
  local p = answerPending[c]
  if not p then
    answerPending[c] = { from = from, at = GetTime(), who = who }
  elseif from < p.from then
    p.from, p.who = from, who
  end
  self:ArmAnswer(HSQ.Ledger.Author(c) == me())
end

local function canVouch(c)
  return HSQ.Ledger.Author(c) == me() or HSQ.Permissions:Can(VOUCH_RIGHT)
end

-- Send one batch; a batch too big for one message is split.
local function sendEntries(batch, digest, key, nonce, firstSeq, trustList)
  local ok, err = HSQ.Comm:Send("LE", { e = batch, d = digest }, "GUILD", nil, "BULK", key)
  if ok then
    myClaims[#myClaims + 1] = { key = key, nonce = nonce, at = GetTime(), c = firstSeq, t = trustList }
    return true
  end
  if err == "message too large" and #batch > 1 then
    local half = floor(#batch / 2)
    local a, b = {}, {}
    for i, e in ipairs(batch) do if i <= half then a[#a + 1] = e else b[#b + 1] = e end end
    local okA = sendEntries(a, digest, key .. "a", nonce, firstSeq, trustList)
    local okB = sendEntries(b, nil, key .. "b", nonce, firstSeq, nil)
    return okA and okB
  end
  return false
end

-- My turn: claim a few chains (one packet), and a moment later send them.
function Sync:Answer()
  if not self.enabled or IsInInstance() or not HSQ.DB:Guild() then
    answerPending, trustPending = {}, {}
    return
  end
  local Ledger, now = HSQ.Ledger, GetTime()
  local budget = MAX_BATCHES * BATCH
  local chosen, n, claim, mineOnly = {}, 0, nil, true
  for c, p in pairs(answerPending) do
    local held = Ledger:Sendable(c)
    if held < p.from or now - p.at > 60 or claimed(c, p.from) or covered(c, held) then
      answerPending[c] = nil
      self.stats.quiet = self.stats.quiet + 1
    elseif n < CLAIM_CHAINS and budget > 0 then
      local upto = math.min(held, p.from + budget - 1)
      budget = budget - (upto - p.from + 1)
      n = n + 1
      chosen[c] = { from = p.from, upto = upto, who = p.who }
      claim = claim or {}
      claim[c] = upto
      claims[c] = { upto = upto, at = now }
      answerPending[c] = nil
      if Ledger.Author(c) ~= me() then mineOnly = false end
    end
  end
  local trust, tn = nil, 0
  for c in pairs(trustPending) do
    local at = trustClaims[c]
    if at and now - at < SEEN_WINDOW then
      trustPending[c] = nil
    elseif n + tn < CLAIM_CHAINS then
      trustPending[c] = nil
      trust = trust or {}
      trust[#trust + 1] = c
      trustClaims[c] = now
      tn = tn + 1
      if Ledger.Author(c) ~= me() then mineOnly = false end
    end
  end
  if claim or trust then
    -- a chain's author always goes first (number 0)
    local plan = { nonce = mineOnly and 0 or math.random(1, 1073741824), e = chosen, t = trust }
    plans[#plans + 1] = plan
    self.stats.claims = self.stats.claims + 1
    HSQ.Comm:Send("YC", { e = claim, t = trust, r = plan.nonce }, "GUILD", nil, "NORMAL")
    C_Timer.After(CLAIM_SETTLE, function() Sync:Deliver(plan) end)
  end
  if next(answerPending) ~= nil or next(trustPending) ~= nil then self:ArmAnswer(false) end
end

-- The claim has been out for a moment and (what is left of it) is mine to send.
function Sync:Deliver(plan)
  removePlan(plan)
  if not self.enabled or IsInInstance() or not HSQ.DB:Guild() then return end
  local Ledger, now = HSQ.Ledger, GetTime()
  local digest
  local function vouch(c)
    if digest and digest[c] then return end
    local d = Ledger:DigestOf(c)
    if d and d.v > 0 then
      digest = digest or {}
      digest[c] = d
    end
  end
  local trust
  for _, c in ipairs(plan.t or {}) do
    if canVouch(c) then
      vouch(c)
      trust = trust or {}
      trust[#trust + 1] = c
    end
  end
  -- pack the entries into messages of BATCH
  local batches, firsts, batch, first = {}, {}, {}, {}
  for c, p in pairs(plan.e or {}) do
    local s = p.from
    while s <= p.upto do
      local part = Ledger:EntriesFrom(c, s, math.min(BATCH - #batch, p.upto - s + 1))
      if #part == 0 then break end
      first[c] = first[c] or s
      for _, e in ipairs(part) do batch[#batch + 1] = e end
      s = s + #part
      if #batch >= BATCH then
        batches[#batches + 1], firsts[#firsts + 1] = batch, first
        batch, first = {}, {}
      end
    end
    if s > p.from then
      claims[c] = { upto = s - 1, at = now }
      if p.who then
        local key = p.who .. "\1" .. c
        noteSent(key)
        sentTo[key] = { upto = s - 1, at = now }
      end
      -- my word on the chain rides along when it counts (author or officer)
      if canVouch(c) then vouch(c) end
    end
  end
  if #batch > 0 then batches[#batches + 1], firsts[#firsts + 1] = batch, first end
  if #batches == 0 then
    if digest then sendEntries({}, digest, "LE" .. plan.nonce .. ":0", plan.nonce, {}, trust) end
    return
  end
  for i, b in ipairs(batches) do
    self.stats.answers = self.stats.answers + 1
    sendEntries(b, i == 1 and digest or nil, "LE" .. plan.nonce .. ":" .. i, plan.nonce, firsts[i], i == 1 and trust or nil)
    noteCovered(b)
  end
end

-- Somebody announced what they are about to send.
function Sync:OnClaim(data, sender)
  if type(data) ~= "table" or not usable(sender) then return end
  local now = GetTime()
  local r = tonumber(data.r)
  local buckets
  if type(data.b) == "table" then
    buckets = {}
    for i, j in ipairs(data.b) do
      if i > FINE then break end
      if type(j) == "number" then
        buckets[j] = true
        detailPending[j] = nil
      end
    end
  end
  local entries
  if type(data.e) == "table" then
    entries = {}
    local count = 0
    for c, upto in pairs(data.e) do
      count = count + 1
      if count > 16 then break end
      if validChain(c) and validSeq(upto) then
        entries[c] = upto
        local cl = claims[c]
        if not cl or now - cl.at >= SEEN_WINDOW or upto >= cl.upto then claims[c] = { upto = upto, at = now } end
        local p = answerPending[c]
        if p and upto >= p.from then
          answerPending[c] = nil
          self.stats.quiet = self.stats.quiet + 1
        end
      end
    end
  end
  local trust
  if type(data.t) == "table" then
    trust = {}
    for i, c in ipairs(data.t) do
      if i > 16 then break end
      if type(c) == "string" then
        trust[c] = true
        trustClaims[c] = now
        trustPending[c] = nil
      end
    end
  end
  -- Two of us claimed the same thing at the same moment: one goes ahead, the
  -- other drops it. First what I have claimed but not sent yet...
  for _, plan in ipairs(plans) do
    if beats(r, sender, plan.nonce) then
      for j, sum in pairs(plan.b or {}) do
        if buckets and buckets[j] then
          plan.b[j] = nil
          local seen = detailSeen[j]
          if seen then seen[sum] = nil end -- not published by me after all
          self.stats.cancelled = self.stats.cancelled + 1
        end
      end
      for c, p in pairs(plan.e or {}) do
        if entries and entries[c] and entries[c] >= p.from then
          plan.e[c] = nil
          self.stats.cancelled = self.stats.cancelled + 1
        end
      end
      if plan.t and trust then
        for i = #plan.t, 1, -1 do
          if trust[plan.t[i]] then table.remove(plan.t, i) end
        end
      end
    end
  end
  -- ... then what is already in the send queue but has not started to leave.
  for i = #myClaims, 1, -1 do
    local mc = myClaims[i]
    if now - mc.at > 2 * SEEN_WINDOW or not HSQ.Comm:Waiting(mc.key) then
      table.remove(myClaims, i)
    elseif beats(r, sender, mc.nonce) then
      local beaten = true
      if mc.b then
        for j in pairs(mc.b) do if not (buckets and buckets[j]) then beaten = false end end
      else
        for c, first in pairs(mc.c or {}) do
          if not (entries and entries[c] and entries[c] >= first) then beaten = false end
        end
        for _, c in ipairs(mc.t or {}) do
          if not (trust and trust[c]) then beaten = false end
        end
      end
      if beaten and HSQ.Comm:Cancel(mc.key) then
        self.stats.cancelled = self.stats.cancelled + 1
        table.remove(myClaims, i)
      end
    end
  end
end

---------------------------------------------------------------------------
-- Hearing what others hold
---------------------------------------------------------------------------
-- A list { [chain] = entries held } from `sender` for the buckets in `set`
-- (nil = their whole ledger).
function Sync:OnDetail(l, sender, set, max)
  local Ledger = HSQ.Ledger
  local st = myState()
  -- 1. what they hold and I lack: ask for it
  local theirSums, count = {}, 0
  for c, n in pairs(l) do
    count = count + 1
    if count > (max or MAX_LIST) then break end
    if validChain(c) and validSeq(n) then
      local j = bucketOf(c)
      if not set or set[j] then
        theirSums[j] = ((theirSums[j] or 0) + hash24(c .. ":" .. n)) % M24
        if n > Ledger:Known(c) then self:Want(c, n) end
      end
    end
  end
  -- 2. what I hold and they lack
  local lack, total, any = {}, 0, false
  for j = 0, FINE - 1 do
    if not set or set[j] then
      if set then
        detailPending[j] = nil
        noteDetail(j, theirSums[j] or 0)
      end
      for _, c in ipairs(st.lists[j]) do
        local mine, theirs = st.hold[c], l[c]
        if not validSeq(theirs) then theirs = 0 end
        if mine > theirs then
          lack[c] = theirs + 1
          total = total + (mine - theirs)
          any = true
        end
      end
    end
  end
  if not any then return end
  if total <= PUSH_MAX then
    -- a little: just send it (after a wait and a claim, like any answer)
    for c, from in pairs(lack) do self:ScheduleAnswer(c, from, sender) end
  else
    -- a lot: say what I hold, and let them fetch it at their own pace
    for c in pairs(lack) do
      local j = bucketOf(c)
      if not detailCovered(j, st) then detailPending[j] = true end
    end
    self:ArmDetail()
  end
end

local summaryLimit = Util.Limiter(300, 2) -- differing summaries acted on, per sender
function Sync:OnSummary(data, sender)
  if type(data) ~= "table" or not usable(sender) then return end
  local m = data.m
  if type(m) == "table" and type(m.c) == "string" and type(m.v) == "number" and type(m.h) == "string" then
    -- the same check as for a whole digest: it only counts from the chain's author or an officer
    HSQ.Ledger:AcceptDigest({ [m.c] = { n = m.v, v = m.v, h = m.h } }, sender)
    trustDirty = true
  end
  if type(data.l) == "table" then
    if summaryLimit(sender) then self:OnDetail(data.l, sender, nil, 2 * INLINE_MAX) end
    return
  end
  local b = data.b
  if type(b) ~= "string" then return end
  local B = #b / 3
  if B ~= 8 and B ~= 16 and B ~= 32 and B ~= FINE then return end
  local st = myState()
  local mine = vector(st, B)
  if mine == b then
    self.heardSame = GetTime() -- my ledger was just announced by someone else
    return
  end
  if not summaryLimit(sender) then return end
  for i = 0, B - 1 do
    if mine:sub(i * 3 + 1, i * 3 + 3) ~= b:sub(i * 3 + 1, i * 3 + 3) then
      for j = i, FINE - 1, B do
        if not detailCovered(j, st) then detailPending[j] = true end
      end
    end
  end
  self:ArmDetail()
end

local detailLimit = Util.Limiter(60, 40) -- details read per sender per minute
function Sync:OnBuckets(data, sender)
  if type(data) ~= "table" or type(data.i) ~= "table" or type(data.l) ~= "table" or not usable(sender) then return end
  if not detailLimit(sender) then return end
  local set, any = {}, false
  for i, j in ipairs(data.i) do
    if i > FINE then break end
    if type(j) == "number" and j >= 0 and j < FINE and j == floor(j) then set[j], any = true, true end
  end
  if any then self:OnDetail(data.l, sender, set) end
end

-- Chain c from entry f on is wanted by `sender`. True when I could send it.
function Sync:NoteRequest(c, f, sender, now)
  local Ledger = HSQ.Ledger
  -- somebody else asked for what I am waiting for too: the answer reaches me as well
  local w = wants[c]
  if w and f <= Ledger:Held(c) + 1 then w.asked = now end
  local held = Ledger:Sendable(c)
  -- the same entries are not sent to the same asker again and again
  local sent = sentTo[sender .. "\1" .. c]
  if held < f or (sent and now - sent.at < REPEAT_GAP and f <= sent.upto) then return false end
  local p = answerPending[c]
  if not p then
    answerPending[c] = { from = f, at = now, who = sender }
  elseif f < p.from then
    p.from, p.who = f, sender
  end
  return true
end

-- "Send me these chains from entry N" and "confirm these chains".
local requestLimit = Util.Limiter(60, 12) -- requests answered per sender per minute
function Sync:OnRequest(data, sender)
  if type(data) ~= "table" or not usable(sender) then return end
  if not requestLimit(sender) then return end
  local Ledger, now = HSQ.Ledger, GetTime()
  local any, mineOnly = false, true
  if type(data.q) == "table" then
    local count = 0
    for c, f in pairs(data.q) do
      count = count + 1
      if count > 2 * REQUEST_CHAINS then break end
      if validChain(c) and validSeq(f) and self:NoteRequest(c, f, sender, now) then
        any = true
        if Ledger.Author(c) ~= me() then mineOnly = false end
      end
    end
  end
  if type(data.t) == "table" then
    local count = 0
    for c in pairs(data.t) do
      count = count + 1
      if count > 2 * REQUEST_CHAINS then break end
      if validChain(c) then
        -- I may be waiting for the same word: no need to ask as well
        if not trustAsked[c] then
          trustCount = trustCount + 1
          trustAsked[c] = { at = now, gap = TRUST_GAP }
        end
        local key = sender .. "\1t\1" .. c
        local sent = sentTo[key]
        if canVouch(c) and not (sent and now - sent.at < REPEAT_GAP) then
          local d = Ledger:DigestOf(c)
          if d and d.v > 0 then
            noteSent(key)
            sentTo[key] = { upto = 0, at = now }
            trustPending[c] = true
            any = true
            if Ledger.Author(c) ~= me() then mineOnly = false end
          end
        end
      end
    end
  end
  if any then self:ArmAnswer(mineOnly) end
end

function Sync:OnEntries(data, sender)
  if type(data) ~= "table" or type(data.e) ~= "table" or not usable(sender) then return end
  local list = data.e
  if #list > MAX_ENTRIES then
    list = {}
    for i = 1, MAX_ENTRIES do list[i] = data.e[i] end
  end
  noteCovered(list)
  -- Applying them is the heavy part: Core/DataFlow.lua applies them now, or
  -- queues them (in arrival order) for later or for the next frames.
  local DF = HSQ.DataFlow
  if DF then DF:Entries(list, data.d, sender) else self:ApplyEntries(list, data.d, sender) end
end

-- Take in one received batch (what an "LE" message carried). Returns how many entries were new.
function Sync:ApplyEntries(list, d, sender)
  local Ledger = HSQ.Ledger
  local added = Ledger:Receive(list, sender)
  if type(d) == "table" then
    -- confirmations riding along: a few chains, checked exactly like a digest
    local part, count = {}, 0
    for c, x in pairs(d) do
      count = count + 1
      if count > 16 then break end
      part[c] = x
    end
    Ledger:AcceptDigest(part, sender)
  end
  if added > 0 or d then
    trustDirty = true
    self:ArmPump(5)
  end
  return added
end

---------------------------------------------------------------------------
-- Older versions: the whole list ("LD") and one-chain requests ("LQ")
---------------------------------------------------------------------------
local digestLimit = Util.Limiter(60) -- one whole list per sender per minute
function Sync:OnDigest(digest, sender)
  if type(digest) ~= "table" or not usable(sender) or not digestLimit(sender) then return end
  local Ledger = HSQ.Ledger
  Ledger:AcceptDigest(digest, sender)
  trustDirty = true
  local st = myState()
  for c, d in pairs(digest) do
    if validChain(c) and type(d) == "table" and validSeq(d.n) and d.n > Ledger:Known(c) then
      self:Want(c, d.n, true)
    end
  end
  -- An old client cannot fetch by buckets, so what it lacks is sent to it: a
  -- bounded amount per list (it sends another list later).
  local budget = MAX_BATCHES * BATCH
  for c, mine in pairs(st.hold) do
    if budget <= 0 then break end
    local theirs = digest[c]
    local theyHave = (type(theirs) == "table" and type(theirs.n) == "number") and theirs.n or 0
    if mine > theyHave then
      self:ScheduleAnswer(c, theyHave + 1, sender)
      budget = budget - (mine - theyHave)
    end
  end
end

function Sync:OnLegacyRequest(data, sender)
  if type(data) ~= "table" or not validChain(data.c) or not validSeq(data.f) then return end
  if not usable(sender) then return end
  -- answered like any request, with the same limits
  if not requestLimit(sender) then return end
  if self:NoteRequest(data.c, data.f, sender, GetTime()) then
    self:ArmAnswer(HSQ.Ledger.Author(data.c) == me())
  end
end

---------------------------------------------------------------------------
function Sync:Tick()
  trustDirty = true
  self:ArmPump(10)
  -- Someone with exactly my ledger announced it since my last turn: once is
  -- enough for the whole guild to notice a difference.
  local now = GetTime()
  if self.lastSent and self.heardSame and now - self.heardSame < DIGEST_INTERVAL then return end
  self:SendDigest()
end

-- The character changed guild (DB:NoteSwitch): everything asked for, claimed,
-- promised and remembered was about the old guild's chains.
function Sync:Reset()
  for _, t in ipairs({ recentlyCovered, claims, trustClaims, plans, myClaims, sentTo, detailPending, detailSeen,
    wants, trustAsked, answerPending, trustPending }) do
    for k in pairs(t) do t[k] = nil end
  end
  sentCount, wantCount, trustCount, trustDirty = 0, 0, 0, false
  state = nil
end

function Sync:OnEnable()
  local Comm = HSQ.Comm
  -- The guild's records travel on the guild channel only, between members
  -- (each handler checks the sender against the roster). A whisper, a group
  -- or a custom channel carrying these is not from the guild.
  local function guildOnly(method)
    return function(d, sender, channel)
      if channel == "GUILD" then Sync[method](Sync, d, sender) end
    end
  end
  Comm:Register("YS", guildOnly("OnSummary"))
  Comm:Register("YB", guildOnly("OnBuckets"))
  Comm:Register("YR", guildOnly("OnRequest"))
  Comm:Register("YC", guildOnly("OnClaim"))
  Comm:Register("LE", guildOnly("OnEntries"))
  Comm:Register("LD", guildOnly("OnDigest"))
  Comm:Register("LQ", guildOnly("OnLegacyRequest"))

  -- First summary once the roster is known (so ranks can be checked).
  local sentFirst = false
  HSQ:On("ROSTER_UPDATED", function()
    if sentFirst then return end
    sentFirst = true
    C_Timer.After(Util.Jitter(5, 15), function() Sync:SendDigest() end)
  end)
  -- After leaving an instance, catch up: one summary, however many were due
  -- and however many loading screens there were. (Forty raiders leave at the
  -- same moment, so the wait is spread out.)
  local exitTimer = false
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", function()
    local inside = IsInInstance() and true or false
    local was = Sync.wasInside
    Sync.wasInside = inside
    if not sentFirst or inside or exitTimer or not (was or Sync.held) then return end
    exitTimer = true
    C_Timer.After(Util.Jitter(5, 30), function()
      exitTimer = false
      Sync:SendDigest()
    end)
  end)
  C_Timer.NewTicker(DIGEST_INTERVAL, function() Meter.Timed("sync", Sync.Tick, Sync) end)
end
