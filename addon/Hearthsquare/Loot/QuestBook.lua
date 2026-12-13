-- The quests of every dungeon, for the Quests tab of the Loot Atlas.
--   * The list comes with Hearthsquare Loot Data (QuestData.lua, built by
--     tools/build-questdata.js from EverlookDB, CMaNGOS and ForeverDB.net).
--   * Names, givers and zones there are in English; the quest's own name is
--     asked from the game in the player's language and used once it answers.
--   * Who in the guild is on a quest stays in World/Quests.lua; this file only
--     knows what a quest is: its facts, the quests before and after it (its chain),
--     what it asks of me, and how it stands for me (open, locked, on it, ready, done).
local _, HSQ = ...
local QuestBook = HSQ:NewModule("QuestBook")
local L = HSQ.L

QuestBook.CREDIT = "Game data read from EverlookDB (https://everlookdb.com); quest givers in the new dungeons from EG Link and AllTheThings"
-- (the story text of the quests that are new in WoW: Forever is the game's own,
-- read from EverlookDB since 2026-12-12: it is under QuestBook.CREDIT, "game data")
QuestBook.CLASSIC_CREDIT = "Classic quest facts and texts: CMaNGOS Classic DB"
QuestBook.CHAIN_MAX = 60 -- quests before one quest, at most (the longest real chain is 28)
-- the list marks: the game's own quest marks (checked on Forever)
QuestBook.MARK = {
  open = { atlas = "questnormal" },
  ready = { atlas = "questturnin" },
  on = { atlas = "questturnin", grey = true },
  locked = { atlas = "questlog-questtypeicon-lock" },
  done = { file = "Interface\\RaidFrame\\ReadyCheck-Ready" },
}
QuestBook.TICK = "Interface\\RaidFrame\\ReadyCheck-Ready"
QuestBook.CROSS = "Interface\\RaidFrame\\ReadyCheck-NotReady"
-- the races the data names in English: the game's number (for its name in my language) and its token
local RACES = {
  Human = { 1, "Human" }, Orc = { 2, "Orc" }, Dwarf = { 3, "Dwarf" }, ["Night Elf"] = { 4, "NightElf" },
  Undead = { 5, "Scourge" }, Tauren = { 6, "Tauren" }, Gnome = { 7, "Gnome" }, Troll = { 8, "Troll" },
}
-- reputation points to the game's standing ("Friendly" is FACTION_STANDING_LABEL5)
local STANDINGS = { { 42000, 8 }, { 21000, 7 }, { 9000, 6 }, { 3000, 5 }, { 0, 4 } }
-- the game's crests of the two sides (checked on Forever)
QuestBook.CREST = { A = "AllianceEmblem", H = "HordeEmblem" }

local byMap, byId, chainById
local beforeMemo = {}

-- The data add-on's table (nil until the Loot Atlas has loaded the add-on, or without it).
function QuestBook:Data()
  local d = _G.HearthsquareQuestData
  return type(d) == "table" and type(d.places) == "table" and d or nil
end

local function index()
  if byId then return end
  local d = QuestBook:Data()
  if not d then return end
  byMap, byId, chainById, beforeMemo = {}, {}, {}, {}
  for id, e in pairs(type(d.chain) == "table" and d.chain or {}) do
    if type(id) == "number" and type(e) == "table" and type(e.t) == "string" then chainById[id] = e end
  end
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

-- Is my class one of the quest's? true, false, or nil when the game does not say (or it is for all).
function QuestBook.ClassFits(entry)
  if type(entry) ~= "table" or type(entry.cl) ~= "table" or #entry.cl == 0 or type(UnitClass) ~= "function" then return nil end
  local _, token = UnitClass("player")
  if type(token) ~= "string" then return nil end
  for _, c in ipairs(entry.cl) do if c == token then return true end end
  return false
end

-- Is my race one of the quest's? true, false, or nil when not known (a race the add-on has no token for).
function QuestBook.RaceFits(entry)
  if type(entry) ~= "table" or type(entry.rc) ~= "table" or #entry.rc == 0 or type(UnitRace) ~= "function" then return nil end
  local _, token = UnitRace("player")
  if type(token) ~= "string" then return nil end
  local unknown = false
  for _, name in ipairs(entry.rc) do
    local r = RACES[name]
    if not r then unknown = true elseif r[2] == token then return true end
  end
  if unknown then return nil end
  return false
end

