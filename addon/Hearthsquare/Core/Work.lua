-- Two small tools for doing work cheaply.
--
-- Work.Meter: what Hearthsquare cost in the last minute, per source. A source
-- is a short key: an addon message type ("LE", "GA") or a job ("sync",
-- "apply"). It counts messages received and sent and the milliseconds our own
-- handlers used, in sixty one-second slots that are reused, so counting one
-- message makes no new table (a source's slots are made once, when it is
-- first seen).
--
-- Work:Run: a long job cut into steps, run a few milliseconds per frame (a
-- frame is one value of GetTime()), so a slow computer never stalls on it.
-- A job can wait behind a gate (Core/DataFlow.lua decides when heavy work may
-- run) and says how far it got.
local _, HSQ = ...
local Work = HSQ:NewModule("Work")
local floor = math.floor

Work.BUDGET = 4 -- milliseconds of sliced work per frame

-- The game's millisecond clock (read at call time, so a test can replace it).
local function clock()
  local f = _G.debugprofilestop
  return f and f() or 0
end
Work.Clock = clock

---------------------------------------------------------------------------
-- The one-minute readout
---------------------------------------------------------------------------
local Meter = {}
Work.Meter = Meter
local sources = {} -- [key] = { at = {60}, recv = {60}, sent = {60}, ms = {60} }
local SLOTS = 60

local function source(key)
  local s = sources[key]
  if not s then
    s = { at = {}, recv = {}, sent = {}, ms = {} }
    for i = 1, SLOTS do s.at[i], s.recv[i], s.sent[i], s.ms[i] = -1, 0, 0, 0 end
    sources[key] = s
  end
  return s
end

-- The slot of the current second, emptied when it last held an older second.
local function slot(s)
  local sec = floor(GetTime())
  local i = sec % SLOTS + 1
  if s.at[i] ~= sec then s.at[i], s.recv[i], s.sent[i], s.ms[i] = sec, 0, 0, 0 end
  return i
end

function Meter.Received(key)
  local s = source(key)
  local i = slot(s)
  s.recv[i] = s.recv[i] + 1
end

function Meter.Sent(key)
  local s = source(key)
  local i = slot(s)
  s.sent[i] = s.sent[i] + 1
end

function Meter.Time(key, ms)
  if type(ms) ~= "number" or ms <= 0 then return end
  local s = source(key)
  local i = slot(s)
  s.ms[i] = s.ms[i] + ms
end

-- One source over the last minute: received, sent, milliseconds.
function Meter.Of(key)
  local s = sources[key]
  if not s then return 0, 0, 0 end
  local since = floor(GetTime()) - SLOTS
  local r, n, ms = 0, 0, 0
  for i = 1, SLOTS do
    if s.at[i] > since then r, n, ms = r + s.recv[i], n + s.sent[i], ms + s.ms[i] end
  end
  return r, n, ms
end

-- A side source (its key starts with "~") is read with Meter.Of only: the time
-- a feature's game events and tickers use (Core/Features.lua). It stays out
-- of the totals and the list, which are about messages and guild data.
local function side(key) return type(key) == "string" and key:byte(1) == 126 end

-- Every source together: received, sent, milliseconds.
function Meter.Total()
  local r, n, ms = 0, 0, 0
  for key in pairs(sources) do
    if not side(key) then
      local a, b, c = Meter.Of(key)
      r, n, ms = r + a, n + b, ms + c
    end
  end
  return r, n, ms
end

