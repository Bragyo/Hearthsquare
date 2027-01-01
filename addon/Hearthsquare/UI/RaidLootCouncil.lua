-- Raid loot, the loot council (Loot/LootCouncil.lua): the page where the loot
-- master picks who votes, the table with everyone who wants the item, the
-- council's own window with it, and the council's talk.
local _, HSQ = ...
local Council = HSQ:NewModule("RaidLootCouncil")
local K, L, Util, RL = HSQ.BlackKit, HSQ.L, HSQ.Util, HSQ.RaidLoot
local Session, Items = HSQ.Session, HSQ.Items

Council.SHOWN = 8   -- seconds the result stays
local ROW = 40
K.SIGNS.Council = "scales"

local function fight() return _G.InCombatLockdown ~= nil and _G.InCombatLockdown() and true or false end
local function me() return HSQ.Members.me end

---------------------------------------------------------------------------
-- A list of players to tick: the raid, who is ticked already, and with a
-- search the whole guild. Enter takes a typed name as it is.
---------------------------------------------------------------------------
function K.People(parent, has, toggle)
  local f = CreateFrame("Frame", nil, parent)
  f.query = ""
  f.search = K.Input(f, L["Search a player, or type a name and press Enter"], function(t) f.query = Util.Trim(t); f.list.offset = 0; f:Fill() end, function(t)
    t = Util.Trim(t)
    if t == "" then return end
    local rows = f:Rows()
    local name = #rows == 1 and rows[1].name or #rows == 0 and Util.FullName(t)
    if name then toggle(name); f.search.edit:SetText("") end
  end)
  f.search:SetPoint("TOPLEFT"); f.search:SetPoint("RIGHT")
  f.list = K.List(f, 26, function(r)
    r.mark = K.Symbol(r, "check", 14, "gold"); r.mark:SetPoint("LEFT", 8, 0)
    r.class = r:CreateTexture(nil, "ARTWORK"); r.class:SetSize(16, 16); r.class:SetPoint("LEFT", 32, 0)
    r.name = K.Text(r, 13, "text"); r.name:SetPoint("LEFT", 56, 0); r.name:SetPoint("RIGHT", -170, 0)
    r.sub = K.Text(r, 12, "off", "RIGHT"); r.sub:SetPoint("RIGHT", -10, 0)
    r:SetScript("OnClick", function(self) if self.data then toggle(self.data.name); f:Fill() end end)
  end, function(r, x)
    local on, class = has(x.name), RL:ClassOf(x.name)
    r.mark:SetShown(on); r:SetChosen(on)
    r.class:SetShown(class ~= nil); if class then HSQ.MemberCard.ClassIcon(r.class, class) end
    r.name:SetText(K.Name(x.name)); r.sub:SetText(x.here and "" or L["Not in the raid"])
  end)
  f.list:SetPoint("TOPLEFT", 0, -32); f.list:SetPoint("BOTTOMRIGHT")
  function f:Rows()
    local out, seen, q = {}, {}, self.query:lower()
    local function add(name, here)
      if seen[name] or q ~= "" and not name:lower():find(q, 1, true) then return end
      seen[name] = true
      out[#out + 1] = { name = name, here = here }
    end
    for _, n in ipairs((RL:Players())) do add(n, true) end
    for n in pairs(f.picked and f.picked() or {}) do add(n, false) end
    if q ~= "" then for _, m in ipairs(HSQ.Members:List()) do if #out < 60 then add(m.name, false) end end end
    table.sort(out, function(a, b) if a.here ~= b.here then return a.here end return a.name < b.name end)
    return out
  end
  function f:Fill() self.list:SetData(self:Rows()) end
  return f
end

---------------------------------------------------------------------------
-- Who votes
---------------------------------------------------------------------------
local function buildPick()
  local f = K.Window("CouncilPick", K.PAGE_W, 440, L["Who votes"], nil, true)
  f.text = K.Text(f, 13, "dim"); f.text:SetPoint("TOPLEFT", 14, -40); f.text:SetPoint("RIGHT", -14, 0); f.text:SetWordWrap(true)
  f.people = K.People(f, function(n) return f.holder.council ~= nil and f.holder.council[n] == true end, function(n)
    local ok, why = RL:SetCouncil(f.holder, n, not (f.holder.council and f.holder.council[n]))
    f.note = not ok and why or nil
    f:Refresh()
  end)
  f.people.picked = function() return f.holder.council end
  f.people:SetPoint("TOPLEFT", 14, -76); f.people:SetPoint("BOTTOMRIGHT", -14, 50)
  f.count = K.Text(f, 13, "dim"); f.count:SetPoint("BOTTOMLEFT", 14, 18)
  f.ok = K.Button(f, L["Done"], function() local done = f.done; f:Hide(); if done then done() end end, "gold")
  function f:Refresh()
    if not self.holder then return end
    self.text:SetText(L["Tick the players who vote. They do not need to be officers, and you can change it at any time, also between two items."])
    self.count:SetText(self.note or string.format(L["%d chosen"], Util.Count(self.holder.council or {}))); K.Tone(self.count, self.note and "bad" or "dim")
    K.Show(self.ok, self.done ~= nil)
    K.Flow(self, { self.ok }, 14, 12, 590)
    self.people:Fill()
  end
  K.Live(f, { "RAID_LOOT_CHANGED" })
  return f
end

-- setup: the set-up being made (and what to do after it), or the night that runs.
function Council:ShowPick(setup, done)
  self.pick = self.pick or HSQ.RaidLootWindows.Page(buildPick(), "council")
  local f = self.pick
  f.holder, f.done, f.note = setup or RL.run, done, nil
  f.tab = done and "rules" or "council"
  if not f.holder then return end
  -- (nobody yet: the loot master is on it, and can take themselves off)
  if not f.holder.council or not next(f.holder.council) then f.holder.council = { [me()] = true } end
  f:Show(); f:Refresh()
end

---------------------------------------------------------------------------
-- The table: a line for everyone who wants the item. wide: the council's own
-- window; else it stands in the loot master's window. onPick(name): a click on
-- a line, for the loot master.
---------------------------------------------------------------------------
local function wearText(x)
  local t = {}
  if x.eq then t[#t + 1] = string.format(L["wears %d"], x.eq) end
  t[#t + 1] = string.format(L["won %d"], x.won or 0)
  if x.att then t[#t + 1] = string.format(L["raids %d%%"], x.att) end
  return table.concat(t, ", ")
end

function Council.Table(parent, wide, onPick)
  local f
  f = K.List(parent, ROW, function(r)
    r.class = r:CreateTexture(nil, "ARTWORK"); r.class:SetSize(16, 16); r.class:SetPoint("TOPLEFT", 6, -4)
    r.name = K.Text(r, 13, "text"); r.name:SetPoint("TOPLEFT", 28, -4)
    r.answer = K.Text(r, 13, "text")
    r.note = K.Text(r, 12, "dim")
    r.facts = K.Text(r, 12, "dim")
    r.votes = K.Text(r, 16, "gold", "RIGHT")
    r.vote = K.Button(r, L["Vote"], function()
      local x = r.data
      if not (x and f.item) then return end
      local ok, why = RL:CastVote(f.item.i, x.name)
      if not ok and why then HSQ:Print(why) end
    end, nil, 74)
    r.vote:SetHeight(24); r.vote:SetPoint("RIGHT", -6, 0)
    r.votes:SetPoint("RIGHT", r.vote, "LEFT", -10, 0); r.votes:SetWidth(34)
    if wide then
      r.name:SetWidth(150); r.facts:SetPoint("TOPLEFT", 28, -21); r.facts:SetWidth(170)
      r.answer:SetPoint("TOPLEFT", 200, -4); r.answer:SetWidth(210)
      r.note:SetPoint("TOPLEFT", 200, -21); r.note:SetWidth(240)
      r.worn = {}
      for i = 1, 2 do r.worn[i] = K.Item(r, 26, 12); r.worn[i].name:Hide(); r.worn[i]:SetPoint("LEFT", 450 + (i - 1) * 30, 0) end
    else
      r.name:SetWidth(118); r.answer:SetPoint("TOPLEFT", 150, -4); r.answer:SetPoint("RIGHT", -128, 0)
      r.note:SetPoint("TOPLEFT", 28, -21); r.note:SetPoint("RIGHT", -128, 0)
    end
    r:SetScript("OnClick", function(self) if onPick and self.data then onPick(self.data.name) end end)
    K.Tip(r, nil)
  end, function(r, x)
    local class = RL:ClassOf(x.name)
    r.class:SetShown(class ~= nil); if class then HSQ.MemberCard.ClassIcon(r.class, class) end
    r.name:SetText(K.Name(x.name))
    r.answer:SetText(RL.AnswerText(x)); K.Tone(r.answer, x.tier == "os" and "dim" or "text")
    local note = x.note and x.note ~= "" and "\"" .. x.note .. "\"" or nil
    if wide then
      r.facts:SetText(wearText(x)); r.note:SetText(note or "")
      for i, b in ipairs(r.worn) do local id = x.worn and x.worn[i]; b:SetShown(id ~= nil); if id then b:SetItem({ id = id }) end end
    else r.note:SetText((note and note .. "  " or "") .. wearText(x)) end
    r.votes:SetText(x.votes == nil and "?" or x.votes > 0 and tostring(x.votes) or ""); K.Tone(r.votes, x.votes and "gold" or "off")
    local item = f.item
    local on = item ~= nil and not item.awarded and RL:OnCouncil()
    r.vote:SetShown(on)
    if on then
      local mine, own = item.myVote == x.name, x.name == me() and not (Session.current and Session.current.selfVote)
      r.vote:SetLabel(mine and L["Your vote"] or L["Vote"]); r.vote:SetChosen(mine)
      r.vote:SetUsable(not own, L["You cannot vote for yourself in this raid."])
    end
    r:SetChosen(x.name == f.chosen or f.chosen == nil and x.first == true)
    -- pointed at: everything in full, and who voted
    local tip = { RL.AnswerText(x) .. (note and ": " .. note or ""), wearText(x) }
    if x.roll then tip[#tip + 1] = string.format(L["Rolled %d. The roll only shows that they want it."], x.roll) end
    for _, id in ipairs(x.worn or {}) do tip[#tip + 1] = string.format(L["Wears %s"], Items.Name(id) or string.format(L["Item %d"], id)) end
    local who = item and RL:VotersFor(item, x.name)
    if who and #who > 0 then tip[#tip + 1] = string.format(L["Votes from %s"], table.concat(who, ", ")) end
    K.Tip(r, x.name, table.concat(tip, "\n"))
  end)
  function f:Put(item, chosen)
    self.item, self.chosen = item, chosen
    local rows = item and RL:CouncilRows(item) or {}
    self:SetData(rows)
    return rows
  end
  return f
end
Council.ROW = ROW

---------------------------------------------------------------------------
-- The council's talk: the last lines and a line to write
---------------------------------------------------------------------------
local LINES = 3
function Council.Talk(parent)
  local f = CreateFrame("Frame", nil, parent)
  f.head = K.Text(f, 12, "off"); f.head:SetPoint("TOPLEFT", 4, 0); f.head:SetText(L["Council talk. Only the council reads it."])
  f.lines = {}
  for i = 1, LINES do f.lines[i] = K.Text(f, 13, "text"); f.lines[i]:SetPoint("RIGHT", -4, 0) end
  f.say = K.Input(f, L["Say something to the council"], function() end, function(t) if RL:CouncilTalk(t) then f.say.edit:SetText("") end end, true)
  f.say.edit:SetMaxLetters(RL.TALK_LEN)
  f.say:SetPoint("BOTTOMLEFT"); f.say:SetPoint("RIGHT")
  -- returns the height it needs
  function f:Put()
    local talk = Session.current and Session.current.talk or {}
    local n = math.min(#talk, LINES)
    for i, t in ipairs(self.lines) do
      local x = i <= n and talk[#talk - n + i] or nil
      t:SetShown(x ~= nil)
      if x then t:SetPoint("TOPLEFT", 4, -i * 16); t:SetText(K.Name(x.who) .. ": " .. x.text); end
    end
    local h = 16 + n * 16 + 32
    self:SetHeight(h)
    return h
  end
  return f
end

---------------------------------------------------------------------------
-- The council's window
---------------------------------------------------------------------------
-- The item the council votes on: the newest one that is up, else the last one
-- decided for a moment. watch: anybody may look when the votes are public.
function Council:Current()
  local s = Session.current
  if not (s and s.live and s.council) or not (RL:OnCouncil() or s.votes == "public") then return nil end
  local up, done
  for i, item in pairs(s.items) do
    if item.style == "council" then
      if item.awarded then
        self.doneAt[item] = self.doneAt[item] or GetTime()
        if GetTime() - self.doneAt[item] < self.SHOWN and (not done or i > done.i) then done = item end
      elseif not up or i > up.i then up = item end
    end
  end
  return up or done
end

local function build()
  local f = K.Window("Council", 640, 300, L["Loot council"], { "CENTER", 0, 120 })
  f.item = K.Item(f, 42, 16); f.item:SetPoint("TOPLEFT", 14, -K.HEAD - 10)
  f.item.name:ClearAllPoints(); f.item.name:SetPoint("TOPLEFT", f.item, "TOPRIGHT", 10, -3)
  f.sub = K.Text(f, 13, "dim"); f.sub:SetPoint("BOTTOMLEFT", f.item, "BOTTOMRIGHT", 10, 3); f.sub:SetPoint("RIGHT", -14, 0)
  f.list = Council.Table(f, true)
  f.none = K.Text(f, 13, "dim", "CENTER")
  f.none:SetPoint("TOPLEFT", 14, -K.HEAD - 78); f.none:SetPoint("RIGHT", -14, 0)
  f.talk = Council.Talk(f)
  f.talk:SetPoint("BOTTOMLEFT", 12, 12); f.talk:SetPoint("RIGHT", -12, 0)
  function f:OnClose() if self.shownItem then Council.hidden[self.shownItem] = true end end
  function f:Refresh()
    local item = Council:Current()
    if not item then self.shownItem = nil; self:Hide(); return end
    self.shownItem = item
    self.item:SetItem({ id = item.id, link = item.link })
    local voted, all = RL:Voted(item)
    self.status:SetText(string.format(L["%d of %d voted"], voted, all))
    local rows = self.list:Put(item)
    if item.awarded then self.sub:SetText(string.format(L["Goes to %s"], K.Name(item.awarded.to)))
    else self.sub:SetText((item.boss and item.boss .. "   " or "") .. Util.Plural(#rows, L["1 player wants it"], L["%d players want it"])) end
    self.none:SetShown(#rows == 0); self.none:SetText(L["Nobody has rolled for it yet."])
    local talk = RL:OnCouncil()
    self.talk:SetShown(talk)
    local low = talk and self.talk:Put() + 20 or 12
    self.list:ClearAllPoints()
    self.list:SetPoint("TOPLEFT", 10, -K.HEAD - 62); self.list:SetPoint("BOTTOMRIGHT", -10, low)
    self:SetHeight(K.HEAD + 62 + math.max(1, math.min(#rows, 8)) * ROW + low)
    self.list:Draw()
    if item.awarded and not self.closing then
      self.closing = true
      C_Timer.After(Council.SHOWN, function() f.closing = nil; if f:IsShown() then f:Refresh() end end)
    end
  end
  K.Live(f, { "LOOT_SESSION_CHANGED", "ATLAS_NAMES" })
  return f
end

function Council:Open()
  if not self:Current() then return false end
  self.window = self.window or build()
  self.window:Show(); self.window:Refresh()
  return true
end

-- It comes up by itself for the council, once for each item and never in a
-- fight. The loot master has the table in their own window.
function Council:Look()
  local s = Session.current
  if not (s and s.live and RL:OnCouncil()) or s.owner == me() then return end
  local item = self:Current()
  if not item or item.awarded or self.hidden[item] or self.window and self.window:IsShown() then return end
  if fight() then self.held = true; return end
  self:Open()
end

function Council:OnEnable()
  self.doneAt, self.hidden = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
  HSQ:On("LOOT_SESSION_CHANGED", function() Council:Look() end)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function() if Council.held then Council.held = nil; Council:Look() end end)
  HSQ:RegisterSlash("council", function() if not Council:Open() then HSQ:Print(L["No loot council is voting right now."]) end end, L["open the loot council's window"])
end
