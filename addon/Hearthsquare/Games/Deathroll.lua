-- Deathroll: the classic dice duel. The first player rolls from 1 to the
-- starting number, the next from 1 to whatever was just rolled, and whoever
-- rolls 1 loses. Rules only: no frames, no messages, nothing saved.
--
-- A state is { max, ceiling, turn = 1 | 2, rolls = { { p, v, of } }, over, loser }.
-- Players are seats: 1 rolls first, 2 second. The functions never change the
-- state they are given: Apply returns a new one.
local _, HSQ = ...
local Deathroll = {}
HSQ.Deathroll = Deathroll

Deathroll.id = "deathroll"
Deathroll.label = "Deathroll"
Deathroll.icon = "Interface\\Icons\\INV_Misc_Dice_01"
Deathroll.STARTS = { 100, 1000, 10000 } -- what the host may pick
Deathroll.DEFAULT = 1000
-- A roll is fixed by the sealed dice: the only choice a player has is when to roll.
Deathroll.deterministic = true
-- The computer rolls after a short pause; its roll comes from the sealed dice like any other.
Deathroll.cpuDelay = 1

local function whole(v)
  return type(v) == "number" and v == math.floor(v) and v == v and v > -math.huge and v < math.huge
end

-- The starting number a table may use (anything else becomes 1,000).
function Deathroll.CleanStart(max)
  for _, n in ipairs(Deathroll.STARTS) do
    if max == n then return n end
  end
  return Deathroll.DEFAULT
end

function Deathroll.Start(max)
  max = Deathroll.CleanStart(max)
  return { max = max, ceiling = max, turn = 1, rolls = {}, over = false }
end

-- May `player` (1 or 2) roll `value` now?
function Deathroll.Legal(state, player, value)
  if type(state) ~= "table" or state.over then return false end
  if player ~= state.turn then return false end
  return whole(value) and value >= 1 and value <= state.ceiling
end

-- The state after the player whose turn it is rolled `value`, or nil and why not.
function Deathroll.Apply(state, value)
  if type(state) ~= "table" or state.over then return nil, "over" end
  if not Deathroll.Legal(state, state.turn, value) then return nil, "range" end
  local rolls = {}
  for i, r in ipairs(state.rolls) do rolls[i] = r end
  rolls[#rolls + 1] = { p = state.turn, v = value, of = state.ceiling }
  local next = { max = state.max, ceiling = value, turn = state.turn, rolls = rolls, over = false }
  if value == 1 then
    next.over, next.loser = true, state.turn
  else
    next.turn = 3 - state.turn
  end
  return next
end

function Deathroll.Over(state)
  return type(state) == "table" and state.over == true
end

-- The seat that won (the one who did not roll 1), or nil while the game runs.
function Deathroll.Winner(state)
  if not Deathroll.Over(state) then return nil end
  return 3 - state.loser
end

---------------------------------------------------------------------------
-- What the Game Hall core calls (the same four functions for every game)
---------------------------------------------------------------------------
-- The options a table carries, cleaned: { n = starting number }.
function Deathroll.Options(opts)
  return { n = Deathroll.CleanStart(type(opts) == "table" and opts.n or nil) }
end

function Deathroll.Open(opts)
  return Deathroll.Start(type(opts) == "table" and opts.n or nil)
end

-- One move by `seat`. die(range) gives this move's sealed roll. `claimed` is
-- the value the other player says they rolled (nil for my own roll): it must
-- be exactly what the sealed dice give. Returns the new state and the value
-- to remember, or nil and why not.
function Deathroll.Step(state, seat, claimed, die)
  if type(state) ~= "table" or state.over then return nil, "over" end
  if seat ~= state.turn then return nil, "turn" end
  local value = die(state.ceiling)
  if claimed ~= nil and claimed ~= value then return nil, "forged" end
  local next, why = Deathroll.Apply(state, value)
  if not next then return nil, why end
  return next, value
end

-- over, winning seat, reason
function Deathroll.Result(state)
  if not Deathroll.Over(state) then return false end
  return true, Deathroll.Winner(state), "one"
end

if HSQ.Games and HSQ.Games.Register then HSQ.Games:Register(Deathroll) end
