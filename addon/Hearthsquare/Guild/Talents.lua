-- Talents: the build a player plays, on their character page (docs/TALENTS-PLAN.md).
--   * My own build is read from the game (outside of fights), kept on my page and sent
--     with it to everybody who may see the page, while I share my talents.
--   * Another player's build arrives on their page and is cleaned here: nothing of it
--     survives unless it is named in Talents.Clean.
-- A build describes its own trees, so whoever looks needs nothing from the game about
-- another class's trees (the game only gives each spell's picture, name and tooltip):
--   { v = 1, g = 1 or 2 (the Primary or the Secondary build), id = the game's tree number,
--     t = { { n = the tree's name, gid = its group's number, c = talents, e = links } } }
--   c: ten letters per talent: column, row, points, most points (one base 36 digit each)
--      and the spell's number (six base 36 digits). In reading order: row by row.
--   e: four letters per link: the talent needed first and the talent it leads to, each as
--      its place in c (two base 36 digits).
--   { v = 1, off = true }: the owner keeps their talents private.
-- The switch "Share my talents" is a privacy switch of this computer only: it is not part
-- of the guild's privacy records (Core/Privacy.lua says why).
local _, HSQ = ...
local Talents = HSQ:NewModule("Talents")
local Util, L = HSQ.Util, HSQ.L

Talents.MAX_TREES = 4
Talents.MAX_NODES = 160   -- in all trees together
Talents.MAX_LINKS = 200
Talents.MAX_COL = 12
Talents.MAX_ROW = 16
Talents.MAX_RANK = 9
Talents.NAME_MAX = 40
Talents.NODE_W = 10
Talents.LINK_W = 4
-- Sharing starts once the player has seen the news of this version (its card names the
-- talents and carries the switch), or has moved the switch by hand.
Talents.NOTICE_VERSION = "1.1.0"

local NODE_W, LINK_W = Talents.NODE_W, Talents.LINK_W
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"

local function to36(n, width)
  local s = ""
  n = math.max(0, math.floor(n))
  repeat
    local d = n % 36
    s = DIGITS:sub(d + 1, d + 1) .. s
    n = (n - d) / 36
  until n == 0
  while #s < width do s = "0" .. s end
  return s
end
local function from36(s) return tonumber(s, 36) end
Talents.To36 = to36

-- A whole number within bounds, or nil.
local function whole(v, lo, hi)
  v = tonumber(v)
  if not v or v ~= v or v < lo or v > hi then return nil end
  return math.floor(v)
end

---------------------------------------------------------------------------
-- A build from somebody else
---------------------------------------------------------------------------
-- A tree's name: plain words, no colour or picture codes, or nothing.
local function cleanName(v)
  if type(v) ~= "string" then return nil end
  v = v:gsub("[%c|]", "")
  if v == "" or #v > Talents.NAME_MAX then return nil end
  return v
end

local function cleanTree(tr, left)
  if type(tr) ~= "table" or type(tr.c) ~= "string" then return nil end
  local c = tr.c
  local n = #c / NODE_W
  if n < 1 or n ~= math.floor(n) or n > left.nodes or c:find("[^0-9a-z]") then return nil end
  local taken = {}
  for i = 0, n - 1 do
    local at = i * NODE_W
    local col, row = from36(c:sub(at + 1, at + 1)), from36(c:sub(at + 2, at + 2))
    local rank, max = from36(c:sub(at + 3, at + 3)), from36(c:sub(at + 4, at + 4))
    if col < 1 or col > Talents.MAX_COL or row < 1 or row > Talents.MAX_ROW then return nil end
    if max < 1 or max > Talents.MAX_RANK or rank > max then return nil end
    local cell = row * 100 + col
    if taken[cell] then return nil end -- two talents never stand in one place
    taken[cell] = true
  end
  local out = { c = c, n = cleanName(tr.n), gid = whole(tr.gid, 1, 2147483647) }
  local e = tr.e
  if e ~= nil and e ~= "" then
    if type(e) ~= "string" then return nil end
    local m = #e / LINK_W
    if m ~= math.floor(m) or m > left.links or e:find("[^0-9a-z]") then return nil end
    for i = 0, m - 1 do
      local a, b = from36(e:sub(i * LINK_W + 1, i * LINK_W + 2)), from36(e:sub(i * LINK_W + 3, i * LINK_W + 4))
      if a < 1 or a > n or b < 1 or b > n or a == b then return nil end
    end
    out.e = e
    left.links = left.links - m
  end
  left.nodes = left.nodes - n
  return out
