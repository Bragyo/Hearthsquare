-- Raid loot, the set-up: the small question for the raid leader, the loot
-- method, the loot system, and its rules. The question is a small window of its
-- own; the three steps are pages of the loot master window.
local _, HSQ = ...
local Setup = HSQ:NewModule("RaidLootSetup")
local K, L, Util, RL = HSQ.BlackKit, HSQ.L, HSQ.Util, HSQ.RaidLoot
local Settings = HSQ.Settings

local EVENTS = { "RAID_LOOT_CHANGED" }

local function fight() return _G.InCombatLockdown ~= nil and _G.InCombatLockdown() and true or false end

---------------------------------------------------------------------------
-- 1. The question
---------------------------------------------------------------------------
function Setup:BuildAsk()
  local f = K.Window("Ask", 340, 100, L["Raid loot"], { "TOP", 0, -140 })
  f.text = K.Text(f, 13, "text"); f.text:SetPoint("TOPLEFT", 14, -40); f.text:SetPoint("RIGHT", -14, 0)
  f.yes = K.Button(f, "", function()
    f:Hide()
    if f.saved then Setup:Go(f.saved) else Setup:Open() end
  end, "gold")
  f.no = K.Button(f, "", function() f:Hide(); if f.saved then Setup:Open() end end)
  function f:Refresh()
    if self.saved then
      self.text:SetText(string.format(L["This is %s. Keep %s?"], self.teamName, RL:SystemLabel(self.saved.sys)))
      self.yes:SetLabel(L["Confirm"]); self.no:SetLabel(L["Change"])
    else
      self.text:SetText(self.raid and L["You lead this raid. Loot is not set up yet."] or L["Master Looter is on. Loot is not set up yet."])
      self.yes:SetLabel(L["Set up loot"]); self.no:SetLabel(L["Not now"])
    end
    self:SetWidth(math.max(340, (self.text:GetStringWidth() or 200) + 32))
    K.Flow(self, { self.yes, self.no }, 14, 12, 400)
  end
  f:HookScript("OnHide", function() HSQ.RaidLootWindows:UpdateBar() end) -- (the way back)
  self.ask = f
  return f
end

function Setup:ShowAsk()
  local f = self.ask or self:BuildAsk()
  local team = RL:WhichTeam()
  f.raid = IsInRaid()
  local saved, had = RL:Saved(team and team.id)
  f.saved = team and had and saved or nil
  if f.saved then f.saved.looter = HSQ.Members.me end
  f.teamName = team and team.name or nil
  f:Refresh(); f:Show()
end

-- A raid, or a smaller group that was put on Master Looter: these need a set-up.
function Setup:Wanted()
  return IsInRaid() or (IsInGroup() and RL:Method() == RL.MASTER) or false
end

-- Once in a group I lead, never in a fight, never while loot runs.
function Setup:MayAsk()
  return Settings:Get("raidLootAsk") and self:Wanted() and RL:AmLeader() and not RL:Active() and not fight()
    and not HSQ.DB.char.raidLootAsked and not self.waiting
end
function Setup:Look()
  if not (IsInGroup and IsInGroup()) then HSQ.DB.char.raidLootAsked, self.method = nil, nil; return end
  -- the group was just switched to Master Looter, and not by our own set-up: ask (again)
  local was, now = self.method, RL:Method()
  self.method = now or was
  local switched = was and now == RL.MASTER and was ~= now and GetTime() - (self.ours or -60) > 10
  if switched then HSQ.DB.char.raidLootAsked = nil end
  if not self:MayAsk() then return end
  self.waiting = true
  C_Timer.After(switched and 1 or 4, function() -- (the raid is still filling, and right after a loading screen the game is busy)
    Setup.waiting = false
    if not Setup:MayAsk() then return end
    HSQ.DB.char.raidLootAsked = Util.Now()
    Setup:ShowAsk()
  end)
end

