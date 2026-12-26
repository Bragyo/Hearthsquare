-- Gear: your own equipped items, shared on request with guildmates who run
-- Hearthsquare (if your Privacy Ledger allows), so character pages work even
-- when you're not nearby. Players without the addon can still be inspected.
local _, HSQ = ...
local Gear = HSQ:NewModule("Gear")
local Util, Items = HSQ.Util, HSQ.Items

Gear.SLOTS = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
Gear.SLOT_NAMES = {
  [1] = "Head", [2] = "Neck", [3] = "Shoulder", [15] = "Back", [5] = "Chest", [9] = "Wrist", [10] = "Hands", [6] = "Waist",
  [7] = "Legs", [8] = "Feet", [11] = "Ring", [12] = "Ring", [13] = "Trinket", [14] = "Trinket", [16] = "Main hand",
  [17] = "Off hand", [18] = "Ranged", [4] = "Shirt", [19] = "Tabard",
}
-- every slot we snapshot (shirt and tabard too, for the character sheet)
Gear.ALL_SLOTS = { 1, 2, 3, 15, 5, 4, 19, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
local NO_ILVL = { [4] = true, [18] = true, [19] = true }
local CACHE_MAX, CACHE_DAYS = 300, 30

local function cache()
  local g = HSQ.DB:Guild()
  if not g then return nil end
  g.gear = g.gear or {}
  return g.gear
end

-- A game function's answer, or nothing when it fails or the game hides it.
local function safe(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f = pcall(fn, ...)
  if ok and not Util.IsSecret(a) then return a, b, c, d, e, f end
end

local function snapshot(unit)
  local out = { slots = {}, t = Util.Now() }
  local total, count = 0, 0
  for _, slot in ipairs(Gear.ALL_SLOTS) do
    local ok, link = pcall(GetInventoryItemLink, unit, slot)
    if ok and type(link) == "string" and not Util.IsSecret(link) then
      out.slots[slot] = link
      local d = Items.Describe(link)
      if d.ilvl and not NO_ILVL[slot] then total, count = total + d.ilvl, count + 1 end
    end
  end
  out.ilvl = count > 0 and math.floor(total / count + 0.5) or nil
  -- who's wearing it: race and body type (for the portrait), class and level
  local _, raceFile, raceId = safe(UnitRace, unit)
  out.race, out.raceId = raceFile, raceId
  out.sex = safe(UnitSex, unit)
  local _, classFile = safe(UnitClass, unit)
  out.class = classFile
  out.level = safe(UnitLevel, unit)
  if unit == "player" then Gear.AddPlayerInfo(out) end
  return out
end

-- Things only your own client knows: spec, professions, achievement points.
function Gear.AddPlayerInfo(out)
  local SI = _G.C_SpecializationInfo
  local idx = safe(SI and SI.GetSpecialization) or safe(_G.GetSpecialization)
  if idx then
    local _, specName = safe(SI and SI.GetSpecializationInfo, idx)
    if not specName then _, specName = safe(_G.GetSpecializationInfo, idx) end
    if type(specName) == "string" then out.spec = specName end
  end
  local p1, p2, arch, fish, cook = safe(_G.GetProfessions)
  local profs = {}
  for _, p in ipairs({ p1, p2, cook, fish, arch }) do
    if p then
      local name, _, rank, maxRank = safe(_G.GetProfessionInfo, p)
      if type(name) == "string" and name:find("%S") then profs[#profs + 1] = { n = name, r = tonumber(rank), m = tonumber(maxRank) } end
    end
  end
  if #profs > 0 then out.profs = profs end
  local pts = safe(_G.GetTotalAchievementPoints)
  if type(pts) == "number" then out.ach = pts end
end

-- Clean gear data from another player's addon (only known fields, sane sizes).
function Gear.Clean(d)
  if type(d) ~= "table" or type(d.slots) ~= "table" then return nil end
  -- a number within sane bounds, or nothing
  local function num(v, hi)
    v = tonumber(v)
    if not v or v ~= v or v < 0 or v > hi then return nil end
    return v
  end
  local clean = { slots = {}, ilvl = num(d.ilvl, 1e5), t = num(d.t, 1e11) }
  for slot, link in pairs(d.slots) do
    if type(slot) == "number" and Gear.SLOT_NAMES[slot] and type(link) == "string" and #link < 300 then clean.slots[slot] = link end
  end
  local function str(v, n) return type(v) == "string" and #v <= n and v or nil end
  clean.race, clean.class, clean.spec = str(d.race, 24), str(d.class, 24), str(d.spec, 30)
  clean.raceId, clean.sex, clean.level, clean.ach = num(d.raceId, 1e4), num(d.sex, 10), num(d.level, 1e3), num(d.ach, 1e7)
  if type(d.profs) == "table" then
    clean.profs = {}
    for i, p in ipairs(d.profs) do
      if i <= 6 and type(p) == "table" and str(p.n, 40) and p.n:find("%S") then clean.profs[#clean.profs + 1] = { n = p.n, r = num(p.r, 1e4), m = num(p.m, 1e4) } end
    end
  end
  return clean
end
Gear.Snapshot = snapshot

---------------------------------------------------------------------------
-- Enchantments (pure: links and slot numbers in, facts out)
---------------------------------------------------------------------------
-- Slots that always take a permanent enchantment under classic-era rules:
-- chest, cloak, wrists, hands, feet and the main hand (one-hand or two-hand).
-- The off hand (17) depends on what is held there: see Gear.CanEnchant.
-- Head, legs and shoulders are left out on purpose (their classic-era
-- "enchants" are quest and reputation rewards; not verified for this client);
-- add them here if the client turns out to take them.
Gear.ENCHANT_SLOTS = { [5] = true, [15] = true, [9] = true, [10] = true, [8] = true, [16] = true }
-- what can be enchanted in the off hand: a shield or a weapon, never a held item
local OFFHAND_ENCHANTS = { INVTYPE_SHIELD = true, INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true }

-- The enchantment in an item link (the second number: item:<id>:<enchant>:...),
-- or nil when there is none.
function Gear.EnchantOf(link)
  if type(link) ~= "string" then return nil end
  local id = tonumber(link:match("item:%d+:(%d+)"))
  return id and id > 0 and id or nil
end

-- Can the item in this slot be enchanted? False for an empty slot. For the off
-- hand the item's kind decides (loc = its equip location, looked up when not given;
-- unknown means no, so nothing is marked by mistake).
function Gear.CanEnchant(slot, link, loc)
  if type(link) ~= "string" or not Items.IdFromLink(link) then return false end
  if Gear.ENCHANT_SLOTS[slot] then return true end
  if slot ~= 17 then return false end
  loc = loc or Items.Describe(link).loc
  return OFFHAND_ENCHANTS[loc or ""] == true
end

-- How a set of gear stands: { done = enchanted, total = could be, missing = { [slot] = true } }.
function Gear.EnchantSummary(gear)
  local out = { done = 0, total = 0, missing = {} }
  local slots = type(gear) == "table" and type(gear.slots) == "table" and gear.slots or {}
  for slot, link in pairs(slots) do
    if Gear.CanEnchant(slot, link) then
      out.total = out.total + 1
      if Gear.EnchantOf(link) then out.done = out.done + 1 else out.missing[slot] = true end
    end
  end
  return out
end

-- My professions with the skill of this very moment: { { n = name, r = skill, m = highest } }
function Gear:MyProfessions()
  local out = {}
  Gear.AddPlayerInfo(out)
  return out.profs or self:Mine().profs or {}
end

function Gear:Mine()
  self.mine = self.mine or snapshot("player")
  return self.mine
end

-- My gear as I share it: professions only if my Privacy Ledger allows them.
function Gear:Shareable()
  local mine = self:Mine()
  if mine.profs and not HSQ.Privacy:Allows("professions") then
    local copy = Util.DeepCopy(mine)
    copy.profs = nil
    return copy
  end
  return mine
end

function Gear:Store(name, data)
  local c = cache()
  if not c or type(data) ~= "table" or type(data.slots) ~= "table" then return end
  -- a member who asked to keep their gear private: no copy is kept, from any source
  if name ~= HSQ.Members.me and HSQ.Privacy:Asked(name, "gear") then c[name] = nil; return end
  -- nor their professions, which ride along in a gear copy (an old copy passed
  -- on by somebody else may still hold them)
  if data.profs and name ~= HSQ.Members.me and HSQ.Privacy:Asked(name, "professions") then data.profs = nil end
  data.got = Util.Now()
  c[name] = data
  -- keep the cache small: drop the oldest beyond the limit, and anything too old
  local names = {}
  for n, v in pairs(c) do
    if Util.Now() - (v.got or 0) > CACHE_DAYS * 86400 then c[n] = nil else names[#names + 1] = n end
  end
  if #names > CACHE_MAX then
    table.sort(names, function(a, b) return (c[a].got or 0) < (c[b].got or 0) end)
    for i = 1, #names - CACHE_MAX do c[names[i]] = nil end
  end
  HSQ:Fire("GEAR_UPDATED", name)
end

function Gear:Get(name)
  if name == HSQ.Members.me then return self:Mine() end
  if HSQ.Privacy:Asked(name, "gear") then return nil end
  local c = cache()
  local g = c and c[name]
  -- a copy kept from before they asked: the professions go now, so they are
  -- neither shown nor passed on (Profiles:CopyFor reads through here)
  if g and g.profs and HSQ.Privacy:Asked(name, "professions") then g.profs = nil end
  return g
end

function Gear:Forget(name)
  local c = cache()
  if c and c[name] then c[name] = nil; HSQ:Fire("GEAR_UPDATED", name) end
end
HSQ.Privacy:OnForget("gear", function(name) Gear:Forget(name) end)
HSQ.Privacy:OnForget("professions", function(name)
  local c = cache()
  local g = c and c[name]
  if g and g.profs then g.profs = nil; HSQ:Fire("GEAR_UPDATED", name) end
end)

-- Ask a guildmate's addon for their gear.
function Gear:Request(name)
  if name == HSQ.Members.me then return end
  local m = HSQ.Members:Get(name)
  if m and not m.online then return end
  -- the answer ("GA") is only taken from somebody I asked
  self.asked = self.asked or {}
  if Util.Count(self.asked) > 200 then self.asked = {} end
  self.asked[name] = GetTime()
  HSQ.Comm:Send("GQ", {}, "WHISPER", name, "NORMAL")
end

-- Inspect a nearby player (works without their addon).
function Gear:Inspect(unit)
  if not (UnitExists(unit) and CanInspect and CanInspect(unit)) then return false end
  self.inspecting = Util.UnitName(unit)
  self.inspectUnit = unit
  -- whose answer I wait for: the game answers with this id (INSPECT_READY)
  local guid = _G.UnitGUID and _G.UnitGUID(unit)
  self.inspectGuid = (type(guid) == "string" and not Util.IsSecret(guid)) and guid or nil
  pcall(NotifyInspect, unit)
  return true
end

function Gear:OnEnable()
  local function remake() Gear.mine = snapshot("player"); HSQ:Fire("GEAR_UPDATED", HSQ.Members.me) end
  HSQ:OnWoW("PLAYER_EQUIPMENT_CHANGED", Util.Throttle(remake, 2))
  HSQ:OnWoW("PLAYER_SPECIALIZATION_CHANGED", Util.Throttle(remake, 2))
  HSQ:OnWoW("INSPECT_READY", function(guid)
    local name, unit, want = Gear.inspecting, Gear.inspectUnit, Gear.inspectGuid
    if not name or not unit then return end
    if type(guid) ~= "string" or Util.IsSecret(guid) then guid = nil end
    -- an answer about somebody else (another addon asked, or an earlier
    -- question of mine): not the one I wait for
    if want and guid and guid ~= want then return end
    Gear.inspecting, Gear.inspectUnit, Gear.inspectGuid = nil, nil, nil
    -- the unit ("target", "mouseover") may point at another character by now:
    -- its gear must never be kept under the first one's name
    local now = _G.UnitGUID and _G.UnitGUID(unit)
    if type(now) ~= "string" or Util.IsSecret(now) then now = nil end
    if want and now ~= want then return end
    if Util.UnitName(unit) ~= name then return end
    local data = snapshot(unit)
    if next(data.slots) then Gear:Store(name, data) end
  end)
  -- Guildmates only (anyone can whisper an addon message), and once a minute
  -- per asker: the answer is a dozen packets.
  local askLimit = Util.Limiter(60)
  HSQ.Comm:Register("GQ", function(_, sender)
    -- guildmates, and people on my own friends list in the game; strangers get nothing
    if not (HSQ.Members:Has(sender) or (HSQ.Friends and HSQ.Friends:IsFriend(sender))) then return end
    if not HSQ.Privacy:Allows("gear") or not askLimit(sender) then return end
    HSQ.Comm:Send("GA", Gear:Shareable(), "WHISPER", sender, "BULK")
  end)
  HSQ.Comm:Register("GA", function(d, sender)
    -- only an answer to my own question: a stranger cannot fill the cache
    local at = Gear.asked and Gear.asked[sender]
    if not at or GetTime() - at > 120 then return end
    local clean = Gear.Clean(d)
    if clean then
      local now = Util.Now()
      if (clean.t or 0) > now then clean.t = now end -- their clock runs ahead
      Gear:Store(sender, clean)
    end
  end)
end
