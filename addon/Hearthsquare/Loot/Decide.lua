-- Who wins an item, for every loot style. Pure functions (tested offline):
-- the same inputs always give the same answer on every officer's screen.
--
-- Decide.Winner(style, candidates, ctx, opts) -> result
--   candidates: name -> { tier = "ms"|"os"|"cosmetic"|"pass", roll = n, bid = n, votes = n,
--                         tb = n (tie-break roll, asked for by the loot master) }
--   ctx: { reservers = {name = consecutiveRaids}, hardFor = name, plusOnes = {name = n},
--          boosts = {name = n}, standings = {name = {bal, pr}}, eligible = {name = bool},
--          price = n, prio = {names in order}, roles = { disenchanter =, banker = },
--          present = {name = true} (who is in the group; nil = not checked),
--          minBid = n (sealed bidding), osPrice = n (what an off-spec win costs),
--          wonTonight = {name = true} (already bought a main-spec item tonight),
--          rolledOnly = true (raid loot: a reserver counts once they rolled) }
--   result: { winner, price, reason, ranking = { {name, score, why} }, tie = {names} }
local _, HSQ = ...
local Decide = {}
HSQ.Decide = Decide
local L = HSQ.L

local TIER_ORDER = { ms = 1, os = 2, cosmetic = 3 }
Decide.TIER_LABEL = { ms = "Main spec", os = "Off spec", cosmetic = "Cosmetic", pass = "Pass" }