-- The races a quest is for, in the game's words where it knows them; nil for all.
function QuestBook.RaceText(entry)
  if type(entry) ~= "table" or type(entry.rc) ~= "table" or #entry.rc == 0 then return nil end
  local names = {}
  local info = _G.C_CreatureInfo and _G.C_CreatureInfo.GetRaceInfo
  for _, name in ipairs(entry.rc) do
    local r, said = RACES[name], nil
    if r and type(info) == "function" then
      local ok, t = pcall(info, r[1])
      if ok and type(t) == "table" and type(t.raceName) == "string" and t.raceName ~= "" then said = t.raceName end
    end
    names[#names + 1] = said or name
  end
  return table.concat(names, ", ")
end

-- Does the quest suit a player of that side with my class and race? (side nil: any side)
function QuestBook.Suits(entry, side)
  if type(entry) ~= "table" then return true end
  if entry.s and side and entry.s ~= side then return false end
  if QuestBook.ClassFits(entry) == false then return false end
  if QuestBook.RaceFits(entry) == false then return false end
  return true
end

-- Is the quest for me (my side, my class and my race)? true when not known.
function QuestBook.ForMe(entry)
  return QuestBook.Suits(entry, QuestBook.MySide())
end

---------------------------------------------------------------------------
-- the chain: the quests before a quest and after it
---------------------------------------------------------------------------
-- The facts of any quest the data names: a dungeon's own, or one of a chain.
function QuestBook:Step(id)
  index()
  return byId and (byId[id] or chainById[id]) or nil
end

-- The quests straight before one that suit that side (all of them when none does).
local function parents(self, entry, side)
  local p = entry and entry.p
  if type(p) == "number" then p = { p } end
  if type(p) ~= "table" then return {} end
  local known, fit = {}, {}
  for _, id in ipairs(p) do
    local e = type(id) == "number" and self:Step(id)
    if e then
      known[#known + 1] = id
      if QuestBook.Suits(e, side) then fit[#fit + 1] = id end
    end
  end
  return #fit > 0 and fit or known
end

-- The quests to do before this one, first to last: { { id = n, ref = its facts }, ... }.
-- Where the data names several quests straight before one, the copies for the other side, another
-- class or another race are left out; what stays is all needed.
function QuestBook:Before(id)
  index()
  local e = self:Step(id)
  if not e then return {} end
  local side = e.s or QuestBook.MySide()
  local key = id .. (side or "")
  if beforeMemo[key] then return beforeMemo[key] end
  local out, seen = {}, { [id] = true }
  local function walk(entry, depth)
    if depth > QuestBook.CHAIN_MAX then return end
    for _, p in ipairs(parents(self, entry, side)) do
      if not seen[p] and #out < QuestBook.CHAIN_MAX then
        seen[p] = true
        local pe = self:Step(p)
        walk(pe, depth + 1)
        out[#out + 1] = { id = p, ref = pe }
      end
    end
  end
  walk(e, 0)
  if QuestBook.MySide() then beforeMemo[key] = out end
  return out
end

-- The quests that follow this one (for its side, my class and my race): { { id, ref }, ... }.
function QuestBook:After(id)
  local e = self:Step(id)
  local out = {}
  if not e or type(e.n) ~= "table" then return out end
  local side = e.s or QuestBook.MySide()
  for _, n in ipairs(e.n) do
    local ne = type(n) == "number" and self:Step(n)
    if ne and QuestBook.Suits(ne, side) then out[#out + 1] = { id = n, ref = ne } end
  end
  return out
end

-- Where the quest stands in its chain: its step and the chain's length (1, 1 for a quest alone).
function QuestBook:StepOf(id)
  local e = self:Step(id)
  if not e then return 1, 1 end
  local step = #self:Before(id) + 1
  local total = math.max(step, type(e.st) == "number" and e.st or 0)
  if #self:After(id) > 0 then total = math.max(total, step + 1) end
  return step, total
end

-- Have I done the quest? (the game's own record; false when it does not say)
function QuestBook.IsDone(id)
  local flagged = C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted
  if type(id) ~= "number" or type(flagged) ~= "function" then return false end
  local ok, v = pcall(flagged, id)
  if not ok or HSQ.Util.IsSecret(v) then return false end
  return v == true
end

-- How many of the quests before this one I still have to do, and how many I have done.
-- With one quest straight before it, that one done means all are behind me; with several, one done
-- is taken as enough (the data cannot tell "all of these" from "one of these").
function QuestBook:Left(id)
  local e = self:Step(id)
  local before = self:Before(id)
  if not e or #before == 0 then return 0, 0 end
  for _, p in ipairs(parents(self, e, e.s or QuestBook.MySide())) do
    if QuestBook.IsDone(p) then return 0, #before end
  end
  local done = 0
  for _, s in ipairs(before) do if QuestBook.IsDone(s.id) then done = done + 1 end end
  return #before - done, done
end

-- How a quest stands for me: "ready" (to hand in), "on" (I carry it), "done", "locked" or "open".
-- For a locked one the second value says why: "other" (not my side, class or race), "level", "chain".
-- mine: my own progress on it (a row of HSQ.Quests), or nil.
function QuestBook:State(id, mine)
  if mine and mine.complete then return "ready" end
  if mine then return "on" end
  local e = self:Get(id)
  if QuestBook.IsDone(id) and not (e and e.rpt) then return "done" end
  if not e then return "open" end
  if not QuestBook.ForMe(e) then return "locked", "other" end
  local level = type(UnitLevel) == "function" and UnitLevel("player") or nil
  if type(level) == "number" and level > 0 and e.m and level < e.m then return "locked", "level" end
  if self:Left(id) > 0 then return "locked", "chain" end
  return "open"
end

---------------------------------------------------------------------------
-- what a quest asks of me
---------------------------------------------------------------------------
-- A faction's name in my language when the game knows its number, else the data's English name.
function QuestBook.FactionName(name, id)
  local get = _G.C_Reputation and _G.C_Reputation.GetFactionDataByID
  if type(id) == "number" and type(get) == "function" then
    local ok, d = pcall(get, id)
    if ok and type(d) == "table" and type(d.name) == "string" and d.name ~= "" and not HSQ.Util.IsSecret(d.name) then return d.name, d end
  end
  return name
end

-- A profession's name in my language, by the game's number; nil when the game does not know it.
function QuestBook.SkillName(id)
  local get = C_TradeSkillUI and C_TradeSkillUI.GetTradeSkillDisplayName
  if type(id) ~= "number" or type(get) ~= "function" then return nil end
  local ok, name = pcall(get, id)
  return ok and type(name) == "string" and name ~= "" and name or nil
end

-- My skill in a profession (by the game's number): a number, 0 when I do not have it, nil when unknown.
function QuestBook.MySkill(id)
  if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return nil end
  local ok, a, b, c, d, f = pcall(GetProfessions)
  if not ok then return nil end
  for _, slot in ipairs({ a or false, b or false, c or false, d or false, f or false }) do
    if slot then
      local ok2, _, _, rank, _, _, _, line = pcall(GetProfessionInfo, slot)
      if ok2 and line == id and type(rank) == "number" then return rank end
    end
  end
  return 0
end

-- "Revered" for 21000 points, in the game's words; nil when the game has no word for it.
function QuestBook.StandingName(points)
  for _, s in ipairs(STANDINGS) do
    if (points or 0) >= s[1] then
      local label = _G["FACTION_STANDING_LABEL" .. s[2]]
      return type(label) == "string" and label or nil
    end
  end
  return nil
end

-- What the quest asks of me before I can take it, in the order a player checks it:
-- { { text = (the words, such as Level 14), met = true / false / nil (the game does not say) }, ... }
function QuestBook:Needs(id)
  local e = self:Get(id)
  local out = {}
  if not e then return out end
  local function add(text, met) if text and text ~= "" then out[#out + 1] = { text = text, met = met } end end
  local level = type(UnitLevel) == "function" and UnitLevel("player") or nil
  if type(level) ~= "number" or level <= 0 then level = nil end
  if e.m then
    if level and level < e.m then add(string.format(L["Level %d (you are %d)"], e.m, level), false)
    else add(string.format(L["Level %d"], e.m), level and true or nil) end
  end
  if e.s then
    local side = QuestBook.MySide()
    local met = nil
    if side then met = side == e.s end
    add(QuestBook.SideName(e.s), met)
  end
  add(QuestBook.ClassText(e), QuestBook.ClassFits(e))
  add(QuestBook.RaceText(e), QuestBook.RaceFits(e))
  if type(e.sk) == "table" and type(e.sk[1]) == "number" then
    local name = QuestBook.SkillName(e.sk[1]) or L["A profession"]
    local have = QuestBook.MySkill(e.sk[1])
    local met = nil
    if have then met = have >= (e.sk[2] or 1) end
    add(string.format(L["%s, skill %d"], name, e.sk[2] or 1), met)
  end
  if type(e.rr) == "table" and type(e.rr[1]) == "string" then
    local name, data = QuestBook.FactionName(e.rr[1], e.rr[3])
    local standing = QuestBook.StandingName(e.rr[2])
    local met = nil
    if type(data) == "table" and type(data.currentStanding) == "number" and not HSQ.Util.IsSecret(data.currentStanding) then met = data.currentStanding >= (e.rr[2] or 0) end
    add(standing and string.format(L["%s with %s"], standing, name) or string.format(L["%d reputation with %s"], e.rr[2] or 0, name), met)
  end
  if type(e.cost) == "number" and e.cost > 0 then
    local money = type(GetMoney) == "function" and GetMoney() or nil
    local met = nil
    if type(money) == "number" and not HSQ.Util.IsSecret(money) then met = money >= e.cost end
    add(string.format(L["%s to pay"], HSQ.LootBrowser and HSQ.LootBrowser.PriceText(e.cost) or tostring(e.cost)), met)
  end
  local before = self:Before(id)
  if #before > 0 then
    local left, done = self:Left(id)
    local text = HSQ.Util.Plural(#before, L["The quest before it"], L["The %d quests before it"])
    if left > 0 and done > 0 then text = text .. " " .. string.format(L["(%d done)"], done) end
    add(text, left == 0)
  end
  return out
end

-- Who or what starts a quest (a dungeon's own or a chain step): "Gryan Stoutmantle, Westfall",
-- "An item: An Unsent Letter"; and, for an item, who drops it. nil when nobody is known.
function QuestBook.StartText(entry)
  if type(entry) ~= "table" then return nil end
  local who = QuestBook.Person(entry.g, entry.gz)
  if who then return who end
  if entry.si then
    local name = HSQ.Atlas and HSQ.Atlas.NameOf(entry.si)
    return string.format(L["An item: %s"], name or L["Loading..."]), entry.sif
  end
  return nil
end

-- The quest's own words from my quest log, in my language, while I carry it: story, objective.
function QuestBook.LogText(id)
  local logIndex = C_QuestLog and C_QuestLog.GetLogIndexForQuestID
  local read = _G.GetQuestLogQuestText
  if type(id) ~= "number" or type(logIndex) ~= "function" or type(read) ~= "function" then return nil end
  local ok, i = pcall(logIndex, id)
  if not ok or HSQ.Util.IsSecret(i) or type(i) ~= "number" or i <= 0 then return nil end
  local ok2, story, objective = pcall(read, i)
  if not ok2 then return nil end
  local function clean(t) return type(t) == "string" and t ~= "" and not HSQ.Util.IsSecret(t) and t or nil end
  return clean(story), clean(objective)
end

-- What the game lists as the quest's objectives ("Head of VanCleef: 0/1"), in my language:
-- { { text, done = number, total = number, finished = bool }, ... }; empty when it says nothing.
function QuestBook.GameObjectives(id)
  local get = C_QuestLog and C_QuestLog.GetQuestObjectives
  local out = {}
  if type(id) ~= "number" or type(get) ~= "function" then return out end
  local ok, list = pcall(get, id)
  if not ok or type(list) ~= "table" then return out end
  local hidden = HSQ.Util.IsSecret
  for _, o in ipairs(list) do
    if type(o) == "table" and not hidden(o.text) and type(o.text) == "string" and o.text:find("%a") then
      local done, total, finished = o.numFulfilled, o.numRequired, o.finished
      out[#out + 1] = { text = o.text, done = not hidden(done) and tonumber(done) or nil,
        total = not hidden(total) and tonumber(total) or nil, finished = not hidden(finished) and finished == true }
    end
  end
  return out
end

-- The reputation a quest gives: { { name = "Stormwind" (in my language where known), points = 200 }, ... }
function QuestBook.Reputation(entry)
  local out = {}
  if type(entry) ~= "table" or type(entry.rp) ~= "table" then return out end
  for _, r in ipairs(entry.rp) do
    if type(r) == "table" and type(r[1]) == "string" and type(r[2]) == "number" then
      out[#out + 1] = { name = (QuestBook.FactionName(r[1], r[3])), points = r[2] }
    end
  end
  return out
end

-- The spell a quest teaches, by name; nil for none.
function QuestBook.SpellText(entry)
  if type(entry) ~= "table" or type(entry.sp) ~= "table" or type(entry.sp[1]) ~= "number" then return nil end
  local get = C_Spell and C_Spell.GetSpellName
  if type(get) == "function" then
    local ok, name = pcall(get, entry.sp[1])
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  return type(entry.sp[2]) == "string" and entry.sp[2] ~= "" and entry.sp[2] or nil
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
