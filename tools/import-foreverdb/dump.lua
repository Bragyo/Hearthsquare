-- Reads data files of the ForeverDB.net Companion (Data/Loot.lua, Data/Dungeons.lua
-- and, when given, Data/Raids.lua) and prints the dungeons and raids that are new in
-- WoW: Forever as plain lines for import.js. The files are data only; each runs in an
-- empty environment, so nothing in them can reach this PC.
--   lua5.1 dump.lua <Loot.lua> <Dungeons.lua> [Raids.lua] [GearSources.lua]
-- From Raids.lua only four facts are read per raid: its map number, its size, its
-- level and whether a boss there has loot rows. Never its tips, abilities or lists.
-- From GearSources.lua only the drops its own label calls seen in Forever, and only in
-- the new raids: map, item and the creature that dropped it.
-- Output, tab separated:
--   V <built>
--   I <map> <min> <max> <name> <kind> <size>   kind = dungeon or raid, size = players (0 = not known)
--   B <encounter or 0> <kills> <name>      a boss, in the game's order
--   T                                      the place's other drops
--   R <item>:<chance> <item>:<chance> ...  the rows of the boss or T line above
--   O <map> <name>                         an older (vanilla) dungeon or raid; its B, T
--                                          and R lines follow as above, but only rows of
--                                          uncommon quality and better (rare and better
--                                          for other drops), by the game's quality
--   W <map> <rows> <name>                  Raids.lua has loot rows not marked as Classic for a new
--                                          raid that Loot.lua has no rows for (import.js warns)
--   S <map> <item> <name>                  GearSources.lua: players saw this creature of a new raid drop it
-- After every new dungeon, the older ones follow.
local lootPath, dungeonPath, raidsPath, gearPath = arg[1], arg[2], arg[3], arg[4]

local load = dofile("tools/import-foreverdb/loaddata.lua")

