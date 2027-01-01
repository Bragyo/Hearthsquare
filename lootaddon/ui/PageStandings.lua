-- Standings: the team's points (Warmarks), who got how much for the raids they came to, and
-- the last changes. Officers give and take here and set how the points work. The numbers come
-- from the guild's records alone (Loot/Warmarks.lua), so everybody sees the same ones.
local _, HSQ = ...
local F, K, L, Util = HSQ.LootLook, HSQ.BlackKit, HSQ.L, HSQ.Util
local Win, Warmarks, Teams, Charter, Session = HSQ.LootWindow, HSQ.Warmarks, HSQ.Teams, HSQ.Charter, HSQ.Session

local function mainOf(n) return HSQ.Alts and HSQ.Alts:MainOf(n) or n end
local function officer() return HSQ.Permissions:Can("points.edit") and true or false end
local function teams() local o = {} for _, t in ipairs(Teams:All()) do o[#o + 1] = { value = t.id, label = t.name } end return o end

-- The settings of the points: field, name, { value, label }.
local function numbers(...) local o = {} for _, x in ipairs({ ... }) do o[#o + 1] = { value = x[1], label = L[x[2]] } end return o end
local FIELDS = {
  { "decay", L["Weekly decay"], numbers({ 0, "No weekly decay" }, { 0.05, "5% weekly decay" }, { 0.1, "10% weekly decay" }, { 0.15, "15% weekly decay" }, { 0.2, "20% weekly decay" }),
    L["Balances shrink by this much a week, a little each day, so no raid night counts for more than another. A change here counts from today; nobody's past is recalculated."] },
  { "minRaids", L["Minimum attendance"], numbers({ 0, "No minimum attendance" }, { 2, "Priority after 2 raids" }, { 3, "Priority after 3 raids" }, { 5, "Priority after 5 raids" }),
    L["Players need this many raids before their Warmarks give loot priority. Stops people from joining just before a big drop."] },
  { "onePerNight", L["One Warmarks item a night"], numbers({ false, "Any number of items a night" }, { true, "One Warmarks item a night" }),
    L["A raider who already bought a main-spec item tonight only gets another if nobody else wants it."] },
  { "osShare", L["Off spec"], numbers({ 0, "Off spec is free" }, { 0.25, "Off spec costs 25%" }, { 0.5, "Off spec costs 50%" }), L["What an off-spec win costs, as a share of the item's price."] },
  { "plusPeriod", L["+1 rolls"], numbers({ "raid", "+1s count per raid" }, { "week", "+1s count per week" }, { "season", "+1s count per season" }),
    L["For the Roll with +1s style: how long a win keeps you behind raiders with fewer wins. Counted from the guild's loot history."] },
  { "autoBalance", L["Price level"], numbers({ false, "An officer confirms prices" }, { true, "Prices adjust by themselves" }),
    L["Hearthsquare Loot works out a balanced price level from your last raids. Either an officer confirms it with one click, or it is applied when a raid is paid."] },
}

local function rows(team, cfg)
  local att, won, out, most = HSQ.Raids:Attendance(team, 10), {}, {}, 1
  for _, e in ipairs(Session.Awards()) do if e.d.team == team then local n = mainOf(e.d.to); won[n] = (won[n] or 0) + 1 end end
  local seen = {}
  local function add(name, r)
    if seen[name] then return end
    seen[name] = true
    local a = att[name]
    out[#out + 1] = { name = name, bal = r and r.bal or 0, pr = r and r.pr or 0, ep = r and r.ep or 0, gp = r and r.gp or 0, raids = a and a.attended + a.benched or 0, won = won[name] or 0 }
  end
  for name, r in pairs(Warmarks:Standings(team)) do add(name, r) end
  for name in pairs(att) do add(name) end
  for name in pairs(won) do add(name) end
  local ratio = cfg.preset == "ratio"
  table.sort(out, function(a, b)
    local x, y = ratio and a.pr or a.bal, ratio and b.pr or b.bal
    if x ~= y then return x > y end
    return a.name < b.name
  end)
  for _, r in ipairs(out) do r.show = ratio and string.format("%.2f", r.pr) or tostring(math.floor(r.bal + 0.5)); r.size = ratio and r.pr or r.bal; most = math.max(most, r.size) end
  return out, most
end

Win:Page("standings", {
  events = { "LEDGER_CHANGED", "ATLAS_NAMES", "RIGHTS_CHANGED" },
  build = function(p)
    local b = F.Box(p, 18, 66, 570, 498)
    p.box = b
    b.title:Hide(); b.right:Hide()
    local function head(text, left, right, justify)
      local t = F.Text(b, 13, "dim", justify); t:SetText(text)
      if left then t:SetPoint("LEFT", b, "TOPLEFT", left, -17) else t:SetPoint("RIGHT", b, "TOPRIGHT", -right, -17) end
      return t
    end
    head(L["Player"], 46); p.unit = head("Warmarks", 206); head(L["Raids"], nil, 110, "RIGHT"); head(L["Items won"], nil, 18, "RIGHT")
    p.list = F.Into(F.List(b, 46, function(r)
      r.num = F.Text(r, 15.5, "dim", "LEFT", true); r.num:SetPoint("LEFT", 13, 0)
      r.name = F.Text(r, 15); r.name:SetPoint("LEFT", 46, 0); r.name:SetWidth(152)
      r.bar = CreateFrame("Frame", nil, r); r.bar:SetHeight(11); r.bar:SetPoint("LEFT", 206, 0)
      F.Shape(r.bar, "disc", 5.5, "ARTWORK", 1, true):Paint("e8c14a", "9a7a2a")
      r.val = F.Text(r, 15); r.val:SetPoint("LEFT", r.bar, "RIGHT", 9, 0)
      r.raids = F.Text(r, 15, "text", "RIGHT"); r.raids:SetPoint("RIGHT", -110, 0)
      r.won = F.Text(r, 15, "text", "RIGHT"); r.won:SetPoint("RIGHT", -18, 0)
      r:SetScript("OnClick", function(self) if self.data and officer() then p.face = "give"; p.give.who:Set(self.data.name, F.Name(self.data.name)); p.give.name = self.data.name; Win:Refresh() end end)
      K.Tip(r)
    end, function(r, x, i)
      r.num:SetText(tostring(i)); r.num:Tone(i <= 3 and "light" or "dim"); r.name:SetText(F.Name(x.name))
      r.bar:SetWidth(math.max(11, 175 * math.max(0, x.size) / p.most)); r.val:SetText(x.show)
      r.raids:SetText(tostring(x.raids)); r.won:SetText(tostring(x.won)); r:SetMine(x.name == mainOf(HSQ.Members.me))
      K.Tip(r, x.name, string.format(L["Earned %d, spent %d"], math.floor(x.ep + 0.5), math.floor(x.gp + 0.5)))
    end), b)
    p.none = F.Empty(b, 400)

    local fair = F.Box(p, 600, 66, 322, 240, L["Is it fair?"]); p.fair = fair
    fair.lines = {}
    for i = 1, 4 do
      local r = CreateFrame("Frame", nil, fair); r:SetPoint("TOPLEFT", 1, -F.HEAD - (i - 1) * 36); r:SetPoint("RIGHT", -1, 0); r:SetHeight(36)
      r.name = F.Text(r, 14); r.name:SetPoint("LEFT", 13, 0); r.name:SetWidth(92)
      local back = CreateFrame("Frame", nil, r); back:SetHeight(10); back:SetPoint("LEFT", 110, 0); back:SetPoint("RIGHT", -52, 0)
      F.Shape(back, "disc", 5, "BACKGROUND", 1, true):Paint("1c261f")
      r.bar = CreateFrame("Frame", nil, back); r.bar:SetHeight(10); r.bar:SetPoint("LEFT")
      F.Shape(r.bar, "disc", 5, "ARTWORK", 1, true):Paint("gold")
      r.val = F.Text(r, 13, "dim", "RIGHT"); r.val:SetPoint("RIGHT", -13, 0)
      local l = F.Line(r, "thin"); l:SetPoint("BOTTOMLEFT"); l:SetPoint("BOTTOMRIGHT")
      fair.lines[i] = r
    end
    fair.text = F.Text(fair, 13.5, "dim"); fair.text:SetWordWrap(true); fair.text:SetPoint("TOPLEFT", 13, -F.HEAD - 152); fair.text:SetPoint("RIGHT", -12, 0)
    local late = F.Box(p, 600, 316, 322, 248, L["Lately"]); p.late = late
    late.list = F.Into(F.List(late, 51, function(r)
      r.name = F.Text(r, 14.5); r.name:SetPoint("TOPLEFT", 13, -8); r.name:SetPoint("RIGHT", -66, 0)
      r.sub = F.Text(r, 13, "dim"); r.sub:SetPoint("BOTTOMLEFT", 13, 8); r.sub:SetPoint("RIGHT", -66, 0)
      r.num = F.Text(r, 17, "text", "RIGHT", true); r.num:SetPoint("RIGHT", -13, 0)
      K.Tip(r)
    end, function(r, x)
      r.name:SetText(x.who and F.Name(x.who) or string.format(L["%d players"], x.n)); r.sub:SetText(x.why); r.num:SetText((x.num > 0 and "+" or "") .. x.num); r.num:Tone(x.num > 0 and "good" or "bad")
      K.Tip(r, x.why, date("%d.%m.%Y %H:%M", x.t))
    end), late)
    late.none = F.Empty(late, 260); late.none:SetText(L["No Warmarks yet. They're earned by raiding."])

    -- give or take
    local g = F.Box(p, 600, 66, 322, 498, L["Give or take"]); p.give = g
    local function label(text, y) local t = F.Text(g, 13, "dim"); t:SetPoint("TOPLEFT", 15, -y); t:SetText(text) return t end
    label(L["Player"], 46)
    g.who = F.Pick(g, 292, function()
      local o = {}
      for _, x in ipairs(p.rows or {}) do o[#o + 1] = { value = x.name, label = F.Name(x.name) } end
      local have = {}
      for _, x in ipairs(o) do have[x.value] = true end
      for _, x in ipairs(F.Players()) do if not have[mainOf(x.value)] then o[#o + 1] = x end end
      return o
    end, function(v) g.name = v end); g.who:SetPoint("TOPLEFT", 15, -64)
    label(L["Amount"], 104)
    g.amount = F.Input(g, 120, "10"); g.amount:SetPoint("TOPLEFT", 15, -122); g.amount.edit:SetNumeric(true); g.amount.edit:SetMaxLetters(5)
    label(L["Reason"], 162)
    g.why = F.Input(g, 292, L["Shown in the history, so everyone can see why."]); g.why:SetPoint("TOPLEFT", 15, -180); g.why.edit:SetMaxLetters(80)
    local function change(sign)
      local n = tonumber(g.amount.edit:GetText() or "")
      if not g.name or not n or n <= 0 then Win:Say(false, L["Enter a player and an amount."]); return end
      if Win:Say(Warmarks:Adjust(p.team, g.name, sign * n, Util.Trim(g.why.edit:GetText() or ""))) then g.amount.edit:SetText(""); g.why.edit:SetText("") end
      Win:Refresh()
    end
    g.plus = F.Pill(g, L["Give"], function() change(1) end, true, 100); g.plus:SetPoint("TOPLEFT", 15, -224)
    g.minus = F.Pill(g, L["Take"], function() change(-1) end, false, 100); g.minus:SetPoint("LEFT", g.plus, "RIGHT", 10, 0)
    -- how the points work
    local s = F.Box(p, 600, 66, 322, 498, L["How the points work"]); p.how = s
    s.picks = {}
    for i, d in ipairs(FIELDS) do
      local t = F.Text(s, 13, "dim"); t:SetPoint("TOPLEFT", 15, -42 - (i - 1) * 48); t:SetText(d[2])
      local k = F.Pick(s, 292, function() return d[3] end, function(v) p.cfg[d[1]] = v end); k:SetPoint("TOPLEFT", 15, -58 - (i - 1) * 48)
      K.Tip(k, d[2], d[4])
      s.picks[d[1]] = k
    end
    s.price = F.Text(s, 13, "dim"); s.price:SetWordWrap(true); s.price:SetPoint("TOPLEFT", 15, -338); s.price:SetPoint("RIGHT", -14, 0)
    s.use = F.Pill(s, L["Use the suggested level"], function() Win:Say(Warmarks:Rebalance(p.team)); p.cfg = nil; Win:Refresh() end); s.use:SetPoint("BOTTOMLEFT", 15, 46)
    s.season = F.Pill(s, L["Start a new season"], function()
      HSQ.Widgets.Confirm("HSQ_NEW_SEASON", L["Start a new season? The +1 counts start again from zero."], function()
        local fresh = Warmarks:Config(p.team)
        fresh.seasonStart = Util.Now()
        Win:Say(Warmarks:SaveConfig(p.team, fresh)); p.cfg = nil; Win:Refresh()
      end)
    end); s.season:SetPoint("BOTTOMLEFT", 15, 46)
    s.save = F.Pill(s, L["Save settings"], function() if Win:Say(Warmarks:SaveConfig(p.team, p.cfg)) then p.cfg, p.face = nil, nil end; Win:Refresh() end, true); s.save:SetPoint("BOTTOMLEFT", 15, 12)

    p.pick = F.Pick(p, nil, teams, function(v) p.team, p.cfg = v, nil; Win:Refresh() end)
    p.preset = F.Pick(p, nil, function() local o = {} for _, k in ipairs(Warmarks.PRESETS) do o[#o + 1] = { value = k, label = L[Warmarks.PRESET_LABEL[k]] } end return o end, function(v)
      local cfg = Warmarks:Config(p.team)
      cfg.preset = v
      Win:Say(Warmarks:SaveConfig(p.team, cfg)); p.cfg = nil; Win:Refresh()
    end)
    p.giveB = F.Pill(p, L["Give or take"], function() p.face = p.face ~= "give" and "give" or nil; Win:Refresh() end)
    p.howB = F.Pill(p, L["Settings"], function() p.face = p.face ~= "how" and "how" or nil; p.cfg = nil; Win:Refresh() end)
  end,
  refresh = function(p)
    local team = Teams:Get(p.team or Teams:Default()) or Teams:All()[1]
    p.team = team.id
    local can, guild = officer(), HSQ.DB:GuildKey() ~= nil
    if not can or not guild then p.face = nil end
    local cfg = Warmarks:Config(p.team)
    p.cfg = p.cfg or Util.DeepCopy(cfg)
    Win:Scene(Win:Painting(Win:Raid()))
    p.rows, p.most = rows(p.team, cfg)
    p.unit:SetText(cfg.preset == "ratio" and L["Priority"] or "Warmarks")
    p.list:SetData(p.rows)
    p.none:SetShown(#p.rows == 0)
    p.none:SetText(not guild and L["Points belong to a guild. Without one, rolls, reserves and the council work just the same."] or L["No Warmarks yet. They're earned by raiding."])
    p.pick:SetShown(#Teams:All() > 1); p.pick:Set(p.team, team.name)
    p.preset:SetShown(can and guild); p.preset:Set(cfg.preset)
    p.giveB:SetShown(can and guild); p.howB:SetShown(can and guild); p.giveB:SetChosen(p.face == "give"); p.howB:SetChosen(p.face == "how")
    local sub = team.name .. (not can and ", " .. L[Warmarks.PRESET_LABEL[cfg.preset] or cfg.preset] or "")
    if guild and not Charter.UsesWarmarks(Charter:ForTeam(p.team)) then sub = L["This team's charter does not use Warmarks."] end
    Win:Head(L["Standings"], guild and sub or L["No guild"], { p.giveB, p.howB, p.preset, p.pick })
    p.fair:SetShown(p.face == nil); p.late:SetShown(p.face == nil); p.give:SetShown(p.face == "give"); p.how:SetShown(p.face == "how")
    if p.face == "how" then
      for _, d in ipairs(FIELDS) do local v = p.cfg[d[1]]; if type(d[3][1].value) == "boolean" then v = v and true or false end p.how.picks[d[1]]:Set(v) end
      local s = Warmarks:SuggestBase(p.team)
      local differs = s.ready and math.abs(s.change - 1) > 0.1
      p.how.price:SetText(string.format(L["A chest piece of item level %d costs %d Warmarks."], cfg.ref, cfg.priceBase) .. " "
        .. (differs and string.format(L["Your last %d raids earned %d Warmarks and %d items were bought with them. A balanced level is %d."], s.raids, s.earned, s.items, s.base)
          or s.ready and L["That matches what your last raids earned and spent."] or ""))
      p.how.use:SetShown(differs or false); p.how.season:SetShown(not differs and cfg.plusPeriod == "season")
      return
    end
    if p.face == "give" then return end
    -- items for every raid they came to, by class: the longest without loot first
    local by = {}
    for _, x in ipairs(p.rows) do
      local class = x.raids > 0 and F.ClassOf(x.name)
      if class then local c = by[class] or { class = class, raids = 0, won = 0 }; by[class] = c; c.raids, c.won = c.raids + x.raids, c.won + x.won end
    end
    local list, top = {}, 0
    for _, c in pairs(by) do c.per = c.won / c.raids; top = math.max(top, c.per); list[#list + 1] = c end
    table.sort(list, function(a, b) if a.per ~= b.per then return a.per < b.per end return a.class < b.class end)
    p.fair:SetHead(L["Is it fair?"], L["last 10 raids"])
    for i, r in ipairs(p.fair.lines) do
      local c = list[i]
      r:SetShown(c ~= nil)
      if c then
        r.name:SetText(F.Name(K.ClassWord(c.class), c.class)); r.val:SetText(string.format("%.2f", c.per))
        r.bar:SetWidth(math.max(10, 156 * (top > 0 and c.per / top or 0)))
      end
    end
    p.fair.text:SetText(#list > 1 and top > 0 and string.format(L["Items won for each raid they came to. %s got the least."], K.ClassWord(list[1].class)) or L["Once your raids are recorded, this shows which classes got the least for the raids they came to."])
    -- the last changes
    local last = {}
    local function add(x) last[#last + 1] = x end
    for _, e in ipairs(HSQ.Ledger:Entries("wm")) do
      if e.d.team == p.team then
        local n, one, sum = 0, nil, 0
        for name, v in pairs(e.d.d) do n = n + 1; one = name; sum = sum + v end
        add({ t = e.t, who = n == 1 and one or nil, n = n, num = math.floor(sum / math.max(1, n) + 0.5), why = e.d.why and e.d.why ~= "" and e.d.why or L["Raid"] })
      end
    end
    for _, e in ipairs(Session.Awards()) do
      if e.d.team == p.team and (e.d.price or 0) > 0 then add({ t = e.t, who = e.d.to, num = -math.floor(e.d.price + 0.5), why = HSQ.Items.Name(e.d.link or e.d.item) or "" }) end
    end
    table.sort(last, function(a, b) return a.t > b.t end)
    while #last > 40 do last[#last] = nil end
    p.late.list:SetData(last); p.late.none:SetShown(#last == 0)
  end,
})