---------------------------------------------------------------------------
-- 2. The loot method
---------------------------------------------------------------------------
local function players()
  local out = {}
  for _, n in ipairs((RL:Players())) do out[#out + 1] = { value = n, label = n } end
  table.sort(out, function(a, b) return a.label < b.label end)
  return out
end

function Setup:BuildMethod()
  local f = K.Window("Method", K.PAGE_W, 140, L["Loot set-up"], nil, true)
  local a = K.Text(f, 13, "dim"); a:SetPoint("TOPLEFT", 14, -42); a:SetText(L["Loot method"])
  f.method = K.Dropdown(f, 290, function() return RL:MethodList() end, function() f:Refresh() end)
  f.method:SetPoint("TOPLEFT", 14, -60)
  f.whoLabel = K.Text(f, 13, "dim"); f.whoLabel:SetPoint("TOPLEFT", 316, -42); f.whoLabel:SetText(L["Master looter"])
  f.who = K.Dropdown(f, 290, players, function() end); f.who:SetPoint("TOPLEFT", 316, -60)
  f.next = K.Button(f, L["Next"], function()
    local m = f.method.value
    f:Hide()
    if m == RL.MASTER then Setup.draft.looter = f.who.value; Setup:ShowSystems()
    else RL:SetMethod(m, nil, nil, function(ok, why) if not ok then HSQ:Print(why) end end) end
  end, "gold")
  f.cancel = K.Button(f, L["Cancel"], function() f:Hide() end)
  function f:Refresh()
    local master = self.method.value == RL.MASTER
    self.whoLabel:SetShown(master); self.who:SetShown(master)
    self.next:SetLabel(master and L["Next"] or L["Set"])
    K.Flow(self, { self.next, self.cancel }, 14, 12, 590)
  end
  self.methodWin = HSQ.RaidLootWindows.Page(f, "rules")
  return f
end

-- The set-up from the start, or straight at the rules (the tab). Loot that runs
-- already is changed, not begun again.
function Setup:Open(rules)
  if fight() then HSQ:Print(L["Not in a fight. Try again when it is over."]); return end
  local f = self.methodWin or self:BuildMethod()
  if RL:Active() and not RL.run.practice then
    self.draft = RL:Clean(RL.run); self.draft.team, self.draft.looter = RL.run.team, RL.run.looter
  else
    local team = RL:WhichTeam()
    self.draft = RL:Saved(team and team.id)
    self.draft.looter = HSQ.Members.me
  end
  local now, who = RL:Method()
  f.method:Set(now or RL.MASTER)
  f.who:Set(who or self.draft.looter or HSQ.Members.me, who or self.draft.looter or HSQ.Members.me)
  f:Refresh()
  if rules then self:ShowRules() else f:Show() end
end

---------------------------------------------------------------------------
-- 3. The loot system
---------------------------------------------------------------------------
local CARD_W, CARD_H = 292, 54
function Setup:BuildSystems()
  local f = K.Window("Systems", K.PAGE_W, 400, L["Loot set-up"], nil, true)
  f.who = K.Text(f, 12, "dim"); f.who:SetPoint("TOPLEFT", 14, -40)
  f.teamLabel = K.Text(f, 12, "dim", "RIGHT")
  f.team = K.Dropdown(f, 180, function()
    local out = {}
    for _, t in ipairs(HSQ.DB:GuildKey() and HSQ.Teams:All() or {}) do out[#out + 1] = { value = t.id, label = t.name } end
    out[#out + 1] = { value = "", label = L["No raid team"] }
    return out
  end, function(v)
    local looter = Setup.draft.looter
    Setup.draft = RL:Saved(v ~= "" and v or nil)
    Setup.draft.looter = looter
    f:Refresh()
  end)
  f.team:SetPoint("TOPRIGHT", -14, -36)
  f.teamLabel:SetPoint("RIGHT", f.team, "LEFT", -8, 0); f.teamLabel:SetText(L["Raid team"])
  local h = K.Text(f, 16, "text"); h:SetPoint("TOPLEFT", 14, -70); h:SetText(L["Choose a loot system"])
  f.cards = {}
  f.next = K.Button(f, L["Next"], function() f:Hide(); Setup:ShowRules() end, "gold")
  f.back = K.Button(f, L["Back"], function() f:Hide(); Setup.methodWin:Show() end)
  function f:Refresh()
    local d = Setup.draft
    self.who:SetText(string.format(L["Master looter: %s"], d.looter or ""))
    local t = d.team and HSQ.Teams:Get(d.team)
    self.team:Set(d.team or "", t and t.name or L["No raid team"])
    local inGuild = HSQ.DB:GuildKey() ~= nil
    self.team:SetShown(inGuild); self.teamLabel:SetShown(inGuild)
    local list = RL:Systems(d.team)
    local y, col = -96, 0
    for i = 1, math.max(#list, #self.cards) do
      local s, c = list[i], self.cards[i]
      if s and not c then
        c = CreateFrame("Button", nil, self)
        c.back = K.Nine(c, "round", "row", "BACKGROUND", 1); c.ring = K.Nine(c, "ring", "line", "BORDER", 1)
        c.icon = K.Symbol(c, s.icon, 30, "text"); c.icon:SetPoint("LEFT", 14, 0)
        c.name = K.Text(c, 15, "text"); c.name:SetPoint("TOPLEFT", 58, -10); c.name:SetPoint("RIGHT", -8, 0)
        c.help = K.Text(c, 12, "dim"); c.help:SetPoint("TOPLEFT", 58, -30); c.help:SetPoint("RIGHT", -8, 0)
        c:SetScript("OnEnter", function(b) if b.ok then b.back:Tone("hover") end end)
        c:SetScript("OnLeave", function(b) b.back:Tone("row") end)
        c:SetScript("OnClick", function(b) if b.ok then Setup.draft.sys = b.key; f:Refresh() end end)
        self.cards[i] = c
      end
      if c then c:SetShown(s ~= nil) end
      if s then
        c.key, c.ok = s.key, s.ok
        c.icon:Symbol(s.icon); c.name:SetText(s.label); c.help:SetText(s.help)
        c.icon:Tone(s.ok and "text" or "off"); K.Tone(c.name, s.ok and "text" or "off"); K.Tone(c.help, s.ok and "dim" or "off")
        c.ring:Tone(d.sys == s.key and "gold" or "line")
        K.Tip(c, not s.ok and s.why or nil)
        local wide = s.key == "guild"
        c:SetSize(wide and CARD_W * 2 + 8 or CARD_W, CARD_H)
        c:ClearAllPoints(); c:SetPoint("TOPLEFT", 14 + col * (CARD_W + 8), y)
        if wide or col == 1 then y, col = y - CARD_H - 8, 0 else col = 1 end
      end
    end
    if col == 1 then y = y - CARD_H - 8 end
    self:SetHeight(-y + 48)
    K.Flow(self, { self.back, self.next }, 14, 12, 590)
  end
  self.systems = HSQ.RaidLootWindows.Page(f, "rules")
  return f
end
function Setup:ShowSystems()
  local f = self.systems or self:BuildSystems()
  f:Refresh(); f:Show()
end

---------------------------------------------------------------------------
-- 4. The rules
---------------------------------------------------------------------------
local ROW, LEFT = 33, 240

function Setup:BuildRules()
  local f = K.Window("Rules", K.PAGE_W, 470, L["Loot set-up"], nil, true)
  f.lines = {}
  local function d() return Setup.draft end
  local function line(key, label, when, control, set)
    local r = CreateFrame("Frame", nil, f)
    r:SetHeight(ROW)
    local t = K.Text(r, 13, "text"); t:SetPoint("LEFT", 14, 0); t:SetWidth(LEFT - 20); t:SetText(label)
    local u = K.Line(r); u:SetPoint("BOTTOMLEFT"); u:SetPoint("BOTTOMRIGHT")
    control:SetParent(r); control:ClearAllPoints(); control:SetPoint("LEFT", LEFT, 0)
    r.key, r.when, r.set, r.control = key, when, set, control
    f.lines[#f.lines + 1] = r
    return r
  end
  local function always() return true end
  local function res() return RL:UsesReserves(d()) end
  local function sr() return d().sys == "sr" end
  local function drop(key, options) return K.Dropdown(f, 300, options, function(v) d()[key] = v end) end
  local function switch(key) return K.Switch(f, function(on) d()[key] = on end) end
  local function setDrop(r) r.control:Set(d()[r.key]) end

  local per = CreateFrame("Frame", nil, f); per:SetSize(200, 26); per.set = {}
  for i = 1, 4 do
    per.set[i] = K.Button(per, tostring(i), function() d().per = i; f:Refresh() end, nil, 36)
    per.set[i]:SetPoint("LEFT", (i - 1) * 42, 0)
  end
  line("per", L["Reserves per player"], res, per, function() for i = 1, 4 do per.set[i]:SetChosen(d().per == i) end end)
  line("twice", L["Same item twice"], res, switch("twice"), setDrop)
  line("plus", L["+1 for a win"], sr, switch("plus"), setDrop)
  line("open", L["Items nobody reserved"], sr, drop("open", function()
    return { { value = "msos", label = L["MS/OS roll"] }, { value = "plusone", label = L["Roll +1"] }, { value = "open", label = L["One open roll for everyone"] } }
  end), setDrop)
  local function council() return RL:UsesCouncil(d()) end
  local who = K.Button(f, L["Choose"], function() HSQ.RaidLootCouncil:ShowPick(d(), function() Setup:ShowRules() end) end)
  line("council", L["Who votes"], council, who, function()
    local n = Util.Count(d().council or {})
    who:SetLabel(n > 0 and string.format(L["Choose (%d)"], n) or L["Choose"])
  end)
  line("votes", L["Votes are seen by"], council, drop("votes", function()
    return { { value = "council", label = L["The council: who voted for whom"] }, { value = "secret", label = L["Nobody: secret, only the count"] }, { value = "public", label = L["The whole raid"] } }
  end), setDrop)
  line("selfVote", L["A member may vote for themself"], council, switch("selfVote"), setDrop)
  line("tell", L["The raid is told"], council, drop("tell", function()
    return { { value = "winner", label = L["Only the winner"] }, { value = "why", label = L["The winner and why"] }, { value = "count", label = L["The winner, why, and how many votes"] },
      { value = "votes", label = L["All of it, and who voted for whom"], off = d().votes == "secret" } }
  end), setDrop)
  line("minQ", L["Items from"], always, drop("minQ", function()
    return { { value = 2, label = L["Green and better"] }, { value = 3, label = L["Blue and better"] }, { value = 4, label = L["Purple and better"] } }
  end), setDrop)

  local time = CreateFrame("Frame", nil, f); time:SetSize(306, 26)
  time.hand = K.Radio(time, L["Until I press Finish"], function() d().timer = false; f:Refresh() end); time.hand:SetPoint("LEFT")
  time.clock = K.Radio(time, L["Timer"], function() d().timer = d().timer or 30; f:Refresh() end); time.clock:SetPoint("LEFT", time.hand, "RIGHT", 6, 0)
  time.secs = K.Dropdown(time, 86, function()
    local out = {}
    for _, s in ipairs(RL.TIMES) do out[#out + 1] = { value = s, label = string.format(L["%d sec"], s) } end
    return out
  end, function(v) d().timer = v; f:Refresh() end)
  time.secs:SetPoint("LEFT", time.clock, "RIGHT", 4, 0)
  line("timer", L["Time to roll"], always, time, function()
    local on = d().timer
    time.hand:Set(not on); time.clock:Set(on and true or false); time.secs:SetShown(on and true or false)
    if on then time.secs:Set(on) end
  end)

  line("grace", L["Extra time after closing"], res, drop("grace", function()
    local out = {}
    for _, s in ipairs(RL.GRACES) do out[#out + 1] = { value = s, label = s == 0 and L["None"] or RL.TimeText(s) } end
    return out
  end), setDrop)
  line("show", L["Everyone can see the list"], res, switch("show"), setDrop)
  local function people()
    local out = players()
    table.insert(out, 1, { value = "", label = L["Nobody"] })
    return out
  end
  local function person(key)
    return K.Dropdown(f, 300, people, function(v) d()[key] = v ~= "" and v or nil end), function(r) r.control:Set(d()[key] or "", d()[key] or L["Nobody"]) end
  end
  local c, set = person("de"); line("de", L["Disenchanter"], always, c, set)
  c, set = person("bank"); line("bank", L["Bank"], always, c, set)
  local blocked = K.Button(f, L["Choose"], function()
    HSQ.RaidLootRaider:ShowBlocked(d(), function() Setup:ShowRules() end)
  end)
  line("blocked", L["Blocked items"], res, blocked, function()
    local n = Util.Count(d().blocked or {})
    blocked:SetLabel(n > 0 and string.format(L["Choose (%d)"], n) or L["Choose"])
  end)

  local hard = K.Button(f, L["Choose"], function() HSQ.RaidLootHard:Show(d(), function() Setup:ShowRules() end) end)
  K.Tip(hard, L["Hard reserves"], L["Items only the guild, your raid team or players you pick can roll for."])
  line("hard", L["Hard reserves"], always, hard, function()
    local n = Util.Count(d().hard or {})
    hard:SetLabel(n > 0 and string.format(L["Choose (%d)"], n) or L["Choose"])
  end)

  f.try = K.Button(f, L["Try it alone"], function()
    f:Hide()
    Setup:Practice(d())
  end)
  K.Tip(f.try, L["Try it alone"], L["A practice raid with made-up raiders. Nobody hears of it and nothing is recorded."])
  f.back = K.Button(f, L["Back"], function() f:Hide(); Setup:ShowSystems() end)
  f.start = K.Button(f, L["Start"], function() f:Hide(); Setup:Go(d()) end, "gold")
  function f:Refresh()
    self.title:SetText(string.format(L["Loot set-up: %s"], RL:SystemLabel(d().sys)))
    self.start:SetLabel(RL:Active() and not RL.run.practice and L["Save"] or L["Start"])
    local y = -K.HEAD - 3
    for _, r in ipairs(self.lines) do
      local on = r.when()
      r:SetShown(on); r.on = on
      if on then
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", 1, y); r:SetPoint("RIGHT", -1, 0)
        r.set(r)
        y = y - ROW
      end
    end
    K.Show(self.try, not (RL:Active() and not RL.run.practice))
    self:SetHeight(-y + 52)
    K.Flow(self, { self.try, self.back, self.start }, 14, 12, 590)
  end
  self.rules = HSQ.RaidLootWindows.Page(f, "rules")
  return f
end
function Setup:ShowRules()
  local f = self.rules or self:BuildRules()
  f:Refresh(); f:Show()
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------
-- The method is set, then the loot runs: here, or at the player who hands out
-- when they have Hearthsquare.
function Setup:Go(setup)
  local looter = setup.looter or HSQ.Members.me
  local first = not RL:Active()
  self.ours = GetTime()
  if not setup.practice then HSQ.DB.char.raidLootAsked = Util.Now() end -- (set up: nothing left to ask)
  RL:SetMethod(RL.MASTER, looter, setup.minQ, function(ok, why) if not ok then HSQ:Print(why) end end)
  if looter ~= HSQ.Members.me then
    RL:HandTo(looter, setup, function(took)
      if took then HSQ:Print(string.format(L["%s runs the loot now."], looter)); return end
      HSQ:Print(string.format(L["%s has no Hearthsquare that answers. Your Hearthsquare runs the rolls, and %s hands out."], looter, looter))
      Setup:Begin(setup, first)
    end)
    return
  end
  self:Begin(setup, first)
end

function Setup:Begin(setup, first)
  local run, err = RL:StartRun(setup)
  if not run then HSQ:Print(err); return false end
  if RL:UsesReserves(run) then
    if first then HSQ.Reserves:SendOpen(); RL:SayHard() end
    HSQ.RaidLootWindows:ShowReserves()
  elseif first then
    RL:SayHard()
    -- (a council nobody was picked for: that comes first)
    if run.sys == "council" and not next(run.council) then HSQ.RaidLootCouncil:ShowPick() end
  else HSQ.RaidLootWindows:ShowList() end -- (the rules were changed: back to the loot)
  HSQ.RaidLootWindows:UpdateBar()
  return true
end

function Setup:Practice(setup)
  local run, err = RL:StartPractice(setup)
  if not run then HSQ:Print(err); return false end
  if RL:UsesReserves(run) then HSQ.RaidLootWindows:ShowReserves()
  else RL:PracticeBoss(); HSQ.RaidLootWindows:ShowBoss() end
  return true
end

function Setup:OnEnable()
  local look = function() Setup:Look() end
  HSQ:OnWoW("GROUP_ROSTER_UPDATE", look)
  HSQ:OnWoW("PARTY_LEADER_CHANGED", look)
  HSQ:OnWoW("PARTY_LOOT_METHOD_CHANGED", look)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", look)
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", look)
  HSQ:RegisterSlash("lootlog", function() HSQ.RaidLootWindows:ShowLog() end, L["open the loot log"])
  HSQ:RegisterSlash("raidloot", function() if RL:Active() then HSQ.RaidLootWindows:ShowList() else Setup:Open() end end, L["set up and run raid loot"])
  for _, e in ipairs(EVENTS) do HSQ:On(e, function() if Setup.ask and RL:Active() then Setup.ask:Hide() end end) end
end
