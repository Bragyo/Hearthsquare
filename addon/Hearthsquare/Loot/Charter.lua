-- The Loot Charter: an ordered list of rules, "when the item is X, use style Y".
-- The first rule that matches decides. Guilds start from a bundle and adjust it.
local _, HSQ = ...
local Charter = HSQ:NewModule("Charter")
local Ledger, L = HSQ.Ledger, HSQ.L

-- Styles a rule can use (decided by HSQ.Decide).
Charter.STYLES = {
  roll = "Open roll", plusone = "Roll with +1s", boosted = "Boosted roll", sr = "Reservers roll",
  hard = "Hard reserve", wm = "Warmarks", council = "Loot council", prio = "Priority list",
  give = "Give to a named player", group = "The game's group loot",
}
Charter.TYPES = { "weapon", "armor", "trinket", "ring", "neck", "cloak", "recipe", "mount", "pet", "token", "boe", "quest", "material" }
Charter.TYPE_LABEL = {
  weapon = "a weapon", armor = "armor", trinket = "a trinket", ring = "a ring", neck = "a necklace",
  cloak = "a cloak", recipe = "a recipe", mount = "a mount", pet = "a pet", token = "a tier token",
  boe = "Bind on Equip", quest = "a quest item", material = "a crafting material",
}
Charter.QUALITY_LABEL = { [0] = "Poor", "Common", "Uncommon", "Rare", "Epic", "Legendary" }

