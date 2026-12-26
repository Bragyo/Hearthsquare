-- Banners over Azeroth: the rules of the war and the computer's armies. No frames, no
-- clocks, no messages: the window (UI/BannersWar.lua) and the table of two to four
-- players (Games/BannersTable.lua) both play on this, so every client works out the
-- same war from the same orders. Rules and picks: docs/GAMES-PLAN.md.
--
--   HSQ.BannersRules.new{ mode, map, races, levels, humans, manualDefense, random } -> game
--   game.view(seat), game.play(order, seat), game.step() (one move of the computer),
--   game.last(), game.canAttack / canMarch(from, to, seat), game.save()
--   HSQ.BannersRules.load(saved) -> the same war again, or nil and why
local _, HSQ = ...

local function loadRules()
-- The Eight Cities. Pure queries over offline positions, no action scheduler.
local Rules = {}
local capitals = {
  human = 1429, dwarf = 1426, gnome = 1426, undead = 1420,
  nightelf = 1438, orc = 1411, troll = 1411, tauren = 1412,
}
local zoneCounts = { world = 43, [1414] = 20, [1415] = 23 }
local lastRound = 10

local function integer(x, lo, hi)
  return type(x) == "number" and x >= lo and x <= hi and x % 1 == 0
end

local function army(x)
  return integer(x, 1, 9007199254740991) -- exact whole numbers in Lua 5.1 doubles
end

-- Lua 5.1 length is undefined for a sparse list.
local function length(list)
  if type(list) ~= "table" then return nil end
  local count, largest = 0, 0
  for key in pairs(list) do
    if not integer(key, 1, 4) then return nil end
    count, largest = count + 1, math.max(largest, key)
  end
  if count == largest then return count end
end

-- Trusted generated fixture. Copy only geography, never the demo armies or owners.
local function geography(data, map)
  local board, size, cities = {}, 0, 0
  for id, zone in pairs(data.ZONES) do
    if map == "world" or zone.map == map then
      size = size + 1
      if zone.city then cities = cities + 1 end
      board[id] = { city = zone.city, realm = zone.realm, links = {} }
    end
  end
  if size ~= zoneCounts[map] or cities ~= (map == "world" and 8 or 4) then return nil end
  for _, edges in ipairs({data.ROADS, data.ROUTES}) do
    for _, edge in ipairs(edges) do
      local a, b = edge[1], edge[2]
      if board[a] and board[b] then
        board[a].links[b], board[b].links[a] = true, true
      end
    end
  end
  return board
end

