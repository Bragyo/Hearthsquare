-- The raids of WoW: Forever and their bosses in order: the way in the window, also on a day
-- nobody has looted them yet and without the Loot Data. Names only; what they drop comes from
-- the Atlas. { encounter number, name }. Data: ForeverDB.net (https://foreverdb.net), the
-- game's encounter list of build 1.60.1. World of Warcraft content is (c) Blizzard Entertainment.
local _, HSQ = ...
HSQ.LootBosses = {
  [3052] = { { 3491, "Chillhowl" }, { 3484, "Amethrax" }, { 3486, "Elder Tangleclaw" }, { 3490, "Sonya Darkhallow" }, { 3488, "Umbrinoth" } },
  [2981] = {
    { 3337, "Bandalar, Summit Guardian" }, { 3338, "Old Gloomlurker" }, { 3339, "Time-Lost Battalion" }, { 3340, "Sylvestris and Stormwraith" },
    { 3341, "Priestess of the Eclipse" }, { 3342, "The Restoration of Ala'ro" }, { 3343, "Tracker Stillwind" }, { 3344, "Ancient of Decay" },
    { 3345, "Gharalis the Abyssal" }, { 3346, "Kathris the Haunted" }, { 3347, "Council of Thorns" }, { 3348, "Nythus the Dreambound" }, { 3349, "The Wild King" },
  },
  [249] = { { 1084, "Onyxia" } },
}

-- The bosses of a place: the raid's own list in its order (a boss the Atlas knows is the
-- Atlas's entry, with its items), then whatever else the Atlas has there.
function HSQ.LootBosses.Of(inst)
  local out, used = {}, {}
  local has = inst and inst.bosses or {}
  local names = HSQ.Atlas:EncounterNames() or {}
  for _, x in ipairs(inst and inst.map and HSQ.LootBosses[inst.map] or {}) do
    local enc, name = x[1], x[2]
    local mine
    for _, b in ipairs(has) do
      if not used[b] and (b.enc == enc or b.foreverEnc == enc or b.name == name or names[enc] and b.name == names[enc]) then mine = b; break end
    end
    if mine then used[mine] = true end
    out[#out + 1] = mine or { name = name, label = names[enc] or name }
  end
  for _, b in ipairs(has) do if not used[b] then out[#out + 1] = b end end
  return out
end
