-- Guild data: when this client asks for, answers and takes in guild data.
-- Never what is sent: messages, records and checks are the same in every mode.
--
-- MAP (the reference for feature switches, NEXT-PLAN item 19)
-- Heavy, waits on Light and Manual (gate: DataFlow:Allowed("heavy")):
--   Sync (Core/Sync.lua): YS summary at login, after an instance, every 15 min
--     (SendDigest); YR requests (RequestPump, every 3 s while chains are wanted);
--     LE batches taken in (ApplyEntries: Ledger:Receive + hash checks, the cost).
--   Page pulls, deferred until allowed (DataFlow:Pull): PQ professions (Artisans
--     opens), RQ statistics (Barracks, World), HG Hall of Legends statistics,
--     UQ reputations, QQ dungeon quests. Their Refresh buttons ask at once.
-- Kept live (tiny, or asked for by hand): GQ / PG gear and profile of one member
--   (member card, social page), SQ one page, every answer to others (GA, PA,
--   RA, HR, UA, QD, SP, PR...: per-asker limits already slow them).
-- Live records (DataFlow:Live): a new record as its author sends it (an LE of
--   one to LIVE_MAX entries, no summary riding along) is taken in at once on
--   Light, also in combat and in a raid: an award, Warmarks, a sign-up. On
--   Manual only those the loot rules read. Catch-up batches still wait.
-- Live in every mode: loot session LS LR LB LV LT LU LZ LW, reserves SR SO SA,
--   ready check and Be Prepared ZQ ZA, raid night and events (ledger entries
--   of one's own via Ledger:Add), games X*, families F*, finder L*, map MP,
--   friends FH FA, version HI.
-- Answers on Light and Manual: still sent, after Sync.SLOW_ANSWER more seconds.
-- Sliced (Core/Work.lua, every mode): LE batches that arrive while another is
--   queued or the frame's budget is spent; deferred pulls on catch-up.
-- Not sliced, measured cheap (tests/perf_spec.lua, plain Lua): the Sync summary
--   over 1,500 chains (3 ms), a roster event's recheck (2 ms).
-- Cost per source: Work.Meter, keys = message types plus "sync", "apply",
--   "later", "packets". Core/Features.lua maps the keys to features, and
--   DataFlow:Allowed(kind, feature) says no for a switched-off feature.
local _, HSQ = ...
local DataFlow = HSQ:NewModule("DataFlow")
local Util, L, Settings, Work = HSQ.Util, HSQ.L, HSQ.Settings, HSQ.Work
local Meter = Work.Meter
local floor = math.floor

DataFlow.LOGIN_QUIET = 60     -- seconds after login with nothing heavy on Light
DataFlow.MAX_QUEUE = 100      -- received batches kept while applying waits (honest ones carry 25 entries)
DataFlow.LIVE_MAX = 3         -- entries in a batch that still counts as a live record (Ledger:Add sends one)
DataFlow.MIN_COLLECT = 15     -- seconds a collect listens at least (the guild answers a summary after a few)
DataFlow.QUIET = 8            -- seconds with nothing new before a collect is done
DataFlow.MAX_COLLECT = 120    -- seconds a collect lasts at most
DataFlow.SUGGEST_MS = 1500    -- milliseconds used in one minute that count as a costly minute
DataFlow.SUGGEST_MINUTES = 3  -- costly minutes in a row before Light is suggested
-- Records the loot rules read: Warmarks, awards, priorities, the charter,
-- reserve locks, teams, rights and raid attendance.
DataFlow.LOOT_KINDS = { wm = true, wmcfg = true, award = true, unaward = true, prio = true, charter = true,
  reslock = true, team = true, rights = true, raid = true, att = true, boss = true }

DataFlow.stats = { queued = 0, dropped = 0, applied = 0, deferred = 0 }

Settings:Define({
  key = "guildData", category = "general", type = "choice", default = "auto",
  choices = { { value = "auto", label = "Automatic" }, { value = "light", label = "Light" }, { value = "manual", label = "Manual" } },
  label = "Guild data",
  help = "When guild records, professions and statistics are fetched and read in. Automatic: as they come. Light: not in combat, in a dungeon or raid, or the first minute after login. Manual: only when you press Collect now.",
  onChange = function() DataFlow:CatchUp(); HSQ:Fire("DATAFLOW_CHANGED") end,
})

---------------------------------------------------------------------------
-- The gate
---------------------------------------------------------------------------
function DataFlow:Mode()
  local m = Settings:Get("guildData")
  if m == "light" or m == "manual" then return m end
  return "auto"
end

-- Why heavy work waits right now on Light: "login", "combat", "instance" or nil.
function DataFlow:Busy()
  if GetTime() - (self.loginAt or -math.huge) < self.LOGIN_QUIET then return "login" end
  local fighting = _G.InCombatLockdown and _G.InCombatLockdown()
  if fighting == true then return "combat" end
  local inside, kind = IsInInstance()
  if inside and (kind == "party" or kind == "raid") then return "instance" end
  return nil
end

-- May this kind of work run now? kind = "live" (always) or "heavy".
-- feature (optional): a feature id of Core/Features.lua. Nothing of a
-- switched-off feature may run, live or heavy.
function DataFlow:Allowed(kind, feature)
  if feature and HSQ.Features and not HSQ.Features:On(feature) then return false end
  if kind ~= "heavy" then return true end
  if self.collecting then return true end
  local m = self:Mode()
  if m == "auto" then return true end
  if m == "manual" then return false end
  return self:Busy() == nil
end

-- On Light and Manual this client answers others more slowly.
function DataFlow:Slow()
  return self:Mode() ~= "auto"
end

---------------------------------------------------------------------------
-- Work that waits: pulls and Sync's own asking
---------------------------------------------------------------------------
local deferred, order = {}, {} -- [key] = fn, and the keys in the order they came

-- Keep fn until heavy work is allowed (a newer fn under the same key replaces it).
function DataFlow:Defer(key, fn)
  if not deferred[key] then
    order[#order + 1] = key
    self.stats.deferred = self.stats.deferred + 1
  end
  deferred[key] = fn
end

function DataFlow:Deferred(key)
  if key then return deferred[key] ~= nil end
  return #order
end

-- A pull of guild data: now when allowed, else when it is (true when it ran now).
function DataFlow:Pull(key, fn)
  if self:Allowed("heavy") then fn(); return true end
  self:Defer(key, fn)
  return false
end

local function allowedHeavy() return DataFlow:Allowed("heavy") end

local function stepLater()
  local key = table.remove(order, 1)
  if key then
    local fn = deferred[key]
    deferred[key] = nil
    if fn then fn() end
  end
  return #order == 0
end

function DataFlow:RunLater()
  if #order == 0 then return end
  Work:Run("later", stepLater, { gate = allowedHeavy })
end

---------------------------------------------------------------------------
-- Received ledger batches
---------------------------------------------------------------------------
local queue, head, tail = {}, 1, 0 -- { list, d, sender } in arrival order, from queue[head] (oldest) to queue[tail]
local forceUpto = 0         -- the fairness guard applies up to here whatever the mode

function DataFlow:Pending()
  return tail - head + 1
end

-- Stamp "last collected" (kept in saved data at most every half minute).
function DataFlow:Touch()
  local now = Util.Now()
  self.lastAt = now
  if not self.savedAt or now - self.savedAt >= 30 then
    self.savedAt = now
    local g = HSQ.DB:Guild()
    if g then g.dataAt = now end
  end
end

function DataFlow:LastAt()
  if self.lastAt then return self.lastAt end
  local g = HSQ.DB:Guild()
  return g and tonumber(g.dataAt) or nil
end

-- The character changed guild (DB:NoteSwitch): batches and jobs that waited
-- were the old guild's, and must not be taken into the new guild's records.
function DataFlow:Reset()
  queue, head, tail, forceUpto = {}, 1, 0, 0
  for k in pairs(deferred) do deferred[k] = nil end
  for i = #order, 1, -1 do order[i] = nil end
  self.dropped, self.worked = nil, 0
  local c = self.collecting
  if c then
    self.collecting = nil
    HSQ:Fire("DATAFLOW_CHANGED")
    for _, fn in ipairs(c.waiters) do HSQ.SafeCall(fn, { added = 0, at = Util.Now(), behind = true }) end
  end
end

local function applied(added)
  local s = DataFlow.stats
  s.applied = s.applied + 1
  if (added or 0) > 0 then DataFlow.newEntries = (DataFlow.newEntries or 0) + added end
end

local function drained()
  queue, head, tail, forceUpto = {}, 1, 0, 0
  DataFlow.worked = 0
  DataFlow:Touch()
  if DataFlow.dropped then
    -- batches were dropped while waiting: ask the guild again
    DataFlow.dropped = nil
    if HSQ.Sync then HSQ.Sync:SendDigest() end
  end
  HSQ:Fire("DATAFLOW_CHANGED")
end

local function stepApply()
  local item = queue[head]
  if not item then drained(); return true end
  queue[head] = nil
  head = head + 1
  DataFlow.worked = (DataFlow.worked or 0) + 1
  applied(HSQ.Sync:ApplyEntries(item[1], item[2], item[3]))
  if head > tail then drained(); return true end
  return false
end

local function applyGate()
  return DataFlow:Allowed("heavy") or head <= forceUpto
end

-- How far the queue is worked off since it was last empty (0..1).
local function applyProgress()
  local left, done = DataFlow:Pending(), DataFlow.worked or 0
  return (done + left) > 0 and done / (done + left) or 1
end

function DataFlow:StartApply()
  if self:Pending() == 0 then return end
  Work:Run("apply", stepApply, { gate = applyGate, progress = applyProgress })
end

local function hasLoot(list)
  for _, e in ipairs(list) do
    if type(e) == "table" and DataFlow.LOOT_KINDS[e.k] then return true end
  end
  return false
end

-- Is this batch a live record: small, with no summary riding along? On Light
-- every such batch, on Manual only one the loot rules read.
function DataFlow:Live(list, d)
  if d ~= nil or type(list) ~= "table" or #list == 0 or #list > self.LIVE_MAX then return false end
  local m = self:Mode()
  if m == "light" then return true end
  return m == "manual" and hasLoot(list)
end

-- One "LE" batch arrived (Sync checked the sender and noted what it covers).
-- Applied at once when allowed, nothing waits before it and this frame has
-- room (so on Automatic it is exactly as before); otherwise it joins the queue.
-- While heavy work waits, a live record is still taken in at once (the ledger
-- holds an entry that came before its chain's older ones until they arrive).
function DataFlow:Entries(list, d, sender)
  local Sync = HSQ.Sync
  if not self:Allowed("heavy") and self:Live(list, d) then
    local t0 = Work.Clock()
    applied(Sync:ApplyEntries(list, d, sender))
    Work:Spend(Work.Clock() - t0)
    self.stats.live = (self.stats.live or 0) + 1
    return
  end
  if self:Pending() == 0 and self:Allowed("heavy") and Work:Room() then
    local t0 = Work.Clock()
    applied(Sync:ApplyEntries(list, d, sender))
    Work:Spend(Work.Clock() - t0)
    self:Touch()
    return
  end
  if self:Pending() >= self.MAX_QUEUE then
    -- full: the oldest batch goes, and the guild is asked again once applying may run
    queue[head] = nil
    head = head + 1
    self.dropped = true
    self.stats.dropped = self.stats.dropped + 1
  end
  tail = tail + 1
  queue[tail] = { list, d, sender }
  self.stats.queued = self.stats.queued + 1
  self:StartApply()
end

---------------------------------------------------------------------------
-- Catching up, collecting, and the loot guard
---------------------------------------------------------------------------
-- Heavy work may run again (combat over, out of the instance, setting changed).
function DataFlow:CatchUp()
  if not self:Allowed("heavy") then return end
  self:StartApply()
  self:RunLater()
  Work:Kick()
end

-- Collect now: everything waiting, and a fresh look at what the guild holds.
-- opts = { onDone = fn(result) }. result = { added = new records, at = time }.
function DataFlow:Collect(opts)
  opts = opts or {}
  local c = self.collecting
  if c then
    if opts.onDone then c.waiters[#c.waiters + 1] = opts.onDone end
    return true
  end
  local _, entries = HSQ.Ledger:Stats()
  local now = GetTime()
  self.collecting = { at = now, quietAt = now, entries = entries, version = HSQ.Ledger.version,
    waiters = { opts.onDone } }
  self.result = nil
  HSQ:Fire("DATAFLOW_CHANGED")
  self:StartApply()
  -- my summary makes the guild send what I lack (one, however many were due)
  if HSQ.Sync and HSQ.DB:Guild() then self:Defer("summary", function() HSQ.Sync:SendDigest() end) end
  self:RunLater()
  if HSQ.Sync then HSQ.Sync:ArmPump(1) end
  C_Timer.After(1, function() DataFlow:CheckCollect() end)
  return true
end

function DataFlow:Collecting() return self.collecting ~= nil end

function DataFlow:CheckCollect()
  local c = self.collecting
  if not c then return end
  local now, Ledger = GetTime(), HSQ.Ledger
  local busy = self:Pending() > 0 or #order > 0 or (HSQ.Sync and HSQ.Sync:Wanted() > 0)
  if busy or Ledger.version ~= c.version then c.quietAt, c.version = now, Ledger.version end
  if (now - c.at >= self.MIN_COLLECT and now - c.quietAt >= self.QUIET) or now - c.at >= self.MAX_COLLECT then
    self:FinishCollect()
  else
    C_Timer.After(1, function() DataFlow:CheckCollect() end)
  end
end

function DataFlow:FinishCollect()
  local c = self.collecting
  if not c then return end
  local _, entries = HSQ.Ledger:Stats()
  self.collecting = nil
  self.result = { added = math.max(0, entries - c.entries), at = Util.Now() }
  self:Touch()
  HSQ:Fire("DATAFLOW_CHANGED")
  for _, fn in ipairs(c.waiters) do HSQ.SafeCall(fn, self.result) end
end

-- 0..1 while collecting (nil otherwise): the queue worked off, and the time a collect listens.
function DataFlow:Progress()
  local c = self.collecting
  if not c then return nil end
  local work = applyProgress()
  local time = math.min(1, (GetTime() - c.at) / self.MIN_COLLECT)
  return math.min(0.99, 0.5 * work + 0.5 * time)
end

-- Fairness guard: take in every waiting batch up to the last one that holds a
-- loot record, whatever the mode (earlier ones too, so the order stays).
-- True when something was waiting.
function DataFlow:CollectLoot()
  local last = 0
  for i = head, tail do
    if hasLoot(queue[i][1]) then last = i end
  end
  if last < head then return false end
  if last > forceUpto then forceUpto = last end
  self:StartApply()
  return true
end

-- Is this client's guild data possibly behind? (records waiting, chains wanted,
-- or a summary of mine not sent yet)
function DataFlow:Behind()
  if self:Pending() > 0 or deferred.summary or deferred.requests then return true end
  return HSQ.Sync ~= nil and HSQ.Sync:Wanted() > 0
end

-- Before this client starts a loot session: the loot records are taken in, and
-- when the data is still behind the loot master chooses. go() starts the session.
-- again: a collect just ran and the data is still behind (it ran out of time
-- with records outstanding). Loot never starts by itself then: the loot master
-- is told, and collects again or starts anyway.
function DataFlow:BeforeLoot(go, again)
  self:CollectLoot()
  if not self:Behind() then go(); return true end
  local id = "HSQ_DATA_BEHIND"
  StaticPopupDialogs[id] = {
    text = again and L["Collecting did not finish: your guild data is still behind. Warmarks and loot history may not be current yet."]
      or L["Your guild data is behind. Warmarks and loot history may not be current yet."],
    button1 = again and L["Collect again"] or L["Collect first"], button2 = L["Start anyway"],
    OnAccept = function() DataFlow:Collect({ onDone = function() DataFlow:BeforeLoot(go, true) end }) end,
    OnCancel = function(_, _, reason) if reason == "clicked" then go() end end,
    -- Escape closes the question and starts nothing (the game would otherwise
    -- run the second button, "Start anyway", with the reason "clicked")
    noCancelOnEscape = true,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  local dialog = StaticPopup_Show(id)
  local W = HSQ.Widgets
  if type(dialog) == "table" and W and W.ShowDim then W.ShowDim(dialog) end
  return false
end

---------------------------------------------------------------------------
-- Words for the screens
---------------------------------------------------------------------------
function DataFlow:LastText()
  local at = self:LastAt()
  if not at then return L["Not collected yet"] end
  local secs = Util.Now() - at
  if secs < 60 then return L["Last collected just now"] end
  local m = floor(secs / 60)
  if m < 60 then return Util.Plural(m, L["Last collected 1 minute ago"], L["Last collected %d minutes ago"]) end
  local h = floor(m / 60)
  if h < 24 then return Util.Plural(h, L["Last collected 1 hour ago"], L["Last collected %d hours ago"]) end
  return Util.Plural(floor(h / 24), L["Last collected 1 day ago"], L["Last collected %d days ago"])
end

-- The line under the Hub's title: what happened last, or what waits.
function DataFlow:StatusText()
  if self.collecting then return L["Collecting guild data"] end
  local r = self.result
  if r and Util.Now() - r.at < 60 then
    if r.added == 0 then return L["Nothing new"] end
    return Util.Plural(r.added, L["1 new record"], L["%d new records"])
  end
  local waiting = self:Pending()
  if waiting > 0 then return Util.Plural(waiting, L["1 batch of records waits"], L["%d batches of records wait"]) end
  return self:LastText()
end

-- Collect now can be pressed (and why not).
function DataFlow:CanCollect()
  if not HSQ.DB:Guild() then return false, L["You are not in a guild."] end
  if self.collecting then return false, L["Collecting guild data"] end
  return true
end

---------------------------------------------------------------------------
-- The gentle suggestion
---------------------------------------------------------------------------
function DataFlow:CheckCost()
  if self:Mode() ~= "auto" then self.hot = 0; return end
  local acct = HSQ.DB:Account()
  if not acct or acct.lightHinted then return end
  local _, _, ms = Meter.Total()
  if ms > self.SUGGEST_MS then self.hot = (self.hot or 0) + 1 else self.hot = 0 end
  if self.hot < self.SUGGEST_MINUTES then return end
  acct.lightHinted = true -- once per account, never again
  if HSQ.Notify then
    HSQ.Notify:Show({ title = L["Guild data"],
      text = L["Hearthsquare took a lot of time on this computer lately. Guild data: Light in Settings can help."],
      onClick = function() if HSQ.MainWindow then HSQ.MainWindow:Open("settings") end end })
  end
end

function DataFlow:OnEnable()
  self.loginAt = GetTime()
  local function catch() DataFlow:CatchUp() end
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", catch)
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", function() C_Timer.After(3, catch) end)
  C_Timer.After(self.LOGIN_QUIET + 1, catch)
  -- idle again after a while: whatever still waits goes on (one look every 10 s)
  C_Timer.NewTicker(10, function()
    if (DataFlow:Pending() > 0 or #order > 0) and DataFlow:Allowed("heavy") then catch() end
  end)
  self.hot = 0
  C_Timer.NewTicker(60, function() DataFlow:CheckCost() end)
end