-- Ready-made charters (see LOOT-SYSTEM.md). Each is just a list of rules.
local TAIL = {
  { match = { types = { "mount", "pet" } }, style = "roll", label = "Mounts and pets: open roll for everyone" },
  { match = { types = { "boe" }, quality = { min = 4 } }, style = "give", opts = { to = "banker" }, label = "Bind on Equip epics: guild bank" },
  { match = { quality = { max = 2 } }, style = "give", opts = { to = "disenchanter" }, label = "Uncommon and below: disenchanter" },
}
local function bundle(name, preset, middle)
  local rules = {
    { match = { quality = { min = 5 } }, style = "council", label = "Legendaries: loot council" },
    { match = { hard = true }, style = "hard", label = "Hard-reserved items: go to the named player" },
  }
  for _, r in ipairs(middle) do rules[#rules + 1] = r end
  return { name = name, preset = preset, rules = rules }
end

Charter.BUNDLES = {
  sr_wm = bundle("Soft reserve + Warmarks", "sr_wm", {
    { match = { reserved = true }, style = "sr", opts = { bonus = 10 }, label = "Reserved items: reservers roll (+10 for each raid you kept the reserve)" },
    { match = { types = { "recipe" } }, style = "roll", label = "Recipes: open roll" },
    TAIL[1], TAIL[2], TAIL[3],
    { match = {}, style = "wm", label = "Everything else: main spec, most Warmarks wins and pays the price. Off spec: free roll" },
  }),
  sr_roll = bundle("Soft reserve + rolls", nil, {
    { match = { reserved = true }, style = "sr", label = "Reserved items: reservers roll" },
    TAIL[1], TAIL[3],
    { match = {}, style = "roll", label = "Everything else: open roll (main spec before off spec)" },
  }),
  plusone = bundle("Open rolls with +1s", nil, {
    TAIL[1], TAIL[3],
    { match = {}, style = "plusone", label = "Everything: roll, players with fewer wins this raid go first" },
  }),
  council = bundle("Loot council", nil, {
    TAIL[3],
    { match = {}, style = "council", label = "Everything: loot council decides" },
  }),
  ratio = bundle("EPGP-style", "ratio", {
    TAIL[1], TAIL[3],
    { match = {}, style = "wm", label = "Everything: highest earn/spend ratio wins and the price is added to their spending" },
  }),
  bid = bundle("DKP-style bidding", "bid", {
    TAIL[1], TAIL[3],
    { match = {}, style = "wm", label = "Everything: sealed bids, the winner pays the second-highest bid + 1" },
  }),
  prio = bundle("Priority lists", nil, {
    TAIL[1], TAIL[3],
    { match = {}, style = "prio", opts = { fallback = "roll" }, label = "Everything: officers' priority list, then an open roll" },
  }),
}
Charter.BUNDLE_ORDER = { "sr_wm", "sr_roll", "plusone", "council", "ratio", "bid", "prio" }

-- A saved charter is read by every loot master's client when an item goes
-- up, so its whole shape is checked: a record that counts is safe to match.
local function numbers(t, max)
  if type(t) ~= "table" then return false end
  local n = 0
  for k, v in pairs(t) do
    n = n + 1
    if n > max or type(k) ~= "number" or type(v) ~= "number" or v ~= v then return false end
  end
  return true
end
local function words(t, max)
  if type(t) ~= "table" then return false end
  local n = 0
  for k, v in pairs(t) do
    n = n + 1
    if n > max or type(k) ~= "number" or type(v) ~= "string" or #v > 40 then return false end
  end
  return true
end
local function optNumber(v) return v == nil or (type(v) == "number" and v == v) end
local function validMatch(m)
  if m == nil then return true end
  if type(m) ~= "table" then return false end
  if m.quality ~= nil and not (type(m.quality) == "table" and optNumber(m.quality.min) and optNumber(m.quality.max)) then return false end
  if m.types ~= nil and not words(m.types, 20) then return false end
  if m.slots ~= nil and not words(m.slots, 30) then return false end
  if m.items ~= nil and not numbers(m.items, 100) then return false end
  if m.bosses ~= nil and not numbers(m.bosses, 100) then return false end
  return optNumber(m.ilvlMin) and optNumber(m.ilvlMax)
end
local function validRule(r)
  if type(r) ~= "table" or type(r.style) ~= "string" or #r.style > 16 or not validMatch(r.match) then return false end
  if r.label ~= nil and (type(r.label) ~= "string" or #r.label > 200) then return false end
  if r.opts ~= nil then
    if type(r.opts) ~= "table" then return false end
    local o = r.opts
    if not optNumber(o.bonus) or (o.bonus ~= nil and math.abs(o.bonus) > 1000) then return false end
    for _, key in ipairs({ "to", "fallback", "preset" }) do
      if o[key] ~= nil and (type(o[key]) ~= "string" or #o[key] > HSQ.Util.NAME_MAX) then return false end
    end
  end
  return true
end
function Charter.Valid(d)
  if type(d) ~= "table" or type(d.id) ~= "string" or #d.id > 40 or type(d.rules) ~= "table" then return false end
  if d.name ~= nil and (type(d.name) ~= "string" or #d.name > 80) then return false end
  if d.preset ~= nil and (type(d.preset) ~= "string" or #d.preset > 16) then return false end
  local n = 0
  for k, rule in pairs(d.rules) do
    n = n + 1
    if n > 40 or type(k) ~= "number" or not validRule(rule) then return false end
  end
  return n == #d.rules
end

Ledger:RegisterKind("charter", {
  right = "loot.run",
  validate = Charter.Valid,
})

-- A charter by id: "bundle:<key>" or a guild's own saved charter.
function Charter:Get(id)
  if type(id) == "string" and id:sub(1, 7) == "bundle:" then return Charter.BUNDLES[id:sub(8)] end
  local e = Ledger:Latest("charter", "id")[id]
  return e and e.d or Charter.BUNDLES.sr_wm
end

function Charter:ForTeam(teamId)
  local t = HSQ.Teams:Get(teamId)
  return self:Get(t and t.charter or "bundle:sr_wm")
end

-- Does a charter have a Warmarks rule? (Display only: the rules decide loot.)
function Charter.UsesWarmarks(charter)
  if type(charter) ~= "table" or type(charter.rules) ~= "table" then return false end
  for _, rule in ipairs(charter.rules) do
    if type(rule) == "table" and rule.style == "wm" then return true end
  end
  return false
end

function Charter:Save(charter)
  charter.id = charter.id or HSQ.Util.NewId("c")
  return Ledger:Add("charter", charter)
end

---------------------------------------------------------------------------
-- Matching (pure)
--   item: from HSQ.Items.Describe
--   ctx:  { reserved = bool, hard = bool, boss = encounterID }
---------------------------------------------------------------------------
local function matches(m, item, ctx)
  if m.reserved and not ctx.reserved then return false end
  if m.hard and not ctx.hard then return false end
  if m.quality then
    if item.quality == nil then return false end -- not known yet: no quality rule applies
    local q = item.quality
    if m.quality.min and q < m.quality.min then return false end
    if m.quality.max and q > m.quality.max then return false end
  end
  if m.types then
    local any = false
    for _, t in ipairs(m.types) do if item.tags and item.tags[t] then any = true end end
    if not any then return false end
  end
  if m.slots then
    local any = false
    for _, s in ipairs(m.slots) do if item.loc == s then any = true end end
    if not any then return false end
  end
  if m.items then
    local any = false
    for _, id in ipairs(m.items) do if item.id == id then any = true end end
    if not any then return false end
  end
  if m.bosses then
    local any = false
    for _, b in ipairs(m.bosses) do if ctx.boss == b then any = true end end
    if not any then return false end
  end
  if m.ilvlMin and (item.ilvl or 0) < m.ilvlMin then return false end
  if m.ilvlMax and (item.ilvl or 0) > m.ilvlMax then return false end
  return true
end
Charter.Matches = matches

-- The rule (and its position) that applies to an item.
function Charter.Evaluate(charter, item, ctx)
  ctx = ctx or {}
  for i, rule in ipairs(charter.rules or {}) do
    if matches(rule.match or {}, item, ctx) then return rule, i end
  end
  return { style = "roll", label = L["Open roll"] }, 0
end

-- A plain sentence for the rules card, for rules without a label: what the
-- rule is about, then how the item is handed out, with the rule's own number
-- or name where its style takes one.
function Charter.Describe(rule)
  if rule.label then return L[rule.label] end
  local m = rule.match or {}
  local parts = {}
  if m.types then
    local names = {}
    for _, t in ipairs(m.types) do names[#names + 1] = L[Charter.TYPE_LABEL[t] or t] end
    parts[#parts + 1] = table.concat(names, " / ")
  end
  local function quality(q) return L[Charter.QUALITY_LABEL[q] or tostring(q)] end
  if m.quality and m.quality.min then parts[#parts + 1] = quality(m.quality.min) .. "+" end
  if m.quality and m.quality.max then parts[#parts + 1] = string.format(L["%s and below"], quality(m.quality.max)) end
  if m.reserved then parts[#parts + 1] = L["reserved"] end
  if m.hard then parts[#parts + 1] = L["hard-reserved"] end
  local when = #parts > 0 and table.concat(parts, ", ") or L["Anything else"]
  local how = L[Charter.STYLES[rule.style] or rule.style]
  local o = type(rule.opts) == "table" and rule.opts or {}
  if rule.style == "sr" and type(o.bonus) == "number" and o.bonus > 0 then
    how = how .. " (" .. string.format(L["+%d for each raid you kept the reserve"], o.bonus) .. ")"
  elseif rule.style == "give" and type(o.to) == "string" and o.to ~= "" then
    how = (o.to == "banker" and L["Guild bank"]) or (o.to == "disenchanter" and L["Disenchanter"])
      or string.format(L["goes to %s"], o.to)
  elseif rule.style == "prio" and type(o.fallback) == "string" and Charter.STYLES[o.fallback] then
    how = string.format(L["%s, then %s"], how, L[Charter.STYLES[o.fallback]])
  end
  return when .. ": " .. how
end

---------------------------------------------------------------------------
-- The editor's choices (pure). What the Loot Charter tab offers for a rule, and
-- the rule each choice makes. Every rule made here has a shape the validator
-- above already takes: the editor sends nothing new.
---------------------------------------------------------------------------
Charter.MAX_RULES = 40   -- as the validator counts them
Charter.MAX_NAME = 80    -- bytes, as the validator counts them
Charter.MAX_BONUS = 1000 -- as the validator allows

-- "When the item is": anything, a reserve, or a kind of item.
Charter.KIND_LABEL = {
  any = "Anything", reserved = "reserved", hard = "hard-reserved", mountpet = "a mount or a pet",
}
function Charter.Kinds()
  local out = {}
  for _, k in ipairs({ "any", "reserved", "hard" }) do out[#out + 1] = { value = k, label = Charter.KIND_LABEL[k] } end
  for _, t in ipairs(Charter.TYPES) do out[#out + 1] = { value = t, label = Charter.TYPE_LABEL[t] } end
  out[#out + 1] = { value = "mountpet", label = Charter.KIND_LABEL.mountpet }
  return out
end
-- "And its quality is"
Charter.QUALITIES = {
  { value = "any", label = "Any quality" },
  { value = "max2", label = "Uncommon and below", max = 2 },
  { value = "min3", label = "Rare or better", min = 3 },
  { value = "min4", label = "Epic or better", min = 4 },
  { value = "min5", label = "Legendary", min = 5 },
}
-- Who an item of the style "give" goes to: a role of the loot session, or a player by name.
Charter.GIVE_TO = {
  { value = "banker", label = "Guild bank" },
  { value = "disenchanter", label = "Disenchanter" },
  { value = "name", label = "A player I name" },
}
-- What a priority list falls back to when nobody on it wants the item.
Charter.FALLBACKS = { "roll", "plusone", "council" }

-- The match the two choices stand for.
function Charter.MakeMatch(kind, quality)
  local m = {}
  if kind == "reserved" then m.reserved = true
  elseif kind == "hard" then m.hard = true
  elseif kind == "mountpet" then m.types = { "mount", "pet" }
  elseif type(kind) == "string" and Charter.TYPE_LABEL[kind] then m.types = { kind } end
  for _, q in ipairs(Charter.QUALITIES) do
    if q.value == quality and (q.min or q.max) then m.quality = { min = q.min, max = q.max } end
  end
  return m
end

-- The two choices that say a match, and whether they say all of it (false for a
-- match with more in it than the editor offers: slots, single items, bosses).
function Charter.ReadMatch(m)
  m = type(m) == "table" and m or {}
  local kind, exact = "any", true
  local t = type(m.types) == "table" and m.types or nil
  if m.hard then
    kind = "hard"
  elseif m.reserved then
    kind = "reserved"
  elseif t and #t > 0 then
    if #t == 1 and Charter.TYPE_LABEL[t[1]] then
      kind = t[1]
    elseif #t == 2 and ((t[1] == "mount" and t[2] == "pet") or (t[1] == "pet" and t[2] == "mount")) then
      kind = "mountpet"
    else
      kind = Charter.TYPE_LABEL[t[1]] and t[1] or "any"
      exact = false
    end
  end
  if (m.hard and (m.reserved or t)) or (m.reserved and t) then exact = false end
  local quality = "any"
  if type(m.quality) == "table" and (m.quality.min or m.quality.max) then
    local found
    for _, q in ipairs(Charter.QUALITIES) do
      if (q.min or q.max) and q.min == m.quality.min and q.max == m.quality.max then found = q.value end
    end
    if found then quality = found else exact = false end
  end
  if m.slots or m.items or m.bosses or m.ilvlMin or m.ilvlMax then exact = false end
  return kind, quality, exact
end

-- The options a style takes, or nil when it takes none.
--   extra = { bonus = number, to = "banker" | "disenchanter" | a player's name, fallback = style, preset = text }
function Charter.MakeOpts(style, extra)
  extra = type(extra) == "table" and extra or {}
  if style == "sr" then
    local b = tonumber(extra.bonus)
    if b and b == b and b >= 1 then return { bonus = math.min(Charter.MAX_BONUS, math.floor(b)) } end
  elseif style == "give" then
    local to = extra.to
    if type(to) ~= "string" or to == "" or #to > HSQ.Util.NAME_MAX then to = "banker" end
    return { to = to }
  elseif style == "prio" then
    local fallback = "roll"
    for _, s in ipairs(Charter.FALLBACKS) do
      if s == extra.fallback then fallback = s end
    end
    return { fallback = fallback }
  elseif style == "wm" and type(extra.preset) == "string" and #extra.preset <= 16 then
    return { preset = extra.preset }
  end
  return nil
end

-- A whole rule from the editor's fields.
function Charter.MakeRule(kind, quality, style, extra)
  if not Charter.STYLES[style] then style = "roll" end
  return { match = Charter.MakeMatch(kind, quality), style = style, opts = Charter.MakeOpts(style, extra) }
end

-- Another style for a rule: what the new style still understands is kept, the
-- rest gets its usual start (an item to give away goes to the guild bank until
-- somebody is named). The ready-made sentence goes: it described the old style.
function Charter.Restyle(rule, style)
  if not Charter.STYLES[style] then return rule end
  local o = type(rule.opts) == "table" and rule.opts or {}
  rule.style = style
  rule.opts = Charter.MakeOpts(style, { bonus = o.bonus, to = o.to, fallback = o.fallback, preset = o.preset })
  rule.label = nil
  return rule
end

-- A name for a set of rules: trimmed, never empty, cut to what the validator
-- takes without splitting a letter of several bytes.
function Charter.CleanName(text)
  local s = HSQ.Util.Trim(type(text) == "string" and text or "")
  s = s:gsub("[%c|]", "")
  if s == "" then s = L["Custom rules"] end
  while #s > Charter.MAX_NAME do
    local cut = #s
    while cut > 1 and s:byte(cut) >= 128 and s:byte(cut) < 192 do cut = cut - 1 end
    s = s:sub(1, cut - 1)
  end
  return s
end