end

-- A clean copy of a page's talents part, or nil. One wrong letter and the whole part is
-- dropped: a build is shown as its owner's game gave it, or not at all.
function Talents.Clean(d)
  if type(d) ~= "table" then return nil end
  if d.off == true then return { v = 1, off = true } end
  if type(d.t) ~= "table" then return nil end
  local out = { v = 1, g = d.g == 2 and 2 or 1, id = whole(d.id, 1, 2147483647), t = {} }
  local left = { nodes = Talents.MAX_NODES, links = Talents.MAX_LINKS }
  for i = 1, Talents.MAX_TREES + 1 do
    local raw = d.t[i]
    if raw == nil then break end
    if i > Talents.MAX_TREES then return nil end
    local tr = cleanTree(raw, left)
    if not tr then return nil end
    out.t[i] = tr
  end
  if #out.t == 0 then return nil end
  return out
end

-- Are two clean builds the same?
function Talents.Same(a, b)
  if a == nil or b == nil then return a == b end
  if (a.off or false) ~= (b.off or false) then return false end
  if a.off then return true end
  if a.g ~= b.g or a.id ~= b.id or #a.t ~= #b.t then return false end
  for i, x in ipairs(a.t) do
    local y = b.t[i]
    if x.c ~= y.c or x.e ~= y.e or x.n ~= y.n or x.gid ~= y.gid then return false end
  end
  return true
end

---------------------------------------------------------------------------
-- A build, ready to show
---------------------------------------------------------------------------
-- A tree's name in my own language when my game knows the tree, else as its owner's
-- game named it.
function Talents.TreeName(build, tr, i)
  if build.id and tr.gid and _G.C_Traits and _G.C_Traits.GetGroupDisplayInfoByTreeID then
    local ok, infos = pcall(_G.C_Traits.GetGroupDisplayInfoByTreeID, build.id)
    if ok and type(infos) == "table" then
      for _, g in ipairs(infos) do
        if type(g) == "table" and not Util.IsSecret(g.groupID) and g.groupID == tr.gid then
          local name = not Util.IsSecret(g.displayName) and cleanName(g.displayName)
          if name then return name end
        end
      end
    end
  end
  return tr.n or string.format(L["Tree %d"], i)
end

