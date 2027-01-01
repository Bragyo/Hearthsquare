-- Raid loot, the hard reserves (Loot/HardReserves.lua): the list, the item to
-- add, and who may roll for it. The pages work on the set-up that is being made
-- or on the night that runs.
local _, HSQ = ...
local Hard = HSQ:NewModule("RaidLootHard")
local K, L, Util, RL = HSQ.BlackKit, HSQ.L, HSQ.Util, HSQ.RaidLoot
local Reserves, Items = HSQ.Reserves, HSQ.Items

local function page(f) return HSQ.RaidLootWindows.Page(f, "hard") end
local function tabOf() return Hard.done and "rules" or "hard" end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
local function buildList()
  local f = K.Window("Hard", K.PAGE_W, 300, L["Hard reserves"], nil, true)
  f.text = K.Text(f, 13, "dim"); f.text:SetPoint("TOPLEFT", 14, -40); f.text:SetPoint("RIGHT", -14, 0); f.text:SetWordWrap(true)
  f.text:SetText(L["These items are not for everybody: only the guild, your raid team or the players you pick can roll. It works beside every loot system."])
  f.list = K.List(f, 44, function(r)
    r.item = K.Item(r, 30, 14); r.item:SetPoint("LEFT", 6, 0); r.item.name:SetWidth(190)
    r.who = K.Text(r, 13, "text"); r.who:SetPoint("TOPLEFT", 246, -6)
    r.sub = K.Text(r, 12, "dim"); r.sub:SetPoint("TOPLEFT", 246, -24)
    r.off = K.Button(r, L["Remove"], function() if r.data then RL:SetHard(Hard.holder, r.data.id, nil); f:Refresh() end end); r.off:SetHeight(24); r.off:SetPoint("RIGHT", -4, 0)
    r.edit = K.Button(r, L["Change"], function() if r.data then Hard:ShowWho(r.data.id) end end); r.edit:SetHeight(24); r.edit:SetPoint("RIGHT", r.off, "LEFT", -6, 0)
    r.who:SetPoint("RIGHT", r.edit, "LEFT", -8, 0); r.sub:SetPoint("RIGHT", r.edit, "LEFT", -8, 0)
  end, function(r, x)
    r.item:SetItem({ id = x.id, name = x.name ~= "" and x.name or nil }); r.who:SetText(RL.HardText(x.h, K.Name, 3)); K.Tone(r.who, x.h.who == "names" and "text" or "gold")
    r.sub:SetText(Hard.Sub(x.h))
  end)
  f.list:SetPoint("TOPLEFT", 10, -78); f.list:SetPoint("BOTTOMRIGHT", -10, 52)
  f.none = K.Text(f, 13, "dim", "CENTER"); f.none:SetPoint("TOPLEFT", 40, -110); f.none:SetPoint("RIGHT", -40, 0); f.none:SetText(L["Nothing is hard reserved."])
  f.add = K.Button(f, "+  " .. L["Add an item"], function() Hard:ShowItems() end)
  f.tell = K.Button(f, L["Tell the raid"], function() RL:SayHard() end)
  f.ok = K.Button(f, L["Done"], function() local done = Hard.done; f:Hide(); if done then done() end end, "gold")
  function f:Refresh()
    if not Hard.holder then self:Hide(); return end
    local rows = {}
    for id, h in pairs(Hard.holder.hard or {}) do rows[#rows + 1] = { id = id, h = h, name = Reserves.NameOf(id) or "" } end
    table.sort(rows, function(a, b) if a.name ~= b.name then return a.name < b.name end return a.id < b.id end)
    self.none:SetShown(#rows == 0)
    self:SetHeight(136 + math.max(2, math.min(#rows, 7)) * 44)
    self.list:SetData(rows)
    K.Show(self.add, true); K.Show(self.tell, Hard.done == nil and #rows > 0); K.Show(self.ok, Hard.done ~= nil)
    K.Flow(self, { self.add, self.tell, self.ok }, 14, 12, 590)
  end
  K.Live(f, { "RAID_LOOT_CHANGED", "ATLAS_NAMES" })
  return f
end

-- "23 of 40 in the raid", "Goes straight to them", "Only these 3 can roll".
function Hard.Sub(h)
  local one = RL.HardOne(h)
  if one then return L["Goes straight to them, without a roll"] end
  local how = h.open and L["one open roll"] or L["by the raid's rules"]
  if h.who == "names" then return string.format(L["Only these %d can roll"], Util.Count(h.names)) .. ", " .. how end
  local run = RL.run
  if run == nil and (h.who == "team" or not (IsInGroup and IsInGroup())) then return how end
  local names = RL:HardNames(h)
  return string.format(L["%d of %d in the raid"], #names, #(RL:Players())) .. ", " .. how
end

-- setup, done: the set-up that is being made and where to go after it; without
-- them the night that runs.
function Hard:Show(setup, done)
  self.holder, self.done = setup or RL.run, done
  if not self.holder then return end
  self.holder.hard = self.holder.hard or {}
  self:ShowList()
end
function Hard:ShowList()
  self.list = self.list or page(buildList())
  self.list.tab = tabOf()
  self.list:Show(); self.list:Refresh()
end

---------------------------------------------------------------------------
-- Which item: by raid and boss, by name, or a link
---------------------------------------------------------------------------
function Hard:ShowItems()
  if not self.items then
    local f = HSQ.RaidLootRaider.ItemWindow("HardItem", L["Hard reserve an item"], 440, true)
    f.place:SetPoint("TOPLEFT", 14, -40)
    f.search:SetPoint("TOPLEFT", 14, -70); f.search:SetPoint("RIGHT", -14, 0)
    f.list:SetPoint("TOPLEFT", 12, -102); f.list:SetPoint("BOTTOMRIGHT", -12, 50)
    HSQ.Widgets.TakeLinks(f.search.edit)
    f.search.edit:HookScript("OnTextChanged", function(self)
      local link = Items.LinksIn(self:GetText() or "")[1]
      local id = link and Items.IdFromLink(link)
      if id then self:SetText(""); Hard:ShowWho(id) end
    end)
    function f:State(id) local on = RL:HardFor(id, Hard.holder.hard) ~= nil; return on and L["Change"] or L["Hard reserve"], true, on end
    function f:Act(id) Hard:ShowWho(id) end
    f.back = K.Button(f, L["Back"], function() Hard:ShowList() end)
    K.Flow(f, { f.back }, 14, 12, 590)
    function f:Refresh() self:Fill() end
    K.Live(f, { "ATLAS_NAMES" })
    self.items = page(f)
  end
  self.items.tab = tabOf()
  self.items:Show(); self.items:Refresh()
end

---------------------------------------------------------------------------
-- Who may roll for it
---------------------------------------------------------------------------
local function buildWho()
  local f = K.Window("HardWho", K.PAGE_W, 460, L["Who may roll?"], nil, true)
  f.item = K.Item(f, 36, 16); f.item:SetPoint("TOPLEFT", 14, -42); f.item.name:SetWidth(520)
  f.kinds = {}
  local x = 14
  for _, k in ipairs({ { "guild", L["Guild only"] }, { "names", L["Players I pick"] }, { "team", L["Raid team only"] } }) do
    local b = K.Button(f, k[2], function() f.pick.who = k[1]; f:Refresh() end)
    b:SetPoint("TOPLEFT", x, -90); x = x + b:GetWidth() + 8
    b.who = k[1]; f.kinds[#f.kinds + 1] = b
  end
  f.how = K.Text(f, 13, "dim"); f.how:SetPoint("TOPLEFT", 14, -132); f.how:SetText(L["They roll"])
  f.rules = K.Button(f, L["By the raid's rules"], function() f.pick.open = nil; f:Refresh() end); f.rules:SetPoint("TOPLEFT", 120, -126)
  f.open = K.Button(f, L["One open roll"], function() f.pick.open = true; f:Refresh() end); f.open:SetPoint("LEFT", f.rules, "RIGHT", 8, 0)
  f.text = K.Text(f, 13, "text"); f.text:SetPoint("TOPLEFT", 14, -164); f.text:SetPoint("RIGHT", -14, 0); f.text:SetWordWrap(true)
  f.people = K.People(f, function(n) return f.pick.names[n] == true end, function(n)
    if not f.pick.names[n] and Util.Count(f.pick.names) >= RL.MAX_PICKED then return end
    f.pick.names[n] = not f.pick.names[n] or nil
    f:Refresh()
  end)
  f.people.picked = function() return f.pick.names end
  f.people:SetPoint("TOPLEFT", 14, -188); f.people:SetPoint("BOTTOMRIGHT", -14, 52)
  f.back = K.Button(f, L["Back"], function() Hard:ShowList() end)
  f.save = K.Button(f, L["Save"], function()
    RL:SetHard(Hard.holder, f.id, f.pick)
    Hard:ShowList()
  end, "gold")
  function f:Refresh()
    local h = self.pick
    if not h then return end
    self.item:SetItem({ id = self.id, name = Reserves.NameOf(self.id) })
    local inGuild, practice = HSQ.DB:GuildKey() ~= nil, Hard.holder.practice
    for _, b in ipairs(self.kinds) do
      b:SetChosen(b.who == h.who)
      if b.who == "guild" then b:SetUsable(inGuild or practice, L["You are not in a guild."])
      elseif b.who == "team" then K.Show(b, Hard.holder.team ~= nil) end
    end
    self.rules:SetChosen(not h.open); self.open:SetChosen(h.open == true)
    local names = h.who == "names"
    self.people:SetShown(names)
    local n = Util.Count(h.names)
    local text
    if names then text = n == 0 and L["Tick everyone who may roll for it."] or n == 1 and L["One player: the item goes straight to them, without a roll."]
      or string.format(L["Only these %d can roll"], n) .. "."
    else
      local all = h.who == "team" and not RL.run and 0 or #(RL:Players())
      local may = #(RL:HardNames(h))
      text = all > 1 and string.format(L["Hearthsquare looks through the raid by itself: %d can roll, %d cannot. Whoever joins later counts as well."], may, all - may)
        or L["Hearthsquare looks through the raid by itself when the item drops."]
    end
    self.text:SetText(text)
    self.save:SetUsable(not names or n > 0, L["Tick everyone who may roll for it."])
    self:SetHeight(names and 460 or 250)
    K.Flow(self, { self.back, self.save }, 14, 12, 590)
    if names then self.people:Fill() end
  end
  K.Live(f, { "RAID_LOOT_CHANGED", "ATLAS_NAMES" })
  return f
end

function Hard:ShowWho(id)
  self.who = self.who or page(buildWho())
  local f = self.who
  local h = RL:HardFor(id, self.holder.hard)
  f.id, f.pick = id, h and Util.DeepCopy(h) or { who = (HSQ.DB:GuildKey() or self.holder.practice) and "guild" or "names" }
  f.pick.names = f.pick.names or {}
  f.people.search.edit:SetText(""); f.people.query = ""
  f.tab = tabOf()
  f:Show(); f:Refresh()
end
