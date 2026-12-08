-- Enchant quality: not "is the slot enchanted" but "is it an enchant that matters".
--
-- Three parts:
--   1. What exists. No enchant is typed in from memory. Each client reads the
--      enchants on gear it can see: the number from the item link (it is the
--      second number of every link, so it already travels with shared gear, and
--      a guildmate on an older version is read the same way), the words from the
--      game's own tooltip in this client's language. The list is kept per guild
--      on this client: number, the slots it was seen on, one item it was seen
--      on, the words. It keeps no names.
--   2. What the guild thinks. Those who may edit the Be Prepared guild list sort
--      enchants into Best, Acceptable and Weak per slot and role group, and may
--      mark a slot required. These are guild records (kind "ench"), checked on
--      every client like the Be Prepared lists: same right, same named managers.
--   3. How a set of gear stands (Enchants:Rate), for the Readiness tab, Be
--      Prepared and the character pages. A guild that rated nothing gets the
--      same answers as before this file existed.
--
-- Words: a record carries numbers, plus the words the officer's own game showed
-- (short, plain text). A client shows its own game's words first (its own
-- language), then what a guildmate's addon sent, then the record's, then the
-- bare number. Gear stays under the "gear" privacy switch: nothing is read from
-- a member who keeps it private, and my own enchants are only sent with it on.
--
-- There is no starter list: the game's data that can be checked here carries no
-- enchant names, so every enchant the guild rates is one somebody wears.
local _, HSQ = ...
local Enchants = HSQ:NewModule("Enchants")
local Ledger, L, Util, Items, Supplies = HSQ.Ledger, HSQ.L, HSQ.Util, HSQ.Items, HSQ.Supplies

Enchants.TIERS = { "best", "ok", "weak" }
-- Role groups as a record numbers them: 0 is every raider, then the Be Prepared
-- roles. The order is part of the record: never change it, only add at the end.
Enchants.ALL = "all"
Enchants.GROUPS = { "all", "tank", "healer", "melee", "caster", "ranged" }
-- Slot kinds: the gear slot's number, the second ring counted with the first,
-- and two that depend on the item: a two-hand weapon (21) and a shield (20).
Enchants.TWO_HAND, Enchants.SHIELD = 21, 20
Enchants.KINDS = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 16, 21, 17, 20, 18 }
Enchants.WORDS_MAX = 60    -- bytes of an enchant's words
Enchants.MAX_ID = 9999999
Enchants.KNOWN_MAX = 400   -- enchants this client remembers
Enchants.ASK_EVERY = 15 * 60
Enchants.ANSWER_SECONDS = 180
Enchants.ANSWER_MAX = 16   -- enchants in one answer

local TIER_INDEX, GROUP_INDEX, KIND_OK, KIND_ORDER = {}, {}, {}, {}
for i, t in ipairs(Enchants.TIERS) do TIER_INDEX[t] = i end
for i, g in ipairs(Enchants.GROUPS) do GROUP_INDEX[g] = i - 1 end
for i, k in ipairs(Enchants.KINDS) do KIND_OK[k] = true; KIND_ORDER[k] = i end
-- a two-hand weapon also takes what the guild says about the main hand
local PARENT = { [Enchants.TWO_HAND] = 16 }

local function whole(n, lo, hi)
  return type(n) == "number" and n >= lo and n <= hi and n == math.floor(n)
end

local function validKind(k)
  return whole(k, 1, 21) and KIND_OK[k] == true
end

---------------------------------------------------------------------------
-- Words (pure)
---------------------------------------------------------------------------
-- Is this text whole UTF-8 (no letter cut in two, no stray bytes)?
local function utf8ok(s)
  local i, n = 1, #s
  while i <= n do
    local b = s:byte(i)
    local more = b < 128 and 0 or (b >= 194 and b < 224) and 1 or (b >= 224 and b < 240) and 2 or (b >= 240 and b < 245) and 3 or nil
    if not more or i + more > n then return false end
    for j = i + 1, i + more do
      local c = s:byte(j)
      if c < 128 or c >= 192 then return false end
    end
    i = i + more + 1
  end
  return true
end

-- Cut text to at most `max` bytes without breaking a letter in two.
local function cut(text, max)
  if #text <= max then return text end
  local n = max
  while n > 0 do
    local b = text:byte(n + 1)
    if not b or b < 128 or b >= 192 then break end
    n = n - 1
  end
  return text:sub(1, n)
end

-- An enchant's words as plain text: no colors, no pictures, no links, no line
-- breaks, of a sane length. Nil when nothing is left.
function Enchants.CleanWords(text)
  if Util.IsSecret(text) or type(text) ~= "string" then return nil end
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
  text = text:gsub("|", ""):gsub("%c+", " ")
  text = Util.Trim(cut(Util.Trim(text), Enchants.WORDS_MAX))
  if text == "" or not utf8ok(text) then return nil end
  return text
