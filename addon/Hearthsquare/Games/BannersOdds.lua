-- The odds of Banners over Azeroth: how likely it is that a number of attackers takes a
-- land when they fight on until it falls or none of them is left. Worked out exactly from
-- the rules of the dice (up to three against up to two, or three in a city; the highest
-- are compared, then the next; a tie goes to the defender), not by trying.
--   HSQ.BannersOdds.Chance(attackers, defenders, city)   0 to 1
--   HSQ.BannersOdds.Percent(attackers, defenders, city)  1 to 99, for the screen
local _, HSQ = ...
local Odds = {}
HSQ.BannersOdds = Odds

local MOST = 120 -- larger armies are counted down to this, in the same proportion

-- Every way n dice can fall, highest first, and how often.
local throws = {}
local function faces(n)
  if throws[n] then return throws[n] end
  local out = {}
  for a = 1, 6 do
    if n == 1 then out[#out + 1] = { 1, a }
    else
      for b = 1, a do
        if n == 2 then out[#out + 1] = { a == b and 1 or 2, a, b }
        else for c = 1, b do out[#out + 1] = { (a == b and b == c) and 1 or (a == b or b == c) and 3 or 6, a, b, c } end end
      end
    end
  end
  throws[n] = out
  return out
end

-- How a throw of i against j dice ends: [armies the attacker loses] = its share of all throws.
local ends = {}
function Odds.Throw(i, j)
  local key = i * 10 + j
  if ends[key] then return ends[key] end
  local out, pairsOf = {}, math.min(i, j)
  for lost = 0, pairsOf do out[lost] = 0 end
  for _, a in ipairs(faces(i)) do
    for _, d in ipairs(faces(j)) do
      local lost = 0
      for k = 2, pairsOf + 1 do if a[k] <= d[k] then lost = lost + 1 end end
      out[lost] = out[lost] + a[1] * d[1]
    end
  end
  local all = 6 ^ (i + j)
  for lost = 0, pairsOf do out[lost] = out[lost] / all end
  ends[key] = out
  return out
end

local tables = { [false] = {}, [true] = {} } -- [city][attackers][defenders]
function Odds.Chance(attackers, defenders, city)
  city = city and true or false
  if defenders <= 0 then return 1 end
  if attackers <= 0 then return 0 end
  local big = math.max(attackers, defenders)
  if big > MOST then
    attackers = math.max(1, math.floor(attackers * MOST / big + 0.5))
    defenders = math.max(1, math.floor(defenders * MOST / big + 0.5))
  end
  local t, dice = tables[city], city and 3 or 2
  for a = 1, attackers do
    local row = t[a]
    if not row then row = {}; t[a] = row end
    for d = #row + 1, defenders do
      local i, j = math.min(3, a), math.min(dice, d)
      local both, sum = math.min(i, j), 0
      for lost, share in pairs(Odds.Throw(i, j)) do
        local x, y = a - lost, d - (both - lost)
        sum = sum + share * (y <= 0 and 1 or x <= 0 and 0 or (x == a and row[y] or t[x][y]))
      end
      row[d] = sum
    end
  end
  return t[attackers][defenders]
end

function Odds.Percent(attackers, defenders, city)
  return math.max(1, math.min(99, math.floor(Odds.Chance(attackers, defenders, city) * 100 + 0.5)))
end
