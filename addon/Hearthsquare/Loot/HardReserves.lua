-- Hard reserves for raid loot: an item that is not open to everybody (the user,
-- 2026-12-31; docs/LOOT-COUNCIL-PLAN.md). It is for the guild, for the raid
-- team, or for players picked by name, beside every loot system: those players
-- roll by the raid's own rules, and every other roll is shown in gray. One
-- picked player gets it without a roll.
--
-- run.hard = { [item id] = { who = "guild" | "team" | "names", names = { [name] = true }, open = true } }
local _, HSQ = ...
local RaidLoot, Reserves, L, Util, Items = HSQ.RaidLoot, HSQ.Reserves, HSQ.L, HSQ.Util, HSQ.Items

RaidLoot.MAX_HARD, RaidLoot.MAX_PICKED = 60, 40
local WHO = { guild = true, team = true, names = true }

-- A set of names from saved data or a message (a set or a list), sane and not too long.
function RaidLoot.NameSet(t, most)
  local out, n = {}, 0
  for k, v in pairs(type(t) == "table" and t or {}) do
    local name = type(k) == "string" and v and k or type(k) == "number" and v or nil
    if type(name) == "string" and name ~= "" and #name <= Util.NAME_MAX and not out[name] and n < (most or RaidLoot.MAX_PICKED) then out[name], n = true, n + 1 end
  end
  return out, n
end

-- list = true: as it is sent, { { i = item, who, names = { list }, open } }.
function RaidLoot.CleanHard(t)
  local out, n = {}, 0
  for k, h in pairs(type(t) == "table" and t or {}) do
    local id = type(h) == "table" and (h.i or k)
    if type(id) == "number" and id > 0 and id == math.floor(id) and WHO[h.who] and n < RaidLoot.MAX_HARD then
      local names, many = RaidLoot.NameSet(h.names)
      if h.who ~= "names" or many > 0 then
        out[id], n = { who = h.who, names = h.who == "names" and names or nil, open = h.open == true or nil }, n + 1
      end
    end
  end
  return out
