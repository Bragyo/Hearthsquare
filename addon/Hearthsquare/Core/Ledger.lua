-- The ledger: permanent records (points, loot, rights setup...). Nothing is ever
-- overwritten; corrections are new entries.
--
-- HOW FORGERY IS PREVENTED
-- * Each character keeps its own numbered chain of entries ("Name@epoch").
--   Every entry carries a hash linking it to the one before (SHA-256).
-- * Entries can travel through any player (relays), but a client only TRUSTS
--   a chain up to a point that was confirmed directly by its author. The game
--   itself tells us who sent a message, and that can't be faked. A relayed
--   entry that doesn't match the author's own chain is thrown away. Only for
--   an author who has LEFT the guild does a current officer's word confirm the
--   chain instead (so their history survives).
-- * Nobody writes my chain but me: entries for it from anyone else are
--   refused (unless they carry my own mark, see "Proof that an entry is mine"),
--   and my next entry always follows the last one I confirmed myself.
-- * An entry only COUNTS if its author has the right for that kind of entry
--   (checked against their real guild rank), or a current officer who holds
--   that right vouches that it counted when it was made (so records from
--   members who later left or were demoted stay valid). Rights records are
--   never vouched for: only the Guild Master's own count.
-- * Everything that arrives is bounded: sizes, numbers, dates, and how many
--   chains and unconfirmed entries anyone can make this client keep.
local _, HSQ = ...
local Ledger = HSQ:NewModule("Ledger")
local Util, Hash, Encode = HSQ.Util, HSQ.Hash, HSQ.Encode

-- One record's data. Room for the largest honest records: what a 40-player
-- raid earns, an attendance check or a boss kill, with full two-part names in
-- letters that take two bytes each (about 2,400 bytes). A single record of
-- this size still fits one message (Core/Comm.lua). Raised from 2048 before
-- version 1 (the user, 2026-12-04): it cannot be raised later, because older
-- clients would refuse the larger records.
local MAX_DATA_BYTES = 4096
Ledger.MAX_DATA_BYTES = MAX_DATA_BYTES
local VOUCH_RIGHT = "officer.view"
local MAX_SEQ = 1e7
local CLOCK_SLACK = 300        -- seconds an entry's time may be ahead of ours (clocks differ a little)
local MAX_UNVERIFIED = 4000    -- entries kept beyond a chain's confirmed point
local MAX_NEW_CHAINS = 8       -- chains one message may start
local MAX_AUTHOR_CHAINS = 12   -- chains kept under one author's name

local kinds = {}

