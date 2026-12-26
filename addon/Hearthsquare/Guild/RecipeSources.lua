-- Where a recipe comes from: a trainer, a vendor, the creatures that drop its
-- scroll, a quest. The facts are in the Loot Data add-on (RecipeSources.lua,
-- written by tools/build-recipesources.js); without that add-on nothing is said.
-- What players saw in Forever is told apart from what only the Classic data
-- says, and a recipe nobody has a source for says so: nothing here is a guess.
local _, HSQ = ...
local L = HSQ.L

local RS = {}
HSQ.RecipeSources = RS

-- English names, only for when the game does not name the faction
local FACTIONS = { [59] = "Thorium Brotherhood", [270] = "Zandalar Tribe", [529] = "Argent Dawn", [576] = "Timbermaw Hold",
  [609] = "Cenarion Circle" }
local ICON = {
  trainer = "Interface\\Icons\\INV_Misc_Book_09", vendor = "Interface\\Icons\\INV_Misc_Coin_02",
  drop = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01", world = "Interface\\Icons\\INV_Misc_Map_01",
  quest = "Interface\\Icons\\INV_Misc_Note_01", other = "Interface\\Icons\\INV_Box_01",
  none = "Interface\\Icons\\INV_Misc_QuestionMark",
}
RS.ICON = ICON

-- [recipe] = { how, skill, item }, made from the flat lists the first time it is asked
local index, indexOf
local function byRecipe()
  if HSQ.Items and HSQ.Items.LootData then HSQ.Items.LootData() end
  local data = _G.HearthsquareRecipeSources
  if type(data) ~= "table" then return nil end
  if index and indexOf == data then return index, data end
  index, indexOf = {}, data
  local t = type(data.trainer) == "table" and data.trainer or {}
  for i = 1, #t - 1, 2 do index[t[i]] = { how = "trainer", skill = t[i + 1] } end
  for _, id in ipairs(type(data.auto) == "table" and data.auto or {}) do index[id] = { how = "auto" } end
  t = type(data.scroll) == "table" and data.scroll or {}
  for i = 1, #t - 2, 3 do index[t[i]] = { how = "scroll", item = t[i + 1], skill = t[i + 2] } end
  return index, data
end

-- Is the Loot Data add-on here, with its recipe sources?
function RS.Ready() return byRecipe() ~= nil end

-- The skill a recipe asks for, when the data has it
function RS.Skill(recipe)
  local all = byRecipe()
  local e = all and all[recipe]
  return e and (e.skill or 0) > 0 and e.skill or nil
end

-- The recipe a recipe item teaches, by the item's number, or nil
local teaches, teachesOf
function RS.RecipeOf(item)
  local all = byRecipe()
  if not all then return nil end
  if teachesOf ~= all then
    teaches, teachesOf = {}, all
    for recipe, e in pairs(all) do if e.item and (not teaches[e.item] or recipe < teaches[e.item]) then teaches[e.item] = recipe end end
  end
  return teaches[item]
end

-- The recipe item that teaches it, or nil (a trainer does, or nobody knows)
function RS.Item(recipe)
  local all = byRecipe()
  return all and all[recipe] and all[recipe].item or nil
end

-- A place's name, and whether it is not open in Forever yet
local placeNames
local function place(zone)
  local Atlas = HSQ.Atlas
  if type(zone) == "string" then return zone, false end
  if type(zone) ~= "number" or zone == 0 then return nil, false end
  if zone > 0 then return Atlas.ZoneName(zone), false end
  local inst = Atlas:Instance(-zone)
  if inst then return Atlas:DisplayName(inst), false end
  if not placeNames then
    placeNames = {}
    local loot = _G.HearthsquareLootData
    for _, d in ipairs(type(loot) == "table" and type(loot.instances) == "table" and loot.instances or {}) do
      if d.map then placeNames[d.map] = d.name end
    end
  end
  local name = placeNames[-zone]
  return name, name ~= nil and Atlas.Hidden(name)
end

local function percent(p)
  if type(p) ~= "number" or p <= 0 then return "" end
  if p < 0.1 then return "<0.1%" end
  if p < 1 then return string.format("%.1f%%", p) end
  return (p >= 10 or p == math.floor(p)) and string.format("%d%%", math.floor(p + 0.5)) or string.format("%.1f%%", p)
end

