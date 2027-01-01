-- A practice raid: the loot master tries every window alone, with made-up
-- raiders who reserve and roll. Nothing is said to anybody, nothing is recorded,
-- and nothing of the real raid is touched.
local _, HSQ = ...
local RaidLoot, L, Items = HSQ.RaidLoot, HSQ.L, HSQ.Items

local RAIDERS = {
  { "Example Mage", "MAGE", "Fire" }, { "Example Warrior", "WARRIOR", "Arms" }, { "Example Priest", "PRIEST", "Holy" },
  { "Example Rogue", "ROGUE", "Combat" }, { "Example Druid", "DRUID" }, { "Example Hunter", "HUNTER", "Marksmanship" },
  { "Example Paladin", "PALADIN" }, { "Example Warlock", "WARLOCK" }, { "Example Shaman", "SHAMAN" },
  { "Guildie A", "WARRIOR" }, { "Guildie B", "PRIEST" }, { "Guildie C", "MAGE" },
}
-- For the loot council: what they answer, what they won and how often they raid.
local ANSWERS = { { "bis", L["Last piece I need"] }, { "major" }, { "major", L["For the tank set"] }, { "minor" }, { "os" }, { "minor" } }
local STANDING = { { 1, 96 }, { 3, 100 }, { 0, 88 }, { 2, 74 }, { 0, 91 }, { 1, 60 } }
local COUNCIL = { "Example Paladin", "Guildie A", "Guildie B", "Guildie C" }
-- items every client knows: a ring, a sword, a cloak, a helmet
RaidLoot.PRACTICE_ITEMS = { 17063, 17075, 17102, 16866 }

local function link(id)
  local got = Items.Link(id)
  return type(got) == "string" and got or string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[Item %d]|h|r", id, id)
end

-- setup: as chosen in the set-up window (guild systems are played as rolls).
function RaidLoot:StartPractice(setup)
  local me = HSQ.Members.me
  local p = { players = { me }, classes = {}, specs = {}, guildies = { [me] = true }, standing = {} }
  for _, r in ipairs(RAIDERS) do
    p.players[#p.players + 1] = r[1]
    p.classes[r[1]], p.specs[r[1]] = r[2], r[3]
    p.standing[r[1]] = STANDING[(#p.players - 2) % #STANDING + 1]
    if #p.players % 2 == 0 or r[1]:find("^Guildie") then p.guildies[r[1]] = true end
  end
  local d = self:Clean(setup)
  if self.BY_KEY[d.sys].guild then d.sys = "msos" end
  d.de, d.bank, d.team = "Guildie A", "Guildie B", nil
  d.council = { [me] = true }
  for _, n in ipairs(COUNCIL) do d.council[n] = true end
  local run, err = self:StartRun(d, p)
  if not run then return nil, err end
  if self:UsesReserves(run) then
    local R, ids = HSQ.Reserves, self.PRACTICE_ITEMS
    for i, r in ipairs(RAIDERS) do
      if i % 5 ~= 3 then
        R:Add(r[1], link(ids[(i % 4) + 1]))
        if run.per > 1 then R:Add(r[1], link(ids[((i + 1 + i % 2) % 4) + 1])) end
      end
    end
  end
  return run
end

-- A made-up boss: four items lie on it.
function RaidLoot:PracticeBoss()
  local run = self.run
  if not (run and run.practice) then return end
  for _, id in ipairs(self.PRACTICE_ITEMS) do self:AddDrop(link(id), { where = "boss", boss = L["Practice boss"] }) end
  self.corpse = { name = L["Practice boss"], others = 0 }
  self:Changed()
end

-- My own answer in a practice raid: a made-up roll in place of a real one.
function RaidLoot:PracticeRoll(item, top)
  local roll = math.random(1, top)
  item.myRoll, item.myTop = roll, top
  self:TakeRoll(HSQ.Members.me, roll, 1, top)
end

-- The made-up raiders roll a moment after an item goes up, each once, and one of
-- them tries twice.
local seen
HSQ:On("RAID_LOOT_CHANGED", function()
  local run = RaidLoot.run
  if not (run and run.practice) then return end
  local d = RaidLoot:Rolling()
  if not d or d.state ~= "roll" then return end
  local item = RaidLoot:Item(d)
  local mark = item and (tostring(d.i) .. (item.tiebreak and "t" or ""))
  if not mark or seen == mark then return end
  seen = mark
  local wait = 0.8
  for i, r in ipairs(RAIDERS) do
    local name = r[1]
    local wants
    if item.tiebreak then wants = item.tiebreak[name]
    elseif item.style == "sr" then wants = HSQ.Reserves:Times(d.id)[name] or i == 3
    else wants = (i * 7 + d.k * 3) % 5 < 3 end
    if wants then
      local top = (not item.tiebreak and item.style ~= "sr" and not item.opts.open and (item.style == "council" and i % 6 == 5 or item.style ~= "council" and i % 4 == 0)) and 99 or 100
      wait = wait + 0.5 + math.random() * 0.7
      C_Timer.After(wait, function()
        if RaidLoot.run ~= run or RaidLoot:Rolling() ~= d then return end
        if item.style == "council" and not item.tiebreak then
          local a = ANSWERS[(i - 1) % #ANSWERS + 1]
          HSQ.Session:SetResponse(d.i, name, { tier = a[1] == "os" and "os" or "ms", resp = a[1], note = a[2], eq = 60 + i, worn = { RaidLoot.PRACTICE_ITEMS[1] } })
        end
        RaidLoot:TakeRoll(name, math.random(1, top), 1, top)
      end)
      if i == 4 and item.style ~= "council" then
        C_Timer.After(wait + 1.2, function()
          if RaidLoot.run == run and RaidLoot:Rolling() == d then RaidLoot:TakeRoll(name, math.random(1, 100), 1, 100) end
        end)
      end
    end
  end
  if item.style ~= "council" or item.tiebreak then return end
  -- the made-up council votes, one after the other
  for i, name in ipairs(COUNCIL) do
    C_Timer.After(wait + i * 1.3, function()
      if RaidLoot.run ~= run or RaidLoot:Item(d) ~= item or item.awarded then return end
      local rows = {}
      for _, x in ipairs(RaidLoot:CouncilRows(item)) do if x.name ~= name then rows[#rows + 1] = x end end
      table.sort(rows, function(a, b) if a.won ~= b.won then return a.won < b.won end return a.name < b.name end)
      local x = rows[i == 3 and 2 or 1] or rows[1]
      if x then RaidLoot:TakeVote(item, name, x.name) end
    end)
  end
end)