-- The trees of a clean build: { name, points, cols, rows, nodes = { { col, row, rank,
-- max, spell } }, links = { { from = node, to = node } } }.
function Talents.Trees(build)
  local out = {}
  if type(build) ~= "table" or type(build.t) ~= "table" then return out end
  for i, tr in ipairs(build.t) do
    local tree = { name = Talents.TreeName(build, tr, i), points = 0, cols = 1, rows = 1, nodes = {}, links = {} }
    for at = 0, #tr.c - NODE_W, NODE_W do
      local node = {
        col = from36(tr.c:sub(at + 1, at + 1)), row = from36(tr.c:sub(at + 2, at + 2)),
        rank = from36(tr.c:sub(at + 3, at + 3)), max = from36(tr.c:sub(at + 4, at + 4)),
        spell = from36(tr.c:sub(at + 5, at + NODE_W)),
      }
      tree.nodes[#tree.nodes + 1] = node
      tree.points = tree.points + node.rank
      tree.cols, tree.rows = math.max(tree.cols, node.col), math.max(tree.rows, node.row)
    end
    for at = 0, #(tr.e or "") - LINK_W, LINK_W do
      local from, to = tree.nodes[from36(tr.e:sub(at + 1, at + 2))], tree.nodes[from36(tr.e:sub(at + 3, at + 4))]
      if from and to then tree.links[#tree.links + 1] = { from = from, to = to } end
    end
    out[i] = tree
  end
  return out
end

-- The build in words: the tree with the most points, the points of every tree
-- ("9 / 5 / 22"), the points spent, and the trees themselves. Nil when there is no build.
function Talents.Summary(build)
  local trees = Talents.Trees(build)
  if #trees == 0 then return nil end
  local best, parts, total = 1, {}, 0
  for i, t in ipairs(trees) do
    parts[i] = tostring(t.points)
    total = total + t.points
    if t.points > trees[best].points then best = i end
  end
  return trees[best].name, table.concat(parts, " / "), total, trees
end

-- The one line of the Profile tab: "Protection (9 / 5 / 22)". Nil without a build or points.
function Talents.Line(build)
  local name, points, total = Talents.Summary(build)
  if not name or total == 0 then return nil end
  return string.format("%s (%s)", name, points)
end

---------------------------------------------------------------------------
-- My own build, from the game
---------------------------------------------------------------------------
local function distinct(list, key)
  local seen, out = {}, {}
  for _, n in ipairs(list) do
    local v = n[key]
    if not seen[v] then seen[v] = true; out[#out + 1] = v end
  end
  table.sort(out)
  return out
end

-- The smallest step between two values of a sorted list (1 when there is only one).
local function stepOf(values)
  local step
  for i = 2, #values do
    local d = values[i] - values[i - 1]
    if d > 0 and (not step or d < step) then step = d end
  end
  return step or 1
end

local function placeOf(values)
  local at = {}
  for i, v in ipairs(values) do at[v] = i end
  return at
end

-- Turns the talents as the game gives them into a build.
--   nodes: { { id, x, y, rank, max, spell, gid, out = { ids this talent leads to } } }
--   names: [gid] = the tree's name. group: 1 or 2. treeID: the game's tree number.
--   order: [gid] = the tree's place in the game's own talent window (optional).
-- The trees are the groups the game's own talent window names; without any, the talents
-- make one tree. Columns and rows come from where the talents stand.
function Talents.Build(nodes, names, treeID, group, order)
  names, order = names or {}, order or {}
  local trees, byGid, loose = {}, {}, {}
  for _, n in ipairs(nodes) do
    if n.gid then
      local t = byGid[n.gid]
      if not t then
        t = { gid = n.gid, name = names[n.gid], nodes = {} }
        byGid[n.gid] = t
        trees[#trees + 1] = t
      end
      t.nodes[#t.nodes + 1] = n
    else
      loose[#loose + 1] = n
    end
  end
  if #trees == 0 then
    trees[1] = { nodes = loose }
    loose = {}
  end
  local function span(t)
    t.minX, t.maxX = math.huge, -math.huge
    for _, n in ipairs(t.nodes) do t.minX, t.maxX = math.min(t.minX, n.x), math.max(t.maxX, n.x) end
  end
  for _, t in ipairs(trees) do span(t) end
  -- a talent in no named tree joins the tree it stands closest to
  for _, n in ipairs(loose) do
    local best, bestD
    for _, t in ipairs(trees) do
      local d = (n.x < t.minX and t.minX - n.x) or (n.x > t.maxX and n.x - t.maxX) or 0
      if not bestD or d < bestD then best, bestD = t, d end
    end
    best.nodes[#best.nodes + 1] = n
  end
  for _, t in ipairs(trees) do span(t) end
  -- in the game's own order; where it gives none, from left to right
  table.sort(trees, function(a, b)
    local oa, ob = order[a.gid or 0] or math.huge, order[b.gid or 0] or math.huge
    if oa ~= ob then return oa < ob end
    if a.minX ~= b.minX then return a.minX < b.minX end
    return (a.gid or 0) < (b.gid or 0)
  end)
  while #trees > Talents.MAX_TREES do trees[#trees] = nil end

  -- rows count from the highest talent of all trees, so the trees stand level
  local all = {}
  for _, t in ipairs(trees) do for _, n in ipairs(t.nodes) do all[#all + 1] = n end end
  local xs, ys = distinct(all, "x"), distinct(all, "y")
  local stepX, stepY, minY = stepOf(xs), stepOf(ys), ys[1] or 0
  local rowAt = placeOf(ys)

  local budget = Talents.MAX_NODES
  local out = { v = 1, g = group == 2 and 2 or 1, id = treeID, t = {} }
  for _, t in ipairs(trees) do
    local colAt = placeOf(distinct(t.nodes, "x"))
    local function place(byStep)
      local fits = true
      for _, n in ipairs(t.nodes) do
        if byStep then
          n.col = math.floor((n.x - t.minX) / stepX + 0.5) + 1
          n.row = math.floor((n.y - minY) / stepY + 0.5) + 1
        else
          n.col, n.row = colAt[n.x], rowAt[n.y]
        end
        if n.col > Talents.MAX_COL or n.row > Talents.MAX_ROW then fits = false end
      end
      return fits
    end
    -- where the talents stand, in steps; if they do not stand on steps, in their order
    if not place(true) then place(false) end
    table.sort(t.nodes, function(a, b)
      if a.row ~= b.row then return a.row < b.row end
      if a.col ~= b.col then return a.col < b.col end
      return a.id < b.id
    end)
    local kept, cells, index = {}, {}, {}
    for _, n in ipairs(t.nodes) do
      local cell = n.row * 100 + n.col
      if n.col <= Talents.MAX_COL and n.row <= Talents.MAX_ROW and not cells[cell] and #kept < budget and #kept < 1295 then
        cells[cell] = true
        kept[#kept + 1] = n
        index[n.id] = #kept
      end
    end
    budget = budget - #kept
    if #kept > 0 then
      local c, e = {}, {}
      for i, n in ipairs(kept) do
        local max = math.max(1, math.min(Talents.MAX_RANK, n.max))
        local rank = math.max(0, math.min(max, n.rank))
        c[i] = to36(n.col, 1) .. to36(n.row, 1) .. to36(rank, 1) .. to36(max, 1) .. to36(n.spell % 2176782336, 6)
      end
      for i, n in ipairs(kept) do
        for _, to in ipairs(n.out or {}) do
          if index[to] and index[to] ~= i then e[#e + 1] = to36(i, 2) .. to36(index[to], 2) end
        end
      end
      while #e > Talents.MAX_LINKS do e[#e] = nil end
      out.t[#out.t + 1] = { n = cleanName(t.name), gid = t.gid, c = table.concat(c), e = #e > 0 and table.concat(e) or nil }
    end
  end
  return Talents.Clean(out)
end

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a = pcall(fn, ...)
  if ok then return a end
  return nil
end

-- Reads the build I play now. Everything the game hides ("secret" values) stops the
-- read: a build is whole or it is not taken.
local function read()
  local T, SI, CT = _G.C_Traits, _G.C_SpecializationInfo, _G.C_ClassTalents
  if not (T and T.GetConfigInfo and T.GetTreeNodes and T.GetNodeInfo) then return nil, "none" end
  local hid = false
  local function num(v)
    if Util.IsSecret(v) then hid = true; return nil end
    if type(v) ~= "number" or v ~= v then return nil end
    return v
  end
  local group = num(call(SI and _G.C_SpecializationInfo.GetActiveSpecGroup))
  local config = group and num(call(_G.C_SpecializationInfo.GetCombatConfigIDForSpecGroup, group))
  if not config then config = num(call(CT and _G.C_ClassTalents.GetActiveConfigID)) end
  if not config then return nil, hid and "hidden" or "none" end
  local info = call(_G.C_Traits.GetConfigInfo, config)
  local treeID = type(info) == "table" and not Util.IsSecret(info.treeIDs) and type(info.treeIDs) == "table" and num(info.treeIDs[1])
  if not treeID then return nil, hid and "hidden" or "none" end
  local ids = call(_G.C_Traits.GetTreeNodes, treeID)
  if type(ids) ~= "table" then return nil, "none" end

  local known, names, order = {}, {}, {}
  local groups = call(_G.C_Traits.GetGroupDisplayInfoByTreeID, treeID)
  for _, g in ipairs(type(groups) == "table" and groups or {}) do
    local gid = type(g) == "table" and num(g.groupID)
    if gid then
      known[gid] = true
      if type(g.displayName) == "string" and not Util.IsSecret(g.displayName) then names[gid] = g.displayName end
      order[gid] = num(g.orderIndex)
    end
  end

  local nodes = {}
  for _, id in ipairs(ids) do
    local nodeID = num(id)
    local n = nodeID and call(_G.C_Traits.GetNodeInfo, config, nodeID)
    if type(n) == "table" then
      if Util.IsSecret(n.isVisible) then hid = true end
      local x, y, max = num(n.posX), num(n.posY), num(n.maxRanks)
      if not hid and n.isVisible ~= false and x and y and max and max >= 1 then
        local rank = num(n.activeRank) or num(n.currentRank) or num(n.ranksPurchased) or 0
        local entry = type(n.activeEntry) == "table" and num(n.activeEntry.entryID)
        if not entry and type(n.entryIDs) == "table" then entry = num(n.entryIDs[1]) end
        local spell = 0
        if entry then
          local e = call(_G.C_Traits.GetEntryInfo, config, entry)
          local defID = type(e) == "table" and num(e.definitionID)
          local def = defID and call(_G.C_Traits.GetDefinitionInfo, defID)
          if type(def) == "table" then spell = num(def.spellID) or num(def.overriddenSpellID) or 0 end
        end
        local gid
        for _, g in ipairs(type(n.groupIDs) == "table" and n.groupIDs or {}) do
          local v = num(g)
          if v and known[v] then gid = v; break end
        end
        local out = {}
        for _, edge in ipairs(type(n.visibleEdges) == "table" and n.visibleEdges or {}) do
          local to = type(edge) == "table" and num(edge.targetNode)
          if to then out[#out + 1] = to end
        end
        nodes[#nodes + 1] = { id = nodeID, x = x, y = y, rank = rank, max = max, spell = spell, gid = gid, out = out }
      end
    end
  end
  if hid then return nil, "hidden" end
  if #nodes == 0 then return nil, "none" end
  local build = Talents.Build(nodes, names, treeID, group, order)
  if not build then return nil, "none" end
  return build
end

-- My build as the game has it now, or nil and why: "fight" (never read in a fight),
-- "hidden" (the game hid a value), "none" (nothing to read), "error".
function Talents:Read()
  if _G.InCombatLockdown and InCombatLockdown() then return nil, "fight" end
  local ok, build, why = pcall(read)
  if not ok then return nil, "error", build end
  return build, why
end

-- My build: read now when the game lets me (at most every few seconds: a page asks
-- for it on every redraw), else the last one read.
Talents.READ_GAP = 5
function Talents:Mine()
  local now = GetTime()
  if not (self.mine and self.readAt and type(now) == "number" and now - self.readAt < Talents.READ_GAP) then
    local build = self:Read()
    if build then self.mine, self.readAt = build, type(now) == "number" and now or nil end
  end
  if self.mine then return self.mine end
  local page = HSQ.Pages and HSQ.Pages:Mine()
  return page and Talents.Clean(page.talents) or nil
end

-- A player's build: mine from the game, anybody else's from the copy of their page.
function Talents:Of(name)
  if not name then return nil end
  if name == HSQ.Members.me then return self:Mine() end
  local page = HSQ.Pages and HSQ.Pages:Cached(name)
  return type(page) == "table" and Talents.Clean(page.talents) or nil
end

---------------------------------------------------------------------------
-- Sharing
---------------------------------------------------------------------------
-- Has the player seen the news that names the talents, or moved the switch themselves?
function Talents:Noticed()
  local char = HSQ.DB and HSQ.DB.char
  if char and char.talentsChosen == true then return true end
  local WN = HSQ.WhatsNew
  local seen = WN and WN.Seen and WN:Seen()
  return type(seen) == "string" and WN.CompareVersions(seen, Talents.NOTICE_VERSION) >= 0
end

-- May my talents leave this computer?
function Talents:MayShare()
  return HSQ.Privacy:Allows("talents") and self:Noticed()
end

-- What my page carries for whoever may see it: the build, a note that I keep it
-- private (only when I switched it off myself), or nothing.
function Talents:Outgoing(build)
  if self:MayShare() then return Talents.Clean(build) end
  if not HSQ.Privacy:Wants("talents") then return { v = 1, off = true } end
  return nil
end

-- Reads my build and puts it on my page when it changed. why = "quiet": at login, the
-- build goes out with the profile that is sent then anyway.
function Talents:Refresh(why)
  local build, err, text = self:Read()
  self.lastWhy, self.lastError = err, text
  if not build then
    if err == "fight" then self.pending = true end
    return false
  end
  self.pending = false
  self.mine, self.readAt = build, GetTime()
  local Pages = HSQ.Pages
  if not (Pages and Pages.SetTalents) or not (HSQ.DB and HSQ.DB.char) then return false end
  if Talents.Same(Talents.Clean(Pages:Mine().talents), build) then return false end
  -- a build that is not shared changes nothing anybody else may see: no word to the guild
  if not self:MayShare() then why = "quiet" end
  Pages:SetTalents(build, why)
  return true
end

-- What was read, for one screenshot (/hsq talents).
function Talents:Report()
  local out = {}
  local build, why, text = self:Read()
  if build then
    local name, points, total, trees = Talents.Summary(build)
    local count = 0
    for _, t in ipairs(trees) do count = count + #t.nodes end
    out[#out + 1] = string.format(L["Talents read from the game: %s %s, %d points spent."], name, points, total)
    out[#out + 1] = string.format(L["%d talents in %d trees, the %s build."], count, #trees,
      build.g == 2 and L["Secondary"] or L["Primary"])
    for _, t in ipairs(trees) do
      out[#out + 1] = string.format("  %s: %d, %d x %d", t.name, t.points, t.cols, t.rows)
    end
  else
    local reason = { fight = L["not read in a fight"], hidden = L["the game hides them right now"], none = L["the game gave nothing to read"] }
    out[#out + 1] = string.format(L["Talents: %s."], reason[why] or L["the game gave nothing to read"])
    if text then out[#out + 1] = tostring(text):sub(1, 200) end
  end
  out[#out + 1] = self:MayShare() and L["Your talents are shared with everybody who may see your page."]
    or L["Your talents are not shared."]
  return out
end

function Talents:OnEnable()
  local waiting = false
  local function later(delay, why)
    if waiting then return end
    waiting = true
    C_Timer.After(delay, function()
      waiting = false
      Talents:Refresh(why)
    end)
  end
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", function() later(8, "quiet") end)
  HSQ:OnWoW("TRAIT_CONFIG_UPDATED", function() later(3) end)
  HSQ:OnWoW("ACTIVE_TALENT_GROUP_CHANGED", function() later(3) end)
  HSQ:OnWoW("ACTIVE_COMBAT_CONFIG_CHANGED", function() later(3) end)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function() if Talents.pending then later(2) end end)

  -- the page goes out anew when sharing starts or stops, so the copies others hold follow
  local was = self:MayShare()
  local function follow()
    local now = Talents:MayShare()
    if now == was then return end
    was = now
    local Pages = HSQ.Pages
    if not (Pages and Pages.SetTalents and HSQ.DB and HSQ.DB.char) then return end
    Pages:SetTalents(Talents.mine or Pages:Mine().talents)
  end
  HSQ:On("SETTING_CHANGED", function(key)
    if key == "share.talents" then
      -- moving the switch by hand is the player's own choice
      if HSQ.DB and HSQ.DB.char then HSQ.DB.char.talentsChosen = true end
    end
    if key == "share.talents" or key == "*" then follow() end
  end)
  HSQ:On("WHATSNEW_CHANGED", follow)
  HSQ:On("PRIVACY_CONFIRMED", follow)
end

HSQ:RegisterSlash("talents", function()
  for _, line in ipairs(Talents:Report()) do HSQ:Print(line) end
end, L["what Hearthsquare read of your talents"])
