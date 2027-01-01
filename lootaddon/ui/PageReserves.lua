-- Reserves: who reserved what, boss by boss, and which players still have nothing. The
-- sheet, its whispers and its rules are the engine's (Loot/Reserves.lua, Loot/RaidReserves.lua).
local _, HSQ = ...
local F, K, L, Util, RL = HSQ.LootLook, HSQ.BlackKit, HSQ.L, HSQ.Util, HSQ.RaidLoot
local Win, Atlas, Reserves, Items = HSQ.LootWindow, HSQ.Atlas, HSQ.Reserves, HSQ.Items
local TOP, HIGH = 206, 358
local function me() return HSQ.Members.me end

-- id or name -> the players who reserved it, in the alphabet, each as often as they did.
local function byItem(list)
  local out, known = {}, {}
  for name, l in pairs(list or {}) do
    for _, x in ipairs(l) do
      local key = x.id or Reserves.LabelOf(x)
      if key then
        if not out[key] then out[key] = {}; known[key] = x end
        table.insert(out[key], name)
      end
    end
  end
  for _, l in pairs(out) do table.sort(l) end
  return out, known
end

-- What the button of an item says: label, usable, chosen.
local function state(v, id)
  local n = 0
  for _, x in ipairs(v.my) do if x.id == id then n = n + 1 end end
  if n > 0 and not (v.twice and n < 2 and #v.my < v.per) then return n > 1 and L["Reserved twice"] or L["Reserved"], not v.locked, true end
  return n > 0 and L["Once more"] or L["Reserve"], not v.locked and #v.my < v.per, false
end

local function press(id)
  local v = Reserves:View()
  if not v then return end
  local _, _, on = state(v, id)
  HSQ.RaidLootRaider:Do(Items.Link(id) or "item:" .. id, on)
  Win:Refresh()
end
Win.ReserveState, Win.ReservePress = state, press

Win:Page("reserves", {
  events = { "RESERVES_CHANGED", "RAID_LOOT_CHANGED", "ATLAS_NAMES" },
  build = function(p)
    local b = F.Box(p, 18, TOP, 560, HIGH)
    p.box = b
    p.list = F.Into(F.List(b, 46, function(r)
      r.head = F.Text(r, 14.5, "gold", "LEFT", true); r.head:SetPoint("BOTTOMLEFT", 12, 8)
      r.icon = F.Icon(r, 32); r.icon:SetPoint("LEFT", 11, 0)
      r.name = F.Text(r, 14.5); r.name:SetPoint("TOPLEFT", 54, -6); r.name:SetPoint("RIGHT", -170, 0)
      r.who = F.Text(r, 13, "dim"); r.who:SetPoint("BOTTOMLEFT", 54, 6); r.who:SetPoint("RIGHT", -170, 0)
      r.num = F.Text(r, 18, "light", "RIGHT", true); r.num:SetPoint("RIGHT", -128, 0)
      r.go = F.Pill(r, L["Reserve"], function() if r.data and r.data.id then press(r.data.id) end end, false, 100); r.go:SetPoint("RIGHT", -11, 0)
      K.Tip(r)
    end, function(r, x)
      r.head:SetShown(x.head ~= nil); r.head:SetText(x.head or "")
      for _, k in ipairs({ "icon", "name", "who", "num", "go" }) do r[k]:SetShown(x.head == nil) end
      if x.head then r:SetMine(false); K.Tip(r); return end
      local d = r.icon:Put(x.item)
      r.name:SetText(F.Hex(F.Shades(d.quality).name, d.name))
      r.who:SetText(x.names and F.Names(x.names, 5) or x.hidden and L["The list is hidden."] or "")
      r.num:SetText(x.names and tostring(#x.names) or "")
      K.Tip(r, x.names and #x.names > 5 and d.name or nil, x.names and #x.names > 5 and table.concat(x.names, ", ") or nil)
      local v = Reserves:View()
      r.go:SetShown(v ~= nil and x.id ~= nil)
      if v and x.id then
        local label, on, chosen = state(v, x.id)
        r.go:SetLabel(label); r.go:SetUsable(on); r.go:SetChosen(chosen); r:SetMine(chosen)
      else r:SetMine(false) end
    end), b)
    p.none = F.Empty(b, 440)
    local q = F.Box(p, 590, TOP, 332, HIGH, L["Players"])
    p.people = q
    q.list = F.Into(F.List(q, 38, function(r)
      r.name = F.Text(r, 14.5); r.name:SetPoint("LEFT", 13, 0); r.name:SetWidth(170)
      r.icons = {}
      for i = 1, 4 do r.icons[i] = F.Icon(r, 26); r.icons[i]:SetPoint("RIGHT", -11 - (i - 1) * 30, 0) end
      r.none = F.Text(r, 13, "bad", "RIGHT"); r.none:SetPoint("RIGHT", -12, 0); r.none:SetText(L["nothing yet"])
      r:SetScript("OnClick", function(self) -- (the loot master takes one off)
        local d, o = self.data, {}
        local s = Reserves:Sheet()
        if not d or not (s and s.live and RL:Active()) then return end
        for i, x in ipairs(d.list) do o[#o + 1] = { value = i, label = string.format(L["Take off: %s"], Reserves.LabelOf(x) or "?") } end
        if #o > 0 then K.OpenMenu(self, o, nil, function(i) table.remove(d.list, i); HSQ:Fire("RESERVES_CHANGED") end) end
      end)
    end, function(r, d)
      r.name:SetText(F.Name(d.name)); r.none:SetShown(#d.list == 0); r:SetMine(d.name == me())
      for i, b2 in ipairs(r.icons) do local x = d.list[i]; b2:SetShown(x ~= nil); if x then b2:Put(x) end end
    end), q, nil, 50)
    q.none = F.Empty(q, 260)
    p.add = F.Pill(q, L["Add by hand"], function() HSQ.RaidLootWindows:ShowAdd() end); p.add:SetPoint("BOTTOMLEFT", 12, 11)
    p.send = F.Pill(q, L["Tell the raid how"], function() Reserves:SendOpen() end); p.send:SetPoint("BOTTOMRIGHT", -12, 11)
    K.Tip(p.send, L["Tell the raid how"], L["Tells the raid how to reserve: whisper !sr and the item."])
    p.close = F.Pill(p, L["Close reserves"], function()
      local s = Reserves:Sheet()
      if s and s.locked then Reserves:Reopen() else Reserves:CloseLive() end
      Win:Refresh()
    end, true)
    p.remind = F.Pill(p, L["Remind"], function() Reserves:Remind() end)
    K.Tip(p.remind, L["Remind"], L["Whispers everyone who has no reserve yet."])
    p.hard = F.Pill(p, L["Hard reserves"], function() HSQ.RaidLootHard:Show() end)
    p.start = F.Pill(p, L["Practice: a boss dies"], function() RL:PracticeBoss(); Win:Open("tonight") end, true)
  end,
  refresh = function(p)
    local v, s = Reserves:View(), Reserves:Sheet()
    local own = s ~= nil and s.live and RL:Active() and true or false
    local inst = Win:Raid()
    local list = v and (own and s.list or v.list) or {}
    local seen = own or v and v.show
    if v and not seen then list = { [me()] = v.my } end
    local names, known = byItem(list)
    local function count(b)
      local n = 0
      for _, id in ipairs(b.items or {}) do for _ in ipairs(names[id] or {}) do n = n + 1 end end
      return n
    end
    -- the boss looked at: the one clicked, else the one with the most reserves
    if p.place ~= (inst and inst.name) then p.place, p.boss = inst and inst.name, nil end
    if p.opts and p.opts.boss then p.boss = p.opts.boss end
    p.opts = nil
    local bosses = Win:Bosses(inst, "", count)
    if not p.boss then
      local most = -1
      for _, b in ipairs(bosses) do if b.n > most then most, p.boss = b.n, b.name end end
    end
    local label, total = p.boss or "", 0
    for _, b in ipairs(bosses) do b.state = b.name == p.boss and "now" or "next"; if b.state == "now" then label, total = b.label, b.n end end
    Win:Scene(Win:Painting(inst), bosses, function(b) p.boss = b.name; p.list.offset = 0; Win:Refresh() end, true)

    local rows, rest = {}, {}
    for _, x in ipairs(p.boss and inst and Atlas:Items(inst.name, p.boss, { quiet = true }) or {}) do
      if names[x.id] then rows[#rows + 1] = { id = x.id, item = { id = x.id }, names = names[x.id] } else rest[#rest + 1] = { id = x.id, item = { id = x.id }, hidden = not seen and v ~= nil } end
    end
    table.sort(rows, function(a, b) if #a.names ~= #b.names then return #a.names > #b.names end return a.id < b.id end)
    local n = #rows
    -- what belongs to no boss of this raid (typed by name, or from another place)
    local all, other = {}, {}
    for _, b in ipairs(inst and inst.bosses or {}) do for _, id in ipairs(b.items or {}) do all[id] = true end end
    for key, l in pairs(names) do if not all[key] then other[#other + 1] = { id = type(key) == "number" and key or nil, item = known[key], names = l, key = tostring(key) } end end
    table.sort(other, function(a, b) if #a.names ~= #b.names then return #a.names > #b.names end return a.key < b.key end)
    -- (nothing of this raid at all, as in a practice raid: what there is comes first)
    local first = total == 0 and #other > 0
    for _ = first and 1 or 2, 1 do rows[#rows + 1] = { head = L["Reserved from elsewhere"] }; for _, x in ipairs(other) do rows[#rows + 1] = x end end
    if #rest > 0 and (n > 0 or v) then rows[#rows + 1] = { head = seen and L["Not reserved by anybody"] or L["You have not reserved"] } end
    for _, x in ipairs(rest) do rows[#rows + 1] = x end
    if #other > 0 and not first then
      rows[#rows + 1] = { head = L["Reserved from elsewhere"] }
      for _, x in ipairs(other) do rows[#rows + 1] = x end
    end
    p.box:SetHead(label, v and seen and total > 0 and Util.Plural(total, L["1 reserve"], L["%d reserves"]) or "")
    p.list:SetData(rows)
    p.none:SetShown(#rows == 0); p.none:SetText(L["Nothing is known to drop here yet. An item can still be reserved with !sr and its name."])

    local players, have = {}, 0
    if own then players, have = Reserves:Rows()
    elseif v and v.show then
      for name, l in pairs(v.list or {}) do if #l > 0 then players[#players + 1] = { name = name, list = l }; have = have + 1 end end
      table.sort(players, function(a, b) return a.name < b.name end)
    elseif v then players = { { name = me(), list = v.my } } end
    p.people:SetHead(L["Players"], own and string.format(L["%d of %d are in"], have, #players) or "")
    p.people.list:SetData(players)
    p.people.none:SetShown(#players == 0)
    p.people.none:SetText(v and "" or L["No soft reserves are running. The loot master starts them with the loot set-up."])
    local locked = v and v.locked or false
    p.add:SetShown(own); p.send:SetShown(own and not locked)
    p.add:SetLabel(L["Add by hand"]); p.send:SetLabel(L["Tell the raid how"])
    if own and not locked then F.Fit({ p.add, p.send }, p.add:GetWidth() + p.send:GetWidth() + 8, 308) end
    p.close:SetShown(own); p.close:SetLabel(locked and L["Open again"] or L["Close reserves"]); p.close:SetGold(not locked and not (RL.run and RL.run.practice))
    local without = own and #Reserves:Without() or 0
    p.remind:SetShown(own and not locked and without > 0); p.remind:SetLabel(Util.Plural(without, L["Remind 1 player"], L["Remind %d players"]))
    p.hard:SetShown(own)
    p.start:SetShown(own and RL.run.practice ~= nil and #RL:Drops() == 0)
    local late = own and locked and Reserves:LateLeft()
    local sub = not v and L["No soft reserves are running."] or (inst and Atlas:DisplayName(inst) .. ", " or "") .. string.format(L["%d each"], v.per) .. ", "
      .. (late and string.format(L["last call: %d seconds"], math.ceil(late)) or locked and L["closed"] or L["by whisper with !sr"])
    Win:Head(L["Reserves"], sub, { p.close, p.remind, p.start, p.hard })
    p.late = late ~= nil and late ~= false
  end,
  tick = function(p) if p.late then p:Refresh() end end,
})
