-- Group loot rolls: the game's own Need, Greed and Pass rolls in a party or a
-- raid (docs/ROLLS-PLAN.md). The game keeps its cards and every click on them;
-- this file only follows what is rolled: the item of each roll, its clock, what
-- I chose, and what the others chose. UI/RollLine.lua draws it. It is not the
-- guild loot session (Loot/Session.lua) and shares nothing with it.
--
-- Rules this file keeps (the user, 2026-12-11: "it must not bug them out
-- because loot is important"):
--   * Nothing here can roll, and nothing of the game's own roll code is called
--     or changed. (Until 2.0.0 there was a window of our own that took the rolls
--     over; players did not like it, and it is gone since 2.0.1.)
--   * The core (a roll's item, its clock, my choice) is kept apart from the
--     extras (what the others chose, read from the loot history or the loot
--     chat). An error in an extra switches the extras off; an error in the core
--     ends the following for the session. The game's cards do not notice.
--   * A roll that still asks me leaves that state only through the game's own
--     events for its number (CANCEL_LOOT_ROLL, MAIN_SPEC_NEED_ROLL) or through
--     its own clock. What is known by an item's name alone (a line in chat, a
--     won item, the loot history) never answers for me and never ends such a
--     roll: with two of the same item up it may speak of the other one.
--
--   Rolls.open[id]        a roll: { id, name, link, itemId, icon, count, quality,
--                         bare, started, total, pending, pendingAt, askedAt, mine,
--                         myRoll, myRollSure, closed, closedAt, over, overAt,
--                         handle, doneAt, enc, key, lines, seats, counts, leader,
--                         tied, winner, allPassed, src }
--   Rolls.order           the ids, oldest first
--   Rolls:Watch(on)       follow the game's rolls, or stop
--   Rolls:Watched()       the followed rolls, oldest first
--   Rolls:TimeLeft(roll)  seconds left on its clock
--   Rolls:Phase(roll)     "ask" (I can still choose), "wait" (the others), "over"
-- Events: ROLLS_NEW (roll), ROLLS_CHANGED, ROLLS_MYROLL (roll),
-- ROLLS_FIGHT (inFight), ROLLS_UNWATCHED.
local _, HSQ = ...
local Rolls = HSQ:NewModule("Rolls")
local Util = HSQ.Util

Rolls.RESULT_TIME = 8   -- seconds a finished roll stays on screen
Rolls.GRACE = 5         -- seconds after the clock's end before a roll with no result is closed
Rolls.PENDING = 3       -- seconds a click waits for the game's answer before it is forgotten
Rolls.DONE_WAIT = 2     -- seconds the result may take to arrive once the game says all rolls are made
Rolls.DEFAULT_TIME = 60 -- a roll's time when the game gives none
Rolls.PARTY_MAX = 5     -- more people than this: counts instead of names
Rolls.TICK = 0.25

-- What the game calls each choice (RollOnLoot's second value).
local WHAT = { [0] = "pass", [1] = "need", [2] = "greed", [4] = "transmog" }

Rolls.open, Rolls.order = {}, {}
Rolls.watching = false -- the game's own rolls are followed (Rolls:Watch)
-- Drops of the loot history, as "encounter:key": `loose` ones were taken from a
-- roll they could not belong to, `spent` ones belonged to a roll that is gone.
Rolls.loose, Rolls.spent = {}, {}

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
-- A value of the wanted type that the game did not hide, or nil.
local function plain(v, kind)
  if v == nil or Util.IsSecret(v) or type(v) ~= kind then return nil end
  return v
end

-- A yes or no from the game; `default` when it is hidden or missing.
local function flag(v, default)
  if v == nil or Util.IsSecret(v) then return default end
  return v and true or false
end

local function report(err)
  local h = type(_G.geterrorhandler) == "function" and _G.geterrorhandler()
  if type(h) == "function" then pcall(h, err) end
end

-- In a fight? The fight's own events first (the game still says "not locked"
-- for a moment while a fight starts), then the addon's one answer for every
-- pop-up (UI/Notify.lua), then the game's.
local function inFight()
  if Rolls.fighting then return true end
  local N = HSQ.Notify
  if N and type(N.InCombat) == "function" then return N.InCombat() and true or false end
  return type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() and true or false
end
Rolls.InFight = inFight

local function inRaid()
  return type(_G.IsInRaid) == "function" and _G.IsInRaid() and true or false
end

local function itemIdOf(link)
  if not link then return nil end
  local Items = HSQ.Items
  local id = Items and Items.IdFromLink and Items.IdFromLink(link)
  return type(id) == "number" and id or nil
end

local function me() return Util.UnitName("player") end

-- The extras: one error switches them off for the session, the names stay.
local function extra(fn, ...)
  if Rolls.noExtras then return end
  local ok, err = pcall(fn, ...)
  if not ok then
    Rolls.noExtras = true
    report(err)
  end
end

-- The core: one error ends the following for the session. The game's own cards
-- do all the work, so there is nothing to give back and nothing to say.
local function core(fn)
  return function(...)
    if Rolls.noWatch then return end
    local ok, err = pcall(fn, ...)
    if ok then return end
    Rolls.noWatch = true
    Rolls:Watch(false)
    report(err)
  end
end

---------------------------------------------------------------------------
-- Follow the game's own rolls, or stop
---------------------------------------------------------------------------
function Rolls:Watch(on)
  on = on and not self.noWatch and true or false
  if on == self.watching then return on end
  self.watching = on
  if on then
    if self.entered then self:Sync() end
    return true
  end
  self.open, self.order, self.loose = {}, {}, {}
  self:StopTicker()
  HSQ:Fire("ROLLS_UNWATCHED")
  return false
end

function Rolls:Watched()
  local out = {}
  for _, id in ipairs(self.order) do
    out[#out + 1] = self.open[id]
  end
  return out
end

---------------------------------------------------------------------------
-- A roll
---------------------------------------------------------------------------
local function gameLeft(id)
  local fn = _G.GetLootRollTimeLeft
  if type(fn) ~= "function" then return nil end
  local ok, ms = pcall(fn, id)
  ms = ok and plain(ms, "number") or nil
  return ms and ms > 0 and ms / 1000 or nil
end

local function gameTotal(id)
  local C = _G.C_Loot
  if type(C) ~= "table" or type(C.GetLootRollDuration) ~= "function" then return nil end
  local ok, ms = pcall(C.GetLootRollDuration, id)
  ms = ok and plain(ms, "number") or nil
  return ms and ms > 0 and ms / 1000 or nil
end

-- Fill a roll from the game. False when the game knows no such roll.
local function readItem(roll)
  local fn = _G.GetLootRollItemInfo
  if type(fn) ~= "function" then return false end
  local ok, texture, name, qty, quality = pcall(fn, roll.id)
  if not ok or name == nil then return false end
  local linkFn = _G.GetLootRollItemLink
  local okL, link = false, nil
  if type(linkFn) == "function" then okL, link = pcall(linkFn, roll.id) end
  roll.link = okL and plain(link, "string") or nil
  roll.itemId = itemIdOf(roll.link)
  roll.name = plain(name, "string") or (roll.link and roll.link:match("%[(.-)%]")) or nil
  roll.icon = plain(texture, "number") or plain(texture, "string")
  roll.count = plain(qty, "number") or 1
  roll.quality = plain(quality, "number")
  return true
end

local function emptyCounts() return { need = 0, greed = 0, pass = 0, transmog = 0, wait = 0 } end

local function count(lines)
  local c = emptyCounts()
  for _, line in ipairs(lines) do c[line.state] = (c[line.state] or 0) + 1 end
  return c
end

-- Without the loot history: the party as lines that wait. In a raid nobody
-- can say from here who may roll, so a raid starts empty.
local function partyLines()
  local lines = {}
  if inRaid() then return lines end
  local function add(unit, mine)
    local name = Util.UnitName(unit)
    if not name then return end
    local class
    if type(_G.UnitClass) == "function" then
      local ok, _, file = pcall(_G.UnitClass, unit)
      class = ok and plain(file, "string") or nil
    end
    lines[#lines + 1] = { name = name, class = class, me = mine, state = "wait" }
  end
  add("player", true)
  for i = 1, 4 do add("party" .. i, false) end
  return lines
end

function Rolls:TimeLeft(roll)
  return math.max(0, roll.started + roll.total - GetTime())
end

function Rolls:Phase(roll)
  if roll.over then return "over" end
  if roll.mine or roll.closed then return "wait" end
  return "ask"
end

function Rolls:StartTicker()
  if self.ticker or not (_G.C_Timer and _G.C_Timer.NewTicker) then return end
  self.ticker = _G.C_Timer.NewTicker(Rolls.TICK, core(function() Rolls:Tick() end))
end

function Rolls:StopTicker()
  if self.ticker then self.ticker:Cancel(); self.ticker = nil end
end

-- A new roll.
function Rolls:Add(id, rollTime)
  id = plain(id, "number")
  if not id then return nil end
  if self.open[id] then return self.open[id] end
  local roll = { id = id }
  if not readItem(roll) then
    -- the game does not know the item yet: Tick fills it in as soon as it does
    roll.bare, roll.count = true, 1
  end
  local total = plain(rollTime, "number")
  total = total and total > 0 and total / 1000 or gameTotal(id)
  local left = gameLeft(id)
  total = total or left or Rolls.DEFAULT_TIME
  if not left or left > total then left = total end
  roll.total, roll.started = total, GetTime() - (total - left)
  roll.lines = partyLines()
  roll.counts = count(roll.lines)
  roll.src = "party"
  -- who stands where on the line under the card: it never changes while the roll runs
  roll.seats = {}
  for i, line in ipairs(roll.lines) do roll.seats[i] = { name = line.name, class = line.class, me = line.me } end
  self.open[id] = roll
  self.order[#self.order + 1] = id
  self:StartTicker()
  HSQ:Fire("ROLLS_NEW", roll)
  return roll
end

local function dropKey(enc, key) return enc .. ":" .. key end

local function remove(self, id)
  local roll = self.open[id]
  -- its drop in the loot history is never given to a later roll of the same item
  if roll and roll.key then self.spent[dropKey(roll.enc, roll.key)] = true end
  self.open[id] = nil
  for i = #self.order, 1, -1 do
    if self.order[i] == id then table.remove(self.order, i) end
  end
end

-- The rolls the game holds that are not followed yet (after a loading screen, or
-- when the following begins in the middle of a roll).
function Rolls:Sync()
  if not self.watching then return end
  local fn = _G.GetActiveLootRollIDs
  local ok, ids = false, nil
  if type(fn) == "function" then ok, ids = pcall(fn) end
  if not ok or type(ids) ~= "table" then return end
  for _, id in ipairs(ids) do
    id = plain(id, "number")
    if not self.watching then return end -- (an error on screen ended the following)
    if id and not self.open[id] then self:Add(id) end
  end
end

-- A roll that still asks me (see the rules at the top): nothing that is known
-- by an item's name alone may answer for me there, or end it.
local function asks(roll) return Rolls:Phase(roll) == "ask" end

-- The roll is decided (or its time is long over): the result stays a moment.
-- A roll that still asks me ends only by its own clock (`byClock`). True when
-- the roll ended here.
function Rolls:Finish(roll, byClock)
  if roll.over then return false end
  if not byClock and asks(roll) then return false end
  roll.over, roll.overAt = true, GetTime()
  roll.pending = nil
  return true
end

function Rolls:Tick()
  local now = GetTime()
  local changed = false
  for i = #self.order, 1, -1 do
    local roll = self.open[self.order[i]]
    if roll.over then
      if now - roll.overAt >= Rolls.RESULT_TIME then remove(self, roll.id); changed = true end
    else
      if roll.bare and readItem(roll) then roll.bare = nil; changed = true end
      if roll.pending and now - (roll.pendingAt or now) >= Rolls.PENDING then roll.pending = nil; changed = true end
      if now >= roll.started + roll.total + Rolls.GRACE then
        self:Finish(roll, true)
        changed = true
      elseif roll.doneAt and now - roll.doneAt >= Rolls.DONE_WAIT and self:Finish(roll) then
        changed = true
      end
    end
  end
  self:Sync()
  if #self.order == 0 then
    self:StopTicker()
    self.loose = {}
  end
  if changed then HSQ:Fire("ROLLS_CHANGED") end
end

-- All rolls gone at once (the game cancelled them).
function Rolls:Clear()
  for _, id in ipairs(self.order) do
    local roll = self.open[id]
    if roll.key then self.spent[dropKey(roll.enc, roll.key)] = true end
  end
  self.open, self.order, self.loose = {}, {}, {}
  self:StopTicker()
  HSQ:Fire("ROLLS_CHANGED")
end

---------------------------------------------------------------------------
-- My choice
---------------------------------------------------------------------------
local function setMine(roll, what)
  if not what or what == "wait" or roll.mine == what then return false end
  roll.mine, roll.pending = what, nil
  for _, line in ipairs(roll.src ~= "history" and roll.lines or {}) do
    if line.me then line.state = what end
  end
  if roll.src ~= "history" then roll.counts = count(roll.lines) end
  return true
end

-- My choice as told by an item's name alone (a line in chat, the loot
-- history): it counts only for a roll the game has already closed for me.
local function softMine(roll, what)
  if not roll.closed or roll.mine then return false end
  return setMine(roll, what)
end

-- A choice the game was handed (its own card's button, its "this binds to you"
-- question, or anything else): it counts once the game closes the roll for me.
-- This runs after the game's function, so the game's answer may be here already.
-- `asking`: the function was RollOnLoot, which the game may answer with its
-- question; ConfirmLootRoll is the yes to it.
local function noteChoice(id, code, asking)
  id = plain(id, "number")
  local roll = Rolls.open[id or false]
  local what = WHAT[plain(code, "number") or false]
  if not roll or not what or roll.mine or roll.over then return end
  local now = GetTime()
  if roll.closed then
    -- closed inside this very call, before the note: the choice is this one
    if roll.closedAt == now then
      setMine(roll, what)
      HSQ:Fire("ROLLS_CHANGED")
    end
    return
  end
  if asking and roll.askedAt == now then return end -- the game asked "this binds" inside this call: no choice yet
  roll.pending, roll.pendingAt = what, now
  HSQ:Fire("ROLLS_CHANGED")
end

-- sure: the number came from the game's own event for this roll's number; one
-- read from the loot history or from chat never replaces it.
local function setMyRoll(roll, n, sure)
  n = plain(n, "number")
  if not n then return end
  if sure then roll.myRollSure = true elseif roll.myRollSure then return end
  if roll.myRoll == n then return end
  roll.myRoll = n
  for _, line in ipairs(roll.src ~= "history" and roll.lines or {}) do
    if line.me then line.roll = n end
  end
  HSQ:Fire("ROLLS_MYROLL", roll)
end

---------------------------------------------------------------------------
-- What the others chose: the game's loot history
---------------------------------------------------------------------------
local STATE_KEYS = {
  { "NeedMainSpec", 0, "need" }, { "NeedOffSpec", 1, "need" }, { "Transmog", 2, "transmog" },
  { "Greed", 3, "greed" }, { "NoRoll", 4, "wait" }, { "Pass", 5, "pass" },
}
local function stateOf(v)
  v = plain(v, "number")
  if not v then return nil end
  local E = type(_G.Enum) == "table" and _G.Enum.EncounterLootDropRollState
  for _, k in ipairs(STATE_KEYS) do
    local value = type(E) == "table" and plain(E[k[1]], "number") or k[2]
    if v == value then return k[3] end
  end
  return nil
end

local function person(info)
  if type(info) ~= "table" then return nil end
  local state = stateOf(info.state)
  if not state then return nil end
  return {
    name = Util.FullName(info.playerName), class = plain(info.playerClass, "string"),
    me = flag(info.isSelf, false), state = state, roll = plain(info.roll, "number"),
    win = flag(info.isWinner, false),
  }
end

-- What a drop says I chose ("need", "greed", "pass", "transmog"; nil while I
-- have not chosen), and my roll's number when it tells one.
local function myPart(info)
  local mine, myRoll
  for _, r in ipairs(type(info.rollInfos) == "table" and info.rollInfos or {}) do
    if type(r) == "table" and flag(r.isSelf, false) then
      local state = stateOf(r.state)
      if state and state ~= "wait" then mine = state end
      myRoll = plain(r.roll, "number")
    end
  end
  if not mine then
    local state = stateOf(info.playerRollState)
    if state and state ~= "wait" then mine = state end
  end
  return mine, myRoll
end

local function decided(info) return info.winner ~= nil or flag(info.allPassed, false) end

-- A drop is taken from a roll it cannot belong to. The roll shows the party
-- again, with what the roll itself knows of me.
local function unbind(roll)
  Rolls.loose[dropKey(roll.enc, roll.key)] = true
  Rolls.unbound = true
  roll.enc, roll.key = nil, nil
  roll.lines = partyLines()
  for _, line in ipairs(roll.lines) do
    if line.me then line.state, line.roll = roll.mine or "wait", roll.myRoll end
  end
  roll.counts, roll.src = count(roll.lines), "party"
  roll.leader, roll.tied, roll.winner, roll.allPassed = nil, false, nil, false
end

-- Among the rolls that have no drop yet: the one a drop of the history fits
-- best, by my own choice and not by age (two of the same item may be up).
local function homeFor(link, mine, myRoll, isDecided)
  local itemId = itemIdOf(link)
  local best, bestScore
  for _, id in ipairs(Rolls.order) do
    local roll = Rolls.open[id]
    if not roll.key and not roll.over then
      local exact = roll.link == link
      if exact or (itemId and roll.itemId == itemId) then
        local score
        if mine then
          -- I chose on this drop: a roll I chose the same on, then one my click
          -- for that choice is on its way to, then one the game closed for me
          -- without a choice known. Never one that simply still asks me.
          if roll.mine == mine then
            score = (myRoll and roll.myRoll == myRoll) and 4 or 3
          elseif not roll.mine and roll.pending == mine then
            score = 2
          elseif not roll.mine and roll.closed then
            score = 1
          end
        elseif isDecided then
          if not asks(roll) then score = 1 end
        else
          -- I have not chosen on this drop: a roll that still asks me first
          score = asks(roll) and 2 or 1
        end
        if score then
          score = score + (exact and 10 or 0)
          if not bestScore or score > bestScore then best, bestScore = roll, score end
        end
      end
    end
  end
  return best
end

-- The open roll a dropped item of the history belongs to.
--   * A drop that is bound to a roll stays with it, unless it cannot be that
--     roll's: it is decided, or says I chose, while the roll still asks me (and
--     no click of mine for that choice is on its way); or it says another
--     choice than mine and another roll fits it. Then it is taken from the roll.
--   * A drop that is already decided when it is first seen is an older one: it
--     is never taken. Nor is the drop of a roll that is gone.
function Rolls:RollOfDrop(enc, key, info)
  local k = dropKey(enc, key)
  local link = plain(info.itemHyperlink, "string")
  local mine, myRoll = myPart(info)
  local isDecided = decided(info)
  for _, id in ipairs(self.order) do
    local roll = self.open[id]
    if roll.enc == enc and roll.key == key then
      if roll.over then return roll end
      if asks(roll) then
        if not (isDecided or (mine ~= nil and roll.pending ~= mine)) then return roll end
      elseif not (mine and roll.mine and roll.mine ~= mine) then
        return roll
      elseif not (link and homeFor(link, mine, myRoll, isDecided)) then
        return roll
      end
      unbind(roll)
      break
    end
  end
  if self.spent[k] or not link then return nil end
  if isDecided and not self.loose[k] then return nil end
  local roll = homeFor(link, mine, myRoll, isDecided)
  if roll then
    roll.enc, roll.key = enc, key
    self.loose[k] = nil
  end
  return roll
end

function Rolls:ApplyHistory(roll, info)
  local lines, mine, myRoll = {}, nil, nil
  for _, r in ipairs(type(info.rollInfos) == "table" and info.rollInfos or {}) do
    local line = person(r)
    if line then
      lines[#lines + 1] = line
      if line.me then
        if line.state ~= "wait" then mine = line.state end
        myRoll = line.roll
        -- what the roll itself knows of me is newer than a history that lags
        if line.state == "wait" and roll.mine then line.state = roll.mine end
        if not line.roll then line.roll = roll.myRoll end
      end
    end
  end
  roll.lines, roll.counts, roll.src = lines, count(lines), "history"
  roll.leader = person(info.currentLeader)
  roll.tied = flag(info.isTied, false)
  if not mine then
    mine = stateOf(info.playerRollState)
    if mine == "wait" then mine = nil end
  end
  -- (the rules at the top) the history never answers for me and never ends a
  -- roll that still asks me
  if not asks(roll) then
    softMine(roll, mine)
    setMyRoll(roll, myRoll)
    roll.winner = person(info.winner)
    roll.allPassed = flag(info.allPassed, false)
    if roll.winner or roll.allPassed then self:Finish(roll) end
  end
  HSQ:Fire("ROLLS_CHANGED")
end

local onEncounter
local scanning = false

local function onDrop(enc, key, info)
  enc, key = plain(enc, "number"), plain(key, "number")
  if not enc or not key or #Rolls.order == 0 then return end
  if not info then
    local H = _G.C_LootHistory
    if type(H) ~= "table" or type(H.GetSortedInfoForDrop) ~= "function" then return end
    local ok, got = pcall(H.GetSortedInfoForDrop, enc, key)
    info = ok and got or nil
  end
  if type(info) ~= "table" then return end
  local roll = Rolls:RollOfDrop(enc, key, info)
  if roll then Rolls:ApplyHistory(roll, info) end
  if Rolls.unbound and not scanning then
    -- a drop was taken from a roll: every drop of that fight looks for its
    -- roll again (twice at most: the second time for what the first set free)
    scanning = true
    local ok, err
    for _ = 1, 2 do
      Rolls.unbound = nil
      ok, err = pcall(onEncounter, enc)
      if not ok or not Rolls.unbound then break end
    end
    scanning, Rolls.unbound = false, nil
    HSQ:Fire("ROLLS_CHANGED")
    if not ok then error(err, 0) end
  end
end

function onEncounter(enc)
  enc = plain(enc, "number")
  local H = _G.C_LootHistory
  if not enc or #Rolls.order == 0 or type(H) ~= "table" or type(H.GetSortedDropsForEncounter) ~= "function" then return end
  local ok, drops = pcall(H.GetSortedDropsForEncounter, enc)
  if not ok or type(drops) ~= "table" then return end
  for _, info in ipairs(drops) do
    if type(info) == "table" then onDrop(enc, info.lootListKey, info) end
  end
end

---------------------------------------------------------------------------
-- What the others chose: the game's loot lines in chat (when the history has
-- nothing for an item)
---------------------------------------------------------------------------
-- A Lua pattern from one of the game's texts ("%s has selected Need for: %s"),
-- which value of the text each capture is ("%2$s ... %1$s" in other languages),
-- and what each value is: "s" words, "d" a number, "h" the number inside the
-- text's own loot history link (not a roll).
local function patternOf(text)
  text = plain(text, "string")
  if not text then return nil end
  text = text:gsub("(lootHistory:%%%d*%$?)d", "%1h")
  local order, kinds, n = {}, {}, 0
  local p = text:gsub("%%(%d*)%$?([sdh])", function(pos, kind)
    n = n + 1
    order[n] = tonumber(pos) or n
    kinds[order[n]] = kind
    return kind == "s" and "\2" or "\1"
  end)
  if n == 0 then return nil end
  p = p:gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%0")
  p = p:gsub("\1", "(%%d+)"):gsub("\2", "(.+)")
  return "^" .. p .. "$", order, kinds
end
Rolls.PatternOf = patternOf

-- The game's texts, the more exact ones first (in English "Everyone passed
-- on: %s" also fits "%s passed on: %s"). Which value is the item, the player
-- and the roll is read from the values themselves (onChat), so a text that
-- orders them another way, or carries a loot history link, reads the same.
local CHAT = {
  { key = "LOOT_ROLL_ALL_PASSED", kind = "allpass" },
  { key = "LOOT_ROLL_NEED_SELF", kind = "pick", state = "need", self = true },
  { key = "LOOT_ROLL_GREED_SELF", kind = "pick", state = "greed", self = true },
  { key = "LOOT_ROLL_PASSED_SELF_AUTO", kind = "pick", state = "pass", self = true },
  { key = "LOOT_ROLL_PASSED_SELF", kind = "pick", state = "pass", self = true },
  { key = "LOOT_ROLL_PASSED_AUTO", kind = "pick", state = "pass" },
  { key = "LOOT_ROLL_PASSED_AUTO_FEMALE", kind = "pick", state = "pass" },
  { key = "LOOT_ROLL_NEED", kind = "pick", state = "need" },
  { key = "LOOT_ROLL_GREED", kind = "pick", state = "greed" },
  { key = "LOOT_ROLL_PASSED", kind = "pick", state = "pass" },
  { key = "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", kind = "rolled", state = "need" },
  { key = "LOOT_ROLL_ROLLED_NEED", kind = "rolled", state = "need" },
  { key = "LOOT_ROLL_ROLLED_GREED", kind = "rolled", state = "greed" },
  { key = "LOOT_ROLL_YOU_WON", kind = "won", self = true },
  { key = "LOOT_ROLL_WON", kind = "won" },
}
local chatPatterns
local function patterns()
  if chatPatterns then return chatPatterns end
  local out = {}
  for _, spec in ipairs(CHAT) do
    local p, order, kinds = patternOf(_G[spec.key])
    if p then out[#out + 1] = { spec = spec, pattern = p, order = order, kinds = kinds } end
  end
  chatPatterns = out
  return out
end
function Rolls.ForgetPatterns() chatPatterns = nil end -- tests set the game's texts

local function lineOf(roll, name, mine)
  for _, line in ipairs(roll.lines) do
    if (mine and line.me) or (not mine and name and line.name == name) then return line end
  end
  local line = { name = name, me = mine and true or false, state = "wait" }
  roll.lines[#roll.lines + 1] = line
  return line
end

-- The open roll a text with an item link in it speaks of. Only a roll where
-- `fits` holds: a line is never given to a roll it cannot be about. Among
-- those, one with exactly that link before one of that item, one where
-- `prefer` holds before the others, and the oldest first.
local function rollOfLink(text, fits, prefer)
  local itemId = itemIdOf(text)
  local best, bestScore
  for _, id in ipairs(Rolls.order) do
    local roll = Rolls.open[id]
    if not roll.over then
      local exact = roll.link ~= nil and text:find(roll.link, 1, true) ~= nil
      if (exact or (itemId and roll.itemId == itemId)) and (not fits or fits(roll)) then
        local score = (exact and 2 or 0) + ((prefer and prefer(roll)) and 1 or 0)
        if not bestScore or score > bestScore then best, bestScore = roll, score end
      end
    end
  end
  return best
end

local function onChat(text)
  if #Rolls.order == 0 then return end
  text = plain(text, "string")
  if not text then return end
  for _, p in ipairs(patterns()) do
    local caps = { text:match(p.pattern) }
    if caps[1] then
      -- the values in the text's own order: the item is the one with an item
      -- link in it, the player the other words, the roll the number
      local vals = {}
      for i, pos in ipairs(p.order) do vals[#vals + 1] = { pos = pos, v = caps[i], kind = p.kinds[pos] } end
      table.sort(vals, function(a, b) return a.pos < b.pos end)
      local link, who, n
      for _, a in ipairs(vals) do
        if a.kind == "s" then
          if not link and a.v:find("|Hitem:", 1, true) then link = a.v
          elseif not who then who = a.v end
        elseif a.kind == "d" then
          n = n or tonumber(a.v)
        end
      end
      local spec = p.spec
      local mine = spec.self == true
      who = (not mine and who) and Util.FullName(who) or nil
      if not mine and who and who == me() then mine = true end
      if not link or (not mine and not who and spec.kind ~= "allpass") then return end
      -- the line of the player the text names, in one roll
      local function hers(r)
        for _, line in ipairs(r.lines) do
          if (mine and line.me) or (not mine and line.name == who) then return line end
        end
      end
      -- The loot history knows better: a roll it covers takes nothing from
      -- chat. And (the rules at the top) a line about me or about a result is
      -- never given to a roll that still asks me.
      local roll
      if spec.kind == "pick" and mine then
        roll = rollOfLink(link, function(r) return r.src ~= "history" and r.closed and not r.mine end)
      elseif spec.kind == "pick" then
        roll = rollOfLink(link, function(r) return r.src ~= "history" end, function(r)
          local line = hers(r)
          return not line or line.state == "wait"
        end)
      elseif spec.kind == "rolled" then
        roll = rollOfLink(link, function(r)
          if r.src == "history" then return false end
          return not mine or (not asks(r) and (r.mine == nil or r.mine == spec.state))
        end, function(r)
          local line = hers(r)
          return not line or (not line.roll and (line.state == "wait" or line.state == spec.state))
        end)
      else
        roll = rollOfLink(link, function(r)
          if r.src == "history" or asks(r) or r.winner or r.allPassed then return false end
          if spec.kind == "allpass" then return r.mine == nil or r.mine == "pass" end
          return not mine or r.mine ~= "pass"
        end, function(r)
          if spec.kind == "allpass" then return r.mine == "pass" end
          local line = hers(r)
          return line ~= nil and line.state ~= "wait" and line.state ~= "pass"
        end)
      end
      if not roll then return end
      if spec.kind == "pick" or spec.kind == "rolled" then
        local line = lineOf(roll, who, mine)
        line.state = spec.state
        if spec.kind == "rolled" then line.roll = n end
        roll.counts = count(roll.lines)
        if mine then
          softMine(roll, spec.state)
          if line.roll then setMyRoll(roll, line.roll) end
        end
      elseif spec.kind == "won" then
        local line = lineOf(roll, who, mine)
        line.win = true
        roll.winner = line
        Rolls:Finish(roll)
      elseif spec.kind == "allpass" then
        roll.allPassed = true
        Rolls:Finish(roll)
      end
      HSQ:Fire("ROLLS_CHANGED")
      return
    end
  end
end

---------------------------------------------------------------------------
-- The game's events
---------------------------------------------------------------------------
function Rolls:OnEnable()
  HSQ:OnWoW("START_LOOT_ROLL", core(function(id, rollTime, handle)
    if not Rolls.watching then return end
    local roll = Rolls:Add(id, rollTime)
    if roll then roll.handle = plain(handle, "number") end
  end))
  -- a loading screen is over: rolls may wait that nobody told of
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", core(function()
    Rolls.entered = true
    if _G.C_Timer and _G.C_Timer.After then
      _G.C_Timer.After(0, core(function() Rolls:Sync() end))
      _G.C_Timer.After(1, core(function() Rolls:Sync() end))
    end
  end))
  -- every roll on one enemy's loot is made: the results follow at once, so a
  -- roll does not wait for its clock
  HSQ:OnWoW("LOOT_ROLLS_COMPLETE", function(handle)
    extra(function()
      handle = plain(handle, "number")
      if not handle then return end
      for _, id in ipairs(Rolls.order) do
        local roll = Rolls.open[id]
        if roll.handle == handle and not roll.over and not roll.doneAt then roll.doneAt = GetTime() end
      end
    end)
  end)
  -- the game closes the roll for me: I chose, or its time ran out
  HSQ:OnWoW("CANCEL_LOOT_ROLL", core(function(id)
    local roll = Rolls.open[plain(id, "number") or false]
    if not roll or roll.closed then return end
    roll.closed, roll.closedAt = true, GetTime()
    if roll.pending then setMine(roll, roll.pending) end
    HSQ:Fire("ROLLS_CHANGED")
  end))
  HSQ:OnWoW("CANCEL_ALL_LOOT_ROLLS", core(function() Rolls:Clear() end))
  -- the game's "this will bind to you" question is up: my click is not a
  -- choice yet
  HSQ:OnWoW("CONFIRM_LOOT_ROLL", core(function(id)
    local roll = Rolls.open[plain(id, "number") or false]
    if not roll then return end
    roll.askedAt = GetTime()
    if not roll.pending then return end
    roll.pending = nil
    HSQ:Fire("ROLLS_CHANGED")
  end))
  -- my Need roll: the game tells my number at once
  HSQ:OnWoW("MAIN_SPEC_NEED_ROLL", core(function(id, n)
    local roll = Rolls.open[plain(id, "number") or false]
    if not roll then return end
    setMine(roll, "need")
    setMyRoll(roll, n, true)
    HSQ:Fire("ROLLS_CHANGED")
  end))
  -- I won an item: only a roll I rolled on can be the one, never one that still asks me
  HSQ:OnWoW("LOOT_ITEM_ROLL_WON", function(link, _, _, n)
    extra(function()
      link, n = plain(link, "string"), plain(n, "number")
      local roll = link and rollOfLink(link, function(r)
        return not asks(r) and not r.winner and not r.allPassed and r.mine ~= "pass"
      end, function(r)
        return r.mine ~= nil and (not n or not r.myRoll or r.myRoll == n)
      end)
      if not roll then return end
      local line = lineOf(roll, me(), true)
      line.win, line.roll = true, n or line.roll
      roll.winner = line
      Rolls:Finish(roll)
      HSQ:Fire("ROLLS_CHANGED")
    end)
  end)
  HSQ:OnWoW("LOOT_HISTORY_UPDATE_DROP", function(enc, key) extra(onDrop, enc, key) end)
  HSQ:OnWoW("LOOT_HISTORY_UPDATE_ENCOUNTER", function(enc) extra(onEncounter, enc) end)
  HSQ:OnWoW("CHAT_MSG_LOOT", function(text) extra(onChat, text) end)
  HSQ:OnWoW("PLAYER_REGEN_DISABLED", function()
    Rolls.fighting = true
    HSQ:Fire("ROLLS_FIGHT", true)
  end)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function()
    Rolls.fighting = false
    HSQ:Fire("ROLLS_FIGHT", false)
  end)
  -- a choice handed to the game from anywhere (a post-hook: it changes nothing of the game's)
  if type(_G.hooksecurefunc) == "function" then
    for _, name in ipairs({ "RollOnLoot", "ConfirmLootRoll" }) do
      if type(_G[name]) == "function" then
        pcall(_G.hooksecurefunc, name, function(id, code) extra(noteChoice, id, code, name == "RollOnLoot") end)
      end
    end
  end
end