-- Optional adjudication belongs to the separate trial. Default queries still
-- stop at elimination and the round limit until the owner settles the rules.
-- The optional variant supplies only objective, opening and team policy.
-- Base Eight Cities validation and combat stay shared with the offline trial.
function Rules.setup(data, options, onLimit, variant)
  if onLimit ~= nil and type(onLimit) ~= "function" then return nil, "policy" end
  if type(options) ~= "table" then return nil, "options" end
  for key in pairs(options) do
    if key ~= "map" and key ~= "races" and key ~= "armies" then return nil, "options" end
  end
  local map, races, armies = options.map, options.races, options.armies
  if not zoneCounts[map] then return nil, "map" end
  local seats = length(races)
  if not seats or seats < 2 or (seats == 4 and map ~= "world") then return nil, "seats" end
  if length(armies) ~= seats then return nil, "opening_armies" end
  local starts = {}
  for seat = 1, seats do
    local id = capitals[races[seat]]
    if not id then return nil, "race" end
    local zone = data.ZONES[id]
    if not zone or not zone.city then return nil, "board" end
    if map ~= "world" and zone.map ~= map then return nil, "capital_off_map" end
    if starts[id] then return nil, "capital_taken" end
    if not army(armies[seat]) then return nil, "opening_armies" end
    starts[id] = {owner = seat, armies = armies[seat]}
  end

  local board = geography(data, map)
  if not board then return nil, "board" end
  local bonuses = {}
  for _, zone in pairs(board) do bonuses[zone.realm] = data.REALMS[zone.realm][2] end
  local target
  if not variant then target = map ~= "world" and 3 or (seats == 2 and 5 or 4) end
  local game = {}

  function game.opening()
    if variant and variant.deal then return variant.deal() end
    local pos = {}
    for id, zone in pairs(board) do
      local home = starts[id]
      pos[id] = {
        owner = home and home.owner or 0,
        armies = home and home.armies or (zone.city and 5 or 2),
      }
    end
    return pos
  end

  local function validate(pos, round, active)
    if not integer(round, 1, variant and variant.limit or lastRound) then return "round" end
    if type(pos) ~= "table" then return "position" end
    for id in pairs(pos) do
      if not board[id] then return "position" end
    end
    local alive = {}
    for id in pairs(board) do
      local cell = pos[id]
      if type(cell) ~= "table" or not integer(cell.owner, 0, seats) or not army(cell.armies) then
        return "position"
      end
      alive[cell.owner] = true
    end
    for seat = 1, seats do
      if not alive[seat] then
        if not onLimit then return "elimination_unresolved" end
        if active == seat then return "eliminated" end
      end
    end
  end

  function game.startTurn(pos, round, seat)
    if not integer(seat, 1, seats) then return nil, "seat" end
    local errorCode = validate(pos, round, seat)
    if errorCode then return nil, errorCode end
    local lands, cities, missing = 0, 0, {}
    for id, zone in pairs(board) do
      if pos[id].owner == seat then
        lands = lands + 1
        if zone.city then cities = cities + 1 end
      else
        missing[zone.realm] = true
      end
    end
    if target and cities >= target then
      return {status = "won", winner = seat, cities = cities, target = target}
    end
    local muster = math.max(3, math.floor(lands / 3)) + (variant and 0 or cities)
    for realm, bonus in pairs(bonuses) do
      if not missing[realm] then muster = muster + bonus end
    end
    return {status = "continue", cities = cities, target = target, muster = muster}
  end

  function game.endRound(pos, round)
    local errorCode = validate(pos, round)
    if errorCode then return nil, errorCode end
    if variant then
      if variant.score and round == variant.limit then return variant.score(pos) end
    elseif round == lastRound then
      if not onLimit then return nil, "round_limit_unresolved" end
      return onLimit(pos, seats)
    end
    return {status = "continue"}
  end

  -- Eligibility only. During an attack phase a newly taken city cannot end the war.
  function game.canAttack(pos, round, seat, from, to)
    if not integer(seat, 1, seats) then return nil, "seat" end
    local errorCode = validate(pos, round, seat)
    if errorCode then return nil, errorCode end
    if not board[from] or not board[to] then return nil, "zone" end
    if pos[from].owner ~= seat then return nil, "source" end
    if pos[from].armies < 2 then return nil, "strength" end
    if pos[to].owner == seat then return nil, "friendly" end
    if not board[from].links[to] then return nil, "unlinked" end
    if variant then
      if variant.teams and variant.teams[seat] == variant.teams[pos[to].owner] then return nil, "friendly" end
    elseif round == 1 and pos[to].owner ~= 0 then return nil, "truce" end
    return true
  end

  -- Walk the same filtered, bidirectional links used by canAttack.
  function game.reachable(pos, seat, from, to)
    if not board[from] or not board[to] or from == to then return false end
    if pos[from].owner ~= seat or pos[to].owner ~= seat then return false end
    local seen, queue = {[from] = true}, {from}
    for _, id in ipairs(queue) do
      for nextId in pairs(board[id].links) do
        if nextId == to then return true end
        if not seen[nextId] and pos[nextId].owner == seat then
          seen[nextId], queue[#queue + 1] = true, nextId
        end
      end
    end
    return false
  end

  return game
end

return Rules, capitals, length
end

local function loadMatch()
-- Optional offline trial. Inject rules and the trusted board. Dice come from the caller.
local Match = {}

local function copy(t)
  if type(t) ~= "table" then return t end
  local result = {}
  for k, v in pairs(t) do result[k] = copy(v) end
  return result
end

local function count(n, max)
  return type(n) == "number" and n >= 1 and n <= max and n % 1 == 0
end

local function ordered(rolls, limit)
  if type(rolls) ~= "table" then return nil end
  local dice, n = {}, 0
  for i, value in pairs(rolls) do
    if not count(i, limit) or not count(value, 6) then return nil end
    dice[i], n = value, n + 1
  end
  if n == 0 then return nil end
  for i = 1, n do if not dice[i] then return nil end end
  table.sort(dice, function(a,b) return a > b end)
  return dice
end

-- Rank surviving seats by city count first and total zones second.
function Match.score(data, pos, seats)
  local cities, zones = {}, {}
  for i = 1, seats do cities[i], zones[i] = 0, 0 end
  for id, cell in pairs(pos) do
    local owner = cell.owner
    if owner > 0 then
      zones[owner] = zones[owner] + 1
      if data.ZONES[id].city then cities[owner] = cities[owner] + 1 end
    end
  end
  local best, leaders = nil, {}
  for seat = 1, seats do
    if zones[seat] > 0 then
      if not best or cities[seat] > cities[best]
          or (cities[seat] == cities[best] and zones[seat] > zones[best]) then
        best, leaders = seat, {seat}
      elseif cities[seat] == cities[best] and zones[seat] == zones[best] then
        leaders[#leaders+1] = seat
      end
    end
  end
  local result = {reason="limit", cities=cities, zones=zones, leaders=leaders, status="draw"}
  if #leaders == 1 then result.status, result.winner = "won", best end
  return result
end

function Match.new(rules, data, options, variant, resume)
  local function adjudicate(pos, n) return Match.score(data, pos, n) end
  local game, why = rules.setup(data, options, adjudicate, variant)
  if not game then return nil, why end
  local seats = #options.races
  local pos = game.opening()
  local income
  local s = {pos=pos, round=1, seat=1, seq=0, trades=0, spoils={}, alive={}, survivors=seats}
  for i = 1, seats do
    -- Leave space for all possible musters within ten rounds in Lua doubles.
    if options.armies[i] > 9007199254740991 / seats - 10000 then return nil, "opening_armies" end
    s.alive[i], s.spoils[i] = true, 0
  end

  local function finish(result)
    s.result, s.phase, s.battle = result, "finished", nil
  end

  local function begin()
    local r = assert(game.startTurn(pos, s.round, s.seat))
    s.target = r.target
    if r.winner then
      r.reason = "cities"
      return finish(r)
    end
    s.phase, s.muster, s.conquered = "muster", r.muster, false
    local zones = 0
    for _, cell in pairs(pos) do if cell.owner == s.seat then zones = zones + 1 end end
    local base, cities = math.max(3, math.floor(zones / 3)), variant and 0 or r.cities
    income = {base=base, cities=cities, realms=r.muster-base-cities, trades=0}
    while s.spoils[s.seat] >= 3 do
      s.spoils[s.seat] = s.spoils[s.seat] - 3
      s.muster, s.trades = s.muster + 4 + 2*s.trades, s.trades + 1
    end
    income.trades = s.muster-r.muster
  end

  local function advance()
    if s.conquered then s.spoils[s.seat] = s.spoils[s.seat] + 1 end
    repeat
      if s.seat == seats then
        local r = assert(game.endRound(pos, s.round))
        if r.status ~= "continue" then return finish(r) end
        s.seat, s.round = 1, s.round + 1
      else
        s.seat = s.seat + 1
      end
    until s.alive[s.seat]
    begin()
  end

  local function occupy(n)
    local b = s.battle
    local source, target = pos[b.from], pos[b.to]
    if not count(n, source.armies-1) or n < b.minimum then return nil, "transfer" end
    local rival = target.owner
    source.armies, target.armies, target.owner = source.armies-n, n, s.seat
    s.battle, s.phase, s.conquered = nil, "attack", true
    if rival ~= 0 then
      local survives = false
      for _, cell in pairs(pos) do if cell.owner == rival then survives = true; break end end
      if not survives then
        s.alive[rival], s.survivors = false, s.survivors-1
        s.spoils[s.seat], s.spoils[rival] = s.spoils[s.seat]+s.spoils[rival], 0
      end
    end
    local result = variant and variant.victory and variant.victory(pos, s.seat)
    if not result and s.survivors == 1 then result = {status="won", winner=s.seat, reason="survivor"} end
    if result then
      if variant and variant.scores then result.scores = variant.scores(pos) end
      s.spoils[s.seat] = s.spoils[s.seat]+1
      finish(result)
    end
    return true
  end

  local function resolve(action)
    local b = s.battle
    local attack = ordered(action.attack, b.attackMax)
    local defense = ordered(action.defense, b.defenseMax)
    if not attack or not defense then return nil, "dice" end
    local source, target = pos[b.from], pos[b.to]
    for i = 1, math.min(#attack, #defense) do
      local loser = attack[i] > defense[i] and target or source
      loser.armies = loser.armies - 1
    end
    if target.armies == 0 then
      -- The only transient zero garrison. No other action can interrupt occupation.
      b.minimum, s.phase = #attack, "occupy"
    else
      s.battle, s.phase = nil, "attack"
    end
    return true
  end

  local function apply(a)
    if s.phase == "finished" then return nil, "finished" end
    if type(a) ~= "table" or a.seat ~= s.seat then return nil, "turn" end
    if a.seq ~= s.seq+1 then return nil, "sequence" end
    if s.phase == "muster" and a.kind == "place" then
      if not pos[a.to] or pos[a.to].owner ~= s.seat then return nil, "placement" end
      if not count(a.n, s.muster) then return nil, "amount" end
      pos[a.to].armies, s.muster = pos[a.to].armies+a.n, s.muster-a.n
      if s.muster == 0 then s.phase = "attack" end
    elseif s.phase == "attack" and a.kind == "attack" then
      local ok, reason = game.canAttack(pos, s.round, s.seat, a.from, a.to)
      if not ok then return nil, reason end
      s.battle = {from=a.from, to=a.to, attackMax=math.min(3, pos[a.from].armies-1),
                  defenseMax=math.min(data.ZONES[a.to].city and 3 or 2, pos[a.to].armies)}
      s.phase = "battle"
    elseif s.phase == "battle" and a.kind == "resolve" then
      return resolve(a)
    elseif s.phase == "occupy" and a.kind == "occupy" then
      return occupy(a.n)
    elseif s.phase == "attack" and a.kind == "march" then
      if not game.reachable(pos, s.seat, a.from, a.to) then return nil, "path" end
      local from, to = pos[a.from], pos[a.to]
      if not count(a.n, from.armies-1) then return nil, "amount" end
      from.armies, to.armies = from.armies-a.n, to.armies+a.n
      advance()
    elseif s.phase == "attack" and a.kind == "pass" then
      advance()
    else
      return nil, "phase"
    end
    return true
  end

  if resume then
    -- a saved war: its state was checked by Solo.load; the board is ours again
    for k, v in pairs(copy(resume.state)) do s[k] = v end
    pos, income = s.pos, copy(resume.income)
  else
    begin()
  end
  return {
    view = function() return copy(s) end,
    -- Query the same board as play(), without making a copy per highlighted zone.
    attackable = function(from, to)
      return game.canAttack(pos, s.round, s.seat, from, to) == true
    end,
    marchable = function(from, to)
      return pos[from] ~= nil and pos[from].armies > 1 and game.reachable(pos, s.seat, from, to)
    end,
    income = function() return copy(income) end,
    play = function(action)
      local ok, reason = apply(action)
      if ok then s.seq = s.seq+1 end
      return ok, reason
    end,
  }
end

return Match, copy
end

local data = HSQ.BannersData
local ruleset, homes, seatCount = loadRules()
local engine, deep = loadMatch()

-- Graph and CPU strategy from trial.lua, excluding its test driver.
local function graph(map)
  local ids, adj, cities, dist = {}, {}, {}, {}
  for id, z in pairs(data.ZONES) do
    if map == "world" or z.map == map then
      ids[#ids+1], adj[id] = id, {}
      if z.city then cities[#cities+1] = id end
    end
  end
  table.sort(ids)
  table.sort(cities)
  for _, edges in ipairs({data.ROADS,data.ROUTES}) do
    for _, edge in ipairs(edges) do
      local a, b = edge[1], edge[2]
      if adj[a] and adj[b] then
        adj[a][#adj[a]+1], adj[b][#adj[b]+1] = b, a
      end
    end
  end
  for _, city in ipairs(cities) do
    local d, q = {[city]=0}, {city}
    for _, a in ipairs(q) do
      for _, b in ipairs(adj[a]) do
        if not d[b] then d[b], q[#q+1] = d[a]+1, b end
      end
    end
    dist[city] = d
  end
  return {ids=ids, adj=adj, cities=cities, dist=dist}
end
local function choose(board, s, bold)
  local pos, seat = s.pos, s.seat
  local best, from, to, rear, guard
  local placing = s.phase == "muster"
  for _, id in ipairs(board.ids) do
    local src = pos[id]
    if src.owner == seat then
      local field = src.armies + (placing and s.muster or 0)
      local border = false
      for _, dst in ipairs(board.adj[id]) do
        local target = pos[dst]
        if target.owner ~= seat then
          border = true
          local city = data.ZONES[dst].city
          local margin = field - target.armies
          local required = bold and 0 or (city and 2 or 1)
          if (s.round > 1 or target.owner == 0) and
              (placing or (field >= 2 and margin >= required)) then
            local distance = 99
            for _, c in ipairs(board.cities) do
              if pos[c].owner ~= seat then distance = math.min(distance, board.dist[c][dst]) end
            end
            local value = margin - 2*distance + (city and 4 or 0) + (target.owner > 0 and 1 or 0)
            if not best or value > best then best, from, to = value, id, dst end
          end
        end
      end
      if border then
        if not guard or (data.ZONES[id].city and not data.ZONES[guard].city) then guard = id end
      elseif field > 1 and (not rear or field > pos[rear].armies) then
        rear = id
      end
    end
  end
  if placing then return {kind="place", to=from or guard or rear, n=s.muster} end
  if from then return {kind="attack", from=from, to=to} end
  if rear and guard then
    local seen, q = {[rear]=true}, {rear}
    for _, id in ipairs(q) do
      for _, other in ipairs(board.adj[id]) do
        if other == guard then return {kind="march", from=rear, to=guard, n=pos[rear].armies-1} end
        if not seen[other] and pos[other].owner == seat then
          seen[other], q[#q+1] = true, other
        end
      end
    end
  end
  return {kind="pass"}
end

-- Alternate objectives share the match, combat, trade and movement code.
-- Tables created here are per-match. Orders never enter a shared snapshot.
local factions = {
  human=1, dwarf=1, gnome=1, nightelf=1, orc=2, troll=2, tauren=2, undead=2,
}

local function shuffled(list, random)
  local result = {}
  for i, id in ipairs(list) do result[i] = id end
  for i = #list, 2, -1 do
    local j = random(1, i)
    result[i], result[j] = result[j], result[i]
  end
  return result
end

local function makeVariant(mode, board, races, random)
  if mode == "cities" then return end
  local v = {limit=9007199254740991, elimination=mode == "last"}
  local seats = #races
  if mode == "alliance" then
    local teams, members, targets = {}, {{},{}}, {{},{}}
    for seat, race in ipairs(races) do
      local team = factions[race]
      teams[seat] = team
      members[team][#members[team]+1] = seat
      targets[3-team][homes[race]] = true
    end
    if #members[1] == 0 or #members[2] == 0 then return nil, "teams" end
    v.teams = teams
    function v.goal(seat, zone) return targets[teams[seat]][zone] end
    function v.victory(pos, seat)
      local team = teams[seat]
      for id in pairs(targets[team]) do
        if teams[pos[id].owner] ~= team then return end
      end
      return {status="won", reason="alliance", winner=seat, team=team, winners=members[team]}
    end
    return v
  end

  if mode == "short" then
    v.limit = 6
    function v.scores(pos)
      local scores = {}
      for seat = 1, seats do scores[seat] = 0 end
      for id, p in pairs(pos) do
        scores[p.owner] = scores[p.owner]+(data.ZONES[id].city and 3 or 1)
      end
      return scores
    end
    function v.score(pos)
      local scores, leaders = v.scores(pos), {}
      for seat = 1, seats do
        if #leaders == 0 or scores[seat] > scores[leaders[1]] then
          leaders = {seat}
        elseif scores[seat] == scores[leaders[1]] then
          leaders[#leaders+1] = seat
        end
      end
      local result = {status="draw", reason="short", scores=scores, leaders=leaders}
      if #leaders == 1 then result.status, result.winner = "won", leaders[1] end
      return result
    end
  elseif mode == "secret" then
    v.orders = {}
    function v.goal(seat, zone) return data.ZONES[zone].realm == v.orders[seat] end
    function v.victory(pos, seat)
      for id, p in pairs(pos) do
        if v.goal(seat, id) and p.owner ~= seat then return end
      end
      return {status="won", reason="secret", winner=seat}
    end
  end

  -- Shuffle stable lists only. Each seat gets the same number of armies,
  -- including those dealt one fewer zone when the board divides unevenly.
  function v.deal()
    local pos, order, first, counts = {}, {}, {}, {}
    for i = 1, seats do order[i], counts[i] = i, 0 end
    order = shuffled(order, random)
    local realms, seen = {}, {}
    for i, id in ipairs(shuffled(board.ids, random)) do
      local owner = order[1+(i-1)%seats]
      pos[id] = {owner=owner, armies=2}
      first[owner], counts[owner] = first[owner] or id, counts[owner]+1
      local realm = data.ZONES[id].realm
      if not seen[realm] then seen[realm], realms[#realms+1] = true, realm end
    end
    for seat = 1, seats do
      pos[first[seat]].armies = 2+2*(counts[order[1]]-counts[seat])
    end
    if v.orders then
      local deck = shuffled(realms, random)
      -- Never deal a completed objective. A realm already held by this
      -- seat is necessarily unfinished for whoever receives the swap.
      for seat = 1, seats do
        v.orders[seat] = deck[seat]
        if v.victory(pos, seat) then
          for other, realm in ipairs(deck) do
            v.orders[seat] = realm
            if not v.victory(pos, seat) then
              deck[seat], deck[other] = realm, deck[seat]
              if other < seat then v.orders[other] = deck[other] end
              break
            end
          end
        end
      end
    end
    return pos
  end
  return v
end

-- The browser uses "world" or continent numbers internally. Return string keys to the UI.
local mapKeys = {
  world="world", ["World map"]="world", [1414]="1414", ["1414"]="1414",
  Kalimdor="1414", [1415]="1415", ["1415"]="1415", ["Eastern Kingdoms"]="1415",
}
local mapIds = {world="world", ["1414"]=1414, ["1415"]=1415}
local defaults = {
  world={"human","orc","nightelf","undead"},
  ["1414"]={"orc","nightelf","tauren"}, ["1415"]={"human","undead","gnome"},
}
local opening = {[1429]=7, [1426]=6, [1438]=6, [1411]=11, [1412]=9, [1420]=9}
local validLevel = {easy=true, normal=true, hard=true}
local boards = {}
local modes = {cities=true, last=true, short=true, alliance=true, secret=true}
local keys = {mode=true, races=true, map=true, levels=true, random=true, humans=true, manualDefense=true}

local function amount(n, maximum)
  return type(n) == "number" and n >= 1 and n <= maximum and n % 1 == 0
end

local function configure(input)
  if type(input) ~= "table" then return nil, "options" end
  for k in pairs(input) do
    if not keys[k] then return nil, "options" end
  end
  if input.mode ~= nil and not modes[input.mode] then return nil, "mode" end
  if input.random ~= nil and type(input.random) ~= "function" then return nil, "random" end
  if input.manualDefense ~= nil and type(input.manualDefense) ~= "boolean" then return nil, "manualDefense" end
  local key = input.map == nil and "world" or mapKeys[input.map]
  if not key then return nil, "map" end
  local races = input.races
  if races == nil then races = defaults[key] end
  local count = seatCount(races)
  if not count or count < 2 or (key ~= "world" and count > 3) then return nil, "seats" end
  if input.humans ~= nil then
    if type(input.humans) ~= "table" then return nil, "humans" end
    for seat, value in pairs(input.humans) do
      if not amount(seat, count) or type(value) ~= "boolean" then return nil, "humans" end
    end
  end
  local levels = input.levels
  if levels == nil then levels = {} end
  if type(levels) ~= "table" then return nil, "levels" end
  -- The browser keeps four difficulty slots even when fewer seats are active.
  for seat, level in pairs(levels) do
    if type(seat) ~= "number" or seat < 1 or seat > 4 or seat % 1 ~= 0 or not validLevel[level] then
      return nil, "levels"
    end
  end
  local options = {map=mapIds[key], races={}, armies={}}
  local active = {}
  for i = 1, count do
    local home = homes[races[i]]
    if not home then return nil, "race" end
    options.races[i], options.armies[i] = races[i], opening[home]
    active[i] = levels[i] or "normal"
  end
  return options, key, active
end

-- Browser computer() in solo.js. Difficulty affects decisions only.
local function computer(board, s, level, v, jitter)
  local seat, pos, placing = s.seat, s.pos, s.phase == "muster"
  local hard, easy = level == "hard", level == "easy"
  local cities, lands, fronts, rear = {}, {}, {}, {}
  local function enemy(owner)
    return owner ~= seat and (not v or not v.teams or v.teams[owner] ~= v.teams[seat])
  end
  -- A single breadth-first pass measures distance to an unclaimed
  -- objective. The CPU only consults its own order.
  local distanceTo, queue = {}, {}
  if v and v.goal then
    for _, id in ipairs(board.ids) do
      if enemy(pos[id].owner) and v.goal(seat, id) then
        distanceTo[id], queue[#queue+1] = 0, id
      end
    end
    for _, start in ipairs(queue) do
      for _, dst in ipairs(board.adj[start]) do
        if not distanceTo[dst] then
          distanceTo[dst], queue[#queue+1] = distanceTo[start]+1, dst
        end
      end
    end
  end
  local first, home
  for _, id in ipairs(board.ids) do
    local owner = pos[id].owner
    lands[owner] = (lands[owner] or 0)+1
    if data.ZONES[id].city then cities[owner] = (cities[owner] or 0)+1 end
    if owner == seat then
      first = first or id
      if data.ZONES[id].city then home = home or id end
      local neighbors, strongest = 0, 0
      for _, dst in ipairs(board.adj[id]) do
        if enemy(pos[dst].owner) then
          neighbors = neighbors+1
          strongest = math.max(strongest, pos[dst].armies)
        end
      end
      if neighbors > 0 then
        fronts[id] = {count=neighbors, need=(data.ZONES[id].city and 6 or 0)+strongest-pos[id].armies}
      elseif pos[id].armies > 1 then
        rear[#rear+1] = id
      end
    end
  end

  local score, from, to, ready
  for _, id in ipairs(board.ids) do
    if fronts[id] then
      local city = data.ZONES[id].city
      local field = pos[id].armies + (placing and s.muster or 0)
      for _, dst in ipairs(board.adj[id]) do
        local rival, goal = pos[dst].owner, data.ZONES[dst].city
        local margin = field-pos[dst].armies
        local danger = hard and s.target and rival ~= 0 and (cities[rival] or 0) >= s.target
        local threshold = danger and -1 or easy and 0 or goal and 2 or 1
        local defend = hard and city and not goal and field <= 4 and fronts[id].count > 1
        if enemy(rival) and (v or s.round > 1 or rival == 0)
           and (placing or (field >= 2 and margin >= threshold and not defend)) then
          local value
          if v then
            value = margin - 3*(distanceTo[dst] or 0)
            if distanceTo[dst] == 0 then value = value+8 end
            if v.scores and goal then value = value+5 end
            -- In an elimination game try to finish an exposed rival.
            if v.elimination then value = value-lands[rival] end
          else
            local distance
            for _, c in ipairs(board.cities) do
              local d = board.dist[c][dst]
              if pos[c].owner ~= seat and d and (not distance or d < distance) then distance = d end
            end
            value = margin-2*(distance or 0)+(goal and 5 or 0)+(rival ~= 0 and 1 or 0)
          end
          if hard then
            if danger and goal then value = value+18 end
            if rival ~= 0 and lands[rival] == 1 then value = value+6 end
            if s.target and goal and (cities[seat] or 0)+1 >= s.target then value = value+6 end
            if city and not goal then value = value-2 end
          end
          value = easy and jitter() or value+jitter()*0.5
          -- Matching an entrenched capital's income while behind can
          -- leave a siege stalled forever. Prefer a front that can attack
          -- after this muster and gain lands, realm income or spoils.
          local viable = not (v and v.goal and placing) or (margin >= threshold and not defend)
          if not score or (viable and not ready) or (viable == ready and value > score) then
            score, from, to, ready = value, id, dst, viable
          end
        end
      end
    end
  end
  if placing then return {kind="place", to=from or home or first, n=s.muster} end
  if from then return {kind="attack", from=from, to=to} end
  if not easy then
    table.sort(rear, function(a,b)
      if pos[a].armies == pos[b].armies then return a < b end
      return pos[a].armies > pos[b].armies
    end)
    for _, start in ipairs(rear) do
      local q, seen = {start}, {[start]=true}
      for _, id in ipairs(q) do
        for _, dst in ipairs(board.adj[id]) do
          if not seen[dst] and pos[dst].owner == seat then
            seen[dst], q[#q+1] = true, dst
            if fronts[dst] and (not to or fronts[dst].need > fronts[to].need) then to = dst end
          end
        end
      end
      if to then return {kind="march", from=start, to=to, n=pos[start].armies-1} end
    end
  end
  return {kind="pass"}
end
local Solo = {}
HSQ.BannersRules = Solo

local function roll(random, n)
  local dice = {}
  for i = 1, n do dice[i] = random(1, 6) end
  table.sort(dice, function(a, b) return a > b end)
  return dice
end

-- Reject extra fields, including player-supplied rolls, seat and sequence numbers.
local fields = {
  place = {to=true, n=true}, attack = {from=true, to=true, n=true}, defend = {n=true}, occupy = {n=true},
  march = {from=true, to=true, n=true}, pass = {},
}
local function humanOrder(a)
  if type(a) ~= "table" or not fields[a.kind] then return nil end
  local allowed = fields[a.kind]
  for k in pairs(a) do if k ~= "kind" and not allowed[k] then return nil end end
  local action = {kind=a.kind}
  for k in pairs(allowed) do
    if type(a[k]) ~= "number" and not (a.kind == "attack" and k == "n" and a[k] == nil) then return nil end
    action[k] = a[k]
  end
  return action
end

local function clone(t)
  if type(t) ~= "table" then return t end
  local out = {}
  for k, v in pairs(t) do out[k] = clone(v) end
  return out
end

function Solo.new(input, resume)
  if input == nil then input = {} end
  local options, key, levels = configure(input)
  if not options then return nil, key end
  local mode, seats, random = input.mode or "cities", #options.races, input.random or math.random
  local jitter = math.random
  if input.random then jitter = function() return random(1, 1000000)/1000001 end end
  boards[key] = boards[key] or graph(options.map)
  local board = boards[key]
  local v, reason = makeVariant(mode, board, options.races, random)
  if reason then return nil, reason end
  local match, why = engine.new(ruleset, data, options, v, resume)
  if not match then return nil, why end
  if resume and v and v.orders then for i = 1, seats do v.orders[i] = resume.orders[i] end end

  local humans = clone(input.humans or {[1]=true})
  local manual = {}
  for seat = 1, seats do manual[seat] = input.manualDefense == true end
  local state, last, attackN = match.view(), nil, nil
  if resume then last, attackN = deep(resume.last), resume.attackN end
  local game = {income=match.income, mode=mode, map=key, races=clone(options.races), levels=clone(levels)}
  -- Preserve both the demo stream and its original snapshot shape.
  local demo = not v and input.map == nil and input.races == nil and input.levels == nil
  local expanded = input.mode ~= nil or input.humans ~= nil or input.manualDefense ~= nil or input.random ~= nil

  local function waiting()
    if state.phase ~= "battle" then return false end
    local defender = state.pos[state.battle.to].owner
    return humans[defender] and manual[defender] or false
  end

  function game.setHuman(seat, enabled)
    if not amount(seat, seats) or type(enabled) ~= "boolean" then return false end
    humans[seat], expanded = enabled, true
    return true
  end
  function game.setManualDefense(enabled, seat)
    if seat == nil then seat = 1 end
    if not amount(seat, seats) or type(enabled) ~= "boolean" then return false end
    manual[seat], expanded = enabled, true
    return true
  end

  function game.view(viewer)
    if viewer == nil then viewer = 1 end
    local s = match.view()
    if expanded then
      s.mode = mode
      if s.battle then
        s.battle.defender = s.pos[s.battle.to].owner
        s.battle.attackN = attackN
        s.battle.manual = waiting()
      end
    end
    if v then
      if v.orders and amount(viewer, seats) then s.order = v.orders[viewer] end
      if v.teams then s.teams = clone(v.teams) end
      if v.scores then s.scores = v.scores(s.pos) end
    end
    return s
  end

  function game.last() return clone(last) end
  local function turn(seat)
    if seat == nil then seat = 1 end
    return state.seat == seat and humans[seat] == true
  end
  function game.canAttack(from, to, seat)
    return turn(seat) and state.phase == "attack" and match.attackable(from, to)
  end
  function game.canMarch(from, to, seat)
    return turn(seat) and state.phase == "attack" and match.marchable(from, to)
  end

  local function commit(a)
    a.seq, a.seat = state.seq+1, state.seat
    local ok, code = match.play(a)
    if not ok then return false, code end
    local b = state.battle
    if b then a.from, a.to = b.from, b.to end
    if a.to then a.rival = state.pos[a.to].owner end -- whose land it was before
    local after = match.view()
    if a.kind == "attack" then
      attackN = a.n or after.battle.attackMax
    elseif a.kind == "resolve" then
      a.attackLoss = state.pos[b.from].armies - after.pos[b.from].armies
      a.defenseLoss = state.pos[b.to].armies - after.pos[b.to].armies
    end
    state, last = after, a
    return true
  end

  local function resolve(n)
    local attack = roll(random, attackN)
    return commit({kind="resolve", attack=attack, defense=roll(random, n or state.battle.defenseMax)})
  end

  function game.play(order, seat)
    if state.result then return false, "finished" end
    if seat == nil then seat = 1 end
    local a = humanOrder(order)
    if not a then return false, "action" end
    if a.kind == "defend" then
      local b = state.battle
      if not waiting() or state.pos[b.to].owner ~= seat then return false, "turn" end
      if not amount(a.n, b.defenseMax) then return false, "dice" end
      return resolve(a.n)
    end
    if not turn(seat) then return false, "turn" end
    if a.kind == "attack" and a.n ~= nil then
      local source = state.pos[a.from]
      if not source or not amount(a.n, math.min(3, source.armies-1)) then return false, "dice" end
    end
    local ok, code = commit(a)
    if ok and a.kind == "attack" and not waiting() then return resolve() end
    return ok, code
  end

  -- The whole war as plain data, for the saved file.
  function game.save()
    return { v = 1, mode = mode, map = key, races = clone(options.races), levels = clone(levels), humans = clone(humans),
      manual = manual[1] == true, state = match.view(), income = match.income(), orders = v and v.orders and clone(v.orders) or nil,
      last = clone(last), attackN = attackN }
  end

  -- One underlying action per step. The UI controls all CPU pacing.
  function game.step()
    if state.result then return false, "finished" end
    if waiting() then return false, "defense" end
    if state.phase == "battle" then return resolve() end
    if humans[state.seat] then return false, "turn" end
    local level = levels[state.seat]
    if state.phase == "occupy" then
      local b = state.battle
      local reserve = demo and 3 or level == "hard" and 4 or 2
      local leave = data.ZONES[b.from].city and reserve or 1
      -- Avoid a single growing army endlessly trading undefended land.
      if mode == "last" then leave = math.max(1, math.floor(state.pos[b.from].armies/4)) end
      return commit({kind="occupy", n=math.max(b.minimum, state.pos[b.from].armies-leave)})
    end
    if demo then return commit(choose(board, state, false)) end
    return commit(computer(board, state, level, v, jitter))
  end
  return game
end

---------------------------------------------------------------------------
-- A saved war. Everything in it is checked: a file from another version, or one
-- that was changed by hand, is refused and a new war is offered instead.
---------------------------------------------------------------------------
local PHASES = { muster = true, attack = true, battle = true, occupy = true, finished = true }
local function whole(n, lo, hi) return type(n) == "number" and n >= lo and n <= hi and n % 1 == 0 end

function Solo.load(saved)
  if type(saved) ~= "table" or saved.v ~= 1 or type(saved.state) ~= "table" then return nil, "saved" end
  local options, key = configure({ mode = saved.mode, map = saved.map, races = saved.races, levels = saved.levels, humans = saved.humans })
  if not options then return nil, key end
  local s, seats = saved.state, #options.races
  if not PHASES[s.phase] or not whole(s.round, 1, 1e6) or not whole(s.seat, 1, seats) or not whole(s.seq, 0, 1e7)
    or not whole(s.trades, 0, 1e6) or type(s.spoils) ~= "table" or type(s.alive) ~= "table" or type(s.pos) ~= "table" then return nil, "state" end
  for id, z in pairs(data.ZONES) do
    local here = options.map == "world" or z.map == options.map
    local c = s.pos[id]
    if here and (type(c) ~= "table" or not whole(c.owner, 0, seats)
      or not whole(c.armies, s.phase == "occupy" and s.battle and s.battle.to == id and 0 or 1, 1e9)) then return nil, "board" end
    if not here and c ~= nil then return nil, "board" end
  end
  for id in pairs(s.pos) do if not data.ZONES[id] then return nil, "board" end end
  for i = 1, seats do
    if not whole(s.spoils[i], 0, 1e6) or type(s.alive[i]) ~= "boolean" then return nil, "state" end
  end
  if s.phase == "muster" and not whole(s.muster, 1, 1e9) then return nil, "state" end
  if s.phase == "battle" or s.phase == "occupy" then
    local b = s.battle
    if type(b) ~= "table" or not s.pos[b.from] or not s.pos[b.to] or not whole(b.attackMax, 1, 3) or not whole(b.defenseMax, 1, 3) then return nil, "state" end
    if s.phase == "occupy" and not whole(b.minimum, 1, 3) then return nil, "state" end
    if s.phase == "battle" and not whole(saved.attackN, 1, 3) then return nil, "state" end
  end
  if s.phase == "finished" and type(s.result) ~= "table" then return nil, "state" end
  if saved.mode == "secret" then
    if type(saved.orders) ~= "table" then return nil, "orders" end
    for i = 1, seats do if not data.REALMS[saved.orders[i]] then return nil, "orders" end end
  end
  return Solo.new({ mode = saved.mode, map = saved.map, races = saved.races, levels = saved.levels, humans = saved.humans,
    manualDefense = saved.manual == true }, saved)
end