-- The sources over the last minute, the costliest first: { { key, recv, sent, ms } }.
-- (For the readout's tooltip, and for a cost per feature later.)
function Meter.List()
  local out = {}
  for key in pairs(sources) do
    local r, n, ms = Meter.Of(key)
    if not side(key) and (r + n > 0 or ms > 0) then out[#out + 1] = { key = key, recv = r, sent = n, ms = ms } end
  end
  table.sort(out, function(a, b)
    if a.ms ~= b.ms then return a.ms > b.ms end
    if a.recv + a.sent ~= b.recv + b.sent then return a.recv + a.sent > b.recv + b.sent end
    return a.key < b.key
  end)
  return out
end

-- Time a call and book it under `key`. Returns what fn returned (first value).
function Meter.Timed(key, fn, ...)
  local t0 = clock()
  local r = fn(...)
  Meter.Time(key, clock() - t0)
  return r
end

function Meter.Reset() sources = {} end

---------------------------------------------------------------------------
-- Sliced jobs
---------------------------------------------------------------------------
local jobs = {}        -- in the order they were started
local frameAt, frameUsed = nil, 0
local armed = false

-- Milliseconds of sliced work already done in this frame.
local function used()
  local now = GetTime()
  if now ~= frameAt then frameAt, frameUsed = now, 0 end
  return frameUsed
end

-- Is there room for more work in this frame?
function Work:Room(budget)
  return used() < (budget or self.BUDGET)
end

-- Book time spent on work done outside a job (it counts against this frame).
function Work:Spend(ms)
  used()
  if type(ms) == "number" and ms > 0 then frameUsed = frameUsed + ms end
end

local function arm()
  if armed then return end
  armed = true
  C_Timer.After(0, function()
    armed = false
    Work:Drive()
  end)
end

-- Run the jobs that may run, until this frame's budget is spent.
local driving = false
function Work:Drive()
  -- a step that starts or wakes a job lands here: the running loop picks it up
  if driving then arm(); return end
  driving = true
  local waiting = false
  local i = 1
  while i <= #jobs do
    local job = jobs[i]
    if job.dead then
      table.remove(jobs, i)
    elseif job.gate and not job.gate() then
      job.paused = true
      i = i + 1
    else
      job.paused = false
      local budget = job.budget or self.BUDGET
      local finished = false
      -- at least one step per frame, so every job moves on
      repeat
        local t0 = clock()
        local ok, done = pcall(job.step)
        local ms = clock() - t0
        frameUsed = used() + ms
        Meter.Time(job.key, ms)
        job.steps = job.steps + 1
        if not ok then
          HSQ:Debug("work failed:", job.key, done)
          done = true
        end
        if done then finished = true end
      until finished or (job.gate and not job.gate()) or frameUsed >= budget
      if finished then
        job.dead = true
        table.remove(jobs, i)
        if job.onDone then HSQ.SafeCall(job.onDone) end
      else
        waiting = true
        i = i + 1
      end
      if frameUsed >= budget then
        -- the rest waits for the next frame
        for j = i, #jobs do if not jobs[j].dead then waiting = true end end
        break
      end
    end
  end
  driving = false
  if waiting then arm() end
end

-- Start (or wake) a job. step() does one small piece and returns true when the
-- job is finished. opts = { gate = fn returning true while it may run,
-- budget = ms per frame, onDone = fn, progress = fn returning 0..1 }.
-- A job with the same key that is still running is woken, not started twice.
-- The first steps run at once when this frame has room.
function Work:Run(key, step, opts)
  opts = opts or {}
  local job = self:Get(key)
  if not job then
    job = { key = key, step = step, gate = opts.gate, budget = opts.budget, onDone = opts.onDone,
      progress = opts.progress, steps = 0 }
    jobs[#jobs + 1] = job
  end
  if self:Room(job.budget) then self:Drive() else arm() end
  return job
end

-- Wake every job (a gate may have opened).
function Work:Kick()
  if #jobs > 0 then arm() end
end

function Work:Get(key)
  for _, job in ipairs(jobs) do if job.key == key and not job.dead then return job end end
  return nil
end

function Work:Stop(key)
  local job = self:Get(key)
  if job then job.dead = true end
end

-- How far a job got (0..1), or nil when it is not running.
function Work:Progress(key)
  local job = self:Get(key)
  if not job then return nil end
  if job.progress then
    local ok, p = pcall(job.progress)
    if ok and type(p) == "number" then return math.max(0, math.min(1, p)) end
  end
  return 0
end

-- Jobs not finished: running and paused ones.
function Work:Count()
  local n = 0
  for _, job in ipairs(jobs) do if not job.dead then n = n + 1 end end
  return n
end