end
function RaidLoot.PackHard(t)
  local out = {}
  for id, h in pairs(t or {}) do
    local names = {}
    for n in pairs(h.names or {}) do names[#names + 1] = n end
    out[#out + 1] = { i = id, who = h.who, names = names, open = h.open }
  end
  return out
end

-- The hard reserve on an item, or nil. The same item can have two numbers (the
-- dragon heads: one for each faction), so its name counts as well.
function RaidLoot:HardFor(id, hard)
  local run = self.run
  hard = hard or run and run.hard
  if type(hard) ~= "table" or id == nil then return nil end
  if hard[id] then return hard[id], id end
  for other, h in pairs(hard) do if Reserves.Same(other, id) then return h, other end end
end

-- h = nil takes it off. holder: the set-up that is being made, or the night itself.
function RaidLoot:SetHard(holder, id, h)
  holder.hard = holder.hard or {}
  local _, was = self:HardFor(id, holder.hard)
  if was then holder.hard[was] = nil end
  if h then
    local clean = RaidLoot.CleanHard({ [id] = h })
    if not clean[id] then return false end
    if Util.Count(holder.hard) >= RaidLoot.MAX_HARD then return false end
    holder.hard[id] = clean[id]
  end
  self:HolderChanged(holder)
  return true
end

-- A change to the night that runs is kept for the next one as well.
function RaidLoot:HolderChanged(holder)
  if holder ~= self.run then return end
  if not self.run.practice then self:Keep(self.run) end
  self:Changed()
end

---------------------------------------------------------------------------
-- Who may roll
---------------------------------------------------------------------------
-- The guild's list is read each time, so somebody who joins the raid late
-- counts; for a guildmate it does not name yet, the game itself is asked.
function RaidLoot:InGuild(name)
  local run = self.run
  if run and run.practice then return run.guildies ~= nil and run.guildies[name] == true end
  if HSQ.Members:Has(name) then return true end
  local unit = _G.UnitIsInMyGuild and self:UnitOf(name)
  if not unit then return false end
  local ok, yes = pcall(_G.UnitIsInMyGuild, unit)
  return ok and not Util.IsSecret(yes) and yes == true
end

local WHY_NOT = { guild = "guest", team = "noteam", names = "named" }
-- true, or false and the key of the reason (RaidLoot.WHY).
function RaidLoot:MayRoll(h, name)
  if type(h) ~= "table" then return true end
  local yes
  if h.who == "names" then yes = h.names ~= nil and h.names[name] == true
  elseif h.who == "team" and not (self.run and self.run.practice) then
    local t = self.run and self.run.team and HSQ.Teams:Get(self.run.team)
    if t and type(t.members) == "table" then yes = t.members[name] ~= nil or (HSQ.Alts ~= nil and t.members[HSQ.Alts:MainOf(name) or ""] ~= nil)
    else yes = self:InGuild(name) end -- (a team without a list is everybody in the guild)
  else yes = self:InGuild(name) end
  if yes then return true end
  return false, WHY_NOT[h.who]
end
RaidLoot.WHY.guest, RaidLoot.WHY.noteam, RaidLoot.WHY.named =
  L["Not in the guild, not counted"], L["Not in the raid team, not counted"], L["Hard reserved for others, not counted"]

-- Who in the raid may roll, in order; false when the game hides some names.
function RaidLoot:HardNames(h)
  local out = {}
  local here, sure = self:Players()
  for _, n in ipairs(here) do if self:MayRoll(h, n) then out[#out + 1] = n end end
  table.sort(out)
  return out, sure ~= false
end

-- The one player it is for, or nil.
function RaidLoot.HardOne(h)
  if type(h) ~= "table" or h.who ~= "names" then return nil end
  local one = next(h.names)
  return one and next(h.names, one) == nil and one or nil
end

-- "Guild only", "Raid team only" or the names. name = how a name is written.
function RaidLoot.HardText(h, name, most)
  if h.who == "guild" then return L["Guild only"] elseif h.who == "team" then return L["Raid team only"] end
  local list = {}
  for n in pairs(h.names or {}) do list[#list + 1] = n end
  table.sort(list)
  local out = {}
  for i, n in ipairs(list) do
    if most and i > most then out[#out + 1] = string.format(L["%d more"], #list - most); break end
    out[#out + 1] = name and name(n) or n
  end
  return table.concat(out, ", ")
end

-- Can it go up as it is? nil, or the reason why not.
function RaidLoot:HardStop(h)
  if h.who ~= "names" and not (self.run and self.run.practice) and next(HSQ.Members.byName or {}) == nil then
    return L["The guild's list is not here yet. Try again in a moment."]
  end
  local names, sure = self:HardNames(h)
  if sure and #names == 0 then return L["Nobody it is hard reserved for is in the raid. Open it to all, or give it to a player."] end
end

---------------------------------------------------------------------------
-- What the raid hears
---------------------------------------------------------------------------
-- The whole list, at the start of the night or with a button.
function RaidLoot:HardLines()
  local pieces = {}
  for id, h in pairs(self.run and self.run.hard or {}) do
    local x = Items.Describe(id)
    pieces[#pieces + 1] = { sort = x.name or "", text = string.format("%s (%s)", RaidLoot.ChatItem({ link = x.link or Items.Link(id), name = x.name or Reserves.NameOf(id) }), RaidLoot.HardText(h, nil, 4)) }
  end
  if #pieces == 0 then return {} end
  table.sort(pieces, function(a, b) return a.sort < b.sort end)
  local list = {}
  for i, p in ipairs(pieces) do list[i] = p.text end
  return RaidLoot.NameLines(L["Hard reserved tonight: "], list)
end
function RaidLoot:SayHard()
  local lines = self:HardLines()
  for _, line in ipairs(lines) do self:Say(line) end
  return #lines
end

-- Before "Roll now": who may.
function RaidLoot:HardPrefix(d, h)
  local it, names, sure = RaidLoot.ChatItem(d), self:HardNames(h)
  if h.who == "names" then return RaidLoot.NameLines(string.format(L["%s is hard reserved. Only these players may roll: "], it), names) end
  if not sure then
    return { string.format(h.who == "team" and L["%s is hard reserved for our raid team. Other rolls do not count."] or L["%s is hard reserved for our guild. Other rolls do not count."], it) }
  end
  return { string.format(h.who == "team" and L["%s is hard reserved for our raid team (%d here). Other rolls do not count."]
    or L["%s is hard reserved for our guild (%d here). Other rolls do not count."], it, #names) }
end

-- "Open to all": nobody it was reserved for wants it (hard or soft reserved),
-- so this one drop becomes a roll like any other.
function RaidLoot:OpenToAll(k)
  local d = self:Get(k)
  if not d or not self:CanOpen(d) then return false end
  d.freed = true
  local ok, why = self:Roll(k)
  if not ok then d.freed = nil end
  return ok, why
end
function RaidLoot:CanOpen(d)
  if d.freed or not self:Active() then return false end
  if d.state == "wait" then return self:HardFor(d.id) ~= nil end
  local item = d.state == "check" and self:Item(d)
  if not item or not (item.hard or item.style == "sr") then return false end
  if item.style == "council" then return #self:CouncilRows(item) == 0 end -- (no vote yet is not nobody)
  local win, _, tie = self:Proposed(d)
  return not win and not tie or item.style == "hard" and not d.pick
end
