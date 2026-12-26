-- Be Prepared: the guild's consumable lists, boss presets, my checklist and shopping list.
--
-- Every list is three layers, the later one winning:
--   1. the addon's defaults (Raid/SupplyData.lua), a starting point,
--   2. the guild's layer: records written by members with the right
--      "supplies.manage" or by a named Consumable Manager,
--   3. my own layer (this character only): extras, and changes to anything the
--      guild did not mark Required. A line the guild marks Required is locked:
--      my layer can raise its count, never take it off or lower it.
--
-- A list belongs to a scope: "all" (every raider), "c:CLASS:role" (a class in a
-- role) or "b:Place/Boss" (a boss preset, by the Loot Atlas's names).
--
-- The guild's records are checked on every client: the author must hold the
-- right, or have been a named manager at the record's own time.
local _, HSQ = ...
local Supplies = HSQ:NewModule("Supplies")
local Ledger, L, Util, Settings, D = HSQ.Ledger, HSQ.L, HSQ.Util, HSQ.Settings, HSQ.SupplyData

local RIGHT = "supplies.manage"
Supplies.RIGHT = RIGHT
Supplies.LEVELS = { "required", "recommended", "optional" }
Supplies.ROLES = D.ROLES
Supplies.ALL = "all"
Supplies.MAX_COUNT = 9999
local MAX_MINE = 60 -- lines of my own per scope

Supplies.LEVEL_LABEL = {
  required = "Required",
  recommended = "Recommended",
  optional = "Optional",
}
Supplies.ROLE_LABEL = {
  tank = "Tank",
  healer = "Healer",
  melee = "Melee",
  caster = "Caster",
  ranged = "Ranged",
}
Supplies.KIND_LABEL = {
  flask = "Flask",
  elixir = "Elixir",
  food = "Food",
  protection = "Protection potion",
  potion = "Potion",
  weapon = "Weapon oil or stone",
  bandage = "Bandage",
  reagent = "Reagent",
  poison = "Poison",
  ammo = "Ammunition",
  other = "Other",
}
Supplies.LAYER_LABEL = {
  addon = "Standard list",
  guild = "From the guild",
  mine = "Your own",
}

local RANK, ROLE_OK, KIND_ORDER = {}, {}, {}
for i, level in ipairs(Supplies.LEVELS) do RANK[level] = i end
for _, role in ipairs(D.ROLES) do ROLE_OK[role] = true end
for i, kind in ipairs(D.KINDS) do KIND_ORDER[kind] = i end

Settings:Define({
  key = "supplies.bankWarning", category = "notifications", default = true,
  label = "Warn about raid supplies in the bank",
  help = "On a raid day, at login and one hour before a raid you signed up for, a notice lists the checklist items still in your bank.",
})

---------------------------------------------------------------------------
-- Scopes
---------------------------------------------------------------------------
function Supplies.ClassScope(class, role)
  if type(class) ~= "string" or not ROLE_OK[role] then return nil end
  return "c:" .. class .. ":" .. role
end

function Supplies.BossScope(place, boss)
  if type(place) ~= "string" or type(boss) ~= "string" or place == "" or boss == "" or place:find("/", 1, true) then return nil end
  return "b:" .. place .. "/" .. boss
end

-- { kind = "all" } | { kind = "class", class, role } | { kind = "boss", place, boss }, or nil for anything else.
function Supplies.ParseScope(scope)
  if scope == Supplies.ALL then return { kind = "all" } end
  if type(scope) ~= "string" or #scope > 90 then return nil end
  local class, role = scope:match("^c:(%u+):(%l+)$")
  if class then
    if #class <= 20 and ROLE_OK[role] then return { kind = "class", class = class, role = role } end
    return nil
  end
  local place, boss = scope:match("^b:([^/]+)/(.+)$")
  if place and #place <= 40 and #boss <= 40 then return { kind = "boss", place = place, boss = boss } end
  return nil
end

local function whole(n, lo, hi)
  return type(n) == "number" and n >= lo and n <= hi and n == math.floor(n)
end

---------------------------------------------------------------------------
-- The guild's records
---------------------------------------------------------------------------
-- A line of the guild's layer: { s = scope, i = item, n = count, l = level 1..3 }.
-- n = 0 takes the line off the list; { s, i, r = true } is "no opinion" (back to
-- the addon's default).
local function validLine(d)
  if type(d) ~= "table" or not Supplies.ParseScope(d.s) or not whole(d.i, 1, 9999999) then return false end
  if d.r ~= nil then return d.r == true and d.n == nil and d.l == nil end
  if not whole(d.n, 0, Supplies.MAX_COUNT) then return false end
  if d.n == 0 then return d.l == nil end
  return whole(d.l, 1, #Supplies.LEVELS)
end

-- Naming a Consumable Manager: { name, on }.
local function validManager(d)
  return type(d) == "table" and type(d.name) == "string" and d.name ~= "" and #d.name <= Util.NAME_MAX
    and not d.name:find("%c") and type(d.on) == "boolean" -- (a full name has a space in it)
end

local managerCache, managerVersion
-- name -> { { t, on } } in time order, from the records of those with the right.
local function managerLog()
  if managerCache and managerVersion == Ledger.version then return managerCache end
  local log = {}
  for _, e in ipairs(Ledger:Entries("supmgr")) do
    local list = log[e.d.name]
    if not list then list = {}; log[e.d.name] = list end
    list[#list + 1] = { t = e.t, on = e.d.on == true }
  end
  managerCache, managerVersion = log, Ledger.version
  return log
end

Ledger:RegisterKind("supmgr", { right = RIGHT, validate = validManager })
Ledger:RegisterKind("supply", {
  right = RIGHT,
  validate = validLine,
  -- somebody who was ever named a manager may write; whether they were one at
  -- the record's own time is checked when the records are read (guildLayer)
  allow = function(author) return managerLog()[author] ~= nil end,
})

-- Was this member a named Consumable Manager at that time (now, when no time is given)?
function Supplies:IsManager(name, atTime)
  local list = name and managerLog()[name]
  if not list then return false end
  atTime = atTime or Util.Now()
  local on = false
  for _, x in ipairs(list) do
    if x.t > atTime then break end
    on = x.on
  end
  return on
end

-- The named managers who are in the guild, sorted.
function Supplies:Managers()
  local out = {}
  local Members = HSQ.Members
  for name in pairs(managerLog()) do
    if self:IsManager(name) and (name == Members.me or Members:Get(name)) then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

-- May this member (me, when no name is given) edit the guild's lists?
function Supplies:CanEdit(name)
  name = name or HSQ.Members.me
  if not name then return false end
  return HSQ.Permissions:Has(name, RIGHT) or self:IsManager(name)
end

-- May I name managers? Only with the right itself: a manager cannot name another.
function Supplies:CanName()
  return HSQ.Permissions:Can(RIGHT) and true or false
end

function Supplies:SetManager(name, on)
  if not self:CanName() then return nil, L["Only those with the right to manage raid supplies can name managers."] end
  name = Util.TypedName(name) or ""
  if name == "" then return nil, L["Type a guild member's name."] end
  on = on and true or false
  if name ~= HSQ.Members.me then
    -- the member it can only mean: the full name written either way, without
    -- its capitals, or the first name alone when only one member has it
    local full, why = HSQ.Members:Resolve(name)
    if why == "ambiguous" then
      return nil, string.format(L["More than one member is called %s. Type the full name."], name)
    end
    name = full or name
  end
  if on and not (HSQ.Members:Has(name) or name == HSQ.Members.me) then
    return nil, string.format(L["%s is not in the guild."], name)
  end
  if self:IsManager(name) == on then return true end
  return Ledger:Add("supmgr", { name = name, on = on })
end

local guildCache, guildVersion
local rev = 0 -- goes up when ranks or rights change (who counts may change with them)

-- Does a record by this author, written at that time, count?
local function counted(author, t)
  if not author then return false end
  if HSQ.Permissions:Has(author, RIGHT) then return true end
  -- never a named manager: the ledger let the record count on the author's
  -- rank (or an officer's word for somebody demoted since)
  if not managerLog()[author] then return true end
  return Supplies:IsManager(author, t)
end

-- For the guild's other lists that the same people edit (Guild/Enchants.lua):
-- was this member ever named a manager, and does a record of theirs count?
function Supplies.WasManager(name) return name ~= nil and managerLog()[name] ~= nil end
Supplies.Counted = counted

-- The guild's layer: [scope][item] = { n = count, l = level, by, t }.
local function guildLayer()
  local version = Ledger.version * 1000 + rev % 1000
  if guildCache and guildVersion == version then return guildCache end
  local out = {}
  for _, e in ipairs(Ledger:Entries("supply")) do
    local author = Ledger.Author(e.c)
    if counted(author, e.t) then
      local d = e.d
      local lines = out[d.s]
      if not lines then lines = {}; out[d.s] = lines end
      if d.r then lines[d.i] = nil else lines[d.i] = { n = d.n, l = d.l, by = author, t = e.t } end
    end
  end
  guildCache, guildVersion = out, version
  return out
end

---------------------------------------------------------------------------
-- What the addon knows about an item
---------------------------------------------------------------------------
local itemCache = {}
-- The kinds whose own spell is the buff it gives. (Food's is the eating.)
local OWN_SPELL = { flask = true, elixir = true, protection = true }
local ASK_AGAIN = 5 -- seconds: the game may not have loaded the item yet
-- The buff of an item whose data names none, from the game.
local function askBuff(id, hit)
  local now = GetTime()
  if hit.asked and now - hit.asked < ASK_AGAIN then return end
  hit.asked = now
  local C = _G.C_Item
  if not (C and C.GetItemSpell) then return end
  local ok, _, spell = pcall(C.GetItemSpell, id)
  if ok and not Util.IsSecret(spell) and type(spell) == "number" and spell > 0 then
    hit.buff = spell
  elseif C.RequestLoadItemDataByID then
    pcall(C.RequestLoadItemDataByID, id)
  end
end

-- { kind, buff, name, slot } from the data, or nil for an item the addon does not know.
function Supplies.Item(id)
  local hit = itemCache[id]
  if hit and not hit.buff and OWN_SPELL[hit.kind] then askBuff(id, hit) end
  if hit ~= nil then return hit or nil end
  local d = D.ITEMS[id]
  if not d then itemCache[id] = false; return nil end
  local english = d.en
  hit = { kind = d.kind, buff = d.buff, slot = d.slot or d.kind, name = english }
  itemCache[id] = hit
  if not hit.buff and OWN_SPELL[hit.kind] then askBuff(id, hit) end
  return hit
end

-- The item's name in the player's language once the game has it, else the
-- English one from the data, else "Item 1234".
function Supplies.ItemName(id)
  local Atlas = HSQ.Atlas
  local name = Atlas and Atlas.NameOf and Atlas.NameOf(id)
  if type(name) == "string" and name ~= "" and not Util.IsSecret(name) then return name end
  local d = D.ITEMS[id]
  return (d and d.en) or D.MATERIALS[id] or string.format(L["Item %d"], id)
end

function Supplies.ItemIcon(id)
  local C = _G.C_Item
  if C and C.GetItemIconByID then
    local ok, icon = pcall(C.GetItemIconByID, id)
    if ok and icon and not Util.IsSecret(icon) then return icon end
  end
  return "Interface\\Icons\\INV_Misc_QuestionMark"
end

---------------------------------------------------------------------------
-- Me: class, role, my layer, what I carry
---------------------------------------------------------------------------
local function myClass()
  if not _G.UnitClass then return nil end
  local ok, _, class = pcall(_G.UnitClass, "player")
  if ok and type(class) == "string" and not Util.IsSecret(class) then return class end
  return nil
end
Supplies.MyClass = myClass

local function saved()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) ~= "table" then return nil end
  if type(char.supplies) ~= "table" then char.supplies = {} end
  local s = char.supplies
  if type(s.mine) ~= "table" then s.mine = {} end
  if type(s.warned) ~= "table" then s.warned = {} end
  return s
end

local function roleFits(class, role)
  for _, r in ipairs(D.RolesOf(class)) do if r == role then return true end end
  return false
end

-- The role my raid team's organisers gave me, when it is one my class has.
local function teamRole(name, class)
  local Teams = HSQ.Teams
  if not (Teams and Teams.RoleOf and name) then return nil end
  local ok, role = pcall(Teams.RoleOf, Teams, name)
  if ok and role and roleFits(class, role) then return role end
  return nil
end

-- My role: what I chose, or what my raid team set, whichever came last. A
-- role from the team that I have not seen yet is newer than my choice, so it
-- takes its place; after that I may choose again.
function Supplies:MyRole()
  local class = myClass()
  local s = saved()
  local fromTeam = teamRole(HSQ.Members and HSQ.Members.me, class)
  if s and s.teamRole ~= fromTeam then
    s.teamRole = fromTeam
    if fromTeam then s.role = fromTeam end
  end
  if s and roleFits(class, s.role) then return s.role end
  return fromTeam or D.RolesOf(class)[1]
end

-- The role my raid team set for me, or nil (for the page to say so).
function Supplies:MyTeamRole()
  return teamRole(HSQ.Members and HSQ.Members.me, myClass())
end

function Supplies:SetMyRole(role)
  local s = saved()
  if not s or not roleFits(myClass(), role) then return false end
  if s.role == role then return true end
  s.role = role
  HSQ:Fire("SUPPLIES_CHANGED")
  return true
end

-- The scope my own class and role list lives in (nil for a character without a class).
function Supplies:MyScope()
  return Supplies.ClassScope(myClass(), self:MyRole())
end

-- Another member's role as best known: what their own addon said this session
-- (Supplies:NoteRole), else how they signed up for the next raid, else their
-- class's usual role.
local noted = {}
function Supplies:NoteRole(name, role)
  if type(name) == "string" and ROLE_OK[role] then noted[name] = role end
end

local SIGNUP_ROLE = { tank = { tank = true }, heal = { healer = true }, dps = { melee = true, caster = true, ranged = true } }
function Supplies:RoleOf(name)
  if name == nil or name == HSQ.Members.me then return self:MyRole() end
  local m = HSQ.Members:Get(name)
  local class = m and m.class
  if noted[name] and roleFits(class, noted[name]) then return noted[name] end
  -- what their raid team's organisers set
  local fromTeam = teamRole(name, class)
  if fromTeam then return fromTeam end
  local Events = HSQ.Events
  if Events and Events.Upcoming and Events.Signups then
    for _, ev in ipairs(Events:Upcoming()) do
      local s = Events:Signups(ev.id)[name]
      local fits = s and SIGNUP_ROLE[s.role or ""]
      if fits then
        for _, r in ipairs(D.RolesOf(class)) do if fits[r] then return r end end
      end
    end
  end
  return D.RolesOf(class)[1]
end

-- How many I carry: in my bags, and in my bank on top of that. The game's
-- answers are kept for a moment, so a page of forty lines asks once.
local counts, countsAt = {}, -1
local function carried(id)
  local now = GetTime()
  if now - countsAt > 1 or now < countsAt then counts, countsAt = {}, now end
  local c = counts[id]
  if c then return c[1], c[2] end
  local bags, total = 0, 0
  local C = _G.C_Item
  if C and C.GetItemCount then
    local ok, n = pcall(C.GetItemCount, id, false)
    if ok and not Util.IsSecret(n) and type(n) == "number" then bags = n end
    local ok2, m = pcall(C.GetItemCount, id, true)
    if ok2 and not Util.IsSecret(m) and type(m) == "number" then total = m end
  end
  c = { bags, math.max(0, total - bags) }
  counts[id] = c
  return c[1], c[2]
end
Supplies.Carried = carried

-- Forget what the game said about my bags and tell the pages.
function Supplies:Rescan()
  counts, countsAt = {}, -1
  HSQ:Fire("SUPPLIES_CHANGED")
end

---------------------------------------------------------------------------
-- Merging the layers
---------------------------------------------------------------------------
local function defaults(scope)
  local p = Supplies.ParseScope(scope)
  if not p then return {} end
  if p.kind == "all" then return D.Everyone() end
  if p.kind == "class" then return D.Default(p.class, p.role) end
  return D.Boss(p.place, p.boss)
end

local function byLevelKindName(a, b)
  local ra, rb = RANK[a.level] or 9, RANK[b.level] or 9
  if ra ~= rb then return ra < rb end
  local ka, kb = KIND_ORDER[a.kind or "other"] or 99, KIND_ORDER[b.kind or "other"] or 99
  if ka ~= kb then return ka < kb end
  local da, db = D.ITEMS[a.id], D.ITEMS[b.id]
  local na, nb = da and da.en or "", db and db.en or ""
  if na ~= nb then return na < nb end
  return a.id < b.id
end

-- The lines of these scopes, layer over layer. Returns the rows that stand and
-- the rows I took off myself (so the page can offer to put them back).
--   row = { id, count, level, layer, from = the layer it came from when I
--           changed it, locked, scope = where its top layer lives, kind, buff }
local function layered(scopes, mineToo)
  local rows, order = {}, {}
  local function put(id, row)
    if rows[id] == nil then order[#order + 1] = id end
    rows[id] = row
  end
  for _, scope in ipairs(scopes) do
    for _, l in ipairs(defaults(scope)) do
      put(l.id, { id = l.id, count = l.count, level = l.level, layer = "addon", scope = scope })
    end
  end
  local guild = guildLayer()
  for _, scope in ipairs(scopes) do
    for id, g in pairs(guild[scope] or {}) do
      if g.n == 0 then
        if rows[id] then rows[id] = false end
      else
        put(id, { id = id, count = g.n, level = Supplies.LEVELS[g.l], layer = "guild", locked = g.l == 1 or nil, scope = scope })
      end
    end
  end
  local hidden = {}
  local s = mineToo and saved()
  if s then
    for _, scope in ipairs(scopes) do
      for id, m in pairs(type(s.mine[scope]) == "table" and s.mine[scope] or {}) do
        local prev = rows[id]
        local n, level = tonumber(m.n) or 0, Supplies.LEVELS[m.l or 0]
        if prev and prev.locked then
          if n > prev.count then prev.count, prev.raised = math.min(n, Supplies.MAX_COUNT), true end
        elseif n <= 0 or not level then
          if prev then
            prev.offScope = scope
            hidden[#hidden + 1] = prev
            rows[id] = false
          end
        else
          put(id, { id = id, count = math.min(n, Supplies.MAX_COUNT), level = level, layer = "mine",
            from = prev and prev.layer or nil, scope = scope })
        end
      end
    end
  end
  local out = {}
  for _, id in ipairs(order) do
    local r = rows[id]
    if r then out[#out + 1] = r end
  end
  for _, list in ipairs({ out, hidden }) do
    for _, r in ipairs(list) do
      local item = Supplies.Item(r.id)
      r.kind, r.buff = item and item.kind or "other", item and item.buff or nil
    end
    table.sort(list, byLevelKindName)
  end
  return out, hidden
end

local function withCounts(rows)
  for _, r in ipairs(rows) do
    r.have, r.bank = carried(r.id)
    r.ok = r.have + r.bank >= r.count
    r.inBank = r.ok and r.have < r.count
  end
  return rows
end

---------------------------------------------------------------------------
-- Places and bosses (the Loot Atlas's names)
---------------------------------------------------------------------------
local function atlasPlace(place)
  local Atlas = HSQ.Atlas
  if not (Atlas and Atlas.Instance) or place == nil then return nil end
  return Atlas:Instance(place)
end

-- The bosses of a place: { { name, label } } (label = the name on screen). Empty
-- for a place the Atlas does not know.
function Supplies:Bosses(place)
  local out = {}
  local inst = atlasPlace(place)
  local Atlas = HSQ.Atlas
  for _, b in ipairs(inst and inst.bosses or {}) do
    if b.name ~= Atlas.OTHER and not b.chest and Supplies.BossScope(inst.name, b.name) then
      local shown = b.label or b.name
      out[#out + 1] = { name = b.name, label = shown }
    end
  end
  return out
end

-- Every place that has bosses, raids first: { { name, label, raid } }.
function Supplies:Places()
  local out = {}
  local Atlas = HSQ.Atlas
  if not (Atlas and Atlas.Instances) then return out end
  for _, inst in ipairs(Atlas:Instances("all")) do
    if #self:Bosses(inst.name) > 0 and not (Atlas.Hidden and Atlas.Hidden(inst.name)) then
      local shown = Atlas:DisplayName(inst)
      out[#out + 1] = { name = inst.name, label = shown, raid = inst.raid and true or false }
    end
  end
  table.sort(out, function(a, b)
    if a.raid ~= b.raid then return a.raid end
    return a.label < b.label
  end)
  return out
end

-- The place an event is for, from its title ("Molten Core", "MC Thursday"), or nil.
function Supplies:PlaceOf(ev)
  local Atlas = HSQ.Atlas
  if type(ev) ~= "table" or not (Atlas and Atlas.Instances) then return nil end
  if type(ev.place) == "string" then
    local inst = Atlas:Instance(ev.place)
    if inst then return inst.name end
  end
  local title = type(ev.title) == "string" and not Util.IsSecret(ev.title) and ev.title:lower() or nil
  if not title then return nil end
  local best, bestLen = nil, 0
  for _, inst in ipairs(Atlas:Instances("all")) do
    for _, name in ipairs({ inst.name, inst.localName }) do
      local key = Atlas.PlaceKey(name)
      if key and #key > bestLen and title:find(key, 1, true) then best, bestLen = inst.name, #key end
    end
    for _, short in ipairs(D.SHORT[inst.name] or {}) do
      if #short > bestLen and title:find("%f[%w]" .. short .. "%f[%W]") then best, bestLen = inst.name, #short end
    end
  end
  return best
end

-- The next raid on the calendar that the Atlas knows: its place name, its
-- bosses ({ { name, label } }) and the event. Nil when there is none.
function Supplies:Tonight()
  local Events = HSQ.Events
  if not (Events and Events.Upcoming) then return nil end
  for _, ev in ipairs(Events:Upcoming()) do
    local place = self:PlaceOf(ev)
    if place then return place, self:Bosses(place), ev end
  end
  return nil
end

-- The place "tonight" means for my own lists: the raid being recorded wins
-- (Quartermaster:Tonight), else the next planned event.
local function tonightPlace()
  local Q = HSQ.Quartermaster
  if Q and Q.Tonight then
    local ok, place = pcall(Q.Tonight, Q)
    if ok then return place end
  end
  return (Supplies:Tonight())
end

---------------------------------------------------------------------------
-- The lists
---------------------------------------------------------------------------
-- The general list of a class in a role plus, for a place, its boss presets
-- (one boss, or every boss of the place). An item wanted for several bosses
-- adds up; an item also on the general list takes the larger of the two.
local function build(class, role, place, boss, mineToo)
  local scopes = { Supplies.ALL }
  local classScope = Supplies.ClassScope(class, role)
  if classScope then scopes[#scopes + 1] = classScope end
  local rows, hidden = layered(scopes, mineToo)
  local inst = atlasPlace(place)
  if not inst then return rows, hidden end
  local bosses = {}
  if boss then
    bosses[1] = boss
  else
    for _, b in ipairs(Supplies:Bosses(inst.name)) do bosses[#bosses + 1] = b.name end
  end
  local byId = {}
  for _, r in ipairs(rows) do byId[r.id] = r end
  local extra, extraOrder = {}, {}
  for _, bossName in ipairs(bosses) do
    local scope = Supplies.BossScope(inst.name, bossName)
    for _, r in ipairs(scope and layered({ scope }, mineToo) or {}) do
      local x = extra[r.id]
      if not x then
        x = { id = r.id, count = 0, level = r.level, layer = r.layer, locked = r.locked, kind = r.kind, buff = r.buff, bosses = {} }
        extra[r.id] = x
        extraOrder[#extraOrder + 1] = r.id
      end
      x.count = math.min(Supplies.MAX_COUNT, x.count + r.count)
      if RANK[r.level] < RANK[x.level] then x.level, x.layer = r.level, r.layer end
      x.locked = x.locked or r.locked
      x.bosses[#x.bosses + 1] = bossName
    end
  end
  for _, id in ipairs(extraOrder) do
    local x, g = extra[id], byId[id]
    if g then
      g.count = math.max(g.count, x.count)
      if RANK[x.level] < RANK[g.level] then g.level, g.layer = x.level, x.layer end
      g.locked = g.locked or x.locked
      g.bosses = x.bosses
    else
      rows[#rows + 1] = x
    end
  end
  table.sort(rows, byLevelKindName)
  return rows, hidden
end

-- The merged list.
--   For me (no name): my class and role list with my own layer, each row
--     { id, count, level, layer, locked, have (bags), bank, ok, inBank, kind, buff, bosses }.
--   With a place: plus the presets of that boss, or of every boss of the place.
--   For a member by name (my own name too): the guild's and the addon's lines for
--     their class and best-known role, without counts. Nil for a stranger.
function Supplies:List(place, boss, name)
  if name ~= nil then
    local m = HSQ.Members:Get(name)
    local class = (m and m.class) or (name == HSQ.Members.me and myClass()) or nil
    if not class then return nil end
    return (build(class, self:RoleOf(name), place, boss, false))
  end
  local class = myClass()
  if not class then return {} end
  return withCounts((build(class, self:MyRole(), place, boss, true)))
end

-- My class and role list alone, and the lines of it I took off: rows, hidden.
function Supplies:MyList()
  local class = myClass()
  if not class then return {}, {} end
  local rows, hidden = build(class, self:MyRole(), nil, nil, true)
  return withCounts(rows), withCounts(hidden)
end

-- One boss's preset alone (the three layers), and the lines of it I took off.
-- Each row also carries boss = the boss's name.
function Supplies:BossList(place, boss)
  local inst = atlasPlace(place)
  local scope = inst and Supplies.BossScope(inst.name, boss)
  if not scope then return {}, {} end
  local rows, hidden = layered({ scope }, true)
  for _, list in ipairs({ rows, hidden }) do
    for _, r in ipairs(list) do r.boss = boss end
  end
  return withCounts(rows), withCounts(hidden)
end

-- A scope as the guild's editor sees it: the addon's lines and the guild's over
-- them. A default the guild took off stays in the list with off = true.
function Supplies:GuildLines(scope)
  local out, at = {}, {}
  if not Supplies.ParseScope(scope) then return out end
  for _, l in ipairs(defaults(scope)) do
    at[l.id] = #out + 1
    out[#out + 1] = { id = l.id, count = l.count, level = l.level, layer = "addon", scope = scope }
  end
  for id, g in pairs(guildLayer()[scope] or {}) do
    local i = at[id]
    if g.n == 0 then
      if i then out[i].off, out[i].by = true, g.by end
    else
      local row = { id = id, count = g.n, level = Supplies.LEVELS[g.l], layer = "guild", locked = g.l == 1 or nil,
        from = i and "addon" or nil, by = g.by, scope = scope }
      if i then out[i] = row else out[#out + 1] = row end
    end
  end
  for _, r in ipairs(out) do
    local item = Supplies.Item(r.id)
    r.kind, r.buff = item and item.kind or "other", item and item.buff or nil
  end
  table.sort(out, function(a, b)
    if (a.off or false) ~= (b.off or false) then return not a.off end
    return byLevelKindName(a, b)
  end)
  return out
end

-- How ready I am: { required, missing, inBank, recommendedMissing, ready, place }.
-- Without a place: for the next raid on the calendar (my class and role list
-- alone when there is none). Nil when I have no list.
function Supplies:Status(place, boss)
  if not myClass() then return nil end
  if place == nil then place = tonightPlace() end
  local rows = self:List(place, boss)
  if #rows == 0 then return nil end
  local s = { required = 0, missing = 0, inBank = 0, recommendedMissing = 0, place = place }
  for _, r in ipairs(rows) do
    if r.level == "required" then
      s.required = s.required + 1
      if not r.ok then s.missing = s.missing + 1 end
    elseif r.level == "recommended" and not r.ok then
      s.recommendedMissing = s.recommendedMissing + 1
    end
    if r.inBank then s.inBank = s.inBank + 1 end
  end
  s.ready = s.missing == 0
  return s
end

-- What my addon tells the officers: { [itemId] = how many I carry in my bags }
-- for the guild's checklist items only (my class and role, the next raid's
-- presets and those of the place I am in). Nil when "Share my raid supplies" is off.
function Supplies:Report()
  if not (HSQ.Privacy and HSQ.Privacy:Allows("supplies")) then return nil end
  local out, n = {}, 0
  local class = myClass()
  if not class then return out end
  local role = self:MyRole()
  local function take(place)
    for _, r in ipairs((build(class, role, place, nil, false))) do
      if out[r.id] == nil and n < 80 then
        out[r.id] = (carried(r.id))
        n = n + 1
      end
    end
  end
  take(nil)
  local tonight = tonightPlace()
  if tonight then take(tonight) end
  local Atlas = HSQ.Atlas
  local here = Atlas and Atlas.Current and (Atlas:Current()) or nil
  if here and here ~= tonight then take(here) end
  return out
end

-- The buffs a raider of that class and role should have up, from the Required
-- and Recommended lines that give a lasting buff (the guild's and the addon's
-- layers): { { kind, slot, level, spells = { spellId }, items = { itemId } } }.
-- Lines whose buffs are alternatives (two flasks, two foods, Mongoose or
-- Greater Agility) share one entry: any one of its spells covers it. So two
-- elixirs that both belong on a raider are two entries of the kind "elixir".
function Supplies:BuffsWanted(class, role, place, boss)
  class = class or myClass()
  role = role or (class == myClass() and self:MyRole()) or D.RolesOf(class)[1]
  local out, at = {}, {}
  if not class then return out end
  for _, r in ipairs((build(class, role, place, boss, false))) do
    local item = Supplies.Item(r.id)
    if item and item.buff and (r.level == "required" or r.level == "recommended") then
      local key = item.slot .. ":" .. item.kind .. ":" .. r.level
      local e = at[key]
      if not e then
        e = { kind = item.kind, slot = item.slot, level = r.level, spells = {}, items = {} }
        at[key] = e
        out[#out + 1] = e
      end
      local known = false
      for _, s in ipairs(e.spells) do if s == item.buff then known = true end end
      if not known then e.spells[#e.spells + 1] = item.buff end
      e.items[#e.items + 1] = r.id
    end
  end
  table.sort(out, function(a, b)
    if RANK[a.level] ~= RANK[b.level] then return RANK[a.level] < RANK[b.level] end
    if KIND_ORDER[a.kind] ~= KIND_ORDER[b.kind] then return KIND_ORDER[a.kind] < KIND_ORDER[b.kind] end
    return a.slot < b.slot
  end)
  return out
end

---------------------------------------------------------------------------
-- Editing
---------------------------------------------------------------------------
local function levelIndex(level)
  if type(level) == "number" then return whole(level, 1, #Supplies.LEVELS) and level or nil end
  return RANK[level]
end

local function noEdit() return L["You may not edit the guild's lists."] end
local function badLine() return L["That line is not valid: it needs an item, a count and a level."] end

-- The guild's line for an item in a scope becomes this count and level.
function Supplies:SetGuildLine(scope, id, count, level)
  if not self:CanEdit() then return nil, noEdit() end
  local l = levelIndex(level)
  id, count = tonumber(id), tonumber(count)
  if not (Supplies.ParseScope(scope) and whole(id, 1, 9999999) and whole(count, 1, Supplies.MAX_COUNT) and l) then
    return nil, badLine()
  end
  local now = (guildLayer()[scope] or {})[id]
  if now and now.n == count and now.l == l then return true end
  return Ledger:Add("supply", { s = scope, i = id, n = count, l = l })
end

-- The guild takes an item off a scope's list (a default of the addon's stays off
-- until it is put back with ResetGuildLine).
function Supplies:RemoveGuildLine(scope, id)
  if not self:CanEdit() then return nil, noEdit() end
  id = tonumber(id)
  if not (Supplies.ParseScope(scope) and whole(id, 1, 9999999)) then return nil, badLine() end
  local isDefault = false
  for _, l in ipairs(defaults(scope)) do if l.id == id then isDefault = true end end
  local now = (guildLayer()[scope] or {})[id]
  if isDefault then
    if now and now.n == 0 then return true end
    return Ledger:Add("supply", { s = scope, i = id, n = 0 })
  end
  if not now then return true end
  return Ledger:Add("supply", { s = scope, i = id, r = true })
end

-- The guild has no opinion on this item any more: the addon's default is back.
function Supplies:ResetGuildLine(scope, id)
  if not self:CanEdit() then return nil, noEdit() end
  id = tonumber(id)
  if not (Supplies.ParseScope(scope) and whole(id, 1, 9999999)) then return nil, badLine() end
  if not (guildLayer()[scope] or {})[id] then return true end
  return Ledger:Add("supply", { s = scope, i = id, r = true })
end

-- One line for another, keeping its count and level.
function Supplies:SwapGuildLine(scope, oldId, newId)
  oldId, newId = tonumber(oldId), tonumber(newId)
  if not self:CanEdit() then return nil, noEdit() end
  if not (oldId and newId) or oldId == newId then return nil, badLine() end
  local old
  for _, r in ipairs(self:GuildLines(scope)) do if r.id == oldId and not r.off then old = r end end
  if not old then return nil, badLine() end
  local ok, why = self:SetGuildLine(scope, newId, old.count, old.level)
  if not ok then return nil, why end
  return self:RemoveGuildLine(scope, oldId)
end

-- The line the lower layers (the addon and the guild) hold for an item in the
-- list a scope belongs to.
local function baseLine(scope, id)
  local p = Supplies.ParseScope(scope)
  if not p then return nil end
  local scopes = { scope }
  if p.kind ~= "boss" then
    scopes = { Supplies.ALL }
    local mineScope = Supplies:MyScope()
    if mineScope then scopes[2] = mineScope end
  end
  for _, r in ipairs((layered(scopes, false))) do if r.id == id then return r end end
  return nil
end

local function lockedLine() return L["The guild requires this one: you can raise the count, not take it off or lower it."] end

-- My own line for an item in a scope: an extra, or my change to a line that is not locked.
function Supplies:SetMine(scope, id, count, level)
  local s = saved()
  local l = levelIndex(level)
  id, count = tonumber(id), tonumber(count)
  if not (s and Supplies.ParseScope(scope) and whole(id, 1, 9999999) and whole(count, 1, Supplies.MAX_COUNT) and l) then
    return nil, badLine()
  end
  local base = baseLine(scope, id)
  if base and base.locked then
    if count < base.count or l ~= 1 then return nil, lockedLine() end
    if count == base.count then return self:ResetMine(scope, id) end
  elseif base and base.count == count and RANK[base.level] == l then
    return self:ResetMine(scope, id) -- the same as the list below: nothing of mine to keep
  end
  local lines = s.mine[scope]
  if type(lines) ~= "table" then lines = {}; s.mine[scope] = lines end
  if not lines[id] and Util.Count(lines) >= MAX_MINE then return nil, L["Your own list is full here. Take a line off first."] end
  lines[id] = { n = count, l = l }
  HSQ:Fire("SUPPLIES_CHANGED")
  return true
end

-- Take a line off my list: my own extra goes, a line from below is hidden for me.
function Supplies:RemoveMine(scope, id)
  local s = saved()
  id = tonumber(id)
  if not (s and Supplies.ParseScope(scope) and id) then return nil, badLine() end
  local base = baseLine(scope, id)
  if base and base.locked then return nil, lockedLine() end
  local lines = s.mine[scope]
  if base then
    if type(lines) ~= "table" then lines = {}; s.mine[scope] = lines end
    if not lines[id] and Util.Count(lines) >= MAX_MINE then return nil, L["Your own list is full here. Take a line off first."] end
    lines[id] = { n = 0 }
  elseif type(lines) == "table" then
    lines[id] = nil
    if next(lines) == nil then s.mine[scope] = nil end
  end
  HSQ:Fire("SUPPLIES_CHANGED")
  return true
end

-- Forget my own word on an item: the line is as the guild has it again.
function Supplies:ResetMine(scope, id)
  local s = saved()
  id = tonumber(id)
  if not (s and id) then return nil, badLine() end
  local lines = s.mine[scope]
  if type(lines) == "table" and lines[id] then
    lines[id] = nil
    if next(lines) == nil then s.mine[scope] = nil end
    HSQ:Fire("SUPPLIES_CHANGED")
  end
  return true
end

-- An item number from what somebody typed or pasted: a number, or an item link.
function Supplies.ReadItem(text)
  if type(text) == "number" then return whole(text, 1, 9999999) and text or nil end
  if type(text) ~= "string" then return nil end
  local id = tonumber(text:match("item:(%d+)")) or tonumber(Util.Trim(text))
  return whole(id, 1, 9999999) and id or nil
end

---------------------------------------------------------------------------
-- The shopping list
---------------------------------------------------------------------------
-- What I still miss (not in my bags and not in my bank) of my list for a place
-- (my class and role list alone without one), most wanted first:
--   { id, need, level, kind, crafters = { names, online first }, online = how many,
--     recipe = a guildmate's recipe that makes it, craftable, vendor,
--     crafts = how many crafts, mats = { { item, need, have } } or nil when unknown }
function Supplies:Shopping(place)
  local out = {}
  local Professions = HSQ.Professions
  local byItem
  local function recipeFor(id)
    if not (Professions and Professions.Recipes) then return nil end
    if not byItem then
      byItem = {}
      for _, e in ipairs(Professions:Recipes()) do
        local item = tonumber(e.item)
        if item and not byItem[item] then byItem[item] = e end
      end
    end
    return byItem[id]
  end
  for _, r in ipairs(self:List(place)) do
    local need = r.count - r.have - r.bank
    if need > 0 then
      local known = D.ITEMS[r.id]
      local row = { id = r.id, need = need, level = r.level, kind = r.kind, count = r.count, bosses = r.bosses,
        vendor = known and known.vendor or nil, crafters = {}, online = 0 }
      if Professions and Professions.CraftersOf then
        local names, online = Professions:CraftersOf(r.id)
        row.crafters, row.online = names or {}, online or 0
      end
      local e = recipeFor(r.id)
      local data = D.RECIPES[r.id]
      local each, makes
      local told = e and Professions.Materials and Professions:Materials(e.id)
      if type(told) == "table" and #told > 0 then
        each, makes = {}, 1
        for _, m in ipairs(told) do each[#each + 1] = { m.item, m.need } end
      elseif data then
        each, makes = data.mats, data.makes
      end
      row.recipe = e and e.id or nil
      row.craftable = (e ~= nil or data ~= nil) or nil
      if each then
        row.crafts = math.ceil(need / math.max(1, makes or 1))
        row.mats = {}
        for _, m in ipairs(each) do
          local bags, bank = carried(m[1])
          row.mats[#row.mats + 1] = { item = m[1], need = m[2] * row.crafts, have = bags + bank }
        end
      end
      out[#out + 1] = row
    end
  end
  return out
end

-- Every material of a shopping list added up: { { item, need, have } }, and how
-- many of the list's craftable items have no known materials.
function Supplies:ShoppingMaterials(rows)
  local out, at, unknown = {}, {}, 0
  for _, row in ipairs(rows or {}) do
    if row.mats then
      for _, m in ipairs(row.mats) do
        local x = at[m.item]
        if not x then
          x = { item = m.item, need = 0, have = m.have }
          at[m.item] = x
          out[#out + 1] = x
        end
        x.need = x.need + m.need
      end
    elseif not row.vendor then
      unknown = unknown + 1
    end
  end
  table.sort(out, function(a, b)
    local na, nb = D.MATERIALS[a.item] or "", D.MATERIALS[b.item] or ""
    if na ~= nb then return na < nb end
    return a.item < b.item
  end)
  return out, unknown
end

---------------------------------------------------------------------------
-- The bank warning: on the day of a raid I signed up for (at login) and one
-- hour before it, a notice lists the checklist items still in my bank. Once
-- per raid for each of the two moments.
---------------------------------------------------------------------------
local GOING = { yes = true, tentative = true, bench = true }

-- My checklist items for a place that only the bank covers.
function Supplies:InBank(place)
  local out = {}
  for _, r in ipairs(self:List(place)) do
    if r.inBank then out[#out + 1] = r end
  end
  return out
end

local function namesOf(rows)
  local names = {}
  for i = 1, math.min(3, #rows) do names[i] = Supplies.ItemName(rows[i].id) end
  local text = table.concat(names, ", ")
  if #rows > 3 then text = string.format(L["%s and %d more"], text, #rows - 3) end
  return text
end

function Supplies:CheckBank(atLogin)
  local s = saved()
  local Events = HSQ.Events
  if not (s and Events and Events.Upcoming and Events.Signups) then return end
  if Settings:Get("supplies.bankWarning") == false then return end
  local now = Util.Now()
  local live = {}
  for _, ev in ipairs(Events:Upcoming()) do
    live[ev.id] = true
    local mine = Events:Signups(ev.id)[HSQ.Members.me]
    local left = ev.when - now
    if mine and GOING[mine.status] then
      local w = s.warned[ev.id]
      local moment
      if left > 0 and left <= 3600 then
        if not (w and w.hour) then moment = "hour" end
      elseif atLogin and left > 0 and date("%Y%m%d", ev.when) == date("%Y%m%d", now) and not (w and w.day) then
        moment = "day"
      end
      if moment then
        w = w or {}
        s.warned[ev.id] = w
        w[moment] = true
        if moment == "hour" then w.day = true end -- the later notice covers the earlier one
        local rows = self:InBank(self:PlaceOf(ev))
        if #rows > 0 and HSQ.Notify and HSQ.Notify.Show then
          local body
          if moment == "hour" then
            body = string.format(L["%s starts in %d min. Still in your bank: %s."], ev.title, math.ceil(left / 60), namesOf(rows))
          else
            body = string.format(L["%s is today. Still in your bank: %s."], ev.title, namesOf(rows))
          end
          HSQ.Notify:Show({ title = L["Be Prepared"], text = body, icon = Supplies.ItemIcon(rows[1].id),
            onClick = function() if HSQ.BePrepared and HSQ.BePrepared.Open then HSQ.BePrepared:Open("mine") end end })
          self.lastWarning = { event = ev.id, moment = moment, items = #rows }
        end
      end
    end
  end
  -- raids that are over leave the memory
  for id in pairs(s.warned) do if not live[id] then s.warned[id] = nil end end
end

---------------------------------------------------------------------------
function Supplies:OnEnable()
  local carriedChanged = Util.Throttle(function() Supplies:Rescan() end, 2)
  for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "PLAYERBANKSLOTS_CHANGED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED" }) do
    HSQ:OnWoW(ev, carriedChanged)
  end
  -- the guild's lists, the managers and the calendar live in the guild's records
  local last
  local function listsChanged()
    local stamp = #Ledger:Entries("supply") .. ":" .. #Ledger:Entries("supmgr") .. ":" .. #Ledger:Entries("event") .. ":" .. rev
    if stamp == last then return end
    local first = last == nil
    last = stamp
    if not first then HSQ:Fire("SUPPLIES_CHANGED") end
  end
  HSQ:On("LEDGER_CHANGED", listsChanged)
  HSQ:On("RIGHTS_CHANGED", function() rev = rev + 1; listsChanged() end)
  HSQ:On("ROSTER_UPDATED", function(first, diff)
    if first or type(diff) ~= "table" or diff.authors then rev = rev + 1; listsChanged() end
  end)
  listsChanged()
  C_Timer.After(10, function() Supplies:CheckBank(true) end)
  HSQ:Ticker(60, function() Supplies:CheckBank(false) end)
end
