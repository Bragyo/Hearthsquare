-- The quests of every dungeon, for the Quests tab of the Loot Atlas.
--   * The list comes with Hearthsquare Loot Data (QuestData.lua, built by
--     tools/build-questdata.js from EverlookDB, CMaNGOS and ForeverDB.net).
--   * Names, givers and zones there are in English; the quest's own name is
--     asked from the game in the player's language and used once it answers.
--   * Who in the guild is on a quest stays in World/Quests.lua; this file only
--     knows what a quest is.
local _, HSQ = ...
local QuestBook = HSQ:NewModule("QuestBook")
local L = HSQ.L

QuestBook.CREDIT = "Game data read from EverlookDB (https://everlookdb.com); quest givers in the new dungeons from EG Link and AllTheThings"
QuestBook.CLASSIC_CREDIT = "Objectives: CMaNGOS Classic DB"
-- the game's crests of the two sides (checked on Forever)
QuestBook.CREST = { A = "AllianceEmblem", H = "HordeEmblem" }

local byMap, byId

-- The data add-on's table (nil until the Loot Atlas has loaded the add-on, or without it).
function QuestBook:Data()
  local d = _G.HearthsquareQuestData
  return type(d) == "table" and type(d.places) == "table" and d or nil
end

local function index()
  if byId then return end
  local d = QuestBook:Data()
  if not d then return end
  byMap, byId = {}, {}
  for map, list in pairs(d.places) do
    if type(map) == "number" and type(list) == "table" then
      local keep = {}
      for _, q in ipairs(list) do
        if type(q) == "table" and type(q.id) == "number" and type(q.t) == "string" then
          keep[#keep + 1] = q
          byId[q.id] = q
        end
      end
      byMap[map] = keep
    end
  end
end

-- The quests of a place (an Atlas name or instance), { entry, ... } in the data's order.
function QuestBook:For(place)
  index()
  if not byMap then return {} end
  local inst = type(place) == "table" and place or (HSQ.Atlas and HSQ.Atlas:Instance(place))
  local map = inst and inst.map
  return (map and byMap[map]) or {}
end

-- One quest's entry, or nil.
function QuestBook:Get(id)
  index()
  return byId and byId[id] or nil
end

-- Does the data add-on hold quests at all?
function QuestBook:Has()
  index()
  return byId ~= nil and next(byId) ~= nil
end

---------------------------------------------------------------------------
-- words for the screen
---------------------------------------------------------------------------
local asked = {}
-- The quest's name in the player's language once the game has it, else the English one.
function QuestBook.Title(id, fallback)
  local get = C_QuestLog and C_QuestLog.GetTitleForQuestID
  if type(id) == "number" and type(get) == "function" then
    local ok, t = pcall(get, id)
    if ok and type(t) == "string" and t ~= "" and not HSQ.Util.IsSecret(t) then return t end
    local load = C_QuestLog.RequestLoadQuestByID
    if not asked[id] and type(load) == "function" then
      asked[id] = true
      pcall(load, id)
    end
  end
  return fallback or ("#" .. tostring(id))
end

-- "Alliance" / "Horde" in the game's own words.
function QuestBook.SideName(side)
  if side == "A" then return _G.FACTION_ALLIANCE or L["Alliance"] end
  if side == "H" then return _G.FACTION_HORDE or L["Horde"] end
  return L["Both sides"]
end

-- The side I play: "A", "H" or nil while the game does not say.
function QuestBook.MySide()
  local f = type(UnitFactionGroup) == "function" and UnitFactionGroup("player")
  if f == "Alliance" then return "A" elseif f == "Horde" then return "H" end
  return nil
end

-- The classes a quest is for, in the game's words ("Warlock", "Druid and Mage"); nil for all.
function QuestBook.ClassText(entry)
  if type(entry) ~= "table" or type(entry.cl) ~= "table" or #entry.cl == 0 then return nil end
  local names = {}
  local loc = _G.LOCALIZED_CLASS_NAMES_MALE or {}
  for _, token in ipairs(entry.cl) do names[#names + 1] = loc[token] or (token:sub(1, 1) .. token:sub(2):lower()) end
  return table.concat(names, ", ")
end

-- Is the quest for me (my side and my class)? true when not known.
function QuestBook.ForMe(entry)
  if type(entry) ~= "table" then return true end
  local side = QuestBook.MySide()
  if entry.s and side and entry.s ~= side then return false end
  if type(entry.cl) == "table" and #entry.cl > 0 and type(UnitClass) == "function" then
    local _, token = UnitClass("player")
    if token then
      for _, c in ipairs(entry.cl) do if c == token then return true end end
      return false
    end
  end
  return true
end

-- A Classic objective with the game's placeholders filled for me:
-- $B a line break, $N my name, $C my class, $R my race, $Gman:woman; by my body type.
function QuestBook.Objective(text)
  if type(text) ~= "string" or text == "" then return nil end
  text = text:gsub("%$[Bb]", "\n")
  local name = type(UnitName) == "function" and UnitName("player") or nil
  local class = type(UnitClass) == "function" and UnitClass("player") or nil
  local race = type(UnitRace) == "function" and UnitRace("player") or nil
  local sex = type(UnitSex) == "function" and UnitSex("player") or 2
  text = text:gsub("%$[Gg]([^:;]*):([^;]*);", function(a, b) return sex == 3 and b or a end)
  text = text:gsub("%$[Nn]", (type(name) == "string" and not HSQ.Util.IsSecret(name)) and name or L["you"])
  text = text:gsub("%$[Cc]", type(class) == "string" and class or "")
  text = text:gsub("%$[Rr]", type(race) == "string" and race or "")
  return text
end

-- "Scout Riell, Westfall"; "Ghostly Attendant"; nil when nobody is known.
function QuestBook.Person(name, zone)
  if type(name) ~= "string" or name == "" then return nil end
  if type(zone) == "string" and zone ~= "" then return name .. ", " .. zone end
  return name
end

-- "2,300 XP, 7s" (nil when the quest gives neither)
function QuestBook.AlsoText(entry)
  local parts = {}
  if type(entry.xp) == "number" and entry.xp > 0 then parts[#parts + 1] = string.format(L["%s XP"], type(BreakUpLargeNumbers) == "function" and BreakUpLargeNumbers(entry.xp) or tostring(entry.xp)) end
  local money = type(entry.c) == "number" and entry.c > 0 and HSQ.LootBrowser and HSQ.LootBrowser.PriceText(entry.c) or ""
  if money ~= "" then parts[#parts + 1] = money end
  return #parts > 0 and table.concat(parts, ", ") or nil
end

-- "Level 17, from 14"
function QuestBook.LevelText(entry)
  if type(entry) ~= "table" or not entry.l then return "" end
  if entry.m and entry.m ~= entry.l then return string.format(L["Level %d, from %d"], entry.l, entry.m) end
  return string.format(L["Level %d"], entry.l)
end

function QuestBook:OnEnable()
  -- a quest name the game was asked for has arrived: the Atlas redraws its names
  -- (at most twice a second, like item names: a dungeon's names arrive one by one)
  local pending = false
  HSQ:OnWoW("QUEST_DATA_LOAD_RESULT", function(id, ok)
    if not (ok and asked[id]) or pending then return end
    pending = true
    C_Timer.After(0.5, function() pending = false; HSQ:Fire("ATLAS_NAMES") end)
  end)
end