local function wanting(candidates)
  local out = {}
  for name, c in pairs(candidates) do
    if c.tier and c.tier ~= "pass" and TIER_ORDER[c.tier] then out[#out + 1] = name end
  end
  return out
end

-- Best tier among those who want it, and the names in that tier.
local function bestTier(candidates, names)
  local best
  for _, n in ipairs(names) do
    local t = TIER_ORDER[candidates[n].tier]
    if not best or t < best then best = t end
  end
  local out = {}
  for _, n in ipairs(names) do if TIER_ORDER[candidates[n].tier] == best then out[#out + 1] = n end end
  for k, v in pairs(TIER_ORDER) do if v == best then return out, k end end
  return out, nil
end

-- Sort by score (desc), then by the tie-breaker (desc); find ties at the top.
-- tbOf(name) is optional: a second number that only matters between equal scores.
local function rank(list, scoreOf, whyOf, tbOf)
  local ranking = {}
  for _, n in ipairs(list) do
    ranking[#ranking + 1] = { name = n, score = scoreOf(n), why = whyOf and whyOf(n), tb = tbOf and tbOf(n) or 0 }
  end
  table.sort(ranking, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    if a.tb ~= b.tb then return a.tb > b.tb end
    return a.name < b.name
  end)
  local tie = {}
  if ranking[1] then
    for _, r in ipairs(ranking) do
      if r.score == ranking[1].score and r.tb == ranking[1].tb then tie[#tie + 1] = r.name end
    end
  end
  return ranking, tie
end

-- Tie-breakers. A tie-break roll ("tb") always counts; where the score isn't a
-- roll (Warmarks), the first roll counts before it.
local function tieRoll(candidates)
  return function(n) return (candidates[n] and candidates[n].tb) or 0 end
end
local function rollThenTie(candidates)
  return function(n)
    local c = candidates[n] or {}
    return (c.roll or 0) * 101 + (c.tb or 0)
  end
end

local function finish(ranking, tie, reason, price)
  if #ranking == 0 then return { reason = L["Nobody wanted it."], ranking = ranking } end
  if #tie > 1 then return { tie = tie, ranking = ranking, reason = L["Tie: the tied players roll again."] } end
  local text = reason(ranking)
  if ranking[2] and ranking[2].score == ranking[1].score then text = text .. " " .. L["(won the tie on a roll)"] end
  return { winner = ranking[1].name, ranking = ranking, reason = text, price = price }
end

local function rollScore(candidates, bonus)
  return function(n) return (candidates[n].roll or 0) + (bonus and bonus(n) or 0) end
end

-- A sealed bid as it counts: a whole number, never under nothing, and never
-- more than the bidder has (standings given: a player with no Warmarks record
-- has none to bid). The rules, a pick by hand and the Bid column of the
-- session window all read a bid here, so they never disagree.
function Decide.CountedBid(bid, standings, name)
  bid = math.max(0, tonumber(bid) or 0)
  if standings then
    local st = standings[name]
    bid = math.min(bid, math.max(0, (st and st.bal) or 0))
  end
  return math.floor(bid)
end

---------------------------------------------------------------------------
local styles = {}

-- Open roll: best tier first (main spec before off spec), then highest roll.
function styles.roll(candidates)
  local names, tier = bestTier(candidates, wanting(candidates))
  local ranking, tie = rank(names, rollScore(candidates), nil, tieRoll(candidates))
  return finish(ranking, tie, function(r)
    return string.format(L["%s, roll %d"], L[Decide.TIER_LABEL[tier] or ""], r[1].score)
  end)
end

-- +1 rolls: within the best tier, fewest wins first, then the roll.
function styles.plusone(candidates, ctx)
  local names, tier = bestTier(candidates, wanting(candidates))
  local plus = ctx.plusOnes or {}
  local fewest
  for _, n in ipairs(names) do if not fewest or (plus[n] or 0) < fewest then fewest = plus[n] or 0 end end
  local pool = {}
  for _, n in ipairs(names) do if (plus[n] or 0) == fewest then pool[#pool + 1] = n end end
  local ranking, tie = rank(pool, rollScore(candidates), nil, tieRoll(candidates))
  return finish(ranking, tie, function(r)
    return string.format(L["%s with +%d, roll %d"], L[Decide.TIER_LABEL[tier] or ""], fewest or 0, r[1].score)
  end)
end

-- Boosted roll: the roll plus an attendance bonus.
function styles.boosted(candidates, ctx)
  local names, tier = bestTier(candidates, wanting(candidates))
  local boosts = ctx.boosts or {}
  local ranking, tie = rank(names, rollScore(candidates, function(n) return boosts[n] or 0 end),
    function(n) return string.format("%d + %d", candidates[n].roll or 0, boosts[n] or 0) end, tieRoll(candidates))
  return finish(ranking, tie, function(r)
    return string.format(L["%s, roll %s"], L[Decide.TIER_LABEL[tier] or ""], r[1].why)
  end)
end

-- Soft reserve: only reservers roll, plus a bonus per raid they kept the reserve.
function styles.sr(candidates, ctx, opts)
  local res = ctx.reservers or {}
  local pool = {}
  for n in pairs(res) do
    -- a reserver who isn't in the group (left, or never came) can't win
    local here = not ctx.present or ctx.present[n]
    local in_ = not ctx.rolledOnly or (candidates[n] and candidates[n].roll ~= nil)
    if here and in_ and (not candidates[n] or candidates[n].tier ~= "pass") then pool[#pool + 1] = n end
  end
  table.sort(pool)
  -- with +1: among the reservers the fewest wins goes first, then the roll
  local fewest
  if opts and opts.plus then
    local plus = ctx.plusOnes or {}
    for _, n in ipairs(pool) do if not fewest or (plus[n] or 0) < fewest then fewest = plus[n] or 0 end end
    local first = {}
    for _, n in ipairs(pool) do if (plus[n] or 0) == fewest then first[#first + 1] = n end end
    pool = first
  end
  local bonusPer = (opts and opts.bonus) or 0
  local ranking, tie = rank(pool, function(n)
    return ((candidates[n] or {}).roll or 0) + bonusPer * math.max(0, (res[n] or 1) - 1)
  end, function(n)
    local b = bonusPer * math.max(0, (res[n] or 1) - 1)
    return b > 0 and string.format("%d + %d", (candidates[n] or {}).roll or 0, b) or tostring((candidates[n] or {}).roll or 0)
  end, tieRoll(candidates))
  return finish(ranking, tie, function(r)
    if fewest then return string.format(L["Reserved with +%d, roll %s"], fewest, r[1].why) end
    return string.format(L["Reserved, roll %s"], r[1].why)
  end)
end

function styles.hard(_, ctx)
  if not ctx.hardFor then return { reason = L["No hard reserve found."], ranking = {} } end
  return { winner = ctx.hardFor, reason = L["Hard-reserved before the raid"], ranking = { { name = ctx.hardFor, score = 1 } } }
end

-- Warmarks, by the team's preset.
function styles.wm(candidates, ctx, opts)
  local preset = (opts and opts.preset) or ctx.preset or "sr_wm"
  local names, tier = bestTier(candidates, wanting(candidates))
  if tier ~= "ms" then
    -- off spec and cosmetic: a roll. Free, unless the team charges a share for off spec.
    local r = styles.roll(candidates)
    if r.winner then
      local cost = tier == "os" and (ctx.osPrice or 0) or 0
      r.price = cost
      r.reason = r.reason .. " " .. (cost > 0 and string.format(L["(off spec, pays %d)"], cost) or L["(free)"])
    end
    return r
  end
  local st, eligible = ctx.standings or {}, ctx.eligible or {}
  -- players without enough attendance only win if nobody eligible wants it
  local pool = {}
  for _, n in ipairs(names) do if eligible[n] ~= false then pool[#pool + 1] = n end end
  if #pool == 0 then pool = names end
  -- one item a night: whoever already bought one tonight waits, unless nobody else wants it
  if ctx.wonTonight then
    local waiting = {}
    for _, n in ipairs(pool) do if not ctx.wonTonight[n] then waiting[#waiting + 1] = n end end
    if #waiting > 0 then pool = waiting end
  end

  if preset == "bid" then
    local minBid = ctx.minBid or 0
    -- nobody can bid more than they have
    -- (standings given: a player with no Warmarks record has none to bid)
    local function bidOf(n) return Decide.CountedBid(candidates[n].bid, ctx.standings, n) end
    -- bids under the minimum don't count
    if minBid > 0 then
      local bidders = {}
      for _, n in ipairs(pool) do if bidOf(n) >= minBid then bidders[#bidders + 1] = n end end
      if #bidders == 0 then return { reason = string.format(L["Nobody bid the minimum (%d)."], minBid), ranking = {} } end
      pool = bidders
    end
    local ranking, tie = rank(pool, bidOf, nil, tieRoll(candidates))
    local result = finish(ranking, tie, function(r) return string.format(L["Highest bid (%d)"], r[1].score) end)
    if result.winner then
      -- the winner pays one more than the runner-up bid, never less than the minimum
      local second = ranking[2] and (ranking[2].score + 1) or 1
      result.price = math.min(ranking[1].score, math.max(second, minBid, 1))
      result.reason = string.format(L["Highest bid (%d), pays %d"], ranking[1].score, result.price)
    end
    return result
  elseif preset == "ratio" then
    local ranking, tie = rank(pool, function(n) return math.floor(((st[n] and st[n].pr) or 0) * 1000 + 0.5) / 1000 end,
      nil, rollThenTie(candidates))
    return finish(ranking, tie, function(r) return string.format(L["Highest priority (%.3f)"], r[1].score) end, ctx.price)
  else -- sr_wm / fixed: highest balance pays the price
    local ranking, tie = rank(pool, function(n) return (st[n] and st[n].bal) or 0 end, nil, rollThenTie(candidates))
    return finish(ranking, tie, function(r) return string.format(L["Most Warmarks (%s)"], tostring(r[1].score)) end, ctx.price)
  end
end

-- Loot council: most votes (the loot master confirms).
function styles.council(candidates)
  local names = wanting(candidates)
  local ranking, tie = rank(names, function(n) return candidates[n].votes or 0 end, nil, tieRoll(candidates))
  return finish(ranking, tie, function(r) return string.format(L["Loot council (votes: %d)"], r[1].score) end)
end

-- Priority list: first person on the list who wants it (main spec), else the fallback style.
function styles.prio(candidates, ctx, opts)
  for i, n in ipairs(ctx.prio or {}) do
    local c = candidates[n]
    if c and c.tier == "ms" then
      return { winner = n, reason = string.format(L["Priority list (#%d)"], i), ranking = { { name = n, score = i } } }
    end
  end
  return Decide.Winner((opts and opts.fallback) or "roll", candidates, ctx, {})
end

function styles.give(_, ctx, opts)
  local to = opts and opts.to
  local who = (ctx.roles and ctx.roles[to]) or (to ~= "banker" and to ~= "disenchanter" and to) or nil
  if not who then return { reason = string.format(L["Set a %s in the loot session."], L[to or "player"]), ranking = {} } end
  return { winner = who, reason = string.format(L["Goes to the %s"], L[to]), ranking = { { name = who, score = 1 } } }
end

function styles.group()
  return { reason = L["Handled by the game's group loot."], ranking = {} }
end

function Decide.Winner(style, candidates, ctx, opts)
  local fn = styles[style] or styles.roll
  return fn(candidates or {}, ctx or {}, opts or {})
end