local function levels(lo, hi)
  if (lo or 0) <= 0 then return nil end
  if hi and hi > lo then return string.format(L["Level %d to %d"], lo, hi) end
  return string.format(L["Level %d"], lo)
end

local function standing(faction, rank)
  local name = HSQ.QuestBook.FactionName(FACTIONS[faction], faction)
  local label = _G["FACTION_STANDING_LABEL" .. tostring(rank)]
  if not name then return nil end
  return type(label) == "string" and (name .. ": " .. label) or name
end

local function join(...)
  local out = {}
  for i = 1, select("#", ...) do
    local s = select(i, ...)
    if s and s ~= "" then out[#out + 1] = s end
  end
  return table.concat(out, ", ")
end

local SIDES = { A = "Alliance", H = "Horde" }
local cached, cachedOf = {}, nil

-- Every way to a recipe, best first: { { kind, icon, title, line, right, seen, closed, at } }.
--   kind = trainer | auto | vendor | drop | world | quest | other | none
--   seen = players saw it in Forever (nil: only the Classic data, or the game's data, says so)
--   closed = it is in a raid that is not open in Forever yet
--   at = the place's name, when there is one
-- nil without the Loot Data add-on, and for a recipe the data does not know at all.
function RS.Of(recipe)
  local all, data = byRecipe()
  if not all then return nil end
  if cachedOf ~= data then cached, cachedOf = {}, data end
  if cached[recipe] then return cached[recipe] end
  local e = all[recipe]
  local out = {}
  local function add(kind, title, line, right, seen, closed, at)
    out[#out + 1] = { kind = kind, icon = ICON[kind] or ICON.trainer, title = title, line = line or "", right = right or "", seen = seen, closed = closed or nil, at = at }
  end
  if e and e.how == "trainer" then
    add("trainer", L["A trainer of this profession"], (e.skill or 0) > 0 and string.format(L["Skill %d"], e.skill) or "")
  elseif e and e.how == "auto" then
    add("auto", L["Comes with the profession"])
  elseif e and type(data.items) == "table" and type(data.items[e.item]) == "table" then
    local s = data.items[e.item]
    local npcs = type(data.npcs) == "table" and data.npcs or {}
    local rep = type(s.rep) == "table" and standing(s.rep[1], s.rep[2]) or nil
    -- everything the Zandalar Tribe sells waits for Zul'Gurub (see OPEN in Raid/SupplyData.lua)
    local waits = s.rep and s.rep[1] == 270 and not (HSQ.SupplyData and HSQ.SupplyData.OPEN and HSQ.SupplyData.OPEN.zandalar) or false
    local closedRows = {}
    for i, id in ipairs(s.v or {}) do
      local n = npcs[id]
      if n then
        local where = place(n[4])
        local spot = n[5] and string.format("%s (%d, %d)", where or "", math.floor(n[5] + 0.5), math.floor(n[6] + 0.5)) or where
        add("vendor", n[1], join(string.format(L["Sold in %s"], spot or "?"), SIDES[n[7]] and L[SIDES[n[7]]], s.lim and L["limited stock"], rep, waits and L["not in the game yet"]), "", i <= (s.vs or 0), waits, where)
      end
    end
    if (s.vn or 0) > #(s.v or {}) then add("vendor", string.format(L["and %d more vendors"], s.vn - #s.v)) end
    for _, id in ipairs(s.q or {}) do
      local q = type(data.quests) == "table" and data.quests[id]
      if q then
        local fname, points = tostring(q[5] or ""):match("^([^,]-) (%d+)")
        local needs = fname and join(fname .. ": " .. (HSQ.QuestBook.StandingName(tonumber(points)) or points)) or nil
        add("quest", q[1], join(L["Quest"], levels(q[2]), (place(q[3])), SIDES[q[4]] and L[SIDES[q[4]]], needs), nil, nil, nil, (place(q[3])))
      end
    end
    -- the drop players saw in Forever; one ForeverDB has no name for counts only when nothing else is known
    local d = s.d or {}
    local named = type(s.seen) == "table" and s.seen[1] ~= ""
    if named or (type(s.seen) == "table" and #d == 0 and not s.w) then
      local more, n = (s.seen[3] or 1) - 1, npcs[s.seen[4]]
      add("drop", named and s.seen[1] or L["A creature, its name is not known"], join(n and levels(n[2], n[3]), n and (place(n[4])),
        more > 0 and HSQ.Util.Plural(more, L["and 1 more creature"], L["and %d more creatures"])), percent(s.seen[2]), true, nil, n and (place(n[4])) or nil)
    end
    for i = 1, #d - 1, 2 do
      local n = npcs[d[i]]
      if n and not (s.seen and s.seen[1] == n[1]) then
        local where, closed = place(n[4])
        local row = { kind = "drop", icon = ICON.drop, title = n[1], line = join(levels(n[2], n[3]), where, closed and L["not in the game yet"]), right = percent(d[i + 1]), closed = closed or nil, at = where }
        -- a raid that is not open comes after everything that can be reached
        if closed then closedRows[#closedRows + 1] = row else out[#out + 1] = row end
      end
    end
    for _, row in ipairs(closedRows) do out[#out + 1] = row end
    if (s.dn or 0) > #d / 2 then add("drop", string.format(L["and %d more creatures"], s.dn - #d / 2)) end
    if type(s.w) == "table" then add("world", L["Creatures everywhere"], join(levels(s.w[1], s.w[2]), L["very rare"])) end
    if s.o then add("other", L["Chests and other objects"]) end
    if s.p then add("other", L["Picking pockets"]) end
    if s.c then add("other", L["Lockboxes and other containers"]) end
  end
  if #out == 0 then add("none", L["No source known"], L["It may not be in the game yet."]) end
  cached[recipe] = out
  return out
end

-- One short line for a list: "Trainer, skill 150", "Vendor: Kzixx", "Drop: Legashi Rogue".
function RS.Short(recipe)
  local rows = RS.Of(recipe)
  local r = rows and rows[1]
  if not r then return nil end
  if r.kind == "trainer" then return RS.Skill(recipe) and string.format(L["Trainer, skill %d"], RS.Skill(recipe)) or L["Trainer"] end
  if r.closed then return L["Not in the game yet"] end
  if r.kind == "vendor" then return string.format(L["Vendor: %s"], r.title) end
  if r.kind == "quest" then return string.format(L["Quest: %s"], r.title) end
  if r.kind == "drop" then return string.format(L["Drop: %s"], r.title) end
  if r.kind == "world" then return string.format(L["Drop: %s"], r.title .. ", " .. r.line) end
  return r.title
end

-- Can it be had this way? way = trainer | vendor | drop | quest (the choices on "My professions")
local WAY = { trainer = "trainer", auto = "trainer", vendor = "vendor", drop = "drop", world = "drop", quest = "quest" }
function RS.Has(recipe, way)
  for _, r in ipairs(RS.Of(recipe) or {}) do if WAY[r.kind] == way then return true end end
  return false
end

-- The one line in a recipe scroll's own tooltip: "Drop: Legashi Rogue, Azshara (+2 more)".
-- nil when the item teaches nothing, or nobody has a source for it: then nothing is said.
function RS.ScrollLine(item)
  local recipe = RS.RecipeOf(item)
  local rows = recipe and RS.Of(recipe)
  local r = rows and rows[1]
  if not r or r.kind == "none" then return nil end
  local text = RS.Short(recipe)
  if r.closed then return text end
  if r.at then text = text .. ", " .. r.at end
  if #rows > 1 then text = text .. " " .. string.format(L["(+%d more)"], #rows - 1) end
  return text, r.seen
end

-- One source in one line, for the chat: "Elixir of the Mongoose: Jadefire Rogue, Level 50 to 51, Felwood, 4%"
function RS.Say(name, r)
  return (name and name ~= "" and (name .. ": ") or "") .. join(r.title, r.line, r.right)
end

-- All of it as text, for a tooltip. max = how many lines at most.
function RS.Text(recipe, max)
  local rows = RS.Of(recipe)
  if not rows then return nil end
  local out = {}
  for i, r in ipairs(rows) do
    if i > (max or 6) then out[#out + 1] = string.format(L["and %d more"], #rows - i + 1) break end
    out[#out + 1] = r.title .. (r.line ~= "" and ("\n   " .. r.line) or "") .. (r.right ~= "" and (", " .. r.right) or "")
  end
  return table.concat(out, "\n")
end

-- (the language can change what a zone is called; the tests start over too)
function RS.Reset() index, indexOf, cached, cachedOf, placeNames, teaches, teachesOf = nil, nil, {}, nil, nil, nil, nil end