-- def = {
--   right = "points.edit"  rank right needed ("self" = any member, about themselves)
--   validate = function(data, author) return ok end   shape and ownership checks
--   allow = function(author, data) return ok end      extra way to be permitted
--                                                      (e.g. the leader of that raid team)
-- }
function Ledger:RegisterKind(kind, def)
  assert(type(kind) == "string" and #kind <= 16, "bad kind")
  kinds[kind] = def
end

---------------------------------------------------------------------------
-- Storage (per guild):
--   chains[c] = { e = {[seq] = entry}, v = verified seq, vh = head at v,
--                 st = {[seq] = "a" counted | "r" rejected} }
--   trust[c]  = { s = seq, h = head }   the latest confirmed point
--   epochs[name] = random id for this character's chain on this account
---------------------------------------------------------------------------
local function store()
  local g = HSQ.DB:Guild()
  if not g then return nil end
  local st = g.ledger
  st.chains = st.chains or {}
  st.trust = st.trust or {}
  st.epochs = st.epochs or {}
  return st, HSQ.DB:GuildKey()
end

local function genesis(guildKey, c)
  return Hash.Short("HSQ1|" .. guildKey .. "|" .. c)
end

local function link(prevHead, e)
  return Hash.Short(prevHead .. "|" .. Encode.Serialize({ e.c, e.s, e.t, e.k, e.d }))
end
Ledger._link = link

local function chain(st, guildKey, c)
  local ch = st.chains[c]
  if not ch then
    ch = { e = {}, v = 0, vh = genesis(guildKey, c), st = {} }
    st.chains[c] = ch
  end
  return ch
end

-- A chain is named "Full Name@epoch" (the epoch has 6 characters).
Ledger.CHAIN_MAX = Util.NAME_MAX + 8

function Ledger.Author(c)
  return type(c) == "string" and c:match("^([^@]+)@%w+$") or nil
end

local function contiguous(ch)
  local n = ch.v
  while ch.e[n + 1] do n = n + 1 end
  return n
end

local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"
local function randomEpoch()
  local t = {}
  for i = 1, 6 do local d = math.random(1, 36); t[i] = B36:sub(d, d) end
  return table.concat(t)
end

-- This character's chain in the current guild.
function Ledger:MyChain()
  local st = store()
  if not st then return nil end
  local me = HSQ.Members.me
  if not st.epochs[me] then st.epochs[me] = randomEpoch() end
  return me .. "@" .. st.epochs[me]
end

---------------------------------------------------------------------------
-- Deciding whether verified entries count
---------------------------------------------------------------------------
local function decide(ch, author)
  local changed = false
  local P, M = HSQ.Permissions, HSQ.Members
  -- everything below ch.dn is already decided: start from the first open one
  local from = ch.dn or 1
  for s = from, ch.v do
    if ch.st[s] == nil then
      local e = ch.e[s]
      local def = e and kinds[e.k]
      if def and M:RankOf(author) ~= nil then
        local valid = not def.validate or def.validate(e.d, author)
        if not valid then
          ch.st[s] = "r"
          changed = true
        elseif P:Has(author, def.right) or (def.allow and def.allow(author, e.d)) then
          ch.st[s] = "a"
          changed = true
        elseif not def.allow then
          ch.st[s] = "r"
          changed = true
          -- the author may have held the right when this was written (demoted
          -- since): an officer's word can still make it count
          if e.k ~= "rights" then ch.q = true end
        end
        -- with an `allow` rule (e.g. team leaders), stay undecided: the entry that
        -- makes them a leader may simply not have arrived yet
      end
      -- unknown author (left the guild) or unknown kind (newer version):
      -- stays undecided until an officer vouches or the addon is updated
    end
  end
  local dn = from
  while dn <= ch.v and ch.st[dn] ~= nil do dn = dn + 1 end
  ch.dn = dn
  return changed
end

-- Remove every entry of a chain after seq `s` (wherever it sits).
local function dropAfter(ch, s)
  local doomed
  for x in pairs(ch.e) do
    if x > s then doomed = doomed or {}; doomed[#doomed + 1] = x end
  end
  for _, x in ipairs(doomed or {}) do ch.e[x] = nil end
  return doomed ~= nil
end

-- An officer's word on which verified entries counted. It is for authors whose
-- rank can no longer tell us: members who left, and members who no longer
-- hold the right they had when they wrote the entry. It never covers rights
-- records, never an entry whose data is not valid, and never more than the
-- officer could have recorded themselves.
--   vouch = { by = officer, a = entries decided, r = { [seq] = true } rejected }
local function applyVouch(ch, author, vouch)
  local P, M = HSQ.Permissions, HSQ.Members
  local known = M:RankOf(author) ~= nil
  local changed = false
  local upto = math.min(vouch.a, ch.v)
  for s = 1, upto do
    local status = ch.st[s]
    if status ~= "a" then
      local e = ch.e[s]
      local def = e and kinds[e.k]
      if def and e.k ~= "rights" and (not def.validate or def.validate(e.d, author)) then
        if vouch.r[s] then
          if status == nil and not known then ch.st[s] = "r"; changed = true end
        elseif P:Has(vouch.by, def.right) and not (known and P:Has(author, def.right)) then
          ch.st[s] = "a"
          changed = true
        end
      end
    end
  end
  if upto >= ch.v then ch.q = nil end -- an officer has spoken on all of it
  return changed
end

local waitingVouch = setmetatable({}, { __mode = "k" }) -- [chain record] = vouch not fully applied yet

-- Walk unverified entries up to the trusted point and check every link.
-- vouch (optional): an officer's word on what counted, applied before this
-- client decides for itself.
function Ledger:Verify(c, vouch)
  local st = store()
  if not st then return false end
  local ch, t = st.chains[c], st.trust[c]
  if not ch then return false end -- a chain exists once an entry of it arrived, not before
  local changed = false
  if t and t.s > ch.v then
    local head, s = ch.vh, ch.v
    while s < t.s do
      local e = ch.e[s + 1]
      if not e then break end
      local h = link(head, e)
      if h ~= e.h then
        -- broken or altered entry: discard it and everything after it
        dropAfter(ch, s)
        self.holdings = nil
        HSQ:Debug("ledger: discarded altered entries in", c, "from", s + 1)
        break
      end
      head, s = h, s + 1
    end
    if s == t.s then
      if head == t.h then
        ch.v, ch.vh = s, head
        changed = true
      else
        -- doesn't match what the author (or an officer) confirmed: forged relay
        for x = ch.v + 1, t.s do ch.e[x] = nil end
        self.holdings = nil
        HSQ:Debug("ledger: discarded entries that don't match the confirmed chain", c)
      end
    end
  end
  local author = Ledger.Author(c)
  -- An officer's word often arrives before all the entries it speaks of: it is
  -- kept (for this session) and applied as they are confirmed.
  vouch = vouch or waitingVouch[ch]
  if vouch then
    if applyVouch(ch, author, vouch) then changed = true end
    waitingVouch[ch] = vouch.a > ch.v and vouch or nil
  end
  if decide(ch, author) then changed = true end
  if changed then self:Changed() end
  return changed
end

local changePending = false
Ledger.version = 0 -- goes up on every change; caches elsewhere compare against it
function Ledger:Changed()
  self.cache = nil
  self.version = self.version + 1
  if changePending then return end
  changePending = true
  C_Timer.After(0.2, function()
    changePending = false
    Ledger:Recheck() -- new entries can settle undecided ones (e.g. a team leader's)
    HSQ:Fire("LEDGER_CHANGED")
  end)
end

---------------------------------------------------------------------------
-- Proof that an entry is mine
--
-- Nobody hands me entries for my own chain: a forger can link one correctly.
-- But a crash loses what I wrote since my data was last saved, while the guild
-- still holds it, and without it my next entry would clash with those. So each
-- entry I write carries a short mark made with a key that never leaves this
-- computer. An entry of mine that comes back with the right mark is mine, and
-- only then is it taken back. (Clients pass the mark along with the entry;
-- versions from before it existed drop it.)
---------------------------------------------------------------------------
local function proofKey(st, create)
  local me = HSQ.Members.me
  st.keys = st.keys or {}
  local key = st.keys[me]
  if not key and create then
    key = Hash.Short(table.concat({ "HSQK", me, tostring(math.random()), tostring(math.random()), tostring(GetTime()),
      tostring(Util.Now()), tostring({}), tostring(st) }, "|"))
    st.keys[me] = key
  end
  return key
end

local function proofOf(key, e)
  return Hash.Short("HSQP|" .. key .. "|" .. e.c .. "|" .. e.s .. "|" .. e.h):sub(1, 16)
end

local function proven(st, e)
  local key = proofKey(st, false)
  return key ~= nil and type(e.p) == "string" and e.p == proofOf(key, e)
end

---------------------------------------------------------------------------
-- Creating entries
---------------------------------------------------------------------------
function Ledger:Add(kind, data)
  local def = kinds[kind]
  if not def then return nil, "unknown kind" end
  local me = HSQ.Members.me
  if not (HSQ.Permissions:Can(def.right) or (def.allow and def.allow(me, data))) then return nil, "no right" end
  if def.validate and not def.validate(data, me) then return nil, "invalid data" end
  local okSize, body = pcall(Encode.Serialize, data)
  if not okSize or #body > MAX_DATA_BYTES then return nil, "too large" end
  local st, guildKey = store()
  if not st then return nil, "not in a guild" end

  local c = self:MyChain()
  local ch = chain(st, guildKey, c)
  -- My next entry follows the last one I confirmed myself. Anything beyond
  -- that point did not come from me (I only ever write here), so it goes:
  -- building on it would put my name to it.
  if dropAfter(ch, ch.v) then self.holdings = nil end
  local e = { c = c, s = ch.v + 1, t = Util.Now(), k = kind, d = data }
  e.h = link(ch.vh, e)
  e.p = proofOf(proofKey(st, true), e)
  ch.e[e.s] = e
  st.trust[c] = { s = e.s, h = e.h }
  self:Verify(c)
  if HSQ.Comm then HSQ.Comm:Send("LE", { e = { e } }, "GUILD", nil, "NORMAL") end
  return e
end

---------------------------------------------------------------------------
-- Receiving entries and confirmations from other players
---------------------------------------------------------------------------
local function validSeq(n)
  return type(n) == "number" and n >= 1 and n <= MAX_SEQ and n == math.floor(n)
end

-- now: this client's time. An entry dated well ahead of it is refused: it
-- would stay "the latest" for ever.
local function validEntry(e, now)
  if not (type(e) == "table" and type(e.c) == "string" and #e.c <= Ledger.CHAIN_MAX and Ledger.Author(e.c) ~= nil
    and validSeq(e.s) and type(e.t) == "number" and e.t >= 0 and e.t <= now + CLOCK_SLACK
    and type(e.k) == "string" and #e.k <= 16 and type(e.h) == "string" and #e.h == 32) then
    return false
  end
  -- the same size limit as when writing (Ledger:Add)
  local ok, body = pcall(Encode.Serialize, e.d)
  return ok and #body <= MAX_DATA_BYTES
end

-- The latest confirmed point of a chain. The author's own word (officer = nil)
-- only ever moves forward, and always replaces an officer's. An officer's word
-- (for a member who left) can go beyond the last the author said, never back
-- behind it; a later officer's word replaces an earlier officer's.
local function trustUpdate(st, c, s, h, officer)
  local t = st.trust[c]
  if officer then
    if t and not t.o and s <= t.s then return false end
    if t and t.s == s and t.h == h then return false end
    st.trust[c] = { s = s, h = h, o = true }
    return true
  end
  if not t or t.o or s > t.s then st.trust[c] = { s = s, h = h }; return true end
  return false
end

-- How many chains each author has (counted once per store, then kept up).
local authorChains, authorChainsOf
local function chainsOf(st, author)
  if authorChainsOf ~= st.chains then
    authorChains, authorChainsOf = {}, st.chains
    for c in pairs(st.chains) do
      local a = Ledger.Author(c)
      if a then authorChains[a] = (authorChains[a] or 0) + 1 end
    end
  end
  return authorChains[author] or 0
end

-- A member's first few chains (one per computer they play on) are taken as
-- they come. Chains under the name of somebody who is not in the roster, and
-- further chains under a member's name, are limited per sender.
local FREE_CHAINS = 3
local newChainLimit = Util.Limiter(600, 100) -- such chains one sender may start in ten minutes
local newTrustLimit = Util.Limiter(600, 4)   -- chains an author may announce before any entry arrived

local function mayStart(st, author, sender)
  local count = chainsOf(st, author)
  if count >= MAX_AUTHOR_CHAINS then return false end
  if count < FREE_CHAINS and HSQ.Members:RankOf(author) ~= nil then return true end
  return newChainLimit(sender or "")
end

-- entries: list from an "LE" message. sender: who sent the message.
function Ledger:Receive(entries, sender)
  local st, guildKey = store()
  if not st or type(entries) ~= "table" then return 0 end
  local touched, added, started = {}, 0, 0
  local me, now = HSQ.Members.me, Util.Now()
  local mine = self:MyChain()
  local back, forked -- chains of mine with entries that came back proven; my chain split in two
  for _, e in ipairs(entries) do
    local ok = validEntry(e, now)
    local author = ok and Ledger.Author(e.c)
    -- An entry under my own name from somebody else: mine only with my mark on
    -- it. Without the mark it never enters my own chain (a chain of mine from
    -- another computer is held like anybody's, unconfirmed).
    local isMine = ok and author == me and sender ~= me and proven(st, e)
    if ok and (isMine or not (e.c == mine and sender ~= me)) then
      local fromAuthor = author == sender
      local ch = st.chains[e.c]
      if not ch and started < MAX_NEW_CHAINS and mayStart(st, author, sender) then
        ch = chain(st, guildKey, e.c)
        started = started + 1
        authorChains[author] = (authorChains[author] or 0) + 1
      end
      if ch then
        local have = ch.e[e.s]
        if e.s <= ch.v or e.s > ch.v + MAX_UNVERIFIED then
          -- confirmed already, or too far beyond what is confirmed to be kept
          if have and have.h ~= e.h then
            HSQ:Debug("ledger: conflicting copies of", e.c, e.s, "from", sender)
            -- I wrote two different entries with this number (one before a
            -- crash, one after): this chain cannot go on
            if isMine and e.c == mine then forked = true end
          end
        elseif not have or ((fromAuthor or isMine) and have.h ~= e.h) then
          -- (the author's own copy replaces an unconfirmed one that differs)
          ch.e[e.s] = { c = e.c, s = e.s, t = e.t, k = e.k, d = e.d, h = e.h,
            p = (type(e.p) == "string" and #e.p <= 16) and e.p or nil }
          added = added + 1
        elseif have.h ~= e.h then
          HSQ:Debug("ledger: conflicting copies of", e.c, e.s, "from", sender)
        end
        -- An entry sent by its author is the author's word on the chain up to there.
        if fromAuthor and author ~= me then trustUpdate(st, e.c, e.s, e.h) end
        if isMine then back = back or {}; back[e.c] = true end
        touched[e.c] = true
      end
    end
  end
  -- What came back with my mark is confirmed as far as it joins up with what I hold.
  for c in pairs(back or {}) do
    local ch = st.chains[c]
    local s = ch.v
    while ch.e[s + 1] and proven(st, ch.e[s + 1]) do s = s + 1 end
    local t = st.trust[c]
    if s > ch.v and (not t or s > t.s) then st.trust[c] = { s = s, h = ch.e[s].h } end
  end
  if forked then
    -- Later entries of this chain would be refused by everyone who holds the
    -- earlier ones: write to a fresh chain from here on.
    st.epochs[me] = nil
    HSQ:Debug("ledger: my chain was split by a crash; starting a new one")
  end
  for c in pairs(touched) do self:Verify(c) end
  if added > 0 then self.holdings = nil end -- Sync's view of what we hold (see Ledger:Holdings)
  return added
end

-- A digest lists, per chain: n (entries held), v (verified), h (head at v),
-- a (all entries up to a decided) and r (rejected seqs up to a).
local function digestOf(ch)
  local a, r = 0, nil
  for s = 1, ch.v do
    local status = ch.st[s]
    if status == nil then break end
    a = s
    if status == "r" then r = r or {}; r[#r + 1] = s end
  end
  return { n = contiguous(ch), v = ch.v, h = ch.vh, a = a, r = r }
end

function Ledger:Digest()
  local st = store()
  if not st then return {} end
  local out = {}
  for c, ch in pairs(st.chains) do out[c] = digestOf(ch) end
  return out
end

-- One chain's digest record (nil when we hold nothing of it). Sync sends these
-- for single chains, so nobody has to send the whole digest any more.
function Ledger:DigestOf(c)
  local st = store()
  local ch = st and st.chains[c]
  return ch and digestOf(ch) or nil
end

---------------------------------------------------------------------------
-- What Sync needs to know (reading only: nothing here changes what is trusted)
---------------------------------------------------------------------------
-- Records that only matter while their author is a member: plans for a day,
-- wishlists and drop reports. A chain holding nothing else is "light".
local LIGHT = { plan = true, wish = true, drops = true }

local function computeLight(ch)
  if next(ch.e) == nil then return ch.x ~= nil end
  for _, e in pairs(ch.e) do if not LIGHT[e.k] then return false end end
  return true
end

local lightCache = setmetatable({}, { __mode = "k" }) -- [chain record] = { n = entries held, light = bool }
local function isLight(ch, n)
  if ch.x then return true end
  local k = lightCache[ch]
  if not k or k.n ~= n then
    k = { n = n, light = computeLight(ch) }
    lightCache[ch] = k
  end
  return k.light
end

-- How many entries of chain c we hold in a row from the start.
function Ledger:Held(c)
  local st = store()
  local ch = st and st.chains[c]
  return ch and contiguous(ch) or 0
end

-- How many entries of chain c I may pass on. For a chain in my own name that
-- is only what I confirmed myself: a message from me is taken as my word on my
-- chains, so I never send what somebody else put there.
function Ledger:Sendable(c)
  local st = store()
  local ch = st and st.chains[c]
  if not ch then return 0 end
  if Ledger.Author(c) == HSQ.Members.me then return math.min(ch.v, contiguous(ch)) end
  return contiguous(ch)
end

-- The same, but a chain dropped by Ledger:Prune counts as the entries it had:
-- nobody needs to send those again.
function Ledger:Known(c)
  local st = store()
  local ch = st and st.chains[c]
  if not ch then return 0 end
  local n = contiguous(ch)
  if ch.x and (ch.xn or 0) > n then return ch.xn end
  return n
end

-- Chains with an unverified part, or (for authors who left) verified entries
-- nobody has decided yet: { [chain] = entries held }. These wait for the
-- author's or an officer's confirmation. At most `max` are returned.
function Ledger:Unconfirmed(max)
  local st = store()
  local out, count = {}, 0
  if not st then return out, count end
  local M = HSQ.Members
  for c, ch in pairs(st.chains) do
    local n = contiguous(ch)
    if n > 0 then
      local author = Ledger.Author(c)
      if n > ch.v or ch.q or ((ch.dn or 1) <= ch.v and author and M:RankOf(author) == nil) then
        out[c] = n
        count = count + 1
        if count >= (max or 50) then break end
      end
    end
  end
  return out, count
end

-- Chains that take part in syncing, with how many entries we hold of each:
-- { [chain] = n }. Left out: empty chains, and light chains whose author is no
-- longer a member. Every client leaves those out by the same rule, so nobody
-- offers or asks for them (Ledger:Prune drops them after a grace period).
-- The list is kept until the ledger or the roster changes; fresh = true
-- counts again regardless (Sync does that before it announces what it holds).
function Ledger:Holdings(fresh)
  local st = store()
  if not st then return {} end
  local M = HSQ.Members
  if not fresh and self.holdings and self.holdingsStore == st and self.holdingsVersion == self.version
    and self.holdingsRoster == M.version then
    return self.holdings
  end
  local out = {}
  for c, ch in pairs(st.chains) do
    local n = contiguous(ch)
    if n > 0 then
      local author = Ledger.Author(c)
      if author and (author == M.me or M.byName[author] or not isLight(ch, n)) then out[c] = n end
    end
  end
  self.holdings, self.holdingsStore, self.holdingsVersion, self.holdingsRoster = out, st, self.version, M.version
  return out
end

-- Login clean-up (called by Core/DB.lua). Drops the entries of chains that
-- hold only light records and whose author left the guild before `cutoff`.
-- leftAt(name) = when this client first saw that the member was gone (nil
-- while unknown). The chain's verified position and head stay, so the dropped
-- part is not downloaded again and anything its author writes later still
-- verifies. Chains written on this account are never touched.
-- Returns how many entries were dropped.
function Ledger:Prune(leftAt, cutoff)
  local st = store()
  if not st then return 0 end
  local M = HSQ.Members
  local own = {}
  for name, epoch in pairs(st.epochs) do own[name .. "@" .. tostring(epoch)] = true end
  local dropped = 0
  for c, ch in pairs(st.chains) do
    local author = Ledger.Author(c)
    if author and not own[c] and not ch.x and author ~= M.me and not M.byName[author] and next(ch.e) ~= nil then
      local gone = leftAt(author)
      if gone and gone <= cutoff and computeLight(ch) then
        dropped = dropped + Util.Count(ch.e)
        ch.xn = contiguous(ch)
        ch.e, ch.st = {}, {}
        ch.dn = ch.v + 1
        ch.x = Util.Now()
      end
    end
  end
  if dropped > 0 then self:Changed() end
  return dropped
end

-- Confirmations inside someone's digest.
--   * From the chain's author: where their chain stands (v, h). Nobody else
--     can confirm the chain of a member who is in the guild.
--   * From a current officer: the same for a member who LEFT the guild (so
--     their history survives), and which entries counted (see applyVouch).
-- Nothing here creates a chain: a name in a digest is not an entry.
function Ledger:AcceptDigest(digest, sender)
  local st = store()
  if not st or type(digest) ~= "table" or sender == nil then return end
  local M = HSQ.Members
  local me = M.me
  local isOfficer = HSQ.Permissions:Has(sender, VOUCH_RIGHT)
  for c, d in pairs(digest) do
    local author = type(c) == "string" and #c <= Ledger.CHAIN_MAX and Ledger.Author(c)
    -- (nobody else speaks for a chain in my name)
    if author and author ~= me and type(d) == "table" and type(d.h) == "string" and #d.h == 32
      and (d.v == 0 or validSeq(d.v)) then
      local ch = st.chains[c]
      if author == sender then
        if d.v > 0 and (ch or st.trust[c] or newTrustLimit(sender)) then trustUpdate(st, c, d.v, d.h) end
        if ch then
          self:Verify(c)
          -- The author says the chain ends at v. Unconfirmed entries beyond
          -- that are not theirs (or are newer, and come again from them).
          if d.v > 0 and ch.v == d.v and dropAfter(ch, d.v) then
            self.holdings = nil
            self:Changed()
          end
        end
      elseif isOfficer and ch then
        local departed = M.loaded and M:RankOf(author) == nil
        if departed and d.v > ch.v then trustUpdate(st, c, d.v, d.h, true) end
        local vouch
        if d.a == 0 or validSeq(d.a) then
          vouch = { by = sender, a = d.a, r = {} }
          if type(d.r) == "table" then
            -- The whole list of rejected entries or none of it: reading only a
            -- part would count the rest as vouched for.
            local n = 0
            for _, s in pairs(d.r) do
              n = n + 1
              if validSeq(s) then vouch.r[s] = true else vouch = nil; break end
            end
            if vouch and n ~= #d.r then vouch = nil end
          elseif d.r ~= nil then
            vouch = nil
          end
        end
        self:Verify(c, vouch)
      elseif ch then
        self:Verify(c)
      end
    end
  end
end

-- Entries of chain c from seq `from`, at most `max` of them (for sending).
function Ledger:EntriesFrom(c, from, max)
  local st = store()
  local ch = st and st.chains[c]
  if not ch then return {} end
  local out = {}
  local s = from
  local last = self:Sendable(c)
  while s <= last and ch.e[s] and #out < (max or 30) do
    out[#out + 1] = ch.e[s]
    s = s + 1
  end
  return out
end

---------------------------------------------------------------------------
-- Reading: entries that count, oldest first
---------------------------------------------------------------------------
function Ledger:Entries(kind)
  local st = store()
  if not st then return {} end
  self.cache = self.cache or {}
  if self.cache[kind] then return self.cache[kind] end
  local out = {}
  for _, ch in pairs(st.chains) do
    for s = 1, ch.v do
      local e = ch.e[s]
      if e and e.k == kind and ch.st[s] == "a" then out[#out + 1] = e end
    end
  end
  table.sort(out, function(a, b)
    if a.t ~= b.t then return a.t < b.t end
    if a.c ~= b.c then return a.c < b.c end
    return a.s < b.s
  end)
  self.cache[kind] = out
  return out
end

-- The latest counted entry per key, for "edit" style records (teams, events,
-- sign-ups...). key: a field name, or a function(entry) returning the key.
function Ledger:Latest(kind, key)
  local map = {}
  for _, e in ipairs(self:Entries(kind)) do
    local k
    if type(key) == "function" then k = key(e) else k = type(e.d) == "table" and e.d[key] or nil end
    if k ~= nil then map[k] = e end
  end
  return map
end

--@dev@
-- Sandbox only (removed from release builds): write an entry as if a fake
-- member's own addon had sent it, so demo data looks like a real guild.
function Ledger:_AddAs(author, kind, data)
  local st, guildKey = store()
  if not st then return nil end
  local c = author .. "@sandbx"
  local ch = chain(st, guildKey, c)
  local n = contiguous(ch)
  local prev = (n == ch.v) and ch.vh or ch.e[n].h
  local e = { c = c, s = n + 1, t = Util.Now(), k = kind, d = data }
  e.h = link(prev, e)
  self:Receive({ e }, author)
  return e
end
--@end-dev@

-- Re-check undecided entries when ranks or rights change.
-- Only chains with something open are looked at: an unverified part, or
-- verified entries not decided yet. (For every other chain Verify would do
-- nothing; with a thousand chains, calling it anyway on every roster event
-- was the cost.) only: optional set of author names to limit the check to.
function Ledger:Recheck(only)
  local st = store()
  if not st then return end
  local trust = st.trust
  for c, ch in pairs(st.chains) do
    local t = trust[c]
    if ((ch.dn or 1) <= ch.v or (t and t.s > ch.v)) and (not only or only[Ledger.Author(c)]) then
      self:Verify(c)
    end
  end
end

function Ledger:Stats()
  local st = store()
  local chains, entries = 0, 0
  if st then
    for _, ch in pairs(st.chains) do
      chains = chains + 1
      entries = entries + Util.Count(ch.e)
    end
  end
  return chains, entries
end

---------------------------------------------------------------------------
-- The Guild Master's rights setup is itself a ledger entry.
---------------------------------------------------------------------------
Ledger:RegisterKind("rights", {
  right = "rights.edit",
  validate = function(d)
    if type(d) ~= "table" then return false end
    for rank, rights in pairs(d) do
      if type(rank) ~= "number" or rank < 1 or rank > 9 or type(rights) ~= "table" then return false end
    end
    return true
  end,
})

local function applyRights()
  local list = Ledger:Entries("rights")
  local latest = list[#list]
  HSQ.Permissions:SetConfig(latest and latest.d or nil)
end

Ledger.ApplyRights = applyRights

function Ledger:OnEnable()
  HSQ:On("ROSTER_UPDATED", function(first, diff)
    if first or type(diff) ~= "table" then Ledger:Recheck(); return end
    -- an entry can only be decided differently when its author joined or changed rank
    if diff.authors then Ledger:Recheck(diff.authors) end
  end)
  HSQ:On("RIGHTS_CHANGED", function() Ledger:Recheck() end)
  -- Back in a guild this character had left: write to a fresh chain. Clients
  -- that dropped the old one (Ledger:Prune) could not pass its start on to
  -- newcomers, so nothing new may depend on it.
  HSQ:On("GUILD_REJOINED", function()
    local st = store()
    local me = HSQ.Members.me
    if st and me then st.epochs[me] = nil end
  end)
  HSQ:On("LEDGER_CHANGED", applyRights)
  applyRights()
end
