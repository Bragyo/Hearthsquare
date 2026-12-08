-- Contracts (posted in the Barracks: "help me with Scholomance") and crafting
-- orders (in Artisan's Row). Both pay Crowns: the guild's reward plus any bounty
-- the poster adds from their own Crowns, held aside until the job is done.
local _, HSQ = ...
local Contracts = HSQ:NewModule("Contracts")
local Ledger, Util, L = HSQ.Ledger, HSQ.Util, HSQ.L

Contracts.CATEGORIES = { "dungeon", "quest", "attune", "other" }
Contracts.CATEGORY_LABEL = { dungeon = "Dungeon run", quest = "Quest or escort", attune = "Attunement help", other = "Other help" }

local function selfKind(kind, extra)
  Ledger:RegisterKind(kind, {
    right = "self",
    validate = function(d, author)
      if type(d) ~= "table" or type(d.id) ~= "string" then return false end
      return extra(d, author)
    end,
  })
end
local function nonneg(n) return n == nil or (type(n) == "number" and n >= 0 and n <= 100000) end

selfKind("contract", function(d, a) return d.by == a and type(d.title) == "string" and #d.title <= 80 and Contracts.CATEGORY_LABEL[d.cat] ~= nil and nonneg(d.bounty) end)
selfKind("ctaccept", function(d, a) return d.name == a end)
selfKind("ctdone", function(d, a) return d.by == a and type(d.helpers) == "table" end)
selfKind("ctcancel", function(d, a) return d.by == a end)
selfKind("craft", function(d, a) return d.by == a and type(d.what) == "string" and #d.what <= 200 and nonneg(d.reward) end)
selfKind("craftaccept", function(d, a) return d.name == a end)
selfKind("craftdone", function(d, a) return d.by == a and type(d.crafter) == "string" end)
selfKind("craftcancel", function(d, a) return d.by == a end)

local MAX_HELPERS = 40

-- The helpers a "done" record may name: players who took the job, each once,
-- never the poster. (Each helper is paid the guild's reward, so a made-up or
-- repeated name would be paid for nothing.)
local function helpersOf(it, d)
  local named = type(d.helpers) == "table" and d.helpers or (d.crafter ~= nil and { d.crafter }) or {}
  local out, seen = {}, {}
  for _, h in ipairs(named) do
    if #out >= MAX_HELPERS then break end
    if type(h) == "string" and h ~= it.by and it.accepted[h] and not seen[h] then
      seen[h] = true
      out[#out + 1] = h
    end
  end
  return out
end

-- The jobs as the records alone tell them (nothing is asked of the Crowns
-- book here, so the book itself can use it):
--   it.done        = { helpers, grouped, at } once the poster confirmed helpers
--   it.cancelAsked = the poster wrote a cancel
-- Which of the two holds when both are there depends on whether the job was
-- paid before the cancel, and only the Crowns book knows the order: it decides
-- (Crowns:Book), and build() below reads the state from it.
local function collect(kind, acceptKind, doneKind, cancelKind)
  local items = {}
  -- an id belongs to the first record that used it: a later record with the
  -- same id (from anyone) changes nothing
  for _, e in ipairs(Ledger:Entries(kind)) do
    if not items[e.d.id] then
      local d = Util.DeepCopy(e.d)
      d.t, d.accepted, d.status, d.done, d.cancelAsked = e.t, {}, "open", nil, nil
      items[d.id] = d
    end
  end
  for _, e in ipairs(Ledger:Entries(acceptKind)) do
    local it = items[e.d.id]
    if it and type(e.d.name) == "string" then it.accepted[e.d.name] = true end
  end
  for _, e in ipairs(Ledger:Entries(cancelKind)) do
    local it = items[e.d.id]
    if it and it.by == e.d.by then it.cancelAsked = true end
  end
  for _, e in ipairs(Ledger:Entries(doneKind)) do
    local it = items[e.d.id]
    -- only the poster can mark it done, and only for helpers who took it; the
    -- first such record stands
    if it and it.by == e.d.by and not it.done then
      local helpers = helpersOf(it, e.d)
      if #helpers > 0 then it.done = { helpers = helpers, grouped = e.d.grouped, at = e.t } end
    end
  end
  return items
end

-- For the Crowns book: who a job's payout may go to.
--   { ["ct:<id>" or "cr:<id>"] = { by = poster, cat, craft, helpers = { names } or nil } }
function Contracts.Facts()
  if Contracts.facts and Contracts.factsVersion == Ledger.version then return Contracts.facts end
  local out = {}
  for id, it in pairs(collect("contract", "ctaccept", "ctdone", "ctcancel")) do
    out["ct:" .. id] = { by = it.by, cat = it.cat, helpers = it.done and it.done.helpers }
  end
  for id, it in pairs(collect("craft", "craftaccept", "craftdone", "craftcancel")) do
    out["cr:" .. id] = { by = it.by, craft = true, helpers = it.done and it.done.helpers }
  end
  Contracts.facts, Contracts.factsVersion = out, Ledger.version
  return out
end

local function build(kind, acceptKind, doneKind, cancelKind, prefix)
  local items = collect(kind, acceptKind, doneKind, cancelKind)
  for id, d in pairs(items) do
    -- the bounty or reward that was really set aside (0 when the poster did not have it)
    local funded = HSQ.Crowns:Funded(prefix .. id)
    if kind == "craft" then d.reward = funded else d.bounty = funded end
    -- paid stays paid, whatever the poster writes afterwards; a cancel before
    -- the payout holds, also over a confirmation
    if d.done and HSQ.Crowns:Paid(prefix .. id) then d.status = "paid"
    elseif d.cancelAsked then d.status = "cancelled"
    elseif d.done then d.status = "done" end
    if d.done and d.status ~= "cancelled" then
      d.helpers, d.grouped, d.doneAt = d.done.helpers, d.done.grouped, d.done.at
    end
    d.done, d.cancelAsked = nil, nil
  end
  local out = {}
  for _, it in pairs(items) do out[#out + 1] = it end
  table.sort(out, function(a, b) return a.t > b.t end)
  return out
end

function Contracts:All() return build("contract", "ctaccept", "ctdone", "ctcancel", "ct:") end
function Contracts:CraftOrders() return build("craft", "craftaccept", "craftdone", "craftcancel", "cr:") end

-- Crowns set aside: open/done-but-unpaid bounties and rewards. { name, amount }
function Contracts:Held()
  local out = {}
  for _, c in ipairs(self:All()) do
    if (c.status == "open" or c.status == "done") and (c.bounty or 0) > 0 then out[#out + 1] = { name = c.by, amount = c.bounty } end
  end
  for _, c in ipairs(self:CraftOrders()) do
    if (c.status == "open" or c.status == "done") and (c.reward or 0) > 0 then out[#out + 1] = { name = c.by, amount = c.reward } end
  end
  return out
end

function Contracts:Post(title, cat, where, bounty)
  bounty = math.max(0, math.floor(bounty or 0))
  if bounty > 0 and HSQ.Crowns:Available(HSQ.Members.me) < bounty then return nil, L["Not enough Crowns for that bounty."] end
  return Ledger:Add("contract", { id = Util.NewId("k"), by = HSQ.Members.me, title = title, cat = cat, where = where, bounty = bounty })
end

function Contracts:Accept(id) return Ledger:Add("ctaccept", { id = id, name = HSQ.Members.me }) end
function Contracts:Cancel(id) return Ledger:Add("ctcancel", { id = id, by = HSQ.Members.me }) end

-- The poster confirms; Hearthsquare notes whether the helpers are in their group right now.
function Contracts:Complete(id, helpers)
  local group = {}
  for _, n in ipairs(HSQ.Raids.GroupNames()) do group[n] = true end
  local grouped = true
  for _, n in ipairs(helpers) do if not group[n] then grouped = false end end
  return Ledger:Add("ctdone", { id = id, by = HSQ.Members.me, helpers = helpers, grouped = grouped })
end

function Contracts:PostCraft(what, reward)
  reward = math.max(0, math.floor(reward or 0))
  if reward > 0 and HSQ.Crowns:Available(HSQ.Members.me) < reward then return nil, L["Not enough Crowns for that reward."] end
  return Ledger:Add("craft", { id = Util.NewId("w"), by = HSQ.Members.me, what = what, reward = reward })
end
function Contracts:AcceptCraft(id) return Ledger:Add("craftaccept", { id = id, name = HSQ.Members.me }) end
function Contracts:CancelCraft(id) return Ledger:Add("craftcancel", { id = id, by = HSQ.Members.me }) end
function Contracts:CompleteCraft(id, crafter) return Ledger:Add("craftdone", { id = id, by = HSQ.Members.me, crafter = crafter }) end

-- How often these two players rewarded each other this week (anti-abuse).
function Contracts:PairCount(a, b)
  local n, now = 0, Util.Now()
  for _, c in ipairs(self:All()) do
    if c.doneAt and now - c.doneAt < 7 * 86400 and c.by == a then
      for _, h in ipairs(c.helpers or {}) do if h == b then n = n + 1 end end
    end
  end
  return n
end

-- The Crowns a finished job pays: guild reward per helper plus the bounty split.
function Contracts.Payout(job, cfg, isCraft)
  -- each helper once, however often the list names them
  local helpers, seen = {}, {}
  for _, h in ipairs(job.helpers or {}) do
    if type(h) == "string" and not seen[h] then seen[h] = true; helpers[#helpers + 1] = h end
  end
  if #helpers == 0 then return {} end
  local deltas = {}
  local base = isCraft and (cfg.craft or 0) or ((cfg.contract or {})[job.cat] or 0)
  local bounty = (isCraft and job.reward or job.bounty) or 0
  local share = math.floor(bounty / #helpers)
  for _, h in ipairs(helpers) do deltas[h] = (deltas[h] or 0) + base + share end
  if bounty > 0 then deltas[job.by] = (deltas[job.by] or 0) - share * #helpers end
  return deltas
end

-- An officer pays a finished job.
function Contracts:Pay(job, isCraft)
  local deltas = Contracts.Payout(job, HSQ.Crowns:Config(), isCraft)
  if not next(deltas) then return nil end
  local why = isCraft and string.format(L["Crafting order: %s"], job.what) or string.format(L["Contract: %s"], job.title)
  return HSQ.Crowns:Award(deltas, why, (isCraft and "cr:" or "ct:") .. job.id)
end

function Contracts:OnEnable()
  HSQ.OfficerQueue = HSQ.OfficerQueue or {}
  table.insert(HSQ.OfficerQueue, function()
    if not HSQ.Permissions:Can("store.manage") then return nil end
    local items = {}
    local limit = HSQ.Crowns:Config().pairLimit or 3
    for _, c in ipairs(Contracts:All()) do
      if c.status == "done" then
        local flags = {}
        if not c.grouped then flags[#flags + 1] = L["not grouped when confirmed"] end
        for _, h in ipairs(c.helpers or {}) do
          if Contracts:PairCount(c.by, h) > limit then flags[#flags + 1] = string.format(L["%s and %s reward each other often"], c.by, h) end
        end
        items[#items + 1] = string.format("%s: %s -> %s%s", c.by, c.title, table.concat(c.helpers or {}, ", "),
          #flags > 0 and (" |cffffd040(" .. table.concat(flags, "; ") .. ")|r") or "")
      end
    end
    for _, c in ipairs(Contracts:CraftOrders()) do
      if c.status == "done" then items[#items + 1] = string.format("%s: %s %s %s", c.by, L["crafting order"], c.what, table.concat(c.helpers or {}, ", ")) end
    end
    return L["Contracts and crafting orders to pay (Barracks > Contracts)"], items
  end)
end