local function split(s, sep)
  local out, from = {}, 1
  while true do
    local at = s:find(sep, from, true)
    if not at then out[#out + 1] = s:sub(from); break end
    out[#out + 1] = s:sub(from, at - 1)
    from = at + 1
  end
  return out
end

-- "item:pct:src[:h[:kills[:seen]]]" rows; only the ones marked f (seen in Forever).
-- keep(id), when given, decides which items are taken.
local function rows(text, keep)
  local list, seen, kills = {}, {}, 0
  if type(text) ~= "string" or text == "" then return list, kills end
  for _, row in ipairs(split(text, ";")) do
    local p = split(row, ":")
    local id, pct, src = tonumber(p[1]), tonumber(p[2]), p[3]
    if id and pct and src == "f" and id == math.floor(id) and id > 0 and not seen[id] and (not keep or keep(id)) then
      seen[id] = true
      if pct < 0 or pct > 100 then pct = 0 end
      list[#list + 1] = string.format("%d:%s", id, tostring(pct))
      kills = math.max(kills, tonumber(p[5]) or 0)
    end
  end
  return list, kills
end

local dungeonFile = load(dungeonPath)
local db = load(lootPath).lootDB
local dungeons = dungeonFile.dungeons
assert(type(db) == "table" and type(db.inst) == "table", "Loot.lua: no lootDB.inst")
assert(type(dungeons) == "table", "Dungeons.lua: no dungeons")

-- the game's quality of each item seen in a dungeon: dgItems[item] = "name|quality"
-- (only the quality is used; the game gives the name at run time)
local quality = {}
for id, v in pairs(type(dungeonFile.dgItems) == "table" and dungeonFile.dgItems or {}) do
  local q = type(v) == "string" and tonumber(v:match("|(%d+)$"))
  if type(id) == "number" and q then quality[id] = q end
end
-- an item of unknown quality is kept: the game knows it, the file does not
local function atLeast(q) return function(id) return (quality[id] or q) >= q end end

local function clean(s) return (tostring(s):gsub("[%c]", " ")) end

local function place(inst, keepBoss, keepTrash)
  -- the game's own encounter numbers, by boss name: "order:encounter:name|..."
  local enc = {}
  local d = dungeons[inst.id]
  if type(d) == "table" and type(d.boss) == "string" then
    for _, part in ipairs(split(d.boss, "|")) do
      local _, e, n = part:match("^(%d+):(%d+):(.+)$")
      if n then enc[n] = tonumber(e) end
    end
  end
  for _, b in ipairs(inst.bosses or {}) do
    if type(b.name) == "string" then
      local list, kills = rows(b.loot, keepBoss)
      print(string.format("B\t%d\t%d\t%s", enc[b.name] or 0, kills, clean(b.name)))
      if #list > 0 then print("R\t" .. table.concat(list, " ")) end
    end
  end
  local list = rows(inst.trash, keepTrash)
  if #list > 0 then
    print("T")
    print("R\t" .. table.concat(list, " "))
  end
end

-- the raids' facts from Raids.lua, by map number: size, level, and the loot rows a
-- boss there has that are not Classic data (only counted, for the warning)
local raidFacts = {}
if raidsPath then
  local cover = load(raidsPath).raidCover
  for _, r in ipairs(type(cover) == "table" and type(cover.raids) == "table" and cover.raids or {}) do
    if type(r) == "table" and type(r.dungeon) == "number" then
      local rows = 0
      for _, b in ipairs(type(r.bosses) == "table" and r.bosses or {}) do
        for _, l in ipairs(type(b) == "table" and type(b.loot) == "table" and b.loot or {}) do
          if type(l) == "table" and l.src ~= "classic" then rows = rows + 1 end
        end
      end
      raidFacts[r.dungeon] = { size = tonumber(r.size) or 0, lv = tonumber(r.lv) or 0, rows = rows }
    end
  end
end

-- the drops seen from a named creature in a new raid: "item|name|groups|flags|side|twin|limit|sources",
-- the item's number in base 36, the sources "kind^map^creature^chance^count^label" joined by "~";
-- kind d = a drop, label s = seen in Forever (the other labels are not taken)
local function gearSeen(raids)
  if not gearPath then return end
  local text = load(gearPath).gfItemText
  assert(type(text) == "string", "GearSources.lua: no gfItemText")
  for _, row in ipairs(split(text, "\n")) do
    local p = split(row, "|")
    local id = #p >= 8 and tonumber(p[1], 36)
    for _, src in ipairs(id and split(table.concat(p, "|", 8), "~") or {}) do
      local s = split(src, "^")
      if s[1] == "d" and s[6] == "s" and raids[tonumber(s[2]) or 0] and (s[3] or "") ~= "" then
        print(string.format("S\t%s\t%d\t%s", s[2], id, clean(s[3])))
      end
    end
  end
end

local newRaids = {}
print("V\t" .. clean(db.built or ""))
for _, inst in ipairs(db.inst) do
  if inst.forever == true and type(inst.id) == "number" and type(inst.name) == "string" then
    local min, max = tostring(inst.lv or ""):match("^(%d+)%-(%d+)$")
    if not min then min = tostring(inst.lv or ""):match("^(%d+)$"); max = min end
    local d, r = dungeons[inst.id], raidFacts[inst.id]
    local raid = (type(d) == "table" and d.kind == "raid") or r ~= nil
    -- a dungeon whose level Loot.lua leaves out has it in Dungeons.lua ("35:40:0")
    if (tonumber(min) or 0) == 0 and type(d) == "table" then
      local lo, hi = tostring(d.lv or ""):match("^(%d+):(%d+)")
      if (tonumber(lo) or 0) > 0 and (tonumber(hi) or 0) >= tonumber(lo) then min, max = lo, hi end
    end
    -- a raid nobody has looted yet has no level in Loot.lua or Dungeons.lua: Raids.lua has it
    if (tonumber(min) or 0) == 0 and r and r.lv > 0 then min, max = tostring(r.lv), tostring(r.lv) end
    local size = (r and r.size > 0 and r.size) or (type(d) == "table" and tonumber(d.size)) or 0
    print(string.format("I\t%d\t%s\t%s\t%s\t%s\t%d", inst.id, min or "0", max or "0", clean(inst.name), raid and "raid" or "dungeon", size))
    place(inst)
    if raid then newRaids[inst.id] = true end
    if r and r.rows > 0 then
      local own = 0
      for _, b in ipairs(inst.bosses or {}) do own = own + #rows(b.loot) end
      if own == 0 then print(string.format("W\t%d\t%d\t%s", inst.id, r.rows, clean(inst.name))) end
    end
  end
end
for _, inst in ipairs(db.inst) do
  if inst.forever ~= true and type(inst.id) == "number" and type(inst.name) == "string" then
    print(string.format("O\t%d\t%s", inst.id, clean(inst.name)))
    place(inst, atLeast(2), atLeast(3))
  end
end
gearSeen(newRaids)