end

-- Words as a record may carry them: already clean.
local function validWords(w)
  return type(w) == "string" and #w >= 1 and #w <= Enchants.WORDS_MAX and w:find("%S") ~= nil
    and not w:find("[%c|]") and utf8ok(w)
end

-- One value of a tooltip line: the game hands lines over with their values
-- either on the line itself or in a list of named arguments.
local function field(line, name)
  local v = line[name]
  if v == nil and not Util.IsSecret(line.args) and type(line.args) == "table" then
    for _, a in ipairs(line.args) do
      if not Util.IsSecret(a) and type(a) == "table" and a.field == name then
        v = a.stringVal
        if v == nil then v = a.intVal end
        break
      end
    end
  end
  if Util.IsSecret(v) then return nil end
  return v
end

-- "Enchanted: +4 Stats" -> "+4 Stats" (the game's own wording for that line, when it has one).
local function withoutLead(text)
  local fmt = _G.ENCHANTED_TOOLTIP_LINE
  if type(fmt) ~= "string" or Util.IsSecret(fmt) or not fmt:find("%s", 1, true) then return text end
  local pattern = "^" .. fmt:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("%%%%s", "(.+)") .. "$"
  local ok, inner = pcall(string.match, text, pattern)
  if ok and type(inner) == "string" and inner ~= "" then return inner end
  return text
end

-- The words of the permanent enchant in an item's tooltip data, or nil.
function Enchants.WordsFromTooltip(data)
  local types = _G.Enum and _G.Enum.TooltipDataLineType
  local want = type(types) == "table" and types.ItemEnchantmentPermanent or nil
  if want == nil or Util.IsSecret(data) or type(data) ~= "table" then return nil end
  local lines = data.lines
  if Util.IsSecret(lines) or type(lines) ~= "table" then return nil end
  for _, line in ipairs(lines) do
    if not Util.IsSecret(line) and type(line) == "table" and field(line, "type") == want then
      local text = field(line, "leftText")
      if type(text) ~= "string" then return nil end
      return Enchants.CleanWords(withoutLead(Enchants.CleanWords(text) or ""))
    end
  end
  return nil
end

---------------------------------------------------------------------------
-- Slots
---------------------------------------------------------------------------
-- The slot kind an item in a gear slot belongs to (nil for a slot that is never
-- rated: shirt, tabard, trinkets). loc: the item's equip location when known.
function Enchants.KindOf(slot, link, loc)
  if slot == 12 then return 11 end
  if slot == 16 or slot == 17 then
    if not loc and type(link) == "string" then
      local ok, d = pcall(Items.Describe, link)
      loc = ok and type(d) == "table" and d.loc or nil
    end
    if slot == 16 and loc == "INVTYPE_2HWEAPON" then return Enchants.TWO_HAND end
    if slot == 17 and loc == "INVTYPE_SHIELD" then return Enchants.SHIELD end
  end
  return KIND_OK[slot] and slot or nil
end

local kindNames
function Enchants.KindName(kind)
  if not kindNames then
    kindNames = {
      [1] = L["Head"], [2] = L["Neck"], [3] = L["Shoulder"], [15] = L["Back"], [5] = L["Chest"], [9] = L["Wrist"],
      [10] = L["Hands"], [6] = L["Waist"], [7] = L["Legs"], [8] = L["Feet"], [11] = L["Ring"], [16] = L["Main hand"],
      [21] = L["Two-hand weapon"], [17] = L["Off hand"], [20] = L["Shield"], [18] = L["Ranged"],
    }
  end
  return kindNames[kind] or L["Other"]
end

function Enchants.TierName(status)
  if status == "best" then return L["Best"] end
  if status == "ok" then return L["Acceptable"] end
  if status == "weak" then return L["Weak"] end
  if status == "missing" then return L["Missing"] end
  return L["Not rated"]
end

function Enchants.GroupName(group)
  if type(group) == "number" then group = Enchants.GROUPS[group + 1] end
  if group == Enchants.ALL or group == nil then return L["Everyone"] end
  return L[Supplies.ROLE_LABEL[group] or "Everyone"]
end

---------------------------------------------------------------------------
-- The guild's records
---------------------------------------------------------------------------
-- Three shapes, and nothing else in them:
--   a rating:        { e = enchant, k = slot kind, g = role group 0..5, t = tier 1..3,
--                      i = an item it was seen on (optional), w = its words (optional) }
--   a rating off:    { e, k, g, r = true }
--   a requirement:   { k = slot kind, g = role group, q = true | false }
local FIELDS = { e = true, k = true, g = true, t = true, i = true, w = true, r = true, q = true }
local function validRecord(d)
  if type(d) ~= "table" then return false end
  for key in pairs(d) do
    if not FIELDS[key] then return false end
  end
  if not validKind(d.k) or not whole(d.g, 0, #Enchants.GROUPS - 1) then return false end
  if d.q ~= nil then
    return type(d.q) == "boolean" and d.e == nil and d.t == nil and d.r == nil and d.i == nil and d.w == nil
  end
  if not whole(d.e, 1, Enchants.MAX_ID) then return false end
  if d.r ~= nil then return d.r == true and d.t == nil and d.i == nil and d.w == nil end
  if not whole(d.t, 1, #Enchants.TIERS) then return false end
  if d.i ~= nil and not whole(d.i, 1, Enchants.MAX_ID) then return false end
  if d.w ~= nil and not validWords(d.w) then return false end
  return true
end
Enchants.ValidRecord = validRecord

Ledger:RegisterKind("ench", {
  right = Supplies.RIGHT,
  validate = validRecord,
  -- as for the Be Prepared lists: somebody who was ever named a manager may
  -- write; whether they were one at the record's own time is checked when the
  -- records are read (guildLayer)
  allow = function(author) return Supplies.WasManager(author) end,
})

local guildCache, guildVersion
local rev = 0 -- goes up when ranks or rights change (who counts may change with them)

-- The guild's layer:
--   tiers[kind][group][enchant] = { t = tier 1..3, by, at }
--   req[kind][group] = true | false
--   items[enchant], words[enchant]: what the latest rating said about it
--   any: something is rated or required
local function guildLayer()
  local version = Ledger.version * 1000 + rev % 1000
  if guildCache and guildVersion == version then return guildCache end
  local out = { tiers = {}, req = {}, items = {}, words = {}, any = false }
  for _, e in ipairs(Ledger:Entries("ench")) do
    local author = Ledger.Author(e.c)
    local d = e.d
    -- checked again here: a record is only ever read in a shape this file knows
    if Supplies.Counted(author, e.t) and validRecord(d) then
      if d.q ~= nil then
        out.req[d.k] = out.req[d.k] or {}
        out.req[d.k][d.g] = d.q
      else
        local byGroup = out.tiers[d.k]
        if not byGroup then byGroup = {}; out.tiers[d.k] = byGroup end
        local list = byGroup[d.g]
        if not list then list = {}; byGroup[d.g] = list end
        if d.r then
          list[d.e] = nil
        else
          list[d.e] = { t = d.t, by = author, at = e.t }
          if d.i then out.items[d.e] = d.i end
          if d.w then out.words[d.e] = d.w end
        end
      end
    end
  end
  for _, byGroup in pairs(out.tiers) do
    for _, list in pairs(byGroup) do if next(list) then out.any = true end end
  end
  for _, byGroup in pairs(out.req) do
    for _, on in pairs(byGroup) do if on then out.any = true end end
  end
  guildCache, guildVersion = out, version
  return out
end

local function groupIndex(group)
  if type(group) == "number" then return whole(group, 0, #Enchants.GROUPS - 1) and group or nil end
  if group == nil then return 0 end
  return GROUP_INDEX[group]
end

-- Has the guild rated or required anything at all?
function Enchants:HasRatings()
  return guildLayer().any
end

local function tierIn(layer, kind, g, id)
  local byGroup = layer.tiers[kind]
  local list = byGroup and byGroup[g]
  return list and list[id] or nil
end

-- The guild's tier for an enchant on a slot kind, for a raider in a role:
-- "best" | "ok" | "weak", or nil when it is not rated. The role's own rating
-- wins over the one for everyone. Second value: where it came from, the role
-- group's name ("all", "tank", ...).
function Enchants:TierOf(id, kind, role)
  local layer = guildLayer()
  local g = GROUP_INDEX[role or ""] or 0
  local k = kind
  while k do
    local own = g > 0 and tierIn(layer, k, g, id) or nil
    if own then return Enchants.TIERS[own.t], Enchants.GROUPS[g + 1] end
    local all = tierIn(layer, k, 0, id)
    if all then return Enchants.TIERS[all.t], Enchants.ALL end
    k = PARENT[k]
  end
  return nil
end

-- Does the guild require an enchant on this slot kind for a raider in this role?
function Enchants:Required(kind, role)
  local layer = guildLayer()
  local g = GROUP_INDEX[role or ""] or 0
  local k = kind
  while k do
    local byGroup = layer.req[k]
    if byGroup then
      if g > 0 and byGroup[g] ~= nil then return byGroup[g] end
      if byGroup[0] ~= nil then return byGroup[0] end
    end
    k = PARENT[k]
  end
  return false
end

-- What the guild rates for a slot kind and role: { best = { ids }, ok = { ids },
-- weak = { ids } }, each sorted by its words. Do not change the lists.
local ratedCache = {}
function Enchants:Rated(kind, role)
  local layer = guildLayer()
  local g = GROUP_INDEX[role or ""] or 0
  if ratedCache.layer ~= layer or ratedCache.version ~= self.version then
    ratedCache = { layer = layer, version = self.version, map = {} }
  end
  local key = tostring(kind) .. ":" .. g
  if ratedCache.map[key] then return ratedCache.map[key] end
  local tierOf = {}
  local chain = {}
  local k = kind
  while k do chain[#chain + 1] = k; k = PARENT[k] end
  -- the furthest first, so the nearer one wins: main hand, then two-hand; everyone, then the role
  for i = #chain, 1, -1 do
    local byGroup = layer.tiers[chain[i]]
    if byGroup then
      for id, x in pairs(byGroup[0] or {}) do tierOf[id] = x.t end
      if g > 0 then for id, x in pairs(byGroup[g] or {}) do tierOf[id] = x.t end end
    end
  end
  local out = { best = {}, ok = {}, weak = {} }
  local words = {}
  for id, t in pairs(tierOf) do
    local list = out[Enchants.TIERS[t]]
    list[#list + 1] = id
    words[id] = (self:Words(id))
  end
  for _, list in pairs(out) do
    table.sort(list, function(a, b)
      if words[a] ~= words[b] then return words[a] < words[b] end
      return a < b
    end)
  end
  -- (the words may have been learned just now: keep the answer only when they were not)
  if ratedCache.version == self.version then ratedCache.map[key] = out end
  return out
end

---------------------------------------------------------------------------
-- What this client has seen
---------------------------------------------------------------------------
local function locale()
  local ok, loc = pcall(_G.GetLocale)
  return ok and type(loc) == "string" and loc or "enUS"
end

-- [enchant] = { k = { [kind] = true }, i = item, w = my game's words, l = their
--               language, o = a guildmate's words, t = last seen }
local function known()
  local g = HSQ.DB and HSQ.DB:Guild()
  if not g then return nil end
  if type(g.enchants) ~= "table" then g.enchants = {} end
  return g.enchants
end

local changedSoon -- set in OnEnable: tells the pages, at most once a second

local function prune(c)
  local ids = {}
  for id in pairs(c) do ids[#ids + 1] = id end
  if #ids <= Enchants.KNOWN_MAX then return end
  table.sort(ids, function(a, b)
    local ta = type(c[a]) == "table" and tonumber(c[a].t) or 0
    local tb = type(c[b]) == "table" and tonumber(c[b].t) or 0
    if ta ~= tb then return ta < tb end
    return tostring(a) < tostring(b)
  end)
  for i = 1, #ids - Enchants.KNOWN_MAX do c[ids[i]] = nil end
end

Enchants.version = 0 -- goes up when this client learns something

-- Remember an enchant. own: the words are my own game's (my language).
-- Returns true when something new was learned.
function Enchants:Learn(id, kind, item, words, own)
  local c = known()
  if not c or not whole(id, 1, Enchants.MAX_ID) or not validKind(kind) then return false end
  local k = c[id]
  local changed = false
  if type(k) ~= "table" or type(k.k) ~= "table" then
    k = { k = {} }
    c[id] = k
    changed = true
  end
  if not k.k[kind] then k.k[kind] = true; changed = true end
  if whole(item, 1, Enchants.MAX_ID) and (k.i == nil or (own and k.i ~= item)) then k.i = item; changed = true end
  words = Enchants.CleanWords(words)
  if words then
    if own then
      local loc = locale()
      if k.w ~= words or k.l ~= loc then k.w, k.l = words, loc; changed = true end
    elseif k.o ~= words then
      k.o = words
      changed = true
    end
  end
  k.t = Util.Now()
  if changed then
    prune(c)
    self.version = self.version + 1
    if changedSoon then changedSoon() end
  end
  return changed
end

-- Ask my own game for an enchant's words, through an item it was seen on.
-- An answer is kept for the session (the game's language does not change in
-- one); no answer is asked for again half a minute later at the earliest.
local tried, answered = {}, {}
local function askGame(id, item)
  if answered[id] then return answered[id] end
  local T = _G.C_TooltipInfo
  if not (T and T.GetHyperlink and whole(item, 1, Enchants.MAX_ID)) then return nil end
  local now = GetTime()
  if tried[id] and now - tried[id] < 30 then return nil end
  tried[id] = now
  local ok, data = pcall(T.GetHyperlink, "item:" .. item .. ":" .. id)
  if not ok then return nil end
  local okWords, words = pcall(Enchants.WordsFromTooltip, data)
  if okWords and words then
    answered[id] = words
    return words
  end
  return nil
end

-- An enchant's words: my own game's (my language), else a guildmate's, else
-- the guild record's, else its number. Second value: true when it is only the number.
function Enchants:Words(id)
  local c = known()
  local k = c and c[id]
  if type(k) ~= "table" then k = nil end
  local loc = locale()
  if k and type(k.w) == "string" and k.l == loc then return k.w end
  local layer = guildLayer()
  local item = k and k.i or layer.items[id]
  local had = answered[id] ~= nil
  local mine = askGame(id, item)
  if mine then
    if k then k.w, k.l = mine, loc end
    -- words that were not known a moment ago: lists sorted by words are made again
    if not had then self.version = self.version + 1 end
    return mine
  end
  if k and type(k.o) == "string" then return k.o end
  if layer.words[id] then return layer.words[id] end
  return string.format(L["Enchant %d"], id), true
end

-- Is the game hiding values right now (a fight)? Then nothing is read.
local function fighting()
  if type(_G.InCombatLockdown) ~= "function" then return false end
  local ok, yes = pcall(_G.InCombatLockdown)
  return ok and not Util.IsSecret(yes) and yes and true or false
end

-- Read the enchants on my own gear: the number from each link, the words from
-- the item's own tooltip. Nothing is read while the game hides values.
function Enchants:Scan()
  local Gear = HSQ.Gear
  if not (Gear and Gear.Mine and Gear.EnchantOf) then return 0 end
  if fighting() then return 0 end
  local ok, mine = pcall(Gear.Mine, Gear)
  if not ok or type(mine) ~= "table" or type(mine.slots) ~= "table" then return 0 end
  local T = _G.C_TooltipInfo
  local n = 0
  for slot, link in pairs(mine.slots) do
    local id = not Util.IsSecret(link) and Gear.EnchantOf(link) or nil
    local kind = id and Enchants.KindOf(slot, link)
    if kind then
      local words
      if T and T.GetInventoryItem then
        local okTip, data = pcall(T.GetInventoryItem, "player", slot)
        if okTip then
          local okWords, w = pcall(Enchants.WordsFromTooltip, data)
          words = okWords and w or nil
        end
      end
      self:Learn(id, kind, Items.IdFromLink(link), words, true)
      n = n + 1
    end
  end
  return n
end

-- Learn from a guildmate's shared gear (never from a member who keeps it private:
-- Gear:Get gives nothing for them). Only numbers and slots; the words are asked
-- from my own game when they are first shown.
function Enchants:LearnFrom(name)
  local Gear = HSQ.Gear
  if not (Gear and Gear.Get and Gear.EnchantOf) or name == nil then return 0 end
  if name == HSQ.Members.me then return self:Scan() end
  if HSQ.Privacy and HSQ.Privacy:Asked(name, "gear") then return 0 end
  local ok, g = pcall(Gear.Get, Gear, name)
  if not ok or type(g) ~= "table" or type(g.slots) ~= "table" then return 0 end
  local n = 0
  for slot, link in pairs(g.slots) do
    local id = Gear.EnchantOf(link)
    local kind = id and type(slot) == "number" and Enchants.KindOf(slot, link)
    if kind then
      self:Learn(id, kind, Items.IdFromLink(link), nil, false)
      n = n + 1
    end
  end
  return n
end

-- Every enchant the guild has seen or rated, for the editor:
-- { { id, kind, words, bare (only a number is known), seen (on this client) } },
-- one row per enchant and slot kind, by slot, then by words. With a slot kind:
-- only that kind's rows; a two-hand weapon also lists what is known for the
-- main hand (each enchant once).
function Enchants:Known(kindFilter)
  local rows, have = {}, {}
  local function add(id, kind, seen)
    if kindFilter then
      if kind ~= kindFilter and kind ~= PARENT[kindFilter] then return end
      kind = kindFilter
    end
    local key = id .. ":" .. kind
    if have[key] then
      if seen then have[key].seen = true end
      return
    end
    local words, bare = self:Words(id)
    local row = { id = id, kind = kind, words = words, bare = bare or false, seen = seen }
    have[key] = row
    rows[#rows + 1] = row
  end
  for id, k in pairs(known() or {}) do
    if whole(id, 1, Enchants.MAX_ID) and type(k) == "table" and type(k.k) == "table" then
      for kind in pairs(k.k) do if validKind(kind) then add(id, kind, true) end end
    end
  end
  for kind, byGroup in pairs(guildLayer().tiers) do
    for _, list in pairs(byGroup) do
      for id in pairs(list) do add(id, kind, false) end
    end
  end
  table.sort(rows, function(a, b)
    if a.kind ~= b.kind then return KIND_ORDER[a.kind] < KIND_ORDER[b.kind] end
    if a.words ~= b.words then return a.words < b.words end
    return a.id < b.id
  end)
  return rows
end

---------------------------------------------------------------------------
-- How a set of gear stands
---------------------------------------------------------------------------
-- gear = { slots = { [slot] = link } }, role = the wearer's Be Prepared role.
-- Returns {
--   slots = { [slot] = { status = "best" | "ok" | "weak" | "none" | "missing",
--                        id, kind, required } },
--   missing = { slots },  nothing on a slot that takes an enchant, or that the guild requires
--   weak = { slots },     a weak enchant on a required slot (counts like a missing one)
--   soft = { slots },     a weak enchant on a slot that is not required (shown, not counted)
-- }
-- With nothing rated and nothing required, `missing` is exactly what
-- Gear.EnchantSummary calls missing, and `weak` and `soft` are empty.
function Enchants:Rate(gear, role)
  local out = { slots = {}, missing = {}, weak = {}, soft = {} }
  local Gear = HSQ.Gear
  local slots = type(gear) == "table" and type(gear.slots) == "table" and gear.slots or {}
  if not Gear then return out end
  for slot, link in pairs(slots) do
    local kind = type(slot) == "number" and type(link) == "string" and not Util.IsSecret(link)
      and Enchants.KindOf(slot, link) or nil
    if kind then
      local id = Gear.EnchantOf(link)
      local can = Gear.CanEnchant(slot, link)
      -- an off hand that cannot take an enchant (a held item) is never asked for one
      local need = self:Required(kind, role) and (slot ~= 17 or can) and true or false
      local status
      if id then
        status = self:TierOf(id, kind, role) or "none"
      elseif can or need then
        status = "missing"
      end
      if status then
        out.slots[slot] = { status = status, id = id, kind = kind, required = need }
        if status == "missing" then
          out.missing[#out.missing + 1] = slot
        elseif status == "weak" then
          local list = need and out.weak or out.soft
          list[#list + 1] = slot
        end
      end
    end
  end
  table.sort(out.missing); table.sort(out.weak); table.sort(out.soft)
  return out
end

-- A member's role for the ratings (their Be Prepared role as best known).
function Enchants:RoleOf(name)
  -- somebody whose class is not known has no role: only the ratings for everyone apply
  if name ~= nil and name ~= HSQ.Members.me then
    local m = HSQ.Members:Get(name)
    if not (m and m.class) then return nil end
  end
  if Supplies and Supplies.RoleOf then
    local ok, role = pcall(Supplies.RoleOf, Supplies, name)
    if ok and GROUP_INDEX[role or ""] then return role end
  end
  return nil
end

-- A member's gear rated, or nil when there is none to read (kept private, never seen).
function Enchants:RateMember(name)
  local Gear = HSQ.Gear
  if not (Gear and Gear.Get) or name == nil then return nil end
  if name ~= HSQ.Members.me and HSQ.Privacy and HSQ.Privacy:Asked(name, "gear") then return nil end
  local ok, g = pcall(Gear.Get, Gear, name)
  if not ok or type(g) ~= "table" or type(g.slots) ~= "table" then return nil end
  return self:Rate(g, self:RoleOf(name)), g
end

-- The names of the enchants the guild rates in a tier, a few of them: "+4 Stats, +100 Health".
function Enchants:Names(ids, most)
  local names = {}
  for i, id in ipairs(ids or {}) do
    if i > (most or 3) then break end
    names[#names + 1] = (self:Words(id))
  end
  return table.concat(names, ", ")
end

-- What would be better for a slot that is weak, missing or not rated:
-- "Best: +4 Stats, +100 Health" (and the acceptable ones when none is best), or nil.
function Enchants:Advice(kind, role, status)
  if status == "best" then return nil end
  local rated = self:Rated(kind, role)
  if #rated.best > 0 then return string.format(L["Best: %s"], self:Names(rated.best)) end
  if status ~= "ok" and #rated.ok > 0 then return string.format(L["Acceptable: %s"], self:Names(rated.ok)) end
  return nil
end

-- One slot of somebody's gear in the guild's words, for a tooltip or a gear line:
-- nil when the guild has no opinion on it (so nothing changes where nothing is rated).
-- Returns { status, required, text = "Weak enchant", advice = "Best: ..." or nil }.
function Enchants:SlotNote(rate, slot, role)
  local s = type(rate) == "table" and type(rate.slots) == "table" and rate.slots[slot] or nil
  if not s then return nil end
  local words
  if s.status == "weak" then words = L["Weak enchant"]
  elseif s.status == "best" then words = L["Best enchant"]
  elseif s.status == "ok" then words = L["Acceptable enchant"]
  elseif s.status == "missing" and s.required then words = L["The guild requires an enchant here"]
  else return nil end
  local note = { status = s.status, required = s.required, advice = self:Advice(s.kind, role, s.status) }
  note.text = words
  return note
end

-- The notes for every slot of a member's gear: { [slot] = note } (empty when
-- nothing is rated, the gear is private or was never seen, or for somebody
-- who is not in the guild: the guild's ratings are for its own raiders).
function Enchants:NotesFor(name)
  local out = {}
  if not self:HasRatings() then return out end
  if name == nil or (name ~= HSQ.Members.me and not HSQ.Members:Has(name)) then return out end
  local rate = self:RateMember(name)
  if not rate then return out end
  local role = self:RoleOf(name)
  for slot in pairs(rate.slots) do out[slot] = self:SlotNote(rate, slot, role) end
  return out
end

-- My own gear, slot by slot, for Be Prepared:
-- { { slot, link, kind, status, id, words, required, advice } } in the order of the character sheet.
-- Second value: my role. Third: the rating itself.
function Enchants:MyRows()
  local Gear = HSQ.Gear
  local rows = {}
  if not (Gear and Gear.Mine) then return rows end
  local ok, mine = pcall(Gear.Mine, Gear)
  if not ok or type(mine) ~= "table" or type(mine.slots) ~= "table" then return rows end
  local role = self:RoleOf(HSQ.Members.me)
  local rate = self:Rate(mine, role)
  for _, slot in ipairs(Gear.SLOTS) do
    local s = rate.slots[slot]
    if s then
      rows[#rows + 1] = { slot = slot, link = mine.slots[slot], kind = s.kind, status = s.status, id = s.id,
        words = s.id and (self:Words(s.id)) or nil, required = s.required, advice = self:Advice(s.kind, role, s.status) }
    end
  end
  return rows, role, rate
end

---------------------------------------------------------------------------
-- Editing
---------------------------------------------------------------------------
local function noEdit() return L["You may not edit the guild's lists."] end
local function badRating() return L["That rating is not valid: it needs an enchant, a slot and a tier."] end

function Enchants:CanEdit(name)
  return Supplies:CanEdit(name) and true or false
end

-- The guild's own rating for exactly this role group (not what it inherits): "best" | "ok" | "weak" | nil.
function Enchants:OwnTier(id, kind, group)
  local g = groupIndex(group)
  local x = g and tierIn(guildLayer(), kind, g, id)
  return x and Enchants.TIERS[x.t] or nil
end

-- Rate an enchant on a slot kind for a role group; tier nil takes the rating off.
function Enchants:SetTier(id, kind, group, tier)
  if not self:CanEdit() then return nil, noEdit() end
  local g = groupIndex(group)
  id = tonumber(id)
  if not (g and whole(id, 1, Enchants.MAX_ID) and validKind(kind)) then return nil, badRating() end
  local now = tierIn(guildLayer(), kind, g, id)
  if tier == nil then
    if not now then return true end
    return Ledger:Add("ench", { e = id, k = kind, g = g, r = true })
  end
  local t = TIER_INDEX[tier]
  if not t then return nil, badRating() end
  if now and now.t == t then return true end
  -- already so through the rating for everyone: nothing to write
  if not now and g > 0 and self:TierOf(id, kind, Enchants.GROUPS[g + 1]) == tier then return true end
  local d = { e = id, k = kind, g = g, t = t }
  local c = known()
  local k = c and c[id]
  local item = type(k) == "table" and k.i or guildLayer().items[id]
  if whole(item, 1, Enchants.MAX_ID) then d.i = item end
  local words, bare = self:Words(id)
  if not bare and validWords(words) then d.w = words end
  return Ledger:Add("ench", d)
end

-- Mark a slot kind required (or not) for a role group.
function Enchants:SetRequired(kind, group, on)
  if not self:CanEdit() then return nil, noEdit() end
  local g = groupIndex(group)
  if not (g and validKind(kind)) then return nil, badRating() end
  on = on and true or false
  local byGroup = guildLayer().req[kind]
  local now = byGroup and byGroup[g]
  if now == on then return true end
  -- already so through the rule for everyone (or for the main hand): nothing to write
  if now == nil and self:Required(kind, Enchants.GROUPS[g + 1]) == on then return true end
  return Ledger:Add("ench", { k = kind, g = g, q = on })
end

-- The requirement written for exactly this role group: true | false | nil (none written).
function Enchants:OwnRequired(kind, group)
  local g = groupIndex(group)
  local byGroup = g and guildLayer().req[kind]
  if byGroup then return byGroup[g] end
  return nil
end

---------------------------------------------------------------------------
-- Asking the guild what it wears
---------------------------------------------------------------------------
-- Seconds until I may ask again (0 when I may).
function Enchants:AskWait()
  if not self.askedAt then return 0 end
  local left = Enchants.ASK_EVERY - (GetTime() - self.askedAt)
  return left > 0 and math.ceil(left) or 0
end

-- Ask online guildmates' addons which enchants they wear (at most every 15
-- minutes). Only those who may edit the ratings ask.
function Enchants:AskGuild()
  if not self:CanEdit() then return false, noEdit() end
  local wait = self:AskWait()
  if wait > 0 then
    return false, Util.Plural(math.ceil(wait / 60), L["Wait 1 minute before asking again."], L["Wait %d minutes before asking again."])
  end
  self.askedAt = GetTime()
  HSQ.Comm:Send("EQ", {}, "GUILD", nil, "BULK")
  return true
end

-- My own enchants as I send them: { { enchant, kind, item, words } }.
function Enchants:Mine()
  local Gear = HSQ.Gear
  local out = {}
  if not (Gear and Gear.Mine and Gear.EnchantOf) then return out end
  local ok, mine = pcall(Gear.Mine, Gear)
  if not ok or type(mine) ~= "table" or type(mine.slots) ~= "table" then return out end
  local c = known() or {}
  local loc = locale()
  for _, slot in ipairs(Gear.SLOTS) do
    local link = mine.slots[slot]
    local id = Gear.EnchantOf(link)
    local kind = id and Enchants.KindOf(slot, link)
    if kind and #out < Enchants.ANSWER_MAX then
      local k = c[id]
      local words = type(k) == "table" and k.l == loc and k.w or nil
      out[#out + 1] = { id, kind, Items.IdFromLink(link) or 0, words or "" }
    end
  end
  return out
end

-- A guildmate's answer: learn what is well formed, keep no name.
function Enchants:OnAnswer(d, sender)
  if not self.askedAt or GetTime() - self.askedAt > Enchants.ANSWER_SECONDS then return 0 end
  if sender == nil or not HSQ.Members:Has(sender) then return 0 end
  if HSQ.Privacy and HSQ.Privacy:Asked(sender, "gear") then return 0 end
  if type(d) ~= "table" or type(d.v) ~= "table" then return 0 end
  local n = 0
  for i, row in ipairs(d.v) do
    if i > Enchants.ANSWER_MAX then break end
    if type(row) == "table" and whole(row[1], 1, Enchants.MAX_ID) and validKind(row[2]) then
      local words = type(row[4]) == "string" and #row[4] <= Enchants.WORDS_MAX * 2 and row[4] or nil
      self:Learn(row[1], row[2], whole(row[3], 1, Enchants.MAX_ID) and row[3] or nil, words, false)
      n = n + 1
    end
  end
  return n
end

---------------------------------------------------------------------------
function Enchants:OnEnable()
  changedSoon = Util.Throttle(function() HSQ:Fire("ENCHANTS_CHANGED") end, 1)
  -- my own gear, and gear a guildmate shared with me
  HSQ:On("GEAR_UPDATED", function(name) pcall(Enchants.LearnFrom, Enchants, name) end)
  if C_Timer and C_Timer.After then C_Timer.After(8, function() pcall(Enchants.Scan, Enchants) end) end
  -- the ratings live in the guild's records
  local last
  local function ratingsChanged()
    local stamp = #Ledger:Entries("ench") .. ":" .. #Ledger:Entries("supmgr") .. ":" .. rev
    if stamp == last then return end
    local first = last == nil
    last = stamp
    if not first then HSQ:Fire("ENCHANTS_CHANGED") end
  end
  HSQ:On("LEDGER_CHANGED", ratingsChanged)
  HSQ:On("RIGHTS_CHANGED", function() rev = rev + 1; ratingsChanged() end)
  HSQ:On("ROSTER_UPDATED", function(first, diff)
    if first or type(diff) ~= "table" or diff.authors then rev = rev + 1; ratingsChanged() end
  end)
  ratingsChanged()
  -- Guildmates who may edit the ratings only (anyone can whisper an addon
  -- message); each asker gets one answer in ten minutes, a little later so not
  -- everybody answers at once. Nothing is sent with gear kept private, or
  -- before the player has confirmed what they share.
  local askLimit = Util.Limiter(600)
  HSQ.Comm:Register("EQ", function(_, sender)
    if sender == nil or sender == HSQ.Members.me or not HSQ.Members:Has(sender) then return end
    if not Enchants:CanEdit(sender) then return end
    if not HSQ.Privacy:Allows("gear") or not askLimit(sender) then return end
    C_Timer.After(Util.Jitter(1, 6), function()
      if not HSQ.Privacy:Allows("gear") then return end
      local mine = Enchants:Mine()
      if #mine > 0 then HSQ.Comm:Send("EA", { v = mine }, "WHISPER", sender, "BULK") end
    end)
  end)
  HSQ.Comm:Register("EA", function(d, sender) Enchants:OnAnswer(d, sender) end)
end
