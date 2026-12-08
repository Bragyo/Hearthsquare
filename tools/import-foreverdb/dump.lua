-- Reads two data files of the ForeverDB.net Companion (Data/Loot.lua and
-- Data/Dungeons.lua) and prints the dungeons that are new in WoW: Forever as
-- plain lines for import.js. The files are data only; each runs in an empty
-- environment, so nothing in them can reach this PC.
--   lua5.1 dump.lua <Loot.lua> <Dungeons.lua>
-- Output, tab separated:
--   V <built>
--   I <map> <min> <max> <name>
--   B <encounter or 0> <kills> <name>      a boss, in the game's order
--   T                                      the place's other drops
--   R <item>:<chance> <item>:<chance> ...  the rows of the boss or T line above
--   O <map> <name>                         an older (vanilla) dungeon or raid; its B, T
--                                          and R lines follow as above, but only rows of
--                                          uncommon quality and better (rare and better
--                                          for other drops), by the game's quality
-- After every new dungeon, the older ones follow.
local lootPath, dungeonPath = arg[1], arg[2]

local function load(path)
  local chunk = assert(loadfile(path))
  setfenv(chunk, {})
  local ns = {}
  chunk("ForeverDB", ns)
  return ns
end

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

print("V\t" .. clean(db.built or ""))
for _, inst in ipairs(db.inst) do
  if inst.forever == true and type(inst.id) == "number" and type(inst.name) == "string" then
    local min, max = tostring(inst.lv or ""):match("^(%d+)%-(%d+)$")
    if not min then min = tostring(inst.lv or ""):match("^(%d+)$"); max = min end
    print(string.format("I\t%d\t%s\t%s\t%s", inst.id, min or "0", max or "0", clean(inst.name)))
    place(inst)
  end
end
for _, inst in ipairs(db.inst) do
  if inst.forever ~= true and type(inst.id) == "number" and type(inst.name) == "string" then
    print(string.format("O\t%d\t%s", inst.id, clean(inst.name)))
    place(inst, atLeast(2), atLeast(3))
  end
end
